-- 27 · PILOTO DEALE: carga del export nuevo de SABI como universo de Deale, excluyendo el universo del M&A.
-- APLICADO el 11-dic con el sí de Guillem en el chat de app 5. Resultado: cliente «Deale» real creado (inactivo,
-- envio_pausado, lee_respuestas = false); 24 descartadas por dominio; 1.661 empresas nuevas asignadas a Deale hasta 2099,
-- en la cohorte 'deale_universo_2026-12'; 0 libres para el M&A; candado activo; tanda del M&A sin cambios.
-- El PASO 4 no se hizo con reunvo_importar_sabi_bloque (pide el token de admin, que no se lee): se hizo con un INSERT
-- equivalente, sin el paso de «grupo» (no se asignan a Deale otras empresas sin dueño que compartan dominio).
-- Texto original (BORRADOR v2): Los pasos que escriben necesitan el sí de Guillem en el chat de la app que aplica.
-- Plan de Guillem (11-dic): el export entero entra como universo de Deale. Nunca pasa al pool del M&A ni se asigna al M&A.
-- Clay va por tandas de 50 cuando Guillem lo pida, y no antes de que Carlota confirme los criterios. Este SQL no busca emails.
-- Sin datos de empresas ni condiciones comerciales en este fichero: el repo es público. El CSV vive fuera del repo.
-- Placeholders: <id_cliente_MA>, <id_cliente_Deale>, <token_admin>.

-- PASO 0 · HECHO POR EL ORQUESTADOR (11-dic), solo en import_sabi: lote = 'sabi_deale_2026-12-11',
--          fichero = '5bc650d7-SABI_Export_deale2', 1.685 filas, verificado con recuento y checksum. Ningún cron procesa import_sabi.
--          Columnas cargadas: nif, company_name, locality, provincia_ine, ccaa_ine, cnae, domain, telephone, shareholder_name,
--          num_shareholders, shareholder_pct, president, director, fecha_constitucion, estado_sabi, criterio_sabi y fichero.
--          No trae shareholder_first ni shareholder_last: el lote diario los exige para enviar. Se rellenan tras Clay
--          (nombre del decisor) o desde director antes de la primera tanda. El export no trae importes ni emails.
-- PREVIO · Hoy solo existe el cliente «Deale (prueba)», que es DEMO. El universo real NO se mezcla con ese cliente: hace falta
--          crear el cliente «Deale» real (inactivo y con envio_pausado = true) y usar su id como <id_cliente_Deale>.

-- PASO 1 · SOLO LECTURA. Hecho el 11-dic sobre el xlsx, sin cargar nada (lista VALUES contra companies con índices):
--   1.685 NIF únicos; 0 coincidencias por NIF con companies; 0 con el export del M&A del 29-nov (comprobado por el orquestador);
--   24 comparten dominio con empresas del M&A (entre ellas un grupo con campañas y respuestas del M&A) → se descartan;
--   quedan 1.661; 21 dominios repetidos dentro del export (mismo grupo).
-- Repetir tras el PASO 0, ya sobre import_sabi:
-- set statement_timeout = '5s';
-- select count(*) filas, count(distinct upper(btrim(nif))) nif_unicos,
--        count(*) filter (where ccaa_ine in ('02','09','10','13')) en_4_ccaa_ma,   -- esperado 0
--        count(*) filter (where coalesce(btrim(domain),'') <> '') con_web               -- esperado 1.556
--   from import_sabi where lote = 'sabi_deale_2026-12-11';

begin;
set local statement_timeout = '60s';
-- PASO 2 · Motivo de descarte (no pisa ningún dato existente).
alter table public.import_sabi add column if not exists descartado text;

-- PASO 3 · Descarte del universo del M&A, por NIF y por dominio. Se marcan como procesadas para que el import no las toque.
update import_sabi s set descartado = 'universo_ma', procesado_at = now()
 where s.lote = 'sabi_deale_2026-12-11' and s.procesado_at is null and coalesce(btrim(s.nif),'') <> ''
   and (exists (select 1 from import_sabi m where m.lote = 'sabi_ma_padre_2026-11-29' and upper(btrim(m.nif)) = upper(btrim(s.nif)))
        or exists (select 1 from companies co
                    where upper(btrim(co.nif)) = upper(btrim(s.nif)) and co.nif is not null
                      and ('<id_cliente_MA>'::uuid in (co.assigned_client_id, co.cliente_id_asignado)
                           or exists (select 1 from campaigns ca where ca.company_id = co.id)
                           or exists (select 1 from email_replies r where r.company_id = co.id)
                           or exists (select 1 from leads l where l.company_id = co.id))));
update import_sabi s set descartado = 'grupo_ma_dominio', procesado_at = now()
 where s.lote = 'sabi_deale_2026-12-11' and s.procesado_at is null and coalesce(btrim(s.domain),'') <> ''
   and exists (select 1 from companies co
                where reunvo_dominio(co.domain) = reunvo_dominio(s.domain) and co.domain is not null
                  and ('<id_cliente_MA>'::uuid in (co.assigned_client_id, co.cliente_id_asignado)
                       or exists (select 1 from campaigns ca where ca.company_id = co.id)
                       or exists (select 1 from email_replies r where r.company_id = co.id)));
