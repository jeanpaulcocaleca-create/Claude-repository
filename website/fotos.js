/* Canopy OS · the menu photos as the pages show them (versions 2 «Fotos livianas» and 3 «Fotos públicas fuera de la cuota
   de las cajas», docs/ACTIVACION-FOTOS.md).
   Version 2. The Menu Manager keeps two files for each photo, named after the product, a moment and the large file's size
   in pixels, and never overwrites one (each name is new):
     <producto>-<momento>-<ancho>x<alto>.g.jpg   the large one (long side at most 1600 px); menu_items.photo_url points here
     <producto>-<momento>-<ancho>x<alto>.t.jpg   its thumbnail (long side at most 480 px), for the lists
   (.png instead of .jpg for a photo with transparency). A page derives the thumbnail from the large one's name, so every
   page and TV that only reads photo_url keeps working unchanged. An older photo (any other name) has no thumbnail.
   Version 3. At each publish, pages.yml copies every photo the public pages and the TVs show into the site (fotos/) and
   lists them in fotos-lista.js (window.HG_FOTOS_LISTA, loaded before this file): original address -> the copy's path.
   A photo on that list is ALWAYS shown from the copy; if the copy does not load, no photo is shown (fail closed: it
   never falls back to Supabase, which would put the visit back on the tills' quota). A photo newer than the last
   publish (not on the list) still comes from where photo_url says, its thumbnail first.
   HG_FOTOS.miniatura(url)  the thumbnail's address, or null
   HG_FOTOS.medidas(url)    {w, h} of the large file from its name, or null
   HG_FOTOS.reducida(url)   true for a name of this kind
   HG_FOTOS.copia(url)      the full address of this site's copy, or null (not on the list, or no list)
   HG_FOTOS.lista()         the list as published ({v, hecho, version, origen, fotos}), or null
   HG_FOTOS.tv(url)         the address a TV uses: always the large photo (the same address for every use of a photo,
                            so a TV downloads each photo once), the copy when listed
   HG_FOTOS.direcciones(url, chica)  what an <img> asks for first and the one other address it may try (only for a
                            photo not on the list)
   HG_FOTOS.poner(img, url, {chica, ancho, alto, nitida, falla})  fills an <img>: loading="lazy" BEFORE the address (a
     browser starts the download the moment src is set), width and height, the thumbnail for a small one (chica, the
     default); nitida (a card wider than a tile, like the QR menu's favourites): the large photo instead when the screen
     would stretch the 480 px thumbnail more than 1.25 times (ancho x devicePixelRatio over 600: a 3x phone); when it
     does not load, the other address once (only off the list); then falla(img).
   HG_FOTOS.publicadas(base, fotos)  version 7 (docs/ACTIVACION-SITIO-PUBLICO.md): the photo list of the publisher's place
                            (sitio.js gives it once it has read the published manifest): a photo on it and NOT on this
                            site's own list (version 3) is drawn from the publisher's copy, with the same rule (listed:
                            the copy only, fail closed); this site's own copy always comes first.
   HG_FOTOS.enMemoria(url, listo, {reintento, corte})  for the TVs: the page's ONE copy of a photo, kept in memory for
     the page's life. For an address of this site (its copies, assets/) or of the project's own Storage (a photo newer
     than the last publish): one download, then listo(src) with what every <img> and background draws from then on,
     the bytes in memory (a blob: address), or listo(null) when the photo does not load. The address is never asked
     again while the copy is there, whatever the browser's cache does, and the copy outlives the page's own lists: a
     photo that leaves the slides and comes back is drawn from it (one copy per address, never more; at most the photos
     of the published list and the few newer ones, let go when the page reloads, as each publish makes it do).
     The download is never cut at a page's own limit (the page goes on without the photo and shows it when it arrives,
     and a later call while it is on its way waits for the same download); only one still not finished after `corte`
     ms (5 minutes by default: a connection that never ends) is given up. A photo that failed is downloaded again only
     when asked for again once `reintento` ms have passed since it was asked for (0 by default: at once).
     Storage is another server: should it not let the page read the bytes (no CORS), the photo is loaded as a picture by
     its address, listo(address), and that server's photos go by their address from then on, as before.
     Returns false, and does nothing, for any other host (the page draws it by its address, as before).
     An image object kept per address was not enough: a new element or background with the same address goes back to
     the browser, which serves it from its memory cache only while that cache still holds it (GitHub's runner, Chromium
     141 with the cache off, downloaded each photo of the old TV board 2 to 5 times a minute; Chromium 158 does the same
     on the three TV pages once its memory cache is cleared: 445 C4). */
