-- supabase/tools/reversion-0046.sql alone: undoes migration 0046 (version 6, the punches kept on the tablet) and 0046
-- then applies again. It refuses while 0046 is not applied or a later migration is; it leaves the switch off (with a
-- line in the log when it was on), drops the 16 functions of 0046 and nothing else, deletes or changes no kept punch,
-- review or shift (the shifts made by approvals stay), keeps the two tables protected, and takes version 46 off the
-- ledger. 0046 then applies again over that: the same functions, triggers and indexes, no row added or changed, and the
-- switch still off. Twice. And when the owner set the switch while it was reverted (Home still lists it), 0046 applied
-- again starts off all the same, with a line in the log. Test PINs only (the seed's: Ana manager 4826, Luis staff 5284).
begin;
create function test.fns605() returns table (k text, h text, acl text) language sql stable as $$
  select p.oid::regprocedure::text, md5(p.prosrc), coalesce(p.proacl::text, '-') from pg_proc p
   where p.pronamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) $$;
create function test.trg605() returns table (k text) language sql stable as $$
  select tgrelid::regclass::text || '.' || tgname || ':' || tgfoid::regprocedure::text || ':' || tgenabled::text from pg_trigger where not tgisinternal $$;
create function test.idx605() returns table (k text) language sql stable as $$
  select indexrelid::regclass::text || ':' || pg_get_indexdef(indexrelid) from pg_index
   where indrelid in (select oid from pg_class where relnamespace = 'public'::regnamespace) $$;
create function test.data605() returns table (k text, v text) language plpgsql stable as $$
declare r record;
begin
  for r in select c.oid::regclass::text as n from pg_class c where c.relkind in ('r', 'p') and c.oid <> 'canopy.migrations'::regclass
              and c.relnamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) order by 1 loop
    k := r.n;
    execute format('select count(*) || '':'' || coalesce(md5(string_agg(x::text, E''\n'' order by x::text)), ''-'') from %s x', r.n) into v;
    return next;
  end loop;
