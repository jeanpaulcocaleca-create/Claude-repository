-- =====================================================================================================
-- Canopy OS · VENTAS EN PAPEL: QUÉ SE REGISTRÓ, QUIÉN, Y QUÉ FALTA EN LOS LIBROS (SOLO LECTURA: no cambia nada) · v4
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
--               positivo es un débito y uno negativo un crédito); el mes de ese día abierto o cerrado. Un día anterior al
--               primer día de la contabilidad dice «antes_de_los_libros» (va en el asiento de apertura, no se asienta).
--               «ajustes_por_conteo_crc»: lo que un conteo físico guardado después de la venta ya había encontrado; el
--               costo de la venta queda en su día y un ajuste con la fecha en que se digitó la nota lo devuelve al
--               inventario («conteos y ajustes»), para no descontarlo dos veces
--   notas       cada nota: número, día y hora, forma de pago, total, productos, quién cobró según la nota (sin verificar),
--               quién la digitó y qué encargado la aprobó con su PIN, cuándo, el recibo, las marcas que le puso el
--               servidor, si se anuló (y por qué), los ajustes por un conteo posterior, y las ventas parecidas que la página
--               mostró y el encargado confirmó que eran otras («parecidas_confirmadas»)
--   caja_con_numero  cada venta de Caja (vigente, desde el primer día permitido) cuyo «Nombre o mesa» o nota parece un número
--               de nota en cualquier forma («P24-001», «Nota P24 1», «24-001»): la nota que sería y si esa nota también se
--               registró desde el papel («posible_doble»: la misma venta contaría dos veces; la decide el contador)
--   caja_subida_despues  cada venta de Caja (vigente) de un día con notas que llegó al servidor DESPUÉS de que se registró
--               la primera nota de ese día (una caja que la tenía guardada sin internet y la subió tarde): cuándo se marcó,
--               cuándo subió, y al lado las notas vigentes de ese día que se le parecen (mismo total y forma de pago a menos
--               de una hora, o los mismos productos con el mismo total y forma de pago, a cualquier hora del día). Si una
--               nota es la misma venta, contaría dos veces («posible_doble»; la decide el contador con el papel). Una nota
--               sale de esa lista solo si la página le mostró al encargado ESTA venta como parecida a ESA nota y él confirmó
--               que era otra venta: la bitácora guarda las dos cosas (la nota negada «parecida a otra venta» con esta venta
--               en su lista, y la nota registrada con esta venta entre sus «parecidas_confirmadas»). Que la nota se haya
--               registrado después de que la venta subiera no basta: la página busca parecidas con reglas más estrechas que
--               este informe (a menos de una hora; con los mismos productos, solo una venta marcada más de una hora después
--               de la nota) y muestra 12 como mucho. Si el encargado corrigió el número de la nota después de que la
--               página le mostró la lista, la nota negada quedó con el número de antes: la venta sigue con
--               «posible_doble» true y el contador la decide con el papel
--   rechazadas  cada nota que la página no registró, con el PIN correcto, y por qué (ya estaba, ya digitada en Caja,
--               parecida a una venta del sistema sin confirmar, día fuera de lo permitido…)
--   bitacora    los cambios del interruptor y cuántas veces se abrió la página
-- Qué NO puede decir: las notas que nadie digitó todavía; si una nota repite una venta que subió una caja con otro total u
--   otra forma de pago (caja_subida_despues lista esa venta, pero sin notas parecidas: eso lo dice el cotejo contra el
--   papel); ni una nota digitada en Caja sin su número después del día siguiente a los permitidos (eso lo dice el equipo:
--   docs/ACTIVACION-VENTAS-PAPEL.md §3).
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
inicio as (select public._papel_ledger_start() as dia),
porque(w, txt) as (values ('system', 'venta del sistema ese día, mismo total y forma de pago, a menos de una hora'),
  ('same_number', 'otra nota con el mismo número y otra letra'), ('paper', 'otra nota de ese día, mismo total y forma de pago, a menos de una hora'),
  ('typed_later', 'venta de Caja digitada después con los mismos productos, total y forma de pago'),
  ('label', 'venta de Caja con el número de la nota en «Nombre o mesa»')),
