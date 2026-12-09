/* Canopy OS browser tests · runner.
   node tests/e2e/run.js [filter]
   Builds a throw-away database, starts PostgREST + the local Supabase stand-in, and runs every spec in
   tests/e2e/specs/ against the REAL pages in website/ (each spec gets a fresh copy of the database). */
'use strict';
const { spawnSync, spawn } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');
const ROOT = path.resolve(__dirname, '../..');

function pgEnv() {
  if (!process.env.PGHOST) {
    const r = spawnSync('bash', ['-c', 'source "' + ROOT + '/tests/pg.sh" && env | grep ^PG'], { encoding: 'utf8' });
    r.stdout.split('\n').forEach((l) => { const i = l.indexOf('='); if (i > 0) process.env[l.slice(0, i)] = l.slice(i + 1); });
  }
}
function psql(args) {
  const r = spawnSync('psql', ['-X', '-q', '-v', 'ON_ERROR_STOP=1'].concat(args), { encoding: 'utf8' });
  if (r.status !== 0) throw new Error(r.stderr);
  return r.stdout;
}
function postgrestBin() {
  const cands = [process.env.POSTGREST_BIN, path.join(__dirname, '.bin/postgrest')].filter(Boolean);
  for (const c of cands) if (fs.existsSync(c)) return c;
  // CI: fetch the pinned release (static Linux binary)
  fs.mkdirSync(path.join(__dirname, '.bin'), { recursive: true });
  const url = 'https://github.com/PostgREST/postgrest/releases/download/v12.2.3/postgrest-v12.2.3-linux-static-x64.tar.xz';
  const r = spawnSync('bash', ['-c', 'curl -fsSL "' + url + '" | tar -xJ -C "' + path.join(__dirname, '.bin') + '"'], { stdio: 'inherit' });
  if (r.status !== 0 || !fs.existsSync(path.join(__dirname, '.bin/postgrest'))) throw new Error('PostgREST binary not found (set POSTGREST_BIN)');
  return path.join(__dirname, '.bin/postgrest');
}
function playwright() {
  try { return require('playwright'); } catch (e) { return require('/opt/node22/lib/node_modules/playwright'); }
}

const children = new Set();
process.on('exit', () => { for (const c of children) { try { c.kill('SIGKILL'); } catch (e) {} } });
['SIGINT', 'SIGTERM'].forEach((sig) => process.on(sig, () => process.exit(130)));

async function startPostgrest(bin, db, port) {
  // a PostgREST left over from an interrupted run would answer with an old schema: refuse to test against it
  try { await fetch('http://127.0.0.1:' + port + '/'); throw new Error('port ' + port + ' is already in use (a leftover PostgREST?)'); }
  catch (e) { if (/already in use/.test(e.message)) throw e; }
  const conf = path.join(os.tmpdir(), 'canopy-postgrest-' + port + '.conf');
  const host = process.env.PGHOST || '127.0.0.1', pgport = process.env.PGPORT || '5432';
  fs.writeFileSync(conf, [
    `db-uri = "postgres://authenticator:authenticator@${host}:${pgport}/${db}"`,
    'db-schemas = "public"', 'db-anon-role = "anon"', 'db-pool = 4', 'db-max-rows = 1000',   // Supabase answers at most 1000 rows
    `jwt-secret = "${require('./gateway').SECRET}"`, 'server-port = ' + port, 'server-host = "127.0.0.1"', 'log-level = "error"'
  ].join('\n'));
  const p = spawn(bin, [conf], { stdio: ['ignore', 'ignore', 'pipe'] });
  children.add(p); p.on('exit', () => children.delete(p));
  let err = ''; p.stderr.on('data', (d) => { err += d; });
  for (let i = 0; i < 100; i++) {
    try { const r = await fetch('http://127.0.0.1:' + port + '/'); if (r.status < 500) return p; } catch (e) {}
    await new Promise((r) => setTimeout(r, 100));
  }
  p.kill(); throw new Error('PostgREST did not start: ' + err);
}

