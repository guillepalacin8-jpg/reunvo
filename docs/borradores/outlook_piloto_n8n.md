# Piloto Outlook real: cambios de n8n (BORRADOR, sin aplicar ni publicar)

Base: auditoría del 10-dic de la prueba de Outlook. Flujo `Reunvo Outbound - Outlook (prueba)` y subflujo `Reunvo Microsoft Enviar (subflujo)`.
El plan es crear una COPIA nueva del flujo para el cliente real y dejar la de prueba desactivada. No se toca el flujo del M&A.
Requiere aplicar antes el SQL 28 (`supabase/pendiente/2026-12-10_28_outlook_piloto_robustez.sql`). Nada de esto se aplica sin el sí de Guillem.

## Causa raíz de los 22 errores (4, 7, 8 y 9-dic)
El lote de prueba estaba agotado desde el 4-dic. Solo quedaba «DEMO Empresa 096», sustituta de la 01, aprobada a mano el 2-dic, con `email_verified=true` y un email inventado. El candado la rechazaba con un `throw`, que tumbaba toda la ejecución, y como seguía `pilot_pending` volvía a salir la primera en cada tanda. Se arregló el 9-dic, con el sí de Guillem, pasándola a `needs_review`.

## Cambios, por orden

1. **Idempotencia** (con SQL 28). Nuevo nodo `Reservar envío` (RPC `reunvo_envio_reservar`) justo antes del subflujo. Si devuelve null, la fila se salta. Después del subflujo, `Confirmar envío` (RPC `reunvo_envio_confirmar`, ok o error). Se quitan `Insertar en Campaigns1`, `Verificar Insert Campaign` y `Marcar Como Procesada1`, porque los sustituye la confirmación. El nodo del subflujo pasa a `onError: continueErrorOutput`, y su salida de error va a `Confirmar envío (error)`. Una fila que queda en `enviando` (caída de n8n a mitad) no se reintenta nunca sola: aparece en la salud del panel.
2. **Una fila mala no tumba la tanda.** `Extraer Empresa`, `Validar y Construir HTML`, `Generar Email` y `Candado` dejan de lanzar `throw` y devuelven `{ json: { _saltar: true, motivo } }`. Un nodo `¿Saltar?` manda esas filas a `Registrar salto` (RPC `reunvo_envio_confirmar` con `p_ok=false` o, si no hubo reserva, un `PATCH companies` con `notes`) y sigue con las demás.
3. **Lote diario** (en SQL 28): `envio_aprobado` ya no salta la validación del correo (dominios .invalid/.test/example, `email_mx_ok`, supresiones). Un cliente que no es DEMO nunca recibe filas DEMO.
4. **Quitar lo atado a la prueba.**
   - `Configuracion Base1.client_id` = id del cliente real.
   - En `clients` del cliente real: `email_asunto` sin `[PRUEBA]`, `email_cuerpo` sin el aviso rojo, `adjunto_prefijo` sin `PRUEBA_`, y firma, cargo, dirección y web reales de Deale (las da Carlota).
   - Descripción del flujo sin «INACTIVO».
   - Candado nuevo:
     ```js
     const CLIENTE = '<id_cliente_Deale_real>', REMITENTE = '<buzon_real_deale>';
     const MALOS = /(^|\.)(invalid|test|example|localhost)$|^example\./;
     if (config.client_id !== CLIENTE) return saltar('candado_cliente');
     if (String(tok.proveedor) !== 'microsoft' || String(tok.gmail_email).toLowerCase() !== REMITENTE) return saltar('candado_remitente');
     if (!duenoOk) return saltar('candado_duenio');
     const dom = to.split('@')[1] || '';
     if (!/^[^@\s]+@[^@\s]+\.[a-z]{2,}$/.test(to) || MALOS.test(dom)) return saltar('candado_destino');
     ```
