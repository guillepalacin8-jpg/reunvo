-- 32 · QUITAR EL LÍMITE DE DOSSIERS AL CLIENTE M&A (Ramon Palacín, 2c749255-e0fa-4987-8163-9895dedb395d). APLICADO el 15-dic a las 18:47 de Madrid, con el sí de Guillem.
-- Encargo de Guillem (15-dic): «quítale el límite de dossiers a mi padre».
-- Dónde está el límite: public.client_request_dossier(text,uuid). Cuenta los dossier_requests del mes y corta en 10.
-- Cambio: una sola línea. La condición del límite excluye ese client_id. El resto de clientes sigue con 10 al mes.
-- Estado el 15-dic: este cliente tiene 10 dossiers este mes (13 en total), así que ahora mismo está bloqueado.
-- Deshacer: volver a ejecutar la función sin «and v <> '2c749255-…'::uuid».
-- Comprobación posterior:
--   select position('2c749255' in pg_get_functiondef('public.client_request_dossier(text,uuid)'::regprocedure)) > 0;

CREATE OR REPLACE FUNCTION public.client_request_dossier(p_token text, p_company_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v uuid; c int; nm text; d record;
begin
  select id into v from clients where panel_token=p_token and status='active';
  if v is null then return jsonb_build_object('error','token'); end if;
  -- Solo empresas ya contactadas por este cliente
  if not exists (select 1 from campaigns where client_id = v::text and company_id = p_company_id) then
    return jsonb_build_object('error','no_autorizado'); end if;
  select company_name into nm from companies where id=p_company_id;

  select * into d from dossier_requests where client_id=v and company_id=p_company_id and status in ('pendiente','listo','entregado')
   order by requested_at desc limit 1;
  if found then
    -- Re-pedir ya no es un no-op: se avisa a Guillem (como mucho una vez al día por empresa)
    if not exists (select 1 from avisos_guillem where tipo='dossier_repetido' and client_id=v
                    and company_id=p_company_id and creado_at > now() - interval '1 day') then
      insert into avisos_guillem(tipo, client_id, company_id, texto)
      values ('dossier_repetido', v, p_company_id,
              'El cliente vuelve a pedir el dossier de '||coalesce(nm,'una empresa')||' (estado: '||coalesce(d.status,'?')
              ||', pedido el '||to_char(d.requested_at,'DD/MM/YYYY')||').');
    end if;
    return jsonb_build_object('ok',true,'ya_pedido',true,'estado',d.status,
      'mensaje', case when d.status = 'entregado'
        then 'Se le envió el '||to_char(d.delivered_at,'DD/MM')||'. Si no lo encuentra, revise la carpeta de spam; hemos avisado a nuestro equipo.'
        else 'Ya lo pidió el '||to_char(d.requested_at,'DD/MM')||' y sigue en preparación. Hemos avisado a nuestro equipo.' end);
  end if;

  select count(*) into c from dossier_requests where client_id=v and requested_at>=date_trunc('month',now());
  -- 32 (15-dic): el cliente M&A (2c749255…) no tiene límite mensual de dossiers.
  if c>=10 and v <> '2c749255-e0fa-4987-8163-9895dedb395d'::uuid then return jsonb_build_object('error','limite','mensaje','Has alcanzado el límite de 10 dossiers este mes.'); end if;
  insert into dossier_requests(client_id,company_id,company_name,requested_at,status) values(v,p_company_id,nm,now(),'pendiente');
  insert into leads(id,client_id,company_id,company_name,stage,created_at,updated_at,billed,meta)
   select gen_random_uuid(),v,p_company_id,nm,'interesado',now(),now(),false,jsonb_build_object('source','pedir_info_panel')
   where not exists(select 1 from leads where client_id=v and company_id=p_company_id);
  insert into avisos_guillem(tipo, client_id, company_id, texto)
  values ('dossier_nuevo', v, p_company_id, 'Nuevo dossier pedido: '||coalesce(nm,'una empresa')||'.');
  return jsonb_build_object('ok',true,'mensaje','Pedido. Te llegará el dossier al email en breve.');
end;$function$;
