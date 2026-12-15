-- Migration 0044 · public.pantalla_sello(tv, pagina): the TVs' «¿cambió algo?». A fixed shape (v, now, menu, datos), no table
-- data, a few dozen bytes; each stamp changes whenever what that page reads changes (also a change and its undo, «A, B, A»:
-- the row versions are in it) and stays put while nothing the page reads is written.
begin;
create function test.s582(p_tv text, p_pagina text) returns jsonb language sql as $$ select public.pantalla_sello(p_tv, p_pagina) - 'now' $$;
create temp table cats582 as select id from public.menu_categories order by sort, id limit 1;
create temp table item582 as select i.id from public.menu_items i join cats582 c on c.id = i.category_id order by i.id limit 1;

-- 1) the shape: always the same four keys; a stamp is 32 hex characters or null ---------------------------------------------------
select test.eq((select string_agg(distinct (select string_agg(k, ',' order by k) from jsonb_object_keys(public.pantalla_sello(t, p)) k), ' ')
                  from unnest(array['menu-1', 'promos-1', 'nada', null]) t, unnest(array['menu', 'promos', 'tablero', 'otra', null]) p),
               'datos,menu,now,v', '1 every combination answers the same four keys');
select test.ok((select bool_and(coalesce(x.value #>> '{}', '0123456789abcdef0123456789abcdef') ~ '^[0-9a-f]{32}$')
                  from unnest(array['menu-1', 'promos-1', 'nada', null]) t, unnest(array['menu', 'promos', 'tablero', 'otra']) p,
                       jsonb_each(public.pantalla_sello(t, p) - 'now' - 'v') x), '1 every stamp is an md5 or null: no table data in the answer');
select test.eq((select public.pantalla_sello('menu-1', 'menu') ->> 'v'), '1', '1 version 1');
select test.ok((select (public.pantalla_sello('menu-1', 'menu') ->> 'now')::timestamptz = now()), '1 the server''s time (the TVs'' clock)');
select test.ok((select length(public.pantalla_sello('menu-1', 'menu')::text) < 160), '1 a few dozen bytes');
select test.ok((select length(public.pantalla_sello('menu-1', 'menu')::text) * 10
                       < length((select jsonb_agg(to_jsonb(c)) from public.menu_categories c)::text)
                         + length((select jsonb_agg(jsonb_build_array(i.id, i.name, i.price_crc, i.available, i.sort)) from public.menu_items i)::text)),
               '1 more than ten times smaller than the lists it stands for');

-- 2) which parts each page gets ---------------------------------------------------------------------------------------------------
select test.eq((select (s ->> 'menu' ~ '^[0-9a-f]{32}$')::text || ' ' || (s ->> 'datos' ~ '^[0-9a-f]{32}$')::text
                  from test.s582('menu-1', 'menu') s), 'true true', '2 Screen A: the menu and its pantalla_datos answer');
select test.eq((select coalesce(s ->> 'menu', 'null') || ' ' || (s ->> 'datos' ~ '^[0-9a-f]{32}$')::text
                  from test.s582('promos-1', 'promos') s), 'null true', '2 Screen B: only its pantalla_datos');
select test.ok((select test.s582('promos-1', 'promos') ->> 'datos' <> test.s582('menu-1', 'promos') ->> 'datos'), '2 each TV its own data stamp');
select test.eq((select coalesce(s ->> 'datos', 'null') from test.s582(null, 'menu') s), 'null', '2 no TV name: no data stamp (the page reads none)');
select test.eq((select coalesce(s ->> 'datos', 'null') from test.s582(repeat('a', 65), 'promos') s), 'null', '2 an absurd TV name: no stamp, the page reads as before');
select test.eq((select coalesce(s ->> 'menu', 'null') || ' ' || coalesce(s ->> 'datos', 'null') from test.s582('menu-1', 'otra') s), 'null null',
               '2 an unknown page: nulls (the page reads as before)');
select test.eq((select (s ->> 'datos' <> (test.s582('menu-1', 'menu') ->> 'datos'))::text from test.s582('Menu-1', 'menu') s), 'true',
               '2 the TV name exactly as the page sends it (Menu-1 is another, unknown TV)');
select test.eq(test.s582('menu-1', 'menu'), test.s582('menu-1', 'menu'), '2 asked twice: the same');

-- 3) the menu stamps change with exactly what each page shows -----------------------------------------------------------------------
create temp table s0 as select test.s582('menu-1', 'menu') a, test.s582(null, 'tablero') b;
create function test.cambio582() returns text language sql as $$
  select case when (select a ->> 'menu' from s0) is distinct from (test.s582('menu-1', 'menu') ->> 'menu') then 'A' else '-' end
      || case when (select b ->> 'menu' from s0) is distinct from (test.s582(null, 'tablero') ->> 'menu') then 'T' else '-' end $$;
