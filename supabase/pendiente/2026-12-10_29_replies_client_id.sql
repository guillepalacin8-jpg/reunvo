-- 29 · email_replies.client_id nulo en respuestas del M&A. BORRADOR, NO APLICADO. Requiere el sí de Guillem.
-- Causa: «Reply Analysis 3M» (n8n) hace upsert con client_id: null y Prefer: resolution=merge-duplicates, así que
-- crea filas sin cliente y pisa el client_id de las que ya escribió el lector. El panel solo cuenta las que lo tienen.
-- Arreglo en tres partes:
--   a) n8n, «Build Upsert Payload» de 3M: client_id = <id_cliente_MA> (o quitar la clave del payload). Cambio de flujo:
--      sí aparte de Guillem; el trigger de (c) ya lo cubre aunque (a) no se haga.
--   b) backfill de TODAS las filas con client_id nulo: 337 a 10-dic (199 de empresas del M&A, 132 de empresas sin dueño
--      y 6 sin company_id). Base (R0): el lector solo lee el buzón del M&A, así que toda fila de email_replies es del M&A.
--      Solo se toca email_replies; companies no se modifica.
--   c) trigger BEFORE INSERT OR UPDATE: si client_id llega nulo, en UPDATE conserva el anterior y si no pone el del M&A.
--      No mira companies: el dueño actual de la empresa puede ser otro cliente y la respuesta sigue siendo del buzón del M&A.
--      Si algún día se leyera otro buzón (hoy lo prohíbe R0), habría que cambiar este trigger antes.
-- El trigger no lee contenido de respuestas.
-- Placeholder: <id_cliente_MA>. Reversión: drop trigger + drop function; el backfill se deshace con la lista de ids
-- guardada en reunvo_backup_replies_29.

-- PASO 0 · SOLO LECTURA (antes y después). set statement_timeout = '5s';
-- select count(*) filter (where r.client_id is null) nulas,
--        count(*) filter (where r.client_id is null and coalesce(co.assigned_client_id, co.cliente_id_asignado) = '<id_cliente_MA>') nulas_ma,
--        count(*) filter (where r.client_id is null and coalesce(co.assigned_client_id, co.cliente_id_asignado) is distinct from '<id_cliente_MA>') nulas_otras
--   from email_replies r left join companies co on co.id = r.company_id;
-- 10-dic: nulas 337, nulas_ma 199, nulas_otras 138 (132 sin dueño ni campañas y 6 sin empresa). Ninguna de otro cliente.
-- El backfill cubre las 337.

begin;
set local statement_timeout = '30s';

-- b) Backfill de todas las nulas al M&A, guardando qué filas se cambian.
create table if not exists public.reunvo_backup_replies_29 (reply_id uuid primary key, cambiado_at timestamptz default now());
alter table public.reunvo_backup_replies_29 enable row level security;

with cambiadas as (
  update public.email_replies r
     set client_id = '<id_cliente_MA>'::uuid
   where r.client_id is null
  returning r.id)
insert into public.reunvo_backup_replies_29(reply_id) select id from cambiadas on conflict do nothing;

-- c) Trigger: nunca deja client_id nulo si la empresa tiene dueño, ni deja que un upsert lo borre.
create or replace function public.reunvo_replies_client_id() returns trigger
language plpgsql security definer set search_path to 'public' as $$
begin
  if new.client_id is null then
    if tg_op = 'UPDATE' and old.client_id is not null then
      new.client_id := old.client_id;
    else
      new.client_id := '<id_cliente_MA>'::uuid;   -- R0: único buzón leído
    end if;
  end if;
  return new;
end $$;
revoke all on function public.reunvo_replies_client_id() from public, anon, authenticated;

drop trigger if exists email_replies_client_id on public.email_replies;
create trigger email_replies_client_id before insert or update on public.email_replies
  for each row execute function public.reunvo_replies_client_id();

-- Control: debe dar el mismo número que nulas del PASO 0 (337 a 10-dic) y quedar 0 nulas.
select count(*) nulas_tras from public.email_replies where client_id is null;
select count(*) backfill from public.reunvo_backup_replies_29;
commit;

-- Verificación al día siguiente (solo lectura): respuestas nuevas de 3M y del lector con client_id informado.
-- select count(*) filter (where client_id is null) nulas_24h, count(*) total_24h
--   from email_replies where detected_at > now() - interval '24 hours';
-- Comprobado el 10-dic (information_schema): email_replies.id, client_id y company_id son uuid, igual que
-- companies.assigned_client_id y cliente_id_asignado. email_replies no tiene created_at: usa replied_at y detected_at.
