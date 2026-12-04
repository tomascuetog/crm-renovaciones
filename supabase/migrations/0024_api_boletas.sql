-- Integración con el sistema de Boleta Única: «Enviar boleta» arma, por nicho, el formulario de la boleta
-- (entidad, vencimiento, contribuyente y concepto con sus detalles) y lo manda al sistema que la genera.

-- 1. Catálogo de conceptos de la boleta (Listado de conceptos con UT, 4.º trimestre 2026)
create table if not exists public.concepto_boleta (
  id bigint generated always as identity primary key,
  codigo text not null,
  descripcion text not null,
  ut numeric not null,
  vigente_desde date not null default '2026-10-01'
);
alter table public.concepto_boleta enable row level security;
create policy "permitidos leen" on public.concepto_boleta for select using ((select public.es_permitido()));
create policy "permitidos actualizan" on public.concepto_boleta for update using ((select public.es_permitido())) with check ((select public.es_permitido()));
create policy "permitidos insertan" on public.concepto_boleta for insert with check ((select public.es_permitido()));
grant select, insert, update on public.concepto_boleta to authenticated;
insert into public.concepto_boleta (codigo, descripcion, ut) values
  ('02.01.09', 'Derechos de construcción de Bóvedas o Panteones', 48.9),
  ('02.01.11', 'Construcciones no encuadradas en tipos antes descriptos', 48.9),
  ('02.01.13', 'Cementerio Alemán y Británico', 48.9),
  ('02.01.15', 'Sepulturas. Colocación de monumento o lápida identificatoria', 12.2),
  ('02.04.01', 'Arrendamiento Chacarita/Flores. Nicho en Galerías: 1a. Fila por año', 36.25),
  ('02.04.02', 'Arrendamiento Chacarita/Flores. Nicho en Galerías: 2a. y 3a.Filas por año', 78.74),
  ('02.04.03', 'Arrendamiento Chacarita/Flores. Nicho en Galerías: 4a. Fila por año', 33.5),
  ('02.04.04', 'Arrendamiento Chacarita/Flores. Nicho en Galerías: 5a. Fila por año', 32.34),
  ('02.04.05', 'Arrendamiento Chacarita/Flores. Nicho en Galerías: 6a. Fila por año', 26.39),
  ('02.04.10', 'Recoleta. Arrendamiento de nichos para ataúdes. 1a. a 3a. Filas por año', 252.85),
  ('02.04.11', 'Recoleta. Arrendamiento de nichos para ataúdes. 4a. Fila por año', 142.74),
  ('02.04.12', 'Recoleta. Arrendamiento de nichos para ataúdes. 5a. Fila por año', 136.11),
  ('02.04.13', 'Recoleta. Arrendamiento de nichos para ataúdes. 6a. Fila por año', 81.12),
  ('02.04.14', 'Chacarita/Flores. Nichos p/urnas 1o2 restos y/o cenizas. 1a. y 2a. Filas por año', 18.98),
  ('02.04.15', 'Chacarita/Flores. Nichos p/urnas 1o2 restos y/o cenizas. 3a. a 5a. Filas por año', 28.34),
  ('02.04.16', 'Chacarita/Flores.Nichos p/urnas 1o2 restos/cenizas. 6a. fila en adelante p/año', 14.3),
  ('02.04.17', 'Chacarita/Flores. Nichos para urnas varios restos. 1a. Fila por año', 19.37),
  ('02.04.18', 'Chacarita/Flores. Nichos para urnas varios restos. 2a. y 3a. Filas por año', 35.75),
  ('02.04.19', 'Chacarita/Flores. Nichos para urnas varios restos. 4a. Fila por año', 23.66),
  ('02.04.20', 'Chacarita/Flores. Nichos para urnas varios restos. 5a. fila en adelante por año', 18.98),
  ('02.04.21', 'Chacarita/Flores. Nichos para cenizas. 1a. a 4a. Filas por año', 14.3),
  ('02.04.22', 'Chacarita/Flores. Nichos para cenizas. 5a. a 9a. Filas por año', 19.37),
  ('02.04.23', 'Chacarita/Flores. Nichos para cenizas. 10 a. fila en adelante por año', 9.23),
  ('02.04.24', 'Cementerio de la Recoleta. Única por año', 90.87),
  ('02.05.01', 'Concesiones de Terrenos y Subsuelo por m2  y por año. Cementerio de la Recoleta', 53.56),
  ('02.05.02', 'Concesiones Terrenos/Subsuelo p/m2/año. Cem Chacarita/Flores 1a. Categoría', 24.05),
  ('02.05.03', 'Concesiones Terrenos/Subsuelo p/m2/año. Cem. Chacarita/Flores 2a. Categoría', 21.45),
  ('02.05.04', 'Concesiones Terrenos/Subsuelo p/m2/año. Cem. Chacarita/Flores 3a. Categoría', 18.85),
  ('02.06.02', 'Inscripción. Patente de cuidadores renovable x año Cementerio Chacarita y Flores ART 135', 119.73),
  ('02.06.03', 'Inscripción. Patente de cuidadores renovable x año Cementerio de la Recoleta ART 135', 119.73),
  ('02.12.08', 'Servicio de Inhumación/Acceso a Bóveda o panteón', 37.05),
  ('02.12.09', 'Servicio de Inhumación/Acceso a Nicho', 20.15),
  ('02.12.10', 'Servicio de Inhumación/Acceso a Sepultura tradicional', 81.25),
  ('02.12.11', 'Servicio de Inhumación/Acceso a Prorroga por cada año de sepultura por falta de reducción', 52.65),
  ('02.12.14', 'Entre cementerios de CABA. Traslado Ataúd Grande', 91.65),
  ('02.12.15', 'Entre cementerios de CABA. Traslado Ataúd Chico', 46.15),
  ('02.12.20', 'Cremación de cadáveres. Procedente de bóveda o panteón: Ataúd Grande', 134.85),
  ('02.12.21', 'Cremación de cadáveres. Procedente de bóveda o panteón: Ataúd Chico o Urna', 55.54),
  ('02.12.22', 'Cremación de cadáveres. Procedente del interior o exterior: Ataúd Grande', 151.45),
  ('02.12.23', 'Cremación de cadáveres. Procedente del interior o exterior: Ataúd Chico o Urna', 84.5),
  ('02.12.24', 'Cremación de cadáveres. Cremación directa de ataúd grande', 137.75),
  ('02.12.25', 'Cremación de cadáveres. Procedente de nicho del GCABA. Ataúd Grande', 84.5),
  ('02.12.26', 'Cremación de cadáveres. Procedente de nicho del GCABA. Ataúd Chico o Urna', 42.25),
  ('02.12.27', 'Dep Ataúd. Dest/Proc int/ext del país por falta de doc. u otros conceptos p/15 días corridos (falta doc.): Ataúd', 63.05),
  ('02.12.28', 'Dep Urna. Dest/Proc int/ext país por falta de doc. u otros conceptos p/15 días corridos (Falta de doc.): Urna', 29.25),
  ('02.12.30', 'P/refacción de pintura o higienización de bovedas o panteones - exceda 15 dias corridos x/c mes siguiente o fraccion: Ataud', 38.35),
  ('02.12.31', 'P/refacción de pintura o higienización de bovedas o panteones - exceda 15 dias corridos x/c mes siguiente o fraccion: Urna', 16.25),
  ('02.12.32', 'P/Serv.Adm/Mant. Anual p/bóveda/panteón y p/mt2 (c/exclus.a Asoc.Mutuales reconoc.) Cem. Recoleta', 34.08),
  ('02.12.33', 'P/Serv.Adm./Mant. Anual p/bóv/pant. p/mt2(c/exclus.a Asoc.Mutuales reconoc.) Cem. Chacarita y Flores: 1ra Categoría', 19.58),
  ('02.12.34', 'P/Serv/Adm/Mant. Anual p/bóv/pant p/mt2  (c/exclus.a Asoc.Mutuales reconoc.) Cem. Chacarita y Flores: 2da Categoría', 15.95),
  ('02.12.35', 'P/Serv.Adm./Mant. Anual p/bóv/pant  p/mt2(c/exclus.a Asoc.Mutuales reconoc.)  Cem. Chacarita y Flores: 3ra Categoría', 13.78),
  ('02.12.36', 'Introduc de Ataúdes y/o urnas destino Enterratorio  (proced.int/ext de la Rep. Arg) : Ataúd Grande', 126.75),
  ('02.12.37', 'Introduc de Ataúdes y/o urnas destino Enterratorio  (proced.int/ext de la Rep. Arg): Ataúd Chico o Urna', 48.75),
  ('02.12.38', 'Introduc de Ataúdes  y/o urnas (proced.int/ext de la Rep. Arg) destino Nicho del GCABA.: Ataúd Grande', 83.85),
  ('02.12.39', 'Introduc de Ataúdes y/o urnas  (proced.int/ext de la Rep. Arg)  destino Nicho del GCABA.: Ataúd Chico o Urna', 42.9),
  ('02.12.40', 'Introduc de Ataúdes destino Crematorio: Ataúd Grande', 92.3),
  ('02.12.41', 'Introduc de Ataúdes destino Crematorio: Ataúd Chico o Urna', 40.95),
  ('02.12.43', 'Servicio de Inhumación/Acceso a Sepultura en Cementerio Parque', 183.3),
  ('02.12.45', 'Servicio de Inhumación/Acceso a Exhumación de sepultura a pedido de parte interesada antes del venc. Legal y c/orden judicial', 431.6),
  ('02.12.47', 'Servicio de Inhumación/Acceso a Sepultura tradicional menor', 36.4),
  ('02.12.48', 'Cremación de cadáveres. Cremación directa de ataúd chico hasta 3 años', 40.6),
  ('02.12.49', 'Cremación de cadáveres. Restos procedentes de enterratorio', 22.1),
  ('02.12.50', 'P/admisión de servicio realizado x empresa de serv. Funebres radicada y habilitada en extraña juridicción', 122.85),
  ('02.12.51', 'Descuento jubilados y pensionados 50%. Servicio de Inhumación/Acceso a Nicho', 10.08),
  ('02.12.52', 'Descuento jubilados y pensionados 50%. Servicio de Inhumación/Acceso a Sepultura tradicional', 40.63),
  ('02.12.53', 'Descuento jubilados y pensionados 50%. Servicio de Inhumación/Acceso a Sepultura tradicional menor', 18.2),
  ('02.12.54', 'Remoción de ataúd grande en bóveda', 22.75),
  ('02.12.55', 'Remoción de ataúd chico o urna en bóveda', 13),
  ('02.12.57', 'Declaración Jurada de cremación voluntaria', 18.5),
  ('02.13.01', 'Informe o certificado ref. a concesiones de terrenos para bóvedas a pedido de parte interesada, escribano o referencista, relativo a medidas, linderos, inscripción, deuda o cualquier interdicción', 13),
  ('02.13.03', 'Duplicado de título de bóveda/panteón', 24.7),
  ('02.13.04', 'Solicitud de fraccion.de bóvedas-Cementerio de Chacarita y Flores', 65.65),
  ('02.13.05', 'Solicitud de fraccion.de bóvedas-Cementerio de la Recoleta', 155.35),
  ('02.13.06', 'Solicitudes de transf.de titularidad de bóvedas-Cem.de Chac.y Flores', 52.65),
  ('02.13.07', 'Solicitudes de transf.de titularidad de bóvedas-Cem.de la Recoleta', 110.24),
  ('02.13.08', 'Solicitud de búsqueda de fallecidos en libros de cementerios', 2.8),
  ('02.13.09', 'Solicitud de inhumación empresas fúnebres. Presentación sellado de inhumación', 5.2),
  ('02.14.01', 'Descuento Jubilados y Pensionados 50%. Sepulturas. Colocación de monumento o lápida identificatoria', 6.1),
  ('02.14.05', 'Descuento Jubilados y Pensionados 50%. Arrendamiento Chacarita/Flores. Nicho en Galerías: 1a. Fila por año', 18.13),
  ('02.14.06', 'Descuento Jubilados y Pensionados 50%. Arrendamiento Chacarita/Flores. Nicho en Galerías: 2a. y 3a.Filas por año', 39.37),
  ('02.14.07', 'Descuento Jubilados y Pensionados 50%. Arrendamiento Chacarita/Flores. Nicho en Galerías: 4a. Fila por año', 16.75),
  ('02.14.08', 'Descuento Jubilados y Pensionados 50%. Arrendamiento Chacarita/Flores. Nicho en Galerías: 5a. Fila por año', 16.17),
  ('02.14.09', 'Descuento Jubilados y Pensionados 50%. Arrendamiento Chacarita/Flores. Nicho en Galerías: 6a. Fila por año', 13.2),
  ('02.14.10', 'Descuento Jubilados y Pensionados 50%. Recoleta. Arrendamiento de nichos para ataúdes. 1a. a 3a. Filas por año', 126.425),
  ('02.14.11', 'Descuento Jubilados y Pensionados 50%. Recoleta. Arrendamiento de nichos para ataúdes. 4a. Fila por año', 71.37),
  ('02.14.12', 'Descuento Jubilados y Pensionados 50%. Recoleta. Arrendamiento de nichos para ataúdes. 5a. Fila por año', 68.055),
  ('02.14.13', 'Descuento Jubilados y Pensionados 50%. Recoleta. Arrendamiento de nichos para ataúdes. 6a. Fila por año', 40.56),
  ('02.14.14', 'Descuento Jubilados y Pensionados 50%. Chacarita/Flores. Nichos p/urnas 1o2 restos y/o cenizas. 1a. y 2a. Filas por año', 9.49),
  ('02.14.15', 'Descuento Jubilados y Pensionados 50%. Chacarita/Flores. Nichos p/urnas 1o2 restos y/o cenizas. 3a. a 5a. Filas por año', 14.17),
  ('02.14.16', 'Descuento Jubilados y Pensionados 50%. Chacarita/Flores.Nichos p/urnas 1o2 restos/cenizas. 6a. fila en adelante p/año', 7.15),
  ('02.14.17', 'Descuento Jubilados y Pensionados 50%. Chacarita/Flores. Nichos para urnas varios restos. 1a. Fila por año', 9.685),
  ('02.14.18', 'Descuento Jubilados y Pensionados 50%. Chacarita/Flores. Nichos para urnas varios restos. 2a. y 3a. Filas por año', 17.88),
  ('02.14.19', 'Descuento Jubilados y Pensionados 50%. Chacarita/Flores. Nichos para urnas varios restos. 4a. Fila por año', 11.83),
  ('02.14.20', 'Descuento Jubilados y Pensionados 50%. Chacarita/Flores. Nichos para urnas varios restos. 5a. fila en adelante por año', 9.49),
  ('02.14.21', 'Descuento Jubilados y Pensionados 50%. Chacarita/Flores. Nichos para cenizas. 1a. a 4a. Filas por año', 7.15),
  ('02.14.22', 'Descuento Jubilados y Pensionados 50%. Chacarita/Flores. Nichos para cenizas. 5a. a 9a. Filas por año', 9.685),
  ('02.14.23', 'Descuento Jubilados y Pensionados 50%. Chacarita/Flores. Nichos para cenizas. 10 a. fila en adelante por año', 4.62),
  ('02.14.24', 'Descuento Jubilados y Pensionados 50%. Cremación de cadáveres. Procedente de bóveda o panteón: Ataúd Grande', 67.43),
  ('02.14.25', 'Descuento Jubilados y Pensionados 50%. Cremación de cadáveres. Procedente de bóveda o panteón: Ataúd Chico o Urna', 27.77),
  ('02.14.26', 'Descuento Jubilados y Pensionados 50%. Cremación de cadáveres. Procedente del interior o exterior: Ataúd Grande', 75.73),
  ('02.14.27', 'Descuento Jubilados y Pensionados 50%. Cremación de cadáveres. Procedente del interior o exterior: Ataúd Chico o Urna', 42.25),
  ('02.14.28', 'Descuento Jubilados y Pensionados 50%. Cremación de cadáveres. Cremación directa de ataúd grande', 68.88),
  ('02.14.29', 'Descuento Jubilados y Pensionados 50%. Cremación de cadáveres. Cremación directa de ataúd chico hasta 3 años', 20.3),
  ('02.14.30', 'Descuento Jubilados y Pensionados 50%. Cremación de cadáveres. Procedente de nicho del GCABA. Ataúd Grande', 42.25),
  ('02.14.31', 'Descuento Jubilados y Pensionados 50%. Cremación de cadáveres. Procedente de nicho del GCABA. Ataúd Chico o Urna', 21.125),
  ('02.14.32', 'Descuento Jubilados y Pensionados 50%. Cremación de cadáveres. Restos procedentes de enterratorio', 11.05),
  ('02.14.33', 'Descuento Jubilados y Pensionados 50%. Cementerio de la Recoleta. Única por año', 45.44),
  ('60.01.01', 'Entrada Residentes nacionales con intermediación de agencias/guías de turismo', 7),
  ('60.01.01', 'Turistas internacionales', 28),
  ('60.01.02', 'Fondo de Garantía turística. Material bibliográfico (valor hasta)', 44.85),
  ('60.01.03', 'Fondo de Garantía turística. Visita guiada', 32.5);

