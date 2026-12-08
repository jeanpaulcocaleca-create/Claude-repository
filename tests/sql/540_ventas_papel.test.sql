-- Migration 0041 (version 0 of the plan after the November outage): sales noted on paper, recorded with their real day and
-- hour. Everything relative to now(): the window is the last four days of the previous month (so «that month closed» can be
-- tried while the current month stays open), and the day prefix of each note number follows the day it names.
--   A-3  its register was left open                     A-2  register closed and posted (one sale of the till)
--   A-1  no register («sin caja»)                         A    a till sale at 10:20 (₡2200 card) for the look-alike rule
-- Test PINs only (the seed's): Ana manager 4826, Luis staff 5284, Dueño owner 7391.
begin;
select ((date_trunc('month', (now() at time zone 'America/Costa_Rica')::date) - interval '1 day')::date) as a \gset
select (:'a'::date - 3) as d0, (:'a'::date - 2) as d1, (:'a'::date - 1) as d2, :'a'::date as d3 \gset
select to_char(:'d0'::date, 'DD') as n0, to_char(:'d1'::date, 'DD') as n1, to_char(:'d2'::date, 'DD') as n2, to_char(:'d3'::date, 'DD') as n3 \gset
select (extract(year from :'d1'::date) * 100 + extract(month from :'d1'::date))::int as per \gset
create function pg_temp.cr(d date, t text) returns timestamptz language sql stable as $$ select (d + t::time)::timestamp at time zone 'America/Costa_Rica' $$;
create function pg_temp.mid(n text) returns uuid language sql stable as $$ select id from public.menu_items where name = n $$;
-- one note as the page sends it
create function pg_temp.nota(num text, d date, t text, meth text, item text, price int, qty int default 1, extra jsonb default '{}') returns jsonb language sql stable as $$
  select jsonb_build_object('number', num, 'day', d, 'time', t, 'payment_method', meth, 'station', 'Tableta encargado',
           'lines', jsonb_build_array(jsonb_build_object('menu_item_id', pg_temp.mid(item), 'price_crc', price, 'qty', qty))) || extra
$$;
create function pg_temp.reg(n jsonb, pin text default '4826') returns jsonb language sql as $$
  select public.papel_registrar(test.staff('ana'), pin, n) $$;
create function pg_temp.err(r jsonb) returns text language sql immutable as $$ select coalesce(r ->> 'error', 'ok') $$;

-- 0) the days as the server left them --------------------------------------------------------------------------------------
select test.eq((select count(*)::int from public.orders) + (select count(*)::int from public.register_days), 0, 'precondition: no sales and no register days');
insert into public.stock_items (id, name, unit, pack_qty, cost_per_pack, active) values
  ('54000000-0000-4000-8000-000000000001', 'Café molido 540', 'g', 1000, 10000, true),
  ('54000000-0000-4000-8000-000000000002', 'Leche 540', 'ml', 1000, 1000, true);
insert into public.stock_moves (item_id, kind, qty, unit_cost, note, at) values
  ('54000000-0000-4000-8000-000000000001', 'adjust', 5000, 10, 'inventario inicial', pg_temp.cr(:'a'::date - 20, '08:00')),
  ('54000000-0000-4000-8000-000000000002', 'adjust', 10000, 1, 'inventario inicial', pg_temp.cr(:'a'::date - 20, '08:00'));
set local session_replication_role = replica;   -- the recipes existed long before (their baseline version), and the till's sales were received then
insert into public.recipes (menu_item_id, stock_item_id, qty) values
  (pg_temp.mid('Americano'), '54000000-0000-4000-8000-000000000001', 18),
  (pg_temp.mid('Latte'), '54000000-0000-4000-8000-000000000001', 18),
  (pg_temp.mid('Latte'), '54000000-0000-4000-8000-000000000002', 200);
