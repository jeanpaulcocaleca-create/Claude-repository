/* Canopy OS browser tests · version 7 «Sitio público separado» (docs/ACTIVACION-SITIO-PUBLICO.md): the publisher
   (ops/publicador/publicar.py) run against the stand-in, its separate place served by the stand-in (gateway PUBLICADO, on
   the site's port + 2000, with GitHub Pages' headers), and a public page opened with that place set in config.js
   (window.HG_PUBLICO_PRUEBA, honoured only in the local environment), with every request it makes kept and classified. */
'use strict';
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFile, spawnSync } = require('child_process');
const gw = require('./gateway');
const F = require('./fotos-prueba');
const { page, goto, sql, ROOT } = require('./lib');

const SITE_PORT = Number(process.env.E2E_SITE_PORT || 8090);
const SITE = 'http://127.0.0.1:' + SITE_PORT;
const API = 'http://127.0.0.1:' + (SITE_PORT + 1000);
const LUGAR = 'http://127.0.0.1:' + (SITE_PORT + 2000);
const KEY = /local:[\s\S]*?key: '([^']+)'/.exec(fs.readFileSync(path.join(ROOT, 'website/config.js'), 'utf8'))[1];
const SCRIPT = path.join(ROOT, 'ops/publicador/publicar.py');
const TABLAS = /\/rest\/v1\/(menu_categories|menu_items|board_settings|board_group_slides|app_settings|chat_questions)\b/;

/* a new, empty separate place (a folder), served by the stand-in from now on */
function nuevoLugar() {
  const d = fs.mkdtempSync(path.join(os.tmpdir(), 'canopy-publico-')), s = path.join(d, 'publico');
  fs.mkdirSync(s);
  gw.PUBLICADO.dir = s; gw.PUBLICADO.falla = null; gw.PUBLICADO.SEEN.length = 0;
  return s;
}
function cerrarLugar() { gw.PUBLICADO.dir = null; gw.PUBLICADO.falla = null; gw.PUBLICADO.SEEN.length = 0; }
/* the publisher, as the scheduled workflow runs it (asynchronously: the stand-in answers from this same process) */
function publicar(salida, extra) {
  const args = [SCRIPT, '--supabase', API, '--clave', KEY, '--salida', salida].concat(extra || []);
  return new Promise((ok) => execFile('python3', args, { encoding: 'utf8' }, (e, out, err) => ok({ code: e ? e.code : 0, out: out + err })));
}
const manifiesto = (s) => JSON.parse(fs.readFileSync(path.join(s, 'manifiesto.json'), 'utf8'));
/* the contract (supabase/contrato/0048_sitio_contrato.sql) applied to this test's database, as the owner pastes it */
function contrato() {
  const r = spawnSync('psql', ['-X', '-q', '-v', 'ON_ERROR_STOP=1', '--single-transaction', '-d', process.env.CANOPY_E2E_DB,
                               '-f', path.join(ROOT, 'supabase/contrato/0048_sitio_contrato.sql')], { encoding: 'utf8' });
  if (r.status !== 0) throw new Error('the contract did not apply: ' + r.stderr);
}

/* the TVs of the tests: Screen A (menu-1, a slide intercalated), Screen B (promos-1: a brand slide and a product) */
function pantallas() {
  sql(`insert into screens (id, kind, name, slide_seconds) values ('promos-1', 'promos', 'Promociones', 6)
         on conflict (id) do update set kind = 'promos', slide_seconds = 6, active = true;
       insert into screens (id, kind, name) values ('menu-1', 'menu', 'Menú')
         on conflict (id) do update set kind = 'menu', active = true;
       insert into screen_slides (kind, title_es, title_en, starts_at, ends_at, sort, status)
         values ('marca', 'El jardín', 'The garden', now() - interval '1 hour', now() + interval '1 day', 1, 'activa');
       insert into screen_slides (kind, menu_item_id, starts_at, ends_at, sort, status)
         select 'producto', id, now() - interval '1 hour', now() + interval '1 day', 2, 'activa' from menu_items where name = 'Latte'`);
}

/* a public page on its own device, with the place set (opts.lugar !== false) or empty (opts.lugar === false); every request
   it makes is kept: pg.pedidos = [{url, metodo, que, datos}] where que is 'tabla:<name>', 'rpc:<name>', 'lugar:<path>' or
   'otro', and datos the body of a POST (the room page's question) */
