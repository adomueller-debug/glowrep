// Tests „Alltag anders?“ (GW_PHASE in index.html): Urlaub, unterwegs, krank, verletzt, Auszeit. Start: node tests/ausnahme.test.js
// Lädt index.html im mitgelieferten Chromium (Playwright), ohne Netz und ohne Konto. Heute = Montag, 21.12.2026, 10 Uhr.
const path = require('path');
const { chromium } = require('playwright');
const assert = require('assert');

const T = [];
const test = (name, fn) => T.push([name, fn]);
const P = "{kind:'urlaub',from:today(),to:addDays(today(),6),train:2,min:30,reha:true,sp:'ski'}";
const NO = "{kind:'urlaub',from:today(),to:addDays(today(),6),train:0,min:30,reha:false,sp:null}";

test('sieben Tage, zwei Trainings ohne Geräte, Plan unverändert', async p => {
  const r = await p.evaluate(`(() => { const a = JSON.stringify([DAYS.A.items, WD_MAP]); const ok = GW_PHASE.start(${P});
    const t = weekDates(0).map(d => [dayKeyFor(d), S.sessions[sidFor(d, FREE)]]).filter(x => x[1] && x[1].today.items.length);
    return { ok, n: t.length, bw: t.every(x => x[1].today.items.every(i => eqOf(i.ex) === 'Körpergewicht')), same: a === JSON.stringify([DAYS.A.items, WD_MAP]) }; })()`);
  assert.deepStrictEqual(r, { ok: true, n: 2, bw: true, same: true });
});
test('jedes Training: Drücken, Beine, Bauch, Rücken, mindestens 5 Übungen, Zeit passt, Tage unterscheiden sich', async p => {
  for (const [min, exp] of [[30, 1], [30, 3], [45, 1], [45, 3]]) {
    const L = await p.evaluate(([m, e]) => { S.profile.bk = { exp: e }; return [0, 1, 2, 3, 4, 5, 6].map(n => { const it = phaseItems(addDays(today(), n), m); return { ex: it.map(i => i.ex), min: bkMinutes(it), ok: it.every(i => TRACK[i.ex] && i.sets >= 2) }; }); }, [min, exp]);
    L.forEach((x, i) => {
      assert.ok(x.ok && x.ex.length >= 5, 'Anzahl ' + x.ex.length); assert.ok(x.min <= min, min + ' -> ' + x.min); assert.strictEqual(new Set(x.ex).size, x.ex.length);
      for (const g of [['pushup', 'kneepush', 'inclinepush', 'declinepush'], ['airsquat'], ['plank', 'crunch', 'situp', 'revcrunch'], ['superman', 'ytw']]) assert.ok(g.some(e => x.ex.includes(e)), x.ex.join());
      if (i) assert.notDeepStrictEqual(x.ex, L[i - 1].ex);
    });
  }
});
test('Einsteiger bekommen Liegestütze auf den Knien oder erhöht, keine mit erhöhten Füßen', async p => {
  const L = await p.evaluate(() => { S.profile.bk = { exp: 1 }; return [0, 1, 2, 3, 4, 5, 6].flatMap(n => phaseItems(addDays(today(), n), 45).map(i => i.ex)); });
  assert.ok(!L.includes('declinepush') && !L.includes('pushup') && !L.includes('hollow'));
});
test('Reha kommt an jedem Trainingstag und jedem ausgesetzten Plan-Tag', async p => {
  const r = await p.evaluate(`(() => { GW_PHASE.start(${P}); return weekDates(0).map(d => { const s = S.sessions[sidFor(d, FREE)]; return { plan: WD_MAP[parseISO(d).getDay()] in DAYS, reha: !!(s && (s.wadd || []).some(w => w.g === 'r')), title: s ? dayName(dayKeyFor(d), d) : '', k: dayKeyFor(d) }; }); })()`);
  r.forEach(x => { if (x.plan) assert.ok(x.reha, JSON.stringify(x)); else if (!x.reha) assert.strictEqual(x.k, 'R'); });
  assert.ok(r.some(x => x.title === 'Reha') && r.some(x => x.title === 'Ganzkörper ohne Geräte'));
});
test('Reha-Tag: Dauer aus den Reha-Übungen, auch ohne Reha im Alltag', async p => {
  const m = await p.evaluate(() => { GW_PHASE.start({ kind: 'verletzt', from: today(), to: addDays(today(), 6), train: 0, min: 30, reha: true, sp: null }); const d = today(); S.profile.reha = false; return dayDur(dayKeyFor(d), d).reha; });
  assert.ok(m > 0);
});
test('gewählte Sportart steht an jedem Tag, der übliche Kurs ruht', async p => {
  const r = await p.evaluate(`(() => { S.profile.acts = [{ id: 'y', sp: 'yoga', min: 60, int: 1, wd: 4, from: '2026-01-01' }]; GW_PHASE.start(${P});
    const during = weekDates(0).map(d => actsFor(d).map(a => a.sp).join()); GW_PHASE.end(); return { during, after: actsFor(weekDates(0)[3]).map(a => a.sp).join(), left: S.profile.acts.length }; })()`);
  assert.deepStrictEqual(r, { during: Array(7).fill('ski'), after: 'yoga', left: 1 });
});
test('beenden stellt den Plan wieder her, geloggtes bleibt', async p => {
  const r = await p.evaluate(`(() => { const d = addDays(today(), 2), k0 = dayKeyFor(d); GW_PHASE.start(${P});
    const id = Object.keys(S.sessions).find(i => S.sessions[i].phase && S.sessions[i].today.items.length), s = S.sessions[id];
    s.ex = { [s.today.items[0].ex]: [{ reps: 10, d: 1 }] }; GW_PHASE.end();
    return { kept: !!S.sessions[id], others: Object.values(S.sessions).filter(x => x.phase && x !== s).length, back: s.date === d || dayKeyFor(d) === k0, ph: !!S.profile.phase, ovr: Object.keys(S.profile.ovr || {}).filter(x => x !== s.date).length }; })()`);
  assert.deepStrictEqual(r, { kept: true, others: 0, back: true, ph: false, ovr: 0 });
});
test('heute schon trainiert: heute bleibt, die Ausnahme beginnt morgen', async p => {
  const r = await p.evaluate(`(() => { const d = today(), k = dayKeyFor(d), sid = sidFor(d, k); S.sessions[sid] = { type: 'session', date: d, day: k, ex: { gobletsq: [{ kg: 20, reps: 8, d: 1 }] }, warm: {}, created: 1 };
    const pre = GW_PHASE.preview(${P}); GW_PHASE.start(${P}); return { same: dayKeyFor(d) === k, from: S.profile.phase.from === addDays(d, 1), n: pre.days.length, first: pre.days[0].d === addDays(d, 1) }; })()`);
  assert.deepStrictEqual(r, { same: true, from: true, n: 6, first: true });
});
test('Training der Ausnahme ohne Satz beenden: Übungen, Reha und Tag bleiben', async p => {
  const r = await p.evaluate(`(() => { GW_PHASE.start({kind:'reise',from:today(),to:today(),train:7,min:30,reha:true,sp:null}); const n = dayItems(FREE, today()).length; S.selDate = today(); liveStart(); const live = !!liveSid(); liveEnd();
    const s = S.sessions[sidFor(today(), FREE)]; return { live, same: n > 0 && dayItems(FREE, today()).length === n, reha: (s.wadd || []).length > 0, key: dayKeyFor(today()), started: !!s.started }; })()`);
  assert.deepStrictEqual(r, { live: true, same: true, reha: true, key: '_F', started: false });
});
test('freies Training an einem freien Tag der Ausnahme, ohne Satz beendet: Tag ist wieder frei', async p => {
  assert.strictEqual(await p.evaluate(`(() => { GW_PHASE.start(${NO}); S.selDate = today(); freeStart(); liveEnd(); return dayKeyFor(today()); })()`), 'R');
});
test('vorher verschobenes Training: Verschiebung ist nach dem Beenden wieder da', async p => {
  const r = await p.evaluate(`(() => { const L = weekDates(1), a = L[0], b = L.find(d => !(dayKeyFor(d) in DAYS)); moveDay(a, b); const J = () => JSON.stringify([S.profile.ovr, S.profile.ovm].map(x => Object.entries(x || {}).sort())), o = J();
    GW_PHASE.start(${NO.replace("addDays(today(),6)", "addDays(today(),7)")}); const mid = dayKeyFor(a) + '|' + !!movedWith(b); GW_PHASE.end(); return { mid, same: o === J() }; })()`);
  assert.deepStrictEqual(r, { mid: 'R|false', same: true });
});
test('ausgesetzte Plan-Tage und verpasste Trainings der Ausnahme zählen nicht: die Serie bleibt', async p => {
  assert.strictEqual(await p.evaluate(`GW_PHASE.start(${P}); weekNeed(monday(today()))`), 0);
  assert.strictEqual(await p.evaluate(`GW_PHASE.start(${NO}); weekNeed(monday(today()))`), 0);
});
test('Training in die Ausnahme verschoben: zählt nicht als Soll, auch nach dem Ende', async p => {
  const f = "(() => { const L = weekDates(0); return weekNeed(L[0]); })()";
  await p.evaluate(() => { const L = weekDates(0); moveDay(L[0], L[3]); GW_PHASE.start({ kind: 'krank', from: L[2], to: L[6], train: 0, min: 30, reha: false, sp: null }); });
  assert.strictEqual(await p.evaluate(f), 0);
  await p.clock.setFixedTime(new Date('2026-12-27T10:00:00')); await p.evaluate(() => { hcClear(); GW_PHASE.end(); });
  await p.clock.setFixedTime(new Date('2026-12-28T10:00:00')); assert.strictEqual(await p.evaluate(() => { hcClear(); return weekNeed('2026-12-21'); }), 1);
});
test('Training aus der Ausnahme heraus verschoben: zählt weiter', async p => {
  assert.strictEqual(await p.evaluate(() => { const L = weekDates(0); moveDay(L[4], L[1]); GW_PHASE.start({ kind: 'krank', from: L[3], to: L[6], train: 0, min: 30, reha: false, sp: null }); return weekNeed(L[0]); }), 3);
});
test('Verschiebung ganz in der Ausnahme: beide Tage sind danach wieder verknüpft', async p => {
  assert.deepStrictEqual(await p.evaluate(`(() => { const L = weekDates(0); moveDay(L[2], L[3]); GW_PHASE.start(${NO}); GW_PHASE.end(); return [movedWith(L[2]) === L[3], movedWith(L[3]) === L[2]]; })()`), [true, true]);
});
test('Verlauf: ein früheres freies Training heißt nicht wie das Programm von heute', async p => {
  assert.ok(await p.evaluate(`(() => { const d = '2026-12-10', sid = sidFor(d, FREE); GW_PHASE.start({kind:'verletzt',from:today(),to:today(),train:0,min:30,reha:true,sp:null}); return dayName(FREE, d) === 'Freies Training' && dayName(FREE, today()) === 'Reha'; })()`));
});
test('Woche nur teilweise in der Ausnahme: nur Tage außerhalb zählen als Soll', async p => {
  const r = await p.evaluate(() => { const wk = monday(today()), L = weekDates(0), out = L.slice(0, 4).filter(d => dayKeyFor(d) in DAYS).length;
    GW_PHASE.start({ kind: 'krank', from: L[4], to: L[6], train: 0, min: 30, reha: false, sp: null }); return [weekNeed(wk), out]; });
  assert.strictEqual(r[0], r[1]);
});
test('Soll bleibt auch nach dem Ende gleich (Serie reißt nicht)', async p => {
  await p.evaluate(`GW_PHASE.start(${NO})`); await p.clock.setFixedTime(new Date('2026-12-30T10:00:00'));
  assert.deepStrictEqual(await p.evaluate(() => { hcClear(); const s = GW_PHASE.state(); return [s, !!S.profile.phase, S.profile.phases.length, weekNeed('2026-12-21')]; }), [null, false, 1, 0]);
});
test('über 28 Tage, Ende vor Start, Start in der Vergangenheit, unbekannter Anlass: nein', async p => {
  assert.deepStrictEqual(await p.evaluate(() => [[0, 28, 'urlaub'], [0, -1, 'urlaub'], [-1, 3, 'urlaub'], [0, 3, 'xx']].map(([a, n, kind]) => GW_PHASE.start({ kind, from: addDays(today(), a), to: addDays(today(), n), train: 0, min: 30, reha: false, sp: null }))), [false, false, false, false]);
  assert.strictEqual(await p.evaluate(() => GW_PHASE.start({ kind: 'urlaub', from: today(), to: addDays(today(), 27), train: 0, min: 30, reha: false, sp: null })), true);
});
test('kurzer Zeitraum mit mehr Trainings als Tagen: höchstens ein Training je Tag', async p => {
  assert.strictEqual(await p.evaluate(() => GW_PHASE.preview({ kind: 'reise', from: today(), to: addDays(today(), 1), train: 7, min: 30, reha: false, sp: null }).days.filter(d => d.what === 'train').length), 2);
});
test('Zustand: Anlass, übrige Tage, geplant oder aktiv', async p => {
  const r = await p.evaluate(`(() => { GW_PHASE.start(${P}); const a = GW_PHASE.state(); GW_PHASE.end(); GW_PHASE.start({kind:'reise',from:addDays(today(),3),to:addDays(today(),5),train:1,min:45,reha:false,sp:null}); const b = GW_PHASE.state(); return [a.active, a.planned, a.label, a.left, a.today.what, b.active, b.planned, b.label]; })()`);
  assert.deepStrictEqual(r, [true, false, 'Urlaub', 7, 'train', false, true, 'Unterwegs']);
});
test('einen Tag ändern: Training, Reha, frei', async p => {
  const r = await p.evaluate(`(() => { GW_PHASE.start(${P}); const d = today(), o = []; for (const w of ['rest', 'reha', 'train']) { GW_PHASE.day(d, w); const s = S.sessions[sidFor(d, FREE)]; o.push([dayKeyFor(d), s ? s.today.items.length > 0 : null, s ? !!(s.wadd || []).length : null]); } return o; })()`);
  assert.deepStrictEqual(r, [['R', null, null], ['_F', false, true], ['_F', true, true]]);
});
test('Tage aus der Vorschau gelten beim Übernehmen', async p => {
  const r = await p.evaluate(() => { const x = { kind: 'urlaub', from: today(), to: addDays(today(), 6), train: 2, min: 30, reha: false, sp: null, days: { [today()]: 'rest', [addDays(today(), 5)]: 'train' } }; const a = GW_PHASE.preview(x).days.map(d => d.what); GW_PHASE.start(x); return [a, GW_PHASE.state().days.map(d => d.what)]; });
  assert.strictEqual(r[0][0], 'rest'); assert.strictEqual(r[0][5], 'train'); assert.deepStrictEqual(r[0], r[1]);
});
test('ändern während der Ausnahme: neuer Zeitraum ersetzt den alten, danach gilt der Plan', async p => {
  const r = await p.evaluate(`(() => { const L = weekDates(1), k = L.map(dayKeyFor).join(); GW_PHASE.start(${P.replace("addDays(today(),6)", "addDays(today(),13)")}); GW_PHASE.start(${NO.replace("addDays(today(),6)", "addDays(today(),2)")});
    return { same: L.map(dayKeyFor).join() === k, ph: Object.values(S.sessions).filter(x => x.phase).length, to: S.profile.phase.to === addDays(today(), 2), acts: (S.profile.acts || []).length }; })()`);
  assert.deepStrictEqual(r, { same: true, ph: 0, to: true, acts: 0 });
});
test('Fitness-Seite: Programm-Tag ohne Plan-Knöpfe, freier Tag mit Hinweis', async p => {
  const r = await p.evaluate(`(() => { GW_PHASE.start(${P}); S.selDate = today(); renderToday(); const a = $('#app').innerHTML; const f = weekDates(0).find(d => dayKeyFor(d) === 'R'); S.selDate = f; renderToday(); const b = $('#app').innerHTML;
    return { tag: a.includes('Programm: Ganzkörper ohne Geräte'), undo: a.includes('todayUndo'), move: a.includes('dayMove') || a.includes('dayDel'), frei: b.includes('Heute frei'), ent: b.includes('Training entfernt') || b.includes('wiederherstellen') }; })()`);
  assert.deepStrictEqual(r, { tag: true, undo: false, move: false, frei: true, ent: false });
});
test('Tage der Ausnahme lassen sich nicht verschieben', async p => {
  assert.strictEqual(await p.evaluate(`(() => { GW_PHASE.start(${P}); const a = JSON.stringify(S.profile.ovr); GW_PLAN.move(today(), addDays(today(), 1), 'swap'); GW_PLAN.move(addDays(today(), 7), today(), 'replace'); moveTomorrow(); return a === JSON.stringify(S.profile.ovr); })()`), true);
});
test('alte Pause: pauseStart legt eine Ausnahme an, bestehende Pause wird übernommen', async p => {
  const r = await p.evaluate(() => { pauseStart('krank'); const a = S.profile.phase, x = [a.kind, a.to === addDays(today(), 2), a.train, !!S.profile.pause]; pauseEnd(); const gone = !S.profile.phase;
    S.profile.pause = { from: addDays(today(), -5), why: 'pause' }; const s = GW_PHASE.state(); return [x, gone, s.kind, s.to === addDays(today(), 3), !!S.profile.pause, pauseOn(addDays(today(), -3)), S.profile.pauses.length]; });
  assert.deepStrictEqual(r, [['krank', true, 0, false], true, 'auszeit', true, false, true, 1]);
});
test('Belastungsziel ruht nur bei krank, verletzt und Auszeit ohne Training', async p => {
  const r = await p.evaluate(() => [['krank', 0], ['verletzt', 0], ['auszeit', 0], ['auszeit', 2], ['urlaub', 0], ['reise', 2]].map(([kind, train]) => { GW_PHASE.start({ kind, from: today(), to: addDays(today(), 2), train, min: 30, reha: false, sp: null }); return GW_PHASE.state().rest; }));
  assert.deepStrictEqual(r, [true, true, true, false, false, false]);
});
test('Willkommen zurück: nach krank oder 7 Tagen ohne Krafttraining, sonst nicht', async p => {
  const at = async (d, f) => { await p.clock.setFixedTime(new Date(d + 'T10:00:00')); return p.evaluate(f); };
  const log = "S.sessions['s-2026-12-20-A'] = { type: 'session', date: '2026-12-20', day: 'A', ex: { gobletsq: [{ kg: 20, reps: 8, d: 1 }] }, warm: {}, created: 1 };";
  await p.evaluate(`${log} GW_PHASE.start({kind:'krank',from:today(),to:addDays(today(),1),train:0,min:30,reha:false,sp:null})`);
  assert.deepStrictEqual(await at('2026-12-23', () => { hcClear(); return GW_PHASE.back(); }), { days: 3, easy: true });
  await at('2026-12-21', `${log} S.profile.phases = []; delete S.profile.phase; GW_PHASE.start({kind:'reise',from:today(),to:addDays(today(),1),train:0,min:30,reha:false,sp:null})`);
  assert.strictEqual(await at('2026-12-23', () => { hcClear(); return GW_PHASE.back(); }), null);
  await at('2026-12-21', `S.profile.phases = []; delete S.profile.phase; GW_PHASE.start(${NO})`);
  assert.deepStrictEqual(await at('2026-12-28', () => { hcClear(); return GW_PHASE.back(); }), { days: 8, easy: true });
  assert.strictEqual(await at('2026-12-28', () => { setDayAdj(0); return GW_PHASE.back(); }), null);
});

