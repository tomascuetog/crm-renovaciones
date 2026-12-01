-- Fase 4: planilla «Llamados a deudores» como historial del CRM.
-- Cada fila es un nicho: el llamado pasa a ser un contacto con resultado, la boleta BUI/SICBA una boleta,
-- y los teléfonos y mails nuevos se suman al titular. Lo que no está en el padrón DGCEME se crea:
-- «Renovó» si su galería está en el padrón, «Sin padrón» si la galería no vino en la base.

alter table public.boleta drop constraint boleta_origen_check;
alter table public.boleta add constraint boleta_origen_check check (origen in ('manual', 'ws', 'registro', 'llamados'));
create index if not exists boleta_bui_idx on public.boleta (ubicacion_id, bui);
create index if not exists contacto_ubicacion_fecha_idx on public.contacto (ubicacion_id, fecha);

-- Situación «Sin padrón»: no está en la base DGCEME y su galería tampoco; no suma deuda.
create or replace function public.tg_ubicacion_calc() returns trigger
language plpgsql set search_path = public as $$
declare v_dur int; v_tarifa numeric; v_desaf int; v_sin_padron boolean;
begin
  if coalesce(current_setting('crm.solo_situacion', true), '') = 'on' then return new; end if;
  select duracion_meses into v_dur from public.tramite_tipo where id = new.tramite_tipo_id;
  v_sin_padron := new.origen = 'sin_padron' and new.renovo_en is null;
  new.periodos_calc := public.periodos_adeudados(new.vencimiento, coalesce(v_dur, 12));
  new.periodos_cobrables_calc := least(new.periodos_calc, public.anios_cobrables());
  v_tarifa := coalesce(new.tarifa_actual, public.tarifa_vigente(new.tramite_tipo_id), 0);
  new.deuda_calc := case when new.pago_a_imputar or new.renovo_en is not null or v_sin_padron then 0
                         else v_tarifa * new.periodos_cobrables_calc end;
  select nullif(valor, '')::int into v_desaf from public.parametro where clave = 'anios_desafectar';
  new.situacion_calc := case
    when new.renovo_en is not null then 'Renovó'
    when v_sin_padron then 'Sin padrón'
    when new.pago_a_imputar then 'Al día · pago a imputar'
    when new.periodos_calc = 0 then 'Por vencer'
    when v_desaf is not null and new.periodos_calc > v_desaf then 'Para desafectar'
    else 'Deudor' end;
  new.calc_fecha := current_date;
  return new;
end $$;

-- Fecha en formato ISO o d/m/aa(aa); null si no es fecha
create or replace function public.fecha_ar(t text) returns date
language plpgsql immutable set search_path = public as $$
declare m text[]; y int;
begin
  t := trim(coalesce(t, ''));
  if t ~ '^\d{4}-\d{2}-\d{2}' then return left(t, 10)::date; end if;
  m := regexp_match(t, '^(\d{1,2})/(\d{1,2})/(\d{2}|\d{4})$');
  if m is null then return null; end if;
  y := m[3]::int; if y < 100 then y := y + 2000; end if;
  return make_date(y, m[2]::int, m[1]::int);
exception when others then return null;
end $$;

create or replace function public.es_mail_relleno(m text) returns boolean
language sql immutable set search_path = public as $$
  select lower(coalesce(m, '')) ~ '^(no|sin)[._-]?(declara|posee|tiene|informa|mail|correo|dato|aporta|registra|figura)|^(nodeclara|noposee|notiene|noinforma|sinmail|nomail|ninguno)@'
$$;

