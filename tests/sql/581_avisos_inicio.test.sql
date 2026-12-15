-- Migration 0044 · public.avisos_inicio(): the Home cards. The backup in two parts, each with its age: the database decided by
-- its last verified copy (docs/RESPALDOS.md: amber after 26 h, red after 50 h) whatever the photos say; the photos by the newest
-- «fotos:» line (36 hours, then «vieja»); the rows of before 2026-12 (one part) still read. And the last usage reading.
begin;
create function test.ts581(h numeric) returns text language sql stable as $$
  select to_char((now() - make_interval(secs => h * 3600)) at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') $$;
create function test.fila581(p_status text, p_horas numeric, p_prueba text, p_detalle text) returns void language sql as $$
  insert into canopy.backup_runs (source, status, started_at, finished_at, size_bytes, file_name, restore_test, row_counts, detail)
  values ('cloud', p_status, now() - make_interval(secs => p_horas * 3600 + 600), now() - make_interval(secs => p_horas * 3600),
          case when p_status = 'ok' then 480000 end, 'canopy-respaldo-x.tar.age', p_prueba, '{}', p_detalle) $$;
create function test.av581() returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform test.login('owner', 'aal2'); set local role authenticated;
  r := public.avisos_inicio();
  reset role;
  return r;
end $$;
create function test.linea581() returns text language sql as $$
  select (r -> 'respaldo' ->> 'formato') || ' | base ' || (r -> 'respaldo' -> 'base' ->> 'estado') || ' | fotos '
         || (r -> 'respaldo' -> 'fotos' ->> 'estado') || ' ' || (r -> 'respaldo' -> 'fotos' ->> 'palabra') || ' | ' || (r -> 'respaldo' ->> 'salud')
    from test.av581() r $$;
delete from canopy.backup_runs;
delete from canopy.consumo_lecturas;

-- 1) only the owner -----------------------------------------------------------------------------------------------------------------
select test.login('cafe'); set role authenticated;
select test.eq(public.avisos_inicio() ->> 'error', 'not_owner', '1 the café login: not_owner');
reset role;
select test.login('accountant'); set role authenticated;
select test.eq(public.avisos_inicio() ->> 'error', 'not_owner', '1 the accountant: not_owner');
reset role;

-- 2) no backup ever: both parts red; no usage reading ---------------------------------------------------------------------------------
select test.eq(test.linea581(), 'ninguno | base rojo | fotos rojo nunca | rojo', '2 no record: red, «nunca»');
select test.eq((select r -> 'consumo' from test.av581() r), '{"lecturas": 0}'::jsonb, '2 no usage reading yet');

-- 3) the database copied and verified 5 h ago, the photos incomplete: green database, amber photos, never one green line ------------
select test.fila581('ok', 5, 'passed', 'base: verificada (12 tablas, 3456 filas; contenido idéntico en 12 tablas)' || E'\n'
                    || 'fotos: incompletas (40 de 43; faltan 3: ya no está en Storage) · ' || test.ts581(5.2));
select test.eq(test.linea581(), 'dos-partes | base verde | fotos ambar incompletas | ambar', '3 base ok + fotos incompletas: two rows, amber overall');
select test.eq((select (f ->> 'copiadas') || ' de ' || (f ->> 'total') || ' | ' || (f ->> 'motivo') || ' | ' || (((f ->> 'at')::timestamptz - (now() - interval '5.2 hours')) < interval '1 second')::text
                  from test.av581() r, lateral (select r -> 'respaldo' -> 'fotos' f) x), '40 de 43 | ya no está en Storage | true', '3 how many, why, when');
select test.eq((select (b ->> 'linea') || ' | ' || (b ->> 'prueba') from test.av581() r, lateral (select r -> 'respaldo' -> 'base' b) x),
               'verificada (12 tablas, 3456 filas; contenido idéntico en 12 tablas) | passed', '3 the database line');

