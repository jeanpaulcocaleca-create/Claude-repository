-- supabase/tools/reversion-0044.sql alone: undoes migration 0044 (the usage reading, the Home cards' function, the TVs'
-- stamp) and 0044 then applies again. It refuses while 0044 is not applied or a later migration is; it drops exactly the
-- nine functions of 0044 and nothing else, keeps the readings and the calibrations (no row deleted or changed), and takes
-- version 44 off the ledger. 0044 then applies again over that: the same functions with the same rights, no calibration
-- row added, the readings still there. Twice.
begin;
create function test.fns585() returns table (k text, h text, acl text) language sql stable as $$
  select p.oid::regprocedure::text, md5(p.prosrc), coalesce(p.proacl::text, '-') from pg_proc p
   where p.pronamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) $$;
create function test.data585() returns table (k text, v text) language plpgsql stable as $$
declare r record;
begin
  for r in select c.oid::regclass::text as n from pg_class c where c.relkind in ('r', 'p') and c.oid <> 'canopy.migrations'::regclass
              and c.relnamespace in ('public'::regnamespace, 'canopy'::regnamespace, 'acct'::regnamespace) order by 1 loop
    k := r.n;
    execute format('select count(*) || '':'' || coalesce(md5(string_agg(x::text, E''\n'' order by x::text)), ''-'') from %s x', r.n) into v;
    return next;
  end loop;
