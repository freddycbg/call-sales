# $10K Month Leads

CRM de ventas telefónicas con la tienda y el panel de $10K Month.

- Sin base de datos conectada funciona en modo de prueba: empieza vacío y no guarda nada al recargar.
- Con `SUPABASE_URL` y `SUPABASE_KEY` (la clave **publishable**, nunca la secreta) pide login y guarda en Supabase.

## Carpetas

- `src/`: estructura, estilos, tienda (`app.js`) y CRM (`crm.js`). `build.py` lo une todo en `index.html`.
- `supabase/migrations/`: tablas, permisos y reglas. `supabase/functions/`: entrada de leads y creación de agentes.
- `docs/` y `docs-src/`: los 26 documentos de Important Resources (`npm run docs`).

## Puesta en marcha

1. Aplicar `supabase/migrations/` y desplegar las dos funciones. Las dos van sin verificación de JWT porque comprueban el acceso ellas mismas. La clave del webhook se guarda en Supabase Vault con el nombre `lead_webhook`.
2. El registro público está cerrado por la base: solo entra un correo que el admin autoriza. Conviene desactivarlo también en Authentication.
3. Ejecutar `supabase/first-admin.sql` con el correo del administrador y crear ese usuario en Authentication > Users. Poner el enlace de la página en Authentication > URL Configuration, para que funcione «Olvidé mi contraseña».
4. Conectar el repo en Netlify con las dos variables. `netlify.toml` hace el resto.

## Webhook

`POST https://<proyecto>.supabase.co/functions/v1/lead-webhook` con la cabecera `x-webhook-secret` y un JSON:

`{"name":"","phone":"","email":"","city":"","state":"","zip":"","language":"","legal_status":"yes","created_time":"","source":""}`

201 = nuevo, 200 = duplicado, 422 = teléfono inválido, 401 = secreto incorrecto. Con `"test": true` queda marcado como PRUEBA y se puede borrar desde Agency.

## Pruebas

- `npm test`: pantallas y flujo en modo de prueba, a 3 anchos.
- `sh supabase/tests/run.sh`: reglas y permisos de la base.
- `npm run test:live`: circuito completo con Postgres, PostgREST y GoTrue locales (Docker y Deno).

Los guiones y la política de reemplazos son borradores propios: deben revisarlos la agencia y un abogado. No hay cobros, verificación NIPR ni telefonía conectados.

Iconos Phosphor (MIT) y letra Source Sans 3 (OFL).
