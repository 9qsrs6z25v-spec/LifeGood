// =====================================================================
// ui：HUD、對話框、面板、Toast、浮字、小地圖、大地圖
// =====================================================================
const el = {};
let curSheet = null, sheetSeq = 0, bigmapCanvas = null, mapDirty = true, minimapStatic = null;
function h(tag, props, ...kids) {
  const e = document.createElement(tag);
  if (props) for (const k in props) {
    const v = props[k];
    if (v == null || v === false) continue;
    if (k === 'class') e.className = v;
    else if (k === 'text') e.textContent = v;
    else if (k === 'tid') e.dataset.testid = v;
    else if (k === 'style') e.style.cssText = v;
    else if (k.startsWith('on') && typeof v === 'function') e.addEventListener(k.slice(2), v);
    else if (typeof v === 'boolean') { if (k in e) e[k] = v; else e.setAttribute(k, ''); }
    else e.setAttribute(k, String(v));
  }
  for (const c of kids.flat(Infinity)) if (c != null && c !== false) e.append(c.nodeType ? c : document.createTextNode(String(c)));
  return e;
}
const btn = (label, props, cls) => h('button', Object.assign({ type: 'button', class: 'btn' + (cls ? ' ' + cls : '') }, props || {}), label);
const chip = color => h('span', { class: 'chip', style: 'background:' + color });
// 朋友磚頭是藍底中間一條金帶（stripe）
const brickIco = (color, stripe) => h('span', { class: 'brick-ico', style: 'background:' + (stripe ? 'linear-gradient(180deg,' + color + ' 0 42%,' + stripe + ' 42% 58%,' + color + ' 58% 100%)' : color) });
const brickIcoOf = c => brickIco(c.color, c.stripe);
const para = (text, props) => h('p', Object.assign({ text }, props || {}));

function bindDom() {
  el.canvas = document.getElementById('scene');
  el.hud = document.getElementById('hud');
  el.brickTotal = document.getElementById('brick-total');
  el.brickTotalN = document.getElementById('brick-total-n');
  el.brickMini = document.getElementById('brick-mini');
  el.hudTr = document.getElementById('hud-tr');
  el.minimap = document.getElementById('minimap');
  el.toasts = document.getElementById('toasts');
  el.promptWrap = document.getElementById('prompt-wrap');
  el.prompt = document.getElementById('prompt');
  el.promptKey = document.getElementById('prompt-key');
  el.joystick = document.getElementById('joystick');
  el.knob = document.getElementById('joystick-knob');
  el.actionBtn = document.getElementById('action-btn');
  el.floats = document.getElementById('floats');
  el.fade = document.getElementById('fade');
  el.fallback = document.getElementById('fallback');
  el.fallbackMsg = document.getElementById('fallback-msg');
  el.sheetRoot = document.getElementById('sheet-root');
  // #hud 不設 z-index（不自成一層），標籤和 Toast 才能用 z-index 60 蓋過對話框
  el.fade.style.zIndex = '6';
  el.fallback.style.zIndex = '4';
}
function applyLayout() {
  compact = isTouch || window.innerWidth <= 600;
  root.classList.toggle('compact', compact);
  root.classList.toggle('touch', isTouch);
  if (el.joystick) el.joystick.hidden = !isTouch || !renderer;
  minimapStatic = null;
  mapDirty = true;
}
function bindHud() {
  const back = fn => () => { fn(); };
  el.brickTotal.addEventListener('click', back(openBricks));
  document.getElementById('btn-ledger').addEventListener('click', back(openLedger));
  document.getElementById('btn-map').addEventListener('click', back(openMap));
  document.getElementById('btn-settings').addEventListener('click', back(openSettings));
  el.minimap.addEventListener('click', () => openMap());
  el.minimap.addEventListener('keydown', e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); openMap(); } });
  for (const b of el.hud.querySelectorAll('button')) b.addEventListener('mouseup', () => { if (!curSheet) focusCanvas(); });
}
function refreshHud() {
  if (!el.brickTotal) return;
  const total = sum14(state.inv);
  el.brickTotal.dataset.count = String(total);
  el.brickTotalN.textContent = String(total);
  const top = BRICKS.filter(c => state.inv[c.id] > 0).sort((a, b) => state.inv[b.id] - state.inv[a.id]).slice(0, 3);
  el.brickMini.textContent = '';
  for (let k = 0; k < 3; k++) {
    const c = top[k];
    el.brickMini.append(h('i', { style: 'background:' + (c ? c.color : '#E7D9C2') }));
  }
  mapDirty = true;
}

// ---------------- Toast、浮字 ----------------
function toast(line1, line2) {
  const t = h('div', { class: 'toast', tid: 'toast', role: 'status' }, line1, line2 ? h('small', { text: line2 }) : null);
  el.toasts.append(t);
  while (el.toasts.children.length > 3) el.toasts.firstChild.remove();
  setTimeout(() => t.remove(), 2600);
}
const floats = [];
function floatText(text) {
  const f = h('div', { class: 'float', tid: 'float', text });
  let sx = window.innerWidth / 2, sy = window.innerHeight * 0.62;
  if (camera && viewMode() !== 'first') {
    TMP.v.set(player.x, 2.0 + (player.y || 0), player.z).project(camera);
    sx = (TMP.v.x + 1) / 2 * window.innerWidth;
    sy = (1 - TMP.v.y) / 2 * window.innerHeight;
  }
  f.style.left = sx.toFixed(1) + 'px';
  f.style.top = sy.toFixed(1) + 'px';
  const o = { el: f, t: 0, reduce: reduceMotion() };
  styleFloat(o);
  el.floats.append(f);
  floats.push(o);
}
function styleFloat(o) {
  if (o.reduce) {
    const T = 1.6;
    o.el.style.opacity = String(o.t < 0.3 ? o.t / 0.3 : o.t > T - 0.4 ? Math.max(0, (T - o.t) / 0.4) : 1);
    o.el.style.transform = 'translate(-50%, -100%)';
    return o.t >= T;
  }
  const T = 1.2, p = Math.min(1, o.t / T);
  const y = -48 * (1 - (1 - p) * (1 - p));
  o.el.style.opacity = String(o.t > T - 0.4 ? Math.max(0, (T - o.t) / 0.4) : 1);
  o.el.style.transform = 'translate(-50%, calc(-100% + ' + y.toFixed(1) + 'px))';
  return o.t >= T;
}
function tickFloats(dt) {
  for (let k = floats.length - 1; k >= 0; k--) {
    const o = floats[k];
    o.t += dt;
    if (styleFloat(o)) { o.el.remove(); floats.splice(k, 1); }
  }
}

// ---------------- 聲音（預設關；開了才建立 AudioContext） ----------------
// [12/11] 小遊戲音效：球瓶互撞、倒在地上、球滾在球道上、撞球互碰、碰邊框、進洞、投球機、揮棒、球棒打到球……
// 全部用程式合成（白噪音＋濾波＋短音），不用音檔、不連網；跟提示音一樣只看〔設定 › 聲音〕，預設關。
let actx = null, sfxBus = null, sfxNoise = null, sfxMute = 0, sfxSeq = 0, rollLoop = null, sfxCount = 0;
const sfxLog = [];   // 真的播出去的（測試看；最多留 200 筆）；sfxCount 一直往上加（含滾動聲開始），測試比這個
const SND = { brick: [[660, 0.08], [880, 0.08]], build: [[523, 0.09], [659, 0.09], [784, 0.16]], tick: [[440, 0.1]],
  strike: [[523, 0.07], [659, 0.07], [784, 0.07], [1047, 0.14]] };
