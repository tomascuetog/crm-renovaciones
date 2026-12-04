'use client';
import { useEffect, useMemo, useRef, useState } from 'react';
import { supabaseBrowser } from '@/lib/supabase/client';
import { ESTADOS, colorEstado, fmtFecha, fmtNum, fmtPesos, sumarAnios } from '@/lib/format';
import type { CasoCampos, Contacto, Fila, TitularCampos } from '@/lib/types';
import { FormContacto } from './NuevoContacto';

type Evento = { id: number; tipo: string; detalle: Record<string, unknown>; usuario_email: string | null; created_at: string };
type Boleta = { id: string; numero_externo: string | null; monto: number; periodos: number; fecha_emision: string; fecha_pago: string | null; estado: string };

const COLOR_SIT: Record<string, React.CSSProperties> = {
  'Deudor': { background: 'var(--crit-soft)', color: 'var(--crit)' },
  'Para desafectar': { background: 'var(--track)', color: 'var(--ink2)' },
  'Al día · pago a imputar': { background: 'var(--ok-soft)', color: 'var(--ok)' },
  'Renovó': { background: 'var(--ok-soft)', color: 'var(--ok)' },
  'Por vencer': { background: 'var(--warn-soft)', color: 'var(--warn)' },
  'Sin padrón': { background: 'var(--track)', color: 'var(--ink2)' },
};
const COLOR_EV: Record<string, string> = { contacto: 'var(--accent)', contacto_editado: 'var(--accent)', contacto_borrado: 'var(--faint)', caso: 'var(--s2)', datos: 'var(--faint)', alta: 'var(--teal)', llamados: 'var(--accent)', boleta_ws: 'var(--ok)', vigente: 'var(--ok)', tarifa: 'var(--ocre)' };

function describir(ev: Evento): string {
  const d = ev.detalle ?? {};
  if (ev.tipo === 'contacto') return `Contacto por ${d.canal} el ${fmtFecha(d.fecha as string)}` + (d.comentario ? `: «${d.comentario}»` : '');
  if (ev.tipo === 'contacto_editado') return `Contacto editado (${d.canal}, ${fmtFecha(d.fecha as string)})` + (d.comentario ? `: «${d.comentario}»` : '');
  if (ev.tipo === 'contacto_borrado') return `Se borró el contacto por ${d.canal} del ${fmtFecha(d.fecha as string)}`;
  if (ev.tipo === 'alta') return 'Alta desde importación' + (d.archivo ? ` (${d.archivo})` : '') + (d.situacion ? ` · ${d.situacion}` : '');
  if (ev.tipo === 'boleta_ws') return 'Boleta generada en el sistema de boletas' + (d.bui ? ` · BUI ${d.bui}` : d.numero ? ` · N.º ${d.numero}` : '') + (d.cantidad ? ` · ${d.cantidad} período${Number(d.cantidad) > 1 ? 's' : ''}` : '');
  if (ev.tipo === 'llamados') {
    const p: string[] = [];
    if (d.fecha) p.push(`Llamado del ${fmtFecha(d.fecha as string)}` + (d.resultado ? ` · ${d.resultado}` : '') + (d.comentario ? `: «${d.comentario}»` : ''));
    if (d.boletas) p.push(`${d.boletas} boleta${Number(d.boletas) > 1 ? 's' : ''} BUI/SICBA${d.pagada ? ' (pagada según el padrón)' : ''}`);
    return 'Desde la planilla de llamados · ' + (p.join(' · ') || 'datos de contacto');
  }
  if (ev.tipo === 'vigente') return `Pasó a vigente en el export · vence ${fmtFecha(d.vencimiento as string)}` + (d.con_boleta_crm ? ' · pagó con boleta del CRM' : ' · pagó por otro canal');
  if (ev.tipo === 'datos') {
    const campos = Object.keys(d).map((k) => ({ telefono: 'teléfono', email: 'mail', domicilio: 'domicilio' }[k] ?? k));
    return 'Datos de contacto actualizados: ' + campos.join(', ');
  }
  if (ev.tipo === 'caso') {
    const p: string[] = [];
    if ('contactado' in d) p.push(d.contactado ? `Contactado${d.contacto_canal ? ' por ' + d.contacto_canal : ''}` : 'Se desmarcó «Contactado»');
    else if ('contacto_canal' in d && d.contacto_canal) p.push('Canal de contacto: ' + d.contacto_canal);
    if ('contacto_fecha' in d && d.contacto_fecha && !('contactado' in d)) p.push('Fecha de contacto: ' + fmtFecha(d.contacto_fecha as string));
    if ('quiere_pagar' in d) p.push(d.quiere_pagar ? 'Quiere pagar' : 'Se desmarcó «Quiere pagar»');
    if ('boleta_emitida' in d) p.push(d.boleta_emitida ? 'Boleta emitida · ' + fmtPesos(d.monto as number) : 'Boleta anulada');
    else if ('boleta_fecha' in d && d.boleta_fecha) p.push('Fecha de boleta: ' + fmtFecha(d.boleta_fecha as string));
    if ('pagado' in d) p.push(d.pagado ? 'Pago registrado' + (d.pago_fecha ? ' el ' + fmtFecha(d.pago_fecha as string) : '') : 'Se desmarcó el pago');
    else if ('pago_fecha' in d && d.pago_fecha) p.push('Fecha de pago: ' + fmtFecha(d.pago_fecha as string));
    if ('estado_final' in d) p.push('Estado final: ' + d.estado_final);
    if ('nota' in d && d.nota) p.push('Nota: ' + d.nota);
    return p.join(' · ') || 'Caso actualizado';
  }
  return ev.tipo;
}

