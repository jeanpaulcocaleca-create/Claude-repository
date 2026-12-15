-- =====================================================================================================
-- Canopy OS · INFORME DE RECUPERACIÓN TRAS UNA INTERRUPCIÓN DEL SERVICIO (SOLO LECTURA: no cambia nada) · v3
-- Supabase → SQL Editor → New query → pegar TODO → Run. Resultado: UNA celda ("recuperacion").
-- Pegue en una ventana nueva y vacía, sin dejar texto seleccionado y sin cambiar el rol del editor (postgres).
-- Clic derecho en la celda → Copy cell, y péguela en un archivo o en el chat. Se puede correr las veces que haga
-- falta (antes de que las cajas vuelvan a ingresar, después de que suban sus ventas, y al final): cada vez muestra
-- cómo está la base en ese momento. Requiere la migración 0037 o posterior; sirve igual con o sin la 0038, la
-- 0039 y la 0040. Todas las horas son de Costa Rica.
-- No cambia nada: solo lee. No guarda, no borra, no corrige y no asienta nada, y no detiene a las cajas mientras
-- corre. Si algo falla sale un mensaje de error y la base queda exactamente igual.
--
-- Cómo leer cada parte, en una línea:
--   info                    debe decir "solo_lectura": "on"; "migracion" dice hasta cuál migración llega esta base
--   a_corte                 cuándo se cortó el servicio, cuándo volvió y qué ventas guardó cada caja mientras tanto
--   b_ventas                una línea por día (caja, cobros, total) y las ventas que YA subieron de los aparatos
--   c_duplicados            ventas iguales casi seguidas: se revisan ANTES de cerrar la caja del día del corte
--   d_contabilidad          días ya asentados a los que ahora les falta algo, días por asentar y estado del mes
--   e_reloj_de_marcas       turnos sin salida, turnos de muchas horas y quién tiene sus horas del corte en papel
--   f_operacion_pendiente   cajas de días anteriores sin cerrar, pedidos de cocina y cuentas abiertas que quedaron
--   g_respaldos_de_la_base  última copia buena, color de la tarjeta de Inicio, noches con respaldo fallido o sin él
--
-- Qué muestra de los últimos 45 días y hoy (el detalle de cada parte):
--   info                    cuándo se generó, la migración de la base, y "solo_lectura": "on" (la prueba de que
--                           esta consulta no podía cambiar nada)
--   a_corte                 CUÁNDO FUE EL CORTE. El último cambio que el servidor aceptó antes del silencio y el
--                           primero después; la primera venta que un aparato marcó y ya no pudo subir (la
--                           restricción empezó entre el último cambio aceptado y esa venta); qué ventas quedaron
--                           guardadas en cada caja y cuándo llegaron; y lo mismo por tipo de cambio (ventas, marcas
--                           del Reloj, inventario, bitácora, caja, fotos, ingresos de las cuentas…). «Lo que no
--                           pasa por la API» (respaldo nocturno, tipo de cambio) dice si la base seguía viva
--                           durante el corte. El corte se busca solo entre los silencios de más de 18 horas sin
--                           ningún cambio aceptado: primero el que tiene ventas marcadas dentro que subieron
--                           después (las guardadas en los aparatos), si no el que sigue hasta ahora, si no el más
--                           reciente. Un cambio suelto en medio de un silencio (algo pegado en el SQL Editor
--                           durante el corte) no lo parte: sale aparte. Si el café cerró un día entero y el
--                           informe toma ese silencio, o el corte duró menos de 18 horas, fije el corte a mano
--                           en las líneas ▶ (las dos: desde y hasta)
--   b_ventas                una línea por día de caja: caja (sin caja / ABIERTA / cerrada), cobros, total, por
--                           forma de pago, cuántas llegaron tarde (late_sync) o después del cierre (after_close),
--                           otros avisos, anuladas, y lo que el cierre guardó. Después, la lista de ventas que
--                           estuvieron guardadas en un aparato (llegaron más de 12 horas después de marcarse, o
--                           se marcaron durante el corte y subieron después). Táchelas contra el papel ANTES de
--                           digitar ventas de papel: esas ya están en el sistema. Aparte, por día, las que
--                           esperaron en un aparato entre 30 minutos y 12 horas (la pista de un corte corto)
--   c_duplicados            ventas pagadas con los mismos productos, el mismo total y la misma forma de pago,
--                           marcadas con pocos minutos de diferencia. Son CANDIDATAS para que un encargado las
--                           revise, no una prueba: dos clientes pueden pedir lo mismo. Una repetida de verdad
--                           nunca se borra: se ANULA con el PIN del encargado mientras la caja de ese día siga
--                           abierta; si la caja de ese día ya se cerró, el servidor no deja anularla y se
--                           DEVUELVE HOY (la devolución queda en las ventas de hoy). Por eso esta lista se revisa
--                           ANTES de cerrar la caja del día del corte. Las ya devueltas no vuelven a salir
--   d_contabilidad          días ya asentados cuyo asiento no coincide con lo que el día tiene ahora (llegaron
--                           ventas o movimientos después de asentarlo), días por asentar, los pendientes que lista
--                           la página de Contabilidad, y el estado del mes
--   e_reloj_de_marcas       turnos abiertos ahora, turnos de más de 16 horas, personas con marcas antes del corte
--                           y ninguna durante el corte (sus horas están en papel), correcciones ya hechas y
--                           períodos de pago aprobados
--   f_operacion_pendiente   cajas de días anteriores sin cerrar (con lo que ese día tiene ahora), la caja de hoy,
--                           pedidos de cocina de días anteriores sin terminar y cuentas abiertas de días anteriores
--   g_respaldos_de_la_base  la última copia verificada, el color que mostraría la tarjeta Respaldos de Inicio, la
--                           última racha de corridas fallidas, las noches sin ninguna corrida, y las últimas
--                           corridas del respaldo una por una (bien / FALLÓ, con el texto del detalle)
--
-- Qué NO puede decir: las ventas que quedaron solo en papel; las marcas del Reloj que se intentaron durante el
-- corte (no se guardaron en ningún lado); lo que todavía está guardado en un aparato que no ha vuelto a ingresar
-- (eso solo se ve en la pantalla de cada Caja: «N sin guardar todavía»); ni la hora exacta en que empezó la
-- restricción (esa está en Supabase → Usage / Logs). Tampoco distingue una venta de papel digitada después de una
-- venta nueva, ni ve una venta repetida si se marcó con más minutos de diferencia que los de la línea ▶.
--
-- Contiene montos de ventas, nombres del equipo, nombres de cuentas abiertas y números de recibo. No muestra PIN,
-- correos, contraseñas, claves ni tokens: de las cuentas de ingreso (auth) lee solo horas (cuándo se inició o se
-- renovó una sesión), y el correo de quien cerró o abrió un mes se tapa. El detalle de un respaldo fallido sale
-- tal como lo guardó el respaldo (puede traer el nombre del servidor). Las partes que dependen de tablas
-- opcionales usan query_to_xml solo para leer.
-- No cambie nada salvo, si se lo piden, las cuatro líneas marcadas con ▶.
-- =====================================================================================================
-- Primero: la base misma rechaza cualquier cambio dentro de esta consulta (todo lo pegado corre como una sola
-- transacción de solo lectura). La segunda línea solo le dice al planificador, y solo para esta consulta, que no
-- compile la consulta antes de correrla: con mucha historia esa compilación tarda más que la consulta misma.
-- La tercera fija, también solo para esta consulta, el formato de las fechas (AAAA-MM-DD, el que Supabase trae):
-- así el informe sale igual aunque la sesión tuviera otro formato.
set transaction read only;
set local jit = off;
set local datestyle = 'ISO, MDY';
with
p as (
  -- Por qué 45 días (antes 14): el corte del martes 24 de noviembre de 2026 tiene que seguir a la vista mientras se
  -- recupera. Con 45, el informe ve el 24 de noviembre hasta el viernes 8 de enero de 2027; con 14 lo vio solo hasta
  -- el martes 8 de diciembre de 2026. El corte (a_corte) se busca siempre en los últimos 45 días, con este número o con
  -- otro. Para mirar menos días, cambie solo el número de la línea ▶ de abajo.
  select 45         as dias,               -- ▶ cuántos días hacia atrás mirar, además de hoy
         5          as minutos_iguales,    -- ▶ c_duplicados: ventas iguales marcadas con hasta estos minutos entre una y otra
         null::text as corte_desde,        -- ▶ normalmente null: el informe busca el corte solo. Para fijarlo a mano,
         null::text as corte_hasta         -- ▶ en hora de Costa Rica: '2026-11-24 15:00' y '2026-11-29 15:26'
),
h as (
  select now() as ahora,
         (now() at time zone 'America/Costa_Rica')::date as hoy,
         (now() at time zone 'America/Costa_Rica')::date - p.dias as dia0,
         ((now() at time zone 'America/Costa_Rica')::date - p.dias)::timestamp at time zone 'America/Costa_Rica' as t0,
         (now() at time zone 'America/Costa_Rica')::date::timestamp at time zone 'America/Costa_Rica' as hoy0,
         p.corte_desde::timestamp at time zone 'America/Costa_Rica' as m_desde,
         p.corte_hasta::timestamp at time zone 'America/Costa_Rica' as m_hasta,
         p.dias, p.minutos_iguales
    from p
),
dsem(n, nombre) as (values (0, 'dom'), (1, 'lun'), (2, 'mar'), (3, 'mié'), (4, 'jue'), (5, 'vie'), (6, 'sáb')),
pago(metodo, nombre) as (values ('cash_crc', 'efectivo'), ('cash_usd', 'dólares'), ('card', 'tarjeta'), ('sinpe', 'SINPE'), ('pending', 'pendiente')),

