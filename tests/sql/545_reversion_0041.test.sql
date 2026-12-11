-- supabase/tools/reversion-0041.sql alone: undoes migration 0041 (sales noted on paper with their real date) and 0041 then
-- applies again. It refuses while 0041 is not applied or a later migration is; it drops the 13 functions of 0041 that pages
-- and the stock use, and the stock trigger, and nothing else (_papel_immutable and the two guards of the tables stay); it
-- deletes no data (the notes, the sales they created, their stock moves at the sale's time) and takes version 41 off the
-- ledger; the switch, a setting, is left OFF with a line in the log, so 0041 applied again starts off as the first time.
-- (13 functions: 6 the pages call and 7 internal.) While reverted, a new stock move of a paper sale takes the time it
-- happens, like any other. 0041 then applies again over that: every function as the first time, no row added or changed.
-- Twice.
begin;
create function test.fns545() returns table (k text, h text, acl text) language sql stable as $$
  select p.oid::regprocedure::text, md5(p.prosrc), coalesce(p.proacl::text, '-') from pg_proc p
   where p.pronamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) $$;
create function test.data545() returns table (k text, v text) language plpgsql stable as $$
declare r record;
begin
  for r in select c.oid::regclass::text as n from pg_class c where c.relkind in ('r', 'p') and c.oid <> 'canopy.migrations'::regclass
              and c.relnamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) order by 1 loop
    k := r.n;
    execute format('select count(*) || '':'' || coalesce(md5(string_agg(x::text, E''\n'' order by x::text)), ''-'') from %s x', r.n) into v;
    return next;
  end loop;
