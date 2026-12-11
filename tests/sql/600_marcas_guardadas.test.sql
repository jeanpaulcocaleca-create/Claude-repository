-- Migration 0046 (version 6 of the plan after the November outage): punches kept on the tablet when the server cannot
-- be reached. Ships OFF. One section per guarantee and one per defect family the prototype had:
--   D1 hours approved without review     D2 approved twice              D3 a kept punch over an online one
--   D4 the switch off blocked approval   D5 «off» still stored punches  D6 the same punch sent twice
--   D7 the daily cap                     D8 the tablet's clock
-- and the two families the review of the first build found:
--   D9 pairing that skipped a flagged punch (a 15-hour shift out of an 8-hour stretch), and a bulk approval that did
--      what the list had not shown
--   D10 a kept punch holding a person's later punches with a PIN (for days, reversed by somebody else's tap, capped,
--      turned into notes): the PIN punch is clock_punch unless a kept punch says otherwise, at most one is kept, and the
--      clock asks the person first about a tap that is not confirmed
-- Everything relative to now() (fixed inside this transaction) and to the Costa Rica day. Test PINs only (the seed's:
-- Ana manager 4826, Luis staff 5284, Marta staff 6173, Dueño owner 7391; and the people added here).
begin;
create function pg_temp.k(n int) returns uuid language sql immutable as $$ select ('58000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.cr(d date, t text) returns timestamptz language sql stable as $$ select (d + t::time)::timestamp at time zone 'America/Costa_Rica' $$;
create function pg_temp.err(r jsonb) returns text language sql immutable as $$ select coalesce(r ->> 'error', 'ok') $$;
-- a punch the tablet kept, as the page sends it (its own number, the person, in/out, its time, its clock now)
create function pg_temp.sube(n int, s uuid, kind text, at timestamptz, dev_now timestamptz default now()) returns jsonb language sql as $$
  select public.reloj_guardada_subir(pg_temp.k(n), s, kind, at, dev_now, 'Tableta 600', 'sin conexión') $$;
create function pg_temp.conf(s uuid, pin text, ns int[], si boolean default true) returns jsonb language sql as $$
  select public.reloj_guardada_confirmar(s, pin, array(select pg_temp.k(x) from unnest(ns) x), si) $$;
-- what the manager's list shows of each punch right now (reloj_guardadas_lista › efecto), as the page sends it back
create function pg_temp.vistos(ids uuid[]) returns jsonb language sql stable security definer as $$
  select coalesce(jsonb_object_agg(x::text, public._reloj_efecto(x)), '{}'::jsonb) from unnest(ids) x $$;
create function pg_temp.vistos(ns int[]) returns jsonb language sql stable as $$
  select pg_temp.vistos(array(select pg_temp.k(x) from unnest(ns) x)) $$;
-- a review as the page makes it: approving sends what the list showed (looked at just before)
create function pg_temp.rev(ns int[], decision text, motivo text default null, mgr uuid default 'a1000000-0000-4000-8000-000000000001', pin text default '4826',
                            shown jsonb default null) returns jsonb language sql as $$
  select public.reloj_guardadas_revisar(array(select pg_temp.k(x) from unnest(ns) x), decision, motivo, mgr, pin, 'Tableta 600',
                                        case when decision = 'aprobar' then coalesce(shown, pg_temp.vistos(ns)) end) $$;
-- what happened to one punch in a review's answer
create function pg_temp.res(r jsonb, n int) returns text language sql immutable as $$
  select coalesce(x ->> 'error', x ->> 'decision') from jsonb_array_elements(r -> 'resultados') x where (x ->> 'id')::uuid = pg_temp.k(n) $$;
create function pg_temp.final(n int) returns text language sql stable as $$
  select coalesce((select action || case when counted then '+' else '' end from public.clock_kept_reviews where punch_id = pg_temp.k(n) and action in ('aprobada', 'rechazada')), '-') $$;
create function pg_temp.entries(s uuid) returns text language sql stable as $$
  select coalesce(string_agg(to_char(clock_in at time zone 'America/Costa_Rica', 'DD HH24:MI') || '-' || coalesce(to_char(clock_out at time zone 'America/Costa_Rica', 'DD HH24:MI'), 'open'), ' ' order by clock_in), '')
    from public.time_entries where staff_id = s $$;
select public.cr_today() as t \gset
-- the people of this file (staff unless said)
insert into public.staff (id, name, role, active, pin_hash) values
  ('58a00000-0000-4000-8000-000000000001', 'Pedro 600', 'staff', true, extensions.crypt('3917', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000002', 'Sofía 600', 'staff', true, extensions.crypt('4062', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000003', 'Rosa 600', 'manager', true, extensions.crypt('5179', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000004', 'Tomás 600', 'staff', true, extensions.crypt('6283', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000005', 'Vera 600', 'staff', true, extensions.crypt('7394', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000006', 'Ivo 600', 'staff', true, extensions.crypt('8462', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000007', 'Lía 600', 'staff', true, extensions.crypt('9573', extensions.gen_salt('bf')));
select '58a00000-0000-4000-8000-000000000001' as pedro, '58a00000-0000-4000-8000-000000000002' as sofia, '58a00000-0000-4000-8000-000000000003' as rosa,
       '58a00000-0000-4000-8000-000000000004' as tomas, '58a00000-0000-4000-8000-000000000005' as vera, '58a00000-0000-4000-8000-000000000006' as ivo,
       '58a00000-0000-4000-8000-000000000007' as lia \gset
-- two pay periods: P1 long ago (still open), P2 the last six days (open)
insert into public.pay_periods (id, starts_on, ends_on, created_by) values
  ('58b00000-0000-4000-8000-000000000001', :'t'::date - 20, :'t'::date - 14, 'prueba 600'),
  ('58b00000-0000-4000-8000-000000000002', :'t'::date - 6, :'t'::date - 1, 'prueba 600');

-- 0) as the migration leaves it ---------------------------------------------------------------------------------------------
select test.eq((select count(*)::int from public.clock_kept_punches) + (select count(*)::int from public.clock_kept_reviews), 0, '0 no kept punch and no review');
select test.eq((select key || ' ' || kind || ' ' || array_to_string(choices, ',') || ' ' || (default_value #>> '{}') || ' ' || guard from canopy.setting_defs where key = 'clock_offline'),
               'clock_offline choice off,note,hours off clock_offline_rules', '0 the switch is a setting of the existing kind, off, guarded by the accountant''s confirmation');
select test.eq(public._reloj_modo(), 'off', '0 the switch works as off');
select test.eq((select count(*)::int from public.time_entries), 0, '0 precondition: no punches');

-- 1) the switch: only the owner with the phone code; on only after the accountant's confirmation; off always -----------
select test.login('cafe'); set role authenticated;
select test.eq(public.reloj_guardadas_estado() ->> 'modo', 'off', '1 the tablet reads: off');
select test.eq(pg_temp.err(public.setting_set('clock_offline', '"hours"')), 'owner_only', '1 the café login cannot switch it');
select test.eq(pg_temp.err(public.compliance_confirm('clock_offline_rules', 'Contadora', 'correo')), 'owner_only', '1 nor record the confirmation');
reset role;
select test.login('owner', 'aal1'); set role authenticated;
select test.eq(pg_temp.err(public.setting_set('clock_offline', '"hours"')), 'owner_only', '1 the owner without the phone code cannot');
reset role;
select test.login('accountant', 'aal2'); set role authenticated;
select test.eq(pg_temp.err(public.setting_set('clock_offline', '"hours"')), 'owner_only', '1 the accountant cannot switch it either');
reset role;
select test.login('owner', 'aal2'); set role authenticated;
select test.eq(public.setting_set('clock_offline', '"hours"') ->> 'error', 'needs_confirmation', '1 the owner with the code: refused until the accountant''s confirmation is recorded');
select test.eq(pg_temp.err(public.compliance_confirm('clock_offline_rules', 'Contadora Prueba', '  ')), 'missing_reference', '1 the confirmation needs who and where it is written');
select test.eq(pg_temp.err(public.compliance_confirm('clock_offline_rules', 'Contadora Prueba', 'correo del 8 dic', 'Fecha de la confirmación del contador: ' || (:'t'::date - 1))), 'ok', '1 the owner records it');
select test.eq(pg_temp.err(public.setting_set('clock_offline', '"hours"')), 'ok', '1 then the owner switches it on (hours)');
select test.eq(public.reloj_guardadas_estado() ->> 'modo', 'hours', '1 the switch works as hours');
select test.eq(pg_temp.err(public.setting_set('clock_offline', '"off"')), 'ok', '1 and off is always possible');
reset role;
select test.eq((select confirmed_by || ' · ' || reference || ' · ' || (note like 'Fecha de la confirmación del contador: %') || ' · ' || (confirmed_at is not null) from public.compliance_confirmations where key = 'clock_offline_rules'),
               'Contadora Prueba · correo del 8 dic · true · true', '1 who, where it is written, the accountant''s date and when it was recorded');
select test.eq((select count(*)::int from public.audit_log where action = 'setting_change' and target_id = 'clock_offline'), 2, '1 each change is in the log');
-- a value set without the confirmation (by hand) does not switch it on
delete from public.compliance_confirmations where key = 'clock_offline_rules';
update public.settings set value = '"hours"' where key = 'clock_offline';
select test.eq(public._reloj_modo(), 'off', '1 set to hours with no confirmation recorded: it still works as off');
insert into public.compliance_confirmations (key, confirmed_by, reference) values ('clock_offline_rules', 'Contadora Prueba', 'correo del 8 dic');
select test.eq(public._reloj_modo(), 'off', '1 a confirmation without the accountant''s date (an older Home, or written by hand): it still works as off');
delete from public.compliance_confirmations where key = 'clock_offline_rules';
insert into public.compliance_confirmations (key, confirmed_by, reference, note) values ('clock_offline_rules', 'Contadora Prueba', 'correo del 8 dic', 'Fecha de la confirmación: ' || (:'t'::date - 1));
select test.eq(public._reloj_modo(), 'hours', '1 with its date: on');
update public.settings set value = '"off"' where key = 'clock_offline';

-- 2) D5 off stores nothing; the punch with a PIN is exactly clock_punch ------------------------------------------------
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.err(pg_temp.sube(1, :'vera', 'in', now() - interval '1 hour')), 'apagado', '2 D5 off: a kept punch sent is refused');
select test.eq(public.reloj_marcar(:'vera', '7394', pg_temp.k(2)) ->> 'action', 'in', '2 off: reloj_marcar punches in, as clock_punch');
select test.eq(public.reloj_marcar(:'vera', '7394', pg_temp.k(3)) ->> 'action', 'out', '2 off: and out');
select test.eq(jsonb_array_length(public.reloj_guardadas_estado() -> 'pendientes'), 0, '2 off: nothing waits');
reset role;
select test.eq((select count(*)::int from public.clock_kept_punches) + (select count(*)::int from public.clock_kept_reviews), 0, '2 D5 off: nothing stored, not even the PIN punches');
select test.eq((select count(*)::int from public.time_entries where staff_id = :'vera'), 1, '2 off: one ordinary shift');
update public.settings set value = '"hours"' where key = 'clock_offline';

-- 3) on: a kept punch is stored apart, with its three times, and counts for nothing ---------------------------------------
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.sube(11, :'pedro', 'in', pg_temp.cr(:'t'::date - 2, '07:00')) ->> 'guardada', 'true', '3 a kept in arrives');
select test.eq(pg_temp.sube(12, :'pedro', 'out', pg_temp.cr(:'t'::date - 2, '15:00')) ->> 'ya_estaba', 'false', '3 and its out');
reset role;
select test.eq((select kind || ' ' || to_char(device_at at time zone 'America/Costa_Rica', 'HH24:MI') || ' ' || (device_now = now()) || ' ' || (arrived_at = now()) || ' ' || skew_s || ' ' || cardinality(flags) || ' ' || via || ' ' || station || ' ' || staff_name
                from public.clock_kept_punches where id = pg_temp.k(11)),
               'in 07:00 true true 0 0 tableta Tableta 600 Pedro 600', '3 device time, device clock, arrival, skew, no flag, the device and the name');
