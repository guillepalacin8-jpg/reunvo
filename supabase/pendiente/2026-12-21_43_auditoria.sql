-- 43 · Auditoría del lunes 21-dic. APLICADO el 21-dic ~12:20Z con el sí de Guillem en el chat de app 8.
-- Recibo real: bloqueo 1288 (11 con origen buzon_padre_2026-12-21; recontactar 2028-12-21 en un dominio), leads 92 sin cambios, leads_reales 90, next_steps +1, reply_class NULL 3, huérfanos 1.
-- En el repo (público) dominios, nombres y títulos van ocultos; la versión literal está en el chat de app 8 y del orquestador.
-- Estado previo (SELECT 21-dic ~11:10Z): ninguno de los 11 dominios está en bloqueo_dominios.
DO $$
DECLARE n int;
BEGIN
  -- (a) Bloqueo de los 11 dominios que han respondido en 2026
  PERFORM public.reunvo_bloqueo_alta(
    ARRAY['<dominio>','<dominio>','<dominio>','<dominio>','<dominio>','<dominio>',
          '<dominio>','<dominio>','<dominio>','<dominio>'],
    'respondio_2026', 'buzon_padre_2026-12-21', '2026-12-21'::date);
  -- <empresa> pidió que se le contacte dentro de 2 años (Guillem, 21-dic)
  PERFORM public.reunvo_bloqueo_alta(ARRAY['<dominio>'], 'respondio_2026', 'buzon_padre_2026-12-21', '2026-12-21'::date,
    '2c749255-e0fa-4987-8163-9895dedb395d'::uuid, '2028-12-21'::date);
  IF NOT EXISTS (SELECT 1 FROM public.bloqueo_dominios WHERE dominio='<dominio>' AND recontactar_desde='2028-12-21') THEN
    RAISE EXCEPTION 'dominio sin recontactar_desde'; END IF;
  SELECT count(*) INTO n FROM public.bloqueo_dominios WHERE origen='buzon_padre_2026-12-21';
  IF n <> 11 THEN RAISE EXCEPTION 'bloqueo: esperaba 11, salen %', n; END IF;

  -- (b) Sin leads nuevos. <empresa> no viene de Reunvo (Guillem, 21-dic): no es lead.
  --     Recordatorio para <responsable> en next_steps (no cuenta como lead).
  INSERT INTO public.next_steps(id,titulo,detalle,area,responsable,prioridad,fecha_objetivo,estado,creado_at,chat)
  VALUES (gen_random_uuid(),'<título, ver chat>',
          'Respondió al padre el 21-dic; no viene de Reunvo. Solo recordatorio, no es lead.',
          'venta','<responsable>',2,'2027-01-15','pendiente',now(),'app 8');

  -- (c) Respuesta vacía sin clasificar (duplicado del hilo de la invitación de Teams del 15-dic)
  UPDATE public.email_replies SET reply_class='otro',
         meta = coalesce(meta,'{}'::jsonb) || '{"revision_manual":"vacía; duplicado del hilo de la invitación del 15-dic (21-dic)"}'::jsonb
   WHERE id='7b3675b5-020c-43b2-9789-bf12eb950fb3' AND reply_class IS NULL;
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> 1 THEN RAISE EXCEPTION 'reply: esperaba 1, salen %', n; END IF;

  -- (d) Enlazar a su empresa los 2 leads huérfanos con coincidencia exacta o clara
  UPDATE public.leads SET company_id='0eb29f23-054c-4155-bf6f-378151d83451', updated_at=now(),
         meta = meta || '{"company_enlazada":"2026-12-21"}'::jsonb
   WHERE id='79c1f520-0da6-44b1-bf88-9e302207984f' AND company_id IS NULL;
  UPDATE public.leads SET company_id='9bada201-b8a1-48ce-9fd7-8a3f83b6c203', updated_at=now(),
         meta = meta || '{"company_enlazada":"2026-12-21"}'::jsonb
   WHERE id='fae4c5ec-65a6-410e-a5af-6f033e2674ef' AND company_id IS NULL;
END $$;
-- Recibo previsto (base 21-dic ~12:00Z: leads 92 = reunion 68 + interesado 24; leads_reales 90; bloqueo 1277; huérfanos 3; reply_class NULL 4):
--  bloqueo_dominios 1288 (+11, origen buzon_padre_2026-12-21; <dominio> con recontactar_desde 2028-12-21), salvo altas de n8n de las 20:30.
--  leads 92 sin cambios (reunion 68, interesado 24); reunvo_leads_reales 90 sin cambios.
--  next_steps +1 (<empresa>, responsable <responsable>, pendiente).
--  email_replies con reply_class NULL: 3.
--  huérfanos 1 (queda <empresa>).
--  La respuesta de <empresa> debe quedar en vende_futuro: lo hace el clasificador de las 16:30; si no, se corrige aparte.