end $$;
create function test.diff545(a text, b text) returns text language plpgsql as $$
declare res text;
begin
  execute format('select coalesce(string_agg(distinct k, '' '' order by k), '''') from ('
                 || '(select j ->> ''k'' from (select to_jsonb(x) from %1$s x except select to_jsonb(y) from %2$s y) q(j)) union all '
                 || '(select j ->> ''k'' from (select to_jsonb(y) from %2$s y except select to_jsonb(x) from %1$s x) q(j))) z(k)', a, b) into res;
  return res;
end $$;
select (public.cr_today() - 2) as d1 \gset
select to_char(:'d1'::date, 'DD') as n1 \gset
-- 0044 (warnings), 0043 (the chat guard) and 0042 (light photos) come after: reverted first (a reversal refuses while a later migration is
-- applied)
\o /dev/null
-- 0047 (version 7), 0046 (version 6), 0045 (version 5) and 0044 (version 4) come after: reverted first, newest first
\ir ../../supabase/tools/reversion-0047.sql
\ir ../../supabase/tools/reversion-0046.sql
\ir ../../supabase/tools/reversion-0045.sql
\ir ../../supabase/tools/reversion-0044.sql
\ir ../../supabase/tools/reversion-0043.sql
\ir ../../supabase/tools/reversion-0042.sql
\o

-- 0) under 0041: the switch on for yesterday and the day before, one paper sale recorded -----------------------------------
select test.login('accountant', 'aal2'); set role authenticated;
select public.papel_interruptor(true, :'d1', public.cr_today() - 1, 'Contadora 545', public.cr_today(), null) ->> 'on' as sw \gset
reset role;
select test.login('cafe'); set role authenticated;
select public.papel_registrar(test.staff('ana'), '4826', jsonb_build_object('number', 'P' || :'n1' || '-001', 'day', :'d1', 'time', '10:00', 'payment_method', 'card',
         'lines', jsonb_build_array(jsonb_build_object('menu_item_id', (select id from public.menu_items where name = 'Americano'), 'price_crc', 1500, 'qty', 1)))) as r0 \gset
reset role;
select test.eq(:'sw' || ' ' || ((:'r0'::jsonb) ->> 'ok'), 'true true', '0 (fixture) switched on and one note recorded');
create temp table new545 as select p.oid::regprocedure::text as sig from pg_proc p where p.pronamespace = 'public'::regnamespace
   and p.proname in ('papel_interruptor_estado', 'papel_interruptor', 'papel_dia', 'papel_registrar', '_papel_registrar', 'papel_anular', '_papel_numero', '_papel_uuid',
                     '_papel_switch_json', '_papel_order_brief', '_papel_stock_move', 'papel_asentar', '_papel_ledger_start');
select test.eq((select count(*)::int from new545), 13, '0 the 13 functions the reversal takes away');
create temp table f41 as select * from test.fns545();
create temp table d41 as select * from test.data545();

-- 1) a later migration applied: refused, nothing changed ----------------------------------------------------------------------
insert into canopy.migrations (version, name) values (42, 'siguiente de prueba');
savepoint later;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\set LAST_ERROR_SQLSTATE 00000
\o /dev/null
\ir ../../supabase/tools/reversion-0041.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint later;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'Hay una migración posterior a la 0041 aplicada (42): revierta esa primero. No se cambió nada.', '1 refused with its message');
delete from canopy.migrations where version = 42;
select test.eq(test.diff545('f41', '(select * from test.fns545())') || test.diff545('d41', '(select * from test.data545())'), '', '1 nothing changed');

-- 2) the reversal -----------------------------------------------------------------------------------------------------------
\o /dev/null
\ir ../../supabase/tools/reversion-0041.sql
\o
select test.eq(public.canopy_schema_version(), 40, '2 back at version 40');
select test.eq((select string_agg(f.k, ' ' order by f.k) from f41 f where not exists (select 1 from test.fns545() g where g.k = f.k)),
               (select string_agg(sig, ' ' order by sig) from new545), '2 exactly the 13 functions are gone');
select test.eq(test.diff545('(select * from f41 where k not in (select sig from new545))', '(select * from test.fns545())'), '',
               '2 every other one as it was (_papel_immutable included)');
select test.eq((select string_agg(tgname, ' ' order by tgname) from pg_trigger where tgname like '%papel%' and not tgisinternal), null, '2 the stock trigger is gone');
select test.eq((select string_agg(tgname, ' ' order by tgname) from pg_trigger where tgname like 'paper_note%immutable' and not tgisinternal),
               'paper_note_stock_skips_immutable paper_notes_immutable', '2 the notes stay protected');
select test.eq(test.diff545('d41', '(select * from test.data545())'), 'audit_log paper_sales_switch', '2 no business row changed: notes, sales, stock');
select test.eq((select is_on || ' ' || changed_by || ' ' || accountant_name from public.paper_sales_switch), 'false reversión 0041 Contadora 545',
               '2 the switch is left off (its last approval stays on record)');
select test.eq((select count(*)::int from public.audit_log where action = 'papel_interruptor' and manager_name = 'reversión 0041' and details #>> '{before,is_on}' = 'true'), 1,
               '2 and the log says it was on');
select test.throws($$delete from public.paper_notes$$, 'paper_note_immutable', '2 a note still cannot be deleted');
\pset format unaligned
\pset tuples_only on
\set tmp545 `mktemp`
\o :tmp545
\ir ../../supabase/tools/release-check.sql
\o
\set j545 `cat :'tmp545'`
\pset tuples_only off
\pset format aligned
select test.eq((:'j545'::jsonb) -> 'migrations_missing', '[41, 42, 43, 44, 45, 46, 47]'::jsonb, '2 release-check.sql: migrations_missing = [41 to 47] (42 to 47 reverted first)');
\set hdr545 `cd "$(git rev-parse --show-toplevel)" && grep -oE 'migrations_missing = [[][0-9, ]*[]]' supabase/tools/reversion-0041.sql | head -1 | sed 's/^migrations_missing = //'`
select test.eq((:'j545'::jsonb) -> 'migrations_missing', nullif(:'hdr545', '')::jsonb, '2 the header of reversion-0041.sql says the migrations_missing that release-check.sql gives');
select test.eq((:'j545'::jsonb) -> 'functions_missing', '["papel_anular", "papel_asentar", "papel_dia", "papel_interruptor", "papel_interruptor_estado", "papel_registrar", "reloj_guardada_confirmar", "reloj_guardada_subir", "reloj_guardadas_estado", "reloj_guardadas_lista", "reloj_guardadas_periodo", "reloj_guardadas_revisar", "reloj_marcar"]'::jsonb,
               '2 release-check.sql: the six functions of the pages, and the seven of 0046 (reverted first)');
-- while reverted: the paper sale is an ordinary sale; voiding it in Caja is refused like any sale of a past day; the books post it
select test.login('cafe'); set role authenticated;
select test.eq(public.manager_void_order(test.staff('ana'), '4826', ((:'r0'::jsonb) ->> 'order_id')::uuid, 'prueba') ->> 'error', 'closed_day', '2 Caja treats it as any sale of a past day');
reset role;
select test.login('accountant', 'aal2'); set role authenticated;
select test.eq(public.acct_post_days(:'d1', public.cr_today() - 1) ->> 'entries', '1', '2 the books still post its day');
reset role;
create temp table d40 as select * from test.data545();

-- 3) 0041 again ----------------------------------------------------------------------------------------------------------------
\o /dev/null
\ir ../../supabase/migrations/0041_ventas_papel.sql
\o
select test.eq(public.canopy_schema_version(), 41, '3 applied again: version 41');
select test.eq(test.diff545('f41', '(select * from test.fns545())'), '', '3 every function as the first time');
select test.eq(test.diff545('d40', '(select * from test.data545())'), '', '3 no row added or changed');
select test.eq((select is_on from public.paper_sales_switch), false, '3 it starts with the switch off');
select test.login('cafe'); set role authenticated;
select test.eq(public.papel_registrar(test.staff('ana'), '4826', jsonb_build_object('number', 'P' || :'n1' || '-001', 'day', :'d1', 'time', '10:00', 'payment_method', 'card',
         'lines', jsonb_build_array(jsonb_build_object('menu_item_id', (select id from public.menu_items where name = 'Americano'), 'price_crc', 1500, 'qty', 1)))) ->> 'error',
               'switch_off', '3 so no note goes in until it is switched on again');
reset role;
select test.login('accountant', 'aal2'); set role authenticated;
select test.eq(public.papel_interruptor(true, :'d1', public.cr_today() - 1, 'Contadora 545', public.cr_today(), null) ->> 'on', 'true', '3 (switched on again)');
reset role;
select test.login('cafe'); set role authenticated;
select test.eq(public.papel_registrar(test.staff('ana'), '4826', jsonb_build_object('number', 'P' || :'n1' || '-001', 'day', :'d1', 'time', '10:00', 'payment_method', 'card',
         'lines', jsonb_build_array(jsonb_build_object('menu_item_id', (select id from public.menu_items where name = 'Americano'), 'price_crc', 1500, 'qty', 1)))) ->> 'error',
               'already', '3 the note recorded before the reversal is still known: never twice');
reset role;
create temp table d41b as select * from test.data545();
\o /dev/null
\ir ../../supabase/tools/reversion-0041.sql
\ir ../../supabase/migrations/0041_ventas_papel.sql
\o
select test.eq(public.canopy_schema_version() || ' ' || test.diff545('f41', '(select * from test.fns545())')
               || test.diff545('(select * from d41b where k not in (''audit_log'', ''paper_sales_switch''))',
                               '(select * from test.data545() where k not in (''audit_log'', ''paper_sales_switch''))')
               || (select is_on::text from public.paper_sales_switch), '41 false',
               '4 reverted and applied a second time: the same, and the switch off again');

select test.done();
rollback;