insert into public.recipe_versions (menu_item_id, menu_item_name, version, lines, source, at) values
  (pg_temp.mid('Americano'), 'Americano', 1, '[{"stock_item_id": "54000000-0000-4000-8000-000000000001", "qty": 18, "unit": "g"}]', 'baseline', pg_temp.cr(:'a'::date - 30, '08:00')),
  (pg_temp.mid('Latte'), 'Latte', 1, '[{"stock_item_id": "54000000-0000-4000-8000-000000000001", "qty": 18, "unit": "g"}, {"stock_item_id": "54000000-0000-4000-8000-000000000002", "qty": 200, "unit": "ml"}]', 'baseline', pg_temp.cr(:'a'::date - 30, '08:00'));
insert into public.orders (id, created_at, rung_at, paid_at, business_date, received_at, total_crc, payment_method, paid, status, source, station, flags) values
  ('54000000-0000-4000-8000-0000000000a1', pg_temp.cr(:'d1', '09:00'), pg_temp.cr(:'d1', '09:00'), pg_temp.cr(:'d1', '09:00'), :'d1', pg_temp.cr(:'d1', '09:00'), 1500, 'cash_crc', true, 'done', 'front', 'Barra', '{}'),
  ('54000000-0000-4000-8000-0000000000a3', pg_temp.cr(:'d3', '10:20'), pg_temp.cr(:'d3', '10:20'), pg_temp.cr(:'d3', '10:20'), :'d3', pg_temp.cr(:'d3', '10:20'), 2200, 'card', true, 'done', 'front', 'Barra', '{}');
insert into public.order_items (order_id, item_name, price_crc, qty, added_at, menu_item_id) values
  ('54000000-0000-4000-8000-0000000000a1', 'Americano', 1500, 1, pg_temp.cr(:'d1', '09:00'), pg_temp.mid('Americano')),
  ('54000000-0000-4000-8000-0000000000a3', 'Latte', 2200, 1, pg_temp.cr(:'d3', '10:20'), pg_temp.mid('Latte'));
set local session_replication_role = origin;
insert into public.register_days (business_date, opened_at, opened_by_name, float_crc, closed_at, closed_by_name, expected_cash_crc, cash_counted_crc, cash_diff_crc) values
  (:'d0', pg_temp.cr(:'d0', '06:00'), 'Ana', 40000, null, null, null, null, null),
  (:'d1', pg_temp.cr(:'d1', '06:00'), 'Ana', 40000, pg_temp.cr(:'d1', '18:00'), 'Ana', 41500, 41500, 0);
select test.eq(acct.post_day(:'d1', 'cierre de caja') ->> 'posted', 'true', 'fixture: the closed day is in the ledger');
-- a count of the milk saved the evening of A-1, after the paper sales of A-2 and before they are typed (the guide said
-- not to; this proves what happens if someone did)
insert into public.stock_moves (item_id, kind, qty, note, at) values ('54000000-0000-4000-8000-000000000002', 'count', -400, 'counted 9600', pg_temp.cr(:'d2', '18:00'));

