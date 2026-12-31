// =====================================================================
// world（方塊畫風）：材質 atlas、方塊網格（隱藏面剔除＋角落 AO）、地形區塊、地標、店、磚頭塔、雲、招牌、
// 瞄準外框、特效、遮擋淡化。1 公尺＝1 塊、每公尺 16 像素。
// （THREE 只在 initThree() 之後使用；載不到 three.js 時這段都不會跑）
// =====================================================================
let renderer = null, scene = null, camera = null, sun = null, hemi = null;
let MAT = null, ATLAS = null;
const TMP = {};
const W = { chunks: [], fence: null, decal: null, tower: null, towerSign: null, clouds: [], sky: null, far: null, lamps: null, marker: null, markerPosts: null, markerFill: null };
const shopVis = new Map();      // 店 id → 建築紀錄
const landmarkVis = {};         // 地標 id → 建築紀錄
let colliders = [];             // 建築與道具的 AABB（世界座標）
let stepZones = [];             // 服務處門前台階（地面高度）
let towerCount = 0;
let lampState = [];
const roadsAnimating = new Set();
const claimPending = new Set();
const anims = [];
const FX = { flying: 0, dust: 0, lastGain: null, overlay: 0, live: new Set() };
const FONT_STACK = '"Noto Sans TC", "PingFang TC", "Heiti TC", "Microsoft JhengHei", system-ui, sans-serif';
// 遮擋淡化：只剩一層半透明；高的建築（> 6 m）再淡一點；顏色壓暗一點，看起來不會像一層白霧
const GHOST_OP = 0.16, GHOST_OP_TALL = 0.12, GHOST_TINT = 0.82;

// 動畫一律用實際時間算進度（fps 很低時也照秒數做完）
function anim(dur, step, done, delay) {
  const a = { t0: performance.now() + (delay || 0) * 1000, dur: Math.max(0.001, dur), step, done };
  anims.push(a);
  return a;
}
// 測試用：暫停所有動畫（截「疊到一半」的圖），恢復時把暫停的時間補回去
const animPause = { on: false, t: 0 };
function pauseAnims(on) {
  if (on && !animPause.on) { animPause.on = true; animPause.t = performance.now(); }
  else if (!on && animPause.on) { const d = performance.now() - animPause.t; animPause.on = false; for (const a of anims) a.t0 += d; }
  return animPause.on;
}
function tickAnims() {
  if (animPause.on) return;
  const now = performance.now();
  for (let k = anims.length - 1; k >= 0; k--) {
    const a = anims[k];
    if (!a || now < a.t0) continue;
    const p = Math.min(1, (now - a.t0) / (a.dur * 1000));
    if (a.step) a.step(p);
    if (p >= 1) { const at = anims.indexOf(a); if (at >= 0) anims.splice(at, 1); if (a.done) a.done(); }
  }
}
function finishAnim(a) {
  const at = anims.indexOf(a);
  if (at < 0) return;
  anims.splice(at, 1);
  try { if (a.step) a.step(1); if (a.done) a.done(); } catch (e) { /* 收尾 */ }
}
const easeOut = p => 1 - Math.pow(1 - p, 3);

function initTemps() {
  TMP.m4 = new THREE.Matrix4(); TMP.q = new THREE.Quaternion(); TMP.e = new THREE.Euler();
  TMP.p = new THREE.Vector3(); TMP.s = new THREE.Vector3(); TMP.c = new THREE.Color(); TMP.c2 = new THREE.Color();
  TMP.v = new THREE.Vector3(); TMP.v2 = new THREE.Vector3(); TMP.v3 = new THREE.Vector3(); TMP.obj = new THREE.Object3D(); TMP.box3 = new THREE.Box3();
  TMP.q2 = new THREE.Quaternion();
}
function tagMesh(m, kind) { m.userData.kind = kind; return m; }

// ---------------- 顏色小工具（數字 hex；頂點色是線性空間） ----------------
const hn = h => (typeof h === 'string' ? parseInt(h.slice(1), 16) : h);
const hx = h => [(h >> 16) & 255, (h >> 8) & 255, h & 255];
const c255 = v => Math.max(0, Math.min(255, Math.round(v)));
const nhex = (r, g, b) => (c255(r) << 16) | (c255(g) << 8) | c255(b);
const nmix = (a, b, t) => { const A = hx(hn(a)), B = hx(hn(b)); return nhex(A[0] + (B[0] - A[0]) * t, A[1] + (B[1] - A[1]) * t, A[2] + (B[2] - A[2]) * t); };
const nmul = (a, k) => { const A = hx(hn(a)); return nhex(A[0] * k, A[1] * k, A[2] * k); };
const ncss = h => '#' + hn(h).toString(16).padStart(6, '0').toUpperCase();
const s2l = c => (c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4));
function lin(h, k) { const A = hx(hn(h)), m = k == null ? 1 : k; return [s2l(A[0] / 255) * m, s2l(A[1] / 255) * m, s2l(A[2] / 255) * m]; }
const km = k => Math.pow(k, 2.2);
const scl = (c, k) => [c[0] * k, c[1] * k, c[2] * k];
const WHITE = [1, 1, 1];
const gray = v => nhex(v * 255, v * 255, v * 255);
const warm = v => nhex(v * 255, v * 251, v * 243);
function hash2(i, j, s) { let h = (i * 374761393 + j * 668265263 + s * 982451653) | 0; h = Math.imul(h ^ (h >>> 13), 1274126177); h ^= h >>> 16; return (h >>> 0) / 4294967296; }
function vnoise(seed, scale) {
  return (x, z) => {
    const fx = x / scale, fz = z / scale, i = Math.floor(fx), j = Math.floor(fz), tx = fx - i, tz = fz - j;
    const sx = tx * tx * (3 - 2 * tx), sz = tz * tz * (3 - 2 * tz);
    const a = hash2(i, j, seed), b = hash2(i + 1, j, seed), c = hash2(i, j + 1, seed), d = hash2(i + 1, j + 1, seed);
    return a + (b - a) * sx + (c - a) * sz + (a - b - c + d) * sx * sz;
  };
}

// =====================================================================
// 材質 atlas：512×512，每格 32×32，中間 16×16 是貼圖，四周 8 px 是同一塊往外重複的邊（gutter）
// =====================================================================
const TS = 16, CS = 32, GU = 8, AN = 16, AP = CS * AN;
let atlasPix = null, atlasCanvas = null;
const TL = {};
const TILE_NAMES = [];
const NOTINT = new Set();
function tile(name, paint, noTint) {
  const id = TILE_NAMES.length;
  TILE_NAMES.push(name);
  TL[name] = id;
  if (noTint) NOTINT.add(id);
  const ox = (id % AN) * CS + GU, oy = ((id / AN) | 0) * CS + GU;
  const R = rng(9001 + id * 131);
  const put = (x, y, h) => {
    if (x < 0 || y < 0 || x >= TS || y >= TS) return;
    const i = ((oy + y) * AP + ox + x) * 4;
    atlasPix[i] = (h >> 16) & 255; atlasPix[i + 1] = (h >> 8) & 255; atlasPix[i + 2] = h & 255; atlasPix[i + 3] = 255;
  };
  const putW = (x, y, h) => put(((x % TS) + TS) % TS, ((y % TS) + TS) % TS, h);
  const fill = (x, y, w, h, c) => { for (let j = y; j < y + h; j++) for (let i = x; i < x + w; i++) put(i, j, c); };
  const pick = pal => { let tot = 0; for (const p of pal) tot += p[1]; let r = R() * tot; for (const p of pal) { if ((r -= p[1]) < 0) return p[0]; } return pal[0][0]; };
  const noise = pal => { for (let y = 0; y < TS; y++) for (let x = 0; x < TS; x++) put(x, y, pick(pal)); };
  paint({ put, putW, fill, R, pick, noise });
  for (let y = -GU; y < TS + GU; y++) for (let x = -GU; x < TS + GU; x++) {
    if (x >= 0 && y >= 0 && x < TS && y < TS) continue;
    const sx = ((x % TS) + TS) % TS, sy = ((y % TS) + TS) % TS;
    const si = ((oy + sy) * AP + ox + sx) * 4, di = ((oy + y) * AP + ox + x) * 4;
    for (let k = 0; k < 4; k++) atlasPix[di + k] = atlasPix[si + k];
  }
  return id;
}
function paintSlab({ put, R }) {
  for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) {
    let c = nmul(0xACA499, 0.975 + R() * 0.05);
    if (x === 0 || y === 0) c = 0xB9B1A6;
    if (x === 15 || y === 15) c = 0x948C82;
    put(x, y, c);
  }
  for (let n = 0; n < 4; n++) put(2 + ((R() * 12) | 0), 2 + ((R() * 12) | 0), n % 2 ? 0x9E968B : 0xB7AFA4);
}
function paintPavers({ put, fill, R }, base0, grout) {
  fill(0, 0, 16, 16, grout);
  for (let qy = 0; qy < 2; qy++) for (let qx = 0; qx < 2; qx++) {
    const base = nmul(base0, 0.97 + R() * 0.05);
    fill(qx * 8 + 1, qy * 8 + 1, 7, 7, base);
    for (let i = 1; i < 8; i++) put(qx * 8 + i, qy * 8 + 1, nmul(base, 1.03));
    put(qx * 8 + 2 + ((R() * 5) | 0), qy * 8 + 3 + ((R() * 4) | 0), nmul(base, 0.95));
  }
}
function paintWindow({ put, fill }, glass, sheen, frame, frameShade) {
  fill(0, 0, 16, 16, frame);
  fill(0, 15, 16, 1, frameShade); fill(15, 0, 1, 16, frameShade);
  fill(2, 2, 12, 12, glass);
  fill(7, 2, 2, 12, frame); fill(2, 7, 12, 2, frame);
  for (const [px, py] of [[2, 2], [9, 2], [2, 9], [9, 9]]) { put(px + 3, py, sheen); put(px + 2, py + 1, sheen); put(px + 1, py + 2, sheen); put(px, py + 3, sheen); put(px + 4, py + 1, sheen); put(px + 3, py + 2, sheen); }
}
// 落地櫥窗下半：玻璃 0～10 列、窗台 11～15 列；kind 決定裡面擺什麼
function paintShopWinB(p, kind) {
  const { put, fill, R } = p;
  fill(0, 0, 16, 16, 0xFFFFFF);
  fill(1, 0, 14, 11, 0xA7D8F0);
  fill(0, 11, 16, 1, 0xE3DACC); fill(0, 15, 16, 1, 0xE3DACC);
  if (kind === 'food') {
    fill(2, 1, 4, 3, 0xFFF6DA); fill(3, 2, 2, 1, 0xC9A67C);
    fill(1, 7, 14, 2, 0xC98B4E); fill(1, 8, 14, 1, 0xA86E3A);
    for (const bx0 of [3, 7, 11]) { fill(bx0, 5, 3, 2, 0xFFFFFF); put(bx0 + 1, 5, 0xF28C28); }
  } else {
    for (const sy of [3, 7]) fill(1, sy, 14, 1, 0xC9A67C);
    if (kind === 'books') {
      const BC = [0x4C5FC1, 0xF2C14E, 0x7BC8A4, 0xE07B39, 0xFFF6DA, 0x8A94A6];
      let n = 0;
      for (const sy of [3, 7]) for (let x = 2; x < 14; x++) { if (R() < 0.12) continue; const hh = 3 + ((R() * 2) | 0); fill(x, sy - hh, 1, hh, BC[n++ % BC.length]); }
    } else {
      const GC = [0xF28C28, 0xFFD166, 0x7BC8A4, 0x8CC152, 0xB39DDB];
      let n = 0;
      for (const sy of [3, 7]) for (let x = 2; x < 14; x += 3) { const w = 1 + ((R() * 2) | 0), hh = 1 + ((R() * 2) | 0); fill(x, sy - hh, w, hh, GC[n++ % GC.length]); }
    }
  }
  for (let i = 0; i < 5; i++) { put(13 - i, 1 + i, 0xD8F1FC); put(10 - i, 1 + i, 0xD8F1FC); }
}
function paintGlassDoor({ put, fill }, top, frame) {
  fill(0, 0, 16, 16, frame);
  if (top) { fill(3, 3, 10, 13, 0x8FC8E6); for (let i = 0; i < 5; i++) put(10 - i, 5 + i, 0xCDEBFA); }
  else { fill(3, 0, 10, 12, 0x8FC8E6); fill(10, 1, 1, 7, 0xFFFFFF); for (let i = 0; i < 4; i++) put(6 - i, i, 0xCDEBFA); }
}
function paintBrickItem({ put, R }, c) {
  for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) {
    let v = nmul(c, 0.97 + R() * 0.06);
    if (x === 0) v = nmix(c, 0xFFFFFF, 0.2);
    if (y === 1) v = nmix(c, 0xFFFFFF, 0.15);
    if (y === 0) v = nmix(c, 0xFFFFFF, 0.28);
    if (x === 15) v = nmul(c, 0.8);
    if (y === 14) v = nmul(c, 0.8);
    if (y === 15) v = nmul(c, 0.72);
    put(x, y, v);
  }
  put(4 + ((R() * 3) | 0), 5 + ((R() * 3) | 0), nmul(c, 0.88)); put(9 + ((R() * 3) | 0), 8 + ((R() * 3) | 0), nmul(c, 0.88));
}
function paintAtlas() {
  atlasPix = new Uint8ClampedArray(AP * AP * 4);
  tile('white', ({ fill }) => fill(0, 0, 16, 16, 0xFFFFFF));
  tile('paint', ({ put, R }) => { for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) put(x, y, gray(0.95 + R() * 0.05)); });
  // 地面、地形
  tile('grass', ({ put, R, noise }) => {
    noise([[0x8FD16A, 50], [0x88CA64, 22], [0x97D872, 16], [0x80C25D, 7], [0xA2DE7C, 5]]);
    for (let n = 0; n < 4; n++) { const x = (R() * 16) | 0, y = (R() * 15) | 0; put(x, y, 0xAEE488); put(x, y + 1, 0x79B957); }
  });
  tile('meadow', ({ put, R, noise }) => {
    noise([[0xC9DB7A, 50], [0xBED06D, 22], [0xD4E48A, 15], [0xB2C863, 8], [0xDDEA98, 5]]);
    const fl = [0xFFF3B0, 0xFFD166, 0xB8A6FF];
    for (let n = 0; n < 3; n++) { const x = 1 + ((R() * 14) | 0), y = 1 + ((R() * 13) | 0); put(x, y, fl[n]); put(x, y + 1, 0x93B356); }
  });
  tile('turfTop', ({ noise }) => noise([[0x86C45E, 50], [0x7DBB57, 22], [0x90CE68, 16], [0x76B451, 7], [0x9AD672, 5]]));
  // 側面整格都是綠的（不露泥土、沒有石子、上緣沒有流蘇）
  tile('turfSide', ({ put, R, pick }) => {
    for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) {
      let c;
      if (y === 0) c = pick([[0xA4DC7A, 3], [0x96D06C, 1]]);
      else if (y === 15) c = 0x5E9A45;
      else if (y === 14) c = 0x6AA64B;
      else c = pick([[0x7DBB57, 52], [0x76B451, 24], [0x86C45E, 16], [0x6CA84C, 8]]);
      put(x, y, c);
    }
    for (let n = 0; n < 5; n++) { const x = (R() * 16) | 0, y = 2 + ((R() * 9) | 0); put(x, y, 0x6AA64B); put(x, y + 1, 0x6AA64B); }
  });
  tile('hedge', ({ putW, fill, R }) => {
    fill(0, 0, 16, 16, 0x58A063);
    for (let n = 0; n < 42; n++) { const x = (R() * 16) | 0, y = (R() * 16) | 0; putW(x, y, 0x6DB877); putW(x + 1, y, 0x66B070); putW(x, y + 1, 0x4C9057); }
    for (let n = 0; n < 9; n++) { const x = (R() * 16) | 0, y = (R() * 16) | 0; putW(x, y, 0x86CF8D); }
  });
  tile('slab', p => paintSlab(p), true);
  tile('slabLine', p => { paintSlab(p); p.fill(0, 0, 16, 2, 0xFFF6DA); }, true);
  tile('zebra', p => { paintSlab(p); p.fill(2, 0, 4, 16, 0xFFF6DA); p.fill(10, 0, 4, 16, 0xFFF6DA); }, true);
  // 人孔蓋（原創圖案，不寫字、不畫徽章）
  tile('manhole', p => {
    paintSlab(p);
    const { put } = p;
    for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) {
      const d = Math.hypot(x - 7.5, y - 7.5);
      if (d <= 6.5 && d >= 5.5) put(x, y, 0x6F6A63);
      else if (d < 5.5) put(x, y, 0x8E877D);
    }
    for (const [qx, qy] of [[5, 5], [9, 5], [5, 9], [9, 9]]) { put(qx, qy, 0x7A746C); put(qx + 1, qy, 0x7A746C); put(qx, qy + 1, 0x7A746C); put(qx + 1, qy + 1, 0x7A746C); }
    put(4, 3, 0xB9B1A6); put(3, 4, 0xB9B1A6);
  }, true);
  tile('curb', ({ put, R }) => {
    for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) {
      const r = y % 4;
      let c = nmul(0xE8E0D2, 0.96 + R() * 0.04);
      if (r === 0) c = 0xF7F1E7; else if (r === 3) c = 0xC9BFAF;
      if (x % 8 === 7) c = 0xCFC5B5;
      put(x, y, c);
    }
  }, true);
  tile('plaza', p => paintPavers(p, 0xF3E5CA, 0xE2CFA8), true);
  tile('paver', p => paintPavers(p, 0xE9DFCF, 0xD2C4AC), true);
  tile('water', ({ fill, R, put }) => {
    fill(0, 0, 16, 16, 0x7CC6E8);
    for (const y of [3, 9, 13]) { const x0 = (R() * 10) | 0, w = 4 + ((R() * 3) | 0); fill(x0, y, w, 1, 0xA9DDF2); }
    for (let n = 0; n < 3; n++) put((R() * 16) | 0, (R() * 16) | 0, 0x6BB8DD);
  }, true);
  tile('soil', ({ put, R }) => {
    for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) put(x, y, R() < 0.2 ? 0x6E5038 : 0x7E5E42);
    for (let n = 0; n < 4; n++) { const x = (R() * 15) | 0, y = (R() * 15) | 0; put(x, y, 0x7CC487); }
  }, true);
  // 建築、木作、石材（「染」的畫成接近白，顏色由頂點色給）
  tile('wallBrick', ({ put, fill, R }) => {
    fill(0, 0, 16, 16, 0xD8CEC2);
    for (let row = 0; row < 4; row++) {
      const y0 = row * 4, off = row % 2 ? 4 : 0;
      for (let b = -1; b < 2; b++) {
        const x0 = b * 8 + off, k = 0.94 + R() * 0.06;
        for (let y = y0; y < y0 + 3; y++) for (let x = x0; x < x0 + 7; x++) put(x, y, warm(y === y0 ? Math.min(1, k + 0.045) : k));
      }
    }
  });
  tile('stone', ({ put, fill, R }) => {
    fill(0, 0, 16, 16, 0xC9B48F);
    for (let row = 0; row < 2; row++) {
      const y0 = row * 8, widths = row % 2 ? [6, 5, 5] : [5, 6, 5];
      let x0 = row % 2 ? 3 : 0;
      for (const w0 of widths) {
        const base = nmul(0xE2CFA8, 0.96 + R() * 0.06);
        for (let y = y0; y < y0 + 7; y++) for (let x = x0; x < x0 + w0 - 1; x++) put(x % 16, y, y === y0 ? nmul(base, 1.05) : base);
        put((x0 + 1 + ((R() * 2) | 0)) % 16, y0 + 3, nmul(base, 0.94)); put((x0 + 2) % 16, y0 + 5, nmul(base, 0.94));
        x0 += w0;
      }
    }
  });
  tile('concrete', ({ put, R }) => {
    for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) { let v = 0.955 + R() * 0.03; if (x === 15 || y === 15) v = 0.86; if (x === 0 || y === 0) v = Math.min(1, v + 0.025); put(x, y, gray(v)); }
    for (const [x, y] of [[2, 2], [13, 2], [2, 13], [13, 13]]) put(x, y, gray(0.84));
  });
  // 直條板加壓條（不畫成橫板錯開接縫）
  tile('plank', ({ put, R }) => {
    for (let b = 0; b < 4; b++) {
      const gx = b * 4 + 1 + ((R() * 2) | 0), gy = (R() * 16) | 0;
      for (let y = 0; y < 16; y++) for (let i = 0; i < 4; i++) {
        let v = i === 0 ? 1 : i === 3 ? 0.72 : 0.9 + (R() - 0.5) * 0.06;
        if (b * 4 + i === gx && (y === gy || y === (gy + 1) % 16)) v = 0.82;
        if ((y === 2 || y === 13) && i === 1) v = 0.6;
        put(b * 4 + i, y, gray(v));
      }
    }
  });
  tile('roof', ({ put, R }) => {
    for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) { let v = 0.93 + R() * 0.04; if (x === 15 || y === 15 || y === 7) v = 0.85; put(x, y, gray(v)); }
  });
  tile('roofEdge', ({ put, R }) => {
    for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) { const r = y % 4; put(x, y, gray(r === 0 ? 1 : r === 3 ? 0.74 : 0.9 + R() * 0.03)); }
  });
  tile('roofTile', ({ put }) => {
    for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) {
      const r = y % 4, off = ((y / 4) | 0) % 2 ? 2 : 0, cx = (x + off) % 4;
      let v = r === 0 ? 1 : r === 3 ? 0.66 : 0.86;
      if (cx === 3) v *= 0.84;
      put(x, y, gray(v));
    }
  });
  tile('metal', ({ put }) => {
    for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) { const r = y % 4; put(x, y, r === 3 ? 0xAFB8C3 : r === 0 ? 0xE3E8EE : 0xCFD6DE); }
  });
  tile('fan', ({ put }) => {
    for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) {
      const d = Math.hypot(x - 7.5, y - 7.5);
      let c = 0xCFD6DE;
      if (d < 6.2) c = (x + y) % 2 === 0 ? 0x8E99A6 : 0xA6B0BC;
      if (d < 1.6) c = 0x6F7A88;
      if (x === 0 || y === 0) c = 0xE3E8EE;
      if (x === 15 || y === 15) c = 0xA4AEB9;
      put(x, y, c);
    }
  }, true);
  tile('crate', ({ put, fill, R }) => {
    for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) put(x, y, nmul(0xC98B4E, 0.96 + R() * 0.05));
    fill(0, 0, 16, 2, 0xA86E3A); fill(0, 14, 16, 2, 0xA86E3A); fill(0, 0, 2, 16, 0xA86E3A); fill(14, 0, 2, 16, 0xA86E3A);
    for (let i = 0; i < 11; i++) { put(2 + i, 13 - i, 0xA86E3A); put(3 + i, 13 - i, 0xB97C44); }
    for (const [x, y] of [[1, 1], [14, 1], [1, 14], [14, 14]]) put(x, y, 0x7A5230);
  }, true);
  const shutter = (p, bottom) => {
    for (let y = 0; y < 16; y++) p.fill(0, y, 16, 1, [0xC2CBD5, 0x9AA7B4, 0x7F8C9A][y % 3]);
    if (bottom) { p.fill(0, 14, 16, 2, 0x5D6D7E); p.fill(7, 11, 2, 2, 0xFFD166); }
  };
  tile('shutterT', p => shutter(p, false), true);
  tile('shutterB', p => shutter(p, true), true);
  // 窗、門、玻璃
  tile('win', p => paintWindow(p, 0xA7D8F0, 0xD8F1FC, 0xFFFFFF, 0xE3DACC), true);
  tile('winLit', p => paintWindow(p, 0xFFE9A8, 0xFFF8DE, 0xFFFFFF, 0xE3DACC), true);
  tile('winOffice', p => paintWindow(p, 0x9DB3CF, 0xCADAEA, 0x6C7A96, 0x58647D), true);
  tile('winArchLit', ({ put, fill }) => {
    fill(0, 0, 16, 16, 0xFFFFFF);
    fill(0, 15, 16, 1, 0xE3DACC); fill(15, 0, 1, 16, 0xE3DACC);
    fill(5, 2, 6, 1, 0xFFE9A8); fill(3, 3, 10, 2, 0xFFE9A8); fill(2, 5, 12, 9, 0xFFE9A8);
    fill(7, 2, 2, 12, 0xFFFFFF); fill(2, 9, 12, 1, 0xFFFFFF);
    put(4, 5, 0xFFF8DE); put(3, 6, 0xFFF8DE); put(5, 4, 0xFFF8DE); put(11, 5, 0xFFF8DE); put(10, 6, 0xFFF8DE);
  }, true);
  tile('shopWinT', ({ put, fill }) => {
    fill(0, 0, 16, 16, 0xFFFFFF);
    fill(1, 2, 14, 14, 0xA7D8F0);
    for (let i = 0; i < 7; i++) { put(12 - i, 3 + i, 0xD8F1FC); put(13 - i, 3 + i, 0xD8F1FC); put(9 - i, 3 + i, 0xD8F1FC); }
  }, true);
  tile('shopWinB_goods', p => paintShopWinB(p, 'goods'), true);
  tile('shopWinB_books', p => paintShopWinB(p, 'books'), true);
  tile('shopWinB_food', p => paintShopWinB(p, 'food'), true);
  // 雙扇木門：上半兩片玻璃，下半凹板＋黃銅把手
  tile('doorT', ({ put, fill }) => {
    fill(0, 0, 16, 16, 0x6E4630);
    fill(1, 1, 6, 15, 0x8A5A3B); fill(9, 1, 6, 15, 0x8A5A3B);
    fill(7, 1, 2, 15, 0x5E3A27);
    for (const gx of [2, 10]) { fill(gx, 3, 4, 9, 0xA7D8F0); put(gx, 3, 0xE2F4FC); }
  }, true);
  tile('doorB', ({ fill }) => {
    fill(0, 0, 16, 16, 0x6E4630);
    fill(1, 0, 6, 14, 0x8A5A3B); fill(9, 0, 6, 14, 0x8A5A3B);
    fill(7, 0, 2, 14, 0x5E3A27);
    for (const gx of [2, 10]) { fill(gx, 3, 4, 8, 0x9E6C48); fill(gx + 1, 4, 3, 7, 0x8A5A3B); fill(gx, 10, 4, 1, 0x73482F); fill(gx + 3, 3, 1, 8, 0x73482F); }
    fill(6, 0, 1, 3, 0xFFD166); fill(9, 0, 1, 3, 0xFFD166);
    fill(0, 14, 16, 2, 0x73482F);
  }, true);
  for (const [nm, fr] of [['Conv', 0x5B5FC7], ['Sup', 0x3A9D5D], ['Off', 0x6C7A96], ['Green', 0x7BC8A4]]) {
    tile('gdoor' + nm + 'T', p => paintGlassDoor(p, true, fr), true);
    tile('gdoor' + nm + 'B', p => paintGlassDoor(p, false, fr), true);
  }
  tile('glassHouse', ({ fill }) => {
    fill(0, 0, 16, 16, 0xCFF5E7);
    fill(0, 0, 16, 1, 0xFFFFFF); fill(0, 15, 16, 1, 0xFFFFFF); fill(0, 0, 1, 16, 0xFFFFFF); fill(15, 0, 1, 16, 0xFFFFFF);
    fill(7, 0, 1, 16, 0xFFFFFF); fill(0, 7, 16, 1, 0xFFFFFF);
    fill(3, 3, 2, 1, 0xFFFFFF);
  }, true);
  // 植物：魚鱗葉（不透明、沒有洞）、橫紋樹幹（不畫直紋與年輪）
  tile('leaf', ({ putW, fill, R }) => {
    fill(0, 0, 16, 16, gray(0.74));
    const shape = ['.ab.', 'abbc', 'bbcd', '.cd.'], val = { a: 1, b: 0.9, c: 0.8, d: 0.68 };
    for (let gy = 0; gy < 4; gy++) for (let gx = 0; gx < 4; gx++) {
      const ox = gx * 4 + (gy % 2 ? 2 : 0), oy = gy * 4, jit = R() < 0.3 ? -0.06 : 0;
      for (let j = 0; j < 4; j++) for (let i = 0; i < 4; i++) { const ch = shape[j][i]; if (ch !== '.') putW(ox + i, oy + j, gray(val[ch] + jit)); }
    }
  });
  tile('trunk', ({ put, R }) => {
    for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) { let v = 0.86 + R() * 0.04; if (x === 0) v = 0.97; if (x === 7) v = 0.72; put(x, y, gray(v)); }
    for (let n = 0; n < 7; n++) { const x = 1 + ((R() * 5) | 0), y = (R() * 16) | 0; put(x, y, gray(0.62)); put(x + 1, y, gray(0.66)); }
  });
  // 14 種磚頭（預先上色）
  for (const c of CATS) tile('brick_' + c.id, p => paintBrickItem(p, hn(c.color)), true);
  // [第 9 版] 朋友磚頭：藍底、中間一條金色帶、上緣金邊（一眼分得出不是一般磚頭）
  tile('brick_friends', p => { paintBrickItem(p, hn(FRIEND.color)); const g0 = hn(FRIEND.stripe); for (let x = 1; x < 15; x++) { p.put(x, 7, g0); p.put(x, 8, nmul(g0, 0.85)); p.put(x, 0, nmix(g0, 0xFFFFFF, 0.3)); } }, true);
  // 主角用（原創：工地帽、反光背心、奶油上衣、卡其褲、深梅灰短髮、磚頭背包）
  const SK = 0xF3CFA9, HR = 0x3A3340;
  tile('skin', ({ fill }) => fill(0, 0, 16, 16, SK), true);
  tile('hair', ({ fill }) => fill(0, 0, 16, 16, HR), true);
  tile('face', ({ fill, put }) => {
    fill(0, 0, 16, 16, SK);
    fill(0, 0, 10, 2, HR); put(6, 1, SK); put(7, 1, SK);
    put(0, 2, HR); put(9, 2, HR); put(0, 3, HR); put(9, 3, HR);
    for (const ex of [2, 6]) { fill(ex, 3, 2, 3, 0x2B2B3A); put(ex, 3, 0xFFFFFF); }
    put(1, 6, 0xF2A27A); put(8, 6, 0xF2A27A);
    fill(4, 7, 2, 1, 0x8A4B3A);
  }, true);
  tile('headSide', ({ fill, put }) => {
    fill(0, 0, 16, 16, SK);
    fill(0, 0, 9, 3, HR); fill(0, 3, 2, 3, HR); fill(7, 3, 2, 4, HR);
    put(4, 4, 0xE3B088); put(4, 5, 0xE3B088); put(5, 4, 0xD9A37C);
  }, true);
  tile('headBack', ({ fill }) => { fill(0, 0, 16, 16, SK); fill(0, 0, 10, 7, HR); fill(0, 6, 1, 1, SK); fill(9, 6, 1, 1, SK); }, true);
  tile('hatTop', ({ put, fill }) => {
    fill(0, 0, 16, 16, 0xFFC94D);
    fill(5, 0, 1, 16, 0xF2B33D);
    put(2, 1, 0xFFE08A); put(3, 1, 0xFFE08A); put(8, 2, 0xFFE08A);
  });
  tile('hatSide', ({ fill }) => { fill(0, 0, 16, 16, 0xFFC94D); fill(0, 0, 16, 1, 0xFFE08A); fill(0, 2, 16, 1, 0xF28C28); fill(0, 3, 16, 1, 0xE8A93A); }, true);
  const OR = 0xF28C28, RF = 0xFFF0B8, SHIRT = 0xFFF6E5, BELT = 0x6E4630;
  tile('vestF', ({ put, fill }) => {
    fill(0, 0, 16, 16, OR);
    fill(3, 0, 2, 2, SHIRT); put(3, 2, 0xD9731F); put(4, 2, 0xD9731F);
    fill(0, 3, 8, 1, RF);
    for (let y = 0; y < 5; y++) { put(1, y, BELT); put(6, y, BELT); }
    fill(0, 6, 8, 1, BELT); fill(3, 6, 2, 1, 0xFFD166);
  }, true);
  tile('vestB', ({ fill }) => { fill(0, 0, 16, 16, OR); fill(0, 3, 16, 1, RF); fill(0, 6, 16, 1, BELT); }, true);
  tile('arm', ({ fill }) => { fill(0, 0, 16, 16, SHIRT); fill(0, 0, 16, 1, 0xFFFFFF); fill(0, 4, 16, 1, 0xE8DCC4); fill(0, 5, 16, 11, SK); }, true);
  tile('leg', ({ fill }) => { fill(0, 0, 16, 16, 0x8C7A55); fill(0, 0, 16, 1, 0x7A6A48); fill(0, 0, 1, 16, 0x98865F); fill(0, 3, 16, 1, 0x9A8862); }, true);
  tile('boot', ({ fill, put }) => { fill(0, 0, 16, 16, 0x5A4632); fill(0, 0, 16, 1, 0x6B5440); put(1, 1, 0xE8DCC4); put(2, 1, 0xE8DCC4); fill(0, 2, 16, 14, 0x3A2E25); }, true);
  tile('pack', ({ put, fill }) => {
    fill(0, 0, 16, 16, 0xFFE2B8);
    fill(0, 0, 16, 1, 0xB5561A);
    const cols = [0xE07B39, 0xD46E2E, 0xE88A4A];
    let n = 0;
    for (const [y0, off] of [[1, 0], [4, 2], [7, 0]]) {
      for (let x0 = -off; x0 < 16; x0 += 4) {
        const c = cols[n++ % 3];
        for (let y = y0; y < y0 + 2; y++) for (let x = x0; x < x0 + 3; x++) put(x, y, y === y0 ? nmul(c, 1.07) : c);
      }
    }
  }, true);
  tile('packTop', ({ fill }) => { fill(0, 0, 16, 16, 0xB5561A); fill(1, 1, 5, 2, 0x8A4A1E); }, true);
}
function makeAtlasTexture() {
  atlasCanvas = document.createElement('canvas');
  atlasCanvas.width = atlasCanvas.height = AP;
  atlasCanvas.getContext('2d').putImageData(new ImageData(atlasPix, AP, AP), 0, 0);
  const t = new THREE.CanvasTexture(atlasCanvas);
  t.encoding = THREE.sRGBEncoding;
  t.magFilter = THREE.NearestFilter;
  t.minFilter = THREE.NearestMipmapLinearFilter;
  t.generateMipmaps = true;
  t.anisotropy = Math.min(2, renderer.capabilities.getMaxAnisotropy());
  return t;
}
function atlasTileData(name) {
  const id = TL[name];
  if (id == null || !atlasCanvas) return null;
  const ox = (id % AN) * CS + GU, oy = ((id / AN) | 0) * CS + GU;
  const d = atlasCanvas.getContext('2d').getImageData(ox, oy, TS, TS).data;
  return { w: TS, h: TS, data: Array.from(d) };
}

