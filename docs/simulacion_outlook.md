# Simulación «Outlook (prueba)» como si fuera Deale (semana del 30-nov)

15 envíos/día L-J a 60 empresas ficticias. Destinatarios: solo direcciones +slug del buzón de Outlook de prueba. Panel del cliente funcionando.
Ningún dato privado en este fichero: buzón, ids de flujo y client_id van por mensaje.

## Piezas
| Pieza | Dónde | Estado |
|---|---|---|
| Esquema Microsoft (proveedor, concesión) | `supabase/pendiente/2026-11-28_05_proveedor_microsoft.sql` (rama feat/alta-microsoft-v2) | sin aplicar: «sí» |
| Textos + cliente Outlook (prueba) | `2026-11-29_12_textos_clientes_prueba.sql` + html_template de Drive | sin aplicar: «sí» |
| Config 15/día, lote aprobado, 60 ficticias | `2026-11-29_14_outlook_prueba.sql` | sin aplicar: «sí» |
| Página Conectar con botón Microsoft | rama `feat/conectar-outlook` (2 ficheros) | sin publicar: «sí» |
| Flujos n8n alta + envío Graph | `n8n/microsoft/*.json` (feat/alta-microsoft-v2) | los importa el orquestador |
| Rama Graph en la copia del flujo de Deale | `n8n/outlook_prueba_rama_graph.json` | la monta el orquestador |

## Email de bienvenida (lo envía Guillem desde gp@reunvo.com)
Paso: `select panel_token from clients where name='Outlook (prueba)';` y pegar el enlace `https://reunvo.com/bienvenida.html#t=<panel_token>`.

> **Asunto:** Bienvenido a Reunvo · un único paso para empezar
>
> Hola,
>
> Ya tiene su espacio en Reunvo. Para empezar solo falta un paso: conectar el correo desde el que saldrán sus emails.
>
> 1. Abra su enlace personal: **<enlace>**
> 2. Pulse «Conectar mi correo» y elija **Microsoft (Outlook / Microsoft 365)**.
> 3. Acepte el permiso de enviar correo en su nombre. Listo.
>
> Reunvo no puede leer su bandeja de entrada: solo enviar en su nombre, y cada envío queda en su carpeta Enviados. Desde el mismo enlace verá su panel: las empresas de la semana, las que ya se han contactado y las respuestas.
>
> Si prefiere hacerlo acompañado, responda a este email y lo hacemos juntos en dos minutos.
>
> Un saludo,
> Guillem · Reunvo

## Lista de verificación de hoy (10 pasos)
1. Guillem: «sí» a 05, 12 y 14 en el chat de la app 3. La app 3 los aplica y comprueba los hashes.
2. Guillem: en Entra, URI `https://guillepalacin1.app.n8n.cloud/webhook/auth/ms/callback` y secreto → credencial n8n «Microsoft Entra Reunvo».
3. Orquestador: importa el alta y el subflujo Graph (inactivos), pega el Id. de aplicación y activa solo el alta (webhooks).
4. Orquestador: duplica el flujo de Deale (prueba) con la rama Graph y el candado de Outlook. Inactivo. Su id va a `workflow_cliente` (14).
5. Guillem: «sí» a publicar `feat/conectar-outlook` (página Conectar con el botón Microsoft).
6. Guillem: envía el email de bienvenida al buzón de prueba. Desde ese buzón: enlace → Conectar → Microsoft → aceptar.
7. App 3: `client_tokens` del cliente con `proveedor='microsoft'`, `estado='ok'`, `access_token` nulo; checklist `reunvo_checklist_alta` sin FALTA salvo los NO APLICA.
8. Orquestador: una ejecución manual del flujo de Outlook con p_max 1 → llega 1 correo a una dirección +slug con el PDF PRUEBA; `campaigns` gana 1 fila sent; la empresa queda en sent.
9. App 3: comprobar en el panel (enlace del cliente) la contactada, la cola de 59 y que una baja (+slug) marca `unsubscribed`.
10. Si todo cuadra: programar el flujo (L-J, 15/día) y revisar a diario rebotes, bajas y avisos_guillem.
