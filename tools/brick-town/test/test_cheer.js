// [12/14] 撞球：白球路上可能進洞（直接走進洞口、邊框線再過去一點、或碰邊框反彈一次之後擦進洞）時，走進洞口那一點畫橘框、
//   上面那行寫「這個方向白球可能會進洞」（真的打出去會進洞）；
//   KTV：唱完先放 1.6 秒小煙火再出結算卡（上面的面板變淡、火花不碰天花板、不穿進大店的落地音箱）；
//   放的時候點一下（空白鍵）直接看結果；結算卡剛跳出來 0.4 秒內點畫面不算；減少動態效果時不放（放到一半改成減少也馬上收）
// [12/15] E1：保齡球、撞球、打擊練習的結算卡也一樣，剛跳出來 0.4 秒內點畫面不算
// node test/test_cheer.js（MAC=1 跑電腦版的檔）
const L = require('../test_lib.js');
const { devices } = require('playwright');
const path = require('path');
const SHOT = n => path.join(L.DIR, 'shots', 'games', n + '.png');
require('fs').mkdirSync(path.join(L.DIR, 'shots', 'games'), { recursive: true });
const PE = e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e);
const WARN = '這個方向白球可能會進洞';
const BANNED = ['失敗', '斷了', '可惜', '扣分', '降級', '落後', '排名', '贏過', '解鎖', '限時', '購買', '升級方案', '還沒做到', '比去年', '最好的一年', '升級', 'NT$'];
(async () => {
  const { server, url } = await L.startServer();
  const b = await L.launch();
  let { ctx, page, errors } = await L.open(b, url, { viewport: { width: 1280, height: 800 } });
  await L.closeIntro(page);
  const allErr = [], texts = [];
  const info = () => page.evaluate(() => brickTown.mini());
  const sim = s => page.evaluate(x => brickTown.miniSim(x), s);
  const until = async (fn, step) => { let r = await info(); for (let k = 0; k < 400 && r && !fn(r); k++) r = await sim(step || 0.05); return r; };
  const line = () => page.evaluate(() => document.querySelector('[data-testid=mini-line]').textContent);

  await page.evaluate(() => brickTown.previewInside({ cat: 'friends', kind: 'billiards', size: 1, name: '好友撞球館' }));
  await page.evaluate(() => brickTown.goInside('table0'));
  await page.click('canvas');
  await page.keyboard.press('Space');
  await page.waitForTimeout(250);
  await page.evaluate(() => brickTown.miniFreeze(true));
  const T = (await info()).T;
  const set = (o, balls) => page.evaluate(([o, balls]) => brickTown.miniSet(Object.assign({ balls: balls.concat([1, 2, 3, 4, 5, 6].filter(id => !balls.some(x => x.id === id)).map(id => ({ id, on: false }))), potted: [] }, o)), [o, balls]);
  const aimAt = async (o, balls) => { await until(x => x.phase === 'aim'); await set(o, balls); return sim(0.01); };
  // 白球 (0.2, 0.5) 往右邊中袋 (HX, 0)
  const ang = Math.atan2(T.HX - 0.2, 0.5);
  const cue = [{ id: 0, x: 0.2, z: 0.5, on: true }];

  // C1 往中袋：瞄準線停在洞口、橘框、上面那行寫出來；沒有球可以碰：不畫碰到之後的點
  const c1 = await aimAt({ aim: ang, power: 0.4, spin: 0 }, cue);
  const l1 = await line();
  texts.push(l1);
  await page.screenshot({ path: SHOT('p1_pocket_warn') });
  const dPocket = Math.hypot(c1.aimHit.x - T.HX, c1.aimHit.z);
  L.check('C1 aiming the cue ball into the side pocket: aim line stops at the pocket mouth, orange frame there, line says 這個方向白球可能會進洞; no ghost or after-dots',
    c1.aimHit.pocket === true && c1.aimHit.ball === null && c1.pocketWarn && c1.pocketMark && c1.targetDots === 0 && c1.afterDots === 0 &&
    l1.includes(WARN) && Math.abs(dPocket - 0.075) < 1e-3 && c1.aimDots >= 3 && c1.pocketMarkAt && Math.hypot(c1.pocketMarkAt[0] - c1.aimHit.x, c1.pocketMarkAt[1] - c1.aimHit.z) < 1e-6,
    { aimHit: c1.aimHit, dPocket, l1, dots: c1.aimDots, at: c1.pocketMarkAt });

  // C2 力道條的時候還寫著；真的打出去：白球進洞
  await page.evaluate(() => brickTown.miniAction());
  const c2a = await sim(0.01);
  const l2a = await line();
  await page.evaluate(() => brickTown.miniAction());
  const c2 = await until(x => x.phase !== 'shoot' && x.phase !== 'roll', 0.02);
  L.check('C2 still warned on the power bar; the shot really drops the cue ball in that pocket', c2a.phase === 'power' && c2a.pocketWarn && l2a.includes(WARN) && c2.cueIn === true,
    { p: [c2a.phase, c2a.pocketWarn, l2a], after: [c2.phase, c2.cueIn, c2.msg] });

  // C3 轉開一點（先碰到長邊）：不寫、沒有橘框；轉回去又寫（上面那行跟著換）
  const c3 = await aimAt({ aim: ang - 0.25, power: 0.4, spin: 0 }, cue);
  const l3 = await line();
  const c3b = await aimAt({ aim: ang, power: 0.4, spin: 0 }, cue);
  const l3b = await line();
  L.check('C3 turned a little (the cushion comes first): no warning, no frame; turned back: warned again',
    !c3.pocketWarn && !c3.pocketMark && !c3.aimHit.pocket && !l3.includes('會進洞') && c3b.pocketWarn && l3b.includes('會進洞'), { c3: c3.aimHit, l3, l3b });

  // C4 洞口前面有一顆球：先碰到球（照舊有白框、黃點），不寫會進洞
  const c4 = await aimAt({ aim: ang, power: 0.4, spin: 0 }, cue.concat([{ id: 1, x: 0.2 + 0.25 * Math.sin(ang), z: 0.5 - 0.25 * Math.cos(ang), on: true }]));
  L.check('C4 a ball in front of the pocket: it is hit first (ghost and yellow dots), no pocket warning', c4.aimHit.ball === 1 && !c4.aimHit.pocket && !c4.pocketWarn && c4.targetDots > 0, c4.aimHit);

  // C5 角袋也一樣：從 (0.1, 0.3) 往角袋口裡面一點 (0.43, −0.93)（直接瞄角落那一點會先碰到長邊）
  const angC = Math.atan2(0.43 - 0.1, 0.3 + 0.93);
  const c5 = await aimAt({ aim: angC, power: 0.4, spin: 0 }, [{ id: 0, x: 0.1, z: 0.3, on: true }]);
  const dC = Math.min(...[[-1, -1], [1, -1], [-1, 1], [1, 1]].map(([sx, sz]) => Math.hypot(c5.aimHit.x - sx * T.HX, c5.aimHit.z - sz * T.HZ)));
  L.check('C5 toward a corner pocket: warned, the aim line stops at that pocket\'s mouth', c5.aimHit.pocket && c5.pocketWarn && Math.abs(dC - 0.095) < 1e-3, { aimHit: c5.aimHit, dC });

  // 打出去：白球真的進洞了沒（c 是 aimAt 回來的；力道用 miniSet 的 power）
  const fire = async () => { await page.evaluate(() => brickTown.miniAction()); await sim(0.01); await page.evaluate(() => brickTown.miniAction()); return until(x => x.phase !== 'shoot' && x.phase !== 'roll', 0.02); };
  const near = (at, px, pz, cr) => at && Math.abs(Math.hypot(at[0] - px, at[1] - pz) - cr) < 2e-3;
  // C6 從 (0.3, 0.5) 瞄中袋正中間：會先擦到長邊（瞄準線停在邊框），反彈之後走進中袋 → 一樣提醒，橘框畫在洞口；真的打出去會進
  const c6 = await aimAt({ aim: Math.atan2(T.HX - 0.3, 0.5), power: 0.4, spin: 0 }, [{ id: 0, x: 0.3, z: 0.5, on: true }]);
  const l6 = await line();
  texts.push(l6);
  await page.screenshot({ path: SHOT('p6_bounce_warn') });
  const c6b = await fire();
  L.check('C6 aimed at the side pocket centre from (0.3, 0.5): the cue kisses the long cushion first (aim line stops there), then slides in → warned, orange frame at the pocket mouth; the shot really drops it',
    c6.aimHit.pocket && c6.aimHit.ball === null && Math.abs(Math.abs(c6.aimHit.x) - (T.HX - 0.035)) < 1e-6 && c6.pocketWarn && near(c6.pocketMarkAt, T.HX, 0, 0.075) && l6.includes(WARN) && c6.targetDots === 0 && c6b.cueIn === true,
    { aimHit: c6.aimHit, at: c6.pocketMarkAt, l6, cueIn: c6b.cueIn });
  // C7 從 C5 那一點直接瞄角袋正中間（先碰到長邊）：一樣提醒；真的打出去會進
  const c7 = await aimAt({ aim: Math.atan2(T.HX - 0.1, 0.3 + T.HZ), power: 0.4, spin: 0 }, [{ id: 0, x: 0.1, z: 0.3, on: true }]);
  const c7b = await fire();
  L.check('C7 aimed straight at the corner pocket centre from (0.1, 0.3) (long cushion first): warned, the predicted entry is the corner mouth (frame hidden: farther than the aim line); the shot really drops it',
    c7.aimHit.pocket && c7.pocketWarn && near([c7.aimHit.mx, c7.aimHit.mz], T.HX, -T.HZ, 0.095) && c7.aimHit.md > 0.96 && !c7.pocketMark && c7b.cueIn === true, { aimHit: c7.aimHit, at: c7.pocketMarkAt, cueIn: c7b.cueIn });
  // C8 大力往長邊正正打、離中袋 6.9 cm：邊框線再過去一點點就是洞口範圍（一步走太多直接掉進去）→ 一樣提醒；用力打真的進
  const c8 = await aimAt({ aim: Math.PI / 2, power: 1, spin: 0 }, [{ id: 0, x: 0.2, z: 0.069, on: true }]);
  const c8b = await fire();
  L.check('C8 a hard shot straight into the long cushion 6.9 cm from the side pocket: warned (it can overshoot into the pocket in one step); the hard shot really drops it',
    c8.aimHit.pocket && c8.pocketWarn && near(c8.pocketMarkAt, T.HX, 0, 0.075) && c8b.cueIn === true, { aimHit: c8.aimHit, at: c8.pocketMarkAt, cueIn: c8b.cueIn });
  // C9 洞口過去才有一顆球（碰得到的話也是進洞之後）：只提醒進洞，不畫白框、黃點、藍點
  const c9 = await aimAt({ aim: 1.4464, power: 0.4, spin: 0 }, [{ id: 0, x: -0.30, z: -0.85, on: true }, { id: 1, x: 0.4217, z: -0.8727, on: true }]);
  L.check('C9 a ball just past the pocket mouth: pocket first → warned, no ghost / yellow / blue dots',
    c9.aimHit.pocket && c9.aimHit.ball === null && c9.pocketWarn && c9.pocketMark && c9.targetDots === 0 && c9.afterDots === 0 && !c9.target && !c9.after, { aimHit: c9.aimHit, t: c9.targetDots, a: c9.afterDots });
  await page.evaluate(() => brickTown.miniEnd());

  // 唱到煙火：一次走 1.2 秒（煙火 1.6 秒，一定停在煙火裡）
  const toCheer = async (song, seed) => {
    await page.evaluate(([song, seed]) => { brickTown.miniStart('ktv', 0, { song, seed }); brickTown.miniFreeze(true); }, [song, seed]);
    let r = await info();
    for (let k = 0; k < 200 && r && r.phase === 'play'; k++) r = await sim(1.2);
    return r;
  };
  const cardOpen = () => page.evaluate(() => !!document.querySelector('[data-testid=sheet][data-kind=mini-end]'));
  const cheerCls = () => page.evaluate(() => document.documentElement.classList.contains('mini-cheer'));
  const miniMeshes = () => page.evaluate(() => brickTown.meshKinds().kinds.mini || 0);

  // K1 KTV 唱完：先煙火（cheer），結算卡還沒出來；提示換成「直接看結果」；上面的面板變淡；0.4 秒時看得到火花
  await page.evaluate(() => { brickTown.previewInside({ cat: 'friends', kind: 'ktv', size: 1, name: '好友歡唱' }); brickTown.goInside('screen0'); });
  let r = await toCheer(0, 4);
  const k1card = await cardOpen(), k1tgt = await page.evaluate(() => brickTown.target());
  const r1 = await sim(0.5 - r.cheerT);
  await page.waitForTimeout(400);
  await page.screenshot({ path: SHOT('k_cheer') });
  const l1k = await line(), k1cls = await cheerCls(), k1op = await page.evaluate(() => +getComputedStyle(document.getElementById('mini-hud')).opacity), k1mesh = await miniMeshes();
  texts.push(l1k, k1tgt ? k1tgt.prompt : '');
  L.check('K1 song ends → fireworks first (cheer): no end card yet, the prompt says 直接看結果, the top panel fades, sparks visible at 0.5 s, line 唱完了',
    r.phase === 'cheer' && r.sparks === 36 && !k1card && k1tgt && k1tgt.id === 'mini-skip' && k1tgt.prompt.includes('直接看結果') && r1.phase === 'cheer' && r1.sparksShown >= 12 && l1k === '唱完了' && k1cls && k1op < 0.3,
    { phase: r.phase, sparks: r.sparks, shown: r1.sparksShown, k1card, k1tgt, l1k, k1cls, k1op });

  // K2 1.6 秒之後火花收掉、面板變回來、出結算卡（唱完了！）
  const r2 = await sim(1.3);
  await page.waitForSelector('[data-testid=sheet][data-kind=mini-end]', { timeout: 5000 }).catch(() => {});
  const k2card = await page.evaluate(() => { const t = document.querySelector('.sh-title'); return t ? t.textContent : null; });
  L.check('K2 after 1.6 s the end card opens (唱完了！), the sparks are gone and the panel is back', r2.phase === 'done' && r2.sparksShown === 0 && k2card === '唱完了！' && !(await cheerCls()),
    { phase: r2.phase, shown: r2.sparksShown, k2card });
  await page.evaluate(() => { brickTown.miniEnd(); });
  await page.keyboard.press('Escape');

  // K3 煙火放到一半按〔不玩了〕：火花（36 顆）都拿掉、面板變回來、不會再跳結算卡
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]')).catch(() => {});
  r = await toCheer(0, 4);
  const k3during = await miniMeshes();
  await page.evaluate(() => brickTown.miniEnd());
  await page.waitForTimeout(300);
  const k3 = await page.evaluate(() => ({ mini: brickTown.mini(), card: !!document.querySelector('[data-testid=sheet][data-kind=mini-end]'), meshes: brickTown.meshKinds().kinds.mini || 0, cls: document.documentElement.classList.contains('mini-cheer') }));
  L.check('K3 quitting during the fireworks: every spark mesh removed, panel back, no end card pops up later',
    r.phase === 'cheer' && k3during >= 36 && k3.mini === null && !k3.card && k3.meshes === 0 && !k3.cls, { phase: r.phase, k3during, k1mesh, k3 });

  // K6 放煙火的時候點一下畫面：直接出結算卡；連點兩下的第二下（落在結算卡旁邊）不會把結算卡關掉；過了 0.4 秒點旁邊才關
  r = await toCheer(1, 7);
  const vp = page.viewportSize();
  await page.mouse.dblclick(8, vp.height * 0.45);
  const k6a = { mini: await info(), card: await cardOpen(), cls: await cheerCls() };
  const k6b = { card: k6a.card, mini: k6a.mini };
  await page.waitForTimeout(450);
  await page.mouse.click(8, vp.height * 0.45);
  await page.waitForTimeout(150);
  const k6c = { card: await cardOpen(), mini: await info() };
  L.check('K6 a tap during the fireworks shows the result right away; the second tap of a double tap (beside the card) does not close it; a tap beside it after 0.4 s does',
    r.phase === 'cheer' && !!k6a.mini && k6a.mini.phase === 'done' && k6a.mini.sparksShown === 0 && k6a.card && !k6a.cls && k6b.card && !!k6b.mini && k6b.mini.phase === 'done' && !k6c.card && k6c.mini === null,
    { r: r.phase, k6a: [k6a.mini && k6a.mini.phase, k6a.mini && k6a.mini.sparksShown, k6a.card, k6a.cls], k6b: k6b.card, k6c: [k6c.card, k6c.mini] });
  // 空白鍵也一樣：直接看結果
  r = await toCheer(2, 9);
  await page.focus('#scene');
  await page.keyboard.press('Space');
  await page.waitForTimeout(100);
  const k6s = { mini: await info(), card: await cardOpen() };
  L.check('K6b Space during the fireworks also shows the result right away', r.phase === 'cheer' && k6s.mini && k6s.mini.phase === 'done' && k6s.card, { r: r.phase, k6s: [k6s.mini && k6s.mini.phase, k6s.card] });
  await page.evaluate(() => brickTown.miniEnd());
  await page.keyboard.press('Escape');

  // K7 放到一半系統改成減少動態效果（設定是「跟系統一樣」）：火花馬上收、直接出結算卡
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]')).catch(() => {});
  r = await toCheer(0, 11);
  await page.emulateMedia({ reducedMotion: 'reduce' });
  const r7 = await sim(0.05);
  await page.waitForSelector('[data-testid=sheet][data-kind=mini-end]', { timeout: 5000 }).catch(() => {});
  const k7 = { card: await cardOpen(), cls: await cheerCls() };
  L.check('K7 reduce motion switched on during the fireworks: sparks gone at once, the end card opens', r.phase === 'cheer' && r7.phase === 'done' && r7.sparksShown === 0 && k7.card && !k7.cls,
    { r: r.phase, r7: [r7.phase, r7.sparksShown], k7 });
  await page.evaluate(() => brickTown.miniEnd());
  await page.keyboard.press('Escape');
  await page.emulateMedia({ reducedMotion: 'no-preference' });

  // K8 三種大小的店、幾種亂數：火花最高也到不了天花板（3 m），也都在螢幕前面 0.52 m 之外（大店落地音箱的正面）
  const k8 = [];
  for (const size of [1, 2, 3]) {
    await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]')).catch(() => {});
    await page.evaluate(sz => { brickTown.previewInside({ cat: 'friends', kind: 'ktv', size: sz, name: '好友歡唱' }); brickTown.goInside('screen0'); }, size);
    for (const seed of [1, 4, 23, 99]) {
      const x = await toCheer(seed % 6, seed);
      k8.push({ size, seed, top: x.sparkTop, xmin: x.sparkX && x.sparkX[0], phase: x.phase });
      await page.evaluate(() => brickTown.miniEnd());
    }
  }
  L.check('K8 sizes 1-3, several seeds: no spark ever reaches the 3 m ceiling or the big shop\'s floor speakers (x > 0.52 m from the screen)',
    k8.length === 12 && k8.every(o => o.phase === 'cheer' && o.top < 3.0 && o.xmin > 0.52), k8.filter(o => !(o.phase === 'cheer' && o.top < 3.0 && o.xmin > 0.52)).slice(0, 3).concat([{ maxTop: Math.max(...k8.map(o => o.top)), minX: Math.min(...k8.map(o => o.xmin)) }]));

  // E1 [12/15] 保齡球、撞球、打擊練習的結算卡也一樣：剛跳出來馬上連點兩下（點在卡片旁邊）不會關掉；過 0.4 秒再點旁邊才關、小遊戲收掉
  const plays = {
    bowling: () => { for (let k = 0; k < 400; k++) { const x = brickTown.mini(); if (!x || x.phase === 'done') break; if (x.phase === 'aim') { brickTown.miniSet({ pos: 0, aim: 0, power: 1 }); brickTown.miniAction(); brickTown.miniAction(); } brickTown.miniSim(0.5); } },
    billiards: () => { const T = brickTown.mini().T; brickTown.miniSet({ potted: [1, 2, 3, 4, 5], balls: [1, 2, 3, 4, 5].map(id => ({ id, on: false })).concat([{ id: 0, x: T.HX - 0.45, z: 0, on: true }, { id: 6, x: T.HX - 0.15, z: 0, on: true }]), aim: Math.PI / 2, power: 0.45, spin: 0 }); brickTown.miniAction(); brickTown.miniAction(); for (let k = 0; k < 100; k++) { const x = brickTown.miniSim(0.5); if (!x || x.phase === 'done') break; } },
    batting: () => { for (let k = 0; k < 200; k++) { const x = brickTown.miniSim(0.5); if (!x || x.phase === 'done') break; } },
  };
  // 結算卡跳出來的時間、之後第一下 pointerdown 的時間：測試機很慢（電腦版的檔更慢），連點真的落在 0.3 秒內那一次才算數，太慢就重來（最多三次）
  const armProbe = () => page.evaluate(() => {
    window.__sheetT = null; window.__clickT = null;
    if (!window.__probeOn) {
      window.__probeOn = true;
      new MutationObserver(() => { if (window.__sheetT == null && document.querySelector('[data-testid=sheet][data-kind=mini-end]')) window.__sheetT = performance.now(); }).observe(document.body, { childList: true, subtree: true });
      addEventListener('pointerdown', () => { if (window.__sheetT != null && window.__clickT == null) window.__clickT = performance.now(); }, true);
    }
  });
  const probeDt = () => page.evaluate(() => window.__sheetT != null && window.__clickT != null ? Math.round(window.__clickT - window.__sheetT) : null);
  const e1 = [];
  for (const [kind, spot, name, game] of [['bowling', 'lane1', '好友保齡球館', 'bowling'], ['billiards', 'table0', '撞球館', 'billiards'], ['stadium', 'cage0', '好友棒球場', 'batting']]) {
    let res = null;
    for (let attempt = 1; attempt <= 3 && !(res && res.valid); attempt++) {
      await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]')).catch(() => {});
      await page.evaluate(([k, n]) => brickTown.previewInside({ cat: 'friends', kind: k, size: k === 'bowling' ? 2 : 1, name: n }), [kind, name]);
      await page.evaluate(sp => brickTown.goInside(sp), spot);
      await page.focus('#scene');
      await page.keyboard.press('Space');
      await page.waitForTimeout(200);
      const started = await page.evaluate(() => { const x = brickTown.mini(); if (x) brickTown.miniFreeze(true); return x ? x.kind : null; });
      await armProbe();
      await page.evaluate(plays[game]);
      await page.mouse.dblclick(8, vp.height * 0.45);
      const dt = await probeDt(), kept = await cardOpen(), still = await info();
      await page.waitForTimeout(450);
      await page.mouse.click(8, vp.height * 0.45);
      await page.waitForTimeout(150);
      res = { game, attempt, started, dt, valid: dt != null && dt < 300, kept, phase: still && still.phase, closed: !(await cardOpen()), mini: await info() };
    }
    e1.push(res);
  }
  L.check('E1 bowling, billiards and batting end cards: a double click right as the card opens (first click within 0.3 s) does not close it; a click beside it after 0.4 s does (and ends the game)',
    e1.every(x => x.started && x.valid && x.kept && x.phase === 'done' && x.closed && x.mini === null), e1.map(x => ({ game: x.game, attempt: x.attempt, dt: x.dt, kept: x.kept, phase: x.phase, closed: x.closed, mini: !!x.mini })));
  allErr.push(...errors.filter(PE));
  await ctx.close();

  // K9 手機橫拿：煙火的時候上面的面板變淡（煙火本來在面板後面）、提示寫「點右下按鈕直接看結果」；點一下直接看結果
  {
    const d = Object.assign({}, devices['iPhone 13']);
    d.viewport = { width: d.viewport.height, height: d.viewport.width };
    ({ ctx, page, errors } = await L.open(b, url, d));
    await L.closeIntro(page);
    await page.evaluate(() => { brickTown.previewInside({ cat: 'friends', kind: 'ktv', size: 1, name: '好友歡唱' }); brickTown.goInside('screen0'); });
    await page.waitForTimeout(200);
    r = await toCheer(0, 4);
    await sim(0.5 - r.cheerT);
    await page.waitForTimeout(400);
    await page.screenshot({ path: SHOT('k_cheer_phone_land') });
    const k9 = await page.evaluate(() => ({ op: Math.max(+getComputedStyle(document.getElementById('mini-hud')).opacity, +getComputedStyle(document.getElementById('mini-lane')).opacity), prompt: document.getElementById('prompt').textContent,
      act: (() => { const a = document.querySelector('[data-testid=action-btn]'); return a && !a.hidden ? a.textContent : null; })() }));
    texts.push(k9.prompt, k9.act || '');
    await page.locator('[data-testid=action-btn]').tap({ timeout: 5000 }).catch(() => {});
    await page.waitForTimeout(150);
    const k9b = { mini: await info(), card: await cardOpen() };
    L.check('K9 phone landscape: the top panel and the empty note lane fade during the fireworks, prompt 點右下按鈕直接看結果 / button 看結果; tapping it shows the result',
      k9.op < 0.3 && k9.prompt.includes('直接看結果') && k9.act === '看結果' && k9b.mini && k9b.mini.phase === 'done' && k9b.card, { k9, k9b: [k9b.mini && k9b.mini.phase, k9b.card] });
    allErr.push(...errors.filter(PE));
    await ctx.close();
  }

  // K4 減少動態效果：不放煙火，唱完直接出結算卡
  ({ ctx, page, errors } = await L.open(b, url, { viewport: { width: 1280, height: 800 }, reducedMotion: 'reduce' }));
  await L.closeIntro(page);
  await page.evaluate(() => { brickTown.previewInside({ cat: 'friends', kind: 'ktv', size: 1, name: '好友歡唱' }); brickTown.goInside('screen0'); });
  await page.evaluate(() => { brickTown.miniStart('ktv', 0, { song: 0, seed: 4 }); brickTown.miniFreeze(true); });
  r = await page.evaluate(() => brickTown.mini());
  let sawCheer = false;
  for (let k = 0; k < 200 && r && r.phase === 'play'; k++) { r = await page.evaluate(() => brickTown.miniSim(0.5)); if (r && r.phase === 'cheer') sawCheer = true; }
  await page.waitForSelector('[data-testid=sheet][data-kind=mini-end]', { timeout: 5000 }).catch(() => {});
  const k4 = await page.evaluate(() => ({ card: !!document.querySelector('[data-testid=sheet][data-kind=mini-end]'), rm: document.documentElement.classList.contains('reduce-motion'), cls: document.documentElement.classList.contains('mini-cheer') }));
  L.check('K4 reduce motion: no fireworks, the end card comes right away', r.phase === 'done' && !sawCheer && r.sparks === 0 && k4.card && k4.rm && !k4.cls, { phase: r.phase, sawCheer, sparks: r.sparks, k4 });
  allErr.push(...errors.filter(PE));
  await ctx.close();

  const bad = BANNED.filter(w => texts.join('\n').includes(w));
  L.check('K5 no page errors (every page above), no banned words', allErr.length === 0 && bad.length === 0, { allErr: allErr.slice(0, 3), bad });
  await b.close(); server.close();
  const res = L.summary();
  process.exit(res.fails ? 1 : 0);
})();
