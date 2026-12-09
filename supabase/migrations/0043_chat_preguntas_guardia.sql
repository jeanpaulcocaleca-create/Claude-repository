-- =====================================================================================================
-- Canopy OS · migración 0043 · Guardia del registro de preguntas del chat de la portada
-- Pegar TODO en Supabase → SQL Editor → New query → Run. Requiere: 0042. Una sola transacción.
--
-- Qué hace (D-0XX)
--   La portada anota sin ingreso, con la llave pública, cada pregunta que un visitante le hace a la Guía del Jardín
--   (public.chat_questions). La 0028 puso un tope por visita. Esta migración agrega una guardia para TODO el registro,
--   la mande quien la mande:
--     * cada pregunta: a lo sumo 300 letras (la página manda 300 como máximo); la respuesta que usó la guía, a lo sumo
--       64 (la página manda un nombre corto o nada). Más largo: se rechaza con «too_long», como en la 0028;
--     * la hora de cada pregunta la pone la base, no la página;
--     * a lo sumo 20 preguntas guardadas por minuto y 200 por hora, entre todos los visitantes;
--     * a lo sumo 20 000 preguntas guardadas en total. Llegado ese número no se guarda ninguna nueva hasta que el
--       dueño decida qué hacer con el registro (leerlo, archivarlo o dejar de grabar: plan del 2026-11-29, decisión 5);
--     * dos preguntas en el mismo instante se cuentan de a una: la segunda no se guarda.
--   Una pregunta por encima de un tope simplemente no se guarda: la base no avisa error y la página sigue igual
--   (la página nunca esperó respuesta del registro: el chat contesta con lo que trae escrito).
-- Qué cambia para el personal: nada. Para los visitantes: nada; el chat contesta igual.
-- Qué cambia en la base: una función y un disparador nuevos en public.chat_questions (corre después del de la 0028)
--   y un índice por la hora de las preguntas. Ninguna fila existente cambia; ninguna regla ni permiso cambia.
-- Antes de aplicarla: «Respaldo inmediato» en verde y, solo lectura, cuántas preguntas hay hoy
--   (select count(*) from public.chat_questions): con 20 000 o más no se guardaría ninguna nueva.
-- Reversión: supabase/tools/reversion-0043.sql (quita el disparador, la función y el índice; las preguntas quedan).
-- Guía: docs/ACTIVACION-RESPALDO-Y-CHAT.md.
-- =====================================================================================================
select canopy.migration_begin(43, 'chat_preguntas_guardia');
set local lock_timeout = '8s';   -- the index waits for the page's inserts at most this long, then the paste stops whole

-- the caps below count by the time of each question
create index if not exists chat_questions_asked_at_idx on public.chat_questions (asked_at);

create or replace function public._chat_questions_total_guard()
returns trigger language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if length(coalesce(new.message, '')) > 300 then raise exception 'too_long: a lo sumo 300 letras' using errcode = 'P0001'; end if;
  if length(coalesce(new.matched, '')) > 64 then raise exception 'too_long: respuesta desconocida' using errcode = 'P0001'; end if;
  new.asked_at := now();
  -- one question at a time is counted; one sent in the same instant as another is not kept
  if not pg_try_advisory_xact_lock(hashtext('public.chat_questions total guard')) then return null; end if;
  -- the windows end at the present moment: a time later than now (written before this migration) counts in none
  select count(*) into n from (select 1 from public.chat_questions
                                where asked_at > now() - interval '1 minute' and asked_at <= clock_timestamp() limit 20) s;
  if n >= 20 then return null; end if;
  select count(*) into n from (select 1 from public.chat_questions
                                where asked_at > now() - interval '1 hour' and asked_at <= clock_timestamp() limit 200) s;
  if n >= 200 then return null; end if;
  select count(*) into n from (select 1 from public.chat_questions limit 20000) s;
  if n >= 20000 then return null; end if;
  return new;
end $$;
revoke all on function public._chat_questions_total_guard() from public, anon, authenticated;
-- named after 0028's chat_questions_guard so that one runs first (triggers fire in name order): its per-visit refusal
-- keeps its message
drop trigger if exists chat_questions_guard_total on public.chat_questions;
create trigger chat_questions_guard_total before insert on public.chat_questions
  for each row execute function public._chat_questions_total_guard();

select canopy.migration_end(43, 'chat_preguntas_guardia');
notify pgrst, 'reload schema';
