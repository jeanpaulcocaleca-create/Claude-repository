-- =====================================================================================================
-- Canopy OS · migración 0047 · Sitio público separado, parte 1 (expansión): lecturas públicas de forma fija
-- Pegar TODO en Supabase → SQL Editor → New query → Run. Requiere: 0046. Una sola transacción.
-- ¡NO LA PEGUE ANTES DE LA 0045 Y LA 0046! En esta rama de trabajo su guardia acepta también una base en la 0044 o la 0045
-- (solo para las pruebas, ver «Para quien integra»): aplicada antes de tiempo, la 0045 y la 0046 ya no se podrían aplicar
-- hasta revertirla. Pegue solo la versión integrada, que empieza con «select canopy.migration_begin(47, …)».
--
-- Qué hace (versión 7 del plan del corte de noviembre; guía: docs/ACTIVACION-SITIO-PUBLICO.md)
--   Seis funciones de lectura, con la llave pública, que devuelven EXACTAMENTE lo que muestran las páginas públicas y
--   las TV (la portada, el menú QR, la página de la habitación, el tablero viejo y las pantallas A y B), con una forma
--   fija: ninguna tabla queda expuesta por ellas y ninguna columna interna sale (ni impuestos, ni CABYS, ni colores de
--   la caja, ni cocina, ni costos, ni quién cambió algo).
--     * public.sitio_menu()                 el menú como lo leen las páginas hoy (todas las categorías y productos,
--                                           disponibles o no) y su sello.
--     * public.sitio_tablero()              los ajustes del tablero viejo (tv.html) y sus diapositivas combinadas activas.
--     * public.sitio_pantalla(tv)           lo mismo que pantalla_datos(tv) (versión 4) y, además, el sello de eso mismo.
--     * public.sitio_menu_habitacion(code)  el mismo menú, solo con un código de habitación válido (room_lookup y sus
--                                           reglas no cambian).
--     * public.sitio_vivo(pagina, tv)       la lectura VIVA y diminuta: la hora del servidor, los sellos de lo que lee
--                                           esa página y la lista de productos agotados (de 150 a 600 bytes). Con ella
--                                           una página confirma la copia publicada (el mismo sello = el mismo contenido).
--     * public.sitio_publicacion()          una sola foto coherente de todo lo anterior y de pantalla_datos de cada TV
--                                           activa, con sus sellos y sus conteos: lo que lee el publicador
--                                           (ops/publicador) cada 5 a 10 minutos, también con la llave pública.
--   Los sellos son del CONTENIDO: SHA-256 del texto exacto de cada parte, calculado por el mismo ayudante en las seis
--   funciones. El publicador guarda ese mismo texto, y la página calcula el SHA-256 de lo que bajó del lugar publicado
--   antes de usarlo: el sello vivo es igual si y solo si lo publicado es lo de ahora, y nadie que controle el lugar
--   publicado puede hacer pasar otro contenido por el de la base. El del menú no cuenta la disponibilidad (va aparte, en
--   «agotados», en cada lectura viva). Lo que una página baja de una función trae su propio sello, de la misma lectura:
--   una TV solo da por confirmado lo que bajó cuando ese sello es el de la lectura viva (versión 4: un cambio que
--   vuelve atrás mientras bajaba nunca queda como «al día»).
-- Qué cambia para el personal: nada. Las cajas, la cocina, el reloj y el Gestor del menú no la usan.
-- Qué cambia en la base: nueve funciones nuevas (las seis de arriba y tres ayudantes internos en canopy). Ninguna tabla,
--   regla, permiso ni función existente cambia; ningún registro se toca. Las páginas de hoy siguen leyendo como antes.
-- Antes de aplicarla: «Respaldo inmediato» en verde. No hace falta publicar antes: las páginas de hoy no la usan, y las
--   nuevas funcionan también sin ella (leen como hoy mientras la dirección del sitio publicado esté vacía).
-- Reversión: supabase/tools/reversion-0047.sql (quita las nueve funciones; nada más).
-- =====================================================================================================
-- Para quien integra: esta versión se construyó sobre la 0044 mientras la 0045 (versión 5) y la 0046 (versión 6) se
-- construían aparte; no usa nada de ellas. Con las tres juntas, cambie el bloque «do $inicio$ … $inicio$;» de abajo por
-- la línea de siempre, que exige la 0046:
--   select canopy.migration_begin(47, 'sitio_publico');
-- quite la excepción {45, 46} de supabase/tools/release-check.sql, y el aviso «¡NO LA PEGUE…» de arriba.
do $inicio$
declare last int;
begin
  perform pg_advisory_xact_lock(hashtext('canopy.migrations'));
  perform set_config('lock_timeout', '8s', true);
  perform set_config('statement_timeout', '300s', true);
  if exists (select 1 from canopy.migrations where version = 47) then
    raise exception 'La migración 47 (sitio_publico) ya estaba aplicada: no se cambió nada.';
  end if;
  select max(version) into last from canopy.migrations;
  if coalesce(last, -1) not in (44, 45, 46) then
    raise exception 'Falta aplicar antes la migración 46 (o al menos la 44). Esta es la 47; la última aplicada es %. No se cambió nada.',
      coalesce(last::text, 'ninguna');
  end if;
