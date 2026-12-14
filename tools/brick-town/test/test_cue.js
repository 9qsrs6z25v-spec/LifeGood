// [12/10] 撞球桿法：Q（手機〔桿法〕）換「定桿 → 推桿 → 拉桿」；白球碰到第一顆球之後：定桿停住或沿切線走、推桿往前跟、拉桿往回退
// 瞄準時多一排淡藍色小點：碰到之後白球大概往哪走；先碰到邊框就當作沒有桿法
// node test/test_cue.js（MAC=1 跑電腦版的檔）
const L = require('../test_lib.js');
const path = require('path');
const SHOT = n => path.join(L.DIR, 'shots', 'games', n + '.png');
require('fs').mkdirSync(path.join(L.DIR, 'shots', 'games'), { recursive: true });
const BANNED = ['失敗', '斷了', '可惜', '扣分', '降級', '落後', '排名', '贏過', '解鎖', '限時', '購買', '升級方案', '還沒做到', '比去年', '最好的一年', '升級', 'NT$'];
(async () => {
  const { server, url } = await L.startServer();
  const b = await L.launch();
  let { ctx, page, errors } = await L.open(b, url, { viewport: { width: 1280, height: 800 } });
  await L.closeIntro(page);
  const info = () => page.evaluate(() => brickTown.mini());
  const sim = s => page.evaluate(x => brickTown.miniSim(x), s);
  const until = async (fn, step) => { let r = await info(); for (let k = 0; k < 300 && !fn(r); k++) r = await sim(step || 0.05); return r; };
  const texts = [];

  await page.evaluate(() => brickTown.previewInside({ cat: 'friends', kind: 'billiards', size: 1, name: '好友撞球館' }));
  await page.evaluate(() => brickTown.goInside('table0'));
  await page.click('canvas');
  await page.keyboard.press('Space');
  await page.waitForTimeout(250);
  await page.evaluate(() => brickTown.miniFreeze(true));

  // C1 Q 換桿法：定桿 → 推桿 → 拉桿 → 定桿；按鈕字、下面那行、提示；推桿球桿打白球上面、拉桿打下面
  const hudNow = () => page.evaluate(() => {
    const s = document.querySelector('[data-testid=mini-spin]'), m = brickTown.mini();
    return { spin: m.spin, cueY: m.cueY, btn: s && s.textContent, on: !!(s && s.classList.contains('on')), line: document.querySelector('[data-testid=mini-line]').textContent, prompt: document.getElementById('prompt').textContent };
  });
  const seq = [await hudNow()];
  for (let k = 0; k < 3; k++) { await page.keyboard.press('KeyQ'); seq.push(await hudNow()); }
  texts.push(...seq.map(s => s.btn + s.line + s.prompt));
  L.check('C1 Q cycles 定桿 → 推桿 → 拉桿 → 定桿 (button, line, prompt); cue tip high for 推桿, low for 拉桿',
    seq.map(s => s.spin).join(',') === '0,1,-1,0' && seq[0].btn === '桿法：定桿' && !seq[0].on && seq[1].btn === '桿法：推桿' && seq[1].on && seq[1].line.includes('推桿') &&
    seq[2].btn === '桿法：拉桿' && seq[2].on && seq[2].line.includes('拉桿') && !seq[0].line.includes('定桿') && seq[0].prompt.includes('Q 換桿法') &&
    seq[1].cueY > seq[0].cueY + 0.01 && seq[2].cueY < seq[0].cueY - 0.01 && seq[2].cueY > -0.03, seq);

  // 擺球：白球 (0, 0.5)、1 號 (dx, 0)，其他球拿掉
  const T = (await info()).T;
  const place = (o, dx, cueX, cueZ, objZ) => page.evaluate(([o, dx, T, cx, cz, oz]) => brickTown.miniSet(Object.assign({
    balls: [{ id: 0, x: cx, z: cz, on: true }, { id: 1, x: dx, z: oz, on: true }].concat([2, 3, 4, 5, 6].map(id => ({ id, on: false }))), potted: [] }, o)), [o, dx, T, cueX == null ? 0 : cueX, cueZ == null ? 0.5 : cueZ, objZ == null ? 0 : objZ]);
  // 出桿並記下白球走的路；碰到那一刻（1 號開始動）
  const trace = (o) => page.evaluate(o => {
    brickTown.miniAction(); brickTown.miniAction();
    const pts = [];
    let r = brickTown.mini(), t = 0, contact = null;
    const o1 = r.balls.find(x => x.id === 1);
    for (let k = 0; k < 1500; k++) {
      r = brickTown.miniSim(0.01); t += 0.01;
      const c = r.balls.find(x => x.id === 0), b1 = r.balls.find(x => x.id === 1);
      if (!contact && (Math.abs(b1.x - o1.x) > 1e-6 || Math.abs(b1.z - o1.z) > 1e-6)) contact = { t, x: c.x, z: c.z };
      pts.push([t, c.x, c.z, c.on]);
      if (r.phase === 'result' || r.phase === 'done') break;
    }
    return { pts, contact, end: pts[pts.length - 1], msg: r.msg };
  }, o);
  const at = (tr, t) => tr.pts.find(p => p[0] >= t - 1e-9);

  // C2 瞄準時的淡藍色小點：正面撞，定桿沒有（停住）、推桿往前、拉桿往後
  const aims = {};
  for (const spin of [0, 1, -1]) {
    await until(x => x.phase === 'aim');
    await place({ aim: 0, power: 0.3, spin }, 0);
    await sim(0.01);
    aims[spin] = await info();
    if (spin === 1) await page.screenshot({ path: SHOT('c2_follow_line') });
    if (spin === -1) await page.screenshot({ path: SHOT('c2_draw_line') });
  }
  const A = s => ({ dots: aims[s].afterDots, dz: aims[s].after && aims[s].after.dz, mag: aims[s].after && aims[s].after.mag });
  L.check('C2 aim: after-path dots — 定桿 none (stops), 推桿 forward, 拉桿 back', A(0).dots === 0 && A(1).dots >= 4 && A(1).dz < -0.99 && A(-1).dots >= 4 && A(-1).dz > 0.99, { s0: A(0), s1: A(1), s2: A(-1) });

  // C3 真的打：正面撞 1 號，定桿停在碰到的地方、推桿往前跟、拉桿退回來
  const shots = {};
  for (const spin of [0, 1, -1]) {
    await until(x => x.phase === 'aim');
    await place({ aim: 0, power: 0.3, spin }, 0);
    shots[spin] = await trace();
  }
  const d3 = s => shots[s].contact && +(shots[s].end[2] - shots[s].contact.z).toFixed(3);   // 往北（−z）是往前
  L.check('C3 straight shot: 定桿 stops at the contact, 推桿 follows ≥ 12 cm, 拉桿 draws back ≥ 8 cm', shots[0].contact && Math.abs(d3(0)) < 0.04 && d3(1) < -0.12 && d3(-1) > 0.08, { s0: d3(0), s1: d3(1), s2: d3(-1) });

  // C4 切球（偏半顆）：碰到 0.4～0.5 秒後白球走的方向跟瞄準時畫的方向差不到 8 度（推桿、拉桿、定桿）
  const dirs = [];
  for (const spin of [0, 1, -1]) {
    await until(x => x.phase === 'aim');
    await place({ aim: 0, power: 0.5, spin }, 0.035);
    await sim(0.01);
    const pre = (await info()).after;
    const tr = await trace();
    const p1 = at(tr, tr.contact.t + 0.4), p2 = at(tr, tr.contact.t + 0.5);
    const mx = p2[1] - p1[1], mz = p2[2] - p1[2], ml = Math.hypot(mx, mz);
    const deg = Math.acos(Math.max(-1, Math.min(1, (mx * pre.dx + mz * pre.dz) / ml))) * 180 / Math.PI;
    dirs.push({ spin, pre: [pre.dx, pre.dz].map(v => +v.toFixed(3)), moved: [mx / ml, mz / ml].map(v => +v.toFixed(3)), deg: +deg.toFixed(1) });
  }
  L.check('C4 cut shot: the cue ball goes where the light-blue dots pointed (< 8°), 推桿 bends forward, 拉桿 back', dirs.every(d => d.deg < 8) && dirs[1].pre[1] < dirs[0].pre[1] - 0.2 && dirs[2].pre[1] > dirs[0].pre[1] + 0.2, dirs);

  // C5 先碰到邊框：桿法不算，三種打法白球停在同一個地方；也不畫碰到之後的點
  const rail = [];
  for (const spin of [0, 1, -1]) {
    await until(x => x.phase === 'aim');
    await place({ aim: Math.PI / 2, power: 0.5, spin }, -0.3, 0.2, 0.5, -0.6);
    await sim(0.01);
    const pre = await info();
    const tr = await trace();
    rail.push({ spin, after: pre.after, dots: pre.afterDots, end: tr.end.slice(1, 3).map(v => +v.toFixed(4)) });
  }
  L.check('C5 rail first: no stroke effect (same stop point), no after-path', rail.every(r => r.after === null && r.dots === 0) && rail[1].end.join() === rail[0].end.join() && rail[2].end.join() === rail[0].end.join(), rail);

  // C6 拉桿離得越遠越拉不回來（瞄準時畫的點比較短）；推桿不會
  const farNear = {};
  for (const [k, cz, spin] of [['dn', 0.25, -1], ['df', 0.9, -1], ['fn', 0.25, 1], ['ff', 0.9, 1]]) {
    await until(x => x.phase === 'aim');
    await place({ aim: 0, power: 0.5, spin }, 0, 0, cz, cz === 0.25 ? 0 : -0.6);
    await sim(0.01);
    const r = await info();
    farNear[k] = { mag: r.after && +r.after.mag.toFixed(3), t: +r.aimHit.t.toFixed(3) };
  }
  L.check('C6 拉桿 is weaker from far away; 推桿 is not', farNear.df.mag < farNear.dn.mag - 0.03 && Math.abs(farNear.ff.mag - farNear.fn.mag) < 1e-3, farNear);

  // C7 定方向之後（力道條）不能換；打完一桿還是同一種；再一局回到定桿
  await until(x => x.phase === 'aim');
  await page.evaluate(() => { brickTown.miniSet({ spin: 1 }); brickTown.miniAction(); });
  await page.keyboard.press('KeyQ');
  const m7 = await info();
  await page.evaluate(() => brickTown.miniAction());
  const m7b = await until(x => x.phase === 'aim');
  L.check('C7 stroke locked during the power bar; kept for the next shot', m7.phase === 'power' && m7.spin === 1 && m7b.spin === 1, { p: m7.phase, s: m7.spin, next: m7b.spin });
  await page.evaluate(() => brickTown.miniSet({ balls: [1, 2, 3, 4, 5, 6].map(id => ({ id, on: false })), potted: [1, 2, 3, 4, 5, 6] }));
  await page.evaluate(() => { brickTown.miniAction(); brickTown.miniAction(); });
  await until(x => x.phase === 'done');
  await page.waitForSelector('[data-testid=sheet][data-kind=mini-end]');
  await page.waitForTimeout(450);   // [12/15] 結算卡剛跳出來 0.4 秒內點不算（四種小遊戲都一樣）
  await page.click('[data-testid=mini-again]');
  await page.waitForTimeout(150);
  const m7c = await page.evaluate(() => ({ spin: brickTown.mini().spin, btn: document.querySelector('[data-testid=mini-spin]').textContent }));
  L.check('C7 再一局 starts again with 定桿', m7c.spin === 0 && m7c.btn === '桿法：定桿', m7c);

  // C8 保齡球的曲球還是一樣（同一顆鍵）
  await page.keyboard.press('Escape');
  await page.waitForTimeout(150);
  await page.evaluate(() => { brickTown.previewInside({ cat: 'friends', kind: 'bowling', size: 2, name: '好友保齡球館' }); brickTown.goInside('lane1'); });
  await page.click('canvas');
  await page.keyboard.press('Space');
  await page.waitForTimeout(250);
  await page.evaluate(() => brickTown.miniFreeze(true));
  await page.keyboard.press('KeyQ');
  const m8 = await page.evaluate(() => ({ kind: brickTown.mini().kind, spin: brickTown.mini().spin, btn: document.querySelector('[data-testid=mini-spin]').textContent }));
  L.check('C8 bowling hook unchanged (Q → 往左曲)', m8.kind === 'bowling' && m8.spin === -1 && m8.btn === '曲球：往左曲', m8);
  await page.keyboard.press('Escape');
  const pe = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  const bad = BANNED.filter(w => texts.join('\n').includes(w));
  L.check('C9 no page errors, no banned words (desktop)', pe.length === 0 && bad.length === 0, { pe, bad });
  await ctx.close();

  // C10 手機：左下〔桿法〕按一下換推桿；跟右下按鈕、提示字都不重疊
  const { devices } = require('playwright');
  ({ ctx, page, errors } = await L.open(b, url, Object.assign({}, devices['iPhone 13'])));
  await L.closeIntro(page);
  await page.evaluate(() => { brickTown.previewInside({ cat: 'friends', kind: 'billiards', size: 1, name: '好友撞球館' }); brickTown.goInside('table0'); });
  await page.waitForTimeout(300);
  await page.locator('#action-btn').tap();
  await page.waitForTimeout(300);
  await page.locator('[data-testid=mini-spin]').tap();
  await page.waitForTimeout(150);
  const ph = await page.evaluate(() => {
    const r = e => { const x = document.querySelector(e); if (!x || x.hidden) return null; const b = x.getBoundingClientRect(); return b.width ? { l: b.left, t: b.top, r: b.right, b: b.bottom } : null; };
    return { spin: brickTown.mini().spin, btn: document.querySelector('[data-testid=mini-spin]').textContent, prompt: document.getElementById('prompt').textContent, moves: r('#mini-moves'), act: r('#action-btn'), pw: r('#prompt-wrap'), vw: innerWidth, vh: innerHeight };
  });
  const apart = (a, c) => !a || !c || a.r <= c.l || c.r <= a.l || a.b <= c.t || c.b <= a.t;
  const inView = q => q && q.l >= 0 && q.t >= 0 && q.r <= ph.vw && q.b <= ph.vh;
  await page.screenshot({ path: SHOT('c10_phone_cue') });
  const pe10 = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  L.check('C10 phone: 〔桿法〕 tap → 推桿; prompt says 換桿法; panel on screen, clear of the action button and the prompt', ph.spin === 1 && ph.btn === '桿法：推桿' && ph.prompt.includes('換桿法') && inView(ph.moves) && apart(ph.moves, ph.act) && apart(ph.moves, ph.pw) && pe10.length === 0, ph);
  await ctx.close(); await b.close(); server.close();
  const r = L.summary();
  process.exit(r.fails ? 1 : 0);
})();
