-- 37 · M&A SIN ENVÍOS DEL 1 AL 8-ENE-2027. APLICADO el 16-dic a las 11:25 de Madrid, con el sí de Guillem. Necesita el sí de Guillem en el chat de app 6.
-- Decisión de Guillem (16-dic): «del 1 al 8 lo mejor es no hacer envíos, la gente estará de vacaciones».
-- Usa la columna clients.fechas_sin_envio del SQL 33 (aplicado el 15-dic). Cliente: 2c749255-e0fa-4987-8163-9895dedb395d.
-- Añade 2027-01-04 (lunes), 2027-01-05 (martes) y 2027-01-07 (jueves). El 6-ene ya está. El 1 y el 8-ene son viernes,
--   y dias_envio = {1,2,3,4} (de lunes a jueves): esos días no se envía igualmente.
-- El primer día con envío pasa a ser el lunes 11-ene. El lote de enero (inicio el 4-ene) empieza a enviar ese día.
-- Ritmo retrasado una semana: el 34 (a 60) pasa al 11-ene y el 35 (a 70) al 18-ene.
-- R11: no aplicar entre las 9:00 y las 10:00 de Madrid.

-- ANTES (solo lectura): debe salir {2026-12-24,2026-12-31,2027-01-06}.
-- select fechas_sin_envio from clients where id = '2c749255-e0fa-4987-8163-9895dedb395d';

update public.clients
   set fechas_sin_envio = array(select distinct d from unnest(fechas_sin_envio
                           || array['2027-01-04','2027-01-05','2027-01-07']::date[]) d order by d)
 where id = '2c749255-e0fa-4987-8163-9895dedb395d'
   and fechas_sin_envio = array['2026-12-24','2026-12-31','2027-01-06']::date[];   -- 1 fila. Si sale 0, alguien lo cambió: parar.

-- COMPROBACIÓN: debe salir {2026-12-24,2026-12-31,2027-01-04,2027-01-05,2027-01-06,2027-01-07}.
-- select fechas_sin_envio from clients where id = '2c749255-e0fa-4987-8163-9895dedb395d';
-- VUELTA ATRÁS:
-- update public.clients set fechas_sin_envio = array['2026-12-24','2026-12-31','2027-01-06']::date[]
--  where id = '2c749255-e0fa-4987-8163-9895dedb395d';
