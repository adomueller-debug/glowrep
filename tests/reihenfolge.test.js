// Tests „Reihenfolge des Tages“ (GW_FLOW in index.html): was zuerst kommt, Tageszeit, nur heute anders, kürzer nach hartem Tag.
// Start: node tests/reihenfolge.test.js. Heute = Montag, 21.12.2026, 10 Uhr, Plan-Training Ganzkörper.
const path = require('path');
const { chromium } = require('playwright');
const assert = require('assert');

const T = [];
const test = (name, fn) => T.push([name, fn]);
const HOL = (x = '') => `GW_PHASE.start(Object.assign({kind:'urlaub',from:today(),to:addDays(today(),6),train:7,min:30,reha:true,sp:'ski'},{${x}}));`;
const L = "(() => { const f = GW_FLOW.today(); return f && f.items.map(i => i.k + ':' + i.t + (i.done ? ':fertig' : '')); })()";
const SKI = min => `GW_ENDUR.set([{ id: 'a', sp: 'ski', end: Date.now() - 6e5, min: ${min}, load: null }]);`;
const PADEL = (t = '19:00') => `S.profile.acts = [{ id: 'p', sp: 'padel', min: 90, int: 2, d: today() }]; S.profile.cal = { t: { 'a:p': '${t}' } };`;

