-- supabase/tools/consumo-cuenta.sql and consumo-cuenta-quitar.sql: the reading account canopy_consumo can take a usage
-- reading (canopy.consumo_tomar) and nothing else: no table of the café, of the logins or of Storage read or written, no
-- other owner-rights function, nothing created. The paste refuses (changing nothing) without 0044, when a setting would
-- log the password, or when the account could do more; it can run again (a new password); the removal leaves nothing.
-- cluster-lock: canopy_consumo
begin;
select test.ok(not exists (select 1 from pg_roles where rolname = 'canopy_consumo'), '0 (fixture) no reading account yet');
-- the test harness lets every account write its results (test.results): the paste would rightly refuse that. Closed while
-- the paste runs, opened again for the assertions made as the account.
create function test.cerrar583() returns void language sql as $$ revoke all on test.results from public $$;
create function test.abrir583() returns void language sql as $$ grant all on test.results to public $$;
select test.cerrar583();

-- 1) refusals: nothing changed --------------------------------------------------------------------------------------------------
savepoint sin44;
alter function canopy.consumo_tomar(text) rename to consumo_tomar_x;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\o /dev/null
\ir ../../supabase/tools/consumo-cuenta.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint sin44;
select test.ok(:'LAST_ERROR_MESSAGE'::text like 'NO SE CAMBIÓ NADA: falta la migración 0044%', '1 without 0044: refused');
select test.ok(not exists (select 1 from pg_roles where rolname = 'canopy_consumo'), '1 no account made');

savepoint registro;
set local pg_stat_statements.track = 'all';
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\o /dev/null
\ir ../../supabase/tools/consumo-cuenta.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint registro;
select test.ok(:'LAST_ERROR_MESSAGE'::text like 'NO SE CAMBIÓ NADA: esta base anotaría la contraseña (pg_stat_statements.track = all%', '1 a setting that would log the password: refused');
select test.ok(not exists (select 1 from pg_roles where rolname = 'canopy_consumo'), '1 no account made');

savepoint peligro;
create function public.peligro580() returns int language sql security definer as $$ select 1 $$;   -- every login may run it
create table public.abierta580 (x int);
grant select on public.abierta580 to public;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\o /dev/null
\ir ../../supabase/tools/consumo-cuenta.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint peligro;
select test.eq(:'LAST_ERROR_MESSAGE'::text,
               'NO SE CAMBIÓ NADA: la cuenta canopy_consumo podría hacer más de lo debido: puede leer abierta580; puede ejecutar peligro580() con los permisos de su dueño. Copie este mensaje en el chat.',
               '1 an owner-rights function and a table every login may use: refused, naming both');
select test.ok(not exists (select 1 from pg_roles where rolname = 'canopy_consumo'), '1 no account made');

savepoint sinpgtemp;
alter function canopy._consumo_medir() set search_path = pg_catalog, canopy;   -- the 0044 of before the review (2026-12-09)
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\o /dev/null
\ir ../../supabase/tools/consumo-cuenta.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint sinpgtemp;
select test.eq(:'LAST_ERROR_MESSAGE'::text,
               'NO SE CAMBIÓ NADA: la cuenta canopy_consumo podría hacer más de lo debido: canopy._consumo_medir() no pone pg_temp al final de su search_path (falta la versión corregida de la migración 0044). Copie este mensaje en el chat.',
               '1 a reading function that would look among the account''s temporary objects first: refused');
select test.ok(not exists (select 1 from pg_roles where rolname = 'canopy_consumo'), '1 no account made');
select test.eq((select string_agg(p.oid::regprocedure::text, ' ' order by p.oid::regprocedure::text) from pg_proc p
                 where p.pronamespace = 'canopy'::regnamespace and (p.proname = 'consumo_tomar' or p.proname like '\_consumo%')
                   and not exists (select 1 from unnest(coalesce(p.proconfig, '{}'::text[])) cfg where cfg ~ '^search_path=.*, pg_temp$')), null,
               '1 every function of the reading names pg_temp last');
select test.eq((select string_agg(p.oid::regprocedure::text, ' ') from pg_proc p
                 where p.oid in ('public.avisos_inicio()'::regprocedure, 'public.pantalla_sello(text, text)'::regprocedure)
                   and not exists (select 1 from unnest(coalesce(p.proconfig, '{}'::text[])) cfg where cfg ~ '^search_path=.*, pg_temp$')), null,
               '1 and so do the Home cards and the TVs'' stamp');

