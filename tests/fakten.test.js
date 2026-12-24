// Tests „Gut zu wissen“: Sammlung in GlowrepFactData.swift (Quellen, Längen, Zuordnung zu Übungen).
// Start: node tests/fakten.test.js
const path = require('path');
const fs = require('fs');
const assert = require('assert');
const { chromium } = require('playwright');
const app = path.resolve(__dirname, '../ios/App/App');
const src = fs.readFileSync(app + '/GlowrepFactData.swift', 'utf8');
const facts = src.split(/\n        Fact\(/).slice(1).map(b => {
  const str = k => (b.match(new RegExp(`\\b${k}: "([^"]*)"`)) || [])[1];
  const arr = k => ((b.match(new RegExp(`\\b${k}: \\[([^\\]]*)\\]`)) || [])[1] || '').match(/[^",\s][^",]*/g) || [];
  return { id: str('id'), title: str('title'), text: str('text'), tip: str('tip'), source: str('source'), url: str('url'), pause: str('pause'), words: arr('words'), except: arr('except'), sports: arr('sports') };
});
let bad = 0;
const test = async (name, fn) => { try { await fn(); console.log('ok   ' + name); } catch (e) { bad++; console.log('FAIL ' + name + '\n     ' + e.message); } };

(async () => {
  await test('jeder Fakt ist vollständig und hat eine https-Quelle', () => {
    assert.ok(facts.length >= 40, facts.length);
    assert.strictEqual(new Set(facts.map(f => f.id)).size, facts.length);
    facts.forEach(f => ['title', 'text', 'tip', 'source'].forEach(k => assert.ok(f[k], f.id + ' ' + k)));
    facts.forEach(f => assert.ok(/^https:\/\//.test(f.url), f.id));
  });
  await test('Texte bleiben kurz, ohne „…“ und Gedankenstrich', () => {
    facts.forEach(f => {
      assert.ok(f.title.length <= 58, f.id + ' Titel ' + f.title.length);
      assert.ok(f.text.length <= 270, f.id + ' Text ' + f.text.length);
      assert.ok(!f.pause || f.pause.length <= 95, f.id + ' Pause ' + (f.pause || '').length);
      assert.ok(!/…|—|–/.test(f.title + f.text + f.tip + f.pause), f.id);
    });
  });
  await test('persönliche Zeilen gehören zu einem Fakt', () => {
    const own = [...src.slice(src.indexOf('func personal'), src.indexOf('func minutes')).matchAll(/case "(\w+)"/g)].map(m => m[1]);
    assert.ok(own.length > 4);
    assert.deepStrictEqual(own.filter(i => !facts.some(f => f.id === i)), []);
  });
  const b = await chromium.launch(), p = await b.newPage();
  await p.goto('file://' + path.resolve(__dirname, '../index.html'));
  const { names, sports } = await p.evaluate(() => ({ names: Object.keys(EX).filter(i => TRACK[i]).map(i => EX[i].n.toLowerCase()), sports: Object.keys(SPORT) }));
  await test('jedes Stichwort trifft eine Übung, jede Sportart gibt es', () => {
    facts.forEach(f => {
      f.words.forEach(w => assert.ok(names.some(n => n.includes(w)), f.id + ': ' + w));
      f.except.forEach(w => assert.ok(names.some(n => n.includes(w)), f.id + ': ' + w));
      f.sports.forEach(s => assert.ok(sports.includes(s), f.id + ': ' + s));
      if (f.words.length) assert.ok(f.pause, f.id + ' braucht einen Satz für die Pause');
    });
  });
  await b.close();
  if (bad) process.exit(1);
})();
