-- Migration 0047 (version 7, the separate public site, part 1): the fixed-shape public reads. Each returns exactly what the
-- public pages and the TVs read today and nothing else (no tax code, CABYS, till colours, kitchen flag, cost, staff name or
-- who changed what); the live read is tiny and cheap; the stamps are of the content, the same in the live read and in the
-- publisher's snapshot, so «same stamp» means «the published copy is what the database has now»; availability goes apart
-- (agotados); the room page's menu needs a valid room code (room_lookup's own rules); the public key runs the five reads and
-- never the helpers; nothing is written. The stamps are SHA-256 of the exact text the publisher stores (a page hashes what it
-- downloaded before using it), and what a TV downloads from a function carries its own stamp from the same read (sitio_menu,
-- sitio_tablero, sitio_pantalla): a change undone during a download (A→B→A) never confirms B. After the integration review
-- (2026-12-10): each page's answer carries only the columns it reads today (sitio_menu's «forma»), a page that already has
-- the published copy gets a tiny answer («tengo»), a TV whose live read did not change gets {v, now, igual} («h»), the
-- publisher asks the stamp of the whole publication before reading it, and a product without a category (on no public
-- page) is neither in «agotados» nor in the counts.
begin;
create function test.claves(j jsonb) returns text language sql immutable as $$
  select coalesce(string_agg(k, ' ' order by k collate "C"), '') from jsonb_object_keys(j) k $$;
create function test.buffers(q text) returns int language plpgsql as $$
declare p jsonb;
begin
  execute 'explain (analyze, buffers, format json) ' || q into p;
  return coalesce((p -> 0 -> 'Plan' ->> 'Shared Hit Blocks')::int, 0) + coalesce((p -> 0 -> 'Plan' ->> 'Shared Read Blocks')::int, 0);
end $$;

-- 0) the fixture: a room, a photo, a combined slide, a product sold out ------------------------------------------------------------------
insert into public.rooms (number, code, active) values (901, 'hab-prueba-620', true), (902, 'hab-inactiva-620', false);
update public.menu_items set photo_url = 'https://example.test/storage/v1/object/public/menu-photos/flat-white-1-800x600.g.jpg'
 where name = (select min(name) from public.menu_items);
insert into public.board_group_slides (title, kicker, item_ids, sort, active)
  values ('Combo de prueba', 'Combos', (select array_agg(id order by name) from (select id, name from public.menu_items order by name limit 2) x), 1, true),
         ('Apagada', 'No', '{}', 2, false);
update public.menu_items set available = false where name = (select max(name) from public.menu_items);
select test.eq(public.canopy_schema_version(), 47, '0 applied: version 47');

-- 1) the shapes: exactly these keys, at every level ---------------------------------------------------------------------------------
select test.eq(test.claves(public.sitio_menu()::jsonb), 'menu now sello v', '1 sitio_menu: v, now, sello, menu');
select test.eq((select string_agg(distinct test.claves(c) collate "C", '|' order by test.claves(c) collate "C") from jsonb_array_elements(public.sitio_menu()::jsonb -> 'menu') c), 'id menu_items name sort',
               '1 a category: id, name, sort, menu_items (no kitchen flag, no colour)');
select test.eq((select string_agg(distinct test.claves(i) collate "C", '|' order by test.claves(i) collate "C") from jsonb_array_elements(public.sitio_menu()::jsonb -> 'menu') c, jsonb_array_elements(c -> 'menu_items') i),
               'available description description_es featured id name name_es photo_url price_crc sort',
               '1 a product: what the public pages read today (no tax code, CABYS, till colour, quick key, cost, dates)');
select test.eq((select count(*)::int from jsonb_array_elements(public.sitio_menu()::jsonb -> 'menu')), (select count(*)::int from public.menu_categories), '1 every category');
select test.eq((select count(*)::int from jsonb_array_elements(public.sitio_menu()::jsonb -> 'menu') c, jsonb_array_elements(c -> 'menu_items') i),
               (select count(*)::int from public.menu_items), '1 every product, available or not (the live read says which are sold out)');
select test.eq((select i ->> 'price_crc' || ' ' || (i ->> 'available') from jsonb_array_elements(public.sitio_menu()::jsonb -> 'menu') c, jsonb_array_elements(c -> 'menu_items') i
                 where i ->> 'name' = (select max(name) from public.menu_items)),
               (select price_crc || ' false' from public.menu_items where name = (select max(name) from public.menu_items)), '1 a product''s price and availability as in the table');
select test.eq(test.claves(public.sitio_tablero()::jsonb), 'ajustes grupos now sello v', '1 sitio_tablero: v, now, sello, ajustes, grupos');
select test.eq(test.claves(public.sitio_tablero()::jsonb -> 'ajustes'), 'menu_seconds mode rotation slide_seconds tagline theme', '1 the board''s settings: what tv.html reads (no dates)');
select test.eq((select string_agg(test.claves(g), '|') from jsonb_array_elements(public.sitio_tablero()::jsonb -> 'grupos') g), 'id item_ids kicker sort title',
               '1 only the active combined slide, with what tv.html reads');
