-- La base DGCEME puede traer el número de trámite SICBA a pagar de cada nicho (Trámite Emisor de la boleta).
-- Se guarda en ubicacion.nro_sicba; si el archivo no lo trae, se conserva el que ya había.
create or replace function public.importar_dgceme(filas jsonb, p_aplicar boolean default false, p_corte bigint default null)
returns jsonb language plpgsql set search_path = public as $$
declare
  f jsonb; n int := 0;
  nuevos int := 0; actualizados int := 0; vto_avanzo int := 0; reaparecen int := 0;
  deudores int := 0; por_vencer int := 0; a_imputar int := 0; sin_contacto int := 0; con_sicba int := 0;
  errores jsonb := '[]'::jsonb;
  v_id text; v_cem int; v_tra int; v_tit uuid; v_ub record; v_venc date; v_dni text; v_fila int; v_partes text[];
  v_tel text; v_mail text; v_imputar boolean; v_dom text; v_nueva uuid; v_sicba text;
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
      v_sicba := nullif(regexp_replace(coalesce(f->>'sicba', ''), '\s', '', 'g'), '');
      if v_sicba is not null then con_sicba := con_sicba + 1; end if;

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

        v_tit := v_ub.titular_id;
        if v_tit is null and v_dni is not null then select id into v_tit from public.titular where dni = v_dni; end if;
        if v_tit is null then
          insert into public.titular (apellido, nombre, dni, tipo_doc, estado_dni, domicilio, telefono, email)
          values (coalesce(nullif(trim(f->>'apellido'), ''), 'Sin nombre'), coalesce(trim(f->>'nombre'), ''), v_dni,
                  nullif(trim(f->>'tipo_doc'), ''), nullif(f->>'estado_dni', ''), v_dom, v_tel, v_mail)
          returning id into v_tit;
        else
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
          observacion_origen, renovo_en, nro_sicba)
        values (v_id, v_cem, nullif(trim(f->>'sector'), ''), v_partes[2], v_fila, v_partes[3], 'Nicho', v_tra, v_tit,
          v_venc, nullif(trim(f->>'sector'), ''), nullif(trim(f->>'fallecidos'), ''), nullif(f->>'cant_fallecidos', '')::int,
          nullif(f->>'fecha_ultimo_pago', '')::date, nullif(f->>'ultimo_importe', '')::numeric, v_imputar, 'dgceme', p_corte,
          nullif(trim(f->>'observacion'), ''), null, v_sicba)
        on conflict (id_externo) do update set
          cementerio_id = excluded.cementerio_id, galeria_seccion = excluded.galeria_seccion, fila = excluded.fila, fila_num = excluded.fila_num,
          numero = excluded.numero, titular_id = excluded.titular_id, vencimiento = excluded.vencimiento, sector = excluded.sector,
          fallecidos = excluded.fallecidos, cant_fallecidos = excluded.cant_fallecidos, ultimo_pago_fecha = excluded.ultimo_pago_fecha,
          ultimo_pago_importe = excluded.ultimo_pago_importe, pago_a_imputar = excluded.pago_a_imputar, origen = 'dgceme',
          corte_id = excluded.corte_id, observacion_origen = excluded.observacion_origen, renovo_en = null,
          nro_sicba = coalesce(excluded.nro_sicba, ubicacion.nro_sicba)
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
    'deudores', deudores, 'por_vencer', por_vencer, 'pago_a_imputar', a_imputar, 'sin_contacto', sin_contacto, 'con_sicba', con_sicba,
    'errores', errores, 'aplicado', p_aplicar);
end $$;
