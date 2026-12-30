// Tests Daten für die Mitteilungen (GW_NOTES in index.html). Start: node tests/mitteilungen.test.js. Heute = Montag, 21.12.2026, 10 Uhr.
// Das Bündeln und die Texte prüft tests/swift/mitteilungen.sh.
const path = require('path');
const { chromium } = require('playwright');
const assert = require('assert');

const T = [];
const test = (name, fn) => T.push([name, fn]);
const HOL = (x = '') => `GW_PHASE.start(Object.assign({kind:'urlaub',from:today(),to:addDays(today(),6),train:7,min:30,reha:true,sp:'ski'},{${x}}));`;
const L = "(() => { const f = GW_FLOW.today(); return f && f.items.map(i => i.k + ':' + i.t + (i.done ? ':fertig' : '')); })()";
const SKI = min => `GW_ENDUR.set([{ id: 'a', sp: 'ski', end: Date.now() - 6e5, min: ${min}, load: null }]);`;
const PADEL = (t = '19:00') => `S.profile.acts = [{ id: 'p', sp: 'padel', min: 90, int: 2, d: today() }]; S.profile.cal = { t: { 'a:p': '${t}' } };`;

const TR = "GW_NOTES.data().train.map(t => [t.d.slice(8), t.title, t.time, t.own])";

test('Vorgabe 16:30 gilt nie als eigene Uhrzeit, drei Tage voraus, nur Trainingstage', async p => {
  const r = await p.evaluate(`(() => { const t = GW_NOTES.data().train; return [${TR}, GW_NOTES.own(), t[0].n > 0, t[0].min % 5]; })()`);
  assert.deepStrictEqual(r, [[['21', 'Ganzkörper · Beine', '16:30', false], ['23', 'Ganzkörper · Beine', '16:30', false]], false, true, 0]);
});
test('eigene Uhrzeit für Werktage, für einen Trainingstag und nur für heute', async p => {
  const r = await p.evaluate(`(() => { const o = [], t = () => { const x = GW_NOTES.data().train[0]; o.push([x.time, x.own]); }; S.profile.cal = { wk: '18:00' }; t(); S.profile.cal.t = { 'k:A': '17:15' }; t(); S.profile.ovt = { [today()]: '12:00' }; t(); return [o, GW_NOTES.own()]; })()`);
  assert.deepStrictEqual(r, [[['18:00', true], ['17:15', true], ['12:00', true]], true]);
});
test('Urlaub: Tageszeit aus der Reihenfolge ist keine eigene Uhrzeit; krank: keine Erinnerung ans Training', async p => {
  const r = await p.evaluate(`(() => { ${HOL()} const a = ${TR}[0].slice(2); GW_PHASE.start({ kind: 'krank', from: today(), to: addDays(today(), 6) }); return [a, ${TR}]; })()`);
  assert.deepStrictEqual(r, [['15:00', false], []]);
});
test('begonnenes Training: keine Erinnerung mehr', async p => {
  assert.deepStrictEqual(await p.evaluate(`(() => { S.sessions[sidFor(today(), 'A')] = { date: today(), day: 'A', started: Date.now(), ex: {} }; return ${TR}.map(x => x[0]); })()`), ['23']);
});
test('Supplemente: jede Uhrzeit einmal, abgehakt steht dabei, ausgeschaltet leer', async p => {
  const r = await p.evaluate(`(() => { S.profile.supps = [{ id: 'a', n: 'Kreatin', dose: '5 g', times: ['08:00', '08:00', ''] }, { id: 'b', n: 'Zink', times: ['21:00'] }]; S.profile.suppLog = { [today()]: { 'a_08:00': 1 }, '2026-12-01': { 'a_08:00': 1 } };
    const d = GW_NOTES.data(); localStorage.setItem('glowrep.suppNotify', 'off'); const e = GW_NOTES.data(); return [d.supps, d.taken, d.suppOn, e.supps, e.suppOn]; })()`);
  assert.deepStrictEqual(r, [[{ id: 'a', n: 'Kreatin', dose: '5 g', t: '08:00' }, { id: 'b', n: 'Zink', dose: '', t: '21:00' }], { '2026-12-21': { 'a_08:00': 1 } }, true, [], false]);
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