(async () => {
  pgEnv();
  const filter = process.argv[2] || '';
  const SUFFIX = process.env.E2E_SUFFIX || '';
  // E2E_TEMPLATE_DB: copy each test's database from an existing one (the rehearsal's migrated copy) instead of a fresh build
  const TPL = process.env.E2E_TEMPLATE_DB || 'canopy_e2e_tpl' + SUFFIX, DB = 'canopy_e2e' + SUFFIX;
  // E2E_SITE_ROOT / E2E_SPECS_DIR: other pages (the ones live on the café's site) and their own specs
  const SITE_ROOT = process.env.E2E_SITE_ROOT || path.join(ROOT, 'website');
  const SPEC_DIR = process.env.E2E_SPECS_DIR || path.join(__dirname, 'specs');
  const SITE_PORT = Number(process.env.E2E_SITE_PORT || 8090), PGRST_PORT = Number(process.env.E2E_PGRST_PORT || 3013);
  process.env.CANOPY_E2E_DB = DB;
  if (!process.env.E2E_TEMPLATE_DB) {
    const b = spawnSync('bash', [path.join(ROOT, 'tests/build-db.sh'), TPL], { encoding: 'utf8' });
    if (b.status !== 0) { console.error(b.stdout, b.stderr); process.exit(1); }
  }
  const bin = postgrestBin();
  const gw = require('./gateway');
  const state = { offline: false, release: null, fault: null, faulted: [], delay: 0, log: [] };
  const server = await gw.start({ siteRoot: SITE_ROOT, sitePort: SITE_PORT, postgrestPort: PGRST_PORT, offline: () => state.offline, release: () => state.release,
                                  fault: () => state.fault, faultSeen: (r) => state.faulted.push(r),
                                  /* version 5: a delay on every request to the stand-in, and the log of what reached it */
                                  delay: () => state.delay, log: (e) => { if (state.log.length < 200000) state.log.push(e); } });
  const { chromium } = playwright();
  const browser = await chromium.launch(process.env.PW_CHROMIUM ? { executablePath: process.env.PW_CHROMIUM } : {});

  const specs = fs.readdirSync(SPEC_DIR).filter((f) => f.endsWith('.spec.js') && f.includes(filter)).sort();
  let pass = 0, fail = 0; const failed = [];
  for (const f of specs) {
    const spec = require(path.join(SPEC_DIR, f));
    const tests = spec.tests || [{ name: f, run: spec.run }];
    for (const t of tests) {
      psql(['-d', 'postgres', '-c', `drop database if exists "${DB}" with (force)`, '-c', `create database "${DB}" template "${TPL}"`]);
      const pgrst = await startPostgrest(bin, DB, PGRST_PORT);
      state.offline = false; state.release = null; state.fault = null; state.faulted = []; state.delay = 0; state.log = []; gw.dropHung();
      const t0 = Date.now();
      try {
        await t.run({ browser, setOffline: (v) => { state.offline = !!v; }, setRelease: (r) => { state.release = r || null; },
                      /* the stand-in refuses or stays silent like Supabase (gateway.js); faulted() lists what it refused */
                      setFault: (f) => { state.fault = f || null; if (!f || !f.hang) gw.dropHung(); }, faulted: () => state.faulted.slice(),
                      /* version 5: every request held ms before it is handled; requests() = what reached the stand-in so far */
                      setDelay: (ms) => { state.delay = Number(ms) || 0; }, requests: () => state.log.slice() });
        pass++; console.log(`  ok    ${f} › ${t.name} (${((Date.now() - t0) / 1000).toFixed(1)}s)`);
      } catch (e) {
        fail++; failed.push(`${f} › ${t.name}`);
        // 12 lines: a click that times out says why ("element is not visible", "... intercepts pointer events") on its 7th to 10th;
        // then the frames inside the spec, which a long Playwright log pushes past the 12th line (Tests #157 could not say which click)
        const lines = String(e && e.stack || e).split('\n');
        console.log(`  FAIL  ${f} › ${t.name}\n        ${lines.slice(0, 12).concat(lines.slice(12).filter((l) => /specs\//.test(l))).join('\n        ')}`);
      } finally {
        pgrst.kill();
        await new Promise((r) => { if (pgrst.exitCode !== null) r(); else pgrst.once('exit', r); });
        for (const c of browser.contexts()) await c.close().catch(() => {});
      }
    }
  }
  await browser.close(); server.close();
  psql(['-d', 'postgres', '-c', `drop database if exists "${DB}" with (force)`].concat(process.env.E2E_TEMPLATE_DB ? [] : ['-c', `drop database if exists "${TPL}" with (force)`]));
  console.log(`Browser tests: ${pass} passed, ${fail} failed${fail ? ' (' + failed.join('; ') + ')' : ''}`);
  process.exit(fail ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