end $$;
create function test.diff605(a text, b text) returns text language plpgsql as $$
declare res text;
begin
  execute format('select coalesce(string_agg(distinct k, '' '' order by k), '''') from ('
                 || '(select j ->> ''k'' from (select to_jsonb(x) from %1$s x except select to_jsonb(y) from %2$s y) q(j)) union all '
                 || '(select j ->> ''k'' from (select to_jsonb(y) from %2$s y except select to_jsonb(x) from %1$s x) q(j))) z(k)', a, b) into res;
  return res;
end $$;
create function pg_temp.k(n int) returns uuid language sql immutable as $$ select ('58500000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
-- 0047 (version 7, the public site's reads) comes after 0046: reverted first, as the owner would (a reversal refuses while a
-- later migration is applied)
\o /dev/null
\ir ../../supabase/tools/reversion-0047.sql
\o
set local lock_timeout = 0;
select (select max(version) from canopy.migrations where version < 46) as before46 \gset

-- 0) under 0046, switched on: kept punches, a confirmation, an approval that made a shift, a rejection ------------------
insert into public.compliance_confirmations (key, confirmed_by, reference, note) values ('clock_offline_rules', 'Contadora Prueba', 'correo', 'Fecha de la confirmación: 2026-12-01');
insert into public.settings (key, value, updated_by) values ('clock_offline', '"hours"', 'prueba 605');
select test.login('cafe'); set role authenticated;
select public.reloj_guardada_subir(pg_temp.k(1), 'a1000000-0000-4000-8000-000000000002', 'in', now() - interval '9 hours', now(), 'Tableta 605', 'sin conexión'),
       public.reloj_guardada_subir(pg_temp.k(2), 'a1000000-0000-4000-8000-000000000002', 'out', now() - interval '1 hour', now(), 'Tableta 605', 'sin conexión'),
       public.reloj_guardada_subir(pg_temp.k(3), 'a1000000-0000-4000-8000-000000000003', 'in', now() - interval '3 hours', now(), 'Tableta 605', 'sin conexión');
select test.eq(public.reloj_guardada_confirmar('a1000000-0000-4000-8000-000000000002', '5284', array[pg_temp.k(1), pg_temp.k(2)], true) ->> 'hechas', '2', '0 (fixture) Luis confirms his two');
reset role;
select jsonb_build_object(pg_temp.k(1)::text, public._reloj_efecto(pg_temp.k(1))) as v605 \gset
select test.login('cafe'); set role authenticated;
select test.eq(public.reloj_guardadas_revisar(array[pg_temp.k(1)], 'aprobar', null, 'a1000000-0000-4000-8000-000000000001', '4826', null, :'v605'::jsonb) ->> 'turnos', '1', '0 (fixture) Ana approves them, as her list showed: one shift');
select test.eq(public.reloj_guardadas_revisar(array[pg_temp.k(3)], 'rechazar', 'no vino', 'a1000000-0000-4000-8000-000000000001', '4826') ->> 'hechas', '1', '0 (fixture) and rejects Marta''s');
reset role;
select test.eq(public._reloj_modo(), 'hours', '0 (fixture) the switch is on');
create temp table f46 as select * from test.fns605();
create temp table t46 as select * from test.trg605();
create temp table i46 as select * from test.idx605();
create temp table d46 as select * from test.data605();

-- 1) a later migration applied: refused with its message, nothing changed ------------------------------------------------------
insert into canopy.migrations (version, name) values (47, 'siguiente de prueba');
savepoint later;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\set LAST_ERROR_SQLSTATE 00000
\o /dev/null
\ir ../../supabase/tools/reversion-0046.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint later;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'Hay una migración posterior a la 0046 aplicada (47): revierta esa primero. No se cambió nada.', '1 refused with its message');
delete from canopy.migrations where version = 47;
select test.eq(test.diff605('f46', '(select * from test.fns605())') || test.diff605('t46', '(select * from test.trg605())')
               || test.diff605('d46', '(select * from test.data605())'), '', '1 nothing changed');

-- 2) the reversal ---------------------------------------------------------------------------------------------------------------
\o /dev/null
\ir ../../supabase/tools/reversion-0046.sql
\o
set local lock_timeout = 0;   -- as before the reversal (it sets its own for the transaction)
select test.eq(public.canopy_schema_version(), :before46, '2 back at the version before 46');
select test.eq((select string_agg(f.k, ' ' order by f.k collate "C") from f46 f where not exists (select 1 from test.fns605() g where g.k = f.k)),
               '_reloj_cadena(uuid) _reloj_dicho(uuid,boolean) _reloj_efecto(uuid) _reloj_falta(uuid) _reloj_guardar(uuid,uuid,text,timestamp with time zone,timestamp with time zone,text,text,text) '
               || '_reloj_lock(uuid) _reloj_modo() _reloj_reglas() _reloj_vivas(uuid) reloj_guardada_confirmar(uuid,text,uuid[],boolean) '
               || 'reloj_guardada_subir(uuid,uuid,text,timestamp with time zone,timestamp with time zone,text,text) reloj_guardadas_estado() reloj_guardadas_lista(date,date) '
               || 'reloj_guardadas_periodo(uuid) reloj_guardadas_revisar(uuid[],text,text,uuid,text,text,jsonb) reloj_marcar(uuid,text,uuid,text,uuid,boolean)',
               '2 exactly the 16 functions of 0046 are gone');
select test.eq(test.diff605('(select * from f46 where k !~ ''^_?reloj_'' or k = ''_reloj_inmutable()'')', '(select * from test.fns605())'), '', '2 every other function as it was (_reloj_inmutable stays)');
select test.eq(test.diff605('t46', '(select * from test.trg605())') || test.diff605('i46', '(select * from test.idx605())'), '', '2 no trigger and no index changed: the two tables stay protected');
select test.eq(test.diff605('d46', '(select * from test.data605())'), 'audit_log settings', '2 no row deleted or changed but the switch, and one line in the log');
select test.eq((select value #>> '{}' from public.settings where key = 'clock_offline'), 'off', '2 the switch is off');
select test.eq((select manager_name || ' · ' || summary from public.audit_log where action = 'setting_change' and target_id = 'clock_offline'),
               'reversión 0046 · clock_offline: hours → off (reversión de la 0046)', '2 the log says how it was');
select test.eq((select count(*)::int from public.clock_kept_punches) || ' ' || (select count(*) from public.clock_kept_reviews) || ' ' ||
               (select count(*) from public.time_entries where staff_id = 'a1000000-0000-4000-8000-000000000002'), '3 5 1', '2 the kept punches, their reviews and the approved shift stay');
select test.throws($$update public.clock_kept_punches set kind = 'out' where id = pg_temp.k(1)$$, 'clock_kept_immutable', '2 still never changed');
select test.eq((select count(*)::int from canopy.setting_defs where key = 'clock_offline') + (select count(*)::int from public.compliance_confirmations where key = 'clock_offline_rules'), 2,
               '2 the setting and the accountant''s confirmation stay (settings, not records)');
-- while reverted: the punch with a PIN works as before (clock_punch), and a new page finds no function (it acts as version 1)
select test.login('cafe'); set role authenticated;
select test.eq(public.clock_punch('a1000000-0000-4000-8000-000000000003', '6173') ->> 'action', 'in', '2 clock_punch works as always');
select test.throws($$select public.reloj_guardadas_estado()$$, 'does not exist', '2 the new functions are gone');
reset role;
\pset format unaligned
\pset tuples_only on
\set tmp605 `mktemp`
\o :tmp605
\ir ../../supabase/tools/release-check.sql
\o
\set j605 `cat :'tmp605'`
\pset tuples_only off
\pset format aligned
select test.eq((:'j605'::jsonb) -> 'migrations_missing', '[46, 47]'::jsonb, '2 release-check.sql: migrations_missing = [46, 47] (47 reverted first)');
\set hdr605 `cd "$(git rev-parse --show-toplevel)" && grep -oE 'migrations_missing = [[][0-9, ]*[]]' supabase/tools/reversion-0046.sql | head -1 | sed 's/^migrations_missing = //'`
select test.eq((:'j605'::jsonb) -> 'migrations_missing', nullif(:'hdr605', '')::jsonb, '2 the header of reversion-0046.sql says the migrations_missing that release-check.sql gives');
select test.eq((:'j605'::jsonb) -> 'functions_missing', '["reloj_guardada_confirmar", "reloj_guardada_subir", "reloj_guardadas_estado", "reloj_guardadas_lista", "reloj_guardadas_periodo", "reloj_guardadas_revisar", "reloj_marcar"]'::jsonb,
               '2 release-check.sql: functions_missing = the seven the pages call');
create temp table d45 as select * from test.data605();

-- 3) 0046 again ----------------------------------------------------------------------------------------------------------------
\o /dev/null
\ir ../../supabase/migrations/0046_marcas_guardadas.sql
\o
select test.eq(public.canopy_schema_version(), 46, '3 applied again: version 46');
select test.eq(test.diff605('f46', '(select * from test.fns605())') || test.diff605('t46', '(select * from test.trg605())')
               || test.diff605('i46', '(select * from test.idx605())'), '', '3 the same functions (text and rights), triggers and indexes as the first time');
select test.eq(test.diff605('d45', '(select * from test.data605())'), '', '3 no row added or changed');
select test.eq(public._reloj_modo(), 'off', '3 the switch starts off: the owner switches it on again');
select test.eq(public._reloj_efecto(pg_temp.k(1)) ->> 'motivo', 'revisada', '3 what was decided stays decided');
create temp table d46b as select * from test.data605();
\o /dev/null
\ir ../../supabase/tools/reversion-0046.sql
\ir ../../supabase/migrations/0046_marcas_guardadas.sql
\o
select test.eq(public.canopy_schema_version() || ' ' || test.diff605('f46', '(select * from test.fns605())') || test.diff605('t46', '(select * from test.trg605())')
               || test.diff605('d46b', '(select * from test.data605())'), '46 ', '4 reverted and applied a second time: the same');

-- 5) the reversal when 0046 is not applied: refused with its message ---------------------------------------------------------
\o /dev/null
\ir ../../supabase/tools/reversion-0046.sql
\o
savepoint notyet;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\o /dev/null
\ir ../../supabase/tools/reversion-0046.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint notyet;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'La migración 0046 no está aplicada: no hay nada que revertir. No se cambió nada.', '5 a second reversal is refused with its message');
-- (0046 applied twice, and before the 0043, is refused on its own connection: tests/sql/concurrency-marcas.sh)

-- 6) reverted, the owner sets the switch (a setting that does nothing without 0046); 0046 applied again starts off ---------
select test.login('owner', 'aal2'); set role authenticated;
select test.eq(public.setting_set('clock_offline', '"hours"') ->> 'ok', 'true', '6 reverted: the owner can still set it on Home (it does nothing without 0046)');
reset role;
\o /dev/null
\ir ../../supabase/migrations/0046_marcas_guardadas.sql
\o
select test.eq(public._reloj_modo() || ' ' || (select value #>> '{}' from public.settings where key = 'clock_offline'), 'off off', '6 0046 applied again: it starts off all the same');
select test.eq((select manager_name || ' · ' || summary from public.audit_log where action = 'setting_change' and target_id = 'clock_offline' order by at desc, id desc limit 1),
               'migración 0046 · clock_offline: hours → off (al aplicar la 0046)', '6 with its line in the log');

select test.done();
rollback;
