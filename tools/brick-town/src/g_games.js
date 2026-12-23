// =====================================================================
// [第 10 版段 3] 店裡的小遊戲：保齡球館打保齡球、棒球場打擊練習
// • 站到球道前面（保齡球）、本壘板旁邊（打擊練習）按空白鍵開始；Esc 或「不玩了」回到店裡走路。
// • 只是玩：不給磚頭、不改存檔、不留分數紀錄、不跟誰比；畫面上只有這一局。
// • 保齡球：A／D（或 ←／→）移站位，空白鍵定方向，再按一次照力道條出手；一局 5 格，照一般記分（全倒、補中有加分）。
//   [12/9] 曲球：定方向之前按 Q（手機：左下〔曲球〕）換「直球 → 往左曲 → 往右曲」。前面一段直直滑，過了一半開始往那邊彎，
//   到第一支球瓶前大約偏 18 公分；彎多少只看滾過的距離（不看球速），每條球道一樣好控制。
// • 打擊練習：投球機亮燈後投球，球飛過來時按空白鍵揮棒；一輪 10 球，時機剛好會打到北牆上的「全壘打」看板。
// • [段 4] 撞球（撞球館）：A／D（或 ←／→）轉方向，空白鍵定方向、再照力道條出桿；把 6 顆彩球打進洞，數用了幾桿。白球進洞就放回來。
// • [段 4] 唱歌（KTV）：站在大螢幕前按空白鍵開始；音符從右邊滑到黃線時按空白鍵（剛好／不錯），沒按到的就過去，不扣什麼。
//   [12/11] 先選歌：六首原創的短曲（程式產生的旋律，不是任何現有的歌），寫著快慢、大約幾秒、幾個音；唱完〔再唱一首〕回到選歌，游標停在下一首。
//   音效開著才聽得到旋律和伴奏（每小節第一拍低音、每一拍輕輕的拍子；前奏一小節數拍子）。
// • 手機：點右下按鈕或點畫面（保齡球左右移用面板上的按鈕）。鏡頭固定在球道／打擊區後面；減少動態效果時鏡頭不跟著球跑。
// • [12/11] 音效（〔設定 › 聲音〕打開才有，預設關）：物理那層只把「這一步撞到什麼」記在 g.ev，
//   畫面這層照遊戲裡的時間拿去播（同一種聲音太密就跳過），所以快轉測試數得到、也不會真的出聲。
// • 物理是簡化的：球、球瓶在平面上當成圓，倒下的球瓶當一根棍子（會推倒旁邊的）；固定 1/240 秒一步，
//   測試掛勾可以快轉（miniSim）、固定亂數（seed）。顏色只用藍、黃、綠、白、木頭色。
// =====================================================================
let mini = null;
const MG = {
  DT: 1 / 240,
  // 保齡球（公尺、公尺／秒）：球半徑、球瓶站著／躺著的半徑、球道半寬、溝的中心、質量
  RB: 0.1, RP: 0.055, RL: 0.065, LANE_HW: 0.525, GUT: 0.6, MB: 7, MP: 1.5, DECK_Y: 0.04,
  FRAMES: 5, AIM_MAX: 0.1, POS_MAX: 0.38,
  // 曲球：到第一支球瓶前偏多少、前面直直滑的那段占幾成
  HOOK_DX: 0.18, HOOK_SKID: 0.45,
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
// ev：這一步發生了什麼聲音（[名字, 大小]；畫面那層拿去播，這裡只記）
function bowlNew(L) { return { L, frames: [], fi: 0, pins: bowlRack(L), ball: null, upBefore: 10, ev: [] }; }
// spin：0 直球、−1 往左曲（−x）、1 往右曲（+x）（從出手的人看，面向北邊的球瓶）
function bowlLaunch(g, pos, aim, power, spin) {
  const L = g.L, sp = 1.8 + 2.4 * clamp(power, 0, 1), a = clamp(aim, -0.3, 0.3);
  // 曲球：滾過 brk 公尺之後，每滾 1 公尺方向轉 curv 弧度（滾到第一支球瓶前大約偏 HOOK_DX）
  const z = L.z1 - 0.05, D = Math.max(0.5, z - (L.z0 + 0.95)), Dh = D * (1 - MG.HOOK_SKID);
  g.ball = { x: L.x + clamp(pos, -MG.POS_MAX, MG.POS_MAX), z, vx: Math.sin(a) * sp, vz: -Math.cos(a) * sp, roll: 0, gut: false, on: true, t: 0, touched: false,
    spin: Math.sign(spin || 0), dist: 0, brk: D * MG.HOOK_SKID, curv: 2 * MG.HOOK_DX / (Dh * Dh) };
  g.upBefore = g.pins.filter(pinUp).length;
  if (g.ev) g.ev.push(['release', 1]);
}
function bowlStep(g, h) {
  const L = g.L, B = g.ball, ev = g.ev;
  if (B && B.on) {
    B.t += h;
    const sp = Math.hypot(B.vx, B.vz);
    if (sp > 1e-6) { const ns = Math.max(0, sp - 0.12 * h); B.vx *= ns / sp; B.vz *= ns / sp; }
    // 曲球：還沒碰到球瓶、還在球道上，滑過前面那一段之後往 spin 那邊轉
    if (B.spin && !B.gut && !B.touched && sp > 1e-6) {
      B.dist += sp * h;
      if (B.dist > B.brk) {
        const da = B.spin * B.curv * sp * h, c = Math.cos(da), sn = Math.sin(da), vx = B.vx, vz = B.vz;
        B.vx = c * vx - sn * vz; B.vz = sn * vx + c * vz;
      }
    }
    B.x += B.vx * h; B.z += B.vz * h; B.roll += sp * h / MG.RB;
    if (!B.gut && Math.abs(B.x - L.x) > MG.LANE_HW) { B.gut = true; B.x = L.x + Math.sign(B.x - L.x) * MG.GUT; B.vx = 0; if (ev) ev.push(['gutter', clamp(sp / 3, 0.4, 1)]); }
    if (B.z < L.z0 - 0.15 || sp < 0.05 || B.t > 8) { B.on = false; if (ev && B.z < L.z0 - 0.15) ev.push(['pit', 1]); }
    if (!B.gut) for (const p of g.pins) if (p.st !== 'gone' && !p.gut) bowlHit(B, p, ev);
  }
  for (const p of g.pins) bowlPin(L, p, h, ev);
  const P = g.pins;
  for (let i = 0; i < P.length; i++) for (let j = i + 1; j < P.length; j++) bowlPair(P[i], P[j], ev);
}
// 球瓶被推：夠快就倒（往被推的方向），慢一點只是晃一下
function bowlKnock(p) {
  if (!pinUp(p)) return;
  const s = Math.hypot(p.vx, p.vz);
  if (s > 0.3) { p.st = 'fall'; p.fall = 0; p.dx = p.vx / s; p.dz = p.vz / s; }
  else if (s > 0.1 && p.st === 'up') { p.st = 'wob'; p.wobT = 0; p.dx = p.vx / s; p.dz = p.vz / s; }
}
function bowlHit(B, p, ev) {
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
  if (ev) ev.push(['ballpin', clamp(rel / 3, 0.25, 1)]);
  bowlKnock(p);
}
function bowlPin(L, p, h, ev) {
  if (p.st === 'gone') return;
  const s = Math.hypot(p.vx, p.vz);
  if (s > 1e-6) { const ns = Math.max(0, s - (pinUp(p) ? 3.0 : 1.4) * h); p.vx *= ns / s; p.vz *= ns / s; }
  p.x += p.vx * h; p.z += p.vz * h;
  if (p.st === 'fall') { p.fall = Math.min(1, p.fall + h / 0.24); if (p.fall >= 1) { p.st = 'down'; if (ev) ev.push(['down', 1]); } }
  else if (p.st === 'wob') { p.wobT += h; if (p.wobT >= 0.7) { p.st = 'up'; p.wobT = 0; } }
  // 滑進溝裡（站著的會倒）、掉進後面的坑
  if (!p.gut && Math.abs(p.x - L.x) > MG.LANE_HW + 0.02) {
    p.gut = true; p.x = L.x + Math.sign(p.x - L.x) * MG.GUT; p.vx = 0;
    if (ev) ev.push(['down', 0.7]);
    if (pinUp(p)) { p.st = 'fall'; p.fall = 0; p.dx = 0; p.dz = p.vz > 0 ? 1 : -1; }
  }
  if (p.z < L.z0 - 0.04) { if (ev && p.st !== 'gone') ev.push(['pinpit', 0.35]); p.st = 'gone'; p.vx = p.vz = 0; }
  if (p.z > L.deck + 0.6) { p.z = L.deck + 0.6; p.vz = 0; }
}
function bowlPair(a, b, ev) {
  if (a.st === 'gone' || b.st === 'gone' || a.gut || b.gut) return;
  const au = pinUp(a), bu = pinUp(b);
  if (au && bu && !a.vx && !a.vz && !b.vx && !b.vz) return;
  if (!au && bu) bowlStick(a, b, ev); else if (au && !bu) bowlStick(b, a, ev);
  const r = (au ? MG.RP : MG.RL) + (bu ? MG.RP : MG.RL);
  const dx = b.x - a.x, dz = b.z - a.z, d = Math.hypot(dx, dz);
  if (d >= r || d < 1e-6) return;
  const nx = dx / d, nz = dz / d, push = (r - d) / 2;
  a.x -= nx * push; a.z -= nz * push; b.x += nx * push; b.z += nz * push;
  const rel = (a.vx - b.vx) * nx + (a.vz - b.vz) * nz;
  if (rel <= 0) return;
  const j = 0.75 * rel;   // 一樣重、彈性 0.5
  a.vx -= j * nx; a.vz -= j * nz; b.vx += j * nx; b.vz += j * nz;
  if (ev && rel > 0.08) ev.push(['pin', clamp(rel / 1.5, 0.2, 1)]);
  bowlKnock(a); bowlKnock(b);
}
// 正在倒（或倒了還在滑）的球瓶：身體從底座往倒的方向伸出去，碰到站著的就把它推倒
function bowlStick(f, u, ev) {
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
  const was = u.st;
  bowlKnock(u);
  if (ev && was !== 'fall' && u.st === 'fall') ev.push(['pin', 0.55]);   // 倒下的球瓶把站著的推倒：喀一聲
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
// [12/12] 選球速：混合（每球隨機，原本的樣子）→ 慢（都是慢速球）→ 中（都是直球）→ 快（都是快速直球）。
// Q 鍵、左下〔球速〕換；從下一球開始算（飛出去的這球不變）。這次開著的時候記住（不寫進存檔）
const BAT_SPEED = { '-1': '混合', 0: '慢', 1: '中', 2: '快' };
let batSpeedPick = -1;
// [12/10] 高低：每一球是高球、中間、低球（到本壘板的高度：起點、範圍）；一輪的第一球一定是中間，之後高、低各四分之一
const BAT_ZONE = { '-1': '低球', 0: '中間', 1: '高球' }, BAT_ZONE_Y = { '-1': [0.56, 0.1], 0: [0.78, 0.2], 1: [1.08, 0.1] };
function batNew(C, rng) { return { C, rng, n: 0, hits: 0, homers: 0, log: [], ev: [], sp: [] }; }
function batNextZone(g) { if (g.n === 0) return 0; const r = g.rng(); return r < 0.25 ? 1 : r < 0.5 ? -1 : 0; }
// speed：−1 混合（照亂數挑）、0～2 固定那一種。亂數一樣照抽（固定球速時不用），高低、左右的亂數順序跟混合一模一樣
function batPitch(g, zone, speed) {
  zone = Math.sign(zone || 0);
  const r = g.rng(), ki = speed >= 0 && speed <= 2 ? Math.round(speed) : Math.min(2, Math.floor(r * 3));
  const C = g.C, k = PITCH_KINDS[ki], zy = BAT_ZONE_Y[zone];
  const y0 = 1.05, z0 = C.mz + 0.15, y1 = zy[0] + g.rng() * zy[1], x1 = C.x + (g.rng() - 0.5) * 0.1, tf = k[1];
  if (g.sp) g.sp[g.n] = speed >= 0 && speed <= 2 ? ki : -1;   // 這一球是照哪一種球速投的（結算卡用）
  return { name: k[0], kind: ki, zone, tf, t: 0, x: C.x, y: y0, z: z0, vx: (x1 - C.x) / tf, vy: (y1 - y0 + 0.5 * MG.GP * tf * tf) / tf, vz: (C.hz - z0) / tf, zc: C.hz - 0.1, homer: false, wall: false };
}
function batPitchStep(b, h) { b.t += h; b.vy -= MG.GP * h; b.x += b.vx * h; b.y += b.vy * h; b.z += b.vz * h; }
// 揮到正前方那一刻：球已經過了理想的點（正，晚揮）或還沒到（負，早揮）幾秒
const batTiming = b => (b.z - b.zc) / b.vz;
function batJudge(e) {
  const a = Math.abs(e);
  return a <= 0.035 ? 'homer' : a <= 0.07 ? 'hit' : a <= 0.09 ? 'grounder' : a <= 0.12 ? 'foul' : 'miss';
}
// 高低沒對準（d＝球的高低－揮的高低）：差一格 → 全壘打變安打、安打變滾地球（揮在球上面）或界外球（揮在球下面）；差兩格 → 揮空
function batZoneJudge(k, d) {
  if (!d || k === 'miss') return k;
  if (Math.abs(d) >= 2) return 'miss';
  if (k === 'homer') return 'hit';
  if (k === 'hit') return d < 0 ? 'grounder' : 'foul';
  return k;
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
  const C = g.C, hw = C.hw - 0.05, hd = C.hd - 0.05, pz = b.z, ev = g.ev;
  const knock = (n, s) => { if (ev && s > 0.5) ev.push([n, clamp(s / 9, 0.2, 1)]); };   // 撞到牆、天花板、護網、地板的聲音
  b.vy -= MG.GH * h; b.x += b.vx * h; b.y += b.vy * h; b.z += b.vz * h;
  if (b.z < -hd) {
    if (!b.wall && Math.abs(b.x - C.tx) < C.tw / 2 + 0.06 && Math.abs(b.y - C.ty) < C.th / 2 + 0.06) b.homer = true;
    knock('thud', Math.abs(b.vz));
    b.wall = true; b.z = -hd; b.vz = Math.abs(b.vz) * 0.25; b.vx *= 0.6;
  }
  if (b.z > hd) { knock('thud', Math.abs(b.vz)); b.z = hd; b.vz = -Math.abs(b.vz) * 0.25; }
  if (b.x > hw) { knock('thud', Math.abs(b.vx)); b.x = hw; b.vx = -Math.abs(b.vx) * 0.3; } else if (b.x < -hw) { knock('thud', Math.abs(b.vx)); b.x = -hw; b.vx = Math.abs(b.vx) * 0.3; }
  if (b.y > IN.H - 0.08) { knock('thud', Math.abs(b.vy) * 0.6); b.y = IN.H - 0.08; b.vy = -Math.abs(b.vy) * 0.3; }
  // 投球機前面的護網擋得住（洞口很小，打回去的球都算擋住）
  if ((pz - C.sz) * (b.z - C.sz) <= 0 && Math.abs(b.x - C.x) < 0.65 && b.y < 1.6) { knock('net', Math.abs(b.vz)); b.z = C.sz + (pz > C.sz ? 0.04 : -0.04); b.vz = -b.vz * 0.3; }
  if (b.y < 0.05) {
    b.y = 0.05;
    if (b.vy < -0.4) { if (ev) ev.push(['bounce', clamp(-b.vy / 6, 0.15, 1)]); b.vy = -b.vy * 0.38; b.vx *= 0.82; b.vz *= 0.82; }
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
// 揮到正前方那一格照高低調：高球手舉高一點；低球手放低、棒頭往下
const BAT_MID = { '-1': { y: 0.86, tilt: -0.45 }, 0: {}, 1: { y: 1.16 } };
function batSwingCurve(s, zone) {
  const c = MG.SW_C, mid = Object.assign({}, BAT_KEYS[1], BAT_MID[Math.sign(zone || 0)]), a = s <= c ? BAT_KEYS[0] : mid, b = s <= c ? mid : BAT_KEYS[2];
  const u = s <= c ? s / c : (s - c) / (1 - c), e = s <= c ? u * u : 1 - (1 - u) * (1 - u), o = {};
  for (const k in a) o[k] = a[k] + (b[k] - a[k]) * e;
  return o;
}

// ---------------- 撞球：規則與物理（純計算） ----------------
// T：{ k, x, z 球台中心, HX, HZ 檯面半寬、半長, y 檯面高 }；球台長邊沿 z，+z 是開球那一頭（靠門）
// 洞口比真的大一點、檯面滑一點：一般人大約 10～20 桿清台（node 模擬：隨便瞄最近的球，中位數 18 桿）
// [12/10] 桿法：定桿（碰到球就停／沿切線走）、推桿（碰到之後往前跟）、拉桿（往回退）。
//   白球第一個碰到的是球才算數：碰到之後，碰撞前速度的 SPIN_K 倍慢慢（SPIN_A m/s²）加到白球上，
//   往前（推）或往後（拉）；拉桿走越遠越拉不回來（走 DRAW_L 公尺剩一半）。先碰到邊框就當作沒有桿法。
const POOL = { R: 0.035, CAP_C: 0.095, CAP_S: 0.075, FR: 0.35, E_BALL: 0.95, E_RAIL: 0.75, BALLS: 6, SPIN_K: 0.4, SPIN_A: 2.4, DRAW_L: 1.5 };
// [12/14] 白球可能會進洞時上面那行多寫的字（只看方向：力道太小、走不到洞口也一樣寫）
const POOL_POCKET_WARN = '這個方向白球可能會進洞';
// [12/14] 瞄準時先碰到邊框，也再看兩件事（poolStep 是先走一步、先判斷進洞，再推回邊框、反彈）：
//   BAND：邊框線再過去這麼遠以內就走進洞口範圍＝可能直接進洞（白球最快 3 m/s，一步 MG.DT 秒最多跨過去這麼多）
//   BOUNCE：照 poolStep 反彈一次（垂直邊框的速度反向、乘 E_RAIL，沿著邊框的不變），反彈之後這麼遠以內先走進洞口範圍＝擦邊進洞
const POOL_PEEK = { BAND: 3 * MG.DT, BOUNCE: 0.4 };
// [12/13] 目標球的黃點：最多 N 點、從球邊往外 GAP 起每 STEP 一點；大小到 FULL（切 40° 左右）就畫滿
const POOL_TGT = { N: 8, GAP: 0.03, STEP: 0.05, FULL: 0.75 };
// [12/13] 檯面上三排點的高度（離檯面）：白色瞄準線最低、黃點中間、白球的藍點最上面（藍點小，推桿正面撞、拉桿往回時疊在別排上面也看得到；不同高度才不會閃）
const POOL_DOT_Y = { aim: 0.002, target: 0.0025, after: 0.0035 };
const POOL_COLS = [0xFFD166, 0x3B82C4, 0x7E57C2, 0xF28C28, 0x2B2B35, 0x2FA36B];   // 黃藍紫橘黑綠（沒有紅、粉）
function poolRack(T) {
  const R = POOL.R, out = [{ id: 0, x: 0, z: T.HZ * 0.5, vx: 0, vz: 0, sx: 0, sz: 0, on: true, cue: true }];
  const apexZ = -T.HZ * 0.4, dx = 2 * R + 0.002, dz = Math.sqrt(3) * R + 0.002;
  let n = 1;
  for (let r = 0; r < 3; r++) for (let c = 0; c <= r; c++) out.push({ id: n++, x: (c - r / 2) * dx, z: apexZ - r * dz, vx: 0, vz: 0, sx: 0, sz: 0, on: true, cue: false });
  return out;
}
function poolPockets(T) { const X = T.HX, Z = T.HZ; return [[-X, -Z, POOL.CAP_C], [X, -Z, POOL.CAP_C], [-X, Z, POOL.CAP_C], [X, Z, POOL.CAP_C], [-X, 0, POOL.CAP_S], [X, 0, POOL.CAP_S]]; }
function poolNew(T) { return { T, balls: poolRack(T), shots: 0, potted: [], lastPots: [], cueIn: false, hit: false, t: 0, spin: 0, live: false, dist: 0, ev: [] }; }
// spin：0 定桿、1 推桿、−1 拉桿
function poolShoot(g, ang, power, spin) {
  const c = g.balls[0], sp = 0.5 + 2.5 * clamp(power, 0, 1);
  c.vx = Math.sin(ang) * sp; c.vz = -Math.cos(ang) * sp; c.sx = c.sz = 0;
  g.shots++; g.lastPots = []; g.cueIn = false; g.hit = false; g.t = 0;
  g.spin = Math.sign(spin || 0); g.live = g.spin !== 0; g.dist = 0;
  if (g.ev) g.ev.push(['cue', clamp(power, 0, 1)]);
}
// 桿法碰到球那一刻：碰撞前速度的幾倍（推桿正、拉桿負；拉桿走了 dist 公尺會變弱）
const poolSpinK = (spin, dist) => spin > 0 ? POOL.SPIN_K : spin < 0 ? -POOL.SPIN_K * (1 - 0.5 * Math.min(1, dist / POOL.DRAW_L)) : 0;
function poolStep(g, h) {
  const T = g.T, R = POOL.R, B = g.balls, pk = poolPockets(T), lx = T.HX - R, lz = T.HZ - R, ev = g.ev;
  g.t += h;
  for (const b of B) {
    if (!b.on) continue;
    // 推桿／拉桿還沒用完：慢慢加到速度上（白球的路會從切線彎向前面或後面）
    if (b.sx || b.sz) {
      const r = Math.hypot(b.sx, b.sz), a = Math.min(r, POOL.SPIN_A * h), k = a / r;
      b.vx += b.sx * k; b.vz += b.sz * k;
      if (r - a < 1e-9) b.sx = b.sz = 0; else { b.sx -= b.sx * k; b.sz -= b.sz * k; }
    }
    const s = Math.hypot(b.vx, b.vz);
    if (s > 0) { const ns = Math.max(0, s - POOL.FR * h); if (ns < 0.004) b.vx = b.vz = 0; else { b.vx *= ns / s; b.vz *= ns / s; } }
    if (b.cue && g.live) g.dist += Math.hypot(b.vx, b.vz) * h;
    b.x += b.vx * h; b.z += b.vz * h;
    for (const [px, pz, cr] of pk) if (Math.hypot(b.x - px, b.z - pz) < cr) {
      b.on = false; b.vx = b.vz = 0; b.sx = b.sz = 0;
      if (b.cue) g.cueIn = true; else { g.potted.push(b.id); g.lastPots.push(b.id); }
      if (ev) ev.push(['pocket', 1]);
      break;
    }
    if (!b.on) continue;
    let rail = false;
    const vin = Math.max((b.x > lx && b.vx > 0) || (b.x < -lx && b.vx < 0) ? Math.abs(b.vx) : 0, (b.z > lz && b.vz > 0) || (b.z < -lz && b.vz < 0) ? Math.abs(b.vz) : 0);
    if (ev && vin > 0.06) ev.push(['rail', clamp(vin / 2, 0.12, 1)]);
    if (b.x > lx) { b.x = lx; b.vx = -Math.abs(b.vx) * POOL.E_RAIL; rail = true; } else if (b.x < -lx) { b.x = -lx; b.vx = Math.abs(b.vx) * POOL.E_RAIL; rail = true; }
    if (b.z > lz) { b.z = lz; b.vz = -Math.abs(b.vz) * POOL.E_RAIL; rail = true; } else if (b.z < -lz) { b.z = -lz; b.vz = Math.abs(b.vz) * POOL.E_RAIL; rail = true; }
    if (rail && b.cue) { g.live = false; b.sx = b.sz = 0; }   // 碰到邊框：桿法就沒了
  }
  for (let i = 0; i < B.length; i++) for (let j = i + 1; j < B.length; j++) {
    const a = B[i], b = B[j];
    if (!a.on || !b.on) continue;
    let dx = b.x - a.x, dz = b.z - a.z, d = Math.hypot(dx, dz);
    if (d < 1e-9) continue;
    // [12/13] 先退回剛好碰到的那一刻（球心距 2R）再算方向、反彈，再走回來：一步最多走好幾 mm，
    // 疊進去了才算的話球心連線會偏（切 60° 偏 3～4°、切得越薄偏越多），瞄準的黃點就對不上。
    // s0＝往回退幾秒兩顆球剛好碰到。還在靠近：退 s0（最多退這一步 h）；已經在分開、但這一步裡才碰到（擦過去）：也退回去算；
    // 現在沒疊著、可是這一步裡整段擦過去（切得很薄又很大力，一步就跨過去）：一樣退回碰到那一刻（審查量過：切到 87° 都打得到）
    const rvx = b.vx - a.vx, rvz = b.vz - a.vz, pr = dx * rvx + dz * rvz, A = rvx * rvx + rvz * rvz;
    const disc = pr * pr - A * (d * d - 4 * R * R), s0 = A > 1e-12 && disc > 0 ? (pr + Math.sqrt(disc)) / A : Infinity;
    if (d >= 2 * R && !(pr > 0 && s0 <= h)) continue;
    let back = 0;
    if (A > 1e-12 && (pr < 0 || s0 <= h)) {
      back = Math.min(h, s0);
      a.x -= a.vx * back; a.z -= a.vz * back; b.x -= b.vx * back; b.z -= b.vz * back;
      dx = b.x - a.x; dz = b.z - a.z; d = Math.hypot(dx, dz);
    }
    if (d > 1e-9) {
      const nx = dx / d, nz = dz / d, rel = (a.vx - b.vx) * nx + (a.vz - b.vz) * nz;
      if (rel > 0) {
        const q = (1 + POOL.E_BALL) * rel / 2, cue = a.cue ? a : b.cue ? b : null, pvx = cue ? cue.vx : 0, pvz = cue ? cue.vz : 0;
        a.vx -= q * nx; a.vz -= q * nz; b.vx += q * nx; b.vz += q * nz;
        g.hit = true;
        if (ev && rel > 0.03) ev.push(['click', clamp(rel / 2.2, 0.12, 1)]);
        // 白球第一次碰到球：桿法開始作用（往碰撞前的方向推、或往回拉）
        if (cue && g.live) { g.live = false; const f = poolSpinK(g.spin, g.dist); cue.sx = pvx * f; cue.sz = pvz * f; }
      }
    }
    if (back > 0) { a.x += a.vx * back; a.z += a.vz * back; b.x += b.vx * back; b.z += b.vz * back; }
    // 還疊在一起（擺球時就疊著、或一步退不完）：照舊各推開一半
    const fx = b.x - a.x, fz = b.z - a.z, fd = Math.hypot(fx, fz);
    if (fd < 2 * R && fd > 1e-9) { const push = (2 * R - fd) / 2, ux = fx / fd, uz = fz / fd; a.x -= ux * push; a.z -= uz * push; b.x += ux * push; b.z += uz * push; }
  }
}
const poolMoving = g => g.balls.some(b => b.on && (b.vx || b.vz || b.sx || b.sz));
// 白球進洞：放回開球點（有球擋著就往旁邊挪）
function poolRespot(g) {
  const c = g.balls[0], R = POOL.R;
  c.on = true; c.vx = c.vz = 0; c.sx = c.sz = 0; c.z = g.T.HZ * 0.5;
  for (let k = 0; k < 20; k++) {
    c.x = (k % 2 ? 1 : -1) * Math.ceil(k / 2) * 3 * R;
    if (!g.balls.some(b => b !== c && b.on && Math.hypot(b.x - c.x, b.z - c.z) < 2.2 * R)) break;
  }
}
// 從 (ox, oz) 沿 (dx, dz) 走：先碰到哪一顆球（球心距 2R，白球自己不算）或邊框（rail：0 長邊、1 短邊、−1 不是邊框）；
// pocket：在那之前（邊框的話：再過去 POOL_PEEK.BAND 以內）、也在 maxT 以內，最早走進洞口範圍是走多遠（沒有：Infinity）
function poolRay(g, ox, oz, dx, dz, maxT) {
  const T = g.T, R = POOL.R, c = g.balls[0];
  let t = Infinity, ball = null, rail = -1;
  for (const b of g.balls) {
    if (b === c || !b.on) continue;
    const qx = ox - b.x, qz = oz - b.z, bq = qx * dx + qz * dz, cq = qx * qx + qz * qz - 4 * R * R, disc = bq * bq - cq;
    if (disc < 0) continue;
    const s = -bq - Math.sqrt(disc);
    if (s > 1e-4 && s < t) { t = s; ball = b; }
  }
  const lx = T.HX - R, lz = T.HZ - R;
  [[ox, dx, lx], [oz, dz, lz]].forEach(([v, d, lim], k) => {
    const s = d > 1e-6 ? (lim - v) / d : d < -1e-6 ? (-lim - v) / d : Infinity;
    if (s < t) { t = s; ball = null; rail = k; }
  });
  const lim = Math.min(maxT, rail >= 0 ? t + POOL_PEEK.BAND : t);
  let pocket = Infinity;
  for (const [px, pz, cr] of poolPockets(T)) {
    const qx = ox - px, qz = oz - pz, bq = qx * dx + qz * dz, cq = qx * qx + qz * qz - cr * cr, disc = bq * bq - cq;
    if (disc < 0) continue;
    const s = cq <= 0 ? 0 : -bq - Math.sqrt(disc);
    if (s >= 0 && s < lim && s < pocket) pocket = s;
  }
  return { t, ball, rail, pocket };
}
// 瞄準線：從白球沿方向走，先碰到哪一顆球（球心距 2R）或邊框；回傳碰到時白球的位置
// [12/14] 白球路上先走進洞口範圍（跟 poolStep 同一個判斷）＝可能會進洞：pocket true、ball null（不畫碰到之後的點）
//   直接進洞：瞄準線停在洞口；先碰邊框再擦進洞（POOL_PEEK）：瞄準線照舊停在邊框
//   mx mz：橘框畫在哪（白球走進洞口範圍的那一點）；md：白球走到那裡一共多遠
function poolAimHit(g, ang) {
  const c = g.balls[0], dx = Math.sin(ang), dz = -Math.cos(ang), a = poolRay(g, c.x, c.z, dx, dz, Infinity);
  const out = (t, ball, pocket, mx, mz, md) => ({ t, x: c.x + dx * t, z: c.z + dz * t, ball: ball ? ball.id : null, pocket, mx, mz, md });
  if (a.pocket < Infinity) { const x = c.x + dx * a.pocket, z = c.z + dz * a.pocket; return out(a.pocket, null, true, x, z, a.pocket); }
  const hx = c.x + dx * a.t, hz = c.z + dz * a.t;
  if (a.rail >= 0) {
    let rx = a.rail === 0 ? -dx * POOL.E_RAIL : dx, rz = a.rail === 1 ? -dz * POOL.E_RAIL : dz;
    const n = Math.hypot(rx, rz) || 1;
    rx /= n; rz /= n;
    // 反彈的那一點：poolStep 跨過邊框線那一步只把垂直邊框的位置推回來，沿著邊框的照走，所以真的反彈點會往前挪 0～BAND×沿邊框的分量；兩頭都看
    const tx = a.rail === 0 ? 0 : dx, tz = a.rail === 0 ? dz : 0;
    for (const f of [0, POOL_PEEK.BAND]) {
      const ox = hx + tx * f, oz = hz + tz * f, b = poolRay(g, ox, oz, rx, rz, POOL_PEEK.BOUNCE);
      if (b.pocket < Infinity) return out(a.t, null, true, ox + rx * b.pocket, oz + rz * b.pocket, a.t + f + b.pocket);
    }
  }
  return out(a.t, a.ball, false, hx, hz, a.t);
}
// 瞄準時：白球碰到那顆球之後大概往哪走（照桿法）。x z 是碰到的位置；dx dz 方向；mag 是跟出桿速度比的大小（停住≈0）
// 先碰到邊框、或前面沒有球：null
function poolAfter(g, ang, spin, hit) {
  hit = hit || poolAimHit(g, ang);
  const b = hit.ball == null ? null : g.balls.find(x => x.id === hit.ball);
  if (!b) return null;
  const ux = Math.sin(ang), uz = -Math.cos(ang), d = Math.hypot(b.x - hit.x, b.z - hit.z) || 1, nx = (b.x - hit.x) / d, nz = (b.z - hit.z) / d;
  const q = (1 + POOL.E_BALL) / 2 * Math.max(0, ux * nx + uz * nz), f = poolSpinK(Math.sign(spin || 0), hit.t);
  const vx = ux - q * nx + f * ux, vz = uz - q * nz + f * uz, mag = Math.hypot(vx, vz);
  return { x: hit.x, z: hit.z, dx: mag > 1e-9 ? vx / mag : 0, dz: mag > 1e-9 ? vz / mag : 0, mag };
}
// [12/13] 瞄準時：第一顆會碰到的那顆球被打出去的方向（碰到那一下兩顆球心的連線）和大小
// （跟出桿速度比：正面撞 (1＋E)/2≈0.98、切得越薄越小，跟 poolStep 的球碰球同一條）；
// stop＝它往前走多遠會碰到別顆球（球心距 2R；白球不算：碰到那一下白球在它後面），點畫到那裡為止。先碰到邊框、或前面沒有球：null
function poolTarget(g, ang, hit) {
  hit = hit || poolAimHit(g, ang);
  const b = hit.ball == null ? null : g.balls.find(x => x.id === hit.ball);
  if (!b) return null;
  const R = POOL.R, ux = Math.sin(ang), uz = -Math.cos(ang), d = Math.hypot(b.x - hit.x, b.z - hit.z) || 1, nx = (b.x - hit.x) / d, nz = (b.z - hit.z) / d;
  let stop = Infinity;
  for (const o of g.balls) {
    if (o === b || o.cue || !o.on) continue;
    const ox = b.x - o.x, oz = b.z - o.z, bq = ox * nx + oz * nz, disc = bq * bq - (ox * ox + oz * oz - 4 * R * R);
    if (disc < 0) continue;
    const t2 = -bq + Math.sqrt(disc);
    if (t2 > 0) stop = Math.min(stop, Math.max(0, -bq - Math.sqrt(disc)));   // 貼著、就在前面的球：0（一點都不畫）
  }
  return { id: b.id, x: b.x, z: b.z, dx: nx, dz: nz, mag: (1 + POOL.E_BALL) / 2 * Math.max(0, ux * nx + uz * nz), stop };
}

// ---------------- 唱歌：原創短曲、判定（純計算） ----------------
const KTV = { LEAD: 2.0, PERFECT: 0.07, GOOD: 0.16, FREQ: [262, 294, 330, 392, 440, 523, 587, 659] };
// [12/11] 六首（前三首跟以前一模一樣）。beats 每小節幾拍（3＝圓舞曲）、bars 幾小節、eighth 加半拍音的機率、
// hold 拉長音（下一拍不唱）的機率、lo hi 音域（KTV.FREQ 的第幾個音）、prog 伴奏每小節的低音（四小節一輪）
const KTV_PROG = { pop: [131, 98, 110, 87], waltz: [131, 87, 98, 131] };
const KTV_SONGS = [
  { name: '小鎮散步曲', bpm: 100 },
  { name: '磚頭進行曲', bpm: 112 },
  { name: '週末慢慢走', bpm: 92 },
  { name: '晴天曬棉被', bpm: 96, eighth: 0.12, hold: 0.3, lo: 0, hi: 5 },
  { name: '磚頭圓舞曲', bpm: 138, beats: 3, bars: 16, eighth: 0.08, lo: 2, hi: 7, prog: 'waltz' },
  { name: '巷口路燈亮了', bpm: 120, eighth: 0.6, lo: 1, hi: 7 },
];
const KTV_N = KTV_SONGS.length;
const ktvPace = bpm => bpm < 98 ? '慢慢的' : bpm < 115 ? '普通' : '輕快';
let KTV_ENTER = 'Enter';   // 選歌提示寫的按鍵名字（電腦版 App 改成 Mac 鍵盤上寫的 return）
// 第 k 首：前奏一小節＋bars 小節（偶爾加半拍、拉長音；每 4 小節最後一拍休息），旋律在音域裡小步走
function ktvSong(k) {
  k = ((Math.round(k) % KTV_N) + KTV_N) % KTV_N;
  const S = KTV_SONGS[k], bpm = S.bpm, beats = S.beats || 4, bars = S.bars || 12, eighth = S.eighth != null ? S.eighth : 0.3, hold = S.hold || 0;
  const lo = S.lo || 0, hi = S.hi != null ? S.hi : 7, lead = beats, rng = mgRng(77 + k * 101), spb = 60 / bpm, notes = [];
  let deg = clamp(2, lo, hi), rest = false;
  for (let bar = 0; bar < bars; bar++) for (let beat = 0; beat < beats; beat++) {
    if (beat === beats - 1 && bar % 4 === 3) { rest = false; continue; }   // 樂句最後一拍休息（拉長的音就蓋過去，不要帶到下一句）
    if (rest) { rest = false; continue; }   // 上一個音拉長了：這一拍不唱
    const b = lead + bar * beats + beat, n = { t: b * spb, d: deg, res: null };
    notes.push(n);
    if (hold && beat < beats - 1 && rng() < hold) { rest = true; n.long = true; }
    else if (bar % 4 !== 3 && rng() < eighth) notes.push({ t: (b + 0.5) * spb, d: clamp(deg + (rng() < 0.5 ? 1 : -1), lo, hi), res: null });
    deg = clamp(deg + Math.round((rng() - 0.5) * 3), lo, hi);
  }
  return { k, name: S.name, bpm, beats, bars, lead, prog: KTV_PROG[S.prog || 'pop'], notes, len: (lead + bars * beats + 2) * spb };
}
// 按下去：最近一個還沒判定的音符，差 0.07 秒內＝剛好、0.16 秒內＝不錯；太遠就當作沒按
function ktvJudge(song, now) {
  let best = null, bd = Infinity;
  for (const n of song.notes) { if (n.res) continue; const d = Math.abs(n.t - now); if (d < bd) { bd = d; best = n; } }
  if (!best || bd > KTV.GOOD) return null;
  best.res = bd <= KTV.PERFECT ? 'perfect' : 'good';
  return best;
}

// ---------------- 畫面零件（第一次用到才做；同一份幾何大家共用） ----------------
const MGX = { pin: null, ball: null, ballMat: null, base: null, baseMat: null, pool: null, poolMats: null };
function mgShared() {
  if (MGX.pin) return MGX;
  const pg = new Geo();
  inPinShape(pg, 0, 0, 0);
  MGX.pin = pg.build();
  MGX.ball = new THREE.IcosahedronGeometry(MG.RB, 1);
  MGX.ballMat = new THREE.MeshLambertMaterial({ flatShading: true });
  setLinColor(MGX.ballMat.color, 0x7E57C2);
  MGX.pool = new THREE.IcosahedronGeometry(POOL.R, 1);
  MGX.poolMats = [0xFFFFFF].concat(POOL_COLS).map(hex => { const mt = new THREE.MeshLambertMaterial({ flatShading: true }); setLinColor(mt.color, hex); return mt; });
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
  const m = { kind, S, k, ph: '', t: 0, objs: [], hidden: [], msg: '', frozen: false, acc: 0, camInit: false, camLook: null, hud: null, seed, clock: 0, snd: {}, sndAt: {}, sndAll: {}, sndList: [], batch0: null };
  mgShared();
  if (kind === 'bowling' && S.lanes && S.lanes[k]) bowlOpen(m, S.lanes[k]);
  else if (kind === 'batting' && S.cages && S.cages[k]) batOpen(m, S.cages[k], mgRng(seed));
  else if (kind === 'billiards' && S.tables && S.tables[k]) poolOpen(m, S.tables[k]);
  else if (kind === 'ktv' && S.screens && S.screens[k]) ktvOpen(m, S.screens[k], opt.song != null ? Number(opt.song) : (seed % 3));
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
  sfxStopLoops();
  for (const o of m.objs) { if (o.parent) o.parent.remove(o); if (o.userData.sign) { o.geometry.dispose(); releaseSign(o.userData.sign); } else if (!o.userData.shared && o.geometry) o.geometry.dispose(); }
  for (const o of m.hidden) o.visible = true;
  if (m.ghosted) for (const o of m.ghosted) o.material = MAT.atlas;
  if (m.hud) { m.hud.root.remove(); m.hud.meter.remove(); if (m.hud.moves) m.hud.moves.remove(); if (m.hud.lane) m.hud.lane.remove(); }
  player.group.rotation.z = 0;
  root.classList.remove('mini-on', 'mini-fly', 'mini-cheer');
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
  const kind = m.kind, k = m.k, seed = (m.seed + 0x9E3779B9) >>> 0, song = m.song ? m.song.k + 1 : null;
  endMini(true);
  return startMini(kind, k, { seed, song });   // 唱歌：換下一首
}

// ---------------- 保齡球：控制、畫面 ----------------
function bowlOpen(m, L) {
  m.L = L; m.g = bowlNew(L); m.ph = 'aim'; m.pos = 0; m.aim = 0; m.aimT = 0; m.power = 0; m.powT = 0; m.fixAim = null; m.fixPow = null; m.spin = 0;
  m.spot = [L.x, L.z1 + 0.3]; m.spotYaw = 0;
  // 這條球道原本的（不會動的）球瓶先藏起來，換成會動的
  const st = m.S.extras && m.S.extras['pins' + L.k];
  if (st) { st.visible = false; m.hidden.push(st); }
  const X = MGX;
  m.pinObjs = [];
  for (let k = 0; k < 10; k++) m.pinObjs.push(mgMesh(m, X.pin, MAT.atlas, true));
  m.ballObj = mgMesh(m, X.ball, X.ballMat, true);
  m.ballSeen = null;
  // 方向箭頭：直球一支；曲球各一支（前面直、後面往那邊彎，看得出會往哪邊曲）
  const arrowOf = spin => {
    const off = z => spin * 0.16 * Math.pow(Math.max(0, z - 0.45) / 1.07, 2);
    const o = mgGeoMesh(m, g => {
      for (let k = 0; k < 5; k++) { const z = 0.25 + k * 0.22; box(g, { x: off(z), y: 0, z: -z, w: 0.05, h: 0.012, d: 0.1, tile: TL.white, c: lin(0xF2C14E) }); }
      box(g, { x: off(1.42), y: 0, z: -1.42, w: 0.16, h: 0.012, d: 0.1, tile: TL.white, c: lin(0xF2C14E) });
      box(g, { x: off(1.52), y: 0, z: -1.52, w: 0.08, h: 0.012, d: 0.1, tile: TL.white, c: lin(0xF2C14E) });
    }, MAT.glow);
    o.castShadow = false;
    return o;
  };
  m.arrow = arrowOf(0);
  m.arrows = { '-1': arrowOf(-1), 0: m.arrow, 1: arrowOf(1) };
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
    if (m.t >= 0.34) { bowlLaunch(g, m.pos, m.aim, m.power, m.spin); m.ph = 'roll'; m.t = 0; }
  } else if (m.ph === 'roll') {
    bowlStep(g, h);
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
      else { bowlNextRack(g, m.rec.reset); m.ph = 'aim'; m.t = 0; m.aimT = 0; m.msg = ''; }
    }
  }
  mgDrain(m, g);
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
  // 球滾在球道上的聲音：跟著球速（慢的球也聽得到一點）；掉進溝裡聲音比較空，進了後面的坑就停
  const rolling = B && B.on && (m.ph === 'roll' || m.ph === 'settle') && B.z > L.z0 - 0.1, bsp = rolling ? Math.hypot(B.vx, B.vz) : 0;
  sfxRoll(rolling && bsp > 0.05 ? 0.35 + 0.65 * clamp(bsp / 4.2, 0, 1) : 0, !!(B && B.gut));
  const showArrow = m.ph === 'aim' || m.ph === 'power';
  for (const sp of [-1, 0, 1]) {
    const a = m.arrows[sp], on = showArrow && m.spin === sp;
    a.visible = on;
    if (on) { a.position.set(L.x + m.pos, MG.DECK_Y + 0.006, L.z1 - 0.1); a.rotation.set(0, -m.aim, 0); }
  }
}

// ---------------- 打擊練習：控制、畫面 ----------------
function batOpen(m, C, rng) {
  m.C = C; m.g = batNew(C, rng); m.ph = 'wait'; m.ball = null; m.swing = -1; m.hold = 0; m.judged = false; m.res = null; m.light = false; m.flashT = -1; m.judge = false;
  m.zone = 0; m.swingZone = 0; m.next = batNextZone(m.g);   // 揮的高低（每一球從中間開始）、下一球的高低
  m.speed = batSpeedPick;   // [12/12] 球速（−1 混合；這次開著的時候記住上次選的）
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
    if (m.t >= 1.1) { m.ball = batPitch(g, m.next, m.speed); m.ph = 'pitch'; m.t = 0; m.judged = false; m.res = null; m.light = false; m.msg = ''; mgSound(m, 'machine', 1); }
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
      else { m.ph = 'wait'; m.t = 0; m.ball = null; m.zone = 0; m.next = batNextZone(g); }
    }
  }
  mgDrain(m, g);
}
function batContact(m) {
  const b = m.ball, e = batTiming(b), d = (b.zone || 0) - m.swingZone, k0 = batJudge(e), k = batZoneJudge(k0, d);
  // 只有高低真的改了結果才提醒（時機本來就是滾地球、揮空的，不寫）
  const tip = k === k0 ? '' : d > 0 ? '（這球比較高）' : '（這球比較低）';
  m.judged = true; m.res = k; m.err = e;
  batLog(m.g, k);
  if (k === 'miss') { m.msg = '揮空，下一球' + tip; return; }
  batLaunch(m.g, b, k, e);
  m.ph = 'fly'; m.t = 0;
  m.msg = { homer: '全壘打！', hit: '安打！', grounder: '滾地球', foul: '界外球' }[k] + tip;
  mgSound(m, 'crack', 1, k);
}
function batAct(m) {
  if (m.ph !== 'wait' && m.ph !== 'pitch') return false;
  if (m.swing >= 0 && m.swing < 1) return false;
  m.swing = 0; m.hold = 0; m.swingZone = m.zone;
  m.judge = m.ph === 'pitch' && !m.judged;   // 球還沒出來就揮＝空揮練習，不算
  mgSound(m, 'swing', 1);
  return true;
}
function batSync(m) {
  const C = m.C, sw = batSwingCurve(m.swing < 0 ? 0 : m.swing, m.swingZone);
  // 主角站在本壘板左邊，面向東（本壘板），左肩對著投球機；揮棒時身體跟著轉
  player.x = C.x - 0.62; player.z = C.hz + 0.02; player.y = 0;
  player.yaw = -Math.PI / 2 + sw.body;
  player.armL.rotation.set(-1.0, 0, 0); player.armR.rotation.set(-1.0, 0, 0);
  player.bob.position.y = 0;
  syncPlayerMesh();
  m.bat.position.set(player.x + sw.fwd, sw.y, player.z + sw.side);
  m.bat.rotation.set(0, sw.yaw, sw.tilt, 'YZX');
  const b = m.ball;
  // [12/13] 球飛過來的時候提示列變淡（手機上提示會擋到球的後半段；CSS 只在手機排版 .compact 變淡，點它照樣能揮棒）
  root.classList.toggle('mini-fly', !!b && m.ph === 'pitch' && !m.judged);
  m.ballObj.visible = !!b && m.ph !== 'done';
  if (b) m.ballObj.position.set(b.x, b.y, b.z);
  m.lamp.visible = m.light; m.lampOff.visible = !m.light;
  m.flash.visible = m.flashT >= 0 && (reduceMotion() || Math.floor(m.flashT * 6) % 2 === 0);
}

