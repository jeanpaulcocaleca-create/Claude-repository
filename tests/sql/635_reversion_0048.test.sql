-- supabase/tools/reversion-0048.sql: undoes the contract (supabase/contrato/0048_sitio_contrato.sql) and gives back EXACTLY
-- what it closed: every table's rights, the default rights of new tables, each photo rule's roles (also one made «for
-- everyone», public); it changes no row and leaves 0047 as it is. It refuses while 0048 is not applied, without its
-- note, or with a later migration. The contract then applies again over it, and the chain 0048 → 0047 reverts in order.
-- Twice.
begin;
-- the refusal before anything (its own connection: this file's transaction holds no lock yet)
\set db635 :DBNAME
\set out635 `cd "$(git rev-parse --show-toplevel)" && psql -X -q -v ON_ERROR_STOP=1 --single-transaction -d :'db635' -f supabase/tools/reversion-0048.sql 2>&1 | grep -o 'ERROR: .*' | head -1`
select test.eq(:'out635'::text, 'ERROR:  La migración 0048 no está aplicada: no hay nada que revertir. No se cambió nada.', '1 refused while 0048 is not applied');

create function test.data635() returns table (k text, v text) language plpgsql stable as $$
declare r record;
begin
  for r in select c.oid::regclass::text as n from pg_class c where c.relkind in ('r', 'p') and c.oid <> 'canopy.migrations'::regclass
              and c.relname <> 'sitio_contrato_antes'
              and c.relnamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) order by 1 loop
    k := r.n;
    execute format('select count(*) || '':'' || coalesce(md5(string_agg(x::text, E''\n'' order by x::text)), ''-'') from %s x', r.n) into v;
    return next;
  end loop;
end $$;
/* every right a visitor or the staff could be given or lose here: the tables', the default ones, the photo rules' roles */
create function test.rights635() returns table (k text, v text) language sql stable as $$
  select 'acl:' || c.oid::regclass::text, coalesce(c.relacl::text, '-') from pg_class c
   where c.relnamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) and c.relkind in ('r', 'p', 'v', 'm', 'f')
     and c.relname <> 'sitio_contrato_antes'
  union all
  select 'default:' || d.defaclrole::regrole || ':' || coalesce(d.defaclnamespace::regnamespace::text, '*') || ':' || d.defaclobjtype::text, d.defaclacl::text
    from pg_default_acl d
  union all
  select 'policy:' || p.policyname, p.roles::text || ' ' || p.cmd::text || ' ' || coalesce(p.qual, '') from pg_policies p where p.schemaname = 'storage'
