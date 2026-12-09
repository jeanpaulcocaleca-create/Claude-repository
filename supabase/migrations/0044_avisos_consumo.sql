-- =====================================================================================================
-- Canopy OS · migración 0044 · Avisos y respaldo a la vista (versión 4 del plan del corte de noviembre)
-- Pegar TODO en Supabase → SQL Editor → New query → Run. Requiere: 0043. Una sola transacción.
--
-- Qué hace (D-077; guía: docs/ACTIVACION-AVISOS.md)
--   1. Lectura estimada del consumo, cada 6 horas, contra los cupos del plan gratuito de Supabase:
--      * canopy.consumo_tomar(): la ÚNICA función que puede ejecutar la cuenta canopy_consumo (la crea el dueño con
--        supabase/tools/consumo-cuenta.sql; su llave vive solo como secreto en su repositorio privado). Mide lo que la
--        base puede ver de sí misma —tamaño de la base, archivos por depósito, el registro de cambios (WAL) si se deja
--        leer, y cuántas consultas hicieron las cuentas de la API (anon y authenticated) según pg_stat_statements—,
--        estima el tráfico (Egress), las fotos servidas desde la copia rápida (Cached Egress) y las consultas
--        registradas (Logs Ingest) con las constantes de calibración, y ANOTA la lectura. Nunca da 0 por algo que no
--        pudo medir: dice «no disponible» y por qué, y la lectura queda «fallida» si falta la extensión, si no hay
--        permiso, si los contadores se reiniciaron, si la lectura anterior es vieja o si un valor es imposible.
--      * canopy.consumo_calibracion: las constantes (bytes por consulta, por consulta registrada, por lectura pública
--        con fotos; el respaldo nocturno; el día de inicio del ciclo). Un solo lugar. La primera fila son los valores de
--        partida del estudio del corte (D-071) y dice «sin calibrar»; el dueño anota una calibración con
--        supabase/tools/consumo-calibrar.sql después de comparar una semana con la página «Usage» de Supabase.
--      * canopy.consumo_lecturas: cada lectura (también las fallidas), con lo medido y el resumen que vio el trabajo.
--   2. public.avisos_inicio(): lo que muestran las tarjetas de Inicio (solo el dueño): el respaldo con la BASE y las
--      FOTOS por separado, cada parte con su edad (la base en rojo con más de 50 h sin copia verificada, digan lo que
--      digan las fotos; docs/RESPALDOS.md), y la última lectura de consumo.
--   3. public.pantalla_sello(tv, pagina): «¿cambió algo?» para las TV, con la llave pública: un sello corto de
--      exactamente lo que lee cada página (el menú, los datos de esa TV, o el tablero viejo), y la hora del servidor.
--      Respuesta de forma fija; no expone ninguna tabla. Las TV bajan los datos completos solo cuando el sello cambia.
-- Qué cambia para el personal: nada. Las cajas, la cocina, el reloj y el menú QR no la usan.
-- Qué cambia en la base: dos tablas nuevas en canopy (lecturas y calibración, con una fila de calibración de
--   partida), nueve funciones nuevas (tres que se llaman: consumo_tomar, avisos_inicio y pantalla_sello; seis ayudantes
--   internos en canopy). Ninguna tabla, regla, permiso ni función existente cambia; ningún registro del
--   negocio se toca.
-- Antes de aplicarla: «Respaldo inmediato» en verde. No hace falta publicar antes: las páginas de hoy no la usan, y las
--   nuevas funcionan también sin ella (la tarjeta de respaldo vuelve a la de hoy y las TV preguntan como hoy).
-- Reversión: supabase/tools/reversion-0044.sql (quita las nueve funciones; las lecturas y las calibraciones quedan).
-- =====================================================================================================
select canopy.migration_begin(44, 'avisos_consumo');
set local lock_timeout = '8s';

-- 1) las constantes de calibración: un solo lugar, con su historia (una fila por calibración; vale la más nueva) -------------
create table if not exists canopy.consumo_calibracion (
  id                           bigint generated always as identity primary key,
  anotada_en                   timestamptz not null default now(),
  calibrada                    boolean not null,
  -- tráfico de la API (Egress) por consulta de las cuentas anon y authenticated: respuesta + encabezados
  bytes_por_consulta           numeric not null check (bytes_por_consulta > 0 and bytes_por_consulta < 10000000),
  -- consultas registradas (Logs Ingest) por consulta
  bytes_registro_por_consulta  numeric not null check (bytes_registro_por_consulta > 0 and bytes_registro_por_consulta < 10000000),
  -- fotos servidas desde la copia rápida (Cached Egress) por cada lectura pública que trae direcciones de fotos
  bytes_cache_por_lectura_foto numeric not null check (bytes_cache_por_lectura_foto >= 0 and bytes_cache_por_lectura_foto < 1000000000),
  -- el respaldo nocturno viaja por el pooler: bytes por noche = este factor × el peso de los datos (tablas sin índices)
  factor_respaldo              numeric not null check (factor_respaldo >= 0 and factor_respaldo <= 10),
  -- el día del mes en que empieza el ciclo de facturación (Billing → «Upcoming Invoice»); null = no se sabe
  dia_ciclo                    int check (dia_ciclo between 1 and 31),
  nota                         text check (length(nota) <= 500)
);
revoke all on canopy.consumo_calibracion from public;
-- the starting values, from the research after the outage (D-071): 37 500 polled requests a day were 1.16 GB a month of
-- answer bodies and 2.80 GB with headers (2 489 bytes each); logs were estimated at 1.9-3.6 GB a month for about
-- 1.05 million requests (up to 3 400 bytes each); after version 2 a QR opening is estimated at 1-2 MB of photos
insert into canopy.consumo_calibracion (calibrada, bytes_por_consulta, bytes_registro_por_consulta, bytes_cache_por_lectura_foto,
                                        factor_respaldo, dia_ciclo, nota)
select false, 2500, 3400, 1000000, 1, null,
       'valores de partida del estudio del corte (D-071): sin calibrar; compárelos una semana con «Usage» (docs/ACTIVACION-AVISOS.md)'
 where not exists (select 1 from canopy.consumo_calibracion);

-- 2) las lecturas ----------------------------------------------------------------------------------------------------------------
create table if not exists canopy.consumo_lecturas (
  id              bigint generated always as identity primary key,
  medido_en       timestamptz not null default now(),
  estado          text not null check (estado in ('ok', 'fallida')),
  nivel           int check (nivel in (0, 50, 75, 90)),
  calibracion_id  bigint,
  datos           jsonb,          -- lo medido (tamaños, contadores, deltas): la base de la lectura siguiente
  resumen         jsonb not null  -- lo que devolvió consumo_tomar (y muestra la tarjeta de Inicio)
);
create index if not exists consumo_lecturas_medido_idx on canopy.consumo_lecturas (medido_en desc);
revoke all on canopy.consumo_lecturas from public;