test('Ski abgehakt zählt nicht als Training der Ausnahme; freie Tage sind Pause, Reha-Tag kennt „geschafft“', async p => {
  const r = await p.evaluate(`(() => { GW_PHASE.start(${P}); const d = today(); actToggle(d, actsFor(d)[0].id); const w = weekPlanDays().find(x => x.dt === d), n = weekPlanDays().filter(x => x.train).length, z = weekPlanDays().every(x => x.train !== x.pause);
    GW_PHASE.day(d, 'reha'); const a = GW_PHASE.state().rehaDone, s = S.sessions[sidFor(d, FREE)]; s.wadd.forEach(x => { s.warm[x.ex] = 1; }); return [w.train, w.act, n, z, a, GW_PHASE.state().rehaDone]; })()`);
  assert.deepStrictEqual(r, [true, false, 2, true, false, true]);
});

// Kalender-Abo: buildICS in Termine zerlegen
const ICS = `(() => buildICS().replace(/\\r\\n /g, '').split('BEGIN:VEVENT').slice(1).map(e => { const g = k => (e.match(new RegExp('^' + k + '[^:\\\\r\\\\n]*:(.*)$', 'm')) || [])[1]; return { uid: g('UID').split('-').slice(2).join('-').split('@')[0], start: g('DTSTART'), end: g('DTEND'), sum: g('SUMMARY'), desc: g('DESCRIPTION'), rule: g('RRULE') || '', ex: (e.match(/^EXDATE:(.*)$/gm) || []).map(x => x.trim().slice(7)), alarm: /VALARM/.test(e) }; }))()`;
test('Kalender ohne Ausnahme: nur die wöchentlichen Termine, nichts ausgenommen', async p => {
  const L = await p.evaluate(ICS); assert.strictEqual(L.length, 4); assert.ok(L.every(e => e.rule && !e.ex.length && e.alarm));
});
test('Kalender in der Ausnahme: Plan-Termine und Kurse fallen aus, das Programm steht ganztägig da', async p => {
  const L = await p.evaluate(`(() => { S.profile.acts = [{ id: 'y', sp: 'yoga', min: 60, int: 1, wd: 4, from: '2026-01-01' }]; GW_PHASE.start(${P}); return ${ICS}; })()`);
  const W = L.filter(e => e.rule), D = L.filter(e => !e.rule);
  assert.deepStrictEqual(W.map(e => [e.uid, e.start, e.ex.join()]), [
    ['tag-A', '20261228T163000', '20261221T163000'], ['tag-B', '20261230T163000', '20261223T163000'], ['act-y', '20261231T163000', '20261224T163000'],
    ['tag-C', '20270101T163000', '20261225T163000'], ['tag-D', '20270103T110000', '20261227T110000']]);
  const prog = await p.evaluate(() => GW_PHASE.state().days.filter(d => d.what !== 'rest' && d.what !== 'reha').map(d => [d.d.replace(/-/g, ''), d.what]));
  assert.deepStrictEqual(D.map(e => [e.start, /Ganzkörper ohne Geräte/.test(e.sum) ? 'train' : '?']), prog); // Reha steht bewusst nie im Kalender
  assert.ok(D.every(e => !e.alarm && e.desc.length > 20)); assert.strictEqual(D[0].end, '20261222');
  assert.strictEqual(new Set(L.map(e => e.uid)).size, L.length);
});
test('Kalender: eine geplante Ausnahme nimmt nur ihre Tage aus, nach dem Beenden ist alles wie vorher', async p => {
  const r = await p.evaluate(`(() => { GW_PHASE.start({kind:'krank',from:addDays(today(),7),to:addDays(today(),9),train:0,min:30,reha:false,sp:null}); const a = ${ICS}; GW_PHASE.end(); return [a, ${ICS}]; })()`);
  assert.deepStrictEqual(r[0].map(e => [e.uid, e.start.slice(0, 8), e.ex.join()]), [['tag-A', '20261221', '20261228T163000'], ['tag-B', '20261223', '20261230T163000'], ['tag-C', '20261225', ''], ['tag-D', '20261227', '']]);
  assert.ok(r[1].length === 4 && r[1].every(e => !e.ex.length));
});
test('Kalender wird neu hochgeladen, wenn die Ausnahme beginnt, länger wird oder endet', async p => {
  const n = await p.evaluate(`(async () => { const up = []; window.GB_CONFIG = { url: 'https://x.test' }; S.profile.cal = { token: 'a'.repeat(28), on: 1 };
    DB.db = { doc: () => ({ set: async d => { if (d.ics) up.push(d.ics); } }) }; DB.ready = true; DB.readonly = false; const s = async () => { await syncCalDoc(); return up.length; }, st = n => GW_PHASE.start({kind:'krank',from:today(),to:addDays(today(),n),train:0,min:30,reha:false,sp:null});
    const r = [await s(), await s()]; st(2); r.push(await s(), await s()); st(4); r.push(await s()); GW_PHASE.end(); r.push(await s()); return r; })()`);
  assert.deepStrictEqual(n, [1, 1, 2, 2, 3, 4]);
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
    // Plan ohne Vorlauf, damit auch die laufende Woche zählt; Reha eingerichtet
    await p.evaluate(() => { window.GW_TODAY_BTN = true; localStorage.clear(); S.sessions = {}; S.baselines = {}; HC && Object.keys(HC).forEach(k => delete HC[k]);
      const it = ['gobletsq', 'dbbench', 'latpull', 'rdl'].map(ex => ({ ex, sets: 3, reps: '8–10', rir: '2' }));
      S.syncSettled = true; S.profile = { setup: 1, reha: true, rehaAreas: ['knee'], myPlan: { start: '2026-11-30', extra: {}, days: { A: { wd: 1, title: 'Ganzkörper', items: it }, B: { wd: 3, title: 'Ganzkörper', items: it }, C: { wd: 5, title: 'Ganzkörper', items: it }, D: { wd: 0, title: 'Ganzkörper', items: it } } } };
      applyPlan(); buildPrep(); });
    try { await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', e.message.split('\n').slice(0, 12).join('\n      ')); }
    await p.close();
  }
  await b.close();
  console.log(`${T.length - fail}/${T.length} bestanden`);
  process.exit(fail ? 1 : 0);
})();
