// [12/10] 打擊練習高低球：每一球是高球、中間或低球（第一球一定是中間）；投球機亮燈時就看得到下一球的高低
// W／↑ 往上揮、S／↓ 往下揮（手機左下〔高〕〔中〕〔低〕）；每一球從中間開始。沒對準：差一格 → 全壘打變安打、安打變滾地球或界外球；差兩格 → 揮空
// node test/test_zone.js（MAC=1 跑電腦版的檔）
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
  const until = async (fn, step) => { let r = await info(); for (let k = 0; k < 400 && !fn(r); k++) r = await sim(step || 0.02); return r; };
  const texts = [];
  const hud = () => page.evaluate(() => {
    const z = id => { const e = document.querySelector('[data-testid=mini-zone-' + id + ']'); return e ? { on: e.classList.contains('on'), ball: e.classList.contains('ball'), pressed: e.getAttribute('aria-pressed') } : null; };
    return { high: z('high'), mid: z('mid'), low: z('low'), line: document.querySelector('[data-testid=mini-line]').textContent, msg: document.querySelector('[data-testid=mini-msg]').textContent, prompt: document.getElementById('prompt').textContent };
  });

  await page.evaluate(() => brickTown.previewInside({ cat: 'friends', kind: 'stadium', size: 1, name: '好友棒球場' }));
  await page.evaluate(() => brickTown.goInside('cage0'));
  await page.click('canvas');
  await page.keyboard.press('Space');
  await page.waitForTimeout(200);
  await page.evaluate(() => brickTown.miniFreeze(true));

  // Z1 第一球一定是中間；亮燈之後〔中〕旁邊有白球，上面那行不寫高低；提示寫 W／S 選高低
  let m = await until(x => x.phase === 'wait' && x.light);
  const h1 = await hud();
  texts.push(h1.line, h1.prompt);
  L.check('Z1 first pitch is 中間: ball marker on 〔中〕, line without 高球/低球, prompt mentions W／S 選高低', m.next === 0 && m.zone === 0 && h1.mid.on && h1.mid.ball && !h1.high.ball && !h1.low.ball && !/高球|低球/.test(h1.line) && h1.prompt.includes('W／S 選高低'), { m: [m.next, m.zone], h1 });

  // Z2 W／↑ 往上、S／↓ 往下（到頂就停）；按〔中〕回中間
  const zs = [];
  for (const k of ['KeyW', 'ArrowUp', 'KeyS', 'ArrowDown', 'KeyS']) { await page.keyboard.press(k); zs.push((await info()).zone); }
  const h2 = await hud();
  await page.click('[data-testid=mini-zone-mid]');
  const z2 = (await info()).zone, h2b = await hud();
  L.check('Z2 W/↑ up, S/↓ down (clamped); 〔中〕 resets; buttons show the choice', zs.join(',') === '1,1,0,-1,-1' && h2.low.on && h2.low.pressed === 'true' && !h2.mid.on && z2 === 0 && h2b.mid.on, { zs, h2, z2 });

  // 讓這一球（第 1 球）不揮過去，從第 2 球開始指定高低
  m = await until(x => x.phase === 'wait' && x.n === 1, 0.05);
  const pitchWith = async (next, zone, dt) => {
    await page.evaluate(([nx, zn]) => brickTown.miniSet({ next: nx, zone: zn }), [next, zone]);
    const r0 = await until(x => x.phase === 'pitch' && x.swingIn != null);
    await sim(Math.max(0, r0.swingIn + dt));
    await page.evaluate(() => brickTown.miniAction());
    const rt = await sim(0.4 * 0.28);   // 揮到正前方（打到球）那一刻
    const r1 = await sim(0.1);
    const out = { n: r0.n, zone: r0.ball.zone, swing: rt.swingZone, res: r1.res, msg: r1.msg, batTip: +rt.batTip.toFixed(3) };
    await until(x => (x.phase === 'wait' && x.n === r0.n + 1) || x.phase === 'done', 0.1);
    return out;
  };

  // Z3 指定高球：亮燈時〔高〕旁邊有白球、上面那行寫高球；到本壘板前面時球在 1.04 公尺以上
  await page.evaluate(() => brickTown.miniSet({ next: 1 }));
  m = await until(x => x.phase === 'wait' && x.light);
  const h3 = await hud();
  texts.push(h3.line);
  m = await until(x => x.phase === 'pitch' && x.swingIn != null);
  const atPlate = await sim(m.swingIn + 0.4 * 0.28);
  await page.screenshot({ path: SHOT('z3_high_pitch') });
  L.check('Z3 high pitch announced (〔高〕 marker, line 高球) and arrives high', h3.high.ball && !h3.mid.ball && h3.line.includes('高球') && m.ball.zone === 1 && atPlate.ball.y > 1.04 && atPlate.ball.y < 1.25, { h3, y: atPlate.ball && atPlate.ball.y });
  await until(x => x.phase === 'wait' && x.n === 2, 0.1);

  // Z4 高球：揮中間、時機剛好 → 安打（這球比較高）；揮高 → 全壘打
  const z4a = await pitchWith(1, 0, 0);
  const z4b = await pitchWith(1, 1, 0);
  texts.push(z4a.msg, z4b.msg);
  L.check('Z4 high ball: 中 swing with perfect timing → 安打（這球比較高）; 高 swing → 全壘打', z4a.res === 'hit' && z4a.msg === '安打！（這球比較高）' && z4b.res === 'homer' && z4b.msg === '全壘打！', { z4a, z4b });

  // Z5 一點點早（安打的時機）、揮中間：低球 → 滾地球、高球 → 界外球
  const z5a = await pitchWith(-1, 0, -0.05);
  const z5b = await pitchWith(1, 0, -0.05);
  texts.push(z5a.msg, z5b.msg);
  L.check('Z5 hit timing with 中 swing: low ball → 滾地球（這球比較低）, high ball → 界外球（這球比較高）', z5a.res === 'grounder' && z5a.msg === '滾地球（這球比較低）' && z5b.res === 'foul' && z5b.msg === '界外球（這球比較高）', { z5a, z5b });

  // Z6 差兩格（低球揮高）→ 揮空；低球揮低 → 全壘打
  const z6a = await pitchWith(-1, 1, 0);
  const z6b = await pitchWith(-1, -1, 0);
  texts.push(z6a.msg, z6b.msg);
  L.check('Z6 low ball: 高 swing → 揮空（這球比較低）; 低 swing → 全壘打', z6a.res === 'miss' && z6a.msg === '揮空，下一球（這球比較低）' && z6b.res === 'homer', { z6a, z6b });

  // Z7 下一球回到中間；揮棒中按 W 不會換，揮完才換得了
  m = await info();
  const z7 = { reset: m.zone };
  await page.evaluate(() => brickTown.miniAction());   // 等球的時候空揮
  await sim(0.05);
  await page.keyboard.press('KeyW');
  z7.mid = (await info()).zone;
  await sim(0.75);
  await page.keyboard.press('KeyW');
  z7.after = (await info()).zone;
  L.check('Z7 each pitch starts at 中; W ignored mid-swing, works after', z7.reset === 0 && z7.mid === 0 && z7.after === 1, z7);

  // Z7b 高低沒有改到結果就不提醒：高球揮中間、時機本來就是滾地球 → 只寫滾地球；晚揮揮空 → 只寫揮空（第 9、10 球）
  const z7c = await pitchWith(1, 0, -0.08);
  const z7d = await pitchWith(1, 0, 0.15);
  texts.push(z7c.msg, z7d.msg);
  L.check('Z7b no height hint when the height did not change the result (timing grounder, late miss)', z7c.res === 'grounder' && z7c.msg === '滾地球' && z7d.res === 'miss' && z7d.msg === '揮空，下一球', { z7c, z7d });

  // Z8 球棒揮到正前方（打到球那一刻）：高 > 中 > 低（棒子前段的高度，對得到那種球）
  const tips = { 1: z4b.batTip, 0: z4a.batTip, '-1': z6b.batTip };
  L.check('Z8 bat at the front: 高 ≈ high balls, 低 ≈ low balls, 中 in between', z4b.swing === 1 && z4a.swing === 0 && z6b.swing === -1 && tips[1] > 1.04 && tips[1] < 1.25 && tips[-1] > 0.5 && tips[-1] < 0.72 && tips[0] > tips[-1] + 0.15 && tips[1] > tips[0] + 0.1, tips);

  // Z9 一輪 10 球的高低：第一球中間；3 種都會出現（固定亂數，3 輪）
  await page.evaluate(() => { const c = document.querySelector('[data-testid=mini-back]'); if (c) c.click(); });
  await page.waitForTimeout(100);
  await page.keyboard.press('Escape');
  await page.waitForTimeout(100);
  const rounds = [];
  for (const seed of [11, 22, 33]) {
    await page.evaluate(s => { brickTown.goInside('cage0'); return brickTown.miniStart('batting', 0, { seed: s }); }, seed);
    await page.evaluate(() => brickTown.miniFreeze(true));
    rounds.push(await page.evaluate(() => {
      const zones = [];
      for (let k = 0; k < 400; k++) { const r = brickTown.miniSim(0.25); if (r.ball && zones[r.n] == null) zones[r.n] = r.ball.zone; if (r.phase === 'done') break; }
      return zones;
    }));
    await page.evaluate(() => { const c = document.querySelector('[data-testid=mini-back]'); if (c) c.click(); });
    await page.waitForTimeout(100);
  }
  const all = rounds.flat(), cnt = z => all.filter(x => x === z).length;
  L.check('Z9 rounds: 10 pitches each, first always 中間, all three heights show up', rounds.every(r => r.length === 10 && r[0] === 0) && cnt(1) >= 3 && cnt(-1) >= 3 && cnt(0) >= 8, { rounds, hi: cnt(1), lo: cnt(-1), mid: cnt(0) });
  const pe = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  const bad = BANNED.filter(w => texts.join('\n').includes(w));
  L.check('Z10 no page errors, no banned words (desktop)', pe.length === 0 && bad.length === 0, { pe, bad, texts });
  await ctx.close();

  // Z11 手機直拿、橫拿：左下直的一排〔高〕〔中〕〔低〕；點〔高〕會選高；跟右下按鈕、提示字、上面的面板都不重疊
  const { devices } = require('playwright');
  const lay = [];
  for (const dev of ['iPhone 13', 'iPhone 13 landscape']) {
    ({ ctx, page, errors } = await L.open(b, url, Object.assign({}, devices[dev])));
    await L.closeIntro(page);
    await page.evaluate(() => { brickTown.previewInside({ cat: 'friends', kind: 'stadium', size: 1, name: '好友棒球場' }); brickTown.goInside('cage0'); });
    await page.waitForTimeout(300);
    await page.locator('#action-btn').tap();
    await page.waitForTimeout(300);
    await page.locator('[data-testid=mini-zone-high]').tap();
    await page.waitForTimeout(150);
    const ph = await page.evaluate(() => {
      const r = e => { const x = document.querySelector(e); if (!x || x.hidden) return null; const b = x.getBoundingClientRect(); return b.width ? { l: b.left, t: b.top, r: b.right, b: b.bottom } : null; };
      return { zone: brickTown.mini().zone, prompt: document.getElementById('prompt').textContent, moves: r('#mini-moves'), hi: r('[data-testid=mini-zone-high]'), mid: r('[data-testid=mini-zone-mid]'), lo: r('[data-testid=mini-zone-low]'),
        act: r('#action-btn'), pw: r('#prompt-wrap'), hud: r('#mini-hud'), vw: innerWidth, vh: innerHeight };
    });
    await page.screenshot({ path: SHOT('z11_' + (dev.includes('landscape') ? 'land' : 'port')) });
    const apart = (a, c) => !a || !c || a.r <= c.l || c.r <= a.l || a.b <= c.t || c.b <= a.t;
    const inView = q => q && q.l >= 0 && q.t >= 0 && q.r <= ph.vw && q.b <= ph.vh;
    const pe11 = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
    lay.push({ dev, ok: ph.zone === 1 && ph.prompt.includes('左下選高低') && ph.hi.t < ph.mid.t && ph.mid.t < ph.lo.t && inView(ph.moves) && inView(ph.pw) && apart(ph.moves, ph.act) && apart(ph.moves, ph.pw) && apart(ph.moves, ph.hud) && apart(ph.pw, ph.hud) && apart(ph.pw, ph.act) && pe11.length === 0, ph, pe11 });
    await ctx.close();
  }
  L.check('Z11 phone (portrait, landscape): 〔高〕〔中〕〔低〕 stacked bottom-left, tap 〔高〕 → 高; buttons, prompt, panel and action button all apart', lay.every(x => x.ok), lay);
  await b.close(); server.close();
  const r = L.summary();
  process.exit(r.fails ? 1 : 0);
})();