-- Clasifica el texto libre del resultado del llamado en la lista de resultados del CRM
create or replace function public.clasificar_resultado(t text) returns text
language plpgsql immutable set search_path = public as $$
declare s text;
begin
  s := btrim(regexp_replace(lower(coalesce(t, '')), '\s+', ' ', 'g'), ' .-');
  s := replace(replace(replace(replace(replace(s, 'ñ', 'n'), 'á', 'a'), 'é', 'e'), 'ó', 'o'), 'ú', 'u');
  if s = '' then return null; end if;
  if s ~ '(ya pag|ya abon|\ypagad[oa]|imputar|abonad[oa] en (?!ser))' then return 'Pagó'; end if;
  if s ~ '(no renueva|no quiere|no va a (renovar|pagar)|traslad|retir)' or (s ~ 'cremac' and s !~ '\y(abona|paga|pagan)\y') then return 'No renueva'; end if;
  if s ~ '(no corresponde|no pertene|no peretene|abonado en ser|cliente en ser|no existe|equivocad|fuera de serv|sin servicio|no disponible|numero inexistente|incorrect|erroneo|no es (el|la)|no lo conoce|no la conoce|cambio de numero)' then return 'Número inválido'; end if;
  if s ~ '(sin tel|sin num|no hay num|no num|no tiene (num|cel|tel)|sin cel|sin contacto|noticedula)' then return 'Sin teléfono'; end if;
  if s ~ '(presencial|se acerca|vienen? (al|a la|a |el |personal)|se presenta|pasa por)' then return 'Va presencial'; end if;
  if s ~ '\y(un|uno|dos|tres|cuatro|cinco|[1-5])\s*a(n)?os?' or s ~ '(abona|quiere pagar|pagara|enviar boleta|mandar boleta|boleta)' then return 'Quiere pagar'; end if;
  if s ~ '\$\s?\d' then return 'Quiere pagar'; end if;
  if s ~ '(no resp|no atiend|no contest|buzon|contestador|cort[ao]|ocupado|apagad|fuera de area)' then return 'No atiende'; end if;
  if s ~ '(volver a llamar|llamar (mas tarde|despues|luego)|rellamar|llamar el|se va (a )?comunicar|va a llamar)' then return 'Volver a llamar'; end if;
  return 'Otro';
end $$;

-- Años mencionados en el comentario («abona 2 años»)
create or replace function public.anios_en_texto(t text) returns int
language sql immutable set search_path = public as $$
  select case m[1] when 'un' then 1 when 'uno' then 1 when 'dos' then 2 when 'tres' then 3 when 'cuatro' then 4 when 'cinco' then 5
                   else nullif(m[1], '')::int end
  from (select regexp_match(replace(lower(coalesce(t, '')), 'ñ', 'n'), '\y(un|uno|dos|tres|cuatro|cinco|[1-5])\s*a(n)?os?') as m) x
$$;

create or replace function public.monto_ar(t text) returns numeric
language sql immutable set search_path = public as $$
  select case when v ~ '^\d+(\.\d+)?$' then v::numeric end
  from (select replace(replace(regexp_replace(trim(coalesce(t, '')), '[$\s]', '', 'g'), '.', ''), ',', '.') as v) x
$$;

create or replace function public.importar_llamados(filas jsonb, p_aplicar boolean default false, p_import bigint default null,
                                                    p_fecha_def date default null, p_archivo text default 'Planilla de llamados')
returns jsonb language plpgsql set search_path = public as $$
declare
  f jsonb; n int := 0; errores jsonb := '[]'::jsonb;
  cruzan int := 0; renovaron int := 0; sin_padron int := 0; contactos int := 0; contactos_ya int := 0;
  boletas int := 0; boletas_pagadas int := 0; boletas_ya int := 0; tels_nuevos int := 0; mails_nuevos int := 0;
  resultados jsonb := '{}'::jsonb;
  v_tra int; v_corte date; v_cubiertas text[];
  v_id text; v_gal text; v_sector text; v_cem text; v_cem_id int; v_ub record; v_tipo text; v_tit uuid; v_ubid uuid;
  v_vto date; v_llam date; v_res text; v_coment text; v_tels text[]; v_mails text[]; v_x text; v_dni text; v_dom text;
  v_buis text[]; v_sicbas text[]; v_montos text[]; v_i int; v_bui text; v_sicba text; v_monto numeric; v_per int;
  v_vencb date; v_emision date; v_pagada boolean; v_fpago date; v_sit text; v_tarifa numeric; v_ult date;
  v_alguna_pagada boolean; v_fpago_caso date; v_hizo jsonb; v_cnt int;
