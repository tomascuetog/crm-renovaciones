import Link from 'next/link';
import { Suspense } from 'react';
import FiltroAuto from '@/components/FiltroAuto';
import { supabaseServer } from '@/lib/supabase/server';
import { fmtCorto, fmtNum, fmtPesos } from '@/lib/format';

type Fila = { anio: number; mes: number; generados: number; cobrados: number; generado: number; cobrado: number; pendiente: number };
type Grupo = { clave: string; etiqueta: string; generados: number; cobrados: number; generado: number; cobrado: number; pendiente: number };

const MESES = ['Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'];

function sumar(filas: Fila[], clave: (f: Fila) => string, etiqueta: (f: Fila) => string): Grupo[] {
  const m = new Map<string, Grupo>();
  for (const f of filas) {
    const k = clave(f);
    const g = m.get(k) ?? { clave: k, etiqueta: etiqueta(f), generados: 0, cobrados: 0, generado: 0, cobrado: 0, pendiente: 0 };
    g.generados += f.generados; g.cobrados += f.cobrados;
    g.generado += Number(f.generado); g.cobrado += Number(f.cobrado); g.pendiente += Number(f.pendiente);
    m.set(k, g);
  }
  return [...m.values()].sort((a, b) => a.clave.localeCompare(b.clave));
}

const pct = (a: number, b: number) => (b > 0 ? (a / b) * 100 : 0);
const fmtPct = (v: number) => v.toLocaleString('es-AR', { maximumFractionDigits: 1 }) + ' %';

