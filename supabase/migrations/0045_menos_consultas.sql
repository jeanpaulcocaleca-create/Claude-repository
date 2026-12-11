-- =====================================================================================================
-- Canopy OS · migración 0045 · Menos consultas en cajas y cocina (versión 5 del plan del corte de noviembre)
-- Pegar TODO en Supabase → SQL Editor → New query → Run. Requiere: 0044. Una sola transacción.
--
-- Qué hace (D-078, docs/ACTIVACION-CONSULTAS.md)
--   Hoy cada caja pide la lista de pedidos vivos cada 5 segundos y la pantalla de cocina sus comandas cada 4, completas,
--   aunque nada haya cambiado. Esta migración agrega dos lecturas, de solo lectura, que hacen lo mismo en UNA consulta:
--     * public.caja_en_vivo(sello, desde, cuentas_desde): la lista que la Caja muestra (pedidos de hoy por preparar o
--       listos, y cuentas sin pagar de los últimos 30 días), exactamente con las columnas que la Caja lee hoy;
--     * public.cocina_en_vivo(sello, desde): las comandas de la pantalla de cocina, con las columnas que lee hoy.
--   Cada una calcula la lista entera y su sello (md5 del texto de la lista). Si la pantalla manda el sello que recibió
--   la vez anterior y la lista no cambió, contesta {"igual": true} y el horario (unos 70 bytes); si cambió, contesta el sello nuevo
--   y la lista completa. Como el sello sale del contenido mismo, cambia con CUALQUIER cambio que la pantalla muestra
--   (pedido o comanda nueva de otro aparato, una línea agregada, una anulación o cancelación, un pago, un cambio de
--   estado, un «Listo» de cocina, un pedido de habitación), también dos cambios en el mismo segundo y transacciones
--   que terminan en otro orden que el de su hora (prueba de dos conexiones: tests/sql/concurrency-consultas.sh).
--   Las dos son SECURITY INVOKER: leen con los permisos de quien las llama, con las mismas reglas de fila (RLS) que la
--   lectura de hoy; nadie ve un pedido que hoy no ve. Sin ingreso (anon) no se pueden ejecutar.
--   * Un índice parcial, orders_en_vivo_idx, con solo los pedidos vivos (por preparar, listos o sin pagar), para que
--     las dos lecturas no recorran el historial de ventas (evidencia EXPLAIN en docs/ACTIVACION-CONSULTAS.md).
--   * Un ajuste nuevo, consultas_quieto, APAGADO: con «on», cuando el café lleva 10 minutos sin nada nuevo, cajas y
--     cocina miran cada 15 s en vez de cada 5 y 4. El dueño lo decide después de leer «Logs Ingest» (E-50).
--   * Otro ajuste, consultas_en_vivo, ENCENDIDO (revisión de la integración 2026-12-09, D-080): el apagado propio de la
--     versión 5. Con «off» (Inicio → Ajustes, el dueño con el código del teléfono) las dos lecturas contestan un error a
--     propósito y cajas y cocina vuelven solas, en su mirada siguiente, a la lectura y al ritmo de hoy, sin revertir
--     ninguna migración ni volver a publicar; la 0046 (versión 6) sigue como está. Es la vuelta atrás durante el servicio.
--   * public.consultas_horario(): si el café está abierto, con el reloj del servidor (hora de Costa Rica): el horario
--     publicado en la página (index.html y menu.html: todos los días de 06:00 a 19:00, en
--     public.consultas_horario_cafe()) y la ventana de pedidos de habitación que el dueño pone en el Gestor (admin.html,
--     cuando los pedidos de habitación están encendidos), cada uno con media hora antes y después. Cerrado, dice en
--     cuántos segundos abre.
--   Cada respuesta trae, sin otra consulta: el ajuste (quieto), si está abierto (abierto, abre_en) y la posición de la
--   lectura en la base: xmax (una lectura posterior nunca tiene un número menor) y nxip (cuántas transacciones seguían
--   en curso; con el mismo xmax una lectura posterior nunca tiene más, y el mismo número es la misma vista), para que la
--   Caja no cambie una lista nueva por una vieja que llegó tarde (con el mismo xmax, la de más transacciones en curso es
--   la vieja: revisión de la integración 2026-12-09).
-- Qué cambia para el personal: nada hasta publicar las páginas nuevas. Las páginas de hoy no usan estas funciones.
--   Las páginas nuevas miran más despacio (pestaña escondida, fuera de horario, el ajuste) SOLO mientras estas funciones
--   les contestan: sin esta migración, o después de su reversión, miran cada 5 y 4 segundos como hoy (prueba 460).
-- Qué cambia en la base: cuatro funciones nuevas, un índice nuevo y dos filas nuevas en canopy.setting_defs. Ninguna tabla,
--   regla, permiso, función ni registro existente cambia. Ninguna escritura.
-- Antes de aplicarla: «Respaldo inmediato» en verde; fuera del horario de atención (crear el índice espera, a lo sumo
--   8 s, a las ventas que estén guardándose; si no, se detiene entera sin cambiar nada).
-- Vuelta atrás: primero el ajuste consultas_en_vivo en «off» (Inicio; nada se revierte ni se publica, la 0046 sigue).
-- Reversión: supabase/tools/reversion-0045.sql (quita las cuatro funciones y el índice; los ajustes quedan; las páginas
--   nuevas vuelven solas, en la mirada siguiente, a la lectura y al ritmo de hoy, sin volver a publicar). Con la 0046
--   aplicada (paso 8) se niega: antes va reversion-0046.sql, que apaga la versión 6 hasta que la 0045 vuelva; por eso,
--   durante el servicio, el ajuste.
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
-- version 5's own off switch (D-080), on as it ships: «off» makes caja_en_vivo and cocina_en_vivo answer an error on
-- purpose, so every till and kitchen screen goes back by itself, from its next look, to today's read and rhythm (the
-- path tests 460 8 and 12 prove), with no migration reverted, nothing republished and 0046 left applied
insert into canopy.setting_defs (key, kind, choices, default_value, guard, description) values
  ('consultas_en_vivo', 'choice', '{on,off}', '"on"', null,
   'Lectura de una llamada en cajas y cocina (versión 5, docs/ACTIVACION-CONSULTAS.md §6). on = como la deja la 0045. '
   'off = el apagado de la versión 5 durante el servicio: las cajas y la cocina vuelven solas, en su mirada siguiente '
   '(a lo sumo 60 s; al tocar la pantalla, de inmediato), a la lectura y al ritmo de hoy, sin revertir ninguna migración '
   'ni volver a publicar; la 0046 (versión 6) sigue como está. De nuevo on: vuelven a usarla a lo sumo 10 minutos después.')