begin
  select id into v_tra from public.tramite_tipo where nombre = 'Arrendamiento de nicho';
  select max(fecha_corte) into v_corte from public.importacion where tipo = 'dgceme';
  v_corte := coalesce(v_corte, current_date);
  select array_agg(distinct c.nombre || '|' || u.sector) into v_cubiertas
  from public.ubicacion u join public.cementerio c on c.id = u.cementerio_id where u.origen = 'dgceme' and u.sector is not null;
  if p_aplicar then
    perform set_config('crm.migrando', 'on', true);   -- sin evento por cada contacto: va uno resumido por nicho
    perform set_config('crm.reinicio', 'on', true);   -- la boleta se carga acá, no la genera el caso
  end if;

  for f in select * from jsonb_array_elements(filas) loop
    n := n + 1;
    begin
      v_gal := upper(regexp_replace(coalesce(f->>'galeria', ''), '\s', '', 'g'));
      v_id := upper(regexp_replace(coalesce(f->>'unido', ''), '\s', '', 'g'));
      if v_id = '' then errores := errores || jsonb_build_object('fila', n, 'error', 'Sin ubicación (Unido)'); continue; end if;
      if v_gal = '' then v_gal := split_part(v_id, '-', 1); end if;
      if v_gal like 'GP%' then v_cem := 'Flores'; v_sector := v_gal; else v_cem := 'Chacarita'; v_sector := 'G' || v_gal; end if;
      v_id := case v_cem when 'Flores' then 'FLO-' else 'CHA-' end || v_id;
      v_vto := public.fecha_ar(f->>'vto');
      v_llam := public.fecha_ar(f->>'llamado');
      v_res := public.clasificar_resultado(f->>'revision');
      v_coment := nullif(concat_ws(' · ', nullif(trim(f->>'revision'), ''), nullif(trim(f->>'notif'), ''),
                    case when trim(coalesce(f->>'vencimiento', '')) <> '' and public.fecha_ar(f->>'vencimiento') is null then trim(f->>'vencimiento') end), '');
      if v_llam is null and v_coment is not null then v_coment := v_coment || ' (sin fecha en la planilla)'; end if;
      v_tels := array(select distinct y from (select btrim(regexp_replace(regexp_replace(x, '[^0-9 ()+-]', '', 'g'), '\s+', ' ', 'g')) y
                      from regexp_split_to_table(coalesce(f->>'telefono', ''), '\s*/\s*') x) z
                      where length(regexp_replace(y, '\D', '', 'g')) between 8 and 13);
      v_mails := array(select distinct lower(m[1]) from regexp_matches(concat_ws(' ', f->>'email', f->>'mail', f->>'notif'),
                        '([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})', 'g') m where not public.es_mail_relleno(m[1]));

      select u.id, u.titular_id, u.situacion_calc, u.ultimo_pago_fecha, u.tarifa_actual into v_ub from public.ubicacion u where u.id_externo = v_id;
      if v_ub.id is not null then v_tipo := 'cruza'; cruzan := cruzan + 1;
      elsif v_cem || '|' || v_sector = any (coalesce(v_cubiertas, '{}')) then v_tipo := 'renovo'; renovaron := renovaron + 1;
      else v_tipo := 'sin_padron'; sin_padron := sin_padron + 1; end if;
      if v_ub.id is null and v_vto is null then
        errores := errores || jsonb_build_object('fila', n, 'id', v_id, 'error', 'Sin fecha de vencimiento'); continue;
      end if;
      resultados := jsonb_set(resultados, array[coalesce(v_res, 'Sin resultado')], to_jsonb(coalesce((resultados->>coalesce(v_res, 'Sin resultado'))::int, 0) + 1));
      v_hizo := '{}'::jsonb;

      -- 1. Nicho y titular
      v_tit := v_ub.titular_id; v_ubid := v_ub.id;
      if v_ub.id is null and p_aplicar then
        v_dni := nullif(regexp_replace(coalesce(f->>'dni', ''), '\D', '', 'g'), '');
        v_dni := case when length(ltrim(v_dni, '0')) between 6 and 8 then ltrim(v_dni, '0') end;
        if v_dni is not null then select id into v_tit from public.titular where dni = v_dni limit 1; end if;
        if v_tit is null then
          v_dom := nullif(concat_ws(', ',
                     nullif(trim(concat_ws(' ', nullif(trim(f->>'calle'), ''), nullif(trim(f->>'numero'), ''),
                                           nullif('piso ' || nullif(trim(f->>'piso'), ''), 'piso '), nullif('dto ' || nullif(trim(f->>'dpto'), ''), 'dto '))), ''),
                     nullif('CP ' || nullif(trim(f->>'cp'), ''), 'CP '), nullif(trim(f->>'localidad'), '')), '');
          insert into public.titular (apellido, nombre, dni, estado_dni, domicilio, telefono, email)
          values (coalesce(nullif(trim(f->>'apellido'), ''), 'Sin nombre'), coalesce(trim(f->>'nombre'), ''), v_dni,
                  case when v_dni is null then 'Sin DNI' when length(v_dni) = 6 then 'Válido (6 dígitos)' else 'Válido' end,
                  v_dom, v_tels[1], v_mails[1])
          returning id into v_tit;
        end if;
        select id into v_cem_id from public.cementerio where nombre = v_cem;
        insert into public.ubicacion (id_externo, cementerio_id, galeria_seccion, sector, fila, fila_num, numero, tipo, tramite_tipo_id, titular_id,
          vencimiento, fallecidos, cant_fallecidos, origen, renovo_en, observacion_origen)
        values (v_id, v_cem_id, v_sector, v_sector, split_part(v_id, '-', 3), nullif(regexp_replace(split_part(v_id, '-', 3), '\D', '', 'g'), '')::int,
          split_part(v_id, '-', 4), 'Nicho', v_tra, v_tit, v_vto,
          nullif(trim(concat_ws(' ', nullif(trim(f->>'fal_apellido'), ''), nullif(trim(f->>'fal_nombre'), ''))), ''),
          case when trim(coalesce(f->>'fal_apellido', '')) <> '' then 1 end,
          'sin_padron', case when v_tipo = 'renovo' then v_corte end,
          case when v_tipo = 'renovo' then p_archivo || ': no figura en el padrón DGCEME del ' || to_char(v_corte, 'DD/MM/YYYY') || ', renovó'
               else p_archivo || ': su galería no vino en el padrón DGCEME' end)
        on conflict (id_externo) do nothing
        returning id into v_ubid;
        if v_ubid is null then select id, titular_id into v_ubid, v_tit from public.ubicacion where id_externo = v_id; end if;
        insert into public.evento (ubicacion_id, titular_id, tipo, detalle)
        values (v_ubid, v_tit, 'alta', jsonb_build_object('archivo', p_archivo, 'situacion', case when v_tipo = 'renovo' then 'Renovó' else 'Sin padrón' end));
      elsif v_tit is not null and p_aplicar then
        update public.titular set telefono = coalesce(nullif(telefono, ''), v_tels[1]), email = coalesce(nullif(email, ''), v_mails[1])
        where id = v_tit and ((coalesce(telefono, '') = '' and v_tels[1] is not null) or (coalesce(email, '') = '' and v_mails[1] is not null));
      end if;

      -- 2. Teléfonos y mails nuevos
      foreach v_x in array v_tels loop
        if v_tit is null or not exists (select 1 from public.medio_contacto where titular_id = v_tit and tipo = 'tel' and valor_norm = regexp_replace(v_x, '\D', '', 'g')) then
          tels_nuevos := tels_nuevos + 1;
          if p_aplicar then
            insert into public.medio_contacto (titular_id, tipo, valor, origen, principal)
            values (v_tit, 'tel', v_x, 'llamados', not exists (select 1 from public.medio_contacto where titular_id = v_tit and tipo = 'tel'))
            on conflict (titular_id, tipo, valor_norm) do nothing;
          end if;
        end if;
      end loop;
      foreach v_x in array v_mails loop
        if v_tit is null or not exists (select 1 from public.medio_contacto where titular_id = v_tit and tipo = 'mail' and valor_norm = v_x) then
          mails_nuevos := mails_nuevos + 1;
          if p_aplicar then
            insert into public.medio_contacto (titular_id, tipo, valor, origen, principal)
            values (v_tit, 'mail', v_x, 'llamados', not exists (select 1 from public.medio_contacto where titular_id = v_tit and tipo = 'mail'))
            on conflict (titular_id, tipo, valor_norm) do nothing;
          end if;
        end if;
      end loop;

      -- 3. El llamado como contacto
      if v_llam is not null or v_coment is not null then
        if v_ubid is not null and exists (select 1 from public.contacto where ubicacion_id = v_ubid and usuario_email = p_archivo
                                           and fecha = coalesce(v_llam, p_fecha_def, current_date) and comentario is not distinct from v_coment) then
          contactos_ya := contactos_ya + 1;
        else
          contactos := contactos + 1;
          if p_aplicar then
            insert into public.contacto (ubicacion_id, fecha, canal, comentario, resultado, medio_valor, usuario_email)
            values (v_ubid, coalesce(v_llam, p_fecha_def, current_date), 'Teléfono', v_coment, v_res, v_tels[1], p_archivo);
            v_hizo := v_hizo || jsonb_build_object('fecha', coalesce(v_llam, p_fecha_def), 'resultado', v_res, 'comentario', v_coment);
            -- El número que atendió pasa a ser el principal del titular
            if v_res in ('Quiere pagar', 'Va presencial', 'Volver a llamar', 'Pagó', 'No renueva') and v_tels[1] is not null and v_tit is not null then
              update public.medio_contacto set principal = (valor_norm = regexp_replace(v_tels[1], '\D', '', 'g'))
              where titular_id = v_tit and tipo = 'tel' and principal is distinct from (valor_norm = regexp_replace(v_tels[1], '\D', '', 'g'));
              update public.titular set telefono = v_tels[1]
              where id = v_tit and regexp_replace(coalesce(telefono, ''), '\D', '', 'g') <> regexp_replace(v_tels[1], '\D', '', 'g');
            end if;
          end if;
        end if;
      end if;

      -- 4. Boletas BUI / SICBA
      v_buis := regexp_split_to_array(trim(coalesce(f->>'bui', '')), '\s*/\s*');
      v_sicbas := regexp_split_to_array(trim(coalesce(f->>'sicba', '')), '\s+/\s+');
      v_montos := regexp_split_to_array(trim(coalesce(f->>'monto', '')), '\s+/\s+');
      v_vencb := public.fecha_ar(f->>'vencimiento');
      v_emision := coalesce(v_llam, v_vencb - 30, p_fecha_def, current_date);
      v_alguna_pagada := false; v_fpago_caso := null; v_cnt := 0;
      if p_aplicar then
        select situacion_calc, tarifa_actual, ultimo_pago_fecha into v_sit, v_tarifa, v_ult from public.ubicacion where id = v_ubid;
      else
        v_sit := coalesce(v_ub.situacion_calc, case when v_tipo = 'renovo' then 'Renovó' else 'Sin padrón' end);
        v_tarifa := v_ub.tarifa_actual; v_ult := v_ub.ultimo_pago_fecha;
      end if;
      for v_i in 1 .. greatest(coalesce(array_length(v_buis, 1), 0), coalesce(array_length(v_sicbas, 1), 0)) loop
        v_bui := nullif(trim(v_buis[v_i]), ''); v_sicba := nullif(trim(v_sicbas[v_i]), '');
        continue when v_bui is null and v_sicba is null;
        if v_ubid is not null and exists (select 1 from public.boleta where ubicacion_id = v_ubid
                                          and (bui = v_bui or (v_bui is null and sicba = v_sicba))) then
          boletas_ya := boletas_ya + 1; continue;
        end if;
        v_monto := public.monto_ar(v_montos[v_i]);
        v_per := case when v_monto > 0 and v_tarifa > 0 then greatest(1, round(v_monto / v_tarifa))::int
                      else coalesce(public.anios_en_texto(f->>'revision'), 1) end;
        v_pagada := v_sit in ('Al día · pago a imputar', 'Renovó', 'Por vencer');
        v_fpago := case when not v_pagada then null when v_ult is not null and v_ult >= v_emision - 90 then v_ult else v_corte end;
        boletas := boletas + 1; v_cnt := v_cnt + 1;
        if v_pagada then boletas_pagadas := boletas_pagadas + 1; v_alguna_pagada := true; v_fpago_caso := greatest(v_fpago_caso, v_fpago); end if;
        if p_aplicar then
          insert into public.boleta (ubicacion_id, numero_externo, bui, sicba, monto, periodos, fecha_emision, vencimiento, fecha_pago, estado, origen)
          values (v_ubid, coalesce(v_bui, v_sicba), v_bui, v_sicba, coalesce(v_monto, v_tarifa * v_per, 0), v_per, v_emision, v_vencb,
                  v_fpago, case when v_pagada then 'Pagada' else 'Pendiente' end, 'llamados');
        end if;
      end loop;

      -- 5. Estado del caso
      if p_aplicar then
        update public.caso set
          quiere_pagar = quiere_pagar or v_cnt > 0 or v_res in ('Quiere pagar', 'Va presencial', 'Pagó'),
          boleta_emitida = boleta_emitida or v_cnt > 0,
          boleta_fecha = case when v_cnt > 0 and not boleta_emitida then v_emision else boleta_fecha end,
          pagado = pagado or v_alguna_pagada,
          pago_fecha = case when v_alguna_pagada and not pagado then v_fpago_caso else pago_fecha end,
          estado_final = case when v_res = 'No renueva' and not (pagado or v_alguna_pagada) and estado_final in ('Pendiente', 'En gestión') then 'No renueva' else estado_final end
        where ubicacion_id = v_ubid;
        if v_cnt > 0 then v_hizo := v_hizo || jsonb_build_object('boletas', v_cnt, 'pagada', v_alguna_pagada); end if;
        if v_hizo <> '{}'::jsonb then
          insert into public.evento (ubicacion_id, titular_id, tipo, detalle)
          values (v_ubid, v_tit, 'llamados', v_hizo || jsonb_build_object('archivo', p_archivo, 'importacion', p_import));
        end if;
      end if;
    exception when others then
      errores := errores || jsonb_build_object('fila', n, 'id', v_id, 'error', sqlerrm);
    end;
  end loop;

  if p_aplicar then
    perform set_config('crm.migrando', '', true);
    perform set_config('crm.reinicio', '', true);
  end if;
  return jsonb_build_object('filas', n, 'cruzan', cruzan, 'renovaron', renovaron, 'sin_padron', sin_padron,
    'contactos', contactos, 'contactos_ya', contactos_ya, 'boletas', boletas, 'boletas_pagadas', boletas_pagadas, 'boletas_ya', boletas_ya,
    'tels_nuevos', tels_nuevos, 'mails_nuevos', mails_nuevos, 'resultados', resultados, 'errores', errores, 'aplicado', p_aplicar);