-- 3) small helpers (internal: nobody may run them directly) --------------------------------------------------------------------
create or replace function canopy._consumo_nivel(p numeric)
returns int language sql immutable set search_path = pg_catalog, pg_temp as $$
  select case when p is null then null when p >= 90 then 90 when p >= 75 then 75 when p >= 50 then 50 else 0 end
$$;
-- a number the Spanish way: 1,2 · 1 234
create or replace function canopy._consumo_num(p numeric, p_dec int default 1)
returns text language sql immutable set search_path = pg_catalog, pg_temp as $$
  select case when p is null then '?' else
    replace(replace(replace(to_char(round(p, p_dec), case when p_dec > 0 then 'FM999,999,999,990.' || repeat('0', p_dec) else 'FM999,999,999,990' end),
                            ',', '~'), '.', ','), '~', ' ') end
$$;
create or replace function canopy._consumo_bytes(b numeric)
returns text language sql immutable set search_path = pg_catalog, canopy, pg_temp as $$
  select case when b is null then '?'
              when abs(b) >= 1e9 then canopy._consumo_num(b / 1e9, 2) || ' GB'
              when abs(b) >= 1e6 then canopy._consumo_num(b / 1e6, 1) || ' MB'
              else canopy._consumo_num(b / 1e3, 0) || ' KB' end
$$;
-- a reason written by someone else (the job): one line, no control characters, at most 200 characters
create or replace function canopy._consumo_texto(p text)
returns text language sql immutable set search_path = pg_catalog, pg_temp as $$
  select left(btrim(regexp_replace(coalesce(p, ''), '[[:cntrl:][:space:]]+', ' ', 'g')), 200)
$$;
-- the billing cycle that contains p_t, from the day of the month it starts on (a day the month lacks: its last day)
create or replace function canopy._consumo_ciclo(p_dia int, p_t timestamptz, out inicio timestamptz, out fin timestamptz)
language plpgsql immutable set search_path = pg_catalog, pg_temp as $$
declare d date := (p_t at time zone 'UTC')::date; m date := date_trunc('month', d)::date; c date;
begin
  if p_dia is null then return; end if;
  c := m + (least(p_dia, extract(day from (m + interval '1 month - 1 day'))::int) - 1);
  if c > d then
    m := (m - interval '1 month')::date;
    c := m + (least(p_dia, extract(day from (m + interval '1 month - 1 day'))::int) - 1);
  end if;
  inicio := c::timestamp at time zone 'UTC';
  m := (date_trunc('month', c) + interval '1 month')::date;
  fin := (m + (least(p_dia, extract(day from (m + interval '1 month - 1 day'))::int) - 1))::timestamp at time zone 'UTC';
end $$;
revoke all on function canopy._consumo_nivel(numeric), canopy._consumo_num(numeric, int), canopy._consumo_bytes(numeric),
                       canopy._consumo_texto(text), canopy._consumo_ciclo(int, timestamptz) from public;

-- 4) what the database can see of itself ------------------------------------------------------------------------------------------
-- Every part says «disponible» false and why when it cannot be read: never a 0 in its place.
-- Every catalog is named with its schema and pg_temp comes last in search_path: the reading account may create temporary
-- objects (every login may), and a temporary view called pg_database must never run inside this function.
create or replace function canopy._consumo_medir()
returns jsonb language plpgsql volatile security definer set search_path = pg_catalog, canopy, pg_temp as $$
declare
  j jsonb := jsonb_build_object('pg', current_setting('server_version_num')::int, 'medido_en', now());
  t bigint; nota text; esq text; arr jsonb;
  roles oid[] := array_remove(array[to_regrole('anon')::oid, to_regrole('authenticated')::oid], null);
  anon_oid oid := to_regrole('anon')::oid;
  db_oid oid := (select d.oid from pg_catalog.pg_database d where d.datname = pg_catalog.current_database());
  api bigint; fotos bigint; ocultas bigint; filas bigint; rutas jsonb; reset_at timestamptz; dealloc bigint; n_obj bigint; sin_tam bigint;
