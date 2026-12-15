/* Version 1, «La Caja sigue vendiendo» (D-071): the kitchen screen and the time clock when Supabase refuses or does
   not answer (the stand-in itself answers 402, 429, 503, never answers, or cannot be reached; or no connection).
   Kitchen: it says it is not receiving orders, never the false «Nada que preparar por ahora.», keeps its tickets with
   their colours moving by elapsed time, also after a reload, and comes back by itself.
   Time clock: the team's names from the last good read and the paper sheet, in Spanish; no punch kept on the device
   (that is version 6); back by itself.
   Both: the 402 cases run in a browser with no page routing (lib.barePage), so the browser's own CORS preflight reaches
   the stand-in; the sign-in survives a forced renewal and a browser restart with an expired token; «Cerrar sesión» still
   signs out; a wrong password is refused when the system answers; PostgREST's own outage answer (503 PGRST002) or an
   outage body that mentions «status» is an outage, never «the database needs setting up»; an answer that never came
   back is «not known whether it was saved», never «not saved». */
'use strict';
const assert = require('assert');
const { page, barePage, bareBrowser, bareProfile, goto, until, settle, sql, openRegister, STAFF, PINS } = require('../lib');
const gw = require('../gateway');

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
  tap: (n) => n + ': anote su hora en la hoja de papel. Ahora no se puede guardar.',
  punchUnknown: 'No se sabe si la marca se guardó: el sistema no contestó. Anote su hora en la hoja de papel con un «?» (un encargado revisa Horas antes de pasarla); cuando el sistema responda, mire su nombre aquí (verde = en turno) antes de marcar otra vez.',
  readyUnknown: 'No se sabe si se guardó: el sistema no contestó. Avise en la caja que el pedido está listo; esta pantalla lo muestra cuando el sistema responda.',
  wrong: 'El correo o la contraseña no son correctos.'
};
/* a session whose access token expired an hour ago (its refresh token still valid) */
function expiredSession() {
  const s = gw.sessionFor('cafe@test.local'), c = gw.decode(s.access_token), now = Math.floor(Date.now() / 1000);
  c.iat = now - 7200; c.exp = now - 3600; s.access_token = gw.sign(c); s.expires_at = c.exp;
  return s;
}
const stored = (pg) => pg.evaluate((k) => { try { return JSON.parse(localStorage.getItem(k) || 'null'); } catch (e) { return null; } }, KEY);
const SANDWICH = 'b0000000-0000-4000-8000-0000000000a1';
const OID = 'd0000000-0000-4000-8000-0000000431c1';
/* the kitchen shows the device's day (since midnight in Costa Rica) and times a ticket from when it was taken: a ticket of
   today that has waited 19 min 52 s exists only once the café's day is that old (one of yesterday the kitchen rightly
   never shows), and a test must not run into the next midnight. In that window (23:55 to 00:21 in Costa Rica, 05:55 to
   06:21 UTC) the test first waits for it to pass, at most 26 minutes: how long, from `now` */
