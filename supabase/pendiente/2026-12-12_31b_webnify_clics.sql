-- 31b · Webnify: clics de la demo (GoatCounter). BORRADOR, NO APLICADO. El 31 ya está aplicado (12-dic); esto lo amplía.
-- Necesita el sí de Guillem en el chat de la app que lo aplica. Solo toca webnify_envios y su vista.
begin;
set local statement_timeout = '30s';
alter table public.webnify_envios
  add column if not exists demo_ruta      text,                       -- ruta /v/<id>/ que mide GoatCounter
  add column if not exists primer_clic_at timestamptz,
  add column if not exists visitas        integer not null default 0;
alter table public.webnify_envios drop constraint if exists webnify_envios_visitas_chk;
alter table public.webnify_envios add constraint webnify_envios_visitas_chk check (visitas >= 0);
create unique index if not exists webnify_envios_demo_ruta_uq on public.webnify_envios (demo_ruta) where demo_ruta is not null;

create or replace view public.webnify_envios_resumen with (security_invoker = true) as
select coalesce(enviado_at::date, creado_at::date) dia, estado,
       count(*) envios,
       count(*) filter (where respuesta_at is not null) con_respuesta,
       count(*) filter (where enlace_caduca_at < now()) enlace_caducado,
       count(*) filter (where enlace_caduca_at between now() and now() + interval '3 days') caduca_en_3_dias,
       round(avg(nota_juez), 2) nota_media,
       count(*) filter (where primer_clic_at is not null or visitas > 0) con_clic,
       coalesce(sum(visitas), 0) visitas
  from public.webnify_envios
 group by 1, 2;
revoke all on public.webnify_envios_resumen from anon, authenticated;
commit;
-- Reversión: drop index webnify_envios_demo_ruta_uq; alter table webnify_envios drop column demo_ruta, drop column primer_clic_at,
--   drop column visitas; y recrear la vista del 31.
