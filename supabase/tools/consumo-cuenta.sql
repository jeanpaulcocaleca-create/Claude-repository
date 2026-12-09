-- =====================================================================================================
-- Canopy OS · CUENTA DE LECTURA DE CONSUMO "canopy_consumo" (docs/ACTIVACION-AVISOS.md, paso 3)
-- Supabase → SQL Editor → New query (pestaña nueva y vacía) → pegar TODO → Run, SIN nada seleccionado.
-- Requiere la migración 0044. Es una sola ejecución: crea (o revisa) la cuenta, genera su contraseña y la muestra.
--
-- Qué hace: crea la cuenta canopy_consumo, que solo sirve para que el trabajo «Lectura de consumo» de su repositorio
--   privado canopy-respaldos tome una lectura cada 6 horas. Puede hacer UNA sola cosa: ejecutar la función
--   canopy.consumo_tomar() de la migración 0044 (mide tamaños y conteos, estima y anota la lectura). No puede leer ni
--   cambiar ninguna tabla del café (ventas, personal, inventario, contabilidad, fotos, respaldos, las mismas lecturas),
--   ni las cuentas de acceso, ni ejecutar ninguna otra función con permisos del dueño. A lo sumo 2 conexiones a la vez
--   y 60 segundos por consulta.
--   La contraseña la genera la base (64 caracteres hexadecimales: cifras 0-9 y letras a-f, de dos UUID aleatorios).
-- Antes de terminar se revisa a sí misma: si la cuenta pudiera leer o escribir una tabla del café o de las cuentas de
--   acceso, crear algo, pertenecer a otro rol o ejecutar otra función con permisos de su dueño, se detiene con un
--   ERROR que empieza con "NO SE CAMBIÓ NADA" y nombra el problema (por ejemplo una función que toda cuenta puede
--   ejecutar: ejecute antes supabase/tools/backup-account.sql, que lo corrige para los disparadores, y luego este
--   archivo otra vez). Copie ese mensaje en el chat; no cambie ningún ajuste.
--   También se detiene si la función de la lectura no está protegida contra los objetos temporales de la cuenta (toda
--   cuenta puede crear tablas y vistas temporales; la versión corregida de la 0044 las pone al final de su búsqueda).
-- También se niega, SIN cambiar nada, si esta base anotaría la contraseña (pg_stat_statements.track = all, pgaudit
--   con all o role, mensajes de depuración) o si entrega cada contraseña nueva a una función de revisión (pg_tle).
-- Resultado esperado: UNA fila con dos celdas: "estado" que empieza con "lista" y "contrasena" (64 caracteres).
--   Copie la contraseña desde la celda y úsela en el secreto CONSUMO_DB_URL de canopy-respaldos
--   (docs/ACTIVACION-AVISOS.md, paso 3): la dirección empieza con postgresql://canopy_consumo. (con punto) y lleva esta
--   contraseña en lugar de [YOUR-PASSWORD]. Nadie más necesita verla: no la pegue en el chat, en un correo ni en un
--   archivo. Después copie cualquier otro texto para sacarla del portapapeles y cierre la pestaña.
--   * Si una celda dice "REVISAR": el pegado no corrió como una sola ejecución; ejecútelo otra vez, completo.
--   * Se puede ejecutar cuantas veces haga falta: cada vez revisa la cuenta y le pone una contraseña nueva (la anterior
--     deja de servir; en el pooler de Supabase, hasta un día después). Actualice el secreto.
-- Dónde NO queda la contraseña: no está en el texto de esta consulta, ni en el registro del servidor ni en las
--   estadísticas de consultas con los ajustes de Supabase (por eso se niega cuando un ajuste sí la anotaría); si
--   falla, el mensaje de error no la lleva.
-- Quitar la cuenta: supabase/tools/consumo-cuenta-quitar.sql.
-- =====================================================================================================
-- The result row reads these transaction settings (the SQL Editor runs the paste as one transaction; under psql -f the
-- row says REVISAR, as backup-password.sql does).
do $$
declare
  tomar_fn    regprocedure := to_regprocedure('canopy.consumo_tomar(text)');
  this_db     oid := (select oid from pg_database where datname = current_database());
  write_privs text := 'INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER'
                      || case when current_setting('server_version_num')::int >= 170000 then ', MAINTAIN' else '' end;
  -- the schemas with data or logins: none of their tables, views or sequences may be read
  data_schemas text[] := array['public', 'canopy', 'acct', 'auth', 'storage', 'vault', 'realtime', '_realtime', 'supabase_functions',
                               'supabase_migrations', 'net', 'cron', 'pgsodium', 'pgsodium_masks', 'graphql', 'graphql_public', 'pgbouncer'];
  rid         oid;
  rattr       record;
  probs       text[] := '{}';
  clave       text;
  revisiones  int := 0;
