/* Version 1, «La Caja sigue vendiendo» (D-071): the offline start of the staff pages (website/sw.js, registered by
   version.js on a published build only). It keeps only the site's own static files of the POS, the kitchen screen, the
   time clock and the paper procedure (never an API answer), so a till restarted with no internet opens its sale screen
   and sells; a new published build replaces it at the next load; the kill switch (sw-off.txt on the site) and a site
   without sw.js (republishing an earlier release) remove it; without it (http, an old browser) the rest of version 1
   still works. The site's build is stamped by the stand-in (setRelease), as pages.yml stamps a real release; setRelease
   ({hang: true}) makes the site itself never answer (the Wi-Fi connected, no internet behind it). */
'use strict';
const assert = require('assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { page, goto, until, settle, sql, openRegister, cashExact, SITE } = require('../lib');

const ES = { bannerOff: 'Este aparato no tiene internet. Las ventas se guardan en este aparato y se envían solas cuando vuelva.',
             kitchen: 'Esta pantalla no está recibiendo pedidos.', kitchenOff: 'Este aparato no tiene internet.' };
function chromium() { try { return require('playwright').chromium; } catch (e) { return require('/opt/node22/lib/node_modules/playwright').chromium; } }
/* a browser that keeps its profile on disk (its storage, its service worker and its kept files), like a till's browser */
function profile() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'canopy-432-'));
  return {
    open: (offline) => chromium().launchPersistentContext(dir, Object.assign(process.env.PW_CHROMIUM ? { executablePath: process.env.PW_CHROMIUM } : {},
      { viewport: { width: 1280, height: 860 }, locale: 'es-CR', timezoneId: 'America/Costa_Rica', offline: !!offline })),
    remove: () => { try { fs.rmSync(dir, { recursive: true, force: true }); } catch (e) {} }
  };
}
const text = async (pg, sel) => ((await pg.locator(sel).textContent()) || '').replace(/\s+/g, ' ').trim();
const shells = (pg) => pg.evaluate(() => caches.keys().then((k) => k.filter((x) => x.indexOf('hg-shell-') === 0)));
const workers = (pg) => pg.evaluate(() => navigator.serviceWorker.getRegistrations().then((r) => r.map((x) => (x.active || x.installing || x.waiting || {}).scriptURL || '?')));
const keptPage = (pg, cache, p) => pg.evaluate(([c, p2]) => caches.open(c).then((x) => x.match(p2)).then((r) => (r ? r.text() : '')), [cache, p]);
/* the till on a published build, its worker running and every file kept */
async function installed(pg, build) {
  await until(async () => (await shells(pg)).indexOf('hg-shell-' + build) > -1 && await pg.evaluate(() => !!navigator.serviceWorker.controller), 20000, 'the worker of ' + build + ' running');
  await until(async () => (await keptPage(pg, 'hg-shell-' + build, '/pos.html')).indexOf('content="' + build + '"') > -1, 10000, 'the POS of ' + build + ' kept');
}
async function ring(pg, name, pay) {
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
  await until(async () => (await pg.isVisible('#numModal')) || (await pg.evaluate(() => !pendingPay)), 8000, 'the sale');
  if (await pg.isVisible('#numModal')) await pg.click('#numNone');
}
const noErrors = (...pgs) => assert.deepStrictEqual([].concat(...pgs.map((p) => p.errors)), [], 'no page errors');

