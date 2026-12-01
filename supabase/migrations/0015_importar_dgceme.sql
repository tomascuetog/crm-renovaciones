-- Fase 2 · Importación de la base DGCEME (padrón de nichos).

-- Trámite único para los nichos del padrón: la tarifa sale de la ley (UT por fila), no de una tarifa fija.
insert into public.tramite_tipo (nombre, duracion_meses) values ('Arrendamiento de nicho', 12) on conflict (nombre) do nothing;

create or replace function public.tg_caso_efectos() returns trigger language plpgsql set search_path = public as $$
declare
  v record; cambios jsonb := '{}'::jsonb; b_id uuid; v_monto numeric; v_per int;
begin
  -- Reinicio de ciclo (nicho que renovó y vuelve a vencer): no se tocan boletas ni historial del ciclo anterior
  if coalesce(current_setting('crm.reinicio', true), '') = 'on' then return new; end if;
  select * into v from public.v_ubicacion where id = new.ubicacion_id;
  v_per := greatest(coalesce(v.periodos, 0), 1);
  v_monto := coalesce(v.tarifa, 0) * v_per;

  if new.boleta_emitida and not old.boleta_emitida then
    insert into public.boleta (ubicacion_id, monto, periodos, fecha_emision)
    values (new.ubicacion_id, v_monto, v_per, new.boleta_fecha);
  elsif not new.boleta_emitida and old.boleta_emitida then
    update public.boleta set estado = 'Anulada'
    where id = (select id from public.boleta where ubicacion_id = new.ubicacion_id and estado = 'Pendiente' order by created_at desc limit 1);
  elsif new.boleta_emitida and new.boleta_fecha is distinct from old.boleta_fecha then
    update public.boleta set fecha_emision = new.boleta_fecha
    where id = (select id from public.boleta where ubicacion_id = new.ubicacion_id and estado <> 'Anulada' order by created_at desc limit 1);
  end if;

  if new.pagado and not old.pagado then
    select id into b_id from public.boleta where ubicacion_id = new.ubicacion_id and estado = 'Pendiente' order by created_at desc limit 1;
    if b_id is null then
      insert into public.boleta (ubicacion_id, monto, periodos, fecha_emision, fecha_pago, estado)
      values (new.ubicacion_id, v_monto, v_per, coalesce(new.boleta_fecha, new.pago_fecha), new.pago_fecha, 'Pagada');
    else
      update public.boleta set estado = 'Pagada', fecha_pago = new.pago_fecha where id = b_id;
    end if;
  elsif not new.pagado and old.pagado then
    update public.boleta set estado = 'Pendiente', fecha_pago = null
    where id = (select id from public.boleta where ubicacion_id = new.ubicacion_id and estado = 'Pagada' order by fecha_pago desc nulls last limit 1);
  elsif new.pagado and new.pago_fecha is distinct from old.pago_fecha then
    update public.boleta set fecha_pago = new.pago_fecha
    where id = (select id from public.boleta where ubicacion_id = new.ubicacion_id and estado = 'Pagada' order by fecha_pago desc nulls last limit 1);
  end if;

  if new.quiere_pagar is distinct from old.quiere_pagar then cambios := cambios || jsonb_build_object('quiere_pagar', new.quiere_pagar); end if;
  if new.boleta_emitida is distinct from old.boleta_emitida then cambios := cambios || jsonb_build_object('boleta_emitida', new.boleta_emitida, 'monto', v_monto); end if;
  if new.boleta_fecha is distinct from old.boleta_fecha and new.boleta_emitida = old.boleta_emitida then cambios := cambios || jsonb_build_object('boleta_fecha', new.boleta_fecha); end if;
  if new.pagado is distinct from old.pagado then cambios := cambios || jsonb_build_object('pagado', new.pagado, 'pago_fecha', new.pago_fecha); end if;
  if new.pago_fecha is distinct from old.pago_fecha and new.pagado = old.pagado then cambios := cambios || jsonb_build_object('pago_fecha', new.pago_fecha); end if;
  if new.estado_final is distinct from old.estado_final then cambios := cambios || jsonb_build_object('estado_final', new.estado_final); end if;
  if new.nota is distinct from old.nota then cambios := cambios || jsonb_build_object('nota', new.nota); end if;
  if cambios <> '{}'::jsonb then
    insert into public.evento (ubicacion_id, titular_id, tipo, detalle) values (new.ubicacion_id, v.titular_id, 'caso', cambios);
  end if;
  return new;
