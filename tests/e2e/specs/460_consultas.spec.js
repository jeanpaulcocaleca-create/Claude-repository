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
    7) the café's hours on the server (consultas_horario_cafe) are its published hours (index.html, menu.html);
   Fix round (the reviews of version 5):
    8) the reversal of 0045 with the pages open and slowed down (tab hidden, closed): every screen is back to every 5 s
       and 4 s from its next look, without a reload or a republish; a till opened on the reverted database never slows;
    9) the owner's room-ordering window counts as open (the server's clock); closed, a screen never waits past the moment
       the café opens;
   10) answers that arrive out of order: a list read later is shown when it arrives; a list read earlier that arrives
       late is dropped (the xmax of each read);
   11) the same delay as the pages before version 5 (aa9837f, served next to the new ones, every request held 300 ms,
       their looks started at the same moment): another device's order and a cancellation at random moments.
   Integration review 2026-12-09:
   10c) two lists with the same xmax (either side of the commit of an earlier transaction): the one with more
       transactions in progress (nxip) is the older one, dropped when it arrives last; the order's chime rings once;
   12) version 5's own off switch on Home (consultas_en_vivo «off»): the screens are back to today's read and rhythm
       from their next look, with nothing reverted or republished and version 6 untouched; on again, the call again.
   Test 2 also: a sign-in renewed by itself is not something done on the device (the slow rhythm stays); the setting
   turned off, or 0045 reverted, brings a quiet till back to every 5 s from its next look.
   Out of hours (closed) in a test: the café's hours replaced by none and room ordering off (cerrado); open: room ordering
   all day (abierto, in seed). The version 1 outage specs (430-432) run unchanged. The numbers go to V5_OUT (a JSON
   file) when it is set. */
'use strict';
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');
const os = require('os');
const { page, bareBrowser, barePage, goto, until, sql, openRegister, pos, ROOT } = require('../lib');
const gw = require('../gateway');

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const UA = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36 canopy/';
const ID = (n) => 'd0000000-0000-4000-8000-' + String(n).padStart(12, '0');
const CALMA = { calmaMin: 0.05 };   /* quiet after 3 s with nothing new (10 minutes in the café) */
/* open all day: room ordering from 00:00 to 23:59 (the server counts the owner's room-ordering window as open) */
const abierto = () => sql(`update public.app_settings set room_orders_enabled = true, room_open = '00:00', room_close = '23:59' where id = 1`);
/* the café's hours on the server replaced (this test database only), and room ordering off: closed; abre/cierra 'HH:MM:SS'
   (none: closed all day, never opening) */
function cafe(abre, cierra) {
  sql(`create or replace function public.consultas_horario_cafe(out abre time, out cierra time, out margen_min integer)
         language sql stable set search_path = public, pg_temp as $f$ select time '${abre || '00:00'}', time '${cierra || '00:00'}', 0 $f$;
       update public.app_settings set room_orders_enabled = false where id = 1;`);
}
const cerrado = () => cafe();
/* Costa Rica's time on the server's clock, plus s seconds, as 'HH:MM:SS' */
const crTime = (s) => sql(`select to_char((now() at time zone 'America/Costa_Rica') + interval '${s || 0} seconds', 'HH24:MI:SS')`);
/* a window that must not cross Costa Rica's midnight: wait it out (at most the minutes asked) */
async function lejosDeMedianoche(minutos) {
  for (;;) {
    const t = crTime(0).split(':').map(Number), m = t[0] * 60 + t[1];
    if (m < 24 * 60 - minutos) return;
    await sleep(20000);
  }
}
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
/* reversion-0045.sql, after reversion-0047.sql and reversion-0046.sql: 0047 (version 7, the public site's reads) and 0046
   (version 6, the kept punches) come after 0045, and each reversal refuses while a later migration is applied; nothing of
   0046 or 0047 is on the till or the kitchen */
function revert0045() { runFile('supabase/tools/reversion-0047.sql'); runFile('supabase/tools/reversion-0046.sql'); runFile('supabase/tools/reversion-0045.sql'); }
const median = (a) => { const s = a.slice().sort((x, y) => x - y); return s.length % 2 ? s[(s.length - 1) / 2] : (s[s.length / 2 - 1] + s[s.length / 2]) / 2; };
const estado = (pg) => pg.evaluate(() => (window.ritmoCaja || window.kRitmo).estado());
const espera = async (pg) => (await estado(pg)).espera;

