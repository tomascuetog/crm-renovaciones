-- Velocidad: el permiso se evalúa una vez por consulta, no por fila (aplicado como «rls_permiso_una_vez»)
do $$ declare p record; begin
  for p in select schemaname, tablename, policyname, cmd from pg_policies where schemaname = 'public' and (qual = 'es_permitido()' or with_check = 'es_permitido()') loop
    if p.cmd = 'INSERT' then
      execute format('alter policy %I on %I.%I with check ((select public.es_permitido()))', p.policyname, p.schemaname, p.tablename);
    elsif p.cmd = 'UPDATE' then
      execute format('alter policy %I on %I.%I using ((select public.es_permitido())) with check ((select public.es_permitido()))', p.policyname, p.schemaname, p.tablename);
    else
      execute format('alter policy %I on %I.%I using ((select public.es_permitido()))', p.policyname, p.schemaname, p.tablename);
    end if;
  end loop;
end $$;

-- Cola de envíos: boletas y recordatorios pedidos desde Deudores y Próximos vencimientos.
-- Quedan «Pendiente» hasta que se conecte el envío (mail / WhatsApp); mientras, se descargan por lote.
create table if not exists public.envio (
  id bigint generated always as identity primary key,
  lote uuid not null,
  ubicacion_id uuid not null references public.ubicacion(id) on delete cascade,
  tipo text not null check (tipo in ('boleta', 'recordatorio')),
  canal text check (canal in ('Mail', 'WhatsApp')),
  destino text,
  monto numeric,
  bui text,
  estado text not null default 'Pendiente' check (estado in ('Pendiente', 'Enviado', 'Error', 'Sin destino', 'Anulado')),
  error text,
  created_at timestamptz not null default now(),
  usuario_id uuid default auth.uid(),
  usuario_email text default (auth.jwt() ->> 'email'),
  enviado_at timestamptz
);
create index if not exists envio_ubicacion_idx on public.envio (ubicacion_id, tipo, estado);
create index if not exists envio_lote_idx on public.envio (lote);
alter table public.envio enable row level security;
create policy "permitidos leen" on public.envio for select using ((select public.es_permitido()));
create policy "permitidos insertan" on public.envio for insert with check ((select public.es_permitido()));
create policy "permitidos actualizan" on public.envio for update using ((select public.es_permitido())) with check ((select public.es_permitido()));

-- Pone en cola boletas o recordatorios: para una lista de nichos (p_ids) o para todos los del filtro de la pantalla (p_filtro).
-- p_filtro: {modo: 'deudores'|'venc', estado, q, rango}
create or replace function public.encolar_envios(p_tipo text, p_ids uuid[] default null, p_filtro jsonb default null)
returns jsonb language plpgsql set search_path = public as $$
declare v_lote uuid := gen_random_uuid(); v_modo text; v_estado text; v_q text; v_qd text; v_rango int;
  n_total int; n_ya int; n_sin int; n_sin_boleta int;
