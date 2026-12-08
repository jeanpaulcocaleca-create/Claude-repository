-- =====================================================================================================
-- Canopy OS · migración 0041 · Ventas en papel con su fecha real (versión 0 del plan del corte de noviembre)
-- Pegar TODO en Supabase → SQL Editor → New query → Run. Requiere: 0040. Una sola transacción.
--
-- Qué hace (docs/VENTAS-PAPEL-FECHA-REAL.md, docs/ACTIVACION-VENTAS-PAPEL.md)
--   * Un interruptor «Ventas en papel», APAGADO, que solo encienden el dueño con el código del teléfono o el contador,
--     siempre con el nombre del contador que aprobó, la fecha de su aprobación y los días permitidos (como mucho 28 días
--     seguidos, todos anteriores a hoy). Cada cambio queda en la bitácora.
--   * Una tabla de notas en papel: el número de la nota (normalizado, P24-001) es su llave, así que una nota nunca se
--     guarda dos veces, se escriba el día o en el aparato que se escriba. Guarda la venta que creó, el día y la hora
--     reales, la forma de pago, el total, las líneas, quién cobró según la nota, quién la digitó y el encargado que la
--     aprobó con su PIN. No se modifica ni se borra.
--   * papel_registrar: registra UNA nota (cada nota que se niega, con el PIN correcto, queda en la bitácora con su motivo). Revisa el interruptor, el PIN del encargado (los intentos fallidos cuentan y el
--     bloqueo se respeta), que el día sea anterior a hoy y esté entre los permitidos, que la caja de ese día no siga
--     abierta, que el número lleve el día (P24 solo vale para el 24), que la nota no esté ya (responde con la venta que
--     la tiene) y que no se haya digitado ya en Caja con ese número en «Nombre o mesa» (opción A de la guía del 29 de
--     noviembre: se niega y dice cuál venta es). Una venta del sistema de ese día con el mismo total y forma de pago a
--     menos de una hora pide confirmar. La venta entra por pos_record_sale, la misma función de la Caja, con su día y
--     su hora reales (el servidor la marca «llegó tarde» y, si la caja de ese día ya cerró, «llegó después del cierre»)
--     y con la marca nueva «paper_sale»; nunca va a la cocina; deja una línea en la bitácora.
--   * El inventario de una venta en papel se descuenta con la fecha y hora de la venta (no la del día en que se
--     digita), y lo que ya se llevó un conteo físico guardado después de esa hora no se descuenta otra vez: queda
--     anotado con su costo para el contador (paper_note_stock_skips).
--   * papel_anular: anula una nota mal registrada (PIN del encargado y motivo). La venta queda, marcada anulada; su día
--     deja de contarla y lo que devolvió al inventario lleva la hora de la venta. El número queda usado.
--   * papel_dia: lo que ve la página (los días permitidos con sus totales por forma de pago, en papel y del sistema,
--     y si ya están asentados; las ventas de un día para cotejar; las notas ya registradas). papel_interruptor_estado
--     y papel_interruptor para el interruptor.
-- Qué NO cambia: ninguna función, regla, permiso ni registro existente. La Caja, la cocina, Ventas y Contabilidad
--   publicadas siguen igual; la página «Ventas en papel» y los controles nuevos de Contabilidad llegan al publicar.
-- Qué cambia para el personal: nada hasta que se publique y el dueño o el contador enciendan el interruptor.
-- Cuándo: después de la 0040 (o de la última aplicada), fuera del horario de atención; no detiene ventas.
-- Reversión: supabase/tools/reversion-0041.sql (quita funciones y disparadores nuevos; las tablas y lo registrado
--   quedan: las ventas en papel ya registradas siguen siendo ventas).
-- =====================================================================================================
select canopy.migration_begin(41, 'ventas_papel');
set local lock_timeout = '8s';

-- 1) the switch: one row, off ---------------------------------------------------------------------------------------
create table if not exists public.paper_sales_switch (
  id              int primary key default 1 check (id = 1),
  is_on           boolean not null default false,
  from_day        date,
  to_day          date,
  accountant_name text,                     -- the accountant who approved, as typed by the owner or the accountant
  approved_on     date,                     -- the date of that approval
  reference       text,                     -- where the approval is written (an e-mail, a signed sheet)
  changed_by      text,
  changed_at      timestamptz,
  check (not is_on or (from_day is not null and to_day is not null and to_day >= from_day and to_day - from_day <= 27
                       and accountant_name is not null and approved_on is not null))
);
insert into public.paper_sales_switch (id) values (1) on conflict (id) do nothing;

