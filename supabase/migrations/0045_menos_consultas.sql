-- =====================================================================================================
-- Canopy OS · migración 0045 · Menos consultas en cajas y cocina (versión 5 del plan del corte de noviembre)
-- Pegar TODO en Supabase → SQL Editor → New query → Run. Requiere: 0044. Una sola transacción.
--
-- Qué hace (D-0XX, docs/ACTIVACION-CONSULTAS.md)
--   Hoy cada caja pide la lista de pedidos vivos cada 5 segundos y la pantalla de cocina sus comandas cada 4, completas,
--   aunque nada haya cambiado. Esta migración agrega dos lecturas, de solo lectura, que hacen lo mismo en UNA consulta:
--     * public.caja_en_vivo(sello, desde, cuentas_desde): la lista que la Caja muestra (pedidos de hoy por preparar o
--       listos, y cuentas sin pagar de los últimos 30 días), exactamente con las columnas que la Caja lee hoy;
--     * public.cocina_en_vivo(sello, desde): las comandas de la pantalla de cocina, con las columnas que lee hoy.
--   Cada una calcula la lista entera y su sello (md5 del texto de la lista). Si la pantalla manda el sello que recibió
--   la vez anterior y la lista no cambió, contesta {"igual": true} (unos 30 bytes); si cambió, contesta el sello nuevo
--   y la lista completa. Como el sello sale del contenido mismo, cambia con CUALQUIER cambio que la pantalla muestra
--   (pedido o comanda nueva de otro aparato, una línea agregada, una anulación o cancelación, un pago, un cambio de
--   estado, un «Listo» de cocina, un pedido de habitación), también dos cambios en el mismo segundo y transacciones
--   que terminan en otro orden que el de su hora (prueba de dos conexiones: tests/sql/concurrency-consultas.sh).
--   Las dos son SECURITY INVOKER: leen con los permisos de quien las llama, con las mismas reglas de fila (RLS) que la
--   lectura de hoy; nadie ve un pedido que hoy no ve. Sin ingreso (anon) no se pueden ejecutar.
--   * Un índice parcial, orders_en_vivo_idx, con solo los pedidos vivos (por preparar, listos o sin pagar), para que
--     las dos lecturas no recorran el historial de ventas (evidencia EXPLAIN en docs/ACTIVACION-CONSULTAS.md).
--   * Un ajuste nuevo, consultas_quieto, APAGADO: con «on», cuando el café lleva 10 minutos sin nada nuevo, cajas y
--     cocina miran cada 15 s en vez de cada 5 y 4. El dueño lo decide después de leer «Logs Ingest» (E-50). Cada
--     lectura dice cómo está, así que las pantallas no hacen una consulta más para saberlo.
-- Qué cambia para el personal: nada hasta publicar las páginas nuevas. Las páginas de hoy no usan estas funciones.
--   Las páginas nuevas sin esta migración hacen exactamente lo de hoy (prueba 460).
-- Qué cambia en la base: dos funciones nuevas, un índice nuevo y una fila nueva en canopy.setting_defs. Ninguna tabla,
--   regla, permiso, función ni registro existente cambia. Ninguna escritura.
-- Antes de aplicarla: «Respaldo inmediato» en verde; fuera del horario de atención (crear el índice espera, a lo sumo
--   8 s, a las ventas que estén guardándose; si no, se detiene entera sin cambiar nada).
-- Reversión: supabase/tools/reversion-0045.sql (quita las dos funciones y el índice; el ajuste queda; las páginas nuevas
--   vuelven solas a la lectura de hoy).
-- =====================================================================================================
select canopy.migration_begin(45, 'menos_consultas');
set local lock_timeout = '8s';   -- the index waits for the sales being saved at most this long, then the paste stops whole

-- 1) the live orders only (new, preparing or ready, or not paid yet): the till's and the kitchen's reads scan this ---
create index if not exists orders_en_vivo_idx on public.orders (created_at)
  where voided_at is null and (status in ('new', 'preparing', 'ready') or (paid is false and status <> 'cancelled'));

-- 2) the setting (0008's mechanism): the quiet rhythm, off ---
insert into canopy.setting_defs (key, kind, choices, default_value, guard, description) values
  ('consultas_quieto', 'choice', '{off,on}', '"off"', null,
   'Cajas y cocina con el café quieto (versión 5, docs/ACTIVACION-CONSULTAS.md). off = como hoy: con la pantalla a la '
   'vista y en horario, las cajas miran cada 5 s y la cocina cada 4. on = después de 10 minutos sin nada nuevo miran '
   'cada 15 s, y vuelven a su ritmo con el primer cambio o la primera venta. Se decide después de leer «Logs Ingest» (E-50).')
on conflict (key) do update set kind = excluded.kind, choices = excluded.choices, default_value = excluded.default_value,
                                guard = excluded.guard, description = excluded.description;

-- 3) the till: the orders it shows (pos.html pollLive), in one read ---
-- p_desde: the start of the device's day (Costa Rica); p_cuentas_desde: how far back an unpaid bill stays (30 days
-- before). Both as the page sends them today; without them, the server's Costa Rica day. The same rows, columns and
-- order as the page's own read (PostgREST, at most 1000 rows); an order's lines in the order they were added.
create or replace function public.caja_en_vivo(p_sello text default null, p_desde timestamptz default null,
                                               p_cuentas_desde timestamptz default null)