select test.eq((select count(*)::int from public.time_entries where staff_id = :'pedro'), 0, '3 D1 not a punch of the system: no shift');
select test.login('owner', 'aal2'); set role authenticated;
select test.eq((select jsonb_array_length(t -> 'people') || ' ' || count(x) from (select public.timesheet('58b00000-0000-4000-8000-000000000002') t) q
                  left join lateral jsonb_array_elements(t -> 'people') x on x ->> 'staff_id' = :'pedro' group by t), '0 0',
               '3 D1 the period''s hours do not have it (the owner reads them)');
reset role;

-- 4) D6 the same punch twice -----------------------------------------------------------------------------------------------
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.sube(11, :'pedro', 'in', pg_temp.cr(:'t'::date - 2, '07:00')) ->> 'ya_estaba', 'true', '4 D6 sent again: «ya estaba»');
select test.eq(pg_temp.sube(11, :'pedro', 'out', pg_temp.cr(:'t'::date - 2, '09:00')) ->> 'igual', 'false', '4 D6 the same number with other data: «ya estaba», and it says so');
reset role;
select test.eq((select count(*)::int || ' ' || min(kind) || ' ' || to_char(min(device_at) at time zone 'America/Costa_Rica', 'HH24:MI') from public.clock_kept_punches where staff_id = :'pedro'), '2 in 07:00', '4 D6 still two punches, the first unchanged');
update public.settings set value = '"off"' where key = 'clock_offline';
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.sube(11, :'pedro', 'in', pg_temp.cr(:'t'::date - 2, '07:00')) ->> 'ya_estaba', 'true', '4 D6 off: a punch already here still answers «ya estaba» (the tablet can forget it)');
reset role;
update public.settings set value = '"hours"' where key = 'clock_offline';

-- 5) D8 the tablet's clock, and what is refused outright ---------------------------------------------------------------------
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.sube(21, :'sofia', 'in', pg_temp.cr(:'t'::date - 3, '07:00'), now() - interval '20 minutes') -> 'flags', '["reloj"]', '5 D8 a tablet 20 minutes behind: flagged «reloj»');
select test.eq(pg_temp.sube(22, :'sofia', 'out', pg_temp.cr(:'t'::date - 3, '15:00'), now() + interval '4 minutes') -> 'flags', '[]', '5 D8 4 minutes ahead: within the 5');
select test.eq(pg_temp.sube(23, :'sofia', 'in', pg_temp.cr(:'t'::date - 4, '07:00'), null) -> 'flags', '["reloj"]', '5 D8 no clock sent: flagged «reloj»');
select test.eq(pg_temp.sube(24, :'sofia', 'in', now() + interval '2 hours') -> 'flags', '["futura"]', '5 a punch after the tablet''s own now: «futura»');
select test.eq(pg_temp.sube(25, :'sofia', 'in', now() - interval '20 days') -> 'flags', '["antigua"]', '5 20 days old: «antigua»');
select test.eq(pg_temp.err(pg_temp.sube(26, :'sofia', 'in', now() - interval '70 days')), 'fecha', '5 70 days old: not stored');
select test.eq(pg_temp.err(pg_temp.sube(27, 'a1000000-0000-4000-8000-0000000000ff', 'in', now())), 'unknown_staff', '5 nobody of the team: not stored');
select test.eq(pg_temp.err(pg_temp.sube(28, :'sofia', 'lunch', now())), 'datos', '5 neither in nor out: not stored');
select test.eq(pg_temp.err(public.reloj_guardada_subir(null, :'sofia', 'in', now(), now())), 'datos', '5 no number: not stored');
reset role;
select test.eq((select (skew_s = 1200)::text || ' ' || (select skew_s is null from public.clock_kept_punches where id = pg_temp.k(23)) from public.clock_kept_punches where id = pg_temp.k(21)), 'true true', '5 D8 the skew is kept in seconds (unknown: empty)');
select test.eq((select count(*)::int from public.clock_kept_punches where id in (pg_temp.k(26), pg_temp.k(27), pg_temp.k(28))), 0, '5 the refused ones left nothing');
select test.login('accountant', 'aal2'); set role authenticated;
select test.eq(pg_temp.err(pg_temp.sube(29, :'sofia', 'in', now())), 'no_account', '5 the accountant''s login sends no punch');
reset role;
select test.login('anon'); set role anon;
select test.throws($$select public.reloj_guardada_subir(gen_random_uuid(), 'a1000000-0000-4000-8000-000000000002', 'in', now(), now())$$, 'permission denied', '5 a visitor cannot');
select test.throws($$select public.reloj_guardadas_estado()$$, 'permission denied', '5 nor read');
reset role;

-- 6) D7 the daily cap: 4 per person and day; more are kept flagged «tope» and never approved; 12 at most --------------------
select test.login('cafe'); set role authenticated;
select pg_temp.sube(30 + g, :'tomas', case when g % 2 = 1 then 'in' else 'out' end, pg_temp.cr(:'t'::date - 3, '06:00') + (g || ' hours')::interval) from generate_series(1, 4) g;
select test.eq(pg_temp.sube(35, :'tomas', 'in', pg_temp.cr(:'t'::date - 3, '11:00')) ->> 'tope', 'true', '6 D7 the 5th of the day: answered «tope»');
select pg_temp.sube(30 + g, :'tomas', case when g % 2 = 1 then 'in' else 'out' end, pg_temp.cr(:'t'::date - 3, '06:00') + (g || ' hours')::interval) from generate_series(6, 12) g;
select test.eq(pg_temp.err(pg_temp.sube(43, :'tomas', 'in', pg_temp.cr(:'t'::date - 3, '20:00'))), 'tope_duro', '6 D7 the 13th: not stored at all');
select test.eq(pg_temp.sube(44, :'tomas', 'in', pg_temp.cr(:'t'::date - 4, '07:00')) ->> 'tope', 'false', '6 D7 another day starts again');
reset role;
select test.eq((select count(*) filter (where 'tope' = any(flags))::text || '/' || count(*) from public.clock_kept_punches where staff_id = :'tomas' and device_at < pg_temp.cr(:'t'::date - 2, '00:00') and device_at >= pg_temp.cr(:'t'::date - 3, '00:00')),
               '8/12', '6 D7 12 stored that day, 8 of them flagged «tope»');

-- 7) the person's own PIN --------------------------------------------------------------------------------------------------
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.err(pg_temp.conf(:'pedro', '0000', array[11, 12])), 'bad_pin', '7 a wrong PIN confirms nothing');
select test.eq(pg_temp.conf(:'pedro', '3917', array[11, 12, 21]) - 'ok', '{"ya": 0, "hechas": 2, "ajenas": 1}', '7 the person confirms their own two; another''s is left alone');
select test.eq(pg_temp.conf(:'pedro', '3917', array[11]) ->> 'ya', '1', '7 confirming again changes nothing');
select test.eq(pg_temp.conf(:'sofia', '4062', array[21, 22]) ->> 'hechas', '2', '7 Sofía confirms hers');
select test.eq(pg_temp.conf(:'sofia', '4062', array[23], false) ->> 'hechas', '1', '7 and says one is not hers');
select test.eq(pg_temp.conf(:'tomas', '6283', array[31, 32, 33, 34, 35, 36]) ->> 'hechas', '6', '7 Tomás confirms six (two of them over the cap)');
reset role;
select test.eq((select failed_pins from public.staff where id = :'pedro'), 0, '7 the wrong try was counted and then cleared by the right PIN');
select test.eq((select string_agg(action || ':' || by_name, ',' order by action) from public.clock_kept_reviews where punch_id = pg_temp.k(23)), 'negada:Sofía 600', '7 «no es mía» is recorded with the person');

