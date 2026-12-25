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

// „Art“ oder Gerät in der Übungsansicht wechseln: löst genau das aus, was die iPhone-App macht (Auswahl + change)
const pickVar = async (p, key, idx, id) => p.evaluate(([key, idx, id]) => {
  SH.day = key; SH.idx = idx; SH.warm = null; SH.pick = false; renderSheet(); showSheet();
  const el = document.querySelector('#sheet select[data-var]'); el.value = id; el.dispatchEvent(new Event('change', { bubbles: true }));
  const it = itemFor(SH.day, SH.idx, curDate());
  return { ex: it.ex, fig: document.querySelector('#stage').dataset.fx || document.querySelector('#stage svg').dataset.fx, sel: document.querySelector('#sheet select[data-var]').value, name: document.querySelector('#sheet .ex-name').textContent === EX[id].n };
}, [key, idx, id]);
const freeDay = p => p.evaluate(() => { const d = today(); S.profile.ovr = { [d]: FREE }; const s = sess(sidFor(d, FREE), FREE, d, true); s.today = { title: 'Ganzkörper ohne Geräte', from: '', min: 30, items: [{ ex: 'inclinepush', type: 'bw', sets: 3, reps: '10–15', rir: '2', rest: 60 }, { ex: 'airsquat', type: 'bw', sets: 3, reps: '12', rir: '2', rest: 60 }] }; return FREE; });
const all = id => ({ ex: id, fig: id, sel: id, name: true });

test('Art wechseln am Tag ohne Plan (Urlaub, Heute anders): Figur, Name und Muskeln wechseln mit (Jonas 2026-12-25)', async p => {
  const F = await freeDay(p);
  for (const id of ['diamondpush', 'kneepush', 'inclinepush']) assert.deepStrictEqual(await pickVar(p, F, 0, id), all(id));
});
test('Art wechseln an einer hinzugefügten Übung, auch zweimal', async p => {
  const F = await freeDay(p); const i = await p.evaluate(F => { const s = S.sessions[sidFor(today(), F)]; s.add = ['pushup']; s.today.items.shift(); return dayItems(F).length - 1; }, F);
  assert.deepStrictEqual(await pickVar(p, F, i, 'diamondpush'), all('diamondpush'));
  assert.deepStrictEqual(await pickVar(p, F, i, 'declinepush'), all('declinepush'));
});
test('Art wechseln nach erledigten Sätzen: die alten Sätze bleiben, die Ansicht zeigt die neue Art', async p => {
  const F = await freeDay(p); await p.evaluate(F => { S.sessions[sidFor(today(), F)].ex = { inclinepush: [{ reps: 10, d: 1 }] }; }, F);
  assert.deepStrictEqual(await pickVar(p, F, 0, 'diamondpush'), all('diamondpush'));
  assert.deepStrictEqual(await p.evaluate(F => { const s = S.sessions[sidFor(today(), F)]; return [itemFor(F, 0, today()).ex, itemFor(F, 0, today()).sets, itemFor(F, SH.idx, today()).sets]; }, F), ['inclinepush', 1, 2]);
  // und wieder zurück: eine Übung mit allen Sätzen, nicht zwei
  assert.deepStrictEqual(await pickVar(p, F, 1 + 1, 'inclinepush'), all('inclinepush'));
  assert.deepStrictEqual(await p.evaluate(F => [dayItems(F).length, itemFor(F, 0, today()).sets], F), [2, 3]);
});
test('jede Übung mit Arten: jeder Wechsel kommt in Plan und Tag ohne Plan an', async p => {
  const F = await freeDay(p);
  const bad = await p.evaluate(F => {
    const out = [], P = DAYS[K].items, was = P[0], d = today();
    FAMS.forEach(f => { const vs = famVars(f[2][0][0]).map(v => v[0]);
      vs.forEach((from, j) => { const to = vs[(j + 1) % vs.length]; if (to === from) return;
        [F, K].forEach(key => { S.sessions = {}; S.profile.ovr = key === F ? { [d]: FREE } : { [d]: K };
          const it = { ex: from, type: VT[from] || TRACK[from].type, sets: 3, reps: '10', rir: '2', rest: 60 };
          if (key === F) sess(sidFor(d, F), F, d, true).today = { title: 'x', items: [it] }; else P[0] = it;
          SH.day = key; SH.idx = 0; SH.warm = null; SH.pick = false; renderSheet();
          const el = document.querySelector('#sheet select[data-var]'); if (!el) { out.push(from + ' ohne Auswahl'); return; }
          el.value = to; el.dispatchEvent(new Event('change', { bubbles: true }));
          if (itemFor(key, SH.idx, d).ex !== to || document.querySelector('#stage svg').dataset.fx !== to) out.push(`${key}: ${from} > ${to}`);
        }); }); });
    P[0] = was; return out; }, F);
  assert.deepStrictEqual(bad, []);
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
