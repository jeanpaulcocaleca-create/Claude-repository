-- Migration 0045 (version 5, «menos consultas en cajas y cocina»): public.caja_en_vivo and public.cocina_en_vivo.
-- 1) what they are: read only (STABLE), SECURITY INVOKER, a fixed search_path; only a signed-in login runs them.
-- 2) the same rows and columns as the till's and the kitchen's own reads today (pos.html pollLive, kitchen.html poll1),
--    under the same row rules: whatever the login sees directly, the function returns, and nothing more.
-- 3) the stamp: with the stamp of the last answer and nothing changed, a tiny «igual»; EVERY change either screen shows
--    changes it, all of them inside one transaction (one now(): the same second, the same microsecond); a change the
--    screen does not show does not. Concurrent transactions: tests/sql/concurrency-consultas.sh.
-- 4) the setting consultas_quieto (off by default) travels in every answer; at most 1000 rows, like PostgREST.
-- 5) open or not (fix round of version 5): public.consultas_horario on the server's clock, the café's published hours
--    and the owner's room-ordering window (app_settings, when room ordering is on), each with its margin; closed, the
--    seconds until the next window opens. Every answer carries it, and the xmax of the read's snapshot.
-- 6) (integration review 2026-12-09) version 5's own off switch, consultas_en_vivo: «off» makes both reads answer an
--    error on purpose (the pages go back to today's read), with nothing reverted (0046 stays).
-- 7) (integration review 2026-12-09) nxip, the in-progress count of the read's snapshot, for two reads with the same xmax.
-- (D-082, second review) From 00:00 to 00:11 Costa Rica (06:00 to 06:11 UTC) the orders seeded below «some minutes ago»
-- would fall on yesterday and today's lists would miss them: the file first waits, at most 11 minutes and before its
-- transaction (so its now() comes after the wait), until 00:11.
do $$ begin perform pg_sleep(greatest(0, extract(epoch from public.cr_today_start() + interval '11 minutes' - clock_timestamp()))); end $$;
begin;
select now() as t0, public.cr_today_start() as d0, public.cr_today_start() - interval '30 days' as c0 \gset

-- the page's own reads, written independently (to_jsonb of a row with exactly the page's columns)
create function test.caja_ref(desde timestamptz, cuentas timestamptz) returns jsonb language sql stable as $$
  select coalesce(jsonb_agg(to_jsonb(r) - 'k' order by r.k, r.id), '[]') from (
    select o.id, o.created_at, o.status, o.source, o.pickup_number, o.needs_kitchen, o.total_crc, o.subtotal_crc, o.discount_crc,
           o.paid, o.station, o.guest_name, o.guest_phone, o.guest_lang, o.notes,
           (select to_jsonb(x) from (select rr.number from public.rooms rr where rr.id = o.room_id) x) as rooms,
           coalesce((select jsonb_agg(to_jsonb(y) - 'a' - 'c' order by y.a, y.c)
                       from (select i.item_name, i.qty, i.price_crc, i.added_at as a, i.ctid as c from public.order_items i where i.order_id = o.id) y), '[]') as order_items,
           o.parts_crc, o.done_at, o.kitchen_round, o.kitchen_rev, o.created_at as k
      from public.orders o
     where o.voided_at is null
       and ((o.created_at >= desde and o.status in ('new', 'preparing', 'ready')) or (o.paid = false and o.status <> 'cancelled' and o.created_at >= cuentas))
     order by o.created_at, o.id limit 1000) r $$;
create function test.cocina_ref(desde timestamptz) returns jsonb language sql stable as $$
  select coalesce(jsonb_agg(to_jsonb(r) - 'k' order by r.k, r.id), '[]') from (
    select o.id, o.created_at, o.accepted_at, o.ready_at, o.status, o.pickup_number, o.source, o.notes, o.guest_name, o.needs_kitchen, o.voided_at,
           (select to_jsonb(x) from (select rr.number from public.rooms rr where rr.id = o.room_id) x) as rooms, o.kitchen_round, o.kitchen_rev,
           coalesce((select jsonb_agg(to_jsonb(y) - 'c' order by y.added_at, y.c)
                       from (select i.item_name, i.qty, i.round, i.added_at, i.ctid as c from public.order_items i where i.order_id = o.id) y), '[]') as order_items,
           o.station, o.created_at as k
      from public.orders o
     where o.status in ('preparing', 'ready') and o.needs_kitchen and o.voided_at is null and (o.created_at >= desde or o.accepted_at >= desde)
     order by o.created_at, o.id limit 1000) r $$;
-- the columns each page asks for today (pos.html pollLive with TABS_READY; kitchen.html poll1 with rounds and stations)
create function test.keys(j jsonb) returns text language sql immutable as $$
  select string_agg(k, ',' order by k) from (select distinct jsonb_object_keys(e) k from jsonb_array_elements(j) e) z $$;