5. **Saludo.** Con `gender_prefix` nulo hoy sale «Apreciado Sr./Sra. Pérez». Debe salir «Apreciado/a» + nombre de pila y apellido; el tratamiento «Sr.»/«Sra.» solo cuando el prefijo está informado. Nombre de empresa normalizado: se quitan «S.L.», «SL.», «S.A.», «SLU» y comas sobrantes al final, y se pasa a mayúscula inicial sin tocar siglas:
   ```js
   const pref = data.gender_prefix;
   const saludo = pref && last_name ? `${pref === 'Sra.' ? 'Apreciada' : 'Apreciado'} ${pref} ${last_name}`
                : last_name ? `Apreciado/a ${first_name} ${last_name}` : 'Apreciado/a';
   const empresa = String(data.company_name || '').replace(/[,\s]*\b(S\.?\s?L\.?U?|S\.?\s?A\.?U?|S\.?\s?L\.?L\.?)\.?\s*$/i, '').trim();
   ```
6. **Bajas y rebotes.** Pie con enlace de baja (ya existe `track/unsub` en `Reunvo Tracking`), más cabeceras `List-Unsubscribe` y `List-Unsubscribe-Post` en el mensaje de Graph (`internetMessageHeaders`). `reunvo_track_evento('unsub')` debe insertar también en `supresiones` (1 línea en SQL 28 bis). Vía para Deale: un formulario «Bajas y rebotes» en su panel que llama a `reunvo_suprimir`. Nosotros no leemos sus respuestas (R0).
7. **Reparto en la ventana.** Cron `*/10 9-11 * * 1-5` y `p_max = 1` en `Llamar RPC Lote Diario`: 18 huecos de 9:00 a 11:50 para un cupo de 15, un correo cada 10 minutos en vez de ráfagas de 5.
8. **Reintentos con backoff** (solo después de 1). En el subflujo, `Enviar_Graph`: con 429 o 5xx, esperar `Retry-After` (o 30 s, 60 s, 120 s) y reintentar como mucho 3 veces. Con 4xx (400, 403 suspensión) no se reintenta. Implementado como bucle en un nodo Code con `this.helpers.httpRequest`.
9. **PDF después del candado.** El orden pasa a ser: Extraer → Validar → Comprobar dueño → Leer token → Candado → Reservar → PDF → Email → Enviar → Confirmar. PDFShift solo se paga en filas que de verdad van a salir.
10. **Retención de ejecuciones.** En los ajustes de ambos flujos: `saveDataErrorExecution = all`, `saveDataSuccessExecution = all` y `saveManualExecutions = true`. La antigüedad máxima la fija el plan de n8n Cloud: si hace falta más, lo cambia Guillem en n8n (Settings, Executions) o se guarda un resumen por tanda en `latidos`.
11. **Lote «2026-12» de «Deale (prueba)»**, 315 empresas DEMO, inicio el 21-dic. Comprobado el 10-dic: `envio_pausado = true`, 0 conexiones de correo y ningún flujo asignado. No puede salir nada. Propuesta: pasar el lote a `cancelado` o borrar el cliente de prueba (sí de Guillem).
12. **Enlace de agenda.** `track/click` funciona: con parámetros no válidos responde 302 a reunvo.com (comprobado el 10-dic). Con una empresa real redirige al `booking_url` del cliente dueño. Antes de activarlo: 1 clic de prueba con una empresa de prueba y el `booking_url` real de Deale. Sin A/B: se quita `parseInt(hexA,16) < 8`, enlace al 100 % si hay `booking_url` y nada si no lo hay.
13. **Modo borrador en Outlook.** Hoy no crea ningún borrador en Outlook: `Llamar Gmail API1` no hace nada y aun así marca `draft_created` en campaigns y en la empresa. Es una simulación con nombre engañoso. El token solo tiene el permiso `Mail.Send`; crear borradores exigiría `Mail.ReadWrite` y que el cliente vuelva a dar el consentimiento. Propuesta: en Outlook solo hay modo `envio`, y la revisión previa se hace con la aprobación manual (`envio_aprobado`) en el panel. El modo «borrador» de Outlook se elimina para que no marque empresas como contactadas sin haberlo sido.
