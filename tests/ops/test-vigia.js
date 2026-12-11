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
  /* a real key is a JWT: its role is inside the base64url middle part, never as plain text (review 2026-12-09) */
  const b64u = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const jwt = (pl) => b64u({ alg: 'HS256', typ: 'JWT' }) + '.' + b64u(pl) + '.' + 'c2lnbmF0dXJlLWZha2UtZmFrZS1mYWtl';
  const conLlave = (k) => V.vigiaConfig(Object.assign({}, GOOD, { SUPABASE_ANON_KEY: k })).problemas;
  const REF = 'abcdefghijklmnopqrst';
  ok(conLlave(jwt({ iss: 'supabase', ref: REF, role: 'service_role', iat: 1700000000, exp: 2000000000 })).some((p) => /SECRETA/.test(p)),
     'A1 a service_role JWT exactly as Supabase shows it (role only inside the base64url part) is refused as SECRETA');
  eq(conLlave(jwt({ iss: 'supabase', ref: REF, role: 'anon', iat: 1700000000, exp: 2000000000 })), [], 'A1 the anon JWT of the same project is accepted');
  ok(conLlave(jwt({ iss: 'supabase', ref: 'zyxwvutsrqponmlkjihg', role: 'anon', iat: 1, exp: 2 })).some((p) => /otro proyecto/.test(p)), 'A1 an anon key of another project is refused');
  ok(conLlave(jwt({ iss: 'supabase', ref: REF, role: 'authenticated' })).some((p) => /no es la llave pública/.test(p)), 'A1 a key with another role is refused');
  ok(conLlave('eyJhbGciOiJIUzI1NiJ9.%%%.x').some((p) => /no parece la llave pública/.test(p))
     && conLlave('eyJhbGciOiJIUzI1NiJ9.' + Buffer.from('not json').toString('base64url') + '.x').some((p) => /no parece la llave pública/.test(p)),
     'A1 a key whose middle part is not base64url JSON is refused');
  eq(V.vigiaB64url(Buffer.from('{"role":"anon"}').toString('base64url')), '{"role":"anon"}', 'A1 the base64url decoder');
  ok(conLlave(jwt({ role: 'service_role' })).every((p) => p.indexOf('eyJ') < 0), 'A1 the key is never repeated in a problem');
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
  /* quota: Google gives 100 recipients a day; a 402 is never silenced by this script's own limits (review 2026-12-09) */
  {
    const caida = (i, o) => Object.assign({ tipo: 'caida', prioridad: 'normal', corta: true, asunto: 'x' + i, cuerpo: '' }, o || {});
    const st = V.vigiaEstadoNuevo(T0); st.episodio = { desde: T0, avisado: true, urgente: false, clases: ['tiempo'], ultimoDetalle: 'tiempo' };
    const f = V.vigiaFiltrarCupo(st, [0, 1, 2, 3, 4].map((i) => caida(i)), 100, 2);
    eq([f.enviar.map((c) => c.tipo), f.retener.length, st.correosDia.cortos, st.correosDia.intermitente],
       [['caida', 'caida', 'caida', 'intermitente'], 2, 3, true], 'A7 short outages: 3 a day, then ONE «sube y baja» e-mail, the rest held');
    ok(/sube y baja/.test(f.enviar[3].asunto) && /402/.test(f.enviar[3].cuerpo) && /30 minutos/.test(f.enviar[3].cuerpo), 'A7 the «sube y baja» e-mail says what still comes (30 minutes, a 402)');
    const st1 = V.vigiaEstadoNuevo(T0); st1.correosDia.cortos = 3; st1.correosDia.intermitente = true;
    eq(V.vigiaFiltrarCupo(st1, [caida(0, { corta: false }), caida(1, { prioridad: 'cuota', corta: false })], 100, 2).enviar.map((c) => c.prioridad + '/' + c.corta),
       ['cuota/false', 'normal/false'], 'A7 after the short cap: a long outage and a 402 still go, the 402 first');
    const st2 = V.vigiaEstadoNuevo(T0);
    eq(V.vigiaFiltrarCupo(st2, [caida(0, { corta: false })], 1, 2).enviar.length, 0, 'A7 never more recipients than Google says are left');
    eq(V.vigiaFiltrarCupo(V.vigiaEstadoNuevo(T0), [caida(0, { corta: false }), caida(1, { prioridad: 'cuota' })], 21, 2).enviar.map((c) => c.prioridad), ['cuota'],
       'A7 a reserve of 20 recipients is kept for a 402: other e-mails stop before it');
    eq(V.vigiaFiltrarCupo(V.vigiaEstadoNuevo(T0), [caida(1, { prioridad: 'cuota' })], 2, 2).enviar.length, 1, 'A7 a 402 uses the last room Google gives');
    eq(V.vigiaFiltrarCupo(V.vigiaEstadoNuevo(T0), Array.from({ length: 30 }, (_, i) => caida(i, { prioridad: 'cuota', corta: false })), null, 2).enviar.length, 30,
       'A7 no limit of its own on 402s (when Google does not say how many are left)');

    /* step by step: decide, then filter, as vigilar() does */
    const step = (e, clase, t, quedan) => { const d = V.vigiaDecidir(e, { clase, detalle: clase }, t); const f = V.vigiaFiltrarCupo(d.estado, d.correos, quedan === undefined ? 100 : quedan, 2); return { e: d.estado, f }; };
    /* the reviewer's day: four short timeouts in the morning, then a 402 from 10:00 Costa Rica: mailed within 10 minutes */
    let e = V.vigiaEstadoNuevo(T0), t = Date.UTC(2026, 11, 14, 12, 0, 0), sent = [];
    const seq = (clases) => clases.forEach((c) => { t += 5 * MIN; const r = step(e, c, t); e = r.e; r.f.enviar.forEach((x) => sent.push(x.tipo + (x.prioridad === 'cuota' ? '!' : ''))); });
    for (let i = 0; i < 4; i++) seq(['tiempo', 'tiempo', 'ok', 'ok']);
    eq(sent.join(','), 'caida,vuelta,caida,vuelta,caida,vuelta,intermitente', 'A7 four short outages: three alerts and their «back», then one «sube y baja»');
    sent = []; t = Date.UTC(2026, 11, 14, 16, 0, 0) - 5 * MIN;
    seq(['cuota', 'cuota']);
    eq(sent, ['caida!'], 'A7 then a 402 from 10:00 Costa Rica: the URGENTE e-mail goes at 10:05, the short cap does not hold it');
    seq(['ok', 'ok']);
    eq(sent, ['caida!', 'vuelta'], 'A7 and its «back»');
    /* a held short outage that lasts 30 minutes goes out */
    sent = []; t = Date.UTC(2026, 11, 14, 18, 0, 0);
    seq(['tiempo', 'tiempo', 'tiempo', 'tiempo', 'tiempo', 'tiempo']);
    eq([sent, e.episodio.avisado], [[], false], 'A7 a fifth short outage (cap reached, «sube y baja» already sent): held and asked again each probe');
    seq(['tiempo']);
    eq(sent, ['caida'], 'A7 at 30 minutes it is a long outage: the alert goes');
    ok(e.episodio.avisado === true && e.episodio.urgente === false, 'A7 the episode is now alerted (not urgent)', JSON.stringify(e.episodio));
    /* a timeout outage that becomes a 402: URGENTE escalation, once */
    sent = []; seq(['cuota']);
    eq(sent, [], 'A7 one 402 inside an alerted timeout outage: not yet');
    seq(['cuota', 'cuota', 'cuota']);
    eq(sent, ['escalada!'], 'A7 two 402s in a row inside an alerted outage: one URGENTE escalation');
    seq(['ok', 'ok']);
    eq(sent, ['escalada!', 'vuelta'], 'A7 then one «back»');
    /* Google's own limit: a held alert is tried again on each probe, counted once, and goes the next day */
    e = V.vigiaEstadoNuevo(T0); t = T0; sent = []; let held = 0;
    for (const c of ['cuota', 'cuota', 'cuota', 'cuota']) { t += 5 * MIN; const r = step(e, c, t, 0); e = r.e; r.f.enviar.forEach((x) => sent.push(x.tipo)); held += r.f.retener.length; }
    ok(sent.length === 0 && held === 3 && e.correosDia.retenidos === 1 && e.episodio.avisado === false, 'A7 a 402 held by Google\'s limit is tried again on each probe and counted once', JSON.stringify(e));
    const nextDay = Date.UTC(2026, 11, 15, 6, 5, 0);
    let r = step(e, 'cuota', nextDay); e = r.e;
    eq(r.f.enviar.map((x) => x.tipo), ['caida'], 'A7 the next probe with room, it goes out');
    r = step(e, 'ok', nextDay + 5 * MIN, 0); e = r.e; r = step(e, 'ok', nextDay + 10 * MIN, 0); e = r.e;
    ok(r.f.enviar.length === 0 && e.vueltaPendiente && e.vueltaPendiente.tipo === 'vuelta', 'A7 a «VOLVIÓ» held by Google\'s limit waits in the state');
    r = step(e, 'ok', nextDay + 15 * MIN, 0); e = r.e;
    ok(r.f.enviar.length === 0 && e.correosDia.retenidos === 2, 'A7 still held, counted once', e.correosDia.retenidos);
    r = step(e, 'ok', Date.UTC(2026, 11, 16, 6, 5, 0)); e = r.e;
    ok(r.f.enviar.length === 1 && /Estuvo sin responder/.test(r.f.enviar[0].cuerpo) && !e.vueltaPendiente, 'A7 and goes out when there is room');
    r = step(e, 'cuota', Date.UTC(2026, 11, 16, 7, 0, 0), 0); e = r.e; r = step(e, 'cuota', Date.UTC(2026, 11, 16, 7, 5, 0), 0); e = r.e;
    r = step(e, 'ok', Date.UTC(2026, 11, 16, 7, 10, 0), 0); e = r.e; r = step(e, 'ok', Date.UTC(2026, 11, 16, 7, 15, 0), 0); e = r.e;
    ok(!e.vueltaPendiente && !e.episodio, 'A7 an episode never alerted (no room) sends no «VOLVIÓ» either');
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
      deleteProperty: (k) => { delete g.props[k]; },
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

  /* B4 the worst flapping (2 failures, 2 good answers, again and again) for a day: capped, far under Google's 100
     recipients; and a 402 at the end of that day still goes (review 2026-12-09) */
  let n = 0;
  const g4 = google((gg) => (gg.now >= Date.UTC(2026, 11, 16, 4, 0, 0) ? { code: 402, body: '' } : n++ % 4 < 2 ? { code: 503, body: '' } : { code: 200, body: '44' }));
  g4.ctx.instalar(); g4.mails.length = 0; g4.quota = 100;
  g4.now = Date.UTC(2026, 11, 15, 6, 0, 0); g4.tick(263);   // one Costa Rica day, 00:05 to 21:55
  const rcpt = g4.mails.reduce((s, m) => s + m.to.split(',').length, 0);
  eq([g4.mails.length, rcpt, g4.mails.filter((m) => /sube y baja/.test(m.subject)).length], [7, 14, 1],
     'B4 a day of flapping: 3 alerts, their 3 «back» and one «sube y baja» (14 recipients), the rest held');
  ok(JSON.parse(g4.props.ESTADO).correosDia.retenidos > 60, 'B4 the held alerts are counted (once per outage) for the weekly e-mail', JSON.parse(g4.props.ESTADO).correosDia.retenidos);
  g4.mails.length = 0; g4.now = Date.UTC(2026, 11, 16, 4, 0, 0) - 5 * MIN; g4.tick(3);   // 22:00: a real 402
  eq(g4.mails.map((m) => m.subject), ['URGENTE Canopy: Supabase cortó el servicio por CUOTA (402)'], 'B4 the same evening a 402 is still mailed within 10 minutes');

  /* B5 the drill: 16 minutes against an address that never answers, BESIDE the real watch (review 2026-12-09) */
  const g5 = google((gg, url) => (/simulacro\.invalid/.test(url) ? { error: 'DNS error: ' + url } : { code: 200, body: '44' }));
  g5.ctx.instalar(); g5.mails.length = 0; g5.fetches.length = 0;
  g5.ctx.simulacroCompleto();
  g5.tick(8);
  eq(g5.mails.map((m) => m.subject), ['Canopy: el sistema del café NO responde (SIMULACRO)', 'Canopy: el sistema del café VOLVIÓ a responder (SIMULACRO)'],
     'B5 the drill: the alert and the return, both marked SIMULACRO');
  eq(g5.fetches.map((f) => (/simulacro\.invalid/.test(f.url) ? 's' : 'c')).join(''), 'cscscsccccc', 'B5 the café is probed on every run; the drill address three times beside it');
  ok(g5.fetches.filter((f) => /simulacro/.test(f.url)).every((f) => !/supabase/.test(f.url)), 'B5 the drill never sends the key to the café with another path');
  ok(!('SIMULACRO_ESTADO' in g5.props) && !('SIMULACRO_HASTA' in g5.props) && JSON.parse(g5.props.ESTADO).sondeos === 8, 'B5 after the drill its state is gone; the real state counted every probe');
  /* B5b the reviewer's case: a real 402 starts while the drill runs: the URGENTE e-mail is not masked */
  const g5b = google((gg, url) => (/simulacro\.invalid/.test(url) ? { error: 'DNS error: ' + url } : gg.now > T0 + 5 * MIN ? { code: 402, body: '' } : { code: 200, body: '44' }));
  g5b.ctx.instalar(); g5b.mails.length = 0;
  g5b.ctx.simulacroCompleto();
  g5b.tick(8);
  eq(g5b.mails.map((m) => m.subject).sort(), ['Canopy: el sistema del café NO responde (SIMULACRO)', 'Canopy: el sistema del café VOLVIÓ a responder (SIMULACRO)',
                                             'URGENTE Canopy: Supabase cortó el servicio por CUOTA (402)'].sort(),
     'B5 a real 402 during the drill: its URGENTE e-mail goes, beside the drill\'s two');
  ok(g5b.mails.findIndex((m) => /URGENTE/.test(m.subject)) <= 1, 'B5 the URGENTE goes within 10 minutes of the 402', g5b.mails.map((m) => m.subject).join(' | '));
  ok(JSON.parse(g5b.props.ESTADO).episodio && JSON.parse(g5b.props.ESTADO).episodio.urgente, 'B5 the real state keeps the 402 outage after the drill');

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

/* ---------------- C) version 7: the published copy (optional, PUBLICADO_URL) ---------------- */
{
  const H = 3600000, PUB = 'https://cafe-prueba.github.io/canopy-publico';
  const man = (t) => JSON.stringify({ v: 1, leido_en: new Date(t).toISOString(), sellos: {}, archivos: { menu: 'datos/menu-x.json' } });
  /* C1 the pure functions */
  eq(V.vigiaPublicadoClasificar({ code: 200, body: man(T0 - 2 * H) }, T0).clase, 'al-dia', 'C1 a copy 2 hours old: al día');
  const q = V.vigiaPublicadoClasificar({ code: 200, body: man(T0 - 9 * H) }, T0);
  ok(q.clase === 'quieto' && /hace 9 h 0 min/.test(q.detalle), 'C1 a copy 9 hours old: still (the heartbeat is every 6)', q.detalle);
  eq(V.vigiaPublicadoClasificar({ code: 200, body: man(T0 - 9 * H) }, T0, 12).clase, 'al-dia', 'C1 PUBLICADO_HORAS 12 (Cloudflare, --latido 12): 9 hours is fine');
  eq(V.vigiaPublicadoClasificar({ code: 404, body: 'x' }, T0).clase, 'sin-copia', 'C1 no manifest: sin copia');
  eq(V.vigiaPublicadoClasificar({ code: 200, body: '<html>' }, T0).clase, 'sin-copia', 'C1 not a manifest: sin copia');
  eq(V.vigiaPublicadoClasificar({ error: new Error('DNS') }, T0).clase, 'sin-respuesta', 'C1 no answer');
  let d = V.vigiaPublicadoDecidir(null, { clase: 'sin-respuesta', detalle: 'x' }, T0);
  eq(d.correos.length, 0, 'C1 one unreadable check: no e-mail yet');
  d = V.vigiaPublicadoDecidir(d.estado, { clase: 'sin-respuesta', detalle: 'x' }, T0 + H);
  eq(d.correos.map((c) => c.tipo), ['publicador'], 'C1 two unreadable checks in a row: one e-mail');
  d = V.vigiaPublicadoDecidir(d.estado, { clase: 'quieto', detalle: 'y' }, T0 + 2 * H);
  eq(d.correos.length, 0, 'C1 once per episode');
  d = V.vigiaPublicadoDecidir(d.estado, { clase: 'al-dia', detalle: 'z' }, T0 + 3 * H);
  eq(d.correos.map((c) => c.tipo), ['publicador-vuelta'], 'C1 moving again: one e-mail');
  const mal = V.vigiaConfig(Object.assign({}, GOOD, { PUBLICADO_URL: 'http://cafe.github.io/x' }));
  ok(/PUBLICADO_URL/.test(mal.publicadoProblema) && mal.publicado === '' && mal.problemas.length === 0,
     'C1 an address that is not https: the copy is not watched, and the outage watch itself is not stopped');
  eq(V.vigiaConfig(Object.assign({}, GOOD, { PUBLICADO_URL: PUB + '/' })).publicado, PUB, 'C1 the address without its slash');
  eq(V.vigiaConfig(GOOD).publicado, '', 'C1 without PUBLICADO_URL: not watched');

  /* C2 the script as Google runs it: once an hour, no key sent to the place; a publisher that stops after 3 hours */
  let leido = T0;
  const g = google((g, url) => url.startsWith(PUB) ? { code: 200, body: man(leido) } : { code: 200, body: '47' }, Object.assign({}, GOOD, { PUBLICADO_URL: PUB }));
  g.ctx.instalar(); g.mails.length = 0;
  g.tick(36, () => { if (g.now - T0 <= 3 * H) leido = g.now - 10 * MIN; });   /* 3 hours: it publishes every 10 minutes */
  const delLugar = g.fetches.filter((f) => f.url.startsWith(PUB));
  eq(delLugar.length, 4, 'C2 three hours: the manifest read at install, then once an hour');
  ok(delLugar.every((f) => /\/manifiesto\.json\?vigia=\d+$/.test(f.url) && !f.o.headers.apikey && !f.o.headers.Authorization && f.o.followRedirects === false),
     'C2 the manifest read without any key, no redirect followed', JSON.stringify(delLugar[0]));
  eq(g.mails.length, 0, 'C2 moving: no e-mail');
  g.tick(12 * 9);   /* nine more hours stopped: more than 8 hours since the last copy */
  eq(g.mails.map((m) => m.subject), ['Canopy: la copia publicada del menú está DETENIDA'], 'C2 stopped more than 8 hours: one e-mail');
  ok(/Enable workflow/.test(g.mails[0].body) && /NO muestran nada viejo/.test(g.mails[0].body), 'C2 it says what to check and that nothing stale is shown');
  g.tick(12 * 5);
  eq(g.mails.length, 1, 'C2 still stopped: nothing more');
  leido = g.now; g.tick(12);
  eq(g.mails.map((m) => m.subject).slice(1), ['Canopy: la copia publicada del menú se actualiza otra vez'], 'C2 moving again: one e-mail');
  ok(g.fetches.filter((f) => !f.url.startsWith(PUB)).length === 1 + 36 + 108 + 60 + 12, 'C2 the database still probed every 5 minutes (and once at install)');

  /* C2b the install reads the copy once and says so; a wrong address stops only instalar(), never vigilar() */
  const gi = google((g, url) => url.startsWith(PUB) ? { code: 404, body: 'x' } : { code: 200, body: '47' }, Object.assign({}, GOOD, { PUBLICADO_URL: PUB }));
  gi.ctx.instalar();
  ok(/Copia publicada del menú .*FALLA: HTTP 404/.test(gi.mails[0].body), 'C2b instalar(): the copy read once, its failure in the e-mail', gi.mails[0].body);
  const gm = google({ code: 200, body: '47' }, Object.assign({}, GOOD, { PUBLICADO_URL: 'http://x.github.io/p' }));
  let thr = null; try { gm.ctx.instalar(); } catch (e) { thr = e.message; }
  ok(thr && /PUBLICADO_URL/.test(thr), 'C2b instalar() refuses a wrong PUBLICADO_URL');
  gm.props.ESTADO = JSON.stringify(V.vigiaEstadoNuevo(T0)); gm.tick(3);
  ok(gm.fetches.length === 3 && gm.logs.some((l) => /Copia publicada sin vigilar/.test(l)), 'C2b … but vigilar() keeps watching the database and logs why');

  /* C3 without PUBLICADO_URL nothing of this runs */
  const g3 = google({ code: 200, body: '47' });
  g3.ctx.instalar(); g3.tick(24);
  ok(g3.fetches.every((f) => /canopy_schema_version/.test(f.url)) && !('PUBLICADO_ESTADO' in g3.props), 'C3 not set: the place is never read');
}

console.log('  ok    vigía: ' + pass + ' passed, ' + fail + ' failed');
process.exit(fail ? 1 : 0);
