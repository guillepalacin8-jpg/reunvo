-- 20 · «APROBAR TODAS» EN EL PANEL DEL CLIENTE. APLICADO el 30-nov (el HTML del panel va con el merge del PR #3). Requiere 16.
-- Aprobar todas = aprobar de una vez todas las listas del cliente pendientes de su aprobación (lotes en 'cliente'),
-- con la misma regla que «Aprobar la lista completa» (client_lote_verificado): pasan a 'guille' y, con flujo_v2, el
-- inicio se adelanta a min(fecha fijada, hoy + dias_revision), nunca antes de que termine la lista en curso.
-- NO toca companies.envio_aprobado (revisión de Guillem, que además deja pasar saludos con alerta 🔴).
-- Cupo diario y días de envío: los sigue aplicando reunvo_lote_diario, sin cambios.
-- Deshacer: devuelve a 'cliente' las listas aprobadas por el cliente (no las automáticas) que aún no han empezado
-- (inicio > hoy) y no tienen ningún envío, con su fecha de inicio original.
-- Todo son UPDATE sobre lotes por client_id: pocas filas, muy por debajo del límite de 3 s del rol anon.
begin;
insert into public.reunvo_backup_funciones_v2 (signatura, definicion)
select f.s || ' [pre20]', pg_get_functiondef(to_regprocedure(f.s))
  from (values ('public.client_panel(text)'),('public.client_lote_verificado(text)')) f(s)
 where to_regprocedure(f.s) is not null
on conflict (signatura) do nothing;
alter table public.lotes add column if not exists inicio_original date;

-- Aprobación de una lista por el cliente (la lógica de client_lote_verificado, sacada a una función)
CREATE OR REPLACE FUNCTION public.reunvo_aprobar_lote_cliente(p_lote uuid, OUT inicio date, OUT motivo text, OUT empresas int)
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare l record; v_rev int; v_v2 boolean; v_dias int[]; v_hoy date; v_fin date;
begin
  select lo.*, coalesce(c.dias_revision,7) rev, coalesce(c.flujo_v2,false) v2, c.dias_envio dias
    into l from lotes lo join clients c on c.id = lo.client_id where lo.id = p_lote and lo.estado = 'cliente' for update of lo;
  if not found then return; end if;
  v_hoy := (now() at time zone 'Europe/Madrid')::date;
  if l.v2 then
    v_fin := reunvo_fin_envios(l.id);
    inicio := least(l.inicio_envio, v_hoy + l.rev);
    motivo := case when inicio < l.inicio_envio then 'aprobacion' else 'fecha_fijada' end;
    if v_fin is not null and v_fin > inicio then inicio := v_fin; motivo := 'fin_en_curso'; end if;
    inicio := reunvo_dia_envio(inicio, l.dias);
    update lotes set estado = 'guille', cerrado_cliente_at = now(), inicio_original = coalesce(inicio_original, l.inicio_envio),
           inicio_envio = inicio, adelantado = (inicio < l.inicio_envio), inicio_motivo = motivo
     where id = l.id;
  else
    inicio := l.inicio_envio; motivo := 'fecha_fijada';
    update lotes set estado = 'guille', cerrado_cliente_at = now(), inicio_original = coalesce(inicio_original, l.inicio_envio)
     where id = l.id;
  end if;
  select count(*) into empresas from companies where lote_id = l.id and status = 'pilot_pending' and not coalesce(excluded_by_client,false);
end $function$;
revoke execute on function public.reunvo_aprobar_lote_cliente(uuid) from public, anon, authenticated;

-- «Aprobar la lista completa» (sin cambio de comportamiento: ahora usa la función común)
CREATE OR REPLACE FUNCTION public.client_lote_verificado(p_token text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare v_cli uuid; v_lote record; a record;
begin
  select id into v_cli from clients where panel_token = p_token and status='active';
  if v_cli is null then return jsonb_build_object('ok',false,'mensaje','token'); end if;
  select * into v_lote from lotes where client_id=v_cli and estado='cliente' order by inicio_envio limit 1 for update;
  if not found then
    return jsonb_build_object('ok',false,'mensaje','Ahora mismo no tiene ninguna lista pendiente de aprobar.'); end if;
  a := reunvo_aprobar_lote_cliente(v_lote.id);
  perform reunvo_ciclo_lotes();   -- encadena el siguiente lote de inmediato
  return jsonb_build_object('ok',true,'inicio_envio',a.inicio,'inicio_motivo',a.motivo,
    'adelantado', a.inicio < v_lote.inicio_envio,
    'mensaje','Lista aprobada ('||a.empresas||' empresas). Envíos a partir del '||to_char(a.inicio,'DD/MM')||
              case a.motivo when 'aprobacion' then ' (7 días tras su aprobación).'
                            when 'fin_en_curso' then ' (cuando termine la lista en curso).' else '.' end);
end $function$;

-- «Aprobar todas»: todas las listas pendientes del cliente
CREATE OR REPLACE FUNCTION public.client_aprobar_todas(p_token text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare v_cli uuid; l record; a record; v_listas int := 0; v_emp int := 0; v_ini date;
begin
  select id into v_cli from clients where panel_token = p_token and status='active';
  if v_cli is null then return jsonb_build_object('ok',false,'mensaje','token'); end if;
  for l in select id from lotes where client_id = v_cli and estado = 'cliente' order by inicio_envio for update loop
    a := reunvo_aprobar_lote_cliente(l.id);
    if a.inicio is not null then
      v_listas := v_listas + 1; v_emp := v_emp + a.empresas; v_ini := least(coalesce(v_ini, a.inicio), a.inicio);
    end if;
  end loop;
  if v_listas = 0 then
    return jsonb_build_object('ok',false,'mensaje','Ahora mismo no tiene ninguna lista pendiente de aprobar.'); end if;
  perform reunvo_ciclo_lotes();
  return jsonb_build_object('ok',true,'listas',v_listas,'empresas',v_emp,'inicio_envio',v_ini,
    'mensaje','Aprobadas '||v_emp||' empresas. Envíos a partir del '||to_char(v_ini,'DD/MM')||
              ', al ritmo diario de su plan. Puede deshacerlo mientras no haya empezado el envío.');
end $function$;
revoke execute on function public.client_aprobar_todas(text) from public;
grant execute on function public.client_aprobar_todas(text) to anon, authenticated;

-- «Deshacer aprobación»: mientras no haya empezado y sin ningún envío
CREATE OR REPLACE FUNCTION public.client_desaprobar_todas(p_token text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare v_cli uuid; n int;
begin
  select id into v_cli from clients where panel_token = p_token and status='active';
  if v_cli is null then return jsonb_build_object('ok',false,'mensaje','token'); end if;
  update lotes l set estado = 'cliente', cerrado_cliente_at = null, adelantado = false, inicio_motivo = null,
         inicio_envio = coalesce(l.inicio_original, l.inicio_envio), aprobado_at = null
   where l.client_id = v_cli and l.estado in ('guille','listo') and l.cerrado_cliente_at is not null
     and not coalesce(l.aprobado_auto,false)
     and l.inicio_envio > (now() at time zone 'Europe/Madrid')::date
     and not exists (select 1 from companies co join campaigns ca on ca.company_id = co.id
                      where co.lote_id = l.id and ca.client_id = v_cli::text);
  get diagnostics n = row_count;
  if n = 0 then
    return jsonb_build_object('ok',false,'mensaje','No hay ninguna aprobación que se pueda deshacer: el envío ya ha empezado o la lista se aprobó automáticamente.'); end if;
  return jsonb_build_object('ok',true,'listas',n,'mensaje','Aprobación deshecha. La lista vuelve a estar pendiente de su aprobación.');
end $function$;
revoke execute on function public.client_desaprobar_todas(text) from public;
grant execute on function public.client_desaprobar_todas(text) to anon, authenticated;
commit;

-- client_panel: añade lote.puede_deshacer (resto igual que en 16)
begin;
CREATE OR REPLACE FUNCTION public.client_panel(p_token text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare c record; v jsonb; v_lote uuid; v_curso uuid; t record;
begin
  select * into c from clients where panel_token = p_token and status='active';
  if not found then return jsonb_build_object('error','token'); end if;

  select l.id into v_lote from lotes l
   where l.client_id=c.id
     and (l.estado='cliente' or (l.estado in ('guille','listo') and l.inicio_envio > current_date))
   order by case l.estado when 'cliente' then 0 else 1 end, l.inicio_envio limit 1;
  select l.id into v_curso from lotes l where l.client_id=c.id and l.estado='enviando' order by l.inicio_envio limit 1;
  if v_lote is null then v_lote := v_curso; end if;
  if v_curso = v_lote then v_curso := null; end if;

  select * into t from client_tokens where client_id = c.id::text;

  select jsonb_build_object(
    'cliente', jsonb_build_object('name', coalesce(nullif(btrim(c.nombre_comercial),''), c.name, c.company), 'plan', c.plan,
                                  'epd', coalesce(c.emails_per_day,10)),
    'gmail', jsonb_build_object(
      'conectado', (t.refresh_token is not null and t.refresh_token <> ''),
      'proveedor', coalesce(to_jsonb(t)->>'proveedor','google'),
      'cuenta', t.gmail_email,
      'caducado', (coalesce(to_jsonb(t)->>'estado','ok') = 'caducada'
                   or (coalesce(to_jsonb(t)->>'proveedor','google') = 'google'
                       and t.token_expiry is not null and t.token_expiry < now()))),
    'kpis', jsonb_build_object(
      'contactadas', (select count(distinct cp.company_id) from campaigns cp where cp.client_id=c.id::text),
      'aperturas',   (select count(distinct e.company_id) from email_events e where e.client_id=c.id and e.event_type='open'),
      -- Cola = todas las empresas asignadas pendientes de envío, de todas sus listas
      'en_cola',     (select count(*) from companies co where co.assigned_client_id=c.id
                       and co.status='pilot_pending' and not coalesce(co.excluded_by_client,false)
                       and not exists (select 1 from campaigns ca where ca.company_id=co.id and ca.client_id=c.id::text)),
      'cupo_mes',    coalesce((select l.objetivo from lotes l where l.id=v_lote),
                              coalesce(c.emails_per_day,10) * coalesce(c.cola_objetivo_dias,20)),
      'dossiers_cap', 10,
      'dossiers_usados', (select count(*) from dossier_requests d where d.client_id=c.id
                             and d.requested_at >= date_trunc('month', now()))),
    'stats', jsonb_build_object(
      'facturacion_media', (select round(avg(co.revenue_eur)/1000.0,1) from companies co
                             join campaigns cp on cp.company_id=co.id
                            where cp.client_id=c.id::text and co.revenue_eur is not null),
      'sectores', (select coalesce(jsonb_agg(jsonb_build_object('s',s,'n',n) order by n desc),'[]'::jsonb)
                   from (select co.sector_simplified s, count(*) n from companies co join campaigns cp on cp.company_id=co.id
                         where cp.client_id=c.id::text and co.sector_simplified is not null group by 1 order by 2 desc limit 6) x),
      'ciudades', (select coalesce(jsonb_agg(jsonb_build_object('s',s,'n',n) order by n desc),'[]'::jsonb)
                   from (select co.locality s, count(*) n from companies co join campaigns cp on cp.company_id=co.id
                         where cp.client_id=c.id::text and co.locality is not null group by 1 order by 2 desc limit 6) x)),
    'target', jsonb_build_object('region', c.target_region, 'sector', c.target_sector,
      'rev_min', round(c.target_revenue_min/1000.0), 'rev_max', round(c.target_revenue_max/1000.0),
      'metric', coalesce(c.target_metric,'revenue'),
      'min_meur', round(coalesce(c.target_min_eur, c.target_revenue_min*1000)/1e6, 2),
      'max_meur', round(coalesce(c.target_max_eur, c.target_revenue_max*1000)/1e6, 2),
      'cnae', to_jsonb(c.target_cnae), 'ccaa', c.target_ccaa,
      'ccaas', to_jsonb(coalesce(c.target_ccaas, case when c.target_ccaa is null then null else array[c.target_ccaa] end)),
      'provincias', to_jsonb(c.target_provincias), 'edad_min', c.target_edad_min),
    'target_pendiente', (select jsonb_build_object('region',t2.region,'sector',t2.sector,
        'rev_min',t2.rev_min,'rev_max',t2.rev_max,'fecha',t2.requested_at,
        'metric',t2.metric,'min_meur',round(t2.min_eur/1e6,2),'max_meur',round(t2.max_eur/1e6,2),
        'cnae',to_jsonb(t2.cnae),'ccaa',t2.ccaa,
        'ccaas',to_jsonb(coalesce(t2.ccaas, case when t2.ccaa is null then null else array[t2.ccaa] end)),
        'provincias',to_jsonb(t2.provincias),'edad_min',t2.edad_min)
       from target_requests t2 where t2.client_id=c.id and t2.status='pendiente'
       order by t2.requested_at desc limit 1),
    'aprobacion', (select coalesce(jsonb_agg(jsonb_build_object(
        'company_id', co.id, 'empresa', co.company_name, 'sector', co.sector_simplified,
        'localidad', co.locality, 'excluida', false, 'lista', l.periodo, 'inicio', l.inicio_envio)
        order by l.inicio_envio nulls last, co.company_name),'[]'::jsonb)
      from companies co left join lotes l on l.id = co.lote_id
      where co.assigned_client_id = c.id and co.status='pilot_pending'
        and not coalesce(co.excluded_by_client,false)
        and not exists (select 1 from campaigns ca where ca.company_id=co.id and ca.client_id=c.id::text)),
    'contactadas', (select coalesce(jsonb_agg(jsonb_build_object(
        'company_id', co.id, 'empresa', co.company_name, 'sector', co.sector_simplified, 'localidad', co.locality,
        'dossier_pedido', exists(select 1 from dossier_requests d where d.company_id=co.id and d.client_id=c.id))
        order by co.company_name),'[]'::jsonb)
      from companies co join campaigns cp on cp.company_id=co.id where cp.client_id=c.id::text),
    'dossiers', (select coalesce(jsonb_agg(jsonb_build_object(
        'id', d.id, 'empresa', d.company_name, 'fecha', d.requested_at, 'status', d.status,
        'delivered_at', d.delivered_at,
        'tiene_pdf', (d.status in ('listo','entregado') and coalesce(d.pdf_base64,'') <> ''))
        order by d.requested_at desc),'[]'::jsonb)
      from dossier_requests d where d.client_id=c.id),
    'lote', (select to_jsonb(x) from (
       select l.periodo, l.estado, l.limite_cliente, l.objetivo,
              case when l.estado = 'cliente' and coalesce(c.flujo_v2,false)
                   then reunvo_dia_envio(greatest(l.inicio_envio, coalesce(reunvo_fin_envios(l.id), l.inicio_envio)), c.dias_envio)
                   else l.inicio_envio end as inicio_envio,
              case when l.estado = 'cliente' and coalesce(c.flujo_v2,false)
                   then case when reunvo_fin_envios(l.id) > l.inicio_envio then 'fin_en_curso' else 'fecha_fijada' end
                   else l.inicio_motivo end as inicio_motivo,
              (l.cerrado_cliente_at at time zone 'Europe/Madrid')::date as aprobada_el,
              coalesce(l.adelantado,false) as adelantado,
              coalesce(l.aprobado_auto,false) as aprobado_auto,
              coalesce(c.flujo_v2,false) as flujo_v2,
              -- «Deshacer aprobación»: aprobada por el cliente (no automática), aún sin empezar y sin ningún envío
              (l.estado in ('guille','listo') and l.cerrado_cliente_at is not null and not coalesce(l.aprobado_auto,false)
               and l.inicio_envio > (now() at time zone 'Europe/Madrid')::date
               and not exists (select 1 from companies co join campaigns ca on ca.company_id = co.id
                                where co.lote_id = l.id and ca.client_id = c.id::text)) as puede_deshacer,
              (l.estado not in ('enviando','agotado')
               and (l.estado = 'cliente' or not coalesce(c.flujo_v2,false)
                    or not coalesce(c.bloquear_quitar_tras_aprobar,true))) as puede_quitar,
              (select count(*) from companies co where co.lote_id=l.id
                 and co.status='pilot_pending' and not coalesce(co.excluded_by_client,false)
                 and not exists (select 1 from campaigns ca where ca.company_id=co.id and ca.client_id=c.id::text)) as empresas,
              (select jsonb_build_object('periodo', l2.periodo,
                  'por_enviar', (select count(*) from companies co where co.lote_id=l2.id
                     and co.status='pilot_pending' and not coalesce(co.excluded_by_client,false)
                     and not exists (select 1 from campaigns ca where ca.company_id=co.id and ca.client_id=c.id::text)))
                 from lotes l2 where l2.id = v_curso) as en_curso,
              (select jsonb_build_object('periodo', l3.periodo, 'inicio_envio', l3.inicio_envio,
                      'adelantado', coalesce(l3.adelantado,false), 'inicio_motivo', l3.inicio_motivo,
                      'aprobado_auto', coalesce(l3.aprobado_auto,false),
                      'aprobada_el', (l3.cerrado_cliente_at at time zone 'Europe/Madrid')::date)
                 from lotes l3 where l3.client_id=c.id and l3.id <> l.id
                  and l3.estado in ('guille','listo') and l3.inicio_envio > current_date
                order by l3.inicio_envio limit 1) as aprobada
         from lotes l where l.id = v_lote) x)
  ) into v;
  return v;
end $function$;
commit;
-- Vuelta atrás: restaurar client_panel y client_lote_verificado desde reunvo_backup_funciones_v2 ([pre20]);
--   drop function client_aprobar_todas(text), client_desaprobar_todas(text), reunvo_aprobar_lote_cliente(uuid).