export default async function Analisis({ searchParams }: { searchParams: Promise<{ cem?: string; tra?: string; vista?: string; anio?: string }> }) {
  const sp = await searchParams;
  const sb = await supabaseServer();
  const [{ data: cems }, { data: tras }, { data, error }] = await Promise.all([
    sb.from('cementerio').select('id,nombre').order('nombre'),
    sb.from('tramite_tipo').select('id,nombre').order('nombre'),
    sb.rpc('analisis_deuda', { p_cementerio: sp.cem ? Number(sp.cem) : null, p_tramite: sp.tra ? Number(sp.tra) : null }),
  ]);
  if (error) return <div className="alert crit">No se pudo cargar el análisis: {error.message}</div>;
  const filas = (data ?? []) as Fila[];

  const vista = sp.vista === 'mes' ? 'mes' : 'anio';
  const anios = [...new Set(filas.map((f) => f.anio))].sort((a, b) => b - a);
  const anioSel = sp.anio && anios.includes(Number(sp.anio)) ? Number(sp.anio) : anios[0] ?? new Date().getFullYear();

  const grupos = vista === 'anio'
    ? sumar(filas, (f) => String(f.anio), (f) => String(f.anio))
    : Array.from({ length: 12 }, (_, i) => {
        const f = filas.find((x) => x.anio === anioSel && x.mes === i + 1);
        return { clave: String(i + 1).padStart(2, '0'), etiqueta: MESES[i], generados: f?.generados ?? 0, cobrados: f?.cobrados ?? 0,
          generado: Number(f?.generado ?? 0), cobrado: Number(f?.cobrado ?? 0), pendiente: Number(f?.pendiente ?? 0) };
      }).filter((g, i) => g.generados > 0 || (anioSel === new Date().getFullYear() ? i <= new Date().getMonth() : true));

  const tot = grupos.reduce((a, g) => ({ generado: a.generado + g.generado, cobrado: a.cobrado + g.cobrado, pendiente: a.pendiente + g.pendiente, generados: a.generados + g.generados, cobrados: a.cobrados + g.cobrados }),
    { generado: 0, cobrado: 0, pendiente: 0, generados: 0, cobrados: 0 });
  const maxG = Math.max(1, ...grupos.map((g) => g.generado));

  const qs = (extra: Record<string, string | undefined>) => {
    const p = new URLSearchParams();
    const todo = { cem: sp.cem, tra: sp.tra, vista, anio: String(anioSel), ...extra };
    Object.entries(todo).forEach(([k, v]) => { if (v) p.set(k, v); });
    return '?' + p.toString();
  };
  const ambito = vista === 'anio' ? 'todos los años' : String(anioSel);

  return (
    <>
      <div className="filters">
        <div className="seg" role="group" aria-label="Agrupar por">
          <Link href={qs({ vista: 'anio' })} aria-current={vista === 'anio' ? 'true' : undefined} className={'segl' + (vista === 'anio' ? ' on' : '')}>Por año</Link>
          <Link href={qs({ vista: 'mes' })} aria-current={vista === 'mes' ? 'true' : undefined} className={'segl' + (vista === 'mes' ? ' on' : '')}>Por mes</Link>
        </div>
        {vista === 'mes' && (
          <div className="seg" role="group" aria-label="Año">
            {anios.map((a) => <Link key={a} href={qs({ anio: String(a) })} className={'segl' + (a === anioSel ? ' on' : '')}>{a}</Link>)}
          </div>
        )}
        <Suspense>
          <FiltroAuto nombre="cem" etiqueta="Cementerio" opciones={cems ?? []} />
          <FiltroAuto nombre="tra" etiqueta="Trámite" opciones={tras ?? []} />
        </Suspense>
      </div>

      <section className="kpis" aria-label="Resumen">
        <div className="kpi lead">
          <div className="k">Deuda generada · {ambito}</div>
          <div className="v">{fmtCorto(tot.generado)}</div>
          <div className="s">{fmtNum(tot.generados)} períodos vencidos</div>
        </div>
        <div className="kpi"><div className="k">Cobrado</div><div className="v">{fmtCorto(tot.cobrado)}</div><div className="s">{fmtNum(tot.cobrados)} períodos</div></div>
        <div className="kpi"><div className="k">Pendiente</div><div className="v" style={{ color: 'var(--crit)' }}>{fmtCorto(tot.pendiente)}</div><div className="s">{fmtNum(tot.generados - tot.cobrados)} períodos</div></div>
        <div className="kpi"><div className="k">% cobrado</div><div className="v warn">{fmtPct(pct(tot.cobrado, tot.generado))}</div><div className="s">De la deuda generada en {ambito}</div></div>
      </section>

      <section className="sec">
        <h2><span className="n">01</span>Cobrado sobre lo generado, {vista === 'anio' ? 'por año' : `por mes de ${anioSel}`}</h2>
        <p className="sub">Cada período genera deuda el día que vence. La barra completa es lo que se generó en ese {vista === 'anio' ? 'año' : 'mes'}; la parte llena es lo que ya se cobró de eso, sin importar cuándo se pagó.</p>
        <div className="bars" style={{ height: 210 }}>
          {grupos.map((g) => (
            <div className="col" key={g.clave} title={`${g.etiqueta}: generado ${fmtPesos(g.generado)} · cobrado ${fmtPesos(g.cobrado)} (${fmtPct(pct(g.cobrado, g.generado))})`}>
              <span>{g.generado > 0 ? fmtPct(pct(g.cobrado, g.generado)) : ''}</span>
              <div className="pila" style={{ height: `${(g.generado / maxG) * 170}px` }}>
                <div style={{ flex: g.pendiente, background: 'var(--crit-soft)', boxShadow: 'inset 0 0 0 1px var(--crit)' }} />
                <div style={{ flex: g.cobrado, background: 'var(--teal)' }} />
              </div>
            </div>
          ))}
        </div>
        <div className="barlbl">{grupos.map((g) => <span key={g.clave}>{vista === 'anio' ? g.etiqueta : g.etiqueta.slice(0, 3)}</span>)}</div>
        <div className="lg">
          <span><i style={{ background: 'var(--teal)' }} /><b>Cobrado</b></span>
          <span><i style={{ background: 'var(--crit-soft)', boxShadow: 'inset 0 0 0 1px var(--crit)' }} /><b>Pendiente</b></span>
          <span>El porcentaje arriba de cada barra es lo cobrado sobre lo generado.</span>
        </div>
      </section>

      <section className="sec">
        <h2><span className="n">02</span>Detalle</h2>
        <table style={{ marginTop: 8 }}>
          <thead>
            <tr><th>{vista === 'anio' ? 'Año' : 'Mes'}</th><th className="r">Períodos</th><th className="r">Deuda generada</th><th className="r">Cobrado</th><th className="r">Pendiente</th><th style={{ width: '24%' }}>% cobrado</th></tr>
          </thead>
          <tbody>
            {grupos.map((g) => (
              <tr key={g.clave}>
                <td>{vista === 'anio' ? <Link href={qs({ vista: 'mes', anio: g.clave })}><b>{g.etiqueta}</b></Link> : g.etiqueta}</td>
                <td className="r">{fmtNum(g.cobrados)} / {fmtNum(g.generados)}</td>
                <td className="r">{fmtPesos(g.generado)}</td>
                <td className="r">{fmtPesos(g.cobrado)}</td>
                <td className="r" style={{ color: g.pendiente > 0 ? 'var(--crit)' : undefined }}>{fmtPesos(g.pendiente)}</td>
                <td>
                  <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                    <div className="track" style={{ flex: 1 }}><span style={{ width: `${pct(g.cobrado, g.generado)}%`, background: 'var(--teal)' }} /></div>
                    <span style={{ minWidth: 52, textAlign: 'right' }}>{g.generado > 0 ? fmtPct(pct(g.cobrado, g.generado)) : '—'}</span>
                  </div>
                </td>
              </tr>
            ))}
          </tbody>
          <tfoot>
            <tr style={{ fontWeight: 700 }}>
              <td style={{ borderTop: '2px solid var(--ink)' }}>Total</td>
              <td className="r" style={{ borderTop: '2px solid var(--ink)' }}>{fmtNum(tot.cobrados)} / {fmtNum(tot.generados)}</td>
              <td className="r" style={{ borderTop: '2px solid var(--ink)' }}>{fmtPesos(tot.generado)}</td>
              <td className="r" style={{ borderTop: '2px solid var(--ink)' }}>{fmtPesos(tot.cobrado)}</td>
              <td className="r" style={{ borderTop: '2px solid var(--ink)', color: 'var(--crit)' }}>{fmtPesos(tot.pendiente)}</td>
              <td style={{ borderTop: '2px solid var(--ink)' }}>{fmtPct(pct(tot.cobrado, tot.generado))}</td>
            </tr>
          </tfoot>
        </table>
        {vista === 'anio' && <p className="muted" style={{ marginTop: 6 }}>Tocá un año para verlo por mes.</p>}
        <p className="muted" style={{ marginTop: 10 }}>
          Cómo se calcula: lo pendiente se valúa a la tarifa vigente; lo cobrado, por lo que efectivamente se pagó. Cuenta como cobrado lo pagado con boletas del CRM,
          lo marcado «Pagado» aunque el export todavía no lo refleje, y lo que el export trae renovado por otro canal. Los cobros anteriores a la puesta en marcha del CRM no están registrados.
        </p>
      </section>
    </>
  );
}
