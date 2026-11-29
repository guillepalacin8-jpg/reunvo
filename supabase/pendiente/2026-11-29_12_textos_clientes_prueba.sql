-- 12 · TEXTOS Y PDF DE LOS CLIENTES DE PRUEBA (Deale (prueba) y Outlook (prueba)). PROPUESTA, NO EJECUTADO.
-- Escribe en producción, solo en clientes is_test: necesita el «sí» de Guillem.
-- html_template: NO va en este fichero (el repo es público). Es la reconstrucción de «Ejemplo Deale 1» marcada PRUEBA,
-- con contacto ficticio; está en el Drive de Guillem («Reunvo · html_template Deale (prueba)») y se carga aparte en el
-- mismo momento. Firma ficticia «Deale (prueba)».
begin;
-- Outlook (prueba): cliente de prueba nuevo; las direcciones se completan al darlo de alta, no van al repo
insert into public.clients (name, company, status, is_test, modo_envio, emails_per_day, dias_envio, usa_reserva, target_region, consultant_name, consultant_company)
select 'Outlook (prueba)', 'Deale (prueba)', 'active', true, 'borrador', 3, '{1,2,3,4}', false, 'DEMO', 'Consultor de prueba', 'Deale (prueba)'
 where not exists (select 1 from public.clients where name = 'Outlook (prueba)');

update public.clients set
  email_asunto = '{{company_name}} - Propuesta confidencial [PRUEBA]',
  email_cuerpo = $c$<div style="font-family: Arial, sans-serif; font-size: 14px; color: #000000;">
  <p style="font-size:11px;color:#b00020;margin:0 0 12px 0;"><strong>CORREO DE PRUEBA</strong>: generado por Reunvo para comprobar el envío. No corresponde a una propuesta real.</p>
  <p>{{saludo}},</p>
  <p>Me pongo en contacto con usted porque {{company_name}} encaja en el perfil de empresas con las que trabajamos habitualmente.</p>
  <p>Le adjunto un documento con información sobre nuestro enfoque y cómo podríamos colaborar.</p>
  <p>Si le parece oportuno, estaré encantado de mantener una conversación breve y confidencial. Puede responder a este email para coordinar una llamada. Si prefiere no recibir más comunicaciones, indíquelo y lo respetaré de inmediato.</p>
  {{ctaBlock}}
  <br>
  <p style="margin: 0;">Un cordial saludo,</p>
  <br>
  <span style="color: #1a3c6e; font-weight: bold;">{{consultant_name}} · {{consultant_title}}</span><br>
  {{marca}}<br>
  <span style="color: #1a3c6e;">{{consultant_address_1}}</span><br>
  {{address2Line}}<a href="{{consultant_web_url}}" style="color: #1a3c6e;">{{consultant_web}}</a>
</div>$c$,
  adjunto_prefijo = 'PRUEBA_Propuesta_',
  consultant_name = 'Consultor de prueba', consultant_title = 'Socio', consultant_company = 'Deale (prueba)',
  consultant_address_1 = 'Dirección ficticia de prueba', consultant_address_2 = null, consultant_web = 'reunvo.com',
  consultant_company_html = null, booking_url = null,
  updated_at = now()
 where is_test and name in ('Deale (prueba)', 'Outlook (prueba)');
select name, is_test, length(html_template) html, email_asunto, adjunto_prefijo from public.clients where name in ('Deale (prueba)','Outlook (prueba)');
commit;
