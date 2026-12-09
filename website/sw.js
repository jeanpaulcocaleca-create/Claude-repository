/* Canopy OS · the offline start of the staff pages (version 1, «La Caja sigue vendiendo», D-071).
   A service worker that keeps the site's OWN static files of the pages that work without the system (the POS, the
   kitchen screen, the time clock, the paper procedure, their scripts and the vendored supabase-js), so that a till
   restarted with no internet still opens its sale screen. It never keeps an answer of the API (Supabase is another
   origin and never passes here), version.json, photos, fonts or any other page.
   Network first: with a connection every page and script comes from the site exactly as before; the kept copy is served
   only when the network fails, takes more than 4 s or the site answers 5xx, and then the page's scripts come from the
   same copy. A script is kept and matched by its full address with its build (login.js?v=<build>, as pages.yml stamps
   it), so a page of one build never runs a script of another: a page that came from the site waits for its own scripts
   (or one fails), and only a page that came from the kept copy may take an older copy of a script it lacks.
   Versioned with version.js: pages register it as sw.js?v=<build>. A publish changes the build, so at the next load the
   browser installs the new worker, which keeps the new files and deletes the old ones.
   Kill switch: a file sw-off.txt on the site (any content), or a site without sw.js (a release from before it), makes it
   delete its copies and unregister. Browsers run it only over https (docs/ACTIVACION-CAJA-CONTINUA.md: «Enforce HTTPS»). */
'use strict';
var BUILD = new URL(self.location.href).searchParams.get('v') || 'dev';
var CACHE = 'hg-shell-' + BUILD;
var BASE = new URL('./', self.location.href);
/* the pages, the scripts pages.yml stamps with ?v=<build>, and the vendored library (its address names its version) */
var PAGES = ['pos.html', 'kitchen.html', 'time.html', 'contingencia.html'];
var STAMPED = ['config.js', 'version.js', 'keypad.js', 'login.js', 'access.js', 'lang.js'];
var PLAIN = ['vendor/supabase-js-2.49.1/supabase.js'];
var KEEP = {}, PRETTY = {};
PAGES.concat(STAMPED, PLAIN).forEach(function (p) { KEEP[new URL(p, BASE).pathname] = 1; });
['pos', 'kitchen', 'time', 'contingencia'].forEach(function (p) { PRETTY[new URL(p, BASE).pathname] = new URL(p + '.html', BASE).pathname; });

self.addEventListener('install', function (e) {
  e.waitUntil(caches.open(CACHE).then(function (c) {
    /* straight from the site (never the browser's own older copy); all of them or none. The stamped scripts are kept
       under the address this build's pages ask for */
    var urls = PAGES.concat(PLAIN).map(function (p) { return new URL(p, BASE).href; })
      .concat(STAMPED.map(function (p) { return new URL(p, BASE).href + '?v=' + encodeURIComponent(BUILD); }));
    return c.addAll(urls.map(function (u) { return new Request(u, { cache: 'reload' }); }));
  }).then(function () { return self.skipWaiting(); }));
});
self.addEventListener('activate', function (e) {
  e.waitUntil(caches.keys().then(function (keys) {
    return Promise.all(keys.filter(function (k) { return k.indexOf('hg-shell-') === 0 && k !== CACHE; }).map(function (k) { return caches.delete(k); }));
  }).then(function () { return self.clients.claim(); }).then(function () { checkOff(true); }));   /* not awaited: a silent network never holds the activation */
});

/* the kill switch: sw-off.txt on the site, or sw.js gone from it. Asked at most every 10 s, on a page load; no answer
   within 5 s (no internet) changes nothing */
