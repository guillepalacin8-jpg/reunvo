-- 21 · «QUITAR» RÁPIDO: buscar_reemplazo con filtro previo. PROPUESTA, NO EJECUTADO. Necesita el «sí» de Guillem.
-- Causa (checklist día 1 de la semana de prueba): buscar_reemplazo llama a reunvo_elegible (función SECURITY DEFINER, no
-- se inlinea) sobre TODAS las empresas: ~2,7 s con 20.356 filas para Outlook (prueba). El rol anon corta a 3 s y
-- client_toggle_company falló así el 29-nov a las 12:23 UTC. Con el import SABI (+36.000 filas) fallaría siempre.
-- Arreglo: antes de reunvo_elegible se filtran en línea las condiciones baratas que reunvo_elegible ya exige
-- (estado disponible, email verificado, decisor, sector, actividad). Mismo resultado; medido en producción con SELECT:
-- Outlook (prueba) 2,7 s → 0,25 s (21 candidatas en ambos casos), Deale (prueba) 0,41 s, M&A 0,02 s.
begin;
insert into public.reunvo_backup_funciones_v2 (signatura, definicion)
select 'public.buscar_reemplazo(uuid) [pre21]', pg_get_functiondef('public.buscar_reemplazo(uuid)'::regprocedure)
on conflict (signatura) do nothing;
CREATE OR REPLACE FUNCTION public.buscar_reemplazo(p_client_id uuid)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare r record; c public.clients%rowtype;
begin
  select * into c from clients where id = p_client_id;
  if not found then return null; end if;
  for r in
    select co.id from companies co
     where (case when c.usa_reserva then co.status = 'reservada' and co.assigned_client_id = c.id
                 else co.status = 'pending' and co.assigned_client_id is null end)   -- = reunvo_disponible
       and co.email_verified and co.contact_email is not null
       and co.shareholder_first is not null and co.sector_simplified is not null
       and coalesce(co.activity_description,'') <> ''
       and reunvo_elegible(co, c)
     order by (co.revenue_eur is null) asc,
              es_probable_filial(co.company_name) asc,
              (co.domain is not null) desc,
              coalesce(length(co.activity_description),0) desc, co.id
     limit 25
  loop
    continue when reunvo_grupo_ya_en_lista(r.id, p_client_id);
    if reunvo_reclamar(r.id, p_client_id) then return r.id; end if;
  end loop;
  return null;
end $function$;
commit;
-- Vuelta atrás: restaurar 'public.buscar_reemplazo(uuid) [pre21]' desde reunvo_backup_funciones_v2.