-- 8) D1 nobody approves without a manager's PIN, never their own, never what the person did not confirm ---------------------
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.err(public.reloj_guardadas_revisar(array[pg_temp.k(11)], 'aprobar', null, null, null)), 'unknown_staff', '8 D1 the café login without a PIN: nothing');
select test.eq(pg_temp.err(pg_temp.rev(array[11], 'aprobar', null, 'a1000000-0000-4000-8000-000000000002', '5284')), 'not_manager', '8 D1 a staff member''s PIN: nothing');
select test.eq(pg_temp.err(pg_temp.rev(array[11], 'aprobar', null, :'rosa', '0000')), 'bad_pin', '8 D1 a manager''s wrong PIN: nothing');
select test.eq(pg_temp.sube(51, :'rosa', 'in', pg_temp.cr(:'t'::date - 2, '06:00')) ->> 'ok', 'true', '8 (Rosa, a manager, kept an in)');
select test.eq(pg_temp.sube(52, :'rosa', 'out', pg_temp.cr(:'t'::date - 2, '14:00')) ->> 'ok', 'true', '8 (and an out)');
select test.eq(pg_temp.conf(:'rosa', '5179', array[51, 52]) ->> 'hechas', '2', '8 (she confirms them)');
select test.eq(pg_temp.res(pg_temp.rev(array[51, 52], 'aprobar', null, :'rosa', '5179'), 51), 'propia', '8 D1 a manager never approves their own');
select test.eq(pg_temp.res(pg_temp.rev(array[24], 'aprobar'), 24), 'sin_confirmar', '8 D1 not confirmed by the person: not approved');
select test.eq(pg_temp.res(pg_temp.rev(array[23], 'aprobar'), 23), 'negada', '8 D1 denied by the person: not approved');
select test.eq(pg_temp.res(pg_temp.rev(array[21], 'aprobar'), 21), 'marcada', '8 D8 a punch with the tablet''s clock off: not approved');
select test.eq(pg_temp.res(pg_temp.rev(array[35], 'aprobar'), 35), 'marcada', '8 D7 a punch over the cap: never approved');
select test.eq(pg_temp.res(pg_temp.rev(array[25], 'aprobar'), 25), 'sin_confirmar', '8 an old one: not confirmed either');
reset role;
select test.eq((select count(*)::int from public.clock_kept_reviews where action in ('aprobada', 'rechazada')), 0, '8 D1 none of those left a decision');
select test.eq((select count(*)::int from public.time_entries where staff_id <> :'vera'), 0, '8 D1 and no hours');

-- 9) an approval: the pair together, a new shift, once ----------------------------------------------------------------------
select test.login('cafe'); set role authenticated;
select pg_temp.rev(array[11], 'aprobar') as r9 \gset
select test.eq(pg_temp.res(:'r9', 11), 'aprobada', '9 the in is approved (only the in was picked)');
select test.eq((select string_agg(x ->> 'tipo' || ' ' || (x ->> 'counted'), ',') from jsonb_array_elements((:'r9'::jsonb) -> 'resultados') x), 'turno true', '9 one shift, counted');
select test.eq(pg_temp.res(pg_temp.rev(array[11, 12], 'aprobar'), 12), 'revisada', '9 D2 approving again: «revisada»');
select test.eq(pg_temp.res(pg_temp.rev(array[12], 'rechazar', 'otra vez'), 12), 'revisada', '9 D2 nor rejected after');
select test.eq(pg_temp.res(pg_temp.rev(array[51, 52], 'aprobar', 'revisado con la hoja', :'rosa', '5179'), 52), 'propia', '9 (Rosa still cannot)');
select test.eq(pg_temp.res(pg_temp.rev(array[52], 'aprobar'), 52), 'aprobada', '9 another manager approves Rosa''s');
reset role;
select test.eq(pg_temp.entries(:'pedro'), to_char(:'t'::date - 2, 'DD') || ' 07:00-' || to_char(:'t'::date - 2, 'DD') || ' 15:00', '9 a new shift 07:00-15:00, with the tablet''s times');
select test.eq(pg_temp.final(11) || ' ' || pg_temp.final(12), 'aprobada+ aprobada+', '9 its two punches approved, counted');
select test.eq((select count(distinct entry_id)::int || ' ' || min(entry_was) from public.clock_kept_reviews where punch_id in (pg_temp.k(11), pg_temp.k(12)) and action = 'aprobada'), '1 nuevo', '9 both name the same new shift');
select test.login('owner', 'aal2'); set role authenticated;
select test.eq((select (x ->> 'hours')::numeric from jsonb_array_elements(public.timesheet('58b00000-0000-4000-8000-000000000002') -> 'people') x where x ->> 'staff_id' = :'pedro'), 8.00, '9 now the period counts its 8 hours');
reset role;
select test.eq((select manager_name || ' · ' || summary || ' · ' || (details ->> 'staff_name') from public.audit_log where action = 'marcas_guardadas_aprobadas' order by at, id limit 1),
               'Ana · aprobó 2 marcas guardadas (1 turno, 8.00 h) · Pedro 600', '9 one line in the log, with the manager, the people and the hours');
select test.throws($$insert into public.clock_kept_reviews (punch_id, action, by_name) values (pg_temp.k(11), 'aprobada', 'a mano')$$, 'clock_kept_reviews_final_uq', '9 D2 a second decision cannot exist, even by hand');
select test.eq((select count(*)::int from public.time_entries where staff_id = :'pedro'), 1, '9 D2 one shift only');

-- 10) D3 over or beside a punch of the system ----------------------------------------------------------------------------------
insert into public.time_entries (staff_id, clock_in, clock_out) values ('a1000000-0000-4000-8000-000000000002', pg_temp.cr(:'t'::date - 4, '08:00'), pg_temp.cr(:'t'::date - 4, '12:00'));
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.sube(61, 'a1000000-0000-4000-8000-000000000002', 'in', pg_temp.cr(:'t'::date - 4, '08:04')) -> 'flags', '["duplicada"]', '10 D3 a kept in 4 minutes after the system''s in: «duplicada»');
select test.eq(pg_temp.sube(62, 'a1000000-0000-4000-8000-000000000002', 'out', pg_temp.cr(:'t'::date - 4, '12:06')) -> 'flags', '["duplicada"]', '10 D3 a kept out 6 minutes after the system''s out (its answer was lost): «duplicada»');
select test.eq(pg_temp.sube(63, 'a1000000-0000-4000-8000-000000000002', 'in', pg_temp.cr(:'t'::date - 4, '09:00')) -> 'flags', '[]', '10 (a kept in at 09:00)');
select test.eq(pg_temp.sube(64, 'a1000000-0000-4000-8000-000000000002', 'out', pg_temp.cr(:'t'::date - 4, '13:00')) -> 'flags', '[]', '10 (a kept out at 13:00)');
select test.eq(pg_temp.conf('a1000000-0000-4000-8000-000000000002', '5284', array[61, 62, 63, 64]) ->> 'hechas', '4', '10 (Luis confirms the four)');
select pg_temp.rev(array[61, 62, 63, 64], 'aprobar') as r10 \gset
select test.eq(pg_temp.res(:'r10', 61) || ' ' || pg_temp.res(:'r10', 62) || ' ' || pg_temp.res(:'r10', 63) || ' ' || pg_temp.res(:'r10', 64), 'marcada marcada traslape traslape',
               '10 D3 the copies are refused, and a pair over the system''s 08:00-12:00 crosses it');
select test.eq((:'r10'::jsonb) ->> 'hechas', '0', '10 D3 nothing done');
reset role;
select test.eq(pg_temp.entries('a1000000-0000-4000-8000-000000000002'), to_char(:'t'::date - 4, 'DD') || ' 08:00-' || to_char(:'t'::date - 4, 'DD') || ' 12:00', '10 D3 the same hours never counted twice: the shift of the system alone');
select test.eq((select count(*)::int from public.audit_log where action like 'marcas_guardadas%'), 2, '10 a review that did nothing writes no log line');

-- 11) the missing clock-out of an open shift ---------------------------------------------------------------------------------
insert into public.time_entries (staff_id, clock_in) values ('a1000000-0000-4000-8000-000000000003', pg_temp.cr(:'t'::date - 1, '07:00'));
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.sube(71, 'a1000000-0000-4000-8000-000000000003', 'out', pg_temp.cr(:'t'::date - 1, '15:30')) ->> 'ok', 'true', '11 Marta''s out was kept (her in is in the system)');
select test.eq(pg_temp.conf('a1000000-0000-4000-8000-000000000003', '6173', array[71]) ->> 'hechas', '1', '11 (she confirms it)');
select test.eq(pg_temp.res(pg_temp.rev(array[71], 'aprobar'), 71), 'aprobada', '11 approved');
reset role;
select test.eq(pg_temp.entries('a1000000-0000-4000-8000-000000000003'), to_char(:'t'::date - 1, 'DD') || ' 07:00-' || to_char(:'t'::date - 1, 'DD') || ' 15:30', '11 the open shift gets its clock-out, nothing else changes');
select test.eq((select entry_was || ' ' || counted from public.clock_kept_reviews where punch_id = pg_temp.k(71) and action = 'aprobada'), 'salida true', '11 recorded as the missing clock-out');

-- 12) too long, without a pair ----------------------------------------------------------------------------------------------
select test.login('cafe'); set role authenticated;
select pg_temp.sube(81, :'vera', 'in', pg_temp.cr(:'t'::date - 5, '06:00')), pg_temp.sube(82, :'vera', 'out', pg_temp.cr(:'t'::date - 4, '06:00')),
       pg_temp.sube(83, :'vera', 'in', pg_temp.cr(:'t'::date - 3, '06:00'));
