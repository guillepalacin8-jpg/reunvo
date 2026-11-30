# Prueba de aceptación antes del alta de un cliente con Outlook (semana 1–4 dic)

Cliente de prueba: «Outlook (prueba)», con nombre comercial y firma de prueba, envío por Microsoft Graph. Las aprobaciones se prueban con el cliente de prueba de flujo_v2 «Deale (prueba)».

Reglas que se aplican: R0–R11 (`docs/REGLAS_PUESTA_EN_MARCHA.md`). Cada caso se da por bueno solo con el **dato final comprobado**, nunca por un estado verde (R1).

**Notación**
- SQL = SELECT en producción.
- n8n = ejecución del flujo o del subflujo.
- PW = navegador (Playwright) sobre reunvo.com.
- G = lo comprueba Guillem a mano en el buzón de prueba (R0: Reunvo no lee buzones de clientes; este es nuestro buzón de prueba).

Ninguna prueba escribe en producción sin el «sí» de Guillem. Las que lo necesitan llevan **[sí]**.

## A. Alta y conexión

| # | Caso | Esperado | Dato final |
|---|---|---|---|
| A1 | Abrir la bienvenida con el token | Nombre y firma del cliente, botón «Conectar mi correo»; 0 errores de consola | PW: texto y consola |
| A2 | Token inválido en bienvenida, conectar y panel | Página «enlace no válido»; ningún dato | PW |
| A3 | Conectar Microsoft **[sí]** (G hace el consentimiento con el buzón de prueba) | Vuelve a conectado.html, con el token propagado al panel | SQL: `client_tokens` proveedor=microsoft, estado=ok, refresh_token no nulo, `oauth_estados` usado_at no nulo |
| A4 | Reconectar con otra cuenta de Gmail como Microsoft | Rechazo o aviso; el remitente no cambia sin querer | SQL: gmail_email igual que antes |
| A5 | Email de bienvenida (n8n manual, a buzón de prueba) **[sí]** | Texto corto, sin promesas de respuestas (R0), enlace con token correcto | G: correo recibido; PW: el enlace abre la bienvenida |

## B. Panel

| # | Caso | Esperado | Dato final |
|---|---|---|---|
| B1 | Carga | < 3 s; nombre comercial arriba; 0 errores | PW: tiempos de `client_panel` |
| B2 | KPIs | «Contactadas», «En su lista» y «Dossiers» = los mismos números por SQL | SQL frente a PW: contactadas = empresas distintas en campaigns del cliente |
| B3 | Móvil (iPhone 13) | Sin scroll horizontal en ninguna sección | PW: scrollWidth = innerWidth |
| B4 | Textos | Ninguna mención a exclusividad, reserva, perímetro ni lectura de respuestas (R0) | PW: búsqueda de texto |
| B5 | Aislamiento | El token de un cliente no ve datos de otro; sin ids internos visibles | PW con dos tokens; SQL |
| B6 | Correo conectado | «Correo conectado (Microsoft)» con la cuenta; botón Reconectar a la URL de Microsoft | PW |
| B7 | Dossier | Pedir info → fila en dossier_requests y aviso a Guillem; con PDF, «Descargar PDF» descarga un PDF válido | SQL + PW **[sí]** |

## C. Lista: aprobación y quitar (con «Deale (prueba)», flujo_v2)

| # | Caso | Esperado | Dato final |
|---|---|---|---|
| C1 | Quitar 10 seguidas, con doble clic y dos pestañas **[sí]** | Cada quitada sale y entra otra en < 1 s. Ninguna repetida, de otro dueño, contactada ni de zona reservada | SQL: excluidas +10, cola = cupo, 0 duplicados por NIF/dominio, 0 con otro dueño vigente |
| C2 | Agotar el reemplazo | Aviso «Faltan N»; fila en reposicion_requests | SQL |
| C3 | Aprobar todas **[sí]** | Estado guille; **inicio_envio sin cambio** (SQL 22); Quitar bloqueado | SQL: inicio_envio = antes; adelantado = false |
| C4 | Deshacer | Vuelve a cliente con las mismas fechas | SQL |
| C5 | Fecha límite sin aprobar | Aprobación automática ese día, sin enviar antes de inicio_envio | SQL al día siguiente del límite |

