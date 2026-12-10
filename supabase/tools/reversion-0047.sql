-- =====================================================================================================
-- Canopy OS · REVERSIÓN DE LA MIGRACIÓN 0047 (sitio público separado, parte 1: las lecturas públicas de forma fija)
-- Supabase → SQL Editor → New query → pegar TODO → Run. Es una sola transacción: si algo falla, no cambia nada.
-- Úsela solo si la 0047 causa un problema, así lo decide el dueño. ANTES deje vacía la dirección del sitio publicado
-- (website/config.js, «publico») y publique: las páginas vuelven a leer como antes de la versión 7. Sin eso, una página
-- que confía en la copia publicada sigue mostrándola, sin su lectura viva: sin precios en las TV pasados 10 minutos.
--
-- Qué hace
--   * Quita public.sitio_menu(text, text), public.sitio_tablero(), public.sitio_pantalla(text),
--     public.sitio_menu_habitacion(text, text, text), public.sitio_vivo(text, text, text), public.sitio_publicacion() y sus
--     nueve ayudantes canopy._sitio_menu(boolean), canopy._sitio_carta(text), canopy._sitio_agotados(),
--     canopy._sitio_tablero(), canopy._sitio_sello(text), canopy._sitio_pantallas(),
--     canopy._sitio_resumen(text, text, jsonb, jsonb), canopy._sitio_compacto(jsonb) y canopy._sitio_respuesta(text, text).
--   * Quita la 0047 del registro de migraciones (la base vuelve a la versión anterior).
-- Qué NO hace: no toca ninguna tabla, regla ni registro. El publicador (ops/publicador), si está en marcha, falla cerrado
--   desde la siguiente vuelta: no publica nada y deja la última copia buena; desactívelo (docs/ACTIVACION-SITIO-PUBLICO.md).
-- Se niega si la 0047 no está aplicada o si hay una migración posterior aplicada (revierta esa primero; por ejemplo el
-- contrato de la versión 7, supabase/tools/reversion-0048.sql, con el número que tenga cuando se aplicó).
-- Después: release-check.sql dice migrations_missing = [47].
-- =====================================================================================================
do $$
begin
  if not exists (select 1 from canopy.migrations where version = 47) then
    raise exception 'La migración 0047 no está aplicada: no hay nada que revertir. No se cambió nada.';
  end if;
  if exists (select 1 from canopy.migrations where version > 47) then
    raise exception 'Hay una migración posterior a la 0047 aplicada (%): revierta esa primero. No se cambió nada.',
      (select string_agg(version::text, ', ' order by version) from canopy.migrations where version > 47);
  end if;
end $$;
set local lock_timeout = '8s';

drop function if exists public.sitio_publicacion();
drop function if exists public.sitio_vivo(text, text, text);
drop function if exists public.sitio_menu_habitacion(text, text, text);
drop function if exists public.sitio_pantalla(text);
drop function if exists public.sitio_tablero();
drop function if exists public.sitio_menu(text, text);
drop function if exists canopy._sitio_respuesta(text, text);
drop function if exists canopy._sitio_compacto(jsonb);
drop function if exists canopy._sitio_resumen(text, text, jsonb, jsonb);
drop function if exists canopy._sitio_pantallas();
drop function if exists canopy._sitio_tablero();
drop function if exists canopy._sitio_agotados();
drop function if exists canopy._sitio_carta(text);
drop function if exists canopy._sitio_menu(boolean);
drop function if exists canopy._sitio_sello(text);
delete from canopy.migrations where version = 47;
notify pgrst, 'reload schema';

select 'listo: la 0047 se quitó; ninguna tabla ni registro cambió' as resultado;
