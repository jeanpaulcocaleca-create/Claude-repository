/* Version 7 «Sitio público separado» (docs/ACTIVACION-SITIO-PUBLICO.md, migration 0047): the publisher
   (ops/publicador/publicar.py, run here against the stand-in exactly as its scheduled workflow runs it) puts the menu, the
   old board, each TV's data and the photos in a separate place; the six public pages, with that place set in config.js,
   read the published files and ask the database one small question: the home page, the QR menu and the room page
   rpc/sitio_menu (sitio_menu_habitacion) with the stamp of the copy they have (one request per visit: review
   2026-12-10), the TVs the live read rpc/sitio_vivo. Held to:
   P1 static source: the home page, the QR menu, the room page, the old TV board and both TV pages make ZERO table reads;
      the only database calls are that one question (and room_lookup on the room page); what they show is the published
      copy
   P2 a stopped (stale) publisher: a price changed after the publish is shown at once, from the fixed-shape function
      (sitio_menu), never from the tables nor the old copy; the next publish is used again
   P3 sold out after the publish: hidden at once, while the copy is still used (availability comes with the answer)
   P4 the photos: version 3's own copies on the site come first, a photo newer than that publish comes from the
      publisher's copy, and nothing is asked of Supabase's Storage
   P5 with the place empty (today): every page reads exactly as before (the tables), nothing is asked of the place */
