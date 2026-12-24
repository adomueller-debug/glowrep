// Tests „Eigene Übung“, Restzeit, Wochen-Soll, freies Training danach (Prüflauf 2026-12-24). Start: node tests/eigene-uebung.test.js
const path = require('path');
const { chromium } = require('playwright');
const assert = require('assert');
const T = [];
const test = (name, fn) => T.push([name, fn]);
const click = (p, sel) => p.evaluate(s => document.querySelector('#sheet ' + s).click(), sel);
const start = p => p.evaluate(() => { window.GLOWREP_SWIFTUI = true; S.sessions = {}; const k = Object.keys(DAYS).find(k => dayItems(k).length > 3); S.profile.ovr = { [today()]: k }; S.selDate = today(); renderToday(); liveStart(); window.K = k; });

test('Anlegen fragt Muskel und Gerät, nichts von einer fremden Übung', async p => {
  await start(p);
  await p.evaluate(() => { GW.addEx(); SH.pickQ = 'Wickeltisch-Dips'; renderSheet(); });
  await click(p, '#pickNew'); await click(p, '[data-newcat="Trizeps"]'); await click(p, '[data-neweq="Körpergewicht"]');
  const r = await p.evaluate(() => { const id = Object.keys(S.profile.custom).pop(), c = S.profile.custom[id]; return [c.like, groupOf(id), musOf(id)[0], TRACK[id].type, eqOf(id), dayItems(K, today()).some(x => x.ex === id), document.querySelector('#sheet').classList.contains('show')]; });
  assert.deepStrictEqual(r, [undefined, 'Arme', ['tri'], 'bw', 'Körpergewicht', true, false]);
});
test('Tauschen gegen eigene Übung im Training: keine zweite Ansicht, erledigte Sätze bleiben', async p => {
  await start(p);
  const r = await p.evaluate(() => {
    const L = GW.live(), it = itemFor(K, 0, L.d); L.s.ex = { [it.ex]: [{ kg: 20, reps: 8, d: 1 }] };
    GW.swap(0); SH.pickQ = 'Kiste'; renderSheet(); const q = s => document.querySelector('#sheet ' + s).click();
    q('#pickNew'); q('[data-newcat="Beine"]'); q('[data-neweq="Anderes"]');
    const id = Object.keys(S.profile.custom).pop();
    return [document.querySelector('#sheet').classList.contains('show'), itemFor(K, 0, L.d).ex === it.ex, dayItems(K, L.d).some(x => x.ex === id), swapKeepDone.length > 0];
  });
  assert.deepStrictEqual(r, [false, true, true, true]);
});
test('Zurück geht erst zur Muskelfrage, dann zur Suche', async p => {
  await start(p);
  const r = await p.evaluate(() => { GW.addEx(); SH.pickQ = 'Kiste'; renderSheet(); const q = s => document.querySelector('#sheet ' + s), o = [];
    q('#pickNew').click(); q('[data-newcat="Beine"]').click(); o.push(!!q('[data-neweq]')); q('#pickClose').click(); o.push(!!q('[data-newcat]')); q('#pickClose').click(); o.push(!!q('#pickQ')); return o; });
  assert.deepStrictEqual(r, [true, true, true]);
});
test('Bühne kennt neue eigene Übung über die mitgegebenen Angaben', async p => {
  const r = await p.evaluate(() => { GB_STAGE('gobletsq'); GB_STAGE('c_neu_1', { n: 'Neu', cat: 'Bizeps', g: 'Arme', type: 'w' }); return [document.getElementById('stageOnly').dataset.ex, EX.c_neu_1.n]; });
  assert.deepStrictEqual(r, ['c_neu_1', 'Neu']);
});
test('Restzeit: ohne Aufwärmen und ohne entfernte Übungen', async p => {
  await start(p);
  const r = await p.evaluate(() => { const L = GW.live(), a = dayDur(K, L.d); L.s.noWarm = 1; const b = dayDur(K, L.d);
    const n = dayItems(K, L.d).length; L.s.skip = {}; for (let i = 1; i < n; i++) L.s.skip[slotKey(K, i)] = 1; const it = itemFor(K, 0, L.d); L.s.ex = { [it.ex]: [{ kg: 20, reps: 8, d: 1 }] };
    return [a.warm > 0, b.warm, dayLeft(K, L.s) <= exSec(it) + (rehaIn(L.s) ? b.reha + 9999 : 0), Math.round(dayDur(K, L.d).train) === Math.round(exSec(it))]; });
  assert.deepStrictEqual(r, [true, 0, true, true]);
});
test('Woche: Tage vor dem Planstart sind auf Home nicht geplant', async p => {
  const r = await p.evaluate(() => { const wk = monday(today()); S.sessions = {}; S.profile.phase = null; applyPlan();
    S.profile.myPlan = Object.assign({}, S.profile.myPlan, { start: addDays(wk, 4), legacy: undefined }); S.profile.ovr = {};
    return [weekPlanDays().filter(x => x.train && x.dt !== null).length, weekNeed(wk)]; });
  assert.strictEqual(r[0], r[1]);
});
test('Nach dem fertigen Training: freies Training direkt erreichbar, Einheit bleibt', async p => {
  await start(p);
  const r = await p.evaluate(() => { const L = GW.live(), it = itemFor(K, 0, L.d); L.s.ex = { [it.ex]: [{ kg: 20, reps: 8, d: 1 }] }; L.s.finished = Date.now(); renderToday();
    const b = document.querySelector('#freeStart'); if (!b) return ['fehlt']; b.click(); const N = GW.live(); return [!!N && isFree(N.key), !!S.sessions[L.sid].finished]; });
  assert.deepStrictEqual(r, [true, true]);
});

(async () => {
  const b = await chromium.launch(); let fail = 0;
  for (const [name, fn] of T) {
    const p = await b.newPage();
    await p.route(/^https?:/, r => r.abort());
    await p.goto('file://' + path.resolve(__dirname, '../index.html'));
    await p.waitForFunction(() => typeof renderToday === 'function');
    try { await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', e.message.split('\n').slice(0, 12).join(' | ')); }
    await p.close();
  }
  await b.close(); console.log(`${T.length - fail}/${T.length} bestanden`); process.exit(fail ? 1 : 0);
})();
