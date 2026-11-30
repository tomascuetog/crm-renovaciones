-- tablero(): agrega deuda_mes = deuda generada por mes del año en curso
-- (cada período adeudado se genera en vencimiento + n años; se excluyen los ya marcados como pagados).
create or replace function public.tablero(p_cementerio int default null, p_tramite int default null)
returns jsonb language plpgsql stable set search_path = public as $$
declare r jsonb; anio int := extract(year from current_date)::int; deuda_ini numeric;
begin
  with base as (
    select * from public.v_ubicacion
    where (p_cementerio is null or cementerio_id = p_cementerio) and (p_tramite is null or tramite_tipo_id = p_tramite)
  ), deu as (select * from base where periodos > 0 and not coalesce(pagado, false)),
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
    'pagados_sin_conciliar', (select count(*) from base where periodos > 0 and coalesce(pagado, false)),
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
