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
   HG_FOTOS.enMemoria(url, listo, limite)  for the TVs: one download of an address of THIS site (its copies, assets/) into
     the page's memory; listo(blobUrl) once the bytes are here and decode as a picture, listo(null) when they do not
     (or after limite ms). Every <img> or background then draws blobUrl, from memory: the address is never asked again
     for the page's life, whatever the browser's cache does. An image object kept per address was not enough: a new
     element or background with the same address goes back to the browser, which serves it from its memory cache only
     while that cache still holds it (GitHub's runner, Chromium 141 with the cache off, downloaded each photo of the old
     TV board 2 to 5 times a minute; Chromium 158 does the same on the three TV pages once its memory cache is cleared:
     445 C4). Returns false, and does nothing, for another host's address (Supabase, for a photo newer than the last
     publish): reading it would need that server's CORS permission, so the page draws it by its address as before. */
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
  function copia(url) {
    if (!LISTA) return null;
    var e = Object.prototype.hasOwnProperty.call(LISTA.fotos, limpio(url)) ? LISTA.fotos[limpio(url)] : null;
    var ruta = e && typeof e.ruta === 'string' ? e.ruta : '';
    return /^(fotos|assets)\/[A-Za-z0-9._-]+$/.test(ruta) ? RAIZ + ruta : null;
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

  function propia(url) { try { return new URL(url, location.href).origin === location.origin; } catch (e) { return false; } }
  function enMemoria(url, listo, limite) {
    url = limpio(url);
    if (!url || !propia(url) || typeof fetch !== 'function' || !window.URL || !URL.createObjectURL) return false;
    var hecho = false, ctl = window.AbortController ? new AbortController() : null, t = null;
    var fin = function (b) {
      if (hecho) { if (b) URL.revokeObjectURL(b); return; }
      hecho = true; clearTimeout(t); listo(b);
    };
    if (limite) t = setTimeout(function () { if (ctl) ctl.abort(); fin(null); }, limite);
    fetch(url, ctl ? { signal: ctl.signal } : {}).then(function (r) {
      if (!r.ok) throw new Error('http ' + r.status);
      return r.blob();
    }).then(function (bytes) {
      var b = URL.createObjectURL(bytes), im = new Image();   /* decoded once, from memory: not a picture fails as an <img> would */
      im.onload = function () { fin(b); };
      im.onerror = function () { URL.revokeObjectURL(b); fin(null); };
      im.src = b;
    }).catch(function () { fin(null); });
    return true;
  }

  window.HG_FOTOS = Object.freeze({ miniatura: miniatura, medidas: medidas, reducida: reducida, poner: poner, direcciones: direcciones,
                                    copia: copia, tv: tv, enMemoria: enMemoria, lista: function () { return LISTA; } });
})();