-- 2) the paper notes ----------------------------------------------------------------------------------------------------
create table if not exists public.paper_notes (
  number          text primary key,         -- normalised: P24-001 (P, day of the month, sequence, optional letter)
  order_id        uuid not null unique,     -- the sale it created (public.orders.id; no foreign key: a sale is never deleted)
  business_date   date not null,            -- the real day
  sold_at         timestamptz not null,     -- the real day and hour (Costa Rica)
  payment_method  text not null check (payment_method in ('cash_crc', 'card', 'sinpe')),
  total_crc       int not null check (total_crc > 0),
  lines           jsonb not null,           -- as entered: menu_item_id, name, price_crc, qty
  cashier_id      uuid,                     -- who took the money according to the note (not verified: no PIN then)
  cashier_name    text,
  entered_by_id   uuid,                     -- who typed it (said by the page; not verified)
  entered_by      text,
  approved_id     uuid not null,            -- the manager whose PIN approved it
  approved_name   text not null,
  station         text,                     -- the device it was typed on
  session_id      text,                     -- the sign-in it was typed with
  entered_at      timestamptz not null default now()
);
create index if not exists paper_notes_day_idx on public.paper_notes (business_date);

-- what a count saved after the sale had already taken: not taken again, written down with its cost
create table if not exists public.paper_note_stock_skips (
  id             bigint generated always as identity primary key,
  order_id       uuid not null,
  item_id        uuid not null,
  qty            numeric not null,          -- negative, as the sale would have taken it
  unit_cost      numeric,
  count_move_id  bigint not null,           -- the first count of that ingredient after the sale's time
  count_at       timestamptz not null,
  at             timestamptz not null default now()
);
create index if not exists paper_note_stock_skips_order_idx on public.paper_note_stock_skips (order_id);

do $$ declare t text; begin
  foreach t in array array['paper_sales_switch', 'paper_notes', 'paper_note_stock_skips'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    if exists (select 1 from pg_roles where rolname = 'canopy_backup') then
      execute format('grant select on public.%I to canopy_backup', t);
    end if;
  end loop;
end $$;

-- a note and its stock record are never edited or deleted (a wrong note is voided with papel_anular)
create or replace function public._papel_immutable()
returns trigger language plpgsql as $$
begin
  raise exception 'paper_note_immutable: una nota en papel registrada no se modifica ni se borra; anúlela con papel_anular' using errcode = 'P0001';
end $$;
revoke all on function public._papel_immutable() from public, anon, authenticated;
drop trigger if exists paper_notes_immutable on public.paper_notes;
create trigger paper_notes_immutable before update or delete on public.paper_notes for each row execute function public._papel_immutable();
drop trigger if exists paper_note_stock_skips_immutable on public.paper_note_stock_skips;
create trigger paper_note_stock_skips_immutable before update or delete on public.paper_note_stock_skips for each row execute function public._papel_immutable();

-- 3) small helpers ------------------------------------------------------------------------------------------------------
-- the note number as stored: P + two digits of the day + '-' + at least three digits + an optional letter; spaces and
-- the dashes a phone keyboard offers are taken out; anything else is not a note number (null)
create or replace function public._papel_numero(p text)
returns text language plpgsql immutable set search_path = public as $$
declare s text; m text[];
begin
  s := upper(regexp_replace(coalesce(p, ''), '\s', '', 'g'));
  s := translate(s, chr(8208) || chr(8209) || chr(8210) || chr(8211) || chr(8212) || chr(8722), '------');   -- the dashes of a phone keyboard
  m := regexp_match(s, '^P([0-9]{1,2})-?([0-9]{1,4})([A-Z]?)$');
  if m is null or m[1]::int not between 1 and 31 or m[2]::int = 0 then return null; end if;
  return 'P' || lpad(m[1], 2, '0') || '-' || lpad(ltrim(m[2], '0'), 3, '0') || m[3];
end $$;
revoke all on function public._papel_numero(text) from public, anon, authenticated;

-- the sale's id comes from the note number: the same note always names the same sale
create or replace function public._papel_uuid(p_numero text)
returns uuid language sql immutable set search_path = public as $$
  select md5('canopy-0041-venta-en-papel:' || p_numero)::uuid
$$;
revoke all on function public._papel_uuid(text) from public, anon, authenticated;

-- the switch as the pages see it
create or replace function public._papel_switch_json(s public.paper_sales_switch)
returns jsonb language sql stable set search_path = public as $$
  select jsonb_build_object('on', coalesce(s.is_on, false), 'from', s.from_day, 'to', s.to_day, 'accountant', s.accountant_name,
                            'approved_on', s.approved_on, 'reference', s.reference, 'changed_by', s.changed_by, 'changed_at', s.changed_at,
                            'today', public.cr_today())
$$;
revoke all on function public._papel_switch_json(public.paper_sales_switch) from public, anon, authenticated;

