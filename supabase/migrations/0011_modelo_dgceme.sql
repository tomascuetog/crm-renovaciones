-- Fase 1 · Modelo para la base DGCEME (nichos), UT trimestral y tarifas de la Ley Arancelaria.
-- Todo es aditivo: no se borra nada existente.

-- ===== Parámetros generales =====
create table if not exists public.parametro (
  clave text primary key,
  valor text,
  descripcion text,
  updated_at timestamptz not null default now()
);
alter table public.parametro enable row level security;
create policy "permitidos leen" on public.parametro for select to authenticated using (public.es_permitido());
create policy "permitidos insertan" on public.parametro for insert to authenticated with check (public.es_permitido());
create policy "permitidos actualizan" on public.parametro for update to authenticated using (public.es_permitido()) with check (public.es_permitido());
insert into public.parametro (clave, valor, descripcion) values
  ('anios_desafectar', null, 'Años sin pagar a partir de los cuales un nicho pasa a «Para desafectar». Vacío = no se aplica.')
on conflict (clave) do nothing;

-- ===== Unidad Tarifaria por trimestre =====
create table if not exists public.unidad_tarifaria (
  trimestre text primary key,             -- p. ej. '4T 2026'
  desde date not null unique,
  hasta date not null,
  valor numeric(12,2) not null check (valor > 0),
  norma text,
  created_at timestamptz not null default now(),
  check (hasta >= desde)
);
alter table public.unidad_tarifaria enable row level security;
create policy "permitidos leen" on public.unidad_tarifaria for select to authenticated using (public.es_permitido());
create policy "permitidos insertan" on public.unidad_tarifaria for insert to authenticated with check (public.es_permitido());
create policy "permitidos actualizan" on public.unidad_tarifaria for update to authenticated using (public.es_permitido()) with check (public.es_permitido());

-- ===== Tarifas de la Ley Arancelaria, en UT =====
create table if not exists public.tarifa_ley (
  id serial primary key,
  ley text not null default 'Ley 6.928 Arancelaria 2026',
  articulo text not null,
  item text not null,
  concepto text not null,
  alcance text not null,                  -- texto de la ley: «Chacarita y Flores», «Recoleta», «Todos»…
  cementerios text[],                     -- cementerios a los que aplica (null = todos)
  base_cobro text not null,               -- «Por año», «Por m² por año», «Por trámite»…
  ut numeric(10,2),                       -- null = sin cargo
  aplica text not null default 'otro'
    check (aplica in ('nicho_ataud','nicho_urna','nicho_urna_varios','nicho_cenizas','nicho_urna_recoleta','terreno','tasa_boveda','otro')),
  fila_desde int,
  fila_hasta int,
  vigente_desde date not null default '2026-01-01',
  unique (ley, articulo, item)
);
alter table public.tarifa_ley enable row level security;
create policy "permitidos leen" on public.tarifa_ley for select to authenticated using (public.es_permitido());
create policy "permitidos insertan" on public.tarifa_ley for insert to authenticated with check (public.es_permitido());
create policy "permitidos actualizan" on public.tarifa_ley for update to authenticated using (public.es_permitido()) with check (public.es_permitido());

-- Valor de la UT vigente a una fecha (el último trimestre que empezó antes o ese día)
create or replace function public.valor_ut(p_fecha date default current_date) returns numeric
language sql stable set search_path = public as $$
  select valor from public.unidad_tarifaria where desde <= p_fecha order by desde desc limit 1
$$;

-- Art. 85: se redondea a la decena; si la cifra de las unidades es 0 a 5, hacia abajo; si es 6 a 9, hacia arriba
create or replace function public.redondeo_art85(p numeric) returns numeric
language sql immutable as $$
  select case when p is null then null
              when (floor(p)::bigint % 10) <= 5 then floor(p) - (floor(p)::bigint % 10)
              else floor(p) - (floor(p)::bigint % 10) + 10 end
$$;

-- UT de un nicho para ataúd según cementerio y fila
create or replace function public.ut_nicho(p_cementerio text, p_fila int) returns numeric
language sql stable set search_path = public as $$
  select ut from public.tarifa_ley
  where aplica = 'nicho_ataud'
    and (cementerios is null or p_cementerio = any (cementerios))
    and p_fila between fila_desde and fila_hasta
  order by vigente_desde desc limit 1
$$;

-- ===== Nicho: campos del padrón DGCEME =====
alter table public.ubicacion
  add column if not exists sector text,
  add column if not exists fila_num int,
  add column if not exists fallecidos text,
  add column if not exists cant_fallecidos int,
  add column if not exists ultimo_pago_fecha date,
  add column if not exists ultimo_pago_importe numeric(14,2),
  add column if not exists pago_a_imputar boolean not null default false,
  add column if not exists origen text not null default 'crm' check (origen in ('crm','dgceme','sin_padron')),
  add column if not exists renovo_en date,           -- dejó de figurar como deudor en la base DGCEME (o avanzó su vencimiento)
  add column if not exists corte_id bigint references public.importacion(id),
  add column if not exists observacion_origen text,
  add column if not exists ut_anual numeric(10,2),    -- UT por año que le corresponde (precalculada)
  add column if not exists tarifa_actual numeric(14,2); -- $ por año a la UT vigente, con redondeo art. 85 (precalculada)
