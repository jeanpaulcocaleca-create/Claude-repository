/* Canopy OS · the list of the photos copied into this site (version 3 «Fotos públicas fuera de la cuota de las cajas»,
   docs/ACTIVACION-FOTOS.md). In the repository it is empty (null). At each publish, pages.yml replaces this file with the
   real list written by tools/fotos/copiar-fotos.py (the same object as fotos/manifest.json: original address -> the copy's
   path in this site, its bytes and its SHA-256) and puts the copies in fotos/. Read by fotos.js; with null every photo
   comes from the address the menu gives, as before version 3. */
window.HG_FOTOS_LISTA = null;
