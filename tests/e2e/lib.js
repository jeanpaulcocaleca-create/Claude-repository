/* Canopy OS browser tests · helpers shared by the specs. */
'use strict';
const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');
const gw = require('./gateway');

const ROOT = path.resolve(__dirname, '../..');
const SITE = 'http://127.0.0.1:' + (process.env.E2E_SITE_PORT || 8090);
const API = 'http://127.0.0.1:' + (Number(process.env.E2E_SITE_PORT || 8090) + 1000);   // the local stand-in's API (gateway.js)
const SBJS = fs.readFileSync(require.resolve('@supabase/supabase-js/dist/umd/supabase.js'), 'utf8');
const STORAGE_KEY = 'sb-127-auth-token';   // supabase-js storage key for the local API (host 127.0.0.1)
const STAFF = {
  ana: 'a1000000-0000-4000-8000-000000000001', luis: 'a1000000-0000-4000-8000-000000000002',
  marta: 'a1000000-0000-4000-8000-000000000003', dueno: 'a1000000-0000-4000-8000-000000000004'
};
const PINS = { ana: '4826', luis: '5284', marta: '6173', dueno: '7391' };
const LOGINS = { cafe: 'cafe@test.local', owner: 'owner@test.local', accountant: 'contador@test.local' };

function sql(q, db) {
  const r = spawnSync('psql', ['-X', '-At', '-v', 'ON_ERROR_STOP=1', '-d', db || process.env.CANOPY_E2E_DB, '-c', q], { encoding: 'utf8' });
  if (r.status !== 0) throw new Error('SQL failed: ' + r.stderr + '\n' + q);
  return r.stdout.trim();
}
function sqlJson(q, db) { const out = sql(q, db); return out ? JSON.parse(out) : null; }

