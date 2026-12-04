-- Último envío de boleta y de recordatorio por caso: para ver en la lista a quién ya se le mandó y filtrar por fecha.
alter table public.caso add column if not exists ult_boleta_envio timestamptz, add column if not exists ult_recordatorio timestamptz;
create index if not exists caso_ult_boleta_idx on public.caso (ult_boleta_envio);
create index if not exists caso_ult_record_idx on public.caso (ult_recordatorio);

update public.caso k set ult_boleta_envio = x.b, ult_recordatorio = x.r
from (select ubicacion_id, max(created_at) filter (where tipo = 'boleta') b, max(created_at) filter (where tipo = 'recordatorio') r
      from public.envio where estado in ('Pendiente', 'Enviado') group by 1) x
where x.ubicacion_id = k.ubicacion_id;

create or replace view public.v_ubicacion with (security_invoker = true) as
 SELECT u.id, u.id_externo, u.cementerio_id, c.nombre AS cementerio, u.galeria_seccion, u.fila, u.numero, u.tipo,
    u.tramite_tipo_id, tt.nombre AS tramite, u.vencimiento, (u.vencimiento - CURRENT_DATE) AS dias,
    t.id AS titular_id, t.apellido, t.nombre, t.dni, t.email, t.telefono, t.domicilio,
    COALESCE(u.tarifa_actual, tarifa_vigente(u.tramite_tipo_id), (0)::numeric) AS tarifa,
    u.periodos_cobrables_calc AS periodos,
    u.deuda_calc AS deuda,
    k.contactado, k.contacto_canal, k.contacto_fecha, k.quiere_pagar, k.boleta_emitida, k.boleta_fecha,
    k.pagado, k.pago_fecha, k.estado_final, k.nota, k.updated_at AS caso_updated_at,
    ((SELECT count(*) FROM contacto ct WHERE ct.ubicacion_id = u.id))::integer AS contactos_n,
    (SELECT ct.comentario FROM contacto ct WHERE ct.ubicacion_id = u.id ORDER BY ct.fecha DESC, ct.id DESC LIMIT 1) AS ultimo_comentario,
    u.sector, u.fila_num, u.fallecidos, u.cant_fallecidos, u.ultimo_pago_fecha, u.ultimo_pago_importe,
    u.pago_a_imputar, u.origen, u.renovo_en, u.ut_anual, u.situacion_calc AS situacion,
    (SELECT ct.resultado FROM contacto ct WHERE ct.ubicacion_id = u.id ORDER BY ct.fecha DESC, ct.id DESC LIMIT 1) AS ultimo_resultado,
    t.tipo_doc, t.estado_dni, t.jubilado,
    u.periodos_calc AS periodos_total,
    k.ult_boleta_envio, k.ult_recordatorio
   FROM ubicacion u
     JOIN cementerio c ON c.id = u.cementerio_id
     JOIN tramite_tipo tt ON tt.id = u.tramite_tipo_id
     LEFT JOIN titular t ON t.id = u.titular_id
     LEFT JOIN caso k ON k.ubicacion_id = u.id;

-- Días desde una fecha y hora, en días calendario de Buenos Aires (99999 si nunca)
-- Sin SET search_path para que Postgres la pueda «inlinear» en las consultas (no toca tablas)
create or replace function public.dias_desde(t timestamptz) returns int
language sql stable as $$
  select coalesce((now() at time zone 'America/Argentina/Buenos_Aires')::date - (t at time zone 'America/Argentina/Buenos_Aires')::date, 99999)
$$;

-- Pone en cola boletas o recordatorios. Para «todos los del filtro» trabaja de a tramos (p_desde: último id del tramo
-- anterior) para no pasar el tiempo máximo de una consulta; todos los tramos comparten el lote.
-- p_filtro: {modo: 'deudores'|'venc', estado, q, rango, boleta: 'todos'|'sin_enviar'|'enviada',
--            record: 'todos'|'nunca'|'mas_7'|'mas_30'|'ult_7'}
drop function if exists public.encolar_envios(text, uuid[], jsonb);
create or replace function public.encolar_envios(p_tipo text, p_ids uuid[] default null, p_filtro jsonb default null,
                                                 p_lote uuid default null, p_desde uuid default null, p_tramo int default 4000)
