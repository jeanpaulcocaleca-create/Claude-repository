/* Version 1, «La Caja sigue vendiendo» (D-071): the kitchen screen and the time clock when Supabase refuses or does
   not answer (the stand-in itself answers 402, 429, 503, never answers, or cannot be reached; or no connection).
   Kitchen: it says it is not receiving orders, never the false «Nada que preparar por ahora.», keeps its tickets with
   their colours moving by elapsed time, also after a reload, and comes back by itself.
   Time clock: the team's names from the last good read and the paper sheet, in Spanish; no punch kept on the device
   (that is version 6); back by itself. */
'use strict';
const assert = require('assert');
const { page, goto, until, settle, sql, STAFF, PINS } = require('../lib');

const KEY = 'sb-127-auth-token';
const FAULT = {
  402: { status: 402, body: { code: 'exceed_cached_egress_quota', message: 'Service for this project is restricted due to the following violations: exceed_cached_egress_quota.' } },
  429: { status: 429, body: { code: 'over_request_rate_limit', message: 'Too many requests' } },
  503: { status: 503, type: 'text/plain', body: 'Service Unavailable' },
  hang: { hang: true }
};
const ES = {
  note: 'Esta pantalla no está recibiendo pedidos.',
  why: 'El sistema no responde. Los pedidos nuevos llegan desde la caja en una comanda de papel.',
  whyOff: 'Este aparato no tiene internet.',
  nothing: 'Nada que preparar por ahora.',
  clockTitle: 'El sistema no responde',
  clockPaper: 'Ahora no se pueden guardar marcas. Anote en la hoja de papel su nombre, la fecha y la hora de entrada o de salida; un encargado la pasa después a Horas.',
  punchDown: 'No se guardó: el sistema no responde. Anote su hora en la hoja de papel; un encargado la pasa después.',
  paperCard: 'Anótelo en la hoja de papel',
  tap: (n) => n + ': anote su hora en la hoja de papel. Ahora no se puede guardar.'
};
const SANDWICH = 'b0000000-0000-4000-8000-0000000000a1';
const OID = 'd0000000-0000-4000-8000-0000000431c1';
/* a kitchen ticket that has waited 19 min 52 s: amber now, red within seconds */
function oldTicket() {
  sql(`insert into menu_categories (id, name, sort, kitchen) values ('b0000000-0000-4000-8000-0000000000c1', 'Test Kitchen', 20, true);
       insert into menu_items (id, category_id, name, price_crc, sort, available) values ('${SANDWICH}', 'b0000000-0000-4000-8000-0000000000c1', 'T Sandwich', 4000, 1, true);
       insert into orders (id, created_at, total_crc, payment_method, status, paid, source, station, pickup_number, needs_kitchen)
         values ('${OID}', now() - interval '19 minutes 52 seconds', 4000, 'card', 'preparing', true, 'front', 'Caja', 7, true);
       update orders set accepted_at = created_at where id = '${OID}';
       insert into order_items (order_id, item_name, price_crc, qty) values ('${OID}', 'T Sandwich', 4000, 1);`);
}
const text = async (pg, sel) => ((await pg.locator(sel).textContent()) || '').replace(/\s+/g, ' ').trim();
const noErrors = (...pgs) => assert.deepStrictEqual([].concat(...pgs.map((p) => p.errors)), [], 'no page errors');
/* the failure, and its end */
async function fail(m, pg, setFault, setOffline) {
  if (m === 'unreachable') setOffline(true);
  else if (m === 'offline') await pg.context().setOffline(true);
  else setFault(FAULT[m]);
}
async function heal(m, pg, setFault, setOffline) {
  if (m === 'unreachable') setOffline(false);
  else if (m === 'offline') await pg.context().setOffline(false);
  else setFault(null);
}