end $$;

-- Reinicia el caso cuando un nicho que había renovado vuelve a aparecer como vencido (nuevo ciclo)
create or replace function public.reiniciar_caso(p_ubicacion uuid) returns void
language plpgsql set search_path = public as $$
begin
  perform set_config('crm.reinicio', 'on', true);
  update public.caso set quiere_pagar = false, boleta_emitida = false, boleta_fecha = null, pagado = false, pago_fecha = null,
    estado_final = case when contactado then 'En gestión' else 'Pendiente' end
  where ubicacion_id = p_ubicacion;
  perform set_config('crm.reinicio', '', true);
  insert into public.evento (ubicacion_id, tipo, detalle) values (p_ubicacion, 'ciclo_nuevo', '{}'::jsonb);
end $$;

-- Importa un lote de filas de la base DGCEME. p_aplicar = false: solo devuelve el resumen.
-- Campos esperados (ya normalizados por la app): id, cementerio, sector, ubicacion, estado, fecha_vto (ISO),
-- fecha_ultimo_pago (ISO), ultimo_importe (número), cant_fallecidos, fallecidos, apellido, nombre, tipo_doc, nro_doc,
-- estado_dni, telefono, tel_usable, mail, mail_usable, domicilio, cp, localidad, observacion.
create or replace function public.importar_dgceme(filas jsonb, p_aplicar boolean default false, p_corte bigint default null)
returns jsonb language plpgsql set search_path = public as $$
declare
  f jsonb; n int := 0;
  nuevos int := 0; actualizados int := 0; vto_avanzo int := 0; reaparecen int := 0;
  deudores int := 0; por_vencer int := 0; a_imputar int := 0; sin_contacto int := 0;
  errores jsonb := '[]'::jsonb;
  v_id text; v_cem int; v_tra int; v_tit uuid; v_ub record; v_venc date; v_dni text; v_fila int; v_partes text[];
  v_tel text; v_mail text; v_imputar boolean; v_dom text; v_nueva uuid;
