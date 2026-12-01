-- EXPORT A CLAY DEL M&A, DE 50 EN 50. Solo SELECT: no marca nada ni escribe en ninguna tabla.
-- Filtro del M&A (SQL 24): resultado bruto (BAI) de 400 k€ a 50 M€, en Cataluña (09), C. de Madrid (13), C. Valenciana (10) y Aragón (02).
--   La empresa entra si está en import_sabi (export de SABI del 29-nov, hecho con ese filtro) o si lleva
--   criterio_sabi = 'resultado 400k-50M' (imports anteriores de Cataluña). Un result_eur conocido fuera del tramo la descarta.
-- Orden: se agota Cataluña, después Madrid, luego C. Valenciana y por último Aragón. Dentro de cada comunidad, por company_id.
-- Solo pending, sin dueño, sin email, con web, decisor persona física y sector. No repite las que ya pasaron por Clay (clay_lote).
--
-- PAGINACIÓN (keyset; es estable aunque vayan entrando emails):
--   Lote 1: ultimo_orden = 0 y ultimo_id = '00000000-0000-0000-0000-000000000000'.
--   Lote siguiente: copiar en params el orden_ccaa y el company_id de la ÚLTIMA fila del lote anterior.
-- Al volver de Clay, se cruza por company_id.

with params as (
  select 0                                              as ultimo_orden,
         '00000000-0000-0000-0000-000000000000'::uuid   as ultimo_id,
         50                                             as n
),
candidatas as (
  select co.*,
         array_position(array['09','13','10','02'], co.ccaa_ine) as orden_ccaa
    from companies co
   where co.ccaa_ine in ('09','13','10','02')
     and co.status = 'pending'
     and co.assigned_client_id is null
     and co.contact_email is null
     and co.clay_lote is null
     and coalesce(co.region,'') <> 'DEMO'
     and (exists (select 1 from import_sabi i where i.nif = co.nif)
          or co.criterio_sabi = 'resultado 400k-50M')
     and (co.result_eur is null or co.result_eur between 400000 and 50000000)
     and nullif(co.domain,'') is not null and co.domain <> 'not_found'
     and co.shareholder_first is not null
     and co.sector_simplified is not null
     and not accionista_es_sociedad(co.shareholder_first, co.shareholder_last)
     and co.shareholder_first !~* '^(dr|dra|sr|sra|don|dna|d)\.?$'
)
select c.company_name                                              as "Company Name",
       c.domain                                                    as "Domain",
       c.shareholder_first                                         as "First Name",
       c.shareholder_last                                          as "Last Name",
       trim(c.shareholder_first || ' ' || coalesce(c.shareholder_last,'')) as "Full Name",
       case c.shareholder_also_manager
         when 'Current manager'  then 'Accionista y administrador'
         when 'Previous manager' then 'Accionista (antes administrador)'
         when 'Not a manager'    then 'Accionista'
       end                                                         as "Job Title",
       p.nombre                                                    as "Provincia",
       c.sector_simplified                                         as "Sector",
       c.company_id_txt                                            as "company_id",
       c.orden_ccaa                                                as "orden_ccaa"
  from (select *, id::text as company_id_txt from candidatas) c
  left join provincias p on p.codigo = c.provincia_ine
  cross join params
 where (c.orden_ccaa, c.id) > (params.ultimo_orden, params.ultimo_id)
 order by c.orden_ccaa, c.id
 limit (select n from params);
