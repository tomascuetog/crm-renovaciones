-- Las funciones de trigger no deben poder llamarse por la API.
alter function public.redondeo_art85(numeric) set search_path = public;
revoke execute on function public.tg_validar_registro() from authenticated, anon, public;
revoke execute on function public.tg_marcar_registro() from authenticated, anon, public;
revoke execute on function public.tg_ubicacion_tarifa() from authenticated, anon, public;
revoke execute on function public.tg_recalcular_tarifas() from authenticated, anon, public;
revoke execute on function public.tg_contacto_medio() from authenticated, anon, public;
