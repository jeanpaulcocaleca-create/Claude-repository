/* Canopy OS · the outage watch (ops/vigia/vigia.gs), under node with stand-ins for Google Apps Script:
   UrlFetchApp (the answers), MailApp (the e-mails), PropertiesService (settings and state), LockService, ScriptApp (the
   trigger) and the clock. Part A: the pure functions (settings, classification, decision, quota). Part B: the script
   as Google runs it, every 5 minutes over simulated days: no storm, once per episode, back, weekly, the drill, the quota.
   node tests/ops/test-vigia.js   (no network, no Google account) */
'use strict';
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const SRC = fs.readFileSync(path.join(__dirname, '../../ops/vigia/vigia.gs'), 'utf8');
const V = require(path.join(__dirname, '../../ops/vigia/vigia.gs'));

let pass = 0, fail = 0;
function ok(cond, label, detail) {
  if (cond) pass++; else { fail++; console.log('  FAIL  ' + label + (detail !== undefined ? '\n        ' + String(detail).split('\n').join('\n        ') : '')); }
}
function eq(got, want, label) { ok(JSON.stringify(got) === JSON.stringify(want), label, 'got ' + JSON.stringify(got) + ', want ' + JSON.stringify(want)); }

const KEY = 'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiJ9.c2lnbmF0dXJl';   // shaped like a public key; not a real one
const URL = 'https://abcdefghijklmnopqrst.supabase.co';
const GOOD = { SUPABASE_URL: URL + '/', SUPABASE_ANON_KEY: KEY, CORREO_1: 'dueno@example.com', CORREO_2: 'segunda@example.com' };
const T0 = Date.UTC(2026, 11, 14, 14, 0, 0);   // Monday 2026-12-14 08:00 in Costa Rica
const MIN = 60000;

