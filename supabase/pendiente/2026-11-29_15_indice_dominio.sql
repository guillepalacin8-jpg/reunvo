-- 15 · ARREGLO DEL «QUITAR» DEL PANEL (y de toda búsqueda de reemplazo). PROPUESTA, NO EJECUTADO.
-- Causa: reunvo_libre_para busca por dominio con reunvo_dominio(o.domain) = …. El índice de 06 es PARCIAL
-- (where domain is not null) y reunvo_dominio se inlinea con coalesce(), así que el planificador no puede usarlo:
-- cada comprobación recorre con regexp las ~2.700 empresas con dueño. buscar_reemplazo tarda ~14 s y el panel
-- (rol anon, statement_timeout 3 s) se corta: client_toggle_company se deshace entero y la empresa no se quita.
-- Afecta a todos los clientes desde 06 (también al panel de M&A).
-- Arreglo: el mismo índice sin condición. Solo DDL, sin tocar datos.
create index if not exists companies_domain_n_all_idx on public.companies (public.reunvo_dominio(domain));
analyze public.companies;
-- El parcial de 06 queda sin uso; se puede borrar más adelante: drop index if exists public.companies_domain_n_idx;
-- Vuelta atrás: drop index if exists public.companies_domain_n_all_idx;
