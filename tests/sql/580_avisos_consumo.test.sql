-- Migration 0044 · the usage reading (canopy.consumo_tomar): what it measures, how it estimates, when the run must turn red.
-- pg_stat_statements is not loaded on a test server: the file first checks the two real answers (the extension missing,
-- the extension created but not loaded), then replaces its two views by stand-in tables it fills itself (counters that
-- grow, are reset, trimmed or go down; text hidden; permission denied). Readings «every 6 hours» are made by moving the
-- earlier readings back 6 hours between two calls (now() is fixed inside the test's transaction).
begin;
create function test.pasar580(h numeric) returns void language sql as $$
  update canopy.consumo_lecturas set medido_en = medido_en - make_interval(secs => h * 3600) $$;
create function test.item580(r jsonb, k text) returns jsonb language sql immutable as $$
  select x from jsonb_array_elements(r -> 'items') x where x ->> 'clave' = k $$;
create function test.motivos580(r jsonb) returns text language sql immutable as $$
  select coalesce(string_agg(m, ' | '), '') from jsonb_array_elements_text(r -> 'motivos') m $$;
delete from canopy.consumo_lecturas;

-- 0) the starting calibration: one row, «sin calibrar», the values of the study after the outage ---------------------------------
select test.eq((select count(*)::int from canopy.consumo_calibracion), 1, '0 one calibration row after 0044');
select test.eq((select calibrada::text || ' ' || bytes_por_consulta || ' ' || bytes_registro_por_consulta || ' ' || bytes_cache_por_lectura_foto
                       || ' ' || factor_respaldo || ' ' || coalesce(dia_ciclo::text, '-') from canopy.consumo_calibracion),
               'false 2500 3400 1000000 1 -', '0 the starting values (D-071), not calibrated');

-- 1) the extension is missing: a failed reading, «no disponible» with the reason, never a 0 --------------------------------------
select test.ok(not exists (select 1 from pg_extension where extname = 'pg_stat_statements'), '1 (fixture) no pg_stat_statements in the test database');
create temp table r1 as select canopy.consumo_tomar() as r;
select test.eq((select r ->> 'estado' from r1), 'fallida', '1 missing extension: the reading failed');
select test.eq((select test.motivos580(r) from r1), 'falta la extensión pg_stat_statements', '1 the reason in plain words');
select test.eq((select string_agg((test.item580(r, k) ->> 'disponible') || ':' || coalesce(test.item580(r, k) ->> 'porcentaje', 'null')
                                  || ':' || coalesce(test.item580(r, k) ->> 'motivo', '-'), ' / ')
                  from r1, unnest(array['egreso_cache', 'egreso', 'registros']) k),
               'false:null:falta la extensión pg_stat_statements / false:null:falta la extensión pg_stat_statements / false:null:falta la extensión pg_stat_statements',
               '1 the three traffic items: not available, no percentage (never 0), the reason');
select test.ok((select (test.item580(r, 'base') ->> 'disponible')::boolean and (test.item580(r, 'base') ->> 'bytes')::bigint > 0
                   and (test.item580(r, 'archivos') ->> 'disponible')::boolean from r1), '1 the sizes are still measured');
select test.ok((select r ->> 'mensaje' like 'FALLÓ la lectura de consumo: falta la extensión pg_stat_statements.%' from r1), '1 the message starts with FALLÓ');
select test.ok((select r ->> 'mensaje' like '%sin calibrar%' and not (r ->> 'calibrada')::boolean from r1), '1 it says the estimates are not calibrated');
select test.eq((select estado || ' ' || (resumen ->> 'estado') || ' ' || (id = (select (r ->> 'id')::bigint from r1))::text from canopy.consumo_lecturas),
               'fallida fallida true', '1 recorded, as failed');

-- 2) within 20 minutes of a FAILED reading the job measures again (the owner fixed something and runs it by hand: review of
--    2026-12-09), at most 3 readings in 20 minutes; the job's own failure is recorded with its reason -------------------------
create temp table r2a as select canopy.consumo_tomar() as r;
select test.eq((select coalesce(r ->> 'repetida', 'medida') || ' ' || (r ->> 'estado') || ' ' || (select count(*) from canopy.consumo_lecturas) from r2a),
               'medida fallida 2', '2 right after a failed reading: measured again, never «repetida» of the failure');
create temp table r2 as select canopy.consumo_tomar(E'respuesta vacía\n\x01 de psql') as r;
select test.eq((select (r ->> 'estado') || ' | ' || test.motivos580(r) from r2),
               'fallida | el trabajo de lectura no recibió una respuesta válida: respuesta vacía de psql', '2 p_falla: a failed reading with its reason, one line');
select test.eq((select count(*)::int from canopy.consumo_lecturas where datos is null and estado = 'fallida'), 1, '2 recorded at once (it rejects the reading just taken), nothing measured');
create temp table r2b as select canopy.consumo_tomar('otra vez') as r;
select test.eq((select (r ->> 'repetida') || ' ' || (r ->> 'estado') || ' ' || (select count(*) from canopy.consumo_lecturas) from r2b), 'true fallida 3',
               '2 a fourth call within 20 minutes: «repetida» of the failed one (at most 3 readings in 20 minutes), still «fallida» (the job stays red)');