select test.eq(pg_temp.conf(:'vera', '7394', array[81, 82, 83]) ->> 'hechas', '3', '12 (Vera confirms three)');
select pg_temp.rev(array[81, 83], 'aprobar') as r12 \gset
select test.eq(pg_temp.res(:'r12', 81) || ' ' || pg_temp.res(:'r12', 83), 'largo sin_pareja', '12 24 hours: too long; an in with no out: no pair');
reset role;
select test.eq((public._reloj_efecto(pg_temp.k(82)) ->> 'motivo'), 'largo', '12 the out says the same');

-- 13) D4 pending kept punches never stop the period's approval; D1 nor enter it ------------------------------------------
select test.eq((select count(*)::int from public.clock_kept_punches k where public._shift_day(k.device_at) between :'t'::date - 6 and :'t'::date - 1
                  and not exists (select 1 from public.clock_kept_reviews r where r.punch_id = k.id and r.action in ('aprobada', 'rechazada'))) > 10, true, '13 (many kept punches still wait in P2)');
select test.login('owner', 'aal2'); set role authenticated;
select test.eq(pg_temp.err(public.timesheet_approve('58b00000-0000-4000-8000-000000000002')), 'ok', '13 D4 the owner approves P2 all the same');
reset role;
select test.eq((select string_agg(staff_name || ' ' || hours, ', ' order by staff_name) from public.pay_period_hours where period_id = '58b00000-0000-4000-8000-000000000002'),
               'Luis 4.00, Marta 8.50, Pedro 600 8.00, Rosa 600 8.00', '13 D1 its hours: the system''s and the approved kept ones only');
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.res(pg_temp.rev(array[31], 'aprobar'), 31), 'periodo_aprobado', '13 a pair of an approved period cannot become hours');
select test.eq(pg_temp.err(pg_temp.rev(array[31, 32], 'rechazar', '  ')), 'missing_reason', '13 rejecting needs a reason');
select test.eq(pg_temp.rev(array[31, 32, 33, 34, 35, 36, 37], 'rechazar', 'el período ya se pagó con la hoja de papel') ->> 'hechas', '7', '13 a bulk reject: seven at once');
reset role;
select test.eq(pg_temp.final(31) || ' ' || pg_temp.final(37), 'rechazada rechazada', '13 rejected, counted for nothing');
select test.eq((select count(*)::int from public.time_entries where staff_id = :'tomas'), 0, '13 Tomás has no hours from them');
select test.eq((select summary from public.audit_log where action = 'marcas_guardadas_rechazadas'), 'rechazó 7 marcas guardadas: el período ya se pagó con la hoja de papel', '13 one log line with the reason');

-- 14) D4 off blocks nothing: P1 approved with the switch off and an old kept punch waiting --------------------------------
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.sube(91, :'ivo', 'in', pg_temp.cr(:'t'::date - 16, '07:00')) -> 'flags', '["antigua"]', '14 (an old kept punch in P1)');
reset role;
select test.login('owner', 'aal2'); set role authenticated;
select test.eq(pg_temp.err(public.setting_set('clock_offline', '"off"')), 'ok', '14 the owner switches it off');
select test.eq(pg_temp.err(public.timesheet_approve('58b00000-0000-4000-8000-000000000001')), 'ok', '14 D4 off: P1 is approved with a kept punch waiting');
select test.eq(public.reloj_guardadas_periodo('58b00000-0000-4000-8000-000000000001') -> 'people' -> 0 ->> 'pendientes', '1', '14 and it is listed beside the period, waiting');
reset role;
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.err(pg_temp.rev(array[91], 'aprobar')), 'apagado', '14 off: approving is refused (a decision without hours, for ever): reject, and enter the hours by hand');
select test.eq(pg_temp.res(pg_temp.rev(array[91], 'rechazar', 'apagado: se revisa igual'), 91), 'rechazada', '14 off: a waiting punch can still be rejected');
select test.eq(pg_temp.err(pg_temp.sube(92, :'ivo', 'in', now())), 'apagado', '14 D5 off: nothing new is stored');
reset role;

-- 15) note: approved, a note only (no hours) ---------------------------------------------------------------------------------
-- (P2 reopened by the owner, as after a correction: from here on, punches of the last days can become hours again)
select test.login('owner', 'aal2'); set role authenticated;
select test.eq(pg_temp.err(public.timesheet_reopen('58b00000-0000-4000-8000-000000000002', 'prueba 600: más marcas')), 'ok', '15 (P2 reopened)');
reset role;
update public.settings set value = '"note"' where key = 'clock_offline';
select test.login('cafe'); set role authenticated;
select pg_temp.sube(101, :'lia', 'in', pg_temp.cr(:'t'::date, '06:00') - interval '30 hours'), pg_temp.sube(102, :'lia', 'out', pg_temp.cr(:'t'::date, '06:00') - interval '22 hours');
select test.eq(pg_temp.conf(:'lia', '9573', array[101, 102]) ->> 'hechas', '2', '15 (Lía confirms two)');
select pg_temp.rev(array[101], 'aprobar') as r15 \gset
select test.eq(pg_temp.res(:'r15', 101) || ' ' || (:'r15'::jsonb ->> 'modo'), 'aprobada note', '15 note: approved');
reset role;
select test.eq(pg_temp.final(101) || ' ' || pg_temp.final(102) || ' ' || (select count(*) from public.time_entries where staff_id = :'lia'), 'aprobada aprobada 0', '15 note: a decision only, no hours');
select test.eq((select summary from public.audit_log where action = 'marcas_guardadas_aprobadas' and details ->> 'modo' = 'note'), 'aprobó 2 marcas guardadas como nota (no suman horas)', '15 the log says so');
update public.settings set value = '"hours"' where key = 'clock_offline';

-- 16) a punch with a PIN after a kept clock-in: the clock asks first whether the kept punch is the person's; then the PIN
--     punch is its clock-out, kept with it (confirmed, the server's time) so in and out go together ----------------------
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.sube(111, :'ivo', 'in', now() - interval '2 hours') ->> 'ok', 'true', '16 Ivo''s in was kept 2 hours ago');
select test.eq(public.reloj_guardadas_estado() -> 'cadena' @> jsonb_build_array(jsonb_build_object('staff_id', :'ivo', 'kind', 'in', 'siguiente', 'out', 'accion', 'preguntar')), true,
               '16 the tablet sees Ivo «in», kept: his next punch is a clock-out, and asks first');
select test.eq(pg_temp.err(public.reloj_marcar(:'ivo', '0000', pg_temp.k(112))), 'bad_pin', '16 a wrong PIN: nothing');
select public.reloj_marcar(:'ivo', '8462', pg_temp.k(112), 'Tableta 600') as r16a \gset
select test.eq((:'r16a'::jsonb ->> 'error') || ' ' || (:'r16a'::jsonb -> 'marca' ->> 'id') || ' ' || (:'r16a'::jsonb ->> 'siguiente'), 'por_confirmar ' || pg_temp.k(111) || ' out',
               '16 D10 his PIN punch first asks about the kept in nobody confirmed (it may be somebody else''s tap)');
reset role;
select test.eq((select count(*)::int from public.clock_kept_punches where id = pg_temp.k(112)) + (select count(*)::int from public.clock_kept_reviews where punch_id = pg_temp.k(111))
               + (select count(*)::int from public.time_entries where staff_id = :'ivo'), 0, '16 ... and records nothing until he answers');
select test.login('cafe'); set role authenticated;
select public.reloj_marcar(:'ivo', '8462', pg_temp.k(112), 'Tableta 600', pg_temp.k(111), true) as r16 \gset
select test.eq((:'r16'::jsonb ->> 'action') || ' ' || (:'r16'::jsonb ->> 'guardada') || ' ' || (:'r16'::jsonb ->> 'after'), 'out true in', '16 «es mía»: his PIN punch is an out, kept with his in');
select test.eq(public.reloj_marcar(:'ivo', '8462', pg_temp.k(112)) ->> 'ya_estaba', 'true', '16 D6 the same tap again: «ya estaba»');
reset role;
select test.eq((select via || ' ' || (device_at = now()) || ' ' || skew_s || ' ' || cardinality(flags) from public.clock_kept_punches where id = pg_temp.k(112)), 'pin true 0 0', '16 with the server''s time, no flag');
select test.eq((select action || ' ' || reason from public.clock_kept_reviews where punch_id = pg_temp.k(112)), 'confirmada PIN al marcar', '16 confirmed by his PIN');
select test.eq((select action || ' ' || reason from public.clock_kept_reviews where punch_id = pg_temp.k(111)), 'confirmada PIN de la persona, al marcar', '16 and his answer about the kept in, with his PIN');
select test.eq((select count(*)::int from public.time_entries where staff_id = :'ivo'), 0, '16 no shift opened or closed in the system');
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.conf(:'ivo', '8462', array[111]) ->> 'ya', '1', '16 (his kept in is confirmed already)');
select test.eq(pg_temp.res(pg_temp.rev(array[112], 'aprobar'), 112), 'aprobada', '16 approving the out takes its in');
select test.eq(public.reloj_marcar(:'ivo', '8462', pg_temp.k(113)) ->> 'guardada', null, '16 nothing waits any more: his next punch is an ordinary one');
reset role;
select test.eq((select count(*)::int || ' ' || count(*) filter (where clock_out is null) from public.time_entries where staff_id = :'ivo'), '2 1', '16 the approved shift, and the open one of the ordinary punch');
-- a kept in older than 16 hours no longer holds the next punch
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.sube(121, :'sofia', 'in', now() - interval '20 hours') ->> 'ok', 'true', '16 (Sofía kept an in 20 hours ago)');
select test.eq(public.reloj_marcar(:'sofia', '4062') ->> 'guardada', null, '16 20 hours later her punch is an ordinary one, and nothing is asked');
reset role;