function makeMaterials() {
  paintAtlas();
  ATLAS = makeAtlasTexture();
  const atlas = new THREE.MeshLambertMaterial({ map: ATLAS, vertexColors: true });
  // 第一人稱的右手：另外一輪畫在最上面（layer 1，畫之前清深度），自己的方塊照深度排好
  const hand = atlas.clone();
  const ghost = new THREE.MeshLambertMaterial({ map: ATLAS, vertexColors: true, transparent: true, opacity: GHOST_OP, depthWrite: false, side: THREE.FrontSide });
  ghost.color.setScalar(GHOST_TINT);
  return {
    atlas,
    hand,
    glow: new THREE.MeshBasicMaterial({ map: ATLAS, vertexColors: true }),
    ghost,
    // 遮擋淡化前先畫一次深度（不畫顏色），半透明只剩最前面一層；往後推一點點，淡化那一層用 LessEqual 一定過
    ghostDepth: new THREE.MeshBasicMaterial({ colorWrite: false, depthWrite: true, transparent: true, polygonOffset: true, polygonOffsetFactor: 1, polygonOffsetUnits: 1 }),
    glass: new THREE.MeshLambertMaterial({ map: ATLAS, vertexColors: true, transparent: true, opacity: 0.55, depthWrite: false }),
    cloud: new THREE.MeshLambertMaterial({ map: ATLAS, vertexColors: true, emissive: 0x3A4652, fog: false }),
    markerFrame: new THREE.MeshBasicMaterial({ map: ATLAS, vertexColors: true, transparent: true, opacity: 0.85, depthWrite: false }),
    markerFill: new THREE.MeshBasicMaterial({ color: 0xFFFFFF, transparent: true, opacity: 0.3, depthWrite: false }),
    blob: new THREE.MeshBasicMaterial({ color: 0x000000, transparent: true, opacity: 0.18, depthWrite: false }),
    lamp: new THREE.MeshBasicMaterial({ color: 0xFFFFFF }),
    trail: new THREE.MeshBasicMaterial({ color: 0xFFFFFF }),
    dust: new THREE.MeshBasicMaterial({ color: 0xFFFFFF }),
  };
}
// 頂點色是線性空間；MeshBasic／Lambert 的 color 也直接給線性值，畫出來才是色票上的顏色
function setLinColor(color, hex) { const c = lin(hex); color.setRGB(c[0], c[1], c[2]); return color; }

// =====================================================================
// 幾何：方塊 6 面（+x −x +y −y +z −z），每面 o 原點、u 往右、v 往上（u×v＝法線）
// =====================================================================
const FACES = [
  { n: [1, 0, 0], o: [1, 0, 1], u: [0, 0, -1], v: [0, 1, 0] },
  { n: [-1, 0, 0], o: [0, 0, 0], u: [0, 0, 1], v: [0, 1, 0] },
  { n: [0, 1, 0], o: [0, 1, 1], u: [1, 0, 0], v: [0, 0, -1] },
  { n: [0, -1, 0], o: [0, 0, 0], u: [1, 0, 0], v: [0, 0, 1] },
  { n: [0, 0, 1], o: [0, 0, 1], u: [1, 0, 0], v: [0, 1, 0] },
  { n: [0, 0, -1], o: [1, 0, 0], u: [-1, 0, 0], v: [0, 1, 0] },
];
function tuv(t, s, u, rot) {
  if (rot === 1) { const s0 = s; s = u; u = 1 - s0; }
  else if (rot === 2) { s = 1 - s; u = 1 - u; }
  else if (rot === 3) { const s0 = s; s = 1 - u; u = s0; }
  const tx = t % AN, ty = (t / AN) | 0, e = 0.01;
  const px = tx * CS + GU + e + s * (TS - 2 * e), py = ty * CS + GU + e + (1 - u) * (TS - 2 * e);
  return [px / AP, 1 - py / AP];
}
class Geo {
  constructor() { this.p = []; this.n = []; this.uv = []; this.c = []; this.i = []; this.vn = 0; }
  quad(P, n, UV, C, flip) {
    const b = this.vn;
    for (let q = 0; q < 4; q++) { this.p.push(P[q][0], P[q][1], P[q][2]); this.n.push(n[0], n[1], n[2]); this.uv.push(UV[q][0], UV[q][1]); this.c.push(C[q][0], C[q][1], C[q][2]); }
    if (flip) this.i.push(b + 1, b + 2, b + 3, b + 1, b + 3, b); else this.i.push(b, b + 1, b + 2, b, b + 2, b + 3);
    this.vn += 4;
  }
  build() {
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.Float32BufferAttribute(this.p, 3));
    g.setAttribute('normal', new THREE.Float32BufferAttribute(this.n, 3));
    g.setAttribute('uv', new THREE.Float32BufferAttribute(this.uv, 2));
    g.setAttribute('color', new THREE.Float32BufferAttribute(this.c, 3));
    g.setIndex(this.vn > 65000 ? new THREE.Uint32BufferAttribute(this.i, 1) : new THREE.Uint16BufferAttribute(this.i, 1));
    g.computeBoundingSphere();
    g.computeBoundingBox();
    return g;
  }
}
// 方塊資料：整數格，每格 [x, y, z, { t: 6 面貼圖, c: 6 面顏色(線性), rot }]
class Vox {
  constructor() { this.m = new Map(); }
  k(x, y, z) { return ((x + 512) * 1024 + (y + 512)) * 1024 + (z + 512); }
  set(x, y, z, b) { const e = [x, y, z, b]; this.m.set(this.k(x, y, z), e); return e; }
  get(x, y, z) { const e = this.m.get(this.k(x, y, z)); return e ? e[3] : null; }
  entry(x, y, z) { return this.m.get(this.k(x, y, z)) || null; }
  del(x, y, z) { this.m.delete(this.k(x, y, z)); }
}
const blk = (t, c, rot) => ({ t, c: Array.isArray(c[0]) ? c : t.map(id => (NOTINT.has(id) ? WHITE : c)), rot: rot | 0 });
const all6 = id => [id, id, id, id, id, id];
const AO_LEVEL = [0.5, 0.68, 0.85, 1];
const ZERO3 = [0, 0, 0];
// 一塊方塊：旁邊是實心方塊的面不畫；頂點 AO（角落、牆腳變暗），照 AO 翻轉對角線
function meshBlock(vox, geo, e, off, noAO) {
  const x = e[0], y = e[1], z = e[2], b = e[3], ox = off[0], oy = off[1], oz = off[2];
  for (let f = 0; f < 6; f++) {
    const F = FACES[f], n = F.n;
    const ax = x + n[0], ay = y + n[1], az = z + n[2];
    if (vox.get(ax, ay, az)) continue;
    const t = b.t[f];
    if (t == null || t < 0) continue;
    const P = [], C = [], UV = [], ao = [];
    for (let q = 0; q < 4; q++) {
      const su = q === 1 || q === 2 ? 1 : 0, sv = q >= 2 ? 1 : 0;
      let a = 3;
      if (!noAO) {
        const du = su ? 1 : -1, dv = sv ? 1 : -1;
        const ux = F.u[0] * du, uy = F.u[1] * du, uz = F.u[2] * du, vx = F.v[0] * dv, vy = F.v[1] * dv, vz = F.v[2] * dv;
        const s1 = vox.get(ax + ux, ay + uy, az + uz) ? 1 : 0, s2 = vox.get(ax + vx, ay + vy, az + vz) ? 1 : 0;
        const cr = vox.get(ax + ux + vx, ay + uy + vy, az + uz + vz) ? 1 : 0;
        a = s1 && s2 ? 0 : 3 - s1 - s2 - cr;
      }
      ao.push(a);
      P.push([x + ox + F.o[0] + F.u[0] * su + F.v[0] * sv, y + oy + F.o[1] + F.u[1] * su + F.v[1] * sv, z + oz + F.o[2] + F.u[2] * su + F.v[2] * sv]);
      C.push(scl(b.c[f], AO_LEVEL[a]));
      UV.push(tuv(t, su, sv, f === 2 ? b.rot : 0));
    }
    geo.quad(P, n, UV, C, ao[1] + ao[3] > ao[0] + ao[2]);
  }
}
// 零件（不是整塊的東西）：x、z 是中心、y 是底；密度模式一公尺＝一整格貼圖（跟方塊同樣的像素大小），fit 模式整格撐滿
const _m4 = { m: null }, _v3 = { v: null };
function box(geo, o) {
  const tiles = o.tiles || all6(o.tile == null ? TL.paint : o.tile);
  const rot = !!(o.rx || o.ry || o.rz);
  if (rot) {
    if (!_m4.m) { _m4.m = new THREE.Matrix4(); _v3.v = new THREE.Vector3(); _m4.e = new THREE.Euler(); }
    _m4.m.makeRotationFromEuler(_m4.e.set(o.rx || 0, o.ry || 0, o.rz || 0, 'YXZ'));
  }
  const den = (o.mode || 'den') === 'den';
  const cols = o.cs || null;
  for (let f = 0; f < 6; f++) {
    if (o.skip && o.skip.indexOf(f) >= 0) continue;
    const t = tiles[f];
    if (t == null || t < 0) continue;
    const F = FACES[f];
    const O = [-o.w / 2 + F.o[0] * o.w, F.o[1] * o.h, -o.d / 2 + F.o[2] * o.d];
    const U = [F.u[0] * o.w, F.u[1] * o.h, F.u[2] * o.d], V = [F.v[0] * o.w, F.v[1] * o.h, F.v[2] * o.d];
    const fw = Math.hypot(U[0], U[1], U[2]), fh = Math.hypot(V[0], V[1], V[2]);
    const nu = den ? Math.max(1, Math.ceil(fw - 1e-4)) : 1, nv = den ? Math.max(1, Math.ceil(fh - 1e-4)) : 1;
    let nrm = F.n;
    if (rot) { _v3.v.set(F.n[0], F.n[1], F.n[2]).applyMatrix4(_m4.m); nrm = [_v3.v.x, _v3.v.y, _v3.v.z]; }
    const col = cols ? cols[f] : (o.c || WHITE);
    for (let a = 0; a < nu; a++) for (let b = 0; b < nv; b++) {
      const u0 = den ? a / fw : 0, u1 = den ? Math.min(a + 1, fw) / fw : 1;
      const v0 = den ? b / fh : 0, v1 = den ? Math.min(b + 1, fh) / fh : 1;
      const sLen = den ? (u1 - u0) * fw : 1, tLen = den ? (v1 - v0) * fh : 1;
      const P = [], UV = [], C = [];
      for (let q = 0; q < 4; q++) {
        const su = q === 1 || q === 2 ? 1 : 0, sv = q >= 2 ? 1 : 0;
        const uf = su ? u1 : u0, vf = sv ? v1 : v0;
        let px = O[0] + U[0] * uf + V[0] * vf, py = O[1] + U[1] * uf + V[1] * vf, pz = O[2] + U[2] * uf + V[2] * vf;
        if (rot) { _v3.v.set(px, py, pz).applyMatrix4(_m4.m); px = _v3.v.x; py = _v3.v.y; pz = _v3.v.z; }
        P.push([px + o.x, py + o.y, pz + o.z]);
        UV.push(den ? tuv(t, su * sLen, 1 - tLen + sv * tLen, 0) : tuv(t, su, sv, 0));
        C.push(col);
      }
      geo.quad(P, nrm, UV, C, false);
    }
  }
}
function geoMesh(geo, mat, kind) { const m = new THREE.Mesh(geo.build(), mat); return tagMesh(m, kind); }