on conflict (key) do update set kind = excluded.kind, choices = excluded.choices, default_value = excluded.default_value,
                                guard = excluded.guard, description = excluded.description;

-- 3) open or not: the café's published hours and the owner's room-ordering window, on the server's clock ---
-- The café's hours as the website publishes them (index.html and menu.html, openingHoursSpecification: every day 06:00 to
-- 19:00; spec 460 compares them with both pages), and the margin counted as open before and after each window.
create or replace function public.consultas_horario_cafe(out abre time, out cierra time, out margen_min integer)
language sql stable set search_path = public, pg_temp as $$ select time '06:00', time '19:00', 30 $$;   -- STABLE: read at each call, never kept in a cached plan
revoke all on function public.consultas_horario_cafe() from public, anon;
grant execute on function public.consultas_horario_cafe() to authenticated;
-- Open: inside the café's hours or inside the room-ordering window the owner sets in the Gestor (admin.html;
-- app_settings.room_open to room_close while room_orders_enabled, the window place_room_order accepts orders in,
-- _room_is_open), each with the margin, at p_ahora (now) in Costa Rica. Closed: abre_en = whole seconds until the next
-- window opens (null when none ever does). The screens slow down out of hours only on this answer.
create or replace function public.consultas_horario(p_ahora timestamptz default null)
returns jsonb language plpgsql stable security invoker set search_path = public, pg_temp as $$
declare
  t numeric := extract(epoch from (coalesce(p_ahora, now()) at time zone 'America/Costa_Rica')::time);   -- seconds of the day
  c record; abierto boolean; abre numeric;
begin
  select * into c from public.consultas_horario_cafe();
  with v(a, b) as (
    select extract(epoch from c.abre) - c.margen_min * 60, extract(epoch from c.cierra) + c.margen_min * 60
    union all
    select extract(epoch from s.room_open) - c.margen_min * 60, extract(epoch from s.room_close) + c.margen_min * 60
      from public.app_settings s
     where s.id = 1 and s.room_orders_enabled and s.room_close > s.room_open)   -- a window past midnight never opens (_room_is_open)
  select coalesce(bool_or(b - a >= 86400 or (b > a and mod(t - a + 172800, 86400) < b - a)), false),
         min(case when b > a then mod(a - t + 172800, 86400) end)
    into abierto, abre
    from v;
  if abierto then return jsonb_build_object('abierto', true); end if;
  return jsonb_build_object('abierto', false, 'abre_en', ceil(abre)::int);
