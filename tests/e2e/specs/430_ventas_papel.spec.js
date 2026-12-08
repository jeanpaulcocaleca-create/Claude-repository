/* Version 0 of the plan after the November 2026 outage (migration 0041): the «Ventas en papel» page (papel.html) with the
   café login and a manager's PIN, the switch the owner or the accountant turns on in Accounting › Income, a note recorded
   on its real day and never twice, a day whose register is still open, «Post from … to …» with its result and the closed
   month explained, the paper flag in Sales, and an earlier week in the Time clock. Spanish first. */
'use strict';
const assert = require('assert');
const { page, goto, until, sql, STAFF, PINS } = require('../lib');

const CAFE = 'c0000000-0000-4000-8000-000000000001';
const day = (n) => sql(`select (cr_today() - ${n})::text`);
const dd = (n) => sql(`select to_char(cr_today() - ${n}, 'DD')`);
const americano = () => sql(`select id from menu_items where name = 'Americano'`);
/* d4: its register left open · d3: register closed · d2: no register; the window is d4 to d2 */
function seed(on) {
  sql(`insert into register_days (business_date, opened_by_name, float_crc, opened_at) values (cr_today() - 4, 'Ana', 40000, now() - interval '4 days');
       insert into register_days (business_date, opened_by_name, float_crc, opened_at, closed_at, closed_by_name, expected_cash_crc, cash_counted_crc, cash_diff_crc)
         values (cr_today() - 3, 'Ana', 40000, now() - interval '3 days', now() - interval '3 days' + interval '10 hours', 'Ana', 40000, 40000, 0)`);
  if (on) sql(`update paper_sales_switch set is_on = true, from_day = cr_today() - 4, to_day = cr_today() - 2, accountant_name = 'Contadora E2E',
                 approved_on = cr_today() - 1, changed_by = 'prueba', changed_at = now() where id = 1`);
}
/* a call as the café login, through the server's function (as the page makes it) */
function asCafe(q) {
  const out = sql(`select set_config('request.jwt.claims', '{"sub":"${CAFE}","role":"authenticated","aal":"aal1"}', false); select set_config('request.jwt.claim.sub', '${CAFE}', false); set role authenticated; ${q}; reset role;`);
  return out.split('\n').filter((l) => !/^(SET|RESET)$/.test(l)).pop();
}
function note(num, n, time, method, price, qty) {
  return asCafe(`select public.papel_registrar('${STAFF.ana}', '${PINS.ana}', jsonb_build_object('number', '${num}', 'day', cr_today() - ${n}, 'time', '${time}', 'payment_method', '${method}',
                  'lines', jsonb_build_array(jsonb_build_object('menu_item_id', '${americano()}', 'price_crc', ${price}, 'qty', ${qty || 1})))) ->> 'ok'`);
}
async function openPaper(browser, lang) {
  const pg = await page(browser, { login: 'cafe', lang: lang || 'en' });
  await goto(pg, '/papel');
  await pg.waitForSelector('#appView:not([hidden])', { timeout: 15000 });
  return pg;
}
async function gate(pg, pin) {
  await pg.waitForSelector('#gate:not([hidden])', { timeout: 10000 });
  await until(async () => (await pg.locator('#gateMgr option').count()) > 0, 8000, 'the managers in the gate');
  await pg.selectOption('#gateMgr', STAFF.ana);
  await pg.type('#gatePin', pin || PINS.ana);
  await pg.click('#gateForm button[type=submit]');
}
async function openDay(pg, d) {
  await pg.locator(`#daysBody button[data-day="${d}"]`).click();
  await until(async () => pg.locator('#dayView').isVisible(), 8000, 'the day ' + d);
}
async function fillNote(pg, seq, time, method, qty) {
  await pg.fill('#nNum', seq);
  await pg.fill('#nTime', time);
  await pg.check(`input[name=nMethod][value=${method}]`);
  await pg.selectOption('#pItem', americano());
  await pg.fill('#pQty', String(qty || 1));
  await pg.click('#pAdd');
}
async function contab(browser) {
  const pg = await page(browser, { login: 'accountant', aal: 'aal2', lang: 'en' });
  await goto(pg, '/contabilidad#ingresos');
  await pg.waitForSelector('#appView:not([hidden])', { timeout: 15000 });
  await pg.waitForSelector('#paperCard #pswBox:not(:has(.loading))', { timeout: 15000 });
  return pg;
}