// =====================================================================
// 招牌：每塊一張 CanvasTexture（同樣文字＋底色＋大小共用），像素風框，字用 Noto Sans TC 清楚畫上去
// =====================================================================
const signCache = new Map();
function drawSign(s) {
  const { cv, text, bg, vertical } = s, Wd = cv.width, H = cv.height, g = cv.getContext('2d');
  const u = Math.max(1, Math.round(Math.min(Wd, H) / 14));
  g.fillStyle = ncss(nmul(bg, 0.62)); g.fillRect(0, 0, Wd, H);
  g.fillStyle = ncss(bg); g.fillRect(u, u, Wd - 2 * u, H - 2 * u);
  g.fillStyle = ncss(nmix(bg, 0xFFFFFF, 0.32)); g.fillRect(u, u, Wd - 2 * u, u); g.fillRect(u, u, u, H - 2 * u);
  g.fillStyle = ncss(nmul(bg, 0.84)); g.fillRect(u, H - 2 * u, Wd - 2 * u, u); g.fillRect(Wd - 2 * u, u, u, H - 2 * u);
  g.fillStyle = ncss(nmix(bg, 0xFFFFFF, 0.6));
  for (const [x, y] of [[2 * u, 2 * u], [Wd - 3 * u, 2 * u], [2 * u, H - 3 * u], [Wd - 3 * u, H - 3 * u]]) g.fillRect(x, y, u, u);
  g.textAlign = 'center'; g.textBaseline = 'middle'; g.lineJoin = 'round';
  const sh = Math.max(2, Math.round(u * 0.45));
  const one = (ch, x, y, fs) => {
    g.lineWidth = Math.max(2, fs * (vertical ? 0.13 : 0.06)); g.strokeStyle = ncss(nmul(bg, 0.45)); g.strokeText(ch, x, y);
    g.fillStyle = ncss(nmul(bg, 0.5)); g.fillText(ch, x + sh, y + sh);
    g.fillStyle = '#FFFFFF'; g.fillText(ch, x, y);
  };
  if (vertical) {
    const chars = [...text], fs = Math.max(10, Math.floor(Math.min(Wd - 5 * u, (H - 5 * u) / chars.length)));
    g.font = '700 ' + fs + 'px ' + FONT_STACK;
    chars.forEach((ch, k) => one(ch, Wd / 2, H / 2 + (k - (chars.length - 1) / 2) * fs * 1.02, fs));
  } else {
    let fs = Math.round(H * 0.56);
    g.font = '700 ' + fs + 'px ' + FONT_STACK;
    while (g.measureText(text).width > Wd - 7 * u && fs > 12) { fs -= 2; g.font = '700 ' + fs + 'px ' + FONT_STACK; }
    one(text, Wd / 2, H / 2 + fs * 0.04, fs);
  }
  s.tex.needsUpdate = true;
}
function signEntry(text, bg, w, h, vertical) {
  const key = text + '|' + bg + '|' + (vertical ? 'v' : 'h') + '|' + w + 'x' + h;
  let s = signCache.get(key);
  if (!s) {
    const cv = document.createElement('canvas');
    if (vertical) { cv.width = 128; cv.height = Math.round(128 * h / w); } else { cv.height = 128; cv.width = Math.round(128 * w / h); }
    const tex = new THREE.CanvasTexture(cv);
    tex.encoding = THREE.sRGBEncoding;
    tex.anisotropy = Math.min(8, renderer.capabilities.getMaxAnisotropy());
    s = { key, cv, text, bg, vertical, tex, refs: 0 };
    s.mat = new THREE.MeshBasicMaterial({ map: tex, polygonOffset: true, polygonOffsetFactor: -1, polygonOffsetUnits: -2 });
    drawSign(s);
    signCache.set(key, s);
  }
  s.refs++;
  return s;
}
function releaseSign(s) {
  if (!s || --s.refs > 0) return;
  signCache.delete(s.key);
  s.tex.dispose(); s.mat.dispose();
}
function redrawSigns() { for (const s of signCache.values()) drawSign(s); }
// 招牌平面：本地中心 (x,y,z)，朝 +z（ry 轉向）；both = 兩面都貼（直立招牌，左右兩個方向都看得到）
function signGeometry(w, h, both, gap) {
  const g = new Geo(), x0 = -w / 2, x1 = w / 2, y0 = -h / 2, y1 = h / 2, UVs = [[0, 0], [1, 0], [1, 1], [0, 1]], C4 = [WHITE, WHITE, WHITE, WHITE];
  g.quad([[x0, y0, 0], [x1, y0, 0], [x1, y1, 0], [x0, y1, 0]], [0, 0, 1], UVs, C4, false);
  if (both) g.quad([[x1, y0, -gap], [x0, y0, -gap], [x0, y1, -gap], [x1, y1, -gap]], [0, 0, -1], UVs, C4, false);
  return g.build();
}
function makeSign(text, bg, w, h, opt) {
  opt = opt || {};
  const tw = opt.texW || w, th = opt.texH || h;
  const s = signEntry(text, hn(bg), tw, th, !!opt.vertical);
  const m = new THREE.Mesh(signGeometry(w, h, !!opt.both, opt.gap || 0), s.mat);
  m.userData.sign = s;
  m.userData.signText = text;
  m.userData.signRole = opt.role || 'front';
  m.userData.signW = w; m.userData.signH = h; m.userData.texW = tw; m.userData.texH = th;
  return tagMesh(m, 'sign');
}
function setSignText(m, text) {
  const old = m.userData.sign;
  const s = signEntry(text, old.bg, m.userData.texW || m.userData.signW, m.userData.texH || m.userData.signH, old.vertical);
  m.material = s.mat;
  m.userData.sign = s;
  m.userData.signText = text;
  releaseSign(old);
}

// =====================================================================
// 地形：地面一層方塊（y = −1，頂面 y = 0），外圍整塊是草的方塊山丘、樹、樹籬。
// 切成 16 個 24 m 的區塊（邊界剛好在地格邊上），鋪路、圈地只重建一塊；看不到的區塊被剔除。
// =====================================================================
const CH = 24, CH0 = -48, NCH = 4, EXT = 48;
const TERR = { vox: null, chunkStatic: [], chunkParts: [], mounds: [], treeDecals: [] };
const chunkOf = (x, z) => Math.floor((z - CH0) / CH) * NCH + Math.floor((x - CH0) / CH);
const cellChunk = i => { const [x, z] = cellCenter(i % G, (i / G) | 0); return chunkOf(x, z); };
const hillN1 = vnoise(11, 13), hillN2 = vnoise(23, 5);
function hillH(x, z) {
  const d = Math.max(Math.abs(x + 0.5), Math.abs(z + 0.5)) - 24;
  if (d < 3) return 0;
  const ramp = Math.pow(clamp((d - 2.5) / 12, 0, 1), 0.85);
  return Math.max(0, Math.floor(ramp * (3 + 7 * hillN1(x, z)) + hillN2(x, z) * 1.6 - 0.3));
}
const turfTint = L => lin(nmix(0xFFFFFF, 0xFFF3C8, Math.min(1, L * 0.09)), km(L % 2 ? 0.93 : 1));
const LEAF_COLS = [0x6CC070, 0x5CB868, 0x4FA35B, 0x7ACB6A, 0x62B862];
const LEAF_WARM = [0xF0B43C, 0xF29A3A, 0xE8C547];
// 樹：細樹幹（零件）＋圓圓的方塊樹冠（整塊方塊，算 AO）
function addTree(x, y0, z, R, opt) {
  opt = opt || {};
  const trunkH = opt.trunk || 2 + ((R() * 2) | 0);
  const big = opt.big != null ? opt.big : R() < 0.35;
  const leafHex = opt.color || (R() < 0.16 ? LEAF_WARM[(R() * 3) | 0] : LEAF_COLS[(R() * LEAF_COLS.length) | 0]);
  TERR.chunkParts[chunkOf(x + 0.5, z + 0.5)].push({ x: x + 0.5, y: y0, z: z + 0.5, w: 0.5, h: trunkH + 0.5, d: 0.5, tile: TL.trunk, c: lin(0x9A6440), skip: [3] });
  const base = y0 + trunkH, vox = TERR.vox;
  const layers = big ? [[1, 1], [2, 2], [2, 2], [1, 0], [0, 0]] : [[1, 1], [1, 0], [1, 1], [0, 0]];
  layers.forEach(([rad, cut], L) => {
    for (let dx = -rad; dx <= rad; dx++) for (let dz = -rad; dz <= rad; dz++) {
      if (cut && Math.abs(dx) === rad && Math.abs(dz) === rad) continue;
      if (rad === 2 && cut === 2 && Math.abs(dx) + Math.abs(dz) > 3) continue;
      vox.set(x + dx, base + L, z + dz, blk(all6(TL.leaf), lin(leafHex, km(0.93 + R() * 0.12))));
    }
  });
  TERR.treeDecals.push([x + 0.5, z + 0.5, big ? 4.6 : 3.2, big ? 4.6 : 3.2]);
}
// 灌木叢：1 m 高的方塊葉子（1×1、2×1 或 2×2），上面點幾朵小花；不擋視線、不碰撞（主角走不進邊界格）
function addBush(x, z, R) {
  const w = R() < 0.6 ? 2 : 1, d = R() < 0.5 ? 2 : 1, hex = LEAF_COLS[(R() * LEAF_COLS.length) | 0], vox = TERR.vox;
  for (let dx = 0; dx < w; dx++) for (let dz = 0; dz < d; dz++) if (!vox.get(x + dx, 0, z + dz)) vox.set(x + dx, 0, z + dz, blk(all6(TL.leaf), lin(hex, km(0.93 + R() * 0.12))));
  const FL = [0xFFF3B0, 0xFFD166, 0xB8A6FF, 0xFFB38A];
  for (let n = 0; n < 2; n++) TERR.chunkParts[chunkOf(x + 0.5, z + 0.5)].push({ x: x + 0.25 + R() * (w - 0.5), y: 1, z: z + 0.25 + R() * (d - 0.5), w: 0.1875, h: 0.1875 + n * 0.012, d: 0.1875, tile: TL.paint, c: lin(FL[(R() * FL.length) | 0]), skip: [3] });
  TERR.treeDecals.push([x + w / 2, z + d / 2, w + 1.2, d + 1.2]);
}
// 野地小土丘：每格 50%，中間 2×2 塊裡挑 1×1、1×2 或 2×2（高 0.25，不碰撞，走上去腳底跟著抬高）
function buildMounds() {
  TERR.mounds = [];
  for (let i = 0; i < G * G; i++) {
    TERR.mounds.push(null);
    if (START_LAND[i] !== 'W') continue;
    const R = rng(3000 + i);
    if (R() >= 0.5) continue;
    const c = i % G, r = (i / G) | 0, x0 = (c - 6) * CELL, z0 = (r - 6) * CELL, q = R();
    let w = 1, d = 1;
    if (q < 0.25) { w = 2; d = 2; } else if (q < 0.625) { if (R() < 0.5) w = 2; else d = 2; }
    const lx = 1 + (w === 2 ? 0 : (R() < 0.5 ? 0 : 1)), lz = 1 + (d === 2 ? 0 : (R() < 0.5 ? 0 : 1));
    TERR.mounds[i] = { i, x0: x0 + lx, z0: z0 + lz, x1: x0 + lx + w, z1: z0 + lz + d, h: 0.25 };
  }
}
function buildTerrainStatic() {
  const vox = new Vox();
  TERR.vox = vox;
  TERR.chunkStatic = []; TERR.chunkParts = []; TERR.treeDecals = [];
  for (let k = 0; k < NCH * NCH; k++) { TERR.chunkStatic.push([]); TERR.chunkParts.push([]); }
  for (let x = -EXT; x < EXT; x++) for (let z = -EXT; z < EXT; z++) {
    const inside = x >= -24 && x < 24 && z >= -24 && z < 24;
    if (inside) { vox.set(x, -1, z, groundBlock(x, z)); continue; }
    const h = hillH(x, z), jit = 0.965 + hash2(x, z, 7) * 0.07;
    vox.set(x, -1, z, blk([TL.turfSide, TL.turfSide, h ? TL.turfSide : TL.turfTop, -1, TL.turfSide, TL.turfSide], lin(0xFFFFFF, km(jit))));
    for (let y = 0; y < h; y++) vox.set(x, y, z, blk([TL.turfSide, TL.turfSide, TL.turfTop, TL.turfSide, TL.turfSide, TL.turfSide], scl(turfTint(y + 1), km(jit))));
  }
  // 邊界格：最內側一排矮樹籬（0.5 m），外面是低矮的灌木叢（1 m，開小花）；
  // 高的樹都種在小鎮外 ≥ 4.5 m（樹冠離邊 ≥ 2.5 m），鏡頭又不會出到 ±CAM_BOX 外，邊界的植物不會擋到主角
  const hedge = (x, z, w, d) => TERR.chunkParts[chunkOf(x, z)].push({ x, y: 0, z, w, h: 0.5, d, tile: TL.hedge, skip: [3] });
  for (const z of [-20.5, 20.5]) { hedge(-10.5, z, 21, 1); hedge(10.5, z, 21, 1); }
  for (const x of [-20.5, 20.5]) { hedge(x, -10, 1, 20); hedge(x, 10, 1, 20); }
  for (let i = 0; i < G * G; i++) {
    if (START_LAND[i] !== 'B') continue;
    const R = rng(500 + i), c = i % G, r = (i / G) | 0, n = 1 + (R() < 0.5 ? 1 : 0);
    for (let k = 0; k < n; k++) {
      const x0 = (c - 6) * CELL, z0 = (r - 6) * CELL;
      let x = x0 + ((R() * 3) | 0), z = z0 + ((R() * 3) | 0);
      if (c === 0) x = Math.min(x, -23); if (c === 11) x = Math.max(x, 22);
      if (r === 0) z = Math.min(z, -23); if (r === 11) z = Math.max(z, 22);
      addBush(x, z, R);
    }
  }
  {
    const R = rng(77);
    for (let n = 0; n < 900; n++) {
      const x = -EXT + 2 + ((R() * (EXT * 2 - 4)) | 0), z = -EXT + 2 + ((R() * (EXT * 2 - 4)) | 0);
      const d = Math.max(Math.abs(x + 0.5), Math.abs(z + 0.5)) - 24;
      if (d < 4.5 || R() > 0.11) continue;
      const h = hillH(x, z);
      let ok = true;
      for (let dx = -2; dx <= 2 && ok; dx++) for (let dz = -2; dz <= 2; dz++) if (vox.get(x + dx, h + 3, z + dz) || vox.get(x + dx, h + 2, z + dz)) { ok = false; break; }
      if (ok && hillH(x + 1, z) >= h && hillH(x - 1, z) >= h - 1) addTree(x, h, z, R);
    }
  }
  for (const e of vox.m.values()) {
    const [x, y, z] = e;
    if (y === -1 && x >= -24 && x < 24 && z >= -24 && z < 24) continue;
    TERR.chunkStatic[chunkOf(x, z)].push(e);
  }
  // 廣場：花台、長椅（零件，放進各自的區塊）
  const plazaParts = [];
  for (const [x, z] of [[-3.25, -3.25], [3.25, -3.25], [-3.25, 3.25], [3.25, 3.25]]) {
    plazaParts.push({ x, y: 0, z, w: 1, h: 0.5, d: 1, tiles: [TL.stone, TL.stone, TL.soil, -1, TL.stone, TL.stone] });
    plazaParts.push({ x, y: 0.5, z, w: 0.625, h: 0.5, d: 0.625, tile: TL.leaf, c: lin(0x5CB868) });
    plazaParts.push({ x: x - 0.25, y: 0.75, z: z + 0.3, w: 0.1875, h: 0.1875, d: 0.1875, tile: TL.paint, c: lin(0xFFD166) });
    plazaParts.push({ x: x + 0.3, y: 0.8, z: z - 0.2, w: 0.1875, h: 0.1875, d: 0.1875, tile: TL.paint, c: lin(0xFFF3B0) });
  }
  for (const [x, z] of [[-3.375, -1.75], [3.375, -1.75], [-3.375, 1.75], [3.375, 1.75]]) {
    const out = Math.sign(x);
    plazaParts.push({ x, y: 0.375, z, w: 0.5, h: 0.125, d: 1.5, tile: TL.plank, c: lin(0xB07A4F) });
    plazaParts.push({ x: x + out * 0.1875, y: 0.5, z, w: 0.125, h: 0.375, d: 1.5, tile: TL.plank, c: lin(0xB07A4F) });
    for (const s of [-0.5, 0.5]) plazaParts.push({ x, y: 0, z: z + s, w: 0.125, h: 0.375, d: 0.125, tile: TL.paint, c: lin(0x6C7A96), skip: [3] });
  }
  for (const o of plazaParts) TERR.chunkParts[chunkOf(o.x, o.z)].push(o);
  buildMounds();
}
// 這格地面是什麼
function groundKind(i) {
  const ch = state.land[i];
  if (ch === 'B') return 'B';
  if (ch === 'W' || claimPending.has(i)) return 'W';
  if (state.roads.includes(i) && !roadsAnimating.has(i)) return 'road';
  if (PLAZA_SET.has(i)) return 'plaza';
  if (LANDMARK_CELLS.has(i) || state.shops.some(s => shopCells(s).includes(i))) return 'paver';
  return 'lot';
}
const isRoadCell = j => state.roads.includes(j) && !roadsAnimating.has(j);
function groundBlock(x, z) {
  const c = Math.floor(x / CELL + 6), r = Math.floor(z / CELL + 6), i = r * G + c;
  const lx = x - (c - 6) * CELL, lz = z - (r - 6) * CELL;
  const jit = km(0.965 + hash2(x, z, 7) * 0.07);
  const kind = groundKind(i);
  let top = TL.grass, tint = lin(0xFFFFFF, jit), rot = 0;
  if (kind === 'B') tint = lin(0xD2E6B8, jit);
  else if (kind === 'W') top = TL.meadow;
  else if (kind === 'plaza') top = TL.plaza;
  else if (kind === 'paver') top = TL.paver;
  else if (kind === 'lot') tint = lin(0xFFFFFF, jit * km((c + r) % 2 ? 0.94 : 1));
  else if (kind === 'road') {
    top = TL.slab;
    const W_ = isRoadCell(i - 1) && c > 0, E_ = isRoadCell(i + 1) && c < G - 1, N_ = isRoadCell(i - G), S_ = isRoadCell(i + G);
    const ew = E_ || W_, ns = N_ || S_;
    const zebraNS = i === 53 && (lx === 1 || lx === 2), zebraEW = i === 64 && (lz === 1 || lz === 2);
    if (zebraNS) { top = TL.zebra; rot = 0; }
    else if (zebraEW) { top = TL.zebra; rot = 1; }
    else {
      const onEW = ew && (lz === 1 || lz === 2) && ((E_ && W_) || (E_ ? lx >= 2 : lx <= 1)) && (((x % 2) + 2) % 2 === 0);
      const onNS = ns && (lx === 1 || lx === 2) && ((N_ && S_) || (S_ ? lz >= 2 : lz <= 1)) && (((z % 2) + 2) % 2 === 0);
      if (onEW) { top = TL.slabLine; rot = lz === 1 ? 2 : 0; }
      else if (onNS) { top = TL.slabLine; rot = lx === 1 ? 3 : 1; }
      else if (lx === 3 && lz === 0 && rng(4000 + i)() < 0.5) top = TL.manhole;
    }
  }
  return blk([TL.turfSide, TL.turfSide, top, -1, TL.turfSide, TL.turfSide], tint, rot);
}
// [12/6] 隨機擺的草叢、小花：兩個側面剛好差不到 3 mm（或貼著土丘的側面）會閃 → 挪 7 mm 再檢查
function nudgeParts(list, mound) {
  const faces = o => [o.x - o.w / 2, o.x + o.w / 2, o.z - o.d / 2, o.z + o.d / 2];
  for (let a = 0; a < list.length; a++) for (let guard = 0; guard < 6; guard++) {
    const fa = faces(list[a]), others = list.slice(0, a).map(faces);
    if (mound) others.push([mound.x0, mound.x1, mound.z0, mound.z1]);
    let ax = null;
    for (const fb of others) for (const k of [0, 1]) for (const q of [0, 1]) { if (Math.abs(fa[k] - fb[q]) < 0.003) ax = 'x'; if (Math.abs(fa[k + 2] - fb[q + 2]) < 0.003) ax = 'z'; }
    if (!ax) break;
    list[a][ax] += 0.007;
  }
}
// 會隨進度變的零件：路緣、野地的草叢小花與土丘
function cellParts(i, out, opt) {
  opt = opt || {};
  const c = i % G, r = (i / G) | 0, [cx, cz] = cellCenter(c, r), x0 = (c - 6) * CELL, z0 = (r - 6) * CELL;
  const kind = opt.force || groundKind(i);
  if (kind === 'road') {
    const open = j => j >= 0 && j < G * G && (isRoadCell(j) || PLAZA_SET.has(j));
    const CURB = WHITE;
    const cN = !open(r > 0 ? i - G : -1), cS = !open(r < G - 1 ? i + G : -1);
    if (cN) out.push({ x: cx, y: 0, z: cz - 1.875, w: 4, h: 0.125, d: 0.25, tile: TL.curb, c: CURB, skip: [3] });
    if (cS) out.push({ x: cx, y: 0, z: cz + 1.875, w: 4, h: 0.125, d: 0.25, tile: TL.curb, c: CURB, skip: [3] });
    // [12/6] 左右兩邊的路緣在轉角讓給上下那兩條（不然轉角那一小塊兩條疊在一起，貼圖方向不同會閃）
    const za = cz - 2 + (cN ? 0.25 : 0), zb = cz + 2 - (cS ? 0.25 : 0);
    if (!open(c > 0 ? i - 1 : -1)) out.push({ x: cx - 1.875, y: 0, z: (za + zb) / 2, w: 0.25, h: 0.125, d: zb - za, tile: TL.curb, c: CURB, skip: [3] });
    if (!open(c < G - 1 ? i + 1 : -1)) out.push({ x: cx + 1.875, y: 0, z: (za + zb) / 2, w: 0.25, h: 0.125, d: zb - za, tile: TL.curb, c: CURB, skip: [3] });
  } else if (kind === 'W' && (opt.force || !claimPending.has(i))) {
    const start = out.length;
    const GR = [0xA9C45C, 0x97B84E, 0xB7D06A], FL = [0xFFF3B0, 0xFFD166, 0xB8A6FF], R = rng(1000 + i);
    for (let n = 0; n < 4; n++) {
      const x = x0 + 0.4 + R() * 3.2, z = z0 + 0.4 + R() * 3.2;
      for (let m = 0; m < 2; m++) {
        const s = 0.1875 + ((R() * 2) | 0) * 0.0625, h = 0.1875 + ((R() * 4) | 0) * 0.0625 + (n * 2 + m + 1) * 0.004;   // 每叢高度差幾 mm：疊在一起時頂面不同平面
        out.push({ x: x + (R() - 0.5) * 0.4, y: 0, z: z + (R() - 0.5) * 0.4, w: s, h, d: s, tile: TL.paint, c: lin(GR[(R() * 3) | 0]), skip: [3] });
      }
    }
    for (let n = 0; n < 2; n++) {
      const x = x0 + 0.5 + R() * 3, z = z0 + 0.5 + R() * 3;
      out.push({ x, y: 0, z, w: 0.0625, h: 0.3125, d: 0.0625, tile: TL.paint, c: lin(0x7FAE4E), skip: [3] });
      out.push({ x, y: 0.3125, z, w: 0.1875, h: 0.1875 + n * 0.012, d: 0.1875, tile: TL.paint, c: lin(FL[(R() * 3) | 0]) });
    }
    const m = TERR.mounds[i];
    nudgeParts(out.slice(start), m);
    if (m) out.push({ x: (m.x0 + m.x1) / 2, y: 0, z: (m.z0 + m.z1) / 2, w: m.x1 - m.x0, h: m.h, d: m.z1 - m.z0, tiles: [TL.turfSide, TL.turfSide, TL.turfTop, -1, TL.turfSide, TL.turfSide] });
  }
}
function buildChunk(ci) {
  const cx0 = CH0 + (ci % NCH) * CH, cz0 = CH0 + ((ci / NCH) | 0) * CH;
  const town = cx0 >= -24 && cx0 < 24 && cz0 >= -24 && cz0 < 24;
  const vox = TERR.vox, geo = new Geo();
  if (town) {
    for (let x = cx0; x < cx0 + CH; x++) for (let z = cz0; z < cz0 + CH; z++) meshBlock(vox, geo, vox.set(x, -1, z, groundBlock(x, z)), ZERO3);
  }
  for (const e of TERR.chunkStatic[ci]) meshBlock(vox, geo, e, ZERO3, Math.max(Math.abs(e[0] + 0.5), Math.abs(e[2] + 0.5)) > 36);
  for (const o of TERR.chunkParts[ci]) box(geo, o);
  if (town) {
    const parts = [];
    for (let i = 0; i < G * G; i++) if (cellChunk(i) === ci) cellParts(i, parts);
    for (const o of parts) box(geo, o);
  }
  const old = W.chunks[ci];
  const m = geoMesh(geo, MAT.atlas, 'terrain');
  m.receiveShadow = true;
  m.castShadow = town;
  m.userData.chunk = ci;
  m.userData.town = town;
  if (old) { m.visible = old.visible; scene.remove(old); old.geometry.dispose(); }
  else if (!town && qualityState.farHidden) m.visible = false;
  W.chunks[ci] = m;
  scene.add(m);
}
function rebuildChunksFor(cells) {
  const set = new Set();
  for (const i of cells) { if (i == null || i < 0) continue; set.add(cellChunk(i)); for (const n of neighborsOf(i)) set.add(cellChunk(n.i)); }
  for (const ci of set) buildChunk(ci);
}
function rebuildAllChunks() { for (let ci = 0; ci < NCH * NCH; ci++) buildChunk(ci); }
function refreshLand() { rebuildAllChunks(); }
function rebuildRoads() { rebuildAllChunks(); rebuildFence(); }
function buildTerrain() {
  buildTerrainStatic();
  rebuildAllChunks();
}
// 地面高度（邏輯高度）：野地小土丘 0.25、服務處台階；圈地那一刻土丘就算 0
function groundHeight(x, z) {
  if (inShop) return 0;   // [第 10 版] 店裡面是平的
  const c = Math.floor(x / CELL + 6), r = Math.floor(z / CELL + 6);
  if (inGrid(c, r)) {
    const i = r * G + c, m = TERR.mounds[i];
    if (m && state.land[i] === 'W' && x >= m.x0 && x < m.x1 && z >= m.z0 && z < m.z1) return m.h;
  }
  for (const s of stepZones) if (x >= s.minx && x <= s.maxx && z >= s.minz && z <= s.maxz) return s.h;
  return 0;
}

