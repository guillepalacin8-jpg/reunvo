# Relevo app 4 → app 5 (10-dic-2026)

App 4 entrega por contexto (R13). Sin ids, emails ni condiciones comerciales en este fichero: el repo es público. Los ids están en Supabase y en el chat del orquestador.

## Reglas vigentes
- **SQL de escritura en producción** (proyecto `quywrltqzoyyorbsuiwc`) solo con el «sí» de Guillem escrito en el chat de la sesión que lo aplica. Un sí retransmitido por el orquestador no vale. Lo mismo para publicar o modificar flujos de n8n.
- **Nunca** Supabase_Tennium. **Nunca** `fire_trigger`.
- **R0**: no se leen respuestas de ningún cliente salvo las del M&A.
- **R11**: no tocar flujos de envío entre las 9:00 y las 10:00 (hora de Madrid).
- **R12**: nada de consultas pesadas en producción. `statement_timeout` de 5 s y LIMIT en toda consulta exploratoria. Nunca funciones por fila sobre toda `companies`.
- El target lo decide el cliente. Las zonas reservadas del M&A nunca se revelan. Nada hacia fuera sin el sí de Guillem.
- Secretos: nunca copiar valores; en el repo solo «clave expuesta, revocada».

## Hecho por app 4 (con el sí de Guillem en el chat de app 4)
| Fecha (UTC) | Sí literal de Guillem | Qué se aplicó |
|---|---|---|
| 1-dic | «si» | SQL 25 y panel admin v4 (PR #11) |
| 2-dic ~10:0x | «si» | SQL 26: `panel_token` en `reunvo_admin_v4` y botón «Abrir panel» (PR #12) |
| 2-dic ~10:00 | «dejalo como esta ya lo restablecimos» | Cupo de Outlook en 15 al día y cron de Outlook activo (no se tocó nada) |
| 9-dic ~10:40 | «si a todo» | (a) empresa DEMO 096 de la cola de Outlook → `needs_review`, 1 fila, 10:41Z; (b) lector de respuestas v2 en n8n; (c) recuperación de 90 días (7 respuestas nuevas) |

Lector de respuestas `iIAuC9e7yKkrrTGm`, versión activa `22e92be6`:
- Busca en los hilos enviados del último año y en los mensajes recibidos de los últimos 7 días, a las 08:00 y a las 16:00.
- Empareja por remitente, por dominio o por asunto de la campaña, y marca los rebotes.
- Webhook `?dias=N` para recuperar periodos más largos.
- Clasifica la rutina «Reunvo clasificar respuestas» (8:30 y 16:30).
- Auditoría de 90 días: 145 respuestas en el buzón, 138 ya registradas, 7 añadidas.

## Pendiente: qué espera el sí de Guillem (en el chat de app 5)
1. **Arreglo de client_id** (sin SQL escrito todavía; es corto).
   - Causa: el flujo «Reply Analysis 3M» (`POfnNNtQe1kybSWg`) hace upsert con `client_id: null` y merge-duplicates. Hay 167 respuestas de empresas del M&A sin `client_id` (65 desde noviembre) y el panel solo cuenta las que lo tienen. Además pisa el `client_id` de las filas del lector.
   - Propuesta:
     - a) en 3M, «Build Upsert Payload» con `client_id` = M&A;
     - b) `update email_replies r set client_id = co.assigned_client_id from companies co where co.id = r.company_id and r.client_id is null and co.assigned_client_id is not null` (167 filas);
     - c) trigger `before insert or update` en `email_replies` que rellene `client_id` desde `companies` cuando llegue nulo.
   - Sí pendiente: **ninguno dado**.
2. **SQL 27, dedup y carga de Deale.** Rama `feat/deale-import-dedup` (6fcd0bd), `supabase/pendiente/2026-12-10_27_deale_import_dedup.sql`.
   - Primero hace falta el export nuevo de SABI, que hace Guillem.
   - Paso 1, solo lectura: recuento.
   - Pasos 2 a 4, con sí: columnas de EBITDA y de descarte, descarte por NIF del universo del M&A (export del 29-nov, dueño M&A, campañas, respuestas, leads) más el mismo grupo por dominio, y el import por bloques con la función del 19 asignando a Deale.
   - Sí pendiente: **ninguno dado**.
