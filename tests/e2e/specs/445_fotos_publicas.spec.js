/* Version 3 «Fotos públicas fuera de la cuota de las cajas» (docs/ACTIVACION-FOTOS.md): at publish time
   tools/fotos/copiar-fotos.py (pages.yml) copies every public photo into the site with its list (fotos/manifest.json and
   fotos-lista.js); the QR menu, the home page, the room page, the old TV board and both TV pages show a listed photo only
   from the site (zero requests to Supabase), and a listed copy that fails shows no photo (never Supabase); a photo newer
   than the last publish still comes from Supabase, its thumbnail first; the TVs download each photo once over a long run,
   also without an HTTP cache; during an outage the script keeps the copies already published and never writes an empty
   list; the Menu Manager says how many photos wait for the next publish. Here the published copy is a folder laid over
   website/ by the stand-in (gateway OVERLAY), as GitHub Pages would serve it. */
'use strict';
const assert = require('assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const http = require('http');
const crypto = require('crypto');
const { execFile } = require('child_process');
const { page, goto, until, sql, ROOT } = require('../lib');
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
function nuevoSitio() {
  const d = fs.mkdtempSync(path.join(os.tmpdir(), 'canopy-fotos-')), s = path.join(d, 'sitio');
  fs.mkdirSync(path.join(s, 'assets'), { recursive: true });
  fs.writeFileSync(path.join(s, 'assets', 'logo.png'), Buffer.from('logo de la marca'));
  return s;
}
const lista = (s) => JSON.parse(fs.readFileSync(path.join(s, 'fotos', 'manifest.json'), 'utf8'));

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
  if (opts.sinCache) { const c = await pg.context().newCDPSession(pg); await c.send('Network.enable'); await c.send('Network.setCacheDisabled', { cacheDisabled: true }); }
  pg.pedidas = [];
  pg.on('request', (r) => { const u = r.url(); if (/\/storage\/v1\/object\/|\/fotos\//.test(u)) pg.pedidas.push(u); });
  await goto(pg, ruta);
  return pg;
}
const deSupabase = (pg) => [...new Set(pg.pedidas.filter((u) => u.startsWith(F.PUB)))];
const delSitio = (pg) => pg.pedidas.filter((u) => u.startsWith(SITE + '/fotos/'));
function copiaDe(s, url) { const e = lista(s).fotos[url]; return e ? SITE + '/' + e.ruta : null; }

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
            await until(() => pg.evaluate((q) => [...document.querySelectorAll(q)].filter((i) => /\/fotos\//.test(i.src)).every((i) => i.complete && i.naturalWidth > 0), sel), 10000, ruta + ': the copies loaded');
            const srcs = await pg.$$eval(sel, (l) => l.map((i) => i.src));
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
    name: 'C4: the three TV pages download each photo once over a long run, without an HTTP cache too (the old TV board keeps one image per address for its board and slides; the trap of thumbnails on the board, large files on the slides, is not there)',
    run: async ({ browser }) => {
      await preparar(browser);
      const s = nuevoSitio();
      try {
        assert.strictEqual((await copiar(s)).code, 0);
        gw.OVERLAY.dir = s; gw.OVERLAY.cache = 'max-age=600';
        for (const [ruta, ms] of [['/tv.html', 60000], ['/pantalla-promos.html?tv=promos-1', 70000], ['/pantalla-menu.html?tv=menu-1', 75000]]) {
          const pg = await visita(browser, ruta, { viewport: { width: 1920, height: 1080 }, sinCache: true });
          await new Promise((r) => setTimeout(r, ms));
          const veces = {};
          pg.pedidas.forEach((u) => { veces[u] = (veces[u] || 0) + 1; });
          assert.ok(Object.keys(veces).length >= (ruta.includes('menu-1') ? 3 : 4), ruta + ': its photos were shown: ' + JSON.stringify(veces));
          assert.deepStrictEqual(Object.entries(veces).filter(([, n]) => n > 1), [], ruta + ': each photo downloaded once in ' + ms / 1000 + ' s: ' + JSON.stringify(veces));
          assert.deepStrictEqual(deSupabase(pg), [], ruta + ': nothing from Supabase');
          if (ruta === '/tv.html') assert.ok(await pg.evaluate(() => Object.keys(window.VIVAS).length) >= 5, 'one image kept per address');
          assert.deepStrictEqual(pg.errors, [], ruta);
          await pg.context().close();
        }
      } finally { gw.OVERLAY.dir = null; gw.OVERLAY.cache = null; F.limpiarStore(); }
    }
  },
  {
    name: 'C5: a publish during an outage: the menu unreadable (no answer) or empty, the copies already published are kept, each checked, and the summary says so; with nothing to keep the script stops (exit 2) and writes nothing; one photo that cannot be downloaded keeps its earlier copy',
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
        /* nothing to keep: no list at all, exit code 2, the publish stops */
        const s4 = nuevoSitio(), r4 = await copiar(s4, ['--supabase', 'http://127.0.0.1:' + vacio.address().port]);
        assert.strictEqual(r4.code, 2, r4.out);
        assert.ok(!fs.existsSync(path.join(s4, 'fotos-lista.js')) && !fs.existsSync(path.join(s4, 'fotos')), 'nothing written');
        assert.match(r4.out, /::error::Fotos: el menú llegó vacío y el sitio publicado no tiene copias que reutilizar: no se publica una lista vacía\. Nada se publicó\./);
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
    name: 'C6: the Menu Manager says how many menu photos wait for the next publish to be copied, in Spanish, in its photo card',
    run: async ({ browser }) => {
      await preparar(browser);
      const s = nuevoSitio();
      try {
        const pg = await page(browser, { login: 'owner', aal: 'aal2', lang: 'es' });
        await goto(pg, '/admin');
        await until(async () => (await pg.textContent('#publishWait')) === 'Fotos del menú que siguen saliendo de Supabase hasta que la próxima publicación las copie al sitio: 6.',
                    15000, 'before any publish: the six Supabase photos wait, in Spanish');
        assert.strictEqual((await copiar(s)).code, 0);
        gw.OVERLAY.dir = s;
        await pg.reload();
        await until(async () => (await pg.textContent('#publishWait')) === 'Todas las fotos del menú están copiadas en el sitio.', 15000, 'all copied');
        sql(`update menu_items set photo_url = '${F.PUB}${id('Mocha')}-1765200000000-1600x1200.g.jpg' where name = 'Mocha'`);
        await pg.reload();
        await until(async () => /^Fotos del menú que siguen saliendo de Supabase .*: 1\.$/.test(await pg.textContent('#publishWait')), 15000, 'one new photo waits');
        assert.deepStrictEqual(pg.errors, []);
      } finally { gw.OVERLAY.dir = null; F.limpiarStore(); }
    }
  }
];