function ensureAudio() {
  if (actx || !state.settings.sound) return;
  try { const AC = window.AudioContext || window.webkitAudioContext; if (AC) actx = new AC(); } catch (e) { actx = null; }
  if (actx) { try { sfxBus = sfxMakeBus(actx, actx.destination); sfxNoise = sfxNoiseBuf(actx); } catch (e) { sfxBus = null; sfxNoise = null; } }
}
// iPhone 從背景回來、電腦睡醒，聲音會被暫停：之後一碰畫面就叫醒（聲音關著不建立）
function wakeAudio() {
  if (!state.settings.sound) return;
  ensureAudio();
  try { if (actx && actx.state !== 'running' && actx.state !== 'closed') actx.resume().catch(() => {}); } catch (e) { /* 聲音不影響遊戲 */ }
}
// 開關聲音（設定頁的開關；電腦版、手機版也用這一支）。關掉：滾動聲停、整個聲音暫停（不耗電；打開時再叫醒）
function setSound(on) {
  state.settings.sound = !!on;
  if (state.settings.sound) { wakeAudio(); beep(SND.tick); }
  else {
    sfxStopLoops();
    try { if (actx && actx.state === 'running') actx.suspend().catch(() => {}); } catch (e) { /* 聲音不影響遊戲 */ }
  }
  scheduleSave();
}
// 提示音（直接接喇叭，跟以前一樣大聲）。來電、Siri 這種被打斷的時候不排（不然接完一次全部響）
function beep(seq) {
  if (!state.settings.sound || sfxMute) return;
  ensureAudio();
  if (!actx || actx.state === 'interrupted' || actx.state === 'closed') return;
  try {
    if (actx.state === 'suspended') actx.resume().catch(() => {});   // 剛打開聲音那一下：叫醒後照樣響
    let t = actx.currentTime + 0.01;
    for (const [f, d] of seq) {
      const o = actx.createOscillator(), g = actx.createGain();
      o.type = 'triangle'; o.frequency.value = f;
      g.gain.setValueAtTime(0.0001, t);
      g.gain.linearRampToValueAtTime(0.12, t + 0.012);
      g.gain.linearRampToValueAtTime(0.0001, t + d);
      o.connect(g); g.connect(actx.destination);
      o.start(t); o.stop(t + d + 0.02);
      t += d;
    }
  } catch (e) { /* 聲音不影響遊戲 */ }
}
// 白噪音一秒（固定亂數：每次聽起來一樣）
function sfxNoiseBuf(ctx) {
  const n = Math.floor(ctx.sampleRate), b = ctx.createBuffer(1, n, ctx.sampleRate), d = b.getChannelData(0);
  let a = 0x2545F491;
  for (let i = 0; i < n; i++) { a ^= a << 13; a ^= a >>> 17; a ^= a << 5; d[i] = ((a >>> 0) / 4294967296) * 2 - 1; }
  return b;
}
// 小遊戲音效的整體大小（全壘打那一聲大約 0.43、球瓶喀一聲大約 0.17；提示音是 0.12）
const SFX_VOL = 0.75;
// 小遊戲音效的總線：軟限幅（tanh）。小聲的原樣過、很多聲音疊在一起（全倒、開球）才圓滑地壓住，不會破音；
// 不用壓縮器：壓縮器會自己把整體調大，剛建立那一下又會變小聲（量到的大小跟實際玩的時候不一樣）
function sfxMakeBus(ctx, dest) {
  const g = ctx.createGain(), ws = ctx.createWaveShaper(), n = 1025, c = new Float32Array(n);
  for (let i = 0; i < n; i++) c[i] = Math.tanh(2 * ((i / (n - 1)) * 2 - 1));
  ws.curve = c;
  g.gain.value = 0.5 * SFX_VOL;   // 曲線是 tanh(2x)，先乘 0.5：合起來是 tanh(SFX_VOL·x)，小聲的時候就是 SFX_VOL 倍
  g.connect(ws); ws.connect(dest);
  return g;
}
// 一小段濾過的噪音：f 濾波中心（f2：滑到哪）、q、dur 長度、gain 大小、type 濾波種類
function sfxNoiseHit(X, t, o) {
  const src = X.ctx.createBufferSource(), f = X.ctx.createBiquadFilter(), g = X.ctx.createGain(), dur = o.dur;
  src.buffer = X.noise;
  f.type = o.type || 'bandpass'; f.Q.value = o.q || 1;
  f.frequency.setValueAtTime(o.f, t);
  if (o.f2) f.frequency.exponentialRampToValueAtTime(o.f2, t + dur);
  g.gain.setValueAtTime(0.0001, t);
  g.gain.exponentialRampToValueAtTime(Math.max(0.0002, o.gain), t + (o.att || 0.002));
  g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
  src.connect(f); f.connect(g); g.connect(X.out);
  src.start(t, (X.seq * 0.137) % 0.7); src.stop(t + dur + 0.02);
}
// 一個短音：f（f2：滑到哪）、dur、gain、wave 波形
function sfxTone(X, t, o) {
  const os = X.ctx.createOscillator(), g = X.ctx.createGain(), dur = o.dur;
  os.type = o.wave || 'sine';
  os.frequency.setValueAtTime(o.f, t);
  if (o.f2) os.frequency.exponentialRampToValueAtTime(o.f2, t + dur);
  g.gain.setValueAtTime(0.0001, t);
  g.gain.exponentialRampToValueAtTime(Math.max(0.0002, o.gain), t + (o.att || 0.003));
  g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
  os.connect(g); g.connect(X.out);
  os.start(t); os.stop(t + dur + 0.02);
}
// 每一種聲音的配方（v：0～1 大小；k：種類）。j 是每次一點點不一樣的音高（照順序算，不用亂數）
const SFX = {
  // 保齡球：球放到球道上、球撞球瓶、球瓶互撞（木頭喀）、倒在地上、球掉進溝、掉進後面的坑
  release: (X, t) => { sfxTone(X, t, { f: 95, f2: 62, dur: 0.18, gain: 0.34 }); sfxNoiseHit(X, t, { type: 'lowpass', f: 520, dur: 0.09, gain: 0.2 }); },
  ballpin: (X, t, v) => { sfxTone(X, t, { f: 150, f2: 92, dur: 0.13, gain: 0.3 * v }); sfxNoiseHit(X, t, { f: 1500, q: 2, dur: 0.1, gain: 0.5 * v }); sfxTone(X, t, { wave: 'triangle', f: 760, f2: 690, dur: 0.07, gain: 0.16 * v }); },
  pin: (X, t, v, k, j) => { sfxNoiseHit(X, t, { f: 1700 + 900 * j, q: 3.2, dur: 0.075, gain: 0.62 * v }); sfxTone(X, t, { wave: 'triangle', f: 820 + 260 * j, f2: 740 + 220 * j, dur: 0.05, gain: 0.16 * v }); },
  down: (X, t, v, k, j) => { sfxNoiseHit(X, t, { type: 'lowpass', f: 900 + 300 * j, q: 1.2, dur: 0.07, gain: 0.38 * v }); sfxTone(X, t, { wave: 'triangle', f: 400 + 80 * j, f2: 340, dur: 0.05, gain: 0.1 * v }); },
  gutter: (X, t, v) => { sfxTone(X, t, { f: 170, f2: 110, dur: 0.1, gain: 0.26 * v }); sfxNoiseHit(X, t, { f: 720, q: 2.2, dur: 0.09, gain: 0.24 * v }); },
  pinpit: (X, t, v) => SFX.pit(X, t, v),   // 球瓶掉進坑（跟球分開算密度，球的那一聲才不會被吃掉）
  pit: (X, t, v) => { sfxNoiseHit(X, t, { type: 'lowpass', f: 320, dur: 0.22, gain: 0.3 * v }); sfxTone(X, t, { f: 72, f2: 45, dur: 0.24, gain: 0.3 * v }); },
  // 撞球：球桿打到白球、球互碰（清脆）、碰邊框（悶）、進洞（咚＋滾一下）
  cue: (X, t, v) => { sfxNoiseHit(X, t, { f: 2400, q: 2.5, dur: 0.035, gain: 0.12 + 0.26 * v }); sfxTone(X, t, { f: 1500, f2: 1150, dur: 0.03, gain: 0.04 + 0.07 * v }); },
  click: (X, t, v, k, j) => { sfxNoiseHit(X, t, { f: 3900 + 700 * j, q: 4, dur: 0.035, gain: 0.6 * v }); sfxTone(X, t, { f: 2600 + 300 * j, f2: 2450 + 280 * j, dur: 0.045, gain: 0.18 * v }); },
  rail: (X, t, v) => { sfxNoiseHit(X, t, { type: 'lowpass', f: 650, q: 0.8, dur: 0.08, gain: 0.36 * v }); sfxTone(X, t, { f: 175, f2: 135, dur: 0.07, gain: 0.16 * v }); },
  pocket: (X, t) => { sfxTone(X, t, { f: 230, f2: 140, dur: 0.12, gain: 0.28 }); sfxNoiseHit(X, t + 0.08, { f: 950, q: 3, dur: 0.12, gain: 0.2 }); sfxTone(X, t + 0.1, { wave: 'triangle', f: 330, f2: 260, dur: 0.09, gain: 0.08 }); },
  // 打擊練習：投球機（咚＋咻）、揮棒的風聲、球棒打到球（照打得好不好）、球撞牆、球落地、護網接住
  machine: (X, t) => { sfxTone(X, t, { f: 115, f2: 70, dur: 0.11, gain: 0.3 }); sfxNoiseHit(X, t, { f: 320, f2: 1300, q: 1.4, dur: 0.18, gain: 0.2, att: 0.03 }); },
  swing: (X, t) => { sfxNoiseHit(X, t, { f: 450, f2: 1700, q: 1.2, dur: 0.22, gain: 0.32, att: 0.06 }); },
  crack: (X, t, v, k) => {
    if (k === 'foul') { sfxNoiseHit(X, t, { f: 2600, q: 2, dur: 0.035, gain: 0.45 }); sfxTone(X, t, { f: 900, f2: 820, dur: 0.05, gain: 0.09 }); return; }
    if (k === 'grounder') { sfxNoiseHit(X, t, { f: 1100, q: 1.5, dur: 0.05, gain: 0.5 }); sfxTone(X, t, { f: 380, f2: 330, dur: 0.08, gain: 0.18 }); return; }
    const big = k === 'homer';
    sfxNoiseHit(X, t, { type: 'highpass', f: big ? 1800 : 1500, q: 0.7, dur: big ? 0.055 : 0.045, gain: big ? 0.5 : 0.4 });
    sfxTone(X, t, { wave: 'triangle', f: big ? 2100 : 1800, f2: big ? 1900 : 1650, dur: big ? 0.09 : 0.07, gain: big ? 0.16 : 0.12 });
    sfxTone(X, t, { f: 520, f2: 470, dur: 0.12, gain: big ? 0.13 : 0.1 });
  },
  thud: (X, t, v) => { sfxNoiseHit(X, t, { type: 'lowpass', f: 480, dur: 0.09, gain: 0.32 * v }); sfxTone(X, t, { f: 125, f2: 88, dur: 0.09, gain: 0.2 * v }); },
  bounce: (X, t, v) => { sfxTone(X, t, { f: 250, f2: 205, dur: 0.05, gain: 0.18 * v }); sfxNoiseHit(X, t, { type: 'lowpass', f: 1300, dur: 0.035, gain: 0.12 * v }); },
  // 唱歌：旋律（k＝[音高, 長度]）、伴奏低音（k＝音高）、大鼓、拍子
  note: (X, t, v, k) => { const f = (k && k[0]) || 392, d = (k && k[1]) || 0.25; sfxTone(X, t, { wave: 'triangle', f, dur: d, gain: 0.15, att: 0.012 }); sfxTone(X, t, { f: f * 2, dur: d * 0.6, gain: 0.025, att: 0.01 }); },
  bass: (X, t, v, k) => { const f = k || 131; sfxTone(X, t, { f, dur: 0.45, gain: 0.2, att: 0.01 }); sfxTone(X, t, { wave: 'triangle', f: f * 2, dur: 0.22, gain: 0.035, att: 0.01 }); },
  kick: (X, t) => { sfxTone(X, t, { f: 120, f2: 48, dur: 0.13, gain: 0.2 }); },
  hat: (X, t, v) => { sfxNoiseHit(X, t, { type: 'highpass', f: 7000, q: 0.7, dur: 0.03, gain: 0.1 * v }); },
  net: (X, t, v) => { sfxNoiseHit(X, t, { f: 620, q: 0.7, dur: 0.13, gain: 0.45 * v, att: 0.01 }); },
  // [12/12] 稅務叫號：輕輕的「叮咚」（高音、再低一點的音）；叫到你（k＝call）是「叮咚叮」三聲
  chime: (X, t, v, k) => {
    sfxTone(X, t, { f: 1047, dur: 0.5, gain: 0.16 * v, att: 0.01 });
    sfxTone(X, t + 0.28, { f: 784, dur: k === 'call' ? 0.45 : 0.8, gain: 0.16 * v, att: 0.01 });
    if (k === 'call') sfxTone(X, t + 0.56, { f: 1047, dur: 0.6, gain: 0.16 * v, att: 0.01 });
  },
};
// 播一個聲音（聲音關著、快轉測試中都不播）。v 0～1；k 種類（例：打擊的 homer）；delay 晚幾秒（很密的時候排到下一個空檔）
function sfx(name, v, k, delay) {
  if (!state.settings.sound || sfxMute || !SFX[name]) return false;
  ensureAudio();
  if (!actx || !sfxBus || !sfxNoise) return false;
  v = clamp(v == null ? 1 : v, 0.05, 1);
  try {
    // 聲音被暫停（iPhone 剛從背景回來、來電、Siri）：先叫醒，這一聲不排（排了會在叫醒那一刻全部一起響）
    if (actx.state !== 'running') { if (actx.state === 'suspended') actx.resume().catch(() => {}); return false; }
    const seq = ++sfxSeq, j = ((seq * 0.618034) % 1) - 0.5;
    SFX[name]({ ctx: actx, out: sfxBus, noise: sfxNoise, seq }, actx.currentTime + 0.005 + clamp(delay || 0, 0, 0.2), v, k, j);
    sfxCount++;
    sfxLog.push({ n: name, v: Math.round(v * 100) / 100, k: k || null, d: Math.round((delay || 0) * 1000) });
    if (sfxLog.length > 200) sfxLog.splice(0, sfxLog.length - 200);
    return true;
  } catch (e) { return false; }
}
// 保齡球滾在球道上的聲音：一段一直重播的低沉噪音，大小、悶不悶跟著球速；gut：掉在溝裡，聲音比較空
// （sfxRollNodes／Set／Stop 也給 sfxRender 用：測試量到的就是遊戲裡這一套）
function sfxRollNodes(ctx, out, noise, t) {
  const src = ctx.createBufferSource(), f = ctx.createBiquadFilter(), g = ctx.createGain();
  src.buffer = noise; src.loop = true; f.type = 'lowpass'; f.frequency.value = 260; f.Q.value = 0.9;
  g.gain.setValueAtTime(0.0001, t);
  src.connect(f); f.connect(g); g.connect(out); src.start(t);
  return { src, f, g, lv: -1, gut: null };
}
function sfxRollSet(R, t, level, gut) {
  R.lv = level; R.gut = !!gut;
  R.g.gain.setTargetAtTime((gut ? 0.3 : 0.26) * level, t, 0.05);
  R.f.frequency.setTargetAtTime(gut ? 170 + 90 * level : 200 + 280 * level, t, 0.08);
  R.f.Q.setTargetAtTime(gut ? 5 : 0.9, t, 0.05);
}
function sfxRollStop(R, t) { R.g.gain.setTargetAtTime(0.0001, t, 0.06); R.src.stop(t + 0.4); }
// 每一格叫一次（level 0～1；0 慢慢收掉）
function sfxRoll(level, gut) {
  if (!state.settings.sound || sfxMute) level = 0;
  if (!rollLoop && !(level > 0)) return;
  if (!rollLoop) {
    ensureAudio();
    if (!actx || !sfxBus || !sfxNoise || actx.state !== 'running') return;
    try { rollLoop = sfxRollNodes(actx, sfxBus, sfxNoise, actx.currentTime); sfxCount++; } catch (e) { rollLoop = null; return; }
  }
  try {
    const t = actx.currentTime, R = rollLoop;
    if (!(level > 0)) { rollLoop = null; sfxRollStop(R, t); return; }
    level = clamp(level, 0, 1);
    // 差不多一樣就不動（不然每秒排 60 個變化）
    if (R.gut === !!gut && Math.abs(level - R.lv) < 0.03) return;
    sfxRollSet(R, t, level, gut);
  } catch (e) { rollLoop = null; }
}
function sfxStopLoops() { sfxRoll(0); }
// 測試用：把一個聲音畫進離線的 AudioContext，回傳最大值、平均大小、聽得到的長度（秒）
async function sfxRender(name, v, k) {
  const OAC = window.OfflineAudioContext || window.webkitOfflineAudioContext;
  if (!OAC) return null;
  // 叫號的叮咚比較長：給 2 秒的窗（回傳 win，測試看有沒有被窗切掉）
  const roll = name === 'roll', sec = roll ? 1.2 : name === 'chime' ? 2.0 : 0.8, ctx = new OAC(1, Math.floor(44100 * sec), 44100);
  const X = { ctx, out: sfxMakeBus(ctx, ctx.destination), noise: sfxNoiseBuf(ctx), seq: 1 };
  if (roll) {
    // 球道上滾 0.6 秒（level v）再收掉：用遊戲裡同一套（sfxRollNodes／Set／Stop）
    const R = sfxRollNodes(ctx, X.out, X.noise, 0);
    sfxRollSet(R, 0, clamp(v == null ? 1 : v, 0, 1), k === 'gut');
    sfxRollStop(R, 0.6);
  } else {
    if (!SFX[name]) return null;
    SFX[name](X, 0.01, clamp(v == null ? 1 : v, 0.05, 1), k, 0);
  }
  const buf = await ctx.startRendering(), d = buf.getChannelData(0);
  let peak = 0, sum = 0, last = 0;
  for (let i = 0; i < d.length; i++) { const a = Math.abs(d[i]); if (a > peak) peak = a; sum += a * a; if (a > 0.003) last = i; }
  return { peak, rms: Math.sqrt(sum / d.length), dur: last / 44100, win: sec };
}

