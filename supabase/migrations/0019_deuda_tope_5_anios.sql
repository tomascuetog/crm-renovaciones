-- La deuda se cobra hasta 5 años hacia atrás: más allá ya no se cobra.
-- periodos_calc sigue siendo el atraso real (antigüedad, "Para desafectar");
-- periodos_cobrables_calc = least(atraso, anios_cobrables) y la deuda = tarifa × cobrables.

insert into public.parametro (clave, valor, descripcion)
values ('anios_cobrables', '5', 'Años hacia atrás que se cobran; los períodos más viejos no se cobran')
on conflict (clave) do nothing;

create or replace function public.anios_cobrables() returns int
language sql stable set search_path = public as $$
  select coalesce((select nullif(valor, '')::int from public.parametro where clave = 'anios_cobrables'), 5)
$$;

alter table public.ubicacion add column if not exists periodos_cobrables_calc int;

create or replace function public.tg_ubicacion_calc() returns trigger
language plpgsql set search_path = public as $$
declare v_dur int; v_tarifa numeric; v_desaf int;
begin
  if coalesce(current_setting('crm.solo_situacion', true), '') = 'on' then return new; end if;
  select duracion_meses into v_dur from public.tramite_tipo where id = new.tramite_tipo_id;
  new.periodos_calc := public.periodos_adeudados(new.vencimiento, coalesce(v_dur, 12));
  new.periodos_cobrables_calc := least(new.periodos_calc, public.anios_cobrables());
  v_tarifa := coalesce(new.tarifa_actual, public.tarifa_vigente(new.tramite_tipo_id), 0);
  new.deuda_calc := case when new.pago_a_imputar or new.renovo_en is not null then 0 else v_tarifa * new.periodos_cobrables_calc end;
  select nullif(valor, '')::int into v_desaf from public.parametro where clave = 'anios_desafectar';
  new.situacion_calc := case
    when new.renovo_en is not null then 'Renovó'
    when new.pago_a_imputar then 'Al día · pago a imputar'
    when new.periodos_calc = 0 then 'Por vencer'
    when v_desaf is not null and new.periodos_calc > v_desaf then 'Para desafectar'
    else 'Deudor' end;
  new.calc_fecha := current_date;
  return new;
end $$;

-- Cambiar los años cobrables recalcula todo
create or replace function public.tg_parametro_recalcula() returns trigger
language plpgsql set search_path = public as $$
declare v_desaf int;
begin
  if new.clave = 'anios_desafectar' and new.valor is distinct from old.valor then
    v_desaf := nullif(new.valor, '')::int;
    perform set_config('crm.solo_situacion', 'on', true);
    update public.ubicacion set situacion_calc = case
        when v_desaf is not null and periodos_calc > v_desaf then 'Para desafectar' else 'Deudor' end
      where situacion_calc in ('Deudor', 'Para desafectar')
        and situacion_calc is distinct from (case when v_desaf is not null and periodos_calc > v_desaf then 'Para desafectar' else 'Deudor' end);
    perform set_config('crm.solo_situacion', '', true);
  elsif new.clave = 'anios_cobrables' and new.valor is distinct from old.valor then
    perform public.recalcular_deuda(true);
  end if;
  return new;
end $$;

-- Al pasar a vigente por el padrón, el pago registrado cubre solo lo cobrable
create or replace function public.tg_ubicacion_pasa_vigente() returns trigger
language plpgsql set search_path = public as $$
declare dur int; per_antes int; per_ahora int; b_id uuid; ya_pagado boolean;
begin
  select duracion_meses into dur from public.tramite_tipo where id = new.tramite_tipo_id;
  per_antes := public.periodos_adeudados(old.vencimiento, dur);
  per_ahora := public.periodos_adeudados(new.vencimiento, dur);
  if per_antes > 0 and per_ahora = 0 then
    per_antes := least(per_antes, public.anios_cobrables());
    select pagado into ya_pagado from public.caso where ubicacion_id = new.id;
    if not coalesce(ya_pagado, false) then
      select id into b_id from public.boleta where ubicacion_id = new.id and estado = 'Pendiente' order by created_at desc limit 1;
      if b_id is not null then
        update public.boleta set estado = 'Pagada', fecha_pago = current_date where id = b_id;
      else
        insert into public.boleta (ubicacion_id, monto, periodos, fecha_emision, fecha_pago, estado, origen)
        values (new.id, coalesce(new.tarifa_actual, public.tarifa_vigente(new.tramite_tipo_id), 0) * per_antes, per_antes, current_date, current_date, 'Pagada', 'registro');
      end if;
    end if;
  end if;
  return new;
end $$;

