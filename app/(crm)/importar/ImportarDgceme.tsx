'use client';
import { useMemo, useState } from 'react';
import Papa from 'papaparse';
import { readSheet } from 'read-excel-file/browser';
import { supabaseBrowser } from '@/lib/supabase/client';
import { fmtNum, hoyISO } from '@/lib/format';

type Celda = string | number | boolean | Date | null;
type Fila = Record<string, string>;
type Resumen = {
  filas: number; nuevos: number; actualizados: number; vto_avanzo: number; reaparecen: number;
  deudores: number; por_vencer: number; pago_a_imputar: number; sin_contacto: number; con_sicba: number;
  errores: { fila: number; id?: string; error: string }[];
};

// Encabezados de la hoja «Base» de «Cementerios DGCEME · Base de trabajo nichos»
const COLS: Record<string, string> = {
  id: 'ID nicho', cementerio: 'Cementerio', sector: 'Sector', tipo_nicho: 'Tipo nicho', ubicacion: 'Ubicación', estado: 'Estado',
  fecha_vto: 'Fecha vto', fecha_ultimo_pago: 'Fecha último pago', ultimo_importe: 'Último importe ($ nominal)',
  cant_fallecidos: 'Cant. fallecidos', fallecidos: 'Fallecido/s', apellido: 'Apellido arrendatario', nombre: 'Nombre arrendatario',
  tipo_doc: 'Tipo doc', nro_doc: 'Nro doc', estado_dni: 'Estado DNI', telefono: 'Teléfono', tel_usable: 'Tel usable',
  mail: 'Mail', mail_usable: 'Mail usable', domicilio: 'Domicilio', cp: 'CP', localidad: 'Localidad', observacion: 'Observación datos',
};
const OBLIGATORIAS = ['id', 'cementerio', 'ubicacion', 'fecha_vto'];
// Número de trámite SICBA a pagar (Trámite Emisor de la boleta): columna opcional, con cualquiera de estos nombres
const ALIAS_SICBA = ['sicba', 'nro sicba', 'n° sicba', 'numero sicba', 'tramite sicba', 'tramite emisor', 'nro tramite', 'n° tramite', 'numero tramite', 'tramite'];
const LOTE = 300;
// Mails de relleno que la base marca como usables
const RELLENO = /^(no|sin)[._-]?(declara|posee|tiene|informa|mail|correo|dato|aporta|registra|figura)|^(nodeclara|noposee|notiene|noinforma|sinmail|nomail|ninguno)@/i;

const norm = (s: string) => s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/\s+/g, ' ').trim();
const txt = (v: Celda) => (v == null ? '' : v instanceof Date ? v.toISOString().slice(0, 10) : String(v).trim());
function iso(v: Celda): string {
  if (v == null || v === '') return '';
  if (v instanceof Date) return isNaN(v.getTime()) ? '' : v.toISOString().slice(0, 10);
  if (typeof v === 'number') return new Date(Math.round((v - 25569) * 864e5)).toISOString().slice(0, 10);
  const m = String(v).trim().match(/^(\d{1,2})\/(\d{1,2})\/(\d{4})$/);
  if (m) return `${m[3]}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}`;
  const m2 = String(v).trim().match(/^(\d{4})-(\d{2})-(\d{2})/);
  return m2 ? `${m2[1]}-${m2[2]}-${m2[3]}` : '';
}
const importe = (v: Celda) => (typeof v === 'number' ? String(v) : txt(v).replace(/[^\d,]/g, '').replace(',', '.'));

