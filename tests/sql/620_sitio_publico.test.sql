-- Migration 0047 (version 7, the separate public site, part 1): the fixed-shape public reads. Each returns exactly what the
-- public pages and the TVs read today and nothing else (no tax code, CABYS, till colours, kitchen flag, cost, staff name or
-- who changed what); the live read is tiny and cheap; the stamps are of the content, the same in the live read and in the
-- publisher's snapshot, so «same stamp» means «the published copy is what the database has now»; availability goes apart
-- (agotados); the room page's menu needs a valid room code (room_lookup's own rules); the public key runs the five reads and
-- never the helpers; nothing is written. The stamps are SHA-256 of the exact text the publisher stores (a page hashes what it
-- downloaded before using it), and what a TV downloads from a function carries its own stamp from the same read (sitio_menu,
-- sitio_tablero, sitio_pantalla): a change undone during a download (A→B→A) never confirms B.
begin;
create function test.claves(j jsonb) returns text language sql immutable as $$
  select coalesce(string_agg(k, ' ' order by k), '') from jsonb_object_keys(j) k $$;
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
select test.eq(test.claves(public.sitio_menu()), 'menu now sello v', '1 sitio_menu: v, now, sello, menu');
select test.eq((select string_agg(distinct test.claves(c), '|') from jsonb_array_elements(public.sitio_menu() -> 'menu') c), 'id menu_items name sort',
               '1 a category: id, name, sort, menu_items (no kitchen flag, no colour)');
select test.eq((select string_agg(distinct test.claves(i), '|') from jsonb_array_elements(public.sitio_menu() -> 'menu') c, jsonb_array_elements(c -> 'menu_items') i),
               'available description description_es featured id name name_es photo_url price_crc sort',
               '1 a product: what the public pages read today (no tax code, CABYS, till colour, quick key, cost, dates)');
select test.eq((select count(*)::int from jsonb_array_elements(public.sitio_menu() -> 'menu')), (select count(*)::int from public.menu_categories), '1 every category');
select test.eq((select count(*)::int from jsonb_array_elements(public.sitio_menu() -> 'menu') c, jsonb_array_elements(c -> 'menu_items') i),
               (select count(*)::int from public.menu_items), '1 every product, available or not (the live read says which are sold out)');
select test.eq((select i ->> 'price_crc' || ' ' || (i ->> 'available') from jsonb_array_elements(public.sitio_menu() -> 'menu') c, jsonb_array_elements(c -> 'menu_items') i
                 where i ->> 'name' = (select max(name) from public.menu_items)),
               (select price_crc || ' false' from public.menu_items where name = (select max(name) from public.menu_items)), '1 a product''s price and availability as in the table');
select test.eq(test.claves(public.sitio_tablero()), 'ajustes grupos now sello v', '1 sitio_tablero: v, now, sello, ajustes, grupos');
select test.eq(test.claves(public.sitio_tablero() -> 'ajustes'), 'menu_seconds mode rotation slide_seconds tagline theme', '1 the board''s settings: what tv.html reads (no dates)');
select test.eq((select string_agg(test.claves(g), '|') from jsonb_array_elements(public.sitio_tablero() -> 'grupos') g), 'id item_ids kicker sort title',
               '1 only the active combined slide, with what tv.html reads');
select test.eq(test.claves(public.sitio_vivo()), 'agotados datos menu now v', '1 sitio_vivo: always the same keys');
select test.eq(test.claves(public.sitio_publicacion()), 'cuentas menu now pantallas tablero v', '1 sitio_publicacion: v, now, menu, tablero, pantallas, cuentas');
select test.eq(test.claves(public.sitio_publicacion() -> 'cuentas'), 'categorias con_foto disponibles grupos pantallas productos', '1 the counts the publisher checks');
select test.eq(test.claves(public.sitio_publicacion() -> 'pantallas'), 'menu-1 promos-1', '1 one entry per active TV');
select test.eq((select string_agg(distinct test.claves(v), '|') from jsonb_each(public.sitio_publicacion() -> 'pantallas') e(k, v)), 'sello texto', '1 each TV: its data as text and its stamp');
select test.eq((select count(*)::int from jsonb_each(public.sitio_publicacion() -> 'pantallas') e(k, v) where (v ->> 'texto')::jsonb <> public.pantalla_datos(k) - 'now'), 0,
               '1 each TV''s data is exactly what pantalla_datos gives that TV (without its clock), nothing more');