select test.eq(test.claves(public.sitio_vivo()::jsonb), 'agotados datos h igual menu now v', '1 sitio_vivo: always the same keys (without «h» from the caller)');
select test.eq(test.claves(public.sitio_publicacion()::jsonb), 'cuentas menu now pantallas sello tablero v', '1 sitio_publicacion: v, now, sello, menu, tablero, pantallas, cuentas');
select test.eq(test.claves(public.sitio_publicacion()::jsonb -> 'cuentas'), 'categorias con_foto disponibles grupos pantallas productos', '1 the counts the publisher checks');
select test.eq(test.claves(public.sitio_publicacion()::jsonb -> 'pantallas'), 'menu-1 promos-1', '1 one entry per active TV');
select test.eq((select string_agg(distinct test.claves(v) collate "C", '|' order by test.claves(v) collate "C") from jsonb_each(public.sitio_publicacion()::jsonb -> 'pantallas') e(k, v)), 'sello texto', '1 each TV: its data as text and its stamp');
select test.eq((select count(*)::int from jsonb_each(public.sitio_publicacion()::jsonb -> 'pantallas') e(k, v) where (v ->> 'texto')::jsonb <> public.pantalla_datos(k) - 'now'), 0,
               '1 each TV''s data is exactly what pantalla_datos gives that TV (without its clock), nothing more');
select test.eq(test.claves(public.sitio_publicacion()::jsonb -> 'menu'), 'agotados sello texto', '1 the menu: its text, its stamp, the products sold out when read');
select test.eq(test.claves(public.sitio_publicacion()::jsonb -> 'tablero'), 'sello texto', '1 the board: its text and its stamp');
create function test.sin_disp(m jsonb) returns jsonb language sql immutable as $$
  select coalesce(jsonb_agg(c - 'menu_items' || jsonb_build_object('menu_items', (select coalesce(jsonb_agg(i - 'available' order by n), '[]')
                                                                                    from jsonb_array_elements(c -> 'menu_items') with ordinality x(i, n))) order by k), '[]')
    from jsonb_array_elements(m) with ordinality y(c, k) $$;
select test.eq((select test.sin_disp(public.sitio_menu()::jsonb -> 'menu')),
               (public.sitio_publicacion()::jsonb -> 'menu' ->> 'texto')::jsonb, '1 the publisher''s menu is the pages'' menu (availability apart)');
select test.eq(public.sitio_publicacion()::jsonb -> 'menu' -> 'agotados', (select jsonb_agg(id order by id) from public.menu_items where available is not true),
               '1 … and its products sold out');
select test.eq((public.sitio_publicacion()::jsonb -> 'tablero' ->> 'texto')::jsonb, public.sitio_tablero()::jsonb - 'v' - 'now' - 'sello', '1 the publisher''s board is tv.html''s');
select test.eq(test.claves(public.sitio_pantalla('menu-1')::jsonb), test.claves(public.pantalla_datos('menu-1') || '{"sello": ""}'), '1 sitio_pantalla: pantalla_datos'' answer plus its stamp');
select test.eq(public.sitio_pantalla('menu-1')::jsonb - 'sello' - 'now', public.pantalla_datos('menu-1') - 'now', '1 … exactly pantalla_datos'' answer');
select test.eq(public.sitio_pantalla('no-existe')::jsonb ->> 'error', 'unknown_tv', '1 … an unknown TV: pantalla_datos'' own error');
select test.eq(public.sitio_pantalla(repeat('x', 65))::jsonb ->> 'error', 'unknown_tv', '1 … a TV name over 64 letters is not looked up');
select test.eq((public.sitio_publicacion()::jsonb -> 'cuentas' ->> 'disponibles')::int + 1, (public.sitio_publicacion()::jsonb -> 'cuentas' ->> 'productos')::int, '1 the counts: one product sold out');
select test.eq((public.sitio_publicacion()::jsonb -> 'cuentas' ->> 'con_foto')::int, 1, '1 the counts: one photo');

-- 2) nothing internal: no staff name, no screen's «who changed it», no internal column name, in any answer --------------------------------
create temp table todo620 as
  select public.sitio_menu()::text || public.sitio_tablero()::text || (public.sitio_publicacion()::jsonb - 'pantallas')::text || public.sitio_vivo('menu', 'menu-1')::text
         || (public.sitio_publicacion()::jsonb -> 'menu' ->> 'texto') || (public.sitio_publicacion()::jsonb -> 'tablero' ->> 'texto')
         || public.sitio_vivo('tablero')::text || public.sitio_menu_habitacion('hab-prueba-620')::text as t;
select test.eq((select count(*)::int from public.staff s, todo620 where length(s.name) >= 3 and position(s.name in t) > 0), 0, '2 no staff name anywhere');
select test.eq((select string_agg(k, ' ') from unnest(array['"tax_code"', '"cabys"', '"color"', '"quick"', '"kitchen"', '"updated_by"', '"updated_at"', '"created_at"', '"pin', '"cost', '"category_id"']) k, todo620
                 where position(k in t) > 0), null, '2 no internal column in any answer of 0047 (each TV''s data is pantalla_datos'' own answer, checked in 1)');
select test.eq((select count(*)::int from todo620 where position('hab-prueba-620' in t) > 0 or position('"room"' in t) > 0), 0, '2 the room code and number are not in the menu answer');

