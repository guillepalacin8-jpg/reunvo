# Flujos n8n de Microsoft (diseño, sin montar)

Contrato: `n8n/microsoft/graph.js`. Montar **inactivos**. Nada de esto toca el flujo vivo de M&A.

## URI de redirección para Entra (Web)
`https://guillepalacin1.app.n8n.cloud/webhook/auth/ms/callback`
Inicio (enlace que da el panel o el email de bienvenida): `https://guillepalacin1.app.n8n.cloud/webhook/auth/ms/start?t=<panel_token>`
Rutas propias (`auth/ms/...`): el flujo de Gmail (`auth/start`, `auth/callback`) no se toca.

## 1. `flujo_alta_microsoft.json` · «Reunvo OAuth Microsoft»
- Start: panel_token → `clients` → `oauth_states` (la misma tabla y el mismo patrón que Gmail: código de 64 hex, 10 min, un solo uso) → redirección a `login.microsoftonline.com/common` con `state` = ese código, `prompt=select_account`.
- Callback: valida `code`, `state` (regex) y que no venga `error` → consume el state (DELETE … returning, no caducado) → canjea el code → email del id_token → upsert en `client_tokens` con `proveedor='microsoft'`, `estado='ok'`, `refresh_token`, `gmail_email`, **`access_token` y `token_expiry` nulos** → `conectado.html`.
- `token_expiry` nulo hace que «Reunvo Token Refresh» (Google) no lo toque nunca: filtra con `token_expiry=lt.…`.
- Hay que pegar el Id. de aplicación de Entra en `Build_Auth_URL` (no es secreto).

## 2. `flujo_envio_microsoft.json` · «Reunvo Microsoft Enviar (subflujo)»
Entrada: `client_id, to, subject, html, pdf_base64, filename`. Pasos:
1. `reunvo_token_lease`;
2. se lee el `refresh_token` dentro de la concesión;
3. refresco;
4. se guarda el refresh_token rotado **antes** de enviar;
5. se suelta la concesión;
6. `POST /me/sendMail` con el PDF adjunto y `saveToSentItems`; se espera un 202.

Con `invalid_grant`, `interaction_required` o `consent_required`, `reunvo_token_estado(…,'caducada')` y error.
Devuelve `{ok:true, id:null}`: con Graph no hay id de mensaje y `campaigns.gmail_draft_id` queda nulo.

## 3. Cambio en el flujo de prueba (copia tipo Deale para Outlook)
- `Leer Token OAuth1`: añadir `proveedor` al select.
- El candado de prueba: remitente = la cuenta de Outlook de prueba; destinatarios = solo `+slug`.
- Tras `¿Modo Envio?1` (rama envío): IF `proveedor = 'microsoft'` → Execute Workflow (subflujo 2) con los 6 campos (html = cuerpo + píxel, el PDF de `Construir MIME`) → `Parsear Respuesta`. Si no → Gmail, como hoy.
- `Comprobar Dueño (RPC)` y `Verificar Insert Campaign` igual que en Deale.

## Requisitos antes de probar
1. **SQL 05** (rama `feat/alta-microsoft-v2`): columnas `proveedor`/`estado`/`refresh_lease_until` y funciones `reunvo_token_lease/soltar/estado`. Necesita el «sí» de Guillem. Las filas de Google existentes quedan con `proveedor='google'` por defecto.
2. Los flujos de Gmail deben leer `client_tokens` con `proveedor=eq.google` (Token Refresh, Outbound). Con token_expiry nulo el refresco ya no toca las de Microsoft, pero el Outbound sí leería la fila.
3. Entra: app multiinquilino con cuentas personales, la URI de arriba, permisos `Mail.Send openid email offline_access`. El secreto va solo a la credencial de n8n.
4. Credencial n8n «Microsoft Entra Reunvo» de tipo **Custom Auth**: `{"body":{"client_id":"<id>","client_secret":"<secreto>"}}`.
   Plan B si Custom Auth no se fusiona con un cuerpo form-urlencoded: cambiar el cuerpo a «Raw» con `Content-Type: application/x-www-form-urlencoded` y meter el secreto con una credencial de tipo Header no sirve (el token endpoint lo quiere en el cuerpo). Alternativa válida: `client_secret` en la credencial y el nodo con «Generic Credential» → Custom Auth con `qs` no (Entra lo rechaza en la query). Si falla, avisar: se resuelve con un subflujo que lea el secreto de las credenciales.
5. Un cliente de prueba (is_test) «Outlook (prueba)» con su fila en `workflow_cliente`: escritura en producción, necesita el «sí».

## Límites de Microsoft
Unos 30 mensajes por minuto y buzón, y un tope diario. Las cuentas personales nuevas de outlook.com tienen límites más bajos y filtros más duros: para la prueba, tandas de 3 y pocas al día.
