// [第 10 版段 3] 店裡的小遊戲：保齡球（一局 5 格）、打擊練習（一輪 10 球）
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
  const st0 = await page.evaluate(() => { const s = brickTown.getState(); return JSON.stringify([s.inv, s.carry, s.spent, s.ledger, s.shops, s.land]); });
  const texts = [];
  const grabText = async () => texts.push(await page.evaluate(() => (document.getElementById('mini-hud') || {}).textContent || '') + ' ' + await page.evaluate(() => document.getElementById('prompt').textContent));

  // G1 保齡球館（2 格大）：球道前面按空白鍵開始；那條球道原本的球瓶換成會動的
  await page.evaluate(() => brickTown.previewInside({ cat: 'friends', kind: 'bowling', size: 2, name: '好友保齡球館' }));
  const in1 = await page.evaluate(() => brickTown.inside());
  await page.evaluate(() => brickTown.goInside('lane1'));
  const t1 = await page.evaluate(() => brickTown.target());
  await page.click('canvas');
  await page.keyboard.press('Space');
  await page.waitForTimeout(250);
  let m = await info();
  const v1 = await page.evaluate(() => ({ kinds: brickTown.meshKinds().kinds.mini || 0, hud: !!document.querySelector('[data-testid=mini-hud]'), prompt: document.getElementById('prompt').textContent, p: brickTown.getPlayer() }));
  L.check('G1 lanes 4, target 打保齡球, Space starts bowling lane 1', in1.lanes === 4 && t1 && t1.kind === 'game' && t1.prompt.includes('打保齡球') && m && m.kind === 'bowling' && m.lane === 1 && m.phase === 'aim' && m.up === 10, { lanes: in1.lanes, t1, m: m && m.phase });
  L.check('G1 HUD + 10 pins + ball + arrow meshes, prompt 定方向, player mini', v1.hud && v1.kinds >= 12 && v1.prompt.includes('定方向') && v1.p.mini === 'bowling', v1);
  await page.waitForTimeout(600);
  await page.screenshot({ path: SHOT('b1_aim') });
  await grabText();

  const sim = s => page.evaluate(x => brickTown.miniSim(x), s);
  const until = async (fn, step) => { let r = await info(); for (let k = 0; k < 160 && !fn(r); k++) r = await sim(step || 0.05); return r; };
  // G2 固定方向、力道：打進 1-3 之間 → 全倒
  await page.evaluate(() => { brickTown.miniFreeze(true); brickTown.miniSet({ pos: 0.06, aim: 0, power: 0.5 }); });
  await page.keyboard.press('Space');
  m = await info();
  const ph2 = m.phase;
  const meter = await page.evaluate(() => !document.querySelector('[data-testid=mini-meter]').hidden);
  await page.keyboard.press('Space');
  await sim(0.9);
  await page.screenshot({ path: SHOT('b2_roll') });
  m = await until(x => x.phase === 'result');
  const hud2 = await page.evaluate(() => ({ f1: document.querySelector('[data-testid=mini-frame-1]').textContent, msg: document.querySelector('[data-testid=mini-msg]').textContent, line: document.querySelector('[data-testid=mini-line]').textContent }));
  L.check('G2 aim → power (meter) → throw → 全倒！ frame 1 = X', ph2 === 'power' && meter && JSON.stringify(m.frames) === '[[10]]' && m.msg === '全倒！' && hud2.f1.startsWith('X') && hud2.msg === '全倒！' && hud2.line === '第 1 格・第 1 球', { ph2, meter, m: [m.phase, m.frames, m.msg], hud2 });
  await sim(0.3);
  await page.screenshot({ path: SHOT('b3_strike') });
  await grabText();

  // G3 下一格：站最右、往右偏 → 滑進溝裡（0 支）
  m = await until(x => x.phase === 'aim');
  const fr3 = m.frame;
  await page.evaluate(() => { brickTown.miniSet({ pos: 0.38, aim: 0.1, power: 1 }); brickTown.miniAction(); brickTown.miniAction(); });
  m = await until(x => x.phase === 'result');
  L.check('G3 next frame starts at aim; gutter ball → 0 and 這球滑進溝裡了', fr3 === 2 && JSON.stringify(m.frames[1]) === '[0]' && m.msg === '這球滑進溝裡了' && m.up === 10, { fr3, f: m.frames, msg: m.msg, up: m.up });

  // G4 第二球：正中間 → 這一格打完，第 1 格分數出來（全倒＝10＋後兩球）
  m = await until(x => x.phase === 'aim');
  await page.evaluate(() => { brickTown.miniSet({ pos: 0, aim: 0, power: 0.5 }); brickTown.miniAction(); brickTown.miniAction(); });
  m = await until(x => x.phase === 'result');
  const f2 = m.frames[1];
  L.check('G4 frame 2 done, frame 1 = 10 + next two balls', f2.length === 2 && m.cum[0] === 10 + f2[0] + f2[1] && m.cum[1] === m.cum[0] + f2[0] + f2[1], { frames: m.frames, cum: m.cum });

  // G5 打完一整局 → 結算卡（沒有比較、不會換磚頭）；再一局；Esc 回到店裡
  for (let k = 0; k < 20; k++) {
    m = await until(x => x.phase === 'aim' || x.phase === 'done', 0.1);
    if (m.phase === 'done') break;
    await page.evaluate(() => { brickTown.miniSet({ pos: 0.06, aim: 0, power: 0.6 }); brickTown.miniAction(); brickTown.miniAction(); });
    await sim(0.5);
  }
  m = await info();
  await page.waitForSelector('[data-testid=sheet][data-kind=mini-end]');
  const card = await page.evaluate(() => ({ title: document.querySelector('.sh-title').textContent, big: document.querySelector('[data-testid=mini-end-big]').textContent, body: document.querySelector('[data-testid=sheet]').textContent }));
  L.check('G5 game over after 5 frames → card shows total', m.phase === 'done' && m.frames.length === 5 && card.title === '這局打完了' && card.big === '5 格共 ' + m.total + ' 分' && m.total === m.cum[4] && card.body.includes('不會換磚頭'), { m: [m.phase, m.frames, m.total], card });
  await page.screenshot({ path: SHOT('b4_card') });
  texts.push(card.body);
  await page.waitForTimeout(450);   // [12/15] 結算卡剛跳出來 0.4 秒內點不算（四種小遊戲都一樣）
  await page.click('[data-testid=mini-again]');
  await page.waitForTimeout(150);
  m = await info();
  L.check('G5 再一局 → fresh game, same lane', m && m.phase === 'aim' && m.frames.length === 0 && m.lane === 1 && m.up === 10 && !(await page.$('[data-testid=sheet]')), m && [m.phase, m.frames]);
  await page.keyboard.press('Escape');
  await page.waitForTimeout(200);
  const e5 = await page.evaluate(() => ({ mini: brickTown.mini(), hud: !!document.getElementById('mini-hud'), meter: !!document.getElementById('mini-meter'), kinds: brickTown.meshKinds().kinds.mini || 0, t: brickTown.target(), p: brickTown.getPlayer(), on: document.documentElement.classList.contains('mini-on') }));
  L.check('G5 Esc → back to walking at the lane, HUD/meshes gone, prompt 打保齡球 again', e5.mini === null && !e5.hud && !e5.meter && e5.kinds === 0 && !e5.on && e5.t && e5.t.kind === 'game' && e5.p.mini === null, e5);
  // 走路正常（按 W 會往前走）
  const pz0 = e5.p.z;
  await page.focus('#scene');
  await page.keyboard.down('KeyW'); await page.waitForTimeout(500); await page.keyboard.up('KeyW');
  const pz1 = await page.evaluate(() => brickTown.getPlayer().z);
  L.check('G5 walking works again after the game', pz1 < pz0 - 0.3, { pz0, pz1 });

  // G6 打擊練習（棒球場 1 號）：本壘板旁邊按空白鍵開始；亮燈 → 投球；時機剛好 → 全壘打（看板亮框）
  await page.evaluate(() => brickTown.previewInside({ cat: 'friends', kind: 'stadium', size: 1, name: '好友棒球場' }));
  const in6 = await page.evaluate(() => brickTown.inside());
  await page.evaluate(() => brickTown.goInside('cage0'));
  const t6 = await page.evaluate(() => brickTown.target());
  await page.keyboard.press('Space');
  m = await page.evaluate(() => { brickTown.miniFreeze(true); return brickTown.mini(); });
  L.check('G6 stadium: cage target 打擊練習, Space starts batting, sign 全壘打 on the wall', in6.cages === 1 && in6.signs.includes('全壘打') && t6 && t6.kind === 'game' && t6.prompt.includes('打擊練習') && m && m.kind === 'batting' && m.phase === 'wait', { cages: in6.cages, signs: in6.signs, t6, m: m && m.phase });
  m = await until(x => x.phase === 'wait' && x.t > 0.7);
  const light = m.light;
  await page.screenshot({ path: SHOT('h1_ready') });
  m = await until(x => x.phase === 'pitch' && x.swingIn != null);
  await sim(m.swingIn);
  await page.keyboard.press('Space');
  m = await sim(0.25);
  await page.screenshot({ path: SHOT('h2_swing') });
  let flashSeen = false;
  for (let k = 0; k < 14 && !flashSeen; k++) { m = await sim(0.05); flashSeen = m.flash; }
  await page.screenshot({ path: SHOT('h3_homer') });
  m = await until(x => x.phase === 'wait', 0.1);
  L.check('G6 light before the pitch, perfect timing → 全壘打, board flashes, counts 1/1', light && m.log[0] === 'homer' && m.homers === 1 && m.hits === 1 && flashSeen, { light, log: m.log, homers: m.homers, flashSeen });
  await grabText();

  // G7 投球前空揮不算；晚揮 → 揮空；不揮 → 這球沒有揮棒
  await page.evaluate(() => brickTown.miniAction());
  m = await until(x => x.phase === 'pitch' && x.swingIn != null);
  const prac = m.res;
  await sim(m.swingIn + 0.15);
  await page.evaluate(() => brickTown.miniAction());
  m = await sim(0.2);
  const late = { res: m.res, msg: m.msg };
  m = await until(x => x.phase === 'wait', 0.1);
  m = await until(x => x.phase === 'pitch');
  m = await until(x => x.phase === 'wait', 0.1);
  L.check('G7 practice swing before the pitch ignored; late → 揮空; no swing → 這球沒有揮棒', prac === null && late.res === 'miss' && late.msg.startsWith('揮空') && m.log[1] === 'miss' && m.log[2] === 'look', { prac, late, log: m.log });

  // G8 一點點早 → 安打（往左拉）；打完一輪 → 結算卡；回到店裡（[12/10] 先對準這一球的高低）
  m = await until(x => x.phase === 'pitch' && x.swingIn != null);
  await page.evaluate(z => brickTown.miniSet({ zone: z }), m.ball.zone);
  await sim(Math.max(0, m.swingIn - 0.05));
  await page.evaluate(() => brickTown.miniAction());
  m = await sim(0.3);
  const early = { res: m.res, vx: m.ball && m.ball.x - m.C.x };
  m = await until(x => x.phase === 'done', 0.5);
  await page.waitForSelector('[data-testid=sheet][data-kind=mini-end]');
  const card8 = await page.evaluate(() => ({ title: document.querySelector('.sh-title').textContent, big: document.querySelector('[data-testid=mini-end-big]').textContent, sub: document.querySelector('[data-testid=mini-end-sub]').textContent }));
  L.check('G8 slightly early → 安打 pulled left; 10 pitches → card 這輪打完了 with hits', early.res === 'hit' && early.vx < 0 && m.phase === 'done' && m.log.length === 10 && card8.title === '這輪打完了' && card8.big === '10 球打出 ' + m.hits + ' 支安打' && card8.sub.includes('全壘打 ' + m.homers), { early, log: m.log, card8 });
  texts.push(card8.title + card8.big + card8.sub);
  await page.waitForTimeout(450);   // [12/15] 結算卡剛跳出來 0.4 秒內點不算（四種小遊戲都一樣）
  await page.click('[data-testid=mini-back]');
  await page.waitForTimeout(150);
  const e8 = await page.evaluate(() => ({ mini: brickTown.mini(), inside: !!brickTown.inside(), hud: !!document.getElementById('mini-hud') }));
  L.check('G8 回到店裡 → walking inside the stadium again', e8.mini === null && e8.inside && !e8.hud, e8);

  // G9 玩到一半直接去別的地方（大地圖「直接到門口」）：小遊戲收乾淨、走出店外
  await page.evaluate(() => { brickTown.goInside('cage0'); });
  await page.keyboard.press('Space');
  await page.waitForTimeout(100);
  const g9 = await page.evaluate(() => { const a = !!brickTown.mini(); brickTown.goToDoor('conv'); return { a, mini: brickTown.mini(), inside: brickTown.inside(), hud: !!document.getElementById('mini-hud'), t: brickTown.target(), kinds: brickTown.meshKinds().kinds.mini || 0 }; });
  L.check('G9 leaving the shop mid-game cleans up', g9.a && g9.mini === null && g9.inside === null && !g9.hud && g9.kinds === 0 && g9.t && g9.t.id === 'conv', g9);

  // G10 存檔、磚頭、帳本、店都沒變（小遊戲不給磚頭、不記下來）
  const st1 = await page.evaluate(() => { const s = brickTown.getState(); return JSON.stringify([s.inv, s.carry, s.spent, s.ledger, s.shops, s.land]); });
  L.check('G10 games leave bricks / ledger / shops / land untouched', st0 === st1, null);
  const allText = texts.join('\n');
  const bad = BANNED.filter(w => allText.includes(w));
  L.check('G10 no banned words or amounts in game texts', bad.length === 0, bad);
  const pe = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  L.check('G11 no page errors (desktop)', pe.length === 0, pe);
  await ctx.close();

  // G15 撞球館（1 格大）：球台旁邊按空白鍵開始；7 顆球、不動的球和吊燈收起來；主角走到白球後面
  const tIdx = texts.length;
  ({ ctx, page, errors } = await L.open(b, url, { viewport: { width: 1280, height: 800 } }));
  await L.closeIntro(page);
  const pinfo = () => page.evaluate(() => brickTown.mini());
  const psim = s => page.evaluate(x => brickTown.miniSim(x), s);
  const puntil = async (fn, step) => { let r = await pinfo(); for (let k = 0; k < 200 && !fn(r); k++) r = await psim(step || 0.1); return r; };
  await page.evaluate(() => brickTown.previewInside({ cat: 'friends', kind: 'billiards', size: 1, name: '好友撞球館' }));
  const in15 = await page.evaluate(() => brickTown.inside());
  await page.evaluate(() => brickTown.goInside('table0'));
  const t15 = await page.evaluate(() => brickTown.target());
  await page.click('canvas');
  await page.keyboard.press('Space');
  m = await page.evaluate(() => { brickTown.miniFreeze(true); return brickTown.mini(); });
  L.check('G15 billiards: 2 tables, target 打撞球, Space starts, 7 balls on, aim line hits the apex ball', in15.tables === 2 && t15 && t15.kind === 'game' && t15.prompt.includes('打撞球') && m && m.kind === 'billiards' && m.phase === 'aim' && m.balls.length === 7 && m.balls.every(x => x.on) && m.aimHit.ball === 1, { tables: in15.tables, t15, m: m && [m.phase, m.aimHit] });
  // 開球：正中間、全力 → 球散開（第 1 桿）；之後回到定方向
  await page.evaluate(() => brickTown.miniSet({ aim: 0, power: 1 }));
  await page.keyboard.press('Space'); await page.keyboard.press('Space');
  m = await psim(0.6);
  await page.screenshot({ path: SHOT('q1_break') });
  m = await puntil(x => x.phase === 'aim');
  const spread = Math.max(...m.balls.filter(x => x.id > 0 && x.on).map(x => x.z)) - Math.min(...m.balls.filter(x => x.id > 0 && x.on).map(x => x.z));
  L.check('G15 break: 1 shot, balls spread out, back to aim', m.shots === 1 && spread > 0.2, { shots: m.shots, spread });
  // G16 擺球：只剩 1 號在右邊中袋前面，白球在它左邊 → 往右打 → 進了 → 6 顆都進了 → 結算卡
  await page.evaluate(T => brickTown.miniSet({ balls: [{ id: 0, x: T.HX - 0.45, z: 0, on: true }, { id: 1, x: T.HX - 0.12, z: 0, on: true }].concat([2, 3, 4, 5, 6].map(id => ({ id, on: false }))), potted: [2, 3, 4, 5, 6], aim: Math.PI / 2, power: 0.5 }), m.T);
  const p16 = await page.evaluate(() => brickTown.getPlayer());
  await page.evaluate(() => { brickTown.miniAction(); brickTown.miniAction(); });
  m = await puntil(x => x.phase === 'result' || x.phase === 'done', 0.05);
  const msg16 = m.msg;
  texts.push(await page.evaluate(() => document.getElementById('mini-hud').textContent + ' ' + document.getElementById('prompt').textContent));
  m = await puntil(x => x.phase === 'done');
  await page.waitForSelector('[data-testid=sheet][data-kind=mini-end]');
  const card16 = await page.evaluate(() => ({ title: document.querySelector('.sh-title').textContent, big: document.querySelector('[data-testid=mini-end-big]').textContent, sub: document.querySelector('[data-testid=mini-end-sub]').textContent }));
  L.check('G16 side-pocket shot → 進了 1 顆！ → 6 顆都進了 card with shot count', msg16 === '進了 1 顆！' && m.potted.length === 6 && card16.title === '這局打完了' && card16.big === '6 顆都進了' && card16.sub === '一共打了 ' + m.shots + ' 桿', { msg16, potted: m.potted, card16 });
  texts.push(card16.title + card16.big + card16.sub);
  await page.screenshot({ path: SHOT('q2_card') });
  // G17 再一局 → 白球直接打進角袋 → 放回來；左右鍵會轉方向；主角站在球台外面
  await page.waitForTimeout(450);   // [12/15] 結算卡剛跳出來 0.4 秒內點不算（四種小遊戲都一樣）
  await page.click('[data-testid=mini-again]');
  await page.waitForTimeout(100);
  await page.evaluate(() => brickTown.miniFreeze(true));
  m = await pinfo();
  await page.evaluate(T => brickTown.miniSet({ balls: [{ id: 0, x: T.HX - 0.2, z: T.HZ - 0.2 }], aim: 3 * Math.PI / 4, power: 0.4 }), m.T);
  await page.evaluate(() => { brickTown.miniAction(); brickTown.miniAction(); });
  m = await puntil(x => x.phase === 'result', 0.05);
  const cue17 = m.balls.find(x => x.id === 0);
  L.check('G17 cue ball into a corner → 白球掉進洞了，放回來 (back on the table)', m.msg.startsWith('白球掉進洞了') && cue17.on && Math.abs(cue17.z - m.T.HZ * 0.5) < 1e-6, { msg: m.msg, cue17 });
  m = await puntil(x => x.phase === 'aim');
  const a0 = m.aim;
  await page.evaluate(() => brickTown.miniSet({ aim: null }));
  await page.click('[data-testid=mini-right]');
  const a1 = (await pinfo()).aim;
  const pl = await page.evaluate(() => { const m = brickTown.mini(); for (let k = 0; k < 120; k++) brickTown.miniSim(0.02); return { p: brickTown.getPlayer(), T: brickTown.mini().T }; });
  const outside = Math.abs(pl.p.x - pl.T.x) > 0.575 + 0.3 || Math.abs(pl.p.z - pl.T.z) > 1.075 + 0.3;
  L.check('G17 右轉 button turns the aim; player stands outside the table', Math.abs(a1 - a0 - 0.045) < 1e-6 && outside, { a0, a1, p: pl.p });
  await page.keyboard.press('Escape');
  await page.waitForTimeout(150);
  const e17 = await page.evaluate(() => ({ mini: brickTown.mini(), hud: !!document.getElementById('mini-hud'), kinds: brickTown.meshKinds().kinds.mini || 0 }));
  const pe17 = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  L.check('G17 Esc cleans up; no page errors', e17.mini === null && !e17.hud && e17.kinds === 0 && pe17.length === 0, { e17, pe17 });
  const bad17 = BANNED.filter(w => texts.slice(tIdx).join('\n').includes(w));
  L.check('G17 no banned words in billiards texts', bad17.length === 0, bad17);
  await ctx.close();

  // G18 KTV（1 格大）：大螢幕前按空白鍵開始；歌名、音符軌道
  ({ ctx, page, errors } = await L.open(b, url, { viewport: { width: 1280, height: 800 } }));
  await L.closeIntro(page);
  const kinfo = () => page.evaluate(() => brickTown.mini());
  const ksim = s => page.evaluate(x => brickTown.miniSim(x), s);
  const tIdx2 = texts.length;
  await page.evaluate(() => brickTown.previewInside({ cat: 'friends', kind: 'ktv', size: 1, name: '好友歡唱' }));
  const in18 = await page.evaluate(() => brickTown.inside());
  await page.evaluate(() => brickTown.goInside('screen0'));
  const t18 = await page.evaluate(() => brickTown.target());
  await page.click('canvas');
  await page.keyboard.press('Space');
  // [12/11] 先選歌：游標在第一首，Enter 開始
  await page.waitForSelector('[data-testid=sheet][data-kind=ktv-pick]');
  await page.keyboard.press('Enter');
  await page.waitForFunction(() => brickTown.mini() && brickTown.mini().kind === 'ktv');
  m = await page.evaluate(() => { brickTown.miniFreeze(true); return brickTown.mini(); });
  const v18 = await page.evaluate(() => ({ title: document.querySelector('#mini-hud .mh-title').textContent, lane: !!document.querySelector('[data-testid=mini-lane]'), signs: brickTown.meshKinds().kinds.sign || 0 }));
  L.check('G18 KTV: screen target 唱歌, Space starts a song, title + note lane shown', in18.screens === 1 && t18 && t18.kind === 'game' && t18.prompt.includes('唱歌') && m && m.kind === 'ktv' && m.phase === 'play' && m.t < 0 && m.notes > 40 && v18.title === '唱歌・' + m.song && v18.lane, { screens: in18.screens, t18, m: m && [m.phase, m.song, m.notes], v18 });
  // G19 三個音按在正中間 → 剛好；一個早 0.12 秒 → 不錯；附近沒音符時按 → 不算
  for (let k = 0; k < 3; k++) { m = await kinfo(); await ksim(m.nextIn); await page.evaluate(() => brickTown.miniAction()); }
  m = await kinfo();
  await ksim(m.nextIn - 0.12); await page.evaluate(() => brickTown.miniAction());
  m = await kinfo();
  const before = [m.perfect, m.good];
  if (m.nextIn > 0.4) { await ksim(m.nextIn / 2 > 0.2 ? 0.2 : 0); }
  m = await kinfo();
  const gap = m.nextIn;
  await page.evaluate(() => brickTown.miniAction());
  const after = await kinfo();
  await page.screenshot({ path: SHOT('k1_sing') });
  texts.push(await page.evaluate(() => document.getElementById('mini-hud').textContent + ' ' + document.getElementById('prompt').textContent));
  L.check('G19 3 × 剛好, 1 × 不錯; a tap with no note nearby changes nothing', before[0] === 3 && before[1] === 1 && (gap <= 0.16 || (after.perfect === 3 && after.good === 1)), { before, gap, after: [after.perfect, after.good] });
  // 唱到最後 → 結算卡（剛好、不錯幾個；這首歌名）
  for (let k = 0; k < 60; k++) { m = await kinfo(); if (m.phase === 'done') break; await ksim(1); }
  await page.waitForSelector('[data-testid=sheet][data-kind=mini-end]');
  const card19 = await page.evaluate(() => ({ title: document.querySelector('.sh-title').textContent, big: document.querySelector('[data-testid=mini-end-big]').textContent, sub: document.querySelector('[data-testid=mini-end-sub]').textContent, again: document.querySelector('[data-testid=mini-again]').textContent }));
  L.check('G19 song ends → card 唱完了！ with counts and song name; button 再唱一首', m.phase === 'done' && card19.title === '唱完了！' && card19.big === '剛好 ' + m.perfect + ' 個・不錯 ' + m.good + ' 個' && card19.sub.includes(m.song) && card19.again === '再唱一首' && m.played === m.notes, { phase: m.phase, card19, played: m.played, notes: m.notes });
  texts.push(card19.title + card19.big + card19.sub);
  // G20 再唱一首 → 回到選歌（游標在下一首）→ Enter 唱下一首；Esc 收乾淨
  const s0 = m.songK;
  await page.waitForTimeout(450);   // [12/14] 唱歌的結算卡剛跳出來 0.4 秒內點不算
  await page.click('[data-testid=mini-again]');
  await page.waitForSelector('[data-testid=sheet][data-kind=ktv-pick]');
  await page.keyboard.press('Enter');
  await page.waitForFunction(() => brickTown.mini() && brickTown.mini().kind === 'ktv');
  m = await kinfo();
  L.check('G20 再唱一首 → song list → Enter sings the next song', m && m.kind === 'ktv' && m.songK === (s0 + 1) % 6 && m.perfect === 0 && m.phase === 'play', m && [m.songK, s0, m.song]);
  await page.keyboard.press('Escape');
  await page.waitForTimeout(150);
  const e20 = await page.evaluate(() => ({ mini: brickTown.mini(), lane: !!document.getElementById('mini-lane'), kinds: brickTown.meshKinds().kinds.mini || 0, rz: brickTown.getPlayer() }));
  const pe20 = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  const bad20 = BANNED.filter(w => texts.slice(tIdx2).join('\n').includes(w));
  L.check('G20 Esc cleans up (lane, meshes); no page errors; no banned words', e20.mini === null && !e20.lane && e20.kinds === 0 && pe20.length === 0 && bad20.length === 0, { e20, pe20, bad20 });
  await ctx.close();

  // G14 試玩捷徑（設定 → 保齡球館）：直接站在第一條球道前面；從出口走出來回到原本的地方
  ({ ctx, page, errors } = await L.open(b, url, { viewport: { width: 1280, height: 800 } }));
  await L.closeIntro(page);
  const home14 = await page.evaluate(() => brickTown.getPlayer());
  await page.click('[data-testid=btn-settings]');
  await page.click('[data-testid=try-bowling]');
  await page.waitForTimeout(250);
  const g14 = await page.evaluate(() => ({ i: brickTown.inside(), t: brickTown.target() }));
  await page.evaluate(() => brickTown.goInside('exit'));
  await page.keyboard.press('Space');
  await page.waitForTimeout(250);
  const back14 = await page.evaluate(() => ({ i: brickTown.inside(), p: brickTown.getPlayer() }));
  await page.click('[data-testid=btn-settings]');
  await page.click('[data-testid=try-stadium]');
  await page.waitForTimeout(250);
  const s14 = await page.evaluate(() => ({ i: brickTown.inside(), t: brickTown.target() }));
  const more14 = [];
  for (const [k, game] of [['billiards', 'billiards'], ['ktv', 'ktv']]) {
    await page.click('[data-testid=btn-settings]');
    await page.click('[data-testid=try-' + k + ']');
    await page.waitForTimeout(250);
    const r = await page.evaluate(() => ({ i: brickTown.inside(), t: brickTown.target() }));
    more14.push(r.i && r.i.kind === k && r.t && r.t.kind === 'game' && r.t.id.includes(game === 'billiards' ? '#table' : '#screen'));
  }
  L.check('G14 shortcut also opens the billiards hall (at a table) and KTV (at the screen)', more14.every(Boolean), more14);
  L.check('G14 settings shortcut → sample bowling alley at lane 0 / stadium at the plate; exit returns home', g14.i && g14.i.kind === 'bowling' && g14.i.preview && g14.t && g14.t.kind === 'game' && back14.i === null && Math.abs(back14.p.x - home14.x) < 0.01 && Math.abs(back14.p.z - home14.z) < 0.01 && s14.i && s14.i.kind === 'stadium' && s14.t && s14.t.kind === 'game' && s14.t.prompt.includes('打擊練習'), { g14, back14: back14.p, home14, s14 });
  await ctx.close();

  // G12 減少動態效果：鏡頭不跟著球跑
  ({ ctx, page, errors } = await L.open(b, url, { viewport: { width: 1280, height: 800 }, reducedMotion: 'reduce' }));
  await L.closeIntro(page);
  await page.evaluate(() => { brickTown.previewInside({ cat: 'friends', kind: 'bowling', size: 1, name: '保齡球館' }); brickTown.goInside('lane0'); });
  await page.click('canvas');
  await page.keyboard.press('Space');
  await page.waitForTimeout(100);
  const cams = await page.evaluate(() => { brickTown.miniFreeze(true); brickTown.miniSet({ pos: 0, aim: 0, power: 0.5 }); brickTown.miniAction(); brickTown.miniAction(); const a = brickTown.mini().cam; brickTown.miniSim(1.2); return { a, c: brickTown.mini().cam, ph: brickTown.mini().phase }; });
  await page.waitForTimeout(300);
  const c2 = await page.evaluate(() => brickTown.mini().cam);
  const same = ['x', 'y', 'z'].every(k => Math.abs(cams.a[k] - cams.c[k]) < 1e-6 && Math.abs(cams.a[k] - c2[k]) < 1e-6);
  L.check('G12 reduce motion: camera stays put while the ball rolls', same && (cams.ph === 'roll' || cams.ph === 'settle'), cams);
  await ctx.close();

  // G13 手機直拿：球道前面的按鈕寫「打球」→ 點了開始；面板不蓋到小地圖；按鈕寫「定方向」→「出手」；搖桿藏起來
  const { devices } = require('playwright');
  ({ ctx, page, errors } = await L.open(b, url, Object.assign({}, devices['iPhone 13'])));
  await L.closeIntro(page);
  await page.evaluate(() => { brickTown.previewInside({ cat: 'friends', kind: 'bowling', size: 2, name: '好友保齡球館' }); brickTown.goInside('lane1'); });
  await page.waitForTimeout(300);
  const b13 = await page.textContent('#action-btn');
  await page.locator('#action-btn').tap();
  await page.waitForTimeout(300);
  const ph13 = await page.evaluate(() => { const m = brickTown.mini(); return m && m.phase; });
  const lay = await page.evaluate(() => {
    const r = e => { const x = document.querySelector(e); if (!x || x.hidden) return null; const b = x.getBoundingClientRect(); return b.width ? { l: b.left, t: b.top, r: b.right, b: b.bottom } : null; };
    return { hud: r('#mini-hud'), map: r('#minimap'), joy: r('#joystick'), btn: document.getElementById('action-btn').textContent, prompt: r('#prompt-wrap') };
  });
  const noOverlap = (a, c) => !a || !c || a.r <= c.l || c.r <= a.l || a.b <= c.t || c.b <= a.t;
  await page.screenshot({ path: SHOT('p1_phone_aim') });
  await page.locator('#action-btn').tap();
  await page.waitForTimeout(150);
  const b13b = await page.textContent('#action-btn');
  await page.screenshot({ path: SHOT('p2_phone_power') });
  const pe13 = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  L.check('G13 phone: 打球 → bowling; HUD clear of the minimap; 定方向 → 出手; joystick hidden', b13.trim() === '打球' && ph13 === 'aim' && lay.hud && noOverlap(lay.hud, lay.map) && lay.joy === null && lay.btn.trim() === '定方向' && b13b.trim() === '出手' && pe13.length === 0, { b13, ph13, lay, b13b, pe13 });
  await ctx.close(); await b.close(); server.close();
  const r = L.summary();
  process.exit(r.fails ? 1 : 0);
})();
