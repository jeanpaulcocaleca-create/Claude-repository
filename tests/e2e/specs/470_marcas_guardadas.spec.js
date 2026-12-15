/* Version 6, «Marcas guardadas en la tableta» (migration 0046, docs/ACTIVACION-MARCAS-GUARDADAS.md). Ships OFF and locked:
   the owner turns it on on Home only after recording the accountant's confirmation (who, date, reference); off always.
   Off (also when the owner set it without the accountant's confirmation): the time clock is version 1, the names and the
   paper sheet, and the tablet stores nothing (no journal, no remembered switch, no IndexedDB).
   On: a punch the system refuses is kept on the tablet in its two copies and shown «guardada, pendiente»; after a reload
   it is still there; it goes up by itself, oldest first, when the system answers; an answer lost on the way is sent
   again and answered «ya estaba» (one row); a lost browser list comes back from the second copy. Each person confirms
   their own with their PIN («No es mía» too), ticking each one. A punch with a PIN after a confirmed kept clock-in is kept
   with it as its clock-out; after one nobody confirmed, the clock asks first («¿es suya?»: «No es mía» and the punch is
   an ordinary clock-in; cancel and nothing is recorded). A manager approves a pair from the approvals log (a shift with
   its hours, marked in Hours), only what the list shows as approvable, and rejects the rest together with a reason;
   with the switch off a kept punch can only be rejected; a shift over 12 h is approvable with a warning.
   Hours and the payroll's period view never count a kept punch that was not approved, list the waiting ones, name an
   open shift whose clock-out is a kept punch, and the period is approved with them waiting. A punch with a PIN whose
   answer was lost keeps its number for the tablet's copy and a second tap. Rolled back (supabase/tools/reversion-0046.sql), the pages are version 1 again.
   Test PINs only (tests/db/90_seed.sql). */
'use strict';
const assert = require('assert');
const path = require('path');
const { spawnSync } = require('child_process');
const { page, goto, until, settle, sql, STAFF, PINS, ROOT } = require('../lib');

const F402 = { status: 402, body: { code: 'exceed_cached_egress_quota', message: 'Service for this project is restricted due to the following violations: exceed_cached_egress_quota.' } };
const ES = {
  punchDown: 'No se guardó: el sistema no responde. Anote su hora en la hoja de papel; un encargado la pasa después.',
  tap: (n) => n + ': anote su hora en la hoja de papel. Ahora no se puede guardar.',
  paperCard: 'Anótelo en la hoja de papel',
  kmUnknown: 'El sistema no contestó: no se sabe si su marca se guardó. Esta tableta puede guardarla también; si llegan las dos, el encargado aprueba solo una.',
  kmDown: 'El sistema no responde. Esta tableta guarda su marca y la envía cuando el sistema responda. No suma horas hasta que usted la confirme con su PIN y un encargado la revise.',
  downKept: 'Toque su nombre: esta tableta guarda su marca y la envía cuando el sistema responda. No suma horas hasta que usted la confirme con su PIN y un encargado la revise. Sin esta tableta, la hoja de papel.',
  tapKeep: 'Toque para guardar su marca',
  keptIn: (n) => n + ': entrada guardada en esta tableta · pendiente',
  cardIn: /^Entrada guardada a las (\S+ \d+ \S+ )?\d\d:\d\d · pendiente$/,
  cardOut: /^Salida guardada a las (\S+ \d+ \S+ )?\d\d:\d\d · pendiente$/,
  confirmed: (n) => n + ': marcas guardadas confirmadas. Un encargado las revisa.',
  notMine: (n) => n + ': marcas guardadas indicadas como no suyas. Un encargado las revisa.',
  badPin: 'Ese PIN no es correcto.',
  keptOutPin: (n) => n + ': salida guardada · pendiente de revisión',
  subOut: 'Escriba su PIN para marcar la SALIDA.',
  modeHours: 'Modo horas: una marca aprobada suma sus horas como un turno.',
  modeOff: 'El interruptor está apagado: las marcas guardadas solo se pueden rechazar. Pase el turno a mano en Horas.',
  effectOff: 'El interruptor está apagado: rechácela o pase el turno a mano',
  long: /^Al aprobarla se agrega el turno \d\d:\d\d → \d\d:\d\d · 13\.00 h · más de 12 horas: verifíquelo con la persona$/,
  noneApprovable: 'Ninguna de esas se puede aprobar: vea lo que dice cada una.',
  tickOne: 'Marque al menos una.',
  askIn: /^Esta tableta guardó una entrada a su nombre a las (\S+ \d+ \S+ )?\d\d:\d\d\. ¿Es suya\? Escriba su PIN otra vez\. OK: es mía\. «No es mía»: no lo es\.$/,
  nothing: (n) => n + ': no se registró nada. Marque otra vez cuando quiera.',
  clockedIn: (n) => new RegExp('^' + n + ' marcó entrada a las \\d\\d:\\d\\d$'),
  waitConfirm: 'No se puede aprobar · espera que la persona la confirme',
  keptInOpen: (n) => n + ': entrada guardada · pendiente de revisión · el turno anterior espera la revisión de su salida guardada',
  waitOpen: 'No se puede aprobar · un turno anterior de esta persona sigue abierto: apruebe primero su salida guardada, o ciérrelo a mano en Horas',
  shift4: /^Al aprobarla se agrega el turno \d\d:\d\d → \d\d:\d\d · 4\.00 h$/,
  shift7: /^Al aprobarla se agrega el turno \d\d:\d\d → \d\d:\d\d · 7\.00 h$/,
  staleNone: 'Aprobadas: 0 · turnos: 0 · horas: 0.00 · no hechas: 1',
  rejectOpen: 'Rechazadas: 1 · turnos que siguen abiertos: 1 (ponga su salida a mano en Horas)',
  approved: 'Aprobadas: 2 · turnos: 1 · horas: 4.00',
  rejected: 'Rechazadas: 2',
  fromKept: 'de marcas guardadas',
  setKept: 'Marcas guardadas en la tableta (necesita la decisión del contador, A-17)',
  keptChoices: ['Apagado: la hoja de papel (como antes)', 'Encendido: una marca aprobada es una nota (sin horas)', 'Encendido: una marca aprobada suma sus horas'],
  needsConf: 'Con candado: primero registre la confirmación de esta regla.',
  needsDate: 'Escriba la fecha en que el contador lo confirmó.',
  waiting: /^Marcas guardadas por revisar \(no cuentan\) · Entrada a las \S+ \d+ \S+ \d\d:\d\d · Salida a las \S+ \d+ \S+ \d\d:\d\d$/
};
const text = async (pg, sel) => ((await pg.locator(sel).first().textContent()) || '').replace(/\s+/g, ' ').trim();
const noErrors = (...pgs) => assert.deepStrictEqual([].concat(...pgs.map((p) => p.errors)), [], 'no page errors');
const journal = (pg) => pg.evaluate(() => { try { return JSON.parse(localStorage.getItem('hg-time-kept') || '[]'); } catch (e) { return null; } });
const keys = (pg) => pg.evaluate(() => Object.keys(localStorage).filter((k) => /^hg-time-kept/.test(k)).sort());
const idbNames = (pg) => pg.evaluate(async () => (indexedDB.databases ? (await indexedDB.databases()).map((d) => d.name) : ['?']));
const idbKept = (pg) => pg.evaluate(() => new Promise((ok) => {
  const r = indexedDB.open('hg-time', 1);
  r.onupgradeneeded = () => { try { r.result.createObjectStore('kv'); } catch (e) {} };
  r.onsuccess = () => { try { const g = r.result.transaction('kv', 'readonly').objectStore('kv').get('kept'); g.onsuccess = () => { r.result.close(); ok(g.result || []); }; g.onerror = () => ok(null); } catch (e) { ok(null); } };
  r.onerror = () => ok(null);
}));
/* the switch on, as the owner does it: the accountant's confirmation recorded (who, date, reference), then the setting */
function switchOn(modo) {
  sql(`insert into compliance_confirmations (key, confirmed_by, reference, note)
         values ('clock_offline_rules', 'Contadora Prueba', 'correo 470', 'Fecha de la confirmación: 2026-12-01') on conflict (key) do nothing;
       insert into settings (key, value, updated_by) values ('clock_offline', '"${modo || 'hours'}"', 'prueba 470')
         on conflict (key) do update set value = excluded.value`);
}
/* a kept punch as the system holds it (as reloj_guardada_subir stores it), and a person's word on it */
function kept(id, who, kind, at, via) {
  sql(`insert into clock_kept_punches (id, staff_id, staff_name, kind, device_at, device_now, arrived_at, skew_s, via, station)
       select '${id}', id, name, '${kind}', ${at}, ${at}, ${at}, 0, '${via || 'tableta'}', 'Caja' from staff where id = '${STAFF[who]}'`);
}
function word(id, who, action) {
  sql(`insert into clock_kept_reviews (punch_id, action, by_staff_id, by_name, reason, mode)
       select '${id}', '${action || 'confirmada'}', id, name, 'PIN de la persona', 'hours' from staff where id = '${STAFF[who]}'`);
}
const K = (n) => '45000000-0000-4000-8000-' + String(n).padStart(12, '0');
async function clock(browser) {
  const tc = await page(browser, { login: 'cafe', lang: 'es' });
  tc.rpcs = [];
  tc.on('request', (q) => { const m = q.url().match(/\/rpc\/([a-z_]+)/); if (m) tc.rpcs.push(m[1]); });
  await goto(tc, '/time');
  await until(async () => (await tc.locator('#staffGrid .scard').count()) >= 4, 15000, 'the team');
  await settle(tc);
  return tc;
}
async function typePin(tc, who) { for (const d of PINS[who]) await tc.click(`#pinPad button[data-k="${d}"]`); }
const card = (tc, name) => tc.locator('#staffGrid .scard', { hasText: name });
async function openHours(pg) {
  await pg.click('#tabHours');
  await pg.waitForSelector('#hoursPinModal:not([hidden])', { timeout: 10000 });
  await pg.selectOption('#hpWho', STAFF.ana);
  await pg.type('#hpPin', PINS.ana);
  await pg.click('#hoursPinForm button[type=submit]');
  await until(async () => pg.locator('#hoursPinModal').isHidden(), 8000, 'the manager opened the hours');
}
async function approveBox(pg) {
  await pg.waitForSelector('#lgApprove:not([hidden])', { timeout: 5000 });
  await pg.selectOption('#lgMgr', STAFF.ana);
  await pg.type('#lgMgrPin', PINS.ana);
  await pg.click('#lgGo');
}

