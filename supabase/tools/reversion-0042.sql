-- =====================================================================================================
-- Canopy OS · REVERSIÓN DE LA MIGRACIÓN 0042 (tope de peso y tipos de archivo del depósito de fotos del menú)
-- Supabase → SQL Editor → New query → pegar TODO → Run. Es una sola transacción: si algo falla, no cambia nada.
-- Úsela si el tope impide subir una foto que debe entrar (por ejemplo, una página vieja del Gestor todavía abierta en un
-- aparato) y el dueño decide quitarlo; no hace falta volver a publicar nada: las páginas de la versión 2 funcionan con
-- tope y sin él (docs/ACTIVACION-FOTOS.md).
--
-- Qué hace
--   * Devuelve al depósito `menu-photos` exactamente el tope por archivo y la lista de tipos que tenía justo antes de
--     aplicar la 0042 (guardados por ella en canopy.deposito_fotos_antes; en el repositorio, «sin tope» y «sin lista»).
--   * Quita la 0042 del registro de migraciones (la base vuelve a la versión 41).
-- Qué NO hace: no borra, no cambia ni mueve ninguna foto ni ningún registro; no cambia si el depósito es público; no crea
--   el depósito donde no existe. La tabla canopy.deposito_fotos_antes queda con lo que tenga (aplicar otra vez la 0042
--   vuelve a leer lo que el depósito tenga en ese momento).
-- Se niega si la 0042 no está aplicada o si hay una migración posterior aplicada (revierta esa primero).
-- Después: release-check.sql dice migrations_missing = [42, 43, 44, 45, 46, 47] (la 0047, la 0046, la 0045, la 0044 y la 0043 se revierten antes); esta consulta (solo lectura) muestra el tope y los tipos:
--   select id, public, file_size_limit, allowed_mime_types from storage.buckets where id = 'menu-photos';
-- =====================================================================================================
do $$
begin
  if not exists (select 1 from canopy.migrations where version = 42) then
    raise exception 'La migración 0042 no está aplicada: no hay nada que revertir. No se cambió nada.';
  end if;
  if exists (select 1 from canopy.migrations where version > 42) then
    raise exception 'Hay una migración posterior a la 0042 aplicada (%): revierta esa primero. No se cambió nada.',
      (select string_agg(version::text, ', ' order by version) from canopy.migrations where version > 42);
  end if;
  if exists (select 1 from storage.buckets where id = 'menu-photos')
     and not exists (select 1 from canopy.deposito_fotos_antes where id = 'menu-photos') then
    raise exception 'No está guardado lo que el depósito menu-photos tenía antes de la 0042: no se cambió nada. Avise antes de seguir.';
  end if;
end $$;
set local lock_timeout = '8s';

-- 1) el tope y los tipos de antes, exactos (solo la fila que ya existe)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) select b.id, b.name, b.public, a.file_size_limit, a.allowed_mime_types from storage.buckets b join canopy.deposito_fotos_antes a on a.id = b.id where b.id = 'menu-photos' on conflict (id) do update set file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

-- 2) la base vuelve a la versión 41
delete from canopy.migrations where version = 42;
notify pgrst, 'reload schema';

select 'Reversión de la 0042 lista: el depósito menu-photos tiene otra vez el tope y los tipos de antes ('
       || coalesce((select coalesce(file_size_limit::text, 'sin tope') || ' · ' || coalesce(array_to_string(allowed_mime_types, ', '), 'cualquier tipo')
                      from storage.buckets where id = 'menu-photos'), 'no hay depósito menu-photos en este proyecto')
       || '); la base está en la versión ' || (select max(version) from canopy.migrations) || '.' as resultado;
