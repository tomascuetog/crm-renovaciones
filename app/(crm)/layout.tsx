import Link from 'next/link';
import { redirect } from 'next/navigation';
import Nav from '@/components/Nav';
import { supabaseServer } from '@/lib/supabase/server';

export default async function CrmLayout({ children }: { children: React.ReactNode }) {
  const sb = await supabaseServer();
  const { data } = await sb.auth.getClaims();
  const user = data?.claims?.sub ? { email: (data.claims.email as string | undefined) ?? '' } : null;
  if (!user) redirect('/login');
  // En paralelo: permiso y última importación
  const [{ data: permitido }, { data: ultima }] = await Promise.all([
    sb.rpc('es_permitido'),
    sb.from('importacion').select('created_at').order('created_at', { ascending: false }).limit(1).maybeSingle(),
  ]);

  return (
    <div className="wrap">
      <header className="top">
        <div>
          <div className="kick">Buenos Aires Ciudad · Cementerios · Gestión de renovaciones</div>
          <h1>CRM Renovaciones</h1>
        </div>
        <div className="live">
          <span><span className="dot" aria-hidden="true" />Última importación <b>{ultima ? new Date(ultima.created_at).toLocaleString('es-AR', { dateStyle: 'short', timeStyle: 'short' }) : 'ninguna'}</b></span>
          <Link className="btn" href="/importar">Importar export</Link>
          <span>{user.email}</span>
          <form action="/auth/salir" method="post"><button className="btn ghost" type="submit">Salir</button></form>
        </div>
      </header>
      {permitido ? (<><Nav />{children}</>) : (
        <div className="alert crit" role="alert">Tu usuario ({user.email}) no está en la lista de usuarios permitidos. Pedile a quien administra el CRM que te agregue.</div>
      )}
    </div>
  );
}