select test.eq(test.cambio582(), '--', '3 nothing written: no stamp changes');
update public.menu_items set cabys = '1234567890123' where id = (select id from item582);
select test.eq(test.cambio582(), 'AT', '3 a column no TV shows (CABYS): the row was written, both move (one more download, never a stale screen)');
update s0 set a = test.s582('menu-1', 'menu'), b = test.s582(null, 'tablero');
savepoint d582; update public.menu_items set description = 'otra descripción' where id = (select id from item582); release savepoint d582;   -- its own transaction, as in real life
select test.eq(test.cambio582(), 'AT', '3 the description (the old board shows it): both move');
update s0 set a = test.s582('menu-1', 'menu'), b = test.s582(null, 'tablero');
update public.menu_items set price_crc = price_crc + 100 where id = (select id from item582);
select test.eq(test.cambio582(), 'AT', '3 a price: both');
update s0 set a = test.s582('menu-1', 'menu'), b = test.s582(null, 'tablero');
update public.menu_items set available = not available where id = (select id from item582);
select test.eq(test.cambio582(), 'AT', '3 sold out: both');
update s0 set a = test.s582('menu-1', 'menu'), b = test.s582(null, 'tablero');
update public.menu_items set name_es = 'nombre nuevo' where id = (select id from item582);
select test.eq(test.cambio582(), 'A-', '3 the Spanish name: Screen A only');
update s0 set a = test.s582('menu-1', 'menu'), b = test.s582(null, 'tablero');
update public.menu_items set photo_url = 'https://ejemplo.invalid/x.webp' where id = (select id from item582);
select test.eq(test.cambio582(), '-T', '3 the photo: the old board');
update s0 set a = test.s582('menu-1', 'menu'), b = test.s582(null, 'tablero');
update public.menu_categories set name = name || ' (b)' where id = (select id from cats582);
select test.eq(test.cambio582(), 'AT', '3 a category''s name: both');
update s0 set a = test.s582('menu-1', 'menu'), b = test.s582(null, 'tablero');
insert into public.menu_items (category_id, name, price_crc) select id, 'Nuevo', 1500 from cats582;
select test.eq(test.cambio582(), 'AT', '3 a new item: both');
update s0 set a = test.s582('menu-1', 'menu'), b = test.s582(null, 'tablero');
update s0 set a = test.s582('menu-1', 'menu'), b = test.s582(null, 'tablero');
select test.eq(test.cambio582(), '--', '3 asked again, nothing written: steady');
-- «A, B, A» (review of 2026-12-09): a price changed and put back, each in its own transaction (here: subtransactions, which
-- get their own row versions as separate transactions do), while a TV downloads. The content is the same as before, the
-- stamp is not: the TV downloads again instead of keeping the in-between price as confirmed.
savepoint aba1; update public.menu_items set price_crc = price_crc + 2999 where id = (select id from item582); release savepoint aba1;
savepoint aba2; update public.menu_items set price_crc = price_crc - 2999 where id = (select id from item582); release savepoint aba2;
select test.eq(test.cambio582(), 'AT', '3 a price changed and put back (A, B, A): both stamps move');
update s0 set a = test.s582('menu-1', 'menu'), b = test.s582(null, 'tablero');
savepoint aba3; update public.menu_categories set sort = sort + 1 where id = (select id from cats582); release savepoint aba3;
savepoint aba4; update public.menu_categories set sort = sort - 1 where id = (select id from cats582); release savepoint aba4;
select test.eq(test.cambio582(), 'AT', '3 a category moved and put back: both stamps move');

