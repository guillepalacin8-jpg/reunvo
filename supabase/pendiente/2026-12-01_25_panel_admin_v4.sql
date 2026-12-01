-- 25 · PANEL ADMIN V4. PENDIENTE DEL «SÍ» DE GUILLEM. Probado dentro de una transacción con ROLLBACK (1-dic).
-- Qué hace:
--   1) clients.lee_respuestas: R0 explícito. Solo el M&A lee respuestas. Las respuestas sin client_id son del M&A.
--   2) cambio_correo_requests: el cliente pide cambiar el buzón desde el que se envía. Aviso a Guillem con el trigger de siempre.
--   3) solicitudes_historial: cada Aprobar, Denegar, Cancelar o Entregar del panel queda registrado.
--   4) reunvo_admin_v4: datos del panel (clientes con plan y listas de este mes, del siguiente y de +2; solicitudes; historial; salud).
--   5) reunvo_solicitud_resolver: Aprobar o Denegar desde el panel.
--   6) reunvo_dossier_subir: Guillem sube el PDF; pasa a 'listo', sale el aviso corto y el PDF queda en el panel del cliente.
--   8) dossier_para_enviar devuelve también panel_url para el aviso corto.
--   9) clients.plan_etiqueta (texto del plan que se ve en el panel) y clients.oculto_panel_admin (cuentas internas).
--  10) Los dossiers cancelados o denegados no cuentan en el panel del cliente ni bloquean pedirlo otra vez.
--   7) client_request_cambio_correo: para el botón del panel del cliente. No se publica en el panel hasta después del piloto de Deale.
-- Todo con statement_timeout corto (R12); ninguna función recorre companies sin índice.
-- Vuelta atrás al final del fichero.
begin;
set local statement_timeout = '30s';

-- 0 · Copia de las funciones que se cambian
insert into public.reunvo_backup_funciones_v2(signatura, definicion, guardada_at)
select '[pre25] '||p.oid::regprocedure::text, pg_get_functiondef(p.oid), now()
  from pg_proc p where p.oid in ('public.client_panel'::regproc, 'public.client_request_dossier'::regproc, 'public.dossier_para_enviar'::regproc);

-- 1 · R0 explícito
alter table public.clients add column if not exists lee_respuestas boolean not null default false;
update public.clients set lee_respuestas = true where id = '<id M&A>';
alter table public.clients add column if not exists plan_etiqueta text;
alter table public.clients add column if not exists oculto_panel_admin boolean not null default false;
-- Valores (Guillem, 1-dic). Los textos de plan van en el chat, no en este repositorio público:
-- update public.clients set plan_etiqueta = '<plan del M&A>' where id = '<id M&A>';
-- update public.clients set plan_etiqueta = 'Piloto' where id = '<id Outlook (prueba)>';
update public.clients set oculto_panel_admin = true where id = '<id Deale (prueba)>';

