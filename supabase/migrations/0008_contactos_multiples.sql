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

-- tg_caso_efectos: igual que antes, pero sin registrar contactado/canal/fecha (ya quedan como eventos «contacto»)
-- y con la fecha de pago junto al pago. Ver el cuerpo completo en el proyecto (pg_get_functiondef).

select set_config('crm.migrando', 'on', true);
insert into public.contacto (ubicacion_id, fecha, canal, usuario_id, usuario_email, created_at)
select ubicacion_id, contacto_fecha, contacto_canal, updated_by, null, updated_at
from public.caso where contactado and contacto_canal is not null and contacto_fecha is not null;
select set_config('crm.migrando', '', true);

-- v_ubicacion suma: contactos_n y ultimo_comentario (al final de la lista de columnas)
revoke execute on function public.sync_caso_contacto(uuid) from anon, public;
grant execute on function public.sync_caso_contacto(uuid) to authenticated;