select test.pasar580(6);
select test.eq((select length(test.motivos580(canopy.consumo_tomar(repeat('x', 5000))))), 255, '2 a long reason is cut to 200 characters');

-- 3) the extension created but not loaded by the server ---------------------------------------------------------------------------
create extension pg_stat_statements schema extensions;
delete from canopy.consumo_lecturas;
create temp table r3 as select canopy.consumo_tomar() as r;
select test.ok(case when current_setting('shared_preload_libraries') ~ 'pg_stat_statements'
                    then (select (test.item580(r, 'egreso') ->> 'motivo') = 'primera lectura: el ritmo se mide desde la próxima' from r3)
                    else (select (r ->> 'estado') = 'fallida' and test.motivos580(r) = 'la extensión pg_stat_statements no está cargada en el servidor' from r3) end,
               '3 created but not loaded: failed, «no está cargada»');

-- the stand-ins: the same names, filled by the test ----------------------------------------------------------------------------
alter extension pg_stat_statements drop view extensions.pg_stat_statements;
alter extension pg_stat_statements drop view extensions.pg_stat_statements_info;
drop view extensions.pg_stat_statements;
drop view extensions.pg_stat_statements_info;
create table extensions.pg_stat_statements (userid oid, dbid oid, query text, calls bigint);
create table extensions.pg_stat_statements_info (dealloc bigint, stats_reset timestamptz);
insert into extensions.pg_stat_statements_info values (0, '2026-12-01 00:00:00+00');
insert into extensions.pg_stat_statements values
  ('anon'::regrole, (select oid from pg_database where datname = current_database()),
   'SELECT "public"."menu_categories"."id" FROM "public"."menu_categories" LIMIT $1', 100000),
  ('anon'::regrole, (select oid from pg_database where datname = current_database()),
   'WITH pgrst_source AS (SELECT "public"."menu_items"."photo_url" FROM "public"."menu_items") SELECT $1', 1000),
  ('authenticated'::regrole, (select oid from pg_database where datname = current_database()),
   'WITH pgrst_source AS (SELECT "public"."pos_snapshot"($1)) SELECT $2', 50000),
  -- other accounts and other databases do not count (the backup, the dashboard, Supabase's own tools)
  (current_user::regrole, (select oid from pg_database where datname = current_database()), 'select 1', 9000000),
  ('anon'::regrole, 1, 'SELECT "public"."otra"', 7000000);
-- one step = the clock moves 6 hours, the counters grow, a reading is taken
create function test.paso580(p_menu bigint, p_fotos bigint default 0, p_horas numeric default 6) returns jsonb language plpgsql as $$
begin
  perform test.pasar580(p_horas);
  update extensions.pg_stat_statements set calls = calls + p_menu where query like '%"menu_categories"%' and dbid <> 1;
  update extensions.pg_stat_statements set calls = calls + p_fotos where query like '%photo_url%' and dbid <> 1;
  return canopy.consumo_tomar();
end $$;
-- a day = four steps; answers the four readings
create function test.dia580(p_menu bigint, p_fotos bigint default 0) returns jsonb language plpgsql as $$
declare a jsonb := '[]'; i int;
begin
  for i in 1..4 loop a := a || jsonb_build_array(test.paso580(p_menu, p_fotos)); end loop;
  return a;
end $$;
-- calibrated constants that make the arithmetic plain: 1 000 bytes per request, 1 000 per logged request, 100 000 per photo read
insert into canopy.consumo_calibracion (calibrada, bytes_por_consulta, bytes_registro_por_consulta, bytes_cache_por_lectura_foto, factor_respaldo, nota)
  values (true, 1000, 1000, 100000, 0, 'prueba');

-- 4) the first reading with counters: ok; no rate yet («primera lectura»), never 0 -------------------------------------------------
delete from canopy.consumo_lecturas;
create temp table r4 as select canopy.consumo_tomar() as r;
select test.eq((select (r ->> 'estado') || ' ' || (r ->> 'calibrada') || ' ' || (test.item580(r, 'registros') ->> 'disponible') || ' '
                       || coalesce(test.item580(r, 'registros') ->> 'porcentaje', 'null') || ' ' || (test.item580(r, 'registros') ->> 'motivo') from r4),
               'ok true false null primera lectura: el ritmo se mide desde la próxima', '4 first reading: ok, the rate from the next one');
select test.eq((select (datos -> 'consultas' ->> 'api')::bigint || ' ' || (datos -> 'consultas' ->> 'lecturas_foto') || ' ' || (datos -> 'consultas' ->> 'texto_visible')
                       || ' ' || (datos ->> 'epoca') from canopy.consumo_lecturas),
               '151000 1000 true 1', '4 counted: only anon and authenticated of this database; the photo reads apart');

