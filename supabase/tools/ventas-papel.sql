-- =====================================================================================================
-- Canopy OS · VENTAS EN PAPEL: QUÉ SE REGISTRÓ, QUIÉN, Y QUÉ FALTA EN LOS LIBROS (SOLO LECTURA: no cambia nada) · v1
-- Supabase → SQL Editor → New query → pegar TODO → Run. Resultado: UNA celda ("ventas_papel").
-- Pegue en una ventana nueva y vacía, sin dejar texto seleccionado y sin cambiar el rol del editor (postgres).
-- Clic derecho en la celda → Copy cell, y péguela en un archivo o en el chat. Se puede correr las veces que haga falta:
-- antes de registrar (los días y lo que el sistema ya tiene), durante, y al final, antes y después de que el contador
-- asiente. Requiere la migración 0041. Todas las horas son de Costa Rica.
-- No cambia nada: solo lee. No guarda, no borra, no corrige y no asienta nada, y no detiene a las cajas mientras corre.
--
-- Qué muestra (docs/ACTIVACION-VENTAS-PAPEL.md):
--   info        "solo_lectura": "on" (la prueba de que esta consulta no podía cambiar nada), la migración de la base y el
--               interruptor: encendido o no, los días permitidos, quién aprobó (el contador), cuándo y quién lo cambió
--   dias        un renglón por día permitido (y por cualquier otro día con notas): la caja de ese día (sin caja,
--               ABIERTA, cerrada), lo registrado desde el papel por forma de pago (notas vigentes y anuladas), lo demás
--               que el sistema tiene ese día por forma de pago, y los libros: cuántos asientos tiene el día y si ya
--               coinciden con lo que el día tiene ahora («al_dia») o qué cuentas faltan («falta_en_libros»: un número
--               positivo es un débito y uno negativo un crédito); el mes de ese día abierto o cerrado
--   notas       cada nota: número, día y hora, forma de pago, total, productos, quién cobró según la nota (sin verificar),
--               quién la digitó y qué encargado la aprobó con su PIN, cuándo, el recibo, las marcas que le puso el
--               servidor, si se anuló (y por qué) y lo que un conteo posterior ya había descontado del inventario
--   rechazadas  cada nota que la página no registró, con el PIN correcto, y por qué (ya estaba, ya digitada en Caja,
--               parecida a una venta del sistema sin confirmar, día fuera de lo permitido…)
--   bitacora    los cambios del interruptor y cuántas veces se abrió la página
-- Qué NO puede decir: las notas que nadie digitó todavía, ni si una nota repite una venta que subió una caja con
--   otro total u otra hora (eso lo dice el cotejo contra el papel, en la página).
-- Contiene montos, productos y nombres del equipo y del contador. No muestra PIN, contraseñas, claves ni tokens; el correo de
-- quien cambió el interruptor se tapa.
-- No cambie nada.
-- =====================================================================================================
-- Primero: la base misma rechaza cualquier cambio dentro de esta consulta (todo lo pegado corre como una sola transacción
-- de solo lectura). Después: el formato de las fechas, solo para esta consulta.
set transaction read only;
set local datestyle = 'ISO, MDY';
do $$ begin
  if not exists (select 1 from canopy.migrations where version = 41) then
    raise exception 'La migración 0041 no está aplicada: todavía no hay ventas en papel que mostrar. No se cambió nada.';
  end if;
end $$;
with
sw as (select * from public.paper_sales_switch where id = 1),
-- the days: those the switch allows (as it stands) and any other day that has a note
dias as (
  select d::date as dia from sw, generate_series(sw.from_day, sw.to_day, interval '1 day') d where sw.from_day is not null
  union
  select business_date from public.paper_notes
),
pago(metodo, nombre) as (values ('cash_crc', 'efectivo'), ('cash_usd', 'dólares'), ('card', 'tarjeta'), ('sinpe', 'SINPE'), ('other', 'otro')),
motivo(e, txt) as (values
  ('already', 'ya estaba registrada (ese número ya lo tiene otra nota)'), ('typed_in_caja', 'ya digitada en Caja con ese número en «Nombre o mesa»'),
  ('similar', 'parecida a una venta del sistema (mismo total y forma de pago, a menos de una hora): no se confirmó'),
  ('not_past', 'día de hoy o futuro'), ('outside_window', 'día fuera de los permitidos'), ('number_day_mismatch', 'el número no lleva el día de la nota'),
  ('register_open', 'la caja de ese día seguía abierta'), ('bad_number', 'número de nota no válido'), ('bad_day', 'día no válido'),
  ('bad_time', 'hora no válida'), ('bad_method', 'forma de pago no válida'), ('no_lines', 'sin productos'), ('too_many', 'más de 40 líneas'),
  ('bad_line', 'cantidad o precio no válido'), ('unknown_item', 'producto que ya no está en el menú'), ('bad_total', 'total no válido'),
  ('total_mismatch', 'el total de la página no coincidía con las líneas'), ('unknown_cashier', 'quien cobró ya no está activo'),
  ('bad_payload', 'envío no válido')),
