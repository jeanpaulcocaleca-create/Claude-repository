-- =====================================================================================================
-- Canopy OS · migración 0047 · Sitio público separado, parte 1 (expansión): lecturas públicas de forma fija
-- Pegar TODO en Supabase → SQL Editor → New query → Run. Requiere: 0046. Una sola transacción.
--
-- Qué hace (versión 7 del plan del corte de noviembre; guía: docs/ACTIVACION-SITIO-PUBLICO.md)
--   Seis funciones de lectura, con la llave pública, que devuelven EXACTAMENTE lo que muestran las páginas públicas y
--   las TV (la portada, el menú QR, la página de la habitación, el tablero viejo y las pantallas A y B), con una forma
--   fija: ninguna tabla queda expuesta por ellas y ninguna columna interna sale (ni impuestos, ni CABYS, ni colores de
--   la caja, ni cocina, ni costos, ni quién cambió algo). Cada respuesta sale en JSON compacto (sin los espacios que
--   jsonb pone tras «,» y «:»; el contenido es el mismo): pesa MENOS que la lectura de tablas que reemplaza (segunda
--   revisión, 2026-12-10: con espacios pesaba unos 90 a 100 bytes más).
--     * public.sitio_menu(forma, tengo)     el menú con su sello. «forma» da a cada página SOLO las columnas que lee hoy
--                                           (portada, habitacion, qr, pantalla, tablero; sin forma: todas; otra forma:
--                                           {ok: false, error: unknown_form}), así que su respuesta pesa menos que su
--                                           lectura de tablas de hoy (portada 6 704 bytes frente a 7 215; QR 11 212
--                                           frente a 12 091; habitación 8 738 frente a 9 331, en la base de pruebas).
--                                           «tengo»: el sello de la copia publicada que la página ya tiene a mano y
--                                           comprobó; si es el de ahora, la respuesta es diminuta (el sello y los
--                                           productos agotados) y la página usa la copia; si no, trae el menú. Una sola
--                                           pregunta a la base por visita, siempre: la página pregunta con «tengo» solo
--                                           cuando ya bajó y comprobó la copia.
--     * public.sitio_tablero()              los ajustes del tablero viejo (tv.html) y sus diapositivas combinadas activas.
--     * public.sitio_pantalla(tv)           lo mismo que pantalla_datos(tv) (versión 4) y, además, el sello de eso mismo.
--     * public.sitio_menu_habitacion(code, forma, tengo)  lo mismo que sitio_menu, solo con un código de habitación
--                                           válido (room_lookup y sus reglas no cambian).
--     * public.sitio_vivo(pagina, tv, h)    la lectura VIVA de las TV: la hora del servidor, los sellos de lo que lee esa
--                                           página, la lista de productos agotados y «h», el sello de todo eso. La TV
--                                           devuelve su «h» en la pregunta siguiente: si nada cambió, la respuesta es solo
--                                           {v, now, igual: true} (unos 60 bytes, menos que pantalla_sello de la
--                                           versión 4). Con página «publicador», «h» es el sello de toda la publicación:
--                                           el publicador pregunta eso antes de leer todo.
--     * public.sitio_publicacion()          una sola foto coherente de todo lo anterior y de pantalla_datos de cada TV
--                                           activa, con sus sellos, sus conteos y el sello de todo («sello»): lo que lee
--                                           el publicador (ops/publicador) cada 10 minutos, solo cuando la lectura viva
--                                           dice que algo cambió, también con la llave pública.
--   Los sellos son del CONTENIDO: SHA-256 del texto exacto de cada parte, calculado por el mismo ayudante en las seis
--   funciones. El publicador guarda ese mismo texto, y la página calcula el SHA-256 de lo que bajó del lugar publicado
--   antes de usarlo: el sello vivo es igual si y solo si lo publicado es lo de ahora, y nadie que controle el lugar
--   publicado puede hacer pasar otro contenido por el de la base. El del menú no cuenta la disponibilidad (va aparte, en
--   «agotados»). Lo que una página baja de una función trae su propio sello, de la misma lectura: una TV solo da por
--   confirmado lo que bajó cuando ese sello es el de la lectura viva (versión 4: un cambio que vuelve atrás mientras
--   bajaba nunca queda como «al día»). Un producto sin categoría no sale en ninguna página pública: tampoco cuenta en
--   «agotados» ni en los conteos (las mismas filas que el menú).
-- Qué cambia para el personal: nada. Las cajas, la cocina, el reloj y el Gestor del menú no la usan.
-- Qué cambia en la base: quince funciones nuevas (las seis de arriba y nueve ayudantes internos en canopy). Ninguna tabla,
--   regla, permiso ni función existente cambia; ningún registro se toca. Las páginas de hoy siguen leyendo como antes.
-- Antes de aplicarla: «Respaldo inmediato» en verde. No hace falta publicar antes: las páginas de hoy no la usan, y las
--   nuevas funcionan también sin ella (leen como hoy mientras la dirección del sitio publicado esté vacía).
-- Reversión: supabase/tools/reversion-0047.sql (quita las quince funciones; nada más).
-- =====================================================================================================
select canopy.migration_begin(47, 'sitio_publico');
set local lock_timeout = '8s';

