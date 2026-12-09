/* Version 1, «La Caja sigue vendiendo» (D-071): the tills, the kitchen screen and the time clock when Supabase refuses or
   does not answer, as from 24 to 29 November 2026 (402 to every request), and without connection.
   The failures come from the local stand-in itself (gateway.js, setFault: a readable 402 with its CORS headers, 429,
   503, a request that never answers) or the network (no connection). Playwright answers a CORS preflight itself on a
   routed page, so the 402 is tested without page routing (the stand-in answers it), and once with routing too.
   What must hold: the sign-in stays on the device; the sale screen opens from what the device holds (also after a reload
   or a browser restart with an expired token); every sale goes up exactly once with its own time when the system is
   back; nothing is lost (a second copy in IndexedDB); the messages say what is true, in Spanish; a wrong password is
   still refused; «Cerrar sesión» still signs out. */
'use strict';
const assert = require('assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { page, goto, until, settle, sql, openRegister, cashExact, SITE, ROOT } = require('../lib');
const gw = require('../gateway');

const KEY = 'sb-127-auth-token';
const API = 'http://127.0.0.1:' + (Number(process.env.E2E_SITE_PORT || 8090) + 1000);
const FAULT = {
  402: { status: 402, body: { code: 'exceed_cached_egress_quota', message: 'Service for this project is restricted due to the following violations: exceed_cached_egress_quota.' } },
  429: { status: 429, body: { code: 'over_request_rate_limit', message: 'Too many requests' } },
  503: { status: 503, type: 'text/plain', body: 'Service Unavailable' },
  hang: { hang: true }
};
const ES = {
  banner: 'El sistema no responde. Las ventas se guardan en este aparato y se envían solas cuando vuelva.',
  bannerOff: 'Este aparato no tiene internet. Las ventas se guardan en este aparato y se envían solas cuando vuelva.',
  chip: (n) => 'sin sistema · ' + n + ' en este dispositivo',
  unsent: (n) => n === 1 ? '1 venta de este aparato todavía no está en el sistema.' : n + ' ventas de este aparato todavía no están en el sistema.',
  refused: 'El sistema está rechazando todas las solicitudes en este momento (no es su contraseña). Intente de nuevo cuando responda.',
  wrong: 'El correo o la contraseña no son correctos.',
  kitchenNote: 'Esta pantalla no está recibiendo pedidos.',
  kitchenWhy: 'El sistema no responde. Los pedidos nuevos llegan desde la caja en una comanda de papel.',
  nothing: 'Nada que preparar por ahora.',
  clockDown: 'El sistema no responde',
  clockPaper: 'Ahora no se pueden guardar marcas.',
  punchDown: 'No se guardó: el sistema no responde. Anote su hora en la hoja de papel; un encargado la pasa después.'
};
const SANDWICH = 'b0000000-0000-4000-8000-0000000000a1';
function kitchenMenu() {
  sql(`insert into menu_categories (id, name, sort, kitchen) values ('b0000000-0000-4000-8000-0000000000c1', 'Test Kitchen', 20, true);
       insert into menu_items (id, category_id, name, price_crc, sort, available) values ('${SANDWICH}', 'b0000000-0000-4000-8000-0000000000c1', 'T Sandwich', 4000, 1, true);`);
}
/* a session whose access token expired an hour ago (its refresh token still valid) */
function expiredSession(email) {
  const s = gw.sessionFor(email || 'cafe@test.local');
  const c = gw.decode(s.access_token), now = Math.floor(Date.now() / 1000);
  c.iat = now - 7200; c.exp = now - 3600;
  s.access_token = gw.sign(c); s.expires_at = c.exp;
  return s;
}
/* this tab gets the session once (a reload keeps what the page made of it) */
async function seed(pg, sess) {
  await pg.addInitScript(([k, v]) => {
    try { if (!sessionStorage.getItem('__seed430')) { localStorage.setItem(k, v); sessionStorage.setItem('__seed430', '1'); } } catch (e) {}
  }, [KEY, JSON.stringify(sess)]);
}
/* a till: the café login signed in, the register open, the menu on screen, every first read answered */
async function till(browser, opts) {
  opts = opts || {};
  openRegister();
  const pg = await page(browser, Object.assign({ login: opts.sess ? undefined : 'cafe', lang: 'es', viewport: { width: 1280, height: 860 } }, opts.page || {}));
  if (opts.sess) await seed(pg, opts.sess);
  pg.alerts = [];
  pg.onDialog = async (d) => { pg.alerts.push(d.message()); await d.accept(); };
  await goto(pg, '/pos');
  await pg.waitForSelector('.pbtn', { timeout: 20000 });
  if (opts.settle !== false) {
    await settle(pg);
    if (await pg.isVisible('#dayModal')) await pg.click('#dayClose');
    if (await pg.isVisible('#stationModal')) await pg.click('#stationForm button[type=submit]');
  }
  return pg;
}
/* tap a product by name, whatever tab it is under, then charge it */
async function ring(pg, name, pay, number) {
  const hit = await pg.evaluate((nm) => {
    const find = () => [...document.querySelectorAll('.pbtn')].find((x) => (x.querySelector('.nm') || x).textContent.trim() === nm);
    let b = find();
    for (const t of [...document.querySelectorAll('#rail .tab')]) { if (b) break; t.click(); b = find(); }
    if (b) b.click();
    return !!b;
  }, name);
  if (!hit) throw new Error('no menu button ' + name);
  await pg.click(`[data-pay="${pay || 'card'}"]`);
  if (/^cash/.test(pay || 'card')) await cashExact(pg);
  await until(async () => (await pg.isVisible('#numModal')) || (await pg.evaluate(() => !pendingPay)), 8000, 'the number window or the sale');
  if (await pg.isVisible('#numModal')) await pg.click(number ? `#numGrid button:not([disabled]):text-is("${number}")` : '#numNone');
}
const queued = (pg) => pg.evaluate(() => { try { return JSON.parse(localStorage.getItem('hg-pos-queue') || '[]'); } catch (e) { return []; } });
const stored = (pg) => pg.evaluate((k) => { try { return JSON.parse(localStorage.getItem(k) || 'null'); } catch (e) { return null; } }, KEY);
const text = async (pg, sel) => ((await pg.locator(sel).textContent()) || '').replace(/\s+/g, ' ').trim();
const orders = () => Number(sql(`select count(*) from orders`));
/* every sale of the queue is in the system once, with the time it was rung on the device */
function assertUploaded(q) {
  for (const o of q) {
    const row = sql(`select count(*) || '|' || coalesce(max(extract(epoch from created_at) * 1000)::bigint, 0) from orders where id = '${o.id}'`).split('|');
    assert.strictEqual(row[0], '1', 'sale ' + o.id + ' in the system once');
    assert.ok(Math.abs(Number(row[1]) - Date.parse(o.created_at)) < 1000, 'sale ' + o.id + ' keeps the time it was rung: ' + o.created_at);
  }
}
const noErrors = (...pgs) => assert.deepStrictEqual([].concat(...pgs.map((p) => p.errors)), [], 'no page errors');
/* a browser that keeps its profile on disk, so it can be closed and started again like a till's browser */
function chromium() { try { return require('playwright').chromium; } catch (e) { return require('/opt/node22/lib/node_modules/playwright').chromium; } }
function profile() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'canopy-430-'));
  return {
    dir,
    open: () => chromium().launchPersistentContext(dir, Object.assign(process.env.PW_CHROMIUM ? { executablePath: process.env.PW_CHROMIUM } : {},
      { viewport: { width: 1280, height: 860 }, locale: 'es-CR', timezoneId: 'America/Costa_Rica' })),
    remove: () => { try { fs.rmSync(dir, { recursive: true, force: true }); } catch (e) {} }
  };
}
const refreshes = (faulted) => faulted().filter((x) => /grant_type=refresh_token/.test(x)).length;

