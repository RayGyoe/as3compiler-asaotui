// edge-check.cjs -- sample the right-most column and the bottom row of a screenshot:
// a stage smaller than the screen leaves them black (G57). Prints how many sampled
// pixels are pure black and the most common colours.
//
//   node edge-check.cjs ios-touch.device.standard.png
//
// `sips` converts to an uncompressed BMP first, so no image library is assumed.
const fs = require('fs');
const { spawnSync } = require('child_process');
const file = process.argv[2];
const bmp = file.replace(/\.png$/, '.edge.bmp');
const r = spawnSync('sips', ['-s', 'format', 'bmp', file, '--out', bmp], { encoding: 'utf8' });
if (r.status !== 0) { console.error(r.stderr || r.stdout); process.exit(1); }
const b = fs.readFileSync(bmp);
const off = b.readUInt32LE(10);
const w = b.readInt32LE(18);
const hRaw = b.readInt32LE(22);
const h = Math.abs(hRaw);
const bpp = b.readUInt16LE(28);
const topDown = hRaw < 0;
const bytes = bpp / 8;
const rowBytes = Math.ceil((bpp * w) / 32) * 4;
function px(x, y) {
  const row = topDown ? y : (h - 1 - y);
  const i = off + row * rowBytes + x * bytes;
  return [b[i + 2], b[i + 1], b[i]]; // BMP is BGR(A)
}
function isBlack(p) { return p[0] < 8 && p[1] < 8 && p[2] < 8; }
function tally(points, label) {
  let black = 0;
  const seen = new Map();
  for (const [x, y] of points) {
    const p = px(x, y);
    if (isBlack(p)) black++;
    const k = '#' + p.map((v) => v.toString(16).padStart(2, '0')).join('');
    seen.set(k, (seen.get(k) || 0) + 1);
  }
  const top = [...seen.entries()].sort((a, b2) => b2[1] - a[1]).slice(0, 4).map(([k, n]) => `${k}x${n}`).join(' ');
  console.log(`${label}: ${black}/${points.length} black; colours: ${top}`);
}
const right = [], bottom = [];
for (let i = 0; i < 40; i++) {
  right.push([w - 1 - (i % 3), Math.floor((h - 1) * i / 39)]);
  bottom.push([Math.floor((w - 1) * i / 39), h - 1 - (i % 3)]);
}
console.log(`${file}: ${w}x${h}`);
tally(right, '  right edge');
tally(bottom, '  bottom edge');
fs.unlinkSync(bmp);
