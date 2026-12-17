-- 42 · VUELTA ATRÁS. Restaura stage, updated_at y meta previos (17-dic) y quita el bloqueo del dominio de la empresa b9dd122d.
UPDATE public.leads SET stage='reunion', updated_at='2026-12-17 07:30:54.455994+00',
       meta = meta - 'asesor_descarta' - 'asesor_descarta_motivo' - 'asesor_descarta_at' - 'stage_previo'
 WHERE id='cf8d250e-a738-4b54-aff6-8886d355b3cd' AND stage='interesado';
UPDATE public.leads SET stage='reunion', updated_at='2026-12-17 11:35:24.474815+00',
       meta = meta - 'asesor_descarta' - 'asesor_descarta_motivo' - 'asesor_descarta_at' - 'stage_previo'
 WHERE id='83d29d82-ebfa-418c-92df-139a6366afc0' AND stage='interesado';
DELETE FROM public.bloqueo_dominios WHERE dominio=public.reunvo_dominio_clave((SELECT domain FROM public.companies WHERE id='b9dd122d-4dac-46f7-a52f-43b48e177554')) AND origen='buzon_padre_2026-12-17';
