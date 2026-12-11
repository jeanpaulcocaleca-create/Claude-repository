-- supabase/tools/reversion-0043.sql alone: undoes migration 0043 (the guard on the home page's question log) and 0043 then
-- applies again. It refuses while 0043 is not applied or a later migration is; it drops the trigger, the function and the
-- index of 0043 and nothing else, deletes or changes no question, and takes version 43 off the ledger; 0028's guard per
-- visit stays. 0043 then applies again over that: the same function, trigger and index, no row added or changed. Twice.
begin;
create function test.fns575() returns table (k text, h text, acl text) language sql stable as $$
  select p.oid::regprocedure::text, md5(p.prosrc), coalesce(p.proacl::text, '-') from pg_proc p
   where p.pronamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) $$;
create function test.trg575() returns table (k text) language sql stable as $$
  select tgrelid::regclass::text || '.' || tgname || ':' || tgfoid::regprocedure::text || ':' || tgenabled::text from pg_trigger where not tgisinternal $$;
create function test.idx575() returns table (k text) language sql stable as $$
  select indexrelid::regclass::text || ':' || pg_get_indexdef(indexrelid) from pg_index
   where indrelid in (select oid from pg_class where relnamespace = 'public'::regnamespace) $$;
create function test.data575() returns table (k text, v text) language plpgsql stable as $$
declare r record;
begin
  for r in select c.oid::regclass::text as n from pg_class c where c.relkind in ('r', 'p') and c.oid <> 'canopy.migrations'::regclass
              and c.relnamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) order by 1 loop
    k := r.n;
    execute format('select count(*) || '':'' || coalesce(md5(string_agg(x::text, E''\n'' order by x::text)), ''-'') from %s x', r.n) into v;
    return next;
  end loop;
