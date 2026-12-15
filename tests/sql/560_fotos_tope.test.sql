-- Migration 0042 (version 2 «Fotos livianas», docs/ACTIVACION-FOTOS.md): the menu-photos bucket takes files of at most
-- 1 MB and only JPEG, PNG and the photo button's record (JSON); what the bucket had just before is kept for the reversal;
-- nothing else changes: the bucket stays public, no photo (storage.objects row) is touched, the receipts bucket keeps its
-- settings, no bucket is created where there is none (a test project), no business record changes; what was kept is not
-- readable by the pages' roles, and the nightly backup account reads it like the rest of the canopy schema.
begin;
create function test.data560() returns table (k text, v text) language plpgsql stable as $$
declare r record;
begin
  for r in select c.oid::regclass::text as n from pg_class c where c.relkind in ('r', 'p')
              and c.oid not in ('canopy.migrations'::regclass, 'canopy.deposito_fotos_antes'::regclass)
              and c.relnamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) order by 1 loop
    k := r.n;
    execute format('select count(*) || '':'' || coalesce(md5(string_agg(x::text, E''\n'' order by x::text)), ''-'') from %s x', r.n) into v;
    return next;
  end loop;
end $$;
create function test.objects560() returns text language sql stable as $$
  select count(*) || ':' || coalesce(md5(string_agg(o::text, E'\n' order by o.name)), '-') from storage.objects o $$;
create function test.bucket560(b text) returns text language sql stable as $$
  select row(public, file_size_limit, allowed_mime_types)::text from storage.buckets where id = b $$;

-- 0044 (warnings) and 0043 (the chat guard) come after: reverted first (a reversal refuses while a later migration is applied)
\o /dev/null
-- 0047 (version 7), 0046 (version 6), 0045 (version 5) and 0044 (version 4) come after: reverted first, newest first
\ir ../../supabase/tools/reversion-0047.sql
\ir ../../supabase/tools/reversion-0046.sql
\ir ../../supabase/tools/reversion-0045.sql
\ir ../../supabase/tools/reversion-0044.sql
\ir ../../supabase/tools/reversion-0043.sql
\o
-- 1) as built: the limit, the types, what was there before
select test.eq(public.canopy_schema_version(), 42, '1 the build is at 0042 (0044 and 0043 reverted first)');
select test.eq((select name from canopy.migrations where version = 42), 'fotos_tope', '1 registered as fotos_tope');
select test.eq(test.bucket560('menu-photos'), '(t,1048576,"{image/jpeg,image/png,application/json}")',
               '1 menu-photos: still public, 1 MB a file, JPEG, PNG and JSON only');
select test.eq((select row(file_size_limit, allowed_mime_types)::text from canopy.deposito_fotos_antes where id = 'menu-photos'), '(,)',
               '1 what it had before (no limit, no list) kept for the reversal');
select test.eq(test.bucket560('expense-receipts'), '(f,,)', '1 the receipts bucket keeps its settings (private, no limit)');
select test.eq((select count(*)::int from storage.buckets), 2, '1 no bucket added');
select test.eq(has_table_privilege('anon', 'canopy.deposito_fotos_antes', 'select'), false, '1 a visitor cannot read what was kept');
select test.eq(has_table_privilege('authenticated', 'canopy.deposito_fotos_antes', 'select'), false, '1 a signed-in page cannot either');
select test.eq(has_table_privilege('authenticated', 'canopy.deposito_fotos_antes', 'insert,update,delete'), false, '1 nor change it');
select test.eq(has_table_privilege('canopy_backup', 'canopy.deposito_fotos_antes', 'select'), true,
               '1 the nightly backup account reads it, like every table of the canopy schema (its dump would stop otherwise)');

-- 2) applied over saved photos and other settings: the photos are not touched; what was there before is read again
\o /dev/null
\ir ../../supabase/tools/reversion-0042.sql
\o
insert into storage.objects (bucket_id, name, metadata) values
  ('menu-photos', 'a1000000-0000-4000-8000-000000000560-1761700000000.png', '{"size": 2730000, "mimetype": "image/png"}'),
  ('menu-photos', 'pantallas/5600.jpg', '{"size": 410000, "mimetype": "image/jpeg"}'),
  ('menu-photos', 'registro-fotos/20261208T150000000Z-x-reducir.json', '{"size": 400, "mimetype": "application/json"}');
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) select b.id, b.name, b.public, 52428800, array['image/*'] from storage.buckets b where b.id = 'menu-photos' on conflict (id) do update set file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
create temp table d560 as select * from test.data560();
select test.objects560() as o560 \gset
\o /dev/null
\ir ../../supabase/migrations/0042_fotos_tope.sql
\o
select test.eq(test.bucket560('menu-photos'), '(t,1048576,"{image/jpeg,image/png,application/json}")', '2 the limit and the types again');
select test.eq((select row(file_size_limit, allowed_mime_types)::text from canopy.deposito_fotos_antes where id = 'menu-photos'), '(52428800,{image/*})',
               '2 what the bucket had at that moment (50 MB, image/*) is what the reversal will give back');
select test.eq(test.objects560(), :'o560', '2 no photo touched (rows and metadata as they were): the limit is only checked on upload');
select test.eq((select string_agg(k, ' ') from (select k, v from d560 except select k, v from test.data560()) x), null, '2 no row of the café changed');

-- 3) a project without the bucket (a test project: tests/rehearsal deletes it): no bucket is created, nothing is kept
\o /dev/null
\ir ../../supabase/tools/reversion-0042.sql
\o
delete from storage.objects where bucket_id = 'menu-photos';
delete from storage.buckets where id = 'menu-photos';
delete from canopy.deposito_fotos_antes;
\o /dev/null
\ir ../../supabase/migrations/0042_fotos_tope.sql
\o
select test.eq(public.canopy_schema_version(), 42, '3 applied');
select test.eq((select count(*)::int from storage.buckets where id = 'menu-photos'), 0, '3 no menu-photos bucket created');
select test.eq((select count(*)::int from canopy.deposito_fotos_antes), 0, '3 nothing kept');
select test.eq(test.bucket560('expense-receipts'), '(f,,)', '3 the receipts bucket untouched');

select test.done();
rollback;
