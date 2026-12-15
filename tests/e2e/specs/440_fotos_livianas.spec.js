/* Version 2 «Fotos livianas» (docs/ACTIVACION-FOTOS.md): the Menu Manager reduces every photo on the device before it
   uploads it and never uploads the file as chosen (a large file and a thumbnail, new names, a year of cache, EXIF
   orientation applied, camera and GPS gone, transparency kept as PNG, HEIC and non-pictures refused in Spanish); the
   owner with the phone code reduces the photos saved before (nothing deleted or overwritten, resumable, a record that
   survives a reload, an undo that never puts an old photo over a newer one); the QR menu, the home page and the room
   page show the thumbnails, lazy before the address, with their size; and a byte budget: what those three pages ask of
   Supabase with every photo loaded (the worst case), with every file at the real weights of 2026-11-29 and then reduced
   to its cap. */
'use strict';
const assert = require('assert');
const { page, goto, until, sql, STAFF, PINS } = require('../lib');
const gw = require('../gateway');
const F = require('../fotos-prueba');

const id = (name) => sql(`select id from menu_items where name = '${name}'`);
const photoOf = (name) => sql(`select coalesce(photo_url, '') from menu_items where name = '${name}'`);
const KB = 1024;
/* R7: the photos a page asks of Supabase, and each file's cap (fotos-reducir.js, GRANDE and MINI: a thumbnail at most
   60 KB, 120 KB as a PNG with transparency; a large photo at most 350 KB, 700 KB as a PNG); an original has none */
const FOTO = 'img[src*="/storage/v1/object/public/"]';
const TOPES = { 't.jpg': 60 * KB, 't.png': 120 * KB, 'g.jpg': 350 * KB, 'g.png': 700 * KB };
const tope = (key) => { const m = /\.([tg]\.(?:jpg|png))$/.exec(key || ''); return m ? TOPES[m[1]] : Infinity; };
const sinMetadatos = (b) => !/Exif|CamaraPrueba|ModeloSecreto|GPS/.test(b.toString('latin1'));

async function admin(browser, opts) {
  const pg = await page(browser, Object.assign({ login: 'owner', aal: 'aal2', lang: 'es' }, opts || {}));
  await goto(pg, '/admin');
  await until(async () => (await pg.locator('.item').count()) > 0, 15000, 'the Menu Manager loaded');
  return pg;
}
/* the photo square of a product, then the file, as the owner picks it on the device */
async function subir(pg, item, file) {
  /* by its label (lang.js translates some product names on this page, never the label's name) */
  const tile = pg.locator(`button.ph[aria-label="Cambiar la foto de ${item}"], button.ph[aria-label="Change photo for ${item}"]`);
  const [fc] = await Promise.all([pg.waitForEvent('filechooser'), tile.click()]);
  await fc.setFiles(file);
}
const toast = (pg) => pg.evaluate(() => document.getElementById('toast').textContent);
const ocupado = (pg) => pg.evaluate(() => !!(window.red && window.red.busy));
const msg = (pg) => pg.evaluate(() => document.getElementById('redMsg').textContent.trim());
/* the record's files: a line before each change, its outcome after it */
const lineas = () => F.nombres('registro-fotos/').filter((n) => !/\.resultado\.json$/.test(n)).length;
const resultados = () => F.nombres('registro-fotos/').filter((n) => /\.resultado\.json$/.test(n)).length;
async function presionar(pg, sel) {
  await pg.click(sel);
  await until(async () => !(await ocupado(pg)) && (await msg(pg)) && !/^Reduc/.test(await msg(pg)), 60000, 'the button finished');
}

