/* Version 7 «Sitio público separado», its second part: the contract (supabase/contrato/0048_sitio_contrato.sql, applied
   by the owner only after two weeks with the pages that read the published files; docs/ACTIVACION-SITIO-PUBLICO.md).
   It takes away the visitors' (anon) SELECT on every table. Held to, on this test's database with the contract applied:
   K1 a visitor's direct read of a table is refused; with the place EMPTY every public page and both TVs still work,
      through the fixed-shape functions (a change made only in the database shows), the chat still takes a question,
      and version 3's photo copy (copiar-fotos.py) and the publisher still read what they need
   K2 with the place SET: the same, with zero table reads
   K3 the documented break: a page cached from BEFORE this version (a phone's QR menu, the old board, Screen A) cannot
      read the tables any more: the QR menu says it could not load, the home page keeps its baked-in menu, a running old
      board keeps what it shows (its old prices: it never had the freshness rule) until it is reloaded, a running Screen
      A loses its prices by the freshness rule once the menu changes; Screen B (functions only) is not affected; after a
      reload with the new pages everything works */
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
const REGLA = { cada: 1000, fresco: 3000, vencido: 6000, revisar: 250 };
const room = () => sql(`select code from rooms where number = 1`);
const precio = (pg, sel, nombre) => pg.evaluate(([sel, n]) => {
  const it = [...document.querySelectorAll(sel)].find((e) => { const x = e.querySelector('.nm'); return x && x.textContent.trim() === n; });
  if (!it) return null;
  const p = it.querySelector('.pr, .price');
  return p ? Number(p.textContent.replace(/\D/g, '')) : 0;
}, [sel, nombre]);
const visible = (pg, sel) => pg.evaluate((s) => { const e = document.querySelector(s); return !!e && !e.hidden && getComputedStyle(e).display !== 'none'; }, sel);
const A = (pg) => pg.evaluate(() => PANTALLA.info());
const B = (pg) => pg.evaluate(() => PANTALLA_B.info());
const preciosA = (pg) => pg.evaluate(() => document.querySelectorAll('#main .it .pr').length);
/* the six public pages: how each says it shows the database's own menu */
const PAGINAS = [
  { ruta: '/m.html', sel: '#menu .it', fn: ['sitio_menu'] },
  { ruta: '/', sel: '.menu-grid .mi', viewport: { width: 1280, height: 860 }, fn: ['sitio_menu'] },
  { ruta: () => '/room.html?r=' + room(), sel: '#cats .it', fn: ['sitio_menu_habitacion'] },
  { ruta: '/tv.html', sel: '.it', viewport: TV, fn: ['sitio_menu', 'sitio_tablero'] },
  { ruta: '/pantalla-menu.html?tv=menu-1', viewport: TV, tv: 'A', fn: ['sitio_menu'] },
  { ruta: '/pantalla-promos.html?tv=promos-1', viewport: TV, tv: 'B', fn: [] }
];
async function cerrada() {
  S.contrato();
  await until(async () => (await S.comoVisitante('/rest/v1/menu_items?select=id&limit=1')).status === 401, 15000, 'the tables closed to visitors');
}
async function todas(browser, lugar, precioEsperado) {
  for (const p of PAGINAS) {
    const ruta = typeof p.ruta === 'function' ? p.ruta() : p.ruta;
    const pg = await S.visita(browser, ruta, { lang: 'en', viewport: p.viewport, test: p.tv ? REGLA : undefined, lugar });
    if (p.tv === 'A') await until(async () => (await A(pg)).estado === 'al-dia', 20000, ruta + ': al día');
    else if (p.tv === 'B') await until(async () => (await B(pg)).estado === 'al-dia', 20000, ruta + ': al día');
    else await until(async () => (await precio(pg, p.sel, 'Latte')) === precioEsperado, 15000, ruta + ': the database\'s price');
    await S.sleep(1500);
    if (lugar !== false) assert.deepStrictEqual(S.tablas(pg), [], ruta + ': no table read');
    else for (const f of p.fn) assert.ok(S.funciones(pg).includes(f), ruta + ': the table refused, then ' + f + ': ' + S.funciones(pg).join(' '));
    assert.deepStrictEqual(pg.errors, [], ruta);
    await pg.context().close();
  }
}