module.exports.tests = [
  {
    name: 'a till restarted with no internet opens the sale screen from what it kept and sells; only the site\'s own files are kept; back online the sale goes up once',
    run: async ({ setRelease }) => {
      setRelease({ served: 'b1', published: 'b1' });
      openRegister();
      const prof = profile();
      let ctx = null;
      try {
        ctx = await prof.open();
        let pg = await page(null, { context: ctx, login: 'cafe', lang: 'es' });
        await goto(pg, '/pos');
        await pg.waitForSelector('.pbtn', { timeout: 20000 });
        await settle(pg);
        await installed(pg, 'b1');
        const kept = await pg.evaluate(() => caches.open('hg-shell-b1').then((c) => c.keys()).then((k) => k.map((r) => new URL(r.url).pathname).sort()));
        assert.ok(kept.indexOf('/pos.html') > -1 && kept.indexOf('/vendor/supabase-js-2.49.1/supabase.js') > -1, 'the POS and its scripts kept: ' + kept.join(' '));
        assert.ok(kept.every((p) => /^\/(pos|kitchen|time|contingencia)\.html$|^\/(config|version|keypad|login|access|lang)\.js$|^\/vendor\/supabase-js-2\.49\.1\/supabase\.js$/.test(p)),
          'only the site\'s own static files of the staff pages: ' + kept.join(' '));
        // the kitchen screen and the time clock of this device opened once with the system (the clock keeps the names)
        const k0 = await page(null, { context: ctx, lang: 'es' });
        await goto(k0, '/kitchen');
        await k0.waitForSelector('#appView:not([hidden])', { timeout: 15000 });
        await settle(k0);
        await k0.close();
        const c0 = await page(null, { context: ctx, lang: 'es' });
        await goto(c0, '/time');
        await until(async () => (await c0.locator('#staffGrid .scard').count()) >= 4, 15000, 'the team');
        await settle(c0);
        await c0.close();
        await ctx.close(); ctx = null;
        // the till's browser starts again with no internet at all
        ctx = await prof.open(true);
        pg = await page(null, { context: ctx, lang: 'es' });
        const t0 = Date.now();
        await goto(pg, '/pos');
        await pg.waitForSelector('#appView:not([hidden]) .pbtn', { timeout: 15000 });
        const ms = Date.now() - t0;
        assert.ok(ms < 6000, 'the sale screen opened with no internet in ' + ms + ' ms');
        await until(async () => (await text(pg, '#sysMsg')) === ES.bannerOff, 10000, 'the notice');
        await ring(pg, 'Latte', 'cash_crc');
        const q = await pg.evaluate(() => JSON.parse(localStorage.getItem('hg-pos-queue') || '[]'));
        assert.strictEqual(q.length, 1, 'the sale is kept');
        assert.strictEqual(sql(`select count(*) from orders`), '0');
        // the paper procedure opens too
        const cp = await ctx.newPage();
        await cp.goto(SITE + '/contingencia.html', { waitUntil: 'domcontentloaded' });
        await until(async () => (await text(cp, 'h1')) === 'Un día sin el sistema', 8000, 'the paper procedure without internet');
        await cp.close();
        // the kitchen screen opens and says it is not receiving orders (never «Nada que preparar»)
        const k = await page(null, { context: ctx, lang: 'es' });
        await goto(k, '/kitchen');
        await k.waitForSelector('#appView:not([hidden])', { timeout: 15000 });
        await until(async () => (await k.isVisible('#kNote')) && (await text(k, '#kNote b')) === ES.kitchen && (await text(k, '#kWhy')) === ES.kitchenOff,
                    15000, 'the kitchen notice without internet: ' + await text(k, '#kNote'));
        assert.ok((await text(k, '#board')).indexOf('Nada que preparar por ahora.') < 0, 'never «nothing to prepare» without a read');
        // the time clock opens with the team's names of the last read and the paper sheet
        const c = await page(null, { context: ctx, lang: 'es' });
        await goto(c, '/time');
        await until(async () => await c.isVisible('#downCard'), 20000, 'the paper sheet without internet');
        assert.strictEqual(await c.locator('#staffGrid .scard.paper').count(), 4, 'the names of the last read');
        noErrors(k, c);
        await k.close(); await c.close();
        // back online
        await ctx.setOffline(false);
        await pg.evaluate(() => syncQueue());
        await until(() => sql(`select count(*) from orders`) === '1', 30000, 'uploaded');
        assert.strictEqual(sql(`select count(*) from orders where id = '${q[0].id}'`), '1', 'once');
        noErrors(pg);
      } finally { if (ctx) await ctx.close().catch(() => {}); prof.remove(); }
    }
  },
  {
    name: 'a till restarted where neither the site nor the system answers (Wi-Fi without internet): the kept page opens after one 4-s wait and its scripts come from the same copy; the sale goes up once when they answer',
    run: async ({ setRelease, setFault, faulted }) => {
      setRelease({ served: 'b1', published: 'b1' });
      openRegister();
      const prof = profile();
      let ctx = null;
      try {
        ctx = await prof.open();
        let pg = await page(null, { context: ctx, login: 'cafe', lang: 'es' });
        await goto(pg, '/pos');
        await pg.waitForSelector('.pbtn', { timeout: 20000 });
        await settle(pg);
        await installed(pg, 'b1');
        await ctx.close(); ctx = null;
        // the browser starts again; every request to the site and to the system waits for ever
        setRelease({ served: 'b1', published: 'b1', hang: true });
        setFault({ hang: true });
        ctx = await prof.open();
        pg = await page(null, { context: ctx, lang: 'es' });
        const t0 = Date.now();
        await goto(pg, '/pos');
        await pg.waitForSelector('#appView:not([hidden]) .pbtn', { timeout: 20000 });
        const ms = Date.now() - t0;
        assert.ok(ms < 12000, 'the sale screen opened in ' + ms + ' ms');
        assert.strictEqual(await pg.evaluate(() => HG_VERSION.build), 'b1', 'the kept build');
        const asked = faulted().filter((x) => /^SITE /.test(x)).map((x) => x.slice(5));
        assert.ok(asked.indexOf('/pos') > -1, 'the page was asked of the site first: ' + asked.join(' '));
        assert.deepStrictEqual(asked.filter((x) => /^\/(config|version|keypad|login|access|lang)\.js$|^\/vendor\//.test(x)), [],
          'no script of the kept page was asked of the site (one wait, one build): ' + asked.join(' '));
        await ring(pg, 'Latte', 'card');
        const q = await pg.evaluate(() => JSON.parse(localStorage.getItem('hg-pos-queue') || '[]'));
        assert.strictEqual(q.length, 1, 'the sale is kept');
        assert.strictEqual(sql(`select count(*) from orders`), '0');
        // the site and the system answer again
        setRelease({ served: 'b1', published: 'b1' });
        setFault(null);
        await until(async () => { await pg.evaluate(() => syncQueue()).catch(() => {}); return sql(`select count(*) from orders`) === '1'; }, 60000, 'uploaded');
        await pg.waitForTimeout(2000);
        assert.strictEqual(sql(`select count(*) from orders where id = '${q[0].id}'`), '1', 'once');
        assert.strictEqual(sql(`select count(*) from orders`), '1', 'once');
        noErrors(pg);
      } finally { if (ctx) await ctx.close().catch(() => {}); prof.remove(); }
    }
  },
  {
    name: 'a new published build replaces the worker and its kept files at the next load',
    run: async ({ browser, setRelease }) => {
      setRelease({ served: 'b1', published: 'b1' });
      openRegister();
      const pg = await page(browser, { login: 'cafe', lang: 'es' });
      await goto(pg, '/pos');
      await pg.waitForSelector('.pbtn', { timeout: 20000 });
      await installed(pg, 'b1');
      setRelease({ served: 'b2', published: 'b2' });
      await pg.reload({ waitUntil: 'domcontentloaded' });
      await pg.waitForSelector('.pbtn', { timeout: 20000 });
      assert.strictEqual(await pg.evaluate(() => HG_VERSION.build), 'b2', 'the page of b2 (network first)');
      await installed(pg, 'b2');
      await until(async () => JSON.stringify(await shells(pg)) === '["hg-shell-b2"]', 10000, 'the files of b1 deleted: ' + JSON.stringify(await shells(pg)));
      assert.ok((await workers(pg)).every((u) => /sw\.js\?v=b2$/.test(u)), 'only the worker of b2: ' + (await workers(pg)).join(' '));
      // and with no internet it is b2 that opens
      await pg.context().setOffline(true);
      await pg.reload({ waitUntil: 'domcontentloaded' });
      await pg.waitForSelector('#appView:not([hidden]) .pbtn', { timeout: 15000 });
      assert.strictEqual(await pg.evaluate(() => HG_VERSION.build), 'b2');
      await pg.context().setOffline(false);
      noErrors(pg);
    }
  },
  {
    name: 'the kill switch: sw-off.txt on the site removes the worker and its kept files; the till keeps working',
    run: async ({ browser, setRelease }) => {
      setRelease({ served: 'b1', published: 'b1' });
      openRegister();
      const pg = await page(browser, { login: 'cafe', lang: 'es' });
      await goto(pg, '/pos');
      await pg.waitForSelector('.pbtn', { timeout: 20000 });
      await installed(pg, 'b1');
      setRelease({ served: 'b1', published: 'b1', status: { '/sw-off.txt': 200 } });   // the owner publishes the kill switch
      await pg.reload({ waitUntil: 'domcontentloaded' });
      await pg.waitForSelector('.pbtn', { timeout: 20000 });
      await until(async () => (await workers(pg)).length === 0 && (await shells(pg)).length === 0, 20000, 'no worker, no kept files: ' + JSON.stringify(await workers(pg)) + JSON.stringify(await shells(pg)));
      await pg.reload({ waitUntil: 'domcontentloaded' });
      await pg.waitForSelector('.pbtn', { timeout: 20000 });
      await pg.waitForTimeout(2500);
      assert.deepStrictEqual(await workers(pg), [], 'not installed again while sw-off.txt is there');
      await ring(pg, 'Espresso', 'card');
      await until(() => sql(`select count(*) from orders`) === '1', 15000, 'the till sells as before');
      noErrors(pg);
    }
  },
  {
    name: 'republishing a release without sw.js: the worker sees sw.js gone and removes itself',
    run: async ({ browser, setRelease }) => {
      setRelease({ served: 'b1', published: 'b1' });
      openRegister();
      const pg = await page(browser, { login: 'cafe', lang: 'es' });
      await goto(pg, '/pos');
      await pg.waitForSelector('.pbtn', { timeout: 20000 });
      await installed(pg, 'b1');
      // the earlier release has no sw.js, and its pages never start or stop a worker: here the page's own check gets no
      // clear answer (503), so only the worker's own look at sw.js can remove it
      setRelease({ served: 'b1', published: 'b1', status: { '/sw.js': 404, '/sw-off.txt': 503 } });
      await pg.waitForTimeout(10500);   // the worker asks at most every 10 s
      await pg.reload({ waitUntil: 'domcontentloaded' });
      await pg.waitForSelector('.pbtn', { timeout: 20000 });
      await until(async () => (await workers(pg)).length === 0 && (await shells(pg)).length === 0, 20000, 'removed: ' + JSON.stringify(await workers(pg)) + JSON.stringify(await shells(pg)));
      noErrors(pg);
    }
  },
  {
    name: 'without a service worker (http, an old browser) the page starts as before and the rest of version 1 works: sold offline, kept, uploaded once',
    run: async ({ browser, setRelease }) => {
      setRelease({ served: 'b1', published: 'b1' });
      openRegister();
      const pg = await page(browser, { login: 'cafe', lang: 'es' });
      await pg.addInitScript(() => { Object.defineProperty(Navigator.prototype, 'serviceWorker', { get: () => undefined, configurable: true }); });
      await goto(pg, '/pos');
      await pg.waitForSelector('.pbtn', { timeout: 20000 });
      await settle(pg);
      if (await pg.isVisible('#dayModal')) await pg.click('#dayClose');
      await pg.waitForTimeout(2000);
      assert.deepStrictEqual(await shells(pg), [], 'nothing kept');
      await pg.context().setOffline(true);
      await ring(pg, 'Latte', 'card');
      await until(async () => (await text(pg, '#sysMsg')) === ES.bannerOff, 10000, 'the notice');
      await pg.context().setOffline(false);
      await pg.evaluate(() => syncQueue());
      await until(() => sql(`select count(*) from orders`) === '1', 30000, 'uploaded once');
      noErrors(pg);
    }
  },
  {
    name: 'right after a publish, a page of the new build never runs a script of the old one: with the site slow on one script (6 s), the page waits for its own (the old copy is kept under the old build\'s address)',
    run: async ({ setRelease }) => {
      setRelease({ served: 'b1', published: 'b1', tag: ['/login.js'] });
      openRegister();
      const prof = profile();
      let ctx = null;
      try {
        ctx = await prof.open();
        const pg = await page(null, { context: ctx, login: 'cafe', lang: 'es' });
        await goto(pg, '/pos');
        await pg.waitForSelector('.pbtn', { timeout: 20000 });
        await settle(pg);
        await installed(pg, 'b1');
        assert.strictEqual(await pg.evaluate(() => window.__jsBuild && window.__jsBuild['/login.js']), 'b1', 'the site serves login.js of b1');
        const keys = await pg.evaluate(() => caches.open('hg-shell-b1').then((c) => c.keys()).then((k) => k.map((r) => { const u = new URL(r.url); return u.pathname + u.search; })));
        // b2 is published; the site is slow to answer login.js
        setRelease({ served: 'b2', published: 'b2', tag: ['/login.js'], slow: { '/login.js': 6000 } });
        await pg.goto(SITE + '/pos?v=b2', { waitUntil: 'domcontentloaded' });
        await pg.waitForSelector('.pbtn', { timeout: 25000 });
        await until(() => pg.evaluate(() => !!(window.__jsBuild && window.__jsBuild['/login.js'])), 15000, 'login.js ran');
        const got = await pg.evaluate(() => ({ page: document.querySelector('meta[name=hg-build]').content, login: window.__jsBuild['/login.js'],
                                                 src: [...document.scripts].map((x) => x.getAttribute('src')).filter((x) => /login\.js/.test(x || '')).join(' ') }));
        assert.strictEqual(got.src, 'login.js?v=b2', 'the page asks for its own build');
        assert.deepStrictEqual([got.page, got.login], ['b2', 'b2'], 'one build: the page and its script');
        assert.ok(keys.indexOf('/login.js?v=b1') > -1, 'a script is kept under its build\'s address: ' + keys.join(' '));
        noErrors(pg);
      } finally { if (ctx) await ctx.close().catch(() => {}); prof.remove(); }
    }
  },
  {
    name: 'the site answers 5xx for the POS (a GitHub Pages incident) while a copy is kept: the till opens from the kept copy and sells',
    run: async ({ setRelease }) => {
      setRelease({ served: 'b1', published: 'b1' });
      openRegister();
      const prof = profile();
      let ctx = null;
      try {
        ctx = await prof.open();
        const pg = await page(null, { context: ctx, login: 'cafe', lang: 'es' });
        await goto(pg, '/pos');
        await pg.waitForSelector('.pbtn', { timeout: 20000 });
        await settle(pg);
        await installed(pg, 'b1');
        setRelease({ served: 'b1', published: 'b1', status: { '/pos': 503, '/pos.html': 503 } });
        assert.strictEqual((await fetch(SITE + '/pos')).status, 503, 'the site answers 503');
        const t0 = Date.now();
        await pg.reload({ waitUntil: 'domcontentloaded' });
        await pg.waitForSelector('#appView:not([hidden]) .pbtn', { timeout: 15000 });
        assert.ok(Date.now() - t0 < 8000, 'opened from the kept copy in ' + (Date.now() - t0) + ' ms');
        assert.strictEqual(await pg.evaluate(() => document.querySelector('meta[name=hg-build]').content), 'b1', 'the kept page');
        await ring(pg, 'Latte', 'card');
        await until(() => sql(`select count(*) from orders`) === '1', 30000, 'sold and saved');
        noErrors(pg);
      } finally { if (ctx) await ctx.close().catch(() => {}); prof.remove(); }
    }
  }
];