create index if not exists ubicacion_sector_idx on public.ubicacion (sector);
create index if not exists ubicacion_origen_idx on public.ubicacion (origen);

-- Tarifa precalculada: se completa al insertar o cambiar fila/cementerio/tipo
create or replace function public.tg_ubicacion_tarifa() returns trigger
language plpgsql set search_path = public as $$
declare v_cem text;
begin
  if new.fila_num is null and new.fila ~ '^\d+$' then new.fila_num := new.fila::int; end if;
  select nombre into v_cem from public.cementerio where id = new.cementerio_id;
  if new.tipo = 'Nicho' and new.fila_num is not null then
    new.ut_anual := public.ut_nicho(v_cem, new.fila_num);
  else
    new.ut_anual := null;
  end if;
  new.tarifa_actual := public.redondeo_art85(new.ut_anual * public.valor_ut());
  return new;
end $$;
create trigger ubicacion_tarifa before insert or update of fila, fila_num, cementerio_id, tipo on public.ubicacion
  for each row execute function public.tg_ubicacion_tarifa();

-- Recalcula todas las tarifas (cuando cambia la UT, las tarifas de la ley o empieza un trimestre)
create or replace function public.recalcular_tarifas() returns int
language plpgsql set search_path = public as $$
declare n int; v_ut numeric := public.valor_ut();
begin
  update public.ubicacion u set
    ut_anual = x.ut,
    tarifa_actual = public.redondeo_art85(x.ut * v_ut)
  from (
    select u2.id, case when u2.tipo = 'Nicho' and u2.fila_num is not null then public.ut_nicho(c.nombre, u2.fila_num) end as ut
    from public.ubicacion u2 join public.cementerio c on c.id = u2.cementerio_id
  ) x
  where x.id = u.id
    and (u.ut_anual is distinct from x.ut or u.tarifa_actual is distinct from public.redondeo_art85(x.ut * v_ut));
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.tg_recalcular_tarifas() returns trigger
language plpgsql set search_path = public as $$
begin perform public.recalcular_tarifas(); return null; end $$;
create trigger ut_recalcula after insert or update or delete on public.unidad_tarifaria
  for each statement execute function public.tg_recalcular_tarifas();
create trigger tarifa_ley_recalcula after insert or update or delete on public.tarifa_ley
  for each statement execute function public.tg_recalcular_tarifas();

-- Todos los días a las 03:10: si empezó un trimestre, se aplica la UT nueva
select cron.schedule('recalcular_tarifas_diario', '10 6 * * *', $$select public.recalcular_tarifas()$$);

-- ===== Titular =====
alter table public.titular
  add column if not exists tipo_doc text,
  add column if not exists estado_dni text check (estado_dni in ('Válido','Válido (6 dígitos)','A revisar','Sin DNI')),
  add column if not exists jubilado boolean not null default false,
  add column if not exists jubilado_doc text check (jubilado_doc in ('Sin documentación','Presentada','Aprobada'));

-- Medios de contacto: varios teléfonos y mails por titular, con origen y estado
create table if not exists public.medio_contacto (
  id bigserial primary key,
  titular_id uuid not null references public.titular(id) on delete cascade,
  tipo text not null check (tipo in ('tel','mail')),
  valor text not null,
  valor_norm text generated always as (case when tipo = 'tel' then regexp_replace(valor, '\D', '', 'g') else lower(trim(valor)) end) stored,
  origen text not null default 'crm' check (origen in ('registro','llamados','para_mails','crm')),
  estado text not null default 'Sin probar' check (estado in ('Sin probar','Funciona','Inválido')),
  principal boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (titular_id, tipo, valor_norm)
);
create index if not exists medio_contacto_titular_idx on public.medio_contacto (titular_id);
alter table public.medio_contacto enable row level security;
create policy "permitidos leen" on public.medio_contacto for select to authenticated using (public.es_permitido());
create policy "permitidos insertan" on public.medio_contacto for insert to authenticated with check (public.es_permitido());
create policy "permitidos actualizan" on public.medio_contacto for update to authenticated using (public.es_permitido()) with check (public.es_permitido());
create policy "permitidos borran" on public.medio_contacto for delete to authenticated using (public.es_permitido());

-- ===== Contacto: resultado de lista y teléfono usado =====
alter table public.contacto
  add column if not exists resultado text check (resultado in
    ('No atiende','Número inválido','Sin teléfono','Quiere pagar','Va presencial','Volver a llamar','Pagó','No renueva','Otro')),
  add column if not exists medio_valor text;