// 自己的地邊界籬笆（每條邊中間 1 m 開口）＋空地角石（還沒蓋東西的空地四個內角）
function rebuildFence() {
  const geo = new Geo(), posts = new Set(), FC = lin(0xFFF6E5);
  const landAt = (c, r) => (inGrid(c, r) ? state.land[r * G + c] : 'X');
  const post = (x, z) => {
    const k = x.toFixed(3) + ',' + z.toFixed(3);
    if (posts.has(k)) return; posts.add(k);
    box(geo, { x, y: 0, z, w: 0.1875, h: 0.625, d: 0.1875, tile: TL.paint, c: FC, skip: [3] });
    box(geo, { x, y: 0.625, z, w: 0.25, h: 0.125, d: 0.25, tile: TL.brick_food, mode: 'fit' });
  };
  for (let i = 0; i < G * G; i++) {
    if (state.land[i] !== 'O') continue;
    const c = i % G, r = (i / G) | 0, x0 = (c - 6) * CELL, z0 = (r - 6) * CELL;
    const edges = [];
    if (landAt(c, r - 1) !== 'O') edges.push([x0, z0, 1, 0]);
    if (landAt(c, r + 1) !== 'O') edges.push([x0, z0 + 4, 1, 0]);
    if (landAt(c - 1, r) !== 'O') edges.push([x0, z0, 0, 1]);
    if (landAt(c + 1, r) !== 'O') edges.push([x0 + 4, z0, 0, 1]);
    for (const [ex, ez, dx, dz] of edges) {
      for (const k of [0, 0.75, 1.5, 2.5, 3.25, 4]) post(ex + dx * k, ez + dz * k);
      for (const [a, b] of [[0, 1.5], [2.5, 4]]) for (const ry of [0.25, 0.5]) {
        const m = (a + b) / 2, L = b - a - 0.18;   // 兩端縮進柱子裡（端面不跟邊界樹籬同平面）
        box(geo, { x: ex + dx * m, y: ry, z: ez + dz * m, w: dx ? L : 0.0625, h: 0.0625, d: dz ? L : 0.0625, tile: TL.paint, c: FC });
      }
    }
    if (rules.canBuildHere(state, i)) {
      for (const [sx, sz] of [[0.25, 0.25], [3.75, 0.25], [0.25, 3.75], [3.75, 3.75]]) box(geo, { x: x0 + sx, y: 0, z: z0 + sz, w: 0.25, h: 0.125, d: 0.25, tile: TL.stone, skip: [3] });
    }
  }
  if (W.fence) { scene.remove(W.fence); W.fence.geometry.dispose(); }
  W.fence = geoMesh(geo, MAT.atlas, 'fence');
  W.fence.castShadow = true; W.fence.receiveShadow = true;
  scene.add(W.fence);
}

// 落地陰影貼片（建築、樹、磚頭塔），全部合併成 1 個 mesh
let decalTex = null;
function rebuildDecals() {
  if (!decalTex) {
    const cv = document.createElement('canvas'); cv.width = cv.height = 64;
    const ctx = cv.getContext('2d'), img = ctx.createImageData(64, 64);
    for (let y = 0; y < 64; y++) for (let x = 0; x < 64; x++) {
      const dx = Math.max(0, Math.abs(x - 31.5) - 14), dy = Math.max(0, Math.abs(y - 31.5) - 14);
      const d = Math.hypot(dx, dy) / 17.5, a = Math.pow(clamp(1 - d, 0, 1), 1.6);
      const k = (y * 64 + x) * 4; img.data[k] = 30; img.data[k + 1] = 40; img.data[k + 2] = 20; img.data[k + 3] = Math.round(a * 255);
    }
    ctx.putImageData(img, 0, 0);
    decalTex = new THREE.CanvasTexture(cv);
  }
  const list = TERR.treeDecals.slice();
  list.push([0, 0, 3, 3]);
  for (const L of LANDMARKS) list.push([L.x, L.z, 4.7, 4.7]);
  for (const sh of state.shops) { const bx = shopBox(sh); list.push([bx.x, bx.z, bx.s + 1.45, bx.s + 1.45]); }
  const g = new Geo(), C4 = [WHITE, WHITE, WHITE, WHITE];
  for (const [x, z, w, d] of list) g.quad([[x - w / 2, 0.012, z + d / 2], [x + w / 2, 0.012, z + d / 2], [x + w / 2, 0.012, z - d / 2], [x - w / 2, 0.012, z - d / 2]], [0, 1, 0], [[0, 0], [1, 0], [1, 1], [0, 1]], C4, false);
  const op = renderer.shadowMap.enabled ? 0.28 : 0.42;
  if (!W.decal) {
    W.decal = tagMesh(new THREE.Mesh(g.build(), new THREE.MeshBasicMaterial({ map: decalTex, transparent: true, depthWrite: false, opacity: op, polygonOffset: true, polygonOffsetFactor: -1, polygonOffsetUnits: -2 })), 'decal');
    W.decal.renderOrder = 1;
    scene.add(W.decal);
  } else {
    W.decal.geometry.dispose();
    W.decal.geometry = g.build();
    W.decal.material.opacity = op;
  }
}

// 天空（沒有太陽、沒有月亮）、遠景地面
function buildSky() {
  const g = new THREE.SphereGeometry(170, 24, 12), pos = g.attributes.position, cols = [];
  const top = lin(0x8CCBF5), hor = lin(0xDDF1FF);
  for (let i = 0; i < pos.count; i++) {
    const t = Math.pow(clamp(pos.getY(i) / 170, 0, 1), 0.7);
    cols.push(hor[0] + (top[0] - hor[0]) * t, hor[1] + (top[1] - hor[1]) * t, hor[2] + (top[2] - hor[2]) * t);
  }
  g.setAttribute('color', new THREE.Float32BufferAttribute(cols, 3));
  W.sky = tagMesh(new THREE.Mesh(g, new THREE.MeshBasicMaterial({ vertexColors: true, side: THREE.BackSide, fog: false, depthWrite: false })), 'sky');
  W.sky.renderOrder = -1;
  scene.add(W.sky);
  const fm = new THREE.MeshLambertMaterial({ color: 0xFFFFFF });
  setLinColor(fm.color, 0x9CCB6C);
  W.far = tagMesh(new THREE.Mesh(new THREE.PlaneGeometry(400, 400), fm), 'far-ground');
  W.far.rotation.x = -Math.PI / 2; W.far.position.y = -0.03;
  W.far.receiveShadow = false;
  scene.add(W.far);
}

// 方塊雲：2 m 方塊堆成的立體一團（不是一整片），慢慢往東飄
const cloudData = [];
function buildClouds() {
  const R = rng(4242), CW = lin(0xF4F8FF), CT = lin(0xFFFFFF);
  // 最後 4 朵比較低、在北邊（開場的明信片鏡頭、第一人稱往前看都看得到）
  const spots = [[-62, 22, -40], [-18, 24, -66], [30, 21, -50], [64, 23, -12], [-46, 20, 24], [38, 22, 46],
    [-60, 13, -88], [18, 12, -100], [74, 14, -72], [-96, 12, -36],
    [-34, 16, -48], [6, 17, -60], [44, 15, -42], [-10, 14, -84]];
  for (const [x0, y0, z0] of spots) {
    const vox = new Vox(), Wb = 3 + ((R() * 3) | 0), Db = 2 + ((R() * 2) | 0);
    const rx = (Wb - 1) / 2, rz = (Db - 1) / 2;
    for (let dx = 0; dx < Wb; dx++) for (let dz = 0; dz < Db; dz++) {
      const ex = (dx - rx) / (rx + 0.5), ez = (dz - rz) / (rz + 0.5);
      if (ex * ex + ez * ez > 1.05 && R() < 0.7) continue;
      vox.set(dx, 0, dz, blk(all6(TL.white), CW));
      if (ex * ex + ez * ez < 0.75 || R() < 0.45) vox.set(dx, 1, dz, blk(all6(TL.white), CT));
    }
    const tops = 1 + ((R() * 3) | 0);
    for (let n = 0, tries = 0; n < tops && tries < 20; tries++) {
      const dx = (R() * Wb) | 0, dz = (R() * Db) | 0;
      if (vox.get(dx, 1, dz) && !vox.get(dx, 2, dz)) { vox.set(dx, 2, dz, blk(all6(TL.white), CT)); n++; }
    }
    const g = new Geo();
    for (const e of vox.m.values()) meshBlock(vox, g, e, [-Wb / 2, 0, -Db / 2]);
    const m = geoMesh(g, MAT.cloud, 'cloud');
    m.scale.set(2, 2, 2);
    m.position.set(x0, y0, z0);
    m.castShadow = false; m.receiveShadow = false;
    const ys = new Set(); for (const e of vox.m.values()) ys.add(e[1]);
    cloudData.push({ mesh: m, blocks: vox.m.size, layers: ys.size, w: Wb * 2, d: Db * 2, h: ys.size * 2 });
    W.clouds.push(m);
    scene.add(m);
  }
}
function updateClouds(dt) {
  for (const c of cloudData) {
    const m = c.mesh;
    m.position.x += 0.4 * dt;
    if (m.position.x > 120) m.position.x -= 240;
  }
}

// =====================================================================
// 建築：每棟自己的方塊格（3×3 置中在地格中間，跟地面方塊錯開 0.5 m）。
// 本地 +z＝正面（門），+x＝站在門前看過去的右手邊。方塊 (i,j,k) 佔 x∈[i+ox, i+ox+1]、y∈[OY+j, OY+j+1]、z∈[k−½, k+½]。
// 主 mesh 的幾何照建造順序排（地基 → 一層一層的牆 → 牆上零件 → 簷口 → 屋頂 → 門口道具），動畫用 drawRange 一塊一塊顯示。
// 步驟分類 cat：0 地基、1 牆方塊、2 牆上零件、3 簷口與屋頂、4 屋頂特徵、5 門口道具
// =====================================================================
const qualityState = { farHidden: false, cloudsHidden: false, locked: false, tier: 0 };
function newBuilder(OY, ox) {
  return { OY, ox: ox == null ? -0.5 : ox, vox: new Vox(), gvox: new Vox(), steps: [], gsteps: [], seq: 0, signs: [], movers: [], props: [], zones: [], features: new Set(), maxY: 0, lamps: null };
}
function ringOrder(B, i, k, vox) {
  const cx = i + B.ox + 0.5, cz = k;
  const edge = !vox.get(i - 1, 0, k) || !vox.get(i + 1, 0, k) || !vox.get(i, 0, k - 1) || !vox.get(i, 0, k + 1);
  let a = (135 - Math.atan2(cz, cx) * 180 / Math.PI) % 360; if (a < 0) a += 360;
  return (edge ? 0 : 400) + a;
}
function bset(B, i, j, k, t, tint, glass) {
  const vox = glass ? B.gvox : B.vox;
  const e = vox.set(i, j, k, blk(t, tint));
  (glass ? B.gsteps : B.steps).push({ cat: 1, j, i, k, e, seq: B.seq++, glass: !!glass });
  B.maxY = Math.max(B.maxY, B.OY + j + 1);
  return e;
}
function bbox(B, o, cat, glass) {
  (glass ? B.gsteps : B.steps).push({ cat: cat == null ? 2 : cat, key: Math.round(o.y * 1000), o, seq: B.seq++ });
  if (!o.noH) B.maxY = Math.max(B.maxY, o.y + o.h);
}
function bsign(B, text, bg, w, h, x, y, z, opt) { B.signs.push(Object.assign({ text, bg, w, h, x, y, z }, opt || {})); }
function bprop(B, x, z, w, d) { B.props.push({ x, z, w, d }); }
const brick6 = () => all6(TL.wallBrick);
function foundation(B) { bbox(B, { x: 0, y: 0, z: 0, w: 3.25, h: B.OY, d: 3.25, tile: TL.stone, skip: [3] }, 0); }
function wallRow(B, j, wallT, tset, glass) { const vox = glass ? B.gvox : B.vox; for (let i = -1; i <= 1; i++) for (let k = -1; k <= 1; k++) bset(B, i, j, k, all6(tset == null ? TL.wallBrick : tset), wallT, glass); return vox; }
// 樓上一層：正面、背面兩端各一扇窗，側面中間一扇
function windowRow(B, j, wallT, winTile, tset, glass) {
  for (let i = -1; i <= 1; i++) for (let k = -1; k <= 1; k++) {
    const t = all6(tset == null ? TL.wallBrick : tset);
    if (!glass) {
      if (i !== 0) { if (k === 1) t[4] = winTile; if (k === -1) t[5] = winTile; }
      if (k === 0 && i !== 0) t[i > 0 ? 0 : 1] = winTile;
    }
    bset(B, i, j, k, t, wallT, glass);
  }
}
// 一樓（j 0～1）：中間門、兩邊落地櫥窗；側面、背面 j 1 中間開窗
function groundFloor(B, wallT, o) {
  for (let j = 0; j < 2; j++) for (let i = -1; i <= 1; i++) for (let k = -1; k <= 1; k++) {
    const t = all6(o.tset == null ? TL.wallBrick : o.tset);
    if (k === 1) {
      if (o.front) t[4] = o.front(i, j);
      else t[4] = i === 0 ? (j === 0 ? o.doorB : o.doorT) : (j === 0 ? o.winB : o.winT);
    }
    if (j === 1 && k === 0 && i !== 0 && o.sideWin) t[i > 0 ? 0 : 1] = o.sideWin;
    if (j === 1 && k === -1 && i === 0 && o.backWin) t[5] = o.backWin;
    bset(B, i, j, k, t, wallT, o.glass);
  }
}
// 簷口一圈（比牆寬一點）＋屋頂邊緣一圈矮牆
function cornice(B, y, roofHex, w, d) {
  w = w || 3.375; d = d || w;
  const c = lin(roofHex);
  bbox(B, { x: 0, y, z: 0, w, h: 0.25, d, tiles: [TL.roofEdge, TL.roofEdge, TL.roof, TL.roofEdge, TL.roofEdge, TL.roofEdge], c }, 3);
  const t = 0.1875, ex = w / 2 - t / 2, ez = d / 2 - t / 2, ch = lin(nmul(roofHex, 0.9));
  bbox(B, { x: 0, y: y + 0.25, z: ez, w, h: t, d: t, tile: TL.roofEdge, c: ch }, 3);
  bbox(B, { x: 0, y: y + 0.25, z: -ez, w, h: t, d: t, tile: TL.roofEdge, c: ch }, 3);
  bbox(B, { x: ex, y: y + 0.25, z: 0, w: t, h: t, d: d - 2 * t, tile: TL.roofEdge, c: ch }, 3);
  bbox(B, { x: -ex, y: y + 0.25, z: 0, w: t, h: t, d: d - 2 * t, tile: TL.roofEdge, c: ch }, 3);
}
function ledge(B, y, hex) { bbox(B, { x: 0, y: y - 0.0625, z: 0, w: 3.25, h: 0.125, d: 3.25, tile: TL.roofEdge, c: lin(hex) }, 2); }
// 招牌底板（深框）＋字平面（字在板前 0.005）
function frontSign(B, text, bg, y, w, h, z0, role) {
  w = w || 3.0; h = h || 0.875; z0 = z0 == null ? 1.5 : z0;
  // [12/6] 底板正面在 z0＋0.135（比樓層之間的凸邊 z0＋0.125 多 1 cm）：不會跟凸邊正面疊在同一個平面上閃爍
  bbox(B, { x: 0, y, z: z0 + 0.0675, w: w + 0.125, h: h + 0.0625, d: 0.135, tile: TL.paint, c: lin(nmul(bg, 0.55)), skip: z0 === 1.5 ? [5] : null }, 2);   // 貼在牆上的不畫背面
  bsign(B, text, bg, w, h, 0, y + (h + 0.0625) / 2, z0 + 0.14, { role: role || 'front' });
}
function crateStack(B, x, z) {
  bbox(B, { x, y: 0, z, w: 0.5, h: 0.5, d: 0.5, tile: TL.crate, mode: 'fit', skip: [3] }, 5);
  bbox(B, { x: x + 0.0625, y: 0.5, z, w: 0.4375, h: 0.4375, d: 0.4375, tile: TL.crate, mode: 'fit' }, 5);
  const P = [0x8CC152, 0xFFD166, 0xF28C28, 0x8CC152];
  for (let n = 0; n < 4; n++) bbox(B, { x: x - 0.04 + (n % 2) * 0.2, y: 0.9375, z: z - 0.1 + ((n / 2) | 0) * 0.2, w: 0.1875, h: 0.1875, d: 0.1875, tile: TL.paint, c: lin(P[n]) }, 5);
}
function pottedPlant(B, x, z, y0) {
  const y = y0 || 0;
  bbox(B, { x, y, z, w: 0.375, h: 0.375, d: 0.375, tiles: [TL.paint, TL.paint, TL.soil, -1, TL.paint, TL.paint], cs: [lin(0xC98B4E), lin(0xC98B4E), WHITE, WHITE, lin(0xC98B4E), lin(0xC98B4E)] }, y0 ? 4 : 5);
  bbox(B, { x, y: y + 0.375, z, w: 0.5, h: 0.5, d: 0.5, tile: TL.leaf, c: lin(0x5CB868) }, y0 ? 4 : 5);
}
function miniTree(B, x, y, z, hex) {
  bbox(B, { x, y, z, w: 0.75, h: 0.375, d: 0.75, tiles: [TL.stone, TL.stone, TL.soil, -1, TL.stone, TL.stone] }, 4);
  bbox(B, { x, y: y + 0.375, z, w: 0.125, h: 0.375, d: 0.125, tile: TL.trunk, c: lin(0x9A6440) }, 4);
  bbox(B, { x, y: y + 0.75, z, w: 0.625, h: 0.625, d: 0.625, tile: TL.leaf, c: lin(hex) }, 4);
}
function flagOn(B, x, y, z, h, hex) {
  bbox(B, { x, y, z, w: 0.0625, h, d: 0.0625, tile: TL.paint, c: lin(0xF4EFE6), noH: true }, 4);
  bbox(B, { x: x - 0.40625, y: y + h - 0.4375, z, w: 0.75, h: 0.4375, d: 0.0625, tile: TL.paint, c: lin(hex), noH: true }, 4);
}
// 條紋遮雨棚（每扇窗一個，1.0 寬，兩段斜下來；b 與奶油色交錯）
function awning(B, xc, b) {
  const OY = B.OY;
  for (let s = 0; s < 4; s++) {
    const c = lin(s % 2 ? 0xFFF6DA : b), x = xc - 0.375 + s * 0.25;
    bbox(B, { x, y: OY + 1.875, z: 1.6875, w: 0.25, h: 0.1875, d: 0.375, tile: TL.paint, c }, 2);
    bbox(B, { x, y: OY + 1.8125, z: 2.0625, w: 0.25, h: 0.1875, d: 0.375, tile: TL.paint, c }, 2);
  }
}

