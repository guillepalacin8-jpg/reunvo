-- 43 · VUELTA ATRÁS
DELETE FROM public.bloqueo_dominios WHERE origen='buzon_padre_2026-12-21';
DELETE FROM public.next_steps WHERE chat='app 8';
UPDATE public.email_replies SET reply_class=NULL, meta = meta - 'revision_manual' WHERE id='7b3675b5-020c-43b2-9789-bf12eb950fb3';
UPDATE public.leads SET company_id=NULL, meta = meta - 'company_enlazada'
 WHERE id IN ('79c1f520-0da6-44b1-bf88-9e302207984f','fae4c5ec-65a6-410e-a5af-6f033e2674ef');
UPDATE public.leads SET updated_at='2026-11-12 17:54:04.965497+00' WHERE id IN ('79c1f520-0da6-44b1-bf88-9e302207984f','fae4c5ec-65a6-410e-a5af-6f033e2674ef');