-- 3) the live read: tiny, cheap, its stamps equal the publisher's ------------------------------------------------------------------------
select test.ok(length(public.sitio_vivo('sitio')::text) < 400, '3 «sitio» answers in under 400 bytes', length(public.sitio_vivo('sitio')::text)::text);
select test.ok(length(public.sitio_vivo('menu', 'menu-1')::text) < 400, '3 «menu» with its TV in under 400 bytes', length(public.sitio_vivo('menu', 'menu-1')::text)::text);
select test.ok(public.sitio_vivo('menu', 'menu-1')::jsonb ->> 'menu' ~ '^[0-9a-f]{64}$' and public.sitio_vivo('menu', 'menu-1')::jsonb ->> 'datos' ~ '^[0-9a-f]{64}$',
               '3 the stamps are SHA-256 in hexadecimal');
select test.ok(test.buffers('select public.sitio_vivo(''menu'', ''menu-1'')::jsonb') < 200, '3 EXPLAIN: the live read of a TV touches under 200 buffers',
               test.buffers('select public.sitio_vivo(''menu'', ''menu-1'')::jsonb')::text);
select test.ok(test.buffers('select public.sitio_vivo(''sitio'')::jsonb') < 100, '3 EXPLAIN: the live read of a page touches under 100 buffers',
               test.buffers('select public.sitio_vivo(''sitio'')::jsonb')::text);
select test.ok(test.buffers('select public.sitio_publicacion()::jsonb') < 1000, '3 EXPLAIN: the publisher''s snapshot touches under 1000 buffers',
               test.buffers('select public.sitio_publicacion()::jsonb')::text);
select test.eq(public.sitio_vivo('sitio')::jsonb -> 'agotados', (select jsonb_agg(id order by id) from public.menu_items where available is not true), '3 agotados: the products sold out');
select test.eq(public.sitio_vivo('sitio')::jsonb ->> 'menu', public.sitio_publicacion()::jsonb -> 'menu' ->> 'sello', '3 the live menu stamp is the publisher''s');
select test.eq(public.sitio_publicacion()::jsonb -> 'menu' ->> 'sello', encode(sha256(convert_to(public.sitio_publicacion()::jsonb -> 'menu' ->> 'texto', 'UTF8')), 'hex'),
               '3 … and is the SHA-256 of exactly the text the publisher stores (what a page hashes before using it)');
select test.eq((select count(*)::int from jsonb_each(public.sitio_publicacion()::jsonb -> 'pantallas') e(k, v)
                 where v ->> 'sello' <> encode(sha256(convert_to(v ->> 'texto', 'UTF8')), 'hex')), 0, '3 … each TV''s too');
select test.eq(public.sitio_publicacion()::jsonb -> 'tablero' ->> 'sello', encode(sha256(convert_to(public.sitio_publicacion()::jsonb -> 'tablero' ->> 'texto', 'UTF8')), 'hex'),
               '3 … and the board''s');
select test.eq(public.sitio_vivo('sitio')::jsonb ->> 'menu', public.sitio_menu()::jsonb ->> 'sello', '3 … and sitio_menu''s');
select test.eq(public.sitio_vivo('tablero')::jsonb ->> 'datos', public.sitio_publicacion()::jsonb -> 'tablero' ->> 'sello', '3 the live board stamp is the publisher''s');
select test.eq(public.sitio_vivo('tablero')::jsonb ->> 'datos', public.sitio_tablero()::jsonb ->> 'sello', '3 … and sitio_tablero''s');
select test.eq(public.sitio_vivo('menu', 'menu-1')::jsonb ->> 'datos', public.sitio_publicacion()::jsonb -> 'pantallas' -> 'menu-1' ->> 'sello', '3 Screen A''s live data stamp is the publisher''s');
select test.eq(public.sitio_vivo('promos', 'promos-1')::jsonb ->> 'datos', public.sitio_publicacion()::jsonb -> 'pantallas' -> 'promos-1' ->> 'sello', '3 Screen B''s live data stamp is the publisher''s');
select test.eq(public.sitio_vivo('promos', 'promos-1')::jsonb ->> 'datos', public.sitio_pantalla('promos-1')::jsonb ->> 'sello', '3 … and sitio_pantalla''s');
select test.eq(test.claves(jsonb_strip_nulls(public.sitio_vivo('promos', 'promos-1')::jsonb)), 'datos h igual now v', '3 Screen B reads no menu: no menu stamp, no list');
select test.eq(test.claves(jsonb_strip_nulls(public.sitio_vivo('otra')::jsonb)), 'h igual now v', '3 an unknown page: only the clock (and «h» of nothing)');
select test.eq(public.sitio_vivo('menu', repeat('x', 65))::jsonb -> 'datos', 'null'::jsonb, '3 a TV name over 64 letters is not looked up');