begin
  select id into v_tra from public.tramite_tipo where nombre = 'Arrendamiento de nicho';
  for f in select * from jsonb_array_elements(filas) loop
    n := n + 1;
    begin
      v_id := upper(trim(coalesce(f->>'id', '')));
      if v_id = '' then errores := errores || jsonb_build_object('fila', n, 'error', 'Sin ID de nicho'); continue; end if;
      if coalesce(trim(f->>'cementerio'), '') = '' then errores := errores || jsonb_build_object('fila', n, 'id', v_id, 'error', 'Sin cementerio'); continue; end if;
      v_venc := nullif(f->>'fecha_vto', '')::date;
      if v_venc is null then errores := errores || jsonb_build_object('fila', n, 'id', v_id, 'error', 'Sin fecha de vencimiento'); continue; end if;
      v_partes := string_to_array(trim(f->>'ubicacion'), '-');
      v_fila := case when array_length(v_partes, 1) = 3 and v_partes[2] ~ '^\d+$' then v_partes[2]::int end;
      v_imputar := coalesce(f->>'observacion', '') ilike '%pago posterior%';
      v_dni := case when coalesce(f->>'estado_dni', '') like 'Válido%' then nullif(regexp_replace(coalesce(f->>'nro_doc', ''), '\D', '', 'g'), '') end;
      v_tel := case when length(regexp_replace(coalesce(f->>'telefono', ''), '\D', '', 'g')) >= 8 then trim(f->>'telefono') end;
      v_mail := case when f->>'mail_usable' = 'Sí' then lower(trim(f->>'mail')) end;

      select u.id, u.titular_id, u.vencimiento, u.renovo_en into v_ub from public.ubicacion u where u.id_externo = v_id;

      if v_ub.id is null then nuevos := nuevos + 1; else actualizados := actualizados + 1; end if;
      if v_ub.id is not null and v_ub.vencimiento is not null and v_venc > v_ub.vencimiento then vto_avanzo := vto_avanzo + 1; end if;
      if v_ub.renovo_en is not null then reaparecen := reaparecen + 1; end if;
      if v_imputar then a_imputar := a_imputar + 1;
      elsif v_venc >= current_date then por_vencer := por_vencer + 1;
      else deudores := deudores + 1; end if;
      if v_tel is null and v_mail is null then sin_contacto := sin_contacto + 1; end if;

      if p_aplicar then
        insert into public.cementerio (nombre) values (trim(f->>'cementerio')) on conflict (nombre) do nothing;
        select id into v_cem from public.cementerio where nombre = trim(f->>'cementerio');
        v_dom := nullif(concat_ws(', ', nullif(trim(f->>'domicilio'), ''), nullif('CP ' || nullif(trim(f->>'cp'), ''), 'CP '), nullif(trim(f->>'localidad'), '')), '');

        -- Titular: el del nicho si ya existe; si no, por DNI válido; si no, uno nuevo
        v_tit := v_ub.titular_id;
        if v_tit is null and v_dni is not null then select id into v_tit from public.titular where dni = v_dni; end if;
        if v_tit is null then
          insert into public.titular (apellido, nombre, dni, tipo_doc, estado_dni, domicilio, telefono, email)
          values (coalesce(nullif(trim(f->>'apellido'), ''), 'Sin nombre'), coalesce(trim(f->>'nombre'), ''), v_dni,
                  nullif(trim(f->>'tipo_doc'), ''), nullif(f->>'estado_dni', ''), v_dom, v_tel, v_mail)
          returning id into v_tit;
        else
          -- Del registro se actualizan documento y domicilio; los contactos cargados en el CRM no se pisan
          update public.titular set
            dni = coalesce(dni, v_dni),
            tipo_doc = coalesce(nullif(trim(f->>'tipo_doc'), ''), tipo_doc),
            estado_dni = coalesce(nullif(f->>'estado_dni', ''), estado_dni),
            domicilio = coalesce(v_dom, domicilio),
            telefono = coalesce(nullif(telefono, ''), v_tel),
            email = coalesce(nullif(email, ''), v_mail)
          where id = v_tit;
        end if;
        if v_tel is not null then
          insert into public.medio_contacto (titular_id, tipo, valor, origen, principal)
          values (v_tit, 'tel', v_tel, 'registro', not exists (select 1 from public.medio_contacto where titular_id = v_tit and tipo = 'tel'))
          on conflict (titular_id, tipo, valor_norm) do nothing;
        end if;
        if v_mail is not null then
          insert into public.medio_contacto (titular_id, tipo, valor, origen, principal)
          values (v_tit, 'mail', v_mail, 'registro', not exists (select 1 from public.medio_contacto where titular_id = v_tit and tipo = 'mail'))
          on conflict (titular_id, tipo, valor_norm) do nothing;
        end if;

        insert into public.ubicacion (id_externo, cementerio_id, galeria_seccion, fila, fila_num, numero, tipo, tramite_tipo_id, titular_id,
          vencimiento, sector, fallecidos, cant_fallecidos, ultimo_pago_fecha, ultimo_pago_importe, pago_a_imputar, origen, corte_id,
          observacion_origen, renovo_en)
        values (v_id, v_cem, nullif(trim(f->>'sector'), ''), v_partes[2], v_fila, v_partes[3], 'Nicho', v_tra, v_tit,
          v_venc, nullif(trim(f->>'sector'), ''), nullif(trim(f->>'fallecidos'), ''), nullif(f->>'cant_fallecidos', '')::int,
          nullif(f->>'fecha_ultimo_pago', '')::date, nullif(f->>'ultimo_importe', '')::numeric, v_imputar, 'dgceme', p_corte,
          nullif(trim(f->>'observacion'), ''), null)
        on conflict (id_externo) do update set
          cementerio_id = excluded.cementerio_id, galeria_seccion = excluded.galeria_seccion, fila = excluded.fila, fila_num = excluded.fila_num,
          numero = excluded.numero, titular_id = excluded.titular_id, vencimiento = excluded.vencimiento, sector = excluded.sector,
          fallecidos = excluded.fallecidos, cant_fallecidos = excluded.cant_fallecidos, ultimo_pago_fecha = excluded.ultimo_pago_fecha,
          ultimo_pago_importe = excluded.ultimo_pago_importe, pago_a_imputar = excluded.pago_a_imputar, origen = 'dgceme',
          corte_id = excluded.corte_id, observacion_origen = excluded.observacion_origen, renovo_en = null
        returning id into v_nueva;

        if v_ub.id is null then
          insert into public.evento (ubicacion_id, titular_id, tipo, detalle)
          values (v_nueva, v_tit, 'alta', jsonb_build_object('archivo', 'Base DGCEME', 'corte', p_corte, 'pago_a_imputar', v_imputar));
        elsif v_ub.renovo_en is not null then
          perform public.reiniciar_caso(v_ub.id);
        end if;
      end if;
    exception when others then
      errores := errores || jsonb_build_object('fila', n, 'id', v_id, 'error', sqlerrm);
    end;
  end loop;

  return jsonb_build_object('filas', n, 'nuevos', nuevos, 'actualizados', actualizados, 'vto_avanzo', vto_avanzo, 'reaparecen', reaparecen,
    'deudores', deudores, 'por_vencer', por_vencer, 'pago_a_imputar', a_imputar, 'sin_contacto', sin_contacto,
    'errores', errores, 'aplicado', p_aplicar);
