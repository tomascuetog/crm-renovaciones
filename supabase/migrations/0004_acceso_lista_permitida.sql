-- Solo los mails de usuario_permitido acceden a los datos (aunque alguien se registre por la API).
create table public.usuario_permitido (
  email text primary key check (email = lower(email)),
  nombre text,
  created_at timestamptz not null default now()
);
alter table public.usuario_permitido enable row level security;

create or replace function public.es_permitido() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.usuario_permitido where email = lower(coalesce(auth.jwt() ->> 'email', '')))
$$;
revoke execute on function public.es_permitido() from anon, public;
grant execute on function public.es_permitido() to authenticated;

create policy "permitidos se ven a sí mismos" on public.usuario_permitido for select to authenticated using (public.es_permitido());

do $$
declare t text;
begin
  foreach t in array array['cementerio','tramite_tipo','tarifa','titular','ubicacion','caso','boleta','importacion','snapshot_deuda'] loop
    execute format('drop policy if exists "autenticados leen" on public.%I', t);
    execute format('drop policy if exists "autenticados insertan" on public.%I', t);
    execute format('drop policy if exists "autenticados actualizan" on public.%I', t);
    execute format('create policy "permitidos leen" on public.%I for select to authenticated using (public.es_permitido())', t);
    execute format('create policy "permitidos insertan" on public.%I for insert to authenticated with check (public.es_permitido())', t);
    execute format('create policy "permitidos actualizan" on public.%I for update to authenticated using (public.es_permitido()) with check (public.es_permitido())', t);
  end loop;
end $$;
drop policy if exists "autenticados leen" on public.evento;
drop policy if exists "autenticados insertan" on public.evento;
create policy "permitidos leen" on public.evento for select to authenticated using (public.es_permitido());
create policy "permitidos insertan" on public.evento for insert to authenticated with check (public.es_permitido());