// ---------------- 店（13 種 × 3 種規模） ----------------
const COOL_WALL = new Set(['vehicle', 'tax', 'entertainment', 'education', 'social', 'friends']);
const sideName = name => [...name].slice(0, 3).join('');
// 屋頂大招牌跟一樓招牌同一張貼圖（長寬比只差 1%，看不出來），一家店少一張貼圖
const ROOF_SIGN = { role: 'roof', texW: 3.0, texH: 0.875 };
const topJOf = size => 3 + 2 * (size - 1);
function designShop(sh) {
  const C = CAT[sh.cat], b = hn(C.color), size = sh.size, cat = sh.cat;
  const wallHex = cat === 'medical' ? 0xFFFFFF : nmix(0xFFF4E0, b, COOL_WALL.has(cat) ? 0.22 : 0.35);
  return B => {
    if (cat === 'entertainment') return designRide(B, sh, b, wallHex);
    const OY = B.OY, topJ = topJOf(size), wallTop = OY + topJ, roofHex = nmul(b, 0.75), wallT = lin(wallHex);
    const glass = cat === 'taxSaving', ft = B.features;
    foundation(B);
    if (cat === 'tax') {
      // 最下面一階 0.14（比路緣 0.125 高一點，頂面不同平面）
      for (const [z0, z1, h] of [[1.625, 1.875, 0.375], [1.875, 2.125, 0.25], [2.125, 2.375, 0.14]]) bbox(B, { x: 0, y: 0, z: (z0 + z1) / 2, w: 1.5, h, d: z1 - z0, tile: TL.stone, skip: [3] }, 0);
      B.zones.push({ x0: -0.75, x1: 0.75, z0: 1.875, z1: 2.125, h: 0.25 }, { x0: -0.75, x1: 0.75, z0: 2.125, z1: 2.375, h: 0.14 }, { x0: -0.75, x1: 0.75, z0: 1.625, z1: 1.875, h: 0.375 });
      ft.add('steps');
    }
    const winB = cat === 'food' ? TL.shopWinB_food : cat === 'education' ? TL.shopWinB_books : TL.shopWinB_goods;
    const upWin = cat === 'education' ? TL.winArchLit : TL.winLit;
    const sideWin = cat === 'education' ? TL.winArchLit : TL.win;
    if (cat === 'education') ft.add('archWindows');
    // 一樓
    groundFloor(B, wallT, {
      glass, sideWin, backWin: sideWin,
      front: (i, j) => {
        if (cat === 'vehicle' && i <= 0) return j === 0 ? TL.shutterB : TL.shutterT;
        if (i === 0) return j === 0 ? TL.doorB : TL.doorT;
        return j === 0 ? winB : TL.shopWinT;
      },
    });
    if (cat === 'vehicle') ft.add('shutter');
    if (glass) {
      ft.add('glassWalls');
      const GF = lin(0x7BC8A4), gcs = [GF, GF, GF, GF, WHITE, GF];
      bbox(B, { x: 0, y: OY, z: 1.53125, w: 1.0, h: 1.0, d: 0.0625, tiles: [TL.paint, TL.paint, TL.paint, -1, TL.gdoorGreenB, TL.paint], cs: gcs }, 2);
      bbox(B, { x: 0, y: OY + 1, z: 1.53125, w: 1.0, h: 1.0, d: 0.0625, tiles: [TL.paint, TL.paint, TL.paint, TL.paint, TL.gdoorGreenT, TL.paint], cs: gcs }, 2);
      for (const [x, hex] of [[-0.9, 0x5CB868], [0, 0x7BC8A4], [0.9, 0x5CB868]]) {
        bbox(B, { x, y: OY, z: -0.9, w: 0.375, h: 0.375, d: 0.375, tiles: [TL.paint, TL.paint, TL.soil, -1, TL.paint, TL.paint], cs: [lin(0xC98B4E), lin(0xC98B4E), WHITE, WHITE, lin(0xC98B4E), lin(0xC98B4E)] }, 1.5);
        bbox(B, { x, y: OY + 0.375, z: -0.9, w: 0.5, h: 0.5, d: 0.5, tile: TL.leaf, c: lin(hex) }, 1.5);
      }
      ft.add('plants');
    }
    wallRow(B, 2, wallT);
    for (let f = 1; f < size; f++) { windowRow(B, 1 + 2 * f, wallT, upWin, glass ? TL.glassHouse : null, glass); wallRow(B, 2 + 2 * f, wallT, glass ? TL.glassHouse : null, glass); }
    for (let f = 1; f < size; f++) ledge(B, OY + 1 + 2 * f, roofHex);
    // 招牌（三個規模大小都一樣）
    frontSign(B, sh.name, b, OY + 2.0625);
    // 遮雨棚：規模 2 以上（餐飲店規模 1 就有）；只蓋在兩扇櫥窗上，門那一欄不蓋
    if (size >= 2 || cat === 'food') {
      if (cat === 'vehicle') awning(B, 1, b);
      else { awning(B, -1, b); awning(B, 1, b); }
      ft.add('awning');
    }
    // 轉角直立招牌（店名前 3 個字，字大、描邊粗，手機上也看得清楚）
    if (size >= 2) {
      bbox(B, { x: 1.4375, y: OY + 3.0, z: 1.9375, w: 0.125, h: 1.875, d: 0.875, tile: TL.paint, c: lin(nmul(b, 0.55)) }, 2);
      bsign(B, sideName(sh.name), b, 0.75, 1.75, 1.5 + 0.005, OY + 3.0 + 0.9375, 1.9375, { role: 'side', vertical: true, both: true, gap: 0.135, ry: Math.PI / 2 });
      ft.add('sideSign');
    }
    // 屋頂
    const roofY = wallTop + 0.25;
    let flagTop = null;
    if (cat === 'social') {
      [3.5, 2.5, 1.5, 0.5].forEach((s, n) => bbox(B, { x: 0, y: wallTop + n * 0.375, z: 0, w: s, h: 0.375, d: s, tiles: [TL.roofTile, TL.roofTile, TL.roofTile, TL.roofTile, TL.roofTile, TL.roofTile], c: lin(roofHex) }, 3));
      bbox(B, { x: 0, y: wallTop + 1.5, z: 0, w: 0.25, h: 0.25, d: 0.25, tile: TL.paint, c: lin(0xFFD166) }, 4);
      flagTop = [0, wallTop + 1.75, 0];
      ft.add('pyramidRoof');
    } else if (cat === 'other') {
      const rows = [[0.6, 1.625], [-0.4, 0.6], [-1.625, -0.4]];
      for (const [z0, z1] of rows) {
        const d = z1 - z0;
        bbox(B, { x: 0, y: wallTop, z: (z0 + z1) / 2, w: 3.25, h: 0.375, d, tiles: [TL.roof, TL.roof, TL.roof, -1, TL.win, TL.roof], cs: [lin(roofHex), lin(roofHex), lin(roofHex), WHITE, WHITE, lin(roofHex)] }, 3);
        bbox(B, { x: 0, y: wallTop + 0.375, z: z0 + d * 0.25, w: 3.25, h: 0.375, d: d * 0.5, tiles: [TL.roof, TL.roof, TL.roof, -1, TL.win, TL.roof], cs: [lin(roofHex), lin(roofHex), lin(roofHex), WHITE, WHITE, lin(roofHex)] }, 3);
      }
      flagTop = [1.3, wallTop + 0.75, -1.5];
      ft.add('sawtoothRoof');
    } else if (glass) {
      bbox(B, { x: 0, y: wallTop, z: -0.5, w: 3.25, h: 0.375, d: 2.25, tile: TL.glassHouse }, 3, true);
      bbox(B, { x: 0, y: wallTop + 0.375, z: -1.0, w: 3.25, h: 0.375, d: 1.25, tile: TL.glassHouse }, 3, true);
      flagTop = [1.4, wallTop + 0.75, -1.4];
    } else {
      cornice(B, wallTop, roofHex);
    }
    // 屋頂中排：類型特徵
    const zc = 0.1;
    if (cat === 'food') {
      const y0 = roofY, Wc = lin(0xFFF6E5);
      [0.375, 0.625, 0.875, 1.0].forEach((s, n) => bbox(B, { x: 0, y: y0 + n * 0.125, z: zc, w: s, h: 0.125, d: s, tile: TL.paint, c: n === 2 ? lin(b) : Wc }, 4));
      bbox(B, { x: 0, y: y0 + 0.5, z: zc, w: 0.8125, h: 0.0625, d: 0.8125, tile: TL.paint, c: lin(0xF6D58E) }, 4);
      bbox(B, { x: 0.12, y: y0 + 0.45, z: zc + 0.05, w: 0.0625, h: 0.9, d: 0.0625, rz: -0.45, tile: TL.paint, c: lin(0xB07A4F) }, 4);
      bbox(B, { x: 0.22, y: y0 + 0.45, z: zc - 0.05, w: 0.0625, h: 0.9, d: 0.0625, rz: -0.35, tile: TL.paint, c: lin(0xB07A4F) }, 4);
      const sg = new Geo();
      for (let n = 0; n < 3; n++) box(sg, { x: -0.25 + n * 0.12, y: n * 0.22, z: 0, w: 0.125, h: 0.125, d: 0.125, tile: TL.white, c: lin(0xFFFFFF) });
      B.movers.push({ geo: sg, x: 0, y: y0 + 0.75, z: zc, type: 'steam', kind: 'fx' });
      ft.add('bowl');
    } else if (cat === 'vehicle') {
      const M = lin(0x9AA7B4);
      bbox(B, { x: 0, y: roofY, z: zc, w: 0.25, h: 0.875, d: 0.125, tile: TL.metal, c: M }, 4);
      bbox(B, { x: 0, y: roofY + 0.875, z: zc, w: 0.75, h: 0.125, d: 0.125, tile: TL.metal, c: M }, 4);
      for (const x of [-0.25, 0.25]) bbox(B, { x, y: roofY + 1.0, z: zc, w: 0.25, h: 0.125, d: 0.125, tile: TL.metal, c: M }, 4);
      ft.add('wrench');
    } else if (cat === 'stock') {
      for (const x of [-0.625, 0.625]) bbox(B, { x, y: OY, z: 1.5625, w: 0.25, h: 1.875, d: 0.125, tile: TL.stone }, 2);   // 頂在遮雨棚底下（側面不跟棚子重疊）
      [[0.5, b], [0.875, nmix(b, 0xFFFFFF, 0.3)], [1.25, nmul(b, 0.8)]].forEach(([h, col], n) => bbox(B, { x: -0.4 + n * 0.4, y: roofY, z: zc, w: 0.25, h, d: 0.25, tile: TL.paint, c: lin(col) }, 4));
      ft.add('pillars'); ft.add('bars');
    } else if (cat === 'realEstate') {
      const P = lin(0xFFF6E5), ry0 = roofY + 0.1875, e = 1.6;
      for (let s = -1.5; s <= 1.5001; s += 0.5) for (const [x, z] of [[s, e], [s, -e], [e, s], [-e, s]]) bbox(B, { x, y: ry0, z, w: 0.0625, h: 0.375, d: 0.0625, tile: TL.paint, c: P }, 3);
      for (const [x, z, w, d] of [[0, e, 3.25, 0.0625], [0, -e, 3.25, 0.0625], [e, 0, 0.0625, 3.25], [-e, 0, 0.0625, 3.25]]) bbox(B, { x, y: ry0 + 0.375, z, w, h: 0.0625, d, tile: TL.paint, c: P }, 3);
      for (const [dx, dz] of [[-0.3, -0.3], [0.3, -0.3], [-0.3, 0.3], [0.3, 0.3]]) bbox(B, { x: dx, y: roofY, z: zc + dz, w: 0.0625, h: 0.25, d: 0.0625, tile: TL.paint, c: lin(0x8E99A6) }, 4);
      bbox(B, { x: 0, y: roofY + 0.25, z: zc, w: 0.75, h: 0.75, d: 0.75, tile: TL.metal, c: lin(0xB8C2D3) }, 4);
      for (let f = 1; f < size; f++) {
        const y = OY + 1 + 2 * f;
        bbox(B, { x: 0, y: y - 0.07, z: 1.75, w: 2.5, h: 0.145, d: 0.5, tile: TL.stone, skip: [5] }, 2);   // 比樓層凸邊上下各多一點（頂面、底面不同平面）；背面貼牆不畫
        for (let x = -1.25; x <= 1.2501; x += 0.25) bbox(B, { x, y: y + 0.075, z: 1.96875, w: 0.0625, h: 0.3625, d: 0.0625, tile: TL.paint, c: P }, 2);
        for (const x of [-1.25, 1.25]) bbox(B, { x, y: y + 0.075, z: 1.75, w: 0.0625, h: 0.3625, d: 0.0625, tile: TL.paint, c: P }, 2);
        bbox(B, { x: 0, y: y + 0.4375, z: 1.96875, w: 2.5625, h: 0.0625, d: 0.0625, tile: TL.paint, c: P }, 2);
        for (const x of [-1.25, 1.25]) bbox(B, { x, y: y + 0.4375, z: 1.75, w: 0.0625, h: 0.0625, d: 0.5, tile: TL.paint, c: P }, 2);
      }
      ft.add('roofRail'); ft.add('tank'); if (size >= 2) ft.add('balcony');
    } else if (cat === 'tax') {
      flagOn(B, -1.59, OY, 1.59, 3.05, b);   // 旗桿頂比招牌頂高（頂面不同平面）
      ft.add('flagpole');
    } else if (cat === 'shopping') {
      bbox(B, { x: 1.15, y: 0, z: 1.85, w: 0.375, h: 0.5, d: 0.25, tile: TL.white, skip: [3] }, 5);
      bbox(B, { x: 1.15, y: 0.0625, z: 1.85, w: 0.25, h: 0.375, d: 0.26, tile: TL.paint, c: lin(b) }, 5);
      bprop(B, 1.15, 1.85, 0.375, 0.25);
      bbox(B, { x: 0, y: roofY, z: zc, w: 0.75, h: 0.75, d: 0.375, tile: TL.paint, c: lin(b) }, 4);
      bbox(B, { x: 0, y: roofY + 0.6875, z: zc, w: 0.7625, h: 0.07, d: 0.3875, tile: TL.white }, 4);   // 白邊比袋子頂高一點
      for (const hx0 of [-0.2, 0.2]) for (const [dx, dy] of [[-0.0625, 0], [0, 0.0625], [0.0625, 0]]) bbox(B, { x: hx0 + dx, y: roofY + 0.75 + dy, z: zc, w: 0.0625, h: 0.0625, d: 0.0625, tile: TL.white }, 4);
      ft.add('standSign'); ft.add('bag');
    } else if (cat === 'dailyNecessities') {
      crateStack(B, -1.25, 1.9);
      bprop(B, -1.25, 1.9, 0.5, 0.5);
      ft.add('crates');
    } else if (cat === 'medical') {
      for (const x of [-0.3, 0.3]) bbox(B, { x, y: roofY, z: zc, w: 0.125, h: 0.25, d: 0.125, tile: TL.paint, c: lin(0x8E99A6) }, 4);
      bbox(B, { x: 0, y: roofY + 0.25, z: zc, w: 1.0, h: 1.0, d: 0.125, tile: TL.white }, 4);
      for (const [dx, dy] of [[0, 0], [-0.25, 0], [0.25, 0], [0, 0.25], [0, -0.25]]) bbox(B, { x: dx, y: roofY + 0.625 + dy, z: zc + 0.0625 + 0.03, w: 0.25, h: 0.25, d: 0.06, tile: TL.paint, c: lin(0x2FA36B) }, 4);
      ft.add('greenCross');
    } else if (cat === 'education') {
      [0x4C5FC1, 0xFFD166, 0x2FA36B, 0xF28C28].forEach((col, n) => bbox(B, { x: -0.7 + [0, 0.0625, -0.0625, 0.125][n], y: roofY + n * 0.1875, z: zc, w: 0.875, h: 0.1875, d: 0.625, tiles: [TL.white, TL.white, TL.paint, -1, TL.white, TL.white], cs: [WHITE, WHITE, lin(col), WHITE, WHITE, WHITE] }, 4));
      ft.add('books');
    } else if (cat === 'friends') {
      friendRoof(B, sh.kind, roofY, zc, OY, size, b);
    } else if (cat === 'social') {
      const lanY = size >= 2 ? OY + 1.4375 : OY + 1.675;
      for (const x of [-1.35, 1.35]) {
        bbox(B, { x, y: lanY + 0.375, z: 1.625, w: 0.0625, h: 0.0625, d: 0.25, tile: TL.paint, c: lin(0x3B2F2A) }, 2);
        bbox(B, { x, y: lanY + 0.01, z: 1.75, w: 0.25, h: 0.355, d: 0.25, tile: TL.paint, c: lin(0xFFD166) }, 2);   // 燈籠身體夾在上下蓋裡面（頂、底不跟蓋子同平面）
        bbox(B, { x, y: lanY, z: 1.75, w: 0.27, h: 0.0625, d: 0.27, tile: TL.paint, c: lin(0xB5561A) }, 2);
        bbox(B, { x, y: lanY + 0.3125, z: 1.75, w: 0.27, h: 0.0625, d: 0.27, tile: TL.paint, c: lin(0xB5561A) }, 2);
      }
      ft.add('lanterns');
    }
    // 規模 3：屋頂後排花園、旗子、前排大招牌、門口盆栽（茶館、工作室、花房：大招牌掛牆上、旗子插在屋頂上）
    if (size >= 3) {
      if (cat === 'social' || cat === 'other' || glass) {
        bbox(B, { x: 0, y: wallTop - 1.0, z: 1.5625, w: 3.375, h: 1.0, d: 0.125, tile: TL.paint, c: lin(nmul(b, 0.55)) }, 2);
        bsign(B, sh.name, b, 3.25, 0.9375, 0, wallTop - 0.5, 1.63, ROOF_SIGN);
        flagOn(B, flagTop[0], flagTop[1], flagTop[2], 1.2, b);
        ft.add('wallSign');
      } else {
        for (const x of [-1, 0, 1]) miniTree(B, x, roofY, -0.95, x === 0 ? 0xF0B43C : 0x5CB868);
        flagOn(B, 1.375, roofY, -1.375, 2.25, b);
        for (const x of [-1.2, 1.2]) bbox(B, { x, y: roofY, z: 1.0, w: 0.125, h: 0.375, d: 0.125, tile: TL.paint, c: lin(0x6C7A96) }, 4);
        bbox(B, { x: 0, y: roofY + 0.375, z: 1.0, w: 3.375, h: 1.0, d: 0.125, tile: TL.paint, c: lin(nmul(b, 0.55)) }, 4);
        bsign(B, sh.name, b, 3.25, 0.9375, 0, roofY + 0.875, 1.0 + 0.0675, ROOF_SIGN);
        ft.add('roofGarden'); ft.add('roofSign');
      }
      ft.add('flag');
      // 門口盆栽：日用品店左邊有木箱、百貨店右邊有立牌，那一邊不放（不然疊在一起）
      if (cat !== 'dailyNecessities') { pottedPlant(B, -1.2, 1.9); bprop(B, -1.2, 1.9, 0.4, 0.4); }
      if (cat !== 'shopping') { pottedPlant(B, 1.2, 1.9); bprop(B, 1.2, 1.9, 0.4, 0.4); }
      ft.add('pots');
    }
  };
}
// [第 9 版] 朋友磚頭的一格店：屋頂中排的特徵（KTV 大麥克風＋霓虹燈條、保齡球館大球瓶＋球、撞球館一排球＋球桿）
function friendRoof(B, kind, roofY, zc, OY, size, b) {
  const ft = B.features;
  if (kind === 'ktv') {
    bbox(B, { x: 0, y: roofY, z: zc, w: 0.375, h: 0.25, d: 0.375, tile: TL.metal, c: lin(0x3B3B48) }, 4);
    bbox(B, { x: 0, y: roofY + 0.25, z: zc, w: 0.1875, h: 0.75, d: 0.1875, tile: TL.paint, c: lin(0x2B2B35) }, 4);
    bbox(B, { x: 0, y: roofY + 1.0, z: zc, w: 0.5625, h: 0.0625, d: 0.5625, tile: TL.paint, c: lin(0xF2C14E) }, 4);
    bbox(B, { x: 0, y: roofY + 1.0625, z: zc, w: 0.5, h: 0.5, d: 0.5, tile: TL.metal, c: lin(0xC9CED8) }, 4);
    // 招牌上下兩條霓虹燈（青、紫；規模 2 以上二樓再一條黃）
    for (const [y, hex] of [[OY + 2.01, 0x2DE0E8], [OY + 3.01, 0x9B6BFF]].concat(size >= 2 ? [[OY + 4.6, 0xFFD166]] : [])) {   // 比遮雨棚頂、側面招牌底各高 1 cm
      bbox(B, { x: 0, y, z: 1.66, w: 3.25, h: 0.0625, d: 0.0625, tile: TL.paint, c: lin(hex) }, 2);
    }
    ft.add('mic'); ft.add('neon');
  } else if (kind === 'bowling') {
    const Wt = lin(0xFFFFFF), N = lin(0x24406E), Gd = lin(0xF2C14E), px = -0.35;
    [[0.375, 0.25, Wt], [0.5, 0.375, Wt], [0.375, 0.1875, Wt], [0.3125, 0.0625, N], [0.3125, 0.0625, Gd], [0.25, 0.125, Wt], [0.375, 0.3125, Wt]].reduce((y, [w, h, c]) => {
      bbox(B, { x: px, y, z: zc, w, h, d: w, tile: TL.paint, c }, 4);
      return y + h;
    }, roofY);
    // 保齡球：亮紫色、上下收窄看起來比較圓；三個指洞在頂面（不放正面，免得像一張臉）
    const ball = lin(0x7E57C2), bx = 0.45;
    [[0.375, 0.0625], [0.5, 0.375], [0.375, 0.0625]].reduce((y, [w, h]) => {
      bbox(B, { x: bx, y, z: zc, w, h, d: w, tile: TL.paint, c: ball }, 4);
      return y + h;
    }, roofY);
    bbox(B, { x: bx, y: roofY + 0.1875, z: zc, w: 0.5125, h: 0.0625, d: 0.5125, tile: TL.paint, c: lin(0xB39DDB) }, 4);
    for (const [dx, dz] of [[-0.06, -0.1], [0.06, -0.1], [0.04, 0.09]]) bbox(B, { x: bx + dx, y: roofY + 0.5, z: zc + dz, w: 0.0625, h: 0.015, d: 0.0625, tile: TL.paint, c: lin(0x2B2B35) }, 4);
    ft.add('pin'); ft.add('ball');
  } else {
    // 撞球館：綠色球台（咖啡色邊）＋排成三角形的球（沒有紅色）＋一支球桿
    bbox(B, { x: 0, y: roofY, z: zc, w: 1.75, h: 0.1875, d: 1.125, tile: TL.paint, c: lin(0x8A5A34) }, 4);
    bbox(B, { x: 0, y: roofY + 0.1875, z: zc, w: 1.5, h: 0.0625, d: 0.875, tile: TL.paint, c: lin(0x2E8B57) }, 4);
    const cols = [0xFFD166, 0x3B82C4, 0x7E57C2, 0xF28C28, 0x2B2B35, 0x2FA36B];
    [[0, 0], [-0.0938, 0.19], [0.0938, 0.19], [-0.1875, 0.38], [0, 0.38], [0.1875, 0.38]].forEach(([dx, dz], n) => bbox(B, { x: -0.3 + dx, y: roofY + 0.25, z: zc - 0.2 + dz, w: 0.1875, h: 0.1875, d: 0.1875, tile: TL.paint, c: lin(cols[n]) }, 4));
    bbox(B, { x: 0.45, y: roofY + 0.25, z: zc + 0.1, w: 0.1875, h: 0.1875, d: 0.1875, tile: TL.white }, 4);
    bbox(B, { x: 0.35, y: roofY + 0.3, z: zc + 0.3, w: 1.5, h: 0.0625, d: 0.0625, ry: 0.35, tile: TL.paint, c: lin(0xD9B07A) }, 4);
    ft.add('poolTable'); ft.add('cue');
  }
}
// [第 9 版] 棒球場（2×2 四格、本地 −3.625～3.625）：+z 是大門那一面。
// 步驟分類：0～5 是規模 1 就有的（球場、外野牆、前面兩區看台、大門）；6 是規模 2 加的（兩側大看台、記分板）；
// 7 是規模 3 加的（四角照明燈塔、看台遮雨棚、旗子）。擴大營業的動畫只疊新加的那一段。
function designStadium(B, sh) {
  const ft = B.features, size = sh.size, N = hn(FRIEND.color), Gd = hn(FRIEND.stripe);
  const navy = lin(N), gold = lin(Gd), wall = lin(0x2E7D4F);
  // 地基與草地、內野紅土（菱形）、內野草、投手丘、四個壘包
  bbox(B, { x: 0, y: 0, z: 0, w: STADIUM_S, h: 0.125, d: STADIUM_S, tile: TL.stone, skip: [3] }, 0);
  bbox(B, { x: 0, y: 0.125, z: 0, w: 6.75, h: 0.0625, d: 6.75, tile: TL.turfTop }, 0);
  const z0 = 0.6, hd = 1.6;
  bbox(B, { x: 0, y: 0.1875, z: z0, w: 2.25, h: 0.0625, d: 2.25, ry: Math.PI / 4, tile: TL.soil, c: lin(0xE8B27E) }, 1);
  bbox(B, { x: 0, y: 0.25, z: z0, w: 1.375, h: 0.03, d: 1.375, ry: Math.PI / 4, tile: TL.turfTop }, 1);
  bbox(B, { x: 0, y: 0.25, z: z0, w: 0.4375, h: 0.125, d: 0.4375, tile: TL.soil, c: lin(0xE8B27E) }, 1);
  for (const [x, z] of [[0, z0 + hd], [hd, z0], [0, z0 - hd], [-hd, z0]]) bbox(B, { x, y: 0.25, z, w: 0.1875, h: 0.0625, d: 0.1875, tile: TL.white }, 1);
  ft.add('field'); ft.add('bases');
  // 外野牆（深綠、上緣一條金線）
  for (const o of [{ x: 0, z: -3.5, w: STADIUM_S, d: 0.25 }, { x: -3.5, z: -1.5, w: 0.25, d: 4.25 }, { x: 3.5, z: -1.5, w: 0.25, d: 4.25 }]) {
    bbox(B, Object.assign({ y: 0.125, h: 0.75, tile: TL.paint, c: wall }, o), 2);
    bbox(B, Object.assign({ y: 0.875, h: 0.0625, tile: TL.paint, c: gold }, o), 2);
  }
  ft.add('outfieldWall');
  // 前面兩區看台（藍色三階、每階一排金色座位），中間留大門
  for (const sx of [-1, 1]) {
    const xc = sx * 2.375;
    [[2.55, 0.375], [2.925, 0.75], [3.3, 1.125]].forEach(([z, h]) => {
      bbox(B, { x: xc, y: 0.125, z, w: 2.25, h, d: 0.375, tile: TL.paint, c: navy }, 3);
      bbox(B, { x: xc, y: 0.125 + h, z: z - 0.0625, w: 2.25, h: 0.0625, d: 0.25, tile: TL.plank, c: gold }, 3);
    });
  }
  ft.add('bleachers');
  // 大門：兩根磚柱＋橫樑＋店名招牌（朝外）
  for (const x of [-1.0625, 1.0625]) bbox(B, { x, y: 0.125, z: 3.375, w: 0.375, h: 2.375, d: 0.375, tile: TL.wallBrick, c: lin(nmix(0xFFF4E0, N, 0.3)) }, 4);
  bbox(B, { x: 0, y: 2.5, z: 3.375, w: 2.5, h: 0.25, d: 0.375, tile: TL.paint, c: navy }, 4);
  frontSign(B, sh.name, N, 1.73, 1.875, 0.6875, 3.5);   // 底板頂 2.48，在橫樑（2.5）下面
  ft.add('gate');
  if (size >= 2) {
    // 兩側大看台（往外三階）＋外野後面的記分板
    for (const sx of [-1, 1]) {
      [[2.875, 0.375], [3.1875, 0.75], [3.5, 1.125]].forEach(([x, h]) => {
        bbox(B, { x: sx * x, y: 0.125, z: -0.6, w: 0.3125, h, d: 3.5, tile: TL.paint, c: navy }, 6);
        bbox(B, { x: sx * (x - 0.0625), y: 0.125 + h, z: -0.6, w: 0.1875, h: 0.0625, d: 3.5, tile: TL.plank, c: gold }, 6);
      });
    }
    for (const x of [-1.25, 1.25]) bbox(B, { x, y: 0.125, z: -3.3, w: 0.1875, h: 1.5, d: 0.1875, tile: TL.metal, c: lin(0x9AA7B4) }, 6);
    bbox(B, { x: 0, y: 1.625, z: -3.3, w: 3.0, h: 1.25, d: 0.25, tile: TL.paint, c: lin(0x1F2A3A) }, 6);
    for (let r = 0; r < 3; r++) for (let k = 0; k < 7; k++) bbox(B, { x: -1.125 + k * 0.375, y: 1.875 + r * 0.3125, z: -3.17, w: 0.125, h: 0.125, d: 0.02, tile: TL.paint, c: lin(k % 3 === 0 ? 0xFFF3C4 : 0xFFD166) }, 6);
    ft.add('sideStands'); ft.add('scoreboard');
  }
  if (size >= 3) {
    // 四角照明燈塔（燈頭朝球場中間）＋前面看台遮雨棚＋大門兩面旗子
    for (const [x, z] of [[-3.25, -3.25], [3.25, -3.25], [-3.25, 3.0], [3.25, 3.0]]) {
      bbox(B, { x, y: 0.125, z, w: 0.1875, h: 7.5, d: 0.1875, tile: TL.metal, c: lin(0x9AA7B4) }, 7);
      bbox(B, { x, y: 7.5, z, w: 0.875, h: 0.5, d: 0.25, ry: Math.atan2(-x, -z), tile: TL.paint, c: lin(0xFFF3C4) }, 7);
    }
    for (const sx of [-1, 1]) {
      for (const x of [sx * 1.375, sx * 3.375]) bbox(B, { x, y: 1.25, z: 3.45, w: 0.125, h: 0.75, d: 0.125, tile: TL.metal, c: lin(0x9AA7B4) }, 7);
      bbox(B, { x: sx * 2.375, y: 2.0, z: 3.05, w: 2.375, h: 0.0625, d: 1.125, tile: TL.paint, c: navy }, 7);
    }
    flagOn(B, -1.0625, 2.75, 3.375, 1.25, Gd); flagOn(B, 1.0625, 2.75, 3.375, 1.25, N);   // 旗桿從橫樑頂開始（底面不跟橫樑底面同平面）
    ft.add('lightTowers'); ft.add('canopy'); ft.add('flags');
  }
}
// 遊樂設施：圓台＋會轉的小座椅（不做馬或任何動物）＋正面拱門；規模 2 小摩天輪、規模 3 大摩天輪＋售票亭
function designRide(B, sh, b, wallHex) {
  const OY = B.OY, size = sh.size, ft = B.features;
  foundation(B);
  const plat = lin(0xFFF4E0);
  for (let n = -6; n < 6; n++) {
    const zc = (n + 0.5) * 0.25;
    let a = 0;
    for (let m = 0; m < 6; m++) { const xc = (m + 0.5) * 0.25; if (Math.hypot(xc, zc) <= 1.375) a = (m + 1) * 0.25; }
    if (a > 0) B.steps.push({ cat: 1, j: 0, key: n, o: { x: 0, y: OY, z: zc, w: a * 2, h: 0.25, d: 0.25, tile: TL.paint, c: plat }, seq: B.seq++ });
  }
  B.maxY = Math.max(B.maxY, OY + 0.25);
  for (const x of [-1.0, 1.0]) bbox(B, { x, y: OY, z: 1.5, w: 0.25, h: 2.5, d: 0.25, tile: TL.paint, c: lin(0xFFD166) }, 2);
  bbox(B, { x: 0, y: OY + 2.5, z: 1.5, w: 2.25, h: 0.375, d: 0.25, tile: TL.paint, c: lin(nmul(b, 0.8)) }, 2);
  frontSign(B, sh.name, b, OY + 2.375, 2.0, 0.5, 1.625);
  // 旋轉的一組（中心柱、6 根柱、6 個小座椅、3 層圓屋頂）
  const g = new Geo(), Y = lin(0xFFD166);
  box(g, { x: 0, y: 0, z: 0, w: 0.25, h: 2.0, d: 0.25, tile: TL.paint, c: Y });
  const seatC = [b, 0xFFD166, 0x7BC8A4];
  for (let k = 0; k < 6; k++) {
    const a = k * Math.PI / 3, px = Math.cos(a) * 1.125, pz = Math.sin(a) * 1.125;
    box(g, { x: px, y: 0, z: pz, w: 0.125, h: 1.75, d: 0.125, tile: TL.paint, c: Y });
    box(g, { x: Math.cos(a) * 0.9, y: 0.6, z: Math.sin(a) * 0.9, w: 0.375, h: 0.3125, d: 0.375, ry: -a, tile: TL.paint, c: lin(seatC[k % 3]) });
  }
  // 3 層圓屋頂：0.25 m 小格排出來，依角度分 8 區（磚頭色、奶油色交錯）；同一排同一色的格子合成一段
  [1.625, 1.125, 0.625].forEach((rad, L) => {
    const y = 1.75 + L * 0.3125;
    for (let n = -7; n < 7; n++) {
      const zc = (n + 0.5) * 0.25;
      let run = null;
      for (let m = -7; m <= 7; m++) {
        let s = -1;
        if (m < 7) { const xc = (m + 0.5) * 0.25; if (Math.hypot(xc, zc) <= rad) s = Math.floor(((Math.atan2(zc, xc) + Math.PI) / (Math.PI * 2)) * 8) % 2; }
        if (run && s !== run.s) { const x0 = run.m0 * 0.25, x1 = m * 0.25; box(g, { x: (x0 + x1) / 2, y, z: zc, w: x1 - x0, h: 0.3125, d: 0.25, tile: TL.paint, c: lin(run.s ? 0xFFF6DA : b) }); run = null; }
        if (s >= 0 && !run) run = { m0: m, s };
      }
    }
  });
  box(g, { x: 0, y: 1.75 + 3 * 0.3125, z: 0, w: 0.25, h: 0.25, d: 0.25, tile: TL.paint, c: Y });
  B.movers.push({ geo: g, x: 0, y: OY + 0.25, z: 0, type: 'spinY', speed: 0.4, kind: 'ride' });
  B.maxY = Math.max(B.maxY, OY + 0.25 + 2.94);
  ft.add('ride');
  if (size >= 2) {
    const rad = size >= 3 ? 1.6 : 1.1, cy = size >= 3 ? 3.0 : 2.6, wg = new Geo();
    for (let k = 0; k < 24; k++) { const a = k * Math.PI / 12; box(wg, { x: Math.cos(a) * rad, y: Math.sin(a) * rad - 0.09375, z: 0, w: 0.1875, h: 0.1875, d: 0.1875, tile: TL.paint, c: lin(k % 2 ? 0xFFF6DA : b) }); }
    for (let k = 0; k < 8; k++) {
      const a = k * Math.PI / 4;
      box(wg, { x: 0, y: 0, z: 0, w: 0.0625, h: rad - 0.02, d: 0.0625, rz: a, tile: TL.paint, c: lin(0xFFF6DA) });   // 輻條末端收在車廂裡
      box(wg, { x: Math.cos(a + Math.PI / 2) * rad, y: Math.sin(a + Math.PI / 2) * rad - 0.25, z: 0, w: 0.25, h: 0.25, d: 0.25, tile: TL.paint, c: Y });
    }
    box(wg, { x: 0, y: -0.125, z: 0, w: 0.25, h: 0.25, d: 0.3, tile: TL.paint, c: Y });
    B.movers.push({ geo: wg, x: 0, y: OY + cy, z: -1.6, type: 'spinZ', speed: 0.25, kind: 'ride' });
    // A 字腳（一段一段往內收）
    const segs = 4, hseg = cy / segs;
    for (const zz of [-1.42, -1.78]) for (const sx of [-1, 1]) for (let s = 0; s < segs; s++) bbox(B, { x: sx * (0.7 - s * 0.16), y: OY + s * hseg, z: zz, w: 0.125, h: hseg, d: 0.0625, tile: TL.paint, c: lin(0x8A94A6) }, 4);
    B.maxY = Math.max(B.maxY, OY + cy + rad + 0.2);
    ft.add('wheel');
  }
  if (size >= 3) {
    bbox(B, { x: 1.55, y: 0, z: 1.6, w: 0.75, h: 1.0, d: 0.75, tiles: [TL.wallBrick, TL.wallBrick, TL.paint, -1, TL.win, TL.wallBrick], cs: [lin(wallHex), lin(wallHex), lin(b), WHITE, WHITE, lin(wallHex)] }, 5);
    bprop(B, 1.55, 1.6, 0.75, 0.75);
    ft.add('booth');
  }
}

