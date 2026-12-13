// [12/11] 小遊戲音效：球瓶互撞、倒地、球滾在球道上、撞球互碰／邊框／進洞、投球機、揮棒、球棒打到球、撞牆、落地
// 全部程式合成；只看〔設定 › 聲音〕（預設關）；快轉測試照數但不出聲；開著對話框、換到背景、聲音關掉時滾動聲停
// node test/test_sound.js（MAC=1 跑電腦版的檔）
const L = require('../test_lib.js');
const BANNED = ['失敗', '斷了', '可惜', '扣分', '降級', '落後', '排名', '贏過', '解鎖', '限時', '購買', '升級方案', '還沒做到', '比去年', '最好的一年', '升級', 'NT$'];
// 跟 g_games.js 的 MG_SND_GAP／MG_SND_LAG 一樣（改了那邊要一起改）
const GAP = { ballpin: 0.05, pin: 0.03, down: 0.04, pit: 0.1, pinpit: 0.1, click: 0.025, rail: 0.04, pocket: 0.06, thud: 0.06, bounce: 0.05, net: 0.08 }, LAG = 0.09;
(async () => {
  const { server, url } = await L.startServer();
  const b = await L.launch();
  const { page, errors } = await L.open(b, url, { viewport: { width: 1280, height: 800 } });
  await L.closeIntro(page);
  const info = () => page.evaluate(() => brickTown.mini());
  const sfx = () => page.evaluate(() => brickTown.sfxInfo());
  const sim = s => page.evaluate(x => brickTown.miniSim(x), s);
  const until = async (fn, step, n) => { let r = await info(); for (let k = 0; k < (n || 400) && r && !fn(r); k++) r = await sim(step || 0.02); return r; };
  const diff = (a, b0) => { const d = {}; for (const k in a) { const v = a[k] - ((b0 || {})[k] || 0); if (v) d[k] = v; } return d; };
  const enter = async (kind, spot, name) => {
    await page.evaluate(([kind, name]) => brickTown.previewInside({ cat: 'friends', kind, size: kind === 'bowling' ? 2 : 1, name }), [kind, name]);
    await page.evaluate(s => brickTown.goInside(s), spot);
    await page.click('canvas');
    if (kind === 'ktv') { await page.evaluate(() => brickTown.miniStart('ktv', 0, { song: 0 })); }
    else await page.keyboard.press('Space');
    await page.waitForTimeout(200);
  };
  // 實際時間出手一球（不快轉）：fn 每 100 ms 叫一次（例：記下滾動聲有沒有開）；回傳出手前後
  const realThrow = async (power, fn) => {
    await page.evaluate(() => brickTown.miniFreeze(true));
    await until(x => x.phase === 'aim', 0.05);
    await page.evaluate(p => { brickTown.miniSet({ pos: 0, aim: 0, power: p, spin: 0 }); brickTown.miniAction(); brickTown.miniAction(); brickTown.miniFreeze(false); }, power);
    const seen = [];
    for (let k = 0; k < 600; k++) {
      const x = await info();
      if (fn) seen.push(await fn(x));
      if (x.phase === 'result' || (k > 5 && x.phase === 'aim')) break;
      await page.waitForTimeout(100);
    }
    await page.evaluate(() => brickTown.miniFreeze(true));
    return seen;
  };

  // S1 預設關：還沒有 AudioContext；設定頁的開關寫「聲音關著」
  const s0 = await sfx();
  L.check('S1 sound is off by default and no AudioContext exists yet', s0.sound === false && s0.ctx === 'none' && !s0.roll && s0.count === 0, s0);

  // S2 每一種聲音畫進離線 AudioContext（跟遊戲裡同一條總線、同一套滾動聲）：聽得到、不破音、很快收掉；滾動聲一直響到收掉為止
  const rendered = {};
  // 唱歌的旋律、低音要帶音高（note：[音高, 長度]；bass：音高）；其他的 k 是種類
  const KARG = { note: [[392, 0.25]], bass: [98], chime: [null, 'call'] };
  for (const n of s0.names.concat(['roll'])) {
    const kinds = n === 'crack' ? ['homer', 'hit', 'grounder', 'foul'] : n === 'roll' ? [null, 'gut'] : KARG[n] || [null];
    for (const k of kinds) rendered[n + (k && typeof k === 'string' ? ':' + k : '')] = await page.evaluate(([n, k]) => brickTown.sfxRender(n, 1, k), [n, k]);
  }
  // [12/12] 稅務叫號的「叮咚」是門鈴：每隔幾秒才一聲，尾音留長一點（0.4～1.0 秒）；其他打擊類的照舊要短（≤ 0.4 秒，不然很密的時候會疊在一起）
  //     叮咚在 2 秒的窗裡量（r.win）：聲音拖到窗的尾巴＝被切掉、量不準，也算錯；叮咚要輕（≤ 0.2，每隔幾秒一聲）
  const bad2 = Object.entries(rendered).filter(([n, r]) => !r || r.peak < 0.03 || r.peak > 0.5 || r.rms < 0.001 || (r.win && r.dur > r.win - 0.05) ||
    (n.startsWith('roll') ? (r.dur < 0.55 || r.dur > 1.0) : n.startsWith('chime') ? (r.dur < 0.4 || r.dur > 1.3 || r.peak > 0.2) : (r.dur < 0.02 || r.dur > 0.4)));
  L.check('S2 every recipe renders through the real bus: audible (≥ 0.03), well below clipping (≤ 0.5), short (≤ 0.4 s; the queue chime 0.4–1.3 s and soft ≤ 0.2, call variant too); roll lasts while rolling then fades',
    s0.names.length >= 18 && s0.names.includes('chime') && rendered.chime && rendered['chime:call'] && rendered['chime:call'].dur > rendered.chime.dur && bad2.length === 0,
    { names: s0.names.length, bad2, chime: rendered.chime, call: rendered['chime:call'] });
  const quiet = await page.evaluate(() => brickTown.sfxRender('pin', 0.2)), loud = await page.evaluate(() => brickTown.sfxRender('pin', 1));
  const homer = rendered['crack:homer'], pin = rendered.pin;
  L.check('S2b strength matters (a soft pin knock is quieter), and the home-run crack is the loudest hit', quiet.peak < loud.peak * 0.5 && homer.peak > rendered['crack:foul'].peak && homer.peak > pin.peak, { quiet: quiet.peak, loud: loud.peak, homer: homer.peak, foul: rendered['crack:foul'].peak });

  // S3 保齡球（快轉）：正中間全力 → 放球、球撞球瓶、球瓶互撞、倒地、球掉坑、球瓶掉坑
  await enter('bowling', 'lane1', '好友保齡球館');
  await page.evaluate(() => brickTown.miniFreeze(true));
  const throwBowl = async (o) => page.evaluate(o => {
    let x = brickTown.mini();
    for (let k = 0; k < 200 && x.phase !== 'aim'; k++) x = brickTown.miniSim(0.05);
    const a = Object.assign({}, x.snd), aa = Object.assign({}, x.sndAll), t0 = x.clock;
    brickTown.miniSet(o); brickTown.miniAction(); brickTown.miniAction();
    let msg = '';
    for (let k = 0; k < 400; k++) { x = brickTown.miniSim(0.02); if (x.phase === 'result') { msg = x.msg; break; } }
    return { msg, snd: x.snd, sndAll: x.sndAll, a, aa, list: x.sndList.filter(e => e[1] >= t0) };
  }, o);
  const t1 = await throwBowl({ pos: 0, aim: 0, power: 1, spin: 0 });
  const d1 = diff(t1.snd, t1.a), da1 = diff(t1.sndAll, t1.aa);
  L.check('S3 bowling strike-ish throw: release 1, ball hits pins, pins clack, fall, the ball and pins drop in the pit',
    d1.release === 1 && d1.ballpin >= 1 && d1.pin >= 3 && d1.down >= 3 && d1.pit === 1 && d1.pinpit >= 1 && !d1.gutter && /倒了|全倒/.test(t1.msg), { msg: t1.msg, d1 });
  // 太密的：同一種聲音相隔至少 GAP（往後排的最多晚 LAG），而且這一球真的有往後排、也有丟掉的
  const byKind = {};
  for (const [n, t, dl] of t1.list) (byKind[n] = byKind[n] || []).push([t, dl]);
  const tooClose = [];
  for (const n in byKind) { const a = byKind[n]; for (let i = 1; i < a.length; i++) if (a[i][0] - a[i - 1][0] < (GAP[n] || 0) - 1e-9) tooClose.push([n, +(a[i][0] - a[i - 1][0]).toFixed(4)]); }
  const deferred = t1.list.filter(e => e[2] > 1e-9), late = t1.list.filter(e => e[2] > LAG + 1e-9);
  L.check('S3b the limiter really acts: same-kind sounds are ≥ their gap apart, some clacks were pushed back (≤ 90 ms), some were dropped',
    tooClose.length === 0 && deferred.length >= 1 && late.length === 0 && Object.keys(da1).some(k => da1[k] > (d1[k] || 0)), { tooClose, deferred: deferred.length, late, d1, da1 });
  const s3 = await sfx();
  L.check('S3c sound off: counted but nothing played, still no AudioContext', s3.count === 0 && s3.ctx === 'none' && !s3.roll, s3);

  // S4 掉進溝：只有放球、掉溝、掉坑，沒有撞球瓶的聲音
  const t2 = await throwBowl({ pos: 0.36, aim: 0.25, power: 0.8, spin: 0 });
  const d2 = diff(t2.snd, t2.a);
  L.check('S4 gutter ball: release + gutter + pit, no pin sounds', d2.release === 1 && d2.gutter === 1 && d2.pit === 1 && !d2.ballpin && !d2.pin, { msg: t2.msg, d2 });

  // S4b 聲音關著、實際時間打一球：完全沒有 AudioContext、滾動聲一直沒開、一聲都沒播
  const seen4 = await realThrow(0.35, () => page.evaluate(() => brickTown.sfxInfo().roll));
  const s4 = await sfx();
  L.check('S4b sound off in real time: no AudioContext, the rolling sound never starts, nothing played', s4.ctx === 'none' && s4.count === 0 && seen4.length > 3 && seen4.every(r => r === false), { ctx: s4.ctx, count: s4.count, seen: seen4.length });

  // S5 聲音打開（點設定頁的開關）：建立 AudioContext、開關寫「聲音開著」
  await page.click('#btn-settings');
  await page.waitForSelector('[data-testid=sound-toggle]');
  await page.click('[data-testid=sound-toggle]');
  const sw = await page.evaluate(() => { const e = document.querySelector('[data-testid=sound-toggle]'); return { checked: e.getAttribute('aria-checked'), text: e.textContent }; });
  const s5 = await sfx();
  await page.click('[data-testid=sheet-close]').catch(() => {});
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));
  L.check('S5 settings switch turns sound on: AudioContext created and running, switch says 聲音開著', s5.sound === true && s5.ctx === 'running' && sw.checked === 'true' && sw.text.includes('聲音開著'), { s5: { sound: s5.sound, ctx: s5.ctx }, sw });

  // S6 實際時間出手：滾的時候滾動聲開著；打開設定（對話框）滾動聲停，關掉又回來（球還在滾：對話框開著遊戲不動）
  await page.evaluate(() => brickTown.miniFreeze(true));
  await until(x => x.phase === 'aim', 0.05);
  const c6 = (await sfx()).count, m6 = await info();
  // 瞄準還站著的球瓶（這一格可能是第二球）
  await page.evaluate(() => {
    // 最前面（離出手的人最近）那一支站著的球瓶：直球對準它（剩兩邊分開的時候，瞄中間會從縫裡過去）
    const x = brickTown.mini(), up = x.pins.filter(p => p.st === 'up').sort((a, b) => b.z - a.z), px = up.length ? up[0].x - x.L.x : 0;
    brickTown.miniSet({ pos: px, aim: 0, power: 0.35, spin: 0 }); brickTown.miniAction(); brickTown.miniAction(); brickTown.miniFreeze(false);
  });
  await page.waitForFunction(() => { const m = brickTown.mini(); return m && m.phase === 'roll' && m.ball && m.ball.z < m.L.z1 - 0.6 && brickTown.sfxInfo().roll; }, null, { timeout: 30000 });
  const rolling = await sfx();
  await page.click('#btn-settings');
  await page.waitForSelector('[data-testid=sound-toggle]');
  await page.waitForTimeout(150);
  const paused = await sfx(), phaseOpen = (await info()).phase;
  await page.click('[data-testid=sheet-close]').catch(() => {});
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));
  const back = await page.waitForFunction(() => brickTown.sfxInfo().roll, null, { timeout: 10000 }).then(() => true).catch(() => false);
  L.check('S6 rolling sound plays while the ball rolls, stops while a sheet is open (ball still rolling), comes back after',
    rolling.roll === true && rolling.count > c6 && rolling.log.some(e => e.n === 'release') && paused.roll === false && phaseOpen === 'roll' && back,
    { rolling: { roll: rolling.roll, count: rolling.count, c6 }, paused: paused.roll, phaseOpen, back });
  await page.waitForFunction(() => { const m = brickTown.mini(); return m && (m.phase === 'result' || m.phase === 'aim'); }, null, { timeout: 60000 });
  await page.evaluate(() => brickTown.miniFreeze(true));
  const s7 = await sfx(), m7 = await info();
  const played7 = s7.log.map(e => e.n), req7 = diff(m7.snd, m6.snd);
  L.check('S7 real throw with sound on: release, the hit on the pins and the pins clacking or falling were played; roll stopped after',
    played7.includes('release') && played7.includes('ballpin') && (played7.includes('pin') || played7.includes('down')) && !s7.roll, { played7: played7.slice(-20), roll: s7.roll, req7, msg: m7.msg, frames: m7.frames, upBefore: m6.up, pins6: m6.pins.filter(p => p.st === 'up').length });
  L.check('S7b sounds are scheduled at most 0.2 s ahead (spread inside the frame and to the next free slot), loudness 0.05～1',
    s7.log.every(e => e.d >= 0 && e.d <= 200 && e.v >= 0.05 && e.v <= 1) && s7.log.some(e => e.d > 0), s7.log.filter(e => e.d > 200 || e.v < 0.05 || e.v > 1).slice(0, 5));

  // S8 快轉（測試）：聲音開著也不真的播，只照數
  const c8 = (await sfx()).count;
  const t8 = await throwBowl({ pos: 0, aim: 0, power: 1, spin: 0 });
  const s8 = await sfx();
  L.check('S8 fast-forward with sound on: counted (m.snd) but not played; mute back to 0', Object.keys(diff(t8.snd, t8.a)).length > 0 && s8.count === c8 && s8.mute === 0, { c8, now: s8.count, mute: s8.mute });

  // S9 換到背景（visibilitychange）：滾動聲停、一直停著；回來又響
  await page.evaluate(() => brickTown.miniFreeze(true));
  await until(x => x.phase === 'aim', 0.05);
  await page.evaluate(() => { brickTown.miniSet({ pos: 0, aim: 0, power: 0.3 }); brickTown.miniAction(); brickTown.miniAction(); brickTown.miniFreeze(false); });
  const r9a = await page.waitForFunction(() => brickTown.sfxInfo().roll, null, { timeout: 30000 }).then(() => true).catch(() => false);
  await page.evaluate(() => { Object.defineProperty(document, 'hidden', { configurable: true, get: () => true }); document.dispatchEvent(new Event('visibilitychange')); });
  const r9b = (await sfx()).roll;
  await page.waitForTimeout(400);
  const r9c = (await sfx()).roll;
  await page.evaluate(() => { delete document.hidden; document.dispatchEvent(new Event('visibilitychange')); });
  const r9d = await page.waitForFunction(() => brickTown.sfxInfo().roll || !['roll', 'settle'].includes(brickTown.mini().phase), null, { timeout: 10000 }).then(() => true).catch(() => false);
  const r9e = (await sfx()).roll;
  L.check('S9 page hidden → rolling sound stops and stays off; visible again → it comes back', r9a && r9b === false && r9c === false && r9d && r9e === true, { r9a, r9b, r9c, r9d, r9e });

  // S10 聲音關掉（滾到一半）：滾動聲馬上停，之後實際時間打一球也一聲都不播、滾動聲不會開
  await page.evaluate(() => brickTown.setSound(false));
  const s10 = await sfx();
  await page.waitForFunction(() => { const m = brickTown.mini(); return m && (m.phase === 'result' || m.phase === 'aim'); }, null, { timeout: 60000 });
  const c10 = (await sfx()).count;
  const seen10 = await realThrow(0.35, () => page.evaluate(() => brickTown.sfxInfo().roll));
  const s10b = await sfx();
  L.check('S10 turning sound off mid-roll stops the rolling sound at once; a later real throw plays nothing and never starts it',
    s10.sound === false && s10.roll === false && s10b.count === c10 && seen10.length > 3 && seen10.every(r => r === false), { s10: { sound: s10.sound, roll: s10.roll, ctx: s10.ctx }, c10, now: s10b.count, seen: seen10.length });

  // S11 不玩了：滾動聲一定停（聲音開著、滾到一半就離開）
  await page.evaluate(() => brickTown.setSound(true));
  await page.evaluate(() => brickTown.miniFreeze(true));
  await until(x => x.phase === 'aim', 0.05);
  await page.evaluate(() => { brickTown.miniSet({ pos: 0, aim: 0, power: 0.4 }); brickTown.miniAction(); brickTown.miniAction(); brickTown.miniFreeze(false); });
  const r11a = await page.waitForFunction(() => brickTown.sfxInfo().roll, null, { timeout: 30000 }).then(() => true).catch(() => false);
  await page.evaluate(() => brickTown.miniEnd());
  const r11 = await sfx();
  L.check('S11 leaving the game stops the rolling sound', r11a === true && r11.roll === false, { before: r11a, after: r11.roll });

  // S12 被系統暫停（iPhone 背景回來、電腦睡醒）：碰一下畫面就叫醒
  const sus = await page.evaluate(() => brickTown.sfxSuspend());
  await page.waitForFunction(() => brickTown.audioState() === 'suspended', null, { timeout: 3000 }).catch(() => {});
  const st12a = await page.evaluate(() => brickTown.audioState());
  await page.mouse.click(640, 500);
  const woke = await page.waitForFunction(() => brickTown.audioState() === 'running', null, { timeout: 5000 }).then(() => true).catch(() => false);
  L.check('S12 a suspended context wakes up on the next tap / click', st12a === 'suspended' && woke, { sus, st12a, woke });

  // S13 撞球（快轉）：開球 → 球桿、球互碰、碰邊框；把一顆球擺在中袋前面直直打 → 進洞
  await enter('billiards', 'table0', '撞球館');
  await page.evaluate(() => brickTown.miniFreeze(true));
  const p1 = await page.evaluate(() => {
    let x = brickTown.mini(); const a = Object.assign({}, x.snd);
    brickTown.miniSet({ aim: 0, power: 1 }); brickTown.miniAction(); brickTown.miniAction();
    for (let k = 0; k < 600; k++) { x = brickTown.miniSim(0.05); if (x.phase === 'result' || x.phase === 'aim') break; }
    return { a, snd: x.snd };
  });
  const dp1 = diff(p1.snd, p1.a);
  L.check('S13 pool break: cue strike once, balls click, cushions thump', dp1.cue === 1 && dp1.click >= 1 && dp1.rail >= 1, dp1);
  await until(x => x.phase === 'aim', 0.05);
  const p2 = await page.evaluate(() => {
    const T = brickTown.mini().T, others = [2, 3, 4, 5, 6].map(id => ({ id, on: false }));
    brickTown.miniSet({ balls: [{ id: 0, x: T.HX - 0.45, z: 0, on: true }, { id: 1, x: T.HX - 0.15, z: 0, on: true }].concat(others), aim: Math.PI / 2, power: 0.45, spin: 0 });
    let x = brickTown.mini(); const a = Object.assign({}, x.snd);
    brickTown.miniAction(); brickTown.miniAction();
    for (let k = 0; k < 600; k++) { x = brickTown.miniSim(0.05); if (x.phase === 'result') break; }
    return { a, snd: x.snd, msg: x.msg, potted: x.potted };
  });
  const dp2 = diff(p2.snd, p2.a);
  L.check('S13b pool pot: a straight shot into the side pocket makes the pocket sound', dp2.cue === 1 && dp2.click >= 1 && dp2.pocket >= 1 && p2.potted.includes(1), { dp2, msg: p2.msg, potted: p2.potted });
  await page.evaluate(() => brickTown.miniEnd());

  // S14 打擊練習（快轉）：投球機、揮棒、時機剛好 → 球棒打到球、撞牆或落地；不揮棒：只有投球機和撞牆
  await enter('stadium', 'cage0', '好友棒球場');
  await page.evaluate(() => brickTown.miniFreeze(true));
  let bm = await until(x => x.phase === 'wait');
  const ba = Object.assign({}, bm.snd);
  bm = await until(x => x.phase === 'pitch' && x.swingIn != null);
  await sim(Math.max(0, bm.swingIn));
  await page.evaluate(() => brickTown.miniAction());
  bm = await sim(0.4 * 0.28 + 0.02);
  const res14 = bm.res;
  bm = await until(x => x.phase === 'result' || x.phase === 'wait', 0.05);
  const db = diff(bm.snd, ba);
  L.check('S14 batting: machine, swing, bat crack on contact, then the ball hits a wall / bounces', db.machine === 1 && db.swing === 1 && db.crack === 1 && (db.thud >= 1 || db.bounce >= 1) && /homer|hit|grounder|foul/.test(res14), { res14, db });
  bm = await until(x => x.phase === 'wait', 0.05);
  const bb = Object.assign({}, bm.snd);
  bm = await until(x => x.phase === 'pitch', 0.05);
  bm = await until(x => x.phase === 'result', 0.05);
  const db2 = diff(bm.snd, bb);
  L.check('S14b no swing: machine yes, no swing / crack sound; the ball still knocks the back wall', db2.machine === 1 && !db2.swing && !db2.crack && (db2.thud >= 1 || db2.bounce >= 1 || db2.net >= 1), db2);
  await page.evaluate(() => brickTown.miniEnd());

  // S15 結算卡：聲音關著的時候四種遊戲各自提醒一句（〔設定〕）；開著就不寫
  await page.evaluate(() => brickTown.setSound(false));
  const hints = await page.evaluate(() => brickTown.miniSoundHints());
  const endCard = async (kind, spot, name, play) => {
    await enter(kind, spot, name);
    await page.evaluate(() => brickTown.miniFreeze(true));
    await page.evaluate(play);
    await page.waitForSelector('[data-testid=mini-end-big]', { timeout: 20000 });
    const t = await page.evaluate(() => { const e = document.querySelector('[data-testid=mini-sound-hint]'); return e ? e.textContent : null; });
    const all = await page.evaluate(() => document.querySelector('[data-testid=sheet]').innerText);
    await page.waitForTimeout(450);   // [12/14] 唱歌的結算卡剛跳出來 0.4 秒內點不算
    await page.click('[data-testid=mini-back]');
    await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));
    return { t, all };
  };
  const cards = {};
  cards.bowling = await endCard('bowling', 'lane1', '好友保齡球館', () => {
    for (let k = 0; k < 400; k++) {
      const x = brickTown.mini();
      if (!x || x.phase === 'done') break;
      if (x.phase === 'aim') { brickTown.miniSet({ pos: 0, aim: 0, power: 1 }); brickTown.miniAction(); brickTown.miniAction(); }
      brickTown.miniSim(0.5);
    }
  });
  cards.billiards = await endCard('billiards', 'table0', '撞球館', () => {
    const T = brickTown.mini().T;
    brickTown.miniSet({ potted: [1, 2, 3, 4, 5], balls: [1, 2, 3, 4, 5].map(id => ({ id, on: false })).concat([{ id: 0, x: T.HX - 0.45, z: 0, on: true }, { id: 6, x: T.HX - 0.15, z: 0, on: true }]), aim: Math.PI / 2, power: 0.45, spin: 0 });
    brickTown.miniAction(); brickTown.miniAction();
    for (let k = 0; k < 100; k++) { const x = brickTown.miniSim(0.5); if (!x || x.phase === 'done') break; }
  });
  cards.batting = await endCard('stadium', 'cage0', '好友棒球場', () => { for (let k = 0; k < 200; k++) { const x = brickTown.miniSim(0.5); if (!x || x.phase === 'done') break; } });
  cards.ktv = await endCard('ktv', 'screen0', 'KTV', () => brickTown.miniSim(60));
  await page.evaluate(() => brickTown.setSound(true));
  const on15 = await endCard('ktv', 'screen0', 'KTV', () => brickTown.miniSim(60));
  const all15 = Object.values(cards).map(c => c.all).join('\n') + on15.all;
  const bannedHit = BANNED.filter(w => all15.includes(w));
  L.check('S15 end cards with sound off: each game shows its own hint (mentions 〔設定〕, no undefined); with sound on no hint; no banned words',
    ['bowling', 'billiards', 'batting', 'ktv'].every(k => cards[k].t === hints[k] && cards[k].t.includes('〔設定〕') && !/undefined/.test(cards[k].t)) && on15.t === null && bannedHit.length === 0,
    { cards: Object.fromEntries(Object.entries(cards).map(([k, c]) => [k, c.t])), on: on15.t, bannedHit });

  // S16 聲音關掉：之後一聲都不播
  await page.evaluate(() => brickTown.setSound(false));
  const s16 = await sfx();
  L.check('S16 turning sound off stops loops', s16.sound === false && !s16.roll, s16);

  const pe = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  L.check('S17 no page errors', pe.length === 0, pe);
  const r = L.summary();
  await b.close(); server.close();
  process.exit(r.fails ? 1 : 0);
})();
