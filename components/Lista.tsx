'use client';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { supabaseBrowser } from '@/lib/supabase/client';
import { BOLETA_AVISO, BOLETA_HABILITADA, ESTADOS, colorEstado, fmtFecha, fmtNum, fmtPesos, hoyISO } from '@/lib/format';
import type { CasoCampos, Fila, TitularCampos } from '@/lib/types';
import Ficha from './Ficha';
import NuevoContacto from './NuevoContacto';

const POR_PAGINA = 10;
type Modo = 'deudores' | 'venc';

function CeldaTexto({ valor, etiqueta, tipo, onGuardar }: { valor: string | null; etiqueta: string; tipo: string; onGuardar: (v: string) => void }) {
  const [v, setV] = useState(valor ?? '');
  useEffect(() => setV(valor ?? ''), [valor]);
  return (
    <input className="ed" type={tipo} aria-label={etiqueta} placeholder={etiqueta} value={v}
      onChange={(e) => setV(e.target.value)}
      onBlur={() => { if (v.trim() !== (valor ?? '')) onGuardar(v.trim()); }}
      onKeyDown={(e) => { if (e.key === 'Enter') (e.target as HTMLInputElement).blur(); }} />
  );
}

export default function Lista({ modo }: { modo: Modo }) {
  const sb = useMemo(() => supabaseBrowser(), []);
  const [filas, setFilas] = useState<Fila[]>([]);
  const [total, setTotal] = useState(0);
  const [pagina, setPagina] = useState(0);
  const [q, setQ] = useState('');
  const [qDeb, setQDeb] = useState('');
  const [estado, setEstado] = useState('Todos');
  const [rango, setRango] = useState(90);
  const [cargando, setCargando] = useState(true);
  const [abierta, setAbierta] = useState<Fila | null>(null);
  const [contactoDe, setContactoDe] = useState<Fila | null>(null);
  const [toast, setToast] = useState<{ t: string; err?: boolean } | null>(null);
  const tRef = useRef<ReturnType<typeof setTimeout>>(undefined);

  const avisar = useCallback((t: string, err = false) => {
    setToast({ t, err });
    clearTimeout(tRef.current);
    tRef.current = setTimeout(() => setToast(null), 3000);
  }, []);

  useEffect(() => { const h = setTimeout(() => { setQDeb(q.trim()); setPagina(0); }, 300); return () => clearTimeout(h); }, [q]);

  const cargar = useCallback(async () => {
    setCargando(true);
    let query = sb.from('v_ubicacion').select('*', { count: 'exact' });
    if (modo === 'deudores') query = query.in('situacion', ['Deudor', 'Para desafectar']).order('deuda', { ascending: false });
    else query = query.gte('dias', 0).lte('dias', rango).order('dias', { ascending: true });
    if (estado !== 'Todos') query = query.eq('estado_final', estado);
    if (qDeb) {
      const s = qDeb.replace(/[%,()]/g, ' ');
      query = query.or(`apellido.ilike.%${s}%,nombre.ilike.%${s}%,dni.ilike.%${s.replace(/\D/g, '') || s}%,id_externo.ilike.%${s}%`);
    }
    const { data, count, error } = await query.order('id_externo').range(pagina * POR_PAGINA, pagina * POR_PAGINA + POR_PAGINA - 1);
    if (error) avisar('No se pudo cargar el listado: ' + error.message, true);
    setFilas((data as Fila[]) ?? []);
    setTotal(count ?? 0);
    setCargando(false);
  }, [sb, modo, rango, estado, qDeb, pagina, avisar]);

  useEffect(() => { cargar(); }, [cargar]);

  const refrescarFila = useCallback(async (id: string) => {
    const { data } = await sb.from('v_ubicacion').select('*').eq('id', id).single();
    if (!data) return;
    const f = data as Fila;
    setFilas((xs) => xs.map((x) => (x.id === id ? f : x)));
    setAbierta((a) => (a && a.id === id ? f : a));
  }, [sb]);

  const guardarCaso = useCallback(async (f: Fila, campos: CasoCampos) => {
    const hoy = hoyISO();
    const local: Partial<Fila> = { ...campos };
    if (campos.contactado === true) { local.contacto_fecha = f.contacto_fecha ?? hoy; local.contacto_canal = f.contacto_canal ?? 'Teléfono'; }
    if (campos.boleta_emitida === true) local.boleta_fecha = f.boleta_fecha ?? hoy;
    if (campos.pagado === true) { local.pago_fecha = f.pago_fecha ?? hoy; local.estado_final = 'Pagado'; }
    const upd = (x: Fila) => (x.id === f.id ? { ...x, ...local } : x);
    setFilas((xs) => xs.map(upd));
    setAbierta((a) => (a ? upd(a) : a));
    const { error } = await sb.from('caso').update(campos).eq('ubicacion_id', f.id);
    if (error) { avisar('No se guardó: ' + error.message, true); }
    await refrescarFila(f.id);
  }, [sb, avisar, refrescarFila]);

  const guardarTitular = useCallback(async (f: Fila, campos: TitularCampos) => {
    if (!f.titular_id) return;
    const upd = (x: Fila) => (x.titular_id === f.titular_id ? { ...x, ...campos } : x);
    setFilas((xs) => xs.map(upd));
    setAbierta((a) => (a ? upd(a) : a));
    const { error } = await sb.from('titular').update(campos).eq('id', f.titular_id);
    if (error) { avisar('No se guardó: ' + error.message, true); await refrescarFila(f.id); }
    else avisar('Datos de contacto guardados');
  }, [sb, avisar, refrescarFila]);

  const generarBoleta = useCallback(async (f: Fila) => {
    if (f.boleta_emitida && !f.pagado) { avisar('Ya tiene una boleta emitida pendiente de pago'); return; }
    const monto = modo === 'venc' || f.periodos === 0 ? f.tarifa : f.deuda;
    await guardarCaso(f, { quiere_pagar: true, boleta_emitida: true });
    avisar(`Boleta generada para ${f.apellido ?? ''}${f.nombre ? ', ' + f.nombre : ''} · ${fmtPesos(monto)}`);
  }, [modo, guardarCaso, avisar]);

  const abrirFila = (e: React.MouseEvent, f: Fila) => {
    if ((e.target as HTMLElement).closest('input,select,button,textarea,a,label')) return;
    setAbierta(f);
  };

  const paginas = Math.max(1, Math.ceil(total / POR_PAGINA));
  const esVenc = modo === 'venc';

  return (
    <>
      <div className="filters">
        <label className="f" htmlFor="q">Buscar</label>
        <input id="q" className="inp" type="search" value={q} onChange={(e) => setQ(e.target.value)} placeholder="Nombre, DNI o ID de ubicación" style={{ width: 250 }} />
        <label className="f">Estado final
          <select value={estado} onChange={(e) => { setEstado(e.target.value); setPagina(0); }}>
            <option>Todos</option>{ESTADOS.map((s) => <option key={s}>{s}</option>)}
          </select>
        </label>
        {esVenc && (
          <div className="seg" role="group" aria-label="Vencen en">
            {[30, 60, 90].map((d) => <button key={d} type="button" aria-pressed={rango === d} onClick={() => { setRango(d); setPagina(0); }}>{d} días</button>)}
          </div>
        )}
        <span className="muted push">Clic en la fila para ver la ficha · los cambios se guardan solos</span>
      </div>

      <table className="lista" style={{ marginTop: 6 }}>
        <colgroup>
          <col style={{ width: '14%' }} /><col style={{ width: '14%' }} /><col style={{ width: '9%' }} /><col style={{ width: '13%' }} />
          <col style={{ width: '14%' }} /><col style={{ width: '5%' }} /><col style={{ width: '10%' }} /><col style={{ width: '10%' }} /><col style={{ width: '11%' }} />
        </colgroup>
        <thead>
          <tr>
            <th>Titular</th><th>Ubicación</th><th className="r">{esVenc ? 'A facturar' : 'Deuda'}</th><th>Teléfono · mail</th>
            <th>Contactos<small>último · comentario</small></th><th className="c">Quiere pagar</th>
            <th>Boleta emitida<small>fecha</small></th><th>Pagado<small>fecha de pago</small></th><th>Estado final</th>
          </tr>
        </thead>
        <tbody>
          {filas.map((f) => {
            const [bg, fg] = colorEstado[f.estado_final] ?? colorEstado['Pendiente'];
            const monto = esVenc ? f.tarifa : f.deuda;
            const sub = esVenc
              ? `Vence ${fmtFecha(f.vencimiento)} · en ${f.dias} d`
              : `${f.periodos} ${f.periodos === 1 ? 'año' : 'años'}${(f.periodos_total ?? 0) > f.periodos ? ` (atraso ${f.periodos_total})` : ''} · ${f.tipo}`;
            return (
              <tr key={f.id} onClick={(e) => abrirFila(e, f)}>
                <td>
                  <button type="button" className="nm" onClick={() => setAbierta(f)}>{f.apellido}{f.nombre ? ', ' + f.nombre : ''}</button>
                  <span className="sub2">DNI {f.dni ? fmtNum(Number(f.dni)) : '—'}</span>
                </td>
                <td>
                  <span className="code">{f.id_externo}</span>
                  <span className="sub2">{f.cementerio} · {f.galeria_seccion}{f.fila ? ' · Fila ' + f.fila : ''}</span>
                </td>
                <td className="r"><b>{fmtPesos(monto)}</b><span className="sub2" style={{ color: esVenc && (f.dias ?? 99) <= 30 ? 'var(--crit)' : undefined }}>{sub}</span></td>
                <td>
                  <CeldaTexto valor={f.telefono} etiqueta="Teléfono" tipo="text" onGuardar={(v) => guardarTitular(f, { telefono: v || null })} />
                  <CeldaTexto valor={f.email} etiqueta="Mail" tipo="email" onGuardar={(v) => guardarTitular(f, { email: v || null })} />
                </td>
                <td>
                  <div className="stage">
                    {f.contactos_n > 0 ? (
                      <span className="ultc" title={f.ultimo_comentario ?? undefined}>
                        <b>{f.contacto_canal}</b> · {fmtFecha(f.contacto_fecha)}{f.contactos_n > 1 && <span className="muted"> · {f.contactos_n} contactos</span>}
                        {f.ultimo_comentario && <span className="cm">{f.ultimo_comentario}</span>}
                      </span>
                    ) : <span className="nd">Sin contacto</span>}
                    <button type="button" className="btn add" onClick={() => setContactoDe(f)}>+ Contacto</button>
                  </div>
                </td>
                <td className="c"><input type="checkbox" aria-label="Quiere pagar" checked={f.quiere_pagar} onChange={() => guardarCaso(f, { quiere_pagar: !f.quiere_pagar })} /></td>
                <td>
                  <div className="stage">
                    <div className="top"><input type="checkbox" aria-label="Boleta emitida" checked={f.boleta_emitida} onChange={() => guardarCaso(f, { boleta_emitida: !f.boleta_emitida })} />{!f.boleta_emitida && <span className="nd">—</span>}</div>
                    {f.boleta_emitida && <input className="mini" type="date" aria-label="Fecha de emisión" value={f.boleta_fecha ?? ''} onChange={(e) => e.target.value && guardarCaso(f, { boleta_fecha: e.target.value })} />}
                  </div>
                </td>
                <td>
                  <div className="stage">
                    <div className="top"><input type="checkbox" aria-label="Pagado" checked={f.pagado} onChange={() => guardarCaso(f, { pagado: !f.pagado })} />{!f.pagado && <span className="nd">—</span>}</div>
                    {f.pagado && <input className="mini" type="date" aria-label="Fecha de pago" value={f.pago_fecha ?? ''} onChange={(e) => e.target.value && guardarCaso(f, { pago_fecha: e.target.value })} />}
                  </div>
                </td>
                <td>
                  <div className="stage">
                    <select className="estado" aria-label="Estado final" value={f.estado_final} style={{ background: bg, color: fg }} onChange={(e) => guardarCaso(f, { estado_final: e.target.value })}>
                      {ESTADOS.map((s) => <option key={s}>{s}</option>)}
                    </select>
                    <button type="button" className="btn primary sm" disabled={!BOLETA_HABILITADA} title={BOLETA_HABILITADA ? undefined : BOLETA_AVISO} onClick={() => generarBoleta(f)}>Generar boleta</button>
                  </div>
                </td>
              </tr>
            );
          })}
        </tbody>
      </table>
      {!cargando && filas.length === 0 && <div className="empty">{esVenc ? `No hay vencimientos en los próximos ${rango} días con este filtro.` : 'No hay deudores con este filtro.'}</div>}

      <div className="pager">
        <span>{cargando ? 'Cargando…' : `${fmtNum(total)} ${esVenc ? `vencen en ${rango} días` : 'ubicaciones adeudadas'} · página ${pagina + 1} de ${paginas}`}</span>
        <div>
          <button type="button" className="btn ghost" disabled={pagina === 0} onClick={() => setPagina((p) => p - 1)}>‹ Anterior</button>
          <button type="button" className="btn" disabled={pagina + 1 >= paginas} onClick={() => setPagina((p) => p + 1)}>Siguiente ›</button>
        </div>
      </div>

      {abierta && (
        <Ficha fila={abierta} esVenc={esVenc} onClose={() => setAbierta(null)}
          guardarCaso={guardarCaso} guardarTitular={guardarTitular} generarBoleta={generarBoleta} avisar={avisar} refrescar={refrescarFila} />
      )}
      {contactoDe && (
        <NuevoContacto ubicacionId={contactoDe.id} titulo={`${contactoDe.apellido ?? ''}${contactoDe.nombre ? ', ' + contactoDe.nombre : ''}`}
          onClose={() => setContactoDe(null)}
          onGuardado={async () => { await refrescarFila(contactoDe.id); avisar('Contacto registrado'); }} />
      )}
      {toast && <div className={'toast' + (toast.err ? ' err' : '')} role="status">{toast.t}</div>}
    </>
  );
}
