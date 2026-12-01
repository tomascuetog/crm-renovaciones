import { NextResponse } from 'next/server';
import { supabaseServer } from '@/lib/supabase/server';

// Trae la planilla «Llamados a deudores» directo de Google Sheets (export en Excel), para importarla
// sin descargarla a mano. Funciona si la planilla se puede ver con el link; si no, se sube el archivo.
export const dynamic = 'force-dynamic';
export const maxDuration = 30;

export async function GET() {
  const sb = await supabaseServer();
  const { data: permitido } = await sb.rpc('es_permitido');
  if (!permitido) return NextResponse.json({ error: 'Sin acceso.' }, { status: 403 });

  const { data: par } = await sb.from('parametro').select('valor').eq('clave', 'planilla_llamados_id').maybeSingle();
  const id = (par?.valor ?? '').trim();
  if (!/^[\w-]{20,}$/.test(id)) return NextResponse.json({ error: 'No está configurado el ID de la planilla.' }, { status: 400 });

  let r: Response;
  try {
    r = await fetch(`https://docs.google.com/spreadsheets/d/${id}/export?format=xlsx`, { redirect: 'follow', cache: 'no-store' });
  } catch (e) {
    return NextResponse.json({ error: 'No se pudo conectar con Google: ' + (e as Error).message }, { status: 502 });
  }
  const tipo = r.headers.get('content-type') ?? '';
  if (!r.ok || !tipo.includes('spreadsheetml')) {
    return NextResponse.json({
      error: 'Google no entregó la planilla: no se puede ver solo con el link. Pedile a quien la administra que la comparta como «Cualquier persona con el vínculo · Lector», o descargala en Excel y subila acá.',
    }, { status: 409 });
  }
  const buf = await r.arrayBuffer();
  return new NextResponse(buf, {
    headers: {
      'content-type': tipo,
      'content-disposition': 'attachment; filename="Llamados a deudores.xlsx"',
      'cache-control': 'no-store',
    },
  });
}
