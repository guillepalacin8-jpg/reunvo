-- 13 · ETIQUETAS MÚLTIPLES POR EMPRESA (sustituye a «una cohorte por empresa»). PROPUESTA, NO EJECUTADO.
-- Requiere 10. Una empresa puede estar en varias etiquetas (export de M&A + export avanzado «edad 60+», etc.).
-- `cohortes` sigue siendo el catálogo de etiquetas; la relación va en cohorte_empresa. companies.cohorte_id queda
-- sin uso (se rellena la tabla nueva con lo que hubiera). Interno: nada de esto aparece en textos para clientes.
begin;
create table if not exists public.cohorte_empresa (
  cohorte_id uuid not null references public.cohortes(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  creada_at timestamptz not null default now(),
  primary key (cohorte_id, company_id));
alter table public.cohorte_empresa enable row level security;
create index if not exists cohorte_empresa_company_idx on public.cohorte_empresa (company_id);
insert into public.cohorte_empresa (cohorte_id, company_id)
  select cohorte_id, id from public.companies where cohorte_id is not null on conflict do nothing;
comment on column public.companies.cohorte_id is 'Sin uso desde 13: ver cohorte_empresa';

drop function if exists public.reunvo_importar_sabi(text, uuid, text, text, jsonb);
-- p_asignar = true: además de etiquetar, pone como dueño al cliente las libres (export principal).
-- p_asignar = false: solo etiqueta (export avanzado para comparar); no crea empresas nuevas ni toca dueños.
CREATE OR REPLACE FUNCTION public.reunvo_importar_sabi(p_token text, p_client uuid, p_lote text, p_etiqueta text,
                                                        p_filtros jsonb DEFAULT '{}', p_asignar boolean DEFAULT true)
 RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare v_coh uuid; v_filas int; v_sin_nif int; v_nuevas int := 0; v_duenio int := 0; v_grupo int := 0; v_otro int; v_ya int;
        v_etiq int; v_no_estan int;
begin
  if not reunvo_es_admin(p_token) then raise exception 'unauthorized'; end if;
  if not exists (select 1 from clients where id = p_client) then raise exception 'cliente no existe'; end if;
  select count(*), count(*) filter (where coalesce(btrim(nif),'') = '') into v_filas, v_sin_nif from import_sabi where lote = p_lote;
  if v_filas = 0 then raise exception 'lote % vacío', p_lote; end if;
  perform reunvo_lock_duenio();

  -- La etiqueta se reutiliza si ya existe para ese cliente con el mismo nombre
  select id into v_coh from cohortes where client_id = p_client and nombre = p_etiqueta;
  if v_coh is null then
    insert into cohortes(client_id, nombre, origen, filtros) values (p_client, p_etiqueta, p_lote, coalesce(p_filtros,'{}')) returning id into v_coh;
  end if;

  create temp table _imp on commit drop as
    select distinct on (upper(btrim(nif))) upper(btrim(nif)) nif_n, s.*
      from import_sabi s where s.lote = p_lote and coalesce(btrim(s.nif),'') <> ''
     order by upper(btrim(nif)), s.cargado_at desc;

  if p_asignar then
    insert into companies (company_name, nif, locality, postal_code, address, provincia_ine, ccaa_ine, region, cnae,
           sector_simplified, activity_description, revenue_eur, result_eur, fin_year, domain, contact_email,
           shareholder_first, shareholder_last, num_shareholders, shareholder_pct, dg_fecha_nacimiento, criterio_sabi,
           status, decisor_source)
    select i.company_name, i.nif_n, i.locality, i.postal_code, i.address, i.provincia_ine, i.ccaa_ine, i.region, i.cnae,
           i.sector_simplified, i.activity_description, i.revenue_eur, i.result_eur, i.fin_year, nullif(btrim(i.domain),''),
           nullif(lower(btrim(i.contact_email)),''), i.shareholder_first, i.shareholder_last, i.num_shareholders, i.shareholder_pct,
           i.dg_fecha_nacimiento, i.criterio_sabi, 'pending', 'sabi:' || p_lote
      from _imp i where not exists (select 1 from companies co where upper(btrim(co.nif)) = i.nif_n);
    get diagnostics v_nuevas = row_count;
  end if;

  -- SABI solo rellena campos vacíos de las existentes (nunca sobrescribe)
  update companies co set
         dg_fecha_nacimiento = coalesce(co.dg_fecha_nacimiento, i.dg_fecha_nacimiento),
         shareholder_first = coalesce(co.shareholder_first, i.shareholder_first),
         shareholder_last = coalesce(co.shareholder_last, i.shareholder_last),
         revenue_eur = coalesce(co.revenue_eur, i.revenue_eur), result_eur = coalesce(co.result_eur, i.result_eur),
         fin_year = coalesce(co.fin_year, i.fin_year), cnae = coalesce(co.cnae, i.cnae),
         provincia_ine = coalesce(co.provincia_ine, i.provincia_ine), ccaa_ine = coalesce(co.ccaa_ine, i.ccaa_ine),
         domain = coalesce(co.domain, nullif(btrim(i.domain),'')), criterio_sabi = coalesce(co.criterio_sabi, i.criterio_sabi)
    from _imp i where upper(btrim(co.nif)) = i.nif_n;

  -- Etiqueta para todas las empresas del lote que existen (varias etiquetas por empresa)
  insert into cohorte_empresa (cohorte_id, company_id)
    select v_coh, co.id from companies co join _imp i on upper(btrim(co.nif)) = i.nif_n
  on conflict do nothing;
  get diagnostics v_etiq = row_count;
  select count(*) into v_no_estan from _imp i where not exists (select 1 from companies co where upper(btrim(co.nif)) = i.nif_n);

  create temp table _cand on commit drop as
    select co.*, exists (select 1 from campaigns ca where ca.company_id = co.id and ca.client_id = p_client::text) ya_contactada,
           reunvo_libre_para(co, p_client) libre
      from companies co join _imp i on upper(btrim(co.nif)) = i.nif_n;
  select count(*) filter (where ya_contactada), count(*) filter (where not libre and not ya_contactada) into v_ya, v_otro from _cand;

  if p_asignar then
    update companies co set cliente_id_asignado = p_client, asignada_desde = now(), asignada_hasta = null
      from _cand c where co.id = c.id and c.libre and not c.ya_contactada and co.status = 'pending'
       and (co.cliente_id_asignado is null or not reunvo_vigente(co.asignada_hasta, co.asignada_desde));
    get diagnostics v_duenio = row_count;

    with d as (select id, nif, reunvo_dominio(domain) dom, lower(contact_email) em from companies
                where cliente_id_asignado = p_client and asignada_hasta is null and asignada_desde >= now() - interval '1 minute'),
         o2 as (select id, nif, reunvo_dominio(domain) dom, lower(contact_email) em, domain from companies where cliente_id_asignado is null),
         g as (select o2.id from o2 join d on o2.nif = d.nif and o2.id <> d.id where o2.nif is not null
               union select o2.id from o2 join d on o2.dom = d.dom and o2.id <> d.id where o2.dom is not null and reunvo_dominio_clave(o2.domain) is not null
               union select o2.id from o2 join d on o2.em = d.em and o2.id <> d.id where o2.em is not null)
    update companies co set cliente_id_asignado = p_client, asignada_desde = now(), asignada_hasta = null
      from g where co.id = g.id and co.cliente_id_asignado is null;
    get diagnostics v_grupo = row_count;
  end if;

  return jsonb_build_object('etiqueta', p_etiqueta, 'etiqueta_id', v_coh, 'asignar', p_asignar, 'filas', v_filas, 'sin_nif', v_sin_nif,
    'nif_distintos', (select count(*) from _imp), 'nuevas', v_nuevas, 'etiquetadas', v_etiq, 'no_estan_en_base', case when p_asignar then 0 else v_no_estan end,
    'duenio_asignado', v_duenio, 'grupo_asignado', v_grupo, 'de_otro_cliente', v_otro, 'ya_contactadas', v_ya);
end $function$;
revoke execute on function public.reunvo_importar_sabi(text, uuid, text, text, jsonb, boolean) from public, anon, authenticated;

-- Respuesta por etiqueta (una empresa cuenta en cada etiqueta que tenga). Solo envíos reales.
create or replace view public.reunvo_respuesta_etiqueta with (security_invoker = true) as
  with env as (select distinct ca.client_id, ca.company_id from campaigns ca where ca.status = 'sent'),
       resp as (select distinct er.company_id,
                       bool_or(er.reply_class is distinct from 'autorespuesta') respondio,
                       bool_or(er.reply_class in ('vende_interesado','compra_interesado','vende_futuro')) positiva
                  from email_replies er group by er.company_id)
  select e.client_id, coalesce(ch.nombre, '(sin etiqueta)') etiqueta,
         count(*) enviadas,
         count(*) filter (where r.respondio) respondieron,
         count(*) filter (where r.positiva) positivas,
         round(100.0 * count(*) filter (where r.respondio) / nullif(count(*),0), 1) tasa_respuesta_pct
    from env e
    left join cohorte_empresa ce on ce.company_id = e.company_id
    left join cohortes ch on ch.id = ce.cohorte_id and ch.client_id::text = e.client_id
    left join resp r on r.company_id = e.company_id
   group by 1, 2;
revoke all on public.reunvo_respuesta_etiqueta from anon, authenticated;

-- La vista por segmento (10) pasa a leer las etiquetas de la tabla nueva
create or replace view public.reunvo_respuesta_segmento with (security_invoker = true) as
  select ca.client_id,
         coalesce(ch.nombre, '(sin etiqueta)') cohorte,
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
    left join cohorte_empresa ce on ce.company_id = co.id
    left join cohortes ch on ch.id = ce.cohorte_id
    left join email_replies er on er.company_id = ca.company_id and (er.client_id is null or er.client_id::text = ca.client_id)
   where ca.status = 'sent'
   group by 1,2,3,4;
revoke all on public.reunvo_respuesta_segmento from anon, authenticated;
commit;
