'use client';
import { useMemo, useState } from 'react';
import Papa from 'papaparse';
import { readSheet } from 'read-excel-file/browser';
import { supabaseBrowser } from '@/lib/supabase/client';
import { fmtNum } from '@/lib/format';

type Celda = string | number | boolean | Date | null;
type Resumen = { filas: number; nuevos: number; siguen: number; pasaron_vigente: number; vigentes: number; contacto_cambiado: number; conflictos: number;
  errores: { fila: number; id?: string; error: string }[]; revisar: { id: string; titular: string; situacion: string }[] };

const CAMPOS: { k: string; label: string; req?: boolean; sin: string[] }[] = [
  { k: 'id_externo', label: 'ID ubicación (clave única)', req: true, sin: ['id_ubicacion', 'id ubicacion', 'id', 'codigo', 'código', 'id_externo', 'ubicacion_id'] },
  { k: 'cementerio', label: 'Cementerio', req: true, sin: ['cementerio'] },
  { k: 'galeria_seccion', label: 'Galería / sección', sin: ['galeria', 'galería', 'seccion', 'sección', 'galeria_seccion', 'sector'] },
  { k: 'fila', label: 'Fila', sin: ['fila'] },
  { k: 'numero', label: 'Número', sin: ['numero', 'número', 'nro', 'n°', 'nº'] },
  { k: 'tipo', label: 'Tipo (nicho, bóveda…)', sin: ['tipo', 'tipo_ubicacion', 'clase'] },
  { k: 'tramite', label: 'Trámite', req: true, sin: ['tramite', 'trámite', 'concepto'] },
  { k: 'vencimiento', label: 'Fecha de vencimiento', req: true, sin: ['vto', 'vencimiento', 'fecha_vto', 'fecha vencimiento', 'vence', 'vigencia_hasta'] },
  { k: 'apellido_nombre', label: 'Apellido y nombre (juntos)', sin: ['apellido_nombre', 'apellido y nombre', 'titular', 'nombre completo'] },
  { k: 'apellido', label: 'Apellido', sin: ['apellido'] },
  { k: 'nombre', label: 'Nombre', sin: ['nombre', 'nombres'] },
  { k: 'dni', label: 'DNI', sin: ['dni', 'nro_doc', 'documento', 'doc'] },
  { k: 'email', label: 'Mail', sin: ['mail', 'email', 'e-mail', 'correo'] },
  { k: 'telefono', label: 'Teléfono', sin: ['tel', 'telefono', 'teléfono', 'celular'] },
  { k: 'domicilio', label: 'Domicilio', sin: ['domicilio', 'direccion', 'dirección'] },
];
const norm = (s: string) => s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/[^a-z0-9°º ]+/g, '_').replace(/^_|_$/g, '').trim();

function aFecha(v: Celda): string | null {
  if (v == null || v === '') return null;
  if (v instanceof Date) return isNaN(v.getTime()) ? null : v.toISOString().slice(0, 10);
  if (typeof v === 'number') { const d = new Date(Math.round((v - 25569) * 86400000)); return d.toISOString().slice(0, 10); }
  const s = String(v).trim();
  let m = s.match(/^(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{2,4})$/);
  if (m) { const y = m[3].length === 2 ? '20' + m[3] : m[3]; return `${y}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}`; }
  m = s.match(/^(\d{4})-(\d{2})-(\d{2})/);
  return m ? `${m[1]}-${m[2]}-${m[3]}` : null;
}
const texto = (v: Celda) => (v == null ? '' : v instanceof Date ? v.toISOString().slice(0, 10) : String(v).trim());