returns jsonb language plpgsql set search_path = public as $$
declare v_lote uuid := coalesce(p_lote, gen_random_uuid()); v_modo text; v_estado text; v_q text; v_qd text; v_rango int;
  v_bol text; v_rec text; n_total int; n_ya int; n_sin int; n_sin_boleta int; v_ultimo uuid;
begin
  if p_tipo not in ('boleta', 'recordatorio') then raise exception 'Tipo de envío inválido'; end if;
  if p_ids is null and p_filtro is null then raise exception 'Faltan los nichos'; end if;
  v_modo := coalesce(p_filtro->>'modo', 'deudores');
  v_estado := nullif(p_filtro->>'estado', 'Todos');
  v_q := nullif(trim(regexp_replace(coalesce(p_filtro->>'q', ''), '[%,()]', ' ', 'g')), '');
  v_qd := coalesce(nullif(regexp_replace(coalesce(v_q, ''), '\D', '', 'g'), ''), v_q);
  v_rango := coalesce((p_filtro->>'rango')::int, 90);
  v_bol := coalesce(p_filtro->>'boleta', 'todos');
  v_rec := coalesce(p_filtro->>'record', 'todos');

  drop table if exists _sel;
  create temp table _sel on commit drop as
  select u.id, coalesce(u.tarifa_actual, public.tarifa_vigente(u.tramite_tipo_id), 0) as tarifa, u.deuda_calc, u.periodos_cobrables_calc,
         nullif(trim(t.email), '') as email, nullif(trim(t.telefono), '') as tel,
         case p_tipo when 'boleta' then k.ult_boleta_envio else k.ult_recordatorio end as ult
  from public.ubicacion u
  left join public.titular t on t.id = u.titular_id
  left join public.caso k on k.ubicacion_id = u.id
  where case when p_ids is not null then u.id = any (p_ids)
             when v_modo = 'venc' then u.vencimiento between current_date and current_date + v_rango
             else u.situacion_calc in ('Deudor', 'Para desafectar') end
    and (p_ids is not null or p_desde is null or u.id > p_desde)
    and (p_ids is not null or v_estado is null or k.estado_final = v_estado)
    and (p_ids is not null or v_q is null or t.apellido ilike '%' || v_q || '%' or t.nombre ilike '%' || v_q || '%'
         or t.dni ilike '%' || v_qd || '%' or u.id_externo ilike '%' || v_q || '%')
    and (p_ids is not null or v_bol = 'todos' or (v_bol = 'sin_enviar' and k.ult_boleta_envio is null) or (v_bol = 'enviada' and k.ult_boleta_envio is not null))
    and (p_ids is not null or v_rec = 'todos'
         or (v_rec = 'nunca' and k.ult_recordatorio is null)
         or (v_rec = 'mas_7' and public.dias_desde(k.ult_recordatorio) >= 7)
         or (v_rec = 'mas_30' and public.dias_desde(k.ult_recordatorio) >= 30)
         or (v_rec = 'ult_7' and public.dias_desde(k.ult_recordatorio) < 7))
  order by u.id
  limit case when p_ids is null then p_tramo end;
  select count(*), max(id::text)::uuid into n_total, v_ultimo from _sel;

  -- No se repite lo que ya se mandó hoy
  delete from _sel where public.dias_desde(ult) = 0;
  n_ya := n_total - (select count(*) from _sel);

  insert into public.envio (lote, ubicacion_id, tipo, canal, destino, monto, bui, estado)
  select v_lote, s.id, p_tipo,
         case when s.email is not null and not public.es_mail_relleno(s.email) then 'Mail' when s.tel is not null then 'WhatsApp' end,
         case when s.email is not null and not public.es_mail_relleno(s.email) then lower(s.email) else s.tel end,
         case when v_modo = 'venc' or coalesce(s.periodos_cobrables_calc, 0) = 0 then s.tarifa else s.deuda_calc end,
         (select b.bui from public.boleta b where b.ubicacion_id = s.id and b.estado = 'Pendiente' and b.bui is not null order by b.created_at desc limit 1),
         case when (s.email is null or public.es_mail_relleno(s.email)) and s.tel is null then 'Sin destino' else 'Pendiente' end
  from _sel s;

  -- Fecha del último envío en el caso (sin disparar los efectos del caso: no hay boleta ni historial que generar)
  perform set_config('crm.reinicio', 'on', true);
  update public.caso k set
    ult_boleta_envio = case when p_tipo = 'boleta' then now() else k.ult_boleta_envio end,
    ult_recordatorio = case when p_tipo = 'recordatorio' then now() else k.ult_recordatorio end
  from public.envio e
  where e.lote = v_lote and e.ubicacion_id = k.ubicacion_id and e.estado = 'Pendiente' and e.ubicacion_id in (select id from _sel);
  perform set_config('crm.reinicio', '', true);

  select count(*) filter (where estado = 'Sin destino'), count(*) filter (where p_tipo = 'boleta' and bui is null)
  into n_sin, n_sin_boleta from public.envio where lote = v_lote and ubicacion_id in (select id from _sel);
  return jsonb_build_object('lote', v_lote, 'seleccionados', n_total, 'encolados', n_total - n_ya - n_sin, 'sin_destino', n_sin,
                            'ya_en_cola', n_ya, 'sin_boleta', n_sin_boleta, 'ultimo', v_ultimo,
                            'mas', p_ids is null and n_total = p_tramo);
