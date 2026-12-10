'use client';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { supabaseBrowser } from '@/lib/supabase/client';
import { ESTADOS, colorEstado, fmtFecha, fmtNum, fmtPesos, hoyISO } from '@/lib/format';
import type { CasoCampos, Fila, TitularCampos } from '@/lib/types';
import Ficha from './Ficha';
import NuevoContacto from './NuevoContacto';

const POR_PAGINA = 10;
type Modo = 'deudores' | 'venc';
export type TipoEnvio = 'boleta' | 'recordatorio';
type Pedido = { tipo: TipoEnvio; ids: string[] | null; cantidad: number };
type ResultadoEnvio = { lote: string; seleccionados: number; encolados: number; sin_destino: number; ya_en_cola: number; sin_boleta: number };
const NOMBRE_ENVIO: Record<TipoEnvio, [string, string]> = { boleta: ['boleta', 'boletas'], recordatorio: ['recordatorio', 'recordatorios'] };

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

// Fecha del último envío, con color según cuánto pasó: hoy / esta semana / antes / nunca
function Envio({ etiqueta, fecha }: { etiqueta: string; fecha?: string | null }) {
  if (!fecha) return <><span className="envk">{etiqueta}</span><span className="env nunca">nunca</span></>;
  const d = Math.floor((Date.now() - new Date(fecha).getTime()) / 86400000);
  const cuando = d <= 0 ? 'hoy' : d === 1 ? 'ayer' : `hace ${d} d`;
  return (
    <>
      <span className="envk">{etiqueta}</span>
      <span className={'env ' + (d < 7 ? 'reciente' : 'viejo')} title={`Enviado el ${new Date(fecha).toLocaleString('es-AR', { dateStyle: 'short', timeStyle: 'short' })}`}>{cuando}</span>
    </>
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
  const [fBoleta, setFBoleta] = useState<'todos' | 'sin_enviar' | 'enviada'>('todos');
  const [fRecord, setFRecord] = useState<'todos' | 'nunca' | 'mas_7' | 'mas_30' | 'ult_7'>('todos');
  const [progreso, setProgreso] = useState('');
  const [cargando, setCargando] = useState(true);
  const [abierta, setAbierta] = useState<Fila | null>(null);
  const [contactoDe, setContactoDe] = useState<Fila | null>(null);
  const [toast, setToast] = useState<{ t: string; err?: boolean } | null>(null);
  // Selección: nichos marcados uno por uno, o «todos» los del filtro actual (todas las páginas)
  const [sel, setSel] = useState<Set<string>>(new Set());
  const [todos, setTodos] = useState(false);
  const [pedido, setPedido] = useState<Pedido | null>(null);
  const [enviando, setEnviando] = useState(false);
  const [ultimoLote, setUltimoLote] = useState<{ r: ResultadoEnvio; tipo: TipoEnvio } | null>(null);
  const tRef = useRef<ReturnType<typeof setTimeout>>(undefined);

  const avisar = useCallback((t: string, err = false) => {
    setToast({ t, err });
    clearTimeout(tRef.current);
    tRef.current = setTimeout(() => setToast(null), t.length > 90 ? 9000 : 3500);
  }, []);

  useEffect(() => { const h = setTimeout(() => { setQDeb(q.trim()); setPagina(0); }, 300); return () => clearTimeout(h); }, [q]);

  // Texto de búsqueda normalizado (un DNI con puntos se busca solo por sus números); menos de 3 caracteres no filtra
  const termino = useMemo(() => {
    const s = qDeb.replace(/[%,()_\\]/g, ' ').trim();
    const t = /^[\d.\s-]+$/.test(s) ? s.replace(/\D/g, '') : s;
    return t.length >= 3 ? t : '';
  }, [qDeb]);

  const cargar = useCallback(async () => {
    setCargando(true);
    // El total se pide solo en la primera página (al cambiar de página no cambia) — contar 200 mil filas en cada clic es caro
    const conteo = pagina === 0 ? { count: 'exact' as const } : {};
    // La búsqueda va por una función con índice: con la seguridad por filas, un ilike sobre la vista recorre toda la tabla
    let query = termino.length >= 3
      ? sb.rpc('buscar_ubicacion', { p_texto: termino }, conteo).select('*')
      : sb.from('v_ubicacion').select('*', conteo);
    if (modo === 'deudores') query = query.in('situacion', ['Deudor', 'Para desafectar']).order('deuda', { ascending: false });
    else query = query.gte('dias', 0).lte('dias', rango).order('dias', { ascending: true });
    if (estado !== 'Todos') query = query.eq('estado_final', estado);
    if (fBoleta === 'sin_enviar') query = query.is('ult_boleta_envio', null);
    if (fBoleta === 'enviada') query = query.not('ult_boleta_envio', 'is', null);
    if (fRecord === 'nunca') query = query.is('ult_recordatorio', null);
    if (fRecord === 'mas_7') query = query.gte('dias_desde_recordatorio', 7);
    if (fRecord === 'mas_30') query = query.gte('dias_desde_recordatorio', 30);
    if (fRecord === 'ult_7') query = query.lt('dias_desde_recordatorio', 7);
    const { data, count, error } = await query.order('id_externo').range(pagina * POR_PAGINA, pagina * POR_PAGINA + POR_PAGINA - 1);
    if (error) avisar('No se pudo cargar el listado: ' + error.message, true);
    setFilas((data as Fila[]) ?? []);
    if (pagina === 0 || count != null) setTotal(count ?? 0);
    setCargando(false);
  }, [sb, modo, rango, estado, termino, pagina, avisar, fBoleta, fRecord]);

  useEffect(() => { cargar(); }, [cargar]);
  // Al cambiar el filtro se limpia la selección
  useEffect(() => { setSel(new Set()); setTodos(false); }, [modo, rango, estado, qDeb, fBoleta, fRecord]);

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

  // Pone en cola boletas o recordatorios (para los nichos marcados o para todos los del filtro)
  const encolar = useCallback(async (p: Pedido) => {
    setEnviando(true);
    const filtro = { modo, estado, q: termino, rango, boleta: fBoleta, record: fRecord };
    const tot: ResultadoEnvio = { lote: '', seleccionados: 0, encolados: 0, sin_destino: 0, ya_en_cola: 0, sin_boleta: 0 };
    let lote: string | null = null; let desde: string | null = null;
    // Para «todos los del filtro» se procesa de a tramos de 4.000, mostrando el avance
    for (let vuelta = 0; vuelta < 200; vuelta++) {
      if (!p.ids) setProgreso(`Generando… ${fmtNum(tot.seleccionados)} de ${fmtNum(p.cantidad)}`);
      const { data, error } = await sb.rpc('encolar_envios', {
        p_tipo: p.tipo, p_ids: p.ids, p_filtro: p.ids ? null : filtro, p_lote: lote, p_desde: desde,
      });
      if (error) { setEnviando(false); setPedido(null); setProgreso(''); avisar('No se pudo generar: ' + error.message, true); return; }
      const r = data as ResultadoEnvio & { ultimo: string | null; mas: boolean };
      lote = r.lote; desde = r.ultimo;
      tot.lote = r.lote; tot.seleccionados += r.seleccionados; tot.encolados += r.encolados;
      tot.sin_destino += r.sin_destino; tot.ya_en_cola += r.ya_en_cola; tot.sin_boleta += r.sin_boleta;
      if (!r.mas) break;
    }
    const [uno, varios] = NOMBRE_ENVIO[p.tipo];
    const partes: string[] = [];
    if (p.tipo === 'boleta' && tot.encolados > 0) {
      // Las boletas se mandan al sistema que las genera, de a tandas
      const env = { procesados: 0, ok: 0, errores: 0, simulados: 0, simulacion: false, ultimo_error: null as string | null };
      for (let vuelta = 0; vuelta < 5000; vuelta++) {
        setProgreso(`Enviando al sistema de boletas… ${fmtNum(env.procesados)} de ${fmtNum(tot.encolados)}`);
        const resp = await fetch('/api/boletas/enviar', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ lote: tot.lote }) });
        const d = await resp.json().catch(() => ({ error: 'Respuesta inválida del servidor' }));
        if (!resp.ok) { env.ultimo_error = d.error ?? `Error ${resp.status}`; break; }
        env.procesados += d.procesados; env.ok += d.ok; env.errores += d.errores; env.simulados += d.simulados;
        env.simulacion = d.simulacion; if (d.ultimo_error) env.ultimo_error = d.ultimo_error;
        if (!d.quedan) break;
      }
      if (env.simulacion) partes.push(`Modo prueba: ${fmtNum(env.simulados)} ${env.simulados === 1 ? uno : varios} simuladas (falta configurar la dirección del sistema de boletas)`);
      else partes.push(`${fmtNum(env.ok)} ${env.ok === 1 ? uno : varios} enviadas al sistema de boletas`);
      if (env.errores) partes.push(`${fmtNum(env.errores)} con error${env.ultimo_error ? ` (${env.ultimo_error})` : ''}`);
      if (env.procesados < tot.encolados) partes.push(`${fmtNum(tot.encolados - env.procesados)} quedaron pendientes`);
    } else {
      partes.push(`${fmtNum(tot.encolados)} ${tot.encolados === 1 ? uno : varios} en cola`);
    }
    if (tot.ya_en_cola) partes.push(`${fmtNum(tot.ya_en_cola)} ya se habían mandado hoy`);
    if (tot.sin_destino) partes.push(`${fmtNum(tot.sin_destino)} sin mail ni teléfono`);
    setEnviando(false); setPedido(null); setProgreso('');
    avisar(partes.join(' · '), partes.some((x) => x.includes('error')));
    setUltimoLote({ r: tot, tipo: p.tipo });
    setSel(new Set()); setTodos(false);
    cargar();
  }, [sb, modo, estado, termino, rango, fBoleta, fRecord, avisar, cargar]);

  const pedir = useCallback((tipo: TipoEnvio, ids: string[] | null, cantidad: number) => {
    if (cantidad === 1 && ids) encolar({ tipo, ids, cantidad });
    else setPedido({ tipo, ids, cantidad });
  }, [encolar]);

  const enviarFila = useCallback(async (f: Fila, tipo: TipoEnvio) => { pedir(tipo, [f.id], 1); }, [pedir]);

  async function descargarLote() {
    if (!ultimoLote) return;
    const filasCsv: Record<string, unknown>[] = [];
    for (let desde = 0; ; desde += 1000) {
      const { data, error } = await sb.rpc('envios_lote', { p_lote: ultimoLote.r.lote }).range(desde, desde + 999);
      if (error) { avisar('No se pudo descargar: ' + error.message, true); return; }
      filasCsv.push(...(data as Record<string, unknown>[]));
      if (!data || data.length < 1000) break;
    }
    const cols = ['id_externo', 'cementerio', 'apellido', 'nombre', 'dni', 'tipo', 'canal', 'destino', 'telefono', 'email', 'monto', 'bui', 'vencimiento', 'estado'];
    const esc = (v: unknown) => { const t = v == null ? '' : String(v); return /[",;\n]/.test(t) ? `"${t.replace(/"/g, '""')}"` : t; };
    const csv = '\ufeff' + cols.join(';') + '\n' + filasCsv.map((r) => cols.map((c) => esc(r[c])).join(';')).join('\n');
    const el = document.createElement('a');
    el.href = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' }));
    el.download = `${NOMBRE_ENVIO[ultimoLote.tipo][1]}_${hoyISO()}.csv`; el.click();
  }

  const marcar = (id: string) => setSel((s0) => { const s1 = new Set(s0); if (s1.has(id)) s1.delete(id); else s1.add(id); return s1; });
  const paginaMarcada = filas.length > 0 && filas.every((f) => sel.has(f.id));
  const marcarPagina = () => setSel((s0) => { const s1 = new Set(s0); filas.forEach((f) => (paginaMarcada ? s1.delete(f.id) : s1.add(f.id))); return s1; });
  const cantSel = todos ? total : sel.size;
  const tiposEnvio: TipoEnvio[] = modo === 'venc' ? ['recordatorio'] : ['boleta', 'recordatorio'];
  const etiquetaEnvio = (t: TipoEnvio) => (modo === 'venc' ? 'Generar recordatorio' : t === 'boleta' ? 'Enviar boleta' : 'Enviar recordatorio');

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
        <input id="q" className="inp" type="search" value={q} onChange={(e) => setQ(e.target.value)} placeholder="Nombre, DNI o ID (mín. 3 caracteres)" style={{ width: 250 }} />
        <label className="f">Estado final
          <select value={estado} onChange={(e) => { setEstado(e.target.value); setPagina(0); }}>
            <option>Todos</option>{ESTADOS.map((s) => <option key={s}>{s}</option>)}
          </select>
        </label>
        {!esVenc && (
          <label className="f">Boleta
            <select value={fBoleta} onChange={(e) => { setFBoleta(e.target.value as typeof fBoleta); setPagina(0); }}>
              <option value="todos">Todas</option><option value="sin_enviar">Sin enviar</option><option value="enviada">Enviada</option>
            </select>
          </label>
        )}
        <label className="f">Último recordatorio
          <select value={fRecord} onChange={(e) => { setFRecord(e.target.value as typeof fRecord); setPagina(0); }}>
            <option value="todos">Todos</option>
            <option value="nunca">Nunca</option>
            <option value="mas_7">Hace 7 días o más (o nunca)</option>
            <option value="mas_30">Hace 30 días o más (o nunca)</option>
            <option value="ult_7">En los últimos 7 días</option>
          </select>
        </label>
        {esVenc && (
          <div className="seg" role="group" aria-label="Vencen en">
            {[30, 60, 90].map((d) => <button key={d} type="button" aria-pressed={rango === d} onClick={() => { setRango(d); setPagina(0); }}>{d} días</button>)}
          </div>
        )}
        <button type="button" className="btn ghost push" disabled={!total} aria-pressed={todos} onClick={() => { setTodos((x) => !x); setSel(new Set()); }}>
          {todos ? 'Quitar selección' : `Seleccionar todos (${fmtNum(total)})`}
        </button>
      </div>
      {cantSel > 0 ? (
        <div className="selbar" role="region" aria-label="Acciones sobre la selección">
          <b>{fmtNum(cantSel)} seleccionado{cantSel === 1 ? '' : 's'}</b>
          {todos ? <span className="muted">Todos los del filtro, en todas las páginas</span>
            : <button type="button" className="linkbtn" onClick={() => { setTodos(true); setSel(new Set()); }}>Seleccionar los {fmtNum(total)} del filtro</button>}
          <span className="push" />
          {tiposEnvio.map((t) => (
            <button key={t} type="button" className={'btn sm' + (t === tiposEnvio[0] ? ' primary' : '')} disabled={enviando}
              onClick={() => pedir(t, todos ? null : [...sel], cantSel)}>{etiquetaEnvio(t)} a {fmtNum(cantSel)}</button>
          ))}
          <button type="button" className="btn ghost sm" onClick={() => { setSel(new Set()); setTodos(false); }}>Limpiar</button>
        </div>
      ) : <p className="muted" style={{ margin: '4px 0 0', fontSize: 12.5 }}>Clic en la fila para ver la ficha · los cambios se guardan solos · marcá varias filas para enviar en simultáneo</p>}
      {ultimoLote && (
        <div className="alert ok" role="status" style={{ display: 'flex', gap: 12, alignItems: 'center', flexWrap: 'wrap' }}>
          <span>Último lote: {fmtNum(ultimoLote.r.encolados)} {NOMBRE_ENVIO[ultimoLote.tipo][1]} en cola
            {ultimoLote.r.sin_destino ? ` · ${fmtNum(ultimoLote.r.sin_destino)} sin mail ni teléfono` : ''}
            {ultimoLote.tipo === 'boleta' && ultimoLote.r.sin_boleta ? ` · ${fmtNum(ultimoLote.r.sin_boleta)} sin boleta BUI todavía` : ''}.</span>
          <button type="button" className="btn sm" onClick={descargarLote}>Descargar lista</button>
          <button type="button" className="linkbtn push" onClick={() => setUltimoLote(null)}>Cerrar</button>
        </div>
      )}

      <table className="lista" style={{ marginTop: 6 }}>
        <colgroup>
          <col style={{ width: '3%' }} /><col style={{ width: '13%' }} /><col style={{ width: '11%' }} /><col style={{ width: '9%' }} /><col style={{ width: '11%' }} />
          <col style={{ width: '12%' }} /><col style={{ width: '5%' }} /><col style={{ width: '7%' }} /><col style={{ width: '7%' }} /><col style={{ width: '11%' }} /><col style={{ width: '11%' }} />
        </colgroup>
        <thead>
          <tr>
            <th className="c"><input type="checkbox" aria-label="Marcar toda la página" checked={todos || paginaMarcada} disabled={todos} onChange={marcarPagina} /></th>
            <th>Titular</th><th>Ubicación</th><th className="r">{esVenc ? 'A facturar' : 'Deuda'}</th><th>Teléfono · mail</th>
            <th>Contactos<small>último · comentario</small></th><th className="c">Quiere pagar</th>
            <th>Boleta emitida<small>fecha</small></th><th>Pagado<small>fecha de pago</small></th><th>Envíos<small>boleta · recordatorio</small></th><th>Estado final</th>
          </tr>
        </thead>
        <tbody>
          {filas.map((f) => {
            const [bg, fg] = colorEstado[f.estado_final] ?? colorEstado['Pendiente'];
            const monto = esVenc ? f.tarifa : f.deuda;
            const sub = esVenc
              ? `Vence ${fmtFecha(f.vencimiento)} · en ${f.dias} d`
              : `${f.periodos} ${f.periodos === 1 ? 'año' : 'años'}${(f.periodos_total ?? 0) > f.periodos ? ` · atraso ${f.periodos_total}` : ''}`;
            return (
              <tr key={f.id} onClick={(e) => abrirFila(e, f)} className={todos || sel.has(f.id) ? 'marcada' : undefined}>
                <td className="c"><input type="checkbox" aria-label={`Marcar ${f.apellido ?? f.id_externo}`} checked={todos || sel.has(f.id)} disabled={todos} onChange={() => marcar(f.id)} /></td>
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
                  <div className="envios">
                    {!esVenc && <Envio etiqueta="Boleta" fecha={f.ult_boleta_envio} />}
                    <Envio etiqueta="Record." fecha={f.ult_recordatorio} />
                  </div>
                </td>
                <td>
                  <div className="stage">
                    <select className="estado" aria-label="Estado final" value={f.estado_final} style={{ background: bg, color: fg }} onChange={(e) => guardarCaso(f, { estado_final: e.target.value })}>
                      {ESTADOS.map((s) => <option key={s}>{s}</option>)}
                    </select>
                    {tiposEnvio.map((t) => (
                      <button key={t} type="button" className={'btn sm' + (t === tiposEnvio[0] ? ' primary' : '')} disabled={enviando} onClick={() => enviarFila(f, t)}>{etiquetaEnvio(t)}</button>
                    ))}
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
          guardarCaso={guardarCaso} guardarTitular={guardarTitular} acciones={tiposEnvio.map((t) => ({ etiqueta: etiquetaEnvio(t), hacer: () => enviarFila(abierta, t) }))} avisar={avisar} refrescar={refrescarFila} />
      )}
      {contactoDe && (
        <NuevoContacto ubicacionId={contactoDe.id} titulo={`${contactoDe.apellido ?? ''}${contactoDe.nombre ? ', ' + contactoDe.nombre : ''}`}
          onClose={() => setContactoDe(null)}
          onGuardado={async () => { await refrescarFila(contactoDe.id); avisar('Contacto registrado'); }} />
      )}
      {pedido && (
        <div className="overlay" role="presentation" onClick={() => !enviando && setPedido(null)}>
          <div className="dlg chico" role="dialog" aria-modal="true" aria-labelledby="conf-t" onClick={(e) => e.stopPropagation()}>
            <h2 id="conf-t" style={{ marginTop: 0 }}>{etiquetaEnvio(pedido.tipo)} a {fmtNum(pedido.cantidad)}</h2>
            <p>Se van a poner en cola {fmtNum(pedido.cantidad)} {NOMBRE_ENVIO[pedido.tipo][pedido.cantidad === 1 ? 0 : 1]}{pedido.ids ? '' : ' (todos los del filtro actual)'}.
              {pedido.tipo === 'boleta'
                ? 'Por cada nicho se manda al sistema de boletas la fila, el cementerio, la galería, el tipo, el número SICBA, la clave de la tarifa y la cantidad de períodos. A quien ya se le mandó hoy no se le repite.'
                : 'Se manda por mail si el titular tiene uno válido y, si no, por WhatsApp. A quien ya se le mandó hoy no se le repite.'}</p>
            <div style={{ display: 'flex', gap: 10, justifyContent: 'flex-end' }}>
              <button type="button" className="btn ghost" disabled={enviando} onClick={() => setPedido(null)}>Cancelar</button>
              <button type="button" className="btn primary" disabled={enviando} onClick={() => encolar(pedido)}>{enviando ? (progreso || 'Generando…') : 'Confirmar'}</button>
            </div>
          </div>
        </div>
      )}
      {enviando && !pedido && progreso && <div className="toast" role="status">{progreso}</div>}
      {toast && <div className={'toast' + (toast.err ? ' err' : '')} role="status">{toast.t}</div>}
    </>
  );
}