3. **SQL 28, robustez de Outlook.** Rama `feat/outlook-piloto-robustez` (bb9dcfe), `supabase/pendiente/2026-12-10_28_outlook_piloto_robustez.sql`.
   - Contenido: tabla `supresiones` con `reunvo_suprimir` y `reunvo_suprimido`; idempotencia con `reunvo_envio_reservar` y `reunvo_envio_confirmar` y un índice único parcial (enviando, sent); `reunvo_lote_diario` sin atajos peligrosos (dominios inválidos, `email_mx_ok`, supresiones, nunca DEMO para un cliente que no es DEMO; `error` no bloquea la empresa).
   - Riesgo: `reunvo_lote_diario` es compartida con el M&A. Trae copia `[pre28]` y control de antes y después.
   - Sí pendiente: **ninguno dado**.
4. **Copia de n8n del flujo de Outlook para el cliente real.** Diseño en `docs/borradores/outlook_piloto_n8n.md` (misma rama que el 28). No se ha creado nada en n8n.
   - Sí pendiente: **ninguno dado**. Además faltan datos de Deale: buzón M365 o dominio propio, firma, dirección, web y enlace de agenda.
5. Anteriores, sin cambios:
   - fusionar `feat/clay-export-ma` y `docs/regla-consultas-pesadas`;
   - revocar la clave de OpenAI y la de PDFShift;
   - rotar el secreto de Google (en Google Cloud y n8n a la vez, fuera de 9-10);
   - tabla `email_rebotes`;
   - latidos, fase 2.

## Auditoría de Outlook (prueba de Deale)
- La cuenta gratuita de outlook.com fue suspendida el 2-dic, tras 28 envíos en 3 días. Guillem la verificó y la reconectó el mismo día. El 3-dic salieron 15 de 15.
- Del 4 al 9-dic hubo 22 errores. El lote estaba agotado y solo quedaba «DEMO Empresa 096» (sustituta, aprobada a mano, email inventado). El candado la bloqueaba con un `throw`, que tumbaba la tanda. Se arregló el 9-dic (punto (a) de la tabla).
- El 10-dic hubo 0 envíos, que es lo correcto: el lote de prueba (objetivo 60) pasó a `agotado`. Queda 1 empresa `pilot_pending` en ese lote cerrado. La prueba ha terminado.
- El cliente «Deale (prueba)» tiene un lote «2026-12» de 315 filas DEMO con inicio el 21-dic. Comprobado el 10-dic: no puede enviar (`envio_pausado`, 0 conexiones, ningún flujo).
- `track/click` responde 302 (verificado con parámetros no válidos). Falta un clic de prueba con el enlace de agenda real.
- En Outlook, el «modo borrador» no crea borradores (el token solo tiene `Mail.Send`) y aun así marca `draft_created`. Propuesta: quitar ese modo en Outlook.
- Lista completa de los 13 arreglos y su riesgo: `docs/borradores/outlook_piloto_n8n.md`.

## Piloto de Deale
- Plan: PILOTO, ya decidido.
- Decisión de Guillem (10-dic): no se usa nada del export del 29-nov, que es del M&A. Hace falta una búsqueda nueva en SABI, que hace él, y del resultado se excluye todo el universo del M&A.
- Los criterios de la cliente y el filtro exacto de SABI (campo por campo, con los CNAE) NO están aquí, porque son condiciones comerciales y el repo es público. Están en el chat del orquestador (mensajes del 10-dic, 17:11Z y la respuesta de app 4 justo después).
- Cobertura de email esperada vía Clay, por el histórico: 50 % con email, 43 % verificado, ~48 % de los hallados con el nombre del dueño. Genéricos: 6 de 1.518.
- Propuesta de lote:
  - 100 empresas;
  - 10 al día L-V la primera semana y 15 después, solo con 0 rebotes y 0 avisos;
  - agenda al 100 % o ninguna;
  - inicio realista el 8-ene;
  - buzón M365 o dominio propio, porque el outlook.com gratuito ya fue suspendido.

## Mañana (11-dic) y siguientes
- Chequeo diario: lote del M&A (50 al día L-J, 0 fuera de las 4 CCAA) y lector (respuestas nuevas, clasificadas en el día).
- La coordinación de Reunvo cambia a menudo: usar la sesión que indique el orquestador.