create function test.cols(sel text) returns text language sql immutable as $$
  select string_agg(k, ',' order by k) from unnest(string_to_array(regexp_replace(sel, '\([^)]*\)', '', 'g'), ',')) k $$;
-- a full answer, then: the stamp; «igual» with it; a full answer with the stamp before (when it changed)
create temp table seen (n serial, screen text, label text, sello text);
grant all on seen to public; grant usage on sequence seen_n_seq to public;
create function test.look(screen text, label text) returns text language plpgsql as $$
declare a jsonb; prev text; s text;
begin
  select sello into prev from seen where seen.screen = look.screen order by n desc limit 1;
  a := case screen when 'caja' then public.caja_en_vivo(prev, public.cr_today_start(), public.cr_today_start() - interval '30 days')
                   else public.cocina_en_vivo(prev, public.cr_today_start()) end;
  if a ? 'igual' then insert into seen (screen, label, sello) values (screen, label, prev); return 'igual'; end if;
  s := a ->> 'sello';
  perform test.eq(s, md5((a -> case screen when 'caja' then 'pedidos' else 'comandas' end)::text), label || ': the stamp is the md5 of the list it came with');
  perform test.eq(a -> case screen when 'caja' then 'pedidos' else 'comandas' end,
                  case screen when 'caja' then test.caja_ref(public.cr_today_start(), public.cr_today_start() - interval '30 days')
                                          else test.cocina_ref(public.cr_today_start()) end, label || ': the list is the page''s own read');
  perform test.eq(case screen when 'caja' then public.caja_en_vivo(s, public.cr_today_start(), public.cr_today_start() - interval '30 days')
                                          else public.cocina_en_vivo(s, public.cr_today_start()) end - 'abierto' - 'abre_en' - 'xmax' - 'nxip',
                  '{"igual": true, "quieto": false}'::jsonb, label || ': with the new stamp, «igual»');
  insert into seen (screen, label, sello) values (screen, label, s);
  return case when prev is null then 'first' else 'changed' end;
end $$;

-- 1) what they are ---------------------------------------------------------------------------------------------------------
select test.eq((select string_agg(p.oid::regprocedure::text || ' ' || p.provolatile::text || ' ' || p.prosecdef::text || ' ' || array_to_string(p.proconfig, ';'), ' | ' order by 1)
                  from pg_proc p where p.proname in ('caja_en_vivo', 'cocina_en_vivo', 'consultas_horario', 'consultas_horario_cafe') and p.pronamespace = 'public'::regnamespace),
               'caja_en_vivo(text,timestamp with time zone,timestamp with time zone) s false search_path=public, pg_temp | cocina_en_vivo(text,timestamp with time zone) s false search_path=public, pg_temp'
               || ' | consultas_horario(timestamp with time zone) s false search_path=public, pg_temp | consultas_horario_cafe() s false search_path=public, pg_temp',
               '1 all four read only (STABLE), SECURITY INVOKER, with a fixed search_path');
select test.eq((select string_agg(r || ':' || has_function_privilege(r, 'public.caja_en_vivo(text,timestamptz,timestamptz)', 'execute')
                                   || '/' || has_function_privilege(r, 'public.cocina_en_vivo(text,timestamptz)', 'execute')
                                   || '/' || has_function_privilege(r, 'public.consultas_horario(timestamptz)', 'execute')
                                   || '/' || has_function_privilege(r, 'public.consultas_horario_cafe()', 'execute'), ' ' order by r)
                  from (values ('anon'), ('authenticated')) v(r)),
               'anon:false/false/false/false authenticated:true/true/true/true', '1 only a signed-in login runs them, not a visitor');
select test.eq((select count(*)::int from pg_proc p where p.proname in ('caja_en_vivo', 'cocina_en_vivo', 'consultas_horario', 'consultas_horario_cafe')
                  and exists (select 1 from aclexplode(p.proacl) a where a.grantee = 0)), 0, '1 nothing granted to PUBLIC');
select test.eq((select pg_get_indexdef('public.orders_en_vivo_idx'::regclass)),
               'CREATE INDEX orders_en_vivo_idx ON public.orders USING btree (created_at) WHERE ((voided_at IS NULL) AND ((status = ANY (ARRAY[''new''::text, ''preparing''::text, ''ready''::text])) OR ((paid IS FALSE) AND (status <> ''cancelled''::text))))',
               '1 the partial index of the live orders');