begin
  perform set_config('lock_timeout', '5s', true);   -- never queue the tills behind a lock
  -- 0. refusals before anything changes
  if tomar_fn is null then
    raise exception 'NO SE CAMBIÓ NADA: falta la migración 0044 (la función canopy.consumo_tomar no existe). Aplíquela primero (docs/ACTIVACION-AVISOS.md). Copie este mensaje en el chat.';
  end if;
  if current_setting('pg_stat_statements.track', true) = 'all'
     or coalesce(current_setting('pgaudit.log', true), 'none') ~* '(^|[ ,])(all|role)([ ,]|$)'
     or current_setting('log_min_messages') ~* '^debug' then
    raise exception 'NO SE CAMBIÓ NADA: esta base anotaría la contraseña (pg_stat_statements.track = %, pgaudit.log = %, log_min_messages = %). Copie este mensaje en el chat.',
      current_setting('pg_stat_statements.track', true), coalesce(current_setting('pgaudit.log', true), 'none'), current_setting('log_min_messages');
  end if;
  if coalesce(current_setting('pgtle.enable_password_check', true), 'off') in ('on', 'true', 'yes', '1', 'require')
     and to_regclass('pgtle.feature_info') is not null then
    begin
      select count(*) into revisiones from pgtle.feature_info where feature::text = 'passcheck';
    exception when others then revisiones := 0;
    end;
    if revisiones > 0 then
      raise exception 'NO SE CAMBIÓ NADA: esta base entrega cada contraseña nueva a % función(es) de revisión (pg_tle passcheck). Copie este mensaje en el chat.', revisiones;
    end if;
  end if;

  -- 1. the account: no login yet (step 5), no inheritance, nothing else
  if not exists (select 1 from pg_roles where rolname = 'canopy_consumo') then
    create role canopy_consumo nologin noinherit;
  end if;
  rid := (select oid from pg_roles where rolname = 'canopy_consumo');
  -- 2. its one right: take a reading
  grant usage on schema canopy to canopy_consumo;
  execute format('grant execute on function %s to canopy_consumo', tomar_fn);
  -- 3. limits: two connections at a time (a stolen key cannot take the café's connections), one minute per statement
  alter role canopy_consumo connection limit 2;
  alter role canopy_consumo set statement_timeout = '60s';
  alter role canopy_consumo set idle_in_transaction_session_timeout = '60s';

  -- 4. SELF-CHECK. Any problem stops everything: the paste is rolled back and nothing above remains.
  select * into rattr from pg_roles where oid = rid;
  probs := probs || array_remove(array[
             case when rattr.rolsuper then 'es superusuario' end,
             case when rattr.rolcreaterole then 'puede crear cuentas' end,
             case when rattr.rolcreatedb then 'puede crear bases' end,
             case when rattr.rolreplication then 'puede replicar la base' end,
             case when rattr.rolbypassrls then 'ignora las reglas de filas' end], null);
  probs := probs || array(select format('pertenece al rol %s (heredaría sus permisos)', roleid::regrole)
                            from pg_auth_members where member = rid order by 1);
  probs := probs || array(select format('es dueña de %s', pg_describe_object(classid, objid, objsubid))
                            from pg_shdepend where refclassid = 'pg_authid'::regclass and refobjid = rid and deptype = 'o'
                             and dbid in (0, this_db) order by 1);
  if has_database_privilege(rid, this_db, 'CREATE') then probs := probs || 'puede crear esquemas en la base'::text; end if;
  probs := probs || array(select format('puede crear objetos en el esquema %s', nspname) from pg_namespace n
                           where nspname !~ '^pg_(toast_)?temp_' and has_schema_privilege(rid, n.oid, 'CREATE') order by 1);
  probs := probs || array(select format('puede escribir en %s', c.oid::regclass) from pg_class c
                           where c.relkind in ('r', 'p', 'v', 'm', 'f') and c.oid <> 'pg_catalog.pg_settings'::regclass
                             and c.relnamespace not in (select oid from pg_namespace where nspname ~ '^pg_(toast_)?temp_')
                             and (has_table_privilege(rid, c.oid, write_privs) or has_any_column_privilege(rid, c.oid, 'INSERT, UPDATE, REFERENCES'))
                           order by 1);
  probs := probs || array(select format('puede leer %s', c.oid::regclass) from pg_class c join pg_namespace n on n.oid = c.relnamespace
                           where n.nspname = any (data_schemas) and c.relkind in ('r', 'p', 'v', 'm', 'f', 'S')
                             and (case when c.relkind = 'S' then has_sequence_privilege(rid, c.oid, 'SELECT, USAGE, UPDATE')
                                       else has_table_privilege(rid, c.oid, 'SELECT') or has_any_column_privilege(rid, c.oid, 'SELECT') end)
                           order by 1);
  -- an owner-rights function it can run, other than consumo_tomar (by name, or through an aggregate, an operator, a cast
  -- or a view it can read); trigger functions count (any login can attach one to a temporary table of its own)
  probs := probs || array(select format('puede ejecutar %s con los permisos de su dueño', p.oid::regprocedure) from pg_proc p
                           where p.prosecdef and p.prokind in ('f', 'p') and p.prorettype <> 'event_trigger'::regtype
                             and p.oid <> tomar_fn
                             and has_schema_privilege(rid, p.pronamespace, 'USAGE') and has_function_privilege(rid, p.oid, 'EXECUTE')
                           order by 1);
  probs := probs || array(select distinct format('puede ejecutar %s con los permisos de su dueño (a través de %s)', f.oid::regprocedure, x.via)
                            from (select format('la función de agregado %s', a.aggfnoid::regprocedure) as via, c.fn, false as needs_execute
                                    from pg_aggregate a join pg_proc ap on ap.oid = a.aggfnoid
                                    cross join lateral unnest(array[a.aggtransfn, a.aggfinalfn, a.aggcombinefn, a.aggserialfn, a.aggdeserialfn,
                                                                    a.aggmtransfn, a.aggminvtransfn, a.aggmfinalfn]::oid[]) as c(fn)
                                   where has_schema_privilege(rid, ap.pronamespace, 'USAGE') and has_function_privilege(rid, ap.oid, 'EXECUTE')
                                  union all
                                  select format('el operador %s', o.oid::regoperator), c.fn, c.fn = o.oprcode from pg_operator o
                                    cross join lateral unnest(array[o.oprcode, o.oprrest, o.oprjoin]::oid[]) as c(fn)
                                   where has_schema_privilege(rid, o.oprnamespace, 'USAGE')
                                  union all
                                  select format('la conversión %s -> %s', c.castsource::regtype, c.casttarget::regtype), c.castfunc, true
                                    from pg_cast c where c.castfunc <> 0
                                  union all
                                  select format('la vista %s', v.oid::regclass), d.refobjid, true
                                    from pg_class v join pg_rewrite w on w.ev_class = v.oid
                                    join pg_depend d on d.classid = 'pg_rewrite'::regclass and d.objid = w.oid and d.refclassid = 'pg_proc'::regclass
                                   where v.relkind = 'v' and has_schema_privilege(rid, v.relnamespace, 'USAGE') and has_table_privilege(rid, v.oid, 'SELECT')) x
                            join pg_proc f on f.oid = x.fn
                           where f.prosecdef and f.oid <> tomar_fn
                             and (not x.needs_execute or has_function_privilege(rid, f.oid, 'EXECUTE'))
                           order by 1);
  -- the function it runs, and every helper that runs inside it with the owner's rights, must name pg_temp LAST in its
  -- search_path: otherwise PostgreSQL looks FIRST among the account's own temporary objects (every login may create
  -- them) for tables and types, and a temporary view named like a catalog would run with the owner's rights
  probs := probs || array(select format('%s no pone pg_temp al final de su search_path (falta la versión corregida de la migración 0044)', p.oid::regprocedure)
                            from pg_proc p
                           where p.pronamespace = 'canopy'::regnamespace and (p.oid = tomar_fn or p.proname like '\_consumo%')
                             and not exists (select 1 from unnest(coalesce(p.proconfig, '{}'::text[])) cfg where cfg ~ '^search_path=.*, pg_temp$')
                           order by 1);
  if not has_function_privilege(rid, tomar_fn, 'EXECUTE') or not has_schema_privilege(rid, 'canopy', 'USAGE') then
    probs := probs || 'no puede ejecutar canopy.consumo_tomar'::text;
  end if;
  if cardinality(probs) > 0 then
    raise exception 'NO SE CAMBIÓ NADA: la cuenta canopy_consumo podría hacer más de lo debido: %. Copie este mensaje en el chat.',
      array_to_string(probs, '; ');
  end if;

  -- 5. the password: generated by the database, stored as SCRAM (what the pooler needs), never written to a log; a
  --    failure is raised again WITHOUT the inner statement (PostgreSQL would print it, password included, as CONTEXT)
  perform set_config('password_encryption', 'scram-sha-256', true);
  perform set_config(s, 'off', true) from unnest(array['debug_print_parse', 'debug_print_rewritten', 'debug_print_plan']) as s;
  perform set_config('lock_timeout', least(900, greatest(1, (extract(epoch from current_setting('deadlock_timeout')::interval) * 1000)::int - 100))::text || 'ms', true);
  clave := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  begin
    execute format('alter role canopy_consumo with login password %L', clave);
  exception when others then
    raise exception 'NO SE CAMBIÓ NADA: no se pudo poner la contraseña a canopy_consumo (% %). Copie este mensaje en el chat.',
      sqlstate, replace(sqlerrm, clave, '<contraseña>');
  end;
  perform set_config('canopy.consumo_clave', clave, true);
  perform set_config('canopy.consumo_cuenta', 'si', true);
end $$;
select case when current_setting('canopy.consumo_cuenta', true) = 'si'
            then 'lista: la cuenta canopy_consumo solo puede tomar la lectura de consumo (canopy.consumo_tomar); use la contraseña en el secreto CONSUMO_DB_URL'
            else 'REVISAR: el pegado no corrió como una sola ejecución; repítalo completo, sin seleccionar' end as estado,
       coalesce(nullif(current_setting('canopy.consumo_clave', true), ''),
                'REVISAR: la contraseña no llegó a esta fila; repita el pegado completo, en una sola ejecución') as contrasena;
