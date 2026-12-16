-- 34 · M&A A 60 ENVÍOS AL DÍA desde el lunes 11-ene-2027 (retrasado una semana: decisión de Guillem del 16-dic, sin envíos del 1 al 8-ene). BORRADOR, NO APLICADO. Necesita el sí de Guillem en el chat de app 6.
-- Decisión de Guillem (15-dic). Origen: reunvo-os docs/datos/RITMO-70-ENERO-2027.md (f0e77aa).
-- Cliente: 2c749255-e0fa-4987-8163-9895dedb395d. Hoy: emails_per_day = 50, cola_objetivo_dias = 20, dias_envio = {1,2,3,4}.
-- R11: no aplicar entre las 9:00 y las 10:00 de Madrid. Aplicar antes de las 9:00 del 11-ene (por ejemplo, el 10-ene).
--
-- EFECTO EN reunvo_mantener_colas: objetivo de cola = emails_per_day × cola_objetivo_dias, que pasa de 1.000 a 1.200.
--   El 15-dic la cola elegible del M&A era de 373, ya por debajo de 1.000 (sin_inventario = true), así que solo sube la
--   petición a reunvo_asignar_empresas: de 627 a 827 que faltan. Antes de aplicar, mirar la cola y el inventario libre del universo M&A.
--   Para no tocar el objetivo, bajar a la vez cola_objetivo_dias a 17 (60 × 17 = 1.020). No está incluido: lo decide Guillem.
-- Cupo de reunvo_lote_diario: 60 al día, de lunes a jueves. Las fechas_sin_envio (24-dic, 31-dic y del 4 al 7-ene con el 37) ya habrán pasado.

-- ANTES (solo lectura): debe salir 50.
-- select emails_per_day, cola_objetivo_dias from clients where id = '2c749255-e0fa-4987-8163-9895dedb395d';

update public.clients set emails_per_day = 60
 where id = '2c749255-e0fa-4987-8163-9895dedb395d' and emails_per_day = 50;   -- 1 fila. Si sale 0, alguien lo cambió: parar.

-- COMPROBACIÓN: emails_per_day = 60. El primer día, campaigns del M&A del día ≤ 60.
-- select emails_per_day from clients where id = '2c749255-e0fa-4987-8163-9895dedb395d';
-- VUELTA ATRÁS:
-- update public.clients set emails_per_day = 50 where id = '2c749255-e0fa-4987-8163-9895dedb395d' and emails_per_day = 60;
