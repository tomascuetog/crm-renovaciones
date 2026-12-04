# Integración CRM Renovaciones → Boleta Única

Cuando en el CRM se toca **Enviar boleta** (en una fila, en la ficha o para varios nichos a la vez), el CRM arma por cada nicho el mismo formulario que se carga a mano en Boleta Única y lo manda al sistema que genera la boleta.

## Pedido que hace el CRM

- **Método:** `POST`
- **Dirección:** la que se configure en `BOLETAS_API_URL`.
- **Encabezados:** `Content-Type: application/json` y, si se configura un token, `Authorization: Bearer <token>`. Si el sistema usa otro encabezado (por ejemplo `x-api-key`), se indica en `BOLETAS_API_HEADER`.
- **Tiempo de espera:** 15 segundos por pedido. Se mandan hasta 5 pedidos en simultáneo.
- **Cuerpo:** un nicho (una boleta) por pedido.

```json
{
  "entidad": {
    "dependencia": "DG Cementerios",
    "tramite_emisor": "2212260"
  },
  "boleta": {
    "fecha_vencimiento": "2027-01-03",
    "expediente_electronico": null
  },
  "contribuyente": {
    "tipo_persona": "Fisica",
    "tipo_documento": "DNI",
    "documento": "14604476",
    "apellido_nombre": "ANA CRISTINA VALENTINUZA",
    "correo": "analentinuz@yhahoo.com.ar",
    "direccion": "AREVALO 1758",
    "piso": "6",
    "departamento": "D",
    "localidad": "CAPITAL FEDERAL",
    "codigo_postal": "1414"
  },
  "conceptos": [
    {
      "codigo": "02.04.05",
      "descripcion": "Arrendamiento Chacarita/Flores. Nicho en Galerías: 6a. Fila por año",
      "cantidad": 2,
      "valor": 25990.00,
      "total": 51980.00,
      "detalles": [
        { "nombre": "Fila", "valor": "6" },
        { "nombre": "Cementerio", "valor": "CHACARITA" },
        { "nombre": "Galería", "valor": "18" },
        { "nombre": "Tipo", "valor": "ATAUD" },
        { "nombre": "Nicho", "valor": "27511" }
      ]
    }
  ],
  "referencia": 18452,
  "ubicacion": "CHA-18-6-27511"
}
```

| Campo del formulario | En el pedido | De dónde sale |
|---|---|---|
| Dependencia | `entidad.dependencia` | Parámetro del CRM («DG Cementerios») |
| Trámite Emisor | `entidad.tramite_emisor` | Número SICBA del nicho (el último conocido) |
| Fecha de vencimiento | `boleta.fecha_vencimiento` | Hoy + 30 días (parámetro del CRM) |
| Nro. Expediente electrónico | `boleta.expediente_electronico` | Vacío |
| Tipo Persona | `contribuyente.tipo_persona` | «Fisica» |
| Documento / CUIT | `contribuyente.tipo_documento`, `documento` | Padrón DGCEME (DN → DNI; LC, LE, CI) |
| Apellido y nombre | `contribuyente.apellido_nombre` | Padrón (nombre y apellido, máx. 150) |
| Correo electrónico | `contribuyente.correo` | Padrón o planilla (máx. 70; sin mails de relleno) |
| Dirección, Piso, Departamento, Localidad, Código postal | `contribuyente.direccion`, `piso`, `departamento`, `localidad`, `codigo_postal` | Domicilio del padrón separado en partes (máx. 100, 20, 5, 40 y 8) |
| Código del concepto | `conceptos[].codigo` | Listado de conceptos con UT (4.º trim. 2026) según cementerio y fila. Jubilados y pensionados: el código con 50 % de descuento (02.14.xx) |
| Cantidad | `conceptos[].cantidad` | Años a cobrar: los adeudados, hasta 5; 1 para un vencimiento próximo |
| Valor / Total | `conceptos[].valor`, `total` | UT del concepto × valor de la UT vigente, redondeado (art. 85); total = valor × cantidad |
| Detalles: Fila, Cementerio, Galería, Tipo, Nicho | `conceptos[].detalles` | Padrón DGCEME; Tipo «ATAUD» |

`referencia` (identificador del pedido en el CRM) y `ubicacion` (código del nicho en el CRM) son para seguimiento: el sistema puede ignorarlos o devolverlos.

**No se manda** el pedido si falta el trámite emisor (número SICBA), el código del concepto o el documento: el CRM lo marca con error «Faltan datos» para completarlo.

## Respuesta que espera el CRM

- **Éxito:** código `2xx` con un JSON que incluya, si los tiene, los datos de la boleta generada:

```json
{ "bui": "26180-00073147", "numero_sicba": "2212260", "monto": 51980, "vencimiento": "2027-01-03" }
```

El CRM también reconoce `numero` / `nro_boleta` / `boleta_id`, `importe` / `total`, `fecha_vencimiento`, y los mismos datos dentro de un objeto `boleta`, `data` o `resultado`.

Con esa respuesta el CRM carga la boleta como pendiente de pago, marca el caso como «Boleta emitida», actualiza el número SICBA del nicho y registra la fecha en la columna «Envíos».

- **Error:** cualquier código distinto de `2xx`. El CRM guarda el código y la respuesta, marca el envío con error y permite reintentarlo.

## Mientras no esté configurado

Si `BOLETAS_API_URL` está vacía, el CRM funciona en **modo prueba**: arma cada formulario igual, lo guarda y no lo manda a ningún lado (queda «Anulado — modo prueba»).

## Configuración (Vercel › Settings › Environment Variables)

| Variable | Obligatoria | Ejemplo |
|---|---|---|
| `BOLETAS_API_URL` | Sí, para enviar de verdad | `https://boletas.ejemplo.gob.ar/api/boletas` |
| `BOLETAS_API_TOKEN` | Si el sistema pide autenticación | — |
| `BOLETAS_API_HEADER` | Solo si el token no va como `Authorization: Bearer` | `x-api-key` |

Después de cargarlas hay que volver a desplegar la app (Deployments › Redeploy).

En el CRM, la dependencia y los días hasta el vencimiento son parámetros (`boleta_dependencia`, `boleta_dias_vencimiento`), y el código de concepto de cada tarifa está en la tabla de tarifas.
