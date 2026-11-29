-- 16 · PANEL v3. PROPUESTA, NO EJECUTADO. Requiere 06 y 15. Rama task/panel-mejoras.
--  1) Nombre comercial: clients.nombre_comercial (lo que ve el cliente arriba); clients.name sigue siendo la etiqueta interna.
--  2) Cola: todas las empresas asignadas al cliente pendientes de envío (todas sus listas), no solo la lista principal.
--  4) Varias comunidades: clients.target_ccaas y target_requests.ccaas (text[]); target_ccaa se mantiene (= la primera).
--  7) Dossier en el panel: client_dossier_pdf(token, id) devuelve el PDF si es de ese cliente.
begin;
-- Copia previa de las funciones que se sustituyen
insert into public.reunvo_backup_funciones_v2 (signatura, definicion)
select f.s || ' [pre16]', pg_get_functiondef(to_regprocedure(f.s))
  from (values ('public.client_panel(text)'),('public.client_request_target_v2(text,jsonb)'),
               ('public.reunvo_aplicar_target(text,uuid)'),('public.reunvo_elegible(public.companies,public.clients)')) f(s)
 where to_regprocedure(f.s) is not null
on conflict (signatura) do nothing;
alter table public.clients add column if not exists nombre_comercial text;
alter table public.clients add column if not exists target_ccaas text[];
alter table public.target_requests add column if not exists ccaas text[];
update public.clients set target_ccaas = array[target_ccaa] where target_ccaa is not null and target_ccaas is null;

-- Elegibilidad: la zona admite varias comunidades (si target_ccaas está vacío, la lógica de siempre)
CREATE OR REPLACE FUNCTION public.reunvo_elegible(co public.companies, c public.clients)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
  select
    reunvo_disponible(co.status, co.assigned_client_id, c.id, c.usa_reserva)
    and co.email_verified and co.contact_email is not null
    and co.shareholder_first is not null and co.sector_simplified is not null
    and (case when coalesce(c.target_region,'') = 'DEMO'
              then coalesce(co.region,'') = 'DEMO' else coalesce(co.region,'') <> 'DEMO' end)
    and (case
           when coalesce(cardinality(c.target_ccaas),0) > 0 then
             (co.ccaa_ine = any(c.target_ccaas)
              or (co.ccaa_ine is null and co.region in (select nombre from ccaa where codigo = any(c.target_ccaas))))
             and (coalesce(cardinality(c.target_provincias),0) = 0
                  or co.provincia_ine is null or co.provincia_ine = any(c.target_provincias)
                  -- una provincia marcada solo restringe su propia comunidad
                  or not exists (select 1 from provincias p where p.codigo = any(c.target_provincias)
                                  and p.ccaa = coalesce(co.ccaa_ine, (select codigo from ccaa where nombre = co.region))))
           when c.target_ccaa is not null then
             coalesce(co.ccaa_ine = c.target_ccaa,
                      co.region = (select nombre from ccaa where codigo = c.target_ccaa))
             and (coalesce(cardinality(c.target_provincias),0) = 0
                  or co.provincia_ine is null or co.provincia_ine = any(c.target_provincias))
           else c.target_region is null or c.target_region = 'DEMO' or co.region = c.target_region
         end)
    and (case
           when coalesce(cardinality(c.target_cnae),0) > 0 then
             case when co.cnae is not null then
               exists (select 1 from unnest(c.target_cnae) x
                        where left(co.cnae,2) = x
                           or exists (select 1 from cnae2009 d where d.padre = x and d.codigo = left(co.cnae,2)))
             else
               co.sector_simplified in (select d.sector_simplified from cnae2009 d
                                         where d.codigo = any(c.target_cnae) or d.padre = any(c.target_cnae))
             end
           else c.target_sector is null or co.sector_simplified = c.target_sector
         end)
    and (case coalesce(c.target_metric,'revenue')
           when 'result' then
             co.result_eur is null
             or ((c.target_min_eur is null or co.result_eur >= c.target_min_eur)
                 and (c.target_max_eur is null or co.result_eur <= c.target_max_eur))
           else
             en_tramo(co.revenue_eur, coalesce(c.target_min_eur/1000, c.target_revenue_min), coalesce(c.target_max_eur/1000, c.target_revenue_max))
         end)
    and (c.target_edad_min is null or co.dg_fecha_nacimiento is null
         or co.dg_fecha_nacimiento <= current_date - make_interval(years => c.target_edad_min))
    and not exists (select 1 from campaigns ca where ca.company_id = co.id and ca.client_id = c.id::text)
    and reunvo_libre_para(co, c.id)
    and not reunvo_empresa_restringida(co, c.id);
