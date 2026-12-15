-- =====================================================================================================
-- Canopy OS · REVERSIÓN DE LA MIGRACIÓN 0046 (marcas guardadas en la tableta, versión 6)
-- Supabase → SQL Editor → New query → pegar TODO → Run. Es una sola transacción: si algo falla, no cambia nada.
-- Úsela solo por una falla de una función de la 0046, así lo decide el dueño, fuera del horario de atención. Lo normal
-- para dejar de usar las marcas guardadas es APAGAR el interruptor (Inicio → Ajustes del sistema), no esta reversión.
-- Antes: apagar el interruptor, revisar (aprobar o rechazar) las marcas guardadas pendientes y volver a publicar las
-- páginas anteriores. Una página nueva sin la 0046 se comporta como la versión 1 (nombres y hoja de papel).
--
-- Qué hace
--   * Deja APAGADO el ajuste «Marcas guardadas en la tableta» (clock_offline = off; si estaba encendido, con una línea en
--     la bitácora): si la 0046 se vuelve a aplicar, empieza apagada.
--   * Quita las 7 funciones que llaman las páginas (reloj_guardadas_estado, reloj_guardada_subir, reloj_marcar,
--     reloj_guardada_confirmar, reloj_guardadas_lista, reloj_guardadas_revisar, reloj_guardadas_periodo) y 9 internas
--     (_reloj_guardar, _reloj_efecto, _reloj_falta, _reloj_cadena, _reloj_vivas, _reloj_dicho, _reloj_lock, _reloj_modo,
--     _reloj_reglas).
--   * Quita la 0046 del registro de migraciones.
-- Qué NO hace: no borra ningún dato ni cambia ninguna función de antes. Las tablas clock_kept_punches y
--   clock_kept_reviews quedan con lo que tengan y siguen protegidas contra cambios y borrados (_reloj_inmutable y sus
--   dos disparadores quedan). Los turnos que crearon las aprobaciones siguen siendo turnos de time_entries (se corrigen,
--   si hiciera falta, con la corrección de turnos de siempre). El ajuste, su descripción y la confirmación del contador
--   quedan (son ajustes, no registros).
-- Se niega si la 0046 no está aplicada o si hay una migración posterior aplicada (revierta esa primero).
-- Después: release-check.sql dice migrations_missing = [46, 47] (la 0047 se revierte antes).
-- =====================================================================================================
do $$
begin
  if not exists (select 1 from canopy.migrations where version = 46) then
    raise exception 'La migración 0046 no está aplicada: no hay nada que revertir. No se cambió nada.';
  end if;
  if exists (select 1 from canopy.migrations where version > 46) then
    raise exception 'Hay una migración posterior a la 0046 aplicada (%): revierta esa primero. No se cambió nada.',
      (select string_agg(version::text, ', ' order by version) from canopy.migrations where version > 46);
  end if;
end $$;
set local lock_timeout = '8s';

-- 0) el interruptor queda apagado (un ajuste, no un registro del negocio): la bitácora dice cómo estaba ---------------------
insert into public.audit_log (action, manager_id, manager_name, target_id, summary, details)
  select 'setting_change', null, 'reversión 0046', s.key, s.key || ': ' || (s.value #>> '{}') || ' → off (reversión de la 0046)',
         jsonb_build_object('before', s.value, 'after', '"off"'::jsonb, 'reversion', true)
    from public.settings s where s.key = 'clock_offline' and s.value <> '"off"'::jsonb;
update public.settings set value = '"off"'::jsonb, updated_at = now(), updated_by = 'reversión 0046'
 where key = 'clock_offline' and value <> '"off"'::jsonb;

-- 1) las funciones (primero las que llaman las páginas, después las internas) ----------------------------------------------
drop function if exists public.reloj_guardadas_periodo(uuid);
drop function if exists public.reloj_guardadas_revisar(uuid[], text, text, uuid, text, text, jsonb);
drop function if exists public.reloj_guardadas_revisar(uuid[], text, text, uuid, text, text);
drop function if exists public.reloj_guardadas_lista(date, date);
drop function if exists public.reloj_guardada_confirmar(uuid, text, uuid[], boolean);
drop function if exists public.reloj_marcar(uuid, text, uuid, text, uuid, boolean);
drop function if exists public.reloj_guardada_subir(uuid, uuid, text, timestamptz, timestamptz, text, text);
drop function if exists public.reloj_guardadas_estado();
drop function if exists public._reloj_guardar(uuid, uuid, text, timestamptz, timestamptz, text, text, text);
drop function if exists public._reloj_efecto(uuid);
drop function if exists public._reloj_falta(uuid);
drop function if exists public._reloj_cadena(uuid);
drop function if exists public._reloj_vivas(uuid);
drop function if exists public._reloj_dicho(uuid, boolean);
drop function if exists public._reloj_lock(uuid);
drop function if exists public._reloj_modo();
drop function if exists public._reloj_reglas();

-- 2) el registro de migraciones --------------------------------------------------------------------------------------------
delete from canopy.migrations where version = 46;
notify pgrst, 'reload schema';

select 'listo: la 0046 se quitó; las marcas guardadas, sus revisiones y los turnos aprobados quedan como estaban' as resultado;
