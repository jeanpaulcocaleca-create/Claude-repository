-- supabase/tools/pausa-registro-chat.sql and reanudar-registro-chat.sql (D-084). The pause
-- takes from visitors (anon) and signed-in sessions (authenticated) the right to write new questions in the home page's
-- question log (public.chat_questions), table and column grants alike; it changes no row and no other privilege, the owner
-- still reads the log, it can run twice, and it refuses loudly (changing nothing) if a visitor could still write (a grant
-- or a column grant made by another grantor, to visitors or to signed-in sessions, which the SQL Editor's account cannot
-- take). It works
-- at version 40 (before 0041, path c of E-64) and 0041 to 0047 apply over it without giving the right back; its row keeps
-- the log's table privileges as they were. reanudar gives back the table-level right the pause took (exactly the state before
-- it on a build from the migrations, which has no column grants on the log), only while 0043's guard is there and
-- enabled for ordinary sessions (switched off or replica-only, it refuses, changing nothing, unless the owner uncomments its
-- marked line on purpose, and then its row says the guard is missing), and refuses loudly if the right could not be given back.
-- cluster-lock: canopy_pausa576
begin;
create function test.rows576() returns int language sql security definer as $$ select count(*)::int from public.chat_questions $$;
-- every privilege of every table, column and function of the café's schemas, but chat_questions' table privileges
create function test.acl576() returns table (k text, v text) language sql stable as $$
  select 'rel:' || c.oid::regclass::text, coalesce(c.relacl::text, '-') from pg_class c
   where c.relnamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) and c.oid <> 'public.chat_questions'::regclass
  union all
  select 'col:' || a.attrelid::regclass::text || '.' || a.attname, a.attacl::text from pg_attribute a
   where a.attacl is not null and a.attrelid in (select oid from pg_class where relnamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace))
  union all
  select 'fn:' || p.oid::regprocedure::text, coalesce(p.proacl::text, '-') from pg_proc p
   where p.pronamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) $$;
create function test.data576() returns table (k text, v text) language plpgsql stable as $$
declare r record;
begin
  for r in select c.oid::regclass::text as n from pg_class c where c.relkind in ('r', 'p')
              and c.relnamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) order by 1 loop
    k := r.n;
    execute format('select count(*) || '':'' || coalesce(md5(string_agg(x::text, E''\n'' order by x::text)), ''-'') from %s x', r.n) into v;
    return next;
  end loop;
