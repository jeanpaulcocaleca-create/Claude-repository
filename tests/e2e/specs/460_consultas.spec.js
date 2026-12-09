/* Version 5 «Menos consultas en cajas y cocina» (docs/ACTIVACION-CONSULTAS.md, migration 0045, login.js HG_CONSULTAS).
   The till and the kitchen screen look at the orders with ONE call (caja_en_vivo / cocina_en_vivo) that answers «igual»
   (a few bytes) when nothing changed since the stamp of their last answer, on the same rhythm as before while they are on
   screen during the café's hours; slower only with the tab hidden, out of hours or with the quiet setting on (off by
   default). Every request to the stand-in can be held a while (setDelay: a slow connection) and is logged (requests()).
    1) requests per hour, on screen during the café's hours: as many looks as before (one request each), a fraction of
       the bytes; the same pages without the function (reverted): today's read, the same looks, all the bytes;
    2) the tab hidden, out of hours, the quiet setting on: the looks per hour asserted; shown again, a key, a change:
       a look at once and the rhythm back; the first order after a quiet spell within one slow look;
    3) another device's order right after an action of this till (every request held 300 ms): on screen within one
       look, as with today's read (measured too, the function reverted);
    4) a ticket cancelled, voided or delivered elsewhere between two looks (every request held 300 ms): gone from the
       kitchen and the till within one look;
    5) a database without the function (reverted while the pages are open) and a function that fails by itself (500):
       the pages read as before in the same look, show every order, leave the function alone for 10 minutes;
    6) the same data: the one-call reads and the pages' own PostgREST reads, value for value;
    7) the hours in login.js are the café's published hours (index.html, menu.html).
   The version 1 outage specs (430-432) run unchanged. The numbers go to V5_OUT (a JSON file) when it is set. */
'use strict';
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');
const { page, bareBrowser, barePage, goto, until, sql, openRegister, pos, ROOT } = require('../lib');

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const UA = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36 canopy/';
const ID = (n) => 'd0000000-0000-4000-8000-' + String(n).padStart(12, '0');
const SIEMPRE = { horario: { abre: '00:00', cierra: '24:00', margen: 0 } };            /* always open: the normal rhythm */
const NUNCA = { horario: { abre: '00:00', cierra: '00:00', margen: 0 }, calmaMin: 0.05 }; /* always closed, quiet after 3 s */
const out = {};
function save(k, v) {
  out[k] = v;
  if (!process.env.V5_OUT) return;
  let all = {}; try { all = JSON.parse(fs.readFileSync(process.env.V5_OUT, 'utf8')); } catch (e) {}
  fs.writeFileSync(process.env.V5_OUT, JSON.stringify(Object.assign(all, out), null, 1));
}
function runFile(f) {
  const r = spawnSync('psql', ['-X', '-q', '-v', 'ON_ERROR_STOP=1', '--single-transaction', '-d', process.env.CANOPY_E2E_DB, '-f', path.join(ROOT, f)], { encoding: 'utf8' });
  assert.strictEqual(r.status, 0, f + ' runs: ' + r.stderr);
}
const median = (a) => { const s = a.slice().sort((x, y) => x - y); return s.length % 2 ? s[(s.length - 1) / 2] : (s[s.length / 2 - 1] + s[s.length / 2]) / 2; };
const espera = (pg) => pg.evaluate(() => (window.ritmoCaja || window.kRitmo).estado().espera);