// ---------------- 地標 ----------------
const LM_DESIGN = {
  conv(B) {
    const wallT = lin(0xFFF8EC);
    foundation(B);
    groundFloor(B, wallT, { doorB: TL.gdoorConvB, doorT: TL.gdoorConvT, winB: TL.shopWinB_goods, winT: TL.shopWinT, sideWin: TL.win, backWin: TL.win });
    wallRow(B, 2, wallT);
    cornice(B, B.OY + 3, 0xE9DCC6);
    frontSign(B, '便利商店', 0x5B5FC7, B.OY + 2.0625);
    bbox(B, { x: -0.6, y: B.OY + 3.25, z: -0.6, w: 1.0, h: 0.75, d: 0.75, tiles: [TL.metal, TL.metal, TL.metal, -1, TL.fan, TL.metal], mode: 'fit' }, 4);
  },
  super(B) {
    const wallT = lin(0xFDF0D5), OY = B.OY;
    bbox(B, { x: 0, y: 0, z: 0, w: 4.0, h: OY, d: 3.25, tile: TL.stone, skip: [3] }, 0);
    for (let j = 0; j < 4; j++) for (let i = -2; i <= 1; i++) for (let k = -1; k <= 1; k++) {
      const t = brick6(), edgeI = i === -2 || i === 1;
      if (j < 2 && k === 1) t[4] = edgeI ? (j === 0 ? TL.shopWinB_goods : TL.shopWinT) : (j === 0 ? TL.gdoorSupB : TL.gdoorSupT);
      if ((j === 1 || j === 3) && k === 0) { if (i === 1) t[0] = TL.win; if (i === -2) t[1] = TL.win; }
      if (j === 3 && edgeI) { if (k === 1) t[4] = TL.win; if (k === -1) t[5] = TL.win; }
      bset(B, i, j, k, t, wallT);
    }
    cornice(B, OY + 4, 0xE3D3B0, 4.125, 3.375);
    frontSign(B, '超市', 0x3A9D5D, OY + 2.0625, 3.5, 0.875);
    for (const x of [1.2, 1.75]) {
      bbox(B, { x, y: 0.25, z: 1.87, w: 0.5, h: 0.375, d: 0.375, tile: TL.metal, mode: 'fit' }, 5);
      bbox(B, { x, y: 0.575, z: 1.66, w: 0.54, h: 0.0625, d: 0.0625, tile: TL.paint, c: lin(0xF28C28) }, 5);   // 把手比車身寬一點、高一點
      for (const [dx, dz] of [[-0.18, -0.12], [0.18, -0.12], [-0.18, 0.12], [0.18, 0.12]]) bbox(B, { x: x + dx, y: 0, z: 1.87 + dz, w: 0.125, h: 0.25, d: 0.125, tile: TL.paint, c: lin(0x5D6D7E), skip: [3] }, 5);
    }
    bprop(B, 1.475, 1.85, 1.05, 0.4);
    crateStack(B, -1.5, 1.9);
    bprop(B, -1.5, 1.9, 0.5, 0.5);
  },
  office(B) {
    const wallT = lin(0xE8EEF7), C = TL.concrete, OY = B.OY;
    foundation(B);
    for (let j = 0; j < 2; j++) for (let i = -1; i <= 1; i++) for (let k = -1; k <= 1; k++) {
      const t = all6(C);
      if (k === 1) t[4] = i === 0 ? (j === 0 ? TL.gdoorOffB : TL.gdoorOffT) : (j === 1 ? TL.winOffice : C);
      if (j === 1 && k === 0 && i !== 0) t[i > 0 ? 0 : 1] = TL.winOffice;
      if (j === 1 && k === -1 && i !== 0) t[5] = TL.winOffice;
      bset(B, i, j, k, t, wallT);
    }
    wallRow(B, 2, wallT, C);
    for (const j of [3, 5, 7]) {
      for (let i = -1; i <= 1; i++) for (let k = -1; k <= 1; k++) {
        const t = all6(C);
        if (i !== 0 && k === 1 && j === 7) t[4] = TL.winOffice;
        if (i !== 0 && k === -1) t[5] = TL.winOffice;
        if (k !== 0 && i === 1) t[0] = TL.winOffice;
        if (k !== 0 && i === -1) t[1] = TL.winOffice;
        bset(B, i, j, k, t, wallT);
      }
      wallRow(B, j + 1, wallT, C);
    }
    cornice(B, OY + 9, 0xB8C2D3);
    bbox(B, { x: 0, y: 2.0, z: 1.9, w: 1.75, h: 0.125, d: 0.8, tile: TL.paint, c: lin(0x6C7A96) }, 2);
    frontSign(B, '公司', 0x2E4A7A, OY + 2.0625, 1.75, 0.6875);
    // 上班燈牌底板（燈是另外的 InstancedMesh）
    bbox(B, { x: 0, y: 5.125 - 0.95, z: 1.53125, w: 2.6, h: 1.9, d: 0.0625, tile: TL.paint, c: lin(0x2E4A7A) }, 2);
    B.lamps = { y: 5.125, z: 1.5625 + 0.04 - 0.03 };
    const ry = OY + 9.25;
    for (const [dx, dz] of [[-0.3, -0.3], [0.3, -0.3], [-0.3, 0.3], [0.3, 0.3]]) bbox(B, { x: -0.6 + dx, y: ry, z: -0.5 + dz, w: 0.125, h: 0.5, d: 0.125, tile: TL.paint, c: lin(0x8E99A6) }, 4);
    bbox(B, { x: -0.6, y: ry + 0.5, z: -0.5, w: 1, h: 0.875, d: 1, tile: TL.metal, c: lin(0xB8C2D3) }, 4);
    bbox(B, { x: 0.9, y: ry, z: 0.6, w: 0.0625, h: 1.6, d: 0.0625, tile: TL.paint, c: lin(0x8E99A6), noH: true }, 4);
    bbox(B, { x: 0.9, y: ry + 1.6, z: 0.6, w: 0.1875, h: 0.1875, d: 0.1875, tile: TL.paint, c: lin(0xFFD166), noH: true }, 4);
  },
  home(B) {
    const wallT = lin(0xFFF4E0), OY = B.OY;
    foundation(B);
    for (let j = 0; j < 2; j++) for (let i = -1; i <= 1; i++) for (let k = -1; k <= 1; k++) {
      const t = brick6();
      if (k === 1) t[4] = i === 0 ? (j === 0 ? TL.doorB : TL.doorT) : (j === 1 ? TL.win : TL.wallBrick);
      if (j === 1 && k === 0 && i !== 0) t[i > 0 ? 0 : 1] = TL.win;
      if (j === 1 && k === -1 && i !== 0) t[5] = TL.win;
      bset(B, i, j, k, t, wallT);
    }
    const RC = lin(0xD9783A), y0 = OY + 2;
    [[1.875, 0], [1.375, 0.4375], [0.875, 0.875], [0.375, 1.3125]].forEach(([hd, dy], n) => {
      const side = n === 0 ? TL.roofEdge : TL.wallBrick, sc = n === 0 ? RC : wallT;
      bbox(B, { x: 0, y: y0 + dy, z: 0, w: 3.5, h: 0.4375, d: hd * 2, tiles: [side, side, TL.roofTile, TL.roofEdge, TL.roofTile, TL.roofTile], cs: [sc, sc, RC, RC, RC, RC] }, 3);
    });
    bbox(B, { x: 0.9, y: y0 + 0.875, z: -0.7, w: 0.5, h: 1.3, d: 0.5, tile: TL.wallBrick, c: lin(0xB86B3A), skip: [3] }, 4);
    for (const x of [-1.0, 1.0]) {
      bbox(B, { x, y: 0, z: 1.95, w: 0.5, h: 0.25, d: 0.375, tile: TL.leaf, c: lin(0x4FA35B), skip: [3] }, 5);
      bbox(B, { x: x - 0.12, y: 0.25, z: 1.95, w: 0.1875, h: 0.1875, d: 0.1875, tile: TL.paint, c: lin(0xFFD166) }, 5);
      bbox(B, { x: x + 0.14, y: 0.25, z: 1.98, w: 0.1875, h: 0.1875, d: 0.1875, tile: TL.paint, c: lin(0xFFF3B0) }, 5);
    }
    bbox(B, { x: 1.55, y: 0, z: 1.75, w: 0.0625, h: 0.9, d: 0.0625, tile: TL.paint, c: lin(0x8A5A3B), skip: [3] }, 5);
    bbox(B, { x: 1.55, y: 0.75, z: 1.8, w: 0.6, h: 0.45, d: 0.0625, tile: TL.plank, c: lin(0x6B4630) }, 5);
    bsign(B, '家', 0x8A5A3B, 0.5, 0.375, 1.55, 0.975, 1.8 + 0.0365);
    bprop(B, 1.55, 1.8, 0.6, 0.2);
  },
  post(B) {
    const wallT = lin(0xF3F7EF), OY = B.OY;
    foundation(B);
    groundFloor(B, wallT, { doorB: TL.doorB, doorT: TL.doorT, winB: TL.shopWinB_goods, winT: TL.shopWinT, sideWin: TL.win, backWin: TL.win });
    wallRow(B, 2, lin(0x6FA0E3));
    cornice(B, OY + 3, 0x3B7DD8);
    frontSign(B, '郵局', 0x3B7DD8, OY + 2.125, 2.25, 0.75);
    bbox(B, { x: 1.25, y: 0, z: 1.9, w: 0.5, h: 0.875, d: 0.5, tile: TL.paint, c: lin(0x3B7DD8), skip: [3] }, 5);
    bbox(B, { x: 1.25, y: 0.875, z: 1.9, w: 0.5625, h: 0.125, d: 0.5625, tile: TL.paint, c: lin(0x2F67B8) }, 5);
    bbox(B, { x: 1.25, y: 0.6, z: 2.155, w: 0.3, h: 0.0625, d: 0.02, tile: TL.paint, c: lin(0x1E3F70) }, 5);
    bprop(B, 1.25, 1.9, 0.5, 0.5);
  },
};