$$;
create function test.diff635(a text, b text) returns text language plpgsql as $$
declare res text;
begin
  execute format('select coalesce(string_agg(distinct k, '' '' order by k), '''') from ('
                 || '(select j ->> ''k'' from (select to_jsonb(x) from %1$s x except select to_jsonb(y) from %2$s y) q(j)) union all '
                 || '(select j ->> ''k'' from (select to_jsonb(y) from %2$s y except select to_jsonb(x) from %1$s x) q(j))) z(k)', a, b) into res;
  return res;
end $$;

-- 0) under 0047, before the contract, with a second photo reading rule made «for everyone» (public) ------------------------------------
create policy "fotos para todos 635" on storage.objects for select using (bucket_id = 'menu-photos');
create temp table r47 as select * from test.rights635();
create temp table d47 as select * from test.data635();
select test.eq(public.canopy_schema_version(), 47, '0 (fixture) version 47');

-- 1) the contract, then a later migration: the reversal is refused, nothing changed ------------------------------------------------
\o /dev/null
\ir ../../supabase/contrato/0048_sitio_contrato.sql
\o
set local lock_timeout = 0;
create temp table r48 as select * from test.rights635();
select test.ok(test.diff635('r47', 'r48') <> '', '1 (fixture) the contract changed the rights');
insert into canopy.migrations (version, name) values (49, 'siguiente de prueba');
savepoint later;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\set LAST_ERROR_SQLSTATE 00000
\o /dev/null
\ir ../../supabase/tools/reversion-0048.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint later;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'Hay una migración posterior a la 0048 aplicada (49): revierta esa primero. No se cambió nada.', '1 refused with a later migration, with its message');
delete from canopy.migrations where version = 49;
select test.eq(test.diff635('r48', '(select * from test.rights635())'), '', '1 nothing changed');

-- 2) the reversal ---------------------------------------------------------------------------------------------------------------------
\o /dev/null
\ir ../../supabase/tools/reversion-0048.sql
\o
set local lock_timeout = 0;
select test.eq(public.canopy_schema_version(), 47, '2 back at 47');
select test.eq(test.diff635('r47', '(select * from test.rights635())'), '', '2 every right exactly as before the contract (tables, new tables, the photo rules)');
select test.eq(test.diff635('d47', '(select * from test.data635())'), '', '2 no row changed');
select test.eq(to_regclass('canopy.sitio_contrato_antes'), null, '2 the note is gone');
select code as code635 from public.rooms where active order by number limit 1 \gset
select test.login('anon'); set role anon;
select test.ok((select count(*) from public.menu_items) > 0, '2 a visitor reads the menu table again (an old page works again)');
select test.eq((select string_agg(k, ' ' order by k collate "C") from jsonb_object_keys(public.sitio_menu('qr', public.sitio_menu()::jsonb ->> 'sello')::jsonb) k), 'agotados now sello v', '2 sitio_menu(forma, tengo): the tiny answer for a visitor');
select test.eq(public.sitio_vivo('menu', 'menu-1', public.sitio_vivo('menu', 'menu-1')::jsonb ->> 'h')::jsonb ->> 'igual', 'true', '2 sitio_vivo(pagina, tv, h): «igual» for a visitor');
select test.eq(public.sitio_vivo('publicador', null, public.sitio_publicacion()::jsonb ->> 'sello')::jsonb ->> 'igual', 'true', '2 the publisher''s tiny question: «igual» with the public key');
select test.eq((select string_agg(k, ' ' order by k collate "C") from jsonb_object_keys(public.sitio_menu_habitacion(:'code635', 'habitacion', public.sitio_menu()::jsonb ->> 'sello')::jsonb) k), 'agotados now ok sello v',
               '2 sitio_menu_habitacion(code, forma, tengo): the tiny answer with ok, for a visitor');
reset role;
\pset format unaligned
\pset tuples_only on
\set tmp635 `mktemp`
\o :tmp635
\ir ../../supabase/tools/release-check.sql
\o
\set j635 `cat :'tmp635'`
\! rm -f :tmp635
\pset tuples_only off
\pset format aligned
select test.eq((:'j635'::jsonb) -> 'anon_reads_tables',
               '["app_settings", "board_group_slides", "board_settings", "chat_questions", "menu_categories", "menu_items"]'::jsonb,
               '2 release-check.sql: anon_reads_tables is the six tables again');
select test.eq((:'j635'::jsonb) -> 'anon_reads_new_tables', 'true'::jsonb, '2 release-check.sql: new tables readable without a session again, as before');
select test.eq((:'j635'::jsonb) -> 'anon_lists_menu_photos', '["fotos para todos 635", "menu photos read"]'::jsonb,
               '2 release-check.sql: both photo reading rules as before (one for anon and the staff, one for everyone)');

-- 3) the contract again, the same; and the chain 0048 → 0047 reverts in order ------------------------------------------------------
\o /dev/null
\ir ../../supabase/contrato/0048_sitio_contrato.sql
\o
set local lock_timeout = 0;
select test.eq(test.diff635('r48', '(select * from test.rights635())'), '', '3 applied again: the same rights as the first time');
\o /dev/null
\ir ../../supabase/tools/reversion-0048.sql
\ir ../../supabase/contrato/0048_sitio_contrato.sql
\ir ../../supabase/tools/reversion-0048.sql
\ir ../../supabase/tools/reversion-0047.sql
\o
set local lock_timeout = 0;
select test.eq(public.canopy_schema_version(), 46, '3 reverted, applied, reverted, then 0047 reverted too: back at 46');
select test.eq(test.diff635('r47', '(select * from test.rights635())'), '', '3 the rights as before (0047 never changed any)');
select test.eq(test.diff635('d47', '(select * from test.data635())'), '', '3 no row changed');

select test.done();
rollback;