-- 5) a day under 50 %: the rate over 24 hours, every figure, the card only -------------------------------------------------------
create temp table r5 as select test.dia580(1000) as a;
create temp table r5l as select a -> 3 as r from r5;
select test.eq((select string_agg(x ->> 'estado', ' ') from r5, jsonb_array_elements(a) x), 'ok ok ok ok', '5 four readings, every one ok');
select test.eq((select (test.item580(r, 'registros') ->> 'ventana_horas') || ' ' || (test.item580(r, 'registros') ->> 'ritmo_dia') || ' '
                       || (test.item580(r, 'registros') ->> 'porcentaje') || ' ' || (test.item580(r, 'registros') ->> 'nivel') || ' '
                       || (test.item580(r, 'registros') ->> 'dias') from r5l),
               '24.0 4000000 12.4 0 250.0', '5 Logs Ingest: 4 000 requests a day × 1 000 bytes = 12,4 % of 1 GB in 31 days; 250 days for the whole quota');
select test.eq((select (test.item580(r, 'egreso') ->> 'ritmo_dia') || ' ' || (test.item580(r, 'egreso') ->> 'porcentaje') from r5l),
               '4000000 2.5', '5 Egress: 4 MB a day = 2,5 % of 5 GB');
select test.eq((select (test.item580(r, 'egreso_cache') ->> 'disponible') || ' ' || (test.item580(r, 'egreso_cache') ->> 'porcentaje') from r5l),
               'true 0.0', '5 photos: measured, and none read (0 % is a measurement here, with its counter)');
select test.ok((select not (r -> 'avisar' ?| array['registros', 'egreso', 'egreso_cache']) from r5l), '5 nothing to warn about');
select test.eq((select r -> 'rutas' -> 0 ->> 'ruta' || ' ' || (r -> 'rutas' -> 0 ->> 'por_dia') from r5l), 'menu_categories 4000', '5 which part asked most, per day');
select test.eq((select count(*)::int from canopy.consumo_lecturas), 5, '5 five readings recorded');
select test.eq((select (r ->> 'repetida') || ' ' || (r ->> 'estado') || ' ' || (r ->> 'medido_en' = (select r ->> 'medido_en' from r5l))::text
                       || ' ' || (select count(*) from canopy.consumo_lecturas)
                  from (select canopy.consumo_tomar() as r) x),
               'true ok true 5', '5 within 20 minutes of a good reading: that reading again («repetida»), nothing recorded');

-- 6) 50 %: on the card, the run stays green --------------------------------------------------------------------------------------
create temp table r6 as select test.dia580(4100) -> 3 as r;
select test.eq((select (test.item580(r, 'registros') ->> 'porcentaje') || ' ' || (test.item580(r, 'registros') ->> 'nivel') || ' '
                       || (test.item580(r, 'registros') ->> 'avisa') || ' ' || (r -> 'avisar' ? 'registros')::text from r6),
               '50.8 50 false false', '6 50 %: level 50, no warning');
select test.ok((select r ->> 'mensaje' like '%En la tarjeta de Inicio: %50 %: Consultas registradas (Logs Ingest) llegaría al 50,8 % del cupo gratuito (1,00 GB) en un ciclo de 31 días al ritmo actual (16,4 MB por día); a este ritmo, el cupo entero dura unos 61 días (sin el día de inicio del ciclo no se sabe cuánto ya se usó).%' from r6),
               '6 the card line, in plain Spanish');

-- 7) 75 %: the run turns red once, naming the item and the days; the next readings of the day stay on the card --------------------
create temp table r7 as select test.dia580(6100) as a;
select test.eq((select string_agg(coalesce(test.item580(x, 'registros') ->> 'nivel', '-') || '/' || (test.item580(x, 'registros') ->> 'avisa'), ' ')
                  from r7, jsonb_array_elements(a) x), '50/false 50/false 50/false 75/true', '7 75 % reached at the fourth reading: warned there');
select test.ok((select a -> 3 -> 'avisar' ? 'registros' from r7), '7 «avisar» names it (the job turns red)');
select test.ok((select a -> 3 ->> 'mensaje' like '%AVISO 75 %: Consultas registradas (Logs Ingest) llegaría al 75,6 % del cupo gratuito (1,00 GB) en un ciclo de 31 días al ritmo actual (24,4 MB por día); a este ritmo, el cupo entero dura unos 41 días%' from r7),
               '7 the warning in plain Spanish, with the days');
create temp table r7b as select test.dia580(6100) as a;
select test.eq((select string_agg((test.item580(x, 'registros') ->> 'nivel') || '/' || (test.item580(x, 'registros') ->> 'avisa'), ' ')
                  from r7b, jsonb_array_elements(a) x), '75/false 75/false 75/false 75/true', '7 the same level: again only once a day (no storm)');
select test.ok((select a -> 0 ->> 'mensaje' like 'Sigue el AVISO 75 % (ya se avisó en las últimas 20 horas: el correo no se repite hasta entonces): Consultas registradas%'
                       and a -> 0 -> 'alerta' ? 'registros' and test.item580(a -> 0, 'registros') ->> 'sin_correo' = 'ya_avisado' from r7b),
               '7 in between: no e-mail, but the message says the warning goes on (never «bien»), and «alerta» names it');