'use strict';
const assert = require('assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFile } = require('child_process');
const { until, sql, ROOT } = require('../lib');
const gw = require('../gateway');
const S = require('../sitio-prueba');
const F = S.F;

const TV = { width: 1920, height: 1080 };
const T = { cada: 1500, revisar: 250 };
const room = () => sql(`select code from rooms where number = 1`);
/* the price a page shows for a product (its .nm), digits only; null: not on the page */
const precio = (pg, sel, nombre) => pg.evaluate(([sel, n]) => {
  const it = [...document.querySelectorAll(sel)].find((e) => { const x = e.querySelector('.nm'); return x && x.textContent.trim() === n; });
  if (!it) return null;
  const p = it.querySelector('.pr, .price');
  return p ? Number(p.textContent.replace(/\D/g, '')) : 0;
}, [sel, nombre]);
const PAGINAS = [
  { ruta: '/m.html', sel: '#menu .it', lang: 'en', fn: 'sitio_menu' },
  { ruta: '/', sel: '.menu-grid .mi', lang: 'en', viewport: { width: 1280, height: 860 }, fn: 'sitio_menu' },
  { ruta: () => '/room.html?r=' + room(), sel: '#cats .it', lang: 'en', extra: ['room_lookup'], fn: 'sitio_menu_habitacion' },
  { ruta: '/tv.html', sel: '.it', viewport: TV, publico: () => window.TABLERO.publico() },
  { ruta: '/pantalla-menu.html?tv=menu-1', viewport: TV, test: T, publico: () => window.PANTALLA.info().publico },
  { ruta: '/pantalla-promos.html?tv=promos-1', viewport: TV, test: T, publico: () => window.PANTALLA_B.info().publico }
];
const pub = (pg, p) => pg.evaluate(p.publico || (() => window.HG_SITIO.info()));
/* the database questions a public page asked for its menu (one per visit, whatever the state) */
const preguntas = (pg) => pg.pedidos.filter((x) => /^rpc:sitio_menu/.test(x.que)).length;
/* until(), and when it times out, what the page did (its calls, the place's files, its errors) */
async function esperar(pg, fn, ms, what) {
  try { return await until(fn, ms, what); }
  catch (e) {
    let i = null; try { i = await pg.evaluate(() => window.HG_SITIO && HG_SITIO.info()); } catch (x) {}
    throw new Error(e.message + ' ' + JSON.stringify({ sitio: i, funciones: S.funciones(pg), tablas: S.tablas(pg), lugar: S.delLugar(pg), errores: pg.errors }));
  }
}

module.exports.tests = [
  {
    name: 'P1 static source: all six public pages read the published files and only one question (sitio_menu on the menu pages, sitio_vivo on the TVs); zero table reads',
    run: async ({ browser }) => {
      S.pantallas();
      sql(`update menu_items set price_crc = 2345, available = true where name = 'Latte'`);
      const lugar = S.nuevoLugar();
      try {
        const r = await S.publicar(lugar);
        assert.strictEqual(r.code, 0, r.out);
        const m = S.manifiesto(lugar);
        assert.ok(m.archivos.menu && m.archivos.tablero && m.archivos.pantallas['menu-1'] && m.archivos.pantallas['promos-1'], JSON.stringify(m.archivos));
        for (const p of PAGINAS) {
          const ruta = typeof p.ruta === 'function' ? p.ruta() : p.ruta;
          const pg = await S.visita(browser, ruta, { lang: p.lang, viewport: p.viewport, test: p.test });
          if (ruta.startsWith('/pantalla-menu')) {
            await esperar(pg, async () => { const i = await pg.evaluate(() => PANTALLA.info()); return i.estado === 'al-dia' && i.sitio === 'copia'; }, 20000, ruta + ': al día from the copy');
          } else if (ruta.startsWith('/pantalla-promos')) {
            await esperar(pg, async () => { const i = await pg.evaluate(() => PANTALLA_B.info()); return i.estado === 'al-dia' && i.sello.sitio === 'copia'; }, 20000, ruta + ': al día from the copy');
          } else {
            await esperar(pg, async () => (await pub(pg, p)).copias >= (ruta === '/tv.html' ? 2 : 1), 20000, ruta + ': the copy used');
            if (ruta !== '/tv.html') await esperar(pg, async () => (await precio(pg, p.sel, 'Latte')) === 2345, 10000, ruta + ': the published price shown');
          }
          await S.sleep(ruta.startsWith('/pantalla') ? 4000 : 1500);   /* the TVs: a few more cycles */
          assert.deepStrictEqual(S.tablas(pg), [], ruta + ': no table read');
          assert.deepStrictEqual(S.funciones(pg), [p.fn || 'sitio_vivo'].concat(p.extra || []).sort(), ruta + ': only its one question');
          if (p.fn) assert.strictEqual(preguntas(pg), 1, ruta + ': ONE question to the database for the menu');
          const vistos = S.delLugar(pg);
          assert.ok(vistos.includes('/manifiesto.json'), ruta + ': the manifest: ' + vistos.join(' '));
          assert.ok(vistos.some((v) => /^\/datos\/(menu|tablero|pantalla)/.test(v)), ruta + ': a published part: ' + vistos.join(' '));
          assert.deepStrictEqual(pg.errors, [], ruta);
          assert.strictEqual(pg.supabaseHits, 0);
          await pg.context().close();
        }
      } finally { S.cerrarLugar(); }
    }
  },
  {
    name: 'P2 a stopped publisher: a price changed after the publish shows at once from sitio_menu (never the tables, never the old copy); the next publish is used again',
    run: async ({ browser }) => {
      S.pantallas();
      sql(`update menu_items set price_crc = 2345, available = true where name = 'Latte'`);
      const lugar = S.nuevoLugar();
      try {
        assert.strictEqual((await S.publicar(lugar)).code, 0);
        sql(`update menu_items set price_crc = 2456 where name = 'Latte'`);   /* after the publish: the copy is old */
        for (const p of PAGINAS.slice(0, 3)) {
          const ruta = typeof p.ruta === 'function' ? p.ruta() : p.ruta;
          const pg = await S.visita(browser, ruta, { lang: p.lang, viewport: p.viewport });
          await esperar(pg, async () => (await precio(pg, p.sel, 'Latte')) === 2456, 15000, ruta + ': the new price');
          await S.sleep(800);
          assert.deepStrictEqual(S.tablas(pg), [], ruta + ': no table read');
          const f = S.funciones(pg);
          assert.deepStrictEqual(f, [p.fn].concat(p.extra || []).sort(), ruta + ': the function: ' + f.join(' '));
          assert.strictEqual(preguntas(pg), 1, ruta + ': the same one question brought the new menu (no second request)');
          const i = await pub(pg, p);
          assert.strictEqual(i.copias, 0, ruta + ': the old copy never used');
          assert.strictEqual(i.ultimo, 'funcion');
          assert.deepStrictEqual(pg.errors, [], ruta);
          await pg.context().close();
        }
        /* the TVs: the menu from the function; the old board's settings and slides (no price in them) still from the copy */
        const a = await S.visita(browser, '/pantalla-menu.html?tv=menu-1', { viewport: TV, test: T });
        await esperar(a, async () => { const i = await a.evaluate(() => PANTALLA.info()); return i.estado === 'al-dia' && i.sitio === 'funcion'; }, 20000, 'Screen A: al día from the function');
        const tb = await S.visita(browser, '/tv.html', { viewport: TV });
        await esperar(tb, async () => S.funciones(tb).includes('sitio_menu') && (await tb.evaluate(() => TABLERO.publico().copias)) >= 1, 20000, 'old board: the menu from the function, its slides from the copy');
        await S.sleep(1000);
        assert.ok(!S.funciones(tb).includes('sitio_tablero'), S.funciones(tb).join(' '));
        for (const pg of [a, tb]) {
          assert.deepStrictEqual(S.tablas(pg), [], 'TVs: no table read');
          assert.deepStrictEqual(pg.errors, []);
          await pg.context().close();
        }
        /* the publisher runs again: its copy is the database again, and is used */
        const r2 = await S.publicar(lugar);
        assert.strictEqual(r2.code, 0, r2.out);
        const pg = await S.visita(browser, '/m.html', { lang: 'en' });
        await esperar(pg, async () => (await precio(pg, '#menu .it', 'Latte')) === 2456, 15000, 'the republished price');
        assert.deepStrictEqual(S.funciones(pg), ['sitio_menu']);
        assert.strictEqual(preguntas(pg), 1);
        assert.ok((await pg.evaluate(() => HG_SITIO.info().copias)) >= 1);
        await pg.context().close();
      } finally { S.cerrarLugar(); }
    }
  },
  {
    name: 'P3 sold out after the publish: hidden at once on every page while the copy is still used; back on sale, shown again',
    run: async ({ browser }) => {
      S.pantallas();
      sql(`update menu_items set available = true where name = 'Latte'`);
      const lugar = S.nuevoLugar();
      try {
        assert.strictEqual((await S.publicar(lugar)).code, 0);
        sql(`update menu_items set available = false where name = 'Latte'`);
        for (const p of PAGINAS.slice(0, 3)) {
          const ruta = typeof p.ruta === 'function' ? p.ruta() : p.ruta;
          const pg = await S.visita(browser, ruta, { lang: p.lang, viewport: p.viewport });
          await esperar(pg, async () => (await pub(pg, p)).copias >= 1 && (await precio(pg, p.sel, 'Cappuccino')) > 0, 15000, ruta + ': the copy shown');
          assert.strictEqual(await precio(pg, p.sel, 'Latte'), null, ruta + ': sold out, not shown');
          assert.deepStrictEqual(S.funciones(pg), [p.fn].concat(p.extra || []).sort(), ruta + ': one question, the copy used');
          assert.strictEqual(preguntas(pg), 1, ruta + ': one question');
          await pg.context().close();
        }
        const a = await S.visita(browser, '/pantalla-menu.html?tv=menu-1', { viewport: TV, test: T });
        await esperar(a, async () => { const i = await a.evaluate(() => PANTALLA.info()); return i.estado === 'al-dia' && i.sitio === 'copia'; }, 20000, 'Screen A: al día from the copy');
        const nombres = () => a.evaluate(() => [...document.querySelectorAll('#main .it .es')].map((e) => e.textContent.trim()));
        assert.ok(!(await nombres()).includes('Latte'), 'Screen A: Latte hidden (sold out)');
        /* back on sale: the live read's list changes, the same copy shows it again */
        sql(`update menu_items set available = true where name = 'Latte'`);
        await esperar(a, async () => (await nombres()).includes('Latte'), 15000, 'Screen A: Latte back');
        assert.deepStrictEqual(S.tablas(a), []);
        assert.ok(!S.funciones(a).includes('sitio_menu'), 'still the copy: ' + S.funciones(a).join(' '));
        await a.context().close();
        const pg = await S.visita(browser, '/m.html', { lang: 'en' });
        await esperar(pg, async () => (await precio(pg, '#menu .it', 'Latte')) > 0, 15000, 'the QR menu: Latte back');
        assert.deepStrictEqual(S.funciones(pg), ['sitio_menu']);
        assert.ok((await pg.evaluate(() => HG_SITIO.info().copias)) >= 1, 'the copy used');
        await pg.context().close();
      } finally { S.cerrarLugar(); }
    }
  },
  {
    name: 'P4 photos: the site\'s own copies (version 3) first, a newer photo from the publisher\'s copy, nothing from Supabase Storage',
    run: async ({ browser }) => {
      F.limpiarStore();
      const pg0 = await S.visita(browser, '/robots.txt', { lugar: false });
      const base = await F.dibujar(pg0, { w: 120, h: 90, ruido: 0.3 });
      await pg0.context().close();
      const id = (n) => sql(`select id from menu_items where name = '${n}'`);
      const foto = (n, t) => {
        const g = `${id(n)}-${t}-1600x1200`;
        F.guardar(g + '.g.jpg', F.rellenar(base, 50000 + t % 997), 'image/jpeg', 31536000);
        F.guardar(g + '.t.jpg', F.rellenar(base, 12000 + t % 991), 'image/jpeg', 31536000);
        sql(`update menu_items set photo_url = '${F.PUB + g}.g.jpg', available = true where name = '${n}'`);
        return F.PUB + g + '.g.jpg';
      };
      const latte = foto('Latte', 1765000000000);
      /* version 3: the site's publish copies the photos it knows (tools/fotos/copiar-fotos.py), laid over website/ */
      const d = fs.mkdtempSync(path.join(os.tmpdir(), 'canopy-sitio-fotos-')), s = path.join(d, 'sitio');
      fs.mkdirSync(path.join(s, 'assets'), { recursive: true });
      fs.writeFileSync(path.join(s, 'assets', 'logo.png'), Buffer.from('logo'));
      fs.writeFileSync(path.join(s, 'fotos-lista.js'), fs.readFileSync(path.join(ROOT, 'website/fotos-lista.js')));
      fs.writeFileSync(path.join(d, 'ASSETS.md'), '| Deploy path | Source URL |\n|---|---|\n| assets/logo.png (the logo) | https://cdn.prueba.invalid/logo.png |\n');
      const c = await new Promise((ok) => execFile('python3', [path.join(ROOT, 'tools/fotos/copiar-fotos.py'), '--sitio', s, '--supabase', S.API, '--clave', S.KEY,
        '--assets-md', path.join(d, 'ASSETS.md'), '--version', 'v2026.12.09-1', '--resumen', path.join(d, 'resumen.md')], { encoding: 'utf8' },
        (e, out, err) => ok({ code: e ? e.code : 0, out: out + err })));
      assert.strictEqual(c.code, 0, c.out);
      const v3 = JSON.parse(fs.readFileSync(path.join(s, 'fotos', 'manifest.json'), 'utf8')).fotos;
      assert.ok(v3[latte], 'version 3 listed Latte');
      const mocha = foto('Mocha', 1765100000000);   /* newer than the site's publish */
      const lugar = S.nuevoLugar();
      gw.OVERLAY.dir = s; gw.OVERLAY.cache = 'max-age=600';
      try {
        const r = await S.publicar(lugar);
        assert.strictEqual(r.code, 0, r.out);
        const lista = JSON.parse(fs.readFileSync(path.join(lugar, S.manifiesto(lugar).archivos.fotos), 'utf8')).fotos;
        assert.ok(lista[mocha] && lista[latte], 'the publisher copied both photos');
        for (const [ruta, sel, vp] of [['/m.html', '#menu .it .ph img', null], ['/tv.html', '.it img.ph', TV]]) {
          const pg = await S.visita(browser, ruta, { lang: 'en', viewport: vp });
          await esperar(pg, async () => (await pg.locator(sel).count()) >= 2, 15000, ruta + ': photos drawn');
          for (const im of await pg.locator(sel).all()) await im.scrollIntoViewIfNeeded({ timeout: 1000 }).catch(() => {});
          const de = (lst, u) => lst[u] ? lst[u].ruta : null;
          const esperado = ruta === '/tv.html'
            ? { latte: S.SITE + '/' + de(v3, latte), mocha: S.LUGAR + '/' + de(lista, mocha) }
            : { latte: S.SITE + '/' + de(v3, latte.replace('.g.jpg', '.t.jpg')), mocha: S.LUGAR + '/' + de(lista, mocha.replace('.g.jpg', '.t.jpg')) };
          await esperar(pg, async () => {
            const srcs = await pg.$$eval(sel, (l) => l.map((i) => i.dataset.foto ? new URL(i.dataset.foto, location.href).href : i.src));
            return srcs.includes(esperado.latte) && srcs.includes(esperado.mocha);
          }, 15000, ruta + ': Latte from the site, Mocha from the publisher');
          await S.sleep(1000);
          const storage = pg.pedidos.filter((p) => p.url.startsWith(F.PUB)).map((p) => p.url);
          assert.deepStrictEqual(storage, [], ruta + ': nothing from Supabase Storage');
          assert.deepStrictEqual(S.tablas(pg), [], ruta);
          assert.deepStrictEqual(pg.errors, [], ruta);
          await pg.context().close();
        }
      } finally { gw.OVERLAY.dir = null; gw.OVERLAY.cache = null; S.cerrarLugar(); F.limpiarStore(); }
    }
  },
  {
    name: 'P5 the place empty (today): every page reads the tables as before and asks nothing of the place nor of sitio_vivo',
    run: async ({ browser }) => {
      S.pantallas();
      const lugar = S.nuevoLugar();
      try {
        assert.strictEqual((await S.publicar(lugar)).code, 0);   /* even with a copy published somewhere */
        for (const p of PAGINAS) {
          const ruta = typeof p.ruta === 'function' ? p.ruta() : p.ruta;
          const pg = await S.visita(browser, ruta, { lang: p.lang, viewport: p.viewport, test: p.test, lugar: false });
          if (ruta.startsWith('/pantalla-menu')) await esperar(pg, async () => (await pg.evaluate(() => PANTALLA.info())).estado === 'al-dia', 20000, ruta);
          else if (ruta.startsWith('/pantalla-promos')) await esperar(pg, async () => (await pg.evaluate(() => PANTALLA_B.info())).estado === 'al-dia', 20000, ruta);
          else await esperar(pg, async () => S.tablas(pg).length > 0, 15000, ruta + ': the tables read as before');
          await S.sleep(1000);
          assert.deepStrictEqual(S.delLugar(pg), [], ruta + ': nothing asked of the place');
          assert.ok(!S.funciones(pg).some((f) => f.startsWith('sitio_')), ruta + ': ' + S.funciones(pg).join(' '));
          assert.strictEqual(await pg.evaluate(() => HG_SITIO.activo), false);
          assert.deepStrictEqual(pg.errors, [], ruta);
          await pg.context().close();
        }
      } finally { S.cerrarLugar(); }
    }
  }
];