// ---------------- 撞球：控制、畫面 ----------------
function poolOpen(m, T) {
  m.T = T; m.g = poolNew(T); m.ph = 'aim'; m.aim = 0; m.power = 0; m.powT = 0; m.fixAim = null; m.fixPow = null; m.spin = 0;
  m.spot = [T.x, T.z + 1.075 + 0.5]; m.spotYaw = 0;
  m.pp = [player.x, player.z];
  // 主角繞著球台走、常常就在鏡頭正下方：打撞球時畫成半透明（跟擋住視線的建築一樣），檯面一直看得清楚
  m.ghosted = [];
  player.group.traverse(o => { if (o.isMesh && o.material === MAT.atlas) { m.ghosted.push(o); o.material = MAT.ghost; } });
  const st = m.S.extras && m.S.extras['tbl' + T.k];
  if (st) { st.visible = false; m.hidden.push(st); }   // 不會動的球和吊燈（燈會擋住從上面看的鏡頭）
  m.ballObjs = m.g.balls.map(b => mgMesh(m, MGX.pool, MGX.poolMats[b.id], true));
  m.seen = m.g.balls.map(() => null);
  m.dots = [];
  const dg = new Geo();
  box(dg, { x: 0, y: 0, z: 0, w: 0.018, h: 0.004, d: 0.018, tile: TL.white, c: lin(0xFFF3C4) });
  const dgeo = dg.build();
  for (let k = 0; k < 18; k++) { const o = mgMesh(m, dgeo, MAT.glow, k > 0); o.castShadow = false; m.dots.push(o); }
  // 碰到之後白球大概往哪走：藍色小點（照桿法）
  const ag = new Geo();
  box(ag, { x: 0, y: 0, z: 0, w: 0.016, h: 0.004, d: 0.016, tile: TL.white, c: lin(0x6EC3FF) });
  const ageo = ag.build();
  m.after = [];
  for (let k = 0; k < 6; k++) { const o = mgMesh(m, ageo, MAT.glow, k > 0); o.castShadow = false; m.after.push(o); }
  // [12/13] 被打到的那顆球大概往哪走：黃色小點（比白球的藍點大一點；綠的在綠色檯面上太淡，比過五種顏色黃的最清楚）
  const tg = new Geo();
  box(tg, { x: 0, y: 0, z: 0, w: 0.02, h: 0.004, d: 0.02, tile: TL.white, c: lin(0xFFE066) });
  const tgeo = tg.build();
  m.target = [];
  for (let k = 0; k < POOL_TGT.N; k++) { const o = mgMesh(m, tgeo, MAT.glow, k > 0); o.castShadow = false; m.target.push(o); }
  m.ghost = mgGeoMesh(m, g => { const s = POOL.R * 2, t = 0.008; for (const sz of [-1, 1]) { box(g, { x: 0, y: 0, z: sz * (s / 2 - t / 2), w: s, h: 0.004, d: t, tile: TL.white, c: lin(0xFFF3C4) }); box(g, { x: sz * (s / 2 - t / 2), y: 0, z: 0, w: t, h: 0.004, d: s - 2 * t, tile: TL.white, c: lin(0xFFF3C4) }); } }, MAT.glow);
  m.ghost.castShadow = false;
  // [12/14] 白球可能會進洞：走進洞口範圍的那一點一個橘色框（直接進洞的時候瞄準線也停在那裡）
  m.pocketMark = mgGeoMesh(m, g => { const s = POOL.R * 2, t = 0.008; for (const sz of [-1, 1]) { box(g, { x: 0, y: 0, z: sz * (s / 2 - t / 2), w: s, h: 0.004, d: t, tile: TL.white, c: lin(0xF2A33A) }); box(g, { x: sz * (s / 2 - t / 2), y: 0, z: 0, w: t, h: 0.004, d: s - 2 * t, tile: TL.white, c: lin(0xF2A33A) }); } }, MAT.glow);
  m.pocketMark.castShadow = false;
  m.pocketMark.visible = false;
  // 球桿：本地 −z 朝出桿方向，桿頭在原點、桿尾往 +z 1.1 m
  m.cue = mgGeoMesh(m, g => {
    box(g, { x: 0, y: -0.006, z: 0.006, w: 0.012, h: 0.012, d: 0.012, tile: TL.paint, c: lin(0x3B82C4) });
    box(g, { x: 0, y: -0.008, z: 0.37, w: 0.016, h: 0.016, d: 0.72, tile: TL.plank, c: lin(0xE8CDA0) });
    box(g, { x: 0, y: -0.012, z: 0.92, w: 0.024, h: 0.024, d: 0.38, tile: TL.plank, c: lin(0x5A3E28) });
  });
}
function poolTick(m, h) {
  const g = m.g, T = m.T;
  m.t += h;
  if (m.ph === 'aim') {
    const turn = (keys.has('KeyD') || keys.has('ArrowRight') ? 1 : 0) - (keys.has('KeyA') || keys.has('ArrowLeft') ? 1 : 0);
    if (m.fixAim != null) m.aim = m.fixAim; else if (turn) m.aim += turn * 1.1 * h;
  } else if (m.ph === 'power') {
    m.powT += h;
    m.power = m.fixPow != null ? m.fixPow : 0.5 - 0.5 * Math.cos(m.powT * Math.PI * 2 / 1.4);
  } else if (m.ph === 'shoot') {
    if (m.t >= 0.16) { poolShoot(g, m.aim, m.power, m.spin); m.ph = 'roll'; m.t = 0; }
  } else if (m.ph === 'roll') {
    poolStep(g, h);
    if (!poolMoving(g) || m.t > 12) {
      for (const b of g.balls) b.vx = b.vz = 0;
      const n = g.lastPots.length;
      if (g.cueIn) poolRespot(g);
      m.msg = g.cueIn ? '白球掉進洞了，放回來' + (n ? '（也進了 ' + n + ' 顆）' : '') : n ? '進了 ' + n + ' 顆！' : '';
      if (n) beep(SND.strike);
      m.ph = 'result'; m.t = 0;
    }
  } else if (m.ph === 'result') {
    if (m.t > 1.0) {
      if (g.potted.length >= POOL.BALLS) { m.ph = 'done'; m.t = 0; miniEndCard(m); }
      else { m.ph = 'aim'; m.t = 0; m.msg = ''; }
    }
  }
  mgDrain(m, g);
  // 主角走到白球後面、球台外面（面向出桿方向）
  if (m.ph === 'aim' || m.ph === 'power' || m.ph === 'shoot') {
    const c = g.balls[0], dx = Math.sin(m.aim), dz = -Math.cos(m.aim);
    let px = T.x + c.x - dx * 0.95, pz = T.z + c.z - dz * 0.95;
    const ex = 0.575 + 0.42, ez = 1.075 + 0.42, rx = px - T.x, rz = pz - T.z;
    if (Math.abs(rx) < ex && Math.abs(rz) < ez) { if (ex - Math.abs(rx) < ez - Math.abs(rz)) px = T.x + Math.sign(rx || 1) * ex; else pz = T.z + Math.sign(rz || 1) * ez; }
    const RM = m.S.room;
    px = clamp(px, -RM.w / 2 + 0.36, RM.w / 2 - 0.36); pz = clamp(pz, -RM.d / 2 + 0.36, RM.d / 2 - 0.36);
    const k = 1 - Math.exp(-6 * h);
    m.pp[0] += (px - m.pp[0]) * k; m.pp[1] += (pz - m.pp[1]) * k;
  }
}
function poolAct(m) {
  if (m.ph === 'aim') { if (m.fixAim != null) m.aim = m.fixAim; m.ph = 'power'; m.t = 0; m.powT = 0; m.power = m.fixPow != null ? m.fixPow : 0; beep(SND.tick); return true; }
  if (m.ph === 'power') { m.ph = 'shoot'; m.t = 0; m.msg = ''; return true; }
  return false;
}
function poolSync(m) {
  const g = m.g, T = m.T, R = POOL.R;
  g.balls.forEach((b, k) => {
    const o = m.ballObjs[k];
    o.visible = b.on;
    if (!b.on) { m.seen[k] = null; return; }
    const x = T.x + b.x, z = T.z + b.z, sp = m.seen[k];
    if (sp) { const dx = x - sp[0], dz = z - sp[1], d = Math.hypot(dx, dz); if (d > 1e-5 && d < 1) { TMP.v3.set(dz / d, 0, -dx / d); TMP.q.setFromAxisAngle(TMP.v3, d / R); o.quaternion.premultiply(TMP.q); } }
    o.position.set(x, T.y + R, z);
    m.seen[k] = [x, z];
  });
  const aiming = m.ph === 'aim' || m.ph === 'power' || m.ph === 'shoot', c = g.balls[0], dx = Math.sin(m.aim), dz = -Math.cos(m.aim);
  const hit = aiming ? poolAimHit(g, m.aim) : null;
  m.dots.forEach((o, k) => {
    const t = 0.06 + k * 0.05;
    o.visible = !!hit && m.ph !== 'shoot' && t < hit.t;
    if (o.visible) o.position.set(T.x + c.x + dx * t, T.y + POOL_DOT_Y.aim, T.z + c.z + dz * t);
  });
  m.ghost.visible = !!hit && m.ph !== 'shoot' && hit.ball != null && hit.t < 0.06 + 18 * 0.05;
  if (m.ghost.visible) m.ghost.position.set(T.x + hit.x, T.y + 0.003, T.z + hit.z);
  // [12/14] 這個方向白球可能會進洞：走進洞口範圍的那一點畫橘框、上面那行寫出來（洞口比瞄準線遠的時候也寫：只是框看不到）
  m.pocketWarn = !!hit && m.ph !== 'shoot' && !!hit.pocket;
  m.pocketMark.visible = m.pocketWarn && hit.md < 0.06 + 18 * 0.05;
  if (m.pocketMark.visible) m.pocketMark.position.set(T.x + hit.mx, T.y + 0.003, T.z + hit.mz);
  // 碰到之後的路：最多 6 點，越快越長；停住（定桿正面撞）就沒有；出了檯面就不畫
  const aft = m.ghost.visible ? poolAfter(g, m.aim, m.spin, hit) : null, na = aft ? Math.round(6 * Math.min(1, aft.mag / 0.5)) : 0;
  let cut = false;
  m.after.forEach((o, k) => {
    const t = 0.055 + k * 0.045, ax = aft ? aft.x + aft.dx * t : 0, az = aft ? aft.z + aft.dz * t : 0;
    if (k >= na || Math.abs(ax) > T.HX - R || Math.abs(az) > T.HZ - R) cut = true;
    o.visible = !cut;
    if (o.visible) o.position.set(T.x + ax, T.y + POOL_DOT_Y.after, T.z + az);
  });
  m.afterN = m.after.filter(o => o.visible).length;
  // [12/13] 被打到的那顆球的路：從球的邊緣往外最多 POOL_TGT.N 點；切得越薄越短（正面撞全畫）；
  // 碰到別顆球、邊框那裡就停；掉進洞的那一點留著、後面不畫（洞口的球也看得到往洞裡走）
  const tgt = m.ghost.visible ? poolTarget(g, m.aim, hit) : null, nt = tgt ? Math.round(POOL_TGT.N * Math.min(1, tgt.mag / POOL_TGT.FULL)) : 0;
  const pk = tgt ? poolPockets(T) : null;
  let tcut = false;
  m.target.forEach((o, k) => {
    const t = R + POOL_TGT.GAP + k * POOL_TGT.STEP, tx = tgt ? tgt.x + tgt.dx * t : 0, tz = tgt ? tgt.z + tgt.dz * t : 0;
    let pocket = false;
    if (!tcut) {
      if (k >= nt || t > tgt.stop) tcut = true;
      else {
        pocket = pk.some(p => Math.hypot(tx - p[0], tz - p[1]) < p[2]);
        if (!pocket && (Math.abs(tx) > T.HX - R || Math.abs(tz) > T.HZ - R)) tcut = true;
      }
    }
    o.visible = !tcut;
    if (o.visible) o.position.set(T.x + tx, T.y + POOL_DOT_Y.target, T.z + tz);
    if (pocket) tcut = true;
  });
  m.targetN = m.target.filter(o => o.visible).length;
  m.cue.visible = aiming;
  if (aiming) {
    let pull = 0.04;
    if (m.ph === 'power') pull = 0.04 + m.power * 0.2;
    else if (m.ph === 'shoot') pull = (0.04 + m.power * 0.2) * (1 - clamp(m.t / 0.16, 0, 1)) - 0.005;
    const back = R + pull;
    m.cue.position.set(T.x + c.x - dx * back, T.y + R + 0.01 + m.spin * 0.015, T.z + c.z - dz * back);   // 推桿打白球上面、拉桿打下面
    m.cue.rotation.set(-0.07, -m.aim, 0, 'YXZ');
  }
  // 主角（站在白球後面、雙手往前握桿）
  player.x = m.pp[0]; player.z = m.pp[1]; player.y = 0;
  const fx = T.x + c.x - player.x, fz = T.z + c.z - player.z;
  if (Math.hypot(fx, fz) > 0.05 && aiming) player.yaw = Math.atan2(-fx, -fz);
  player.armL.rotation.set(-0.9, 0, 0); player.armR.rotation.set(-0.7, 0, 0);
  player.bob.position.y = m.ph === 'power' || m.ph === 'shoot' ? -0.12 : 0;
  syncPlayerMesh();
}

