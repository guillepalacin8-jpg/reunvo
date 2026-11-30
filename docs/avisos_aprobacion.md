# Avisos de lista sin aprobar (clientes con ciclo mensual)

Flujo de n8n, diario a las 10:15 Madrid, de L a V:

1. POST `rpc/reunvo_avisos_aprobacion_pendientes` (credencial service_role). Devuelve una fila por aviso que toca hoy: 3 días antes del límite (`3d`) o el día anterior (`1d`), solo para listas aún en estado `cliente`.
2. Por cada fila: email desde gp@reunvo.com a `email`, con copia oculta a gp@reunvo.com.
3. Tras enviar, POST `rpc/reunvo_aviso_aprobacion_enviado` con `p_lote` y `p_tipo`. Así nunca sale dos veces el mismo aviso.

## Texto

Asunto: `Su lista de {mes} está pendiente de revisar`

> Hola,
>
> Su lista de {mes} ({empresas} empresas) está lista para que la revise. Puede quitar las que no encajen; en su lugar entrará otra.
>
> Tiene hasta el **{límite}**. Si no la aprueba antes, ese día se dará por aprobada tal como esté y los envíos empezarán el {inicio}.
>
> [Revisar mi lista]({panel_url})
>
> Un saludo,
> Guillem · Reunvo

Fechas en formato DD/MM/AAAA. El mes, en texto («enero de 2027»).