-- 17) what each one reads ---------------------------------------------------------------------------------------------------
select test.login('cafe'); set role authenticated;
select test.eq(public.reloj_guardadas_lista() ->> 'error', 'owner_only', '17 the list is for a manager (owner areas open)');
select test.eq(public.reloj_guardadas_periodo('58b00000-0000-4000-8000-000000000002') ->> 'error', 'not_allowed', '17 the period view is not the café''s');
select test.eq((select count(*)::int from jsonb_array_elements(public.reloj_guardadas_estado() -> 'pendientes') x where x ->> 'staff_id' = :'pedro'), 0, '17 the tablet: approved ones no longer wait');
reset role;
select test.login('cafe', 'aal1', test.unlock(test.staff('ana'), '4826')); set role authenticated;
select public.reloj_guardadas_lista() as l17 \gset
select test.eq((select x -> 'efecto' ->> 'motivo' from jsonb_array_elements((:'l17'::jsonb) -> 'marcas') x where (x ->> 'id')::uuid = pg_temp.k(63)), 'traslape', '17 the list says why a punch cannot be approved');
select test.eq((select (x -> 'final' ->> 'by') || ' ' || (x -> 'final' ->> 'counted') from jsonb_array_elements((:'l17'::jsonb) -> 'marcas') x where (x ->> 'id')::uuid = pg_temp.k(11)), 'Ana true', '17 and who decided');
select test.eq(public.reloj_guardadas_lista(:'t'::date - 70, :'t'::date) ->> 'error', 'bad_range', '17 at most 62 days');
reset role;
select test.login('accountant', 'aal2'); set role authenticated;
select test.eq((select x ->> 'pendientes' || ' ' || (x ->> 'rechazadas') || ' ' || (x ->> 'tope') from jsonb_array_elements(public.reloj_guardadas_periodo('58b00000-0000-4000-8000-000000000002') -> 'people') x where x ->> 'staff_id' = :'tomas'),
               '6 7 8', '17 the accountant reads the period: Tomás 6 waiting, 7 rejected, 8 over the cap');
select test.throws($$select count(*) from public.clock_kept_punches$$, 'permission denied', '17 the tables are read only through the functions');
select test.throws($$select public._reloj_efecto(gen_random_uuid())$$, 'permission denied', '17 the helpers are not callable');
reset role;

-- 18) never edited, never deleted --------------------------------------------------------------------------------------------
select test.throws($$update public.clock_kept_punches set device_at = now() where id = pg_temp.k(11)$$, 'clock_kept_immutable', '18 a kept punch is never changed');
select test.throws($$delete from public.clock_kept_punches where id = pg_temp.k(24)$$, 'clock_kept_immutable', '18 nor deleted');
select test.throws($$update public.clock_kept_reviews set action = 'rechazada' where punch_id = pg_temp.k(11)$$, 'clock_kept_immutable', '18 a decision is never changed');
select test.throws($$delete from public.clock_kept_reviews where punch_id = pg_temp.k(31)$$, 'clock_kept_immutable', '18 nor deleted');
-- what did not change: the clock, the timesheet and payroll do not know the kept punches
select test.eq((select count(*)::int from pg_proc where proname in ('clock_punch', 'timesheet', 'timesheet_approve', 'payroll_prepare') and pronamespace = 'public'::regnamespace and prosrc ~ 'clock_kept|reloj'), 0,
               '18 clock_punch, timesheet, timesheet_approve and payroll_prepare are not touched');

-- the people of sections 19 to 24 (staff), and P3: three days before P2, ended and open
insert into public.staff (id, name, role, active, pin_hash) values
  ('58a00000-0000-4000-8000-000000000008', 'Nora 600', 'staff', true, extensions.crypt('2581', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000009', 'Raúl 600', 'staff', true, extensions.crypt('3692', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000010', 'Elsa 600', 'staff', true, extensions.crypt('4703', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000011', 'Gabi 600', 'staff', true, extensions.crypt('5814', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000012', 'Omar 600', 'staff', true, extensions.crypt('6925', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000013', 'Pía 600', 'staff', true, extensions.crypt('7036', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000014', 'Hugo 600', 'staff', true, extensions.crypt('8147', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000015', 'Bea 600', 'staff', true, extensions.crypt('9258', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000016', 'Cora 600', 'staff', true, extensions.crypt('1369', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000017', 'Paz 600', 'staff', false, extensions.crypt('2470', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000018', 'Tito 600', 'staff', true, extensions.crypt('3581', extensions.gen_salt('bf')));
select '58a00000-0000-4000-8000-000000000008' as nora, '58a00000-0000-4000-8000-000000000009' as raul, '58a00000-0000-4000-8000-000000000010' as elsa,
       '58a00000-0000-4000-8000-000000000011' as gabi, '58a00000-0000-4000-8000-000000000012' as omar, '58a00000-0000-4000-8000-000000000013' as pia,
       '58a00000-0000-4000-8000-000000000014' as hugo, '58a00000-0000-4000-8000-000000000015' as bea, '58a00000-0000-4000-8000-000000000016' as cora,
       '58a00000-0000-4000-8000-000000000017' as paz, '58a00000-0000-4000-8000-000000000018' as tito \gset
insert into public.pay_periods (id, starts_on, ends_on, created_by) values ('58b00000-0000-4000-8000-000000000003', :'t'::date - 13, :'t'::date - 11, 'prueba 600');
update public.settings set value = '"hours"' where key = 'clock_offline';
select test.eq(public._reloj_modo(), 'hours', '19 (the switch on «hours»)');

-- 19) D9 a flagged punch inside a sequence stops the pairing; a bulk approval does only what the list showed before it ----
-- Nora: in the system since 06:00 (open); kept: out 10:00, in 10:30, out 14:00, in 15:00, out 23:00 (the 5th: «tope»),
-- and an out the next morning
insert into public.time_entries (staff_id, clock_in) values (:'nora', pg_temp.cr(:'t'::date - 10, '06:00'));
select test.login('cafe'); set role authenticated;
select pg_temp.sube(201, :'nora', 'out', pg_temp.cr(:'t'::date - 10, '10:00')), pg_temp.sube(202, :'nora', 'in', pg_temp.cr(:'t'::date - 10, '10:30')),
       pg_temp.sube(203, :'nora', 'out', pg_temp.cr(:'t'::date - 10, '14:00')), pg_temp.sube(204, :'nora', 'in', pg_temp.cr(:'t'::date - 10, '15:00'));
select test.eq(pg_temp.sube(205, :'nora', 'out', pg_temp.cr(:'t'::date - 10, '23:00')) -> 'flags', '["tope"]', '19 (the 5th of the day: «tope»)');
select test.eq(pg_temp.sube(206, :'nora', 'out', pg_temp.cr(:'t'::date - 9, '06:00')) -> 'flags', '[]', '19 (an out the next morning)');
select test.eq(pg_temp.conf(:'nora', '2581', array[201, 202, 203, 204, 205, 206]) ->> 'hechas', '6', '19 (Nora confirms the six)');
reset role;
select test.eq((public._reloj_efecto(pg_temp.k(204)) ->> 'motivo') || ' ' || (public._reloj_efecto(pg_temp.k(204)) ->> 'marca'), 'marcada ' || pg_temp.k(205),
               '19 D9 the 15:00 in pairs only with the out right after it (23:00, over the cap): not approvable, never with the next morning''s out');
select test.eq(public._reloj_efecto(pg_temp.k(206)) ->> 'motivo', 'sin_pareja', '19 D9 the next morning''s out comes after an out: no pair');
select test.eq(public._reloj_efecto(pg_temp.k(202)) ->> 'motivo', 'abierto', '19 the 10:30-14:00 pair waits for the shift still open since 06:00 («abierto»: its clock-out first)');
select test.eq(public._reloj_efecto(pg_temp.k(201)) ->> 'tipo', 'cierra', '19 the 10:00 out closes that shift');
select test.login('cafe'); set role authenticated;
select pg_temp.rev(array[201, 202, 203, 204, 205, 206], 'aprobar') as r19 \gset
select test.eq(pg_temp.res(:'r19', 201) || ' ' || pg_temp.res(:'r19', 202) || ' ' || pg_temp.res(:'r19', 203) || ' ' || pg_temp.res(:'r19', 204) || ' ' ||
               pg_temp.res(:'r19', 205) || ' ' || pg_temp.res(:'r19', 206), 'aprobada abierto abierto marcada marcada sin_pareja',
               '19 D9 «Select all» + approve: the 10:00 out only; every other one as the list showed it before the call (the 10:30 pair too, although the 06:00 shift is closed now)');
select test.eq((:'r19'::jsonb ->> 'hechas') || ' ' || (:'r19'::jsonb ->> 'turnos') || ' ' || (:'r19'::jsonb ->> 'horas'), '1 1 4.00', '19 D9 one punch, one shift, 4 hours');
reset role;
select test.eq(pg_temp.entries(:'nora'), to_char(:'t'::date - 10, 'DD') || ' 06:00-' || to_char(:'t'::date - 10, 'DD') || ' 10:00',
               '19 D9 no shift from 15:00 to the next morning: the 7 extra hours never appear');
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.res(pg_temp.rev(array[202], 'aprobar'), 202), 'aprobada', '19 approved afresh, as the list now shows it: the 10:30-14:00 pair');
reset role;
select test.eq(pg_temp.entries(:'nora'), to_char(:'t'::date - 10, 'DD') || ' 06:00-' || to_char(:'t'::date - 10, 'DD') || ' 10:00 ' ||
               to_char(:'t'::date - 10, 'DD') || ' 10:30-' || to_char(:'t'::date - 10, 'DD') || ' 14:00', '19 7.50 hours in all, each once');

-- 20) D10 a kept punch never holds the person's PIN punches for days, never reverses them; a PIN punch is kept only when a
--     kept punch decides it (the clock-out of a kept clock-in; a clock-in while the open shift waits for its kept clock-out)
-- Raúl: an old kept clock-out, never confirmed, after his last shift (closed): his punches with a PIN are ordinary
insert into public.time_entries (staff_id, clock_in, clock_out) values (:'raul', pg_temp.cr(:'t'::date - 8, '07:00'), pg_temp.cr(:'t'::date - 8, '15:00'));
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.sube(211, :'raul', 'out', pg_temp.cr(:'t'::date - 7, '15:00')) ->> 'ok', 'true', '20 (Raúl''s kept out, 7 days old)');
select test.eq((select count(*)::int from jsonb_array_elements(public.reloj_guardadas_estado() -> 'cadena') x where x ->> 'staff_id' = :'raul'), 0, '20 D10 the tablet: nothing holds Raúl''s next punch');
select test.eq((public.reloj_marcar(:'raul', '3692') - 'clock_in') || '{}', '{"ok": true, "action": "in"}', '20 D10 his punch with the PIN: an ordinary clock-in (clock_punch)');
select test.eq(public.reloj_marcar(:'raul', '3692') ->> 'action', 'out', '20 D10 and an ordinary clock-out');
reset role;
select test.eq((select count(*)::int || ' ' || count(*) filter (where clock_out is null) from public.time_entries where staff_id = :'raul') || ' ' ||
               (select count(*) from public.clock_kept_punches where staff_id = :'raul' and via = 'pin'), '2 0 0', '20 D10 two shifts in the system, none open, no PIN punch kept');
-- Elsa: her shift in the system is open since 07:00 seven days ago, its clock-out is a kept punch: her PIN punch today
-- is KEPT as her clock-in, never a second open shift (clock_punch would have closed the old one now, with seven days in
-- it; a second open shift was closed later by the till or the next punch over the first: integration review 2026-12-09)
insert into public.time_entries (staff_id, clock_in) values (:'elsa', pg_temp.cr(:'t'::date - 7, '07:00'));
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.sube(212, :'elsa', 'out', pg_temp.cr(:'t'::date - 7, '15:00')) ->> 'ok', 'true', '20 (Elsa''s clock-out was kept)');
reset role;
select test.eq(public._reloj_cadena(:'elsa') ->> 'accion', 'entrada', '20 D10 what her next PIN punch does: «entrada»');
select test.login('cafe'); set role authenticated;
select public.reloj_marcar(:'elsa', '4703', pg_temp.k(213)) as r20 \gset
select test.eq((:'r20'::jsonb ->> 'action') || ' ' || coalesce(:'r20'::jsonb ->> 'guardada', '-') || ' ' || (select (id::text = :'r20'::jsonb ->> 'abierto')::text from public.time_entries where staff_id = :'elsa' order by clock_in limit 1),
               'in true true', '20 D10 her clock-in is kept (confirmed by her PIN, the server''s time); the old shift named as still open');
