-- 23 · CICLO MENSUAL DE APROBACIÓN + AVISOS DE LISTA SIN APROBAR. APLICADO el 30-nov, activado para M&A.
-- Decisión de Guillem (30-nov). Para clientes con clients.ciclo_mensual = true (el primero, M&A):
--  · La lista del mes siguiente se abre en cuanto una lista del cliente empieza a enviarse (enviando o ya agotada)
--    y no hay ninguna lista posterior.
--  · inicio_envio = primer día de envío del mes (según dias_envio); limite_cliente = día 1 del mes − 7 días.
--  · objetivo = emails_per_day × días de envío de ese mes.
--  · Hasta el límite el cliente puede quitar empresas y aprobar; en el límite se aprueba sola (reunvo_ciclo_lotes, ya existe).
--    La última semana revisa Guillem. Aprobar no cambia la fecha (22).
--  · Avisos: 3 días antes del límite y el día anterior, si la lista sigue sin aprobar (lo envía n8n, ver docs).
-- Clientes sin ciclo_mensual: nada cambia.
begin;
insert into public.reunvo_backup_funciones_v2 (signatura, definicion)
select f.s || ' [pre23]', pg_get_functiondef(to_regprocedure(f.s))
  from (values ('public.reunvo_crear_lote(uuid,date)'),('public.reunvo_ciclo_lotes()')) f(s)
 where to_regprocedure(f.s) is not null
on conflict (signatura) do nothing;

alter table public.clients add column if not exists ciclo_mensual boolean not null default false;

-- Días de envío de un mes (lunes a viernes que estén en dias_envio). No descuenta festivos.
CREATE OR REPLACE FUNCTION public.reunvo_dias_envio_mes(p_mes date, p_dias integer[])
 RETURNS integer LANGUAGE sql IMMUTABLE SET search_path TO 'public'
AS $f$
  select count(*)::int from generate_series(date_trunc('month', p_mes)::date,
                                           (date_trunc('month', p_mes) + interval '1 month - 1 day')::date, interval '1 day') d
   where extract(isodow from d)::int between 1 and 5
     and extract(isodow from d)::int = any(coalesce(p_dias, '{1,2,3,4,5}'));
$f$;

CREATE OR REPLACE FUNCTION public.reunvo_crear_lote(p_client_id uuid, p_inicio date DEFAULT NULL::date)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare c public.clients%rowtype; v_ini date; v_per text; v_obj int; v_id uuid; v_n int; v_estado text;
        v_apr int; v_rev int; v_min date; v_lim date; v_mes date;
begin
  select * into c from clients where id = p_client_id;
  if not found then return jsonb_build_object('ok',false,'mensaje','cliente no existe'); end if;

  if coalesce(c.ciclo_mensual,false) then
    -- Mes siguiente al de la última lista (o al actual, si no hay ninguna)
    v_mes := coalesce(p_inicio,
                      (select (date_trunc('month', max(inicio_envio)) + interval '1 month')::date from lotes where client_id = p_client_id),
                      (date_trunc('month', current_date) + interval '1 month')::date);
    v_mes := date_trunc('month', v_mes)::date;
    loop
      v_per := to_char(v_mes,'YYYY-MM');
      exit when not exists (select 1 from lotes where client_id=p_client_id and periodo=v_per);
      v_mes := (v_mes + interval '1 month')::date;
    end loop;
    v_ini := reunvo_dia_envio(v_mes, c.dias_envio);
    v_lim := v_mes - 7;
    v_obj := coalesce(c.emails_per_day,10) * reunvo_dias_envio_mes(v_mes, c.dias_envio);
    insert into lotes(client_id, periodo, estado, objetivo, inicio_envio, limite_cliente, inicio_original, inicio_motivo)
    values (p_client_id, v_per, 'cliente', v_obj, v_ini, v_lim, v_ini, 'fecha_fijada')
    returning id into v_id;
    v_n := reunvo_asignar_empresas(p_client_id, v_obj, v_id, true, false);
    return jsonb_build_object('ok',true,'lote',v_id,'periodo',v_per,'estado','cliente','ciclo','mensual',
      'objetivo',v_obj,'asignadas',v_n,'inicio_envio',v_ini,'limite_cliente',v_lim,'sin_inventario', v_n < v_obj);
  end if;

  -- Sin ciclo mensual: exactamente lo de antes
  v_apr := coalesce(c.dias_aprobacion,7);
  v_rev := case when coalesce(c.flujo_v2,false) then coalesce(c.dias_revision,7) else v_apr end;

  v_ini := coalesce(p_inicio,
    (select max(inicio_envio) + coalesce(c.cola_objetivo_dias,20) from lotes where client_id = p_client_id),
    (current_date + 1));
  v_min := current_date + (case when v_apr > 0 and coalesce(c.flujo_v2,false) then v_apr + v_rev else 1 end);
  if v_ini < v_min then v_ini := v_min; end if;
  loop
    if coalesce(c.flujo_v2,false) then v_ini := reunvo_dia_envio(v_ini, c.dias_envio); end if;
    v_per := to_char(v_ini,'YYYY-MM');
    exit when not exists (select 1 from lotes where client_id=p_client_id and periodo=v_per);
    v_ini := v_ini + 30;
  end loop;

  v_obj := coalesce(c.emails_per_day,10) * coalesce(c.cola_objetivo_dias,20);
  v_estado := case when v_apr = 0 then 'guille' else 'cliente' end;

  insert into lotes(client_id, periodo, estado, objetivo, inicio_envio, limite_cliente, cerrado_cliente_at)
  values (p_client_id, v_per, v_estado, v_obj, v_ini,
          case when v_apr > 0 then v_ini - v_rev else v_ini end,
          case when v_estado='guille' then now() end)
  returning id into v_id;

  v_n := reunvo_asignar_empresas(p_client_id, v_obj, v_id, true, false);

  return jsonb_build_object('ok',true,'lote',v_id,'periodo',v_per,'estado',v_estado,
    'objetivo',v_obj,'asignadas',v_n,'inicio_envio',v_ini,
    'sin_tramo_confirmado',(select count(*) from companies where lote_id=v_id and sin_tramo_confirmado),
    'limite_cliente', case when v_apr > 0 then v_ini - v_rev else v_ini end,
    'sin_inventario', v_n < v_obj);