-- a short line for an existing sale (receipt, day and hour in Costa Rica, total, method)
create or replace function public._papel_order_brief(p_id uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('order_id', o.id, 'receipt_no', o.receipt_no, 'day', o.business_date,
                            'time', to_char(o.created_at at time zone 'America/Costa_Rica', 'HH24:MI'), 'total_crc', o.total_crc,
                            'payment_method', o.payment_method, 'station', o.station, 'voided', o.voided_at is not null,
                            'items', (select string_agg(i.qty || '× ' || i.item_name, ', ' order by i.id) from public.order_items i where i.order_id = o.id))
    from public.orders o where o.id = p_id
$$;
revoke all on function public._papel_order_brief(uuid) from public, anon, authenticated;

-- 4) the stock of a paper sale lives on its own day ----------------------------------------------------------------------
-- Runs after stock_move_cost (names in order), on every stock move of a sale; only a paper sale's are touched:
--   * what it takes out (kind 'sale') is dated at the sale's real time, so its cost of sales goes to that day;
--   * an ingredient counted after that time was already taken by the count (the count found it gone): it is not taken
--     again, and what was left out is written down with its cost;
--   * what a void of it puts back (kind 'void') is dated at the same time, so the day loses both the sale and its cost.
create or replace function public._papel_stock_move()
returns trigger language plpgsql security definer set search_path = public as $$
declare s timestamptz; c record;
begin
  if new.order_id is null or new.kind not in ('sale', 'void') then return new; end if;
  select sold_at into s from public.paper_notes where order_id = new.order_id;
  if s is null then return new; end if;
  if new.kind = 'sale' and new.qty < 0 then
    select m.id, m.at into c from public.stock_moves m
     where m.item_id = new.item_id and m.kind = 'count' and m.at > s order by m.at, m.id limit 1;
    if c.id is not null then
      insert into public.paper_note_stock_skips (order_id, item_id, qty, unit_cost, count_move_id, count_at)
        values (new.order_id, new.item_id, new.qty, new.unit_cost, c.id, c.at);
      return null;
    end if;
  end if;
  new.at := s;
  return new;
end $$;
revoke all on function public._papel_stock_move() from public, anon, authenticated;
drop trigger if exists stock_moves_zz_papel on public.stock_moves;
create trigger stock_moves_zz_papel before insert on public.stock_moves for each row execute function public._papel_stock_move();

-- 5) the switch ------------------------------------------------------------------------------------------------------------
create or replace function public.papel_interruptor_estado()
returns jsonb language plpgsql stable security definer set search_path = public, acct as $$
declare s public.paper_sales_switch;
begin
  if not (public.is_cafe() or acct.can_read()) then return jsonb_build_object('ok', false, 'error', 'not_allowed'); end if;
  select * into s from public.paper_sales_switch where id = 1;
  return jsonb_build_object('ok', true) || public._papel_switch_json(s);
end $$;
revoke all on function public.papel_interruptor_estado() from public, anon;
grant execute on function public.papel_interruptor_estado() to authenticated;

-- on: the accountant's name, the date of the approval and the days; off: nothing else. Owner with the code, or accountant.
create or replace function public.papel_interruptor(p_on boolean, p_from date default null, p_to date default null,
                                                    p_accountant text default null, p_approved_on date default null,
                                                    p_reference text default null)
returns jsonb language plpgsql security definer set search_path = public, acct as $$
declare b public.paper_sales_switch; s public.paper_sales_switch; who text; acc text; ref text;
begin
  if not acct.can_read() then return jsonb_build_object('ok', false, 'error', 'not_allowed'); end if;
  who := acct.actor();
  select * into b from public.paper_sales_switch where id = 1 for update;
  if coalesce(p_on, false) then
    acc := nullif(left(trim(coalesce(p_accountant, '')), 80), '');
    ref := nullif(left(trim(coalesce(p_reference, '')), 200), '');
    if acc is null then return jsonb_build_object('ok', false, 'error', 'missing_accountant'); end if;
    if p_approved_on is null or p_approved_on > public.cr_today() then return jsonb_build_object('ok', false, 'error', 'bad_approval_date'); end if;
    if p_from is null or p_to is null or p_to < p_from then return jsonb_build_object('ok', false, 'error', 'bad_range'); end if;
    if p_to >= public.cr_today() then return jsonb_build_object('ok', false, 'error', 'range_not_past'); end if;
    if p_to - p_from > 27 then return jsonb_build_object('ok', false, 'error', 'range_too_long'); end if;
    if p_from < public.cr_today() - 92 then return jsonb_build_object('ok', false, 'error', 'range_too_old'); end if;
    update public.paper_sales_switch set is_on = true, from_day = p_from, to_day = p_to, accountant_name = acc, approved_on = p_approved_on,
                                         reference = ref, changed_by = who, changed_at = now()
     where id = 1 returning * into s;
  else
    -- off keeps the last approval on record (who approved, which days); only the switch moves
    update public.paper_sales_switch set is_on = false, changed_by = who, changed_at = now() where id = 1 returning * into s;
  end if;
  insert into public.audit_log (action, manager_id, manager_name, target_id, summary, details)
    values ('papel_interruptor', null, who, 'paper_sales_switch',
            case when s.is_on then 'Ventas en papel encendidas: ' || to_char(s.from_day, 'DD/MM/YYYY') || ' a ' || to_char(s.to_day, 'DD/MM/YYYY')
                                   || ' · aprobó ' || s.accountant_name || ' el ' || to_char(s.approved_on, 'DD/MM/YYYY')
                 else 'Ventas en papel apagadas' end,
            jsonb_build_object('before', to_jsonb(b), 'after', to_jsonb(s), 'account', public.account_kind()));
  return jsonb_build_object('ok', true) || public._papel_switch_json(s);
