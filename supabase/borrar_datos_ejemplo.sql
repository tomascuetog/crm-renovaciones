-- Borra los datos de ejemplo (ubicaciones con ID que empieza con D-) antes de importar los reales.
-- Ejecutar en Supabase › SQL Editor.
begin;
delete from public.evento where ubicacion_id in (select id from public.ubicacion where id_externo like 'D-%');
delete from public.ubicacion where id_externo like 'D-%';      -- borra en cascada casos y boletas
delete from public.titular t where email like '%@ejemplo.com' and not exists (select 1 from public.ubicacion u where u.titular_id = t.id);
delete from public.evento where tipo = 'tarifa' and detalle->>'resolucion' like 'Res. ejemplo%';
delete from public.tarifa where resolucion like 'Res. ejemplo%';
commit;
