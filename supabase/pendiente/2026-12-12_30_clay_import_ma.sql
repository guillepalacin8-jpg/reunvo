-- 30 · Importación de resultados de Clay (universo M&A) a companies. BORRADOR, NO APLICADO. Cada importación necesita el sí
-- de Guillem en el chat de la app que la aplica. Sin datos de empresas en este fichero (repo público).
-- Flujo: Guillem saca 50 empresas con el SELECT de solo lectura del orquestador → Clay → exporta CSV → la app lo carga en
-- clay_import (INSERT de 50 filas) → reunvo_clay_aplicar(tanda) → control.
-- Columnas que debe exportar Clay (todas, también las filas sin email, para que no se vuelvan a enviar):
--   company_id (pasada tal cual desde el SELECT), nif (pasada tal cual), domain (pasada tal cual),
--   email (el encontrado; vacío si nada), email_status (del verificador de Clay: valid / catch-all / invalid / unknown / vacío),
--   first_name, last_name, job_title (de la persona encontrada) y email_source (proveedor de la cascada).

-- PASO 1 (una vez) · Tabla de paso. Guarda todo lo que llega de Clay para auditar.
create table if not exists public.clay_import (
  tanda        integer not null,
  company_id   uuid not null,
  nif          text,
  domain       text,
  email        text,
  email_status text,
  first_name   text,
  last_name    text,
  job_title    text,
  email_source text,
  cargado_at   timestamptz not null default now(),
  aplicado_at  timestamptz,
  resultado    text,
  primary key (tanda, company_id)
);
alter table public.clay_import enable row level security;   -- sin políticas: solo service_role

-- PASO 2 (una vez) · Aplicación de una tanda. Reglas:
--   · solo empresas del universo M&A: cliente_id_asignado nulo o M&A, assigned_client_id nulo o M&A, nunca DEMO, nunca del
--     universo de Deale (decisor_source sabi:sabi_deale_%);
--   · el NIF de la fila debe coincidir con el de la empresa (si no, 'nif_distinto' y no se toca);
--   · nunca pisa un contact_email existente; nunca toca empresas con campañas;
--   · email válido de forma y del mismo dominio de la empresa o de un dominio no genérico → contact_email;
--     email_verified = (email_status = 'valid'); email_mx_ok = email_status in ('valid','catch-all');
--   · sin email o 'invalid' → solo marca clay_lote (no se vuelve a enviar a Clay);
--   · siempre: clay_lote = tanda, clay_enviado_at = coalesce(clay_enviado_at, cargado_at). No cambia dueño ni status.
create or replace function public.reunvo_clay_aplicar(p_tanda integer, p_ma uuid) returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare r jsonb;
begin
  update clay_import i set resultado = case
      when co.id is null then 'empresa_no_existe'
      when upper(btrim(coalesce(i.nif,''))) <> upper(btrim(coalesce(co.nif,''))) then 'nif_distinto'
      when coalesce(co.region,'') = 'DEMO' or co.decisor_source like 'sabi:sabi_deale_%'
        or (co.cliente_id_asignado is not null and co.cliente_id_asignado <> p_ma)
        or (co.assigned_client_id is not null and co.assigned_client_id <> p_ma) then 'fuera_universo_ma'
      when exists (select 1 from campaigns ca where ca.company_id = co.id) then 'ya_contactada'
      when co.contact_email is not null then 'ya_tenia_email'
      when coalesce(btrim(i.email),'') = '' then 'sin_email'
      when lower(coalesce(i.email_status,'')) = 'invalid' then 'email_invalido'
      when lower(btrim(i.email)) !~ '^[a-z0-9._%+''-]+@[a-z0-9.-]+\.[a-z]{2,}$'
        or split_part(lower(btrim(i.email)),'@',2) ~ '(^|\.)(invalid|test|example|localhost)$' then 'email_mal_formado'
      else 'email_ok' end
    from clay_import i2 left join companies co on co.id = i2.company_id
   where i.tanda = p_tanda and i.aplicado_at is null and i2.tanda = i.tanda and i2.company_id = i.company_id;

  update companies co set contact_email = lower(btrim(i.email)),
         email_verified = (lower(coalesce(i.email_status,'')) = 'valid'),
         email_mx_ok = (lower(coalesce(i.email_status,'')) in ('valid','catch-all'))
    from clay_import i
   where i.tanda = p_tanda and i.aplicado_at is null and i.resultado = 'email_ok'
     and co.id = i.company_id and co.contact_email is null;

  update companies co set clay_lote = coalesce(co.clay_lote, p_tanda), clay_enviado_at = coalesce(co.clay_enviado_at, i.cargado_at)
    from clay_import i
   where i.tanda = p_tanda and i.aplicado_at is null and co.id = i.company_id
     and i.resultado not in ('empresa_no_existe','nif_distinto','fuera_universo_ma');

  update clay_import set aplicado_at = now() where tanda = p_tanda and aplicado_at is null;
  select jsonb_object_agg(resultado, n) into r from (select resultado, count(*) n from clay_import where tanda = p_tanda group by 1) x;
  return r;
end $$;
revoke all on function public.reunvo_clay_aplicar(integer, uuid) from public, anon, authenticated;

-- PASO 3 (cada tanda, con sí) · Carga y aplicación:
-- begin;
-- insert into clay_import(tanda, company_id, nif, domain, email, email_status, first_name, last_name, job_title, email_source)
-- values (<N>, '<uuid>', '<nif>', '<dominio>', '<email>', '<status>', '<nombre>', '<apellido>', '<cargo>', '<fuente>'), ...;
-- select reunvo_clay_aplicar(<N>, '<id_cliente_MA>');
-- commit;
-- Control (solo lectura): resultados por tipo; con email verificado de la tanda; ninguna empresa cambia de dueño.
-- Nota: first_name/last_name de Clay NO pisan shareholder_first/last (el saludo sale del accionista de SABI). Si la persona
-- encontrada es otra, queda en clay_import para revisarlo; decidir con Guillem si se usa.
-- Reversión de una tanda: update companies set contact_email = null, email_verified = false, email_mx_ok = null
--   where id in (select company_id from clay_import where tanda = <N> and resultado = 'email_ok'); y clay_lote = null si hace falta.
