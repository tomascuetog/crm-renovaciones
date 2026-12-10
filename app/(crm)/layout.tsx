import Link from 'next/link';
import { redirect } from 'next/navigation';
import Nav from '@/components/Nav';
import { supabaseServer } from '@/lib/supabase/server';
import { mostrarUsuario } from '@/lib/usuario';

export default async function CrmLayout({ children }: { children: React.ReactNode }) {
  const sb = await supabaseServer();
  const { data } = await sb.auth.getClaims();
  const user = data?.claims?.sub ? { email: (data.claims.email as string | undefined) ?? '' } : null;
  if (!user) redirect('/login');
  // En paralelo: permiso y última importación
  const [{ data: permitido }, { data: ultima }, { data: acceso }] = await Promise.all([
    sb.rpc('es_permitido'),
    sb.from('importacion').select('created_at').order('created_at', { ascending: false }).limit(1).maybeSingle(),
    sb.rpc('mi_acceso'),
  ]);
  const a = (acceso ?? {}) as { solo_lectura?: boolean; vence?: string | null };
  const soloLectura = !!a.solo_lectura;

  return (
    <div className={'wrap' + (soloLectura ? ' solo-lectura' : '')}>
      {soloLectura && (
        <div className="banda-lectura" role="status">
          Acceso de <b>solo lectura</b>: podés ver todo, pero no modificar datos, importar ni enviar boletas o recordatorios.
          {a.vence ? <> Vence el {new Date(a.vence).toLocaleDateString('es-AR', { day: '2-digit', month: '2-digit', year: 'numeric', timeZone: 'America/Argentina/Buenos_Aires' })}.</> : null}
        </div>
      )}
      <header className="top">
        <div>
          <div className="kick">Buenos Aires Ciudad · Cementerios · Gestión de renovaciones</div>
          <h1>CRM Renovaciones</h1>
        </div>
        <div className="live">
          <span><span className="dot" aria-hidden="true" />Última importación <b>{ultima ? new Date(ultima.created_at).toLocaleString('es-AR', { dateStyle: 'short', timeStyle: 'short' }) : 'ninguna'}</b></span>
          {!soloLectura && <Link className="btn" href="/importar">Importar export</Link>}
          <span>{mostrarUsuario(user.email)}</span>
          <form action="/auth/salir" method="post"><button className="btn ghost" type="submit">Salir</button></form>
        </div>
      </header>
      {permitido ? (<><Nav />{children}</>) : (
        <div className="alert crit" role="alert">Tu usuario ({user.email}) no está en la lista de usuarios permitidos. Pedile a quien administra el CRM que te agregue.</div>
      )}
    </div>
  );
}
