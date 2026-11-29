-- CRM Renovaciones · esquema base
create extension if not exists pgcrypto;

create table public.cementerio (
  id serial primary key,
  nombre text not null unique
);

create table public.tramite_tipo (
  id serial primary key,
  nombre text not null unique,
  duracion_meses int not null default 12 check (duracion_meses > 0)
);

create table public.tarifa (
  id serial primary key,
  tramite_tipo_id int not null references public.tramite_tipo(id) on delete cascade,
  monto numeric(14,2) not null check (monto >= 0),
  vigente_desde date not null,
  resolucion text,
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid(),
  unique (tramite_tipo_id, vigente_desde)
);

create table public.titular (
  id uuid primary key default gen_random_uuid(),
  apellido text not null,
  nombre text not null default '',
  dni text unique,
  email text,
  telefono text,
  domicilio text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.ubicacion (
  id uuid primary key default gen_random_uuid(),
  id_externo text not null unique,
  cementerio_id int not null references public.cementerio(id),
  galeria_seccion text,
  fila text,
  numero text,
  tipo text not null default 'Nicho' check (tipo in ('Nicho','Bóveda','Sepultura','Urna','Otro')),
  tramite_tipo_id int not null references public.tramite_tipo(id),
  titular_id uuid references public.titular(id) on delete set null,
  vencimiento date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index on public.ubicacion (titular_id);
create index on public.ubicacion (vencimiento);

create table public.caso (
  ubicacion_id uuid primary key references public.ubicacion(id) on delete cascade,
  contactado boolean not null default false,
  contacto_canal text check (contacto_canal in ('Teléfono','WhatsApp','Mail','Presencial','Carta')),
  contacto_fecha date,
  quiere_pagar boolean not null default false,
  boleta_emitida boolean not null default false,
  boleta_fecha date,
  pagado boolean not null default false,
  pago_fecha date,
  estado_final text not null default 'Pendiente' check (estado_final in ('Pendiente','En gestión','Pagado','No ubicable','No renueva')),
  nota text,
  updated_at timestamptz not null default now(),
  updated_by uuid default auth.uid()
);

create table public.boleta (
  id uuid primary key default gen_random_uuid(),
  ubicacion_id uuid not null references public.ubicacion(id) on delete cascade,
  numero_externo text,
  monto numeric(14,2) not null,
  periodos int not null default 1,
  fecha_emision date not null default current_date,
  fecha_pago date,
  codigo_pago text,
  estado text not null default 'Pendiente' check (estado in ('Pendiente','Pagada','Anulada')),
  origen text not null default 'manual' check (origen in ('manual','ws')),
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid()
);
create index on public.boleta (ubicacion_id);
create index on public.boleta (estado, fecha_pago);

create table public.evento (
  id bigserial primary key,
  ubicacion_id uuid references public.ubicacion(id) on delete cascade,
  titular_id uuid references public.titular(id) on delete cascade,
  tipo text not null,
  detalle jsonb not null default '{}'::jsonb,
  usuario_id uuid default auth.uid(),
  usuario_email text default (auth.jwt() ->> 'email'),
  created_at timestamptz not null default now()
);
create index on public.evento (ubicacion_id, created_at desc);
create index on public.evento (titular_id, created_at desc);

create table public.importacion (
  id bigserial primary key,
  archivo text,
  totales jsonb not null default '{}'::jsonb,
  usuario_email text default (auth.jwt() ->> 'email'),
  created_at timestamptz not null default now()
);

create table public.snapshot_deuda (
  fecha date primary key,
  deuda_total numeric(16,2) not null,
  deudores int not null,
  ubicaciones int not null
);

-- ===== Reglas de deuda =====
-- Períodos adeudados: si la vigencia venció, se debe un período por cada período iniciado desde el vencimiento.
create or replace function public.periodos_adeudados(venc date, dur int, ref date default current_date)
returns int language sql stable set search_path = public as $$
  select case when venc is null or venc >= ref then 0
    else ((extract(year from age(ref, venc))::int * 12 + extract(month from age(ref, venc))::int) / dur) + 1 end
$$;

create or replace function public.tarifa_vigente(p_tramite int, ref date default current_date)
returns numeric language sql stable set search_path = public as $$
  select monto from public.tarifa
  where tramite_tipo_id = p_tramite and vigente_desde <= ref
  order by vigente_desde desc limit 1
$$;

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
  k.pagado, k.pago_fecha, k.estado_final, k.nota, k.updated_at as caso_updated_at
from public.ubicacion u
join public.cementerio c on c.id = u.cementerio_id
join public.tramite_tipo tt on tt.id = u.tramite_tipo_id
left join public.titular t on t.id = u.titular_id
left join public.caso k on k.ubicacion_id = u.id;

-- ===== Triggers =====
create or replace function public.tg_ubicacion_caso() returns trigger language plpgsql set search_path = public as $$
begin
  insert into public.caso (ubicacion_id) values (new.id) on conflict do nothing;
  return new;
end $$;
create trigger ubicacion_crea_caso after insert on public.ubicacion for each row execute function public.tg_ubicacion_caso();

create or replace function public.tg_touch() returns trigger language plpgsql set search_path = public as $$
begin new.updated_at := now(); return new; end $$;
create trigger titular_touch before update on public.titular for each row execute function public.tg_touch();
create trigger ubicacion_touch before update on public.ubicacion for each row execute function public.tg_touch();

-- Antes de guardar el caso: fechas por defecto y estado final automático
create or replace function public.tg_caso_reglas() returns trigger language plpgsql set search_path = public as $$
begin
  new.updated_at := now();
  new.updated_by := auth.uid();
  if new.contactado then
    new.contacto_fecha := coalesce(new.contacto_fecha, current_date);
    new.contacto_canal := coalesce(new.contacto_canal, 'Teléfono');
  else
    new.contacto_fecha := null; new.contacto_canal := null;
  end if;
  if new.boleta_emitida then new.boleta_fecha := coalesce(new.boleta_fecha, current_date); else new.boleta_fecha := null; end if;
  if new.pagado then new.pago_fecha := coalesce(new.pago_fecha, current_date); else new.pago_fecha := null; end if;
  if new.pagado and not old.pagado then
    new.estado_final := 'Pagado';
  elsif new.estado_final = 'Pendiente' and (new.contactado or new.quiere_pagar or new.boleta_emitida) then
    new.estado_final := 'En gestión';
  end if;
  return new;
end $$;
create trigger caso_reglas before update on public.caso for each row execute function public.tg_caso_reglas();

-- Después de guardar el caso: boletas e historial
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

  if new.contactado is distinct from old.contactado then cambios := cambios || jsonb_build_object('contactado', new.contactado); end if;
  if new.contacto_canal is distinct from old.contacto_canal then cambios := cambios || jsonb_build_object('contacto_canal', new.contacto_canal); end if;
  if new.contacto_fecha is distinct from old.contacto_fecha then cambios := cambios || jsonb_build_object('contacto_fecha', new.contacto_fecha); end if;
  if new.quiere_pagar is distinct from old.quiere_pagar then cambios := cambios || jsonb_build_object('quiere_pagar', new.quiere_pagar); end if;
  if new.boleta_emitida is distinct from old.boleta_emitida then cambios := cambios || jsonb_build_object('boleta_emitida', new.boleta_emitida, 'monto', v_monto); end if;
  if new.boleta_fecha is distinct from old.boleta_fecha then cambios := cambios || jsonb_build_object('boleta_fecha', new.boleta_fecha); end if;
  if new.pagado is distinct from old.pagado then cambios := cambios || jsonb_build_object('pagado', new.pagado); end if;
  if new.pago_fecha is distinct from old.pago_fecha then cambios := cambios || jsonb_build_object('pago_fecha', new.pago_fecha); end if;
  if new.estado_final is distinct from old.estado_final then cambios := cambios || jsonb_build_object('estado_final', new.estado_final); end if;
  if new.nota is distinct from old.nota then cambios := cambios || jsonb_build_object('nota', new.nota); end if;
  if cambios <> '{}'::jsonb then
    insert into public.evento (ubicacion_id, titular_id, tipo, detalle) values (new.ubicacion_id, v.titular_id, 'caso', cambios);
  end if;
  return new;
end $$;
create trigger caso_efectos after update on public.caso for each row execute function public.tg_caso_efectos();

create or replace function public.tg_titular_evento() returns trigger language plpgsql set search_path = public as $$
declare cambios jsonb := '{}'::jsonb;
begin
  if new.telefono is distinct from old.telefono then cambios := cambios || jsonb_build_object('telefono', jsonb_build_object('antes', old.telefono, 'ahora', new.telefono)); end if;
  if new.email is distinct from old.email then cambios := cambios || jsonb_build_object('email', jsonb_build_object('antes', old.email, 'ahora', new.email)); end if;
  if new.domicilio is distinct from old.domicilio then cambios := cambios || jsonb_build_object('domicilio', jsonb_build_object('antes', old.domicilio, 'ahora', new.domicilio)); end if;
  if cambios <> '{}'::jsonb then
    insert into public.evento (titular_id, tipo, detalle) values (new.id, 'datos', cambios);
  end if;
  return new;
end $$;
create trigger titular_evento after update on public.titular for each row execute function public.tg_titular_evento();

create or replace function public.tg_tarifa_evento() returns trigger language plpgsql set search_path = public as $$
begin
  insert into public.evento (tipo, detalle) values ('tarifa', jsonb_build_object('tramite_tipo_id', new.tramite_tipo_id, 'monto', new.monto, 'vigente_desde', new.vigente_desde, 'resolucion', new.resolucion));
  return new;
end $$;
create trigger tarifa_evento after insert on public.tarifa for each row execute function public.tg_tarifa_evento();

-- ===== Seguridad: solo usuarios autenticados =====
alter table public.cementerio enable row level security;
alter table public.tramite_tipo enable row level security;
alter table public.tarifa enable row level security;
alter table public.titular enable row level security;
alter table public.ubicacion enable row level security;
alter table public.caso enable row level security;
alter table public.boleta enable row level security;
alter table public.evento enable row level security;
alter table public.importacion enable row level security;
alter table public.snapshot_deuda enable row level security;

do $$
declare t text;
begin
  foreach t in array array['cementerio','tramite_tipo','tarifa','titular','ubicacion','caso','boleta','importacion','snapshot_deuda'] loop
    execute format('create policy "autenticados leen" on public.%I for select to authenticated using (true)', t);
    execute format('create policy "autenticados insertan" on public.%I for insert to authenticated with check (true)', t);
    execute format('create policy "autenticados actualizan" on public.%I for update to authenticated using (true) with check (true)', t);
  end loop;
end $$;
-- El historial no se edita ni se borra
create policy "autenticados leen" on public.evento for select to authenticated using (true);
create policy "autenticados insertan" on public.evento for insert to authenticated with check (true);

revoke all on all tables in schema public from anon;
revoke execute on all functions in schema public from anon, public;
grant execute on all functions in schema public to authenticated;