select test.eq(test.claves(public.sitio_publicacion() -> 'menu'), 'agotados sello texto', '1 the menu: its text, its stamp, the products sold out when read');
select test.eq(test.claves(public.sitio_publicacion() -> 'tablero'), 'sello texto', '1 the board: its text and its stamp');
create function test.sin_disp(m jsonb) returns jsonb language sql immutable as $$
  select coalesce(jsonb_agg(c - 'menu_items' || jsonb_build_object('menu_items', (select coalesce(jsonb_agg(i - 'available' order by n), '[]')
                                                                                    from jsonb_array_elements(c -> 'menu_items') with ordinality x(i, n))) order by k), '[]')
    from jsonb_array_elements(m) with ordinality y(c, k) $$;
select test.eq((select test.sin_disp(public.sitio_menu() -> 'menu')),
               (public.sitio_publicacion() -> 'menu' ->> 'texto')::jsonb, '1 the publisher''s menu is the pages'' menu (availability apart)');
select test.eq(public.sitio_publicacion() -> 'menu' -> 'agotados', (select jsonb_agg(id order by id) from public.menu_items where available is not true),
               '1 … and its products sold out');
select test.eq((public.sitio_publicacion() -> 'tablero' ->> 'texto')::jsonb, public.sitio_tablero() - 'v' - 'now' - 'sello', '1 the publisher''s board is tv.html''s');
select test.eq(test.claves(public.sitio_pantalla('menu-1')), test.claves(public.pantalla_datos('menu-1') || '{"sello": ""}'), '1 sitio_pantalla: pantalla_datos'' answer plus its stamp');
select test.eq(public.sitio_pantalla('menu-1') - 'sello' - 'now', public.pantalla_datos('menu-1') - 'now', '1 … exactly pantalla_datos'' answer');
select test.eq(public.sitio_pantalla('no-existe') ->> 'error', 'unknown_tv', '1 … an unknown TV: pantalla_datos'' own error');
select test.eq(public.sitio_pantalla(repeat('x', 65)) ->> 'error', 'unknown_tv', '1 … a TV name over 64 letters is not looked up');
select test.eq((public.sitio_publicacion() -> 'cuentas' ->> 'disponibles')::int + 1, (public.sitio_publicacion() -> 'cuentas' ->> 'productos')::int, '1 the counts: one product sold out');
select test.eq((public.sitio_publicacion() -> 'cuentas' ->> 'con_foto')::int, 1, '1 the counts: one photo');

-- 2) nothing internal: no staff name, no screen's «who changed it», no internal column name, in any answer --------------------------------
create temp table todo620 as
  select public.sitio_menu()::text || public.sitio_tablero()::text || (public.sitio_publicacion() - 'pantallas')::text || public.sitio_vivo('menu', 'menu-1')::text
         || (public.sitio_publicacion() -> 'menu' ->> 'texto') || (public.sitio_publicacion() -> 'tablero' ->> 'texto')
         || public.sitio_vivo('tablero')::text || public.sitio_menu_habitacion('hab-prueba-620')::text as t;
select test.eq((select count(*)::int from public.staff s, todo620 where length(s.name) >= 3 and position(s.name in t) > 0), 0, '2 no staff name anywhere');
select test.eq((select string_agg(k, ' ') from unnest(array['"tax_code"', '"cabys"', '"color"', '"quick"', '"kitchen"', '"updated_by"', '"updated_at"', '"created_at"', '"pin', '"cost', '"category_id"']) k, todo620
                 where position(k in t) > 0), null, '2 no internal column in any answer of 0047 (each TV''s data is pantalla_datos'' own answer, checked in 1)');
select test.eq((select count(*)::int from todo620 where position('hab-prueba-620' in t) > 0 or position('"room"' in t) > 0), 0, '2 the room code and number are not in the menu answer');

