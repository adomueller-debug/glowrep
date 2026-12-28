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
  await check('Import übernimmt Gewichte als Startwert, unbekannte Namen bekommen ähnliche Vorschläge', async p => {
    const r = await p.evaluate(() => { S.sessions = {}; const o = GW_IMPORT.parse('Montag:\nKniebeuge 4x8 80kg\nKreuzheben 3x5 102,5 kg\nPlank 3x40 s'), kg = o.days[0].items.map(i => i.kg);
      GW_IMPORT.apply(o.days, 'replace'); hcClear(); const n = GW_IMPORT.search('Unterarmwalze').length;
      const c = GW_IMPORT.parse('title;start_time;exercise_title;set_type;weight_kg;reps\nA;2026-12-01;Bench Press;normal;60;8\nA;2026-12-01;Bench Press;normal;62,5;8').days[0].items[0].kg;
      return { kg, sq: nextKg(o.days[0].items[0].ex), dl: nextKg(o.days[0].items[1].ex), n, c }; });
    assert.deepStrictEqual(r, { kg: [80, 102.5, null], sq: 80, dl: 102.5, n: 12, c: 62.5 });
  });
  await check('Frag celado: Umfang von heute, kein doppelter Punkt nach dem Datum', async p => {
    const r = await p.evaluate(() => { S.sessions = { x: { date: today(), day: 'A', started: 1, finished: 2, ex: { legpress: [{ d: 1, kg: 100, reps: 10 }] } } }; hcClear(); return [askStats('heute').say, askBw().say]; });
    assert.match(r[0], /^Heute ein Training/); assert.match(r[0], /1\.?000 kg/); assert.ok(!/\.\./.test(r[1]), r[1]);
  });
  await check('Kalender-Link zurückziehen: neue Kennung auf dem Server, keine mehr im Profil, offline ändert sich nichts', async p => {
    const r = await p.evaluate(async () => {
      window.GB_CONFIG = { url: 'https://x.test' }; if (window.GB) GB.guest = false; let sent = null; const t = calToken(); S.profile.cal.link = 1; S.profile.cal.wk = '18:00';
      DB.readonly = false; DB.uid = 'u'; DB.db = { doc: () => ({ set: async () => { throw 1; } }) }; const off = await calRevoke(), keep = S.profile.cal.token === t;
      DB.db = { doc: q => ({ set: async v => { if (/calendar$/.test(q)) sent = v; } }) }; const ok = await calRevoke(); return { off, keep, ok, neu: sent.token !== t && sent.token.length === 28, leer: !/VEVENT/.test(sent.ics), cal: S.profile.cal }; });
    assert.deepStrictEqual(r, { off: false, keep: true, ok: true, neu: true, leer: true, cal: { wk: '18:00', on: 0 } });
  });
  await check('Beschwerden: celado schlägt sanftere Übungen im Plan vor, geändert wird erst mit swap, undo stellt alles her', async p => {
    const r = await p.evaluate(() => {
      const k = Object.keys(DAYS)[0], D = Object.keys(DAYS); D.forEach(x => S.profile.myPlan.days[x].items = S.profile.myPlan.days[x].items.filter(i => !kneeHeavy(i.ex)));
      D.slice(0, 2).forEach(x => S.profile.myPlan.days[x].items.unshift({ ex: 'hacksquat', sets: 4, reps: '6–10', rir: '2', note: 'Sitz 3' })); savePlan();
      const vor = JSON.stringify(S.profile.myPlan.days), L = GW_PAINPLAN.list(['knee']), t = L.items[0], gleich = JSON.stringify(S.profile.myPlan.days) === vor;
      const ok = GW_PAINPLAN.swap(t.ex, t.alt), it = DAYS[k].items[0], neu = [it.ex === t.alt, it.sets, it.reps], rest = GW_PAINPLAN.list(['knee']).hit;
      GW_PAINPLAN.undo(t.alt); return { n: L.items.length, hit: L.hit, von: t.ex, zwei: / und /.test(t.days), heavy: kneeHeavy(t.alt), gleich, ok, neu, rest, zurueck: JSON.stringify(S.profile.myPlan.days) === vor, leer: GW_PAINPLAN.list(['wrist']) };
    });
    assert.deepStrictEqual(r, { n: 1, hit: 1, von: 'hacksquat', zwei: true, heavy: false, gleich: true, ok: true, neu: [true, 4, '6–10'], rest: 0, zurueck: true, leer: { plan: true, hit: 0, items: [] } });
  });
  await check('Beschwerden: Vorschlag ist nie schon im Tag, nie eine harte Übung und läuft im Training ohne Verlust erledigter Sätze', async p => {
    const r = await p.evaluate(() => {
      const bad = []; painAreas().forEach(([k]) => GW_PAINPLAN.list([k]).items.forEach(i => { if (Object.keys(DAYS).some(d => DAYS[d].items.some(x => x.ex === i.ex) && DAYS[d].items.some(x => x.ex === i.alt)) || PAIN_HARD.test(i.alt)) bad.push(k + i.ex); }));
      const d = dayKeyFor(today()); S.profile.myPlan.days[d].items.unshift({ ex: 'hacksquat', sets: 3, reps: '8–12', rir: '2' }); savePlan();
      const s = sess(sidFor(today(), d), d, today(), true); s.started = 1; s.ex = { hacksquat: [{ d: 1, kg: 50, reps: 8 }] }; hcClear();
      const t = GW_PAINPLAN.list(['knee']).items.find(x => x.ex === 'hacksquat'); GW_PAINPLAN.swap('hacksquat', t.alt);
      const names = dayItems(d, today()).map((_, i) => itemFor(d, i, today()).ex); const plan = DAYS[d].items.some(x => x.ex === t.alt), da = names.includes('hacksquat') && names.includes(t.alt) && s.ex.hacksquat.length === 1;
      GW_PAINPLAN.undo(t.alt); const N = dayItems(d, today()).map((_, i) => itemFor(d, i, today())), h = N.filter(x => x.ex === 'hacksquat');
      return { bad, plan, da, back: DAYS[d].items[0].ex, rest: N.some(x => x.ex === t.alt), saetze: h.length === 1 && h[0].sets, ord: (s.ord || []).some(x => x === '+' + t.alt) };
    });
    assert.deepStrictEqual(r, { bad: [], plan: true, da: true, back: 'hacksquat', rest: false, saetze: 3, ord: false });
  });
  await check('Gewicht ändern und löschen: Startgewicht zieht mit, die Waage bringt Gelöschtes nicht zurück', async p => {
    const r = await p.evaluate(() => {
      S.profile.bw = [{ d: '2026-12-01', kg: 800 / 10 }, { d: '2026-12-10', kg: 79 }, { d: '2026-12-20', kg: 78, src: 'health', t: 5 }]; S.profile.bwStart = 80; const o = [];
      GW_BW.set('2026-12-01', '2026-12-02', 82); o.push(S.profile.bwStart, S.profile.bw.map(x => x.d + ':' + x.kg).sort().join());
      GW_BW.del('2026-12-20'); o.push(bwNow(), GW_BW.hidden({ d: '2026-12-20', t: 5 }), GW_BW.hidden({ d: '2026-12-20', t: Date.now() + 1000 }), GW_BW.hidden({ d: '2026-12-10', t: 5 }));
      GW_BW.del('2026-12-02'); o.push(S.profile.bwStart, GW_BW.set('2026-12-10', '2026-12-10', 500), S.profile.bw.length); return o;
    });
    assert.deepStrictEqual(r, [82, '2026-12-02:82,2026-12-10:79,2026-12-20:78', 79, true, false, false, 79, false, 1]);
  });
  await check('Geräte: jedes Studio hat seine Liste, fehlt ein Gerät, schlägt celado für den Plan etwas mit vorhandenem Gerät vor', async p => {
    const r = await p.evaluate(() => {
      const ex = Object.values(DAYS).flatMap(d => d.items).map(i => i.ex).find(x => eqOf(x) === 'Maschine'); GW_STUDIO.set('ex:' + ex, false, 'a'); const L = GW_PAINPLAN.gear('a'), t = L.items[0];
      GW_STUDIO.at('a'); const inA = studioHas(ex); GW_STUDIO.at('b'); const inB = studioHas(ex), none = GW_PAINPLAN.gear('b').hit;
      GW_PAINPLAN.swap(t.ex, t.alt); const weg = GW_STUDIO.list('a').miss.length; GW_STUDIO.set('ex:' + ex, true, 'a', true);
      return { hit: L.hit, von: t.ex === ex, da: studioHas(t.alt, 'a'), inA, inB, none, weg, at: S.profile.noEqAt || null, all: S.profile.noEq || null };
    });
    assert.deepStrictEqual(r, { hit: 1, von: true, da: true, inA: false, inB: true, none: 0, weg: 0, at: null, all: null });
  });
  await check('Eine Zielzeit: der Zeitraum des Plans folgt Zielgewicht und Tempo, Sätze zählen mit Aufwärmsätzen', async p => {
    const r = await p.evaluate(() => {
      S.profile.bw = []; S.profile.plan = Object.assign({}, S.profile.plan, { goal: 'fat', rate: '.5' }); const g = GW_QUICK.weight(76.4, 68.4, false), sp = +S.profile.plan.span; const D = Object.keys(DAYS)[0];
      return { weeks: g.weeks > 13, gleich: Math.abs(sp - g.weeks) <= 1, text: /undefined|NaN/.test(JSON.stringify(g)), D: !!D };
    });
    assert.deepStrictEqual(r, { weeks: true, gleich: true, text: false, D: true });
  });
  await check('Plan: ein laufendes Training steht nicht schon als erledigt da', async p => {
    const r = await p.evaluate(() => {
      const d = dayKeyFor(today()), sid = sidFor(today(), d), s = sess(sid, d, today(), true); s.started = Date.now(); s.ex = { [DAYS[d].items[0].ex]: [{ d: 1, kg: 50, reps: 8 }] };
      const t = () => { const x = GW_PLAN.week(0).find(y => y.today); return [x.logged, x.live]; }, a = [liveSid() === sid, ...t()]; s.finished = Date.now(); return a.concat(t()); });
    assert.deepStrictEqual(r, [true, false, true, true, false]);
  });
  await check('Satz-Art: Aufwärmsatz bekommt weniger Gewicht, zurück auf normal das alte', async p => {
    const r = await p.evaluate(() => {
      const d = dayKeyFor(today()) in DAYS ? dayKeyFor(today()) : Object.keys(DAYS)[0], i = DAYS[d].items.findIndex(x => (TRACK[x.ex] || {}).type === 'w'), sid = sidFor(today(), d), s = sess(sid, d, today(), true), it = itemFor(d, i, today());
      s.started = 1; s.ex = { [it.ex]: [{ kg: 100, reps: 8, d: 0 }] }; const alt = GW.live; GW.live = () => ({ key: d, d: today(), sid, s });
      GW.setKind(0, 'w', i); const w = { ...S.sessions[sid].ex[it.ex][0] }; GW.setKind(0, '', i); const n = { ...S.sessions[sid].ex[it.ex][0] }; GW.live = alt;
      return { leichter: w.kg > 0 && w.kg < 70, w: w.w, kg: n.kg, rest: 'wk' in n || 'w' in n };
    });
    assert.deepStrictEqual(r, { leichter: true, w: 1, kg: 100, rest: false });
  });
  await b.close(); process.exit(fail ? 1 : 0);
})();