-- ============================== A · cuándo fue el corte ==============================
-- every kind of write with a time the SERVER sets. api = it reaches the database through the public API (PostgREST,
-- Auth, Storage), which is what the restriction refused; the others are written from inside or by direct connection
cand(orden, k, que, esq, tab, col, api) as (values
  (1,  'ventas',           'ventas y cuentas recibidas por el servidor',             'public', 'orders',             'received_at',     true),
  (2,  'anulaciones',      'anulaciones de ventas',                                  'public', 'orders',             'voided_at',       true),
  (3,  'reloj',            'entradas del Reloj (las salidas no guardan hora propia)','public', 'time_entries',       'created_at',      true),
  (4,  'inventario',       'movimientos de inventario',                              'public', 'stock_moves',        'at',              true),
  (5,  'bitacora',         'bitácora de aprobaciones',                               'public', 'audit_log',          'at',              true),
  (6,  'caja_abrir',       'aperturas de caja',                                      'public', 'register_days',      'opened_at',       true),
  (7,  'caja_cerrar',      'cierres de caja',                                        'public', 'register_days',      'closed_at',       true),
  (8,  'caja_gaveta',      'entradas y salidas de la gaveta',                        'public', 'cash_movements',     'at',              true),
  (9,  'efectivo',         'detalle de los pagos en efectivo',                       'public', 'cash_tenders',       'recorded_at',     true),
  (10, 'quien_cobra',      'inicios de «Quién cobra» con PIN',                       'public', 'operator_sessions',  'started_at',      true),
  (11, 'areas_dueno',      'áreas de dueño abiertas con PIN',                        'public', 'access_unlocks',     'created_at',      true),
  (12, 'cuentas_agregados','productos agregados a cuentas abiertas',                 'public', 'tab_adds',           'at',              true),
  (13, 'descuentos',       'descuentos autorizados',                                 'public', 'discount_approvals', 'created_at',      true),
  (14, 'cajas_descuento',  'cajas registradas para descuentos (0038)',               'public', 'discount_tills',     'enrolled_at',     true),
  (15, 'fotos',            'archivos subidos a Storage (fotos, comprobantes)',       'storage','objects',            'created_at',      true),
  (16, 'fotos_cambio',     'archivos de Storage reemplazados',                       'storage','objects',            'updated_at',      true),
  (17, 'menu',             'cambios al menú',                                        'public', 'menu_items',         'updated_at',      true),
  (18, 'pantallas',        'cambios a las pantallas de los clientes',                'public', 'screen_changes',     'at',              true),
  (19, 'ajustes',          'ajustes del sistema',                                    'public', 'settings',           'updated_at',      true),
  (20, 'chat',             'preguntas del chat de la página pública',                'public', 'chat_questions',     'asked_at',        true),
  (21, 'gastos',           'gastos registrados',                                     'public', 'expenses',           'created_at',      true),
  (22, 'asientos',         'asientos contables',                                     'acct',   'entries',            'created_at',      true),
  (23, 'compras',          'entregas de proveedores recibidas',                      'public', 'purchase_receipts',  'received_at',     true),
  (24, 'pedidos_prov',     'pedidos a proveedores creados',                          'public', 'purchase_orders',    'created_at',      true),
  (25, 'facturas_prov',    'facturas de proveedores',                                'public', 'supplier_invoices',  'created_at',      true),
  (26, 'pagos_prov',       'pagos a proveedores',                                    'public', 'supplier_payments',  'created_at',      true),
  (27, 'anticipos_prov',   'pagos de Proveedores antes de la factura (0039)',        'public', 'supplier_advances',  'created_at',      true),
  (28, 'recibe_aqui',      '«Recibe en este aparato» (0039)',                        'public', 'work_sessions',      'started_at',      true),
  (29, 'sesion_inicio',    'ingresos con correo y contraseña (sesiones nuevas)',     'auth',   'sessions',           'created_at',      true),
  (30, 'sesion_renovada',  'última renovación de cada sesión abierta',               'auth',   'sessions',           'refreshed_at',    true),
  (31, 'sesion_tokens',    'renovaciones de sesión de los aparatos',                 'auth',   'refresh_tokens',     'created_at',      true),
  (32, 'sesion_bitacora',  'bitácora de ingresos de Supabase',                       'auth',   'audit_log_entries',  'created_at',      true),
  (33, 'sesion_ultimo',    'último ingreso de cada cuenta',                          'auth',   'users',              'last_sign_in_at', true),
  (34, 'respaldos',        'corridas del respaldo (conexión directa)',               'canopy', 'backup_runs',        'finished_at',     false),
  (35, 'tipo_de_cambio',   'consultas del tipo de cambio (tarea de la base)',        'canopy', 'fx_fetch_log',       'at',              false),
  (36, 'migraciones',      'migraciones aplicadas en el SQL Editor',                 'canopy', 'migrations',         'applied_at',      false)
),
-- the ones that exist here and this account may read (looked up in the catalog: a missing table is skipped, never an error)
usable as (
  select c.*, a.atttypid = 'timestamp'::regtype as sin_zona
    from cand c
    join pg_namespace n on n.nspname = c.esq
    join pg_class r on r.relnamespace = n.oid and r.relname = c.tab and r.relkind in ('r', 'p')
    join pg_attribute a on a.attrelid = r.oid and a.attname = c.col and a.attnum > 0 and not a.attisdropped
   where a.atttypid in ('timestamptz'::regtype, 'timestamp'::regtype)
     and has_schema_privilege(n.oid, 'usage') and has_table_privilege(r.oid, 'select')
),
-- one read of all of them: the silences of more than 18 hours with no write accepted through the API. A stray
-- island (under 30 minutes of writes with more than 18 hours of nothing before and after: a paste in the SQL Editor
-- during the outage writes API-side tables without the API) does not split a silence; it is listed apart. "The
-- outage" is, in this order: the silence with sales rung inside it that were uploaded after it (what the devices
-- had kept), else the one still running, else the most recent; or the one set by hand. Then each kind's last
-- write before it and first write after it
dyn as (
  select convert_from(decode((xpath('/row/j/text()', query_to_xml(format($q$
    with ev as (select k, api, t from (%1$s) u where t is not null and t > now() - interval '45 days' and t <= now()),
    pts0 as (select distinct t from ev where api),
    m1 as (select t, case when t - lag(t) over (order by t) > interval '18 hours' then 1 else 0 end as nueva from pts0),
    m2 as (select t, sum(nueva) over (order by t) as isla from m1),
    isl as (select isla, min(t) as t1, max(t) as t2, count(*) as n from m2 group by isla),
    suelto as (select i.isla, i.t1, i.t2, i.n from isl i
                where i.t2 - i.t1 <= interval '30 minutes' and i.isla > (select min(isla) from isl)
                  and (i.isla < (select max(isla) from isl) or now() - i.t2 > interval '18 hours')),
    pts as (select m.t from m2 m where not exists (select 1 from suelto s where s.isla = m.isla)),
    seq as (select t as desde, lead(t) over (order by t) as hasta from pts),
    sil as (select q.desde, q.hasta, q.abierto,
                   (select count(*) from public.orders o
                     where not q.abierto and o.part_of is null and coalesce(o.rung_at, o.created_at) > q.desde
                       and coalesce(o.rung_at, o.created_at) < q.hasta and o.received_at >= q.hasta) as en_cola
              from (select desde, coalesce(hasta, now()) as hasta, hasta is null as abierto from seq) q
             where q.hasta - q.desde > interval '18 hours' and q.hasta > %2$L::timestamptz),
    corte as (
      select s.desde, s.hasta, s.abierto, false as a_mano,
             case when s.en_cola > 0 then 'cola' when s.abierto then 'abierto' else 'reciente' end as criterio
        from (select * from sil order by (en_cola > 0) desc, en_cola desc, abierto desc, hasta desc limit 1) s
       where %3$L::timestamptz is null
      union all
      select %3$L::timestamptz, coalesce(%4$L::timestamptz, now()), %4$L::timestamptz is null, true, 'mano'
       where %3$L::timestamptz is not null),
    por as (
      select e.k, max(e.t) as ultima,
             max(e.t) filter (where e.t <= c.desde) as antes,
             min(e.t) filter (where e.t >= c.hasta and not c.abierto) as despues,
             count(*) filter (where e.t <= c.desde and e.t > c.desde - interval '7 days') as n_antes,
             count(*) filter (where e.t > c.desde and e.t < c.hasta) as n_durante,
             min(e.t) filter (where e.t > c.desde and e.t < c.hasta) as durante_primera,
             max(e.t) filter (where e.t > c.desde and e.t < c.hasta) as durante_ultima,
             count(*) filter (where e.t >= c.hasta and not c.abierto) as n_despues
        from ev e left join corte c on true
       group by e.k)
    select encode(convert_to(jsonb_build_object(
             'corte', (select to_jsonb(c) from corte c),
             'silencios', (select coalesce(jsonb_agg(to_jsonb(s) order by s.desde), '[]'::jsonb) from sil s),
             'sueltos', (select coalesce(jsonb_agg(jsonb_build_object('t1', s.t1, 't2', s.t2, 'n', s.n,
                                 'tipos', (select jsonb_agg(distinct e.k) from ev e where e.api and e.t between s.t1 and s.t2)) order by s.t1), '[]'::jsonb)
                           from suelto s where s.t2 > %2$L::timestamptz - interval '18 hours'),
             'por', (select coalesce(jsonb_object_agg(x.k, to_jsonb(x)), '{}'::jsonb) from por x))::text, 'UTF8'), 'hex') as j
    $q$,
    (select string_agg(format('select %L::text as k, %L::boolean as api, (%s)::timestamptz as t from %I.%I',
                              u.k, u.api, case when u.sin_zona then format('%I at time zone ''UTC''', u.col) else format('%I', u.col) end,
                              u.esq, u.tab), ' union all ' order by u.orden) from usable u),
    h.t0, h.m_desde, h.m_hasta), false, true, '')))[1]::text, 'hex'), 'UTF8')::jsonb as j
    from h
),
corte as (
  select (d.j #>> '{corte,desde}')::timestamptz as desde, (d.j #>> '{corte,hasta}')::timestamptz as hasta,
         coalesce((d.j #>> '{corte,abierto}')::boolean, false) as abierto,
         coalesce((d.j #>> '{corte,a_mano}')::boolean, false) as a_mano, d.j #>> '{corte,criterio}' as criterio
    from dyn d
),
-- each kind with its numbers, as text in Costa Rica time
tipo as (
  select u.orden, u.api, u.que || ' (' || u.esq || '.' || u.tab || '.' || u.col || ')' as nombre,
         to_char((x.v ->> 'antes')::timestamptz at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI:SS') as antes,
         to_char((x.v ->> 'despues')::timestamptz at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI:SS') as despues,
         to_char((x.v ->> 'ultima')::timestamptz at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI:SS') as ultima,
         to_char((x.v ->> 'durante_primera')::timestamptz at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') as dur1,
         to_char((x.v ->> 'durante_ultima')::timestamptz at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') as dur2,
         (x.v ->> 'n_antes')::int as n_antes, (x.v ->> 'n_durante')::int as n_durante, (x.v ->> 'n_despues')::int as n_despues,
         x.v is not null as hay
    from usable u cross join dyn d cross join lateral (select d.j -> 'por' -> u.k as v) x
),
-- sales rung while nothing was being accepted and uploaded afterwards: what each device had kept
cola as (
  select coalesce(nullif(trim(o.station), ''), case when coalesce(o.source, '') = 'room' then '(habitación)' else '(sin estación)' end) as estacion,
         count(*) as n, coalesce(sum(o.total_crc) filter (where o.voided_at is null and coalesce(o.paid, true)), 0) as crc,
         min(coalesce(o.rung_at, o.created_at)) as primera, max(coalesce(o.rung_at, o.created_at)) as ultima,
         min(o.received_at) as subio_desde, max(o.received_at) as subio_hasta
    from public.orders o cross join corte c
   where c.desde is not null and not c.abierto and o.part_of is null
     and coalesce(o.rung_at, o.created_at) > c.desde and coalesce(o.rung_at, o.created_at) < c.hasta and o.received_at >= c.hasta
   group by 1
),
s_a as (
  select x.n, x.k, x.v
    from corte c cross join lateral (values
    (1, 'hubo_corte', to_jsonb(c.desde is not null)),
    (2, 'como_se_hallo', to_jsonb(case
          when c.desde is null then 'no hay ningún silencio de más de 18 horas en estos días. OJO: un corte de menos de 18 horas (por ejemplo, uno que empezó y terminó el mismo día) este informe NO lo encuentra solo: mire en b_ventas «esperaron_en_un_aparato_de_30_minutos_a_12_horas» y fije el corte a mano en las dos líneas ▶ de arriba'
          when c.a_mano and c.abierto then 'fijado a mano en las líneas ▶ de arriba, SIN hora final (corte_hasta): se toma como si siguiera hasta ahora y no se listan las ventas que subieron después. Escriba también corte_hasta'
          when c.a_mano then 'fijado a mano en las líneas ▶ de arriba'
          when c.criterio = 'cola' then 'buscado solo: el silencio de más de 18 horas sin ningún cambio aceptado por la API dentro del cual se marcaron ventas que subieron después (las que quedaron guardadas en los aparatos)'
          when c.criterio = 'abierto' then 'buscado solo: el silencio de más de 18 horas sin ningún cambio aceptado por la API que sigue hasta ahora'
          else 'buscado solo: el silencio de más de 18 horas más reciente. Ninguno tiene ventas marcadas dentro que hayan subido después: si este no es el corte (un día que el café no abrió), fíjelo a mano en las líneas ▶ de arriba' end)),
    (3, 'ultimo_cambio_aceptado', to_jsonb(to_char(c.desde at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI:SS'))),
    (4, 'primera_venta_que_ya_no_subio', to_jsonb((select to_char(min(q.primera) at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI:SS') from cola q))),
    (5, 'primer_cambio_despues', to_jsonb(case when c.desde is null then null
          when c.abierto then 'todavía ninguno: nadie ha guardado nada desde entonces'
          else to_char(c.hasta at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI:SS') end)),
    (6, 'horas_sin_ningun_cambio', to_jsonb(round((extract(epoch from c.hasta - c.desde) / 3600)::numeric, 1))),
    (7, 'lectura', to_jsonb(case
          when c.desde is null then null
          when (select min(q.primera) from cola q) is not null then
            'el servidor dejó de aceptar cambios después de las ' || to_char(c.desde at time zone 'America/Costa_Rica', 'HH24:MI:SS') || ' del ' || to_char(c.desde at time zone 'America/Costa_Rica', 'YYYY-MM-DD')
            || ' y a más tardar a las ' || (select to_char(min(q.primera) at time zone 'America/Costa_Rica', 'HH24:MI:SS') || ' del ' || to_char(min(q.primera) at time zone 'America/Costa_Rica', 'YYYY-MM-DD') from cola q)
            || ' (la primera venta que un aparato marcó y ya no pudo subir; vale si ese aparato tenía internet). Volvió a aceptar a más tardar en el primer cambio después'
          else 'el servidor dejó de aceptar cambios después del último cambio aceptado. Todavía no ha subido ninguna venta guardada en un aparato, así que el inicio no se puede acotar más' end)),
    (8, 'ventas_que_quedaron_en_los_aparatos', (select coalesce(jsonb_agg(
            q.estacion || ': ' || q.n || case when q.n = 1 then ' venta' else ' ventas' end || ' (₡' || q.crc || ') · marcadas entre '
            || to_char(q.primera at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') || ' y ' || to_char(q.ultima at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI')
            || ' · llegaron al servidor entre ' || to_char(q.subio_desde at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') || ' y '
            || to_char(q.subio_hasta at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') order by q.primera), '[]'::jsonb) from cola q)),
    (9, 'por_tipo_de_cambio', (select coalesce(jsonb_agg(
            t.nombre || ': ' || case when c.desde is null then 'último ' || coalesce(t.ultima, '—')
              else 'último antes ' || coalesce(t.antes, '—') || ' · primero después ' || coalesce(t.despues, '—')
                   || ' · ' || t.n_antes || ' en los 7 días antes · ' || t.n_despues || ' después'
                   || case when t.n_durante > 0 then ' · OJO: ' || t.n_durante || ' dentro del corte' else '' end end
            order by t.orden), '[]'::jsonb) from tipo t where t.api and t.hay)),
    (10, 'lo_que_no_pasa_por_la_api', (select coalesce(jsonb_agg(
            t.nombre || ': ' || case when c.desde is null then 'último ' || coalesce(t.ultima, '—')
              else 'último antes ' || coalesce(t.antes, '—') || ' · DURANTE el corte ' || t.n_durante
                   || case when t.n_durante > 0 then ' (de ' || t.dur1 || ' a ' || t.dur2 || ')' else '' end
                   || ' · primero después ' || coalesce(t.despues, '—') end
            order by t.orden), '[]'::jsonb) from tipo t where not t.api and t.hay)),
    (11, 'todos_los_silencios_de_mas_de_18_horas', (select coalesce(jsonb_agg(
            'de ' || to_char((s ->> 'desde')::timestamptz at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') || ' a '
            || case when (s ->> 'abierto')::boolean then 'ahora (sigue)' else to_char((s ->> 'hasta')::timestamptz at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') end
            || ' · ' || round((extract(epoch from (s ->> 'hasta')::timestamptz - (s ->> 'desde')::timestamptz) / 3600)::numeric, 1) || ' horas'
            || case when (s ->> 'abierto')::boolean then '' else ' · ' || (s ->> 'en_cola') || ' ventas marcadas dentro que subieron después' end
            order by (s ->> 'desde')::timestamptz), '[]'::jsonb)
          from dyn d cross join lateral jsonb_array_elements(d.j -> 'silencios') s)),
    (12, 'cambios_sueltos_dentro_de_un_silencio', (select coalesce(jsonb_agg(
            to_char((s ->> 't1')::timestamptz at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI:SS')
            || case when s ->> 't2' <> s ->> 't1' then ' a ' || to_char((s ->> 't2')::timestamptz at time zone 'America/Costa_Rica', 'HH24:MI:SS') else '' end
            || ' · ' || (s ->> 'n') || ' hora(s) de cambio distintas, con más de 18 horas sin nada antes y después: NO parten el silencio (lo típico: algo pegado en el SQL Editor) · '
            || coalesce((select string_agg(cc.que, ', ' order by cc.orden) from cand cc where s -> 'tipos' ? cc.k), '')
            order by (s ->> 't1')::timestamptz), '[]'::jsonb)
          from dyn d cross join lateral jsonb_array_elements(d.j -> 'sueltos') s)),
    (13, 'tipos_sin_ningun_registro_en_45_dias', (select coalesce(jsonb_agg(t.nombre order by t.orden), '[]'::jsonb) from tipo t where not t.hay)),
    (14, 'tipos_que_esta_base_no_tiene_o_no_deja_leer', (select coalesce(jsonb_agg(cc.esq || '.' || cc.tab || '.' || cc.col order by cc.orden), '[]'::jsonb)
                                            from cand cc where not exists (select 1 from usable u where u.k = cc.k)))
    ) x(n, k, v)
),

-- ============================== B · ventas por día de caja ==============================
dias as (select d::date as d from h cross join lateral generate_series(h.dia0::timestamp, h.hoy::timestamp, interval '1 day') d),
-- what the register close counts: not voided, not waiting for payment (a bill paid in parts counts once per payment)
vent as (
  select coalesce(o.business_date, (o.created_at at time zone 'America/Costa_Rica')::date) as d, o.id, o.total_crc, o.payment_method, o.flags,
         o.refund_of is not null as devolucion
    from public.orders o cross join h
   where o.voided_at is null and coalesce(o.paid, true)
     and coalesce(o.business_date, (o.created_at at time zone 'America/Costa_Rica')::date) >= h.dia0
),
vdia as (
  select v.d, count(*) as n, coalesce(sum(v.total_crc), 0) as crc,
         coalesce(sum(v.total_crc) filter (where v.payment_method = 'cash_crc'), 0) as efectivo,
         coalesce(sum(v.total_crc) filter (where v.payment_method = 'cash_usd'), 0) as dolares,
         coalesce(sum(v.total_crc) filter (where v.payment_method = 'card'), 0) as tarjeta,
         coalesce(sum(v.total_crc) filter (where v.payment_method = 'sinpe'), 0) as sinpe,
         coalesce(sum(v.total_crc) filter (where v.payment_method not in ('cash_crc', 'cash_usd', 'card', 'sinpe')), 0) as otros,
         count(*) filter (where 'late_sync' = any(v.flags)) as tarde_n,
         coalesce(sum(v.total_crc) filter (where 'late_sync' = any(v.flags)), 0) as tarde_crc,
         count(*) filter (where 'after_close' = any(v.flags)) as cierre_n,
         coalesce(sum(v.total_crc) filter (where 'after_close' = any(v.flags)), 0) as cierre_crc,
         count(*) filter (where v.devolucion) as devol_n, coalesce(sum(v.total_crc) filter (where v.devolucion), 0) as devol_crc
    from vent v group by v.d
),
vavisos as (
  select x.d, string_agg(x.aviso || ' ' || x.n, ', ' order by x.aviso) as txt
    from (select v.d, f.aviso, count(*) as n from vent v cross join lateral unnest(v.flags) f(aviso)
           where f.aviso not in ('late_sync', 'after_close') group by v.d, f.aviso) x
   group by x.d
),
anul as (
  select coalesce(o.business_date, (o.created_at at time zone 'America/Costa_Rica')::date) as d, count(*) as n
    from public.orders o cross join h
   where o.voided_at is not null and coalesce(o.business_date, (o.created_at at time zone 'America/Costa_Rica')::date) >= h.dia0
   group by 1
),
-- everything that had been kept on a device: it reached the server more than 12 hours after it was rung, or it was
-- rung inside the outage and arrived after it (a sale of the last morning may be less than 12 hours late)
tarde as (
  select o.id, o.receipt_no, coalesce(o.rung_at, o.created_at) as marcada, o.received_at, o.business_date, o.total_crc, o.payment_method,
         coalesce(nullif(trim(o.station), ''), case when coalesce(o.source, '') = 'room' then '(habitación)' else '(sin estación)' end) as estacion,
         o.flags, o.voided_at is not null as anulada, coalesce(o.paid, true) as pagada,
         o.received_at - coalesce(o.rung_at, o.created_at) > interval '12 hours' as mas_de_12,
         (select string_agg(i.qty || '× ' || i.item_name, ', ' order by i.item_name, i.id) from public.order_items i where i.order_id = o.id) as que
    from public.orders o cross join h cross join corte c
   where o.part_of is null and o.received_at is not null
     and (o.received_at >= h.t0 or coalesce(o.rung_at, o.created_at) >= h.t0)
     and (o.received_at - coalesce(o.rung_at, o.created_at) > interval '12 hours'
          or (c.desde is not null and not c.abierto and coalesce(o.rung_at, o.created_at) > c.desde and coalesce(o.rung_at, o.created_at) < c.hasta and o.received_at >= c.hasta))
),
-- sales that waited on a device between 30 minutes and 12 hours (no late_sync flag): the trace of a short outage
espera as (
  select (coalesce(o.rung_at, o.created_at) at time zone 'America/Costa_Rica')::date as d, count(*) as n,
         coalesce(sum(o.total_crc) filter (where o.voided_at is null and coalesce(o.paid, true)), 0) as crc,
         min(coalesce(o.rung_at, o.created_at)) as m1, max(coalesce(o.rung_at, o.created_at)) as m2, min(o.received_at) as r1, max(o.received_at) as r2
    from public.orders o cross join h
   where o.part_of is null and o.received_at >= h.t0
     and o.received_at - coalesce(o.rung_at, o.created_at) > interval '30 minutes'
     and o.received_at - coalesce(o.rung_at, o.created_at) <= interval '12 hours'
   group by 1
),
s_b as (
  select x.n, x.k, x.v
    from h cross join lateral (values
    (1, 'como_leer', to_jsonb('cobros = lo que cuenta el cierre de caja (ni anuladas ni cuentas sin pagar; una cuenta pagada por partes cuenta una vez por cada pago) · tarde = late_sync: llegó más de 12 horas después de marcarse, cuenta en su propio día · después del cierre = after_close: llegó cuando la caja de su día ya estaba cerrada y NO está en lo que ese cierre guardó · otros avisos: los nombres de la columna «flags» del CSV de Ventas (clock_ahead = reloj del aparato adelantado; stock_not_taken y recipe_item_missing = inventario por revisar; operator_unverified, operator_not_clocked_in y no_operator = «Quién cobra» por revisar; discount_not_verified = descuento sin verificar)'::text)),
    (2, 'por_dia', (select jsonb_agg(
            d.d::text || ' ' || (select w.nombre from dsem w where w.n = extract(dow from d.d)::int) || ' · '
            || case when r.id is null then 'SIN CAJA' when r.closed_at is null then 'caja ABIERTA'
                    when (r.closed_at at time zone 'America/Costa_Rica')::date = d.d then 'caja cerrada ' || to_char(r.closed_at at time zone 'America/Costa_Rica', 'HH24:MI')
                    else 'caja cerrada el ' || to_char(r.closed_at at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') end
            || ' · ' || coalesce(v.n, 0) || case when v.n = 1 then ' cobro ₡' else ' cobros ₡' end || coalesce(v.crc, 0)
            || case when v.n > 0 then ' (' || concat_ws(', ',
                 case when v.efectivo <> 0 then 'efectivo ' || v.efectivo end, case when v.dolares <> 0 then 'dólares ' || v.dolares end,
                 case when v.tarjeta <> 0 then 'tarjeta ' || v.tarjeta end, case when v.sinpe <> 0 then 'SINPE ' || v.sinpe end,
                 case when v.otros <> 0 then 'otros ' || v.otros end) || ')' else '' end
            || case when v.tarde_n > 0 then ' · tarde ' || v.tarde_n || ' (₡' || v.tarde_crc || ')' else '' end
            || case when v.cierre_n > 0 then ' · después del cierre ' || v.cierre_n || ' (₡' || v.cierre_crc || ')' else '' end
            || case when v.devol_n > 0 then ' · de esos, devoluciones ' || v.devol_n || ' (₡' || v.devol_crc || ')' else '' end
            || case when f.txt is not null then ' · otros avisos: ' || f.txt else '' end
            || case when an.n > 0 then ' · anuladas ' || an.n else '' end
            || case when r.closed_at is not null then ' · el cierre guardó ' || coalesce(r.orders_count, 0) || case when r.orders_count = 1 then ' cobro ₡' else ' cobros ₡' end || coalesce(r.sales_total_crc, 0)
                 || case when coalesce(v.crc, 0) <> coalesce(r.sales_total_crc, 0) then ' (DIFERENCIA con lo de ahora: ₡' || (coalesce(v.crc, 0) - coalesce(r.sales_total_crc, 0)) || ')' else '' end
                 else '' end
            order by d.d)
          from dias d
          left join vdia v on v.d = d.d
          left join vavisos f on f.d = d.d
          left join anul an on an.d = d.d
          left join public.register_days r on r.business_date = d.d)),
    (3, 'cobros_con_fecha_posterior_a_hoy', to_jsonb((select count(*) from vent v where v.d > h.hoy))),
    (4, 'llegaron_mas_de_12_horas_tarde', to_jsonb((select count(*) from tarde t where t.mas_de_12))),
    (5, 'estuvieron_guardadas_en_un_aparato', to_jsonb((select count(*) || ' ventas · ₡' || coalesce(sum(t.total_crc) filter (where not t.anulada and t.pagada), 0)
                   || ' (las de más de 12 horas, más las marcadas durante el corte que subieron después)' from tarde t))),
    (6, 'guardadas_por_dia_de_caja', (select coalesce(jsonb_object_agg(q.d, q.n), '{}'::jsonb)
            from (select coalesce(t.business_date, (t.marcada at time zone 'America/Costa_Rica')::date)::text as d, count(*) as n from tarde t group by 1) q)),
    (7, 'guardadas_lista', (select coalesce(jsonb_agg(q.txt order by q.marcada, q.id), '[]'::jsonb) from (
            select t.marcada, t.id,
                   'recibo ' || coalesce(t.receipt_no::text, '—') || ' · marcada ' || to_char(t.marcada at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI')
                   || ' · llegó ' || to_char(t.received_at at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI')
                   || ' (' || round((extract(epoch from t.received_at - t.marcada) / 3600)::numeric, 1) || ' h después)'
                   || ' · ₡' || t.total_crc || ' ' || coalesce((select pg.nombre from pago pg where pg.metodo = t.payment_method), t.payment_method)
                   || ' · ' || t.estacion || ' · ' || coalesce(t.que, '(sin productos)')
                   || case when cardinality(t.flags) > 0 then ' · ' || array_to_string(t.flags, ', ') else '' end
                   || case when not t.mas_de_12 then ' · marcada durante el corte' else '' end
                   || case when t.anulada then ' · ANULADA' when not t.pagada then ' · cuenta abierta, sin pagar' else '' end
                   || ' · id ' || left(t.id::text, 8) as txt
              from tarde t order by t.marcada, t.id limit 300) q)),
    (8, 'esperaron_en_un_aparato_de_30_minutos_a_12_horas', (select coalesce(jsonb_agg(
            to_char(e.d, 'YYYY-MM-DD') || ': ' || e.n || case when e.n = 1 then ' venta' else ' ventas' end || ' (₡' || e.crc || ') · marcadas entre '
            || to_char(e.m1 at time zone 'America/Costa_Rica', 'HH24:MI') || ' y ' || to_char(e.m2 at time zone 'America/Costa_Rica', 'HH24:MI')
            || ' · llegaron entre ' || to_char(e.r1 at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') || ' y ' || to_char(e.r2 at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI')
            order by e.d), '[]'::jsonb) from espera e)),
    (9, 'nota', to_jsonb('la lista muestra como máximo 300 ventas; los números de arriba son los totales. Táchelas contra el papel antes de digitar ventas de papel: estas YA están en el sistema. «esperaron…» cuenta por día las ventas que llegaron entre 30 minutos y 12 horas después de marcarse (no llevan el aviso late_sync): muchas en un mismo rato son la pista de un corte corto o de un aparato sin internet; todos los días, la de un aparato con el reloj atrasado'::text))
    ) x(n, k, v)
),

-- ============================== C · posibles duplicados ==============================
dbase as (
  select o.id, o.created_at, o.received_at, o.total_crc, o.payment_method, o.receipt_no,
         coalesce(nullif(trim(o.station), ''), case when coalesce(o.source, '') = 'room' then '(habitación)' else '(sin estación)' end) as estacion,
         o.received_at - coalesce(o.rung_at, o.created_at) > interval '12 hours' as tarde,
         (select string_agg(i.qty || '× ' || i.item_name || ' @' || i.price_crc, ', ' order by i.item_name, i.price_crc, i.qty)
            from public.order_items i where i.order_id = o.id) as que
    from public.orders o
   where o.voided_at is null and coalesce(o.paid, true) and o.part_of is null and o.refund_of is null and o.total_crc > 0
     and o.refunded_at is null     -- a sale already given back («Devolver hoy») is a corrected one: it must not come out again
     and o.created_at >= (select t0 from h)
),
dmarca as (
  select b.*, case when b.created_at - lag(b.created_at) over w <= make_interval(mins => h.minutos_iguales) then 0 else 1 end as nuevo
    from dbase b cross join h
   where b.que is not null
  window w as (partition by b.payment_method, b.total_crc, b.que order by b.created_at, b.id)
),
dgrupo as (
  select m.*, sum(m.nuevo) over (partition by m.payment_method, m.total_crc, m.que order by m.created_at, m.id) as g
    from dmarca m
),
dup as (
  select z.payment_method, z.total_crc, z.que, z.g, count(*) as n, min(z.created_at) as primera, max(z.created_at) as ultima,
         bool_or(coalesce(z.tarde, false)) as alguna_tarde, count(distinct z.estacion) = 1 as misma_caja,
         string_agg('recibo ' || coalesce(z.receipt_no::text, '—') || ' marcada ' || to_char(z.created_at at time zone 'America/Costa_Rica', 'HH24:MI:SS')
                    || ' en ' || z.estacion || ' (id ' || left(z.id::text, 8) || ')', ' | ' order by z.created_at, z.id) as ventas
    from dgrupo z
   group by z.payment_method, z.total_crc, z.que, z.g
  having count(*) > 1
),
s_c as (
  select x.n, x.k, x.v
    from h cross join lateral (values
    (1, 'regla', to_jsonb('mismos productos y precios, mismo total y misma forma de pago, marcadas con hasta ' || h.minutos_iguales
                          || ' minutos entre una y la siguiente; no cuentan anuladas, ventas ya devueltas, devoluciones ni pagos por partes')),
    (2, 'aviso', to_jsonb('son CANDIDATAS para revisar con el papel o el datáfono, no una prueba: dos clientes pueden pedir lo mismo. Compare «grupos_por_dia» de los días del corte con los días normales. Una repetida de verdad se ANULA (PIN de encargado) solo mientras la caja de ese día siga abierta; con la caja de ese día ya cerrada el servidor no deja anularla (la Caja avisa «Ese día ya se cerró en caja…») y se DEVUELVE HOY: la devolución queda en las ventas de hoy y el cierre de aquel día no cambia. Revise esta lista ANTES de cerrar la caja del día del corte. NO ve una venta de papel digitada después que repite una que ya había subido de un aparato (se marcan con días de diferencia): para eso es la lista «guardadas_lista» de b_ventas'::text)),
    (3, 'grupos', to_jsonb((select count(*) from dup))),
    (4, 'grupos_con_una_venta_que_llego_tarde', to_jsonb((select count(*) from dup u where u.alguna_tarde))),
    (5, 'grupos_por_dia', (select coalesce(jsonb_object_agg(q.d, q.n), '{}'::jsonb)
            from (select (u.primera at time zone 'America/Costa_Rica')::date::text as d, count(*) as n from dup u group by 1) q)),
    (6, 'lista', (select coalesce(jsonb_agg(q.txt order by q.orden), '[]'::jsonb) from (
            select row_number() over (order by u.alguna_tarde desc, u.misma_caja desc, u.ultima - u.primera, u.primera) as orden,
                   to_char(u.primera at time zone 'America/Costa_Rica', 'YYYY-MM-DD') || ' · ' || u.n || ' veces en ' || round(extract(epoch from u.ultima - u.primera))::int
                   || ' s · ₡' || u.total_crc || ' ' || coalesce((select pg.nombre from pago pg where pg.metodo = u.payment_method), u.payment_method)
                   || ' · ' || u.que || case when u.misma_caja then ' · MISMA caja' else ' · cajas distintas' end
                   || case when u.alguna_tarde then ' · alguna LLEGÓ TARDE' else '' end || ' · ' || u.ventas as txt
              from dup u
             order by u.alguna_tarde desc, u.misma_caja desc, u.ultima - u.primera, u.primera limit 60) q)),
    (7, 'nota', to_jsonb('la lista muestra como máximo 60 grupos: primero los que tienen una venta que llegó tarde, luego los de una misma caja, luego los más seguidos'::text))
    ) x(n, k, v)
),

-- ============================== D · contabilidad ==============================
ajuste as (
  select max(coalesce(s.value, sd.default_value) #>> '{}') filter (where sd.key = 'ledger_auto_post') as auto_post,
         nullif(max(coalesce(s.value, sd.default_value) #>> '{}') filter (where sd.key = 'ledger_start_date'), '')::date as inicio,
         max(coalesce(s.value, sd.default_value) #>> '{}') filter (where sd.key = 'operator_mode') as operator_mode
    from canopy.setting_defs sd left join public.settings s on s.key = sd.key
),
-- acct.day_target(day) is the system's own definition of what a day's entry must hold (0013, 0019). It is called
-- only if it is still a reading function (stable or immutable); its fingerprint is shown next to the repository's
fn as (
  select pr.oid, md5(pr.prosrc) as huella,
         coalesce(pr.provolatile in ('s', 'i') and has_function_privilege(pr.oid, 'execute'), false) as segura,
         coalesce(pr.provolatile in ('s', 'i'), false) as lectora
    from (select to_regprocedure('acct.day_target(date)') as f) q left join pg_proc pr on pr.oid = q.f
),
ldyn as (
  select case when fn.segura then convert_from(decode((xpath('/row/j/text()', query_to_xml(format($q$
    with dias as (
      select d::date as d from generate_series(%1$L::date::timestamp, %2$L::date::timestamp, interval '1 day') d
      union
      select distinct o.business_date from public.orders o
       where o.received_at >= %3$L::timestamptz and o.business_date is not null and o.business_date < %1$L::date and o.business_date >= %4$L::date),
    debe as (select d.d, x.account, x.amount from dias d cross join lateral acct.day_target(d.d) x),
    asen as (select d.d, l.account, sum(l.debit - l.credit) as amount
               from dias d join acct.entries e on e.source = 'day' and e.source_key like 'day:' || to_char(d.d, 'YYYY-MM-DD') || ':%%'
               join acct.lines l on l.entry_id = e.id
              group by d.d, l.account),
    dif as (select coalesce(t.d, a.d) as d, coalesce(t.account, a.account) as account,
                   coalesce(a.amount, 0) as asentado, coalesce(t.amount, 0) as deberia
              from debe t full join asen a on a.d = t.d and a.account = t.account),
    ent as (select d.d, count(e.id) as n, max(e.created_at) as ultimo
              from dias d left join acct.entries e on e.source = 'day' and e.source_key like 'day:' || to_char(d.d, 'YYYY-MM-DD') || ':%%'
             group by d.d)
    select encode(convert_to(coalesce(jsonb_agg(jsonb_build_object(
             'd', e.d, 'n', e.n, 'ultimo', e.ultimo,
             'tiene', exists (select 1 from debe t where t.d = e.d),
             'dif', (select coalesce(jsonb_agg(jsonb_build_object('cuenta', f.account, 'asentado', f.asentado, 'deberia', f.deberia) order by f.account), '[]'::jsonb)
                       from dif f where f.d = e.d and f.asentado <> f.deberia)) order by e.d), '[]'::jsonb)::text, 'UTF8'), 'hex') as j
      from ent e
    $q$, greatest(h.dia0, coalesce(aj.inicio, h.dia0)), h.hoy, h.t0, coalesce(aj.inicio, date '2000-01-01')), false, true, '')))[1]::text, 'hex'), 'UTF8')::jsonb end as j
    from h cross join ajuste aj cross join fn
),
ldia as (
  select (x ->> 'd')::date as d, (x ->> 'n')::int as n, (x ->> 'ultimo')::timestamptz as ultimo,
         (x ->> 'tiene')::boolean as tiene, x -> 'dif' as dif
    from ldyn cross join lateral jsonb_array_elements(ldyn.j) x
),
-- the days the Contabilidad page lists as pending (the rule of acct_overview, 0028): closed registers, and past days
-- with paid sales or stock moves and no register, that have no day entry yet
pend as (
  select y.d from (
    select r.business_date as d from public.register_days r where r.closed_at is not null
    union
    select o.business_date from public.orders o cross join h
     where o.business_date < h.hoy and o.voided_at is null and coalesce(o.paid, true) and o.part_of is null
       and not exists (select 1 from public.register_days r where r.business_date = o.business_date)
    union
    select (m.at at time zone 'America/Costa_Rica')::date from public.stock_moves m cross join h
     where (m.at at time zone 'America/Costa_Rica')::date < h.hoy
       and not exists (select 1 from public.register_days r where r.business_date = (m.at at time zone 'America/Costa_Rica')::date)) y
   cross join ajuste aj
   where y.d >= coalesce(aj.inicio, y.d)
     and not exists (select 1 from acct.entries e where e.source = 'day' and e.source_key like 'day:' || to_char(y.d, 'YYYY-MM-DD') || ':%')
),
prango as (select min(d) as primero, max(d) as ultimo, count(*) as n from pend),
s_d as (
  select x.n, x.k, x.v
    from h cross join ajuste aj cross join fn cross join prango pr cross join lateral (values
    (1, 'asiento_automatico_al_cerrar_caja', to_jsonb(aj.auto_post)),
    (2, 'contabilidad_empieza_el', to_jsonb(coalesce(aj.inicio::text, 'sin fecha de inicio'))),
    (3, 'meses', (select coalesce(jsonb_agg(m.id || ': ' || coalesce(case pe.status when 'open' then 'abierto' when 'closed' then 'CERRADO' when 'locked' then 'BLOQUEADO' else pe.status end
                                    || case when pe.changed_at is not null then ' (cambiado el ' || to_char(pe.changed_at at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI')
                                                                                || coalesce(' por ' || regexp_replace(pe.changed_by, '[^ ]+@[^ ]+', '(correo tapado)', 'g'), '') || ')' else '' end,
                                    'todavía no existe (nace con el primer asiento de ese mes)') order by m.id), '[]'::jsonb)
            from (select distinct (extract(year from q.d)::int * 100 + extract(month from q.d)::int) as id
                    from (select dd.d from dias dd union select l.d from ldia l) q) m
            left join acct.periods pe on pe.id = m.id)),
    (4, 'se_pudo_comparar', to_jsonb(case when fn.segura then 'sí' when fn.oid is null then 'NO: no existe acct.day_target(date)'
                                          when fn.lectora then 'NO: esta cuenta no tiene permiso para usar acct.day_target; no se llamó'
                                          else 'NO: acct.day_target ya no es una función de solo lectura; no se llamó' end
                                     || case when fn.oid is not null then ' · huella de la función ' || left(fn.huella, 12)
                                             || case when left(fn.huella, 12) = '1430e75384e4' then ' (igual a la del repositorio, 0019)' else ' (DISTINTA de la del repositorio)' end else '' end)),
    (5, 'asentados_que_cambiaron_despues', (select coalesce(jsonb_agg(jsonb_build_object(
            'dia', l.d::text || ' · ' || l.n || case when l.n = 1 then ' asiento' else ' asientos' end || ', el último a las ' || to_char(l.ultimo at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI')
                   || case when l.d between pr.primero and pr.ultimo then ' · queda dentro del rango del botón «Asentar los días pendientes»'
                           else ' · NINGUNA pantalla lo vuelve a asentar (no está entre los pendientes)' end,
            'falta', (select jsonb_agg((f ->> 'cuenta') || ' ' || coalesce(ac.name, '') || ': asentado ' || trim_scale((f ->> 'asentado')::numeric) || ' · debería ' || trim_scale((f ->> 'deberia')::numeric)
                                       || ' · falta ' || trim_scale((f ->> 'deberia')::numeric - (f ->> 'asentado')::numeric) order by f ->> 'cuenta')
                        from jsonb_array_elements(l.dif) f left join acct.accounts ac on ac.code = f ->> 'cuenta')) order by l.d), '[]'::jsonb)
            from ldia l where l.n > 0 and jsonb_array_length(l.dif) > 0 and l.d < h.hoy)),
    (6, 'por_asentar', (select coalesce(jsonb_agg(l.d::text || ' · ' || case when r.id is null then 'SIN CAJA' when r.closed_at is null then 'caja ABIERTA' else 'caja cerrada' end
                   || case when exists (select 1 from pend q where q.d = l.d) then ' · Contabilidad lo lista como pendiente'
                           else ' · Contabilidad NO lo lista todavía (se asienta al cerrar su caja)' end order by l.d), '[]'::jsonb)
            from ldia l left join public.register_days r on r.business_date = l.d
           where l.n = 0 and l.tiene and l.d < h.hoy)),
    (7, 'hoy', (select to_jsonb(case when l.n = 0 and not l.tiene then 'sin movimientos todavía'
                                     when l.n = 0 then 'con movimientos, sin asentar (normal hasta el cierre de hoy)'
                                     when jsonb_array_length(l.dif) = 0 then l.n || ' asiento(s), al día'
                                     else l.n || ' asiento(s) y ' || jsonb_array_length(l.dif) || ' cuenta(s) con movimientos posteriores (normal si la caja de hoy se cerró y se siguió vendiendo)' end)
                  from ldia l where l.d = h.hoy)),
    (8, 'pendientes_que_lista_contabilidad', to_jsonb(pr.n || case when pr.n > 0 then ' · del ' || pr.primero || ' al ' || pr.ultimo || ': '
                   || (select string_agg(q.d::text, ', ' order by q.d) from (select pp.d from pend pp order by pp.d desc limit 60) q) else '' end)),
    (9, 'nota', to_jsonb('en «falta», un número positivo es un débito y uno negativo un crédito (así guarda el libro cada cuenta). «Asentar los días pendientes» asienta del primer pendiente al último, y de cada día solo lo que falta (nunca dos veces). Un día ya asentado que cambió después y queda fuera de ese rango no lo corrige ninguna pantalla: avise antes de cerrar el mes. El costo de lo vendido de una venta que llegó tarde se asienta el día en que llegó, no el día de la venta'::text))
    ) x(n, k, v)
),

-- ============================== E · reloj de marcas ==============================
s_e as (
  select x.n, x.k, x.v
    from h cross join corte c cross join lateral (values
    (1, 'abiertos_ahora', (select coalesce(jsonb_agg(s.name || ' · entrada ' || to_char(t.clock_in at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI')
                   || ' · abierto hace ' || round((extract(epoch from h.ahora - t.clock_in) / 3600)::numeric, 1) || ' h'
                   || case when c.desde is not null and t.clock_in <= c.desde then ' · DESDE ANTES DEL CORTE' else '' end order by t.clock_in), '[]'::jsonb)
            from public.time_entries t join public.staff s on s.id = t.staff_id where t.clock_out is null)),
    (2, 'de_mas_de_16_horas', (select coalesce(jsonb_agg(s.name || ' · entrada ' || to_char(t.clock_in at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI')
                   || ' · salida ' || to_char(t.clock_out at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI')
                   || ' · ' || round((extract(epoch from t.clock_out - t.clock_in) / 3600)::numeric, 1) || ' h' order by t.clock_in), '[]'::jsonb)
            from public.time_entries t join public.staff s on s.id = t.staff_id
           where t.clock_out is not null and t.clock_out - t.clock_in > interval '16 hours' and t.clock_out >= h.t0)),
    (3, 'con_marcas_antes_y_ninguna_durante_el_corte', (select case when c.desde is null then null else coalesce(jsonb_agg(
                   q.name || ' · ' || q.n || ' turno(s) en los 7 días antes · última entrada antes ' || to_char(q.ultima at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI')
                   || case when q.abierta then ' (sin salida)' else '' end order by q.name), '[]'::jsonb) end
            from (select s.id, s.name, count(*) as n, max(t.clock_in) as ultima, bool_or(t.clock_out is null) as abierta
                    from public.time_entries t join public.staff s on s.id = t.staff_id
                   where c.desde is not null and t.clock_in <= c.desde and t.clock_in > c.desde - interval '7 days'
                     and not exists (select 1 from public.time_entries t2 where t2.staff_id = t.staff_id and t2.clock_in > c.desde and t2.clock_in < c.hasta)
                   group by s.id, s.name) q)),
    (4, 'turnos_con_entrada_dentro_del_corte', (select case when c.desde is null then null else to_jsonb(count(*)) end
            from public.time_entries t where t.clock_in > c.desde and t.clock_in < c.hasta)),
    (5, 'correcciones_de_horas_desde_que_volvio', (select case when c.desde is null or c.abierto then null else coalesce(jsonb_object_agg(q.action, q.n), '{}'::jsonb) end
            from (select al.action, count(*) as n from public.audit_log al
                   where al.action in ('shift_add', 'shift_edit', 'shift_delete') and al.at >= c.hasta group by al.action) q)),
    (6, 'periodos_de_pago_de_estos_dias', (select coalesce(jsonb_agg('del ' || pp.starts_on || ' al ' || pp.ends_on || ': '
                   || case pp.status when 'open' then 'abierto' when 'approved' then 'APROBADO (sus horas ya no se pueden corregir)'
                                     when 'paid' then 'PAGADO (sus horas ya no se pueden corregir)' else pp.status end order by pp.starts_on), '[]'::jsonb)
            from public.pay_periods pp where pp.ends_on >= h.dia0 and pp.starts_on <= h.hoy)),
    (7, 'nota', to_jsonb('el Reloj no guarda nada sin conexión: las marcas intentadas durante el corte no existen. Se agregan desde «Horas y equipo» con el motivo (queda en la bitácora como shift_add). Una entrada sin salida se cierra sola con la siguiente marca de esa persona: por eso aparecen turnos de muchas horas'::text))
    ) x(n, k, v)
),

-- ============================== F · operación pendiente ==============================
s_f as (
  select x.n, x.k, x.v
    from h cross join lateral (values
    (1, 'cajas_de_dias_anteriores_sin_cerrar', (select coalesce(jsonb_agg(
                   r.business_date::text || ' · abierta a las ' || to_char(r.opened_at at time zone 'America/Costa_Rica', 'HH24:MI') || coalesce(' por ' || r.opened_by_name, '')
                   || ' · fondo ₡' || r.float_crc || ' · ese día tiene ahora ' || q.n || ' cobros ₡' || q.crc
                   || ' (efectivo ' || q.efectivo || ', tarjeta ' || q.tarjeta || ', SINPE ' || q.sinpe || ', otros ' || q.otros || ')' order by r.business_date), '[]'::jsonb)
            from public.register_days r
            cross join lateral (select count(*) as n, coalesce(sum(o.total_crc), 0) as crc,
                                       coalesce(sum(o.total_crc) filter (where o.payment_method = 'cash_crc'), 0) as efectivo,
                                       coalesce(sum(o.total_crc) filter (where o.payment_method = 'card'), 0) as tarjeta,
                                       coalesce(sum(o.total_crc) filter (where o.payment_method = 'sinpe'), 0) as sinpe,
                                       coalesce(sum(o.total_crc) filter (where o.payment_method not in ('cash_crc', 'card', 'sinpe')), 0) as otros
                                  from public.orders o
                                 where o.created_at >= r.business_date::timestamp at time zone 'America/Costa_Rica'
                                   and o.created_at < (r.business_date + 1)::timestamp at time zone 'America/Costa_Rica'
                                   and o.voided_at is null and coalesce(o.paid, true)) q
           where r.closed_at is null and r.business_date < h.hoy)),
    (2, 'caja_de_hoy', to_jsonb(coalesce((select case when r.closed_at is null then 'abierta desde las ' || to_char(r.opened_at at time zone 'America/Costa_Rica', 'HH24:MI')
                                                       else 'cerrada a las ' || to_char(r.closed_at at time zone 'America/Costa_Rica', 'HH24:MI') end
                                            from public.register_days r where r.business_date = h.hoy), 'sin abrir'))),
    (3, 'cocina_de_dias_anteriores_sin_terminar', to_jsonb((select count(*) from public.orders o
                   where o.status in ('new', 'preparing') and o.voided_at is null and o.created_at < h.hoy0))),
    (4, 'cocina_lista', (select coalesce(jsonb_agg(q.txt order by q.created_at), '[]'::jsonb) from (
            select o.created_at, to_char(o.created_at at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') || ' · ' || o.status
                   || coalesce(' · n.º ' || o.pickup_number, '') || ' · ' || coalesce(nullif(trim(o.station), ''), o.source, '')
                   || ' · ₡' || o.total_crc || case when coalesce(o.paid, true) then ' pagado' else ' sin pagar' end
                   || coalesce(' · ' || (select string_agg(i.qty || '× ' || i.item_name, ', ' order by i.item_name, i.id) from public.order_items i where i.order_id = o.id), '')
                   || ' · id ' || left(o.id::text, 8) as txt
              from public.orders o
             where o.status in ('new', 'preparing') and o.voided_at is null and o.created_at < h.hoy0
             order by o.created_at desc limit 40) q)),
    (5, 'cuentas_abiertas_de_dias_anteriores', to_jsonb((select count(*) || ' · por cobrar ₡' || coalesce(sum(o.total_crc), 0) from public.orders o
                   where not coalesce(o.paid, true) and o.voided_at is null and coalesce(o.status, '') <> 'cancelled' and o.part_of is null
                     and coalesce(o.rung_at, o.created_at) < h.hoy0))),
    (6, 'cuentas_lista', (select coalesce(jsonb_agg(q.txt order by q.marcada), '[]'::jsonb) from (
            select coalesce(o.rung_at, o.created_at) as marcada,
                   to_char(coalesce(o.rung_at, o.created_at) at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') || coalesce(' · ' || nullif(trim(o.guest_name), ''), '')
                   || coalesce(' · ' || nullif(trim(o.station), ''), '') || ' · por cobrar ₡' || o.total_crc
                   || case when coalesce(o.parts_crc, 0) <> 0 then ' · ya pagado por partes ₡' || o.parts_crc else '' end
                   || coalesce(' · ' || (select string_agg(i.qty || '× ' || i.item_name, ', ' order by i.item_name, i.id) from public.order_items i where i.order_id = o.id), '')
                   || ' · id ' || left(o.id::text, 8) as txt
              from public.orders o
             where not coalesce(o.paid, true) and o.voided_at is null and coalesce(o.status, '') <> 'cancelled' and o.part_of is null
               and coalesce(o.rung_at, o.created_at) < h.hoy0
             order by coalesce(o.rung_at, o.created_at) desc limit 40) q)),
    (7, 'nota', to_jsonb('una caja de un día anterior se cierra UNA sola vez y con el conteo de ESE día; las ventas de ese día que lleguen después del cierre quedan fuera de lo que el cierre guardó. Las listas muestran como máximo 40'::text))
    ) x(n, k, v)
),

-- ============================== G · respaldos ==============================
bok as (select max(finished_at) as t from canopy.backup_runs where status = 'ok'),
-- the latest run of failures in a row: from the first failure after the last good copy before it, to the last failure
racha as (
  select f.ult, a.t as buena_antes,
         (select count(*) from canopy.backup_runs b where b.status = 'failed' and b.finished_at <= f.ult and (a.t is null or b.finished_at > a.t)) as n,
         (select min(b.finished_at) from canopy.backup_runs b where b.status = 'failed' and b.finished_at <= f.ult and (a.t is null or b.finished_at > a.t)) as pri,
         (select min(b.finished_at) from canopy.backup_runs b where b.status = 'ok' and b.finished_at > f.ult) as buena_despues
    from (select max(finished_at) as ult from canopy.backup_runs where status = 'failed') f
    cross join lateral (select max(b.finished_at) as t from canopy.backup_runs b where b.status = 'ok' and b.finished_at < f.ult) a
),
-- more than 36 hours with no run at all, good or failed (the nightly backup runs once a day)
bhueco as (
  select q.de, coalesce(q.a, h.ahora) as a, q.a is null as abierto
    from (select b.finished_at as de, lead(b.finished_at) over (order by b.finished_at) as a from canopy.backup_runs b) q cross join h
   where coalesce(q.a, h.ahora) - q.de > interval '36 hours' and coalesce(q.a, h.ahora) >= h.t0
),
s_g as (
  select x.n, x.k, x.v
    from h cross join bok cross join racha ra cross join lateral (values
    (1, 'ultima_copia_verificada', to_jsonb(coalesce(to_char(bok.t at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') || ' · hace '
                   || round((extract(epoch from h.ahora - bok.t) / 3600)::numeric, 1) || ' horas', 'nunca hubo una'))),
    -- the colour of the Home tile (0002): green up to 26 h since the last verified copy, amber after 26 h, red after 50 h or never
    (2, 'tarjeta_de_inicio', to_jsonb(case when bok.t is null or bok.t < h.ahora - interval '50 hours' then 'rojo'
                   when bok.t < h.ahora - interval '26 hours'
                        or (select br.restore_test from canopy.backup_runs br where br.status = 'ok' order by br.finished_at desc limit 1) <> 'passed' then 'ámbar'
                   else 'verde' end)),
    (3, 'fallidas_en_estos_dias', to_jsonb((select count(*) from canopy.backup_runs br where br.status = 'failed' and br.finished_at >= h.t0))),
    (4, 'ultima_racha_de_fallidas', to_jsonb(case when ra.ult is null then 'ninguna corrida fallida registrada'
                   else ra.n || case when ra.n = 1 then ' fallida' else ' fallidas seguidas' end || ', de ' || to_char(ra.pri at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI')
                        || ' a ' || to_char(ra.ult at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI')
                        || ' · última buena antes: ' || coalesce(to_char(ra.buena_antes at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI'), 'ninguna')
                        || ' · primera buena después: ' || coalesce(to_char(ra.buena_despues at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI'), 'todavía ninguna') end)),
    (5, 'mas_de_36_horas_sin_ninguna_corrida', (select coalesce(jsonb_agg('de ' || to_char(q.de at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') || ' a '
                   || case when q.abierto then 'ahora (sigue)' else to_char(q.a at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') end
                   || ' · ' || round((extract(epoch from q.a - q.de) / 3600)::numeric, 1) || ' horas' order by q.de), '[]'::jsonb) from bhueco q)),
    (6, 'corridas', (select coalesce(jsonb_agg(q.txt order by q.finished_at desc), '[]'::jsonb) from (
            select br.finished_at, to_char(br.finished_at at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI') || ' · '
                   || case br.status when 'ok' then 'bien' when 'failed' then 'FALLÓ' else br.status end || ' · ' || br.source
                   || coalesce(' · restauración ' || br.restore_test, '') || coalesce(' · ' || round(br.size_bytes / 1048576.0, 2) || ' MB', '')
                   || coalesce(' · ' || br.file_name, '') || coalesce(' · ' || br.detail, '') as txt
              from canopy.backup_runs br
             where br.finished_at >= h.t0 or br.id in (select b2.id from canopy.backup_runs b2 order by b2.finished_at desc limit 5)
             order by br.finished_at desc limit 40) q)),
    (7, 'nota', to_jsonb('si en las noches del corte no hay ninguna corrida (ni buena ni fallida), el respaldo no pudo ni conectarse a la base; si las hay fallidas, la conexión directa servía y el detalle dice en qué paso falló: la primera fallida es la primera noche bajo la restricción. La tarjeta vuelve a verde con el siguiente respaldo verificado'::text))
    ) x(n, k, v)
),

-- ============================== info ==============================
s_info as (
  select x.n, x.k, x.v
    from h cross join ajuste aj cross join lateral (values
    (1, 'informe', to_jsonb('Canopy OS · recuperación tras una interrupción · solo lectura · v3'::text)),
    (2, 'generado', to_jsonb(to_char(h.ahora at time zone 'America/Costa_Rica', 'YYYY-MM-DD HH24:MI:SS') || ' (hora de Costa Rica)')),
    (3, 'dias', to_jsonb(h.dia0::text || ' a ' || h.hoy::text)),
    (4, 'solo_lectura', to_jsonb(current_setting('transaction_read_only'))),
    (5, 'cuenta', to_jsonb(current_user::text)),
    (6, 'migracion', to_jsonb((select max(m.version) || ' · 0038 ' || case when bool_or(m.version = 38) then 'sí' else 'no' end
                                      || ' · 0039 ' || case when bool_or(m.version = 39) then 'sí' else 'no' end
                                      || ' · 0040 ' || case when bool_or(m.version = 40) then 'sí' else 'no' end from canopy.migrations m))),
    (7, 'quien_cobra', to_jsonb(aj.operator_mode))
    ) x(n, k, v)
),

-- ============================== the one cell ==============================
-- written by hand, section by section and key by key, so that everything comes out in this order (jsonb alone would
-- sort the keys by length); every value is printed by jsonb_pretty, so the cell is valid JSON
partes(s, n, k, v) as (
  select 0, n, k, v from s_info
  union all select 1, n, k, v from s_a
  union all select 2, n, k, v from s_b
  union all select 3, n, k, v from s_c
  union all select 4, n, k, v from s_d
  union all select 5, n, k, v from s_e
  union all select 6, n, k, v from s_f
  union all select 7, n, k, v from s_g
),
nombres(s, nombre) as (values (0, 'info'), (1, 'a_corte'), (2, 'b_ventas'), (3, 'c_duplicados'), (4, 'd_contabilidad'),
                              (5, 'e_reloj_de_marcas'), (6, 'f_operacion_pendiente'), (7, 'g_respaldos_de_la_base'))
select '{' || chr(10) || string_agg(sec.txt, ',' || chr(10) order by sec.s) || chr(10) || '}' as recuperacion
  from (select nb.s,
               '    ' || to_json(nb.nombre)::text || ': {' || chr(10)
               || string_agg('        ' || to_json(pa.k)::text || ': '
                             || case when coalesce(pa.v, 'null'::jsonb) in ('[]'::jsonb, '{}'::jsonb) then pa.v::text
                                     else replace(jsonb_pretty(coalesce(pa.v, 'null'::jsonb)), chr(10), chr(10) || '        ') end,
                             ',' || chr(10) order by pa.n)
               || chr(10) || '    }' as txt
          from nombres nb join partes pa on pa.s = nb.s
         group by nb.s, nb.nombre) sec;
