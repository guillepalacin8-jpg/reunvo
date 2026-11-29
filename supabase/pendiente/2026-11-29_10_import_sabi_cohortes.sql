-- 10 · IMPORTACIÓN DE SABI CON DUEÑO AL CARGAR + COHORTES PARA MEDIR RESPUESTA. APLICADO el 29-nov.
-- Uso:
--  1) Cargar el CSV de SABI en public.import_sabi (editor de tablas de Supabase → Import CSV), con una etiqueta
--     común en `lote` (p. ej. 'sabi_ma_2026-12'). Importes en MILES de euros, igual que companies.revenue_eur.
--  2) select reunvo_importar_sabi(<token_admin>, <client_id>, 'sabi_ma_2026-12', 'SABI M&A dic-26', '{"filtros":"…"}');
--     → crea la cohorte, inserta las empresas nuevas (status pending), y pone como dueño al cliente las que estén
--     libres (reserva sin plazo: caduca a los 12 meses si no hay envío; con el primer envío, 12 meses desde ahí).
--     Las que ya son de otro cliente o ya recibieron correo de este cliente se cuentan y no se tocan.
--  3) Las nuevas siguen el camino de siempre (enriquecimiento de email, verificación, lotes y aprobación).
-- Requiere 06. Interno: nada de esto aparece en textos para clientes.
begin;
create table if not exists public.cohortes (
  id uuid primary key default gen_random_uuid(),
  client_id uuid references public.clients(id),
  nombre text not null,
  origen text not null,                 -- etiqueta del lote de import_sabi o 'historico'
  filtros jsonb not null default '{}',  -- filtros del export (texto libre de SABI)
  creada_at timestamptz not null default now());
alter table public.cohortes enable row level security;
alter table public.companies add column if not exists cohorte_id uuid references public.cohortes(id);
create index if not exists companies_cohorte_idx on public.companies (cohorte_id) where cohorte_id is not null;

create table if not exists public.import_sabi (
  lote text not null, nif text, company_name text, locality text, postal_code text, address text,
  provincia_ine text, ccaa_ine text, region text, cnae text, sector_simplified text, activity_description text,
  revenue_eur bigint, result_eur bigint, fin_year int, domain text, contact_email text, telephone text,
  shareholder_first text, shareholder_last text, num_shareholders int, shareholder_pct numeric,
  dg_fecha_nacimiento date, criterio_sabi text, cargado_at timestamptz not null default now());
alter table public.import_sabi enable row level security;
create index if not exists import_sabi_lote_idx on public.import_sabi (lote);

CREATE OR REPLACE FUNCTION public.reunvo_importar_sabi(p_token text, p_client uuid, p_lote text, p_nombre text, p_filtros jsonb DEFAULT '{}')
 RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare v_coh uuid; v_filas int; v_sin_nif int; v_nuevas int; v_duenio int; v_grupo int; v_otro int; v_ya int;
