-- Varios contactos por caso, cada uno con canal, fecha y comentario.
-- (Aplicada en el proyecto como «contactos_multiples».)
-- caso.contactado / contacto_canal / contacto_fecha pasan a derivarse del último contacto.
create table public.contacto (
  id bigserial primary key,
  ubicacion_id uuid not null references public.ubicacion(id) on delete cascade,
  fecha date not null default current_date,
  canal text not null check (canal in ('Teléfono','WhatsApp','Mail','Presencial','Carta')),
  comentario text,
  usuario_id uuid default auth.uid(),
  usuario_email text default (auth.jwt() ->> 'email'),
  created_at timestamptz not null default now()
);
create index on public.contacto (ubicacion_id, fecha desc, id desc);
alter table public.contacto enable row level security;
create policy "permitidos leen" on public.contacto for select to authenticated using (public.es_permitido());
create policy "permitidos insertan" on public.contacto for insert to authenticated with check (public.es_permitido());
create policy "permitidos actualizan" on public.contacto for update to authenticated using (public.es_permitido()) with check (public.es_permitido());
create policy "permitidos borran" on public.contacto for delete to authenticated using (public.es_permitido());

create or replace function public.sync_caso_contacto(p_ubicacion uuid) returns void
language plpgsql set search_path = public as $$
declare ult record;
begin
  select canal, fecha into ult from public.contacto where ubicacion_id = p_ubicacion order by fecha desc, id desc limit 1;
  update public.caso set contactado = ult.canal is not null, contacto_canal = ult.canal, contacto_fecha = ult.fecha
  where ubicacion_id = p_ubicacion
    and (contactado is distinct from (ult.canal is not null) or contacto_canal is distinct from ult.canal or contacto_fecha is distinct from ult.fecha);
end $$;

create or replace function public.tg_contacto() returns trigger
language plpgsql set search_path = public as $$
declare v_tit uuid; r record;
begin
  r := case when tg_op = 'DELETE' then old else new end;
  perform public.sync_caso_contacto(r.ubicacion_id);
  if coalesce(current_setting('crm.migrando', true), '') <> 'on' then
    select titular_id into v_tit from public.ubicacion where id = r.ubicacion_id;
    insert into public.evento (ubicacion_id, titular_id, tipo, detalle)
    values (r.ubicacion_id, v_tit,
      case tg_op when 'INSERT' then 'contacto' when 'UPDATE' then 'contacto_editado' else 'contacto_borrado' end,
      jsonb_build_object('canal', r.canal, 'fecha', r.fecha, 'comentario', r.comentario));
  end if;
  return null;
end $$;
create trigger contacto_cambios after insert or update or delete on public.contacto for each row execute function public.tg_contacto();

-- tg_caso_efectos: ya no registra contactado/canal/fecha (quedan como eventos «contacto»)
create or replace function public.tg_caso_efectos() returns trigger language plpgsql set search_path = public as $$
declare
  v record; cambios jsonb := '{}'::jsonb; b_id uuid; v_monto numeric; v_per int;
begin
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

select set_config('crm.migrando', 'on', true);
insert into public.contacto (ubicacion_id, fecha, canal, usuario_id, usuario_email, created_at)
select ubicacion_id, contacto_fecha, contacto_canal, updated_by, null, updated_at
from public.caso where contactado and contacto_canal is not null and contacto_fecha is not null;
select set_config('crm.migrando', '', true);

-- v_ubicacion suma contactos_n y ultimo_comentario
create or replace view public.v_ubicacion with (security_invoker = true) as
select
  u.id, u.id_externo, u.cementerio_id, c.nombre as cementerio, u.galeria_seccion, u.fila, u.numero, u.tipo,
  u.tramite_tipo_id, tt.nombre as tramite, u.vencimiento,
  (u.vencimiento - current_date) as dias,
  t.id as titular_id, t.apellido, t.nombre, t.dni, t.email, t.telefono, t.domicilio,
  coalesce(public.tarifa_vigente(u.tramite_tipo_id), 0) as tarifa,
  public.periodos_adeudados(u.vencimiento, tt.duracion_meses) as periodos,
  coalesce(public.tarifa_vigente(u.tramite_tipo_id), 0) * public.periodos_adeudados(u.vencimiento, tt.duracion_meses) as deuda,
  k.contactado, k.contacto_canal, k.contacto_fecha, k.quiere_pagar, k.boleta_emitida, k.boleta_fecha,
  k.pagado, k.pago_fecha, k.estado_final, k.nota, k.updated_at as caso_updated_at,
  (select count(*) from public.contacto ct where ct.ubicacion_id = u.id)::int as contactos_n,
  (select ct.comentario from public.contacto ct where ct.ubicacion_id = u.id order by ct.fecha desc, ct.id desc limit 1) as ultimo_comentario
from public.ubicacion u
join public.cementerio c on c.id = u.cementerio_id
join public.tramite_tipo tt on tt.id = u.tramite_tipo_id
left join public.titular t on t.id = u.titular_id
left join public.caso k on k.ubicacion_id = u.id;
revoke execute on function public.sync_caso_contacto(uuid) from anon, public;
grant execute on function public.sync_caso_contacto(uuid) to authenticated;