end $$;

-- Hoja «PARA MAILS»: completa mails (y teléfonos) de los titulares que ya están en el CRM
create or replace function public.importar_para_mails(filas jsonb, p_aplicar boolean default false)
returns jsonb language plpgsql set search_path = public as $$
declare f jsonb; n int := 0; encontrados int := 0; mails_nuevos int := 0; tels_nuevos int := 0; completados int := 0;
  v_id text; v_gal text; v_tit uuid; v_mails text[]; v_tels text[]; v_x text; errores jsonb := '[]'::jsonb;
begin
  for f in select * from jsonb_array_elements(filas) loop
    n := n + 1;
    begin
      v_id := upper(regexp_replace(coalesce(f->>'unido', ''), '\s', '', 'g'));
      continue when v_id = '';
      v_gal := split_part(v_id, '-', 1);
      v_id := case when v_gal like 'GP%' then 'FLO-' else 'CHA-' end || v_id;
      select titular_id into v_tit from public.ubicacion where id_externo = v_id;
      continue when v_tit is null;
      encontrados := encontrados + 1;
      v_mails := array(select distinct lower(m[1]) from regexp_matches(concat_ws(' ', f->>'mail_sicba', f->>'mail_sade'),
                        '([A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,})', 'g') m where not public.es_mail_relleno(m[1]));
      v_tels := array(select distinct y from (select btrim(regexp_replace(regexp_replace(x, '[^0-9 ()+-]', '', 'g'), '\s+', ' ', 'g')) y
                      from regexp_split_to_table(coalesce(f->>'tel_sicba', ''), '\s*/\s*') x) z
                      where length(regexp_replace(y, '\D', '', 'g')) between 8 and 13);
      foreach v_x in array v_mails loop
        if not exists (select 1 from public.medio_contacto where titular_id = v_tit and tipo = 'mail' and valor_norm = v_x) then
          mails_nuevos := mails_nuevos + 1;
          if p_aplicar then
            insert into public.medio_contacto (titular_id, tipo, valor, origen, principal)
            values (v_tit, 'mail', v_x, 'para_mails', not exists (select 1 from public.medio_contacto where titular_id = v_tit and tipo = 'mail'))
            on conflict (titular_id, tipo, valor_norm) do nothing;
          end if;
        end if;
      end loop;
      foreach v_x in array v_tels loop
        if not exists (select 1 from public.medio_contacto where titular_id = v_tit and tipo = 'tel' and valor_norm = regexp_replace(v_x, '\D', '', 'g')) then
          tels_nuevos := tels_nuevos + 1;
          if p_aplicar then
            insert into public.medio_contacto (titular_id, tipo, valor, origen, principal)
            values (v_tit, 'tel', v_x, 'para_mails', not exists (select 1 from public.medio_contacto where titular_id = v_tit and tipo = 'tel'))
            on conflict (titular_id, tipo, valor_norm) do nothing;
          end if;
        end if;
      end loop;
      if exists (select 1 from public.titular where id = v_tit and coalesce(email, '') = '') and v_mails[1] is not null then
        completados := completados + 1;
        if p_aplicar then update public.titular set email = v_mails[1] where id = v_tit; end if;
      end if;
    exception when others then
      errores := errores || jsonb_build_object('fila', n, 'id', v_id, 'error', sqlerrm);
    end;
  end loop;
  return jsonb_build_object('filas', n, 'encontrados', encontrados, 'mails_nuevos', mails_nuevos, 'tels_nuevos', tels_nuevos,
                            'titulares_con_mail_nuevo', completados, 'errores', errores, 'aplicado', p_aplicar);
