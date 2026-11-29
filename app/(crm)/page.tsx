import { Suspense } from 'react';
import FiltroAuto from '@/components/FiltroAuto';
import { supabaseServer } from '@/lib/supabase/server';
import { fmtCorto, fmtNum } from '@/lib/format';

type Tab = {
  total_deuda: number; total_periodos: number; total_deudores: number; ubicaciones_deudoras: number; pagados_sin_conciliar: number;
  ingresos_anio: number; boletas_pagadas_anio: number; deuda_inicio_anio: number; deuda_inicio_estimada: boolean;
  por_cementerio: { nombre: string; deuda: number; ubicaciones: number }[];
  antiguedad: { orden: number; nombre: string; ubicaciones: number; deuda: number }[];
  cobrado_mes: { mes: number; monto: number }[];
  vence_mes: { mes: string; monto: number; ubicaciones: number }[];
};

const MESES = ['Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic'];
const ANT_COLOR = ['var(--s3)', 'var(--s2)', 'var(--teal)', 'var(--ink)'];

export default async function Tablero({ searchParams }: { searchParams: Promise<{ cem?: string; tra?: string }> }) {
  const sp = await searchParams;
  const sb = await supabaseServer();
  const [{ data: cems }, { data: tras }, { data, error }] = await Promise.all([
    sb.from('cementerio').select('id,nombre').order('nombre'),
    sb.from('tramite_tipo').select('id,nombre').order('nombre'),
    sb.rpc('tablero', { p_cementerio: sp.cem ? Number(sp.cem) : null, p_tramite: sp.tra ? Number(sp.tra) : null }),
  ]);
  if (error || !data) return <div className="alert crit">No se pudo cargar el tablero: {error?.message}</div>;
  const t = data as Tab;

  const anio = new Date().getFullYear();
  const mesActual = new Date().getMonth() + 1;
  const pct = t.deuda_inicio_anio > 0 ? (t.ingresos_anio / t.deuda_inicio_anio) * 100 : 0;
  const maxCem = Math.max(1, ...t.por_cementerio.map((c) => Number(c.deuda)));
  const totAnt = t.antiguedad.reduce((a, x) => a + Number(x.ubicaciones), 0) || 1;

  const barras = [
    ...Array.from({ length: mesActual }, (_, i) => ({ l: MESES[i], v: Number(t.cobrado_mes.find((m) => m.mes === i + 1)?.monto ?? 0), fut: false })),
    ...t.vence_mes.map((m) => ({ l: MESES[Number(m.mes.slice(5)) - 1] + (m.mes.slice(0, 4) !== String(anio) ? ' ' + m.mes.slice(2, 4) : ''), v: Number(m.monto), fut: true })),
  ];
  const maxBar = Math.max(1, ...barras.map((b) => b.v));

  return (
    <>
      <div className="filters">
        <Suspense>
          <FiltroAuto nombre="cem" etiqueta="Cementerio" opciones={cems ?? []} />
          <FiltroAuto nombre="tra" etiqueta="Trámite" opciones={tras ?? []} />
        </Suspense>
        <span className="muted push">Montos a tarifa vigente</span>
      </div>

      <section className="kpis" aria-label="Indicadores">
        <div className="kpi lead">
          <div className="k">Total deuda</div>
          <div className="v">{fmtCorto(t.total_deuda)}</div>
          <div className="s">{fmtNum(t.total_periodos)} períodos adeudados · {fmtNum(t.ubicaciones_deudoras)} ubicaciones</div>
        </div>
        <div className="kpi"><div className="k">Total deudores</div><div className="v">{fmtNum(t.total_deudores)}</div>
          <div className="s">{t.pagados_sin_conciliar > 0 ? `${fmtNum(t.pagados_sin_conciliar)} pagados a confirmar en el próximo export` : 'Titulares con al menos un período impago'}</div></div>
        <div className="kpi"><div className="k">Ingresos {anio}</div><div className="v">{fmtCorto(t.ingresos_anio)}</div><div className="s">{fmtNum(t.boletas_pagadas_anio)} boletas pagadas</div></div>
        <div className="kpi"><div className="k">% ingresos sobre deuda</div><div className="v warn">{pct.toLocaleString('es-AR', { maximumFractionDigits: 1 })} %</div>
          <div className="s">Ingresos {anio} ÷ deuda al inicio del año{t.deuda_inicio_estimada ? ' (estimada)' : ''}</div></div>
      </section>

      <div className="grid2">
        <section className="sec">
          <h2><span className="n">01</span>Deuda por cementerio</h2>
          <p className="sub">Monto adeudado y cantidad de ubicaciones</p>
          {t.por_cementerio.length === 0 && <div className="empty">Sin deuda para este filtro.</div>}
          {t.por_cementerio.map((c) => (
            <div className="share" key={c.nombre}>
              <span>{c.nombre}</span>
              <div className="track"><span style={{ width: `${(Number(c.deuda) / maxCem) * 100}%` }} /></div>
              <span className="amt">{fmtCorto(c.deuda)}<small>{fmtNum(c.ubicaciones)} ubicaciones</small></span>
            </div>
          ))}
          <h3 style={{ fontSize: 14, margin: '18px 0 6px' }}>Antigüedad de la deuda</h3>
          <div className="comp">
            {t.antiguedad.map((a) => <span key={a.orden} title={a.nombre} style={{ width: `${(Number(a.ubicaciones) / totAnt) * 100}%`, background: ANT_COLOR[a.orden - 1] }} />)}
          </div>
          <div className="lg">
            {t.antiguedad.map((a) => (
              <span key={a.orden}><i style={{ background: ANT_COLOR[a.orden - 1] }} /><b>{a.nombre}</b> {Math.round((Number(a.ubicaciones) / totAnt) * 100)} % · {fmtCorto(a.deuda)}</span>
            ))}
          </div>
        </section>

        <section className="sec">
          <h2><span className="n">02</span>Vencimientos e ingresos</h2>
          <p className="sub">Cobrado por mes en {anio} y lo que vence y se factura en los próximos meses (tarifa vigente)</p>
          <div className="bars">
            {barras.map((b, i) => (
              <div className="col" key={i}>
                <span>{b.v >= 1e6 ? (b.v / 1e6).toLocaleString('es-AR', { maximumFractionDigits: 1 }) + ' M' : Math.round(b.v / 1000) + ' k'}</span>
                <div style={{ height: `${(b.v / maxBar) * 160}px`, background: b.fut ? 'var(--ocre)' : 'var(--teal)' }} />
              </div>
            ))}
          </div>
          <div className="barlbl">{barras.map((b, i) => <span key={i}>{b.l}</span>)}</div>
          <div className="lg">
            <span><i style={{ background: 'var(--teal)' }} />Cobrado</span>
            <span><i style={{ background: 'var(--ocre)' }} />Vence y se factura</span>
          </div>
        </section>
      </div>
    </>
  );
}