## D. Envíos (Outlook (prueba), reales al buzón de prueba)

| # | Caso | Esperado | Dato final |
|---|---|---|---|
| D1 | Días: martes 1 a viernes 4 | Envía L-V; sábado y domingo, 0 | SQL: campaigns por día |
| D2 | Volumen | Exactamente 15 por día hábil (cupo), nunca más | SQL: count por día = 15 |
| D3 | Ventana y tandas | Todas las tandas de 9:00 a 9:50; 0 «refresco_ocupado»; una subejecución por empresa | n8n: estado de cada tanda y subflujo |
| D4 | Candado | Solo salen a destinatarios permitidos; una empresa bloqueada no tumba las demás | n8n + SQL: la bloqueada sigue pilot_pending y sin fila en campaigns |
| D5 | Personalización | Asunto con su empresa; saludo con su apellido y género; 0 llaves `{{` sin rellenar; firma correcta | SQL: email_subject y email_body_preview de cada fila; G: 3 correos al azar |
| D6 | PDF | Adjunto «prefijo + empresa.pdf», con las 5 variables de su empresa | G: abrir 3 PDF; n8n: tamaño del adjunto > 0 |
| D7 | Sin duplicados | 0 empresas con 2 filas del mismo cliente; toda fila sent tiene empresa sent y viceversa | SQL |
| D8 | Envío fallido | Si Graph no devuelve 202: sin fila en campaigns y la empresa vuelve a la cola, no queda «sent» | n8n (error) + SQL. Si no ocurre solo, prueba controlada **[sí]** con un destinatario inválido permitido por el candado |
| D9 | sent_at | Relleno en cada envío (trigger del 18) | SQL: 0 sent con sent_at nulo |
| D10 | Agenda | Sin booking_url: ningún correo lleva enlace. Con él, todos (sin A/B) | SQL: preview |

## E. Token de Microsoft

| # | Caso | Esperado | Dato final |
|---|---|---|---|
| E1 | Refresco en cada tanda | refresh_token rotado; estado ok; concesión soltada | SQL: updated_at de client_tokens; refresh_lease_until nulo tras la tanda |
| E2 | Token caducado (prueba controlada **[sí]**: refresh inválido en una copia o con el cliente de prueba y reconexión después) | Estado caducada; el panel muestra «Conexión del correo caducada (Microsoft)»; 0 envíos; alerta a Guillem | SQL + PW + n8n |
| E3 | Reconectar tras caducar | Estado ok; al día siguiente se envía con normalidad | SQL |

## F. Dueño único y zonas

| # | Caso | Esperado | Dato final |
|---|---|---|---|
| F1 | Cada enviada era del cliente | `reunvo_puede_enviar` = true para todas | SQL: 0 envíos a empresas con otro dueño vigente |
| F2 | Zonas reservadas | 0 empresas de la zona reservada de otro cliente en su lista ni en sus envíos | SQL |
| F3 | Plazo del dueño | Tras el primer envío, asignada_hasta = envío + 12 meses | SQL |

## G. Vigilancia (R6, R7)

| # | Caso | Esperado | Dato final |
|---|---|---|---|
| G1 | Fallo de tanda | Una tanda fallida llega como alerta o sale en el chequeo diario | n8n: flujo de error configurado, o chequeo diario |
| G2 | Silencio | Un día hábil con 0 envíos se detecta ese mismo día | Chequeo diario |

## Calendario

- **Lun 30:** guion y casos de lectura (A1, A2, B1–B6, D5, D7, D9, F1–F3).
- **Mar 1 – jue 3**, tras la tanda de 9:00: D1–D10, E1, G1–G2. Informe diario de 5 líneas.
- **Casos que necesitan el «sí»:** A3–A5, B7, C1–C5, D8, E2–E3, en un día de la semana que elija Guillem, fuera de 9:00–10:00 (R11).
- **Vie 4:** D1 del viernes, repaso y veredicto APTO / NO APTO.

**Criterio APTO:** todos los casos en OK con su dato final, o con una excepción aceptada por escrito por Guillem.
