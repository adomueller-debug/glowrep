// Tests „Deine Sportarten“ (GW_SPORTS in index.html). Start: node tests/sportarten.test.js
const path = require('path');
const { chromium } = require('playwright');
const assert = require('assert');
const T = [];
const test = (name, fn) => T.push([name, fn]);
// Montag 2026-12-21, 7 Uhr
const act = `(o => Object.assign({ id: 'x1', sp: 'rad', min: 60, int: 1, wd: 6, from: '2026-11-01' }, o))`;

test('nie gewählt: alles an, feste Tage erscheinen als Vorschlag, nichts gespeichert', async p => {
  const r = await p.evaluate(a => { S.profile.acts = [eval(a)({})]; return [GW_SPORTS.on('ski'), GW_SPORTS.on('rad'), GW_SPORTS.get().conf, GW_SPORTS.list(), 'sports' in S.profile]; }, act);
  assert.deepStrictEqual(r, [true, true, false, ['rad'], false]);
});
test('Nur Fitnessstudio: alles aus, eigene „Andere“ bleiben', async p => {
  const r = await p.evaluate(a => { S.profile.acts = [eval(a)({}), eval(a)({ id: 'x2', sp: 'andere', n: 'Surfen' })]; GW_SPORTS.choose([]); return [GW_SPORTS.on('rad'), GW_SPORTS.on('andere'), GW_SPORTS.get().conf, actsFor('2026-12-26').map(actName), actsFor('2026-12-19').length]; }, act);
  assert.deepStrictEqual(r, [false, true, true, ['Surfen'], 2]);
});
test('Auswahl ändern behält Einstellungen der gebliebenen Sportart', async p => {
  const r = await p.evaluate(() => { GW_SPORTS.choose(['ski', 'rad']); GW_SPORTS.season('ski', 12, 3); GW_SPORTS.flag('ski', 'leg', false); GW_SPORTS.choose(['ski', 'joggen', 'quatsch']); return S.profile.sports; });
  assert.deepStrictEqual(r, { ski: { s: [12, 3], leg: 0 }, joggen: {} });
});
test('Tag an und aus, Länge und Härte', async p => {
  const r = await p.evaluate(() => {
    GW_SPORTS.add('rad'); GW_SPORTS.day('rad', 6); GW_SPORTS.day('rad', 2); const g = GW_SPORTS.get().sel[0]; GW_SPORTS.tune(g.days[1].id, 180, 2);
    const a = actsFor('2026-12-26').map(x => [x.sp, x.min, x.int]); GW_SPORTS.day('rad', 6); return [g.days.map(d => d.wd), a, actsFor('2026-12-26').length, actsFor('2026-12-22').length];
  });
  assert.deepStrictEqual(r, [[2, 6], [['rad', 180, 2]], 0, 1]);
});
test('Saison über den Jahreswechsel, danach wieder ganzes Jahr', async p => {
  const r = await p.evaluate(() => { GW_SPORTS.add('ski'); GW_SPORTS.day('ski', 6); GW_SPORTS.season('ski', 12, 3); const f = () => ['2026-12-26', '2027-03-27', '2027-04-03', '2027-07-03'].map(d => actsFor(d).length); const a = f(); GW_SPORTS.season('ski'); return [a, f()]; });
  assert.deepStrictEqual(r, [[1, 1, 0, 0], [1, 1, 1, 1]]);
});
test('Nicht einplanen: aus Woche und Kalender, Vergangenes bleibt', async p => {
  const r = await p.evaluate(a => { S.profile.acts = [eval(a)({})]; GW_SPORTS.flag('rad', 'plan', false); const f = () => [actsFor('2026-12-26').length, actsFor('2026-12-19').length, calEvents().filter(e => e.act).length]; const x = f(); GW_SPORTS.flag('rad', 'plan', true); return [x, f()]; }, act);
  assert.deepStrictEqual(r, [[0, 1, 0], [1, 1, 1]]);
});
test('Entfernen beendet die Tage, der Verlauf bleibt', async p => {
  const r = await p.evaluate(a => { S.profile.acts = [eval(a)({})]; GW_SPORTS.add('ski'); GW_SPORTS.remove('rad'); return [GW_SPORTS.list(), actsFor('2026-12-26').length, actsFor('2026-12-19').length]; }, act);
  assert.deepStrictEqual(r, [['ski'], 0, 1]);
});
test('Müde Muskeln: nur gewählte Sportarten mit Schalter an, sofort wirksam; Langlauf gehört zu Ski', async p => {
  const r = await p.evaluate(() => {
    const e = sp => ({ id: sp, sp, end: Date.now() - 15 * 36e5, min: 180, load: 200 }); GW_ENDUR.set([e('rad'), e('langlauf')]);
    const f = () => END.list.map(x => x.sp), out = [f()]; GW_SPORTS.choose(['ski']); out.push(f()); GW_SPORTS.flag('ski', 'leg', false); out.push(f()); GW_SPORTS.add('rad'); out.push(f()); return out;
  });
  assert.deepStrictEqual(r, [['rad', 'langlauf'], ['langlauf'], [], ['rad']]);
});
test('Wochentermin eintragen nimmt die Sportart in die Auswahl', async p => {
  const r = await p.evaluate(() => { GW_SPORTS.choose([]); openAct(null, 'plan'); AS.sp = 'tennis'; AS.min = 90; AS.wd = 3; saveAct(); return GW_SPORTS.list(); });
  assert.deepStrictEqual(r, ['tennis']);
});
for (const [name, tap, want] of [['zwei Sportarten', ['rad', '+', 'tennis'], ['rad', 'tennis']], ['Nur Fitnessstudio', ['-'], []]])
  test('Einrichtung fragt einmal: ' + name, async p => {
    const r = await p.evaluate(tap => {
      delete S.profile.sports; openGoalAssistant(); const off = gaSteps().some(q => q.sports); PG.on = 1; GA.step = gaSteps().findIndex(q => q.sports); renderGA();
      const h = document.querySelector('#sheetIn h1').textContent, i = GA.step, dis = document.querySelector('#gaNext').disabled;
      tap.forEach(k => document.querySelector(`#sheet [data-gasp="${k}"]`).click()); if (GA.step === i) document.querySelector('#gaNext').click();
      return { off, h, dis, moved: GA.step === i + 1, next: gaSteps()[GA.step].k, list: GW_SPORTS.list(), conf: GW_SPORTS.get().conf };
    }, tap);
    assert.deepStrictEqual(r, { off: false, h: 'Was machst du außer Fitnessstudio?', dis: true, moved: true, next: 'bw', list: want, conf: true });
  });

(async () => {
  const b = await chromium.launch(); let fail = 0;
  for (const [name, fn] of T) {
    const p = await b.newPage();
    await p.route(/^https?:/, r => r.abort());
    await p.clock.setFixedTime(new Date('2026-12-21T07:00:00'));
    await p.goto('file://' + path.resolve(__dirname, '../index.html'));
    await p.waitForFunction(() => typeof renderToday === 'function' && window.GW_SPORTS);
    await p.evaluate(() => { localStorage.clear(); S.sessions = {}; S.profile.ovr = {}; delete S.profile.acts; delete S.profile.sports; hcClear(); });
    try { await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', e.message.split('\n').slice(0, 12).join(' | ')); }
    await p.close();
  }
  await b.close(); console.log(`${T.length - fail}/${T.length} bestanden`); process.exit(fail ? 1 : 0);
})();