-- 2. Código de concepto de cada tarifa de la ley (y el de jubilados y pensionados, con 50 % de descuento)
alter table public.tarifa_ley add column if not exists codigo_boleta text, add column if not exists codigo_boleta_jubilado text;
update public.tarifa_ley t set codigo_boleta = m.cod, codigo_boleta_jubilado = m.jub
from (values
  ('1.1.1.1', '02.04.01', '02.14.05'), ('1.1.1.2', '02.04.02', '02.14.06'), ('1.1.1.3', '02.04.03', '02.14.07'),
  ('1.1.1.4', '02.04.04', '02.14.08'), ('1.1.1.5', '02.04.05', '02.14.09'),
  ('1.2.1', '02.04.10', '02.14.10'), ('1.2.2', '02.04.11', '02.14.11'), ('1.2.3', '02.04.12', '02.14.12'), ('1.2.4', '02.04.13', '02.14.13'),
  ('2.1.1.1', '02.04.14', '02.14.14'), ('2.1.1.2', '02.04.15', '02.14.15'), ('2.1.1.3', '02.04.16', '02.14.16'),
  ('2.1.2.1', '02.04.17', '02.14.17'), ('2.1.2.2', '02.04.18', '02.14.18'), ('2.1.2.3', '02.04.19', '02.14.19'), ('2.1.2.4', '02.04.20', '02.14.20'),
  ('2.1.3.1', '02.04.21', '02.14.21'), ('2.1.3.2', '02.04.22', '02.14.22'), ('2.1.3.3', '02.04.23', '02.14.23'),
  ('2.2.1', '02.04.24', '02.14.33'),
  ('3.1', '02.05.01', null), ('3.2.1', '02.05.02', null), ('3.2.2', '02.05.03', null), ('3.2.3', '02.05.04', null),
  ('5.1', '02.12.32', null), ('5.2.1', '02.12.33', null), ('5.2.2', '02.12.34', null), ('5.2.3', '02.12.35', null)
) m(item, cod, jub)
where t.item = m.item;