export default function ImportarGenerico() {
  const sb = useMemo(() => supabaseBrowser(), []);
  const [archivo, setArchivo] = useState('');
  const [cab, setCab] = useState<string[]>([]);
  const [datos, setDatos] = useState<Celda[][]>([]);
  const [mapa, setMapa] = useState<Record<string, number>>({});
  const [resumen, setResumen] = useState<Resumen | null>(null);
  const [aplicado, setAplicado] = useState(false);
  const [trabajando, setTrabajando] = useState('');
  const [error, setError] = useState('');

  async function leer(file: File) {
    setError(''); setResumen(null); setAplicado(false); setArchivo(file.name);
    try {
      let filas: Celda[][];
      if (/\.csv$|\.txt$/i.test(file.name)) {
        const txt = await file.text();
        filas = Papa.parse<string[]>(txt, { skipEmptyLines: true, delimiter: '' }).data;
      } else {
        filas = (await readSheet(file)) as Celda[][];
      }
      const iCab = filas.findIndex((r) => r.filter((c) => texto(c) !== '').length >= 3);
      if (iCab < 0) throw new Error('No encontré la fila de encabezados.');
      const c = filas[iCab].map((x) => texto(x));
      setCab(c);
      setDatos(filas.slice(iCab + 1).filter((r) => r.some((x) => texto(x) !== '')));
      let guardado: Record<string, string> = {};
      try { guardado = JSON.parse(localStorage.getItem('crm_mapeo') ?? '{}'); } catch { /* sin plantilla */ }
      const m: Record<string, number> = {};
      const usados = new Set<number>();
      for (const campo of CAMPOS) {
        let i = guardado[campo.k] ? c.indexOf(guardado[campo.k]) : -1;
        if (i < 0) i = c.findIndex((h, j) => !usados.has(j) && campo.sin.some((s) => norm(h) === norm(s)));
        if (i < 0) i = c.findIndex((h, j) => !usados.has(j) && campo.sin.some((s) => norm(s).length > 3 && norm(h).includes(norm(s))));
        m[campo.k] = i;
        if (i >= 0) usados.add(i);
      }
      if (m.apellido_nombre >= 0 && m.apellido === m.apellido_nombre) m.apellido = -1;
      setMapa(m);
    } catch (e) {
      setError('No se pudo leer el archivo: ' + (e as Error).message);
      setCab([]); setDatos([]);
    }
  }

  function construir() {
    const g = (r: Celda[], k: string) => (mapa[k] >= 0 ? r[mapa[k]] : null);
    return datos.map((r) => {
      let apellido = texto(g(r, 'apellido')); let nombre = texto(g(r, 'nombre'));
      const junto = texto(g(r, 'apellido_nombre'));
      if (junto && !apellido) {
        const [a, ...resto] = junto.includes(',') ? junto.split(',') : junto.split(/\s+/);
        apellido = a.trim(); nombre = resto.join(junto.includes(',') ? ',' : ' ').trim();
      }
      return {
        id_externo: texto(g(r, 'id_externo')), cementerio: texto(g(r, 'cementerio')), galeria_seccion: texto(g(r, 'galeria_seccion')),
        fila: texto(g(r, 'fila')), numero: texto(g(r, 'numero')), tipo: texto(g(r, 'tipo')), tramite: texto(g(r, 'tramite')),
        vencimiento: aFecha(g(r, 'vencimiento')), apellido, nombre, dni: texto(g(r, 'dni')), email: texto(g(r, 'email')).toLowerCase(),
        telefono: texto(g(r, 'telefono')), domicilio: texto(g(r, 'domicilio')),
      };
    });
  }

  async function procesar(aplicar: boolean) {
    const faltan = CAMPOS.filter((c) => c.req && mapa[c.k] < 0).map((c) => c.label);
    if (faltan.length) { setError('Falta asignar: ' + faltan.join(', ')); return; }
    setError('');
    const filas = construir();
    const total: Resumen = { filas: 0, nuevos: 0, siguen: 0, pasaron_vigente: 0, vigentes: 0, contacto_cambiado: 0, conflictos: 0, errores: [], revisar: [] };
    const LOTE = 400;
    for (let i = 0; i < filas.length; i += LOTE) {
      setTrabajando(`${aplicar ? 'Importando' : 'Analizando'} ${fmtNum(Math.min(i + LOTE, filas.length))} de ${fmtNum(filas.length)}…`);
      const { data, error } = await sb.rpc('importar_filas', { filas: filas.slice(i, i + LOTE), p_aplicar: aplicar, p_archivo: archivo });
      if (error) { setError('Error en el lote ' + (i / LOTE + 1) + ': ' + error.message); setTrabajando(''); return; }
      const d = data as Resumen;
      (['filas', 'nuevos', 'siguen', 'pasaron_vigente', 'vigentes', 'contacto_cambiado', 'conflictos'] as const).forEach((k) => { total[k] += d[k]; });
      total.errores.push(...d.errores.map((e) => ({ ...e, fila: e.fila + i })));
      total.revisar.push(...d.revisar);
    }
    setResumen(total); setTrabajando('');
    if (aplicar) {
      const { errores, revisar, ...tot } = total;
      await sb.rpc('registrar_importacion', { p_archivo: archivo, p_totales: { ...tot, errores: errores.length, revisar: revisar.length } });
      try { localStorage.setItem('crm_mapeo', JSON.stringify(Object.fromEntries(Object.entries(mapa).filter(([, v]) => v >= 0).map(([k, v]) => [k, cab[v]])))); } catch { /* sin almacenamiento */ }
      setAplicado(true);
    }
  }

  function descargarErrores() {
    if (!resumen) return;
    const csv = 'fila,id,error\n' + resumen.errores.map((e) => `${e.fila},"${e.id ?? ''}","${e.error.replace(/"/g, "'")}"`).join('\n');
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' }));
    a.download = 'errores_importacion.csv'; a.click();
  }

  const tarjetas = resumen ? [
    { k: 'Nuevos deudores', v: resumen.nuevos, s: 'Se crean con estado «Pendiente»', c: 'var(--accent)' },
    { k: 'Siguen en deuda', v: resumen.siguen, s: 'Se recalcula el monto', c: 'var(--teal)' },
    { k: 'Pasaron a vigentes', v: resumen.pasaron_vigente, s: 'Se cierran como pagados', c: 'var(--ok)' },
    { k: 'Vigentes (no deben)', v: resumen.vigentes, s: 'Se cargan para próximos vencimientos', c: 'var(--s3)' },
    { k: 'Contacto distinto', v: resumen.contacto_cambiado, s: `${resumen.conflictos} con dato ya cargado: se conserva el del CRM`, c: 'var(--faint)' },
    { k: 'Con errores', v: resumen.errores.length, s: 'No se importan', c: 'var(--crit)' },
  ] : [];

  return (
    <div className="grid2" style={{ marginTop: 8 }}>
      <section className="sec">
        <h2><span className="n">01</span>Archivo y columnas</h2>
        <p className="sub">Subí el export del sistema de registros (.xlsx o .csv). Las columnas se asignan solas; revisalas antes de seguir.</p>
        <label className="panel" style={{ display: 'block', borderStyle: 'dashed', background: 'var(--selbg)', cursor: 'pointer' }}>
          <b>{archivo || 'Elegir archivo…'}</b>
          <span className="sub2">{datos.length ? `${fmtNum(datos.length)} filas · ${cab.length} columnas` : 'Excel o CSV'}</span>
          <input type="file" accept=".xlsx,.csv,.txt" style={{ display: 'block', marginTop: 8 }} onChange={(e) => e.target.files?.[0] && leer(e.target.files[0])} />
        </label>
        {cab.length > 0 && (
          <table style={{ marginTop: 12 }}>
            <thead><tr><th>Campo del CRM</th><th>Columna del export</th></tr></thead>
            <tbody>
              {CAMPOS.map((c) => (
                <tr key={c.k}>
                  <td>{c.label}{c.req && <span style={{ color: 'var(--crit)' }}> *</span>}</td>
                  <td>
                    <select className="inp" value={mapa[c.k] ?? -1} onChange={(e) => { setMapa({ ...mapa, [c.k]: Number(e.target.value) }); setResumen(null); setAplicado(false); }}>
                      <option value={-1}>— No usar —</option>
                      {cab.map((h, i) => <option key={i} value={i}>{h || `(columna ${i + 1})`}</option>)}
                    </select>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </section>

      <section className="sec">
        <h2><span className="n">02</span>Revisar y confirmar</h2>
        <p className="sub">Primero se analiza sin tocar nada. Los datos de contacto cargados en el CRM no se pisan: solo se completan los que están vacíos.</p>
        {error && <div className="alert crit" role="alert">{error}</div>}
        {trabajando && <div className="alert" role="status">{trabajando}</div>}
        <div style={{ display: 'flex', gap: 10, margin: '12px 0', flexWrap: 'wrap' }}>
          <button className="btn" disabled={!datos.length || !!trabajando} onClick={() => procesar(false)}>Analizar cambios</button>
          <button className="btn primary" disabled={!resumen || aplicado || !!trabajando} onClick={() => procesar(true)}>Confirmar importación</button>
          {resumen && resumen.errores.length > 0 && <button className="btn ghost" onClick={descargarErrores}>Descargar errores</button>}
        </div>
        {aplicado && <div className="alert ok" role="status">Importación aplicada: {fmtNum(resumen?.filas)} filas procesadas.</div>}
        {resumen && (
          <>
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, minmax(0,1fr))', gap: 10, marginTop: 12 }}>
              {tarjetas.map((t) => (
                <div key={t.k} className="kpi" style={{ borderTop: `4px solid ${t.c}` }}>
                  <div className="k">{t.k}</div><div className="v" style={{ color: 'var(--ink)', fontSize: 24 }}>{fmtNum(t.v)}</div><div className="s">{t.s}</div>
                </div>
              ))}
            </div>
            {(resumen.revisar.length > 0 || resumen.errores.length > 0) && (
              <table style={{ marginTop: 14 }}>
                <thead><tr><th>ID ubicación</th><th>Titular / fila</th><th>Situación</th></tr></thead>
                <tbody>
                  {resumen.revisar.slice(0, 15).map((r) => <tr key={'r' + r.id}><td><span className="code">{r.id}</span></td><td>{r.titular}</td><td>{r.situacion}</td></tr>)}
                  {resumen.errores.slice(0, 15).map((e) => <tr key={'e' + e.fila}><td><span className="code">{e.id || '—'}</span></td><td>Fila {e.fila}</td><td style={{ color: 'var(--crit)' }}>{e.error}</td></tr>)}
                </tbody>
              </table>
            )}
          </>
        )}
      </section>
    </div>
  );
}
