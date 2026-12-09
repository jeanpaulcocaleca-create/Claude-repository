/* Version 7 «Sitio público separado» (docs/ACTIVACION-SITIO-PUBLICO.md), the guarantees added after its review
   (2026-12-09), with the published place set unless said otherwise. Held to:
   R1 the place is checked, not trusted: a published part whose text was changed under its own stamp is refused by every
      page (the SHA-256 of its text, computed in the browser, is not the live stamp): the QR menu and Screen A read the
      function instead, show the database's name and price, and count the refusal; during an outage that part is not
      shown either (it is not what its own stamp says)
   R2 a price changed and changed back WHILE a TV downloads from a function (A→B→A: the content stamp is the same before
      and after) never stays on screen as «al día»: on Screen A, Screen B and the old board, each holds a stamp only
      when what it downloaded carries it (version 4's rule, docs/PANTALLAS.md §4.4)
   R3 a refusal of the café's system is not a bad card: the room page shows its outage view for 402 (the November
      restriction), 429 and 401, with the place empty and set; only room_lookup's own {ok:false} says «not valid»; the
      QR menu shows the dated copy and Screen A the names only on a 402
   R4 only the live read failing (the database otherwise fine): the QR menu shows the database's price from sitio_menu
      (no stale copy), the home and room pages read the functions, never the tables; the room code goes in a POST body,
      never in an address
   R5 the unconfirmed copy: none older than 3 days; a long-open QR menu uses the newest manifest of the place, not the
      one it saw first; and which copy is newer is decided on the server's clock (a phone whose clock runs hours ahead
      still gets the newer published copy) */
'use strict';
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const { until, sql } = require('../lib');
const S = require('../sitio-prueba');

const TV = { width: 1920, height: 1080 };
const REGLA = { cada: 1000, fresco: 3000, vencido: 6000, revisar: 250 };
const room = () => sql(`select code from rooms where number = 1`);
const visible = (pg, sel) => pg.evaluate((s) => { const e = document.querySelector(s); return !!e && !e.hidden && getComputedStyle(e).display !== 'none'; }, sel);
const precio = (pg, sel, nombre) => pg.evaluate(([sel, n]) => {
  const it = [...document.querySelectorAll(sel)].find((e) => { const x = e.querySelector('.nm'); return x && x.textContent.trim() === n; });
  if (!it) return null;
  const p = it.querySelector('.pr, .price');
  return p ? Number(p.textContent.replace(/\D/g, '')) : 0;
}, [sel, nombre]);
const A = (pg) => pg.evaluate(() => PANTALLA.info());
const B = (pg) => pg.evaluate(() => PANTALLA_B.info());
const preciosA = (pg) => pg.evaluate(() => [...document.querySelectorAll('#main .page .it .pr')].map((e) => Number(e.textContent.replace(/\D/g, '')) || 0));
const precioDe = (nombre) => Number(sql(`select price_crc from menu_items where name = '${nombre}'`));
const conLetras = (pg, txt) => pg.evaluate((t) => document.body.innerText.includes(t), txt);

/* a published part's file rewritten in place: its text changed, its stamp (and its name) left as they were */
function forjar(lugar, ruta, cambiar) {
  const f = path.join(lugar, ruta), o = JSON.parse(fs.readFileSync(f, 'utf8'));
  const d = JSON.parse(o.texto);
  cambiar(d);
  o.texto = JSON.stringify(d);
  fs.writeFileSync(f, JSON.stringify(o));
}