-- 1) the switch: off from the start, and only the owner with the code or the accountant moves it -----------------------
select test.eq((select is_on from public.paper_sales_switch), false, '1 the switch is off after the migration');
select test.login('cafe'); set role authenticated;
select test.eq(public.papel_interruptor_estado() ->> 'on', 'false', '1 the café reads the switch: off');
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || :'n1' || '-001', :'d1', '15:00', 'cash_crc', 'Americano', 1500))), 'switch_off', '1 switch off: a note is refused');
select test.eq(pg_temp.err(public.papel_dia(test.staff('ana'), '4826', null)), 'switch_off', '1 switch off: the page reads nothing');
select test.eq(pg_temp.err(public.papel_interruptor(true, :'d0', :'d3', 'Contadora', current_date, null)), 'not_allowed', '1 the café login cannot switch it on');
reset role;
select test.login('owner', 'aal1'); set role authenticated;
select test.eq(pg_temp.err(public.papel_interruptor(true, :'d0', :'d3', 'Contadora', current_date, null)), 'not_allowed', '1 the owner without the phone code cannot');
reset role;
select test.login('anon'); set role anon;
select test.throws($$select public.papel_interruptor_estado()$$, 'permission denied', '1 a visitor cannot even read it');
reset role;
select test.login('owner', 'aal2'); set role authenticated;
select test.eq(pg_temp.err(public.papel_interruptor(true, :'d0', :'d3', '  ', public.cr_today(), null)), 'missing_accountant', '1 on needs the accountant''s name');
select test.eq(pg_temp.err(public.papel_interruptor(true, :'d0', :'d3', 'Contadora', public.cr_today() + 1, null)), 'bad_approval_date', '1 and an approval date that is not in the future');
select test.eq(pg_temp.err(public.papel_interruptor(true, :'d0', public.cr_today(), 'Contadora', public.cr_today(), null)), 'range_not_past', '1 the window never includes today');
select test.eq(pg_temp.err(public.papel_interruptor(true, :'d3'::date - 28, :'d3', 'Contadora', public.cr_today(), null)), 'range_too_long', '1 at most 28 days (the day of the month names one day)');
select test.eq(pg_temp.err(public.papel_interruptor(true, :'d3', :'d0', 'Contadora', public.cr_today(), null)), 'bad_range', '1 from before to');
select test.eq(public.papel_interruptor(true, :'d0', :'d3', 'Contadora Prueba', public.cr_today() - 1, 'correo del contador') ->> 'on', 'true', '1 the owner with the code switches it on');
reset role;
select test.eq((select accountant_name || ' · ' || approved_on || ' · ' || from_day || ' · ' || to_day || ' · ' || reference || ' · ' || (changed_by is not null) from public.paper_sales_switch),
               'Contadora Prueba · ' || (public.cr_today() - 1) || ' · ' || :'d0' || ' · ' || :'d3' || ' · correo del contador · true',
               '1 it records who approved, when, where it is written, the window and who switched it');
select test.eq((select count(*)::int from public.audit_log where action = 'papel_interruptor'), 1, '1 the change is in the log');
select test.login('accountant', 'aal2'); set role authenticated;
select test.eq(public.papel_interruptor(false) ->> 'on', 'false', '1 the accountant switches it off');
select test.eq(public.papel_interruptor(true, :'d0', :'d3', 'Contadora Prueba', public.cr_today() - 1, 'correo') ->> 'on', 'true', '1 and on again');
reset role;
select test.eq((select count(*)::int from public.audit_log where action = 'papel_interruptor'), 3, '1 each change in the log');

-- 2) the manager's PIN: counted, locked, respected -----------------------------------------------------------------------
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || :'n1' || '-001', :'d1', '15:00', 'cash_crc', 'Americano', 1500), '0000')), 'bad_pin', '2 a wrong PIN is refused');
reset role;
select test.eq((select failed_pins from public.staff where id = test.staff('ana')), 1, '2 and counted as a failed try');
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.err(public.papel_registrar(test.staff('luis'), '5284', pg_temp.nota('P' || :'n1' || '-001', :'d1', '15:00', 'cash_crc', 'Americano', 1500))),
               'not_manager', '2 a team member who is not a manager cannot approve');
select pg_temp.reg(pg_temp.nota('P' || :'n1' || '-001', :'d1', '15:00', 'cash_crc', 'Americano', 1500), '0000') from generate_series(1, 4);
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || :'n1' || '-001', :'d1', '15:00', 'cash_crc', 'Americano', 1500))), 'locked', '2 after 5 wrong tries even the right PIN waits (lock respected)');
reset role;
select test.eq((select count(*)::int from public.orders), 2, '2 nothing was recorded meanwhile');
update public.staff set failed_pins = 0, locked_until = null where id = test.staff('ana');   -- another manager would clear it (pin_lock_clear)