-- 4) the database 60 h old (two nights failed) while the photos are complete and fresh: the database red, whatever the photos say ---------
delete from canopy.backup_runs;
select test.fila581('ok', 60, 'passed', 'base: verificada (12 tablas, 3456 filas; contenido idéntico en 12 tablas)' || E'\n'
                    || 'fotos: completas (43 de 43; 2 nuevas) · ' || test.ts581(60.2));
select test.fila581('failed', 36, 'skipped', 'base: falló en: volcar la base' || E'\n' || 'fotos: completas (43 de 43; 0 nuevas) · ' || test.ts581(36.2));
select test.fila581('failed', 12, 'skipped', 'base: falló en: volcar la base' || E'\n' || 'fotos: completas (43 de 43; 1 nueva) · ' || test.ts581(12.2));
select test.eq(test.linea581(), 'dos-partes | base rojo | fotos verde completas | rojo', '4 base vieja + fotos completas: the database red');
select test.eq((select (b ->> 'fallo') || ' | ' || (b ->> 'fallos_7d') || ' | ' || (((b ->> 'ultima_at')::timestamptz) < now() - interval '59 hours')::text
                  from test.av581() r, lateral (select r -> 'respaldo' -> 'base' b) x), 'falló en: volcar la base | 2 | true', '4 why the last night failed, how many, since when');

-- 5) amber database: 30 h old, or copied without the restore test ----------------------------------------------------------------------
delete from canopy.backup_runs;
select test.fila581('ok', 30, 'passed', 'base: verificada (12 tablas, 3456 filas; contenido idéntico en 12 tablas)' || E'\n'
                    || 'fotos: completas (43 de 43; 0 nuevas) · ' || test.ts581(30.2));
select test.eq(test.linea581(), 'dos-partes | base ambar | fotos verde completas | ambar', '5 30 h: amber database');
select test.fila581('ok', 1, 'skipped', 'base: copiada sin prueba de restauración' || E'\n' || 'fotos: sin dato (aún no hay copia de fotos)');
select test.eq(test.linea581(), 'dos-partes | base ambar | fotos ambar sin-dato | ambar', '5 copied without the test: amber; photos «sin dato»');
select test.eq((select r -> 'respaldo' -> 'fotos' ->> 'motivo' from test.av581() r), 'aún no hay copia de fotos', '5 the reason of «sin dato»');

-- 5b) only a copy WITHOUT the restore test is recent (a manual or computer run) while the last verified one is 55 h old: the
--     database is red (no verified copy within 50 h); the unverified copy is named, never counted as verified
delete from canopy.backup_runs;
select test.fila581('ok', 55, 'passed', 'base: verificada (12 tablas, 3456 filas; contenido idéntico en 12 tablas)' || E'\n'
                    || 'fotos: completas (43 de 43; 0 nuevas) · ' || test.ts581(55.2));
select test.fila581('ok', 2, 'skipped', 'base: copiada sin prueba de restauración' || E'\n' || 'fotos: completas (43 de 43; 0 nuevas) · ' || test.ts581(2.2));
select test.eq(test.linea581(), 'dos-partes | base rojo | fotos verde completas | rojo', '5b an unverified copy never makes the database green or amber');
select test.eq((select (((b ->> 'sin_prueba_at')::timestamptz) > now() - interval '3 hours')::text || ' ' || (((b ->> 'ultima_at')::timestamptz) < now() - interval '54 hours')::text
                  from test.av581() r, lateral (select r -> 'respaldo' -> 'base' b) x), 'true true', '5b the unverified copy and the last verified one, each with its time');
select test.fila581('ok', 1, 'passed', 'base: verificada (12 tablas, 3456 filas; contenido idéntico en 12 tablas)' || E'\n'
                    || 'fotos: completas (43 de 43; 0 nuevas) · ' || test.ts581(1.2));
select test.eq((select coalesce(r -> 'respaldo' -> 'base' ->> 'sin_prueba_at', 'null') || ' | ' || test.linea581() from test.av581() r),
               'null | dos-partes | base verde | fotos verde completas | verde', '5b a verified copy after it: green, nothing unverified to name');

