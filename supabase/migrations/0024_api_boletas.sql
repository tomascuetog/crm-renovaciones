-- Integración con el sistema que genera boletas: «Enviar boleta» manda por nicho
-- fila, cementerio, galería, tipo, número SICBA, clave de la tarifa y cantidad de períodos.

-- Clave de la tarifa tal como la conoce el sistema de boletas (por defecto, el ítem de la Ley Tarifaria; se puede cambiar)
alter table public.tarifa_ley add column if not exists clave_externa text;
update public.tarifa_ley set clave_externa = item where clave_externa is null;

-- Tarifa de ley que corresponde a un nicho para ataúd según cementerio y fila (la 7ª se cobra como 6ª)
create or replace function public.tarifa_ley_nicho(p_cementerio text, p_fila integer) returns bigint
language sql stable set search_path = public as $$
  select id from public.tarifa_ley
  where aplica = 'nicho_ataud' and (cementerios is null or p_cementerio = any (cementerios))
    and least(p_fila, 6) between fila_desde and fila_hasta
  order by vigente_desde desc limit 1
$$;

-- Número SICBA del nicho: el último que se conoce (boletas de la planilla de llamados o del sistema de boletas)
alter table public.ubicacion add column if not exists nro_sicba text;
update public.ubicacion u set nro_sicba = b.sicba
from (select distinct on (ubicacion_id) ubicacion_id, sicba from public.boleta where sicba is not null order by ubicacion_id, created_at desc) b
where b.ubicacion_id = u.id and u.nro_sicba is distinct from b.sicba;
create or replace function public.tg_boleta_sicba() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.sicba is not null then
    update public.ubicacion set nro_sicba = new.sicba where id = new.ubicacion_id and nro_sicba is distinct from new.sicba;
  end if;
  return new;
end $$;
drop trigger if exists boleta_sicba on public.boleta;
create trigger boleta_sicba after insert or update of sicba on public.boleta for each row execute function public.tg_boleta_sicba();
revoke execute on function public.tg_boleta_sicba() from public, anon, authenticated;

-- Envíos de boleta: lo que se mandó y lo que contestó el sistema de boletas
alter table public.envio add column if not exists payload jsonb, add column if not exists respuesta jsonb,
  add column if not exists http_status int, add column if not exists intentos int not null default 0;
alter table public.envio drop constraint if exists envio_estado_check;
alter table public.envio add constraint envio_estado_check check (estado in ('Pendiente', 'Enviado', 'Error', 'Sin destino', 'Anulado', 'Simulado'));
create index if not exists envio_pend_boleta_idx on public.envio (lote, id) where tipo = 'boleta' and estado = 'Pendiente';

-- Datos que se mandan por cada envío de boleta pendiente de un lote (de a p_max)
create or replace function public.boletas_a_enviar(p_lote uuid, p_max int default 20)
returns table (envio_id bigint, payload jsonb)
language sql stable set search_path = public as $$
  select e.id, jsonb_build_object(
    'referencia', e.id,
    'ubicacion', u.id_externo,
    'fila', u.fila,
    'cementerio', c.nombre,
    'galeria', regexp_replace(coalesce(u.galeria_seccion, u.sector, ''), '^G(?=\d)', ''),
    'tipo', u.tipo,
    'numero_sicba', u.nro_sicba,
    'clave_tarifa', tl.clave_externa,
    'cantidad', greatest(1, case when u.situacion_calc in ('Deudor', 'Para desafectar') then u.periodos_cobrables_calc else 1 end),
    'monto_estimado', e.monto,
    'titular', jsonb_build_object('apellido', t.apellido, 'nombre', t.nombre, 'dni', t.dni, 'email', t.email, 'telefono', t.telefono))
  from public.envio e
  join public.ubicacion u on u.id = e.ubicacion_id
  join public.cementerio c on c.id = u.cementerio_id
  left join public.titular t on t.id = u.titular_id
  left join public.tarifa_ley tl on tl.id = public.tarifa_ley_nicho(c.nombre, u.fila_num)
  where e.lote = p_lote and e.tipo = 'boleta' and e.estado = 'Pendiente'
  order by e.id
  limit p_max
$$;

