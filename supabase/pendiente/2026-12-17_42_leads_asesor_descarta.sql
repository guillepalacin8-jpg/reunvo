-- 42 · Dos leads del M&A: de 'reunion' a 'interesado'; el asesor las descarta, pero ellas siguen interesadas.
-- APLICADO en producción el 17-dic-2026 ~15:55Z con el sí de Guillem en el chat de app 8. Recibo: reunion 66, interesado 24, leads_reales 88, bloqueo_dominios 1271.
-- En el repo (público) el dominio se resuelve por company_id para no publicar el nombre; en producción se pasó el dominio literal, equivalente.
-- Cliente M&A 2c749255. NO aplicar sin el sí de Guillem en el chat de app 8.
-- Estado previo (SELECT 17-dic ~15:55Z): los dos en reunion; reunion 68, interesado 22, leads_reales 88, bloqueo_dominios 1270.
DO $$
DECLARE n int;
BEGIN
  UPDATE public.leads
     SET stage = 'interesado', updated_at = now(),
         meta = meta || jsonb_build_object(
           'asesor_descarta', true,
           'asesor_descarta_motivo', CASE id WHEN 'cf8d250e-a738-4b54-aff6-8886d355b3cd'
                                       THEN 'pérdidas (solo EBITDA > 0,5M)'
                                       ELSE 'resultados muy bajos (tras pedir el dossier)' END,
           'asesor_descarta_at', CASE id WHEN 'cf8d250e-a738-4b54-aff6-8886d355b3cd' THEN '2026-12-16' ELSE '2026-12-17' END,
           'stage_previo', 'reunion')
   WHERE id IN ('cf8d250e-a738-4b54-aff6-8886d355b3cd','83d29d82-ebfa-418c-92df-139a6366afc0')
     AND stage = 'reunion';
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> 2 THEN RAISE EXCEPTION 'esperaba 2 filas, salen %', n; END IF;
  PERFORM public.reunvo_bloqueo_alta(ARRAY[(SELECT domain FROM public.companies WHERE id='b9dd122d-4dac-46f7-a52f-43b48e177554')], 'respondio_2026', 'buzon_padre_2026-12-17', '2026-12-17'::date);
  IF NOT EXISTS (SELECT 1 FROM public.bloqueo_dominios WHERE dominio=public.reunvo_dominio_clave((SELECT domain FROM public.companies WHERE id='b9dd122d-4dac-46f7-a52f-43b48e177554')) AND categoria='respondio_2026') THEN
    RAISE EXCEPTION 'bloqueo dominio b9dd122d no cargado'; END IF;
END $$;
-- Recibo previsto:
SELECT id, stage, meta->>'asesor_descarta' ad, meta->>'muy_interesada' mi FROM public.leads
 WHERE id IN ('cf8d250e-a738-4b54-aff6-8886d355b3cd','83d29d82-ebfa-418c-92df-139a6366afc0');
--   cf8d250e | interesado | true | true   (muy_interesada sin tocar)
--   83d29d82 | interesado | true | null
SELECT stage, count(*) FROM public.leads GROUP BY stage;   -- reunion 66, interesado 24
SELECT public.reunvo_leads_reales();                       -- 88 (sin cambio)
SELECT count(*) FROM public.bloqueo_dominios;               -- 1271 (salvo altas de n8n de las 20:30)
