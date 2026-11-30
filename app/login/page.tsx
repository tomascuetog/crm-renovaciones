'use client';
import Link from 'next/link';
import { useState } from 'react';
import { useRouter } from 'next/navigation';
import { supabaseBrowser } from '@/lib/supabase/client';

export default function Login() {
  const router = useRouter();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState('');
  const [cargando, setCargando] = useState(false);

  async function entrar(e: React.FormEvent) {
    e.preventDefault();
    setCargando(true); setError('');
    const sb = supabaseBrowser();
    const { error } = await sb.auth.signInWithPassword({ email: email.trim().toLowerCase(), password });
    if (error) { setError('Mail o contraseña incorrectos.'); setCargando(false); return; }
    const { data: ok } = await sb.rpc('es_permitido');
    if (!ok) { await sb.auth.signOut(); setError('Este usuario no tiene acceso al CRM. Pedí que te agreguen a la lista de usuarios permitidos.'); setCargando(false); return; }
    router.replace('/'); router.refresh();
  }

  return (
    <div className="wrap">
      <div className="login">
        <div className="kick">Buenos Aires Ciudad · Cementerios</div>
        <h1>CRM Renovaciones</h1>
        <form onSubmit={entrar}>
          <label className="fld">Mail<input type="email" autoComplete="username" required value={email} onChange={(e) => setEmail(e.target.value)} /></label>
          <label className="fld">Contraseña<input type="password" autoComplete="current-password" required value={password} onChange={(e) => setPassword(e.target.value)} /></label>
          {error && <div className="alert crit" role="alert">{error}</div>}
          <button className="btn primary" type="submit" disabled={cargando}>{cargando ? 'Entrando…' : 'Entrar'}</button>
          <Link href="/registro" className="muted" style={{ textAlign: 'center' }}>Primera vez: crear mi cuenta</Link>
        </form>
      </div>
    </div>
  );
}
