-- supabase/tools/reversion-0047.sql alone: undoes migration 0047 (version 7's fixed-shape public reads) and 0047 then
-- applies again. It refuses while 0047 is not applied or a later migration is; it drops exactly the fifteen functions of
-- 0047 and nothing else, changes no row and no right, and takes version 47 off the ledger. 0047 then applies again over
-- that: the same functions with the same rights. Twice. And 0047 itself refuses without 0046 (its first statement,
-- migration_begin), changing nothing (review 2026-12-10).
-- 0) 0047 on a copy where 0046 is not applied: refused at its first statement with its message, nothing of it created; on
--    its own connection, as the SQL Editor runs a paste, before this file's own transaction holds any lock (rolled back).
--    The count after the rollback shows the reversals left nothing behind; that the refusal comes before anything is created
--    is shown by the file itself: its first statement is migration_begin (second review, 2026-12-10: the count alone
--    could not tell, since the rollback also undoes whatever ran before the refusal)
\set db625 :DBNAME
\set out625 `cd "$(git rev-parse --show-toplevel)" && (echo 'begin;'; cat supabase/tools/reversion-0047.sql supabase/tools/reversion-0046.sql; echo 'savepoint s625;'; cat supabase/migrations/0047_sitio_publico.sql; echo 'rollback to savepoint s625;'; echo "select 'estado:' || max(version) || ':' || (select count(*) from pg_proc where proname ~ 'sitio_') from canopy.migrations;"; echo 'rollback;') | psql -X -q -At -v ON_ERROR_STOP=0 -d :'db625' 2>&1 | grep -o 'ERROR: .*\|estado:.*' | grep -v 'current transaction is aborted' | head -2 | paste -sd '|'`
begin;
select test.eq(:'out625'::text, 'ERROR:  Falta aplicar antes la migración 46. Esta es la 47; la última aplicada es 45. No se cambió nada.|estado:45:0',
               '0 without 0046, 0047 is refused with its message, and none of its functions is left');
\set first625 `cd "$(git rev-parse --show-toplevel)" && grep -v '^[[:space:]]*--' supabase/migrations/0047_sitio_publico.sql | grep -v '^[[:space:]]*$' | head -1`
select test.eq(:'first625'::text, 'select canopy.migration_begin(47, ''sitio_publico'');',
               '0 … refused at its FIRST statement: nothing of 0047 runs before the refusal (a paste run statement by statement creates none of its functions)');
create function test.fns625() returns table (k text, h text, acl text) language sql stable as $$
  select p.oid::regprocedure::text, md5(p.prosrc), coalesce(p.proacl::text, '-') from pg_proc p
   where p.pronamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) $$;
create function test.data625() returns table (k text, v text) language plpgsql stable as $$
declare r record;
begin
  for r in select c.oid::regclass::text as n from pg_class c where c.relkind in ('r', 'p') and c.oid <> 'canopy.migrations'::regclass
              and c.relnamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) order by 1 loop
    k := r.n;
    execute format('select count(*) || '':'' || coalesce(md5(string_agg(x::text, E''\n'' order by x::text collate "C")), ''-'') from %s x', r.n) into v;
    return next;
  end loop;
