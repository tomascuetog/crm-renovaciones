# Integración CRM Renovaciones → sistema de boletas

Cuando en el CRM se toca **Enviar boleta** (en una fila, en la ficha o para varios nichos a la vez), el CRM hace un pedido por cada nicho al sistema que genera las boletas.

## Pedido que hace el CRM

- **Método:** `POST`
- **Dirección:** la que se configure en `BOLETAS_API_URL`.
- **Encabezados:** `Content-Type: application/json` y, si se configura un token, `Authorization: Bearer <token>`. Si el sistema usa otro encabezado (por ejemplo `x-api-key`), se indica en `BOLETAS_API_HEADER`.
- **Tiempo de espera:** 15 segundos por pedido. Se mandan hasta 5 pedidos en simultáneo.
- **Cuerpo:** un nicho por pedido.

```json
{
  "fila": "2",
  "cementerio": "Chacarita",
  "galeria": "16",
  "tipo": "Nicho",
  "numero_sicba": "2216213",
  "clave_tarifa": "1.1.1.2",
  "cantidad": 3,

  "referencia": 18452,
  "ubicacion": "CHA-16-2-1851",
  "monto_estimado": 232620,
  "titular": { "apellido": "PÉREZ", "nombre": "JUAN", "dni": "12345678", "email": "jperez@mail.com", "telefono": "1155556666" }
}
```

| Campo | Qué es | De dónde sale |
|---|---|---|
| `fila` | Fila del nicho | Padrón DGCEME |
| `cementerio` | Chacarita, Flores o Recoleta | Padrón DGCEME |
| `galeria` | Galería o sección (`16`, `GPN`, `17N`) | Padrón DGCEME |
| `tipo` | Tipo de ubicación (`Nicho`) | Padrón DGCEME |
| `numero_sicba` | Último número SICBA conocido del nicho; puede venir vacío (`null`) | Boletas anteriores del nicho |
| `clave_tarifa` | Clave de la tarifa que corresponde por cementerio y fila. Por defecto es el ítem del art. 39 de la Ley Tarifaria 2026 (Ley 6.928); se puede reemplazar por el código que use el sistema de boletas | Tabla de tarifas del CRM |
| `cantidad` | Períodos (años) a cobrar: los adeudados, hasta 5; 1 para un vencimiento próximo | Cálculo del CRM |
| `referencia` | Identificador del pedido en el CRM | CRM |
| `ubicacion` | Código del nicho en el CRM | CRM |
| `monto_estimado` | Lo que calcula el CRM a la tarifa vigente; es solo de referencia | CRM |
| `titular` | Datos del titular, por si hacen falta para emitir o enviar la boleta | CRM |

Los cuatro últimos campos son adicionales: el sistema de boletas puede ignorarlos.

## Respuesta que espera el CRM

- **Éxito:** código `2xx` con un JSON que incluya, si los tiene, los datos de la boleta generada:

```json
{ "bui": "26180-00073147", "numero_sicba": "2216213", "monto": 232620, "vencimiento": "2026-12-31" }
```

El CRM también reconoce `numero` / `nro_boleta` / `boleta_id`, `importe` / `total`, `fecha_vencimiento`, y los mismos datos dentro de un objeto `boleta`, `data` o `resultado`.

Con esa respuesta el CRM carga la boleta como pendiente de pago, marca el caso como «Boleta emitida», actualiza el número SICBA del nicho y deja la fecha del envío en la columna «Envíos».

- **Error:** cualquier código distinto de `2xx`. El CRM guarda el código y el cuerpo de la respuesta, marca el envío con error y permite volver a intentarlo ese mismo día.

## Mientras no esté configurado

Si `BOLETAS_API_URL` está vacía, el CRM funciona en **modo prueba**: arma cada pedido igual, lo guarda con estado «Simulado» y no lo manda a ningún lado. Sirve para revisar qué se va a enviar antes de conectar el sistema real.

## Configuración (Vercel › Settings › Environment Variables)

| Variable | Obligatoria | Ejemplo |
|---|---|---|
| `BOLETAS_API_URL` | Sí, para enviar de verdad | `https://boletas.ejemplo.gob.ar/api/boletas` |
| `BOLETAS_API_TOKEN` | Si el sistema pide autenticación | — |
| `BOLETAS_API_HEADER` | Solo si el token no va como `Authorization: Bearer` | `x-api-key` |

Después de cargarlas hay que volver a desplegar la app (Deployments › Redeploy).