-- Tarifa de ley de un nicho para ataúd según cementerio y fila (la 7.ª se cobra como 6.ª)
create or replace function public.tarifa_ley_nicho(p_cementerio text, p_fila integer) returns bigint
language sql stable set search_path = public as $$
  select id from public.tarifa_ley
  where aplica = 'nicho_ataud' and (cementerios is null or p_cementerio = any (cementerios))
    and least(p_fila, 6) between fila_desde and fila_hasta
  order by vigente_desde desc limit 1
$$;

-- 3. Parámetros del formulario
insert into public.parametro (clave, valor, descripcion) values
  ('boleta_dependencia', 'DG Cementerios', 'Dependencia con la que se emite la boleta única'),
  ('boleta_dias_vencimiento', '30', 'Días desde la emisión hasta el vencimiento de la boleta')
on conflict (clave) do nothing;

-- 4. Domicilio en partes, como lo pide el formulario (dirección, piso, departamento, localidad, CP).
-- El padrón lo trae así: «URUGUAY 1255 P10 DA, CP 1016, CAPITAL FEDERAL»
create or replace function public.partes_domicilio(d text) returns jsonb
language plpgsql immutable as $$
declare s text[]; calle text; cp text; loc text; m text[]; i int;
begin
  if coalesce(trim(d), '') = '' then return '{}'::jsonb; end if;
  s := string_to_array(d, ', ');
  calle := trim(s[1]);
  for i in 2 .. coalesce(array_length(s, 1), 1) loop
    if s[i] ~* '^CP\s' then cp := nullif(nullif(trim(substr(s[i], 4)), ''), '0000');
    else loc := trim(s[i]); end if;
  end loop;
  m := regexp_match(calle, '^(.*?)\s+(?:P|piso\s+)(\d{1,3}|PB)(?:\s+(?:D|dto\s+)\s?(\S{1,5}))?$', 'i');
  return jsonb_build_object(
    'direccion', left(coalesce(trim(m[1]), calle), 100),
    'piso', left(nullif(case when m[2] ~* '^PB$' then 'PB' else m[2] end, ''), 20),
    'departamento', left(nullif(m[3], ''), 5),
    'localidad', left(loc, 40),
    'codigo_postal', left(cp, 8));
