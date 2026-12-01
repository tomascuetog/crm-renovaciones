-- Cambio del parámetro de desafectación: actualiza solo la situación, en una sola operación.
create or replace function public.tg_ubicacion_calc() returns trigger
language plpgsql set search_path = public as $$
declare v_dur int; v_tarifa numeric; v_desaf int;
begin
  if coalesce(current_setting('crm.solo_situacion', true), '') = 'on' then return new; end if;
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
  end if;
  return new;
end $$;
revoke execute on function public.tg_parametro_recalcula() from authenticated, anon, public;

-- Historial del titular: solo cambios reales (completar un dato vacío no se registra)
create or replace function public.tg_titular_evento() returns trigger language plpgsql set search_path = public as $$
declare cambios jsonb := '{}'::jsonb;
begin
  if nullif(old.telefono, '') is not null and new.telefono is distinct from old.telefono then cambios := cambios || jsonb_build_object('telefono', jsonb_build_object('antes', old.telefono, 'ahora', new.telefono)); end if;
  if nullif(old.email, '') is not null and new.email is distinct from old.email then cambios := cambios || jsonb_build_object('email', jsonb_build_object('antes', old.email, 'ahora', new.email)); end if;
  if nullif(old.domicilio, '') is not null and new.domicilio is distinct from old.domicilio then cambios := cambios || jsonb_build_object('domicilio', jsonb_build_object('antes', old.domicilio, 'ahora', new.domicilio)); end if;
  if cambios <> '{}'::jsonb then
    insert into public.evento (titular_id, tipo, detalle) values (new.id, 'datos', cambios);
  end if;
  return new;
end $$;
