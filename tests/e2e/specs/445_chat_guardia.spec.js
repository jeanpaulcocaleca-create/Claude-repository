/* Migration 0043: the guard on the home page's question log (public.chat_questions), seen from the PUBLISHED home page,
   unchanged. The page posts each chat question anonymously and never reads the answer: with the guard a question over a
   cap is simply not kept (the API answers 201 and stores nothing), and any other refusal (400 for a question too long,
   402 like the November outage, no answer at all) leaves the visitor's chat exactly as it was. Each question here waits
   for its post's answer before the next one, so none arrives in the same instant as another. */
'use strict';
const assert = require('assert');
const { page, goto, until, sql } = require('../lib');

async function openChat(browser, lang) {
  const pg = await page(browser, { lang: lang || 'en', viewport: { width: 1280, height: 860 } });
  pg.posts = [];
  pg.on('response', (r) => { if (/\/rest\/v1\/chat_questions/.test(r.url()) && r.request().method() === 'POST') pg.posts.push(r.status()); });
  pg.on('requestfailed', (r) => { if (/\/rest\/v1\/chat_questions/.test(r.url())) pg.posts.push('failed'); });
  await goto(pg, '/');
  await pg.click('#chatFab');
  await until(() => pg.isVisible('#chatInput'), 8000, 'the chat opened');
  return pg;
}
/* one question typed and sent; the guide's answer shown; its post answered (or failed) */
async function ask(pg, text) {
  const bots = await pg.locator('#chatLog .msg.bot').count(), posts = pg.posts.length;
  await pg.fill('#chatInput', text);
  await pg.press('#chatInput', 'Enter');
  await until(async () => (await pg.locator('#chatLog .msg.bot').count()) > bots, 8000, 'the guide answered «' + text + '»');
  await until(() => pg.posts.length > posts, 8000, 'the question was posted');
  return pg.locator('#chatLog .msg.bot').last().textContent();
}
const kept = () => Number(sql('select count(*) from public.chat_questions'));

module.exports.tests = [
  {
    name: 'C1: 25 questions in a minute from five visits: the guide answers every one, the page shows no error, the log keeps 20',
    run: async ({ browser }) => {
      sql('delete from public.chat_questions');
      /* five visitors, five questions each (one visit alone stops at 20 an hour by 0028's own guard) */
      const pages = [];
      for (let v = 1; v <= 5; v++) pages.push(await openChat(browser, 'en'));
      for (let i = 1; i <= 5; i++) {
        for (let v = 0; v < 5; v++) {
          const a = await ask(pages[v], 'What are your hours? (visit ' + (v + 1) + ', question ' + i + ')');
          assert.ok(/6|open|hour/i.test(a), 'answered with the hours: ' + a);
        }
      }
      const posts = [].concat(...pages.map((p) => p.posts));
      assert.strictEqual(posts.length, 25);
      assert.deepStrictEqual([...new Set(posts)], [201], 'every post answered 201: kept or not, the page is told nothing else');
      assert.strictEqual(kept(), 20, 'the log keeps 20 questions a minute for all the visitors together');
      assert.strictEqual(sql("select count(distinct session) || ' ' || string_agg(distinct matched, ',') from public.chat_questions"), '5 hours',
                         'from the five visits, as the page sent them');
      for (const p of pages) {
        assert.strictEqual(await p.locator('#chatLog .msg.me').count(), 5, 'every question stays on the screen');
        assert.ok(await p.isVisible('#chatInput'), 'the chat stays open and ready');
        assert.deepStrictEqual(p.errors, []);
        assert.strictEqual(p.supabaseHits, 0);
      }
    }
  },
  {
    name: 'C2: the log is full (20 000): nothing new is kept and the guide answers as always, in Spanish too',
    run: async ({ browser }) => {
      sql(`set session_replication_role = replica;
           insert into public.chat_questions (message, lang, session, asked_at)
             select 'pregunta guardada ' || g, 'es', 'semilla-' || g, now() - interval '5 days' from generate_series(1, 20000) g`);
      const pg = await openChat(browser, 'es');
      const a1 = await ask(pg, '¿Cuál es el horario?');
      const a2 = await ask(pg, '¿Cómo llego?');
      assert.ok(a1 && a2 && a1 !== a2, 'two answers: ' + a1 + ' / ' + a2);
      assert.deepStrictEqual(pg.posts, [201, 201]);
      assert.strictEqual(kept(), 20000, 'nothing new kept');
      assert.deepStrictEqual(pg.errors, []);
    }
  },
  {
    name: 'C3: any other refusal (a 400 for a question too long, a 402 like the November outage, no answer): the chat goes on',
    run: async ({ browser }) => {
      sql('delete from public.chat_questions');
      const pg = await openChat(browser, 'en');
      /* the API's own answer to a question too long (the page never sends one: it cuts at 300 letters) */
      const status = await pg.evaluate(async () => (await fetch(HG_CONFIG.url + '/rest/v1/chat_questions', {
        method: 'POST', body: JSON.stringify({ message: 'x'.repeat(301), session: 'demasiado' }),
        headers: { apikey: HG_CONFIG.key, Authorization: 'Bearer ' + HG_CONFIG.key, 'Content-Type': 'application/json', Prefer: 'return=minimal' }
      })).status);
      assert.strictEqual(status, 400, 'a question too long is refused by the API');
      await ask(pg, 'How do I get there?');
      /* the same refusals forced on the page's own posts */
      for (const how of [400, 402, 'abort']) {
        await pg.route(/\/rest\/v1\/chat_questions/, (r) => how === 'abort' ? r.abort()
          : r.fulfill({ status: how, contentType: 'application/json', body: JSON.stringify({ code: String(how), message: 'refused by the test' }) }));
        const a = await ask(pg, 'What is the Adventure Box? (' + how + ')');
        assert.ok(/adventure/i.test(a), 'answered under a ' + how + ': ' + a);
        await pg.unroute(/\/rest\/v1\/chat_questions/);
      }
      const a = await ask(pg, 'Where can I see a quetzal?');
      assert.ok(/quetzal/i.test(a), 'and after them, as before: ' + a);
      assert.deepStrictEqual(pg.posts, [400, 201, 400, 402, 'failed', 201], 'what was answered, in order (the first, the test\'s own post)');
      assert.strictEqual(kept(), 2, 'the two the API accepted');
      assert.deepStrictEqual(pg.errors, []);
    }
  }
];