const DAY = 86400000;
function cafeWait(now) {
  const p = {};
  new Intl.DateTimeFormat('en-GB', { timeZone: 'America/Costa_Rica', hourCycle: 'h23', hour: '2-digit', minute: '2-digit', second: '2-digit' })
    .formatToParts(new Date(now)).forEach((x) => { p[x.type] = Number(x.value); });
  const since = ((p.hour * 60 + p.minute) * 60 + p.second) * 1000 + now % 1000, ready = 21 * 60000;
  return since < ready ? ready - since : since > DAY - 5 * 60000 ? DAY - since + ready : 0;
}
/* a kitchen ticket that has waited 19 min 52 s: amber now, red within seconds */
async function oldTicket() {
  const wait = cafeWait(Date.now());
  if (wait) {
    console.log(`        · the café's day is too young or about to end for a ticket of 19 min 52 s: waiting ${Math.ceil(wait / 1000)} s`);
    await new Promise((r) => setTimeout(r, wait));
  }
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
    name: 'kitchen (no page routing): under a 402 it says it is not receiving orders (never «Nada que preparar»), its ticket turns red by elapsed time with no read, a reload keeps the notice AND the ticket, and it comes back by itself',
    run: async ({ setFault, faulted }) => {
      await oldTicket();
      const bb = await bareBrowser();
      try {
      const k = await barePage(await bb.context(), { login: 'cafe', lang: 'es' });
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
      assert.ok(await tk.isVisible(), 'the ticket in progress is still on the screen after the reload (kept on the device)');
      assert.ok(/\blate\b/.test(await tk.getAttribute('class')), 'and still red by its own time');
      /* the notice and this line are written together, in English: lang.js translates them on the next animation frame */
      await until(async () => /^Última lectura a las \d\d:\d\d\.$/.test(await text(k, '#kLast')), 5000, 'when it was last read: «' + await text(k, '#kLast') + '»');
      assert.ok(await k.isHidden('#loginView'), 'still signed in');
      // the system answers again: the ticket is back, the notice goes
      setFault(null);
      await until(async () => (await k.isHidden('#kNote')) && (await tk.isVisible()), 30000, 'back by itself');
      // «nothing to prepare» is still said when it is true
      sql(`update orders set status = 'ready', ready_at = now() where id = '${OID}'`);
      await until(async () => (await text(k, '#board')) === ES.nothing, 15000, 'nothing to prepare, when true');
      noErrors(k);
      } finally { await bb.close(); }
    }
  },
  {
    name: 'kitchen: 429, 503, a read that never answers, the system unreachable and no connection each show the notice and keep the ticket; back by itself each time',
    run: async ({ browser, setFault, setOffline }) => {
      await oldTicket();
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
    name: 'time clock (no page routing): a punch under a 402 says, in Spanish, to write it on paper and keeps nothing; a reload shows the names of the last read with the paper sheet; tapping a name punches nothing; back by itself',
    run: async ({ setFault, faulted }) => {
      const bb = await bareBrowser();
      try {
      const tc = await barePage(await bb.context(), { login: 'cafe', lang: 'es' });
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
      /* lang.js translates what a page draws on the next animation frame: the cards may have just been drawn again */
      const st = () => tc.evaluate(() => [...new Set([...document.querySelectorAll('#staffGrid .scard .st')].map((x) => x.textContent))]);
      await until(async () => JSON.stringify(await st()) === JSON.stringify([ES.paperCard]), 5000, 'each name says the paper sheet: ' + JSON.stringify(await st()));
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
      } finally { await bb.close(); }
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
  },
  {
    name: 'kitchen and time clock (no page routing) under a 402: a forced renewal keeps the sign-in; «Cerrar sesión» asks first and signs out within seconds; with the system answering again a wrong password is refused and the right one signs in',
    run: async ({ setFault, faulted }) => {
      const bb = await bareBrowser();
      try {
        for (const where of ['/kitchen', '/time']) {
          setFault(null);
          const pg = await barePage(await bb.context(), { login: 'cafe', lang: 'es' });
          await goto(pg, where);
          await pg.waitForSelector('#appView:not([hidden])', { timeout: 15000 });
          if (where === '/time') await until(async () => (await pg.locator('#staffGrid .scard').count()) >= 4, 15000, 'the team');
          await settle(pg);
          const s0 = await stored(pg);
          setFault(FAULT[402]);
          await pg.evaluate((k) => { const s = JSON.parse(localStorage.getItem(k)); s.expires_at = Math.floor(Date.now() / 1000) - 10; localStorage.setItem(k, JSON.stringify(s)); }, KEY);
          const r = await pg.evaluate(() => db.auth.refreshSession().then((x) => (x.error && x.error.name) || 'ok'));
          assert.ok(faulted().some((x) => /grant_type=refresh_token/.test(x)), where + ': the renewal reached the stand-in');
          assert.strictEqual(r, 'AuthRetryableFetchError', where + ': «not now», not «signed out»');
          assert.strictEqual((await stored(pg)).refresh_token, s0.refresh_token, where + ': the sign-in is kept');
          if (where === '/kitchen') await until(async () => await pg.isVisible('#kNote'), 20000, 'the kitchen notice');
          else { await pg.evaluate(() => loadClock()); await until(async () => await pg.isVisible('#downCard'), 20000, 'the paper sheet'); }
          if (where === '/kitchen') assert.ok(await pg.evaluate(() => localStorage.getItem('hg-kitchen-last')), 'the kitchen keeps its last read');
          const t0 = Date.now();
          await pg.click('#outBtn');
          await pg.waitForSelector('#loginView:not([hidden])', { timeout: 15000 });
          assert.ok(Date.now() - t0 < 8000, where + ': signed out in ' + (Date.now() - t0) + ' ms');
          assert.ok(pg.alerts.some((m) => /El sistema no responde: si cierra la sesión/.test(m)), where + ': it asked first: ' + pg.alerts.join(' | '));
          assert.strictEqual(await stored(pg), null, where + ': signed out on this device');
          if (where === '/kitchen') assert.strictEqual(await pg.evaluate(() => localStorage.getItem('hg-kitchen-last')), null, 'the kitchen forgot the tickets it kept');
          setFault(null);
          await pg.fill('#em', 'cafe@test.local'); await pg.fill('#pw', 'nope');
          await pg.click('#loginForm button[type=submit]');
          await until(async () => (await text(pg, '#loginErr')).indexOf(ES.wrong) === 0, 15000, where + ': a wrong password refused: ' + await text(pg, '#loginErr'));
          assert.ok(await pg.isVisible('#loginView'), where + ': still the sign-in box');
          await pg.fill('#pw', 'test');
          await pg.click('#loginForm button[type=submit]');
          await pg.waitForSelector('#appView:not([hidden])', { timeout: 15000 });
          noErrors(pg);
          await pg.context().close();
        }
      } finally { await bb.close(); }
    }
  },
  {
    name: 'kitchen and time clock: a browser restart with an expired token while the system refuses (402, no page routing): each opens from the device at once, the kitchen with the tickets it last read and its notice, the time clock with the names and the paper sheet; the sign-in is kept',
    run: async ({ setFault }) => {
      await oldTicket();
      for (const where of ['/kitchen', '/time']) {
        setFault(null);
        const prof = bareProfile();
        let ctx = null;
        try {
          ctx = await prof.open();
          let pg = await barePage(ctx, { login: 'cafe', lang: 'es' });
          await goto(pg, where);
          await pg.waitForSelector('#appView:not([hidden])', { timeout: 15000 });
          if (where === '/kitchen') await pg.locator(`.tk[data-id="${OID}"]`).waitFor({ timeout: 15000 });
          else await until(async () => (await pg.locator('#staffGrid .scard').count()) >= 4, 15000, 'the team');
          await settle(pg);
          const cur = await stored(pg), ex = expiredSession();
          ex.refresh_token = cur.refresh_token; ex.user = cur.user;
          await pg.evaluate(([k, v]) => localStorage.setItem(k, v), [KEY, JSON.stringify(ex)]);
          await ctx.close(); ctx = null;
          setFault(FAULT[402]);
          ctx = await prof.open();
          pg = await barePage(ctx, { lang: 'es' });
          const t0 = Date.now();
          await goto(pg, where);
          await pg.waitForSelector('#appView:not([hidden])', { timeout: 10000 });
          const app = Date.now() - t0;
          assert.ok(app < 5000, where + ': opened from the device in ' + app + ' ms');
          if (where === '/kitchen') {
            assert.ok(await pg.locator(`.tk[data-id="${OID}"]`).isVisible(), 'the ticket it last read, at once');
            await until(async () => await pg.isVisible('#kNote'), 30000, 'the notice');
            assert.ok((await text(pg, '#board')).indexOf(ES.nothing) < 0, 'never «nothing to prepare»');
          } else {
            await until(async () => await pg.isVisible('#downCard'), 30000, 'the paper sheet');
            assert.strictEqual(await pg.locator('#staffGrid .scard.paper').count(), 4, 'the names');
          }
          assert.ok(await stored(pg), where + ': the sign-in is kept');
          assert.ok(await pg.isHidden('#loginView'), where + ': no sign-in box');
          noErrors(pg);
        } finally { if (ctx) await ctx.close().catch(() => {}); prof.remove(); }
      }
      setFault(null);
    }
  },
  {
    name: 'PostgREST\'s own outage answer (503 PGRST002) and outage bodies that mention «status» (a 522 gateway page, a 402): the kitchen says it is not receiving orders and the time clock shows the paper sheet, never «the database needs setting up»; the POS keeps its sale function and its stations column, and the sale goes up once',
    run: async ({ browser, setFault }) => {
      await oldTicket();
      openRegister();
      const F = [
        { status: 503, body: { code: 'PGRST002', details: null, hint: null, message: 'Could not query the database for the schema cache. Retrying.' }, only: 'rest' },
        { status: 522, type: 'text/html', body: '<html><head><title>522: Connection timed out</title></head><body>Error 522 · Connection timed out · Check the status page</body></html>' },
        { status: 402, body: { code: 'exceed_cached_egress_quota', message: 'Service for this project is restricted: project status is restricted due to exceed_cached_egress_quota.' } }
      ];
      const k = await page(browser, { login: 'cafe', lang: 'es' });
      await goto(k, '/kitchen');
      await k.locator(`.tk[data-id="${OID}"]`).waitFor({ timeout: 15000 });
      await settle(k);
      const tc = await page(browser, { login: 'cafe', lang: 'es' });
      await goto(tc, '/time');
      await until(async () => (await tc.locator('#staffGrid .scard').count()) >= 4, 15000, 'the team');
      await settle(tc);
      const pos = await page(browser, { login: 'cafe', lang: 'es' });
      await goto(pos, '/pos');
      await pos.waitForSelector('.pbtn', { timeout: 20000 });
      await settle(pos);
      if (await pos.isVisible('#dayModal')) await pos.click('#dayClose');
      for (const f of F) {
        setFault(f);
        await k.evaluate(() => { kTried = 0; return poll(); });
        await until(async () => await k.isVisible('#kNote'), 20000, f.status + ': the kitchen notice');
        assert.ok(await k.isHidden('#setupView') && await k.isVisible('#appView'), f.status + ': the board, never the setup screen');
        assert.ok(await k.locator(`.tk[data-id="${OID}"]`).isVisible(), f.status + ': the ticket stays');
        await tc.evaluate(() => loadClock());
        await until(async () => await tc.isVisible('#downCard'), 20000, f.status + ': the paper sheet');
        assert.ok(await tc.isHidden('#setupView') && await tc.isVisible('#appView'), f.status + ': the clock, never the setup screen');
        if (f.status === 503) {
          await pos.evaluate(() => { const b = [...document.querySelectorAll('.pbtn')].find((x) => /Latte/.test(x.textContent)); b.click(); });
          await pos.click('[data-pay="card"]');
          await until(async () => (await pos.isVisible('#numModal')) || (await pos.evaluate(() => !pendingPay)), 8000, 'the sale');
          if (await pos.isVisible('#numModal')) await pos.click('#numNone');
          await until(() => pos.evaluate(() => JSON.parse(localStorage.getItem('hg-pos-queue') || '[]').some((o) => o.err)), 20000, 'the upload was tried');
          await pos.evaluate(() => checkStations());
          assert.strictEqual(await pos.evaluate(() => SALE_RPC), true, 'the sale function is not taken for missing');
          assert.strictEqual(await pos.evaluate(() => localStorage.getItem('hg-pos-stations')), '1', 'the stations column is not forgotten');
        }
        setFault(null);
        await k.evaluate(() => { kTried = 0; return poll(); });
        await until(async () => await k.isHidden('#kNote'), 30000, f.status + ': the kitchen back');
        await tc.evaluate(() => loadClock());
        await until(async () => await tc.isHidden('#downCard'), 30000, f.status + ': the clock back');
      }
      await pos.evaluate(() => syncQueue());
      await until(() => sql(`select count(*) from orders where id <> '${OID}'`) === '1', 45000, 'the sale uploaded once');
      noErrors(k, tc, pos);
    }
  },
  {
    name: 'an answer lost on the way (the database did it, the reply never came back; the 30-s give-up): the time clock says it is not known whether the punch was saved, never «No se guardó», and shows it once the system answers; the kitchen\'s «Listo» says the same',
    run: async ({ browser, setFault }) => {
      await oldTicket();
      const tc = await page(browser, { login: 'cafe', lang: 'es' });
      await goto(tc, '/time');
      await until(async () => (await tc.locator('#staffGrid .scard').count()) >= 4, 15000, 'the team');
      await settle(tc);
      await tc.locator('#staffGrid .scard', { hasText: 'Marta' }).click();
      await tc.waitForSelector('#pinModal:not([hidden])');
      for (const d of PINS.marta) await tc.click(`#pinPad button[data-k="${d}"]`);
      setFault({ lost: true, match: /clock_punch/ });
      await tc.click('#pinGo');
      await until(async () => (await text(tc, '#pinErr')).length > 0, 45000, 'the punch message');
      assert.strictEqual(await text(tc, '#pinErr'), ES.punchUnknown, 'not known, never «not saved»');
      assert.strictEqual(sql(`select count(*) from time_entries where staff_id = '${STAFF.marta}' and clock_out is null`), '1', 'the punch is in the system');
      setFault(null);
      await tc.click('#pinCancel');
      await tc.evaluate(() => loadClock());
      await until(async () => /\bin\b/.test(await tc.locator('#staffGrid .scard', { hasText: 'Marta' }).getAttribute('class')), 40000, 'Marta green once the system answers');
      const k = await page(browser, { login: 'cafe', lang: 'es' });
      k.alerts = []; k.onDialog = async (d) => { k.alerts.push(d.message()); await d.accept(); };
      await goto(k, '/kitchen');
      const tk = k.locator(`.tk[data-id="${OID}"]`);
      await tk.waitFor({ timeout: 15000 });
      await settle(k);
      setFault({ lost: true, match: /\/orders/, method: 'PATCH' });
      await tk.locator('button').click();
      await until(() => k.alerts.length > 0, 45000, 'the «Listo» message');
      assert.strictEqual(k.alerts[0], ES.readyUnknown, 'not known, never «not saved»');
      assert.strictEqual(sql(`select status from orders where id = '${OID}'`), 'ready', 'it was saved');
      setFault(null);
      await until(async () => await tk.isHidden(), 30000, 'the screen shows it ready once the system answers');
      noErrors(tc, k);
    }
  }
];