begin
  -- the database: as Supabase measures it, every database of the server (its documented query); else this one, said so
  begin
    select sum(pg_catalog.pg_database_size(d.datname))::bigint into t from pg_catalog.pg_database d;
    j := j || jsonb_build_object('base', jsonb_build_object('disponible', t is not null, 'bytes', t, 'alcance', 'todas las bases'));
  exception when others then
    nota := sqlerrm;
    begin
      j := j || jsonb_build_object('base', jsonb_build_object('disponible', true, 'bytes', pg_catalog.pg_database_size(db_oid), 'alcance',
                                                              'solo esta base (' || left(nota, 120) || ')'));
    exception when others then
      j := j || jsonb_build_object('base', jsonb_build_object('disponible', false, 'motivo', 'no se pudo medir la base: ' || left(sqlerrm, 160)));
    end;
  end;
  -- the data the nightly backup copies (tables without their indexes): the dump that travels through the pooler
  begin
    select coalesce(sum(pg_catalog.pg_table_size(c.oid)), 0)::bigint into t from pg_catalog.pg_class c
     where c.relkind in ('r', 'p', 'm')
       and c.relnamespace in (select n.oid from pg_catalog.pg_namespace n where n.nspname in ('public', 'canopy', 'acct'));
    j := j || jsonb_build_object('datos_bytes', t);
  exception when others then
    j := j || jsonb_build_object('datos_bytes', null);
  end;
  -- the files, by bucket (the size Storage wrote down for each one; nothing is downloaded). A file without its size (an
  -- interrupted upload, another format) is counted apart: the figure is then a minimum, said so; none with a size at all
  -- is an impossible answer, never 0 bytes
  begin
    select coalesce(jsonb_agg(jsonb_build_object('deposito', x.b, 'archivos', x.n, 'sin_tamano', x.sin, 'bytes', x.s) order by x.b), '[]'::jsonb),
           coalesce(sum(x.s), 0)::bigint, coalesce(sum(x.n), 0)::bigint, coalesce(sum(x.sin), 0)::bigint
      into arr, t, n_obj, sin_tam
      from (select o.bucket_id as b, count(*) as n,
                   count(*) filter (where not coalesce(o.metadata ->> 'size' ~ '^[0-9]{1,15}$', false)) as sin,
                   coalesce(sum(case when o.metadata ->> 'size' ~ '^[0-9]{1,15}$' then (o.metadata ->> 'size')::bigint end), 0) as s
              from storage.objects o group by o.bucket_id) x;
    if n_obj > 0 and sin_tam = n_obj then
      j := j || jsonb_build_object('archivos', jsonb_build_object('disponible', false, 'archivos', n_obj, 'sin_tamano', sin_tam,
                                   'motivo', 'ninguno de los ' || n_obj || ' archivos tiene su tamaño anotado en Storage: el tamaño no se puede medir'));
    else
      j := j || jsonb_build_object('archivos', jsonb_build_object('disponible', true, 'bytes', t, 'archivos', n_obj, 'sin_tamano', sin_tam,
                                                                  'depositos', arr));
    end if;
  exception when others then
    j := j || jsonb_build_object('archivos', jsonb_build_object('disponible', false,
                                 'motivo', case when sqlstate = '42501' then 'sin permiso para leer la lista de archivos'
                                                else 'no se pudo leer la lista de archivos: ' || left(sqlerrm, 160) end));
  end;
  -- the write-ahead log, for the disk (only some accounts may list it)
  begin
    select coalesce(sum(w.size), 0)::bigint into t from pg_catalog.pg_ls_waldir() w;
    j := j || jsonb_build_object('wal', jsonb_build_object('disponible', true, 'bytes', t));
  exception when others then
    j := j || jsonb_build_object('wal', jsonb_build_object('disponible', false, 'motivo', 'el registro de cambios (WAL) no se deja leer desde la base'));
  end;
  -- the requests: statements run by the API's two accounts (anon, authenticated), counted by pg_stat_statements
  select n.nspname into esq from pg_catalog.pg_extension e join pg_catalog.pg_namespace n on n.oid = e.extnamespace
   where e.extname = 'pg_stat_statements';
  if esq is null then
    j := j || jsonb_build_object('consultas', jsonb_build_object('disponible', false, 'motivo', 'falta la extensión pg_stat_statements'));
  elsif coalesce(current_setting('pg_stat_statements.track', true), 'top') = 'none' then
    j := j || jsonb_build_object('consultas', jsonb_build_object('disponible', false,
                                 'motivo', 'el conteo de consultas está apagado (pg_stat_statements.track = none)'));
  else
    begin
      execute format($q$select coalesce(sum(s.calls) filter (where s.userid = any ($1)), 0)::bigint,
                               coalesce(sum(s.calls) filter (where s.userid = $2 and s.query ilike '%%photo\_url%%'), 0)::bigint,
                               count(*) filter (where s.userid = any ($1) and s.query = '<insufficient privilege>'),
                               count(*) filter (where s.userid = any ($1))
                          from %I.pg_stat_statements s where s.dbid = $3$q$, esq)
        using roles, anon_oid, db_oid into api, fotos, ocultas, filas;
      execute format($q$select coalesce(jsonb_object_agg(x.ruta, x.c), '{}'::jsonb) from (
                          select coalesce(substring(s.query from '"public"\."([A-Za-z0-9_]+)"'), '(otra)') as ruta, sum(s.calls)::bigint as c
                            from %I.pg_stat_statements s
                           where s.dbid = $2 and s.userid = any ($1) and s.query <> '<insufficient privilege>'
                           group by 1 order by 2 desc limit 40) x$q$, esq)
        using roles, db_oid into rutas;
      begin
        execute format('select stats_reset, dealloc from %I.pg_stat_statements_info', esq) into reset_at, dealloc;
      exception when undefined_table or undefined_column or undefined_function then reset_at := null; dealloc := null;
      end;
      j := j || jsonb_build_object('consultas', jsonb_build_object(
        'disponible', true, 'api', api, 'filas', filas,
        -- the query text of other accounts is hidden without pg_read_all_stats: the photo reads cannot be told apart then
        'texto_visible', ocultas = 0,
        'lecturas_foto', case when ocultas = 0 then fotos end,
        'rutas', rutas, 'reinicio', reset_at, 'descartadas', dealloc,
        'track', coalesce(current_setting('pg_stat_statements.track', true), 'top')));
    exception
      when object_not_in_prerequisite_state then
        j := j || jsonb_build_object('consultas', jsonb_build_object('disponible', false,
                                     'motivo', 'la extensión pg_stat_statements no está cargada en el servidor'));
      when insufficient_privilege then
        j := j || jsonb_build_object('consultas', jsonb_build_object('disponible', false,
                                     'motivo', 'sin permiso para leer pg_stat_statements'));
      when others then
        j := j || jsonb_build_object('consultas', jsonb_build_object('disponible', false,
                                     'motivo', 'no se pudo leer pg_stat_statements: ' || left(sqlerrm, 160)));
    end;
  end if;
  return j;
end $$;
revoke all on function canopy._consumo_medir() from public;

-- 5) take a reading, estimate, record it, and say what to do --------------------------------------------------------------------
-- p_falla: the job could not read an answer (empty, null, impossible): it records that as a failed reading instead.
-- At most one reading every 20 minutes: a second call in that time answers the last reading again («repetida»), with its
-- colour (the job keeps a failed or warning reading red). Two exceptions: the job's p_falla right after a measured reading
-- (it rejects that answer), and a run after a FAILED reading (the owner fixed something and runs the job again by hand),
-- which measures again; at most 3 readings in 20 minutes, whatever happens.
-- The traffic quotas are projected at the worse of two rates: the last ~24 hours, and the worst whole day of the last 14
-- (docs/ACTIVACION-AVISOS.md); the reading also keeps «días de cupo» at the worst day and the sizes in 12 months, the two
-- figures the return to the free plan is decided on.
create or replace function canopy.consumo_tomar(p_falla text default null)
returns jsonb language plpgsql volatile security definer set search_path = pg_catalog, canopy, pg_temp as $$
declare
  cal canopy.consumo_calibracion; prev canopy.consumo_lecturas; r0 canopy.consumo_lecturas;
  m jsonb; c jsonb; pc jsonb; d jsonb := '{}'::jsonb;
  motivos text[] := '{}'; avisar text[] := '{}'; alerta text[] := '{}'; notas text[] := '{}'; lineas text[] := '{}'; tarjeta text[] := '{}';
  items jsonb := '[]'::jsonb; it jsonb; rutas jsonb := '[]'::jsonb;
  ahora timestamptz := now();
  epoca int := 1; reinicio boolean := false; recientes int;
  horas numeric; horas_w numeric; d_api numeric; d_fotos numeric; api_dia numeric; fotos_dia numeric;
  datos_bytes numeric; ciclo_ini timestamptz; ciclo_fin timestamptz;
  k text; nombre text; cupo numeric; ritmo numeric; ritmo_p numeric; base_ritmo text; usado numeric; peor numeric; pct numeric;
  dias numeric; niv int; v_cuenta boolean; v_avisa boolean; sin_correo text; prev_niv int; ventana_ok boolean; disp boolean;
  motivo text; cur numeric; old_b numeric; old_t timestamptz; crec numeric; nivel_max int := 0; parcial boolean; sin_tam bigint;
  estado text; mensaje text; res jsonb; nid bigint;