-- 8) 90 %: a higher level warns at once ------------------------------------------------------------------------------------------
create temp table r8 as select test.dia580(7300) as a;
select test.eq((select string_agg((test.item580(x, 'registros') ->> 'nivel') || '/' || (test.item580(x, 'registros') ->> 'avisa'), ' ')
                  from r8, jsonb_array_elements(a) x), '75/false 75/false 75/false 90/true', '8 90 %: warned when reached');
select test.ok((select a -> 3 ->> 'mensaje' like '%AVISO 90 %: Consultas registradas (Logs Ingest) llegaría al 90,5 % %' and (a -> 3 ->> 'nivel')::int = 90 from r8),
               '8 the message and the reading''s level');

-- 9) photos (the quota of the November outage): an uncalibrated estimate counts and turns the run red, saying «sin calibrar»
--    (review of 2026-12-09: it was only on the card, and the card's headline stayed green) --------------------------------------
insert into canopy.consumo_calibracion (calibrada, bytes_por_consulta, bytes_registro_por_consulta, bytes_cache_por_lectura_foto, factor_respaldo, nota)
  values (false, 1, 1, 100000, 0, 'prueba sin calibrar');
delete from canopy.consumo_lecturas;
select canopy.consumo_tomar() is not null as primera;
create temp table r9a as select test.dia580(10, 375) as a;    -- 1 500 photo reads a day × 100 kB = 150 MB a day
create temp table r9 as select a -> 3 as r from r9a;
select test.eq((select (test.item580(r, 'egreso_cache') ->> 'porcentaje') || ' ' || (test.item580(r, 'egreso_cache') ->> 'nivel') || ' '
                       || (test.item580(r, 'egreso_cache') ->> 'cuenta') || ' ' || (r -> 'alerta' ? 'egreso_cache')::text || ' ' || (r ->> 'calibrada')
                       || ' ' || (r ->> 'nivel') from r9),
               '93.0 90 true true false 90', '9 not calibrated: 93 % counts, is «alerta» and the reading''s level (the card''s headline)');
select test.eq((select string_agg((x -> 'avisar' ? 'egreso_cache')::text, ' ') from r9a, jsonb_array_elements(a) x), 'true false false false',
               '9 it warned (the run turned red) at 90 % after six hours, once that day');
select test.ok((select a -> 0 ->> 'mensaje' like 'AVISO 90 %: Fotos desde la copia rápida (Cached Egress) llegaría al %(estimación sin calibrar: compárela con Supabase → Usage).%'
                       and a -> 3 ->> 'mensaje' like '%Fotos desde la copia rápida (Cached Egress) llegaría al 93,0 %(estimación sin calibrar: compárela con Supabase → Usage).%'
                       and a -> 3 ->> 'mensaje' like '%Las estimaciones de tráfico están sin calibrar%' from r9a), '9 the warning says «sin calibrar» and how to check it');
insert into canopy.consumo_calibracion (calibrada, bytes_por_consulta, bytes_registro_por_consulta, bytes_cache_por_lectura_foto, factor_respaldo, nota)
  values (true, 1, 1, 100000, 0, 'prueba calibrada');
create temp table r9b as select test.paso580(10, 375) as r;
select test.eq((select (test.item580(r, 'egreso_cache') ->> 'cuenta') || ' ' || (r -> 'avisar' ? 'egreso_cache')::text || ' '
                       || (test.item580(r, 'egreso_cache') ->> 'calibrada') from r9b), 'true true true',
               '9 calibrated, a day after the first warning: it warns again (once a day while it lasts)');

-- 10) the counters were reset: a failed reading, the rate measured again, never a 0 ----------------------------------------------
update extensions.pg_stat_statements_info set stats_reset = '2026-12-08 10:00:00+00';
update extensions.pg_stat_statements set calls = 5 where dbid <> 1;
create temp table r10 as select test.paso580(0) as r;
select test.eq((select (r ->> 'estado') || ' | ' || test.motivos580(r) from r10),
               'fallida | los contadores de consultas se reiniciaron o se recortaron (reinicio de pg_stat_statements): el ritmo vuelve a medirse desde esta lectura',
               '10 reset: failed, in plain words');
select test.eq((select (test.item580(r, 'registros') ->> 'disponible') || ' ' || coalesce(test.item580(r, 'registros') ->> 'porcentaje', 'null') from r10),
               'false null', '10 no percentage');
select test.eq((select (datos ->> 'epoca') from canopy.consumo_lecturas order by medido_en desc limit 1), '2', '10 a new época');
create temp table r10b as select test.paso580(100) as r;
select test.eq((select (r ->> 'estado') || ' ' || (test.item580(r, 'registros') ->> 'ventana_horas') || ' ' || (test.item580(r, 'egreso') ->> 'ritmo_dia') from r10b),
               'ok 6.0 400', '10 six hours later: ok, the rate from the reset (100 in 6 h = 400 a day)');