// ---------------- 對話框 ----------------
const FOCUSABLE = 'button:not([disabled]), input:not([disabled]), select:not([disabled]), textarea:not([disabled]), summary, [tabindex]:not([tabindex="-1"])';
function openSheet(o) {
  closeSheet(true);
  const id = 'sh' + (++sheetSeq);
  const panel = h('div', { class: 'sheet' + (o.wide ? ' wide' : '') + (o.cls ? ' ' + o.cls : ''), role: 'dialog', 'aria-modal': 'true', 'aria-labelledby': id + '-t', tid: 'sheet', 'data-kind': o.kind, tabindex: '-1' });
  panel.append(h('h2', { class: 'sh-title', id: id + '-t', text: o.title }));
  if (o.sub) panel.append(h('p', { class: 'sh-sub', text: o.sub }));
  const body = h('div', { class: 'sh-body' }, o.body || []);
  const actions = o.actions && o.actions.length ? h('div', { class: 'sh-actions' }, o.actions) : null;
  if (o.onSubmit) {
    const form = h('form', { class: 'sh-form', novalidate: true });
    form.addEventListener('submit', e => { e.preventDefault(); o.onSubmit(); });
    form.append(body); if (actions) form.append(actions);
    panel.append(form);
  } else { panel.append(body); if (actions) panel.append(actions); }
  const back = h('div', { class: 'sheet-back' + (o.kind === 'map' ? ' map-back' : '') }, panel);
  const dismissible = o.dismissible !== false;
  // settleMs：剛打開的這一小段時間，滑鼠、手指的點擊不算（雙擊、連點兩下的第二下不會點到剛跳出來的按鈕或背景；鍵盤不受影響）
  if (o.settleMs) {
    const t0 = performance.now(), early = () => performance.now() - t0 < o.settleMs;
    back.addEventListener('click', e => { if (e.detail > 0 && early()) { e.preventDefault(); e.stopPropagation(); } }, true);
    back.addEventListener('pointerdown', e => { if (early()) { e.preventDefault(); e.stopImmediatePropagation(); } }, true);
  }
  back.addEventListener('pointerdown', e => { if (e.target === back && dismissible) { e.preventDefault(); closeSheet(); } });
  el.sheetRoot.append(back);
  curSheet = { kind: o.kind, panel, back, onClose: o.onClose, body };
  clearInput();
  armKeyGuard();
  player.vx = player.vz = 0;
  curTarget = null; renderPrompt();
  // 焦點：o.focus === 'panel'（沒有輸入框的面板：帳本、磚頭、設定、說明卡、店家卡、地圖）→ 面板本身；
  // o.focus 是元素（刪除、重設確認）→ 那顆「留著／先不要」；其他 → 第一個輸入框或主要按鈕
  const f = o.focus === 'panel' ? panel : (o.focus && o.focus.nodeType) ? o.focus
    : panel.querySelector('input[type=text], input[type=date], input:not([type])') || panel.querySelector('.btn.pri:not([disabled])') || panel.querySelector(FOCUSABLE) || panel;
  try { f.focus({ preventScroll: true }); if (o.select && f.select) f.select(); } catch (e) { /* 不影響 */ }
  return curSheet;
}
function closeSheet(replacing) {
  if (!curSheet) return;
  const s = curSheet;
  curSheet = null;
  s.back.remove();
  if (bigmapCanvas && !document.body.contains(bigmapCanvas)) bigmapCanvas = null;
  if (s.onClose) s.onClose();
  if (!replacing) { clearKeyGuard(); focusCanvas(); lastPromptKey = ''; updateTarget(); }
}
function onSheetKey(e) {
  if (e.code === 'Escape') { e.preventDefault(); closeSheet(); return; }
  if (e.code === 'KeyM' && curSheet.kind === 'map' && !isTypingTarget(e.target)) { e.preventDefault(); closeSheet(); return; }
  if (e.key === 'Tab') {
    const list = [...curSheet.panel.querySelectorAll(FOCUSABLE)].filter(x => x.offsetParent !== null || x === document.activeElement);
    if (!list.length) { e.preventDefault(); return; }
    const first = list[0], last = list[list.length - 1], a = document.activeElement;
    if (!curSheet.panel.contains(a)) { e.preventDefault(); first.focus(); }
    else if (e.shiftKey && a === first) { e.preventDefault(); last.focus(); }
    else if (!e.shiftKey && a === last) { e.preventDefault(); first.focus(); }
  }
}
const closeBtn = (label, extra) => btn(label || '關閉', Object.assign({ tid: 'sheet-close', onclick: () => closeSheet() }, extra || {}));

