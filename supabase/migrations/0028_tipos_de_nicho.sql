-- La base DGCEME del 10/12/2026 trae todos los tipos de nicho: ataúd, 1 o 2 restos (urna), varios restos y cenizas.
-- Cada ubicación guarda su tipo, y la tarifa (y el código de la boleta) sale de la Ley Tarifaria según tipo, cementerio y fila.
alter table public.ubicacion add column if not exists tipo_nicho text not null default 'Ataúd'
  check (tipo_nicho in ('Ataúd', '1 o 2 restos', 'Varios restos', 'Cenizas'));

create or replace function public.normalizar_tipo_nicho(t text) returns text
language sql immutable as $$
  select case
    when t is null or trim(t) = '' then 'Ataúd'
    when lower(t) like 'ata%' then 'Ataúd'
    when lower(t) like '1 o 2%' or lower(t) like 'urna%' then '1 o 2 restos'
    when lower(t) like 'varios%' then 'Varios restos'
    when lower(t) like 'ceniza%' then 'Cenizas'
    else 'Ataúd' end
$$;

-- Qué renglón de la ley aplica según tipo de nicho y cementerio (en Recoleta las urnas tienen tarifa única)
create or replace function public.aplica_tarifa(p_cementerio text, p_tipo text) returns text
language sql immutable as $$
  select case coalesce(p_tipo, 'Ataúd')
    when 'Ataúd' then 'nicho_ataud'
    when '1 o 2 restos' then case when p_cementerio = 'Recoleta' then 'nicho_urna_recoleta' else 'nicho_urna' end
    when 'Varios restos' then case when p_cementerio = 'Recoleta' then 'nicho_urna_recoleta' else 'nicho_urna_varios' end
    when 'Cenizas' then case when p_cementerio = 'Recoleta' then 'nicho_urna_recoleta' else 'nicho_cenizas' end
    else 'nicho_ataud' end
$$;

create or replace function public.tarifa_ley_nicho(p_cementerio text, p_fila integer, p_tipo text) returns bigint
language sql stable set search_path = public as $$
  select id from public.tarifa_ley
  where aplica = public.aplica_tarifa(p_cementerio, p_tipo)
    and (cementerios is null or p_cementerio = any (cementerios))
    and (fila_desde is null or coalesce(p_fila, 1) between fila_desde and fila_hasta)
  order by vigente_desde desc limit 1
$$;

create or replace function public.ut_nicho_tipo(p_cementerio text, p_fila integer, p_tipo text) returns numeric
language sql stable set search_path = public as $$
  select ut from public.tarifa_ley where id = public.tarifa_ley_nicho(p_cementerio, p_fila, p_tipo)
$$;

create or replace function public.tg_ubicacion_tarifa() returns trigger
language plpgsql set search_path = public as $$
declare v_cem text;
begin
  if new.fila_num is null and new.fila ~ '^\d+$' then new.fila_num := new.fila::int; end if;
  select nombre into v_cem from public.cementerio where id = new.cementerio_id;
  if new.tipo = 'Nicho' and (new.fila_num is not null or new.tipo_nicho <> 'Ataúd') then
    new.ut_anual := public.ut_nicho_tipo(v_cem, new.fila_num, new.tipo_nicho);
  else
    new.ut_anual := null;
  end if;
  new.tarifa_actual := public.redondeo_art85(new.ut_anual * public.valor_ut());
  return new;
end $$;
create or replace trigger ubicacion_tarifa before insert or update of fila, fila_num, cementerio_id, tipo, tipo_nicho on public.ubicacion
  for each row execute function public.tg_ubicacion_tarifa();
revoke execute on function public.tg_ubicacion_tarifa() from public, anon, authenticated;