select test.eq((public.reloj_marcar(:'elsa', '4703', pg_temp.k(214)) ->> 'action') || ' ' || (select count(*) from public.time_entries where staff_id = :'elsa'),
               'out 1', '20 D10 her next punch is its clock-out, kept with it: still one shift in the system');
reset role;
select test.eq((select string_agg(via || ':' || kind || ':' || coalesce(public._reloj_dicho(id, false), '-'), ' ' order by device_at, arrived_at) from public.clock_kept_punches where staff_id = :'elsa' and via = 'pin'),
               'pin:in:confirmada pin:out:confirmada', '20 the two kept with her PIN, each confirmed');
select test.eq((select string_agg(to_char(clock_in at time zone 'America/Costa_Rica', 'DD') || ':' || (clock_out is null), ' ' order by clock_in) from public.time_entries where staff_id = :'elsa'),
               to_char(:'t'::date - 7, 'DD') || ':true', '20 D10 only the old shift, still open, waiting for its kept clock-out: never two open');
select test.eq((public._reloj_efecto(pg_temp.k(213)) ->> 'motivo') || ' ' || (public._reloj_efecto(pg_temp.k(213)) ->> 'entry_id' = (select id::text from public.time_entries where staff_id = :'elsa'))::text,
               'abierto true', '20 today''s kept pair waits for the open shift («abierto»): never the same hours twice');
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.conf(:'elsa', '4703', array[212]) ->> 'hechas', '1', '20 (she confirms the kept out)');
select test.eq(pg_temp.res(pg_temp.rev(array[212, 213], 'aprobar'), 212), 'aprobada', '20 approving it closes the old shift (today''s pair, «abierto» on the list, is not approved in the same call)');
reset role;
select test.eq(pg_temp.final(213), '-', '20 (today''s pair still waiting)');
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.res(pg_temp.rev(array[213], 'aprobar'), 213), 'aprobada', '20 a fresh look: today''s pair is approvable now, and approved');
reset role;
select test.eq((select string_agg(to_char(clock_in at time zone 'America/Costa_Rica', 'DD HH24:MI') || '-' || coalesce(to_char(clock_out at time zone 'America/Costa_Rica', 'HH24:MI'), 'open'), ' ' order by clock_in) from public.time_entries where staff_id = :'elsa'),
               to_char(:'t'::date - 7, 'DD') || ' 07:00-15:00 ' || to_char(now() at time zone 'America/Costa_Rica', 'DD HH24:MI-HH24:MI'),
               '20 the old shift at 15:00 with its own hours, then today''s from the kept pair: each once');
-- Gabi, in «note» mode: somebody kept a clock-in for her on the tablet. Her PIN asks first; «no es mía», and her punches
-- with the PIN are ordinary ones (they count in «note» mode too)
update public.settings set value = '"note"' where key = 'clock_offline';
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.sube(221, :'gabi', 'in', now() - interval '1 hour') ->> 'ok', 'true', '20 (a clock-in kept for Gabi by somebody else, an hour ago)');
select public.reloj_marcar(:'gabi', '5814', null, 'Tableta 600') as r20g \gset
select test.eq((:'r20g'::jsonb ->> 'error') || ' ' || (:'r20g'::jsonb -> 'marca' ->> 'id'), 'por_confirmar ' || pg_temp.k(221), '20 D10 her PIN punch asks first');
select test.eq((public.reloj_marcar(:'gabi', '5814', null, 'Tableta 600', pg_temp.k(221), false) - 'clock_in') || '{}', '{"ok": true, "action": "in"}',
               '20 D10 «no es mía»: her punch is an ordinary clock-in, not a clock-out kept after the false one');
select test.eq(public.reloj_marcar(:'gabi', '5814') ->> 'action', 'out', '20 D10 and her clock-out an ordinary one');
reset role;
select test.eq((select action || ' ' || reason from public.clock_kept_reviews where punch_id = pg_temp.k(221)), 'negada PIN de la persona, al marcar', '20 her answer, with her PIN');
select test.eq((select count(*)::int || ' ' || count(*) filter (where clock_out is not null) from public.time_entries where staff_id = :'gabi') || ' ' ||
               (select count(*) from public.clock_kept_punches where staff_id = :'gabi' and via = 'pin'), '1 1 0', '20 D10 «note» mode: her PIN hours are a shift that counts; nothing of hers kept');
-- Omar, in «note» mode: his own kept clock-in («es mía»); only his next PIN punch is kept with it, the one after is ordinary
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.sube(231, :'omar', 'in', now() - interval '3 hours') ->> 'ok', 'true', '20 (Omar''s clock-in was kept 3 hours ago)');
select test.eq(public.reloj_marcar(:'omar', '6925', pg_temp.k(232)) ->> 'error', 'por_confirmar', '20 (asked first)');
select test.eq(public.reloj_marcar(:'omar', '6925', pg_temp.k(232), null, pg_temp.k(231), true) ->> 'guardada', 'true', '20 «es mía»: his clock-out is kept with it');
select test.eq((public.reloj_marcar(:'omar', '6925', pg_temp.k(233)) - 'clock_in') || '{}', '{"ok": true, "action": "in"}', '20 D10 his next PIN punch is an ordinary clock-in: one PIN punch kept, never a chain');
select test.eq(pg_temp.res(pg_temp.rev(array[231], 'aprobar'), 231), 'aprobada', '20 the pair approved in «note» mode');
reset role;
select test.eq(pg_temp.final(231) || ' ' || pg_temp.final(232) || ' ' || (select count(*) from public.clock_kept_punches where staff_id = :'omar' and via = 'pin'), 'aprobada aprobada 1',
               '20 a note: its clock-in had no PIN (the hours of that shift are entered by hand)');
-- Pía, in «note» mode: her shift in the system since 5 hours ago; a kept clock-in after it (she said «es mía»), then her
-- clock-out with the PIN, kept with it. The manager rejects the kept in: her PIN clock-out alone closes her shift, and
-- it counts in «note» mode (both ends were punched with her PIN)
insert into public.time_entries (staff_id, clock_in) values (:'pia', now() - interval '5 hours');
select test.login('cafe'); set role authenticated;
select pg_temp.sube(241, :'pia', 'in', now() - interval '3 hours');
select test.eq(public.reloj_marcar(:'pia', '7036', pg_temp.k(242), null, pg_temp.k(241), true) ->> 'action', 'out', '20 (her PIN clock-out kept after the kept in)');
select test.eq(pg_temp.res(pg_temp.rev(array[241], 'rechazar', 'no salió ni volvió a entrar'), 241), 'rechazada', '20 (the manager rejects the kept in)');
reset role;
select test.eq((public._reloj_efecto(pg_temp.k(242)) ->> 'tipo') || ' ' || (public._reloj_efecto(pg_temp.k(242)) ->> 'pin'), 'cierra true', '20 the PIN clock-out closes her open shift, all with a PIN');
select test.login('cafe'); set role authenticated;
select pg_temp.rev(array[242], 'aprobar') as r20p \gset
select test.eq((:'r20p'::jsonb ->> 'modo') || ' ' || (:'r20p'::jsonb ->> 'turnos') || ' ' || pg_temp.res(:'r20p', 242), 'note 1 aprobada', '20 D10 approved in «note» mode, and it counts');
reset role;
select test.eq((select count(*)::int || ' ' || bool_and(clock_out = (select device_at from public.clock_kept_punches where id = pg_temp.k(242)))::text from public.time_entries where staff_id = :'pia'),
               '1 true', '20 her shift closed at her PIN clock-out');
