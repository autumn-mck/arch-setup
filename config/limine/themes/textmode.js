// Limine wallpaper: 1-bit, Bayer dithered. A ringed planet and two moons, lit from behind.
(() => {
const L = Layout({ margin: 288, seed: 3 });
// For ../render-plymouth.sh: ?bare (no box), ?sun=<degrees>,
// ?sheet=<n>&swing=<degrees>&parts=<x,y,w,h;...>&cols=<c> (n frames of each part on one sheet)
const Q = new URLSearchParams(location.search), BARE = Q.has("bare"), SHEET = +(Q.get("sheet") ?? 0);
const RAD = Math.PI / 180;
const CW = 9, CH = 16, PW = 1440, PH = 960;   // in art pixels (2x2 on screen)
const T = { c0: Math.round(L.cellX(0) / 18), r0: Math.round(L.rowY(0) / 32), cols: L.cols, rows: L.rows };
const tc = c => T.c0 + c, tr = r => T.r0 + r;                         // terminal cell -> screen cell

const C = { crust: "#181926", base: "#24273a", mauve: "#c6a0f6", pink: "#f5bde6" };   // Catppuccin Macchiato
const INK = C.mauve, BG = C.crust;
const cv = document.getElementById("c"), ctx = cv.getContext("2d");
ctx.imageSmoothingEnabled = false;
const px = (x, y, w, h, col) => { ctx.fillStyle = col; ctx.fillRect(x, y, w, h); };
const fill = (c0, r0, c1, r1, col) => px(c0 * CW, r0 * CH, (c1 - c0 + 1) * CW, (r1 - r0 + 1) * CH, col);

// light shade: one pixel in four
function shade(c0, r0, c1, r1, col) {
  ctx.fillStyle = col;
  for (let y = r0 * CH; y < (r1 + 1) * CH; y++)
    for (let x = c0 * CW; x < (c1 + 1) * CW; x++)
      if (x % 2 === 0 && y % 2 === 0) ctx.fillRect(x, y, 1, 1);
}
// double-line frame through the middle of the border cells
function box(c0, r0, c1, r1, col) {
  const xL = c0 * CW + 4, xR = c1 * CW + 4, yT = r0 * CH + 7, yB = r1 * CH + 7;
  const rect = (a, b, c, d) => { px(a, b, c - a + 1, 1, col); px(a, d, c - a + 1, 1, col); px(a, b, 1, d - b + 1, col); px(c, b, 1, d - b + 1, col); };
  rect(xL - 1, yT - 1, xR + 1, yB + 1); rect(xL + 1, yT + 1, xR - 1, yB - 1);
}
// the title, in Limine's built-in 8x16 font (common/lib/gterm.c): one hex byte per pixel row
const FONT = {
  b: "0000c0c0c0dce6c6c6c6c6e6dc000000",
  o: "00000000007cc6c6c6c6c6c67c000000",
  t: "0000303030fe3030303030361c000000",
};
function text(c, r, str, col, bg) {
  [...str].forEach((ch, i) => {
    fill(c + i, r, c + i, r, bg);
    if (ch === " ") return;
    ctx.fillStyle = col;
    for (let y = 0; y < CH; y++) {
      const bits = parseInt(FONT[ch].substr(y * 2, 2), 16);
      for (let x = 0; x < 8; x++) if (bits & (0x80 >> x)) ctx.fillRect((c + i) * CW + x, r * CH + y, 1, 1);
    }
  });
}

// the box round Limine's entry tree
const mid = Math.floor(T.rows / 2);
const D = { c0: tc(T.cols / 2 - 22), c1: tc(T.cols / 2 + 21), r0: tr(mid - 7), r1: tr(mid + 6) };

// the scene: brightness (0..1) in a buffer, then dithered
const B = new Float32Array(PW * PH);
function hash2(ix, iy) { let h = Math.imul(ix, 374761393) + Math.imul(iy, 668265263) + 1013904223 | 0;
  h = Math.imul(h ^ h >>> 13, 1274126177); return ((h ^ h >>> 16) >>> 0) / 4294967296; }
function vnoise(x, y) { const ix = Math.floor(x), iy = Math.floor(y), fx = x - ix, fy = y - iy;
  const sx = fx * fx * (3 - 2 * fx), sy = fy * fy * (3 - 2 * fy);
  const a = hash2(ix, iy), b = hash2(ix + 1, iy), c = hash2(ix, iy + 1), d = hash2(ix + 1, iy + 1);
  return a + (b - a) * sx + (c - a) * sy + (a - b - c + d) * sx * sy; }

// x right, y down, z toward the viewer; l points at the sun
function planet(P, { l, tilt = 0, stripes = null, shadow = null }) {
  const ln = Math.hypot(...l);
  for (let y = Math.max(0, P.y - P.r); y <= Math.min(PH - 1, P.y + P.r); y++)
    for (let x = Math.max(0, P.x - P.r); x <= Math.min(PW - 1, P.x + P.r); x++) {
      const dx = (x - P.x) / P.r, dy = (y - P.y) / P.r, d2 = dx * dx + dy * dy;
      if (d2 > 1) continue;
      const dz = Math.sqrt(1 - d2);
      let I = Math.pow(Math.max(0, (dx * l[0] + dy * l[1] + dz * l[2]) / ln), 1.2);
      if (stripes) {
        const lat = -dx * Math.sin(tilt) + dy * Math.cos(tilt);
        I *= 1 - stripes.amp * (.5 + .5 * Math.sin(lat * stripes.freq + (vnoise(dx * 2 + 3, lat * 9) - .5) * stripes.warp));
      }
      if (shadow && shadow(x, y)) I *= .3;
      B[y * PW + x] = I;
    }
}
// ring: an annulus in a tilted plane through the planet, with gaps
function ringDisc(P, { r1, r2, ratio, tilt, gaps, density, shadowK }, part, L3) {
  const c = Math.cos(tilt), s = Math.sin(tilt), k = Math.sqrt(1 - ratio * ratio);
  // sunlight on the ring plane
  const n = [s * k, -c * k, c * c * ratio + s * s * ratio];          // cross(e1, e2)
  const ndl = n[0] * L3[0] + n[1] * L3[1] + n[2] * L3[2], sameSide = Math.sign(ndl) === Math.sign(n[2]);
  const illum = sameSide ? .35 + .65 * Math.sqrt(Math.abs(ndl)) : .2 + .3 * Math.sqrt(Math.abs(ndl));
  const reach = Math.ceil(r2 * Math.hypot(s, ratio * c));
  for (let y = Math.max(0, P.y - reach); y <= Math.min(PH - 1, P.y + reach); y++)
    for (let x = Math.max(0, P.x - r2); x <= Math.min(PW - 1, P.x + r2); x++) {
      const dx = x - P.x, dy = y - P.y, u = dx * c + dy * s, v = (-dx * s + dy * c) / ratio, rr = Math.hypot(u, v);
      if (rr < r1 || rr > r2) continue;
      const front = v > 0;
      if ((part === "front") !== front) continue;
      if (!front && dx * dx + dy * dy < P.r * P.r) continue;
      const t = (rr - r1) / (r2 - r1);
      if (gaps.some(([a, b]) => t > a && t < b)) continue;
      let I = density(t) * illum * (front ? 1 : .78);   // back half darker
      // in the planet's shadow?
      const z = v * k, b = dx * L3[0] + dy * L3[1] + z * L3[2], cc = dx * dx + dy * dy + z * z - P.r * P.r;
      if (b < 0 && b * b > cc) I *= shadowK;
      B[y * PW + x] = I;
    }
}
// is the planet point under (x, y) shadowed by the ring?
function ringShadow(P, R, L3) {
  const c = Math.cos(R.tilt), s = Math.sin(R.tilt), k = Math.sqrt(1 - R.ratio * R.ratio);
  const e1 = [c, s, 0], e2 = [-s * R.ratio, c * R.ratio, k];
  const n = [e1[1] * e2[2] - e1[2] * e2[1], e1[2] * e2[0] - e1[0] * e2[2], e1[0] * e2[1] - e1[1] * e2[0]];
  const den = L3[0] * n[0] + L3[1] * n[1] + L3[2] * n[2];
  return (x, y) => {
    if (Math.abs(den) < 1e-6) return false;
    const dx = x - P.x, dy = y - P.y, dz = Math.sqrt(Math.max(0, P.r * P.r - dx * dx - dy * dy));
    const t = -(dx * n[0] + dy * n[1] + dz * n[2]) / den; if (t <= 0) return false;
    const hx = dx + t * L3[0], hy = dy + t * L3[1], hz = dz + t * L3[2];
    const rho = Math.hypot(hx * e1[0] + hy * e1[1] + hz * e1[2], hx * e2[0] + hy * e2[1] + hz * e2[2]);
    const f = (rho - R.r1) / (R.r2 - R.r1);
    return rho > R.r1 && rho < R.r2 && !R.gaps.some(([a, b]) => f > a && f < b);
  };
}

const SUN0 = [-.78, .06, -.5];                      // low, left and behind
const PLANET = { x: 1215, y: 650, r: 195 };
const RING = { r1: 245, r2: 395, ratio: .22, tilt: -.25, gaps: [[.4, .47], [.78, .82]],
  density: t => .3 + .4 * Math.abs(Math.sin(t * 8.5)), shadowK: .4 };
const MOONS = [{ x: 285, y: 330, r: 46 }, { x: 190, y: 735, r: 13 }];

// dust, kept off the rows Limine writes on
const TEXT_ROWS = [1, 3, T.rows - 3, T.rows - 2].map(tr);
const onText = (x, y) => TEXT_ROWS.includes(Math.floor(y / CH)) && x >= tc(0) * CW && x < tc(T.cols) * CW;
const DUST = [];
for (let i = 0; i < 520; i++) {
  const y = Math.floor(L.R(0, PH)), x = Math.floor(L.R(0, PW));
  if (!onText(x, y)) DUST.push(y * PW + x);
}

// fill B with the scene, the sun swung `swing` radians
function scene(swing) {
  const sun = [SUN0[0] * Math.cos(swing) + SUN0[2] * Math.sin(swing), SUN0[1], SUN0[2] * Math.cos(swing) - SUN0[0] * Math.sin(swing)];
  const sun3 = sun.map(v => v / Math.hypot(...sun));
  B.fill(0);
  for (const i of DUST) B[i] = 1;
  ringDisc(PLANET, RING, "back", sun3);
  planet(PLANET, { l: sun, tilt: RING.tilt, stripes: { amp: .22, freq: 15, warp: 1.6 },
    shadow: ringShadow(PLANET, RING, sun3) });
  ringDisc(PLANET, RING, "front", sun3);
  for (const m of MOONS) planet(m, { l: sun });
}

// brightness -> ink, with an 8x8 Bayer matrix
const BAYER8 = (() => { let m = [[0]]; for (let n = 0; n < 3; n++) { const k = m.length, o = [];
  for (let y = 0; y < 2 * k; y++) { o.push([]); for (let x = 0; x < 2 * k; x++) {
    const v = 4 * m[y % k][x % k]; o[y].push(v + [[0, 2], [3, 1]][Math.floor(y / k)][Math.floor(x / k)]); } } m = o; } return m; })();
const rgba = hex => (0xff000000 | parseInt(hex.slice(5, 7), 16) << 16 | parseInt(hex.slice(3, 5), 16) << 8 | parseInt(hex.slice(1, 3), 16)) >>> 0;
const INK32 = rgba(INK), BG32 = rgba(BG);            // as little-endian pixels
// paint a region of B onto the canvas
function paint(sx, sy, w, h, dx, dy) {
  const img = ctx.createImageData(w, h), out = new Uint32Array(img.data.buffer);
  for (let y = 0; y < h; y++) {
    const row = BAYER8[(sy + y) % 8];
    for (let x = 0; x < w; x++)
      out[y * w + x] = B[(sy + y) * PW + sx + x] > (row[(sx + x) % 8] + .5) / 64 ? INK32 : BG32;
  }
  ctx.putImageData(img, dx, dy);
}

if (SHEET) {
  const parts = Q.get("parts").split(";").map(p => p.split(",").map(Number));
  const cols = +(Q.get("cols") ?? 8), swing = +(Q.get("swing") ?? 0) * RAD, rowsPer = Math.ceil(SHEET / cols);
  cv.width = cols * Math.max(...parts.map(p => p[2]));
  cv.height = rowsPer * parts.reduce((sum, p) => sum + p[3], 0);
  for (const e of [document.documentElement, document.body, cv])
    Object.assign(e.style, { width: cv.width + "px", height: cv.height + "px" });
  px(0, 0, cv.width, cv.height, BG);
  for (let i = 0; i < SHEET; i++) {
    scene(SHEET > 1 ? swing * i / (SHEET - 1) : 0);
    let band = 0;
    for (const [x, y, w, h] of parts) {
      paint(x, y, w, h, (i % cols) * w, band + Math.floor(i / cols) * h);
      band += rowsPer * h;
    }
  }
  return;
}

scene(+(Q.get("sun") ?? 0) * RAD);
paint(0, 0, PW, PH, 0, 0);

// the box and its shadow
if (!BARE) {
  fill(D.c0, D.r0, D.c1, D.r1, BG);
  box(D.c0, D.r0, D.c1, D.r1, INK);
  text(D.c0 + 3, D.r0, " boot ", INK, BG);
  shade(D.c0 + 2, D.r1 + 1, D.c1 + 2, D.r1 + 1, INK); shade(D.c1 + 1, D.r0 + 1, D.c1 + 2, D.r1, INK);
}

L.mock({ key: C.mauve, bright: C.pink, selFg: C.base });
})();
