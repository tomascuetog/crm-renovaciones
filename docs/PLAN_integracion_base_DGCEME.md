# Plan · Integración de la base DGCEME y la planilla de llamados al CRM

*Acordado el 01/12/2026. Fuentes: «Cementerios DGCEME · Base de trabajo nichos» (corte 19/11/2026) y «Llamados a deudores 2025».*

## Hallazgos que fundamentan el plan

- **Base DGCEME:** 76.561 nichos (Chacarita 61.216, Flores 15.196, Recoleta 149), un registro por nicho con ID único que incluye el cementerio (`CHA-16-2-1851`, `FLO-GPN-2-2744`, `REC-21N-4-25`). Sin columnas de gestión cargadas.
- **«Pago posterior al vencimiento» (11.610 nichos) = pagado** (confirmado): el registro no actualizó el vencimiento. No son deudores.
- **Deudores reales:** 64.951. Deuda teórica $ 32.600 M, pero el 85 % tiene más de 6 años. **Deuda cobrable 2023-2026: unos 15.300 nichos y $ 1.700 M** (12.800 contactables).
- **Tarifas:** todas las galerías pagan nicho para ataúd según la fila (Ley Arancelaria 2026, en UT). La fila 7 se cobra como la fila 6. La UT cambia cada trimestre (4T 2026: $ 984,77), por eso los pagos de 2026 aparecen con montos distintos para la misma fila.
- **Cruce con la planilla de llamados** (5.618 nichos, vencimientos 2025):
  - 772 son de galerías que la base no trae (Chacarita 1, 2, 14 y 24).
  - De los 4.846 restantes, 3.786 (78 %) siguen en la base, con DNI coincidente en el 97 % y apellido en el 99,8 %. 1.060 ya no figuran: renovaron.
  - **Efecto de la gestión:** con boleta emitida, el 65 % renovó; sin boleta, el 13 %.
  - 795 de los llamados ya estaban pagos («pago posterior»).
  - La planilla aporta 384 teléfonos y 147 mails que la base no tiene.
  - «Tel usable» de la base no es confiable: en 812 de 1.063 casos con número inválido según el llamado, figuraba como usable.
- 6.011 titulares tienen 2 o más nichos (12.847 nichos).

## 1. Modelo de datos

**Nicho (ubicación)**
- ID DGCEME como clave; cementerio, sector, galería, fila y número.
- Fallecidos (nombre, fecha y cantidad); fecha e importe del último pago según el registro.
- Situación, recalculada en cada importación:
  - Deudor
  - Por vencer
  - Al día · pago a imputar
  - Renovó
  - Para desafectar (más de N años sin pagar, a definir)
  - Sin padrón

**Titular**
- Tipo y número de documento, con su estado.
- Hasta 2 teléfonos y 2 mails, cada uno con origen (registro, llamados o CRM) y estado (sin probar, funciona o inválido). Un llamado con «número inválido» marca el teléfono.
- Marca de jubilado (descuento del 50 %), con el estado de la documentación.

**Tarifas en UT**
- Unidad Tarifaria por trimestre (valor y norma).
- Tarifas de la ley en UT por concepto, cementerio y rango de filas.
- Monto = UT × valor del trimestre vigente, redondeado a la decena según el art. 85: hacia abajo si la cifra de las unidades es 0 a 5, hacia arriba si es 6 a 9.

**Contactos y boletas**
- El contacto lleva un resultado de lista: no atiende, número inválido, sin teléfono, quiere pagar, va presencial, volver a llamar, pagó, no renueva.
- La boleta suma BUI, SICBA, vencimiento y años que cubre.

**Cortes de base**
- Cada importación de DGCEME se guarda con su fecha de corte y totales.

## 2. Cargas iniciales

1. Borrar los datos de ejemplo.
2. Cargar la UT y las tarifas desde la base DGCEME.
3. Importar la base DGCEME: primero Flores como prueba, después todo.
4. Planilla de llamados como historial:
   - 3.786 nichos que cruzan: contacto, boleta y teléfonos y mails nuevos;
   - 1.060 quedan como «Renovó»;
   - 772 quedan como «Sin padrón».
5. «PARA MAILS» completa los mails que falten.

## 3. Pantallas

- **Deudores:**
  - filtros por cementerio, galería, antigüedad, contactable y resultado;
  - vista por nicho o por titular;
  - resultado del último contacto en la tabla.
- **Ficha:** fallecidos, todos los nichos del titular, teléfonos y mails con su estado, último pago según el registro e historial completo.
- **Tablero:** deuda cobrable separada de la total, deudores contactables, % que renueva con gestión y sin gestión, pagos a imputar.
- **Importar:** base DGCEME (con vista previa) y planilla de llamados.
- **Tarifas:** UT por trimestre y tabla de la ley, con aviso de trimestre sin valor cargado.
- **Para DGCEME:** lista de pagos a imputar, descargable.
- **Listados:** para campañas de mail y de llamados.
- **Bóvedas y sepulturas («TASAS 2025»):** fase posterior, m² × UT por categoría.

## 4. Fases

| Fase | Qué | Control |
|---|---|---|
| 1 | Cambios en la base del CRM, UT y tarifas | Las tarifas dan igual que la ley |
| 2 | Importador de la base DGCEME y prueba con Flores | Revisión de 15.196 nichos en la app |
| 3 | Chacarita y Recoleta | Totales contra la hoja Resumen |
| 4 | Historial de la planilla de llamados | Revisión de fichas de punta a punta |
| 5 | Pantallas: filtros, vista por titular, tablero, listados | Uso real del equipo |
| 6 | Bóvedas y sepulturas | — |

## 5. A tener en cuenta y pendientes

- **Rendimiento:** con 76.000 nichos, la deuda se guarda precalculada y se actualiza cuando cambian la UT o la base.
- **Datos personales** de unos 57.000 vecinos (DNI, teléfono, domicilio): el acceso está limitado a la lista de usuarios. Falta confirmar internamente que pueden alojarse en Supabase (São Paulo).
- **Pendiente:** motivo de las galerías faltantes (Chacarita 1, 2, 10, 13, 14 y 24).
- **Pendiente:** años sin pago para considerar un nicho «Para desafectar».
- **Importación periódica:** DGCEME mandaría la base cada mes, con el mismo formato e ID.
