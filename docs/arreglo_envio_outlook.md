# Envío por Microsoft (Outlook): solo sale 1 correo por tanda

Visto en la prueba «como Deale» del 30-nov. El cliente de prueba con Outlook tiene un cupo de 15 al día y salieron 3.

## Qué pasa

- El flujo de envío pide hasta 5 empresas por tanda (`reunvo_lote_diario`, `p_max: 5`) y llama una vez al subflujo «Reunvo Microsoft Enviar (subflujo)» con las 5 a la vez.
- El subflujo está escrito para **una** empresa:
  - pide la concesión del token una vez por empresa (5 llamadas casi simultáneas) y solo una obtiene `true`;
  - después usa siempre el primer elemento (`$('Entrada').first()`).
- Resultado:
  - si a la primera empresa le toca `false`, falla toda la tanda con «refresco_ocupado» (3 de 6 tandas el 30-nov);
  - si le toca `true`, sale **solo** la primera empresa. Las otras 4 ni se envían ni se registran, y vuelven a la cola.

## Arreglo propuesto (n8n, lo aplica quien gestiona n8n con el «sí» de Guillem)

1. En el flujo de envío por Outlook, enviar empresa a empresa:
   - `p_max: 1` en «Llamar RPC Lote Diario»;
   - programación `*/3 9,10 * * 1-5`, que da 40 tandas en la ventana de 9 a 11 h. El cupo diario lo limita `reunvo_lote_diario`.
   - Alternativa: un nodo «Loop Over Items» con lote de 1 antes de «Preparar Graph», manteniendo `p_max: 5`.
2. Días de envío: el cron actual es L-J (`1-4`). Deale envía de lunes a viernes (`dias_envio = [1,2,3,4,5]`), así que su flujo debe usar `1-5`.
3. Recomendado: que una empresa que no pasa una comprobación no tumbe la tanda entera. Hoy un `throw` en un nodo «por elemento» para todas las de la tanda.

## Cómo comprobarlo

Tras el cambio, en un día de envío:
- `select count(*) from campaigns where client_id = '<cliente>' and created_at >= current_date` debe llegar al cupo (`emails_per_day`);
- las ejecuciones del subflujo no deben mostrar «refresco_ocupado».