-- 3) the live read: tiny, cheap, its stamps equal the publisher's ------------------------------------------------------------------------
select test.ok(length(public.sitio_vivo('sitio')::text) < 400, '3 «sitio» answers in under 400 bytes', length(public.sitio_vivo('sitio')::text)::text);
select test.ok(length(public.sitio_vivo('menu', 'menu-1')::text) < 400, '3 «menu» with its TV in under 400 bytes', length(public.sitio_vivo('menu', 'menu-1')::text)::text);
select test.ok(public.sitio_vivo('menu', 'menu-1') ->> 'menu' ~ '^[0-9a-f]{64}$' and public.sitio_vivo('menu', 'menu-1') ->> 'datos' ~ '^[0-9a-f]{64}$',
               '3 the stamps are SHA-256 in hexadecimal');
select test.ok(test.buffers('select public.sitio_vivo(''menu'', ''menu-1'')') < 200, '3 EXPLAIN: the live read of a TV touches under 200 buffers',
               test.buffers('select public.sitio_vivo(''menu'', ''menu-1'')')::text);
select test.ok(test.buffers('select public.sitio_vivo(''sitio'')') < 100, '3 EXPLAIN: the live read of a page touches under 100 buffers',
               test.buffers('select public.sitio_vivo(''sitio'')')::text);
select test.ok(test.buffers('select public.sitio_publicacion()') < 1000, '3 EXPLAIN: the publisher''s snapshot touches under 1000 buffers',
               test.buffers('select public.sitio_publicacion()')::text);
select test.eq(public.sitio_vivo('sitio') -> 'agotados', (select jsonb_agg(id order by id) from public.menu_items where available is not true), '3 agotados: the products sold out');
select test.eq(public.sitio_vivo('sitio') ->> 'menu', public.sitio_publicacion() -> 'menu' ->> 'sello', '3 the live menu stamp is the publisher''s');
select test.eq(public.sitio_publicacion() -> 'menu' ->> 'sello', encode(sha256(convert_to(public.sitio_publicacion() -> 'menu' ->> 'texto', 'UTF8')), 'hex'),
               '3 … and is the SHA-256 of exactly the text the publisher stores (what a page hashes before using it)');
select test.eq((select count(*)::int from jsonb_each(public.sitio_publicacion() -> 'pantallas') e(k, v)
                 where v ->> 'sello' <> encode(sha256(convert_to(v ->> 'texto', 'UTF8')), 'hex')), 0, '3 … each TV''s too');
select test.eq(public.sitio_publicacion() -> 'tablero' ->> 'sello', encode(sha256(convert_to(public.sitio_publicacion() -> 'tablero' ->> 'texto', 'UTF8')), 'hex'),
               '3 … and the board''s');
select test.eq(public.sitio_vivo('sitio') ->> 'menu', public.sitio_menu() ->> 'sello', '3 … and sitio_menu''s');
select test.eq(public.sitio_vivo('tablero') ->> 'datos', public.sitio_publicacion() -> 'tablero' ->> 'sello', '3 the live board stamp is the publisher''s');
select test.eq(public.sitio_vivo('tablero') ->> 'datos', public.sitio_tablero() ->> 'sello', '3 … and sitio_tablero''s');
select test.eq(public.sitio_vivo('menu', 'menu-1') ->> 'datos', public.sitio_publicacion() -> 'pantallas' -> 'menu-1' ->> 'sello', '3 Screen A''s live data stamp is the publisher''s');
select test.eq(public.sitio_vivo('promos', 'promos-1') ->> 'datos', public.sitio_publicacion() -> 'pantallas' -> 'promos-1' ->> 'sello', '3 Screen B''s live data stamp is the publisher''s');
select test.eq(public.sitio_vivo('promos', 'promos-1') ->> 'datos', public.sitio_pantalla('promos-1') ->> 'sello', '3 … and sitio_pantalla''s');
select test.eq(test.claves(jsonb_strip_nulls(public.sitio_vivo('promos', 'promos-1'))), 'datos now v', '3 Screen B reads no menu: no menu stamp, no list');
select test.eq(test.claves(jsonb_strip_nulls(public.sitio_vivo('otra'))), 'now v', '3 an unknown page: only the clock');
select test.eq(public.sitio_vivo('menu', repeat('x', 65)) -> 'datos', 'null'::jsonb, '3 a TV name over 64 letters is not looked up');