-- 11) the total went down (an entry evicted, a reset without a date): failed ------------------------------------------------------
update extensions.pg_stat_statements set calls = calls - 50 where query like '%"menu_categories"%' and dbid <> 1;
create temp table r11 as select test.paso580(0) as r;
select test.ok((select r ->> 'estado' = 'fallida' and test.motivos580(r) like 'los contadores de consultas se reiniciaron o se recortaron (el total bajó)%' from r11),
               '11 the total went down: failed');
-- 12) the server discarded little-used entries (pg_stat_statements.max reached): a note, not a failure (review of 2026-12-09:
--     on a busy server every reading would have failed); the totals that still grow are a minimum
update extensions.pg_stat_statements_info set dealloc = 3;
create temp table r12 as select test.paso580(50) as r;
select test.eq((select (r ->> 'estado') || ' ' || (r ->> 'notas' like '%el servidor descartó entradas poco usadas de su conteo de consultas 3 vez/veces%')::text
                       || ' ' || (r ->> 'mensaje' like '%Nota: el servidor descartó%')::text || ' ' || (test.item580(r, 'egreso') ->> 'disponible') from r12),
               'ok true true true', '12 entries discarded: ok, with a note in the message; the traffic still measured');

-- 13) the previous reading is old (the job stopped): failed, saying how old --------------------------------------------------------
create temp table r13 as select test.paso580(50, 0, 20) as r;
select test.eq((select (r ->> 'estado') || ' | ' || test.motivos580(r) from r13),
               'fallida | la lectura anterior tiene 20 horas (debería tener unas 6): faltaron lecturas; revise «Lectura de consumo» en canopy-respaldos',
               '13 stale previous reading: failed');

-- 14) the counters did not move over 12 hours or more: failed (the count stopped, or nothing ran) -----------------------------------
delete from canopy.consumo_lecturas;
select canopy.consumo_tomar() is not null as primera;
create temp table r14 as select test.dia580(0) as a;
select test.eq((select string_agg(x ->> 'estado', ' ') from r14, jsonb_array_elements(a) x), 'ok fallida fallida fallida', '14 quiet from 12 hours on: failed');
select test.ok((select test.motivos580(a -> 3) = 'las consultas de la API no se movieron en 24 horas: el conteo está detenido, o el café, las TV y el vigía de caída estuvieron apagados' from r14),
               '14 the reason');

-- 15) the text of other accounts' statements is hidden: a permission problem, so a failed reading (the run turns red: review of
--     2026-12-09, it was a silent green); photos «no disponible» with the reason, the rest still measured ---------------------
update extensions.pg_stat_statements set query = '<insufficient privilege>' where userid in ('anon'::regrole, 'authenticated'::regrole) and dbid <> 1;
delete from canopy.consumo_lecturas;
select canopy.consumo_tomar() is not null as primera;
create temp table r15 as select test.paso580(1000) as r;
select test.eq((select (r ->> 'estado') || ' ' || (test.item580(r, 'egreso_cache') ->> 'disponible') || ' ' || coalesce(test.item580(r, 'egreso_cache') ->> 'porcentaje', 'null')
                       || ' | ' || (test.item580(r, 'egreso_cache') ->> 'motivo') || ' | ' || (test.item580(r, 'registros') ->> 'disponible') from r15),
               'fallida false null | sin permiso para ver el texto de las consultas: las lecturas con fotos no se distinguen | true', '15 hidden text: failed, photos not available, the rest measured');
select test.ok((select test.motivos580(r) like '%sin permiso para ver el texto de las consultas de la API (la cuenta dueña de la función necesita pg_read_all_stats)%' from r15),
               '15 the reason names what is missing');

-- 16) permission denied on the view: failed, «sin permiso» ---------------------------------------------------------------------------
alter table extensions.pg_stat_statements rename to pss_tabla;
create function test.negar580() returns table (userid oid, dbid oid, query text, calls bigint) language plpgsql as $$
begin raise exception 'permission denied for view pg_stat_statements' using errcode = '42501'; end $$;
create view extensions.pg_stat_statements as select * from test.negar580();
select test.pasar580(6);
create temp table r16 as select canopy.consumo_tomar() as r;
select test.eq((select (r ->> 'estado') || ' | ' || test.motivos580(r) || ' | ' || coalesce(test.item580(r, 'egreso') ->> 'porcentaje', 'null') from r16),
               'fallida | sin permiso para leer pg_stat_statements | null', '16 permission denied: failed, no percentage');
drop view extensions.pg_stat_statements;
alter table extensions.pss_tabla rename to pg_stat_statements;

-- 17) counting switched off (pg_stat_statements.track = none): failed -------------------------------------------------------------
set local pg_stat_statements.track = 'none';
create temp table r17 as select test.paso580(0) as r;
select test.eq((select (r ->> 'estado') || ' | ' || test.motivos580(r) from r17),
               'fallida | el conteo de consultas está apagado (pg_stat_statements.track = none)', '17 track = none: failed');
reset pg_stat_statements.track;

