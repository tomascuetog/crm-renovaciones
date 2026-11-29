'use server';
import { revalidatePath } from 'next/cache';
import { supabaseServer } from '@/lib/supabase/server';

export async function crearTarifa(_: { error?: string; ok?: string } | null, form: FormData) {
  const sb = await supabaseServer();
  const tramite = Number(form.get('tramite'));
  const monto = Number(String(form.get('monto') ?? '').replace(/\./g, '').replace(',', '.'));
  const desde = String(form.get('desde') ?? '');
  const resolucion = String(form.get('resolucion') ?? '').trim() || null;
  if (!tramite || !desde || !(monto >= 0)) return { error: 'Completá trámite, monto y fecha.' };
  const { error } = await sb.from('tarifa').insert({ tramite_tipo_id: tramite, monto, vigente_desde: desde, resolucion });
  if (error) return { error: error.code === '23505' ? 'Ya hay una tarifa para ese trámite con esa fecha.' : error.message };
  revalidatePath('/', 'layout');
  return { ok: 'Tarifa cargada. La deuda se recalcula sola desde la fecha de vigencia.' };
}

export async function crearTramite(_: { error?: string; ok?: string } | null, form: FormData) {
  const sb = await supabaseServer();
  const nombre = String(form.get('nombre') ?? '').trim();
  const meses = Number(form.get('meses') ?? 12);
  if (!nombre) return { error: 'Poné un nombre.' };
  const { error } = await sb.from('tramite_tipo').insert({ nombre, duracion_meses: meses || 12 });
  if (error) return { error: error.code === '23505' ? 'Ese trámite ya existe.' : error.message };
  revalidatePath('/tarifas');
  return { ok: 'Trámite creado.' };
}