select test.eq((select default_value from canopy.setting_defs where key = 'consultas_quieto'), '"off"'::jsonb, '1 consultas_quieto exists, off by default');
select test.eq(public.setting('consultas_quieto'), '"off"'::jsonb, '1 and nobody has turned it on');
select test.login('anon'); set role anon;
select test.throws($$select public.caja_en_vivo()$$, 'permission denied', '1 a visitor cannot run caja_en_vivo');
select test.throws($$select public.cocina_en_vivo()$$, 'permission denied', '1 a visitor cannot run cocina_en_vivo');
select test.throws($$select public.consultas_horario()$$, 'permission denied', '1 a visitor cannot run consultas_horario');
reset role;

-- 2) the same rows and columns as today's reads ------------------------------------------------------------------------------
insert into public.rooms (id, number, code) values ('59000000-0000-4000-8000-000000000001', 59, 'prueba-590');
insert into public.orders (id, created_at, total_crc, payment_method, status, paid, source, station, needs_kitchen, pickup_number, guest_name, room_id, accepted_at, voided_at) values
  ('59000000-0000-4000-8000-00000000000a', now() - interval '2 minutes', 3000, 'pending', 'new', false, 'room', null, true, null, null, '59000000-0000-4000-8000-000000000001', null, null),
  ('59000000-0000-4000-8000-00000000000b', now() - interval '6 minutes', 4000, 'card', 'preparing', true, 'front', 'Caja', true, 31, null, null, now() - interval '6 minutes', null),
  ('59000000-0000-4000-8000-00000000000c', now() - interval '9 minutes', 2500, 'card', 'ready', true, 'front', 'Caja', true, 30, null, null, now() - interval '9 minutes', null),
  ('59000000-0000-4000-8000-00000000000d', now() - interval '30 minutes', 2000, 'card', 'done', true, 'front', 'Caja', false, 29, null, null, null, null),
  ('59000000-0000-4000-8000-00000000000e', now() - interval '40 minutes', 9000, 'pending', 'done', false, 'front', 'Barra', false, null, 'Mesa 4', null, null, null),
  ('59000000-0000-4000-8000-00000000000f', now() - interval '12 days', 7000, 'pending', 'done', false, 'front', 'Barra', false, null, 'Cuenta vieja', null, null, null),
  ('59000000-0000-4000-8000-000000000010', now() - interval '40 days', 7000, 'pending', 'done', false, 'front', 'Barra', false, null, 'Más de 30 días', null, null, null),
  ('59000000-0000-4000-8000-000000000011', now() - interval '5 minutes', 1500, 'card', 'preparing', true, 'front', 'Caja', true, 32, null, null, now() - interval '5 minutes', now() - interval '1 minute'),
  ('59000000-0000-4000-8000-000000000012', now() - interval '7 minutes', 1500, 'pending', 'cancelled', false, 'front', 'Caja', false, null, 'Cancelada', null, null, null),
  ('59000000-0000-4000-8000-000000000013', :'d0'::timestamptz - interval '3 hours', 5000, 'pending', 'preparing', false, 'front', 'Caja', true, 99, 'Ayer', null, now() - interval '1 minute', null),
  ('59000000-0000-4000-8000-000000000015', :'d0'::timestamptz - interval '2 hours', 5000, 'card', 'preparing', true, 'front', 'Caja', true, 98, null, null, now() - interval '1 minute', null),
  ('59000000-0000-4000-8000-000000000014', now() - interval '3 minutes', 1800, 'card', 'preparing', true, 'front', 'Barra', false, 33, null, null, null, null);
insert into public.order_items (order_id, item_name, price_crc, qty, round, added_at)
select o.id, 'Línea ' || k, 1000, k, 1, o.created_at from public.orders o cross join generate_series(1, 2) k where o.id::text like '59000000-%';

select test.login('cafe'); set role authenticated;
select public.caja_en_vivo() as caja0, public.cocina_en_vivo() as cocina0 \gset
select test.eq((select string_agg(right(e ->> 'id', 2), ' ' order by e ->> 'id') from jsonb_array_elements((:'caja0'::jsonb) -> 'pedidos') e where e ->> 'id' like '59000000-%'),
               '0a 0b 0c 0e 0f 13 14', '2 the till: today''s new/preparing/ready and the unpaid bills of 30 days; not done-and-paid, voided, cancelled, older');
select test.eq((select string_agg(right(e ->> 'id', 2), ' ' order by e ->> 'id') from jsonb_array_elements((:'cocina0'::jsonb) -> 'comandas') e where e ->> 'id' like '59000000-%'),
               '0b 0c 13', '2 the kitchen: preparing/ready kitchen tickets of today and the unpaid one of yesterday accepted today; not the paid one of yesterday (the café''s login cannot read it, today neither)');
