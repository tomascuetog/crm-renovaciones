export const fmtPesos = (n: number | null | undefined) =>
  '$ ' + Math.round(Number(n ?? 0)).toLocaleString('es-AR');

/** $ 1.284,6 M para montos grandes */
export const fmtCorto = (n: number | null | undefined) => {
  const v = Number(n ?? 0);
  if (Math.abs(v) >= 1e6) return '$ ' + (v / 1e6).toLocaleString('es-AR', { maximumFractionDigits: 1, minimumFractionDigits: 1 }) + ' M';
  return fmtPesos(v);
};

export const fmtNum = (n: number | null | undefined) => Number(n ?? 0).toLocaleString('es-AR');

/** '2026-11-29' → '29/11/2026' */
export const fmtFecha = (iso: string | null | undefined) => (iso ? iso.slice(0, 10).split('-').reverse().join('/') : '—');

export const hoyISO = () => {
  const d = new Date();
  const off = d.getTimezoneOffset();
  return new Date(d.getTime() - off * 60000).toISOString().slice(0, 10);
};

/** Suma años a una fecha ISO */
export const sumarAnios = (iso: string, n: number) => {
  const [y, m, d] = iso.split('-').map(Number);
  return `${y + n}-${String(m).padStart(2, '0')}-${String(d).padStart(2, '0')}`;
};

export const ESTADOS = ['Pendiente', 'En gestión', 'Pagado', 'No ubicable', 'No renueva'] as const;
export const CANALES = ['Teléfono', 'WhatsApp', 'Mail', 'Presencial', 'Carta'] as const;

export const colorEstado: Record<string, [string, string]> = {
  'Pendiente': ['var(--track)', 'var(--ink2)'],
  'En gestión': ['var(--warn-soft)', 'var(--warn)'],
  'Pagado': ['var(--ok-soft)', 'var(--ok)'],
  'No ubicable': ['var(--crit-soft)', 'var(--crit)'],
  'No renueva': ['var(--crit-soft)', 'var(--crit)'],
};

/** «Generar boleta» queda deshabilitado hasta integrar el web service del sistema de boletas. */
export const BOLETA_HABILITADA = false;
export const BOLETA_AVISO = 'Disponible cuando se integre el sistema de boletas. Por ahora, marcá «Boleta emitida» a mano.';
