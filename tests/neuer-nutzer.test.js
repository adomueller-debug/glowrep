// Tests zu den Befunden aus dem Testlauf „neuer Nutzer“ (2026-12-26). Start: node tests/neuer-nutzer.test.js
// Lädt index.html im mitgelieferten Chromium (Playwright), ohne Netz und ohne Konto. Heute = Montag, 21.12.2026, 10 Uhr.
const path = require('path');
const { chromium } = require('playwright');
const assert = require('assert');

const T = [];
const test = (name, fn) => T.push([name, fn]);
const ACT = "S.profile.acts = [{ id: 'f', sp: 'fussball', min: 90, int: 3, wd: 0, from: '2026-01-01' }]";
const U = "{kind:'urlaub',from:addDays(today(),7),to:addDays(today(),13),train:2,min:30,reha:false,sp:'ski'}";
const K = n => `{kind:'krank',from:today(),to:addDays(today(),${n}),train:0,min:30,reha:false,sp:null}`;

test('krank vor dem Urlaub: der Urlaub bleibt mit denselben Tagen und beginnt nach dem Beenden wieder', async p => {
  const r = await p.evaluate(`(() => { GW_PHASE.start(${U}); const days = () => phaseDates(S.profile.phase.from, S.profile.phase.to).map(phaseWhat).join(), was = days();
    const pre = GW_PHASE.preview(${K(2)}); GW_PHASE.start(${K(2)}); const st = GW_PHASE.state(), ski = weekDates(0).some(d => actsFor(d).length), mid = S.profile.phase.kind; GW_PHASE.end();
    return { mid, ski, later: st.later, keep: pre.keep, lost: pre.lost, kind: S.profile.phase.kind, from: S.profile.phase.from, to: S.profile.phase.to, same: days() === was, nx: !!S.profile.phaseNext }; })()`);
  assert.deepStrictEqual(r, { mid: 'krank', ski: false, later: r.keep, keep: r.keep, lost: '', kind: 'urlaub', from: '2026-12-28', to: '2027-01-03', same: true, nx: false });
  assert.ok(/^Urlaub ab /.test(r.keep), r.keep);
});
test('krank bis in den Urlaub hinein: der Urlaub wird vorn gekürzt', async p => {
  const r = await p.evaluate(`(() => { GW_PHASE.start(${U}); GW_PHASE.start(${K(8)}); return [S.profile.phase.kind, S.profile.phaseNext.from, S.profile.phaseNext.to]; })()`);
  assert.deepStrictEqual(r, ['krank', '2026-12-30', '2027-01-03']);
});
test('krank abgelaufen: der Urlaub läuft von selbst an', async p => {
  await p.evaluate(`GW_PHASE.start(${U}); GW_PHASE.start(${K(2)})`);
  await p.clock.setFixedTime(new Date('2026-12-29T10:00:00'));
  const r = await p.evaluate(`(() => { GW_PHASE.state(); phaseTidy(); return [S.profile.phase && S.profile.phase.kind, S.profile.phase && S.profile.phase.to, !!S.profile.phaseNext, actsFor(today()).map(a => a.sp).join()]; })()`);
  assert.deepStrictEqual(r, ['urlaub', '2027-01-03', false, 'ski']);
});
test('gerade krank und einen späteren Urlaub eintragen: krank läuft weiter, der Urlaub wartet', async p => {
  const r = await p.evaluate(`(() => { GW_PHASE.start(${K(2)}); GW_PHASE.start(${U}); return [S.profile.phase.kind, S.profile.phaseNext.kind, S.profile.phaseNext.from]; })()`);
  assert.deepStrictEqual(r, ['krank', 'urlaub', '2026-12-28']);
});
test('überschneidet sich eine Reise mit dem Urlaub: Vorschau sagt, was wegfällt', async p => {
  const n = "{kind:'reise',from:addDays(today(),8),to:addDays(today(),20),train:2,min:30,reha:false,sp:null}";
  const r = await p.evaluate(`(() => { GW_PHASE.start(${U}); const v = GW_PHASE.preview(${n}); GW_PHASE.start(${n}); return [v.lost, v.keep, S.profile.phase.kind, !!S.profile.phaseNext]; })()`);
  assert.deepStrictEqual(r, ['Urlaub', '', 'reise', false]);
});
test('Sport für gestern nachgetragen ist erledigt, für heute nicht', async p => {
  const r = await p.evaluate(`(() => { const add = d => { S.selDate = d; openAct(null, 'day'); AS.sp = 'padel'; saveAct(); return actDone(d, actsFor(d)[0].id); }; return [add(addDays(today(), -1)), add(today())].map(Boolean); })()`);
  assert.deepStrictEqual(r, [true, false]);
});
test('aus „jede Woche“ wird ein Tag: der Haken bleibt', async p => {
  const r = await p.evaluate(`(() => { ${ACT}; const d = addDays(today(), -1); actToggle(d, 'f'); S.selDate = d; openAct('f', 'day'); AS.wk = false; saveAct(); const L = actsFor(d); return [L.length, L[0].id !== 'f', !!actDone(d, L[0].id)]; })()`);
  assert.deepStrictEqual(r, [1, true, true]);
});
test('„Lieber Sport“ ersetzt das Training heute, der Plan bleibt, Rückgängig stellt beides wieder her', async p => {
  const r = await p.evaluate(`(() => { const o = {}, k = dayKeyFor(today()), wd = JSON.stringify(WD_MAP); let undo; const t0 = toast; window.toast = (m, b, f) => { o.msg = m; undo = f; };
    S.selDate = today(); openAct(null, 'day', true); o.say = /ersetzt heute/.test($('#sheetIn').textContent); AS.sp = 'padel'; saveAct(); o.off = !(dayKeyFor(today()) in DAYS); o.sp = actsFor(today()).map(a => a.sp).join(); o.plan = JSON.stringify(WD_MAP) === wd;
    undo(); o.back = dayKeyFor(today()) === k && !actsFor(today()).length; return o; })()`);
  assert.deepStrictEqual(r, { msg: 'Padel statt Ganzkörper · Beine', say: true, off: true, sp: 'padel', plan: true, back: true });
});
test('Verschieben kennt feste Sporttage', async p => {
  const r = await p.evaluate(`(() => { ${ACT}; return GW_PLAN.base().map(x => [x.wd, x.acts.length]).filter(x => x[1]); })()`);
  assert.deepStrictEqual(r, [[0, 1]]);
});
test('Fitness: Tage vor dem Planstart sind nicht verpasst, erledigter Sport steht dabei', async p => {
  const r = await p.evaluate(`(() => { ${ACT}; S.profile.myPlan.start = '2026-12-21'; const d = addDays(today(), -1); actToggle(d, 'f'); return [GW_FIT(d).before, GW_FIT(d).did, GW_FIT(today()).before]; })()`);
  assert.deepStrictEqual(r, [true, ['Fußball'], false]);
});
test('Frag celado: Tage aus Plan und Tagebuch, nie ein geplantes Training als gemacht', async p => {
  const L = await p.evaluate(`(() => { ${ACT}; const y = addDays(today(), -1); actToggle(y, 'f'); const d = addDays(today(), -3); S.sessions[sidFor(d, dayKeyFor(d))] = { type: 'session', date: d, day: dayKeyFor(d), ex: { gobletsq: [{ kg: 20, reps: 8, d: 1 }] }, warm: {}, created: 1 }; hcClear();
    return ['Was habe ich gestern gemacht?', 'Was habe ich am Freitag gemacht?', 'Habe ich am Mittwoch trainiert?', 'Was steht heute an?', 'Was steht morgen an?', 'Wann ist mein nächstes Training?'].map(q => (askDays(q) || {}).say); })()`);
  assert.ok(/^Gestern hast du Fußball gemacht\. Ganzkörper[^.]* stand im Plan, ist aber nicht eingetragen\.$/.test(L[0]), L[0]);
  assert.ok(/hast du Ganzkörper[^.]* gemacht\.$/.test(L[1]), L[1]);
  assert.ok(/16\. Dezember ist nichts eingetragen\. Im Plan stand Ganzkörper[^.]*\.$/.test(L[2]), L[2]);
  assert.ok(/^Heute steht Ganzkörper[^.]* im Plan/.test(L[3]), L[3]);
  assert.strictEqual(L[4], 'Morgen hast du frei.');
  assert.ok(/^Dein nächstes Training ist heute: Ganzkörper/.test(L[5]), L[5]);
});
test('Frag celado: andere Fragen gehen weiter ans Modell', async p => {
  const L = await p.evaluate(() => ['Wie viel habe ich gestern gedrückt?', 'Soll ich heute trainieren?', 'Welche Muskeln habe ich gestern trainiert, waren es die Beine?', 'Kann ich morgen Beine machen?', 'Wie war mein Schlaf gestern?', 'Verschieb das Training auf morgen', 'Mach mir ein Training für heute', 'Ich habe heute nur 20 Minuten, mach ein kurzes Training', 'Was ist Kreatin?', 'Heute lieber Oberkörper trainieren', 'Trainiere ich morgens besser?', 'Mein Knie tut heute weh, was mache ich beim Training?', 'Was mache ich heute gegen Muskelkater?'].map(q => [q, (askDays(q) || {}).say]).filter(x => x[1]));
  assert.deepStrictEqual(L, []);
});
test('Anmelden: leere E-Mail meldet celado selbst', async p => {
  assert.ok(await p.evaluate(() => !/id="gateForm">/.test(document.documentElement.innerHTML)));
});

