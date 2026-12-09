/* Hanging Garden Café · staff sign-in, shared by pos, kitchen, sales, time, inventory, admin and home
   (reset.html uses the Show button only). Load it after supabase-js: <script src="login.js"></script>
   Page handler:  var res = await HG_LOGIN.signIn(db); if (res.ok) refreshAuth();

   On a tablet a login fails for reasons the page used to hide behind one sentence: a word the keyboard
   capitalised or corrected, a space after a suggested word, a saved password filled in by the tablet,
   a login that was never confirmed, too many tries from the café's connection, or no internet.
   The fields stay plain, Show lets the person read the password, and the message says which it was.

   Since version 1 («La Caja sigue vendiendo», D-071) it also keeps a device's sign-in when the system refuses or does
   not answer (see «the system refusing or not answering» below) and gives the pages:
     HG_LOGIN.health()      {ok} or {ok: false, kind: 'refused'|'limited'|'server'|'timeout'|'network'|'offline', since}
                            (and the window event 'hg-health' when it changes)
     HG_LOGIN.held()        the sign-in this device holds, even expired (to open the page from it), or null
     HG_LOGIN.session(db)   the library's sign-in, or the held one when the library could not renew it
     HG_LOGIN.signOut(db)   «Cerrar sesión» that always signs this device out */