end $$;

-- Análisis: los pagos de nichos que ya no son deudores (pago a imputar, renovó) cuentan como cobrados
-- en los períodos que cubrió la boleta, desde el vencimiento.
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
           row_number() over (partition by b.ubicacion_id order by b.fecha_pago desc nulls last, b.created_at desc) as rn
    from public.boleta b join base u on u.id = b.ubicacion_id
    where b.estado = 'Pagada'
  ),
  actual as (
    select p.* from pag p join base u on u.id = p.ubicacion_id where u.periodos > 0 and u.pagado and p.rn = 1
  ),
  hist as (
    select p.*, u.vencimiento,
           coalesce(sum(p.periodos) over (partition by p.ubicacion_id order by p.fecha_pago desc nulls last, p.created_at desc
                                          rows between unbounded preceding and 1 preceding), 0) as antes
    from pag p join base u on u.id = p.ubicacion_id
    where not exists (select 1 from actual a where a.id = p.id)
  ),
  gen as (
    select u.*, a.id as pago_id, a.monto as pago_monto,
           case when u.situacion in ('Deudor','Para desafectar') then u.periodos else least(a.periodos, u.periodos_total) end as n,
           case when u.situacion in ('Deudor','Para desafectar') then u.periodos_total - u.periodos else 0 end as desfase
    from base u left join actual a on a.ubicacion_id = u.id
    where u.periodos > 0 and (u.situacion in ('Deudor','Para desafectar') or a.id is not null)
  ),
  per as (
    select (g.vencimiento + make_interval(years => g.desfase + s))::date as desde,
           g.pago_id is not null as es_cobrado,
           case when g.pago_id is not null then g.pago_monto / g.n else g.tarifa end as monto
    from gen g cross join lateral generate_series(0, g.n - 1) s
    union all
    select (h.vencimiento - make_interval(years => (h.antes + s + 1)::int))::date, true, h.monto / h.periodos
    from hist h cross join lateral generate_series(0, h.periodos - 1) s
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
revoke execute on function public.importar_llamados(jsonb, boolean, bigint, date, text) from public, anon;
revoke execute on function public.importar_para_mails(jsonb, boolean) from public, anon;
grant execute on function public.importar_llamados(jsonb, boolean, bigint, date, text) to authenticated;
grant execute on function public.importar_para_mails(jsonb, boolean) to authenticated;

-- ID de la planilla de Google que el CRM lee directo (/api/planilla-llamados)
insert into public.parametro (clave, valor, descripcion)
values ('planilla_llamados_id', '13JemnPCj0tDRb_ZhhnhrMFsy0aJRoboa6nEzMLF5Y4w', 'ID de la planilla de Google «Llamados a deudores» que el CRM lee directo')
on conflict (clave) do nothing;
-- control_llamados(): resumen para verificar la importación (ver migración aplicada «parametro_planilla_llamados»)
