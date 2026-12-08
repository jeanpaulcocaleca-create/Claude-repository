-- =====================================================================================================
-- Canopy OS · REVERSIÓN DE LA MIGRACIÓN 0041 (ventas en papel con su fecha real)
-- Supabase → SQL Editor → New query → pegar TODO → Run. Es una sola transacción: si algo falla, no cambia nada.
-- Úsela solo por una falla de una función de la 0041, así lo decide el dueño, fuera del horario de atención, y solo
-- DESPUÉS de apagar el interruptor «Ventas en papel» (Contabilidad) y de volver a publicar las páginas anteriores: la
-- página «Ventas en papel» y los controles nuevos de Contabilidad dejan de funcionar sin la 0041.
--
-- Qué hace
--   * Quita las 5 funciones que llaman las páginas (papel_interruptor_estado, papel_interruptor, papel_dia,
--     papel_registrar, papel_anular) y 5 internas (_papel_registrar, _papel_numero, _papel_uuid, _papel_switch_json,
--     _papel_order_brief), y el disparador del inventario de las ventas en papel (stock_moves_zz_papel y su función
--     _papel_stock_move): desde ese momento un movimiento de inventario nuevo de una venta en papel (por ejemplo, una
--     devolución) lleva la hora en que ocurre, como el de cualquier otra venta.
--   * Quita la 0041 del registro de migraciones (la base vuelve a la versión 40).
-- Qué NO hace: no borra ningún dato ni cambia ninguna función de antes. Las ventas en papel ya registradas siguen siendo
--   ventas (con su día, su marca «paper_sale» y sus movimientos de inventario con la hora de la venta); las tablas
--   paper_notes, paper_note_stock_skips y paper_sales_switch quedan con lo que tengan y siguen protegidas contra cambios
--   (_papel_immutable y sus dos disparadores quedan). Lo que falte en los libros se asienta igual con «Asentar»
--   (acct_post_days, de la 0013/0028).
-- Se niega si la 0041 no está aplicada o si hay una migración posterior aplicada (revierta esa primero).
-- Después: release-check.sql dice migrations_missing = [41]; production-snapshot.sql, migrations_applied termina en 40.
-- =====================================================================================================
do $$
begin
  if not exists (select 1 from canopy.migrations where version = 41) then
    raise exception 'La migración 0041 no está aplicada: no hay nada que revertir. No se cambió nada.';
  end if;
  if exists (select 1 from canopy.migrations where version > 41) then
    raise exception 'Hay una migración posterior a la 0041 aplicada (%): revierta esa primero. No se cambió nada.',
      (select string_agg(version::text, ', ' order by version) from canopy.migrations where version > 41);
  end if;
end $$;
set local lock_timeout = '8s';

-- 1) el disparador del inventario de las ventas en papel ------------------------------------------------------------------
drop trigger if exists stock_moves_zz_papel on public.stock_moves;
drop function if exists public._papel_stock_move();

-- 2) las funciones (primero las que llaman las páginas, después las internas) ----------------------------------------------
drop function if exists public.papel_anular(uuid, text, text, text);
drop function if exists public.papel_registrar(uuid, text, jsonb);
drop function if exists public._papel_registrar(uuid, text, jsonb);
drop function if exists public.papel_dia(uuid, text, date);
drop function if exists public.papel_interruptor(boolean, date, date, text, date, text);
drop function if exists public.papel_interruptor_estado();
drop function if exists public._papel_order_brief(uuid);
drop function if exists public._papel_switch_json(public.paper_sales_switch);
drop function if exists public._papel_uuid(text);
drop function if exists public._papel_numero(text);

-- 3) el registro de migraciones --------------------------------------------------------------------------------------------
delete from canopy.migrations where version = 41;
notify pgrst, 'reload schema';
