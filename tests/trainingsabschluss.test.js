// Tests Trainingsabschluss: Daten für die Seite nach dem Training (woPage in index.html, Ansicht GlowrepSummary.swift).
// Start: node tests/trainingsabschluss.test.js
const path = require('path');
const { chromium } = require('playwright');
const assert = require('assert');
const T = [];
const test = (name, fn) => T.push([name, fn]);
const read = p => p.evaluate(() => JSON.parse(document.querySelector('#sheetIn [data-nat="summary"]').dataset.json));

test('Urlaub ohne Geräte: Übungen, Wiederholungen, Muskeln, Woche', async p => {
  await p.evaluate(() => {
    GW_PHASE.start({ kind: 'reise', from: today(), to: today(), train: 7, min: 30, reha: false, sp: null });
    const k = dayKeyFor(today()), sid = sidFor(today(), k), s = S.sessions[sid], t = Date.now(), set = (r, m) => ({ d: 1, reps: r, ts: t - m * 60000 });
    s.started = t - 45 * 60000; s.finished = t;
    s.ex = { inclinepush: [set(12, 40), set(11, 36), set(10, 32)], plank: [{ d: 1, sec: 40, ts: t - 20 * 60000 }], glutebridge1: [set(12, 10), set(12, 5)] }; hcClear(); openSummary(sid);
  });
  const o = await read(p);
  assert.strictEqual(o.exs.length, 3); assert.strictEqual(o.gear, false); assert.strictEqual(o.min, 45); assert.strictEqual(o.reps, 57);
  const a = o.exs.find(x => x.ex === 'inclinepush'), b = o.exs.find(x => x.ex === 'plank');
  assert.deepStrictEqual([a.sets, a.kg, a.what], [['12', '11', '10'], '', 'Wiederholungen je Satz']); assert.deepStrictEqual([b.sets, b.what], [['40'], 'Sekunden']);
  assert.ok(o.main.includes('chest') && o.mus.chest > 0); assert.match(o.ready, /^(Bereit ab|Morgen|Heute)/);
  assert.strictEqual(o.whenL, 'Montag, 21. Dezember, 09:15 bis 10:00 Uhr');
  assert.strictEqual(o.week.length, 7); assert.ok(o.week.find(d => d.today).done);
});
test('mit Gewichten: Bestleistung markiert den richtigen Satz, Aufwärmsatz zählt nicht, Verlauf endet mit heute', async p => {
  await p.evaluate(() => {
    const k = dayKeyFor(today()), it = itemFor(k, 0, today()), ex = it.ex; TRACK[ex] = Object.assign({}, TRACK[ex], { type: 'w' });
    const mk = (d, L) => { const t = parseISO(d).getTime(); return { date: d, day: k, started: t, finished: t + 40 * 60000, ex: { [ex]: L.map((x, i) => Object.assign({ d: 1, reps: 8, ts: t + i * 60000 }, x)) } }; };
    const sid = sidFor(today(), k), prev = addDays(today(), -7);
    S.sessions = { [sidFor(prev, k)]: mk(prev, [{ kg: 50 }, { kg: 50 }]), [sid]: mk(today(), [{ kg: 20, w: 1 }, { kg: 50 }, { kg: 52.5 }]) }; hcClear(); openSummary(sid);
  });
  const o = await read(p), x = o.exs[0];
  assert.deepStrictEqual([x.sets, x.kg, x.rec, x.top, x.up], [['8', '8'], '50 bis 52,5 kg', true, 1, '+2,5 kg']);
  assert.ok(o.gear); assert.deepStrictEqual(o.mins, [40, 40]); assert.strictEqual(o.kcals.length, 2); assert.deepStrictEqual(o.setv, [400, 420]);
});
test('älteres Training: keine Erholung und keine Wochenpunkte', async p => {
  await p.evaluate(() => {
    const d = addDays(today(), -14), t = parseISO(d).getTime(), k = Object.keys(DAYS)[0], sid = sidFor(d, k);
    S.sessions = { [sid]: { date: d, day: k, started: t, finished: t + 18e5, ex: { pushup: [{ d: 1, reps: 10, ts: t }] } } }; hcClear(); openWorkout(sid, false);
  });
  const o = await read(p); assert.ok(!o.ready && !o.week); assert.strictEqual(o.exs[0].what, 'Wiederholungen'); assert.strictEqual(o.fresh, false);
});

