// Tests „Kraftplan passt sich an Touren an“ (GW_ENDUR in index.html). Start: node tests/touren.test.js
const path = require('path');
const { chromium } = require('playwright');
const assert = require('assert');
const T = [];
const test = (name, fn) => T.push([name, fn]);

// Montag 2026-12-21, 7 Uhr. Plan: Mo Beine, Mi Oberkörper, Fr Ganzkörper (Kraft-Mischung), So Oberkörper.
const setup = () => {
  const mk = L => L.map(x => ({ ex: x, sets: 3, reps: '8–12', type: 'w', rest: 90 }));
  DAYS.A.items = mk(['gobletsq', 'rdl', 'hipthrust', 'calf', 'latpull']);
  DAYS.B.items = mk(['dbbench', 'latpull', 'csrow', 'curl']);
  DAYS.C.items = mk(['gobletsq', 'dbbench', 'latpull', 'curl', 'pushdown']);
  DAYS.D.items = mk(['dbbench', 'cablerow', 'latraise', 'curl']);
  window.ride = (o) => Object.assign({ id: 'r1', sp: 'rad', end: Date.now() - 15 * 36e5, min: 180, load: 200, easy: false }, o);
};

test('ohne Touren: kein Vorschlag', async p => assert.strictEqual(await p.evaluate(() => { GW_ENDUR.set([]); return GW_ENDUR.today(); }), null));
test('3 Stunden Rad: Beine nicht mehr bereit', async p => {
  const [a, b] = await p.evaluate(() => { const a = recovery().quad.st; GW_ENDUR.set([ride()]); return [a, recovery().quad.st]; });
  assert.notStrictEqual(a, 'fresh'); assert.strictEqual(b, 'fresh');
});
test('lockere Stunde Rad: kein Vorschlag, mit und ohne Puls', async p => {
  const r = await p.evaluate(() => [40, null].map(load => { GW_ENDUR.set([ride({ min: 60, load })]); return GW_ENDUR.today(); }));
  assert.deepStrictEqual(r, [null, null]);
});
test('3 Stunden ohne Puls: Vorschlag', async p => assert.ok(await p.evaluate(() => { GW_ENDUR.set([ride({ load: null })]); return GW_ENDUR.today(); })));
test('Härte: Minuten × Faktor, locker halbiert, höchstens 10', async p => {
  const r = await p.evaluate(() => [endSets(ride({ load: null, min: 100 })), endSets(ride({ load: 90 })), endSets(ride({ load: 90, easy: true })), endSets(ride({ load: 900 }))].map(x => Math.round(x * 100) / 100));
  assert.deepStrictEqual(r, [2.67, 3, 1.5, 10]);
});
test('Tausch mit Mittwoch wäre zu früh oder erholt: Ziel ist erholt und passt', async p => {
  const r = await p.evaluate(() => { GW_ENDUR.set([ride()]); const h = endHint(today()); const t = endAt(h.to), C = recContrib(t); return { h, t: GW_ENDUR.today(), f: Math.max(...h.m.map(k => recAt(C[k], t))) }; });
  assert.strictEqual(r.t.mode, 'swap'); assert.ok(r.f <= 0.3, 'müde ' + r.f);
  assert.strictEqual(r.t.lead, 'Deine Beine sind noch müde.'); assert.ok(r.t.rest.startsWith('Gestern 3 Stunden Rad. Heute lieber '), r.t.rest);
  assert.ok(/^Mit (Mittwoch|Sonntag) tauschen$/.test(r.t.btn), r.t.btn);
});
test('tauschen: Tage vertauscht, Plan unverändert, kein neuer Vorschlag', async p => {
  const r = await p.evaluate(() => { GW_ENDUR.set([ride()]); const plan = JSON.stringify([DAYS.A.items, WD_MAP]), h = endHint(today()), ok = GW_ENDUR.swap(); return { ok, a: dayKeyFor(today()), b: dayKeyFor(h.to), kb: h.kb, same: plan === JSON.stringify([DAYS.A.items, WD_MAP]), t: GW_ENDUR.today() }; });
  assert.ok(r.ok && r.same); assert.strictEqual(r.a, r.kb); assert.strictEqual(r.b, 'A'); assert.strictEqual(r.t, null);
});
test('Ganzkörper: nur Beinübungen leichter, Gewicht −10 %', async p => {
  const r = await p.evaluate(() => {
    DAYS.A.items = DAYS.C.items; GW_ENDUR.set([ride()]);
    const old = addDays(today(), -7), s = sess(sidFor(old, 'A'), 'A', old, true); s.ex = { gobletsq: [{ kg: 40, reps: 8, d: 1 }], dbbench: [{ kg: 40, reps: 8, d: 1 }] }; hcClear();
    const t = GW_ENDUR.today(), ok = GW_ENDUR.ease(), k = dayKeyFor(today()); sess(sidFor(today(), k), k, today(), true);
    return { t, ok, sets: dayItems(k).map((_, i) => itemFor(k, i, today()).sets), kg: [0, 1].map(i => prefill0(itemFor(k, i, today()), sidFor(today(), k), 0).kg), again: GW_ENDUR.today(), eased: GW_ENDUR.eased() };
  });
  assert.strictEqual(r.t.mode, 'ease'); assert.strictEqual(r.t.btn, ''); assert.strictEqual(r.t.ease, 'Beine leichter');
  assert.deepStrictEqual(r.sets, [2, 3, 3, 3, 3]); assert.deepStrictEqual(r.kg, [35, 40]); assert.strictEqual(r.again, null); assert.ok(r.ok && r.eased);
});
test('„Passt heute nicht?“ schon gewählt: kein Vorschlag, kein doppelter Abzug', async p => {
  const r = await p.evaluate(() => { GW_ENDUR.set([ride()]); setDayAdj(0); S.profile.legAdj = { [today()]: { day: 'A', m: ['quad'] } }; return [GW_ENDUR.today(), itemFor('A', 0, today()).sets]; });
  assert.deepStrictEqual(r, [null, 2]);
});
test('Training gestartet oder mit Satz, Pause, Ausnahme, Wie geplant: kein Vorschlag', async p => {
  const r = await p.evaluate(() => {
    GW_ENDUR.set([ride()]); const out = [], s = sess(sidFor(today(), 'A'), 'A', today(), true);
    s.started = Date.now(); out.push(GW_ENDUR.today()); delete s.started;
    s.ex = { gobletsq: [{ kg: 20, reps: 8, d: 1 }] }; out.push(GW_ENDUR.today()); s.ex = {};
    S.profile.pause = { from: today(), why: 'krank' }; out.push(GW_ENDUR.today()); delete S.profile.pause;
    S.profile.phase = { id: 'p', kind: 'urlaub', from: today(), to: today() }; out.push(GW_ENDUR.today()); delete S.profile.phase;
    const back = !!GW_ENDUR.today(); GW_ENDUR.skip(); out.push(GW_ENDUR.today()); return { out, back };
  });
  assert.ok(r.back); assert.deepStrictEqual(r.out, [null, null, null, null, null]);
});
test('Oberkörper gestern hart trainiert: kein Tausch auf müden Oberkörper', async p => {
  const r = await p.evaluate(() => {
    const d = addDays(today(), -1), s = sess(sidFor(d, 'D'), 'D', d, true), set = { kg: 20, reps: 8, d: 1 };
    s.ex = { dbbench: Array(8).fill(set), cablerow: Array(8).fill(set), latpull: Array(8).fill(set), csrow: Array(8).fill(set), latraise: Array(8).fill(set), curl: Array(8).fill(set) }; hcClear();
    GW_ENDUR.set([ride()]); return GW_ENDUR.today().mode;
  });
  assert.strictEqual(r, 'ease');
});
test('Nachbartag trainiert schon Beine: kein Tausch direkt daneben', async p => {
  const r = await p.evaluate(() => { GW_ENDUR.set([ride()]); const to = endHint(today()).to, n = addDays(to, 1); S.profile.ovr = { [n]: 'A' }; const h = endHint(today()); return [to, h.to || null]; });
  assert.notStrictEqual(r[0], r[1]);
});
test('Plan anpassen: Liste stimmt, alles zusammen rückgängig, fremde Änderung bleibt', async p => {
  const r = await p.evaluate(() => {
    GW_ENDUR.set([ride()]); const b = endSnap(), a = GW_ENDUR.adjust(), key = dayKeyFor(today()), can = GW_ENDUR.canUndo(), u = GW_ENDUR.undo(), same = b === endSnap();
    GW_ENDUR.adjust(); GW_PLAN.time(addDays(today(), 4), '18:00'); return { a, key, can, u, same, later: GW_ENDUR.canUndo(), un: GW_ENDUR.undo(), t: S.profile.ovt };
  });
  assert.strictEqual(r.a.n, 2); assert.strictEqual(r.a.days[0].kind, 'swap'); assert.ok(r.a.days[0].from && r.a.days[0].wd); assert.notStrictEqual(r.key, 'A');
  assert.ok(r.can && r.u && r.same); assert.strictEqual(r.later, false); assert.strictEqual(r.un, false); assert.ok(r.t);
});
test('Plan anpassen: von Hand verschobener Tag bleibt', async p => {
  const r = await p.evaluate(() => { GW_ENDUR.set([ride()]); GW_PLAN.move(today(), addDays(today(), 1), 'swap'); const b = JSON.stringify(S.profile.ovr); GW_ENDUR.adjust(); return b === JSON.stringify(S.profile.ovr); });
  assert.ok(r);
});
test('nichts anzupassen: n = 0, kein Rückgängig', async p => assert.deepStrictEqual(await p.evaluate(() => { GW_ENDUR.set([]); return [GW_ENDUR.adjust().n, GW_ENDUR.canUndo()]; }), [0, false]));
test('Einheiten landen nicht in Profil, Trainings oder Speicher', async p => {
  const r = await p.evaluate(() => { GW_ENDUR.set([ride({ id: 'GEHEIM' })]); GW_ENDUR.adjust(); return JSON.stringify([S.profile, S.sessions, Object.assign({}, localStorage)]).includes('GEHEIM'); });
  assert.strictEqual(r, false);
});
test('kurzer Spaziergang und unbekannter Sport zählen nicht; Schwimmen trifft den Rücken', async p => {
  const r = await p.evaluate(() => [GW_ENDUR.set([ride({ sp: 'spazieren', min: 45 }), ride({ sp: 'yoga' })]), (GW_ENDUR.set([ride({ sp: 'schwimmen' })]), GW_ENDUR.effect('r1').map(x => x.n))]);
  assert.strictEqual(r[0], 0); assert.ok(r[1].includes('Rücken') && !r[1].includes('Oberschenkel'));
});

