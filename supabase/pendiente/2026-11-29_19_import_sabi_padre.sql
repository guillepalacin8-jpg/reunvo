-- 19 · IMPORT SABI POR BLOQUES (exports con los filtros del padre). PROPUESTA, NO EJECUTADO. Necesita el «sí» de Guillem.
-- Requiere 10 y 13 (import_sabi, cohortes, cohorte_empresa, reunvo_importar_sabi) y 15 (índice de dominio).
-- 1) import_sabi admite el CSV limpio tal cual (columnas nuevas en texto: la conversión se hace dentro, sin romper la carga).
-- 2) companies gana columnas para no perder datos de SABI.
-- 3) reunvo_importar_sabi_bloque: procesa como mucho p_max NIF pendientes del lote (opcionalmente de un fichero) y los
--    marca procesados. Se llama en bucle hasta que devuelve pendientes = 0. Cada llamada es corta e independiente.
--    · NIF nuevo: entra con todo (status pending, sector y región derivados de CNAE y CCAA).
--    · NIF existente: solo rellena campos vacíos (coalesce), nunca pisa; y solo si no tiene campañas ni otro dueño vigente.
--    · p_asignar: dueño = p_client para las libres en pending (y su grupo NIF/dominio/email), como 13.
--    · No borra nada ni toca lotes.
-- Importes: revenue_miles del CSV = miles de €, misma unidad que companies.revenue_eur (en_tramo compara con
-- target_min_eur/1000). Se copia sin convertir.
-- Uso (cada llamada con statement_timeout de 60 s):
--   select reunvo_importar_sabi_bloque(<token_admin>, <id_cliente_MA>, 'sabi_ma_padre_2026-11-29',
--          'sabi_ma_filtros_padre_2026-11', '{"filtros":"…"}', true, null, 7000);   -- repetir hasta pendientes = 0
begin;
-- 1) Columnas del CSV limpio
alter table public.import_sabi
  add column if not exists revenue_miles numeric,
  add column if not exists shareholder_name text,
  add column if not exists shareholder_type text,
  add column if not exists shareholder_also_manager text,
  add column if not exists csh_name text,
  add column if not exists president text,
  add column if not exists director text,
  add column if not exists legal_form text,
  add column if not exists empleados text,
  add column if not exists fecha_constitucion text,
  add column if not exists estado_sabi text,
  add column if not exists cnae_2025 text,
  add column if not exists consolidacion text,
  add column if not exists fichero text,
  add column if not exists procesado_at timestamptz;
create index if not exists import_sabi_pend_idx on public.import_sabi (lote, fichero, nif) where procesado_at is null;

-- 2) Columnas nuevas en companies
alter table public.companies
  add column if not exists empleados integer,
  add column if not exists fecha_constitucion date,
  add column if not exists estado_sabi text,
  add column if not exists shareholder_type text,
  add column if not exists shareholder_name text,
  add column if not exists shareholder_also_manager text,
  add column if not exists cnae_2025 text,
  add column if not exists telephone text,
  add column if not exists president text,
  add column if not exists director text,
  add column if not exists legal_form text,
  add column if not exists csh_name text,
  add column if not exists consolidacion text;
-- Búsqueda por NIF normalizado (la que usan las funciones de import)
create index if not exists companies_nif_n_idx on public.companies (upper(btrim(nif))) where nif is not null;

-- Conversión tolerante de texto a fecha / entero (null si no se entiende)
CREATE OR REPLACE FUNCTION public.reunvo_txt_fecha(t text) RETURNS date LANGUAGE plpgsql IMMUTABLE AS $f$
begin
  t := btrim(t);
  if t is null or t = '' then return null; end if;
  if t ~ '^\d{4}-\d{2}-\d{2}' then return left(t,10)::date; end if;
  if t ~ '^\d{1,2}/\d{1,2}/\d{4}$' then return to_date(t, 'DD/MM/YYYY'); end if;
  if t ~ '^\d{4}$' then return make_date(t::int, 1, 1); end if;
  return null;
