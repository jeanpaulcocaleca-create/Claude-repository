-- supabase/tools/reversion-0045.sql alone: undoes migration 0045 (version 5, the till's and the kitchen's one-call read) and
-- 0045 then applies again. It refuses while 0045 is not applied or a later migration is; it drops the four functions and
-- the index of 0045 and nothing else, deletes or changes no row (no order, line or setting: consultas_quieto stays, with
-- the value the owner gave it), and takes version 45 off the ledger; release-check then says [45] is missing and no
-- function a page needs is (the pages of version 5 fall back to today's read by themselves: spec 460). 0047 (version 7)
-- and 0046 (version 6) come after 0045: they are reverted first, newest first, so [45, 46, 47] are missing and so are the
-- seven functions of 0046 (0047's are not on release-check's list: the pages read as before without them). 0045 then applies
-- again over that: the same functions (text and rights) and index, no row added or changed. Twice.
begin;
create function test.fns595() returns table (k text, h text, acl text) language sql stable as $$
  select p.oid::regprocedure::text, md5(p.prosrc), coalesce(p.proacl::text, '-') from pg_proc p
   where p.pronamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) $$;
create function test.trg595() returns table (k text) language sql stable as $$
  select tgrelid::regclass::text || '.' || tgname || ':' || tgfoid::regprocedure::text || ':' || tgenabled::text from pg_trigger where not tgisinternal $$;
create function test.idx595() returns table (k text) language sql stable as $$
  select indexrelid::regclass::text || ':' || pg_get_indexdef(indexrelid) from pg_index
   where indrelid in (select oid from pg_class where relnamespace = 'public'::regnamespace) $$;
create function test.data595() returns table (k text, v text) language plpgsql stable as $$
declare r record;
begin
  for r in select c.oid::regclass::text as n from pg_class c where c.relkind in ('r', 'p') and c.oid <> 'canopy.migrations'::regclass
              and c.relnamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) order by 1 loop
    k := r.n;
    execute format('select count(*) || '':'' || coalesce(md5(string_agg(x::text, E''\n'' order by x::text)), ''-'') from %s x', r.n) into v;
    return next;
  end loop;