-- 1) the menu as the public pages read it: every category, every product of a category (available or not), only the
--    columns a public page reads today. p_disponible = false leaves «available» out: the menu's stamp (availability goes
--    apart). name_es, description_es and featured through to_jsonb: null where an older project lacks the column.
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
-- 1b) the same menu (with «available») in the shape ONE page reads today, its own columns and no more, so that its answer
--     weighs what its table read weighs today: 'portada' (the home page), 'habitacion' (the room page), 'qr' (the QR
--     menu), 'pantalla' (Screen A), 'tablero' (tv.html); anything else: every column (as published)
create or replace function canopy._sitio_carta(p_forma text)
returns jsonb language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select coalesce(jsonb_agg((case when f.ci then c else c - 'id' end) - 'menu_items'
                            || jsonb_build_object('menu_items', (select coalesce(jsonb_agg(i - f.fuera order by n), '[]'::jsonb)
                                                                   from jsonb_array_elements(c -> 'menu_items') with ordinality x(i, n)))
                            order by k), '[]'::jsonb)
    from jsonb_array_elements(canopy._sitio_menu(true)) with ordinality y(c, k),
         (select coalesce(p_forma, '') not in ('portada', 'habitacion', 'qr', 'tablero') as ci,
                 case p_forma when 'portada' then array['id', 'name_es', 'description_es', 'featured']
                              when 'habitacion' then array['name_es', 'description_es', 'featured']
                              when 'pantalla' then array['description', 'description_es', 'photo_url', 'featured']
                              when 'tablero' then array['name_es', 'description_es']
                              else array[]::text[] end as fuera) f
$$;
-- 1c) the ids of the products sold out: only products of a category, the very rows the menu shows (a product without a
--     category is on no public page; listed here, a TV would never find it in the menu it downloaded)
create or replace function canopy._sitio_agotados()
returns jsonb language sql stable set search_path = pg_catalog, public, pg_temp as $$
  select coalesce(jsonb_agg(i.id order by i.id), '[]'::jsonb)
    from public.menu_items i join public.menu_categories c on c.id = i.category_id
   where i.available is not true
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
-- 2b') an answer as compact JSON (second review, 2026-12-10): jsonb's text puts a space after every «,» and «:», which
--     made each public answer some 90 to 100 bytes heavier than the table read it replaces. The same content (it reads
--     back as the very same jsonb), without the spaces between its tokens: a string is matched whole (its escapes
--     included), so nothing inside a name or a description changes, and only the «, » and «: » between tokens lose
--     their space (jsonb writes no other space outside strings)
create or replace function canopy._sitio_compacto(p jsonb)
returns json language sql immutable strict set search_path = pg_catalog, pg_temp as $$
  select regexp_replace(p::text, '("(?:[^"\\]|\\.)*")|([,:]) ', '\1\2', 'g')::json
$$;
-- 2c) every active TV's data as the TVs read it, without its clock: {tv: {sello, texto}}
create or replace function canopy._sitio_pantallas()
returns jsonb language plpgsql stable set search_path = pg_catalog, public, pg_temp as $$
declare pt jsonb := '{}'::jsonb; d text; t record;
begin
  for t in select s.id from public.screens s where s.active order by s.id loop
    d := (public.pantalla_datos(t.id) - 'now')::text;
    pt := pt || jsonb_build_object(t.id, jsonb_build_object('sello', canopy._sitio_sello(d), 'texto', d));
  end loop;
  return pt;
end $$;
-- 2d) the stamp of a whole publication (the menu, the board, what is sold out, every active TV): it changes exactly when
--     something the publisher writes changes
create or replace function canopy._sitio_resumen(p_menu text, p_tablero text, p_agotados jsonb, p_pantallas jsonb)
returns text language sql immutable set search_path = pg_catalog, pg_temp as $$
  select canopy._sitio_sello(jsonb_build_object('menu', canopy._sitio_sello(p_menu), 'tablero', canopy._sitio_sello(p_tablero),
           'agotados', p_agotados,
           'pantallas', (select coalesce(jsonb_object_agg(e.key, e.value -> 'sello'), '{}'::jsonb) from jsonb_each(p_pantallas) e))::text)