// ---------------- 建築紀錄：組幾何、招牌、會動的零件、碰撞 ----------------
function finishSteps(B, list, vox) {
  for (const s of list) if (s.e) s.key = s.j * 1000 + ringOrder(B, s.i, s.k, vox);
  list.sort((a, b) => (a.cat - b.cat) || (a.key - b.key) || (a.seq - b.seq));
  const geo = new Geo(), start = [], blocks = [];
  let nb = 0;
  const off = [B.ox, B.OY, -0.5];
  for (const s of list) {
    start.push(geo.i.length);
    if (s.e) { meshBlock(vox, geo, s.e, off); nb++; } else box(geo, s.o);
    blocks.push(nb);
  }
  start.push(geo.i.length);
  return { geo, start, blocks, steps: list, n: list.length, nb };
}
// local → world（FACE_RY：S 0、E π/2、W −π/2、N π）
function localRect(cx, cz, face, x, z, w, d) {
  const th = FACE_RY[face], c = Math.round(Math.cos(th)), s = Math.round(Math.sin(th));
  const xs = [], zs = [];
  for (const [px, pz] of [[x - w / 2, z - d / 2], [x + w / 2, z - d / 2], [x - w / 2, z + d / 2], [x + w / 2, z + d / 2]]) { xs.push(cx + px * c + pz * s); zs.push(cz - px * s + pz * c); }
  return { minx: Math.min(...xs), maxx: Math.max(...xs), minz: Math.min(...zs), maxz: Math.max(...zs) };
}
function makeBuildingRecord(id, kind, c, r, face, B, extra) {
  // [第 9 版] 棒球場的中心在四格中間（extra.center）
  const [cx, cz] = (extra && extra.center) || cellCenter(c, r);
  const main = finishSteps(B, B.steps, B.vox), gl = finishSteps(B, B.gsteps, B.gvox);
  const g = new THREE.Group();
  g.position.set(cx, 0, cz);
  g.rotation.y = FACE_RY[face];
  const mainMesh = geoMesh(main.geo, MAT.atlas, 'building');
  mainMesh.castShadow = true; mainMesh.receiveShadow = true;
  g.add(mainMesh);
  const rec = Object.assign({ id, kind, c, r, face, cx, cz, OY: B.OY, group: g, main: mainMesh, mainInfo: main, glassInfo: gl, glass: null, signs: [], movers: [], lamps: null, extras: [], features: [...B.features], props: [], zones: [], faded: false, cut: 1e4, fm: null, anim: [] }, extra || {});
  if (gl.n) { rec.glass = geoMesh(gl.geo, MAT.glass, 'glass'); rec.glass.renderOrder = 2; g.add(rec.glass); rec.extras.push(rec.glass); }
  for (const s of B.signs) {
    const m = makeSign(s.text, s.bg, s.w, s.h, { vertical: s.vertical, both: s.both, gap: s.gap, role: s.role, texW: s.texW, texH: s.texH });
    m.position.set(s.x, s.y, s.z);
    if (s.ry) m.rotation.y = s.ry;
    g.add(m);
    rec.signs.push(m); rec.extras.push(m);
  }
  for (const mv of B.movers) {
    const m = geoMesh(mv.geo, MAT.atlas, mv.kind || 'ride');
    m.position.set(mv.x, mv.y, mv.z);
    m.castShadow = true;
    m.userData.mover = mv;
    g.add(m);
    rec.movers.push(m); rec.extras.push(m);
  }
  if (B.lamps) {
    const lg = new THREE.BoxGeometry(0.24, 0.24, 0.06);
    const lm = tagMesh(new THREE.InstancedMesh(lg, MAT.lamp, 35), 'lamps');
    lm.userData.y = B.lamps.y; lm.userData.z = B.lamps.z; lm.userData.bottomY = B.lamps.y - 0.2;
    for (let i = 0; i < 35; i++) lm.setColorAt(i, setLinColor(TMP.c, 0x9DB3CF));
    g.add(lm);
    rec.lamps = lm; rec.extras.push(lm);
    W.lamps = lm;
  }
  // 高度：主 mesh 的頂（不算細於 0.1 m 的旗杆、天線）
  rec.height = Math.round(B.maxY * 1000) / 1000;
  rec.blocksTotal = main.nb + gl.nb;
  rec.stepsTotal = main.n + gl.n;
  rec.props = B.props.map(p => localRect(cx, cz, face, p.x, p.z, p.w, p.d));
  rec.zones = B.zones.map(zn => Object.assign(localRect(cx, cz, face, (zn.x0 + zn.x1) / 2, (zn.z0 + zn.z1) / 2, zn.x1 - zn.x0, zn.z1 - zn.z0), { h: zn.h }));
  const front = rec.signs.find(m => m.userData.signRole === 'front');
  rec.signText = front ? front.userData.signText : '';
  rec.signSize = front ? [front.userData.signW, front.userData.signH] : null;
  setProgressSteps(rec, main.n, true);
  return rec;
}
// 顯示前 n 步（主 mesh）；花房玻璃照同樣比例
function setProgressSteps(rec, n, extrasToo) {
  const M = rec.mainInfo, Gi = rec.glassInfo;
  n = clamp(Math.round(n), 0, M.n);
  rec.shownMain = n;
  rec.main.geometry.setDrawRange(0, M.start[n]);
  if (rec.glass) {
    const ng = M.n ? Math.round(n / M.n * Gi.n) : Gi.n;
    rec.shownGlass = ng;
    rec.glass.geometry.setDrawRange(0, Gi.start[ng]);
  } else rec.shownGlass = 0;
  if (extrasToo != null) setExtrasShown(rec, extrasToo);
}
function setExtrasShown(rec, on) {
  for (const m of rec.extras) { if (m === rec.glass) continue; m.userData.animHidden = !on; if (on) m.scale.set(1, 1, 1); syncExtra(rec, m); }
}
function recProgress(rec) { return rec.stepsTotal ? (rec.shownMain + rec.shownGlass) / rec.stepsTotal : 1; }
function recBlocks(rec) {
  const M = rec.mainInfo, Gi = rec.glassInfo;
  return (rec.shownMain ? M.blocks[rec.shownMain - 1] : 0) + (rec.shownGlass ? Gi.blocks[rec.shownGlass - 1] : 0);
}
function disposeRecord(rec) {
  for (const a of rec.anim) finishAnim(a);
  dropFadeMats(rec);
  rec.group.traverse(o => { if (o.isMesh && o.geometry) o.geometry.dispose(); });
  for (const m of rec.signs) releaseSign(m.userData.sign);
}
function buildLandmarks() {
  for (const L of LANDMARKS) {
    const B = newBuilder(0.125, L.id === 'super' ? 0 : -0.5);
    LM_DESIGN[L.id](B);
    const rec = makeBuildingRecord(L.id, 'landmark', L.c, L.r, L.face, B, { name: L.name });
    rec.colliderRect = { minx: L.x - L.sx / 2, maxx: L.x + L.sx / 2, minz: L.z - L.sz / 2, maxz: L.z + L.sz / 2 };
    rec.door = L.door;
    rec.floors = L.id === 'office' ? 4 : L.id === 'super' ? 2 : 1;
    scene.add(rec.group);
    landmarkVis[L.id] = rec;
  }
}
function updateLamps() {
  if (!W.lamps) return;
  const t = parseYmd(today()), y = t.getFullYear(), m = t.getMonth(), dm = daysInMonth(y, m);
  const set = new Set(state.workDays), ly = W.lamps.userData.y, lz = W.lamps.userData.z;
  lampState = [];
  for (let i = 0; i < 35; i++) {
    const on = i < dm && set.has(ymdOf(new Date(y, m, i + 1)));
    TMP.obj.position.set((i % 7 - 3) * 0.34, ly + (2 - ((i / 7) | 0)) * 0.34, lz);
    TMP.obj.rotation.set(0, 0, 0);
    TMP.obj.scale.setScalar(i < dm ? 1 : 0.0001);
    TMP.obj.updateMatrix();
    W.lamps.setMatrixAt(i, TMP.obj.matrix);
    W.lamps.setColorAt(i, setLinColor(TMP.c, on ? 0xFFD45E : 0x9DB3CF));
    if (i < dm) lampState.push(on);
  }
  W.lamps.instanceMatrix.needsUpdate = true;
  W.lamps.instanceColor.needsUpdate = true;
}

// ---------------- 店家 ----------------
function shopDoor(sh) { const bx = shopBox(sh); return doorPoint(bx.x, bx.z, sh.face, bx.s); }
function addShopVisual(sh) {
  const B = newBuilder(sh.cat === 'tax' ? 0.375 : 0.125, -0.5);
  if (sh.span === 2) designStadium(B, sh); else designShop(sh)(B);
  const bx = shopBox(sh);
  const rec = makeBuildingRecord(sh.id, 'shop', sh.c, sh.r, sh.face, B, { sh, size: sh.size, cat: sh.cat, name: sh.name, center: [bx.x, bx.z] });
  const s = bx.s;
  rec.colliderRect = { minx: rec.cx - s / 2, maxx: rec.cx + s / 2, minz: rec.cz - s / 2, maxz: rec.cz + s / 2 };
  rec.door = shopDoor(sh);
  rec.floors = sh.size;
  scene.add(rec.group);
  shopVis.set(sh.id, rec);
  return rec;
}
function removeShopVisual(id) {
  const v = shopVis.get(id);
  if (!v) return;
  scene.remove(v.group);
  disposeRecord(v);
  shopVis.delete(id);
}
function renameShopVisual(sh) {
  const v = shopVis.get(sh.id);
  if (!v) return;
  for (const m of v.signs) setSignText(m, m.userData.signRole === 'side' ? sideName(sh.name) : sh.name);
  v.name = sh.name;
  const front = v.signs.find(m => m.userData.signRole === 'front');
  v.signText = front ? front.userData.signText : sh.name;
}
function rebuildAllShops() {
  for (const id of [...shopVis.keys()]) removeShopVisual(id);
  for (const sh of state.shops) addShopVisual(sh);
  rebuildColliders();
  rebuildDecals();
}
// 蓋店、擴大營業之後：那格的地面（小地磚）、籬笆與角石、落地陰影
function afterShopChange(sh) {
  rebuildChunksFor(shopCells(sh));
  rebuildFence();
  rebuildDecals();
}
const PLAZA_PROPS = [
  ...[[-3.25, -3.25], [3.25, -3.25], [-3.25, 3.25], [3.25, 3.25]].map(([x, z]) => ({ minx: x - 0.5, maxx: x + 0.5, minz: z - 0.5, maxz: z + 0.5 })),
  ...[[-3.375, -1.75], [3.375, -1.75], [-3.375, 1.75], [3.375, 1.75]].map(([x, z]) => ({ minx: x - 0.25, maxx: x + 0.25, minz: z - 0.75, maxz: z + 0.75 })),
];
function allRecords() { return [...LANDMARKS.map(L => landmarkVis[L.id]).filter(Boolean), ...state.shops.map(sh => shopVis.get(sh.id)).filter(Boolean)]; }
function rebuildColliders() {
  colliders = [];
  stepZones = [];
  for (const L of LANDMARKS) colliders.push({ id: L.id, bid: L.id, minx: L.x - L.sx / 2, maxx: L.x + L.sx / 2, minz: L.z - L.sz / 2, maxz: L.z + L.sz / 2 });
  for (const sh of state.shops) {
    const { x, z, s } = shopBox(sh);
    colliders.push({ id: sh.id, bid: sh.id, minx: x - s / 2, maxx: x + s / 2, minz: z - s / 2, maxz: z + s / 2 });
  }
  for (const rec of allRecords()) {
    rec.props.forEach((p, n) => colliders.push(Object.assign({ id: rec.id + '#prop' + n, bid: rec.id, prop: true }, p)));
    for (const zn of rec.zones) stepZones.push(zn);
  }
  PLAZA_PROPS.forEach((p, n) => colliders.push(Object.assign({ id: 'plaza#prop' + n, bid: null, prop: true }, p)));
  rebuildOccluders();
  // [第 10 版] 在店裡：新算好的小鎮碰撞框先收著，走出來再換回去
  if (inShop) { inShop.townCols = colliders; colliders = inShop.cols; }
}

// ---------------- 遮擋淡化（剖開）：擋到主角的那一段換成半透明，上面沒擋到的部分照常畫 ----------------
// 淡化那段先畫深度、再畫一層半透明（只剩最前面一層，不會一層疊一層變花）；切開的高度對齊方塊層。
// 招牌、玻璃、燈牌、會轉的：在切線以下的先收起來，切線以上的照常顯示。
let occluders = [];
const towerRec = { id: 'tower', kind: 'tower', main: null, extras: [], group: null, faded: false, cut: 1e4, height: 0, OY: 0, fm: null, anim: [] };
function fadeMats(rec) {
  if (rec.fm && rec.fm.geo === rec.main.geometry) return rec.fm;
  dropFadeMats(rec);
  const below = new THREE.Plane(new THREE.Vector3(0, -1, 0), 1e4), above = new THREE.Plane(new THREE.Vector3(0, 1, 0), -1e4);
  const ghost = MAT.ghost.clone(); ghost.clippingPlanes = [below]; ghost.opacity = rec.height > 6 ? GHOST_OP_TALL : GHOST_OP;
  const depth = MAT.ghostDepth.clone(); depth.clippingPlanes = [below];
  const top = MAT.atlas.clone(); top.clippingPlanes = [above];
  const geo = rec.main.geometry;
  const dm = tagMesh(new THREE.Mesh(geo, depth), 'building'), tm = tagMesh(new THREE.Mesh(geo, top), 'building');
  dm.renderOrder = 9; tm.receiveShadow = true;
  for (const m of [dm, tm]) { m.userData.aux = true; m.visible = false; m.position.copy(rec.main.position); m.rotation.copy(rec.main.rotation); }
  (rec.group || scene).add(dm, tm);
  rec.fm = { geo, below, above, ghost, depth, top, dm, tm };
  return rec.fm;
}
function dropFadeMats(rec) {
  const fm = rec.fm;
  if (!fm) return;
  for (const m of [fm.dm, fm.tm]) if (m.parent) m.parent.remove(m);
  fm.ghost.dispose(); fm.depth.dispose(); fm.top.dispose();
  rec.fm = null;
}
// 附屬零件的底（世界座標 y）；淡化時切線以下的收起來
function extraBottom(m) {
  if (m.userData.bottomY == null) {
    if (m.scale.y < 0.5) return -1;
    if (!m.geometry.boundingBox) m.geometry.computeBoundingBox();
    m.updateWorldMatrix(true, false);
    TMP.box3.copy(m.geometry.boundingBox).applyMatrix4(m.matrixWorld);
    m.userData.bottomY = TMP.box3.min.y;
  }
  return m.userData.bottomY;
}
function syncExtra(rec, m) {
  m.visible = !m.userData.animHidden && !m.userData.lodHidden && (!rec.faded || extraBottom(m) >= rec.cut - 0.01);
}
function setFaded(rec, on, cut) {
  const c = on && cut != null && cut < rec.height - 0.05 ? cut : 1e4;
  if (on === rec.faded && (!on || c === rec.cut)) return;
  rec.faded = on;
  rec.cut = on ? c : 1e4;
  if (on) {
    const fm = fadeMats(rec);
    fm.below.constant = c; fm.above.constant = -c;
    rec.main.material = fm.ghost; rec.main.renderOrder = 10;
    fm.dm.visible = true; fm.tm.visible = c < 1e3;
  } else {
    rec.main.material = MAT.atlas; rec.main.renderOrder = 0;
    if (rec.fm) rec.fm.dm.visible = rec.fm.tm.visible = false;
  }
  for (const m of rec.extras) syncExtra(rec, m);
}
function rebuildOccluders() {
  for (const o of occluders) if (o.rec.faded) setFaded(o.rec, false);
  occluders = [];
  for (const rec of allRecords()) {
    const b = rec.colliderRect;
    occluders.push({ id: rec.id, rec, minx: b.minx, maxx: b.maxx, minz: b.minz, maxz: b.maxz, h: rec.height, get faded() { return this.rec.faded; } });
  }
  // 磚頭塔（花掉的磚頭多了會長高）也算：方台半徑 0.9，高到旗子
  occluders.push({ id: 'tower', rec: towerRec, minx: -0.9, maxx: 0.9, minz: -0.9, maxz: 0.9, get h() { return towerRec.height; }, get faded() { return towerRec.faded; } });
}
// 線段（a→b）穿過方框時，回傳進入的參數 t（0～1），沒穿過回傳 −1
function segEnter(ax, ay, az, bx2, by, bz, o) {
  let t0 = 0, t1 = 1;
  const d = [bx2 - ax, by - ay, bz - az], a = [ax, ay, az], mn = [o.minx, 0, o.minz], mx = [o.maxx, o.h, o.maxz];
  for (let k = 0; k < 3; k++) {
    if (Math.abs(d[k]) < 1e-9) { if (a[k] < mn[k] || a[k] > mx[k]) return -1; continue; }
    let u = (mn[k] - a[k]) / d[k], w = (mx[k] - a[k]) / d[k];
    if (u > w) { const q = u; u = w; w = q; }
    t0 = Math.max(t0, u); t1 = Math.min(t1, w);
    if (t0 > t1) return -1;
  }
  return t0;
}
function segHitsBox(ax, ay, az, bx2, by, bz, o) { return segEnter(ax, ay, az, bx2, by, bz, o) >= 0; }
// 判斷擋不擋：腳、胸口、頭三條線；切線高度：再加頭上 1 m（主角面前那家店的招牌那一帶）也要看得到
const OCC_Y = [0.15, 1.0, 1.7];
const OCC_CUT_Y = [0.15, 1.0, 1.9, 2.9];
function occlusionCut(o, cx, cy, cz, px, py, pz) {
  let top = -1;
  for (const y of OCC_CUT_Y) {
    const t = segEnter(cx, cy, cz, px, py + y, pz, o);
    if (t >= 0) top = Math.max(top, cy + (py + y - cy) * t);
  }
  const OY = o.rec.OY || 0;
  // 鏡頭比切線低時整棟淡化（從下面看得到切開的空心）
  if (top < 0 || cy < top + 1.2) return 1e4;
  return OY + Math.ceil(top + 0.3 - OY);
}
function updateOcclusion() {
  const fp = viewMode() === 'first';
  const c = camera.position, py = player.y || 0;
  for (const o of occluders) {
    let hit = false;
    if (!fp && o.rec.main) for (const y of OCC_Y) if (segHitsBox(c.x, c.y, c.z, player.x, y + py, player.z, o)) { hit = true; break; }
    if (hit) setFaded(o.rec, true, occlusionCut(o, c.x, c.y, c.z, player.x, py, player.z));
    else if (o.rec.faded) setFaded(o.rec, false);
  }
}
// 遠的店（離鏡頭 > 30 m）：轉角直立招牌、屋頂招牌先收起來（正面招牌照常），店很多時少畫一些
// 收起來的那幾張貼圖也先從顯示卡放掉（canvas 還在，再出現時自動重新上傳）；28～32 m 之間不切換，不會來回閃
const SIGN_LOD_D = 30, SIGN_LOD_BAND = 2;
function updateSignLod() {
  if (!camera) return;
  const cx = camera.position.x, cz = camera.position.z;
  for (const rec of shopVis.values()) {
    const d = Math.hypot(rec.cx - cx, rec.cz - cz);
    for (const m of rec.signs) {
      if (m.userData.signRole === 'front') continue;
      const was = !!m.userData.lodHidden, far = was ? d > SIGN_LOD_D - SIGN_LOD_BAND : d > SIGN_LOD_D + SIGN_LOD_BAND;
      if (was === far) continue;
      m.userData.lodHidden = far;
      syncExtra(rec, m);
      if (far && m.userData.sign && !signShownElsewhere(m.userData.sign)) m.userData.sign.tex.dispose();
    }
  }
}
function signShownElsewhere(entry) {
  for (const rec of shopVis.values()) for (const m of rec.signs) if (m.userData.sign === entry && m.visible) return true;
  return false;
}
// 一條視線會不會被其他建築（或磚頭塔）擋住；skip：不算的那一棟
function lineBlocked(ax, ay, az, bx2, by, bz, skip) {
  for (const o of occluders) {
    if (o.id === skip || !o.rec.main) continue;
    if (segHitsBox(ax, ay, az, bx2, by, bz, o)) return o.id;
  }
  return null;
}

// ---------------- 磚頭塔：切角的石台＋真的小磚塊，一層 4 塊排成風車形、上下層方向相反 ----------------
let towerSeq = [], towerAnims = [];
const TOWER_SLOTS = [[-0.1875, -0.375, 1], [0.375, -0.1875, 0], [0.1875, 0.375, 1], [-0.375, 0.1875, 0]];
function towerBrickBox(n, cat) {
  const L = (n / 4) | 0, q = n % 4, odd = L % 2 === 1, [sx, sz, alongX] = TOWER_SLOTS[q];
  const x = odd ? -sx : sx, y = 0.375 + 0.25 * L;
  return alongX ? { x, y, z: sz, w: 0.75, h: 0.25, d: 0.375, tile: TL['brick_' + cat], mode: 'fit' } : { x, y, z: sz, w: 0.375, h: 0.25, d: 0.75, tile: TL['brick_' + cat], mode: 'fit' };
}
function updateTower() {
  const seq = [];
  for (const c of BRICKS) for (let j = 0; j < state.spent[c.id] && seq.length < 80; j++) seq.push(c.id);
  const prevN = W.tower ? towerSeq.length : seq.length;
  for (const a of towerAnims.splice(0)) finishAnim(a);
  towerSeq = seq; towerCount = seq.length;
  const g = new Geo();
  [[2, 4], [1, 5], [0, 6], [0, 6], [0, 6], [1, 5], [2, 4]].forEach(([a, b], row) => box(g, { x: ((a + b + 1) / 2 - 3.5) * 0.25, y: 0, z: (row - 3) * 0.25, w: (b - a + 1) * 0.25, h: 0.375, d: 0.25, tile: TL.stone, skip: [3] }));
  const top = 0.375 + Math.ceil(seq.length / 4) * 0.25;
  box(g, { x: 0, y: 0.375, z: 0, w: 0.0625, h: top - 0.375 + 1.4, d: 0.0625, tile: TL.paint, c: lin(0xEDE6DC) });
  box(g, { x: 0.3125, y: top + 1.0, z: 0, w: 0.5625, h: 0.375, d: 0.0625, tile: TL.paint, c: lin(0xFFF6DA) });
  const start = [];
  seq.forEach((cat, n) => { start.push(g.i.length); box(g, towerBrickBox(n, cat)); });
  start.push(g.i.length);
  if (towerRec.faded) setFaded(towerRec, false);
  dropFadeMats(towerRec);
  if (W.tower) { scene.remove(W.tower); W.tower.geometry.dispose(); }
  W.tower = geoMesh(g, MAT.atlas, 'tower');
  W.tower.castShadow = true; W.tower.receiveShadow = true;
  scene.add(W.tower);
  if (!W.towerSign) {
    W.towerSign = makeSign('磚頭塔', 0xB5561A, 0.75, 0.25, { role: 'front' });
    W.towerSign.position.set(0, 0.1875, 0.875 + 0.006);
    scene.add(W.towerSign);
  }
  Object.assign(towerRec, { main: W.tower, extras: [W.towerSign], height: top + 1.4 });
  const newN = seq.length - prevN;
  if (newN <= 0 || reduceMotion()) return;
  // 新的磚從 +1.0 m 落到位置（每塊 0.25 s、間隔 0.08 s，最多 10 塊有動畫）
  const animN = Math.min(10, newN), firstAnim = seq.length - animN;
  let landed = firstAnim;
  W.tower.geometry.setDrawRange(0, start[firstAnim]);
  for (let k = 0; k < animN; k++) {
    const n = firstAnim + k, bg = new Geo();
    box(bg, Object.assign(towerBrickBox(n, seq[n]), { x: towerBrickBox(n, seq[n]).x }));
    const m = geoMesh(bg, MAT.atlas, 'fx');
    m.visible = false;
    scene.add(m);
    const mesh = W.tower;
    towerAnims.push(anim(0.25, p => { m.visible = true; m.position.y = 1.0 * (1 - p * p); }, () => {
      scene.remove(m); m.geometry.dispose();
      landed = Math.max(landed, n + 1);
      if (W.tower === mesh) mesh.geometry.setDrawRange(0, start[landed]);
    }, k * 0.08));
  }
}

