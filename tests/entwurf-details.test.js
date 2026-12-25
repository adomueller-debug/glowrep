// Tests für Tauschen (heute/immer), Startgewicht, Wechsel, Weniger Zeit, Studio-Geräte und Stillstand. Start: node tests/entwurf-details.test.js
const path = require('path'), assert = require('assert'), { chromium } = require('playwright');
const T = [], test = (n, f) => T.push([n, f]);
const setup = () => {
  const mk = L => L.map(x => ({ ex: x, sets: 3, reps: '8–12', type: 'w', rest: 90 }));
  const P = ensureMyPlan(); Object.keys(P.days).forEach(k => delete P.days[k]);
  P.days.A = { wd: 1, title: 'Push', items: mk(['dbbench', 'incline', 'latraise', 'facepull', 'pushdown']) };
  P.days.B = { wd: 3, title: 'Pull', items: mk(['latpull', 'csrow', 'curl']) };
  applyPlan(); hcClear();
  window.past = (ex, L) => L.forEach(([ago, kg, reps]) => { const d = addDays(today(), -ago), s = sess('x' + ago + ex, 'A', d, true); s.ex = Object.assign({}, s.ex, { [ex]: [{ kg, reps, d: 1 }, { kg, reps, d: 1 }, { kg, reps, d: 1 }] }); hcClear(); });
};
const at = () => { S.selDate = today(); openEx('A', 0); SH.pick = true; };