/* ---------------- A) pure functions ---------------- */
{
  const c = V.vigiaConfig(GOOD);
  eq([c.url, c.para, c.problemas], [URL, ['dueno@example.com', 'segunda@example.com'], []], 'A1 the settings: the address without its slash, two addresses');
  ok(V.vigiaConfig({}).problemas.length === 4, 'A1 nothing pasted: four problems named');
  ok(V.vigiaConfig(Object.assign({}, GOOD, { SUPABASE_ANON_KEY: 'sb_secret_abcdefghijklmnop' })).problemas.some((p) => /SECRETA/.test(p)), 'A1 a secret key is refused by name');
  ok(V.vigiaConfig(Object.assign({}, GOOD, { SUPABASE_ANON_KEY: 'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoic2VydmljZV9yb2xlIn0.x'.replace('eyJyb2xlIjoic2VydmljZV9yb2xlIn0', 'service_role') })).problemas.some((p) => /SECRETA/.test(p)),
     'A1 a key that says service_role is refused');
  ok(V.vigiaConfig(Object.assign({}, GOOD, { CORREO_2: 'DUENO@example.com' })).problemas.some((p) => /segunda persona/.test(p)), 'A1 the same address twice: asks for a second person');
  ok(V.vigiaConfig(Object.assign({}, GOOD, { SUPABASE_URL: 'http://abc.supabase.co' })).problemas.length === 1, 'A1 an address without https is refused');
  ok(V.vigiaConfig(Object.assign({}, GOOD, { SUPABASE_ANON_KEY: 'sb_publishable_abcdefghijk' })).problemas.length === 0, 'A1 the new publishable key is accepted');

  const k = (r) => V.vigiaClasificar(r).clase;
  eq([k({ code: 200, body: '44' }), k({ code: 200, body: ' 44\n' }), k({ code: 402, body: '{"message":"exceed_cached_egress_quota"}' }),
      k({ code: 500, body: '' }), k({ code: 401, body: '' }), k({ code: 540, body: '' }), k({ code: 200, body: '<html>' }), k({ code: 200, body: '' }),
      k({ error: new Error('Timeout: https://x.supabase.co/rest/v1/rpc/canopy_schema_version') }), k({ error: new Error('DNS error: https://x') }),
      k({ error: 'Address unavailable' }), k(null)],
     ['ok', 'ok', 'cuota', 'http', 'http', 'http', 'rara', 'rara', 'tiempo', 'sin-respuesta', 'sin-respuesta', 'sin-respuesta'],
     'A2 each answer has its class: 402 apart from other HTTP errors, timeouts apart from no answer, a 200 without the version is not ok');
  ok(/llave pública fue rechazada/.test(V.vigiaClasificar({ code: 401 }).detalle) && /pausado/.test(V.vigiaClasificar({ code: 540 }).detalle), 'A2 401 and 540 say what they mean');
  ok(!/supabase\.co/.test(V.vigiaClasificar({ error: new Error('DNS error: https://x.supabase.co/rest') }).detalle), 'A2 the address is not repeated in the detail');

  /* the decision over a sequence (one probe each 5 minutes) */
  const run = (classes, start, est) => {
    let e = est || null; const out = [];
    classes.forEach((c, i) => {
      const d = V.vigiaDecidir(e, typeof c === 'string' ? { clase: c, detalle: c } : c, (start || T0) + i * 5 * MIN);
      e = d.estado; d.correos.forEach((x) => out.push(i + ':' + x.tipo));
    });
    return { e, out };
  };
  eq(run(['ok', 'tiempo', 'ok', 'ok']).out, [], 'A3 one failure alone: no e-mail');
  eq(run(['ok', 'cuota', 'cuota', 'cuota', 'cuota', 'cuota', 'cuota']).out, ['2:caida'], 'A3 two failures in a row: one e-mail, then none while it lasts');
  eq(run(['cuota', 'cuota', 'cuota', 'ok', 'ok', 'ok']).out, ['1:caida', '4:vuelta'], 'A3 back after two good answers: one e-mail');
  eq(run(['cuota', 'cuota', 'ok', 'cuota', 'ok', 'ok']).out, ['1:caida', '5:vuelta'], 'A3 a single good answer inside an outage does not end it (no second alert)');
  eq(run(['tiempo', 'ok', 'tiempo', 'ok', 'http', 'ok', 'ok']).out, [], 'A3 flapping without two failures in a row: no e-mail');
  {
    const r = run(['http', 'cuota', 'cuota', 'ok', 'ok']);
    const d = V.vigiaDecidir(null, { clase: 'cuota', detalle: 'HTTP 402: x' }, T0), d2 = V.vigiaDecidir(d.estado, { clase: 'cuota', detalle: 'HTTP 402: x' }, T0 + 5 * MIN);
    ok(/URGENTE/.test(d2.correos[0].asunto) && /Upgrade a Pro/.test(d2.correos[0].cuerpo) && /hoja de papel/.test(d2.correos[0].cuerpo), 'A4 a 402 is URGENTE and says what to do (Upgrade, the paper sheet)');
    const d3 = V.vigiaDecidir(V.vigiaDecidir(null, { clase: 'tiempo', detalle: 'no contestó a tiempo' }, T0).estado, { clase: 'tiempo', detalle: 'no contestó a tiempo' }, T0 + 5 * MIN);
    ok(/NO responde/.test(d3.correos[0].asunto) && !/URGENTE/.test(d3.correos[0].asunto) && /no contestó a tiempo/.test(d3.correos[0].cuerpo), 'A4 a timeout: «NO responde» with the detail');
    ok(r.out.length === 2, 'A4 an episode that changes class still sends one alert');
  }
  {
    const r = run(['ok', 'ok', 'cuota', 'cuota']);
    const body = V.vigiaDecidir(null, { clase: 'ok', detalle: 'v' }, T0);
    ok(/08:00 \(Costa Rica\)/.test(V.vigiaHoraCR(T0)), 'A5 times in Costa Rica (UTC-6)', V.vigiaHoraCR(T0));
    ok(r.e.episodio && r.e.episodio.avisado && r.e.fallasSeguidas === 2, 'A5 the state remembers the episode', JSON.stringify(r.e));
    ok(body.estado.semanal === T0 && body.correos.length === 0, 'A5 a new state: the weekly counts from now, nothing sent');
  }
  /* weekly */
  {
    let e = V.vigiaDecidir(null, { clase: 'ok', detalle: 'v' }, T0).estado;
    const sent = [];
    for (let i = 1; i <= 2 * 7 * 288 + 3; i++) { const d = V.vigiaDecidir(e, { clase: 'ok', detalle: 'v' }, T0 + i * 5 * MIN); e = d.estado; d.correos.forEach((c) => sent.push(c)); }
    eq(sent.map((c) => c.tipo), ['semanal', 'semanal'], 'A6 two weeks of good answers: exactly two «sigo vigilando»');
    ok(/2017 revisiones, 0 sin respuesta buena, 0 caídas/.test(sent[0].cuerpo) && /2016 revisiones/.test(sent[1].cuerpo), 'A6 the weekly counts the week', sent[0].cuerpo);
    let d = V.vigiaDecidir(e, { clase: 'cuota', detalle: 'HTTP 402' }, T0 + 21 * 24 * 60 * MIN);
    ok(d.correos.some((c) => c.tipo === 'semanal' && /AHORA MISMO el sistema NO responde/.test(c.cuerpo)), 'A6 a weekly during an outage says so');
  }
  /* quota */
  {
    const st = V.vigiaEstadoNuevo(T0);
    const many = Array.from({ length: 12 }, (_, i) => ({ tipo: 'caida', asunto: 'x' + i, cuerpo: '' }));
    const f = V.vigiaFiltrarCupo(st, many, 100, 2);
    eq([f.enviar.length, f.retener.length, st.correosDia.n, st.correosDia.retenidos], [8, 4, 8, 4], 'A7 at most 8 e-mails a day; the rest held and counted');
    const st2 = V.vigiaEstadoNuevo(T0);
    eq(V.vigiaFiltrarCupo(st2, many.slice(0, 1), 1, 2).enviar.length, 0, 'A7 never more recipients than Google says are left');
    /* the cap must not leave the owner believing the wrong thing */
    const step = (e, clase, t, quedan) => { const d = V.vigiaDecidir(e, { clase, detalle: clase }, t); const f = V.vigiaFiltrarCupo(d.estado, d.correos, quedan === undefined ? 100 : quedan, 2); return { e: d.estado, f }; };
    let e = V.vigiaEstadoNuevo(T0); e.correosDia.n = 8;   // today's 8 are gone
    let t = T0, sent = [], held = 0;
    for (const c of ['cuota', 'cuota', 'cuota', 'cuota']) { t += 5 * MIN; const r = step(e, c, t); e = r.e; r.f.enviar.forEach((x) => sent.push(x.tipo)); held += r.f.retener.length; }
    ok(sent.length === 0 && held === 3 && e.correosDia.retenidos === 1 && e.episodio.avisado === false, 'A7 a «NO responde» held by the cap is tried again on each probe and counted once', JSON.stringify(e));
    const nextDay = Date.UTC(2026, 11, 15, 6, 5, 0);
    let r = step(e, 'cuota', nextDay); e = r.e;
    eq(r.f.enviar.map((x) => x.tipo), ['caida'], 'A7 the next Costa Rica day it goes out');
    e.correosDia.n = 8;
    r = step(e, 'ok', nextDay + 5 * MIN); e = r.e; r = step(e, 'ok', nextDay + 10 * MIN); e = r.e;
    ok(r.f.enviar.length === 0 && e.vueltaPendiente && e.vueltaPendiente.tipo === 'vuelta', 'A7 a «VOLVIÓ» held by the cap waits in the state');
    r = step(e, 'ok', nextDay + 15 * MIN); e = r.e;
    ok(r.f.enviar.length === 0 && e.correosDia.retenidos === 2, 'A7 still held the same day, counted once', e.correosDia.retenidos);
    r = step(e, 'ok', Date.UTC(2026, 11, 16, 6, 5, 0)); e = r.e;
    ok(r.f.enviar.length === 1 && /Estuvo sin responder/.test(r.f.enviar[0].cuerpo) && !e.vueltaPendiente, 'A7 and goes out the next day');
    e.correosDia.n = 8;
    r = step(e, 'cuota', Date.UTC(2026, 11, 16, 7, 0, 0)); e = r.e; r = step(e, 'cuota', Date.UTC(2026, 11, 16, 7, 5, 0)); e = r.e;
    r = step(e, 'ok', Date.UTC(2026, 11, 16, 7, 10, 0)); e = r.e; r = step(e, 'ok', Date.UTC(2026, 11, 16, 7, 15, 0)); e = r.e;
    ok(!e.vueltaPendiente && !e.episodio, 'A7 an episode never alerted (cap) sends no «VOLVIÓ» either');
    r = step(e, 'cuota', Date.UTC(2026, 11, 16, 7, 20, 0)); e = r.e;
    e.vueltaPendiente = { tipo: 'vuelta', asunto: 'x', cuerpo: 'x', reintento: true };
    r = step(e, 'cuota', Date.UTC(2026, 11, 16, 7, 25, 0)); e = r.e;
    ok(!e.vueltaPendiente, 'A7 a held «VOLVIÓ» is dropped once it is down again');
  }
}

