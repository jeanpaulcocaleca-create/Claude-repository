/* Canopy OS · the public site's published copy (version 7 «Sitio público separado», docs/ACTIVACION-SITIO-PUBLICO.md).
   The publisher (ops/publicador) puts, every 10 minutes, the menu, the old board's data, each TV's data and the photos
   in a SEPARATE place (its own address, website/config.js «publico»): manifiesto.json (never cached) names the files
   (datos/<part>-<hash>.json, fotos/...) and the stamp of each part as the database had it when it was read.
   A page asks the database only the tiny live read (rpc/sitio_vivo, migration 0047: the server's time, the stamps of
   now and the products sold out) and takes the published part ONLY when its stamp equals the live one AND the SHA-256
   of the part's text, computed here, is that stamp: then the copy IS what the database has now, whoever runs the place
   (nobody can pass another content off as the database's), and the live read confirms it (its prices count from when
   that read started, as any good read). When they differ (the publisher has not caught up, or has stopped, or the file
   is not what its stamp says), or the live read itself fails, the page reads the fixed-shape functions (sitio_menu,
   sitio_menu_habitacion, sitio_tablero, sitio_pantalla), never the tables. Only when the database does not answer at
   all may a page show the published copy as what it is: unconfirmed, with the time it was read, at most 3 days old (no
   price on the TVs past their rule).
   With «publico» empty (today) nothing of this runs: every page reads exactly as before this version.
   HG_SITIO.activo                  the place is set and the live read exists (a 404 pauses this for an hour: before 0047
                                    or after its reversal, the pages read as before)
   HG_SITIO.vivoUrl(pagina, tv)     the address of the live read for that page ('sitio', 'menu', 'promos', 'tablero')
   HG_SITIO.sinFuncion()            the live read answered 404: pause for an hour
   HG_SITIO.copia(parte, sello, tv) the published part whose stamp is `sello` and whose text hashes to it ('menu' → the
                                    menu without «available», 'tablero' → {ajustes, grupos}, 'pantalla' → that TV's
                                    pantalla_datos without its clock), or null: not published, another stamp, a text that
                                    is not what its stamp says, no SHA-256 in this browser, or the place did not answer
   HG_SITIO.ultima(parte, tv)       the published part whatever its stamp, {datos, leido_en}, or null (only for when the
                                    database does not answer: never shown as confirmed; the manifest read again; none
                                    older than 3 days)
   HG_SITIO.agotar(menu, agotados)  a copy of the menu with «available» from the live read's list
   HG_SITIO.compuesto(sello, ids)   a menu's stamp with its products sold out (in any order): what a TV holds
   HG_SITIO.agotadosDe(menu)        the ids of the products a menu shows as not available
   HG_SITIO.funcion(nombre, params, {post}) rpc/<nombre> with the public key (GET; POST with a JSON body for a room's
                                    code, which then stays out of addresses and logs): {status, ok, body} (status 0: no answer)
   HG_SITIO.menu({codigo})          for the home page, the QR menu and the room page: null when the page should read as
                                    before (place empty, or 0047 not there); else {menu, confirmado, de ('copia' |
                                    'funcion'), leido_en, ahora (the server's time, ms), error}: menu null when there is
                                    nothing to show (the page shows its own failure, never reading the tables)
   HG_SITIO.ahora()                 {ms, servidor}: the server's time when one is known (the last answer, moved on by
                                    this device's monotonic clock), else this device's
   HG_SITIO.info()                  for the diagnosis: the place, the manifest's time, what was used last
   The photos the publisher copied are drawn from its copy (fotos.js, after this site's own copies of version 3); the
   place is trusted for photos only (a photo is not a price): docs/ACTIVACION-SITIO-PUBLICO.md, «Riesgos». */
