/* Canopy OS browser tests · local stand-in for GitHub Pages + Supabase (no dependencies).
   - http://127.0.0.1:8090  serves website/ like GitHub Pages (pretty URLs: /pos -> pos.html)
   - http://127.0.0.1:<site port + 1000> answers like Supabase:
       /rest/v1/*  -> PostgREST on the throw-away test database
       /auth/v1/*  -> sign-in for the test logins (cafe@ / owner@ / contador@test.local, password "test"),
                      sessions signed with the TEST secret only
       /storage/v1/* -> empty answers
   config.js maps 127.0.0.1 to the "local" environment, so the pages talk to this and never to Supabase.
   A test can make it refuse like Supabase did from 24 to 29 November 2026 (version 1, D-071): opts.fault() returns
   {status, body, type, only} (a readable refusal, e.g. 402 with its CORS headers: the preflight still answers) or
   {hang: true, only} (the request never gets an answer); only = 'auth' | 'rest' | 'refresh' | undefined (everything).
   Also: {preflight: <status>} refuses the CORS preflight too (no CORS headers: an unreadable refusal, seen by a page that
   is not routed); {lost: true, match: /regex/, method} lets a database request reach PostgREST (it is committed) and
   never delivers the answer (a reply lost on the way), other requests answering normally. */
'use strict';
const http = require('http');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const SECRET = 'canopy-local-test-secret-not-for-production-0123';
const USERS = {
  'cafe@test.local': 'c0000000-0000-4000-8000-000000000001',
  'owner@test.local': '0e000000-0000-4000-8000-000000000002',
  'contador@test.local': 'ac000000-0000-4000-8000-000000000003'
};
const b64u = (x) => Buffer.from(x).toString('base64url');
function sign(payload) {
  const h = b64u(JSON.stringify({ alg: 'HS256', typ: 'JWT' })), p = b64u(JSON.stringify(payload));
  return h + '.' + p + '.' + crypto.createHmac('sha256', SECRET).update(h + '.' + p).digest('base64url');
}
function decode(tok) {
  try {
    const [h, p, s] = String(tok).split('.');
    if (crypto.createHmac('sha256', SECRET).update(h + '.' + p).digest('base64url') !== s) return null;
    return JSON.parse(Buffer.from(p, 'base64url').toString());
  } catch (e) { return null; }
}
/* like Supabase: one session_id per sign-in, kept when the token is refreshed (migration 0033 binds unlocks to it) */
function session(uid, email, aal, sid) {
  const now = Math.floor(Date.now() / 1000), exp = now + 3600;
  sid = sid || crypto.randomUUID();
  const access = sign({ sub: uid, role: 'authenticated', aud: 'authenticated', aal: aal || 'aal1', email, iat: now, exp,
                        amr: [{ method: 'password', timestamp: now }], session_id: sid });
  const user = { id: uid, aud: 'authenticated', role: 'authenticated', email, app_metadata: { provider: 'email' },
                 user_metadata: {}, factors: [], created_at: '2026-01-01T00:00:00Z' };
  return { access_token: access, token_type: 'bearer', expires_in: 3600, expires_at: exp,
           refresh_token: b64u(JSON.stringify({ uid, email, aal: aal || 'aal1', sid, n: crypto.randomUUID() })), user };
}
function sessionFor(email, aal) { return session(USERS[email], email, aal); }

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, prefer, x-client-info, accept-profile, content-profile, x-hg-unlock, x-hg-operator, x-upsert, cache-control, range, x-supabase-api-version',
  'Access-Control-Allow-Methods': 'GET, POST, PATCH, PUT, DELETE, OPTIONS',
  'Access-Control-Expose-Headers': 'content-range, content-location, x-total-count'
};
function send(res, status, body, extra) {
  res.writeHead(status, Object.assign({ 'Content-Type': 'application/json' }, CORS, extra || {}));
  res.end(body === undefined ? '' : (typeof body === 'string' ? body : JSON.stringify(body)));
}
function readBody(req) {
  return new Promise((ok) => { const c = []; req.on('data', (d) => c.push(d)); req.on('end', () => ok(Buffer.concat(c))); });
}