-- 6) the photos: omitted (red), complete but older than 36 h («vieja», amber) ------------------------------------------------------------
delete from canopy.backup_runs;
select test.fila581('ok', 2, 'passed', 'base: verificada (12 tablas, 3456 filas; contenido idéntico en 12 tablas)' || E'\n'
                    || 'fotos: omitidas (la lista no se pudo leer) · ' || test.ts581(2.2));
select test.eq(test.linea581(), 'dos-partes | base verde | fotos rojo omitidas | rojo', '6 omitted: red photos');
select test.eq((select r -> 'respaldo' -> 'fotos' ->> 'motivo' from test.av581() r), 'la lista no se pudo leer', '6 and why');
delete from canopy.backup_runs;
select test.fila581('ok', 2, 'passed', 'base: verificada (12 tablas, 3456 filas; contenido idéntico en 12 tablas)' || E'\n'
                    || 'fotos: completas (43 de 43; 0 nuevas) · ' || test.ts581(40));
select test.eq(test.linea581(), 'dos-partes | base verde | fotos ambar vieja | ambar', '6 a complete copy of 40 h ago: «vieja», amber');

-- 6b) an incomplete or omitted copy older than 36 h is «vieja» too (what it was is kept in «fue»); omitted stays red
delete from canopy.backup_runs;
select test.fila581('ok', 2, 'passed', 'base: verificada (12 tablas, 3456 filas; contenido idéntico en 12 tablas)' || E'\n'
                    || 'fotos: incompletas (40 de 43; faltan 3: HTTP 404) · ' || test.ts581(48));
select test.eq((select test.linea581() || ' | ' || (r -> 'respaldo' -> 'fotos' ->> 'fue') from test.av581() r),
               'dos-partes | base verde | fotos ambar vieja | ambar | incompletas', '6b an incomplete copy of 48 h ago: «vieja», amber');
update canopy.backup_runs set detail = replace(detail, 'fotos: incompletas (40 de 43; faltan 3: HTTP 404)', 'fotos: omitidas (la base rechazó la conexión)');
select test.eq((select test.linea581() || ' | ' || (r -> 'respaldo' -> 'fotos' ->> 'fue') from test.av581() r),
               'dos-partes | base verde | fotos rojo vieja | rojo | omitidas', '6b an omitted copy of 48 h ago: still red');

-- 7) the rows of before 2026-12 (one part: «ok» meant the database and the photos together) ----------------------------------------------
delete from canopy.backup_runs;
select test.fila581('ok', 5, 'passed', 'respaldo completo');
select test.eq(test.linea581(), 'una-parte | base verde | fotos verde misma-copia | verde', '7 the old format: one copy, both parts from it');
select test.fila581('failed', 1, 'skipped', 'falló en: volcar la base');
select test.eq((select (r -> 'respaldo' -> 'base' ->> 'fallo') || ' | ' || test.linea581() from test.av581() r),
               'falló en: volcar la base | una-parte | base verde | fotos verde misma-copia | verde', '7 an old failed row: its reason; the last copy still decides');
update canopy.backup_runs set finished_at = now() - interval '55 hours' where status = 'ok';
select test.eq(test.linea581(), 'una-parte | base rojo | fotos rojo misma-copia | rojo', '7 old format, 55 h: red');
update canopy.backup_runs set detail = null where status = 'ok';
select test.eq(test.linea581(), 'una-parte | base rojo | fotos rojo misma-copia | rojo', '7 an old row without detail');

-- 8) the last usage reading, and whether it is old ---------------------------------------------------------------------------------
select canopy.consumo_tomar() is not null as lectura;
select test.eq((select (r -> 'consumo' ->> 'lecturas') || ' ' || (r -> 'consumo' ->> 'vieja') || ' ' || (r -> 'consumo' -> 'resumen' ->> 'estado')
                  from test.av581() r), '1 false fallida', '8 one reading (failed here: no pg_stat_statements), not old');
update canopy.consumo_lecturas set medido_en = now() - interval '15 hours';
select test.eq((select (r -> 'consumo' ->> 'vieja') || ' ' || (r -> 'consumo' ->> 'horas') from test.av581() r), 'true 15.0', '8 15 hours: old');

select test.done();
rollback;
