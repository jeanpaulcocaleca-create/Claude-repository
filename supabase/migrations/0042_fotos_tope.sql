-- ===========================================================================
-- Canopy OS · migración 0042 · tope de peso y tipos de archivo del depósito de fotos del menú (versión 2, «Fotos
-- livianas»; docs/ACTIVACION-FOTOS.md)
-- Pegar TODO en Supabase → SQL Editor → New query → Run.  Requiere: 0041.
--
-- Qué hace: el depósito público `menu-photos` (fotos del menú y de las pantallas) acepta desde ahora archivos de 1 MB
--   como máximo y solo de tres tipos: JPEG, PNG y el registro de cambios del botón «Reducir las fotos guardadas»
--   (JSON). Hasta hoy el repositorio no le ponía tope: el Gestor del menú subía cada foto tal como se elegía, hasta
--   8 MB, y así entraron las 13 fotos PNG de 2,0 a 2,7 MB de noviembre que agotaron la cuota (D-071).
-- Por qué 1 MB: con la versión 2 el Gestor reduce cada foto en el aparato antes de subirla (la grande, a lo sumo 350 KB
--   en JPEG o 700 KB en PNG con transparencia; su miniatura, a lo sumo 60 KB o 120 KB) y Pantallas sube a lo sumo
--   900 KB. Este tope es la defensa del servidor si una página vieja u otra herramienta intentara subir otra vez un
--   archivo pesado; deja margen sobre lo que suben las páginas nuevas.
-- Qué cambia para el personal: nada con las páginas de la versión 2. Una página VIEJA del Gestor (la publicada antes de
--   la versión 2) ya no puede subir una foto de más de 1 MB ni una foto HEIC o WebP: por eso esta migración se aplica
--   DESPUÉS de publicar la versión 2 y de presionar el botón (docs/ACTIVACION-FOTOS.md, el orden).
-- Qué NO hace: no borra, no cambia ni mueve ninguna foto (el tope solo se mira al subir); no cambia si el depósito es
--   público; no crea el depósito donde no existe (un proyecto de pruebas sin él queda igual); no toca ningún registro
--   del negocio. Guarda en canopy.deposito_fotos_antes el tope y los tipos que el depósito tenía justo antes, para
--   que la reversión los devuelva exactos (el valor de producción no se ha leído: puede no ser «sin tope»).
-- Reversión: supabase/tools/reversion-0042.sql (devuelve el tope y los tipos de antes; la tabla de lo guardado queda).
-- Storage no es nuestro (tests/lint.sh, regla 8): en sus tablas solo se escribe con la línea única «insert into
-- storage.buckets … on conflict …», que aquí actualiza la fila del depósito que ya existe y no agrega ninguna.
-- ===========================================================================
select canopy.migration_begin(42, 'fotos_tope');

-- 1) lo que el depósito tenía antes, para la reversión (al aplicar de nuevo después de una reversión se vuelve a leer)
create table if not exists canopy.deposito_fotos_antes (
  id                 text primary key,
  file_size_limit    bigint,
  allowed_mime_types text[],
  saved_at           timestamptz not null default now()
);
revoke all on canopy.deposito_fotos_antes from public, anon, authenticated;
insert into canopy.deposito_fotos_antes (id, file_size_limit, allowed_mime_types) select b.id, b.file_size_limit, b.allowed_mime_types from storage.buckets b where b.id = 'menu-photos' on conflict (id) do update set file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types, saved_at = now();

-- 2) el tope: 1 MB por archivo; JPEG, PNG y el registro del botón (JSON). Solo la fila que ya existe.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) select b.id, b.name, b.public, 1048576, array['image/jpeg', 'image/png', 'application/json'] from storage.buckets b where b.id = 'menu-photos' on conflict (id) do update set file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

select canopy.migration_end(42, 'fotos_tope');
notify pgrst, 'reload schema';
