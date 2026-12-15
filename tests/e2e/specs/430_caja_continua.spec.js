/* Version 1, «La Caja sigue vendiendo» (D-071): the tills, the kitchen screen and the time clock when Supabase refuses or
   does not answer, as from 24 to 29 November 2026 (402 to every request), and without connection.
   The failures come from the local stand-in itself (gateway.js, setFault: a readable 402 with its CORS headers, 429,
   503, a request that never answers) or the network (no connection). Playwright answers a CORS preflight itself on any
   page that has a route, so the 402 cases run in a browser of their own with no routing at all (lib.barePage: outside
   hosts resolve to nowhere), where the browser's own preflight reaches the stand-in; the same 402 runs once routed too.
   What must hold: the sign-in stays on the device; the sale screen opens from what the device holds (also after a reload
   or a browser restart with an expired token); every sale goes up exactly once with its own time when the system is
   back; nothing is lost (a second copy in IndexedDB); the messages say what is true, in Spanish; a wrong password is
   still refused; «Cerrar sesión» still signs out. */
'use strict';
const assert = require('assert');
const fs = require('fs');
const { page, barePage, bareBrowser, bareProfile, goto, until, settle, sql, openRegister, cashExact, SITE, ROOT } = require('../lib');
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
/* a till: the café login signed in, the register open, the menu on screen, every first read answered. opts.bare: a
   browser context with no routing at all (lib.barePage) */
