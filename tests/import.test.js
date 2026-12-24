// Tests Plan-Import aus Text (impText in index.html). Start: node tests/import.test.js
const path = require('path');
const { chromium } = require('playwright');
const assert = require('assert');
const T = [];
const test = (name, fn) => T.push([name, fn]);
const run = (p, t) => p.evaluate(t => impText(t).map(d => [d.wd, d.items.map(i => [i.ex, i.sets, i.reps])]), t);

test('Komma-Liste mit Tag und Doppelpunkt', async p => {
  const r = await run(p, 'Montag: Kniebeuge 3x8, Bankdrücken 3x10, Rudern 3x10\nMittwoch: Kreuzheben 3x5, Schulterdrücken 3x8');
  assert.strictEqual(r.length, 2); assert.deepStrictEqual(r.map(d => d[0]), [1, 3]);
  assert.deepStrictEqual(r.map(d => d[1].length), [3, 2]);
  assert.ok(r[0][1].every(i => i[0]), JSON.stringify(r));
});
test('Komma-Liste ohne Doppelpunkt und ohne Sätze', async p => {
  const r = await run(p, 'Montag Kniebeuge, Bankdrücken, Rudern');
  assert.strictEqual(r.length, 1); assert.strictEqual(r[0][0], 1); assert.strictEqual(r[0][1].length, 3, JSON.stringify(r));
});
test('Dezimal-Komma bleibt eine Übung', async p => {
  const r = await run(p, 'Tag A\nKniebeuge 3x8 62,5 kg\nBankdrücken 3x10');
  assert.strictEqual(r.length, 1); assert.strictEqual(r[0][1].length, 2, JSON.stringify(r));
});
test('Zeilen-Liste wie bisher', async p => {
  const r = await run(p, 'Push\n- Bankdrücken 4x8\n- Schulterdrücken 3x10\nPull\n- Klimmzüge 3x8');
  assert.deepStrictEqual(r.map(d => d[1].length), [2, 1]);
});

(async () => {
  const b = await chromium.launch(); let fail = 0;
  for (const [name, fn] of T) {
    const p = await b.newPage();
    await p.route(/^https?:/, r => r.abort());
    await p.goto('file://' + path.resolve(__dirname, '../index.html'));
    await p.waitForFunction(() => typeof impText === 'function' && typeof renderToday === 'function');
    try { await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', e.message.split('\n').slice(0, 4).join(' | ')); }
    await p.close();
  }
  await b.close(); console.log(`${T.length - fail}/${T.length} bestanden`); process.exit(fail ? 1 : 0);
})();
