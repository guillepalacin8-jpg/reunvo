-- 35 · M&A A 70 ENVÍOS AL DÍA desde el lunes 18-ene-2027 (retrasado una semana: decisión de Guillem del 16-dic). BORRADOR, NO APLICADO. Necesita el sí de Guillem en el chat de app 6.
-- Decisión de Guillem (15-dic). Origen: reunvo-os docs/datos/RITMO-70-ENERO-2027.md (f0e77aa). Requiere el 34 aplicado.
-- Cliente: 2c749255-e0fa-4987-8163-9895dedb395d. R11: no aplicar entre las 9:00 y las 10:00 de Madrid; aplicar antes de las 9:00 del 18-ene.
--
-- EFECTO EN reunvo_mantener_colas: el objetivo de cola pasa de 1.200 a 1.400 (con cola_objetivo_dias = 20).
--   Antes de aplicar, mirar la cola y el inventario libre del universo M&A. Si no hay inventario, la cola no llega al objetivo
--   (sin_inventario) y a ese ritmo se acaba antes.

-- ANTES (solo lectura): debe salir 60.
-- select emails_per_day, cola_objetivo_dias from clients where id = '2c749255-e0fa-4987-8163-9895dedb395d';

update public.clients set emails_per_day = 70
 where id = '2c749255-e0fa-4987-8163-9895dedb395d' and emails_per_day = 60;   -- 1 fila. Si sale 0, parar: el 34 no está aplicado o alguien lo cambió.

-- COMPROBACIÓN: emails_per_day = 70. El primer día, campaigns del M&A del día ≤ 70.
-- select emails_per_day from clients where id = '2c749255-e0fa-4987-8163-9895dedb395d';
-- VUELTA ATRÁS:
-- update public.clients set emails_per_day = 60 where id = '2c749255-e0fa-4987-8163-9895dedb395d' and emails_per_day = 70;
