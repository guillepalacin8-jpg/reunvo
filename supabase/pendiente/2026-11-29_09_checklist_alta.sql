-- 09 · CHECKLIST DE ALTA UNIVERSAL. PROPUESTA, NO EJECUTADO. Solo crea una función de lectura (no escribe datos).
-- reunvo_checklist_alta(token_admin, client_id) → una fila por punto: orden, bloque, punto, donde, como, estado, detalle.
-- estado ∈ OK | FALTA | NO APLICA. Uso interno (token de admin): nunca se muestra al cliente.
-- Requiere 06 (reunvo_libre_para). Lee client_tokens.proveedor si existe (05), si no asume 'google'.
begin;
CREATE OR REPLACE FUNCTION public.reunvo_checklist_alta(p_token text, p_client_id uuid)
 RETURNS TABLE(orden int, bloque text, punto text, donde text, como text, estado text, detalle text)
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare c clients%rowtype; t jsonb; v_wf int; v_borr int; v_env int; v_lista int; v_conf int; v_eleg int; v_obj int;
        v_prov text; v_pausa boolean; v_dom text; v_baja int;
begin
  if not reunvo_es_admin(p_token) then raise exception 'unauthorized'; end if;
  select * into c from clients where id = p_client_id;
  if not found then raise exception 'cliente no existe'; end if;
  select to_jsonb(ct) into t from client_tokens ct where ct.client_id = c.id::text;
  v_prov := coalesce(t->>'proveedor', case when t is null then null else 'google' end);
  select count(*) into v_wf from workflow_cliente where client_id = c.id;
  select count(*) filter (where status='draft_created'), count(*) filter (where status='sent')
    into v_borr, v_env from campaigns where client_id = c.id::text;
  select count(*), count(*) filter (where not reunvo_libre_para(co, c.id)) into v_lista, v_conf
    from companies co where co.assigned_client_id = c.id and co.status = 'pilot_pending' and not coalesce(co.excluded_by_client,false);
  v_obj := coalesce(c.emails_per_day,10) * coalesce(c.cola_objetivo_dias,20);
  select count(*) into v_eleg from (select 1 from companies co where reunvo_elegible(co, c) limit v_obj) x;
  v_pausa := reunvo_pausa_global();
  v_dom := lower(split_part(coalesce(t->>'gmail_email',''), '@', 2));
  select count(*) into v_baja from companies co
   where co.status = 'unsubscribed' and exists (select 1 from campaigns ca where ca.company_id = co.id and ca.client_id = c.id::text);

  return query values
  (1,'Correo','Asunto','clients.email_asunto','panel admin / SELECT',
     case when coalesce(btrim(c.email_asunto),'')<>'' then 'OK' else 'FALTA' end, null::text),
  (2,'Correo','Cuerpo','clients.email_cuerpo','panel admin / SELECT',
     case when coalesce(btrim(c.email_cuerpo),'')<>'' then 'OK' else 'FALTA' end, 'Variables {{...}}: las valida n8n al generar'),
  (3,'Correo','Seguimientos','(sin soporte)','—','NO APLICA','Hoy no hay seguimientos automáticos; si el cliente los quiere, es desarrollo nuevo'),
  (4,'Correo','Firma','clients.consultant_name/_title/_company/_address_1/_web',
     'SELECT', case when coalesce(btrim(c.consultant_name),'')<>'' and coalesce(btrim(c.consultant_company),'')<>''
                     and coalesce(btrim(c.consultant_address_1),'')<>'' then 'OK' else 'FALTA' end,
     concat_ws(', ', case when coalesce(btrim(c.consultant_title),'')='' then 'sin cargo' end,
                     case when coalesce(btrim(c.consultant_web),'')='' then 'sin web' end)),
  (5,'Correo','Enlace de agenda','clients.booking_url','SELECT',
     case when coalesce(btrim(c.booking_url),'')<>'' then 'OK' else 'NO APLICA' end,
     case when coalesce(btrim(c.booking_url),'')='' then 'Sin enlace: el correo sale sin la frase de agendar' end),
  (6,'Correo','PDF adjunto','clients.html_template, clients.adjunto_prefijo','SELECT + prueba en borrador',
     case when c.html_template is not null and coalesce(btrim(c.adjunto_prefijo),'')<>'' then 'OK' else 'FALTA' end,
     'Hoy el motor exige PDF; sin él no envía. Un cliente sin PDF necesita cambio en n8n'),
  (7,'Target','Zona','clients.target_ccaa / target_provincias (o target_region antiguo)','panel admin',
     case when c.target_ccaa is not null or coalesce(btrim(c.target_region),'')<>'' then 'OK' else 'FALTA' end, null),
  (8,'Target','Sector','clients.target_cnae (o target_sector)','panel admin',
     case when coalesce(cardinality(c.target_cnae),0)>0 or c.target_sector is not null then 'OK' else 'NO APLICA' end,
     case when coalesce(cardinality(c.target_cnae),0)=0 and c.target_sector is null then 'Sin filtro: todos los sectores' end),
  (9,'Target','Tamaño','clients.target_metric + target_min_eur/max_eur (o target_revenue_min/max)','panel admin',
     case when coalesce(c.target_min_eur,c.target_max_eur,c.target_revenue_min,c.target_revenue_max) is not null then 'OK' else 'FALTA' end, null),
  (10,'Target','Inventario suficiente','reunvo_elegible(companies, clients)','esta función',
     case when v_eleg >= v_obj then 'OK' else 'FALTA' end,
     format('%s elegibles de %s necesarias (cupo %s × %s días)', v_eleg, v_obj, coalesce(c.emails_per_day,10), coalesce(c.cola_objetivo_dias,20))),
  (11,'Envío','Cuenta conectada','client_tokens.refresh_token, proveedor','reunvo_estado_alta / panel',
     case when coalesce(t->>'refresh_token','')<>'' then 'OK' else 'FALTA' end, 'Proveedor: '||coalesce(v_prov,'—')),
  (12,'Envío','Dirección remitente','client_tokens.gmail_email','SELECT',
     case when coalesce(t->>'gmail_email','')<>'' then 'OK' else 'FALTA' end, t->>'gmail_email'),
  (13,'Envío','Token sano','client_tokens.estado','reunvo_salud_tokens',
     case when t is null then 'FALTA' when coalesce(t->>'estado','ok')='ok' then 'OK' else 'FALTA' end,
     case when coalesce(t->>'estado','ok')<>'ok' then 'Caducado: que vuelva a conectar' end),
  (14,'Envío','Cupo y días','clients.emails_per_day, dias_envio, cola_objetivo_dias','panel admin',
     case when c.emails_per_day > 0 and coalesce(cardinality(c.dias_envio),0) > 0 then 'OK' else 'FALTA' end,
     format('%s/día, días %s', c.emails_per_day, c.dias_envio::text)),
  (15,'Envío','Horario','(sin soporte por cliente)','cron de n8n','NO APLICA','Horario común del cron; por cliente necesita cliente_config'),
  (16,'Envío','Modo y aprobación','clients.modo_envio, dias_aprobacion, dias_revision, flujo_v2','SELECT', 'OK',
     format('modo %s, aprobación %s días', c.modo_envio, c.dias_aprobacion)),
  (17,'Envío','Flujo n8n asignado','workflow_cliente','SELECT',
     case when v_wf = 1 then 'OK' else 'FALTA' end, format('%s flujo(s)', v_wf)),
  (18,'Panel','Acceso al panel','clients.panel_token, clients.email','enlace de bienvenida',
     case when c.panel_token is not null and coalesce(btrim(c.email),'')<>'' then 'OK' else 'FALTA' end,
     'Un solo acceso por cliente (no hay usuarios múltiples)'),
  (19,'Panel','Destinatarios de avisos','(sin soporte por cliente)','—','NO APLICA','Los avisos van a Guillem (avisos_guillem); el cliente ve su panel'),
  (20,'Control','Dueño único sin conflictos','companies.cliente_id_asignado','reunvo_libre_para',
     case when v_conf = 0 then 'OK' else 'FALTA' end, format('%s en lista, %s con dueño de otro cliente', v_lista, v_conf)),
  (21,'Control','Prueba en borrador','campaigns (status draft_created)','revisar el borrador a mano',
     case when v_borr > 0 or v_env > 0 then 'OK' else 'FALTA' end,
     format('%s borradores, %s enviados. «Revisada» la confirma Guillem', v_borr, v_env)),
  (22,'Control','Estado del cliente','clients.status, is_test, envio_pausado','reunvo_activar_cliente',
     case when c.status='active' and not coalesce(c.envio_pausado,false) then 'OK' else 'FALTA' end,
     format('status %s%s%s', c.status, case when c.is_test then ', prueba' else '' end,
            case when v_pausa then ', pausa global activa' else '' end)),
  (23,'Envío','Baja (List-Unsubscribe)','companies.status = unsubscribed (flujo n8n /track/unsub)','pulsar la baja en un envío de prueba (+slug)',
     case when v_baja > 0 then 'OK' else 'FALTA' end,
     case when v_baja > 0 then format('%s bajas registradas de sus envíos', v_baja)
          else 'Sin bajas registradas: probar el enlace con una dirección de prueba y ver status = unsubscribed' end),
  (24,'Envío','Entregabilidad del remitente','client_tokens.gmail_email + proveedor','dominio vs proveedor; dominio propio: MX/SPF/DKIM a mano',
     case when v_dom = '' or v_prov is null then 'FALTA'
          when v_prov = 'google' and v_dom in ('gmail.com','googlemail.com') then 'OK'
          when v_prov = 'microsoft' and v_dom in ('outlook.com','outlook.es','hotmail.com','hotmail.es','live.com','live.es','msn.com') then 'OK'
          else 'FALTA' end,
     case when v_prov = 'google' and v_dom in ('outlook.com','outlook.es','hotmail.com','hotmail.es','live.com','live.es','msn.com') then 'Dirección de Microsoft conectada como Google: no pasa'
          when v_prov = 'microsoft' and v_dom in ('gmail.com','googlemail.com') then 'Dirección de Gmail conectada como Microsoft: no pasa'
          when v_dom <> '' and v_dom not in ('gmail.com','googlemail.com','outlook.com','outlook.es','hotmail.com','hotmail.es','live.com','live.es','msn.com')
            then format('Dominio propio (%s): comprobar que su correo está en %s (MX) y SPF/DKIM', v_dom, coalesce(v_prov,'—')) end);
end $function$;
revoke execute on function public.reunvo_checklist_alta(text, uuid) from public, anon, authenticated;
commit;