/* the register open; two kitchen tickets in the making; a bill left open at the bar */
function seed() {
  openRegister();
  sql(`insert into orders (id, created_at, total_crc, payment_method, status, paid, source, station, pickup_number, needs_kitchen, accepted_at)
         values ('${ID(46001)}', now() - interval '3 minutes', 4000, 'card', 'preparing', true, 'front', 'Caja', 11, true, now() - interval '3 minutes'),
                ('${ID(46002)}', now() - interval '2 minutes', 2500, 'card', 'preparing', true, 'front', 'Caja', 12, true, now() - interval '2 minutes'),
                ('${ID(46003)}', now() - interval '20 minutes', 6500, 'card', 'done', false, 'front', 'Barra', null, false, null);
       update orders set guest_name = 'Mesa 4' where id = '${ID(46003)}';
       insert into order_items (order_id, item_name, price_crc, qty) values
         ('${ID(46001)}', 'T Sandwich', 4000, 1), ('${ID(46002)}', 'T Latte', 2500, 1), ('${ID(46003)}', 'T Bowl', 6500, 1);`);
}
/* an order from another device (the iPad at the bar), in the kitchen */
function otherDevice(n) {
  sql(`insert into orders (id, total_crc, payment_method, status, paid, source, station, pickup_number, needs_kitchen, accepted_at)
         values ('${ID(n)}', 2000, 'card', 'preparing', true, 'front', 'Barra', ${n % 1000}, true, now());
       insert into order_items (order_id, item_name, price_crc, qty) values ('${ID(n)}', 'T Café ${n}', 2000, 1);`);
}
const onTill = (pg, n) => pg.evaluate((num) => [...document.querySelectorAll('#liveBar .lv .n')].some((e) => e.textContent === '#' + num), n % 1000);
const onKitchen = (pg, id) => pg.evaluate((x) => !!document.querySelector('.tk[data-id="' + x + '"]'), id);
/* polls fn every 40 ms: the ms since t0 when it first held, or Infinity after max */
async function took(fn, t0, max) {
  while (Date.now() - t0 < max) { if (await fn()) return Date.now() - t0; await sleep(40); }
  return Infinity;
}
/* the screens' requests in a window, by the device's user agent (bare pages: their preflights reach the stand-in too) */
function count(log, names, t0, W) {
  const res = {};
  for (const name of names) {
    const mine = log.filter((e) => e.at >= t0 && e.at < t0 + W && e.ua.endsWith('canopy/' + name));
    const real = mine.filter((e) => e.method !== 'OPTIONS');
    const looks = real.filter((e) => /\/rest\/v1\/(rpc\/(caja|cocina)_en_vivo|orders)/.test(e.path));
    const paths = {};
    real.forEach((e) => { const k = e.method + ' ' + e.path.split('?')[0]; paths[k] = (paths[k] || 0) + 1; });
    const h = (x) => Math.round(x * 3600000 / W);
    res[name] = { window_s: W / 1000, looks: looks.length, looks_h: h(looks.length), real_h: h(real.length), options_h: h(mine.length - real.length),
                  all_h: h(mine.length), bytes_h: h(real.reduce((s, e) => s + e.bytes, 0)), paths };
  }
  return res;
}
/* a bare page (no routing) with its own user agent; the test can hide it (visibilityState) and give it other hours */
async function screen(bb, name, p, o, prueba) {
  const ctx = await bb.context({ userAgent: UA + name });
  const pg = await barePage(ctx, o);
  await pg.addInitScript(([pr]) => {
    if (pr) window.HG_CONSULTAS_PRUEBA = pr;
    window.__oculta = false;
    Object.defineProperty(Document.prototype, 'visibilityState', { configurable: true, get() { return window.__oculta ? 'hidden' : 'visible'; } });
    Object.defineProperty(Document.prototype, 'hidden', { configurable: true, get() { return !!window.__oculta; } });
  }, [prueba || null]);
  await goto(pg, p);
  return pg;
}
const hide = (pg, v) => pg.evaluate((x) => { window.__oculta = x; document.dispatchEvent(new Event('visibilitychange')); }, v);
const asked = (requests, n0, name, fn) => requests().slice(n0).some((e) => e.ua.endsWith('canopy/' + name) && e.method === 'POST' && e.path.indexOf('/rpc/' + fn) > -1);