/* a page on its own "device" (browser context) with the chosen login already signed in */
async function page(browser, opts) {
  opts = opts || {};
  const ctx = opts.context || await browser.newContext({ viewport: opts.viewport || { width: 1280, height: 860 },
                                                         locale: opts.lang === 'en' ? 'en-US' : 'es-CR', timezoneId: 'America/Costa_Rica' });
  const pg = await ctx.newPage();
  pg.errors = [];
  pg.supabaseHits = 0;
  pg.on('pageerror', (e) => pg.errors.push(e.message));
  pg.on('dialog', async (d) => { if (pg.onDialog) await pg.onDialog(d); else await d.accept(); });
  // the page's requests to the API still on their way (holdReads waits until there are none)
  pg.apiInflight = 0;
  const api = (r) => r.url().startsWith(API + '/rest/v1/');
  pg.on('request', (r) => { if (api(r)) pg.apiInflight++; });
  pg.on('requestfinished', (r) => { if (api(r)) pg.apiInflight--; });
  pg.on('requestfailed', (r) => { if (api(r)) pg.apiInflight--; });
  // page.css scrolls smoothly; a button inside a wide table never settles for Playwright's stability check while the
  // table scrolls it into view (a known Playwright gotcha), so the tests scroll instantly
  await pg.addInitScript(() => { document.addEventListener('DOMContentLoaded', () => { document.documentElement.style.scrollBehavior = 'auto'; }); });
  await pg.route(/fonts\.(googleapis|gstatic)\.com/, (r) => r.abort());
  await pg.route(/cdn\.jsdelivr\.net\/npm\/@supabase\/supabase-js/, (r) => r.fulfill({ contentType: 'application/javascript', body: SBJS }));
  // the real Supabase must never be reached from a test
  await pg.route(/\.supabase\.co\//, (r) => { pg.supabaseHits++; return r.abort(); });
  await pg.route(/cloudfront\.net|unsplash|higgsfield/, (r) => r.abort());
  const sess = opts.login ? gw.sessionFor(LOGINS[opts.login] || opts.login, opts.aal) : null;
  await pg.addInitScript(([key, s, station, lang, extra]) => {
    try {
      if (s && !sessionStorage.getItem('__seeded')) { localStorage.setItem(key, JSON.stringify(s)); sessionStorage.setItem('__seeded', '1'); }
      if (station && !localStorage.getItem('hg-pos-station')) localStorage.setItem('hg-pos-station', JSON.stringify(station));
      if (lang) localStorage.setItem('hg_lang', lang);
      Object.keys(extra || {}).forEach((k) => localStorage.setItem(k, extra[k]));
    } catch (e) {}
    window.print = function () {
      window.__printed = (window.__printed || 0) + 1;
      const r = document.getElementById('receipt'); window.__printedHTML = r ? r.innerHTML : document.body.innerHTML;
    };
  }, [STORAGE_KEY, sess, opts.station === undefined ? { name: 'Caja', main: true } : opts.station, opts.lang || 'es', opts.storage || {}]);
  return pg;
}

/* a page with NO routing at all, in a browser of its own (version 1, D-071). Playwright answers every CORS preflight itself
   on a page that has any route, so a refusal the stand-in gives (a 402 and its preflight) never reaches a routed page as
   it reaches the café's tablets. Here nothing is routed: every outside host resolves to nowhere instead (the real
   Supabase and the live site can never be reached). bareBrowser() / bareProfile(): close them in the test (finally). */
const NOWHERE = '--host-resolver-rules=' + ['fonts.googleapis.com', 'fonts.gstatic.com', '*.supabase.co', 'supabase.co', 'hanginggardencafe.com',
  '*.hanginggardencafe.com', 'cdn.jsdelivr.net', '*.cloudfront.net', 'images.unsplash.com', '*.higgsfield.ai'].map((h) => 'MAP ' + h + ' ~NOTFOUND').join(', ');
function chromium() { try { return require('playwright').chromium; } catch (e) { return require('/opt/node22/lib/node_modules/playwright').chromium; } }
const BARE_CTX = { viewport: { width: 1280, height: 860 }, locale: 'es-CR', timezoneId: 'America/Costa_Rica' };
function bareLaunch() { return Object.assign({ args: [NOWHERE] }, process.env.PW_CHROMIUM ? { executablePath: process.env.PW_CHROMIUM } : {}); }
async function bareBrowser() {
  const b = await chromium().launch(bareLaunch());
  return { browser: b, context: (o) => b.newContext(Object.assign({}, BARE_CTX, o || {})), close: () => b.close().catch(() => {}) };
}
/* a browser that keeps its profile on disk (a till's browser closed and started again), also without routing */
function bareProfile() {
  const dir = fs.mkdtempSync(path.join(require('os').tmpdir(), 'canopy-bare-'));
  return { dir, open: (o) => chromium().launchPersistentContext(dir, Object.assign(bareLaunch(), BARE_CTX, o || {})),
           remove: () => { try { fs.rmSync(dir, { recursive: true, force: true }); } catch (e) {} } };
}
/* like page(), without any route: opts.login signs in (once per tab: a reload keeps what the page made of it), opts.sess
   a session object (null: none), opts.lang, opts.station, opts.storage */
async function barePage(ctx, opts) {
  opts = opts || {};
  const pg = await ctx.newPage();
  pg.errors = []; pg.alerts = [];
  pg.on('pageerror', (e) => pg.errors.push(e.message));
  pg.on('dialog', async (d) => { pg.alerts.push(d.message()); if (pg.onDialog) await pg.onDialog(d); else await d.accept(); });
  const sess = opts.sess !== undefined ? opts.sess : opts.login ? gw.sessionFor(LOGINS[opts.login] || opts.login, opts.aal) : null;
  await pg.addInitScript(([key, s, station, lang, extra, tag]) => {
    try {
      if (s && !sessionStorage.getItem(tag)) { localStorage.setItem(key, JSON.stringify(s)); sessionStorage.setItem(tag, '1'); }
      if (station && !localStorage.getItem('hg-pos-station')) localStorage.setItem('hg-pos-station', JSON.stringify(station));
      if (lang) localStorage.setItem('hg_lang', lang);
      Object.keys(extra || {}).forEach((k) => localStorage.setItem(k, extra[k]));
    } catch (e) {}
    window.print = function () {
      window.__printed = (window.__printed || 0) + 1;
      const r = document.getElementById('receipt'); window.__printedHTML = r ? r.innerHTML : document.body.innerHTML;
    };
  }, [STORAGE_KEY, sess, opts.station === undefined ? { name: 'Caja', main: true } : opts.station, opts.lang === undefined ? 'es' : opts.lang,
      opts.storage || {}, '__bare' + Math.random().toString(36).slice(2)]);
  return pg;
}

async function goto(pg, p) {
  await pg.goto(SITE + p, { waitUntil: 'domcontentloaded' });
}

/* waits until fn() (evaluated in Node) is truthy */
async function until(fn, ms, what) {
  const end = Date.now() + (ms || 8000);
  let last;
  while (Date.now() < end) {
    try { last = await fn(); if (last) return last; } catch (e) { last = e; }
    await new Promise((r) => setTimeout(r, 120));
  }
  throw new Error('timed out waiting for ' + (what || 'condition') + (last instanceof Error ? ': ' + last.message : ''));
}

/* holdReads(pg): a page made by page() reads nothing new for a while. The till looks every 5 s and the kitchen every 4 s
   on HG_CONSULTAS's rhythm (login.js, version 5), which clearing the pages' own timers (liveTimer, pollTimer: an older
   login.js's) does not stop, and a page also looks after some of its own steps (a bill discount, as its window closes).
   A look that lands between «another device changes the server» and «this page taps» shows the page that change, and the
   page rightly takes another path than the one the test is about. Once none of the page's requests to the API has been in
   flight for a moment, its look (rpc/caja_en_vivo on a till, rpc/cocina_en_vivo in the kitchen) and EVERY read it makes
   of orders (GET or HEAD: the look's own fallback, a bill's reads, the open orders, the day's totals or any other) wait
   until the function returned is called; its writes go through. What another device does meanwhile reaches the page
   only then. Whatever the page awaits on a held read waits as well: the function's .held lists the reads still held,
   .sent the database functions the page called since the hold (sentWhileHeld) */
async function holdReads(pg) {
  let open, on = false;
  const gate = new Promise((r) => { open = r; });
  const held = [], sent = [];
  const reqs = [];   // the held requests themselves, in held's order
  const drop = (q) => { const i = reqs.indexOf(q); if (i >= 0) { reqs.splice(i, 1); held.splice(i, 1); } };
  const re = new RegExp('^' + API.replace(/\./g, '\\.') + '/rest/v1/(orders\\?|rpc/(caja|cocina)_en_vivo(\\?|$))');
  const h = async (r) => {
    const q = r.request();
    if (!on || !(/_en_vivo/.test(q.url()) ? q.method() === 'POST' : ['GET', 'HEAD'].includes(q.method()))) return r.fallback();
    reqs.push(q); held.push(q.url().slice(API.length + 9));
    await gate;
    drop(q);
    return r.fallback().catch(() => {});   // the page may have given the request up meanwhile
  };
  const rec = (q) => { const m = q.url().match(/\/rest\/v1\/rpc\/([a-z_0-9]+)/); if (m) sent.push(m[1]); };
  // a held read the page gives up (login.js aborts a REST request after 30 s) is no longer held: .held counts only reads
  // still on their way, so a test that leaves them out of its in-flight count does not leave out a request that is over
  const gone = (q) => drop(q);
  await pg.route(re, h);
  let calm = 0;
  await until(() => { calm = pg.apiInflight === 0 ? calm + 1 : 0; return calm >= 3; }, 10000, 'no request of the page in flight');
  on = true; pg.on('request', rec); pg.on('requestfailed', gone);
  const release = async () => { open(); pg.off('request', rec); pg.off('requestfailed', gone); await pg.unroute(re, h); };
  release.held = held; release.sent = sent;
  return release;
}
/* the page calls the database function fn within 10 s (n: its n-th call of fn since holdReads, the first by default); if
   not, the failure names the reads still held, one of which the page may be waiting for, rather than a bare timeout further
   on */
const sentWhileHeld = (letReads, fn, n) => until(() => {
  const got = letReads.sent.filter((f) => f === fn).length;
  if (got >= (n || 1)) return true;
  const show = (u) => { try { return decodeURIComponent(u).slice(0, 100); } catch (e) { return u.slice(0, 100); } };
  throw new Error((got ? got + ' sent' : 'nothing sent') + '; reads held: ' + (letReads.held.map(show).join(' · ') || 'none'));
}, 10000, 'the page to send ' + fn + (n > 1 ? ' (its call ' + n + ' since the hold)' : ''));

/* before a test goes offline: the page's own requests answered. The POS checks the sign-in, its settings, the register
   and the people two or three times as it opens (once at load, once per sign-in event). A check the test cuts off by
   going offline first is a check without internet to the page, which does what it does offline: the Today window opens
   by itself (the register looks unopened), the people are not saved for offline use yet, or a late answer brings back
   a window the test has just closed (each seen with every answer delayed 0-400 ms, as on a slow machine; D-054, ported
   from PR #4's test-only part: GitHub's runner hit the Today window in 020 on 2026-11-02, D-064). */
async function settle(pg) {
  await pg.waitForLoadState('networkidle');
}

/* the day's register already opened (most POS tests start mid-day) */
function openRegister(floatCrc) {
  sql(`insert into public.register_days (business_date, opened_by, opened_by_name, float_crc)
       values (public.cr_today(), '${STAFF.ana}', 'Ana', ${floatCrc || 50000}) on conflict (business_date) do nothing`);
}

/* the POS with the menu loaded and the register open */
async function pos(browser, opts) {
  opts = Object.assign({ login: 'cafe', lang: 'en' }, opts || {});
  if (opts.register !== false) openRegister();
  const pg = await page(browser, opts);
  await goto(pg, '/pos');
  await pg.waitForSelector('.pbtn', { timeout: 15000 });
  return pg;
}

/* this page's sign-in registered as a till for discounts (migration 0038), the way a manager does it in Reloj de marcas ›
   Bitácora: the owner areas opened with a manager's PIN on this same sign-in (access_unlock), descuento_caja_registrar,
   and the device key kept as the POS keeps it (localStorage 'hg-disc-till', {login, key}). The owner areas are closed
   again at once (access_lock ends every unlock of this sign-in), so the page holds no unlock. Call it after the page has
   loaded (it reads the page's own session). Every spec that gives a discount registers its till first. */
async function registerTill(pg, opts) {
  opts = opts || {};
  const by = opts.by || 'ana';
  const read = () => pg.evaluate((k) => { try { return JSON.parse(localStorage.getItem(k) || 'null'); } catch (e) { return null; } }, STORAGE_KEY);
  await until(async () => { const s = await read(); return !!(s && s.access_token); }, 10000, 'the page signed in');
  const sess = await read();
  const api = 'http://127.0.0.1:' + (Number(process.env.E2E_SITE_PORT || 8090) + 1000) + '/rest/v1/rpc/';
  const call = async (name, args, unlock) => {
    const headers = { 'Content-Type': 'application/json', Authorization: 'Bearer ' + sess.access_token };
    if (unlock) headers['x-hg-unlock'] = unlock;
    const r = await fetch(api + name, { method: 'POST', headers, body: JSON.stringify(args || {}) });
    const t = await r.text();
    if (!r.ok) throw new Error(name + ' ' + r.status + ' ' + t);
    return t ? JSON.parse(t) : null;
  };
  const u = await call('access_unlock', { p_staff_id: STAFF[by], p_pin: PINS[by] });
  if (!u || !u.ok) throw new Error('access_unlock for the till: ' + JSON.stringify(u));
  let reg;
  try { reg = await call('descuento_caja_registrar', { p_station: opts.station || 'Caja' }, u.token); }
  finally { await call('access_lock', {}, u.token).catch(() => {}); }
  if (!reg || !reg.ok) throw new Error('descuento_caja_registrar: ' + JSON.stringify(reg));
  if (reg.key) await pg.evaluate((v) => localStorage.setItem('hg-disc-till', JSON.stringify(v)), { login: sess.user && sess.user.id, key: reg.key });
  return reg;
}

/* the tour guide courtesy switched on, as the test superuser (it ships off: owner's adjustment 4, A-13): the compliance
   confirmation its guard asks for, then the setting */
function guiaOn() {
  sql(`insert into public.compliance_confirmations (key, confirmed_by, reference) values ('courtesy_iva_confirmed', 'test', 'test') on conflict (key) do nothing;
       insert into public.settings (key, value) values ('pos_discount_guia', '"on"') on conflict (key) do update set value = excluded.value`);
}

/* a cash payment opens the cash window (migration 0010): pay the exact amount */
async function cashExact(pg) {
  await pg.waitForSelector('#cashModal:not([hidden])', { timeout: 5000 });
  await pg.click('#cashExact');
}

module.exports = { page, barePage, bareBrowser, bareProfile, goto, until, holdReads, sentWhileHeld, settle, sql, sqlJson, openRegister, pos, cashExact, registerTill, guiaOn, SITE, STAFF, PINS, LOGINS, ROOT };
