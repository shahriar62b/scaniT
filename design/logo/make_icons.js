// Draws the scaniT logo on a 32x32 pixel grid and writes every app icon.
// Run from the project root: node design/logo/make_icons.js
const fs = require('fs'), zlib = require('zlib');
const N = 32;
const NIGHT = [13, 43, 51], MINT = [127, 224, 210], PAPER = [246, 241, 228];
const SHADE = [207, 200, 180], INK = [18, 35, 42], BEAM = [255, 90, 60];

// The art only; the background is null, so icons can add their own.
const art = Array.from({ length: N }, () => Array(N).fill(null));
const rect = (x, y, w, h, c) => {
  for (let j = y; j < y + h; j++) for (let i = x; i < x + w; i++) art[j][i] = c;
};
// A page with a folded corner...
rect(7, 3, 18, 15, PAPER);
for (let i = 0; i < 4; i++) rect(21 + i, 3, 1, i + 1, null);
for (let i = 0; i < 4; i++) rect(21, 3 + i, i + 1, 1, SHADE);
// ...that carries a barcode...
let x = 9;
[2, 1, 1, 2, 3, 1, 1, 1, 2].forEach((w, i) => { if (i % 2 === 0) rect(x, 8, w, 10, INK); x += w; });
// ...and becomes pixels as the beam passes.
rect(4, 18, 24, 2, BEAM);
const keep = [0.9, 0.75, 0.6, 0.45, 0.3, 0.2, 0.12, 0.06];
const bayer = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]];
for (let j = 0; j < 8; j++) for (let i = 0; i < 18; i++)
  if ((bayer[j % 4][i % 4] + 0.5) / 16 < keep[j]) rect(7 + i, 21 + j, 1, 1, j < 3 ? PAPER : MINT);

const crc = (b) => { let c = ~0; for (const v of b) { c ^= v; for (let k = 0; k < 8; k++) c = (c >>> 1) ^ (0xedb88320 & -(c & 1)); } return ~c >>> 0; };
/// [at] returns [r, g, b, a] for a pixel. Without [alpha] the image is opaque.
function png(size, at, alpha = true) {
  const d = alpha ? 4 : 3, raw = Buffer.alloc(size * (size * d + 1));
  for (let y = 0, o = 0; y < size; y++) { o++; for (let i = 0; i < size; i++) for (const v of at(i, y).slice(0, d)) raw[o++] = Math.round(v); }
  const chunk = (t, b) => { const m = Buffer.concat([Buffer.from(t), b]), l = Buffer.alloc(4), c = Buffer.alloc(4);
    l.writeUInt32BE(b.length); c.writeUInt32BE(crc(m)); return Buffer.concat([l, m, c]); };
  const head = Buffer.alloc(13); head.writeUInt32BE(size, 0); head.writeUInt32BE(size, 4); head.set([8, alpha ? 6 : 2, 0, 0, 0], 8);
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', head),
    chunk('IDAT', zlib.deflateSync(raw, { level: 9 })), chunk('IEND', Buffer.alloc(0))]);
}
/// Averages 8x8 samples per pixel, so sizes that do not fit the grid stay even.
/// [sample] takes fractions of the icon and returns a colour or null.
const smooth = (size, sample) => (px, py) => {
  let r = 0, g = 0, b = 0, n = 0;
  for (let j = 0; j < 8; j++) for (let i = 0; i < 8; i++) {
    const c = sample((px + (i + 0.5) / 8) / size, (py + (j + 0.5) / 8) / size);
    if (c) { r += c[0]; g += c[1]; b += c[2]; n++; }
  }
  return n ? [r / n, g / n, b / n, n * 255 / 64] : [0, 0, 0, 0];
};
const cell = (u, v, units) => { // the art centred on a square of [units] cells
  const off = (units - N) / 2, i = Math.floor(u * units - off), j = Math.floor(v * units - off);
  return i >= 0 && j >= 0 && i < N && j < N ? art[j][i] : null;
};
const square = (u, v) => cell(u, v, N) || NIGHT;
const rounded = (u, v) => {
  const r = 0.2, dx = Math.max(r - u, u - 1 + r, 0), dy = Math.max(r - v, v - 1 + r, 0);
  return dx * dx + dy * dy > r * r ? null : square(u, v);
};
const icon = (size, sample, alpha) => png(size, smooth(size, sample), alpha);
const write = (path, data) => { fs.mkdirSync(path.replace(/\/[^/]*$/, ''), { recursive: true }); fs.writeFileSync(path, data); };

// The logo itself.
let svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${N} ${N}" shape-rendering="crispEdges"><rect width="${N}" height="${N}" fill="rgb(${NIGHT})"/>`;
art.forEach((row, y) => { for (let i = 0; i < N;) { let e = i; while (e < N && row[e] === row[i]) e++;
  if (row[i]) svg += `<rect x="${i}" y="${y}" width="${e - i}" height="1" fill="rgb(${row[i]})"/>`; i = e; } });
write('design/logo/logo.svg', svg + '</svg>\n');
write('design/logo/logo.png', icon(512, rounded));
write('assets/logo.png', icon(256, rounded));

// Android: old square-ish icons, and adaptive layers. 54 cells across keeps the
// art inside the circle that every launcher shape shows.
const res = 'android/app/src/main/res';
for (const [name, scale] of [['mdpi', 1], ['hdpi', 1.5], ['xhdpi', 2], ['xxhdpi', 3], ['xxxhdpi', 4]]) {
  write(`${res}/mipmap-${name}/ic_launcher.png`, icon(48 * scale, rounded));
  write(`${res}/mipmap-${name}/ic_launcher_foreground.png`, icon(108 * scale, (u, v) => cell(u, v, 54)));
  write(`${res}/mipmap-${name}/ic_launcher_monochrome.png`, icon(108 * scale, (u, v) => {
    const c = cell(u, v, 54); return c && c !== INK && c !== SHADE ? [255, 255, 255] : null; }));
}
write(`${res}/mipmap-anydpi-v26/ic_launcher.xml`, `<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
    <monochrome android:drawable="@mipmap/ic_launcher_monochrome" />
</adaptive-icon>
`);
write(`${res}/values/colors.xml`, `<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#0D2B33</color>
</resources>
`);

// iOS wants opaque squares and rounds them itself.
const ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
for (const f of fs.readdirSync(ios)) {
  const m = f.match(/^Icon-App-([\d.]+)x[\d.]+@(\d)x\.png$/);
  if (m) write(`${ios}/${f}`, icon(Math.round(m[1] * m[2]), square, false));
}
const mac = 'macos/Runner/Assets.xcassets/AppIcon.appiconset';
for (const s of [16, 32, 64, 128, 256, 512, 1024]) write(`${mac}/app_icon_${s}.png`, icon(s, rounded));

// Windows: several sizes in one .ico file.
const images = [16, 20, 24, 32, 40, 48, 64, 128, 256].map((s) => [s, icon(s, rounded)]);
const dir = Buffer.alloc(6 + 16 * images.length); dir.writeUInt16LE(1, 2); dir.writeUInt16LE(images.length, 4);
let at = dir.length;
images.forEach(([s, d], i) => { const o = 6 + 16 * i; dir[o] = dir[o + 1] = s % 256; dir.writeUInt16LE(1, o + 4);
  dir.writeUInt16LE(32, o + 6); dir.writeUInt32LE(d.length, o + 8); dir.writeUInt32LE(at, o + 12); at += d.length; });
write('windows/runner/resources/app_icon.ico', Buffer.concat([dir, ...images.map((i) => i[1])]));