end $$;

-- Cierra un corte: los nichos DGCEME de esos cementerios que no vinieron en este corte dejaron de deber → «Renovó».
-- Si debían, se registra el pago como boleta de origen «registro» (para el Análisis de deuda).
create or replace function public.cerrar_corte_dgceme(p_corte bigint, p_cementerios text[], p_aplicar boolean default false)
returns jsonb language plpgsql set search_path = public as $$
declare v_fecha date; n int := 0; r record;
begin
  select coalesce(fecha_corte, created_at::date) into v_fecha from public.importacion where id = p_corte;
  for r in
    select v.id, v.deuda, v.periodos from public.v_ubicacion v join public.ubicacion u on u.id = v.id
    where u.origen = 'dgceme' and u.renovo_en is null and u.corte_id is distinct from p_corte and v.cementerio = any (p_cementerios)
  loop
    n := n + 1;
    if p_aplicar then
      if r.deuda > 0 and not exists (select 1 from public.caso where ubicacion_id = r.id and pagado) then
        insert into public.boleta (ubicacion_id, monto, periodos, fecha_emision, fecha_pago, estado, origen)
        values (r.id, r.deuda, r.periodos, v_fecha, v_fecha, 'Pagada', 'registro');
      end if;
      update public.ubicacion set renovo_en = v_fecha where id = r.id;
      insert into public.evento (ubicacion_id, tipo, detalle) values (r.id, 'renovo', jsonb_build_object('corte', p_corte, 'fecha', v_fecha));
    end if;
  end loop;
  return jsonb_build_object('renovaron', n, 'aplicado', p_aplicar);
end $$;

revoke execute on function public.importar_dgceme(jsonb, boolean, bigint) from anon, public;
grant execute on function public.importar_dgceme(jsonb, boolean, bigint) to authenticated;
revoke execute on function public.cerrar_corte_dgceme(bigint, text[], boolean) from anon, public;
grant execute on function public.cerrar_corte_dgceme(bigint, text[], boolean) to authenticated;
revoke execute on function public.reiniciar_caso(uuid) from anon, public;
grant execute on function public.reiniciar_caso(uuid) to authenticated;
