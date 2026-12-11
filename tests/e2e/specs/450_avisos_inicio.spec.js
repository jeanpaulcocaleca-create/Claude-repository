/* Version 4 «Avisos y respaldo a la vista» (migration 0044, docs/ACTIVACION-AVISOS.md): the owner's Home shows the
   backup in two parts, the database and the photos, each with its own dot and age (the database red after 50 h without
   a verified copy, whatever the photos say: never one green line hiding an old copy), and the usage estimate card.
   Without 0044 (before it is applied, or after supabase/tools/reversion-0044.sql) the card is the one before. */
'use strict';
const assert = require('assert');
const path = require('path');
const { spawnSync } = require('child_process');
const { page, goto, until, sql, ROOT } = require('../lib');

const ts = (h) => `to_char((now() - interval '${h} hours') at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')`;
const BASE_OK = `'base: verificada (12 tablas, 3456 filas; contenido idéntico en 12 tablas)'`;
function run(status, horas, prueba, detalle) {
  sql(`insert into canopy.backup_runs (source, status, started_at, finished_at, size_bytes, restore_test, detail)
       values ('cloud', '${status}', now() - interval '${horas} hours 10 minutes', now() - interval '${horas} hours',
               ${status === 'ok' ? 480000 : 'null'}, '${prueba}', ${detalle})`);
}
async function home(browser, lang) {
  const pg = await page(browser, { login: 'owner', aal: 'aal2', lang });
  await goto(pg, '/home');
  await until(async () => !(await pg.locator('#bkCard').isHidden()), 10000, 'backup card');
  return pg;
}
const text = (pg, sel) => pg.locator(sel).textContent();
async function says(pg, sel, want, what) {
  await until(async () => (await text(pg, sel)) === want, 5000, what + ': «' + want + '»');
}
const cls = async (pg, sel) => (await pg.locator(sel).getAttribute('class')).trim();