// ---------------- 唱歌：控制、畫面 ----------------
function ktvOpen(m, V, songK) {
  m.V = V; m.song = ktvSong(songK); m.ph = 'play'; m.t = -1.5; m.perfect = 0; m.good = 0; m.flashT = -1; m.lastRes = null; m.played = 0; m.beatsHeard = 0;
  m.spot = V.spot.slice(); m.spotYaw = Math.PI / 2;
  // 螢幕上方：歌名（招牌字）
  const sg = makeSign('♪ ' + m.song.name, '#3B2A6E', Math.min(2.4, V.w), 0.42, { role: 'ktvTitle' });
  sg.position.set(V.x, V.y, V.z); sg.rotation.y = Math.PI / 2;
  m.S.group.add(sg); m.objs.push(sg); m.titleSign = sg;
  // 手上的麥克風
  m.mic = mgGeoMesh(m, g => { box(g, { x: 0, y: 0, z: 0, w: 0.05, h: 0.16, d: 0.05, tile: TL.metal, c: lin(0x2B2B35) }); box(g, { x: 0, y: 0.16, z: 0, w: 0.08, h: 0.08, d: 0.08, tile: TL.metal, c: lin(0xC9CED8) }); });
}
// [12/14] 唱完放一小段煙火（KTV_CHEER.T 秒）再出結算卡；減少動態效果時不放、直接結算；放的時候點一下（空白鍵）直接看結果
// SPOTS：每一束在螢幕前面哪裡炸（z＝螢幕寬的幾倍、y 高度）：左右兩邊各一束、上面中間一束（主角站在螢幕正前方，中間低的會被頭擋住）
// FRONT：離螢幕多遠炸（大間店螢幕兩邊落地音箱的前面，火花往下掉也不會穿進音箱）
const KTV_CHEER = { T: 1.6, SPARKS: 12, LIFE: 0.9, SPEED: 0.85, G: 0.7, SIZE: 0.07, FRONT: 0.65, SPOTS: [[-0.38, 1.85], [0.38, 1.95], [0, 2.5]], COLS: [0xF2C14E, 0x2DE0E8, 0x9B6BFF, 0xFFFFFF] };
// 一顆火花在 LIFE 秒內最多往上升多高（vy：一開始往上的速度）；ktvVyFor 反過來：最多升 room 公尺的話，往上的速度最多多少
const ktvRise = vy => { const G = KTV_CHEER.G, L = KTV_CHEER.LIFE; return vy <= 0 ? 0 : vy < G * L ? vy * vy / (2 * G) : vy * L - G * L * L / 2; };
const ktvVyFor = room => { const G = KTV_CHEER.G, L = KTV_CHEER.LIFE, r = Math.max(0, room), v = Math.sqrt(2 * G * r); return v < G * L ? v : (r + G * L * L / 2) / L; };
function ktvFireworks(m) {
  const V = m.V, rng = mgRng((m.seed ^ 0x5F3759DF) >>> 0), z = KTV_CHEER.SIZE;
  const geos = KTV_CHEER.COLS.map(c => { const g = new Geo(); box(g, { x: 0, y: -z / 2, z: 0, w: z, h: z, d: z, tile: TL.white, c: lin(c) }); return g.build(); });
  m.sparks = [];
  for (let b = 0; b < KTV_CHEER.SPOTS.length; b++) {
    const [fz, fy] = KTV_CHEER.SPOTS[b], bx = V.x + KTV_CHEER.FRONT, by = fy + rng() * 0.1, bz = V.z + fz * V.w, t0 = b * 0.3;
    // 不碰到天花板：這一束往上的速度一起縮（炸得最高、飛得最快的那顆也到不了），樣子還是一圈、只是上半圈扁一點
    const kUp = Math.min(1, ktvVyFor(IN.H - 0.05 - z / 2 - (fy + 0.1)) / (KTV_CHEER.SPEED * 1.25));
    for (let k = 0; k < KTV_CHEER.SPARKS; k++) {
      const a = (k + rng() * 0.5) / KTV_CHEER.SPARKS * Math.PI * 2, sp = KTV_CHEER.SPEED * (0.75 + rng() * 0.5), ci = (b + k) % geos.length;
      const o = mgMesh(m, geos[ci], MAT.glow, m.sparks.some(x => x.ci === ci));
      o.castShadow = false; o.visible = false;
      const vy = Math.sin(a) * sp;
      m.sparks.push({ o, ci, bx, by, bz, vx: (rng() - 0.5) * 0.2, vy: vy > 0 ? vy * kUp : vy, vz: Math.cos(a) * sp, t0 });
    }
  }
  mgSound(m, 'chime', 0.6);
}
// 煙火放完（或點了直接看結果、或放到一半改成減少動態效果）：火花收起來、上面的面板變回來、出結算卡
function ktvCheerEnd(m) {
  m.ph = 'done';
  if (m.sparks) for (const sp of m.sparks) sp.o.visible = false;
  root.classList.remove('mini-cheer');
  miniEndCard(m);
}
function ktvTick(m, h) {
  const S = m.song;
  if (m.ph === 'cheer') {
    m.cheerT += h;
    if (reduceMotion() || m.cheerT >= KTV_CHEER.T) ktvCheerEnd(m);
    return;
  }
  if (m.ph !== 'play') return;
  const t0 = m.t;
  m.t += h;
  if (m.flashT >= 0) { m.flashT += h; if (m.flashT > 0.5) m.flashT = -1; }
  // 旋律：音符走到黃線那一刻響（音效開著才有；拉長的音響久一點）
  for (const n of S.notes) if (n.t > t0 && n.t <= m.t) { m.played++; mgSound(m, 'note', 1, [KTV.FREQ[n.d], n.long ? Math.min(0.6, 96 / S.bpm) : Math.min(0.28, 30 / S.bpm)]); }
  // 伴奏：前奏一小節數拍子（輕輕的），之後每小節第一拍低音＋大鼓、剩下的拍子輕輕的；歌唱完就停
  const spb = 60 / S.bpm, b0 = Math.floor(t0 / spb), b1 = Math.floor(m.t / spb), end = S.lead + S.bars * S.beats;
  for (let b = Math.max(0, b0 + 1); b <= b1 && b < end; b++) {
    m.beatsHeard++;
    if (b < S.lead) { mgSound(m, 'hat', 0.8); continue; }
    const bar = Math.floor((b - S.lead) / S.beats), beat = (b - S.lead) % S.beats;
    if (beat === 0) { mgSound(m, 'bass', 1, S.prog[bar % 4]); mgSound(m, 'kick', 1); } else mgSound(m, 'hat', 0.6);
  }
  if (m.t >= S.len) {
    m.t = S.len;
    if (reduceMotion()) ktvCheerEnd(m);
    else { m.ph = 'cheer'; m.cheerT = 0; ktvFireworks(m); }
  }
}
function ktvAct(m) {
  if (m.ph === 'cheer') { ktvCheerEnd(m); return true; }   // [12/14] 放煙火的時候點一下：直接看結果
  if (m.ph !== 'play') return false;
  const n = ktvJudge(m.song, m.t);
  if (!n) return true;   // 沒有音符在附近：當作空按，不算什麼
  if (n.res === 'perfect') m.perfect++; else m.good++;
  m.lastRes = n.res; m.flashT = 0;
  m.msg = n.res === 'perfect' ? '剛好！' : '不錯！';
  return true;
}
function ktvSync(m) {
  const V = m.V, spb = 60 / m.song.bpm, beat = m.t / spb, rm = reduceMotion();
  player.x = V.spot[0]; player.z = V.spot[1]; player.y = 0; player.yaw = Math.PI / 2;
  const sway = rm || m.t < 0 ? 0 : Math.sin(beat * Math.PI) * 0.06;
  player.bob.position.y = rm || m.t < 0 ? 0 : Math.abs(Math.sin(beat * Math.PI)) * 0.03;
  player.armR.rotation.set(-1.9, 0, 0);   // 拿麥克風的手舉起來
  player.armL.rotation.set(m.flashT >= 0 && !rm ? -2.4 : -0.2, 0, 0);
  player.group.rotation.z = sway;
  syncPlayerMesh();
  player.group.rotation.z = sway;
  // 麥克風在舉起來的那隻手上（主角面向 −x；舉起來的手在 +z 那一側、往前 0.42 m），頭往主角的臉傾
  m.mic.position.set(player.x - 0.42, 1.12 + player.bob.position.y, player.z + 0.34);
  m.mic.rotation.set(0, 0, -0.6);
  // [12/14] 唱完的煙火：每一束晚 0.3 秒炸開，往四面散、慢慢往下掉、越來越小；放的時候上面的面板變淡（手機橫拿、視窗矮的時候煙火在面板後面）
  root.classList.toggle('mini-cheer', m.ph === 'cheer' && !rm);
  if (m.sparks) for (const sp of m.sparks) {
    const lt = m.ph === 'cheer' && !rm ? m.cheerT - sp.t0 : -1;
    sp.o.visible = lt >= 0 && lt < KTV_CHEER.LIFE;
    if (!sp.o.visible) continue;
    sp.o.position.set(sp.bx + sp.vx * lt, sp.by + sp.vy * lt - 0.5 * KTV_CHEER.G * lt * lt, sp.bz + sp.vz * lt);
    sp.o.scale.setScalar(Math.max(0.05, 1 - lt / KTV_CHEER.LIFE));
  }
}