const STORE = new Map();   // test Storage: "bucket/path" -> {body, type}
const HUNG = new Set();    // requests held without an answer (fault {hang: true})
function dropHung() { for (const r of HUNG) { try { r.socket.destroy(); } catch (e) {} } HUNG.clear(); }
function faultFor(f, u) {
  if (!f) return null;
  if (f.only === 'auth' && !u.pathname.startsWith('/auth/v1/')) return null;
  if (f.only === 'rest' && !u.pathname.startsWith('/rest/v1/')) return null;
  if (f.only === 'refresh' && !(u.pathname === '/auth/v1/token' && u.searchParams.get('grant_type') === 'refresh_token')) return null;
  return f;
}
function supabaseHandler(opts) {
  return async (req, res) => {
    const u = new URL(req.url, 'http://x');
    const pf = req.method === 'OPTIONS' && faultFor(opts.fault && opts.fault(), u);
    if (pf && pf.preflight) { res.writeHead(pf.preflight, { 'Content-Type': 'application/json' }); return res.end(JSON.stringify(pf.body || {})); }
    if (req.method === 'OPTIONS') return send(res, 204);
    if (opts.offline && opts.offline()) { req.socket.destroy(); return; }       // simulate "no internet"
    let f = faultFor(opts.fault && opts.fault(), u);
    if (f && f.lost && !(u.pathname.startsWith('/rest/v1/') && (!f.match || f.match.test(u.pathname)) && (!f.method || f.method === req.method))) f = null;
    if (f && opts.faultSeen) opts.faultSeen(req.method + ' ' + u.pathname + u.search);
    if (f && f.hang) { HUNG.add(res); res.on('close', () => HUNG.delete(res)); return; }   // never answers
    if (f && !f.lost) {
      res.writeHead(f.status, Object.assign({ 'Content-Type': f.type || 'application/json' }, CORS));
      return res.end(typeof f.body === 'string' ? f.body : JSON.stringify(f.body || {}));
    }
    const body = await readBody(req);
    if (f && f.lost) {   // the database does it; the answer never comes back
      const target = 'http://127.0.0.1:' + opts.postgrestPort + u.pathname.slice('/rest/v1'.length) + u.search;
      const headers = Object.assign({}, req.headers); delete headers.host; delete headers['content-length'];
      try { const r = await fetch(target, { method: req.method, headers, body: ['GET', 'HEAD'].includes(req.method) ? undefined : body }); await r.arrayBuffer(); } catch (e) {}
      HUNG.add(res); res.on('close', () => HUNG.delete(res)); return;
    }
    if (u.pathname.startsWith('/rest/v1/')) {
      const target = 'http://127.0.0.1:' + opts.postgrestPort + u.pathname.slice('/rest/v1'.length) + u.search;
      const headers = Object.assign({}, req.headers); delete headers.host; delete headers['content-length'];
      if (!headers.authorization || /^Bearer\s*$/.test(headers.authorization)) headers.authorization = 'Bearer ' + req.headers.apikey;
      try {
        const r = await fetch(target, { method: req.method, headers, body: ['GET', 'HEAD'].includes(req.method) ? undefined : body });
        const buf = Buffer.from(await r.arrayBuffer());
        const h = {}; r.headers.forEach((v, k) => { if (!['content-encoding', 'transfer-encoding', 'connection'].includes(k) && !k.startsWith('access-control-')) h[k] = v; });
        res.writeHead(r.status, Object.assign(h, CORS)); return res.end(buf);
      } catch (e) { return send(res, 503, { message: 'PostgREST unavailable: ' + e.message }); }
    }
    if (u.pathname === '/auth/v1/token') {
      let p = {}; try { p = JSON.parse(body.toString() || '{}'); } catch (e) {}
      const grant = u.searchParams.get('grant_type');
      if (grant === 'password') {
        if (!USERS[p.email] || p.password !== 'test') return send(res, 400, { error: 'invalid_grant', error_description: 'Invalid login credentials', code: 'invalid_credentials' });
        return send(res, 200, sessionFor(p.email));
      }
      if (grant === 'refresh_token') {
        try { const r = JSON.parse(Buffer.from(p.refresh_token, 'base64url').toString()); return send(res, 200, session(r.uid, r.email, r.aal, r.sid)); }
        catch (e) { return send(res, 400, { error: 'invalid_grant', code: 'refresh_token_not_found' }); }
      }
      return send(res, 400, { error: 'unsupported_grant_type' });
    }
    if (u.pathname === '/auth/v1/user') {
      const claims = decode((req.headers.authorization || '').replace(/^Bearer\s+/i, ''));
      if (!claims || !claims.sub) return send(res, 401, { message: 'invalid JWT', code: 'bad_jwt' });
      return send(res, 200, { id: claims.sub, aud: 'authenticated', role: 'authenticated', email: claims.email, factors: [],
                              app_metadata: { provider: 'email' }, user_metadata: {} });
    }
    if (u.pathname === '/auth/v1/logout') return send(res, 204);
    if (u.pathname.startsWith('/auth/v1/')) return send(res, 200, {});
    if (u.pathname.startsWith('/storage/v1/object/list')) return send(res, 200, []);
    // a minimal Storage: uploads kept in memory, signed links that serve them (no access rules here: the
    // storage.objects policies are tested in SQL)
    const sign = u.pathname.match(/^\/storage\/v1\/object\/sign\/([^/]+)\/(.+)$/);
    if (sign && req.method === 'POST') {
      const key = sign[1] + '/' + decodeURIComponent(sign[2]);
      if (!STORE.has(key)) return send(res, 400, { statusCode: '404', error: 'not_found', message: 'Object not found' });
      return send(res, 200, { signedURL: '/object/sign/' + sign[1] + '/' + sign[2] + '?token=test' });
    }
    if (sign && req.method === 'GET') {
      const o = STORE.get(sign[1] + '/' + decodeURIComponent(sign[2]));
      if (!o) return send(res, 404, { message: 'not found' });
      res.writeHead(200, Object.assign({ 'Content-Type': o.type }, CORS)); return res.end(o.body);
    }
    const up = u.pathname.match(/^\/storage\/v1\/object\/([^/]+)\/(.+)$/);
    if (up && req.method === 'POST') {
      const key = up[1] + '/' + decodeURIComponent(up[2]);
      if (STORE.has(key) && req.headers['x-upsert'] !== 'true') return send(res, 400, { statusCode: '409', error: 'Duplicate', message: 'The resource already exists' });
      let data = body, type = req.headers['content-type'] || 'application/octet-stream';
      const mb = /multipart\/form-data;\s*boundary=(.+)$/i.exec(type);
      if (mb) {   // supabase-js sends a File as form data: keep the file part
        const sep = Buffer.from('--' + mb[1]);
        for (let i = body.indexOf(sep); i > -1; ) {
          const next = body.indexOf(sep, i + sep.length);
          const part = body.slice(i + sep.length, next > -1 ? next : body.length);
          const he = part.indexOf('\r\n\r\n');
          const head = part.slice(0, he > -1 ? he : 0).toString();
          if (/filename=/i.test(head) || /name="?(file|"")/.test(head)) {
            data = part.slice(he + 4, part.length - 2);
            const ct = /content-type:\s*([^\r\n]+)/i.exec(head); type = ct ? ct[1] : 'application/octet-stream';
          }
          i = next;
        }
      }
      STORE.set(key, { body: data, type });
      return send(res, 200, { Key: key, Id: key });
    }
    if (u.pathname.startsWith('/storage/v1/')) return send(res, 404, { message: 'not found (test storage)' });
    return send(res, 404, { message: 'unknown path ' + u.pathname });
  };
}