-- 4) what moves which stamp ------------------------------------------------------------------------------------------------------------
create temp table s0 as select public.sitio_vivo('menu', 'menu-1')::jsonb as m, public.sitio_vivo('tablero')::jsonb as t, public.sitio_vivo('promos', 'promos-1')::jsonb as p;
update public.menu_items set available = not available where name = (select min(name) from public.menu_items);
select test.eq((select (public.sitio_vivo('menu', 'menu-1')::jsonb ->> 'menu') = (m ->> 'menu') from s0), true, '4 a product sold out: the menu stamp stays (availability goes in agotados)');
select test.ok((select public.sitio_vivo('menu', 'menu-1')::jsonb -> 'agotados' <> m -> 'agotados' from s0), '4 … and agotados changes');
update public.menu_items set available = not available where name = (select min(name) from public.menu_items);
update public.menu_items set price_crc = price_crc + 100 where name = (select min(name) from public.menu_items);
select test.eq((select (public.sitio_vivo('menu', 'menu-1')::jsonb ->> 'menu') = (m ->> 'menu') from s0), false, '4 a price changed: the menu stamp changes');
select test.eq(public.sitio_vivo('sitio')::jsonb ->> 'menu', public.sitio_publicacion()::jsonb -> 'menu' ->> 'sello', '4 … and equals the publisher''s new one');
update public.menu_items set price_crc = price_crc - 100 where name = (select min(name) from public.menu_items);
select test.eq((select (public.sitio_vivo('menu', 'menu-1')::jsonb ->> 'menu') = (m ->> 'menu') from s0), true, '4 the price put back: the same content, the same stamp (the copy of that content is right again)');
-- A→B→A: what a TV downloads from a function carries the stamp of THAT content, so the in-between one never matches the live stamp
update public.menu_items set price_crc = price_crc + 100 where name = (select min(name) from public.menu_items);
create temp table b620 as select public.sitio_menu()::jsonb as m, public.sitio_tablero()::jsonb as t, public.sitio_pantalla('menu-1')::jsonb as p;
update public.menu_items set price_crc = price_crc - 100 where name = (select min(name) from public.menu_items);
select test.eq((select (m ->> 'sello') <> (public.sitio_vivo('menu', 'menu-1')::jsonb ->> 'menu') from b620), true,
               '4 A→B→A: the menu downloaded in between carries B''s stamp, not the live one (A): a TV does not hold it');
select test.eq((select (m ->> 'sello') = canopy._sitio_sello(test.sin_disp(m -> 'menu')::text) from b620), true, '4 … its stamp is the SHA-256 of its own content (availability apart)');
select test.eq((select p ->> 'sello' = canopy._sitio_sello((p - 'sello' - 'now')::text) from b620), true, '4 sitio_pantalla''s stamp is the SHA-256 of its own answer (without its clock)');
select test.eq((select t ->> 'sello' = canopy._sitio_sello((t - 'v' - 'now' - 'sello')::text) from b620), true, '4 sitio_tablero''s stamp is the SHA-256 of its own answer');
create temp table es620 as select id, name_es from public.menu_items where name = (select min(name) from public.menu_items);
update public.menu_items set name_es = coalesce(name_es, '') || ' (nuevo)' where id = (select id from es620);
select test.eq((select (public.sitio_vivo('menu', 'menu-1')::jsonb ->> 'menu') = (m ->> 'menu') from s0), false, '4 a Spanish name changed: the menu stamp changes');
update public.menu_items set color = '#123456', cabys = '1234567890123' where name = (select min(name) from public.menu_items);
update public.menu_items m set name_es = e.name_es from es620 e where m.id = e.id;
select test.eq((select (public.sitio_vivo('menu', 'menu-1')::jsonb ->> 'menu') = (m ->> 'menu') from s0), true, '4 columns no public page shows (the till colour, CABYS): the stamp stays');
update public.board_settings set tagline = 'Lema de prueba' where id = 1;
select test.eq((select (public.sitio_vivo('tablero')::jsonb ->> 'datos') = (t ->> 'datos') from s0), false, '4 the board''s tagline: the board stamp changes');
update public.screens set page_seconds = page_seconds + 1 where id = 'menu-1';
select test.eq((select (public.sitio_vivo('menu', 'menu-1')::jsonb ->> 'datos') = (m ->> 'datos') from s0), false, '4 Screen A''s settings: its data stamp changes');
select test.eq(public.sitio_vivo('menu', 'menu-1')::jsonb ->> 'datos', public.sitio_pantalla('menu-1')::jsonb ->> 'sello', '4 … to sitio_pantalla''s new one');
select test.eq((select (public.sitio_vivo('promos', 'promos-1')::jsonb ->> 'datos') = (p ->> 'datos') from s0), true, '4 … Screen B''s stays');

-- 5) the room page: the menu only with a valid code --------------------------------------------------------------------------------------
select test.eq(public.sitio_menu_habitacion('hab-prueba-620')::jsonb ->> 'ok', 'true', '5 a valid room code: the menu');
select test.eq(public.sitio_menu_habitacion('hab-prueba-620')::jsonb - 'ok' - 'now', public.sitio_menu()::jsonb - 'now', '5 … exactly sitio_menu''s');
select test.eq(public.sitio_menu_habitacion('no-existe')::jsonb, '{"v": 1, "ok": false, "error": "unknown_room"}'::jsonb, '5 an unknown code: room_lookup''s error, no menu');
select test.eq(public.sitio_menu_habitacion('hab-inactiva-620')::jsonb ->> 'error', 'unknown_room', '5 an inactive room: no menu');
select test.eq(public.sitio_menu_habitacion(null)::jsonb ->> 'error', 'unknown_room', '5 no code: no menu');
select test.eq(public.sitio_menu_habitacion(repeat('x', 65))::jsonb ->> 'error', 'unknown_room', '5 a code over 64 letters: no menu');