// ---------------- 分類小方塊（radio 語意） ----------------
function catPicker(list, cur, onPick, five) {
  const g = h('div', { class: 'cats' + (five ? ' five' : ''), role: 'radiogroup', 'aria-label': '分類' });
  let value = cur;
  const items = list.map(c => h('button', { type: 'button', class: 'cat', role: 'radio', tid: 'cat-' + c.id, 'aria-checked': String(c.id === value), tabindex: c.id === value ? '0' : '-1', onclick: () => pick(c.id, true) }, chip(c.color), c.name));
  function pick(id, focus) {
    value = id;
    items.forEach((b, k) => { const on = list[k].id === id; b.setAttribute('aria-checked', String(on)); b.tabIndex = on ? 0 : -1; if (on && focus) b.focus(); });
    onPick(id);
  }
  g.addEventListener('keydown', e => {
    const k = list.findIndex(c => c.id === value);
    let n = -1;
    if (e.key === 'ArrowRight' || e.key === 'ArrowDown') n = (k + 1) % list.length;
    if (e.key === 'ArrowLeft' || e.key === 'ArrowUp') n = (k - 1 + list.length) % list.length;
    if (n >= 0) { e.preventDefault(); pick(list[n].id, true); }
  });
  g.append(...items);
  return g;
}
const fieldBox = (label, control, forId) => h('div', { class: 'field' }, forId ? h('label', { class: 'lb', for: forId, text: label }) : h('div', { class: 'lb', text: label }), control);

// ---------------- 金額欄 ----------------
// 全形數字（注音等輸入法常見）轉成半形；全形句點轉成小數點；其他（逗號、空白、文字）拿掉。
// 小數點留在欄位裡，預覽和存下時說「金額請填 1 以上的整數」，不會把 12.5 悄悄變成 125。
function normAmount(v) {
  return String(v).replace(/[\uFF10-\uFF19]/g, ch => String.fromCharCode(ch.charCodeAt(0) - 0xFEE0)).replace(/[\uFF0E\u3002]/g, '.').replace(/[^\d.]/g, '');
}
function bindAmount(inp, after) {
  const fix = () => { const v = normAmount(inp.value); if (v !== inp.value) inp.value = v; after(); };
  inp.addEventListener('input', e => { if (e.isComposing) return; fix(); });
  inp.addEventListener('compositionend', fix);
}

// ---------------- 記帳（便利商店、超市） ----------------
function previewText(v, cat, treated) {
  // [第 9 版] 勾了「朋友請客」：換朋友磚頭（自己的零頭）
  if (treated) cat = 'friends';
  const C = CAT[cat];
  if (v.includes('.')) return '金額請填 1 以上的整數（不用小數點）';
  if (!/^\d+$/.test(v) || Number(v) < 1) return '填好金額，就會看到這筆能換幾塊' + C.brick;
  const a = Number(v);
  if (a > 1000000) return '金額最多填到 NT$1,000,000';
  const R = state.settings.rate, total = state.carry[cat] + a, b = Math.floor(total / R), rest = total - b * R;
  if (b > 0) return '這筆會得到 ' + b + ' 塊' + C.brick + '，' + (rest > 0 ? '零頭 ' + money(rest) + ' 留著' : '剛好沒有零頭');
  return '這筆先存成零頭：' + money(total) + '，再 ' + money(R - total) + ' 就有 1 塊' + C.brick;
}
function openExpense(where) {
  const L = LMAP[where];
  let cat = where === 'super' ? 'dailyNecessities' : 'food';
  const amt = h('input', { id: 'f-amount', class: 'in', type: 'text', inputmode: 'numeric', autocomplete: 'off', tid: 'expense-amount', 'aria-label': '金額（新台幣）' });
  const item = h('input', { id: 'f-item', class: 'in', type: 'text', maxlength: '30', placeholder: '例：午餐便當', tid: 'expense-item', autocomplete: 'off' });
  const date = h('input', { id: 'f-date', class: 'in', type: 'date', value: today(), tid: 'expense-date' });
  const preview = h('p', { class: 'preview', tid: 'expense-preview', 'aria-live': 'polite' });
  const err = h('p', { class: 'err', tid: 'expense-error', role: 'alert' });
  // [第 9 版] 朋友請客（別人請、我沒付錢）：這筆換朋友磚頭，不換這個分類的磚頭
  const treat = h('input', { id: 'f-treated', type: 'checkbox', tid: 'expense-treated' });
  const treatRow = h('label', { class: 'treat-row', for: 'f-treated' }, treat, h('span', { text: '朋友請客（我沒付錢，換朋友磚頭）' }));
  const upd = () => { preview.textContent = previewText(amt.value, cat, treat.checked); err.textContent = ''; };
  bindAmount(amt, upd);
  treat.addEventListener('change', upd);
  const picker = catPicker(CATS, cat, id => { cat = id; upd(); });
  upd();
  openSheet({
    kind: 'expense', title: L.name + '・記一筆花費',
    body: [
      fieldBox('金額', h('div', { class: 'amt-wrap' }, h('span', { class: 'nt', text: 'NT$', 'aria-hidden': 'true' }), amt), 'f-amount'),
      fieldBox('分類', picker),
      treatRow,
      preview,
      h('div', { class: 'row2' }, fieldBox('品項', item, 'f-item'), fieldBox('日期', date, 'f-date')),
      err,
    ],
    actions: [btn('先不記', { tid: 'sheet-close', onclick: () => closeSheet() }), btn('存下來', { type: 'submit', tid: 'expense-save' }, 'pri')],
    onSubmit: () => {
      const res = doAction('addExpense', { amount: amt.value, cat, item: item.value, date: date.value || today(), treated: treat.checked });
      if (!res.ok) { err.textContent = res.why; amt.focus(); return; }
      closeSheet();
    },
  });
}

