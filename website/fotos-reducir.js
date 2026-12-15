/* Canopy OS · a photo made light in this browser before it is uploaded (version 2 «Fotos livianas»,
   docs/ACTIVACION-FOTOS.md). The Menu Manager uses it for every new photo and for the owner's «Reducir las fotos
   guardadas»; nothing else of the page changes.
   HG_REDUCIR.foto(blob[, fileName]) -> Promise of
     { grande: {blob, w, h, tipo, ext}, mini: {blob, w, h, tipo, ext}, transparente, origen: {bytes, w, h} }
   * It never gives back the bytes it was given: both files are drawn again on a canvas and encoded anew, so no camera
     model, GPS position or other metadata can travel with them; and, to be sure whatever the browser writes, every
     metadata segment (JPEG APP1-APP15 and comments) or chunk (PNG text, EXIF, time, colour profile) is taken out.
   * The picture is turned the way the camera recorded it (EXIF orientation): browsers apply it when they decode.
   * Large: long side at most 1600 px (the enlarged photo of the QR menu is 358-520 px wide, about 1600 device pixels
     on a 3x phone; a zone of the promotions TV is at most 1278 x 1080). JPEG, quality stepped down from 0.82 to 0.50
     until it weighs at most 350 KB, then 15 % smaller per step if it still does not fit. 350 KB: the heaviest photo
     of November (a 2.73 MB PNG of 1374 x 1145) gave 0.31 MB as a JPEG at 0.82 in the test browser; the owner's
     device seems to write about 1.6 times heavier files, so the steps exist for it; 37 photos at the cap are 13 MB,
     not 34; and the bucket's own limit (migration 0042, 1 MB) keeps a margin of three times.
   * Thumbnail: long side at most 480 px (the QR menu's tile is 72 CSS px, 216 device px on a 3x phone; its favourites
     card is 243 x 183), drawn from the large one, at most 60 KB the same way (measured: 30 to 42 KB).
   * A picture with transparency stays PNG (never flattened onto black or white): large at most 700 KB, thumbnail at
     most 120 KB, 15 % smaller per step until it fits (a PNG has no quality to step down). A photo-like cut-out of
     2400 x 1800 comes out about 840 px wide and its thumbnail about 370 px (still more than the 216 device px of the
     QR menu's tile): for the sharpest result, a menu photo is best taken as an ordinary (opaque) photo.
   * Errors (error.code): 'pesada' (more than 25 MB), 'heic' (a HEIC/HEIF photo this browser cannot read; Safari can),
     'ilegible' (not a picture this browser can read). */
