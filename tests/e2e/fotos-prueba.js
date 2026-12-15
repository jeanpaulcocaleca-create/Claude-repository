/* Canopy OS browser tests · photo fixtures for the photos versions (2 «Fotos livianas» and 3 «Fotos públicas»,
   docs/ACTIVACION-FOTOS.md). No binary file in the repository: pictures are drawn by the browser under test, then
   given camera metadata (EXIF with orientation, camera, GPS) or padded to the real sizes measured in production. */
'use strict';
const gw = require('./gateway');

const API = 'http://127.0.0.1:' + (Number(process.env.E2E_SITE_PORT || 8090) + 1000);
const PUB = API + '/storage/v1/object/public/menu-photos/';

/* a picture drawn in the page: noise (photo-like, hard to compress: `ruido` 0..1), optional transparency (a clear frame
   around an opaque disc), as JPEG or PNG; returns a Buffer */
async function dibujar(pg, o) {
  const b64 = await pg.evaluate(async (o) => {
    const c = document.createElement('canvas'); c.width = o.w; c.height = o.h;
    const x = c.getContext('2d');
    let seed = o.semilla || 7; const rnd = () => ((seed = (seed * 16807) % 2147483647) / 2147483647);
    const img = x.createImageData(o.w, o.h), d = img.data;
    for (let y = 0; y < o.h; y++) for (let i = 0; i < o.w; i++) {
      const k = (y * o.w + i) * 4, n = (rnd() - 0.5) * 255 * (o.ruido || 0);
      d[k] = 120 + 90 * Math.sin(i / 37) + n; d[k + 1] = 140 + 70 * Math.cos(y / 29) + n; d[k + 2] = 90 + 60 * Math.sin((i + y) / 53) + n; d[k + 3] = 255;
      if (o.alfa) { const dx = i - o.w / 2, dy = y - o.h / 2; if (dx * dx + dy * dy > (Math.min(o.w, o.h) * 0.42) ** 2) d[k + 3] = 0; }
    }
    x.putImageData(img, 0, 0);
    const blob = await new Promise((ok) => c.toBlob(ok, o.tipo || 'image/jpeg', o.calidad || 0.95));
    const buf = new Uint8Array(await blob.arrayBuffer());
    let s = ''; for (let i = 0; i < buf.length; i += 0x8000) s += String.fromCharCode.apply(null, buf.subarray(i, i + 0x8000));
    return btoa(s);
  }, o);
  return Buffer.from(b64, 'base64');
}

/* EXIF in a JPEG, as a phone writes it: orientation, camera make and model, a GPS position (APP1 right after SOI) */
function conExif(jpeg, o) {
  o = o || {};
  const make = Buffer.from((o.marca || 'CamaraPrueba') + '\0'), model = Buffer.from((o.modelo || 'ModeloSecreto') + '\0');
  const ent = (tag, type, count, val) => { const b = Buffer.alloc(12); b.writeUInt16BE(tag, 0); b.writeUInt16BE(type, 2); b.writeUInt32BE(count, 4); val.copy(b, 8); return b; };
  const u32 = (n) => { const b = Buffer.alloc(4); b.writeUInt32BE(n); return b; };
  const sh = (n) => { const b = Buffer.alloc(4); b.writeUInt16BE(n); return b; };
  // layout (offsets from the TIFF header): header 8 · IFD0 (2 + 4*12 + 4) · GPS IFD (2 + 2*12 + 4) · data
  const ifd0 = 8, ifd0Len = 2 + 4 * 12 + 4, gps = ifd0 + ifd0Len, gpsLen = 2 + 2 * 12 + 4;
  let data = gps + gpsLen;
  const makeOff = data; data += make.length;
  const modelOff = data; data += model.length;
  const latOff = data; data += 24;
  const tiff = Buffer.concat([
    Buffer.from('MM\0*'), u32(8),
    sh(4).subarray(0, 2),
    ent(0x010F, 2, make.length, u32(makeOff)), ent(0x0110, 2, model.length, u32(modelOff)),
    ent(0x0112, 3, 1, sh(o.orientacion || 1)), ent(0x8825, 4, 1, u32(gps)), u32(0),
    sh(2).subarray(0, 2),
    ent(0x0001, 2, 2, Buffer.from('N\0\0\0')), ent(0x0002, 5, 3, u32(latOff)), u32(0),
    make, model,
    Buffer.concat([u32(10), u32(1), u32(18), u32(1), u32(3000), u32(100)])   // 10° 18' 30" N: Monteverde
  ]);
  const app1 = Buffer.concat([Buffer.from([0xFF, 0xE1]), Buffer.alloc(2), Buffer.from('Exif\0\0'), tiff]);
  app1.writeUInt16BE(app1.length - 2, 2);
  return Buffer.concat([jpeg.subarray(0, 2), app1, jpeg.subarray(2)]);
}

