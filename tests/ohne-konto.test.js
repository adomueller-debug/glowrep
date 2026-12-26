// Ohne Konto: Start ohne Anmeldung, feste Datei, Umzug ins Konto, was auf dem iPhone bleibt
const assert = require('assert'), path = require('path'), { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch(); let fail = 0;
  const check = async (name, fn) => { try { await fn(); console.log('ok  ', name); } catch (e) { fail++; console.log('FAIL', name, '\n     ', String(e.stack || e).split('\n').slice(0, 6).join(' | ')); } };
  // Ein iPhone: files = feste Dateien, server = Zeilen im Konto. localStorage gehört zum Browser-Kontext.
  async function phone(files = {}, server = {}, opt = {}) {
    const ctx = await b.newContext(), p = await ctx.newPage(), st = { files, server, posts: [], locked: opt.locked || 0 };
    p.on('pageerror', e => { st.error = e.message; });
    await p.exposeFunction('__ask', m => {
      if (m.type !== 'extra') return null;
      if (m.action === 'storeLoad') { if (st.locked > 0) { st.locked--; throw new Error('gesperrt'); } return { ok: true, text: st.files[m.name] || '' }; }
      if (m.action === 'storeSave') { if (m.data) st.files[m.name] = m.data; else delete st.files[m.name]; return { ok: true }; }
      return null;
    });
    // Langsames iPhone: Die Seite ist schon da, DOMContentLoaded kommt erst später
    if (opt.slow) await p.addInitScript(ms => { const add = document.addEventListener.bind(document); document.addEventListener = (t, f, o) => add(t, t === 'DOMContentLoaded' ? e => setTimeout(() => f(e), ms) : f, o); }, opt.slow);
    await p.addInitScript(() => {
      window.GLOWREP_SWIFTUI = true; window.__ui = [];
      window.webkit = { messageHandlers: { glowrepNative: { postMessage: m => { if (m && m.type === 'ui') window.__ui.push(m); } }, glowrepAsk: { postMessage: m => window.__ask(m) }, glowrepStage: { postMessage() { } } } };
    });
    await p.route(/^https?:/, async r => {
      const q = r.request(), u = new URL(q.url()), H = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' }, send = (o, s = 200) => r.fulfill({ status: s, headers: H, contentType: 'application/json', body: JSON.stringify(o) });
      if (!/supabase/.test(u.host)) return r.abort();
      if (q.method() === 'OPTIONS') return r.fulfill({ status: 200, headers: H });
      if (/signup|token/.test(u.pathname)) { const j = q.postDataJSON() || {}; if (j.password === 'falsch!') return send({ msg: 'Invalid login credentials' }, 400); return send({ access_token: 'T', refresh_token: 'R', expires_in: 9999, user: { id: 'u1', email: j.email } }); }
      if (/gymbuch_docs/.test(u.pathname)) {
        if (q.method() === 'POST') { q.postDataJSON().forEach(x => { st.server[x.path] = x.data; st.posts.push(x.path); }); return r.fulfill({ status: 201, headers: H }); }
        if (q.method() === 'DELETE') { delete st.server[decodeURIComponent(u.searchParams.get('path').slice(3))]; return r.fulfill({ status: 204, headers: H }); }
        const f = u.searchParams.get('path'); let k = Object.keys(st.server);
        if (f && f.startsWith('eq.')) k = k.filter(x => x === f.slice(3)); if (f && f.startsWith('like.')) k = k.filter(x => x.startsWith(f.slice(5, -1)));
        return send(k.map(x => ({ path: x, data: st.server[x], updated_at: '2026-01-01T00:00:00Z' })));
      }
      return send(true);
    });
    st.open = async () => { await p.goto('file://' + path.resolve(__dirname, '../index.html')); await p.waitForFunction(() => typeof PRV === 'object'); };
    st.settled = () => p.waitForFunction(() => S.syncSettled && DB.ready); st.p = p; st.ctx = ctx;
    await st.open(); return st;
  }
  const seed = p => p.evaluate(() => { // drei Trainings, Plan, Gewicht aus Health, Beschwerden
    S.profile.myPlan = { start: '2026-12-01', extra: {}, days: { A: { wd: 1, title: 'Push', items: [{ ex: 'dbbench', sets: 3, reps: '8–10' }] } } }; S.profile.setup = 1; applyPlan();
    S.profile.reha = true; S.profile.rehaAreas = ['knee']; S.profile.bw = [{ d: '2026-12-01', kg: 80.4, src: 'health' }, { d: '2026-12-05', kg: 80 }]; S.profile.bwStart = 80.4; persist('profile');
    ['2026-12-07', '2026-12-14', '2026-12-21'].forEach((d, i) => { S.sessions['s-' + d + '-A'] = { type: 'session', date: d, day: 'A', warm: {}, created: 1, finished: 2, pain: 3 - i, hr: { avg: 120, max: 150, last: 1 }, ex: { dbbench: [{ kg: 20, reps: 8, d: 1, ts: 1, hr: 140, hrr: 20 }] } }; persist('session', 's-' + d + '-A'); });
  });
  const idle = p => p.waitForTimeout(500);

  let a = await phone();
  await check('Erster Start: Loslegen und Konto stehen zur Wahl', async () => {
    await a.p.waitForFunction(() => document.body.classList.contains('gated')); await idle(a.p);
    const g = await a.p.evaluate(() => window.__ui.filter(x => x.gate).pop().gate);
    assert.strictEqual(g.submit.label, 'Loslegen'); assert.ok(g.links.some(l => l.label === 'Konto anlegen oder anmelden')); assert.strictEqual(g.fields.length, 0);
  });
  await check('Bevor der Startbildschirm feststeht, bekommt iOS keine fremde Startseite', async () => {
    assert.strictEqual(await a.p.evaluate(() => window.__ui[0].gated), true);
    const s = await phone({}, {}, { slow: 900 }); await s.p.waitForFunction(() => document.body.classList.contains('gated')); await idle(s.p);
    assert.strictEqual(await s.p.evaluate(() => window.__ui.filter(x => !x.gated).length), 0); await s.ctx.close();
  });
  await check('Loslegen führt ohne Anmeldung in die Einrichtung, nichts geht auf den Server', async () => {
    await a.p.click('#gbGuest'); await a.settled(); assert.ok(await a.p.evaluate(() => GB.guest && needsSetup())); assert.strictEqual(a.posts.length, 0);
  });
  await check('Datei enthält Trainings, aber keine Werte aus Apple Health', async () => {
    await seed(a.p); await idle(a.p);
    const d = JSON.parse(a.files.daten).docs, t = JSON.stringify(d); assert.strictEqual(Object.keys(d).filter(k => k.startsWith('log/')).length, 3);
    assert.ok(!/"src":"health"|"hr"|80\.4/.test(t), t.slice(0, 400)); assert.ok(d.profile.reha); assert.strictEqual(d.profile.hkStart, '2026-12-01');
    assert.ok(/80\.4/.test(a.files['health-local'])); const ls = await a.p.evaluate(() => localStorage.getItem('gymbuch.v1.local')); assert.ok(!/80\.4|"hr"/.test(ls));
  });
  await check('iOS leert den Browser-Speicher: alles ist wieder da', async () => {
    await a.p.evaluate(() => localStorage.clear()); await a.open(); await a.settled();
    const r = await a.p.evaluate(() => ({ n: Object.keys(S.sessions).length, hr: S.sessions['s-2026-12-07-A'].hr.avg, set: S.sessions['s-2026-12-07-A'].ex.dbbench[0].hr, bw: S.profile.bw.map(x => x.kg), st: S.profile.bwStart, offer: GB_OFFER() }));
    assert.deepStrictEqual(r, { n: 3, hr: 120, set: 140, bw: [80.4, 80], st: 80.4, offer: true });
  });
  await check('Datei noch gesperrt: warten statt leer starten', async () => {
    const c = await phone(Object.assign({}, a.files), {}, { locked: 2 }); await c.settled();
    assert.strictEqual(await c.p.evaluate(() => Object.keys(S.sessions).length), 3); assert.strictEqual(await c.p.evaluate(() => window.__ui.filter(x => x.gated).length), 0); await c.ctx.close();
  });
  await check('Falsches Passwort: Hinweis, nichts ändert sich', async () => {
    const r = await a.p.evaluate(() => GB.join('login', 'a@b.de', 'falsch!')); assert.ok(/stimmt nicht/.test(r.msg)); assert.ok(await a.p.evaluate(() => GB.guest));
  });
  await check('Konto anlegen: Trainings gehen mit, Beschwerden und Health bleiben auf dem iPhone', async () => {
    const r = await a.p.evaluate(() => GB.join('new', 'a@b.de', 'geheim1', { pain: 0 })); assert.deepStrictEqual(r, { ok: 1 });
    await a.p.waitForFunction(() => typeof PRV === 'object' && !GB.guest && S.syncSettled && DB.ready); await a.p.waitForFunction(() => !localStorage.getItem('celado.umzug'), null, { timeout: 15000 });
    const t = JSON.stringify(a.server); assert.strictEqual(Object.keys(a.server).filter(k => k.startsWith('log/')).length, 3); assert.ok(!/"src":"health"|"hr"|80\.4|rehaAreas/.test(t), t.slice(0, 600));
    assert.ok(!Object.values(a.server).some(d => d.pain != null)); assert.ok(!a.files.daten && !a.files['health-local']);
    const v = await a.p.evaluate(() => ({ pain: S.sessions['s-2026-12-07-A'].pain, hr: S.sessions['s-2026-12-07-A'].hr.avg, reha: rehaOn(), areas: S.profile.rehaAreas, bw: S.profile.bw.length })); assert.deepStrictEqual(v, { pain: 3, hr: 120, reha: true, areas: ['knee'], bw: 2 });
  });
  await check('Neuer Start mit Konto: Beschwerden kommen aus der Datei zurück', async () => {
    await a.open(); await a.settled(); await idle(a.p);
    assert.deepStrictEqual(await a.p.evaluate(() => [S.sessions['s-2026-12-14-A'].pain, S.profile.rehaAreas, S.sessions['s-2026-12-14-A'].ex.dbbench[0].hrr]), [2, ['knee'], 20]);
  });
  await check('Beschwerden einschalten schickt sie ins Konto, ausschalten nimmt sie heraus', async () => {
    await a.p.evaluate(() => PRV.set('pain', true)); await a.p.waitForFunction(() => !Object.keys(pendGet()).length); assert.strictEqual(a.server['log/sessions/s-2026-12-07-A'].pain, 3); assert.ok(a.server.profile.reha);
    await a.p.evaluate(() => PRV.set('pain', false)); await a.p.waitForFunction(() => !Object.keys(pendGet()).length); assert.strictEqual(a.server['log/sessions/s-2026-12-07-A'].pain, undefined); assert.strictEqual(a.server.profile.reha, undefined);
    assert.strictEqual(await a.p.evaluate(() => S.sessions['s-2026-12-07-A'].pain), 3);
  });
  await a.ctx.close();

  const acc = () => ({ profile: { myPlan: { start: '2026-11-02', extra: {}, days: { A: { wd: 2, title: 'Pull', items: [{ ex: 'latpull', sets: 3, reps: '8–12' }] }, B: { wd: 4, title: 'Beine', items: [{ ex: 'legpress', sets: 3, reps: '8–12' }] } } }, setup: 1, goals: {}, bw: [{ d: '2026-11-02', kg: 82, src: 'health' }], tour: '2026-11-02' }, 'log/sessions/s-2026-11-03-A': { type: 'session', date: '2026-11-03', day: 'A', ex: { latpull: [{ kg: 50, reps: 8, d: 1 }] }, warm: {} }, 'log/sessions/s-2026-12-07-A': { type: 'session', date: '2026-12-07', day: 'A', ex: { latpull: [{ kg: 55, reps: 8, d: 1 }] }, warm: {} } });
  let c = await phone({}, acc()); await c.p.click('#gbGuest'); await c.settled(); await seed(c.p); await idle(c.p);
  await check('Anmelden mit zwei Ständen fragt nach dem Plan', async () => {
    const r = await c.p.evaluate(() => GB.join('login', 'a@b.de', 'geheim1')); assert.strictEqual(r.ask.here, 3); assert.strictEqual(r.ask.there, 2); assert.ok(r.ask.planThere.startsWith('2 Tage')); assert.ok(r.ask.planHere.startsWith('1 Tag'));
    await c.p.evaluate(() => GB.joinCancel()); assert.ok(await c.p.evaluate(() => GB.guest)); assert.strictEqual(c.posts.length, 0);
  });
  await check('Zusammenlegen: alle Trainings da, Plan aus dem Konto', async () => {
    await c.p.evaluate(() => GB.join('login', 'a@b.de', 'geheim1')); await c.p.evaluate(() => GB.joinPick('konto'));
    await c.p.waitForFunction(() => typeof PRV === 'object' && !GB.guest && S.syncSettled && DB.ready); await c.p.waitForFunction(() => !localStorage.getItem('celado.umzug'), null, { timeout: 15000 });
    const ids = Object.keys(c.server).filter(k => k.startsWith('log/')); assert.strictEqual(ids.length, 5, ids.join()); assert.strictEqual(Object.keys(c.server.profile.myPlan.days).length, 2); assert.strictEqual(c.server.profile.bw.length, 3);
    assert.strictEqual(c.server['log/sessions/s-2026-12-07-A'].ex.latpull[0].kg, 55); assert.strictEqual(await c.p.evaluate(() => Object.keys(S.sessions).length), 5);
  });
  await c.ctx.close();
  await check('Bestehendes Konto bleibt, wie es ist', async () => {
    const d = await phone({}, acc()); await d.p.evaluate(() => localStorage.setItem('gymbuch.auth', JSON.stringify({ access_token: 'T', refresh_token: 'R', expires_at: 9e9, user: { id: 'u1', email: 'a@b.de' } }))); await d.open(); await d.settled();
    await d.p.evaluate(() => { S.profile.name = 'Test'; persist('profile'); }); await idle(d.p); assert.strictEqual(d.server.profile.bw[0].src, 'health'); assert.strictEqual(d.server.profile.share, undefined); assert.ok(!d.error, d.error); await d.ctx.close();
  });
  await check('Startbildschirm: Konto anlegen führt direkt in die Einrichtung, Health bleibt auf dem iPhone', async () => {
    const d = await phone(); await d.p.click('[data-gm=login]'); await d.p.click('[data-gm=register]'); assert.strictEqual(await d.p.textContent('#gateForm button[type=submit]'), 'Konto anlegen');
    await d.p.fill('#gMail', 'neu@b.de'); await d.p.fill('#gPw', 'geheim1'); await d.p.click('#gateForm button[type=submit]'); await d.settled(); await d.p.waitForFunction(() => S.profile.isNew);
    assert.deepStrictEqual(await d.p.evaluate(() => [!!GB.guest, needsSetup(), S.profile.share]), [false, true, { hk: 0, pain: 0 }]); assert.ok(!d.error, d.error); await d.ctx.close();
  });
  await check('Eigener Kalender: echte Tage, ohne Reha', async () => {
    const d = await phone(); await d.p.click('#gbGuest'); await d.settled(); await seed(d.p); const r = await d.p.evaluate(() => GW_CAL.days(28, true)); assert.strictEqual(r.length, 4); assert.ok(r.every(x => /^\d\d:\d\d$/.test(x.hm) && x.title === 'Push' && /1\. /.test(x.notes)));
    assert.ok(!(await d.p.evaluate(() => calSubOK()))); assert.ok(!d.error, d.error); await d.ctx.close();
  });
  await b.close(); process.exit(fail ? 1 : 0);
})();
