-- =====================================================================================================
-- Canopy OS · migración 0048 · Sitio público separado, parte 2 (CONTRATO): las tablas dejan de leerse sin sesión
-- NO se aplica con las demás. Espera en supabase/contrato/ hasta que el dueño la aplique a mano, en el paso 9 de
-- docs/ACTIVACION-SITIO-PUBLICO.md: al menos DOS SEMANAS después de la 0047, con las páginas que leen la copia publicada
-- (versión 7) publicadas y funcionando esas dos semanas, cuando cada TV diga «Copia publicada: en uso», y con las TV
-- recargadas justo antes (paso 8). Pegar TODO en Supabase → SQL Editor → New query → Run.
-- Requiere: la 0047 aplicada, y que el número de este archivo sea el siguiente al último aplicado (ver «Para quien
-- integra»). Una sola transacción.
--
-- Qué hace
--   1. Anota, en canopy.sitio_contrato_antes, exactamente lo que se cierra (para que la reversión lo devuelva igual).
--   2. Quita el permiso de LEER (SELECT) a quien no inició sesión (anon) en TODAS las tablas y vistas de public que hoy
--      lo tienen: el menú (menu_categories, menu_items), el tablero viejo (board_settings, board_group_slides), los
--      ajustes (app_settings) y el chat (chat_questions). Las páginas públicas y las TV ya no las leen: leen la copia
--      publicada o las funciones de forma fija de la 0047 (sitio_*), que siguen funcionando. Lo que la página de inicio
--      escribe en el chat (INSERT, sin leer) sigue funcionando.
--   3. Las tablas NUEVAS que se creen en public tampoco se podrán leer sin sesión (privilegios por defecto del rol
--      postgres): una lectura pública nueva se hace con una función de forma fija, no con una tabla.
--   4. Fotos del menú (depósito menu-photos): quien no inició sesión ya no puede LISTAR el depósito. Cada regla de
--      Storage que hoy deja leer el depósito sin sesión (la «menu photos read» del repositorio, o la que se haya creado
--      a mano con otro nombre o «para todos» = public) queda solo para el personal con sesión; si al final queda
--      alguna, no se cambia nada. Las fotos siguen viéndose por su dirección pública, como hoy, porque el depósito
--      sigue siendo público.
--      Cerrar también la LECTURA pública de las fotos (depósito privado) es OPCIONAL y no lo hace este archivo: el
--      publicador necesitaría entonces una sesión propia (un secreto) para copiarlas, y cada foto nueva tardaría en
--      verse hasta la publicación siguiente. Ver la guía, «Opcional · cerrar también la lectura pública de las fotos».
-- Qué cambia para el personal: nada. Las cajas, la cocina, el reloj, el Gestor del menú y las demás páginas del personal
--   leen con su sesión (authenticated), que no cambia.
-- Qué cambia en la base: una tabla nueva (canopy.sitio_contrato_antes, solo la nota de lo cerrado), permisos de anon y la
--   lista de roles de las reglas de Storage que dejaban listar las fotos. Ningún registro del negocio se toca.
-- Lo que se rompe A PROPÓSITO: una página pública VIEJA, guardada en la memoria de un navegador o abierta desde antes en
--   una TV, que todavía lee las tablas: muestra «no se pudo cargar el menú» (o se queda con lo último que mostró) hasta
--   que se recarga. Por eso el paso 8 de la guía recarga cada TV ANTES de aplicar esto.
-- Antes de aplicarla: «Respaldo inmediato» en verde; release-check.sql con anon_reads_tables igual a la lista de arriba.
-- Después: release-check.sql debe dar anon_reads_tables = [].
-- Reversión: supabase/tools/reversion-0048.sql (devuelve exactamente lo anotado en el paso 1).
-- =====================================================================================================
-- Para quien integra: el número es provisional. Esta migración se aplica al menos dos semanas después de la 0047 y,
-- como todas, exige ser la siguiente a la última aplicada; si antes se integra otra migración, esa toma el 0048 y esta
-- pasa al número libre siguiente el día en que el dueño la vaya a aplicar (cómo renumerarla, archivo por archivo:
-- docs/ACTIVACION-SITIO-PUBLICO.md, «Renumerar el contrato»). La guardia de abajo exige la 0047 por su número y su
-- nombre, sea cual sea el número del contrato y lo que se haya aplicado entre las dos. Se mueve a supabase/migrations/
-- solo cuando el dueño la vaya a aplicar: allí build-db.sh la aplicaría a todas las pruebas.
select canopy.migration_begin(48, 'sitio_contrato');
set local lock_timeout = '8s';

