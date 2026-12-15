-- 30 · Importación de resultados de Clay (universo M&A) a companies. BORRADOR v2, NO APLICADO. Aplicar el 30 y cada tanda
-- necesitan el sí de Guillem en el chat de la app que lo aplica. Sin datos de empresas en este fichero (repo público).
-- Decisión de Guillem (12-dic): a Clay solo van 3 columnas: «full name», «company domain» y «company name». No van ni id ni NIF,
-- así que el cruce de vuelta se hace por dominio y nombre dentro del universo M&A.
-- Columnas que se aceptan del CSV de Clay (se mapean por nombre al cargar): full_name, company_domain, company_name, email,
-- email_status (valid / catch-all / invalid / unknown / vacío), first_name, last_name, job_title y email_source.
-- Numeración: Guillem dice «tanda N» (1, 2, 3…). clay_import.tanda guarda N; companies.clay_lote guarda 61 + N (tanda 1 → 62),
-- porque los clay_lote 1-61 ya existen de lotes anteriores. Fijo dentro de reunvo_clay_aplicar.
-- Universo M&A = empresa con NIF en import_sabi del lote 'sabi_ma_padre_2026-11-29', ccaa_ine de las 4 CCAA, dueño nulo o M&A
-- (en cliente_id_asignado y en assigned_client_id), nunca DEMO y nunca del universo de Deale.

begin;
set local statement_timeout = '60s';
-- PASO 1 (una vez) · Índice para comprobar el lote del M&A por NIF (hoy no hay índice por NIF normalizado en import_sabi).
create index if not exists import_sabi_nif_n_idx on public.import_sabi (upper(btrim(nif))) where nif is not null;

-- PASO 2 (una vez) · Tabla de paso: guarda todo lo que llega de Clay, para auditar.
create table if not exists public.clay_import (
  tanda          integer not null,
  fila           integer not null,              -- orden en el CSV
  full_name      text,
  company_domain text,
  company_name   text,
  email          text,
  email_status   text,
  first_name     text,
  last_name      text,
  job_title      text,
  email_source   text,
  company_id     uuid,                          -- lo pone el cruce
  candidatas     integer,                       -- empresas del universo con ese dominio
  cargado_at     timestamptz not null default now(),
  aplicado_at    timestamptz,
  resultado      text,
  primary key (tanda, fila)
);
alter table public.clay_import enable row level security;   -- sin políticas: solo service_role

-- Nombre de empresa normalizado para desempatar: mayúsculas, sin tildes, sin forma jurídica ni signos.
create or replace function public.reunvo_nombre_empresa_n(p text) returns text language sql immutable as $$
  select nullif(btrim(regexp_replace(regexp_replace(
           translate(upper(coalesce(p,'')), 'ÁÉÍÓÚÜÑÀÈÌÒÙÇ', 'AEIOUUNAEIOUC'),
           '\m(S\.?\s?L\.?\s?U?|S\.?\s?A\.?\s?U?|S\.?\s?L\.?\s?L\.?|S\.?\s?COOP\.?|SOCIEDAD (LIMITADA|ANONIMA))\.?\M', ' ', 'g'),
           '[^A-Z0-9]+', ' ', 'g')), '');
$$;