select test.eq(pg_temp.final(242), 'aprobada+', '20 recorded as counted');
update public.settings set value = '"hours"' where key = 'clock_offline';

-- 21) D7 the cap is for the tablet's punches only: punches with a PIN during a chain are never capped nor flagged ------------
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.sube(251, :'hugo', 'in', now() - interval '1 hour') ->> 'ok', 'true', '21 (Hugo''s clock-in kept an hour ago)');
select test.eq(public.reloj_marcar(:'hugo', '8147', null, null, pg_temp.k(251), true) ->> 'guardada', 'true', '21 (his clock-out with the PIN, kept with it)');
select test.eq((select string_agg(public.reloj_marcar(:'hugo', '8147') ->> 'action', ' ') from generate_series(1, 5)), 'in out in out in',
               '21 D7 a split shift after it, five punches with the PIN: ordinary ones, in and out alternating');
reset role;
select test.eq((select count(*)::int || ' ' || coalesce(sum(cardinality(flags)), 0) from public.clock_kept_punches where staff_id = :'hugo' and via = 'pin'), '1 0',
               '21 D7 one PIN punch kept, never flagged «tope»');
select test.eq((select count(*)::int || ' ' || count(*) filter (where clock_out is null) from public.time_entries where staff_id = :'hugo'), '3 1', '21 three shifts in the system');
-- the rule itself: 12 tablet punches in a day stop the tablet, never a punch with a PIN that day
select pg_temp.sube(260 + g, :'hugo', case when g % 2 = 1 then 'in' else 'out' end, pg_temp.cr(:'t'::date - 8, '06:00') + (g || ' hours')::interval) from generate_series(1, 12) g;
select test.eq((public._reloj_guardar(pg_temp.k(273), :'hugo', 'out', pg_temp.cr(:'t'::date - 8, '20:00'), pg_temp.cr(:'t'::date - 8, '20:00'), 'pin', 'Tableta 600', 'prueba') -> 'flags') @> '["tope"]', false,
               '21 D7 after 12 of the tablet that day, a punch with a PIN is still kept, without «tope»');
select test.eq(pg_temp.err(public._reloj_guardar(pg_temp.k(274), :'hugo', 'in', pg_temp.cr(:'t'::date - 8, '20:30'), now(), 'tableta', 'Tableta 600', 'prueba')), 'tope_duro',
               '21 D7 a 13th of the tablet is not');

-- 22) an open shift whose clock-out is a kept punch: named on the payroll; it keeps stopping the period, as any open shift ---
insert into public.time_entries (staff_id, clock_in) values (:'bea', pg_temp.cr(:'t'::date - 12, '07:00')), (:'cora', pg_temp.cr(:'t'::date - 11, '07:00'));
select test.login('cafe'); set role authenticated;
select pg_temp.sube(281, :'bea', 'out', pg_temp.cr(:'t'::date - 12, '15:00')), pg_temp.sube(282, :'cora', 'out', pg_temp.cr(:'t'::date - 11, '15:00'));
select test.eq(pg_temp.conf(:'bea', '9258', array[281]) ->> 'hechas', '1', '22 (Bea confirms hers)');
select test.eq(pg_temp.conf(:'cora', '1369', array[282]) ->> 'hechas', '1', '22 (Cora hers)');
reset role;
select test.login('owner', 'aal2'); set role authenticated;
select test.eq(public.timesheet_approve('58b00000-0000-4000-8000-000000000003') ->> 'error', 'open_shifts', '22 P3 cannot be approved: two shifts open (the rule of always)');
select test.eq((select string_agg(x ->> 'staff_id' || ':' || to_char((x ->> 'out_at')::timestamptz at time zone 'America/Costa_Rica', 'HH24:MI') || ':' || coalesce(x ->> 'final', 'pendiente'), ' ' order by x ->> 'clock_in')
                  from jsonb_array_elements(public.reloj_guardadas_periodo('58b00000-0000-4000-8000-000000000003') -> 'abiertos') x),
               :'bea' || ':15:00:pendiente ' || :'cora' || ':15:00:pendiente', '22 the payroll names both, with their kept clock-out waiting');
select test.eq(pg_temp.err(public.setting_set('clock_offline', '"off"')), 'ok', '22 (switched off)');
reset role;
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.err(pg_temp.rev(array[281], 'aprobar')), 'apagado', '22 off: approving the clock-out is refused, nothing is decided (it would have closed nothing)');
reset role;
select test.eq(pg_temp.final(281), '-', '22 ... Bea''s clock-out still waits');
select test.login('owner', 'aal2'); set role authenticated;
select test.eq(pg_temp.err(public.setting_set('clock_offline', '"note"')), 'ok', '22 (back on, «note»)');
reset role;
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.res(pg_temp.rev(array[282], 'aprobar'), 282), 'aprobada', '22 «note»: Cora''s clock-out (from the tablet) approved as a note');
reset role;
select test.login('owner', 'aal2'); set role authenticated;
select test.eq((select x ->> 'final' from jsonb_array_elements(public.reloj_guardadas_periodo('58b00000-0000-4000-8000-000000000003') -> 'abiertos') x where x ->> 'staff_id' = :'cora'), 'aprobada',
               '22 the payroll still names Cora''s shift: approved as a note, it is closed by hand in Hours');
select test.eq(pg_temp.err(public.setting_set('clock_offline', '"hours"')), 'ok', '22 (now «hours»)');
reset role;
update public.time_entries set clock_out = pg_temp.cr(:'t'::date - 11, '15:00') where staff_id = :'cora';     -- a manager closes it in Hours
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.res(pg_temp.rev(array[281], 'aprobar'), 281), 'aprobada', '22 «hours»: Bea''s clock-out approved closes her shift');
reset role;
select test.login('owner', 'aal2'); set role authenticated;
select test.eq(jsonb_array_length(public.reloj_guardadas_periodo('58b00000-0000-4000-8000-000000000003') -> 'abiertos'), 0, '22 nothing open any more');
select test.eq(pg_temp.err(public.timesheet_approve('58b00000-0000-4000-8000-000000000003')), 'ok', '22 P3 approved');
reset role;
select test.eq((select string_agg(staff_name || ' ' || hours, ', ' order by staff_name) from public.pay_period_hours where period_id = '58b00000-0000-4000-8000-000000000003'),
               'Bea 600 8.00, Cora 600 8.00', '22 its hours, each shift once');

-- 23) a person who is not active: flagged, never approved -------------------------------------------------------------------
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.sube(291, :'paz', 'in', pg_temp.cr(:'t'::date - 8, '07:00')) -> 'flags', '["inactiva"]', '23 Paz is not active: «inactiva»');
select pg_temp.sube(292, :'paz', 'out', pg_temp.cr(:'t'::date - 8, '15:00'));
reset role;
update public.staff set active = true where id = :'paz';
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.conf(:'paz', '2470', array[291, 292]) ->> 'hechas', '2', '23 (active again, she confirms both)');
select test.eq(pg_temp.res(pg_temp.rev(array[291], 'aprobar'), 291), 'marcada', '23 flagged «inactiva»: not approved');
reset role;
select test.eq((select count(*)::int from public.time_entries where staff_id = :'paz'), 0, '23 no hours');

-- 24) a pair of more than 12 hours (16 at most): approvable, with a warning ---------------------------------------------------
select test.login('cafe'); set role authenticated;
select pg_temp.sube(295, :'tito', 'in', pg_temp.cr(:'t'::date - 9, '06:00')), pg_temp.sube(296, :'tito', 'out', pg_temp.cr(:'t'::date - 9, '19:00'));
select test.eq(pg_temp.conf(:'tito', '3581', array[295, 296]) ->> 'hechas', '2', '24 (Tito confirms both)');
reset role;
select test.eq((public._reloj_efecto(pg_temp.k(295)) ->> 'tipo') || ' ' || (public._reloj_efecto(pg_temp.k(295)) ->> 'horas') || ' ' || (public._reloj_efecto(pg_temp.k(295)) ->> 'aviso'),
               'turno 13.00 mas_de_12h', '24 13 hours: a shift, «more than 12 h»');
select test.eq(public._reloj_efecto(pg_temp.k(201)) ->> 'aviso', null, '24 (none on a decided one)');

