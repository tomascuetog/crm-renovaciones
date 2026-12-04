import { Suspense } from 'react';
import FiltroAuto from '@/components/FiltroAuto';
import { supabaseServer } from '@/lib/supabase/server';
import { fmtCorto, fmtNum } from '@/lib/format';

type Tab = {
  total_deuda: number; deuda_reciente: number; ubicaciones_recientes: number; total_periodos: number; total_deudores: number; ubicaciones_deudoras: number; pagados_sin_conciliar: number;
  calculado?: string; ingresos_anio: number; boletas_pagadas_anio: number; deuda_inicio_anio: number; deuda_inicio_estimada: boolean;
  por_cementerio: { nombre: string; deuda: number; ubicaciones: number }[];
  antiguedad: { orden: number; nombre: string; ubicaciones: number; deuda: number }[];
  cobrado_mes: { mes: number; monto: number }[];
  deuda_mes: { mes: number; monto: number; periodos: number }[];
  vence_mes: { mes: string; monto: number; ubicaciones: number }[];
};

const MESES = ['Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic'];
// Antigüedad: 1 a 5 años (se cobran) en verdes, y los tramos de más de 5 años en ocres que se oscurecen
const ANT_COLOR = [
  'color-mix(in srgb, var(--teal) 30%, white)', 'color-mix(in srgb, var(--teal) 50%, white)', 'color-mix(in srgb, var(--teal) 70%, white)',
  'color-mix(in srgb, var(--teal) 85%, white)', 'var(--teal)',
  'color-mix(in srgb, var(--crit) 35%, white)', 'color-mix(in srgb, var(--crit) 60%, white)', 'var(--crit)', 'color-mix(in srgb, var(--crit) 70%, black)',
];