-- 6) who may run them --------------------------------------------------------------------------------------------------------------------
create temp table d620 as select count(*) as n, md5(string_agg(x::text, '' order by x::text collate "C")) as h from public.menu_items x;
grant select on d620 to anon;
select test.login('anon'); set role anon;
select test.ok(public.sitio_menu()::jsonb ->> 'sello' ~ '^[0-9a-f]{64}$', '6 the public key reads sitio_menu');
select test.ok(public.sitio_tablero()::jsonb ->> 'sello' ~ '^[0-9a-f]{64}$', '6 … sitio_tablero');
select test.ok(public.sitio_pantalla('menu-1')::jsonb ->> 'sello' ~ '^[0-9a-f]{64}$', '6 … sitio_pantalla');
select test.ok(public.sitio_vivo('menu', 'menu-1')::jsonb ->> 'datos' ~ '^[0-9a-f]{64}$', '6 … sitio_vivo');
select test.ok(public.sitio_publicacion()::jsonb ->> 'v' = '1', '6 … sitio_publicacion (the publisher needs no secret)');
select test.eq(public.sitio_menu_habitacion('hab-prueba-620')::jsonb ->> 'ok', 'true', '6 … sitio_menu_habitacion');
select test.throws('select canopy._sitio_menu(true)', 'permission denied', '6 the public key cannot run the helpers');
select test.throws('select canopy._sitio_tablero()', 'permission denied', '6 … nor _sitio_tablero');
select test.throws('select canopy._sitio_sello(''x'')', 'permission denied', '6 … nor _sitio_sello');
select test.throws('select canopy._sitio_carta(''qr'')', 'permission denied', '6 … nor _sitio_carta');
select test.throws('select canopy._sitio_agotados()', 'permission denied', '6 … nor _sitio_agotados');
select test.throws('select canopy._sitio_pantallas()', 'permission denied', '6 … nor _sitio_pantallas');
select test.throws('select canopy._sitio_resumen(''a'', ''b'', ''[]'', ''{}'')', 'permission denied', '6 … nor _sitio_resumen');
reset role;
select test.eq((select string_agg(p.oid::regprocedure::text || ':' || p.prosecdef::text || ':' || p.provolatile::text, ' ' order by p.proname collate "C")
                  from pg_proc p where p.proname in ('sitio_menu', 'sitio_tablero', 'sitio_vivo', 'sitio_publicacion', 'sitio_menu_habitacion', 'sitio_pantalla')),
               'sitio_menu(text,text):true:s sitio_menu_habitacion(text,text,text):true:s sitio_pantalla(text):true:s sitio_publicacion():true:s sitio_tablero():true:s sitio_vivo(text,text,text):true:s',
               '6 owner rights, read only (stable)');
select test.eq((select count(*)::int from pg_proc p where (p.proname like 'sitio\_%' or p.proname like '\_sitio\_%')
                   and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%pg_temp')), 0,
               '6 every one fixes its search path, with pg_temp last');
select test.eq((select n || ' ' || h from d620), (select count(*) || ' ' || md5(string_agg(x::text, '' order by x::text collate "C")) from public.menu_items x), '6 reading wrote nothing');

-- 8) each page's own columns (sitio_menu's «forma»): exactly the columns its table read asks for today, so its answer weighs
--    what that read weighs; the same products and prices as the whole menu ------------------------------------------------------
create function test.forma(f text) returns text language sql stable as $$
  select coalesce((select string_agg(distinct test.claves(c - 'menu_items') || ' + ' || test.claves(c -> 'menu_items' -> 0) collate "C", '|' order by test.claves(c - 'menu_items') || ' + ' || test.claves(c -> 'menu_items' -> 0) collate "C")
                     from jsonb_array_elements(public.sitio_menu(f)::jsonb -> 'menu') c where jsonb_array_length(c -> 'menu_items') > 0), '-') $$;
create function test.precios(m jsonb) returns text language sql immutable as $$
  select string_agg(i ->> 'name' || ':' || (i ->> 'price_crc') || ':' || (i ->> 'available'), ',' order by i ->> 'name' collate "C", i ->> 'price_crc')
    from jsonb_array_elements(m) c, jsonb_array_elements(c -> 'menu_items') i $$;
select test.eq(test.forma('portada'), 'name sort + available description name photo_url price_crc sort',
               '8 the home page: name, sort, menu_items(name, description, price_crc, photo_url, available, sort), as index.html reads today');
select test.eq(test.forma('habitacion'), 'name sort + available description id name photo_url price_crc sort',
               '8 the room page: … and the product''s id, as room.html reads today');
select test.eq(test.forma('qr'), 'name sort + available description description_es featured id name name_es photo_url price_crc sort',
               '8 the QR menu: … with featured and the Spanish texts, as m.html reads today');
select test.eq(test.forma('pantalla'), 'id name sort + available id name name_es price_crc sort',
               '8 Screen A: the category''s id, the product''s id, name, Spanish name, price, availability, order, as pantalla-menu.html reads today');
select test.eq(test.forma('tablero'), 'name sort + available description featured id name photo_url price_crc sort',
               '8 the old board: as tv.html reads today');
select test.eq(test.forma(null), 'id name sort + available description description_es featured id name name_es photo_url price_crc sort',
               '8 no «forma»: every column (the published menu''s, with availability)');