end $inicio$;
set local lock_timeout = '8s';

-- 1) the menu as the public pages read it: every category, every product (available or not), only the columns a public
--    page reads today. p_disponible = false leaves «available» out: the menu's stamp (availability goes apart, live).
--    name_es, description_es and featured through to_jsonb: null where an older project lacks the column.
create or replace function canopy._sitio_menu(p_disponible boolean)
returns jsonb language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'sort', c.sort, 'menu_items', (
           select coalesce(jsonb_agg(case when p_disponible then x.o else x.o - 'available' end order by x.s, x.i), '[]'::jsonb)
             from (select i.sort as s, i.id as i,
                          jsonb_build_object('id', i.id, 'name', i.name, 'name_es', to_jsonb(i) -> 'name_es',
                                             'description', i.description, 'description_es', to_jsonb(i) -> 'description_es',
                                             'price_crc', i.price_crc, 'photo_url', i.photo_url, 'available', i.available,
                                             'featured', to_jsonb(i) -> 'featured', 'sort', i.sort) as o
                     from public.menu_items i where i.category_id = c.id) x))
         order by c.sort, c.id), '[]'::jsonb)
    from public.menu_categories c
$$;

-- 2) the old board (tv.html): its settings (null without the row) and its active combined slides, the columns it reads
create or replace function canopy._sitio_tablero()
returns jsonb language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select jsonb_build_object(
    'ajustes', (select jsonb_build_object('mode', s.mode, 'rotation', s.rotation, 'menu_seconds', s.menu_seconds,
                                          'slide_seconds', s.slide_seconds, 'tagline', s.tagline, 'theme', to_jsonb(s) -> 'theme')
                  from public.board_settings s where s.id = 1),
    'grupos', (select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'kicker', g.kicker, 'title', g.title,
                                                            'item_ids', to_jsonb(g.item_ids), 'sort', g.sort) order by g.sort, g.id), '[]'::jsonb)
                 from public.board_group_slides g where g.active))
$$;
-- 2b) the stamp: SHA-256 of exactly this text (as UTF-8), in hexadecimal. The publisher stores the same text in the
--     published file and the page hashes it before using it (crypto.subtle.digest('SHA-256')), so the content of the
--     separate place is checked, not trusted
create or replace function canopy._sitio_sello(p_texto text)
returns text language sql immutable strict set search_path = pg_catalog, pg_temp as $$
  select encode(sha256(convert_to(p_texto, 'UTF8')), 'hex')
$$;
revoke all on function canopy._sitio_menu(boolean) from public;
revoke all on function canopy._sitio_tablero() from public;
revoke all on function canopy._sitio_sello(text) from public;

-- 3) the menu, as a page reads it, with its stamp
create or replace function public.sitio_menu()
returns jsonb language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select jsonb_build_object('v', 1, 'now', now(), 'sello', canopy._sitio_sello(canopy._sitio_menu(false)::text), 'menu', canopy._sitio_menu(true))
$$;

-- 4) the old board's settings and combined slides, with their stamp (tv.html reads the menu with sitio_menu)
create or replace function public.sitio_tablero()
returns jsonb language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select jsonb_build_object('v', 1, 'now', now(), 'sello', canopy._sitio_sello(t::text), 'ajustes', t -> 'ajustes', 'grupos', t -> 'grupos')
    from (select canopy._sitio_tablero() as t) q
$$;

-- 5) the room page's menu: only with a valid room code (room_lookup decides, with its own rules); otherwise its error
create or replace function public.sitio_menu_habitacion(p_code text)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare r jsonb;
begin
  if p_code is null or length(p_code) > 64 then return jsonb_build_object('v', 1, 'ok', false, 'error', 'unknown_room'); end if;
  r := public.room_lookup(p_code);
  if r is null or coalesce(r ->> 'ok', '') <> 'true' then
    return jsonb_build_object('v', 1, 'ok', false, 'error', coalesce(r ->> 'error', 'unknown_room'));
  end if;
  return public.sitio_menu() || jsonb_build_object('ok', true);
end $$;

