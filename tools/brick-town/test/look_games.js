// 看小遊戲畫面用（不是測試）：保齡球、打擊練習的幾個時刻，桌機＋手機
const L = require('../test_lib.js');
const path = require('path');
const OUT = path.join(L.DIR, 'shots', 'look');
require('fs').mkdirSync(OUT, { recursive: true });
const only = process.argv[2] || 'all';
(async () => {
  const { server, url } = await L.startServer();
  const b = await L.launch();
  const { devices } = require('playwright');
  const setups = [['d', { viewport: { width: 1280, height: 800 } }], ['p', Object.assign({}, devices['iPhone 13'])]];
  for (const [tag, opts] of setups) {
    const { ctx, page } = await L.open(b, url, opts);
    await L.closeIntro(page);
    const sim = s => page.evaluate(x => brickTown.miniSim(x), s);
    const until = async (fn, step) => { let r = await page.evaluate(() => brickTown.mini()); for (let k = 0; k < 160 && !fn(r); k++) r = await sim(step || 0.05); return r; };
    const shot = async n => { await page.waitForTimeout(250); await page.screenshot({ path: path.join(OUT, tag + '_' + n + '.png') }); };
    if (only === 'all' || only === 'bowl') for (const size of tag === 'd' ? [1, 3] : [2]) {
      await page.evaluate(s => { brickTown.previewInside({ cat: 'friends', kind: 'bowling', size: s, name: '好友保齡球館' }); brickTown.goInside('lane0'); }, size);
      await page.evaluate(() => { brickTown.miniStart('bowling', 0, { seed: 1 }); brickTown.miniFreeze(true); brickTown.miniSet({ pos: 0.06, aim: 0.03, power: 0.6 }); });
      await sim(0.2);
      await shot('bowl' + size + '_aim');
      await page.evaluate(() => brickTown.miniAction()); await sim(0.1);
      await page.evaluate(() => brickTown.miniAction()); await sim(0.2);
      await shot('bowl' + size + '_throw');
      await sim(0.6);
      await shot('bowl' + size + '_roll');
      await until(x => x.phase === 'result');
      await sim(0.3);
      await shot('bowl' + size + '_result');
      await page.evaluate(() => brickTown.miniEnd());
    }
    if (only === 'all' || only === 'bat') for (const size of tag === 'd' ? [1, 3] : [1]) {
      await page.evaluate(s => { brickTown.previewInside({ cat: 'friends', kind: 'stadium', size: s, name: '好友棒球場' }); brickTown.goInside('cage0'); }, size);
      await page.evaluate(() => { brickTown.miniStart('batting', 0, { seed: 3 }); brickTown.miniFreeze(true); });
      await until(x => x.phase === 'wait' && x.t > 0.8);
      await shot('bat' + size + '_ready');
      let m = await until(x => x.phase === 'pitch' && x.swingIn != null);
      await sim(m.swingIn);
      await page.evaluate(() => brickTown.miniAction());
      await sim(0.11);
      await shot('bat' + size + '_contact');
      await sim(0.3);
      await shot('bat' + size + '_fly');
      await page.evaluate(() => brickTown.miniEnd());
    }
    if (only === 'all' || only === 'pool') for (const size of tag === 'd' ? [1, 3] : [2]) {
      await page.evaluate(s => { brickTown.previewInside({ cat: 'friends', kind: 'billiards', size: s, name: '好友撞球館' }); brickTown.goInside('table0'); }, size);
      await page.evaluate(() => { brickTown.miniStart('billiards', 0, { seed: 1 }); brickTown.miniFreeze(true); brickTown.miniSet({ aim: 0.02, power: 0.9 }); });
      await sim(0.6);
      await shot('pool' + size + '_aim');
      await page.evaluate(() => brickTown.miniAction()); await sim(0.2);
      await shot('pool' + size + '_power');
      await page.evaluate(() => brickTown.miniAction()); await sim(0.5);
      await shot('pool' + size + '_break');
      await until(x => x.phase === 'result' || x.phase === 'aim', 0.1);
      await page.evaluate(() => brickTown.miniSet({ aim: -0.6 }));
      await sim(1.5);
      await shot('pool' + size + '_turn');
      await page.evaluate(() => brickTown.miniEnd());
    }
    if (only === 'all' || only === 'ktv') for (const size of tag === 'd' ? [1, 3] : [2]) {
      await page.evaluate(s => { brickTown.previewInside({ cat: 'friends', kind: 'ktv', size: s, name: '好友歡唱' }); brickTown.goInside('screen0'); }, size);
      await page.evaluate(() => { brickTown.miniStart('ktv', 0, { seed: 0, song: 0 }); brickTown.miniFreeze(true); });
      await sim(4.0);
      await page.evaluate(() => brickTown.miniAction());
      await sim(0.05);
      await shot('ktv' + size + '_sing');
      await page.evaluate(() => brickTown.miniEnd());
    }
    await ctx.close();
  }
  await b.close(); server.close();
  console.log('done');
})();