end $$;
create function test.diff585(a text, b text) returns text language plpgsql as $$
declare res text;
begin
  execute format('select coalesce(string_agg(distinct k, '' '' order by k), '''') from ('
                 || '(select j ->> ''k'' from (select to_jsonb(x) from %1$s x except select to_jsonb(y) from %2$s y) q(j)) union all '
                 || '(select j ->> ''k'' from (select to_jsonb(y) from %2$s y except select to_jsonb(x) from %1$s x) q(j))) z(k)', a, b) into res;
  return res;
end $$;

-- 0047 (version 7), 0046 (version 6) and 0045 (version 5) come after: reverted first, newest first, as the owner would (a
-- reversal refuses while a later migration is applied)
\o /dev/null
\ir ../../supabase/tools/reversion-0047.sql
\ir ../../supabase/tools/reversion-0046.sql
\ir ../../supabase/tools/reversion-0045.sql
\o
set local lock_timeout = 0;

-- 0) under 0044: a reading taken and a calibration written down -------------------------------------------------------------------
select canopy.consumo_tomar() is not null as lectura;
insert into canopy.consumo_calibracion (calibrada, bytes_por_consulta, bytes_registro_por_consulta, bytes_cache_por_lectura_foto, factor_respaldo, dia_ciclo, nota)
  values (true, 2100, 3000, 900000, 1.2, 14, 'calibrada contra Usage');
create temp table f44 as select * from test.fns585();
create temp table d44 as select * from test.data585();
select test.eq((select count(*)::int from canopy.consumo_lecturas) || ' ' || (select count(*)::int from canopy.consumo_calibracion), '1 2', '0 (fixture) one reading, two calibrations');

-- 1) a later migration applied: refused with its message, nothing changed -----------------------------------------------------------
insert into canopy.migrations (version, name) values (45, 'siguiente de prueba');
savepoint later;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\set LAST_ERROR_SQLSTATE 00000
\o /dev/null
\ir ../../supabase/tools/reversion-0044.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint later;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'Hay una migración posterior a la 0044 aplicada (45): revierta esa primero. No se cambió nada.', '1 refused with its message');
delete from canopy.migrations where version = 45;
select test.eq(test.diff585('f44', '(select * from test.fns585())') || test.diff585('d44', '(select * from test.data585())'), '', '1 nothing changed');

-- 2) the reversal ---------------------------------------------------------------------------------------------------------------------
\o /dev/null
\ir ../../supabase/tools/reversion-0044.sql
\o
set local lock_timeout = 0;   -- as before the reversal (it sets its own for the transaction)
select test.eq(public.canopy_schema_version(), 43, '2 back at version 43');
select test.eq((select string_agg(f.k, ' ' order by f.k) from f44 f where not exists (select 1 from test.fns585() g where g.k = f.k)),
               'avisos_inicio() canopy._consumo_bytes(numeric) canopy._consumo_ciclo(integer,timestamp with time zone) canopy._consumo_medir() '
               || 'canopy._consumo_nivel(numeric) canopy._consumo_num(numeric,integer) canopy._consumo_texto(text) canopy.consumo_tomar(text) '
               || 'pantalla_sello(text,text)', '2 exactly the nine functions of 0044 are gone');
select test.eq(test.diff585('(select * from f44 where k !~ ''(avisos_inicio|_consumo_|consumo_tomar|pantalla_sello)'')', '(select * from test.fns585())'), '',
               '2 every other function as it was (text and rights)');
select test.eq(test.diff585('d44', '(select * from test.data585())'), '', '2 no row deleted or changed: the readings and the calibrations stay');
\pset format unaligned
\pset tuples_only on
\set tmp585 `mktemp`
\o :tmp585
\ir ../../supabase/tools/release-check.sql
\o
\set j585 `cat :'tmp585'`
\! rm -f :tmp585
\pset tuples_only off
\pset format aligned
select test.eq((:'j585'::jsonb) -> 'migrations_missing', '[44, 45, 46, 47]'::jsonb, '2 release-check.sql: migrations_missing = [44, 45, 46, 47] (45 to 47 reverted first)');
\set hdr585 `cd "$(git rev-parse --show-toplevel)" && grep -oE 'migrations_missing = [[][0-9, ]*[]]' supabase/tools/reversion-0044.sql | head -1 | sed 's/^migrations_missing = //'`
select test.eq((:'j585'::jsonb) -> 'migrations_missing', nullif(:'hdr585', '')::jsonb, '2 the header of reversion-0044.sql says the migrations_missing that release-check.sql gives');
select test.eq((:'j585'::jsonb) -> 'functions_missing', '["reloj_guardada_confirmar", "reloj_guardada_subir", "reloj_guardadas_estado", "reloj_guardadas_lista", "reloj_guardadas_periodo", "reloj_guardadas_revisar", "reloj_marcar"]'::jsonb,
               '2 release-check.sql: no function the pages need is missing but the seven of 0046, reverted first (they work without 0044)');
select test.eq((:'j585'::jsonb) -> 'anon_can_run', '["canopy_schema_version", "order_status", "pantalla_datos", "place_room_order", "room_lookup"]'::jsonb,
               '2 release-check.sql: a visitor runs what it ran before 0044');

-- 3) 0044 again ---------------------------------------------------------------------------------------------------------------------
\o /dev/null
\ir ../../supabase/migrations/0044_avisos_consumo.sql
\o
select test.eq(public.canopy_schema_version(), 44, '3 applied again: version 44');
select test.eq(test.diff585('f44', '(select * from test.fns585())'), '', '3 the same functions (text and rights) as the first time');
select test.eq(test.diff585('d44', '(select * from test.data585())'), '', '3 no row added or changed (no second starting calibration)');
select test.eq((select calibrada::text || ' ' || bytes_por_consulta from canopy.consumo_calibracion order by anotada_en desc, id desc limit 1), 'true 2100',
               '3 the owner''s calibration is still the one in force');
\o /dev/null
\ir ../../supabase/tools/reversion-0044.sql
\ir ../../supabase/migrations/0044_avisos_consumo.sql
\o
select test.eq(public.canopy_schema_version() || ' ' || test.diff585('f44', '(select * from test.fns585())') || test.diff585('d44', '(select * from test.data585())'),
               '44 ', '4 reverted and applied a second time: the same');

-- 5) the reversal when 0044 is not applied: refused with its message ---------------------------------------------------------------
\o /dev/null
\ir ../../supabase/tools/reversion-0044.sql
\o
savepoint notyet;
\set ON_ERROR_STOP 0
\set ON_ERROR_ROLLBACK on
\o /dev/null
\ir ../../supabase/tools/reversion-0044.sql
\o
\set ON_ERROR_ROLLBACK off
\set ON_ERROR_STOP 1
rollback to savepoint notyet;
select test.eq(:'LAST_ERROR_MESSAGE'::text, 'La migración 0044 no está aplicada: no hay nada que revertir. No se cambió nada.', '5 a second reversal is refused with its message');

select test.done();
rollback;
