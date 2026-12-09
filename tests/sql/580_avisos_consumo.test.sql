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

-- 2) a second call within 20 minutes answers the last reading again; the job's own failure is recorded with its reason --------
select test.eq((select (canopy.consumo_tomar() ->> 'repetida') || ' ' || count(*) from canopy.consumo_lecturas), 'true 1', '2 within 20 minutes: «repetida», nothing recorded');
create temp table r2 as select canopy.consumo_tomar(E'respuesta vacía\n\x01 de psql') as r;
select test.eq((select (r ->> 'estado') || ' | ' || test.motivos580(r) from r2),
               'fallida | el trabajo de lectura no recibió una respuesta válida: respuesta vacía de psql', '2 p_falla: a failed reading with its reason, one line');
select test.eq((select count(*)::int from canopy.consumo_lecturas where datos is null and estado = 'fallida'), 1, '2 recorded at once (it rejects the reading just taken), nothing measured');
select test.eq((select (canopy.consumo_tomar('otra vez') ->> 'repetida') || ' ' || count(*) from canopy.consumo_lecturas), 'true 2', '2 a second p_falla at once: «repetida» (once only)');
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
select test.ok((select a -> 0 ->> 'mensaje' like '%En la tarjeta de Inicio: AVISO 75 %: Consultas registradas%' from r7b), '7 in between: on the card');

-- 8) 90 %: a higher level warns at once ------------------------------------------------------------------------------------------
create temp table r8 as select test.dia580(7300) as a;
select test.eq((select string_agg((test.item580(x, 'registros') ->> 'nivel') || '/' || (test.item580(x, 'registros') ->> 'avisa'), ' ')
                  from r8, jsonb_array_elements(a) x), '75/false 75/false 75/false 90/true', '8 90 %: warned when reached');
select test.ok((select a -> 3 ->> 'mensaje' like '%AVISO 90 %: Consultas registradas (Logs Ingest) llegaría al 90,5 % %' and (a -> 3 ->> 'nivel')::int = 90 from r8),
               '8 the message and the reading''s level');

-- 9) photos: an uncalibrated estimate never turns the run red; calibrated, it does -----------------------------------------------
insert into canopy.consumo_calibracion (calibrada, bytes_por_consulta, bytes_registro_por_consulta, bytes_cache_por_lectura_foto, factor_respaldo, nota)
  values (false, 1, 1, 100000, 0, 'prueba sin calibrar');
delete from canopy.consumo_lecturas;
select canopy.consumo_tomar() is not null as primera;
create temp table r9 as select test.dia580(10, 375) -> 3 as r;    -- 1 500 photo reads a day × 100 kB = 150 MB a day
select test.eq((select (test.item580(r, 'egreso_cache') ->> 'porcentaje') || ' ' || (test.item580(r, 'egreso_cache') ->> 'nivel') || ' '
                       || (test.item580(r, 'egreso_cache') ->> 'cuenta') || ' ' || (r -> 'avisar' ? 'egreso_cache')::text || ' ' || (r ->> 'calibrada') from r9),
               '93.0 90 false false false', '9 not calibrated: 93 % on the card, no warning');
select test.ok((select r ->> 'mensaje' like '%Fotos desde la copia rápida (Cached Egress) llegaría al 93,0 %%(estimación sin calibrar: solo en la tarjeta).%'
                       and r ->> 'mensaje' like '%Las estimaciones de tráfico están sin calibrar%' from r9), '9 the card says «sin calibrar»');
insert into canopy.consumo_calibracion (calibrada, bytes_por_consulta, bytes_registro_por_consulta, bytes_cache_por_lectura_foto, factor_respaldo, nota)
  values (true, 1, 1, 100000, 0, 'prueba calibrada');
create temp table r9b as select test.paso580(10, 375) as r;
select test.eq((select (test.item580(r, 'egreso_cache') ->> 'cuenta') || ' ' || (r -> 'avisar' ? 'egreso_cache')::text from r9b), 'true true',
               '9 calibrated: the same rate warns');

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
-- 12) the server discarded counted statements (pg_stat_statements.max reached): failed
update extensions.pg_stat_statements_info set dealloc = 3;
create temp table r12 as select test.paso580(50) as r;
select test.ok((select r ->> 'estado' = 'fallida' and test.motivos580(r) like '%(el servidor descartó consultas contadas)%' from r12), '12 entries discarded: failed');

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

-- 15) the text of other accounts' statements is hidden: photos «no disponible» with the reason, the rest measured -----------------
update extensions.pg_stat_statements set query = '<insufficient privilege>' where userid in ('anon'::regrole, 'authenticated'::regrole) and dbid <> 1;
delete from canopy.consumo_lecturas;
select canopy.consumo_tomar() is not null as primera;
create temp table r15 as select test.paso580(1000) as r;
select test.eq((select (r ->> 'estado') || ' ' || (test.item580(r, 'egreso_cache') ->> 'disponible') || ' ' || coalesce(test.item580(r, 'egreso_cache') ->> 'porcentaje', 'null')
                       || ' | ' || (test.item580(r, 'egreso_cache') ->> 'motivo') || ' | ' || (test.item580(r, 'registros') ->> 'disponible') from r15),
               'ok false null | sin permiso para ver el texto de las consultas: las lecturas con fotos no se distinguen | true', '15 hidden text: photos not available, the rest measured');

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

select test.done();
rollback;
