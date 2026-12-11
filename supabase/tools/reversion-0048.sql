-- =====================================================================================================
-- Canopy OS · REVERSIÓN DE LA MIGRACIÓN 0048 (sitio público separado, parte 2: el contrato)
-- Supabase → SQL Editor → New query → pegar TODO → Run. Es una sola transacción: si algo falla, no cambia nada.
-- Úsela si, con el contrato aplicado, una página pública o una TV no puede leer lo que necesita (por ejemplo una TV que
-- no se pudo recargar), así lo decide el dueño. No hace falta publicar nada antes ni después.
--
-- Qué hace: devuelve EXACTAMENTE lo que la 0048 anotó al aplicarse (canopy.sitio_contrato_antes):
--   * el permiso de leer (SELECT) a quien no inició sesión (anon) en cada tabla anotada que todavía exista;
--   * el mismo permiso en las tablas nuevas de public (privilegios por defecto del rol postgres), si lo tenía;
--   * cada regla de Storage anotada («menu photos read», o la que dejaba listar las fotos con otro nombre) otra vez
--     con los roles anotados (anon y authenticated, o public: listar el depósito de fotos sin sesión);
--   * quita la nota canopy.sitio_contrato_antes y la 0048 del registro de migraciones.
-- Qué NO hace: no toca ningún registro ni las funciones de la 0047 (las páginas siguen leyendo la copia publicada).
-- Se niega si la 0048 no está aplicada, si falta su nota, o si hay una migración posterior aplicada (revierta esa primero).
-- Después: release-check.sql dice migrations_missing vacía (el contrato no cuenta en la serie) y anon_reads_tables otra
-- vez con las seis tablas.
-- =====================================================================================================
do $$
begin
  if not exists (select 1 from canopy.migrations where version = 48) then
    raise exception 'La migración 0048 no está aplicada: no hay nada que revertir. No se cambió nada.';
  end if;
  if exists (select 1 from canopy.migrations where version > 48) then
    raise exception 'Hay una migración posterior a la 0048 aplicada (%): revierta esa primero. No se cambió nada.',
      (select string_agg(version::text, ', ' order by version) from canopy.migrations where version > 48);
  end if;
  if to_regclass('canopy.sitio_contrato_antes') is null then
    raise exception 'Falta la nota de la 0048 (canopy.sitio_contrato_antes): no se sabe qué devolver. No se cambió nada.';
  end if;
end $$;
set local lock_timeout = '8s';

do $devolver$
declare r record;
begin
  for r in select substr(cosa, 7) as t from canopy.sitio_contrato_antes where cosa like 'tabla:%' order by 1 loop
    if to_regclass(format('public.%I', r.t)) is not null then
      execute format('grant select on table public.%I to anon', r.t);
    end if;
  end loop;
  if exists (select 1 from canopy.sitio_contrato_antes where cosa = 'defecto:postgres') then
    alter default privileges for role postgres in schema public grant select on tables to anon;
  end if;
  for r in select substr(a.cosa, 7) as regla, a.valor from canopy.sitio_contrato_antes a where a.cosa like 'regla:%' order by 1 loop
    if exists (select 1 from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname = r.regla) then
      execute format('alter policy %I on storage.objects to %s', r.regla,
                     (select string_agg(case when x = 'public' then 'public' else quote_ident(x) end, ', ' order by x)
                        from jsonb_array_elements_text(r.valor) x));
    end if;
  end loop;
end $devolver$;

drop table canopy.sitio_contrato_antes;
delete from canopy.migrations where version = 48;
notify pgrst, 'reload schema';

select 'listo: la 0048 se quitó; lo que no iniciaba sesión vuelve a leer lo mismo que antes del contrato' as resultado;