module.exports = {
  tests: [
    {
      name: '1 requests per hour on screen during the café\'s hours: as many looks as before, one request each, a fraction of the bytes; without the function, today\'s read',
      run: async ({ requests }) => {
        seed();
        const bb = await bareBrowser();
        try {
          const names = ['caja-quieta', 'caja-cuenta', 'cocina'];
          const pages = {
            'caja-quieta': await screen(bb, 'caja-quieta', '/pos', { login: 'cafe', lang: 'es' }, SIEMPRE),
            'caja-cuenta': await screen(bb, 'caja-cuenta', '/pos', { login: 'cafe', lang: 'es', station: { name: 'Barra', main: false } }, SIEMPRE),
            cocina: await screen(bb, 'cocina', '/kitchen', { login: 'cafe', lang: 'es' }, SIEMPRE)
          };
          await until(() => pages['caja-cuenta'].evaluate(() => typeof liveOrders !== 'undefined' && liveOrders.length >= 3), 20000, 'the open orders');
          await pages['caja-cuenta'].evaluate((x) => openTab(x), ID(46003));
          await until(() => pages['caja-cuenta'].evaluate(() => !document.getElementById('tabModal').hidden), 10000, 'the bill window');
          await until(() => pages.cocina.evaluate(() => document.querySelectorAll('.tk').length === 2), 15000, 'the two tickets');
          await sleep(6000);
          const W = Number(process.env.V5_WINDOW || 90000);
          let t0 = Date.now();
          await sleep(W);
          const after = count(requests(), names, t0, W);
          // the same pages, the function reverted (as before 0045): they read as before in the same look
          runFile('supabase/tools/reversion-0045.sql');
          await sleep(8000);
          t0 = Date.now();
          await sleep(W);
          const before = count(requests(), names, t0, W);
          save('1_on_screen', { with_function: after, without_function: before });
          console.log('        1 ' + JSON.stringify({ with_function: after, without_function: before }));
          const tol = Math.round(3600000 / W * 1.5);   // a look more or less in the window, and some
          for (const n of names) {
            const normal = n === 'cocina' ? 900 : 720, fn = n === 'cocina' ? 'POST /rest/v1/rpc/cocina_en_vivo' : 'POST /rest/v1/rpc/caja_en_vivo';
            assert.deepStrictEqual(Object.keys(after[n].paths).filter((k) => /orders|en_vivo/.test(k)), [fn], n + ': only the one-call read: ' + JSON.stringify(after[n].paths));
            assert.ok(Math.abs(after[n].looks_h - normal) <= tol, n + ': on screen in hours, as many looks as before (' + normal + '/h): ' + after[n].looks_h);
            assert.ok(Math.abs(before[n].looks_h - normal) <= tol, n + ': without the function, the same looks: ' + before[n].looks_h);
            assert.ok(!Object.keys(before[n].paths).some((k) => /en_vivo/.test(k)), n + ': without the function, not asked again (10 minutes): ' + JSON.stringify(before[n].paths));
            assert.ok(after[n].bytes_h * 5 < before[n].bytes_h, n + ': the answers\' bytes a fifth or less: ' + after[n].bytes_h + ' vs ' + before[n].bytes_h);
            assert.ok(after[n].real_h <= before[n].real_h + Math.round(3600000 / W), n + ': no more requests than today\'s read (one look more or less in the window): ' + after[n].real_h + ' vs ' + before[n].real_h);
          }
          for (const p of Object.values(pages)) assert.deepStrictEqual(p.errors, [], 'no page error');
          assert.ok(await onTill(pages['caja-quieta'], 11), 'the till still shows the kitchen ticket #11');
          assert.strictEqual(await pages.cocina.evaluate(() => document.querySelectorAll('.tk').length), 2, 'the kitchen still shows both tickets');
        } finally { await bb.close(); }
      }
    },
    {
      name: '2 the tab hidden, out of hours, the quiet setting on: fewer looks (per hour, asserted); shown again, a key or a change: a look at once and the rhythm back',
      run: async ({ requests }) => {
        seed();
        sql(`insert into public.settings (key, value, updated_by) values ('consultas_quieto', '"on"', 'prueba 460')`);
        const bb = await bareBrowser();
        try {
          const names = ['caja-oculta', 'caja-fuera', 'cocina-fuera', 'caja-quieto'];
          const pages = {
            'caja-oculta': await screen(bb, 'caja-oculta', '/pos', { login: 'cafe', lang: 'es' }, SIEMPRE),
            'caja-fuera': await screen(bb, 'caja-fuera', '/pos', { login: 'cafe', lang: 'es' }, NUNCA),
            'cocina-fuera': await screen(bb, 'cocina-fuera', '/kitchen', { login: 'cafe', lang: 'es' }, NUNCA),
            'caja-quieto': await screen(bb, 'caja-quieto', '/pos', { login: 'cafe', lang: 'es' }, Object.assign({}, SIEMPRE, { calmaMin: 0.05 }))
          };
          for (const n of ['caja-oculta', 'caja-fuera', 'caja-quieto']) await until(() => onTill(pages[n], 11), 20000, n + ' shows the orders');
          await until(() => onKitchen(pages['cocina-fuera'], ID(46001)), 20000, 'the kitchen shows its tickets');
          await hide(pages['caja-oculta'], true);
          await sleep(12000);   // the quiet and the closed screens slow down after 3 s with nothing new; the hidden one at its next look
          const W = Number(process.env.V5_WINDOW2 || 150000);
          const t0 = Date.now();
          await sleep(W);
          const res = count(requests(), names, t0, W);
          save('2_slower', res);
          console.log('        2 ' + JSON.stringify(res));
          assert.ok(res['caja-oculta'].looks_h <= 150 && res['caja-oculta'].looks_h >= 72, 'hidden: every 30 s (about 120/h): ' + res['caja-oculta'].looks_h);
          assert.ok(res['caja-fuera'].looks_h <= 96 && res['caja-fuera'].looks_h >= 24, 'the till out of hours: every 60 s (about 60/h): ' + res['caja-fuera'].looks_h);
          assert.ok(res['cocina-fuera'].looks_h <= 96 && res['cocina-fuera'].looks_h >= 24, 'the kitchen out of hours: every 60 s: ' + res['cocina-fuera'].looks_h);
          assert.ok(res['caja-quieto'].looks_h <= 288 && res['caja-quieto'].looks_h >= 168, 'the quiet setting on: every 15 s (about 240/h): ' + res['caja-quieto'].looks_h);
          // shown again: a look at once, then every 5 s
          let t = Date.now(), n0 = requests().length;
          await hide(pages['caja-oculta'], false);
          const shown = await took(async () => asked(requests, n0, 'caja-oculta', 'caja_en_vivo'), t, 5000);
          assert.ok(shown < 1500, 'shown again: a look at once (' + shown + ' ms)');
          assert.strictEqual(await espera(pages['caja-oculta']), 5000, 'and every 5 s again');
          // out of hours, a key on the till: a look at once
          t = Date.now(); n0 = requests().length;
          await pages['caja-fuera'].keyboard.press('Shift');
          const key = await took(async () => asked(requests, n0, 'caja-fuera', 'caja_en_vivo'), t, 5000);
          assert.ok(key < 1500, 'out of hours, a key: a look at once (' + key + ' ms)');
          // the first order after a quiet spell: within one slow look (60 s out of hours, 15 s quiet), then the rhythm is back
          t = Date.now();
          otherDevice(46101);
          const [k, q] = await Promise.all([
            took(() => onKitchen(pages['cocina-fuera'], ID(46101)), t, 75000).then(async (ms) => ({ ms, espera: await espera(pages['cocina-fuera']) })),
            took(() => onTill(pages['caja-quieto'], 46101), t, 25000).then(async (ms) => ({ ms, espera: await espera(pages['caja-quieto']) }))
          ]);
          save('2_first_after_quiet', { kitchen_out_of_hours: k, till_quiet: q });
          assert.ok(k.ms <= 62000, 'out of hours, the first order after a quiet spell: within one slow look (' + k.ms + ' ms)');
          assert.ok(q.ms <= 16500, 'the quiet setting on: within one quiet look (' + q.ms + ' ms)');
          assert.deepStrictEqual([k.espera, q.espera], [4000, 5000], 'something new: the kitchen back to every 4 s and the till to every 5 s');
          for (const p of Object.values(pages)) assert.deepStrictEqual(p.errors, [], 'no page error');
        } finally { await bb.close(); }
      }
    },
    {
      name: '3 another device\'s order right after an action of this till, every request held 300 ms: on screen within one look, as with today\'s read',
      run: async ({ browser, setDelay }) => {
        seed();
        const pg = await pos(browser, { lang: 'en' });
        await until(() => onTill(pg, 11), 20000, 'the live orders');
        setDelay(300);
        const trial = async (n, mine) => {
          sql(`insert into orders (id, total_crc, payment_method, status, paid, source, station, pickup_number, needs_kitchen)
                 values ('${ID(mine)}', 1500, 'card', 'preparing', true, 'front', 'Caja', ${mine % 1000}, false);
               insert into order_items (order_id, item_name, price_crc, qty) values ('${ID(mine)}', 'T Agua', 1500, 1);`);
          await until(() => onTill(pg, mine), 15000, 'this till\'s order #' + (mine % 1000));
          // the action: «Ready» on this till (it saves, then looks at once)
          const chip = pg.locator('#liveBar .lv', { has: pg.locator('.n', { hasText: new RegExp('^#' + (mine % 1000) + '$') }) });
          await chip.getByRole('button', { name: 'Ready', exact: true }).click();
          await until(() => pg.evaluate((num) => [...document.querySelectorAll('#liveBar .lv.ready .n')].some((e) => e.textContent === '#' + num), mine % 1000), 15000, 'shown ready');
          const t0 = Date.now();
          otherDevice(n);
          return took(() => onTill(pg, n), t0, 20000);
        };
        const withFn = [];
        for (let i = 0; i < 5; i++) withFn.push(await trial(46201 + i, 46301 + i));
        runFile('supabase/tools/reversion-0045.sql');
        await sleep(1500);
        const withoutFn = [];
        for (let i = 0; i < 5; i++) withoutFn.push(await trial(46211 + i, 46311 + i));
        setDelay(0);
        save('3_after_own_action_ms', { with_function: withFn, without_function: withoutFn, median_with: median(withFn), median_without: median(withoutFn) });
        console.log('        3 ' + JSON.stringify({ withFn, withoutFn, medians: [median(withFn), median(withoutFn)] }));
        // a look every 5 s; a look is a request and its preflight, each held 300 ms: at most about 5 s + 1.2 s
        for (const ms of withFn) assert.ok(ms <= 7500, 'with the function: within one look (' + withFn.join(', ') + ' ms)');
        for (const ms of withoutFn) assert.ok(ms <= 7500, 'without it (today\'s read): within one look too (' + withoutFn.join(', ') + ' ms)');
        assert.deepStrictEqual(pg.errors, [], 'no page error');
      }
    },
    {
      name: '4 a ticket cancelled, voided or delivered elsewhere between two looks (every request held 300 ms): gone from the kitchen and the till within one look',
      run: async ({ browser, setDelay }) => {
        seed();
        sql(`insert into orders (id, total_crc, payment_method, status, paid, source, station, pickup_number, needs_kitchen, accepted_at)
             select ('d0000000-0000-4000-8000-0000000464' || lpad(g::text, 2, '0'))::uuid, 2000, 'card', 'preparing', false, 'front', 'Barra', 40 + g, true, now()
               from generate_series(1, 3) g;
             insert into order_items (order_id, item_name, price_crc, qty)
             select ('d0000000-0000-4000-8000-0000000464' || lpad(g::text, 2, '0'))::uuid, 'T Torta ' || g, 2000, 1 from generate_series(1, 3) g;`);
        const till = await pos(browser, { lang: 'en' });
        const k = await page(browser, { login: 'cafe', lang: 'en' });
        await goto(k, '/kitchen');
        await until(async () => (await onKitchen(k, ID(46401))) && (await onKitchen(k, ID(46403))), 20000, 'the kitchen\'s tickets');
        await until(() => onTill(till, 41), 20000, 'the till\'s orders');
        setDelay(300);
        const res = {};
        const changes = [
          ['cancelled', `update orders set status = 'cancelled' where id = '${ID(46401)}'`],
          ['voided', `update orders set voided_at = now(), void_reason = 'prueba 460' where id = '${ID(46402)}'`],
          ['delivered_elsewhere', `update orders set status = 'done', done_at = now() where id = '${ID(46403)}'`]
        ];
        for (let i = 1; i <= changes.length; i++) {
          await sleep(1300 * i);   // another moment between two looks each time
          const id = ID(46400 + i), num = 40 + i;
          const t0 = Date.now();
          sql(changes[i - 1][1]);
          const [a, b] = await Promise.all([took(async () => !(await onKitchen(k, id)), t0, 70000), took(async () => !(await onTill(till, num)), t0, 70000)]);
          res[changes[i - 1][0]] = { kitchen_ms: a, till_ms: b };
        }
        setDelay(0);
        save('4_gone_ms', res);
        console.log('        4 ' + JSON.stringify(res));
        for (const [what, r] of Object.entries(res)) {
          assert.ok(r.kitchen_ms <= 6500, what + ': gone from the kitchen within one look (every 4 s): ' + r.kitchen_ms + ' ms');
          assert.ok(r.till_ms <= 7500, what + ': gone from the till within one look (every 5 s): ' + r.till_ms + ' ms');
        }
        assert.ok(await onKitchen(k, ID(46001)), 'the other tickets stay');
        assert.deepStrictEqual([till.errors, k.errors], [[], []], 'no page error');
      }
    },
    {
      name: '5a a database without the function (reverted while the pages are open): they read as before in the same look, show every order, ask the function again only after 10 minutes',
      run: async ({ browser, requests }) => {
        seed();
        const till = await pos(browser, { lang: 'en' });
        const k = await page(browser, { login: 'cafe', lang: 'en' });
        await goto(k, '/kitchen');
        await until(() => onKitchen(k, ID(46001)), 20000, 'the kitchen\'s tickets');
        await until(() => onTill(till, 11), 20000, 'the till\'s orders');
        runFile('supabase/tools/reversion-0045.sql');
        const t0 = Date.now();
        otherDevice(46501);
        const [a, b] = await Promise.all([took(() => onKitchen(k, ID(46501)), t0, 15000), took(() => onTill(till, 46501), t0, 15000)]);
        assert.ok(a <= 5500 && b <= 6500, 'a new order on both screens within one look: kitchen ' + a + ' ms, till ' + b + ' ms');
        await sleep(20000);
        const log = requests().filter((e) => e.at >= t0 && e.method !== 'OPTIONS');
        const rpc = log.filter((e) => /rpc\/(caja|cocina)_en_vivo/.test(e.path));
        const reads = log.filter((e) => e.method === 'GET' && /\/rest\/v1\/orders\?/.test(e.path));
        save('5a_without_function', { rpc: rpc.map((e) => e.path.split('?')[0] + ' ' + e.status), reads_in_window: reads.length });
        assert.ok(rpc.length <= 2 && rpc.every((e) => e.status >= 400 && e.status < 500), 'the function asked at most once per screen (refused: missing), then left alone: ' + rpc.map((e) => e.path + ' ' + e.status).join(', '));
        assert.ok(reads.length >= 8, 'today\'s read on every look: ' + reads.length);
        assert.ok((await onKitchen(k, ID(46001))) && (await onTill(till, 12)), 'every order still shown');
        assert.ok(await k.locator('#kNote').isHidden(), 'the kitchen does not say «not receiving»');
        assert.deepStrictEqual([till.errors, k.errors], [[], []], 'no page error');
      }
    },
    {
      name: '5b a function that fails by itself (500): the pages read as before in the same look and never show «not receiving»',
      run: async ({ browser, requests }) => {
        seed();
        sql(`create or replace function public.caja_en_vivo(p_sello text default null, p_desde timestamptz default null, p_cuentas_desde timestamptz default null)
               returns jsonb language plpgsql stable as $f$ begin raise exception 'prueba 460' using errcode = 'XX000'; end $f$;
             create or replace function public.cocina_en_vivo(p_sello text default null, p_desde timestamptz default null)
               returns jsonb language plpgsql stable as $f$ begin raise exception 'prueba 460' using errcode = 'XX000'; end $f$;
             notify pgrst, 'reload schema';`);
        await sleep(1000);
        const till = await pos(browser, { lang: 'en' });
        const k = await page(browser, { login: 'cafe', lang: 'en' });
        await goto(k, '/kitchen');
        await until(() => onKitchen(k, ID(46001)), 20000, 'the kitchen\'s tickets (read as before)');
        await until(() => onTill(till, 11), 20000, 'the till\'s orders (read as before)');
        const t0 = Date.now();
        otherDevice(46502);
        const [a, b] = await Promise.all([took(() => onKitchen(k, ID(46502)), t0, 15000), took(() => onTill(till, 46502), t0, 15000)]);
        assert.ok(a <= 5500 && b <= 6500, 'a new order on both screens within one look: kitchen ' + a + ' ms, till ' + b + ' ms');
        await sleep(8000);
        const rpc = requests().filter((e) => e.method === 'POST' && /rpc\/(caja|cocina)_en_vivo/.test(e.path));
        save('5b_failing_function', { rpc: rpc.map((e) => e.path.split('?')[0] + ' ' + e.status + (e.at >= t0 ? ' (later)' : '')) });
        assert.ok(rpc.some((e) => /caja/.test(e.path)) && rpc.some((e) => /cocina/.test(e.path)) && rpc.every((e) => e.status === 500), 'it failed with 500: ' + rpc.map((e) => e.status).join(','));
        assert.deepStrictEqual(rpc.filter((e) => e.at >= t0).map((e) => e.path), [], 'once it failed, left alone (10 minutes): only the looks it was already making as the page opened');
        assert.ok(await k.locator('#kNote').isHidden(), 'the kitchen does not say «not receiving»');
        assert.strictEqual(await till.evaluate(() => liveOk), true, 'the till\'s live bar works');
        assert.deepStrictEqual([till.errors, k.errors], [[], []], 'no page error');
      }
    },
    {
      name: '6 the same data: caja_en_vivo and cocina_en_vivo give, value for value, what the pages\' own PostgREST reads give',
      run: async ({ browser }) => {
        seed();
        sql(`insert into rooms (id, number, code) values ('${ID(46601)}', 46, 'prueba-460') on conflict do nothing;
             insert into orders (id, created_at, total_crc, payment_method, status, paid, source, room_id, guest_name, guest_phone, guest_lang, needs_kitchen, notes)
               values ('${ID(46602)}', now() - interval '1 minute', 3000, 'pending', 'new', false, 'room', '${ID(46601)}', 'Ana', '+50688880000', 'en', true, 'sin hielo');
             insert into order_items (order_id, item_name, price_crc, qty) values ('${ID(46602)}', 'T Jugo', 1500, 2);
             update orders set kitchen_round = 2, kitchen_rev = 1, discount_crc = 500, subtotal_crc = 7000, parts_crc = 2000 where id = '${ID(46003)}';
             insert into order_items (order_id, item_name, price_crc, qty, round, added_at) values ('${ID(46003)}', 'T Postre', 1000, 1, 2, now());
             insert into orders (id, created_at, total_crc, payment_method, status, paid, source, station, needs_kitchen, accepted_at, pickup_number)
               values ('${ID(46603)}', cr_today_start() - interval '2 days', 5000, 'pending', 'preparing', false, 'front', 'Barra', true, now(), 77);
             insert into order_items (order_id, item_name, price_crc, qty) values ('${ID(46603)}', 'T Ayer', 5000, 1);`);
        const till = await pos(browser, { lang: 'en' });
        await until(() => onTill(till, 11), 20000, 'the live orders');
        const got = await till.evaluate(async () => {
          const start = crDayStart(), old = new Date(start.getTime() - OPEN_DAYS * 86400000);
          const cols = 'id,created_at,status,source,pickup_number,needs_kitchen,total_crc,subtotal_crc,discount_crc,paid,station,guest_name,guest_phone,guest_lang,notes,rooms(number),order_items(item_name,qty,price_crc),parts_crc,done_at,kitchen_round,kitchen_rev';
          const a = await db.rpc('caja_en_vivo', { p_desde: start.toISOString(), p_cuentas_desde: old.toISOString() });
          const b = await db.from('orders').select(cols).is('voided_at', null).order('created_at')
            .or('and(created_at.gte."' + start.toISOString() + '",status.in.(new,preparing,ready)),and(paid.is.false,status.neq.cancelled,created_at.gte."' + old.toISOString() + '")');
          const ks = new Date(); ks.setHours(0, 0, 0, 0);
          const kc = 'id,created_at,accepted_at,ready_at,status,pickup_number,source,notes,guest_name,needs_kitchen,voided_at,rooms(number),kitchen_round,kitchen_rev,order_items(item_name,qty,round,added_at),station';
          const c = await db.rpc('cocina_en_vivo', { p_desde: ks.toISOString() });
          const d = await db.from('orders').select(kc).in('status', ['preparing', 'ready']).eq('needs_kitchen', true).is('voided_at', null)
            .or('created_at.gte."' + ks.toISOString() + '",accepted_at.gte."' + ks.toISOString() + '"').order('created_at');
          return { a: a.data && a.data.pedidos, b: b.data, c: c.data && c.data.comandas, d: d.data, errs: [a.error, b.error, c.error, d.error] };
        });
        assert.deepStrictEqual(got.errs, [null, null, null, null], 'all four reads work');
        const norm = (x) => JSON.parse(JSON.stringify(x, (k, v) => (v && typeof v === 'object' && !Array.isArray(v) ? Object.keys(v).sort().reduce((o, kk) => { o[kk] = v[kk]; return o; }, {}) : v)));
        assert.ok(got.b.length >= 5 && got.d.length >= 3, 'a real list: ' + got.b.length + ' orders, ' + got.d.length + ' tickets');
        assert.deepStrictEqual(norm(got.a), norm(got.b), 'the till: the same rows, order and values');
        assert.deepStrictEqual(norm(got.c), norm(got.d), 'the kitchen: the same rows, order and values');
        assert.ok(got.a.some((o) => o.rooms && o.rooms.number === 46) && got.c.some((o) => o.id === ID(46603)), 'with a room order and an earlier day\'s bill back in the kitchen');
        assert.deepStrictEqual(till.errors, [], 'no page error');
      }
    },
    {
      name: '7 the hours in login.js are the café\'s published hours (index.html and menu.html, openingHoursSpecification)',
      run: async () => {
        const js = fs.readFileSync(path.join(ROOT, 'website/login.js'), 'utf8');
        const m = js.match(/var HORARIO = \{ abre: '(\d\d:\d\d)', cierra: '(\d\d:\d\d)', margen: (\d+) \};/);
        assert.ok(m, 'login.js names the hours');
        for (const f of ['website/index.html', 'website/menu.html']) {
          const h = fs.readFileSync(path.join(ROOT, f), 'utf8');
          const ld = [...h.matchAll(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/g)].map((x) => x[1]).join('\n');
          const o = ld.match(/"opens":\s*"(\d\d:\d\d)"/), c = ld.match(/"closes":\s*"(\d\d:\d\d)"/);
          assert.ok(o && c, f + ' publishes its hours');
          assert.deepStrictEqual([m[1], m[2]], [o[1], c[1]], f + ': the same opening and closing time');
        }
        assert.ok(Number(m[3]) <= 60, 'a margin of at most an hour: ' + m[3]);
      }
    }
  ]
};
