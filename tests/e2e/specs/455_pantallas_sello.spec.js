/* Version 4 «Avisos y respaldo a la vista» (migration 0044, docs/PANTALLAS.md): the three TV pages ask «¿cambió algo?»
   (rpc/pantalla_sello, a few bytes) before downloading, and download only when the stamp changed. Held to:
   S1 requests and bytes per hour before (without the function: as today) and after, on Screen A, Screen B and the old
      board, measured over shortened intervals and scaled to the real ones (30 s, 30 s, 45 s);
   S2 a change appears within the same delay as before (the next cycle);
   S3 the stamp failing (500): everything as before, every cycle downloads, the prices stay verified;
   S4 the function missing (404, 0044 not applied or reverted): as before, and asked again only after the pause;
   S5 the freshness rule: an unchanged stamp confirms the prices (2 and 10 minutes, here shortened), and with no answer at
      all they age exactly as before;
   S6 a change made while the page downloads is not hidden by a quick change back (the stamp is held only when the
      question before and after the download agree);
   S7 a photo that failed is still asked for again after its retry time, with nothing downloaded (before version 4 every
      read did it);
   S8 a price changed and changed back WHILE the menu downloads (the database ends as it began, so the content alone
      looks unchanged): the in-between price does not stay on screen as «al día», because the stamp carries the
      version of each row (review 2026-12-09); on Screen A, Screen B and the old board, each with its own copy of the
      rule (integration review 2026-12-09). */
'use strict';
const assert = require('assert');
const { page, goto, until, sql } = require('../lib');

const API_PORT = String(Number(process.env.E2E_SITE_PORT || 8090) + 1000);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const SELLO = /\/rest\/v1\/rpc\/pantalla_sello/;
const sinFuncion = (route) => route.fulfill({ status: 404, contentType: 'application/json',
  body: JSON.stringify({ code: 'PGRST202', details: null, hint: null, message: 'Could not find the function public.pantalla_sello(p_pagina, p_tv) in the schema cache' }) });
const falla = (route) => route.fulfill({ status: 500, contentType: 'application/json', body: '{"code":"XX000","message":"boom"}' });

/* a TV page on its own device; every answer of the database stand-in is kept: when, what, its status and body size */
async function tv(browser, ruta, test, setup) {
  const pg = await page(browser, { viewport: { width: 1920, height: 1080 }, station: null, lang: 'es' });
  pg.api = [];
  pg.on('requestfinished', async (req) => {
    const u = new URL(req.url());
    if (u.port !== API_PORT) return;
    let status = 0, bytes = 0;
    try { const r = await req.response(); status = r ? r.status() : 0; bytes = r ? (await r.body()).length : 0; } catch (e) {}
    pg.api.push({ t: Date.now(), que: u.pathname.replace('/rest/v1/', '').replace('rpc/', ''), status, bytes });
  });
  pg.on('requestfailed', (req) => { const u = new URL(req.url()); if (u.port === API_PORT) pg.api.push({ t: Date.now(), que: u.pathname.replace('/rest/v1/', '').replace('rpc/', ''), status: 0, bytes: 0 }); });
  await pg.addInitScript((t) => { window.PANTALLA_TEST = t; }, test);
  if (setup) await setup(pg);
  await goto(pg, ruta);
  return pg;
}
/* what a page asked for during ms milliseconds, per kind */
async function medir(pg, ms) {
  await sleep(300);
  const t0 = Date.now();
  await sleep(ms);
  await sleep(400);   // the last answers' bodies
  const v = pg.api.filter((x) => x.t >= t0 && x.t < t0 + ms);
  const por = {};
  v.forEach((x) => { por[x.que] = por[x.que] || { n: 0, bytes: 0 }; por[x.que].n++; por[x.que].bytes += x.bytes; });
  return { n: v.length, bytes: v.reduce((s, x) => s + x.bytes, 0), por };
}
/* per hour at the page's real interval: what was asked per cycle, times the cycles of an hour */
const porHora = (m, ciclos, cicloReal) => ({ peticiones: Math.round(m.n / ciclos * 3600000 / cicloReal), bytes: Math.round(m.bytes / ciclos * 3600000 / cicloReal) });
const info = (pg) => pg.evaluate(() => PANTALLA.info());
const infoB = (pg) => pg.evaluate(() => PANTALLA_B.info());
const precios = (pg) => pg.evaluate(() => [...document.querySelectorAll('#main .page .it .pr')].map((e) => Number(e.textContent.replace(/\D/g, '')) || 0));
const CAPPU = () => Number(sql(`select price_crc from menu_items where name = 'Cappuccino'`));
function marca(title) {
  return sql(`with x as (insert into public.screen_slides (kind, title_es, title_en, starts_at, ends_at, sort, status)
              values ('marca', '${title}', '${title} (en)', now() - interval '1 hour', now() + interval '1 day', 1, 'activa') returning id) select id from x`);
}

