/* Canopy OS · the public site's published copy (version 7 «Sitio público separado», docs/ACTIVACION-SITIO-PUBLICO.md).
   The publisher (ops/publicador) puts, every 10 minutes, the menu, the old board's data, each TV's data and the photos
   in a SEPARATE place (its own address, website/config.js «publico»): manifiesto.json (never cached) names the files
   (datos/<part>-<hash>.json, fotos/...) and the stamp of each part as the database had it when it was read.
   A page takes a published part ONLY when its stamp is the live one AND the SHA-256 of the part's text, computed here,
   is that stamp: then the copy IS what the database has now, whoever runs the place (nobody can pass another content off
   as the database's). The home page, the QR menu and the room page ask the database ONE question per visit, in every
   state: rpc/sitio_menu (or sitio_menu_habitacion) with the stamp of the copy they have at hand («tengo»), sent only once
   that copy has arrived and checked out (second review, 2026-12-10: a part late, missing or forged made a second
   question); when it is the stamp of now the answer is tiny (that stamp and what is sold out) and the page uses its
   copy, otherwise the answer is the menu itself, in that page's own columns («forma»), as compact JSON: lighter than its
   table read before this version. A page left open that got the menu itself reads the manifest again on its next visit
   (at most every 20 s), so the tiny answer comes back once the publisher has caught up. The TVs
   poll the live read (rpc/sitio_vivo) and send back the «h» of the last one: while nothing changes the answer is
   {v, now, igual} (smaller than version 4's question). When the copy differs (the publisher has not caught up, or has
   stopped, or the file is not what its stamp says), a page reads the fixed-shape functions (sitio_menu,
   sitio_menu_habitacion, sitio_tablero, sitio_pantalla), never the tables. Only when the database does not answer at all
   may a page show the published copy as what it is: unconfirmed, with the time it was read, at most 3 days old (no
   price on the TVs past their rule). The place is never waited for long: its manifest within 2 s, a part within 3 s,
   the photo list within 1.5 s, else the database's answer (review 2026-12-10).
   With «publico» empty (today) nothing of this runs: every page reads exactly as before this version.
   HG_SITIO.activo                  the place is set and the functions exist (a 404 pauses this for an hour: before 0047
                                    or after its reversal, the pages read as before)
   HG_SITIO.vivo(pagina, tv, pedir) the TVs' live read for that page ('menu', 'promos', 'tablero'): pedir(url) gives
                                    {status, ok, body} (the page's own request, with its time limit); the answer's body
                                    is always the whole one ({v, now, h, menu, datos, agotados}): an «igual» is completed
                                    from the last whole answer of that page, the one whose «h» was sent
   HG_SITIO.sinFuncion()            a function answered 404: pause for an hour
   HG_SITIO.copia(parte, sello, tv) the published part whose stamp is `sello` and whose text hashes to it ('menu' → the
                                    menu without «available», 'tablero' → {ajustes, grupos}, 'pantalla' → that TV's
                                    pantalla_datos without its clock), or null: not published, another stamp, a text that
                                    is not what its stamp says, no SHA-256 in this browser, or the place did not answer
                                    in time
   HG_SITIO.ultima(parte, tv)       the published part whatever its stamp, {datos, leido_en}, or null (only for when the
                                    database does not answer: never shown as confirmed; the manifest read again; none
                                    older than 3 days)
   HG_SITIO.agotar(menu, agotados)  a copy of the menu with «available» from the live read's list
   HG_SITIO.compuesto(sello, ids)   a menu's stamp with its products sold out (in any order): what a TV holds
   HG_SITIO.agotadosDe(menu)        the ids of the products a menu shows as not available
   HG_SITIO.funcion(nombre, params, {post}) rpc/<nombre> with the public key (GET; POST with a JSON body for a room's
                                    code, which then stays out of addresses and logs): {status, ok, body} (status 0: no answer)
   HG_SITIO.menu({codigo, forma})   for the home page ('portada'), the QR menu ('qr') and the room page ('habitacion',
                                    with its code): null when the page should read as before (place empty, or 0047 not
                                    there); else {menu, confirmado, de ('copia' | 'funcion'), leido_en, ahora (the
                                    server's time, ms), error}: menu null when there is nothing to show (the page shows its
                                    own failure, never reading the tables)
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
  /* how long a page waits for the place before it asks the database for everything (review 2026-12-10: a hanging place
     left every public page blank for 12 s); only the tests shorten or lengthen them (window.HG_SITIO_PRUEBA) */
  var PLAZO = (function () {
    var o = { manifiesto: 2000, parte: 3000, fotos: 1500 };
    try { var t = window.HG_SITIO_PRUEBA || {}; Object.keys(o).forEach(function (k) { if (Number(t[k]) > 0) o[k] = Number(t[k]); }); } catch (e) {}
    return o;
  })();
  var RUTA = /^(datos|fotos)\/[A-Za-z0-9._-]+$/;
  var HEX = /^[0-9a-f]{64}$/;
  var pausa = -1e12, man = null, manAt = -1e12, manPend = null, partes = {}, fotosDe = null, fotosPend = null;
  var conocidos = null;          /* the newest live sold-out list: {lista, ms (server time)} */
  var reloj = null;              /* the server's time of the newest answer: {ms, perf} */
  var vivos = {};                /* the last whole live read of each TV page ('pagina|tv'): its «h» is sent back */
  var estado = { ultimo: 'nada', copias: 0, funciones: 0, fallos: 0, falsas: 0, iguales: 0 };
  var SUTIL = window.crypto && window.crypto.subtle && typeof window.crypto.subtle.digest === 'function' && window.TextEncoder ? window.crypto.subtle : null;

  function activo() { return !!BASE && !!CFG.url && performance.now() - pausa >= PAUSA; }
  function sinFuncion() { pausa = performance.now(); estado.ultimo = 'sin-funcion'; }
  function q(o) {
    return Object.keys(o || {}).filter(function (k) { return o[k] !== null && o[k] !== undefined && o[k] !== ''; })
      .map(function (k) { return encodeURIComponent(k) + '=' + encodeURIComponent(o[k]); }).join('&');
  }
  function hora(t) {
    var ms = Date.parse(t);
    if (isFinite(ms) && (!reloj || ms >= reloj.ms)) reloj = { ms: ms, perf: performance.now() };
  }
  function ahora() { return reloj ? { ms: reloj.ms + (performance.now() - reloj.perf), servidor: true } : { ms: Date.now(), servidor: false }; }
  /* a promise, or null when it has not settled within ms (the work goes on; its result is kept for the next time) */
  function plazo(p, ms) {
    if (!p) return Promise.resolve(null);
    return new Promise(function (ok) {
      var t = setTimeout(function () { ok(null); }, ms);
      Promise.resolve(p).then(function (v) { clearTimeout(t); ok(v); }, function () { clearTimeout(t); ok(null); });
    });
  }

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
    var post = !!(op && op.post), p = {};
    Object.keys(params || {}).forEach(function (k) { if (params[k] !== null && params[k] !== undefined) p[k] = params[k]; });
    if (post) h['Content-Type'] = 'application/json';
    var qs = q(p);
    return traer(CFG.url + '/rest/v1/rpc/' + nombre + (!post && qs ? '?' + qs : ''),
                 post ? { method: 'POST', headers: h, body: JSON.stringify(p), cache: 'no-store' } : { headers: h, cache: 'no-store' })
      .then(function (r) { if (r.ok) { estado.funciones++; if (r.body && typeof r.body === 'object') hora(r.body.now); } return r; });
  }

  /* the TVs' live read, with the «h» of the last whole answer of that page: an «igual» is that answer, still true now */
  async function vivo(pagina, tv, pedir) {
    var k = pagina + '|' + (tv || ''), w = vivos[k];
    var r = await pedir(CFG.url + '/rest/v1/rpc/sitio_vivo?' + q({ p_pagina: pagina, p_tv: tv, p_h: w ? w.h : null }));
    var b = r && r.ok ? r.body : null;
    if (b && typeof b === 'object' && b.v === 1) {
      if (b.igual === true) {
        if (w) { estado.iguales++; r.body = Object.assign({}, w, { now: b.now, igual: true }); }
        else r.body = null;                                            /* never asked with an «h»: not an answer */
      } else if (typeof b.h === 'string' && HEX.test(b.h)) vivos[k] = b;
      else delete vivos[k];
    }
    return r;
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

  /* the manifest, read again when asked for a stamp it does not have (at most every 20 s); a bad one is ignored. The
     photo list it names is read alongside, never waited for here (listas() waits for it, briefly) */
  function valido(m) {
    return m && m.v === 1 && typeof m.leido_en === 'string' && m.sellos && m.archivos && typeof m.archivos.menu === 'string';
  }
  async function manifiesto(forzar) {
    if (!BASE) return null;
    if (man && !forzar) return man;
    if (manPend) return manPend;                       /* one read at a time: the menu and a TV's data ask together */
    if (performance.now() - manAt < MAN_CADA) return man;
    manAt = performance.now();
    manPend = traer(BASE + '/manifiesto.json', { cache: 'no-store', credentials: 'omit' }).then(function (r) {
      if (r.ok && valido(r.body)) {
        man = r.body;
        var f = fotos(man);
        if (f) fotosPend = f;
      } else estado.fallos++;
      manPend = null;
      return man;
    });
    return manPend;
  }
  /* the photo list of the newest manifest, waited for at most PLAZO.fotos before a page draws (a photo the publisher copied
     is then drawn from its copy, not asked of Supabase); later, it still takes effect for the photos drawn after */
  function listas() { return plazo(fotosPend, PLAZO.fotos); }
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
  function fotos(m) {
    var ruta = m && m.archivos && m.archivos.fotos;
    if (!ruta || ruta === fotosDe || !window.HG_FOTOS || !HG_FOTOS.publicadas || typeof ruta !== 'string' || !RUTA.test(ruta)) return null;
    return traer(BASE + '/' + ruta, { credentials: 'omit' }).then(function (r) {
      if (r.ok && r.body && r.body.fotos && typeof r.body.fotos === 'object') { HG_FOTOS.publicadas(BASE + '/', r.body.fotos); fotosDe = ruta; }
    });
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
    var m = await plazo(manifiesto(false), PLAZO.manifiesto);
    /* maybe published since (not when the place has not answered the first read yet: never waited for twice) */
    if (selloDe(m, parte, tv) !== sello && !manPend) m = await plazo(manifiesto(true), PLAZO.manifiesto);
    if (selloDe(m, parte, tv) !== sello) return null;
    var f = await plazo(archivo(rutaDe(m, parte, tv)), PLAZO.parte);
    if (!f || f.sello !== sello) return null;                         /* its text hashed to its stamp in archivo() */
    var d = extraer(parte, f.datos);
    if (d) { estado.copias++; estado.ultimo = 'copia'; await listas(); }
    return d;
  }
  async function ultima(parte, tv) {
    if (!BASE) return null;
    var m = await plazo(manifiesto(true), PLAZO.manifiesto);           /* the newest the place has (at most every 20 s) */
    var lm = m ? Date.parse(m.leido_en) : NaN;
    if (!isFinite(lm) || ahora().ms - lm > EDAD_MAX) return null;     /* older than 3 days: not shown, as a TV's own copy */
    var f = await plazo(archivo(rutaDe(m, parte, tv)), PLAZO.parte), d = f ? extraer(parte, f.datos) : null;
    if (d && parte === 'menu') d = agotar(d, f.agotados);
    if (d) await listas();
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

  /* the home page ('portada'), the QR menu ('qr') and the room page ('habitacion', with its code): ONE question to the
     database in every state (second review, 2026-12-10). The copy first, within its time limits (the manifest 2 s, the
     part 3 s), checked (its text hashes to its stamp); only then does the question carry that stamp. A part late,
     missing or forged, or no SHA-256 here: the question goes without a stamp and its answer is the menu itself (never a
     second question). After such an answer the next visit of this page (the QR menu refreshes every minute) reads the
     manifest again, at most every 20 s: the publisher's newer stamp brings the tiny answer back */
  var revisar = false;
  async function menu(o) {
    o = o || {};
    if (!activo()) return null;
    var m = SUTIL ? await plazo(manifiesto(revisar), PLAZO.manifiesto) : null;
    var s = m ? selloDe(m, 'menu') : null, tengo = null, copia = null;
    if (typeof s === 'string' && HEX.test(s)) {
      var c = await plazo(archivo(rutaDe(m, 'menu')), PLAZO.parte);    /* its text hashed to its stamp in archivo() */
      copia = c && c.sello === s ? extraer('menu', c.datos) : null;
      if (copia) tengo = s;
    }
    var p = { p_forma: o.forma || null, p_tengo: tengo };
    var f = await (o.codigo ? funcion('sitio_menu_habitacion', Object.assign({ p_code: o.codigo }, p), { post: true }) : funcion('sitio_menu', p));
    if (f.status === 404) { sinFuncion(); return null; }               /* 0047 not there (or reverted): as before */
    var b = f.ok && f.body && typeof f.body === 'object' ? f.body : null;
    if (b && b.ok === false) return { menu: null, confirmado: true, de: 'funcion', error: b.error || 'unknown_room' };
    if (b && tengo && !b.menu && b.sello === tengo && Array.isArray(b.agotados)) {
      /* the copy at hand is what the database has now */
      recordar(b);
      revisar = false;
      estado.copias++; estado.ultimo = 'copia';
      await listas();
      return { menu: agotar(copia, b.agotados), confirmado: true, de: 'copia', ahora: Date.parse(b.now) };
    }
    if (b && Array.isArray(b.menu)) {
      estado.ultimo = 'funcion';
      if (m) { revisar = true; await listas(); }                     /* the copy was behind, or did not come: look again next time */
      return { menu: b.menu, confirmado: true, de: 'funcion', ahora: Date.parse(b.now) };
    }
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
    vivo: vivo, sinFuncion: sinFuncion, copia: copia, ultima: ultima, agotar: agotar, funcion: funcion, menu: menu,
    recordar: recordar, compuesto: compuesto, agotadosDe: agotadosDe, ahora: ahora,
    info: function () { return { base: BASE, activo: activo(), leido_en: man ? man.leido_en : null, ultimo: estado.ultimo, verificable: !!SUTIL,
                                 copias: estado.copias, funciones: estado.funciones, fallos: estado.fallos, falsas: estado.falsas,
                                 iguales: estado.iguales }; }
  });
})();
