/* Version 3 «Fotos públicas fuera de la cuota de las cajas» (docs/ACTIVACION-FOTOS.md): at publish time
   tools/fotos/copiar-fotos.py (pages.yml) copies every public photo into the site with its list (fotos/manifest.json and
   fotos-lista.js); the QR menu, the home page, the room page, the old TV board and both TV pages show a listed photo only
   from the site (zero requests to Supabase), and a listed copy that fails shows no photo (never Supabase); a photo newer
   than the last publish still comes from Supabase, its thumbnail first; the TVs download each photo once over a long run,
   also without an HTTP cache (C4), and a photo slower than a TV's own limit is shown when it arrives, never cut (C8);
   during an outage the script keeps the copies already published and never writes an empty list; the Menu Manager says
   how many photos wait for the next publish. Here the published copy is a folder laid over
   website/ by the stand-in (gateway OVERLAY), as GitHub Pages would serve it. With version 1's offline worker (sw.js) on
   a till, a publish that changes only the photo list (a new build, from pages.yml's own stamping step) reaches the TVs
   and the public pages from the site, never through the worker, and the till still starts with no internet (C9). */
'use strict';
const assert = require('assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const http = require('http');
const crypto = require('crypto');
const net = require('net');
const { execFile, spawnSync } = require('child_process');
const { page, goto, until, settle, sql, openRegister, bareProfile, ROOT } = require('../lib');
const gw = require('../gateway');
const F = require('../fotos-prueba');

const SCRIPT = path.join(ROOT, 'tools/fotos/copiar-fotos.py');
const KEY = /local:[\s\S]*?key: '([^']+)'/.exec(fs.readFileSync(path.join(ROOT, 'website/config.js'), 'utf8'))[1];
const SITE = 'http://127.0.0.1:' + (process.env.E2E_SITE_PORT || 8090);
const LOGO = 'https://cdn.prueba.invalid/marca/logo.png';   /* a host that never resolves (RFC 2606): never fetched */
const id = (name) => sql(`select id from menu_items where name = '${name}'`);

/* the script as pages.yml runs it, against the stand-in (asynchronously: the stand-in answers from this same process) */
function copiar(sitio, extra) {
  const md = path.join(sitio, '..', 'ASSETS.md');
  fs.writeFileSync(md, '| Deploy path | Source URL |\n|---|---|\n| assets/logo.png (the logo) | ' + LOGO + ' |\n');
  const args = [SCRIPT, '--sitio', sitio, '--supabase', F.API, '--clave', KEY, '--assets-md', md, '--version', 'v2026.12.08-1',
                '--resumen', path.join(sitio, '..', 'resumen.md')].concat(extra || []);
  return new Promise((ok) => execFile('python3', args, { encoding: 'utf8' }, (e, out, err) => ok({ code: e ? e.code : 0, out: out + err,
    resumen: fs.existsSync(path.join(sitio, '..', 'resumen.md')) ? fs.readFileSync(path.join(sitio, '..', 'resumen.md'), 'utf8') : '' })));
}
const NULA = fs.readFileSync(path.join(ROOT, 'website/fotos-lista.js'), 'utf8');   /* the repository's list: null */
function nuevoSitio(sinLogo) {
  const d = fs.mkdtempSync(path.join(os.tmpdir(), 'canopy-fotos-')), s = path.join(d, 'sitio');
  fs.mkdirSync(path.join(s, 'assets'), { recursive: true });
  if (!sinLogo) fs.writeFileSync(path.join(s, 'assets', 'logo.png'), Buffer.from('logo de la marca'));
  fs.writeFileSync(path.join(s, 'fotos-lista.js'), NULA);   /* as the checkout has it */
  return s;
}
const lista = (s) => JSON.parse(fs.readFileSync(path.join(s, 'fotos', 'manifest.json'), 'utf8'));
/* pages.yml's own step «Stamp the release version», run as the publish runs it after copiar-fotos.py: on the site's pages
   and the publish's photo list (the folder `sitio`, laid over website/ by the stand-in), with the commit's SHA. It writes
   version.json, the build into every page and ?v=<build> on their own scripts; returns the build */
function sellar(sitio, commit) {
  const yml = fs.readFileSync(path.join(ROOT, '.github/workflows/pages.yml'), 'utf8');
  const m = /- name: Stamp the release version\n[\s\S]*?\n( +)run: \|\n([\s\S]*?)\n +- name: /.exec(yml);
  assert.ok(m, 'pages.yml has its stamping step');
  const lines = m[2].split('\n'), cut = Math.min(...lines.filter((l) => l.trim()).map((l) => l.match(/^ */)[0].length));
  for (const f of fs.readdirSync(path.join(ROOT, 'website')).filter((x) => x.endsWith('.html'))) fs.copyFileSync(path.join(ROOT, 'website', f), path.join(sitio, f));
  const t = fs.mkdtempSync(path.join(os.tmpdir(), 'canopy-sello-'));
  fs.symlinkSync(sitio, path.join(t, 'website'));
  const r = spawnSync('bash', ['--noprofile', '--norc', '-eo', 'pipefail', '-c', lines.map((l) => l.slice(cut)).join('\n')],
    { cwd: t, encoding: 'utf8', env: Object.assign({}, process.env, { GITHUB_SHA: commit, REF_NAME: 'v2026.12.09-1' }) });
  fs.rmSync(t, { recursive: true, force: true });
  assert.strictEqual(r.status, 0, 'the stamping step: ' + r.stdout + r.stderr);
  return JSON.parse(fs.readFileSync(path.join(sitio, 'version.json'), 'utf8')).build;
}

/* the café's photos as the publish finds them: reduced ones (large + thumbnail), an older original, a photo on another
   host, a slide photo of Pantallas, a composition with its fallback; every file with its own bytes */