returns jsonb language plpgsql stable security invoker set search_path = public, pg_temp as $$
declare
  desde timestamptz := coalesce(p_desde, public.cr_today_start());
  cuentas timestamptz := coalesce(p_cuentas_desde, coalesce(p_desde, public.cr_today_start()) - interval '30 days');
  lista jsonb; sello text; quieto boolean;
begin
  select coalesce(jsonb_agg(x.j order by x.created_at, x.id), '[]'::jsonb) into lista
    from (select o.created_at, o.id, jsonb_build_object(
                   'id', o.id, 'created_at', o.created_at, 'status', o.status, 'source', o.source,
                   'pickup_number', o.pickup_number, 'needs_kitchen', o.needs_kitchen, 'total_crc', o.total_crc,
                   'subtotal_crc', o.subtotal_crc, 'discount_crc', o.discount_crc, 'paid', o.paid, 'station', o.station,
                   'guest_name', o.guest_name, 'guest_phone', o.guest_phone, 'guest_lang', o.guest_lang, 'notes', o.notes,
                   'rooms', (select jsonb_build_object('number', r.number) from public.rooms r where r.id = o.room_id),
                   'order_items', coalesce((select jsonb_agg(jsonb_build_object('item_name', i.item_name, 'qty', i.qty,
                                                                                'price_crc', i.price_crc) order by i.added_at, i.ctid)
                                              from public.order_items i where i.order_id = o.id), '[]'::jsonb),
                   'parts_crc', o.parts_crc, 'done_at', o.done_at, 'kitchen_round', o.kitchen_round,
                   'kitchen_rev', o.kitchen_rev) as j
            from public.orders o
           where o.voided_at is null
             and ((o.created_at >= desde and o.status in ('new', 'preparing', 'ready'))
               or (o.paid is false and o.status <> 'cancelled' and o.created_at >= cuentas))
           order by o.created_at, o.id
           limit 1000) x;
  sello := md5(lista::text);
  quieto := coalesce(public.setting('consultas_quieto') #>> '{}', 'off') = 'on';
  if p_sello is not distinct from sello then
    return jsonb_build_object('igual', true, 'quieto', quieto);
  end if;
  return jsonb_build_object('sello', sello, 'pedidos', lista, 'quieto', quieto);
end $$;
revoke all on function public.caja_en_vivo(text, timestamptz, timestamptz) from public, anon;
grant execute on function public.caja_en_vivo(text, timestamptz, timestamptz) to authenticated;

-- 4) the kitchen screen: its tickets (kitchen.html poll1), in one read ---
-- p_desde: the start of the device's day; a ticket of an earlier day accepted today shows too (as today).
create or replace function public.cocina_en_vivo(p_sello text default null, p_desde timestamptz default null)
returns jsonb language plpgsql stable security invoker set search_path = public, pg_temp as $$
declare
  desde timestamptz := coalesce(p_desde, public.cr_today_start());
  lista jsonb; sello text; quieto boolean;
begin
  select coalesce(jsonb_agg(x.j order by x.created_at, x.id), '[]'::jsonb) into lista
    from (select o.created_at, o.id, jsonb_build_object(
                   'id', o.id, 'created_at', o.created_at, 'accepted_at', o.accepted_at, 'ready_at', o.ready_at,
                   'status', o.status, 'pickup_number', o.pickup_number, 'source', o.source, 'notes', o.notes,
                   'guest_name', o.guest_name, 'needs_kitchen', o.needs_kitchen, 'voided_at', o.voided_at,
                   'rooms', (select jsonb_build_object('number', r.number) from public.rooms r where r.id = o.room_id),
                   'kitchen_round', o.kitchen_round, 'kitchen_rev', o.kitchen_rev,
                   'order_items', coalesce((select jsonb_agg(jsonb_build_object('item_name', i.item_name, 'qty', i.qty,
                                                                                'round', i.round, 'added_at', i.added_at)
                                                             order by i.added_at, i.ctid)
                                              from public.order_items i where i.order_id = o.id), '[]'::jsonb),
                   'station', o.station) as j
            from public.orders o
           where o.voided_at is null and o.needs_kitchen and o.status in ('preparing', 'ready')
             and (o.created_at >= desde or o.accepted_at >= desde)
           order by o.created_at, o.id
           limit 1000) x;
  sello := md5(lista::text);
  quieto := coalesce(public.setting('consultas_quieto') #>> '{}', 'off') = 'on';
  if p_sello is not distinct from sello then
    return jsonb_build_object('igual', true, 'quieto', quieto);
  end if;
  return jsonb_build_object('sello', sello, 'comandas', lista, 'quieto', quieto);
end $$;
revoke all on function public.cocina_en_vivo(text, timestamptz) from public, anon;
grant execute on function public.cocina_en_vivo(text, timestamptz) to authenticated;

select canopy.migration_end(45, 'menos_consultas');
notify pgrst, 'reload schema';