// [12/11] 選歌：大螢幕前按空白鍵先選一首（上下鍵移、Enter 或數字鍵 1～6 選、手機直接點）；Esc 或〔先不唱〕關掉
// focusK：游標先停在哪一首（再唱一首＝下一首）
function openKtvPicker(lane, focusK) {
  const S = inShop;
  if (!S || !S.screens || !S.screens[lane] || mini || curSheet) return false;
  const songs = KTV_SONGS.map((x, k) => ktvSong(k)), fk = ((Math.round(focusK || 0) % KTV_N) + KTV_N) % KTV_N;
  const pick = k => { closeSheet(); startMini('ktv', lane, { song: k }); };
  const rows = songs.map((sg, k) => {
    const b = btn(null, { tid: 'ktv-song-' + k, 'data-song': String(k), 'aria-label': sg.name + '，' + ktvPace(sg.bpm) + (sg.beats === 3 ? '，三拍子' : '') + '，大約 ' + Math.round(sg.len) + ' 秒，' + sg.notes.length + ' 個音', onclick: () => pick(k) }, 'ktv-row');
    b.append(h('b', { class: 'kr-name', text: '♪ ' + sg.name }), h('span', { class: 'kr-sub', text: ktvPace(sg.bpm) + (sg.beats === 3 ? '・三拍子' : '') + '・大約 ' + Math.round(sg.len) + ' 秒・' + sg.notes.length + ' 個音' }));
    b.append(h('span', { class: 'k', text: String(k + 1) }));
    return b;
  });
  const list = h('div', { class: 'ktv-list', tid: 'ktv-list', role: 'group', 'aria-label': '歌單' }, rows);
  let cur = fk;   // 游標在哪一首（點到空白處、標題，焦點離開歌單也記得）
  rows.forEach((r, k) => r.addEventListener('focus', () => { cur = k; }));
  // 雙擊〔再唱一首〕、連點兩下〔選歌〕：第二下會落在剛跳出來的歌單上，前 0.4 秒的點擊不算（鍵盤照樣馬上有用）
  const sheet = openSheet({ kind: 'ktv-pick', title: '選一首歌', sub: '都是小鎮自己的原創短曲，' + (isTouch ? '點一首就開始。' : '上下鍵選、按 ' + KTV_ENTER + ' 開始（也可以按數字鍵）。'),
    body: [list], actions: [closeBtn('先不唱')], focus: rows[fk], settleMs: 400 });
  // 鍵盤（整個對話框都聽，焦點不在歌上也有用）：↑↓ 一次一列（兩欄的時候一次跳一列）、←→ 前後一首、Enter 唱游標那一首、數字鍵直接唱
  sheet.panel.addEventListener('keydown', e => {
    if (e.ctrlKey || e.metaKey || e.altKey) return;
    const i = rows.indexOf(document.activeElement), c = e.code;
    if (c === 'ArrowDown' || c === 'ArrowUp' || c === 'ArrowLeft' || c === 'ArrowRight') {
      e.preventDefault(); e.stopPropagation();
      if (i < 0) { rows[cur].focus(); return; }
      const cs = getComputedStyle(list), cols = cs.display === 'grid' ? Math.max(1, cs.gridTemplateColumns.split(' ').length) : 1;
      const step = c === 'ArrowDown' ? cols : c === 'ArrowUp' ? -cols : c === 'ArrowRight' ? 1 : -1;
      rows[((i + step) % KTV_N + KTV_N) % KTV_N].focus();
      return;
    }
    if ((c === 'Enter' || c === 'NumpadEnter') && i < 0 && !(document.activeElement && document.activeElement.tagName === 'BUTTON')) { e.preventDefault(); e.stopPropagation(); if (!e.repeat) pick(cur); return; }
    const dg = /^(Digit|Numpad)([1-9])$/.exec(c);
    if (dg && Number(dg[2]) <= KTV_N) { e.preventDefault(); e.stopPropagation(); if (!e.repeat) pick(Number(dg[2]) - 1); }
  });
  try { rows[fk].scrollIntoView({ block: 'nearest' }); } catch (e) { /* 不影響 */ }   // 游標停的那一首（例：再唱一首的下一首）捲到看得見
  return true;
}