/* the register open; two kitchen tickets in the making; a bill left open at the bar; the café open */
function seed() {
  openRegister();
  abierto();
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
            'caja-quieta': await screen(bb, 'caja-quieta', '/pos', { login: 'cafe', lang: 'es' }),
            'caja-cuenta': await screen(bb, 'caja-cuenta', '/pos', { login: 'cafe', lang: 'es', station: { name: 'Barra', main: false } }),
            cocina: await screen(bb, 'cocina', '/kitchen', { login: 'cafe', lang: 'es' })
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
          revert0045();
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
      name: '2 the tab hidden, closed, the quiet setting on: fewer looks (per hour, asserted); shown again, a key or a change: a look at once and the rhythm back; a sign-in renewed by itself changes nothing; the setting off or 0045 reverted: every 5 s again from the next look',
      run: async ({ requests }) => {
        seed();
        const bb = await bareBrowser();
        try {
          // A) closed (the café's hours none, room ordering off): a till with its tab hidden, a till and the kitchen
          cerrado();
          const names = ['caja-oculta', 'caja-fuera', 'cocina-fuera'];
          const pages = {
            'caja-oculta': await screen(bb, 'caja-oculta', '/pos', { login: 'cafe', lang: 'es' }),
            'caja-fuera': await screen(bb, 'caja-fuera', '/pos', { login: 'cafe', lang: 'es' }, CALMA),
            'cocina-fuera': await screen(bb, 'cocina-fuera', '/kitchen', { login: 'cafe', lang: 'es' }, CALMA)
          };
          for (const n of ['caja-oculta', 'caja-fuera']) await until(() => onTill(pages[n], 11), 20000, n + ' shows the orders');
          await until(() => onKitchen(pages['cocina-fuera'], ID(46001)), 20000, 'the kitchen shows its tickets');
          await hide(pages['caja-oculta'], true);
          await sleep(12000);   // the closed screens slow down after 3 s with nothing new; the hidden one at its next look
          const W = Number(process.env.V5_WINDOW2 || 150000);
          let t0 = Date.now();
          await sleep(W);
          const res = count(requests(), names, t0, W);
          save('2_slower', res);
          console.log('        2 ' + JSON.stringify(res));
          assert.ok(res['caja-oculta'].looks_h <= 150 && res['caja-oculta'].looks_h >= 72, 'hidden: every 30 s (about 120/h): ' + res['caja-oculta'].looks_h);
          assert.ok(res['caja-fuera'].looks_h <= 96 && res['caja-fuera'].looks_h >= 24, 'the till closed: every 60 s (about 60/h): ' + res['caja-fuera'].looks_h);
          assert.ok(res['cocina-fuera'].looks_h <= 96 && res['cocina-fuera'].looks_h >= 24, 'the kitchen closed: every 60 s: ' + res['cocina-fuera'].looks_h);
          // a sign-in renewed by itself (supabase-js, about once an hour; the same event): a look, not something done here
          for (const n of ['caja-fuera', 'cocina-fuera']) await pages[n].evaluate(() => db.auth.refreshSession());
          await sleep(3000);
          const renov = { caja: await estado(pages['caja-fuera']), cocina: await estado(pages['cocina-fuera']) };
          save('2_after_sign_in_renewed', renov);
          assert.deepStrictEqual([renov.caja.espera, renov.caja.calma, renov.cocina.espera, renov.cocina.calma], [60000, true, 60000, true],
                                 'a renewed sign-in: still every 60 s and still quiet: ' + JSON.stringify(renov));
          // shown again: a look at once, then every 5 s
          let t = Date.now(), n0 = requests().length;
          await hide(pages['caja-oculta'], false);
          const shown = await took(async () => asked(requests, n0, 'caja-oculta', 'caja_en_vivo'), t, 5000);
          assert.ok(shown < 1500, 'shown again: a look at once (' + shown + ' ms)');
          assert.strictEqual(await espera(pages['caja-oculta']), 5000, 'and every 5 s again');
          // closed, a key on the till: a look at once
          t = Date.now(); n0 = requests().length;
          await pages['caja-fuera'].keyboard.press('Shift');
          const key = await took(async () => asked(requests, n0, 'caja-fuera', 'caja_en_vivo'), t, 5000);
          assert.ok(key < 1500, 'closed, a key: a look at once (' + key + ' ms)');
          // the first order after a quiet spell, closed: within one slow look (60 s), then the rhythm is back
          await until(async () => (await espera(pages['cocina-fuera'])) === 60000, 10000, 'the kitchen still slow');
          t = Date.now();
          otherDevice(46101);
          const k = await took(() => onKitchen(pages['cocina-fuera'], ID(46101)), t, 75000);
          const ke = await espera(pages['cocina-fuera']);
          // B) open (room ordering all day), the quiet setting on: a till looks every 15 s after the quiet minutes
          abierto();
          sql(`insert into public.settings (key, value, updated_by) values ('consultas_quieto', '"on"', 'prueba 460')`);
          const q = await screen(bb, 'caja-quieto', '/pos', { login: 'cafe', lang: 'es' }, CALMA);
          await until(() => onTill(q, 11), 20000, 'the quiet till shows the orders');
          await until(async () => (await espera(q)) === 15000, 30000, 'the quiet till at every 15 s');
          const W3 = Number(process.env.V5_WINDOW3 || 90000);
          t0 = Date.now();
          await sleep(W3);
          const rq = count(requests(), ['caja-quieto'], t0, W3);
          save('2_quiet', rq);
          assert.ok(rq['caja-quieto'].looks_h <= 288 && rq['caja-quieto'].looks_h >= 160, 'the quiet setting on: every 15 s (about 240/h): ' + rq['caja-quieto'].looks_h);
          t = Date.now();
          otherDevice(46102);
          const qms = await took(() => onTill(q, 46102), t, 25000);
          const qe = await espera(q);
          save('2_first_after_quiet', { kitchen_closed: { ms: k, espera: ke }, till_quiet: { ms: qms, espera: qe } });
          assert.ok(k <= 62000, 'closed, the first order after a quiet spell: within one slow look (' + k + ' ms)');
          assert.ok(qms <= 16500, 'the quiet setting on: within one quiet look (' + qms + ' ms)');
          assert.deepStrictEqual([ke, qe], [4000, 5000], 'something new: the kitchen back to every 4 s and the till to every 5 s');
          // the owner turns the setting off: from the till's next look, every 5 s (nothing reloaded)
          await until(async () => (await espera(q)) === 15000, 30000, 'quiet again');
          sql(`update public.settings set value = '"off"' where key = 'consultas_quieto'`);
          const off = await took(async () => (await espera(q)) === 5000, Date.now(), 25000);
          // on again, quiet again; then 0045 reverted: from its next look, every 5 s and today's read
          sql(`update public.settings set value = '"on"' where key = 'consultas_quieto'`);
          await until(async () => (await espera(q)) === 15000, 40000, 'quiet again');
          revert0045();
          const rev = await took(async () => (await espera(q)) === 5000, Date.now(), 25000);
          await sleep(2000);
          t0 = Date.now();
          await sleep(30000);
          const after = count(requests(), ['caja-quieto'], t0, 30000)['caja-quieto'];
          save('2_setting_off_and_reverted', { setting_off_ms: off, reverted_ms: rev, after_30s: after });
          assert.ok(off <= 16500, 'the setting turned off: every 5 s from the next look (' + off + ' ms)');
          assert.ok(rev <= 16500, '0045 reverted: every 5 s from the next look (' + rev + ' ms)');
          assert.ok(after.looks >= 5 && Object.keys(after.paths).every((p) => /GET \/rest\/v1\/orders/.test(p) || !/orders|en_vivo/.test(p)),
                    'then a look every 5 s with today\'s read: ' + JSON.stringify(after));
          assert.strictEqual((await estado(q)).servidor, false, 'the rhythm knows no answer of the call');
          for (const p of Object.values(pages).concat([q])) assert.deepStrictEqual(p.errors, [], 'no page error');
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
        revert0045();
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
        revert0045();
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
      name: '7 the café\'s hours on the server (consultas_horario_cafe, 0045) are its published hours (index.html and menu.html, openingHoursSpecification)',
      run: async () => {
        const [abre, cierra, margen] = sql(`select to_char(abre, 'HH24:MI') || ' ' || to_char(cierra, 'HH24:MI') || ' ' || margen_min from public.consultas_horario_cafe()`).split(' ');
        for (const f of ['website/index.html', 'website/menu.html']) {
          const h = fs.readFileSync(path.join(ROOT, f), 'utf8');
          const ld = [...h.matchAll(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/g)].map((x) => x[1]).join('\n');
          const o = ld.match(/"opens":\s*"(\d\d:\d\d)"/), c = ld.match(/"closes":\s*"(\d\d:\d\d)"/);
          assert.ok(o && c, f + ' publishes its hours');
          assert.deepStrictEqual([abre, cierra], [o[1], c[1]], f + ': the same opening and closing time');
        }
        assert.ok(Number(margen) <= 60, 'a margin of at most an hour: ' + margen);
        assert.ok(!/HORARIO|enHorario/.test(fs.readFileSync(path.join(ROOT, 'website/login.js'), 'utf8')), 'the pages keep no hours of their own (the server\'s clock decides)');
      }
    },
    {
      name: '8 0045 reverted with the pages open and slowed down (tab hidden, closed): every screen back to every 5 s and 4 s from its next look, nothing reloaded; a till opened on the reverted database never slows down',
      run: async ({ requests }) => {
        seed();
        cerrado();
        const bb = await bareBrowser();
        try {
          const names = ['r-oculta', 'r-caja', 'r-cocina'];
          const normal = { 'r-oculta': 5000, 'r-caja': 5000, 'r-cocina': 4000, 'r-nueva': 5000 };
          const pages = {
            'r-oculta': await screen(bb, 'r-oculta', '/pos', { login: 'cafe', lang: 'es' }),
            'r-caja': await screen(bb, 'r-caja', '/pos', { login: 'cafe', lang: 'es' }, CALMA),
            'r-cocina': await screen(bb, 'r-cocina', '/kitchen', { login: 'cafe', lang: 'es' }, CALMA)
          };
          for (const n of ['r-oculta', 'r-caja']) await until(() => onTill(pages[n], 11), 20000, n + ' shows the orders');
          await until(() => onKitchen(pages['r-cocina'], ID(46001)), 20000, 'the kitchen shows its tickets');
          await hide(pages['r-oculta'], true);
          await until(async () => (await espera(pages['r-oculta'])) === 30000 && (await espera(pages['r-caja'])) === 60000 && (await espera(pages['r-cocina'])) === 60000,
                      40000, 'all three slowed down (30 s, 60 s, 60 s)');
          revert0045();
          const t = Date.now();
          const back = await Promise.all(names.map((n) => took(async () => (await espera(pages[n])) === normal[n], t, 75000)));
          // a till opened now, on the reverted database (an older database), hidden and quiet: no answer of the call, no slowing
          const nueva = await screen(bb, 'r-nueva', '/pos', { login: 'cafe', lang: 'es' }, CALMA);
          await until(() => onTill(nueva, 11), 20000, 'the new till shows the orders');
          await hide(nueva, true);
          await sleep(8000);
          const t0 = Date.now();
          await sleep(30000);
          const all = names.concat(['r-nueva']);
          const res = count(requests(), all, t0, 30000);
          const st = {};
          for (const n of all) st[n] = await estado(n === 'r-nueva' ? nueva : pages[n]);
          save('8_reverted_while_slow', { back_ms: back, window_30s: res, estado: st });
          console.log('        8 ' + JSON.stringify({ back_ms: back, looks: all.map((n) => res[n].looks) }));
          assert.ok(back[0] <= 32000 && back[1] <= 62000 && back[2] <= 62000, 'back to 5 s / 5 s / 4 s from the next look: ' + back.join(', ') + ' ms');
          for (const n of all) {
            assert.strictEqual(st[n].espera, normal[n], n + ': every ' + normal[n] / 1000 + ' s: ' + JSON.stringify(st[n]));
            assert.strictEqual(st[n].servidor, false, n + ': no answer of the call');
            assert.ok(res[n].looks >= (normal[n] === 4000 ? 6 : 5), n + ': a look every ' + normal[n] / 1000 + ' s in 30 s: ' + res[n].looks);
            assert.ok(!Object.keys(res[n].paths).some((k) => /en_vivo/.test(k)), n + ': today\'s read: ' + JSON.stringify(res[n].paths));
          }
          for (const p of Object.values(pages).concat([nueva])) assert.deepStrictEqual(p.errors, [], 'no page error');
        } finally { await bb.close(); }
      }
    },
    {
      name: '9 the owner\'s room-ordering window counts as open (the server\'s clock); closed, a screen never waits past the moment the café opens',
      run: async () => {
        seed();
        // the windows below stay inside one Costa Rica day and last a few minutes (the test takes about three): it waits
        // at most 8 minutes near midnight (integration review 2026-12-09: it waited up to 74 minutes for 2-hour windows,
        // past the CI job's limit)
        await lejosDeMedianoche(8);
        // the café's own hours none; room ordering on from 2 minutes before now to 6 after (as the owner sets it in the Gestor)
        cafe();
        sql(`update public.app_settings set room_orders_enabled = true,
               room_open = case when (now() at time zone 'America/Costa_Rica')::time < '00:02' then '00:00'::time
                                else ((now() at time zone 'America/Costa_Rica') - interval '2 minutes')::time end,
               room_close = ((now() at time zone 'America/Costa_Rica') + interval '6 minutes')::time where id = 1;
             insert into public.rooms (id, number, code) values ('${ID(46901)}', 49, 'prueba-460-9') on conflict do nothing;`);
        const bb = await bareBrowser();
        try {
          const till = await screen(bb, 'h-caja', '/pos', { login: 'cafe', lang: 'es' }, CALMA);
          const k = await screen(bb, 'h-cocina', '/kitchen', { login: 'cafe', lang: 'es' }, CALMA);
          await until(() => onTill(till, 11), 20000, 'the till shows the orders');
          await until(() => onKitchen(k, ID(46001)), 20000, 'the kitchen shows its tickets');
          await sleep(10000);   // quiet (3 s): out of the café's hours it would slow down
          const e1 = { caja: await estado(till), cocina: await estado(k) };
          assert.deepStrictEqual([e1.caja.abierto, e1.caja.calma, e1.caja.espera, e1.cocina.abierto, e1.cocina.calma, e1.cocina.espera],
                                 [true, true, 5000, true, true, 4000], 'room ordering open: open, quiet, still every 5 s and 4 s: ' + JSON.stringify(e1));
          // a guest's room order and another device's ticket: within one look, as during the café's hours
          let t = Date.now();
          sql(`insert into public.orders (id, total_crc, payment_method, status, paid, source, room_id, guest_name, needs_kitchen)
                 values ('${ID(46902)}', 3000, 'pending', 'new', false, 'room', '${ID(46901)}', 'Ana', true);
               insert into public.order_items (order_id, item_name, price_crc, qty) values ('${ID(46902)}', 'T Jugo', 3000, 1);`);
          otherDevice(46903);
          const [roomMs, kMs] = await Promise.all([took(() => till.evaluate((x) => liveOrders.some((o) => o.id === x), ID(46902)), t, 20000),
                                                   took(() => onKitchen(k, ID(46903)), t, 20000)]);
          // closed until the café's hours open in 45 s (room ordering off): slowed, but never past the opening
          const abre = crTime(45), cierra = crTime(45 + 300);
          const opening = Date.now() + 45000;
          cafe(abre, cierra);
          await until(async () => (await estado(till)).abierto === false && (await estado(k)).abierto === false, 15000, 'both told it is closed');
          let maxWait = { caja: 0, cocina: 0 };
          while (Date.now() < opening - 1500) {
            maxWait.caja = Math.max(maxWait.caja, await espera(till)); maxWait.cocina = Math.max(maxWait.cocina, await espera(k));
            await sleep(500);
          }
          await sleep(Math.max(0, opening + 1000 - Date.now()));
          t = Date.now();
          otherDevice(46904);
          const [a, b] = await Promise.all([took(() => onTill(till, 46904), t, 70000), took(() => onKitchen(k, ID(46904)), t, 70000)]);
          const e2 = { caja: await estado(till), cocina: await estado(k) };
          save('9_room_window_and_opening', { room_order_ms: roomMs, kitchen_ms: kMs, max_wait_closed: maxWait, after_opening_ms: [a, b], estado: e2 });
          console.log('        9 ' + JSON.stringify({ roomMs, kMs, maxWait, after_opening_ms: [a, b] }));
          assert.ok(roomMs <= 6500 && kMs <= 5500, 'room ordering open: the room order on the till and the ticket on the kitchen within one look: ' + roomMs + ', ' + kMs + ' ms');
          assert.ok(maxWait.caja > 5000 && maxWait.caja <= 46000 && maxWait.cocina > 4000 && maxWait.cocina <= 46000,
                    'closed and quiet: slowed down, but never waiting past the opening (45 s): ' + JSON.stringify(maxWait));
          assert.ok(a <= 7000 && b <= 6000, 'an order right after the opening: within one look of the normal rhythm: ' + a + ', ' + b + ' ms');
          assert.deepStrictEqual([e2.caja.abierto, e2.caja.espera, e2.cocina.abierto, e2.cocina.espera], [true, 5000, true, 4000], 'open: every 5 s and 4 s');
          assert.deepStrictEqual([till.errors, k.errors], [[], []], 'no page error');
        } finally { await bb.close(); }
      }
    },
    {
      name: '10 answers that arrive out of order: a list read later is shown when it arrives; a list read earlier that arrives late is dropped',
      run: async ({ browser }) => {
        seed();
        const till = await pos(browser, { lang: 'en' });
        await until(() => onTill(till, 11), 20000, 'the live orders');
        const RPC = /\/rest\/v1\/rpc\/caja_en_vivo/;
        // a) the next look of the rhythm held before it reaches the server; meanwhile a look of this till answers, and
        //    another device saves an order; the held look then reads it: shown when that answer arrives
        let caught, releaseA;
        const isHeld = new Promise((r) => { caught = r; }), gateA = new Promise((r) => { releaseA = r; });
        let holding = true;
        await till.route(RPC, async (route) => { if (!holding) return route.continue(); holding = false; caught(); await gateA; return route.continue(); });
        await isHeld;
        await till.evaluate(() => pollLive());   // this till's own look, answered first
        otherDevice(46801);
        let t = Date.now();
        releaseA();
        const newer = await took(() => onTill(till, 46801), t, 15000);
        await till.unroute(RPC);
        // b) the next look reads at once, its answer held; another device's order; this till's own look shows it; the
        //    held answer (read before the order) arrives last: dropped, the order stays
        otherDevice(46802);   // so that the held answer is a whole list, not «igual»
        let fetched, releaseB;
        const isFetched = new Promise((r) => { fetched = r; }), gateB = new Promise((r) => { releaseB = r; });
        holding = true;
        let heldList = null;
        await till.route(RPC, async (route) => {
          if (!holding) return route.continue();
          holding = false;
          const resp = await route.fetch();   // the server reads now
          heldList = await resp.text();
          fetched();
          await gateB;
          return route.fulfill({ response: resp, body: heldList });
        });
        await isFetched;
        otherDevice(46803);
        await till.evaluate(() => pollLive());   // its own look: the list with #803, read after the held one
        const shownOwn = await onTill(till, 46803);
        releaseB();
        await sleep(1500);
        const stays = await onTill(till, 46803);
        await till.unroute(RPC);
        const held = JSON.parse(heldList || '{}');
        save('10_out_of_order', { newer_shown_ms: newer, own_look_shown: shownOwn, stays_after_older: stays });
        console.log('        10 ' + JSON.stringify({ newer, shownOwn, stays, heldHas803: JSON.stringify(held).indexOf(ID(46803)) > -1 }));
        assert.ok(newer <= 2000, 'a list read later than the one on screen: shown when it arrives (' + newer + ' ms), not at the next look');
        assert.ok(Array.isArray(held.pedidos) && !held.pedidos.some((o) => o.id === ID(46803)) && typeof held.xmax === 'number', 'the held answer is a whole list read before #803');
        assert.ok(shownOwn && stays, 'the older list arriving last is dropped: #803 stays on the till');
        // c) (integration review 2026-12-09) the same xmax: two reads either side of the commit of an EARLIER transaction
        //    carry the same xmax, the one before it with more transactions in progress (nxip; the two-connection case of
        //    tests/sql/concurrency-consultas.sh 6). The held answer, a whole list read before #805, is given the server's
        //    numbers of that case: the xmax of the list on screen and one more in progress. Dropped: #805 stays, and its
        //    chime rings once (an equal xmax alone let the older list come back: #805 gone for a look, two chimes)
        otherDevice(46804);   // a change, so that the held answer is a whole list
        let fetchedC, releaseC, heldC = null;
        const isFetchedC = new Promise((r) => { fetchedC = r; }), gateC = new Promise((r) => { releaseC = r; });
        holding = true;
        await till.route(RPC, async (route) => {
          if (!holding) return route.continue();
          const resp = await route.fetch();
          const body = await resp.text();
          const j = JSON.parse(body || '{}');
          if (!Array.isArray(j.pedidos)) return route.fulfill({ response: resp, body });   // «igual»: not this one
          holding = false; heldC = j; fetchedC();
          await gateC;
          return route.fulfill({ response: resp, body: JSON.stringify(heldC) });
        });
        await isFetchedC;
        await till.evaluate(() => { window.__chimes = []; const c = window.chime; window.chime = function (k) { window.__chimes.push(k); return c.apply(this, arguments); }; });
        otherDevice(46805);
        await till.evaluate(() => pollLive());   // its own look: #805 on screen, rung once
        const shownC = await onTill(till, 46805);
        const onScreen = await till.evaluate(() => ({ x: liveXmax, n: typeof liveNxip === 'undefined' ? null : liveNxip }));
        heldC.xmax = onScreen.x; heldC.nxip = (onScreen.n || 0) + 1;
        releaseC();
        await sleep(1500);
        const staysC = await onTill(till, 46805);
        await sleep(6000);   // the next look of the rhythm too
        const chimes = await till.evaluate(() => window.__chimes.slice());
        await till.unroute(RPC);
        save('10_out_of_order_same_xmax', { on_screen: onScreen, shown: shownC, stays: staysC, chimes });
        console.log('        10c ' + JSON.stringify({ onScreen, shownC, staysC, chimes }));
        assert.ok(!heldC.pedidos.some((o) => o.id === ID(46805)) && heldC.pedidos.some((o) => o.id === ID(46804)), 'the held answer is a whole list read before #805');
        assert.ok(shownC && staysC, 'the same xmax with more in progress: the older list is dropped, #805 stays on the till (shown ' + shownC + ', stays ' + staysC + ')');
        assert.ok(typeof onScreen.x === 'number' && typeof onScreen.n === 'number', 'the list on screen came with its xmax and nxip: ' + JSON.stringify(onScreen));
        assert.deepStrictEqual(chimes, ['new'], 'its chime rang once');
        assert.deepStrictEqual(till.errors, [], 'no page error');
      }
    },
    {
      name: '11 the same delay as the pages before version 5 (aa9837f), every request held 300 ms, their looks started at the same moment: another device\'s order and a cancellation at random moments',
      run: async ({ browser, setDelay }) => {
        const ANTES = 'aa9837f';   // the parent of version 5: tills and kitchen as they are today
        const ANTES_SHA = 'aa9837f79ce25bb178d5beafaa4c3a61c6326603';
        // that commit's whole site (pages and scripts), served by the stand-in's own site under /antes/ (gateway
        // OVERLAY): a page answered by page.route would count as a public address to Chromium, which then refuses its
        // requests to the local stand-in
        const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'canopy-antes-'));
        const archive = () => spawnSync('bash', ['-c', 'git -C "$1" archive "$2" website | tar -x -C "$3" && mv "$3/website" "$3/antes"', '_', ROOT, ANTES_SHA, dir], { encoding: 'utf8' });
        let tar = archive();
        if (tar.status !== 0 && spawnSync('git', ['-C', ROOT, 'rev-parse', '--is-shallow-repository'], { encoding: 'utf8' }).stdout.trim() === 'true') {
          // a shallow checkout without it (GitHub's CI clones one commit): that one commit fetched by its SHA, the way
          // tests/pantallas/no-tocar.sh fetches the published release (no ref, no tag, no FETCH_HEAD); no answer: not run
          const got = spawnSync('git', ['-C', ROOT, 'fetch', '-q', '--no-tags', '--no-write-fetch-head', '--depth=1', 'origin', ANTES_SHA], { encoding: 'utf8', timeout: 120000 });
          console.log('        11: ' + ANTES + (got.status === 0 ? ' fetched by its SHA (a shallow checkout)' : ' could not be fetched (' + String(got.stderr || got.error || '').trim().split('\n').pop() + ')'));
          if (got.status === 0) tar = archive();
        }
        if (tar.status !== 0) {
          fs.rmSync(dir, { recursive: true, force: true });
          // on GitHub (CI=true) a test that compared nothing fails: the guarantee it proves is never silently skipped there
          // (integration review 2026-12-09); on a computer without the history it says so and is counted as passed
          if (process.env.CI) throw new Error('11: ' + ANTES + ' could not be read or fetched in CI, so nothing was compared');
          console.log('        11 NOT RUN (counted as passed, nothing compared): ' + ANTES + ' is not in this checkout and could not be fetched; a clone with the history runs it');
          return;
        }
        gw.OVERLAY.dir = dir;
        try {
          seed();
          const old = async (file) => {
            const pg = await page(browser, { login: 'cafe', lang: 'en' });
            await goto(pg, '/antes/' + file);
            return pg;
          };
          const tillNew = await pos(browser, { lang: 'en' });
          const tillOld = await old('pos');
          const kNew = await page(browser, { login: 'cafe', lang: 'en' });
          await goto(kNew, '/kitchen');
          const kOld = await old('kitchen');
          await until(async () => (await onTill(tillNew, 11)) && (await onTill(tillOld, 11)), 20000, 'both tills show the orders');
          await until(async () => (await onKitchen(kNew, ID(46001))) && (await onKitchen(kOld, ID(46001))), 20000, 'both kitchens show the tickets');
          assert.strictEqual(await tillOld.evaluate(() => typeof liveSello), 'undefined', 'the till before version 5');
          // tickets to cancel later, on all four screens
          sql(`insert into orders (id, total_crc, payment_method, status, paid, source, station, pickup_number, needs_kitchen, accepted_at)
                 select ('d0000000-0000-4000-8000-0000000471' || lpad(g::text, 2, '0'))::uuid, 2000, 'card', 'preparing', false, 'front', 'Barra', 50 + g, true, now()
                   from generate_series(1, 6) g;
               insert into order_items (order_id, item_name, price_crc, qty)
                 select ('d0000000-0000-4000-8000-0000000471' || lpad(g::text, 2, '0'))::uuid, 'T Pan ' || g, 2000, 1 from generate_series(1, 6) g;`);
          await until(async () => { for (const p of [tillNew, tillOld]) if (!(await onTill(p, 56))) return false; for (const p of [kNew, kOld]) if (!(await onKitchen(p, ID(47106)))) return false; return true; }, 20000, 'the tickets to cancel');
          setDelay(300);
          await sleep(1500);
          // each trial: the four screens' looks started at the same moment, then a change at a random moment of the period
          const align = () => Promise.all([
            tillNew.evaluate(() => ritmoCaja.reinicio()),
            tillOld.evaluate(() => { clearInterval(liveTimer); liveTimer = setInterval(pollLive, 5000); }),
            kNew.evaluate(() => kRitmo.reinicio()),
            kOld.evaluate(() => { clearInterval(pollTimer); pollTimer = setInterval(poll, 4000); })
          ]);
          const res = { order: [], cancel: [] };
          for (let i = 1; i <= 8; i++) {
            await align();
            await sleep(100 + Math.random() * 4800);
            const n = 47000 + i, t0 = Date.now();
            otherDevice(n);
            const ms = await Promise.all([took(() => onTill(tillNew, n), t0, 20000), took(() => onTill(tillOld, n), t0, 20000),
                                          took(() => onKitchen(kNew, ID(n)), t0, 20000), took(() => onKitchen(kOld, ID(n)), t0, 20000)]);
            res.order.push(ms);
          }
          for (let i = 1; i <= 6; i++) {
            await align();
            await sleep(100 + Math.random() * 4800);
            const id = 'd0000000-0000-4000-8000-0000000471' + String(i).padStart(2, '0'), t0 = Date.now();
            sql(`update orders set status = 'cancelled' where id = '${id}'`);
            const ms = await Promise.all([took(async () => !(await onTill(tillNew, 50 + i)), t0, 20000), took(async () => !(await onTill(tillOld, 50 + i)), t0, 20000),
                                          took(async () => !(await onKitchen(kNew, id)), t0, 20000), took(async () => !(await onKitchen(kOld, id)), t0, 20000)]);
            res.cancel.push(ms);
          }
          setDelay(0);
          const col = (rows, j) => rows.map((r) => r[j]);
          const sum = {};
          for (const kind of ['order', 'cancel']) {
            sum[kind] = { till_v5: median(col(res[kind], 0)), till_before: median(col(res[kind], 1)), kitchen_v5: median(col(res[kind], 2)), kitchen_before: median(col(res[kind], 3)),
                          till_diff: median(res[kind].map((r) => r[0] - r[1])), kitchen_diff: median(res[kind].map((r) => r[2] - r[3])) };
          }
          save('11_paired_with_before', { trials: res, medians: sum });
          console.log('        11 ' + JSON.stringify(sum));
          for (const kind of ['order', 'cancel']) {
            assert.ok(sum[kind].till_diff <= 400 && sum[kind].kitchen_diff <= 400, kind + ': the same delay as before, trial by trial (median of the differences): ' + JSON.stringify(sum[kind]));
            for (const r of res[kind]) {
              assert.ok(r[0] <= 5000 + 4 * 300 + 1000, kind + ': the till within one look: ' + JSON.stringify(res[kind]));
              assert.ok(r[2] <= 4000 + 4 * 300 + 1000, kind + ': the kitchen within one look: ' + JSON.stringify(res[kind]));
            }
          }
          for (const p of [tillNew, tillOld, kNew, kOld]) assert.deepStrictEqual(p.errors, [], 'no page error');
        } finally { gw.OVERLAY.dir = null; fs.rmSync(dir, { recursive: true, force: true }); }
      }
    },
    {
      name: '12 version 5\'s own off switch (integration review 2026-12-09): the owner turns «Cajas y cocina: lectura de una llamada» off on Home; the tills and the kitchen, slowed down, are back to today\'s read and rhythm from their next look, with nothing reverted or republished and version 6 untouched; on again, they use the call again',
      run: async ({ browser, requests }) => {
        seed();
        cerrado();
        const bb = await bareBrowser();
        try {
          const till = await screen(bb, 'o-caja', '/pos', { login: 'cafe', lang: 'es' }, CALMA);
          const k = await screen(bb, 'o-cocina', '/kitchen', { login: 'cafe', lang: 'es' }, CALMA);
          await until(() => onTill(till, 11), 20000, 'the till shows the orders');
          await until(() => onKitchen(k, ID(46001)), 20000, 'the kitchen shows its tickets');
          await until(async () => (await espera(till)) === 60000 && (await espera(k)) === 60000, 40000, 'both slowed down (closed and quiet: 60 s)');
          // the owner, on Home with the phone code: the setting's row in Spanish, «on» as it ships; «off» chosen
          const own = await page(browser, { login: 'owner', aal: 'aal2', lang: 'es' });
          await goto(own, '/home');
          await own.waitForSelector('#setCard:not([hidden])', { timeout: 15000 });
          const row = own.locator('#setList .setrow', { hasText: 'Cajas y cocina: lectura de una llamada (versión 5)' });
          await until(async () => (await row.count()) === 1, 10000, 'the switch is on Home');
          const opts = await row.locator('select').evaluate((sel) => [sel.value].concat([...sel.options].map((o) => o.value + '=' + o.textContent)));
          assert.deepStrictEqual(opts, ['on', 'on=Encendida (versión 5: una llamada por mirada)', 'off=Apagada: como antes de la versión 5 (la lectura de hoy, cada 5 s y 4 s)'],
                                 'on as it ships, its two choices in Spanish');
          const answer = own.waitForResponse((r) => /rpc\/setting_set/.test(r.url()), { timeout: 8000 });
          await row.locator('select').selectOption('off');
          assert.strictEqual((await (await answer).json()).ok, true, 'saved by setting_set');
          const t = Date.now();
          const back = await Promise.all([took(async () => (await espera(till)) === 5000, t, 75000), took(async () => (await espera(k)) === 4000, t, 75000)]);
          // an order from another device: on both screens within one look of the normal rhythm, read as before
          const t1 = Date.now();
          otherDevice(46951);
          const [a, b] = await Promise.all([took(() => onTill(till, 46951), t1, 15000), took(() => onKitchen(k, ID(46951)), t1, 15000)]);
          const t0 = Date.now();
          await sleep(20000);
          const res = count(requests(), ['o-caja', 'o-cocina'], t0, 20000);
          const st = { caja: await estado(till), cocina: await estado(k) };
          save('13_off_switch', { back_ms: back, order_ms: [a, b], window_20s: res, estado: st });
          console.log('        12 ' + JSON.stringify({ back_ms: back, order_ms: [a, b], looks: [res['o-caja'].looks, res['o-cocina'].looks] }));
          assert.ok(back[0] <= 62000 && back[1] <= 62000, 'back to every 5 s and 4 s from the next look: ' + back.join(', ') + ' ms');
          assert.ok(a <= 7000 && b <= 6000, 'another device\'s order within one look: ' + a + ', ' + b + ' ms');
          assert.deepStrictEqual([st.caja.servidor, st.caja.espera, st.cocina.servidor, st.cocina.espera], [false, 5000, false, 4000], 'today\'s rhythm: ' + JSON.stringify(st));
          for (const n of ['o-caja', 'o-cocina']) {
            assert.ok(!Object.keys(res[n].paths).some((p) => /en_vivo/.test(p)), n + ': today\'s read only, the call left alone: ' + JSON.stringify(res[n].paths));
            assert.ok(res[n].looks >= 3, n + ': a look every few seconds: ' + res[n].looks);
          }
          // nothing reverted, nothing of version 6 touched
          assert.strictEqual(sql(`select string_agg(version::text, ',' order by version) from canopy.migrations where version between 45 and 46`), '45,46', '0045 and 0046 still applied');
          assert.strictEqual(sql(`select count(*) from pg_proc where proname in ('caja_en_vivo', 'cocina_en_vivo', 'reloj_marcar', 'reloj_guardadas_revisar')`), '4', 'their functions still there');
          assert.strictEqual(sql(`select public.setting('clock_offline')::text || ' ' || public.setting('consultas_en_vivo')::text`), '"off" "off"', 'version 6\'s switch as it was');
          // on again: the screens use the call again once their 10 minutes are over (here: at once, the 10 minutes skipped)
          await row.locator('select').selectOption('on');
          await until(() => sql(`select public.setting('consultas_en_vivo')::text`) === '"on"', 8000, 'on again');
          await till.evaluate(() => { liveRpcOff = 0; });
          await k.evaluate(() => { kRpcOff = 0; });
          const n0 = requests().length;
          await until(() => asked(requests, n0, 'o-caja', 'caja_en_vivo') && asked(requests, n0, 'o-cocina', 'cocina_en_vivo'), 15000, 'both ask the call again');
          await until(async () => (await estado(till)).servidor === true && (await estado(k)).servidor === true, 15000, 'answered by the call again');
          assert.deepStrictEqual([till.errors, k.errors, own.errors], [[], [], []], 'no page error');
        } finally { await bb.close(); }
      }
    }
  ]
};