-- Vista: "periodos" pasa a ser lo cobrable; "periodos_total" es el atraso real (al final)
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
    u.periodos_calc AS periodos_total
   FROM ubicacion u
     JOIN cementerio c ON c.id = u.cementerio_id
     JOIN tramite_tipo tt ON tt.id = u.tramite_tipo_id
     LEFT JOIN titular t ON t.id = u.titular_id
     LEFT JOIN caso k ON k.ubicacion_id = u.id;

-- Tablero: deuda generada por mes = solo los períodos cobrables (los últimos);
-- antigüedad por atraso real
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
        select least(periodos_total, 6) as orden,
               case when periodos_total > 5 then 'Más de 5 años' when periodos_total = 1 then '1 año' else periodos_total || ' años' end as nombre,
               count(*) as ubicaciones, sum(deuda) as deuda
        from deu group by 1, 2) x), '[]'::jsonb),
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

-- Análisis: los períodos adeudados que se generan son solo los cobrables (los últimos 5)
create or replace function public.analisis_deuda(p_cementerio integer default null, p_tramite integer default null)
returns table(anio integer, mes integer, generados integer, cobrados integer, generado numeric, cobrado numeric, pendiente numeric)
language sql stable set search_path = public as $$
  with base as (
    select u.id, u.vencimiento, coalesce(u.tarifa_actual, public.tarifa_vigente(u.tramite_tipo_id), 0) as tarifa,
           u.periodos_cobrables_calc as periodos, u.periodos_calc as periodos_total,
           u.situacion_calc as situacion, k.pagado
    from public.ubicacion u left join public.caso k on k.ubicacion_id = u.id
    where u.vencimiento is not null
      and (p_cementerio is null or u.cementerio_id = p_cementerio) and (p_tramite is null or u.tramite_tipo_id = p_tramite)
  ),
  pag as (
    select b.id, b.ubicacion_id, b.monto, greatest(b.periodos, 1) as periodos, b.fecha_pago, b.created_at,
           row_number() over (partition by b.ubicacion_id order by b.fecha_pago desc, b.created_at desc) as rn
    from public.boleta b join base u on u.id = b.ubicacion_id
    where b.estado = 'Pagada'
  ),
  actual as (
    select p.* from pag p join base u on u.id = p.ubicacion_id where u.periodos > 0 and u.pagado and p.rn = 1
  ),
  hist as (
    select p.*, u.vencimiento,
           coalesce(sum(p.periodos) over (partition by p.ubicacion_id order by p.fecha_pago desc, p.created_at desc
                                          rows between unbounded preceding and 1 preceding), 0) as antes
    from pag p join base u on u.id = p.ubicacion_id
    where not exists (select 1 from actual a where a.id = p.id)
  ),
  per as (
    select (u.vencimiento + make_interval(years => u.periodos_total - u.periodos + g))::date as desde,
           a.id is not null as es_cobrado,
           case when a.id is not null then a.monto / u.periodos else u.tarifa end as monto
    from base u
    cross join lateral generate_series(0, u.periodos - 1) g
    left join actual a on a.ubicacion_id = u.id
    where u.periodos > 0 and u.situacion in ('Deudor','Para desafectar')
    union all
    select (h.vencimiento - make_interval(years => (h.antes + g + 1)::int))::date, true, h.monto / h.periodos
    from hist h cross join lateral generate_series(0, h.periodos - 1) g
  )
  select extract(year from desde)::int, extract(month from desde)::int,
         count(*)::int, (count(*) filter (where es_cobrado))::int,
         round(sum(monto), 2), round(coalesce(sum(monto) filter (where es_cobrado), 0), 2), round(coalesce(sum(monto) filter (where not es_cobrado), 0), 2)
  from per
  where desde <= current_date
  group by 1, 2
  order by 1, 2;
$$;

revoke execute on function public.tg_ubicacion_calc() from public, anon, authenticated;
revoke execute on function public.tg_parametro_recalcula() from public, anon, authenticated;
revoke execute on function public.tg_ubicacion_pasa_vigente() from public, anon, authenticated;
grant execute on function public.anios_cobrables() to authenticated;

-- Corte de Chacarita/Recoleta: la base es del 19/11/2026
update public.importacion set fecha_corte = '2026-11-19' where tipo = 'dgceme' and fecha_corte = '2026-12-01';

-- Recalcular todo con el tope
select public.recalcular_deuda(true);

-- Lista de Deudores ordenada por deuda (muchos empates en 5 × tarifa)
create index if not exists ubicacion_deudores_deuda_idx on public.ubicacion (deuda_calc desc, id_externo)
  where situacion_calc in ('Deudor', 'Para desafectar');
