/* lint: supabase-js 2.49.1 is served from the site itself (website/vendor/supabase-js-2.49.1/), byte for byte the UMD
   files of the npm package, so the café's pages no longer depend on a CDN at load (version 1, «La Caja sigue vendiendo»).
   1) the vendored files have the pinned SHA-256 (checked on 2026-12-08 against the registry's tarball, whose sha512 is the
      integrity tests/e2e/package-lock.json pins);
   2) when the test dependencies are installed, they are the same bytes as tests/e2e/node_modules' copy of 2.49.1;
   3) package-lock.json still pins 2.49.1 with that integrity;
   4) every page that loads supabase-js loads the vendored file, and none loads it from the internet. */
'use strict';
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const ROOT = path.resolve(__dirname, '../..');
const DIR = 'website/vendor/supabase-js-2.49.1';
const PIN = {
  'supabase.js': 'fcbf015d9a51eb5f481bcbf4248fdf9d61401d6317d08a9fb09af7d71896a395',
  '591.supabase.js': '9c305b77dab63dd79eb96efab9069366fb2255bd8731d6b862287558d2560406'
};
const INTEGRITY = 'sha512-lKaptKQB5/juEF5+jzmBeZlz69MdHZuxf+0f50NwhL+IE//m4ZnOeWlsKRjjsM0fVayZiQKqLvYdBn0RLkhGiQ==';
const bad = [];
const sha = (b) => crypto.createHash('sha256').update(b).digest('hex');

for (const f of Object.keys(PIN)) {
  const p = path.join(ROOT, DIR, f);
  if (!fs.existsSync(p)) { bad.push(DIR + '/' + f + ' is missing'); continue; }
  const b = fs.readFileSync(p);
  if (sha(b) !== PIN[f]) bad.push(DIR + '/' + f + ' is not the npm package\'s file (sha256 ' + sha(b) + ')');
  const nm = path.join(ROOT, 'tests/e2e/node_modules/@supabase/supabase-js');
  if (fs.existsSync(path.join(nm, 'package.json'))) {
    const v = JSON.parse(fs.readFileSync(path.join(nm, 'package.json'), 'utf8')).version;
    if (v !== '2.49.1') bad.push('tests/e2e/node_modules has supabase-js ' + v + ', not 2.49.1');
    else if (!b.equals(fs.readFileSync(path.join(nm, 'dist/umd', f)))) bad.push(DIR + '/' + f + ' differs byte for byte from tests/e2e/node_modules');
  }
}
const lock = JSON.parse(fs.readFileSync(path.join(ROOT, 'tests/e2e/package-lock.json'), 'utf8'));
const ent = (lock.packages || {})['node_modules/@supabase/supabase-js'] || {};
if (ent.version !== '2.49.1' || ent.integrity !== INTEGRITY) bad.push('tests/e2e/package-lock.json no longer pins supabase-js 2.49.1 with the checked integrity');

const want = '<script src="vendor/supabase-js-2.49.1/supabase.js"></script>';
for (const f of fs.readdirSync(path.join(ROOT, 'website')).filter((x) => /\.html$/.test(x))) {
  const s = fs.readFileSync(path.join(ROOT, 'website', f), 'utf8');
  if (/supabase-js@|supabase\.min\.js|cdn\.jsdelivr\.net/.test(s)) bad.push('website/' + f + ' loads supabase-js from the internet');
  if (/window\.supabase|supabase\.js/.test(s) && s.indexOf(want) < 0) bad.push('website/' + f + ' uses supabase-js without the vendored file');
}
if (bad.length) { console.error('vendored supabase-js:\n  ' + bad.join('\n  ')); process.exit(1); }
