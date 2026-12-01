-- Al borrar un nicho, el borrado en cascada de sus contactos no debe intentar escribir historial.
create or replace function public.tg_contacto() returns trigger
language plpgsql set search_path = public as $$
declare v_tit uuid; r record;
begin
  r := case when tg_op = 'DELETE' then old else new end;
  if not exists (select 1 from public.ubicacion where id = r.ubicacion_id) then return null; end if;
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
