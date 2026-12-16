# Relevo app 7 → app 8 (16-dic-2026, R13)

Orquestador: session_014YvooA5AErL2mtLfmj8xV8. Supabase quywrltqzoyyorbsuiwc, conector «Supabase»; nunca Tennium.

## SQL 34-41
| SQL | Estado | Vuelta atrás |
|---|---|---|
| 34 M&A a 60 | Pendiente, aplicar antes de 9:00 lun 11-ene | rama feat/ritmo-ma-enero |
| 35 M&A a 70 | Pendiente, antes de 9:00 lun 18-ene | misma rama |
| 36 exclusion_padre_dominios | NO aplicado. Guillem: «el 36 espera al CSV». Casi redundante con bloqueo_dominios (39) | — |
| 37 fechas_sin_envio | Aplicado (app 6) | feat/ritmo-ma-enero |
| 38 rebotes 16-dic | Aplicado corregido (motivo 'rebote', sin dominio) | DELETE de reunvo-os docs/sistema/SQL-38-… |
| 39 bloqueo por dominio | Aplicado; en main bf2ba73. lote_diario md5 d9c22915… | supabase/pendiente/2026-12-16_39_rollback.sql (vuelve a 8a117e49) |
| 40 empresa b86d4197 a no_contactar (corregido: sin la 2ª empresa) | Aplicado | supabase/pendiente/2026-12-16_40_41_rollback.sql |
| 41 b86d4197 seguimiento_futuro hasta 2028-12-16 | Aplicado | mismo fichero |

## bloqueo_dominios (1269 filas)
cliente_mandato 109, baja 7, comprador_inversor 170, asesor_proveedor 127, contacto_otro 345, respondio_2026 508, vendida 3. Orígenes: guillem_2026-12-16 (13), buzon_padre_2026-12-16[_nombre], y el del 41. bloqueo_recontactar: 25.
RPC (solo service_role): reunvo_bloqueo_alta(p_dominios, p_categoria, p_origen, p_fecha, p_client, p_recontactar_desde); reunvo_recontactar_alta(p_dominios, p_origen); reunvo_bloqueo_categoria(cliente, web, email); panel: reunvo_admin_bloqueos(token).
reunvo_lote_diario saca a no_contactar (bloqueo_motivo + aviso) en cada llamada. 27 empresas sacadas el 16-dic. Cola M&A aprobada: 305.
Vuelta atrás de la carga: DELETE … WHERE origen LIKE 'buzon_padre_2026-12-16%' (+ recontactar). Las sacadas no vuelven solas.

## Pendiente del sí de Guillem (en el chat de la sesión que ejecuta)
- 34 el 10-ene y 35 el 17-ene (avisa el orquestador). Mirar antes la cola: objetivo emails_per_day × 20.
- 36: «el 36 espera al CSV».
- Listas que falten (vendidas restantes, relaciones 4 años): carga con reunvo_bloqueo_alta y SELECT de impacto antes.
- b86d4197: el resumen de los lunes avisa desde 2-dic-2028; volver a la cola a mano.

## Frases literales de Guillem en app 7
«sí al 38 corregido; el 36 espera al CSV» · «sí al 39, la carga y sacar las 10» · «si» (carga buzón padre) · «si» (40 y fusión a main) · «si» (41).

## Avisos
- Tandas Clay: al cargar, avisar a Equipo 7 (session_014Yvoo89uSmUJWg3t4VVeA8).
- Respuestas tempranas de lote_diario (cupo agotado, día sin envío) no devuelven bloqueadas_hoy; el bloqueo se aplica igual.

## Scratchpad app 7 (se pierde)
Listas y scripts de carga (ya en producción; fuente: orquestador). sql40_valores_previos.txt y sql41 llevaban el email de contacto de b86d4197: no van al repo; el email sigue en su fila. Vuelta atrás de 40/41 ya en el repo sin datos personales.