var lastCheck = 0;
function checkOff(force) {
  if (!force && Date.now() - lastCheck < 10000) return Promise.resolve();
  lastCheck = Date.now();
  var ask = function (p) {
    var ctl = typeof AbortController === 'function' ? new AbortController() : null;
    var t = setTimeout(function () { if (ctl) ctl.abort(); }, 5000);
    return fetch(new URL(p, BASE).href + '?t=' + Date.now(), { cache: 'no-store', signal: ctl ? ctl.signal : undefined })
      .then(function (r) { clearTimeout(t); return r.status; }, function () { clearTimeout(t); return 0; });
  };
  return Promise.all([ask('sw-off.txt'), ask('sw.js')]).then(function (s) {
    if (s[0] === 200 || s[1] === 404) return off();
  });
}
var dead = false;   /* switched off: nothing more is kept or served from a copy (the page in use finishes as it is) */
function dropAll() {
  return caches.keys().then(function (keys) {
    return Promise.all(keys.filter(function (k) { return k.indexOf('hg-shell-') === 0; }).map(function (k) { return caches.delete(k); }));
  });
}
function off() {
  dead = true;
  return self.registration.unregister().then(dropAll)
    .then(function () { return new Promise(function (ok) { setTimeout(ok, 1500); }); }).then(dropAll);   /* a copy written meanwhile goes too */
}

/* a page answered from the kept copy (by the id of the page it became): its scripts come from that same copy too, so
   the page and its scripts are of one build and a network that never answers costs one wait, not one per script */
var fromKept = {}, nKept = 0;
self.addEventListener('fetch', function (e) {
  var req = e.request;
  if (dead || req.method !== 'GET') return;
  var u = new URL(req.url);
  if (u.origin !== self.location.origin) return;                    /* Supabase, fonts, photos: never here */
  var path = PRETTY[u.pathname] || u.pathname;
  if (!KEEP[path]) return;                                          /* only the staff pages that work without the system */
  /* a page by its path; a script by its path and its build (?v=), never one build's copy for another's address */
  var v = req.mode === 'navigate' ? null : u.searchParams.get('v');
  var key = new URL(path, self.location.origin).href + (v ? '?v=' + encodeURIComponent(v) : '');
  if (req.mode === 'navigate') {
    e.waitUntil(checkOff(false));
    e.respondWith(networkFirst(req, key, function () {
      if (!e.resultingClientId) return;
      if (++nKept > 200) { fromKept = {}; nKept = 1; }
      fromKept[e.resultingClientId] = 1;
    }));
    return;
  }
  e.respondWith(e.clientId && fromKept[e.clientId] ? keptFirst(req, key) : networkFirst(req, key));
});

/* the copy kept under exactly this address (any build only when anyBuild: a page that came from the kept copy) */
function kept(key, anyBuild) {
  return caches.open(CACHE).then(function (c) {
    return c.match(key).then(function (hit) { return hit || (anyBuild ? c.match(key, { ignoreSearch: true }) : null); });
  }).then(function (r) { return r || null; }, function () { return null; });
}
/* the site's answer when it comes within 4 s (and the copy kept fresh); otherwise the kept copy (onKept says so): when
   the network fails, takes longer, or the site answers 5xx (a GitHub Pages incident) while a copy is kept. With no copy
   of this exact address the site's own answer is awaited, whatever it is */
function networkFirst(req, key, onKept) {
  return new Promise(function (resolve) {
    var done = false, timer = null;
    var give = function (r, fromCopy) {
      if (done || !r) return;
      done = true; clearTimeout(timer);
      if (fromCopy && onKept) { try { onKept(); } catch (x) {} }
      resolve(r);
    };
    timer = setTimeout(function () { kept(key).then(function (hit) { give(hit, true); }); }, 4000);
    fetch(req).then(function (res) {
      if (res && res.ok && res.type === 'basic' && !res.redirected && !dead) {
        var copy = res.clone();
        caches.open(CACHE).then(function (c) { return dead ? null : c.put(key, copy); }).then(null, function () {});
      }
      if (res && res.status >= 500) { kept(key).then(function (hit) { give(hit || res, !!hit); }); return; }
      give(res, false);
    }, function () {
      kept(key).then(function (hit) { if (hit) give(hit, true); else give(Response.error(), false); });
    });
  });
}
/* a script of a page that came from the kept copy: the copy of its own build; failing that, the copy of an earlier build
   (the page is already an older one, and without it the till would not open offline); failing that, the site */
function keptFirst(req, key) {
  return kept(key, true).then(function (hit) { return hit || fetch(req); });
}
