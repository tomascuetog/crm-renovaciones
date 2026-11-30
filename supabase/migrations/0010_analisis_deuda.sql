-- Análisis de deuda por período de origen + boletas de origen «registro».
-- (Aplicada como «analisis_deuda_funcion» y «boleta_origen_registro».)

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
    where u.periodos > 0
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

-- Si el export trae vigente una ubicación que debía y el CRM no tenía el pago: se registra como boleta pagada (origen «registro»)
create or replace function public.tg_ubicacion_pasa_vigente() returns trigger
language plpgsql set search_path = public as $$
declare dur int; per_antes int; per_ahora int; b_id uuid; ya_pagado boolean;
begin
  select duracion_meses into dur from public.tramite_tipo where id = new.tramite_tipo_id;
  per_antes := public.periodos_adeudados(old.vencimiento, dur);
  per_ahora := public.periodos_adeudados(new.vencimiento, dur);
  if per_antes > 0 and per_ahora = 0 then
    select pagado into ya_pagado from public.caso where ubicacion_id = new.id;
    if not coalesce(ya_pagado, false) then
      select id into b_id from public.boleta where ubicacion_id = new.id and estado = 'Pendiente' order by created_at desc limit 1;
      if b_id is not null then
        update public.boleta set estado = 'Pagada', fecha_pago = current_date where id = b_id;
      else
        insert into public.boleta (ubicacion_id, monto, periodos, fecha_emision, fecha_pago, estado, origen)
        values (new.id, coalesce(public.tarifa_vigente(new.tramite_tipo_id), 0) * per_antes, per_antes, current_date, current_date, 'Pagada', 'registro');
      end if;
    end if;
  end if;
  return new;
end $$;
revoke execute on function public.tg_ubicacion_pasa_vigente() from anon, public;
create trigger ubicacion_pasa_vigente after update of vencimiento on public.ubicacion
  for each row when (old.vencimiento is distinct from new.vencimiento) execute function public.tg_ubicacion_pasa_vigente();

alter table public.boleta drop constraint boleta_origen_check;
alter table public.boleta add constraint boleta_origen_check check (origen in ('manual','ws','registro'));
