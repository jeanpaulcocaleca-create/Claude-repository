-- supabase/tools/ventas-papel.sql, the owner's read-only report of the paper sales (migration 0041): one row, one cell
-- «ventas_papel», JSON text with five sections in a fixed order (info, dias, notas, rechazadas, bitacora). The file runs as
-- shipped: its first statement makes the paste a read-only transaction. The scenario, relative to now(): the switch on for
-- the three days before yesterday; the first of them had its register closed and posted, the other two no register; three
-- notes recorded (one of them voided), two refused (a duplicate and a day outside the window); the first day posted again.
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
reset role;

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
select test.eq((select string_agg(k, ' ' order by n) from t550, json_object_keys(js) with ordinality x(k, n)), 'info dias notas rechazadas bitacora', 'the five sections, in this order');
create function pg_temp.val(variadic path text[]) returns text language sql stable as $$ select j #>> path from t550 $$;

-- info
select test.eq(pg_temp.val('info', 'solo_lectura'), 'on', 'info: read only');
select test.eq(pg_temp.val('info', 'informe'), 'Canopy OS · ventas en papel · solo lectura · v1', 'info: its name and version');
select test.eq(pg_temp.val('info', 'migracion'), '41', 'info: the migration');
select test.eq(pg_temp.val('info', 'interruptor', 'encendido') || ' · ' || pg_temp.val('info', 'interruptor', 'desde') || ' · ' || pg_temp.val('info', 'interruptor', 'hasta')
               || ' · ' || pg_temp.val('info', 'interruptor', 'aprobo_el_contador') || ' · ' || pg_temp.val('info', 'interruptor', 'donde_consta'),
               'true · ' || :'d1' || ' · ' || :'d3' || ' · Contadora 550 · correo del 550', 'info: the switch with its days and its approval');
select test.eq(pg_temp.val('info', 'notas_vigentes') || ' ' || pg_temp.val('info', 'notas_anuladas') || ' ' || pg_temp.val('info', 'total_vigente_crc'), '3 1 4500',
               'info: three notes standing (₡4 500), one voided');
-- dias
select test.eq((select string_agg(d ->> 'dia' || ' ' || (d ->> 'caja') || ' ' || (d #>> '{papel,notas}') || '/' || (d #>> '{papel,anuladas}') || ' ' || (d #>> '{papel,total}'), ' | ' order by d ->> 'dia')
                  from t550, jsonb_array_elements(j -> 'dias') d),
               :'d1' || ' cerrada ' || to_char((public.cr_day_start(:'d1') + interval '18 hours') at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') || ' 2/1 2800 | '
               || :'d2' || ' sin caja 1/0 1700 | ' || :'d3' || ' sin caja 0/0 0', 'dias: every day of the window, its register and its paper notes');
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
               || :'n2' || '-001 11:00 SINPE 1700 Ana -', 'notas: each note with its hour, method, total, approver and whether it was voided');
select test.ok((select bool_and(n ->> 'recibo' ~ '^[0-9]+$' and n -> 'marcas' @> '["paper_sale", "late_sync"]') from t550, jsonb_array_elements(j -> 'notas') n),
               'notas: each with its receipt and the server''s flags');
select test.ok((select n ->> 'anulada' ~ ' · Nota en papel anulada: era de otro día$' from t550, jsonb_array_elements(j -> 'notas') n where n ->> 'numero' = 'P' || :'n1' || '-002'),
               'notas: the void says when and why');
-- rechazadas
select test.eq((select string_agg(r ->> 'numero' || ' · ' || (r ->> 'motivo'), ' | ' order by r ->> 'cuando', r ->> 'numero') from t550, jsonb_array_elements(j -> 'rechazadas') r),
               'P' || :'n1' || '-001 · ya estaba registrada (ese número ya lo tiene otra nota) | P' || to_char(public.cr_today() - 1, 'DD') || '-001 · día fuera de los permitidos',
               'rechazadas: the duplicate and the day outside the window, with their reason in Spanish');
select test.ok((select r ->> 'venta_que_ya_lo_tiene' ~ ' · recibo [0-9]+ · ₡1500$' from t550, jsonb_array_elements(j -> 'rechazadas') r where r #>> '{motivo}' ~ '^ya estaba'),
               'rechazadas: the duplicate names the sale that has it');
-- bitacora
select test.eq(pg_temp.val('bitacora', 'anulaciones') || ' ' || jsonb_array_length((select j #> '{bitacora,interruptor}' from t550)), '1 1', 'bitacora: one void, one change of the switch');
select test.eq(pg_temp.val('bitacora', 'interruptor', '0', 'quien') || ' · ' || pg_temp.val('info', 'interruptor', 'cambiado_por'), 'contador · (correo tapado) · contador · (correo tapado)',
               'the e-mail of whoever switched it is covered');
-- nothing secret, nothing changed, nothing could be changed
select test.ok((select cell !~* '[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}' and cell !~ '4826|pin_hash|\$2[aby]\$' from t550), 'no e-mail, no PIN, no PIN hash');
select test.eq(:'before'::jsonb, :'after'::jsonb, 'every table the same before and after (rows and md5)');
select test.eq(:'read_only_after'::text, 'on', 'the paste is a read-only transaction');
select test.ok(:'try_insert' ~ '^25006 ', 'a write inside it is refused (25006)', 'got ' || :'try_insert');
select test.ok(:'try_post' ~ '^25006 ', 'posting inside it is refused too', 'got ' || :'try_post');

select test.done();
rollback;