test('Urlaub ohne gewählte Reihenfolge: Ski morgens, Training mit Reha danach', async p => {
  const r = await p.evaluate(`(() => { ${HOL()} const f = GW_FLOW.today(), t = f.items[1]; return { L: ${L}, n: t.n, plus: t.plus, same: t.min === min5(mins(dayDur(FREE, today()).total)) }; })()`);
  assert.deepStrictEqual(r, { L: ['ski:m', 'train:n'], n: 'Ganzkörper', plus: true, same: true });
});
test('eigene Reihenfolge aus dem Blatt gilt an jedem Tag und bleibt beim Ändern des Zeitraums', async p => {
  const r = await p.evaluate(`(() => { ${HOL("flow:[{k:'train',t:'m'},{k:'reha',t:'d'},{k:'ski',t:'n'}],hard:false")} const a = ${L}, s = GW_PHASE.state(); return [a, s.flow, s.hard]; })()`);
  assert.deepStrictEqual(r, [['train:m', 'ski:n'], [{ k: 'train', t: 'm' }, { k: 'reha', t: 'd' }, { k: 'ski', t: 'n' }], false]);
});
test('Reihenfolge egal: keine feste Reihenfolge, Training zuerst genannt', async p => {
  assert.deepStrictEqual(await p.evaluate(`(() => { ${HOL("flow:'any'")} return [GW_FLOW.today().any, ${L}]; })()`), [true, ['train:', 'ski:']]);
});
test('Reha getrennt vom Training ist ein eigener Punkt, das Training zählt sie dann nicht mit', async p => {
  const r = await p.evaluate(`(() => { ${HOL("flow:[{k:'reha',t:'m'},{k:'ski',t:'m'},{k:'train',t:'a'}]")} const f = GW_FLOW.today(), d = dayDur(FREE, today()); return [${L}, f.items[0].min === mins(d.reha), f.items[2].min === min5(mins(d.total - d.reha)), f.items[2].plus]; })()`);
  assert.deepStrictEqual(r, [['reha:m', 'ski:m', 'train:a'], true, true, false]);
});
test('Reha-Tag im Urlaub: Ski zuerst, Reha erbt die Tageszeit des Trainings; freier Tag hat keine Reihenfolge', async p => {
  assert.deepStrictEqual(await p.evaluate(`(() => { ${HOL()} GW_PHASE.day(today(), 'reha'); const a = ${L}; GW_PHASE.day(today(), 'rest'); return [a, GW_FLOW.today()]; })()`), [['ski:m', 'reha:n'], null]);
});
test('Ski abgehakt: Haken steht in der Reihenfolge', async p => {
  assert.deepStrictEqual(await p.evaluate(`(() => { ${HOL()} GW_FLOW.tick(GW_FLOW.today().items[0].id); const a = ${L}, h = GW_FLOW.today().items[0].hand; GW_FLOW.tick(GW_FLOW.today().items[0].id); return [a, h, ${L}]; })()`), [['ski:m:fertig', 'train:n'], true, ['ski:m', 'train:n']]);
});
test('Ziehen: die Tageszeiten bleiben an ihrem Platz, Reha geht mit dem Training mit', async p => {
  const r = await p.evaluate(() => { const A = [{ k: 'ski', t: 'm' }, { k: 'train', t: 'n' }, { k: 'reha', t: 'd' }], s = L => L.map(x => x.k + ':' + x.t).join(' ');
    return [s(GW_FLOW.move(A, 1, 0)), s(GW_FLOW.move(A, 0, 1)), s(GW_FLOW.move(A, 0, 2)), s(GW_FLOW.move(A, 2, 0)), s(GW_FLOW.move(A, 1, 1))]; });
  assert.deepStrictEqual(r, ['train:m reha:d ski:n', 'train:m reha:d ski:n', 'train:m reha:d ski:n', 'reha:m ski:m train:n', 'ski:m train:n reha:d']);
});
test('Tageszeit ändern sortiert neu, „Direkt danach“ geht nicht an erster Stelle', async p => {
  const r = await p.evaluate(() => { const A = [{ k: 'ski', t: 'm' }, { k: 'train', t: 'n' }, { k: 'reha', t: 'd' }], s = L => L.map(x => x.k + ':' + x.t).join(' ');
    return [s(GW_FLOW.slot(A, 'ski', 'a')), s(GW_FLOW.slot(A, 'reha', 'm')), s(GW_FLOW.slot(A, 'ski', 'd')), s(GW_FLOW.slot(A, 'train', 'd'))]; });
  assert.deepStrictEqual(r, ['train:n reha:d ski:a', 'ski:m reha:m train:n', 'ski:m train:n reha:d', 'ski:m train:d reha:d']);
});
test('nur heute anders: morgen gilt wieder die Reihenfolge des Urlaubs', async p => {
  const r = await p.evaluate(`(() => { ${HOL()} GW_FLOW.set([{k:'train',t:'m'},{k:'reha',t:'d'},{k:'ski',t:'n'}], [], false); return [${L}, GW_FLOW.today(addDays(today(), 1)).items.map(i => i.k), GW_FLOW.today().own]; })()`);
  assert.deepStrictEqual(r, [['train:m', 'ski:n'], ['ski', 'train'], true]);
});
test('ab jetzt immer so: gilt auch morgen', async p => {
  assert.deepStrictEqual(await p.evaluate(`(() => { ${HOL()} GW_FLOW.set([{k:'train',t:'m'},{k:'reha',t:'d'},{k:'ski',t:'n'}], [], true); return GW_FLOW.today(addDays(today(), 1)).items.map(i => i.k); })()`), ['train', 'ski']);
});
test('heute weglassen und zurückholen: Ski, Training, Reha', async p => {
  const r = await p.evaluate(`(() => { ${HOL()} const A = GW_FLOW.edit().items.map(x => ({ k: x.k, t: x.t })), o = [], S0 = off => { GW_FLOW.set(A, off, false); const f = GW_FLOW.edit(); o.push([phaseWhat(today()), actsFor(today()).length, !!phaseSess(today()) && dayDur(FREE, today()).reha > 60, f.off.join()]); };
    S0(['ski']); S0(['train']); S0(['reha']); S0(['train', 'reha']); S0([]); return [o, actsFor(addDays(today(), 1)).length, ${L}]; })()`);
  assert.deepStrictEqual(r, [[['train', 0, true, 'ski'], ['reha', 1, true, 'train'], ['train', 1, false, 'reha'], ['rest', 1, false, 'train,reha'], ['train', 1, true, '']], 1, ['ski:m', 'train:n']]);
});
test('Alltag: Uhrzeit entscheidet, Padel um 19 Uhr nach dem Training, um 9 Uhr davor', async p => {
  const r = await p.evaluate(`(() => { ${PADEL()} const f = GW_FLOW.today(), a = [f.items.map(i => i.k + ' ' + i.time), f.phase]; ${PADEL('09:00')} return [a, GW_FLOW.today().items.map(i => i.k)]; })()`);
  assert.deepStrictEqual(r, [[['train null', 'padel 19:00'], false], ['padel', 'train']]);
});
test('Alltag: ohne Uhrzeit bleibt das Training zuerst; nur Training oder nur Sport hat keine Reihenfolge', async p => {
  const r = await p.evaluate(`(() => { const a = GW_FLOW.today(); S.profile.acts = [{ id: 'p', sp: 'padel', min: 90, int: 2, d: today() }, { id: 'q', sp: 'yoga', min: 60, int: 1, d: addDays(today(), 1) }]; return [a, ${L}, GW_FLOW.today(addDays(today(), 1))]; })()`);
  assert.deepStrictEqual(r, [null, ['train:', 'padel:'], null]);
});
test('Alltag: umgestellte Reihenfolge zeigt keine Uhrzeit, die ihr widerspricht', async p => {
  const r = await p.evaluate(`(() => { ${PADEL()} S.profile.cal.wk = '18:00'; const a = GW_FLOW.today().items.map(i => i.time); GW_FLOW.set([{k:'padel',t:'a'},{k:'train',t:'a'}], [], true); return [a, GW_FLOW.today().items.map(i => [i.k, i.time]), Object.keys(S.profile.flow)]; })()`);
  assert.deepStrictEqual(r, [['18:00', '19:00'], [['padel', null], ['train', null]], ['padel@a+train@a']]);
});
test('Alltag: Training heute weglassen und zurückholen', async p => {
  const r = await p.evaluate(`(() => { ${PADEL()} const k = dayKeyFor(today()), A = GW_FLOW.edit().items.map(x => ({ k: x.k, t: x.t })); GW_FLOW.set(A, ['train'], false); const a = dayKeyFor(today()), n = GW_FLOW.edit().items.length; GW_FLOW.set(A, [], false); return [a, n, dayKeyFor(today()) === k, ${L}]; })()`);
  assert.deepStrictEqual(r, ['R', 2, true, ['train:', 'padel:a']]);
});
test('harter Skitag: Vorschlag Oberkörper und Bauch, kürzer, nichts von selbst geändert', async p => {
  const r = await p.evaluate(`(() => { ${HOL()} const b = JSON.stringify(S.sessions); ${SKI(320)} const c = GW_FLOW.today().cut, full = mins(dayDur(FREE, today()).total); return { title: c.title, area: c.area, less: c.min < full && c.min >= 15, lead: c.lead, rest: c.rest, same: b === JSON.stringify(S.sessions) }; })()`);
  assert.deepStrictEqual(r, { title: 'Oberkörper, Bauch', area: 'up', less: true, lead: 'Das war ein harter Skitag.', rest: 'Deine Beine sind müde. Mach heute nur Oberkörper und Bauch.', same: true });
});
test('kurze Fassung übernehmen: keine Beinübung, angekündigte Dauer stimmt, zurück geht auch', async p => {
  const r = await p.evaluate(`(() => { ${HOL()} ${SKI(320)} const c = GW_FLOW.today().cut, was = JSON.stringify(phaseSess(today()).today); GW_FLOW.short(true); const it = dayItems(FREE, today()); const o = { n: it.length >= 3, legs: it.some(i => musOf(i.ex)[0].some(k => ['quad', 'ham', 'glute', 'calf'].includes(k))), min: min5(mins(dayDur(FREE, today()).total)) === c.min, name: dayName(FREE, today()), cut: GW_FLOW.today().cut, on: GW_FLOW.today().short };
    GW_FLOW.short(false); o.back = JSON.stringify(phaseSess(today()).today) === was; return o; })()`);
  assert.deepStrictEqual(r, { n: true, legs: false, min: true, name: 'Oberkörper, Bauch', cut: null, on: true, back: true });
});
test('kein Vorschlag: leichter Skitag, gestern, abgeschaltet, „Wie geplant“ gewählt oder schon begonnen', async p => {
  const r = await p.evaluate(`(() => { const o = [], c = () => o.push(GW_FLOW.today().cut); ${HOL()} ${SKI(90)} c(); GW_ENDUR.set([{ id: 'a', sp: 'ski', end: Date.now() - 864e5, min: 320 }]); c(); ${SKI(320)} GW_FLOW.full(); c(); localStorage.clear(); phaseSess(today()).started = Date.now(); c(); delete phaseSess(today()).started; ${HOL('hard:false')} c(); return o; })()`);
  assert.deepStrictEqual(r, [null, null, null, null, null]);
});
test('Schwimmen macht den Rücken müde: Beine und Bauch', async p => {
  const r = await p.evaluate(`(() => { ${HOL("sp:'schwimmen'")} GW_ENDUR.set([{ id: 'a', sp: 'schwimmen', end: Date.now() - 6e5, min: 160 }]); const c = GW_FLOW.today().cut; return [c.title, c.rest]; })()`);
  assert.deepStrictEqual(r, ['Beine, Bauch', 'Dein Rücken ist müde. Mach heute nur Beine und Bauch.']);
});
test('Gesundheitsdaten bleiben draußen: im Profil steht nichts vom Skitag', async p => {
  assert.strictEqual(await p.evaluate(`(() => { ${HOL()} const a = JSON.stringify(S.profile); ${SKI(320)} GW_FLOW.today(); GW_FLOW.full(); return a === JSON.stringify(S.profile); })()`), true);
});
test('Erinnerung ans Training passt zur Tageszeit, sonst gilt die Uhrzeit aus dem Kalender', async p => {
  assert.deepStrictEqual(await p.evaluate(`(() => { const a = GW_FLOW.at(today()); ${HOL()} const b = GW_FLOW.at(today()); GW_FLOW.set([{k:'train',t:'m'},{k:'reha',t:'d'},{k:'ski',t:'n'}], [], false); return [a, b, GW_FLOW.at(today()), GW_FLOW.at(addDays(today(), 1))]; })()`), [null, '15:00', '09:00', '15:00']);
});
test('Vorschau fürs Blatt: Dinge des Urlaubs mit Reihenfolge, ohne Sport und Reha keine Frage', async p => {
  const r = await p.evaluate(`(() => { const q = x => GW_FLOW.plan(Object.assign({ kind: 'urlaub', from: today(), to: addDays(today(), 6), train: 2, min: 30, reha: true, sp: 'ski' }, x)); return [q({}).map(i => [i.k, i.t, i.days]), q({ sp: null }).length, q({ reha: false, sp: null }).length, q({ flow: [{ k: 'reha', t: 'm' }, { k: 'train', t: 'a' }] }).map(i => i.k + ':' + i.t)]; })()`);
  assert.deepStrictEqual(r, [[['ski', 'm', 7], ['train', 'n', 2], ['reha', 'd', r[0][2][2]]], 2, 1, ['ski:m', 'reha:m', 'train:a']]);
});
test('Reha schon abgehakt: Training und Reha bleiben stehen, Ski lässt sich weglassen', async p => {
  const r = await p.evaluate(`(() => { ${HOL("flow:[{k:'reha',t:'m'},{k:'ski',t:'m'},{k:'train',t:'a'}]")} const s = phaseSess(today()); s.wadd.forEach(w => { s.warm[w.ex] = 1; }); const A = GW_FLOW.edit(); GW_FLOW.set(A.items, ['train', 'ski'], false); return [A.locked, GW_FLOW.edit().off, phaseWhat(today())]; })()`);
  assert.deepStrictEqual(r, [true, ['ski'], 'train']);
});
test('kurze Fassung ohne Reha gerechnet, wenn Reha ein eigener Punkt ist', async p => {
  const r = await p.evaluate(`(() => { ${HOL("flow:[{k:'reha',t:'m'},{k:'ski',t:'m'},{k:'train',t:'a'}]")} ${SKI(320)} const c = GW_FLOW.today().cut.min; GW_FLOW.short(true); return [c, GW_FLOW.today().items.find(x => x.k === 'train').min]; })()`);
  assert.strictEqual(r[0], r[1]);
});
test('Erinnerung kommt nie vor dem Sport, der zuerst dran ist', async p => {
  const r = await p.evaluate(`(() => { ${PADEL()} GW_FLOW.set([{k:'padel',t:'a'},{k:'train',t:'a'}], [], false); const a = GW_FLOW.at(today()); delete S.profile.flows; ${HOL("flow:[{k:'ski',t:'m'},{k:'train',t:'d'},{k:'reha',t:'d'}]")} return [a, GW_FLOW.at(addDays(today(), 1))]; })()`);
  assert.deepStrictEqual(r, ['20:30', '15:00']);
});
test('neue Reihenfolge im Urlaubsblatt gilt auch heute, eine ältere „nur heute“ fällt weg', async p => {
  assert.deepStrictEqual(await p.evaluate(`(() => { ${HOL()} GW_FLOW.set([{k:'train',t:'m'},{k:'reha',t:'d'},{k:'ski',t:'n'}], [], false); ${HOL("flow:[{k:'ski',t:'m'},{k:'train',t:'n'},{k:'reha',t:'d'}]")} return ${L}; })()`), ['ski:m', 'train:n']);
});
test('nach dem Ende der Ausnahme bleibt kein Rest, vorher weggelassenes Plan-Training ist wieder da', async p => {
  const r = await p.evaluate(`(() => { ${HOL()} GW_FLOW.set(GW_FLOW.edit().items, ['train'], false); GW_PHASE.end(); const a = [GW_FLOW.edit().off, dayKeyFor(today())];
    ${PADEL()} GW_FLOW.set(GW_FLOW.edit().items, ['train'], false); const b = dayKeyFor(today()); ${HOL()} GW_PHASE.end(); return [a, b, dayKeyFor(today()), GW_FLOW.edit().off]; })()`);
  assert.deepStrictEqual(r, [[[], 'A'], 'R', 'A', []]);
});
test('nur umstellen lässt einzeln weggelassene Reha-Übungen weg', async p => {
  assert.strictEqual(await p.evaluate(`(() => { ${HOL()} const s = phaseSess(today()), x = s.wadd[0].ex; s.wskip = { [x]: 1 }; GW_FLOW.set([{k:'train',t:'m'},{k:'reha',t:'d'},{k:'ski',t:'n'}], [], false); return !!(phaseSess(today()).wskip || {})[x]; })()`), true);
});
test('Alltag: zurückgeholtes Training behält Uhrzeit und Verschiebung', async p => {
  const r = await p.evaluate(`(() => { const d = today(), b = addDays(d, 1); moveDay(d, b); moveDay(d, addDays(d, 2)); ${PADEL()} S.profile.ovt = { [d]: '18:00' }; const st = () => JSON.stringify([S.profile.ovr, S.profile.ovm, S.profile.ovt].map(x => Object.entries(x || {}).sort())), a = st(), k = dayKeyFor(d); GW_FLOW.set(GW_FLOW.edit().items, ['train'], false); const off = dayKeyFor(d); GW_FLOW.set(GW_FLOW.edit().items, [], false); return [k in DAYS, off, st() === a]; })()`);
  assert.deepStrictEqual(r, [true, 'R', true]);
});
test('gespeicherte Reihenfolge gilt nicht, wenn Padel zu einer anderen Tageszeit ist', async p => {
  assert.deepStrictEqual(await p.evaluate(`(() => { ${PADEL()} GW_FLOW.set([{k:'train',t:'n'},{k:'padel',t:'a'}], [], true); ${PADEL('09:00')} return GW_FLOW.today().items.map(i => i.k + ' ' + i.time); })()`), ['padel 09:00', 'train null']);
});
test('alte Einträge „nur heute“ werden aufgeräumt', async p => {
  assert.deepStrictEqual(await p.evaluate(`(() => { ${HOL()} S.profile.flows = { '2026-10-01': { L: [], off: [] } }; GW_FLOW.set([{k:'ski',t:'m'},{k:'train',t:'n'},{k:'reha',t:'d'}], [], false); return Object.keys(S.profile.flows); })()`), ['2026-12-21']);
});
const CL = "(() => { const c = GW_FLOW.closed(); return c && c.items.map(i => i.k + (i.done ? ':fertig' : '')); })()";
const DID = "(() => { const k = dayKeyFor(today()), sid = sidFor(today(), k), s = sess(sid, k, today(), true), e = Date.now(); s.started = e - 45 * 6e4; s.finished = e; s.ex = { [dayItems(k, today())[0].ex]: [{ d: 1, reps: 10, kg: 5 }, { d: 1, reps: 9, kg: 5 }] }; hcClear(); return sid; })()";
test('Tag geschafft: erst wenn Ski und Training erledigt sind, mit Dauer und Sätzen; morgen wieder Ski', async p => {
  const r = await p.evaluate(`(() => { ${HOL()} const a = ${CL}; GW_FLOW.tick(GW_FLOW.today().items[0].id); const b = ${CL}, sid = ${DID}, t = GW_FLOW.closed().items[1], n = GW_FLOW.next();
    return [a, b, ${CL}, t.sid === sid, t.sub.replace(/\\u00a0/g, ' '), n.item.k, n.item.t, n.again, n.more, n.phase, n.date === addDays(today(), 1)]; })()`);
  assert.deepStrictEqual(r, [null, null, ['ski:fertig', 'train:fertig'], true, '45 min, 2 Sätze', 'ski', 'm', true, true, true, true]);
});
test('Tag geschafft mit nur einem Training; läuft danach ein freies Training, ist er es nicht, am Ende stehen beide da', async p => {
  const r = await p.evaluate(`(() => { const sid = ${DID}, a = ${CL}; S.selDate = today(); freeStart(); const live = !!liveSid(), b = ${CL}, s = S.sessions[liveSid()];
    s.ex = { pushup: [{ d: 1, reps: 10 }] }; s.finished = s.started + 6e5; const c = GW_FLOW.closed(); return [a, live, b, c.items.length, c.items.every(x => x.done && x.sid && x.n), c.items.some(x => x.sid === sid)]; })()`);
  assert.deepStrictEqual(r, [['train:fertig'], true, null, 2, true, true]);
});
test('Achse „Dein Tag“: alle Punkte, auch ein einzelner und offene, fertiges Training mit Uhrzeit', async p => {
  const r = await p.evaluate(`(() => { const D = () => { const x = GW_FLOW.day(); return x && x.items.map(i => i.k + (i.done ? ':fertig' : '')); }, a = D(); ${HOL()} const b = D(); ${DID};
    const x = GW_FLOW.day().items.find(i => i.k === 'train'), z = new Date(S.sessions[x.sid].started), u = z.getHours() * 60 + z.getMinutes();
    const f = dayKeyFor; window.dayKeyFor = dayKeyFor = d => d === today() ? 'R' : f(d); S.profile.phases = null; return [a, b, D().includes('train:fertig') || D().some(k => k.startsWith('sid:')), iso(z) !== today() || x.at === u]; })()`);
  assert.deepStrictEqual(r, [['train'], ['ski', 'train'], true, true]);
});
test('nichts geplant ist nicht „geschafft“; nur Sport abgehakt schon', async p => {
  const r = await p.evaluate(`(() => { const f = dayKeyFor; window.dayKeyFor = dayKeyFor = d => d === today() ? 'R' : f(d); const a = ${CL}; ${PADEL()} const b = ${CL}; actToggle(today(), 'p'); return [a, b, ${CL}]; })()`);
  assert.deepStrictEqual(r, [null, null, ['padel:fertig']]);
});
test('Ausblick: morgen frei, Training mit Muskeln und Dauer, Yoga-Tag', async p => {
  const r = await p.evaluate(`(() => { const f = dayKeyFor, set = k => { window.dayKeyFor = dayKeyFor = d => d === addDays(today(), 1) ? k : f(d); return GW_FLOW.next(); };
    const a = set('R').item, b = set(f(today())), c = set('Y').item; return [a, b.item.kind, b.item.min > 10, Object.keys(b.mus).length > 2, b.gear, b.again, c.sp]; })()`);
  assert.deepStrictEqual(r, [null, 'train', true, true, true, false, 'yoga']);
});
test('Home bekommt Haken und Ausblick, das Mond-Bild gibt es hell und dunkel', async p => {
  const fs = require('fs'), app = path.resolve(__dirname, '../ios/App/App'), h = fs.readFileSync(`${app}/GlowrepHome.swift`, 'utf8');
  const js = h.slice(h.indexOf('final class HomeTraining')).match(/let js = """\n([\s\S]*?)\n\s*"""/)[1];
  const o = JSON.parse(await p.evaluate(x => eval(x), js)); assert.ok(o.closed === null && o.tom.date && 'item' in o.tom);
  ['l', 'd'].forEach(m => assert.ok(fs.existsSync(`${app}/Assets.xcassets/HomeSport/nacht.imageset/nacht_${m}.png`)));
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
