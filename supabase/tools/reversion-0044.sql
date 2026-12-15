-- =====================================================================================================
-- Canopy OS · REVERSIÓN DE LA MIGRACIÓN 0044 (avisos de consumo, respaldo en dos partes en Inicio, sello de las TV)
-- Supabase → SQL Editor → New query → pegar TODO → Run. Es una sola transacción: si algo falla, no cambia nada.
-- Úsela solo si la 0044 causa un problema, así lo decide el dueño. No hace falta volver a publicar nada: las páginas
-- de la versión 4 funcionan también sin la 0044 (Inicio vuelve a la tarjeta de respaldo de antes y oculta la de
-- consumo; las TV vuelven a preguntar por todo, como antes).
--
-- Qué hace
--   * Quita las funciones public.pantalla_sello(text, text), public.avisos_inicio(), canopy.consumo_tomar(text),
--     canopy._consumo_medir() y sus ayudantes canopy._consumo_*.
--   * Quita la 0044 del registro de migraciones (la base vuelve a la versión 43).
-- Qué NO hace: no borra las lecturas de consumo ni las calibraciones (canopy.consumo_lecturas y
--   canopy.consumo_calibracion quedan, con lo que tenían; si se vuelve a aplicar la 0044, se siguen usando). No quita
--   la cuenta canopy_consumo: sin la función ya no puede hacer nada; para quitarla, supabase/tools/consumo-cuenta-quitar.sql.
--   El trabajo «Lectura de consumo» del repositorio privado quedará en rojo cada 6 horas hasta que se desactive
--   (docs/ACTIVACION-AVISOS.md, «Cómo deshacer»).
-- Se niega si la 0044 no está aplicada o si hay una migración posterior aplicada (revierta esa primero).
-- Después: release-check.sql dice migrations_missing = [44, 45, 46, 47] (la 0047, la 0046 y la 0045 se revierten antes).
-- =====================================================================================================
do $$
begin
  if not exists (select 1 from canopy.migrations where version = 44) then
    raise exception 'La migración 0044 no está aplicada: no hay nada que revertir. No se cambió nada.';
  end if;
  if exists (select 1 from canopy.migrations where version > 44) then
    raise exception 'Hay una migración posterior a la 0044 aplicada (%): revierta esa primero. No se cambió nada.',
      (select string_agg(version::text, ', ' order by version) from canopy.migrations where version > 44);
  end if;
end $$;
set local lock_timeout = '8s';

drop function if exists public.pantalla_sello(text, text);
drop function if exists public.avisos_inicio();
drop function if exists canopy.consumo_tomar(text);
drop function if exists canopy._consumo_medir();
drop function if exists canopy._consumo_ciclo(int, timestamptz);
drop function if exists canopy._consumo_texto(text);
drop function if exists canopy._consumo_bytes(numeric);
drop function if exists canopy._consumo_num(numeric, int);
drop function if exists canopy._consumo_nivel(numeric);
delete from canopy.migrations where version = 44;
notify pgrst, 'reload schema';

select 'listo: la 0044 se quitó; las lecturas de consumo y las calibraciones quedan guardadas' as resultado;
