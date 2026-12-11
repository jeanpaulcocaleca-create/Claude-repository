-- supabase/tools/ventas-papel.sql, the owner's read-only report of the paper sales (migration 0041): one row, one cell
-- «ventas_papel», JSON text with seven sections in a fixed order (info, dias, notas, caja_con_numero, caja_subida_despues,
-- rechazadas, bitacora). The file runs as shipped: its first statement makes the paste a read-only transaction. The
-- scenario, relative to now(): the switch on for the three days before yesterday; the first of them had its register closed
-- and posted, the other two no register; four notes recorded (one of them voided, one confirmed as another sale than a
-- look-alike), two refused (a duplicate and a day outside the window); the first day posted again; two sales of Caja typed
-- with a note number in «Nombre o mesa» (one of them a note also recorded from paper); three sales a till had kept from
-- the second day, uploaded after that day's notes were registered (two hours ago), and one uploaded before them. Round
-- D-083's review added to the second day: a voided note and a note more than an hour away with other products (neither is
-- a look-alike), a kept sale uploaded an hour ago whose look-alike note was registered after it (the page showed the sale
-- and the manager confirmed another sale: not a possible double), and four kept sales that do not stand (voided, refunded,
-- cancelled, unpaid). Then once more with the books starting on the second day. Then (round fx2, the review of D-083's
-- fixes) the third day: a note leaves a late sale's look-alikes only when the page showed THAT sale for THAT note and the
-- manager confirmed another sale, never by time order; and a bill paid in parts lists the bill, not its parts. Then
-- (round fx3, the check of that round's integration) the pairing, on the same day: a sale confirmed for one note is
-- still a possible double beside another note the page showed it for and that went in without it, and a sale shown
-- under one note number is still one beside the note recorded under another.
begin;
select (public.cr_today() - 4) as d1, (public.cr_today() - 3) as d2, (public.cr_today() - 2) as d3 \gset
select to_char(:'d1'::date, 'DD') as n1, to_char(:'d2'::date, 'DD') as n2 \gset
create function pg_temp.nota(num text, d date, t text, meth text, price int) returns jsonb language sql stable as $$
  select jsonb_build_object('number', num, 'day', d, 'time', t, 'payment_method', meth,
           'lines', jsonb_build_array(jsonb_build_object('menu_item_id', (select id from public.menu_items where name = 'Americano'), 'price_crc', price, 'qty', 1)))
$$;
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
create function pg_temp.json_or_null(t text) returns json language plpgsql immutable as $$
begin
  return t::json;
exception when others then
  return null;
end $$;
create function pg_temp.attempt(sql text) returns text language plpgsql as $$
begin
  execute sql;
  return 'no error';
exception when others then
  return sqlstate || ' ' || sqlerrm;
end $$;

-- 1) the scenario, through the café's and the accountant's own functions ---------------------------------------------------
insert into public.register_days (business_date, opened_at, opened_by_name, float_crc, closed_at, closed_by_name, expected_cash_crc, cash_counted_crc, cash_diff_crc)
  values (:'d1', public.cr_day_start(:'d1') + interval '6 hours', 'Ana', 40000, public.cr_day_start(:'d1') + interval '18 hours', 'Ana', 40000, 40000, 0);