-- what the books should hold for each day now, against what was posted for it (as acct.post_day computes it)
libros as (
  select d.dia, coalesce(jsonb_object_agg(x.account, x.falta) filter (where x.account is not null), '{}'::jsonb) as falta
    from dias d
    left join lateral (
      select coalesce(t.account, po.account) as account, coalesce(t.amount, 0) - coalesce(po.amount, 0) as falta
        from (select account, amount from acct.day_target(d.dia)) t
        full join (select l.account, sum(l.debit - l.credit) as amount from acct.lines l join acct.entries e on e.id = l.entry_id
                    where e.source = 'day' and e.source_key like 'day:' || d.dia || ':%' group by l.account) po on po.account = t.account
       where coalesce(t.amount, 0) <> coalesce(po.amount, 0)) x on true
   group by d.dia
),
s_info as (
  select json_build_object(
    'informe', 'Canopy OS · ventas en papel · solo lectura · v1',
    'generado', to_char(now() at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI'),
    'solo_lectura', current_setting('transaction_read_only'),
    'migracion', (select max(version) from canopy.migrations),
    'interruptor', (select json_build_object('encendido', coalesce(sw.is_on, false), 'desde', sw.from_day, 'hasta', sw.to_day,
                                             'aprobo_el_contador', sw.accountant_name, 'aprobado_el', sw.approved_on, 'donde_consta', sw.reference,
                                             'cambiado_por', regexp_replace(sw.changed_by, '[^ ]+@[^ ]+', '(correo tapado)', 'g'),
                                             'cambiado', to_char(sw.changed_at at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI')) from sw),
    'notas_vigentes', (select count(*) from public.paper_notes pn join public.orders o on o.id = pn.order_id where o.voided_at is null),
    'notas_anuladas', (select count(*) from public.paper_notes pn join public.orders o on o.id = pn.order_id where o.voided_at is not null),
    'total_vigente_crc', (select coalesce(sum(pn.total_crc), 0) from public.paper_notes pn join public.orders o on o.id = pn.order_id where o.voided_at is null)) as v
),
s_dias as (
  select coalesce(json_agg(json_build_object(
    'dia', d.dia,
    'caja', case when r.id is null then 'sin caja' when r.closed_at is null then 'ABIERTA'
                 else 'cerrada ' || to_char(r.closed_at at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') end,
    'papel', (select json_build_object('notas', count(*) filter (where o.voided_at is null), 'anuladas', count(*) filter (where o.voided_at is not null),
                                       'efectivo', coalesce(sum(o.total_crc) filter (where o.voided_at is null and o.payment_method = 'cash_crc'), 0),
                                       'tarjeta', coalesce(sum(o.total_crc) filter (where o.voided_at is null and o.payment_method = 'card'), 0),
                                       'sinpe', coalesce(sum(o.total_crc) filter (where o.voided_at is null and o.payment_method = 'sinpe'), 0),
                                       'total', coalesce(sum(o.total_crc) filter (where o.voided_at is null), 0),
                                       'registraron', (select string_agg(distinct pn2.entered_by, ', ') from public.paper_notes pn2 where pn2.business_date = d.dia),
                                       'aprobaron', (select string_agg(distinct pn2.approved_name, ', ') from public.paper_notes pn2 where pn2.business_date = d.dia))
                from public.paper_notes pn join public.orders o on o.id = pn.order_id where pn.business_date = d.dia),
    'sistema', (select json_build_object('ventas', count(*),
                                         'efectivo', coalesce(sum(o.total_crc) filter (where o.payment_method = 'cash_crc'), 0),
                                         'dolares_en_colones', coalesce(sum(o.total_crc) filter (where o.payment_method = 'cash_usd'), 0),
                                         'tarjeta', coalesce(sum(o.total_crc) filter (where o.payment_method = 'card'), 0),
                                         'sinpe', coalesce(sum(o.total_crc) filter (where o.payment_method = 'sinpe'), 0),
                                         'otro', coalesce(sum(o.total_crc) filter (where o.payment_method not in ('cash_crc', 'cash_usd', 'card', 'sinpe')), 0),
                                         'total', coalesce(sum(o.total_crc), 0))
                  from public.orders o
                 where o.business_date = d.dia and o.voided_at is null and coalesce(o.paid, true)
                   and not exists (select 1 from public.paper_notes pn where pn.order_id = o.id)),
    'libros', json_build_object(
      'asientos', (select coalesce(json_agg(json_build_object('n', e.entry_no, 'fecha', e.date, 'memo', e.memo) order by e.id), '[]'::json)
                     from acct.entries e where e.source = 'day' and e.source_key like 'day:' || d.dia || ':%'),
      'al_dia', l.falta = '{}'::jsonb,
      'falta_en_libros', l.falta,
      'mes', (select p.status from acct.periods p where p.id = extract(year from d.dia)::int * 100 + extract(month from d.dia)::int)),
    'inventario_ya_contado_crc', (select round(coalesce(sum(-k.qty * coalesce(k.unit_cost, 0)), 0), 2) from public.paper_note_stock_skips k
                                    join public.paper_notes pn on pn.order_id = k.order_id where pn.business_date = d.dia)
  ) order by d.dia), '[]'::json) as v
    from dias d left join public.register_days r on r.business_date = d.dia left join libros l on l.dia = d.dia
),
s_notas as (
  select coalesce(json_agg(json_build_object(
    'numero', pn.number, 'dia', pn.business_date, 'hora', to_char(pn.sold_at at time zone 'America/Costa_Rica', 'HH24:MI'),
    'forma', (select nombre from pago where metodo = pn.payment_method), 'total', pn.total_crc,
    'productos', (select string_agg((x ->> 'qty') || '× ' || (x ->> 'name') || ' a ₡' || (x ->> 'price_crc'), ', ') from jsonb_array_elements(pn.lines) x),
    'cobro_segun_la_nota', pn.cashier_name, 'digito', pn.entered_by, 'aprobo', pn.approved_name,
    'registrada', to_char(pn.entered_at at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI'), 'aparato', pn.station,
    'recibo', o.receipt_no, 'marcas', o.flags,
    'anulada', case when o.voided_at is null then null
                    else to_char(o.voided_at at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') || ' · ' || coalesce(o.void_reason, '') end,
    'inventario_ya_contado', (select json_agg(json_build_object('ingrediente', si.name, 'cantidad', -k.qty, 'costo_crc', round(-k.qty * coalesce(k.unit_cost, 0), 2),
                                                                'conteo_del', (k.count_at at time zone 'America/Costa_Rica')::date) order by si.name)
                                from public.paper_note_stock_skips k join public.stock_items si on si.id = k.item_id where k.order_id = pn.order_id)
  ) order by pn.business_date, pn.number), '[]'::json) as v
    from public.paper_notes pn left join public.orders o on o.id = pn.order_id
),
s_rechazadas as (
  select coalesce(json_agg(json_build_object(
    'cuando', to_char(a.at at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI'), 'numero', a.target_id,
    'dia', a.details ->> 'day', 'hora', a.details ->> 'time', 'motivo', coalesce((select txt from motivo where e = a.details ->> 'error'), a.details ->> 'error'),
    'venta_que_ya_lo_tiene', case when a.details -> 'existing' is not null and jsonb_typeof(a.details -> 'existing') = 'object'
                                  then (a.details #>> '{existing,day}') || ' ' || (a.details #>> '{existing,time}') || ' · recibo ' || coalesce(a.details #>> '{existing,receipt_no}', '?')
                                       || ' · ₡' || coalesce(a.details #>> '{existing,total_crc}', '?') end,
    'encargado', a.manager_name
  ) order by a.at, a.id), '[]'::json) as v
    from public.audit_log a where a.action = 'papel_rechazada'
),
s_bitacora as (
  select json_build_object(
    'interruptor', (select coalesce(json_agg(json_build_object('cuando', to_char(a.at at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI'), 'quien', regexp_replace(a.manager_name, '[^ ]+@[^ ]+', '(correo tapado)', 'g'), 'que', a.summary)
                                             order by a.at, a.id), '[]'::json) from public.audit_log a where a.action = 'papel_interruptor'),
    'aperturas_de_la_pagina', (select count(*) from public.audit_log a where a.action = 'papel_abrir'),
    'anulaciones', (select count(*) from public.audit_log a where a.action = 'papel_anular')) as v
)
select json_build_object('info', (select v from s_info), 'dias', (select v from s_dias), 'notas', (select v from s_notas),
                         'rechazadas', (select v from s_rechazadas), 'bitacora', (select v from s_bitacora))::text as ventas_papel;