select test.eq((:'caja0'::jsonb) -> 'pedidos', test.caja_ref(:'d0', :'c0'), '2 the till''s list is exactly the page''s own read (rows, order, values)');
select test.eq((:'cocina0'::jsonb) -> 'comandas', test.cocina_ref(:'d0'), '2 the kitchen''s list is exactly the page''s own read');
select test.eq(test.keys((:'caja0'::jsonb) -> 'pedidos'),
               test.cols('id,created_at,status,source,pickup_number,needs_kitchen,total_crc,subtotal_crc,discount_crc,paid,station,guest_name,guest_phone,guest_lang,notes,rooms(number),order_items(item_name,qty,price_crc),parts_crc,done_at,kitchen_round,kitchen_rev'),
               '2 the till: exactly the columns pos.html asks for, no more');
select test.eq(test.keys((:'cocina0'::jsonb) -> 'comandas'),
               test.cols('id,created_at,accepted_at,ready_at,status,pickup_number,source,notes,guest_name,needs_kitchen,voided_at,rooms(number),kitchen_round,kitchen_rev,order_items(item_name,qty,round,added_at),station'),
               '2 the kitchen: exactly the columns kitchen.html asks for, no more');
select test.eq((select string_agg(distinct k, ',' order by k) from jsonb_array_elements((:'caja0'::jsonb) -> 'pedidos') e, jsonb_array_elements(e -> 'order_items') i, jsonb_object_keys(i) k),
               'item_name,price_crc,qty', '2 the till''s lines: item_name, qty, price_crc');
select test.eq((select e -> 'rooms' from jsonb_array_elements((:'caja0'::jsonb) -> 'pedidos') e where e ->> 'id' = '59000000-0000-4000-8000-00000000000a'),
               '{"number": 59}'::jsonb, '2 a room order carries rooms {number}, as PostgREST embeds it');
select test.eq((select count(*)::int from jsonb_array_elements((:'caja0'::jsonb) -> 'pedidos') e where e -> 'rooms' <> 'null'::jsonb), 1, '2 an order without a room: rooms null');
select test.eq(public.caja_en_vivo(), public.caja_en_vivo(null, :'d0', :'c0'), '2 without dates: the server''s Costa Rica day and 30 days before');
select test.eq(public.cocina_en_vivo(), public.cocina_en_vivo(null, :'d0'), '2 the kitchen without a date: the server''s Costa Rica day');
select test.eq(jsonb_array_length(public.caja_en_vivo(null, now() + interval '1 day', now() + interval '1 day') -> 'pedidos'), 0, '2 the dates the device sends are the ones used');
select test.eq(public.caja_en_vivo('x') - 'sello' - 'pedidos', '{"quieto": false}'::jsonb || public.consultas_horario() || jsonb_build_object('xmax', pg_snapshot_xmax(pg_current_snapshot())::text::bigint,
                                                                                                                                'nxip', (select count(*) from pg_snapshot_xip(pg_current_snapshot()))::int),
               '2 a stamp that is not the current one: the full answer, with the quiet setting, open or not, and the read''s xmax and nxip');
-- the size of «igual» whatever the hour: closed adds abre_en (integration review 2026-12-09: with nxip a closed «igual» is
-- about 96 bytes here, so the old «90 or less» failed at night), and production's xmax may have more digits than here
select test.eq(length((public.caja_en_vivo(public.caja_en_vivo() ->> 'sello') || '{"abierto": false, "abre_en": 86399, "xmax": 9999999999, "nxip": 99}'::jsonb)::text) <= 110,
               true, '2 «igual» is a few bytes: 110 or less even closed, with a 10-digit xmax (the full answer here is ' || length(:'caja0') || ')');
select test.eq(public.caja_en_vivo(public.caja_en_vivo() ->> 'sello') ?& array['igual', 'quieto', 'abierto', 'xmax', 'nxip']
               and not (public.caja_en_vivo(public.caja_en_vivo() ->> 'sello') ? 'pedidos'), true, '2 «igual» carries no list, only the verdicts');
select test.eq((public.caja_en_vivo() ->> 'xmax')::bigint = pg_snapshot_xmax(pg_current_snapshot())::text::bigint
               and (public.cocina_en_vivo(public.cocina_en_vivo() ->> 'sello') ->> 'xmax')::bigint = pg_snapshot_xmax(pg_current_snapshot())::text::bigint, true,
               '2 xmax: the snapshot''s own (the list''s read), in the full answer and in «igual»');
reset role;
-- the same function under the other logins: what each sees directly, nothing more (SECURITY INVOKER, the same RLS)
select test.login('owner', 'aal2'); set role authenticated;
select test.eq(public.caja_en_vivo() -> 'pedidos', test.caja_ref(:'d0', :'c0'), '2 owner: exactly what the owner reads directly');
select test.eq(public.cocina_en_vivo() -> 'comandas', test.cocina_ref(:'d0'), '2 owner: the kitchen too');
select test.eq((select string_agg(right(e ->> 'id', 2), ' ' order by e ->> 'id') from jsonb_array_elements(public.cocina_en_vivo() -> 'comandas') e where e ->> 'id' like '59000000-%'),
               '0b 0c 13 15', '2 owner: the paid ticket of yesterday too (the owner reads every sale; the same rules as a direct read)');