// ---------------- 共用：聲音、每一格、快轉、鏡頭、按鍵 ----------------
// 同一種聲音最密多久一次（秒，照遊戲裡的時間）：全倒、開球一下子撞很多次，跳過太密的才不會糊成一團
const MG_SND_GAP = { ballpin: 0.05, pin: 0.03, down: 0.04, pit: 0.1, pinpit: 0.1, click: 0.025, rail: 0.04, pocket: 0.06, thud: 0.06, bounce: 0.05, net: 0.08 };
// 球瓶、球互撞很密的時候不是丟掉，而是往後排到下一個空檔（最多晚 MG_SND_LAG 秒）：聽起來像一陣嘩啦，不會擠成一聲
const MG_SND_DEFER = { pin: 1, down: 1, click: 1 }, MG_SND_LAG = 0.09;
// m.snd：每一種聲音播了幾次（聲音關著也照數，測試看）；sndAll 包含太密被丟掉的；sndList 最近 400 個 [名字, 遊戲裡的時間, 晚幾秒]
// 真的出聲要〔設定 › 聲音〕打開（sfx 自己看）
// 一格畫面裡會算好幾步（最多 0.1 秒）：那幾步的聲音照它在這一格裡的時間往後排（m.batch0＝這一格開始的時間），不會全部擠在同一刻
function mgSound(m, name, v, k) {
  m.sndAll[name] = (m.sndAll[name] || 0) + 1;
  const gap = MG_SND_GAP[name] || 0, at = m.sndAt[name];
  let delay = 0;
  if (gap && at != null && m.clock - at < gap) {
    if (!MG_SND_DEFER[name]) return;
    delay = at + gap - m.clock;
    if (delay > MG_SND_LAG) return;
  }
  m.sndAt[name] = m.clock + delay;
  m.snd[name] = (m.snd[name] || 0) + 1;
  m.sndList.push([name, m.clock + delay, delay]);
  if (m.sndList.length > 400) m.sndList.splice(0, m.sndList.length - 400);
  sfx(name, v, k, delay + (m.batch0 != null ? Math.max(0, m.clock - m.batch0) : 0));
}
function mgDrain(m, g) {
  if (!g || !g.ev || !g.ev.length) return;
  for (const e of g.ev) mgSound(m, e[0], e[1], e[2]);
  g.ev.length = 0;
}
function miniStepOnce(m, h) { m.clock += h; if (m.kind === 'bowling') bowlTick(m, h); else if (m.kind === 'billiards') poolTick(m, h); else if (m.kind === 'ktv') ktvTick(m, h); else batTick(m, h); }
function miniSync(m) { if (m.kind === 'bowling') bowlSync(m); else if (m.kind === 'billiards') poolSync(m); else if (m.kind === 'ktv') ktvSync(m); else batSync(m); miniHudUpdate(m); }
function miniTick(dt) {
  const m = mini;
  if (!m) return;
  if (curSheet) { sfxRoll(0); return; }   // 開著對話框（設定、結算）：滾動的聲音先停
  if (!m.frozen) {
    m.acc = Math.min(m.acc + dt, 0.1);
    m.batch0 = m.clock;
    while (m.acc >= MG.DT && mini === m) { m.acc -= MG.DT; miniStepOnce(m, MG.DT); }
    m.batch0 = null;   // 按鍵、點畫面當下的聲音（例：揮棒）不用往後排
  }
  if (mini === m) miniSync(m);
}
// 測試用：不看時間，直接往前算 sec 秒
function miniSim(sec) {
  const m = mini;
  if (!m) return null;
  const n = Math.round(sec / MG.DT);
  sfxMute++;   // 快轉：聲音照數（m.snd），但不真的播
  try {
    for (let k = 0; k < n && mini === m && !curSheet; k++) miniStepOnce(m, MG.DT);
    if (mini === m) miniSync(m);
  } finally { sfxMute--; }
  return miniInfo();
}
function miniAction() {
  const m = mini;
  if (!m || curSheet) return false;
  const ok = m.kind === 'bowling' ? bowlAct(m) : m.kind === 'billiards' ? poolAct(m) : m.kind === 'ktv' ? ktvAct(m) : batAct(m);
  if (ok) { lastPromptKey = '#'; updateTarget(); miniHudUpdate(m); }
  return ok;
}
// 保齡球換曲球：直球 → 往左曲 → 往右曲 → 直球；撞球換桿法：定桿 → 推桿 → 拉桿 → 定桿
// （Q 鍵、手機左下那顆；定方向之前才能換）
const BOWL_SPIN = { '-1': '往左曲', 0: '直球', 1: '往右曲' }, POOL_SPIN = { '-1': '拉桿', 0: '定桿', 1: '推桿' };
function miniSpin() {
  const m = mini;
  if (!m || (m.kind !== 'bowling' && m.kind !== 'billiards') || m.ph !== 'aim' || curSheet) return false;
  if (m.kind === 'bowling') m.spin = m.spin === 0 ? -1 : m.spin === -1 ? 1 : 0;
  else m.spin = m.spin === 0 ? 1 : m.spin === 1 ? -1 : 0;
  beep(SND.tick);
  if (m.hud) m.hud.key = '';
  miniSync(m);
  return true;
}
// [12/10] 打擊練習選高低：W／↑ 往上一格、S／↓ 往下一格；〔高〕〔中〕〔低〕直接選（abs）。等球、投球的時候才能換，揮棒中不能換
function miniZone(v, abs) {
  const m = mini;
  if (!m || m.kind !== 'batting' || curSheet || (m.ph !== 'wait' && m.ph !== 'pitch') || (m.swing >= 0 && m.swing < 1)) return false;
  const z = clamp(abs ? Math.round(v) : m.zone + v, -1, 1);
  if (z === m.zone) return false;
  m.zone = z;
  beep(SND.tick);
  if (m.hud) m.hud.key = '';
  miniSync(m);
  return true;
}
// [12/12] 打擊練習換球速：混合 → 慢 → 中 → 快 → 混合（Q 鍵、左下〔球速〕）。打完之前隨時可以換，從下一球開始算
function miniSpeed() {
  const m = mini;
  if (!m || m.kind !== 'batting' || curSheet || m.ph === 'done') return false;
  m.speed = m.speed === -1 ? 0 : m.speed === 0 ? 1 : m.speed === 1 ? 2 : -1;
  batSpeedPick = m.speed;
  beep(SND.tick);
  if (m.hud) m.hud.key = '';
  miniSync(m);
  return true;
}
// 保齡球左右移站位（面板上的按鈕、手機用）
function miniNudge(dir) {
  const m = mini;
  if (!m || m.ph !== 'aim') return;
  if (m.kind === 'bowling') m.pos = clamp(m.pos + dir * 0.08, -MG.POS_MAX, MG.POS_MAX);
  else if (m.kind === 'billiards' && m.fixAim == null) m.aim += dir * 0.045;   // 手機：一下轉 2.6 度
  else return;
  miniSync(m);
}
// 玩的時候的「目標」：提示列寫怎麼操作，手機右下按鈕寫動作
function miniTarget() {
  const m = mini, pre = isTouch ? '點右下按鈕' : '按空白鍵';
  if (m.kind === 'bowling') {
    if (m.ph === 'aim') return { kind: 'mini', id: 'mini-aim', label: '保齡球', prompt: pre + '定方向' + (isTouch ? '（左下可以左右移、換曲球）' : '（A／D 左右移、Q 換曲球）'), action: '定方向' };
    if (m.ph === 'power') return { kind: 'mini', id: 'mini-power', label: '保齡球', prompt: pre + '照力道條出手', action: '出手' };
    return null;
  }
  if (m.kind === 'ktv') return m.ph === 'play' ? { kind: 'mini', id: 'mini-sing', label: '唱歌', prompt: pre + '：音符滑到黃線的時候按', action: '按' }
    : m.ph === 'cheer' ? { kind: 'mini', id: 'mini-skip', label: '唱歌', prompt: pre + '直接看結果', action: '看結果' } : null;   // [12/14] 放煙火的時候
  if (m.kind === 'billiards') {
    if (m.ph === 'aim') return { kind: 'mini', id: 'mini-aim', label: '撞球', prompt: pre + '定方向' + (isTouch ? '（左下可以轉方向、換桿法）' : '（A／D 轉方向、Q 換桿法）'), action: '定方向' };
    if (m.ph === 'power') return { kind: 'mini', id: 'mini-power', label: '撞球', prompt: pre + '照力道條出桿', action: '出桿' };
    return null;
  }
  if (m.ph === 'wait' || m.ph === 'pitch') return { kind: 'mini', id: 'mini-swing', label: '打擊練習', prompt: pre + '揮棒（球飛到本壘板前面時；' + (isTouch ? '左下選高低' : 'W／S 選高低、Q 換球速') + '）', action: '揮棒' };   // 手機的〔球速〕按鈕自己寫著球速，提示不加字（多一行會擋到球）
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
  } else if (m.kind === 'ktv') {
    // 主角右後方、看大螢幕（螢幕在西牆）
    const V = m.V;
    px = V.x + 4.9; py = 2.15; pz = V.z + 1.8; lx = V.x; ly = 1.55; lz = V.z - 0.05;
  } else if (m.kind === 'billiards') {
    // 球台正上方偏開球那一頭、比天花板高（天花板會自己藏起來）往下看：吊燈收起來了；主角繞到哪裡都在鏡頭下方很遠，不擋檯面
    const T = m.T;
    px = T.x; py = T.y + 2.75; pz = T.z + 1.05; lx = T.x; ly = T.y; lz = T.z - 0.1;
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
  const title = m.kind === 'bowling' ? '保齡球・一局 ' + MG.FRAMES + ' 格' : m.kind === 'billiards' ? '撞球・打進 ' + POOL.BALLS + ' 顆' : m.kind === 'ktv' ? '唱歌・' + m.song.name : '打擊練習・一輪 ' + MG.PITCHES + ' 球';
  const quit = btn('不玩了', { tid: 'mini-quit', onclick: () => { endMini(); focusCanvas(); } }, 'mh-quit');
  quit.append(h('span', { class: 'k', text: 'Esc' }));
  const board = h('div', { class: 'mh-board', tid: 'mini-board' });
  const line = h('div', { class: 'mh-line', tid: 'mini-line' });
  const msg = h('div', { class: 'mh-msg', tid: 'mini-msg', role: 'status', 'aria-live': 'polite' });
  const root = h('div', { id: 'mini-hud', tid: 'mini-hud', 'data-kind': m.kind }, h('div', { class: 'mh-top' }, h('b', { class: 'mh-title', text: title }), quit), board, line, msg);
  const meter = h('div', { id: 'mini-meter', tid: 'mini-meter', hidden: true }, h('span', { text: '力道' }), h('div', { class: 'mm-bar' }, h('i')));
  el.hud.append(root, meter);
  // 唱歌：下面一條音符軌道（黃線在左邊，音符從右邊滑過來）
  let lane = null;
  if (m.kind === 'ktv') {
    lane = h('div', { id: 'mini-lane', tid: 'mini-lane', 'aria-hidden': 'true' }, h('i', { class: 'ml-ring' }));
    const notes = [];
    for (let k = 0; k < 14; k++) { const d = h('b', { class: 'ml-note' }); d.hidden = true; lane.append(d); notes.push(d); }
    el.hud.append(lane);
    lane.notes = notes;
  }
  // 保齡球左右移：左下角兩顆（手機在原本搖桿的位置）
  let moves = null;
  if (m.kind === 'bowling' || m.kind === 'billiards') {
    const pool = m.kind === 'billiards';
    moves = h('div', { id: 'mini-moves', tid: 'mini-moves' }, btn(pool ? '◀ 左轉' : '◀ 往左', { tid: 'mini-left', onclick: () => miniNudge(-1) }, 'mh-mv'), btn(pool ? '右轉 ▶' : '往右 ▶', { tid: 'mini-right', onclick: () => miniNudge(1) }, 'mh-mv'));
    // [12/9] 保齡球〔曲球：直球〕、[12/10] 撞球〔桿法：定桿〕：按一下換一種（電腦是 Q 鍵）
    moves.append(btn(pool ? '桿法：定桿' : '曲球：直球', { tid: 'mini-spin', onclick: () => { miniSpin(); miniHudUpdate(m); } }, 'mh-mv mh-spin'));
    el.hud.append(moves);
  } else if (m.kind === 'batting') {
    // [12/10] 打擊練習：左下直的一排〔高〕〔中〕〔低〕（電腦是 W／S）；選到的變黃，下一球的高低旁邊有一顆白球
    // [12/12] 最下面多一顆〔球速：混合〕（電腦是 Q）：混合 → 慢 → 中 → 快；跟高低那三顆隔開一點，打出去之後也能換（不變淡）
    const zones = h('div', { class: 'mh-zgrp', role: 'group', 'aria-label': '揮棒的高低' }, [1, 0, -1].map(z => {
      const b = btn(z > 0 ? '高' : z < 0 ? '低' : '中', { tid: 'mini-zone-' + (z > 0 ? 'high' : z < 0 ? 'low' : 'mid'), 'data-zone': String(z), 'aria-pressed': String(z === 0), onclick: () => { miniZone(z, true); miniHudUpdate(m); } }, 'mh-mv mh-zone');
      if (z) b.append(h('span', { class: 'k', text: z > 0 ? 'W' : 'S' }));
      return b;
    }));
    const spd = btn('', { tid: 'mini-speed', onclick: () => { miniSpeed(); miniHudUpdate(m); } }, 'mh-mv mh-speed');
    spd.append(h('span', { class: 'sp-v', text: '球速：' + BAT_SPEED[m.speed] }), h('span', { class: 'k', text: 'Q' }));
    moves = h('div', { id: 'mini-moves', tid: 'mini-moves', class: 'mh-zones' }, zones, spd);
    el.hud.append(moves);
  }
  for (const b of el.hud.querySelectorAll('#mini-hud button, #mini-moves button')) b.addEventListener('mouseup', () => { if (!curSheet) focusCanvas(); });
  m.hud = { root, board, line, msg, meter, fill: meter.querySelector('i'), moves, lane, key: '' };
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
    const key = JSON.stringify(g.frames) + '|' + m.ph + '|' + m.msg + '|' + m.spin;
    if (key === H.key) return;
    H.key = key;
    const sb = H.moves && H.moves.querySelector('[data-testid=mini-spin]');
    if (sb) { sb.textContent = '曲球：' + BOWL_SPIN[m.spin]; sb.classList.toggle('on', m.spin !== 0); }
    const sc = bowlScore(g.frames);
    H.board.textContent = '';
    for (let k = 0; k < MG.FRAMES; k++) {
      const last = k === MG.FRAMES - 1, marks = bowlMarks(g.frames[k] || [], last);
      H.board.append(h('div', { class: 'mh-f' + (k === fi && m.ph !== 'done' ? ' cur' : ''), tid: 'mini-frame-' + (k + 1) },
        h('div', { class: 'mk' }, Array.from({ length: last ? 3 : 2 }, (_, q) => h('span', { text: marks[q] || '' }))),
        h('b', { text: sc.cum[k] == null ? '' : String(sc.cum[k]) })));
    }
    H.line.textContent = m.ph === 'done' ? '這局打完了：' + sc.total + ' 分' : '第 ' + (fi + 1) + ' 格・第 ' + Math.max(1, ballNo) + ' 球' + (m.spin ? '・' + BOWL_SPIN[m.spin] : '');
    H.msg.textContent = m.msg;
    return;
  }
  if (m.kind === 'ktv') {
    // 音符位置每一格都更新（黃線在 12%，前面 KTV.LEAD 秒的音符從右邊滑進來）
    const L = H.lane, S = m.song, now = m.t, vis = S.notes.filter(n => n.t >= now - 0.25 && n.t <= now + KTV.LEAD);
    L.notes.forEach((d, k) => {
      const n = vis[k];
      d.hidden = !n;
      if (!n) return;
      d.style.left = (12 + (n.t - now) / KTV.LEAD * 84).toFixed(2) + '%';
      d.style.bottom = (18 + n.d * 7) + '%';
      d.className = 'ml-note' + (n.res ? ' ' + n.res : '') + (n.long ? ' long' : '');
    });
    L.classList.toggle('hit', m.flashT >= 0);
    const key = m.perfect + '|' + m.good + '|' + m.ph + '|' + m.msg;
    if (key === H.key) return;
    H.key = key;
    H.board.textContent = '';
    H.board.append(h('div', { class: 'mh-k', tid: 'mini-perfect', text: '剛好 ' + m.perfect }), h('div', { class: 'mh-k', tid: 'mini-good', text: '不錯 ' + m.good }));
    H.line.textContent = m.ph === 'done' || m.ph === 'cheer' ? '唱完了' : m.t < 0 ? '準備…' : '一首 ' + S.notes.length + ' 個音';
    H.msg.textContent = m.msg;
    return;
  }
  if (m.kind === 'billiards') {
    const g = m.g, showMeter = m.ph === 'power' || m.ph === 'shoot';
    H.meter.hidden = !showMeter;
    if (showMeter) H.fill.style.width = (m.power * 100).toFixed(1) + '%';
    H.moves.hidden = m.ph !== 'aim';
    const key = g.potted.join(',') + '|' + g.shots + '|' + m.ph + '|' + m.msg + '|' + m.spin + '|' + !!m.pocketWarn;
    if (key === H.key) return;
    H.key = key;
    const sb = H.moves && H.moves.querySelector('[data-testid=mini-spin]');
    if (sb) { sb.textContent = '桿法：' + POOL_SPIN[m.spin]; sb.classList.toggle('on', m.spin !== 0); }
    H.board.textContent = '';
    POOL_COLS.forEach((hex, k) => {
      const inn = g.potted.includes(k + 1), col = '#' + hex.toString(16).padStart(6, '0');
      H.board.append(h('div', { class: 'mh-b' + (inn ? ' in' : ''), tid: 'mini-ball-' + (k + 1), style: inn ? 'background:' + col : 'border-color:' + col, text: inn ? '✓' : '' }));
    });
    const left = POOL.BALLS - g.potted.length;
    H.line.textContent = m.ph === 'done' ? '這局打完了：用了 ' + g.shots + ' 桿' : '第 ' + (m.ph === 'roll' || m.ph === 'result' ? g.shots : g.shots + 1) + ' 桿・桌上還有 ' + left + ' 顆' + (m.spin ? '・' + POOL_SPIN[m.spin] : '') +
      (m.pocketWarn && (m.ph === 'aim' || m.ph === 'power') ? '・' + POOL_POCKET_WARN : '');
    H.msg.textContent = m.msg;
    return;
  }
  // 下一球的高低：投球機亮燈之後就看得到
  const g = m.g, nz = m.ph === 'pitch' && m.ball ? m.ball.zone : m.ph === 'wait' && m.light ? m.next : null;
  const key = g.log.join(',') + '|' + g.n + '|' + m.ph + '|' + m.msg + '|' + (m.ball ? m.ball.name : '') + '|' + m.zone + '|' + nz + '|' + m.speed;
  if (key === H.key) return;
  H.key = key;
  if (H.moves) {
    H.moves.hidden = m.ph === 'done';
    H.moves.classList.toggle('idle', m.ph !== 'wait' && m.ph !== 'pitch');
    for (const b of H.moves.querySelectorAll('.mh-zone')) { const z = Number(b.dataset.zone); b.classList.toggle('on', z === m.zone); b.classList.toggle('ball', z === nz); b.setAttribute('aria-pressed', String(z === m.zone)); }
    const sv = H.moves.querySelector('.sp-v');
    if (sv) sv.textContent = '球速：' + BAT_SPEED[m.speed];
  }
  H.board.textContent = '';
  for (let k = 0; k < MG.PITCHES; k++) {
    const r = g.log[k], cls = r === 'homer' ? ' homer' : r === 'hit' ? ' hit' : '';
    H.board.append(h('div', { class: 'mh-p' + cls + (k === g.n && m.ph !== 'done' ? ' cur' : ''), tid: 'mini-pitch-' + (k + 1), text: r === 'homer' ? '全' : r === 'hit' ? '安' : r ? '・' : '' }));
  }
  const no = Math.min(g.n + 1, MG.PITCHES);
  H.line.textContent = '';
  // 球的名字：投出來之後寫這一球的；固定球速時等球的時候就寫（下一球一定是那一種）
  const kname = m.ball && m.ph === 'pitch' ? m.ball.name : m.ph === 'wait' && m.speed >= 0 ? PITCH_KINDS[m.speed][0] : '';
  H.line.append(h('span', { tid: 'mini-pitch-line', text: m.ph === 'done' ? '這輪打完了' : '第 ' + no + ' 球／' + MG.PITCHES + (kname ? '・' + kname : '') + (nz ? '・' + BAT_ZONE[nz] : '') }),
    h('span', { tid: 'mini-count', text: '安打 ' + g.hits + '・全壘打 ' + g.homers }));
  H.msg.textContent = m.msg;
}
// 聲音關著的時候，結算卡最下面提醒一句（每一種遊戲各自一句）
const MINI_SOUND_HINT = {
  bowling: '到〔設定〕打開聲音，就聽得到球滾過去、球瓶倒下的聲音。',
  billiards: '到〔設定〕打開聲音，就聽得到球互相碰撞、進洞的聲音。',
  batting: '到〔設定〕打開聲音，就聽得到投球機投球、球棒打到球的聲音。',
  ktv: '到〔設定〕打開聲音，唱的時候就聽得到旋律和伴奏。',
};
function miniEndCard(m) {
  let title, big, sub;
  if (m.kind === 'bowling') {
    const g = m.g, sc = bowlScore(g.frames);
    let strikes = 0, spares = 0;
    g.frames.forEach((fr, k) => { const mk = bowlMarks(fr, k === MG.FRAMES - 1); strikes += mk.filter(x => x === 'X').length; spares += mk.filter(x => x === '/').length; });
    title = '這局打完了'; big = MG.FRAMES + ' 格共 ' + sc.total + ' 分'; sub = '全倒 ' + strikes + ' 次・補中 ' + spares + ' 次';
  } else if (m.kind === 'billiards') {
    title = '這局打完了'; big = POOL.BALLS + ' 顆都進了'; sub = '一共打了 ' + m.g.shots + ' 桿';
  } else if (m.kind === 'ktv') {
    title = '唱完了！'; big = '剛好 ' + m.perfect + ' 個・不錯 ' + m.good + ' 個'; sub = '這首是「' + m.song.name + '」，一共 ' + m.song.notes.length + ' 個音';
  } else {
    const g = m.g, sp = g.sp || [], one = sp.length === MG.PITCHES && sp[0] >= 0 && sp.every(x => x === sp[0]);
    title = '這輪打完了'; big = MG.PITCHES + ' 球打出 ' + g.hits + ' 支安打'; sub = '其中全壘打 ' + g.homers + ' 支' + (one ? '・這輪都是' + PITCH_KINDS[sp[0]][0] : '');
  }
  openSheet({
    kind: 'mini-end', title,
    body: [h('p', { class: 'mini-big', tid: 'mini-end-big', text: big }), para(sub, { tid: 'mini-end-sub' }), para('只是玩玩：不會換磚頭，也不會記下來。', { class: 'fine' })]
      .concat(state.settings.sound ? [] : [para(MINI_SOUND_HINT[m.kind] || MINI_SOUND_HINT.bowling, { class: 'fine', tid: 'mini-sound-hint' })]),
    actions: [btn(m.kind === 'batting' ? '再一輪' : m.kind === 'ktv' ? '再唱一首' : '再一局', { tid: 'mini-again', onclick: () => {
      // [12/11] 唱歌：回到選歌（游標停在下一首）；別的遊戲照舊直接再一局
      if (m.kind === 'ktv') { const lane = m.k, next = m.song.k + 1; closeSheet(); if (mini) endMini(true); openKtvPicker(lane, next); return; }
      miniRestart(); closeSheet();
    } }, 'pri'), btn('回到店裡', { tid: 'mini-back', onclick: () => closeSheet() })],
    onClose: () => { if (mini && mini.ph === 'done') endMini(); },
    // [12/14] 唱歌：煙火放完、或點一下直接看結果，結算卡才跳出來；剛跳出來 0.4 秒內點畫面不算（想跳過煙火多點的那一下不會把結算卡關掉）
    // [12/15] 保齡球、撞球、打擊練習也一樣：最後一球還在連點、或雙擊的第二下，不會一跳出來就把結算卡關掉、點到〔再一局〕（鍵盤照舊）
    settleMs: 400,
  });
}
function miniInfo() {
  const m = mini;
  if (!m) return null;
  const o = { kind: m.kind, lane: m.k, phase: m.ph, t: m.t, msg: m.msg, frozen: m.frozen, hud: !!(m.hud && m.hud.root.isConnected), cam: camera ? { x: camera.position.x, y: camera.position.y, z: camera.position.z } : null,
    clock: m.clock, snd: Object.assign({}, m.snd), sndAll: Object.assign({}, m.sndAll), sndList: m.sndList.slice(), speedPick: batSpeedPick };
  if (m.kind === 'bowling') {
    const g = m.g, sc = bowlScore(g.frames);
    Object.assign(o, { frame: Math.min(g.fi, MG.FRAMES - 1) + 1, frames: g.frames.map(f => f.slice()), cum: sc.cum, total: sc.total, pos: m.pos, aim: m.aim, power: m.power,
      up: g.pins.filter(pinUp).length, pins: g.pins.map(p => ({ x: p.x, z: p.z, st: p.st })), lanePins: bowlSpots(m.L), spin: m.spin,
      ball: g.ball ? { x: g.ball.x, z: g.ball.z, on: g.ball.on, gut: g.ball.gut, touched: g.ball.touched } : null, L: Object.assign({}, m.L) });
  } else if (m.kind === 'ktv') {
    const S = m.song, next = S.notes.find(n => !n.res && n.t >= m.t - KTV.GOOD);
    Object.assign(o, { song: S.name, songK: S.k, bpm: S.bpm, beats: S.beats, bars: S.bars, lead: S.lead, longNotes: S.notes.filter(n => n.long).length, beatsHeard: m.beatsHeard,
      notes: S.notes.length, perfect: m.perfect, good: m.good, t: m.t, len: S.len, played: m.played,
      nextIn: next ? next.t - m.t : null, judged: S.notes.filter(n => n.res).length,
      cheer: m.ph === 'cheer', cheerT: m.cheerT || 0, sparks: m.sparks ? m.sparks.length : 0, sparksShown: m.sparks ? m.sparks.filter(x => x.o.visible).length : 0,
      sparkTop: m.sparks ? Math.max(...m.sparks.map(x => x.by + ktvRise(x.vy) + KTV_CHEER.SIZE / 2)) : null,
      sparkX: m.sparks ? [Math.min(...m.sparks.map(x => x.bx - Math.abs(x.vx) * KTV_CHEER.LIFE)) - KTV_CHEER.SIZE / 2 - m.V.x, Math.max(...m.sparks.map(x => x.bx + Math.abs(x.vx) * KTV_CHEER.LIFE)) + KTV_CHEER.SIZE / 2 - m.V.x] : null });
  } else if (m.kind === 'billiards') {
    const g = m.g;
    Object.assign(o, { shots: g.shots, potted: g.potted.slice(), aim: m.aim, power: m.power, cueIn: g.cueIn, T: Object.assign({}, m.T), spin: m.spin,
      balls: g.balls.map(b => ({ id: b.id, x: b.x, z: b.z, on: b.on })), aimHit: poolAimHit(g, m.aim), after: poolAfter(g, m.aim, m.spin), afterDots: m.afterN || 0,
      target: poolTarget(g, m.aim), targetDots: m.targetN || 0,
      targetPts: (m.target || []).filter(o => o.visible).map(o => [o.position.x - m.T.x, o.position.z - m.T.z]),
      afterPts: (m.after || []).filter(o => o.visible).map(o => [o.position.x - m.T.x, o.position.z - m.T.z]),
      dotY: { aim: m.dots && m.dots[0].position.y - m.T.y, after: m.after && m.after[0].position.y - m.T.y, target: m.target && m.target[0].position.y - m.T.y },
      cueY: m.cue ? m.cue.position.y - m.T.y - POOL.R : null, player: { x: player.x, z: player.z },
      pocketWarn: !!m.pocketWarn, pocketMark: !!(m.pocketMark && m.pocketMark.visible), aimDots: (m.dots || []).filter(o => o.visible).length,
      pocketMarkAt: m.pocketMark && m.pocketMark.visible ? [m.pocketMark.position.x - m.T.x, m.pocketMark.position.z - m.T.z] : null });
  } else {
    const g = m.g, b = m.ball;
    let swingIn = null;
    if (b && m.ph === 'pitch' && !m.judged) swingIn = (b.zc - b.z) / b.vz - MG.SW_T * MG.SW_C;
    let batTip = null;
    if (m.bat) { m.bat.updateMatrixWorld(true); TMP.v3.set(0.57, -0.03, 0); batTip = m.bat.localToWorld(TMP.v3).y; }   // 球棒前段（打到球的地方）多高
    Object.assign(o, { n: g.n, hits: g.hits, homers: g.homers, log: g.log.slice(), res: m.res, swing: m.swing, light: m.light, flash: m.flashT >= 0, swingIn,
      zone: m.zone, swingZone: m.swingZone, next: m.next, batTip, speed: m.speed, speedPick: batSpeedPick, sp: g.sp.slice(),
      ball: b ? { x: b.x, y: b.y, z: b.z, vx: b.vx, name: b.name, kind: b.kind, tf: b.tf, homer: b.homer, zone: b.zone } : null, C: Object.assign({}, m.C) });
  }
  return o;
}
