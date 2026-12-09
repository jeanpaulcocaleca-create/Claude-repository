-- =====================================================================================================
-- Canopy OS · QUITAR LA CUENTA DE LECTURA DE CONSUMO "canopy_consumo" (reversión de supabase/tools/consumo-cuenta.sql)
-- Supabase → SQL Editor → New query → pegar TODO → Run. Es una sola transacción.
--
-- Qué hace, en este orden: la cuenta ya no puede entrar (sin contraseña, NOLOGIN); cierra sus conexiones abiertas; le
--   quita lo que tenía (el uso del esquema canopy y la función canopy.consumo_tomar, y cualquier otro permiso en esta
--   base); la borra. Muestra UNA fila: "listo: …" o "REVISAR: …" con lo que faltó (copie la fila en el chat).
-- Qué NO hace: no borra las lecturas de consumo ni las calibraciones, ni la función, ni nada del café.
-- Orden: 1) GitHub → canopy-respaldos → Actions: desactive «Lectura de consumo» (Disable workflow); 2) pegue esto;
--   3) borre el secreto CONSUMO_DB_URL (ya no sirve). Para volver a tenerla: supabase/tools/consumo-cuenta.sql.
-- =====================================================================================================
set canopy.quitar_consumo = '';
do $$
declare
  rid     oid := (select oid from pg_roles where rolname = 'canopy_consumo');
  r       record;
  stmt    text;
  notes   text[] := '{}';
  revoked int := 0;
  closed  int := 0;
begin
  if rid is null then
    perform set_config('canopy.quitar_consumo', 'no existía', false);
    return;
  end if;
  perform set_config('lock_timeout', '5s', true);
  perform set_config('statement_timeout', '60s', true);
  begin
    alter role canopy_consumo nologin password null;
  exception when others then notes := notes || ('no se pudo bloquear la entrada: ' || sqlerrm);
  end;
  for r in select pid from pg_stat_activity where usesysid = rid and pid <> pg_backend_pid() loop
    begin
      if pg_terminate_backend(r.pid, 3000) then closed := closed + 1; end if;
    exception when others then notes := notes || format('conexión %s sin cerrar: %s', r.pid, sqlerrm);
    end;
  end loop;
  for r in select am.roleid::regrole::text as granted, am.grantor::regrole::text as grantor from pg_auth_members am where am.member = rid loop
    begin
      execute format('revoke %s from canopy_consumo granted by %s', r.granted, r.grantor);
      revoked := revoked + 1;
    exception when others then notes := notes || format('no se pudo quitar %s: %s', r.granted, sqlerrm);
    end;
  end loop;
  for r in select d.classid, d.objid from pg_shdepend d
            where d.refclassid = 'pg_authid'::regclass and d.refobjid = rid and d.deptype = 'a'
              and d.dbid in (0, (select oid from pg_database where datname = current_database()))
            order by d.classid, d.objid loop
    stmt := case r.classid
              when 'pg_class'::regclass then format('revoke all on %s %s from canopy_consumo',
                                                    case (select relkind from pg_class where oid = r.objid) when 'S' then 'sequence' else 'table' end,
                                                    r.objid::regclass)
              when 'pg_namespace'::regclass then format('revoke all on schema %s from canopy_consumo', r.objid::regnamespace)
              when 'pg_proc'::regclass then format('revoke all on routine %s from canopy_consumo', r.objid::regprocedure)
              when 'pg_database'::regclass then format('revoke all on database %I from canopy_consumo', (select datname from pg_database where oid = r.objid))
            end;
    if stmt is null then notes := notes || format('permiso sin quitar: %s %s', r.classid::regclass, r.objid); continue; end if;
    begin
      execute stmt;
      revoked := revoked + 1;
    exception when others then notes := notes || format('%s: %s', stmt, sqlerrm);
    end;
  end loop;
  begin
    drop role canopy_consumo;
  exception when others then notes := notes || ('la cuenta NO se borró: ' || sqlerrm);
  end;
  perform set_config('canopy.quitar_consumo', format('permisos quitados: %s; conexiones cerradas: %s', revoked, closed)
                     || case when cardinality(notes) > 0 then '; AVISOS: ' || array_to_string(notes, ' | ') else '' end, false);
end $$;
select case when current_setting('canopy.quitar_consumo', true) = 'no existía' then 'listo: la cuenta canopy_consumo no existía'
            when not exists (select 1 from pg_roles where rolname = 'canopy_consumo') and current_setting('canopy.quitar_consumo', true) !~ 'AVISOS'
            then 'listo: la cuenta canopy_consumo ya no existe (' || current_setting('canopy.quitar_consumo', true) || ')'
            else 'REVISAR: ' || current_setting('canopy.quitar_consumo', true) end as quitar_cuenta_de_consumo;
