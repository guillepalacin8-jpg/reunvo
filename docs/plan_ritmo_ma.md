# Plan de ritmo de M&A (29-nov)

Ritmo: 50/día L-J desde el 30-nov, 75 en enero y 100 desde febrero, hasta el 29-nov-2028 (2 años).

| Tramo | Correos |
|---|---|
| dic-2026 (50/día) | 1.000 |
| ene-2027 (75/día) | 1.200 |
| feb-2027 en adelante (100/día) | ~1.600/mes |
| **2 años** | **40.500** (≈38.500 restando festivos) |

Se escribe a cada empresa una sola vez por cliente, así que hacen falta ~40.000 empresas válidas distintas.

**Disponible hoy:** 875 en cola, todas aprobadas y completas (204 del lote de nov y 671 del de dic). Además hay 0 elegibles en reserva. Hay 13.345 en `pending`, pero solo 176 tienen email verificado, y de esas muchas quedan fuera de Cataluña o del tramo de 10-80 M€.
**Cobertura:** a 50/día, la cola se acaba hacia el 28-dic (17-18 días de envío). Faltan ~125 para cerrar diciembre y ~39.600 en total.
**Consecuencia:** el export de SABI es urgente (importación: `2026-11-29_10_import_sabi_cohortes.sql`). Las empresas nuevas tienen que pasar por el enriquecimiento del email y la aprobación antes de entrar en lote. A 100/día hacen falta ~1.600 aprobadas al mes.
**Riesgo de entregabilidad:** pasar de 35 a 100/día desde un solo buzón conviene hacerlo de forma escalonada (ya lo está) y mirando rebotes y bajas cada semana. Si la tasa de rebote supera el 3 %, se para.

Cambio preparado (sin aplicar): `supabase/pendiente/2026-11-29_11_ritmo_ma.sql`, solo el cupo de cada tramo. El cron y el p_max del flujo los ajusta el orquestador en n8n (techo actual 54/día).
