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
   R4 the copy behind (the publisher not caught up): the home page, the QR menu and the room page each ask ONE question
      (sitio_menu / sitio_menu_habitacion with the stamp of their copy, «tengo», and their own columns, «forma») and its
      answer IS the database's menu: no second request, no stale copy, never the tables; the room code goes in a POST
      body, never in an address
   R5 the unconfirmed copy: none older than 3 days; a long-open QR menu uses the newest manifest of the place, not the
      one it saw first; and which copy is newer is decided on the server's clock (a phone whose clock runs hours ahead
      still gets the newer published copy)
   Added after the second review (2026-12-10):
   R6 a browser without SHA-256 (crypto.subtle) never uses the copy: the QR menu, the home page, the room page and
      Screen A read the functions (the database's own menu), fetch no published part, and never the tables
   R7 a place that hangs (it accepts the request and never answers) never leaves a page blank: the menu from the
      database within a few seconds (the manifest is waited for 2 s, a part 3 s, the photo list 1.5 s), whether the whole
      place hangs or only its parts, with ONE question per visit (second review, 2026-12-10: a late part made a second
      one); Screen A al día too, waiting for a hanging manifest once, never twice; and a hanging photo list alone does not
      keep the manifest from being used (the QR menu still takes its copy, with the tiny answer)
   R8 a product sold out with no category (an orphan, not on any menu): the publisher publishes, and Screen A and the old
      board download the menu once and then hold it (the sold-out list carries only products on the menu)
   R9 the cost (second review, 2026-12-10): with the place set, a public page asks the database ONE question per visit
      (the room page: room_lookup and that one) in every state: the copy current, its part late, missing or forged, the
      copy behind; each answer is lighter than the table read the same page made before this version (compact JSON), and
      tiny when the copy is current; a QR menu left open comes back to the tiny answer once the publisher has caught up;
      a TV's unchanged live read is smaller than version 4's question (pantalla_sello) */
'use strict';
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const { until, sql } = require('../lib');
const gw = require('../gateway');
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
    name: 'R4 the copy behind: one question per page, whose answer is the database\'s menu (no second request, no stale copy, never the tables); the room code only in a POST body',
    run: async ({ browser }) => {
      sql(`update menu_items set price_crc = 2345, available = true where name = 'Latte'`);
      const lugar = S.nuevoLugar();
      try {
        assert.strictEqual((await S.publicar(lugar)).code, 0);
        const tengo = S.manifiesto(lugar).sellos.menu;
        sql(`update menu_items set price_crc = 2456 where name = 'Latte'`);   // the copy is now behind
        let pg = await S.visita(browser, '/m.html', { lang: 'en' });
        await until(async () => (await precio(pg, '#menu .it', 'Latte')) === 2456, 15000, 'the QR menu: the database\'s price');
        await S.sleep(800);
        assert.strictEqual(await visible(pg, '#copiaNote'), false, 'no «as published» note: the menu IS confirmed');
        let q = pg.pedidos.filter((p) => p.que === 'rpc:sitio_menu');
        assert.strictEqual(q.length, 1, 'one question: ' + JSON.stringify(q));
        assert.ok(q[0].url.includes('p_tengo=' + tengo) && q[0].url.includes('p_forma=qr'), 'with the stamp of its copy and its own columns: ' + q[0].url);
        assert.deepStrictEqual(S.funciones(pg), ['sitio_menu']);
        assert.strictEqual((await pg.evaluate(() => HG_SITIO.info())).copias, 0, 'the old copy never used');
        assert.deepStrictEqual(S.tablas(pg), []);
        await pg.context().close();
        pg = await S.visita(browser, '/', { lang: 'en', viewport: { width: 1280, height: 860 } });
        await until(async () => (await precio(pg, '.menu-grid .mi', 'Latte')) === 2456, 15000, 'the home page: the database\'s price');
        await S.sleep(800);
        q = pg.pedidos.filter((p) => p.que === 'rpc:sitio_menu');
        assert.ok(q.length === 1 && q[0].url.includes('p_forma=portada'), 'one question, the home page\'s columns: ' + JSON.stringify(q));
        assert.deepStrictEqual(S.tablas(pg), [], 'the home page never reads the tables with the place set');
        await pg.context().close();
        const code = room();
        pg = await S.visita(browser, '/room.html?r=' + code, { lang: 'en' });
        await until(async () => (await precio(pg, '#cats .it', 'Latte')) === 2456, 15000, 'the room page: the database\'s price');
        await S.sleep(800);
        assert.deepStrictEqual(S.tablas(pg), [], 'the room page never reads the tables with the place set');
        assert.deepStrictEqual(S.funciones(pg), ['room_lookup', 'sitio_menu_habitacion']);
        const hab = pg.pedidos.filter((p) => p.que === 'rpc:sitio_menu_habitacion');
        assert.ok(hab.length === 1 && hab.every((p) => p.metodo === 'POST'), JSON.stringify(hab));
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
  },
  {
    name: 'R6 a browser without SHA-256 (crypto.subtle) never uses the copy: the QR menu, the home page, the room page and Screen A read the functions; no published part fetched; never the tables',
    run: async ({ browser }) => {
      S.pantallas();
      sql(`update menu_items set price_crc = 2345, available = true where name = 'Latte'`);
      const lugar = S.nuevoLugar();
      /* before any script of the page: this browser has no crypto.subtle (an old one, or a page not served over HTTPS) */
      const sinSha = async (pg) => pg.addInitScript(() => { Object.defineProperty(Crypto.prototype, 'subtle', { get: () => undefined, configurable: true }); });
      try {
        assert.strictEqual((await S.publicar(lugar)).code, 0);   /* the copy IS the database's menu: a browser with SHA-256 would use it */
        for (const [ruta, sel, vp] of [['/m.html', '#menu .it', null], ['/', '.menu-grid .mi', { width: 1280, height: 860 }], [() => '/room.html?r=' + room(), '#cats .it', null]]) {
          const r = typeof ruta === 'function' ? ruta() : ruta;
          const pg = await S.visita(browser, r, { lang: 'en', viewport: vp || undefined, antes: sinSha });
          assert.strictEqual(await pg.evaluate(() => !!(window.crypto && window.crypto.subtle)), false, r + ': no crypto.subtle');
          await until(async () => (await precio(pg, sel, 'Latte')) === 2345, 15000, r + ': the database\'s price');
          await S.sleep(1000);
          const i = await pg.evaluate(() => HG_SITIO.info());
          assert.ok(i.verificable === false && i.copias === 0 && i.ultimo === 'funcion', r + ': ' + JSON.stringify(i));
          assert.deepStrictEqual(S.delLugar(pg).filter((x) => x.startsWith('/datos/')), [], r + ': no published part fetched');
          assert.strictEqual(pg.pedidos.filter((x) => /^rpc:sitio_menu/.test(x.que)).length, 1, r + ': one question');
          assert.deepStrictEqual(S.tablas(pg), [], r + ': never the tables');
          assert.deepStrictEqual(pg.errors, [], r);
          await pg.context().close();
        }
        const a = await S.visita(browser, '/pantalla-menu.html?tv=menu-1', { viewport: TV, test: REGLA, antes: sinSha });
        await until(async () => { const x = await A(a); return x.estado === 'al-dia' && x.sitio === 'funcion'; }, 20000, 'Screen A al día from the function');
        await S.sleep(2500);
        const x = await A(a);
        assert.strictEqual(x.publico.copias, 0, 'Screen A: the copy never used');
        assert.ok((await preciosA(a)).includes(2345), 'Screen A: the database\'s price');
        assert.deepStrictEqual(S.delLugar(a).filter((y) => y.startsWith('/datos/')), [], 'Screen A: no published part fetched');
        assert.deepStrictEqual(S.tablas(a), []);
        assert.deepStrictEqual(a.errors, []);
        await a.context().close();
      } finally { S.cerrarLugar(); }
    }
  },
  {
    name: 'R7 a place that hangs never leaves a page blank: the menu from the database within a few seconds (all of the place, or only its parts); Screen A al día too',
    run: async ({ browser }) => {
      S.pantallas();
      sql(`update menu_items set price_crc = 2345, available = true where name = 'Latte'`);
      const lugar = S.nuevoLugar();
      try {
        assert.strictEqual((await S.publicar(lugar)).code, 0);
        for (const [como, falla, max] of [['the whole place hangs', { hang: true }, 6000], ['only its parts hang', { hang: true, solo: /^\/datos\// }, 8000]]) {
          gw.PUBLICADO.falla = falla;
          for (const [ruta, sel, vp] of [['/m.html', '#menu .it', null], ['/', '.menu-grid .mi', { width: 1280, height: 860 }], [() => '/room.html?r=' + room(), '#cats .it', null]]) {
            const r = typeof ruta === 'function' ? ruta() : ruta;
            const t0 = Date.now();
            const pg = await S.visita(browser, r, { lang: 'en', viewport: vp || undefined });
            /* the home page draws its baked-in menu at once: the database's price (2345, not the baked-in 2200) is the answer */
            await until(async () => (await precio(pg, sel, 'Latte')) === 2345, 15000, como + ', ' + r + ': the menu');
            const ms = Date.now() - t0;
            assert.ok(ms < max, como + ', ' + r + ': the menu after ' + ms + ' ms (at most ' + max + '; 12 s and more before the review)');
            await S.sleep(500);                              /* before the review the menu came only with a second question */
            const q = pg.pedidos.filter((x) => /^rpc:sitio_menu/.test(x.que));
            assert.ok(q.length === 1 && !q[0].url.includes('p_tengo'), como + ', ' + r + ': ONE question, without a stamp (no copy checked out in time): ' + JSON.stringify(q));
            assert.deepStrictEqual(S.tablas(pg), [], r);
            assert.deepStrictEqual(pg.errors, [], r);
            await pg.context().close();
          }
          const t0 = Date.now();
          const a = await S.visita(browser, '/pantalla-menu.html?tv=menu-1', { viewport: TV, test: REGLA });
          await until(async () => { const x = await A(a); return x.estado === 'al-dia' && (await preciosA(a)).includes(2345); }, 20000, como + ', Screen A al día');
          assert.ok(Date.now() - t0 < max + 2000, como + ', Screen A: al día after ' + (Date.now() - t0) + ' ms');
          assert.deepStrictEqual(a.errors, []);
          await a.context().close();
        }
        /* Screen A waits for a hanging manifest once, never twice for the same read (second review: nothing caught a
           second wait): with the manifest waited for 5 s, al día in under 8 s (two waits: 10 s and more) */
        gw.PUBLICADO.falla = { hang: true };
        const largo = async (pg) => pg.addInitScript(() => { window.HG_SITIO_PRUEBA = { manifiesto: 5000 }; });
        let t0 = Date.now();
        const a = await S.visita(browser, '/pantalla-menu.html?tv=menu-1', { viewport: TV, test: REGLA, antes: largo });
        await until(async () => { const x = await A(a); return x.estado === 'al-dia' && (await preciosA(a)).includes(2345); }, 20000, 'the manifest waited for once, Screen A al día');
        assert.ok(Date.now() - t0 < 8000, 'Screen A: al día after ' + (Date.now() - t0) + ' ms with the manifest waited for 5 s (once)');
        assert.deepStrictEqual(a.errors, []);
        await a.context().close();
        gw.dropHung();
        /* only the photo list hangs: the manifest and the menu's part answer, so the QR menu uses its copy with the tiny
           answer (second review: a manifest that waited for its photo list was not caught); drawn once the photo list's
           1.5 s are over */
        gw.PUBLICADO.falla = { hang: true, solo: /^\/datos\/fotos-/ };
        t0 = Date.now();
        const pg = await S.visita(browser, '/m.html', { lang: 'en' });
        await until(async () => (await precio(pg, '#menu .it', 'Latte')) === 2345, 15000, 'the photo list hangs: the QR menu');
        const ms = Date.now() - t0;
        await S.sleep(1000);
        const i = await pg.evaluate(() => HG_SITIO.info());
        const q = pg.pedidos.filter((x) => /^rpc:sitio_menu/.test(x.que));
        assert.ok(i.copias === 1 && i.ultimo === 'copia', 'the photo list hangs: the copy used: ' + JSON.stringify(i));
        assert.ok(q.length === 1 && q[0].url.includes('p_tengo=' + S.manifiesto(lugar).sellos.menu), 'one question, with the stamp of the copy: ' + JSON.stringify(q));
        assert.ok(ms < 6000, 'the photo list hangs: the QR menu after ' + ms + ' ms');
        assert.deepStrictEqual(pg.errors, []);
        await pg.context().close();
      } finally { gw.dropHung(); S.cerrarLugar(); }
    }
  },
  {
    name: 'R8 a product sold out with no category (on no menu): the publisher publishes; Screen A and the old board download the menu once and hold it',
    run: async ({ browser }) => {
      S.pantallas();
      sql(`update menu_items set available = true where name = 'Latte'`);
      sql(`insert into menu_items (name, price_crc, available, category_id) values ('Huérfano 483', 1000, false, null)`);
      const lugar = S.nuevoLugar();
      try {
        const r = await S.publicar(lugar);
        assert.strictEqual(r.code, 0, 'the publisher publishes (it refused this read before the review): ' + r.out);
        const huerfano = sql(`select id from menu_items where name = 'Huérfano 483'`);
        assert.ok(!JSON.parse(fs.readFileSync(path.join(lugar, S.manifiesto(lugar).archivos.menu), 'utf8')).agotados.includes(huerfano), 'not in the sold-out list');
        assert.ok(!(sql(`select sitio_vivo('menu') ->> 'agotados'`)).includes(huerfano), 'nor in the live read\'s');
        const a = await S.visita(browser, '/pantalla-menu.html?tv=menu-1', { viewport: TV, test: REGLA });
        await until(async () => { const x = await A(a); return x.estado === 'al-dia' && x.sitio === 'copia'; }, 20000, 'Screen A al día from the copy');
        const tb = await S.visita(browser, '/tv.html', { viewport: TV, test: { cada: 1000 } });
        await until(async () => (await tb.evaluate(() => TABLERO.publico().copias)) >= 2, 20000, 'the old board from the copy');
        const a0 = (await A(a)).publico.copias, t0 = await tb.evaluate(() => TABLERO.publico().copias), vistos0 = gw.PUBLICADO.SEEN.length;
        const fa0 = S.funciones(a).length, ft0 = tb.pedidos.filter((x) => x.que === 'rpc:sitio_menu').length;
        await S.sleep(5000);
        assert.strictEqual((await A(a)).publico.copias, a0, 'Screen A: no new download (it re-downloaded on every poll before the review)');
        assert.strictEqual(await tb.evaluate(() => TABLERO.publico().copias), t0, 'the old board: no new download');
        assert.strictEqual(gw.PUBLICADO.SEEN.length, vistos0, 'nothing more asked of the place');
        assert.ok(!S.funciones(a).includes('sitio_menu') && S.funciones(a).length === fa0, 'Screen A: no function read: ' + S.funciones(a).join(' '));
        assert.strictEqual(tb.pedidos.filter((x) => x.que === 'rpc:sitio_menu').length, ft0, 'the old board: no function read');
        assert.strictEqual((await A(a)).estado, 'al-dia');
        for (const pg of [a, tb]) { assert.deepStrictEqual(pg.errors, []); await pg.context().close(); }
      } finally { sql(`delete from menu_items where name = 'Huérfano 483'`); S.cerrarLugar(); }
    }
  },
  {
    name: 'R9 the cost: ONE question per visit in every state (copy current, part late, missing or forged, copy behind), each answer lighter than the table read before this version (tiny when the copy is current); a QR menu left open comes back to the tiny answer; a TV\'s unchanged live read smaller than version 4\'s question',
    run: async ({ browser }) => {
      S.pantallas();
      sql(`update menu_items set price_crc = 2345, available = true where name = 'Latte'`);
      /* the bytes of each answer from the database, by what it was */
      const medir = (pg) => { pg.bytes = []; pg.on('response', async (x) => {
        const u = x.url(); if (!u.includes('/rest/v1/')) return;
        try { pg.bytes.push({ u, n: (await x.body()).length }); } catch (e) {} }); };
      const total = (pg, re) => pg.bytes.filter((b) => re.test(b.u)).reduce((s, b) => s + b.n, 0);
      const preguntas = (pg) => pg.pedidos.filter((x) => /^rpc:sitio_menu/.test(x.que));
      const lugar = S.nuevoLugar();
      try {
        assert.strictEqual((await S.publicar(lugar)).code, 0);
        const m0 = S.manifiesto(lugar), tengo = m0.sellos.menu, parteMenu = path.join(lugar, m0.archivos.menu), original = fs.readFileSync(parteMenu);
        const PUBLICAS = [['/m.html', '#menu .it', null], ['/', '.menu-grid .mi', { width: 1280, height: 860 }], [() => '/room.html?r=' + room(), '#cats .it', null]];
        /* each state: how the place is set up for it, and whether the copy checks out (then the question carries its stamp) */
        const ESTADOS = [
          ['the copy current', () => {}, true],
          ['its part late (hangs)', () => { gw.PUBLICADO.falla = { hang: true, solo: /^\/datos\/menu-/ }; }, false],
          ['its part missing (404)', () => { gw.PUBLICADO.falla = { status: 404, solo: /^\/datos\/menu-/ }; }, false],
          ['its part forged', () => forjar(lugar, m0.archivos.menu, (menu) => menu.forEach((c) => c.menu_items.forEach((i) => { if (i.name === 'Latte') i.price_crc = 1; }))), false]];
        const antes = {}, vistos = [];
        const visitar = async (r, sel, vp, precioEsperado, opts) => {
          const pg = await S.visita(browser, r, Object.assign({ lang: 'en', viewport: vp || undefined, antes: medir }, opts || {}));
          await until(async () => (await precio(pg, sel, 'Latte')) === precioEsperado, 15000, r + ': the menu');
          await S.sleep(800);
          return pg;
        };
        for (const [ruta, sel, vp] of PUBLICAS) {
          const r = typeof ruta === 'function' ? ruta() : ruta, k = r.replace(/\?.*/, '');
          /* the place empty: the page reads the tables exactly as before this version */
          const pg = await visitar(r, sel, vp, 2345, { lugar: false });
          antes[k] = total(pg, /\/rest\/v1\/(menu_categories|menu_items)/);
          assert.ok(antes[k] > 1000, k + ': the table read measured (' + antes[k] + ' B)');
          await pg.context().close();
        }
        for (const [estado, preparar, usaCopia] of ESTADOS) {
          preparar();
          try {
            for (const [ruta, sel, vp] of PUBLICAS) {
              const r = typeof ruta === 'function' ? ruta() : ruta, k = r.replace(/\?.*/, '');
              const pg = await visitar(r, sel, vp, 2345);
              const q = preguntas(pg), n = total(pg, /\/rest\/v1\/rpc\/sitio_menu/);
              vistos.push(estado + ' ' + k + ': ' + q.length + ' question(s), ' + n + ' B');
              assert.strictEqual(q.length, 1, estado + ', ' + k + ': ONE question to the database (two before the review): ' + JSON.stringify(q.map((x) => x.url)));
              if (k === '/room.html') assert.deepStrictEqual(S.funciones(pg), ['room_lookup', 'sitio_menu_habitacion'], k + ': room_lookup and that one');
              else assert.deepStrictEqual(S.funciones(pg), ['sitio_menu'], k);
              if (usaCopia) {
                assert.ok((q[0].url + q[0].datos).includes(tengo), estado + ', ' + k + ': with the stamp of its copy');
                assert.ok(n > 0 && n <= 400, estado + ', ' + k + ': the tiny answer: ' + n + ' B');
                assert.ok((await pg.evaluate(() => HG_SITIO.info().copias)) >= 1, estado + ', ' + k + ': the copy used');
              } else {
                assert.ok(!(q[0].url + q[0].datos).includes('p_tengo'), estado + ', ' + k + ': without a stamp (its copy did not check out in time): ' + q[0].url + ' ' + q[0].datos);
                assert.ok(n < antes[k], estado + ', ' + k + ': the menu itself, ' + n + ' B, lighter than the table read before this version (' + antes[k] + ' B)');
                assert.strictEqual(await pg.evaluate(() => HG_SITIO.info().copias), 0, estado + ', ' + k + ': no copy used');
              }
              assert.deepStrictEqual(S.tablas(pg), [], k);
              await pg.context().close();
            }
          } finally { gw.PUBLICADO.falla = null; gw.dropHung(); fs.writeFileSync(parteMenu, original); }
        }
        /* the copy behind (the publisher not caught up): the question carries the stamp of the copy that checked out, and
           its answer is the menu itself, lighter than the table read */
        sql(`update menu_items set price_crc = 2346 where name = 'Latte'`);
        for (const [ruta, sel, vp] of PUBLICAS) {
          const r = typeof ruta === 'function' ? ruta() : ruta, k = r.replace(/\?.*/, '');
          const pg = await visitar(r, sel, vp, 2346);
          const q = preguntas(pg), n = total(pg, /\/rest\/v1\/rpc\/sitio_menu/);
          vistos.push('the copy behind ' + k + ': ' + q.length + ' question(s), ' + n + ' B');
          assert.strictEqual(q.length, 1, 'the copy behind, ' + k + ': one question');
          assert.ok(n < antes[k], 'the copy behind, ' + k + ': ' + n + ' B, lighter than the table read before this version (' + antes[k] + ' B; about 90 B more before the review)');
          await pg.context().close();
        }
        /* a QR menu left open: the publisher catches up while it is open; within two refreshes it is back to the tiny
           answer, with the new stamp (it kept sending the old stamp and paying the whole menu every minute before) */
        sql(`update menu_items set price_crc = 2345 where name = 'Latte'`);
        await S.sleep(1100);
        assert.strictEqual((await S.publicar(lugar)).code, 0);
        const pg = await visitar('/m.html', '#menu .it', null, 2345);
        const t0 = Date.now();
        assert.ok(total(pg, /\/rest\/v1\/rpc\/sitio_menu/) <= 400, 'opened: the tiny answer');
        sql(`update menu_items set price_crc = 2347 where name = 'Latte'`);
        await S.sleep(1100);
        assert.strictEqual((await S.publicar(lugar)).code, 0);
        const nuevo = S.manifiesto(lugar).sellos.menu;
        assert.notStrictEqual(nuevo, tengo);
        await S.sleep(Math.max(0, 21000 - (Date.now() - t0)));                    /* past the 20 s between two reads of the manifest */
        const refrescar = async () => {
          const n0 = preguntas(pg).length, b0 = pg.bytes.length;
          await pg.evaluate(() => window.dispatchEvent(new Event('online')));
          await until(async () => preguntas(pg).length > n0 && pg.bytes.length > b0, 10000, 'a refresh');
          await S.sleep(500);
          const q = preguntas(pg).slice(n0), b = pg.bytes.slice(b0).filter((x) => /rpc\/sitio_menu/.test(x.u));
          return { url: q[q.length - 1].url, n: b.reduce((s, x) => s + x.n, 0), preguntas: q.length };
        };
        const r1 = await refrescar(), r2 = await refrescar();
        assert.strictEqual(await precio(pg, '#menu .it', 'Latte'), 2347, 'the new price on the open page');
        assert.ok(r1.preguntas === 1 && r2.preguntas === 1, 'one question per refresh: ' + JSON.stringify([r1, r2]));
        assert.ok(r2.url.includes('p_tengo=' + nuevo) && r2.n <= 400,
          'the second refresh: the new stamp and the tiny answer (before the review: the old stamp and the whole menu, forever): ' + JSON.stringify([r1, r2]));
        await pg.context().close();
        console.log('        ' + vistos.join('\n        '));
        /* a TV's live read while nothing changes, against version 4's question for the same page */
        const a = await S.visita(browser, '/pantalla-menu.html?tv=menu-1', { viewport: TV, test: REGLA, antes: medir });
        await until(async () => (await A(a)).publico.iguales >= 3, 20000, 'Screen A: unchanged live reads');
        const iguales = a.bytes.filter((b) => /rpc\/sitio_vivo/.test(b.u) && b.u.includes('p_h=')).map((b) => b.n);
        await a.context().close();
        const v4 = (await S.comoVisitante('/rest/v1/rpc/pantalla_sello?p_pagina=menu&p_tv=menu-1'));
        const v4n = JSON.stringify(v4.body).length;
        assert.ok(iguales.length >= 3 && Math.max(...iguales) < v4n, 'an unchanged live read ' + Math.max(...iguales) + ' B against pantalla_sello ' + v4n + ' B');
      } finally { gw.PUBLICADO.falla = null; gw.dropHung(); S.cerrarLugar(); }
    }
  }
];