test('Tauschen zeigt vier Übungen für dieselben Muskeln, keine aus dem Training', async p => {
  const r = await p.evaluate(f => { eval('(' + f + ')()'); return GW_SWAP.data(); }, at.toString());
  assert.strictEqual(r.items.length, 4); assert.ok(r.always); assert.ok(r.items.every(x => x.like > 50 && x.like <= 100 && x.name && x.eq), JSON.stringify(r.items));
  assert.ok(!r.items.some(x => ['incline', 'dbbench'].includes(x.id)));
});
test('Nur heute: Plan bleibt', async p => {
  const r = await p.evaluate(f => { eval('(' + f + ')()'); const ok = GW_SWAP.pick('chestpress', false); return { ok, plan: DAYS.A.items[0].ex, now: itemFor('A', 0, today()).ex, next: itemFor('A', 0, addDays(today(), 7)).ex }; }, at.toString());
  assert.deepStrictEqual(r, { ok: true, plan: 'dbbench', now: 'chestpress', next: 'dbbench' });
});
test('Ab jetzt immer: Plan geändert, Sätze und Pause bleiben', async p => {
  const r = await p.evaluate(f => { eval('(' + f + ')()'); GW_SWAP.pick('chestpress', true); const x = DAYS.A.items[0]; return { ex: x.ex, sets: x.sets, reps: x.reps, rest: x.rest, now: itemFor('A', 0, today()).ex, n: dayItems('A', today()).length }; }, at.toString());
  assert.deepStrictEqual(r, { ex: 'chestpress', sets: 3, reps: '8–12', rest: 90, now: 'chestpress', n: 5 });
});
test('Ab jetzt immer nach einem erledigten Satz: alter Satz bleibt heute stehen, Rest mit der neuen Übung', async p => {
  const r = await p.evaluate(f => {
    const s = sess(sidFor(today(), 'A'), 'A', today(), true); s.ex = { dbbench: [{ kg: 20, reps: 8, d: 1 }] };
    eval('(' + f + ')()'); GW_SWAP.pick('chestpress', true); const L = dayItems('A', today());
    return { plan: DAYS.A.items[0].ex, show: dayOrder('A', today(), s).map(i => { const x = itemFor('A', i, today()); return x.ex + ':' + x.sets; }), next: itemFor('A', 0, addDays(today(), 7)).ex };
  }, at.toString());
  assert.strictEqual(r.plan, 'chestpress'); assert.strictEqual(r.next, 'chestpress');
  assert.deepStrictEqual(r.show.slice(0, 2), ['dbbench:1', 'chestpress:2']); assert.strictEqual(r.show.length, 6);
});
test('Startgewicht: gilt für das nächste Training, danach zählt der Verlauf', async p => {
  const r = await p.evaluate(() => {
    past('dbbench', [[7, 20, 10]]); const sid = sidFor(today(), 'A'), it = () => itemFor('A', 0, today()), a = prefill0(it(), sid, 0).kg;
    GW_EDIT.set('A', 0, 'kg', '27,5'); const b = [0, 1].map(i => prefill0(it(), sid, i).kg), shown = GW_TRAIN.detail('A').items[0].kg;
    const s = sess(sid, 'A', today(), true); s.ex = { dbbench: [{ kg: 26, reps: 8, d: 1 }] }; SH.draft = {}; hcClear(); const c = prefill0(it(), sid, 1).kg;
    SH.draft = {}; const d = prefill0(it(), 'later', 0).kg; return { a, b, shown, c, d };
  });
  assert.deepStrictEqual(r, { a: 20, b: [27.5, 27.5], shown: 27.5, c: 26, d: 26 });
});
test('Steigern: Schritt gilt für die Übung', async p => assert.strictEqual(await p.evaluate(() => { GW_EDIT.set('A', 0, 'inc', 1); return GW_TRAIN.detail('A').items[0].inc; }), 1));
test('Im Wechsel an und aus', async p => {
  const r = await p.evaluate(() => { const a = GW_TRAIN.detail('A').items[2]; GW_EDIT.pair('A', 2, true); const b = GW_TRAIN.detail('A').items[2], rest = DAYS.A.items[2].rest; GW_EDIT.pair('A', 2, false); const c = GW_TRAIN.detail('A').items[2]; return [a.next, a.pair, a.save, b.pair, rest, c.pair, DAYS.A.items.length]; });
  assert.strictEqual(typeof r[0], 'string'); assert.deepStrictEqual(r.slice(1), [false, r[2], true, 0, false, 5]); assert.ok(r[2] >= 3);
});
test('Weniger Zeit: 20 Minuten passen, zurück stellt alles wieder her', async p => {
  const r = await p.evaluate(() => { const vis = () => { const s = S.sessions[sidFor(today(), 'A')]; return dayItems('A', today()).filter((_, i) => !isSkipped(s, i)).length; }; const a = vis(); setDayAdj(3, 20); const b = vis(), m = dayDur('A', today()).train / 60; setDayAdj(3, 30); const c = vis(); setDayAdj(null); return { a, b, m, c, d: vis(), adj: S.profile.dayAdj || null }; });
  assert.strictEqual(r.a, 5); assert.ok(r.b < 5 && r.b >= 1 && (r.m <= 20 || r.b === 1), JSON.stringify(r)); assert.ok(r.c >= r.b); assert.strictEqual(r.d, 5); assert.strictEqual(r.adj, null);
});
test('Geräte im Studio: ausgeschaltet kommt nicht mehr als Vorschlag', async p => {
  const r = await p.evaluate(f => { const n = GW_STUDIO.list(); GW_STUDIO.set('eq:Langhantel', false); GW_STUDIO.set('ex:chestpress', false); eval('(' + f + ')()'); const ids = GW_SWAP.data().items.map(x => x.id), ok = [bkOk('bbbench', { place: 'gym' }), bkOk('dbbench', { place: 'gym' })]; GW_STUDIO.set('eq:Langhantel', true); GW_STUDIO.set('ex:chestpress', true); return { n: [n.eq.length, n.mach.length], ids, eq: ids.map(eqOf), ok, clean: S.profile.noEq || null }; }, at.toString());
  assert.ok(r.n[0] >= 6 && r.n[1] >= 8); assert.ok(!r.ids.includes('chestpress') && !r.eq.includes('Langhantel')); assert.deepStrictEqual(r.ok, [false, true]); assert.strictEqual(r.clean, null);
});
test('Stillstand: erkannt, Vorschlag übernommen; steigende Übung nicht', async p => {
  const r = await p.evaluate(() => {
    DAYS.A.items[3].reps = '12–15'; S.profile.myPlan.days.A.items[3].reps = '12–15';
    past('dbbench', [[42, 20, 8], [28, 22, 8], [14, 24, 8], [7, 26, 8]]); const none = GW_STALL.find();
    past('facepull', [[42, 15, 12], [35, 20, 12], [28, 20, 12], [14, 20, 12], [7, 20, 12]]); const x = GW_STALL.find(); GW_STALL.apply(); const it = DAYS.A.items[3];
    return { none, x, sets: it.sets, reps: it.reps, kg: planKg('facepull') };
  });
  assert.strictEqual(r.none, null); assert.strictEqual(r.x.ex, 'facepull'); assert.strictEqual(r.x.weeks, 5); assert.strictEqual(r.sets, 4); assert.strictEqual(r.reps, '10–12'); assert.ok(r.kg > 20);
});

test('Frag celado bietet „Wo komme ich nicht voran?“ nur bei Stillstand an', async p => {
  const r = await p.evaluate(() => { window.GLOWREP_SWIFTUI = 1; const has = () => askIdeas('home').some(x => x.k === 'stall'); const a = has(); past('dbbench', [[35, 20, 10], [28, 20, 10], [14, 20, 10], [2, 20, 10]]); return [a, has(), !!GW_STALL.find(), askIdeas('home').length <= 4]; });
  assert.deepStrictEqual(r, [false, true, true, true]);
});

(async () => {
  const b = await chromium.launch(); let fail = 0;
  for (const [n, f] of T) {
    const c = await b.newContext({ timezoneId: 'Europe/Vienna' }), p = await c.newPage(); await p.route(/^https?:/, r => r.abort());
    await p.clock.install({ time: new Date('2026-12-21T07:00:00+01:00') });
    await p.goto('file://' + path.resolve(__dirname, '../index.html')); await p.waitForFunction(() => typeof GW_SWAP === 'object' && typeof renderToday === 'function');
    try { await p.evaluate(setup); await f(p); console.log('ok  ', n); } catch (e) { fail++; console.log('FAIL', n, '\n     ', e.message.split('\n').slice(0, 14).join(' | ')); }
    await c.close();
  }
  await b.close(); process.exit(fail ? 1 : 0);
})();