export default async function Tablero({ searchParams }: { searchParams: Promise<{ cem?: string; tra?: string }> }) {
  const sp = await searchParams;
  const sb = await supabaseServer();
  const [{ data: cems }, { data: tras }, { data, error }, { data: aniosCob }] = await Promise.all([
    sb.from('cementerio').select('id,nombre').order('nombre'),
    sb.from('tramite_tipo').select('id,nombre').order('nombre'),
    sb.rpc('tablero', { p_cementerio: sp.cem ? Number(sp.cem) : null, p_tramite: sp.tra ? Number(sp.tra) : null }),
    sb.rpc('anios_cobrables'),
  ]);
  if (error || !data) return <div className="alert crit">No se pudo cargar el tablero: {error?.message}</div>;
  const t = data as Tab;

  const anio = new Date().getFullYear();
  const anios = (aniosCob as number | null) ?? 5;
  const mesActual = new Date().getMonth() + 1;
  const pct = t.deuda_inicio_anio > 0 ? (t.ingresos_anio / t.deuda_inicio_anio) * 100 : 0;
  const maxCem = Math.max(1, ...t.por_cementerio.map((c) => Number(c.deuda)));
  const totAnt = t.antiguedad.reduce((a, x) => a + Number(x.ubicaciones), 0) || 1;

  type Grupo = { l: string; ing: number; deu: number; ven: number; fut: boolean };
  const grupos: Grupo[] = [
    ...Array.from({ length: mesActual }, (_, i) => ({
      l: MESES[i],
      ing: Number(t.cobrado_mes.find((m) => m.mes === i + 1)?.monto ?? 0),
      deu: Number((t.deuda_mes ?? []).find((m) => m.mes === i + 1)?.monto ?? 0),
      ven: 0, fut: false,
    })),
    ...t.vence_mes.map((m) => ({
      l: MESES[Number(m.mes.slice(5)) - 1] + (m.mes.slice(0, 4) !== String(anio) ? ' ' + m.mes.slice(2, 4) : ''),
      ing: 0, deu: 0, ven: Number(m.monto), fut: true,
    })),
  ];
  const corto = (v: number) => (v >= 1e6 ? (v / 1e6).toLocaleString('es-AR', { maximumFractionDigits: 1 }) + ' M' : Math.round(v / 1000) + ' k');
  const totIng = grupos.reduce((a, g) => a + g.ing, 0);
  const totDeu = grupos.reduce((a, g) => a + g.deu, 0);
  const totVen = grupos.reduce((a, g) => a + g.ven, 0);
  const maxBar = Math.max(1, ...grupos.flatMap((g) => [g.ing, g.deu, g.ven]));

  return (
    <>
      <div className="filters">
        <Suspense>
          <FiltroAuto nombre="cem" etiqueta="Cementerio" opciones={cems ?? []} />
          <FiltroAuto nombre="tra" etiqueta="Trámite" opciones={tras ?? []} />
        </Suspense>
        <span className="muted push">Montos a tarifa vigente{t.calculado ? ` · datos de las ${new Date(t.calculado).toLocaleTimeString('es-AR', { hour: '2-digit', minute: '2-digit', timeZone: 'America/Argentina/Buenos_Aires' })} (se actualizan cada 5 minutos)` : ''}</span>
      </div>

      <section className="kpis" aria-label="Indicadores">
        <div className="kpi lead">
          <div className="k">Deuda · últimos {anios} años</div>
          <div className="v">{fmtCorto(t.deuda_reciente)}</div>
          <div className="s">{fmtNum(t.ubicaciones_recientes)} ubicaciones con hasta {anios} años de atraso</div>
          <div className="s" style={{ marginTop: 6, paddingTop: 6, borderTop: '1px solid var(--line)' }}>
            Con las de más atraso: <b>{fmtCorto(t.total_deuda)}</b> · {fmtNum(t.ubicaciones_deudoras)} ubicaciones (se cobran sus últimos {anios} años)
          </div>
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
          <p className="muted" style={{ margin: '0 0 6px', fontSize: 12.5 }}>Ubicaciones por años de atraso. De cada una se cobran solo los últimos {anios} años: el monto de cada tramo es lo cobrable.</p>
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
          <p className="sub">Por mes de {anio}: lo cobrado y la deuda que se generó (períodos que vencieron y no se pagaron). Los meses que vienen muestran lo que vence: si no se paga, pasa a ser deuda.</p>
          <div className="bars" role="img" aria-label={`Ingresos ${fmtCorto(totIng)}, deuda generada ${fmtCorto(totDeu)} y vencimientos próximos ${fmtCorto(totVen)}`}>
            {grupos.map((g, i) => (
              <div className="col" key={i}>
                {g.fut ? (
                  <>
                    <span>{corto(g.ven)}</span>
                    <div title={`${g.l}: vence ${fmtCorto(g.ven)}`} style={{ height: `${(g.ven / maxBar) * 160}px`, background: 'repeating-linear-gradient(135deg, var(--ocre) 0 5px, color-mix(in srgb, var(--ocre) 55%, transparent) 5px 9px)' }} />
                  </>
                ) : (
                  <div className="par">
                    <div title={`${g.l}: cobrado ${fmtCorto(g.ing)}`} style={{ height: `${(g.ing / maxBar) * 160}px`, background: 'var(--teal)' }} />
                    <div title={`${g.l}: deuda generada ${fmtCorto(g.deu)}`} style={{ height: `${(g.deu / maxBar) * 160}px`, background: 'var(--crit)' }} />
                  </div>
                )}
              </div>
            ))}
          </div>
          <div className="barlbl">{grupos.map((g, i) => <span key={i}>{g.l}</span>)}</div>
          <div className="lg">
            <span><i style={{ background: 'var(--teal)' }} /><b>Ingresos</b> {fmtCorto(totIng)}</span>
            <span><i style={{ background: 'var(--crit)' }} /><b>Deuda generada</b> {fmtCorto(totDeu)}</span>
            <span><i style={{ background: 'repeating-linear-gradient(135deg, var(--ocre) 0 3px, color-mix(in srgb, var(--ocre) 55%, transparent) 3px 6px)' }} /><b>Vencimientos próximos</b> {fmtCorto(totVen)}</span>
          </div>
          <p className="muted" style={{ marginTop: 6 }}>Pasá el mouse por una barra para ver el monto.</p>
        </section>
      </div>
    </>
  );
}
