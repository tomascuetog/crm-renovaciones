-- Velocidad: períodos adeudados, deuda y situación quedan guardados en cada nicho
-- (antes se calculaban fila por fila en cada consulta).
-- Se recalculan: al insertar o cambiar el nicho (trigger), cuando cambian la UT o las tarifas
-- (recalcular_tarifas actualiza los nichos y dispara el trigger), cuando cambia el parámetro de
-- desafectación, y todas las noches (los períodos dependen de la fecha).

alter table public.ubicacion
  add column if not exists periodos_calc int not null default 0,
  add column if not exists deuda_calc numeric not null default 0,
  add column if not exists situacion_calc text,
  add column if not exists calc_fecha date;

create or replace function public.tg_ubicacion_calc() returns trigger
language plpgsql set search_path = public as $$
declare v_dur int; v_tarifa numeric; v_desaf int;
begin
  select duracion_meses into v_dur from public.tramite_tipo where id = new.tramite_tipo_id;
  new.periodos_calc := public.periodos_adeudados(new.vencimiento, coalesce(v_dur, 12));
  v_tarifa := coalesce(new.tarifa_actual, public.tarifa_vigente(new.tramite_tipo_id), 0);
  new.deuda_calc := case when new.pago_a_imputar or new.renovo_en is not null then 0 else v_tarifa * new.periodos_calc end;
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
-- El nombre empieza con «z» para que corra después de ubicacion_tarifa (los triggers se ejecutan en orden alfabético)
create trigger ubicacion_zcalc before insert or update on public.ubicacion
  for each row execute function public.tg_ubicacion_calc();
revoke execute on function public.tg_ubicacion_calc() from authenticated, anon, public;

-- Recalcula los nichos cuyo cálculo es de otro día (o todos)
create or replace function public.recalcular_deuda(p_todos boolean default false) returns int
language plpgsql set search_path = public as $$
declare n int;
begin
  update public.ubicacion set calc_fecha = null where p_todos or calc_fecha is distinct from current_date;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.tg_parametro_recalcula() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.clave = 'anios_desafectar' and new.valor is distinct from old.valor then perform public.recalcular_deuda(true); end if;
  return new;
end $$;
create trigger parametro_recalcula after update on public.parametro for each row execute function public.tg_parametro_recalcula();
revoke execute on function public.tg_parametro_recalcula() from authenticated, anon, public;

-- Todas las noches a las 00:05 (hora Argentina = 03:05 UTC)
select cron.schedule('recalcular_deuda_diario', '5 3 * * *', $$select public.recalcular_deuda(false)$$);

-- Índices para listas, filtros y búsqueda
create extension if not exists pg_trgm with schema extensions;
create index if not exists ubicacion_situacion_deuda_idx on public.ubicacion (situacion_calc, deuda_calc desc, id_externo);
create index if not exists ubicacion_cementerio_idx on public.ubicacion (cementerio_id);
create index if not exists ubicacion_id_externo_trgm on public.ubicacion using gin (id_externo extensions.gin_trgm_ops);
create index if not exists titular_apellido_trgm on public.titular using gin (apellido extensions.gin_trgm_ops);
create index if not exists titular_nombre_trgm on public.titular using gin (nombre extensions.gin_trgm_ops);
create index if not exists titular_dni_trgm on public.titular using gin (dni extensions.gin_trgm_ops);
create index if not exists contacto_ubicacion_idx on public.contacto (ubicacion_id, fecha desc, id desc);

-- La vista usa los valores guardados (mismas columnas, mismo orden)
create or replace view public.v_ubicacion with (security_invoker = true) as
select
  u.id, u.id_externo, u.cementerio_id, c.nombre as cementerio, u.galeria_seccion, u.fila, u.numero, u.tipo,
  u.tramite_tipo_id, tt.nombre as tramite, u.vencimiento,
  (u.vencimiento - current_date) as dias,
  t.id as titular_id, t.apellido, t.nombre, t.dni, t.email, t.telefono, t.domicilio,
  coalesce(u.tarifa_actual, public.tarifa_vigente(u.tramite_tipo_id), 0) as tarifa,
  u.periodos_calc as periodos,
  u.deuda_calc as deuda,
  k.contactado, k.contacto_canal, k.contacto_fecha, k.quiere_pagar, k.boleta_emitida, k.boleta_fecha,
  k.pagado, k.pago_fecha, k.estado_final, k.nota, k.updated_at as caso_updated_at,
  (select count(*) from public.contacto ct where ct.ubicacion_id = u.id)::int as contactos_n,
  (select ct.comentario from public.contacto ct where ct.ubicacion_id = u.id order by ct.fecha desc, ct.id desc limit 1) as ultimo_comentario,
  u.sector, u.fila_num, u.fallecidos, u.cant_fallecidos, u.ultimo_pago_fecha, u.ultimo_pago_importe,
  u.pago_a_imputar, u.origen, u.renovo_en, u.ut_anual,
  u.situacion_calc as situacion,
  (select ct.resultado from public.contacto ct where ct.ubicacion_id = u.id order by ct.fecha desc, ct.id desc limit 1) as ultimo_resultado,
  t.tipo_doc, t.estado_dni, t.jubilado
from public.ubicacion u
join public.cementerio c on c.id = u.cementerio_id
join public.tramite_tipo tt on tt.id = u.tramite_tipo_id
left join public.titular t on t.id = u.titular_id
left join public.caso k on k.ubicacion_id = u.id;

-- Cálculo inicial
select public.recalcular_deuda(true);

revoke execute on function public.recalcular_deuda(boolean) from anon, public;
grant execute on function public.recalcular_deuda(boolean) to authenticated;