// ---------------- 公司 ----------------
function monthWorkDays() { const m = today().slice(0, 7); return state.workDays.filter(d => d.startsWith(m)).length; }
function calendarEl() {
  const t = parseYmd(today()), y = t.getFullYear(), m = t.getMonth(), dm = daysInMonth(y, m), set = new Set(state.workDays);
  const cal = h('div', { class: 'cal', 'aria-label': (m + 1) + ' 月上班日' });
  for (let d = 1; d <= dm; d++) {
    const ymd = ymdOf(new Date(y, m, d));
    cal.append(h('span', { class: (set.has(ymd) ? 'on' : '') + (d === t.getDate() ? ' now' : ''), text: String(d), title: ymd + (set.has(ymd) ? ' 有上班' : '') }));
  }
  return h('div', { class: 'field' }, h('div', { class: 'cal-head' }, h('span', { text: (m + 1) + ' 月的上班燈' }), h('span', { text: '亮的是有上班的日子' })), cal);
}
function openOffice(tab) {
  const pane = h('div', { class: 'sh-body', style: 'margin-top:0' });
  const tCheck = h('button', { type: 'button', class: 'tab', role: 'tab', tid: 'office-tab-checkin', text: '上班打卡' });
  const tInc = h('button', { type: 'button', class: 'tab', role: 'tab', tid: 'office-tab-income', text: '登記收入' });
  function show(which) {
    tab = which;
    tCheck.setAttribute('aria-selected', String(which === 'checkin'));
    tInc.setAttribute('aria-selected', String(which === 'income'));
    pane.textContent = '';
    if (which === 'checkin') renderCheckin(); else renderIncome();
  }
  function renderCheckin() {
    const t = today();
    if (!state.workDays.includes(t)) {
      pane.append(btn('上班打卡', { tid: 'checkin-btn', onclick: () => { doAction('checkIn', t); show('checkin'); } }, 'pri big-btn'));
      pane.append(para('打卡不換磚頭，只是幫你記下今天有上班。', { class: 'note' }));
    } else {
      pane.append(h('div', { class: 'done-box', tid: 'checkin-done' }, h('strong', { text: '今天打卡了' }), h('span', { text: '這個月上班 ' + monthWorkDays() + ' 天' })));
      pane.append(h('div', null, btn('取消今天的打卡', { tid: 'checkin-undo', onclick: () => { doAction('undoCheckIn', t); show('checkin'); } }, 'link sm')));
    }
    pane.append(calendarEl());
  }
  function renderIncome() {
    let cat = 'salary';
    const amt = h('input', { id: 'f-iamount', class: 'in', type: 'text', inputmode: 'numeric', autocomplete: 'off', tid: 'income-amount', 'aria-label': '金額（新台幣）' });
    const item = h('input', { id: 'f-iitem', class: 'in', type: 'text', maxlength: '30', placeholder: '例：這個月薪水', tid: 'income-item', autocomplete: 'off' });
    const date = h('input', { id: 'f-idate', class: 'in', type: 'date', value: today(), tid: 'income-date' });
    const err = h('p', { class: 'err', tid: 'income-error', role: 'alert' });
    bindAmount(amt, () => { err.textContent = amt.value.includes('.') ? '金額請填 1 以上的整數' : ''; });
    const form = h('form', { class: 'sh-body', style: 'margin-top:0', novalidate: true },
      fieldBox('金額', h('div', { class: 'amt-wrap' }, h('span', { class: 'nt', text: 'NT$', 'aria-hidden': 'true' }), amt), 'f-iamount'),
      fieldBox('分類', catPicker(INCOME_CATS, cat, id => { cat = id; }, true)),
      h('div', { class: 'row2' }, fieldBox('品項', item, 'f-iitem'), fieldBox('日期', date, 'f-idate')),
      para('收入不換磚頭，只記在帳本裡。', { class: 'note' }),
      err,
      h('div', { class: 'sh-actions', style: 'margin-top:4px' }, btn('存下來', { type: 'submit', tid: 'income-save' }, 'pri')));
    form.addEventListener('submit', e => {
      e.preventDefault();
      const res = doAction('addIncome', { amount: amt.value, cat, item: item.value, date: date.value || today() });
      if (!res.ok) { err.textContent = res.why; amt.focus(); return; }
      closeSheet();
    });
    pane.append(form);
    setTimeout(() => { try { amt.focus({ preventScroll: true }); } catch (e) { /* 不影響 */ } }, 0);
  }
  tCheck.addEventListener('click', () => show('checkin'));
  tInc.addEventListener('click', () => show('income'));
  show(tab || 'checkin');
  openSheet({ kind: 'office', title: '公司', body: [h('div', { class: 'tabs', role: 'tablist' }, tCheck, tInc), pane], actions: [closeBtn()] });
}

// ---------------- 蓋店、取名、店家卡 ----------------
function openBuild(i) {
  const n = id => state.inv[id];
  const okRows = SHOP_CATS.filter(c => n(c.id) >= 3).sort((a, b) => n(b.id) - n(a.id) || CATS.indexOf(a) - CATS.indexOf(b));
  const noRows = SHOP_CATS.filter(c => n(c.id) < 3);
  const adj = rules.roadAdjacent(state, i), tr = n('transportation');
  const roadOk = adj && tr >= 1;
  const row = c => {
    const can = n(c.id) >= 3;
    return h('div', { class: 'brow' }, brickIco(c.color), h('div', { class: 'nm', text: c.brick + ' ×' + n(c.id) }),
      h('div', { class: 'act' }, btn('蓋' + c.type + '（3 塊）', { tid: 'build-shop-' + c.id, disabled: !can, onclick: () => openName({ mode: 'build', i, cat: c.id }) }, can ? 'pri sm' : 'sm'),
        can ? null : h('span', { class: 'need', text: '再 ' + (3 - n(c.id)) + ' 塊就夠' })));
  };
  const anyOk = okRows.length > 0 || roadOk;
  const body = [];
  if (!anyOk) body.push(h('p', { class: 'hint-box', text: '同一種磚頭有 3 塊就能在這裡蓋店。去便利商店或超市記一筆吧。' }));
  if (okRows.length) body.push(h('div', { class: 'blist' }, okRows.map(row)));
  if (noRows.length) {
    const d = h('details', { class: 'more' }, h('summary', { text: '其他磚頭（還要再攢一點）' }), h('div', { class: 'blist' }, noRows.map(row)));
    if (!okRows.length) d.open = true;
    body.push(d);
  }
  // [第 9 版] 朋友磚頭：KTV、保齡球館、撞球館（一格 3 塊）＋棒球場（四格 12 塊）
  const fr = n('friends'), anchors = rules.stadiumAnchors(state, i);
  const fBtns = FRIEND_KIND_IDS.map(k => {
    const K = FRIEND_KINDS[k], big = K.span === 2, can = fr >= K.cost && (!big || anchors.length > 0);
    // 按鈕字短一點（手機兩欄放得下）；棒球場要四格寫在下面那行和 aria-label
    const label = '蓋' + K.name + '（' + K.cost + ' 塊）';
    return btn(label, { tid: 'build-friend-' + k, 'aria-label': big ? '蓋棒球場，12 塊朋友磚頭，要四格自己的空地' : label, disabled: !can, onclick: () => openName({ mode: 'build', i: big ? anchors[0] : i, cat: 'friends', kind: k }) }, can ? 'pri sm' : 'sm');
  });
  const fNote = fr < 3 ? '朋友請客的那頓會換朋友磚頭' : anchors.length ? (fr < 12 ? '棒球場再 ' + (12 - fr) + ' 塊就夠' : '棒球場會蓋在這格和旁邊共四格') : '棒球場要四格自己的空地排成正方形';
  body.push(h('div', { class: 'brow friend-row', tid: 'build-friends' }, brickIcoOf(FRIEND), h('div', { class: 'nm', text: '朋友磚頭 ×' + fr }),
    h('div', { class: 'act' }, ...fBtns, h('span', { class: 'need', text: fNote }))));
  const roadNote = !adj ? '旁邊要有馬路才接得起來' : tr < 1 ? '交通磚頭 0 塊，記一筆交通費就有了' : '走在馬路上會快一點';
  body.push(h('div', { class: 'brow' }, brickIco(CAT.transportation.color), h('div', { class: 'nm', text: '交通磚頭 ×' + tr }),
    h('div', { class: 'act' }, btn('鋪馬路（1 塊交通磚頭）', { tid: 'build-road', disabled: !roadOk, onclick: () => openRoad(i) }, roadOk ? 'pri sm' : 'sm'), h('span', { class: 'need', text: roadNote }))));
  openSheet({ kind: 'build', title: '在這塊空地蓋東西', body, actions: [closeBtn('先不蓋')] });
}
function openName(o) {
  const build = o.mode === 'build';
  const sh = build ? null : state.shops.find(s => s.id === o.shopId);
  if (!build && !sh) return;
  const C = CAT[build ? o.cat : sh.cat];
  const typeName = build ? (o.cat === 'friends' ? FRIEND_KINDS[o.kind].name : C.type) : shopTypeName(sh);
  const input = h('input', { id: 'f-name', class: 'in', type: 'text', maxlength: '12', tid: 'name-input', autocomplete: 'off', value: build ? rules.defaultShopName(state, o.cat, o.kind) : sh.name });
  const err = h('p', { class: 'err', tid: 'name-error', role: 'alert' });
  input.addEventListener('input', () => { err.textContent = ''; });
  const back = () => (build ? openBuild(o.i) : openShopCard(sh.id));
  openSheet({
    kind: 'name', dismissible: false, select: true,
    title: build ? '幫新的' + typeName + '取個名字' : '幫「' + sh.name + '」換個名字',
    body: [fieldBox('店名', input, 'f-name'), para('最多 12 個字，之後也能改', { class: 'note' }), err],
    actions: [btn(build ? '回上一步' : '先不改', { tid: 'name-back', onclick: back }), btn(build ? '蓋起來' : '改好了', { type: 'submit', tid: 'name-ok' }, 'pri')],
    onSubmit: () => {
      if (build) {
        const res = doAction('buildShop', o.i, o.cat, input.value, o.kind);
        if (!res.ok) { err.textContent = res.why; return; }
        closeSheet();
      } else {
        const res = doAction('renameShop', sh.id, input.value);
        if (!res.ok) { err.textContent = res.why; return; }
        openShopCard(sh.id);
      }
    },
  });
}
function openShopCard(id, confirming) {
  const sh = state.shops.find(s => s.id === id);
  if (!sh) return;
  const C = CAT[sh.cat], typeName = shopTypeName(sh);
  const body = [
    h('p', { class: 'shop-name', tid: 'shop-name', text: sh.name }),
    para(typeName + '・' + shopSizeName(sh) + '・用了 ' + sh.used + ' 塊' + C.brick),
    para(slashDate(sh.builtOn) + ' 開店', { class: 'note' }),
    h('div', null, btn('改名', { tid: 'shop-rename', onclick: () => openName({ mode: 'rename', shopId: sh.id }) }, 'sm')),
  ];
  if (sh.size >= 3) body.push(h('p', { class: 'hint-box', tid: 'shop-max', text: sh.span === 2 ? '已經是夜間球場了' : '已經是三層樓大店了' }));
  else {
    const cost = expandCost(sh), have = state.inv[sh.cat];
    if (confirming && have >= cost) {
      body.push(h('div', { class: 'confirm-row' }, para('用 ' + cost + ' 塊' + C.brick + '擴大營業？'),
        h('div', { class: 'btns' },
          btn('好，擴大營業', { tid: 'shop-expand-ok', onclick: () => { const r = doAction('expandShop', sh.id); if (r.ok) closeSheet(); else { openShopCard(sh.id, false); toast(r.why); } } }, 'pri'),
          btn('先不要', { tid: 'shop-expand-cancel', onclick: () => openShopCard(sh.id, false) }))));
    } else {
      body.push(h('div', { class: 'field' },
        btn('擴大營業（' + cost + ' 塊' + C.brick + '）', { tid: 'shop-expand', disabled: have < cost, onclick: () => openShopCard(sh.id, true) }, have >= cost ? 'pri' : ''),
        have < cost ? para('再 ' + (cost - have) + ' 塊' + C.brick + '就能擴大營業', { class: 'note', tid: 'shop-expand-need' }) : para('擴大營業後會變成' + shopSizeName(sh, sh.size + 1), { class: 'note' })));
    }
  }
  openSheet({ kind: 'shop', title: typeName, body, actions: [closeBtn()], focus: confirming ? null : 'panel' });
}
function openRoad(i) {
  openSheet({
    kind: 'road', dismissible: false, title: '鋪馬路',
    body: [para('用 1 塊交通磚頭在這裡鋪馬路？走在馬路上會快一點。')],
    actions: [closeBtn('先不要'), btn('鋪馬路', { tid: 'road-ok', onclick: () => { const r = doAction('layRoad', i); closeSheet(); if (!r.ok) toast(r.why); } }, 'pri')],
  });
}
function openClaim(i) {
  const tr = state.inv.transportation;
  const body = [para('用 1 塊交通磚頭把這塊地圈進小鎮？（交通磚頭 ' + tr + ' 塊）')];
  if (tr < 1) body.push(h('p', { class: 'hint-box', text: '交通磚頭 0 塊，記一筆交通費就有了' }));
  openSheet({
    kind: 'claim', dismissible: false, title: '圈地', body,
    actions: [closeBtn('先不要'), btn('圈起來', { tid: 'claim-ok', disabled: tr < 1, onclick: () => { const r = doAction('claimLand', i); closeSheet(); if (!r.ok) toast(r.why); } }, 'pri')],
  });
}