// Von Hand abgehakt (Jonas 2026-12-24): gestern (So 20.12.) steht Fußball im Plan
const hand = (a, v) => `GW_ENDUR.set([]); S.profile.acts = [Object.assign({ id: 'h1', sp: 'fussball', wd: 0, min: 90, int: 2 }, ${JSON.stringify(a || {})})]; S.profile.actDone = { '2026-12-20': { h1: ${v || 1} } }; hcClear();`;
test('von Hand abgehakter Fußball macht die Beine müde, ohne Haken nicht', async p => {
  const r = await p.evaluate(`(() => { ${hand()} const a = recovery().quad.st; S.profile.actDone = {}; hcClear(); return [a, recovery().quad.st]; })()`);
  assert.deepStrictEqual(r, ['rec', 'old']);
});
test('abgehakt: Intensität zählt, Yoga und zu kurze Einheiten nicht', async p => {
  const n = a => p.evaluate(`(() => { ${hand(a)} return END.list.map(e => Math.round(endSets(e) * 100) / 100); })()`);
  assert.deepStrictEqual([await n({ int: 1 }), await n({ int: 2 }), await n({ int: 3 })], [[1.5], [3], [3.9]]);
  assert.deepStrictEqual([await n({ sp: 'yoga' }), await n({ min: 15 })], [[], []]);
});
test('abgehakt und aus Apple Health: zählt nur einmal', async p => {
  const r = await p.evaluate(`(() => { ${hand({ sp: 'rad' })} GW_ENDUR.set([ride({ end: new Date('2026-12-20T16:00:00').getTime() })]); return END.list.map(e => e.id); })()`);
  assert.deepStrictEqual(r, ['r1']);
});
test('abgehakt: „Für müde Muskeln zählen“ aus gilt auch hier', async p => {
  const r = await p.evaluate(`(() => { ${hand()} S.profile.sports = { fussball: { leg: 0 } }; return END.list.length; })()`);
  assert.strictEqual(r, 0);
});
test('abhaken merkt sich den Zeitpunkt, wegnehmen löscht ihn', async p => {
  const r = await p.evaluate(`(() => { ${hand({ wd: 1 })} S.profile.actDone = {}; actToggle('2026-12-21', 'h1'); const a = END.list.map(e => e.end === Date.now()); actToggle('2026-12-21', 'h1'); return [a, END.list.length]; })()`);
  assert.deepStrictEqual(r, [[true], 0]);
});
test('abgehakt: Vorschlag nennt die Einheit, „War locker“ zählt sie halb', async p => {
  const r = await p.evaluate(`(() => { ${hand({ sp: 'hiit', min: 180, int: 3 })} const t = GW_ENDUR.today(), a = endSets(END.list[0]); GW_ENDUR.light(t.ids); return [t.hand, a, endSets(END.list[0])]; })()`);
  assert.deepStrictEqual(r[0], [{ n: 'HIIT, gestern', sub: '3 Stunden, von Hand abgehakt' }]); assert.ok(r[2] < r[1]);
});

