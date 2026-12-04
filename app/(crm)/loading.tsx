// Se muestra al instante al cambiar de pestaña, mientras el servidor arma la página
export default function Cargando() {
  return (
    <div aria-busy="true" aria-live="polite" style={{ marginTop: 18 }}>
      <div className="kpis">
        {[0, 1, 2, 3].map((i) => <div key={i} className="kpi esqueleto" style={{ height: 96 }} />)}
      </div>
      <div className="grid2">
        <div className="sec esqueleto" style={{ height: 260 }} />
        <div className="sec esqueleto" style={{ height: 260 }} />
      </div>
      <span className="muted" style={{ fontSize: 13 }}>Cargando…</span>
    </div>
  );
}
