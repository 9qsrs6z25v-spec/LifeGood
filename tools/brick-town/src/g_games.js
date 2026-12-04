// =====================================================================
// [第 10 版段 3] 店裡的小遊戲：保齡球館打保齡球、棒球場打擊練習
// • 站到球道前面（保齡球）、本壘板旁邊（打擊練習）按空白鍵開始；Esc 或「不玩了」回到店裡走路。
// • 只是玩：不給磚頭、不改存檔、不留分數紀錄、不跟誰比；畫面上只有這一局。
// • 保齡球：A／D（或 ←／→）移站位，空白鍵定方向，再按一次照力道條出手；一局 5 格，照一般記分（全倒、補中有加分）。
// • 打擊練習：投球機亮燈後投球，球飛過來時按空白鍵揮棒；一輪 10 球，時機剛好會打到北牆上的「全壘打」看板。
// • 手機：點右下按鈕或點畫面（保齡球左右移用面板上的按鈕）。鏡頭固定在球道／打擊區後面；減少動態效果時鏡頭不跟著球跑。
// • 物理是簡化的：球、球瓶在平面上當成圓，倒下的球瓶當一根棍子（會推倒旁邊的）；固定 1/240 秒一步，
//   測試掛勾可以快轉（miniSim）、固定亂數（seed）。顏色只用藍、黃、綠、白、木頭色。
// =====================================================================
let mini = null;
const MG = {
  DT: 1 / 240,
  // 保齡球（公尺、公尺／秒）：球半徑、球瓶站著／躺著的半徑、球道半寬、溝的中心、質量
  RB: 0.1, RP: 0.055, RL: 0.065, LANE_HW: 0.525, GUT: 0.6, MB: 7, MP: 1.5, DECK_Y: 0.04,
  FRAMES: 5, AIM_MAX: 0.1, POS_MAX: 0.38,
  // 打擊：一輪幾球、揮棒全長幾秒、揮到正前方是全程的幾成、投球與打出去的重力
  PITCHES: 10, SW_T: 0.28, SW_C: 0.4, GP: 3.0, GH: 6.0,
};
function mgRng(seed) {
  let a = seed >>> 0;
  return () => { a = (a + 0x6D2B79F5) >>> 0; let t = a; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
}

// ---------------- 保齡球：規則與物理（純計算，不碰畫面） ----------------
// L：{ x 球道中心, z0 球瓶區後緣（再後面是坑）, z1 犯規線, deck 球瓶區前緣 }；北邊（−z）是球瓶
function bowlSpots(L) {
  const s = [];
  for (let r = 0; r < 4; r++) for (let c = 0; c <= r; c++) s.push([L.x + (c - r / 2) * 0.22, L.z0 + 0.35 + (3 - r) * 0.2]);
  return s;
}
function bowlRack(L) { return bowlSpots(L).map(([x, z], k) => ({ k, x, z, vx: 0, vz: 0, st: 'up', fall: 0, dx: 0, dz: -1, wobT: 0, gut: false })); }
const pinUp = p => p.st === 'up' || p.st === 'wob';
function bowlNew(L) { return { L, frames: [], fi: 0, pins: bowlRack(L), ball: null, upBefore: 10 }; }
function bowlLaunch(g, pos, aim, power) {
  const L = g.L, sp = 1.8 + 2.4 * clamp(power, 0, 1), a = clamp(aim, -0.3, 0.3);
  g.ball = { x: L.x + clamp(pos, -MG.POS_MAX, MG.POS_MAX), z: L.z1 - 0.05, vx: Math.sin(a) * sp, vz: -Math.cos(a) * sp, roll: 0, gut: false, on: true, t: 0, touched: false };
  g.upBefore = g.pins.filter(pinUp).length;
}
function bowlStep(g, h) {
  const L = g.L, B = g.ball;
  if (B && B.on) {
    B.t += h;
    const sp = Math.hypot(B.vx, B.vz);
    if (sp > 1e-6) { const ns = Math.max(0, sp - 0.12 * h); B.vx *= ns / sp; B.vz *= ns / sp; }
    B.x += B.vx * h; B.z += B.vz * h; B.roll += sp * h / MG.RB;
    if (!B.gut && Math.abs(B.x - L.x) > MG.LANE_HW) { B.gut = true; B.x = L.x + Math.sign(B.x - L.x) * MG.GUT; B.vx = 0; }
    if (B.z < L.z0 - 0.15 || sp < 0.05 || B.t > 8) B.on = false;
    if (!B.gut) for (const p of g.pins) if (p.st !== 'gone' && !p.gut) bowlHit(B, p);
  }
  for (const p of g.pins) bowlPin(L, p, h);
  const P = g.pins;
  for (let i = 0; i < P.length; i++) for (let j = i + 1; j < P.length; j++) bowlPair(P[i], P[j]);
}
// 球瓶被推：夠快就倒（往被推的方向），慢一點只是晃一下
function bowlKnock(p) {
  if (!pinUp(p)) return;
  const s = Math.hypot(p.vx, p.vz);
  if (s > 0.3) { p.st = 'fall'; p.fall = 0; p.dx = p.vx / s; p.dz = p.vz / s; }
  else if (s > 0.1 && p.st === 'up') { p.st = 'wob'; p.wobT = 0; p.dx = p.vx / s; p.dz = p.vz / s; }
}
function bowlHit(B, p) {
  const r = MG.RB + (pinUp(p) ? MG.RP : MG.RL);
  const dx = p.x - B.x, dz = p.z - B.z, d = Math.hypot(dx, dz);
  if (d >= r || d < 1e-6) return;
  const nx = dx / d, nz = dz / d, push = r - d;
  p.x += nx * push * 0.85; p.z += nz * push * 0.85; B.x -= nx * push * 0.15; B.z -= nz * push * 0.15;
  const rel = (B.vx - p.vx) * nx + (B.vz - p.vz) * nz;
  if (rel <= 0) return;
  const j = 1.55 * rel / (1 / MG.MB + 1 / MG.MP);
  B.vx -= j / MG.MB * nx; B.vz -= j / MG.MB * nz;
  p.vx += j / MG.MP * nx; p.vz += j / MG.MP * nz;
  B.touched = true;
  bowlKnock(p);
}
function bowlPin(L, p, h) {
  if (p.st === 'gone') return;
  const s = Math.hypot(p.vx, p.vz);
  if (s > 1e-6) { const ns = Math.max(0, s - (pinUp(p) ? 3.0 : 1.4) * h); p.vx *= ns / s; p.vz *= ns / s; }
  p.x += p.vx * h; p.z += p.vz * h;
  if (p.st === 'fall') { p.fall = Math.min(1, p.fall + h / 0.24); if (p.fall >= 1) p.st = 'down'; }
  else if (p.st === 'wob') { p.wobT += h; if (p.wobT >= 0.7) { p.st = 'up'; p.wobT = 0; } }
  // 滑進溝裡（站著的會倒）、掉進後面的坑
  if (!p.gut && Math.abs(p.x - L.x) > MG.LANE_HW + 0.02) {
    p.gut = true; p.x = L.x + Math.sign(p.x - L.x) * MG.GUT; p.vx = 0;
    if (pinUp(p)) { p.st = 'fall'; p.fall = 0; p.dx = 0; p.dz = p.vz > 0 ? 1 : -1; }
  }
  if (p.z < L.z0 - 0.04) { p.st = 'gone'; p.vx = p.vz = 0; }
  if (p.z > L.deck + 0.6) { p.z = L.deck + 0.6; p.vz = 0; }
}
function bowlPair(a, b) {
  if (a.st === 'gone' || b.st === 'gone' || a.gut || b.gut) return;
  const au = pinUp(a), bu = pinUp(b);
  if (au && bu && !a.vx && !a.vz && !b.vx && !b.vz) return;
  if (!au && bu) bowlStick(a, b); else if (au && !bu) bowlStick(b, a);
  const r = (au ? MG.RP : MG.RL) + (bu ? MG.RP : MG.RL);
  const dx = b.x - a.x, dz = b.z - a.z, d = Math.hypot(dx, dz);
  if (d >= r || d < 1e-6) return;
  const nx = dx / d, nz = dz / d, push = (r - d) / 2;
  a.x -= nx * push; a.z -= nz * push; b.x += nx * push; b.z += nz * push;
  const rel = (a.vx - b.vx) * nx + (a.vz - b.vz) * nz;
  if (rel <= 0) return;
  const j = 0.75 * rel;   // 一樣重、彈性 0.5
  a.vx -= j * nx; a.vz -= j * nz; b.vx += j * nx; b.vz += j * nz;
  bowlKnock(a); bowlKnock(b);
}
// 正在倒（或倒了還在滑）的球瓶：身體從底座往倒的方向伸出去，碰到站著的就把它推倒
function bowlStick(f, u) {
  const len = 0.3 * Math.sin(f.fall * Math.PI / 2);
  const force = f.st === 'fall' ? 1 : Math.min(1, Math.hypot(f.vx, f.vz) / 0.5);
  if (len < 0.05 || force < 0.25) return;
  const sx = f.dx * len, sz = f.dz * len;
  const t = clamp(((u.x - f.x) * sx + (u.z - f.z) * sz) / (len * len), 0, 1);
  const dx = u.x - (f.x + sx * t), dz = u.z - (f.z + sz * t), d = Math.hypot(dx, dz);
  if (d > MG.RP + 0.035) return;
  const nx = d > 1e-6 ? dx / d : f.dx, nz = d > 1e-6 ? dz / d : f.dz;
  const kx = f.dx * 0.6 + nx * 0.4, kz = f.dz * 0.6 + nz * 0.4, kl = Math.hypot(kx, kz) || 1;
  const sp = Math.max(Math.hypot(u.vx, u.vz), 0.35 + 0.35 * force);
  u.vx = kx / kl * sp; u.vz = kz / kl * sp;
  bowlKnock(u);
}
function bowlSettled(g) {
  if (g.ball && g.ball.on) return false;
  for (const p of g.pins) {
    if (p.st === 'fall' || p.st === 'wob') return false;
    if (p.st !== 'gone' && Math.hypot(p.vx, p.vz) > 0.03) return false;
  }
  return true;
}
const bowlCount = g => g.upBefore - g.pins.filter(pinUp).length;
// 記一球：這一格打完了沒、下一球要不要整排重擺、整局打完了沒（最後一格全倒、補中有加球）
function bowlRecord(g, n) {
  const N = MG.FRAMES, f = g.frames[g.fi] || (g.frames[g.fi] = []);
  f.push(n);
  let done = false, reset = false;
  if (g.fi < N - 1) done = f[0] === 10 || f.length === 2;
  else if (f.length === 1) reset = n === 10;
  else if (f.length === 2) { if (f[0] === 10) reset = f[1] === 10; else if (f[0] + f[1] === 10) reset = true; else done = true; }
  else done = true;
  if (done) { g.fi++; reset = true; }
  return { done, reset, over: g.fi >= N };
}
function bowlNextRack(g, reset) {
  if (reset) g.pins = bowlRack(g.L);
  else for (const p of g.pins) { if (!pinUp(p)) p.st = 'gone'; else p.st = 'up'; p.vx = p.vz = 0; p.wobT = 0; }
  g.ball = null;
}
// 每一格累計分數（還要等下一球加分的格子先空著）
function bowlScore(frames) {
  const N = MG.FRAMES, rolls = [].concat(...frames), cum = [];
  let i = 0, total = 0, open = true;
  for (let f = 0; f < N; f++) {
    const fr = frames[f] || [];
    let s = null;
    if (open) {
      if (f < N - 1) {
        if (fr[0] === 10) { if (rolls.length >= i + 3) s = 10 + rolls[i + 1] + rolls[i + 2]; i += 1; }
        else if (fr.length === 2) { if (fr[0] + fr[1] === 10) { if (rolls.length >= i + 3) s = 10 + rolls[i + 2]; } else s = fr[0] + fr[1]; i += 2; }
      } else if (fr.length === 3 || (fr.length === 2 && fr[0] + fr[1] < 10)) s = fr.reduce((a, b) => a + b, 0);
    }
    if (s == null) open = false; else total += s;
    cum.push(s == null ? null : total);
  }
  return { cum, total };
}
// 記分板上的記號：X 全倒、/ 補中、- 一支都沒倒
function bowlMarks(fr, last) {
  const m = [];
  for (let k = 0; k < fr.length; k++) {
    const n = fr[k], fresh = k === 0 || (last && (m[k - 1] === 'X' || m[k - 1] === '/'));
    if (fresh) m.push(n === 10 ? 'X' : n === 0 ? '-' : String(n));
    else m.push(fr[k - 1] + n === 10 ? '/' : n === 0 ? '-' : String(n));
  }
  return m;
}

// ---------------- 打擊練習：投球、揮棒時機、打出去的球（純計算） ----------------
// C：{ x 打擊區中心, hz 本壘板, mz 投球機, sz 護網, tx ty tw th 全壘打看板, hw hd 房間半寬半深 }；北邊（−z）是投球機
const PITCH_KINDS = [['慢速球', 1.0], ['直球', 0.86], ['快速直球', 0.74]];
function batNew(C, rng) { return { C, rng, n: 0, hits: 0, homers: 0, log: [] }; }
function batPitch(g) {
  const C = g.C, k = PITCH_KINDS[Math.min(2, Math.floor(g.rng() * 3))];
  const y0 = 1.05, z0 = C.mz + 0.15, y1 = 0.78 + g.rng() * 0.2, x1 = C.x + (g.rng() - 0.5) * 0.1, tf = k[1];
  return { name: k[0], tf, t: 0, x: C.x, y: y0, z: z0, vx: (x1 - C.x) / tf, vy: (y1 - y0 + 0.5 * MG.GP * tf * tf) / tf, vz: (C.hz - z0) / tf, zc: C.hz - 0.1, homer: false, wall: false };
}
function batPitchStep(b, h) { b.t += h; b.vy -= MG.GP * h; b.x += b.vx * h; b.y += b.vy * h; b.z += b.vz * h; }
// 揮到正前方那一刻：球已經過了理想的點（正，晚揮）或還沒到（負，早揮）幾秒
const batTiming = b => (b.z - b.zc) / b.vz;
function batJudge(e) {
  const a = Math.abs(e);
  return a <= 0.035 ? 'homer' : a <= 0.07 ? 'hit' : a <= 0.09 ? 'grounder' : a <= 0.12 ? 'foul' : 'miss';
}
// 打出去：全壘打瞄準看板；早揮往左（−x）拉、晚揮往右推
function batLaunch(g, b, kind, e) {
  const C = g.C;
  if (kind === 'homer') {
    const T = 0.5 + (C.hz + C.hd) * 0.02, tx = C.tx + (g.rng() - 0.5) * 0.3, ty = C.ty + (g.rng() - 0.5) * 0.12, tz = -C.hd + 0.1;
    b.vx = (tx - b.x) / T; b.vz = (tz - b.z) / T; b.vy = (ty - b.y + 0.5 * MG.GH * T * T) / T;
    return;
  }
  let sp = 10, up = 0.18 + g.rng() * 0.12, dir = clamp(e * 7, -0.55, 0.55);
  if (kind === 'grounder') { sp = 6.5; up = -0.12; }
  else if (kind === 'foul') { sp = 7.5; up = 0.35; dir = e < 0 ? -1.25 : 1.25; }
  b.vx = Math.sin(dir) * Math.cos(up) * sp; b.vz = -Math.cos(dir) * Math.cos(up) * sp; b.vy = Math.sin(up) * sp;
}
function batLog(g, k) {
  g.log[g.n] = k;
  if (k === 'homer') { g.homers++; g.hits++; } else if (k === 'hit') g.hits++;
}
function batFly(g, b, h) {
  const C = g.C, hw = C.hw - 0.05, hd = C.hd - 0.05, pz = b.z;
  b.vy -= MG.GH * h; b.x += b.vx * h; b.y += b.vy * h; b.z += b.vz * h;
  if (b.z < -hd) {
    if (!b.wall && Math.abs(b.x - C.tx) < C.tw / 2 + 0.06 && Math.abs(b.y - C.ty) < C.th / 2 + 0.06) b.homer = true;
    b.wall = true; b.z = -hd; b.vz = Math.abs(b.vz) * 0.25; b.vx *= 0.6;
  }
  if (b.z > hd) { b.z = hd; b.vz = -Math.abs(b.vz) * 0.25; }
  if (b.x > hw) { b.x = hw; b.vx = -Math.abs(b.vx) * 0.3; } else if (b.x < -hw) { b.x = -hw; b.vx = Math.abs(b.vx) * 0.3; }
  if (b.y > IN.H - 0.08) { b.y = IN.H - 0.08; b.vy = -Math.abs(b.vy) * 0.3; }
  // 投球機前面的護網擋得住（洞口很小，打回去的球都算擋住）
  if ((pz - C.sz) * (b.z - C.sz) <= 0 && Math.abs(b.x - C.x) < 0.65 && b.y < 1.6) { b.z = C.sz + (pz > C.sz ? 0.04 : -0.04); b.vz = -b.vz * 0.3; }
  if (b.y < 0.05) {
    b.y = 0.05;
    if (b.vy < -0.4) { b.vy = -b.vy * 0.38; b.vx *= 0.82; b.vz *= 0.82; }
    else { b.vy = 0; const s = Math.hypot(b.vx, b.vz); if (s > 1e-6) { const ns = Math.max(0, s - 2.5 * h); b.vx *= ns / s; b.vz *= ns / s; } }
  }
}
const batResting = b => b.y <= 0.051 && Math.abs(b.vy) < 1e-6 && Math.hypot(b.vx, b.vz) < 0.05;
// 揮棒的樣子：s＝0 準備（球棒在後肩上），SW_C 揮到正前方，1 收棒
// 主角面向東（本壘板）：fwd 往東、side 往南（右肩那邊）、y 高度是握棒的位置
const BAT_KEYS = [
  { yaw: -2.6, tilt: 1.15, body: 0, fwd: 0.05, side: 0.22, y: 1.3 },     // 準備：球棒在右肩上、往後上方
  { yaw: 0, tilt: -0.05, body: 0.45, fwd: 0.28, side: 0, y: 1.0 },       // 揮到正前方（本壘板上面）
  { yaw: 2.3, tilt: 0.9, body: 0.9, fwd: 0.1, side: -0.2, y: 1.3 },      // 收棒：繞到左肩
];
function batSwingCurve(s) {
  const c = MG.SW_C, a = s <= c ? BAT_KEYS[0] : BAT_KEYS[1], b = s <= c ? BAT_KEYS[1] : BAT_KEYS[2];
  const u = s <= c ? s / c : (s - c) / (1 - c), e = s <= c ? u * u : 1 - (1 - u) * (1 - u), o = {};
  for (const k in a) o[k] = a[k] + (b[k] - a[k]) * e;
  return o;
}

// ---------------- 畫面零件（第一次用到才做；同一份幾何大家共用） ----------------
const MGX = { pin: null, ball: null, ballMat: null, base: null, baseMat: null };
function mgShared() {
  if (MGX.pin) return MGX;
  const pg = new Geo();
  inPinShape(pg, 0, 0, 0);
  MGX.pin = pg.build();
  MGX.ball = new THREE.IcosahedronGeometry(MG.RB, 1);
  MGX.ballMat = new THREE.MeshLambertMaterial({ flatShading: true });
  setLinColor(MGX.ballMat.color, 0x7E57C2);
  MGX.base = new THREE.IcosahedronGeometry(0.045, 1);
  MGX.baseMat = new THREE.MeshLambertMaterial({ flatShading: true });
  setLinColor(MGX.baseMat.color, 0xFFFFFF);
  return MGX;
}
function mgMesh(m, geo, mat, shared) {
  const o = tagMesh(new THREE.Mesh(geo, mat), 'mini');
  o.castShadow = true;
  if (shared) o.userData.shared = true;
  m.S.group.add(o);
  m.objs.push(o);
  return o;
}
function mgGeoMesh(m, fill, mat) { const g = new Geo(); fill(g); return mgMesh(m, g.build(), mat || MAT.atlas, false); }

// ---------------- 開始、結束 ----------------
function startMini(kind, k, opt) {
  const S = inShop;
  if (!S || mini || curSheet || !renderer) return false;
  opt = opt || {};
  const seed = opt.seed != null ? Number(opt.seed) >>> 0 : (Date.now() ^ 0x5BD1E995) >>> 0;
  const m = { kind, S, k, ph: '', t: 0, objs: [], hidden: [], msg: '', frozen: false, acc: 0, camInit: false, camLook: null, hud: null, seed };
  mgShared();
  if (kind === 'bowling' && S.lanes && S.lanes[k]) bowlOpen(m, S.lanes[k]);
  else if (kind === 'batting' && S.cages && S.cages[k]) batOpen(m, S.cages[k], mgRng(seed));
  else return false;
  mini = m;
  clearInput();
  player.vx = player.vz = 0; player.moving = false; player.swing = 0;
  player.legL.rotation.x = player.legR.rotation.x = 0;
  root.classList.add('mini-on');
  miniHudBuild(m);
  applyViewVisibility();
  miniSync(m);
  updateCamera(0, true);
  insideTick();
  lastPromptKey = '#'; updateTarget();
  beep(SND.tick);
  return true;
}
function endMini(quiet) {
  const m = mini;
  if (!m) return false;
  mini = null;
  for (const o of m.objs) { if (o.parent) o.parent.remove(o); if (!o.userData.shared && o.geometry) o.geometry.dispose(); }
  for (const o of m.hidden) o.visible = true;
  if (m.hud) { m.hud.root.remove(); m.hud.meter.remove(); if (m.hud.moves) m.hud.moves.remove(); }
  root.classList.remove('mini-on');
  player.armL.rotation.set(0, 0, 0); player.armR.rotation.set(0, 0, 0); player.bob.position.y = 0;
  if (inShop) {
    player.x = m.spot[0]; player.z = m.spot[1]; player.yaw = m.spotYaw; player.vx = player.vz = 0;
    pushOut();
    fpv.yaw = player.yaw; fpv.pitch = FP_PITCH;
  }
  applyViewVisibility(); syncPlayerMesh();
  if (camera) updateCamera(0, true);
  if (curSheet && curSheet.kind === 'mini-end') closeSheet();
  lastPromptKey = '#';
  if (!curSheet) updateTarget();
  if (!quiet) beep(SND.tick);
  return true;
}
function miniRestart() {
  const m = mini;
  if (!m) return false;
  const kind = m.kind, k = m.k, seed = (m.seed + 0x9E3779B9) >>> 0;
  endMini(true);
  return startMini(kind, k, { seed });
}

// ---------------- 保齡球：控制、畫面 ----------------
function bowlOpen(m, L) {
  m.L = L; m.g = bowlNew(L); m.ph = 'aim'; m.pos = 0; m.aim = 0; m.aimT = 0; m.power = 0; m.powT = 0; m.fixAim = null; m.fixPow = null;
  m.spot = [L.x, L.z1 + 0.3]; m.spotYaw = 0;
  // 這條球道原本的（不會動的）球瓶先藏起來，換成會動的
  const st = m.S.extras && m.S.extras['pins' + L.k];
  if (st) { st.visible = false; m.hidden.push(st); }
  const X = MGX;
  m.pinObjs = [];
  for (let k = 0; k < 10; k++) m.pinObjs.push(mgMesh(m, X.pin, MAT.atlas, true));
  m.ballObj = mgMesh(m, X.ball, X.ballMat, true);
  m.ballSeen = null;
  m.arrow = mgGeoMesh(m, g => {
    for (let k = 0; k < 5; k++) box(g, { x: 0, y: 0, z: -0.25 - k * 0.22, w: 0.05, h: 0.012, d: 0.1, tile: TL.white, c: lin(0xF2C14E) });
    box(g, { x: 0, y: 0, z: -1.42, w: 0.16, h: 0.012, d: 0.1, tile: TL.white, c: lin(0xF2C14E) });
    box(g, { x: 0, y: 0, z: -1.52, w: 0.08, h: 0.012, d: 0.1, tile: TL.white, c: lin(0xF2C14E) });
  }, MAT.glow);
  m.arrow.castShadow = false;
}
function bowlTick(m, h) {
  const g = m.g;
  m.t += h;
  if (m.ph === 'aim') {
    m.aimT += h;
    m.aim = m.fixAim != null ? m.fixAim : MG.AIM_MAX * Math.sin(m.aimT * Math.PI * 2 / 2.4);
    const mv = (keys.has('KeyD') || keys.has('ArrowRight') ? 1 : 0) - (keys.has('KeyA') || keys.has('ArrowLeft') ? 1 : 0);
    if (mv) m.pos = clamp(m.pos + mv * 0.7 * h, -MG.POS_MAX, MG.POS_MAX);
  } else if (m.ph === 'power') {
    m.powT += h;
    m.power = m.fixPow != null ? m.fixPow : 0.5 - 0.5 * Math.cos(m.powT * Math.PI * 2 / 1.5);
  } else if (m.ph === 'throw') {
    if (m.t >= 0.34) { bowlLaunch(g, m.pos, m.aim, m.power); m.ph = 'roll'; m.t = 0; }
  } else if (m.ph === 'roll') {
    bowlStep(g, h);
    if (g.ball.touched && !m.crash) { m.crash = true; beep(SND.pins); }
    if (!g.ball.on) { m.ph = 'settle'; m.t = 0; }
  } else if (m.ph === 'settle') {
    bowlStep(g, h);
    if ((m.t > 0.5 && bowlSettled(g)) || m.t > 3) {
      const n = bowlCount(g), up = g.upBefore, gut = !!(g.ball && g.ball.gut);
      m.lastFi = g.fi;
      m.rec = bowlRecord(g, n);
      m.lastBall = g.frames[m.lastFi].length;
      m.msg = n === 10 && up === 10 ? '全倒！' : n > 0 && n === up ? '補中！' : n === 0 ? (gut ? '這球滑進溝裡了' : '這球沒有碰到球瓶') : '倒了 ' + n + ' 支';
      if (n === up && n > 0) beep(SND.strike);
      m.ph = 'result'; m.t = 0;
    }
  } else if (m.ph === 'result') {
    if (m.t > 1.4) {
      if (m.rec.over) { m.ph = 'done'; m.t = 0; miniEndCard(m); }
      else { bowlNextRack(g, m.rec.reset); m.ph = 'aim'; m.t = 0; m.aimT = 0; m.msg = ''; m.crash = false; }
    }
  }
}
function bowlAct(m) {
  if (m.ph === 'aim') { if (m.fixAim != null) m.aim = m.fixAim; m.ph = 'power'; m.t = 0; m.powT = 0; m.power = m.fixPow != null ? m.fixPow : 0; beep(SND.tick); return true; }
  if (m.ph === 'power') { m.ph = 'throw'; m.t = 0; m.msg = ''; return true; }
  return false;
}
// 主角姿勢（站在犯規線後面、右手拿球）；回傳手的位置
function bowlPose(m) {
  const L = m.L, bx = L.x + m.pos;
  let arm = 0.15, step = 0, crouch = 0;
  if (m.ph === 'throw') {
    const s = clamp(m.t / 0.34, 0, 1);
    arm = s < 0.45 ? 0.15 + 0.85 * (s / 0.45) : 1.0 - 2.1 * ((s - 0.45) / 0.55);
    step = 0.3 * s; crouch = 0.18 * Math.sin(Math.PI * s);
  } else if (m.ph === 'roll') { arm = -1.1 * Math.max(0, 1 - m.t / 0.9); step = 0.3; }
  else if (m.ph === 'settle' || m.ph === 'result' || m.ph === 'done') { arm = 0; step = 0.3; }
  player.x = bx - 0.34; player.z = L.z1 + 0.42 - step; player.y = 0; player.yaw = 0;
  player.armL.rotation.set(arm, 0, 0); player.armR.rotation.set(-arm * 0.35, 0, 0);
  player.bob.position.y = -crouch;
  syncPlayerMesh();
  return [player.x + 0.34, 1.0 - crouch - 0.44 * Math.cos(arm) - 0.1, player.z + 0.44 * Math.sin(arm)];
}
function bowlSync(m) {
  const g = m.g, L = m.L, rm = reduceMotion();
  const hand = bowlPose(m);
  for (let k = 0; k < 10; k++) {
    const p = g.pins[k], o = m.pinObjs[k];
    if (!p || p.st === 'gone') { o.visible = false; continue; }
    o.visible = true;
    const ang = p.st === 'fall' ? (Math.PI / 2) * p.fall * p.fall : p.st === 'down' ? Math.PI / 2 : p.st === 'wob' && !rm ? 0.14 * Math.sin(p.wobT * 22) * (1 - p.wobT / 0.7) : 0;
    o.position.set(p.x, MG.DECK_Y + 0.056 * Math.abs(Math.sin(ang)) - (p.gut ? 0.035 : 0), p.z);
    if (ang) { TMP.v3.set(p.dz, 0, -p.dx).normalize(); o.quaternion.setFromAxisAngle(TMP.v3, ang); } else o.quaternion.identity();
  }
  const bo = m.ballObj, B = g.ball, ready = [L.x + m.pos, MG.DECK_Y + MG.RB, L.z1 - 0.05];
  let x, y, z;
  if (m.ph === 'aim' || m.ph === 'power') [x, y, z] = hand;
  else if (m.ph === 'throw') {
    const s = clamp(m.t / 0.34, 0, 1);
    if (s < 0.75) [x, y, z] = hand;
    else { if (!m.relFrom) m.relFrom = hand.slice(); const u = (s - 0.75) / 0.25; x = m.relFrom[0] + (ready[0] - m.relFrom[0]) * u; y = m.relFrom[1] + (ready[1] - m.relFrom[1]) * u; z = m.relFrom[2] + (ready[2] - m.relFrom[2]) * u; }
  } else if (B) {
    x = B.x; z = B.z; y = MG.DECK_Y + MG.RB - (B.gut ? 0.06 : 0) - (B.z < L.z0 ? Math.min(0.35, (L.z0 - B.z) * 2.5) : 0);
  }
  if (m.ph !== 'throw') m.relFrom = null;
  bo.visible = x != null && !(B && !B.on && B.z < L.z0 - 0.1 && m.ph !== 'throw');
  if (x != null) {
    // 滾動：照這次移動的距離轉（軸＝上 × 前進方向）
    if (m.ballSeen && B && (m.ph === 'roll' || m.ph === 'settle')) {
      const dx = x - m.ballSeen[0], dz = z - m.ballSeen[1], d = Math.hypot(dx, dz);
      if (d > 1e-5 && d < 1) { TMP.v3.set(dz / d, 0, -dx / d); TMP.q.setFromAxisAngle(TMP.v3, d / MG.RB); bo.quaternion.premultiply(TMP.q); }
    }
    bo.position.set(x, y, z);
    m.ballSeen = [x, z];
  }
  const showArrow = m.ph === 'aim' || m.ph === 'power';
  m.arrow.visible = showArrow;
  if (showArrow) { m.arrow.position.set(L.x + m.pos, MG.DECK_Y + 0.006, L.z1 - 0.1); m.arrow.rotation.set(0, -m.aim, 0); }
}

// ---------------- 打擊練習：控制、畫面 ----------------
function batOpen(m, C, rng) {
  m.C = C; m.g = batNew(C, rng); m.ph = 'wait'; m.ball = null; m.swing = -1; m.hold = 0; m.judged = false; m.res = null; m.light = false; m.flashT = -1; m.judge = false;
  m.spot = [C.x - 0.62, C.hz + 0.3]; m.spotYaw = 0;
  m.bat = mgGeoMesh(m, g => {
    box(g, { x: 0.075, y: -0.026, z: 0, w: 0.03, h: 0.052, d: 0.052, tile: TL.paint, c: lin(0x3A2E25) });
    box(g, { x: 0.21, y: -0.018, z: 0, w: 0.24, h: 0.036, d: 0.036, tile: TL.paint, c: lin(0x3A2E25) });
    box(g, { x: 0.57, y: -0.03, z: 0, w: 0.48, h: 0.06, d: 0.06, tile: TL.plank, c: lin(0xD9B07A) });
  });
  m.ballObj = mgMesh(m, MGX.base, MGX.baseMat, true);
  m.ballObj.visible = false;
  // 投球機上面的燈（亮了＝要投了）、全壘打看板的亮框
  m.lamp = mgGeoMesh(m, g => box(g, { x: C.x, y: 1.4, z: C.mz, w: 0.16, h: 0.08, d: 0.08, tile: TL.white, c: lin(0xF2C14E) }), MAT.glow);
  m.lampOff = mgGeoMesh(m, g => box(g, { x: C.x, y: 1.4, z: C.mz, w: 0.16, h: 0.08, d: 0.08, tile: TL.metal, c: lin(0x4A4F5A) }));
  m.flash = mgGeoMesh(m, g => {
    const z = -C.hd + 0.07, w = C.tw + 0.16, hh = C.th + 0.16, t = 0.05;
    box(g, { x: C.tx, y: C.ty + hh / 2 - t, z, w, h: t, d: 0.03, tile: TL.white, c: lin(0xF2C14E) });
    box(g, { x: C.tx, y: C.ty - hh / 2, z, w, h: t, d: 0.03, tile: TL.white, c: lin(0xF2C14E) });
    for (const s of [-1, 1]) box(g, { x: C.tx + s * (w / 2 - t / 2), y: C.ty - hh / 2, z, w: t, h: hh, d: 0.03, tile: TL.white, c: lin(0xF2C14E) });
  }, MAT.glow);
  m.flash.visible = false;
  for (const o of [m.lamp, m.lampOff, m.flash]) o.castShadow = false;
}
function batTick(m, h) {
  const g = m.g, C = m.C;
  m.t += h;
  if (m.flashT >= 0) { m.flashT += h; if (m.flashT > 1.4) m.flashT = -1; }
  if (m.swing >= 0 && m.swing < 1) {
    const s0 = m.swing;
    m.swing = Math.min(1, m.swing + h / MG.SW_T);
    if (s0 < MG.SW_C && m.swing >= MG.SW_C && m.judge && m.ph === 'pitch' && !m.judged) batContact(m);
  } else if (m.swing >= 1) { m.hold += h; if (m.hold > 0.45) { m.swing = -1; m.hold = 0; } }
  if (m.ph === 'wait') {
    m.light = m.t > 0.6;
    if (m.t >= 1.1) { m.ball = batPitch(g); m.ph = 'pitch'; m.t = 0; m.judged = false; m.res = null; m.light = false; m.msg = ''; }
  } else if (m.ph === 'pitch') {
    batPitchStep(m.ball, h);
    // 球過了本壘板一段才算這球結束：晚揮也算有揮（揮空）；揮到一半球就過去了也是揮空
    if (m.ball.z > C.hz + 1.2) {
      if (!m.judged) { m.judged = true; const sw = m.judge && m.swing >= 0; m.res = sw ? 'miss' : 'look'; m.msg = sw ? '揮空，下一球' : '這球沒有揮棒'; batLog(g, m.res); }
      m.ph = 'fly'; m.t = 0;
    }
  } else if (m.ph === 'fly') {
    batFly(g, m.ball, h);
    if (m.ball.homer && m.flashT < 0 && !m.ball.flashed) { m.ball.flashed = true; m.flashT = 0; beep(SND.build); }
    // 安打剛好打中看板也算全壘打
    if (m.ball.homer && g.log[g.n] === 'hit') { g.log[g.n] = 'homer'; g.homers++; m.msg = '全壘打！'; }
    if (m.t > 2.2 || (m.t > 0.7 && batResting(m.ball))) { m.ph = 'result'; m.t = 0; }
  } else if (m.ph === 'result') {
    if (m.t > 0.9) {
      g.n++;
      if (g.n >= MG.PITCHES) { m.ph = 'done'; m.t = 0; m.ball = null; miniEndCard(m); }
      else { m.ph = 'wait'; m.t = 0; m.ball = null; }
    }
  }
}
function batContact(m) {
  const b = m.ball, e = batTiming(b), k = batJudge(e);
  m.judged = true; m.res = k; m.err = e;
  batLog(m.g, k);
  if (k === 'miss') { m.msg = '揮空，下一球'; return; }
  batLaunch(m.g, b, k, e);
  m.ph = 'fly'; m.t = 0;
  m.msg = { homer: '全壘打！', hit: '安打！', grounder: '滾地球', foul: '界外球' }[k];
  beep(SND.bat);
}
function batAct(m) {
  if (m.ph !== 'wait' && m.ph !== 'pitch') return false;
  if (m.swing >= 0 && m.swing < 1) return false;
  m.swing = 0; m.hold = 0;
  m.judge = m.ph === 'pitch' && !m.judged;   // 球還沒出來就揮＝空揮練習，不算
  return true;
}
function batSync(m) {
  const C = m.C, sw = batSwingCurve(m.swing < 0 ? 0 : m.swing);
  // 主角站在本壘板左邊，面向東（本壘板），左肩對著投球機；揮棒時身體跟著轉
  player.x = C.x - 0.62; player.z = C.hz + 0.02; player.y = 0;
  player.yaw = -Math.PI / 2 + sw.body;
  player.armL.rotation.set(-1.0, 0, 0); player.armR.rotation.set(-1.0, 0, 0);
  player.bob.position.y = 0;
  syncPlayerMesh();
  m.bat.position.set(player.x + sw.fwd, sw.y, player.z + sw.side);
  m.bat.rotation.set(0, sw.yaw, sw.tilt, 'YZX');
  const b = m.ball;
  m.ballObj.visible = !!b && m.ph !== 'done';
  if (b) m.ballObj.position.set(b.x, b.y, b.z);
  m.lamp.visible = m.light; m.lampOff.visible = !m.light;
  m.flash.visible = m.flashT >= 0 && (reduceMotion() || Math.floor(m.flashT * 6) % 2 === 0);
}

// ---------------- 共用：每一格、快轉、鏡頭、按鍵 ----------------
function miniStepOnce(m, h) { if (m.kind === 'bowling') bowlTick(m, h); else batTick(m, h); }
function miniSync(m) { if (m.kind === 'bowling') bowlSync(m); else batSync(m); miniHudUpdate(m); }
function miniTick(dt) {
  const m = mini;
  if (!m || curSheet) return;
  if (!m.frozen) {
    m.acc = Math.min(m.acc + dt, 0.1);
    while (m.acc >= MG.DT && mini === m) { m.acc -= MG.DT; miniStepOnce(m, MG.DT); }
  }
  if (mini === m) miniSync(m);
}
// 測試用：不看時間，直接往前算 sec 秒
function miniSim(sec) {
  const m = mini;
  if (!m) return null;
  const n = Math.round(sec / MG.DT);
  for (let k = 0; k < n && mini === m && !curSheet; k++) miniStepOnce(m, MG.DT);
  if (mini === m) miniSync(m);
  return miniInfo();
}
function miniAction() {
  const m = mini;
  if (!m || curSheet) return false;
  const ok = m.kind === 'bowling' ? bowlAct(m) : batAct(m);
  if (ok) { lastPromptKey = '#'; updateTarget(); miniHudUpdate(m); }
  return ok;
}
// 保齡球左右移站位（面板上的按鈕、手機用）
function miniNudge(dir) {
  const m = mini;
  if (!m || m.kind !== 'bowling' || m.ph !== 'aim') return;
  m.pos = clamp(m.pos + dir * 0.08, -MG.POS_MAX, MG.POS_MAX);
  miniSync(m);
}
// 玩的時候的「目標」：提示列寫怎麼操作，手機右下按鈕寫動作
function miniTarget() {
  const m = mini, pre = isTouch ? '點右下按鈕' : '按空白鍵';
  if (m.kind === 'bowling') {
    if (m.ph === 'aim') return { kind: 'mini', id: 'mini-aim', label: '保齡球', prompt: pre + '定方向' + (isTouch ? '（左下可以左右移）' : '（A／D 左右移）'), action: '定方向' };
    if (m.ph === 'power') return { kind: 'mini', id: 'mini-power', label: '保齡球', prompt: pre + '照力道條出手', action: '出手' };
    return null;
  }
  if (m.ph === 'wait' || m.ph === 'pitch') return { kind: 'mini', id: 'mini-swing', label: '打擊練習', prompt: pre + '揮棒（球飛到本壘板前面時）', action: '揮棒' };
  return null;
}
function miniCamera(dt, snap) {
  const m = mini, rm = reduceMotion(), port = camera.aspect < 1;
  let px, py, pz, lx, ly, lz;
  if (m.kind === 'bowling') {
    const L = m.L, B = m.g.ball;
    // 主角右後方的高處、南牆外面（跟店裡第三人稱一樣：南牆上半段、天花板會自己藏起來），視線從主角頭上過去。
    // 球滾出去後從高處往前跟（比主角的頭高很多，不會穿過去），停在球瓶前上方往下看
    px = L.x + m.pos + 0.45; py = 3.9; pz = m.S.room.d / 2 + 1.5; lx = L.x + 0.05; ly = 0; lz = L.z0 + 1.2;
    if (!rm && B && (m.ph === 'roll' || m.ph === 'settle' || m.ph === 'result')) {
      pz = Math.min(pz, Math.max(B.z + 2.8, L.z0 + 2.6)); py = 3.6; px = L.x + (B.x - L.x) * 0.3 + 0.85; lz = L.z0 + 0.7;   // 從主角右邊過去
    }
  } else {
    // 本壘板後面（捕手那邊）、高一點，也退到南牆外面：主角在左邊、投球機在正前方、全壘打看板在上面（手機直拿往上看一點）
    const C = m.C;
    px = C.x + 0.35; py = port ? 2.2 : 2.5; pz = C.hd + 0.8; lx = C.x - 0.15; ly = port ? 1.35 : 0.95; lz = C.mz + 0.6;
  }
  TMP.v2.set(px, py, pz); TMP.v.set(lx, ly, lz);
  if (snap || rm || !m.camInit || !m.camLook) { camera.position.copy(TMP.v2); m.camLook = TMP.v.clone(); m.camInit = true; }
  else { const k = 1 - Math.exp(-4 * dt); camera.position.lerp(TMP.v2, k); m.camLook.lerp(TMP.v, k); }
  camera.lookAt(m.camLook);
}

// ---------------- 面板 ----------------
function miniHudBuild(m) {
  const title = m.kind === 'bowling' ? '保齡球・一局 ' + MG.FRAMES + ' 格' : '打擊練習・一輪 ' + MG.PITCHES + ' 球';
  const quit = btn('不玩了', { tid: 'mini-quit', onclick: () => { endMini(); focusCanvas(); } }, 'mh-quit');
  quit.append(h('span', { class: 'k', text: 'Esc' }));
  const board = h('div', { class: 'mh-board', tid: 'mini-board' });
  const line = h('div', { class: 'mh-line', tid: 'mini-line' });
  const msg = h('div', { class: 'mh-msg', tid: 'mini-msg', role: 'status', 'aria-live': 'polite' });
  const root = h('div', { id: 'mini-hud', tid: 'mini-hud', 'data-kind': m.kind }, h('div', { class: 'mh-top' }, h('b', { class: 'mh-title', text: title }), quit), board, line, msg);
  const meter = h('div', { id: 'mini-meter', tid: 'mini-meter', hidden: true }, h('span', { text: '力道' }), h('div', { class: 'mm-bar' }, h('i')));
  el.hud.append(root, meter);
  // 保齡球左右移：左下角兩顆（手機在原本搖桿的位置）
  let moves = null;
  if (m.kind === 'bowling') {
    moves = h('div', { id: 'mini-moves', tid: 'mini-moves' }, btn('◀ 往左', { tid: 'mini-left', onclick: () => miniNudge(-1) }, 'mh-mv'), btn('往右 ▶', { tid: 'mini-right', onclick: () => miniNudge(1) }, 'mh-mv'));
    el.hud.append(moves);
  }
  for (const b of el.hud.querySelectorAll('#mini-hud button, #mini-moves button')) b.addEventListener('mouseup', () => { if (!curSheet) focusCanvas(); });
  m.hud = { root, board, line, msg, meter, fill: meter.querySelector('i'), moves, key: '' };
}
function miniHudUpdate(m) {
  const H = m.hud;
  if (!H) return;
  if (m.kind === 'bowling') {
    const g = m.g, showMeter = m.ph === 'power' || m.ph === 'throw';
    H.meter.hidden = !showMeter;
    if (showMeter) H.fill.style.width = (m.power * 100).toFixed(1) + '%';
    H.moves.hidden = m.ph !== 'aim';
    const shown = m.ph === 'result' || m.ph === 'done', fi = shown ? m.lastFi : Math.min(g.fi, MG.FRAMES - 1);
    const ballNo = shown ? m.lastBall : (g.frames[fi] || []).length + 1;
    const key = JSON.stringify(g.frames) + '|' + m.ph + '|' + m.msg;
    if (key === H.key) return;
    H.key = key;
    const sc = bowlScore(g.frames);
    H.board.textContent = '';
    for (let k = 0; k < MG.FRAMES; k++) {
      const last = k === MG.FRAMES - 1, marks = bowlMarks(g.frames[k] || [], last);
      H.board.append(h('div', { class: 'mh-f' + (k === fi && m.ph !== 'done' ? ' cur' : ''), tid: 'mini-frame-' + (k + 1) },
        h('div', { class: 'mk' }, Array.from({ length: last ? 3 : 2 }, (_, q) => h('span', { text: marks[q] || '' }))),
        h('b', { text: sc.cum[k] == null ? '' : String(sc.cum[k]) })));
    }
    H.line.textContent = m.ph === 'done' ? '這局打完了：' + sc.total + ' 分' : '第 ' + (fi + 1) + ' 格・第 ' + Math.max(1, ballNo) + ' 球';
    H.msg.textContent = m.msg;
    return;
  }
  const g = m.g, key = g.log.join(',') + '|' + g.n + '|' + m.ph + '|' + m.msg + '|' + (m.ball ? m.ball.name : '');
  if (key === H.key) return;
  H.key = key;
  H.board.textContent = '';
  for (let k = 0; k < MG.PITCHES; k++) {
    const r = g.log[k], cls = r === 'homer' ? ' homer' : r === 'hit' ? ' hit' : '';
    H.board.append(h('div', { class: 'mh-p' + cls + (k === g.n && m.ph !== 'done' ? ' cur' : ''), tid: 'mini-pitch-' + (k + 1), text: r === 'homer' ? '全' : r === 'hit' ? '安' : r ? '・' : '' }));
  }
  const no = Math.min(g.n + 1, MG.PITCHES);
  H.line.textContent = '';
  H.line.append(h('span', { text: m.ph === 'done' ? '這輪打完了' : '第 ' + no + ' 球／' + MG.PITCHES + (m.ball && m.ph === 'pitch' ? '・' + m.ball.name : '') }),
    h('span', { tid: 'mini-count', text: '安打 ' + g.hits + '・全壘打 ' + g.homers }));
  H.msg.textContent = m.msg;
}
function miniEndCard(m) {
  let title, big, sub;
  if (m.kind === 'bowling') {
    const g = m.g, sc = bowlScore(g.frames);
    let strikes = 0, spares = 0;
    g.frames.forEach((fr, k) => { const mk = bowlMarks(fr, k === MG.FRAMES - 1); strikes += mk.filter(x => x === 'X').length; spares += mk.filter(x => x === '/').length; });
    title = '這局打完了'; big = MG.FRAMES + ' 格共 ' + sc.total + ' 分'; sub = '全倒 ' + strikes + ' 次・補中 ' + spares + ' 次';
  } else {
    const g = m.g;
    title = '這輪打完了'; big = MG.PITCHES + ' 球打出 ' + g.hits + ' 支安打'; sub = '其中全壘打 ' + g.homers + ' 支';
  }
  openSheet({
    kind: 'mini-end', title,
    body: [h('p', { class: 'mini-big', tid: 'mini-end-big', text: big }), para(sub, { tid: 'mini-end-sub' }), para('只是玩玩：不會換磚頭，也不會記下來。', { class: 'fine' })],
    actions: [btn(m.kind === 'bowling' ? '再一局' : '再一輪', { tid: 'mini-again', onclick: () => { miniRestart(); closeSheet(); } }, 'pri'), btn('回到店裡', { tid: 'mini-back', onclick: () => closeSheet() })],
    onClose: () => { if (mini && mini.ph === 'done') endMini(); },
  });
}
function miniInfo() {
  const m = mini;
  if (!m) return null;
  const o = { kind: m.kind, lane: m.k, phase: m.ph, t: m.t, msg: m.msg, frozen: m.frozen, hud: !!(m.hud && m.hud.root.isConnected), cam: camera ? { x: camera.position.x, y: camera.position.y, z: camera.position.z } : null };
  if (m.kind === 'bowling') {
    const g = m.g, sc = bowlScore(g.frames);
    Object.assign(o, { frame: Math.min(g.fi, MG.FRAMES - 1) + 1, frames: g.frames.map(f => f.slice()), cum: sc.cum, total: sc.total, pos: m.pos, aim: m.aim, power: m.power,
      up: g.pins.filter(pinUp).length, pins: g.pins.map(p => ({ x: p.x, z: p.z, st: p.st })), lanePins: bowlSpots(m.L),
      ball: g.ball ? { x: g.ball.x, z: g.ball.z, on: g.ball.on, gut: g.ball.gut } : null, L: Object.assign({}, m.L) });
  } else {
    const g = m.g, b = m.ball;
    let swingIn = null;
    if (b && m.ph === 'pitch' && !m.judged) swingIn = (b.zc - b.z) / b.vz - MG.SW_T * MG.SW_C;
    Object.assign(o, { n: g.n, hits: g.hits, homers: g.homers, log: g.log.slice(), res: m.res, swing: m.swing, light: m.light, flash: m.flashT >= 0, swingIn,
      ball: b ? { x: b.x, y: b.y, z: b.z, name: b.name, homer: b.homer } : null, C: Object.assign({}, m.C) });
  }
  return o;
}