-- 5b) a TV's data as the TVs read it with the place set: exactly pantalla_datos(tv) (version 4, unchanged) plus «sello»,
--     the stamp of that same answer without its clock, computed from the very value returned (so the TV can tell whether
--     what it downloaded is what the live read describes)
create or replace function public.sitio_pantalla(p_tv text)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare d jsonb;
begin
  d := public.pantalla_datos(case when length(p_tv) <= 64 then p_tv end);
  return d || jsonb_build_object('sello', canopy._sitio_sello((d - 'now')::text));
end $$;

-- 6) the tiny live read. p_pagina: 'sitio' (the home page, the QR menu, the room page), 'menu' (Screen A, with its TV),
--    'promos' (Screen B, with its TV), 'tablero' (tv.html). Always the same keys; null where the page does not read it:
--      menu      the menu's stamp (sitio, menu, tablero)       agotados  ids of the products not available (same pages)
--      datos     the stamp of pantalla_datos(tv) without its clock (menu, promos) or of the old board (tablero)
create or replace function public.sitio_vivo(p_pagina text default 'sitio', p_tv text default null)
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare pg text := coalesce(p_pagina, ''); m text; d text; ag jsonb;
begin
  if pg in ('sitio', 'menu', 'tablero') then
    m := canopy._sitio_sello(canopy._sitio_menu(false)::text);
    select coalesce(jsonb_agg(i.id order by i.id), '[]'::jsonb) into ag from public.menu_items i where i.available is not true;
  end if;
  if pg = 'tablero' then
    d := canopy._sitio_sello(canopy._sitio_tablero()::text);
  elsif pg in ('menu', 'promos') and coalesce(p_tv, '') <> '' and length(p_tv) <= 64 then
    d := canopy._sitio_sello((public.pantalla_datos(p_tv) - 'now')::text);
  end if;
  return jsonb_build_object('v', 1, 'now', now(), 'menu', m, 'datos', d, 'agotados', ag);
end $$;

-- 7) what the publisher reads: ONE consistent snapshot (a stable function: one snapshot for all of it) of everything
--    above: each part as the exact TEXT its stamp is computed from (the publisher stores that text unchanged, and the
--    pages hash it before using it), the menu's products sold out when it was read (for a page that cannot reach the
--    database: never shown as confirmed), every active TV's pantalla_datos without its clock, and the counts the
--    publisher checks against the copies it published before
create or replace function public.sitio_publicacion()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare mn jsonb := canopy._sitio_menu(false); mt text := mn::text; tt text := canopy._sitio_tablero()::text;
        pt jsonb := '{}'::jsonb; d text; t record; ag jsonb;
begin
  for t in select s.id from public.screens s where s.active order by s.id loop
    d := (public.pantalla_datos(t.id) - 'now')::text;
    pt := pt || jsonb_build_object(t.id, jsonb_build_object('sello', canopy._sitio_sello(d), 'texto', d));
  end loop;
  select coalesce(jsonb_agg(i.id order by i.id), '[]'::jsonb) into ag from public.menu_items i where i.available is not true;
  return jsonb_build_object('v', 1, 'now', now(),
    'menu', jsonb_build_object('sello', canopy._sitio_sello(mt), 'texto', mt, 'agotados', ag),
    'tablero', jsonb_build_object('sello', canopy._sitio_sello(tt), 'texto', tt),
    'pantallas', pt,
    'cuentas', jsonb_build_object(
      'categorias', jsonb_array_length(mn),
      'productos', (select count(*) from public.menu_items),
      'disponibles', (select count(*) from public.menu_items where available),
      'con_foto', (select count(*) from public.menu_items where coalesce(photo_url, '') <> ''),
      'grupos', jsonb_array_length(tt::jsonb -> 'grupos'),
      'pantallas', (select count(*) from jsonb_object_keys(pt))));
end $$;

revoke all on function public.sitio_menu() from public;
revoke all on function public.sitio_tablero() from public;
revoke all on function public.sitio_menu_habitacion(text) from public;
revoke all on function public.sitio_pantalla(text) from public;
revoke all on function public.sitio_vivo(text, text) from public;
revoke all on function public.sitio_publicacion() from public;
grant execute on function public.sitio_menu() to anon, authenticated;
grant execute on function public.sitio_tablero() to anon, authenticated;
grant execute on function public.sitio_menu_habitacion(text) to anon, authenticated;
grant execute on function public.sitio_pantalla(text) to anon, authenticated;
grant execute on function public.sitio_vivo(text, text) to anon, authenticated;
grant execute on function public.sitio_publicacion() to anon, authenticated;

select canopy.migration_end(47, 'sitio_publico');
notify pgrst, 'reload schema';