end $$;

-- 5. Número SICBA (Trámite Emisor) del nicho: el último que se conoce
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
create or replace trigger boleta_sicba after insert or update of sicba on public.boleta for each row execute function public.tg_boleta_sicba();
revoke execute on function public.tg_boleta_sicba() from public, anon, authenticated;

-- 6. Envíos de boleta: lo que se mandó y lo que contestó el sistema
alter table public.envio add column if not exists payload jsonb, add column if not exists respuesta jsonb,
  add column if not exists http_status int, add column if not exists intentos int not null default 0;
create index if not exists envio_pend_boleta_idx on public.envio (lote, id) where tipo = 'boleta' and estado = 'Pendiente';

-- 7. El formulario de la boleta de cada envío pendiente de un lote (de a p_max)
create or replace function public.boletas_a_enviar(p_lote uuid, p_max int default 20)
returns table (envio_id bigint, payload jsonb)
language sql stable set search_path = public as $$
  with par as (
    select (select valor from public.parametro where clave = 'boleta_dependencia') as dependencia,
           coalesce((select nullif(valor, '')::int from public.parametro where clave = 'boleta_dias_vencimiento'), 30) as dias,
           public.valor_ut() as valor_ut
  ), x as (
    select e.id as envio_id, u.id_externo, u.fila, u.numero, u.nro_sicba, c.nombre as cementerio,
           regexp_replace(coalesce(u.sector, u.galeria_seccion, ''), '^G(?=\d)', '') as galeria,
           t.nombre, t.apellido, t.dni, t.tipo_doc, t.email, t.domicilio, coalesce(t.jubilado, false) as jubilado,
           greatest(1, case when u.situacion_calc in ('Deudor', 'Para desafectar') then u.periodos_cobrables_calc else 1 end) as cantidad,
           cb.codigo, cb.descripcion, public.redondeo_art85(cb.ut * par.valor_ut) as valor, par.dependencia, par.dias
    from public.envio e
    join public.ubicacion u on u.id = e.ubicacion_id
    join public.cementerio c on c.id = u.cementerio_id
    left join public.titular t on t.id = u.titular_id
    left join public.tarifa_ley tl on tl.id = public.tarifa_ley_nicho(c.nombre, u.fila_num)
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
        jsonb_build_object('nombre', 'Tipo', 'valor', 'ATAUD'),
        jsonb_build_object('nombre', 'Nicho', 'valor', x.numero))))),
    'faltan', to_jsonb(array_remove(array[
      case when x.nro_sicba is null then 'Trámite emisor (número SICBA)' end,
      case when x.codigo is null then 'Código del concepto' end,
      case when x.dni is null then 'Documento' end], null)))
  from x