/* the JPEG markers before the picture data, e.g. ['E0', 'DB', 'C0', ...] (APP1 = 'E1') */
function marcasJpeg(b) {
  const out = []; let i = 2;
  while (i + 4 <= b.length && b[i] === 0xFF) {
    const m = b[i + 1];
    if (m === 0xDA) { out.push('DA'); break; }
    out.push(m.toString(16).toUpperCase());
    i += 2 + b.readUInt16BE(i + 2);
  }
  return out;
}
function trozosPng(b) {
  const out = []; let i = 8;
  while (i + 12 <= b.length) { const n = b.readUInt32BE(i), t = b.toString('latin1', i + 4, i + 8); out.push(t); i += 12 + n; if (t === 'IEND') break; }
  return out;
}
function medidas(b) {
  if (b[0] === 0x89) return { w: b.readUInt32BE(16), h: b.readUInt32BE(20), tipo: 'png' };
  let i = 2;
  while (i + 9 < b.length) {
    const m = b[i + 1];
    if (m >= 0xC0 && m <= 0xCF && m !== 0xC4 && m !== 0xC8 && m !== 0xCC) return { h: b.readUInt16BE(i + 5), w: b.readUInt16BE(i + 7), tipo: 'jpeg' };
    i += 2 + b.readUInt16BE(i + 2);
  }
  return null;
}

/* a valid picture padded to an exact size (a JPEG comment, a private PNG chunk): what Storage would serve for a photo of
   that weight, without drawing one */
const CRC = (() => { const t = []; for (let n = 0; n < 256; n++) { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1; t[n] = c >>> 0; } return t; })();
function crc32(buf) { let c = 0xFFFFFFFF; for (const b of buf) c = CRC[(c ^ b) & 0xFF] ^ (c >>> 8); return (c ^ 0xFFFFFFFF) >>> 0; }
function rellenar(base, size) {
  if (base.length >= size) return base;
  if (base[0] === 0x89) {
    const n = size - base.length - 12, tipo = Buffer.from('paDg'), dat = Buffer.alloc(n, 0x61);
    const len = Buffer.alloc(4); len.writeUInt32BE(n); const c = Buffer.alloc(4); c.writeUInt32BE(crc32(Buffer.concat([tipo, dat])));
    const iend = base.length - 12;
    return Buffer.concat([base.subarray(0, iend), len, tipo, dat, c, base.subarray(iend)]);
  }
  /* comment segments of 4 + n bytes; 1 to 3 bytes left over become fill bytes (0xFF) before the next marker */
  const segs = []; let falta = size - base.length;
  while (falta >= 4) {
    let n = Math.min(65533, falta - 4);
    if (falta - 4 - n > 0 && falta - 4 - n < 4) n -= 4;
    const s = Buffer.alloc(n + 4, 0x61);
    s[0] = 0xFF; s[1] = 0xFE; s.writeUInt16BE(n + 2, 2); segs.push(s); falta -= n + 4;
  }
  if (falta > 0) segs.push(Buffer.alloc(falta, 0xFF));
  return Buffer.concat([base.subarray(0, 2)].concat(segs, [base.subarray(2)]));
}

/* Storage of the stand-in */
function guardar(name, body, type, cache) { gw.STORE.set('menu-photos/' + name, { body, type, cache: cache || null }); }
function limpiarStore() { for (const k of [...gw.STORE.keys()]) if (k.startsWith('menu-photos/')) gw.STORE.delete(k); }
function leer(name) { const o = gw.STORE.get('menu-photos/' + name); return o ? o.body : null; }
function nombres(prefix) { return [...gw.STORE.keys()].filter((k) => k.startsWith('menu-photos/' + (prefix || ''))).map((k) => k.slice('menu-photos/'.length)).sort(); }

module.exports = { API, PUB, dibujar, conExif, marcasJpeg, trozosPng, medidas, rellenar, guardar, limpiarStore, leer, nombres };