begin
  if not reunvo_es_admin(p_token) then raise exception 'unauthorized'; end if;
  if not exists (select 1 from clients where id = p_client) then raise exception 'cliente no existe'; end if;
  select count(*), count(*) filter (where coalesce(btrim(nif),'') = '') into v_filas, v_sin_nif from import_sabi where lote = p_lote;
  if v_filas = 0 then raise exception 'lote % vacío', p_lote; end if;
  perform reunvo_lock_duenio();

  insert into cohortes(client_id, nombre, origen, filtros) values (p_client, p_nombre, p_lote, coalesce(p_filtros,'{}')) returning id into v_coh;

  -- Fila única por NIF dentro del lote
  create temp table _imp on commit drop as
    select distinct on (upper(btrim(nif))) upper(btrim(nif)) nif_n, s.*
      from import_sabi s where s.lote = p_lote and coalesce(btrim(s.nif),'') <> ''
     order by upper(btrim(nif)), s.cargado_at desc;

  -- 1) Nuevas (NIF que no existe)
  insert into companies (company_name, nif, locality, postal_code, address, provincia_ine, ccaa_ine, region, cnae,
         sector_simplified, activity_description, revenue_eur, result_eur, fin_year, domain, contact_email,
         shareholder_first, shareholder_last, num_shareholders, shareholder_pct, dg_fecha_nacimiento, criterio_sabi,
         status, cohorte_id, decisor_source)
  select i.company_name, i.nif_n, i.locality, i.postal_code, i.address, i.provincia_ine, i.ccaa_ine, i.region, i.cnae,
         i.sector_simplified, i.activity_description, i.revenue_eur, i.result_eur, i.fin_year, nullif(btrim(i.domain),''),
         nullif(lower(btrim(i.contact_email)),''), i.shareholder_first, i.shareholder_last, i.num_shareholders, i.shareholder_pct,
         i.dg_fecha_nacimiento, i.criterio_sabi, 'pending', v_coh, 'sabi:' || p_lote
    from _imp i where not exists (select 1 from companies co where upper(btrim(co.nif)) = i.nif_n);
  get diagnostics v_nuevas = row_count;

  -- Existentes: la primera cohorte no se pisa, y SABI solo rellena campos vacíos (nunca sobrescribe)
  update companies co set cohorte_id = coalesce(co.cohorte_id, v_coh),
         dg_fecha_nacimiento = coalesce(co.dg_fecha_nacimiento, i.dg_fecha_nacimiento),
         shareholder_first = coalesce(co.shareholder_first, i.shareholder_first),
         shareholder_last = coalesce(co.shareholder_last, i.shareholder_last),
         revenue_eur = coalesce(co.revenue_eur, i.revenue_eur), result_eur = coalesce(co.result_eur, i.result_eur),
         fin_year = coalesce(co.fin_year, i.fin_year), cnae = coalesce(co.cnae, i.cnae),
         provincia_ine = coalesce(co.provincia_ine, i.provincia_ine), ccaa_ine = coalesce(co.ccaa_ine, i.ccaa_ine),
         domain = coalesce(co.domain, nullif(btrim(i.domain),'')), criterio_sabi = coalesce(co.criterio_sabi, i.criterio_sabi)
    from _imp i where upper(btrim(co.nif)) = i.nif_n;

  -- Clasificación de las filas del lote
  create temp table _cand on commit drop as
    select co.*, exists (select 1 from campaigns ca where ca.company_id = co.id and ca.client_id = p_client::text) ya_contactada,
           reunvo_libre_para(co, p_client) libre
      from companies co join _imp i on upper(btrim(co.nif)) = i.nif_n;
  select count(*) filter (where ya_contactada), count(*) filter (where not libre and not ya_contactada) into v_ya, v_otro from _cand;

  -- 2) Dueño = cliente para las libres, no contactadas y en pool (pending)
  update companies co set cliente_id_asignado = p_client, asignada_desde = now(), asignada_hasta = null
    from _cand c where co.id = c.id and c.libre and not c.ya_contactada and co.status = 'pending'
     and (co.cliente_id_asignado is null or not reunvo_vigente(co.asignada_hasta, co.asignada_desde));
  get diagnostics v_duenio = row_count;

  -- 3) Mismo dueño para las filas del mismo grupo (NIF, dominio agrupable o email) que siguen sin dueño
  with d as (select id, nif, reunvo_dominio(domain) dom, lower(contact_email) em from companies
              where cliente_id_asignado = p_client and asignada_hasta is null and asignada_desde >= now() - interval '1 minute'),
       o2 as (select id, nif, reunvo_dominio(domain) dom, lower(contact_email) em, domain from companies where cliente_id_asignado is null),
       g as (select o2.id from o2 join d on o2.nif = d.nif and o2.id <> d.id where o2.nif is not null
             union select o2.id from o2 join d on o2.dom = d.dom and o2.id <> d.id where o2.dom is not null and reunvo_dominio_clave(o2.domain) is not null
             union select o2.id from o2 join d on o2.em = d.em and o2.id <> d.id where o2.em is not null)
  update companies co set cliente_id_asignado = p_client, asignada_desde = now(), asignada_hasta = null
    from g where co.id = g.id and co.cliente_id_asignado is null;
  get diagnostics v_grupo = row_count;

  return jsonb_build_object('cohorte', v_coh, 'filas', v_filas, 'sin_nif', v_sin_nif, 'nif_distintos', (select count(*) from _imp),
    'nuevas', v_nuevas, 'duenio_asignado', v_duenio, 'grupo_asignado', v_grupo,
    'de_otro_cliente', v_otro, 'ya_contactadas', v_ya);
end $function$;
revoke execute on function public.reunvo_importar_sabi(text, uuid, text, text, jsonb) from public, anon, authenticated;

-- Respuesta por segmento (cohorte + rasgos del decisor). Solo envíos reales (status = sent).
create or replace view public.reunvo_respuesta_segmento with (security_invoker = true) as
  select ca.client_id,
         coalesce(ch.nombre, '(sin cohorte)') cohorte,
         case when co.dg_fecha_nacimiento is null then 'desconocida'
              when co.dg_fecha_nacimiento <= (ca.created_at::date - interval '60 years') then '60+' else '<60' end edad_admin,
         case when co.shareholder_first is null and co.shareholder_last is null then 'desconocido'
              when accionista_es_sociedad(co.shareholder_first, co.shareholder_last) then 'sociedad' else 'persona_fisica' end propietario,
         count(distinct ca.company_id) enviadas,
         count(distinct er.company_id) filter (where er.reply_class is distinct from 'autorespuesta') respondieron,
         count(distinct er.company_id) filter (where er.reply_class in ('vende_interesado','compra_interesado','vende_futuro')) positivas,
         round(100.0 * count(distinct er.company_id) filter (where er.reply_class is distinct from 'autorespuesta')
               / nullif(count(distinct ca.company_id),0), 1) tasa_respuesta_pct
    from campaigns ca
    join companies co on co.id = ca.company_id
    left join cohortes ch on ch.id = co.cohorte_id
    left join email_replies er on er.company_id = ca.company_id and (er.client_id is null or er.client_id::text = ca.client_id)  -- client_id va vacío en email_replies
   where ca.status = 'sent'
   group by 1,2,3,4;
revoke all on public.reunvo_respuesta_segmento from anon, authenticated;
commit;