create or replace function public.recalcular_tarifas() returns integer
language plpgsql set search_path = public as $$
declare n int; v_ut numeric := public.valor_ut();
begin
  update public.ubicacion u set
    ut_anual = x.ut,
    tarifa_actual = public.redondeo_art85(x.ut * v_ut)
  from (
    select u2.id, case when u2.tipo = 'Nicho' then public.ut_nicho_tipo(c.nombre, u2.fila_num, u2.tipo_nicho) end as ut
    from public.ubicacion u2 join public.cementerio c on c.id = u2.cementerio_id
  ) x
  where x.id = u.id
    and (u.ut_anual is distinct from x.ut or u.tarifa_actual is distinct from public.redondeo_art85(x.ut * v_ut));
  get diagnostics n = row_count;
  return n;
end $$;

-- Vista: tipo de nicho y número SICBA al final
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
    u.periodos_calc AS periodos_total,
    k.ult_boleta_envio, k.ult_recordatorio,
    public.dias_desde(k.ult_recordatorio) AS dias_desde_recordatorio,
    u.tipo_nicho, u.nro_sicba
   FROM ubicacion u
     JOIN cementerio c ON c.id = u.cementerio_id
     JOIN tramite_tipo tt ON tt.id = u.tramite_tipo_id
     LEFT JOIN titular t ON t.id = u.titular_id
     LEFT JOIN caso k ON k.ubicacion_id = u.id;

-- Boleta: concepto según el tipo de nicho y «Tipo» en los detalles
create or replace function public.boletas_a_enviar(p_lote uuid, p_max int default 20)
returns table (envio_id bigint, payload jsonb)
language sql stable set search_path = public as $$
  with par as (
    select (select valor from public.parametro where clave = 'boleta_dependencia') as dependencia,
           coalesce((select nullif(valor, '')::int from public.parametro where clave = 'boleta_dias_vencimiento'), 30) as dias,
           public.valor_ut() as valor_ut
  ), x as (
    select e.id as envio_id, u.id_externo, u.fila, u.numero, u.nro_sicba, u.tipo_nicho, c.nombre as cementerio,
           regexp_replace(coalesce(u.sector, u.galeria_seccion, ''), '^G(?=\d)', '') as galeria,
           t.nombre, t.apellido, t.dni, t.tipo_doc, t.email, t.domicilio, coalesce(t.jubilado, false) as jubilado,
           greatest(1, case when u.situacion_calc in ('Deudor', 'Para desafectar') then u.periodos_cobrables_calc else 1 end) as cantidad,
           cb.codigo, cb.descripcion, public.redondeo_art85(cb.ut * par.valor_ut) as valor, par.dependencia, par.dias
    from public.envio e
    join public.ubicacion u on u.id = e.ubicacion_id
    join public.cementerio c on c.id = u.cementerio_id
    left join public.titular t on t.id = u.titular_id
    left join public.tarifa_ley tl on tl.id = public.tarifa_ley_nicho(c.nombre, u.fila_num, u.tipo_nicho)
    left join lateral (select codigo, descripcion, ut from public.concepto_boleta
                       where codigo = case when coalesce(t.jubilado, false) and tl.codigo_boleta_jubilado is not null
                                           then tl.codigo_boleta_jubilado else tl.codigo_boleta end
                       order by vigente_desde desc limit 1) cb on true
    cross join par
    where e.lote = p_lote and e.tipo = 'boleta' and e.estado = 'Pendiente'
    order by e.id
    limit p_max
  )
  select x.envio_id, jsonb_build_object(
    'referencia', x.envio_id,
    'ubicacion', x.id_externo,
    'entidad', jsonb_build_object('dependencia', x.dependencia, 'tramite_emisor', x.nro_sicba),
    'boleta', jsonb_build_object('fecha_vencimiento', (current_date + x.dias)::text, 'expediente_electronico', null),
    'contribuyente', jsonb_build_object(
      'tipo_persona', 'Fisica',
      'tipo_documento', case upper(coalesce(x.tipo_doc, 'DN')) when 'DN' then 'DNI' when 'DNI' then 'DNI' when 'LC' then 'LC' when 'LE' then 'LE'
                             when 'CI' then 'CI' else 'DNI' end,
      'documento', x.dni,
      'apellido_nombre', left(nullif(trim(concat_ws(' ', nullif(trim(x.nombre), ''), nullif(trim(x.apellido), ''))), ''), 150),
      'correo', case when x.email ~ '@' and not public.es_mail_relleno(x.email) then left(lower(trim(x.email)), 70) end)
      || public.partes_domicilio(x.domicilio),
    'conceptos', jsonb_build_array(jsonb_build_object(
      'codigo', x.codigo,
      'descripcion', x.descripcion,
      'cantidad', x.cantidad,
      'valor', x.valor,
      'total', x.valor * x.cantidad,
      'detalles', jsonb_build_array(
        jsonb_build_object('nombre', 'Fila', 'valor', x.fila),
        jsonb_build_object('nombre', 'Cementerio', 'valor', upper(x.cementerio)),
        jsonb_build_object('nombre', 'Galería', 'valor', x.galeria),
        jsonb_build_object('nombre', 'Tipo', 'valor', case x.tipo_nicho when 'Ataúd' then 'ATAUD' when '1 o 2 restos' then 'URNA' when 'Varios restos' then 'VARIOS RESTOS' when 'Cenizas' then 'CENIZAS' else upper(x.tipo_nicho) end),
        jsonb_build_object('nombre', 'Nicho', 'valor', x.numero)))),
    'faltan', to_jsonb(array_remove(array[
      case when x.nro_sicba is null then 'Trámite emisor (número SICBA)' end,
      case when x.codigo is null then 'Código del concepto' end,
      case when x.dni is null then 'Documento' end], null)))
  from x