end $$;
create function test.diff576(a text, b text) returns text language plpgsql as $$
declare res text;
begin
  execute format('select coalesce(string_agg(distinct k, '' '' order by k), '''') from ('
                 || '(select j ->> ''k'' from (select to_jsonb(x) from %1$s x except select to_jsonb(y) from %2$s y) q(j)) union all '
                 || '(select j ->> ''k'' from (select to_jsonb(y) from %2$s y except select to_jsonb(x) from %1$s x) q(j))) z(k)', a, b) into res;
  return res;
end $$;
create function test.writes576(who text) returns boolean language sql stable as $$
  select has_any_column_privilege(who, 'public.chat_questions', 'insert') $$;
create function test.relacl576() returns text language sql stable as $$
  select relacl::text || ' ' || coalesce((select string_agg(attname || '=' || attacl::text, ' ' order by attnum) from pg_attribute
                                          where attrelid = 'public.chat_questions'::regclass and attacl is not null), '')
    from pg_class where oid = 'public.chat_questions'::regclass $$;
delete from public.chat_questions;   -- (rolled back at the end) the minute's cap of 0043 starts empty

-- 0) as today: the home page's question is kept ----------------------------------------------------------------------------------
select test.login('anon'); set role anon;
select test.lives($$insert into public.chat_questions (message, matched, answered, lang, session) values ('¿A qué hora abren?', 'hours', true, 'es', 'p576-a')$$,
                  '0 (fixture) a visitor''s question, as the page sends it, before the pause');
reset role;
select test.eq(test.rows576(), 1, '0 (fixture) kept');
select test.ok(test.writes576('anon') and test.writes576('authenticated'), '0 (fixture) visitors and signed-in sessions may write in the log today');
create temp table acl0 as select * from test.acl576();
create temp table rel0 as select test.relacl576() as v, (select relacl::text from pg_class where oid = 'public.chat_questions'::regclass) as t;
create temp table dat0 as select * from test.data576();

-- 1) the pause, at version 47 -------------------------------------------------------------------------------------------------------
\pset format unaligned
\pset tuples_only on
\set tmp576 `mktemp`
-- reanudar with its marked line uncommented, as the owner would do it on purpose (a copy; removed at the end)
\set mod576 `f=$(mktemp); cd "$(git rev-parse --show-toplevel)" && sed 's/^-- set local canopy.reanudar_sin_la_0043 = /set local canopy.reanudar_sin_la_0043 = /' supabase/tools/reanudar-registro-chat.sql > "$f" && echo "$f"`
\o :tmp576
\ir ../../supabase/tools/pausa-registro-chat.sql
\o
\set r576 `tail -1 :'tmp576'`
\pset tuples_only off
\pset format aligned
set local lock_timeout = 0;   -- as before the pause (it sets its own for the transaction)
select test.eq(:'r576', 'pausado|f|f|1|' || pg_size_pretty(pg_total_relation_size('public.chat_questions')) || '|47|' || (select t from rel0),
               '1 its one row: «pausado», nobody writes, the questions kept, the log''s size, the version, the privileges before');
select test.ok(not test.writes576('anon') and not test.writes576('authenticated') and not test.writes576('public'), '1 nobody but the owner''s roles may write');
select test.login('anon'); set role anon;
select test.throws($$insert into public.chat_questions (message, session) values ('otra', 'p576-b')$$, 'permission denied', '1 a visitor''s question is refused');
select test.throws($$insert into public.chat_questions (message, session) select 'muchas ' || g, 'p576-c' from generate_series(1, 30) g$$, 'permission denied',
                   '1 thirty in one request too');
reset role;
select test.login('owner', 'aal2'); set role authenticated;
select test.throws($$insert into public.chat_questions (message, session) values ('del personal', 'p576-d')$$, 'permission denied', '1 a signed-in session''s too');
select test.eq((select count(*)::int from public.chat_questions), 1, '1 the owner still reads the questions');
reset role;
select test.eq(test.rows576(), 1, '1 no question added, none removed');
select test.eq(test.diff576('dat0', '(select * from test.data576())'), '', '1 no row of any table changed');
select test.eq(test.diff576('acl0', '(select * from test.acl576())'), '', '1 no other privilege changed (tables, columns, functions)');
select test.eq(test.relacl576(), (select replace(replace(v, 'anon=arwdDxt', 'anon=rwdDxt'), 'authenticated=arwdDxt', 'authenticated=rwdDxt') from rel0),
               '1 on the log, only the right to add rows is gone, for those two');
select test.eq(public.canopy_schema_version(), 47, '1 the version does not change');

-- 2) twice: nothing changes the second time -------------------------------------------------------------------------------------------
create temp table rel1 as select test.relacl576() as v;
\o /dev/null
\ir ../../supabase/tools/pausa-registro-chat.sql
\o
set local lock_timeout = 0;
select test.eq(test.relacl576(), (select v from rel1), '2 a second pause changes nothing');
-- a log past 0043's total cap: the row counts at most 20 001 questions (quick on a flooded log) and says so
savepoint full2;
set local session_replication_role = replica;   -- (fixture) past 0028's and 0043's guards
insert into public.chat_questions (message, session) select 'muchas ' || g, 'p576-z' from generate_series(1, 20003) g;
set local session_replication_role = origin;
\pset format unaligned
\pset tuples_only on
\o :tmp576
\ir ../../supabase/tools/pausa-registro-chat.sql
\o
\set r576 `tail -1 :'tmp576'`
\pset tuples_only off
\pset format aligned
rollback to savepoint full2;   -- (r576 is psql's: it survives the rollback; an assertion inside the savepoint would not)
select test.ok(:'r576' like 'pausado|f|f|más de 20 000|%|47|%', '2 a log past 20 000 questions: its row says «más de 20 000»');
set local lock_timeout = 0;
select test.eq(test.rows576(), 1, '2 (fixture) the flood is gone again');

-- 3) reanudar: exactly what was taken comes back; 0043's guard is there and still decides -------------------------------------------
\pset format unaligned
\pset tuples_only on
\o :tmp576
\ir ../../supabase/tools/reanudar-registro-chat.sql
\o
\set r576 `tail -1 :'tmp576'`
\pset tuples_only off
\pset format aligned
set local lock_timeout = 0;
select test.eq(:'r576'::text, 'grabando|t|activa|47', '3 its one row: «grabando», visitors write, 0043''s guard active');
select test.eq(test.relacl576(), (select v from rel0), '3 the log''s privileges are exactly as before the pause');
select test.eq(test.diff576('acl0', '(select * from test.acl576())'), '', '3 every other privilege as before');
select test.login('anon'); set role anon;
select test.lives($$insert into public.chat_questions (message, session) values ('¿Tienen wifi?', 'p576-e')$$, '3 a visitor''s question is kept again');
select test.throws(format($$insert into public.chat_questions (message, session) values (%L, 'p576-e')$$, repeat('a', 301)), 'too_long', '3 0043''s guard still decides');
reset role;
select test.eq(test.rows576(), 2, '3 kept');

-- 3b) 0043's guard switched off by hand: reanudar refuses and changes nothing ------------------------------------------------------
\o /dev/null
\ir ../../supabase/tools/pausa-registro-chat.sql
\o
set local lock_timeout = 0;
alter table public.chat_questions disable trigger chat_questions_guard_total;
create temp table rel3 as select test.relacl576() as v;
savepoint off3;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\set LAST_ERROR_MESSAGE ''
\o /dev/null
\ir ../../supabase/tools/reanudar-registro-chat.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
select test.relacl576() = (select v from rel3) as same576 \gset
rollback to savepoint off3;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'Falta la guardia de la 0043 (o está desactivada): no se volvió a grabar y no se cambió nada. Aplique antes la 0043.',
               '3b with 0043''s guard switched off, reanudar refuses with its message');
select test.ok(:'same576'::boolean, '3b and nothing changed: still paused');
-- the guard set to fire only on replication (ENABLE REPLICA TRIGGER) does not guard the page's requests: refused the same way
alter table public.chat_questions enable replica trigger chat_questions_guard_total;
savepoint rep3;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\set LAST_ERROR_MESSAGE ''
\o /dev/null
\ir ../../supabase/tools/reanudar-registro-chat.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
select test.relacl576() = (select v from rel3) as same576 \gset
rollback to savepoint rep3;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'Falta la guardia de la 0043 (o está desactivada): no se volvió a grabar y no se cambió nada. Aplique antes la 0043.',
               '3b with 0043''s guard firing only on replication, reanudar refuses with its message');
select test.ok(:'same576'::boolean, '3b and nothing changed: still paused');
-- the marked line uncommented with the guard firing only on replication: it writes again, and its row says the guard is missing
\pset format unaligned
\pset tuples_only on
\o :tmp576
\i :mod576
\o
\set r576 `tail -1 :'tmp576'`
\pset tuples_only off
\pset format aligned
set local lock_timeout = 0;
select test.eq(:'r576'::text, 'grabando|t|falta (se volvió a grabar a propósito sin ella)|47', '3b with the marked line uncommented and the guard firing only on replication, its row says the guard is missing');
reset canopy.reanudar_sin_la_0043;   -- the Editor runs each paste as its own transaction; this whole test is one
\o /dev/null
\ir ../../supabase/tools/pausa-registro-chat.sql
\o
set local lock_timeout = 0;
-- the marked line uncommented with the guard switched off: it writes again, and its row does not call the guard active
alter table public.chat_questions disable trigger chat_questions_guard_total;
\pset format unaligned
\pset tuples_only on
\o :tmp576
\i :mod576
\o
\set r576 `tail -1 :'tmp576'`
\pset tuples_only off
\pset format aligned
set local lock_timeout = 0;
select test.eq(:'r576'::text, 'grabando|t|falta (se volvió a grabar a propósito sin ella)|47', '3b with the marked line uncommented and the guard switched off, its row says the guard is missing');
select test.ok(test.writes576('anon'), '3b visitors write again (the owner''s deliberate choice)');
reset canopy.reanudar_sin_la_0043;   -- the Editor runs each paste as its own transaction; this whole test is one
\o /dev/null
\ir ../../supabase/tools/pausa-registro-chat.sql
\o
set local lock_timeout = 0;
-- the guard set to fire always (ENABLE ALWAYS TRIGGER) guards the page's requests too: reanudar writes again and calls it active
alter table public.chat_questions enable always trigger chat_questions_guard_total;
\pset format unaligned
\pset tuples_only on
\o :tmp576
\ir ../../supabase/tools/reanudar-registro-chat.sql
\o
\set r576 `tail -1 :'tmp576'`
\pset tuples_only off
\pset format aligned
set local lock_timeout = 0;
select test.eq(:'r576'::text, 'grabando|t|activa|47', '3b with 0043''s guard set to fire always, reanudar writes again and calls it active');
\o /dev/null
\ir ../../supabase/tools/pausa-registro-chat.sql
\o
set local lock_timeout = 0;
alter table public.chat_questions enable trigger chat_questions_guard_total;
\o /dev/null
\ir ../../supabase/tools/reanudar-registro-chat.sql
\o
set local lock_timeout = 0;
select test.eq(test.relacl576(), (select v from rel0), '3b with the guard on again, reanudar gives back exactly what was taken');

-- 4) a column grant is taken too; a right that comes another way stops the pause whole -------------------------------------------------
grant insert (message, session) on public.chat_questions to anon;
\o /dev/null
\ir ../../supabase/tools/pausa-registro-chat.sql
\o
set local lock_timeout = 0;
select test.ok(not test.writes576('anon'), '4 a column grant to visitors is taken as well');
select test.login('anon'); set role anon;
select test.throws($$insert into public.chat_questions (message, session) values ('por columnas', 'p576-f')$$, 'permission denied', '4 and the question is refused');
reset role;
\o /dev/null
\ir ../../supabase/tools/reanudar-registro-chat.sql
\o
-- a right given by another grantor is not the owner's to take: the pause stops whole and says so (to visitors on the whole
-- table, to signed-in sessions, or to visitors on one column)
create role canopy_pausa576 nologin;
grant insert on public.chat_questions to canopy_pausa576 with grant option;
set role canopy_pausa576;
grant insert on public.chat_questions to anon;
reset role;
create temp table rel4g1 as select test.relacl576() as v;
savepoint loudg1;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\set LAST_ERROR_MESSAGE ''
\o /dev/null
\ir ../../supabase/tools/pausa-registro-chat.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
select test.relacl576() = (select v from rel4g1) as same576 \gset
rollback to savepoint loudg1;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'No quedó pausado: un visitante o una sesión del personal todavía puede escribir en el registro. No se cambió nada; avise al asistente.',
               '4 a visitor''s table right from another grantor stops the pause with its message');
select test.ok(:'same576'::boolean, '4 and nothing changed (a visitor''s table right from another grantor)');
set role canopy_pausa576;
revoke insert on public.chat_questions from anon;
reset role;
set role canopy_pausa576;
grant insert on public.chat_questions to authenticated;
reset role;
create temp table rel4g2 as select test.relacl576() as v;
savepoint loudg2;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\set LAST_ERROR_MESSAGE ''
\o /dev/null
\ir ../../supabase/tools/pausa-registro-chat.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
select test.relacl576() = (select v from rel4g2) as same576 \gset
rollback to savepoint loudg2;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'No quedó pausado: un visitante o una sesión del personal todavía puede escribir en el registro. No se cambió nada; avise al asistente.',
               '4 a signed-in session''s right from another grantor stops the pause with its message');
select test.ok(:'same576'::boolean, '4 and nothing changed (a signed-in session''s right from another grantor)');
set role canopy_pausa576;
revoke insert on public.chat_questions from authenticated;
reset role;
set role canopy_pausa576;
grant insert (message) on public.chat_questions to anon;
reset role;
create temp table rel4g3 as select test.relacl576() as v;
savepoint loudg3;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\set LAST_ERROR_MESSAGE ''
\o /dev/null
\ir ../../supabase/tools/pausa-registro-chat.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
select test.relacl576() = (select v from rel4g3) as same576 \gset
rollback to savepoint loudg3;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'No quedó pausado: un visitante o una sesión del personal todavía puede escribir en el registro. No se cambió nada; avise al asistente.',
               '4 a visitor''s column right from another grantor stops the pause with its message');
select test.ok(:'same576'::boolean, '4 and nothing changed (a visitor''s column right from another grantor)');
set role canopy_pausa576;
revoke insert (message) on public.chat_questions from anon;
reset role;
revoke insert on public.chat_questions from canopy_pausa576 cascade;
drop role canopy_pausa576;
set local lock_timeout = 0;
select test.eq(test.relacl576(), (select v from rel0), '4 (fixture) back as before the pause');
-- reanudar run by an account that cannot give the right (the GRANT only warns): it stops whole and says so
\o /dev/null
\ir ../../supabase/tools/pausa-registro-chat.sql
\o
set local lock_timeout = 0;
create role canopy_reanudar576 nologin;
grant usage on schema public to canopy_reanudar576;
grant select on public.chat_questions to canopy_reanudar576;
grant execute on function public.canopy_schema_version() to canopy_reanudar576;
create temp table rel4b as select test.relacl576() as v;
savepoint loud2;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\set LAST_ERROR_MESSAGE ''
set role canopy_reanudar576;
\o /dev/null
\ir ../../supabase/tools/reanudar-registro-chat.sql
\o
reset role;
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
select test.relacl576() = (select v from rel4b) as same576 \gset
rollback to savepoint loud2;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'No quedó grabando: el permiso no se pudo devolver. No se cambió nada; avise al asistente.',
               '4 reanudar that could not give the right back stops with its message');
select test.ok(:'same576'::boolean, '4 and nothing changed: still paused');
revoke all on public.chat_questions from canopy_reanudar576;
revoke all on function public.canopy_schema_version() from canopy_reanudar576;
revoke usage on schema public from canopy_reanudar576;
drop role canopy_reanudar576;
\o /dev/null
\ir ../../supabase/tools/reanudar-registro-chat.sql
\o
set local lock_timeout = 0;

-- 5) path c of E-64: the pause at version 40, then 0041 to 0047 over it ---------------------------------------------------------------
\o /dev/null
\ir ../../supabase/tools/reversion-0047.sql
\ir ../../supabase/tools/reversion-0046.sql
\ir ../../supabase/tools/reversion-0045.sql
\ir ../../supabase/tools/reversion-0044.sql
\ir ../../supabase/tools/reversion-0043.sql
\ir ../../supabase/tools/reversion-0042.sql
\ir ../../supabase/tools/reversion-0041.sql
\o
set local lock_timeout = 0;
select test.eq(public.canopy_schema_version(), 40, '5 (fixture) back at version 40, as production may be today');
\pset format unaligned
\pset tuples_only on
\o :tmp576
\ir ../../supabase/tools/pausa-registro-chat.sql
\o
\set r576 `tail -1 :'tmp576'`
\pset tuples_only off
\pset format aligned
set local lock_timeout = 0;
select test.ok(:'r576' like 'pausado|f|f|%|40|%anon=arwdDxt%', '5 the pause at version 40 (its row keeps the privileges before)');
\o /dev/null
\ir ../../supabase/migrations/0041_ventas_papel.sql
\o
select test.eq(public.canopy_schema_version(), 41, '5 0041 applies over the pause (the first night of path c)');
select test.ok(not test.writes576('anon'), '5 still paused after 0041');
-- reanudar before 0043 refuses, changing nothing
create temp table rel5 as select test.relacl576() as v;
savepoint early5;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\set LAST_ERROR_MESSAGE ''
\o /dev/null
\ir ../../supabase/tools/reanudar-registro-chat.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
select test.relacl576() = (select v from rel5) as same576 \gset
rollback to savepoint early5;
set local lock_timeout = 0;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'Falta la guardia de la 0043 (o está desactivada): no se volvió a grabar y no se cambió nada. Aplique antes la 0043.',
               '5 reanudar before 0043 refuses with its message');
select test.ok(:'same576'::boolean, '5 and nothing changed: still paused');
-- the owner's deliberate choice: the marked line uncommented, exactly as the header says (the copy made at the top)
\pset format unaligned
\pset tuples_only on
\o :tmp576
\i :mod576
\o
\set r576 `tail -1 :'tmp576'`
\pset tuples_only off
\pset format aligned
set local lock_timeout = 0;
select test.eq(:'r576'::text, 'grabando|t|falta (se volvió a grabar a propósito sin ella)|41', '5 with the marked line uncommented, reanudar before 0043 writes again and says the guard is missing');
select test.ok(test.writes576('anon'), '5 visitors write again');
\o /dev/null
\ir ../../supabase/tools/pausa-registro-chat.sql
\ir ../../supabase/migrations/0042_fotos_tope.sql
\ir ../../supabase/migrations/0043_chat_preguntas_guardia.sql
\ir ../../supabase/migrations/0044_avisos_consumo.sql
\ir ../../supabase/migrations/0045_menos_consultas.sql
\ir ../../supabase/migrations/0046_marcas_guardadas.sql
\ir ../../supabase/migrations/0047_sitio_publico.sql
\o
set local lock_timeout = 0;
select test.eq(public.canopy_schema_version(), 47, '5 0042 to 0047 apply over the pause');
select test.ok(not test.writes576('anon') and not test.writes576('authenticated'), '5 none of them gives the right back');
select test.login('anon'); set role anon;
select test.throws($$insert into public.chat_questions (message, session) values ('después de la 0047', 'p576-g')$$, 'permission denied', '5 a visitor''s question is still refused');
reset role;
\o /dev/null
\ir ../../supabase/tools/reanudar-registro-chat.sql
\o
select test.login('anon'); set role anon;
select test.lives($$insert into public.chat_questions (message, session) values ('de vuelta', 'p576-h')$$, '5 reanudar after 0043: kept again');
reset role;

\set rm576 `rm -f :'tmp576' :'mod576'`
select test.done();
rollback;
