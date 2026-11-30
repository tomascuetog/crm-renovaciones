-- Latido diario: Vercel Cron lo llama una vez por día para que el proyecto no se pause por inactividad.
create table public.latido (
  id int primary key default 1 check (id = 1),
  ultimo timestamptz not null default now(),
  total bigint not null default 0
);
alter table public.latido enable row level security;
insert into public.latido (id) values (1);

create or replace function public.latido() returns timestamptz
language sql volatile security definer set search_path = public as $$
  update public.latido set ultimo = now(), total = total + 1 where id = 1 returning ultimo;
$$;
revoke execute on function public.latido() from public;
grant execute on function public.latido() to anon, authenticated;