// ---------------- 帳本、刪除 ----------------
function ledgerSorted() {
  return state.ledger.slice().sort((a, b) => (a.date < b.date ? 1 : a.date > b.date ? -1 : (b.createdAt - a.createdAt) || (parseInt(b.id.slice(1), 10) - parseInt(a.id.slice(1), 10))));
}
function openLedger() {
  const m = today().slice(0, 7);
  const inMonth = state.ledger.filter(e => e.date.startsWith(m));
  const ex = inMonth.filter(e => e.kind === 'expense'), inc = inMonth.filter(e => e.kind === 'income');
  const sumOf = a => a.reduce((s, e) => s + e.amount, 0);
  const paid = ex.filter(e => !e.treated), treatedN = ex.length - paid.length;
  const list = h('ul', { class: 'ledger' });
  for (const e of ledgerSorted()) {
    const isEx = e.kind === 'expense';
    const C = isEx ? CAT[e.cat] : ICAT[e.cat], BK = isEx ? CAT[brickKey(e)] : null;
    list.append(h('li', { class: 'lrow', tid: 'ledger-row', 'data-id': e.id },
      h('span', { class: 'd', text: mdOf(e.date) }),
      h('div', { class: 'what' }, chip(C.color), h('span', { text: isEx ? C.name : '收入・' + C.name }), h('span', { class: 'it', text: e.item === C.name ? '' : e.item })),
      h('span', { class: 'amt', text: money(e.amount) }),
      h('div', { class: 'meta' }, h('span', { text: isEx ? (e.bricks > 0 ? '+' + e.bricks + ' ' + BK.brick : '零頭') : '不換磚頭' }), e.treated ? h('span', { class: 'tag', text: '朋友請客' }) : null, e.seed ? h('span', { class: 'tag', text: '示範' }) : null),
      h('div', { class: 'del' }, btn('刪除', { tid: 'ledger-delete', 'aria-label': '刪除這筆：' + (e.item === C.name ? C.name : C.name + ' ' + e.item) + ' ' + money(e.amount), onclick: () => openDelete(e.id) }, 'link sm'))));
  }
  openSheet({
    kind: 'ledger', title: '帳本（試玩）',
    // [第 9 版] 朋友請客那頓是自己沒付錢：不算進花費，另外寫幾筆
    body: [h('p', { class: 'ledger-sum', text: '這個月：花費 ' + money(sumOf(paid)) + '（' + paid.length + ' 筆）' + (treatedN ? '・朋友請客 ' + treatedN + ' 筆不算' : '') + '・收入 ' + money(sumOf(inc)) + '・上班 ' + monthWorkDays() + ' 天' }),
      state.ledger.length ? list : para('還沒有帳。走到便利商店或超市記一筆吧。', { class: 'note' })],
    actions: [closeBtn()], focus: 'panel',
  });
}
function deleteLine(pv, e) {
  const C = CAT[brickKey(e)];
  if (pv.give > 0) return '零頭會照每筆當時的比率重算，會多 ' + pv.give + ' 塊' + C.brick + '。';
  if (pv.want === 0) return e.bricks > 0 ? '磚頭數量不變，只會重算零頭。' : '這筆沒有換到磚頭，只會拿掉零頭。';
  if (pv.take === pv.want) return '會收回 ' + pv.take + ' 塊' + C.brick + '。';
  if (pv.take > 0) return '庫存只有 ' + pv.take + ' 塊，就收回 ' + pv.take + ' 塊；另外 ' + pv.waived + ' 塊不用補。';
  return '庫存沒有' + C.brick + '了，就不收了。';
}
function openDelete(id) {
  const pv = rules.previewDelete(state, id);
  if (!pv.ok) return;
  const e = pv.entry, isEx = e.kind === 'expense';
  const msg = h('div', { class: 'field', tid: 'delete-msg' });
  if (isEx) { msg.append(para(deleteLine(pv, e)), para('已經蓋好的店、鋪好的路、圈好的地都會留著。', { class: 'note' })); }
  else msg.append(para('收入沒有換磚頭，磚頭不會變。'));
  const keep = btn('留著', { tid: 'delete-cancel', onclick: () => openLedger() });
  openSheet({
    kind: 'delete', dismissible: false,
    title: isEx ? '刪掉這筆「' + e.item + ' ' + money(e.amount) + '」？' : '刪掉這筆收入「' + ICAT[e.cat].name + ' ' + money(e.amount) + '」？',
    body: [msg],
    actions: [keep, btn('刪掉', { tid: 'delete-ok', onclick: () => { doAction('deleteEntry', id); openLedger(); } }, 'pri')],
    onClose: null, focus: keep,
  });
}

// ---------------- 磚頭面板 ----------------
function openBricks() {
  const R = state.settings.rate;
  const rows = BRICKS.map(c => {
    const n = state.inv[c.id], cr = state.carry[c.id];
    const bar = h('div', { class: 'bar' }, h('i', { style: 'width:' + (Math.min(1, cr / R) * 100).toFixed(1) + '%;background:' + c.color }));
    const carryText = cr >= R ? '零頭 ' + money(cr) + '，下一筆會一起換成磚頭' : '零頭 ' + money(cr) + '／' + R;
    return h('div', { class: 'inv-row', tid: 'brick-row-' + c.id, 'data-count': String(n), 'data-carry': String(cr) },
      brickIcoOf(c),
      h('div', { class: 'nm' }, h('span', { text: c.brick }), h('b', { text: '×' + n })),
      h('div', { class: 'sub' }, h('span', { text: carryText }), bar, h('span', { text: c.type ? '可以蓋：' + c.type : '可以：鋪馬路、圈地' })));
  });
  openSheet({ kind: 'bricks', title: '磚頭庫存', sub: '每 ' + money(R) + ' 換 1 塊（設定裡可以改）', body: [h('div', { class: 'blist' }, rows)], actions: [closeBtn()], focus: 'panel' });
}