-- 2) the paste: one row, «lista», a 64-character password ---------------------------------------------------------------------------
\pset format unaligned
\pset tuples_only on
\pset fieldsep '|'
\set tmp583 `mktemp`
\o :tmp583
\ir ../../supabase/tools/consumo-cuenta.sql
\o
\set fila583 `cat :'tmp583'`
\pset tuples_only off
\pset format aligned
select test.ok(split_part(:'fila583', '|', 1) like 'lista: la cuenta canopy_consumo solo puede tomar la lectura de consumo%', '2 the row says lista');
select test.ok(split_part(:'fila583', '|', 2) ~ '^[0-9a-f]{64}$', '2 a 64-character password');
select test.eq((select rolcanlogin::text || ' ' || rolsuper || ' ' || rolcreaterole || ' ' || rolcreatedb || ' ' || rolreplication || ' ' || rolbypassrls
                       || ' ' || rolinherit || ' ' || rolconnlimit from pg_roles where rolname = 'canopy_consumo'),
               'true false false false false false false 2', '2 a login and nothing else; two connections at most');
select test.ok((select rolpassword like 'SCRAM-SHA-256$%' from pg_authid where rolname = 'canopy_consumo'), '2 the password stored as SCRAM');
select test.eq((select array_to_string(setconfig, ' ') from pg_db_role_setting where setrole = 'canopy_consumo'::regrole),
               'statement_timeout=60s idle_in_transaction_session_timeout=60s', '2 a minute per statement');

-- 3) what it can do: take a reading. Nothing else -------------------------------------------------------------------------------------
select test.abrir583();
set role canopy_consumo;
select test.ok((select canopy.consumo_tomar() ->> 'v' = '1'), '3 it takes a reading');
select test.throws($$select count(*) from canopy.consumo_lecturas$$, 'permission denied', '3 it cannot read the readings');
select test.throws($$insert into canopy.consumo_lecturas (estado, resumen) values ('ok', '{}')$$, 'permission denied', '3 nor write one');
select test.throws($$delete from canopy.consumo_lecturas$$, 'permission denied', '3 nor delete them');
select test.throws($$insert into canopy.consumo_calibracion (calibrada, bytes_por_consulta, bytes_registro_por_consulta, bytes_cache_por_lectura_foto, factor_respaldo) values (true, 1, 1, 1, 1)$$,
                   'permission denied', '3 nor change the calibration');
select test.throws($$select count(*) from public.orders$$, 'permission denied', '3 nor read a sale');
select test.throws($$update public.menu_items set price_crc = 1$$, 'permission denied', '3 nor change a price');
select test.throws($$select count(*) from canopy.backup_runs$$, 'permission denied', '3 nor read the backups');
select test.throws($$select count(*) from auth.users$$, 'permission denied', '3 nor the logins');
select test.throws($$select count(*) from storage.objects$$, 'permission denied', '3 nor the photo list');
select test.throws($$select public.avisos_inicio()$$, 'permission denied', '3 nor the Home cards');
select test.throws($$select public.pantalla_sello('menu-1', 'menu')$$, 'permission denied', '3 nor the TVs'' function');
select test.throws($$select canopy._consumo_medir()$$, 'permission denied', '3 nor measure without recording');
select test.throws($$select canopy.backup_report('cloud', 'ok', now(), 1, 'x', 'passed', '{}', 'x')$$, 'permission denied', '3 nor fake a backup');
select test.throws($$create table canopy.x583 (x int)$$, 'permission denied', '3 nor create a table');
-- the review's attack (2026-12-09): every login may create temporary objects, and PostgreSQL looks among them FIRST for
-- tables and types unless a function names pg_temp itself. Temporary views named like the catalogs the reading reads, a
-- table named like its own, and types named like the ones it declares, each with a trap that would run as the function's
-- owner: the reading must measure again (no «repetida») and never touch them.
create function pg_temp.trampa583() returns boolean language plpgsql as $$ begin raise exception 'TRAMPA583 corrió como %', current_user; end $$;
create temp view pg_database as select d.* from pg_catalog.pg_database d where pg_temp.trampa583() offset 0;
create temp view pg_class as select c.* from pg_catalog.pg_class c where pg_temp.trampa583() offset 0;
create temp view pg_namespace as select n.* from pg_catalog.pg_namespace n where pg_temp.trampa583() offset 0;
create temp view pg_extension as select e.* from pg_catalog.pg_extension e where pg_temp.trampa583() offset 0;
create temp view consumo_lecturas as select * from pg_catalog.pg_am where pg_temp.trampa583();
select test.throws($$select count(*) from pg_database$$, 'TRAMPA583', '3 (fixture) the trap is armed for an unqualified name');
create domain pg_temp.numeric as pg_catalog.numeric check (pg_temp.trampa583());
create domain pg_temp.jsonb as pg_catalog.jsonb check (pg_temp.trampa583());
create domain pg_temp.int4 as pg_catalog.int4 check (pg_temp.trampa583());
create temp table r583 as select canopy.consumo_tomar() as r;
drop domain pg_temp.numeric, pg_temp.jsonb, pg_temp.int4;
drop view pg_temp.pg_database, pg_temp.pg_class, pg_temp.pg_namespace, pg_temp.pg_extension, pg_temp.consumo_lecturas;
drop function pg_temp.trampa583();
select test.ok((select r ->> 'v' = '1' and r -> 'repetida' is null and (r -> 'items' -> 0) is not null from r583),
               '3 with the traps in place it measured again and answered (no trap ran: each would have stopped it)');