module.exports.tests = [
  {
    name: 'the switch on Home: off and locked as it ships; the owner turns it on only after recording the accountant\'s confirmation (who, date and reference); turning it off is always possible',
    run: async ({ browser }) => {
      const own = await page(browser, { login: 'owner', aal: 'aal2', lang: 'es' });
      await goto(own, '/home');
      await own.waitForSelector('#setCard:not([hidden])', { timeout: 15000 });
      const row = () => own.locator('#setList .setrow', { hasText: ES.setKept });
      await until(async () => (await row().count()) === 1, 8000, 'the switch in the settings card');
      await settle(own);
      await until(async () => (await row().locator('b span').count()) === 1, 5000, 'locked: ' + await row().locator('b').innerHTML());
      assert.strictEqual(await row().locator('select').inputValue(), 'off', 'off as it ships');
      assert.deepStrictEqual(await row().locator('select option').allTextContents(), ES.keptChoices);
      // on, without the confirmation: refused, nothing saved
      await row().locator('select').selectOption('hours');
      await until(async () => (await text(own, '#setMsg')) === ES.needsConf, 8000, 'locked: ' + await text(own, '#setMsg'));
      assert.strictEqual(await row().locator('select').inputValue(), 'off');
      assert.strictEqual(sql(`select count(*) from settings where key = 'clock_offline'`), '0', 'nothing saved');
      // the confirmation needs who, the date and the reference; the date is asked only for this rule
      const others = (await own.locator('#confKey option').evaluateAll((os) => os.map((o) => o.value))).filter((v) => v !== 'clock_offline_rules');
      if (others.length) {
        await own.selectOption('#confKey', others[0]);
        assert.ok(await own.isHidden('#confDate'), 'no date for ' + others[0]);
      }
      await own.selectOption('#confKey', 'clock_offline_rules');
      assert.ok(await own.isVisible('#confDate'), 'the date for the kept punches');
      await own.fill('#confWho', 'Contadora Prueba');
      await own.fill('#confRef', 'correo A-17');
      await own.click('#confGo');
      await until(async () => (await text(own, '#setMsg')) === ES.needsDate, 5000, 'the date: ' + await text(own, '#setMsg'));
      assert.strictEqual(sql(`select count(*) from compliance_confirmations where key = 'clock_offline_rules'`), '0');
      await own.fill('#confDate', '2026-12-01');
      await own.click('#confGo');
      await until(async () => (await text(own, '#setMsg')) === 'Confirmación registrada.', 8000, 'recorded: ' + await text(own, '#setMsg'));
      assert.strictEqual(sql(`select confirmed_by || ' / ' || reference || ' / ' || note from compliance_confirmations where key = 'clock_offline_rules'`),
                         'Contadora Prueba / correo A-17 / Fecha de la confirmación: 2026-12-01');
      await until(async () => (await row().locator('b span').count()) === 0, 8000, 'unlocked');
      await row().locator('select').selectOption('hours');
      await until(async () => (await text(own, '#setMsg')) === 'Guardado.', 8000, 'on: ' + await text(own, '#setMsg'));
      assert.strictEqual(sql(`select public.setting('clock_offline')::text`), '"hours"');
      // off, always
      await row().locator('select').selectOption('off');
      await until(async () => sql(`select public.setting('clock_offline')::text`) === '"off"', 8000, 'off again');
      assert.strictEqual(sql(`select count(*) from audit_log where action = 'setting_change'`), '2', 'both changes in the log');
      noErrors(own);
    }
  },
  {
    name: 'switch off (and set without the accountant\'s confirmation): the time clock is version 1 (a refused punch goes to the paper sheet, a tap on a name too), the tablet stores nothing, and a punch with a PIN is clock_punch itself',
    run: async ({ browser, setFault, faulted }) => {
      sql(`insert into settings (key, value, updated_by) values ('clock_offline', '"hours"', 'prueba 470')`);   // no confirmation: off
      const tc = await clock(browser);
      assert.strictEqual(await tc.evaluate(() => keptMode()), 'off', 'off without the confirmation');
      const entries = sql(`select count(*) from time_entries`);
      await card(tc, 'Marta').click();
      await tc.waitForSelector('#pinModal:not([hidden])');
      await typePin(tc, 'marta');
      setFault(F402);
      await tc.click('#pinGo');
      await until(async () => (await text(tc, '#pinErr')) === ES.punchDown, 15000, 'the paper sheet: ' + await text(tc, '#pinErr'));
      assert.ok(await tc.isHidden('#keptModal'), 'nothing offered to keep');
      await tc.click('#pinCancel');
      assert.ok(await tc.isVisible('#downCard'), 'the paper sheet card');
      const st = () => tc.evaluate(() => [...new Set([...document.querySelectorAll('#staffGrid .scard .st')].map((x) => x.textContent))]);
      await until(async () => JSON.stringify(await st()) === JSON.stringify([ES.paperCard]), 5000, 'each name says the paper sheet: ' + JSON.stringify(await st()));
      await card(tc, 'Luis').click();
      await until(async () => (await text(tc, '#toast')) === ES.tap('Luis'), 5000, 'a tap: the paper sheet');
      assert.ok(await tc.isHidden('#keptModal') && await tc.isHidden('#pinModal'), 'nothing kept, no PIN asked');
      assert.deepStrictEqual(await keys(tc), [], 'no journal, no remembered switch on the tablet');
      assert.ok(!(await idbNames(tc)).includes('hg-time'), 'no IndexedDB copy');
      assert.ok(!faulted().some((x) => /reloj_guardada_subir|reloj_marcar/.test(x)), 'nothing of version 6 sent');
      setFault(null);
      await tc.evaluate(() => loadClock());
      await until(async () => await tc.isHidden('#downCard'), 30000, 'back');
      await card(tc, 'Marta').click();
      await tc.waitForSelector('#pinModal:not([hidden])');
      await typePin(tc, 'marta');
      await tc.click('#pinGo');
      await until(async () => /\bin\b/.test(await card(tc, 'Marta').getAttribute('class')), 15000, 'Marta on the clock');
      assert.strictEqual(sql(`select count(*) from time_entries`), String(+entries + 1), 'one shift opened');
      assert.ok(tc.rpcs.includes('clock_punch') && !tc.rpcs.includes('reloj_marcar') && !tc.rpcs.includes('reloj_guardada_subir'), 'clock_punch itself: ' + tc.rpcs.join(','));
      assert.strictEqual(sql(`select count(*) from clock_kept_punches`), '0', 'nothing kept in the system');
      noErrors(tc);
    }
  },
  {
    name: 'switch on, the system refusing then coming back: the refused punch is kept («guardada, pendiente») in both copies, never with a PIN; a reload keeps it; a tap on a name keeps another; back, they go up by themselves oldest first, and nothing counts',
    run: async ({ browser, setFault }) => {
      switchOn('hours');
      const tc = await clock(browser);
      await until(async () => (await tc.evaluate(() => keptMode())) === 'hours', 10000, 'the switch read');
      const entries = sql(`select count(*) from time_entries`);
      await card(tc, 'Marta').click();
      await tc.waitForSelector('#pinModal:not([hidden])');
      await typePin(tc, 'marta');
      setFault(F402);
      await tc.click('#pinGo');
      await tc.waitForSelector('#keptModal:not([hidden])', { timeout: 15000 });
      assert.strictEqual(await text(tc, '#kmTitle'), 'Marta');
      await until(async () => (await text(tc, '#kmSub')) === ES.kmDown, 5000, 'why: ' + await text(tc, '#kmSub'));
      await tc.click('#kmIn');
      await until(async () => (await text(tc, '#toast')) === ES.keptIn('Marta'), 5000, 'kept: ' + await text(tc, '#toast'));
      await until(async () => ES.cardIn.test(await text(card(tc, 'Marta'), '.st')), 5000, 'the card: guardada, pendiente');
      assert.ok(/\bkept\b/.test(await card(tc, 'Marta').getAttribute('class')));
      const j = await journal(tc);
      assert.strictEqual(j.length, 1, 'one punch in the journal');
      assert.deepStrictEqual(Object.keys(j[0]).sort(), ['at', 'id', 'kind', 'name', 'staff_id', 'state', 'why'], 'person, kind, device time, client id: never a PIN');
      assert.deepStrictEqual([j[0].staff_id, j[0].kind, j[0].state], [STAFF.marta, 'in', 'pendiente']);
      await until(async () => ((await idbKept(tc)) || []).some((x) => x.id === j[0].id), 5000, 'the second copy');
      assert.strictEqual(sql(`select count(*) from clock_kept_punches`), '0', 'not in the system yet');
      // a reload while it still refuses: the kept punch is still there, the names say how to keep one
      await tc.reload({ waitUntil: 'domcontentloaded' });
      await until(async () => await tc.isVisible('#downCard'), 20000, 'the outage card after the reload');
      await until(async () => (await text(tc, '#downText')) === ES.downKept, 5000, 'it says the tablet keeps punches: ' + await text(tc, '#downText'));
      await until(async () => ES.cardIn.test(await text(card(tc, 'Marta'), '.st')), 5000, 'Marta still kept');
      await until(async () => (await text(card(tc, 'Luis'), '.st')) === ES.tapKeep, 5000, 'Luis: tap to keep');
      await card(tc, 'Luis').click();
      await tc.waitForSelector('#keptModal:not([hidden])', { timeout: 5000 });
      assert.ok(await tc.isHidden('#pinModal'), 'no PIN without the system');
      await tc.click('#kmIn');
      await until(async () => (await journal(tc)).length === 2, 5000, 'two in the journal');
      setFault(null);
      await tc.evaluate(() => loadClock());
      await until(async () => (await journal(tc)).length === 0, 30000, 'sent by itself');
      assert.strictEqual(sql(`select string_agg(staff_name || ':' || kind || ':' || via || ':' || cardinality(flags) || ':' || (abs(skew_s) <= 5), ',' order by arrived_at) from clock_kept_punches`),
                         'Marta:in:tableta:0:true,Luis:in:tableta:0:true', 'oldest first, unflagged, the clocks agree');
      assert.strictEqual(sql(`select count(*) from clock_kept_punches where id = '${j[0].id}' and device_at = '${j[0].at}'::timestamptz`), '1', 'the client id and the device time');
      assert.strictEqual(sql(`select count(*) from time_entries`), entries, 'nothing counts');
      await until(async () => ES.cardIn.test(await text(card(tc, 'Marta'), '.st')) && ES.cardIn.test(await text(card(tc, 'Luis'), '.st')), 10000, 'still pending, now from the system');
      await until(async () => (await tc.locator('#keptConfirmList .dtrow').count()) === 2, 10000, 'two people to confirm');
      noErrors(tc);
    }
  },
  {
    name: 'a repeat upload: the browser list lost and brought back by the second copy; an answer lost on the way leaves it in the journal; sent again it is «ya estaba» and stays one row',
    run: async ({ setFault, browser }) => {
      switchOn('hours');
      const tc = await clock(browser);
      await until(async () => (await tc.evaluate(() => keptMode())) === 'hours', 10000, 'the switch read');
      setFault(F402);
      await tc.evaluate(() => loadClock());
      await until(async () => await tc.isVisible('#downCard'), 30000, 'down');
      await card(tc, 'Luis').click();
      await tc.waitForSelector('#keptModal:not([hidden])', { timeout: 5000 });
      await tc.click('#kmIn');
      const j = await journal(tc);
      await until(async () => ((await idbKept(tc)) || []).some((x) => x.id === j[0].id), 5000, 'the second copy');
      // the browser loses its list: the copy brings it back after a reload
      await tc.evaluate(() => localStorage.removeItem('hg-time-kept'));
      await tc.reload({ waitUntil: 'domcontentloaded' });
      await until(async () => await tc.isVisible('#downCard'), 20000, 'down after the reload');
      await until(async () => ((await journal(tc)) || []).some((x) => x.id === j[0].id), 10000, 'brought back from the copy');
      await until(async () => ES.cardIn.test(await text(card(tc, 'Luis'), '.st')), 5000, 'Luis kept again');
      // the system does it, the answer never comes back (the page's own 30 s retry held back: this test sends it)
      await tc.evaluate(() => clearTimeout(clockRetry));
      setFault({ lost: true, match: /reloj_guardada_subir/ });
      const f = await tc.evaluate(() => keptFlush());
      assert.deepStrictEqual(f, { sent: 0, down: true }, 'no answer: it stays');
      assert.strictEqual((await journal(tc)).length, 1, 'still in the journal');
      assert.strictEqual(sql(`select count(*) from clock_kept_punches where id = '${j[0].id}'`), '1', 'but the system has it');
      const said = [];
      tc.on('response', async (r) => { if (/rpc\/reloj_guardada_subir/.test(r.url())) { try { said.push(await r.json()); } catch (e) {} } });
      setFault(null);
      const g = await tc.evaluate(() => keptFlush());
      assert.deepStrictEqual(g, { sent: 1, down: false });
      await until(() => said.length === 1, 5000, 'its answer');
      assert.strictEqual(said[0].ya_estaba, true, '«ya estaba»');
      assert.strictEqual(said[0].igual, true, 'the same punch');
      assert.strictEqual((await journal(tc)).length, 0, 'out of the journal');
      assert.strictEqual(sql(`select count(*) from clock_kept_punches`), '1', 'one row');
      await until(async () => ((await idbKept(tc)) || ['x']).length === 0, 5000, 'out of the copy too');
      noErrors(tc);
    }
  },
  {
    name: 'PIN confirmation: each person confirms their own kept punches with their PIN, «No es mía» says they are not theirs, a wrong PIN records nothing; a punch with a PIN while one waits is kept with it, already confirmed',
    run: async ({ browser }) => {
      switchOn('hours');
      kept(K(1), 'marta', 'in', `now() - interval '2 hours'`);
      kept(K(2), 'luis', 'in', `now() - interval '3 hours'`);
      const tc = await clock(browser);
      await until(async () => (await tc.locator('#keptConfirmList .dtrow').count()) === 2, 15000, 'two people to confirm');
      await until(async () => ES.cardIn.test(await text(card(tc, 'Marta'), '.st')), 5000, 'Marta: guardada, pendiente');
      await tc.locator('#keptConfirmList .dtrow', { hasText: 'Marta' }).locator('button').click();
      await tc.waitForSelector('#pinModal:not([hidden])');
      assert.strictEqual(await tc.locator('#pinList input').count(), 1, 'her punch');
      assert.strictEqual(await tc.locator('#pinList input:checked').count(), 0, 'nothing ticked beforehand');
      assert.ok(await tc.isVisible('#pinNotMine'));
      await typePin(tc, 'marta');
      await tc.click('#pinGo');
      await until(async () => (await text(tc, '#pinErr')) === ES.tickOne, 5000, 'tick it first: ' + await text(tc, '#pinErr'));
      assert.strictEqual(sql(`select count(*) from clock_kept_reviews where punch_id = '${K(1)}'`), '0', 'nothing recorded');
      await tc.locator('#pinList input').check();
      await tc.click('#pinGo');
      await until(async () => (await text(tc, '#toast')) === ES.confirmed('Marta'), 8000, 'confirmed: ' + await text(tc, '#toast'));
      assert.strictEqual(sql(`select action || ':' || by_name from clock_kept_reviews where punch_id = '${K(1)}'`), 'confirmada:Marta');
      await until(async () => (await tc.locator('#keptConfirmList .dtrow').count()) === 1, 8000, 'Luis still to confirm');
      await tc.locator('#keptConfirmList .dtrow', { hasText: 'Luis' }).locator('button').click();
      await tc.waitForSelector('#pinModal:not([hidden])');
      await tc.locator('#pinList input').check();
      for (const d of '9999') await tc.click(`#pinPad button[data-k="${d}"]`);
      await tc.click('#pinNotMine');
      await until(async () => (await text(tc, '#pinErr')) === ES.badPin, 8000, 'a wrong PIN: ' + await text(tc, '#pinErr'));
      assert.strictEqual(sql(`select count(*) from clock_kept_reviews where punch_id = '${K(2)}'`), '0', 'nothing recorded');
      await typePin(tc, 'luis');
      if (!(await tc.locator('#pinList input').isChecked())) await tc.locator('#pinList input').check();
      await tc.click('#pinNotMine');
      await until(async () => (await text(tc, '#toast')) === ES.notMine('Luis'), 8000, 'not his: ' + await text(tc, '#toast'));
      assert.strictEqual(sql(`select action || ':' || by_name from clock_kept_reviews where punch_id = '${K(2)}'`), 'negada:Luis');
      await until(async () => await tc.isHidden('#keptConfirm'), 8000, 'nobody left to confirm');
      // Marta punches with her PIN while her confirmed kept clock-in waits: her clock-out is kept with it, confirmed by the PIN
      await card(tc, 'Marta').click();
      await tc.waitForSelector('#pinModal:not([hidden])');
      await until(async () => (await text(tc, '#pinSub')) === ES.subOut, 5000, 'after a kept clock-in, a clock-out: ' + await text(tc, '#pinSub'));
      assert.ok(await tc.isHidden('#pinList') && await tc.isHidden('#pinNotMine'), 'a punch, not a confirmation');
      await typePin(tc, 'marta');
      await tc.click('#pinGo');
      await until(async () => (await text(tc, '#toast')) === ES.keptOutPin('Marta'), 8000, 'kept with a PIN: ' + await text(tc, '#toast'));
      assert.strictEqual(sql(`select p.kind || ':' || p.via || ':' || r.action || ':' || r.reason from clock_kept_punches p join clock_kept_reviews r on r.punch_id = p.id where p.staff_id = '${STAFF.marta}' and p.id <> '${K(1)}'`),
                         'out:pin:confirmada:PIN al marcar');
      assert.strictEqual(sql(`select count(*) from time_entries where staff_id = '${STAFF.marta}'`), '0', 'no shift until a manager approves');
      await until(async () => ES.cardOut.test(await text(card(tc, 'Marta'), '.st')), 8000, 'her card: the kept clock-out');
      assert.ok(tc.rpcs.includes('reloj_marcar') && !tc.rpcs.includes('clock_punch'), tc.rpcs.join(','));
      noErrors(tc);
    }
  },
  {
    name: 'a punch with a PIN whose answer is lost keeps its number: the copy the tablet keeps and a second tap within two minutes are answered «ya estaba», one clock-out in all',
    run: async ({ browser, setFault }) => {
      switchOn('hours');
      kept(K(61), 'marta', 'in', `now() - interval '2 hours'`); word(K(61), 'marta');
      const tc = await clock(browser);
      await until(async () => ES.cardIn.test(await text(card(tc, 'Marta'), '.st')), 15000, 'Marta: guardada, pendiente');
      await card(tc, 'Marta').click();
      await tc.waitForSelector('#pinModal:not([hidden])');
      await typePin(tc, 'marta');
      setFault({ lost: true, match: /rpc\/reloj_marcar/ });
      await tc.click('#pinGo');
      await tc.waitForSelector('#keptModal:not([hidden])', { timeout: 45000 });
      await until(async () => (await text(tc, '#kmSub')) === ES.kmUnknown, 5000, 'unknown: ' + await text(tc, '#kmSub'));
      const pinOut = sql(`select id from clock_kept_punches where via = 'pin'`);
      assert.ok(/^[0-9a-f-]{36}$/.test(pinOut), 'the system did save it: ' + pinOut);
      await tc.evaluate(() => clearTimeout(clockRetry));
      await tc.click('#kmOut');
      const j = await journal(tc);
      assert.deepStrictEqual([j.length, j[0].id, j[0].kind], [1, pinOut, 'out'], 'the copy keeps the punch\'s number');
      setFault(null);
      const g = await tc.evaluate(() => keptFlush());
      assert.deepStrictEqual(g, { sent: 1, down: false }, '«ya estaba»');
      assert.strictEqual(sql(`select count(*) from clock_kept_punches where staff_id = '${STAFF.marta}'`), '2', 'her clock-in and one clock-out');
      // a second tap at once (the person was not sure): the same punch again
      await tc.evaluate(() => loadClock());
      await until(async () => await tc.isHidden('#downCard'), 30000, 'back');
      await card(tc, 'Marta').click();
      await tc.waitForSelector('#pinModal:not([hidden])');
      await typePin(tc, 'marta');
      await tc.click('#pinGo');
      await until(async () => (await text(tc, '#toast')) === ES.keptOutPin('Marta'), 8000, 'the same clock-out: ' + await text(tc, '#toast'));
      assert.strictEqual(sql(`select count(*) from clock_kept_punches where staff_id = '${STAFF.marta}'`), '2', 'still one clock-out');
      assert.strictEqual(sql(`select count(*) from clock_kept_reviews where punch_id = '${pinOut}'`), '1', 'confirmed once');
      assert.strictEqual(sql(`select count(*) from time_entries`), '0', 'no shift');
      noErrors(tc);
    }
  },
  {
    name: 'the clock asks first: after a kept clock-in nobody confirmed, a punch with a PIN records nothing and asks «¿es suya?»; cancel: nothing; «No es mía»: an ordinary clock-in; OK (it is mine): its clock-out, kept with it',
    run: async ({ browser }) => {
      switchOn('hours');
      kept(K(41), 'marta', 'in', `now() - interval '2 hours'`);
      kept(K(42), 'luis', 'in', `now() - interval '3 hours'`);
      const tc = await clock(browser);
      await until(async () => ES.cardIn.test(await text(card(tc, 'Marta'), '.st')), 15000, 'Marta: guardada, pendiente');
      const ask = async (who, name) => {
        await card(tc, name).click();
        await tc.waitForSelector('#pinModal:not([hidden])');
        await until(async () => (await text(tc, '#pinSub')) === ES.subOut, 5000, 'after a kept clock-in, a clock-out: ' + await text(tc, '#pinSub'));
        await typePin(tc, who);
        await tc.click('#pinGo');
        await until(async () => ES.askIn.test(await text(tc, '#pinSub')), 8000, 'the question: ' + await text(tc, '#pinSub'));
        assert.ok(await tc.isVisible('#pinNotMine') && await tc.isHidden('#pinList'), '«No es mía», no list');
        assert.strictEqual(await tc.inputValue('#pinInput'), '', 'the PIN again');
      };
      await ask('marta', 'Marta');
      assert.strictEqual(sql(`select count(*) from clock_kept_reviews`), '0', 'nothing recorded: no word');
      assert.strictEqual(sql(`select count(*) from clock_kept_punches`), '2', 'no punch kept');
      assert.strictEqual(sql(`select count(*) from time_entries`), '0', 'no shift');
      await tc.click('#pinCancel');
      await until(async () => (await text(tc, '#toast')) === ES.nothing('Marta'), 5000, 'cancelled: ' + await text(tc, '#toast'));
      assert.strictEqual(sql(`select (select count(*) from clock_kept_reviews) + (select count(*) from time_entries)`), '0', 'still nothing');
      // «No es mía»: her word, and the punch is an ordinary clock-in
      await ask('marta', 'Marta');
      await typePin(tc, 'marta');
      await tc.click('#pinNotMine');
      await until(async () => ES.clockedIn('Marta').test(await text(tc, '#toast')), 8000, 'an ordinary clock-in: ' + await text(tc, '#toast'));
      assert.strictEqual(sql(`select action || ':' || by_name || ':' || reason from clock_kept_reviews where punch_id = '${K(41)}'`), 'negada:Marta:PIN de la persona, al marcar');
      assert.strictEqual(sql(`select count(*) from time_entries where staff_id = '${STAFF.marta}' and clock_out is null`), '1', 'her shift opened');
      await until(async () => /\bin\b/.test(await card(tc, 'Marta').getAttribute('class')), 10000, 'Marta on the clock');
      // OK: it is his, and the punch is its clock-out, kept with it for the manager
      await ask('luis', 'Luis');
      await typePin(tc, 'luis');
      await tc.click('#pinGo');
      await until(async () => (await text(tc, '#toast')) === ES.keptOutPin('Luis'), 8000, 'his clock-out, kept: ' + await text(tc, '#toast'));
      assert.strictEqual(sql(`select action from clock_kept_reviews where punch_id = '${K(42)}'`), 'confirmada');
      assert.strictEqual(sql(`select kind || ':' || via from clock_kept_punches where staff_id = '${STAFF.luis}' and id <> '${K(42)}'`), 'out:pin');
      assert.strictEqual(sql(`select count(*) from time_entries where staff_id = '${STAFF.luis}'`), '0', 'no shift until a manager approves');
      assert.ok(!tc.rpcs.includes('clock_punch'), tc.rpcs.join(','));
      noErrors(tc);
    }
  },
  {
    name: 'the approvals log with the switch off: a kept punch can only be rejected (no «Aprobar»); on again, a shift over 12 hours is approvable with a warning',
    run: async ({ browser }) => {
      sql(`insert into settings (key, value, updated_by) values ('clock_offline', '"hours"', 'prueba 470')`);   // no confirmation: off
      kept(K(51), 'marta', 'in', `date_trunc('minute', now()) - interval '14 hours'`); word(K(51), 'marta');
      kept(K(52), 'marta', 'out', `date_trunc('minute', now()) - interval '1 hour'`); word(K(52), 'marta');
      const pg = await page(browser, { login: 'cafe', lang: 'es' });
      await goto(pg, '/time');
      await until(async () => (await pg.locator('#staffGrid .scard').count()) >= 4, 15000, 'the team');
      await settle(pg);
      await openHours(pg);
      await until(async () => await pg.isVisible('#kpBlock'), 10000, 'the kept punches in the log');
      // read until lang.js has put the Spanish text (a single read can come before it: review 2026-12-10)
      await until(async () => (await text(pg, '#kpMode')) === ES.modeOff, 5000, 'mode: ' + await text(pg, '#kpMode'));
      const effect = (id) => pg.locator(`#kpList .kprow[data-id="${id}"] .dtl > .dts`).nth(1);
      await until(async () => ((await effect(K(51)).textContent()) || '').trim() === ES.effectOff, 5000, 'off: ' + await effect(K(51)).textContent());
      assert.strictEqual(await pg.locator('#kpList button', { hasText: /^Aprobar$/ }).count(), 0, 'no «Aprobar»');
      assert.ok(await pg.isHidden('#kpApprove'), 'no «Aprobar las seleccionadas»');
      assert.strictEqual(await pg.locator(`#kpList .kprow[data-id="${K(51)}"] button`, { hasText: /^Rechazar$/ }).count(), 1, 'rejecting, always');
      // on again (the accountant's confirmation recorded): approvable, with the warning
      switchOn('hours');
      await pg.evaluate(() => kpLoad());
      await until(async () => ES.long.test(((await effect(K(51)).textContent()) || '').replace(/\s+/g, ' ').trim()), 8000, 'the warning: ' + await effect(K(51)).textContent());
      assert.ok(await pg.isVisible('#kpApprove'));
      await pg.locator(`#kpList .kprow[data-id="${K(51)}"] button`, { hasText: /^Aprobar$/ }).click();
      await approveBox(pg);
      await until(async () => (await text(pg, '#kpMsg')) === 'Aprobadas: 2 · turnos: 1 · horas: 13.00', 10000, 'approved: ' + await text(pg, '#kpMsg'));
      assert.strictEqual(sql(`select count(*) from time_entries where staff_id = '${STAFF.marta}' and clock_out - clock_in = interval '13 hours'`), '1', 'its shift');
      noErrors(pg);
    }
  },
  {
    name: 'manager review in the approvals log: one pair approved (a shift with its hours, marked in Hours), the rest rejected together with a reason; Hours never counts a kept punch that was not approved',
    run: async ({ browser }) => {
      switchOn('hours');
      // all in the week Hours shows first; on a Monday before 07:00 (Costa Rica) they are last Sunday's, and Hours shows last week
      const monday = sql(`select extract(isodow from now() at time zone 'America/Costa_Rica') = 1 and extract(hour from now() at time zone 'America/Costa_Rica') < 7`) === 't';
      const base = monday ? `(cr_day_start(cr_today()) - interval '1 minute')` : `date_trunc('minute', now())`;
      kept(K(11), 'marta', 'in', `${base} - interval '5 hours'`); word(K(11), 'marta');
      kept(K(12), 'marta', 'out', `${base} - interval '1 hour'`); word(K(12), 'marta');
      kept(K(13), 'luis', 'in', `${base} - interval '6 hours'`); word(K(13), 'luis');
      kept(K(14), 'luis', 'out', `${base} - interval '2 hours'`);
      const pg = await page(browser, { login: 'cafe', lang: 'es' });
      await goto(pg, '/time');
      await until(async () => (await pg.locator('#staffGrid .scard').count()) >= 4, 15000, 'the team');
      await settle(pg);
      await openHours(pg);
      if (monday) await pg.click('#hoursView .tabs [data-range=lastweek]');
      await until(async () => await pg.isVisible('#kpBlock'), 10000, 'the kept punches in the log');
      await until(async () => (await text(pg, '#kpMode')) === ES.modeHours, 5000, 'mode: ' + await text(pg, '#kpMode'));
      assert.strictEqual(await pg.locator('#kpList .kprow').count(), 4);
      await until(async () => (await text(pg, `#kpList .kprow[data-id="${K(13)}"] .dts.bad`)) === ES.waitConfirm, 5000, 'Luis waits for his word: ' + await text(pg, `#kpList .kprow[data-id="${K(13)}"] .dts.bad`));
      assert.strictEqual(await pg.locator(`#kpList .kprow[data-id="${K(13)}"] button`, { hasText: /^Aprobar$/ }).count(), 0, 'nothing to approve there');
      const block = (name) => pg.locator('#hoursBody .stblock', { hasText: name });
      // before any review: listed under each person, never in the totals
      await until(async () => ES.waiting.test(await text(block('Luis'), '.kpwait')), 8000, 'Luis: waiting, not counted: ' + await text(block('Luis'), '.kpwait'));
      assert.strictEqual(await text(block('Luis'), '.tot'), '—');
      assert.strictEqual(await text(block('Marta'), '.tot'), '—');
      await pg.locator(`#kpList .kprow[data-id="${K(11)}"] button`, { hasText: /^Aprobar$/ }).click();
      await approveBox(pg);
      await until(async () => (await text(pg, '#kpMsg')) === ES.approved, 10000, 'approved: ' + await text(pg, '#kpMsg'));
      assert.strictEqual(sql(`select count(*) || ':' || bool_and(clock_in = (select device_at from clock_kept_punches where id = '${K(11)}'))::text || ':' || bool_and(clock_out = (select device_at from clock_kept_punches where id = '${K(12)}'))::text from time_entries where staff_id = '${STAFF.marta}'`),
                         '1:true:true', 'one shift, from the tablet\'s times');
      assert.strictEqual(sql(`select string_agg(action || ':' || counted || ':' || by_name, ',') from clock_kept_reviews where punch_id in ('${K(11)}', '${K(12)}') and action = 'aprobada'`), 'aprobada:true:Ana,aprobada:true:Ana');
      await until(async () => (await text(block('Marta'), '.shift .pill.kp')) === ES.fromKept, 10000, 'marked in Hours');
      assert.strictEqual(await text(block('Marta'), '.tot'), '4 h 00 m');
      await until(async () => (await pg.locator('#logBody .lrow', { hasText: 'Marcas guardadas aprobadas' }).count()) === 1, 8000, 'in the log');
      // a pick the list shows as not approvable is never sent to be approved
      const before = sql(`select count(*) from clock_kept_reviews`);
      await pg.locator(`#kpList .kpck[value="${K(13)}"]`).check();
      await pg.click('#kpApprove');
      await until(async () => (await text(pg, '#kpMsg')) === ES.noneApprovable, 5000, 'none approvable: ' + await text(pg, '#kpMsg'));
      assert.ok(await pg.isHidden('#lgApprove'), 'no PIN asked');
      assert.strictEqual(sql(`select count(*) from clock_kept_reviews`), before, 'nothing recorded');
      await pg.locator(`#kpList .kpck[value="${K(13)}"]`).uncheck();
      // the rest, together, with a reason
      await pg.check('#kpAll');
      await pg.click('#kpReject');
      await until(async () => (await text(pg, '#kpMsg')) === 'Escriba el motivo para rechazar.', 5000, 'a reason first');
      await pg.fill('#kpReason', 'no trabajó ese día');
      await pg.click('#kpReject');
      await approveBox(pg);
      await until(async () => (await text(pg, '#kpMsg')) === ES.rejected, 10000, 'rejected: ' + await text(pg, '#kpMsg'));
      assert.strictEqual(sql(`select string_agg(reason, ',') from clock_kept_reviews where action = 'rechazada'`), 'no trabajó ese día,no trabajó ese día');
      assert.strictEqual(sql(`select count(*) from audit_log where action = 'marcas_guardadas_rechazadas' and manager_name = 'Ana'`), '1');
      await until(async () => (await block('Luis').locator('.kpwait').count()) === 0, 10000, 'nothing waits for Luis');
      assert.strictEqual(await text(block('Luis'), '.tot'), '—', 'and nothing counts');
      assert.strictEqual(sql(`select count(*) from time_entries`), '1', 'one shift in all');
      await until(async () => (await pg.locator('#kpList .kpck').count()) === 0, 8000, 'nothing left to review');
      assert.strictEqual(await pg.locator('#kpList .kprow', { hasText: 'Decisión: rechazada' }).count(), 2, 'the two listed as rejected');
      noErrors(pg);
    }
  },
  {
    name: 'rolled back (reversion-0046.sql): the pages of version 6 are version 1; a tablet that was on sends its kept punch, the system does not take it, and the tablet lists it for the paper sheet; a punch with a PIN is clock_punch itself',
    run: async ({ browser }) => {
      switchOn('hours');
      // 0047 (version 7, the public site's reads) comes after 0046: reverted first (a reversal refuses while a later one is applied)
      for (const f of ['reversion-0047.sql', 'reversion-0046.sql']) {
        const r = spawnSync('psql', ['-X', '-q', '-v', 'ON_ERROR_STOP=1', '-d', process.env.CANOPY_E2E_DB, '-f', path.join(ROOT, 'supabase/tools', f)], { encoding: 'utf8' });
        assert.strictEqual(r.status, 0, 'the reversal ' + f + ': ' + r.stderr);
      }
      sql(`notify pgrst, 'reload schema'`);
      await new Promise((ok) => setTimeout(ok, 600));
      assert.strictEqual(sql(`select count(*) from pg_proc where proname ~ '^_?reloj_' and proname <> '_reloj_inmutable'`), '0', 'the functions are gone');
      const at = new Date(Date.now() - 3600000).toISOString();
      const tc = await page(browser, { login: 'cafe', lang: 'es', storage: {
        'hg-time-kept-mode': JSON.stringify({ modo: 'hours', at: Date.now() }),
        'hg-time-kept': JSON.stringify([{ id: K(31), staff_id: STAFF.luis, name: 'Luis', kind: 'in', at, why: 'sin conexión', state: 'pendiente' }]) } });
      tc.rpcs = [];
      tc.on('request', (q) => { const m = q.url().match(/\/rpc\/([a-z_]+)/); if (m) tc.rpcs.push(m[1]); });
      await goto(tc, '/time');
      await until(async () => (await tc.locator('#staffGrid .scard').count()) >= 4, 15000, 'the team');
      await until(async () => await tc.isVisible('#keptLeft'), 10000, 'the punch the system did not take');
      // the list is written in the English source and lang.js translates it right after: read until it has (a single early
      // read caught 'Luis · Clock-in at 20:47 · the switch is off' in the full run of 2026-12-10)
      await until(async () => {
        const s = await text(tc, '#keptLeftList');
        if (!/^Luis · Entrada a las (\S+ \d+ \S+ )?\d\d:\d\d · el interruptor está apagado$/.test(s)) throw new Error(s);
        return true;
      }, 5000, 'the punch for the paper sheet, in Spanish');
      assert.ok(await tc.isVisible('#keptLeftWho') && await tc.isHidden('#keptLeftDone'), 'a manager removes it');
      assert.deepStrictEqual(await keys(tc), ['hg-time-kept'], 'the switch is not remembered any more; the punch stays until it is on paper');
      assert.strictEqual((await journal(tc))[0].state, 'apagado');
      await until(async () => (await text(card(tc, 'Luis'), '.st')) === 'Fuera', 5000, 'the clock as in version 1: ' + await text(card(tc, 'Luis'), '.st'));
      assert.ok(await tc.isHidden('#keptConfirm'));
      await card(tc, 'Marta').click();
      await tc.waitForSelector('#pinModal:not([hidden])');
      await typePin(tc, 'marta');
      await tc.click('#pinGo');
      await until(async () => /\bin\b/.test(await card(tc, 'Marta').getAttribute('class')), 15000, 'Marta on the clock');
      assert.strictEqual(sql(`select count(*) from time_entries where staff_id = '${STAFF.marta}' and clock_out is null`), '1');
      assert.ok(tc.rpcs.includes('clock_punch') && !tc.rpcs.includes('reloj_marcar'), tc.rpcs.join(','));
      assert.strictEqual(sql(`select count(*) from clock_kept_punches`), '0', 'nothing taken');
      // the approvals log: nothing of version 6
      await openHours(tc);
      await until(async () => (await tc.locator('#hoursBody .stblock').count()) >= 4, 8000, 'the hours');
      await settle(tc);
      assert.ok(await tc.isHidden('#kpBlock'), 'no kept punches block');
      assert.strictEqual(await tc.locator('.kpwait').count(), 0);
      noErrors(tc);
    }
  },
  {
    name: 'the payroll\'s period view: the approved kept punches are in the hours, the waiting ones listed and not counted, an open shift whose clock-out is a kept punch named (it still stops the approval, as any open shift), and the period is approved with the kept punches waiting',
    run: async ({ browser }) => {
      switchOn('hours');
      sql(`insert into pay_periods (starts_on, ends_on, created_by) values (cr_today() - 8, cr_today() - 1, 'prueba 470')`);
      // Marta's pair approved three days ago (its shift), Luis's pair waiting
      kept(K(21), 'marta', 'in', `cr_day_start(cr_today() - 3) + interval '7 hours'`);
      kept(K(22), 'marta', 'out', `cr_day_start(cr_today() - 3) + interval '15 hours'`);
      sql(`insert into time_entries (id, staff_id, clock_in, clock_out) values ('46000000-0000-4000-8000-000000000001', '${STAFF.marta}', cr_day_start(cr_today() - 3) + interval '7 hours', cr_day_start(cr_today() - 3) + interval '15 hours')`);
      for (const id of [K(21), K(22)]) {
        word(id, 'marta');
        sql(`insert into clock_kept_reviews (punch_id, action, by_staff_id, by_name, mode, counted, entry_id, entry_was) values ('${id}', 'aprobada', '${STAFF.ana}', 'Ana', 'hours', true, '46000000-0000-4000-8000-000000000001', 'nuevo')`);
      }
      kept(K(23), 'luis', 'in', `cr_day_start(cr_today() - 2) + interval '7 hours'`); word(K(23), 'luis');
      kept(K(24), 'luis', 'out', `cr_day_start(cr_today() - 2) + interval '15 hours'`);
      // Ana's shift of the period still open, its clock-out a kept punch waiting: named, and the approval waits for it
      sql(`insert into time_entries (id, staff_id, clock_in) values ('46000000-0000-4000-8000-000000000002', '${STAFF.ana}', cr_day_start(cr_today() - 4) + interval '8 hours')`);
      kept(K(25), 'ana', 'out', `cr_day_start(cr_today() - 4) + interval '16 hours'`); word(K(25), 'ana');
      const own = await page(browser, { login: 'owner', aal: 'aal2', lang: 'es' });
      await goto(own, '/accounting');
      await own.waitForSelector('#appView:not([hidden])', { timeout: 15000 });
      await own.click('#tabs [data-view=payroll]');
      const row = (name) => own.locator('#tsTable tbody tr', { hasText: name });
      await until(async () => (await row('Marta').count()) === 1 && (await row('Luis').count()) === 1, 10000, 'both in the period');
      await until(async () => /^Marta 8 1 2 marcas guardadas aprobadas \(en las horas\)$/.test((await row('Marta').innerText()).replace(/\s+/g, ' ').trim()), 8000,
                  'Marta: ' + (await row('Marta').innerText()));
      await until(async () => /^Luis 0 0 2 marcas guardadas por revisar \(no cuentan\)$/.test((await row('Luis').innerText()).replace(/\s+/g, ' ').trim()), 8000,
                  'Luis: ' + (await row('Luis').innerText()));
      await until(async () => /1 turnos abiertos cuya salida es una marca guardada: revísela en Reloj de marcas o cierre el turno a mano/.test(await row('Ana').innerText()), 8000,
                  'Ana: ' + (await row('Ana').innerText()));
      own.onDialog = (d) => d.accept();
      assert.ok(await own.isVisible('#tsApprove'), 'the approval is offered');
      await own.click('#tsApprove');
      await until(async () => (await text(own, '#ppErr')) === 'Hay turnos sin salida: corríjalos primero en Reloj marcador.', 8000, 'an open shift stops it: ' + await text(own, '#ppErr'));
      assert.strictEqual(sql(`select status from pay_periods`), 'open');
      // a manager closes Ana's shift by hand in Hours (here, as the shift editor saves it); the kept clock-out stays for review
      sql(`update time_entries set clock_out = cr_day_start(cr_today() - 4) + interval '16 hours' where id = '46000000-0000-4000-8000-000000000002'`);
      await own.evaluate(() => loadPayroll());
      await until(async () => !/turnos abiertos/.test(await row('Ana').innerText()), 8000, 'no longer named: ' + (await row('Ana').innerText()));
      await own.click('#tsApprove');
      await until(() => sql(`select status from pay_periods`) === 'approved', 8000, 'approved with Luis\'s punches waiting');
      assert.strictEqual(sql(`select string_agg(staff_name || ' ' || hours, ', ' order by staff_name) from pay_period_hours`), 'Ana 8.00, Marta 8.00', 'only the approved hours, once');
      noErrors(own);
    }
  },
  {
    name: 'integration review 2026-12-09: a punch with a PIN while the open shift waits for its kept clock-out is kept, never a second open shift; rejecting that kept clock-out says the shift stays open; an approval does only what the list showed (a rejection on another device in between: nothing approved)',
    run: async ({ browser }) => {
      switchOn('hours');
      // Luis: on the clock in the system since 18 hours ago; his clock-out 10 hours ago was kept by the tablet, and confirmed
      sql(`insert into time_entries (staff_id, clock_in) values ('${STAFF.luis}', date_trunc('minute', now()) - interval '18 hours')`);
      kept(K(71), 'luis', 'out', `date_trunc('minute', now()) - interval '10 hours'`); word(K(71), 'luis');
      // Marta: kept clock-in 8 hours ago, clock-outs 4 hours and 1 hour ago, all confirmed
      kept(K(61), 'marta', 'in', `date_trunc('minute', now()) - interval '8 hours'`); word(K(61), 'marta');
      kept(K(62), 'marta', 'out', `date_trunc('minute', now()) - interval '4 hours'`); word(K(62), 'marta');
      kept(K(63), 'marta', 'out', `date_trunc('minute', now()) - interval '1 hour'`); word(K(63), 'marta');
      const tc = await clock(browser);
      await card(tc, 'Luis').click();
      await tc.waitForSelector('#pinModal:not([hidden])');
      await typePin(tc, 'luis');
      await tc.click('#pinGo');
      await until(async () => (await text(tc, '#toast')) === ES.keptInOpen('Luis'), 8000, 'kept: ' + await text(tc, '#toast'));
      assert.strictEqual(sql(`select count(*) || ':' || count(*) filter (where clock_out is null) from time_entries where staff_id = '${STAFF.luis}'`), '1:1', 'one shift, still open: never a second one');
      const pinIn = sql(`select id from clock_kept_punches where staff_id = '${STAFF.luis}' and via = 'pin' and kind = 'in'`);
      assert.ok(/^[0-9a-f-]{36}$/.test(pinIn), 'his clock-in kept with his PIN: ' + pinIn);
      assert.ok(tc.rpcs.includes('reloj_marcar') && !tc.rpcs.includes('clock_punch'), tc.rpcs.join(','));
      const pg = await page(browser, { login: 'cafe', lang: 'es' });
      await goto(pg, '/time');
      await until(async () => (await pg.locator('#staffGrid .scard').count()) >= 4, 15000, 'the team');
      await settle(pg);
      await openHours(pg);
      await until(async () => await pg.isVisible('#kpBlock'), 10000, 'the kept punches in the log');
      const effect = (id) => pg.locator(`#kpList .kprow[data-id="${id}"] .dtl > .dts`).nth(1);
      const eff = async (id) => ((await effect(id).textContent()) || '').replace(/\s+/g, ' ').trim();
      await until(async () => (await eff(pinIn)) === ES.waitOpen, 8000, 'his kept clock-in waits for the open shift: ' + await eff(pinIn));
      await until(async () => ES.shift4.test(await eff(K(61))), 8000, 'the list: a 4-hour shift: ' + await eff(K(61)));
      // another device rejects the 11:00-like clock-out in between; approving with what this list showed does nothing
      sql(`insert into clock_kept_reviews (punch_id, action, by_staff_id, by_name, reason, mode) values ('${K(62)}', 'rechazada', null, 'Dueño', 'no coincide', 'hours')`);
      await pg.locator(`#kpList .kprow[data-id="${K(61)}"] button`, { hasText: /^Aprobar$/ }).click();
      await approveBox(pg);
      await until(async () => (await text(pg, '#kpMsg')) === ES.staleNone, 10000, 'nothing approved: ' + await text(pg, '#kpMsg'));
      assert.strictEqual(sql(`select count(*) from time_entries where staff_id = '${STAFF.marta}'`), '0', 'no shift from a list that changed');
      assert.strictEqual(sql(`select count(*) from clock_kept_reviews where punch_id in ('${K(61)}', '${K(63)}') and action = 'aprobada'`), '0', 'the 1-hour-ago clock-out the list showed as not approvable: not approved');
      await until(async () => ES.shift7.test(await eff(K(61))), 8000, 'the list again: what approving does now: ' + await eff(K(61)));
      // Luis's kept clock-out rejected: the answer says his shift stays open (its clock-out by hand in Hours)
      await pg.fill('#kpReason', 'no coincide con la hoja');
      await pg.locator(`#kpList .kprow[data-id="${K(71)}"] button`, { hasText: /^Rechazar$/ }).click();
      await approveBox(pg);
      await until(async () => (await text(pg, '#kpMsg')) === ES.rejectOpen, 10000, 'still open: ' + await text(pg, '#kpMsg'));
      assert.strictEqual(sql(`select count(*) || ':' || count(*) filter (where clock_out is null) from time_entries where staff_id = '${STAFF.luis}'`), '1:1', 'his one shift, open: never closed with the wrong hours');
      noErrors(tc, pg);
    }
  }
];