module.exports.tests = [
  {
    name: 'a readable 402 from the stand-in itself (no page routing): the sign-in survives a forced renewal and a reload, the till sells with a true notice, and every sale goes up once with its own time',
    run: async ({ browser, setFault, faulted }) => {
      const pg = await till(browser);
      const s0 = await stored(pg);
      setFault(FAULT[402]);
      // the stored token expires and the library is made to renew it: Supabase answers 402 (as on 2026-11-29)
      await pg.evaluate((k) => { const s = JSON.parse(localStorage.getItem(k)); s.expires_at = Math.floor(Date.now() / 1000) - 10; localStorage.setItem(k, JSON.stringify(s)); }, KEY);
      const r = await pg.evaluate(() => db.auth.refreshSession().then((x) => ({ err: x.error && x.error.name, session: !!(x.data && x.data.session) })));
      assert.ok(faulted().some((x) => /grant_type=refresh_token/.test(x)), 'a renewal reached the stand-in and got 402: ' + faulted().join(', '));
      assert.strictEqual(r.err, 'AuthRetryableFetchError', 'the library sees «not now», not «signed out»');
      const s1 = await stored(pg);
      assert.ok(s1 && s1.refresh_token === s0.refresh_token, 'the sign-in is still on the device');
      assert.ok(await pg.isHidden('#loginView'), 'no sign-in box');
      // it sells, and says the truth
      await ring(pg, 'Latte', 'cash_crc');
      await ring(pg, 'Espresso', 'card');
      await until(async () => (await text(pg, '#sysMsg')) === ES.banner && await pg.isVisible('#sysLine'), 15000, 'the notice under the top bar');
      assert.ok(await pg.isVisible('#sysBar'), 'the notice is shown');
      await until(async () => (await text(pg, '#netChip')) === ES.chip(2), 8000, 'the chip: ' + await text(pg, '#netChip'));
      assert.strictEqual(orders(), 0, 'nothing reached the database');
      // a reload while the system still refuses: the sale screen from the device, the sales still there
      const t0 = Date.now();
      await pg.reload({ waitUntil: 'domcontentloaded' });
      await pg.waitForSelector('#appView:not([hidden]) .pbtn', { timeout: 10000 });
      const opened = Date.now() - t0;
      assert.ok(opened < 5000, 'the sale screen opened from the device in ' + opened + ' ms');
      assert.strictEqual((await queued(pg)).length, 2, 'both sales kept');
      await ring(pg, 'Latte', 'sinpe');
      await until(async () => (await text(pg, '#sysMsg')) === ES.banner && await pg.isVisible('#sysLine'), 15000, 'the notice after the reload');
      const q = await queued(pg);
      assert.strictEqual(q.length, 3, 'three sales on the device');
      assert.ok(await stored(pg), 'still signed in after the reload');
      // the system answers again: each sale goes up once, with the time it was rung
      setFault(null);
      await until(() => orders() === 3, 45000, 'the three sales uploaded (' + orders() + ')');
      assertUploaded(q);
      await pg.evaluate(() => syncQueue());
      await pg.evaluate(() => syncQueue());
      assert.strictEqual(orders(), 3, 'still once each');
      assert.strictEqual(sql(`select count(*) from order_items`), '3', 'one line each');
      await until(async () => (await queued(pg)).length === 0, 10000, 'nothing left on the device');
      await until(async () => await pg.isHidden('#sysBar'), 15000, 'the notice goes away');
      await until(async () => { const s = await stored(pg); return s && s.expires_at * 1000 > Date.now() + 600000; }, 30000, 'the sign-in renewed once the system answered');
      assert.ok(await pg.isHidden('#loginView'));
      noErrors(pg);
    }
  },
  {
    name: '429, 503, a request that never answers, the stand-in unreachable and no connection: each time the sign-in survives a renewal, the till sells and the sale goes up once afterwards',
    run: async ({ browser, setFault, setOffline }) => {
      const modes = ['429', '503', 'hang', 'unreachable', 'offline'];
      for (const m of modes) {
        sql(`delete from order_items; delete from orders;`);
        const pg = await till(browser);
        const s0 = await stored(pg);
        if (m === 'unreachable') setOffline(true);
        else if (m === 'offline') await pg.context().setOffline(true);
        else setFault(FAULT[m]);
        await pg.evaluate((k) => { const s = JSON.parse(localStorage.getItem(k)); s.expires_at = Math.floor(Date.now() / 1000) - 10; localStorage.setItem(k, JSON.stringify(s)); }, KEY);
        const r = await pg.evaluate(() => db.auth.refreshSession().then((x) => (x.error && x.error.name) || 'ok'));
        assert.strictEqual(r, 'AuthRetryableFetchError', m + ': a renewal that could not be done now');
        const s1 = await stored(pg);
        assert.ok(s1 && s1.refresh_token === s0.refresh_token, m + ': the sign-in is still on the device');
        await ring(pg, 'Latte', 'card');
        const want = m === 'offline' ? ES.bannerOff : ES.banner;
        await until(async () => (await text(pg, '#sysMsg')) === want && await pg.isVisible('#sysLine'), 60000, m + ': the notice: ' + await text(pg, '#sysMsg'));
        assert.ok(await pg.isHidden('#loginView'), m + ': no sign-in box');
        const q = await queued(pg);
        assert.strictEqual(q.length, 1, m + ': the sale waits on the device');
        if (m === 'unreachable') setOffline(false);
        else if (m === 'offline') await pg.context().setOffline(false);
        else setFault(null);
        await pg.evaluate(() => syncQueue());
        await until(() => orders() === 1, 60000, m + ': the sale uploaded');
        assertUploaded(q);
        await pg.evaluate(() => syncQueue());
        assert.strictEqual(orders(), 1, m + ': once');
        noErrors(pg);
        await pg.context().close();
      }
    }
  },
  {
    name: 'the same 402 with page routing (Playwright answers the preflight): the sign-in and the sales are kept the same way',
    run: async ({ browser }) => {
      const pg = await till(browser);
      const s0 = await stored(pg);
      let refused = 0;
      await pg.route(/127\.0\.0\.1:\d+\/(rest|auth)\/v1\//, (r) => {
        if (r.request().method() === 'OPTIONS') return r.fallback();
        refused++;
        return r.fulfill({ status: 402, contentType: 'application/json', headers: { 'access-control-allow-origin': '*' }, body: JSON.stringify(FAULT[402].body) });
      });
      await pg.evaluate((k) => { const s = JSON.parse(localStorage.getItem(k)); s.expires_at = Math.floor(Date.now() / 1000) - 10; localStorage.setItem(k, JSON.stringify(s)); }, KEY);
      assert.strictEqual(await pg.evaluate(() => db.auth.refreshSession().then((x) => (x.error && x.error.name) || 'ok')), 'AuthRetryableFetchError');
      assert.ok(refused > 0, 'the routed 402 was answered');
      assert.strictEqual((await stored(pg)).refresh_token, s0.refresh_token, 'the sign-in is kept');
      await ring(pg, 'Espresso', 'cash_crc');
      await until(async () => (await text(pg, '#sysMsg')) === ES.banner && await pg.isVisible('#sysLine'), 15000, 'the notice');
      const q = await queued(pg);
      await pg.unroute(/127\.0\.0\.1:\d+\/(rest|auth)\/v1\//);
      await pg.evaluate(() => syncQueue());
      await until(() => orders() === 1, 45000, 'uploaded');
      assertUploaded(q);
      noErrors(pg);
    }
  },
  {
    name: 'only an explicit revocation ends the sign-in: refresh_token_not_found signs the till out (the sales stay, the box counts them)',
    run: async ({ browser, setFault, faulted }) => {
      const pg = await till(browser);
      setFault(FAULT[402]);
      await ring(pg, 'Latte', 'card');
      setFault({ status: 400, body: { code: 'refresh_token_not_found', message: 'Invalid Refresh Token: Refresh Token Not Found' }, only: 'refresh' });
      await pg.evaluate((k) => { const s = JSON.parse(localStorage.getItem(k)); s.expires_at = Math.floor(Date.now() / 1000) - 10; localStorage.setItem(k, JSON.stringify(s)); }, KEY);
      /* the renewal may already have been asked by the page's own next request (the system answers again): either way the
         sign-in service's «not valid» ended it */
      const r = await pg.evaluate(() => db.auth.refreshSession().then((x) => (x.error && (x.error.code || x.error.name)) || 'ok'));
      assert.ok(r === 'refresh_token_not_found' || r === 'AuthSessionMissingError', 'the sign-in service said the sign-in is over: ' + r);
      assert.ok(faulted().some((x) => /grant_type=refresh_token/.test(x)), 'a renewal was refused as not valid');
      await pg.waitForSelector('#loginView:not([hidden])', { timeout: 10000 });
      assert.strictEqual(await stored(pg), null, 'the sign-in is gone');
      await until(async () => (await text(pg, '#unsentText')) === ES.unsent(1), 8000, 'the sign-in box counts the sale kept');
      assert.strictEqual((await queued(pg)).length, 1, 'the sale is still on the device');
      noErrors(pg);
    }
  },
  {
    name: 'a browser restart with an expired token while the system refuses (402): the sale screen opens from the device at once, sells, and uploads once when the system is back; started again with the outage known, it asks for no renewal at all',
    run: async ({ setFault, faulted }) => {
      openRegister();
      const prof = profile();
      let ctx = null;
      try {
        // the till worked yesterday: menu, numbers and mode kept on the device; its token has since expired
        ctx = await prof.open();
        let pg = await page(null, { context: ctx, login: 'cafe', lang: 'es' });
        await goto(pg, '/pos');
        await pg.waitForSelector('.pbtn', { timeout: 20000 });
        await settle(pg);
        await pg.evaluate(([k, v]) => localStorage.setItem(k, v), [KEY, JSON.stringify(expiredSession())]);
        await ctx.close(); ctx = null;
        // the browser starts again while Supabase answers 402 to everything
        setFault(FAULT[402]);
        ctx = await prof.open();
        pg = await page(null, { context: ctx, lang: 'es' });
        let t0 = Date.now();
        await goto(pg, '/pos');
        await pg.waitForSelector('#appView:not([hidden]) .pbtn', { timeout: 10000 });
        const cold = Date.now() - t0;
        assert.ok(cold < 3000, 'the sale screen opened from the device in ' + cold + ' ms');
        await ring(pg, 'Latte', 'card');
        await until(async () => (await text(pg, '#sysMsg')) === ES.banner && await pg.isVisible('#sysLine'), 15000, 'the notice');
        assert.ok(refreshes(faulted) >= 1, 'the library asked for a renewal and got 402');
        assert.ok(await stored(pg), 'the sign-in is kept');
        noErrors(pg);
        await ctx.close(); ctx = null;
        // started again: the outage is known on the device, so no renewal is asked for (the library takes the sign-in as valid)
        const before = refreshes(faulted);
        ctx = await prof.open();
        pg = await page(null, { context: ctx, lang: 'es' });
        t0 = Date.now();
        await goto(pg, '/pos');
        await pg.waitForSelector('#appView:not([hidden]) .pbtn', { timeout: 10000 });
        const warm = Date.now() - t0;
        assert.ok(warm < 3000, 'again from the device in ' + warm + ' ms');
        await ring(pg, 'Espresso', 'cash_crc');
        const q = await queued(pg);
        assert.strictEqual(q.length, 2, 'both sales on the device');
        assert.strictEqual(await pg.evaluate(() => db.auth.getSession().then((r) => !!(r.data && r.data.session))), true, 'the library has the sign-in at once');
        await pg.waitForTimeout(3000);
        assert.strictEqual(refreshes(faulted), before, 'no renewal asked for while the outage is known');
        setFault(null);
        await until(() => orders() === 2, 60000, 'both sales uploaded (' + orders() + ')');
        assertUploaded(q);
        await until(async () => { const s = await stored(pg); return s && s.expires_at * 1000 > Date.now() + 600000; }, 30000, 'a new token once the system answered');
        assert.ok(await pg.isHidden('#loginView'));
        noErrors(pg);
      } finally { if (ctx) await ctx.close().catch(() => {}); prof.remove(); }
    }
  },
  {
    name: 'three simulated days without the system (402), a reload every night: every sale goes up once, on its own day, when the system is back',
    run: async ({ browser, setFault }) => {
      const DAY = 86400000, now = Date.now();
      openRegister();
      const pg = await page(browser, { login: 'cafe', lang: 'es' });
      await pg.clock.install({ time: new Date(now - 2 * DAY) });
      await goto(pg, '/pos');
      await pg.waitForSelector('.pbtn', { timeout: 20000 });
      await settle(pg);
      if (await pg.isVisible('#dayModal')) await pg.click('#dayClose');
      setFault(FAULT[402]);
      const rung = [];
      for (let d = 2; d >= 0; d--) {
        if (d < 2) {   // the night: the browser reloads, the device's clock is on the next day
          await pg.clock.setSystemTime(new Date(now - d * DAY + (Date.now() - now) % 60000));
          await pg.reload({ waitUntil: 'domcontentloaded' });
          await pg.waitForSelector('#appView:not([hidden]) .pbtn', { timeout: 15000 });
        }
        await ring(pg, 'Latte', 'cash_crc');
        await ring(pg, 'Espresso', 'card');
        await until(async () => (await text(pg, '#sysMsg')) === ES.banner && await pg.isVisible('#sysLine'), 15000, 'day ' + (3 - d) + ': the notice');
        assert.ok(await stored(pg), 'day ' + (3 - d) + ': still signed in');
        rung.push(...(await queued(pg)).filter((o) => !rung.some((x) => x.id === o.id)));
      }
      assert.strictEqual(rung.length, 6, 'six sales kept over three days');
      assert.strictEqual(orders(), 0, 'none reached the system');
      setFault(null);
      await pg.evaluate(() => syncQueue());
      await until(() => orders() === 6, 60000, 'the six sales uploaded (' + orders() + ')');
      assertUploaded(rung);
      for (const o of rung) {
        const day = new Date(Date.parse(o.created_at) - 6 * 3600000).toISOString().slice(0, 10);
        const row = sql(`select business_date || '|' || ('late_sync' = any(flags)) from orders where id = '${o.id}'`);
        const old = Date.now() - Date.parse(o.created_at) > 12 * 3600000;
        assert.strictEqual(row, day + '|' + (old ? 'true' : 'false'), 'on its own day, «late» only when it is: ' + o.created_at + ' -> ' + row);
      }
      await pg.evaluate(() => syncQueue());
      assert.strictEqual(orders(), 6, 'once each');
      noErrors(pg);
    }
  },
  {
    name: 'the second copy: when this browser loses the list in localStorage, IndexedDB brings every unsent sale back, and none is sent twice (not even one already saved)',
    run: async ({ browser, setFault }) => {
      const pg = await till(browser);
      await ring(pg, 'Latte', 'card');                       // saved at once
      await until(() => orders() === 1, 15000, 'the first sale saved');
      await until(async () => (await queued(pg)).length === 0, 10000, 'it left the device');
      const saved = sql(`select id from orders`);
      setFault(FAULT[402]);
      await ring(pg, 'Espresso', 'cash_crc');
      await ring(pg, 'Latte', 'sinpe');
      const q = await queued(pg);
      assert.strictEqual(q.length, 2, 'two sales wait');
      await until(() => pg.evaluate(() => qdbGet().then((c) => !!c && Array.isArray(c.queue) && c.queue.length === 2)), 8000, 'the copy in IndexedDB');
      // the till's page is closed; the browser loses the list (and the list of sales known as saved), and the copy is an
      // older one that still holds the sale already saved (worked on from a plain file of the same site, no page running)
      await goto(pg, '/robots.txt');
      await pg.evaluate((id) => new Promise((ok) => {
        localStorage.removeItem('hg-pos-queue'); localStorage.removeItem('hg-pos-gone');
        const r = indexedDB.open('hg-pos', 1);
        r.onsuccess = () => { const t = r.result.transaction('kv', 'readwrite'); const st = t.objectStore('kv');
          st.get('queue').onsuccess = (e) => { const l = e.target.result; l.push(Object.assign({}, l[0], { id, local_id: 'old', none: false })); st.put(l, 'queue'); st.put([], 'gone'); };
          t.oncomplete = () => { r.result.close(); ok(); }; };
      }), saved);
      await goto(pg, '/pos');
      await pg.waitForSelector('#appView:not([hidden]) .pbtn', { timeout: 15000 });
      await until(async () => (await queued(pg)).length === 3, 10000, 'the copy brought them back (' + (await queued(pg)).length + ')');
      setFault(null);
      await pg.evaluate(() => syncQueue());
      await until(async () => (await queued(pg)).length === 0, 45000, 'all sent');
      assert.strictEqual(orders(), 3, 'three sales in the system, the saved one not twice');
      assertUploaded(q);
      assert.strictEqual(sql(`select count(*) from orders where id = '${saved}'`), '1');
      noErrors(pg);
    }
  },
  {
    name: 'signed out during the outage: «Cerrar sesión» asks first and signs out; the sign-in box counts the unsent sales; a manager prints or downloads the list; a wrong password is refused when the system is healthy; a refused sign-in never keeps the password',
    run: async ({ browser, setFault }) => {
      const pg = await till(browser);
      setFault(FAULT[402]);
      await ring(pg, 'Latte', 'card');
      await ring(pg, 'Espresso', 'cash_crc');
      await until(async () => (await text(pg, '#sysMsg')) === ES.banner && await pg.isVisible('#sysLine'), 15000, 'the notice');
      await pg.click('#outBtn');
      await pg.waitForSelector('#loginView:not([hidden])', { timeout: 30000 });
      assert.ok(pg.alerts.some((m) => /El sistema no responde: si cierra la sesión/.test(m)), 'it asked first: ' + pg.alerts.join(' | '));
      assert.strictEqual(await stored(pg), null, 'signed out on this device');
      await until(async () => (await text(pg, '#unsentText')) === ES.unsent(2), 8000, 'the box counts them: ' + await text(pg, '#unsentText'));
      // the list on paper
      await pg.click('#unsentPrint');
      await until(() => pg.evaluate(() => window.__printed > 0), 5000, 'printed');
      const printed = await pg.evaluate(() => window.__printedHTML);
      assert.ok(/VENTAS SIN SUBIR/.test(printed) && /Latte/.test(printed) && /Espresso/.test(printed), 'the printed list names the sales');
      // the list as a file
      const [dl] = await Promise.all([pg.waitForEvent('download', { timeout: 10000 }), pg.click('#unsentCsv')]);
      const csv = fs.readFileSync(await dl.path(), 'utf8');
      assert.ok(/^\ufeff"fecha","hora"/.test(csv) && csv.trim().split(/\r\n/).length === 3 && /Latte/.test(csv) && /Espresso/.test(csv) && /Sin número/.test(csv), 'the file has both sales: ' + csv);
      // a sign-in refused by the system: it says so, and the password is not kept anywhere
      const PW = 'test';
      await pg.fill('#em', 'cafe@test.local'); await pg.fill('#pw', PW);
      await pg.click('#loginBtn');
      await until(async () => (await text(pg, '#loginErr')).indexOf(ES.refused) === 0, 15000, 'the refusal explained: ' + await text(pg, '#loginErr'));
      assert.strictEqual(await pg.inputValue('#pw'), '', 'the password box is emptied');
      const kept = await pg.evaluate((pw) => new Promise((ok) => {
        const hits = [];
        for (const st of [localStorage, sessionStorage]) for (let i = 0; i < st.length; i++) { const v = st.getItem(st.key(i)) || ''; if (v.indexOf('"' + pw + '"') > -1 || v === pw) hits.push(st.key(i)); }
        const r = indexedDB.open('hg-pos', 1);
        r.onsuccess = () => { const t = r.result.transaction('kv'); const g = t.objectStore('kv').getAll(); g.onsuccess = () => { if (JSON.stringify(g.result).indexOf('"' + pw + '"') > -1) hits.push('idb'); ok(hits); }; };
        r.onerror = () => ok(hits);
      }), PW);
      assert.deepStrictEqual(kept, [], 'the password is in no storage');
      // healthy again: a wrong password is refused, the right one signs in and the sales go up
      setFault(null);
      await pg.fill('#pw', 'wrong-one');
      await pg.click('#loginBtn');
      await until(async () => (await text(pg, '#loginErr')).indexOf(ES.wrong) === 0, 15000, 'a wrong password refused');
      assert.ok(await pg.isVisible('#loginView'), 'still the sign-in box');
      await pg.fill('#pw', PW);
      await pg.click('#loginBtn');
      await pg.waitForSelector('#appView:not([hidden])', { timeout: 15000 });
      await until(() => orders() === 2, 30000, 'the two sales uploaded after signing in');
      // and «Cerrar sesión» with the system healthy signs out as before
      await pg.click('#outBtn');
      await pg.waitForSelector('#loginView:not([hidden])', { timeout: 15000 });
      assert.strictEqual(await stored(pg), null, 'signed out');
      assert.ok(await pg.isHidden('#unsentBox'), 'nothing unsent');
      noErrors(pg);
    }
  },
  {
    name: 'during the outage what needs the system says so in Spanish and opens nothing (discount, orders and voids, Today); «Pay later» still works from the device; a kitchen order gets a printable kitchen slip; the notice links to the paper procedure',
    run: async ({ browser, setFault }) => {
      kitchenMenu();
      const pg = await till(browser);
      setFault(FAULT[402]);
      await ring(pg, 'Latte', 'card');
      await until(async () => (await text(pg, '#sysMsg')) === ES.banner && await pg.isVisible('#sysLine'), 15000, 'the notice');
      const said = async (sel, want, modal) => {
        await pg.click(sel);
        await until(async () => (await text(pg, '#toast')) === want, 5000, sel + ': ' + await text(pg, '#toast'));
        if (modal) assert.ok(await pg.isHidden(modal), sel + ': no window pretends to work');
      };
      await pg.evaluate(() => { const b = [...document.querySelectorAll('.pbtn')].find((x) => /Espresso/.test(x.textContent)); if (b) b.click(); });
      await said('#discBtn', 'Los descuentos necesitan el sistema para revisar los códigos, y ahora no responde. Cobre el precio completo o espere al encargado.', '#discModal');
      await pg.click('#clearBtn');
      await said('#ordersBtn', 'Las órdenes de hoy y las anulaciones necesitan el sistema, y ahora no responde. Anote la anulación en papel (qué, cuánto, quién, por qué) y regístrela con PIN antes de cerrar la caja ese día.', '#ordersModal');
      await said('#dayBtn', 'Abrir o cerrar la caja necesita el sistema, y ahora no responde. Anote el fondo o el conteo en papel y hágalo cuando el sistema responda.', '#dayModal');
      // «Pay later»: an open order on this device
      await pg.evaluate(() => { const b = [...document.querySelectorAll('.pbtn')].find((x) => /Espresso/.test(x.textContent)); if (b) b.click(); });
      await pg.click('#sendBtn');
      await until(async () => (await pg.isVisible('#numModal')) || (await pg.evaluate(() => !pendingPay)), 8000, 'pay later went on');
      if (await pg.isVisible('#numModal')) await pg.click('#numNone');
      await until(async () => (await queued(pg)).some((o) => o.paid === false), 8000, 'kept on the device, not paid');
      // a kitchen order: the kitchen screen cannot get it, the till offers the slip
      await ring(pg, 'T Sandwich', 'cash_crc', 3);
      const slip = pg.locator('#slipList .slip', { hasText: '#3' });
      await until(async () => (await slip.count()) === 1 && /no está en la pantalla de cocina/.test(await slip.textContent()), 8000, 'the slip offered');
      await slip.locator('button').click();
      await until(() => pg.evaluate(() => window.__printed > 0), 5000, 'printed');
      const html = await pg.evaluate(() => window.__printedHTML);
      assert.ok(/COMANDA/.test(html) && /#3/.test(html) && /T Sandwich/.test(html), 'the slip names the order and its items');
      await until(async () => /comanda impresa/.test(await slip.textContent()) && /Imprimir otra vez/.test(await slip.textContent()), 5000, 'marked printed');
      // the paper procedure, from the notice, in Spanish
      const [cp] = await Promise.all([pg.context().waitForEvent('page'), pg.click('#sysLine a')]);
      await cp.waitForLoadState('domcontentloaded');
      await until(async () => (await text(cp, 'h1')) === 'Un día sin el sistema', 8000, 'the paper procedure in Spanish');
      assert.ok(/P24-001/.test(await text(cp, 'body')), 'how to number paper notes');
      // back: everything goes up once, the slip goes away
      const q = await queued(pg);
      setFault(null);
      await pg.evaluate(() => syncQueue());
      await until(() => orders() === q.length, 45000, 'all uploaded');
      assertUploaded(q);
      assert.strictEqual(sql(`select count(*) from orders where needs_kitchen and pickup_number = 3`), '1', 'the kitchen order reached the kitchen');
      await until(async () => (await pg.locator('#slipList .slip').count()) === 0 && await pg.isHidden('#sysBar'), 15000, 'no slip, no notice');
      noErrors(pg);
    }
  },
  {
    name: 'supabase-js comes from the site itself, byte for byte the npm package: a till opens and sells with jsDelivr unreachable',
    run: async ({ browser }) => {
      openRegister();
      const pg = await page(browser, { login: 'cafe', lang: 'es' });
      let cdn = 0;
      await pg.route(/cdn\.jsdelivr\.net/, (r) => { cdn++; return r.abort(); });
      await goto(pg, '/pos');
      await pg.waitForSelector('.pbtn', { timeout: 20000 });
      await settle(pg);
      if (await pg.isVisible('#dayModal')) await pg.click('#dayClose');
      await ring(pg, 'Latte', 'card');
      await until(() => orders() === 1, 15000, 'sold');
      assert.strictEqual(cdn, 0, 'nothing asked of jsDelivr');
      const served = await pg.evaluate(() => fetch('/vendor/supabase-js-2.49.1/supabase.js').then((r) => r.text()));
      const npm = fs.readFileSync(require.resolve('@supabase/supabase-js/dist/umd/supabase.js'), 'utf8');
      assert.ok(served === npm, 'the served file is the npm package\'s UMD file, byte for byte');
      noErrors(pg);
    }
  }
];
