// [12/12] 打擊練習選球速：Q 鍵（手機左下〔球速〕）換 混合 → 慢 → 中 → 快 → 混合；從下一球開始算（飛出去的這球不變）；
// 這次開著的時候記住（再一輪、離開再進來都一樣），重新整理就回到混合（不寫進存檔）
// node test/test_speed.js（MAC=1 跑電腦版的檔）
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
  const until = async (fn, step) => { let r = await info(); for (let k = 0; k < 400 && r && !fn(r); k++) r = await sim(step || 0.02); return r; };
  const texts = [];
  const hud = () => page.evaluate(() => {
    const s = document.querySelector('[data-testid=mini-speed]'), k = s && s.querySelector('.k');
    const op = e => e ? Number(getComputedStyle(e).opacity) : null;
    return { btn: s ? s.querySelector('.sp-v').textContent : null, kShown: !!(k && getComputedStyle(k).display !== 'none'),
      line: document.querySelector('[data-testid=mini-line]').textContent, prompt: document.getElementById('prompt').textContent,
      zoneOp: op(document.querySelector('[data-testid=mini-zone-mid]')), speedOp: op(s), movesOp: op(document.getElementById('mini-moves')) };
  });
  const enterCage = async () => {
    await page.evaluate(() => brickTown.previewInside({ cat: 'friends', kind: 'stadium', size: 1, name: '好友棒球場' }));
    await page.evaluate(() => brickTown.goInside('cage0'));
    await page.click('canvas');
    await page.keyboard.press('Space');
    await page.waitForTimeout(200);
    await page.evaluate(() => brickTown.miniFreeze(true));
  };
  await enterCage();

  // S1 一開始是混合：按鈕〔球速：混合 Q〕、提示寫 Q 換球速、等球的時候上面那行不寫球的名字
  let m = await until(x => x.phase === 'wait');
  const h1 = await hud();
  texts.push(h1.btn, h1.prompt, h1.line);
  L.check('S1 default 混合: button 球速：混合 with Q hint, prompt says Q 換球速, no pitch name while waiting',
    m.speed === -1 && h1.btn === '球速：混合' && h1.kShown && h1.prompt.includes('Q 換球速') && h1.prompt.includes('W／S 選高低') && !/慢速球|直球/.test(h1.line), { speed: m.speed, h1 });

  // S2 Q：混合 → 慢 → 中 → 快 → 混合（按鈕跟著換）
  const seq = [];
  for (let k = 0; k < 4; k++) { await page.keyboard.press('KeyQ'); const r = await info(); const hh = await hud(); seq.push([r.speed, hh.btn]); texts.push(hh.btn); }
  L.check('S2 Q cycles 混合 → 慢 → 中 → 快 → 混合, button follows', JSON.stringify(seq) === JSON.stringify([[0, '球速：慢'], [1, '球速：中'], [2, '球速：快'], [-1, '球速：混合']]), seq);

  // S3 選慢：等球時上面那行就寫慢速球；連續 3 球都是慢速球（1 秒到本壘板）
  await page.keyboard.press('KeyQ');
  const h3 = await hud();
  texts.push(h3.line);
  const kinds = [];
  for (let k = 0; k < 3; k++) {
    const r = await until(x => x.phase === 'pitch' && x.ball);
    kinds.push([r.n, r.ball.name, r.ball.kind, r.ball.tf]);
    await until(x => x.phase === 'wait' && x.n === r.n + 1, 0.1);
  }
  L.check('S3 慢: line says 慢速球 while waiting; 3 pitches in a row are 慢速球 (1.0 s)', h3.line.includes('慢速球') && kinds.every(x => x[1] === '慢速球' && x[2] === 0 && x[3] === 1.0), { line: h3.line, kinds });

  // S4 球飛出去之後才換（慢 → 中）：這一球還是慢速球，下一球才是直球；打出去之後（高低變淡的時候）〔球速〕照樣亮著、照樣能換
  const r4 = await until(x => x.phase === 'pitch' && x.ball);
  await page.keyboard.press('KeyQ');
  const r4b = await info(), h4b = await hud();
  const r4fly = await until(x => x.phase === 'fly' || x.phase === 'result', 0.05);
  const h4 = await hud();
  await page.keyboard.press('KeyQ');   // 中 → 快（打出去之後也能換）
  const r4q = await info();
  await page.keyboard.press('KeyQ'); await page.keyboard.press('KeyQ'); await page.keyboard.press('KeyQ');   // 快 → 混合 → 慢 → 中
  const r4w = await until(x => x.phase === 'wait' && x.n === r4.n + 1, 0.1), h4w = await hud();
  const r4c = await until(x => x.phase === 'pitch' && x.ball);
  L.check('S4 change during a pitch: this ball stays 慢速球, next is 直球; after the ball is gone the zone buttons dim but 〔球速〕 stays bright and still works',
    r4.ball.name === '慢速球' && r4b.speed === 1 && r4b.ball.name === '慢速球' && r4c.ball.name === '直球' && r4c.ball.tf === 0.86 &&
    (r4fly.phase === 'fly' || r4fly.phase === 'result') && h4.zoneOp < 0.7 && h4.speedOp === 1 && h4.movesOp === 1 && r4q.speed === 2 &&
    h4b.line.includes('慢速球') && !h4b.line.includes('直球') && r4w.speed === 1 && h4w.line.includes('・直球'),
    { r4: r4.ball, r4b: [r4b.speed, r4b.ball && r4b.ball.name], h4b: h4b.line, h4w: h4w.line, r4c: r4c.ball, fly: r4fly.phase, h4, r4q: r4q.speed });
  await until(x => x.phase === 'wait' && x.n === r4c.n + 1, 0.1);

  // S5 三種球速都打得到：對準中間、時機剛好 → 全壘打（揮棒時機照球速算）
  const swingAt = async speed => {
    await page.evaluate(s => brickTown.miniSet({ speed: s, next: 0, zone: 0 }), speed);
    const r0 = await until(x => x.phase === 'pitch' && x.swingIn != null);
    await sim(Math.max(0, r0.swingIn));
    await page.evaluate(() => brickTown.miniAction());
    await sim(0.4 * 0.28);
    const r1 = await sim(0.1);
    const out = { speed, n: r0.n, name: r0.ball.name, res: r1.res, msg: r1.msg };
    await until(x => (x.phase === 'wait' && x.n === r0.n + 1) || x.phase === 'done', 0.1);
    return out;
  };
  const s5 = [await swingAt(0), await swingAt(1), await swingAt(2)];
  L.check('S5 perfect timing is a 全壘打 at every speed (慢速球, 直球, 快速直球)', s5.map(x => x.name).join(',') === '慢速球,直球,快速直球' && s5.every(x => x.res === 'homer'), s5);

  // S6 換過球速的一輪：結算卡不寫「都是…」；〔再一輪〕之後球速照舊（快），整輪都是快速直球 → 結算卡寫「都是快速直球」
  const r6 = await until(x => x.phase === 'done', 0.25);
  const sub1 = await page.evaluate(() => { const e = document.querySelector('[data-testid=mini-end-sub]'); return e ? e.textContent : null; });
  await page.waitForTimeout(450);   // [12/15] 結算卡剛跳出來 0.4 秒內點不算（四種小遊戲都一樣）
  await page.click('[data-testid=mini-again]');
  await page.waitForTimeout(150);
  await page.evaluate(() => brickTown.miniFreeze(true));
  const r6b = await info(), h6 = await hud();
  const r6c = await until(x => x.phase === 'done', 0.25);
  const sub2 = await page.evaluate(() => { const e = document.querySelector('[data-testid=mini-end-sub]'); return e ? e.textContent : null; });
  texts.push(sub1, sub2);
  await page.screenshot({ path: SHOT('s6_end_card_fast') });
  L.check('S6 mixed round: no 都是 on the end card; 〔再一輪〕 keeps 快, whole round of 快速直球 → 「這輪都是快速直球」',
    r6.phase === 'done' && sub1 && !sub1.includes('都是') && r6b.speed === 2 && h6.btn === '球速：快' && r6c.sp.length === 10 && r6c.sp.every(x => x === 2) && sub2 && sub2.includes('・這輪都是快速直球'),
    { sub1, sub2, speed: r6b.speed, btn: h6.btn, sp: r6c.sp });

  // S6d 結算卡開著的時候按 Q、叫 miniSpeed 都不換；〔再一輪〕照舊是快
  await page.keyboard.press('KeyQ');
  const r6d = await page.evaluate(() => brickTown.miniSpeed());
  L.check('S6d with the end card open, Q and miniSpeed() change nothing', r6d.phase === 'done' && r6d.speed === 2 && r6d.speedPick === 2, { phase: r6d.phase, speed: r6d.speed, pick: r6d.speedPick });

  // S7 離開再進來還是快（這次開著的時候記住）；重新整理之後回到混合（沒有寫進存檔）
  await page.waitForTimeout(450);   // [12/15] 結算卡剛跳出來 0.4 秒內點不算（四種小遊戲都一樣）
  await page.click('[data-testid=mini-back]');
  await page.waitForTimeout(150);
  const gone = await page.evaluate(() => brickTown.mini());
  await page.evaluate(() => { brickTown.goInside('cage0'); return brickTown.miniStart('batting', 0, { seed: 5 }); });
  const r7 = await info();
  const saved = await page.evaluate(() => JSON.stringify(brickTown.getState()));
  await page.evaluate(() => brickTown.miniEnd());
  await page.reload();
  await page.waitForFunction(() => document.body.dataset.townReady === '1', null, { timeout: 30000 });
  await L.closeIntro(page);
  await enterCage();
  const r7b = await info(), h7 = await hud();
  L.check('S7 leaving and coming back keeps 快; after a reload it is 混合 again (nothing saved)',
    gone === null && r7 && r7.speed === 2 && r7b.speed === -1 && h7.btn === '球速：混合' && !/speed|球速/.test(saved), { gone, r7: r7 && r7.speed, r7b: r7b.speed, btn: h7.btn });

  // S8 亂數順序不變：同一個種子，混合跟固定快的 10 球，高低、左右偏一點點都一模一樣（只差球速）
  const roundOf = async speed => {
    await page.evaluate(() => brickTown.miniEnd());
    await page.evaluate(() => { brickTown.goInside('cage0'); return brickTown.miniStart('batting', 0, { seed: 77 }); });
    await page.evaluate(s => brickTown.miniSet({ speed: s }), speed);
    await page.evaluate(() => brickTown.miniFreeze(true));
    return page.evaluate(() => {
      const out = [];
      for (let k = 0; k < 400; k++) { const r = brickTown.miniSim(0.25); if (r.ball && r.phase === 'pitch' && out[r.n] == null) out[r.n] = [r.ball.zone, +(r.ball.vx * r.ball.tf).toFixed(5), r.ball.kind]; if (r.phase === 'done') break; }   // vx×到本壘板的時間＝左右偏多少
      return out;
    });
  };
  const mix = await roundOf(-1), fast = await roundOf(2);
  const kindsMix = new Set(mix.map(x => x && x[2]));
  L.check('S8 same seed: 混合 and 快 rounds have identical heights and sideways offsets; 混合 mixes kinds, 快 is all 快速直球',
    mix.length === 10 && fast.length === 10 && mix.every((x, k) => x && fast[k] && Number.isFinite(x[1]) && x[0] === fast[k][0] && x[1] === fast[k][1]) && fast.every(x => x[2] === 2) && kindsMix.size >= 2,
    { mix, fast });
  await page.evaluate(() => { const c = document.querySelector('[data-testid=mini-back]'); if (c) c.click(); });
  await page.waitForTimeout(100);
  await page.evaluate(() => brickTown.miniEnd());

  // S8b 同一個種子的快一輪：第 k 球前換成混合、球飛出去的時候換回快（這一球剛好也抽到快速直球）→ 結算卡不寫「這輪都是」；
  //     一次等球裡按 4 下 Q 繞一圈回到快 → 照樣寫「這輪都是快速直球」
  const k8 = mix.findIndex((x, i) => i > 0 && x && x[2] === 2);
  const roundWith = async presses => {
    await page.evaluate(() => brickTown.miniEnd());
    await page.evaluate(() => { brickTown.goInside('cage0'); return brickTown.miniStart('batting', 0, { seed: 77 }); });
    await page.evaluate(() => brickTown.miniSet({ speed: 2 }));
    await page.evaluate(() => brickTown.miniFreeze(true));
    await presses();
    const r = await until(x => x.phase === 'done', 0.25);
    const sub = await page.evaluate(() => { const e = document.querySelector('[data-testid=mini-end-sub]'); return e ? e.textContent : null; });
    await page.evaluate(() => { const c = document.querySelector('[data-testid=mini-back]'); if (c) c.click(); });
    await page.waitForTimeout(100);
    return { sp: r.sp, sub };
  };
  const kinds8 = [];
  const b8 = await roundWith(async () => {
    await until(x => x.phase === 'wait' && x.n === k8, 0.1);
    await page.keyboard.press('KeyQ');   // 快 → 混合（這一球照亂數）
    const rp = await until(x => x.phase === 'pitch' && x.ball);
    kinds8.push(rp.ball.kind);
    for (let q = 0; q < 3; q++) await page.keyboard.press('KeyQ');   // 混合 → 慢 → 中 → 快（下一球起）
  });
  const c8 = await roundWith(async () => {
    await until(x => x.phase === 'wait' && x.n === 3, 0.1);
    for (let q = 0; q < 4; q++) await page.keyboard.press('KeyQ');   // 快 → 混合 → 慢 → 中 → 快（同一次等球）
  });
  texts.push(b8.sub, c8.sub);
  L.check('S8b a 快 round with one 混合 pitch (that happened to be 快速直球) has no 這輪都是; going round the four settings inside one wait keeps 這輪都是快速直球',
    k8 > 0 && kinds8[0] === 2 && b8.sp[k8] === -1 && b8.sp.filter(x => x === 2).length === 9 && b8.sub && !b8.sub.includes('都是') &&
    c8.sp.every(x => x === 2) && c8.sub && c8.sub.includes('這輪都是快速直球'), { k8, kinds8, b8, c8 });
  await page.evaluate(() => brickTown.miniEnd());

  // S9 保齡球的 Q 照舊是換曲球（不會動到球速：S8 最後選的是快，回來還是快）；打擊的 W／S 照舊換高低
  await page.evaluate(() => brickTown.previewInside({ cat: 'friends', kind: 'bowling', size: 2, name: '好友保齡球館' }));
  await page.evaluate(() => brickTown.goInside('lane1'));
  await page.click('canvas');
  await page.keyboard.press('Space');
  await page.waitForTimeout(250);
  await page.evaluate(() => brickTown.miniFreeze(true));
  await page.keyboard.press('KeyQ');
  const r9 = await info();
  await page.evaluate(() => brickTown.miniEnd());
  await enterCage();
  await page.keyboard.press('KeyW');
  const r9b = await info();
  L.check('S9 Q in bowling still switches the hook (speed untouched); W in batting still raises the swing', r9.kind === 'bowling' && r9.spin === -1 && r9.speedPick === 2 && r9b.kind === 'batting' && r9b.zone === 1 && r9b.speed === 2, { r9: [r9.kind, r9.spin, r9.speedPick], r9b: [r9b.kind, r9b.zone, r9b.speed] });
  await page.evaluate(() => brickTown.miniEnd());

  const pe = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  const bad = BANNED.filter(w => texts.join('\n').includes(w));
  L.check('S10 no page errors, no banned words (desktop)', pe.length === 0 && bad.length === 0, { pe, bad, texts });
  await ctx.close();

  // S11 手機直拿、橫拿（含 Safari 有工具列的矮畫面）：直拿〔球速〕在〔中〕右邊、橫拿在〔低〕下面；換字的時候整排不會變寬變窄；
  //     點一下換成慢；在幾種狀態都量（剛進來、投出快速直球高球〔上面那行會折行〕、揮空寫「這球比較高」之後的下一次等球）：
  //     按鈕、提示、上面的面板、右下按鈕、左上角的字都不重疊、都在畫面裡
  const { devices } = require('playwright');
  const SE = devices['iPhone SE'];
  const DEVS = [['iPhone 13', devices['iPhone 13']], ['iPhone 13 landscape', devices['iPhone 13 landscape']], ['iPhone SE', SE], ['iPhone SE landscape', devices['iPhone SE landscape']],
    ['375x553', Object.assign({}, SE, { viewport: { width: 375, height: 553 } })], ['568x276', Object.assign({}, devices['iPhone SE landscape'], { viewport: { width: 568, height: 276 } })]];
  const lay = [];
  for (const [dev, desc] of DEVS) {
    ({ ctx, page, errors } = await L.open(b, url, Object.assign({}, desc)));
    await L.closeIntro(page);
    await page.evaluate(() => { brickTown.previewInside({ cat: 'friends', kind: 'stadium', size: 1, name: '好友棒球場' }); brickTown.goInside('cage0'); });
    await page.waitForTimeout(300);
    await page.locator('#action-btn').tap();
    await page.waitForTimeout(300);
    await page.evaluate(() => brickTown.miniFreeze(true));
    const measure = () => page.evaluate(() => {
      const r = e => { const x = document.querySelector(e); if (!x || x.hidden) return null; const b = x.getBoundingClientRect(); return b.width ? { l: b.left, t: b.top, r: b.right, b: b.bottom } : null; };
      const s = document.querySelector('[data-testid=mini-speed]'), k = s && s.querySelector('.k'), m = brickTown.mini();
      return { speed: m.speed, phase: m.phase, kind: m.ball && m.ball.kind, btn: s.querySelector('.sp-v').textContent, kShown: !!(k && getComputedStyle(k).display !== 'none'),
        prompt: document.getElementById('prompt').textContent, line: document.querySelector('[data-testid=mini-line]').textContent, msg: document.querySelector('[data-testid=mini-msg]').textContent,
        moves: r('#mini-moves'), mid: r('[data-testid=mini-zone-mid]'), lo: r('[data-testid=mini-zone-low]'), spd: r('[data-testid=mini-speed]'), act: r('#action-btn'), pw: r('#prompt-wrap'),
        hud: r('#mini-hud'), badge: r('[data-testid=hud-badge]'), vw: innerWidth, vh: innerHeight };
    });
    const apart = (a, c) => !a || !c || a.r <= c.l || c.r <= a.l || a.b <= c.t || c.b <= a.t;
    const states = [];
    const st0 = await measure();
    states.push(['start', st0]);
    await page.locator('[data-testid=mini-speed]').tap();
    await page.waitForTimeout(120);
    const st1 = await measure();
    states.push(['tap', st1]);
    // 快速直球、高球（上面那行最長）：揮低的、時機剛好 → 揮空（這球比較高）
    await page.evaluate(() => brickTown.miniSet({ speed: 2, next: 1, zone: -1 }));
    let r = await page.evaluate(() => { let r = brickTown.mini(); for (let k = 0; k < 400 && !(r.phase === 'pitch' && r.swingIn != null); k++) r = brickTown.miniSim(0.02); return r; });
    const st2 = await measure();
    states.push(['pitch', st2]);
    await page.locator('[data-testid=mini-speed]').tap();   // 球飛出去的時候換（快 → 混合）：這一球不變、不會揮棒
    await page.waitForTimeout(80);
    const st2b = await measure();
    r = await page.evaluate(s => brickTown.miniSim(Math.max(0, s)), r.swingIn);
    await page.evaluate(() => brickTown.miniAction());
    await page.evaluate(() => { let r = brickTown.mini(); for (let k = 0; k < 400 && !(r.phase === 'wait' && r.light); k++) r = brickTown.miniSim(0.05); return r; });
    const st3 = await measure();
    states.push(['after-miss', st3]);
    await page.screenshot({ path: SHOT('s11_' + dev.replace(/\s+/g, '_')) });
    const port = st0.vh > st0.vw;
    const bad = states.filter(([, q]) => !(q.moves && q.spd && q.mid && q.lo && apart(q.moves, q.act) && apart(q.moves, q.pw) && apart(q.moves, q.hud) && apart(q.pw, q.hud) && apart(q.pw, q.act) &&
      apart(q.moves, q.badge) && q.moves.l >= 0 && q.moves.t >= 0 && q.moves.r <= q.vw && q.moves.b <= q.vh && (!q.pw || (q.pw.t >= 0 && q.pw.b <= q.vh)) &&
      (port ? q.spd.l >= q.mid.r && q.spd.t < q.mid.b && q.spd.b > q.mid.t : q.spd.t >= q.lo.b))).map(([n]) => n);
    const pe11 = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
    const steadyW = Math.abs((st0.moves.r - st0.moves.l) - (st1.moves.r - st1.moves.l)) < 1;
    lay.push({ dev, ok: bad.length === 0 && st0.btn === '球速：混合' && st1.speed === 0 && st1.btn === '球速：慢' && !st1.kShown && st0.prompt.includes('左下選高低') && !st0.prompt.includes('球速') &&
      steadyW && st2.kind === 2 && st2.line.includes('快速直球') && st2b.speed === -1 && st2b.kind === 2 && st3.msg.includes('這球比較高') && pe11.length === 0,
      bad, steadyW, s: states.map(([n, q]) => [n, q.line, q.msg, q.hud && Math.round(q.hud.b), q.pw && Math.round(q.pw.t), q.moves && [Math.round(q.moves.l), Math.round(q.moves.t), Math.round(q.moves.r), Math.round(q.moves.b)]]), pe11 });
    await ctx.close();
  }
  L.check('S11 phone (13, SE, portrait, landscape, short Safari): 〔球速〕 beside 〔中〕 (portrait) / under 〔低〕 (landscape), steady width, tap → 慢; nothing overlaps in any state', lay.every(x => x.ok), lay);

  // S12 投過來的球不會被提示擋住（直拿；中間、高球幾乎看得到全程，低球最多擋一小段）——以後提示又往上移，這一項會先抓到
  //     （提示往上移的時候量到 81～98%；固定種子，每次球路一樣，不會因為亂數剛好偏一點就不過）
  const occ = [];
  for (const [dev, desc] of [['iPhone 13', devices['iPhone 13']], ['375x667', Object.assign({}, SE, { viewport: { width: 375, height: 667 } })]]) {
    ({ ctx, page, errors } = await L.open(b, url, Object.assign({}, desc)));
    await L.closeIntro(page);
    await page.evaluate(() => { brickTown.previewInside({ cat: 'friends', kind: 'stadium', size: 1, name: '好友棒球場' }); brickTown.goInside('cage0'); });
    await page.waitForTimeout(300);
    await page.evaluate(() => brickTown.miniStart('batting', 0, { seed: 12 }));
    await page.waitForTimeout(400);
    await page.evaluate(() => brickTown.miniFreeze(true));
    for (const sp of [1, 2]) for (const z of [1, 0, -1]) {
      const o = await page.evaluate(async ([sp, z]) => {
        let r = brickTown.mini();
        for (let k = 0; k < 400 && r.phase !== 'wait'; k++) r = brickTown.miniSim(0.05);
        brickTown.miniSet({ speed: sp, next: z, zone: z });
        for (let k = 0; k < 400 && !(r.phase === 'pitch' && r.ball); k++) r = brickTown.miniSim(0.02);
        await new Promise(res => requestAnimationFrame(() => requestAnimationFrame(res)));
        const cam = brickTown.debugScene().scene.children.find(o => o.isCamera), pr = document.getElementById('prompt-wrap').getBoundingClientRect();
        let hidden = 0, total = 0;
        while (r.phase === 'pitch' && r.swingIn > 0) {
          const v = new THREE.Vector3(r.ball.x, r.ball.y, r.ball.z).project(cam), sx = (v.x + 1) / 2 * innerWidth, sy = (1 - v.y) / 2 * innerHeight;
          total++;
          if (sx >= pr.left && sx <= pr.right && sy >= pr.top && sy <= pr.bottom) hidden++;
          r = brickTown.miniSim(0.02);
        }
        for (let k = 0; k < 400 && r.phase !== 'wait' && r.phase !== 'done'; k++) r = brickTown.miniSim(0.1);
        return { total, pct: total ? Math.round(100 * hidden / total) : 100 };
      }, [sp, z]);
      occ.push({ dev, sp, z, total: o.total, pct: o.pct, ok: o.total > 10 && o.pct <= (z < 0 ? 25 : 10) });
    }
    await ctx.close();
  }
  L.check('S12 portrait: the prompt hides at most 10% of a 中/高 pitch and 25% of a 低 pitch (iPhone 13, 375x667; fixed seed)', occ.every(x => x.ok), occ);
  await b.close(); server.close();
  const r = L.summary();
  process.exit(r.fails ? 1 : 0);
})();