function Texto({ etiqueta, valor, tipo = 'text', onGuardar }: { etiqueta: string; valor: string | null; tipo?: string; onGuardar: (v: string) => void }) {
  const [v, setV] = useState(valor ?? '');
  useEffect(() => setV(valor ?? ''), [valor]);
  return (
    <label className="fld">{etiqueta}
      <input type={tipo} value={v} onChange={(e) => setV(e.target.value)} onBlur={() => { if (v.trim() !== (valor ?? '')) onGuardar(v.trim()); }} />
    </label>
  );
}

export default function Ficha({ fila: f, esVenc, onClose, guardarCaso, guardarTitular, acciones, avisar, refrescar }: {
  fila: Fila; esVenc: boolean; onClose: () => void;
  guardarCaso: (f: Fila, c: CasoCampos) => Promise<void>;
  guardarTitular: (f: Fila, c: TitularCampos) => Promise<void>;
  acciones: { etiqueta: string; hacer: () => void }[];
  avisar: (t: string, err?: boolean) => void;
  refrescar: (id: string) => Promise<void>;
}) {
  const sb = useMemo(() => supabaseBrowser(), []);
  const [eventos, setEventos] = useState<Evento[]>([]);
  const [boletas, setBoletas] = useState<Boleta[]>([]);
  const [contactos, setContactos] = useState<Contacto[]>([]);
  const [agregando, setAgregando] = useState(false);
  const [borrando, setBorrando] = useState<number | null>(null);
  const [nota, setNota] = useState(f.nota ?? '');
  const cerrarRef = useRef<HTMLButtonElement>(null);

  useEffect(() => { cerrarRef.current?.focus(); }, []);
  useEffect(() => {
    const k = (e: KeyboardEvent) => { if (e.key === 'Escape') onClose(); };
    window.addEventListener('keydown', k);
    return () => window.removeEventListener('keydown', k);
  }, [onClose]);
  useEffect(() => setNota(f.nota ?? ''), [f.nota]);

  // Se recarga el historial cada vez que cambia algo del caso o del titular
  const firma = JSON.stringify([f.contactado, f.contacto_canal, f.contacto_fecha, f.quiere_pagar, f.boleta_emitida, f.boleta_fecha, f.pagado, f.pago_fecha, f.estado_final, f.nota, f.telefono, f.email, f.domicilio, f.contactos_n]);
  useEffect(() => {
    let vivo = true;
    (async () => {
      const filtro = f.titular_id ? `ubicacion_id.eq.${f.id},and(titular_id.eq.${f.titular_id},ubicacion_id.is.null)` : `ubicacion_id.eq.${f.id}`;
      const [ev, bo, co] = await Promise.all([
        sb.from('evento').select('id,tipo,detalle,usuario_email,created_at').or(filtro).order('created_at', { ascending: false }).limit(50),
        sb.from('boleta').select('id,numero_externo,monto,periodos,fecha_emision,fecha_pago,estado').eq('ubicacion_id', f.id).order('created_at', { ascending: false }),
        sb.from('contacto').select('*').eq('ubicacion_id', f.id).order('fecha', { ascending: false }).order('id', { ascending: false }),
      ]);
      if (!vivo) return;
      setEventos((ev.data as Evento[]) ?? []);
      setBoletas((bo.data as Boleta[]) ?? []);
      setContactos((co.data as Contacto[]) ?? []);
    })();
    return () => { vivo = false; };
  }, [sb, f.id, f.titular_id, firma]);

  async function borrarContacto(c: Contacto) {
    const { error } = await sb.from('contacto').delete().eq('id', c.id);
    setBorrando(null);
    if (error) { avisar('No se pudo borrar: ' + error.message, true); return; }
    avisar('Contacto borrado');
    await refrescar(f.id);
  }

  async function guardarNumero(b: Boleta, numero: string) {
    const { error } = await sb.from('boleta').update({ numero_externo: numero || null }).eq('id', b.id);
    if (error) avisar('No se guardó el número: ' + error.message, true);
    else { setBoletas((xs) => xs.map((x) => (x.id === b.id ? { ...x, numero_externo: numero || null } : x))); avisar('Número de boleta guardado'); }
  }

  const [bg, fg] = colorEstado[f.estado_final] ?? colorEstado['Pendiente'];
  const monto = esVenc || f.periodos === 0 ? f.tarifa : f.deuda;
  const noCobrables = Math.max((f.periodos_total ?? f.periodos) - f.periodos, 0);
  const periodos = f.vencimiento
    ? (f.periodos > 0
      ? Array.from({ length: f.periodos }, (_, i) => ({ desde: sumarAnios(f.vencimiento!, noCobrables + i), hasta: sumarAnios(f.vencimiento!, noCobrables + i + 1), estado: 'Adeudado' }))
      : [{ desde: f.vencimiento, hasta: sumarAnios(f.vencimiento, 1), estado: 'A facturar' }])
    : [];

  return (
    <div className="overlay">
      <div className="dlg" role="dialog" aria-modal="true" aria-labelledby="fichaTitulo">
        <div className="dh">
          <div>
            <div className="kick">Ficha del titular · DNI {f.dni ? fmtNum(Number(f.dni)) : '—'}</div>
            <h2 id="fichaTitulo">{f.apellido}{f.nombre ? ', ' + f.nombre : ''}</h2>
          </div>
          <div style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
            {acciones.map((a, i) => <button key={a.etiqueta} type="button" className={'btn' + (i === 0 ? ' primary' : '')} onClick={a.hacer}>{a.etiqueta}{i === 0 ? ` · ${fmtPesos(monto)}` : ''}</button>)}
            <span className="muted" style={{ fontSize: 12.5 }}>
              {!esVenc && <>Boleta enviada: <b>{f.ult_boleta_envio ? fmtFecha(f.ult_boleta_envio.slice(0, 10)) : 'nunca'}</b> · </>}
              Último recordatorio: <b>{f.ult_recordatorio ? fmtFecha(f.ult_recordatorio.slice(0, 10)) : 'nunca'}</b>
            </span>
            <button type="button" ref={cerrarRef} className="btn ghost" aria-label="Cerrar" onClick={onClose} style={{ width: 38, fontSize: 18 }}>×</button>
          </div>
        </div>
        <div className="db">
          <div className="kpis">
            <div className="kpi lead"><div className="k">{esVenc || f.periodos === 0 ? 'A facturar' : 'Deuda'}</div><div className="v" style={{ fontSize: 34 }}>{fmtPesos(monto)}</div>
              <div className="s">{f.periodos > 0 ? `${f.periodos} ${f.periodos === 1 ? 'período' : 'períodos'} × ${fmtPesos(f.tarifa)}` : 'Próximo período'}</div></div>
            <div className="kpi"><div className="k">Estado final</div><div style={{ marginTop: 8 }}><span className="pill" style={{ background: bg, color: fg }}>{f.estado_final}</span></div></div>
            <div className="kpi"><div className="k">Vencimiento</div><div className="v warn" style={{ fontSize: 22 }}>{fmtFecha(f.vencimiento)}</div>
              <div className="s">{f.dias == null ? '' : f.dias >= 0 ? `Faltan ${f.dias} días` : `Vencido hace ${-f.dias} días`}</div></div>
            <div className="kpi"><div className="k">Situación</div>
              <div style={{ marginTop: 8 }}><span className="pill" style={COLOR_SIT[f.situacion ?? ''] ?? { background: 'var(--track)', color: 'var(--ink2)' }}>{f.situacion ?? '—'}</span></div>
              <div className="s">{f.origen === 'dgceme' ? 'Padrón DGCEME' : f.origen === 'sin_padron' ? 'Sin padrón DGCEME' : 'Cargado en el CRM'}{f.renovo_en ? ` · renovó el ${fmtFecha(f.renovo_en)}` : ''}</div></div>
          </div>

          <div className="grid2" style={{ gridTemplateColumns: 'minmax(0,7fr) minmax(0,5fr)', marginTop: 20 }}>
            <div style={{ display: 'flex', flexDirection: 'column', gap: 22, minWidth: 0 }}>
              <section className="sec" style={{ marginTop: 0 }}>
                <h2><span className="n">01</span>Ubicación y períodos</h2>
                <p style={{ fontSize: 13.5, margin: '10px 0 0' }}><span className="code">{f.id_externo}</span> <b style={{ marginLeft: 6 }}>{f.tipo} · {f.cementerio} · {f.galeria_seccion}{f.fila ? ' · Fila ' + f.fila : ''}{f.numero ? ' · N.º ' + f.numero : ''}</b></p>
                <table style={{ marginTop: 8 }}>
                  <thead><tr><th>Período</th><th>Vigencia</th><th>Situación</th><th className="r">Tarifa vigente</th></tr></thead>
                  <tbody>
                    {periodos.map((p, i) => (
                      <tr key={i}><td>{p.desde.slice(0, 4)}</td><td>{fmtFecha(p.desde)} – {fmtFecha(p.hasta)}</td><td>{p.estado}</td><td className="r"><b>{fmtPesos(f.tarifa)}</b></td></tr>
                    ))}
                  </tbody>
                </table>
                {noCobrables > 0 && <p style={{ marginTop: 6, fontSize: 13 }}>Vencido desde el {fmtFecha(f.vencimiento)}: {noCobrables} {noCobrables === 1 ? 'período anterior no se cobra' : 'períodos anteriores no se cobran'} (más de {f.periodos} años).</p>}
                <p className="muted" style={{ marginTop: 6 }}>Sin intereses: cada período se cobra a la tarifa vigente{f.ut_anual ? ` (${Number(f.ut_anual).toLocaleString('es-AR')} UT por año, ${f.tramite.toLowerCase()} fila ${f.fila})` : ''}.</p>
                <dl style={{ display: 'grid', gridTemplateColumns: '170px minmax(0,1fr)', gap: '4px 10px', fontSize: 13.5, margin: '10px 0 0' }}>
                  {f.fallecidos && <><dt className="muted">Fallecido{(f.cant_fallecidos ?? 1) > 1 ? 's' : ''}</dt><dd style={{ margin: 0 }}>{f.fallecidos}</dd></>}
                  {f.ultimo_pago_fecha && <><dt className="muted">Último pago (registro)</dt><dd style={{ margin: 0 }}>{fmtFecha(f.ultimo_pago_fecha)}{f.ultimo_pago_importe ? ` · ${fmtPesos(f.ultimo_pago_importe)} nominales` : ''}</dd></>}
                  {f.pago_a_imputar && <><dt className="muted">Atención</dt><dd style={{ margin: 0, color: 'var(--ok)' }}>Pagó después del vencimiento: el registro todavía no actualizó la fecha. No se gestiona como deuda.</dd></>}
                  {f.tipo_doc && <><dt className="muted">Documento</dt><dd style={{ margin: 0 }}>{f.tipo_doc} {f.dni ?? ''}{f.estado_dni ? ` · ${f.estado_dni}` : ''}</dd></>}
                </dl>
              </section>

              <section className="sec" style={{ marginTop: 0 }}>
                <h2><span className="n">02</span>Boletas</h2>
                {boletas.length === 0 ? <p className="muted">Todavía no hay boletas.</p> : (
                  <table style={{ marginTop: 8 }}>
                    <thead><tr><th>N.º en sistema de boletas</th><th>Emitida</th><th className="r">Monto</th><th>Estado</th><th>Pagada</th></tr></thead>
                    <tbody>
                      {boletas.map((b) => (
                        <tr key={b.id}>
                          <td><input className="ed" style={{ border: '1px solid var(--line)' }} defaultValue={b.numero_externo ?? ''} placeholder="Cargar N.º" aria-label="Número de boleta"
                            onBlur={(e) => { if (e.target.value.trim() !== (b.numero_externo ?? '')) guardarNumero(b, e.target.value.trim()); }} /></td>
                          <td>{fmtFecha(b.fecha_emision)}</td><td className="r">{fmtPesos(b.monto)}</td>
                          <td><span className="pill" style={b.estado === 'Pagada' ? { background: 'var(--ok-soft)', color: 'var(--ok)' } : b.estado === 'Anulada' ? { background: 'var(--track)', color: 'var(--faint)' } : { background: 'var(--warn-soft)', color: 'var(--warn)' }}>{b.estado}</span></td>
                          <td>{fmtFecha(b.fecha_pago)}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                )}
              </section>

              <section className="sec" style={{ marginTop: 0 }}>
                <h2><span className="n">03</span>Historial</h2>
                {eventos.length === 0 ? <p className="muted">Sin movimientos registrados.</p> : (
                  <ol className="timeline">
                    {eventos.map((ev) => (
                      <li key={ev.id} style={{ ['--c' as string]: COLOR_EV[ev.tipo] ?? 'var(--teal)' }}>
                        <div className="f1">{new Date(ev.created_at).toLocaleString('es-AR', { dateStyle: 'short', timeStyle: 'short' })} · {ev.usuario_email ?? 'Sistema'}</div>
                        <div className="f2">{describir(ev)}</div>
                      </li>
                    ))}
                  </ol>
                )}
              </section>
            </div>

            <aside style={{ display: 'flex', flexDirection: 'column', gap: 16, minWidth: 0 }}>
              <section className="panel">
                <h3>Datos de contacto</h3>
                <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                  <Texto etiqueta="Teléfono" tipo="tel" valor={f.telefono} onGuardar={(v) => guardarTitular(f, { telefono: v || null })} />
                  <Texto etiqueta="Mail" tipo="email" valor={f.email} onGuardar={(v) => guardarTitular(f, { email: v || null })} />
                  <Texto etiqueta="Domicilio" valor={f.domicilio} onGuardar={(v) => guardarTitular(f, { domicilio: v || null })} />
                  <div style={{ display: 'flex', gap: 12, fontSize: 13 }}>
                    {f.telefono && <a href={`tel:${f.telefono.replace(/\s/g, '')}`}>Llamar</a>}
                    {f.telefono && <a href={`https://wa.me/549${f.telefono.replace(/\D/g, '')}`} target="_blank" rel="noreferrer">WhatsApp</a>}
                    {f.email && <a href={`mailto:${f.email}`}>Enviar mail</a>}
                  </div>
                </div>
              </section>

              <section className="panel acc">
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'baseline', marginBottom: 10 }}>
                  <h3 style={{ margin: 0 }}>Contactos {contactos.length > 0 && <span className="muted">({contactos.length})</span>}</h3>
                  {!agregando && <button type="button" className="btn add" onClick={() => setAgregando(true)}>+ Registrar contacto</button>}
                </div>
                {agregando && (
                  <div style={{ marginBottom: 12, paddingBottom: 12, borderBottom: '1px solid var(--line)' }}>
                    <FormContacto ubicacionId={f.id} autoFocus onCancelar={() => setAgregando(false)}
                      onGuardado={async () => { setAgregando(false); avisar('Contacto registrado'); await refrescar(f.id); }} />
                  </div>
                )}
                {contactos.length === 0 ? <p className="muted" style={{ margin: 0 }}>Todavía no hay contactos.</p> : (
                  <ul className="clist">
                    {contactos.map((c) => (
                      <li key={c.id}>
                        <div className="ch">
                          <span><b>{c.canal}</b> · {fmtFecha(c.fecha)}{c.resultado && <> · <span className="pill" style={{ background: 'var(--track)', color: 'var(--ink2)', fontSize: 11.5, padding: '1px 8px' }}>{c.resultado}</span></>}{c.medio_valor && <span className="muted"> · {c.medio_valor}</span>}</span>
                          {borrando === c.id
                            ? <span className="cq">¿Borrar? <button type="button" className="linkbtn crit" onClick={() => borrarContacto(c)}>Sí</button> · <button type="button" className="linkbtn" onClick={() => setBorrando(null)}>No</button></span>
                            : <button type="button" className="linkbtn" aria-label={`Borrar contacto del ${fmtFecha(c.fecha)}`} onClick={() => setBorrando(c.id)}>Borrar</button>}
                        </div>
                        {c.comentario && <div className="ct">{c.comentario}</div>}
                        <div className="cq">{c.usuario_email ?? 'Importado'}</div>
                      </li>
                    ))}
                  </ul>
                )}
              </section>

              <section className="panel acc">
                <h3>Gestión</h3>
                <div className="gest">
                  <label className="ck" style={{ gridColumn: '1 / -1' }}><input type="checkbox" checked={f.quiere_pagar} onChange={() => guardarCaso(f, { quiere_pagar: !f.quiere_pagar })} />Quiere pagar</label>
                  <label className="ck"><input type="checkbox" checked={f.boleta_emitida} onChange={() => guardarCaso(f, { boleta_emitida: !f.boleta_emitida })} />Boleta emitida</label>
                  <span className="muted">Fecha de emisión</span>
                  <input type="date" aria-label="Fecha de emisión" disabled={!f.boleta_emitida} value={f.boleta_fecha ?? ''} onChange={(e) => e.target.value && guardarCaso(f, { boleta_fecha: e.target.value })} />
                  <label className="ck"><input type="checkbox" checked={f.pagado} onChange={() => guardarCaso(f, { pagado: !f.pagado })} />Pagado</label>
                  <span className="muted">Fecha de pago</span>
                  <input type="date" aria-label="Fecha de pago" disabled={!f.pagado} value={f.pago_fecha ?? ''} onChange={(e) => e.target.value && guardarCaso(f, { pago_fecha: e.target.value })} />
                </div>
                <label className="fld" style={{ marginTop: 12 }}>Estado final
                  <select value={f.estado_final} onChange={(e) => guardarCaso(f, { estado_final: e.target.value })}>
                    {ESTADOS.map((s) => <option key={s}>{s}</option>)}
                  </select>
                </label>
                <label className="fld" style={{ marginTop: 10 }}>Nota
                  <textarea rows={3} value={nota} placeholder="Qué se habló, cuándo recontactar" onChange={(e) => setNota(e.target.value)}
                    onBlur={() => { if (nota.trim() !== (f.nota ?? '')) guardarCaso(f, { nota: nota.trim() || null }); }} />
                </label>
              </section>
            </aside>
          </div>
        </div>
      </div>
    </div>
  );
}
