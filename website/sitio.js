/* Canopy OS · the public site's published copy (version 7 «Sitio público separado», docs/ACTIVACION-SITIO-PUBLICO.md).
   The publisher (ops/publicador) puts, every 10 minutes, the menu, the old board's data, each TV's data and the photos
   in a SEPARATE place (its own address, website/config.js «publico»): manifiesto.json (never cached) names the files
   (datos/<part>-<hash>.json, fotos/...) and the stamp of each part as the database had it when it was read.
   A page asks the database only the tiny live read (rpc/sitio_vivo, migration 0047: the server's time, the stamps of
   now and the products sold out) and takes the published part ONLY when its stamp equals the live one: then the copy IS
   what the database has now, and the live read confirms it (its prices count from when that read started, as any good
   read). When they differ (the publisher has not caught up, or has stopped), the page reads the fixed-shape functions
   (sitio_menu, sitio_tablero, pantalla_datos), never the tables. When the database does not answer at all, a page may
   show the published copy as what it is: unconfirmed, with the time it was read (no price on the TVs past their rule).
   With «publico» empty (today) nothing of this runs: every page reads exactly as before this version.
   HG_SITIO.activo                  the place is set and the live read exists (a 404 pauses this for an hour: before 0047
                                    or after its reversal, the pages read as before)
   HG_SITIO.vivoUrl(pagina, tv)     the address of the live read for that page ('sitio', 'menu', 'promos', 'tablero')
   HG_SITIO.sinFuncion()            the live read answered 404: pause for an hour
   HG_SITIO.copia(parte, sello, tv) the published part whose stamp is `sello` ('menu' → the menu as the pages read it,
                                    'tablero' → {ajustes, grupos}, 'pantalla' → that TV's pantalla_datos without its
                                    clock), or null: not published, another stamp, or the place did not answer
   HG_SITIO.ultima(parte, tv)       the published part whatever its stamp, {datos, leido_en}, or null (only for when the
                                    database does not answer: never shown as confirmed)
   HG_SITIO.agotar(menu, agotados)  a copy of the menu with «available» from the live read's list
   HG_SITIO.funcion(nombre, params) GET rpc/<nombre> with the public key: {status, ok, body} (status 0: no answer)
   HG_SITIO.menu({codigo})          for the home page, the QR menu and the room page: {menu, confirmado, de, leido_en}
                                    (de: 'copia' | 'funcion'), or null when the page should read as before
   HG_SITIO.info()                  for the diagnosis: the place, the manifest's time, what was used last
   The photos the publisher copied are drawn from its copy (fotos.js, after this site's own copies of version 3). */
