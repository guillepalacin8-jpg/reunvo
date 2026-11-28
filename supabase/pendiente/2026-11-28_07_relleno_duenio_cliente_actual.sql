-- 07 · RELLENO DEL DUEÑO CON EL HISTORIAL DEL CLIENTE ACTUAL. APLICADO el 28-nov (esta versión). Escribe datos: necesita el sí de Guillem.
-- Requiere 06. Idempotente (solo filas sin dueño). Falla si no hay exactamente UN cliente real activo.
-- Antes: SELECT de comprobación (más abajo) y copia de las columnas nuevas no hace falta (están vacías); la vuelta
-- atrás es 2026-11-28_07_99_vuelta_atras.sql.
begin;
set local statement_timeout = '10min';
do $$
declare v_cli uuid; v_n int;
begin
  select count(*) into v_n from public.clients where status='active' and not coalesce(is_test,false);
  if v_n <> 1 then raise exception 'se esperaba exactamente 1 cliente real activo, hay %', v_n; end if;
  select id into v_cli from public.clients where status='active' and not coalesce(is_test,false);

  -- 1) Empresas con envío: dueño = cliente actual, 12 meses desde su primer envío
  update public.companies co set cliente_id_asignado = v_cli, asignada_desde = e.primer,
         asignada_hasta = e.primer + interval '12 months'
    from (select company_id, min(coalesce(sent_at, created_at)) primer from public.campaigns
           where client_id = v_cli::text and status = 'sent' group by 1) e
   where co.id = e.company_id and co.cliente_id_asignado is null;

  -- 2) Con borrador sin envío, o ya en su lista pendiente: reservadas (sin plazo hasta el primer envío)
  update public.companies co set cliente_id_asignado = v_cli, asignada_desde = now(), asignada_hasta = null
   where co.cliente_id_asignado is null
     and (co.id in (select company_id from public.campaigns where client_id = v_cli::text and status = 'draft_created')
          or (co.assigned_client_id = v_cli and co.status = 'pilot_pending' and not coalesce(co.excluded_by_client,false)));

  -- 3) Mismo dueño para las filas con el mismo NIF, dominio o email.
  --    Tres cruces por igualdad (no un OR): la versión con OR superaba el statement_timeout de 2 min.
  with d as (select id, nif, public.reunvo_dominio(domain) dom, lower(contact_email) em, asignada_desde, asignada_hasta
               from public.companies where cliente_id_asignado = v_cli),
       o2 as (select id, nif, public.reunvo_dominio(domain) dom, lower(contact_email) em, domain
                from public.companies where cliente_id_asignado is null),
       c as (select o2.id, d.asignada_desde desde, d.asignada_hasta hasta from o2 join d on o2.nif = d.nif and d.id <> o2.id
              where o2.nif is not null
             union all
             select o2.id, d.asignada_desde, d.asignada_hasta from o2 join d on o2.dom = d.dom and d.id <> o2.id
              where o2.dom is not null and public.reunvo_dominio_clave(o2.domain) is not null
             union all
             select o2.id, d.asignada_desde, d.asignada_hasta from o2 join d on o2.em = d.em and d.id <> o2.id
              where o2.em is not null),
       s as (select distinct on (id) id, desde, hasta from c order by id, hasta desc nulls first)
  update public.companies o set cliente_id_asignado = v_cli, asignada_desde = s.desde, asignada_hasta = s.hasta
    from s where o.id = s.id and o.cliente_id_asignado is null;
end $$;
commit;
select cliente_id_asignado, count(*) filter (where asignada_hasta is null) reservadas,
       count(*) filter (where asignada_hasta is not null) con_plazo, min(asignada_hasta) primer_vencimiento
  from public.companies where cliente_id_asignado is not null group by 1;