(function () {
  'use strict';
  var MSG = {
    invalid: 'The email or the password is not right. Tap Show to check the password.',
    unconfirmed: 'This login is not activated yet. The owner must confirm it in Supabase.',
    limited: 'Too many tries. Wait 5 minutes, then try again.',
    banned: 'This login is blocked. Ask the owner.',
    offline: 'This device has no internet. Check the Wi-Fi and try again.',
    network: 'Could not reach the sign-in server. Check the Wi-Fi, and the date and time of this device.',
    server: 'The sign-in server is not answering. Wait a minute and try again.',
    disabled: 'Email sign-in is switched off in Supabase. Ask the owner.',
    captcha: 'Supabase asks for a captcha that this page does not have. The owner must switch it off.',
    refused: 'The system is refusing every request right now (it is not your password). Try again when it answers.',
    other: 'That login did not work.'
  };
  var EDGE = /^[\s​-‍﻿]+|[\s​-‍﻿]+$/g;

  function why(e) {
    var c = String(e.code || '').toLowerCase(), m = String(e.message || ''), s = Number(e.status) || 0, n = e.name || '';
    if (c === 'invalid_credentials' || c === 'validation_failed' || /invalid login credentials/i.test(m)) return 'invalid';
    if (c === 'email_not_confirmed' || /email not confirmed/i.test(m)) return 'unconfirmed';
    if (c === 'over_request_rate_limit' || s === 429 || /rate limit/i.test(m)) return 'limited';
    if (c === 'user_banned' || /banned/i.test(m)) return 'banned';
    if (c === 'email_provider_disabled' || /logins are disabled/i.test(m)) return 'disabled';
    if (c === 'captcha_failed' || /captcha/i.test(m)) return 'captcha';
    if (s === 402 || /^exceed_|quota/.test(c)) return 'refused';            /* the service refuses everyone (D-071) */
    if (n === 'AuthRetryableFetchError' && !s) return navigator.onLine === false ? 'offline' : 'network';
    if (n === 'AuthRetryableFetchError' || n === 'AuthUnknownError' || s >= 500) return 'server';
    return 'other';
  }

  function css() {
    if (document.querySelector('style[data-hgl]')) return;
    var s = document.createElement('style'); s.setAttribute('data-hgl', '');
    s.textContent = '.hgl-row{display:flex;gap:.4rem;align-items:stretch}.hgl-row input{flex:1 1 auto;min-width:0}' +
      'button.hgl-show{width:auto !important;flex:none !important;margin:0 !important;min-height:44px !important;padding:0 .9em !important;' +
      'background:transparent !important;color:inherit !important;border:1.5px solid rgba(120,120,110,.45) !important;border-radius:10px !important;font-weight:600 !important}' +
      'button.hgl-show:hover{background:rgba(0,0,0,.05) !important}' +
      '.hgl-clock{position:fixed;right:.7rem;bottom:.7rem;z-index:2147481500;max-width:340px;display:flex;gap:.6rem;align-items:flex-start;pointer-events:none;' +
      'background:#FFF4D6;color:#5A3E00;border:1.5px solid #E2B550;border-radius:12px;padding:.6rem .7rem .6rem .9rem;' +
      'font:600 .85rem/1.35 Figtree,system-ui,sans-serif;box-shadow:0 6px 20px rgba(8,20,13,.2)}' +
      '.hgl-clock button{all:unset;cursor:pointer;font-size:1.3rem;line-height:1;padding:.45rem .6rem;margin:-.45rem -.5rem -.45rem 0;pointer-events:auto}' +
      '@media print{.hgl-clock{display:none !important}}';
    document.head.appendChild(s);
  }
  function plain(el) {
    if (!el) return;
    el.setAttribute('autocapitalize', 'none'); el.setAttribute('autocorrect', 'off'); el.setAttribute('spellcheck', 'false');
  }
  function setShow(pw, b, show) {
    pw.type = show ? 'text' : 'password'; b.textContent = show ? 'Hide' : 'Show';
    b.setAttribute('aria-label', show ? 'Hide password' : 'Show password');
  }
  function addShow(pw) {
    if (!pw || !pw.parentNode || pw.parentNode.classList.contains('hgl-row')) return;
    css(); plain(pw);
    var row = document.createElement('div'); row.className = 'hgl-row';
    pw.parentNode.insertBefore(row, pw); row.appendChild(pw);
    var b = document.createElement('button'); b.type = 'button'; b.className = 'hgl-show'; b.setAttribute('aria-controls', pw.id);
    setShow(pw, b, false);
    b.addEventListener('click', function () { setShow(pw, b, pw.type === 'password'); pw.focus(); });
    row.appendChild(b);
  }

  var busy = false;
  async function signIn(db) {
    var em = document.getElementById('em'), pw = document.getElementById('pw'), err = document.getElementById('loginErr');
    var btn = document.querySelector('#loginForm button[type=submit]');
    if (busy) return { ok: false, reason: 'busy' };
    var email = em.value.replace(/\s+/g, '').toLowerCase(), pass = pw.value;
    em.value = email; err.classList.remove('ok'); err.textContent = '';
    busy = true; if (btn){ btn.disabled = true; btn.textContent = 'Signing in…'; }
    try {
      var r = await db.auth.signInWithPassword({ email: email, password: pass });
      var trimmed = pass.replace(EDGE, '');
      if (r.error && why(r.error) === 'invalid' && trimmed && trimmed !== pass) {   /* a space before or after: one more try without it */
        var r2 = await db.auth.signInWithPassword({ email: email, password: trimmed });
        if (!r2.error || why(r2.error) !== 'invalid') r = r2;
      }
      if (r.error) {
        var k = why(r.error);
        err.textContent = MSG[k];
        /* the technical reason, small, for whoever helps on the phone */
        var d = document.createElement('small'); d.setAttribute('data-no-translate', '');
        d.style.cssText = 'display:block;opacity:.7;margin-top:.3rem';
        d.textContent = '(' + (r.error.code || r.error.name || 'error') + (r.error.status ? ' · ' + r.error.status : '') + ')';
        err.appendChild(d);
        if (k === 'invalid') pw.focus();
        /* the system did not answer or refused everyone: nothing is kept for a later try, not even in the box */
        if (k === 'refused' || k === 'server' || k === 'network' || k === 'offline') pw.value = '';
        return { ok: false, reason: k, error: r.error };
      }
      pw.value = '';
      var sb = pw.parentNode.querySelector('.hgl-show'); if (sb) setShow(pw, sb, false);
      return { ok: true };
    } catch (e) {
      err.textContent = MSG.other; return { ok: false, reason: 'other', error: e };
    } finally {
      busy = false; if (btn){ btn.disabled = false; btn.textContent = 'Sign in'; }   /* English: lang.js translates it again */
    }
  }

  /* ---------- a device whose clock is off ----------
     The sign-in library decides when a token expires with the server's expiry time and this device's clock.
     A tablet whose clock (or time zone) is an hour or more ahead sees every new token as already expired,
     renews it on every request and is signed out within seconds when the server refuses one more renewal;
     one that is behind keeps an expired token and every request fails. So a new token's expiry is stored in
     this device's own time, and the page says the clock is off (times on receipts and offline orders
     come from it too). */
  var SKEW = 'hg-clock-skew', mem = {};
  var ls = (function () { try { var k = '__hg_ls'; localStorage.setItem(k, '1'); localStorage.removeItem(k); return localStorage; } catch (e) { return null; } })();
  /* when this device's storage refuses a write (full), the value lives in memory and wins over the stale copy */
  function rawGet(k) {
    if (Object.prototype.hasOwnProperty.call(mem, k)) return mem[k];
    if (ls) { try { return ls.getItem(k); } catch (e) {} }
    return null;
  }
  function rawSet(k, v) {
    if (ls) { try { ls.setItem(k, v); delete mem[k]; return; } catch (e) { try { ls.removeItem(k); } catch (e2) {} } }
    mem[k] = v;
  }
  function rawDel(k) { if (ls) { try { ls.removeItem(k); } catch (e) {} } delete mem[k]; }
  function claims(t) {
    try { var p = t.split('.')[1].replace(/-/g, '+').replace(/_/g, '/'); while (p.length % 4) p += '='; return JSON.parse(atob(p)); } catch (e) { return null; }
  }
  /* a clock that was ahead and has been set right since (as the notice asks): the stored expiry is hours late, so the
     library would keep a token the server already refuses. It renews now, and the new token measures the clock again.
     (Device time going back before the moment the clock was measured can only mean the clock was set back.) */
  function recheck() {
    var v = null; try { v = JSON.parse(localStorage.getItem(SKEW) || 'null'); } catch (e) {}
    if (!v || v.s <= 60 || Date.now() > v.at - 60000) return;
    try { localStorage.removeItem(SKEW); } catch (e) {}
    var keys = Object.keys(mem);
    if (ls) { try { for (var i = 0; i < ls.length; i++) keys.push(ls.key(i)); } catch (e) {} }
    keys.forEach(function (k) {
      if (!/-auth-token$/.test(k)) return;
      try {
        var s = JSON.parse(rawGet(k) || 'null');
        if (s && s.expires_at) { s.expires_at = Math.floor(Date.now() / 1000) - 1; rawSet(k, JSON.stringify(s)); }
      } catch (e) {}
    });
    clockNote();
  }
  var storage = {
    /* while the system refuses or does not answer (also while the person signs out then), the stored sign-in is handed to
       the library as still valid for a while: it asks for no renewal it cannot get. With the system answering, a sign-out
       lets the library renew an expired token first, so the system ends the sign-in with a valid one. The stored copy
       keeps its real expiry, and «the same token saved again» below never writes this one back. */
    getItem: function (k) { recheck(); var v = rawGet(k); return v && /-auth-token$/.test(k) && ((outgoing && !health().ok) || holding()) ? heldCopy(v) : v; },
    removeItem: rawDel,
    setItem: function (k, v) {
      try {
        var s = JSON.parse(v);
        if (s && typeof s === 'object' && s.access_token && s.expires_at && s.expires_in) {
          var old = null; try { old = JSON.parse(rawGet(k) || 'null'); } catch (e) {}
          var c = claims(s.access_token), now = Math.floor(Date.now() / 1000);
          if (old && old.access_token === s.access_token && old.expires_at) s.expires_at = old.expires_at;   /* the same token saved again */
          else if (c && c.iat && c.exp && Math.abs(s.expires_in - (c.exp - c.iat)) <= 2) {                 /* a token just issued */
            var skew = now - c.iat;
            noteSkew(skew);
            if (Math.abs(skew) > 60) s.expires_at = c.exp + skew;
          }
          v = JSON.stringify(s);
        }
      } catch (e) {}
      rawSet(k, v);
    }
  };
  function noteSkew(s) {
    try { localStorage.setItem(SKEW, JSON.stringify({ s: s, at: Date.now() })); } catch (e) {}
    clockNote();
  }
  function dur(sec) {
    sec = Math.abs(sec); var h = Math.floor(sec / 3600), m = Math.round((sec % 3600) / 60);
    if (m === 60) { h++; m = 0; }
    return h ? h + ' h' + (m ? ' ' + m + ' min' : '') : m + ' min';
  }
  var HIDE = 'hg-clock-hide', noteTimer = null;
  function clockNote() {
    var v = null; try { v = JSON.parse(localStorage.getItem(SKEW) || 'null'); } catch (e) {}
    var el = document.getElementById('hglClock');
    if (!v || Math.abs(v.s) <= 120 || Date.now() - v.at > 86400000) { if (el) el.remove(); return; }
    var h = null; try { h = JSON.parse(localStorage.getItem(HIDE) || 'null'); } catch (e) {}
    if (h && h.m === Math.round(v.s / 600) && Date.now() - h.at < 86400000) { if (el) el.remove(); return; }
    if (!document.body) return;
    if (!el) {
      css();
      el = document.createElement('div'); el.id = 'hglClock'; el.className = 'hgl-clock'; el.setAttribute('role', 'status');
      var t = document.createElement('span'); var x = document.createElement('button'); x.type = 'button'; x.textContent = '×';
      x.setAttribute('aria-label', 'Close');
      x.addEventListener('click', function () {
        el.remove();
        try { localStorage.setItem(HIDE, JSON.stringify({ m: Math.round(v.s / 600), at: Date.now() })); } catch (e) {}
      });
      el.appendChild(t); el.appendChild(x); document.body.appendChild(el);
    }
    clearTimeout(noteTimer);
    noteTimer = setTimeout(function () { var e = document.getElementById('hglClock'); if (e) e.remove(); }, 30000);
    el.firstChild.textContent = 'The clock of this device is off by ' + dur(v.s) + ' · Set the date and time to automatic in the device settings.';
  }

  /* a session that ends by itself: the sign-in box says why, so it can be fixed */
  function noteEnded(why) {
    setTimeout(function () {
      var f = document.getElementById('loginForm'), err = document.getElementById('loginErr');
      if (!f || !err || !f.offsetParent) return;
      err.classList.remove('ok');
      err.textContent = 'The session ended because it could not be renewed. Sign in again.';
      var d = document.createElement('small'); d.setAttribute('data-no-translate', '');
      d.style.cssText = 'display:block;opacity:.7;margin-top:.3rem'; d.textContent = '(' + why + ')';
      err.appendChild(d);
    }, 800);
  }

  var expiredOnce = {};
  function apikey(input, init) {
    try { return new Headers((init && init.headers) || (input && input.headers) || {}).get('apikey') || ''; } catch (e) { return ''; }
  }
  function bearer(input, init) {
    try {
      var h = new Headers((init && init.headers) || (input && input.headers) || {});
      return (h.get('Authorization') || '').replace(/^Bearer\s+/i, '');
    } catch (e) { return ''; }
  }
  /* the token the database refused as expired is renewed on the next request (once: a token the server refuses for
     another reason, or again, does not start a loop of renewals) */
  function expireStored(url, used) {
    try {
      var key = 'sb-' + new URL(url).hostname.split('.')[0] + '-auth-token';   /* the library's storage key */
      var s = JSON.parse(rawGet(key) || 'null');
      if (s && s.expires_at && s.access_token && s.access_token === used && !expiredOnce[used]) {
        expiredOnce[used] = 1;
        s.expires_at = Math.floor(Date.now() / 1000) - 1; rawSet(key, JSON.stringify(s));
      }
    } catch (e) {}
  }

  /* ---------- the system refusing or not answering (version 1, «La Caja sigue vendiendo», D-071) ----------
     From 24 to 29 November 2026 Supabase answered 402 to every request of the café. supabase-js 2.49.1 (auth-js 2.68.0)
     takes a token renewal that gets any answer but 502/503/504 as final and deletes the device's sign-in, so every till
     was signed out and could not sell. Here:
     - a renewal the sign-in service does not explicitly refuse (402, 429, 5xx, an answer that is not its own, no answer
       within 15 s, no network) reaches the library as a network failure: the sign-in is kept and renewed later. Only
       «this sign-in is no longer valid» (REVOKED) from the sign-in service ends it;
     - while the system refuses or does not answer, the device remembers it (hg-svc: which kind and since when, never a
       secret) and the library gets the stored sign-in as still valid (storage.getItem), so it does not ask for a renewal
       at every request; the first answer of the system ends that, and an expired sign-in is then renewed;
     - when only the sign-in service refuses (the database answers 401 «JWT expired» to the held token), the system is
       still «not answering» for the pages; a light question to the sign-in service (/auth/v1/health, at once and then
       every 30 s) says when it answers again, and only then is the library let to renew;
     - every request to the database waits at most 30 s, to the sign-in service 15 s;
     - a sign-out the system refuses (402, 429, 5xx) or does not answer within 15 s is completed on this device, on every
       page (their «Cerrar sesión» and the owner's 30-minute idle sign-out); with no connection at all the library keeps
       the sign-in, as before (D-053), except through HG_LOGIN.signOut («Cerrar sesión» of the POS, kitchen and time
       clock), which always ends it here (then it is only forgotten here, quickly when the system is known down).
     The pages say it with HG_LOGIN.health() and the 'hg-health' event, and open from HG_LOGIN.held(). */
  var SVC = 'hg-svc', HOLD_MS = 18 * 3600000, REST_MS = 30000, AUTH_MS = 15000, PROBE_MS = 30000;
  var REVOKED = /^(refresh_token_not_found|refresh_token_already_used|session_not_found|session_expired|user_not_found|user_banned)$/;
  var outgoing = 0, here = null, svcMem = null;   /* here: what this page saw itself (null until the first answer) */
  function svcGet() {
    var v = svcMem;
    if (ls) { try { v = JSON.parse(ls.getItem(SVC) || 'null'); } catch (e) {} }
    return v && v.kind && typeof v.at === 'number' ? v : null;
  }
  function svcPut(v) {
    svcMem = v;
    if (ls) { try { if (v) ls.setItem(SVC, JSON.stringify(v)); else ls.removeItem(SVC); } catch (e) {} }
  }
  /* the stored sign-in is held while this device is offline, or the system refused or did not answer (on any page of
     this device) within the last 18 hours and has not answered since */
  function holding() {
    if (navigator.onLine === false) return true;
    var v = svcGet();
    return !!v && Math.abs(Date.now() - v.at) < HOLD_MS;
  }
  function heldCopy(v) {
    try {
      var s = JSON.parse(v);
      if (s && s.access_token && s.expires_at && s.expires_at * 1000 - Date.now() < 150000) {
        s.expires_at = Math.floor(Date.now() / 1000) + 600;
        return JSON.stringify(s);
      }
    } catch (e) {}
    return v;
  }
  /* what this page saw itself: the system is taken as answering until this page has seen it refuse or stay silent
     (a mark left by another page holds the sign-in, it never puts a notice on screen by itself) */
  function health() {
    if (navigator.onLine === false) return { ok: false, kind: 'offline', since: (here && here.since) || Date.now() };
    if (here && !here.ok) return { ok: false, kind: here.kind, code: here.code, since: here.since };
    return { ok: true, seen: !!here };
  }
  function emit() {
    try { window.dispatchEvent(new CustomEvent('hg-health', { detail: health() })); } catch (e) {}
  }
  /* a refusal (402, 429, 5xx) or 30 s of silence says it at once; one reply merely lost on the way (a weak connection)
     changes nothing, the second in a row does */
  var strikes = 0;
  /* renew: this failure was a renewal of the sign-in (kept as v.renew until one succeeds) */
  function down(kind, code, renew) {
    strikes++;
    if (strikes < 2 && kind === 'network' && !renew && !(here && !here.ok)) return;
    var was = here, v = svcGet(), now = Date.now();
    here = { kind: kind, code: code || null, since: was && !was.ok ? was.since : now };
    svcPut({ kind: kind, code: code || null, since: v ? v.since : now, at: now,
             renew: renew ? now : (v && v.renew) || 0, probe: (v && v.probe) || 0 });
    if (!was || was.ok || was.kind !== kind) emit();
  }
  /* a renewal of the sign-in was refused and none has worked since (also after a reload) */
  function renewRefused() { var v = svcGet(); return !!(v && v.renew); }
  function up() {
    var was = here;
    strikes = 0;
    here = { ok: true };
    if (svcGet()) svcPut(null);
    if (!was || !was.ok) emit();
  }
  addEventListener('online', emit);
  addEventListener('offline', emit);
  /* 402 the system refuses everyone (quota), 429 too many requests, 5xx a gateway or the database not answering */
  function kindOf(status) {
    return status === 402 ? 'refused' : status === 429 ? 'limited' : (status >= 502 && status <= 504) || status >= 520 ? 'server' : '';
  }
  /* the sign-in service's own «this sign-in is no longer valid» (its JSON, a 4xx), or '' */
  function revoked(res) {
    if (!(res.status >= 400 && res.status <= 404) || res.status === 402) return Promise.resolve('');
    return res.clone().json().then(function (b) {
      if (!b || typeof b !== 'object') return '';
      var c = String((typeof b.code === 'string' && b.code) || b.error_code || '');
      if (REVOKED.test(c)) return c;
      if (b.error === 'invalid_grant' && /refresh token|session/i.test(String(b.error_description || b.msg || b.message || ''))) return 'invalid_grant';
      return '';
    }, function () { return ''; });
  }
  /* a request that gets no answer in ms is given up (the caller's own cancel still works) */
  function timed(fn, input, init, ms) {
    if (typeof AbortController !== 'function') return fn(input, init);
    var ctl = new AbortController(), mine = false, sig = init && init.signal;
    if (sig) { if (sig.aborted) ctl.abort(); else sig.addEventListener('abort', function () { ctl.abort(); }); }
    var t = setTimeout(function () { mine = true; ctl.abort(); }, ms), p;
    try { p = fn(input, Object.assign({}, init || {}, { signal: ctl.signal })); } catch (e) { clearTimeout(t); return Promise.reject(e); }
    return Promise.resolve(p).then(function (r) { clearTimeout(t); return r; }, function (e) {
      clearTimeout(t);
      if (mine) { var x = new TypeError('No answer from the system in ' + Math.round(ms / 1000) + ' s (timeout)'); x.hgTimeout = true; throw x; }
      throw e;
    });
  }

  /* createClient(URL, KEY, HG_LOGIN.options(other options)) */
  function options(base) {
    var o = Object.assign({}, base || {});
    o.auth = Object.assign({ storage: storage }, o.auth || {});
    var g = Object.assign({}, o.global || {});
    var inner = g.fetch || function (a, b) { return window.fetch(a, b); };
    g.fetch = function (input, init) {
      var url = typeof input === 'string' ? input : (input && input.url) || '';
      var rest = /\/rest\/v1\//.test(url), auth = /\/auth\/v1\//.test(url);
      if (!rest && !auth) return inner(input, init);                       /* Storage and others: as before */
      var used = bearer(input, init), own = init && init.signal, key = apikey(input, init);
      var renew = /\/auth\/v1\/token\?grant_type=refresh_token/.test(url), out = /\/auth\/v1\/logout(\?|$)/.test(url);
      var anon = !!used && used === key;                                   /* no sign-in on this request: it proves nothing about it */
      /* the library tries a failed renewal again for 25 s: within 15 s of a refusal it goes nowhere, the sign-in is kept */
      if (renew && here && !here.ok && Date.now() - ((svcGet() || {}).at || 0) < 15000) {
        return Promise.reject(new TypeError('The system is not answering: the sign-in is kept and renewed later'));
      }
      var p = timed(inner, input, init, auth ? AUTH_MS : REST_MS).then(function (res) {
        if (!(renew && !res.ok)) {
          var k = kindOf(res.status);
          if (k) down(k, res.status);
          else if (renewRefused() && rest && res.status === 401) {
            /* the database answers, but the sign-in it gets could not be renewed: still «not answering» for the pages
               (never «sign out»); the sign-in service is asked whether it answers again */
            var v = svcGet(); down(v.kind || 'refused', v.code || 401); probe(url, key);
          }
          else if (!(anon && renewRefused())) up();
        }
        return res;
      }, function (e) {
        if (!(own && own.aborted)) down(navigator.onLine === false ? 'offline' : e && e.hgTimeout ? 'timeout' : 'network', null, renew);
        throw e;
      });
      /* the database says the token expired (the clock was changed since it was stored): renew it on the next request */
      if (rest) {
        p.then(function (res) {
          if (res.status !== 401) return;
          res.clone().json().then(function (b) {
            if (b && /jwt expired/i.test(b.message || '')) expireStored(url, used);
          }, function () {});
        }, function () {});
      }
      /* a renewal: only the sign-in service's explicit «no longer valid» reaches the library as a refusal (and the
         sign-in ends, saying why); anything else is a network failure to it, so the sign-in stays on this device */
      if (renew) {
        p = p.then(function (res) {
          if (res.ok) return res;
          return revoked(res).then(function (why) {
            if (why) { up(); noteEnded(why + ' · ' + res.status); return res; }
            down(kindOf(res.status) || 'refused', res.status, true);
            throw new TypeError('The sign-in could not be renewed now (' + res.status + '): this device keeps it');
          });
        });
      }
      /* a sign-out the system refuses or does not answer (any page: «Cerrar sesión», the idle sign-out) still ends the
         sign-in on this device; with no connection at all only HG_LOGIN.signOut ends it (D-053: the others keep it) */
      if (out) {
        p = p.then(function (res) { return kindOf(res.status) ? new Response(null, { status: 204 }) : res; },
                   function (e) { if (outgoing || (e && e.hgTimeout)) return new Response(null, { status: 204 }); throw e; });
      }
      return p;
    };
    /* is the sign-in service answering again? A light question (never a renewal: the library's own retries of a refused
       renewal hold every request for about 25 s). Any answer of its own (not 402, 429 or 5xx) lets the library renew. */
    var probing = false;
    function probe(url, key) {
      var v = svcGet();
      if (probing || !v || !key || Date.now() - (v.probe || 0) < PROBE_MS) return;
      probing = true; v.probe = Date.now(); svcPut(v);
      var base = url.slice(0, url.search(/\/(rest|auth)\/v1\//));
      timed(inner, base + '/auth/v1/health', { method: 'GET', headers: { apikey: key } }, AUTH_MS).then(function (r) {
        if (!kindOf(r.status) && renewRefused()) svcPut(null);          /* the hold ends: the next request renews */
      }, function () {}).then(function () { probing = false; });
    }
    o.global = g;
    return o;
  }

  /* the library's storage key for this page's database */
  function storeKey() {
    try { return 'sb-' + new URL(window.HG_CONFIG.url).hostname.split('.')[0] + '-auth-token'; } catch (e) { return ''; }
  }
  /* the sign-in this device holds (even expired), or null: a page opens from it before, or without, the system */
  function held() {
    var k = storeKey(); if (!k) return null;
    try { var s = JSON.parse(rawGet(k) || 'null'); return s && s.access_token && s.refresh_token ? s : null; } catch (e) { return null; }
  }
  /* the sign-in as the library has it; when the library could not renew it but did not drop it, the one this device holds */
  async function session(db) {
    try {
      var r = await db.auth.getSession();
      if (r && r.data && r.data.session) return r.data.session;
      return r && r.error ? held() : null;
    } catch (e) { return held(); }
  }
  /* the library's sign-out, given up after max ms, or 2.5 s after this page knows the system does not answer */
  function bounded(p, max) {
    return new Promise(function (ok) {
      var t0 = Date.now(), seen = 0, iv = setInterval(function () {
        var now = Date.now();
        if (!health().ok && !seen) seen = now;
        if ((seen && now - seen > 2500) || now - t0 > max) { clearInterval(iv); ok({ error: { message: 'timeout' } }); }
      }, 250);
      Promise.resolve(p).then(function (r) { clearInterval(iv); ok(r); }, function (e) { clearInterval(iv); ok({ error: e }); });
    });
  }
  /* «Cerrar sesión»: always ends the sign-in on this device. The system is told when it answers; when it does not, the
     sign-in is only forgotten here (no renewal is asked for just to sign out), within about 3 s when the system is known
     down. Returns false when the page restarts. */
  async function signOut(db, scope) {
    outgoing++;
    try {
      var r = await bounded(db.auth.signOut({ scope: scope || 'local' }), 20000);
      if (r && r.error && held() && health().ok) await bounded(db.auth.signOut({ scope: scope || 'local' }), 8000);
    } catch (e) {} finally { outgoing--; }
    if (held()) { rawDel(storeKey()); location.reload(); return false; }
    return true;
  }

  function setup() {
    var em = document.getElementById('em');
    if (em && document.getElementById('loginForm')) { plain(em); em.setAttribute('inputmode', 'email'); }
    if (document.getElementById('loginForm')) addShow(document.getElementById('pw'));
    var le = document.getElementById('loginErr'); if (le) le.setAttribute('role', 'alert');
    recheck(); clockNote();
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', setup); else setup();
  window.HG_LOGIN = { signIn: signIn, addShow: addShow, why: why, options: options, storage: storage,
                      health: health, held: held, holding: holding, session: session, signOut: signOut };
})();

/* ---------- version 5, «Menos consultas en cajas y cocina» (docs/ACTIVACION-CONSULTAS.md) ----------
   The till and the kitchen screen look at the orders with one call that answers «igual» (a few bytes) when nothing
   changed since their last look (migration 0045). Here: how often they look. In a page of its own script it would not
   be kept for the offline start (sw.js keeps only these scripts), so it lives in this one, which both pages load.
     * as before, every 5 s (till) and every 4 s (kitchen), start to start, whenever the last look was NOT answered by
       that call: before its first answer, without migration 0045 or after its reversal, while it fails or is left alone,
       with no answer from the system, offline. Only the call's answers slow a screen down, so the reversal of 0045 alone
       brings back the rhythm of before on the pages already open, from their next look;
     * on screen while the café is open, as the call says (the café's published hours or the owner's room-ordering
       window, on the server's clock, half an hour each side): as before;
     * the tab hidden (another app or tab in front): every 30 s, and at once when it is shown again;
     * closed, after 10 minutes with nothing new and nothing done on this device: every 60 s, never past the moment the
       call said it opens;
     * the setting consultas_quieto «on» (off by default, E-50), after 10 quiet minutes: every 15 s;
     * anything done on this device (a sale, «Listo», a tap or a key) or anything new seen brings it back to its rhythm,
       looking at once when it had slowed down. A sign-in renewed by itself, or the system answering again, is a look,
       not something done on this device.
   HG_CONSULTAS.ritmo(mirar, ms)   looks with mirar() on that rhythm, the first time after ms (the page has just looked)
     .reinicio()     the page has just looked by itself: the next look counts from now
     .propia()       something done on this device (the page looks by itself): back to the rhythm
     .cambio()       the last look brought something new
     .respuesta(d)   this look's answer from the call ({quieto, abierto, abre_en}), or null: this look got none
     .estado()       {espera, servidor, abierto, calma, quieto} (spec 460)
   HG_CONSULTAS.perdida(r)   the call got no answer from the system (no connection, a timeout, 401, 402, 408, 429, a
     gateway 502-504 or 520 and up): the page does what it does today when its own read gets no answer, without asking
     again. Any other error (the function missing after a reversal, a refusal, a failure of its own) is not «no answer»:
     the page reads as before in the same look, and leaves the function alone for 10 minutes. */
window.HG_CONSULTAS = (function () {
  'use strict';
  var OCULTA = 30000, FUERA = 60000, QUIETO = 15000, CALMA_MIN = 10;
  function prueba() { return window.HG_CONSULTAS_PRUEBA || {}; }   /* tests only: other quiet minutes */
  function perdida(r) {
    var s = r && r.status;
    return !!(r && r.error) && (!s || s === 401 || s === 402 || s === 408 || s === 429 || (s >= 502 && s <= 504) || s >= 520);
  }
  function ritmo(mirar, normal) {
    var timer = null, ultimo = Date.now(), espera = normal;
    var serv = null;   /* the call's answer to the last look: {quieto, abierto, abre (ms after at), at}; null: none */
    function calma(now) { var m = prueba().calmaMin; return now - ultimo >= (m != null ? m : CALMA_MIN) * 60000; }
    function siguiente() {
      if (!serv) return normal;   /* the last look was not the call's answer: as before */
      var now = Date.now();
      if (document.visibilityState === 'hidden') return Math.max(normal, OCULTA);
      if (!serv.abierto && calma(now)) return Math.max(normal, serv.abre == null ? FUERA : Math.min(FUERA, serv.at + serv.abre - now));
      if (serv.quieto && calma(now)) return Math.max(normal, QUIETO);
      return normal;
    }
    function plan(ms) { clearTimeout(timer); espera = ms; timer = setTimeout(tick, ms); }
    function tick() { plan(siguiente()); try { mirar(); } catch (e) {} }
    function despierta() { if (espera > normal) tick(); }   /* it had slowed down: look at once */
    document.addEventListener('visibilitychange', function () { if (document.visibilityState !== 'hidden') despierta(); });
    ['pointerdown', 'keydown'].forEach(function (ev) {
      addEventListener(ev, function () { ultimo = Date.now(); despierta(); }, true);
    });
    plan(normal);
    return {
      reinicio: function () { plan(siguiente()); },
      propia: function () { ultimo = Date.now(); if (espera > normal) plan(normal); },
      cambio: function () { ultimo = Date.now(); if (espera > normal) plan(normal); },
      respuesta: function (d) {
        serv = d ? { quieto: d.quieto === true, abierto: d.abierto !== false, abre: typeof d.abre_en === 'number' ? d.abre_en * 1000 : null, at: Date.now() } : null;
        var s = siguiente(); if (s < espera) plan(s);   /* faster now (no answer, open again, the setting off): from now */
      },
      estado: function () {
        var now = Date.now();
        return { espera: espera, servidor: !!serv, abierto: serv ? serv.abierto : null, calma: calma(now), quieto: !!(serv && serv.quieto) };
      }
    };
  }
  return { ritmo: ritmo, perdida: perdida };
})();