module.exports.tests = [
  {
    name: 'S1 Screen A: before (no function) two downloads every cycle; after, one small question per cycle; S2 a price change still appears the next cycle',
    run: async ({ browser }) => {
      const T = { cada: 1000, revisar: 250 };
      const antes = await tv(browser, '/pantalla-menu.html?tv=menu-1', T, (pg) => pg.route(SELLO, sinFuncion));
      await until(async () => (await info(antes)).estado === 'al-dia', 15000, 'before: prices verified');
      const mA = await medir(antes, 8000);
      const despues = await tv(browser, '/pantalla-menu.html?tv=menu-1', T);
      await until(async () => { const i = await info(despues); return i.estado === 'al-dia' && i.sello.ultimo === 'igual'; }, 15000, 'after: prices verified by the stamp');
      const mD = await medir(despues, 8000);
      const hA = porHora(mA, 8, 30000), hD = porHora(mD, 8, 30000);
      // after: plus the hourly full download (the two lists and two questions)
      const lista = (m, k) => (m.por[k] ? m.por[k].bytes / m.por[k].n : 0);
      hD.bytes += Math.round(lista(mA, 'menu_categories') + lista(mA, 'pantalla_datos') + 2 * lista(mD, 'pantalla_sello')); hD.peticiones += 4;
      console.log(`        Screen A per hour (30 s): before ${hA.peticiones} requests, ${hA.bytes} bytes; after ${hD.peticiones} requests, ${hD.bytes} bytes`);
      assert.ok(mA.por.menu_categories && mA.por.menu_categories.n >= 6 && mA.por.pantalla_datos.n >= 6, 'before: both lists every cycle ' + JSON.stringify(mA.por));
      assert.ok(!mA.por.pantalla_sello, 'before: the missing function is not asked again within the pause');
      assert.ok(!mD.por.menu_categories && !mD.por.pantalla_datos && mD.por.pantalla_sello.n >= 6, 'after: only the question ' + JSON.stringify(mD.por));
      assert.ok(hD.peticiones <= hA.peticiones * 0.6, 'requests at most 60 % of before');
      assert.ok(hD.bytes <= hA.bytes * 0.1, 'bytes at most 10 % of before: ' + hD.bytes + ' vs ' + hA.bytes);
      // S2: the same price change, seen by both pages within the next cycle
      const t0 = Date.now();
      sql(`update menu_items set price_crc = 4321 where name = 'Cappuccino'`);
      await until(async () => (await precios(despues)).includes(4321), 4000, 'after: the new price within the next cycle');
      const tD = Date.now() - t0;
      await until(async () => (await precios(antes)).includes(4321), 4000, 'before: the new price');
      const tA = Date.now() - t0;
      console.log(`        a price change appeared after ${tA} ms before and ${tD} ms after (cycle 1000 ms)`);
      assert.ok(tD <= 3000, 'within the next cycle and its question: ' + tD);
      assert.deepStrictEqual([antes.errors, despues.errors], [[], []]);
    }
  },
  {
    name: 'S1/S2 Screen B and the old board: one question per cycle instead of the downloads; a new slide and a new tagline appear the next cycle',
    run: async ({ browser }) => {
      const T = { cada: 1000, revisar: 250 };
      const bA = await tv(browser, '/pantalla-promos.html?tv=promos-1', T, (pg) => pg.route(SELLO, sinFuncion));
      await until(async () => (await infoB(bA)).sello.ultimo === 'sin-funcion', 15000, 'Screen B without the function');
      await sleep(1500);
      const mA = await medir(bA, 6000);
      const bD = await tv(browser, '/pantalla-promos.html?tv=promos-1', T);
      await until(async () => (await infoB(bD)).sello.ultimo === 'igual', 15000, 'Screen B: unchanged');
      const mD = await medir(bD, 6000);
      const hA = porHora(mA, 6, 30000), hD = porHora(mD, 6, 30000);
      console.log(`        Screen B per hour (30 s): before ${hA.peticiones} requests, ${hA.bytes} bytes; after ${hD.peticiones} requests (+ 2 an hour), ${hD.bytes} bytes`);
      assert.ok(mA.por.pantalla_datos.n >= 4 && !mA.por.pantalla_sello, 'before: the slides every cycle');
      assert.ok(!mD.por.pantalla_datos && mD.por.pantalla_sello.n >= 4, 'after: only the question ' + JSON.stringify(mD.por));
      const id = marca('Sello 455');
      await until(async () => (await infoB(bD)).leidas.includes(id), 4000, 'Screen B: the new slide the next cycle');

      const tA = await tv(browser, '/tv.html', { cada: 1000 }, (pg) => pg.route(SELLO, sinFuncion));
      await sleep(2500);
      const oA = await medir(tA, 6000);
      const tD = await tv(browser, '/tv.html', { cada: 1000 });
      await until(async () => (await tD.evaluate(() => TABLERO.sello())).ultimo === 'igual', 15000, 'old board: unchanged');
      const oD = await medir(tD, 6000);
      const gA = porHora(oA, 6, 45000), gD = porHora(oD, 6, 45000);
      console.log(`        old board per hour (45 s): before ${gA.peticiones} requests, ${gA.bytes} bytes; after ${gD.peticiones} requests (+ 4 an hour), ${gD.bytes} bytes`);
      assert.ok(oA.por.menu_categories.n >= 4 && oA.por.board_settings.n >= 4 && oA.por.board_group_slides.n >= 4, 'before: three downloads a cycle');
      assert.ok(!oD.por.menu_categories && !oD.por.board_settings && !oD.por.board_group_slides && oD.por.pantalla_sello.n >= 4, 'after: only the question ' + JSON.stringify(oD.por));
      assert.ok(gD.bytes <= gA.bytes * 0.1, 'old board: bytes at most 10 % of before');
      sql(`update board_settings set tagline = 'Sello 455' where id = 1`);
      await until(async () => (await tD.evaluate(() => document.getElementById('tagline').textContent)) === 'Sello 455', 4000, 'old board: the new tagline the next cycle');
      assert.deepStrictEqual([bA.errors, bD.errors, tA.errors, tD.errors], [[], [], [], []]);
    }
  },
  {
    name: 'S3 the question fails (500): every cycle downloads as before, the prices stay verified and a change appears',
    run: async ({ browser }) => {
      const pg = await tv(browser, '/pantalla-menu.html?tv=menu-1', { cada: 1000, revisar: 250, fresco: 3000, vencido: 6000 }, (p) => p.route(SELLO, falla));
      await until(async () => (await info(pg)).estado === 'al-dia', 15000, 'prices verified');
      const m = await medir(pg, 5000);
      assert.ok(m.por.menu_categories.n >= 4 && m.por.pantalla_datos.n >= 4 && m.por.pantalla_sello.n >= 4, JSON.stringify(m.por));
      const i = await info(pg);
      assert.deepStrictEqual([i.estado, i.sello.ultimo, i.sello.iguales], ['al-dia', 'fallo', 0]);
      sql(`update menu_items set price_crc = 4322 where name = 'Cappuccino'`);
      await until(async () => (await precios(pg)).includes(4322), 4000, 'the new price');
      // Screen B and the old board, the same
      const b = await tv(browser, '/pantalla-promos.html?tv=promos-1', { cada: 1000, revisar: 250 }, (p) => p.route(SELLO, falla));
      await sleep(2000);
      const mb = await medir(b, 4000);
      assert.ok(mb.por.pantalla_datos.n >= 3, 'Screen B downloads every cycle ' + JSON.stringify(mb.por));
      const t = await tv(browser, '/tv.html', { cada: 1000 }, (p) => p.route(SELLO, falla));
      await sleep(2000);
      const mt = await medir(t, 4000);
      assert.ok(mt.por.menu_categories.n >= 3, 'the old board downloads every cycle ' + JSON.stringify(mt.por));
      assert.deepStrictEqual([pg.errors, b.errors, t.errors], [[], [], []]);
    }
  },
  {
    name: 'S4 the function missing (404): asked once, then not again until the pause is over; meanwhile everything as before',
    run: async ({ browser }) => {
      let preguntas = 0;
      const pg = await tv(browser, '/pantalla-menu.html?tv=menu-1', { cada: 1000, revisar: 250, selloPausa: 5000 },
        (p) => p.route(SELLO, (r) => { preguntas++; return sinFuncion(r); }));
      await until(async () => (await info(pg)).estado === 'al-dia', 15000, 'prices verified');
      await sleep(3000);
      assert.strictEqual(preguntas, 1, 'one question, then the pause');
      assert.strictEqual((await info(pg)).sello.ultimo, 'sin-funcion');
      assert.ok((await info(pg)).sello.bajadasMenu >= 3, 'the menu downloaded every cycle');
      await until(async () => preguntas >= 2, 6000, 'asked again after the pause');
      // the function back (0044 applied): the page uses it from the next question on
      await pg.unroute(SELLO);
      await until(async () => (await info(pg)).sello.ultimo === 'igual', 12000, 'the stamp in use once the function exists');
      assert.deepStrictEqual(pg.errors, []);
    }
  },
  {
    name: 'S5 the freshness rule: unchanged stamps keep the prices verified with no download; with no answer at all they age as before',
    run: async ({ browser, setOffline }) => {
      const pg = await tv(browser, '/pantalla-menu.html?tv=menu-1', { cada: 1000, revisar: 250, fresco: 3000, vencido: 6000 });
      await until(async () => (await info(pg)).sello.ultimo === 'igual', 15000, 'unchanged');
      const b0 = (await info(pg)).sello.bajadasMenu;
      for (let k = 0; k < 8; k++) { await sleep(1000); assert.strictEqual((await info(pg)).estado, 'al-dia', 'verified by the stamp after ' + (k + 1) + ' s'); }
      assert.strictEqual((await info(pg)).sello.bajadasMenu, b0, 'nothing downloaded: only the question');
      // no answer at all: the last confirmation ages as a read would
      setOffline(true);
      const t0 = Date.now();
      await until(async () => (await info(pg)).estado === 'por-confirmar', 8000, '«por confirmar»');
      const tPor = Date.now() - t0;
      await until(async () => (await info(pg)).estado === 'sin-verificar', 8000, 'no verified prices');
      const tSin = Date.now() - t0;
      assert.ok(tPor >= 1500 && tPor <= 4500 && tSin >= 4500 && tSin <= 7500, `aged as before: ${tPor} ms, ${tSin} ms`);
      setOffline(false);
      await until(async () => (await info(pg)).estado === 'al-dia', 8000, 'verified again');
      // Screen B: the same rule for its prices
      const b = await tv(browser, '/pantalla-promos.html?tv=promos-1', { cada: 1000, revisar: 250, fresco: 3000, vencido: 6000 });
      await until(async () => (await infoB(b)).sello.ultimo === 'igual', 15000, 'Screen B unchanged');
      for (let k = 0; k < 6; k++) { await sleep(1000); assert.strictEqual((await infoB(b)).estado, 'al-dia', 'Screen B verified by the stamp after ' + (k + 1) + ' s'); }
      assert.deepStrictEqual([pg.errors, b.errors], [[], []]);
    }
  },
  {
    name: 'S6 a price changed while the menu downloads, then changed back: the change back is seen (the stamp of that download was not held)',
    run: async ({ browser }) => {
      const p0 = CAPPU();
      let armado = false;
      const pg = await tv(browser, '/pantalla-menu.html?tv=menu-1', { cada: 1000, revisar: 250 },
        (p) => p.route(/\/rest\/v1\/menu_categories/, (r) => { if (armado) { armado = false; sql(`update menu_items set price_crc = 4323 where name = 'Cappuccino'`); } return r.continue(); }));
      await until(async () => (await info(pg)).sello.ultimo === 'igual', 15000, 'unchanged');
      // another item changes, so the next cycle downloads the menu; during that download Cappuccino changes too
      armado = true;
      sql(`update menu_items set price_crc = price_crc + 1 where name = 'Mocha'`);
      await until(async () => (await precios(pg)).includes(4323), 5000, 'the price read during the download');
      sql(`update menu_items set price_crc = ${p0} where name = 'Cappuccino'`);
      await until(async () => !(await precios(pg)).includes(4323), 5000, 'the change back seen within a cycle');
      assert.ok((await precios(pg)).includes(p0));
      assert.deepStrictEqual(pg.errors, []);
    }
  },
  {
    name: 'S7 a photo that failed is asked for again after its retry time although nothing is downloaded (before version 4 every read did it): Screen A, Screen B and the old board',
    run: async ({ browser }) => {
      const FOTO = 'https://fotos.test/sello-foto.png';
      const PNG = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==', 'base64');
      sql(`update public.menu_items set photo_url = '${FOTO}' where name = 'Latte';
           update public.screens set promo_mode = 'intercalar' where id = 'menu-1'`);
      sql(`insert into public.screen_slides (kind, menu_item_id, starts_at, ends_at, sort, status)
           values ('producto', (select id from public.menu_items where name = 'Latte'), now() - interval '1 hour', now() + interval '1 day', 1, 'activa')`);
      const estado = { bien: false };
      const foto = (pedidas) => (p) => p.route(FOTO, (r) => { pedidas.push({ t: Date.now(), bien: estado.bien });
        return estado.bien ? r.fulfill({ status: 200, contentType: 'image/png', body: PNG }) : r.fulfill({ status: 404, body: 'not found' }); });
      const bajadas = (pg, desde) => pg.api.filter((x) => x.t >= desde && /^(menu_categories|pantalla_datos|board_settings|board_group_slides)$/.test(x.que)).length;
      // Screen A and Screen B: the failed photo of the product slide is asked for again every retry time, with only the question going out
      for (const [ruta, inf] of [['/pantalla-menu.html?tv=menu-1', info], ['/pantalla-promos.html?tv=promos-1', infoB]]) {
        estado.bien = false;
        const pedidas = [];
        const pg = await tv(browser, ruta, { cada: 250, revisar: 200, reintento: 1500 }, foto(pedidas));
        await until(async () => (await inf(pg)).sello.ultimo === 'igual' && pedidas.length >= 1, 15000, ruta + ': unchanged, the photo asked for once');
        /* 6 s watched with a read every 250 ms: asked for again (by the page's preload; on a slide being drawn, also by
           its picture), and by the retry time (1.5 s), not on every one of the 24 cycles (the retry time itself is
           held by 380 P26) */
        const t0 = Date.now();
        await sleep(6000);
        const n = pedidas.filter((x) => x.t >= t0 && x.t < t0 + 6000).length;
        assert.ok(n >= 2 && n <= 10, ruta + ': asked for again by its retry time, not every cycle: ' + n + ' requests in 6 s');
        assert.strictEqual(bajadas(pg, t0), 0, ruta + ': nothing downloaded meanwhile ' + JSON.stringify(pg.api.filter((x) => x.t >= t0).map((x) => x.que)));
        estado.bien = true;
        await until(() => pedidas.some((x) => x.bien), 5000, ruta + ': asked for again once it answers');
        assert.deepStrictEqual(pg.errors, []);
        await pg.context().close();
      }
      /* the old board: a menu photo that failed is asked for again once its retry time is up (5 minutes on a TV, 1.5 s
         here: the board's one copy of each photo, 445 C4), the board drawn from what it holds meanwhile, not on every cycle */
      estado.bien = false;
      const pedidas = [];
      const t = await tv(browser, '/tv.html', { cada: 500, foto: 1500 }, foto(pedidas));
      const latte = () => t.evaluate(() => { const r = [...document.querySelectorAll('#pages .it')].find((x) => /Latte/.test(x.querySelector('.nm').textContent));
        const im = r && r.querySelector('img.ph'); return r ? (im ? (im.complete && im.naturalWidth > 0 ? 'foto' : 'cargando') : 'sin-foto') : 'no-esta'; });
      await until(async () => (await t.evaluate(() => TABLERO.sello())).ultimo === 'igual' && (await latte()) === 'sin-foto', 15000, 'the board: unchanged, the Latte photo failed');
      const t0 = Date.now();
      await sleep(8000);
      const n = pedidas.filter((x) => x.t >= t0 && x.t < t0 + 8000).length;
      assert.ok(n >= 2 && n <= 8, 'the board: asked for again by its retry time, not on every one of the 16 cycles: ' + n + ' requests in 8 s');
      estado.bien = true;
      await until(async () => (await latte()) === 'foto', 6000, 'the board: the photo back within its retry time and a cycle');
      assert.strictEqual(bajadas(t, t0), 0, 'the board: nothing downloaded meanwhile ' + JSON.stringify(t.api.filter((x) => x.t >= t0).map((x) => x.que)));
      assert.deepStrictEqual(t.errors, []);
    }
  },
  {
    name: 'S8 a price changed and changed back during the menu download (A, B, A): the in-between price does not stay on screen',
    run: async ({ browser }) => {
      const p0 = CAPPU();
      let armado = false;
      const pg = await tv(browser, '/pantalla-menu.html?tv=menu-1', { cada: 1000, revisar: 250 },
        (p) => p.route(/\/rest\/v1\/menu_categories/, async (r) => {
          if (!armado) return r.continue();
          armado = false;
          sql(`update menu_items set price_crc = 4999 where name = 'Cappuccino'`);
          const resp = await r.fetch();
          const body = await resp.text();
          sql(`update menu_items set price_crc = ${p0} where name = 'Cappuccino'`);   // back, before the page has the answer
          return r.fulfill({ response: resp, body });
        }));
      await until(async () => (await info(pg)).sello.ultimo === 'igual', 15000, 'unchanged');
      armado = true;
      sql(`update menu_items set price_crc = price_crc + 1 where name = 'Mocha'`);   // another item: the next cycle downloads
      await until(async () => (await precios(pg)).includes(4999), 6000, 'the in-between price, read during the download');
      await until(async () => { const pr = await precios(pg); return !pr.includes(4999) && pr.includes(p0); }, 6000,
        'the price the database holds again, within a few cycles (the reviewer saw 4999 «al día» for 12 s and on)');
      assert.strictEqual(CAPPU(), p0);
      assert.deepStrictEqual(pg.errors, []);
    }
  },
  {
    name: 'S8 Screen B and the old board too (each page has its own copy of the rule): a price changed and changed back during their download (A, B, A) does not stay on screen',
    run: async ({ browser }) => {
      let armado = false;
      /* the first request matching re after armado: the price becomes 4999 while the database reads it, and goes back to
         p before the page has the answer (the database ends as it began) */
      const aba = (re, nombre, p) => (pg) => pg.route(re, async (r) => {
        if (!armado) return r.continue();
        armado = false;
        sql(`update menu_items set price_crc = 4999 where name = '${nombre}'`);
        const resp = await r.fetch();
        const body = await resp.text();
        sql(`update menu_items set price_crc = ${p} where name = '${nombre}'`);
        return r.fulfill({ response: resp, body });
      });
      // Screen B: a product slide of the Latte, read through rpc/pantalla_datos
      sql(`insert into public.screen_slides (kind, menu_item_id, starts_at, ends_at, sort, status)
           values ('producto', (select id from public.menu_items where name = 'Latte'), now() - interval '1 hour', now() + interval '1 day', 1, 'activa')`);
      const l0 = Number(sql(`select price_crc from menu_items where name = 'Latte'`));
      const b = await tv(browser, '/pantalla-promos.html?tv=promos-1', { cada: 1000, revisar: 250 }, aba(/\/rest\/v1\/rpc\/pantalla_datos/, 'Latte', l0));
      const precioB = () => b.evaluate(() => { const e = document.querySelector('#stage:not(.apagado) .capa.on .precio'); return e ? Number(e.textContent.replace(/\D/g, '')) : null; });
      await until(async () => (await infoB(b)).sello.ultimo === 'igual' && (await precioB()) === l0, 15000, 'Screen B: unchanged, the Latte slide on screen');
      armado = true;
      sql(`update menu_items set price_crc = price_crc + 1 where name = 'Mocha'`);   // another item: the next cycle downloads
      await until(async () => (await precioB()) === 4999, 6000, 'Screen B: the in-between price, read during the download');
      await until(async () => (await precioB()) === l0, 6000, 'Screen B: the price the database holds again, within a few cycles');
      await sleep(2000);
      assert.strictEqual(await precioB(), l0, 'Screen B: and it stays');
      assert.deepStrictEqual(b.errors, []);
      await b.context().close();
      // the old board (tv.html): the menu download (menu_categories with its items); its rows show the Spanish names
      const c0 = CAPPU();
      const t = await tv(browser, '/tv.html', { cada: 1000 }, aba(/\/rest\/v1\/menu_categories/, 'Cappuccino', c0));
      const precioT = () => t.evaluate(() => {
        const r = [...document.querySelectorAll('#pages .it')].find((x) => ['Capuchino', 'Cappuccino'].includes(x.querySelector('.nm').textContent.trim()));
        return r ? Number(r.querySelector('.pr').textContent.replace(/\D/g, '')) : null; });
      await until(async () => (await t.evaluate(() => TABLERO.sello())).ultimo === 'igual' && (await precioT()) === c0, 15000, 'the old board: unchanged, the Cappuccino row');
      armado = true;
      sql(`update menu_items set price_crc = price_crc + 1 where name = 'Mocha'`);
      await until(async () => (await precioT()) === 4999, 6000, 'the old board: the in-between price, read during the download');
      await until(async () => (await precioT()) === c0, 6000, 'the old board: the price the database holds again, within a few cycles');
      await sleep(2000);
      assert.strictEqual(await precioT(), c0, 'the old board: and it stays');
      assert.strictEqual(CAPPU(), c0);
      assert.deepStrictEqual(t.errors, []);
    }
  }
];
