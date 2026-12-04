-- Tablero y Análisis precalculados: la página lee el último resultado guardado (instantáneo) y una tarea
-- lo recalcula cada 5 minutos. Si un filtro nunca se pidió, se calcula en el momento y queda guardado.
create table if not exists public.cache_calculo (
  clave text primary key,
  datos jsonb not null,
  calculado timestamptz not null default now(),
  pedido timestamptz not null default now()
);
alter table public.cache_calculo enable row level security;
create policy "permitidos leen" on public.cache_calculo for select using ((select public.es_permitido()));
create policy "permitidos insertan" on public.cache_calculo for insert with check ((select public.es_permitido()));
create policy "permitidos actualizan" on public.cache_calculo for update using ((select public.es_permitido())) with check ((select public.es_permitido()));
grant select, insert, update on public.cache_calculo to authenticated;

-- El cálculo completo queda con otro nombre
alter function public.tablero(integer, integer) rename to tablero_calc;
alter function public.analisis_deuda(integer, integer) rename to analisis_deuda_calc;
revoke execute on function public.tablero_calc(integer, integer) from public, anon;
revoke execute on function public.analisis_deuda_calc(integer, integer) from public, anon;
grant execute on function public.tablero_calc(integer, integer) to authenticated;
grant execute on function public.analisis_deuda_calc(integer, integer) to authenticated;

create or replace function public.clave_cache(p_tipo text, p_cementerio integer, p_tramite integer) returns text
language sql immutable as $$ select p_tipo || ':' || coalesce(p_cementerio::text, '') || ':' || coalesce(p_tramite::text, '') $$;

create or replace function public.tablero(p_cementerio integer default null, p_tramite integer default null)
returns jsonb language plpgsql set search_path = public as $$
declare v_clave text := public.clave_cache('tablero', p_cementerio, p_tramite); v_datos jsonb; v_cuando timestamptz;
begin
  select datos, calculado into v_datos, v_cuando from public.cache_calculo where clave = v_clave;
  if v_datos is null then
    v_datos := public.tablero_calc(p_cementerio, p_tramite); v_cuando := now();
    insert into public.cache_calculo (clave, datos, calculado, pedido) values (v_clave, v_datos, v_cuando, now())
    on conflict (clave) do update set datos = excluded.datos, calculado = excluded.calculado, pedido = now();
  else
    update public.cache_calculo set pedido = now() where clave = v_clave and pedido < now() - interval '1 minute';
  end if;
  return v_datos || jsonb_build_object('calculado', v_cuando);
end $$;

create or replace function public.analisis_deuda(p_cementerio integer default null, p_tramite integer default null)
returns table(anio integer, mes integer, generados integer, cobrados integer, generado numeric, cobrado numeric, pendiente numeric)
language plpgsql set search_path = public as $$
declare v_clave text := public.clave_cache('analisis', p_cementerio, p_tramite); v_datos jsonb;
begin
  select datos into v_datos from public.cache_calculo where clave = v_clave;
  if v_datos is null then
    select coalesce(jsonb_agg(to_jsonb(x)), '[]'::jsonb) into v_datos from public.analisis_deuda_calc(p_cementerio, p_tramite) x;
    insert into public.cache_calculo (clave, datos) values (v_clave, v_datos)
    on conflict (clave) do update set datos = excluded.datos, calculado = now(), pedido = now();
  else
    update public.cache_calculo set pedido = now() where clave = v_clave and pedido < now() - interval '1 minute';
  end if;
  return query select * from jsonb_to_recordset(v_datos)
    as x(anio integer, mes integer, generados integer, cobrados integer, generado numeric, cobrado numeric, pendiente numeric);
end $$;
grant execute on function public.tablero(integer, integer) to authenticated;
grant execute on function public.analisis_deuda(integer, integer) to authenticated;
revoke execute on function public.tablero(integer, integer) from public, anon;
revoke execute on function public.analisis_deuda(integer, integer) from public, anon;

-- Recalcula lo que se pidió en los últimos 3 días (lo demás se borra: se recalcula si se vuelve a pedir)
create or replace function public.refrescar_cache() returns int
language plpgsql set search_path = public as $$
declare r record; n int := 0; v jsonb; p text[];
begin
  delete from public.cache_calculo where pedido < now() - interval '3 days';
  for r in select clave from public.cache_calculo order by pedido desc loop
    p := string_to_array(r.clave, ':');
    if p[1] = 'tablero' then
      v := public.tablero_calc(nullif(p[2], '')::int, nullif(p[3], '')::int);
    else
      select coalesce(jsonb_agg(to_jsonb(x)), '[]'::jsonb) into v from public.analisis_deuda_calc(nullif(p[2], '')::int, nullif(p[3], '')::int) x;
    end if;
    update public.cache_calculo set datos = v, calculado = now() where clave = r.clave;
    n := n + 1;
  end loop;
  return n;
end $$;
revoke execute on function public.refrescar_cache() from public, anon, authenticated;

-- Primera carga de lo más usado
insert into public.cache_calculo (clave, datos) values (public.clave_cache('tablero', null, null), public.tablero_calc(null, null))
on conflict (clave) do nothing;
insert into public.cache_calculo (clave, datos)
select public.clave_cache('analisis', null, null), coalesce(jsonb_agg(to_jsonb(x)), '[]'::jsonb) from public.analisis_deuda_calc(null, null) x
on conflict (clave) do nothing;

select cron.schedule('refrescar_cache', '*/5 * * * *', 'select public.refrescar_cache()');
