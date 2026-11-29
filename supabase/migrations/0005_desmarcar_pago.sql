-- Al desmarcar «Pagado», el estado vuelve a «En gestión» (o «Pendiente»).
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
  elsif old.pagado and not new.pagado and new.estado_final = 'Pagado' then
    new.estado_final := case when new.contactado or new.quiere_pagar or new.boleta_emitida then 'En gestión' else 'Pendiente' end;
  elsif new.estado_final = 'Pendiente' and (new.contactado or new.quiere_pagar or new.boleta_emitida) then
    new.estado_final := 'En gestión';
  end if;
  return new;
end $$;