-- 18) the billing cycle known: what was used in it, and whether readings are missing ---------------------------------------------
delete from extensions.pg_stat_statements;
insert into extensions.pg_stat_statements values
  ('anon'::regrole, (select oid from pg_database where datname = current_database()), 'SELECT "public"."menu_categories" x', 100000),
  ('authenticated'::regrole, (select oid from pg_database where datname = current_database()), 'SELECT "public"."pos_snapshot"($1)', 50000);
-- a cycle that started five days ago: the readings of its first days are missing
insert into canopy.consumo_calibracion (calibrada, bytes_por_consulta, bytes_registro_por_consulta, bytes_cache_por_lectura_foto, factor_respaldo, dia_ciclo, nota)
  values (true, 1000, 1000, 100000, 0, extract(day from (now() - interval '5 days') at time zone 'UTC')::int, 'prueba ciclo');
delete from canopy.consumo_lecturas;
select canopy.consumo_tomar() is not null as primera;
create temp table r18 as select test.dia580(1000) -> 3 as r;
select test.ok((select (r -> 'ciclo' ->> 'inicio')::timestamptz <= now() and (r -> 'ciclo' ->> 'fin')::timestamptz > now() from r18), '18 the cycle, around now');
select test.eq((select (test.item580(r, 'registros') ->> 'ciclo_parcial') || ' ' || (test.item580(r, 'registros') ->> 'usado_ciclo') from r18),
               'true 4000000', '18 used in the cycle: the four steps'' share; the first days are missing: «parcial»');
select test.ok((select (test.item580(r, 'registros') ->> 'porcentaje')::numeric
                       >= round(4e6 * extract(epoch from (r -> 'ciclo' ->> 'fin')::timestamptz - (r -> 'ciclo' ->> 'inicio')::timestamptz) / 86400 * 100 / 1e9, 1) from r18),
               '18 parcial: never below the plain projection over the whole cycle');
select test.eq((select canopy._consumo_ciclo(31, '2027-02-15 12:00+00')::text), '("2027-01-31 00:00:00+00","2027-02-28 00:00:00+00")', '18 day 31 in February: its last day');
select test.eq((select canopy._consumo_ciclo(10, '2026-12-09 12:00+00')::text), '("2026-11-10 00:00:00+00","2026-12-10 00:00:00+00")', '18 before the day: the cycle of last month');

-- 19) the sizes: growth per day against a reading a day old -------------------------------------------------------------------------
update canopy.consumo_lecturas set datos = jsonb_set(datos, '{archivos,bytes}', to_jsonb((datos -> 'archivos' ->> 'bytes')::bigint - 2000000))
 where medido_en < now() - interval '14 hours';
create temp table r19 as select test.paso580(1000) as r;
select test.eq((select test.item580(r, 'archivos') ->> 'crecimiento_dia' from r19), '2000000', '19 files: 2 MB a day of growth');
select test.ok((select (test.item580(r, 'base') ->> 'en_12_meses')::numeric >= (test.item580(r, 'base') ->> 'bytes')::numeric from r19), '19 database: its size in 12 months');

-- 20) readings older than 400 days go; who may run what -------------------------------------------------------------------------------
insert into canopy.consumo_lecturas (medido_en, estado, resumen) values (now() - interval '401 days', 'ok', '{}');
select test.paso580(10);
select test.eq((select count(*)::int from canopy.consumo_lecturas where medido_en < now() - interval '400 days'), 0, '20 readings older than 400 days are dropped');
select test.login('anon'); set role anon;
select test.throws($$select canopy.consumo_tomar()$$, 'permission denied', '20 anon cannot take a reading');
select test.throws($$select public.avisos_inicio()$$, 'permission denied', '20 anon cannot read the Home cards');
reset role;
select test.login('owner', 'aal2'); set role authenticated;
select test.throws($$select canopy.consumo_tomar()$$, 'permission denied', '20 not even the owner from a page');
select test.throws($$select canopy._consumo_medir()$$, 'permission denied', '20 nor measure');
select test.throws($$select count(*) from canopy.consumo_lecturas$$, 'permission denied', '20 nor read the readings table');
select test.throws($$select count(*) from canopy.consumo_calibracion$$, 'permission denied', '20 nor the calibration');
reset role;
select test.eq((select string_agg(p.oid::regprocedure::text, ' ' order by 1) from pg_proc p
                 where (p.proname like '\_consumo%' or p.proname in ('consumo_tomar', 'avisos_inicio', 'pantalla_sello'))
                   and has_function_privilege('anon', p.oid, 'execute')),
               'pantalla_sello(text,text)', '20 of the new functions anon may run only the TVs'' stamp');

-- the review of 2026-12-09 ------------------------------------------------------------------------------------------------------------
-- calibrated constants without a cycle day for what follows (1 000 bytes per logged request: Logs Ingest = requests / 1 000 000 GB)
insert into canopy.consumo_calibracion (calibrada, bytes_por_consulta, bytes_registro_por_consulta, bytes_cache_por_lectura_foto, factor_respaldo, nota)
  values (true, 1000, 1000, 100000, 0, 'prueba revisión');