module.exports.tests = [
  {
    name: 'database verified 3 h ago, photos incomplete: two rows, the database green, the photos amber with the reason (Spanish)',
    run: async ({ browser }) => {
      run('ok', 3, 'passed', `${BASE_OK} || E'\\n' || 'fotos: incompletas (40 de 43; faltan 3: ya no está en Storage) · ' || ${ts(3.2)}`);
      const pg = await home(browser, 'es');
      assert.strictEqual(await cls(pg, '#bkCard'), 'card bkcard parts amber');
      await says(pg, '#bkTitle', 'El respaldo de las fotos necesita atención', 'title');
      assert.strictEqual(await cls(pg, '#bkBase'), 'bkrow green');
      await says(pg, '#bkBase .t', 'Base de datos · Última copia verificada · hace 3 h · prueba de restauración aprobada', 'database row');
      assert.strictEqual(await cls(pg, '#bkFotos'), 'bkrow amber');
      await says(pg, '#bkFotos .t', 'Fotos · copia incompleta · copiadas 40 de 43 · hace 3 h', 'photos row');
      assert.strictEqual(await text(pg, '#bkFotos .x'), ' · ya no está en Storage', 'the reason, as the backup noted it');
      assert.ok(await pg.locator('#bkParts').isVisible());
      assert.deepStrictEqual(pg.errors, []);
    }
  },
  {
    name: 'database copy 60 h old, photos complete 2 h ago: the card is red and the database row says so; the green photos row hides nothing',
    run: async ({ browser }) => {
      run('ok', 60, 'passed', `${BASE_OK} || E'\\n' || 'fotos: completas (43 de 43; 2 nuevas) · ' || ${ts(60.2)}`);
      run('failed', 2, 'skipped', `'base: falló en: volcar la base' || E'\\n' || 'fotos: completas (43 de 43; 1 nueva) · ' || ${ts(2.2)}`);
      let pg = await home(browser, 'en');
      assert.strictEqual(await cls(pg, '#bkCard'), 'card bkcard parts red');
      assert.strictEqual(await text(pg, '#bkTitle'), 'No verified backup in 2 days');
      assert.strictEqual(await text(pg, '#bkSub'), 'see docs/RESPALDOS.md');
      assert.strictEqual(await cls(pg, '#bkBase'), 'bkrow red');
      assert.strictEqual(await text(pg, '#bkBase .t'), 'Database · Last verified copy · 3 days ago · restore test passed · Last attempt failed · 2 h ago · 1 failed this week');
      assert.strictEqual(await text(pg, '#bkBase .x'), ' · falló en: volcar la base');
      assert.strictEqual(await cls(pg, '#bkFotos'), 'bkrow green');
      assert.strictEqual(await text(pg, '#bkFotos .t'), 'Photos · complete copy · copied 43 of 43 · 2 h ago');
      assert.deepStrictEqual(pg.errors, []);
      // and in Spanish
      pg = await home(browser, 'es');
      await says(pg, '#bkTitle', 'Sin respaldo verificado en 2 días', 'title in Spanish');
      await says(pg, '#bkBase .t', 'Base de datos · Última copia verificada · hace 3 días · prueba de restauración aprobada · El último intento falló · hace 2 h · 1 fallaron esta semana', 'database row in Spanish');
      await says(pg, '#bkFotos .t', 'Fotos · copia completa · copiadas 43 de 43 · hace 2 h', 'photos row in Spanish');
      assert.deepStrictEqual(pg.errors, []);
    }
  },
  {
    name: 'no backup recorded yet: «not running yet», no rows; the usage card says there is no reading yet',
    run: async ({ browser }) => {
      const pg = await home(browser, 'es');
      assert.strictEqual(await cls(pg, '#bkCard'), 'card bkcard parts red');
      await says(pg, '#bkTitle', 'Los respaldos todavía no están funcionando', 'title');
      await says(pg, '#bkSub', 'Configure el respaldo nocturno: vea docs/RESPALDOS.md.', 'detail');
      assert.ok(await pg.locator('#bkParts').isHidden(), 'no part rows');
      await until(async () => !(await pg.locator('#useCard').isHidden()), 5000, 'usage card');
      assert.strictEqual(await cls(pg, '#useCard'), 'card bkcard parts');
      await says(pg, '#useTitle', 'Consumo del plan gratuito', 'usage title');
      await says(pg, '#useSub', 'Todavía no hay lecturas · vea docs/ACTIVACION-AVISOS.md', 'usage detail');
      assert.deepStrictEqual(pg.errors, []);
    }
  },
  {
    name: 'a row of the old one-part backup: the database and «photos in the same copy», both with the copy\'s age',
    run: async ({ browser }) => {
      run('ok', 2, 'passed', `'respaldo completo'`);
      const pg = await home(browser, 'es');
      assert.strictEqual(await cls(pg, '#bkCard'), 'card bkcard parts green');
      await says(pg, '#bkTitle', 'Respaldos al día', 'title');
      assert.ok(await pg.locator('#bkSub').isHidden());
      await says(pg, '#bkBase .t', 'Base de datos · Última copia verificada · hace 2 h · prueba de restauración aprobada', 'database row');
      await says(pg, '#bkFotos .t', 'Fotos · en la misma copia que la base (respaldo de una parte) · hace 2 h', 'photos row');
      assert.strictEqual(await cls(pg, '#bkFotos'), 'bkrow green');
      assert.deepStrictEqual(pg.errors, []);
    }
  },
  {
    name: 'without 0044 (after supabase/tools/reversion-0044.sql): the card before, one line, and no usage card',
    run: async ({ browser }) => {
      run('ok', 2, 'passed', `'respaldo completo'`);
      // newest first: 0047 (version 7), 0046 (version 6) and 0045 (version 5) come after 0044 (each reversal refuses while a later migration is applied)
      for (const f of ['reversion-0047.sql', 'reversion-0046.sql', 'reversion-0045.sql', 'reversion-0044.sql']) {
        const r = spawnSync('psql', ['-X', '-q', '-v', 'ON_ERROR_STOP=1', '--single-transaction', '-d', process.env.CANOPY_E2E_DB,
          '-f', path.join(ROOT, 'supabase/tools', f)], { encoding: 'utf8' });
        assert.strictEqual(r.status, 0, 'the rollback ' + f + ' runs: ' + r.stderr);
      }
      const pg = await home(browser, 'es');
      await says(pg, '#bkTitle', 'Respaldos al día', 'title');
      await says(pg, '#bkSub', 'Última copia verificada · hace 2 h · prueba de restauración aprobada', 'the old detail line');
      assert.strictEqual(await cls(pg, '#bkCard'), 'card bkcard green');
      assert.ok(await pg.locator('#bkParts').isHidden(), 'no part rows');
      assert.ok(await pg.locator('#useCard').isHidden(), 'no usage card');
      assert.deepStrictEqual(pg.errors, []);
    }
  },
  {
    name: 'usage: a real failed reading (no pg_stat_statements here) is red with the reason; levels 90/50/below and «not available»; an old reading is amber',
    run: async ({ browser }) => {
      run('ok', 2, 'passed', `'respaldo completo'`);
      const got = JSON.parse(sql(`select canopy.consumo_tomar()`));
      let pg = await home(browser, 'en');
      await until(async () => !(await pg.locator('#useCard').isHidden()), 5000, 'usage card');
      if (got.estado === 'fallida') {
        assert.strictEqual(await cls(pg, '#useCard'), 'card bkcard parts red');
        assert.strictEqual(await text(pg, '#useTitle'), 'The usage reading failed');
        assert.ok((await text(pg, '#useWhy')).startsWith(' · ' + got.motivos[0]), 'the reason, as the reading noted it');
      }
      assert.match(await text(pg, '#useSub'), /^Last reading · less than an hour ago · traffic estimates not calibrated yet$/);
      // a reading with levels (the shape consumo_tomar writes)
      const it = (clave, tipo, porcentaje, nivel, dias, extra) => Object.assign({ clave, tipo, porcentaje, nivel, dias, disponible: true, cuenta: true, calibrada: tipo === 'tamano' }, extra || {});
      const resumen = { v: 1, medido_en: new Date().toISOString(), estado: 'ok', nivel: 90, calibrada: false, avisar: ['egreso'], motivos: [],
        items: [it('egreso_cache', 'ritmo', 12.4, 0, 250), it('egreso', 'ritmo', 92.3, 90, 4.4), it('registros', 'ritmo', 55, 50, 12),
                it('base', 'tamano', 0.4, 0, null), it('archivos', 'tamano', 3, 0, 900), it('disco', 'tamano', null, null, null, { disponible: false, motivo: 'sin permiso para leer el registro de cambios' })],
        rutas: [], mensaje: 'x' };
      sql(`insert into canopy.consumo_lecturas (medido_en, estado, nivel, resumen) values (now(), 'ok', 90, '${JSON.stringify(resumen).replace(/'/g, "''")}'::jsonb)`);
      await goto(pg, '/home');
      await until(async () => (await text(pg, '#useTitle')) === "Usage near the free plan's limit", 10000, 'the 90 % title');
      assert.strictEqual(await cls(pg, '#useCard'), 'card bkcard parts red');
      const rows = await pg.locator('#useRows .bkrow').evaluateAll((els) => els.map((e) => e.className.trim() + ' | ' + e.textContent));
      assert.deepStrictEqual(rows, [
        'bkrow green | Photos from the fast copy (Cached Egress) · 12 % of the free plan in 31 days · the whole quota lasts about 250 days · estimate not calibrated',
        'bkrow red | Other traffic (Egress) · 92 % of the free plan in 31 days · the whole quota lasts about 4 days · estimate not calibrated',
        'bkrow amber | Logged requests (Logs Ingest) · 55 % of the free plan in 31 days · the whole quota lasts about 12 days · estimate not calibrated',
        'bkrow green | Database (Database Size) · <1 % of the free plan',
        'bkrow green | Files (Storage Size) · 3 % of the free plan · full in about 900 days',
        'bkrow | Disk (Disk) · not available · sin permiso para leer el registro de cambios']);
      assert.deepStrictEqual(pg.errors, []);
      // in Spanish
      pg = await home(browser, 'es');
      await until(async () => (await text(pg, '#useTitle')) === 'El consumo está cerca del límite del plan gratuito', 10000, 'the 90 % title in Spanish');
      await says(pg, '#useRows .bkrow:nth-child(2) .t', 'Resto del tráfico (Egress) · 92 % del cupo gratuito en 31 días · el cupo entero dura unos 4 días · estimación sin calibrar', 'the 90 % row in Spanish');
      await says(pg, '#useSub', 'Última lectura · hace menos de una hora · estimaciones de tráfico todavía sin calibrar', 'usage detail in Spanish');
      // 20 hours without a reading: late (amber) though everything was below 50 %
      resumen.nivel = 0; resumen.items = resumen.items.slice(3); resumen.medido_en = new Date(Date.now() - 20 * 3600e3).toISOString(); resumen.calibrada = true;
      sql(`delete from canopy.consumo_lecturas`);   // test data only: the readings of this throw-away database
      sql(`insert into canopy.consumo_lecturas (medido_en, estado, nivel, resumen) values (now() - interval '20 hours', 'ok', 0, '${JSON.stringify(resumen).replace(/'/g, "''")}'::jsonb)`);
      await goto(pg, '/home');
      await until(async () => (await text(pg, '#useTitle')) === 'La lectura de consumo está atrasada', 10000, 'late reading');
      assert.strictEqual(await cls(pg, '#useCard'), 'card bkcard parts amber');
      await says(pg, '#useSub', 'Última lectura · hace 20 h · corre cada 6 h: vea docs/ACTIVACION-AVISOS.md', 'late reading detail');
      assert.deepStrictEqual(pg.errors, []);
    }
  },
  {
    name: 'usage (review 2026-12-09): a red row never sits under a green title; the worst day, the 12-month size, the files without a size and the notes are shown',
    run: async ({ browser }) => {
      run('ok', 2, 'passed', `'respaldo completo'`);
      const it = (clave, tipo, porcentaje, nivel, dias, extra) => Object.assign({ clave, tipo, porcentaje, nivel, dias, disponible: true, cuenta: true, calibrada: tipo === 'tamano' }, extra || {});
      // the reviewer's case: the uncalibrated photo traffic at 92 % while the reading's own level says 0 (as the first
      // version of 0044 wrote it): the headline follows the rows
      const resumen = { v: 1, medido_en: new Date().toISOString(), estado: 'ok', nivel: 0, calibrada: false, avisar: [], alerta: ['egreso_cache'],
        notas: ['3 archivos no tienen su tamaño anotado en Storage: la cifra de Archivos es un mínimo'], motivos: [],
        items: [it('egreso_cache', 'ritmo', 92.3, 90, 3.6, { base_ritmo: 'peor', dias_cupo: 3.4, dias_cupo_base: 'peor' }),
                it('egreso', 'ritmo', 10, 0, 300, { dias_cupo: 310, dias_cupo_base: 'hoy' }), it('registros', 'ritmo', 5, 0, 600),
                it('base', 'tamano', 20, 0, 400, { porcentaje_12_meses: 85.3 }), it('archivos', 'tamano', 3, 0, null, { minimo: true, sin_tamano: 3 }),
                it('disco', 'tamano', 10, 0, null)],
        rutas: [], mensaje: 'x' };
      sql(`delete from canopy.consumo_lecturas`);   // test data only: the readings of this throw-away database
      sql(`insert into canopy.consumo_lecturas (medido_en, estado, nivel, resumen) values (now(), 'ok', 0, '${JSON.stringify(resumen).replace(/'/g, "''")}'::jsonb)`);
      let pg = await home(browser, 'en');
      await until(async () => (await text(pg, '#useTitle')) === "Usage near the free plan's limit", 10000, 'the red title from the 92 % row');
      assert.strictEqual(await cls(pg, '#useCard'), 'card bkcard parts red');
      const rows = await pg.locator('#useRows .bkrow').evaluateAll((els) => els.map((e) => e.className.trim() + ' | ' + e.textContent));
      assert.deepStrictEqual(rows, [
        'bkrow red | Photos from the fast copy (Cached Egress) · 92 % of the free plan in 31 days · at the rate of the worst day of the last 14 · the whole quota lasts about 4 days · worst day: the quota lasts 3 days (45 or more to return to the free plan) · estimate not calibrated',
        "bkrow green | Other traffic (Egress) · 10 % of the free plan in 31 days · the whole quota lasts about 300 days · today's rate: the quota lasts 310 days (45 or more to return to the free plan) · estimate not calibrated",
        'bkrow green | Logged requests (Logs Ingest) · 5 % of the free plan in 31 days · the whole quota lasts about 600 days · estimate not calibrated',
        'bkrow green | Database (Database Size) · 20 % of the free plan · full in about 400 days · in 12 months: 85 % (80 % or less to return to the free plan)',
        'bkrow amber | Files (Storage Size) · 3 % of the free plan · a minimum: 3 files without a size noted in Storage',
        'bkrow green | Disk (Disk) · 10 % of the free plan']);
      // the notes are the reading's own words (Spanish, never translated); the label before them is the page's, in English
      // with its Spanish in lang.js (review 2026-12-09: a literal «Nota:» showed in the English view)
      const NOTE = ' · Note: 3 archivos no tienen su tamaño anotado en Storage: la cifra de Archivos es un mínimo';
      const line = async () => pg.locator('#useCard .bkbody > .s').textContent();
      assert.ok((await line()).endsWith(NOTE) && !/Nota/.test(await line()), 'the English line ends with its note: ' + await line());
      assert.deepStrictEqual(pg.errors, []);
      pg = await home(browser, 'es');
      await until(async () => (await line()).endsWith(NOTE.replace('Note:', 'Nota:')), 10000, 'the note in Spanish: ' + await line());
      await until(async () => (await text(pg, '#useTitle')) === 'El consumo está cerca del límite del plan gratuito', 10000, 'the red title in Spanish');
      await says(pg, '#useRows .bkrow:nth-child(1) .t', 'Fotos desde la copia rápida (Cached Egress) · 92 % del cupo gratuito en 31 días · al ritmo del peor día de los últimos 14 · el cupo entero dura unos 4 días · peor día: el cupo dura 3 días (45 o más para volver al plan gratuito) · estimación sin calibrar', 'the worst day in Spanish');
      await says(pg, '#useRows .bkrow:nth-child(2) .t', 'Resto del tráfico (Egress) · 10 % del cupo gratuito en 31 días · el cupo entero dura unos 300 días · ritmo de hoy: el cupo dura 310 días (45 o más para volver al plan gratuito) · estimación sin calibrar', "today's rate in Spanish");
      await says(pg, '#useRows .bkrow:nth-child(4) .t', 'Base de datos (Database Size) · 20 % del cupo gratuito · lleno en unos 400 días · en 12 meses: 85 % (80 % o menos para volver al plan gratuito)', 'the 12-month size in Spanish');
      await says(pg, '#useRows .bkrow:nth-child(5) .t', 'Archivos (Storage Size) · 3 % del cupo gratuito · un mínimo: 3 archivos sin tamaño anotado en Storage', 'the minimum in Spanish');
      assert.deepStrictEqual(pg.errors, []);
    }
  }
];
