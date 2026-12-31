// [12/13] 撞球：瞄準時多一排黃色小點——第一顆會碰到的那顆球被打出去的方向（碰到那一下兩顆球心的連線）；
//   切得越薄越短、碰到別顆球或邊框就停、掉進洞的那一點留著、出桿之後收起來；球碰球改成退回剛好碰到的那一刻再算（打出去跟黃點一樣）。
//   打擊練習：球飛過來的時候，手機上的提示列變淡（點它照樣能揮棒），電腦不變
// node test/test_target.js（MAC=1 跑電腦版的檔）
const L = require('../test_lib.js');
const path = require('path');
const SHOT = n => path.join(L.DIR, 'shots', 'games', n + '.png');
require('fs').mkdirSync(path.join(L.DIR, 'shots', 'games'), { recursive: true });
const R = 0.035;
const PE = e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e);
const allErr = [];
(async () => {
  const { server, url } = await L.startServer();
  const b = await L.launch();
  let { ctx, page, errors } = await L.open(b, url, { viewport: { width: 1280, height: 800 } });
  await L.closeIntro(page);
  const info = () => page.evaluate(() => brickTown.mini());
  const sim = s => page.evaluate(x => brickTown.miniSim(x), s);
  const until = async (fn, step) => { let r = await info(); for (let k = 0; k < 300 && r && !fn(r); k++) r = await sim(step || 0.05); return r; };

  await page.evaluate(() => brickTown.previewInside({ cat: 'friends', kind: 'billiards', size: 1, name: '好友撞球館' }));
  await page.evaluate(() => brickTown.goInside('table0'));
  await page.click('canvas');
  await page.keyboard.press('Space');
  await page.waitForTimeout(250);
  await page.evaluate(() => brickTown.miniFreeze(true));
  const T = (await info()).T;
  // 擺球：白球 (cx, cz)、1 號 (ox, oz)，其他球拿掉
  const place = (o, ox, oz, cx, cz) => page.evaluate(([o, ox, oz, cx, cz]) => brickTown.miniSet(Object.assign({
    balls: [{ id: 0, x: cx, z: cz, on: true }, { id: 1, x: ox, z: oz, on: true }].concat([2, 3, 4, 5, 6].map(id => ({ id, on: false }))), potted: [] }, o)),
    [o, ox, oz, cx == null ? 0 : cx, cz == null ? 0.5 : cz]);
  const aimAt = async (o, ox, oz, cx, cz) => { await until(x => x.phase === 'aim'); await place(o, ox, oz, cx, cz); return sim(0.01); };
  const onLine = r => r.target && r.targetPts.every(p => {
    const vx = p[0] - r.target.x, vz = p[1] - r.target.z, along = vx * r.target.dx + vz * r.target.dz, off = Math.abs(vx * r.target.dz - vz * r.target.dx);
    return along > R && off < 1e-6;
  });
  const PK = [[-T.HX, -T.HZ, 0.095], [T.HX, -T.HZ, 0.095], [-T.HX, T.HZ, 0.095], [T.HX, T.HZ, 0.095], [-T.HX, 0, 0.075], [T.HX, 0, 0.075]];
  const inPocket = p => PK.some(q => Math.hypot(p[0] - q[0], p[1] - q[1]) < q[2]);
  // 點都在檯面上；只有最後一點可以在洞裡（掉進洞）
  const inTable = r => r.targetPts.every((p, i) => (Math.abs(p[0]) <= T.HX - R + 1e-6 && Math.abs(p[1]) <= T.HZ - R + 1e-6) || (i === r.targetPts.length - 1 && inPocket(p)));

  // T1 正面撞：黃點 8 點全畫、往前（−z）、從球邊往外；方向＝出桿方向、大小≈(1＋0.95)/2
  const s1 = await aimAt({ aim: 0, power: 0.3, spin: 0 }, 0, 0);
  await page.screenshot({ path: SHOT('t1_target_straight') });
  L.check('T1 straight hit: 8 yellow dots straight ahead from the ball edge; dir = shot dir, size ≈ 0.975',
    s1.targetDots === 8 && s1.target && s1.target.id === 1 && Math.abs(s1.target.dx) < 1e-6 && s1.target.dz < -0.999 && Math.abs(s1.target.mag - 0.975) < 0.01 &&
    Math.abs(s1.targetPts[0][1] + (R + 0.03)) < 1e-4 && onLine(s1) && inTable(s1), { dots: s1.targetDots, target: s1.target, first: s1.targetPts[0] });

  // T2 切球：切 60° → 往右前方（球心連線）、大約一半長；切 80° → 只剩 1～2 點；左右對稱
  const cut = deg => 2 * R * Math.sin(deg * Math.PI / 180);
  const s60 = await aimAt({ aim: 0, power: 0.3, spin: 0 }, cut(60), 0);
  await page.screenshot({ path: SHOT('t2_target_cut60') });
  const s60L = await aimAt({ aim: 0, power: 0.3, spin: 0 }, -cut(60), 0);
  const s80 = await aimAt({ aim: 0, power: 0.3, spin: 0 }, cut(80), 0);
  const ang = r => r.target ? Math.atan2(r.target.dx, -r.target.dz) * 180 / Math.PI : null;
  L.check('T2 cut: 60° goes 60° right along the line of centers with ~5 dots (mirror on the left); 80° only 1–2 dots',
    Math.abs(ang(s60) - 60) < 0.5 && s60.targetDots === 5 && onLine(s60) && Math.abs(ang(s60L) + 60) < 0.5 && s60L.targetDots === 5 &&
    s80.targetDots >= 1 && s80.targetDots <= 2 && onLine(s80) && s80.target.mag < s60.target.mag,
    { a60: ang(s60), d60: s60.targetDots, a60L: ang(s60L), d80: s80.targetDots, m60: s60.target && s60.target.mag, m80: s80.target && s80.target.mag });

  // T3 真的打出去：1 號開始動的方向跟黃點一樣；速度跟白球碰之前比≈黃點的大小（切到 75°；更薄的摩擦佔比大，只看方向）；
  //    切得很薄又大力（82°、85°、87°）也真的碰到（以前一步就擦過去、球不會動）
  const real = [];
  for (const [deg, side, pw] of [[0, 1, 0.35], [30, 1, 0.35], [60, 1, 0.35], [45, -1, 0.35], [75, 1, 0.35], [60, -1, 0.95], [82, 1, 1], [85, -1, 1], [87, 1, 0.9]]) {
    const r0 = await aimAt({ aim: 0, power: pw, spin: 0 }, side * cut(deg), 0);
    const tg = r0.target;
    const out = await page.evaluate(() => {
      brickTown.miniAction(); brickTown.miniAction();
      let r = brickTown.mini(), prev = r, o1 = null, c0 = null, dir = null, ratio = null;
      for (let k = 0; k < 4000; k++) {
        r = brickTown.miniSim(0.005);
        const c = r.balls.find(x => x.id === 0), b1 = r.balls.find(x => x.id === 1), pc = prev.balls.find(x => x.id === 0), pb = prev.balls.find(x => x.id === 1);
        if (!o1 && (Math.abs(b1.x - pb.x) > 1e-7 || Math.abs(b1.z - pb.z) > 1e-7)) { o1 = [pb.x, pb.z]; c0 = Math.hypot(c.x - pc.x, c.z - pc.z); }
        else if (o1 && !dir) {
          const dx = b1.x - o1[0], dz = b1.z - o1[1], d = Math.hypot(dx, dz);
          if (d > 0.02) { dir = [dx / d, dz / d]; const v1 = Math.hypot(b1.x - pb.x, b1.z - pb.z); ratio = v1 / Math.max(1e-9, prevCue); }
        }
        var prevCue = o1 ? prevCue : Math.hypot(c.x - pc.x, c.z - pc.z);
        prev = r;
        if (dir || r.phase === 'result' || r.phase === 'done') break;
      }
      return { dir, ratio };
    });
    const da = out.dir && tg ? Math.acos(Math.max(-1, Math.min(1, out.dir[0] * tg.dx + out.dir[1] * tg.dz))) * 180 / Math.PI : null;
    real.push({ deg: side * deg, pw, da: da == null ? null : +da.toFixed(2), ratio: out.ratio && +out.ratio.toFixed(3), mag: tg && +tg.mag.toFixed(3),
      ok: da != null && da < 1.5 && out.ratio != null && (deg > 76 || Math.abs(out.ratio / tg.mag - 1) < 0.1) });
  }
  L.check('T3 real shots: the object ball leaves along the yellow dots (< 1.5°) at about the predicted speed share (± 10% up to 75°); thin hard cuts (82–87°) really hit', real.every(x => x.ok), real);

  // T4 前面沒有球（先碰到邊框）：沒有黃點；換桿法也一樣不受影響
  const s4 = await aimAt({ aim: 0, power: 0.3, spin: 0 }, 0.3, 0);
  const s4b = await aimAt({ aim: 0, power: 0.3, spin: 1 }, cut(30), 0);
  const s4c = await aimAt({ aim: 0, power: 0.3, spin: -1 }, cut(30), 0);
  L.check('T4 nothing ahead → no yellow dots; spin (推桿／拉桿) does not change the yellow path',
    s4.targetDots === 0 && s4.target === null && s4b.targetDots === s4c.targetDots && Math.abs(ang(s4b) - ang(s4c)) < 1e-6 && Math.abs(ang(s4b) - 30) < 0.5,
    { s4: s4.targetDots, b: [s4b.targetDots, ang(s4b)], c: [s4c.targetDots, ang(s4c)] });

  // T5 球靠近邊框：黃點停在邊框前面（不畫出檯面）；斜的往短邊（剛好到角袋：最後一點在洞裡）、斜的往長邊也一樣（審查：每一個都要真的打到那顆球）
  const s5 = await aimAt({ aim: 0, power: 0.3, spin: 0 }, 0, -0.86, 0, -0.6);
  const s5b = await aimAt({ aim: 0, power: 0.3, spin: 0 }, T.HX - 0.25 + cut(45), -0.8, T.HX - 0.25, -0.5);
  const s5c = await aimAt({ aim: 0, power: 0.3, spin: 0 }, 0.2 + cut(60), 0.2, 0.2, 0.5);
  const full = r => Math.round(8 * Math.min(1, r.target.mag / 0.75));
  L.check('T5 near a cushion: yellow dots stop before the rail (never off the felt; only the last one may sit in a pocket); angled to the end and to the side too',
    [s5, s5b, s5c].every(r => r.target && r.target.id === 1 && r.targetDots >= 1 && r.targetDots < full(r) && inTable(r)) && !inPocket(s5c.targetPts[s5c.targetPts.length - 1]),
    { s5: [s5.targetDots, s5.target && full(s5)], s5b: [s5b.targetDots, s5b.target && full(s5b)], s5c: [s5c.targetDots, s5c.target && full(s5c)], pts: s5b.targetPts });

  // T6 力道條時還在；出桿之後（shoot、roll）收起來；下一桿瞄準時又出來
  await aimAt({ aim: 0, power: 0.3, spin: 0 }, cut(30), 0);
  await page.evaluate(() => brickTown.miniAction());
  const p6 = await sim(0.01);
  await page.evaluate(() => brickTown.miniAction());
  const sh6 = await sim(0.01);
  const ro6 = await until(x => x.phase === 'roll', 0.01);
  const back6 = await aimAt({ aim: 0, power: 0.3, spin: 0 }, cut(30), 0);
  L.check('T6 dots stay during the power bar, hide once the shot starts (shoot/roll), come back when aiming again',
    p6.phase === 'power' && p6.targetDots > 0 && sh6.targetDots === 0 && ro6.phase === 'roll' && ro6.targetDots === 0 && back6.targetDots > 0,
    { p6: [p6.phase, p6.targetDots], sh6: [sh6.phase, sh6.targetDots], ro6: [ro6.phase, ro6.targetDots], back6: back6.targetDots });

  // T7 一圈角度掃過去（擺幾顆球）：黃點永遠在檯面上、在那顆球被打的線上、不壓在別顆球底下、數量 = 看得到的點
  const sweep = [];
  for (let k = 0; k < 24; k++) {
    const a = -Math.PI + k * Math.PI / 12;
    await until(x => x.phase === 'aim');
    await page.evaluate(([a]) => brickTown.miniSet({ aim: a, power: 0.3, spin: 0, balls: [{ id: 0, x: 0.05, z: 0.1, on: true }, { id: 1, x: 0.2, z: -0.3, on: true }, { id: 2, x: -0.25, z: 0.45, on: true },
      { id: 3, x: 0.33, z: 0.6, on: true }, { id: 4, x: -0.3, z: -0.75, on: true }, { id: 5, x: 0.38, z: -0.05, on: true }, { id: 6, x: -0.05, z: 0.85, on: true }], potted: [] }), [a]);
    const r = await sim(0.01);
    const others = r.balls.filter(x => x.on && x.id !== 0 && (!r.target || x.id !== r.target.id));
    const clear = r.targetPts.every(p => others.every(o => Math.hypot(p[0] - o.x, p[1] - o.z) >= 2 * R - 1e-6));
    sweep.push({ a: +a.toFixed(2), dots: r.targetDots, ok: r.targetPts.length === r.targetDots && inTable(r) && clear && (r.targetDots === 0 || onLine(r)) });
  }
  L.check('T7 24 aim angles with 7 balls: yellow dots always on the felt, on the hit ball\'s line, never under another ball, count matches', sweep.every(x => x.ok) && sweep.some(x => x.dots > 0), sweep.filter(x => !x.ok));
  // T10 前面有別顆球：黃點畫到碰到它之前就停；開球（白球正對最前面那顆）：後面整排貼著，一點都不畫
  const s10 = await page.evaluate(([R]) => { brickTown.miniSet({ aim: 0, power: 0.3, spin: 0, balls: [{ id: 0, x: 0, z: 0.5, on: true }, { id: 1, x: 0, z: 0, on: true }, { id: 2, x: 0.01, z: -0.3, on: true }].concat([3, 4, 5, 6].map(id => ({ id, on: false }))), potted: [] }); return brickTown.miniSim(0.01); }, [R]);
  await page.evaluate(() => { brickTown.miniEnd(); brickTown.miniStart('billiards', 0, { seed: 3 }); brickTown.miniFreeze(true); brickTown.miniSet({ aim: 0, power: 0.3, spin: 0 }); });
  const s10b = await sim(0.01);
  L.check('T10 another ball ahead: the yellow dots stop before it (4 of 8); opening break: the rack is touching, so no dots run through it',
    s10.targetDots === 4 && s10.target.stop < 0.24 && s10.targetPts.every(p => Math.hypot(p[0] - 0.01, p[1] + 0.3) >= 2 * R) && s10b.target && s10b.target.stop < 0.065 && s10b.targetDots === 0,
    { s10: [s10.targetDots, s10.target && +s10.target.stop.toFixed(3)], brk: [s10b.targetDots, s10b.target && +s10b.target.stop.toFixed(4), s10b.aimHit] });

  // T11 洞口的球往洞裡打：角袋、中袋都至少一點，最後一點在洞裡（以前邊框一擋就一點都沒有）
  const s11 = await aimAt({ aim: Math.PI / 4, power: 0.3, spin: 0 }, 0.40, -0.90, 0.40 - 0.4 * Math.SQRT1_2, -0.90 + 0.4 * Math.SQRT1_2);
  const s11b = await aimAt({ aim: Math.PI / 2, power: 0.3, spin: 0 }, 0.38, 0, 0.0, 0);
  const lastIn = r => r.targetDots >= 1 && inPocket(r.targetPts[r.targetPts.length - 1]) && inTable(r);
  L.check('T11 ball at a pocket shot straight in: at least one dot, the last one inside the pocket (corner and side)', lastIn(s11) && lastIn(s11b), { s11: s11.targetPts, s11b: s11b.targetPts });

  // T12 推桿正面撞：藍點（白球跟過去）跟黃點同一條線，藍點畫在上面（比較小、比較高：兩排都看得到、不會閃）
  const s12 = await aimAt({ aim: 0, power: 0.3, spin: 1 }, 0, 0);
  L.check('T12 straight follow shot: blue cue dots sit above the yellow target dots, which sit above the cream aim line',
    s12.afterDots >= 4 && s12.targetDots === 8 && s12.dotY.after > s12.dotY.target + 1e-4 && s12.dotY.target > s12.dotY.aim + 1e-4,
    { after: s12.afterDots, target: s12.targetDots, y: s12.dotY });
  await page.evaluate(() => brickTown.miniEnd());
  allErr.push(...errors.filter(PE));
  await ctx.close();

  // T8 打擊練習：手機（直拿、橫拿）球飛過來時提示列變淡（≤ 0.35）；等球時、揮空之後（球還在飛）、打到之後不淡；點變淡的提示照樣揮棒；
  //    電腦不變淡；球飛到一半按〔不玩了〕也拿掉（審查：不然下一個小遊戲的提示一直是淡的）
  const { devices } = require('playwright');
  const fade = [];
  for (const [dev, desc, want] of [['iPhone 13', devices['iPhone 13'], true], ['iPhone SE', devices['iPhone SE'], true], ['375x553', Object.assign({}, devices['iPhone SE'], { viewport: { width: 375, height: 553 } }), true],
    ['iPhone 13 landscape', devices['iPhone 13 landscape'], true], ['desktop', { viewport: { width: 1280, height: 800 } }, false]]) {
    ({ ctx, page, errors } = await L.open(b, url, Object.assign({}, desc)));
    await L.closeIntro(page);
    await page.evaluate(() => { brickTown.previewInside({ cat: 'friends', kind: 'stadium', size: 1, name: '好友棒球場' }); brickTown.goInside('cage0'); });
    await page.waitForTimeout(300);
    const startBat = async () => { await page.evaluate(() => brickTown.miniStart('batting', 0, { seed: 5 })); await page.waitForTimeout(300); await page.evaluate(() => brickTown.miniFreeze(true)); };
    await startBat();
    const op = () => page.evaluate(() => ({ op: +getComputedStyle(document.getElementById('prompt-wrap')).opacity, fly: document.documentElement.classList.contains('mini-fly'), shown: !document.getElementById('prompt-wrap').hidden, phase: brickTown.mini() && brickTown.mini().phase }));
    // 等透明度真的變到（transition 0.15 秒，慢的機器上要等下一格才開始）；不該變的就等兩格再量
    const settle = async lo => {
      if (lo) await page.waitForFunction(() => +getComputedStyle(document.getElementById('prompt-wrap')).opacity <= 0.35, null, { timeout: 4000 }).catch(() => {});
      else { await page.waitForFunction(() => +getComputedStyle(document.getElementById('prompt-wrap')).opacity > 0.99 || document.getElementById('prompt-wrap').hidden, null, { timeout: 4000 }).catch(() => {}); await page.evaluate(() => new Promise(res => requestAnimationFrame(() => requestAnimationFrame(res)))); }
    };
    const toPitch = async () => { let r = await info(); for (let k = 0; k < 400 && r.phase !== 'wait'; k++) r = await sim(0.05); for (let k = 0; k < 400 && !(r.phase === 'pitch' && r.ball); k++) r = await sim(0.02); return r; };
    let r = await info();
    for (let k = 0; k < 400 && r.phase !== 'wait'; k++) r = await sim(0.05);
    await settle(false);
    const wait = await op();
    r = await toPitch();
    await settle(want);
    const pitch = await op();
    if (dev === 'iPhone 13') await page.screenshot({ path: SHOT('t8_prompt_faded') });
    let swung = null, miss = null, quit = null;
    if (want) {
      // 點變淡的提示：照樣揮棒（太早＝揮空；球還在飛、已經判過了：提示回到不淡）
      await page.click('#prompt');
      swung = (await info()).swing;
      for (let k = 0; k < 200 && r.phase === 'pitch' && r.res !== 'miss'; k++) r = await sim(0.01);
      await settle(false);
      miss = Object.assign({ res: r.res }, await op());
      // 下一球飛到一半就不玩了：不能留著變淡
      r = await toPitch();
      await settle(true);
      const before = await op();
      await page.evaluate(() => brickTown.miniEnd());
      quit = { before: before.fly, after: await page.evaluate(() => document.documentElement.classList.contains('mini-fly')) };
      await startBat();
      r = await info();
    }
    for (let k = 0; k < 400 && r.phase !== 'fly' && r.phase !== 'result'; k++) r = await sim(0.02);
    await settle(false);
    const after = await op();
    await page.evaluate(() => brickTown.miniEnd());
    const gone = await page.evaluate(() => !document.documentElement.classList.contains('mini-fly'));
    const ok = wait.op > 0.99 && !wait.fly && pitch.fly && pitch.shown && !after.fly && (after.op > 0.99 || !after.shown) && gone &&
      (want ? pitch.op <= 0.35 && swung != null && swung >= 0 && miss.res === 'miss' && miss.phase === 'pitch' && !miss.fly && miss.shown && miss.op > 0.99 && quit.before && !quit.after
        : pitch.op > 0.99);
    fade.push({ dev, wait: wait.op, pitch: pitch.op, swung, miss, quit, after: [after.phase, after.op, after.shown], gone, ok });
    allErr.push(...errors.filter(PE));
    await ctx.close();
  }
  L.check('T8 batting: the prompt fades (≤ 0.35) while the pitch flies on phones (portrait and landscape), still swings when tapped, comes back after a miss and on quit mid-pitch; desktop stays solid', fade.every(x => x.ok), fade);

  L.check('T9 no page errors (every page above)', allErr.length === 0, allErr.slice(0, 3));
  await b.close(); server.close();
  const res = L.summary();
  process.exit(res.fails ? 1 : 0);
})();
