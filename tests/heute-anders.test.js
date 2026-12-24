// Tests „Heute spontan anderes Training“ (GW_TODAY in index.html). Start: node tests/heute-anders.test.js
// Lädt index.html im mitgelieferten Chromium (Playwright), ohne Netz und ohne Konto.
const path = require('path');
const { chromium } = require('playwright');
const assert = require('assert');

const T = [];
const test = (name, fn) => T.push([name, fn]);

test('Vorschau Brust, Rücken, Arme, Beine: 5–7 Übungen, jede Gruppe dabei, Titel', async p => {
  const r = await p.evaluate(() => GW_TODAY.preview(['chest', 'back', 'arms', 'legs'], 60));
  assert.ok(r.ok, JSON.stringify(r));
  assert.ok(r.ex.length >= 5 && r.ex.length <= 7, 'Anzahl ' + r.ex.length);
  for (const g of ['Brust', 'Rücken', 'Arme', 'Beine']) assert.ok(r.ex.some(e => e.g === g), 'fehlt ' + g);
  assert.strictEqual(r.title, 'Brust, Rücken, Arme und Beine');
});
test('Ganzer Körper 30 Min: Kraftübungen fragen kg und Wdh ab, nicht Minuten', async p => {
  const r = await p.evaluate(() => { const t = bkToday(['full'], 30); return t.items.map(it => [it.ex, it.type]); });
  assert.ok(r.length, 'keine Übungen');
  for (const [ex, t] of r) assert.ok(['w', 'bw', 'iso', 'carry'].includes(t), ex + ' hat Art ' + t);
});
test('Kachel-Reihenfolge bestimmt den Titel, nicht die Klick-Reihenfolge', async p => {
  const r = await p.evaluate(() => GW_TODAY.preview(['legs', 'chest'], 45));
  assert.strictEqual(r.title, 'Brust und Beine');
});
test('gleiche Eingabe = gleiches Training', async p => {
  const [a, b] = await p.evaluate(() => [GW_TODAY.preview(['chest', 'back'], 45), GW_TODAY.preview(['chest', 'back'], 45)]);
  assert.deepStrictEqual(a.ex.map(e => e.id), b.ex.map(e => e.id));
});
test('nur Bauch, 75 Min: mindestens 3 Übungen', async p => {
  const r = await p.evaluate(() => GW_TODAY.preview(['core'], 75));
  assert.ok(r.ok && r.ex.length >= 3, 'Anzahl ' + r.ex.length);
});
test('Ganzer Körper: Titel und Übungen eines Ganzkörper-Tags', async p => {
  const r = await p.evaluate(() => GW_TODAY.preview(['full', 'chest'], 45));
  assert.strictEqual(r.title, 'Ganzer Körper');
  assert.ok(r.ex.length >= 4);
});
test('Zeit wird eingehalten', async p => {
  for (const m of [20, 30, 45, 60, 75]) {
    const v = await p.evaluate(m => { const t = bkToday(['chest', 'back', 'legs', 'shoulders'], m); return bkMinutes(t.items); }, m);
    assert.ok(v <= m - 8 + 5, m + ' Min -> ' + v);
  }
});
test('20 Minuten: Plan samt 4 Min Aufwärmen höchstens 22 Min, kürzer als 30, nie unter 3 Übungen', async p => {
  const r = await p.evaluate(() => { const o = []; for (const goal of ['muscle', 'strength', 'fat', 'fit', 'health']) for (const place of ['gym', 'homebw']) for (const n of [2, 3, 4]) {
    const t = min => bkBuild(Object.assign(GW_BK.get(), { goal, min, place, eq: place === 'gym' ? ['machine', 'free', 'cable'] : ['bw'], days: [1, 3, 5, 0].slice(0, n) })).days.map(d => [d.items.length, d.items.reduce((x, it) => x + exSec(it), 0) / 60]);
    const a = t(20), b = t(30); a.forEach((d, i) => o.push([goal + place + n, d[0], d[1] + 4, b[i][1] + 4])); } return o; });
  for (const [k, n, a, b] of r) { assert.ok(n >= 3, k); assert.ok(a <= 22, k + ' ' + a); assert.ok(a < b - 1, k + ' ' + a + ' / ' + b); }
});
test('20-Minuten-Plan: Aufwärmen 4 Min ohne Mobilisation, sonst wie bisher', async p => {
  const r = await p.evaluate(() => [20, 45].map(min => { S.profile.bk = Object.assign({}, S.profile.bk, { min }); S.profile.warm = 'erg'; S.profile.mob = true; buildPrep(); return WARM.filter(w => w.g === 'w').map(w => w.sec); }));
  assert.deepStrictEqual(r[0], [240]); assert.ok(r[1].length > 1 && r[1][0] === 420);
});
test('Zuhause ohne Geräte: nie leer', async p => {
  const r = await p.evaluate(() => bkToday(['back', 'legs', 'arms'], 45, Object.assign(GW_BK.get(), { place: 'homebw', eq: ['bw'] })));
  assert.ok(r.items.length >= 3, 'Anzahl ' + r.items.length);
});
test('leere Auswahl: ok false', async p => {
  const r = await p.evaluate(() => GW_TODAY.preview([], 60));
  assert.strictEqual(r.ok, false);
});
test('state: heute Plan-Training, kann ersetzen, Vorbelegung 60', async p => {
  const s = await p.evaluate(() => GW_TODAY.state());
  assert.strictEqual(s.can, true); assert.strictEqual(s.active, false); assert.strictEqual(s.min, 60); assert.ok(s.from);
});
test('übernehmen: freier Tag mit Titel und Übungen, Plan unverändert', async p => {
  const r = await p.evaluate(() => {
    const planA = JSON.stringify(DAYS.A.items), v = GW_TODAY.preview(['chest', 'back'], 45);
    const ok = GW_TODAY.apply(['chest', 'back'], 45);
    return { ok, key: curDayKey(), free: FREE, items: dayItems(curDayKey()).map(i => i.ex), want: v.ex.map(e => e.id), name: dayName(curDayKey()),
      plan: JSON.stringify(DAYS.A.items) === planA, st: GW_TODAY.state(), dur: dayDur(curDayKey()).train };
  });
  assert.ok(r.ok); assert.strictEqual(r.key, r.free); assert.deepStrictEqual(r.items, r.want);
  assert.strictEqual(r.name, 'Brust und Rücken'); assert.ok(r.plan); assert.strictEqual(r.st.active, true); assert.strictEqual(r.st.can, false);
  assert.ok(r.dur > 0);
});
test('Fitness-Seite zeigt Titel, Hinweis und Rückweg', async p => {
  const h = await p.evaluate(() => { GW_TODAY.apply(['chest', 'back'], 45); renderToday(); return document.querySelector('#app').innerHTML; });
  assert.ok(h.includes('Nur heute: Brust und Rücken'), 'Etikett');
  assert.ok(h.includes('Doch das geplante Training machen'), 'Rückweg');
  assert.ok(!h.includes('Heute was anderes trainieren'), 'kein zweiter Knopf');
});
test('Knopf steht am normalen Trainingstag', async p => {
  const h = await p.evaluate(() => { renderToday(); return document.querySelector('#app').innerHTML; });
  assert.ok(h.includes('Heute was anderes trainieren'));
});
test('rückgängig: zurück zum Plan-Tag', async p => {
  const r = await p.evaluate(() => { GW_TODAY.apply(['legs'], 30); const ok = GW_TODAY.undo(); return { ok, key: curDayKey(), st: GW_TODAY.state() }; });
  assert.ok(r.ok); assert.strictEqual(r.key, 'A'); assert.strictEqual(r.st.active, false); assert.strictEqual(r.st.can, true);
});
test('rückgängig per Knopf entfernt auch das Ersatz-Training', async p => {
  const r = await p.evaluate(() => { GW_TODAY.apply(['legs'], 30); renderToday(); const b = [...document.querySelectorAll('#app button')].find(x => x.textContent.includes('Doch das geplante')); b.click(); return { key: curDayKey(), s: !!S.sessions[sidFor(today(), FREE)] }; });
  assert.strictEqual(r.key, 'A'); assert.strictEqual(r.s, false);
});
test('mit geloggtem Satz: kein Rückgängig, kein neues Ersatz-Training', async p => {
  const r = await p.evaluate(() => {
    GW_TODAY.apply(['legs'], 30); const sid = sidFor(today(), FREE), s = S.sessions[sid], ex = dayItems(FREE)[0].ex;
    s.ex = { [ex]: [{ kg: 20, reps: 10, d: 1 }] };
    const u = GW_TODAY.undo(); const again = GW_TODAY.apply(['chest'], 30); return { u, again, n: doneSets(s, ex).length };
  });
  assert.strictEqual(r.n, 1, 'Testsatz zählt'); assert.strictEqual(r.u, false); assert.strictEqual(r.again, false);
});
test('Plan-Training schon angefangen: kein Ersatz', async p => {
  const r = await p.evaluate(() => { const key = curDayKey(), s = sess(sidFor(today(), key), key, today(), true), ex = dayItems(key)[0].ex; s.ex = { [ex]: [{ kg: 20, reps: 10, d: 1 }] }; return { st: GW_TODAY.state(), ok: GW_TODAY.apply(['chest'], 30) }; });
  assert.strictEqual(r.st.can, false); assert.strictEqual(r.ok, false);
});

