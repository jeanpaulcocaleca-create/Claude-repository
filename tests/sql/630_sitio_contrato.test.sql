-- supabase/contrato/0048_sitio_contrato.sql (version 7, part 2, the contract; held out of supabase/migrations/ until the
-- owner applies it, docs/ACTIVACION-SITIO-PUBLICO.md): a visitor (anon) can no longer read any table of public, a table
-- created later is not readable either, and the menu photos can no longer be listed without a session; everything a
-- public page or a TV needs still runs (the fixed-shape functions of 0047, pantalla_datos and its stamp, the room's
-- functions) and the home page's question log still takes its rows. The staff (authenticated) reads as before. What was
-- closed is noted exactly; no business row changes. Refused without 0047, and a second time.
begin;
-- 1) the refusals, each on its own connection as the SQL Editor runs a paste (one transaction: the first error stops it
--    and nothing stays), before this file's own transaction holds any lock they would wait for -----------------------------
\set db630 :DBNAME
\set out630a `cd "$(git rev-parse --show-toplevel)" && cat supabase/tools/reversion-0047.sql supabase/contrato/0048_sitio_contrato.sql | psql -X -q -v ON_ERROR_STOP=1 --single-transaction -d :'db630' 2>&1 | grep -o 'ERROR: .*' | head -1`
\set out630b `cd "$(git rev-parse --show-toplevel)" && cat supabase/contrato/0048_sitio_contrato.sql supabase/contrato/0048_sitio_contrato.sql | psql -X -q -v ON_ERROR_STOP=1 --single-transaction -d :'db630' 2>&1 | grep -o 'ERROR: .*' | head -1`
select test.eq(:'out630a'::text, 'ERROR:  Falta aplicar antes la migración 47. Esta es la 48; la última aplicada es 44. No se cambió nada.',
               '1 without 0047 the contract is refused at its first statement, with its message');
select test.eq(:'out630b'::text, 'ERROR:  La migración 48 (sitio_contrato) ya estaba aplicada: no se cambió nada.',
               '1 applied twice: the second is refused with its message');

create function test.data630() returns table (k text, v text) language plpgsql stable as $$
declare r record;
begin
  for r in select c.oid::regclass::text as n from pg_class c where c.relkind in ('r', 'p')
              and c.oid not in ('canopy.migrations'::regclass) and c.relname <> 'sitio_contrato_antes'
              and c.relnamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) order by 1 loop
    k := r.n;
    execute format('select count(*) || '':'' || coalesce(md5(string_agg(x::text, E''\n'' order by x::text)), ''-'') from %s x', r.n) into v;
    return next;
  end loop;
end $$;
/* what a visitor gets reading a table: 'ok' or the SQLSTATE of the refusal */
create function test.lee630(t text) returns text language plpgsql as $$
begin
  execute 'set local role anon';
  execute format('select count(*) from public.%I', t);
  execute 'reset role';
  return 'ok';
exception when others then
  return sqlstate;
end $$;
grant execute on function test.lee630(text) to public;

-- 2) under 0047, before the contract (the fixture; the refusals above left nothing) -----------------------------------------------------------------------------------
select test.eq(public.canopy_schema_version(), 47, '2 (fixture) version 47, nothing of 0048 there');
select test.eq(to_regclass('canopy.sitio_contrato_antes'), null, '2 (fixture) no note of 0048');
insert into storage.objects (bucket_id, name) values ('menu-photos', 'prueba-630.jpg');
select test.eq((select string_agg(c.relname, ' ' order by c.relname) from pg_class c
                 where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v', 'm', 'f') and has_table_privilege('anon', c.oid, 'SELECT')),
               'app_settings board_group_slides board_settings chat_questions menu_categories menu_items', '2 (fixture) a visitor reads these six tables today');
select test.eq(test.lee630('menu_items'), 'ok', '2 (fixture) and really reads the menu');
select test.login('anon'); set role anon;
select test.eq((select count(*)::int from storage.objects where bucket_id = 'menu-photos'), 1, '2 (fixture) a visitor lists the menu photos');
reset role;
create temp table d0 as select * from test.data630();

-- 3) the contract ----------------------------------------------------------------------------------------------------------------
\o /dev/null
\ir ../../supabase/contrato/0048_sitio_contrato.sql
\o
set local lock_timeout = 0;
select test.eq(public.canopy_schema_version(), 48, '3 version 48');
select test.eq((select count(*)::int from pg_class c
                 where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v', 'm', 'f')
                   and (has_table_privilege('anon', c.oid, 'SELECT') or has_any_column_privilege('anon', c.oid, 'SELECT'))), 0,
               '3 no table or view of public is readable without a session');
select test.eq((select string_agg(t || '=' || test.lee630(t), ' ' order by t) from unnest(array['app_settings', 'board_group_slides', 'board_settings',
                 'chat_questions', 'menu_categories', 'menu_items']) t),
               'app_settings=42501 board_group_slides=42501 board_settings=42501 chat_questions=42501 menu_categories=42501 menu_items=42501',
               '3 a visitor reading any of the six tables is refused (permission denied: PostgREST answers 401)');
