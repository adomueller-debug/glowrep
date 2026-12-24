// Tests „Übung tauschen mitten in der Übung“ (swapKeepDone in index.html). Start: node tests/tauschen.test.js
const path = require('path');
const { chromium } = require('playwright');
const assert = require('assert');
const T = [];
const test = (name, fn) => T.push([name, fn]);
const setup = () => { S.sessions = {}; window.K = Object.keys(DAYS)[0]; window.D = today(); window.SS = sess(sidFor(D, K), K, D, true); window.IT = itemFor(K, 0, D); };

test('mit erledigten Sätzen: alte Übung bleibt, neue folgt mit dem Rest', async p => {
  const r = await p.evaluate(() => { SS.ex = { [IT.ex]: [{ kg: 20, reps: 8, d: 1 }, { kg: 20, reps: 8, d: 1 }] }; const n = dayItems(K, D).length, ok = swapKeepDone(SS, K, D, 0, 'legpress'), O = dayOrder(K, D, SS);
    return [ok, dayItems(K, D).length - n, itemFor(K, O[0], D).ex === IT.ex, slotVal(SS.nset, K, O[0]), itemFor(K, O[1], D).ex, slotVal(SS.nset, K, O[1]) + 2 === IT.sets]; });
  assert.deepStrictEqual(r, [true, 1, true, 2, 'legpress', true]);
});
test('ohne erledigte Sätze: normales Tauschen', async p => {
  const r = await p.evaluate(() => swapKeepDone(SS, K, D, 0, 'legpress'));
  assert.strictEqual(r, false);
});
test('nur Aufwärmsatz erledigt: normales Tauschen', async p => {
  const r = await p.evaluate(() => { SS.ex = { [IT.ex]: [{ kg: 10, reps: 10, d: 1, w: 1 }] }; return swapKeepDone(SS, K, D, 0, 'legpress'); });
  assert.strictEqual(r, false);
});

(async () => {
  const b = await chromium.launch(); let fail = 0;
  for (const [name, fn] of T) {
    const p = await b.newPage();
    await p.route(/^https?:/, r => r.abort());
    await p.goto('file://' + path.resolve(__dirname, '../index.html'));
    await p.waitForFunction(() => typeof renderToday === 'function');
    await p.evaluate(setup);
    try { await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', e.message.split('\n').slice(0, 4).join(' | ')); }
    await p.close();
  }
  await b.close(); console.log(`${T.length - fail}/${T.length} bestanden`); process.exit(fail ? 1 : 0);
})();
