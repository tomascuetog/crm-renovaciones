-- Solo se puede crear una cuenta (auth.users) con un mail de usuario_permitido.
alter table public.usuario_permitido add column if not exists registrado_en timestamptz;

create or replace function public.tg_validar_registro() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.usuario_permitido where email = lower(coalesce(new.email, ''))) then
    raise exception 'MAIL_NO_HABILITADO' using errcode = 'P0001';
  end if;
  return new;
end $$;

create or replace function public.tg_marcar_registro() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.usuario_permitido set registrado_en = now() where email = lower(new.email);
  return new;
end $$;

revoke execute on function public.tg_validar_registro() from public, anon, authenticated;
revoke execute on function public.tg_marcar_registro() from public, anon, authenticated;

drop trigger if exists validar_registro on auth.users;
create trigger validar_registro before insert on auth.users for each row execute function public.tg_validar_registro();
drop trigger if exists marcar_registro on auth.users;
create trigger marcar_registro after insert on auth.users for each row execute function public.tg_marcar_registro();
