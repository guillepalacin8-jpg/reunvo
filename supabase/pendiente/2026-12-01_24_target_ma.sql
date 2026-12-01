-- 24 · TARGET DEL M&A ALINEADO CON SU FILTRO REAL. PROPUESTA, NO EJECUTADO. Necesita el «sí» de Guillem.
-- Regla de Guillem (1-dic): resultado del ejercicio bruto (BAI) de 400 k€ a 50 M€, en Aragón (02), Cataluña (09),
-- Comunidad Valenciana (10) y Comunidad de Madrid (13). El export de SABI del 29-nov se hizo con ese filtro.
-- El target guardado era «Cataluña, facturación 10-80 M€»: estaba mal.
-- reunvo_elegible ya admite métrica 'result' (result_eur en €, frente a target_min_eur/target_max_eur) y varias
-- comunidades (target_ccaas). Un resultado desconocido no descarta, igual que con la facturación: hoy ninguna empresa
-- del import tiene result_eur, porque el CSV no lo traía. Pertenecer al export ya garantiza el filtro.
-- target_revenue_min/max a null: reunvo_lote_diario y reunvo_ciclo_lotes filtran con en_tramo(revenue_eur, …) y no deben
-- descartar por facturación.
begin;
update public.clients set
  target_metric = 'result', target_min_eur = 400000, target_max_eur = 50000000,
  target_ccaas = array['02','09','10','13'], target_ccaa = '09', target_provincias = null,
  target_region = null, target_revenue_min = null, target_revenue_max = null
 where id = '<id M&A>';
commit;
-- Vuelta atrás: target_metric='revenue', target_min_eur=null, target_max_eur=null, target_ccaas=null, target_ccaa=null,
--               target_region='Cataluña', target_revenue_min=10000, target_revenue_max=80000.