-- 21) a level from the percentage as shown: 49,98 % is shown 50,0 % and is level 50 (never a level that does not match) -----------
delete from canopy.consumo_lecturas;
delete from storage.objects;
insert into storage.objects (bucket_id, name, metadata) values ('menu-photos', 'grande.jpg', jsonb_build_object('size', 499800000));
create temp table r21 as select canopy.consumo_tomar() as r;
select test.eq((select (test.item580(r, 'archivos') ->> 'porcentaje') || ' ' || (test.item580(r, 'archivos') ->> 'nivel') from r21), '50.0 50',
               '21 files at 49,98 %: shown 50,0 %, level 50');
update storage.objects set metadata = jsonb_build_object('size', 749600000);
create temp table r21b as select test.paso580(1000) as r;
update storage.objects set metadata = jsonb_build_object('size', 899700000);
create temp table r21c as select test.paso580(1000) as r;
select test.eq((select (test.item580(r, 'archivos') ->> 'porcentaje') || ' ' || (test.item580(r, 'archivos') ->> 'nivel') || ' ' || (r -> 'alerta' ? 'archivos')::text from r21b)
               || ' / ' || (select (test.item580(r, 'archivos') ->> 'porcentaje') || ' ' || (test.item580(r, 'archivos') ->> 'nivel') from r21c),
               '75.0 75 true / 90.0 90', '21 74,96 % is 75,0 % and level 75; 89,97 % is 90,0 % and level 90');
select test.eq((select string_agg(x::text, ' ') from unnest(array[canopy._consumo_nivel(round(49.94, 1)), canopy._consumo_nivel(round(49.95, 1)),
                                                                   canopy._consumo_nivel(round(74.94, 1)), canopy._consumo_nivel(round(89.95, 1))]) x),
               '0 50 50 90', '21 the boundaries: 49,94 → 0; 49,95 → 50; 74,94 → 50; 89,95 → 90');

-- 22) files without their size in Storage: the figure is a minimum, said so; none with a size: failed, never 0 bytes -----------------
insert into storage.objects (bucket_id, name, metadata) values ('menu-photos', 'cortada.jpg', null), ('menu-photos', 'otra.jpg', '{"mimetype": "image/jpeg"}');
select test.pasar580(6);
create temp table r22 as select canopy.consumo_tomar() as r;
select test.eq((select (r ->> 'estado') || ' ' || (test.item580(r, 'archivos') ->> 'minimo') || ' ' || (test.item580(r, 'archivos') ->> 'sin_tamano')
                       || ' ' || (test.item580(r, 'archivos') ->> 'nota') from r22),
               'ok true 2 mínimo: 2 sin tamaño anotado', '22 two files without a size: the files'' figure is a minimum (the count for the card)');
select test.ok((select r ->> 'mensaje' like '%Nota: 2 archivos no tienen su tamaño anotado en Storage: la cifra de Archivos es un mínimo%' from r22), '22 the note in the message');
update storage.objects set metadata = null;
select test.pasar580(6);
create temp table r22b as select canopy.consumo_tomar() as r;
select test.eq((select (r ->> 'estado') || ' | ' || test.motivos580(r) || ' | ' || (test.item580(r, 'archivos') ->> 'disponible') || ' '
                       || coalesce(test.item580(r, 'archivos') ->> 'porcentaje', 'null') from r22b),
               'fallida | ninguno de los 3 archivos tiene su tamaño anotado en Storage: el tamaño no se puede medir | false null',
               '22 no file with a size: failed, «no disponible», never 0 %');

-- 23) a run by hand right after a failed reading: measured again; a window under an hour gives no rate (never a wild one) --------
select test.pasar580(10.0 / 60);
create temp table r23 as select canopy.consumo_tomar() as r;
select test.ok((select r -> 'repetida' is null from r23), '23 ten minutes after a failed reading: measured again');
delete from canopy.consumo_lecturas;
create temp table r23a as select canopy.consumo_tomar() as r;     -- failed (the files), with its counters
select test.pasar580(10.0 / 60);
update extensions.pg_stat_statements set calls = calls + 500 where query like '%"menu_categories"%' and dbid <> 1;
create temp table r23b as select canopy.consumo_tomar() as r;
select test.eq((select (r23a.r ->> 'estado') || ' ' || coalesce(r23b.r ->> 'repetida', 'medida') || ' ' || (test.item580(r23b.r, 'registros') ->> 'disponible') || ' | '
                       || (test.item580(r23b.r, 'registros') ->> 'motivo') from r23a, r23b),
               'fallida medida false | la lectura anterior es de hace 10 minutos: el ritmo se mide en la próxima lectura',
               '23 the counters ten minutes apart: no rate (500 in 10 minutes would read as 72 000 a day)');
update storage.objects set metadata = jsonb_build_object('size', 1000);