(function () {
  'use strict';
  var CFG = window.HG_CONFIG || {};
  var BASE = typeof CFG.publico === 'string' ? CFG.publico : '';
  var LIMITE = 12000, PAUSA = 3600000, MAN_CADA = 20000, EDAD_MAX = 3 * 86400000;
  var RUTA = /^(datos|fotos)\/[A-Za-z0-9._-]+$/;
  var HEX = /^[0-9a-f]{64}$/;
  var pausa = -1e12, man = null, manAt = -1e12, manPend = null, partes = {}, fotosDe = null;
  var conocidos = null;          /* the newest live sold-out list: {lista, ms (server time)} */
  var reloj = null;              /* the server's time of the newest answer: {ms, perf} */
  var estado = { ultimo: 'nada', copias: 0, funciones: 0, fallos: 0, falsas: 0 };
  var SUTIL = window.crypto && window.crypto.subtle && typeof window.crypto.subtle.digest === 'function' && window.TextEncoder ? window.crypto.subtle : null;

  function activo() { return !!BASE && !!CFG.url && performance.now() - pausa >= PAUSA; }
  function sinFuncion() { pausa = performance.now(); estado.ultimo = 'sin-funcion'; }
  function q(o) {
    return Object.keys(o || {}).filter(function (k) { return o[k] !== null && o[k] !== undefined && o[k] !== ''; })
      .map(function (k) { return encodeURIComponent(k) + '=' + encodeURIComponent(o[k]); }).join('&');
  }
  function vivoUrl(pagina, tv) { return CFG.url + '/rest/v1/rpc/sitio_vivo?' + q({ p_pagina: pagina, p_tv: tv }); }
  function hora(t) {
    var ms = Date.parse(t);
    if (isFinite(ms) && (!reloj || ms >= reloj.ms)) reloj = { ms: ms, perf: performance.now() };
  }
  function ahora() { return reloj ? { ms: reloj.ms + (performance.now() - reloj.perf), servidor: true } : { ms: Date.now(), servidor: false }; }

  /* one request with its time limit (the answer's body included); never throws */
  async function traer(url, opts) {
    var ctl = window.AbortController ? new AbortController() : null;
    var t = ctl ? setTimeout(function () { ctl.abort(); }, LIMITE) : null;
    try {
      var o = Object.assign({ signal: ctl ? ctl.signal : undefined }, opts || {});
      var res = await fetch(url, o), out = { status: res.status, ok: res.ok, body: null };
      if (res.ok) { try { out.body = await res.json(); } catch (e) { out.ok = false; } }
      else { try { await res.text(); } catch (e) {} }
      return out;
    } catch (e) { return { status: 0, ok: false, body: null }; }
    finally { if (t) clearTimeout(t); }
  }
  function funcion(nombre, params, op) {
    var h = { apikey: CFG.key, Authorization: 'Bearer ' + CFG.key };
    var post = !!(op && op.post);
    if (post) h['Content-Type'] = 'application/json';
    return traer(CFG.url + '/rest/v1/rpc/' + nombre + (!post && params ? '?' + q(params) : ''),
                 post ? { method: 'POST', headers: h, body: JSON.stringify(params || {}), cache: 'no-store' } : { headers: h, cache: 'no-store' })
      .then(function (r) { if (r.ok) { estado.funciones++; if (r.body && typeof r.body === 'object') hora(r.body.now); } return r; });
  }

  /* the SHA-256 of a text (as UTF-8), in hexadecimal; null when this browser cannot compute it (then no copy is used) */
  async function huella(texto) {
    if (!SUTIL || typeof texto !== 'string') return null;
    try {
      var b = new Uint8Array(await SUTIL.digest('SHA-256', new TextEncoder().encode(texto)));
      var out = '';
      for (var i = 0; i < b.length; i++) out += (b[i] < 16 ? '0' : '') + b[i].toString(16);
      return out;
    } catch (e) { return null; }
  }

  /* the manifest, read again when asked for a stamp it does not have (at most every 20 s); a bad one is ignored */
  function valido(m) {
    return m && m.v === 1 && typeof m.leido_en === 'string' && m.sellos && m.archivos && typeof m.archivos.menu === 'string';
  }
  async function manifiesto(forzar) {
    if (!BASE) return null;
    if (man && !forzar) return man;
    if (manPend) return manPend;                       /* one read at a time: the menu and a TV's data ask together */
    if (performance.now() - manAt < MAN_CADA) return man;
    manAt = performance.now();
    manPend = traer(BASE + '/manifiesto.json', { cache: 'no-store', credentials: 'omit' }).then(async function (r) {
      if (r.ok && valido(r.body)) {
        man = r.body;
        await fotos(man);
      } else estado.fallos++;
      manPend = null;
      return man;
    });
    return manPend;
  }
  /* a part's file, its text checked against its own stamp and parsed: {sello, datos, agotados}, or null */
  async function archivo(ruta) {
    if (typeof ruta !== 'string' || !RUTA.test(ruta)) return null;
    if (partes[ruta]) return partes[ruta];
    var r = await traer(BASE + '/' + ruta, { credentials: 'omit' });   /* named by its content: any cache may keep it */
    var f = r.ok ? r.body : null;
    if (!f || f.v !== 1 || typeof f.sello !== 'string' || !HEX.test(f.sello) || typeof f.texto !== 'string') { estado.fallos++; return null; }
    if (await huella(f.texto) !== f.sello) { if (SUTIL) estado.falsas++; return null; }
    var d;
    try { d = JSON.parse(f.texto); } catch (e) { estado.fallos++; return null; }
    var claves = Object.keys(partes);
    if (claves.length >= 8) delete partes[claves[0]];                    /* a few at a time: the menu, a TV, the board */
    partes[ruta] = { sello: f.sello, datos: d, agotados: Array.isArray(f.agotados) ? f.agotados : [] };
    return partes[ruta];
  }
  async function fotos(m) {
    var ruta = m && m.archivos && m.archivos.fotos;
    if (!ruta || ruta === fotosDe || !window.HG_FOTOS || !HG_FOTOS.publicadas) return;
    var r = await traer(BASE + '/' + ruta, { credentials: 'omit' });
    if (r.ok && r.body && r.body.fotos && typeof r.body.fotos === 'object') { HG_FOTOS.publicadas(BASE + '/', r.body.fotos); fotosDe = ruta; }
  }
  function rutaDe(m, parte, tv) {
    if (!m) return null;
    return parte === 'pantalla' ? (m.archivos.pantallas || {})[tv] : m.archivos[parte];
  }
  function selloDe(m, parte, tv) {
    if (!m || !m.sellos) return null;
    return parte === 'pantalla' ? (m.sellos.pantallas || {})[tv] : m.sellos[parte];
  }
  function extraer(parte, d) {
    if (d === null || d === undefined) return null;
    if (parte === 'menu') return Array.isArray(d) && d.length ? d : null;
    if (parte === 'tablero') return d && Array.isArray(d.grupos) ? { ajustes: d.ajustes || null, grupos: d.grupos } : null;
    return typeof d === 'object' && !Array.isArray(d) ? d : null;
  }
  async function copia(parte, sello, tv) {
    if (!BASE || typeof sello !== 'string' || !HEX.test(sello) || !SUTIL) return null;
    var m = await manifiesto(false);
    if (selloDe(m, parte, tv) !== sello) m = await manifiesto(true);   /* maybe published since */
    if (selloDe(m, parte, tv) !== sello) return null;
    var f = await archivo(rutaDe(m, parte, tv));
    if (!f || f.sello !== sello) return null;                         /* its text hashed to its stamp in archivo() */
    var d = extraer(parte, f.datos);
    if (d) { estado.copias++; estado.ultimo = 'copia'; }
    return d;
  }
  async function ultima(parte, tv) {
    if (!BASE) return null;
    var m = await manifiesto(true);                                     /* the newest the place has (at most every 20 s) */
    var lm = m ? Date.parse(m.leido_en) : NaN;
    if (!isFinite(lm) || ahora().ms - lm > EDAD_MAX) return null;     /* older than 3 days: not shown, as a TV's own copy */
    var f = await archivo(rutaDe(m, parte, tv)), d = f ? extraer(parte, f.datos) : null;
    if (d && parte === 'menu') d = agotar(d, f.agotados);
    return d ? { datos: d, leido_en: m.leido_en } : null;
  }
  function agotar(menu, agotados) {
    var fuera = {};
    (Array.isArray(agotados) ? agotados : []).forEach(function (id) { fuera[String(id)] = 1; });
    return (menu || []).map(function (c) {
      return Object.assign({}, c, { menu_items: (c.menu_items || []).map(function (i) { return Object.assign({}, i, { available: !fuera[String(i.id)] }); }) });
    });
  }
  function agotadosDe(menu) {
    var out = [];
    (Array.isArray(menu) ? menu : []).forEach(function (c) {
      (c && Array.isArray(c.menu_items) ? c.menu_items : []).forEach(function (i) { if (i && i.available !== true) out.push(i.id); });
    });
    return out;
  }
  function compuesto(sello, ids) {
    return String(sello) + '|' + (Array.isArray(ids) ? ids : []).map(String).sort().join(',');
  }
  function recordar(v) {
    var ms = Date.parse(v && v.now);
    if (v) hora(v.now);
    if (v && Array.isArray(v.agotados) && isFinite(ms) && (!conocidos || ms >= conocidos.ms)) conocidos = { lista: v.agotados, ms: ms };
  }

  /* the home page, the QR menu and the room page (codigo: the room's code, for its own function) */
  async function menu(o) {
    o = o || {};
    if (!activo()) return null;
    var v = await traer(vivoUrl('sitio'), { headers: { apikey: CFG.key, Authorization: 'Bearer ' + CFG.key }, cache: 'no-store' });
    if (v.status === 404) { sinFuncion(); return null; }
    var b = v.ok ? v.body : null;
    if (b && b.v === 1 && typeof b.menu === 'string' && Array.isArray(b.agotados)) {
      recordar(b);
      var c = await copia('menu', b.menu);
      if (c) return { menu: agotar(c, b.agotados), confirmado: true, de: 'copia', ahora: Date.parse(b.now) };
    }
    /* the copy is behind (or not what its stamp says), or the live read failed: the fixed-shape function, never the tables */
    var f = o.codigo ? await funcion('sitio_menu_habitacion', { p_code: o.codigo }, { post: true }) : await funcion('sitio_menu');
    if (f.ok && f.body && Array.isArray(f.body.menu)) {
      estado.ultimo = 'funcion';
      return { menu: f.body.menu, confirmado: true, de: 'funcion', ahora: Date.parse(f.body.now) };
    }
    if (f.ok && f.body && f.body.ok === false) return { menu: null, confirmado: true, de: 'funcion', error: f.body.error || 'unknown_room' };
    if (f.status === 404) { sinFuncion(); return null; }              /* 0047 reverted between the two questions */
    /* the database did not answer: the published copy as what it is (unconfirmed), with the newest sold-out list known */
    estado.fallos++;
    var u = await ultima('menu');
    if (!u) return { menu: null, confirmado: false, de: null };
    var lm = Date.parse(u.leido_en);
    var datos = conocidos && isFinite(lm) && conocidos.ms > lm ? agotar(u.datos, conocidos.lista) : u.datos;
    estado.ultimo = 'copia-sin-confirmar';
    return { menu: datos, confirmado: false, de: 'copia', leido_en: u.leido_en };
  }

  window.HG_SITIO = Object.freeze({
    get activo() { return activo(); },
    base: BASE,
    vivoUrl: vivoUrl, sinFuncion: sinFuncion, copia: copia, ultima: ultima, agotar: agotar, funcion: funcion, menu: menu,
    recordar: recordar, compuesto: compuesto, agotadosDe: agotadosDe, ahora: ahora,
    info: function () { return { base: BASE, activo: activo(), leido_en: man ? man.leido_en : null, ultimo: estado.ultimo, verificable: !!SUTIL,
                                 copias: estado.copias, funciones: estado.funciones, fallos: estado.fallos, falsas: estado.falsas }; }
  });
})();