$$;
revoke all on function canopy._sitio_menu(boolean) from public;
revoke all on function canopy._sitio_carta(text) from public;
revoke all on function canopy._sitio_agotados() from public;
revoke all on function canopy._sitio_tablero() from public;
revoke all on function canopy._sitio_sello(text) from public;
revoke all on function canopy._sitio_pantallas() from public;
revoke all on function canopy._sitio_resumen(text, text, jsonb, jsonb) from public;
revoke all on function canopy._sitio_compacto(jsonb) from public;

-- 3) the menu, as a page reads it. p_forma: that page's columns (1b); null: every column; any other: {v, ok: false,
--    error: unknown_form} (second review: an unknown shape returned the whole menu). p_tengo: the stamp of the published
--    copy the page has at hand (64 lowercase hex, else taken as none); when it is the stamp of now, only
--    {v, now, sello, agotados} (the page uses its copy, checked by its SHA-256, with this list of what is sold out);
--    otherwise {v, now, menu} and, for a TV's shape or the whole menu, «sello»: the stamp of exactly the menu returned
--    (the same read), which a TV holds. The answer itself goes out compact (2b'), from sitio_menu and
--    sitio_menu_habitacion alike
create or replace function canopy._sitio_respuesta(p_forma text, p_tengo text)
returns jsonb language plpgsql stable set search_path = pg_catalog, public, pg_temp as $$
declare s text;
begin
  if p_forma is not null and p_forma not in ('portada', 'habitacion', 'qr', 'pantalla', 'tablero') then
    return jsonb_build_object('v', 1, 'ok', false, 'error', 'unknown_form');
  end if;
  s := canopy._sitio_sello(canopy._sitio_menu(false)::text);
  if p_tengo is not null and octet_length(p_tengo) = 64 and p_tengo ~ '^[0-9a-f]{64}$' and p_tengo = s then
    return jsonb_build_object('v', 1, 'now', now(), 'sello', s, 'agotados', canopy._sitio_agotados());
  end if;
  return jsonb_build_object('v', 1, 'now', now(), 'menu', canopy._sitio_carta(p_forma))
         || case when p_forma in ('portada', 'habitacion', 'qr') then '{}'::jsonb else jsonb_build_object('sello', s) end;
end $$;
revoke all on function canopy._sitio_respuesta(text, text) from public;
create or replace function public.sitio_menu(p_forma text default null, p_tengo text default null)
returns json language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select canopy._sitio_compacto(canopy._sitio_respuesta(p_forma, p_tengo))
$$;

-- 4) the old board's settings and combined slides, with their stamp (tv.html reads the menu with sitio_menu)
create or replace function public.sitio_tablero()
returns json language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
  select canopy._sitio_compacto(jsonb_build_object('v', 1, 'now', now(), 'sello', canopy._sitio_sello(t::text), 'ajustes', t -> 'ajustes', 'grupos', t -> 'grupos'))
    from (select canopy._sitio_tablero() as t) q
$$;

-- 5) the room page's menu: only with a valid room code (room_lookup decides, with its own rules); otherwise its error
create or replace function public.sitio_menu_habitacion(p_code text, p_forma text default null, p_tengo text default null)
returns json language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare r jsonb;
begin
  if p_code is null or length(p_code) > 64 then return canopy._sitio_compacto(jsonb_build_object('v', 1, 'ok', false, 'error', 'unknown_room')); end if;
  r := public.room_lookup(p_code);
  if r is null or coalesce(r ->> 'ok', '') <> 'true' then
    return canopy._sitio_compacto(jsonb_build_object('v', 1, 'ok', false, 'error', coalesce(r ->> 'error', 'unknown_room')));
  end if;
  r := canopy._sitio_respuesta(p_forma, p_tengo);
  return canopy._sitio_compacto(case when r ? 'error' then r else r || jsonb_build_object('ok', true) end);
end $$;

-- 5b) a TV's data as the TVs read it with the place set: exactly pantalla_datos(tv) (version 4, unchanged) plus «sello»,
--     the stamp of that same answer without its clock, computed from the very value returned (so the TV can tell whether
--     what it downloaded is what the live read describes)
create or replace function public.sitio_pantalla(p_tv text)
returns json language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare d jsonb;
begin
  d := public.pantalla_datos(case when length(p_tv) <= 64 then p_tv end);
  return canopy._sitio_compacto(d || jsonb_build_object('sello', canopy._sitio_sello((d - 'now')::text)));
end $$;

