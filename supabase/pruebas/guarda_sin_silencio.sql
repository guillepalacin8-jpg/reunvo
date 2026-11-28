-- Prueba local (réplica, datos ficticios) de 08. Requiere 06 + 08. Esperado: borrador_prohibido=ERROR,
-- sent_prohibido registrado con error_log y aviso, update_prohibido=ERROR, permitido registrado.
\set ON_ERROR_STOP off
truncate companies, campaigns, avisos_guillem, lotes, clients cascade;
insert into clients(id,name,company,status,panel_token,target_region,usa_reserva,is_test) values
 ('00000000-0000-0000-0000-00000000000a','Deale','Deale','active','0123456789abcdef0123','DEMO',false,true),
 ('00000000-0000-0000-0000-00000000000b','Cliente Actual SL','Cliente Actual SL','active','abcdef0123456789abcd','DEMO',false,false);
insert into companies(id,company_name,nif,domain,contact_email,region,status,assigned_client_id) values
 ('00000000-0000-0000-0000-0000000000c1','y1','M1','e1.test','y1@x.test','DEMO','pending','00000000-0000-0000-0000-00000000000a'),
 ('00000000-0000-0000-0000-0000000000c2','y2','M2','e2.test','y2@x.test','DEMO','pending','00000000-0000-0000-0000-00000000000a');
select 'B_reclama_y1', reunvo_reclamar('00000000-0000-0000-0000-0000000000c1','00000000-0000-0000-0000-00000000000b');
insert into campaigns(company_id,client_id,status) values ('00000000-0000-0000-0000-0000000000c1','00000000-0000-0000-0000-00000000000a','draft_created');
insert into campaigns(company_id,client_id,status) values ('00000000-0000-0000-0000-0000000000c1','no-es-uuid','sent');
insert into campaigns(company_id,client_id,status,sent_at) values ('00000000-0000-0000-0000-0000000000c1','00000000-0000-0000-0000-00000000000a','sent',now());
insert into campaigns(company_id,client_id,status,sent_at) values ('00000000-0000-0000-0000-0000000000c2','00000000-0000-0000-0000-00000000000a','sent',now());
update campaigns set client_id='00000000-0000-0000-0000-00000000000b' where company_id='00000000-0000-0000-0000-0000000000c2';
select 'campanias(esperado y1 con error_log, y2 limpia)', string_agg(co.company_name||':'||ca.status||':'||coalesce(ca.error_log,'-'), ' | ' order by co.company_name)
  from campaigns ca join companies co on co.id=ca.company_id;
select 'avisos(esperado 1 dedup_enviado_sin_dueno)', string_agg(tipo, ',') from avisos_guillem;
select 'y1_sigue_de_B', cliente from companies where company_name='y1';
select 'y2_dueno_A_con_plazo', cliente||' '||(asignada_hasta is not null)::text from companies where company_name='y2';
