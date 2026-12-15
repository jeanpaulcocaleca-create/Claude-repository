-- =====================================================================================================
-- Canopy OS · PAUSA DEL REGISTRO DE PREGUNTAS DEL CHAT (D-084)
-- Supabase → SQL Editor → New query → pegar TODO → Run. Es una sola transacción: si algo falla, no cambia nada.
-- Solo con la autorización del dueño. No es una migración: no cambia el número de versión de la base.
--
-- Para qué
--   Deja de guardar las preguntas nuevas que los visitantes le hacen a la Guía de la portada (public.chat_questions),
--   hasta que el dueño decida volver a grabarlas (lo indicado: después de la 0043, la guardia del registro). Les quita el
--   permiso de escribir en ese registro a los visitantes (anon) y a las sesiones del personal (authenticated).
-- Qué ven los visitantes: la Guía contesta igual, con lo que trae escrito. Cuando no sabe una respuesta sigue diciendo
--   «La guardé para el equipo del café», pero mientras dure la pausa esa pregunta NO se guarda: se pierde. La página no
--   muestra ningún error (manda la pregunta una vez y no espera respuesta).
-- Qué cambia para el personal: nada. Ninguna página del personal escribe en este registro.
-- Qué NO hace: no borra ni cambia ninguna pregunta guardada; el dueño las sigue leyendo igual; no toca ventas, caja,
--   cocina, menú, TV, fotos ni ninguna otra tabla; no toca la 0028 ni la 0043; no cambia ninguna regla de lectura.
-- Antes: que no esté corriendo un respaldo (el nocturno, a las 02:17, o un «Respaldo inmediato»); si coincidió y ese
--   respaldo salió en rojo, repítalo. Se puede correr cualquier otro día y hora, antes o después de la 0041; correrla dos
--   veces no cambia nada la segunda vez.
-- Después de restaurar en producción un respaldo tomado antes de la pausa, la pausa se deshace: vuelva a correrla.
-- Resultado bueno: una fila con registro_de_preguntas = «pausado» y visitantes_pueden_escribir = false. Guarde la fila:
--   preguntas_guardadas (o «más de 20 000») y permisos_antes, los permisos de toda la tabla antes de la pausa.
-- Si se detiene con «No quedó pausado…»: no cambió nada; copie el mensaje en el chat.
-- Volver a grabar (cuando el dueño lo decida, después de la 0043): supabase/tools/reanudar-registro-chat.sql.
-- =====================================================================================================
set local lock_timeout = '8s';   -- no espera a la portada; solo se detendría si otro cambio tuviera la tabla tomada más de 8 s

-- el permiso de toda la tabla y, si alguno existiera, el de cada columna
do $$
declare cols text;
begin
  perform set_config('canopy.pausa_permisos_antes',
                     coalesce((select relacl::text from pg_class where oid = 'public.chat_questions'::regclass), '-'), true);
  select string_agg(quote_ident(attname), ', ' order by attnum) into cols
    from pg_attribute where attrelid = 'public.chat_questions'::regclass and attnum > 0 and not attisdropped;
  execute format('revoke insert (%s) on table public.chat_questions from public, anon, authenticated', cols);
  execute 'revoke insert on table public.chat_questions from public, anon, authenticated';
  if has_any_column_privilege('anon', 'public.chat_questions', 'insert')
     or has_any_column_privilege('authenticated', 'public.chat_questions', 'insert') then
    raise exception 'No quedó pausado: un visitante o una sesión del personal todavía puede escribir en el registro. No se cambió nada; avise al asistente.';
  end if;
end $$;

-- cuenta 20 001 preguntas como máximo (el tope total de la 0043 es 20 000): rápido aunque el registro esté muy lleno, así
-- que contar no puede tardar tanto que deshaga la pausa
select 'pausado' as registro_de_preguntas,
       has_any_column_privilege('anon', 'public.chat_questions', 'insert') as visitantes_pueden_escribir,
       has_any_column_privilege('authenticated', 'public.chat_questions', 'insert') as personal_puede_escribir,
       (select case when n > 20000 then 'más de 20 000' else n::text end
          from (select count(*) as n from (select 1 from public.chat_questions limit 20001) q) c) as preguntas_guardadas,
       pg_size_pretty(pg_total_relation_size('public.chat_questions')) as tamano_del_registro,
       public.canopy_schema_version() as version_de_la_base,
       current_setting('canopy.pausa_permisos_antes', true) as permisos_antes;
