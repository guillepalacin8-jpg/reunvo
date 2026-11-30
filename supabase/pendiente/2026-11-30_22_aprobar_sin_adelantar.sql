-- 22 · APROBAR NO ADELANTA LA FECHA DE ENVÍO. PROPUESTA, NO EJECUTADO. Necesita el «sí» de Guillem. Requiere 20.
-- Decisión de Guillem (30-nov): «que no adelante la fecha de envíos ya que esta ya será acordada y cuando ya llevemos
-- varias campañas si se adelanta se deberán enviar más mails de los acordados al mes».
-- Regla: aprobar una lista (una o todas) solo la marca como aprobada; inicio_envio y adelantado no cambian.
-- Otros caminos revisados: reunvo_ciclo_lotes (aprobación automática) solo puede RETRASAR el inicio hasta el fin de la
-- lista en curso (greatest), nunca adelantarlo; reunvo_crear_lote fija la fecha al crear la lista; client_panel solo la
-- muestra. Ningún lote en producción tiene adelantado = true ni motivo 'aprobacion' (comprobado el 30-nov).
-- client_aprobar_todas, client_lote_verificado y client_desaprobar_todas no cambian: usan esta función.
begin;
insert into public.reunvo_backup_funciones_v2 (signatura, definicion)
select 'public.reunvo_aprobar_lote_cliente(uuid) [pre22]', pg_get_functiondef('public.reunvo_aprobar_lote_cliente(uuid)'::regprocedure)
on conflict (signatura) do nothing;
CREATE OR REPLACE FUNCTION public.reunvo_aprobar_lote_cliente(p_lote uuid, OUT inicio date, OUT motivo text, OUT empresas int)
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare l record;
begin
  select lo.* into l from lotes lo where lo.id = p_lote and lo.estado = 'cliente' for update;
  if not found then return; end if;
  inicio := l.inicio_envio;                                   -- la fecha acordada no se toca
  motivo := coalesce(l.inicio_motivo, 'fecha_fijada');
  update lotes set estado = 'guille', cerrado_cliente_at = now(),
         inicio_original = coalesce(inicio_original, l.inicio_envio)
   where id = l.id;
  select count(*) into empresas from companies where lote_id = l.id and status = 'pilot_pending' and not coalesce(excluded_by_client,false);
end $function$;
revoke execute on function public.reunvo_aprobar_lote_cliente(uuid) from public, anon, authenticated;
commit;
-- Vuelta atrás: restaurar 'public.reunvo_aprobar_lote_cliente(uuid) [pre22]' desde reunvo_backup_funciones_v2.