begin
  if p_tipo not in ('boleta', 'recordatorio') then raise exception 'Tipo de envío inválido'; end if;
  if p_ids is null and p_filtro is null then raise exception 'Faltan los nichos'; end if;
  v_modo := coalesce(p_filtro->>'modo', 'deudores');
  v_estado := nullif(p_filtro->>'estado', 'Todos');
  v_q := nullif(trim(regexp_replace(coalesce(p_filtro->>'q', ''), '[%,()]', ' ', 'g')), '');
  v_qd := coalesce(nullif(regexp_replace(coalesce(v_q, ''), '\D', '', 'g'), ''), v_q);
  v_rango := coalesce((p_filtro->>'rango')::int, 90);

  drop table if exists _sel;
  create temp table _sel on commit drop as
  select u.id, coalesce(u.tarifa_actual, public.tarifa_vigente(u.tramite_tipo_id), 0) as tarifa, u.deuda_calc, u.periodos_cobrables_calc,
         nullif(trim(t.email), '') as email, nullif(trim(t.telefono), '') as tel
  from public.ubicacion u
  left join public.titular t on t.id = u.titular_id
  left join public.caso k on k.ubicacion_id = u.id
  where case when p_ids is not null then u.id = any (p_ids)
             when v_modo = 'venc' then u.vencimiento between current_date and current_date + v_rango
             else u.situacion_calc in ('Deudor', 'Para desafectar') end
    and (p_ids is not null or v_estado is null or k.estado_final = v_estado)
    and (p_ids is not null or v_q is null or t.apellido ilike '%' || v_q || '%' or t.nombre ilike '%' || v_q || '%'
         or t.dni ilike '%' || v_qd || '%' or u.id_externo ilike '%' || v_q || '%');
  select count(*) into n_total from _sel;

  delete from _sel s where exists (select 1 from public.envio e where e.ubicacion_id = s.id and e.tipo = p_tipo and e.estado = 'Pendiente');
  n_ya := n_total - (select count(*) from _sel);

  insert into public.envio (lote, ubicacion_id, tipo, canal, destino, monto, bui, estado)
  select v_lote, s.id, p_tipo,
         case when s.email is not null and not public.es_mail_relleno(s.email) then 'Mail' when s.tel is not null then 'WhatsApp' end,
         case when s.email is not null and not public.es_mail_relleno(s.email) then lower(s.email) else s.tel end,
         case when v_modo = 'venc' or coalesce(s.periodos_cobrables_calc, 0) = 0 then s.tarifa else s.deuda_calc end,
         (select b.bui from public.boleta b where b.ubicacion_id = s.id and b.estado = 'Pendiente' and b.bui is not null order by b.created_at desc limit 1),
         case when (s.email is null or public.es_mail_relleno(s.email)) and s.tel is null then 'Sin destino' else 'Pendiente' end
  from _sel s;

  select count(*) filter (where estado = 'Sin destino'), count(*) filter (where p_tipo = 'boleta' and bui is null)
  into n_sin, n_sin_boleta from public.envio where lote = v_lote;
  return jsonb_build_object('lote', v_lote, 'seleccionados', n_total, 'encolados', n_total - n_ya - n_sin, 'sin_destino', n_sin,
                            'ya_en_cola', n_ya, 'sin_boleta', n_sin_boleta);
end $$;

-- Detalle de un lote, para descargarlo
create or replace function public.envios_lote(p_lote uuid)
returns table (id_externo text, cementerio text, apellido text, nombre text, dni text, tipo text, canal text, destino text,
               telefono text, email text, monto numeric, bui text, vencimiento date, estado text)
language sql stable set search_path = public as $$
  select u.id_externo, c.nombre, t.apellido, t.nombre, t.dni, e.tipo, e.canal, e.destino, t.telefono, t.email, e.monto, e.bui, u.vencimiento, e.estado
  from public.envio e join public.ubicacion u on u.id = e.ubicacion_id join public.cementerio c on c.id = u.cementerio_id
  left join public.titular t on t.id = u.titular_id
  where e.lote = p_lote order by e.id
$$;

revoke execute on function public.encolar_envios(text, uuid[], jsonb) from public, anon;
revoke execute on function public.envios_lote(uuid) from public, anon;
grant execute on function public.encolar_envios(text, uuid[], jsonb) to authenticated;
grant execute on function public.envios_lote(uuid) to authenticated;
grant select, insert, update on public.envio to authenticated;

-- Tablero: antigüedad 1 a 5 años, y lo anterior en tramos de 5 (6–10, 11–15, 16–20, más de 20)
create or replace function public.tramo_antiguedad(p int) returns table (orden int, nombre text)
language sql immutable set search_path = public as $$
  select case when p <= 5 then p when p <= 10 then 6 when p <= 15 then 7 when p <= 20 then 8 else 9 end,
         case when p = 1 then '1 año' when p <= 5 then p || ' años' when p <= 10 then '6 a 10 años' when p <= 15 then '11 a 15 años'
              when p <= 20 then '16 a 20 años' else 'Más de 20 años' end
$$;