-- 3) what is refused before anything is written --------------------------------------------------------------------------
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || to_char(public.cr_today(), 'DD') || '-001', public.cr_today(), '08:00', 'cash_crc', 'Americano', 1500))), 'not_past', '3 today is refused');
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || to_char(public.cr_today() + 1, 'DD') || '-001', public.cr_today() + 1, '08:00', 'cash_crc', 'Americano', 1500))), 'not_past', '3 a future day is refused');
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || to_char(:'d0'::date - 1, 'DD') || '-001', :'d0'::date - 1, '08:00', 'cash_crc', 'Americano', 1500))), 'outside_window', '3 a day before the window is refused');
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || :'n2' || '-001', :'d1', '15:00', 'cash_crc', 'Americano', 1500))), 'number_day_mismatch', '3 the number must carry its day');
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('24-001', :'d1', '15:00', 'cash_crc', 'Americano', 1500))), 'bad_number', '3 a number without P is not a note number');
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || :'n1' || '-001', :'d1', '25:00', 'cash_crc', 'Americano', 1500))), 'bad_time', '3 an hour that does not exist');
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || :'n1' || '-001', :'d1', '15:00', 'cash_usd', 'Americano', 1500))), 'bad_method', '3 dollars are left out of this version');
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || :'n1' || '-001', :'d1', '15:00', 'cash_crc', 'Americano', 0))), 'bad_line', '3 a line at ₡0 (a courtesy) is left out');
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || :'n1' || '-001', :'d1', '15:00', 'cash_crc', 'Americano', 1500) || '{"lines": []}')), 'no_lines', '3 a note needs products');
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || :'n1' || '-001', :'d1', '15:00', 'cash_crc', 'Americano', 1500, 1, '{"total_crc": 9999}'))), 'total_mismatch', '3 the page''s total must match the lines');
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || :'n0' || '-001', :'d0', '15:00', 'cash_crc', 'Americano', 1500))), 'register_open', '3 a day whose register is still open: close it first');
reset role;
select test.eq((select count(*)::int from public.orders) || ' ' || (select count(*)::int from public.paper_notes), '2 0', '3 nothing was recorded by any refusal');

-- 4) a note of the day whose register closed and was posted ----------------------------------------------------------------
select test.login('cafe'); set role authenticated;
select pg_temp.reg(pg_temp.nota('p' || :'n1' || ' - 1', :'d1', '15:00', 'cash_crc', 'Latte', 2000, 2, jsonb_build_object('cashier_id', test.staff('luis'), 'total_crc', 4000))) as r1 \gset
reset role;
select test.eq((:'r1'::jsonb) ->> 'ok', 'true', '4 recorded');
select test.eq((:'r1'::jsonb) ->> 'number', 'P' || :'n1' || '-001', '4 its number normalised (p.. - 1 is P..-001)');
select (:'r1'::jsonb) ->> 'order_id' as o1 \gset
select test.eq((select business_date || ' ' || to_char(created_at at time zone 'America/Costa_Rica', 'HH24:MI') || ' ' || total_crc || ' ' || payment_method || ' ' || status
                       || ' ' || needs_kitchen || ' ' || station || ' ' || coalesce(pickup_number::text, '-') from public.orders where id = :'o1'),
               :'d1' || ' 15:00 4000 cash_crc done false Papel -', '4 the sale has its real day and hour, its method, no kitchen and no pickup number');
select test.eq((select array_to_string(flags, ' ') from public.orders where id = :'o1'), 'late_sync after_close operator_unverified paper_sale',
               '4 the server''s own flags (late, after the close, cashier not verified) and the paper flag');