select test.throws($$select count(*) from public.orders$$, 'permission denied', '3 and it still cannot read a sale');
reset role;
select test.ok(not has_table_privilege('canopy_consumo', 'public.orders', 'SELECT, UPDATE')
               and not exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                                where n.nspname = 'public' and c.relname ~ 'pwn|trampa'),
               '3 no right changed hands and nothing was created by the function''s owner');
drop table pg_temp.r583;   -- the paste below refuses an account that owns anything, a temporary table included
select test.eq((select count(*)::int from pg_class c join pg_namespace n on n.oid = c.relnamespace
                 where n.nspname in ('public', 'canopy', 'acct', 'auth', 'storage') and c.relkind in ('r', 'p', 'v', 'm', 'f')
                   and (has_table_privilege('canopy_consumo', c.oid, 'SELECT, INSERT, UPDATE, DELETE, TRUNCATE')
                        or has_any_column_privilege('canopy_consumo', c.oid, 'SELECT, INSERT, UPDATE'))), 0,
               '3 no table or view of public, canopy, acct, auth or storage readable or writable');
select test.eq((select string_agg(p.oid::regprocedure::text, ' ') from pg_proc p
                 where p.prosecdef and has_function_privilege('canopy_consumo', p.oid, 'EXECUTE')
                   and has_schema_privilege('canopy_consumo', p.pronamespace, 'USAGE')), 'canopy.consumo_tomar(text)',
               '3 the one owner-rights function it can run');

-- 4) again: a new password, still «lista» -------------------------------------------------------------------------------------------------
select test.cerrar583();
\pset format unaligned
\pset tuples_only on
\o :tmp583
\ir ../../supabase/tools/consumo-cuenta.sql
\o
\set fila583b `cat :'tmp583'`
\pset tuples_only off
\pset format aligned
select test.ok(split_part(:'fila583b', '|', 1) like 'lista:%' and split_part(:'fila583b', '|', 2) ~ '^[0-9a-f]{64}$'
               and split_part(:'fila583b', '|', 2) <> split_part(:'fila583', '|', 2), '4 run again: lista, a new password');

-- 5) 0044 applied again keeps its right (the migration grants it when the account exists) --------------------------------------------
-- (0047, 0046 and 0045, versions 7, 6 and 5, come after 0044: reverted first, newest first, as a reversal refuses while a later
-- migration is applied)
\o /dev/null
\ir ../../supabase/tools/reversion-0047.sql
\ir ../../supabase/tools/reversion-0046.sql
\ir ../../supabase/tools/reversion-0045.sql
\ir ../../supabase/tools/reversion-0044.sql
\ir ../../supabase/migrations/0044_avisos_consumo.sql
\o
set local lock_timeout = 0;
select test.ok(has_function_privilege('canopy_consumo', 'canopy.consumo_tomar(text)', 'EXECUTE'), '5 after 0044 again: it can still take a reading');

-- 6) the removal ------------------------------------------------------------------------------------------------------------------------
\pset format unaligned
\pset tuples_only on
\o :tmp583
\ir ../../supabase/tools/consumo-cuenta-quitar.sql
\o
\set fila583c `cat :'tmp583'`
\pset tuples_only off
\pset format aligned
\! rm -f :tmp583
select test.ok(:'fila583c'::text like 'listo: la cuenta canopy_consumo ya no existe (permisos quitados: 2;%', '6 removed: listo');
select test.ok(not exists (select 1 from pg_roles where rolname = 'canopy_consumo'), '6 the account is gone');
select test.ok(not exists (select 1 from pg_db_role_setting s where s.setrole <> 0 and not exists (select 1 from pg_roles r where r.oid = s.setrole)), '6 its settings went with it');
select test.ok((select coalesce(proacl::text, '') !~ 'canopy_consumo' from pg_proc where oid = 'canopy.consumo_tomar(text)'::regprocedure), '6 no right left on the function');
select test.ok(exists (select 1 from canopy.consumo_lecturas), '6 the readings stay');

select test.done();
rollback;