async function till(browser, opts) {
  opts = opts || {};
  openRegister();
  const pg = opts.bare ? await barePage(opts.bare, Object.assign({ login: opts.sess ? undefined : 'cafe', lang: 'es' }, opts.page || {}))
                       : await page(browser, Object.assign({ login: opts.sess ? undefined : 'cafe', lang: 'es', viewport: { width: 1280, height: 860 } }, opts.page || {}));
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
const refreshes = (faulted) => faulted().filter((x) => /grant_type=refresh_token/.test(x)).length;

module.exports.tests = [
  {
    name: 'a readable 402 from the stand-in itself, in a browser with no page routing (its own CORS preflight reaches the stand-in): the sign-in survives a forced renewal and a reload, the till sells with a true notice, and every sale goes up once with its own time',
    run: async ({ setFault, faulted }) => {
      const bb = await bareBrowser();
      try {
      const pg = await till(null, { bare: await bb.context() });
      assert.strictEqual(await pg.evaluate(() => fetch(HG_CONFIG.url + '/rest/v1/', { method: 'OPTIONS' }).then((r) => r.status)), 204, 'the stand-in answers preflights itself');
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
      } finally { await bb.close(); }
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
    name: 'only an explicit revocation ends the sign-in: refresh_token_not_found (as auth-js reads it, or as the legacy invalid_grant) signs the till out; the sale kept stays and the box counts it',
    run: async ({ browser, setFault, faulted }) => {
      const pg = await till(browser);
      /* the sale stays on the device for certain: its upload is held without an answer until the sign-out is over */
      const held = [];
      await pg.route(/\/rpc\/pos_record_sale/, (r) => { held.push(r); });
      await ring(pg, 'Latte', 'card');
      await until(() => held.length > 0, 10000, 'the upload started');
      setFault({ status: 400, body: { code: 400, error_code: 'refresh_token_not_found', msg: 'Invalid Refresh Token: Refresh Token Not Found' }, only: 'refresh' });
      await pg.evaluate((k) => { const s = JSON.parse(localStorage.getItem(k)); s.expires_at = Math.floor(Date.now() / 1000) - 10; localStorage.setItem(k, JSON.stringify(s)); }, KEY);
      /* whichever renewal comes first (this one, or one the page asks for itself) gets «not valid»: the outcome is checked */
      await pg.evaluate(() => db.auth.refreshSession().then(() => 0, () => 0));
      assert.ok(faulted().some((x) => /grant_type=refresh_token/.test(x)), 'a renewal was refused as not valid');
      await pg.waitForSelector('#loginView:not([hidden])', { timeout: 10000 });
      assert.strictEqual(await stored(pg), null, 'the sign-in is gone');
      await until(async () => (await text(pg, '#unsentText')) === ES.unsent(1), 8000, 'the sign-in box counts the sale kept');
      assert.strictEqual((await queued(pg)).length, 1, 'the sale is still on the device');
      assert.strictEqual(orders(), 0, 'and not in the system');
      for (const r of held) await r.abort().catch(() => {});
      await pg.unroute(/\/rpc\/pos_record_sale/);
      noErrors(pg);
    }
  },
  {
    name: 'a browser restart with an expired token while the system refuses (402; a browser with no page routing): the sale screen opens from the device at once, sells, and uploads once when the system is back; started again with the outage known, it asks for no renewal at all',
    run: async ({ setFault, faulted }) => {
      openRegister();
      const prof = bareProfile();
      let ctx = null;
      try {
        // the till worked yesterday: menu, numbers and mode kept on the device; its token has since expired
        ctx = await prof.open();
        let pg = await barePage(ctx, { login: 'cafe', lang: 'es' });
        await goto(pg, '/pos');
        await pg.waitForSelector('.pbtn', { timeout: 20000 });
        await settle(pg);
        await pg.evaluate(([k, v]) => localStorage.setItem(k, v), [KEY, JSON.stringify(expiredSession())]);
        await ctx.close(); ctx = null;
        // the browser starts again while Supabase answers 402 to everything
        setFault(FAULT[402]);
        ctx = await prof.open();
        pg = await barePage(ctx, { lang: 'es' });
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
        pg = await barePage(ctx, { lang: 'es' });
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
  },
  {
    name: 'another staff page (Home, the owner login) while the system refuses (402, no page routing) or does not answer: its «Cerrar sesión» and the 30-minute idle sign-out (both db.auth.signOut) end the sign-in on the device, and it is not renewed when the system is back',
    run: async ({ setFault, faulted }) => {
      const bb = await bareBrowser();
      try {
        for (const m of ['402', 'hang']) {
          const pg = await barePage(await bb.context(), { login: 'owner', lang: 'es' });
          await goto(pg, '/home.html');
          await pg.waitForLoadState('networkidle');
          assert.ok(await stored(pg), m + ': signed in');
          setFault(FAULT[m]);
          const t0 = Date.now();
          const r = await pg.evaluate(() => db.auth.signOut({ scope: 'local' }).then((x) => (x.error && (x.error.status + ' ' + x.error.name)) || 'ok'));
          assert.ok(faulted().some((x) => /\/auth\/v1\/logout/.test(x)), m + ': the sign-out reached the stand-in: ' + faulted().join(', '));
          assert.strictEqual(r, 'ok', m + ': the sign-out is completed on the device');
          assert.ok(Date.now() - t0 < 25000, m + ': in ' + (Date.now() - t0) + ' ms');
          assert.strictEqual(await stored(pg), null, m + ': signed out on this device');
          setFault(null);
          await pg.reload({ waitUntil: 'domcontentloaded' });
          await pg.waitForLoadState('networkidle');
          assert.strictEqual(await stored(pg), null, m + ': still signed out once the system answers (never renewed)');
          assert.ok(await pg.isVisible('#loginView'), m + ': the sign-in box');
          await pg.context().close();
        }
      } finally { await bb.close(); }
    }
  },
  {
    name: '«Cerrar sesión» with the system answering and the stored token expired (a device that slept): the sign-in is renewed first, so the system ends it with a valid token',
    run: async ({ browser }) => {
      const pg = await till(browser);
      const seen = [];
      pg.on('request', (r) => { if (/\/auth\/v1\/(logout|token)/.test(r.url())) seen.push({ url: r.url(), auth: (r.headers()['authorization'] || '').replace(/^Bearer\s+/i, '') }); });
      const ex = expiredSession();
      await pg.evaluate(([k, at]) => { const s = JSON.parse(localStorage.getItem(k)); s.access_token = at; s.expires_at = Math.floor(Date.now() / 1000) - 60; localStorage.setItem(k, JSON.stringify(s)); }, [KEY, ex.access_token]);
      await pg.click('#outBtn');
      await pg.waitForSelector('#loginView:not([hidden])', { timeout: 15000 });
      const out = seen.filter((x) => /\/auth\/v1\/logout/.test(x.url));
      assert.strictEqual(out.length, 1, 'one sign-out request');
      assert.ok(seen.some((x) => /grant_type=refresh_token/.test(x.url)), 'the sign-in was renewed first');
      assert.ok(gw.decode(out[0].auth).exp > Date.now() / 1000, 'the sign-out carries a valid token');
      assert.strictEqual(await stored(pg), null, 'signed out');
      assert.deepStrictEqual(pg.alerts, [], 'no question: the system answers');
      noErrors(pg);
    }
  },
  {
    name: '«Cerrar sesión» while the library is renewing into an outage (402) and while every request hangs: signed out within a few seconds, the button saying «Cerrando sesión…» meanwhile',
    run: async ({ browser, setFault }) => {
      for (const m of ['402', 'hang']) {
        const pg = await till(browser);
        setFault(FAULT[m]);
        await pg.evaluate((k) => { const s = JSON.parse(localStorage.getItem(k)); s.expires_at = Math.floor(Date.now() / 1000) - 10; localStorage.setItem(k, JSON.stringify(s)); }, KEY);
        if (m === '402') { pg.evaluate(() => { db.auth.refreshSession(); }).catch(() => {}); await pg.waitForTimeout(500); }   // the library's own renewal, as its 30-s tick
        else await ring(pg, 'Latte', 'card');
        await until(async () => await pg.isVisible('#sysLine'), 45000, m + ': the notice');
        const t0 = Date.now();
        await pg.click('#outBtn');
        let said = false;
        while (Date.now() - t0 < 15000 && !(await pg.isVisible('#loginView').catch(() => false))) {
          if ((await pg.textContent('#outBtn').catch(() => '')) === 'Cerrando sesión…') said = true;
          await pg.waitForTimeout(100);
        }
        await pg.waitForSelector('#loginView:not([hidden])', { timeout: 10000 });
        const ms = Date.now() - t0;
        assert.ok(ms < 8000, m + ': signed out in ' + ms + ' ms');
        assert.ok(said, m + ': the button said «Cerrando sesión…»');
        assert.ok(pg.alerts.some((x) => /El sistema no responde: si cierra la sesión/.test(x)), m + ': it asked first');
        assert.strictEqual(await stored(pg), null, m + ': signed out');
        setFault(null);
        await pg.context().close();
      }
    }
  },
  {
    name: 'a refusal the browser cannot read (the preflight refused too; no page routing): the bar, the chip and the list of unsent sales all say the system is not answering, never «no internet»; the sale goes up once afterwards',
    run: async ({ setFault }) => {
      const bb = await bareBrowser();
      try {
        const pg = await till(null, { bare: await bb.context() });
        setFault(Object.assign({ preflight: 402 }, FAULT[402]));
        await ring(pg, 'Latte', 'card');
        await pg.evaluate(() => syncQueue());
        await until(async () => (await text(pg, '#sysMsg')) === ES.banner && await pg.isVisible('#sysLine'), 30000, 'the bar: ' + await text(pg, '#sysMsg'));
        await until(async () => (await text(pg, '#netChip')) === ES.chip(1), 10000, 'the chip: ' + await text(pg, '#netChip'));
        await pg.click('#netChip');
        await until(async () => /El sistema no responde en este momento/.test(await text(pg, '#queueList')), 10000, 'the list: ' + await text(pg, '#queueList'));
        assert.ok(!/no tiene internet/.test(await text(pg, '#queueList')), 'never «no internet» while the bar says the system');
        await pg.click('#queueClose');
        const q = await queued(pg);
        setFault(null);
        await pg.evaluate(() => syncQueue());
        await until(() => orders() === 1, 45000, 'uploaded');
        assertUploaded(q);
        noErrors(pg);
      } finally { await bb.close(); }
    }
  },
  {
    name: 'a read-only database (SQLSTATE 25006, which PostgREST answers with 405 while reads still work; D-075 M9): the sales stay on the device, the round waits behind the first, the list says the system is not answering and never «El sistema rechazó esta venta», and each sale goes up once when writes are back',
    run: async ({ browser }) => {
      const pg = await till(browser);
      // PostgREST 12.2.3 answers 25006 with 405 {"code":"25006"} (checked against the real binary); here every new sale
      // raises it inside the real pos_record_sale, so the till gets PostgREST's own answer, and reads keep working
      sql(`create function public.test_ro_430() returns trigger language plpgsql as $f$
             begin raise exception 'cannot execute INSERT in a read-only transaction' using errcode = '25006'; end $f$;
           create trigger test_ro_430 before insert on public.orders for each row execute function public.test_ro_430();`);
      let q;
      try {
        await ring(pg, 'Latte', 'card');
        await pg.evaluate(() => syncQueue());
        await until(async () => (await queued(pg)).some((o) => o.err), 20000, 'the upload was tried');
        await ring(pg, 'Espresso', 'card');
        for (let i = 0; i < 3; i++) await pg.evaluate(() => syncQueue());
        q = await queued(pg);
        assert.strictEqual(q.length, 2, 'both sales are kept on the device');
        assert.strictEqual(q[0].err && q[0].err.code, '25006', 'the database said read-only: ' + JSON.stringify(q[0].err));
        assert.strictEqual(q[0].err.kind, 'server', 'a read-only database is the system, not this sale: ' + JSON.stringify(q[0].err));
        assert.ok(!q[1].err, 'the round waits: the second sale is not sent while the first cannot go in: ' + JSON.stringify(q[1].err));
        await pg.click('#netChip');
        await until(async () => /El sistema no responde en este momento/.test(await text(pg, '#queueList')), 10000, 'the list: ' + await text(pg, '#queueList'));
        assert.ok(!/rechazó/.test(await text(pg, '#queueList')), 'never «rechazó»: ' + await text(pg, '#queueList'));
        await pg.click('#queueClose');
        assert.strictEqual(orders(), 0, 'nothing is in the system while it is read-only');
      } finally {
        sql(`drop trigger if exists test_ro_430 on public.orders; drop function if exists public.test_ro_430();`);
      }
      await pg.evaluate(() => syncQueue());
      await until(() => orders() === 2, 45000, 'uploaded when writes are back (' + orders() + ')');
      assertUploaded(q);
      await pg.evaluate(() => syncQueue());
      assert.strictEqual(orders(), 2, 'once each');
      noErrors(pg);
    }
  },
  {
    name: 'the sign-in box also counts, prints and downloads the sales kept only in the IndexedDB copy (this browser lost the list in localStorage); signed in, each goes up once',
    run: async ({ browser, setFault }) => {
      const pg = await till(browser);
      setFault(FAULT[402]);
      await ring(pg, 'Latte', 'card');
      await until(() => pg.evaluate(() => qdbGet().then((c) => !!c && Array.isArray(c.queue) && c.queue.length === 1)), 8000, 'the copy in IndexedDB');
      const q = await queued(pg);
      // the page closed; the browser lost the list and the sign-in (worked on from a plain file of the same site)
      await goto(pg, '/robots.txt');
      await pg.evaluate((k) => { localStorage.removeItem('hg-pos-queue'); localStorage.removeItem(k); }, KEY);
      await goto(pg, '/pos');
      await pg.waitForSelector('#loginView:not([hidden])', { timeout: 15000 });
      await until(async () => (await text(pg, '#unsentText')) === ES.unsent(1), 8000, 'the box counts the copy: ' + await text(pg, '#unsentText'));
      await pg.click('#unsentPrint');
      await until(() => pg.evaluate(() => window.__printed > 0), 5000, 'printed');
      assert.ok(/Latte/.test(await pg.evaluate(() => window.__printedHTML)), 'the printed list names the sale');
      const [dl] = await Promise.all([pg.waitForEvent('download', { timeout: 10000 }), pg.click('#unsentCsv')]);
      assert.ok(fs.readFileSync(await dl.path(), 'utf8').indexOf(q[0].id) > -1, 'the file has it');
      setFault(null);
      await pg.fill('#em', 'cafe@test.local'); await pg.fill('#pw', 'test');
      await pg.click('#loginBtn');
      await pg.waitForSelector('#appView:not([hidden])', { timeout: 15000 });
      await until(() => orders() === 1, 45000, 'uploaded after signing in');
      assertUploaded(q);
      await pg.evaluate(() => syncQueue());
      assert.strictEqual(orders(), 1, 'once');
      noErrors(pg);
    }
  },
  {
    name: 'only the sign-in service refuses (402, then 503, on /auth/v1) while the database answers and the token has expired: the POS shows the bar and never tells staff to sign out, the time clock shows the paper sheet within seconds of a reload, the kitchen its notice; when the sign-in service answers, the sign-in is renewed and each sale goes up once',
    run: async ({ browser, setFault, faulted }) => {
      for (const f of [FAULT[402], FAULT[503]]) {
        sql(`delete from order_items; delete from orders;`);
        const pg = await till(browser);
        const k = await page(null, { context: pg.context(), lang: 'es' });
        await goto(k, '/kitchen');
        await k.waitForSelector('#appView:not([hidden])', { timeout: 15000 });
        const tc = await page(null, { context: pg.context(), lang: 'es' });
        await goto(tc, '/time');
        await until(async () => (await tc.locator('#staffGrid .scard').count()) >= 4, 15000, 'the team');
        await settle(k); await settle(tc);
        setFault(Object.assign({ only: 'auth' }, f));
        // the token really expires (as an hour later): same sign-in, its access token out of date
        const cur = await stored(pg), ex = expiredSession();
        ex.refresh_token = cur.refresh_token; ex.user = cur.user;
        await pg.evaluate(([key, v]) => localStorage.setItem(key, v), [KEY, JSON.stringify(ex)]);
        await ring(pg, 'Latte', 'card');
        await until(async () => (await text(pg, '#sysMsg')) === ES.banner && await pg.isVisible('#sysLine'), 45000, f.status + ': the POS bar');
        await until(async () => (await text(pg, '#netChip')) === ES.chip(1), 45000, f.status + ': the chip: ' + await text(pg, '#netChip'));
        await until(async () => await k.isVisible('#kNote'), 45000, f.status + ': the kitchen notice');
        await until(async () => (await queued(pg)).some((o) => o.err), 45000, f.status + ': the upload was tried');
        await pg.click('#netChip');
        await until(async () => /no cierre la sesión|El sistema no responde/.test(await text(pg, '#queueList')), 5000, f.status + ': it says to wait: ' + await text(pg, '#queueList'));
        const list = await text(pg, '#queueList');
        assert.ok(!/Cerrar sesión y vuelva a ingresar|Sign out and sign in again/.test(list), f.status + ': never «sign out and in again» while the sign-in cannot be renewed: ' + list);
        await pg.click('#queueClose');
        await tc.reload({ waitUntil: 'domcontentloaded' });
        await until(async () => await tc.isVisible('#downCard'), 10000, f.status + ': the clock\'s paper sheet within seconds of a reload');
        assert.strictEqual(await tc.locator('#staffGrid .scard.paper').count(), 4, f.status + ': the names');
        assert.ok(await stored(pg), f.status + ': the sign-in is kept');
        assert.strictEqual(orders(), 0, f.status + ': nothing went up with an expired sign-in');
        const q = await queued(pg);
        // the sign-in service answers again: the light question finds it, the sign-in is renewed, the sale goes up once
        setFault(null);
        await until(() => orders() === 1, 90000, f.status + ': uploaded (' + orders() + ')');
        assertUploaded(q);
        await until(async () => { const s = await stored(pg); return s && s.expires_at * 1000 > Date.now() + 600000; }, 30000, f.status + ': renewed');
        await until(async () => await pg.isHidden('#sysBar') && await k.isHidden('#kNote') && await tc.isHidden('#downCard'), 45000, f.status + ': every page back');
        assert.ok(faulted().some((x) => /\/auth\/v1\/health/.test(x)), f.status + ': the light question was asked while it refused');
        await pg.evaluate(() => syncQueue());
        assert.strictEqual(orders(), 1, f.status + ': once');
        noErrors(pg, k, tc);
        await pg.context().close();
      }
    }
  },
  {
    name: '«Un día sin el sistema» opens in Spanish on a staff device whose browser is in English with no language chosen, and warns to check the date and time of a till started without internet',
    run: async () => {
      const bb = await bareBrowser();
      try {
        const cp = await barePage(await bb.context({ locale: 'en-US' }), { lang: '' });
        await goto(cp, '/contingencia.html');
        await until(async () => (await text(cp, 'h1')) === 'Un día sin el sistema', 8000, 'Spanish first: ' + await text(cp, 'h1'));
        const body = await text(cp, 'body');
        assert.ok(/fecha cada venta con su propio reloj: antes de cobrar, revise que su fecha y su hora estén bien/.test(body), 'the clock warning');
        assert.ok(/anótela en la hoja con un «\?»/.test(body), 'the punch whose outcome is unknown');
        assert.strictEqual(await cp.evaluate(() => localStorage.getItem('hg_lang')), null, 'no language was chosen');
        noErrors(cp);
      } finally { await bb.close(); }
    }
  }
];