-- 4) what moves which stamp ------------------------------------------------------------------------------------------------------------
create temp table s0 as select public.sitio_vivo('menu', 'menu-1') as m, public.sitio_vivo('tablero') as t, public.sitio_vivo('promos', 'promos-1') as p;
update public.menu_items set available = not available where name = (select min(name) from public.menu_items);
select test.eq((select (public.sitio_vivo('menu', 'menu-1') ->> 'menu') = (m ->> 'menu') from s0), true, '4 a product sold out: the menu stamp stays (availability goes in agotados)');
select test.ok((select public.sitio_vivo('menu', 'menu-1') -> 'agotados' <> m -> 'agotados' from s0), '4 … and agotados changes');
update public.menu_items set available = not available where name = (select min(name) from public.menu_items);
update public.menu_items set price_crc = price_crc + 100 where name = (select min(name) from public.menu_items);
select test.eq((select (public.sitio_vivo('menu', 'menu-1') ->> 'menu') = (m ->> 'menu') from s0), false, '4 a price changed: the menu stamp changes');
select test.eq(public.sitio_vivo('sitio') ->> 'menu', public.sitio_publicacion() -> 'menu' ->> 'sello', '4 … and equals the publisher''s new one');
update public.menu_items set price_crc = price_crc - 100 where name = (select min(name) from public.menu_items);
select test.eq((select (public.sitio_vivo('menu', 'menu-1') ->> 'menu') = (m ->> 'menu') from s0), true, '4 the price put back: the same content, the same stamp (the copy of that content is right again)');
-- A→B→A: what a TV downloads from a function carries the stamp of THAT content, so the in-between one never matches the live stamp
update public.menu_items set price_crc = price_crc + 100 where name = (select min(name) from public.menu_items);
create temp table b620 as select public.sitio_menu() as m, public.sitio_tablero() as t, public.sitio_pantalla('menu-1') as p;
update public.menu_items set price_crc = price_crc - 100 where name = (select min(name) from public.menu_items);
select test.eq((select (m ->> 'sello') <> (public.sitio_vivo('menu', 'menu-1') ->> 'menu') from b620), true,
               '4 A→B→A: the menu downloaded in between carries B''s stamp, not the live one (A): a TV does not hold it');
select test.eq((select (m ->> 'sello') = canopy._sitio_sello(test.sin_disp(m -> 'menu')::text) from b620), true, '4 … its stamp is the SHA-256 of its own content (availability apart)');
select test.eq((select p ->> 'sello' = canopy._sitio_sello((p - 'sello' - 'now')::text) from b620), true, '4 sitio_pantalla''s stamp is the SHA-256 of its own answer (without its clock)');
select test.eq((select t ->> 'sello' = canopy._sitio_sello((t - 'v' - 'now' - 'sello')::text) from b620), true, '4 sitio_tablero''s stamp is the SHA-256 of its own answer');
create temp table es620 as select id, name_es from public.menu_items where name = (select min(name) from public.menu_items);
update public.menu_items set name_es = coalesce(name_es, '') || ' (nuevo)' where id = (select id from es620);
select test.eq((select (public.sitio_vivo('menu', 'menu-1') ->> 'menu') = (m ->> 'menu') from s0), false, '4 a Spanish name changed: the menu stamp changes');
update public.menu_items set color = '#123456', cabys = '1234567890123' where name = (select min(name) from public.menu_items);
update public.menu_items m set name_es = e.name_es from es620 e where m.id = e.id;
select test.eq((select (public.sitio_vivo('menu', 'menu-1') ->> 'menu') = (m ->> 'menu') from s0), true, '4 columns no public page shows (the till colour, CABYS): the stamp stays');
update public.board_settings set tagline = 'Lema de prueba' where id = 1;
select test.eq((select (public.sitio_vivo('tablero') ->> 'datos') = (t ->> 'datos') from s0), false, '4 the board''s tagline: the board stamp changes');
update public.screens set page_seconds = page_seconds + 1 where id = 'menu-1';
select test.eq((select (public.sitio_vivo('menu', 'menu-1') ->> 'datos') = (m ->> 'datos') from s0), false, '4 Screen A''s settings: its data stamp changes');
select test.eq(public.sitio_vivo('menu', 'menu-1') ->> 'datos', public.sitio_pantalla('menu-1') ->> 'sello', '4 … to sitio_pantalla''s new one');
select test.eq((select (public.sitio_vivo('promos', 'promos-1') ->> 'datos') = (p ->> 'datos') from s0), true, '4 … Screen B''s stays');