test('Wochenleiste und Widget: Ersatz-Tag mit eigenen Übungen und Titel, auch wenn ein anderer Tag gewählt ist', async p => {
  const r = await p.evaluate(() => {
    GW_TODAY.apply(['chest', 'back'], 45); const n = dayItems(FREE, today()).length;
    S.selDate = addDays(today(), 1);
    const w = GW_PLAN.week(0).find(x => x.date === today());
    return { n, wn: w.n, wt: w.title, wmin: w.min, name: dayName(FREE, today()) };
  });
  assert.ok(r.n >= 3); assert.strictEqual(r.wn, r.n); assert.strictEqual(r.wt, 'Brust und Rücken'); assert.strictEqual(r.name, 'Brust und Rücken'); assert.ok(r.wmin >= 15);
});

(async () => {
  const b = await chromium.launch();
  let fail = 0;
  for (const [name, fn] of T) {
    const p = await b.newPage();
    await p.route(/^https?:/, r => r.abort());
    await p.clock.setFixedTime(new Date('2026-12-21T10:00:00'));
    await p.goto('file://' + path.resolve(__dirname, '../index.html'));
    await p.waitForFunction(() => typeof renderToday === 'function' && typeof curDayKey === 'function');
    // fester Montag (Plan-Tag A) und leerer Speicher
    await p.evaluate(() => { window.GW_TODAY_BTN = true; localStorage.clear(); S.sessions = {}; S.profile.ovr = {}; HC && Object.keys(HC).forEach(k => delete HC[k]); });
    try { await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', e.message.split('\n')[0]); }
    await p.close();
  }
  await b.close();
  console.log(`${T.length - fail}/${T.length} bestanden`);
  process.exit(fail ? 1 : 0);
})();