test('Muskelkater: sofort müde, nach 48 Stunden vorbei, kein Tour-Vorschlag', async p => {
  const r = await p.evaluate(() => {
    GW_ENDUR.set([]); const vor = recovery().chest.st; GW_ENDUR.sore([{ m: ['chest', 'gibtsnicht'], ts: Date.now() }]);
    const st = recovery().chest.st, t = GW_ENDUR.today(), f = recAt(recContrib(Date.now() + 49 * 36e5).chest, Date.now() + 49 * 36e5); GW_ENDUR.sore([]);
    return [vor === 'fresh', st, t, f, recovery().chest.st === vor];
  });
  assert.deepStrictEqual(r, [false, 'fresh', null, 0, true]);
});
test('Heute ausfallen lassen: nur dieser Tag, Plan bleibt, Rückgängig stellt her', async p => {
  const r = await p.evaluate(() => {
    const k = dayKeyFor(today()), next = dayKeyFor(addDays(today(), 7)), ok = GW_PLAN.skip(today());
    return [ok, k in DAYS, dayKeyFor(today()) in DAYS, dayKeyFor(addDays(today(), 7)) === next, GW_PLAN.skip(today())];
  });
  assert.deepStrictEqual(r, [true, true, false, true, false]);
});
test('Hantelstange: nur Langhantel und SZ-Stange', async p => {
  assert.deepStrictEqual(await p.evaluate(() => [barOf('deadlift'), barOf('dbbench')]), [20, null]);
});
test('Vorrat: Abhaken zieht ab, Speichern behält ihn, neu eintragen zählt ab jetzt', async p => {
  const r = await p.evaluate(() => {
    const T = today(), L = () => suppLeft(suppList()[0]);
    S.profile.suppLog = {}; S.profile.supps = [{ id: 's1', n: 'Kreatin', dose: '5 g', times: ['08:00', '20:00'] }, { id: 's12', n: 'Zink', dose: '', times: ['20:00'] }];
    const out = [L()];
    toggleSupp(T, 's1', '08:00');
    S.profile.supps = suppMerge([{ id: 's1', n: 'Kreatin', dose: '5 g', times: ['08:00', '20:00'], refill: true, left: 30 }, { id: 's12', n: 'Zink', dose: '', times: ['20:00'] }]);
    out.push(L()); toggleSupp(T, 's1', '20:00'); toggleSupp(T, 's12', '20:00'); out.push(L());
    S.profile.supps = suppMerge([{ id: 's1', n: 'Kreatin', dose: '3 g', times: ['20:00'] }]); out.push(L(), suppList()[0].dose);
    toggleSupp(T, 's1', '20:00'); out.push(L());
    // lange her: wird auf heute umgerechnet, bevor das Protokoll gekürzt wird
    S.profile.supps[0].stock = { n: 30, d: addDays(T, -70), b: 0 }; S.profile.suppLog = { [addDays(T, -65)]: { 's1_20:00': 1 }, [addDays(T, -5)]: { 's1_20:00': 1 } };
    toggleSupp(T, 's1', '20:00'); out.push(L(), S.profile.supps[0].stock.d === T);
    return out;
  });
  assert.deepStrictEqual(r, [null, 30, 29, 29, '3 g', 30, 27, true]);
});
test('Tabelle: Sätze und Gewicht als CSV', async p => {
  const r = await p.evaluate(() => {
    S.sessions = { x: { date: '2026-12-20', ex: { deadlift: [{ kg: 82.5, reps: 5, d: 1 }, { kg: 90, reps: 5 }] } } }; S.profile.bw = [{ d: '2026-12-19', kg: 80.4 }]; hcClear();
    return tableCSV().split('\n').slice(1);
  });
  assert.strictEqual(r.length, 2); assert.ok(/^2026-12-20;Training;.+;1;82,5;5;;;$/.test(r[0]), r[0]); assert.strictEqual(r[1], '2026-12-19;Gewicht;;;80,4;;;;');
});

