# CRM Renovaciones · Cementerios

Gestión de deudores de renovaciones de trámites en cementerios: importación del export del sistema de registros, tabla editable de deudores y próximos vencimientos, ficha del titular con historial, boletas y tablero de KPIs.

**Stack:** Next.js 15 (App Router) · Supabase (Postgres, Auth, RLS, pg_cron) · Vercel.

## Puesta en marcha

### 1. Supabase (ya creado)
- Proyecto: **CRM Renovaciones Cementerios** (`feqfydklxfmzhyfbvwag`, São Paulo).
- Las migraciones de `supabase/migrations` ya están aplicadas, en orden.
- **Dar de alta usuarios:** cargar el mail en la lista de permitidos (SQL Editor):
  ```sql
  insert into public.usuario_permitido (email, nombre) values ('nombre.apellido@buenosaires.gob.ar', 'Nombre Apellido');
  ```
  La persona entra a la app, toca **«Primera vez: crear mi cuenta»** y elige su propia contraseña. Un trigger sobre `auth.users` rechaza cualquier alta cuyo mail no esté en la lista, y `registrado_en` registra cuándo se creó la cuenta.
- **Confirmación por mail desactivada:** el envío de mails que trae Supabase solo entrega a miembros de la organización, así que la cuenta queda activa al crearla. Para recuperar contraseñas por mail hay que configurar un SMTP propio (Authentication › Emails › SMTP Settings). Mientras tanto, si alguien olvida su contraseña: borrar el usuario en Authentication › Users, y que vuelva a crear su cuenta (sigue en la lista).

### 2. Vercel
1. *Add New › Project* › importar este repositorio de GitHub (framework: Next.js, se detecta solo).
2. Variables de entorno (Production y Preview):
   - `NEXT_PUBLIC_SUPABASE_URL` = `https://feqfydklxfmzhyfbvwag.supabase.co`
   - `NEXT_PUBLIC_SUPABASE_ANON_KEY` = la *publishable key* del proyecto (Supabase › Project Settings › API Keys)
3. *Deploy*.
4. En Supabase › Authentication › URL Configuration, poner como *Site URL* la URL de Vercel.

### 3. Desarrollo local
```bash
cp .env.example .env.local   # ya trae la URL y la clave pública
npm install
npm run dev
```

## Datos de ejemplo
La base trae 80 ubicaciones ficticias (ID que empieza con `D-`) para probar. Antes de importar los datos reales, correr `supabase/borrar_datos_ejemplo.sql` en el SQL Editor.

## Reglas de negocio (en la base, no en la app)
- **Deuda** = períodos vencidos × tarifa vigente hoy. Sin intereses. Si se carga una tarifa nueva, toda la deuda se recalcula (`v_ubicacion`).
- Períodos adeudados: uno por cada período iniciado desde el vencimiento (`periodos_adeudados`).
- **La boleta congela el monto** al emitirse.
- Al marcar *Contactado / Boleta emitida / Pagado* se completa la fecha de hoy (editable). Al marcar *Pagado* el estado final pasa a «Pagado»; con cualquier otro check, «Pendiente» pasa a «En gestión».
- Marcar *Boleta emitida* crea una boleta. *Pagado* la marca pagada (o crea una pagada). Desmarcar revierte.
- Todo cambio queda en `evento` (historial inmutable, con el mail de quien lo hizo).
- **Importación** (`importar_filas`): idempotente por ID de ubicación. Primero analiza sin escribir y después aplica. No pisa datos de contacto cargados en el CRM. Si una ubicación deudora llega vigente, el caso se cierra como «Pagado».
- Foto diaria de la deuda a las 03:00 (pg_cron) para el KPI «% ingresos sobre deuda».

## Próximo: web service de boletas
«Generar boleta» hoy marca la boleta como emitida y crea el registro. El número del sistema de boletas se carga a mano en la ficha. Para integrarlo: una ruta de servidor (`app/api/boletas`) que llame al WS con credenciales en variables de entorno privadas y guarde el número en `boleta.numero_externo` (`origen = 'ws'`).

## Que Supabase no se pause
En el plan gratuito, Supabase pausa el proyecto tras 7 días sin actividad. `vercel.json` programa un Vercel Cron diario (08:17 hora Argentina) que llama a `/api/latido`. Esa ruta ejecuta `public.latido()`, que actualiza una fila en la tabla `latido` (`ultimo`, `total`), así que en la base queda registrado cuándo fue el último latido.
