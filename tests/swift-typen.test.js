// Kein Typ darf im selben Ziel zweimal stehen, sonst bricht der Xcode-Build („invalid redeclaration“). Start: node tests/swift-typen.test.js
const fs = require('fs'), path = require('path');
let fail = 0;
for (const dir of ['ios/App/App', 'ios/App/GlowrepWatch', 'ios/App/GlowrepWidget']) {
  const d = path.resolve(__dirname, '..', dir), seen = {};
  if (!fs.existsSync(d)) continue;
  for (const f of fs.readdirSync(d).filter(f => f.endsWith('.swift'))) fs.readFileSync(path.join(d, f), 'utf8').split('\n').forEach((l, i) => {
    const m = l.match(/^(?:(?:final|public|indirect|nonisolated|@\w+(?:\([^)]*\))?) )*(?:struct|class|enum|actor|protocol|typealias) (\w+)/);
    if (m) (seen[m[1]] = seen[m[1]] || []).push(f + ':' + (i + 1));
  });
  for (const [n, w] of Object.entries(seen)) if (w.length > 1) { fail++; console.log('FAIL', n, 'doppelt:', w.join(', ')); }
}
console.log(fail ? '' : 'ok   keine doppelten Typen'); process.exit(fail ? 1 : 0);