-- Si el contacto dio «Número inválido», ese teléfono queda marcado como inválido; si hubo respuesta, como «Funciona»
create or replace function public.tg_contacto_medio() returns trigger
language plpgsql set search_path = public as $$
declare v_tit uuid;
begin
  if new.medio_valor is null or new.canal not in ('Teléfono','WhatsApp') then return new; end if;
  select titular_id into v_tit from public.ubicacion where id = new.ubicacion_id;
  if v_tit is null then return new; end if;
  update public.medio_contacto set
    estado = case when new.resultado = 'Número inválido' then 'Inválido'
                  when new.resultado in ('Quiere pagar','Va presencial','Volver a llamar','Pagó','No renueva') then 'Funciona'
                  else estado end,
    updated_at = now()
  where titular_id = v_tit and tipo = 'tel' and valor_norm = regexp_replace(new.medio_valor, '\D', '', 'g');
  return new;
end $$;
create trigger contacto_medio after insert or update of resultado, medio_valor on public.contacto
  for each row execute function public.tg_contacto_medio();

-- ===== Boleta: datos del sistema de boletas =====
alter table public.boleta
  add column if not exists bui text,
  add column if not exists sicba text,
  add column if not exists vencimiento date;
create index if not exists boleta_bui_idx on public.boleta (bui);

-- ===== Cortes de base =====
alter table public.importacion
  add column if not exists tipo text not null default 'generico' check (tipo in ('generico','dgceme','llamados')),
  add column if not exists fecha_corte date;

-- ===== Situación del nicho =====
create or replace function public.situacion_nicho(p_renovo date, p_pago_imputar boolean, p_periodos int) returns text
language sql stable set search_path = public as $$
  select case
    when p_renovo is not null then 'Renovó'
    when p_pago_imputar then 'Al día · pago a imputar'
    when coalesce(p_periodos, 0) = 0 then 'Por vencer'
    when (select nullif(valor, '')::int from public.parametro where clave = 'anios_desafectar') is not null
         and p_periodos > (select valor::int from public.parametro where clave = 'anios_desafectar') then 'Para desafectar'
    else 'Deudor' end
$$;

-- ===== Vista: tarifa por fila (UT) cuando existe; si no, la tarifa del trámite =====
create or replace view public.v_ubicacion with (security_invoker = true) as
select
  u.id, u.id_externo, u.cementerio_id, c.nombre as cementerio, u.galeria_seccion, u.fila, u.numero, u.tipo,
  u.tramite_tipo_id, tt.nombre as tramite, u.vencimiento,
  (u.vencimiento - current_date) as dias,
  t.id as titular_id, t.apellido, t.nombre, t.dni, t.email, t.telefono, t.domicilio,
  coalesce(u.tarifa_actual, public.tarifa_vigente(u.tramite_tipo_id), 0) as tarifa,
  public.periodos_adeudados(u.vencimiento, tt.duracion_meses) as periodos,
  case when u.pago_a_imputar or u.renovo_en is not null then 0
       else coalesce(u.tarifa_actual, public.tarifa_vigente(u.tramite_tipo_id), 0) * public.periodos_adeudados(u.vencimiento, tt.duracion_meses) end as deuda,
  k.contactado, k.contacto_canal, k.contacto_fecha, k.quiere_pagar, k.boleta_emitida, k.boleta_fecha,
  k.pagado, k.pago_fecha, k.estado_final, k.nota, k.updated_at as caso_updated_at,
  (select count(*) from public.contacto ct where ct.ubicacion_id = u.id)::int as contactos_n,
  (select ct.comentario from public.contacto ct where ct.ubicacion_id = u.id order by ct.fecha desc, ct.id desc limit 1) as ultimo_comentario,
  -- columnas nuevas (al final)
  u.sector, u.fila_num, u.fallecidos, u.cant_fallecidos, u.ultimo_pago_fecha, u.ultimo_pago_importe,
  u.pago_a_imputar, u.origen, u.renovo_en, u.ut_anual,
  public.situacion_nicho(u.renovo_en, u.pago_a_imputar, public.periodos_adeudados(u.vencimiento, tt.duracion_meses)) as situacion,
  (select ct.resultado from public.contacto ct where ct.ubicacion_id = u.id order by ct.fecha desc, ct.id desc limit 1) as ultimo_resultado,
  t.tipo_doc, t.estado_dni, t.jubilado
from public.ubicacion u
join public.cementerio c on c.id = u.cementerio_id
join public.tramite_tipo tt on tt.id = u.tramite_tipo_id
left join public.titular t on t.id = u.titular_id
left join public.caso k on k.ubicacion_id = u.id;

revoke execute on all functions in schema public from anon, public;
grant execute on all functions in schema public to authenticated;
grant execute on function public.latido() to anon;