-- 5) the room page: the menu only with a valid code --------------------------------------------------------------------------------------
select test.eq(public.sitio_menu_habitacion('hab-prueba-620') ->> 'ok', 'true', '5 a valid room code: the menu');
select test.eq(public.sitio_menu_habitacion('hab-prueba-620') - 'ok' - 'now', public.sitio_menu() - 'now', '5 … exactly sitio_menu''s');
select test.eq(public.sitio_menu_habitacion('no-existe'), '{"v": 1, "ok": false, "error": "unknown_room"}'::jsonb, '5 an unknown code: room_lookup''s error, no menu');
select test.eq(public.sitio_menu_habitacion('hab-inactiva-620') ->> 'error', 'unknown_room', '5 an inactive room: no menu');
select test.eq(public.sitio_menu_habitacion(null) ->> 'error', 'unknown_room', '5 no code: no menu');
select test.eq(public.sitio_menu_habitacion(repeat('x', 65)) ->> 'error', 'unknown_room', '5 a code over 64 letters: no menu');

-- 6) who may run them --------------------------------------------------------------------------------------------------------------------
create temp table d620 as select count(*) as n, md5(string_agg(x::text, '' order by x::text)) as h from public.menu_items x;
grant select on d620 to anon;
select test.login('anon'); set role anon;
select test.ok(public.sitio_menu() ->> 'sello' ~ '^[0-9a-f]{64}$', '6 the public key reads sitio_menu');
select test.ok(public.sitio_tablero() ->> 'sello' ~ '^[0-9a-f]{64}$', '6 … sitio_tablero');
select test.ok(public.sitio_pantalla('menu-1') ->> 'sello' ~ '^[0-9a-f]{64}$', '6 … sitio_pantalla');
select test.ok(public.sitio_vivo('menu', 'menu-1') ->> 'datos' ~ '^[0-9a-f]{64}$', '6 … sitio_vivo');
select test.ok(public.sitio_publicacion() ->> 'v' = '1', '6 … sitio_publicacion (the publisher needs no secret)');
select test.eq(public.sitio_menu_habitacion('hab-prueba-620') ->> 'ok', 'true', '6 … sitio_menu_habitacion');
select test.throws('select canopy._sitio_menu(true)', 'permission denied', '6 the public key cannot run the helpers');
select test.throws('select canopy._sitio_tablero()', 'permission denied', '6 … nor _sitio_tablero');
select test.throws('select canopy._sitio_sello(''x'')', 'permission denied', '6 … nor _sitio_sello');
reset role;
select test.eq((select string_agg(p.oid::regprocedure::text || ':' || p.prosecdef::text || ':' || p.provolatile::text, ' ' order by p.proname)
                  from pg_proc p where p.proname in ('sitio_menu', 'sitio_tablero', 'sitio_vivo', 'sitio_publicacion', 'sitio_menu_habitacion', 'sitio_pantalla')),
               'sitio_menu():true:s sitio_menu_habitacion(text):true:s sitio_pantalla(text):true:s sitio_publicacion():true:s sitio_tablero():true:s sitio_vivo(text,text):true:s',
               '6 owner rights, read only (stable)');
select test.eq((select count(*)::int from pg_proc p where (p.proname like 'sitio\_%' or p.proname like '\_sitio\_%')
                   and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%pg_temp')), 0,
               '6 every one fixes its search path, with pg_temp last');
select test.eq((select n || ' ' || h from d620), (select count(*) || ' ' || md5(string_agg(x::text, '' order by x::text)) from public.menu_items x), '6 reading wrote nothing');

-- 7) the guard: applied again (on its own connection, as the SQL Editor would) it is refused at its first statement ---------------
\set db620 :DBNAME
\set out620 `psql -X -q -v ON_ERROR_STOP=1 --single-transaction -d :'db620' -f "$(git rev-parse --show-toplevel)/supabase/migrations/0047_sitio_publico.sql" 2>&1 | grep -o 'ERROR: .*' | head -1`
select test.eq(:'out620'::text, 'ERROR:  La migración 47 (sitio_publico) ya estaba aplicada: no se cambió nada.', '7 applied twice: refused with its message, nothing else ran');

select test.done();
rollback;
