'use client';
import { useActionState } from 'react';
import { crearTarifa, crearTramite } from './acciones';

export default function Formularios({ tramites }: { tramites: { id: number; nombre: string }[] }) {
  const [t, accionT, pendT] = useActionState(crearTarifa, null);
  const [r, accionR, pendR] = useActionState(crearTramite, null);
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: 16 }}>
      <form action={accionT} className="panel acc" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
        <h3>Nueva tarifa</h3>
        <label className="fld">Trámite<select name="tramite" required>{tramites.map((x) => <option key={x.id} value={x.id}>{x.nombre}</option>)}</select></label>
        <label className="fld">Monto por período ($)<input name="monto" inputMode="decimal" required placeholder="93200" /></label>
        <label className="fld">Vigente desde<input name="desde" type="date" required /></label>
        <label className="fld">Resolución / norma<input name="resolucion" placeholder="Opcional" /></label>
        {t?.error && <div className="alert crit">{t.error}</div>}
        {t?.ok && <div className="alert ok">{t.ok}</div>}
        <button className="btn primary" disabled={pendT}>Guardar tarifa</button>
      </form>
      <form action={accionR} className="panel" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
        <h3>Nuevo trámite</h3>
        <label className="fld">Nombre<input name="nombre" required placeholder="Renovación nicho" /></label>
        <label className="fld">Duración del período (meses)<input name="meses" type="number" min={1} defaultValue={12} /></label>
        {r?.error && <div className="alert crit">{r.error}</div>}
        {r?.ok && <div className="alert ok">{r.ok}</div>}
        <button className="btn" disabled={pendR}>Crear trámite</button>
      </form>
    </div>
  );
}