-- 4) the data stamps ------------------------------------------------------------------------------------------------------------------
create temp table d0 as select test.s582('promos-1', 'promos') ->> 'datos' p, test.s582('menu-1', 'menu') ->> 'datos' m, test.s582('nada', 'promos') ->> 'datos' n;
insert into public.screen_slides (kind, title_es, starts_at, ends_at, screen_ids) values ('marca', 'Solo para la TV de menú', now() - interval '1 hour', now() + interval '1 day', '{menu-1}');
select test.eq((select (test.s582('promos-1', 'promos') ->> 'datos' = p)::text from d0), 'true', '4 a slide for another TV: unchanged');
insert into public.screen_slides (kind, title_es, starts_at, ends_at) values ('marca', 'Para todas', now() - interval '1 hour', now() + interval '1 day');
select test.eq((select (test.s582('promos-1', 'promos') ->> 'datos' = p)::text from d0), 'false', '4 a slide for every TV: Screen B''s stamp changes');
select test.eq((select (test.s582('menu-1', 'menu') ->> 'datos' = m)::text from d0), 'true', '4 Screen A without promotions in it: unchanged');
update d0 set p = test.s582('promos-1', 'promos') ->> 'datos';
insert into public.screen_slides (kind, title_es, starts_at, ends_at) values ('marca', 'Mañana pasado', now() + interval '2 days', now() + interval '3 days');
select test.eq((select (test.s582('promos-1', 'promos') ->> 'datos' = p)::text from d0), 'true', '4 a slide that starts in two days: not read yet, unchanged');
update d0 set p = test.s582('promos-1', 'promos') ->> 'datos';
savepoint aba5; update public.screen_slides set title_es = 'Para todas (b)' where title_es = 'Para todas'; release savepoint aba5;
savepoint aba6; update public.screen_slides set title_es = 'Para todas' where title_es = 'Para todas (b)'; release savepoint aba6;
select test.eq((select (test.s582('promos-1', 'promos') ->> 'datos' = p)::text from d0), 'false', '4 a slide changed and put back (A, B, A): Screen B''s stamp moves');
update d0 set p = test.s582('promos-1', 'promos') ->> 'datos';
savepoint aba7; update public.menu_items set price_crc = price_crc + 1 where id = (select id from item582); release savepoint aba7;
savepoint aba8; update public.menu_items set price_crc = price_crc - 1 where id = (select id from item582); release savepoint aba8;
select test.eq((select (test.s582('promos-1', 'promos') ->> 'datos' = p)::text from d0), 'false', '4 a menu price changed and put back: Screen B (its products) moves');
update d0 set p = test.s582('promos-1', 'promos') ->> 'datos';
update public.screens set active = false where id = 'promos-1';
select test.eq((select (test.s582('promos-1', 'promos') ->> 'datos' = p)::text from d0), 'false', '4 the TV switched off: changes');
select test.eq((select (test.s582('nada', 'promos') ->> 'datos' = n)::text from d0), 'true', '4 an unknown TV: a steady stamp');
update public.screens set active = true where id = 'promos-1';
update public.screens set page_seconds = page_seconds + 1 where id = 'menu-1';
select test.eq((select (test.s582('menu-1', 'menu') ->> 'datos' = m)::text from d0), 'false', '4 this TV''s settings: changes');

-- 5) the old board's data: its settings and its active combined slides -----------------------------------------------------------------
create temp table t0 as select test.s582(null, 'tablero') ->> 'datos' d;
insert into public.board_group_slides (title, item_ids, active) values ('Apagada', '{}', false);
select test.eq((select (test.s582(null, 'tablero') ->> 'datos' = d)::text from t0), 'true', '5 an inactive combined slide: unchanged');
insert into public.board_group_slides (title, item_ids, active) values ('Encendida', '{}', true);
select test.eq((select (test.s582(null, 'tablero') ->> 'datos' = d)::text from t0), 'false', '5 an active one: changes');
update t0 set d = test.s582(null, 'tablero') ->> 'datos';
update public.board_settings set tagline = 'Nuevo lema' where id = 1;
select test.eq((select (test.s582(null, 'tablero') ->> 'datos' = d)::text from t0), 'false', '5 its settings: changes');
update t0 set d = test.s582(null, 'tablero') ->> 'datos';
savepoint aba9; update public.board_settings set tagline = 'Otro' where id = 1; release savepoint aba9;
savepoint aba10; update public.board_settings set tagline = 'Nuevo lema' where id = 1; release savepoint aba10;
select test.eq((select (test.s582(null, 'tablero') ->> 'datos' = d)::text from t0), 'false', '5 its settings changed and put back: changes');

-- 6) who may ask ----------------------------------------------------------------------------------------------------------------------
select test.login('anon'); set role anon;
select test.ok((select public.pantalla_sello('promos-1', 'promos') ->> 'datos' ~ '^[0-9a-f]{32}$'), '6 the public key may ask (as the TVs do)');
reset role;
select test.eq((select p.prosecdef::text || ' ' || p.provolatile::text from pg_proc p where p.oid = 'public.pantalla_sello(text, text)'::regprocedure), 'true s',
               '6 owner rights (the TVs never read the tables themselves), stable');

select test.done();
rollback;
