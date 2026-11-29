-- 14 · CLIENTE «Outlook (prueba)» LISTO PARA LA SEMANA DE PRUEBA. PROPUESTA, NO EJECUTADO. Requiere 06, 12 y 05.
-- Escribe en producción (solo en un cliente is_test y en 60 empresas ficticias): necesita el «sí» de Guillem.
-- Datos privados que se sustituyen AL APLICAR (no van en el repo):
--   BUZON_PRUEBA   = parte local del buzón de Outlook de prueba
--   DOMINIO_PRUEBA = su dominio
--   WORKFLOW_OUTLOOK = id del flujo n8n duplicado para este cliente
-- Destinatarios: BUZON_PRUEBA+oNN@DOMINIO_PRUEBA (60 direcciones +slug del mismo buzón). Nunca empresas reales.
begin;
update public.clients set
  email = 'BUZON_PRUEBA@DOMINIO_PRUEBA', status = 'active', is_test = true, modo_envio = 'envio',
  emails_per_day = 15, dias_envio = '{1,2,3,4}', cola_objetivo_dias = 4, envio_pausado = false,
  usa_reserva = false, target_region = 'DEMO', dias_aprobacion = 0, updated_at = now()
 where name = 'Outlook (prueba)' and is_test;

-- Lote aprobado que empieza el lunes 30-nov
insert into public.lotes (client_id, periodo, estado, objetivo, inicio_envio, limite_cliente, cerrado_cliente_at, aprobado_at)
select c.id, '2026-11-prueba', 'listo', 60, date '2026-11-30', date '2026-11-30', now(), now()
  from public.clients c where c.name = 'Outlook (prueba)' and c.is_test
   and not exists (select 1 from public.lotes l where l.client_id = c.id and l.periodo = '2026-11-prueba');

-- 60 empresas ficticias, aprobadas, con dueño = este cliente (pasan el dueño único y la guarda de campaigns)
insert into public.companies (company_name, locality, country, region, sector_simplified, activity_description,
       contact_email, email_verified, domain, shareholder_first, shareholder_last, gender_prefix, status,
       assigned_client_id, assigned_at, lote_id, envio_aprobado, envio_aprobado_at,
       cliente_id_asignado, asignada_desde, decisor_source)
select format('PRUEBA Outlook %s SL', lpad(n::text,2,'0')),
       (array['Sevilla','Málaga','Bilbao','Valladolid','Zaragoza','Murcia','Vigo','Oviedo'])[1 + n % 8], 'España', 'DEMO',
       (array['Industrial','Distribución','Servicios','Alimentación','Construcción','Tecnología'])[1 + n % 6],
       (array['fabricación de componentes metálicos','distribución mayorista de alimentación','servicios de mantenimiento industrial',
              'elaboración de productos de panadería','instalaciones eléctricas','desarrollo de software de gestión'])[1 + n % 6],
       format('BUZON_PRUEBA+o%s@DOMINIO_PRUEBA', lpad(n::text,2,'0')), true, format('o%s.example.invalid', lpad(n::text,2,'0')),
       (array['Juan','María','Antonio','Carmen','José','Ana'])[1 + n % 6],
       (array['García Pérez','Martínez López','Sánchez Ruiz','Fernández Gil','Romero Díaz','Navarro Torres'])[1 + n % 6],
       case when n % 6 in (1,3,5) then 'Sra.' else 'Sr.' end,
       'pilot_pending', c.id, now(), l.id, true, now(), c.id, now(), 'prueba_outlook'
  from generate_series(1,60) n
  cross join public.clients c
  join public.lotes l on l.client_id = c.id and l.periodo = '2026-11-prueba'
 where c.name = 'Outlook (prueba)' and c.is_test
   and not exists (select 1 from public.companies x where x.decisor_source = 'prueba_outlook');

insert into public.workflow_cliente (workflow_id, client_id, nota)
select 'WORKFLOW_OUTLOOK', c.id, 'Outbound Outlook (prueba) · rama Graph' from public.clients c
 where c.name = 'Outlook (prueba)' and c.is_test on conflict (workflow_id) do nothing;

select c.name, c.modo_envio, c.emails_per_day, (select count(*) from public.companies co where co.assigned_client_id = c.id and co.envio_aprobado) aprobadas,
       (select count(*) from public.companies co where co.assigned_client_id = c.id and co.contact_email not like 'BUZON_PRUEBA+%') fuera_de_prueba
  from public.clients c where c.name = 'Outlook (prueba)';
commit;
-- Vuelta atrás: delete from companies where decisor_source='prueba_outlook'; delete from lotes where periodo='2026-11-prueba';
--               delete from workflow_cliente where workflow_id='WORKFLOW_OUTLOOK'; update clients set modo_envio='borrador' where name='Outlook (prueba)';
