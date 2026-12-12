-- 31 · Registro de envíos de Webnify. BORRADOR, NO APLICADO. Necesita el sí de Guillem en el chat de la app que lo aplica.
-- Webnify NO escribe en companies ni en nada del M&A: solo puede leer companies (company_id opcional, FK sin cascada).
-- Sin datos de empresas en este fichero (repo público).
begin;
set local statement_timeout = '30s';

create table if not exists public.webnify_envios (
  id               uuid primary key default gen_random_uuid(),
  company_id       uuid references public.companies(id) on delete set null,   -- opcional; nunca se escribe en companies
  dominio          text not null,                     -- en minúsculas, sin www ni protocolo
  empresa          text,
  nombre_contacto  text,
  email            text not null,                     -- en minúsculas
  asunto           text,
  demo_url         text,
  demo_commit      text,                              -- versión o commit de la demo
  nota_juez        numeric(4,2),                      -- nota del juez (0-10)
  creado_at        timestamptz not null default now(),
  enviado_at       timestamptz,
  enlace_caduca_at timestamptz,
  estado           text not null default 'borrador'
                   check (estado in ('borrador','enviado','respondido','baja','rebote')),
  respuesta_at     timestamptz,
  notas            text,
  check (dominio = lower(dominio) and dominio !~ '^(https?://|www\.)'),
  check (email = lower(email) and email ~ '^[^@\s]+@[^@\s]+\.[a-z]{2,}$'),
  check (nota_juez is null or nota_juez between 0 and 10),
  check (estado = 'borrador' or enviado_at is not null)
);
-- Un solo envío por (dominio, email).
create unique index if not exists webnify_envios_dominio_email_uq on public.webnify_envios (dominio, email);
create index if not exists webnify_envios_estado_idx on public.webnify_envios (estado, enviado_at);
create index if not exists webnify_envios_company_idx on public.webnify_envios (company_id) where company_id is not null;
alter table public.webnify_envios enable row level security;   -- sin políticas: solo service_role
revoke all on public.webnify_envios from anon, authenticated;

-- Resumen: una fila por estado y día de envío, más los enlaces caducados o a punto de caducar.
create or replace view public.webnify_envios_resumen with (security_invoker = true) as
select coalesce(enviado_at::date, creado_at::date) dia, estado,
       count(*) envios,
       count(*) filter (where respuesta_at is not null) con_respuesta,
       count(*) filter (where enlace_caduca_at < now()) enlace_caducado,
       count(*) filter (where enlace_caduca_at between now() and now() + interval '3 days') caduca_en_3_dias,
       round(avg(nota_juez), 2) nota_media
  from public.webnify_envios
 group by 1, 2;
revoke all on public.webnify_envios_resumen from anon, authenticated;
commit;

-- Control (solo lectura): select * from webnify_envios_resumen order by dia desc limit 30;
-- Reversión: drop view webnify_envios_resumen; drop table webnify_envios; (no toca ninguna otra tabla)