async function preparar(browser) {
  F.limpiarStore();
  const pg0 = await page(browser, { lang: 'en' }); await goto(pg0, '/robots.txt');
  const base = await F.dibujar(pg0, { w: 120, h: 90, ruido: 0.3 });
  await pg0.context().close();
  let n = 0;
  const foto = (name, size) => { F.guardar(name, F.rellenar(base, (size || 20000) + n++), 'image/jpeg', 31536000); return F.PUB + name; };
  const P = {};
  for (const k of ['Latte', 'Cappuccino', 'Mocha', 'Espresso', 'Carrot Cake']) {
    const g = `${id(k)}-1765000000000-1600x1200`;
    P[k] = foto(g + '.g.jpg', 90000); foto(g + '.t.jpg', 15000);
    sql(`update menu_items set photo_url = '${P[k]}', available = true, featured = true where name = '${k}'`);
  }
  P.Tea = foto(id('Tea') + '-1761700000000.jpg', 60000);   /* an original from before version 2: no thumbnail */
  sql(`update menu_items set photo_url = '${P.Tea}', available = true where name = 'Tea'`);
  P.otro = 'https://fotos.prueba.invalid/tres-leches.jpg';
  sql(`update menu_items set photo_url = '${P.otro}', available = true where name = 'Tres Leches'`);
  P.slide = foto('pantallas/5e0e0000-0000-4000-8000-000000000445.jpg', 70000);
  P.respaldo = foto('pantallas/5e0e0000-0000-4000-8000-000000000446.jpg', 70000);
  P.entrada = foto('pantallas/5e0e0000-0000-4000-8000-000000000447.jpg', 70000);
  sql(`update board_settings set mode = 'promo', slide_seconds = 3, menu_seconds = 5 where id = 1;
       insert into screens (id, kind, name, slide_seconds) values ('promos-1', 'promos', 'Promociones', 6)
         on conflict (id) do update set kind = 'promos', slide_seconds = 6, active = true;
       insert into screens (id, kind, name, promo_mode, promo_every, promo_seconds) values ('menu-1', 'menu', 'Menú', 'intercalar', 30, 6)
         on conflict (id) do update set kind = 'menu', promo_mode = 'intercalar', promo_every = 30, promo_seconds = 6, active = true;
       insert into screen_slides (kind, title_es, photo_url, starts_at, ends_at, sort) values ('marca', 'El jardín', '${P.slide}', now() - interval '1 hour', now() + interval '1 day', 1);
       insert into screen_slides (kind, menu_item_id, starts_at, ends_at, sort) values ('producto', '${id('Latte')}', now() - interval '1 hour', now() + interval '1 day', 2),
         ('producto', '${id('Mocha')}', now() - interval '1 hour', now() + interval '1 day', 3), ('producto', '${id('Carrot Cake')}', now() - interval '1 hour', now() + interval '1 day', 4);
       insert into screen_slides (kind, template, zones, starts_at, ends_at, sort) values ('composicion', '2-lado',
         '[{"mode":"fija","labels":false,"fallback":"${P.respaldo}","entries":[{"item":null,"photo":"${P.entrada}","focus":[50,50],"zoom":100}]},{"mode":"fija","labels":true,"entries":[{"item":"${id('Espresso')}","photo":null,"focus":[50,50],"zoom":100}]}]'::jsonb,
         now() - interval '1 hour', now() + interval '1 day', 5)`);
  return P;
}
/* a visit: what the page asked for, from Supabase and from the site */
async function visita(browser, ruta, opts) {
  opts = opts || {};
  const pg = await page(browser, { lang: opts.lang || 'es', viewport: opts.viewport || { width: 390, height: 844 } });
  if (opts.sinCache) {
    const c = pg.cdp = await pg.context().newCDPSession(pg);
    await c.send('Network.enable'); await c.send('Network.setCacheDisabled', { cacheDisabled: true });
    if (opts.cpu) await c.send('Emulation.setCPUThrottlingRate', { rate: opts.cpu });
  }
  pg.pedidas = [];
  pg.on('request', (r) => { const u = r.url(); if (/\/storage\/v1\/object\/|\/fotos\//.test(u)) pg.pedidas.push(u); });
  if (opts.test) await pg.addInitScript((t) => { window.PANTALLA_TEST = t; }, opts.test);   /* the TV pages' shorter times */
  if (opts.antes) await opts.antes(pg);
  await goto(pg, ruta);
  return pg;
}
const veces = (pg) => { const v = {}; pg.pedidas.forEach((u) => { v[u] = (v[u] || 0) + 1; }); return v; };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
/* the photo of Mocha replaced after the publish: not on the list, so every page takes it from Supabase */
function mochaNueva(P) {
  const g = `${id('Mocha')}-1765100000000-1600x1200`;
  F.guardar(g + '.g.jpg', F.leer(P.Mocha.slice(F.PUB.length)), 'image/jpeg', 31536000);
  F.guardar(g + '.t.jpg', F.leer(P.Mocha.slice(F.PUB.length).replace('.g.', '.t.')), 'image/jpeg', 31536000);
  sql(`update menu_items set photo_url = '${F.PUB + g}.g.jpg' where name = 'Mocha'`);
  return F.PUB + g + '.g.jpg';
}
const deSupabase = (pg) => [...new Set(pg.pedidas.filter((u) => u.startsWith(F.PUB)))];
const delSitio = (pg) => pg.pedidas.filter((u) => u.startsWith(SITE + '/fotos/'));
function copiaDe(s, url) { const e = lista(s).fotos[url]; return e ? SITE + '/' + e.ruta : null; }

/* a Supabase stand-in written byte by byte, to send what a real server sends when a connection breaks: for each path
   `rutas(path)` gives {json} or {foto, modo}: 'entera' (with Content-Length), 'sin-largo' (whole, no Content-Length,
   closed at the end), 'corta-largo' (Content-Length of the whole, half sent, connection cut), 'corta-trozos' (chunked,
   half sent, cut), 'corta-sin-largo' (no Content-Length, half sent, closed), 'redirige' (302 to `a`), or {codigo} */
function crudo(rutas) {
  const vistos = [];
  const srv = net.createServer((sock) => {
    let buf = '';
    sock.on('error', () => {});
    sock.on('data', (d) => {
      buf += d.toString('latin1');
      if (!buf.includes('\r\n\r\n')) return;
      const ruta = decodeURIComponent(buf.split(' ')[1] || ''); buf = '';
      vistos.push(ruta);
      const r = rutas(ruta) || { codigo: 404 };
      const cab = (linea, h) => sock.write(linea + '\r\n' + Object.entries(h).map(([k, v]) => k + ': ' + v + '\r\n').join('') + '\r\n');
      if (r.json !== undefined) {
        const b = Buffer.from(JSON.stringify(r.json));
        cab('HTTP/1.1 ' + (r.codigo || 200) + ' X', { 'Content-Type': 'application/json', 'Content-Length': b.length, Connection: 'close' });
        return sock.end(b);
      }
      if (r.codigo) { cab('HTTP/1.1 ' + r.codigo + ' X', { 'Content-Length': 0, Connection: 'close' }); return sock.end(); }
      if (r.modo === 'redirige') { cab('HTTP/1.1 302 Found', { Location: r.a, 'Content-Length': 0, Connection: 'close' }); return sock.end(); }
      const b = r.foto, mitad = b.subarray(0, b.length >> 1), tipo = { 'Content-Type': 'image/jpeg', Connection: 'close' };
      if (r.modo === 'entera') { cab('HTTP/1.1 200 OK', { ...tipo, 'Content-Length': b.length }); return sock.end(b); }
      if (r.modo === 'sin-largo') { cab('HTTP/1.1 200 OK', tipo); return sock.end(b); }
      if (r.modo === 'corta-sin-largo') { cab('HTTP/1.1 200 OK', tipo); return sock.end(mitad); }
      if (r.modo === 'corta-largo') { cab('HTTP/1.1 200 OK', { ...tipo, 'Content-Length': b.length }); sock.write(mitad); return setTimeout(() => sock.destroy(), 100); }
      if (r.modo === 'corta-trozos') {
        cab('HTTP/1.1 200 OK', { ...tipo, 'Transfer-Encoding': 'chunked' });
        sock.write(b.length.toString(16) + '\r\n'); sock.write(mitad); return setTimeout(() => sock.destroy(), 100);
      }
    });
  });
  srv.vistos = vistos;
  return new Promise((ok) => srv.listen(0, '127.0.0.1', () => ok(srv)));
}
/* a JPEG as the script judges one: its start, a body without markers, its end */
const jpeg = (n, k) => Buffer.concat([Buffer.from([0xFF, 0xD8, 0xFF, 0xE0]), Buffer.alloc(n, 0x11 + k), Buffer.from([0xFF, 0xD9])]);

module.exports.tests = [
  {
    name: 'C1: the copy script against the stand-in: each menu photo (large and thumbnail), each TV photo (slides, a composition\'s fallback and entry) and the brand media copied with their bytes and SHA-256; a photo on another host never fetched; the same list in fotos/manifest.json and fotos-lista.js; a second run writes the same',
    run: async ({ browser }) => {
      const P = await preparar(browser), s = nuevoSitio();
      try {
        const r = await copiar(s);
        assert.strictEqual(r.code, 0, r.out);
        const m = lista(s);
        assert.deepStrictEqual([m.v, m.version, m.origen], [1, 'v2026.12.08-1', 'menu']);
        const want = ['Latte', 'Cappuccino', 'Mocha', 'Espresso', 'Carrot Cake'].flatMap((k) => [P[k], P[k].replace('.g.jpg', '.t.jpg')])
          .concat([P.Tea, P.slide, P.respaldo, P.entrada, LOGO]).sort();
        assert.deepStrictEqual(Object.keys(m.fotos).sort(), want, 'every public photo listed, nothing else');
        for (const [u, e] of Object.entries(m.fotos)) {
          const b = fs.readFileSync(path.join(s, e.ruta));
          assert.strictEqual(e.sha256, crypto.createHash('sha256').update(b).digest('hex'), u + ': its SHA-256');
          assert.strictEqual(e.bytes, b.length, u + ': its bytes');
          if (u !== LOGO) {
            assert.ok(b.equals(F.leer(u.slice(F.PUB.length))), u + ': the same bytes as in Storage');
            assert.match(e.ruta, /^fotos\/[0-9a-f]{20}\.jpg$/, 'a name from its content');
          } else assert.strictEqual(e.ruta, 'assets/logo.png', 'the brand media: the file ASSETS.md already put in the site');
        }
        assert.ok(!(P.otro in m.fotos), 'a photo on another host is not copied');
        assert.match(r.resumen, /no es del depósito de fotos ni de ASSETS\.md; no se copia/, 'and the summary says so');
        assert.match(r.resumen, /^\*\*Fotos:\*\* 14 copiadas al sitio/, r.resumen);
        const js = fs.readFileSync(path.join(s, 'fotos-lista.js'), 'utf8');
        assert.deepStrictEqual(JSON.parse(/window\.HG_FOTOS_LISTA = (.*);\n$/.exec(js)[1]), m, 'fotos-lista.js holds the same list');
        const r2 = await copiar(s);
        assert.strictEqual(r2.code, 0);
        assert.deepStrictEqual(lista(s).fotos, m.fotos, 'a second run: the same list');
        assert.deepStrictEqual(fs.readdirSync(path.join(s, 'fotos')).length, 15, 'fourteen copies and the list, nothing stale');
      } finally { F.limpiarStore(); }
    }
  },
  {
    name: 'C2: published: the QR menu, the home page, the room page, the old TV board, the menu TV and the promotions TV ask Supabase for no listed photo (zero requests), and draw them from the site',
    run: async ({ browser }) => {
      const P = await preparar(browser), s = nuevoSitio();
      try {
        assert.strictEqual((await copiar(s)).code, 0);
        gw.OVERLAY.dir = s; gw.OVERLAY.cache = 'max-age=600';
        const room = sql(`select code from rooms where number = 1`);
        for (const [ruta, sel, vp] of [['/m', '#menu .it .ph img', null], ['/', '.menu-grid .mi img.ph', { width: 1280, height: 860 }],
                                       ['/room.html?r=' + room, '#cats .it img', null], ['/tv.html', '.it img.ph', { width: 1920, height: 1080 }],
                                       ['/pantalla-menu.html?tv=menu-1', null, { width: 1920, height: 1080 }], ['/pantalla-promos.html?tv=promos-1', null, { width: 1920, height: 1080 }]]) {
          const pg = await visita(browser, ruta, { viewport: vp });
          if (sel) {
            await until(async () => (await pg.locator(sel).count()) >= 5, 15000, ruta + ': the photos drawn');
            for (const im of await pg.locator(sel).all()) { await im.scrollIntoViewIfNeeded({ timeout: 1000 }).catch(() => {}); await new Promise((r) => setTimeout(r, 100)); }
            /* the address each picture draws: its src, or on the old TV board (which draws this site's copies from the
               page's memory, blob: addresses) the address it downloaded, data-foto */
            await until(() => pg.evaluate((q) => [...document.querySelectorAll(q)].filter((i) => /\/fotos\//.test(i.dataset.foto || i.src)).every((i) => i.complete && i.naturalWidth > 0), sel), 10000, ruta + ': the copies loaded');
            const srcs = await pg.$$eval(sel, (l) => l.map((i) => i.dataset.foto ? new URL(i.dataset.foto, location.href).href : i.src));
            const latte = ruta === '/tv.html' ? copiaDe(s, P.Latte) : copiaDe(s, P.Latte.replace('.g.jpg', '.t.jpg'));
            assert.ok(srcs.includes(latte), ruta + ': Latte from the site (' + (ruta === '/tv.html' ? 'the large photo, one address per photo on a TV' : 'its thumbnail') + '): ' + srcs.join(' '));
            assert.ok(srcs.includes(copiaDe(s, P.Tea)), ruta + ': an older original from the site too');
          } else {
            await until(() => delSitio(pg).length >= (ruta.includes('promos') ? 4 : 3), 20000, ruta + ': the TV preloaded its photos from the site: ' + pg.pedidas.join(' '));
          }
          await new Promise((r) => setTimeout(r, 1500));
          assert.deepStrictEqual(deSupabase(pg), [], ruta + ': no listed photo asked of Supabase');
          assert.deepStrictEqual(pg.errors, [], ruta);
          assert.strictEqual(pg.supabaseHits, 0);
          await pg.context().close();
        }
      } finally { gw.OVERLAY.dir = null; gw.OVERLAY.cache = null; F.limpiarStore(); }
    }
  },
  {
    name: 'C3: fail closed: a listed copy that does not load shows no photo and nothing is asked of Supabase (QR menu, room page, old TV board, promotions TV); a photo newer than the publish still comes from Supabase, its thumbnail first on the lists and the large photo on the TVs',
    run: async ({ browser }) => {
      const P = await preparar(browser), s = nuevoSitio();
      try {
        assert.strictEqual((await copiar(s)).code, 0);
        /* Latte's copies (large and thumbnail) gone from the published site */
        for (const u of [P.Latte, P.Latte.replace('.g.jpg', '.t.jpg')]) fs.unlinkSync(path.join(s, lista(s).fotos[u].ruta));
        /* Mocha gets a new photo after the publish: not on the list */
        const g = `${id('Mocha')}-1765100000000-1600x1200`;
        F.guardar(g + '.g.jpg', F.leer(P.Mocha.slice(F.PUB.length)), 'image/jpeg', 31536000); F.guardar(g + '.t.jpg', F.leer(P.Mocha.slice(F.PUB.length).replace('.g.', '.t.')), 'image/jpeg', 31536000);
        sql(`update menu_items set photo_url = '${F.PUB + g}.g.jpg' where name = 'Mocha'`);
        gw.OVERLAY.dir = s;
        const room = sql(`select code from rooms where number = 1`);
        for (const [ruta, sel, vp] of [['/m', '#menu .it', null], ['/room.html?r=' + room, '#cats .it', null], ['/tv.html', '.it', { width: 1920, height: 1080 }]]) {
          const pg = await visita(browser, ruta, { viewport: vp });
          await until(async () => (await pg.locator(sel).count()) >= 5, 15000, ruta + ': the menu drawn');
          for (const im of await pg.locator(sel + ' img').all()) { await im.scrollIntoViewIfNeeded({ timeout: 1000 }).catch(() => {}); await new Promise((r) => setTimeout(r, 100)); }
          const tv = ruta === '/tv.html';
          await until(() => pg.pedidas.some((u) => u.includes(g)), 10000, ruta + ': Mocha asked for');
          await new Promise((r) => setTimeout(r, 1500));
          const ofLatte = pg.pedidas.filter((u) => u.includes(id('Latte')));
          assert.deepStrictEqual(ofLatte, [], ruta + ': nothing of Latte asked of Supabase: ' + ofLatte.join(' '));
          const latte = await pg.evaluate(([q, names]) => [...document.querySelectorAll(q)].filter((r) => names.includes((r.querySelector('.nm') || {}).textContent))
            .map((r) => [...r.querySelectorAll('img')].filter((i) => i.style.visibility !== 'hidden').length), [sel, ['Latte']]);
          assert.deepStrictEqual(latte, [0], ruta + ': Latte\'s row shows no photo');
          const mocha = deSupabase(pg).filter((u) => u.includes(g));
          assert.deepStrictEqual(mocha, [F.PUB + g + (tv ? '.g.jpg' : '.t.jpg')], ruta + ': the new Mocha from Supabase, ' + (tv ? 'the large photo' : 'its thumbnail only'));
          assert.deepStrictEqual(deSupabase(pg).filter((u) => !u.includes(g)), [], ruta + ': every other photo from the site');
          assert.deepStrictEqual(pg.errors, [], ruta);
          await pg.context().close();
        }
        /* the promotions TV: Latte's slide has no photo (the brand background), the Mocha slide's photo from Supabase */
        const pp = await visita(browser, '/pantalla-promos.html?tv=promos-1', { viewport: { width: 1920, height: 1080 } });
        await until(() => pp.pedidas.some((u) => u.includes(g)), 15000, 'the promotions TV preloaded the new Mocha');
        await new Promise((r) => setTimeout(r, 2000));
        assert.deepStrictEqual(deSupabase(pp), [F.PUB + g + '.g.jpg'], 'the promotions TV: only the new Mocha from Supabase, never Latte');
        assert.ok(pp.pedidas.some((u) => u === SITE + '/' + lista(s).fotos[P.Latte].ruta), 'Latte\'s missing copy was asked of the site only');
        assert.deepStrictEqual(pp.errors, []);
        /* the QR menu's enlarged photo of a listed product comes from the site */
        const qr = await visita(browser, '/m', { lang: 'en' });
        await qr.waitForSelector('.fcard', { timeout: 15000 });
        await qr.locator('.fcard', { hasText: 'Cappuccino' }).first().click();
        await until(async () => (await qr.getAttribute('#lbImg', 'src')) === copiaDe(s, P.Cappuccino), 5000, 'the enlarged photo from the site');
        assert.deepStrictEqual(deSupabase(qr).filter((u) => !u.includes(g)), []);
      } finally { gw.OVERLAY.dir = null; F.limpiarStore(); }
    }
  },
  {
    name: 'C4: the three TV pages download each photo once over a long run, without an HTTP cache, with the CPU 4 times slower and the browser\'s own memory copy of every picture dropped every 10 s, a photo newer than the publish (from Supabase) included, and photos that leave the menu and the slides mid-run and come back (each page keeps one memory copy of each photo for its life, and every board picture, slide and zone draws that copy; the trap of thumbnails on the board, large files on the slides, is not there)',
    /* GitHub's runner (Chromium 141, the cache off) downloaded each photo of the old TV board 2 to 5 times in 60 s: it
       kept one image object per address, but each slide (a new background) and each reading of the menu (a new board)
       asked the browser for the address again, and the browser downloads it whenever its own memory copy is gone.
       Here (Chromium 158, full and headless shell) that copy stays, so the test drops it every 10 s
       (Network.clearBrowserCache, which empties the renderer's memory cache): this test with the pages of dc79082
       failed on all three TVs in both browsers, the old board with 2 to 5 downloads of each photo (17 for 6 photos in
       60 s, as on GitHub), the promotions TV 11 for 7 in 70 s, the menu TV 9 for 7 in 75 s.
       The review of 0dd72e6 found two more ways back to the same trap, both reproduced here: the promotions and menu
       TVs kept their memory copies with each read's list of photos, so a photo that left the slides and came back was
       downloaded again (its earlier copy never let go); and a photo newer than the publish (on Supabase) was still
       drawn by its address, 4 downloads in 60 s on the old board under these conditions (headless shell). */
    run: async ({ browser }) => {
      const P = await preparar(browser);
      const s = nuevoSitio();
      try {
        assert.strictEqual((await copiar(s)).code, 0);
        const nueva = mochaNueva(P);
        gw.OVERLAY.dir = s; gw.OVERLAY.cache = 'max-age=600';
        const marca = sql(`select id from screen_slides where kind = 'marca'`);
        const suyas = sql(`select string_agg(quote_literal(id), ',') from screen_slides where kind = 'marca' or menu_item_id in (select id from menu_items where name in ('Latte', 'Mocha'))`);
        /* Latte and Mocha (a listed copy and the photo from Supabase) leave the menu, their slides and the brand slide are
           paused; then everything comes back */
        const salir = (fuera) => sql(`update menu_items set available = ${fuera ? 'false' : 'true'} where name in ('Latte', 'Mocha');
                                      update screen_slides set status = '${fuera ? 'pausada' : 'activa'}' where id in (${suyas})`);
        /* what each page shows of them: the board's names (old board), the slides read (promotions TV), how many slides
           the menu TV read */
        const mide = {
          '/tv.html': (pg) => pg.evaluate(() => [...document.querySelectorAll('.it .nm')].map((e) => e.textContent).filter((t) => t === 'Latte' || t === 'Mocha').length),
          '/pantalla-promos.html?tv=promos-1': (pg) => pg.evaluate(() => PANTALLA_B.info().leidas.length),
          '/pantalla-menu.html?tv=menu-1': (pg) => pg.evaluate(() => PANTALLA.info().promo.leidas)
        };
        const leer = (pg, ruta) => pg.evaluate((r) => (r === '/tv.html' ? refresh() : r.includes('promos') ? PANTALLA_B.refrescar() : PANTALLA.refrescar()), ruta);
        for (const [ruta, ms] of [['/tv.html', 60000], ['/pantalla-promos.html?tv=promos-1', 70000], ['/pantalla-menu.html?tv=menu-1', 75000]]) {
          const pg = await visita(browser, ruta, { viewport: { width: 1920, height: 1080 }, sinCache: true, cpu: 4 });
          const olvido = setInterval(() => { pg.cdp.send('Network.clearBrowserCache').catch(() => {}); }, 10000);
          const t0 = Date.now();
          try {
            await sleep(15000);
            const antes = await mide[ruta](pg);
            salir(true); await leer(pg, ruta);
            await until(async () => (await mide[ruta](pg)) < antes, 30000, ruta + ': Latte, Mocha and the brand slide left the page');
            await sleep(8000);
            salir(false); await leer(pg, ruta);
            await until(async () => (await mide[ruta](pg)) === antes, 30000, ruta + ': and came back');
            await sleep(Math.max(0, ms - (Date.now() - t0)));
          } finally { clearInterval(olvido); }
          const v = veces(pg);
          assert.ok(Object.keys(v).length >= (ruta.includes('menu-1') ? 3 : 4), ruta + ': its photos were shown: ' + JSON.stringify(v));
          assert.deepStrictEqual(Object.entries(v).filter(([, n]) => n > 1), [], ruta + ': each photo downloaded once in ' + ms / 1000 + ' s, also those that left and came back: ' + JSON.stringify(v));
          assert.deepStrictEqual(deSupabase(pg), [nueva], ruta + ': from Supabase only the photo newer than the publish');
          if (ruta === '/tv.html') {
            /* this site's copies and the photo from Supabase (the Tres Leches photo is on a host that never answers: no
               photo, by its address) */
            const vivas = (await pg.evaluate(() => Object.keys(window.VIVAS).map((a) => [a, VIVAS[a].ok, /^blob:/.test(VIVAS[a].src || '')])))
              .filter((x) => x[0].startsWith(SITE + '/fotos/') || x[0] === nueva);
            assert.ok(vivas.length >= 6 && vivas.every((x) => x[1] === true && x[2]) && vivas.some((x) => x[0] === nueva), 'one photo in memory per address, each drawn from there: ' + JSON.stringify(vivas));
            assert.ok(await pg.evaluate(() => [...document.querySelectorAll('.it img.ph')].every((i) => /^blob:/.test(i.src) && i.complete && i.naturalWidth > 0)),
                      'every picture of the board shows its photo, from memory');
            assert.ok(await pg.evaluate(() => [...document.querySelectorAll('#slideA [data-foto], #slideB [data-foto]')].some((e) => /url\("?blob:/.test(e.style.backgroundImage))),
                      'the slides draw their photo from memory');
          } else {
            const fotos = await pg.evaluate(() => [...document.querySelectorAll('img.foto, img.zfoto')].filter((i) => /\/fotos\/|\/storage\/v1\/object\//.test(i.dataset.foto || '')).map((i) => [i.dataset.foto, i.src.slice(0, 5)]));
            assert.ok(fotos.every((x) => x[1] === 'blob:'), ruta + ': the photos on screen are drawn from memory: ' + JSON.stringify(fotos));
          }
          if (ruta.includes('promos')) {
            /* the brand slide came back: its photo is drawn from the copy the page kept */
            await pg.evaluate((m) => PANTALLA_B.mostrar(m), marca);
            await until(() => pg.evaluate(() => { const i = document.querySelector('#stage .capa.on .sl img.foto'); return !!i && /^blob:/.test(i.src) && i.complete && i.naturalWidth > 0; }), 10000, 'the brand slide shows its photo again, from memory');
            assert.deepStrictEqual(Object.entries(veces(pg)).filter(([, n]) => n > 1), [], 'and nothing was asked for again: ' + JSON.stringify(veces(pg)));
          }
          assert.deepStrictEqual(pg.errors, [], ruta);
          await pg.context().close();
        }
      } finally { gw.OVERLAY.dir = null; gw.OVERLAY.cache = null; F.limpiarStore(); }
    }
  },
  {
    name: 'C8: a photo slower than the TV\'s own limit (12 s; here 2 s) is never cut and asked for again: on the promotions TV the slide waiting for it shows it when it arrives, and a zone goes on with its fallback and shows it as soon as it arrives; the same zone on the menu TV; each downloaded once over many retry times. A Supabase that would not let the page read a photo\'s bytes (no CORS): the old board still shows the photo, by its address, and draws that server by address from then on',
    /* the review of 0dd72e6: the memory download was cut at the page's limit and started again from zero at each retry,
       so a photo slower than 12 s (350 KB at 25 KB/s) never showed and was downloaded in part every minute. Here each
       slow copy answers after 5 or 9 s, with the limit at 2 s, a retry allowed every 3 s and a read every 1.5 s. */
    run: async ({ browser }) => {
      const P = await preparar(browser), s = nuevoSitio();
      try {
        assert.strictEqual((await copiar(s)).code, 0);
        gw.OVERLAY.dir = s; gw.OVERLAY.cache = 'max-age=600';
        const compo = sql(`select id from screen_slides where kind = 'composicion'`), marca = sql(`select id from screen_slides where kind = 'marca'`);
        sql(`update screen_slides set screen_ids = '{promos-1}' where kind <> 'composicion'`);   /* the menu TV's only interlude: the composition */
        const T = { limite: 2000, reintento: 3000, cada: 1500, promoCada: 1500, promoSeg: 6000, diapositiva: 600000, permanencia: 600000 };
        const ENTRADA = copiaDe(s, P.entrada), RESPALDO = copiaDe(s, P.respaldo), SLIDE = copiaDe(s, P.slide);
        const demora = { [SLIDE]: 5000, [ENTRADA]: 9000 };
        const lentas = (pg) => pg.route((u) => u.href in demora, async (r) => { await sleep(demora[r.request().url()]); await r.continue().catch(() => {}); });
        /* the first zone of the composition on screen (inside `en`): the address its front layer shows, from memory or not */
        const zona = (pg, en) => pg.evaluate((en) => {
          const z = document.querySelector(en + ' .sl.k-composicion .zona'); if (!z) return null;
          const f = z.querySelector('.zcapa.on.entra') || z.querySelector('.zcapa.on:not(.sale)') || z.querySelector('.zcapa.on');
          const i = f && f.querySelector('img');
          return { src: f ? f.dataset.src || null : null, blob: !!i && /^blob:/.test(i.src), lista: !!i && i.complete && i.naturalWidth > 0 };
        }, en);
        const unaVez = (pg, que) => { const v = veces(pg); assert.deepStrictEqual(Object.entries(v).filter(([, n]) => n > 1), [], que + ': each photo downloaded once: ' + JSON.stringify(v)); };

        /* the promotions TV: the brand slide on screen from the first read, its photo 5 s away */
        const pp = await visita(browser, '/pantalla-promos.html?tv=promos-1', { viewport: { width: 1920, height: 1080 }, test: T, antes: lentas });
        await until(() => pp.evaluate((m) => PANTALLA_B.info().leidas.includes(m), marca), 10000, 'the first read');
        await pp.evaluate((m) => PANTALLA_B.mostrar(m), marca);
        const vistaSlide = () => pp.evaluate((u) => { const i = document.querySelector('#stage .capa.on .sl img.foto'); return i ? { foto: i.dataset.foto === u, blob: /^blob:/.test(i.src), lista: i.complete && i.naturalWidth > 0 } : null; }, SLIDE);
        const t0 = Date.now(), slide = [];
        while (Date.now() - t0 < 8000) { slide.push(await vistaSlide()); if (slide[slide.length - 1] && slide[slide.length - 1].lista) break; await sleep(100); }
        const desde = slide.findIndex((x) => x);   /* from the moment the slide is drawn */
        assert.ok(desde >= 0 && slide.slice(desde).every((x) => x && x.foto), 'the slide keeps waiting for its photo past the limit (never taken away): ' + JSON.stringify(slide.slice(-3)));
        assert.deepStrictEqual(slide[slide.length - 1], { foto: true, blob: true, lista: true }, 'and shows it when it arrives, from memory');
        /* the composition: its first zone (a photo with a fallback) shows the fallback while the photo is on its way,
           then the photo as soon as it arrives */
        await pp.evaluate((c) => PANTALLA_B.mostrar(c), compo);
        const z1 = [], t1 = Date.now();
        while (Date.now() - t1 < 12000) { z1.push(await zona(pp, '#stage .capa.on')); await sleep(100); }
        const orden = z1.map((x) => x && x.src).filter((v, k, a) => v && v !== a[k - 1]);
        assert.deepStrictEqual(orden, [RESPALDO, ENTRADA], 'the fallback while the photo is on its way, then the photo: ' + JSON.stringify(orden));
        assert.deepStrictEqual(z1[z1.length - 1], { src: ENTRADA, blob: true, lista: true }, 'drawn from memory');
        unaVez(pp, 'the promotions TV, ' + Math.round((Date.now() - t0) / 1000) + ' s after the first read');
        assert.deepStrictEqual(pp.errors, []);
        await pp.context().close();

        /* the menu TV: the composition comes up every 1.5 s for 6 s; the same zone */
        const pm = await visita(browser, '/pantalla-menu.html?tv=menu-1', { viewport: { width: 1920, height: 1080 }, test: T, antes: lentas });
        const z2 = [], t2 = Date.now();
        while (Date.now() - t2 < 20000) { z2.push(await zona(pm, '#promo')); await sleep(100); }
        const vio = z2.filter((x) => x && x.src);
        assert.ok(vio.some((x) => x.src === RESPALDO) && vio.every((x) => x.src === RESPALDO || x.src === ENTRADA), 'the fallback while the photo is on its way: ' + JSON.stringify([...new Set(vio.map((x) => x.src))]));
        assert.ok(vio.some((x) => x.src === ENTRADA && x.blob && x.lista), 'then the photo, from memory');
        unaVez(pm, 'the menu TV, 20 s');
        assert.deepStrictEqual(pm.errors, []);
        await pm.context().close();

        /* a Supabase without CORS: the photo of Mocha newer than the publish, served without the header that lets a page
           read it; the board's picture still shows it, by its address, and the next photo of that server is drawn by
           its address at once (never tried in memory again) */
        const nueva = mochaNueva(P);
        const tipos = {};   /* each request to Supabase: how the page asked (fetch: to read its bytes; image: by its address) */
        const sinCors = async (pg) => {
          pg.on('request', (r) => { if (r.url().startsWith(F.PUB)) (tipos[r.url()] = tipos[r.url()] || []).push(r.resourceType()); });
          await pg.route((u) => u.href.startsWith(F.PUB), async (r) => {
            let resp; try { resp = await r.fetch(); } catch (e) { return r.abort(); }
            /* another site's permission in place of this one's: with none at all, Playwright's fulfill would add the
               page's own (Route._maybeAddCorsHeaders) and the page could read the bytes after all */
            const h = resp.headers(); Object.keys(h).forEach((k) => { if (/^access-control-/i.test(k)) delete h[k]; });
            h['access-control-allow-origin'] = 'https://otro-sitio.test';
            await r.fulfill({ response: resp, headers: h });
          });
        };
        const tv = await visita(browser, '/tv.html', { viewport: { width: 1920, height: 1080 }, antes: sinCors });
        const enTablero = (u) => tv.evaluate((u) => [...document.querySelectorAll('.it img.ph')].some((i) => i.dataset.foto === u && i.src === u && i.complete && i.naturalWidth > 0), u);
        await until(() => enTablero(nueva), 15000, 'the photo from a server without CORS shows on the board, by its address');
        assert.deepStrictEqual(await tv.evaluate((u) => [VIVAS[u].ok, VIVAS[u].src === u], nueva), [true, true], 'kept as its address');
        const otra = `${id('Carrot Cake')}-1765100000000-1600x1200`;
        F.guardar(otra + '.g.jpg', F.leer(P['Carrot Cake'].slice(F.PUB.length)), 'image/jpeg', 31536000);
        sql(`update menu_items set photo_url = '${F.PUB + otra}.g.jpg' where name = 'Carrot Cake'`);
        await tv.evaluate(() => refresh());
        await until(() => enTablero(F.PUB + otra + '.g.jpg'), 15000, 'a second photo of that server, by its address');
        assert.deepStrictEqual(tipos[F.PUB + otra + '.g.jpg'].filter((t) => t !== 'image'), [], 'never tried in memory again: ' + JSON.stringify(tipos));
        assert.strictEqual(tipos[nueva].filter((t) => t === 'fetch').length, 1, 'the first one tried in memory once, which is how the page learns that server has no CORS: ' + JSON.stringify(tipos));
        assert.deepStrictEqual(tv.errors, []);
        await tv.context().close();
      } finally { gw.OVERLAY.dir = null; gw.OVERLAY.cache = null; F.limpiarStore(); }
    }
  },
  {
    name: 'C5: a publish during an outage: the menu unreadable (no answer) or empty, the copies already published are kept, each checked, and the summary says so; with nothing to keep (a first publish during an outage) no list is written, the repository\'s null list stays, the summary says so and the publish goes on (exit 0); one photo that cannot be downloaded keeps its earlier copy',
    run: async ({ browser, setOffline }) => {
      const P = await preparar(browser), antes = nuevoSitio();
      const vacio = http.createServer((req, res) => { res.writeHead(200, { 'Content-Type': 'application/json' }); res.end('[]'); });
      try {
        assert.strictEqual((await copiar(antes)).code, 0);
        const m0 = lista(antes);
        /* the stand-in stops answering (like Supabase's refusal, the requests get nothing) */
        setOffline(true);
        const s = nuevoSitio(), r = await copiar(s, ['--anterior', antes]);
        setOffline(false);
        assert.strictEqual(r.code, 0, r.out);
        const m = lista(s);
        assert.strictEqual(m.origen, 'reutilizado');
        assert.deepStrictEqual(m.fotos, m0.fotos, 'the same list as the site published now');
        for (const e of Object.values(m.fotos)) assert.ok(fs.readFileSync(path.join(s, e.ruta)).equals(fs.readFileSync(path.join(antes, e.ruta))), e.ruta + ': the same bytes');
        assert.match(r.resumen, /no se pudo leer el menú .*Se reutilizan las 14 copias de la publicación anterior \(v2026\.12\.08-1/, r.resumen);
        /* the menu comes back empty */
        await new Promise((ok) => vacio.listen(0, '127.0.0.1', ok));
        const s2 = nuevoSitio(), r2 = await copiar(s2, ['--anterior', antes, '--supabase', 'http://127.0.0.1:' + vacio.address().port]);
        assert.strictEqual(r2.code, 0, r2.out);
        assert.strictEqual(lista(s2).origen, 'reutilizado');
        assert.match(r2.resumen, /el menú llegó vacío/);
        /* a copy published now whose bytes no longer match its SHA-256 is not kept */
        const roto = Object.values(m0.fotos).find((e) => e.ruta.startsWith('fotos/'));
        fs.writeFileSync(path.join(antes, roto.ruta), 'dañado');
        const s3 = nuevoSitio(), r3 = await copiar(s3, ['--anterior', antes, '--supabase', 'http://127.0.0.1:' + vacio.address().port]);
        assert.strictEqual(r3.code, 0);
        assert.strictEqual(Object.values(lista(s3).fotos).filter((e) => e.ruta === roto.ruta).length, 0, 'a damaged copy is left out');
        /* nothing to keep (a first version 3 publish during an outage, no brand media either): no list is written, the
           repository's null list stays, the summary says so in bold, and the publish goes on (a till fix never waits) */
        for (const extra of [['--supabase', 'http://127.0.0.1:' + vacio.address().port], []]) {
          const s4 = nuevoSitio(true);
          if (!extra.length) setOffline(true);
          const r4 = await copiar(s4, extra);
          setOffline(false);
          assert.strictEqual(r4.code, 0, 'the publish goes on: ' + r4.out);
          assert.ok(!fs.existsSync(path.join(s4, 'fotos')), 'no copies, no manifest');
          assert.strictEqual(fs.readFileSync(path.join(s4, 'fotos-lista.js'), 'utf8'), NULA, 'the null list as in the repository: the photos come from Supabase as in version 2');
          assert.match(r4.resumen, /^\*\*Fotos: SIN COPIAS EN ESTA PUBLICACIÓN\.\*\* (el menú llegó vacío|no se pudo leer el menú .*) y el sitio publicado no tiene copias que reutilizar\. No se escribió ninguna lista/, r4.resumen);
          assert.match(r4.out, /::warning::Fotos: sin copias en esta publicación/);
        }
        /* the menu readable, one photo gone from Storage: its earlier copy is kept */
        assert.strictEqual((await copiar(antes)).code, 0, 'the published site as it was');
        const latteT = P.Latte.replace('.g.jpg', '.t.jpg');
        gw.STORE.delete('menu-photos/' + P.Cappuccino.slice(F.PUB.length));
        const s5 = nuevoSitio(), r5 = await copiar(s5, ['--anterior', antes]);
        assert.strictEqual(r5.code, 0, r5.out);
        assert.ok(P.Cappuccino in lista(s5).fotos, 'Cappuccino keeps its earlier copy');
        assert.match(r5.resumen, /no se pudo bajar .*se reutiliza la copia anterior/);
        assert.ok(latteT in lista(s5).fotos);
      } finally { vacio.close(); F.limpiarStore(); }
    }
  },
  {
    name: 'C6: the Menu Manager says how many menu photos wait for the next publish to be copied, in Spanish, in its photo card; for the owner, also the TV photos the next publish would copy',
    run: async ({ browser }) => {
      await preparar(browser);
      const s = nuevoSitio();
      try {
        const pg = await page(browser, { login: 'owner', aal: 'aal2', lang: 'es' });
        await goto(pg, '/admin');
        await until(async () => (await pg.textContent('#publishWait')) === 'Fotos del menú que siguen saliendo de Supabase hasta que la próxima publicación las copie al sitio: 6. ' +
                    'Fotos de las TV que siguen saliendo de Supabase hasta la próxima publicación: 3.',
                    15000, 'before any publish: the six Supabase menu photos and the three TV photos wait, in Spanish: ' + await pg.textContent('#publishWait'));
        assert.strictEqual((await copiar(s)).code, 0);
        gw.OVERLAY.dir = s;
        await pg.reload();
        await until(async () => (await pg.textContent('#publishWait')) === 'Todas las fotos del menú están copiadas en el sitio.', 15000, 'all copied');
        sql(`update menu_items set photo_url = '${F.PUB}${id('Mocha')}-1765200000000-1600x1200.g.jpg' where name = 'Mocha'`);
        await pg.reload();
        await until(async () => /^Fotos del menú que siguen saliendo de Supabase .*: 1\.$/.test(await pg.textContent('#publishWait')), 15000, 'one new photo waits');
        /* a new slide photo after the publish (the promotions TV shows it from Supabase): counted for the owner */
        F.guardar('pantallas/5e0e0000-0000-4000-8000-000000000448.jpg', F.leer('pantallas/5e0e0000-0000-4000-8000-000000000445.jpg'), 'image/jpeg', 31536000);
        sql(`insert into screen_slides (kind, title_es, photo_url, starts_at, ends_at, sort) values ('marca', 'Nueva', '${F.PUB}pantallas/5e0e0000-0000-4000-8000-000000000448.jpg', now() - interval '1 hour', now() + interval '1 day', 9)`);
        await pg.reload();
        await until(async () => /: 1\. Fotos de las TV que siguen saliendo de Supabase hasta la próxima publicación: 1\.$/.test(await pg.textContent('#publishWait')), 15000, 'the new slide photo waits: ' + await pg.textContent('#publishWait'));
        assert.deepStrictEqual(pg.errors, []);
      } finally { gw.OVERLAY.dir = null; F.limpiarStore(); }
    }
  },
  {
    name: 'C7: the copy script lists only whole downloads from allowed servers: a body cut short (with a Content-Length, chunked, or without either) or a redirection to another server is not listed and the summary names it (an earlier copy is kept instead); a TV that cannot be read or is switched off keeps the earlier TV copies; the headline says what really happened; without --supabase, or with --produccion outside the publish run, it refuses before any request',
    run: async () => {
      const otro = await crudo(() => ({ foto: jpeg(5000, 9), modo: 'entera' }));
      const modos = {}, tv = {};
      const P = '/storage/v1/object/public/menu-photos/';
      const fotos = { A: 'a-1-1600x1200', B: 'b-1-1600x1200', C: 'c-1-1600x1200', D: 'd-1-1600x1200', E: 'e-1-1600x1200' };
      const sb = await crudo((ruta) => {
        if (ruta.startsWith('/rest/v1/menu_items')) return { json: Object.entries(fotos).map(([k, n]) => ({ id: k, name: k, photo_url: base + P + n + '.g.jpg' })) };
        if (ruta.startsWith('/rest/v1/rpc/pantalla_datos')) return tv[/p_tv=([\w-]+)/.exec(ruta)[1]];
        if (ruta.startsWith(P)) {
          const n = ruta.slice(P.length), k = Object.keys(fotos).indexOf(n[0].toUpperCase());
          return { foto: jpeg(40000 + k * 1000 + (n.includes('.t.') ? 7 : 0) + (n.startsWith('pantallas/') ? 3 : 0), k), modo: modos[n] || 'entera', a: 'http://127.0.0.1:' + otro.address().port + '/x.jpg' };
        }
      });
      const base = 'http://127.0.0.1:' + sb.address().port;
      const g = (k) => base + P + fotos[k] + '.g.jpg', t = (k) => base + P + fotos[k] + '.t.jpg', slide = base + P + 'pantallas/s1.jpg';
      const conLas = (extra) => copiar.apply(null, [extra.sitio, ['--supabase', base].concat(extra.args || [])]);
      try {
        /* 0) a good publish: every photo whole, both TVs read (the promotions TV shows a slide photo) */
        tv['promos-1'] = { json: { ok: true, slides: [{ photo_url: slide }] } }; tv['menu-1'] = { json: { ok: true, slides: [] } };
        const s0 = nuevoSitio(), r0 = await conLas({ sitio: s0 });
        assert.strictEqual(r0.code, 0, r0.out);
        assert.ok([g('A'), t('A'), g('E'), slide].every((u) => u in lista(s0).fotos), 'all listed');
        assert.match(r0.resumen, /^\*\*Fotos:\*\* 11 copiadas al sitio .*; las páginas públicas y las TV ya no las piden a Supabase\.$/m, r0.resumen);
        assert.match(r0.resumen, /^TV leídas: promos-1, menu-1\./m);

        /* 1) the same publish with broken downloads and both TVs unreadable, no earlier site */
        Object.assign(modos, { [fotos.A + '.t.jpg']: 'sin-largo', [fotos.B + '.g.jpg']: 'corta-largo', [fotos.C + '.g.jpg']: 'corta-trozos',
                               [fotos.D + '.g.jpg']: 'corta-sin-largo', [fotos.E + '.g.jpg']: 'redirige' });
        tv['promos-1'] = { codigo: 500 }; tv['menu-1'] = { json: { ok: false, error: 'tv_apagada' } };
        const antes = otro.vistos.length;
        const s1 = nuevoSitio(), r1 = await conLas({ sitio: s1 });
        assert.strictEqual(r1.code, 0, 'a cut download never crashes the publish: ' + r1.out);
        const l1 = lista(s1).fotos;
        assert.ok(g('A') in l1 && t('A') in l1, 'whole files listed (also one sent without a Content-Length)');
        for (const k of ['B', 'C', 'D', 'E']) {
          assert.ok(!(g(k) in l1), k + ': a broken download is not listed');
          assert.ok(t(k) in l1, k + ': its thumbnail, whole, is');
        }
        for (const e of Object.values(l1)) if (e.ruta.startsWith('fotos/')) {
          const b = fs.readFileSync(path.join(s1, e.ruta));
          assert.ok(b.subarray(-2).equals(Buffer.from([0xFF, 0xD9])) && b.length === e.bytes, e.ruta + ': every listed copy whole');
        }
        assert.strictEqual(otro.vistos.length, antes, 'the other server was never asked');
        assert.match(r1.resumen, new RegExp(fotos.B + '\\.g\\.jpg: no se pudo bajar \\(llegó incompleta \\(\\d+ de \\d+ bytes\\)\\); queda en Supabase'));
        assert.match(r1.resumen, new RegExp(fotos.C + '\\.g\\.jpg: no se pudo bajar \\(IncompleteRead'));
        assert.match(r1.resumen, new RegExp(fotos.D + '\\.g\\.jpg: no se pudo bajar \\(llegó cortada: el archivo no termina como un JPG\\)'));
        assert.match(r1.resumen, new RegExp(fotos.E + '\\.g\\.jpg: no se pudo bajar \\(.*redirige a otro servidor'));
        assert.match(r1.resumen, /la TV promos-1 no se pudo leer \(500 /);
        assert.match(r1.resumen, /la TV menu-1 no dio sus fotos \(tv_apagada\)/);
        assert.ok(!(slide in l1), 'no earlier copy of the slide photo to keep');
        assert.match(r1.resumen, /no hay copias anteriores de fotos de las TV que conservar/);
        assert.match(r1.resumen, /\*\*sin leer: TV promos-1, menu-1\*\* \(sin copias anteriores: sus fotos salen de Supabase\)/);
        assert.match(r1.resumen, /^\*\*Fotos:\*\* 6 copiadas al sitio .*\*\*4 fotos siguen saliendo de Supabase\*\* hasta la próxima publicación; \*\*sin leer: TV promos-1, menu-1\*\*/m, r1.resumen);
        assert.doesNotMatch(r1.resumen, /ya no las piden a Supabase/);
        assert.match(r1.resumen, /^TV leídas: ninguna\./m);

        /* 2) the same, over the good publish of 0): each broken photo keeps its earlier copy, the slide photo too */
        const s2 = nuevoSitio(), r2 = await conLas({ sitio: s2, args: ['--anterior', s0] });
        assert.strictEqual(r2.code, 0, r2.out);
        const l2 = lista(s2).fotos, l0 = lista(s0).fotos;
        for (const u of [g('B'), g('C'), g('D'), g('E'), slide]) assert.deepStrictEqual(l2[u], l0[u], u + ': the earlier copy kept');
        assert.strictEqual((r2.resumen.match(/se reutiliza la copia anterior/g) || []).length, 4, r2.resumen);
        assert.doesNotMatch(r2.resumen, /siguen saliendo de Supabase\*\*/);
        assert.match(r2.resumen, /\*\*sin leer: TV promos-1, menu-1\*\* \(se conservan sus copias anteriores/);
        assert.match(r2.resumen, /- se conserva 1 copia anterior de una foto de las TV$/m);

        /* 3) never production by default: no --supabase, or --produccion outside the publish run, refused before any request */
        const vistos = sb.vistos.length, s3 = nuevoSitio();
        for (const [args, env, msg] of [[[], {}, /falta --supabase URL --clave KEY \(pruebas\) o --produccion \(solo pages\.yml\)/],
                                        [['--produccion'], { GITHUB_ACTIONS: '' }, /--produccion solo corre dentro de «Publish website»/]]) {
          const r = await new Promise((ok) => execFile('python3', [SCRIPT, '--sitio', s3].concat(args), { encoding: 'utf8', env: { ...process.env, ...env } },
            (e, out, err) => ok({ code: e ? e.code : 0, out: out + err })));
          assert.strictEqual(r.code, 2, r.out);
          assert.match(r.out, msg);
        }
        assert.strictEqual(sb.vistos.length, vistos, 'no request at all');
        assert.ok(!fs.existsSync(path.join(s3, 'fotos')) && fs.readFileSync(path.join(s3, 'fotos-lista.js'), 'utf8') === NULA, 'nothing written');
      } finally { sb.close(); otro.close(); }
    }
  },
  {
    name: 'C9: with the tills\' offline worker on the device (version 1, sw.js): pages.yml\'s own stamping step gives a new build when only the photo list changes; after that publish a TV page left open and a public page opened on the device load the new list and the new photos from the site, never from the worker or its copies (which hold only the staff pages\' own files); the POS takes the new build and still starts with no internet',
    run: async ({ browser }) => {
      const P = await preparar(browser), COMMIT = 'c0ffee01' + 'ab'.repeat(16);
      const s1 = nuevoSitio(), s2 = nuevoSitio(), prof = bareProfile();
      let ctx = null;
      /* the worker's copies, and where each response of a page came from */
      const shells = (pg) => pg.evaluate(() => caches.keys().then((k) => k.filter((x) => x.indexOf('hg-shell-') === 0)));
      const keptAll = (pg) => pg.evaluate(() => caches.keys().then((ks) => Promise.all(ks.map((k) => caches.open(k).then((c) => c.keys()))))
        .then((l) => [].concat(...l).map((r) => new URL(r.url).pathname)));
      async function installed(pg, build) {
        await until(async () => (await shells(pg)).indexOf('hg-shell-' + build) > -1 && await pg.evaluate(() => !!navigator.serviceWorker.controller), 20000, 'the worker of ' + build + ' running');
        await until(async () => (await pg.evaluate((c) => caches.open(c).then((x) => x.match('/pos.html')).then((r) => (r ? r.text() : '')), 'hg-shell-' + build)).indexOf('content="' + build + '"') > -1,
                    10000, 'the POS of ' + build + ' kept');
      }
      const watch = (pg) => { pg.vistas = []; pg.on('response', (r) => { if (/\/fotos\/|fotos-lista\.js/.test(r.url())) pg.vistas.push({ url: r.url(), sw: r.fromServiceWorker(), status: r.status() }); }); return pg; };
      /* the photo a page drew: the old board draws each photo from its one memory copy (a blob: address, C4) and names the
         address it came from in data-foto; the QR menu draws the address itself */
      const latteSrc = (pg, sel) => pg.evaluate((q) => [...document.querySelectorAll(q)].filter((r) => (r.querySelector('.nm') || {}).textContent === 'Latte')
        .map((r) => { const i = r.querySelector('img'); if (!i) return null; const d = i.getAttribute('data-foto');
          return { src: d ? new URL(d, location.href).href : i.src, ok: i.complete && i.naturalWidth > 0 }; })[0] || null, sel);
      try {
        /* publish 1: the photos copied, then pages.yml's stamp; the build is 8 hex of the commit and 4 of the list's SHA-256 */
        assert.strictEqual((await copiar(s1)).code, 0);
        const b1 = sellar(s1, COMMIT);
        assert.strictEqual(b1, COMMIT.slice(0, 8) + crypto.createHash('sha256').update(fs.readFileSync(path.join(s1, 'fotos-lista.js'))).digest('hex').slice(0, 4), 'the build pages.yml stamps');
        gw.OVERLAY.dir = s1; gw.OVERLAY.cache = 'max-age=600';
        openRegister();
        /* the till: its POS on build 1, the worker installed and its copies kept */
        ctx = await prof.open();
        let pos = await page(null, { context: ctx, login: 'cafe', lang: 'es' });
        await goto(pos, '/pos');
        await pos.waitForSelector('.pbtn', { timeout: 20000 });
        assert.strictEqual(await pos.evaluate(() => HG_VERSION.build), b1, 'version.js reads the stamped build');
        await settle(pos);
        await installed(pos, b1);
        /* on the same device, the old TV board left open on build 1 (the worker is in its path: same site) */
        const tv = watch(await page(null, { context: ctx, lang: 'es' }));
        await tv.setViewportSize({ width: 1920, height: 1080 });
        await goto(tv, '/tv.html');
        await until(async () => { const l = await latteSrc(tv, '.it'); return l && l.ok; }, 20000, 'the TV drew Latte');
        assert.ok(await tv.evaluate(() => !!navigator.serviceWorker.controller), 'the TV page is in the worker\'s scope');
        assert.strictEqual((await latteSrc(tv, '.it')).src, copiaDe(s1, P.Latte), 'Latte from publish 1\'s copy');
        /* Latte gets a new photo; publish 2 of the SAME commit: only the photo list differs */
        const g = `${id('Latte')}-1765200000000-1600x1200`, viejo = P.Latte.slice(F.PUB.length);
        F.guardar(g + '.g.jpg', F.rellenar(F.leer(viejo), F.leer(viejo).length + 777), 'image/jpeg', 31536000);
        F.guardar(g + '.t.jpg', F.rellenar(F.leer(viejo.replace('.g.', '.t.')), F.leer(viejo.replace('.g.', '.t.')).length + 777), 'image/jpeg', 31536000);
        const nuevo = F.PUB + g + '.g.jpg';
        sql(`update menu_items set photo_url = '${nuevo}' where name = 'Latte'`);
        assert.strictEqual((await copiar(s2)).code, 0);
        const b2 = sellar(s2, COMMIT);
        assert.notStrictEqual(b2, b1, 'a new photo list is a new build, even of the same commit');
        assert.ok(copiaDe(s2, nuevo) && copiaDe(s2, nuevo) !== copiaDe(s1, P.Latte), 'a new copy, under a new name');
        gw.OVERLAY.dir = s2;
        /* the TV finds the new build and reloads (version.js), then shows the new list and the new photo from the site */
        tv.vistas = [];
        await tv.evaluate(() => HG_VERSION.check().then(() => HG_VERSION.update())).catch(() => {});   /* the page reloads meanwhile */
        await until(() => tv.evaluate(() => window.HG_VERSION && HG_VERSION.build).catch(() => null).then((b) => b === b2), 15000, 'the TV on build 2');
        await until(async () => { const l = await latteSrc(tv, '.it'); return l && l.ok && l.src === copiaDe(s2, nuevo); }, 20000, 'the TV shows the new Latte from the site');
        assert.ok(await tv.evaluate((u) => !!HG_FOTOS_LISTA.fotos[u], nuevo), 'the TV holds publish 2\'s list');
        const lt = tv.vistas.filter((v) => /fotos-lista\.js/.test(v.url));
        assert.deepStrictEqual(lt.map((v) => [new URL(v.url).search, v.sw, v.status]), [['?v=' + b2, false, 200]], 'the new list asked by its build, from the site: ' + JSON.stringify(lt));
        /* a public page opened now on the device: the new list and photos */
        const qr = watch(await page(null, { context: ctx, lang: 'es', viewport: { width: 390, height: 844 } }));
        await goto(qr, '/m');
        await until(async () => (await qr.locator('#menu .it .ph img').count()) >= 5, 15000, 'the QR menu drew its photos');
        await until(async () => { const l = await latteSrc(qr, '#menu .it'); return l && l.ok; }, 15000, 'the QR menu\'s Latte loaded');
        assert.strictEqual((await latteSrc(qr, '#menu .it')).src, copiaDe(s2, nuevo.replace('.g.jpg', '.t.jpg')), 'the new Latte\'s thumbnail from the site');
        assert.strictEqual(await qr.evaluate(() => HG_VERSION.build), b2);
        const fotos = tv.vistas.concat(qr.vistas);
        assert.ok(fotos.some((v) => /\/fotos\//.test(v.url)), 'photos were seen');
        assert.deepStrictEqual(fotos.filter((v) => v.sw), [], 'no photo and no list from the worker');
        /* the POS takes build 2: its worker replaces build 1's copies, which hold only the staff pages' own files */
        await pos.evaluate(() => HG_VERSION.check().then(() => HG_VERSION.update())).catch(() => {});
        await until(() => pos.evaluate(() => window.HG_VERSION && HG_VERSION.build).catch(() => null).then((b) => b === b2), 15000, 'the POS on build 2');
        await pos.waitForSelector('#appView:not([hidden]) .pbtn', { timeout: 20000 });
        await settle(pos);
        await installed(pos, b2);
        await until(async () => JSON.stringify(await shells(pos)) === JSON.stringify(['hg-shell-' + b2]), 10000, 'build 1\'s copies deleted');
        const kept = await keptAll(pos);
        assert.ok(kept.every((p) => /^\/(pos|kitchen|time|contingencia)\.html$|^\/(config|version|keypad|login|access|lang)\.js$|^\/vendor\/supabase-js-2\.49\.1\/supabase\.js$/.test(p)),
          'the worker keeps only the staff pages\' own files, never a photo or the photo list: ' + kept.join(' '));
        assert.deepStrictEqual([].concat(pos.errors, tv.errors, qr.errors), [], 'no page errors');
        await ctx.close(); ctx = null;
        /* the till restarted with no internet: the POS of build 2 opens from the kept copy */
        ctx = await prof.open({ offline: true });
        pos = await page(null, { context: ctx, lang: 'es' });
        await goto(pos, '/pos');
        await pos.waitForSelector('#appView:not([hidden]) .pbtn', { timeout: 15000 });
        assert.strictEqual(await pos.evaluate(() => HG_VERSION.build), b2, 'the kept build is the new one');
        assert.deepStrictEqual(pos.errors, []);
      } finally {
        if (ctx) await ctx.close().catch(() => {});
        prof.remove(); gw.OVERLAY.dir = null; gw.OVERLAY.cache = null; F.limpiarStore();
        for (const s of [s1, s2]) fs.rmSync(path.dirname(s), { recursive: true, force: true });
      }
    }
  }
];
