// data/raw/*.bin -> data/fused/*.bin und data/ema/*.bin im Format der Uhr
// (float32: t, Beschleunigung ohne Schwerkraft [g], Drehung [rad/s], Schwerkraft-Richtung).
// fused: Schwerkraft aus Gyro + Beschleunigung (ähnlich wie Apples CMDeviceMotion), ema: nur Tiefpass.
const fs = require('fs'), path = require('path');
const dir = path.join(__dirname, 'data'), D = Math.PI / 180;
function convert(a, n, fused) {
  const out = new Float32Array(n * 10);
  let gx = a[1], gy = a[2], gz = a[3], ex = a[1], ey = a[2], ez = a[3];
  { const l = Math.hypot(gx, gy, gz); gx /= l; gy /= l; gz /= l; }
  for (let i = 0; i < n; i++) {
    const o = i * 7, t = a[o], ax = a[o + 1], ay = a[o + 2], az = a[o + 3];
    const wx = a[o + 4] * D, wy = a[o + 5] * D, wz = a[o + 6] * D;
    let ux, uy, uz, qx, qy, qz;
    if (fused) {
      const dt = i ? Math.min(0.1, t - a[o - 7]) : 0.02;
      // Schwerkraft dreht sich im System der Uhr mit -w x g, langsam zur gemessenen Beschleunigung ziehen
      const cx = wy * gz - wz * gy, cy = wz * gx - wx * gz, cz = wx * gy - wy * gx;
      gx -= dt * cx; gy -= dt * cy; gz -= dt * cz;
      const am = Math.hypot(ax, ay, az), k = Math.abs(am - 1) < 0.3 ? 0.02 : 0.002;
      gx += k * (ax / am - gx); gy += k * (ay / am - gy); gz += k * (az / am - gz);
      const l = Math.hypot(gx, gy, gz); gx /= l; gy /= l; gz /= l;
      ux = ax - gx; uy = ay - gy; uz = az - gz; qx = gx; qy = gy; qz = gz;
    } else {
      ex += (ax - ex) / 25; ey += (ay - ey) / 25; ez += (az - ez) / 25;
      const l = Math.hypot(ex, ey, ez) || 1;
      ux = ax - ex; uy = ay - ey; uz = az - ez; qx = ex / l; qy = ey / l; qz = ez / l;
    }
    out.set([t, ux, uy, uz, wx, wy, wz, qx, qy, qz], i * 10);
  }
  return out;
}
for (const v of ['fused', 'ema']) fs.mkdirSync(path.join(dir, v), { recursive: true });
for (const f of fs.readdirSync(path.join(dir, 'raw'))) {
  const b = fs.readFileSync(path.join(dir, 'raw', f)), a = new Float32Array(b.buffer, b.byteOffset, b.length / 4), n = a.length / 7;
  for (const v of ['fused', 'ema']) {
    fs.writeFileSync(path.join(dir, v, f), Buffer.from(convert(a, n, v === 'fused').buffer));
    fs.copyFileSync(path.join(dir, f.replace('.bin', '.json')), path.join(dir, v, f.replace('.bin', '.json')));
  }
}
console.log('fertig');
