-- 39 · VUELTA ATRÁS. Restaura reunvo_lote_diario tal como estaba el 16-dic (md5 8a117e49dfd19d6206bb185b771195f7)
-- y quita lo que añade el 39. El orden importa: primero la función, porque la versión 39 llama a reunvo_bloqueo_categoria.
-- Las empresas que el 39 pasó a no_contactar NO vuelven solas a la cola: si hiciera falta, revisar antes
--   select id, bloqueo_motivo, bloqueo_at from companies where bloqueo_motivo is not null limit 200;
-- y devolverlas a mano a pilot_pending con el sí de Guillem.
begin;

CREATE OR REPLACE FUNCTION public.reunvo_lote_diario(p_client_id uuid, p_max integer DEFAULT NULL::integer, p_forzar boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c record; v_lote jsonb; v_cap int; v_hoy int; v_sin_aprobar int; v_dow int;
        v_futuro int; v_en_cliente int; v_frenadas int;
begin
  select * into c from clients where id = p_client_id;
  if not found then return jsonb_build_object('modo','ninguno','motivo','cliente_no_existe','empresas','[]'::jsonb); end if;
  if c.status <> 'active' then return jsonb_build_object('modo','ninguno','motivo','cliente_inactivo','empresas','[]'::jsonb); end if;
  if c.envio_pausado then return jsonb_build_object('modo','ninguno','motivo','pausado_por_el_cliente','empresas','[]'::jsonb); end if;
  if c.html_template is null then return jsonb_build_object('modo','ninguno','motivo','sin_plantilla','empresas','[]'::jsonb); end if;
  -- 33 (15-dic): días sin envío del cliente (pausa de Navidad). Va antes de p_forzar: forzar no la salta.
  if (now() at time zone 'Europe/Madrid')::date = any(coalesce(c.fechas_sin_envio, '{}'::date[])) then return jsonb_build_object('modo','ninguno','motivo','fecha_sin_envio','fecha',(now() at time zone 'Europe/Madrid')::date,'empresas','[]'::jsonb); end if;

  v_dow := extract(isodow from now())::int;
  if not p_forzar and not (v_dow = any(c.dias_envio)) then
    return jsonb_build_object('modo','ninguno','motivo','dia_no_habil',
      'dia', v_dow, 'dias_envio', to_jsonb(c.dias_envio), 'empresas','[]'::jsonb); end if;

  v_cap := coalesce(c.emails_per_day, 10);
  select count(*) into v_hoy from campaigns
   where client_id = p_client_id::text and created_at >= date_trunc('day', now());
  v_cap := greatest(v_cap - v_hoy, 0);
  if v_cap = 0 then return jsonb_build_object('modo','ninguno','motivo','cupo_diario_agotado','empresas','[]'::jsonb); end if;
  if p_max is not null and p_max > 0 then v_cap := least(v_cap, p_max); end if;

  select coalesce(jsonb_agg(to_jsonb(x)), '[]'::jsonb) into v_lote from (
    select co.id as company_id, co.company_name, co.contact_email, co.shareholder_first,
           co.shareholder_last, co.gender_prefix, co.locality, co.country,
           co.activity_description, co.sector_simplified, co.revenue_eur, co.assigned_at
    from companies co
    join lotes lo on lo.id = co.lote_id
    where co.assigned_client_id = p_client_id
      and lo.client_id = p_client_id
      and co.status = 'pilot_pending'
      and not coalesce(co.excluded_by_client, false)
      and co.contact_email is not null and co.email_verified
      and co.shareholder_first is not null and co.sector_simplified is not null
      and en_tramo(co.revenue_eur, c.target_revenue_min, c.target_revenue_max)
      and lo.estado in ('listo','enviando') and lo.inicio_envio <= current_date
      and (c.modo_envio = 'borrador' or co.envio_aprobado)
      -- 🔴 NO SALE, sea cual sea el modo, salvo que esté aprobada a mano.
      -- Antes, en modo borrador esto no se miraba: 14 de 243 borradores salieron con defecto.
      and (co.envio_aprobado or not exists (
            select 1 from unnest(saludo_alertas(co.shareholder_first, co.shareholder_last,
                                                co.contact_email, co.gender_prefix)) t
             where t like '🔴%'))
      and not exists (select 1 from campaigns ca
                       where ca.company_id = co.id and ca.client_id = p_client_id::text
                         and coalesce(ca.status,'') <> 'error')
      and split_part(lower(co.contact_email),'@',2) !~ '(^|\.)(invalid|test|example|localhost)$'
      and split_part(lower(co.contact_email),'@',2) !~ '^example\.'
      and co.email_mx_ok is not false
      and not reunvo_suprimido(co.contact_email, p_client_id)
      and (coalesce(c.target_region,'') = 'DEMO' or coalesce(co.region,'') <> 'DEMO')
    order by co.assigned_at nulls last, co.id
    limit v_cap) x;

  if jsonb_array_length(v_lote) = 0 then
    select count(*) into v_futuro from companies co join lotes lo on lo.id=co.lote_id
     where co.assigned_client_id=p_client_id and co.status='pilot_pending'
       and not coalesce(co.excluded_by_client,false)
       and lo.estado in ('listo','enviando') and lo.inicio_envio > current_date;
    select count(*) into v_en_cliente from companies co join lotes lo on lo.id=co.lote_id
     where co.assigned_client_id=p_client_id and co.status='pilot_pending'
       and not coalesce(co.excluded_by_client,false) and lo.estado='cliente';
    select count(*) into v_sin_aprobar from companies co join lotes lo on lo.id=co.lote_id
     where co.assigned_client_id=p_client_id and co.status='pilot_pending'
       and not coalesce(co.excluded_by_client,false) and co.contact_email is not null
       and co.email_verified and co.shareholder_first is not null
       and co.sector_simplified is not null and not co.envio_aprobado
       and lo.estado in ('listo','enviando') and lo.inicio_envio <= current_date;

    return jsonb_build_object('modo',c.modo_envio,
      'motivo', case
        when v_sin_aprobar > 0 and c.modo_envio='envio' then 'pendientes_de_revision'
        when v_futuro > 0 then 'lote_aun_no_empieza'
        when v_en_cliente > 0 then 'lote_en_manos_del_cliente'
        else 'nada_elegible' end,
      'cliente',coalesce(c.name,c.company),
      'sin_aprobar',v_sin_aprobar,'en_lote_futuro',v_futuro,'en_puerta_del_cliente',v_en_cliente,
      'proxima_fecha',(select min(lo.inicio_envio) from lotes lo
                        where lo.client_id=p_client_id and lo.estado in ('listo','enviando','guille','cliente')
                          and lo.inicio_envio > current_date),
      'empresas','[]'::jsonb);
  end if;

  return jsonb_build_object('modo', c.modo_envio, 'motivo','ok',
    'cliente', coalesce(c.name, c.company), 'cupo_restante_hoy', v_cap,
    'dias_aprobacion', c.dias_aprobacion, 'empresas', v_lote);
end;$function$;

drop function if exists public.reunvo_admin_bloqueos(text);
drop function if exists public.reunvo_recontactar_alta(text[],text,uuid);
drop function if exists public.reunvo_bloqueo_alta(text[],text,text,date,uuid,date);
drop function if exists public.reunvo_bloqueo_categoria(uuid,text,text);
drop table if exists public.bloqueo_recontactar;
drop table if exists public.bloqueo_dominios;
-- Las columnas companies.bloqueo_motivo y bloqueo_at se dejan: guardan el rastro de lo sacado.
commit;
