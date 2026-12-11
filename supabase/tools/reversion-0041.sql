-- =====================================================================================================
-- Canopy OS · REVERSIÓN DE LA MIGRACIÓN 0041 (ventas en papel con su fecha real)
-- Supabase → SQL Editor → New query → pegar TODO → Run. Es una sola transacción: si algo falla, no cambia nada.
-- Úsela solo por una falla de una función de la 0041, así lo decide el dueño, fuera del horario de atención, y solo
-- DESPUÉS de apagar el interruptor «Ventas en papel» (Contabilidad) y de volver a publicar las páginas anteriores: la
-- página «Ventas en papel» y los controles nuevos de Contabilidad dejan de funcionar sin la 0041.
--
-- Qué hace
--   * Deja APAGADO el interruptor «Ventas en papel» (si seguía encendido, con una línea en la bitácora): si la 0041 se
--     vuelve a aplicar, empieza apagada, como la primera vez, y hay que encenderla otra vez con la aprobación del contador.
--   * Quita las 6 funciones que llaman las páginas (papel_interruptor_estado, papel_interruptor, papel_dia,
--     papel_registrar, papel_anular, papel_asentar) y 6 internas (_papel_registrar, _papel_numero, _papel_uuid,
--     _papel_switch_json, _papel_order_brief, _papel_ledger_start), y el disparador del inventario de las ventas en papel
--     (stock_moves_zz_papel y su función _papel_stock_move): desde ese momento un movimiento de inventario nuevo de una
--     venta en papel (por ejemplo, una devolución) lleva la hora y el costo del momento en que ocurre, como el de
--     cualquier otra venta.
--   * Quita la 0041 del registro de migraciones (la base vuelve a la versión 40).
-- Qué NO hace: no borra ningún dato ni cambia ninguna función de antes (el interruptor es un ajuste, no un registro). Las ventas en papel ya registradas siguen siendo
--   ventas (con su día, su marca «paper_sale» y sus movimientos de inventario con la hora de la venta); las tablas
--   paper_notes, paper_note_stock_skips y paper_sales_switch quedan con lo que tengan y siguen protegidas contra cambios
--   (_papel_immutable y sus dos disparadores quedan). Lo que falte en los libros se asienta igual con «Asentar»
--   (acct_post_days, de la 0013/0028).
-- Se niega si la 0041 no está aplicada o si hay una migración posterior aplicada (revierta esa primero).
-- Después: release-check.sql dice migrations_missing = [41, 42, 43, 44, 45, 46, 47] (las posteriores se revierten antes, de la
--   más nueva a la más vieja: 0047, 0046, 0045, 0044, 0043, 0042); production-snapshot.sql, migrations_applied termina en 40.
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

-- 0) el interruptor queda apagado (un ajuste, no un registro del negocio): la bitácora dice cómo estaba ---------------------
insert into public.audit_log (action, manager_id, manager_name, target_id, summary, details)
  select 'papel_interruptor', null, 'reversión 0041', 'paper_sales_switch', 'Ventas en papel apagadas al revertir la migración 0041',
         jsonb_build_object('before', to_jsonb(s), 'reversion', true)
    from public.paper_sales_switch s where s.is_on;
update public.paper_sales_switch set is_on = false, changed_by = 'reversión 0041', changed_at = now() where is_on;

-- 1) el disparador del inventario de las ventas en papel ------------------------------------------------------------------
drop trigger if exists stock_moves_zz_papel on public.stock_moves;
drop function if exists public._papel_stock_move();

-- 2) las funciones (primero las que llaman las páginas, después las internas) ----------------------------------------------
drop function if exists public.papel_asentar(date, date);
drop function if exists public.papel_anular(uuid, text, text, text);
drop function if exists public.papel_registrar(uuid, text, jsonb);
drop function if exists public._papel_registrar(uuid, text, jsonb);
drop function if exists public.papel_dia(uuid, text, date);
drop function if exists public.papel_interruptor(boolean, date, date, text, date, text);
drop function if exists public.papel_interruptor_estado();
drop function if exists public._papel_order_brief(uuid);
drop function if exists public._papel_switch_json(public.paper_sales_switch, boolean);
drop function if exists public._papel_ledger_start();
drop function if exists public._papel_uuid(text);
drop function if exists public._papel_numero(text);

-- 3) el registro de migraciones --------------------------------------------------------------------------------------------
delete from canopy.migrations where version = 41;
notify pgrst, 'reload schema';
