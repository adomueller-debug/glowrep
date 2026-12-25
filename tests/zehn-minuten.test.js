// Nur 10 Minuten (GW_MINI): zwei Übungen im Wechsel, zählt voll, lässt sich zurücknehmen
const assert = require('assert'), path = require('path'), { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch(); let fail = 0;
  const check = async (name, fn) => { const p = await b.newPage(); try {
    await p.clock.setFixedTime(new Date('2026-12-21T10:00:00')); await p.route(/^https?:/, r => r.abort());
    await p.addInitScript(() => { window.GLOWREP_SWIFTUI = true; const h = { postMessage: () => Promise.resolve(null) }; window.webkit = { messageHandlers: new Proxy({}, { get: () => h }) }; });
    await p.goto('file://' + path.resolve(__dirname, '../index.html')); await p.waitForFunction(() => typeof GW_MINI === 'object' && typeof renderToday === 'function');
    await p.evaluate(() => { document.body.classList.remove('gated'); S.syncSettled = true; DB.ready = true; const I = (ex, sets, type) => ({ ex, sets, reps: '8–10', rest: 120, type: type || 'w' });
      S.profile = { goals: {}, bw: [{ d: '2026-12-01', kg: 80 }], setup: 1, myPlan: { start: '2026-11-30', extra: {}, days: { A: { wd: 1, title: 'Push', items: [I('dbbench', 4), I('latraise', 3), I('latpull', 3), I('rdl', 3)] }, B: { wd: 4, title: 'Beine', items: [I('legpress', 3), I('calf', 3)] } } } }; S.sessions = { 's-2026-12-14-A': { type: 'session', date: '2026-12-14', day: 'A', warm: {}, finished: 1, ex: { dbbench: [0, 1, 2, 3].map(() => ({ kg: 30, reps: 8, d: 1, ts: 1 })) } } }; hcClear(); applyPlan(); buildPrep(); });
    await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', String(e.stack).split('\n').slice(0, 14).join(' | ')); } await p.close(); };
  await check('Zwei Übungen für verschiedene Muskeln, leichter Satz zuerst, Gewicht 10 % leichter', async p => {
    const r = await p.evaluate(() => { GW_MINI.on(true, 0); const k = dayKeyFor(today()), s = S.sessions[sidFor(today(), k)]; return { i: GW_MINI.info(), g: ssGroups(k, today(), s).length, min: dayDur(k, today()).total / 60, first: s.ex.dbbench[0] }; });
    assert.strictEqual(r.i.items.length, 2); assert.notStrictEqual(r.i.groups[0], r.i.groups[1]); assert.ok(r.i.items[0].kg >= 26 && r.i.items[0].kg <= 28); assert.ok(r.i.items[0].warm && r.first.w === 1 && r.first.kg < 20);
    assert.ok(r.i.items.every(x => x.sets === 2)); assert.strictEqual(r.g, 1); assert.ok(r.min >= 7 && r.min <= 12.5, 'Dauer ' + r.min); assert.strictEqual(r.i.next, 'Donnerstag');
  });
  await check('Andere Übungen, danach alles wie geplant', async p => {
    const r = await p.evaluate(() => { const k = dayKeyFor(today()), sid = sidFor(today(), k), f = () => ssVis(k, today(), S.sessions[sid]).map(i => itemFor(k, i, today())).map(i => i.ex + i.sets).join(); sess(sid, k, today(), true); const a = f(), d0 = dayDur(k, today()).total; GW_MINI.on(false, 0); const b = f(); GW_MINI.on(false, 1); const c = f(); GW_MINI.off(); const s = S.sessions[sid]; return { a, b, c, e: f(), d: [d0, dayDur(k, today()).total], s: JSON.stringify(s), left: [s.mini, s.ssx, s.ord, s.noWarm, s.short, s.ex.dbbench] }; });
    assert.notStrictEqual(r.b, r.c); assert.strictEqual(r.a, r.e); assert.strictEqual(r.d[0], r.d[1], r.d + r.s); assert.ok(r.left.every(x => x == null), JSON.stringify(r.left));
  });
  await check('Zählt voll für die Woche, „Noch eine Übung“ macht weiter', async p => {
    const r = await p.evaluate(() => { const k = dayKeyFor(today()), sid = sidFor(today(), k); GW_MINI.on(false, 0); S.selDate = today(); liveStart(); const i = ssVis(k, today(), S.sessions[sid])[0]; GW.tick(i, 0); GW.tick(i, 1); const kg = S.sessions[sid].ex.dbbench.map(x => x.kg); const s = S.sessions[sid]; s.finished = Date.now(); hcClear(); const n = weekCount(monday(today())), can = GW_MINI.canMore(sid); GW_MINI.more(sid); return { n, can, kg, vis: ssVis(k, today(), s).length, run: !s.finished && !!s.started, no: GW_MINI.can() }; });
    assert.deepStrictEqual([r.n, r.can, r.vis, r.run, r.no], [1, true, 3, true, false]); assert.ok(r.kg[1] === 30 && r.kg[0] < 20, JSON.stringify(r.kg));
  });
  await check('Knie-Beschwerden: keine Kniebeugen, Kürzung steht nicht im Plan', async p => {
    const r = await p.evaluate(() => { const k = dayKeyFor(today()), I = ex => ({ ex, sets: 3, reps: '8–10', rest: 90, type: 'w' }); S.profile.myPlan.days[k].items = [I('gobletsq'), I('dbbench'), I('latpull'), I('rdl')]; applyPlan();
      const all = P => P.flat().map(i => dayItems(k, today())[i].ex), a = all(GW_MINI.pairs(k, today())); S.profile.reha = true; S.profile.rehaAreas = ['knee']; buildPrep(); const b = all(GW_MINI.pairs(k, today()));
      const m = dayMin(k); GW_MINI.on(false, 0); return [a.includes('gobletsq'), b.includes('gobletsq'), b.length > 1, m === dayMin(k), dayMin(k, today()) < m]; });
    assert.deepStrictEqual(r, [true, false, true, true, true]);
  });
  await check('Erstes Training: Startfragen setzen den leichten Satz nach', async p => {
    const r = await p.evaluate(() => { const k = dayKeyFor(today()); S.sessions = {}; S.profile.bw = []; S.profile.quick = { d: '' }; hcClear(); GW_MINI.on(false, 0); const f = () => S.sessions[sidFor(today(), k)]; const before = !!(f().ex || {}).dbbench;
      GW_QUICK.first(2, 80, false); const s = f(), i = GW_MINI.info(); return { before, mini: !!s.mini, w: s.ex.dbbench && s.ex.dbbench[0].w, kg: s.ex.dbbench && s.ex.dbbench[0].kg, work: i.items[0].kg, n: i.items.length }; });
    assert.ok(!r.before && r.mini && r.w === 1 && r.kg < r.work && r.n === 2, JSON.stringify(r));
  });
  await check('Vier Sätze im Wechsel: leichter Satz, andere Übung, Arbeitssatz, andere Übung', async p => {
    const r = await p.evaluate(() => { const k = dayKeyFor(today()), sid = sidFor(today(), k), out = [], rest = [], count = []; GW_MINI.on(false, 0); S.selDate = today(); liveStart(); const s = S.sessions[sid];
      const rows = ssVis(k, today(), s).map(i => GW.item(GW.live(), i).rows.length); for (let n = 0; n < 9; n++) { const st = liveStep(s, k, today()); if (!st || st.g !== 't') break; const it = GW.item(GW.live(), st.idx), j = it.rows.findIndex(x => !x.d); out.push(it.ex + (it.rows[j].w ? ' leicht' : '')); if (!GW.tick(st.idx, j)) { out.push('fehlt'); break; } rest.push(!!($('#timer').classList.contains('on') && TM.end)); stopTimer(); const T = GW.model() ? GW.model().blocks.find(b => b.g === 't').items : []; count.push(T.reduce((a, x) => a + x.done, 0) + '/' + T.reduce((a, x) => a + x.sets, 0)); }
      return { rows, out, rest, count, sum: trSess(s).sets }; });
    assert.deepStrictEqual(r.rows, [2, 2]); assert.deepStrictEqual(r.count, ['1/4', '2/4', '3/4', '4/4']); assert.strictEqual(r.sum, 4); assert.deepStrictEqual(r.rest.slice(0, 3), [false, true, false]); assert.strictEqual(r.out.length, 4, r.out.join()); assert.ok(/leicht/.test(r.out[0])); assert.strictEqual(r.out[1], r.out[3]); assert.strictEqual(r.out[0].split(' ')[0], r.out[2]); assert.notStrictEqual(r.out[0].split(' ')[0], r.out[1]);
  });
  await b.close(); process.exit(fail ? 1 : 0);
})();