end $$;
revoke execute on function public.encolar_envios(text, uuid[], jsonb, uuid, uuid, int) from public, anon;
grant execute on function public.encolar_envios(text, uuid[], jsonb, uuid, uuid, int) to authenticated;

-- Tablero: deuda de los nichos con hasta 5 años de atraso (KPI principal) además del total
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
    'deuda_reciente', coalesce((select sum(deuda) from deu where periodos_total <= public.anios_cobrables()), 0),
    'ubicaciones_recientes', (select count(*) from deu where periodos_total <= public.anios_cobrables()),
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


-- Días desde el último recordatorio (99999 si nunca), para filtrar en la lista
create or replace view public.v_ubicacion with (security_invoker = true) as
 SELECT u.id, u.id_externo, u.cementerio_id, c.nombre AS cementerio, u.galeria_seccion, u.fila, u.numero, u.tipo,
    u.tramite_tipo_id, tt.nombre AS tramite, u.vencimiento, (u.vencimiento - CURRENT_DATE) AS dias,
    t.id AS titular_id, t.apellido, t.nombre, t.dni, t.email, t.telefono, t.domicilio,
    COALESCE(u.tarifa_actual, tarifa_vigente(u.tramite_tipo_id), (0)::numeric) AS tarifa,
    u.periodos_cobrables_calc AS periodos,
    u.deuda_calc AS deuda,
    k.contactado, k.contacto_canal, k.contacto_fecha, k.quiere_pagar, k.boleta_emitida, k.boleta_fecha,
    k.pagado, k.pago_fecha, k.estado_final, k.nota, k.updated_at AS caso_updated_at,
    ((SELECT count(*) FROM contacto ct WHERE ct.ubicacion_id = u.id))::integer AS contactos_n,
    (SELECT ct.comentario FROM contacto ct WHERE ct.ubicacion_id = u.id ORDER BY ct.fecha DESC, ct.id DESC LIMIT 1) AS ultimo_comentario,
    u.sector, u.fila_num, u.fallecidos, u.cant_fallecidos, u.ultimo_pago_fecha, u.ultimo_pago_importe,
    u.pago_a_imputar, u.origen, u.renovo_en, u.ut_anual, u.situacion_calc AS situacion,
    (SELECT ct.resultado FROM contacto ct WHERE ct.ubicacion_id = u.id ORDER BY ct.fecha DESC, ct.id DESC LIMIT 1) AS ultimo_resultado,
    t.tipo_doc, t.estado_dni, t.jubilado,
    u.periodos_calc AS periodos_total,
    k.ult_boleta_envio, k.ult_recordatorio,
    public.dias_desde(k.ult_recordatorio) AS dias_desde_recordatorio
   FROM ubicacion u
     JOIN cementerio c ON c.id = u.cementerio_id
     JOIN tramite_tipo tt ON tt.id = u.tramite_tipo_id
     LEFT JOIN titular t ON t.id = u.titular_id
     LEFT JOIN caso k ON k.ubicacion_id = u.id;