$$;


-- Importador: lee «Tipo nicho»
create or replace function public.importar_dgceme(filas jsonb, p_aplicar boolean default false, p_corte bigint default null)
returns jsonb language plpgsql set search_path = public as $$
declare
  f jsonb; n int := 0;
  nuevos int := 0; actualizados int := 0; vto_avanzo int := 0; reaparecen int := 0;
  deudores int := 0; por_vencer int := 0; a_imputar int := 0; sin_contacto int := 0; con_sicba int := 0;
  errores jsonb := '[]'::jsonb;
  v_id text; v_cem int; v_tra int; v_tit uuid; v_ub record; v_venc date; v_dni text; v_fila int; v_partes text[];
  v_tel text; v_mail text; v_imputar boolean; v_dom text; v_nueva uuid; v_sicba text; v_tipo text;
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
      v_tipo := public.normalizar_tipo_nicho(f->>'tipo_nicho');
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
          observacion_origen, renovo_en, nro_sicba, tipo_nicho)
        values (v_id, v_cem, nullif(trim(f->>'sector'), ''), v_partes[2], v_fila, v_partes[3], 'Nicho', v_tra, v_tit,
          v_venc, nullif(trim(f->>'sector'), ''), nullif(trim(f->>'fallecidos'), ''), nullif(f->>'cant_fallecidos', '')::int,
          nullif(f->>'fecha_ultimo_pago', '')::date, nullif(f->>'ultimo_importe', '')::numeric, v_imputar, 'dgceme', p_corte,
          nullif(trim(f->>'observacion'), ''), null, v_sicba, v_tipo)
        on conflict (id_externo) do update set
          cementerio_id = excluded.cementerio_id, galeria_seccion = excluded.galeria_seccion, fila = excluded.fila, fila_num = excluded.fila_num,
          numero = excluded.numero, titular_id = excluded.titular_id, vencimiento = excluded.vencimiento, sector = excluded.sector,
          fallecidos = excluded.fallecidos, cant_fallecidos = excluded.cant_fallecidos, ultimo_pago_fecha = excluded.ultimo_pago_fecha,
          ultimo_pago_importe = excluded.ultimo_pago_importe, pago_a_imputar = excluded.pago_a_imputar, origen = 'dgceme',
          corte_id = excluded.corte_id, observacion_origen = excluded.observacion_origen, renovo_en = null,
          nro_sicba = coalesce(excluded.nro_sicba, ubicacion.nro_sicba), tipo_nicho = excluded.tipo_nicho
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