-- 6) the TVs' live read. p_pagina: 'menu' (Screen A, with its TV), 'promos' (Screen B, with its TV), 'tablero' (tv.html),
--    'sitio' (the menu alone), 'publicador' (the publisher: «h» is the stamp of the whole publication, 2d). The answer:
--      {v, now, igual: false, h, menu, datos, agotados}   menu: the menu's stamp (sitio, menu, tablero); agotados: the ids
--                                                         of the products sold out (same pages); datos: the stamp of
--                                                         pantalla_datos(tv) without its clock (menu, promos) or of the
--                                                         old board (tablero); null where the page does not read it;
--                                                         h: the stamp of those three (or of the publication)
--      {v, now, igual: true}                              when p_h is the «h» of now: nothing changed since the answer
--                                                         that gave it (the TV keeps that answer; about 60 bytes)
--    p_h other than 64 lowercase hex is taken as none. Compact (2b')
create or replace function public.sitio_vivo(p_pagina text default 'sitio', p_tv text default null, p_h text default null)
returns json language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare pg text := coalesce(p_pagina, ''); m text; d text; ag jsonb; h text;
begin
  if pg = 'publicador' then
    h := canopy._sitio_resumen(canopy._sitio_menu(false)::text, canopy._sitio_tablero()::text, canopy._sitio_agotados(), canopy._sitio_pantallas());
  else
    if pg in ('sitio', 'menu', 'tablero') then
      m := canopy._sitio_sello(canopy._sitio_menu(false)::text);
      ag := canopy._sitio_agotados();
    end if;
    if pg = 'tablero' then
      d := canopy._sitio_sello(canopy._sitio_tablero()::text);
    elsif pg in ('menu', 'promos') and coalesce(p_tv, '') <> '' and length(p_tv) <= 64 then
      d := canopy._sitio_sello((public.pantalla_datos(p_tv) - 'now')::text);
    end if;
    h := canopy._sitio_sello(jsonb_build_object('menu', m, 'datos', d, 'agotados', ag)::text);
  end if;
  if p_h is not null and octet_length(p_h) = 64 and p_h ~ '^[0-9a-f]{64}$' and p_h = h then
    return canopy._sitio_compacto(jsonb_build_object('v', 1, 'now', now(), 'igual', true));
  end if;
  return canopy._sitio_compacto(jsonb_build_object('v', 1, 'now', now(), 'igual', false, 'h', h, 'menu', m, 'datos', d, 'agotados', ag));
end $$;

-- 7) what the publisher reads: ONE consistent snapshot (a stable function: one snapshot for all of it) of everything
--    above: each part as the exact TEXT its stamp is computed from (the publisher stores that text unchanged, and the
--    pages hash it before using it), the menu's products sold out when it was read (for a page that cannot reach the
--    database: never shown as confirmed), every active TV's pantalla_datos without its clock, the counts the publisher
--    checks against the copies it published before (over the products of a category: the rows the menu has), and
--    «sello», the stamp of the whole (the «h» sitio_vivo('publicador') gives while nothing changes). Compact (2b'): the
--    texts inside are strings, unchanged to the byte
create or replace function public.sitio_publicacion()
returns json language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare mn jsonb := canopy._sitio_menu(false); mt text := mn::text; tt text := canopy._sitio_tablero()::text;
        pt jsonb := canopy._sitio_pantallas(); ag jsonb := canopy._sitio_agotados(); np int; nf int;
begin
  select count(*)::int, (count(*) filter (where coalesce(i.photo_url, '') <> ''))::int into np, nf
    from public.menu_items i join public.menu_categories c on c.id = i.category_id;
  return canopy._sitio_compacto(jsonb_build_object('v', 1, 'now', now(), 'sello', canopy._sitio_resumen(mt, tt, ag, pt),
    'menu', jsonb_build_object('sello', canopy._sitio_sello(mt), 'texto', mt, 'agotados', ag),
    'tablero', jsonb_build_object('sello', canopy._sitio_sello(tt), 'texto', tt),
    'pantallas', pt,
    'cuentas', jsonb_build_object(
      'categorias', jsonb_array_length(mn),
      'productos', np,
      'disponibles', np - jsonb_array_length(ag),
      'con_foto', nf,
      'grupos', jsonb_array_length(tt::jsonb -> 'grupos'),
      'pantallas', (select count(*) from jsonb_object_keys(pt)))));
end $$;

revoke all on function public.sitio_menu(text, text) from public;
revoke all on function public.sitio_tablero() from public;
revoke all on function public.sitio_menu_habitacion(text, text, text) from public;
revoke all on function public.sitio_pantalla(text) from public;
revoke all on function public.sitio_vivo(text, text, text) from public;
revoke all on function public.sitio_publicacion() from public;
grant execute on function public.sitio_menu(text, text) to anon, authenticated;
grant execute on function public.sitio_tablero() to anon, authenticated;
grant execute on function public.sitio_menu_habitacion(text, text, text) to anon, authenticated;
grant execute on function public.sitio_pantalla(text) to anon, authenticated;
grant execute on function public.sitio_vivo(text, text, text) to anon, authenticated;
grant execute on function public.sitio_publicacion() to anon, authenticated;

select canopy.migration_end(47, 'sitio_publico');
notify pgrst, 'reload schema';
