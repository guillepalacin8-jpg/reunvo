-- 11 · RITMO DE M&A: CUPO DIARIO (clients.emails_per_day). Tramo A (50/día) APLICADO el 29-nov; B y C pendientes de su fecha.
-- Cada bloque necesita el «sí» de Guillem en su momento. El cron y el p_max del flujo los ajusta el orquestador
-- en n8n (con p_max 9 × 6 ejecuciones el techo es 54: basta para 50; para 75 y 100 hay que ampliarlo antes).
-- Cola por lote: reunvo_crear_lote usa emails_per_day × cola_objetivo_dias (20) → 1.000 / 1.500 / 2.000.

-- A) Semana del 30-nov: 50/día (L-J)
-- update clients set emails_per_day = 50, updated_at = now() where status='active' and not coalesce(is_test,false) and emails_per_day = 35;

-- B) 1 de enero: 75/día
-- update clients set emails_per_day = 75, updated_at = now() where status='active' and not coalesce(is_test,false) and emails_per_day = 50;

-- C) 1 de febrero: 100/día
-- update clients set emails_per_day = 100, updated_at = now() where status='active' and not coalesce(is_test,false) and emails_per_day = 75;

-- Vuelta atrás: el mismo update con el valor anterior.