(function () {
  'use strict';
  var RE = /^(.+\/[^\/?#]+-(\d{1,5})x(\d{1,5}))\.g\.(jpg|png)$/;
  function limpio(url) { return String(url == null ? '' : url).trim(); }
  function partes(url) { return RE.exec(limpio(url)); }
  function miniatura(url) { var m = partes(url); return m ? m[1] + '.t.' + m[4] : null; }
  function medidas(url) { var m = partes(url); return m ? { w: Number(m[2]), h: Number(m[3]) } : null; }
  function reducida(url) { return !!partes(url); }

  /* the list of copies (version 3) and where this site starts (this file sits at its root, like fotos/) */
  var L = window.HG_FOTOS_LISTA;
  var LISTA = L && typeof L === 'object' && L.fotos && typeof L.fotos === 'object' ? L : null;
  var RAIZ = (function () {
    try { var s = document.currentScript && document.currentScript.src; if (s) return new URL('.', s).href; } catch (e) {}
    return location.href.replace(/[#?].*$/, '').replace(/[^\/]*$/, '');
  })();
  var PUB = null, PUB_BASE = null;   /* version 7: the publisher's list and where its place starts */
  function de(lista, raiz, url) {
    if (!lista) return null;
    var e = Object.prototype.hasOwnProperty.call(lista, limpio(url)) ? lista[limpio(url)] : null;
    var ruta = e && typeof e.ruta === 'string' ? e.ruta : '';
    return /^(fotos|assets)\/[A-Za-z0-9._-]+$/.test(ruta) ? raiz + ruta : null;
  }
  function copia(url) { return de(LISTA && LISTA.fotos, RAIZ, url) || de(PUB, PUB_BASE, url); }
  function publicadas(base, fotos) {
    var o = origen(base);
    if (!o || !/^https?:$/.test(new URL(base).protocol) || !fotos || typeof fotos !== 'object') return;
    PUB_BASE = String(base).replace(/\/?$/, '/'); PUB = fotos;
  }
  function tv(url) { return copia(url) || limpio(url); }

  function direcciones(url, chica) {
    var t = chica ? miniatura(url) : null, ct = t ? copia(t) : null, cu = copia(url);
    if (ct) return [ct];                 /* listed: the copy only, never Supabase */
    if (cu) return [cu];
    return t ? [t, limpio(url)] : [limpio(url)];
  }
  function poner(im, url, o) {
    o = o || {};
    var chica = o.chica !== false;
    if (chica && o.nitida && o.ancho && (window.devicePixelRatio || 1) * o.ancho > 600) chica = false;
    var lista = direcciones(url, chica), i = 0;
    im.loading = 'lazy';                 /* before src: set after it, the download has already started */
    im.decoding = 'async';
    if (o.ancho) { im.width = o.ancho; im.height = o.alto || o.ancho; }
    im.addEventListener('error', function otra() {
      if (++i < lista.length) { im.src = lista[i]; return; }
      im.removeEventListener('error', otra);
      if (o.falla) o.falla(im);
    });
    im.src = lista[0];
    return im;
  }

  /* the TVs' memory: one entry per address, {estado: 'bajando' | 'lista' | 'fallo', src, avisar, desde} */
  var MEM = {}, POR_DIRECCION = {}, CORTE = 300000;
  function origen(url) { try { return new URL(url, location.href).origin; } catch (e) { return null; } }
  function deposito() { try { var c = window.HG_CONFIG; return c && c.url ? new URL(c.url).origin : null; } catch (e) { return null; } }
  function enMemoria(url, listo, o) {
    o = o || {};
    url = limpio(url);
    var org = url ? origen(url) : null;
    if (!org || (org !== location.origin && org !== deposito() && org !== (PUB_BASE ? origen(PUB_BASE) : null)) || POR_DIRECCION[org] || typeof fetch !== 'function' ||
        typeof Promise !== 'function' || !window.URL || !URL.createObjectURL) return false;
    var m = MEM[url];
    if (m && m.estado === 'fallo' && Date.now() - m.desde >= (Number(o.reintento) || 0)) m = null;
    if (!m) m = bajar(url, org, Number(o.corte) > 0 ? Number(o.corte) : CORTE);
    if (m.estado === 'bajando') m.avisar.push(listo);
    else { var src = m.estado === 'lista' ? m.src : null; Promise.resolve().then(function () { listo(src); }); }   /* never inside the call */
    return true;
  }
  function bajar(url, org, corte) {
    var m = MEM[url] = { estado: 'bajando', src: null, avisar: [], desde: Date.now() };
    var otro = org !== location.origin, ctl = window.AbortController ? new AbortController() : null, t = null;
    var fin = function (src) {
      if (m.estado !== 'bajando') { if (src && src !== url) URL.revokeObjectURL(src); return; }
      clearTimeout(t);
      m.estado = src ? 'lista' : 'fallo'; m.src = src || null;
      m.avisar.splice(0).forEach(function (f) { try { f(m.src); } catch (e) {} });
    };
    t = setTimeout(function () { if (ctl) ctl.abort(); fin(null); }, corte);
    var pide = { credentials: 'omit' };
    if (ctl) pide.signal = ctl.signal;
    if (otro) { pide.mode = 'cors'; pide.referrerPolicy = 'no-referrer'; }
    fetch(url, pide).then(function (r) {
      if (!r.ok) return fin(null);
      return r.blob().then(function (bytes) {
        if (m.estado !== 'bajando') return;
        var b = URL.createObjectURL(bytes), im = new Image();   /* decoded once, from memory: not a picture fails as an <img> would */
        im.onload = function () { fin(b); };
        im.onerror = function () { URL.revokeObjectURL(b); fin(null); };
        im.src = b;
      });
    }, function () {
      /* refused before any answer: on this site a network failure; on Storage also a server that does not let a page
         read the bytes (no CORS). The picture by its address tells them apart: when it loads, that server is drawn by
         address from then on (one download of this photo to learn it, once for the page's life) */
      if (!otro || m.estado !== 'bajando') return fin(null);
      var im = new Image();
      im.referrerPolicy = 'no-referrer';
      im.onload = function () { POR_DIRECCION[org] = true; fin(url); };
      im.onerror = function () { fin(null); };
      im.src = url;
    }).catch(function () { fin(null); });
    return m;
  }

  window.HG_FOTOS = Object.freeze({ miniatura: miniatura, medidas: medidas, reducida: reducida, poner: poner, direcciones: direcciones,
                                    copia: copia, tv: tv, enMemoria: enMemoria, lista: function () { return LISTA; },
                                    publicadas: publicadas });
})();
