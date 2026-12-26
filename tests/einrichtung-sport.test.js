// Einrichtung mit anderem Sport: Tage vorschlagen, Beine mit Abstand zum Spiel, Vorschlag nach später eingetragenem Sport
const assert = require('assert'), path = require('path'), { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch(); let fail = 0;
  const check = async (name, fn) => { const p = await b.newPage(); try {
    await p.clock.setFixedTime(new Date('2026-12-21T10:00:00')); await p.route(/^https?:/, r => r.abort());
    await p.addInitScript(() => { window.GLOWREP_SWIFTUI = true; window.__m = []; const h = { postMessage: m => { if (m) window.__m.push(m); return Promise.resolve(null); } }; window.webkit = { messageHandlers: new Proxy({}, { get: () => h }) }; });
    await p.goto('file://' + path.resolve(__dirname, '../index.html')); await p.waitForFunction(() => typeof GW_AROUND === 'object' && typeof renderToday === 'function');
    await p.evaluate(() => { document.body.classList.remove('gated'); S.syncSettled = true; DB.ready = true; S.profile = { goals: {}, bw: [], isNew: 1 }; S.sessions = {}; applyPlan(); });
    await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', String(e.stack).split('\n').slice(0, 12).join(' | ')); } await p.close(); };
  const FB = [{ k: 'fussball', days: [{ wd: 3 }, { wd: 0, game: true }] }], A = { goal: 'both', days: [1, 4, 6], min: 45, place: 'gym', exp: 3 };
  const wk = p => p.evaluate(() => WD_ORDER.map(w => Object.values(S.profile.myPlan.days).find(d => d.wd === w)).filter(Boolean).map(d => [d.wd, d.title]));

  await check('Ohne anderen Sport bleiben die üblichen Tage', async p => {
    const r = await p.evaluate(() => { GW_QUICK.sports([]); return [2, 3, 4, 5].map(n => GW_QUICK.suggest(n)); });
    assert.deepStrictEqual(r.map(x => x.days), [[1, 4], [1, 3, 5], [1, 2, 4, 5], [1, 2, 3, 5, 6]]); assert.strictEqual(r[1].why + r[1].head, '');
  });
  await check('Fußball Mittwoch, Spiel Sonntag: Montag, Donnerstag, Samstag', async p => {
    const r = await p.evaluate(l => { GW_QUICK.sports(l); return GW_QUICK.suggest(3); }, FB);
    assert.deepStrictEqual(r.days, [1, 4, 6]); assert.strictEqual(r.head, 'Mittwoch und Sonntag bleiben für Fußball frei.');
    assert.strictEqual(r.why, 'Am Donnerstag sind es noch drei Tage bis zum Spiel. Dort kommen die Beine dran.'); assert.deepStrictEqual(r.marks, { 0: 'Spiel', 3: 'Fußball' });
  });
  await check('Vorschlag meidet Sporttage, solange genug Tage frei sind', async p => {
    const r = await p.evaluate(() => { const out = []; for (const l of [[[1, 0]], [[2, 0], [4, 0]], [[6, 1]], [[0, 1], [2, 0], [4, 0]], [[3, 1], [6, 1]]]) { GW_QUICK.sports([{ k: 'fussball', days: l.map(([wd, g]) => ({ wd, game: !!g })) }]); for (const n of [2, 3, 4]) { const s = GW_QUICK.suggest(n); out.push([l.map(x => x[0]), n, s.days]); } } return out; });
    r.forEach(([sp, n, d]) => { assert.strictEqual(d.length, n); assert.ok(!d.some(w => sp.includes(w)), JSON.stringify([sp, n, d])); });
  });
  await check('Plan: keine Beine am Tag vor und nach dem Spiel, Woche zeigt Training und Sport', async p => {
    const r = await p.evaluate(([l, a]) => { GW_QUICK.sports(l); const r = GW_QUICK.save(a); r.legs = Object.values(S.profile.myPlan.days).map(d => [d.wd, d.items.some(it => (musOf(it.ex) || [[]])[0].some(k => END_LEGS.includes(k)))]); r.prof = [S.profile.plan.goal, S.profile.plan.rate, S.profile.exp, S.profile.bk.goal, S.profile.bk.exp]; return r; }, [FB, A]);
    assert.strictEqual(r.say, 'Dreimal Studio, zweimal Fußball.');
    assert.deepStrictEqual(r.week.map(x => [x.wd, x.title, x.note || '']), [[1, 'Oberkörper', 'Beine erholen sich vom Spiel'], [3, 'Fußball', ''], [4, 'Unterkörper', ''], [6, 'Oberkörper', 'morgen ist Spiel'], [0, 'Fußballspiel', '']]);
    assert.deepStrictEqual(Object.fromEntries(r.legs), { 1: false, 4: true, 6: false }); assert.deepStrictEqual(r.prof, ['recomp', '0.25', '2', 'muscle', 3]); assert.ok(r.week.every(x => x.min > 0));
  });
  await check('Nochmal durch die Fragen: Sport und Plan stehen nicht doppelt da', async p => {
    const r = await p.evaluate(([l, a]) => { GW_QUICK.sports(l); GW_QUICK.save(a); GW_QUICK.sports([{ k: 'fussball', days: [{ wd: 2 }] }]); const r = GW_QUICK.save(Object.assign({}, a, { days: [1, 4, 6], goal: 'strength' })); return [r.week.length, actList().length, S.profile.plan.goal, r.split]; }, [FB, A]);
    assert.deepStrictEqual(r, [4, 1, 'strength', 'full']);
  });
  await check('Erfahrung schon beantwortet: vor dem ersten Training fragt celado nur noch nach dem Gewicht', async p => {
    const r = await p.evaluate(a => { GW_QUICK.save(a); const x = [GW_QUICK.ask('A')]; const g = GW_QUICK.weight(82, null); x.push(GW_QUICK.ask('A'), g, S.profile.bwGoal); GW_QUICK.weight(82, 78); x.push(S.profile.bwGoal); return x; }, A);
    assert.deepStrictEqual([r[0], r[1], r[2].kg, r[2].to, r[3], r[4]], [true, false, 82, 79.5, 79.5, 78]); assert.ok(r[2].weeks >= 11 && r[2].weeks <= 14);
  });
  await check('„Etwas ändern“ behält ein selbst gewähltes Zielgewicht, ein Vorschlag wird neu gerechnet', async p => {
    const r = await p.evaluate(a => { const g = () => S.profile.bwGoal, x = []; GW_QUICK.save(a); GW_QUICK.weight(76, 73); GW_QUICK.save(a); x.push(g()); GW_QUICK.weight(76, 73.5); GW_QUICK.save(Object.assign({}, a, { goal: 'fat' })); x.push(g()); GW_QUICK.weight(76, 73); GW_QUICK.save(Object.assign({}, a, { goal: 'strength' })); x.push(g()); return x; }, A);
    assert.deepStrictEqual(r, [73, 71, null]);
  });
  await check('Tage-Band: Haken erst nach dem Training, nicht schon nach dem ersten Satz', async p => {
    const r = await p.evaluate(a => { GW_QUICK.save(a); const dt = today(), key = dayKeyFor(dt), sid = sidFor(dt, key), ex = itemFor(key, 0, DAYS[key]).ex, f = () => [GW_DAYS(dt, 1)[0].logged, weekDayData(0).find(d => d.date === dt).logged].join(), x = [];
      const s = S.sessions[sid] = { date: dt, day: key, started: Date.now(), ex: { [ex]: [{ kg: 40, r: 10, d: 1 }] } }; x.push(liveSid() === sid, f()); s.finished = Date.now(); x.push(f()); return x; }, A);
    assert.deepStrictEqual(r, [true, 'false,false', 'true,true']);
  });
  await check('Start ohne Antwort vom Schrift-Server: die App lädt trotzdem', async () => {
    const q = await b.newPage(); await q.route(/^https?:/, r => /fonts\.googleapis/.test(r.request().url()) ? new Promise(() => {}) : r.abort());
    q.goto('file://' + path.resolve(__dirname, '../index.html'), { waitUntil: 'commit' }).catch(() => {});
    let ok = false; for (let i = 0; i < 50 && !ok; i++) { ok = await Promise.race([q.evaluate(() => typeof GW_DAYS === 'function').catch(() => false), new Promise(r => setTimeout(() => r(false), 300))]); if (!ok) await new Promise(r => setTimeout(r, 100)); }
    await q.close(); assert.ok(ok);
  });
  await check('Alle Trainingstage am Spiel: trotzdem einmal Beine pro Woche', async p => {
    const r = await p.evaluate(() => { GW_QUICK.sports([{ k: 'fussball', days: [{ wd: 0, game: true }] }]); GW_QUICK.save({ goal: 'muscle', days: [1, 6], min: 45, place: 'gym' }); return 1; }); assert.ok(r);
    assert.deepStrictEqual(await wk(p), [[1, 'Ganzkörper'], [6, 'Oberkörper']]);
  });
  const late = (p, days, l) => p.evaluate(([d, l]) => { GW_QUICK.save({ goal: 'muscle', days: d, min: 45, place: 'gym', exp: 2 }); GW_QUICK.sports(l); return GW_AROUND.look(); }, [days, l]);
  await check('Fußball später eingetragen: Vorschlag, übernehmen, rückgängig', async p => {
    const r = await late(p, [1, 3, 5], FB); assert.strictEqual(r.say, 'Fußball passt noch nicht zum Plan.'); assert.strictEqual(r.rows.length, r.sub.includes('drei') ? 3 : r.rows.length);
    assert.ok(r.rows.some(x => x.t === 'Montag Oberkörper' && x.s === 'Beine erholen sich vom Spiel'), JSON.stringify(r)); assert.ok(r.rows.some(x => /^Mittwoch wird /.test(x.t) && x.s === 'Mittwoch ist schon Fußball'));
    const n = await p.evaluate(() => { const w = JSON.stringify(S.profile.myPlan.days); GW_AROUND.apply(); return [w !== JSON.stringify(S.profile.myPlan.days), GW_AROUND.look()]; }); assert.deepStrictEqual(n, [true, null]);
    assert.ok(!(await wk(p)).some(([w]) => w === 3 || w === 0)); assert.strictEqual((await wk(p)).length, 3);
  });
  await check('„So lassen“: dieselbe Frage kommt nicht wieder, nach neuem Sporttag schon', async p => {
    await late(p, [1, 3, 5], FB); const r = await p.evaluate(() => { GW_AROUND.skip(); const a = GW_AROUND.look(); const b = !!GW_AROUND.look(true); GW_SPORTS.day('fussball', 5); return [a, b, !!GW_AROUND.look()]; }); assert.deepStrictEqual(r, [null, true, true]);
  });
  await check('Ganzer Beintag vor dem Spiel: Tage tauschen, eigene Übungen bleiben', async p => {
    const r = await p.evaluate(() => { GW_QUICK.save({ goal: 'muscle', days: [2, 4, 6], min: 45, place: 'gym', exp: 3 }); const B = bkBuild({ days: [2, 4, 6], split: 'ppl', exp: 3 }), K = Object.keys(S.profile.myPlan.days); K.forEach((k, i) => { Object.assign(S.profile.myPlan.days[k], { title: B.days[i].title, items: B.days[i].items }); }); applyPlan(); const legs = JSON.stringify(B.days[2].items);
      GW_QUICK.sports([{ k: 'fussball', days: [{ wd: 0, game: true }] }]); const L = GW_AROUND.look(); GW_AROUND.apply(); const d = Object.values(S.profile.myPlan.days).find(x => x.title === 'Beine'); return [L.rows, d.wd, JSON.stringify(d.items) === legs]; });
    assert.ok(r[1] !== 6 && r[2], JSON.stringify(r)); assert.strictEqual(r[0].length, 2);
  });
  await check('Yoga oder passender Sport: kein Vorschlag', async p => {
    assert.strictEqual(await late(p, [1, 3, 5], [{ k: 'yoga', days: [{ wd: 3 }] }]), null); assert.strictEqual(await late(p, [1, 3, 5], [{ k: 'padel', days: [{ wd: 6 }] }]), null);
  });
  await check('Spiel umschalten und Sportzeile für Home', async p => {
    const r = await p.evaluate(l => { GW_QUICK.sports(l); const g = GW_SPORTS.get().sel[0], d = g.days.find(x => x.wd === 0); GW_SPORTS.game(d.id, false); return [g.play, d.game, d.int, GW_SPORTS.get().sel[0].days.find(x => x.wd === 0).game, GW_SPORTS.line()]; }, FB);
    assert.deepStrictEqual(r, [true, true, 3, false, 'Fußball am Mittwoch und Sonntag']);
  });
  await b.close(); process.exit(fail ? 1 : 0);
})();