end $$;
create function test.diff625(a text, b text) returns text language plpgsql as $$
declare res text;
begin
  execute format('select coalesce(string_agg(distinct k collate "C", '' '' order by k collate "C"), '''') from ('
                 || '(select j ->> ''k'' from (select to_jsonb(x) from %1$s x except select to_jsonb(y) from %2$s y) q(j)) union all '
                 || '(select j ->> ''k'' from (select to_jsonb(y) from %2$s y except select to_jsonb(x) from %1$s x) q(j))) z(k)', a, b) into res;
  return res;
end $$;

-- 0) under 0047 ----------------------------------------------------------------------------------------------------------------------
create temp table f47 as select * from test.fns625();
create temp table d47 as select * from test.data625();
create temp table g47 as select c.oid::regclass::text as t, coalesce(c.relacl::text, '-') as acl from pg_class c
 where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v', 'm');
select test.eq(public.canopy_schema_version(), 47, '0 (fixture) version 47');

-- 1) a later migration applied: refused with its message, nothing changed -----------------------------------------------------------
insert into canopy.migrations (version, name) values (48, 'siguiente de prueba');
savepoint later;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\set LAST_ERROR_SQLSTATE 00000
\o /dev/null
\ir ../../supabase/tools/reversion-0047.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint later;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'Hay una migración posterior a la 0047 aplicada (48): revierta esa primero. No se cambió nada.', '1 refused with its message');
delete from canopy.migrations where version = 48;
select test.eq(test.diff625('f47', '(select * from test.fns625())') || test.diff625('d47', '(select * from test.data625())'), '', '1 nothing changed');

-- 2) the reversal ---------------------------------------------------------------------------------------------------------------------
\o /dev/null
\ir ../../supabase/tools/reversion-0047.sql
\o
set local lock_timeout = 0;   -- as before the reversal (it sets its own for the transaction)
select test.eq(public.canopy_schema_version(), 46, '2 back at the version before (0046, version 6)');
select test.eq((select string_agg(f.k, ' ' order by f.k collate "C") from f47 f where not exists (select 1 from test.fns625() g where g.k = f.k)),
               'canopy._sitio_agotados() canopy._sitio_carta(text) canopy._sitio_compacto(jsonb) canopy._sitio_menu(boolean) canopy._sitio_pantallas() canopy._sitio_respuesta(text,text) canopy._sitio_resumen(text,text,jsonb,jsonb) canopy._sitio_sello(text) canopy._sitio_tablero() sitio_menu(text,text) sitio_menu_habitacion(text,text,text) sitio_pantalla(text) sitio_publicacion() sitio_tablero() sitio_vivo(text,text,text)',
               '2 exactly the fifteen functions of 0047 are gone');
select test.eq(test.diff625('(select * from f47 where k !~ ''sitio_'')', '(select * from test.fns625())'), '', '2 every other function as it was (text and rights)');
select test.eq(test.diff625('d47', '(select * from test.data625())'), '', '2 no row deleted or changed');
select test.eq((select count(*)::int from g47 g join pg_class c on c.oid = g.t::regclass where coalesce(c.relacl::text, '-') <> g.acl), 0, '2 no table''s rights changed');
\pset format unaligned
\pset tuples_only on
\set tmp625 `mktemp`
\o :tmp625
\ir ../../supabase/tools/release-check.sql
\o
\set j625 `cat :'tmp625'`
\! rm -f :tmp625
\pset tuples_only off
\pset format aligned
select test.eq((:'j625'::jsonb) -> 'migrations_missing', '[47]'::jsonb, '2 release-check.sql: migrations_missing = [47]');
\set hdr625 `cd "$(git rev-parse --show-toplevel)" && grep -oE 'migrations_missing = [[][0-9, ]*[]]' supabase/tools/reversion-0047.sql | head -1 | sed 's/^migrations_missing = //'`
select test.eq((:'j625'::jsonb) -> 'migrations_missing', nullif(:'hdr625', '')::jsonb, '2 the header of reversion-0047.sql says the migrations_missing that release-check.sql gives');
select test.eq((:'j625'::jsonb) -> 'functions_missing', '[]'::jsonb, '2 release-check.sql: no function the pages need is missing (they work without 0047: today''s reads)');
select test.eq((:'j625'::jsonb) -> 'anon_can_run', '["canopy_schema_version", "order_status", "pantalla_datos", "pantalla_sello", "place_room_order", "room_lookup"]'::jsonb,
               '2 release-check.sql: a visitor runs what it ran before 0047');

-- 3) 0047 again ---------------------------------------------------------------------------------------------------------------------
\o /dev/null
\ir ../../supabase/migrations/0047_sitio_publico.sql
\o
select test.eq(public.canopy_schema_version(), 47, '3 applied again: version 47');
select test.eq(test.diff625('f47', '(select * from test.fns625())'), '', '3 the same functions (text and rights) as the first time');
select test.eq(test.diff625('d47', '(select * from test.data625())'), '', '3 no row added or changed');
\o /dev/null
\ir ../../supabase/tools/reversion-0047.sql
\ir ../../supabase/migrations/0047_sitio_publico.sql
\o
select test.eq(public.canopy_schema_version() || ' ' || test.diff625('f47', '(select * from test.fns625())') || test.diff625('d47', '(select * from test.data625())'),
               '47 ', '4 reverted and applied a second time: the same');

-- 5) the reversal when 0047 is not applied: refused with its message ---------------------------------------------------------------
\o /dev/null
\ir ../../supabase/tools/reversion-0047.sql
\o
savepoint notyet;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\o /dev/null
\ir ../../supabase/tools/reversion-0047.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint notyet;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'La migración 0047 no está aplicada: no hay nada que revertir. No se cambió nada.', '5 a second reversal is refused with its message');

select test.done();
rollback;