select test.eq((select string_agg(cosa || '=' || valor::text, ' ' order by cosa) from canopy.sitio_contrato_antes),
               'defecto:postgres=["SELECT"] regla:menu photos read=["anon", "authenticated"] tabla:app_settings=["SELECT"] tabla:board_group_slides=["SELECT"] '
               || 'tabla:board_settings=["SELECT"] tabla:chat_questions=["SELECT"] tabla:menu_categories=["SELECT"] tabla:menu_items=["SELECT"]',
               '3 what was closed is noted, exactly');
select test.eq((select count(*)::int from information_schema.role_table_grants where table_schema = 'canopy' and table_name = 'sitio_contrato_antes'
                   and grantee in ('anon', 'authenticated', 'PUBLIC')), 0, '3 the note is for nobody but the owner');
select test.eq((select coalesce(string_agg(k, ' ' order by k), '') from (
                  (select * from d0 except select * from test.data630()) union all (select * from test.data630() except select * from d0)) z),
               '', '3 no business row changed');

-- what the public pages and the TVs need still runs for a visitor
select test.login('anon'); set role anon;
select test.eq(jsonb_array_length(public.sitio_menu() -> 'menu') > 0, true, '3 sitio_menu() runs for a visitor (the home page, the QR menu, both TVs)');
select test.eq(public.sitio_tablero() ->> 'v', '1', '3 sitio_tablero() runs (the old board)');
select test.eq(public.sitio_vivo('menu', 'menu-1') ->> 'v', '1', '3 sitio_vivo() runs (the live read)');
select test.eq(public.sitio_menu_habitacion('no-existe') ->> 'error', 'unknown_room', '3 sitio_menu_habitacion() runs, with room_lookup''s rule');
select test.eq(jsonb_typeof(public.sitio_publicacion() -> 'pantallas'), 'object', '3 sitio_publicacion() runs (the publisher, with the public key)');
select test.eq(jsonb_typeof(public.pantalla_datos('menu-1')), 'object', '3 pantalla_datos() runs (both TVs'' settings and slides)');
select test.eq(public.pantalla_sello('promos', 'promos-1') ->> 'v', '1', '3 pantalla_sello() runs (version 4''s stamp)');
select test.eq(public.room_lookup('no-existe') ->> 'ok', 'false', '3 room_lookup() runs');
select test.eq(public.canopy_schema_version(), 48, '3 canopy_schema_version() runs');
select test.lives($$insert into public.chat_questions (message, matched, answered, lang, session) values ('¿Abren mañana?', null, false, 'es', 'p630abcd')$$,
                  '3 the home page''s question log still takes a visitor''s row (INSERT without reading)');
select test.eq((select count(*)::int from storage.objects where bucket_id = 'menu-photos'), 0, '3 a visitor can no longer list the menu photos');
reset role;
select test.eq((select count(*)::int from public.chat_questions where session = 'p630abcd'), 1, '3 (the row is there)');
select test.eq((select public from storage.buckets where id = 'menu-photos'), true, '3 the photo bucket stays public: its addresses keep working');

-- the staff reads as before
select test.login('cafe'); set role authenticated;
select test.ok((select count(*) from public.menu_items) > 0 and (select count(*) from public.menu_categories) > 0, '3 a till (signed in) still reads the menu');
select test.ok((select count(*) from public.board_settings) >= 0 and (select count(*) from public.app_settings) >= 0, '3 and the board and the settings');
select test.eq((select count(*)::int from storage.objects where bucket_id = 'menu-photos'), 1, '3 the staff still lists the menu photos (the Menu Manager)');
reset role;

-- a table made later is not readable without a session either
create table public.t630 (x int);
select test.eq(has_table_privilege('anon', 'public.t630', 'SELECT'), false, '3 a table created later is not readable without a session');
select test.eq(has_table_privilege('authenticated', 'public.t630', 'SELECT'), true, '3 (the staff''s default rights did not change)');
drop table public.t630;

-- release-check.sql says so
\pset format unaligned
\pset tuples_only on
\set tmp630 `mktemp`
\o :tmp630
\ir ../../supabase/tools/release-check.sql
\o
\set j630 `cat :'tmp630'`
\! rm -f :tmp630
\pset tuples_only off
\pset format aligned
select test.eq((:'j630'::jsonb) -> 'anon_reads_tables', '[]'::jsonb, '3 release-check.sql: anon_reads_tables = []');
select test.eq((:'j630'::jsonb) -> 'storage_policies_missing', '[]'::jsonb, '3 release-check.sql: no photo rule missing (the reading rule is still there, for the staff)');
select test.eq((:'j630'::jsonb) -> 'migrations_missing', '[]'::jsonb, '3 release-check.sql: nothing missing');

select test.done();
rollback;