module.exports.tests = [
  {
    name: 'R1: a new phone photo (EXIF turned, camera and GPS) goes up reduced: a large JPEG of at most 1600 px and 350 KB, its thumbnail of 480 px and 60 KB, new names, a year of cache, upright, no metadata; the file as chosen never goes up',
    run: async ({ browser }) => {
      F.limpiarStore();
      try {
        const pg = await admin(browser);
        const latte = id('Latte');
        /* a landscape picture stored sideways, as a phone held upright writes it: EXIF orientation 6 */
        const original = F.conExif(await F.dibujar(pg, { w: 3000, h: 2000, ruido: 0.3 }), { orientacion: 6 });
        assert.ok(/CamaraPrueba/.test(original.toString('latin1')) && F.marcasJpeg(original)[0] === 'E1', 'the test photo carries EXIF');
        await subir(pg, 'Latte', { name: 'IMG_2041.jpg', mimeType: 'image/jpeg', buffer: original });
        await until(() => /\.g\.jpg$/.test(photoOf('Latte')), 30000, 'the product points at the large file');
        const names = F.nombres();
        assert.strictEqual(names.length, 2, 'two files, no more: ' + names.join(' '));
        const g = names.find((n) => /\.g\.jpg$/.test(n)), t = names.find((n) => /\.t\.jpg$/.test(n));
        assert.match(g, new RegExp('^' + latte + '-\\d{13}-(\\d+)x(\\d+)\\.g\\.jpg$'), 'the large file: <product>-<moment>-<w>x<h>.g.jpg');
        assert.strictEqual(t, g.replace(/\.g\.jpg$/, '.t.jpg'), 'its thumbnail: the same name with .t');
        assert.strictEqual(photoOf('Latte'), F.PUB + g, 'photo_url is the large file (every page and TV keeps working)');
        const G = F.leer(g), T = F.leer(t), mg = F.medidas(G), mt = F.medidas(T);
        assert.ok(G.length <= 350 * KB, 'large at most 350 KB: ' + G.length);
        assert.ok(T.length <= 60 * KB, 'thumbnail at most 60 KB: ' + T.length);
        assert.ok(mg.h > mg.w && Math.max(mg.w, mg.h) <= 1600, 'large upright (the EXIF turn applied) and at most 1600 px: ' + JSON.stringify(mg));
        assert.deepStrictEqual([mt.w, mt.h], [320, 480], 'thumbnail upright, long side 480 px');
        assert.strictEqual(g, `${latte}-${g.split('-')[5]}-${mg.w}x${mg.h}.g.jpg`, 'the size in the name is the real one');
        for (const [n, b] of [[g, G], [t, T]]) {
          assert.ok(!F.marcasJpeg(b).some((m) => /^E[1-9A-F]$|^FE$/.test(m)), n + ': no APP1-APP15 or comment segment: ' + F.marcasJpeg(b).join(' '));
          assert.ok(sinMetadatos(b), n + ': no EXIF, camera or GPS bytes');
          assert.strictEqual(gw.STORE.get('menu-photos/' + n).cache, 31536000, n + ': a year of cache (the name is new each time)');
          assert.strictEqual(gw.STORE.get('menu-photos/' + n).type, 'image/jpeg');
        }
        assert.ok(![...gw.STORE.values()].some((o) => o.body.equals(original)), 'the file as chosen is nowhere in Storage');
        await until(async () => (await toast(pg)) === 'Foto actualizada', 8000, 'the toast in Spanish');
        /* the Menu Manager's own square shows the thumbnail */
        await until(() => pg.evaluate((t) => [...document.querySelectorAll('.item .ph img')].some((i) => i.src.endsWith(t)), t), 8000, 'its square shows the thumbnail');
        assert.deepStrictEqual(pg.errors, []);
        assert.strictEqual(pg.supabaseHits, 0);
      } finally { F.limpiarStore(); }
    }
  },
  {
    name: 'R2: transparency is kept (PNG, never flattened onto black, at most 700 KB and 120 KB), also for an SVG (never flattened onto white); a heavy opaque PNG like November\'s 13 becomes a JPEG under 350 KB',
    run: async ({ browser }) => {
      F.limpiarStore();
      try {
        const pg = await admin(browser);
        await subir(pg, 'Mocha', { name: 'logo.png', mimeType: 'image/png', buffer: await F.dibujar(pg, { w: 1200, h: 900, ruido: 0.2, tipo: 'image/png', alfa: true }) });
        await until(() => /\.g\.png$/.test(photoOf('Mocha')), 30000, 'a PNG kept');
        const g = F.nombres().find((n) => /\.g\.png$/.test(n)), t = g.replace(/\.g\.png$/, '.t.png');
        const G = F.leer(g), T = F.leer(t);
        assert.ok(T, 'its thumbnail is a PNG too');
        assert.ok(G.length <= 700 * KB && T.length <= 120 * KB, 'large ≤ 700 KB, thumbnail ≤ 120 KB: ' + G.length + ' ' + T.length);
        for (const b of [G, T]) assert.ok(F.trozosPng(b).every((c) => ['IHDR', 'PLTE', 'tRNS', 'IDAT', 'IEND', 'sRGB', 'gAMA', 'cHRM', 'pHYs'].includes(c)), 'no text, EXIF or time chunk: ' + F.trozosPng(b));
        /* drawn again in the page: the corner is transparent, the middle opaque */
        const px = await pg.evaluate(async (u) => {
          const im = new Image(); im.crossOrigin = 'anonymous'; im.src = u; await im.decode();
          const c = document.createElement('canvas'); c.width = im.naturalWidth; c.height = im.naturalHeight;
          const x = c.getContext('2d'); x.drawImage(im, 0, 0);
          return [x.getImageData(2, 2, 1, 1).data[3], x.getImageData(c.width / 2, c.height / 2, 1, 1).data[3]];
        }, F.PUB + g);
        assert.deepStrictEqual(px, [0, 255], 'the corner still transparent (not black), the middle opaque');
        /* an SVG with a transparent background (its first bytes name no format): its transparency is looked for too */
        const svg = Buffer.from('<svg xmlns="http://www.w3.org/2000/svg" width="800" height="600"><circle cx="400" cy="300" r="250" fill="#2a7a4a"/></svg>');
        await subir(pg, 'Espresso', { name: 'logo.svg', mimeType: 'image/svg+xml', buffer: svg });
        await until(() => /\.g\.png$/.test(photoOf('Espresso')), 30000, 'an SVG with transparency becomes a PNG');
        const spx = await pg.evaluate(async (u) => {
          const im = new Image(); im.crossOrigin = 'anonymous'; im.src = u; await im.decode();
          const c = document.createElement('canvas'); c.width = im.naturalWidth; c.height = im.naturalHeight;
          const x = c.getContext('2d'); x.drawImage(im, 0, 0);
          return [x.getImageData(2, 2, 1, 1).data[3], x.getImageData(c.width / 2, c.height / 2, 1, 1).data[3]];
        }, photoOf('Espresso'));
        assert.deepStrictEqual(spx, [0, 255], 'the SVG\'s corner still transparent (not white)');
        /* November's kind of file: a PNG of 1374 x 1145 without transparency, megabytes heavy */
        const png = await F.dibujar(pg, { w: 1374, h: 1145, ruido: 0.5, tipo: 'image/png' });
        assert.ok(png.length > 2000 * KB, 'the test PNG weighs like November\'s: ' + png.length);
        await subir(pg, 'Cappuccino', { name: 'cappuccino.png', mimeType: 'image/png', buffer: png });
        await until(() => /\.g\.jpg$/.test(photoOf('Cappuccino')), 30000, 'an opaque PNG becomes a JPEG');
        const big = F.leer(photoOf('Cappuccino').slice(F.PUB.length));
        assert.ok(big.length <= 350 * KB, 'under 350 KB: ' + big.length);
        assert.deepStrictEqual(pg.errors, []);
      } finally { F.limpiarStore(); }
    }
  },
  {
    name: 'R3: a HEIC photo this browser cannot read, a file that is no picture and one over 25 MB are refused with a Spanish message; nothing goes up and the product keeps its photo',
    run: async ({ browser }) => {
      F.limpiarStore();
      try {
        sql(`update menu_items set photo_url = 'https://d2ol7oe51mr4n9.cloudfront.net/x/latte.jpg' where name = 'Latte'`);
        const pg = await admin(browser);
        const heic = Buffer.concat([Buffer.from([0, 0, 0, 0x18]), Buffer.from('ftypheic'), Buffer.from([0, 0, 0, 0]), Buffer.from('mif1heic'), Buffer.alloc(4000, 7)]);
        await subir(pg, 'Latte', { name: 'IMG_0001.HEIC', mimeType: 'image/heic', buffer: heic });
        /* waited for in Spanish (lang.js translates the toast just after the page writes it in English) */
        const heicEs = 'Este aparato no puede leer fotos HEIC. Elija la foto en JPEG o PNG (en un iPhone: Ajustes › Cámara › Formatos › Más compatible) o tómela de nuevo.';
        await until(async () => (await toast(pg)) === heicEs, 8000, 'the HEIC message, in Spanish');
        await subir(pg, 'Latte', { name: 'menu.pdf', mimeType: 'application/pdf', buffer: Buffer.from('%PDF-1.4 no es una foto') });
        await until(async () => /no se pudo leer como foto/.test(await toast(pg)), 8000, 'the message for a file that is no picture');
        assert.strictEqual(await toast(pg), 'Ese archivo no se pudo leer como foto. Elija una foto JPEG o PNG.');
        await subir(pg, 'Latte', { name: 'enorme.jpg', mimeType: 'image/jpeg', buffer: Buffer.alloc(26 * 1024 * 1024, 1) });
        await until(async () => /25 MB/.test(await toast(pg)), 8000, 'the message for a file over 25 MB');
        assert.strictEqual(await toast(pg), 'Esa foto es muy grande. Elija una de menos de 25 MB.');
        assert.deepStrictEqual(F.nombres(), [], 'nothing went up');
        assert.strictEqual(photoOf('Latte'), 'https://d2ol7oe51mr4n9.cloudfront.net/x/latte.jpg', 'the product keeps its photo');
        assert.deepStrictEqual(pg.errors, []);
      } finally { F.limpiarStore(); }
    }
  },
  {
    name: 'R4: «Reducir las fotos guardadas»: each Supabase original reduced and pointed at, nothing deleted or overwritten; a photo changed meanwhile is left alone; a failed one is done on the next press; the record survives a reload; the undo puts back only what still shows the reduced photo, never over a newer one; a second press uploads nothing twice',
    run: async ({ browser }) => {
      F.limpiarStore();
      try {
        const pg0 = await page(browser, { lang: 'en' }); await goto(pg0, '/robots.txt');
        const ids = { latte: id('Latte'), capu: id('Cappuccino'), mocha: id('Mocha'), carrot: id('Carrot Cake'), espresso: id('Espresso'), tea: id('Tea') };
        /* the originals: November's heavy PNG, a phone JPEG with GPS, a PNG with transparency in a folder (a name not of the
           Menu Manager's kind), one whose download fails on the first press; and three that are no originals */
        const orig = {
          latte: [ids.latte + '-1761700000000.png', await F.dibujar(pg0, { w: 1374, h: 1145, ruido: 0.5, tipo: 'image/png' }), 'image/png'],
          capu: [ids.capu + '-1761700000001.jpg', F.conExif(await F.dibujar(pg0, { w: 1600, h: 1200, ruido: 0.2 }), { orientacion: 1 }), 'image/jpeg'],
          mocha: ['viejas/mocha.png', await F.dibujar(pg0, { w: 900, h: 900, ruido: 0.1, tipo: 'image/png', alfa: true }), 'image/png'],
          carrot: [ids.carrot + '-1761700000003.jpg', F.conExif(await F.dibujar(pg0, { w: 2000, h: 1500, ruido: 0.2 }), { orientacion: 1 }), 'image/jpeg']
        };
        await pg0.context().close();
        for (const k of Object.keys(orig)) { F.guardar(orig[k][0], orig[k][1], orig[k][2]); sql(`update menu_items set photo_url = '${F.PUB + orig[k][0]}' where id = '${ids[k]}'`); }
        F.guardar('pantallas/5e0e.jpg', Buffer.from('x'), 'image/jpeg');
        sql(`update menu_items set photo_url = '${F.PUB}${ids.espresso}-1765000000000-1600x1200.g.jpg' where id = '${ids.espresso}';
             update menu_items set photo_url = 'https://d2ol7oe51mr4n9.cloudfront.net/x/tea.jpg' where id = '${ids.tea}'`);
        const before = new Map([...gw.STORE].map(([k, o]) => [k, Buffer.from(o.body)]));
        const pg = await admin(browser);
        await until(async () => /por reducir: 4\. Reducidas con este botón: 0\./.test(await pg.textContent('#redStatus')), 10000, 'four to reduce: ' + await pg.textContent('#redStatus'));
        assert.strictEqual(await pg.isVisible('#redGo'), true, 'the button, for the owner with the code');
        /* on the first press: Carrot Cake's download fails; Cappuccino's photo changes on another device just before it is pointed at */
        await pg.route(F.PUB + orig.carrot[0], (r) => r.abort());
        const nuevaCapu = F.PUB + ids.capu + '-1765000000009-1600x1200.g.jpg';
        await pg.route(/\/rest\/v1\/menu_items\?/, async (r) => {
          if (r.request().method() === 'PATCH' && r.request().url().includes(ids.capu)) sql(`update menu_items set photo_url = '${nuevaCapu}' where id = '${ids.capu}'`);
          return r.continue();
        });
        await presionar(pg, '#redGo');
        const m1 = await msg(pg);
        assert.match(m1, /^Listo: 2 fotos reducidas, [\d,]+ MB → [\d,]+ MB\. Los originales quedan en Storage\./, m1);
        assert.match(m1, /Quedaron como estaban porque su foto cambió mientras tanto: Cappuccino\./, m1);
        assert.match(m1, /No se pudieron reducir: Carrot Cake\. Presione el botón otra vez para seguir con ellas\./, m1);
        assert.match(photoOf('Latte'), new RegExp('^' + F.PUB.replace(/[.?]/g, '\\$&') + ids.latte + '-1761700000000-\\d+x\\d+\\.g\\.jpg$'), 'Latte: the original\'s moment kept in the new name');
        assert.match(photoOf('Mocha'), new RegExp(ids.mocha + '-r[0-9a-f]{8}-\\d+x\\d+\\.g\\.png$'), 'Mocha: transparency, PNG; a fingerprint of the old name');
        assert.strictEqual(photoOf('Cappuccino'), nuevaCapu, 'Cappuccino keeps the photo given meanwhile');
        assert.strictEqual(photoOf('Carrot Cake'), F.PUB + orig.carrot[0], 'Carrot Cake still its original');
        assert.strictEqual(photoOf('Espresso'), `${F.PUB}${ids.espresso}-1765000000000-1600x1200.g.jpg`, 'an already reduced photo untouched');
        assert.strictEqual(photoOf('Tea'), 'https://d2ol7oe51mr4n9.cloudfront.net/x/tea.jpg', 'a photo outside the bucket untouched');
        for (const [k, b] of before) assert.ok(gw.STORE.has(k) && gw.STORE.get(k).body.equals(b), 'never deleted or overwritten: ' + k);
        for (const n of F.nombres().filter((x) => /\.[gt]\.(jpg|png)$/.test(x))) assert.ok(sinMetadatos(F.leer(n)) && F.leer(n).length <= 700 * KB, n + ': light and without metadata');
        assert.deepStrictEqual([lineas(), resultados()], [3, 3], 'a record line before each change and its outcome after it (Cappuccino\'s included: not applied)');
        /* the second press: only Carrot Cake */
        await pg.unroute(F.PUB + orig.carrot[0]); await pg.unrouteAll();
        await presionar(pg, '#redGo');
        assert.match(await msg(pg), /^Listo: 1 foto reducida, [\d,]+ MB → [\d,]+ MB\. El original queda en Storage\.$/, await msg(pg));
        assert.match(photoOf('Carrot Cake'), /\.g\.jpg$/);
        const mochaReducida = photoOf('Mocha');
        /* a reload: the record and the state are read again */
        await pg.reload(); await until(async () => /por reducir: 0\. Reducidas con este botón: 3\./.test(await pg.textContent('#redStatus')), 10000, 'the state after a reload');
        /* the page writes the record in English and lang.js translates it on the next frame (a MutationObserver): read it
           once translated (2026-12-09, Chromium 158 once read it in the frame between) */
        await until(async () => (await pg.textContent('#redLogSum')) === 'Registro de cambios (4)', 10000, 'the record translated').catch(() => {});
        assert.strictEqual(await pg.textContent('#redLogSum'), 'Registro de cambios (4)');
        const rows = await pg.$$eval('#redList li', (l) => l.map((x) => x.textContent));
        assert.ok(rows.some((r) => /Cappuccino, reducida de \d+ KB a \d+ KB · no se aplicó \(otro aparato ya lo había hecho, o la foto había cambiado\)$/.test(r)), 'a line whose change did not happen says so: ' + rows.join(' | '));
        assert.ok(rows.some((r) => /Latte, reducida de \d+ KB a \d+ KB · muestra la foto reducida/.test(r)), rows.join(' | '));
        assert.strictEqual(await pg.isDisabled('#redGo'), true, 'nothing left to reduce');
        /* the undo: Latte got a newer photo since: it must keep it */
        const nuevaLatte = F.PUB + ids.latte + '-1765000000010-1600x1200.g.jpg';
        sql(`update menu_items set photo_url = '${nuevaLatte}' where id = '${ids.latte}'`);
        /* a forged line in the record (anyone with a manager's code can write that folder): Latte «reduced» from an address
           outside the bucket to the photo it shows now; Undo must never set that address */
        F.guardar('registro-fotos/20991231T000000000Z-' + ids.latte + '-reducir.json', Buffer.from(JSON.stringify({ v: 1, accion: 'reducir', producto: ids.latte,
          nombre: 'Latte', antes: 'https://malo.prueba.invalid/x.jpg', despues: nuevaLatte, bytes_antes: 1, bytes_despues: 1, en: '2099-12-31T00:00:00.000Z' })), 'application/json');
        await pg.reload(); await until(async () => /Reducidas con este botón: 2\./.test(await pg.textContent('#redStatus')), 10000, 'two still showing the reduced photo');
        /* while the undo runs, Carrot Cake gets a newer photo on another device, just before its update */
        const nuevaCarrot = F.PUB + ids.carrot + '-1765000000011-1600x1200.g.jpg';
        await pg.route(/\/rest\/v1\/menu_items\?/, async (r) => {
          if (r.request().method() === 'PATCH' && r.request().url().includes(ids.carrot)) sql(`update menu_items set photo_url = '${nuevaCarrot}' where id = '${ids.carrot}'`);
          return r.continue();
        });
        let asked = '';
        pg.onDialog = async (d) => { asked = d.message(); await d.accept(); };
        await presionar(pg, '#redUndo');
        await pg.unrouteAll();
        assert.match(asked, /^Deshacer vuelve a poner la foto original/, 'the confirmation, in Spanish');
        assert.match(await msg(pg), /^Deshecho: 1 foto devuelta\. Quedaron como están \(su foto cambió después\): Latte, Carrot Cake\.$/, await msg(pg));
        assert.strictEqual(photoOf('Latte'), nuevaLatte, 'the newer photo is never covered by an old one (nor by the forged line\'s address)');
        assert.strictEqual(photoOf('Mocha'), F.PUB + orig.mocha[0], 'Mocha back to its original');
        assert.strictEqual(photoOf('Carrot Cake'), nuevaCarrot, 'Carrot Cake keeps the photo given during the undo');
        assert.strictEqual(photoOf('Cappuccino'), nuevaCapu, 'Cappuccino never touched');
        assert.deepStrictEqual([lineas(), resultados()], [7, 6], 'two more lines with their outcomes (and the forged file)');
        assert.strictEqual(await pg.isDisabled('#redUndo'), true, 'nothing left to undo');
        /* pressed again: Mocha only; another device sets the same reduced photo first (both presses give the same names):
           said as such, not as «changed»; the same names, nothing uploaded twice */
        await pg.route(/\/rest\/v1\/menu_items\?/, async (r) => {
          if (r.request().method() === 'PATCH' && r.request().url().includes(ids.mocha)) sql(`update menu_items set photo_url = '${mochaReducida}' where id = '${ids.mocha}'`);
          return r.continue();
        });
        const files = F.nombres().filter((x) => !/^registro-fotos\//.test(x)).length;
        await presionar(pg, '#redGo');
        await pg.unrouteAll();
        assert.strictEqual(await msg(pg), 'Ya las había reducido otro aparato: Mocha.');
        assert.strictEqual(photoOf('Mocha'), mochaReducida);
        assert.strictEqual(F.nombres().filter((x) => !/^registro-fotos\//.test(x)).length, files, 'no new photo file: the same names were already there');
        /* the record after a reload: what did not happen says so; the forged line is not shown. A reload loads the menu
           twice (refreshAuth at the start and again on the sign-in event), and each load draws the record anew in English,
           which lang.js turns into Spanish one frame later: the lines are read once they are Spanish themselves, not when
           the summary was (it could be the first drawing's, and the lines the second's, still in English) */
        await pg.reload();
        let rows2 = [];
        await until(async () => {
          const sum = await pg.textContent('#redLogSum');
          rows2 = await pg.$$eval('#redList li', (l) => l.map((x) => x.textContent));
          if (sum !== 'Registro de cambios (7)' || rows2.length !== 7 || rows2.some((r) => /reduced from|put back|not applied|changed since|shows the/.test(r))) {
            throw new Error(sum + ' | ' + rows2.join(' | '));
          }
          return true;
        }, 10000, 'seven lines of this button, in Spanish');
        assert.ok(rows2.some((r) => /Carrot Cake, se devolvió la original · no se aplicó \(otro aparato ya lo había hecho, o la foto había cambiado\)$/.test(r)), rows2.join(' | '));
        assert.strictEqual(rows2.filter((r) => /Mocha, reducida de .* · no se aplicó/.test(r)).length, 1, 'Mocha\'s second line, not applied: ' + rows2.join(' | '));
        assert.ok(rows2.some((r) => /Mocha, se devolvió la original · su foto cambió después$/.test(r)), 'its latest line that happened (the undo) against the photo now: ' + rows2.join(' | '));
        assert.ok(!rows2.some((r) => /31\/12\/2099/.test(r)), 'the forged line is not shown');
        for (const [k, b] of before) assert.ok(gw.STORE.has(k) && gw.STORE.get(k).body.equals(b), 'still nothing deleted or overwritten: ' + k);
        assert.deepStrictEqual(pg.errors, []);
        assert.strictEqual(pg.supabaseHits, 0);
      } finally { F.limpiarStore(); }
    }
  },
  {
    name: 'R5: only the owner with the phone code sees the button: the owner login without the code reads why; a manager\'s PIN on the café login opens the Menu Manager without it',
    run: async ({ browser }) => {
      /* the owner login without a code enrolled (with one, the page asks for the code first): opened with the owner's PIN */
      const pg = await page(browser, { login: 'owner', aal: 'aal1', lang: 'es' });
      await goto(pg, '/admin');
      await pg.waitForSelector('.hga-wrap select option', { state: 'attached', timeout: 15000 });
      await pg.selectOption('#hgaWho', STAFF.dueno); await pg.fill('#hgaPin', PINS.dueno); await pg.click('.hga-go');
      await until(async () => (await pg.locator('.item').count()) > 0, 15000, 'the Menu Manager opened with the owner\'s PIN');
      await until(async () => await pg.isVisible('#redOwnerOnly'), 10000, 'the line for the owner without the code');
      assert.strictEqual(await pg.textContent('#redOwnerOnly'), 'El dueño con el código del teléfono puede reducir aquí las fotos guardadas antes de esta versión.');
      assert.strictEqual(await pg.isVisible('#redBox'), false);
      assert.strictEqual(await pg.isVisible('#photoCard'), true, 'the card itself, with what a new photo goes through');
      const cafe = await page(browser, { login: 'cafe', lang: 'es' });
      await goto(cafe, '/admin');
      await cafe.waitForSelector('.hga-wrap select option', { state: 'attached', timeout: 15000 });
      await cafe.selectOption('#hgaWho', STAFF.ana); await cafe.fill('#hgaPin', PINS.ana); await cafe.click('.hga-go');
      await until(async () => (await cafe.locator('.item').count()) > 0, 15000, 'the Menu Manager opened with the PIN');
      await new Promise((r) => setTimeout(r, 500));
      assert.deepStrictEqual([await cafe.isVisible('#redBox'), await cafe.isVisible('#redOwnerOnly')], [false, false], 'no button, no owner line');
      assert.deepStrictEqual(pg.errors.concat(cafe.errors), []);
    }
  },
  {
    name: 'R8: with migration 0042\'s limits in Storage (1 MB a file; JPEG, PNG and JSON only): a heavy new photo and the button (its record is JSON) still go up; a very detailed slide photo in Pantallas is stepped under 900 KB and goes up; a file over 1 MB or a WebP is refused by Storage',
    run: async ({ browser }) => {
      F.limpiarStore();
      gw.LIMITS['menu-photos'] = { size: 1048576, types: ['image/jpeg', 'image/png', 'application/json'] };
      try {
        const pg = await admin(browser);
        await subir(pg, 'Latte', { name: 'grande.jpg', mimeType: 'image/jpeg', buffer: await F.dibujar(pg, { w: 4000, h: 3000, ruido: 0.6 }) });
        await until(() => /\.g\.jpg$/.test(photoOf('Latte')), 30000, 'a heavy new photo went up');
        /* an original saved before 0042, heavier than its limit: the button reduces it under the limit, with its record */
        const capu = id('Cappuccino'), png = await F.dibujar(pg, { w: 1374, h: 1145, ruido: 0.5, tipo: 'image/png' });
        assert.ok(png.length > 1048576, 'the original is over the limit: ' + png.length);
        F.guardar(capu + '-1761700000001.png', png, 'image/png');
        sql(`update menu_items set photo_url = '${F.PUB}${capu}-1761700000001.png' where id = '${capu}'`);
        await pg.reload(); await until(async () => /por reducir: 1\./.test(await pg.textContent('#redStatus')), 10000, 'one to reduce');
        await presionar(pg, '#redGo');
        assert.match(await msg(pg), /^Listo: 1 foto reducida, [\d,]+ MB → [\d,]+ MB\. El original queda en Storage\.$/, await msg(pg));
        assert.deepStrictEqual([lineas(), resultados()], [1, 1], 'its record (JSON) accepted, its line and its outcome');
        /* Pantallas, the owner with the code: a portrait photo full of detail, 1600 x 2400 */
        const pp = await page(browser, { login: 'owner', aal: 'aal2', lang: 'es' });
        await pp.route(/\/storage\/v1\/object\/public\//, (r) => r.fulfill({ status: 200, contentType: 'image/jpeg', body: png }));
        await goto(pp, '/pantallas');
        await pp.waitForSelector('#appView:not([hidden]) article.tv', { timeout: 15000 });
        await pp.click('#tab-slides'); await pp.waitForSelector('#sec-slides:not([hidden])');
        await pp.click('#newSlide');
        await pp.check('input[name=edKind][value=marca]');
        await pp.fill('#ed-title_es', 'Detalle del jardín');
        await pp.check('input[name=edPhotoMode][value=propia]');
        const detalle = await F.dibujar(pp, { w: 1600, h: 2400, ruido: 0.7, calidad: 1 });
        assert.ok(detalle.length > 2 * 1048576, 'the photo weighs megabytes: ' + detalle.length);
        await pp.setInputFiles('#photoFile', { name: 'detalle.jpg', mimeType: 'image/jpeg', buffer: detalle });
        await until(async () => /^Lista: /.test(await pp.textContent('#edPhotoMsg')), 20000, 'the photo prepared');
        await pp.click('#edSave');
        await until(() => pp.evaluate(() => document.getElementById('toast').textContent === 'Guardado'), 15000, '«Guardado»');
        const url = sql(`select photo_url from screen_slides where title_es = 'Detalle del jardín'`);
        const kept = F.leer(url.slice(F.PUB.length));
        assert.ok(kept && kept.length <= 900 * KB, 'the slide photo at most 900 KB: ' + (kept && kept.length));
        assert.strictEqual(gw.STORE.get('menu-photos/' + url.slice(F.PUB.length)).cache, 31536000, 'a year of cache (a new name each time)');
        /* what Storage itself refuses once 0042 is applied */
        const refused = await pg.evaluate(async () => {
          const a = await db.storage.from('menu-photos').upload('viejo-' + Date.now() + '.jpg', new Blob([new Uint8Array(1100000)], { type: 'image/jpeg' }));
          const b = await db.storage.from('menu-photos').upload('viejo-' + Date.now() + '.webp', new Blob([new Uint8Array(1000)], { type: 'image/webp' }));
          return [a.error && a.error.message, b.error && b.error.message];
        });
        assert.match(String(refused[0]), /maximum allowed size/, 'over 1 MB: refused');
        assert.match(String(refused[1]), /not supported/, 'a WebP: refused');
        assert.deepStrictEqual(pg.errors.concat(pp.errors), []);
      } finally { delete gw.LIMITS['menu-photos']; F.limpiarStore(); }
    }
  },
  {
    name: 'R6: the QR menu, the home page and the room page ask for the thumbnails, set loading="lazy" before the address, give width and height; a missing thumbnail falls back to the photo once; an old photo shows as it is; the enlarged photo is the large one',
    run: async ({ browser }) => {
      F.limpiarStore();
      try {
        const pg0 = await page(browser, { lang: 'en' }); await goto(pg0, '/robots.txt');
        const jpg = await F.dibujar(pg0, { w: 64, h: 48, ruido: 0.2 });
        await pg0.context().close();
        const ids = { latte: id('Latte'), capu: id('Cappuccino'), mocha: id('Mocha'), tea: id('Tea') };
        const g = (k) => `${ids[k]}-1765000000000-1600x1200.g.jpg`;
        for (const k of ['latte', 'capu', 'mocha']) F.guardar(g(k), jpg, 'image/jpeg', 31536000);
        for (const k of ['latte', 'capu']) F.guardar(g(k).replace('.g.', '.t.'), jpg, 'image/jpeg', 31536000);   /* Mocha: no thumbnail */
        F.guardar(ids.tea + '-1761700000000.jpg', jpg, 'image/jpeg');                                              /* an old photo */
        sql(`update menu_items set photo_url = '${F.PUB}' || id || '-1765000000000-1600x1200.g.jpg' where id in ('${ids.latte}', '${ids.capu}', '${ids.mocha}');
             update menu_items set photo_url = '${F.PUB}${ids.tea}-1761700000000.jpg' where id = '${ids.tea}';
             update menu_items set available = true, featured = (name = 'Latte') where id in ('${ids.latte}', '${ids.capu}', '${ids.mocha}', '${ids.tea}')`);
        const room = sql(`select code from rooms where number = 1`);
        for (const [path, sel, w] of [['/m', '#menu .it .ph img', 72], ['/', '.menu-grid .mi img.ph', 46], ['/room.html?r=' + room, '#cats .it img', 62]]) {
          const pg = await page(browser, { lang: 'en', viewport: path === '/' ? { width: 1280, height: 860 } : { width: 390, height: 844 } });
          await pg.addInitScript(() => {
            const d = Object.getOwnPropertyDescriptor(HTMLImageElement.prototype, 'src');
            window.__srcSet = [];
            Object.defineProperty(HTMLImageElement.prototype, 'src', { configurable: true, enumerable: d.enumerable, get() { return d.get.call(this); },
              set(v) { window.__srcSet.push([String(v), this.loading]); d.set.call(this, v); } });
          });
          const asked = [];
          pg.on('request', (r) => { if (/\/storage\/v1\/object\/public\//.test(r.url())) asked.push(r.url().slice(F.PUB.length)); });
          await goto(pg, path);
          await until(async () => (await pg.locator(sel).count()) >= 3, 15000, path + ': the photos drawn');
          for (const im of await pg.locator(sel).all()) { await im.scrollIntoViewIfNeeded(); await new Promise((r) => setTimeout(r, 150)); }
          await until(() => pg.evaluate((s) => [...document.querySelectorAll(s)].every((i) => i.complete && i.naturalWidth > 0), sel), 10000, path + ': every photo loaded');
          const imgs = await pg.$$eval(sel, (l) => l.map((i) => [i.getAttribute('src'), i.getAttribute('loading'), i.getAttribute('width'), i.getAttribute('height')]));
          const by = (k) => imgs.find((i) => i[0].includes(ids[k]));
          assert.ok(by('latte')[0].endsWith(g('latte').replace('.g.', '.t.')), path + ': Latte shows its thumbnail: ' + by('latte')[0]);
          assert.ok(by('mocha')[0].endsWith(g('mocha')), path + ': Mocha, without a thumbnail, shows its photo: ' + by('mocha')[0]);
          assert.ok(by('tea')[0].endsWith(ids.tea + '-1761700000000.jpg'), path + ': an old photo as it is');
          imgs.forEach((i) => assert.deepStrictEqual(i.slice(1), ['lazy', String(w), String(w)], path + ': lazy, ' + w + ' x ' + w + ': ' + i));
          const set = (await pg.evaluate(() => window.__srcSet)).filter((s) => s[0].includes('/storage/v1/object/public/'));
          assert.ok(set.length >= 4 && set.every((s) => s[1] === 'lazy'), path + ': loading was lazy BEFORE every address was given: ' + JSON.stringify(set));
          assert.ok(!asked.includes(g('latte')) && !asked.includes(g('capu')), path + ': no large file asked for a list: ' + asked.join(' '));
          assert.ok(asked.includes(g('mocha').replace('.g.', '.t.')) && asked.includes(g('mocha')), path + ': Mocha tried its thumbnail, then its photo once');
          if (path === '/m') {
            await pg.click(`.fcard`);
            await until(async () => (await pg.getAttribute('#lbImg', 'src')) === F.PUB + g('latte'), 5000, 'the enlarged photo is the large one');
            assert.ok((await pg.$$eval('.fcard img', (l) => l.map((i) => i.getAttribute('src'))))[0].endsWith('.t.jpg'), 'the favourite card shows the thumbnail');
          }
          assert.deepStrictEqual(pg.errors, [], path);
          assert.strictEqual(pg.supabaseHits, 0);
          await pg.context().close();
        }
      } finally { F.limpiarStore(); }
    }
  },
  {
    name: 'R7: byte budget: with 49 products as in production on 2026-11-29 (37 photos in Supabase, 13 of them PNG of 2.0-2.7 MB, 34.2 MB; 10 elsewhere; 2 without; 6 favourites) and every photo of the QR menu, the home page and the room page loaded (each scrolled into view: the worst case, whatever a browser\'s lazy loading reaches), each page asks Supabase for megabytes before the reduction; after it, each photo once, a thumbnail within its cap (60 KB; 120 KB for the 13 PNG with real transparency), no large photo on a 1x screen, the page within the sum of those caps (n x cap) and at least 8 times less; a phone with a 3x screen adds only the favourites\' large photos, each within its 350 KB cap',
    run: async ({ browser }) => {
      F.limpiarStore();
      try {
        const pg0 = await page(browser, { lang: 'en' }); await goto(pg0, '/robots.txt');
        const baseJ = await F.dibujar(pg0, { w: 48, h: 36, ruido: 0.1 }), baseP = await F.dibujar(pg0, { w: 48, h: 36, ruido: 0.1, tipo: 'image/png' });
        await pg0.context().close();
        const cat = sql(`select id from menu_categories where name = 'Coffee'`);
        sql(`insert into menu_items (category_id, name, price_crc, sort, available) values ('${cat}', 'Prueba 1', 1500, 90, true), ('${cat}', 'Prueba 2', 1500, 91, true), ('${cat}', 'Prueba 3', 1500, 92, true);
             update menu_items set available = true, photo_url = null, featured = false`);
        const items = sql(`select i.id from menu_items i join menu_categories c on c.id = i.category_id order by c.sort, i.sort, i.name`).split('\n');
        assert.strictEqual(items.length, 49, '49 products');
        /* 37 in Supabase (every third of the first 39 is one of the 13 PNG), 10 on the other host, 2 without */
        const sup = items.slice(0, 39).filter((_, i) => i !== 17 && i !== 35), cdn = items.slice(39);
        const png = new Set(sup.filter((_, i) => i % 3 === 0).slice(0, 13));
        assert.strictEqual(png.size, 13);
        /* six favourites with a Supabase photo, two of them PNG */
        sql(`update menu_items set featured = true where id in (${[sup[0], sup[1], sup[2], sup[3], sup[4], sup[6]].map((i) => `'${i}'`).join(', ')})`);
        const pngMB = [2.0, 2.02, 2.05, 2.1, 2.15, 2.2, 2.25, 2.3, 2.35, 2.45, 2.6, 2.7, 2.73];   /* 29.9 MB */
        let k = 0, total = 0;
        const originals = sup.map((i) => {
          const isPng = png.has(i), size = Math.round((isPng ? pngMB[k++] : 4.3 / 24) * 1e6); total += size;
          return { id: i, name: `${i}-1761700000000.${isPng ? 'png' : 'jpg'}`, size, isPng };
        });
        assert.ok(Math.abs(total - 34.2e6) < 0.05e6, 'the 37 weigh 34.2 MB: ' + total);
        const visit = async (label, densa) => {
          const room = sql(`select code from rooms where number = 1`), out = {};
          for (const [p, vp] of (densa ? [['/m', { width: 390, height: 844 }]] : [['/m', { width: 390, height: 844 }], ['/', { width: 1280, height: 860 }], ['/room.html?r=' + room, { width: 390, height: 844 }]])) {
            /* a new device: nothing in its cache (densa: a phone with three device pixels per CSS pixel) */
            const pg = await page(browser, { lang: 'en', viewport: vp, context: densa ? await browser.newContext({ viewport: vp, deviceScaleFactor: 3, locale: 'en-US', timezoneId: 'America/Costa_Rica' }) : null });
            const from = gw.SEEN.length, q = label + ' ' + p;
            await goto(pg, p);
            await until(async () => (await pg.locator(FOTO).count()) >= 3, 15000, q + ': the photos drawn');
            await pg.waitForLoadState('networkidle');
            /* a first visit, before any scrolling: what the browser's lazy loading reaches (counted, never budgeted) */
            const primera = new Set(gw.SEEN.slice(from).filter((s) => s.method === 'GET').map((s) => s.key)).size;
            /* the worst case: every photo of the page loaded, each scrolled into view in turn, the favourites row too */
            for (const im of await pg.locator(FOTO).all()) await im.scrollIntoViewIfNeeded();
            await until(() => pg.evaluate((s) => [...document.querySelectorAll(s)].every((i) => i.complete && i.naturalWidth > 0), FOTO), 60000, q + ': every photo loaded');
            await pg.waitForLoadState('networkidle');
            const shown = await pg.$$eval(FOTO, (l) => [...new Set(l.map((i) => i.currentSrc || i.src))]);
            const seen = gw.SEEN.slice(from).filter((s) => s.method === 'GET');
            const keys = seen.map((s) => s.key).sort(), want = shown.map((u) => 'menu-photos/' + decodeURIComponent(u.slice(F.PUB.length))).sort();
            assert.deepStrictEqual(keys, want, q + ': each photo the page shows asked once, nothing else');
            seen.forEach((s) => assert.ok(s.bytes <= tope(s.key), q + ': ' + s.key + ' within its cap: ' + s.bytes));
            out[p.replace(/\?.*/, '')] = { n: seen.length, primera, bytes: seen.reduce((a, s) => a + s.bytes, 0), grandes: seen.filter((s) => /\.g\.(jpg|png)$/.test(s.key || '')).length,
                                            tope: want.reduce((a, k) => a + tope(k), 0) };   /* Infinity (shown as null) for the originals */
            assert.deepStrictEqual(pg.errors, [], q);
            await pg.context().close();
          }
          console.log('        ' + label + ': ' + JSON.stringify(out));
          return out;
        };
        /* before: the originals at their weights, as on 2026-11-29 */
        for (const o of originals) { F.guardar(o.name, F.rellenar(o.isPng ? baseP : baseJ, o.size), o.isPng ? 'image/png' : 'image/jpeg'); sql(`update menu_items set photo_url = '${F.PUB + o.name}' where id = '${o.id}'`); }
        cdn.forEach((i) => sql(`update menu_items set photo_url = 'https://d2ol7oe51mr4n9.cloudfront.net/x/${i}.jpg' where id = '${i}'`));
        const antes = await visit('before');
        /* after: the button's names; every large file at 350 KB and every thumbnail at 60 KB, the caps (the worst case) */
        F.limpiarStore();
        for (const o of originals) {
          const n = `${o.id}-1761700000000-1600x1200`;
          F.guardar(n + '.g.jpg', F.rellenar(baseJ, 350 * KB), 'image/jpeg', 31536000); F.guardar(n + '.t.jpg', F.rellenar(baseJ, 60 * KB), 'image/jpeg', 31536000);
          sql(`update menu_items set photo_url = '${F.PUB + n}.g.jpg' where id = '${o.id}'`);
        }
        const despues = await visit('after');
        /* the budget, from the caps: visit() has checked that a page asks each photo it shows once and nothing else, each
           within its cap, so a page's total is at most the sum of the caps of the photos it shows (n x 60 KB here, every
           file at its cap: each page shows the 37, 2.27 MB, against 34.2 MB before) and it needs nothing more of Supabase.
           The worst case is measured, every photo loaded. A first visit asks fewer, as many as the browser's lazy loading
           reaches: on 2026-12-09, 13 of the QR menu's 37 with Chromium 158, 28 with the headless shells (1.72 MB, over
           the first visit's former 1.5 MB on GitHub's runner); that figure depends on the browser, so it is not the
           guarantee. What does not depend on it: a first visit of the QR menu (a phone, 37 photos down a long page) asks
           for fewer photos than the page has, before and after (loading="lazy" set before the address: R6). */
        const PAGINAS = ['/m', '/', '/room.html'];
        for (const [que, v] of [['before', antes], ['after', despues]]) {
          assert.ok(v['/m'].primera > 0 && v['/m'].primera < v['/m'].n, '/m, ' + que + ': a first visit asks for fewer photos than the page has: ' + v['/m'].primera + ' of ' + v['/m'].n);
        }
        for (const p of PAGINAS) {
          assert.ok(antes[p].bytes > 5e6, p + ': before, megabytes (' + antes[p].bytes + ' bytes in ' + antes[p].n + ' photos)');
          assert.strictEqual(despues[p].n, antes[p].n, p + ': the same photos as before, a thumbnail for each');
          assert.strictEqual(despues[p].grandes, 0, p + ': no large photo on a 1x screen');
          assert.strictEqual(despues[p].tope, despues[p].n * 60 * KB, p + ': every photo a 60 KB thumbnail');
          assert.ok(despues[p].bytes <= despues[p].tope, p + ': after, within the sum of its caps, ' + despues[p].tope + ' bytes: ' + despues[p].bytes + ' in ' + despues[p].n + ' photos');
          assert.ok(antes[p].bytes / despues[p].bytes >= 8, p + ': at least 8 times less: ' + (antes[p].bytes / despues[p].bytes).toFixed(1));
        }
        /* a phone with a 3x screen: each favourite's card (240 px, 720 device px) asks the large photo instead of stretching
           the 480 px thumbnail 1.5 times; the tiles stay thumbnails. Its budget, from the caps: the 1x page plus the six
           favourites' large photos at 350 KB each (4.42 MB with every photo loaded) */
        const densa = await visit('after, a 3x phone', true);
        assert.strictEqual(densa['/m'].grandes, 6, '/m on a 3x phone: each of the six favourites asks its large photo: ' + JSON.stringify(densa['/m']));
        assert.strictEqual(densa['/m'].n, despues['/m'].n + 6, '/m on a 3x phone: the same thumbnails as on a 1x screen, plus the six large photos');
        assert.strictEqual(densa['/m'].tope, despues['/m'].tope + 6 * 350 * KB, '/m on a 3x phone: its caps');
        assert.ok(densa['/m'].bytes <= densa['/m'].tope, '/m on a 3x phone, within the sum of its caps, ' + densa['/m'].tope + ': ' + densa['/m'].bytes);
        assert.ok(antes['/m'].bytes / densa['/m'].bytes >= 5, '/m on a 3x phone, at least 5 times less than before: ' + (antes['/m'].bytes / densa['/m'].bytes).toFixed(1));
        assert.ok(densa['/m'].primera > 0 && densa['/m'].primera < densa['/m'].n, '/m on a 3x phone: a first visit asks for fewer photos than the page has: ' + densa['/m'].primera + ' of ' + densa['/m'].n);
        /* if the 13 PNG had real transparency: kept as PNG, each large at 700 KB and each thumbnail at its 120 KB cap
           (24 x 60 KB + 13 x 120 KB, 3.07 MB with every photo loaded) */
        F.limpiarStore();
        for (const o of originals) {
          const n = `${o.id}-1761700000000-1600x1200`, ext = o.isPng ? 'png' : 'jpg', tipo = o.isPng ? 'image/png' : 'image/jpeg', base = o.isPng ? baseP : baseJ;
          F.guardar(n + '.g.' + ext, F.rellenar(base, (o.isPng ? 700 : 350) * KB), tipo, 31536000); F.guardar(n + '.t.' + ext, F.rellenar(base, (o.isPng ? 120 : 60) * KB), tipo, 31536000);
          sql(`update menu_items set photo_url = '${F.PUB + n}.g.${ext}' where id = '${o.id}'`);
        }
        const conPng = await visit('after, the 13 PNG with transparency');
        for (const p of PAGINAS) {
          assert.strictEqual(conPng[p].n, despues[p].n, p + ': with PNG thumbnails, the same photos');
          assert.strictEqual(conPng[p].grandes, 0, p + ': with PNG thumbnails, no large photo on a 1x screen');
          assert.ok(conPng[p].tope > despues[p].tope, p + ': some of its thumbnails are PNG, with the 120 KB cap');
          assert.ok(conPng[p].bytes <= conPng[p].tope, p + ': with PNG thumbnails, within the sum of its caps, ' + conPng[p].tope + ' bytes: ' + conPng[p].bytes + ' in ' + conPng[p].n + ' photos');
          assert.ok(antes[p].bytes / conPng[p].bytes >= 8, p + ': with PNG thumbnails, at least 8 times less: ' + (antes[p].bytes / conPng[p].bytes).toFixed(1));
        }
      } finally { F.limpiarStore(); }
    }
  }
];