create or replace function public.tablero(p_cementerio integer default null, p_tramite integer default null)
returns jsonb language plpgsql stable set search_path = public as $$
declare r jsonb; anio int := extract(year from current_date)::int; deuda_ini numeric;
begin
  with base as (
    select u.id, u.titular_id, u.vencimiento, c.nombre as cementerio,
           coalesce(u.tarifa_actual, public.tarifa_vigente(u.tramite_tipo_id), 0) as tarifa,
           u.periodos_cobrables_calc as periodos, u.periodos_calc as periodos_total, u.deuda_calc as deuda,
           u.situacion_calc as situacion, k.pagado
    from public.ubicacion u join public.cementerio c on c.id = u.cementerio_id
    left join public.caso k on k.ubicacion_id = u.id
    where (p_cementerio is null or u.cementerio_id = p_cementerio) and (p_tramite is null or u.tramite_tipo_id = p_tramite)
  ), deu as (select * from base where situacion in ('Deudor','Para desafectar') and not coalesce(pagado, false)),
  pag as (
    select b.* from public.boleta b join base on base.id = b.ubicacion_id
    where b.estado = 'Pagada' and b.fecha_pago is not null
  ),
  per as (
    select (d.vencimiento + make_interval(years => d.periodos_total - d.periodos + g))::date as desde, d.tarifa
    from deu d cross join lateral generate_series(0, d.periodos - 1) g
  )
  select jsonb_build_object(
    'total_deuda', coalesce((select sum(deuda) from deu), 0),
    'total_periodos', coalesce((select sum(periodos) from deu), 0),
    'total_deudores', (select count(distinct coalesce(titular_id::text, id::text)) from deu),
    'ubicaciones_deudoras', (select count(*) from deu),
    'pagados_sin_conciliar', (select count(*) from base where situacion in ('Deudor','Para desafectar') and coalesce(pagado, false)),
    'pago_a_imputar', (select count(*) from base where situacion = 'Al día · pago a imputar'),
    'ingresos_anio', coalesce((select sum(monto) from pag where extract(year from fecha_pago) = anio), 0),
    'boletas_pagadas_anio', (select count(*) from pag where extract(year from fecha_pago) = anio),
    'por_cementerio', coalesce((select jsonb_agg(x order by x.deuda desc) from (
        select cementerio as nombre, sum(deuda) as deuda, count(*) as ubicaciones from deu group by cementerio) x), '[]'::jsonb),
    'antiguedad', coalesce((select jsonb_agg(x order by x.orden) from (
        select a.orden, a.nombre, count(*) as ubicaciones, sum(d.deuda) as deuda
        from deu d cross join lateral public.tramo_antiguedad(d.periodos_total) a group by 1, 2) x), '[]'::jsonb),
    'cobrado_mes', coalesce((select jsonb_agg(x order by x.mes) from (
        select extract(month from fecha_pago)::int as mes, sum(monto) as monto from pag
        where extract(year from fecha_pago) = anio group by 1) x), '[]'::jsonb),
    'deuda_mes', coalesce((select jsonb_agg(x order by x.mes) from (
        select extract(month from desde)::int as mes, sum(tarifa) as monto, count(*) as periodos from per
        where extract(year from desde) = anio and desde <= current_date group by 1) x), '[]'::jsonb),
    'vence_mes', coalesce((select jsonb_agg(x order by x.mes) from (
        select to_char(date_trunc('month', vencimiento), 'YYYY-MM') as mes, sum(tarifa) as monto, count(*) as ubicaciones
        from base where vencimiento >= current_date and vencimiento < (date_trunc('month', current_date) + interval '4 months')
        group by 1) x), '[]'::jsonb)
  ) into r;

  select deuda_total into deuda_ini from public.snapshot_deuda
  where extract(year from fecha) = anio order by fecha limit 1;
  r := r || jsonb_build_object('deuda_inicio_anio', coalesce(deuda_ini, (r->>'total_deuda')::numeric + (r->>'ingresos_anio')::numeric),
                               'deuda_inicio_estimada', deuda_ini is null);
  return r;
end $$;

-- (encolar_envios: «drop table if exists _sel» antes de crear la tabla temporal, aplicado como «encolar_envios_tabla_temporal»)