test('Plan-Wunsch: Wochentage aus eigenen Worten, nur wenn es eindeutig ist', async p => {
  const r = await p.evaluate(() => ['Training von Mittwoch auf Dienstag legen', 'Lieber Dienstag statt Mittwoch', 'statt Mittwoch am Dienstag', 'Tausche Montag und Freitag', 'Mittwochs auf Dienstag, nur diese Woche',
    'Ich will Montag und Mittwoch trainieren', 'Montag, Mittwoch, Freitag', '3-mal pro Woche', 'von Montag bis Freitag', 'nicht von Montag auf Dienstag legen'].map(x => { const w = GW_PLAN.wish(x); return w && [w.a, w.b, w.once].join(); }));
  assert.deepStrictEqual(r, ['3,2,false', '3,2,false', '3,2,false', '1,5,false', '3,2,true', null, null, null, null, null]);
});
test('Plan-Wunsch: legt den Tag jede Woche um und lässt sich zurücknehmen', async p => {
  const r = await p.evaluate(() => { const o = GW_PLAN.wishDo('Training von Mittwoch auf Dienstag legen'), now = [!!WD_MAP[2], !!WD_MAP[3]]; GW_PLAN.moveBase(o.b, o.a); return [o.ok, o.say, now, !!WD_MAP[3], GW_PLAN.wishDo('Von Samstag auf Dienstag legen').say]; });
  assert.deepStrictEqual(r, [true, 'Ab jetzt trainierst du am Dienstag statt am Mittwoch. Übungen und Gewichte bleiben.', [true, false], true, 'Am Samstag steht kein Training. Du trainierst am Montag, Mittwoch, Freitag und Sonntag.']);
});
test('Plan-Wunsch nur diese Woche: der Wochenplan bleibt', async p => {
  const r = await p.evaluate(() => { const o = GW_PLAN.wishDo('Mittwoch auf Dienstag legen, nur diese Woche'), d = weekDates(0); return [o.once, dayKeyFor(d[1]) in DAYS, dayKeyFor(d[2]) in DAYS, !!WD_MAP[3]]; });
  assert.deepStrictEqual(r, [true, true, false, true]);
});
test('Tauschen: das Gewicht geht vom bisherigen aus und gilt als geschätzt', async p => {
  const r = await p.evaluate(() => { S.profile.bw = [{ d: '2026-12-01', kg: 82 }]; const i = 1, d = today(), k = dayKeyFor(d), sid = sidFor(d, k); const was = startKg('chestpress');
    S.baselines.dbbench = { kg: 8, reps: 8 }; doSwap(k, d, i, 'chestpress', false); const it = itemFor(k, i, d), v = prefill(it, sid, 0), b = GW.before(it, sid, [], []); return { ex: it.ex, less: v.kg < was, kg: v.kg, est: b.est }; });
  assert.deepStrictEqual(r, { ex: 'chestpress', less: true, kg: 22.5, est: true });
});
test('Tauschen: Klimmzüge stehen für Neue nicht oben', async p => {
  const r = await p.evaluate(() => { S.profile.exp = '1'; S.selDate = today(); SH.day = dayKeyFor(today()); SH.idx = 2; return GW_SWAP.data().items.map(x => x.id); });
  assert.ok(r.length > 1 && !/pullup|chinup|neutralpull/.test(r[0]), r.join());
});
test('Sport von morgen lässt sich heute nicht abhaken', async p => {
  const r = await p.evaluate(`(() => { ${ACT}; const d = weekDates(0)[6], n = weekDates(-1)[6]; return [actToggle(d, 'f'), !!actDone(d, 'f'), /data-actdone/.test(actSection(d)), /data-actdone/.test(actSection(n))]; })()`);
  assert.deepStrictEqual(r, [false, false, false, true]);
});
test('Ski beginnt mit der Saison Dezember bis März, andere Sportarten ohne', async p => {
  const r = await p.evaluate(() => { GW_SPORTS.add('ski'); GW_SPORTS.add('rad'); return GW_SPORTS.get().sel.map(x => [x.k, x.s]); });
  assert.deepStrictEqual(r.sort(), [['rad', null], ['ski', [12, 3]]]);
});
test('übersprungenes Aufwärmen: die Restzeit steigt nicht', async p => {
  const r = await p.evaluate(() => { const d = today(), k = dayKeyFor(d), s = sess(sidFor(d, k), k, d, true); s.started = Date.now(); S.profile.warm = 'erg'; buildPrep(); const W = PW(s).filter(w => wg(w) === 'w'); if (W.length < 2) return 'zu wenig';
    s.warm = { [W[0].ex]: 1 }; const a = dayLeft(k, s); s.pend = { w: 1 }; s.wskip = Object.fromEntries(W.slice(1).map(w => [w.ex, 1])); const b = dayLeft(k, s); return b != null && b <= a; });
  assert.strictEqual(r, true);
});
test('Erfahrung ändert den Plan: celado sagt es', async p => {
  const r = await p.evaluate(() => { window.GLOWREP_SWIFTUI = true; const L = []; const t0 = toast; window.toast = m => L.push(m); S.profile = { isNew: 1 }; GW_QUICK.save({ goal: 'muscle', days: [1, 3, 5], min: 45, place: 'gym' }); GW_QUICK.first(3, 82); const a = L.filter(x => /Erfahrung/.test(x)).length; return a; });
  assert.strictEqual(r, 1);
});
test('nach dem Training gibt es kein „Verschiebung rückgängig“ mehr', async p => {
  const r = await p.evaluate(() => { const d = today(), m = addDays(d, 1); GW_PLAN.move(addDays(d, 2), d, 'swap', true); S.selDate = d; renderToday(); const a = !!document.getElementById('mvUndo'); const k = dayKeyFor(d), s = sess(sidFor(d, k), k, d, true); s.ex = { gobletsq: [{ kg: 10, reps: 8, d: 1 }] }; s.finished = 1; renderToday(); return [a, !!document.getElementById('mvUndo')]; });
  assert.deepStrictEqual(r, [true, false]);
});

