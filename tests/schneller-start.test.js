// Schneller Start: drei Fragen, Plan steht, Erfahrung und Gewicht erst vor dem ersten Training
const assert = require('assert'), path = require('path'), { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch(); let fail = 0;
  const check = async (name, fn) => { const p = await b.newPage(); try {
    await p.clock.setFixedTime(new Date('2026-12-21T10:00:00')); await p.route(/^https?:/, r => r.abort());
    await p.addInitScript(() => { window.GLOWREP_SWIFTUI = true; window.__m = []; const h = { postMessage: m => { if (m) window.__m.push(m); return Promise.resolve(null); } }; window.webkit = { messageHandlers: new Proxy({}, { get: () => h }) }; });
    await p.goto('file://' + path.resolve(__dirname, '../index.html')); await p.waitForFunction(() => typeof GW_QUICK === 'object' && typeof renderToday === 'function');
    await p.evaluate(() => { document.body.classList.remove('gated'); S.syncSettled = true; DB.ready = true; S.profile = { goals: {}, bw: [], isNew: 1 }; S.sessions = {}; applyPlan(); });
    await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', String(e.stack).split('\n').slice(0, 8).join(' | ')); } await p.close(); };
  const A = { goal: 'muscle', days: [1, 3, 5], min: 45, place: 'gym' }, types = p => p.evaluate(() => window.__m.map(m => m.type));
  await check('Erster Start öffnet die drei Fragen statt des langen Assistenten', async p => {
    await p.evaluate(() => { window.__m = []; S.wzShown = false; renderToday(); }); await p.waitForFunction(() => window.__m.some(m => m.type === 'quick'));
    assert.ok(!(await p.evaluate(() => document.querySelector('#sheet').classList.contains('show'))));
  });
  for (const place of ['gym', 'homedb', 'homebw', 'out']) for (const goal of ['muscle', 'strength', 'fat', 'fit', 'health']) await check(`Plan für ${goal}, ${place}`, async p => {
    const r = await p.evaluate(a => GW_QUICK.save(a), Object.assign({}, A, { place, goal, days: [6, 1, 3] })); assert.deepStrictEqual(r.days.map(d => d.wd), [1, 3, 6]);
    assert.ok(r.days.every(d => d.names.length >= 2 && d.title && d.ex)); assert.ok(await p.evaluate(() => !needsSetup() && S.profile.plan.goal && S.profile.exp === '1'));
  });
  await check('Vor dem ersten Training kommt die Frage, danach startet es mit Gewichten', async p => {
    await p.evaluate(a => GW_QUICK.save(a), A); await p.evaluate(() => { window.__m = []; S.selDate = today(); liveStart(); });
    assert.ok((await types(p)).includes('firstStart')); assert.ok(!(await p.evaluate(() => Object.values(S.sessions).some(s => s && s.started))));
    const r = await p.evaluate(() => { window.__m = []; GW_QUICK.first(3, 80); const it = dayItems(curDayKey(), today()).find(i => i.type === 'w'); return { exp: S.profile.exp, bk: S.profile.bk.exp, bw: bwNow(), start: S.profile.bwStart, kg: startKg(it.ex), on: Object.values(S.sessions).some(s => s && s.started), again: GW_QUICK.ask(curDayKey()), st: S.profile.myPlan.start }; });
    assert.deepStrictEqual([r.exp, r.bk, r.bw, r.start, r.on, r.again, r.st], ['2', 3, 80, 80, true, false, '2026-12-21']); assert.ok(r.kg > 0);
  });
  await check('Ohne Vorschlag starten geht auch', async p => { await p.evaluate(a => { GW_QUICK.save(a); GW_QUICK.first(0, null); }, A); assert.ok(await p.evaluate(() => bwNow() == null && Object.values(S.sessions).some(s => s && s.started))); });
  await check('Selbst geänderter Plan bleibt beim Beantworten stehen', async p => {
    const r = await p.evaluate(a => { GW_QUICK.save(a); const k = Object.keys(S.profile.myPlan.days)[0]; S.profile.myPlan.days[k].items.splice(1); const w = JSON.stringify(S.profile.myPlan.days); GW_QUICK.first(4, 90); return w === JSON.stringify(S.profile.myPlan.days); }, A); assert.ok(r);
  });
  await check('Reha-Bereiche direkt nach der Einrichtung: Fitness zeigt weiter Fitness, nicht Plan', async p => {
    const r = await p.evaluate(a => { GW_QUICK.save(a); setRehaAreas(() => ['knee']); const t = document.querySelector('#app h1').textContent; setTab('setup'); setRehaAreas(() => []); return [t, document.querySelector('#app h1').textContent, S.tab]; }, A);
    assert.notStrictEqual(r[0], 'Plan'); assert.deepStrictEqual(r.slice(1), ['Plan', 'setup']);
  });
  await check('Freies Training ohne Übung: Leiste sagt „Übung wählen“, nicht „erledigt“', async p => {
    const r = await p.evaluate(a => { GW_QUICK.save(a); delete S.profile.quick; S.selDate = today(); freeStart(); const L = liveInfo(); return [L.name, L.next]; }, A);
    assert.deepStrictEqual(r, ['Freies Training', 'Übung wählen']);
  });
  await b.close(); process.exit(fail ? 1 : 0);
})();