$function$;
revoke execute on function public.reunvo_elegible(public.companies, public.clients) from public, anon, authenticated;

-- Solicitud de target con varias comunidades (acepta también el formato antiguo con «ccaa»)
CREATE OR REPLACE FUNCTION public.client_request_target_v2(p_token text, p_target jsonb)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare v uuid; v_metric text; v_min numeric; v_max numeric; v_ccaas text[]; v_prov text[];
        v_cnae text[]; v_edad int; v_choca text; v_mal text; x text;
begin
  select id into v from clients where panel_token = p_token and status = 'active';
  if v is null then return jsonb_build_object('error','token'); end if;
  if reunvo_target_tope(v) then return jsonb_build_object('ok',false,'mensaje','Ha enviado varias solicitudes hoy. Escríbanos y lo vemos juntos.'); end if;

  v_metric := coalesce(nullif(p_target->>'metric',''),'revenue');
  if v_metric not in ('revenue','result') then
    return jsonb_build_object('ok',false,'mensaje','Elija facturación o resultado.'); end if;
  begin
    v_min  := nullif(p_target->>'min_meur','')::numeric * 1e6;
    v_max  := nullif(p_target->>'max_meur','')::numeric * 1e6;
    v_edad := nullif(p_target->>'edad_min','')::int;
  exception when others then
    return jsonb_build_object('ok',false,'mensaje','Revise las cifras: solo números.');
  end;
  if v_metric = 'revenue' and (coalesce(v_min,0) < 0 or coalesce(v_max,0) < 0) then
    return jsonb_build_object('ok',false,'mensaje','La facturación no puede ser negativa.'); end if;
  if v_min is not null and v_max is not null and v_min > v_max then
    return jsonb_build_object('ok',false,'mensaje','El mínimo es mayor que el máximo.'); end if;
  if v_edad is not null and (v_edad < 18 or v_edad > 100) then
    return jsonb_build_object('ok',false,'mensaje','La edad mínima debe estar entre 18 y 100 años.'); end if;

  if jsonb_typeof(p_target->'ccaas') = 'array' then
    select coalesce(array_agg(distinct e),'{}') into v_ccaas from jsonb_array_elements_text(p_target->'ccaas') e where e <> '';
  else
    v_ccaas := case when nullif(p_target->>'ccaa','') is null then '{}'::text[] else array[p_target->>'ccaa'] end;
  end if;
  select string_agg(e, ', ') into v_mal from unnest(v_ccaas) e where not exists (select 1 from ccaa where codigo = e);
  if v_mal is not null then return jsonb_build_object('ok',false,'mensaje','Comunidad no válida.'); end if;
  select coalesce(array_agg(e),'{}') into v_prov from jsonb_array_elements_text(coalesce(p_target->'provincias','[]')) e;
  select string_agg(e, ', ') into v_mal from unnest(v_prov) e
   where not exists (select 1 from provincias p where p.codigo = e and p.ccaa = any(v_ccaas));
  if v_mal is not null then
    return jsonb_build_object('ok',false,'mensaje','Provincia fuera de las comunidades elegidas.'); end if;
  select coalesce(array_agg(e),'{}') into v_cnae from jsonb_array_elements_text(coalesce(p_target->'cnae','[]')) e;
  select string_agg(e, ', ') into v_mal from unnest(v_cnae) e where not exists (select 1 from cnae2009 d where d.codigo = e);
  if v_mal is not null then return jsonb_build_object('ok',false,'mensaje','Sector no válido: '||v_mal); end if;

  foreach x in array v_ccaas loop
    v_choca := reunvo_choca_zona(v, x, v_metric, v_min, v_max);
    exit when v_choca is not null;
  end loop;
  if v_choca is not null then
    insert into target_requests (client_id, requested_at, status, meta)
    values (v, now(), 'rechazada_zona', jsonb_build_object('origen','panel_v3'));
    return jsonb_build_object('ok',false,'mensaje',v_choca); end if;

  update target_requests set status='sustituida' where client_id = v and status = 'pendiente';
  insert into target_requests (client_id, region, sector, rev_min, rev_max, requested_at, status,
                               metric, min_eur, max_eur, cnae, ccaa, ccaas, provincias, edad_min, meta)
  values (v,
          (select string_agg(nombre, ', ' order by nombre) from ccaa where codigo = any(v_ccaas)),
          (select string_agg(titulo, ' / ') from cnae2009 where codigo = any(v_cnae)),
          case when v_metric='revenue' then v_min/1e6 end, case when v_metric='revenue' then v_max/1e6 end,
          now(), 'pendiente', v_metric, v_min, v_max, nullif(v_cnae,'{}'), v_ccaas[1], nullif(v_ccaas,'{}'),
          nullif(v_prov,'{}'), v_edad, jsonb_build_object('origen','panel_v3'));
  return jsonb_build_object('ok',true,'mensaje','Solicitud enviada. La revisaremos y se la confirmaremos.');
