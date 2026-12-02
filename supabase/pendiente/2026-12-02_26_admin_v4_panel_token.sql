-- 26 · Panel admin v4: botón «Abrir panel» por cliente (2-dic)
-- La v3 recibía clients.panel_token dentro de reunvo_admin (solo con la clave de admin) y pintaba
-- «Ver su panel». La v4 (SQL 25) dejó de devolverlo. Este cambio añade el campo a reunvo_admin_v4.
-- El token solo viaja en la respuesta autenticada (reunvo_es_admin); no aparece en el HTML ni en el repo.
-- Reversible: restaurar desde reunvo_backup_funciones_v2 '[pre26]'.
begin;
insert into public.reunvo_backup_funciones_v2(signatura, definicion, guardada_at)
select '[pre26] '||p.oid::regprocedure::text, pg_get_functiondef(p.oid), now()
  from pg_proc p where p.oid = 'public.reunvo_admin_v4'::regproc;

do $$
declare d text; d2 text;
begin
  d  := pg_get_functiondef('public.reunvo_admin_v4'::regproc);
  d2 := replace(d, 'jsonb_build_object(''id'', c.id, ''nombre''',
                   'jsonb_build_object(''id'', c.id, ''panel_token'', c.panel_token, ''nombre''');
  if (length(d2) - length(d)) <> length(' ''panel_token'', c.panel_token,') then
    raise exception 'reunvo_admin_v4: se esperaba 1 cambio y hay %', (length(d2) - length(d)) / length(' ''panel_token'', c.panel_token,');
  end if;
  execute d2;
end $$;
commit;