test('Frag celado: Uhren, Apps und Sportarten führen auf die passende Seite', async p => {
  const r = await p.evaluate(() => ['Wie verbinde ich Whoop?', 'Kann ich Strava nutzen', 'Wie plane ich Fußball ein, wo eintragen?', 'Wann war ich zuletzt Joggen', 'Wie stark ist mein Bankdrücken'].map(q => (askHelp(q) || {}).page || null));
  assert.deepStrictEqual(r, ['apps', 'apps', 'sports', null, null]);
  assert.deepStrictEqual(await p.evaluate(() => ['Wie verbinde ich meine Uhr?', 'Armband koppeln', 'Training um 18 Uhr'].map(q => (askHelp(q) || {}).page || null)), ['apps', 'apps', null]);
  assert.deepStrictEqual(await p.evaluate(() => ['Wo kann ich Ski eintragen?', 'Skifahren einplanen'].map(q => (askHelp(q) || {}).say.split(' trägst')[0])), ['Ski fahren', 'Ski fahren']);
  assert.ok(!/whoop|strava/i.test(await p.evaluate(() => askHelp('Whoop verbinden').say)), 'keine fremden Namen');
});
test('Plan zeigt nur gewählte Uhrzeiten, Sport bekommt eine eigene', async p => {
  const r = await p.evaluate(`(() => { ${ACT}; const t = () => [GW_PLAN.base()[0].time, GW_PLAN.week(0)[0].time, GW_TRAIN.card('A').time], a = t(); GW_PLAN.baseTime('A', '18:00'); const b = t(); GW_SPORTS.time('f', '15:00'); const c = actLabel(actList()[0]); GW_SPORTS.time('f', ''); return [a, b, c, actLabel(actList()[0])]; })()`);
  assert.deepStrictEqual(r, [[null, null, null], ['18:00', '18:00', '18:00'], 'Fußball 15:00', 'Fußball']);
});
test('krank: vorher für heute eingetragener Sport ruht und kommt nach dem Beenden wieder', async p => {
  await p.evaluate("S.selDate = today(); openAct(null, 'day'); AS.sp = 'padel'; saveAct()"); await p.clock.setFixedTime(new Date('2026-12-21T11:00:00'));
  const r = await p.evaluate(`(() => { const n = () => actsFor(today()).length, a = n(); GW_PHASE.start(${K(2)}); const b = n(); GW_PHASE.end(); return [a, b, n()]; })()`);
  assert.deepStrictEqual(r, [1, 0, 1]);
});
test('„Training wiederherstellen“ nach „Lieber Sport“ nimmt den Sport wieder heraus', async p => {
  const r = await p.evaluate(() => { S.selDate = today(); openAct(null, 'day', true); AS.sp = 'padel'; saveAct(); S.tab = 'today'; renderToday(); const a = actsFor(today()).length; const b = document.querySelector('#app [data-ovr=""]'); b.click(); return [a, actsFor(today()).length, dayKeyFor(today()) in DAYS]; });
  assert.deepStrictEqual(r, [1, 0, true]);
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
