-- 11 · RITMO DE M&A. PREPARADO, NO EJECUTADO. Cada bloque necesita el «sí» de Guillem en su momento.
-- El cupo lo aplica reunvo_lote_diario (emails_per_day − enviados hoy). El cron del flujo vivo también limita:
-- hoy «*/10 9 * * 1-4» (6 ejecuciones) × p_max 6 = 36 al día como máximo.
-- Con 50/día hacen falta al menos 9 ejecuciones de 6, o subir p_max. Va junto con el cambio de cron de abajo.

-- A) Semana del 30-nov: 50/día (L-J)
-- update clients set emails_per_day = 50, updated_at = now() where id = (select id from clients where status='active' and not coalesce(is_test,false)) and emails_per_day = 35;
--    Cron del flujo vivo: «*/10 9-10 * * 1-4» (12 ejecuciones × 6 = 72 de techo; el cupo corta en 50).

-- B) 1 de enero: 75/día
-- update clients set emails_per_day = 75, updated_at = now() where id = (...) and emails_per_day = 50;
--    Cron: el mismo «*/10 9-10 * * 1-4» (techo 72) NO llega: «*/10 9-11 * * 1-4» (18 × 6 = 108).

-- C) 1 de febrero: 100/día
-- update clients set emails_per_day = 100, updated_at = now() where id = (...) and emails_per_day = 75;
--    Cron: «*/10 9-11 * * 1-4» (techo 108).

-- Cola por lote: reunvo_crear_lote usa emails_per_day × cola_objetivo_dias (20) → 1.000 / 1.500 / 2.000 por lote.
-- Vuelta atrás: el mismo update con el valor anterior.
