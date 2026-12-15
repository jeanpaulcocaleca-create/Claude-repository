-- The recovery report after a service interruption (supabase/tools/recuperacion-interrupcion.sql), the owner's read-only
-- tool for the SQL Editor: one row, one cell «recuperacion», JSON text with eight sections in a fixed order (info, a_corte,
-- b_ventas, c_duplicados, d_contabilidad, e_reloj_de_marcas, f_operacion_pendiente, g_respaldos_de_la_base). The file runs
-- as shipped: its first statement makes the paste a read-only transaction. The scenario, all of it relative to now():
--   5 days ago  a normal day: two sales, its register closed that evening and posted to the ledger
--   4 days ago  the outage day: two sales accepted in real time (the last one received at 14:38:12), Ana's shift and the
--               register left open; then nothing for days (a silence of more than 18 hours)
--   3 days ago  the nightly backup fails (the one of the night before was good)
--   now         the service is back: the till «Barra» uploads the two sales it had kept (one of the outage day, one of the
--               day after, which has no register); Ana closes the register of the outage day, which posts that day to
--               the ledger; then the till «Terraza» uploads one more sale of the outage day
-- and, before all that, an outage like the one of Tuesday 24 November 2026 (on that date while it is 16 to 44 days ago):
-- a sale accepted at 14:38:12, one the till «Barra» kept from 15:10 and uploaded the next morning at 10:00, and a normal
-- sale at 11:00. The report ships looking 45 days back (it sees 24 November until Friday 8 January 2027); it runs here
-- as shipped and once more with its first ▶ line set back to 14, the number it had before: that run no longer shows
-- 24 November's sales.
-- Sales the server accepted when they were rung are written by hand (the triggers would stamp them as received now, and
-- so as late); what comes back after the outage goes through the café's own functions, so the server stamps it as in
-- production (late_sync, after_close, the close and its ledger entry). Test PINs only (the seed's).
begin;
-- Costa Rica time, whatever the session's time zone: the instant of "k days ago at hh:mm:ss" in Costa Rica
create function pg_temp.cr(k int, t text) returns timestamptz language sql stable as $$
  select (((now() at time zone 'America/Costa_Rica')::date - k) + t::time)::timestamp at time zone 'America/Costa_Rica'
$$;
create function pg_temp.day(k int) returns date language sql stable as $$
  select (now() at time zone 'America/Costa_Rica')::date - k
$$;
select to_char(now() at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') as now_cr \gset
-- a sale accepted when it was rung, every column by hand; received two seconds later
create function pg_temp.sale(n int, k int, t text, station text, method text, item text, price int) returns void language sql as $$
  insert into public.orders (id, created_at, rung_at, paid_at, business_date, received_at, total_crc, payment_method, paid, status, source, station, flags)
    values (('530000' || lpad(n::text, 2, '0') || '-0000-4000-8000-000000000530')::uuid, pg_temp.cr(k, t), pg_temp.cr(k, t), pg_temp.cr(k, t), pg_temp.day(k),
            pg_temp.cr(k, t) + interval '2 seconds', price, method, true, 'done', 'front', station, '{}');
  insert into public.order_items (order_id, item_name, price_crc, qty, added_at)
    values (('530000' || lpad(n::text, 2, '0') || '-0000-4000-8000-000000000530')::uuid, item, price, 1, pg_temp.cr(k, t));
$$;
-- a sale received at another time than when it was rung, with the flags the server gave it then
create function pg_temp.sale_received(n int, k int, t text, station text, method text, item text, price int, rk int, rt text, flags text[]) returns void language sql as $$
  insert into public.orders (id, created_at, rung_at, paid_at, business_date, received_at, total_crc, payment_method, paid, status, source, station, flags)
    values (('530000' || lpad(n::text, 2, '0') || '-0000-4000-8000-000000000530')::uuid, pg_temp.cr(k, t), pg_temp.cr(k, t), pg_temp.cr(k, t), pg_temp.day(k),
            pg_temp.cr(rk, rt), price, method, true, 'done', 'front', station, flags);
  insert into public.order_items (order_id, item_name, price_crc, qty, added_at)
    values (('530000' || lpad(n::text, 2, '0') || '-0000-4000-8000-000000000530')::uuid, item, price, 1, pg_temp.cr(k, t));
$$;
-- 24 November 2026 as «k days ago» in Costa Rica, kept between 16 and 44: always before the 14-day run's first day and
-- inside the 45 days (on that very date until Thursday 7 January 2027)
select least(greatest((now() at time zone 'America/Costa_Rica')::date - date '2026-11-24', 16), 44) as k24 \gset
select :k24 - 1 as k24b \gset
-- a sale kept on a device: rung then, sent now with its original time through the function the Caja uses
create function pg_temp.kept_sale(n int, k int, t text, station text, method text, item text, price int) returns text language sql as $$
  select public.pos_record_sale(jsonb_build_object('id', '530000' || lpad(n::text, 2, '0') || '-0000-4000-8000-000000000530', 'created_at', pg_temp.cr(k, t),
           'payment_method', method, 'station', station, 'total_crc', price,
           'items', jsonb_build_array(jsonb_build_object('item_name', item, 'price_crc', price, 'qty', 1)))) ->> 'ok'
$$;
-- rows and md5 of every table of the café (public, canopy, acct). Rows are read as JSON, which prints a time the same
-- way whatever DateStyle is (the report sets its own for its transaction)
create function pg_temp.fingerprints() returns jsonb language plpgsql stable as $$
declare r record; v text; res jsonb := '{}';
begin
  for r in select n.nspname, c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
            where c.relkind in ('r', 'p') and n.nspname in ('public', 'canopy', 'acct') order by 1, 2 loop
    execute format('select count(*) || '':'' || md5(coalesce(string_agg(to_jsonb(x)::text, E''\n'' order by to_jsonb(x)::text), '''')) from %I.%I x',
                   r.nspname, r.relname) into v;
    res := res || jsonb_build_object(r.nspname || '.' || r.relname, v);
  end loop;
  return res;
end $$;
-- the text as JSON, or null when it is not JSON (so a broken cell fails its assertions instead of stopping the file)
create function pg_temp.json_or_null(t text) returns json language plpgsql immutable as $$
begin
  return t::json;
exception when others then
  return null;
end $$;
-- tries a write and says how the database answered: SQLSTATE and message, or «no error»
create function pg_temp.attempt(sql text) returns text language plpgsql as $$
begin
  execute sql;
  return 'no error';
exception when others then
  return sqlstate || ' ' || sqlerrm;
end $$;

-- the report reads today and the 45 days before (14 in the second run), and looks for the silence in the last 45 days:
-- nothing else is there
select test.eq((select count(*) from public.orders) || ' ' || (select count(*) from public.time_entries) || ' ' || (select count(*) from public.register_days)
               || ' ' || (select count(*) from canopy.backup_runs) || ' ' || (select count(*) from acct.entries), '0 0 0 0 0',
               'precondition: no sales, shifts, register days, backup runs or ledger entries besides this file''s');
-- what the build itself wrote (menu, approvals log) counts as changes the server accepted: fine before the outage, in
-- the middle of it or after it, but in the 18 hours after its start it would be taken for the outage's start
select test.eq((select count(*)::int from canopy.migrations
                 where applied_at > pg_temp.cr(4, '14:38:12') and applied_at <= pg_temp.cr(4, '14:38:12') + interval '18 hours'), 0,
               'precondition: this database was not built in the 18 hours after the scenario''s outage starts (tests/run-sql.sh builds it now)');

-- 1) before and during the outage, as the server left it then -------------------------------------------------------
set local session_replication_role = replica;      -- no trigger: these sales were received when they were rung (350 does the same)
-- the outage like 24 November's: its last sale accepted, the one kept on the till, uploaded the next morning (late_sync, as
-- the server flags it), and the first normal sale after it
select pg_temp.sale(21, :k24, '14:38:10', 'Terraza', 'card', 'Mocha', 2400);
select pg_temp.sale_received(22, :k24, '15:10:00', 'Barra', 'cash_crc', 'Espresso', 1300, :k24b, '10:00:00', '{late_sync}');
select pg_temp.sale(23, :k24b, '11:00:00', 'Barra', 'sinpe', 'Latte', 2200);
select pg_temp.sale(1, 5, '09:15:00', 'Barra', 'cash_crc', 'Americano', 1500);
select pg_temp.sale(2, 5, '11:40:00', 'Barra', 'card', 'Latte', 2200);
select pg_temp.sale(3, 4, '07:10:00', 'Barra', 'cash_crc', 'Americano', 1500);
select pg_temp.sale(4, 4, '14:38:10', 'Terraza', 'card', 'Mocha', 2400);          -- received 14:38:12: the last change the server accepted
set local session_replication_role = origin;
insert into public.register_days (business_date, opened_at, opened_by_name, float_crc, closed_at, closed_by_name, orders_count, sales_total_crc) values
  (pg_temp.day(5), pg_temp.cr(5, '06:00'), 'Ana', 40000, pg_temp.cr(5, '18:30'), 'Ana', 2, 3700),
  (pg_temp.day(4), pg_temp.cr(4, '06:00'), 'Ana', 40000, null, null, null, null);
insert into public.time_entries (staff_id, clock_in, clock_out, created_at) values
  (test.staff('ana'), pg_temp.cr(5, '05:50'), pg_temp.cr(5, '14:00'), pg_temp.cr(5, '05:50')),
  (test.staff('ana'), pg_temp.cr(4, '05:50'), null, pg_temp.cr(4, '05:50'));     -- nobody could clock out
insert into canopy.backup_runs (source, status, started_at, finished_at, size_bytes, file_name, restore_test, row_counts, detail) values
  ('cloud', 'ok', pg_temp.cr(4, '02:05'), pg_temp.cr(4, '02:10'), 2621440, 'respaldo-prueba-530.tar.age', 'passed', '{}', null),
  ('cloud', 'failed', pg_temp.cr(3, '02:05'), pg_temp.cr(3, '02:12'), null, null, 'skipped', null, 'falló en: copiar la base (prueba 530)');
select test.eq(acct.post_day(pg_temp.day(5), 'cierre de caja') ->> 'posted', 'true', 'fixture: the normal day is in the ledger with both its sales');
select test.eq((acct.post_day(pg_temp.day(:k24), 'asentado después') ->> 'posted') || ' ' || (acct.post_day(pg_temp.day(:k24b), 'asentado después') ->> 'posted'),
               'true true', 'fixture: the two days of the outage like 24 November''s are in the ledger, all their sales');

-- 2) the service is back, now ----------------------------------------------------------------------------------------
insert into public.settings (key, value) values ('ledger_auto_post', 'true') on conflict (key) do update set value = excluded.value;
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.kept_sale(11, 4, '15:10:00', 'Barra', 'cash_crc', 'Espresso', 1300), 'true', 'fixture: Barra uploads a sale of the outage day');
select test.eq(pg_temp.kept_sale(12, 3, '10:00:00', 'Barra', 'sinpe', 'Latte', 2200), 'true', 'fixture: and one of the day after');
select test.eq(public.register_close(test.staff('ana'), '4826', 2400, 42800, null) ->> 'ok', 'true', 'fixture: Ana closes the register of the outage day');
select test.eq(pg_temp.kept_sale(13, 4, '15:20:00', 'Terraza', 'card', 'Cappuccino', 2000), 'true', 'fixture: Terraza uploads a sale of the day just closed');
reset role;
select test.eq((select string_agg(left(id::text, 8) || ' ' || array_to_string(flags, '+'), ', ' order by id) from public.orders where received_at >= now()),
               '53000011 late_sync, 53000012 late_sync, 53000013 late_sync+after_close', 'fixture: the server itself flagged the three kept sales');
select test.eq((select orders_count || ' ' || sales_total_crc || ' ' || (closed_at = now()) from public.register_days where business_date = pg_temp.day(4)),
               '3 5200 true', 'fixture: the close stored the three sales the outage day had then');
select test.eq((select count(*)::int from acct.entries where source = 'day' and source_key like 'day:' || pg_temp.day(4) || ':%'), 1,
               'fixture: and posted that day to the ledger');

-- 3) the file as shipped, in a savepoint: its «set transaction read only» makes the savepoint's transaction read only, and
--    rolling back to the savepoint gives this test its own transaction back. Inside it nothing can be noted in
--    test.results, so what is seen there goes to psql variables: the fingerprints before and after the report (taken
--    inside the savepoint: after the rollback a write would no longer show), and how the database answers a write.
--    The cell is told from its header and from any other row by separators no JSON text can hold (the control
--    characters 30 and 31), not by psql's translated «(1 row)»; QUIET keeps the report's SET lines out of the output
--    also when this file is run without -q
\set QUIET on
\set out_file `mktemp`
\pset format unaligned
\pset tuples_only off
\pset footer off
\pset recordsep '\036'
\pset fieldsep '\037'
savepoint report;
set local timezone = 'Asia/Tokyo';       -- a session far from Costa Rica's time that writes its dates another way: the
set local datestyle = 'German, DMY';     -- report gives Costa Rica times as YYYY-MM-DD all the same
select pg_temp.fingerprints() as before \gset
select coalesce(sum(n_tup_ins + n_tup_upd + n_tup_del), 0) as writes_before from pg_stat_xact_all_tables \gset
\o :out_file
\ir ../../supabase/tools/recuperacion-interrupcion.sql
\o
select pg_temp.fingerprints() as after \gset
select coalesce(sum(n_tup_ins + n_tup_upd + n_tup_del), 0) as writes_after from pg_stat_xact_all_tables \gset
-- still inside the report's transaction: the database refuses any write, also the one that would correct the ledger
select current_setting('transaction_read_only') as read_only_after \gset
select pg_temp.attempt($$insert into public.audit_log (action, summary) values ('prueba_530', 'no debe guardarse')$$) as try_insert \gset
select pg_temp.attempt($$update public.orders set total_crc = 0$$) as try_update \gset
select pg_temp.attempt($$delete from public.time_entries$$) as try_delete \gset
select pg_temp.attempt(format('select acct.post_day(%L, %L)', pg_temp.day(4), 'prueba 530')) as try_post \gset
rollback to savepoint report;
\set out `cat :'out_file'`
\set out_removed `rm -f :'out_file'`
-- the same file with its first ▶ line set back to 14 days (the number it shipped with before): a copy made with sed, which
-- must differ from the shipped file in that one line, run the same way
\set f14 `mktemp`
\set f14_made `cd "$(git rev-parse --show-toplevel)" && sed 's/^  select 45         as dias,/  select 14         as dias,/' supabase/tools/recuperacion-interrupcion.sql > :'f14' && diff supabase/tools/recuperacion-interrupcion.sql :'f14' | grep -c '^[<>]'`
\set out14_file `mktemp`
savepoint report14;
\o :out14_file
\i :f14
\o
rollback to savepoint report14;
\set out14 `cat :'out14_file'`
\set out14_removed `rm -f :'out14_file' :'f14'`
\pset format aligned
\pset footer on
\pset recordsep '\n'
\pset fieldsep '|'
select test.eq(:'f14_made'::text, '2', 'the 14-day copy differs from the shipped file in its first ▶ line only (one line out, one in)');

-- each run: one row, one column, valid JSON, the eight sections in order (run 45 = the file as shipped, run 14 = the copy)
create temp table t530 as
select r.run, p[1] as header, array_length(p, 1) - 1 as n_rows, p[2] as cell, pg_temp.json_or_null(p[2]) as js, pg_temp.json_or_null(p[2])::jsonb as j
  from (values (45, :'out'), (14, :'out14')) r(run, o) cross join lateral (select string_to_array(r.o, chr(30)) as p) s;
select test.eq((select string_agg(run || ' ' || header, ', ' order by run) from t530), '14 recuperacion, 45 recuperacion', 'each run: one column, named recuperacion');
select test.eq((select string_agg(run || ' ' || n_rows, ', ' order by run) from t530), '14 1, 45 1', 'each run: one row');
select test.ok((select bool_and(js is not null) and count(*) = 2 from t530), 'each run: the cell is valid JSON');
select test.eq((select string_agg(run || ': ' || ks, ' | ' order by run)
                  from (select run, (select string_agg(k, ' ' order by n) from json_object_keys(js) with ordinality x(k, n)) as ks from t530) q),
               '14: info a_corte b_ventas c_duplicados d_contabilidad e_reloj_de_marcas f_operacion_pendiente g_respaldos_de_la_base | '
               || '45: info a_corte b_ventas c_duplicados d_contabilidad e_reloj_de_marcas f_operacion_pendiente g_respaldos_de_la_base',
               'each run: the eight sections, in this order');
select test.ok((select bool_and(jsonb_typeof(v) = 'object' and v <> '{}') from t530, jsonb_each(j) e(k, v)), 'every section of each run is an object with something in it');
-- a value of a run's cell as text, and a list of it one item per line
create function pg_temp.val(r int, variadic path text[]) returns text language sql stable as $$ select j #>> path from t530 where run = r $$;
create function pg_temp.items(r int, variadic path text[]) returns text language sql stable as $$
  select string_agg(x, E'\n' order by n) from t530, jsonb_array_elements_text(j #> path) with ordinality e(x, n) where run = r
$$;

-- info
select test.eq(pg_temp.val(45, 'info', 'solo_lectura') || ' ' || pg_temp.val(14, 'info', 'solo_lectura'), 'on on',
               'info: solo_lectura is "on" in both runs (the report ran in a read-only transaction)');
select test.eq(pg_temp.val(45, 'info', 'informe'), 'Canopy OS · recuperación tras una interrupción · solo lectura · v3', 'info: the report says it is version v3');
select test.eq(pg_temp.val(45, 'info', 'dias'), pg_temp.day(45) || ' a ' || pg_temp.day(0),
               'info: as shipped it covers today and the 45 days before, in Costa Rica days');
select test.eq(pg_temp.val(14, 'info', 'dias'), pg_temp.day(14) || ' a ' || pg_temp.day(0), 'info: the copy set to 14 covers today and the 14 days before');
select test.eq(date '2026-11-24' + 45 || ' ' || to_char(date '2026-11-24' + 45, 'ID'), '2027-01-08 5',
               'info: 45 days back reach 24 November 2026 until Friday 8 January 2027 (what the file''s comment says)');

-- a_corte: the silence is found by itself, from the last sale accepted to the first one a device could not upload
select test.eq(pg_temp.val(45, 'a_corte', 'hubo_corte') || ' · ' || pg_temp.val(45, 'a_corte', 'ultimo_cambio_aceptado') || ' · '
               || pg_temp.val(45, 'a_corte', 'primera_venta_que_ya_no_subio'),
               'true · ' || pg_temp.day(4) || ' 14:38:12 · ' || pg_temp.day(4) || ' 15:10:00',
               'a_corte: the outage starts after the last sale accepted, and by the first sale a device had to keep');
select test.ok(pg_temp.val(45, 'a_corte', 'como_se_hallo') ~ '^buscado solo: .*ventas que subieron después',
               'a_corte: found by itself, as the silence with sales rung inside it that were uploaded afterwards (the one with the most)',
               'got ' || coalesce(pg_temp.val(45, 'a_corte', 'como_se_hallo'), 'null'));
select test.eq(pg_temp.items(45, 'a_corte', 'ventas_que_quedaron_en_los_aparatos'),
               'Barra: 2 ventas (₡3500) · marcadas entre ' || pg_temp.day(4) || ' 15:10 y ' || pg_temp.day(3) || ' 10:00 · llegaron al servidor entre '
               || :'now_cr' || ' y ' || :'now_cr' || E'\n'
               || 'Terraza: 1 venta (₡2000) · marcadas entre ' || pg_temp.day(4) || ' 15:20 y ' || pg_temp.day(4) || ' 15:20 · llegaron al servidor entre '
               || :'now_cr' || ' y ' || :'now_cr',
               'a_corte: what each till had kept, when it was rung and when it arrived');
select test.eq((select j -> 'a_corte' from t530 where run = 14) - 'todos_los_silencios_de_mas_de_18_horas',
               (select j -> 'a_corte' from t530 where run = 45) - 'todos_los_silencios_de_mas_de_18_horas',
               'a_corte: the same outage in both runs (it is always looked for in the last 45 days)');
-- the outage like 24 November's: among the silences of the shipped run, with its kept sale; past the 14-day copy's days
select test.eq(pg_temp.val(45, 'a_corte', 'todos_los_silencios_de_mas_de_18_horas', '0'),
               'de ' || pg_temp.day(:k24) || ' 14:38 a ' || pg_temp.day(:k24b) || ' 10:00 · 19.4 horas · 1 ventas marcadas dentro que subieron después',
               'a_corte (45 days): the first silence listed is the outage like 24 November''s, with its kept sale');
select test.ok(coalesce(pg_temp.items(14, 'a_corte', 'todos_los_silencios_de_mas_de_18_horas'), '') !~ ('(^|\n)de ' || pg_temp.day(:k24) || ' '),
               'a_corte (14 days): the outage like 24 November''s, over before the first of those days, is not listed',
               'got ' || coalesce(pg_temp.items(14, 'a_corte', 'todos_los_silencios_de_mas_de_18_horas'), 'null'));

-- b_ventas: the late sales are listed among those that arrived from a device, by the time they were rung (the receipt
-- numbers, which come from a sequence, and the hours each one waited are taken out)
select test.eq(regexp_replace(regexp_replace(pg_temp.items(14, 'b_ventas', 'guardadas_lista'), 'recibo [0-9]+ · ', '', 'g'),
                              ' \([0-9.]+ h después\)', '', 'g'),
               'marcada ' || pg_temp.day(4) || ' 15:10 · llegó ' || :'now_cr' || ' · ₡1300 efectivo · Barra · 1× Espresso · late_sync · id 53000011' || E'\n'
               || 'marcada ' || pg_temp.day(4) || ' 15:20 · llegó ' || :'now_cr'
               || ' · ₡2000 tarjeta · Terraza · 1× Cappuccino · late_sync, after_close · id 53000013' || E'\n'
               || 'marcada ' || pg_temp.day(3) || ' 10:00 · llegó ' || :'now_cr' || ' · ₡2200 SINPE · Barra · 1× Latte · late_sync · id 53000012',
               'b_ventas (14 days): the three late sales are listed as kept on a device, the one that came after its day''s close flagged after_close');
select test.eq((select string_agg((regexp_match(x, '^recibo ([0-9]+) · '))[1], ' ' order by n)
                  from t530, jsonb_array_elements_text(j #> '{b_ventas,guardadas_lista}') with ordinality e(x, n) where run = 14),
               (select string_agg(receipt_no::text, ' ' order by rung_at, id) from public.orders where received_at >= now()),
               'b_ventas: each with the receipt number the server gave it');
select test.eq(pg_temp.val(14, 'b_ventas', 'llegaron_mas_de_12_horas_tarde') || ' · ' || pg_temp.val(14, 'b_ventas', 'estuvieron_guardadas_en_un_aparato'),
               '3 · 3 ventas · ₡5500 (las de más de 12 horas, más las marcadas durante el corte que subieron después)', 'b_ventas (14 days): counted and added up');
-- as shipped (45 days): the sale kept from the outage like 24 November's comes first, then the same three
select test.eq(regexp_replace(regexp_replace(pg_temp.items(45, 'b_ventas', 'guardadas_lista'), 'recibo [0-9]+ · ', '', 'g'),
                              ' \([0-9.]+ h después\)', '', 'g'),
               'recibo — · marcada ' || pg_temp.day(:k24) || ' 15:10 · llegó ' || pg_temp.day(:k24b) || ' 10:00 · ₡1300 efectivo · Barra · 1× Espresso · late_sync · id 53000022' || E'\n'
               || regexp_replace(regexp_replace(pg_temp.items(14, 'b_ventas', 'guardadas_lista'), 'recibo [0-9]+ · ', '', 'g'), ' \([0-9.]+ h después\)', '', 'g'),
               'b_ventas (45 days): the sale kept from the outage like 24 November''s is listed first, then the three of today''s outage');
select test.eq(pg_temp.val(45, 'b_ventas', 'llegaron_mas_de_12_horas_tarde') || ' · ' || pg_temp.val(45, 'b_ventas', 'estuvieron_guardadas_en_un_aparato'),
               '4 · 4 ventas · ₡6800 (las de más de 12 horas, más las marcadas durante el corte que subieron después)', 'b_ventas (45 days): counted and added up');
select test.eq((select regexp_replace(x, '^([0-9-]+) [^ ]+ · ', '\1 · ') from t530, jsonb_array_elements_text(j #> '{b_ventas,por_dia}') x
                 where run = 45 and x like pg_temp.day(:k24) || ' %'),
               pg_temp.day(:k24) || ' · SIN CAJA · 2 cobros ₡3700 (efectivo 1300, tarjeta 2400) · tarde 1 (₡1300)',
               'b_ventas (45 days): 24 November''s line, with its sale kept on the till');
select test.eq((select string_agg(left(x, 10), ' ' order by n) from t530, jsonb_array_elements_text(j #> '{b_ventas,por_dia}') with ordinality e(x, n)
                 where run = 14 and n = 1) || ' · ' || (select count(*) from t530, jsonb_array_elements_text(j #> '{b_ventas,por_dia}') x
                 where run = 14 and x like pg_temp.day(:k24) || ' %'),
               pg_temp.day(14) || ' · 0', 'b_ventas (14 days): the list of days starts 14 days ago, without 24 November''s');
-- the line of the outage day, without its weekday
select test.eq((select regexp_replace(x, '^([0-9-]+) [^ ]+ · ', '\1 · ') from t530, jsonb_array_elements_text(j #> '{b_ventas,por_dia}') x
                 where run = 45 and x like pg_temp.day(4) || ' %'),
               pg_temp.day(4) || ' · caja cerrada el ' || :'now_cr' || ' · 4 cobros ₡7200 (efectivo 2800, tarjeta 4400) · tarde 2 (₡3300)'
               || ' · después del cierre 1 (₡2000) · el cierre guardó 3 cobros ₡5200 (DIFERENCIA con lo de ahora: ₡2000)',
               'b_ventas: the outage day has one sale more than its close stored');

-- d_contabilidad: the day closed and posted before its last sale arrived is short by exactly that sale
select test.eq((select jsonb_array_length(j #> '{d_contabilidad,asentados_que_cambiaron_despues}') from t530 where run = 45), 1,
               'd_contabilidad: one posted day is short (the normal day, posted with all its sales, is not listed)');
select test.eq(pg_temp.val(45, 'd_contabilidad', 'asentados_que_cambiaron_despues', '0', 'dia'),
               pg_temp.day(4) || ' · 1 asiento, el último a las ' || :'now_cr' || ' · NINGUNA pantalla lo vuelve a asentar (no está entre los pendientes)',
               'd_contabilidad: it is the outage day, and no screen will post it again');
select test.eq(pg_temp.items(45, 'd_contabilidad', 'asentados_que_cambiaron_despues', '0', 'falta'),
               (select string_agg(acct.map(k) || ' ' || (select name from acct.accounts where code = acct.map(k)) || ': ' || amounts, E'\n' order by acct.map(k))
                  from (values ('pay_card', 'asentado 2400 · debería 4400 · falta 2000'), ('iva_out', 'asentado -599 · debería -829 · falta -230'),
                               ('revenue', 'asentado -4601 · debería -6371 · falta -1770')) v(k, amounts)),
               'd_contabilidad: what is missing is the ₡2000 card sale: the card account, its IVA and its revenue');
select test.eq(pg_temp.items(14, 'd_contabilidad', 'por_asentar'), pg_temp.day(3) || ' · SIN CAJA · Contabilidad lo lista como pendiente',
               'd_contabilidad (14 days): the day after, with a late sale and no register, is still to be posted');

-- e_reloj_de_marcas: the shift left open
select test.eq(regexp_replace(pg_temp.items(45, 'e_reloj_de_marcas', 'abiertos_ahora'), 'hace [0-9.]+ h', 'hace H h'),
               'Ana · entrada ' || pg_temp.day(4) || ' 05:50 · abierto hace H h · DESDE ANTES DEL CORTE',
               'e_reloj_de_marcas: the shift left open, from before the outage');

-- g_respaldos_de_la_base: the failed run and the good one
select test.eq(pg_temp.items(45, 'g_respaldos_de_la_base', 'corridas'),
               pg_temp.day(3) || ' 02:12 · FALLÓ · cloud · restauración skipped · falló en: copiar la base (prueba 530)' || E'\n'
               || pg_temp.day(4) || ' 02:10 · bien · cloud · restauración passed · 2.50 MB · respaldo-prueba-530.tar.age',
               'g_respaldos_de_la_base: the failed run with its detail, then the good one');
select test.eq(pg_temp.val(45, 'g_respaldos_de_la_base', 'fallidas_en_estos_dias') || ' · ' || pg_temp.val(45, 'g_respaldos_de_la_base', 'tarjeta_de_inicio') || ' · '
               || pg_temp.val(45, 'g_respaldos_de_la_base', 'ultima_racha_de_fallidas'),
               '1 · rojo · 1 fallida, de ' || pg_temp.day(3) || ' 02:12 a ' || pg_temp.day(3) || ' 02:12 · última buena antes: ' || pg_temp.day(4)
               || ' 02:10 · primera buena después: todavía ninguna',
               'g_respaldos_de_la_base: one failed run, no good copy since, the Home tile red');

-- nothing private: no PIN hash, no email
select test.eq((select count(*)::int from t530, public.staff s where s.pin_hash is not null and position(s.pin_hash in cell) > 0), 0,
               'no PIN hash of any staff member appears');
select test.eq((select count(*)::int from t530, auth.users u where u.email is not null and position(lower(u.email) in lower(cell)) > 0), 0, 'no email appears');

-- the read-only guard: after the report's lines the transaction is read only and every write is refused
select test.eq(:'read_only_after'::text, 'on', 'after the report ran, its transaction is read only');
select test.eq(:'try_insert'::text, '25006 cannot execute INSERT in a read-only transaction', 'a row added right after the report is refused by the database');
select test.eq(:'try_update'::text, '25006 cannot execute UPDATE in a read-only transaction', 'so is a change to the sales');
select test.eq(:'try_delete'::text, '25006 cannot execute DELETE in a read-only transaction', 'and a delete');
select test.ok(:'try_post'::text ~ '^25006 cannot execute .* in a read-only transaction$',
               'and posting the short day to the ledger from the same paste', 'got ' || :'try_post');
select test.eq(current_setting('transaction_read_only'), 'off', 'back at the savepoint, the test''s own transaction writes again');

-- running it changed nothing
select test.eq((select coalesce(string_agg(coalesce(a.key, b.key), ' ' order by coalesce(a.key, b.key)), '')
                  from jsonb_each_text(:'before'::jsonb) a full join jsonb_each_text(:'after'::jsonb) b on b.key = a.key where a.value is distinct from b.value), '',
               'rows and md5 of every table of public, canopy and acct are the same before and after the report');
select test.eq((select string_agg(t || ' ' || split_part(:'after'::jsonb ->> t, ':', 1), ', ' order by o)
                  from unnest(array['public.orders', 'public.order_items', 'public.time_entries', 'public.stock_moves', 'public.register_days',
                                    'canopy.backup_runs', 'acct.entries', 'acct.lines']) with ordinality u(t, o)),
               'public.orders 10, public.order_items 10, public.time_entries 2, public.stock_moves 0, public.register_days 2, canopy.backup_runs 2, '
               || 'acct.entries 4, acct.lines 15',
               'those fingerprints hold the scenario: sales and their lines, shifts, stock moves (none here), register days, backup runs, the ledger');
select test.eq(split_part(:'after'::jsonb ->> 'public.audit_log', ':', 1), (select count(*)::text from public.audit_log),
               'and the approvals log, every row of it');
select test.eq(:'writes_after'::bigint, :'writes_before'::bigint, 'the report wrote no row in any table (PostgreSQL''s own count for this transaction)');

select test.done();
rollback;
