import { supabaseServer } from '@/lib/supabase/server';
import { fmtFecha, fmtPesos, hoyISO } from '@/lib/format';
import Formularios from './Formularios';

export default async function Tarifas() {
  const sb = await supabaseServer();
  const [{ data: tramites }, { data: tarifas }] = await Promise.all([
    sb.from('tramite_tipo').select('id,nombre,duracion_meses').order('nombre'),
    sb.from('tarifa').select('id,tramite_tipo_id,monto,vigente_desde,resolucion').order('vigente_desde', { ascending: false }),
  ]);
  const hoy = hoyISO();
  return (
    <div className="grid2" style={{ gridTemplateColumns: 'minmax(0,7fr) minmax(0,4fr)' }}>
      <section className="sec">
        <h2>Tarifas por trámite</h2>
        <p className="sub">Al cargar una tarifa nueva, toda la deuda de ese trámite se recalcula desde su fecha de vigencia. Las tarifas anteriores quedan como historial.</p>
        {(tramites ?? []).map((tr) => {
          const lista = (tarifas ?? []).filter((x) => x.tramite_tipo_id === tr.id);
          const vigente = lista.find((x) => x.vigente_desde <= hoy);
          return (
            <div key={tr.id} style={{ marginBottom: 18 }}>
              <h3 style={{ fontSize: 15, margin: '14px 0 4px' }}>{tr.nombre} <span className="muted">· período de {tr.duracion_meses} meses</span></h3>
              {lista.length === 0 ? <div className="alert">Sin tarifa cargada: la deuda de este trámite figura en $ 0.</div> : (
                <table>
                  <thead><tr><th>Vigente desde</th><th className="r">Monto</th><th>Resolución</th><th></th></tr></thead>
                  <tbody>
                    {lista.map((x) => (
                      <tr key={x.id}>
                        <td>{fmtFecha(x.vigente_desde)}</td><td className="r"><b>{fmtPesos(x.monto)}</b></td><td>{x.resolucion ?? '—'}</td>
                        <td>{x.id === vigente?.id ? <span className="pill" style={{ background: 'var(--ok-soft)', color: 'var(--ok)' }}>Vigente</span> : x.vigente_desde > hoy ? <span className="pill" style={{ background: 'var(--warn-soft)', color: 'var(--warn)' }}>Futura</span> : <span className="muted">Anterior</span>}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              )}
            </div>
          );
        })}
      </section>
      <aside className="sec"><Formularios tramites={tramites ?? []} /></aside>
    </div>
  );
}