$$;

-- 8. Registra lo que contestó el sistema. p_resultados: [{envio_id, ok, simulado, http_status, respuesta, error, bui, sicba, numero, monto, vencimiento, payload}]
-- Si devolvió la boleta, queda cargada como pendiente de pago y el caso marcado «Boleta emitida».
create or replace function public.registrar_envio_boleta(p_resultados jsonb)
returns jsonb language plpgsql set search_path = public as $$
declare r jsonb; v_env record; n_ok int := 0; n_err int := 0; n_sim int := 0; v_bui text; v_cant int; v_total numeric; v_venc date;
begin
  perform set_config('crm.reinicio', 'on', true);
  for r in select * from jsonb_array_elements(p_resultados) loop
    select e.*, u.titular_id into v_env from public.envio e join public.ubicacion u on u.id = e.ubicacion_id
    where e.id = (r->>'envio_id')::bigint and e.tipo = 'boleta';
    continue when v_env.id is null;
    v_cant := coalesce((r->'payload'->'conceptos'->0->>'cantidad')::int, 1);
    v_total := coalesce(nullif(r->>'monto', '')::numeric, (r->'payload'->'conceptos'->0->>'total')::numeric, v_env.monto, 0);
    v_venc := coalesce(nullif(r->>'vencimiento', '')::date, (r->'payload'->'boleta'->>'fecha_vencimiento')::date);
    update public.envio set
      -- En modo prueba no se manda nada: queda «Anulado» con el motivo, y el formulario armado en «payload»
      estado = case when coalesce((r->>'simulado')::boolean, false) then 'Anulado' when (r->>'ok')::boolean then 'Enviado' else 'Error' end,
      payload = coalesce(r->'payload', payload), respuesta = r->'respuesta', http_status = (r->>'http_status')::int,
      error = case when coalesce((r->>'simulado')::boolean, false) then 'Modo prueba: no se envió (falta configurar la dirección del sistema de boletas)'
                   else nullif(r->>'error', '') end,
      intentos = intentos + 1, monto = v_total,
      enviado_at = case when (r->>'ok')::boolean then now() else enviado_at end,
      bui = coalesce(nullif(r->>'bui', ''), bui)
    where id = v_env.id;
    if (r->>'ok')::boolean and not coalesce((r->>'simulado')::boolean, false) then
      update public.caso set ult_boleta_envio = now() where ubicacion_id = v_env.ubicacion_id;
    end if;
    if coalesce((r->>'simulado')::boolean, false) then n_sim := n_sim + 1;
    elsif (r->>'ok')::boolean then
      n_ok := n_ok + 1;
      v_bui := nullif(r->>'bui', '');
      if v_bui is not null or nullif(r->>'numero', '') is not null then
        insert into public.boleta (ubicacion_id, numero_externo, bui, sicba, monto, periodos, fecha_emision, vencimiento, estado, origen)
        values (v_env.ubicacion_id, coalesce(nullif(r->>'numero', ''), v_bui), v_bui,
                coalesce(nullif(r->>'sicba', ''), r->'payload'->'entidad'->>'tramite_emisor'),
                v_total, v_cant, current_date, v_venc, 'Pendiente', 'ws');
      end if;
      update public.caso set boleta_emitida = true, boleta_fecha = coalesce(boleta_fecha, current_date), quiere_pagar = true
      where ubicacion_id = v_env.ubicacion_id and not boleta_emitida;
      insert into public.evento (ubicacion_id, titular_id, tipo, detalle)
      values (v_env.ubicacion_id, v_env.titular_id, 'boleta_ws', jsonb_build_object('bui', v_bui, 'numero', r->>'numero', 'cantidad', v_cant, 'total', v_total));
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

-- 9. «Enviar boleta» no queda «Sin destino» (la genera el otro sistema) y no se repite si ya hay una esperando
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