select test.eq((select count(*)::int from unnest(array['portada', 'habitacion', 'qr', 'pantalla', 'tablero']) f
                 where test.precios(public.sitio_menu(f)::jsonb -> 'menu') <> test.precios(public.sitio_menu()::jsonb -> 'menu')), 0,
               '8 every shape: the same products, prices and availability as the whole menu');
select test.eq((select string_agg(f || ':' || (public.sitio_menu(f)::jsonb ? 'sello')::text, ' ' order by f collate "C") from unnest(array['habitacion', 'pantalla', 'portada', 'qr', 'tablero']) f),
               'habitacion:false pantalla:true portada:false qr:false tablero:true',
               '8 the stamp only where a TV holds it (Screen A, the old board): a phone''s page never uses it');
select test.ok(length(public.sitio_menu('portada')::text) < length(public.sitio_menu('qr')::text)
               and length(public.sitio_menu('qr')::text) < length(public.sitio_menu()::text),
               '8 the home page''s answer is smaller than the QR menu''s, which is smaller than the whole menu');

-- 9) «tengo»: the page already has the published copy of the stamp of now: a tiny answer with what is sold out ----------------
create temp table t620 as select public.sitio_menu()::jsonb ->> 'sello' as s;
select test.eq(test.claves(public.sitio_menu('qr', (select s from t620))::jsonb), 'agotados now sello v', '9 the copy''s stamp is the stamp of now: v, now, sello, agotados (no menu)');
select test.eq(public.sitio_menu('portada', (select s from t620))::jsonb -> 'agotados', canopy._sitio_agotados(), '9 … the products sold out');
select test.ok(length(public.sitio_menu('qr', (select s from t620))::text) < 400, '9 … in under 400 bytes', length(public.sitio_menu('qr', (select s from t620))::text)::text);
select test.eq(test.claves(public.sitio_menu('qr', repeat('0', 64))::jsonb), 'menu now v', '9 another stamp (the copy is behind): the menu itself, in the page''s shape');
select test.eq(test.claves(public.sitio_menu_habitacion('hab-prueba-620', 'habitacion', (select s from t620))::jsonb), 'agotados now ok sello v',
               '9 the room page with the copy of now: the tiny answer, after room_lookup');
select test.eq(public.sitio_menu_habitacion('no-existe', 'habitacion', (select s from t620))::jsonb ->> 'error', 'unknown_room', '9 … never for an unknown code');
select test.eq(test.forma('habitacion'), (select string_agg(distinct test.claves(c - 'menu_items') || ' + ' || test.claves(c -> 'menu_items' -> 0) collate "C", '|' order by test.claves(c - 'menu_items') || ' + ' || test.claves(c -> 'menu_items' -> 0) collate "C")
                 from jsonb_array_elements(public.sitio_menu_habitacion('hab-prueba-620', 'habitacion', 'otro')::jsonb -> 'menu') c where jsonb_array_length(c -> 'menu_items') > 0),
               '9 the room page with a copy behind: its own shape');

-- 10) «h»: a TV that already has the live read of now gets only {v, now, igual}, smaller than version 4's question -----------
create temp table h620 as select public.sitio_vivo('menu', 'menu-1')::jsonb ->> 'h' as a, public.sitio_vivo('promos', 'promos-1')::jsonb ->> 'h' as b,
                                 public.sitio_vivo('tablero')::jsonb ->> 'h' as t;
select test.ok((select a ~ '^[0-9a-f]{64}$' and b ~ '^[0-9a-f]{64}$' and t ~ '^[0-9a-f]{64}$' from h620), '10 «h» is a SHA-256 in hexadecimal');
select test.eq(test.claves(public.sitio_vivo('menu', 'menu-1', (select a from h620))::jsonb), 'igual now v', '10 nothing changed: v, now, igual');
select test.eq(public.sitio_vivo('menu', 'menu-1', (select a from h620))::jsonb ->> 'igual', 'true', '10 … igual = true');
select test.ok(length(public.sitio_vivo('menu', 'menu-1', (select a from h620))::text) < length(public.pantalla_sello('menu-1', 'menu')::text),
               '10 … smaller than pantalla_sello''s answer (version 4)', length(public.sitio_vivo('menu', 'menu-1', (select a from h620))::text)::text);
select test.ok(length(public.sitio_vivo('promos', 'promos-1', (select b from h620))::text) < length(public.pantalla_sello('promos-1', 'promos')::text), '10 … Screen B''s too');
select test.ok(length(public.sitio_vivo('tablero', null, (select t from h620))::text) < length(public.pantalla_sello(null, 'tablero')::text), '10 … the old board''s too');
select test.eq(public.sitio_vivo('menu', 'menu-1', repeat('0', 64))::jsonb ->> 'igual', 'false', '10 another «h»: the whole answer');
select test.eq(public.sitio_vivo('menu', 'menu-1', repeat('0', 64))::jsonb - 'now', public.sitio_vivo('menu', 'menu-1')::jsonb - 'now', '10 … the same as without «h»');
update public.menu_items set available = not available where name = (select min(name) from public.menu_items);
select test.eq(public.sitio_vivo('menu', 'menu-1', (select a from h620))::jsonb ->> 'igual', 'false', '10 a product sold out: «h» changes (the list goes with the answer)');
select test.eq(public.sitio_vivo('promos', 'promos-1', (select b from h620))::jsonb ->> 'igual', 'true', '10 … Screen B (no menu) still igual');
update public.menu_items set available = not available where name = (select min(name) from public.menu_items);
select test.eq(public.sitio_vivo('menu', 'menu-1', (select a from h620))::jsonb ->> 'igual', 'true', '10 back on sale: the same content, igual again');
update public.menu_items set price_crc = price_crc + 7 where name = (select min(name) from public.menu_items);
select test.eq(public.sitio_vivo('tablero', null, (select t from h620))::jsonb ->> 'igual', 'false', '10 a price changed: the old board''s «h» changes');
update public.menu_items set price_crc = price_crc - 7 where name = (select min(name) from public.menu_items);

