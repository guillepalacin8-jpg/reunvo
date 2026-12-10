-- 27 · PILOTO DEALE: carga del export nuevo de SABI con exclusión del universo del M&A. BORRADOR, NO APLICADO.
-- Decisión de Guillem (10-dic): para Deale no se usa nada del export del 29-nov. Se parte de una búsqueda nueva en SABI
-- (la hace Guillem) y se excluye TODA empresa que ya esté en el universo del M&A.
-- Universo del M&A = cualquiera de estas condiciones, por NIF normalizado (upper(btrim(nif))):
--   a) está en import_sabi del lote del M&A ('sabi_ma_padre_2026-11-29');
--   b) en companies tiene al M&A como dueño (assigned_client_id o cliente_id_asignado);
--   c) tiene campañas, respuestas o lead del M&A.
-- Además, por prudencia, se excluye por dominio o email si coincide con una empresa de (b) o (c): mismo grupo.
-- Nada de esto se dice hacia fuera.
-- Reutiliza el import por bloques del 19 (reunvo_importar_sabi_bloque). Placeholders: <id_cliente_MA>, <id_cliente_Deale>,
-- <token_admin>. Orden: PASO 0 (fuera de la BD) → PASO 1 (lectura) → con el sí de Guillem, PASOS 2 a 4.

-- PASO 0 · Carga del CSV limpio en import_sabi, igual que el 29-nov, con lote = 'sabi_deale_2026-12' y fichero = nombre del CSV.
--          Columna extra del export de Deale: EBITDA (miles €) → ebitda_miles (texto en el CSV; se convierte en el paso 2).

-- PASO 1 · SOLO LECTURA (statement_timeout de 5 s). Qué hay en el export y cuánto se descarta.
-- set statement_timeout = '5s';
-- with d as (select distinct on (upper(btrim(nif))) upper(btrim(nif)) nif_n, * from import_sabi
--             where lote = 'sabi_deale_2026-12' and coalesce(btrim(nif),'') <> '' order by upper(btrim(nif)), cargado_at desc),
--      ma as (select upper(btrim(nif)) nif_n from import_sabi where lote = 'sabi_ma_padre_2026-11-29' and nif is not null
--             union select upper(btrim(co.nif)) from companies co
--              where co.nif is not null and ('<id_cliente_MA>'::uuid in (co.assigned_client_id, co.cliente_id_asignado)
--                 or exists (select 1 from campaigns ca where ca.company_id = co.id and ca.client_id = '<id_cliente_MA>')
--                 or exists (select 1 from email_replies r where r.company_id = co.id)
--                 or exists (select 1 from leads l where l.company_id = co.id)))
-- select count(*) filas_unicas,
--        count(*) filter (where nif_n in (select nif_n from ma)) universo_ma,
--        count(*) filter (where nif_n not in (select nif_n from ma)) para_deale,
--        count(*) filter (where ccaa_ine in ('02','09','10','13')) en_4_ccaa_ma,
--        count(*) filter (where shareholder_type = 'One or more named individuals or families') duenio_persona,
--        count(*) filter (where coalesce(btrim(domain),'') <> '') con_web
--   from d;

begin;
-- PASO 2 · Columnas: EBITDA y motivo de descarte (no se pisa ningún dato existente).
alter table public.import_sabi add column if not exists ebitda_miles text, add column if not exists descartado text;
alter table public.companies  add column if not exists ebitda_eur bigint;   -- en miles €, misma unidad que revenue_eur

-- PASO 3 · Descarte del universo del M&A: se marcan como procesadas para que el import no las toque.
update import_sabi s set descartado = 'universo_ma', procesado_at = now()
 where s.lote = 'sabi_deale_2026-12' and s.procesado_at is null and coalesce(btrim(s.nif),'') <> ''
   and (exists (select 1 from import_sabi m where m.lote = 'sabi_ma_padre_2026-11-29' and upper(btrim(m.nif)) = upper(btrim(s.nif)))
        or exists (select 1 from companies co
                    where upper(btrim(co.nif)) = upper(btrim(s.nif)) and co.nif is not null
                      and ('<id_cliente_MA>'::uuid in (co.assigned_client_id, co.cliente_id_asignado)
                           or exists (select 1 from campaigns ca where ca.company_id = co.id and ca.client_id = '<id_cliente_MA>')
                           or exists (select 1 from email_replies r where r.company_id = co.id)
                           or exists (select 1 from leads l where l.company_id = co.id))));
-- Mismo grupo por dominio (solo dominios agrupables, no genéricos).
update import_sabi s set descartado = 'grupo_ma_dominio', procesado_at = now()
 where s.lote = 'sabi_deale_2026-12' and s.procesado_at is null and reunvo_dominio_clave(s.domain) is not null
   and exists (select 1 from companies co
                where reunvo_dominio(co.domain) = reunvo_dominio(s.domain)
                  and ('<id_cliente_MA>'::uuid in (co.assigned_client_id, co.cliente_id_asignado)
                       or exists (select 1 from campaigns ca where ca.company_id = co.id and ca.client_id = '<id_cliente_MA>')));
-- Control: debe cuadrar con el PASO 1.
select descartado, count(*) from import_sabi where lote = 'sabi_deale_2026-12' group by 1;
commit;

-- PASO 4 · Import y asignación a Deale, por bloques (60 s por llamada; repetir hasta pendientes = 0).
-- select reunvo_importar_sabi_bloque('<token_admin>', '<id_cliente_Deale>', 'sabi_deale_2026-12',
--        'sabi_deale_piloto_2026-12', '{"filtros":"EBITDA 1-7 M; sectores Deale; constitución <= 10-12-2016; dueño persona física"}',
--        true, null, 5000);
-- Después: copiar EBITDA a companies (solo huecos) y exportar a Clay solo las de Deale sin email:
-- update companies co set ebitda_eur = coalesce(co.ebitda_eur, round(replace(replace(s.ebitda_miles,'.',''),',','.')::numeric)::bigint)
--   from import_sabi s where s.lote = 'sabi_deale_2026-12' and s.descartado is null
--    and upper(btrim(co.nif)) = upper(btrim(s.nif)) and s.ebitda_miles ~ '^-?[0-9.]+(,[0-9]+)?$';

-- Reversión: las filas del lote se borran de import_sabi; las empresas nuevas llevan decisor_source = 'sabi:sabi_deale_2026-12'
-- y la cohorte 'sabi_deale_piloto_2026-12'; la asignación se deshace poniendo cliente_id_asignado a null en esas.
