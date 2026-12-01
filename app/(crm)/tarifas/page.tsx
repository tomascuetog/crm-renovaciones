import { supabaseServer } from '@/lib/supabase/server';
import { fmtFecha, fmtPesos, hoyISO } from '@/lib/format';
import { FormCobrables, FormDesafectar, FormTramite, FormUT } from './Formularios';

type UT = { trimestre: string; desde: string; hasta: string; valor: number; norma: string | null };
type TL = { id: number; articulo: string; item: string; concepto: string; alcance: string; base_cobro: string; ut: number | null; aplica: string };

// Art. 85: a la decena; si las unidades son 0 a 5, hacia abajo; si son 6 a 9, hacia arriba
const art85 = (p: number) => { const t = Math.floor(p); const d = t % 10; return d <= 5 ? t - d : t - d + 10; };
const fmtUT = (n: number) => n.toLocaleString('es-AR', { minimumFractionDigits: 2, maximumFractionDigits: 2 });

const GRUPOS: { titulo: string; aplica: string[]; nota?: string }[] = [
  { titulo: 'Nichos para ataúd', aplica: ['nicho_ataud'], nota: 'Es la tarifa que usa el CRM para calcular la deuda de cada nicho según su cementerio y fila. La fila 7 se cobra como la 6.' },
  { titulo: 'Nichos para urnas y cenizas', aplica: ['nicho_urna', 'nicho_urna_varios', 'nicho_cenizas', 'nicho_urna_recoleta'] },
  { titulo: 'Bóvedas y terrenos (por m²)', aplica: ['tasa_boveda', 'terreno'], nota: 'Se van a usar en la fase de bóvedas y sepulturas: m² × UT por categoría.' },
];

function siguienteTrimestre(ult?: UT) {
  if (!ult) return { trimestre: '', desde: '', hasta: '' };
  const d = new Date(ult.hasta + 'T12:00:00'); d.setDate(d.getDate() + 1);
  const y = d.getFullYear(); const q = Math.floor(d.getMonth() / 3) + 1;
  const fin = new Date(y, q * 3, 0);
  const iso = (x: Date) => `${x.getFullYear()}-${String(x.getMonth() + 1).padStart(2, '0')}-${String(x.getDate()).padStart(2, '0')}`;
  return { trimestre: `${q}T ${y}`, desde: iso(d), hasta: iso(fin) };
}