-- 11) the publisher's question: the stamp of the whole publication, the same as sitio_publicacion's «sello» -------------------
create temp table p620 as select public.sitio_publicacion()::jsonb ->> 'sello' as s;
select test.eq(public.sitio_vivo('publicador')::jsonb ->> 'h', (select s from p620), '11 sitio_vivo(''publicador'') gives sitio_publicacion''s «sello»');
select test.eq(test.claves(public.sitio_vivo('publicador', null, (select s from p620))::jsonb), 'igual now v', '11 … and with it, only {v, now, igual}');
select test.ok(length(public.sitio_vivo('publicador')::text) < 300, '11 … in under 300 bytes', length(public.sitio_vivo('publicador')::text)::text);
update public.menu_items set available = not available where name = (select min(name) from public.menu_items);
select test.eq(public.sitio_vivo('publicador', null, (select s from p620))::jsonb ->> 'igual', 'false', '11 a product sold out: changes');
select test.eq(public.sitio_vivo('publicador')::jsonb ->> 'h', public.sitio_publicacion()::jsonb ->> 'sello', '11 … to the new «sello»');
update public.menu_items set available = not available where name = (select min(name) from public.menu_items);
update public.screens set slide_seconds = slide_seconds + 1 where id = 'promos-1';
select test.eq(public.sitio_vivo('publicador', null, (select s from p620))::jsonb ->> 'igual', 'false', '11 a TV''s data: changes');
update public.screens set slide_seconds = slide_seconds - 1 where id = 'promos-1';
update public.board_settings set menu_seconds = menu_seconds + 1 where id = 1;
select test.eq(public.sitio_vivo('publicador', null, (select s from p620))::jsonb ->> 'igual', 'false', '11 the old board''s settings: changes');
update public.board_settings set menu_seconds = menu_seconds - 1 where id = 1;
select test.eq(public.sitio_vivo('publicador', null, (select s from p620))::jsonb ->> 'igual', 'true', '11 everything put back: igual');