module.exports.tests = [
  {
    name: 'K1 the contract, place empty: a direct table read refused; every public page and both TVs work through the functions; the chat, version 3\'s photo copy and the publisher too',
    run: async ({ browser }) => {
      S.pantallas();
      await cerrada();
      for (const t of ['menu_items', 'menu_categories', 'board_settings', 'board_group_slides', 'app_settings', 'chat_questions']) {
        const r = await S.comoVisitante('/rest/v1/' + t + '?select=*&limit=1');
        assert.strictEqual(r.status, 401, t + ': ' + JSON.stringify(r.body));
      }
      sql(`update menu_items set price_crc = 2678, available = true where name = 'Latte'`);   /* only in the database */
      await todas(browser, false, 2678);
      /* the chat still takes a question (an insert, no read back) */
      const chat = await S.comoVisitante('/rest/v1/chat_questions', { method: 'POST', headers: { 'Content-Type': 'application/json', Prefer: 'return=minimal' },
        body: JSON.stringify({ message: '¿Tienen leche de almendra?', matched: false, answered: false, lang: 'es', session: 'prueba-482' }) });
      assert.strictEqual(chat.status, 201, JSON.stringify(chat.body));
      /* version 3's photo copy at publish time reads the menu through its function */
      F.limpiarStore();
      const pg0 = await S.visita(browser, '/robots.txt', { lugar: false });
      const base = await F.dibujar(pg0, { w: 120, h: 90, ruido: 0.3 });
      await pg0.context().close();
      const g = sql(`select id from menu_items where name = 'Latte'`) + '-1765000000000-1600x1200';
      F.guardar(g + '.g.jpg', F.rellenar(base, 40000), 'image/jpeg', 31536000);
      F.guardar(g + '.t.jpg', F.rellenar(base, 9000), 'image/jpeg', 31536000);
      sql(`update menu_items set photo_url = '${F.PUB + g}.g.jpg' where name = 'Latte'`);
      const d = fs.mkdtempSync(path.join(os.tmpdir(), 'canopy-contrato-fotos-')), s = path.join(d, 'sitio');
      fs.mkdirSync(path.join(s, 'assets'), { recursive: true });
      fs.writeFileSync(path.join(s, 'assets', 'logo.png'), Buffer.from('logo'));
      fs.writeFileSync(path.join(s, 'fotos-lista.js'), fs.readFileSync(path.join(ROOT, 'website/fotos-lista.js')));
      fs.writeFileSync(path.join(d, 'ASSETS.md'), '| Deploy path | Source URL |\n|---|---|\n| assets/logo.png (the logo) | https://cdn.prueba.invalid/logo.png |\n');
      try {
        const c = await new Promise((ok) => execFile('python3', [path.join(ROOT, 'tools/fotos/copiar-fotos.py'), '--sitio', s, '--supabase', S.API, '--clave', S.KEY,
          '--assets-md', path.join(d, 'ASSETS.md'), '--version', 'v2026.12.09-1', '--resumen', path.join(d, 'resumen.md')], { encoding: 'utf8' },
          (e, out, err) => ok({ code: e ? e.code : 0, out: out + err })));
        assert.strictEqual(c.code, 0, c.out);
        const v3 = JSON.parse(fs.readFileSync(path.join(s, 'fotos', 'manifest.json'), 'utf8')).fotos;
        assert.ok(v3[F.PUB + g + '.g.jpg'] && v3[F.PUB + g + '.t.jpg'], 'Latte copied: ' + Object.keys(v3).join(' '));
        /* the publisher reads one function: the contract changes nothing for it */
        const lugar = S.nuevoLugar();
        const r = await S.publicar(lugar);
        assert.strictEqual(r.code, 0, r.out);
        assert.ok(S.manifiesto(lugar).archivos.menu);
      } finally { S.cerrarLugar(); F.limpiarStore(); }
    }
  },
  {
    name: 'K2 the contract, place set: every public page and both TVs with zero table reads; a change made after the publish still shows',
    run: async ({ browser }) => {
      S.pantallas();
      await cerrada();
      const lugar = S.nuevoLugar();
      try {
        sql(`update menu_items set price_crc = 2345, available = true where name = 'Latte'`);
        assert.strictEqual((await S.publicar(lugar)).code, 0);
        await todas(browser, undefined, 2345);
        sql(`update menu_items set price_crc = 2789 where name = 'Latte'`);   /* the publisher has not run since */
        await todas(browser, undefined, 2789);
      } finally { S.cerrarLugar(); }
    }
  },
  {
    name: 'K3 the documented break: pages cached from before this version fail as documented once the contract is applied; a reload with the new pages fixes them',
    run: async ({ browser }) => {
      S.pantallas();
      sql(`update menu_items set price_crc = 2345, available = true where name = 'Latte'`);
      gw.OVERLAY.dir = S.paginasViejas(['m.html', 'index.html', 'room.html', 'tv.html', 'pantalla-menu.html', 'pantalla-promos.html']);
      try {
        /* the TVs already running the old pages when the owner applies the contract */
        const tb = await S.visita(browser, '/tv.html', { viewport: TV, test: { cada: 1000 }, lugar: false });
        const a = await S.visita(browser, '/pantalla-menu.html?tv=menu-1', { viewport: TV, test: REGLA, lugar: false });
        const b = await S.visita(browser, '/pantalla-promos.html?tv=promos-1', { viewport: TV, test: REGLA, lugar: false });
        await until(async () => (await precio(tb, '.it', 'Latte')) === 2345, 15000, 'old board: drawn');
        await until(async () => (await A(a)).estado === 'al-dia' && (await B(b)).estado === 'al-dia', 20000, 'old Screens A and B al día');
        assert.strictEqual(await tb.evaluate(() => typeof window.HG_SITIO), 'undefined', 'these are the old pages');
        await cerrada();
        /* nothing changed yet: their stamp (a function) still confirms what they show */
        await S.sleep(4000);
        assert.strictEqual((await A(a)).estado, 'al-dia');
        /* the menu changes: the old pages cannot download it any more */
        sql(`update menu_items set price_crc = 2890 where name = 'Latte'`);
        await until(async () => (await A(a)).estado === 'sin-verificar', 15000, 'old Screen A: ages to sin verificar');
        assert.strictEqual(await preciosA(a), 0, 'old Screen A: no price');
        await S.sleep(2500);
        assert.strictEqual(await precio(tb, '.it', 'Latte'), 2345, 'old board: keeps its old price until reloaded (it never had the freshness rule)');
        assert.ok(tb.pedidos.some((x) => x.que === 'tabla:menu_categories' && x.metodo === 'GET'), 'old board: still asking the tables');
        assert.strictEqual((await B(b)).estado, 'al-dia', 'old Screen B: functions only, not affected');
        /* phones and the room page cached from before */
        let pg = await S.visita(browser, '/m.html', { lang: 'en', lugar: false });
        await until(() => visible(pg, '#failed'), 20000, 'old QR menu: could not load');
        await pg.context().close();
        pg = await S.visita(browser, '/', { lang: 'en', viewport: { width: 1280, height: 860 }, lugar: false });
        await S.sleep(2500);
        assert.strictEqual(await precio(pg, '.menu-grid .mi', 'Latte'), 2200, 'old home page: its baked-in menu');
        await pg.context().close();
        pg = await S.visita(browser, '/room.html?r=' + room(), { lang: 'en', lugar: false });
        await until(() => visible(pg, '#menuView'), 15000, 'old room page: the card accepted');
        await S.sleep(1500);
        assert.strictEqual(await pg.locator('#cats .it').count(), 0, 'old room page: no menu');
        await pg.context().close();
        /* the owner reloads the TVs (step in the guide): the new pages */
        gw.OVERLAY.dir = null;
        for (const x of [tb, a, b]) await x.reload({ waitUntil: 'domcontentloaded' });
        await until(async () => (await precio(tb, '.it', 'Latte')) === 2890, 15000, 'reloaded old board: the new price');
        await until(async () => (await A(a)).estado === 'al-dia' && (await preciosA(a)) > 0, 20000, 'reloaded Screen A: al día with prices');
        await until(async () => (await B(b)).estado === 'al-dia', 20000, 'reloaded Screen B');
        for (const x of [tb, a, b]) { assert.deepStrictEqual(x.errors, []); await x.context().close(); }
        pg = await S.visita(browser, '/m.html', { lang: 'en', lugar: false });
        await until(async () => (await precio(pg, '#menu .it', 'Latte')) === 2890, 15000, 'new QR menu');
        await pg.context().close();
      } finally { gw.OVERLAY.dir = null; }
    }
  }
];
