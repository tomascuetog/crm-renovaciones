'use client';
import { useMemo, useState } from 'react';
import Papa from 'papaparse';
import readXlsxFile from 'read-excel-file/browser';
import { supabaseBrowser } from '@/lib/supabase/client';
import { fmtNum } from '@/lib/format';
import { type Celda, type Fila, type Resumen, type ResumenMails, LOTE, ORDEN_RES, detectarHojas, primeraFecha } from '@/lib/llamados';

export default function ImportarLlamados() {
  const sb = useMemo(() => supabaseBrowser(), []);
  const [archivo, setArchivo] = useState('');
  const [filasEstado, setFilas] = useState<Fila[]>([]);
  const filas = filasEstado;
  const [mailsEstado, setMails] = useState<Fila[]>([]);
  const mails = mailsEstado;
  const [faltan, setFaltan] = useState<string[]>([]);
  const [resumen, setResumen] = useState<Resumen | null>(null);
  const [resMails, setResMails] = useState<ResumenMails | null>(null);
  const [hecho, setHecho] = useState('');
  const [trabajando, setTrabajando] = useState('');
  const [error, setError] = useState('');

  async function leer(file: File): Promise<{ filas: Fila[]; mails: Fila[] } | null> {
    setError(''); setResumen(null); setResMails(null); setHecho(''); setArchivo(file.name); setFilas([]); setMails([]); setFaltan([]);
    try {
      let hojas: Celda[][][];
      if (/\.(csv|txt)$/i.test(file.name)) hojas = [Papa.parse<string[]>(await file.text(), { skipEmptyLines: true, delimiter: '' }).data];
      else hojas = (await readXlsxFile(file)).map((h) => h.data as Celda[][]);
      const { principal, paraMails } = detectarHojas(hojas);
      if (!principal && !paraMails) throw new Error('No encontré la hoja de llamados (columnas «Unido», «REVISIÓN SOECRA», «LLAMADOS») ni la hoja «PARA MAILS».');
      const falta = principal ? principal.faltan.filter((h) => ['Unido', 'Fecha Vto.', 'REVISIÓN SOECRA', 'LLAMADOS', 'BUI'].includes(h)) : [];
      setFilas(principal?.filas ?? []); setFaltan(falta); setMails(paraMails?.filas ?? []);
      return falta.length ? null : { filas: principal?.filas ?? [], mails: paraMails?.filas ?? [] };
    } catch (e) {
      setError('No se pudo leer el archivo: ' + (e as Error).message);
      return null;
    }
  }

  // Trae la planilla directo de Google y la analiza, sin descargarla a mano
  async function traer() {
    setError(''); setTrabajando('Trayendo la planilla de Google…');
    try {
      const r = await fetch('/api/planilla-llamados', { cache: 'no-store' });
      if (!r.ok) { setError(((await r.json().catch(() => null)) as { error?: string } | null)?.error ?? 'No se pudo traer la planilla.'); setTrabajando(''); return; }
      const hoy = new Date().toLocaleString('es-AR', { dateStyle: 'short', timeStyle: 'short' });
      const datos = await leer(new File([await r.blob()], `Llamados a deudores (Google, ${hoy}).xlsx`));
      if (datos) await procesar(false, datos);
      else setTrabajando('');
    } catch (e) {
      setError('No se pudo traer la planilla: ' + (e as Error).message); setTrabajando('');
    }
  }

  async function procesar(aplicar: boolean, datos?: { filas: Fila[]; mails: Fila[] }) {
    const filas = datos?.filas ?? filasEstado; const mails = datos?.mails ?? mailsEstado;
    const fechaDef = primeraFecha(filas);
    setError(''); setHecho('');
    let impId: number | null = null;
    if (aplicar) {
      const { data, error } = await sb.from('importacion').insert({ archivo, tipo: 'llamados', totales: {} }).select('id').single();
      if (error || !data) { setError('No se pudo registrar la importación: ' + error?.message); return; }
      impId = data.id;
    }
    const tot: Resumen = { filas: 0, cruzan: 0, renovaron: 0, sin_padron: 0, contactos: 0, contactos_ya: 0, boletas: 0, boletas_pagadas: 0, boletas_ya: 0,
      tels_nuevos: 0, mails_nuevos: 0, resultados: {}, errores: [] };
    // Analizar no escribe nada: se mandan 4 lotes a la vez. Importar va de a un lote, en orden.
    const paralelo = aplicar ? 1 : 4;
    const inicios = Array.from({ length: Math.ceil(filas.length / LOTE) }, (_, k) => k * LOTE);
    let listos = 0;
    for (let g = 0; g < inicios.length; g += paralelo) {
      const grupo = inicios.slice(g, g + paralelo);
      const res = await Promise.all(grupo.map((i) => sb.rpc('importar_llamados', { filas: filas.slice(i, i + LOTE), p_aplicar: aplicar, p_import: impId, p_fecha_def: fechaDef, p_archivo: 'Planilla de llamados' })));
      for (let k = 0; k < res.length; k++) {
        const { data, error } = res[k]; const i = grupo[k];
        if (error) { setError(`Error en el lote ${i / LOTE + 1}: ${error.message}. Lo importado hasta acá queda guardado; si volvés a importar el archivo, no se duplica.`); setTrabajando(''); return; }
        const d = data as Resumen;
        (['filas', 'cruzan', 'renovaron', 'sin_padron', 'contactos', 'contactos_ya', 'boletas', 'boletas_pagadas', 'boletas_ya', 'tels_nuevos', 'mails_nuevos'] as const).forEach((c) => { tot[c] += d[c]; });
        Object.entries(d.resultados).forEach(([c, v]) => { tot.resultados[c] = (tot.resultados[c] ?? 0) + v; });
        tot.errores.push(...d.errores.map((e) => ({ ...e, fila: e.fila + i })));
      }
      listos = Math.min(grupo[grupo.length - 1] + LOTE, filas.length);
      setTrabajando(`${aplicar ? 'Importando' : 'Analizando'} llamados: ${fmtNum(listos)} de ${fmtNum(filas.length)}…`);
    }
    const totM: ResumenMails = { filas: 0, encontrados: 0, mails_nuevos: 0, tels_nuevos: 0, titulares_con_mail_nuevo: 0, errores: [] };
    for (let i = 0; i < mails.length; i += LOTE * 2) {
      setTrabajando(`${aplicar ? 'Cargando' : 'Analizando'} «PARA MAILS»: ${fmtNum(Math.min(i + LOTE * 2, mails.length))} de ${fmtNum(mails.length)}…`);
      const { data, error } = await sb.rpc('importar_para_mails', { filas: mails.slice(i, i + LOTE * 2), p_aplicar: aplicar });
      if (error) { setError('Error en «PARA MAILS»: ' + error.message); setTrabajando(''); return; }
      const d = data as ResumenMails;
      (['filas', 'encontrados', 'mails_nuevos', 'tels_nuevos', 'titulares_con_mail_nuevo'] as const).forEach((k) => { totM[k] += d[k]; });
      totM.errores.push(...d.errores);
    }
    if (aplicar && impId) {
      const { errores, ...resto } = tot;
      await sb.from('importacion').update({ totales: { ...resto, errores: errores.length, para_mails: { ...totM, errores: totM.errores.length } } }).eq('id', impId);
      setHecho(`Listo: ${fmtNum(tot.contactos)} llamados y ${fmtNum(tot.boletas)} boletas cargados en el historial.`);
    }
    setResumen(tot); setResMails(mails.length ? totM : null);
    setTrabajando('');
  }

  function descargarErrores() {
    if (!resumen) return;
    const csv = 'fila,id,error\n' + resumen.errores.map((e) => `${e.fila},"${e.id ?? ''}","${e.error.replace(/"/g, "'")}"`).join('\n');
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' }));
    a.download = 'errores_llamados.csv'; a.click();
  }

  const tarjetas = resumen ? [
    { k: 'Cruzan con el padrón', v: resumen.cruzan, s: 'Se les suma el llamado, la boleta y los datos nuevos', c: 'var(--accent)' },
    { k: 'Renovaron', v: resumen.renovaron, s: 'Su galería está en el padrón pero el nicho ya no figura como deudor', c: 'var(--ok)' },
    { k: 'Sin padrón', v: resumen.sin_padron, s: 'Su galería no vino en la base DGCEME: quedan aparte, sin deuda', c: 'var(--faint)' },
    { k: 'Llamados', v: resumen.contactos, s: resumen.contactos_ya ? `${fmtNum(resumen.contactos_ya)} ya estaban cargados` : 'Como contactos por teléfono, con su resultado', c: 'var(--teal)' },
    { k: 'Boletas BUI / SICBA', v: resumen.boletas, s: `${fmtNum(resumen.boletas_pagadas)} pagadas según el padrón${resumen.boletas_ya ? ` · ${fmtNum(resumen.boletas_ya)} ya estaban` : ''}`, c: 'var(--ocre)' },
    { k: 'Teléfonos y mails nuevos', v: resumen.tels_nuevos + resumen.mails_nuevos, s: `${fmtNum(resumen.tels_nuevos)} teléfonos · ${fmtNum(resumen.mails_nuevos)} mails`, c: 'var(--s2)' },
  ] : [];
  const totRes = resumen ? Object.values(resumen.resultados).reduce((a, b) => a + b, 0) || 1 : 1;

  return (
    <div className="grid2" style={{ marginTop: 8 }}>
      <section className="sec">
        <h2><span className="n">01</span>Planilla de llamados</h2>
        <p className="sub">Se leen la hoja de llamados y «PARA MAILS» de «Llamados a deudores».</p>
        <div className="panel" style={{ display: 'flex', gap: 12, alignItems: 'center', flexWrap: 'wrap', marginBottom: 10 }}>
          <button type="button" className="btn primary" disabled={!!trabajando} onClick={traer}>Traer de Google y analizar</button>
          <span className="muted" style={{ fontSize: 13 }}>Lee la versión de este momento, sin descargar nada.</span>
        </div>
        <p className="muted" style={{ margin: '0 0 6px', fontSize: 13 }}>O subí el archivo descargado:</p>
        <label className="panel" style={{ display: 'block', borderStyle: 'dashed', background: 'var(--selbg)', cursor: 'pointer' }}>
          <b>{archivo || 'Elegir archivo…'}</b>
          <span className="sub2">{filas.length || mails.length ? `${fmtNum(filas.length)} nichos llamados${mails.length ? ` · ${fmtNum(mails.length)} filas en «PARA MAILS»` : ''}` : 'Excel (o CSV de una hoja)'}</span>
          <input type="file" accept=".xlsx,.csv,.txt" style={{ display: 'block', marginTop: 8 }} onChange={(e) => e.target.files?.[0] && leer(e.target.files[0])} />
        </label>
        {faltan.length > 0 && <div className="alert crit" role="alert">Faltan columnas: {faltan.join(', ')}.</div>}
        {filas.length > 0 && (
          <div className="panel" style={{ marginTop: 12, fontSize: 13.5 }}>
            <b>Qué se carga de cada fila</b>
            <ul style={{ margin: '6px 0 0', paddingLeft: 18 }}>
              <li>El llamado (columnas LLAMADOS y REVISIÓN SOECRA) como contacto por teléfono, con el resultado clasificado.</li>
              <li>La boleta (BUI, SICBA, MONTO y VENCIMIENTO). Queda pagada si el padrón ya no la muestra como deuda.</li>
              <li>Los teléfonos y mails que el titular no tenía. El número que atendió pasa a ser el principal.</li>
            </ul>
            <p className="muted" style={{ margin: '8px 0 0' }}>No se pisa nada cargado en el CRM, y si se vuelve a importar el archivo no se duplica.</p>
          </div>
        )}
      </section>

      <section className="sec">
        <h2><span className="n">02</span>Revisar y confirmar</h2>
        <p className="sub">Primero se analiza sin tocar nada.</p>
        {error && <div className="alert crit" role="alert">{error}</div>}
        {trabajando && <div className="alert" role="status">{trabajando}</div>}
        <div style={{ display: 'flex', gap: 10, margin: '12px 0', flexWrap: 'wrap' }}>
          <button className="btn" disabled={(!filas.length && !mails.length) || faltan.length > 0 || !!trabajando} onClick={() => procesar(false)}>Analizar</button>
          <button className="btn primary" disabled={!resumen || !!hecho || !!trabajando} onClick={() => procesar(true)}>Confirmar importación</button>
          {resumen && resumen.errores.length > 0 && <button className="btn ghost" onClick={descargarErrores}>Descargar errores ({resumen.errores.length})</button>}
        </div>
        {hecho && <div className="alert ok" role="status">{hecho}</div>}
        {resumen && (
          <>
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, minmax(0,1fr))', gap: 10, marginTop: 12 }}>
              {tarjetas.map((t) => (
                <div key={t.k} className="kpi" style={{ borderTop: `4px solid ${t.c}` }}>
                  <div className="k">{t.k}</div><div className="v" style={{ color: 'var(--ink)', fontSize: 24 }}>{fmtNum(t.v)}</div><div className="s">{t.s}</div>
                </div>
              ))}
            </div>
            <h3 style={{ fontSize: 14, margin: '18px 0 6px' }}>Resultado de los llamados</h3>
            <table>
              <tbody>
                {ORDEN_RES.filter((k) => resumen.resultados[k]).map((k) => (
                  <tr key={k}><td>{k}</td><td className="r">{fmtNum(resumen.resultados[k])}</td><td className="r muted">{Math.round((resumen.resultados[k] / totRes) * 100)} %</td></tr>
                ))}
              </tbody>
            </table>
          </>
        )}
        {resMails && (
          <p className="muted" style={{ marginTop: 12 }}>
            «PARA MAILS»: {fmtNum(resMails.encontrados)} de {fmtNum(resMails.filas)} nichos están en el CRM · {fmtNum(resMails.mails_nuevos)} mails y {fmtNum(resMails.tels_nuevos)} teléfonos nuevos · {fmtNum(resMails.titulares_con_mail_nuevo)} titulares que no tenían mail pasan a tener uno.
          </p>
        )}
      </section>
    </div>
  );
}
