-- Migration 0043: the guard on the home page's question log (public.chat_questions) for every visitor together. The
-- published home page posts each chat question anonymously and never reads the answer; a question over a cap is simply
-- not kept (no error), a question too long is refused with too_long; the time of each question is the database's; 0028's
-- per-visit guard still runs first. Rows older than the windows are written directly (session_replication_role = replica
-- skips the triggers, as the guard would put its own time on them).
begin;
create function test.rows570() returns int language sql security definer as $$ select count(*)::int from public.chat_questions $$;
create function test.seed570(n int, ago interval, sess text default null) returns void language plpgsql as $$
begin
  set local session_replication_role = replica;
  insert into public.chat_questions (message, lang, session, asked_at)
    select 'pregunta de prueba ' || g, 'es', coalesce(sess, 'semilla-' || g), now() - ago from generate_series(1, n) g;
  set local session_replication_role = origin;
end $$;
delete from public.chat_questions;   -- (rolled back at the end) the windows below start empty

-- 0) the pieces of 0043 --------------------------------------------------------------------------------------------------
select test.eq((select string_agg(tgname, ' ' order by tgname) from pg_trigger where tgrelid = 'public.chat_questions'::regclass and not tgisinternal),
               'chat_questions_guard chat_questions_guard_total', '0 two guards on the log; 0028''s fires first (triggers fire in name order)');
select test.ok(not has_function_privilege('anon', 'public._chat_questions_total_guard()', 'execute')
               and not has_function_privilege('authenticated', 'public._chat_questions_total_guard()', 'execute'), '0 nobody calls the guard directly');
select test.ok(to_regclass('public.chat_questions_asked_at_idx') is not null, '0 the time index');
select test.eq(public.canopy_schema_version() >= 43, true, '0 the database is at version 43 or later');

-- 1) a question as the home page sends it, anonymously: kept; the time is the database's, not the one sent ---------------
select test.login('anon'); set role anon;
select test.lives($$insert into public.chat_questions (message, matched, answered, lang, session)
                    values ('¿A qué hora abren?', 'hours', true, 'es', 'pagina-1')$$, '1 a visitor''s question as the page sends it');
select test.lives($$insert into public.chat_questions (message, matched, answered, lang, session, asked_at)
                    values ('¿Tienen wifi?', null, false, 'es', 'pagina-1', now() - interval '3 days')$$, '1 a question with a time of its own');
reset role;
select test.eq(test.rows570(), 2, '1 both kept');
select test.eq((select count(*)::int from public.chat_questions where asked_at = now()), 2, '1 each with the time it arrived');

-- 2) the size of a question ------------------------------------------------------------------------------------------------
select test.login('anon'); set role anon;
select test.lives(format($$insert into public.chat_questions (message, session) values (%L, 'pagina-2')$$, repeat('ñ', 300)), '2 300 letters are kept');
select test.throws(format($$insert into public.chat_questions (message, session) values (%L, 'pagina-2')$$, repeat('ñ', 301)), 'too_long', '2 301 are refused');
select test.throws(format($$insert into public.chat_questions (message, matched, session) values ('hola', %L, 'pagina-2')$$, repeat('x', 65)), 'too_long',
                   '2 an answer name of 65 letters is refused (the page sends a short one or none)');
select test.lives(format($$insert into public.chat_questions (message, matched, session) values ('hola', %L, 'pagina-2')$$, repeat('x', 64)), '2 64 are kept');
select test.throws(format($$insert into public.chat_questions (message, session) values (%L, 'pagina-2')$$, repeat('a', 501)), 'too_long: a lo sumo 500',
                   '2 0028''s refusal still comes first for its own size');
reset role;
select test.eq(test.rows570(), 4, '2 the two kept, nothing of the refused ones');

-- 3) 20 a minute for every visitor together: the 21st is not kept, no error, whatever the visit ----------------------------
delete from public.chat_questions;
select test.seed570(19, interval '30 seconds');
select test.login('anon'); set role anon;
select test.lives($$insert into public.chat_questions (message, session) values ('la vigésima', 'otra-visita-1')$$, '3 the 20th of the minute');
select test.lives($$insert into public.chat_questions (message, session) values ('la vigésima primera', 'otra-visita-2')$$, '3 the 21st: no error for the page');
select test.lives($$insert into public.chat_questions (message, session) select 'muchas ' || g, 'otra-visita-' || (g + 2) from generate_series(1, 30) g$$,
                  '3 thirty more in one request: no error either');
