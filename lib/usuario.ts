// Usuarios sin mail (p. ej. «tecnologia»): Supabase identifica por mail, así que se les agrega un dominio interno
// que no recibe correos. Quien entra escribe solo su nombre de usuario.
export const DOMINIO_USUARIOS = 'crm-renovaciones.vercel.app';
export const aMail = (x: string) => {
  const v = x.trim().toLowerCase();
  return v.includes('@') ? v : `${v}@${DOMINIO_USUARIOS}`;
};
export const mostrarUsuario = (mail: string) => mail.endsWith('@' + DOMINIO_USUARIOS) ? mail.split('@')[0] : mail;