-- 2 · Cambio de correo
create table if not exists public.cambio_correo_requests (
  id           uuid primary key default gen_random_uuid(),
  client_id    uuid not null references public.clients(id),
  email_nuevo  text not null check (email_nuevo ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  proveedor    text check (proveedor in ('google','microsoft')),
  nota         text,
  requested_at timestamptz not null default now(),
  status       text not null default 'pendiente' check (status in ('pendiente','aprobada','denegada')),
  resolved_at  timestamptz
);
alter table public.cambio_correo_requests enable row level security;
create index if not exists cambio_correo_pend_idx on public.cambio_correo_requests (client_id) where status = 'pendiente';
drop trigger if exists trg_alerta_cambio_correo on public.cambio_correo_requests;
create trigger trg_alerta_cambio_correo after insert on public.cambio_correo_requests
  for each row execute function public.reunvo_alerta_solicitud();

-- 3 · Historial
create table if not exists public.solicitudes_historial (
  id         bigserial primary key,
  tipo       text not null check (tipo in ('dossier','target','upgrade','reposicion','cambio_correo','acceso')),
  request_id uuid not null,
  client_id  uuid,
  decision   text not null check (decision in ('aprobada','denegada','cancelada','entregada')),
  detalle    text,
  nota       text,
  at         timestamptz not null default now()
);
alter table public.solicitudes_historial enable row level security;
create index if not exists solicitudes_historial_at_idx on public.solicitudes_historial (at desc);

-- 4 · Datos del panel
create or replace function public.reunvo_admin_lote(p_client uuid, p_periodo text)
returns jsonb language sql stable security definer set search_path to 'public' as $$
  -- p_periodo null = la lista que se está enviando ahora (la más antigua en 'enviando').
  select jsonb_build_object(
      'periodo', l.periodo, 'estado', l.estado, 'objetivo', l.objetivo,
      'inicio', l.inicio_envio, 'limite', l.limite_cliente, 'aprobado_auto', l.aprobado_auto,
      'en_lista', (select count(*) from companies co where co.lote_id = l.id and co.status = 'pilot_pending'
                      and not coalesce(co.excluded_by_client,false)),
      'por_enviar', (select count(*) from companies co where co.lote_id = l.id and co.status = 'pilot_pending'
                      and co.envio_aprobado and not coalesce(co.excluded_by_client,false)
                      and not exists (select 1 from campaigns ca where ca.company_id = co.id and ca.client_id = p_client::text)))
    from lotes l
   where l.client_id = p_client
     and (case when p_periodo is null then l.estado = 'enviando' else l.periodo = p_periodo end)
   order by l.inicio_envio
   limit 1;
$$;

create or replace function public.reunvo_admin_v4(p_token text)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare
  v_hoy  date := (now() at time zone 'Europe/Madrid')::date;
  v_ini  timestamptz := (v_hoy::timestamp at time zone 'Europe/Madrid');
  v_m0   text := to_char(v_hoy, 'YYYY-MM');
  v_m1   text := to_char(v_hoy + interval '1 month', 'YYYY-MM');
  v_m2   text := to_char(v_hoy + interval '2 month', 'YYYY-MM');
  v_mp   date := (date_trunc('month', v_hoy) - interval '1 month')::date;
  v_out  jsonb;
begin
  if not public.reunvo_es_admin(p_token) then return jsonb_build_object('error','unauthorized'); end if;
  perform set_config('statement_timeout', '8s', true);

  select jsonb_build_object(
    'ts', now(), 'hoy', v_hoy, 'mes', v_m0, 'mes_1', v_m1, 'mes_2', v_m2,

    'clientes', coalesce((select jsonb_agg(x.j order by x.prueba, x.nombre) from (
      select coalesce(c.is_test,false) prueba, coalesce(c.nombre_comercial, c.name) nombre,
        jsonb_build_object(
          'id', c.id, 'nombre', coalesce(c.nombre_comercial, c.name), 'prueba', coalesce(c.is_test,false),
          'pausado', coalesce(c.envio_pausado,false) or public.reunvo_pausa_global(),
          'plan', coalesce(nullif(trim(c.plan_etiqueta),''),
                    case lower(coalesce(c.plan,'')) when 'starter' then 'Básico' when 'basico' then 'Básico'
                    when 'pro' then 'Avanzado' when 'avanzado' then 'Avanzado' else coalesce(c.plan,'—') end),
          'cupo_dia', c.emails_per_day, 'dias_envio', c.dias_envio, 'ciclo_mensual', coalesce(c.ciclo_mensual,false),
          'remitente', coalesce(t.proveedor, case when c.modo_envio = 'borrador' then 'borrador' end),
          'conexion', t.estado,
          'hoy_toca', extract(isodow from v_hoy)::int = any(coalesce(c.dias_envio, array[1,2,3,4,5])),
          'enviados_hoy', (select count(*) from campaigns ca where ca.client_id = c.id::text and ca.sent_at >= v_ini),
          'errores_hoy', (select count(*) from campaigns ca where ca.client_id = c.id::text and ca.created_at >= v_ini
                            and (ca.error_log is not null or ca.status ilike '%err%')),
          'ultimo_envio', (select max(ca.sent_at) from campaigns ca where ca.client_id = c.id::text),
          'por_enviar', (select count(*) from companies co join lotes l on l.id = co.lote_id
                          where l.client_id = c.id and l.estado = 'enviando' and co.status = 'pilot_pending'
                            and co.envio_aprobado and not coalesce(co.excluded_by_client,false)
                            and not exists (select 1 from campaigns ca where ca.company_id = co.id and ca.client_id = c.id::text)),
          'lista_mes',   coalesce(public.reunvo_admin_lote(c.id, v_m0), public.reunvo_admin_lote(c.id, null)),
          'lista_mes_1', public.reunvo_admin_lote(c.id, v_m1),
          'lista_mes_2', public.reunvo_admin_lote(c.id, v_m2),
          'respuestas', case when coalesce(c.lee_respuestas,false) then (
              select jsonb_build_object(
                'mes_pasado', count(*) filter (where r.replied_at >= v_mp and r.replied_at < date_trunc('month', v_hoy)
                                                 and coalesce(r.reply_class,'') <> 'autorespuesta'),
                'interesados_mes_pasado', count(*) filter (where r.replied_at >= v_mp and r.replied_at < date_trunc('month', v_hoy)
                                                 and r.reply_class in ('vende_interesado','vende_futuro','compra_interesado')),
                'ultimos_7', count(*) filter (where r.replied_at >= now() - interval '7 days' and coalesce(r.reply_class,'') <> 'autorespuesta'),
                'sin_clasificar', count(*) filter (where r.reply_class is null),
                'ultima', max(r.detected_at))
              from email_replies r where r.client_id = c.id or r.client_id is null) end
        ) j
      from clients c
      left join lateral (select proveedor, estado from client_tokens where client_id = c.id::text
                          order by updated_at desc nulls last limit 1) t on true
      where c.status = 'active' and not c.oculto_panel_admin) x), '[]'::jsonb),

    'solicitudes', coalesce((select jsonb_agg(s order by (s->>'pedido')) from (
        select jsonb_build_object('tipo','dossier','id',d.id,'cliente',coalesce(c.nombre_comercial,c.name),
                 'detalle',d.company_name,'estado',d.status,'pedido',d.requested_at,
                 'dias',(v_hoy - (d.requested_at at time zone 'Europe/Madrid')::date)) s
          from dossier_requests d join clients c on c.id = d.client_id where d.status in ('pendiente','listo') and not c.oculto_panel_admin
        union all
        select jsonb_build_object('tipo','target','id',t.id,'cliente',coalesce(c.nombre_comercial,c.name),
                 'detalle',concat_ws(' · ', t.metric, t.min_eur, t.max_eur, array_to_string(t.ccaas, ','), t.region, t.sector),
                 'estado',t.status,'pedido',t.requested_at,'dias',(v_hoy - (t.requested_at at time zone 'Europe/Madrid')::date))
          from target_requests t join clients c on c.id = t.client_id where t.status = 'pendiente' and not c.oculto_panel_admin
        union all
        select jsonb_build_object('tipo','upgrade','id',u.id,'cliente',coalesce(c.nombre_comercial,c.name),
                 'detalle','Subir a Avanzado','estado',u.status,'pedido',u.requested_at,
                 'dias',(v_hoy - (u.requested_at at time zone 'Europe/Madrid')::date))
          from upgrade_requests u join clients c on c.id = u.client_id where u.status = 'pendiente' and not c.oculto_panel_admin
        union all
        select jsonb_build_object('tipo','reposicion','id',r.id,'cliente',coalesce(c.nombre_comercial,c.name),
                 'detalle',(select company_name from companies where id = r.company_id),'estado',r.status,'pedido',r.requested_at,
                 'dias',(v_hoy - (r.requested_at at time zone 'Europe/Madrid')::date))
          from reposicion_requests r join clients c on c.id = r.client_id where r.status = 'pendiente' and not c.oculto_panel_admin
        union all
        select jsonb_build_object('tipo','cambio_correo','id',m.id,'cliente',coalesce(c.nombre_comercial,c.name),
                 'detalle',concat_ws(' · ', m.email_nuevo, m.proveedor),'estado',m.status,'pedido',m.requested_at,
                 'dias',(v_hoy - (m.requested_at at time zone 'Europe/Madrid')::date))
          from cambio_correo_requests m join clients c on c.id = m.client_id where m.status = 'pendiente' and not c.oculto_panel_admin
        union all
        select jsonb_build_object('tipo','acceso','id',c.id,'cliente',coalesce(c.company,c.name),
                 'detalle',concat_ws(' · ', c.name, c.email, c.phone),'estado',c.status,'pedido',c.created_at,
                 'dias',(v_hoy - (c.created_at at time zone 'Europe/Madrid')::date))
          from clients c where c.status = 'pending' and not coalesce(c.is_test,false)
      ) q), '[]'::jsonb),

    'historial', coalesce((select jsonb_agg(jsonb_build_object('tipo',h.tipo,'cliente',coalesce(c.nombre_comercial,c.name),
                   'decision',h.decision,'detalle',h.detalle,'nota',h.nota,'at',h.at) order by h.at desc)
        from (select * from solicitudes_historial order by at desc limit 30) h left join clients c on c.id = h.client_id), '[]'::jsonb),

    'salud', jsonb_build_object(
      'cron', coalesce((select jsonb_agg(jsonb_build_object('flujo', j.jobname, 'programa', j.schedule, 'activo', j.active,
                  'ultima', lr.start_time, 'estado', lr.status) order by j.jobname)
          from cron.job j left join lateral (select d.start_time, d.status from cron.job_run_details d
                where d.jobid = j.jobid order by d.start_time desc limit 1) lr on true), '[]'::jsonb),
      'latidos', coalesce((select jsonb_agg(jsonb_build_object('flujo', flujo, 'ultima', ultimo_ok, 'detalle', detalle) order by flujo)
          from latidos), '[]'::jsonb),
      'conexiones', coalesce((select jsonb_agg(jsonb_build_object('cliente', coalesce(c.nombre_comercial,c.name),
                  'proveedor', t.proveedor, 'estado', t.estado, 'actualizado', t.updated_at))
          from client_tokens t join clients c on c.id::text = t.client_id where c.status = 'active' and not c.oculto_panel_admin), '[]'::jsonb),
      'dossiers', jsonb_build_object(
          'pendientes', (select count(*) from dossier_requests where status = 'pendiente'),
          'mas_antiguo_dias', (select max(v_hoy - (requested_at at time zone 'Europe/Madrid')::date) from dossier_requests where status = 'pendiente'),
          'listos_sin_entregar_1h', (select count(*) from dossier_requests where status = 'listo' and requested_at < now() - interval '1 hour')),
      'dedup_ultima', (select max(run_at) from dedup_log))
  ) into v_out;
  return v_out;
end $$;

-- 5 · Aprobar o Denegar
create or replace function public.reunvo_solicitud_resolver(p_token text, p_tipo text, p_id uuid, p_decision text, p_nota text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_client uuid; v_det text; v_res jsonb := '{}'::jsonb; n int;
begin
  if not public.reunvo_es_admin(p_token) then return jsonb_build_object('error','unauthorized'); end if;
  if p_decision not in ('aprobada','denegada','cancelada') then
    return jsonb_build_object('ok',false,'mensaje','Decisión no válida.'); end if;

  if p_tipo = 'dossier' then
    if p_decision = 'aprobada' then
      return jsonb_build_object('ok',false,'mensaje','Para aprobar un dossier, sube el PDF.'); end if;
    update dossier_requests set status = case p_decision when 'denegada' then 'denegado' else 'cancelado' end
     where id = p_id and status = 'pendiente' returning client_id, company_name into v_client, v_det;
  elsif p_tipo = 'target' then
    select client_id into v_client from target_requests where id = p_id and status = 'pendiente';
    if v_client is null then return jsonb_build_object('ok',false,'mensaje','Esa solicitud ya no está pendiente.'); end if;
    v_res := case when p_decision = 'aprobada' then public.reunvo_aplicar_target(p_token, p_id)
                  else public.reunvo_descartar_target(p_token, p_id) end;
    if not coalesce((v_res->>'ok')::boolean, false) then return v_res; end if;
  elsif p_tipo = 'upgrade' then
    update upgrade_requests set status = p_decision where id = p_id and status = 'pendiente' returning client_id into v_client;
  elsif p_tipo = 'reposicion' then
    if p_decision = 'aprobada' then
      v_res := public.reposicion_reintentar(p_token);
      select client_id into v_client from reposicion_requests where id = p_id;
    else
      update reposicion_requests set status = 'descartada', resolved_at = now()
       where id = p_id and status = 'pendiente' returning client_id into v_client;
    end if;
  elsif p_tipo = 'cambio_correo' then
    update cambio_correo_requests set status = p_decision, resolved_at = now()
     where id = p_id and status = 'pendiente' returning client_id, email_nuevo into v_client, v_det;
  else
    return jsonb_build_object('ok',false,'mensaje','Tipo de solicitud no válido.');
  end if;

  if v_client is null then return jsonb_build_object('ok',false,'mensaje','Esa solicitud ya no está pendiente.'); end if;
  insert into solicitudes_historial(tipo, request_id, client_id, decision, detalle, nota)
  values (p_tipo, p_id, v_client, p_decision, v_det, p_nota);
  return jsonb_build_object('ok',true,'resultado',v_res);
end $$;

-- 6 · Subir el PDF de un dossier
create or replace function public.reunvo_dossier_subir(p_token text, p_id uuid, p_pdf_base64 text, p_filename text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_client uuid; v_emp text;
begin
  if not public.reunvo_es_admin(p_token) then return jsonb_build_object('error','unauthorized'); end if;
  if coalesce(p_pdf_base64,'') !~ '^JVBERi' then
    return jsonb_build_object('ok',false,'mensaje','El archivo no es un PDF.'); end if;
  if length(p_pdf_base64) > 14000000 then
    return jsonb_build_object('ok',false,'mensaje','El PDF pasa de 10 MB.'); end if;
  update dossier_requests
     set pdf_base64 = p_pdf_base64,
         pdf_filename = coalesce(nullif(trim(p_filename),''), 'Dossier.pdf'),
         status = 'listo'
   where id = p_id and status = 'pendiente'
  returning client_id, company_name into v_client, v_emp;
  if v_client is null then return jsonb_build_object('ok',false,'mensaje','Ese dossier ya no está pendiente.'); end if;
  insert into solicitudes_historial(tipo, request_id, client_id, decision, detalle)
  values ('dossier', p_id, v_client, 'entregada', v_emp);
  return jsonb_build_object('ok',true,'mensaje','PDF subido. El cliente lo ve en su panel y recibe un aviso.');
end $$;

-- 7 · Cambio de correo pedido por el cliente
create or replace function public.client_request_cambio_correo(p_token text, p_email text, p_proveedor text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v uuid;
begin
  select id into v from clients where panel_token = p_token and status = 'active';
  if v is null then return jsonb_build_object('error','token'); end if;
  if coalesce(p_email,'') !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    return jsonb_build_object('ok',false,'mensaje','Escriba un correo válido.'); end if;
  if exists (select 1 from cambio_correo_requests where client_id = v and status = 'pendiente') then
    return jsonb_build_object('ok',false,'mensaje','Ya tiene un cambio de correo pendiente.'); end if;
  insert into cambio_correo_requests(client_id, email_nuevo, proveedor)
  values (v, lower(trim(p_email)), nullif(p_proveedor,''));
  return jsonb_build_object('ok',true,'mensaje','Solicitud enviada. Le escribiremos para confirmar el cambio.');
end $$;

-- 8 · El aviso de dossier lleva el enlace al panel del cliente (el PDF ya no va adjunto: lo manda Guillem aparte)
create or replace function public.dossier_para_enviar(p_request_id uuid)
returns jsonb language sql security definer set search_path to 'public' as $$
  select jsonb_build_object(
    'request_id', d.id,
    'cliente_nombre', coalesce(c.consultant_name, c.name, c.company),
    'cliente_email', c.email,
    'empresa', d.company_name,
    'pdf_filename', d.pdf_filename,
    'pdf_base64', d.pdf_base64,
    'panel_url', 'https://reunvo.com/panel_cliente.html?t=' || c.panel_token)
  from dossier_requests d join clients c on c.id = d.client_id
  where d.id = p_request_id and d.status = 'listo';
$$;

-- 10 · Dossiers cancelados o denegados: fuera del panel del cliente y del contador; se pueden volver a pedir.
--      Se edita la definición vigente y la función falla si no encuentra exactamente lo que cambia.
do $$
declare d text; d2 text; f text := '(''pendiente'',''listo'',''entregado'')';
begin
  d := pg_get_functiondef('public.client_panel'::regproc);
  d2 := replace(d, 'from dossier_requests d where d.client_id=c.id', 'from dossier_requests d where d.client_id=c.id and d.status in '||f);
  d2 := replace(d2, 'exists(select 1 from dossier_requests d where d.company_id=co.id and d.client_id=c.id)',
                    'exists(select 1 from dossier_requests d where d.company_id=co.id and d.client_id=c.id and d.status in '||f||')');
  if (length(d2) - length(d)) <> 3 * length(' and d.status in '||f) then
    raise exception 'client_panel: se esperaban 3 cambios y hay %', (length(d2) - length(d)) / length(' and d.status in '||f); end if;
  execute d2;
  d := pg_get_functiondef('public.client_request_dossier'::regproc);
  d2 := replace(d, 'select * into d from dossier_requests where client_id=v and company_id=p_company_id',
                   'select * into d from dossier_requests where client_id=v and company_id=p_company_id and status in '||f);
  if d2 = d then raise exception 'client_request_dossier: no se encontró el texto a cambiar'; end if;
  execute d2;
end $$;

revoke all on function public.reunvo_admin_lote(uuid, text) from public, anon, authenticated;
grant execute on function public.reunvo_admin_v4(text), public.reunvo_solicitud_resolver(text, text, uuid, text, text),
                          public.reunvo_dossier_subir(text, uuid, text, text),
                          public.client_request_cambio_correo(text, text, text) to anon, authenticated;
commit;

-- Vuelta atrás:
-- begin;
-- drop function if exists public.client_request_cambio_correo(text,text,text), public.reunvo_dossier_subir(text,uuid,text,text),
--   public.reunvo_solicitud_resolver(text,text,uuid,text,text), public.reunvo_admin_v4(text), public.reunvo_admin_lote(uuid,text);
-- drop table if exists public.solicitudes_historial, public.cambio_correo_requests;
-- alter table public.clients drop column if exists lee_respuestas, drop column if exists plan_etiqueta, drop column if exists oculto_panel_admin;
-- client_panel y client_request_dossier: restaurar desde reunvo_backup_funciones_v2 [pre25] (copia que se toma al aplicar).
-- commit;
