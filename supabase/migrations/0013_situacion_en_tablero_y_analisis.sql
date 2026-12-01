-- Tablero y Análisis: solo cuentan como deuda los nichos en situación «Deudor» o «Para desafectar»
-- (no «Al día · pago a imputar» ni «Renovó»).
create or replace function public.tablero(p_cementerio int default null, p_tramite int default null)
returns jsonb language plpgsql stable set search_path = public as $$
declare r jsonb; anio int := extract(year from current_date)::int; deuda_ini numeric;
begin
  with base as (
    select * from public.v_ubicacion
    where (p_cementerio is null or cementerio_id = p_cementerio) and (p_tramite is null or tramite_tipo_id = p_tramite)
  ), deu as (select * from base where situacion in ('Deudor','Para desafectar') and not coalesce(pagado, false)),
  pag as (
    select b.* from public.boleta b join base on base.id = b.ubicacion_id
    where b.estado = 'Pagada' and b.fecha_pago is not null
  ),
  per as (
    select (d.vencimiento + make_interval(years => g))::date as desde, d.tarifa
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
        select least(periodos, 4) as orden, case when periodos >= 4 then '4+ años' when periodos = 1 then '1 año' else periodos || ' años' end as nombre,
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
revoke execute on function public.tablero(int, int) from anon, public;
grant execute on function public.tablero(int, int) to authenticated;

create or replace function public.analisis_deuda(p_cementerio int default null, p_tramite int default null)
returns table (anio int, mes int, generados int, cobrados int, generado numeric, cobrado numeric, pendiente numeric)
language sql stable set search_path = public as $$
  with base as (
    select * from public.v_ubicacion
    where vencimiento is not null
      and (p_cementerio is null or cementerio_id = p_cementerio) and (p_tramite is null or tramite_tipo_id = p_tramite)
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
    select (u.vencimiento + make_interval(years => g))::date as desde,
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
revoke execute on function public.analisis_deuda(int, int) from anon, public;
grant execute on function public.analisis_deuda(int, int) to authenticated;