end $$;
create function test.diff575(a text, b text) returns text language plpgsql as $$
declare res text;
begin
  execute format('select coalesce(string_agg(distinct k, '' '' order by k), '''') from ('
                 || '(select j ->> ''k'' from (select to_jsonb(x) from %1$s x except select to_jsonb(y) from %2$s y) q(j)) union all '
                 || '(select j ->> ''k'' from (select to_jsonb(y) from %2$s y except select to_jsonb(x) from %1$s x) q(j))) z(k)', a, b) into res;
  return res;
end $$;
create function test.rows575() returns int language sql security definer as $$ select count(*)::int from public.chat_questions $$;
-- 0047 (version 7, the public site's reads), 0046 (version 6, the kept punches), 0045 (version 5, the one-call read) and 0044
-- (warnings) come after: reverted first, newest first (a reversal refuses while a later migration is applied)
\o /dev/null
\ir ../../supabase/tools/reversion-0047.sql
\ir ../../supabase/tools/reversion-0046.sql
\ir ../../supabase/tools/reversion-0045.sql
\ir ../../supabase/tools/reversion-0044.sql
\o
-- 0) under 0043: questions from visitors, a few kept, one over the minute's cap not kept ------------------------------------
delete from public.chat_questions;
select test.login('anon'); set role anon;
insert into public.chat_questions (message, matched, answered, lang, session) select 'pregunta ' || g, 'hours', true, 'es', 'visita-' || g from generate_series(1, 21) g;
reset role;
select test.eq(test.rows575(), 20, '0 (fixture) under 0043: 20 questions kept, the 21st of the minute not');
create temp table f43 as select * from test.fns575();
create temp table t43 as select * from test.trg575();
create temp table i43 as select * from test.idx575();
create temp table d43 as select * from test.data575();

-- 1) a later migration applied: refused with its message, nothing changed ------------------------------------------------------
insert into canopy.migrations (version, name) values (44, 'siguiente de prueba');
savepoint later;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\set LAST_ERROR_SQLSTATE 00000
\o /dev/null
\ir ../../supabase/tools/reversion-0043.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint later;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'Hay una migración posterior a la 0043 aplicada (44): revierta esa primero. No se cambió nada.', '1 refused with its message');
delete from canopy.migrations where version = 44;
select test.eq(test.diff575('f43', '(select * from test.fns575())') || test.diff575('t43', '(select * from test.trg575())')
               || test.diff575('d43', '(select * from test.data575())'), '', '1 nothing changed');

-- 2) the reversal ---------------------------------------------------------------------------------------------------------------
\o /dev/null
\ir ../../supabase/tools/reversion-0043.sql
\o
set local lock_timeout = 0;   -- as before the reversal (it sets its own for the transaction)
select test.eq(public.canopy_schema_version(), 42, '2 back at version 42');
select test.eq((select string_agg(f.k, ' ' order by f.k) from f43 f where not exists (select 1 from test.fns575() g where g.k = f.k)),
               '_chat_questions_total_guard()', '2 exactly the function of 0043 is gone');
select test.eq(test.diff575('(select * from f43 where k <> ''_chat_questions_total_guard()'')', '(select * from test.fns575())'), '', '2 every other function as it was');
select test.eq(test.diff575('t43', '(select * from test.trg575())'), 'chat_questions.chat_questions_guard_total:_chat_questions_total_guard():O',
               '2 exactly its trigger is gone');
select test.eq(test.diff575('i43', '(select * from test.idx575())'),
               'chat_questions_asked_at_idx:CREATE INDEX chat_questions_asked_at_idx ON public.chat_questions USING btree (asked_at)', '2 exactly its index is gone');
select test.eq(test.diff575('d43', '(select * from test.data575())'), '', '2 no question (and no other row) deleted or changed');
-- while reverted: 0028's guard per visit still works, and the log keeps a question over 0043's caps again
select test.login('anon'); set role anon;
select test.throws(format($$insert into public.chat_questions (message, session) values (%L, 'visita-x')$$, repeat('a', 501)), 'too_long', '2 0028: a wall of text is refused');
insert into public.chat_questions (message, session) values ('la vigésima primera', 'visita-21');
reset role;
select test.eq(test.rows575(), 21, '2 without 0043 the 21st of the minute is kept again');
\pset format unaligned
\pset tuples_only on
\set tmp575 `mktemp`
\o :tmp575
\ir ../../supabase/tools/release-check.sql
\o
\set j575 `cat :'tmp575'`
\pset tuples_only off
\pset format aligned
select test.eq((:'j575'::jsonb) -> 'migrations_missing', '[43, 44, 45, 46, 47]'::jsonb, '2 release-check.sql: migrations_missing = [43, 44, 45, 46, 47] (44 to 47 reverted first)');
\set hdr575 `cd "$(git rev-parse --show-toplevel)" && grep -oE 'migrations_missing = [[][0-9, ]*[]]' supabase/tools/reversion-0043.sql | head -1 | sed 's/^migrations_missing = //'`
select test.eq((:'j575'::jsonb) -> 'migrations_missing', nullif(:'hdr575', '')::jsonb, '2 the header of reversion-0043.sql says the migrations_missing that release-check.sql gives');
select test.eq((:'j575'::jsonb) -> 'functions_missing', '["reloj_guardada_confirmar", "reloj_guardada_subir", "reloj_guardadas_estado", "reloj_guardadas_lista", "reloj_guardadas_periodo", "reloj_guardadas_revisar", "reloj_marcar"]'::jsonb, '2 release-check.sql: no function the pages need is missing but the seven of 0046 (reverted first)');
create temp table d42 as select * from test.data575();

-- 3) 0043 again ----------------------------------------------------------------------------------------------------------------
\o /dev/null
\ir ../../supabase/migrations/0043_chat_preguntas_guardia.sql
\o
select test.eq(public.canopy_schema_version(), 43, '3 applied again: version 43');
select test.eq(test.diff575('f43', '(select * from test.fns575())') || test.diff575('t43', '(select * from test.trg575())')
               || test.diff575('i43', '(select * from test.idx575())'), '', '3 the same function (text and rights), trigger and index as the first time');
select test.eq(test.diff575('d42', '(select * from test.data575())'), '', '3 no row added or changed');
select test.login('anon'); set role anon;
insert into public.chat_questions (message, session) values ('otra en el mismo minuto', 'visita-22');
reset role;
select test.eq(test.rows575(), 21, '3 the cap holds again: nothing more kept in the minute');
create temp table d43b as select * from test.data575();
\o /dev/null
\ir ../../supabase/tools/reversion-0043.sql
\ir ../../supabase/migrations/0043_chat_preguntas_guardia.sql
\o
select test.eq(public.canopy_schema_version() || ' ' || test.diff575('f43', '(select * from test.fns575())') || test.diff575('t43', '(select * from test.trg575())')
               || test.diff575('d43b', '(select * from test.data575())'), '43 ', '4 reverted and applied a second time: the same');

-- 5) the reversal when 0043 is not applied: refused with its message ---------------------------------------------------------
\o /dev/null
\ir ../../supabase/tools/reversion-0043.sql
\o
savepoint notyet;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\o /dev/null
\ir ../../supabase/tools/reversion-0043.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint notyet;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'La migración 0043 no está aplicada: no hay nada que revertir. No se cambió nada.', '5 a second reversal is refused with its message');

select test.done();
rollback;
