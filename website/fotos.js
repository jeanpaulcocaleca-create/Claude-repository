/* Canopy OS · the menu photos as the pages show them (version 2 «Fotos livianas», docs/ACTIVACION-FOTOS.md).
   Since version 2 the Menu Manager keeps two files for each photo, named after the product, a moment and the large
   file's size in pixels, and never overwrites one (each name is new):
     <producto>-<momento>-<ancho>x<alto>.g.jpg   the large one (long side at most 1600 px); menu_items.photo_url points here
     <producto>-<momento>-<ancho>x<alto>.t.jpg   its thumbnail (long side at most 480 px), for the lists
   (.png instead of .jpg for a photo with transparency). A page derives the thumbnail from the large one's name, so
   every page and TV that only reads photo_url keeps working unchanged. An older photo (any other name) has no
   thumbnail and is shown as it is.
   HG_FOTOS.miniatura(url)  the thumbnail's address, or null
   HG_FOTOS.medidas(url)    {w, h} of the large file from its name, or null
   HG_FOTOS.reducida(url)   true for a name of this kind
   HG_FOTOS.poner(img, url, {chica, ancho, alto, falla})  fills an <img>: loading="lazy" BEFORE the address (a browser
     starts the download the moment src is set), width and height, the thumbnail for a small one (chica, the default)
     and, when the thumbnail does not load, the photo itself once; then falla(img). */
(function () {
  'use strict';
  var RE = /^(.+\/[^\/?#]+-(\d{1,5})x(\d{1,5}))\.g\.(jpg|png)$/;
  function partes(url) { return RE.exec(String(url == null ? '' : url).trim()); }
  function miniatura(url) { var m = partes(url); return m ? m[1] + '.t.' + m[4] : null; }
  function medidas(url) { var m = partes(url); return m ? { w: Number(m[2]), h: Number(m[3]) } : null; }
  function reducida(url) { return !!partes(url); }

  /* what an <img> asks for first and what it may try after (never more than one other address) */
  function direcciones(url, chica) {
    var t = chica ? miniatura(url) : null;
    return t ? [t, url] : [url];
  }
  function poner(im, url, o) {
    o = o || {};
    var lista = direcciones(url, o.chica !== false), i = 0;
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

  window.HG_FOTOS = Object.freeze({ miniatura: miniatura, medidas: medidas, reducida: reducida, poner: poner, direcciones: direcciones });
})();
