-- 12 · TEXTOS Y PDF DE LOS CLIENTES DE PRUEBA (Deale (prueba) y Outlook (prueba)). PROPUESTA, NO EJECUTADO.
-- Escribe en producción, solo en clientes is_test: necesita el «sí» de Guillem.
-- html_template: plantilla NEUTRA marcada PRUEBA, provisional hasta tener el origen de «Ejemplo Deale 1».
-- No lleva marca, fotos ni operaciones de ningún cliente real. Firma ficticia «Deale (prueba)».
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
  html_template = $h$<!doctype html><html><head><meta charset="utf-8"><style>
@page{size:A4;margin:0}body{margin:0;font-family:Arial,sans-serif;color:#1a1a1a}
.pag{width:210mm;height:297mm;position:relative;padding:28mm 24mm;box-sizing:border-box;overflow:hidden}
.marca{position:absolute;top:120mm;left:-10mm;width:230mm;text-align:center;font-size:90pt;font-weight:bold;color:rgba(176,0,32,.12);transform:rotate(-30deg)}
.banda{position:absolute;top:0;left:0;right:0;background:#b00020;color:#fff;text-align:center;font-size:10pt;padding:3mm;letter-spacing:1px}
h1{font-size:24pt;color:#1a3c6e;margin:10mm 0 4mm}h2{font-size:13pt;color:#1a3c6e;margin:9mm 0 3mm}
p{font-size:11pt;line-height:1.5}.dato{font-size:10pt;color:#555}
</style></head><body><div class="pag">
<div class="banda">DOCUMENTO DE PRUEBA · NO ES UNA PROPUESTA REAL</div>
<div class="marca">PRUEBA</div>
<p class="dato">Propuesta confidencial para</p>
<h1>{{company_name}}</h1>
<p class="dato">{{locality}} · {{country}} · {{sector_simplified}}</p>
<h2>Por qué les escribimos</h2>
<p>Hemos identificado a {{company_name}} como una empresa con una trayectoria sólida en su sector: {{activity_description}}</p>
<h2>Qué proponemos</h2>
<p>Una conversación confidencial y sin compromiso para conocer sus planes a medio plazo y explicarles cómo acompañamos a empresas como la suya.</p>
<h2>Cómo trabajamos</h2>
<p>Confidencialidad total desde el primer contacto, un único interlocutor y un proceso adaptado a los tiempos de la propiedad.</p>
<p class="dato" style="position:absolute;bottom:20mm;left:24mm;right:24mm">Deale (prueba) · documento generado automáticamente para pruebas de envío.</p>
</div></body></html>$h$,
  updated_at = now()
 where is_test and name in ('Deale (prueba)', 'Outlook (prueba)');
select name, is_test, length(html_template) html, email_asunto, adjunto_prefijo from public.clients where name in ('Deale (prueba)','Outlook (prueba)');
commit;