reset role;
select test.login('accountant', 'aal2'); set role authenticated;
select test.eq(public.caja_en_vivo() -> 'pedidos', test.caja_ref(:'d0', :'c0'), '2 accountant: exactly what the accountant reads directly');
select test.eq(public.cocina_en_vivo() -> 'comandas', test.cocina_ref(:'d0'), '2 accountant: the kitchen too');
reset role;
select test.login('c0000000-0000-4000-8000-0000000000ff'); set role authenticated;   -- signed in, but no café account
select test.eq(public.caja_en_vivo() -> 'pedidos', '[]'::jsonb, '2 a login without a café account: an empty list');
reset role;

-- 3) the stamp: every change either screen shows, all in this one transaction (one now()) -------------------------------------
select test.login('cafe'); set role authenticated;
select test.eq(test.look('caja', 'start') || ' ' || test.look('cocina', 'start'), 'first first', '3 first look: full answers');
select test.eq(test.look('caja', 'nothing') || ' ' || test.look('cocina', 'nothing'), 'igual igual', '3 nothing changed: «igual» for both');
reset role;
-- each step: one change, then a look from each screen. 'changed' = a full answer with a new stamp; 'igual' = unchanged.
create temp table steps (n int, label text, sql text, caja text, cocina text);
insert into steps values
  (1, 'another device''s new order (Barra)',
      $$insert into public.orders (id, total_crc, payment_method, status, paid, source, station, needs_kitchen, pickup_number, accepted_at) values ('59000000-0000-4000-8000-000000000020', 2000, 'card', 'preparing', true, 'front', 'Barra', true, 34, now());
        insert into public.order_items (order_id, item_name, price_crc, qty) values ('59000000-0000-4000-8000-000000000020', 'Café', 2000, 1)$$, 'changed', 'changed'),
  (2, 'a line added to the open bill', $$insert into public.order_items (order_id, item_name, price_crc, qty) values ('59000000-0000-4000-8000-00000000000e', 'Postre', 3000, 1)$$, 'changed', 'igual'),
  (3, 'the bill''s total after it', $$update public.orders set total_crc = total_crc + 3000 where id = '59000000-0000-4000-8000-00000000000e'$$, 'changed', 'igual'),
  (4, 'a quantity changed', $$update public.order_items set qty = qty + 1 where order_id = '59000000-0000-4000-8000-00000000000e' and item_name = 'Postre'$$, 'changed', 'igual'),
  (5, 'a second round sent to the kitchen', $$update public.orders set kitchen_round = 2, kitchen_rev = kitchen_rev + 1 where id = '59000000-0000-4000-8000-00000000000b';
        insert into public.order_items (order_id, item_name, price_crc, qty, round) values ('59000000-0000-4000-8000-00000000000b', 'Ronda 2', 1000, 1, 2)$$, 'changed', 'changed'),
  (6, 'only the kitchen revision', $$update public.orders set kitchen_rev = kitchen_rev + 1 where id = '59000000-0000-4000-8000-00000000000b'$$, 'changed', 'changed'),
  (7, '«Listo» in the kitchen', $$update public.orders set status = 'ready', ready_at = now() where id = '59000000-0000-4000-8000-00000000000b'$$, 'changed', 'changed'),
  (8, 'a part of the bill paid', $$update public.orders set parts_crc = 4000 where id = '59000000-0000-4000-8000-00000000000e'$$, 'changed', 'igual'),
  (9, 'the bill charged', $$update public.orders set paid = true, paid_at = now() where id = '59000000-0000-4000-8000-00000000000e'$$, 'changed', 'igual'),
  (10, 'a ticket voided by a manager', $$update public.orders set voided_at = now(), void_reason = 'prueba' where id = '59000000-0000-4000-8000-00000000000c'$$, 'changed', 'changed'),
  (11, 'a ticket cancelled', $$update public.orders set status = 'cancelled' where id = '59000000-0000-4000-8000-000000000020'$$, 'changed', 'changed'),
  (12, 'a ticket delivered (done)', $$update public.orders set status = 'done', done_at = now() where id = '59000000-0000-4000-8000-00000000000b'$$, 'changed', 'changed'),
  (13, 'the guest''s name', $$update public.orders set guest_name = 'Mesa 7' where id = '59000000-0000-4000-8000-00000000000f'$$, 'changed', 'igual'),
  (14, 'a note for the kitchen', $$update public.orders set notes = 'sin cebolla' where id = '59000000-0000-4000-8000-000000000013'$$, 'changed', 'changed'),
  (15, 'the room order accepted', $$update public.orders set status = 'preparing', accepted_at = now() where id = '59000000-0000-4000-8000-00000000000a'$$, 'changed', 'changed'),
  (16, 'a room''s number', $$update public.rooms set number = 60 where id = '59000000-0000-4000-8000-000000000001'$$, 'changed', 'changed'),
  (17, 'a discount', $$update public.orders set discount_crc = 500, subtotal_crc = 7000 where id = '59000000-0000-4000-8000-00000000000f'$$, 'changed', 'igual'),
  (18, 'the station of a ticket', $$update public.orders set station = 'Terraza' where id = '59000000-0000-4000-8000-000000000013'$$, 'changed', 'changed'),
  (19, 'something neither screen shows (method, flags)', $$update public.orders set payment_method = 'sinpe', flags = '{prueba}' where id = '59000000-0000-4000-8000-00000000000f'$$, 'igual', 'igual'),
  (20, 'a ticket that no longer needs the kitchen', $$update public.orders set needs_kitchen = false where id = '59000000-0000-4000-8000-00000000000a'$$, 'changed', 'changed'),
  (21, 'a new room order', $$insert into public.orders (id, total_crc, payment_method, status, paid, source, room_id, needs_kitchen) values ('59000000-0000-4000-8000-000000000021', 3000, 'pending', 'new', false, 'room', '59000000-0000-4000-8000-000000000001', true)$$, 'changed', 'igual'),
  (22, 'two orders in the same statement', $$insert into public.orders (id, total_crc, payment_method, status, paid, source, station, needs_kitchen, accepted_at) values ('59000000-0000-4000-8000-000000000022', 1000, 'card', 'preparing', true, 'front', 'Caja', true, now()), ('59000000-0000-4000-8000-000000000023', 1000, 'card', 'preparing', true, 'front', 'Caja', true, now())$$, 'changed', 'changed'),
  (23, 'one of them deleted by the reset (as a test only)', $$delete from public.orders where id = '59000000-0000-4000-8000-000000000023'$$, 'changed', 'changed'),
  (24, 'the time a ticket was accepted (only the kitchen shows it)', $$update public.orders set accepted_at = now() - interval '1 second' where id = '59000000-0000-4000-8000-000000000022'$$, 'igual', 'changed'),
  (25, 'a line moved to another round (only the kitchen shows it)', $$update public.order_items set round = 2 where order_id = '59000000-0000-4000-8000-000000000013' and item_name = 'Línea 1'$$, 'igual', 'changed'),
  -- (the line already last: its place on the till stays; moving a line's place among the others changes the till too)
  (26, 'when a line was added (only the kitchen shows it)', $$update public.order_items set added_at = added_at + interval '1 microsecond' where order_id = '59000000-0000-4000-8000-000000000013' and item_name = 'Línea 1'$$, 'igual', 'changed'),
  (27, 'the order of an order''s lines', $$update public.order_items set added_at = added_at - interval '1 second' where order_id = '59000000-0000-4000-8000-000000000013' and item_name = 'Línea 1'$$, 'changed', 'changed');
create function test.step(k int) returns text language plpgsql as $$
declare s record; a text; b text;
begin
  select * into s from steps where n = k;
  execute s.sql;
  perform set_config('role', 'authenticated', true);
  a := test.look('caja', s.label); b := test.look('cocina', s.label);
  perform set_config('role', 'none', true);
  return test.eq(a || '/' || b, s.caja || '/' || s.cocina, '3 ' || k || ' ' || s.label || ': till ' || s.caja || ', kitchen ' || s.cocina)::text;
end $$;
select test.step(n) from steps order by n \g /dev/null
select test.eq((select count(distinct sello)::int from seen where screen = 'caja'), 1 + (select count(*)::int from steps where caja = 'changed'),
               '3 every change gave the till a stamp it never had before (none repeats)');
select test.eq((select count(distinct sello)::int from seen where screen = 'cocina'), 1 + (select count(*)::int from steps where cocina = 'changed'),
               '3 and the kitchen too');
select test.eq(now() = :'t0'::timestamptz, true, '3 all of it at one now(): changes inside the same second (microsecond) each changed the stamp');
-- a change undone before the next look: the screen shows what is there now, so «igual» is right (it never misses a state it
-- would have to show at that moment; today's read cannot see such a change either)
select sello as before_flip from seen where screen = 'caja' order by n desc limit 1 \gset
update public.orders set guest_name = 'Mesa 9' where id = '59000000-0000-4000-8000-00000000000f';
update public.orders set guest_name = 'Mesa 7' where id = '59000000-0000-4000-8000-00000000000f';
select test.login('cafe'); set role authenticated;
select test.eq(public.caja_en_vivo(:'before_flip') -> 'igual', 'true'::jsonb, '3 changed and changed back between two looks: «igual», the screen already shows it');
reset role;

-- 4) the quiet setting travels in every answer; the 1000-row cap ---------------------------------------------------------------
insert into public.settings (key, value, updated_by) values ('consultas_quieto', '"on"', 'prueba 590');
select test.login('cafe'); set role authenticated;
select test.eq(public.caja_en_vivo(public.caja_en_vivo() ->> 'sello') - 'abierto' - 'abre_en' - 'xmax' - 'nxip', '{"igual": true, "quieto": true}'::jsonb, '4 quiet on: «igual» says so');
select test.eq(public.cocina_en_vivo() -> 'quieto', 'true'::jsonb, '4 quiet on: the full kitchen answer says so');
reset role;
update public.settings set value = '"off"' where key = 'consultas_quieto';
insert into public.orders (total_crc, payment_method, status, paid, source, station, guest_name)
select 1000, 'pending', 'done', false, 'front', 'Barra', 'Cuenta ' || g from generate_series(1, 1005) g;
select test.login('cafe'); set role authenticated;
select test.eq(jsonb_array_length(public.caja_en_vivo() -> 'pedidos'), 1000, '4 at most 1000 rows, like PostgREST (db-max-rows)');
select test.eq(public.caja_en_vivo() -> 'pedidos', test.caja_ref(:'d0', :'c0'), '4 and the same 1000 as the page''s own read');
reset role;


-- 5) open or not ------------------------------------------------------------------------------------------------------------
-- the café's published hours (spec 460 compares them with index.html and menu.html)
select test.eq((select row(abre, cierra, margen_min)::text from public.consultas_horario_cafe()), '(06:00:00,19:00:00,30)', '5 the café''s hours: 06:00 to 19:00, half an hour each side');
create function test.h(hora text) returns text language sql stable as $$
  select (public.consultas_horario(('2026-12-09 ' || hora || ' America/Costa_Rica')::timestamptz))::text $$;