/* ---------------- B) the script as Google runs it ---------------- */
function google(answers, props0) {
  const g = { now: T0, fetches: [], mails: [], triggers: [], props: Object.assign({}, props0 || GOOD), lockFree: true, quota: 100, logs: [] };
  const FakeDate = class extends Date { constructor(...a) { if (a.length) super(...a); else super(g.now); } static now() { return g.now; } };
  const ctx = {
    Date: FakeDate, JSON, Math, Number, String, Array, Object, Error, isFinite, RegExp,
    console: { log: (m) => g.logs.push(m), error: (m) => g.logs.push('ERROR ' + m) },
    UrlFetchApp: { fetch: (url, o) => {
      g.fetches.push({ url, o });
      const a = typeof answers === 'function' ? answers(g, url) : answers;
      if (a.error) throw new Error(a.error);
      return { getResponseCode: () => a.code, getContentText: () => a.body || '' };
    } },
    MailApp: { sendEmail: (m) => { g.mails.push(m); g.quota -= m.to.split(',').length; }, getRemainingDailyQuota: () => g.quota },
    PropertiesService: { getScriptProperties: () => ({
      getProperty: (k) => (k in g.props ? g.props[k] : null), setProperty: (k, v) => { g.props[k] = String(v); },
      getProperties: () => Object.assign({}, g.props) }) },
    LockService: { getScriptLock: () => ({ tryLock: () => g.lockFree, releaseLock: () => {} }) },
    ScriptApp: {
      getProjectTriggers: () => g.triggers.slice(),
      deleteTrigger: (t) => { g.triggers = g.triggers.filter((x) => x !== t); },
      newTrigger: (fn) => { const t = { fn }; return { timeBased: () => ({ everyMinutes: (n) => ({ create: () => { t.every = n; t.getHandlerFunction = () => fn; g.triggers.push(t); return t; } }) }) }; }
    }
  };
  vm.createContext(ctx);
  vm.runInContext(SRC, ctx, { filename: 'vigia.gs' });
  g.ctx = ctx;
  g.tick = (n, fn) => { for (let i = 0; i < (n || 1); i++) { g.now += 5 * MIN; ctx.vigilar(); if (fn) fn(i); } };
  return g;
}
{
  /* B1 a day of good answers: 288 probes, one cheap GET each, nothing sent */
  const g = google({ code: 200, body: '44' });
  g.ctx.instalar();
  eq(g.triggers.map((t) => t.fn + '/' + t.every), ['vigilar/5'], 'B1 instalar(): one trigger, every 5 minutes');
  g.ctx.instalar();
  eq(g.triggers.length, 1, 'B1 instalar() twice: still one trigger');
  eq(g.mails.length, 2, 'B1 each install sends the «instalado» e-mail (the first check that mail arrives)');
  ok(/vigía de caída instalado/.test(g.mails[0].subject) && /bien \(versión de la base 44\)/.test(g.mails[0].body), 'B1 the install e-mail says the first check was good');
  g.mails.length = 0; g.fetches.length = 0;
  g.tick(288);
  eq([g.fetches.length, g.mails.length], [288, 0], 'B1 a day of good answers: 288 probes, no e-mail');
  ok(g.fetches.every((f) => f.url === URL + '/rest/v1/rpc/canopy_schema_version' && f.o.method === 'get' && f.o.headers.apikey === KEY
                         && f.o.muteHttpExceptions === true && f.o.followRedirects === false), 'B1 each probe: one GET of canopy_schema_version with the public key, from the pasted address');
  ok(JSON.parse(g.props.ESTADO).sondeos === 288, 'B1 the state is kept in the script properties');

  /* B2 a 402 outage of 2 hours: one e-mail to both, then the return */
  const g2 = google((gg) => (gg.now >= T0 + 60 * MIN && gg.now < T0 + 180 * MIN ? { code: 402, body: '{"message":"exceed_cached_egress_quota"}' } : { code: 200, body: '44' }));
  g2.ctx.instalar(); g2.mails.length = 0;
  g2.tick(72);
  eq(g2.mails.map((m) => m.subject.replace(/ \(.*/, '')), ['URGENTE Canopy: Supabase cortó el servicio por CUOTA', 'Canopy: el sistema del café VOLVIÓ a responder'],
     'B2 a two-hour 402: one alert and one «back», nothing else');
  ok(g2.mails.every((m) => m.to === 'dueno@example.com,segunda@example.com'), 'B2 both addresses on each e-mail');
  ok(g2.mails.every((m) => m.body.indexOf(KEY) < 0 && !/supabase\.co/.test(m.body)), 'B2 no key and no address in the e-mails');
  ok(/Estuvo sin responder unos 2 h 0 min/.test(g2.mails[1].body), 'B2 the «back» e-mail says how long', g2.mails[1].body);
  const sentAt = g2.logs.filter((l) => /correos: caida/.test(l)).length;
  eq(sentAt, 1, 'B2 the log names the e-mail sent');

  /* B3 timeouts and no answer are told apart from a 402 */
  const g3 = google({ error: 'Timeout: ' + URL });
  g3.ctx.instalar(); g3.mails.length = 0; g3.tick(3);
  ok(g3.mails.length === 1 && /NO responde/.test(g3.mails[0].subject) && /no contestó a tiempo/.test(g3.mails[0].body), 'B3 a timeout alert', g3.mails.map((m) => m.subject).join(' | '));

  /* B4 the worst flapping (2 failures, 2 good answers, again and again) for a day: capped, far under Google's 100 recipients */
  let n = 0;
  const g4 = google(() => (n++ % 4 < 2 ? { code: 503, body: '' } : { code: 200, body: '44' }));
  g4.ctx.instalar(); g4.mails.length = 0; g4.quota = 100;
  g4.now = Date.UTC(2026, 11, 15, 6, 0, 0); g4.tick(287);   // one Costa Rica day (00:00 to 23:55)
  const rcpt = g4.mails.reduce((s, m) => s + m.to.split(',').length, 0);
  ok(g4.mails.length === 8 && rcpt === 16, 'B4 a day of flapping: 8 e-mails (16 recipients), the rest held', g4.mails.length + ' e-mails');
  ok(JSON.parse(g4.props.ESTADO).correosDia.retenidos > 60, 'B4 the held alerts are counted (once per outage) for the weekly e-mail', JSON.parse(g4.props.ESTADO).correosDia.retenidos);

  /* B5 the drill: 12 minutes against an address that never answers; the café's address untouched */
  const g5 = google((gg, url) => (/simulacro\.invalid/.test(url) ? { error: 'DNS error: ' + url } : { code: 200, body: '44' }));
  g5.ctx.instalar(); g5.mails.length = 0; g5.fetches.length = 0;
  g5.ctx.simulacroCompleto();
  g5.tick(8);
  eq(g5.mails.map((m) => m.subject), ['Canopy: el sistema del café NO responde (SIMULACRO)', 'Canopy: el sistema del café VOLVIÓ a responder (SIMULACRO)'],
     'B5 the drill: the alert and the return, both marked SIMULACRO');
  eq(g5.fetches.map((f) => (/simulacro\.invalid/.test(f.url) ? 's' : 'c')).join(''), 'sssccccc', 'B5 three probes to the drill address, then the café again');
  ok(g5.fetches.filter((f) => /simulacro/.test(f.url)).every((f) => !/supabase/.test(f.url)), 'B5 the drill never sends the key to the café with another path');

  /* B6 fail loud: settings missing or wrong stop the run with an error (Google e-mails the owner about failed runs) */
  const g6 = google({ code: 200, body: '44' }, { SUPABASE_URL: URL });
  let threw = null; try { g6.ctx.vigilar(); } catch (e) { threw = e.message; }
  ok(threw && /Vigía sin configurar/.test(threw) && g6.fetches.length === 0, 'B6 without the key and the addresses: an error, no probe', threw);
  let threw2 = null; try { g6.ctx.instalar(); } catch (e) { threw2 = e.message; }
  ok(threw2 && /Corrija las propiedades/.test(threw2) && g6.triggers.length === 0, 'B6 instalar() refuses and creates no trigger');

  /* B7 overlapping runs: the second one waits its turn (skips), nothing doubled */
  const g7 = google({ code: 402, body: '' });
  g7.ctx.instalar(); g7.mails.length = 0; g7.fetches.length = 0; g7.lockFree = false; g7.tick(3);
  eq([g7.fetches.length, g7.mails.length], [0, 0], 'B7 a run while another holds the lock does nothing');

  /* B8 a week: one «sigo vigilando» on the 7th day; desinstalar() stops the trigger */
  const g8 = google({ code: 200, body: '44' });
  g8.ctx.instalar(); g8.mails.length = 0; g8.tick(7 * 288);
  eq(g8.mails.map((m) => m.subject), ['Canopy: el vigía sigue vigilando'], 'B8 one week: one «sigo vigilando»');
  g8.ctx.desinstalar();
  eq(g8.triggers.length, 0, 'B8 desinstalar() removes the trigger');
}

console.log('  ok    vigía: ' + pass + ' passed, ' + fail + ' failed');
process.exit(fail ? 1 : 0);
