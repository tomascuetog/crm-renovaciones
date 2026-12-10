'use client';
import Link from 'next/link';
import { useState } from 'react';
import { useRouter } from 'next/navigation';
import { supabaseBrowser } from '@/lib/supabase/client';
import { aMail } from '@/lib/usuario';

export default function Registro() {
  const router = useRouter();
  const [email, setEmail] = useState('');
  const [clave, setClave] = useState('');
  const [clave2, setClave2] = useState('');
  const [error, setError] = useState('');
  const [aviso, setAviso] = useState('');
  const [cargando, setCargando] = useState(false);

  async function crear(e: React.FormEvent) {
    e.preventDefault();
    setError(''); setAviso('');
    if (clave.length < 8) { setError('La contraseña tiene que tener al menos 8 caracteres.'); return; }
    if (clave !== clave2) { setError('Las contraseñas no coinciden.'); return; }
    setCargando(true);
    const sb = supabaseBrowser();
    const { data, error } = await sb.auth.signUp({
      email: aMail(email),
      password: clave,
      options: { emailRedirectTo: `${window.location.origin}/login` },
    });
    if (error) {
      const m = error.message.toLowerCase();
      if (m.includes('already') || m.includes('registered')) setError('Ese mail ya tiene una cuenta. Entrá con tu contraseña.');
      else if (m.includes('database error') || m.includes('no_habilitado')) setError('Ese mail no está habilitado para usar el CRM. Pedile a quien lo administra que te agregue.');
      else if (m.includes('password')) setError('La contraseña no cumple los requisitos: usá al menos 8 caracteres.');
      else setError('No se pudo crear la cuenta: ' + error.message);
      setCargando(false);
      return;
    }
    // Supabase devuelve un usuario sin identidades cuando el mail ya existía
    if (data.user && data.user.identities && data.user.identities.length === 0) {
      setError('Ese usuario ya tiene una cuenta. Entrá con tu contraseña.');
      setCargando(false);
      return;
    }
    if (data.session) { router.replace('/'); router.refresh(); return; }
    setAviso('Cuenta creada. Revisá tu mail para confirmarla y después entrá con tu contraseña.');
    setCargando(false);
  }

  return (
    <div className="wrap">
      <div className="login">
        <div className="kick">Buenos Aires Ciudad · Cementerios</div>
        <h1>Crear mi cuenta</h1>
        <p className="muted" style={{ marginTop: 8 }}>Solo para mails habilitados por quien administra el CRM. Elegí tu propia contraseña: nadie más la conoce.</p>
        <form onSubmit={crear}>
          <label className="fld">Mail institucional o usuario asignado<input type="text" autoComplete="username" autoCapitalize="none" spellCheck={false} required value={email} onChange={(e) => setEmail(e.target.value)} /></label>
          <label className="fld">Contraseña (mínimo 8 caracteres)<input type="password" autoComplete="new-password" required minLength={8} value={clave} onChange={(e) => setClave(e.target.value)} /></label>
          <label className="fld">Repetir contraseña<input type="password" autoComplete="new-password" required minLength={8} value={clave2} onChange={(e) => setClave2(e.target.value)} /></label>
          {error && <div className="alert crit" role="alert">{error}</div>}
          {aviso && <div className="alert ok" role="status">{aviso}</div>}
          <button className="btn primary" type="submit" disabled={cargando}>{cargando ? 'Creando…' : 'Crear cuenta'}</button>
          <Link href="/login" className="muted" style={{ textAlign: 'center' }}>Ya tengo cuenta: entrar</Link>
        </form>
      </div>
    </div>
  );
}