update public.app_settings set room_orders_enabled = false where id = 1;
select test.eq(test.h('05:29:59'), '{"abierto": false, "abre_en": 1}', '5 room ordering off: 05:29:59 closed, open in 1 s');
select test.eq(test.h('05:30'), '{"abierto": true}', '5 05:30 open (06:00 less the margin)');
select test.eq(test.h('12:00'), '{"abierto": true}', '5 midday open');
select test.eq(test.h('19:29:59'), '{"abierto": true}', '5 19:29:59 still open (19:00 and the margin)');
select test.eq(test.h('19:30'), '{"abierto": false, "abre_en": 36000}', '5 19:30 closed, open in 10 hours (05:30)');
select test.eq(test.h('00:00'), '{"abierto": false, "abre_en": 19800}', '5 midnight: open in 5 h 30');
select test.eq(test.h('23:59:59.5'), '{"abierto": false, "abre_en": 19801}', '5 just before midnight: whole seconds, rounded up');
-- the room-ordering window the owner sets in the Gestor (admin.html), while room ordering is on
update public.app_settings set room_orders_enabled = true, room_open = '07:00', room_close = '21:00' where id = 1;
select test.eq(test.h('20:15'), '{"abierto": true}', '5 room ordering 07:00-21:00: 20:15 open (a guest''s order is accepted then)');
select test.eq(public.consultas_horario('2026-12-10 02:15:00+00'), '{"abierto": true}'::jsonb, '5 the same moment written in UTC (02:15 UTC = 20:15 in Costa Rica)');
select test.eq(test.h('21:29'), '{"abierto": true}', '5 21:29 open (21:00 and the margin)');
select test.eq(test.h('21:30'), '{"abierto": false, "abre_en": 28800}', '5 21:30 closed, open in 8 hours (05:30)');
update public.app_settings set room_orders_enabled = false where id = 1;
select test.eq(test.h('20:15'), '{"abierto": false, "abre_en": 33300}', '5 the same window with room ordering off: 20:15 closed');
update public.app_settings set room_orders_enabled = true, room_open = '04:00', room_close = '05:00' where id = 1;
select test.eq(test.h('03:29'), '{"abierto": false, "abre_en": 60}', '5 an early room window (04:00): 03:29 closed, open in a minute');
select test.eq(test.h('03:30') || ' ' || test.h('05:15'), '{"abierto": true} {"abierto": true}', '5 open from 03:30, and on into the café''s hours');
update public.app_settings set room_open = '22:00', room_close = '02:00' where id = 1;
select test.eq(test.h('23:00'), '{"abierto": false, "abre_en": 23400}', '5 a window past midnight never opens (as _room_is_open): 23:00 closed');
update public.app_settings set room_open = '00:00', room_close = '23:59' where id = 1;
select test.eq(test.h('03:00') || ' ' || test.h('23:59:59'), '{"abierto": true} {"abierto": true}', '5 room ordering all day: always open');
-- every answer carries the verdict of the moment, under each login
select test.login('cafe'); set role authenticated;
select test.eq(public.caja_en_vivo() -> 'abierto', 'true'::jsonb, '5 the till''s answer: open (room ordering all day)');
select test.eq(public.cocina_en_vivo(public.cocina_en_vivo() ->> 'sello') -> 'abierto', 'true'::jsonb, '5 the kitchen''s «igual» too');
reset role;
create or replace function public.consultas_horario_cafe(out abre time, out cierra time, out margen_min integer)
  language sql stable set search_path = public, pg_temp as $$ select time '00:00', time '00:00', 0 $$;   -- (rolled back) no café hours
