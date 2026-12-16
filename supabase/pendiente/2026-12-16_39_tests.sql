-- 39 · TESTS. Se ejecuta DESPUÉS del 39 y siempre acaba en ROLLBACK: no deja nada.
-- Usa dominios de prueba (*.invalid), que ninguna empresa real tiene, sobre el cliente M&A. Fuera de 9:00-10:00.
begin;
-- T1 · categorías y prioridad
select public.reunvo_bloqueo_alta(array['https://www.t39-a.invalid/x','T39-A.invalid'], 'respondio_2026', 'test39');
select public.reunvo_bloqueo_alta(array['t39-a.invalid'], 'cliente_mandato', 'test39');
select public.reunvo_bloqueo_alta(array['t39-b.invalid'], 'respondio_2026', 'test39');
select public.reunvo_bloqueo_alta(array['t39-c.invalid'], 'vendida', 'test39');
-- T2 · genéricos y vacíos se rechazan
select public.reunvo_bloqueo_alta(array['gmail.com','', null], 'baja', 'test39') ->> 'cargados' = '0' as t2_genericos_rechazados;
-- T3 · recontactar solo anula respondio_2026
select public.reunvo_recontactar_alta(array['t39-a.invalid','t39-b.invalid','t39-c.invalid'], 'test39');
select
  public.reunvo_bloqueo_categoria('2c749255-e0fa-4987-8163-9895dedb395d', 'www.t39-a.invalid', null) = 'cliente_mandato' as t3a_mandato_gana,
  public.reunvo_bloqueo_categoria('2c749255-e0fa-4987-8163-9895dedb395d', null, 'x@t39-b.invalid') is null           as t3b_recontactar_gana,
  public.reunvo_bloqueo_categoria('2c749255-e0fa-4987-8163-9895dedb395d', 't39-c.invalid', null) = 'vendida'         as t3c_vendida_gana,
  public.reunvo_bloqueo_categoria('2c749255-e0fa-4987-8163-9895dedb395d', null, 'x@gmail.com') is null               as t3d_generico_no_bloquea,
  public.reunvo_bloqueo_categoria('00000000-0000-0000-0000-000000000000', 't39-a.invalid', null) is null             as t3e_otro_cliente_no;
-- T3b · recontactar_desde: futura bloquea aunque esté en la lista blanca; pasada desbloquea solo respondio_2026
select public.reunvo_bloqueo_alta(array['t39-d.invalid','t39-e.invalid'], 'respondio_2026', 'test39b', null,
         '2c749255-e0fa-4987-8163-9895dedb395d', '2099-01-01');
select public.reunvo_recontactar_alta(array['t39-d.invalid'], 'test39b');
select public.reunvo_bloqueo_alta(array['t39-f.invalid'], 'respondio_2026', 'test39b', null,
         '2c749255-e0fa-4987-8163-9895dedb395d', '2020-01-01');
select public.reunvo_bloqueo_alta(array['t39-g.invalid'], 'contacto_otro', 'test39b', null,
         '2c749255-e0fa-4987-8163-9895dedb395d', '2020-01-01');
select
  public.reunvo_bloqueo_categoria('2c749255-e0fa-4987-8163-9895dedb395d', 't39-d.invalid', null) = 'respondio_2026' as t3f_fecha_futura_gana_a_lista,
  public.reunvo_bloqueo_categoria('2c749255-e0fa-4987-8163-9895dedb395d', 't39-e.invalid', null) = 'respondio_2026' as t3g_fecha_futura_bloquea,
  public.reunvo_bloqueo_categoria('2c749255-e0fa-4987-8163-9895dedb395d', 't39-f.invalid', null) is null             as t3h_fecha_pasada_libera,
  public.reunvo_bloqueo_categoria('2c749255-e0fa-4987-8163-9895dedb395d', 't39-g.invalid', null) = 'contacto_otro'  as t3i_fecha_no_libera_otras;
-- T4 · repetir la carga no duplica
select public.reunvo_bloqueo_alta(array['t39-c.invalid'], 'vendida', 'test39', '2026-12-16');
select count(*) = 4 as t4_sin_duplicados from public.bloqueo_dominios where origen = 'test39';
-- T5 · el envío salta una empresa en cola aunque esté aprobada (la saca a no_contactar con motivo)
--      Se toma 1 empresa real en cola del M&A, se le pone un dominio de prueba dentro de la transacción y se mira.
with e as (select id from public.companies
            where assigned_client_id = '2c749255-e0fa-4987-8163-9895dedb395d' and status = 'pilot_pending' limit 1)
update public.companies co set domain = 't39-c.invalid', envio_aprobado = true from e where co.id = e.id;
select public.reunvo_lote_diario('2c749255-e0fa-4987-8163-9895dedb395d', 1, true) - 'empresas' as t5_salida;
select count(*) = 1 as t5_sacada_con_motivo from public.companies
 where domain = 't39-c.invalid' and status = 'no_contactar' and bloqueo_motivo = 'vendida';
-- T6 · el panel
select (public.reunvo_admin_bloqueos('token-falso') ->> 'error') = 'token' as t6_sin_token;
rollback;
