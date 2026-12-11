/* Version 7 «Sitio público separado» (docs/ACTIVACION-SITIO-PUBLICO.md): what the public pages do when something
   fails, with the published place set. Held to:
   C1 Supabase unreachable: the QR menu shows the published copy honestly (with «publicado a las HH:MM», never as
      confirmed), or its «could not load» without a copy; the home page keeps its baked-in menu (never an unconfirmed
      copy); the room page says the café cannot be reached (not «invalid card») and recovers with «Try again»; Screen A,
      started cold, shows the published NAMES only (no price, «sin verificar»); Screen B and the old board never show it
   C2 the freshness rule on both TVs (docs/PANTALLAS.md §4.4), with the copy still published: an unchanged live stamp
      confirms the prices without downloading anything; with the database silent they age al día → por confirmar →
      sin verificar exactly as before (the copy never confirms them); back when it answers
   C3 the live read missing (0047 reverted: 404): every page reads as before version 7, and the publisher refuses,
      keeping the last good copy
   C4 the room page with its code: room_lookup and its rules stay; an unknown code gets no menu, from the page or from
      the function itself */
'use strict';
const assert = require('assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const { until, sql, ROOT } = require('../lib');
const gw = require('../gateway');
const S = require('../sitio-prueba');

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
const horaCR = (iso) => new Date(iso).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit', hour12: false, timeZone: 'America/Costa_Rica' });

module.exports.tests = [
  {
    name: 'C1 Supabase unreachable: the copy shown honestly on the QR menu, never on the home page, the room page, Screen B or the old board; Screen A cold: names only',
    run: async ({ browser, setFault }) => {
      S.pantallas();
      sql(`update menu_items set price_crc = 2345, available = true where name = 'Latte'`);
      const lugar = S.nuevoLugar();
      try {
        assert.strictEqual((await S.publicar(lugar)).code, 0);
        const hh = horaCR(S.manifiesto(lugar).leido_en);
        setFault({ status: 503, only: 'rest' });
        /* the QR menu: the copy, as what it is */
        let pg = await S.visita(browser, '/m.html', { lang: 'es' });
        await until(() => visible(pg, '#copiaNote'), 15000, 'the QR menu: the copy with its note');
        const nota = await pg.textContent('#copiaNote');
        assert.ok(nota.includes('publicado a las ' + hh) && nota.includes('No pudimos confirmarlo'), nota);
        assert.strictEqual(await precio(pg, '#menu .it', 'Latte'), 2345);
        assert.strictEqual(await visible(pg, '#failed'), false);
        assert.strictEqual(await pg.evaluate(() => HG_SITIO.info().ultimo), 'copia-sin-confirmar');
        assert.deepStrictEqual(S.tablas(pg), [], 'never the tables with the place set (review 2026-12-09)');
        await pg.context().close();
        /* without a published copy: as before, «could not load» */
        const vacio = fs.mkdtempSync(path.join(os.tmpdir(), 'canopy-vacio-'));
        gw.PUBLICADO.dir = vacio;
        pg = await S.visita(browser, '/m.html', { lang: 'es' });
        await until(() => visible(pg, '#failed'), 20000, 'the QR menu without a copy: could not load');
        assert.strictEqual(await visible(pg, '#copiaNote'), false);
        await pg.context().close();
        gw.PUBLICADO.dir = lugar;
        /* the home page: its baked-in menu stays (₡2 200), never the unconfirmed copy (₡2 345) */
        pg = await S.visita(browser, '/', { lang: 'en', viewport: { width: 1280, height: 860 } });
        await until(async () => (await pg.evaluate(() => HG_SITIO.info().fallos)) >= 1, 15000, 'the home page tried');
        await S.sleep(2500);
        assert.strictEqual(await precio(pg, '.menu-grid .mi', 'Latte'), 2200, 'the baked-in price');
        assert.deepStrictEqual(S.tablas(pg), [], 'the home page: never the tables with the place set');
        assert.deepStrictEqual(pg.errors, []);
        await pg.context().close();
        /* the room page: the café cannot be reached (the card is fine), and «Try again» works once it answers */
        pg = await S.visita(browser, '/room.html?r=' + room(), { lang: 'en' });
        await until(() => visible(pg, '#downView'), 15000, 'the room page: cannot reach the café');
        assert.strictEqual(await visible(pg, '#badView'), false, 'not «invalid card»');
        assert.strictEqual(await visible(pg, '#menuView'), false);
        assert.deepStrictEqual(S.tablas(pg), [], 'the room page: never the tables with the place set');
        setFault(null);
        await pg.click('#retryBtn');
        await until(async () => (await precio(pg, '#cats .it', 'Latte')) === 2345, 15000, 'the room page: the menu after «Try again»');
        assert.ok(S.funciones(pg).includes('room_lookup'));
        await pg.context().close();
        setFault({ status: 503, only: 'rest' });
        /* Screen A started cold (no copy of its own): the published names, no price */
        const a = await S.visita(browser, '/pantalla-menu.html?tv=menu-1', { viewport: TV, test: REGLA });
        await until(async () => (await A(a)).sitio === 'nombres-publicados', 20000, 'Screen A: the published names');
        const ia = await A(a);
        assert.strictEqual(ia.estado, 'sin-verificar');
        assert.ok(ia.publicadoEn, 'its time is known');
        assert.ok((await a.locator('#main .it').count()) > 0, 'names on screen');
        assert.strictEqual(await preciosA(a), 0, 'no price');
        await a.context().close();
        /* Screen B: nothing from the copy, sin verificar */
        const b = await S.visita(browser, '/pantalla-promos.html?tv=promos-1', { viewport: TV, test: REGLA });
        await S.sleep(5000);
        const ib = await B(b);
        assert.strictEqual(ib.estado, 'sin-verificar');
        assert.notStrictEqual(ib.sello.sitio, 'copia');
        assert.notStrictEqual(ib.tipo, 'producto', 'no product (with its price) shown');
        await b.context().close();
        /* the old board: nothing from the copy (it keeps asking the functions, as it kept asking the tables before) */
        const t = await S.visita(browser, '/tv.html', { viewport: TV, test: { cada: 1500 } });
        await until(() => t.pedidos.filter((x) => x.que === 'rpc:sitio_menu').length >= 2, 15000, 'the old board: asking again');
        assert.strictEqual(await t.locator('#board .it').count(), 0, 'nothing from the copy');
        assert.strictEqual(await t.evaluate(() => TABLERO.publico().copias), 0);
        assert.deepStrictEqual(S.delLugar(t).filter((x) => x.startsWith('/datos/')), [], 'no published part even read');
        await t.context().close();
      } finally { setFault(null); S.cerrarLugar(); }
    }
  },
  {
    name: 'C2 the freshness rule on both TVs: an unchanged stamp confirms without a download; silent database: al día → por confirmar → sin verificar with the copy still published; back when it answers',
    run: async ({ browser, setFault }) => {
      S.pantallas();
      const lugar = S.nuevoLugar();
      try {
        assert.strictEqual((await S.publicar(lugar)).code, 0);
        const a = await S.visita(browser, '/pantalla-menu.html?tv=menu-1', { viewport: TV, test: REGLA });
        const b = await S.visita(browser, '/pantalla-promos.html?tv=promos-1', { viewport: TV, test: REGLA });
        await until(async () => { const i = await A(a); return i.estado === 'al-dia' && i.sitio === 'copia'; }, 20000, 'Screen A al día from the copy');
        await until(async () => { const i = await B(b); return i.estado === 'al-dia' && i.sello.sitio === 'copia'; }, 20000, 'Screen B al día from the copy');
        /* nothing changes: each live read confirms (iguales), nothing is downloaded, the prices stay al día past «fresco» */
        const a0 = await A(a), b0 = await B(b), vistos0 = gw.PUBLICADO.SEEN.length;
        await S.sleep(4500);
        const a1 = await A(a), b1 = await B(b);
        assert.strictEqual(a1.estado, 'al-dia'); assert.strictEqual(b1.estado, 'al-dia');
        assert.ok(a1.sello.iguales >= a0.sello.iguales + 3, 'Screen A confirmed by the stamp: ' + a0.sello.iguales + ' → ' + a1.sello.iguales);
        assert.ok(b1.sello.iguales >= b0.sello.iguales + 3, 'Screen B confirmed by the stamp: ' + b0.sello.iguales + ' → ' + b1.sello.iguales);
        assert.strictEqual(a1.publico.copias, a0.publico.copias, 'Screen A downloaded nothing');
        assert.strictEqual(b1.publico.copias, b0.publico.copias, 'Screen B downloaded nothing');
        assert.strictEqual(gw.PUBLICADO.SEEN.length, vistos0, 'nothing asked of the place');
        /* the database silent; the copy still there: the rule as before, never confirmed by the copy */
        setFault({ status: 503, only: 'rest' });
        const visto = { a: new Set(), b: new Set() }, t0 = Date.now();
        let conPrecio = false;
        while (Date.now() - t0 < 9000) {
          const x = (await A(a)).estado, y = (await B(b)).estado;
          visto.a.add(x); visto.b.add(y);
          if (x === 'sin-verificar' && (await preciosA(a)) > 0) conPrecio = true;
          await S.sleep(200);
        }
        assert.deepStrictEqual([...visto.a], ['al-dia', 'por-confirmar', 'sin-verificar'], 'Screen A aged in order');
        assert.deepStrictEqual([...visto.b], ['al-dia', 'por-confirmar', 'sin-verificar'], 'Screen B aged in order');
        assert.strictEqual(conPrecio, false, 'Screen A: no price once sin verificar');
        assert.strictEqual((await A(a)).sitio, 'copia', 'what is on screen is still its last confirmed read (not the published names)');
        assert.notStrictEqual((await B(b)).tipo, 'producto');
        /* it answers again */
        setFault(null);
        await until(async () => (await A(a)).estado === 'al-dia' && (await B(b)).estado === 'al-dia', 15000, 'both al día again');
        assert.deepStrictEqual(S.tablas(a), []);
        assert.deepStrictEqual(a.errors, []); assert.deepStrictEqual(b.errors, []);
        await a.context().close(); await b.context().close();
      } finally { setFault(null); S.cerrarLugar(); }
    }
  },
  {
    name: 'C3 the live read missing (0047 reverted, 404): every page reads as before version 7; the publisher refuses and keeps the last copy',
    run: async ({ browser }) => {
      S.pantallas();
      const lugar = S.nuevoLugar();
      try {
        assert.strictEqual((await S.publicar(lugar)).code, 0);
        const antes = fs.readFileSync(path.join(lugar, 'manifiesto.json'), 'utf8');
        const r = spawnSync('psql', ['-X', '-q', '-v', 'ON_ERROR_STOP=1', '--single-transaction', '-d', process.env.CANOPY_E2E_DB,
                                     '-f', path.join(ROOT, 'supabase/tools/reversion-0047.sql')], { encoding: 'utf8' });
        assert.strictEqual(r.status, 0, r.stderr);
        await until(async () => (await S.comoVisitante('/rest/v1/rpc/sitio_vivo')).status === 404, 15000, 'the function gone');
        sql(`update menu_items set price_crc = 2567 where name = 'Latte'`);
        const p = await S.publicar(lugar);
        assert.strictEqual(p.code, 3, p.out);
        assert.ok(/NO se publicó/.test(p.out), p.out);
        assert.strictEqual(fs.readFileSync(path.join(lugar, 'manifiesto.json'), 'utf8'), antes, 'the last good copy kept');
        let pg = await S.visita(browser, '/m.html', { lang: 'en' });
        await until(async () => (await precio(pg, '#menu .it', 'Latte')) === 2567, 15000, 'the QR menu from the tables');
        assert.ok(S.tablas(pg).includes('tabla:menu_categories'));
        assert.strictEqual(await pg.evaluate(() => HG_SITIO.activo), false, 'paused for an hour');
        assert.strictEqual(await pg.evaluate(() => HG_SITIO.info().ultimo), 'sin-funcion');
        assert.deepStrictEqual(pg.errors, []);
        await pg.context().close();
        pg = await S.visita(browser, '/room.html?r=' + room(), { lang: 'en' });
        await until(async () => (await precio(pg, '#cats .it', 'Latte')) === 2567, 15000, 'the room page from the tables');
        await pg.context().close();
        const a = await S.visita(browser, '/pantalla-menu.html?tv=menu-1', { viewport: TV, test: REGLA });
        await until(async () => (await A(a)).estado === 'al-dia', 20000, 'Screen A al día as before');
        await S.sleep(2500);
        assert.ok(S.funciones(a).includes('pantalla_sello'), 'Screen A: the question of version 4: ' + S.funciones(a).join(' '));
        assert.ok(S.tablas(a).includes('tabla:menu_categories'));
        assert.strictEqual(S.funciones(a).filter((f) => f === 'sitio_vivo').length, 1, 'asked once, then paused');
        assert.strictEqual(a.pedidos.filter((x) => x.que === 'rpc:sitio_vivo').length, 1);
        assert.strictEqual((await A(a)).estado, 'al-dia');
        await a.context().close();
        const b = await S.visita(browser, '/pantalla-promos.html?tv=promos-1', { viewport: TV, test: REGLA });
        await until(async () => (await B(b)).estado === 'al-dia', 20000, 'Screen B al día as before');
        await S.sleep(2000);
        assert.ok(S.funciones(b).includes('pantalla_sello') && S.funciones(b).includes('pantalla_datos'), S.funciones(b).join(' '));
        await b.context().close();
        const t = await S.visita(browser, '/tv.html', { viewport: TV });
        await until(() => S.tablas(t).includes('tabla:board_settings') && S.tablas(t).includes('tabla:menu_categories'), 15000, 'the old board from the tables');
        await until(async () => (await t.locator('#board .it').count()) > 0, 15000, 'the old board drawn');
        assert.deepStrictEqual(t.errors, []);
        await t.context().close();
      } finally { S.cerrarLugar(); }
    }
  },
  {
    name: 'C4 the room page with its code: room_lookup and its rules stay; an unknown code gets no menu from the page nor from sitio_menu_habitacion',
    run: async ({ browser }) => {
      const lugar = S.nuevoLugar();
      try {
        assert.strictEqual((await S.publicar(lugar)).code, 0);
        const pg = await S.visita(browser, '/room.html?r=NOEXISTE42', { lang: 'en' });
        await until(() => visible(pg, '#badView'), 15000, 'an unknown card');
        await S.sleep(1000);
        assert.deepStrictEqual(S.funciones(pg), ['room_lookup'], 'only the card checked');
        assert.deepStrictEqual(S.delLugar(pg), [], 'nothing read from the place');
        assert.strictEqual(await pg.locator('#cats .it').count(), 0);
        await pg.context().close();
        const malo = await S.comoVisitante('/rest/v1/rpc/sitio_menu_habitacion?p_code=NOEXISTE42');
        assert.deepStrictEqual(malo.body, { v: 1, ok: false, error: 'unknown_room' });
        const bueno = await S.comoVisitante('/rest/v1/rpc/sitio_menu_habitacion?p_code=' + encodeURIComponent(room()));
        assert.strictEqual(bueno.body.ok, true);
        assert.ok(Array.isArray(bueno.body.menu) && bueno.body.menu.length > 0);
        /* a deactivated room: room_lookup's own rule, through the function too */
        sql(`update rooms set active = false where number = 1`);
        const apagada = await S.comoVisitante('/rest/v1/rpc/sitio_menu_habitacion?p_code=' + encodeURIComponent(room()));
        assert.strictEqual(apagada.body.ok, false, JSON.stringify(apagada.body));
        assert.ok(!('menu' in apagada.body));
      } finally { S.cerrarLugar(); }
    }
  }
];