-- 24) the worst day of the last 14 decides when it is worse than today (review of 2026-12-09: a busy day was forgotten the next) --
delete from canopy.consumo_lecturas;
select canopy.consumo_tomar() is not null as primera;
create temp table r24 as select test.dia580(20000) as busy, test.dia580(500) as quiet;
create temp table r24l as select quiet -> 3 as r from r24;
select test.eq((select (test.item580(r, 'registros') ->> 'ritmo_dia') || ' ' || (test.item580(r, 'registros') ->> 'base_ritmo') || ' '
                       || (test.item580(r, 'registros') ->> 'nivel') || ' ' || ((test.item580(r, 'registros') ->> 'peor_dia')::numeric >= 40000000)::text || ' '
                       || ((test.item580(r, 'registros') ->> 'dias_cupo')::numeric <= 25)::text || ' ' || (test.item580(r, 'registros') ->> 'dias_cupo_base') from r24l),
               '2000000 peor 90 true true peor', '24 a quiet day after a busy one: today 2 MB a day, but the projection and «días de cupo» use the worst day');
select test.ok((select r ->> 'mensaje' like '%Consultas registradas (Logs Ingest) llegaría al %al ritmo del peor día de los últimos 14 (% por día; hoy 2,0 MB)%' and r -> 'alerta' ? 'registros' from r24l),
               '24 the message says which rate it used');
select test.ok((select (test.item580(r, 'base') ->> 'porcentaje_12_meses') is not null from r24l), '24 the sizes carry their figure in 12 months');

-- 25) a short window (the first day, or after a reset): 90 % turns the run red, saying so; 75 % waits for a day of readings ------
delete from canopy.consumo_lecturas;
select canopy.consumo_tomar() is not null as primera;
create temp table r25 as select test.paso580(7300) as r;            -- 29 200 a day: 90,5 % of Logs Ingest over 6 hours
select test.eq((select (r -> 'avisar' ? 'registros')::text || ' ' || (test.item580(r, 'registros') ->> 'ventana_horas') from r25), 'true 6.0',
               '25 90 % over a 6-hour window: the run turns red');
select test.ok((select r ->> 'mensaje' like 'AVISO 90 %: Consultas registradas%(estimación de una ventana corta de 6 h)%' from r25), '25 it says the window is short');
create temp table r25r as select canopy.consumo_tomar() as r;
select test.eq((select (r ->> 'repetida') || ' ' || (r -> 'avisar' ? 'registros')::text from r25r), 'true true',
               '25 repeated within 20 minutes: the same warning (the job stays red)');
delete from canopy.consumo_lecturas;
select canopy.consumo_tomar() is not null as primera;
create temp table r25b as select test.paso580(6100) as r;           -- 75,6 % over 6 hours
select test.eq((select (r -> 'avisar' ? 'registros')::text || ' ' || (r -> 'alerta' ? 'registros')::text || ' ' || (test.item580(r, 'registros') ->> 'sin_correo') from r25b),
               'false true ventana_corta', '25 75 % over a 6-hour window: no e-mail yet, but «alerta»');
select test.ok((select r ->> 'mensaje' like 'Posible AVISO 75 % (ventana corta de 6 h: se confirma con un día de lecturas): Consultas registradas%'
                       and r ->> 'mensaje' not like '%Bien:%' from r25b), '25 the message says «Posible AVISO», never «Bien»');

-- 26) today is never a «whole day» for the worst day (integration review 2026-12-09: from noon in Costa Rica, readings ending
--     today carried 18 «hours», partly yesterday's, and today counted as a whole day; the suite failed in the UTC evening).
--     Readings: one at -26 h, one at -18 h with no traffic, then the job stopped and the next reading, now, brings 18 hours of
--     traffic in one share. At every hour of the day that share ends today: before the fix it alone made today «whole»
delete from canopy.consumo_lecturas;
select canopy.consumo_tomar() is not null as primera;
select test.pasar580(8);
select test.paso580(0, 0, 0) is not null as quieta;                  -- at -8 h → moved to -18 h below
select test.pasar580(18);
update extensions.pg_stat_statements set calls = calls + 26000 where query like '%"menu_categories"%' and dbid <> 1;
create temp table r26 as select canopy.consumo_tomar() as r;
select test.eq((select (test.item580(r, 'registros') ->> 'ventana_horas') || ' ' || (test.item580(r, 'registros') ->> 'ritmo_dia') || ' '
                       || coalesce(test.item580(r, 'registros') ->> 'peor_dia', 'null') || ' ' || (test.item580(r, 'registros') ->> 'base_ritmo') || ' '
                       || (test.item580(r, 'registros') ->> 'dias_cupo_base') from r26),
               '26.0 24000000 null hoy hoy', '26 a reading that ends today is not a whole day: no worst day yet, the rate over the window (24 MB a day)');
select test.ok((select test.motivos580(r) like '%la lectura anterior tiene 18 horas%' from r26), '26 the gap itself still fails the reading');
-- the next day the same 18 hours are a day of the past: they count (one day later the share lies in yesterday)
select test.pasar580(24);
create temp table r26b as select test.paso580(1000) as r;
select test.ok((select coalesce((test.item580(r, 'registros') ->> 'peor_dia')::numeric, 0) >= 26000000 * 24 / 26 from r26b),
               '26 a past day with the long share counts as its day once today is over');

select test.done();
rollback;