select test.eq((select notes from public.orders where id = :'o1'), 'Venta en papel · P' || :'n1' || '-001 · registró Ana · aprobó Ana', '4 the internal note names it');
select test.eq((select operator_name from public.orders where id = :'o1'), 'Luis', '4 the cashier of the note');
select test.eq((select count(*)::int from public.cash_tenders where order_id = :'o1'), 0, '4 no cash received or change: a paper sale does not need them');
select test.ok((select receipt_no is not null from public.orders where id = :'o1'), '4 a receipt number from the server, at entry');
select test.eq((select string_agg(qty || ' ' || item_name || ' ' || price_crc || ' ' || tax_crc, ', ') from public.order_items where order_id = :'o1'),
               '2 Latte 2000 460', '4 the note''s price, its IVA computed by the server');
select test.eq((select number || ' ' || business_date || ' ' || payment_method || ' ' || total_crc || ' ' || cashier_name || ' ' || entered_by || ' ' || approved_name || ' ' || station
                  from public.paper_notes where order_id = :'o1'),
               'P' || :'n1' || '-001 ' || :'d1' || ' cash_crc 4000 Luis Ana Ana Tableta encargado', '4 the note row: number, day, method, total, cashier, who typed, who approved, device');
select test.eq((select count(*)::int from public.audit_log where action = 'papel_venta' and target_id = :'o1' and manager_name = 'Ana'), 1, '4 one line in the log');
select test.eq((select count(*)::int from public.audit_log where action = 'late_sale_after_close' and target_id = :'o1'), 1, '4 and the server''s own «after the close» line');
-- the stock: the coffee at the sale's hour; the milk was already taken by the count of A-1
select test.eq((select string_agg(to_char(at at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') || ' ' || qty, ', ') from public.stock_moves where order_id = :'o1'),
               :'d1' || ' 15:00 -36', '4 the coffee leaves at the sale''s own time');
select test.eq((select qty || ' ' || unit_cost || ' ' || (count_at = pg_temp.cr(:'d2', '18:00')) from public.paper_note_stock_skips where order_id = :'o1'),
               '-400 1.0000 true', '4 the milk counted afterwards is not taken twice: written down with its cost and its count');
select test.eq((select on_hand::int from public.stock_items where id = '54000000-0000-4000-8000-000000000002'), 9600, '4 the milk stays as counted');
select test.eq((select on_hand::int from public.stock_items where id = '54000000-0000-4000-8000-000000000001'), 4964, '4 the coffee went down by 36');
select test.eq((:'r1'::jsonb) -> 'stock_already_counted' -> 0 ->> 'item', 'Leche 540', '4 the answer names it');

-- 5) never twice: the same note again, in another form, on another day; a different content is told apart ----------------
select test.login('cafe'); set role authenticated;
select pg_temp.reg(pg_temp.nota('P' || :'n1' || '-001', :'d1', '15:00', 'cash_crc', 'Latte', 2000, 2)) as r2 \gset
reset role;
select test.eq((:'r2'::jsonb) ->> 'error' || ' ' || ((:'r2'::jsonb) ->> 'same') || ' ' || ((:'r2'::jsonb) #>> '{existing,receipt_no}'),
               'already true ' || (select receipt_no from public.orders where id = :'o1'), '5 the same note again: «ya estaba», same content, with its receipt');
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.reg(pg_temp.nota('P' || :'n1' || '-1', :'d1', '16:00', 'card', 'Americano', 1500)) ->> 'same', 'false', '5 the same number with other content: «ya estaba», content differs');
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || :'n1' || '-001', :'d2', '16:00', 'card', 'Americano', 1500))), 'already', '5 the number is checked before the day: never a second sale');
reset role;
select test.eq((select count(*)::int from public.paper_notes) || ' ' || (select count(*)::int from public.orders), '1 3', '5 still one note and one paper sale');
select test.throws($$update public.paper_notes set total_crc = 1$$, 'paper_note_immutable', '5 a note is never edited');
select test.throws($$delete from public.paper_notes$$, 'paper_note_immutable', '5 nor deleted');