end $$;
revoke all on function public.papel_interruptor(boolean, date, date, text, date, text) from public, anon;
grant execute on function public.papel_interruptor(boolean, date, date, text, date, text) to authenticated;

-- 6) what the page reads, with a manager's PIN -------------------------------------------------------------------------------
-- p_day null: the opening (written to the log) and the window's days; a day: also its sales and its paper notes
create or replace function public.papel_dia(p_staff_id uuid, p_pin text, p_day date default null)
returns jsonb language plpgsql volatile security definer set search_path = public, acct, extensions as $$
declare sw public.paper_sales_switch; v record; days jsonb; sales jsonb; notes jsonb;
begin
  if not public.is_cafe() then return jsonb_build_object('ok', false, 'error', 'no_account'); end if;
  select * into sw from public.paper_sales_switch where id = 1;
  if not coalesce(sw.is_on, false) then return jsonb_build_object('ok', false, 'error', 'switch_off') || public._papel_switch_json(sw); end if;
  select * into v from public._verify_pin(p_staff_id, p_pin, true);
  if v.err is not null then return jsonb_build_object('ok', false, 'error', v.err); end if;
  if p_day is not null and (p_day < sw.from_day or p_day > sw.to_day) then
    return jsonb_build_object('ok', false, 'error', 'outside_window') || public._papel_switch_json(sw); end if;
  if p_day is null then
    insert into public.audit_log (action, manager_id, manager_name, target_id, summary, details)
      values ('papel_abrir', v.sid, v.sname, 'paper_sales', 'abrió Ventas en papel',
              jsonb_build_object('from', sw.from_day, 'to', sw.to_day, 'by_login', auth.uid()));
  end if;
  -- every day of the window: what the system has by method, apart from what came from paper, the register and the books
  select coalesce(jsonb_agg(jsonb_build_object(
           'day', d.day,
           'register', case when r.id is null then 'none' when r.closed_at is null then 'open' else 'closed' end,
           'entries', (select count(*) from acct.entries e where e.source = 'day' and e.source_key like 'day:' || d.day || ':%'),
           -- the books hold what the day has now (as acct.post_day compares them): false while something is still to post
           'books_ok', not exists (
             select 1 from acct.day_target(d.day) t
               full join (select l.account, sum(l.debit - l.credit) as amount from acct.lines l join acct.entries e on e.id = l.entry_id
                           where e.source = 'day' and e.source_key like 'day:' || d.day || ':%' group by l.account) po on po.account = t.account
              where coalesce(t.amount, 0) <> coalesce(po.amount, 0)),
           'paper', (select jsonb_build_object('count', count(*), 'total', coalesce(sum(o.total_crc), 0),
                                               'cash_crc', coalesce(sum(o.total_crc) filter (where o.payment_method = 'cash_crc'), 0),
                                               'card', coalesce(sum(o.total_crc) filter (where o.payment_method = 'card'), 0),
                                               'sinpe', coalesce(sum(o.total_crc) filter (where o.payment_method = 'sinpe'), 0))
                       from public.orders o join public.paper_notes pn on pn.order_id = o.id
                      where o.business_date = d.day and o.voided_at is null),
           'system', (select jsonb_build_object('count', count(*), 'total', coalesce(sum(o.total_crc), 0),
                                                'cash_crc', coalesce(sum(o.total_crc) filter (where o.payment_method = 'cash_crc'), 0),
                                                'cash_usd', coalesce(sum(o.total_crc) filter (where o.payment_method = 'cash_usd'), 0),
                                                'card', coalesce(sum(o.total_crc) filter (where o.payment_method = 'card'), 0),
                                                'sinpe', coalesce(sum(o.total_crc) filter (where o.payment_method = 'sinpe'), 0),
                                                'other', coalesce(sum(o.total_crc) filter (where o.payment_method not in ('cash_crc', 'cash_usd', 'card', 'sinpe')), 0))
                        from public.orders o
                       where o.business_date = d.day and o.voided_at is null and coalesce(o.paid, true)
                         and not exists (select 1 from public.paper_notes pn where pn.order_id = o.id))
         ) order by d.day), '[]')
    into days
    from (select generate_series(sw.from_day, sw.to_day, interval '1 day')::date as day) d
    left join public.register_days r on r.business_date = d.day;
  if p_day is not null then
    select coalesce(jsonb_agg(jsonb_build_object(
             'order_id', o.id, 'receipt_no', o.receipt_no, 'time', to_char(o.created_at at time zone 'America/Costa_Rica', 'HH24:MI'),
             'total_crc', o.total_crc, 'payment_method', o.payment_method, 'station', o.station, 'label', o.guest_name,
             'paper', pn.number, 'voided', o.voided_at is not null, 'refunded', o.refunded_at is not null, 'flags', to_jsonb(o.flags),
             'part_of', o.part_of is not null,
             'items', (select string_agg(i.qty || '× ' || i.item_name, ', ' order by i.id) from public.order_items i where i.order_id = o.id))
           order by o.created_at, o.receipt_no), '[]')
      into sales
      from public.orders o left join public.paper_notes pn on pn.order_id = o.id
     where o.business_date = p_day and coalesce(o.paid, true) and o.refund_of is null;
    select coalesce(jsonb_agg(jsonb_build_object(
             'number', pn.number, 'order_id', pn.order_id, 'receipt_no', o.receipt_no, 'day', pn.business_date,
             'time', to_char(pn.sold_at at time zone 'America/Costa_Rica', 'HH24:MI'), 'payment_method', pn.payment_method,
             'total_crc', pn.total_crc, 'lines', pn.lines, 'cashier', pn.cashier_name, 'entered_by', pn.entered_by,
             'approved_by', pn.approved_name, 'entered_at', pn.entered_at, 'voided', o.voided_at is not null, 'void_reason', o.void_reason,
             'stock_already_counted', (select count(*) from public.paper_note_stock_skips k where k.order_id = pn.order_id))
           order by pn.number), '[]')
      into notes
      from public.paper_notes pn left join public.orders o on o.id = pn.order_id
     where pn.business_date = p_day;
  end if;
  return jsonb_build_object('ok', true, 'manager', v.sname, 'days', days, 'day', p_day, 'sales', sales, 'notes', notes)
         || jsonb_build_object('switch', public._papel_switch_json(sw));
