'use server';
import { revalidatePath } from 'next/cache';
import { supabaseServer } from '@/lib/supabase/server';

type Estado = { error?: string; ok?: string } | null;
const num = (v: FormDataEntryValue | null) => Number(String(v ?? '').trim().replace(/\./g, '').replace(',', '.'));

export async function crearUT(_: Estado, form: FormData): Promise<Estado> {
  const sb = await supabaseServer();
  const trimestre = String(form.get('trimestre') ?? '').trim();
  const desde = String(form.get('desde') ?? '');
  const hasta = String(form.get('hasta') ?? '');
  const valor = num(form.get('valor'));
  const norma = String(form.get('norma') ?? '').trim() || null;
  if (!trimestre || !desde || !hasta || !(valor > 0)) return { error: 'Completá trimestre, fechas y valor.' };
  if (hasta < desde) return { error: 'La fecha «hasta» no puede ser anterior a «desde».' };
  const { error } = await sb.from('unidad_tarifaria').insert({ trimestre, desde, hasta, valor, norma });
  if (error) return { error: error.code === '23505' ? 'Ya hay una UT cargada para ese trimestre o esa fecha de inicio.' : error.message };
  revalidatePath('/', 'layout');
  return { ok: `UT ${trimestre} cargada. Desde el ${desde.split('-').reverse().join('/')} todas las tarifas y la deuda se calculan con $ ${valor.toLocaleString('es-AR')}.` };
}

export async function guardarDesafectar(_: Estado, form: FormData): Promise<Estado> {
  const sb = await supabaseServer();
  const raw = String(form.get('anios') ?? '').trim();
  const anios = raw === '' ? null : Number(raw);
  if (anios !== null && (!Number.isInteger(anios) || anios < 1 || anios > 50)) return { error: 'Poné un número entero de años (1 a 50), o dejalo vacío para no aplicarlo.' };
  const { error } = await sb.from('parametro').update({ valor: anios === null ? null : String(anios), updated_at: new Date().toISOString() }).eq('clave', 'anios_desafectar');
  if (error) return { error: error.message };
  revalidatePath('/', 'layout');
  return { ok: anios === null ? 'Sin límite: ningún nicho pasa a «Para desafectar».' : `Listo: los nichos con más de ${anios} años sin pagar pasan a «Para desafectar».` };
}

export async function guardarCobrables(_: Estado, form: FormData): Promise<Estado> {
  const sb = await supabaseServer();
  const anios = Number(String(form.get('anios') ?? '').trim());
  if (!Number.isInteger(anios) || anios < 1 || anios > 50) return { error: 'Poné un número entero de años (1 a 50).' };
  const { error } = await sb.from('parametro').update({ valor: String(anios), updated_at: new Date().toISOString() }).eq('clave', 'anios_cobrables');
  if (error) return { error: error.message };
  revalidatePath('/', 'layout');
  return { ok: `Listo: se cobran los últimos ${anios} años de cada nicho. La deuda ya está recalculada.` };
}

export async function crearTarifa(_: Estado, form: FormData): Promise<Estado> {
  const sb = await supabaseServer();
  const tramite = Number(form.get('tramite'));
  const monto = num(form.get('monto'));
  const desde = String(form.get('desde') ?? '');
  const resolucion = String(form.get('resolucion') ?? '').trim() || null;
  if (!tramite || !desde || !(monto >= 0)) return { error: 'Completá trámite, monto y fecha.' };
  const { error } = await sb.from('tarifa').insert({ tramite_tipo_id: tramite, monto, vigente_desde: desde, resolucion });
  if (error) return { error: error.code === '23505' ? 'Ya hay una tarifa para ese trámite con esa fecha.' : error.message };
  revalidatePath('/', 'layout');
  return { ok: 'Tarifa cargada.' };
}

export async function crearTramite(_: Estado, form: FormData): Promise<Estado> {
  const sb = await supabaseServer();
  const nombre = String(form.get('nombre') ?? '').trim();
  const meses = Number(form.get('meses') ?? 12);
  if (!nombre) return { error: 'Poné un nombre.' };
  const { error } = await sb.from('tramite_tipo').insert({ nombre, duracion_meses: meses || 12 });
  if (error) return { error: error.code === '23505' ? 'Ese trámite ya existe.' : error.message };
  revalidatePath('/tarifas');
  return { ok: 'Trámite creado.' };
}