-- 6) a day without a register; the look-alike rule; a note typed in Caja under option A -----------------------------------
select test.login('cafe'); set role authenticated;
select pg_temp.reg(pg_temp.nota('P' || :'n2' || '-001', :'d2', '11:00', 'sinpe', 'Americano', 1500)) as r3 \gset
select test.eq((:'r3'::jsonb) -> 'flags', '["late_sync", "paper_sale"]'::jsonb, '6 a day without register: late, paper (no «after the close»)');
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || :'n3' || '-001', :'d3', '10:50', 'card', 'Latte', 2200))), 'similar', '6 the same total and method half an hour from a till sale: asks to confirm');
select test.eq(pg_temp.reg(pg_temp.nota('P' || :'n3' || '-001', :'d3', '10:50', 'card', 'Latte', 2200)) #>> '{similar,0,order_id}', '54000000-0000-4000-8000-0000000000a3', '6 and names the till sale');
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || :'n3' || '-001', :'d3', '12:30', 'card', 'Latte', 2200))), 'ok', '6 two hours away it is not a look-alike');
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || :'n3' || '-002', :'d3', '10:30', 'card', 'Latte', 2200, 1, '{"confirm_similar": true}'))), 'ok', '6 confirmed by the manager: recorded');
-- option A: the note P(d2)-002 was typed in Caja «Nombre o mesa» (today, with today's date)
select public.pos_record_sale(jsonb_build_object('id', '54000000-0000-4000-8000-0000000000c1', 'payment_method', 'cash_crc', 'total_crc', 1500, 'station', 'Barra',
         'guest_name', ' p' || :'n2' || '-002', 'items', jsonb_build_array(jsonb_build_object('item_name', 'Americano', 'price_crc', 1500, 'qty', 1)))) ->> 'ok' as typed \gset
select pg_temp.reg(pg_temp.nota('P' || :'n2' || '-002', :'d2', '12:00', 'cash_crc', 'Americano', 1500)) as r4 \gset
select test.eq((:'r4'::jsonb) ->> 'error' || ' ' || ((:'r4'::jsonb) #>> '{existing,order_id}'), 'typed_in_caja 54000000-0000-4000-8000-0000000000c1',
               '6 a note already typed in Caja with its number is refused, naming that sale');
select test.eq(public.manager_void_order(test.staff('ana'), '4826', '54000000-0000-4000-8000-0000000000c1', 'era la nota en papel') ->> 'ok', 'true', '6 (that sale of today is voided in Caja)');
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || :'n2' || '-002', :'d2', '12:00', 'cash_crc', 'Americano', 1500))), 'ok', '6 then the note goes in with its real day');
reset role;