update public.app_settings set room_orders_enabled = false where id = 1;
select test.login('accountant', 'aal2'); set role authenticated;
select test.eq(public.caja_en_vivo() - 'sello' - 'pedidos' - 'xmax' - 'nxip', '{"quieto": false, "abre_en": null, "abierto": false}'::jsonb, '5 no window at all: closed, never opening (the accountant''s login too)');
reset role;
select test.login('owner', 'aal2'); set role authenticated;
select test.eq(public.consultas_horario('2026-12-09 12:00 America/Costa_Rica'), '{"abre_en": null, "abierto": false}'::jsonb, '5 the owner''s login runs it');
reset role;

-- 6) (integration review 2026-12-09) version 5's own off switch, consultas_en_vivo: on as it ships; «off» makes both reads
--    answer an error on purpose (the pages read as before in the same look: spec 460 13), with nothing reverted: the
--    ledger, the index and every later migration stay as they are; «on» again: they answer again ----------------------------
select test.eq((select kind || ' ' || choices::text || ' ' || default_value::text || ' ' || coalesce(guard, '-') from canopy.setting_defs where key = 'consultas_en_vivo'),
               'choice {on,off} "on" -', '6 consultas_en_vivo exists, on by default, no confirmation needed (it is not a regulated rule)');
select test.eq(public.setting('consultas_en_vivo'), '"on"'::jsonb, '6 and nobody has turned it off');
insert into public.settings (key, value, updated_by) values ('consultas_en_vivo', '"off"', 'prueba 590');
select test.login('cafe'); set role authenticated;
select test.throws($$select public.caja_en_vivo()$$, 'consultas_en_vivo: apagada por el dueño', '6 off: the till''s read answers an error on purpose');
select test.throws($$select public.cocina_en_vivo()$$, 'consultas_en_vivo: apagada por el dueño', '6 off: the kitchen''s too');
select test.throws($$select public.caja_en_vivo(md5('x'))$$, 'consultas_en_vivo: apagada por el dueño', '6 off: also with a stamp (never «igual»)');
select test.eq(jsonb_typeof(public.consultas_horario()), 'object', '6 off: the hours still answer (nothing of 0045 is removed)');
reset role;
select test.eq((select string_agg(version::text, ',' order by version) from canopy.migrations where version in (45, 46))
               || ' ' || (to_regclass('public.orders_en_vivo_idx') is not null)::text
               || ' ' || (select count(*)::int from pg_proc where proname in ('caja_en_vivo', 'cocina_en_vivo', 'reloj_marcar')),
               '45,46 true 3', '6 off reverts nothing: 0045 and 0046 stay in the ledger, the index and the functions stay (version 6 untouched)');
update public.settings set value = '"on"' where key = 'consultas_en_vivo';
select test.login('cafe'); set role authenticated;
select test.eq(public.caja_en_vivo() ? 'pedidos' and public.cocina_en_vivo() ? 'comandas', true, '6 on again: both read again');
reset role;
-- 7) (integration review 2026-12-09) nxip: with the same xmax, the transactions still in progress at the read. A later
--    read never has more (no transaction below xmax can start after it), so the till tells the older of two lists with
--    the same xmax (the two-connection case: tests/sql/concurrency-consultas.sh 6)
select test.login('cafe'); set role authenticated;
select test.eq((public.caja_en_vivo() ->> 'nxip')::int = (select count(*)::int from pg_snapshot_xip(pg_current_snapshot()))
               and (public.cocina_en_vivo(public.cocina_en_vivo() ->> 'sello') ->> 'nxip')::int = (select count(*)::int from pg_snapshot_xip(pg_current_snapshot())), true,
               '7 nxip: the snapshot''s own in-progress count, in the full answer and in «igual»');
reset role;

select test.done();
rollback;