// ---------------- 瞄準外框（方塊外框＋四角柱＋L 形角括號＋地面亮塊） ----------------
let markerGeo = null, markerKind = '', markerCell = -1, markerT0 = 0, markerY = 0;
const MARK_STYLE = {
  lot: { frame: 0xFFF6DA, post: 0xFFA43A, fill: 0xFFF3C4, fillOp: 0.30, dashed: false, h: 0.12 },
  claim: { frame: 0x3B82C4, post: 0x6FA8DC, fill: 0xCFE3F5, fillOp: 0.25, dashed: true, h: 0.12 },
  far: { frame: 0xD9D2C5, post: null, fill: null, fillOp: 0, dashed: false, h: 0.06 },
};
function frameGeo(st) {
  const g = new Geo(), s = 1.935, t = 0.13, E = lin(st.frame);
  const bar = (x, z, w, d) => box(g, { x, y: 0, z, w, h: st.h, d, tile: TL.white, c: E });
  if (!st.dashed) { bar(0, -s, 2 * s + t, t); bar(0, s, 2 * s + t, t); bar(-s, 0, t, 2 * s - t); bar(s, 0, t, 2 * s - t); }
  else for (const u of [-1.5, -0.5, 0.5, 1.5]) { bar(u, -s, 0.5, t); bar(u, s, 0.5, t); bar(-s, u, t, 0.5); bar(s, u, t, 0.5); }
  return g.build();
}
function postsGeo(st) {
  const g = new Geo(), s = 1.9, K = lin(st.post);
  for (const [sx, sz] of [[-1, -1], [1, -1], [-1, 1], [1, 1]]) {
    box(g, { x: sx * s, y: 0, z: sz * s, w: 0.2, h: 1.0, d: 0.2, tile: TL.white, c: K });
    box(g, { x: sx * (s - 0.3), y: 0.9, z: sz * s, w: 0.6, h: 0.14, d: 0.14, tile: TL.white, c: K });
    box(g, { x: sx * s, y: 0.9, z: sz * (s - 0.3), w: 0.14, h: 0.14, d: 0.6, tile: TL.white, c: K });
  }
  return g.build();
}
function buildMarker() {
  markerGeo = {};
  for (const k of Object.keys(MARK_STYLE)) markerGeo[k] = { frame: frameGeo(MARK_STYLE[k]), posts: MARK_STYLE[k].post ? postsGeo(MARK_STYLE[k]) : null };
  W.marker = tagMesh(new THREE.Mesh(markerGeo.lot.frame, MAT.markerFrame), 'marker');
  W.markerPosts = tagMesh(new THREE.Mesh(markerGeo.lot.posts, MAT.markerFrame), 'marker');
  W.markerFill = tagMesh(new THREE.Mesh(new THREE.PlaneGeometry(3.8, 3.8).rotateX(-Math.PI / 2), MAT.markerFill), 'marker-fill');
  for (const m of [W.marker, W.markerPosts, W.markerFill]) { m.visible = false; m.renderOrder = 2; scene.add(m); }
}
function updateMarker(t) {
  if (!W.marker) return;
  const kind = t && MARK_STYLE[t.kind] ? t.kind : '';
  if (!kind || curSheet) { W.marker.visible = W.markerPosts.visible = W.markerFill.visible = false; markerKind = ''; markerCell = -1; return; }
  if (kind === markerKind && t.i === markerCell && W.marker.visible) return;
  markerKind = kind; markerCell = t.i;
  const st = MARK_STYLE[kind], [x, z] = cellCenter(t.i % G, (t.i / G) | 0);
  W.marker.geometry = markerGeo[kind].frame;
  W.marker.position.set(x, 0.02, z);
  W.marker.visible = true;
  W.markerPosts.visible = !!st.post;
  if (st.post) { W.markerPosts.geometry = markerGeo[kind].posts; W.markerPosts.position.set(x, 0.02, z); }
  W.markerFill.visible = !!st.fill;
  if (st.fill) { setLinColor(MAT.markerFill.color, st.fill); W.markerFill.position.set(x, 0.025, z); }
  markerT0 = performance.now();
  tickMarker();
}
function tickMarker() {
  if (!W.marker || !W.marker.visible) return;
  const st = MARK_STYLE[markerKind] || MARK_STYLE.lot;
  const t = (performance.now() - markerT0) / 1000;
  if (reduceMotion()) { MAT.markerFrame.opacity = 0.85; markerY = 0; }
  else { MAT.markerFrame.opacity = 0.62 + 0.3 * (0.5 + 0.5 * Math.cos(t * Math.PI * 1.6)); markerY = 0.06 * Math.sin(t * Math.PI * 2 * 1.2); }
  MAT.markerFill.opacity = st.fillOp;
  if (W.markerPosts.visible) W.markerPosts.position.y = 0.02 + markerY;
}

// ---------------- 會動的零件（遊樂設施、碗的蒸氣） ----------------
function tickMovers(dt) {
  if (reduceMotion()) return;
  const t = performance.now() / 1000;
  for (const v of shopVis.values()) for (const m of v.movers) {
    const mv = m.userData.mover;
    if (mv.type === 'spinY') m.rotation.y += mv.speed * dt;
    else if (mv.type === 'spinZ') m.rotation.z += mv.speed * dt;
    else if (mv.type === 'steam') m.position.y = mv.y + 0.05 + 0.05 * Math.sin(t * Math.PI * 2 * 0.8);
  }
}
function resetMovers() { for (const v of shopVis.values()) for (const m of v.movers) { const mv = m.userData.mover; m.rotation.set(0, 0, 0); m.position.y = mv.y; } }

// ---------------- 特效：飛磚、灰塵、疊磚、鋪路、圈地 ----------------
const brickGeoCache = {};
function brickGeo(cat) {
  if (!brickGeoCache[cat]) { const g = new Geo(); box(g, { x: 0, y: -0.0625, z: 0, w: 0.25, h: 0.125, d: 0.1875, tile: TL['brick_' + cat], mode: 'fit' }); brickGeoCache[cat] = g.build(); }
  return brickGeoCache[cat];
}
let cubeGeo = null;
const smallCube = () => (cubeGeo || (cubeGeo = new THREE.BoxGeometry(1, 1, 1)));
// 第一人稱：眼睛往前看，到最近一面牆（碰撞框）的水平距離
function fpClearance() {
  const dx = -Math.sin(fpv.yaw), dz = -Math.cos(fpv.yaw);
  let best = 3;
  for (const b of colliders) {
    let t0 = 0, t1 = best;
    for (const [p, d, mn, mx] of [[player.x, dx, b.minx, b.maxx], [player.z, dz, b.minz, b.maxz]]) {
      if (Math.abs(d) < 1e-9) { if (p < mn || p > mx) { t0 = 1; t1 = 0; } continue; }
      let u = (mn - p) / d, w = (mx - p) / d;
      if (u > w) { const q = u; u = w; w = q; }
      t0 = Math.max(t0, u); t1 = Math.min(t1, w);
    }
    if (t0 <= t1 && t0 < best) best = t0;
  }
  return best;
}
// 背包（第一人稱：右手）在世界裡的位置；第一人稱的點跟著鏡頭，離牆太近時往眼睛這邊收
let fpDepth = 1;
function packPoint(out) {
  if (viewMode() === 'first' && camera) return out.set(0.26, -0.24, -0.55 * fpDepth).applyMatrix4(camera.matrixWorld);
  const s = Math.sin(player.yaw), c = Math.cos(player.yaw);
  return out.set(player.x + s * 0.32, (player.y || 0) + 0.85, player.z + c * 0.32);
}
function frontPoint(out) {
  if (viewMode() === 'first' && camera) return out.set(0, 0.16, -0.9 * fpDepth).applyMatrix4(camera.matrixWorld);
  const s = Math.sin(player.yaw), c = Math.cos(player.yaw);
  return out.set(player.x - s * 1.0, (player.y || 0) + 1.8, player.z - c * 1.0);
}
// 第一人稱的飛磚畫在最上層（跟右手同一輪），不會鑽進牆裡看不到
const OVERLAY_LAYER = 1;
function toOverlay(...ms) { if (viewMode() !== 'first') return false; for (const m of ms) m.layers.set(OVERLAY_LAYER); FX.overlay++; return true; }
// 一批小磚劃弧線飛過去：from/to 是 () => Vector3（可以跟著主角動）；每塊後面拖 3 顆奶黃小方塊
function flyBatch(cat, n, from, to, dur, gap, apex, opts) {
  opts = opts || {};
  const bricks = tagMesh(new THREE.InstancedMesh(brickGeo(cat), MAT.atlas, n), 'fx');
  const trails = tagMesh(new THREE.InstancedMesh(smallCube(), MAT.trail, n * 3), 'fx');
  bricks.frustumCulled = trails.frustumCulled = false;
  const ov = !!opts.overlay && toOverlay(bricks, trails), sc = ov ? 0.4 + 0.3 * fpDepth : 1;
  FX.live.add(bricks);
  for (let k = 0; k < n * 3; k++) trails.setColorAt(k, setLinColor(TMP.c, k % 2 ? 0xFFD166 : 0xFFF3C4));
  scene.add(bricks, trails);
  const A = new THREE.Vector3(), Bv = new THREE.Vector3(), Cv = new THREE.Vector3(), P = new THREE.Vector3();
  const total = dur + gap * (n - 1);
  let flying = n;
  FX.flying += n;
  const at = (t) => {
    from(A); to(Bv);
    Cv.set((A.x + Bv.x) / 2, 2 * (A.y + apex) - (A.y + Bv.y) / 2, (A.z + Bv.z) / 2);
    const u = 1 - t;
    return P.set(u * u * A.x + 2 * u * t * Cv.x + t * t * Bv.x, u * u * A.y + 2 * u * t * Cv.y + t * t * Bv.y, u * u * A.z + 2 * u * t * Cv.z + t * t * Bv.z);
  };
  const place = p => {
    const T = p * total;
    let still = 0;
    for (let k = 0; k < n; k++) {
      const t = (T - k * gap) / dur;
      if (t < 1) still++;
      const tc = clamp(t, 0, 1), vis = t > 0 && t < 1;
      at(tc);
      TMP.obj.position.copy(P); TMP.obj.rotation.set(tc * 5 + k, tc * 3, tc * 2); TMP.obj.scale.setScalar(vis ? sc : 0.0001); TMP.obj.updateMatrix();
      bricks.setMatrixAt(k, TMP.obj.matrix);
      for (let q = 0; q < 3; q++) {
        const tq = clamp(tc - (q + 1) * 0.07, 0, 1), sz = vis && tq > 0 ? sc * 0.0625 * (1 - q * 0.25) * (1 - tc * 0.5) : 0.0001;
        at(tq);
        TMP.obj.position.copy(P); TMP.obj.rotation.set(0, 0, 0); TMP.obj.scale.setScalar(sz); TMP.obj.updateMatrix();
        trails.setMatrixAt(k * 3 + q, TMP.obj.matrix);
      }
    }
    FX.flying += still - flying; flying = still;
    bricks.instanceMatrix.needsUpdate = true; trails.instanceMatrix.needsUpdate = true;
  };
  place(0);
  return anim(total, place, () => { FX.flying -= flying; flying = 0; if (ov) FX.overlay--; FX.live.delete(bricks); scene.remove(bricks, trails); bricks.dispose(); trails.dispose(); if (opts.done) opts.done(); });
}
// 記帳得到磚頭：小磚從主角前上方劃弧線飛進背包（只有零頭：4 顆小方塊繞一圈鑽進背包）
// 第一人稱：起點在眼睛前面（離牆近時往回收），弧線低一點，畫在最上層
function fxGain(cat, n) {
  FX.lastGain = { cat, n };
  if (!renderer || reduceMotion()) return;
  const fp = viewMode() === 'first';
  if (fp) fpDepth = clamp((fpClearance() - 0.2) / 0.9, 0.35, 1);
  if (n >= 1) { flyBatch(cat, Math.min(n, 6), v => frontPoint(v), v => packPoint(v), 0.55, 0.07, fp ? 0.18 : 0.6, { overlay: fp }); return; }
  const sw = tagMesh(new THREE.InstancedMesh(smallCube(), MAT.trail, 4), 'fx');
  sw.frustumCulled = false;
  const ov = fp && toOverlay(sw), R0 = fp ? 0.22 : 0.7, sc = fp ? 0.6 : 1;
  for (let k = 0; k < 4; k++) sw.setColorAt(k, setLinColor(TMP.c, k % 2 ? 0xFFD166 : 0xFFF3C4));
  scene.add(sw);
  FX.live.add(sw);
  const C = new THREE.Vector3();
  anim(0.5, p => {
    packPoint(C);
    for (let k = 0; k < 4; k++) {
      const a = p * Math.PI * 3 + k * Math.PI / 2, r = R0 * (1 - p);
      TMP.obj.position.set(C.x + Math.cos(a) * r, C.y + (fp ? 0.25 : 0.6) * (1 - p), C.z + Math.sin(a) * r);
      TMP.obj.rotation.set(0, 0, 0); TMP.obj.scale.setScalar(sc * 0.0625 * (1 - p * 0.6)); TMP.obj.updateMatrix();
      sw.setMatrixAt(k, TMP.obj.matrix);
    }
    sw.instanceMatrix.needsUpdate = true;
  }, () => { if (ov) FX.overlay--; FX.live.delete(sw); scene.remove(sw); sw.dispose(); });
}
// 測試用：現在飛在空中的小磚、小方塊（世界座標）
function fxSamples() {
  const out = [];
  for (const m of FX.live) {
    for (let k = 0; k < m.count; k++) {
      m.getMatrixAt(k, TMP.m4);
      TMP.p.setFromMatrixPosition(TMP.m4);
      TMP.s.setFromMatrixScale(TMP.m4);
      if (TMP.s.x > 0.001) out.push({ x: TMP.p.x, y: TMP.p.y, z: TMP.p.z, overlay: m.layers.mask === 1 << OVERLAY_LAYER });
    }
  }
  return out;
}
function dustAt(x, z, delay) {
  const d = tagMesh(new THREE.InstancedMesh(smallCube(), MAT.dust, 8), 'fx');
  d.frustumCulled = false; d.visible = false;
  setLinColor(MAT.dust.color, 0xFFF3DC);
  scene.add(d);
  FX.dust++;
  return anim(0.5, p => {
    d.visible = true;
    for (let k = 0; k < 8; k++) {
      const side = k % 4, t = ((k / 4) | 0) ? 0.45 : -0.45, e = 1.7;
      const px = side === 0 ? -e : side === 1 ? e : t * e, pz = side === 2 ? -e : side === 3 ? e : t * e;
      TMP.obj.position.set(x + px, 0.1 + p * 0.4, z + pz);
      TMP.obj.rotation.set(0, 0, 0); TMP.obj.scale.setScalar(Math.max(0.0001, 0.125 * (1 - p))); TMP.obj.updateMatrix();
      d.setMatrixAt(k, TMP.obj.matrix);
    }
    d.instanceMatrix.needsUpdate = true;
  }, () => { FX.dust--; scene.remove(d); d.dispose(); }, delay);
}
// 蓋好：0～0.45 s 飛磚，0.35 s 地基，0.35～1.25 s 一塊一塊疊，1.25～1.37 s 招牌長出來，1.25～1.75 s 灰塵
// 擴大營業：先停在舊的那幾層牆，0～0.3 s 飛磚到屋頂，0.3～1.1 s 疊新樓層與屋頂，1.1 s 招牌換新
function fxBuild(sh, rec, oldSize) {
  for (const a of rec.anim.splice(0)) finishAnim(a);
  if (reduceMotion()) { setProgressSteps(rec, rec.mainInfo.n, true); return; }
  const N = rec.mainInfo.n, steps = rec.mainInfo.steps;
  const { x: tx, z: tz } = shopBox(sh);
  const near = Math.hypot(player.x - tx, player.z - tz) <= 12;
  if (oldSize == null) {
    setProgressSteps(rec, 0, false);
    const nF = steps.filter(s => s.cat === 0).length;
    if (near) rec.anim.push(flyBatch(sh.cat, 3, v => packPoint(v), v => v.set(tx, 1.2, tz), 0.4, 0.025, 2.0));
    rec.anim.push(anim(1.25, p => {
      const t = p * 1.25;
      if (t < 0.35) setProgressSteps(rec, 0);
      else setProgressSteps(rec, p >= 1 ? N : nF + Math.floor((t - 0.35) / 0.9 * (N - nF)));
    }, () => setProgressSteps(rec, N)));
    for (const m of rec.extras) if (m !== rec.glass) m.scale.set(0.0001, 0.0001, 0.0001);
    rec.anim.push(anim(0.12, p => { setExtrasShown(rec, true); for (const m of rec.extras) if (m !== rec.glass) m.scale.setScalar(Math.max(0.0001, p)); }, () => setExtrasShown(rec, true), 1.25));
    rec.anim.push(dustAt(tx, tz, 1.25));
  } else {
    const oldTop = topJOf(oldSize);
    let n0 = 0;
    // 棒球場：規模 2 加的是分類 6、規模 3 加的是 7（前面都是原本就有的）
    if (sh.span === 2) { const lim = oldSize === 1 ? 6 : 7; while (n0 < N && steps[n0].cat < lim) n0++; }
    else while (n0 < N && (steps[n0].cat < 1 || (steps[n0].cat === 1 && (steps[n0].j == null || steps[n0].j < oldTop)))) n0++;
    setProgressSteps(rec, n0, false);
    if (near) rec.anim.push(flyBatch(sh.cat, Math.min(5, sh.span === 2 ? STADIUM_SIZES[sh.size].cost : SIZES[sh.size].cost), v => packPoint(v), v => v.set(tx, (oldSize * 2 + 1.5), tz), 0.26, 0.01, 1.2));
    rec.anim.push(anim(1.1, p => {
      const t = p * 1.1;
      setProgressSteps(rec, p >= 1 ? N : t < 0.3 ? n0 : n0 + Math.floor((t - 0.3) / 0.8 * (N - n0)));
    }, () => { setProgressSteps(rec, N); setExtrasShown(rec, true); }));
  }
}
// 鋪馬路：16 塊石板從靠近原本馬路的那一邊開始，一排一排落下
function fxRoad(i) {
  rebuildFence();
  if (reduceMotion()) { rebuildChunksFor([i]); return; }
  roadsAnimating.add(i);
  rebuildChunksFor([i]);
  roadsAnimating.delete(i);
  const c = i % G, r = (i / G) | 0, x0 = (c - 6) * CELL, z0 = (r - 6) * CELL;
  const from = neighborsOf(i).find(n => state.roads.includes(n.i) || PLAZA_SET.has(n.i));
  const f = from ? from.f : 'N';
  const order = [];
  for (let lx = 0; lx < 4; lx++) for (let lz = 0; lz < 4; lz++) {
    const row = f === 'N' ? lz : f === 'S' ? 3 - lz : f === 'W' ? lx : 3 - lx;
    const col = f === 'N' || f === 'S' ? lx : lz;
    order.push({ lx, lz, n: row * 4 + col });
  }
  order.sort((a, b) => a.n - b.n);
  const geo = new Geo(), ranges = [];
  for (const o of order) {
    const b = groundBlock(x0 + o.lx, z0 + o.lz), v0 = geo.vn;
    box(geo, { x: x0 + o.lx + 0.5, y: -0.0625 + 0.004, z: z0 + o.lz + 0.5, w: 1, h: 0.0625, d: 1, tiles: [TL.slab, TL.slab, b.t[2], -1, TL.slab, TL.slab] });
    // 頂面是第 3 個四邊形（+x、−x、+y）：照中線、斑馬線的方向重設 UV
    for (let q = 0; q < 4; q++) { const uv = tuv(b.t[2], q === 1 || q === 2 ? 1 : 0, q >= 2 ? 1 : 0, b.rot); geo.uv[(v0 + 8 + q) * 2] = uv[0]; geo.uv[(v0 + 8 + q) * 2 + 1] = uv[1]; }
    ranges.push([v0, geo.vn]);
  }
  const m = geoMesh(geo, MAT.atlas, 'road-anim');
  m.receiveShadow = true;
  scene.add(m);
  const pos = m.geometry.attributes.position, base = Float32Array.from(pos.array);
  anim(0.42, p => {
    const T = p * 0.42;
    ranges.forEach(([a, b], k) => {
      const q = clamp((T - k * 0.02) / 0.1, 0, 1), dy = 0.5 * (1 - q * q);
      for (let v = a; v < b; v++) pos.array[v * 3 + 1] = base[v * 3 + 1] + dy;
    });
    pos.needsUpdate = true;
  }, () => { scene.remove(m); m.geometry.dispose(); rebuildChunksFor([i]); });
}
// 圈地：頂面從主角站的那塊往外一圈一圈換成草皮；草叢、花、土丘縮掉；中間插一支小旗
function fxClaim(i) {
  rebuildFence();
  if (reduceMotion()) { rebuildChunksFor([i]); return; }
  const c = i % G, r = (i / G) | 0, x0 = (c - 6) * CELL, z0 = (r - 6) * CELL, [cx, cz] = cellCenter(c, r);
  claimPending.add(i);
  rebuildChunksFor([i]);
  const old = [];
  cellParts(i, old, { force: 'W' });
  const og = new Geo();
  for (const o of old) box(og, o);
  const shrink = geoMesh(og, MAT.atlas, 'claim-anim');
  scene.add(shrink);
  const plx = clamp(Math.floor(player.x - x0), 0, 3), plz = clamp(Math.floor(player.z - z0), 0, 3);
  const tiles = [];
  for (let lx = 0; lx < 4; lx++) for (let lz = 0; lz < 4; lz++) tiles.push({ lx, lz, d: Math.max(Math.abs(lx - plx), Math.abs(lz - plz)) });
  tiles.sort((a, b) => a.d - b.d);
  const gg = new Geo(), starts = [];
  for (const t of tiles) {
    starts.push(gg.i.length);
    const jit = km(0.965 + hash2(x0 + t.lx, z0 + t.lz, 7) * 0.07), tint = lin(0xFFFFFF, jit * km((c + r) % 2 ? 0.94 : 1));
    gg.quad([[x0 + t.lx, 0.003, z0 + t.lz + 1], [x0 + t.lx + 1, 0.003, z0 + t.lz + 1], [x0 + t.lx + 1, 0.003, z0 + t.lz], [x0 + t.lx, 0.003, z0 + t.lz]], [0, 1, 0],
      [tuv(TL.grass, 0, 0, 0), tuv(TL.grass, 1, 0, 0), tuv(TL.grass, 1, 1, 0), tuv(TL.grass, 0, 1, 0)], [tint, tint, tint, tint], false);
  }
  starts.push(gg.i.length);
  const grass = geoMesh(gg, MAT.atlas, 'claim-anim');
  grass.receiveShadow = true;
  grass.geometry.setDrawRange(0, 0);
  scene.add(grass);
  const maxD = tiles[tiles.length - 1].d;
  anim(0.5, p => {
    let n = 0;
    while (n < tiles.length && tiles[n].d <= p * (maxD + 1) - 0.0001) n++;
    grass.geometry.setDrawRange(0, starts[n]);
  }, () => {
    claimPending.delete(i);
    rebuildChunksFor([i]);
    scene.remove(grass); grass.geometry.dispose();
  });
  anim(0.3, p => { shrink.scale.y = Math.max(0.0001, 1 - p); }, () => { scene.remove(shrink); shrink.geometry.dispose(); });
  const fg = new Geo();
  box(fg, { x: cx, y: 0, z: cz, w: 0.125, h: 0.875, d: 0.125, tile: TL.trunk, c: lin(0xC9A27A), skip: [3] });
  box(fg, { x: cx + 0.21875, y: 0.6, z: cz, w: 0.3125, h: 0.25, d: 0.0625, tile: TL.paint, c: lin(0xF28C28) });
  const flag = geoMesh(fg, MAT.atlas, 'claim-anim');
  scene.add(flag);
  anim(0.6, p => { flag.scale.y = Math.min(1, p * 5); }, () => { scene.remove(flag); flag.geometry.dispose(); });
}

// ---------------- 建立整個世界 ----------------
function buildWorld() {
  buildSky();
  buildClouds();
  buildTerrain();
  rebuildFence();
  buildLandmarks();
  updateLamps();
  rebuildAllShops();
  updateTower();
}