reset role;
select test.eq(test.rows570(), 20, '3 exactly 20 kept in the minute');
select test.eq((select count(*)::int from public.chat_questions where message = 'la vigésima'), 1, '3 the 20th is the one kept');
-- a minute later the log takes questions again
update public.chat_questions set asked_at = asked_at - interval '61 seconds';
select test.login('anon'); set role anon;
insert into public.chat_questions (message, session) values ('un minuto después', 'otra-visita-99');
reset role;
select test.eq(test.rows570(), 21, '3 a minute later it is kept');

-- 4) 200 an hour for every visitor together; older questions do not count --------------------------------------------------
delete from public.chat_questions;
select test.seed570(500, interval '2 hours');
select test.seed570(199, interval '10 minutes');
select test.login('anon'); set role anon;
insert into public.chat_questions (message, session) values ('la número 200 de la hora', 'hora-1');
insert into public.chat_questions (message, session) values ('la número 201 de la hora', 'hora-2');
reset role;
select test.eq((select count(*)::int from public.chat_questions where asked_at > now() - interval '1 hour'), 200, '4 exactly 200 kept in the hour');
select test.eq((select string_agg(message, ',') from public.chat_questions where session like 'hora-%'), 'la número 200 de la hora', '4 the 201st is not kept');
select test.eq(test.rows570(), 700, '4 the 500 of two hours ago did not count against the hour');

-- 5) 20 000 in total: from there on no new question is kept ------------------------------------------------------------------
delete from public.chat_questions;
select test.seed570(19999, interval '3 days');
select test.login('anon'); set role anon;
insert into public.chat_questions (message, session) values ('la número 20 000', 'total-1');
insert into public.chat_questions (message, session) values ('la número 20 001', 'total-2');
reset role;
select test.eq(test.rows570(), 20000, '5 never more than 20 000');
select test.eq((select string_agg(message, ',') from public.chat_questions where session like 'total-%'), 'la número 20 000', '5 the 20 001st is not kept');
-- and the rows already there stay as they are: the guard only decides about new ones
select test.eq((select count(*)::int from public.chat_questions where message like 'pregunta de prueba %'), 19999, '5 nothing already kept is touched');

-- 6) 0028's guard per visit still answers first, with its own message ---------------------------------------------------------
delete from public.chat_questions;
select test.seed570(20, interval '10 minutes', 'una-visita');
select test.login('anon'); set role anon;
select test.throws($$insert into public.chat_questions (message, session) values ('otra más', 'una-visita')$$, 'too_many', '6 the 21st of one visit in an hour: 0028''s too_many');
reset role;

-- 7) what the visitors can do with the log is still only to add (no reading, changing or deleting) ---------------------------
select test.ok(not has_table_privilege('anon', 'public.chat_questions', 'select') or not exists (
                 select 1 from pg_policies where tablename = 'chat_questions' and cmd in ('SELECT', 'ALL') and 'anon' = any (roles)),
               '7 an anonymous visitor reads nothing of the log');
select test.eq((select string_agg(policyname || ':' || cmd, ' ' order by policyname) from pg_policies where tablename = 'chat_questions' and 'anon' = any (roles)),
               'visitors can ask:INSERT', '7 the only rule for visitors is to ask');

-- 8) questions with a time later than now (from before 0043, when the page's time was kept) count in neither window ---------
delete from public.chat_questions;
select test.seed570(200, interval '-70 years');
select test.login('anon'); set role anon;
insert into public.chat_questions (message, session) values ('después de las de hora futura', 'futuro-1');
reset role;
select test.eq((select count(*)::int from public.chat_questions where session = 'futuro-1'), 1, '8 a question is kept although 200 rows carry a later time');
select test.eq((select count(*)::int from public.chat_questions where asked_at > now()), 200, '8 those rows stay as they are');
-- ...and the minute's cap still counts the questions of the present
select test.seed570(19, interval '20 seconds');
select test.login('anon'); set role anon;
insert into public.chat_questions (message, session) values ('la vigésima primera del minuto', 'futuro-2');
reset role;
select test.eq((select count(*)::int from public.chat_questions where session = 'futuro-2'), 0, '8 the 21st of the minute is still not kept');

select test.done();
rollback;
