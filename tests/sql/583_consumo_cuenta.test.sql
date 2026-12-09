-- supabase/tools/consumo-cuenta.sql and consumo-cuenta-quitar.sql: the reading account canopy_consumo can take a usage
-- reading (canopy.consumo_tomar) and nothing else: no table of the café, of the logins or of Storage read or written, no
-- other owner-rights function, nothing created. The paste refuses (changing nothing) without 0044, when a setting would
-- log the password, or when the account could do more; it can run again (a new password); the removal leaves nothing.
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
reset role;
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
\o /dev/null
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
