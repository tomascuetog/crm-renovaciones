import { NextResponse } from 'next/server';
import { supabaseServer } from '@/lib/supabase/server';

// Manda al sistema que genera boletas los nichos de un lote de «Enviar boleta».
// Por cada nicho arma el formulario de la Boleta Única: entidad (dependencia y trámite emisor = número SICBA),
// vencimiento, contribuyente y el concepto (código, cantidad, valor) con sus detalles (fila, cementerio, galería, tipo, nicho).
// Se llama de a tandas (hasta 20 nichos) y devuelve cuántos quedan, para que la pantalla vaya mostrando el avance.
//
// Configuración (variables de entorno en Vercel):
//   BOLETAS_API_URL    dirección a la que se hace el POST. Si no está, el envío se simula y queda registrado.
//   BOLETAS_API_TOKEN  opcional: se manda como «Authorization: Bearer …».
//   BOLETAS_API_HEADER opcional: nombre de un encabezado alternativo para el token (ej. «x-api-key»).
export const dynamic = 'force-dynamic';
export const maxDuration = 60;

const TANDA = 20;
const EN_PARALELO = 5;
const ESPERA_MS = 15000;

type Resultado = {
  envio_id: number; ok: boolean; simulado?: boolean; http_status?: number | null; respuesta?: unknown;
  error?: string | null; bui?: string | null; sicba?: string | null; numero?: string | null; monto?: number | null;
  vencimiento?: string | null; payload: Record<string, unknown>;
};

// Busca en la respuesta los datos de la boleta, acepte el sistema los nombres que acepte
function extraer(r: unknown, ...claves: string[]): string | null {
  if (!r || typeof r !== 'object') return null;
  const o = r as Record<string, unknown>;
  for (const c of claves) {
    const v = o[c] ?? o[c.toUpperCase()];
    if (v != null && v !== '') return String(v);
  }
  for (const anidado of ['boleta', 'data', 'resultado']) if (o[anidado] && typeof o[anidado] === 'object') {
    const v = extraer(o[anidado], ...claves); if (v) return v;
  }
  return null;
}

async function enviarUno(envio_id: number, formulario: Record<string, unknown>): Promise<Resultado> {
  const { faltan, ...payload } = formulario as Record<string, unknown> & { faltan?: string[] };
  // Sin trámite emisor (SICBA), código de concepto o documento la boleta no se puede emitir: no se manda
  if (faltan && faltan.length) return { envio_id, ok: false, http_status: null, payload, error: 'Faltan datos: ' + faltan.join(', ') };
  const url = process.env.BOLETAS_API_URL;
  if (!url) return { envio_id, ok: false, simulado: true, payload, respuesta: { modo: 'simulación', motivo: 'Falta configurar BOLETAS_API_URL' } };
  const headers: Record<string, string> = { 'content-type': 'application/json', accept: 'application/json' };
  const token = process.env.BOLETAS_API_TOKEN;
  if (token) {
    const h = process.env.BOLETAS_API_HEADER;
    if (h) headers[h] = token; else headers.authorization = `Bearer ${token}`;
  }
  try {
    const r = await fetch(url, { method: 'POST', headers, body: JSON.stringify(payload), signal: AbortSignal.timeout(ESPERA_MS), cache: 'no-store' });
    const texto = await r.text();
    let cuerpo: unknown = texto;
    try { cuerpo = JSON.parse(texto); } catch { /* respuesta no JSON: se guarda como texto */ }
    if (!r.ok) return { envio_id, ok: false, http_status: r.status, respuesta: cuerpo, error: `El sistema de boletas respondió ${r.status}`, payload };
    const monto = extraer(cuerpo, 'monto', 'importe', 'total');
    return {
      envio_id, ok: true, http_status: r.status, respuesta: cuerpo, payload,
      bui: extraer(cuerpo, 'bui', 'nro_bui', 'numero_bui'),
      numero: extraer(cuerpo, 'numero', 'nro_boleta', 'numero_boleta', 'boleta_id', 'id'),
      sicba: extraer(cuerpo, 'numero_sicba', 'sicba', 'nro_sicba'),
      vencimiento: extraer(cuerpo, 'vencimiento', 'fecha_vencimiento'),
      monto: monto != null && !isNaN(Number(monto)) ? Number(monto) : null,
    };
  } catch (e) {
    const err = e as Error;
    return { envio_id, ok: false, http_status: null, error: err.name === 'TimeoutError' ? 'El sistema de boletas no respondió a tiempo' : 'No se pudo conectar: ' + err.message, payload };
  }
}

export async function POST(req: Request) {
  const sb = await supabaseServer();
  const { data: permitido } = await sb.rpc('es_permitido');
  if (!permitido) return NextResponse.json({ error: 'Sin acceso.' }, { status: 403 });

  const { lote } = (await req.json().catch(() => ({}))) as { lote?: string };
  if (!lote || !/^[0-9a-f-]{36}$/i.test(lote)) return NextResponse.json({ error: 'Falta el lote.' }, { status: 400 });

  const { data: tanda, error } = await sb.rpc('boletas_a_enviar', { p_lote: lote, p_max: TANDA });
  if (error) return NextResponse.json({ error: error.message }, { status: 500 });
  const items = (tanda ?? []) as { envio_id: number; payload: Record<string, unknown> }[];
  if (items.length === 0) return NextResponse.json({ procesados: 0, ok: 0, errores: 0, simulados: 0, quedan: false, simulacion: !process.env.BOLETAS_API_URL });

  const resultados: Resultado[] = [];
  for (let i = 0; i < items.length; i += EN_PARALELO) {
    resultados.push(...(await Promise.all(items.slice(i, i + EN_PARALELO).map((x) => enviarUno(x.envio_id, x.payload)))));
  }
  const { data: reg, error: e2 } = await sb.rpc('registrar_envio_boleta', { p_resultados: resultados });
  if (e2) return NextResponse.json({ error: e2.message }, { status: 500 });
  const r = reg as { ok: number; errores: number; simulados: number };
  return NextResponse.json({
    procesados: items.length, ...r, quedan: items.length === TANDA, simulacion: !process.env.BOLETAS_API_URL,
    ultimo_error: resultados.find((x) => !x.ok && !x.simulado)?.error ?? null,
  });
}