async function visita(browser, ruta, opts) {
  opts = opts || {};
  const pg = await page(browser, { lang: opts.lang || 'es', viewport: opts.viewport || { width: 390, height: 844 }, station: null, storage: opts.storage });
  pg.pedidos = [];
  pg.on('request', (r) => {
    const u = r.url(), m = TABLAS.exec(u), f = /\/rest\/v1\/rpc\/(\w+)/.exec(u);
    pg.pedidos.push({ url: u, metodo: r.method(), que: m ? 'tabla:' + m[1] : f ? 'rpc:' + f[1] : u.startsWith(LUGAR) ? 'lugar:' + new URL(u).pathname : 'otro',
                      datos: r.method() === 'POST' ? r.postData() || '' : '' });
  });
  if (opts.lugar !== false) await pg.addInitScript((b) => { window.HG_PUBLICO_PRUEBA = b; }, opts.base || LUGAR);
  if (opts.test) await pg.addInitScript((t) => { window.PANTALLA_TEST = t; }, opts.test);
  if (opts.antes) await opts.antes(pg);
  await goto(pg, ruta);
  return pg;
}
const tablas = (pg) => pg.pedidos.filter((p) => p.que.startsWith('tabla:') && p.metodo === 'GET').map((p) => p.que);
const funciones = (pg) => [...new Set(pg.pedidos.filter((p) => p.que.startsWith('rpc:')).map((p) => p.que.slice(4)))].sort();
const delLugar = (pg) => pg.pedidos.filter((p) => p.que.startsWith('lugar:')).map((p) => p.que.slice(6));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
/* a URL of the stand-in's database, read as a visitor (the public key) */
async function comoVisitante(ruta, init) {
  const r = await fetch(API + ruta, Object.assign({ headers: Object.assign({ apikey: KEY, Authorization: 'Bearer ' + KEY }, (init || {}).headers || {}) },
                                                  init ? { method: init.method, body: init.body } : {}));
  let body = null; try { body = await r.json(); } catch (e) {}
  return { status: r.status, body };
}
/* the pages before this version (the cached copy a TV or a phone may still run): website/ as it was in b2165f8, the
   commit version 7 was built on (its six public pages are those of the commit before sitio.js was added, byte for byte);
   a folder to lay over website/ (OVERLAY). A shallow checkout without that commit (GitHub's CI clones one commit, where
   «the commit before the one that added sitio.js» does not exist) fetches that one commit by its SHA, as spec 460's
   test 11 does (no ref, no tag, no FETCH_HEAD written); when it still cannot be read the test fails and says why */
const ANTES_V7 = 'b2165f889a5f4768cf9a6e58fc319bcbd9e018d6';
function paginasViejas(nombres) {
  const git = (args, o) => spawnSync('git', ['-C', ROOT].concat(args), Object.assign({ encoding: 'utf8' }, o || {}));
  const hay = () => git(['cat-file', '-e', ANTES_V7 + '^{commit}']).status === 0;
  if (!hay() && git(['rev-parse', '--is-shallow-repository']).stdout.trim() === 'true') {
    git(['fetch', '-q', '--no-tags', '--no-write-fetch-head', '--depth=1', 'origin', ANTES_V7], { timeout: 120000 });
  }
  if (!hay()) throw new Error('the pages before version 7 (' + ANTES_V7.slice(0, 7) + ') are not in this checkout and could not be fetched');
  const ref = ANTES_V7;
  const d = fs.mkdtempSync(path.join(os.tmpdir(), 'canopy-viejas-'));
  for (const n of nombres) {
    const r = spawnSync('git', ['-C', ROOT, 'show', ref + ':website/' + n], { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
    if (r.status !== 0) throw new Error('git show ' + n + ': ' + r.stderr);
    if (/sitio\.js/.test(r.stdout)) throw new Error(n + ' at ' + ref + ' already reads the published place');
    fs.writeFileSync(path.join(d, n), r.stdout);
  }
  return d;
}

module.exports = { SITE, API, LUGAR, KEY, nuevoLugar, cerrarLugar, publicar, manifiesto, contrato, pantallas, visita, tablas, funciones, delLugar,
                   sleep, comoVisitante, paginasViejas, F };