-- 12) a product without a category is on no public page: not in «agotados», not in the counts; the publisher''s checks hold ---
insert into public.menu_items (name, price_crc, available, category_id, sort) values ('Huérfano 620 a', 1000, true, null, 99), ('Huérfano 620 b', 1000, false, null, 99);
select test.eq((select count(*)::int from jsonb_array_elements(public.sitio_vivo('menu', 'menu-1')::jsonb -> 'agotados') a
                 where a #>> '{}' in (select id::text from public.menu_items where category_id is null)), 0, '12 an orphan sold out is not in the live list');
select test.eq((select count(*)::int from jsonb_array_elements(public.sitio_publicacion()::jsonb -> 'menu' -> 'agotados') a
                 where a #>> '{}' not in (select i ->> 'id' from jsonb_array_elements((public.sitio_publicacion()::jsonb -> 'menu' ->> 'texto')::jsonb) c, jsonb_array_elements(c -> 'menu_items') i)), 0,
               '12 every product of the publisher''s list of sold out is on the menu it publishes');
select test.eq((public.sitio_publicacion()::jsonb -> 'cuentas' ->> 'productos')::int,
               (select count(*)::int from jsonb_array_elements((public.sitio_publicacion()::jsonb -> 'menu' ->> 'texto')::jsonb) c, jsonb_array_elements(c -> 'menu_items') i),
               '12 the count of products is the menu''s (the orphans not counted)');
select test.eq((public.sitio_publicacion()::jsonb -> 'cuentas' ->> 'disponibles')::int,
               (public.sitio_publicacion()::jsonb -> 'cuentas' ->> 'productos')::int - jsonb_array_length(public.sitio_publicacion()::jsonb -> 'menu' -> 'agotados'),
               '12 … and the available ones are the menu''s products not in its list');
select test.eq(public.sitio_vivo('menu', 'menu-1', (select a from h620))::jsonb ->> 'igual', 'true', '12 the orphans change no TV''s live read');
select test.eq(public.sitio_vivo('publicador', null, (select s from p620))::jsonb ->> 'igual', 'true', '12 … nor the publication');
select test.eq(public.sitio_menu('pantalla')::jsonb ->> 'sello' || ' ' || test.precios(public.sitio_menu('pantalla')::jsonb -> 'menu'),
               (select s from t620) || ' ' || test.precios(public.sitio_menu()::jsonb -> 'menu'), '12 … nor Screen A''s menu or its stamp');
delete from public.menu_items where name like 'Huérfano 620%';

-- 13) second review (2026-12-10): every answer goes out as compact JSON (jsonb's text puts a space after each «,» and «:»,
--     which made the fallback 90 to 100 bytes heavier than the table read it replaces); the content is the same; an unknown
--     shape is refused; a stamp that is not 64 lowercase hex is taken as none ---------------------------------------------------
create temp table c620 as select jsonb_build_object('a, b', 'x: y, "z": [1, 2]', 'c"d', E'back\\slash\\", "e": 1', 'n', null,
  'arr', jsonb_build_array(1, 'a, b', jsonb_build_object('k: ', E'\\'), '{}'::jsonb, '[]'::jsonb), 'u', 'ñandú «x» , :', 'num', 1.5, 't', true) as j;
select test.eq((select canopy._sitio_compacto(j)::text from c620),
               '{"n":null,"t":true,"u":"ñandú «x» , :","arr":[1,"a, b",{"k: ":"\\"},{},[]],"c\"d":"back\\slash\\\", \"e\": 1","num":1.5,"a, b":"x: y, \"z\": [1, 2]"}',
               '13 compact: no space between tokens, every string (its «, », «: » and escapes) unchanged');
select test.eq((select canopy._sitio_compacto(j)::jsonb = j from c620), true, '13 … it reads back as the very same value');
create temp table r620 as
  select 'sitio_menu(' || coalesce(f, '') || ')' as k, public.sitio_menu(f)::text as t from unnest(array[null, 'portada', 'habitacion', 'qr', 'pantalla', 'tablero']) f
  union all select 'sitio_menu(qr, tengo)', public.sitio_menu('qr', (select s from t620))::text
  union all select 'sitio_menu_habitacion', public.sitio_menu_habitacion('hab-prueba-620', 'habitacion')::text
  union all select 'sitio_tablero', public.sitio_tablero()::text
  union all select 'sitio_pantalla', public.sitio_pantalla('promos-1')::text
  union all select 'sitio_vivo', public.sitio_vivo('menu', 'menu-1')::text
  union all select 'sitio_vivo igual', public.sitio_vivo('menu', 'menu-1', public.sitio_vivo('menu', 'menu-1')::jsonb ->> 'h')::text
  union all select 'sitio_publicacion', public.sitio_publicacion()::text;
select test.eq((select string_agg(k, ' ' order by k) from r620 where t <> canopy._sitio_compacto(t::jsonb)::text or t = t::jsonb::text), null,
               '13 every public answer is compact (the compact form of itself, not jsonb''s spaced text)');
select test.ok((select bool_and(octet_length(t) < octet_length(t::jsonb::text)) from r620),
               '13 … and so each is lighter than the same answer with jsonb''s spaces');
select test.ok(octet_length(public.sitio_menu('portada')::text) * 100 < octet_length(public.sitio_menu('portada')::jsonb::text) * 95,
               '13 … the home page''s menu at least 5 % lighter', octet_length(public.sitio_menu('portada')::text) || ' against ' || octet_length(public.sitio_menu('portada')::jsonb::text));
select test.eq((select string_agg(json_typeof(t::json), ' ') from r620 where json_typeof(t::json) <> 'object'), null, '13 each an object, as before');
select test.eq(public.sitio_menu('otra')::text, '{"v":1,"ok":false,"error":"unknown_form"}', '13 an unknown shape: refused (it returned the whole menu)');
select test.eq(public.sitio_menu('QR')::jsonb ->> 'error', 'unknown_form', '13 … the shape''s name exactly');
select test.eq(public.sitio_menu_habitacion('hab-prueba-620', 'otra')::text, '{"v":1,"ok":false,"error":"unknown_form"}', '13 … for the room page too');
select test.eq(public.sitio_menu_habitacion('no-existe', 'otra')::jsonb ->> 'error', 'unknown_room', '13 … an unknown code first');
select test.eq(test.claves(public.sitio_menu(null, null)::jsonb), 'menu now sello v', '13 no shape: every column, as published (as before)');
select test.eq(test.claves(public.sitio_menu('qr', upper((select s from t620)))::jsonb), 'menu now v', '13 a stamp in capitals is not a stamp: the menu');
select test.eq(test.claves(public.sitio_menu('qr', (select s from t620) || ' ')::jsonb), 'menu now v', '13 … nor one with more than 64 letters');
select test.eq(test.claves(public.sitio_menu('qr', repeat('x', 100000))::jsonb), 'menu now v', '13 … a long text is taken as none');
select test.eq(public.sitio_vivo('menu', 'menu-1', upper(public.sitio_vivo('menu', 'menu-1')::jsonb ->> 'h'))::jsonb ->> 'igual', 'false',
               '13 … an «h» in capitals: the whole live read');

-- 7) the guard: applied again (on its own connection, as the SQL Editor would) it is refused at its first statement ---------------
\set db620 :DBNAME
\set out620 `psql -X -q -v ON_ERROR_STOP=1 --single-transaction -d :'db620' -f "$(git rev-parse --show-toplevel)/supabase/migrations/0047_sitio_publico.sql" 2>&1 | grep -o 'ERROR: .*' | head -1`
select test.eq(:'out620'::text, 'ERROR:  La migración 47 (sitio_publico) ya estaba aplicada: no se cambió nada.', '7 applied twice: refused with its message, nothing else ran');

select test.done();
rollback;
