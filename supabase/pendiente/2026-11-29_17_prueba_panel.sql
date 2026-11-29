-- 17 · DATOS DE PRUEBA DEL PANEL (solo el cliente Outlook (prueba), is_test). APLICADO el 29-nov. Requiere 16. Además company = 'Deale' (aplicado el 29-nov).
--  1) Nombre comercial que ve el cliente: «Deale» (la etiqueta interna sigue siendo «Outlook (prueba)»).
--  6) 5 empresas ficticias como «contactadas» (campaigns sent sin envío real), para ver la vista.
begin;
update public.clients set nombre_comercial = 'Deale', updated_at = now() where name = 'Outlook (prueba)' and is_test;
insert into public.campaigns (company_id, client_id, status, sent_at, email_subject, email_body_preview, error_log)
select co.id, c.id::text, 'sent', now() - (n || ' days')::interval, co.company_name || ' - Propuesta confidencial [PRUEBA]',
       'Simulación de panel: no se ha enviado ningún correo.', 'simulacion_panel'
  from public.clients c
  join lateral (select co.*, row_number() over (order by co.company_name desc) n from public.companies co
                 where co.assigned_client_id = c.id and co.decisor_source = 'prueba_outlook' and co.status = 'pilot_pending'
                 order by co.company_name desc limit 5) co on true
 where c.name = 'Outlook (prueba)' and c.is_test
   and not exists (select 1 from public.campaigns x where x.client_id = c.id::text and x.error_log = 'simulacion_panel');
update public.companies co set status = 'sent', contacted_at = now()
 where co.id in (select company_id from public.campaigns where error_log = 'simulacion_panel');
commit;
-- Vuelta atrás: update companies set status='pilot_pending', contacted_at=null where id in (select company_id from campaigns where error_log='simulacion_panel');
--               delete from campaigns where error_log='simulacion_panel'; update clients set nombre_comercial=null where name='Outlook (prueba)';
