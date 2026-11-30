# Ciclo mensual de aprobación (propuesta, sin aplicar)

Decisión de Guillem (30-nov), para clientes con lista mensual (el primero, el alta real de Deale):
- La lista del mes siguiente se abre en cuanto empiezan los envíos del mes en curso.
- El cliente puede revisarla y quitar empresas hasta **7 días antes de que empiece el mes**. Si no la aprueba, ese día queda aprobada tal como esté.
- Esa última semana Guillem revisa los correos que saldrán.
- Aprobar nunca cambia la fecha de inicio (SQL 22, ya aplicado).

## Por qué no basta con configurar

Con el código actual (`reunvo_crear_lote` y `reunvo_ciclo_lotes`):
- el inicio de la lista siguiente es «inicio anterior + `cola_objetivo_dias`» en días naturales: 21 días, no el mes siguiente;
- y como mínimo hoy + `dias_aprobacion` + `dias_revision`;
- la lista nueva se crea cuando no queda ninguna en estado `cliente`, es decir, justo al aprobar la anterior, y no cuando empiezan sus envíos.

Ninguna combinación de `dias_aprobacion` / `dias_revision` / `cola_objetivo_dias` da «mes natural, límite = día 1 − 7» y a la vez 315 empresas (`objetivo = emails_per_day × cola_objetivo_dias`).

## Cambio propuesto (SQL 23, por escribir y probar en réplica antes de pedir el «sí»)

1. `clients.ciclo_mensual boolean default false`. Solo los clientes con `true` cambian; M&A y el resto siguen igual.
2. `reunvo_crear_lote`, si `ciclo_mensual`:
   - `inicio_envio` = primer día de envío (`reunvo_dia_envio`, según `dias_envio`) del mes siguiente al de la última lista;
   - `limite_cliente` = día 1 de ese mes − 7 días;
   - `periodo` = ese mes; `estado` = `cliente`;
   - `objetivo` = `emails_per_day × cola_objetivo_dias`: con 15 × 21 salen 315.
3. `reunvo_ciclo_lotes`, si `ciclo_mensual`:
   - crea la lista del mes siguiente en cuanto una lista del cliente pasa a `enviando`, y solo si no existe ya una lista posterior;
   - para los demás clientes, la regla de hoy no cambia.
4. Lo demás ya funciona y no cambia:
   - aprobación automática en `limite_cliente` (`reunvo_ciclo_lotes`);
   - estado `guille` mientras Guillem revisa;
   - `listo` y después `enviando` en `inicio_envio`.

## Configuración del cliente (alta real de Deale)

| Campo | Valor |
|---|---|
| `ciclo_mensual` | `true` (nuevo) |
| `flujo_v2` | `true` (bloquea «Quitar» tras aprobar; aprobación y «Deshacer» en el panel) |
| `dias_aprobacion` | `> 0`, p. ej. 14 (activa el estado `cliente`; con `ciclo_mensual` el plazo lo marca el mes) |
| `dias_revision` | 7 |
| `bloquear_quitar_tras_aprobar` | `true` |
| `emails_per_day` | 15 |
| `cola_objetivo_dias` | 21 |
| `dias_envio` | `{1,2,3,4,5}` |
| `booking_url` | la del cliente, o vacío si no quiere enlace |

## Textos del panel que cambian

- Cabecera de la lista pendiente: «Apruebe antes del {límite}», que es el día 1 − 7. Ya sale de `limite_cliente`, sin cambio de código.
- Ayuda bajo la cabecera: «Si no la aprueba, el {límite} se da por aprobada tal como esté.» No cambia.
- Añadir una línea fija para clientes con ciclo mensual: «La lista de cada mes se abre cuando empiezan los envíos del mes anterior. Tiene hasta una semana antes de que empiece el mes para revisarla.»
- El motivo «cuando termine la lista en curso» deja de salir: con meses naturales no hay solape.

## Agenda (decisión de Guillem): sin A/B

En los flujos de envío de n8n, nodo «Generar Email Template», línea

    const withLink = !!bookingUrl && parseInt(hexA, 16) < 8;

pasa a

    const withLink = !!bookingUrl;

Así el enlace va en el 100 % de los correos si el cliente tiene `booking_url`, o en ninguno si no lo tiene. La plantilla es la misma para todos los correos de un cliente.
