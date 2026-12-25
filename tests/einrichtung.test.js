// Einrichtung im iPhone: Antworten kommen als Auswahl („picks“) mit Schlüssel für das Bild, das Ergebnis als Trainings-Kacheln
const assert = require('assert'), path = require('path'), { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch(), p = await b.newPage(); let fail = 0;
  await p.route(/^https?:/, r => r.abort());
  await p.addInitScript(() => {
    window.GLOWREP_SWIFTUI = true; window.__ui = [];
    const h = { postMessage: m => { if (m && m.type === 'ui') window.__ui.push(m); return Promise.resolve(null); } };
    window.webkit = { messageHandlers: new Proxy({}, { get: () => h }) };
  });
  await p.goto('file://' + path.resolve(__dirname, '../index.html'));
  await p.waitForFunction(() => typeof openWizard === 'function' && typeof renderToday === 'function');
  const last = async () => { await p.waitForTimeout(500); return p.evaluate(() => { const l = window.__ui.filter(m => m.sheet); return l.length ? l[l.length - 1].sheet : null; }); };
  const check = async (name, fn) => { try { await fn(); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', e.message.split('\n').slice(0, 8).join(' | ')); } };
  await p.evaluate(() => { document.body.classList.remove('gated'); openWizard(true); });
  await check('Ziele als Auswahl mit Schlüssel', async () => {
    const s = await last(), n = s.nodes.find(x => x.t === 'picks');
    assert.ok(n, JSON.stringify(s).slice(0, 400)); assert.strictEqual(n.items.length, 5);
    assert.ok(n.items.every(i => /^wzg:\w+$/.test(i.k) && i.title && i.sub && i.act)); assert.strictEqual(n.items.filter(i => i.on).length, 1);
  });
  await p.evaluate(() => { WZ.step = 2; renderWizard(); });
  await check('Wochentage als Auswahl', async () => {
    const n = (await last()).nodes.find(x => x.t === 'picks'); assert.strictEqual(n.items.length, 7); assert.ok(n.items.every(i => i.k.startsWith('wzd:')));
  });
  await p.evaluate(() => { WZ.step = 6; renderWizard(); });
  await check('Ja oder nein ohne Untertext', async () => { const n = (await last()).nodes.find(x => x.t === 'picks'); assert.deepStrictEqual(n.items.map(i => i.k), ['wzr:false', 'wzr:true']); assert.ok(n.items[0].title.startsWith('Nein')); });
  await p.evaluate(() => { WZ.step = 7; WZ.gen = 0; renderWizard(); saveWizard(); openGoalAssistant(); GA.a = { goal: 'muscle', span: '13', bw: 80, rate: '0.5' }; pgResult(); });
  await check('Ergebnis zeigt je Trainingstag eine Kachel', async () => {
    const s = await last(), all = JSON.stringify(s), n = s.nodes.find(x => x.t === 'trainTiles');
    assert.ok(n, all.slice(0, 600)); assert.ok(n.items.length >= 2 && n.items.every(i => i.title && /tag|woch/i.test(i.sub)));
  });
  await b.close(); process.exit(fail ? 1 : 0);
})();