(function () {
  'use strict';
  var CFG = window.HG_CONFIG || {};
  var BASE = typeof CFG.publico === 'string' ? CFG.publico : '';
  var LIMITE = 12000, PAUSA = 3600000, MAN_CADA = 20000;
  var RUTA = /^(datos|fotos)\/[A-Za-z0-9._-]+$/;
  var HEX = /^[0-9a-f]{32}$/;
  var pausa = -1e12, man = null, manAt = -1e12, manPend = null, partes = {}, fotosDe = null;
  var conocidos = null;          /* the newest live sold-out list: {lista, ms (server time)} */
  var estado = { ultimo: 'nada', copias: 0, funciones: 0, fallos: 0 };

  function activo() { return !!BASE && !!CFG.url && performance.now() - pausa >= PAUSA; }
  function sinFuncion() { pausa = performance.now(); estado.ultimo = 'sin-funcion'; }
  function q(o) {
    return Object.keys(o || {}).filter(function (k) { return o[k] !== null && o[k] !== undefined && o[k] !== ''; })
      .map(function (k) { return encodeURIComponent(k) + '=' + encodeURIComponent(o[k]); }).join('&');
  }
  function vivoUrl(pagina, tv) { return CFG.url + '/rest/v1/rpc/sitio_vivo?' + q({ p_pagina: pagina, p_tv: tv }); }

  /* one GET with its time limit (the answer's body included); never throws */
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
  function funcion(nombre, params) {
    return traer(CFG.url + '/rest/v1/rpc/' + nombre + (params ? '?' + q(params) : ''),
                 { headers: { apikey: CFG.key, Authorization: 'Bearer ' + CFG.key }, cache: 'no-store' })
      .then(function (r) { if (r.ok) estado.funciones++; return r; });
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
  async function archivo(ruta) {
    if (typeof ruta !== 'string' || !RUTA.test(ruta)) return null;
    if (partes[ruta]) return partes[ruta];
    var r = await traer(BASE + '/' + ruta, { credentials: 'omit' });   /* named by its content: any cache may keep it */
    if (!r.ok || !r.body || r.body.v !== 1) { estado.fallos++; return null; }
    var claves = Object.keys(partes);
    if (claves.length >= 8) delete partes[claves[0]];                    /* a few at a time: the menu, a TV, the board */
    partes[ruta] = r.body;
    return r.body;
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
  function extraer(parte, f) {
    if (!f) return null;
    if (parte === 'menu') return Array.isArray(f.menu) && f.menu.length ? f.menu : null;
    if (parte === 'tablero') return Array.isArray(f.grupos) ? { ajustes: f.ajustes || null, grupos: f.grupos } : null;
    return f.datos && typeof f.datos === 'object' ? f.datos : null;
  }
  async function copia(parte, sello, tv) {
    if (!BASE || typeof sello !== 'string' || !HEX.test(sello)) return null;
    var m = await manifiesto(false);
    if (selloDe(m, parte, tv) !== sello) m = await manifiesto(true);   /* maybe published since */
    if (selloDe(m, parte, tv) !== sello) return null;
    var f = await archivo(rutaDe(m, parte, tv));
    if (!f || f.sello !== sello) return null;
    var d = extraer(parte, f);
    if (d) { estado.copias++; estado.ultimo = 'copia'; }
    return d;
  }
  async function ultima(parte, tv) {
    if (!BASE) return null;
    var m = await manifiesto(!man);
    var f = m ? await archivo(rutaDe(m, parte, tv)) : null, d = extraer(parte, f);
    return d ? { datos: d, leido_en: m.leido_en } : null;
  }
  function agotar(menu, agotados) {
    var fuera = {};
    (Array.isArray(agotados) ? agotados : []).forEach(function (id) { fuera[String(id)] = 1; });
    return (menu || []).map(function (c) {
      return Object.assign({}, c, { menu_items: (c.menu_items || []).map(function (i) { return Object.assign({}, i, { available: !fuera[String(i.id)] }); }) });
    });
  }
  function recordar(v) {
    var ms = Date.parse(v && v.now);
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
      if (c) return { menu: agotar(c, b.agotados), confirmado: true, de: 'copia' };
      var f = o.codigo ? await funcion('sitio_menu_habitacion', { p_code: o.codigo }) : await funcion('sitio_menu');
      if (f.ok && f.body && Array.isArray(f.body.menu)) { estado.ultimo = 'funcion'; return { menu: f.body.menu, confirmado: true, de: 'funcion' }; }
      if (f.ok && f.body && f.body.ok === false) return { menu: null, confirmado: true, de: 'funcion', error: f.body.error || 'unknown_room' };
    }
    /* the database did not answer: the published copy as what it is (unconfirmed), with the newest sold-out list known */
    estado.fallos++;
    var u = await ultima('menu');
    if (!u) return null;
    var lm = Date.parse(u.leido_en);
    var datos = conocidos && isFinite(lm) && conocidos.ms > lm ? agotar(u.datos, conocidos.lista) : u.datos;
    estado.ultimo = 'copia-sin-confirmar';
    return { menu: datos, confirmado: false, de: 'copia', leido_en: u.leido_en };
  }

  window.HG_SITIO = Object.freeze({
    get activo() { return activo(); },
    base: BASE,
    vivoUrl: vivoUrl, sinFuncion: sinFuncion, copia: copia, ultima: ultima, agotar: agotar, funcion: funcion, menu: menu,
    recordar: recordar,
    info: function () { return { base: BASE, activo: activo(), leido_en: man ? man.leido_en : null, ultimo: estado.ultimo,
                                 copias: estado.copias, funciones: estado.funciones, fallos: estado.fallos }; }
  });
})();