-- 7) what the page reads -------------------------------------------------------------------------------------------------------
select test.login('cafe'); set role authenticated;
select public.papel_dia(test.staff('ana'), '4826', null) as p0 \gset
select public.papel_dia(test.staff('ana'), '4826', :'d1') as p1 \gset
select test.eq(pg_temp.err(public.papel_dia(test.staff('ana'), '4826', :'d0'::date - 1)), 'outside_window', '7 a day outside the window is not read');
select test.eq(pg_temp.err(public.papel_dia(test.staff('ana'), '0000', null)), 'bad_pin', '7 nor without the manager''s PIN');
reset role;
update public.staff set failed_pins = 0 where id = test.staff('ana');
select test.eq((select string_agg(d ->> 'day' || ':' || (d ->> 'register') || ':' || (d ->> 'entries') || ':' || (d ->> 'books_ok') || ':' || (d #>> '{paper,total}') || ':' || (d #>> '{system,total}'), ' ' order by d ->> 'day')
                  from jsonb_array_elements((:'p0'::jsonb) -> 'days') d),
               :'d0' || ':open:0:true:0:0 ' || :'d1' || ':closed:1:false:4000:1500 ' || :'d2' || ':none:0:false:3000:0 ' || :'d3' || ':none:0:false:4400:2200',
               '7 every day of the window: register, entries, whether the books hold what it has now, paper total apart from the system''s');
select test.eq((select string_agg(coalesce(s ->> 'paper', '-') || '/' || (s ->> 'time') || '/' || (s ->> 'total_crc') || '/' || (s ->> 'station'), ' ' order by s ->> 'time')
                  from jsonb_array_elements((:'p1'::jsonb) -> 'sales') s),
               '-/09:00/1500/Barra P' || :'n1' || '-001/15:00/4000/Papel', '7 a day''s sales beside its notes, for the tick-off');
select test.eq((:'p1'::jsonb) #>> '{notes,0,stock_already_counted}', '1', '7 the note tells that one ingredient was already counted');
select test.eq((select count(*)::int from public.audit_log where action = 'papel_abrir'), 1, '7 opening the page is written to the log (reading a day is not)');

-- 8) the books: posting the window -----------------------------------------------------------------------------------------
-- (what the month-open posting wrote is kept in psql variables: rolling back to the savepoint would drop test.results rows)
select test.login('accountant', 'aal2'); set role authenticated;
savepoint books;
select public.acct_post_days(:'d0', :'d3') ->> 'entries' as b_entries \gset
reset role;
select string_agg(date || ' ' || memo, ' | ' order by id) as b_memos from acct.entries where source = 'day' and id > (select min(id) from acct.entries where source = 'day') \gset
select string_agg(l.account || ' ' || l.debit || ' ' || l.credit, ', ' order by l.account) as b_lines from acct.lines l join acct.entries e on e.id = l.entry_id
 where e.source_key = 'day:' || :'d1' || ':2' \gset
rollback to savepoint books;
select test.eq(:'b_entries'::text, '3', '8 the month open: one entry for each day that misses something');
select test.eq(:'b_memos'::text, :'d1' || ' Ajuste tardío del ' || to_char(:'d1'::date, 'DD/MM/YYYY') || ' | ' || :'d2' || ' Ventas y movimientos del ' || to_char(:'d2'::date, 'DD/MM/YYYY')
               || ' | ' || :'d3' || ' Ventas y movimientos del ' || to_char(:'d3'::date, 'DD/MM/YYYY'),
               '8 each on its own day: the closed day gets a late adjustment, the others their first entry');
select test.eq(:'b_lines'::text, '1101 4000.00 0.00, 1150 0.00 360.00, 2110 0.00 460.00, 4101 0.00 3540.00, 5101 360.00 0.00',
               '8 the late adjustment carries the cash, the IVA, the revenue and the cost of the coffee (the counted milk is not costed twice)');
select test.eq(public.acct_period_set(:'per', 'closed') ->> 'ok', 'true', '8 the month of those days closed');
select test.eq(public.acct_post_days(:'d0', :'d3') ->> 'entries', '3', '8 posting still works');
reset role;
select test.eq((select string_agg(distinct date::text, ' ') from acct.entries where source = 'day' and memo ~ '^(Ajuste tardío|Ventas y movimientos)' and id > (select min(id) from acct.entries where source = 'day')),
               public.cr_today()::text, '8 but with the month closed every entry is dated the day it is posted');
select test.login('accountant', 'aal2'); set role authenticated;
select test.eq(public.acct_period_set(:'per', 'open') ->> 'ok', 'true', '8 the accountant can reopen the month');
reset role;

-- 9) a note typed wrong: voided with the PIN and a reason; the number stays used ---------------------------------------
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.err(public.papel_anular(test.staff('ana'), '4826', 'P' || :'n1' || '-001', ' ')), 'missing_reason', '9 a reason is needed');
select test.eq(pg_temp.err(public.papel_anular(test.staff('ana'), '4826', 'P' || :'n1' || '-001', 'precio equivocado')), 'ok', '9 voided');
select test.eq(pg_temp.err(public.papel_anular(test.staff('ana'), '4826', 'P' || :'n1' || '-001', 'otra vez')), 'already_voided', '9 once');
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || :'n1' || '-001', :'d1', '15:00', 'cash_crc', 'Latte', 2000, 2))), 'already', '9 the number stays used');
select test.eq(pg_temp.err(pg_temp.reg(pg_temp.nota('P' || :'n1' || '-001B', :'d1', '15:00', 'cash_crc', 'Latte', 1900, 2))), 'ok', '9 the corrected note goes in with a letter');
reset role;
select test.eq((select voided_at is not null and void_reason = 'Nota en papel anulada: precio equivocado' from public.orders where id = :'o1'), true, '9 the sale stays, voided, with its reason');
select test.eq((select string_agg(kind || ' ' || to_char(at at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') || ' ' || qty, ', ' order by id) from public.stock_moves where order_id = :'o1'),
               'sale ' || :'d1' || ' 15:00 -36, void ' || :'d1' || ' 15:00 36', '9 what it gave back to stock is dated with the sale');
select test.eq((select count(*)::int from public.audit_log where action = 'papel_anular' and target_id = :'o1'), 1, '9 in the log');

-- every refusal of a note after a right PIN is in the log with its reason; a wrong PIN is not (it is counted on the person)
select test.eq((select string_agg(details ->> 'error', ' ' order by id) from public.audit_log where action = 'papel_rechazada'),
               'not_past not_past outside_window number_day_mismatch bad_number bad_time bad_method bad_line no_lines total_mismatch register_open already already already similar similar typed_in_caja already',
               '9 each note refused after the PIN was right is in the log, in order, with its reason');
select test.eq((select count(*)::int from public.audit_log where action = 'papel_rechazada' and details ->> 'error' in ('bad_pin', 'locked', 'not_manager', 'switch_off')), 0,
               '9 a wrong PIN, a lock or the switch off are not written as refused notes');
select test.eq((select target_id || ' ' || (details #>> '{existing,receipt_no}' is not null) from public.audit_log where action = 'papel_rechazada' and details ->> 'error' = 'typed_in_caja'),
               'P' || :'n2' || '-002 true', '9 the refusal names the note and the sale that has it');

-- 10) rights ------------------------------------------------------------------------------------------------------------------
select test.eq((select string_agg(p.proname || ':' || has_function_privilege('anon', p.oid, 'execute') || ':' || has_function_privilege('authenticated', p.oid, 'execute'), ' ' order by p.proname)
                  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like '%papel%'),
               '_papel_immutable:false:false _papel_numero:false:false _papel_order_brief:false:false _papel_registrar:false:false _papel_stock_move:false:false _papel_switch_json:false:false _papel_uuid:false:false '
               || 'papel_anular:false:true papel_dia:false:true papel_interruptor:false:true papel_interruptor_estado:false:true papel_registrar:false:true',
               '10 never anon; the page functions for signed-in logins only; the helpers for nobody');
select test.eq((select string_agg(c.relname || ':' || c.relrowsecurity || ':' || has_table_privilege('authenticated', c.oid, 'select'), ' ' order by c.relname) from pg_class c
                 where c.relnamespace = 'public'::regnamespace and c.relname in ('paper_notes', 'paper_note_stock_skips', 'paper_sales_switch')),
               'paper_note_stock_skips:true:false paper_notes:true:false paper_sales_switch:true:false', '10 the three tables: row security on, nothing for the pages to read directly');
select test.eq(public._papel_numero('p7-12') || ' ' || public._papel_numero(' P 24 – 0003 a') || ' ' || coalesce(public._papel_numero('P32-001'), 'null') || ' ' || coalesce(public._papel_numero('P24-000'), 'null'),
               'P07-012 P24-003A null null', '10 the number rule');
select test.done();
rollback;