const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'application/javascript', '.css': 'text/css', '.json': 'application/json',
                '.svg': 'image/svg+xml', '.png': 'image/png', '.jpg': 'image/jpeg', '.webp': 'image/webp', '.ico': 'image/x-icon',
                '.txt': 'text/plain', '.xml': 'application/xml', '.mp4': 'video/mp4', '.woff2': 'font/woff2' };
function staticHandler(root, opts) {
  return (req, res) => {
    const u = new URL(req.url, 'http://x');
    let p = decodeURIComponent(u.pathname);
    // a simulated release: pages are served as build `served`, the site says `published` is out
    // (a page asked for with ?v=<published> is the new one), like pages.yml stamps a real release
    const rel = opts && opts.release && opts.release();
    // a site slow to answer one file (rel.slow: {'/login.js': 6000})
    if (rel && rel.slow && rel.slow[p] && !req.hgSlowed) { req.hgSlowed = true; const h = staticHandler(root, opts); return setTimeout(() => h(req, res), rel.slow[p]); }
    // a site that never answers (rel.hang: the Wi-Fi connected, no internet behind it); setFault(null) lets the requests go
    if (rel && rel.hang) { if (opts.faultSeen) opts.faultSeen('SITE ' + p); HUNG.add(res); res.on('close', () => HUNG.delete(res)); return; }
    if (rel && p === '/version.json') return send(res, 200, JSON.stringify({ build: rel.published }), { 'Content-Type': 'application/json' });
    // a release whose site answers a file with another status (rel.status: {'/sw.js': 404}): a release without that
    // file, or a kill switch present (version 1's service worker); the worker's own requests see it too
    if (rel && rel.status && rel.status[p]) { res.writeHead(rel.status[p], { 'Content-Type': 'text/plain', 'Cache-Control': 'no-store' }); return res.end(rel.status[p] === 200 ? 'off' : ''); }
    if (p.endsWith('/')) p += 'index.html';
    let f = path.join(root, p);
    if (!f.startsWith(root)) { res.writeHead(403); return res.end(); }
    if (!fs.existsSync(f) && fs.existsSync(f + '.html')) f += '.html';
    if (!fs.existsSync(f) || fs.statSync(f).isDirectory()) { res.writeHead(404); return res.end('not found'); }
    res.writeHead(200, { 'Content-Type': TYPES[path.extname(f)] || 'application/octet-stream', 'Cache-Control': 'no-store' });
    // rel.tag: these scripts say which build the site served them as (window.__jsBuild[path]), to catch a mix of builds
    if (rel && rel.tag && rel.tag.indexOf(p) > -1 && f.endsWith('.js')) {
      return res.end(fs.readFileSync(f, 'utf8') + '\n;(window.__jsBuild = window.__jsBuild || {})[' + JSON.stringify(p) + '] = ' + JSON.stringify(rel.served) + ';\n');
    }
    if (rel && f.endsWith('.html')) {   // the build, and ?v=<build> on the site's own scripts, as pages.yml stamps them
      const b = u.searchParams.get('v') === rel.published ? rel.published : rel.served;
      return res.end(fs.readFileSync(f, 'utf8').replace(/__BUILD__/g, b).replace(/(<script src="[a-z0-9_-]+\.js)"/g, '$1?v=' + b + '"'));
    }
    fs.createReadStream(f).pipe(res);
  };
}

function start(opts) {
  const site = http.createServer(staticHandler(opts.siteRoot, opts));
  const api = http.createServer(supabaseHandler(opts));
  return Promise.all([
    new Promise((ok) => site.listen(opts.sitePort || 8090, '0.0.0.0', ok)),
    new Promise((ok) => api.listen((opts.sitePort || 8090) + 1000, '127.0.0.1', ok))
  ]).then(() => ({ close: () => { site.close(); api.close(); } }));
}

module.exports = { start, sessionFor, session, sign, decode, SECRET, USERS, STORE, dropHung };