-- PASO 3 (una vez) · Aplicación de una tanda.
--   Cruce: candidatas = universo M&A con reunvo_dominio(domain) = reunvo_dominio(company_domain).
--     1 candidata → esa. Más de 1 → la que tenga el mismo nombre normalizado; si sigue habiendo más de una, la del mismo
--     accionista (full_name = shareholder_first + shareholder_last, normalizado). Si sigue ambigua → 'ambiguo' y no se aplica.
--     0 candidatas → 'sin_match'.
--   Con empresa cruzada: SIEMPRE clay_lote = tanda y clay_enviado_at = now(), también sin email.
--   Email: nunca pisa un contact_email existente; nunca en empresas con campañas; invalid, vacío o mal formado → no se guarda.
--   email_verified = (status = 'valid'); email_mx_ok = status in ('valid','catch-all'). No cambia ni dueño ni status.
create or replace function public.reunvo_clay_aplicar(p_tanda integer, p_ma uuid) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare r jsonb;
begin
  create temp table _cand on commit drop as
    select i.fila, co.id, co.company_name, co.shareholder_first, co.shareholder_last, co.contact_email,
           exists (select 1 from campaigns ca where ca.company_id = co.id) con_campania
      from clay_import i
      join companies co on reunvo_dominio(co.domain) = reunvo_dominio(i.company_domain) and co.domain is not null
     where i.tanda = p_tanda and i.aplicado_at is null and coalesce(btrim(i.company_domain),'') <> ''
       and co.ccaa_ine in ('02','09','10','13') and coalesce(co.region,'') <> 'DEMO'
       and coalesce(co.decisor_source,'') not like 'sabi:sabi_deale_%'
       and (co.cliente_id_asignado is null or co.cliente_id_asignado = p_ma)
       and (co.assigned_client_id is null or co.assigned_client_id = p_ma)
       and exists (select 1 from import_sabi s where upper(btrim(s.nif)) = upper(btrim(co.nif)) and co.nif is not null
                    and s.lote = 'sabi_ma_padre_2026-11-29');

  -- Desempates sucesivos.
  create temp table _elegida on commit drop as
    with c1 as (select c.*, count(*) over (partition by c.fila) n1 from _cand c),
         c2 as (select c1.*, count(*) over (partition by c1.fila) n2 from c1 join clay_import i on i.tanda = p_tanda and i.fila = c1.fila
                 where c1.n1 = 1 or reunvo_nombre_empresa_n(c1.company_name) = reunvo_nombre_empresa_n(i.company_name)),
         c3 as (select c2.*, count(*) over (partition by c2.fila) n3 from c2 join clay_import i on i.tanda = p_tanda and i.fila = c2.fila
                 where c2.n2 = 1 or reunvo_nombre_empresa_n(coalesce(c2.shareholder_first,'')||' '||coalesce(c2.shareholder_last,''))
                                    = reunvo_nombre_empresa_n(i.full_name))
    select * from c3 where n3 = 1;

  update clay_import i set
      candidatas = (select count(*) from _cand c where c.fila = i.fila),
      company_id = e.id,
      resultado = case
        when e.id is null and exists (select 1 from _cand c where c.fila = i.fila) then 'ambiguo'
        when e.id is null then 'sin_match'
        when e.con_campania then 'ya_contactada'
        when e.contact_email is not null then 'ya_tenia_email'
        when coalesce(btrim(i.email),'') = '' then 'sin_email'
        when lower(coalesce(i.email_status,'')) = 'invalid' then 'email_invalido'
        when lower(btrim(i.email)) !~ '^[a-z0-9._%+''-]+@[a-z0-9.-]+\.[a-z]{2,}$'
          or split_part(lower(btrim(i.email)),'@',2) ~ '(^|\.)(invalid|test|example|localhost)$' then 'email_mal_formado'
        else 'email_ok' end
    from clay_import i0 left join _elegida e on e.fila = i0.fila
   where i.tanda = p_tanda and i.aplicado_at is null and i0.tanda = i.tanda and i0.fila = i.fila;

  -- Ninguna empresa puede recibir dos filas de la misma tanda: si pasa, ambas a 'ambiguo'.
  update clay_import i set resultado = 'ambiguo', company_id = null
   where i.tanda = p_tanda and i.aplicado_at is null and i.company_id in
         (select company_id from clay_import where tanda = p_tanda and company_id is not null group by 1 having count(*) > 1);

  update companies co set contact_email = lower(btrim(i.email)),
         email_verified = (lower(coalesce(i.email_status,'')) = 'valid'),
         email_mx_ok = (lower(coalesce(i.email_status,'')) in ('valid','catch-all'))
    from clay_import i
   where i.tanda = p_tanda and i.aplicado_at is null and i.resultado = 'email_ok'
     and co.id = i.company_id and co.contact_email is null;

  update companies co set clay_lote = 61 + p_tanda, clay_enviado_at = now()   -- tanda N de Guillem → clay_lote 61+N (1 → 62)
    from clay_import i
   where i.tanda = p_tanda and i.aplicado_at is null and co.id = i.company_id;

  update clay_import set aplicado_at = now() where tanda = p_tanda and aplicado_at is null;
  select jsonb_object_agg(resultado, n) into r from (select resultado, count(*) n from clay_import where tanda = p_tanda group by 1) x;
  return r;
end $$;
revoke all on function public.reunvo_clay_aplicar(integer, uuid) from public, anon, authenticated;
commit;

-- PASO 4 (cada tanda, con sí) · Carga y aplicación, en una sola transacción:
-- begin;
-- insert into clay_import(tanda, fila, full_name, company_domain, company_name, email, email_status, first_name, last_name, job_title, email_source)
-- values (<N>, 1, '...', '...', '...', '...', '...', '...', '...', '...', '...'), ...;
-- select reunvo_clay_aplicar(<N>, '<id_cliente_MA>');
-- commit;
-- Control (solo lectura): resultados por tipo; filas 'ambiguo' y 'sin_match' listadas aparte para Guillem; ninguna empresa
-- cambia de dueño. Las 50 empresas de la tanda deben quedar con clay_lote = 61 + N (salvo ambiguas y sin match).
-- AVISO OBLIGATORIO (norma de Guillem, 15-dic): en cuanto la tanda esté cargada y aplicada, avisar enseguida a Equipo 6
--   (session_014YvooAyNGHj24sfKRRkEJK) con el número de tanda y el resumen por resultado, para que irene la revise
--   ANTES de que Guillem apruebe en el panel. No se da la tanda por terminada sin ese aviso.
-- first_name/last_name de Clay NO pisan shareholder_first/last (el saludo sale del accionista de SABI); quedan en clay_import.
-- Reversión de una tanda: update companies set contact_email = null, email_verified = false, email_mx_ok = null
--   where id in (select company_id from clay_import where tanda = <N> and resultado = 'email_ok');
--   update companies set clay_lote = null, clay_enviado_at = null where clay_lote = 61 + <N>;