-- Registra lo que contestó el sistema de boletas. p_resultados: [{envio_id, ok, simulado, http_status, respuesta, error, bui, sicba, numero}]
-- Si devolvió la boleta, queda cargada como pendiente de pago y el caso marcado «Boleta emitida».
create or replace function public.registrar_envio_boleta(p_resultados jsonb)
returns jsonb language plpgsql set search_path = public as $$
declare r jsonb; v_env record; n_ok int := 0; n_err int := 0; n_sim int := 0; v_bui text; v_cant int;
begin
  perform set_config('crm.reinicio', 'on', true);
  for r in select * from jsonb_array_elements(p_resultados) loop
    select e.*, u.titular_id into v_env from public.envio e join public.ubicacion u on u.id = e.ubicacion_id
    where e.id = (r->>'envio_id')::bigint and e.tipo = 'boleta';
    continue when v_env.id is null;
    v_cant := coalesce((v_env.payload->>'cantidad')::int, (r->'payload'->>'cantidad')::int, 1);
    update public.envio set
      estado = case when coalesce((r->>'simulado')::boolean, false) then 'Simulado' when (r->>'ok')::boolean then 'Enviado' else 'Error' end,
      payload = coalesce(r->'payload', payload), respuesta = r->'respuesta', http_status = (r->>'http_status')::int,
      error = nullif(r->>'error', ''), intentos = intentos + 1,
      enviado_at = case when (r->>'ok')::boolean then now() else enviado_at end,
      bui = coalesce(nullif(r->>'bui', ''), bui)
    where id = v_env.id;
    if coalesce((r->>'simulado')::boolean, false) or (r->>'ok')::boolean then
      update public.caso set ult_boleta_envio = now() where ubicacion_id = v_env.ubicacion_id;
    end if;
    if coalesce((r->>'simulado')::boolean, false) then n_sim := n_sim + 1;
    elsif (r->>'ok')::boolean then
      n_ok := n_ok + 1;
      v_bui := nullif(r->>'bui', '');
      if v_bui is not null or nullif(r->>'numero', '') is not null then
        insert into public.boleta (ubicacion_id, numero_externo, bui, sicba, monto, periodos, fecha_emision, vencimiento, estado, origen)
        values (v_env.ubicacion_id, coalesce(nullif(r->>'numero', ''), v_bui), v_bui, nullif(r->>'sicba', ''),
                coalesce(nullif(r->>'monto', '')::numeric, v_env.monto, 0), v_cant, current_date,
                nullif(r->>'vencimiento', '')::date, 'Pendiente', 'ws');
      end if;
      update public.caso set boleta_emitida = true, boleta_fecha = coalesce(boleta_fecha, current_date), quiere_pagar = true
      where ubicacion_id = v_env.ubicacion_id and not boleta_emitida;
      insert into public.evento (ubicacion_id, titular_id, tipo, detalle)
      values (v_env.ubicacion_id, v_env.titular_id, 'boleta_ws', jsonb_build_object('bui', v_bui, 'numero', r->>'numero', 'cantidad', v_cant));
    else n_err := n_err + 1;
    end if;
  end loop;
  perform set_config('crm.reinicio', '', true);
  return jsonb_build_object('ok', n_ok, 'errores', n_err, 'simulados', n_sim);
end $$;

revoke execute on function public.boletas_a_enviar(uuid, int) from public, anon;
revoke execute on function public.registrar_envio_boleta(jsonb) from public, anon;
grant execute on function public.boletas_a_enviar(uuid, int) to authenticated;
grant execute on function public.registrar_envio_boleta(jsonb) to authenticated;

-- «Enviar boleta» ya no queda «Sin destino»: la boleta la genera el otro sistema
create or replace function public.encolar_envios(p_tipo text, p_ids uuid[] default null, p_filtro jsonb default null,
                                                 p_lote uuid default null, p_desde uuid default null, p_tramo int default 4000)
returns jsonb language plpgsql set search_path = public as $$
declare v_lote uuid := coalesce(p_lote, gen_random_uuid()); v_modo text; v_estado text; v_q text; v_qd text; v_rango int;
  v_bol text; v_rec text; n_total int; n_ya int; n_sin int; n_sin_boleta int; v_ultimo uuid;