do $contrato$
begin
  if not exists (select 1 from canopy.migrations where version = 47 and name = 'sitio_publico') then
    raise exception 'Falta la migración 47 (sitio_publico): sin ella las páginas públicas no tendrían qué leer. No se cambió nada.';
  end if;
end $contrato$;

-- 1) what is closed, noted first (the reversal gives back exactly this)
create table canopy.sitio_contrato_antes (
  cosa       text primary key,          -- 'tabla:<name>' | 'defecto:postgres' | 'regla:<policy name>'
  valor      jsonb not null,            -- the privileges / the roles it had
  anotado_en timestamptz not null default now()
);
alter table canopy.sitio_contrato_antes enable row level security;
revoke all on canopy.sitio_contrato_antes from public, anon, authenticated;

insert into canopy.sitio_contrato_antes (cosa, valor)
select 'tabla:' || c.relname, jsonb_build_array('SELECT')
  from pg_class c
 where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v', 'm', 'f')
   and has_table_privilege('anon', c.oid, 'SELECT');

insert into canopy.sitio_contrato_antes (cosa, valor)
select 'defecto:postgres', jsonb_build_array('SELECT')
 where exists (select 1 from pg_default_acl d, aclexplode(d.defaclacl) a
                where d.defaclrole = 'postgres'::regrole and d.defaclnamespace = 'public'::regnamespace and d.defaclobjtype = 'r'
                  and a.grantee = 'anon'::regrole and a.privilege_type = 'SELECT');

-- every Storage rule that lets a visitor list the menu photos: reading (SELECT or ALL), for anon or for everyone
-- (public, what a rule created without «to» gets), and about that bucket or about any bucket (no condition, or true)
insert into canopy.sitio_contrato_antes (cosa, valor)
select 'regla:' || p.policyname, to_jsonb(p.roles)
  from pg_policies p
 where p.schemaname = 'storage' and p.tablename = 'objects' and p.cmd in ('SELECT', 'ALL')
   and p.roles && array['anon', 'public']::name[]
   and (p.qual is null or btrim(p.qual) in ('true', '(true)') or p.qual like '%menu-photos%');

-- 2) no SELECT for anon on the tables it reads today
do $cerrar$
declare r record;
begin
  for r in select substr(cosa, 7) as t from canopy.sitio_contrato_antes where cosa like 'tabla:%' order by 1 loop
    execute format('revoke select on table public.%I from anon', r.t);
  end loop;
end $cerrar$;

-- 3) nor on the tables created from now on
do $defecto$
begin
  if exists (select 1 from canopy.sitio_contrato_antes where cosa = 'defecto:postgres') then
    alter default privileges for role postgres in schema public revoke select on tables from anon;
  end if;
end $defecto$;

-- 4) the menu photos: listed only by the staff (the public addresses keep working: the bucket stays public)
do $fotos$
declare r record;
begin
  for r in select substr(cosa, 7) as regla from canopy.sitio_contrato_antes where cosa like 'regla:%' order by 1 loop
    execute format('alter policy %I on storage.objects to authenticated', r.regla);
  end loop;
end $fotos$;

-- nothing left readable without a session
do $revisar$
declare quedan text;
begin
  select string_agg(c.relname, ', ' order by c.relname) into quedan
    from pg_class c
   where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p', 'v', 'm', 'f')
     and (has_table_privilege('anon', c.oid, 'SELECT') or has_any_column_privilege('anon', c.oid, 'SELECT'));
  if quedan is not null then
    raise exception 'Quedan tablas legibles sin sesión (%): no se cambió nada.', quedan;
  end if;
  select string_agg(p.policyname, ', ' order by p.policyname) into quedan
    from pg_policies p
   where p.schemaname = 'storage' and p.tablename = 'objects' and p.cmd in ('SELECT', 'ALL')
     and p.roles && array['anon', 'public']::name[]
     and (p.qual is null or btrim(p.qual) in ('true', '(true)') or p.qual like '%menu-photos%');
  if quedan is not null then
    raise exception 'Quedan reglas de Storage que dejan listar las fotos sin sesión (%): no se cambió nada.', quedan;
  end if;
end $revisar$;

select canopy.migration_end(48, 'sitio_contrato');
notify pgrst, 'reload schema';