end $function$;

-- Aplicar target: copia también la lista de comunidades
CREATE OR REPLACE FUNCTION public.reunvo_aplicar_target(p_token text, p_request_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare t record; v_min numeric; v_max numeric; v_aviso text := null; v_choca text; x text; v_ccaas text[];
begin
  if not public.reunvo_es_admin(p_token) then
    return jsonb_build_object('ok',false,'mensaje','unauthorized'); end if;
  select * into t from target_requests where id = p_request_id;
  if not found then return jsonb_build_object('ok',false,'mensaje','no existe'); end if;
  if t.status <> 'pendiente' then
    return jsonb_build_object('ok',false,'mensaje','ya estaba '||t.status); end if;

  if t.metric is not null then
    v_ccaas := coalesce(t.ccaas, case when t.ccaa is null then null else array[t.ccaa] end);
    foreach x in array coalesce(v_ccaas, '{}'::text[]) loop
      v_choca := reunvo_choca_zona(t.client_id, x, t.metric, t.min_eur, t.max_eur);
      exit when v_choca is not null;
    end loop;
    if v_choca is not null then return jsonb_build_object('ok',false,'mensaje',v_choca); end if;
    update clients
       set target_metric = t.metric, target_min_eur = t.min_eur, target_max_eur = t.max_eur,
           target_cnae = t.cnae, target_ccaas = v_ccaas, target_ccaa = v_ccaas[1], target_provincias = t.provincias,
           target_edad_min = t.edad_min,
           target_region = coalesce(t.region, target_region),
           target_sector = case when t.cnae is null then null else target_sector end,
           target_revenue_min = case when t.metric='revenue' then t.min_eur/1000 end,
           target_revenue_max = case when t.metric='revenue' then t.max_eur/1000 end
     where id = t.client_id;
    update target_requests set status='aplicada' where id = p_request_id;
    return jsonb_build_object('ok',true,'mensaje','Target aplicado.');
  end if;

  v_min := case when t.rev_min is null then null else t.rev_min * 1000 end;
  v_max := case when t.rev_max is null then null else t.rev_max * 1000 end;
  if coalesce(t.rev_min,0) > 1000 or coalesce(t.rev_max,0) > 1000 then
    v_aviso := 'Las cifras parecen estar ya en miles, no en M€. Comprueba antes de crear el lote.';
  end if;
  update clients
     set target_region = coalesce(nullif(trim(t.region),''), target_region),
         target_sector = nullif(trim(t.sector),''), target_revenue_min = v_min, target_revenue_max = v_max
   where id = t.client_id;
  update target_requests set status='aplicada' where id = p_request_id;
  return jsonb_build_object('ok',true,
    'aplicado', jsonb_build_object('region',t.region,'sector',t.sector,'rev_min_miles',v_min,'rev_max_miles',v_max),
    'aviso', v_aviso,
    'mensaje','Target aplicado: '||coalesce(t.region,'cualquier región')
      ||coalesce(' · '||nullif(trim(t.sector),''),'')||coalesce(' · '||t.rev_min||'-'||t.rev_max||' M€',''));
end $function$;

-- PDF del dossier para el propio cliente
CREATE OR REPLACE FUNCTION public.client_dossier_pdf(p_token text, p_id uuid)
 RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
  select coalesce(
    (select jsonb_build_object('ok', true, 'filename', coalesce(d.pdf_filename, 'Dossier.pdf'), 'pdf_base64', d.pdf_base64)
       from dossier_requests d join clients c on c.id = d.client_id
      where c.panel_token = p_token and c.status = 'active' and d.id = p_id
        and d.status in ('listo','entregado') and coalesce(d.pdf_base64,'') <> ''),
    jsonb_build_object('ok', false, 'mensaje', 'Este dossier aún no está disponible.'));
$function$;
revoke execute on function public.client_dossier_pdf(text, uuid) from public;
grant execute on function public.client_dossier_pdf(text, uuid) to anon, authenticated;
commit;

-- client_panel v3: nombre comercial, cola completa, varias comunidades y dossier descargable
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
-- Vuelta atrás: restaurar client_panel, client_request_target_v2, reunvo_aplicar_target y reunvo_elegible desde
-- reunvo_backup_funciones_v2 (se guardan al aplicar) y drop function client_dossier_pdf(text, uuid).