test('Bewertungsfrage: zählt Trainings, nie nach Schmerz oder ausgelassener Übung, nie bei alten Trainings', async p => {
  const o = await p.evaluate(() => {
    const k = dayKeyFor(today()), sid = sidFor(today(), k), t = Date.now(), ex = {};
    dayItems(k, today()).forEach((it, i) => { ex[(itemFor(k, i, today()) || it).ex] = [{ d: 1, reps: 8, kg: 20, sec: 30, min: 5, ts: t }]; });
    const old = n => ({ date: addDays(today(), -n), day: k, ex: { pushup: [{ d: 1, reps: 10, ts: 1 }] } });
    const go = (x, fresh = true) => { S.sessions = { a: old(7), b: old(14), [sid]: Object.assign({ date: today(), day: k, started: t - 3e6, finished: t, ex }, x) }; hcClear(); openWorkout(sid, fresh); const n = JSON.parse(document.querySelector('#sheetIn [data-nat="summary"]').dataset.json); return [n.askN ?? null, n.askCalm ?? null]; };
    const less = Object.assign({}, ex); delete less[Object.keys(less)[0]];
    return { gut: go({}), leicht: go({ pain: 2 }), schmerz: go({ pain: 3 }), abbruch: go({ ex: less }), alt: go({}, false) };
  });
  assert.deepStrictEqual(o, { gut: [3, true], leicht: [3, true], schmerz: [3, false], abbruch: [3, false], alt: [null, null] });
});

test('Teilen-Bild: nur Trainingsdaten gehen an die iPhone-App, kein Puls, keine Kalorien, keine Notiz', async p => {
  const o = await p.evaluate(async () => {
    const sid = sidFor(today(), dayKeyFor(today())), t = Date.now(); let sent = null;
    S.sessions = { [sid]: { date: today(), day: dayKeyFor(today()), started: t - 30 * 60000, finished: t, hr: { avg: 131, max: 160 }, pain: 3, note: 'geheim', kcal: 300, ex: { pushup: [{ d: 1, reps: 10, ts: t }] } } };
    hcClear(); openWorkout(sid, false);
    window.glowSharePics = ids => Object.fromEntries(ids.map(i => [i, 'data:,']));   // die 3D-Figur lädt im Test nicht
    window.webkit = { messageHandlers: { glowrepAsk: { postMessage: async m => { sent = m; return true; } } } };
    await woShare(sid); return sent;
  });
  assert.strictEqual(o.action, 'shareTraining'); assert.deepStrictEqual(Object.keys(o.pics), ['pushup']); assert.strictEqual(o.nat.sets, 1);
  const erlaubt = ['day', 'date', 'min', 'sets', 'reps', 'vol', 'pvol', 'recs', 'exs', 'cmp'];
  assert.deepStrictEqual(Object.keys(o.nat).filter(k => !erlaubt.includes(k)), []);
  assert.ok(!/131|160|geheim/.test(JSON.stringify(o.nat)));
});

(async () => {
  const b = await chromium.launch(); let fail = 0;
  for (const [name, fn] of T) {
    const p = await b.newPage();
    await p.route(/^https?:/, r => r.abort());
    await p.clock.setFixedTime(new Date('2026-12-21T10:00:00'));
    await p.goto('file://' + path.resolve(__dirname, '../index.html'));
    await p.waitForFunction(() => typeof renderToday === 'function' && window.GW_ENDUR);
    await p.evaluate(() => { localStorage.clear(); S.sessions = {}; S.profile.ovr = {}; hcClear(); window.GLOWREP_SWIFTUI = true; });
    try { await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', e.message.split('\n').slice(0, 12).join(' | ')); }
    await p.close();
  }
  await b.close(); console.log(`${T.length - fail}/${T.length} bestanden`); process.exit(fail ? 1 : 0);
})();
