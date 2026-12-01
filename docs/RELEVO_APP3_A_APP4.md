# Relevo app 3 → app 4 (1-dic-2026)

Los datos privados (ids, emails, tokens, ids de n8n) no van aquí: este repositorio es público. Pídeselos al orquestador.

## PR abiertos
- **#8** guion de la prueba de aceptación (`docs/prueba_aceptacion_cliente_outlook.md`). Solo docs; falta el «sí» para fusionar.
- **#9** SQL 23 ciclo mensual y avisos. **Ya aplicado** en producción; el PR solo deja constancia. Falta el «sí» para fusionar.
- **#10** SQL 24 target real del M&A. **Aplicado** el 1-dic a las 08:57Z, tras la tanda; `client_panel` ya muestra el target nuevo. Falta el «sí» para fusionar el PR.

## SQL aplicados (supabase/pendiente)
15 índice de dominio · 16 panel v3 · 17 datos del panel de prueba · 18 sent_at · 19 import SABI por bloques (51.295 filas, cohorte del M&A) · 20 aprobar todas / deshacer · 21 quitar rápido · 22 aprobar no adelanta la fecha · 23 ciclo mensual (solo el M&A tiene `ciclo_mensual`) y avisos (`reunvo_avisos_aprobacion_pendientes`) · 24 target del M&A.
Cada uno guarda copia de las funciones que sustituye en `reunvo_backup_funciones_v2`, con la marca [preNN].

## Prueba de aceptación (cliente de prueba con Outlook)
- Mar 1-dic: 15/15 envíos, 15 asuntos distintos, 0 llaves sin rellenar, 0 duplicados, sent_at relleno, 6/6 tandas y 15/15 subejecuciones de Graph sin error.
- Guion: `docs/prueba_aceptacion_cliente_outlook.md`.
- Envíos reales de L a V, 9:00–9:50 Madrid, 15 al día.
- Informe diario de 5 líneas al orquestador después de la tanda; veredicto APTO / NO APTO el vie 4-dic.
- Los casos marcados [sí] escriben en producción: esperan el «sí» de Guillem.

## Fallos conocidos: comprobar cada día
1. Envío Outlook: 15/15 cada día y 0 «refresco_ocupado» en el subflujo de Graph (arreglado el 30-nov con una subejecución por empresa).
2. Lista de enero del M&A: 0/800. Ninguna empresa pending con email verificado en su target.
   - Las vías son Clay (~24k con web y sin email) o las ~731 «draft_created» huérfanas de abril, con email verificado.
   - Las huérfanas son decisión de Guillem: antes hay que saber si Ramon envió aquellos borradores a mano.
   - Las listas no se rellenan solas tras crearse. Regla propuesta, sin hacer: completar a diario las listas en `cliente` hasta su objetivo.
3. El import SABI no trae `result_eur`. El filtro lo garantiza el export, y un resultado nulo no descarta.
4. Los «Aperturas» con Outlook no son fiables: se bloquea el píxel.

## Reglas de Guillem
- R0–R11: `docs/REGLAS_PUESTA_EN_MARCHA.md`.
  - R0: solo enviamos; no leemos respuestas, salvo las del M&A.
  - R11: nada que toque envíos de 9:00 a 10:00 Madrid.
- Nada en producción sin su «sí» en el chat. SELECT libre.
- Ningún texto para clientes revela la reserva de zonas ni la regla del dueño.
- Filtro del M&A: **resultado bruto (BAI) de 400 k€ a 50 M€, en Aragón, Cataluña, C. Valenciana y C. de Madrid** (SQL 24).
- Aprobar una lista nunca cambia la fecha de envío.
- Ciclo mensual:
  - la lista se abre cuando empiezan los envíos del mes anterior;
  - el límite es el día 1 − 7;
  - en el límite se aprueba sola;
  - esa semana revisa Guillem.
- Agenda sin A/B: el enlace en el 100 % de los correos o en ninguno (cambio en n8n en el alta real).
- Deale: L-V, 15/día, 315/mes. No se da de alta sin APTO. Durante el piloto no se toca nada suyo.
- «Cómo funciona» va en el email de alta, no en el panel.

## Tareas abiertas
- Comprobar el 24 en la tanda del M&A del miércoles 2-dic (R5): 50 envíos y 0 empresas fuera de las 4 CCAA.
- Informes diarios de la prueba de aceptación y veredicto el vie 4-dic.
- Flujo n8n de avisos: lo monta el orquestador. Primer aviso al M&A el 22-dic.
- Decisión sobre la regla de relleno de listas y sobre las huérfanas de abril.
- Fusionar #8 y #9 con el «sí».
