-- 08 · GUARDA DE CAMPAIGNS SIN DESCARTE SILENCIOSO. APLICADO el 28-nov (copia previa en reunvo_backup_funciones_v2, signatura «[pre08]»).
-- Problema: con 06, un INSERT en campaigns que no cumple el dueño único devuelve NULL desde el trigger y
-- PostgREST responde 201 con []. El flujo n8n sigue y «Marcar Como Procesada» deja la empresa en sent/draft_created
-- sin campaña registrada.
-- Cambio:
--  · status = 'sent' (el correo YA salió): se registra igual, con error_log y aviso a Guillem. La verdad queda en la
--    base (y la empresa no vuelve a salir para nadie por el «nunca a quien ya se escribió»).
--  · Cualquier otro caso (borrador, cambio de client_id, client_id no uuid): ERROR. PostgREST devuelve 400 y n8n se
--    para antes de «Marcar Como Procesada». El aviso no se guarda (la transacción se deshace): la señal es el error.
-- Complemento en n8n (no aplicado): nodo de código entre «Insertar en Campaigns» y «Marcar Como Procesada» que
-- falle si la respuesta (Prefer: return=representation) no trae una fila con id; y en «Comprobar Dueño (RPC)» la
-- cabecera Accept-Encoding: identity (sin ella la respuesta puede llegar como flujo y el candado bloquea todo).
-- Prueba: supabase/pruebas/guarda_sin_silencio.sql (réplica).
-- Vuelta atrás: 2026-11-28_08_99_vuelta_atras.sql (restaura la versión de 06).
begin;
CREATE OR REPLACE FUNCTION public.reunvo_campania_guarda()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare ok boolean := false; es_uuid boolean := coalesce(new.client_id ~ '^[0-9a-f-]{36}$', false);
begin
  if new.company_id is not null and es_uuid then
    ok := coalesce(reunvo_puede_enviar(new.client_id::uuid, new.company_id), false);
  end if;
  if ok then return new; end if;
  if tg_op = 'INSERT' and new.status = 'sent' and es_uuid then
    new.error_log := concat_ws(' | ', nullif(new.error_log, ''), 'dedup: enviado sin ser dueño');
    insert into avisos_guillem(tipo, client_id, company_id, texto)
    values ('dedup_enviado_sin_dueno', new.client_id::uuid, new.company_id,
            'Correo ya enviado a una empresa de otro cliente: registrado igualmente. Revisar.');
    return new;
  end if;
  raise exception 'reunvo_dedup_bloqueado: la empresa % no es de este cliente (%)', new.company_id, new.client_id
    using errcode = 'P0001', hint = 'No marcar la empresa como procesada.';
end $function$;
revoke execute on function public.reunvo_campania_guarda() from public, anon, authenticated;
commit;