exception when others then return null;
end $f$;
CREATE OR REPLACE FUNCTION public.reunvo_txt_int(t text) RETURNS integer LANGUAGE plpgsql IMMUTABLE AS $f$
begin
  t := replace(replace(btrim(t), '.', ''), ',', '');
  if t ~ '^-?\d{1,9}$' then return t::int; end if;
  return null;
end $f$;
revoke execute on function public.reunvo_txt_fecha(text), public.reunvo_txt_int(text) from public, anon, authenticated;

-- 3) Import por bloques
CREATE OR REPLACE FUNCTION public.reunvo_importar_sabi_bloque(p_token text, p_client uuid, p_lote text, p_etiqueta text,
    p_filtros jsonb DEFAULT '{}', p_asignar boolean DEFAULT false, p_fichero text DEFAULT null, p_max int DEFAULT 7000)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare v_coh uuid; v_bloque int; v_nuevas int := 0; v_enriq int := 0; v_etiq int := 0; v_duenio int := 0; v_grupo int := 0;
        v_otro int := 0; v_ya int := 0; v_pend int; v_sin_nif int; t0 timestamptz := clock_timestamp();
begin
  if not reunvo_es_admin(p_token) then raise exception 'unauthorized'; end if;
  if not exists (select 1 from clients where id = p_client) then raise exception 'cliente no existe'; end if;
  if p_max is null or p_max < 1 or p_max > 10000 then raise exception 'p_max entre 1 y 10000'; end if;
  perform reunvo_lock_duenio();

  select id into v_coh from cohortes where client_id = p_client and nombre = p_etiqueta;
  if v_coh is null then
    insert into cohortes(client_id, nombre, origen, filtros) values (p_client, p_etiqueta, p_lote, coalesce(p_filtros,'{}')) returning id into v_coh;
  end if;

  -- Filas sin NIF: se marcan y no se importan
  update import_sabi set procesado_at = now()
   where lote = p_lote and procesado_at is null and coalesce(btrim(nif),'') = ''
     and (p_fichero is null or fichero = p_fichero);
  get diagnostics v_sin_nif = row_count;

  -- Bloque: hasta p_max NIF pendientes (una fila por NIF; si hay repetidas, la más reciente)
  create temp table _imp on commit drop as
    select distinct on (upper(btrim(s.nif))) upper(btrim(s.nif)) nif_n, s.ctid rid, s.*,
           (select nombre from ccaa where codigo = s.ccaa_ine) region_n,
           (select d.sector_simplified from cnae2009 d where d.codigo = left(s.cnae, 2)) sector_n
      from import_sabi s
     where s.ctid = any (array(select x.ctid from import_sabi x
                                where x.lote = p_lote and x.procesado_at is null and (p_fichero is null or x.fichero = p_fichero)
                                order by x.nif limit p_max))
     order by upper(btrim(s.nif)), s.cargado_at desc;
  get diagnostics v_bloque = row_count;
  create index on _imp (nif_n);
  analyze _imp;

  -- Empresas del bloque que ya existen
  create temp table _ex on commit drop as
    select co.id, i.nif_n,
           exists (select 1 from campaigns ca where ca.company_id = co.id) con_campania,
           (co.cliente_id_asignado is not null and co.cliente_id_asignado <> p_client
            and reunvo_vigente(co.asignada_hasta, co.asignada_desde)) otro_duenio
      from _imp i join companies co on upper(btrim(co.nif)) = i.nif_n and co.nif is not null;

  -- Nuevas: entran con todo
  if p_asignar then
    insert into companies (company_name, nif, locality, postal_code, provincia_ine, ccaa_ine, region, cnae, sector_simplified,
           activity_description, revenue_eur, fin_year, domain, telephone, shareholder_first, shareholder_last, shareholder_name,
           shareholder_type, shareholder_also_manager, num_shareholders, shareholder_pct, csh_name, president, director,
           legal_form, empleados, fecha_constitucion, estado_sabi, cnae_2025, consolidacion, country, status, decisor_source)
    select i.company_name, i.nif_n, i.locality, i.postal_code, i.provincia_ine, i.ccaa_ine, i.region_n, i.cnae, i.sector_n,
           i.activity_description, round(i.revenue_miles)::bigint, i.fin_year, nullif(lower(btrim(i.domain)),''),
           nullif(btrim(i.telephone),''), i.shareholder_first, i.shareholder_last, i.shareholder_name,
           i.shareholder_type, i.shareholder_also_manager, i.num_shareholders, i.shareholder_pct, i.csh_name, i.president, i.director,
           i.legal_form, reunvo_txt_int(i.empleados), reunvo_txt_fecha(i.fecha_constitucion), i.estado_sabi, i.cnae_2025,
           i.consolidacion, 'España', 'pending', 'sabi:' || p_lote
      from _imp i where not exists (select 1 from _ex e where e.nif_n = i.nif_n);
    get diagnostics v_nuevas = row_count;
  end if;

  -- Existentes: solo huecos, y solo si no tienen campañas ni otro dueño vigente
  update companies co set
         locality = coalesce(co.locality, i.locality), postal_code = coalesce(co.postal_code, i.postal_code),
         provincia_ine = coalesce(co.provincia_ine, i.provincia_ine), ccaa_ine = coalesce(co.ccaa_ine, i.ccaa_ine),
         region = coalesce(co.region, i.region_n), cnae = coalesce(co.cnae, i.cnae),
         sector_simplified = coalesce(co.sector_simplified, i.sector_n),
         activity_description = coalesce(co.activity_description, i.activity_description),
         revenue_eur = coalesce(co.revenue_eur, round(i.revenue_miles)::bigint), fin_year = coalesce(co.fin_year, i.fin_year),
         domain = coalesce(co.domain, nullif(lower(btrim(i.domain)),'')), telephone = coalesce(co.telephone, nullif(btrim(i.telephone),'')),
         shareholder_first = coalesce(co.shareholder_first, i.shareholder_first),
         shareholder_last = coalesce(co.shareholder_last, i.shareholder_last),
         shareholder_name = coalesce(co.shareholder_name, i.shareholder_name),
         shareholder_type = coalesce(co.shareholder_type, i.shareholder_type),
         shareholder_also_manager = coalesce(co.shareholder_also_manager, i.shareholder_also_manager),
         num_shareholders = coalesce(co.num_shareholders, i.num_shareholders),
         shareholder_pct = coalesce(co.shareholder_pct, i.shareholder_pct),
         csh_name = coalesce(co.csh_name, i.csh_name), president = coalesce(co.president, i.president),
         director = coalesce(co.director, i.director), legal_form = coalesce(co.legal_form, i.legal_form),
         empleados = coalesce(co.empleados, reunvo_txt_int(i.empleados)),
         fecha_constitucion = coalesce(co.fecha_constitucion, reunvo_txt_fecha(i.fecha_constitucion)),
         estado_sabi = coalesce(co.estado_sabi, i.estado_sabi), cnae_2025 = coalesce(co.cnae_2025, i.cnae_2025),
         consolidacion = coalesce(co.consolidacion, i.consolidacion)
    from _ex e join _imp i on i.nif_n = e.nif_n
   where co.id = e.id and not e.con_campania and not e.otro_duenio;
  get diagnostics v_enriq = row_count;

  -- Etiqueta para medir respuesta
  insert into cohorte_empresa (cohorte_id, company_id)
    select v_coh, co.id from _imp i join companies co on upper(btrim(co.nif)) = i.nif_n and co.nif is not null
  on conflict do nothing;
  get diagnostics v_etiq = row_count;

  if p_asignar then
    create temp table _cand on commit drop as
      select co.id, upper(btrim(co.nif)) nif_n, reunvo_dominio(co.domain) dom, co.domain, lower(co.contact_email) em, co.status,
             co.cliente_id_asignado, co.asignada_hasta, co.asignada_desde,
             exists (select 1 from campaigns ca where ca.company_id = co.id and ca.client_id = p_client::text) ya_contactada,
             reunvo_libre_para(co, p_client) libre
        from _imp i join companies co on upper(btrim(co.nif)) = i.nif_n and co.nif is not null;
    select count(*) filter (where ya_contactada), count(*) filter (where not libre and not ya_contactada) into v_ya, v_otro from _cand;

    create temp table _asig on commit drop as select id, nif_n, dom, domain, em from _cand where false;
    with u as (
      update companies co set cliente_id_asignado = p_client, asignada_desde = now(), asignada_hasta = null
        from _cand c where co.id = c.id and c.libre and not c.ya_contactada and co.status = 'pending'
         and (co.cliente_id_asignado is null or not reunvo_vigente(co.asignada_hasta, co.asignada_desde))
      returning c.id, c.nif_n, c.dom, c.domain, c.em)
    insert into _asig select * from u;
    get diagnostics v_duenio = row_count;

    -- Mismo dueño para el resto del grupo (NIF, dominio agrupable, email) que siga sin dueño. Búsquedas por índice.
    with g as (
      select co.id from _asig d join companies co on upper(btrim(co.nif)) = d.nif_n and co.nif is not null and co.id <> d.id
       where co.cliente_id_asignado is null
      union
      select co.id from _asig d join companies co on reunvo_dominio(co.domain) = d.dom and co.id <> d.id
       where d.dom is not null and reunvo_dominio_clave(d.domain) is not null and co.cliente_id_asignado is null
      union
      select co.id from _asig d join companies co on lower(co.contact_email) = d.em and co.contact_email is not null and co.id <> d.id
       where d.em is not null and co.cliente_id_asignado is null)
    update companies co set cliente_id_asignado = p_client, asignada_desde = now(), asignada_hasta = null
      from g where co.id = g.id and co.cliente_id_asignado is null;
    get diagnostics v_grupo = row_count;
  end if;

  -- Marca el bloque (y las filas repetidas del mismo NIF)
  update import_sabi s set procesado_at = now()
   where s.lote = p_lote and s.procesado_at is null and upper(btrim(s.nif)) in (select nif_n from _imp);

  select count(*) into v_pend from import_sabi
   where lote = p_lote and procesado_at is null and (p_fichero is null or fichero = p_fichero);

  return jsonb_build_object('etiqueta', p_etiqueta, 'asignar', p_asignar, 'fichero', p_fichero,
    'bloque_nif', v_bloque, 'sin_nif', v_sin_nif, 'nuevas', v_nuevas, 'existentes', (select count(*) from _ex),
    'enriquecidas', v_enriq, 'existentes_con_campania_u_otro_duenio', (select count(*) from _ex where con_campania or otro_duenio),
    'etiquetadas', v_etiq, 'duenio_asignado', v_duenio, 'grupo_asignado', v_grupo,
    'de_otro_cliente', v_otro, 'ya_contactadas', v_ya, 'pendientes', v_pend,
    'segundos', round(extract(epoch from clock_timestamp() - t0)::numeric, 1));
end $function$;
revoke execute on function public.reunvo_importar_sabi_bloque(text, uuid, text, text, jsonb, boolean, text, int) from public, anon, authenticated;
commit;
-- Comprobación después de cada bloque (ligera):
--   select fichero, count(*) filter (where procesado_at is null) pendientes, count(*) total from import_sabi
--    where lote = 'sabi_ma_padre_2026-11-29' group by 1 order by 1;
-- Vuelta atrás (sin borrar empresas): drop function reunvo_importar_sabi_bloque(text, uuid, text, text, jsonb, boolean, text, int);
--   Las empresas importadas se identifican por decisor_source = 'sabi:sabi_ma_padre_2026-11-29'; el dueño asignado, por
--   cliente_id_asignado = M&A y asignada_desde de la fecha del import.
