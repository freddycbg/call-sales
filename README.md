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

Todo lead nuevo entra sin asignar y avisa solo al admin. Un teléfono repetido se rechaza y queda en sus avisos.

## Embudo

`embudo/index.html.tmpl` es la página pública del formulario. Usa su propia clave de Vault, `funnel_form`, distinta de la interna. Cualquier visitante puede leerla en la página, así que solo sirve para enviar formularios: el servidor revisa los 11 campos, limita a 20 envíos por hora y conexión, y no dice si un teléfono ya existía.

- Generar: `FORM_KEY=... OUT=carpeta VIDEO_CON=url VIDEO_SIN=url python3 embudo/build.py`. El resultado lleva la clave: no se sube a este repo.
- Rotar: cambiar `funnel_form` en Vault y volver a generar la página. La clave interna no se toca.
- `?prueba=1` marca el envío como PRUEBA. `?video=con` o `?video=sin` deja elegido el video.

## Correo al admin

Guardar en Vault una clave de Resend con el nombre `resend_key`. Sin ella el aviso queda solo dentro del CRM. La cuenta de Resend debe usar el mismo correo del admin, o tener un dominio verificado.

## Pruebas

- `npm test`: pantallas y flujo en modo de prueba, a 3 anchos.
- `sh supabase/tests/run.sh`: reglas y permisos de la base.
- `npm run test:live`: circuito completo con Postgres, PostgREST y GoTrue locales (Docker y Deno).

Los guiones y la política de reemplazos son borradores propios: deben revisarlos la agencia y un abogado. No hay cobros, verificación NIPR ni telefonía conectados.

Iconos Phosphor (MIT) y letra Source Sans 3 (OFL).

## Idiomas
El sitio sale en español; cada persona puede pasar su vista a inglés con ES/EN (barra superior, menú lateral o Perfil) y queda guardado en `profiles.lang`.
- Los textos están en `src/words.txt`, uno por línea: inglés = español. Un texto nuevo en pantalla necesita su línea ahí.
- Los datos (nombres, notas, fuentes, productos) se muestran con `dx()` en vez de `esc()`, y así nunca se traducen.
- `NODE_PATH=<node_modules con acorn y acorn-walk> node test/words.js` avisa si falta una traducción; `test/flow.js` lo revisa en pantalla y `test/prod-lang.js` en el sitio publicado.