export default async function Tarifas() {
  const sb = await supabaseServer();
  const [{ data: uts }, { data: ley }, { data: par }, { data: tramites }, { data: tarifas }, { data: parCob }] = await Promise.all([
    sb.from('unidad_tarifaria').select('trimestre,desde,hasta,valor,norma').order('desde', { ascending: false }),
    sb.from('tarifa_ley').select('id,articulo,item,concepto,alcance,base_cobro,ut,aplica').order('id'),
    sb.from('parametro').select('valor').eq('clave', 'anios_desafectar').maybeSingle(),
    sb.from('tramite_tipo').select('id,nombre,duracion_meses').order('nombre'),
    sb.from('tarifa').select('id,tramite_tipo_id,monto,vigente_desde,resolucion').order('vigente_desde', { ascending: false }),
    sb.from('parametro').select('valor').eq('clave', 'anios_cobrables').maybeSingle(),
  ]);
  const hoy = hoyISO();
  const lista = (uts ?? []) as UT[];
  const vigente = lista.find((u) => u.desde <= hoy);
  const ultima = lista[0];
  const sinProxima = ultima && ultima.hasta < new Date(Date.now() + 15 * 864e5).toISOString().slice(0, 10);
  const vencida = ultima && ultima.hasta < hoy;
  const valorUT = Number(vigente?.valor ?? 0);

  return (
    <>
      {vencida && <div className="alert crit" role="alert"><b>No hay UT cargada para el trimestre actual.</b> Las tarifas siguen calculándose con la del {ultima.trimestre}. Cargala abajo.</div>}
      {!vencida && sinProxima && <div className="alert" role="status">El {fmtFecha(ultima.hasta)} termina el {ultima.trimestre} y todavía no está cargada la UT del trimestre siguiente.</div>}

      <div className="grid2" style={{ gridTemplateColumns: 'minmax(0,7fr) minmax(0,4fr)' }}>
        <section className="sec">
          <h2><span className="n">01</span>Unidad Tarifaria</h2>
          <p className="sub">Ley 6.928 Arancelaria 2026. Las tarifas de la ley están en UT; el monto en pesos es UT × valor del trimestre, redondeado a la decena (art. 85).</p>
          <div className="kpis" style={{ gridTemplateColumns: 'minmax(0,1.3fr) minmax(0,1fr)', marginTop: 0 }}>
            <div className="kpi lead"><div className="k">UT vigente · {vigente?.trimestre ?? '—'}</div><div className="v">$ {vigente ? fmtUT(valorUT) : '—'}</div><div className="s">{vigente?.norma ?? ''} · hasta el {fmtFecha(vigente?.hasta)}</div></div>
            <div className="kpi"><div className="k">Variación contra el trimestre anterior</div>
              <div className="v">{lista.length > 1 && vigente ? (((valorUT / Number(lista[lista.indexOf(vigente) + 1]?.valor ?? valorUT)) - 1) * 100).toLocaleString('es-AR', { maximumFractionDigits: 2 }) + ' %' : '—'}</div></div>
          </div>
          <table style={{ marginTop: 12 }}>
            <thead><tr><th>Trimestre</th><th>Vigencia</th><th className="r">UT</th><th className="r">Variación</th><th>Norma</th></tr></thead>
            <tbody>
              {lista.map((u, i) => {
                const prev = lista[i + 1];
                return (
                  <tr key={u.trimestre}>
                    <td><b>{u.trimestre}</b>{u === vigente && <span className="pill" style={{ marginLeft: 8, background: 'var(--ok-soft)', color: 'var(--ok)' }}>Vigente</span>}{u.desde > hoy && <span className="pill" style={{ marginLeft: 8, background: 'var(--warn-soft)', color: 'var(--warn)' }}>Futura</span>}</td>
                    <td>{fmtFecha(u.desde)} – {fmtFecha(u.hasta)}</td>
                    <td className="r">$ {fmtUT(Number(u.valor))}</td>
                    <td className="r">{prev ? ((Number(u.valor) / Number(prev.valor) - 1) * 100).toLocaleString('es-AR', { maximumFractionDigits: 2 }) + ' %' : '—'}</td>
                    <td>{u.norma ?? '—'}</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </section>
        <aside className="sec" style={{ display: 'flex', flexDirection: 'column', gap: 16 }}>
          <FormUT sugerido={siguienteTrimestre(ultima)} />
          <FormCobrables valor={parCob?.valor ?? null} />
          <FormDesafectar valor={par?.valor ?? null} />
        </aside>
      </div>

      <section className="sec">
        <h2><span className="n">02</span>Tarifas de la ley en pesos</h2>
        <p className="sub">Con la UT vigente (${fmtUT(valorUT)}). Cuando empieza un trimestre nuevo, estos montos y la deuda de cada nicho se recalculan solos.</p>
        {GRUPOS.map((g) => {
          const filas = ((ley ?? []) as TL[]).filter((t) => g.aplica.includes(t.aplica));
          if (!filas.length) return null;
          return (
            <div key={g.titulo} style={{ marginTop: 14 }}>
              <h3 style={{ fontSize: 15, margin: '0 0 2px' }}>{g.titulo}</h3>
              {g.nota && <p className="muted" style={{ margin: '0 0 6px' }}>{g.nota}</p>}
              <table>
                <colgroup><col style={{ width: '9%' }} /><col /><col style={{ width: '15%' }} /><col style={{ width: '11%' }} /><col style={{ width: '7%' }} /><col style={{ width: '12%' }} /></colgroup>
                <thead><tr><th>Ítem</th><th>Concepto</th><th>Cementerio</th><th>Base</th><th className="r">UT</th><th className="r">$ a cobrar</th></tr></thead>
                <tbody>
                  {filas.map((t) => (
                    <tr key={t.id}>
                      <td className="muted">{t.articulo} · {t.item}</td>
                      <td>{t.concepto}</td><td>{t.alcance}</td><td className="muted">{t.base_cobro}</td>
                      <td className="r">{t.ut == null ? 'Sin cargo' : fmtUT(Number(t.ut))}</td>
                      <td className="r"><b>{t.ut == null ? '—' : fmtPesos(art85(Number(t.ut) * valorUT))}</b></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          );
        })}
      </section>

      <section className="sec">
        <details>
          <summary style={{ cursor: 'pointer', fontWeight: 700, color: 'var(--teal)' }}>Otras tarifas fijas por trámite (heredadas, se usan solo si un nicho no tiene tarifa de la ley)</summary>
          {(tramites ?? []).map((tr) => {
            const l = (tarifas ?? []).filter((x) => x.tramite_tipo_id === tr.id);
            return (
              <div key={tr.id} style={{ marginTop: 10 }}>
                <b>{tr.nombre}</b> <span className="muted">· período de {tr.duracion_meses} meses</span>
                {l.length === 0 ? <p className="muted" style={{ margin: '2px 0' }}>Sin tarifa.</p> : (
                  <table style={{ marginTop: 4 }}><tbody>
                    {l.map((x) => <tr key={x.id}><td>{fmtFecha(x.vigente_desde)}</td><td className="r">{fmtPesos(x.monto)}</td><td>{x.resolucion ?? '—'}</td></tr>)}
                  </tbody></table>
                )}
              </div>
            );
          })}
          <FormTramite tramites={tramites ?? []} />
        </details>
      </section>
    </>
  );
}
