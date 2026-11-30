export type Fila = {
  id: string; id_externo: string; cementerio_id: number; cementerio: string;
  galeria_seccion: string | null; fila: string | null; numero: string | null; tipo: string;
  tramite_tipo_id: number; tramite: string; vencimiento: string | null; dias: number | null;
  titular_id: string | null; apellido: string | null; nombre: string | null; dni: string | null;
  email: string | null; telefono: string | null; domicilio: string | null;
  tarifa: number; periodos: number; deuda: number;
  contactado: boolean; contacto_canal: string | null; contacto_fecha: string | null;
  quiere_pagar: boolean; boleta_emitida: boolean; boleta_fecha: string | null;
  pagado: boolean; pago_fecha: string | null; estado_final: string; nota: string | null;
  contactos_n: number; ultimo_comentario: string | null;
};

export type Contacto = {
  id: number; ubicacion_id: string; fecha: string; canal: string; comentario: string | null;
  usuario_email: string | null; created_at: string;
};

export type CasoCampos = Partial<Pick<Fila,
  'contactado' | 'contacto_canal' | 'contacto_fecha' | 'quiere_pagar' | 'boleta_emitida' | 'boleta_fecha' |
  'pagado' | 'pago_fecha' | 'estado_final' | 'nota'>>;

export type TitularCampos = Partial<Pick<Fila, 'telefono' | 'email' | 'domicilio'>>;
