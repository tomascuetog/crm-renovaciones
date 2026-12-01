'use client';
import { useActionState } from 'react';
import { crearTarifa, crearTramite, crearUT, guardarCobrables, guardarDesafectar } from './acciones';

function Msg({ s }: { s: { error?: string; ok?: string } | null }) {
  if (!s) return null;
  return s.error ? <div className="alert crit" role="alert">{s.error}</div> : <div className="alert ok" role="status">{s.ok}</div>;
}

export function FormUT({ sugerido }: { sugerido: { trimestre: string; desde: string; hasta: string } }) {
  const [s, accion, pend] = useActionState(crearUT, null);
  return (
    <form action={accion} className="panel acc" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
      <h3>Cargar UT de un trimestre</h3>
      <p className="muted" style={{ margin: 0 }}>Se publica por resolución de la SSHA cada trimestre. Al empezar el trimestre, el CRM recalcula todas las tarifas y la deuda.</p>
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(2, minmax(0,1fr))', gap: 10 }}>
        <label className="fld">Trimestre<input name="trimestre" required defaultValue={sugerido.trimestre} /></label>
        <label className="fld">Valor UT ($)<input name="valor" inputMode="decimal" required placeholder="1.050,00" /></label>
        <label className="fld">Desde<input name="desde" type="date" required defaultValue={sugerido.desde} /></label>
        <label className="fld">Hasta<input name="hasta" type="date" required defaultValue={sugerido.hasta} /></label>
      </div>
      <label className="fld">Norma<input name="norma" placeholder="Res. …/SSHA/27" /></label>
      <Msg s={s} />
      <button className="btn primary" disabled={pend}>Guardar UT</button>
    </form>
  );
}

export function FormDesafectar({ valor }: { valor: string | null }) {
  const [s, accion, pend] = useActionState(guardarDesafectar, null);
  return (
    <form action={accion} className="panel" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
      <h3>Nichos para desafectar</h3>
      <p className="muted" style={{ margin: 0 }}>Con más años sin pagar que este número, el nicho pasa a «Para desafectar»: sigue en el padrón, pero se muestra aparte de la deuda cobrable. Vacío = no se aplica.</p>
      <label className="fld">Años sin pagar<input name="anios" type="number" min={1} max={50} defaultValue={valor ?? ''} placeholder="Sin definir" /></label>
      <Msg s={s} />
      <button className="btn" disabled={pend}>Guardar</button>
    </form>
  );
}

export function FormCobrables({ valor }: { valor: string | null }) {
  const [s, accion, pend] = useActionState(guardarCobrables, null);
  return (
    <form action={accion} className="panel" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
      <h3>Años que se cobran</h3>
      <p className="muted" style={{ margin: 0 }}>La deuda se cobra hasta esta cantidad de años hacia atrás. Los períodos más viejos no suman a la deuda, pero el atraso real se sigue viendo.</p>
      <label className="fld">Años hacia atrás<input name="anios" type="number" min={1} max={50} required defaultValue={valor ?? '5'} /></label>
      <Msg s={s} />
      <button className="btn" disabled={pend}>{pend ? 'Recalculando…' : 'Guardar'}</button>
    </form>
  );
}

export function FormTramite({ tramites }: { tramites: { id: number; nombre: string }[] }) {
  const [t, accionT, pendT] = useActionState(crearTarifa, null);
  const [r, accionR, pendR] = useActionState(crearTramite, null);
  return (
    <div style={{ display: 'grid', gridTemplateColumns: 'repeat(2, minmax(0,1fr))', gap: 16, marginTop: 10 }}>
      <form action={accionT} className="panel" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
        <h3>Nueva tarifa fija por trámite</h3>
        <label className="fld">Trámite<select name="tramite" required>{tramites.map((x) => <option key={x.id} value={x.id}>{x.nombre}</option>)}</select></label>
        <label className="fld">Monto por período ($)<input name="monto" inputMode="decimal" required /></label>
        <label className="fld">Vigente desde<input name="desde" type="date" required /></label>
        <label className="fld">Resolución<input name="resolucion" /></label>
        <Msg s={t} />
        <button className="btn" disabled={pendT}>Guardar tarifa</button>
      </form>
      <form action={accionR} className="panel" style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
        <h3>Nuevo trámite</h3>
        <label className="fld">Nombre<input name="nombre" required /></label>
        <label className="fld">Duración del período (meses)<input name="meses" type="number" min={1} defaultValue={12} /></label>
        <Msg s={r} />
        <button className="btn" disabled={pendR}>Crear trámite</button>
      </form>
    </div>
  );
}