begin
  if p_tipo not in ('boleta', 'recordatorio') then raise exception 'Tipo de envío inválido'; end if;
  if p_ids is null and p_filtro is null then raise exception 'Faltan los nichos'; end if;
  v_modo := coalesce(p_filtro->>'modo', 'deudores');
  v_estado := nullif(p_filtro->>'estado', 'Todos');
  v_q := nullif(trim(regexp_replace(coalesce(p_filtro->>'q', ''), '[%,()]', ' ', 'g')), '');
  v_qd := coalesce(nullif(regexp_replace(coalesce(v_q, ''), '\D', '', 'g'), ''), v_q);
  v_rango := coalesce((p_filtro->>'rango')::int, 90);
  v_bol := coalesce(p_filtro->>'boleta', 'todos');
  v_rec := coalesce(p_filtro->>'record', 'todos');

  drop table if exists _sel;
  create temp table _sel on commit drop as
  select u.id, coalesce(u.tarifa_actual, public.tarifa_vigente(u.tramite_tipo_id), 0) as tarifa, u.deuda_calc, u.periodos_cobrables_calc,
         nullif(trim(t.email), '') as email, nullif(trim(t.telefono), '') as tel,
         case p_tipo when 'boleta' then k.ult_boleta_envio else k.ult_recordatorio end as ult
  from public.ubicacion u
  left join public.titular t on t.id = u.titular_id
  left join public.caso k on k.ubicacion_id = u.id
  where case when p_ids is not null then u.id = any (p_ids)
             when v_modo = 'venc' then u.vencimiento between current_date and current_date + v_rango
             else u.situacion_calc in ('Deudor', 'Para desafectar') end
    and (p_ids is not null or p_desde is null or u.id > p_desde)
    and (p_ids is not null or v_estado is null or k.estado_final = v_estado)
    and (p_ids is not null or v_q is null or t.apellido ilike '%' || v_q || '%' or t.nombre ilike '%' || v_q || '%'
         or t.dni ilike '%' || v_qd || '%' or u.id_externo ilike '%' || v_q || '%')
    and (p_ids is not null or v_bol = 'todos' or (v_bol = 'sin_enviar' and k.ult_boleta_envio is null) or (v_bol = 'enviada' and k.ult_boleta_envio is not null))
    and (p_ids is not null or v_rec = 'todos'
         or (v_rec = 'nunca' and k.ult_recordatorio is null)
         or (v_rec = 'mas_7' and public.dias_desde(k.ult_recordatorio) >= 7)
         or (v_rec = 'mas_30' and public.dias_desde(k.ult_recordatorio) >= 30)
         or (v_rec = 'ult_7' and public.dias_desde(k.ult_recordatorio) < 7))
  order by u.id
  limit case when p_ids is null then p_tramo end;
  select count(*), max(id::text)::uuid into n_total, v_ultimo from _sel;

  -- No se repite lo que ya se mandó hoy
  delete from _sel where public.dias_desde(ult) = 0;
  -- …ni la boleta que todavía está esperando ser enviada al sistema de boletas
  delete from _sel s where p_tipo = 'boleta'
    and exists (select 1 from public.envio e where e.ubicacion_id = s.id and e.tipo = 'boleta' and e.estado = 'Pendiente');
  n_ya := n_total - (select count(*) from _sel);

  insert into public.envio (lote, ubicacion_id, tipo, canal, destino, monto, bui, estado)
  select v_lote, s.id, p_tipo,
         case when s.email is not null and not public.es_mail_relleno(s.email) then 'Mail' when s.tel is not null then 'WhatsApp' end,
         case when s.email is not null and not public.es_mail_relleno(s.email) then lower(s.email) else s.tel end,
         case when v_modo = 'venc' or coalesce(s.periodos_cobrables_calc, 0) = 0 then s.tarifa else s.deuda_calc end,
         (select b.bui from public.boleta b where b.ubicacion_id = s.id and b.estado = 'Pendiente' and b.bui is not null order by b.created_at desc limit 1),
         -- La boleta va al sistema de boletas aunque el titular no tenga mail ni teléfono
         case when p_tipo = 'recordatorio' and (s.email is null or public.es_mail_relleno(s.email)) and s.tel is null then 'Sin destino' else 'Pendiente' end
  from _sel s;

  -- Fecha del último envío en el caso (sin disparar los efectos del caso: no hay boleta ni historial que generar)
  perform set_config('crm.reinicio', 'on', true);
  update public.caso k set
    ult_boleta_envio = case when p_tipo = 'boleta' then now() else k.ult_boleta_envio end,
    ult_recordatorio = case when p_tipo = 'recordatorio' then now() else k.ult_recordatorio end
  from public.envio e
  where p_tipo = 'recordatorio'  -- la fecha de la boleta se marca cuando el sistema de boletas la acepta
    and e.lote = v_lote and e.ubicacion_id = k.ubicacion_id and e.estado = 'Pendiente' and e.ubicacion_id in (select id from _sel);
  perform set_config('crm.reinicio', '', true);

  select count(*) filter (where estado = 'Sin destino'), count(*) filter (where p_tipo = 'boleta' and bui is null)
  into n_sin, n_sin_boleta from public.envio where lote = v_lote and ubicacion_id in (select id from _sel);
  return jsonb_build_object('lote', v_lote, 'seleccionados', n_total, 'encolados', n_total - n_ya - n_sin, 'sin_destino', n_sin,
                            'ya_en_cola', n_ya, 'sin_boleta', n_sin_boleta, 'ultimo', v_ultimo,
                            'mas', p_ids is null and n_total = p_tramo);
end $$;
