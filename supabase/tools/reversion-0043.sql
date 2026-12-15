-- =====================================================================================================
-- Canopy OS · REVERSIÓN DE LA MIGRACIÓN 0043 (guardia del registro de preguntas del chat)
-- Supabase → SQL Editor → New query → pegar TODO → Run. Es una sola transacción: si algo falla, no cambia nada.
-- Úsela solo si la guardia de la 0043 causa un problema (por ejemplo, el chat de la portada deja de anotar preguntas
-- que sí deberían quedar), así lo decide el dueño. No hace falta volver a publicar nada: la portada nunca dependió de
-- la guardia.
--
-- Qué hace
--   * Quita el disparador chat_questions_guard_total y su función public._chat_questions_total_guard().
--   * Quita el índice chat_questions_asked_at_idx.
--   * Quita la 0043 del registro de migraciones (la base vuelve a la versión 42).
-- Qué NO hace: no borra ni cambia ninguna pregunta guardada. La guardia de la 0028 (a lo sumo 500 letras y 20
--   preguntas por hora por visita) queda como estaba. Sin la 0043 vuelve el riesgo que la 0043 cubría: el registro sin
--   un tope para todos los visitantes.
-- Se niega si la 0043 no está aplicada o si hay una migración posterior aplicada (revierta esa primero).
-- Después: release-check.sql dice migrations_missing = [43, 44, 45, 46, 47] (la 0047, la 0046, la 0045 y la 0044 se revierten antes).
-- =====================================================================================================
do $$
begin
  if not exists (select 1 from canopy.migrations where version = 43) then
    raise exception 'La migración 0043 no está aplicada: no hay nada que revertir. No se cambió nada.';
  end if;
  if exists (select 1 from canopy.migrations where version > 43) then
    raise exception 'Hay una migración posterior a la 0043 aplicada (%): revierta esa primero. No se cambió nada.',
      (select string_agg(version::text, ', ' order by version) from canopy.migrations where version > 43);
  end if;
end $$;
set local lock_timeout = '8s';

drop trigger if exists chat_questions_guard_total on public.chat_questions;
drop function if exists public._chat_questions_total_guard();
drop index if exists public.chat_questions_asked_at_idx;
delete from canopy.migrations where version = 43;
notify pgrst, 'reload schema';

select 'listo: la 0043 se quitó; las preguntas guardadas quedan como estaban y la guardia de la 0028 sigue' as resultado;