export default function ImportarDgceme() {
  const sb = useMemo(() => supabaseBrowser(), []);
  const [archivo, setArchivo] = useState('');
  const [filas, setFilas] = useState<Fila[]>([]);
  const [faltan, setFaltan] = useState<string[]>([]);
  const [cems, setCems] = useState<Record<string, boolean>>({});
  const [corte, setCorte] = useState('');
  const [resumen, setResumen] = useState<(Resumen & { renovaron: number }) | null>(null);
  const [hecho, setHecho] = useState('');
  const [trabajando, setTrabajando] = useState('');
  const [error, setError] = useState('');

  const porCem = useMemo(() => {
    const c: Record<string, number> = {};
    filas.forEach((f) => { c[f.cementerio] = (c[f.cementerio] ?? 0) + 1; });
    return c;
  }, [filas]);
  const elegidas = filas.filter((f) => cems[f.cementerio]);
  const cemsElegidos = Object.keys(cems).filter((k) => cems[k]);

  async function leer(file: File) {
    setError(''); setResumen(null); setHecho(''); setArchivo(file.name); setFilas([]); setFaltan([]);
    try {
      let crudo: Celda[][];
      if (/\.(csv|txt)$/i.test(file.name)) crudo = Papa.parse<string[]>(await file.text(), { skipEmptyLines: true, delimiter: '' }).data;
      else crudo = (await readSheet(file)) as Celda[][];
      const iCab = crudo.findIndex((r) => r.some((c) => norm(txt(c)) === 'id nicho'));
      if (iCab < 0) throw new Error('No encontré la columna «ID nicho». ¿Es la hoja «Base» de la base DGCEME?');
      const cab = crudo[iCab].map((c) => norm(txt(c)));
      const idx: Record<string, number> = {};
      Object.entries(COLS).forEach(([k, h]) => { idx[k] = cab.findIndex((c) => c === norm(h) || c.startsWith(norm(h))); });
      idx.sicba = ALIAS_SICBA.map((a) => cab.findIndex((c) => c === a)).find((i) => i >= 0) ?? -1;
      setFaltan(OBLIGATORIAS.filter((k) => idx[k] < 0).map((k) => COLS[k]));
      const salida: Fila[] = [];
      for (const r of crudo.slice(iCab + 1)) {
        const get = (k: string) => (idx[k] >= 0 ? r[idx[k]] : null);
        const id = txt(get('id'));
        if (!id) continue;
        const mail = txt(get('mail'));
        salida.push({
          id, cementerio: txt(get('cementerio')), sector: txt(get('sector')), ubicacion: txt(get('ubicacion')), estado: txt(get('estado')),
          fecha_vto: iso(get('fecha_vto')), fecha_ultimo_pago: iso(get('fecha_ultimo_pago')), ultimo_importe: importe(get('ultimo_importe')),
          cant_fallecidos: txt(get('cant_fallecidos')).replace(/\D/g, ''), fallecidos: txt(get('fallecidos')),
          apellido: txt(get('apellido')), nombre: txt(get('nombre')), tipo_doc: txt(get('tipo_doc')), nro_doc: txt(get('nro_doc')),
          estado_dni: txt(get('estado_dni')), telefono: txt(get('telefono')), tel_usable: txt(get('tel_usable')),
          mail, mail_usable: RELLENO.test(mail) ? 'No' : txt(get('mail_usable')),
          domicilio: txt(get('domicilio')), cp: txt(get('cp')), localidad: txt(get('localidad')), observacion: txt(get('observacion')), tipo_nicho: txt(get('tipo_nicho')), sicba: idx.sicba >= 0 ? txt(get('sicba')).replace(/\.0+$/, '') : '',
        });
      }
      setFilas(salida);
      const c: Record<string, boolean> = {};
      salida.forEach((f) => { c[f.cementerio] = true; });
      setCems(c);
    } catch (e) {
      setError('No se pudo leer el archivo: ' + (e as Error).message);
    }
  }

  // Si un lote supera el tiempo máximo, se reintenta partido en dos (hasta lotes de ~20); los totales se suman
  async function enviarLote(filas: typeof elegidas, aplicar: boolean, corteId: number | null): Promise<{ data: Resumen | null; error: { message: string } | null }> {
    const r = await sb.rpc('importar_dgceme', { filas, p_aplicar: aplicar, p_corte: corteId });
    if (!r.error || !/timeout|canceling statement/i.test(r.error.message) || filas.length <= 20) return r as { data: Resumen | null; error: { message: string } | null };
    const m = Math.ceil(filas.length / 2);
    const a = await enviarLote(filas.slice(0, m), aplicar, corteId);
    if (a.error) return a;
    const b = await enviarLote(filas.slice(m), aplicar, corteId);
    if (b.error || !a.data || !b.data) return b;
    const sum = { ...a.data } as Resumen;
    (['filas', 'nuevos', 'actualizados', 'vto_avanzo', 'reaparecen', 'deudores', 'por_vencer', 'pago_a_imputar', 'sin_contacto', 'con_sicba'] as const).forEach((c) => { sum[c] = (a.data![c] ?? 0) + (b.data![c] ?? 0); });
    sum.errores = [...a.data.errores, ...b.data.errores.map((e) => ({ ...e, fila: e.fila + m }))];
    return { data: sum, error: null };
  }

  async function procesar(aplicar: boolean) {
    if (!elegidas.length) { setError('Elegí al menos un cementerio.'); return; }
    if (trabajando) return;
    setError(''); setHecho(''); setTrabajando(aplicar ? 'Preparando la importación…' : 'Analizando…');
    let corteId: number | null = null;
    if (aplicar) {
      const { data, error } = await sb.from('importacion').insert({ archivo, tipo: 'dgceme', fecha_corte: corte, totales: { cementerios: cemsElegidos } }).select('id').single();
      if (error || !data) { setError('No se pudo registrar el corte: ' + error?.message); setTrabajando(''); return; }
      corteId = data.id;
    }
    const tot: Resumen = { filas: 0, nuevos: 0, actualizados: 0, vto_avanzo: 0, reaparecen: 0, deudores: 0, por_vencer: 0, pago_a_imputar: 0, sin_contacto: 0, con_sicba: 0, errores: [] };
    // Van 4 lotes a la vez. Al importar, las filas del mismo DNI quedan en el mismo lote para que dos lotes
    // en paralelo no escriban el mismo titular; la base solo graba los nichos que cambiaron.
    const orden = aplicar ? [...elegidas].sort((a, b) => (a.nro_doc || '~' + a.id).localeCompare(b.nro_doc || '~' + b.id)) : elegidas;
    const lotes: { desde: number; filas: Fila[] }[] = [];
    for (let i = 0; i < orden.length;) {
      let j = Math.min(i + LOTE, orden.length);
      while (aplicar && j < orden.length && orden[j].nro_doc && orden[j].nro_doc === orden[j - 1].nro_doc) j++;
      lotes.push({ desde: i, filas: orden.slice(i, j) }); i = j;
    }
    const paralelo = 4;
    const t0 = Date.now(); let hechos = 0;
    for (let g = 0; g < lotes.length; g += paralelo) {
      const grupo = lotes.slice(g, g + paralelo);
      const res = await Promise.all(grupo.map((l) => enviarLote(l.filas, aplicar, corteId)));
      for (let k = 0; k < res.length; k++) {
        const { data, error } = res[k]; const l = grupo[k];
        if (error) { setError(`Error en el lote ${g + k + 1}: ${error.message}. Lo importado hasta acá queda guardado; podés volver a importar el archivo: no se duplica y lo que ya está igual se saltea rápido.`); setTrabajando(''); return; }
        const d = data as Resumen;
        (['filas', 'nuevos', 'actualizados', 'vto_avanzo', 'reaparecen', 'deudores', 'por_vencer', 'pago_a_imputar', 'sin_contacto', 'con_sicba'] as const).forEach((c) => { tot[c] += d[c] ?? 0; });
        tot.errores.push(...d.errores.map((e) => ({ ...e, fila: e.fila + l.desde })));
        hechos += l.filas.length;
      }
      const resta = Math.round(((Date.now() - t0) / hechos) * (orden.length - hechos) / 60000);
      setTrabajando(`${aplicar ? 'Importando' : 'Analizando'} ${fmtNum(hechos)} de ${fmtNum(orden.length)}…${resta >= 1 ? ` (faltan unos ${resta} min; no cierres la pestaña)` : ''}`);
    }
    // Los que estaban en el CRM y no vinieron en esta base: renovaron
    let renovaron = 0;
    if (aplicar && corteId) {
      setTrabajando('Marcando a quienes ya no figuran como deudores…');
      const { data, error } = await sb.rpc('cerrar_corte_dgceme', { p_corte: corteId, p_cementerios: cemsElegidos, p_aplicar: true });
      if (error) { setError('Se importó todo, pero falló el cierre del corte: ' + error.message); setTrabajando(''); return; }
      renovaron = (data as { renovaron: number }).renovaron;
      const { errores, ...resto } = tot;
      await sb.from('importacion').update({ totales: { ...resto, renovaron, errores: errores.length, cementerios: cemsElegidos } }).eq('id', corteId);
      setHecho(`Importación aplicada: ${fmtNum(tot.filas)} nichos de ${cemsElegidos.join(', ')}, corte del ${corte.split('-').reverse().join('/')}.`);
    } else {
      const { count } = await sb.from('ubicacion').select('id, cementerio!inner(nombre)', { count: 'exact', head: true })
        .eq('origen', 'dgceme').is('renovo_en', null).in('cementerio.nombre', cemsElegidos);
      renovaron = Math.max(0, (count ?? 0) - tot.actualizados);
    }
    setResumen({ ...tot, renovaron });
    setTrabajando('');
  }

  function descargarErrores() {
    if (!resumen) return;
    const csv = 'fila,id,error\n' + resumen.errores.map((e) => `${e.fila},"${e.id ?? ''}","${e.error.replace(/"/g, "'")}"`).join('\n');
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' }));
    a.download = 'errores_base_dgceme.csv'; a.click();
  }

  const tarjetas = resumen ? [
    { k: 'Deudores', v: resumen.deudores, s: 'Vencidos sin pago posterior', c: 'var(--crit)' },
    { k: 'Al día · pago a imputar', v: resumen.pago_a_imputar, s: 'Pagaron después del vencimiento: no son deuda', c: 'var(--ok)' },
    { k: 'Por vencer', v: resumen.por_vencer, s: 'Vencen próximamente', c: 'var(--ocre)' },
    { k: 'Nichos nuevos en el CRM', v: resumen.nuevos, s: `${fmtNum(resumen.actualizados)} ya estaban y se actualizan`, c: 'var(--accent)' },
    { k: 'Renovaron', v: resumen.renovaron, s: 'Estaban en el corte anterior y ya no figuran', c: 'var(--teal)' },
    { k: 'Sin teléfono ni mail', v: resumen.sin_contacto, s: 'Sin un medio de contacto usable', c: 'var(--faint)' },
    { k: 'Con número SICBA', v: resumen.con_sicba, s: resumen.con_sicba ? 'Trámite emisor para generar la boleta' : 'El archivo no trae la columna del trámite SICBA', c: 'var(--s2)' },
  ] : [];

  return (
    <div className="grid2" style={{ marginTop: 8 }}>
      <section className="sec">
        <h2><span className="n">01</span>Archivo de DGCEME</h2>
        <p className="sub">Descargá la hoja «Base» de «Cementerios DGCEME · Base de trabajo nichos» (Archivo › Descargar › CSV o Excel) y subila acá. Las columnas se reconocen solas.</p>
        <label className="panel" style={{ display: 'block', borderStyle: 'dashed', background: 'var(--selbg)', cursor: 'pointer' }}>
          <b>{archivo || 'Elegir archivo…'}</b>
          <span className="sub2">{filas.length ? `${fmtNum(filas.length)} nichos` : 'CSV o Excel'}</span>
          <input type="file" accept=".xlsx,.csv,.txt" style={{ display: 'block', marginTop: 8 }} onChange={(e) => e.target.files?.[0] && leer(e.target.files[0])} />
        </label>
        {faltan.length > 0 && <div className="alert crit" role="alert">Faltan columnas obligatorias: {faltan.join(', ')}.</div>}
        {filas.length > 0 && (
          <div className="panel" style={{ marginTop: 12, display: 'flex', flexDirection: 'column', gap: 10 }}>
            <div>
              <div className="fld" style={{ marginBottom: 6 }}>Cementerios a importar</div>
              <div style={{ display: 'flex', gap: 14, flexWrap: 'wrap' }}>
                {Object.entries(porCem).map(([c, n]) => (
                  <label key={c} style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 14 }}>
                    <input type="checkbox" checked={!!cems[c]} onChange={(e) => { setCems({ ...cems, [c]: e.target.checked }); setResumen(null); }} />
                    {c} <span className="muted">({fmtNum(n)})</span>
                  </label>
                ))}
              </div>
            </div>
            <label className="fld">Fecha de corte de la base<input type="date" required value={corte} max={hoyISO()} onChange={(e) => setCorte(e.target.value)} /></label>
            <p className="muted" style={{ margin: 0 }}>Al confirmar, los nichos de estos cementerios que estaban en el CRM y no vienen en este archivo quedan como «Renovó».</p>
          </div>
        )}
      </section>

      <section className="sec">
        <h2><span className="n">02</span>Revisar y confirmar</h2>
        <p className="sub">Primero se analiza sin tocar nada. Los teléfonos y mails cargados en el CRM no se pisan.</p>
        {error && <div className="alert crit" role="alert">{error}</div>}
        {trabajando && <div className="alert" role="status">{trabajando}</div>}
        <div style={{ display: 'flex', gap: 10, margin: '12px 0', flexWrap: 'wrap' }}>
          <button className="btn" disabled={!elegidas.length || faltan.length > 0 || !!trabajando} onClick={() => procesar(false)}>Analizar {elegidas.length ? fmtNum(elegidas.length) + ' nichos' : ''}</button>
          <button className="btn primary" disabled={!resumen || !corte || !!hecho || !!trabajando} title={corte ? undefined : "Elegí la fecha de corte de la base"} onClick={() => procesar(true)}>Confirmar importación</button>
          {resumen && !corte && !hecho && <span className="muted" style={{ alignSelf: 'center', color: 'var(--amber, #e0b050)' }}>Para confirmar, completá la fecha de corte de la base (a la izquierda).</span>}
          {resumen && resumen.errores.length > 0 && <button className="btn ghost" onClick={descargarErrores}>Descargar errores ({resumen.errores.length})</button>}
        </div>
        {hecho && <div className="alert ok" role="status">{hecho}</div>}
        {resumen && (
          <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, minmax(0,1fr))', gap: 10, marginTop: 12 }}>
            {tarjetas.map((t) => (
              <div key={t.k} className="kpi" style={{ borderTop: `4px solid ${t.c}` }}>
                <div className="k">{t.k}</div><div className="v" style={{ color: 'var(--ink)', fontSize: 24 }}>{fmtNum(t.v)}</div><div className="s">{t.s}</div>
              </div>
            ))}
          </div>
        )}
      </section>
    </div>
  );
}