select test.eq(acct.post_day(:'d1', 'cierre de caja') ->> 'posted', 'false', 'fixture: the closed day had nothing to post yet');
select test.login('accountant', 'aal2'); set role authenticated;
select test.eq(public.papel_interruptor(true, :'d1', :'d3', 'Contadora 550', public.cr_today() - 1, 'correo del 550') ->> 'on', 'true', 'fixture: switched on');
reset role;
select test.login('cafe'); set role authenticated;
select test.eq(public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n1' || '-001', :'d1', '09:10', 'cash_crc', 1500)) ->> 'ok', 'true', 'fixture: note 1');
select test.eq(public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n1' || '-002', :'d1', '10:30', 'card', 2000)) ->> 'ok', 'true', 'fixture: note 2');
select test.eq(public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n2' || '-001', :'d2', '11:00', 'sinpe', 1700)) ->> 'ok', 'true', 'fixture: note 3');
select test.eq(public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n1' || '-001', :'d1', '09:10', 'cash_crc', 1500)) ->> 'error', 'already', 'fixture: a duplicate refused');
select test.eq(public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || to_char(public.cr_today() - 1, 'DD') || '-001', public.cr_today() - 1, '08:00', 'cash_crc', 1500)) ->> 'error',
               'outside_window', 'fixture: a day outside the window refused');
select test.eq(public.papel_anular(test.staff('ana'), '4826', 'P' || :'n1' || '-002', 'era de otro día') ->> 'ok', 'true', 'fixture: note 2 voided');
reset role;
select test.login('accountant', 'aal2'); set role authenticated;
select test.eq(public.acct_post_days(:'d1', :'d1') ->> 'entries', '1', 'fixture: the first day posted with its paper sale');
reset role;
select test.login('cafe'); set role authenticated;
select test.eq(public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n1' || '-003', :'d1', '12:00', 'card', 1300)) ->> 'ok', 'true', 'fixture: a note after the posting');
select test.eq(public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n2' || '-002', :'d2', '11:20', 'sinpe', 1700)) ->> 'error', 'similar', 'fixture: a look-alike of note 3');
select test.eq(public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n2' || '-002', :'d2', '11:20', 'sinpe', 1700) || '{"confirm_similar": true}') ->> 'ok', 'true',
               'fixture: confirmed as another sale');
-- a note like the till's 15:00 sale (₡2000 card) voided, and one of ₡2000 card 90 minutes after it with other products
select test.eq(public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n2' || '-003', :'d2', '15:05', 'card', 2000)) ->> 'ok', 'true', 'fixture: note 6');
select test.eq(public.papel_anular(test.staff('ana'), '4826', 'P' || :'n2' || '-003', 'nota repetida') ->> 'ok', 'true', 'fixture: note 6 voided');
select test.eq(public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n2' || '-004', :'d2', '16:30', 'card', 2000)) ->> 'ok', 'true', 'fixture: note 7');
select public.pos_record_sale(jsonb_build_object('id', '55000000-0000-4000-8000-0000000000c1', 'payment_method', 'sinpe', 'total_crc', 1700, 'station', 'Barra',
         'guest_name', 'Nota p' || :'n2' || ' 1', 'items', jsonb_build_array(jsonb_build_object('item_name', 'Americano', 'price_crc', 1700, 'qty', 1)))) ->> 'ok' as c1 \gset
select public.pos_record_sale(jsonb_build_object('id', '55000000-0000-4000-8000-0000000000c2', 'payment_method', 'cash_crc', 'total_crc', 1500, 'station', 'Barra',
         'guest_name', :'n1' || '-009', 'items', jsonb_build_array(jsonb_build_object('item_name', 'Americano', 'price_crc', 1500, 'qty', 1)))) ->> 'ok' as c2 \gset
reset role;
select test.eq(:'c1' || ' ' || :'c2', 'true true', 'fixture: two sales of Caja with a note number in «Nombre o mesa»');
-- a till that kept four sales of the second day: 11:05 and 18:00 like the two notes of that day (₡1700 SINPE, 1× Americano),
-- 15:00 something else; the one of 16:00 it uploaded before the notes were registered (its time set back below)
create function pg_temp.kept(k text, t text, meth text, item text, price int) returns text language sql as $$
  select public.pos_record_sale(jsonb_build_object('id', '55000000-0000-4000-8000-0000000000' || k, 'created_at', public.cr_day_start(public.cr_today() - 3) + t::interval,
           'payment_method', meth, 'total_crc', price, 'station', 'Terraza',
           'items', jsonb_build_array(jsonb_build_object('item_name', item, 'price_crc', price, 'qty', 1)))) ->> 'ok'
$$;
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.kept('d1', '11:05', 'sinpe', 'Americano', 1700) || ' ' || pg_temp.kept('d2', '15:00', 'card', 'Latte', 2000) || ' '
               || pg_temp.kept('d3', '16:00', 'sinpe', 'Americano', 1700) || ' ' || pg_temp.kept('d4', '18:00', 'sinpe', 'Americano', 1700),
               'true true true true', 'fixture: a till uploads four sales it had kept from the second day');
-- five more: 14:00 (₡1900 SINPE, a Capuchino) and four that will not stand: voided, refunded, cancelled, unpaid
select test.eq(pg_temp.kept('d5', '14:00', 'sinpe', 'Capuchino', 1900) || ' ' || pg_temp.kept('d6', '13:00', 'card', 'Té', 900) || ' '
               || pg_temp.kept('d7', '13:30', 'card', 'Té', 950) || ' ' || pg_temp.kept('d8', '12:40', 'cash_crc', 'Té', 800) || ' '
               || pg_temp.kept('d9', '12:50', 'cash_crc', 'Té', 850),
               'true true true true true', 'fixture: the till uploads five more sales of the second day');
-- a note like the 14:00 sale typed after it arrived: the page shows it (system) and the manager confirms another sale
select public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n2' || '-005', :'d2', '14:10', 'sinpe', 1900)) as n5_first \gset
select test.eq((:'n5_first'::jsonb ->> 'error') || ' ' || jsonb_array_length(:'n5_first'::jsonb -> 'similar') || ' ' || (:'n5_first'::jsonb #>> '{similar,0,why}') || ' '
               || (:'n5_first'::jsonb #>> '{similar,0,order_id}'),
               'similar 1 system 55000000-0000-4000-8000-0000000000d5', 'fixture: the page shows the 14:00 sale (and only it) as a look-alike of note 8');
select test.eq(public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n2' || '-005', :'d2', '14:10', 'sinpe', 1900) || '{"confirm_similar": true}') ->> 'ok', 'true',
               'fixture: note 8 confirmed as another sale');
select test.eq(public.manager_refund_order(test.staff('ana'), '4826', '55000000-0000-4000-8000-0000000000d7', 'cliente devolvió el té') ->> 'ok', 'true',
               'fixture: the 13:30 sale refunded');
reset role;
-- the notes were registered two hours ago, the 16:00 sale reached the server three hours ago (no trigger: the rows stay
-- as they are otherwise; paper notes cannot be changed through the café's functions)
set local session_replication_role = replica;
update public.paper_notes set entered_at = entered_at - interval '2 hours';
update public.orders set received_at = now() - interval '3 hours' where id = '55000000-0000-4000-8000-0000000000d3';
-- the 14:00 sale reached the server an hour ago, its look-alike note 8 was registered half an hour ago (after it)
update public.orders set received_at = now() - interval '1 hour' where id = '55000000-0000-4000-8000-0000000000d5';
update public.paper_notes set entered_at = now() - interval '30 minutes' where number = 'P' || :'n2' || '-005';
-- the 13:00 sale voided, the 12:40 one cancelled, the 12:50 one an unpaid bill
update public.orders set voided_at = now(), void_reason = 'prueba 550' where id = '55000000-0000-4000-8000-0000000000d6';
update public.orders set status = 'cancelled' where id = '55000000-0000-4000-8000-0000000000d8';
update public.orders set paid = false where id = '55000000-0000-4000-8000-0000000000d9';
set local session_replication_role = origin;

-- 2) the file as shipped, in a savepoint (see 530 for why everything seen inside goes to psql variables) --------------------
\set QUIET on
\set out_file `mktemp`
\pset format unaligned
\pset tuples_only off
\pset footer off
\pset recordsep '\036'
\pset fieldsep '\037'
savepoint report;
set local timezone = 'Asia/Tokyo';
set local datestyle = 'German, DMY';
select pg_temp.fingerprints() as before \gset
\o :out_file
\ir ../../supabase/tools/ventas-papel.sql
\o
select pg_temp.fingerprints() as after \gset
select current_setting('transaction_read_only') as read_only_after \gset
select pg_temp.attempt($$insert into public.audit_log (action, summary) values ('prueba_550', 'no debe guardarse')$$) as try_insert \gset
select pg_temp.attempt(format('select acct.post_day(%L, %L)', :'d1', 'prueba 550')) as try_post \gset
rollback to savepoint report;
\set out `cat :'out_file'`
\set out_removed `rm -f :'out_file'`
\pset format aligned
\pset footer on
\pset recordsep '\n'
\pset fieldsep '|'

create temp table t550 as
select p[1] as header, array_length(p, 1) - 1 as n_rows, p[2] as cell, pg_temp.json_or_null(p[2]) as js, pg_temp.json_or_null(p[2])::jsonb as j
  from (select string_to_array(:'out', chr(30)) as p) s;
select test.eq((select header from t550), 'ventas_papel', 'one column, named ventas_papel');
select test.eq((select n_rows from t550), 1, 'one row');
select test.ok((select js is not null from t550), 'the cell is valid JSON');
select test.eq((select string_agg(k, ' ' order by n) from t550, json_object_keys(js) with ordinality x(k, n)), 'info dias notas caja_con_numero caja_subida_despues rechazadas bitacora',
               'the seven sections, in this order');
create function pg_temp.val(variadic path text[]) returns text language sql stable as $$ select j #>> path from t550 $$;

-- info
select test.eq(pg_temp.val('info', 'solo_lectura'), 'on', 'info: read only');
select test.eq(pg_temp.val('info', 'informe'), 'Canopy OS · ventas en papel · solo lectura · v4', 'info: its name and version');
select test.eq(pg_temp.val('info', 'migracion'), (select max(version)::text from canopy.migrations), 'info: the migration (the newest applied: 41 or later)');
select test.eq(pg_temp.val('info', 'interruptor', 'encendido') || ' · ' || pg_temp.val('info', 'interruptor', 'desde') || ' · ' || pg_temp.val('info', 'interruptor', 'hasta')
               || ' · ' || pg_temp.val('info', 'interruptor', 'aprobo_el_contador') || ' · ' || pg_temp.val('info', 'interruptor', 'donde_consta'),
               'true · ' || :'d1' || ' · ' || :'d3' || ' · Contadora 550 · correo del 550', 'info: the switch with its days and its approval');
select test.eq(pg_temp.val('info', 'notas_vigentes') || ' ' || pg_temp.val('info', 'notas_anuladas') || ' ' || pg_temp.val('info', 'total_vigente_crc'), '6 2 10100',
               'info: six notes standing (₡10 100), two voided');
-- dias
select test.eq((select string_agg(d ->> 'dia' || ' ' || (d ->> 'caja') || ' ' || (d #>> '{papel,notas}') || '/' || (d #>> '{papel,anuladas}') || ' ' || (d #>> '{papel,total}'), ' | ' order by d ->> 'dia')
                  from t550, jsonb_array_elements(j -> 'dias') d),
               :'d1' || ' cerrada ' || to_char((public.cr_day_start(:'d1') + interval '18 hours') at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') || ' 2/1 2800 | '
               || :'d2' || ' sin caja 4/1 7300 | ' || :'d3' || ' sin caja 0/0 0', 'dias: every day of the window, its register and its paper notes');
select test.eq((select d #>> '{libros,al_dia}' || ' ' || jsonb_array_length(d #> '{libros,asientos}') || ' ' || (d #>> '{libros,falta_en_libros,1120}')
                  from t550, jsonb_array_elements(j -> 'dias') d where d ->> 'dia' = :'d1'),
               'false 1 1300.00', 'dias: the first day has one entry and misses the card note typed after the posting (₡1 300 on 1120)');
select test.eq((select d #>> '{libros,al_dia}' || ' ' || jsonb_array_length(d #> '{libros,asientos}') from t550, jsonb_array_elements(j -> 'dias') d where d ->> 'dia' = :'d2'),
               'false 0', 'dias: the second day has never been posted');
select test.eq((select d #>> '{libros,al_dia}' from t550, jsonb_array_elements(j -> 'dias') d where d ->> 'dia' = :'d3'), 'true', 'dias: the empty day is in order');
-- notas
select test.eq((select string_agg(n ->> 'numero' || ' ' || (n ->> 'hora') || ' ' || (n ->> 'forma') || ' ' || (n ->> 'total') || ' ' || (n ->> 'aprobo') || ' '
                                  || case when n ->> 'anulada' is null then '-' else 'anulada' end, ' | ' order by n ->> 'numero')
                  from t550, jsonb_array_elements(j -> 'notas') n),
               'P' || :'n1' || '-001 09:10 efectivo 1500 Ana - | P' || :'n1' || '-002 10:30 tarjeta 2000 Ana anulada | P' || :'n1' || '-003 12:00 tarjeta 1300 Ana - | P'
               || :'n2' || '-001 11:00 SINPE 1700 Ana - | P' || :'n2' || '-002 11:20 SINPE 1700 Ana - | P' || :'n2' || '-003 15:05 tarjeta 2000 Ana anulada | P'
               || :'n2' || '-004 16:30 tarjeta 2000 Ana - | P' || :'n2' || '-005 14:10 SINPE 1900 Ana -',
               'notas: each note with its hour, method, total, approver and whether it was voided');
select test.ok((select n::text ~ ('recibo ' || (select receipt_no from public.orders where id = '55000000-0000-4000-8000-0000000000d5') || ' ')
                  from t550, jsonb_array_elements(j -> 'notas') n where n ->> 'numero' = 'P' || :'n2' || '-005'),
               'notas: note 8 shows the 14:00 sale the manager confirmed as another sale');
select test.eq((select (n #>> '{parecidas_confirmadas,0,por_que}') || ' · ' || (n #>> '{parecidas_confirmadas,0,venta}') from t550, jsonb_array_elements(j -> 'notas') n
                 where n ->> 'numero' = 'P' || :'n2' || '-002'),
               'otra nota de ese día, mismo total y forma de pago, a menos de una hora · ' || :'d2' || ' 11:00 · recibo '
               || (select o.receipt_no from public.orders o join public.paper_notes pn on pn.order_id = o.id where pn.number = 'P' || :'n2' || '-001') || ' · ₡1700 · P' || :'n2' || '-001',
               'notas: the look-alike the manager confirmed as another sale is shown, with why');
-- caja_con_numero
select test.eq((select string_agg((c ->> 'nombre_o_mesa') || ' → ' || (c ->> 'nota_que_seria') || ' ' || (c ->> 'posible_doble') || ' ' || coalesce(c ->> 'nota_registrada', '-'), ' | ' order by c ->> 'recibo')
                  from t550, jsonb_array_elements(j -> 'caja_con_numero') c),
               'Nota p' || :'n2' || ' 1 → P' || :'n2' || '-001 true P' || :'n2' || '-001 · ' || :'d2' || ' 11:00 · ₡1700 | ' || :'n1' || '-009 → P' || :'n1' || '-009 false -',
               'caja_con_numero: each Caja sale whose label looks like a note number, the note it would be, and whether that note is also in from paper');
select test.ok((select bool_and(n ->> 'recibo' ~ '^[0-9]+$' and n -> 'marcas' @> '["paper_sale", "late_sync"]') from t550, jsonb_array_elements(j -> 'notas') n),
               'notas: each with its receipt and the server''s flags');
select test.ok((select n ->> 'anulada' ~ ' · Nota en papel anulada: era de otro día$' from t550, jsonb_array_elements(j -> 'notas') n where n ->> 'numero' = 'P' || :'n1' || '-002'),
               'notas: the void says when and why');
-- caja_subida_despues: the four standing sales of the second day uploaded after its first note was registered, with the
-- standing notes like them registered before they arrived; the one uploaded before is not there, nor any sale of a day
-- without notes, nor the voided, refunded, cancelled or unpaid ones. The 14:00 sale has no look-alike: the page showed it
-- for note 8 and the manager confirmed another sale. The 15:00 sale has none either: note 6 is voided, note 7 is 90 minutes
-- away with other products
select test.eq((select string_agg((c ->> 'dia') || ' ' || (c ->> 'marcada') || ' · ' || (c ->> 'total') || ' ' || (c ->> 'forma') || ' · ' || (c ->> 'productos') || ' · '
                                  || (c ->> 'aparato') || ' · ' || (c ->> 'posible_doble') || ' · '
                                  || coalesce((select string_agg((x ->> 'numero') || ' ' || (x ->> 'hora') || ' (' || (x ->> 'por_que') || ')', ', ' order by n)
                                                 from jsonb_array_elements(c -> 'notas_parecidas') with ordinality e(x, n)), 'ninguna'), E'\n' order by m)
                  from t550, jsonb_array_elements(j -> 'caja_subida_despues') with ordinality f(c, m)),
               :'d2' || ' 11:05 · 1700 SINPE · 1× Americano · Terraza · true · P' || :'n2' || '-001 11:00 (mismo total y forma de pago, a menos de una hora · '
               || 'mismos productos, total y forma de pago), P' || :'n2' || '-002 11:20 (mismo total y forma de pago, a menos de una hora · mismos productos, total y forma de pago)' || E'\n'
               || :'d2' || ' 14:00 · 1900 SINPE · 1× Capuchino · Terraza · false · ninguna' || E'\n'
               || :'d2' || ' 15:00 · 2000 tarjeta · 1× Latte · Terraza · false · ninguna' || E'\n'
               || :'d2' || ' 18:00 · 1700 SINPE · 1× Americano · Terraza · true · P' || :'n2' || '-001 11:00 (mismos productos, total y forma de pago), P' || :'n2'
               || '-002 11:20 (mismos productos, total y forma de pago)',
               'caja_subida_despues: each sale uploaded after the day''s first note, by the time it was rung, with the notes like it and why');
select test.eq((select string_agg(distinct (c ->> 'primera_nota_registrada') || ' < ' || (c ->> 'subio'), ' | ' order by (c ->> 'primera_nota_registrada') || ' < ' || (c ->> 'subio'))
                  from t550, jsonb_array_elements(j -> 'caja_subida_despues') c),
               to_char((now() - interval '2 hours') at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') || ' < '
               || to_char((now() - interval '1 hour') at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') || ' | '
               || to_char((now() - interval '2 hours') at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') || ' < '
               || to_char(now() at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI'),
               'caja_subida_despues: when the day''s first note was registered and when each sale reached the server');
select test.ok((select bool_and(c ->> 'recibo' ~ '^[0-9]+$' and c -> 'marcas' @> '["late_sync"]') from t550, jsonb_array_elements(j -> 'caja_subida_despues') c),
               'caja_subida_despues: each with its receipt and the server''s flags (late_sync)');
-- rechazadas
select test.eq((select string_agg(r ->> 'numero' || ' · ' || (r ->> 'motivo'), ' | ' order by r ->> 'motivo' collate "C", r ->> 'numero' collate "C") from t550, jsonb_array_elements(j -> 'rechazadas') r),
               'P' || to_char(public.cr_today() - 1, 'DD') || '-001 · día fuera de los permitidos | P' || :'n2' || '-002 · parecida a otra venta (del sistema, otra nota, una venta de Caja '
               || 'digitada después o con el número en «Nombre o mesa»): no se confirmó | P' || :'n2' || '-005 · parecida a otra venta (del sistema, otra nota, una venta de Caja '
               || 'digitada después o con el número en «Nombre o mesa»): no se confirmó | P' || :'n1' || '-001 · ya estaba registrada (ese número ya lo tiene otra nota)',
               'rechazadas: the day outside the window, the two look-alikes not yet confirmed and the duplicate, with their reason in Spanish');
select test.ok((select r ->> 'venta_que_ya_lo_tiene' ~ ' · recibo [0-9]+ · ₡1500$' from t550, jsonb_array_elements(j -> 'rechazadas') r where r #>> '{motivo}' ~ '^ya estaba'),
               'rechazadas: the duplicate names the sale that has it');
-- bitacora
select test.eq(pg_temp.val('bitacora', 'anulaciones') || ' ' || jsonb_array_length((select j #> '{bitacora,interruptor}' from t550)), '2 1', 'bitacora: two voids, one change of the switch');
select test.eq(pg_temp.val('bitacora', 'interruptor', '0', 'quien') || ' · ' || pg_temp.val('info', 'interruptor', 'cambiado_por'), 'contador · (correo tapado) · contador · (correo tapado)',
               'the e-mail of whoever switched it is covered');
-- nothing secret, nothing changed, nothing could be changed
select test.ok((select cell !~* '[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}' and cell !~ '4826|pin_hash|\$2[aby]\$' from t550), 'no e-mail, no PIN, no PIN hash');
select test.eq(:'before'::jsonb, :'after'::jsonb, 'every table the same before and after (rows and md5)');
select test.eq(:'read_only_after'::text, 'on', 'the paste is a read-only transaction');
select test.ok(:'try_insert' ~ '^25006 ', 'a write inside it is refused (25006)', 'got ' || :'try_insert');
select test.ok(:'try_post' ~ '^25006 ', 'posting inside it is refused too', 'got ' || :'try_post');

-- 3) once more, with the books starting on the second day: the first is «antes de los libros» -------------------------------
insert into public.settings (key, value) values ('ledger_start_date', to_jsonb(:'d2'::text)) on conflict (key) do update set value = excluded.value;
\set QUIET on
\set out_file `mktemp`
\pset format unaligned
\pset tuples_only on
savepoint report2;
\o :out_file
\ir ../../supabase/tools/ventas-papel.sql
\o
rollback to savepoint report2;
\set out2 `cat :'out_file'`
\set out_removed `rm -f :'out_file'`
\pset format aligned
\pset tuples_only off
select test.eq((select string_agg((d ->> 'dia') || ' ' || (d #>> '{libros,antes_de_los_libros}') || ' ' || coalesce(d #>> '{libros,al_dia}', 'null'), ' | ' order by d ->> 'dia')
                  from jsonb_array_elements(:'out2'::jsonb -> 'dias') d),
               :'d1' || ' true null | ' || :'d2' || ' false false | ' || :'d3' || ' false true', 'dias: a day before the books'' first day says so and is not «al día» either way');

-- 4) round fx2: which look-alike notes a late sale keeps. On the third day (empty so far), after a first note (08:00):
--   case 1  a kept sale (09:00, ₡2500 card, 1× Americano) uploaded, then a note of the same products, total and method
--           for 14:00: the page shows nothing (its «system» rule is an hour, its «typed_later» only sales rung later) and
--           nobody confirms anything → a possible double
--   case 2  thirteen kept sales (16:00–16:48, ₡3000 SINPE) uploaded, then a note for 16:30: the page shows twelve (its
--           cap) and the manager confirms → only the thirteenth, never shown, is a possible double
--   case 3  a kept sale (18:00, ₡2200 cash) shown for a note of 18:10; another (18:20) reaches the server before the
--           manager confirms: the confirmation records both, the page showed one → only the 18:20 sale is a possible double
--   case 4  a kept sale (10:00, ₡1300 SINPE) shown for a note of 10:20; the manager corrects the hour to 20:00 and
--           records it, which the page no longer finds alike → a possible double (same products, total and method)
--   split   a bill paid in parts (rung 12:00: a ₡1700 SINPE part at 12:05, ₡1700 SINPE left) uploaded after a note of
--           12:10 (₡1700 SINPE): the bill is listed with that note, its part is not
-- and, in round fx3 (checked after the split, so the assertions above keep their numbers):
--   case 5  a kept sale (19:00, ₡2900 cash) shown for a note of 19:10 and confirmed; then shown for a note of 19:20,
--           whose hour the manager corrects to 22:30 before recording it (the page no longer finds it alike) → the 19:10
--           note leaves the sale's list, the 22:30 one stays: a possible double (the pair is THIS sale for THAT note)
--   case 6  a kept sale (15:00, ₡3300 card) shown for a note numbered 009 (15:10); the manager corrects the number to
--           010 and presses «Es otra venta: registrarla»: 010 goes in with the sale among its look-alikes, but the
--           refusal is under 009 → a possible double beside 010 (it errs toward flagging; the accountant decides)
select to_char(:'d3'::date, 'DD') as n3 \gset
create function pg_temp.kept3(k text, t text, meth text, price int) returns text language sql as $$
  select public.pos_record_sale(jsonb_build_object('id', '55000000-0000-4000-8000-0000000030' || k, 'created_at', public.cr_day_start(public.cr_today() - 2) + t::interval,
           'payment_method', meth, 'total_crc', price, 'station', 'Terraza',
           'items', jsonb_build_array(jsonb_build_object('item_name', 'Americano', 'price_crc', price, 'qty', 1)))) ->> 'ok'
$$;
create function pg_temp.shown(num text, act text) returns setof text language sql stable as $$
  select x ->> 'order_id' from public.audit_log a, jsonb_array_elements(a.details -> 'similar') x
   where a.action = act and a.details ->> 'number' = num and jsonb_typeof(a.details -> 'similar') = 'array'
     and (act <> 'papel_rechazada' or a.details ->> 'error' = 'similar')
$$;
select test.login('cafe'); set role authenticated;
select test.eq(public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n3' || '-001', :'d3', '08:00', 'cash_crc', 1100)) ->> 'ok', 'true',
               'fx2 fixture: the third day''s first note');
-- case 1
select test.eq(pg_temp.kept3('a1', '09:00', 'card', 2500), 'true', 'fx2 case 1: a till uploads a kept 09:00 sale');
select public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n3' || '-002', :'d3', '14:00', 'card', 2500)) as c1 \gset
select test.eq((:'c1'::jsonb ->> 'ok') || ' ' || coalesce(:'c1'::jsonb ->> 'similar', 'nothing shown'), 'true nothing shown',
               'fx2 case 1: the page records the 14:00 note without showing the 09:00 sale');
-- case 2
select test.eq((select string_agg(pg_temp.kept3('b' || to_hex(g), to_char(time '16:00' + g * interval '4 minutes', 'HH24:MI'), 'sinpe', 3000), ' ') from generate_series(0, 12) g),
               rtrim(repeat('true ', 13)), 'fx2 case 2: a till uploads thirteen kept sales, 16:00 to 16:48');
select public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n3' || '-003', :'d3', '16:30', 'sinpe', 3000)) as c2 \gset
select test.eq((:'c2'::jsonb ->> 'error') || ' ' || jsonb_array_length(:'c2'::jsonb -> 'similar'), 'similar 12', 'fx2 case 2: the page shows twelve of the thirteen (its cap)');
select test.eq(public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n3' || '-003', :'d3', '16:30', 'sinpe', 3000) || '{"confirm_similar": true}') ->> 'ok', 'true',
               'fx2 case 2: the manager confirms another sale');
-- case 3
select test.eq(pg_temp.kept3('c1', '18:00', 'cash_crc', 2200), 'true', 'fx2 case 3: a till uploads a kept 18:00 sale');
select public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n3' || '-004', :'d3', '18:10', 'cash_crc', 2200)) as c3 \gset
select test.eq((:'c3'::jsonb ->> 'error') || ' ' || jsonb_array_length(:'c3'::jsonb -> 'similar') || ' ' || (:'c3'::jsonb #>> '{similar,0,order_id}'),
               'similar 1 55000000-0000-4000-8000-0000000030c1', 'fx2 case 3: the page shows the 18:00 sale');
select test.eq(pg_temp.kept3('c2', '18:20', 'cash_crc', 2200), 'true', 'fx2 case 3: another kept sale (18:20) arrives before the manager confirms');
select test.eq(public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n3' || '-004', :'d3', '18:10', 'cash_crc', 2200) || '{"confirm_similar": true}') ->> 'ok', 'true',
               'fx2 case 3: the manager confirms another sale');
-- case 4
select test.eq(pg_temp.kept3('d1', '10:00', 'sinpe', 1300), 'true', 'fx2 case 4: a till uploads a kept 10:00 sale');
select public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n3' || '-005', :'d3', '10:20', 'sinpe', 1300)) as c4 \gset
select test.eq((:'c4'::jsonb ->> 'error') || ' ' || jsonb_array_length(:'c4'::jsonb -> 'similar') || ' ' || (:'c4'::jsonb #>> '{similar,0,order_id}'),
               'similar 1 55000000-0000-4000-8000-0000000030d1', 'fx2 case 4: the page shows the 10:00 sale for a note of 10:20');
select test.eq(public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n3' || '-005', :'d3', '20:00', 'sinpe', 1300) || '{"confirm_similar": true}') ->> 'ok', 'true',
               'fx2 case 4: the manager corrects the hour to 20:00 and records the note');
-- cases 5 and 6 (fx3): what the page answered goes to variables, checked after the split's assertion
select pg_temp.kept3('51', '19:00', 'cash_crc', 2900) as c5_kept \gset
select public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n3' || '-007', :'d3', '19:10', 'cash_crc', 2900)) as c5_007 \gset
select public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n3' || '-007', :'d3', '19:10', 'cash_crc', 2900) || '{"confirm_similar": true}')
       ->> 'ok' as c5_007_ok \gset
select public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n3' || '-008', :'d3', '19:20', 'cash_crc', 2900)) as c5_008 \gset
select public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n3' || '-008', :'d3', '22:30', 'cash_crc', 2900) || '{"confirm_similar": true}')
       ->> 'ok' as c5_008_ok \gset
select pg_temp.kept3('61', '15:00', 'card', 3300) as c6_kept \gset
select public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n3' || '-009', :'d3', '15:10', 'card', 3300)) as c6_009 \gset
select public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n3' || '-010', :'d3', '15:10', 'card', 3300) || '{"confirm_similar": true}')
       ->> 'ok' as c6_010_ok \gset
-- split
select test.eq(public.papel_registrar(test.staff('ana'), '4826', pg_temp.nota('P' || :'n3' || '-006', :'d3', '12:10', 'sinpe', 1700)) ->> 'ok', 'true',
               'fx2 split: a note of 12:10, ₡1700 SINPE');
reset role;
-- the bill and its part as the server keeps them after a part payment (tab_pay: the part is a sale of its own with part_of,
-- the bill keeps what is left), dated on the third day and reaching the server late
insert into public.orders (id, created_at, total_crc, payment_method, paid, status, source, needs_kitchen, station, guest_name, parts_crc, parts_items_crc)
  values ('55000000-0000-4000-8000-0000000030e0', public.cr_day_start(:'d3') + interval '12 hours', 1700, 'sinpe', true, 'done', 'front', false, 'Terraza', 'Mesa 4', 1700, 0);
insert into public.order_items (order_id, item_name, price_crc, qty) values ('55000000-0000-4000-8000-0000000030e0', 'Americano', 1700, 2);
insert into public.orders (id, created_at, total_crc, payment_method, paid, status, source, needs_kitchen, station, guest_name, part_of, notes)
  values ('55000000-0000-4000-8000-0000000030e1', public.cr_day_start(:'d3') + interval '12 hours 5 minutes', 1700, 'sinpe', true, 'done', 'front', false, 'Terraza', 'Mesa 4',
          '55000000-0000-4000-8000-0000000030e0', 'Part of Mesa 4');
-- what the page showed and what the confirmations recorded
select test.eq((select count(*) from pg_temp.shown('P' || :'n3' || '-003', 'papel_rechazada')) || ' ' || (select count(*) from pg_temp.shown('P' || :'n3' || '-003', 'papel_venta'))
               || ' ' || (select count(*) from (select * from pg_temp.shown('P' || :'n3' || '-003', 'papel_rechazada')
                                                except select * from pg_temp.shown('P' || :'n3' || '-003', 'papel_venta')) x),
               '12 12 0', 'fx2 case 2: the confirmation recorded the same twelve sales the page showed');
select test.eq((select string_agg(s, ' ' order by s collate "C") from pg_temp.shown('P' || :'n3' || '-004', 'papel_venta') s) || ' / '
               || (select string_agg(s, ' ' order by s collate "C") from pg_temp.shown('P' || :'n3' || '-004', 'papel_rechazada') s),
               '55000000-0000-4000-8000-0000000030c1 55000000-0000-4000-8000-0000000030c2 / 55000000-0000-4000-8000-0000000030c1',
               'fx2 case 3: the confirmation recorded both sales, the page had shown one');
select test.eq((select coalesce(string_agg(s, ' '), 'none') from pg_temp.shown('P' || :'n3' || '-005', 'papel_venta') s) || ' / '
               || (select string_agg(s, ' ') from pg_temp.shown('P' || :'n3' || '-005', 'papel_rechazada') s),
               'none / 55000000-0000-4000-8000-0000000030d1', 'fx2 case 4: the 20:00 note was recorded with no look-alike; the 10:20 one had shown the sale');
-- when each note went in and each sale arrived: the order of the story (the first note six hours ago; case 1's note after
-- its sale arrived, and so on)
set local session_replication_role = replica;
update public.paper_notes set entered_at = now() - interval '6 hours' where number = 'P' || :'n3' || '-001';
update public.orders set received_at = now() - interval '5 hours' where id = '55000000-0000-4000-8000-0000000030a1';
update public.paper_notes set entered_at = now() - interval '290 minutes' where number = 'P' || :'n3' || '-002';
update public.orders set received_at = now() - interval '4 hours' where id::text like '55000000-0000-4000-8000-0000000030b_';
update public.paper_notes set entered_at = now() - interval '230 minutes' where number = 'P' || :'n3' || '-003';
update public.orders set received_at = now() - interval '3 hours' where id = '55000000-0000-4000-8000-0000000030c1';
update public.orders set received_at = now() - interval '170 minutes' where id = '55000000-0000-4000-8000-0000000030c2';
update public.paper_notes set entered_at = now() - interval '160 minutes' where number = 'P' || :'n3' || '-004';
update public.orders set received_at = now() - interval '2 hours' where id = '55000000-0000-4000-8000-0000000030d1';
update public.paper_notes set entered_at = now() - interval '110 minutes' where number = 'P' || :'n3' || '-005';
update public.paper_notes set entered_at = now() - interval '90 minutes' where number = 'P' || :'n3' || '-006';
update public.orders set received_at = now() - interval '1 hour' where id::text like '55000000-0000-4000-8000-0000000030e_';
-- cases 5 and 6: each note registered after its sale arrived
update public.orders set received_at = now() - interval '50 minutes' where id = '55000000-0000-4000-8000-000000003051';
update public.paper_notes set entered_at = now() - interval '45 minutes' where number = 'P' || :'n3' || '-007';
update public.paper_notes set entered_at = now() - interval '40 minutes' where number = 'P' || :'n3' || '-008';
update public.orders set received_at = now() - interval '35 minutes' where id = '55000000-0000-4000-8000-000000003061';
update public.paper_notes set entered_at = now() - interval '30 minutes' where number = 'P' || :'n3' || '-010';
set local session_replication_role = origin;
\set QUIET on
\set out_file `mktemp`
\pset format unaligned
\pset tuples_only on
savepoint report4;
\o :out_file
\ir ../../supabase/tools/ventas-papel.sql
\o
rollback to savepoint report4;
\set out4 `cat :'out_file'`
\set out_removed `rm -f :'out_file'`
\pset format aligned
\pset tuples_only off
create temp table t4 as
select m, c, (c ->> 'posible_doble')::boolean as doble from jsonb_array_elements(:'out4'::jsonb -> 'caja_subida_despues') with ordinality f(c, m) where c ->> 'dia' = :'d3';
select test.eq((select string_agg((c ->> 'marcada') || ' · ' || (c ->> 'total') || ' ' || (c ->> 'forma') || ' · ' || coalesce(c ->> 'productos', '-') || ' · '
                                  || (c ->> 'posible_doble') || ' · '
                                  || coalesce((select string_agg((x ->> 'numero') || ' ' || (x ->> 'hora') || ' (' || (x ->> 'por_que') || ')', ', ' order by n)
                                                 from jsonb_array_elements(c -> 'notas_parecidas') with ordinality e(x, n)), 'ninguna'), E'\n' order by m)
                  from t4 where c ->> 'total' not in ('3000', '2900', '3300')),
               '09:00 · 2500 tarjeta · 1× Americano · true · P' || :'n3' || '-002 14:00 (mismos productos, total y forma de pago)' || E'\n'
               || '10:00 · 1300 SINPE · 1× Americano · true · P' || :'n3' || '-005 20:00 (mismos productos, total y forma de pago)' || E'\n'
               || '12:00 · 1700 SINPE · 2× Americano · true · P' || :'n3' || '-006 12:10 (mismo total y forma de pago, a menos de una hora)' || E'\n'
               || '18:00 · 2200 efectivo · 1× Americano · false · ninguna' || E'\n'
               || '18:20 · 2200 efectivo · 1× Americano · true · P' || :'n3' || '-004 18:10 (mismo total y forma de pago, a menos de una hora · mismos productos, total y forma de pago)',
               'fx2 cases 1, 3, 4 and split: a note stays next to a late sale unless the page showed that sale for it and the manager confirmed');
select test.eq((select count(*) || ' ' || count(*) filter (where doble) || ' · ' || string_agg((c ->> 'recibo') || ' ' || (c #>> '{notas_parecidas,0,numero}') || ' '
                                                                                             || (c #>> '{notas_parecidas,0,hora}'), '') filter (where doble)
                  from t4 where c ->> 'total' = '3000'),
               '13 1 · ' || (select o.receipt_no from public.orders o where o.id::text like '55000000-0000-4000-8000-0000000030b_'
                               and o.id::text not in (select * from pg_temp.shown('P' || :'n3' || '-003', 'papel_rechazada'))) || ' P' || :'n3' || '-003 16:30',
               'fx2 case 2: the thirteen are listed; only the one the page never showed is a possible double, next to the 16:30 note');
select test.eq((select count(*) filter (where c ->> 'recibo' = (select receipt_no::text from public.orders where id = '55000000-0000-4000-8000-0000000030e0')) || ' '
                       || count(*) filter (where c ->> 'recibo' = (select receipt_no::text from public.orders where id = '55000000-0000-4000-8000-0000000030e1')) from t4),
               '1 0', 'fx2 split: the bill paid in parts is listed, its part is not');
-- cases 5 and 6 (fx3): what the page answered, what the log holds, and the report
select test.eq(:'c5_kept' || ' · ' || (:'c5_007'::jsonb ->> 'error') || ' ' || jsonb_array_length(:'c5_007'::jsonb -> 'similar') || ' '
               || (:'c5_007'::jsonb #>> '{similar,0,order_id}') || ' · ' || :'c5_007_ok' || ' · ' || (:'c5_008'::jsonb ->> 'error') || ' '
               || jsonb_array_length(:'c5_008'::jsonb -> 'similar') || ' ' || (:'c5_008'::jsonb #>> '{similar,0,order_id}') || ' '
               || (:'c5_008'::jsonb #>> '{similar,1,paper}') || ' · ' || :'c5_008_ok',
               'true · similar 1 55000000-0000-4000-8000-000000003051 · true · similar 2 55000000-0000-4000-8000-000000003051 P' || :'n3' || '-007 · true',
               'fx3 case 5: the page shows the 19:00 sale for the 19:10 note (confirmed), then for the 19:20 note (with the 19:10 note); corrected to 22:30, it goes in');
select test.eq((select string_agg(s, ' ') from pg_temp.shown('P' || :'n3' || '-007', 'papel_venta') s) || ' / '
               || (select count(*) || ' ' || string_agg(s, ' ') filter (where s = '55000000-0000-4000-8000-000000003051')
                     from pg_temp.shown('P' || :'n3' || '-008', 'papel_rechazada') s) || ' / '
               || (select coalesce(string_agg(s, ' '), 'none') from pg_temp.shown('P' || :'n3' || '-008', 'papel_venta') s),
               '55000000-0000-4000-8000-000000003051 / 2 55000000-0000-4000-8000-000000003051 / none',
               'fx3 case 5: the log holds the sale confirmed for the 19:10 note and shown for the 19:20 one, which went in at 22:30 without it');
select test.eq((select (c ->> 'marcada') || ' · ' || (c ->> 'total') || ' ' || (c ->> 'forma') || ' · ' || (c ->> 'posible_doble') || ' · '
                       || coalesce((select string_agg((x ->> 'numero') || ' ' || (x ->> 'hora') || ' (' || (x ->> 'por_que') || ')', ', ' order by n)
                                      from jsonb_array_elements(c -> 'notas_parecidas') with ordinality e(x, n)), 'ninguna')
                  from t4 where c ->> 'total' = '2900'),
               '19:00 · 2900 efectivo · true · P' || :'n3' || '-008 22:30 (mismos productos, total y forma de pago)',
               'fx3 case 5: confirmed for the 19:10 note, the sale is still a possible double beside the 22:30 note it was shown for and not confirmed with');
select test.eq(:'c6_kept' || ' · ' || (:'c6_009'::jsonb ->> 'error') || ' ' || jsonb_array_length(:'c6_009'::jsonb -> 'similar') || ' '
               || (:'c6_009'::jsonb #>> '{similar,0,order_id}') || ' · ' || :'c6_010_ok',
               'true · similar 1 55000000-0000-4000-8000-000000003061 · true',
               'fx3 case 6: the page shows the 15:00 sale for note 009; with the number corrected to 010, the note goes in');
select test.eq((select string_agg(s, ' ') from pg_temp.shown('P' || :'n3' || '-009', 'papel_rechazada') s) || ' / '
               || (select string_agg(s, ' ') from pg_temp.shown('P' || :'n3' || '-010', 'papel_venta') s) || ' / '
               || (select count(*) from public.audit_log a where a.action = 'papel_rechazada' and a.target_id = 'P' || :'n3' || '-010'),
               '55000000-0000-4000-8000-000000003061 / 55000000-0000-4000-8000-000000003061 / 0',
               'fx3 case 6: the log holds the refusal under 009 and note 010 with the sale among its look-alikes; no refusal under 010');
select test.eq((select (c ->> 'marcada') || ' · ' || (c ->> 'total') || ' ' || (c ->> 'forma') || ' · ' || (c ->> 'posible_doble') || ' · '
                       || coalesce((select string_agg((x ->> 'numero') || ' ' || (x ->> 'hora') || ' (' || (x ->> 'por_que') || ')', ', ' order by n)
                                      from jsonb_array_elements(c -> 'notas_parecidas') with ordinality e(x, n)), 'ninguna')
                  from t4 where c ->> 'total' = '3300'),
               '15:00 · 3300 tarjeta · true · P' || :'n3' || '-010 15:10 (mismo total y forma de pago, a menos de una hora · mismos productos, total y forma de pago)',
               'fx3 case 6: a sale shown under note 009 is still a possible double beside note 010, recorded under the corrected number');

select test.done();
rollback;