(function () {
  'use strict';
  var ENTRADA = 25 * 1024 * 1024;
  var GRANDE = { lado: 1600, jpg: 350 * 1024, png: 700 * 1024 };
  var MINI = { lado: 480, jpg: 60 * 1024, png: 120 * 1024 };
  var CALIDADES = [0.82, 0.74, 0.66, 0.58, 0.5];

  function falla(code) { var e = new Error(code); e.code = code; return e; }
  function bytes(blob) { return new Response(blob).arrayBuffer().then(function (b) { return new Uint8Array(b); }); }
  function texto(b, a, z) { var s = ''; for (var i = a; i < z && i < b.length; i++) s += String.fromCharCode(b[i]); return s; }

  /* what the first bytes say the file is (never its name alone) */
  function clase(b) {
    if (b[0] === 0xFF && b[1] === 0xD8) return 'jpeg';
    if (b[0] === 0x89 && texto(b, 1, 4) === 'PNG') return 'png';
    if (texto(b, 0, 4) === 'RIFF' && texto(b, 8, 12) === 'WEBP') return 'webp';
    if (texto(b, 0, 4) === 'GIF8') return 'gif';
    if (/^ftyp(heic|heix|hevc|hevx|heim|heis|mif1|msf1)/.test(texto(b, 4, 12))) return 'heic';
    if (/^ftypavi[fs]/.test(texto(b, 4, 12))) return 'avif';
    return '';
  }

  function cargar(blob) {
    return new Promise(function (ok, no) {
      var url = URL.createObjectURL(blob), im = new Image();
      im.onload = function () { ok({ im: im, url: url }); };
      im.onerror = function () { URL.revokeObjectURL(url); no(falla('ilegible')); };
      im.src = url;
    });
  }
  function medida(w, h, lado) {
    var s = Math.min(1, lado / Math.max(w, h));
    return [Math.max(1, Math.round(w * s)), Math.max(1, Math.round(h * s))];
  }
  function lienzo(fuente, w, h, blanco) {
    var c = document.createElement('canvas'); c.width = w; c.height = h;
    var x = c.getContext('2d');
    if (blanco) { x.fillStyle = '#FFFFFF'; x.fillRect(0, 0, w, h); }
    x.imageSmoothingEnabled = true; x.imageSmoothingQuality = 'high';
    x.drawImage(fuente, 0, 0, w, h);
    return c;
  }
  function aBlob(c, tipo, q) {
    return new Promise(function (ok, no) { c.toBlob(function (b) { if (b) ok(b); else no(falla('ilegible')); }, tipo, q); });
  }
  /* any pixel not (almost) opaque, looked at on a copy of at most 256 px; the outer pixel ring is left out (a scaled
     copy may soften its very edge) */
  function tieneAlfa(im, w, h) {
    var d = medida(w, h, 256), c = lienzo(im, d[0], d[1], false), px;
    try { px = c.getContext('2d').getImageData(0, 0, d[0], d[1]).data; } catch (e) { return false; }
    for (var y = 1; y < d[1] - 1; y++) for (var x = 1; x < d[0] - 1; x++) if (px[(y * d[0] + x) * 4 + 3] < 250) return true;
    return d[0] < 3 || d[1] < 3 ? px[3] < 250 : false;
  }

  /* the metadata a file could carry, taken out (the picture data is copied as it is) */
  function unir(partes) {
    var n = 0, i, out;
    for (i = 0; i < partes.length; i++) n += partes[i].length;
    out = new Uint8Array(n); n = 0;
    for (i = 0; i < partes.length; i++) { out.set(partes[i], n); n += partes[i].length; }
    return out;
  }
  function limpiarJpeg(b) {
    if (b[0] !== 0xFF || b[1] !== 0xD8) throw falla('ilegible');
    var partes = [b.subarray(0, 2)], i = 2, quito = false;
    while (i + 4 <= b.length && b[i] === 0xFF) {
      var m = b[i + 1];
      if (m === 0xFF) { i++; continue; }
      if (m === 0xDA || m === 0xD9) break;                       /* the picture itself starts: kept to the end */
      if ((m >= 0xD0 && m <= 0xD7) || m === 0x01) { partes.push(b.subarray(i, i + 2)); i += 2; continue; }
      var largo = (b[i + 2] << 8) | b[i + 3], seg = b.subarray(i, i + 2 + largo);
      if ((m >= 0xE1 && m <= 0xEF) || m === 0xFE) quito = true;   /* EXIF, XMP, ICC, maker notes, comments */
      else partes.push(seg);
      i += 2 + largo;
    }
    if (!quito) return b;
    partes.push(b.subarray(i));
    return unir(partes);
  }
  var PNG_SI = { IHDR: 1, PLTE: 1, tRNS: 1, IDAT: 1, IEND: 1, sRGB: 1, gAMA: 1, cHRM: 1, pHYs: 1 };
  function limpiarPng(b) {
    if (clase(b) !== 'png') throw falla('ilegible');
    var partes = [b.subarray(0, 8)], i = 8, quito = false;
    while (i + 12 <= b.length) {
      var largo = b[i] * 16777216 + (b[i + 1] << 16) + (b[i + 2] << 8) + b[i + 3];
      var tipo = texto(b, i + 4, i + 8), fin = i + 12 + largo;
      if (PNG_SI[tipo]) partes.push(b.subarray(i, fin)); else quito = true;   /* tEXt, iTXt, zTXt, eXIf, tIME, iCCP… */
      i = fin;
      if (tipo === 'IEND') break;
    }
    return quito ? unir(partes) : b;
  }
  function limpiar(blob, tipo) {
    return bytes(blob).then(function (b) {
      var out = tipo === 'image/png' ? limpiarPng(b) : limpiarJpeg(b);
      return out === b ? blob : new Blob([out], { type: tipo });
    });
  }

  /* one file: the largest size up to `lado` whose encoding fits its cap (quality first for a JPEG, then size) */
  async function codificar(fuente, w, h, topes, alfa) {
    var tipo = alfa ? 'image/png' : 'image/jpeg', tope = alfa ? topes.png : topes.jpg;
    var d = medida(w, h, topes.lado), c, blob;
    for (;;) {
      c = lienzo(fuente, d[0], d[1], !alfa);
      if (alfa) blob = await aBlob(c, tipo);
      else for (var i = 0; i < CALIDADES.length; i++) { blob = await aBlob(c, tipo, CALIDADES[i]); if (blob.size <= tope) break; }
      if (blob.size <= tope) break;
      if (Math.max(d[0], d[1]) <= 64) throw falla('ilegible');
      d = [Math.max(1, Math.round(d[0] * 0.85)), Math.max(1, Math.round(d[1] * 0.85))];
    }
    blob = await limpiar(blob, tipo);
    return { blob: blob, w: d[0], h: d[1], tipo: tipo, ext: alfa ? 'png' : 'jpg', lienzo: c };
  }

  async function foto(blob, nombre) {
    if (!blob || !blob.size) throw falla('ilegible');
    if (blob.size > ENTRADA) throw falla('pesada');
    var cab = await bytes(blob.slice(0, 32)), k = clase(cab), cargado;
    try { cargado = await cargar(blob); }
    catch (e) {
      throw falla(k === 'heic' || /image\/hei[cf]/i.test(blob.type || '') || /\.hei[cf]$/i.test(nombre || '') ? 'heic' : 'ilegible');
    }
    try {
      var im = cargado.im, w = im.naturalWidth, h = im.naturalHeight;   /* already turned by the browser (EXIF) */
      if (!w || !h) throw falla('ilegible');
      /* transparency is looked for in every picture but a JPEG (which has none): PNG, WebP, GIF, AVIF, and also an
         SVG or any other type the browser draws, which the first bytes do not name */
      var alfa = k !== 'jpeg' && tieneAlfa(im, w, h);
      var g = await codificar(im, w, h, GRANDE, alfa);
      var m = await codificar(g.lienzo, g.w, g.h, MINI, alfa);
      delete g.lienzo; delete m.lienzo;
      return { grande: g, mini: m, transparente: alfa, origen: { bytes: blob.size, w: w, h: h } };
    } finally { URL.revokeObjectURL(cargado.url); }
  }

  /* the two names of a photo (fotos.js derives the thumbnail's from the large one's) */
  function nombres(base, g) {
    var raiz = base + '-' + g.w + 'x' + g.h;
    return { grande: raiz + '.g.' + g.ext, mini: raiz + '.t.' + g.ext };
  }

  window.HG_REDUCIR = Object.freeze({ foto: foto, nombres: nombres, limpiarJpeg: limpiarJpeg, limpiarPng: limpiarPng,
                                      GRANDE: GRANDE, MINI: MINI, ENTRADA: ENTRADA });
})();
