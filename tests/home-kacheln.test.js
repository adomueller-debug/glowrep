// Tests Home-Kacheln: der JS-Ausdruck aus HomeTraining.load (GlowrepHome.swift) liefert Muskeln und Dauer von heute.
// Start: node tests/home-kacheln.test.js
const path = require('path');
const fs = require('fs');
const { chromium } = require('playwright');
const assert = require('assert');
const src = fs.readFileSync(path.resolve(__dirname, '../ios/App/App/GlowrepHome.swift'), 'utf8');
const js = src.slice(src.indexOf('final class HomeTraining')).match(/let js = """\n([\s\S]*?)\n\s*"""/)[1];
const load = p => p.evaluate(x => JSON.parse(eval(x)), js);
const T = [];
const test = (name, fn) => T.push([name, fn]);

test('Trainingstag: Muskeln mit Gewicht und Dauer wie in Fitness', async p => {
  const o = await load(p);
  assert.ok(o.key, 'Trainingstag');
  assert.ok(Object.keys(o.mus).length > 2 && Object.values(o.mus).every(v => v > 0), JSON.stringify(o.mus));
  assert.strictEqual(o.min, await p.evaluate(() => min5(mins(dayDur(dayKeyFor(today()), today()).total))));
});
test('jeder gemeldete Muskel zählt bei der Skulptur mit, jede Skulptur hat beide Bilder', async p => {
  const src = fs.readFileSync(path.resolve(__dirname, '../ios/App/App/GlowrepHomeTiles.swift'), 'utf8');
  const e = src.slice(src.indexOf('enum HomeSculpture')).split('// Ruhetag')[0], o = await load(p);
  const rec = fs.readFileSync(path.resolve(__dirname, '../ios/App/App/GlowrepMuscleRecovery.swift'), 'utf8');
  const order = rec.slice(rec.indexOf('static let order')).split('\n    ]')[0];
  assert.deepStrictEqual(Object.keys(o.mus).filter(m => m !== 'fore' && !order.includes(`"${m}"`)), []);
  const groups = [...order.matchAll(/\("([a-z]+)", "/g)].map(m => m[1]);
  assert.ok(groups.length > 10);
  assert.deepStrictEqual(groups.filter(g => !e.includes(`"${g}"`)), []);
  const parts = e.match(/case (ganz.*)/)[1].split(', '), dir = path.resolve(__dirname, '../ios/App/App/Assets.xcassets/HomeBody');
  const names = parts.map(n => 'm_' + n).concat(parts.filter(n => !['bauch', 'bein'].includes(n)).map(n => 'w_' + n));
  names.forEach(n => ['l', 'd'].forEach(m => assert.ok(fs.existsSync(`${dir}/skulptur_${n}.imageset/skulptur_${n}_${m}.png`), n + m)));
});
test('Station nur bei Training mit Gewichten, jede Station hat beide Bilder', async p => {
  assert.strictEqual((await load(p)).gear, true);
  await p.evaluate(() => { const f = itemFor; window.itemFor = itemFor = (...a) => { const i = f(...a); return i && i.type !== 'cardio' ? Object.assign({}, i, { type: 'bw' }) : i; }; });
  assert.strictEqual((await load(p)).gear, false);
  const src = fs.readFileSync(path.resolve(__dirname, '../ios/App/App/GlowrepHomeTiles.swift'), 'utf8'), dir = path.resolve(__dirname, '../ios/App/App/Assets.xcassets/HomeGear');
  const names = [...src.matchAll(/"(geraet_[a-z]+)"/g)].map(m => m[1]);
  assert.strictEqual(names.length, 7);
  names.forEach(n => ['l', 'd'].forEach(m => assert.ok(fs.existsSync(`${dir}/${n}.imageset/${n}_${m}.png`), n + m)));
});
test('„Weniger Zeit“ verkürzt die Dauer', async p => {
  const a = await load(p);
  await p.evaluate(() => setDayAdj(3));
  const b = await load(p);
  assert.ok(b.min < a.min, `${a.min} -> ${b.min}`);
});
test('Ruhetag: keine Muskeln, keine Dauer', async p => {
  await p.evaluate(() => { S.profile.ovr = { [today()]: '' }; const f = dayKeyFor; window.dayKeyFor = dayKeyFor = d => d === today() ? null : f(d); hcClear(); });
  const o = await load(p);
  assert.deepStrictEqual([o.key, o.mus, o.min, o.gear], [null, {}, null, false]);
});
test('jede Sportart hat ein Bild in hell und dunkel', async p => {
  const tiles = fs.readFileSync(path.resolve(__dirname, '../ios/App/App/GlowrepHomeTiles.swift'), 'utf8');
  const known = tiles.slice(tiles.indexOf('let known')).split(']')[0].match(/"([a-z0-9]+)"/g).map(x => x.slice(1, -1));
  const dir = path.resolve(__dirname, '../ios/App/App/Assets.xcassets/HomeSport');
  known.forEach(k => ['l', 'd'].forEach(m => assert.ok(fs.existsSync(`${dir}/sport_${k}.imageset/sport_${k}_${m}.png`), k + m)));
  const all = await p.evaluate(() => Array.isArray(SPORTS) ? SPORTS.map(x => x.k || x.id || x[0]) : Object.keys(SPORTS));
  assert.deepStrictEqual(all.filter(k => !known.includes(k)).sort(), ['andere', 'spazieren']);
});
test('Urlaub und Ganzkörper: jedes Bild in hell und dunkel, Ganzkörper vor Beine', async () => {
  const app = path.resolve(__dirname, '../ios/App/App'), has = (d, n) => ['l', 'd'].forEach(m => assert.ok(fs.existsSync(`${app}/Assets.xcassets/${d}/${n}.imageset/${n}_${m}.png`), n + m));
  ['urlaub_sommer', 'urlaub_winter'].forEach(n => { has('HomeSport', n); assert.ok(fs.readFileSync(`${app}/GlowrepPhase.swift`, 'utf8').includes(`"${n}"`)); });
  ['ganzkoerper', 'ohnegeraete'].forEach(n => ['m', 'w'].forEach(s => has('HomeBody', `${n}_${s}`)));
  const src = fs.readFileSync(`${app}/GlowrepTrendsDetail.swift`, 'utf8');
  assert.ok(src.indexOf('"ganzkörper"') > 0 && src.indexOf('"ganzkörper"') < src.indexOf('"bein"'));
});
test('jedes Dreh-Video gibt es hell und dunkel und gehört zu einem Bild', async () => {
  const app = path.resolve(__dirname, '../ios/App/App'), files = fs.readdirSync(`${app}/HomeDreh`).filter(f => !['start', 'tour'].includes(f));   // Bilderbögen: start hat unten einen eigenen Test, tour gehört zur Einführung
  const names = [...new Set(files.map(f => f.replace(/_[ld]\.mp4$/, '')))];
  assert.ok(names.length > 0);
  assert.deepStrictEqual(files.slice().sort(), names.flatMap(n => [`${n}_d.mp4`, `${n}_l.mp4`]).sort());
  names.forEach(n => assert.ok(['HomeBody', 'HomeGear', 'HomeSport'].some(d => fs.existsSync(`${app}/Assets.xcassets/${d}/${n}.imageset`)), n));
});
test('jede Form auf dem Startbildschirm hat ihren Bilderbogen', async () => {
  const app = path.resolve(__dirname, '../ios/App/App'), src = fs.readFileSync(`${app}/GlowrepWelcome.swift`, 'utf8'), files = fs.readdirSync(`${app}/HomeDreh/start`);
  const names = [...new Set([...src.matchAll(/form\("(\w+)"/g)].map(m => m[1]))], deep = ['nacht', 'sport_rad'];   // auf dunklen Kacheln, immer hell
  assert.strictEqual(names.length, 7);
  assert.deepStrictEqual(files.slice().sort(), names.flatMap(n => deep.includes(n) ? [`${n}_hell.webp`] : [`${n}_hell.webp`, `${n}_dunkel.webp`]).sort());
});

(async () => {
  const b = await chromium.launch(); let fail = 0;
  for (const [name, fn] of T) {
    const p = await b.newPage();
    await p.route(/^https?:/, r => r.abort());
    await p.clock.setFixedTime(new Date('2026-12-21T10:00:00'));
    await p.goto('file://' + path.resolve(__dirname, '../index.html'));
    await p.waitForFunction(() => typeof renderToday === 'function' && window.GW_ENDUR);
    await p.evaluate(() => { localStorage.clear(); S.sessions = {}; S.profile.ovr = {}; hcClear(); });
    try { await fn(p); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', e.message.split('\n').slice(0, 4).join(' | ')); }
    await p.close();
  }
  await b.close(); console.log(`${T.length - fail}/${T.length} bestanden`); process.exit(fail ? 1 : 0);
})();