end $$;
create function test.diff595(a text, b text) returns text language plpgsql as $$
declare res text;
begin
  execute format('select coalesce(string_agg(distinct k, '' '' order by k), '''') from ('
                 || '(select j ->> ''k'' from (select to_jsonb(x) from %1$s x except select to_jsonb(y) from %2$s y) q(j)) union all '
                 || '(select j ->> ''k'' from (select to_jsonb(y) from %2$s y except select to_jsonb(x) from %1$s x) q(j))) z(k)', a, b) into res;
  return res;
end $$;

-- 0047 (version 7, the public site's reads) and 0046 (version 6, the kept punches) come after: reverted first, newest first
-- (a reversal refuses while a later migration is applied)
\o /dev/null
\ir ../../supabase/tools/reversion-0047.sql
\ir ../../supabase/tools/reversion-0046.sql
\o

-- 0) under 0045: a live order on the till, the quiet setting turned on by the owner --------------------------------------------
insert into public.orders (id, total_crc, payment_method, status, paid, source, station, needs_kitchen, pickup_number, accepted_at)
  values ('59500000-0000-4000-8000-000000000001', 2000, 'card', 'preparing', true, 'front', 'Caja', true, 41, now());
insert into public.order_items (order_id, item_name, price_crc, qty) values ('59500000-0000-4000-8000-000000000001', 'Café', 2000, 1);
insert into public.settings (key, value, updated_by) values ('consultas_quieto', '"on"', 'prueba 595');
select test.login('cafe'); set role authenticated;
select public.caja_en_vivo() ->> 'sello' as sello45 \gset
select test.eq(public.caja_en_vivo(:'sello45') - 'abierto' - 'abre_en' - 'xmax' - 'nxip', '{"igual": true, "quieto": true}'::jsonb, '0 (fixture) under 0045: the one-call read answers «igual», quiet on');
reset role;
create temp table f45 as select * from test.fns595();
create temp table t45 as select * from test.trg595();
create temp table i45 as select * from test.idx595();
create temp table d45 as select * from test.data595();

-- 1) a later migration applied: refused with its message, nothing changed ------------------------------------------------------
insert into canopy.migrations (version, name) values (46, 'siguiente de prueba');
savepoint later;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\set LAST_ERROR_SQLSTATE 00000
\o /dev/null
\ir ../../supabase/tools/reversion-0045.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint later;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'Hay una migración posterior a la 0045 aplicada (46): revierta esa primero. No se cambió nada.', '1 refused with its message');
delete from canopy.migrations where version = 46;
select test.eq(test.diff595('f45', '(select * from test.fns595())') || test.diff595('i45', '(select * from test.idx595())')
               || test.diff595('d45', '(select * from test.data595())'), '', '1 nothing changed');

-- 2) the reversal ---------------------------------------------------------------------------------------------------------------
\o /dev/null
\ir ../../supabase/tools/reversion-0045.sql
\o
set local lock_timeout = 0;   -- as before the reversal (it sets its own for the transaction)
select test.eq(public.canopy_schema_version(), 44, '2 back at version 44');
select test.eq((select string_agg(f.k, ' ' order by f.k collate "C") from f45 f where not exists (select 1 from test.fns595() g where g.k = f.k)),
               'caja_en_vivo(text,timestamp with time zone,timestamp with time zone) cocina_en_vivo(text,timestamp with time zone) consultas_horario(timestamp with time zone) consultas_horario_cafe()',
               '2 exactly the four functions of 0045 are gone');
select test.eq(test.diff595('(select * from f45 where k not like ''c%_en_vivo(%'' and k not like ''consultas_horario%'')', '(select * from test.fns595())'), '', '2 every other function as it was');
select test.eq(test.diff595('t45', '(select * from test.trg595())'), '', '2 no trigger changed (0045 adds none)');
select test.eq(test.diff595('i45', '(select * from test.idx595())'),
               'orders_en_vivo_idx:CREATE INDEX orders_en_vivo_idx ON public.orders USING btree (created_at) WHERE ((voided_at IS NULL) AND ((status = ANY (ARRAY[''new''::text, ''preparing''::text, ''ready''::text])) OR ((paid IS FALSE) AND (status <> ''cancelled''::text))))',
               '2 exactly its index is gone');
select test.eq(test.diff595('d45', '(select * from test.data595())'), '', '2 no order, line, setting (or any other row) deleted or changed');
select test.eq(public.setting('consultas_quieto'), '"on"'::jsonb, '2 the setting keeps the owner''s value (harmless: nothing reads it)');
-- while reverted: a page of version 5 gets «function not found» (it then reads as today); today's read works as always
select test.login('cafe'); set role authenticated;
select test.throws($$select public.caja_en_vivo()$$, 'does not exist', '2 the till''s one-call read is gone (the page falls back to today''s read)');
select test.throws($$select public.cocina_en_vivo()$$, 'does not exist', '2 the kitchen''s too');
select test.throws($$select public.consultas_horario()$$, 'does not exist', '2 and the hours (the pages then look at today''s rhythm: spec 460)');
select test.eq((select count(*)::int from public.orders where voided_at is null and status in ('new', 'preparing', 'ready') and created_at >= public.cr_today_start()
                   and id = '59500000-0000-4000-8000-000000000001'), 1, '2 today''s read still finds the live order');
reset role;
\pset format unaligned
\pset tuples_only on
\set tmp595 `mktemp`
\o :tmp595
\ir ../../supabase/tools/release-check.sql
\o
\set j595 `cat :'tmp595'`
\pset tuples_only off
\pset format aligned
select test.eq((:'j595'::jsonb) -> 'migrations_missing', '[45, 46, 47]'::jsonb, '2 release-check.sql: migrations_missing = [45, 46, 47] (47 and 46 reverted first)');
\set hdr595 `cd "$(git rev-parse --show-toplevel)" && grep -oE 'migrations_missing = [[][0-9, ]*[]]' supabase/tools/reversion-0045.sql | head -1 | sed 's/^migrations_missing = //'`
select test.eq((:'j595'::jsonb) -> 'migrations_missing', nullif(:'hdr595', '')::jsonb, '2 the header of reversion-0045.sql says the migrations_missing that release-check.sql gives');
select test.eq((:'j595'::jsonb) -> 'functions_missing', '["reloj_guardada_confirmar", "reloj_guardada_subir", "reloj_guardadas_estado", "reloj_guardadas_lista", "reloj_guardadas_periodo", "reloj_guardadas_revisar", "reloj_marcar"]'::jsonb,
               '2 release-check.sql: no function the pages need is missing but the seven of 0046, reverted first (the pages work without 0045)');
create temp table d44 as select * from test.data595();

-- 3) 0045 again ----------------------------------------------------------------------------------------------------------------
\o /dev/null
\ir ../../supabase/migrations/0045_menos_consultas.sql
\o
select test.eq(public.canopy_schema_version(), 45, '3 applied again: version 45');
select test.eq(test.diff595('f45', '(select * from test.fns595())') || test.diff595('t45', '(select * from test.trg595())')
               || test.diff595('i45', '(select * from test.idx595())'), '', '3 the same functions (text and rights), triggers and index as the first time');
select test.eq(test.diff595('d44', '(select * from test.data595())'), '', '3 no row added or changed (the setting keeps the owner''s value)');
select test.login('cafe'); set role authenticated;
select test.eq(public.caja_en_vivo(:'sello45') - 'abierto' - 'abre_en' - 'xmax' - 'nxip', '{"igual": true, "quieto": true}'::jsonb, '3 the same stamp as before the reversal: the screens go on with «igual»');
reset role;
create temp table d45b as select * from test.data595();
\o /dev/null
\ir ../../supabase/tools/reversion-0045.sql
\ir ../../supabase/migrations/0045_menos_consultas.sql
\o
select test.eq(public.canopy_schema_version() || ' ' || test.diff595('f45', '(select * from test.fns595())') || test.diff595('i45', '(select * from test.idx595())')
               || test.diff595('d45b', '(select * from test.data595())'), '45 ', '4 reverted and applied a second time: the same');

-- 5) the reversal when 0045 is not applied: refused with its message ---------------------------------------------------------
\o /dev/null
\ir ../../supabase/tools/reversion-0045.sql
\o
savepoint notyet;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\o /dev/null
\ir ../../supabase/tools/reversion-0045.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint notyet;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'La migración 0045 no está aplicada: no hay nada que revertir. No se cambió nada.', '5 a second reversal is refused with its message');

select test.done();
rollback;
