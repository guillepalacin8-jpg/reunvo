-- Vuelta atrás de 08: vuelve a la guarda de 06 (descarta en silencio y avisa).
begin;
CREATE OR REPLACE FUNCTION public.reunvo_campania_guarda()
 RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare ok boolean := false;
begin
  if new.company_id is not null and new.client_id ~ '^[0-9a-f-]{36}$' then
    ok := coalesce(reunvo_puede_enviar(new.client_id::uuid, new.company_id), false);
  end if;
  if not coalesce(ok, false) then
    if new.client_id ~ '^[0-9a-f-]{36}$' then
      insert into avisos_guillem(tipo, client_id, company_id, texto)
      values ('dedup_bloqueado', new.client_id::uuid, new.company_id, 'Envío bloqueado: la empresa pertenece a otro cliente.');
    end if;
    return null;
  end if;
  return new;
end $function$;
revoke execute on function public.reunvo_campania_guarda() from public, anon, authenticated;
commit;