begin
  perform pg_catalog.set_config('lock_timeout', '5s', true);
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('canopy.consumo_tomar'));          -- one reading at a time
  select * into cal from canopy.consumo_calibracion order by anotada_en desc, id desc limit 1;
  select * into prev from canopy.consumo_lecturas order by medido_en desc, id desc limit 1;
  if prev.id is not null and prev.medido_en > ahora - interval '20 minutes' and (p_falla is null or prev.datos is null) then
    select count(*) into recientes from canopy.consumo_lecturas where medido_en > ahora - interval '20 minutes';
    if prev.estado <> 'fallida' or recientes >= 3 then
      return prev.resumen || jsonb_build_object('repetida', true);
    end if;
  end if;

  -- the job could not read the previous answer: record it as a failed reading, nothing measured
  if p_falla is not null then
    motivos := array['el trabajo de lectura no recibió una respuesta válida: ' || coalesce(nullif(canopy._consumo_texto(p_falla), ''), 'sin detalle')];
    res := jsonb_build_object('v', 1, 'medido_en', ahora, 'estado', 'fallida', 'nivel', null, 'calibrada', cal.calibrada,
                              'avisar', '[]'::jsonb, 'alerta', '[]'::jsonb, 'notas', '[]'::jsonb, 'motivos', to_jsonb(motivos),
                              'items', '[]'::jsonb, 'rutas', '[]'::jsonb, 'mensaje', 'FALLÓ la lectura de consumo: ' || motivos[1]);
    insert into canopy.consumo_lecturas (medido_en, estado, nivel, calibracion_id, datos, resumen)
      values (ahora, 'fallida', null, cal.id, null, res) returning id into nid;
    delete from canopy.consumo_lecturas where medido_en < ahora - interval '400 days';
    return res || jsonb_build_object('id', nid);
  end if;

  m := canopy._consumo_medir();
  c := m -> 'consultas';
  datos_bytes := (m ->> 'datos_bytes')::numeric;

  -- what makes this reading a failed one (the run turns red), each in plain words
  if not coalesce((m -> 'base' ->> 'disponible')::boolean, false) then motivos := motivos || (m -> 'base' ->> 'motivo');
  elsif coalesce((m -> 'base' ->> 'bytes')::numeric, 0) <= 0 then
    motivos := motivos || ('la base midió ' || coalesce(m -> 'base' ->> 'bytes', 'nada') || ' bytes: una lectura imposible');
  end if;
  if not coalesce((m -> 'archivos' ->> 'disponible')::boolean, false) then motivos := motivos || (m -> 'archivos' ->> 'motivo'); end if;
  if not coalesce((c ->> 'disponible')::boolean, false) then motivos := motivos || (c ->> 'motivo');
  elsif not coalesce((c ->> 'texto_visible')::boolean, false) then
    -- a permission problem: the photo reads (the quota of the November outage) cannot be counted
    motivos := motivos || 'sin permiso para ver el texto de las consultas de la API (la cuenta dueña de la función necesita pg_read_all_stats): las fotos desde la copia rápida (Cached Egress) no se pueden estimar'::text;
  end if;
  if prev.id is not null and prev.medido_en < ahora - interval '14 hours' then
    motivos := motivos || ('la lectura anterior tiene ' || floor(extract(epoch from ahora - prev.medido_en) / 3600)::int
                           || ' horas (debería tener unas 6): faltaron lecturas; revise «Lectura de consumo» en canopy-respaldos');
  end if;
  sin_tam := coalesce((m -> 'archivos' ->> 'sin_tamano')::bigint, 0);
  if coalesce((m -> 'archivos' ->> 'disponible')::boolean, false) and sin_tam > 0 then
    notas := notas || (sin_tam || ' archivo' || case when sin_tam = 1 then ' no tiene' else 's no tienen' end
                       || ' su tamaño anotado en Storage: la cifra de Archivos es un mínimo');
  end if;

  -- the counters: the same «época» while they only grow; a reset or a decrease starts a new one (and fails loud). Entries the
  -- server discarded (pg_stat_statements.max: the least used ones, usually not the café's) are only a note: the totals that
  -- still grow are a minimum
  select l.datos -> 'consultas', coalesce((l.datos ->> 'epoca')::int, 1) into pc, epoca
    from canopy.consumo_lecturas l where coalesce((l.datos -> 'consultas' ->> 'disponible')::boolean, false)
   order by l.medido_en desc, l.id desc limit 1;
  epoca := coalesce(epoca, 1);
  if coalesce((c ->> 'disponible')::boolean, false) and pc is not null then
    if (c ->> 'reinicio') is distinct from (pc ->> 'reinicio')
       or (c ->> 'api')::numeric < (pc ->> 'api')::numeric
       or (c ->> 'lecturas_foto')::numeric < (pc ->> 'lecturas_foto')::numeric then
      reinicio := true; epoca := epoca + 1;
      motivos := motivos || ('los contadores de consultas se reiniciaron o se recortaron (' ||
                 case when (c ->> 'reinicio') is distinct from (pc ->> 'reinicio') then 'reinicio de pg_stat_statements'
                      else 'el total bajó' end || '): el ritmo vuelve a medirse desde esta lectura');
    elsif coalesce((c ->> 'descartadas')::numeric, 0) > coalesce((pc ->> 'descartadas')::numeric, 0) then
      notas := notas || ('el servidor descartó entradas poco usadas de su conteo de consultas ' ||
                         ((c ->> 'descartadas')::numeric - coalesce((pc ->> 'descartadas')::numeric, 0)) ||
                         ' vez/veces desde la lectura anterior (pg_stat_statements.max): el tráfico estimado puede quedar algo corto');
    end if;
  end if;

  -- this reading's share since the previous one (for the cycle and the worst day), and the daily rate over ~24 h
  if coalesce((c ->> 'disponible')::boolean, false) and not reinicio and pc is not null then
    select l.medido_en into old_t from canopy.consumo_lecturas l
     where coalesce((l.datos -> 'consultas' ->> 'disponible')::boolean, false) order by l.medido_en desc, l.id desc limit 1;
    horas := extract(epoch from ahora - old_t) / 3600;
    d_api := (c ->> 'api')::numeric - (pc ->> 'api')::numeric;
    d_fotos := case when (c ->> 'lecturas_foto') is not null and (pc ->> 'lecturas_foto') is not null
                    then (c ->> 'lecturas_foto')::numeric - (pc ->> 'lecturas_foto')::numeric end;
    d := jsonb_build_object('horas', round(horas, 3),
                            'egreso', round(d_api * cal.bytes_por_consulta + cal.factor_respaldo * coalesce(datos_bytes, 0) * horas / 24),
                            'egreso_cache', case when d_fotos is not null then round(d_fotos * cal.bytes_cache_por_lectura_foto) end,
                            'registros', round(d_api * cal.bytes_registro_por_consulta));
    old_t := null;
    -- the window for the rate: the oldest reading of the same época between 27 and 5 hours ago (about a day: one reading every
    -- 6 hours, GitHub's delays included), else the previous one; never less than an hour (a run by hand right after another)
    select * into r0 from canopy.consumo_lecturas l
     where coalesce((l.datos -> 'consultas' ->> 'disponible')::boolean, false) and coalesce((l.datos ->> 'epoca')::int, 1) = epoca
       and l.medido_en between ahora - interval '27 hours' and ahora - interval '5 hours'
     order by l.medido_en, l.id limit 1;
    if r0.id is null then
      select * into r0 from canopy.consumo_lecturas l
       where coalesce((l.datos -> 'consultas' ->> 'disponible')::boolean, false) and coalesce((l.datos ->> 'epoca')::int, 1) = epoca
       order by l.medido_en desc, l.id desc limit 1;
    end if;
    horas_w := extract(epoch from ahora - r0.medido_en) / 3600;
    if horas_w >= 1 then
      api_dia := ((c ->> 'api')::numeric - (r0.datos -> 'consultas' ->> 'api')::numeric) * 24 / horas_w;
      fotos_dia := case when (c ->> 'lecturas_foto') is not null and (r0.datos -> 'consultas' ->> 'lecturas_foto') is not null
                        then ((c ->> 'lecturas_foto')::numeric - (r0.datos -> 'consultas' ->> 'lecturas_foto')::numeric) * 24 / horas_w end;
      if (c ->> 'api')::numeric = (r0.datos -> 'consultas' ->> 'api')::numeric and horas_w >= 12 then
        motivos := motivos || ('las consultas de la API no se movieron en ' || round(horas_w)::int ||
                               ' horas: el conteo está detenido, o el café, las TV y el vigía de caída estuvieron apagados');
      end if;
      -- which part of the café asked most in that window
      select coalesce(jsonb_agg(jsonb_build_object('ruta', x.ruta, 'por_dia', x.por_dia) order by x.por_dia desc, x.ruta), '[]'::jsonb)
        into rutas
        from (select e.key as ruta, round(((e.value)::numeric - coalesce((r0.datos -> 'consultas' -> 'rutas' ->> e.key)::numeric, 0)) * 24 / horas_w) as por_dia
                from jsonb_each_text(coalesce(c -> 'rutas', '{}'::jsonb)) e
               order by 2 desc limit 6) x where x.por_dia > 0;
    end if;
  end if;
  ventana_ok := coalesce(horas_w, 0) >= 20;

  if cal.dia_ciclo is not null then
    select x.inicio, x.fin into ciclo_ini, ciclo_fin from canopy._consumo_ciclo(cal.dia_ciclo, ahora) x;
  end if;

  -- each item against its Free-plan quota (decimal units: 1 GB = 1 000 000 000 bytes)
  foreach k in array array['egreso_cache', 'egreso', 'registros', 'base', 'archivos', 'disco'] loop
    nombre := case k when 'egreso_cache' then 'Fotos desde la copia rápida (Cached Egress)' when 'egreso' then 'Resto del tráfico (Egress)'
                     when 'registros' then 'Consultas registradas (Logs Ingest)' when 'base' then 'Base de datos (Database Size)'
                     when 'archivos' then 'Archivos (Storage Size)' else 'Disco (Disk)' end;
    cupo := case k when 'egreso_cache' then 5e9 when 'egreso' then 5e9 when 'registros' then 1e9 when 'base' then 500e6
                   when 'archivos' then 1e9 else 2e9 end;
    disp := true; motivo := null; ritmo := null; ritmo_p := null; base_ritmo := null; usado := null; peor := null; pct := null;
    dias := null; cur := null; crec := null; parcial := false;
    -- every quota counts, calibrated or not (an uncalibrated estimate says so; it is never silenced)
    v_cuenta := true;
    if k in ('egreso_cache', 'egreso', 'registros') then
      if not coalesce((c ->> 'disponible')::boolean, false) then disp := false; motivo := c ->> 'motivo';
      elsif reinicio then disp := false; motivo := 'los contadores se reiniciaron: el ritmo se mide de nuevo desde esta lectura';
      elsif api_dia is null and horas_w is not null then disp := false;
        motivo := 'la lectura anterior es de hace ' || round(horas_w * 60)::int || ' minutos: el ritmo se mide en la próxima lectura';
      elsif api_dia is null then disp := false; motivo := 'primera lectura: el ritmo se mide desde la próxima';
      elsif k = 'egreso_cache' and fotos_dia is null then disp := false;
        motivo := 'sin permiso para ver el texto de las consultas: las lecturas con fotos no se distinguen';
      end if;
      if disp then
        ritmo := case k when 'egreso_cache' then fotos_dia * cal.bytes_cache_por_lectura_foto
                        when 'egreso' then api_dia * cal.bytes_por_consulta + cal.factor_respaldo * coalesce(datos_bytes, 0)
                        else api_dia * cal.bytes_registro_por_consulta end;
        -- the worst whole day of the last 14 (Costa Rica's days; at least 18 hours of readings that day). Today is never one:
        -- it is not over, and the readings that end in it also carry hours of yesterday (a 6-hour share, or a long gap after
        -- the job stopped), so from noon on it reached 18 «hours» and counted as whole (integration review 2026-12-09)
        select max(x.s * 24 / nullif(x.h, 0)) into peor from (
          select sum((l.datos -> 'delta' ->> k)::numeric) as s, sum((l.datos -> 'delta' ->> 'horas')::numeric) as h
            from canopy.consumo_lecturas l
           where l.medido_en > ahora - interval '14 days' and (l.datos -> 'delta' ->> k) is not null
             and ((l.medido_en - interval '6 hours') at time zone 'UTC')::date < ((ahora - interval '6 hours') at time zone 'UTC')::date
           group by ((l.medido_en - interval '6 hours') at time zone 'UTC')::date) x
         where x.h >= 18;
        -- the projection uses the worse of today's rate and the worst day: one busy day keeps the warning for 14 days
        ritmo_p := greatest(ritmo, coalesce(peor, 0));
        base_ritmo := case when coalesce(peor, 0) > ritmo then 'peor' else 'hoy' end;
        if ciclo_ini is not null then
          select coalesce(sum((l.datos -> 'delta' ->> k)::numeric), 0), bool_or((l.datos -> 'delta' ->> k) is null)
            into usado, parcial
            from (select medido_en, datos from canopy.consumo_lecturas union all select ahora, jsonb_build_object('delta', d)) l
           where l.medido_en > ciclo_ini;
          parcial := coalesce(parcial, false) or not exists (select 1 from canopy.consumo_lecturas l where l.medido_en <= ciclo_ini + interval '7 hours');
          pct := (usado + ritmo_p * greatest(extract(epoch from ciclo_fin - ahora) / 86400, 0)) * 100 / cupo;
          -- readings missing in this cycle: what was used is unknown in part; never below the plain projection
          if parcial then pct := greatest(pct, ritmo_p * extract(epoch from ciclo_fin - ciclo_ini) / 86400 * 100 / cupo); end if;
          dias := case when ritmo_p > 0 then greatest(cupo - usado, 0) / ritmo_p end;
        else
          pct := ritmo_p * 31 * 100 / cupo;
          dias := case when ritmo_p > 0 then cupo / ritmo_p end;
        end if;
      end if;
    else
      cur := case k when 'base' then case when coalesce((m -> 'base' ->> 'disponible')::boolean, false) then (m -> 'base' ->> 'bytes')::numeric end
                    when 'archivos' then case when coalesce((m -> 'archivos' ->> 'disponible')::boolean, false) then (m -> 'archivos' ->> 'bytes')::numeric end
                    else case when coalesce((m -> 'wal' ->> 'disponible')::boolean, false) and coalesce((m -> 'base' ->> 'disponible')::boolean, false)
                              then (m -> 'base' ->> 'bytes')::numeric + (m -> 'wal' ->> 'bytes')::numeric end end;
      if cur is null then
        disp := false;
        motivo := case k when 'base' then coalesce(m -> 'base' ->> 'motivo', 'no se pudo medir')
                         when 'archivos' then m -> 'archivos' ->> 'motivo'
                         else coalesce(m -> 'wal' ->> 'motivo', 'no se pudo medir') end;
        v_cuenta := k <> 'disco';
      else
        -- growth per day against the newest reading at least 20 hours old (up to 8 days back)
        select l.medido_en, case k when 'base' then (l.datos -> 'base' ->> 'bytes')::numeric
                                   when 'archivos' then (l.datos -> 'archivos' ->> 'bytes')::numeric
                                   else (l.datos -> 'base' ->> 'bytes')::numeric + (l.datos -> 'wal' ->> 'bytes')::numeric end
          into old_t, old_b
          from canopy.consumo_lecturas l
         where l.medido_en between ahora - interval '8 days' and ahora - interval '20 hours'
           and case k when 'base' then (l.datos -> 'base' ->> 'bytes') is not null
                      when 'archivos' then (l.datos -> 'archivos' ->> 'bytes') is not null
                      else (l.datos -> 'wal' ->> 'bytes') is not null and (l.datos -> 'base' ->> 'bytes') is not null end
         order by l.medido_en desc, l.id desc limit 1;
        if old_t is not null then crec := (cur - old_b) / (extract(epoch from ahora - old_t) / 86400); end if;
        pct := cur * 100 / cupo;
        dias := case when crec > 0 then greatest(cupo - cur, 0) / crec end;
        old_t := null; old_b := null;
      end if;
    end if;
    -- the level from the percentage as it is shown (rounded to one decimal): 74,96 % is shown 75,0 % and is a 75
    niv := canopy._consumo_nivel(round(pct, 1));
    if pct is not null and pct < 0 then
      motivos := motivos || (nombre || ': un porcentaje negativo, una lectura imposible'); niv := null;
    end if;
    -- the run turns red at 75 and 90 % (once the level is reached, then once a day while it lasts). A traffic rate needs a day
    -- of readings, except at 90 % with at least 6 hours (said «ventana corta»). Any other item at 75/90 % is «alerta»: the
    -- card and the job's heading say so even when no e-mail goes out.
    v_avisa := false; sin_correo := null;
    if coalesce(niv, 0) >= 75 and v_cuenta and disp then
      alerta := alerta || k;
      if k in ('egreso_cache', 'egreso', 'registros') and not ventana_ok and not (niv >= 90 and coalesce(horas_w, 0) >= 6) then
        sin_correo := 'ventana_corta';
      else
        select max((x.value ->> 'nivel')::int) into prev_niv
          from canopy.consumo_lecturas l, jsonb_array_elements(coalesce(l.resumen -> 'items', '[]'::jsonb)) x
         where l.medido_en > ahora - interval '20 hours' and x.value ->> 'clave' = k and coalesce((x.value ->> 'avisa')::boolean, false);
        v_avisa := prev_niv is null or prev_niv < niv;
        if not v_avisa then sin_correo := 'ya_avisado'; end if;
        prev_niv := null;
      end if;
    end if;
    if v_avisa then avisar := avisar || k; end if;
    if v_cuenta and niv is not null then nivel_max := greatest(nivel_max, niv); end if;
    it := jsonb_build_object('clave', k, 'nombre', nombre, 'cupo', cupo, 'disponible', disp, 'motivo', motivo,
                             'tipo', case when k in ('egreso_cache', 'egreso', 'registros') then 'ritmo' else 'tamano' end,
                             'porcentaje', round(pct, 1), 'nivel', niv, 'dias', round(dias, 1), 'cuenta', v_cuenta, 'avisa', v_avisa,
                             'sin_correo', sin_correo,
                             'calibrada', case when k in ('egreso_cache', 'egreso', 'registros') then cal.calibrada else true end,
                             'ritmo_dia', round(ritmo), 'peor_dia', round(peor), 'base_ritmo', base_ritmo,
                             -- the return-to-Free figures (docs/ACTIVACION-AVISOS.md): days of quota at the worst day (45 or
                             -- more), and a size in 12 months (80 % or less)
                             'dias_cupo', case when coalesce(peor, ritmo) > 0 then round(cupo / coalesce(peor, ritmo), 1) end,
                             'dias_cupo_base', case when peor is not null then 'peor' when ritmo is not null then 'hoy' end,
                             'usado_ciclo', round(usado), 'ciclo_parcial', case when usado is not null then parcial end,
                             'bytes', round(cur), 'crecimiento_dia', round(crec),
                             'en_12_meses', case when cur is not null and crec is not null then round(cur + 365 * greatest(crec, 0)) end,
                             'porcentaje_12_meses', case when cur is not null and crec is not null then round((cur + 365 * greatest(crec, 0)) * 100 / cupo, 1) end,
                             'minimo', case when k = 'archivos' and disp and sin_tam > 0 then true end,
                             'sin_tamano', case when k = 'archivos' and disp and sin_tam > 0 then sin_tam end,
                             'ventana_horas', case when k in ('egreso_cache', 'egreso', 'registros') and disp then round(horas_w, 1) end,
                             'nota', case k when 'disco' then 'mínimo: la base y su registro de cambios; Supabase cuenta además otros archivos del servidor'
                                            when 'archivos' then case when disp and sin_tam > 0 then 'mínimo: ' || sin_tam || ' sin tamaño anotado' end
                                            when 'base' then case when m -> 'base' ->> 'alcance' <> 'todas las bases' then m -> 'base' ->> 'alcance' end end);
    items := items || it;
    -- the plain words, for the job's summary and its e-mail
    if disp and niv is not null and niv >= 50 then
      mensaje := case when v_avisa then 'AVISO ' || niv || ' %: '
                      when sin_correo = 'ya_avisado' then 'Sigue el AVISO ' || niv || ' % (ya se avisó en las últimas 20 horas: el correo no se repite hasta entonces): '
                      when sin_correo = 'ventana_corta' then 'Posible AVISO ' || niv || ' % (ventana corta de ' || canopy._consumo_num(horas_w, 0)
                                                              || ' h: se confirma con un día de lecturas): '
                      else '50 %: ' end || nombre ||
        case when k in ('egreso_cache', 'egreso', 'registros') then
               ' llegaría al ' || canopy._consumo_num(round(pct, 1)) || ' % del cupo gratuito (' || canopy._consumo_bytes(cupo) || ') ' ||
               case when ciclo_ini is not null then 'al cierre de este ciclo' else 'en un ciclo de 31 días' end ||
               case when base_ritmo = 'peor'
                    then ' al ritmo del peor día de los últimos 14 (' || canopy._consumo_bytes(peor) || ' por día; hoy ' || canopy._consumo_bytes(ritmo) || ')'
                    else ' al ritmo actual (' || canopy._consumo_bytes(ritmo) || ' por día)' end ||
               case when dias is not null and ciclo_ini is not null
                    then '; a este ritmo, lo que queda del cupo de este ciclo dura unos ' || canopy._consumo_num(dias, 0) || ' días'
                    when dias is not null
                    then '; a este ritmo, el cupo entero dura unos ' || canopy._consumo_num(dias, 0) || ' días (sin el día de inicio del ciclo no se sabe cuánto ya se usó)'
                    else '' end ||
               case when v_avisa and not ventana_ok then ' (estimación de una ventana corta de ' || canopy._consumo_num(horas_w, 0) || ' h)' else '' end
             else ' ocupa ' || canopy._consumo_bytes(cur) || ', el ' || canopy._consumo_num(round(pct, 1)) || ' % del cupo gratuito (' || canopy._consumo_bytes(cupo) || ')' ||
               case when dias is not null then '; al ritmo de crecimiento medido llega al cupo en unos ' || canopy._consumo_num(dias, 0) || ' días'
                    else '' end end ||
        case when k in ('egreso_cache', 'egreso', 'registros') and not cal.calibrada
             then ' (estimación sin calibrar: compárela con Supabase → Usage)' else '' end || '.';
      if niv >= 75 then lineas := lineas || mensaje; else tarjeta := tarjeta || mensaje; end if;
    end if;
  end loop;

  estado := case when cardinality(motivos) > 0 then 'fallida' else 'ok' end;
  mensaje := array_to_string(
    case when estado = 'fallida' then array['FALLÓ la lectura de consumo: ' || array_to_string(motivos, '; ') || '.'] else '{}'::text[] end
    || lineas
    || case when cardinality(tarjeta) > 0 then array['En la tarjeta de Inicio: ' || array_to_string(tarjeta, ' ')] else '{}'::text[] end
    || case when estado = 'ok' and cardinality(lineas) = 0 and cardinality(tarjeta) = 0
            then array['Bien: todo lo medido está por debajo del 50 % del plan gratuito' ||
                       case when exists (select 1 from jsonb_array_elements(items) x where not (x.value ->> 'disponible')::boolean)
                            then ' (algo no se pudo medir: vea la tarjeta)' else '' end || '.']
            else '{}'::text[] end
    || case when cardinality(notas) > 0 then array['Nota: ' || array_to_string(notas, '; ') || '.'] else '{}'::text[] end
    || case when not cal.calibrada then array['Las estimaciones de tráfico están sin calibrar (docs/ACTIVACION-AVISOS.md, paso 6).'] else '{}'::text[] end,
    E'\n');
  res := jsonb_build_object('v', 1, 'medido_en', ahora, 'estado', estado, 'nivel', nivel_max, 'calibrada', cal.calibrada,
                            'avisar', to_jsonb(avisar), 'alerta', to_jsonb(alerta), 'notas', to_jsonb(notas), 'motivos', to_jsonb(motivos),
                            'items', items, 'rutas', rutas,
                            'ciclo', case when ciclo_ini is not null then jsonb_build_object('inicio', ciclo_ini, 'fin', ciclo_fin) end,
                            'mensaje', mensaje);
  insert into canopy.consumo_lecturas (medido_en, estado, nivel, calibracion_id, datos, resumen)
    values (ahora, estado, nivel_max, cal.id, m || jsonb_build_object('epoca', epoca, 'delta', case when d = '{}'::jsonb then null else d end), res)
    returning id into nid;
  delete from canopy.consumo_lecturas where medido_en < ahora - interval '400 days';
  return res || jsonb_build_object('id', nid);
end $$;
revoke all on function canopy.consumo_tomar(text) from public;
-- the reading account (supabase/tools/consumo-cuenta.sql) may run this one function and nothing else
do $$ begin
  if to_regrole('canopy_consumo') is not null then
    grant usage on schema canopy to canopy_consumo;
    grant execute on function canopy.consumo_tomar(text) to canopy_consumo;
  end if;
end $$;

-- 6) the Home cards (owner only): the backup in two parts, and the last usage reading --------------------------------------------
create or replace function public.avisos_inicio()
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, canopy, public, pg_temp as $$
declare
  last_v canopy.backup_runs; last_ok canopy.backup_runs; last_any canopy.backup_runs; last_f canopy.backup_runs; lec canopy.consumo_lecturas;
  fails int; b jsonb; f jsonb; linea text; palabra text; ts timestamptz; nm text[]; motivo text; formato text; est text;
  horas numeric;
begin
  if not public.is_owner() then return jsonb_build_object('ok', false, 'error', 'not_owner'); end if;
  -- the last VERIFIED copy of the database (copied, restored in a throw-away database and compared), the last copy of any
  -- kind (a manual or computer run is not restore-tested), the last attempt, and the newest row with a «fotos:» line
  select * into last_v from canopy.backup_runs where status = 'ok' and restore_test = 'passed' order by finished_at desc, id desc limit 1;
  select * into last_ok from canopy.backup_runs where status = 'ok' order by finished_at desc, id desc limit 1;
  select * into last_any from canopy.backup_runs order by finished_at desc, id desc limit 1;
  select * into last_f from canopy.backup_runs where detail ~ '(^|\n)fotos: ' order by finished_at desc, id desc limit 1;
  select count(*) into fails from canopy.backup_runs where status = 'failed' and finished_at > now() - interval '7 days';
  formato := case when last_any.id is null then 'ninguno' when last_any.detail ~ '^base: ' or last_f.id is not null then 'dos-partes' else 'una-parte' end;

  -- the database part: its last VERIFIED copy decides, whatever the photos say (docs/RESPALDOS.md: green within 26 h,
  -- amber after 26 h, red after 50 h). A newer copy without the restore test is named, never counted as verified.
  b := jsonb_build_object(
    'estado', case when last_v.id is null or last_v.finished_at < now() - interval '50 hours' then 'rojo'
                   when last_v.finished_at < now() - interval '26 hours' then 'ambar'
                   else 'verde' end,
    'ultima_at', last_v.finished_at, 'prueba', last_v.restore_test,
    'linea', case when last_v.detail ~ '^base: ' then left(substring(last_v.detail from '^base: ([^\n]*)'), 300) end,
    'sin_prueba_at', case when last_ok.id is not null and (last_v.id is null or last_ok.finished_at > last_v.finished_at) then last_ok.finished_at end,
    'ultimo_intento_at', last_any.finished_at, 'ultimo_intento', last_any.status,
    'fallo', case when last_any.status = 'failed'
                  then left(coalesce(substring(last_any.detail from '^base: ([^\n]*)'), substring(last_any.detail from '^([^\n]*)')), 300) end,
    'fallos_7d', fails);

  -- the photo part: the newest row that carries a «fotos:» line (docs/RESPALDOS.md, «Cómo queda anotado»); a line whose
  -- copy is more than 36 hours old is «vieja» (no recent data), whatever it said
  if last_f.id is not null then
    linea := substring(last_f.detail from '(?:^|\n)(fotos: [^\n]*)');
    palabra := case when linea ~ '^fotos: completas ' then 'completas' when linea ~ '^fotos: incompletas ' then 'incompletas'
                    when linea ~ '^fotos: omitidas ' then 'omitidas' else 'sin-dato' end;
    ts := case when linea ~ ' · [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
               then substring(linea from ' · ([0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z)$')::timestamptz end;
    nm := regexp_match(linea, '^fotos: (?:completas|incompletas) \(([0-9]+) de ([0-9]+)');
    motivo := case palabra when 'incompletas' then substring(linea from '; faltan [0-9]+: ([^()]*)\)')
                           when 'omitidas' then substring(linea from '^fotos: omitidas \(([^()]*)\)')
                           when 'sin-dato' then substring(linea from '^fotos: sin dato \(([^()]*)\)') end;
    est := case when palabra = 'omitidas' then 'rojo'
                when palabra = 'completas' and ts > now() - interval '36 hours' then 'verde'
                else 'ambar' end;                     -- incomplete, no data, or an old copy: no recent complete copy
    f := jsonb_build_object('estado', est,
                            'palabra', case when palabra <> 'sin-dato' and (ts is null or ts <= now() - interval '36 hours') then 'vieja' else palabra end,
                            'fue', palabra, 'copiadas', nm[1]::int, 'total', nm[2]::int, 'motivo', left(motivo, 200), 'at', ts,
                            'anotada_at', last_f.finished_at, 'linea', left(linea, 400));
  elsif last_ok.id is not null then
    -- a row of the one-part backup (before 2026-12): «ok» meant the database and the photos together
    f := jsonb_build_object('estado', b ->> 'estado', 'palabra', 'misma-copia', 'at', coalesce(last_v.finished_at, last_ok.finished_at));
  else
    f := jsonb_build_object('estado', 'rojo', 'palabra', 'nunca');
  end if;

-- the last usage reading (version 4): an old one is said so
  select * into lec from canopy.consumo_lecturas order by medido_en desc, id desc limit 1;
  horas := extract(epoch from now() - lec.medido_en) / 3600;
  return jsonb_build_object('ok', true,
    'respaldo', jsonb_build_object('formato', formato, 'base', b, 'fotos', f,
                                   'salud', case when 'rojo' in (b ->> 'estado', f ->> 'estado') then 'rojo'
                                                 when 'ambar' in (b ->> 'estado', f ->> 'estado') then 'ambar' else 'verde' end),
    'consumo', case when lec.id is null then jsonb_build_object('lecturas', 0)
                    else jsonb_build_object('lecturas', (select count(*) from canopy.consumo_lecturas), 'horas', round(horas, 1),
                                            'vieja', horas > 14, 'resumen', lec.resumen) end);
end $$;
revoke all on function public.avisos_inicio() from public, anon;
grant execute on function public.avisos_inicio() to authenticated;

-- 7) the TVs ask «¿cambió algo?» (public key): a short stamp of exactly what each page reads, and the server's time -------------
-- p_pagina: 'menu' = Screen A (pantalla-menu.html: the menu as it reads it, and pantalla_datos for its TV);
-- 'promos' = Screen B (pantalla-promos.html: pantalla_datos for its TV); 'tablero' = the old board (tv.html: its settings,
-- its combined slides and the menu as it reads it). Always the same keys; a stamp is null when the page does not read it
-- (or the page is unknown): the page then reads that part as before. Unchanged stamps cost a few bytes instead of the lists.
-- Each stamp also carries the row versions (xmin) of the rows the page reads: a change and its undo made while a TV
-- downloads («A, B, A») still move the stamp, so the TV never keeps the in-between value as confirmed (review of
-- 2026-12-09). An edit of a column the page does not show moves it too: one more download, never a stale screen.
create or replace function public.pantalla_sello(p_tv text default null, p_pagina text default 'menu')
returns jsonb language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
declare pg text := coalesce(p_pagina, ''); sm text; sd text; xs text; lee boolean;
begin
  if pg = 'menu' then
    select md5(coalesce(jsonb_agg(jsonb_build_array(c.id, c.xmin::text, c.name, c.sort,
             (select coalesce(jsonb_agg(jsonb_build_array(i.id, i.xmin::text, i.name, i.price_crc, i.available, i.sort, to_jsonb(i) -> 'name_es')
                                        order by i.id), '[]'::jsonb)
                from public.menu_items i where i.category_id = c.id)) order by c.sort, c.id), '[]'::jsonb)::text)
      into sm from public.menu_categories c;
  elsif pg = 'tablero' then
    select md5(coalesce(jsonb_agg(jsonb_build_array(c.xmin::text, c.name, c.sort,
             (select coalesce(jsonb_agg(jsonb_build_array(i.id, i.xmin::text, i.name, i.description, i.price_crc, i.photo_url, i.available,
                                                          to_jsonb(i) -> 'featured', i.sort) order by i.id), '[]'::jsonb)
                from public.menu_items i where i.category_id = c.id)) order by c.sort, c.id), '[]'::jsonb)::text)
      into sm from public.menu_categories c;
    select md5(coalesce((select to_jsonb(s) || jsonb_build_object('xmin', s.xmin::text) from public.board_settings s where s.id = 1), 'null'::jsonb)::text || '|' ||
               coalesce((select jsonb_agg(to_jsonb(g) || jsonb_build_object('xmin', g.xmin::text) order by g.sort, g.id)
                           from public.board_group_slides g where g.active), '[]'::jsonb)::text)
      into sd;
  end if;
  -- exactly the answer the page reads (the same TV name, as the page sends it), without its clock; and the row versions of
  -- what that answer is built from: this TV's row and, when it shows promotions, the slides pantalla_datos picks (the same
  -- conditions) and the menu their products come from
  if pg in ('menu', 'promos') and coalesce(p_tv, '') <> '' and length(p_tv) <= 64 then
    select t.xmin::text, (t.active and (t.kind = 'promos' or (t.kind = 'menu' and t.promo_mode = 'intercalar'))) into xs, lee
      from public.screens t where t.id = p_tv;
    sd := md5((public.pantalla_datos(p_tv) - 'now')::text || '|' || coalesce(xs, '') ||
              case when coalesce(lee, false) then '|' ||
                coalesce((select string_agg(d.xmin::text, ',' order by d.id) from public.screen_slides d
                           where d.status = 'activa' and (d.screen_ids is null or p_tv = any (d.screen_ids))
                             and d.ends_at > now() and d.starts_at < now() + interval '1 day'), '') || '|' ||
                coalesce((select string_agg(i.xmin::text, ',' order by i.id) from public.menu_items i), '') || '|' ||
                coalesce((select string_agg(c.xmin::text, ',' order by c.id) from public.menu_categories c), '')
              else '' end);
  end if;
  return jsonb_build_object('v', 1, 'now', now(), 'menu', sm, 'datos', sd);
end $$;
revoke all on function public.pantalla_sello(text, text) from public;
grant execute on function public.pantalla_sello(text, text) to anon, authenticated;

select canopy.migration_end(44, 'avisos_consumo');
notify pgrst, 'reload schema';