-- Control: esperado universo_ma 0, grupo_ma_dominio 24, null 1.661.
select descartado, count(*) from import_sabi where lote = 'sabi_deale_2026-12-11' group by 1;
commit;

-- PASO 4 · Import y asignación a Deale por bloques (repetir hasta pendientes = 0). Crea las empresas con
--          decisor_source = 'sabi:sabi_deale_2026-12-11' y la cohorte 'deale_universo_2026-12'.
-- select reunvo_importar_sabi_bloque('<token_admin>', '<id_cliente_Deale>', 'sabi_deale_2026-12-11', 'deale_universo_2026-12',
--        '{"origen":"SABI 11-dic, piloto Deale"}', true, '5bc650d7-SABI_Export_deale2', 2000);

begin;
set local statement_timeout = '30s';
-- PASO 5 · Reserva permanente. reunvo_vigente libera una asignación sin fecha fin a los 12 meses; aquí se fija una fecha fin
--          lejana para que el universo de Deale no quede libre para nadie.
update companies set asignada_hasta = '2099-12-31'
 where decisor_source = 'sabi:sabi_deale_2026-12-11' and cliente_id_asignado = '<id_cliente_Deale>'::uuid;

-- PASO 6 · Candado: una empresa del universo de Deale nunca pasa al M&A. Si algo intenta ponerle el M&A como dueño
--          (assigned_client_id o cliente_id_asignado), se mantiene el valor anterior y queda un aviso en el log.
--          No lanza excepción, para no tumbar procesos masivos del M&A.
create or replace function public.reunvo_candado_universo_deale() returns trigger
language plpgsql set search_path to 'public' as $$
begin
  if new.assigned_client_id = '<id_cliente_MA>'::uuid then
    raise warning 'candado Deale: % no se asigna al M&A', new.id;
    new.assigned_client_id := case when tg_op = 'UPDATE' then old.assigned_client_id end;
  end if;
  if new.cliente_id_asignado = '<id_cliente_MA>'::uuid then
    raise warning 'candado Deale: % no se asigna al M&A', new.id;
    new.cliente_id_asignado := case when tg_op = 'UPDATE' then old.cliente_id_asignado end;
  end if;
  return new;
end $$;
revoke all on function public.reunvo_candado_universo_deale() from public, anon, authenticated;
drop trigger if exists companies_candado_universo_deale on public.companies;
create trigger companies_candado_universo_deale
  before insert or update of assigned_client_id, cliente_id_asignado on public.companies
  for each row when (new.decisor_source = 'sabi:sabi_deale_2026-12-11')
  execute function public.reunvo_candado_universo_deale();

-- Control: empresas del universo, por dueño. Esperado: todas en Deale y ninguna en el M&A.
select coalesce(cliente_id_asignado::text,'-') duenio, count(*) from companies
 where decisor_source = 'sabi:sabi_deale_2026-12-11' group by 1;
commit;

-- PASO 7 · Tandas de 50 para Clay (cuando Guillem lo pida y Carlota haya confirmado). Primero SOLO LECTURA:
--   con web y dominio no genérico; una empresa por grupo de dominio; sin campañas ni tanda previa; nunca descartadas;
--   prioridad: (1) el director es accionista, (2) más antigüedad.
-- with u as (
--   select co.id, co.company_name, co.domain, co.director, co.shareholder_name, co.fecha_constitucion,
--          (co.shareholder_name is not null and co.director is not null
--           and upper(co.shareholder_name) like '%' || upper(split_part(regexp_replace(co.director,'^(Don|Doña|Mr|Mrs|Ms)\s+','','i'),' ',2)) || '%') dir_accionista,
--          row_number() over (partition by reunvo_dominio(co.domain)
--                             order by (co.shareholder_name is not null and co.director is not null
--                                       and upper(co.shareholder_name) like '%' || upper(split_part(regexp_replace(co.director,'^(Don|Doña|Mr|Mrs|Ms)\s+','','i'),' ',2)) || '%') desc,
--                                      co.fecha_constitucion nulls last, co.id) rn_grupo
--     from companies co
--    where co.decisor_source = 'sabi:sabi_deale_2026-12-11' and co.cliente_id_asignado = '<id_cliente_Deale>'::uuid
--      and reunvo_dominio_clave(co.domain) is not null and co.contact_email is null
--      and not exists (select 1 from campaigns ca where ca.company_id = co.id)
--      and not exists (select 1 from cohorte_empresa ce join cohortes h on h.id = ce.cohorte_id
--                       where ce.company_id = co.id and h.client_id = '<id_cliente_Deale>'::uuid and h.nombre like 'deale_tanda_%'))
-- select * from u where rn_grupo = 1 order by dir_accionista desc, fecha_constitucion nulls last, id limit 50;
-- Con el sí de Guillem para esa tanda: insertar esas 50 en la cohorte 'deale_tanda_NN' y exportar SOLO esa cohorte a Clay
-- (nombre y apellidos del director, dominio). Nada de Clay sin su sí.

-- Reversión: delete from import_sabi where lote = 'sabi_deale_2026-12-11'; las empresas nuevas llevan
-- decisor_source = 'sabi:sabi_deale_2026-12-11' y no tienen campañas; el candado se quita con drop trigger + drop function.
