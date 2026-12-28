// Befunde der 20 KI-Tester vom 2026-12-28. Start: node tests/nachtlauf.test.js
const assert = require('assert'), path = require('path'), { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch(); let fail = 0;
  const check = async (name, fn) => { const p = await b.newPage(); try {
    await p.clock.setFixedTime(new Date('2026-12-21T10:00:00')); await p.route(/^https?:/, r => r.abort());
    await p.addInitScript(() => { window.GLOWREP_SWIFTUI = true; });
    await p.goto('file://' + path.resolve(__dirname, '../index.html')); await p.waitForFunction(() => typeof GW_QUICK === 'object' && typeof renderToday === 'function');
    await p.evaluate(() => { document.body.classList.remove('gated'); S.syncSettled = true; DB.ready = true; S.profile = { goals: {}, bw: [], isNew: 1 }; S.sessions = {}; applyPlan();
      GW_QUICK.save({ goal: 'muscle', days: [1, 3, 5], min: 45, place: 'gym', exp: 2 }); GW_QUICK.first(2, 80); S.selDate = today(); });
    await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', String(e.stack).split('\n').slice(0, 8).join(' | ')); } await p.close(); };

  await check('Volumen: „kg je Hand“ zählt für beide Hanteln, eine einzelne Hantel einmal', async p => {
    const r = await p.evaluate(() => [volKg('dbbench', { kg: 10, reps: 10 }), volKg('gobletsq', { kg: 10, reps: 10 }), volKg('legpress', { kg: 100, reps: 5 }), trSess({ started: 1, finished: 2, date: today(), ex: { dbbench: [{ d: 1, kg: 10, reps: 10 }] } }).vol]);
    assert.deepStrictEqual(r, [200, 100, 500, 200]);
  });
  await check('Plus rechnet vom Wert aus, 0 Wiederholungen gelten nicht als geschafft', async p => {
    const r = await p.evaluate(() => {
      const L = GW.live(), i = dayItems(L.key, L.d).findIndex((_, j) => itemFor(L.key, j, L.d).type === 'w'), it = itemFor(L.key, i, L.d), kg = () => num(L.s.ex[it.ex][0].kg), inc = incOf(it.ex, it.inc);
      GW.val(i, 0, 0, '14,5'); GW.step(i, 0, 0, 1); const plus = kg() - 14.5; GW.step(i, 0, 0, -1); const back = kg();
      GW.val(i, 0, 1, '0'); const zero = GW.tick(i, 0); GW.val(i, 0, 1, '8'); return { inc, plus, back, zero, ok: GW.tick(i, 0) };
    });
    assert.deepStrictEqual([r.plus, r.back, r.zero, r.ok], [r.inc, 14.5, false, true]);
  });
  await check('Frag celado findet die gerade trainierte Übung', async p => {
    const r = await p.evaluate(() => {
      const ids = Object.keys(EX).filter(id => TRACK[id] && TRACK[id].type === 'w' && !PREP_IDS.has(id)), bad = [];
      ids.forEach(id => { S.sessions = { x: { date: today(), day: 'A', started: 1, finished: 2, ex: { [id]: [{ d: 1, kg: 20, reps: 8 }] } } }; hcClear(); if (EX[askMatch(EX[id].n)].n !== EX[id].n) bad.push(id); });
      return bad;
    });
    assert.deepStrictEqual(r, []);
  });
  await check('Wochenleiste: Tage vor dem Plan sind keine Trainingstage, der erste Plan-Tag schon', async p => {
    const r = await p.evaluate(() => { const f = planFrom(), D = GW_DAYS(addDays(today(), -14), 29); return { f, vor: D.filter(d => d.date < f && d.date < today() && !d.rest).length, ab: D.filter(d => d.date >= f && !d.rest).length }; });
    assert.strictEqual(r.vor, 0); assert.ok(r.ab > 3, JSON.stringify(r));
  });
  await check('Knie: „Sanfter“ schlägt nie eine Übung vor, die das Knie stark beugt', async p => {
    const r = await p.evaluate(() => { const all = Object.keys(EX).filter(id => TRACK[id] && !PREP_IDS.has(id) && TRACK[id].type === 'w'), k = dayKeyFor(today()), out = [];
      all.forEach(id => { DAYS[k].items[0] = Object.assign({}, DAYS[k].items[0], { ex: id }); painResolve('Knie tut weh').load.forEach(l => { if (!kneeHeavy(l.ex) || (l.alt && kneeHeavy(l.alt))) out.push(l.ex + '>' + l.alt); }); }); return [...new Set(out)]; });
    assert.deepStrictEqual(r, []);
  });
  await check('Push, Pull, Beine: Push ohne Bizeps und hintere Schulter, Pull ohne Trizeps', async p => {
    const r = await p.evaluate(() => [1, 2, 3].flatMap(exp => [45, 60, 75].map(min => { const B = bkBuild({ goal: 'muscle', exp, days: [1, 3, 5], min, place: 'gym', split: 'ppl' }), m = t => { const d = B.days.find(x => x.title === t); return d ? d.items.map(i => (musOf(i.ex) || [[]])[0]).flat() : ['fehlt']; }; return [m('Push'), m('Pull')]; })));
    r.forEach(([a, z]) => { assert.ok(!a.includes('fehlt') && !z.includes('fehlt')); assert.ok(!a.includes('bi') && !a.includes('rdelt') && !a.includes('lat'), a.join()); assert.ok(!z.includes('tri') && !z.includes('chest'), z.join()); });
  });
  await check('Auf 20 Minuten kürzen: höchstens 20 mit Aufwärmen, zurück ist alles wieder da', async p => {
    const r = await p.evaluate(() => { S.sessions = {}; const k = dayKeyFor(today()), t = () => { const d = dayDur(k, today()); return Math.round((d.warm + d.train) / 60); }, a = t(); setDayAdj(3, 20); const c = t(); setDayAdj(null); return [a, c, t()]; });
    assert.ok(r[0] > 30 && r[1] <= 20 && r[1] >= 12, r.join()); assert.strictEqual(r[2], r[0]);
  });
  await check('Training beenden stoppt die Pause', async p => {
    const r = await p.evaluate(() => { startTimer(90, 'Test'); const an = !!TM.id; openFinish(); return [an, !!TM.id]; });
    assert.deepStrictEqual(r, [true, false]);
  });
  await check('Zweites freies Training: kein Knopf, der nur das fertige zeigt', async p => {
    const r = await p.evaluate(() => { const a = !!freeGo(); S.sessions[sidFor(today(), FREE)] = { date: today(), day: FREE, started: 1, finished: 2, ex: {} }; return [a, !!freeGo()]; });
    assert.deepStrictEqual(r, [true, false]);
  });
  await b.close(); process.exit(fail ? 1 : 0);
})();