module.exports.tests = [
  {
    name: 'switched off it says so and who turns it on; the accountant switches it on in Accounting with her name, the date and the days',
    run: async ({ browser }) => {
      seed(false);
      const pg = await openPaper(browser);
      await until(async () => /Off\s+Nothing can be recorded\./.test(await pg.locator('#swState').innerText()), 10000, 'the switch shown off');
      assert.match(await pg.locator('#swState').innerText(), /Accounting › Income › Paper sales/);
      assert.strictEqual(await pg.locator('#gate').isVisible(), false, 'no PIN gate while it is off');
      const ac = await contab(browser);
      await until(async () => /Off/.test(await ac.locator('#pswBox').innerText()), 8000, 'Accounting shows it off');
      await ac.fill('#pswFrom', day(4)); await ac.fill('#pswTo', day(2));
      await ac.fill('#pswDate', day(1));
      await ac.click('#pswOn');
      await until(async () => /Write the name of the accountant who approved\./.test(await ac.locator('#pswErr').innerText()), 8000, 'the name is required');
      await ac.fill('#pswAcc', 'Contadora E2E');
      await ac.click('#pswOn');
      await until(async () => /On\s+Days allowed:/.test(await ac.locator('#pswBox').innerText()), 8000, 'switched on');
      assert.strictEqual(sql(`select is_on || ' ' || from_day || ' ' || to_day || ' ' || accountant_name || ' ' || approved_on from paper_sales_switch`),
                         `true ${day(4)} ${day(2)} Contadora E2E ${day(1)}`);
      assert.strictEqual(sql(`select count(*) from audit_log where action = 'papel_interruptor'`), '1', 'written to the log');
      await pg.reload({ waitUntil: 'domcontentloaded' });
      await pg.waitForSelector('#gate:not([hidden])', { timeout: 10000 });
      assert.match(await pg.locator('#swState').innerText(), /approved by the accountant\s+Contadora E2E/);
      assert.deepStrictEqual(pg.errors.concat(ac.errors), []);
    }
  },
  {
    name: 'a manager\'s PIN opens it; one note goes in on its real day and hour, never twice; a day whose register is open takes none',
    run: async ({ browser }) => {
      seed(true);
      const pg = await openPaper(browser);
      await gate(pg, '0000');
      await until(async () => /That PIN is not right\./.test(await pg.locator('#gateErr').innerText()), 8000, 'a wrong PIN is refused');
      assert.strictEqual(sql(`select failed_pins from staff where id = '${STAFF.ana}'`), '1', 'and counted');
      await pg.type('#gatePin', PINS.ana);
      await pg.click('#gateForm button[type=submit]');
      await pg.waitForSelector('#main:not([hidden])', { timeout: 10000 });
      await until(async () => (await pg.locator('#daysBody tr').count()) === 3, 8000, 'the three days allowed');
      await until(async () => (await pg.locator('#pItem option').count()) > 1, 8000, 'the menu loaded');
      await openDay(pg, day(3));
      assert.strictEqual(await pg.locator('#nPre').innerText(), 'P' + dd(3) + '-', 'the number carries the day');
      await fillNote(pg, '1', '15:00', 'cash_crc', 2);
      assert.match(await pg.locator('#nTotal').innerText(), /^₡3\s000$/);
      await pg.click('#nSave');
      await until(async () => /Recorded\s+P\d\d-001\s+·\s+receipt/.test(await pg.locator('#answer').innerText()), 10000, 'recorded');
      assert.strictEqual(sql(`select n.number || ' ' || o.business_date || ' ' || to_char(o.created_at at time zone 'America/Costa_Rica', 'HH24:MI') || ' ' || o.total_crc || ' ' || ('paper_sale' = any(o.flags)) || ' ' || o.needs_kitchen
                               from paper_notes n join orders o on o.id = n.order_id`), `P${dd(3)}-001 ${day(3)} 15:00 3000 true false`);
      await until(async () => (await pg.locator('#notesBody tr').innerText()).includes('P' + dd(3) + '-001'), 8000, 'the note listed for the day');
      assert.match(await pg.locator('#salesBody').innerText(), /From paper/, 'and among the day\'s sales');
      // the same note again: «ya estaba», nothing twice
      await fillNote(pg, '001', '15:00', 'cash_crc', 2);
      await pg.click('#nSave');
      await until(async () => /This note was already recorded\. Nothing was recorded twice\./.test(await pg.locator('#answer').innerText()), 10000, 'already recorded');
      assert.strictEqual(sql(`select count(*) from paper_notes`) + ' ' + sql(`select count(*) from orders`), '1 1');
      // a day whose register is still open: no note until it is closed
      await openDay(pg, day(4));
      await until(async () => /still open/.test(await pg.locator('#dayNote').innerText()), 8000, 'the open register told');
      assert.strictEqual(await pg.locator('#noteCard').isVisible(), false, 'no note form');
      assert.strictEqual(sql(`select count(*) from audit_log where action = 'papel_abrir'`), '1', 'the opening is in the log');
      // Spanish first
      const es = await openPaper(browser, 'es');
      await until(async () => /Encendido\s+Días permitidos:/.test(await es.locator('#swState').innerText()), 10000, 'the switch in Spanish');
      await gate(es);
      await es.waitForSelector('#main:not([hidden])', { timeout: 10000 });
      assert.match(await es.locator('#main').innerText(), /Los días permitidos[\s\S]*En el sistema[\s\S]*Del papel[\s\S]*caja cerrada[\s\S]*sin caja/i);
      assert.deepStrictEqual(pg.errors.concat(es.errors), []);
    }
  },
  {
    name: 'a look-alike of a till sale asks the manager first; a note typed wrong is voided with a reason and its number stays used',
    run: async ({ browser }) => {
      seed(true);
      // the till uploaded a sale of the day without register at 10:20, ₡1500 card
      sql(`insert into orders (id, created_at, total_crc, payment_method, paid, status, station) values
             ('0d000000-0000-4000-8000-0000000e2e43', (((cr_today() - 2) + time '10:20')::timestamp at time zone 'America/Costa_Rica'), 1500, 'card', true, 'done', 'Barra');
           insert into order_items (order_id, item_name, price_crc, qty) values ('0d000000-0000-4000-8000-0000000e2e43', 'Americano', 1500, 1)`);
      const pg = await openPaper(browser);
      await gate(pg);
      await until(async () => (await pg.locator('#daysBody tr').count()) === 3, 8000, 'the days');
      await until(async () => (await pg.locator('#pItem option').count()) > 1, 8000, 'the menu loaded');
      await openDay(pg, day(2));
      await fillNote(pg, '7', '10:40', 'card', 1);
      await pg.click('#nSave');
      await until(async () => /same total and payment, less than an hour apart/.test(await pg.locator('#answer').innerText()), 10000, 'the look-alike shown');
      assert.match(await pg.locator('#answer').innerText(), /10:20[\s\S]*Barra/, 'naming the till sale');
      assert.strictEqual(sql(`select count(*) from paper_notes`), '0', 'nothing recorded yet');
      await pg.locator('#answer button', { hasText: 'It is another sale: record it' }).click();
      await until(async () => /Recorded\s+P\d\d-007/.test(await pg.locator('#answer').innerText()), 10000, 'recorded once confirmed');
      assert.strictEqual(sql(`select (details ->> 'similar_confirmed') from audit_log where action = 'papel_venta'`), 'true', 'the log says it was confirmed');
      // voided with a reason (the prompt), the number stays used
      pg.onDialog = async (d) => { await d.accept('precio equivocado'); };
      await until(async () => (await pg.locator('#notesBody button', { hasText: 'Void' }).count()) === 1, 8000, 'the void button');
      await pg.locator('#notesBody button', { hasText: 'Void' }).click();
      await until(async () => sql(`select count(*) from orders where voided_at is not null and void_reason = 'Nota en papel anulada: precio equivocado'`) === '1', 8000, 'voided');
      await until(async () => (await pg.locator('#notesBody tr.void').count()) === 1, 8000, 'shown voided');
      await fillNote(pg, '007', '10:40', 'card', 1);
      await pg.click('#nSave');
      await until(async () => /This note was already recorded/.test(await pg.locator('#answer').innerText()), 10000, 'the number stays used');
      assert.deepStrictEqual(pg.errors, []);
    }
  },
  {
    name: 'Accounting posts a range and says what it did; a closed month is explained; Sales shows the paper flag; the Time clock opens an earlier week',
    run: async ({ browser }) => {
      seed(true);
      assert.strictEqual(note('P' + dd(3) + '-001', 3, '11:00', 'card', 1500), 'true', 'fixture: one note on the closed day');
      const ac = await contab(browser);
      await ac.fill('#ppFrom', day(4)); await ac.fill('#ppTo', day(2));
      await ac.click('#ppGo');
      await until(async () => /1\s+entry posted\./.test(await ac.locator('#ppOut').innerText()), 10000, 'the result');
      assert.strictEqual(sql(`select string_agg(memo, ' | ' order by id) from acct.entries where source = 'day'`), 'Ventas y movimientos del ' + sql(`select to_char(cr_today() - 3, 'DD/MM/YYYY')`));
      // the month of those days closed: the page says what posting will do
      sql(`update acct.periods set status = 'closed' where id = to_char(cr_today() - 2, 'YYYYMM')::int`);
      assert.strictEqual(note('P' + dd(2) + '-001', 2, '09:30', 'sinpe', 1500), 'true', 'fixture: another note, on the day without register');
      await ac.reload({ waitUntil: 'domcontentloaded' });
      await ac.waitForSelector('#paperCard #pswBox:not(:has(.loading))', { timeout: 15000 });
      await ac.fill('#ppFrom', day(4)); await ac.fill('#ppTo', day(2));
      await until(async () => /a closed month is never touched/.test(await ac.locator('#ppWarn').innerText()), 8000, 'the closed month explained');
      await ac.click('#ppGo');
      if (sql(`select to_char(cr_today() - 2, 'YYYYMM') = to_char(cr_today(), 'YYYYMM')`) === 't') {
        await until(async () => /It stopped at\s+\d{4}-\d\d-\d\d: its month is closed/.test(await ac.locator('#ppErr').innerText()), 10000, 'today\'s month closed: it stops and says why');
      } else {
        await until(async () => /1\s+entry posted\./.test(await ac.locator('#ppOut').innerText()), 10000, 'posted');
        assert.strictEqual(sql(`select date from acct.entries where source = 'day' order by id desc limit 1`), sql(`select cr_today()::text`), 'dated today');
      }
      // Sales: the paper flag and the note
      const sa = await page(browser, { login: 'owner', aal: 'aal2', lang: 'en' });
      await goto(sa, '/sales');
      await until(async () => /Paper sale · recorded later with its real day and hour/.test(await sa.locator('#txBody').innerText()), 15000, 'the flag in Sales');
      assert.match(await sa.locator('#txBody').innerText(), /Venta en papel · P\d\d-001 · registró Ana · aprobó Ana/);
      // the Time clock: a manager opens an earlier week
      sql(`insert into time_entries (staff_id, clock_in, clock_out) values ('${STAFF.luis}', now() - interval '15 days', now() - interval '15 days' + interval '8 hours')`);
      const tc = await page(browser, { login: 'cafe', lang: 'en' });
      await goto(tc, '/time');
      await until(async () => (await tc.locator('#staffGrid button').count()) > 0, 15000, 'the clock');
      await tc.click('#tabHours');
      await tc.waitForSelector('#hoursPinModal:not([hidden])', { timeout: 10000 });
      await tc.selectOption('#hpWho', STAFF.ana);
      await tc.type('#hpPin', PINS.ana);
      await tc.click('#hoursPinForm button[type=submit]');
      await until(async () => tc.locator('#hoursPinModal').isHidden(), 8000, 'the manager opened the hours');
      await tc.waitForSelector('#pickTab:not([hidden])', { timeout: 8000 });
      await tc.click('#pickTab');
      await tc.waitForSelector('#hPick:not([hidden])', { timeout: 8000 });
      await tc.fill('#hPick', sql(`select (cr_today() - 15)::text`));
      await tc.locator('#hPick').dispatchEvent('change');
      await until(async () => /^Earlier week · from/.test(await tc.locator('#hoursTitle').innerText()) && /Luis/.test(await tc.locator('#hoursBody').innerText()), 10000, 'the earlier week with Luis\'s shift');
      assert.deepStrictEqual(ac.errors.concat(sa.errors, tc.errors), []);
    }
  }
];