// ---------------- 家、郵局、磚頭塔 ----------------
function openHome() {
  openSheet({ kind: 'info', title: '家', body: [para('這裡之後會用來記固定支出：房租、水電、保險、訂閱⋯⋯每個月固定出去的錢。試玩版先放說明，正式版會接上。')], actions: [closeBtn('知道了')], focus: 'panel' });
}
function openPost() {
  openSheet({ kind: 'info', title: '郵局', body: [para('這裡之後會用來記「誰還欠我」：借出去的錢、幫忙代墊的錢，記下來就不怕忘。試玩版先放說明。')], actions: [closeBtn('知道了')], focus: 'panel' });
}
function openTower() {
  const total = sum14(state.spent);
  const list = h('div', { class: 'tw-list' }, BRICKS.filter(c => state.spent[c.id] > 0).map(c => h('div', null, brickIcoOf(c), h('span', { text: c.brick + ' ' + state.spent[c.id] + ' 塊' }))));
  openSheet({ kind: 'info', title: '磚頭塔', body: [para('小鎮到現在用了 ' + total + ' 塊磚頭蓋起來。'), list, para('蓋店、擴大營業、鋪路、圈地用掉的磚頭都會疊到塔上。', { class: 'note' })], actions: [closeBtn('知道了')], focus: 'panel' });
}

// ---------------- 小地圖、大地圖 ----------------
// 店名、地標名在大地圖上：每行 2～4 字、最多兩行（太長在第二行最後加「⋯」）；格子小於 34px 時店名只顯示前 2 字
function labelLines(t, cs, isShop) {
  const ch = [...t];
  if (isShop && cs < 34) return [ch.slice(0, 2).join('')];
  const n = cs >= 44 ? 4 : cs >= 34 ? 3 : 2;
  if (ch.length <= n) return [t];
  if (ch.length <= 2 * n) { const k = Math.ceil(ch.length / 2); return [ch.slice(0, k).join(''), ch.slice(k).join('')]; }
  return [ch.slice(0, n).join(''), ch.slice(n, 2 * n - 1).join('') + '⋯'];
}
function relLum(hex) {
  const v = hexRgb(hex).map(x => { x /= 255; return x <= 0.03928 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4); });
  return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2];
}
const contrastOf = (a, b) => { const x = relLum(a), y = relLum(b); return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05); };
const inkOn = bg => (contrastOf(bg, '#FFFFFF') >= contrastOf(bg, '#3B2F2A') ? '#FFFFFF' : '#3B2F2A');
function cellColor(i) {
  const ch = state.land[i];
  return ch === 'B' ? '#5FA86A' : ch === 'W' ? '#C9DB7A' : '#8FD16A';
}
function drawMap(cv, size, big) {
  const dpr = Math.min(2, window.devicePixelRatio || 1);
  const px = Math.round(size * dpr);
  if (cv.width !== px) { cv.width = px; cv.height = px; }
  cv.style.width = size + 'px'; cv.style.height = size + 'px';
  const g = cv.getContext('2d');
  g.setTransform(dpr, 0, 0, dpr, 0, 0);
  const cs = size / G;
  g.clearRect(0, 0, size, size);
  for (let i = 0; i < G * G; i++) { g.fillStyle = cellColor(i); g.fillRect((i % G) * cs, ((i / G) | 0) * cs, cs + 0.5, cs + 0.5); }
  g.fillStyle = '#ACA499';
  for (const i of state.roads) g.fillRect((i % G) * cs, ((i / G) | 0) * cs, cs + 0.5, cs + 0.5);
  g.fillStyle = '#F3E5CA';
  g.fillRect(5 * cs, 5 * cs, 2 * cs, 2 * cs);
  // 每格右、下各畫 1px 暗一點的線（像一塊一塊的方塊）
  g.fillStyle = 'rgba(0,0,0,0.12)';
  for (let k = 1; k <= G; k++) { g.fillRect(k * cs - 1, 0, 1, size); g.fillRect(0, k * cs - 1, size, 1); }
  g.fillStyle = '#C9A06A';
  g.fillRect(6 * cs - cs * 0.18, 6 * cs - cs * 0.18, cs * 0.36, cs * 0.36);
  const ins = big ? 3 : 1.5;
  for (const L of LANDMARKS) {
    g.fillStyle = '#FFF4E0'; g.fillRect(L.c * cs + ins, L.r * cs + ins, cs - ins * 2, cs - ins * 2);
    g.strokeStyle = '#7A6A5E'; g.lineWidth = 1; g.strokeRect(L.c * cs + ins + 0.5, L.r * cs + ins + 0.5, cs - ins * 2 - 1, cs - ins * 2 - 1);
  }
  for (const sh of state.shops) {
    // 棒球場佔 2×2：畫成一大塊
    const sp = sh.span === 2 ? 2 : 1;
    g.fillStyle = CAT[sh.cat].color;
    g.fillRect(sh.c * cs + ins, sh.r * cs + ins, cs * sp - ins * 2, cs * sp - ins * 2);
    if (sp === 2) { g.fillStyle = '#6CC070'; g.fillRect(sh.c * cs + cs * 0.45, sh.r * cs + cs * 0.45, cs * 1.1, cs * 1.1); }
    if (big) { g.fillStyle = 'rgba(255,255,255,0.85)'; for (let k = 0; k < sh.size; k++) g.fillRect(sh.c * cs + ins + 4 + k * 7, sh.r * cs + cs * sp - ins - 8, 5, 4); }
  }
  if (big) {
    if (state.inv.transportation >= 1) {
      g.save(); g.strokeStyle = '#3B82C4'; g.lineWidth = 2; g.setLineDash([5, 4]);
      for (let i = 0; i < G * G; i++) if (rules.claimable(state, i)) g.strokeRect((i % G) * cs + 3, ((i / G) | 0) * cs + 3, cs - 6, cs - 6);
      g.restore();
    }
    g.textAlign = 'center'; g.textBaseline = 'middle';
    const label = (t, c, r, bg, isShop) => {
      const lines = labelLines(t, cs, isShop);
      const n = Math.max(...lines.map(x => clen(x)));
      let fs = Math.max(8, Math.min(13, (cs - 6) / n));
      g.font = '700 ' + fs + 'px ' + FONT_STACK;
      const widest = Math.max(...lines.map(x => g.measureText(x).width));
      if (widest > cs - 4) { fs = Math.max(7, fs * (cs - 4) / widest); g.font = '700 ' + fs + 'px ' + FONT_STACK; }
      const lh = fs * 1.15, cy = r * cs + cs / 2 - (isShop ? 3 : 0);
      g.fillStyle = inkOn(bg);
      lines.forEach((x, k) => g.fillText(x, c * cs + cs / 2, cy + (k - (lines.length - 1) / 2) * lh));
    };
    for (const L of LANDMARKS) label(L.name, L.c, L.r, '#FFF4E0', false);
    for (const sh of state.shops) label(sh.name, sh.span === 2 ? sh.c + 0.5 : sh.c, sh.span === 2 ? sh.r + 0.5 : sh.r, CAT[sh.cat].color, true);
    g.font = '700 ' + Math.max(8, Math.min(12, cs * 0.24)) + 'px ' + FONT_STACK;
    g.fillStyle = '#3B2F2A'; g.fillText('磚頭塔', 6 * cs, 6 * cs + cs * 0.42);
  }
  // 鏡頭方向扇形
  const mp = inShop ? inShop.ret : player, myaw = inShop ? inShop.ret.camYaw : cam.yaw;   // [第 10 版] 在店裡：畫在店門口
  const pxp = (mp.x / CELL + 6) * cs, pzp = (mp.z / CELL + 6) * cs;
  const cyaw = Math.atan2(-Math.cos(myaw), -Math.sin(myaw));
  g.fillStyle = 'rgba(255,255,255,0.22)';
  g.beginPath(); g.moveTo(pxp, pzp); g.arc(pxp, pzp, cs * 1.6, cyaw - 0.5, cyaw + 0.5); g.closePath(); g.fill();
  // 主角三角形
  const fx = -Math.sin(mp.yaw), fz = -Math.cos(mp.yaw), r = big ? 9 : Math.max(5, cs * 0.55);
  g.beginPath();
  g.moveTo(pxp + fx * r, pzp + fz * r);
  g.lineTo(pxp - fx * r * 0.6 + fz * r * 0.65, pzp - fz * r * 0.6 - fx * r * 0.65);
  g.lineTo(pxp - fx * r * 0.6 - fz * r * 0.65, pzp - fz * r * 0.6 + fx * r * 0.65);
  g.closePath();
  g.fillStyle = '#FFFFFF'; g.fill(); g.strokeStyle = '#000000'; g.lineWidth = 1.5; g.stroke();
}
function drawMinimap() {
  if (!el.minimap) return;
  drawMap(el.minimap, compact ? 96 : 148, false);
  if (bigmapCanvas && mapDirty) drawMap(bigmapCanvas, bigmapCanvas._size, true);
  mapDirty = false;
}
function openMap() {
  const size = Math.floor(Math.min(window.innerWidth * 0.9, window.innerHeight * 0.8, 560, compact ? window.innerWidth - 32 : 9999));
  const cv = h('canvas', { id: 'bigmap', tid: 'bigmap', role: 'img', 'aria-label': '小鎮大地圖：點格子可以蓋店、圈地或看店家' });
  cv._size = size;
  drawMap(cv, size, true);
  cv.addEventListener('click', e => {
    const r = cv.getBoundingClientRect();
    const c = Math.floor((e.clientX - r.left) / r.width * G), rr = Math.floor((e.clientY - r.top) / r.height * G);
    mapClick(c, rr);
  });
  const lg = (color, text, border) => h('span', null, h('i', { style: 'background:' + color + (border ? ';border:' + border : '') }), text);
  const legend = h('div', { class: 'legend' }, lg('#8FD16A', '自己的地'), lg('#C9DB7A', '可以圈的地', '2px dashed #3B82C4'), lg('#C9DB7A', '野地'), lg('#ACA499', '馬路'), lg('#F28C28', '店家'), lg('#FFFFFF', '你在這裡', '1px solid #000000'));
  const sh = openSheet({ kind: 'map', title: '小鎮地圖', wide: true, cls: 'map', body: [h('div', { class: 'map-wrap' }, cv, legend)], actions: [closeBtn()], focus: 'panel' });
  bigmapCanvas = cv;
  // 內容區自己捲動：地圖放不下時把地圖縮小，整張不用捲
  const over = Math.max(sh.panel.scrollHeight - sh.panel.clientHeight, sh.body.scrollHeight - sh.body.clientHeight);
  if (over > 0) { cv._size = Math.max(180, size - over - 2); drawMap(cv, cv._size, true); }
}
function mapCellRect(c, r) {
  if (!bigmapCanvas || !document.body.contains(bigmapCanvas)) return null;
  const R = bigmapCanvas.getBoundingClientRect(), cs = R.width / G;
  const x = R.left + c * cs, y = R.top + r * cs;
  return { x, y, width: cs, height: cs, left: x, top: y, right: x + cs, bottom: y + cs };
}
function mapClick(c, r) {
  if (!inGrid(c, r)) return;
  const i = r * G + c;
  const L = LANDMARKS.find(x => x.i === i);
  if (L) return openGoCard(L.id);
  if (PLAZA_SET.has(i)) return openGoCard('tower');
  const sh = state.shops.find(s => shopCells(s).includes(i));
  if (sh) return openShopCard(sh.id);
  if (rules.canBuildHere(state, i)) return openBuild(i);
  if (rules.claimable(state, i)) return openClaim(i);
}
function openGoCard(id) {
  const name = id === 'tower' ? '磚頭塔' : LMAP[id].name;
  openSheet({
    kind: 'info', title: name, body: [para(name + '：走到門口就能進去')],
    actions: [closeBtn(), btn('直接到門口', { tid: 'go-door', onclick: () => { closeSheet(); goWithFade(id); } }, 'pri')], focus: 'panel',
  });
}
function goWithFade(id) {
  const go = () => { if (id === 'tower') teleportTo(0, 1.9, 0); else placeAtDoor(id, true); };
  if (reduceMotion()) { go(); return; }
  el.fade.style.opacity = '1';
  setTimeout(() => { go(); el.fade.style.opacity = '0'; }, 250);
}