end $$;
revoke all on function public.consultas_horario(timestamptz) from public, anon;
grant execute on function public.consultas_horario(timestamptz) to authenticated;

-- 4) the till: the orders it shows (pos.html pollLive), in one read ---
-- p_desde: the start of the device's day (Costa Rica); p_cuentas_desde: how far back an unpaid bill stays (30 days
-- before). Both as the page sends them today; without them, the server's Costa Rica day. The same rows, columns and
-- order as the page's own read (PostgREST, at most 1000 rows); an order's lines in the order they were added.
create or replace function public.caja_en_vivo(p_sello text default null, p_desde timestamptz default null,
                                               p_cuentas_desde timestamptz default null)
returns jsonb language plpgsql stable security invoker set search_path = public, pg_temp as $$
declare
  desde timestamptz := coalesce(p_desde, public.cr_today_start());
  cuentas timestamptz := coalesce(p_cuentas_desde, coalesce(p_desde, public.cr_today_start()) - interval '30 days');
  lista jsonb; sello text; extra jsonb;
begin
  -- the owner's off switch (consultas_en_vivo «off», Home): an error on purpose; the page reads as before in the same look
  if coalesce(public.setting('consultas_en_vivo') #>> '{}', 'on') = 'off' then
    raise exception 'consultas_en_vivo: apagada por el dueño (Inicio → Ajustes); la pantalla lee como antes de la 0045';
  end if;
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
  -- besides the list, with no other request: the quiet setting, open or not, and where in the database's history this
  -- read was made: the xmax of its snapshot (a later read never has a smaller one) and, for two reads with the same xmax,
  -- how many transactions were still in progress (nxip: with the same xmax no transaction below it can start later, so
  -- a later read never has more; the same count is the same view). The till drops an older list with the two
  extra := public.consultas_horario()
           || jsonb_build_object('quieto', coalesce(public.setting('consultas_quieto') #>> '{}', 'off') = 'on',
                                 'xmax', pg_snapshot_xmax(pg_current_snapshot())::text::bigint,
                                 'nxip', (select count(*) from pg_snapshot_xip(pg_current_snapshot()))::int);
  if p_sello is not distinct from sello then
    return jsonb_build_object('igual', true) || extra;
  end if;
  return jsonb_build_object('sello', sello, 'pedidos', lista) || extra;
end $$;
revoke all on function public.caja_en_vivo(text, timestamptz, timestamptz) from public, anon;
grant execute on function public.caja_en_vivo(text, timestamptz, timestamptz) to authenticated;

-- 5) the kitchen screen: its tickets (kitchen.html poll1), in one read ---
-- p_desde: the start of the device's day; a ticket of an earlier day accepted today shows too (as today).
create or replace function public.cocina_en_vivo(p_sello text default null, p_desde timestamptz default null)
returns jsonb language plpgsql stable security invoker set search_path = public, pg_temp as $$
declare
  desde timestamptz := coalesce(p_desde, public.cr_today_start());
  lista jsonb; sello text; extra jsonb;
begin
  -- the owner's off switch (consultas_en_vivo «off», Home): an error on purpose; the page reads as before in the same look
  if coalesce(public.setting('consultas_en_vivo') #>> '{}', 'on') = 'off' then
    raise exception 'consultas_en_vivo: apagada por el dueño (Inicio → Ajustes); la pantalla lee como antes de la 0045';
  end if;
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
  -- besides the list, with no other request: the quiet setting, open or not, and where in the database's history this
  -- read was made: the xmax of its snapshot (a later read never has a smaller one) and, for two reads with the same xmax,
  -- how many transactions were still in progress (nxip: with the same xmax no transaction below it can start later, so
  -- a later read never has more; the same count is the same view). The till drops an older list with the two
  extra := public.consultas_horario()
           || jsonb_build_object('quieto', coalesce(public.setting('consultas_quieto') #>> '{}', 'off') = 'on',
                                 'xmax', pg_snapshot_xmax(pg_current_snapshot())::text::bigint,
                                 'nxip', (select count(*) from pg_snapshot_xip(pg_current_snapshot()))::int);
  if p_sello is not distinct from sello then
    return jsonb_build_object('igual', true) || extra;
  end if;
  return jsonb_build_object('sello', sello, 'comandas', lista) || extra;
end $$;
revoke all on function public.cocina_en_vivo(text, timestamptz) from public, anon;
grant execute on function public.cocina_en_vivo(text, timestamptz) to authenticated;

select canopy.migration_end(45, 'menos_consultas');
notify pgrst, 'reload schema';
