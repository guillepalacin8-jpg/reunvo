-- 18 · sent_at EN LOS ENVÍOS + LIMPIEZA DE UN RESIDUO DE PRUEBA. Limpieza (9) APLICADA el 29-nov; sent_at (10) PROPUESTA, necesita el «sí» de Guillem.
-- 10) campaigns.sent_at está vacío en los 1.058 envíos (n8n no lo rellena). El panel no lo usa (contactadas = existe
--     una campaña), pero sí reunvo_fijar_plazo (coalesce(sent_at, now())) y los informes. Se rellena en la base:
--     trigger que pone sent_at al pasar a 'sent' + relleno del histórico con created_at (momento del registro, que el
--     flujo inserta justo tras enviar).
--  9) Outlook (prueba): «PRUEBA Outlook 02 SL» quedó en draft_created por una ejecución en modo vista previa sin
--     borrador real. Vuelve a pilot_pending y se borra su fila de campaigns.
begin;
CREATE OR REPLACE FUNCTION public.reunvo_campania_sent_at()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO 'public'
AS $function$
begin
  if new.status = 'sent' and new.sent_at is null then new.sent_at := now(); end if;
  return new;
end $function$;
drop trigger if exists reunvo_campania_sent_at_trg on public.campaigns;
create trigger reunvo_campania_sent_at_trg before insert or update of status on public.campaigns
  for each row execute function public.reunvo_campania_sent_at();
revoke execute on function public.reunvo_campania_sent_at() from public, anon, authenticated;

update public.campaigns set sent_at = created_at where status = 'sent' and sent_at is null;

-- Residuo de prueba (solo si sigue igual: draft_created, sin borrador, cliente de prueba)
delete from public.campaigns ca
 using public.clients c
 where ca.id = '1b6539dd-57b2-473d-a311-de8de87f050f' and ca.status = 'draft_created' and ca.gmail_draft_id is null
   and c.id::text = ca.client_id and c.is_test and c.name = 'Outlook (prueba)';
update public.companies set status = 'pilot_pending', contacted_at = null
 where id = '9f26b9a5-fb0d-46da-becd-acdd587ff929' and status = 'draft_created' and decisor_source = 'prueba_outlook'
   and not exists (select 1 from public.campaigns where company_id = '9f26b9a5-fb0d-46da-becd-acdd587ff929');
commit;
select count(*) filter (where sent_at is null) sent_sin_fecha from public.campaigns where status = 'sent';
-- Vuelta atrás del trigger: drop trigger reunvo_campania_sent_at_trg on campaigns; drop function reunvo_campania_sent_at();