end $function$;

-- reunvo_ciclo_lotes: los clientes con ciclo mensual salen de las dos reglas de creación de siempre y tienen la suya
do $do$
declare d text; a1 text; a2 text; a3 text;
begin
  d := pg_get_functiondef('public.reunvo_ciclo_lotes()'::regprocedure);
  if position('ciclo_mensual' in d) > 0 then raise notice 'ya estaba'; return; end if;
  a1 := E'       and coalesce(c.dias_aprobacion,7) > 0\n';
  a2 := E'       and coalesce(c.dias_aprobacion,7) = 0\n';
  a3 := E'  return jsonb_build_object(''ts'', now(), ''cambios'', v_log);';
  if (length(d)-length(replace(d,a1,'')))/length(a1) <> 1 or (length(d)-length(replace(d,a2,'')))/length(a2) <> 1
     or (length(d)-length(replace(d,a3,'')))/length(a3) <> 1 then raise exception 'anclas no únicas en reunvo_ciclo_lotes'; end if;
  d := replace(d, a1, a1 || E'       and not coalesce(c.ciclo_mensual,false)\n');
  d := replace(d, a2, a2 || E'       and not coalesce(c.ciclo_mensual,false)\n');
  d := replace(d, a3, $x$  -- Ciclo mensual: la lista del mes siguiente se abre cuando una lista del cliente está enviándose
  for l in
    select c.* from clients c
     where c.status='active' and coalesce(c.ciclo_mensual,false)
       and not coalesce(c.envio_pausado,false) and not reunvo_pausa_global()
       and c.html_template is not null
       and exists (select 1 from lotes lo where lo.client_id=c.id and lo.estado in ('enviando','agotado'))
       and not exists (select 1 from lotes lo where lo.client_id=c.id
                        and lo.inicio_envio > (select max(e.inicio_envio) from lotes e
                                                where e.client_id=c.id and e.estado in ('enviando','agotado')))
  loop
    v_nuevo := reunvo_crear_lote(l.id);
    v_log := v_log || jsonb_build_object('lote_nuevo', v_nuevo, 'ciclo', 'mensual');
  end loop;

$x$ || a3);
  execute d;
end $do$;

-- Avisos de lista sin aprobar: 3 días antes del límite y el día anterior (hora de Madrid). Sin duplicados.
create table if not exists public.avisos_aprobacion (
  lote_id uuid not null references public.lotes(id),
  tipo text not null check (tipo in ('3d','1d')),
  enviado_at timestamptz not null default now(),
  primary key (lote_id, tipo));
alter table public.avisos_aprobacion enable row level security;

CREATE OR REPLACE FUNCTION public.reunvo_avisos_aprobacion_pendientes()
 RETURNS TABLE(lote_id uuid, tipo text, client_id uuid, email text, nombre text, periodo text, limite date,
               inicio date, empresas int, panel_url text)
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $f$
  select l.id, x.tipo, c.id, c.email, coalesce(nullif(btrim(c.nombre_comercial),''), c.consultant_company, c.name),
         l.periodo, l.limite_cliente, l.inicio_envio,
         (select count(*)::int from companies co where co.lote_id = l.id and co.status = 'pilot_pending'
                                                  and not coalesce(co.excluded_by_client,false)),
         'https://reunvo.com/panel_cliente.html?t=' || c.panel_token || '&s=empresas'
    from lotes l join clients c on c.id = l.client_id
    cross join lateral (select case l.limite_cliente - (now() at time zone 'Europe/Madrid')::date
                                 when 3 then '3d' when 1 then '1d' end tipo) x
   where l.estado = 'cliente' and coalesce(c.ciclo_mensual,false) and c.status = 'active'
     and x.tipo is not null and coalesce(btrim(c.email),'') <> '' and c.panel_token is not null
     and not exists (select 1 from avisos_aprobacion a where a.lote_id = l.id and a.tipo = x.tipo);
$f$;
CREATE OR REPLACE FUNCTION public.reunvo_aviso_aprobacion_enviado(p_lote uuid, p_tipo text)
 RETURNS boolean LANGUAGE sql SECURITY DEFINER SET search_path TO 'public'
AS $f$
  with i as (insert into avisos_aprobacion(lote_id, tipo) values (p_lote, p_tipo) on conflict do nothing returning 1)
  select exists (select 1 from i);
$f$;
revoke execute on function public.reunvo_avisos_aprobacion_pendientes(), public.reunvo_aviso_aprobacion_enviado(uuid,text),
       public.reunvo_dias_envio_mes(date,integer[]) from public, anon, authenticated;
commit;

-- Activación para M&A (por separado, con el «sí»):
--   update clients set ciclo_mensual = true where id = '<id M&A>';
-- Vuelta atrás: update clients set ciclo_mensual=false; restaurar [pre23] de reunvo_crear_lote y reunvo_ciclo_lotes.