end $$;
revoke all on function public.papel_dia(uuid, text, date) from public, anon;
grant execute on function public.papel_dia(uuid, text, date) to authenticated;

-- 7) record one note ----------------------------------------------------------------------------------------------------------
-- p_nota: {number, day 'YYYY-MM-DD', time 'HH:MM', payment_method cash_crc|card|sinpe, lines [{menu_item_id, price_crc, qty}],
--          cashier_id (or null), entered_by_id (or null), station, confirm_similar (true once the page showed the look-alikes)}
create or replace function public._papel_registrar(p_staff_id uuid, p_pin text, p_nota jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare sw public.paper_sales_switch; v record; num text; d date; tm text; s timestamptz; meth text; l jsonb; mi record;
        lines jsonb := '[]'; items jsonb := '[]'; tot bigint := 0; q int; pr int; oid uuid; ex public.paper_notes; same boolean;
        cash_id uuid; cash_name text; ent_id uuid; ent_name text; st text; r jsonb; o public.orders; typed uuid; looks jsonb;
        sk jsonb; reg public.register_days; what text;
begin
  if not public.is_cafe() then return jsonb_build_object('ok', false, 'error', 'no_account'); end if;
  select * into sw from public.paper_sales_switch where id = 1;
  if not coalesce(sw.is_on, false) then return jsonb_build_object('ok', false, 'error', 'switch_off'); end if;
  select * into v from public._verify_pin(p_staff_id, p_pin, true);
  if v.err is not null then return jsonb_build_object('ok', false, 'error', v.err); end if;
  if p_nota is null or jsonb_typeof(p_nota) <> 'object' then return jsonb_build_object('ok', false, 'error', 'bad_payload'); end if;

  -- the number, and whether this note is already in (whatever day or device it was typed on)
  num := public._papel_numero(p_nota->>'number');
  if num is null then return jsonb_build_object('ok', false, 'error', 'bad_number'); end if;
  perform pg_advisory_xact_lock(hashtextextended('canopy.papel:' || num, 0));   -- the same note typed on two devices at once
  select * into ex from public.paper_notes where number = num;
  if ex.number is not null or exists (select 1 from public.orders where id = public._papel_uuid(num)) then
    begin d := nullif(p_nota->>'day', '')::date; exception when others then d := null; end;
    same := ex.number is not null and ex.business_date is not distinct from d and ex.payment_method = coalesce(p_nota->>'payment_method', '')
            and ex.total_crc = (select coalesce(sum((x->>'price_crc')::numeric * (x->>'qty')::numeric), -1)
                                  from jsonb_array_elements(case when jsonb_typeof(p_nota->'lines') = 'array' then p_nota->'lines' else '[]' end) x
                                 where coalesce(x->>'price_crc', '') ~ '^[0-9]{1,7}$' and coalesce(x->>'qty', '') ~ '^[0-9]{1,3}$');
    return jsonb_build_object('ok', false, 'error', 'already', 'number', num, 'same', coalesce(same, false),
                              'existing', public._papel_order_brief(coalesce(ex.order_id, public._papel_uuid(num)))
                                          || jsonb_build_object('entered_at', ex.entered_at, 'approved_by', ex.approved_name));
  end if;

  -- the day and the hour: before today, inside the window, its register not left open, the number's own day
  begin d := (p_nota->>'day')::date; exception when others then d := null; end;
  if d is null then return jsonb_build_object('ok', false, 'error', 'bad_day'); end if;
  if d >= public.cr_today() then return jsonb_build_object('ok', false, 'error', 'not_past'); end if;
  if d < sw.from_day or d > sw.to_day then
    return jsonb_build_object('ok', false, 'error', 'outside_window', 'from', sw.from_day, 'to', sw.to_day); end if;
  if substr(num, 2, 2)::int <> extract(day from d)::int then
    return jsonb_build_object('ok', false, 'error', 'number_day_mismatch', 'number', num, 'day', d); end if;
  tm := coalesce(p_nota->>'time', '');
  if tm !~ '^([01]?[0-9]|2[0-3]):[0-5][0-9]$' then return jsonb_build_object('ok', false, 'error', 'bad_time'); end if;
  s := (d + tm::time)::timestamp at time zone 'America/Costa_Rica';
  select * into reg from public.register_days where business_date = d;
  if reg.id is not null and reg.closed_at is null then
    return jsonb_build_object('ok', false, 'error', 'register_open', 'day', d); end if;

  -- how it was paid, and the lines (products of the menu at the note's own price)
  meth := coalesce(p_nota->>'payment_method', '');
  if meth not in ('cash_crc', 'card', 'sinpe') then return jsonb_build_object('ok', false, 'error', 'bad_method'); end if;
  if jsonb_typeof(p_nota->'lines') <> 'array' or jsonb_array_length(p_nota->'lines') = 0 then
    return jsonb_build_object('ok', false, 'error', 'no_lines'); end if;
  if jsonb_array_length(p_nota->'lines') > 40 then return jsonb_build_object('ok', false, 'error', 'too_many'); end if;
  for l in select * from jsonb_array_elements(p_nota->'lines') loop
    if coalesce(l->>'menu_item_id', '') !~* '^[0-9a-f-]{36}$' or coalesce(l->>'qty', '') !~ '^[0-9]{1,3}$'
       or coalesce(l->>'price_crc', '') !~ '^[0-9]{1,7}$' then
      return jsonb_build_object('ok', false, 'error', 'bad_line'); end if;
    q := (l->>'qty')::int; pr := (l->>'price_crc')::int;
    if q < 1 or q > 50 or pr < 1 or pr > 1000000 then return jsonb_build_object('ok', false, 'error', 'bad_line'); end if;
    select m.id, m.name into mi from public.menu_items m where m.id = (l->>'menu_item_id')::uuid;
    if mi.id is null then return jsonb_build_object('ok', false, 'error', 'unknown_item'); end if;
    lines := lines || jsonb_build_object('menu_item_id', mi.id, 'name', mi.name, 'price_crc', pr, 'qty', q);
    items := items || jsonb_build_object('item_name', mi.name, 'price_crc', pr, 'qty', q, 'menu_item_id', mi.id);
    tot := tot + pr::bigint * q;
  end loop;
  if tot <= 0 or tot > 10000000 then return jsonb_build_object('ok', false, 'error', 'bad_total'); end if;
  if p_nota ? 'total_crc' and (p_nota->>'total_crc') is distinct from tot::text then
    return jsonb_build_object('ok', false, 'error', 'total_mismatch', 'total_crc', tot); end if;

  -- the same note typed in Caja under the guide's old option A, with its number in «Nombre o mesa»: its money already
  -- counts (on the day it was typed). Refused while that sale stands; once it is refunded or voided, the note goes in
  select o2.id into typed from public.orders o2
   where o2.created_at >= public.cr_day_start(sw.from_day) and o2.guest_name ~* '^\s*p'
     and public._papel_numero(o2.guest_name) = num and o2.voided_at is null and o2.refund_of is null
     and coalesce(o2.status, '') <> 'cancelled' and o2.refunded_at is null
     and not exists (select 1 from public.orders x where x.refund_of = o2.id and x.voided_at is null)
     and not exists (select 1 from public.paper_notes pn where pn.order_id = o2.id)
   order by o2.created_at limit 1;
  if typed is not null then
    return jsonb_build_object('ok', false, 'error', 'typed_in_caja', 'number', num, 'existing', public._papel_order_brief(typed)); end if;

  -- a sale of the system that same day, same total and method, within an hour: maybe the same sale (a till kept it and
  -- uploaded it); the page shows them and sends confirm_similar once the manager has looked
  select coalesce(jsonb_agg(public._papel_order_brief(o3.id) order by o3.created_at), '[]') into looks
    from public.orders o3
   where o3.business_date = d and o3.voided_at is null and coalesce(o3.paid, true) and o3.part_of is null and o3.refund_of is null
     and o3.total_crc = tot and o3.payment_method = meth
     and o3.created_at between s - interval '60 minutes' and s + interval '60 minutes'
     and not exists (select 1 from public.paper_notes pn where pn.order_id = o3.id);
  if jsonb_array_length(looks) > 0 and coalesce(p_nota->>'confirm_similar', '') <> 'true' then
    return jsonb_build_object('ok', false, 'error', 'similar', 'number', num, 'similar', looks); end if;

  -- who took the money (the note), who typed it (the page): active people of the team, or nobody
  begin cash_id := nullif(p_nota->>'cashier_id', '')::uuid; exception when others then cash_id := null; end;
  if cash_id is not null then
    select name into cash_name from public.staff where id = cash_id and active;
    if cash_name is null then return jsonb_build_object('ok', false, 'error', 'unknown_cashier'); end if;
  end if;
  begin ent_id := nullif(p_nota->>'entered_by_id', '')::uuid; exception when others then ent_id := null; end;
  if ent_id is not null then select name into ent_name from public.staff where id = ent_id and active; end if;
  if ent_name is null then ent_id := v.sid; ent_name := v.sname; end if;
  st := nullif(left(trim(coalesce(p_nota->>'station', '')), 40), '');

  -- the record: the note first (its sold_at dates the stock), then the sale through the Caja's own function
  oid := public._papel_uuid(num);
  insert into public.paper_notes (number, order_id, business_date, sold_at, payment_method, total_crc, lines, cashier_id, cashier_name,
                                  entered_by_id, entered_by, approved_id, approved_name, station, session_id)
    values (num, oid, d, s, meth, tot, lines, cash_id, cash_name, ent_id, ent_name, v.sid, v.sname, st,
            nullif(coalesce(auth.jwt() ->> 'session_id', ''), ''));
  r := public.pos_record_sale(jsonb_build_object(
         'id', oid, 'created_at', s, 'total_crc', tot, 'subtotal_crc', tot, 'discount_crc', 0, 'payment_method', meth,
         'paid', true, 'status', 'done', 'source', 'front', 'needs_kitchen', false, 'station', 'Papel',
         'notes', left('Venta en papel · ' || num || ' · registró ' || ent_name || ' · aprobó ' || v.sname, 200),
         'operator', case when cash_id is not null then jsonb_build_object('staff_id', cash_id) else 'null'::jsonb end,
         'items', items));
  if not coalesce((r->>'ok')::boolean, false) or coalesce((r->>'already')::boolean, false) then
    raise exception 'papel_failed: la venta de la nota % no se pudo registrar (%)', num, r using errcode = 'P0001';
  end if;
  update public.orders set flags = array_append(coalesce(flags, '{}'), 'paper_sale')
   where id = oid and not ('paper_sale' = any(coalesce(flags, '{}')));
  select * into o from public.orders where id = oid;
  select coalesce(jsonb_agg(jsonb_build_object('item', si.name, 'qty', k.qty, 'unit_cost', k.unit_cost,
                                               'count_day', (k.count_at at time zone 'America/Costa_Rica')::date) order by si.name), '[]')
    into sk from public.paper_note_stock_skips k join public.stock_items si on si.id = k.item_id where k.order_id = oid;
  what := num || ' · ' || to_char(d, 'DD/MM/YYYY') || ' ' || tm || ' · ₡' || tot || ' · ' || meth;
  insert into public.audit_log (action, manager_id, manager_name, target_id, summary, details)
    values ('papel_venta', v.sid, v.sname, oid::text, 'venta en papel registrada: ' || what,
            jsonb_build_object('number', num, 'business_date', d, 'sold_at', s, 'payment_method', meth, 'total_crc', tot,
                               'receipt_no', o.receipt_no, 'cashier', cash_name, 'entered_by', ent_name, 'station', st,
                               'flags', to_jsonb(o.flags), 'similar_confirmed', jsonb_array_length(looks) > 0,
                               'stock_already_counted', sk, 'by_login', auth.uid()));
  return jsonb_build_object('ok', true, 'number', num, 'order_id', oid, 'receipt_no', o.receipt_no, 'day', d, 'time', tm,
                            'total_crc', tot, 'payment_method', meth, 'flags', to_jsonb(o.flags), 'stock_already_counted', sk);
end $$;
revoke all on function public._papel_registrar(uuid, text, jsonb) from public, anon, authenticated;

-- the page's call: the note as above; every refusal of a note (after the manager's PIN was right) is written to the log,
-- so the owner and the accountant see what was tried and why it did not go in (supabase/tools/ventas-papel.sql)
create or replace function public.papel_registrar(p_staff_id uuid, p_pin text, p_nota jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare r jsonb; e text;
begin
  r := public._papel_registrar(p_staff_id, p_pin, p_nota);
  e := r ->> 'error';
  if e is not null and e not in ('no_account', 'switch_off', 'bad_pin', 'locked', 'not_manager', 'inactive', 'unknown_staff') then
    insert into public.audit_log (action, manager_id, manager_name, target_id, summary, details)
      values ('papel_rechazada', p_staff_id, (select name from public.staff where id = p_staff_id),
              coalesce(r ->> 'number', public._papel_numero(p_nota ->> 'number'), left(coalesce(p_nota ->> 'number', ''), 20)),
              'nota en papel no registrada: ' || e,
              jsonb_build_object('error', e, 'number', coalesce(r ->> 'number', public._papel_numero(p_nota ->> 'number')),
                                 'typed', left(coalesce(p_nota ->> 'number', ''), 20), 'day', left(coalesce(p_nota ->> 'day', ''), 10),
                                 'time', left(coalesce(p_nota ->> 'time', ''), 5), 'payment_method', left(coalesce(p_nota ->> 'payment_method', ''), 10),
                                 'existing', r -> 'existing', 'similar', r -> 'similar', 'by_login', auth.uid()));
  end if;
  return r;
end $$;
revoke all on function public.papel_registrar(uuid, text, jsonb) from public, anon;
grant execute on function public.papel_registrar(uuid, text, jsonb) to authenticated;

-- 8) void a note typed wrong: the sale stays, voided; its day stops counting it; the number stays used ---------------------
create or replace function public.papel_anular(p_staff_id uuid, p_pin text, p_number text, p_reason text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare sw public.paper_sales_switch; v record; num text; pn public.paper_notes; o public.orders; why text;
begin
  if not public.is_cafe() then return jsonb_build_object('ok', false, 'error', 'no_account'); end if;
  select * into sw from public.paper_sales_switch where id = 1;
  if not coalesce(sw.is_on, false) then return jsonb_build_object('ok', false, 'error', 'switch_off'); end if;
  select * into v from public._verify_pin(p_staff_id, p_pin, true);
  if v.err is not null then return jsonb_build_object('ok', false, 'error', v.err); end if;
  why := left(trim(coalesce(p_reason, '')), 160);
  if why = '' then return jsonb_build_object('ok', false, 'error', 'missing_reason'); end if;
  num := public._papel_numero(p_number);
  select * into pn from public.paper_notes where number = num;
  if pn.number is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  select * into o from public.orders where id = pn.order_id for update;
  if o.id is null then return jsonb_build_object('ok', false, 'error', 'not_found'); end if;
  if o.voided_at is not null then return jsonb_build_object('ok', false, 'error', 'already_voided'); end if;
  if o.refunded_at is not null or exists (select 1 from public.orders x where x.refund_of = o.id and x.voided_at is null) then
    return jsonb_build_object('ok', false, 'error', 'refunded'); end if;
  update public.orders set voided_at = now(), voided_by = v.sid, void_reason = 'Nota en papel anulada: ' || why where id = o.id;
  insert into public.audit_log (action, manager_id, manager_name, target_id, summary, details)
    values ('papel_anular', v.sid, v.sname, o.id::text, 'nota en papel anulada: ' || num || ' · ' || why,
            jsonb_build_object('number', num, 'business_date', pn.business_date, 'total_crc', pn.total_crc, 'payment_method', pn.payment_method,
                               'receipt_no', o.receipt_no, 'reason', why, 'by_login', auth.uid()));
  return jsonb_build_object('ok', true, 'number', num, 'order_id', o.id, 'receipt_no', o.receipt_no);
end $$;
revoke all on function public.papel_anular(uuid, text, text, text) from public, anon;
grant execute on function public.papel_anular(uuid, text, text, text) to authenticated;

select canopy.migration_end(41, 'ventas_papel');
notify pgrst, 'reload schema';
