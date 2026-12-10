-- 28 · PILOTO OUTLOOK (Deale real): robustez del envío. BORRADOR, NO APLICADO. Requiere el sí de Guillem.
-- Cubre los puntos 1 (idempotencia), 3 (lote diario sin atajos peligrosos) y 6 (supresiones) de la auditoría del 10-dic.
-- Los cambios de n8n (2, 4, 5, 7, 8, 9, 10, 12, 13) están en docs/borradores/outlook_piloto_n8n.md.
-- Afecta también al flujo del M&A porque reunvo_lote_diario es compartida: el cambio mantiene su comportamiento
-- salvo en lo que se indica (supresiones y filas DEMO/correo inválido para clientes no DEMO).
-- Reversión: reunvo_backup_funciones_v2 '[pre28]'; la tabla y el índice nuevos se pueden borrar sin perder datos.
begin;
set local statement_timeout = '30s';

insert into public.reunvo_backup_funciones_v2(signatura, definicion, guardada_at)
select '[pre28] '||p.oid::regprocedure::text, pg_get_functiondef(p.oid), now()
  from pg_proc p where p.oid = 'public.reunvo_lote_diario(uuid,integer,boolean)'::regprocedure;

-- 6 · Supresiones (bajas, rebotes duros, quejas). Las consulta el lote diario. Deale nos pasa sus bajas y rebotes
--     porque Reunvo no lee sus respuestas (R0); se cargan con reunvo_suprimir desde el panel de admin.
create table if not exists public.supresiones (
  email      text,                       -- en minúsculas; null si se suprime el dominio entero
  dominio    text,                       -- en minúsculas, sin www
  motivo     text not null check (motivo in ('baja','rebote','queja','manual')),
  origen     text not null,              -- 'deale', 'ma', 'panel', 'list-unsubscribe'…
  client_id  uuid,                       -- null = vale para todos los clientes
  created_at timestamptz not null default now(),
  check (email is not null or dominio is not null)
);
create unique index if not exists supresiones_email_uq on public.supresiones (lower(email), coalesce(client_id::text,'*')) where email is not null;
create index if not exists supresiones_dominio_idx on public.supresiones (lower(dominio)) where dominio is not null;
alter table public.supresiones enable row level security;   -- sin políticas: solo service_role y funciones SECURITY DEFINER

create or replace function public.reunvo_suprimido(p_email text, p_client uuid) returns boolean
language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from supresiones s
                  where (s.client_id is null or s.client_id = p_client)
                    and (lower(s.email) = lower(btrim(p_email))
                         or (s.dominio is not null and lower(s.dominio) = lower(split_part(btrim(p_email),'@',2)))));
$$;

create or replace function public.reunvo_suprimir(p_token text, p_email text, p_motivo text, p_origen text, p_client uuid default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
begin
  if not reunvo_es_admin(p_token) then raise exception 'unauthorized'; end if;
  insert into supresiones(email, motivo, origen, client_id) values (lower(btrim(p_email)), p_motivo, p_origen, p_client)
  on conflict do nothing;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.reunvo_suprimido(text,uuid), public.reunvo_suprimir(text,text,text,text,uuid) from public, anon, authenticated;
grant execute on function public.reunvo_suprimir(text,text,text,text,uuid) to anon, authenticated;   -- protegida por p_token

-- 1 · Idempotencia: una fila de campaigns por (cliente, empresa) en estado vivo. El flujo la reserva ANTES de enviar
--     ('enviando') y la confirma DESPUÉS ('sent' o 'error'). Un fallo a mitad de tanda no reenvía: la fila 'enviando'
--     bloquea la empresa hasta que alguien la revise (nunca se reintenta sola, porque no se sabe si salió).
--     Comprobado el 10-dic: 0 duplicados (cliente, empresa) en 'sent'; hay 1 par sent+draft_created (histórico del M&A),
--     por eso el índice cubre solo 'enviando' y 'sent'.
create unique index if not exists campaigns_vivo_uq on public.campaigns (client_id, company_id)
  where status in ('enviando','sent');

create or replace function public.reunvo_envio_reservar(p_client uuid, p_company uuid, p_subject text, p_preview text)
returns uuid language plpgsql security definer set search_path to 'public' as $$
declare v_id uuid;
begin
  insert into campaigns(company_id, client_id, status, email_subject, email_body_preview)
  values (p_company, p_client::text, 'enviando', p_subject, left(p_preview, 500))
  on conflict do nothing returning id into v_id;
  return v_id;   -- null = ya reservada o enviada: NO se envía
end $$;

create or replace function public.reunvo_envio_confirmar(p_id uuid, p_ok boolean, p_error text default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_co uuid;
begin
  update campaigns set status = case when p_ok then 'sent' else 'error' end,
                       error_log = case when p_ok then error_log else left(p_error, 500) end
   where id = p_id and status = 'enviando' returning company_id into v_co;
  if v_co is null then return jsonb_build_object('ok', false, 'motivo', 'no_estaba_enviando'); end if;
  if p_ok then update companies set status = 'sent', contacted_at = coalesce(contacted_at, now()) where id = v_co; end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.reunvo_envio_reservar(uuid,uuid,text,text), public.reunvo_envio_confirmar(uuid,boolean,text)
  from public, anon, authenticated;   -- solo service_role (n8n)

-- 3 · Lote diario. Tres cambios sobre la versión vigente (el resto, igual):
--   a) envio_aprobado ya no salta las comprobaciones de correo: dominio válido (no .invalid/.test/example.*),
--      email_mx_ok no falso y no suprimido. Sigue saltando SOLO las alertas de saludo, como hasta ahora.
--   b) Un cliente que no es DEMO nunca recibe filas DEMO (hoy ya lo garantiza reunvo_elegible al sustituir; aquí se
--      blinda también el envío).
--   c) Una campaña en 'error' no bloquea la empresa (puede volver a intentarse en otra tanda); cualquier otro estado
--      ('enviando', 'sent', 'draft_created', respondida, rebotada…) sigue bloqueando, igual que hoy. Lista negra, no blanca.
alter table public.companies add column if not exists email_mx_ok boolean;   -- lo rellena la verificación (Clay/MX)

do $$
declare d text; d2 text;
begin
  d := pg_get_functiondef('public.reunvo_lote_diario(uuid,integer,boolean)'::regprocedure);
  d2 := replace(d,
    $a$      and not exists (select 1 from campaigns ca
                       where ca.company_id = co.id and ca.client_id = p_client_id::text)$a$,
    $b$      and not exists (select 1 from campaigns ca
                       where ca.company_id = co.id and ca.client_id = p_client_id::text
                         and coalesce(ca.status,'') <> 'error')
      and split_part(lower(co.contact_email),'@',2) !~ '(^|\.)(invalid|test|example|localhost)$'
      and split_part(lower(co.contact_email),'@',2) !~ '^example\.'
      and co.email_mx_ok is not false
      and not reunvo_suprimido(co.contact_email, p_client_id)
      and (coalesce(c.target_region,'') = 'DEMO' or coalesce(co.region,'') <> 'DEMO')$b$);
  if d2 = d then raise exception 'reunvo_lote_diario: no se encontró el texto a cambiar'; end if;
  execute d2;
end $$;

-- Control (debe devolver lo mismo que antes para el M&A, salvo suprimidas o correos inválidos):
-- select jsonb_array_length(reunvo_lote_diario('<id_cliente_MA>', 5, true)->'empresas');
commit;
