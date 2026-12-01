// Lectura de la planilla «Llamados a deudores» (hoja de llamados y «PARA MAILS»)
export type Celda = string | number | boolean | Date | null;
export type Fila = Record<string, string>;
export type Resumen = {
  filas: number; cruzan: number; renovaron: number; sin_padron: number;
  contactos: number; contactos_ya: number; boletas: number; boletas_pagadas: number; boletas_ya: number;
  tels_nuevos: number; mails_nuevos: number; resultados: Record<string, number>;
  errores: { fila: number; id?: string; error: string }[];
};
export type ResumenMails = { filas: number; encontrados: number; mails_nuevos: number; tels_nuevos: number; titulares_con_mail_nuevo: number; errores: unknown[] };

// Encabezados de la hoja «2025» de «Llamados a deudores»
export const COLS: Record<string, string> = {
  unido: 'Unido', galeria: 'Galeria', fila: 'Fila', nicho: 'Nicho',
  fal_apellido: 'Apellido Fallecido', fal_nombre: 'Nombre Fallecido', fal_fecha: 'Fecha Fallecimiento',
  apellido: 'Apellido Arrendatario', nombre: 'Nombre Arrendatario', dni: 'DNI',
  calle: 'Calle', numero: 'Número', piso: 'Piso', dpto: 'Dpto', telefono: 'Teléfono', email: 'E-mail',
  cp: 'CP', localidad: 'Localidad', vto: 'Fecha Vto.', revision: 'REVISIÓN SOECRA', llamado: 'LLAMADOS',
  mail: 'MAIL', notif: 'NOTIF', sicba: 'SICBA', bui: 'BUI', monto: 'MONTO', vencimiento: 'VENCIMIENTO',
};
// Hoja «PARA MAILS»
export const COLS_MAILS: Record<string, string> = { unido: 'Unido', mail_sicba: 'E-mail SICBA', mail_sade: 'MAIL SADE', tel_sicba: 'Teléfono SICBA' };
export const LOTE = 250;
export const ORDEN_RES = ['Quiere pagar', 'Va presencial', 'Pagó', 'Volver a llamar', 'No atiende', 'Número inválido', 'Sin teléfono', 'No renueva', 'Otro', 'Sin resultado'];

export const norm = (s: string) => s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/\s+/g, ' ').trim();
// Fechas: las celdas de fecha llegan como Date; el resto se pasa tal cual (la base entiende d/m/aa)
export const txt = (v: Celda) => (v == null ? '' : v instanceof Date ? (isNaN(v.getTime()) ? '' : v.toISOString().slice(0, 10)) : String(v).trim());

export function mapear(crudo: Celda[][], cols: Record<string, string>, clave: string): { filas: Fila[]; faltan: string[] } | null {
  const iCab = crudo.findIndex((r) => r.some((c) => norm(txt(c)) === norm(cols[clave])));
  if (iCab < 0) return null;
  const cab = crudo[iCab].map((c) => norm(txt(c)));
  const idx: Record<string, number> = {};
  Object.entries(cols).forEach(([k, h]) => { idx[k] = cab.findIndex((c) => c === norm(h)); });
  const filas: Fila[] = [];
  for (const r of crudo.slice(iCab + 1)) {
    const f: Fila = {};
    Object.keys(cols).forEach((k) => { f[k] = idx[k] >= 0 ? txt(r[idx[k]] ?? null) : ''; });
    if (f.unido) filas.push(f);
  }
  return { filas, faltan: Object.keys(cols).filter((k) => idx[k] < 0).map((k) => cols[k]) };
}


/** Busca en las hojas del archivo la de llamados y la de «PARA MAILS». */
export function detectarHojas(hojas: Celda[][][]) {
  let principal: ReturnType<typeof mapear> = null; let paraMails: ReturnType<typeof mapear> = null;
  for (const h of hojas) {
    const esLlamados = h.slice(0, 5).some((r) => r.some((c) => norm(txt(c)) === norm('REVISIÓN SOECRA') || norm(txt(c)) === 'llamados'));
    const esMails = h.slice(0, 5).some((r) => r.some((c) => norm(txt(c)) === norm('E-mail SICBA')));
    if (esLlamados && !principal) principal = mapear(h, COLS, 'unido');
    else if (esMails && !paraMails) paraMails = mapear(h, COLS_MAILS, 'unido');
  }
  return { principal, paraMails };
}

/** Primera fecha de llamado de la planilla (para los comentarios sin fecha). */
export function primeraFecha(filas: Fila[]): string | null {
  const fs = filas.map((f) => {
    if (/^\d{4}-\d{2}-\d{2}/.test(f.llamado)) return f.llamado.slice(0, 10);
    const m = f.llamado.match(/^(\d{1,2})\/(\d{1,2})\/(\d{2}|\d{4})$/);
    return m ? `${m[3].length === 2 ? '20' + m[3] : m[3]}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}` : '';
  }).filter(Boolean).sort();
  return fs[0] ?? null;
}
