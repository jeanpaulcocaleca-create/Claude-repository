-- supabase/tools/reversion-0042.sql alone: undoes migration 0042 (the menu-photos bucket's limit and file types) and 0042
-- then applies again. It refuses while 0042 is not applied, while a later migration is, or when what the bucket had before
-- is not kept; it gives the bucket back EXACTLY the limit and the types it had just before 0042 (none in the build; a 50 MB
-- limit with image/* when that is what it had), keeps it public, touches no photo and no row of the café, creates no
-- bucket where there is none, and takes version 42 off the ledger. 0042 then applies again over that, as the first time.
begin;
create function test.data565() returns table (k text, v text) language plpgsql stable as $$
declare r record;
begin
  for r in select c.oid::regclass::text as n from pg_class c where c.relkind in ('r', 'p') and c.oid <> 'canopy.migrations'::regclass
              and c.relnamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) order by 1 loop
    k := r.n;
    execute format('select count(*) || '':'' || coalesce(md5(string_agg(x::text, E''\n'' order by x::text)), ''-'') from %s x', r.n) into v;
    return next;
  end loop;
end $$;
create function test.bucket565() returns text language sql stable as $$
  select row(public, file_size_limit, allowed_mime_types)::text from storage.buckets where id = 'menu-photos' $$;
create function test.objects565() returns text language sql stable as $$
  select count(*) || ':' || coalesce(md5(string_agg(o::text, E'\n' order by o.name)), '-') from storage.objects o $$;
-- 0044 (warnings) and 0043 (the chat guard) come after: reverted first (a reversal refuses while a later migration is applied)
\o /dev/null
-- 0047 (version 7), 0046 (version 6), 0045 (version 5) and 0044 (version 4) come after: reverted first, newest first
\ir ../../supabase/tools/reversion-0047.sql
\ir ../../supabase/tools/reversion-0046.sql
\ir ../../supabase/tools/reversion-0045.sql
\ir ../../supabase/tools/reversion-0044.sql
\ir ../../supabase/tools/reversion-0043.sql
\o
insert into storage.objects (bucket_id, name, metadata) values
  ('menu-photos', 'a1000000-0000-4000-8000-000000000565-1761700000000.png', '{"size": 2730000}'),
  ('menu-photos', 'a1000000-0000-4000-8000-000000000565-1761700000000-1374x1145.g.jpg', '{"size": 310000}');
create temp table d42 as select * from test.data565();
select test.objects565() as o42 \gset

-- 1) a later migration applied: refused, nothing changed ------------------------------------------------------------------
insert into canopy.migrations (version, name) values (43, 'siguiente de prueba');
savepoint later;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\set LAST_ERROR_SQLSTATE 00000
\o /dev/null
\ir ../../supabase/tools/reversion-0042.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint later;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'Hay una migración posterior a la 0042 aplicada (43): revierta esa primero. No se cambió nada.', '1 refused with its message');
delete from canopy.migrations where version = 43;
select test.eq(test.bucket565(), '(t,1048576,"{image/jpeg,image/png,application/json}")', '1 the limit stays');

-- 2) what the bucket had before is missing: refused (never a guess) -----------------------------------------------------------
create temp table kept565 as select * from canopy.deposito_fotos_antes;
delete from canopy.deposito_fotos_antes;
savepoint nokept;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\o /dev/null
\ir ../../supabase/tools/reversion-0042.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint nokept;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'No está guardado lo que el depósito menu-photos tenía antes de la 0042: no se cambió nada. Avise antes de seguir.', '2 refused with its message');
insert into canopy.deposito_fotos_antes select * from kept565;
select test.eq(public.canopy_schema_version(), 42, '2 still at 0042');

-- 3) the reversal -------------------------------------------------------------------------------------------------------------
\o /dev/null
\ir ../../supabase/tools/reversion-0042.sql
\o
select test.eq(public.canopy_schema_version(), 41, '3 back at version 41');
select test.eq(test.bucket565(), '(t,,)', '3 the bucket as before 0042: public, no limit, no list of types');
select test.eq(test.objects565(), :'o42', '3 no photo touched');
select test.eq((select string_agg(k, ' ') from (select k, v from d42 except select k, v from test.data565()) x), null, '3 no row changed (what was kept stays)');
\pset format unaligned
\pset tuples_only on
\set tmp565 `mktemp`
\o :tmp565
\ir ../../supabase/tools/release-check.sql
\o
\set j565 `cat :'tmp565'`
\pset tuples_only off
\pset format aligned
select test.eq(((:'j565'::jsonb) -> 'migrations_applied') @> '[42]'::jsonb, false, '3 release-check.sql: 42 no longer applied');
select test.eq((:'j565'::jsonb) -> 'migrations_missing', '[42, 43, 44, 45, 46, 47]'::jsonb, '3 release-check.sql: migrations_missing = [42 to 47] (43 to 47 reverted first)');
\set hdr565 `cd "$(git rev-parse --show-toplevel)" && grep -oE 'migrations_missing = [[][0-9, ]*[]]' supabase/tools/reversion-0042.sql | head -1 | sed 's/^migrations_missing = //'`
select test.eq((:'j565'::jsonb) -> 'migrations_missing', nullif(:'hdr565', '')::jsonb, '3 the header of reversion-0042.sql says the migrations_missing that release-check.sql gives');
select test.eq((:'j565'::jsonb) -> 'storage_policies_missing', '[]'::jsonb, '3 release-check.sql: every Storage rule still there');
-- the reversal again: refused (0042 is not applied)
savepoint again;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\o /dev/null
\ir ../../supabase/tools/reversion-0042.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint again;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'La migración 0042 no está aplicada: no hay nada que revertir. No se cambió nada.', '3 a second reversal is refused');

-- 4) 0042 again, as the first time ---------------------------------------------------------------------------------------------
\o /dev/null
\ir ../../supabase/migrations/0042_fotos_tope.sql
\o
select test.eq(public.canopy_schema_version(), 42, '4 applied again: version 42');
select test.eq(test.bucket565(), '(t,1048576,"{image/jpeg,image/png,application/json}")', '4 the limit and the types as the first time');
select test.eq(test.objects565(), :'o42', '4 no photo touched');
select test.eq((select string_agg(k, ' ') from (select k, v from d42 except select k, v from test.data565()) x), 'canopy.deposito_fotos_antes',
               '4 only what was kept is read again (its time); no row of the café changed');

-- 5) a bucket that had its own limit before 0042 gets exactly that back --------------------------------------------------------
\o /dev/null
\ir ../../supabase/tools/reversion-0042.sql
\o
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) select b.id, b.name, b.public, 52428800, array['image/*'] from storage.buckets b where b.id = 'menu-photos' on conflict (id) do update set file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
\o /dev/null
\ir ../../supabase/migrations/0042_fotos_tope.sql
\ir ../../supabase/tools/reversion-0042.sql
\o
select test.eq(test.bucket565(), '(t,52428800,{image/*})', '5 its own 50 MB and image/* back, exactly');

-- 6) a project without the bucket: the reversal creates none --------------------------------------------------------------------
\o /dev/null
\ir ../../supabase/migrations/0042_fotos_tope.sql
\o
delete from storage.objects where bucket_id = 'menu-photos';
delete from storage.buckets where id = 'menu-photos';
\o /dev/null
\ir ../../supabase/tools/reversion-0042.sql
\o
select test.eq(public.canopy_schema_version(), 41, '6 reverted');
select test.eq((select count(*)::int from storage.buckets where id = 'menu-photos'), 0, '6 no bucket created');

select test.done();
rollback;
