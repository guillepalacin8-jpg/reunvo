-- 39 · Bloqueo por dominio para que un cliente no escriba a empresas que ya conoce (16-dic).
-- APLICADO en producción el 16-dic (~17:45 Madrid) con el sí de Guillem en el chat de app 7. md5 de reunvo_lote_diario tras aplicar: d9c229158f669f552e9ff3d53cfafcef.
-- Fuera de 9:00-10:00 Madrid (R11). Antes de aplicar: md5(pg_get_functiondef('public.reunvo_lote_diario'))
-- debe ser 8a117e49dfd19d6206bb185b771195f7; si no, parar.
-- Las listas de dominios NO van en este repo: se cargan aparte con reunvo_bloqueo_alta().
--
-- Qué hace
--  1. bloqueo_dominios (client_id, dominio, categoria): un dominio puede tener varias categorías.
--  2. bloqueo_recontactar: lista blanca. Solo anula respondio_2026; nunca cliente_mandato, vendida ni baja
--     (ni comprador_inversor, asesor_proveedor o contacto_otro: no estaba pedido y es lo prudente).
--     bloqueo_dominios.recontactar_desde (date): mientras hoy < esa fecha, bloquea siempre (gana a la lista
--     blanca). Desde esa fecha, solo deja de bloquear si la categoría es respondio_2026.
--  3. reunvo_bloqueo_categoria(cliente, web, email): la categoría que bloquea, o null. Mira el dominio
--     de la web y el del email, normalizados con reunvo_dominio_clave (los genéricos tipo gmail.com
--     de dominios_no_agrupables nunca bloquean).
--  4. reunvo_bloqueo_alta / reunvo_recontactar_alta: RPC para cargar (n8n, orquestador). Solo service_role.
--     Rechazan dominios genéricos o vacíos y los devuelven en 'rechazados'. ON CONFLICT: se puede repetir.
--  5. reunvo_lote_diario: en cada llamada (antes de mirar día y cupo), pasa a no_contactar (con bloqueo_motivo y aviso en
--     avisos_guillem) toda empresa del cliente en cola, aprobada o no, con dominio bloqueado; y además
--     la excluye del SELECT. Devuelve 'bloqueadas_hoy'. reunvo_mantener_colas repone el hueco.
--  6. reunvo_admin_bloqueos(token): lo que pinta panel_admin.html en «Bloqueadas por dominio».
begin;

create table if not exists public.bloqueo_dominios (
  client_id    uuid not null default '2c749255-e0fa-4987-8163-9895dedb395d'::uuid references public.clients(id),
  dominio      text not null check (dominio = public.reunvo_dominio(dominio)),
  categoria    text not null check (categoria in ('cliente_mandato','vendida','comprador_inversor',
                                                  'asesor_proveedor','baja','contacto_otro','respondio_2026')),
  origen       text not null,
  fecha_ultima date,
  recontactar_desde date,
  cargado_at   timestamptz not null default now(),
  primary key (client_id, dominio, categoria)
);
alter table public.bloqueo_dominios enable row level security;   -- sin políticas: solo service_role

create table if not exists public.bloqueo_recontactar (
  client_id  uuid not null default '2c749255-e0fa-4987-8163-9895dedb395d'::uuid references public.clients(id),
  dominio    text not null check (dominio = public.reunvo_dominio(dominio)),
  origen     text not null,
  cargado_at timestamptz not null default now(),
  primary key (client_id, dominio)
);
alter table public.bloqueo_recontactar enable row level security;
revoke all on public.bloqueo_dominios, public.bloqueo_recontactar from anon, authenticated;

alter table public.companies add column if not exists bloqueo_motivo text;
alter table public.companies add column if not exists bloqueo_at timestamptz;

create or replace function public.reunvo_bloqueo_categoria(p_client uuid, p_domain text, p_email text)
 returns text language sql stable security definer set search_path to 'public'
as $$
  select b.categoria
    from bloqueo_dominios b
   where b.client_id = p_client
     and b.dominio in (reunvo_dominio_clave(p_domain),
                       reunvo_dominio_clave(split_part(btrim(coalesce(p_email,'')), '@', 2)))
     and not (b.categoria = 'respondio_2026'
              and case when b.recontactar_desde is not null
                       then (now() at time zone 'Europe/Madrid')::date >= b.recontactar_desde
                       else exists (select 1 from bloqueo_recontactar r
                                     where r.client_id = b.client_id and r.dominio = b.dominio) end)
   order by array_position(array['cliente_mandato','vendida','baja','comprador_inversor',
                                 'asesor_proveedor','contacto_otro','respondio_2026'], b.categoria)
   limit 1;
$$;

create or replace function public.reunvo_bloqueo_alta(p_dominios text[], p_categoria text, p_origen text,
    p_fecha date default null, p_client uuid default '2c749255-e0fa-4987-8163-9895dedb395d'::uuid,
    p_recontactar_desde date default null)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $$
declare v_n int; v_rech jsonb;
begin
  if coalesce(btrim(p_origen),'') = '' then raise exception 'origen obligatorio'; end if;
  select coalesce(jsonb_agg(d), '[]'::jsonb) into v_rech
    from unnest(p_dominios) d where reunvo_dominio_clave(d) is null;
  insert into bloqueo_dominios (client_id, dominio, categoria, origen, fecha_ultima, recontactar_desde)
  select distinct p_client, reunvo_dominio_clave(d), p_categoria, p_origen, p_fecha, p_recontactar_desde
    from unnest(p_dominios) d where reunvo_dominio_clave(d) is not null
  on conflict (client_id, dominio, categoria) do update
    set fecha_ultima = greatest(bloqueo_dominios.fecha_ultima, excluded.fecha_ultima),
        -- la fecha de recontacto solo se alarga, nunca se acorta sin querer
        recontactar_desde = greatest(bloqueo_dominios.recontactar_desde, excluded.recontactar_desde);
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'categoria', p_categoria, 'cargados', v_n, 'rechazados', v_rech);
end $$;

