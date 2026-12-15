-- =====================================================================================================
-- Canopy OS · VOLVER A GRABAR EL REGISTRO DE PREGUNTAS DEL CHAT (deshace supabase/tools/pausa-registro-chat.sql, D-084)
-- Supabase → SQL Editor → New query → pegar TODO → Run. Es una sola transacción: si algo falla, no cambia nada.
-- Solo cuando el dueño lo decida, después de aplicar la 0043 (la guardia del registro). Sin la guardia de la 0043 activa,
-- se niega sin cambiar nada. Si aun así el dueño decide volver a grabar antes de la 0043, quite los dos guiones del
-- principio de la línea marcada abajo (es una decisión a propósito, no un paso de rutina).
--
-- Qué hace: les devuelve a los visitantes (anon) y a las sesiones del personal (authenticated) el permiso de escribir
--   preguntas nuevas en public.chat_questions, en toda la tabla: queda como antes de la pausa en una base construida con
--   las migraciones (no tienen permisos por columnas en este registro; uno puesto a mano antes de la pausa no vuelve).
--   La regla «visitors can ask» y las guardias de la 0028 y de la 0043 siguen decidiendo qué se guarda.
-- Qué NO hace: no borra ni cambia ninguna pregunta; no toca ninguna otra tabla; no cambia el número de versión.
-- Resultado bueno: registro_de_preguntas = «grabando», visitantes_pueden_escribir = true y guardia_0043 = «activa».
-- Si se detiene con un mensaje: no cambió nada; copie el mensaje en el chat.
-- =====================================================================================================
set local lock_timeout = '8s';
-- set local canopy.reanudar_sin_la_0043 = 'si';   -- ← quite los dos guiones solo para volver a grabar antes de la 0043

do $$
declare guardia boolean;
begin
  guardia := exists (select 1 from pg_trigger where tgrelid = 'public.chat_questions'::regclass
                      and tgname = 'chat_questions_guard_total' and tgenabled in ('O', 'A'));
  if not guardia and coalesce(current_setting('canopy.reanudar_sin_la_0043', true), '') <> 'si' then
    raise exception 'Falta la guardia de la 0043 (o está desactivada): no se volvió a grabar y no se cambió nada. Aplique antes la 0043.';
  end if;
  grant insert on table public.chat_questions to anon, authenticated;
  if not has_table_privilege('anon', 'public.chat_questions', 'insert')
     or not has_table_privilege('authenticated', 'public.chat_questions', 'insert') then
    raise exception 'No quedó grabando: el permiso no se pudo devolver. No se cambió nada; avise al asistente.';
  end if;
end $$;

select 'grabando' as registro_de_preguntas,
       has_table_privilege('anon', 'public.chat_questions', 'insert') as visitantes_pueden_escribir,
       case when exists (select 1 from pg_trigger where tgrelid = 'public.chat_questions'::regclass
                          and tgname = 'chat_questions_guard_total' and tgenabled in ('O', 'A')) then 'activa'
            else 'falta (se volvió a grabar a propósito sin ella)' end as guardia_0043,
       public.canopy_schema_version() as version_de_la_base;