module.exports.tests = [
  {
    name: 'R1 a part changed in the place under its own stamp is refused by every page: the database\'s name and price, from the function',
    run: async ({ browser, setFault }) => {
      S.pantallas();
      sql(`update menu_items set price_crc = 2345, available = true where name = 'Latte'`);
      const lugar = S.nuevoLugar();
      try {
        assert.strictEqual((await S.publicar(lugar)).code, 0);
        const m = S.manifiesto(lugar);
        forjar(lugar, m.archivos.menu, (menu) => menu.forEach((c) => c.menu_items.forEach((i) => { if (i.name === 'Latte') { i.name = 'Latte FORJADO'; i.price_crc = 1; } })));
        assert.strictEqual(sql(`select sitio_vivo('sitio') ->> 'menu'`), m.sellos.menu, 'the live stamp is still the published one');
        /* the QR menu */
        let pg = await S.visita(browser, '/m.html', { lang: 'en' });
        await until(async () => (await precio(pg, '#menu .it', 'Latte')) === 2345, 15000, 'the QR menu: the database\'s Latte');
        assert.strictEqual(await conLetras(pg, 'FORJADO'), false);
        let i = await pg.evaluate(() => HG_SITIO.info());
        assert.ok(i.falsas >= 1 && i.ultimo === 'funcion' && i.verificable, JSON.stringify(i));
        assert.ok(S.funciones(pg).includes('sitio_menu'));
        assert.deepStrictEqual(S.tablas(pg), []);
        await pg.context().close();
        /* Screen A: al día from the function, never the forged name or price */
        const a = await S.visita(browser, '/pantalla-menu.html?tv=menu-1', { viewport: TV, test: REGLA });
        await until(async () => { const x = await A(a); return x.estado === 'al-dia' && x.sitio === 'funcion'; }, 20000, 'Screen A al día from the function');
        assert.strictEqual(await conLetras(a, 'FORJADO'), false);
        assert.ok(!(await preciosA(a)).includes(1), 'no forged price');
        assert.ok((await A(a)).publico.falsas >= 1);
        await a.context().close();
        /* during an outage the forged part is not shown either: it is not what its own stamp says */
        setFault({ status: 402, only: 'rest' });
        pg = await S.visita(browser, '/m.html', { lang: 'en' });
        await until(() => visible(pg, '#failed'), 25000, 'the QR menu: could not load (no copy that checks out)');
        assert.strictEqual(await visible(pg, '#copiaNote'), false);
        assert.strictEqual(await conLetras(pg, 'FORJADO'), false);
        await pg.context().close();
      } finally { setFault(null); S.cerrarLugar(); }
    }
  },
  {
    name: 'R2 A→B→A during a TV\'s download from a function, with the place set: the in-between price never stays «al día» on Screen A, Screen B or the old board',
    run: async ({ browser }) => {
      S.pantallas();
      const lugar = S.nuevoLugar();
      let armado = false;
      /* the first request matching re after armado: the price becomes 4999 while the database reads it, and goes back to
         p before the page has the answer (the database ends as it began: the same content stamp before and after) */
      const aba = (re, nombre, p) => async (pg) => pg.route(re, async (r) => {
        if (!armado) return r.continue();
        armado = false;
        sql(`update menu_items set price_crc = 4999 where name = '${nombre}'`);
        const resp = await r.fetch();
        const body = await resp.text();
        sql(`update menu_items set price_crc = ${p} where name = '${nombre}'`);
        return r.fulfill({ response: resp, body });
      });
      try {
        assert.strictEqual((await S.publicar(lugar)).code, 0);
        sql(`update menu_items set price_crc = price_crc + 1 where name = 'Mocha'`);   // the copy is behind: the TVs read the functions
        /* Screen A: rpc/sitio_menu */
        const c0 = precioDe('Cappuccino');
        const a = await S.visita(browser, '/pantalla-menu.html?tv=menu-1', { viewport: TV, test: REGLA, antes: aba(/\/rest\/v1\/rpc\/sitio_menu(\?|$)/, 'Cappuccino', c0) });
        await until(async () => { const x = await A(a); return x.sello.ultimo === 'igual' && x.sitio === 'funcion'; }, 20000, 'Screen A: unchanged, from the function');
        armado = true;
        sql(`update menu_items set price_crc = price_crc + 1 where name = 'Mocha'`);   // the next cycle downloads
        await until(async () => (await preciosA(a)).includes(4999), 8000, 'Screen A: the in-between price, read during the download');
        await until(async () => { const pr = await preciosA(a); return !pr.includes(4999) && pr.includes(c0); }, 8000,
          'Screen A: the price the database holds again, within a few cycles (the review saw 9999 «al día» for 12 s and on)');
        await S.sleep(2500);
        assert.ok(!(await preciosA(a)).includes(4999), 'Screen A: and it stays');
        assert.strictEqual((await A(a)).estado, 'al-dia');
        assert.deepStrictEqual(a.errors, []);
        await a.context().close();
        /* Screen B: rpc/sitio_pantalla (a product slide of the Latte) */
        sql(`insert into public.screen_slides (kind, menu_item_id, starts_at, ends_at, sort, status)
             values ('producto', (select id from public.menu_items where name = 'Latte'), now() - interval '1 hour', now() + interval '1 day', 0, 'activa')`);
        sql(`update screen_slides set status = 'pausada' where kind = 'marca'`);
        const l0 = precioDe('Latte');
        const b = await S.visita(browser, '/pantalla-promos.html?tv=promos-1', { viewport: TV, test: REGLA, antes: aba(/\/rest\/v1\/rpc\/sitio_pantalla/, 'Latte', l0) });
        const precioB = () => b.evaluate(() => { const e = document.querySelector('#stage:not(.apagado) .capa.on .precio'); return e ? Number(e.textContent.replace(/\D/g, '')) : null; });
        await until(async () => { const x = await B(b); return x.sello.ultimo === 'igual' && x.sello.sitio === 'funcion' && (await precioB()) === l0; }, 20000, 'Screen B: unchanged, the Latte slide, from the function');
        armado = true;
        sql(`update screens set slide_seconds = slide_seconds + 1 where id = 'promos-1'`);   // its data changes: the next cycle downloads
        await until(async () => (await precioB()) === 4999, 8000, 'Screen B: the in-between price, read during the download');
        await until(async () => (await precioB()) === l0, 8000, 'Screen B: the price the database holds again, within a few cycles');
        await S.sleep(2500);
        assert.strictEqual(await precioB(), l0, 'Screen B: and it stays');
        assert.deepStrictEqual(b.errors, []);
        await b.context().close();
        /* the old board: rpc/sitio_menu */
        const k0 = precioDe('Cappuccino');
        const t = await S.visita(browser, '/tv.html', { viewport: TV, test: { cada: 1000 }, antes: aba(/\/rest\/v1\/rpc\/sitio_menu(\?|$)/, 'Cappuccino', k0) });
        const precioT = () => t.evaluate(() => {
          const r = [...document.querySelectorAll('#pages .it')].find((x) => ['Capuchino', 'Cappuccino'].includes(x.querySelector('.nm').textContent.trim()));
          return r ? Number(r.querySelector('.pr').textContent.replace(/\D/g, '')) : null; });
        await until(async () => (await t.evaluate(() => TABLERO.sello())).ultimo === 'igual' && (await precioT()) === k0, 20000, 'the old board: unchanged, the Cappuccino row');
        armado = true;
        sql(`update menu_items set price_crc = price_crc + 1 where name = 'Mocha'`);
        await until(async () => (await precioT()) === 4999, 8000, 'the old board: the in-between price, read during the download');
        await until(async () => (await precioT()) === k0, 8000, 'the old board: the price the database holds again, within a few cycles');
        await S.sleep(2500);
        assert.strictEqual(await precioT(), k0, 'the old board: and it stays');
        assert.ok(S.funciones(t).includes('sitio_menu') && S.tablas(t).length === 0, 'the old board read the function, never the tables');
        assert.deepStrictEqual(t.errors, []);
      } finally { S.cerrarLugar(); }
    }
  },
  {
    name: 'R3 402, 429 and 401 are not a bad card: the room page\'s outage view (place empty and set); the QR menu\'s dated copy and Screen A\'s names on a 402',
    run: async ({ browser, setFault }) => {
      S.pantallas();
      const lugar = S.nuevoLugar();
      try {
        assert.strictEqual((await S.publicar(lugar)).code, 0);
        for (const conLugar of [false, true]) {
          for (const st of [402, 429, 401]) {
            setFault({ status: st, only: 'rest' });
            const pg = await S.visita(browser, '/room.html?r=' + room(), { lang: 'en', lugar: conLugar });
            await until(async () => (await visible(pg, '#badView')) || (await visible(pg, '#downView')), 15000, 'a view');
            assert.strictEqual(await visible(pg, '#downView'), true, st + (conLugar ? ' (place set)' : ' (place empty)') + ': the outage view');
            assert.strictEqual(await visible(pg, '#badView'), false, st + ': never «This card is not valid»');
            assert.ok(/could not check your card/.test(await pg.textContent('#downView')), 'it does not claim the card is fine');
            await pg.context().close();
          }
        }
        setFault(null);
        /* a really unknown card: room_lookup's own {ok:false} */
        let pg = await S.visita(browser, '/room.html?r=no-existe-483', { lang: 'en' });
        await until(() => visible(pg, '#badView'), 15000, 'an unknown card: not valid');
        assert.strictEqual(await visible(pg, '#downView'), false);
        await pg.context().close();
        /* the QR menu and Screen A on the incident's own status */
        setFault({ status: 402, only: 'rest' });
        pg = await S.visita(browser, '/m.html', { lang: 'en' });
        await until(() => visible(pg, '#copiaNote'), 25000, 'the QR menu: the copy with its note on a 402');
        assert.ok(/as published at/.test(await pg.textContent('#copiaNote')));
        await pg.context().close();
        const a = await S.visita(browser, '/pantalla-menu.html?tv=menu-1', { viewport: TV, test: REGLA });
        await until(async () => (await A(a)).sitio === 'nombres-publicados', 25000, 'Screen A on a 402: the published names');
        assert.strictEqual((await A(a)).estado, 'sin-verificar');
        assert.deepStrictEqual(await preciosA(a), [], 'no price');
        await a.context().close();
      } finally { setFault(null); S.cerrarLugar(); }
    }
  },
  {
    name: 'R4 only the live read fails: the database\'s price from the function, no stale copy, never the tables; the room code only in a POST body',
    run: async ({ browser }) => {
      sql(`update menu_items set price_crc = 2345, available = true where name = 'Latte'`);
      const lugar = S.nuevoLugar();
      const vivo500 = async (pg) => pg.route(/\/rest\/v1\/rpc\/sitio_vivo/, (r) => r.fulfill({ status: 500, contentType: 'application/json', body: '{"message":"x"}' }));
      try {
        assert.strictEqual((await S.publicar(lugar)).code, 0);
        sql(`update menu_items set price_crc = 2456 where name = 'Latte'`);   // the copy is now behind
        let pg = await S.visita(browser, '/m.html', { lang: 'en', antes: vivo500 });
        await until(async () => (await precio(pg, '#menu .it', 'Latte')) === 2456, 15000, 'the QR menu: the database\'s price');
        assert.strictEqual(await visible(pg, '#copiaNote'), false, 'no «as published» note: the menu IS confirmed');
        assert.ok(S.funciones(pg).includes('sitio_menu'));
        assert.deepStrictEqual(S.tablas(pg), []);
        await pg.context().close();
        pg = await S.visita(browser, '/', { lang: 'en', viewport: { width: 1280, height: 860 }, antes: vivo500 });
        await until(async () => (await precio(pg, '.menu-grid .mi', 'Latte')) === 2456, 15000, 'the home page: the database\'s price');
        assert.deepStrictEqual(S.tablas(pg), [], 'the home page never reads the tables with the place set');
        await pg.context().close();
        const code = room();
        pg = await S.visita(browser, '/room.html?r=' + code, { lang: 'en', antes: vivo500 });
        await until(async () => (await precio(pg, '#cats .it', 'Latte')) === 2456, 15000, 'the room page: the database\'s price');
        assert.deepStrictEqual(S.tablas(pg), [], 'the room page never reads the tables with the place set');
        const hab = pg.pedidos.filter((p) => p.que === 'rpc:sitio_menu_habitacion');
        assert.ok(hab.length >= 1 && hab.every((p) => p.metodo === 'POST'), JSON.stringify(hab));
        assert.ok(!pg.pedidos.some((p) => p.url.includes(encodeURIComponent(code)) && !p.url.includes('room.html')), 'the room code in no request address');
        await pg.context().close();
      } finally { S.cerrarLugar(); }
    }
  },
  {
    name: 'R5 the unconfirmed copy: none older than 3 days; a long-open QR menu uses the newest manifest; newer decided on the server\'s clock',
    run: async ({ browser, setFault }) => {
      sql(`update menu_items set price_crc = 2345, available = true where name = 'Latte'`);
      const lugar = S.nuevoLugar();
      try {
        assert.strictEqual((await S.publicar(lugar)).code, 0);
        /* a long-open QR menu: it read the first manifest at load; the place publishes a newer one; then the outage */
        let pg = await S.visita(browser, '/m.html', { lang: 'en' });
        await until(async () => (await precio(pg, '#menu .it', 'Latte')) === 2345, 15000, 'loaded');
        sql(`update menu_items set price_crc = 2567 where name = 'Latte'`);
        await S.sleep(1100);
        assert.strictEqual((await S.publicar(lugar)).code, 0);
        await S.sleep(21000);                            // past the 20 s between two reads of the manifest
        setFault({ status: 402, only: 'rest' });
        await pg.evaluate(() => window.dispatchEvent(new Event('online')));
        await until(() => visible(pg, '#copiaNote'), 20000, 'the newer published copy, during the outage');
        assert.strictEqual(await precio(pg, '#menu .it', 'Latte'), 2567, 'the newest manifest\'s menu, not the first one\'s');
        await pg.context().close();
        /* a phone whose clock runs 10 hours ahead, with its own copy read (server time) before the published one */
        const leido = Date.parse(S.manifiesto(lugar).leido_en);
        const propia = JSON.stringify({ at: Date.now() + 10 * 3600000, srv: leido - 3600000, combo: 0,
          menu: [{ name: 'Coffee', sort: 1, items: [{ id: 1, name: 'Latte', description: '', price_crc: 1111, photo_url: '', featured: false, name_es: '', description_es: '' }] }] });
        pg = await S.visita(browser, '/m.html', { lang: 'en', storage: { 'hg-menu-m': propia } });
        await until(() => visible(pg, '#copiaNote'), 25000, 'the published copy: newer on the server\'s clock');
        assert.strictEqual(await precio(pg, '#menu .it', 'Latte'), 2567);
        await pg.context().close();
        /* a copy 4 days old: not shown during an outage */
        const mf = path.join(lugar, 'manifiesto.json'), mm = JSON.parse(fs.readFileSync(mf, 'utf8'));
        mm.leido_en = new Date(Date.now() - 4 * 86400000).toISOString();
        fs.writeFileSync(mf, JSON.stringify(mm));
        pg = await S.visita(browser, '/m.html', { lang: 'en' });
        await until(() => visible(pg, '#failed'), 25000, 'a copy 4 days old: could not load');
        assert.strictEqual(await visible(pg, '#copiaNote'), false);
        await pg.context().close();
      } finally { setFault(null); S.cerrarLugar(); }
    }
  }
];