pago(metodo, nombre) as (values ('cash_crc', 'efectivo'), ('cash_usd', 'dólares'), ('card', 'tarjeta'), ('sinpe', 'SINPE'), ('other', 'otro')),
motivo(e, txt) as (values
  ('already', 'ya estaba registrada (ese número ya lo tiene otra nota)'), ('typed_in_caja', 'ya digitada en Caja con ese número en «Nombre o mesa»'),
  ('similar', 'parecida a otra venta (del sistema, otra nota, una venta de Caja digitada después o con el número en «Nombre o mesa»): no se confirmó'),
  ('not_past', 'día de hoy o futuro'), ('outside_window', 'día fuera de los permitidos'), ('number_day_mismatch', 'el número no lleva el día de la nota'),
  ('register_open', 'la caja de ese día seguía abierta'), ('bad_number', 'número de nota no válido'), ('bad_day', 'día no válido'),
  ('bad_time', 'hora no válida'), ('bad_method', 'forma de pago no válida'), ('no_lines', 'sin productos'), ('too_many', 'más de 40 líneas'),
  ('bad_line', 'cantidad o precio no válido'), ('unknown_item', 'producto que ya no está en el menú'), ('bad_total', 'total no válido'),
  ('total_mismatch', 'el total de la página no coincidía con las líneas'), ('unknown_cashier', 'quien cobró no está en el equipo'),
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
    'informe', 'Canopy OS · ventas en papel · solo lectura · v4',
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
      'antes_de_los_libros', d.dia < (select dia from inicio),
      'al_dia', case when d.dia < (select dia from inicio) then null else l.falta = '{}'::jsonb end,
      'falta_en_libros', case when d.dia < (select dia from inicio) then null else l.falta end,
      'mes', (select p.status from acct.periods p where p.id = extract(year from d.dia)::int * 100 + extract(month from d.dia)::int)),
    'ajustes_por_conteo_crc', (select round(coalesce(sum(-k.qty * coalesce(k.unit_cost, 0)), 0), 2) from public.paper_note_stock_skips k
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
    'ajustes_por_conteo', (select json_agg(json_build_object('de', case k.kind when 'sale' then 'la venta' else 'la anulación' end, 'ingrediente', si.name,
                                                             'devuelto', -k.qty, 'costo_crc', round(-k.qty * coalesce(k.unit_cost, 0), 2),
                                                             'conteo_del', (k.count_at at time zone 'America/Costa_Rica')::date,
                                                             'ajuste_del', (k.at at time zone 'America/Costa_Rica')::date) order by k.id)
                             from public.paper_note_stock_skips k join public.stock_items si on si.id = k.item_id where k.order_id = pn.order_id),
    'parecidas_confirmadas', (select json_agg(json_build_object('por_que', coalesce((select txt from porque where w = x ->> 'why'), x ->> 'why'),
                                                                'venta', (x ->> 'day') || ' ' || (x ->> 'time') || ' · recibo ' || coalesce(x ->> 'receipt_no', '?')
                                                                         || ' · ₡' || (x ->> 'total_crc') || coalesce(' · ' || (x ->> 'paper'), '')
                                                                         || coalesce(' · «' || (x ->> 'label') || '»', '')))
                                from public.audit_log a, jsonb_array_elements(a.details -> 'similar') x
                               where a.action = 'papel_venta' and a.target_id = pn.order_id::text and jsonb_typeof(a.details -> 'similar') = 'array')
  ) order by pn.business_date, pn.number), '[]'::json) as v
    from public.paper_notes pn left join public.orders o on o.id = pn.order_id
),
s_caja as (
  select coalesce(json_agg(json_build_object(
    'dia', o.business_date, 'digitada', to_char(o.created_at at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI'), 'recibo', o.receipt_no,
    'aparato', o.station, 'forma', coalesce((select nombre from pago where metodo = o.payment_method), o.payment_method), 'total', o.total_crc,
    'nombre_o_mesa', o.guest_name,
    'productos', (select string_agg(i.qty || '× ' || i.item_name, ', ' order by i.id) from public.order_items i where i.order_id = o.id),
    'nota_que_seria', g.num,
    'nota_registrada', (select pn.number || ' · ' || pn.business_date || ' ' || to_char(pn.sold_at at time zone 'America/Costa_Rica', 'HH24:MI') || ' · ₡' || pn.total_crc
                          from public.paper_notes pn where pn.number = g.num),
    'posible_doble', exists (select 1 from public.paper_notes pn join public.orders po on po.id = pn.order_id
                              where pn.number = g.num and po.voided_at is null)
  ) order by o.created_at), '[]'::json) as v
    from public.orders o
    cross join lateral (select lower(coalesce(o.guest_name, '') || ' ' || coalesce(o.notes, '')) as t) tx
    cross join lateral (select coalesce(regexp_match(tx.t, '(^|[^0-9a-z])p[[:space:].#/-]*([0-9]{1,2})[[:space:].#/-]*([0-9]{1,4})([^0-9]|$)'),
                                        regexp_match(tx.t, '(^|[^0-9a-z])()([0-9]{1,2})[-/]([0-9]{1,4})([^0-9]|$)')) as m) mm
    cross join lateral (select case when mm.m is null then null
                                    when mm.m[2] <> '' then 'P' || lpad(mm.m[2], 2, '0') || '-' || lpad(ltrim(mm.m[3], '0'), 3, '0')
                                    else 'P' || lpad(mm.m[3], 2, '0') || '-' || lpad(ltrim(mm.m[4], '0'), 3, '0') end as num) g
   where mm.m is not null and o.voided_at is null and o.refund_of is null and o.part_of is null
     and not exists (select 1 from public.paper_notes pn where pn.order_id = o.id)
     and o.created_at >= coalesce((select public.cr_day_start(min(x.dia)) from dias x), now())
),
-- sales of the tills on a day with notes that reached the server after that day's first note was registered (kept on a
-- device and uploaded late): the page could not show them as look-alikes when the earlier notes went in. Next to each, the
-- standing notes of that day with the same total and method, within an hour or with the same products at any hour. A note
-- is left out only when the page showed THIS sale for THAT note and the manager confirmed another sale: the sale is in the
-- look-alikes papel_registrar answered for that number (audit papel_rechazada, error «similar») AND in those it recorded
-- with the note (audit papel_venta, details.similar). Not by time: a note registered after the sale arrived may never have
-- shown it (the page's rules are narrower: «system» within an hour, «typed_later» only for a sale rung more than an hour
-- after the note; and it shows at most 12)
s_subida as (
  select coalesce(json_agg(json_build_object(
    'dia', o.business_date, 'marcada', to_char(coalesce(o.rung_at, o.created_at) at time zone 'America/Costa_Rica', 'HH24:MI'),
    'subio', to_char(o.received_at at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI'),
    'primera_nota_registrada', to_char(pr.primera at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI'),
    'recibo', o.receipt_no, 'aparato', o.station, 'forma', coalesce((select nombre from pago where metodo = o.payment_method), o.payment_method),
    'total', o.total_crc,
    'productos', (select string_agg(i.qty || '× ' || i.item_name, ', ' order by i.id) from public.order_items i where i.order_id = o.id),
    'marcas', o.flags,
    'notas_parecidas', coalesce(pa.notas, '[]'::json),
    'posible_doble', pa.notas is not null
  ) order by o.business_date, coalesce(o.rung_at, o.created_at), o.id), '[]'::json) as v
    from public.orders o
    join (select business_date as dia, min(entered_at) as primera from public.paper_notes group by business_date) pr on pr.dia = o.business_date
    cross join lateral (select (select string_agg(k || '×' || n, ' + ' order by k)
                                  from (select lower(i.item_name) as k, sum(i.qty) as n from public.order_items i where i.order_id = o.id group by 1) t) as llave) ll
    cross join lateral (
      select json_agg(json_build_object('numero', x.number, 'hora', to_char(x.sold_at at time zone 'America/Costa_Rica', 'HH24:MI'), 'total', x.total_crc,
                                        'productos', x.productos, 'registrada', to_char(x.entered_at at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI'),
                                        'por_que', concat_ws(' · ', case when x.cerca then 'mismo total y forma de pago, a menos de una hora' end,
                                                                    case when x.mismos then 'mismos productos, total y forma de pago' end))
                      order by x.sold_at, x.number) as notas
        from (select z.* from (
              select pn.number, pn.sold_at, pn.total_crc, pn.entered_at,
                     (select string_agg((y ->> 'qty') || '× ' || (y ->> 'name'), ', ') from jsonb_array_elements(pn.lines) y) as productos,
                     pn.sold_at between coalesce(o.rung_at, o.created_at) - interval '60 minutes' and coalesce(o.rung_at, o.created_at) + interval '60 minutes' as cerca,
                     (select string_agg(k || '×' || n, ' + ' order by k)
                        from (select lower(y ->> 'name') as k, sum((y ->> 'qty')::int) as n from jsonb_array_elements(pn.lines) y group by 1) t) = ll.llave as mismos
                from public.paper_notes pn join public.orders po on po.id = pn.order_id
               where pn.business_date = o.business_date and po.voided_at is null and pn.total_crc = o.total_crc and pn.payment_method = o.payment_method
                 and not (exists (select 1 from public.audit_log a
                                   where a.action = 'papel_venta' and a.target_id = pn.order_id::text
                                     and a.details -> 'similar' @> jsonb_build_array(jsonb_build_object('order_id', o.id)))
                          and exists (select 1 from public.audit_log a
                                       where a.action = 'papel_rechazada' and a.target_id = pn.number and a.details ->> 'error' = 'similar'
                                         and a.details -> 'similar' @> jsonb_build_array(jsonb_build_object('order_id', o.id))))) z
               where z.cerca or z.mismos order by z.sold_at, z.number limit 10) x) pa
   where o.received_at > pr.primera
     and o.voided_at is null and coalesce(o.paid, true) and o.part_of is null and o.refund_of is null and o.refunded_at is null
     and coalesce(o.status, '') <> 'cancelled'
     and not exists (select 1 from public.orders x where x.refund_of = o.id and x.voided_at is null)
     and not exists (select 1 from public.paper_notes pn where pn.order_id = o.id)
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
                         'caja_con_numero', (select v from s_caja), 'caja_subida_despues', (select v from s_subida), 'rechazadas', (select v from s_rechazadas),
                         'bitacora', (select v from s_bitacora))::text as ventas_papel;