create or replace function public.reunvo_recontactar_alta(p_dominios text[], p_origen text,
    p_client uuid default '2c749255-e0fa-4987-8163-9895dedb395d'::uuid)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $$
declare v_n int; v_rech jsonb;
begin
  if coalesce(btrim(p_origen),'') = '' then raise exception 'origen obligatorio'; end if;
  select coalesce(jsonb_agg(d), '[]'::jsonb) into v_rech
    from unnest(p_dominios) d where reunvo_dominio_clave(d) is null;
  insert into bloqueo_recontactar (client_id, dominio, origen)
  select distinct p_client, reunvo_dominio_clave(d), p_origen
    from unnest(p_dominios) d where reunvo_dominio_clave(d) is not null
  on conflict (client_id, dominio) do nothing;
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'cargados', v_n, 'rechazados', v_rech);
end $$;

create or replace function public.reunvo_admin_bloqueos(p_token text)
 returns jsonb language plpgsql stable security definer set search_path to 'public'
as $$
begin
  if not reunvo_es_admin(p_token) then return jsonb_build_object('error','token'); end if;
  return jsonb_build_object(
    'por_categoria', (select coalesce(jsonb_object_agg(categoria, n), '{}'::jsonb)
                        from (select categoria, count(*) n from bloqueo_dominios group by 1) x),
    'recontactar', (select count(*) from bloqueo_recontactar),
    'sacadas', (select coalesce(jsonb_agg(jsonb_build_object(
                  'empresa', co.company_name, 'cliente', coalesce(cl.name, cl.company),
                  'motivo', co.bloqueo_motivo, 'fecha', co.bloqueo_at) order by co.bloqueo_at desc), '[]'::jsonb)
                  from (select * from companies where bloqueo_at > now() - interval '30 days'
                         order by bloqueo_at desc limit 200) co
                  left join clients cl on cl.id = co.assigned_client_id));
end $$;

revoke all on function public.reunvo_bloqueo_categoria(uuid,text,text) from public, anon, authenticated;
revoke all on function public.reunvo_bloqueo_alta(text[],text,text,date,uuid,date) from public, anon, authenticated;
revoke all on function public.reunvo_recontactar_alta(text[],text,uuid) from public, anon, authenticated;
grant execute on function public.reunvo_bloqueo_categoria(uuid,text,text) to service_role;
grant execute on function public.reunvo_bloqueo_alta(text[],text,text,date,uuid,date) to service_role;
grant execute on function public.reunvo_recontactar_alta(text[],text,uuid) to service_role;
revoke all on function public.reunvo_admin_bloqueos(text) from public;
grant execute on function public.reunvo_admin_bloqueos(text) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.reunvo_lote_diario(p_client_id uuid, p_max integer DEFAULT NULL::integer, p_forzar boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c record; v_lote jsonb; v_cap int; v_hoy int; v_sin_aprobar int; v_dow int;
        v_futuro int; v_en_cliente int; v_frenadas int; v_bloq int := 0;
begin
  select * into c from clients where id = p_client_id;
  if not found then return jsonb_build_object('modo','ninguno','motivo','cliente_no_existe','empresas','[]'::jsonb); end if;
  if c.status <> 'active' then return jsonb_build_object('modo','ninguno','motivo','cliente_inactivo','empresas','[]'::jsonb); end if;
  if c.envio_pausado then return jsonb_build_object('modo','ninguno','motivo','pausado_por_el_cliente','empresas','[]'::jsonb); end if;
  if c.html_template is null then return jsonb_build_object('modo','ninguno','motivo','sin_plantilla','empresas','[]'::jsonb); end if;
  -- 39 (16-dic): bloqueo por dominio. Va antes de días y cupo: se aplica en cada llamada.
  -- Saca de la cola, aunque esté aprobada, toda empresa del cliente cuyo dominio (web o email) esté en bloqueo_dominios. Queda en no_contactar con su motivo y un aviso.
  with x as (
    select co.id, reunvo_bloqueo_categoria(p_client_id, co.domain, co.contact_email) as cat
      from companies co
     where co.assigned_client_id = p_client_id and co.status = 'pilot_pending'
       and not exists (select 1 from campaigns ca where ca.company_id = co.id and ca.client_id = p_client_id::text)),
  b as (
    update companies co set status = 'no_contactar', bloqueo_motivo = x.cat, bloqueo_at = now()
      from x where co.id = x.id and x.cat is not null
    returning co.id, x.cat)
  insert into avisos_guillem(tipo, client_id, company_id, texto)
  select 'bloqueo_dominio', p_client_id, b.id, 'No sale: dominio bloqueado (' || b.cat || ').' from b;
  get diagnostics v_bloq = row_count;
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
      and reunvo_bloqueo_categoria(p_client_id, co.domain, co.contact_email) is null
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
      'bloqueadas_hoy', v_bloq, 'empresas','[]'::jsonb);
  end if;

  return jsonb_build_object('modo', c.modo_envio, 'motivo','ok',
    'cliente', coalesce(c.name, c.company), 'cupo_restante_hoy', v_cap,
    'dias_aprobacion', c.dias_aprobacion, 'bloqueadas_hoy', v_bloq, 'empresas', v_lote);
end;$function$;

commit;
