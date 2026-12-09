// [12/9] 保齡球曲球：Q（手機〔曲球〕）換「直球 → 往左曲 → 往右曲」；直球直直走、曲球過了一半才彎、到球瓶前大約偏 18 公分
// node test/test_hook.js
const L = require('../test_lib.js');
const path = require('path');
const SHOT = n => path.join(L.DIR, 'shots', 'games', n + '.png');
require('fs').mkdirSync(path.join(L.DIR, 'shots', 'games'), { recursive: true });
(async () => {
  const { server, url } = await L.startServer();
  const b = await L.launch();
  let { ctx, page, errors } = await L.open(b, url, { viewport: { width: 1280, height: 800 } });
  await L.closeIntro(page);
  const info = () => page.evaluate(() => brickTown.mini());
  const sim = s => page.evaluate(x => brickTown.miniSim(x), s);
  const until = async (fn, step) => { let r = await info(); for (let k = 0; k < 200 && !fn(r); k++) r = await sim(step || 0.05); return r; };

  await page.evaluate(() => brickTown.previewInside({ cat: 'friends', kind: 'bowling', size: 2, name: '好友保齡球館' }));
  await page.evaluate(() => brickTown.goInside('lane1'));
  await page.click('canvas');
  await page.keyboard.press('Space');
  await page.waitForTimeout(250);
  await page.evaluate(() => brickTown.miniFreeze(true));

  // H1 Q 換曲球：直球 → 往左曲 → 往右曲 → 直球；按鈕字、下面那行、提示都寫
  const seq = [];
  const hudNow = () => page.evaluate(() => {
    const s = document.querySelector('[data-testid=mini-spin]');
    return { spin: brickTown.mini().spin, btn: s && s.textContent, on: !!(s && s.classList.contains('on')), line: document.querySelector('[data-testid=mini-line]').textContent, prompt: document.getElementById('prompt').textContent };
  });
  seq.push(await hudNow());
  for (let k = 0; k < 3; k++) { await page.keyboard.press('KeyQ'); seq.push(await hudNow()); }
  L.check('H1 Q cycles 直球 → 往左曲 → 往右曲 → 直球 (button, line, prompt)',
    seq.map(s => s.spin).join(',') === '0,-1,1,0' && seq[0].btn === '曲球：直球' && !seq[0].on && seq[1].btn === '曲球：往左曲' && seq[1].on && seq[1].line.includes('往左曲') &&
    seq[2].btn === '曲球：往右曲' && seq[2].line.includes('往右曲') && seq[0].prompt.includes('Q 換曲球'), seq);
  await page.keyboard.press('KeyQ');
  await page.screenshot({ path: SHOT('h1_left_hook_arrow') });
  await page.keyboard.press('KeyQ'); await page.keyboard.press('KeyQ');

  // 出手並記下球走的路（碰到球瓶前）
  const trace = async o => {
    await until(x => x.phase === 'aim');
    const res = await page.evaluate(o => {
      brickTown.miniSet(o); brickTown.miniAction(); brickTown.miniAction();
      const m0 = brickTown.mini(), pts = [];
      let r = m0, touched = null;
      for (let k = 0; k < 1500; k++) {
        r = brickTown.miniSim(0.01);
        if (r.ball && r.ball.touched && !touched) touched = r.ball;
        if (r.ball && r.ball.on && !r.ball.touched) pts.push([r.ball.x, r.ball.z, r.ball.gut]);
        if (r.phase === 'result' || r.phase === 'done') break;
      }
      return { L: m0.L, pts, touched, after: r };
    }, o);
    return res;
  };
  const at = (t, z) => { let best = null; for (const p of t.pts) if (p[1] >= z) best = p; return best; };   // 往北滾：z 越來越小
  const meas = t => {
    const L0 = t.L, z1 = L0.z1 - 0.05, head = L0.z0 + 0.95, D = z1 - head;
    const early = at(t, z1 - 0.4 * D), late = at(t, head + 0.12);
    return { start: t.pts[0] && t.pts[0][0], early: early && early[0], late: late && late[0], D };
  };
  // H2 直球直直走
  const s0 = meas(await trace({ pos: 0, aim: 0, power: 0.5, spin: 0 }));
  L.check('H2 straight ball keeps its line', Math.abs(s0.late - s0.start) < 0.005, s0);
  // H3 往左曲：前四成不彎，到球瓶前往左（−x）偏 12～26 公分
  const sl = meas(await trace({ pos: 0, aim: 0, power: 0.5, spin: -1 }));
  L.check('H3 left hook: straight at first, ~18 cm left by the head pin', Math.abs(sl.early - sl.start) < 0.006 && sl.start - sl.late > 0.12 && sl.start - sl.late < 0.26, sl);
  // H4 往右曲：往右（+x）偏，跟往左一樣多；慢球、快球彎得一樣多（只看距離）
  const sr = meas(await trace({ pos: 0, aim: 0, power: 0.2, spin: 1 }));
  const sr2 = meas(await trace({ pos: 0, aim: 0, power: 1, spin: 1 }));
  L.check('H4 right hook mirrors the left one; slow and fast balls bend the same', sr.late - sr.start > 0.12 && Math.abs((sr.late - sr.start) - (sl.start - sl.late)) < 0.03 && Math.abs((sr2.late - sr2.start) - (sr.late - sr.start)) < 0.03, { sr, sr2, sl });
  // H5 從右邊往左曲：不進溝、碰得到球瓶
  const tr = await trace({ pos: 0.3, aim: 0, power: 0.6, spin: -1 });
  const last = tr.pts[tr.pts.length - 1];
  L.check('H5 hook from the right side stays on the lane and reaches the pins', last && !last[2] && !!tr.touched, { last, touched: tr.touched });
  // H6 定方向之後（力道條）不能換
  await until(x => x.phase === 'aim' || x.phase === 'done');
  let m6 = await info();
  if (m6.phase === 'aim') {
    await page.evaluate(() => { brickTown.miniSet({ spin: 0 }); brickTown.miniAction(); });
    await page.keyboard.press('KeyQ');
    m6 = await info();
  }
  L.check('H6 spin is locked once the direction is set', m6.phase === 'done' || (m6.phase === 'power' && m6.spin === 0), { phase: m6.phase, spin: m6.spin });
  const pe = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  L.check('H7 no page errors (desktop)', pe.length === 0, pe);
  await ctx.close();

  // H8 手機：左下〔曲球〕按一下換；跟右下按鈕、提示字都不重疊
  const { devices } = require('playwright');
  ({ ctx, page, errors } = await L.open(b, url, Object.assign({}, devices['iPhone 13'])));
  await L.closeIntro(page);
  await page.evaluate(() => { brickTown.previewInside({ cat: 'friends', kind: 'bowling', size: 2, name: '好友保齡球館' }); brickTown.goInside('lane1'); });
  await page.waitForTimeout(300);
  await page.locator('#action-btn').tap();
  await page.waitForTimeout(300);
  await page.locator('[data-testid=mini-spin]').tap();
  await page.waitForTimeout(150);
  const ph = await page.evaluate(() => {
    const r = e => { const x = document.querySelector(e); if (!x || x.hidden) return null; const b = x.getBoundingClientRect(); return b.width ? { l: b.left, t: b.top, r: b.right, b: b.bottom } : null; };
    return { spin: brickTown.mini().spin, btn: document.querySelector('[data-testid=mini-spin]').textContent, moves: r('#mini-moves'), act: r('#action-btn'), prompt: r('#prompt-wrap'), vw: innerWidth, vh: innerHeight };
  });
  const apart = (a, c) => !a || !c || a.r <= c.l || c.r <= a.l || a.b <= c.t || c.b <= a.t;
  const inView = q => q && q.l >= 0 && q.t >= 0 && q.r <= ph.vw && q.b <= ph.vh;
  await page.screenshot({ path: SHOT('h8_phone_spin') });
  const pe8 = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  L.check('H8 phone: 〔曲球〕 tap → 往左曲; panel on screen, clear of the action button and the prompt', ph.spin === -1 && ph.btn === '曲球：往左曲' && inView(ph.moves) && apart(ph.moves, ph.act) && apart(ph.moves, ph.prompt) && pe8.length === 0, ph);
  await ctx.close(); await b.close(); server.close();
  const r = L.summary();
  process.exit(r.fails ? 1 : 0);
})();
