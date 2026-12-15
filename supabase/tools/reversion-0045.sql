-- =====================================================================================================
-- Canopy OS · REVERSIÓN DE LA MIGRACIÓN 0045 (menos consultas en cajas y cocina)
-- Supabase → SQL Editor → New query → pegar TODO → Run. Es una sola transacción: si algo falla, no cambia nada.
-- Úsela solo si las lecturas nuevas de la 0045 causan un problema (por ejemplo, una caja o la cocina deja de ver un
-- pedido que sí debería ver, o un pedido tarda en aparecer de noche o con la pestaña escondida), así lo decide el dueño.
-- No hace falta volver a publicar nada: las páginas de la versión 5 notan que las funciones ya no están y vuelven solas,
-- en la misma mirada, a la lectura de hoy, y desde esa mirada al ritmo de hoy (cada 5 s la caja, cada 4 s la cocina,
-- también con la pestaña escondida, fuera de horario o con el ajuste encendido; prueba 460).
--
-- Qué hace
--   * Quita las funciones public.caja_en_vivo, public.cocina_en_vivo, public.consultas_horario y
--     public.consultas_horario_cafe.
--   * Quita el índice orders_en_vivo_idx (la lectura de la Caja vuelve a recorrer el historial, como antes de la 0045).
--   * Quita la 0045 del registro de migraciones (la base vuelve a la versión 44).
-- Qué NO hace: no borra ni cambia ningún pedido, línea, pago ni ajuste. El ajuste consultas_quieto (su definición y, si
--   el dueño lo tocó, su valor) queda como está: sin las funciones no lo lee nadie.
-- Se niega si la 0045 no está aplicada o si hay una migración posterior aplicada (revierta esa primero).
-- Después: release-check.sql dice migrations_missing = [45, 46, 47] (la 0047 y la 0046 se revierten antes).
-- =====================================================================================================
do $$
begin
  if not exists (select 1 from canopy.migrations where version = 45) then
    raise exception 'La migración 0045 no está aplicada: no hay nada que revertir. No se cambió nada.';
  end if;
  if exists (select 1 from canopy.migrations where version > 45) then
    raise exception 'Hay una migración posterior a la 0045 aplicada (%): revierta esa primero. No se cambió nada.',
      (select string_agg(version::text, ', ' order by version) from canopy.migrations where version > 45);
  end if;
end $$;
set local lock_timeout = '8s';

drop function if exists public.caja_en_vivo(text, timestamptz, timestamptz);
drop function if exists public.cocina_en_vivo(text, timestamptz);
drop function if exists public.consultas_horario(timestamptz);
drop function if exists public.consultas_horario_cafe();
drop index if exists public.orders_en_vivo_idx;
-- the setting consultas_quieto (canopy.setting_defs and, if the owner touched it, public.settings) stays: harmless
delete from canopy.migrations where version = 45;
notify pgrst, 'reload schema';

select 'listo: la 0045 se quitó; las cajas y la cocina vuelven a la lectura y al ritmo de hoy, ningún pedido cambió' as resultado;
