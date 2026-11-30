'use client';
import { useMemo, useState } from 'react';
import { supabaseBrowser } from '@/lib/supabase/client';
import { CANALES, hoyISO } from '@/lib/format';

/** Formulario para registrar un contacto (canal, fecha y comentario). */
export function FormContacto({ ubicacionId, onGuardado, onCancelar, autoFocus }: {
  ubicacionId: string; onGuardado: () => void; onCancelar?: () => void; autoFocus?: boolean;
}) {
  const sb = useMemo(() => supabaseBrowser(), []);
  const [canal, setCanal] = useState<string>('Teléfono');
  const [fecha, setFecha] = useState(hoyISO());
  const [comentario, setComentario] = useState('');
  const [error, setError] = useState('');
  const [guardando, setGuardando] = useState(false);

  async function guardar(e: React.FormEvent) {
    e.preventDefault();
    if (!fecha) { setError('Poné la fecha del contacto.'); return; }
    setGuardando(true); setError('');
    const { error } = await sb.from('contacto').insert({ ubicacion_id: ubicacionId, canal, fecha, comentario: comentario.trim() || null });
    setGuardando(false);
    if (error) { setError('No se guardó: ' + error.message); return; }
    setComentario(''); setFecha(hoyISO()); setCanal('Teléfono');
    onGuardado();
  }

  return (
    <form onSubmit={guardar} style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
      <div style={{ display: 'grid', gridTemplateColumns: 'minmax(0,1fr) minmax(0,1fr)', gap: 8 }}>
        <label className="fld">Canal
          <select value={canal} onChange={(e) => setCanal(e.target.value)} autoFocus={autoFocus}>
            {CANALES.map((c) => <option key={c}>{c}</option>)}
          </select>
        </label>
        <label className="fld">Fecha<input type="date" required value={fecha} max={hoyISO()} onChange={(e) => setFecha(e.target.value)} /></label>
      </div>
      <label className="fld">Comentario
        <textarea rows={3} value={comentario} placeholder="Qué se habló, si atendió, cuándo volver a llamar…" onChange={(e) => setComentario(e.target.value)} />
      </label>
      {error && <div className="alert crit" role="alert">{error}</div>}
      <div style={{ display: 'flex', gap: 8, justifyContent: 'flex-end' }}>
        {onCancelar && <button type="button" className="btn ghost" onClick={onCancelar}>Cancelar</button>}
        <button type="submit" className="btn primary" disabled={guardando} style={{ cursor: guardando ? 'progress' : 'pointer' }}>{guardando ? 'Guardando…' : 'Guardar contacto'}</button>
      </div>
    </form>
  );
}

/** Ventana chica para registrar un contacto desde la tabla. */
export default function NuevoContacto({ ubicacionId, titulo, onGuardado, onClose }: {
  ubicacionId: string; titulo: string; onGuardado: () => void; onClose: () => void;
}) {
  return (
    <div className="overlay" onKeyDown={(e) => { if (e.key === 'Escape') onClose(); }}>
      <div className="dlg chico" role="dialog" aria-modal="true" aria-labelledby="ncTitulo">
        <div className="dh">
          <div><div className="kick">Registrar contacto</div><h2 id="ncTitulo" style={{ fontSize: 20 }}>{titulo}</h2></div>
          <button type="button" className="btn ghost" aria-label="Cerrar" onClick={onClose} style={{ width: 38, fontSize: 18 }}>×</button>
        </div>
        <div className="db">
          <FormContacto ubicacionId={ubicacionId} autoFocus onCancelar={onClose} onGuardado={() => { onGuardado(); onClose(); }} />
        </div>
      </div>
    </div>
  );
}