// ---------------- 設定 ----------------
function radioRow(name, value, label, checked, tid, onchange) {
  const id = 'r-' + name + '-' + value;
  const inp = h('input', { type: 'radio', name, value, id, tid, checked: !!checked });
  inp.addEventListener('change', () => { if (inp.checked) onchange(value); });
  return h('label', { class: 'radio', for: id }, inp, h('span', { text: label }));
}
// [段 3] 試玩捷徑（只有網頁試玩版；電腦版的設定面板是 m_mac.js 自己的）：走進示範場館，站在第一條球道／打擊區前面
const TRY_VENUES = { bowling: ['示範保齡球館', 2, 'lane0'], stadium: ['示範棒球場', 1, 'cage0'], billiards: ['示範撞球館', 1, 'table0'], ktv: ['示範 KTV', 1, 'screen0'] };
function tryVenue(kind) {
  const V = TRY_VENUES[kind];
  if (!V) return false;
  if (inShop) leaveShop(true);
  const ok = enterShop(null, { preview: { id: 'preview', name: V[0], cat: 'friends', kind, size: V[1], span: kind === 'stadium' ? 2 : 1, face: 'S' } });
  if (ok) insideGo(V[2]);
  return ok;
}
function openSettings() {
  const R = state.settings.rate;
  const rates = h('div', { class: 'radios', role: 'radiogroup', 'aria-label': '磚頭換算' },
    RATES.map(v => radioRow('rate', v, '每 ' + money(v) + ' 一塊' + (v === 500 ? '（預設）' : ''), v === R, 'rate-' + v, val => doAction('setRate', Number(val)))));
  const sw = h('button', { type: 'button', class: 'switch', role: 'switch', 'aria-checked': String(state.settings.sound), tid: 'sound-toggle' }, h('span', { class: 'tr' }), h('span', { text: state.settings.sound ? '聲音開著' : '聲音關著' }));
  sw.addEventListener('click', () => {
    setSound(!state.settings.sound);
    sw.setAttribute('aria-checked', String(state.settings.sound));
    sw.lastChild.textContent = state.settings.sound ? '聲音開著' : '聲音關著';
  });
  const motions = h('div', { class: 'radios', role: 'radiogroup', 'aria-label': '減少動態效果' },
    [['auto', '跟系統一樣（預設）'], ['reduce', '減少'], ['normal', '正常']].map(([v, t]) => radioRow('motion', v, t, state.settings.motion === v, 'motion-' + v, val => { state.settings.motion = val; applyMotion(); scheduleSave(); })));
  const views = h('div', { class: 'radios', role: 'radiogroup', 'aria-label': '視角' },
    [['third', '第三人稱（預設）'], ['first', '第一人稱']].map(([v, t]) => radioRow('view', v, t, viewMode() === v, 'view-' + v, val => { setView(val); })));
  const body = [
    h('div', { class: 'set-sec' }, h('h3', { text: '磚頭換算' }), rates, para('改了只影響之後新記的帳；已經有的磚頭和零頭都會留著。', { class: 'note' })),
    h('div', { class: 'set-sec' }, h('h3', { text: '聲音' }), sw),
    h('div', { class: 'set-sec' }, h('h3', { text: '減少動態效果' }), motions),
    h('div', { class: 'set-sec' }, h('h3', { text: '視角' }), views, para('第一人稱看不到自己，地上的框和提示列照樣會出現。電腦也可以按 V 鍵切換。', { class: 'note' })),
    h('div', { class: 'set-sec' }, h('h3', { text: '試玩捷徑：店裡的小遊戲' }),
      para('不用先蓋店，直接走進示範的場館試試看；從出口走出來會回到原本的地方。', { class: 'note' }),
      h('div', { class: 'row-btns' }, [['bowling', '保齡球館'], ['stadium', '棒球場（打擊練習）'], ['billiards', '撞球館'], ['ktv', 'KTV（唱歌）']].map(([k, t]) => btn(t, { tid: 'try-' + k, onclick: () => { closeSheet(); tryVenue(k); } })))),
    h('div', { class: 'set-sec' }, h('h3', { text: '重設試玩進度' }), h('div', null, btn('回到示範資料', { tid: 'reset-btn', onclick: openReset }))),
  ];
  if (!store.canSave()) body.push(h('p', { class: 'hint-box', tid: 'storage-note', text: '這個瀏覽器沒辦法存進度，重新整理會回到示範資料。' }));
  body.push(para('試玩版・假資料：跟 LifeGood App 和 iCloud 沒有連線，資料只存在這個瀏覽器。', { class: 'fine' }));
  openSheet({ kind: 'settings', title: '設定', body, actions: [closeBtn()], focus: 'panel' });
}
function openReset() {
  const keep = btn('先不要', { tid: 'sheet-close', onclick: () => openSettings() });
  openSheet({
    kind: 'reset', dismissible: false, title: '重設試玩進度',
    body: [para('回到一開始的示範資料？剛剛記的帳、蓋的店、圈的地都會回到最初（只影響這個試玩頁面）。')],
    actions: [keep, btn('回到最初', { tid: 'reset-ok', onclick: () => { doReset(); } }, 'pri')], focus: keep,
  });
}

// ---------------- 歡迎卡 ----------------
function openIntro() {
  const keysLine = isTouch ? '左下搖桿走路・右下按鈕進門・右半邊拖曳轉鏡頭・雙指縮放' : 'WASD 或方向鍵走路・拖曳滑鼠轉鏡頭・滾輪縮放・空白鍵或 E 進門';
  openSheet({
    kind: 'intro', title: '歡迎來到磚頭小鎮', sub: '試玩版・假資料',
    body: [h('div', { class: 'intro' },
      para('走到便利商店或超市記一筆花費，就會得到那個分類的磚頭（每 ' + money(state.settings.rate) + ' 一塊，零頭會留到下一筆）。'),
      para('同一種磚頭 3 塊，可以在自己的空地蓋一家店，店名你來取；之後還能用磚頭擴大營業。'),
      para('交通磚頭可以鋪馬路、圈新的地。走到公司可以上班打卡、登記收入。'),
      h('p', { class: 'keys-line', text: keysLine }),
      para('這裡的資料都是假的，跟 App 和 iCloud 沒有連線。', { class: 'note' }))],
    actions: [btn('開始走走', { tid: 'intro-start', onclick: () => closeSheet() }, 'pri')],
    onClose: () => { setIntroCam(false); if (!state.seenIntro) { state.seenIntro = true; saveNow(); } },
  });
  setIntroCam(true);
}