-- 25) integration review 2026-12-09: a person never has two open shifts, so no existing path closes one over the other;
--     a review approves only what the list showed. The people of this section (staff)
insert into public.staff (id, name, role, active, pin_hash) values
  ('58a00000-0000-4000-8000-000000000019', 'Mía 600', 'staff', true, extensions.crypt('4692', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000020', 'Noé 600', 'staff', true, extensions.crypt('5703', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000021', 'Ulises 600', 'staff', true, extensions.crypt('6814', extensions.gen_salt('bf'))),
  ('58a00000-0000-4000-8000-000000000022', 'Lucas 600', 'staff', true, extensions.crypt('7925', extensions.gen_salt('bf')));
select '58a00000-0000-4000-8000-000000000019' as mia, '58a00000-0000-4000-8000-000000000020' as noe,
       '58a00000-0000-4000-8000-000000000021' as ulises, '58a00000-0000-4000-8000-000000000022' as lucas \gset
-- a person's shifts that cross another of theirs, and their open ones: «crossing open»
create function pg_temp.cruces(s uuid) returns text language sql stable as $$
  select (select count(*) from public.time_entries a join public.time_entries b on a.staff_id = b.staff_id and a.id < b.id
           where a.staff_id = s and tstzrange(a.clock_in, coalesce(a.clock_out, 'infinity')) && tstzrange(b.clock_in, coalesce(b.clock_out, 'infinity')))
         || ' ' || (select count(*) from public.time_entries where staff_id = s and clock_out is null) $$;
update public.settings set value = '"hours"' where key = 'clock_offline';
-- Mía: online clock-in 18 hours ago (open); her clock-out 8 hours later was kept by the tablet and confirmed. Her PIN
-- punch now is kept; then at the till, «End my turn → Also clock out». The till closes her open shift as it always does
-- (pos_operator_end, unchanged: one long shift, as with a clock-out lost without version 6), never a second one over it
insert into public.time_entries (staff_id, clock_in) values (:'mia', now() - interval '18 hours');
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.sube(451, :'mia', 'out', now() - interval '10 hours') ->> 'ok', 'true', '25 (Mía''s clock-out kept 10 hours ago)');
select test.eq(pg_temp.conf(:'mia', '4692', array[451]) ->> 'hechas', '1', '25 (she confirms it)');
select public.reloj_marcar(:'mia', '4692', pg_temp.k(452)) as r25m \gset
select test.eq((:'r25m'::jsonb ->> 'guardada') || ' ' || pg_temp.cruces(:'mia'), 'true 0 1', '25 her PIN punch is kept: still one open shift, none crossing');
select public.pos_operator_start(:'mia', '4692', 'Caja 600') as op25 \gset
select public.pos_operator_end((:'op25'::jsonb) ->> 'token', true) as e25 \gset
select test.eq((:'e25'::jsonb ->> 'clocked_out') || ' ' || pg_temp.cruces(:'mia'), 'true 0 0',
               '25 «Also clock out» at the till: her one open shift closed, no shift crossing another');
reset role;
select test.eq((select count(*)::int || ' ' || round(sum(extract(epoch from clock_out - clock_in)) / 3600, 2) from public.time_entries where staff_id = :'mia'), '1 18.00',
               '25 one shift (the till''s close, as without version 6): her hours are never counted twice');
select test.eq((public._reloj_efecto(pg_temp.k(451)) ->> 'motivo') || ' ' || (public._reloj_efecto(pg_temp.k(452)) ->> 'motivo'), 'sin_pareja sin_pareja',
               '25 the kept punches cannot add those hours again: the manager corrects the shift by hand, as with a lost clock-out');
-- Noé: open shift 30 hours old, its kept clock-out (confirmed) 22 hours ago. Two PIN punches today are kept (in, out);
-- a manager rejects the kept clock-out («no coincide con la hoja»): the answer says the shift stays open; his next PIN
-- punch is kept again, the old shift is never closed with the wrong hours
insert into public.time_entries (staff_id, clock_in) values (:'noe', now() - interval '30 hours');
select test.login('cafe'); set role authenticated;
select pg_temp.sube(461, :'noe', 'out', now() - interval '22 hours');
select test.eq(pg_temp.conf(:'noe', '5703', array[461]) ->> 'hechas', '1', '25 (Noé confirms his kept clock-out)');
select public.reloj_marcar(:'noe', '5703', pg_temp.k(462)) as r25a \gset
select public.reloj_marcar(:'noe', '5703', pg_temp.k(463)) as r25b \gset
select test.eq((:'r25a'::jsonb ->> 'action') || (:'r25a'::jsonb ->> 'guardada') || ' ' || (:'r25b'::jsonb ->> 'action') || (:'r25b'::jsonb ->> 'guardada') || ' ' || pg_temp.cruces(:'noe'),
               'intrue outtrue 0 1', '25 his two PIN punches are kept (in, out): one open shift, none crossing');
select pg_temp.rev(array[461], 'rechazar', 'no coincide con la hoja') as r25n \gset
select test.eq((:'r25n'::jsonb -> 'resultados' -> 0 ->> 'decision') || ' ' || (:'r25n'::jsonb -> 'resultados' -> 0 ->> 'abierto' = (select id::text from public.time_entries where staff_id = :'noe'))::text,
               'rechazada true', '25 rejecting the kept clock-out of an open shift says so (its clock-out goes in by hand)');
select public.reloj_marcar(:'noe', '5703', pg_temp.k(464)) as r25c \gset
select test.eq((:'r25c'::jsonb ->> 'guardada') || ' ' || pg_temp.cruces(:'noe'), 'true 0 1',
               '25 the next morning''s PIN punch: kept again; the old shift is not closed with 30 hours in it');
reset role;
select test.eq((public._reloj_efecto(pg_temp.k(462)) ->> 'motivo'), 'abierto', '25 today''s pair waits until the old shift is closed by hand: never the same hours twice');
select test.eq((public._reloj_efecto(pg_temp.k(464)) ->> 'motivo') || ' ' || (public._reloj_efecto(pg_temp.k(464)) ->> 'entry_id' = (select id::text from public.time_entries where staff_id = :'noe'))::text,
               'abierto true', '25 a kept clock-in with no clock-out yet names the open shift it waits for (not «no pair»)');
select test.eq((select count(*)::int from public.time_entries where staff_id = :'noe' and clock_out is not null), 0, '25 no shift closed by version 6');
-- Ulises: the same start; then the owner switches the clock off (the normal way back). His next punch is clock_punch:
-- it closes his one open shift as the clock always did (a long shift, as any open shift without version 6); nothing kept
-- can add those hours again
insert into public.time_entries (staff_id, clock_in) values (:'ulises', now() - interval '30 hours');
select test.login('cafe'); set role authenticated;
select pg_temp.sube(471, :'ulises', 'out', now() - interval '22 hours');
select test.eq(pg_temp.conf(:'ulises', '6814', array[471]) ->> 'hechas', '1', '25 (Ulises confirms his kept clock-out)');
select test.eq(public.reloj_marcar(:'ulises', '6814', pg_temp.k(472)) ->> 'guardada', 'true', '25 (his PIN punch is kept)');
reset role;
update public.settings set value = '"off"' where key = 'clock_offline';
select test.login('cafe'); set role authenticated;
select public.reloj_marcar(:'ulises', '6814') as r25u \gset
select test.eq((:'r25u'::jsonb ->> 'action') || ' ' || pg_temp.cruces(:'ulises'), 'out 0 0', '25 off: clock_punch closes his one open shift; nothing crosses');
select test.eq(pg_temp.err(pg_temp.rev(array[471, 472], 'aprobar')), 'apagado', '25 off: nothing kept can be approved into hours');
reset role;
select test.eq((select count(*)::int from public.time_entries where staff_id = :'ulises'), 1, '25 one shift, never two over the same hours');
update public.settings set value = '"hours"' where key = 'clock_offline';
-- Lucas: kept in 07:00, out 11:00, out 15:00 yesterday, all confirmed. The list shows the clock-in as a 4-hour shift with
-- the 11:00 out and the 15:00 out as not approvable. Another device rejects the 11:00 out; approving the clock-in with
-- what the list showed is «cambio», never an 8-hour shift with the 15:00 out
select test.login('cafe'); set role authenticated;
select pg_temp.sube(481, :'lucas', 'in', pg_temp.cr(:'t'::date - 1, '07:00')), pg_temp.sube(482, :'lucas', 'out', pg_temp.cr(:'t'::date - 1, '11:00')),
       pg_temp.sube(483, :'lucas', 'out', pg_temp.cr(:'t'::date - 1, '15:00'));
select test.eq(pg_temp.conf(:'lucas', '7925', array[481, 482, 483]) ->> 'hechas', '3', '25 (Lucas confirms the three)');
reset role;
select pg_temp.vistos(array[481, 482, 483]) as v25 \gset
select test.eq((:'v25'::jsonb -> pg_temp.k(481)::text ->> 'horas') || ' ' || (:'v25'::jsonb -> pg_temp.k(483)::text ->> 'motivo'), '4.00 sin_pareja',
               '25 (what the list shows: the clock-in a 4-hour shift, the 15:00 out not approvable)');
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.res(pg_temp.rev(array[482], 'rechazar', 'no coincide', 'a1000000-0000-4000-8000-000000000001', '4826'), 482), 'rechazada', '25 (another device rejects the 11:00 out)');
select test.eq(pg_temp.res(pg_temp.rev(array[481], 'aprobar', null, '58a00000-0000-4000-8000-000000000003', '5179', :'v25'::jsonb), 481), 'cambio',
               '25 approving the clock-in with what the list showed: «cambio», nothing approved');
select test.eq(pg_temp.err(public.reloj_guardadas_revisar(array[pg_temp.k(481)], 'aprobar', null, '58a00000-0000-4000-8000-000000000003', '5179', 'Tableta 600')), 'sin_vista',
               '25 approving without what the list showed: refused («sin_vista»)');
select test.eq(pg_temp.res(public.reloj_guardadas_revisar(array[pg_temp.k(481)], 'aprobar', null, '58a00000-0000-4000-8000-000000000003', '5179', 'Tableta 600', '{}'), 481), 'cambio',
               '25 a punch the page did not show: «cambio»');
reset role;
select test.eq(pg_temp.final(481) || ' ' || pg_temp.final(483), '- -', '25 the 15:00 out the list showed as not approvable is not approved');
select test.eq((select count(*)::int from public.time_entries where staff_id = :'lucas'), 0, '25 no hours from a stale list');
select test.login('cafe'); set role authenticated;
select test.eq(pg_temp.res(pg_temp.rev(array[481], 'aprobar', null, '58a00000-0000-4000-8000-000000000003', '5179'), 481), 'aprobada',
               '25 a fresh look shows the 8-hour shift; approved as shown');
reset role;
select test.eq(pg_temp.entries(:'lucas'), to_char(:'t'::date - 1, 'DD') || ' 07:00-' || to_char(:'t'::date - 1, 'DD') || ' 15:00', '25 exactly the shift the fresh list showed');

select test.done();
rollback;
