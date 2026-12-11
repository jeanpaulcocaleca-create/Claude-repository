/* Devices after a release reload themselves only between sales; PINs are never kept on screen or in memory. */
'use strict';
const assert = require('assert');
const { page, goto, until, sql, openRegister, STAFF, PINS } = require('../lib');

module.exports.tests = [
  {
    name: 'after a release the POS waits for the sale in progress, then reloads to the new version',
    run: async ({ browser, setRelease }) => {
      openRegister();
      // the open page is build b1; the site now says b2 is published
      setRelease({ served: 'b1', published: 'b2' });
      const pg = await page(browser, { login: 'cafe', lang: 'en' });
      await goto(pg, '/pos');
      await pg.waitForSelector('.pbtn', { timeout: 15000 });
      assert.strictEqual(await pg.evaluate(() => HG_VERSION.build), 'b1');

      await pg.locator('.pbtn').first().click();
      await pg.evaluate(async () => { HG_VERSION.quietMs = 0; await HG_VERSION.check(); });
      assert.strictEqual(await pg.locator('#netChip').textContent(), 'update ready', 'the staff sees that an update is waiting');
      assert.strictEqual(await pg.evaluate(() => HG_VERSION.tick()), false, 'no reload with a sale on the screen');

      await pg.click('[data-pay="card"]');
      if (await pg.locator('#numModal:not([hidden])').count()) await pg.click('#numNone');
      await until(() => sql(`select count(*) from orders where payment_method = 'card'`) === '1', 10000, 'sale saved');
      await until(async () => pg.evaluate(() => { try { return HG_VERSION.tick(); } catch (e) { return false; } }).catch(() => true), 10000, 'reload once safe');
      await until(async () => /v=b2/.test(pg.url()), 10000, 'new address');
      await pg.waitForSelector('.pbtn', { timeout: 15000 });
      assert.strictEqual(await pg.evaluate(() => HG_VERSION.build), 'b2', 'the new version is running');
      assert.strictEqual(sql(`select count(*) from orders`), '1', 'the sale was saved once');
    }
  },
  {
    name: 'a development copy never reloads itself',
    run: async ({ browser }) => {
      openRegister();
      const pg = await page(browser, { login: 'cafe', lang: 'en' });
      await pg.route(/\/version\.json/, (route) => route.fulfill({ contentType: 'application/json', body: '{"build":"b2"}' }));
      await goto(pg, '/pos');
      await pg.waitForSelector('.pbtn', { timeout: 15000 });
      assert.strictEqual(await pg.evaluate(() => typeof HG_VERSION.check), 'function');
      assert.strictEqual(await pg.evaluate(() => HG_VERSION.pending), null);
      assert.strictEqual(await pg.locator('#netChip').textContent(), 'online');
    }
  },
  {
    name: 'the time clock shows a team member their hours without keeping their PIN',
    run: async ({ browser }) => {
      /* the shift's times end in the PIN's digits (….5284 s): the server's rows can hold those digits by chance (a time, an
         id, the session's clock), which is not the page keeping the PIN */
      sql(`insert into time_entries (staff_id, clock_in, clock_out) values ('${STAFF.luis}', date_trunc('second', now()) - interval '5 hours' + interval '0.${PINS.luis} seconds',
                                                                           date_trunc('second', now()) - interval '1 hour' + interval '0.${PINS.luis} seconds')`);
      const pg = await page(browser, { login: 'cafe', lang: 'en' });
      await goto(pg, '/time');
      await pg.click('#tabHours');
      await pg.waitForSelector('#hoursPinModal:not([hidden])', { timeout: 10000 });
      await pg.selectOption('#hpWho', STAFF.luis);
      await pg.fill('#hpPin', PINS.luis);
      const answer = pg.waitForResponse((r) => /\/rest\/v1\/rpc\/hours_for/.test(r.url()), { timeout: 10000 });
      const t0 = Date.now();
      await pg.click('#hoursPinForm button[type=submit]');
      const sent = await (await answer).json();
      await until(async () => pg.locator('#hoursPinModal').isHidden(), 8000, 'PIN accepted');
      const auth = await pg.evaluate(() => window.hoursAuth);
      assert.ok(auth && Array.isArray(auth.entries) && auth.entries.length >= 1, 'the hours are kept');
      assert.ok(JSON.stringify(auth.entries).indexOf(PINS.luis) > -1, 'the server\'s rows carry the PIN\'s digits (the case the check must tell apart)');
      /* what is kept is exactly the person, the 15 minutes and the server's rows as they came: no other field, nothing
         added to a row; the PIN is then looked for in all the page put there itself (the server's rows and the clock
         carry digits of their own) */
      assert.deepStrictEqual(Object.keys(auth).sort(), ['entries', 'id', 'until'], 'only the person, the time limit and the hours');
      assert.strictEqual(auth.id, STAFF.luis);
      assert.ok(typeof auth.until === 'number' && auth.until >= t0 + 15 * 60000 && auth.until <= Date.now() + 15 * 60000, 'kept 15 minutes: ' + auth.until);
      assert.deepStrictEqual(auth.entries, sent.entries, 'the hours exactly as the server sent them');
      const own = JSON.stringify(Object.assign({}, auth, { until: 'the clock', entries: auth.entries.map(() => 'a row of the server') }));
      assert.ok(own.indexOf(PINS.luis) === -1, 'the PIN is not kept in memory: ' + own);
      assert.strictEqual(await pg.locator('#hpPin').inputValue(), '', 'nor left in the box');
      assert.deepStrictEqual(pg.errors, []);
    }
  }
];