// Vorabend eines Spiels, müde Beine (Jonas 2026-12-26)
const EVE = `S.profile.acts = [{ id: 'g1', sp: 'fussball', d: addDays(today(), 1), min: 90, int: 3 }]; { const d = addDays(today(), -1), s = sess(sidFor(d, 'A'), 'A', d, true), t = Date.now() - 14 * 36e5; s.started = t; s.finished = t + 36e5; s.ex = { gobletsq: [0, 1, 2, 3].map(i => ({ kg: 60, reps: 8, d: 1, ts: t + i * 6e5 })), rdl: [0, 1, 2, 3].map(i => ({ kg: 60, reps: 8, d: 1, ts: t + i * 6e5 })) }; } hcClear();`;
test('morgen Fußball, Beine müde: leichter oder Oberkörper', async p => {
  const r = await p.evaluate(`(() => { GW_ENDUR.set([]); ${EVE} const t = GW_ENDUR.today(), n = dayItems('A').map((_, i) => itemFor('A', i, today()).sets); const ok = GW_ENDUR.ease(); return { lead: t.lead, rest: t.rest, alt: t.alt && t.alt.t, ok, again: GW_ENDUR.today(), less: dayItems('A').some((_, i) => itemFor('A', i, today()).sets < n[i]) }; })()`);
  assert.deepStrictEqual(r, { lead: 'Deine Beine sind noch müde.', rest: 'Morgen ist Fußball. Heute lieber leichter?', alt: 'Oberkörper statt Beine', ok: true, again: null, less: true });
});
test('morgen Fußball: Oberkörper statt Beine gilt nur heute', async p => {
  const r = await p.evaluate(`(() => { GW_ENDUR.set([]); ${EVE} const ok = GW_ENDUR.other(), its = dayItems(dayKeyFor(today()), today()); return [ok, isFree(dayKeyFor(today())), its.some(i => ['quad', 'ham', 'glute', 'calf'].some(k => musOf(i.ex)[0].includes(k))), GW_ENDUR.today()]; })()`);
  assert.deepStrictEqual(r, [true, true, false, null]);
});
test('kein Hinweis: Beine frisch, kein Sport morgen, Sport nur locker', async p => {
  const r = await p.evaluate(`(() => { GW_ENDUR.set([]); const o = []; ${EVE} const acts = S.profile.acts; S.profile.acts = []; o.push(GW_ENDUR.today()); S.profile.acts = [Object.assign({}, acts[0], { int: 1 })]; o.push(GW_ENDUR.today()); S.profile.acts = acts; Object.keys(S.sessions).forEach(k => delete S.sessions[k]); hcClear(); o.push(GW_ENDUR.today()); return o; })()`);
  assert.deepStrictEqual(r, [null, null, null]);
});
test('nach dem Sport: Satz, Folge und ein Knopf mit Rückgängig', async p => {
  const r = await p.evaluate(() => { const y = addDays(today(), -1); GW_ENDUR.set([ride({ sp: 'fussball', min: 90, load: 200, end: Date.now() - 14 * 36e5 })]); const a = GW_FIT(y).after, was = JSON.stringify([S.profile.ovr || {}, S.profile.legAdj || {}]), ok = GW_ENDUR.fix(a.fix), now = JSON.stringify([S.profile.ovr || {}, S.profile.legAdj || {}]); GW_ENDUR.undo(); return { say: a.say, rest: a.rest, note: a.note, btn: a.btn, ok, ch: was !== now, back: was === JSON.stringify([S.profile.ovr || {}, S.profile.legAdj || {}]) }; });
  assert.strictEqual(r.say, 'Fußball gespielt.'); assert.strictEqual(r.rest, '1½ Stunden, deine Beine haben gearbeitet.'); assert.strictEqual(r.btn, 'Training heute anpassen'); assert.ok(/^Deine Beine brauchen noch bis etwa .+ Erholung\. Heute lieber ohne schwere Beine\.$/.test(r.note), r.note); assert.ok(r.ok && r.ch && r.back);
});

(async () => {
  const b = await chromium.launch(); let fail = 0;
  for (const [name, fn] of T) {
    const p = await b.newPage();
    await p.route(/^https?:/, r => r.abort());
    await p.clock.setFixedTime(new Date('2026-12-21T07:00:00'));
    await p.goto('file://' + path.resolve(__dirname, '../index.html'));
    await p.waitForFunction(() => typeof renderToday === 'function' && window.GW_ENDUR);
    await p.evaluate(() => { localStorage.clear(); S.sessions = {}; S.profile.ovr = {}; hcClear(); });
    await p.evaluate(setup);
    try { await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', e.message.split('\n').slice(0, 6).join(' | ')); }
    await p.close();
  }
  await b.close(); console.log(`${T.length - fail}/${T.length} bestanden`); process.exit(fail ? 1 : 0);
})();