module.exports.tests = [
  {
    name: 'kitchen: under a 402 it says it is not receiving orders (never «Nada que preparar»), its ticket turns red by elapsed time with no read, a reload keeps the notice, and it comes back by itself',
    run: async ({ browser, setFault, faulted }) => {
      oldTicket();
      const k = await page(browser, { login: 'cafe', lang: 'es' });
      await goto(k, '/kitchen');
      const tk = k.locator(`.tk[data-id="${OID}"]`);
      await tk.waitFor({ timeout: 15000 });
      assert.ok(/\bwarn\b/.test(await tk.getAttribute('class')), 'amber after 19 minutes');
      await settle(k);
      setFault(FAULT[402]);
      await until(async () => (await k.isVisible('#kNote')) && (await text(k, '#kNote b')) === ES.note && (await text(k, '#kWhy')) === ES.why, 15000, 'the notice');
      assert.ok(await tk.isVisible(), 'the last ticket stays on the screen');
      const reads = faulted().length;
      await until(async () => /\blate\b/.test(await tk.getAttribute('class')), 15000, 'red at 20 minutes, with no read');
      assert.ok(faulted().length - reads <= 2, 'while the system refuses it looks at most every 15 s (' + (faulted().length - reads) + ')');
      // a reload while it still refuses: the screen from the device, the notice, never «nothing to prepare»
      await k.reload({ waitUntil: 'domcontentloaded' });
      await k.waitForSelector('#appView:not([hidden])', { timeout: 10000 });
      for (let i = 0; i < 12; i++) {
        assert.ok((await text(k, '#board')).indexOf(ES.nothing) < 0, 'never «' + ES.nothing + '» while it cannot read');
        if (await k.isVisible('#kNote')) break;
        await k.waitForTimeout(500);
      }
      await until(async () => await k.isVisible('#kNote'), 15000, 'the notice after the reload');
      assert.ok((await text(k, '#board')).indexOf(ES.nothing) < 0, 'not after the reload either');
      assert.ok(await k.isHidden('#loginView'), 'still signed in');
      // the system answers again: the ticket is back, the notice goes
      setFault(null);
      await until(async () => (await k.isHidden('#kNote')) && (await tk.isVisible()), 30000, 'back by itself');
      // «nothing to prepare» is still said when it is true
      sql(`update orders set status = 'ready', ready_at = now() where id = '${OID}'`);
      await until(async () => (await text(k, '#board')) === ES.nothing, 15000, 'nothing to prepare, when true');
      noErrors(k);
    }
  },
  {
    name: 'kitchen: 429, 503, a read that never answers, the system unreachable and no connection each show the notice and keep the ticket; back by itself each time',
    run: async ({ browser, setFault, setOffline }) => {
      oldTicket();
      const k = await page(browser, { login: 'cafe', lang: 'es' });
      await goto(k, '/kitchen');
      const tk = k.locator(`.tk[data-id="${OID}"]`);
      await tk.waitFor({ timeout: 15000 });
      await settle(k);
      for (const m of ['429', '503', 'hang', 'unreachable', 'offline']) {
        await fail(m, k, setFault, setOffline);
        await until(async () => await k.isVisible('#kNote'), 45000, m + ': the notice');
        await until(async () => (await text(k, '#kNote b')) === ES.note && (await text(k, '#kWhy')) === (m === 'offline' ? ES.whyOff : ES.why), 15000,
                    m + ': why: ' + await text(k, '#kWhy'));
        assert.ok(await tk.isVisible(), m + ': the ticket stays');
        assert.ok((await text(k, '#board')).indexOf(ES.nothing) < 0, m + ': never «nothing to prepare»');
        await heal(m, k, setFault, setOffline);
        await k.evaluate(() => { kTried = 0; return poll(); });
        await until(async () => await k.isHidden('#kNote'), 30000, m + ': back by itself');
      }
      noErrors(k);
    }
  },
  {
    name: 'time clock: a punch under a 402 says, in Spanish, to write it on paper and keeps nothing; a reload shows the names of the last read with the paper sheet; tapping a name punches nothing; back by itself',
    run: async ({ browser, setFault, faulted }) => {
      const tc = await page(browser, { login: 'cafe', lang: 'es' });
      await goto(tc, '/time');
      await until(async () => (await tc.locator('#staffGrid .scard').count()) >= 4, 15000, 'the team');
      await settle(tc);
      const entries = sql(`select count(*) from time_entries`);
      await tc.locator('#staffGrid .scard', { hasText: 'Marta' }).click();
      await tc.waitForSelector('#pinModal:not([hidden])');
      for (const d of PINS.marta) await tc.click(`#pinPad button[data-k="${d}"]`);
      setFault(FAULT[402]);
      await tc.click('#pinGo');
      await until(async () => (await text(tc, '#pinErr')) === ES.punchDown, 15000, 'the punch says paper: ' + await text(tc, '#pinErr'));
      assert.ok(faulted().some((x) => /clock_punch/.test(x)), 'the punch was refused by the system');
      assert.strictEqual(sql(`select count(*) from time_entries`), entries, 'no punch saved');
      await tc.click('#pinCancel');
      assert.ok(await tc.isVisible('#downCard'), 'the paper sheet card');
      // a reload while it still refuses: the names of the last good read, the paper sheet
      await tc.reload({ waitUntil: 'domcontentloaded' });
      await until(async () => await tc.isVisible('#downCard'), 20000, 'the paper sheet after the reload');
      assert.strictEqual(await text(tc, '#downCard h2'), ES.clockTitle);
      assert.strictEqual(await text(tc, '#downCard p:not(.hint)'), ES.clockPaper);
      const names = await tc.evaluate(() => [...document.querySelectorAll('#staffGrid .scard .nm')].map((x) => x.textContent));
      assert.deepStrictEqual(names.sort(), ['Ana', 'Dueño', 'Luis', 'Marta'], 'the team from the last read');
      assert.deepStrictEqual(await tc.evaluate(() => [...new Set([...document.querySelectorAll('#staffGrid .scard .st')].map((x) => x.textContent))]), [ES.paperCard]);
      const punches = faulted().filter((x) => /clock_punch/.test(x)).length;
      await tc.locator('#staffGrid .scard', { hasText: 'Luis' }).click();
      await until(async () => (await text(tc, '#toast')) === ES.tap('Luis'), 5000, 'the paper sheet, again');
      assert.ok(await tc.isHidden('#pinModal'), 'no PIN asked');
      assert.strictEqual(faulted().filter((x) => /clock_punch/.test(x)).length, punches, 'no punch sent');
      // no English left on the screen of a day without the system
      const body = await tc.evaluate(() => document.body.innerText);
      assert.ok(!/Could not|Check the connection|Failed to fetch/.test(body), 'all in Spanish: ' + (body.match(/.{0,80}(Could not|Check the connection|Failed to fetch).{0,80}/) || [''])[0]);
      setFault(null);
      await until(async () => (await tc.isHidden('#downCard')) && (await tc.locator('#staffGrid .scard.paper').count()) === 0, 45000, 'back by itself');
      assert.ok(await tc.isHidden('#loginView'));
      noErrors(tc);
    }
  },
  {
    name: 'time clock: 429, 503, a read that never answers, the system unreachable and no connection each send the staff to the paper sheet; a server error on a punch reads in Spanish',
    run: async ({ browser, setFault, setOffline }) => {
      const tc = await page(browser, { login: 'cafe', lang: 'es' });
      await goto(tc, '/time');
      await until(async () => (await tc.locator('#staffGrid .scard').count()) >= 4, 15000, 'the team');
      await settle(tc);
      for (const m of ['429', '503', 'hang', 'unreachable', 'offline']) {
        await fail(m, tc, setFault, setOffline);
        await tc.evaluate(() => loadClock());
        await until(async () => await tc.isVisible('#downCard'), 45000, m + ': the paper sheet');
        assert.strictEqual(await tc.locator('#staffGrid .scard.paper').count(), 4, m + ': the names');
        await heal(m, tc, setFault, setOffline);
        await tc.evaluate(() => loadClock());
        await until(async () => await tc.isHidden('#downCard'), 30000, m + ': back');
      }
      // a refusal of that punch only (not of the system): «No se pudo guardar: …», not English
      await tc.route(/rpc\/clock_punch/, (r) => r.fulfill({ status: 400, contentType: 'application/json', headers: { 'access-control-allow-origin': '*' },
        body: JSON.stringify({ code: 'P0001', message: 'something the server said' }) }));
      await tc.locator('#staffGrid .scard', { hasText: 'Ana' }).click();
      await tc.waitForSelector('#pinModal:not([hidden])');
      for (const d of PINS.ana) await tc.click(`#pinPad button[data-k="${d}"]`);
      await tc.click('#pinGo');
      await until(async () => /^No se pudo guardar: something the server said$/.test(await text(tc, '#pinErr')), 10000, 'in Spanish: ' + await text(tc, '#pinErr'));
      noErrors(tc);
    }
  }
];
