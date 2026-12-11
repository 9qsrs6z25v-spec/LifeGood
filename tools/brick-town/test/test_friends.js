// [第 9 版] 朋友磚頭、KTV／保齡球館／撞球館、2×2 棒球場：規則、畫面、存檔
const L = require('../test_lib.js');
const path = require('path');
const SHOT = n => path.join(L.DIR, 'shots', 'v9_' + n + '.png');
(async () => {
  const { server, url } = await L.startServer();
  const b = await L.launch();
  const { ctx, page, errors } = await L.open(b, url, { viewport: { width: 1440, height: 900 } });
  await L.closeIntro(page);
  const st = () => page.evaluate(() => brickTown.getState());
  const s0 = await st();
  L.check('F0 inventory has friends = 0 and 15 brick kinds', s0.inv.friends === 0 && Object.keys(s0.inv).length === 15, s0.inv);

  // F1 記帳表單：勾朋友請客 → 預覽寫朋友磚頭；存下 → 朋友磚頭 +12、食物磚頭不變
  await page.evaluate(() => brickTown.goToDoor('conv'));
  await page.waitForTimeout(300);
  await page.keyboard.press('KeyE');
  await page.waitForSelector('[data-testid=expense-amount]');
  await page.fill('[data-testid=expense-amount]', '6000');
  await page.check('[data-testid=expense-treated]');
  const pv = await page.textContent('[data-testid=expense-preview]');
  L.check('F1 preview says 12 friend bricks', pv.includes('12 塊朋友磚頭'), pv);
  await page.screenshot({ path: SHOT('01_form_treated') });
  await page.click('[data-testid=expense-save]');
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));
  const s1 = await st();
  const e1 = s1.ledger[s1.ledger.length - 1];
  L.check('F1 saved: friends +12, food unchanged, entry treated', s1.inv.friends === 12 && s1.inv.food === s0.inv.food && s1.carry.food === s0.carry.food && e1.treated === true && e1.bricks === 12 && e1.cat === 'food', { inv: s1.inv.friends, food: s1.inv.food, e1 });
  const toastT = await page.evaluate(() => document.getElementById('toasts').textContent);
  L.check('F1 toast +12 朋友磚頭', toastT.includes('+12 朋友磚頭'), toastT);

  // F2 帳本那一列有「朋友請客」小標、寫 +12 朋友磚頭；這個月花費不算這筆
  await page.keyboard.press('KeyL');
  await page.waitForSelector('[data-sheet-kind], [data-testid=sheet]');
  const row0 = await page.locator('[data-testid=ledger-row]').first().textContent();
  L.check('F2 ledger row tags 朋友請客 and +12 朋友磚頭', row0.includes('朋友請客') && row0.includes('+12 朋友磚頭'), row0);
  const sumT = await page.textContent('.ledger-sum');
  const want = await page.evaluate(() => { const s = brickTown.getState(); const m = s.ledger.find(e => e.treated).date.slice(0, 7); const ex = s.ledger.filter(e => e.kind === 'expense' && e.date.startsWith(m) && !e.treated); return { n: ex.length, sum: ex.reduce((a, e) => a + e.amount, 0) }; });
  L.check('F2 month sum leaves out the treated meal', sumT.includes('朋友請客 1 筆不算') && sumT.includes('NT$' + want.sum.toLocaleString('en-US') + '（' + want.n + ' 筆）'), { sumT, want });
  await page.keyboard.press('Escape');

  // F3 磚頭面板有朋友磚頭那一列
  await page.keyboard.press('KeyB');
  await page.waitForSelector('[data-testid=brick-row-friends]');
  const fr = await page.getAttribute('[data-testid=brick-row-friends]', 'data-count');
  L.check('F3 bricks panel friends row ×12', fr === '12', fr);
  await page.screenshot({ path: SHOT('02_bricks_panel') });
  await page.keyboard.press('Escape');

  // F4 空地 39：還沒有四格正方形 → 棒球場按鈕反灰；KTV 可以按
  await page.evaluate(() => brickTown.teleport(3, 3));
  await page.waitForTimeout(300);
  await page.keyboard.press('KeyE');
  await page.waitForSelector('[data-testid=build-friends]');
  const dis = await page.evaluate(() => ({ st: document.querySelector('[data-testid=build-friend-stadium]').disabled, ktv: document.querySelector('[data-testid=build-friend-ktv]').disabled, note: document.querySelector('[data-testid=build-friends] .need').textContent }));
  L.check('F4 stadium disabled without 2×2 lots, KTV enabled', dis.st === true && dis.ktv === false && dis.note.includes('四格'), dis);
  await page.screenshot({ path: SHOT('03_build_menu') });
  await page.keyboard.press('Escape');

  // F5 圈 27、28 → 站在 39 → 棒球場可以蓋；取名、蓋起來
  const c1 = await page.evaluate(() => [brickTown.act('claimLand', 27).ok, brickTown.act('claimLand', 28).ok]);
  L.check('F5 claimed 27 and 28', c1[0] && c1[1], c1);
  await page.waitForTimeout(1500);
  await page.evaluate(() => brickTown.teleport(3, 3));
  await page.waitForTimeout(300);
  await page.keyboard.press('KeyE');
  await page.waitForSelector('[data-testid=build-friend-stadium]:not([disabled])');
  await page.click('[data-testid=build-friend-stadium]');
  await page.waitForSelector('[data-testid=name-input]');
  const nm = await page.inputValue('[data-testid=name-input]');
  L.check('F5 default stadium name', nm === '好友棒球場', nm);
  await page.click('[data-testid=name-ok]');
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));
  const s5 = await st();
  const stad = s5.shops.find(x => x.kind === 'stadium');
  L.check('F5 stadium built at anchor 27, span 2, face S, 12 bricks used', stad && stad.i === 27 && stad.span === 2 && stad.face === 'S' && s5.inv.friends === 0 && s5.spent.friends === 12, stad);
  await page.waitForTimeout(1200);
  await page.screenshot({ path: SHOT('04_stadium_building') });
  await page.waitForTimeout(3500);
  await page.screenshot({ path: SHOT('05_stadium_built') });
  const vis = await page.evaluate(id => brickTown.shopVisual(id), stad.id);
  L.check('F5 stadium collider 7.25 centered at (-8,-12), features', vis && Math.abs(vis.collider.w - 7.25) < 0.01 && Math.abs(vis.collider.x + 8) < 0.01 && Math.abs(vis.collider.z + 12) < 0.01 && vis.features.includes('bleachers') && vis.features.includes('gate'), vis);

  // F6 門口走得到：直接到門口 → 目標是棒球場
  await page.evaluate(id => brickTown.goToDoor(id), stad.id);
  await page.waitForTimeout(300);
  const t6 = await page.evaluate(() => brickTown.target());
  L.check('F6 stadium door reachable', t6 && t6.id === stad.id, t6);

  // F7 擴大營業兩次（6、8 塊）：記朋友請客 7000 → 14 塊
  const r7 = await page.evaluate(id => { const a = brickTown.act('addExpense', { amount: 7000, cat: 'social', item: '朋友請唱歌', treated: true }); const x = brickTown.act('expandShop', id); const y = brickTown.act('expandShop', id); const z = brickTown.act('expandShop', id); return [a.ok, a.bricks, x.ok, x.cost, y.ok, y.cost, z.ok, z.why]; }, stad.id);
  L.check('F7 expand 6 then 8, third says 夜間球場', r7[0] && r7[1] === 14 && r7[2] && r7[3] === 6 && r7[4] && r7[5] === 8 && !r7[6] && r7[7].includes('夜間球場'), r7);
  await page.waitForTimeout(4500);
  const vis7 = await page.evaluate(id => brickTown.shopVisual(id), stad.id);
  L.check('F7 size 3 has light towers and scoreboard', vis7.size === 3 && vis7.features.includes('lightTowers') && vis7.features.includes('scoreboard'), vis7.features);
  await page.screenshot({ path: SHOT('06_stadium_night') });

  // F8 三種一格的店（朋友請客 4500 → 9 塊）
  const r8 = await page.evaluate(() => {
    const a = brickTown.act('addExpense', { amount: 4500, cat: 'entertainment', item: '朋友請客', treated: true });
    return [a.bricks, brickTown.act('buildShop', 43, 'friends', '', 'ktv'), brickTown.act('buildShop', 44, 'friends', '', 'bowling'), brickTown.act('buildShop', 56, 'friends', '', 'billiards')].map(x => (typeof x === 'number' ? x : [x.ok, x.shop && x.shop.name, x.shop && x.shop.kind]));
  });
  L.check('F8 KTV, bowling, billiards built with default names', r8[0] === 9 && r8[1][0] && r8[1][1] === '好友歡唱 KTV' && r8[2][0] && r8[2][2] === 'bowling' && r8[3][0] && r8[3][2] === 'billiards', r8);
  await page.waitForTimeout(4500);
  await page.evaluate(() => brickTown.teleport(7, 4));
  await page.waitForTimeout(1500);
  await page.screenshot({ path: SHOT('07_venues') });

  // F9 刪掉朋友請客那筆：收回朋友磚頭（庫存只剩 0 → 不收、不拆店），食物磚頭不變
  const r9 = await page.evaluate(() => {
    const s = brickTown.getState(); const e = s.ledger.find(x => x.treated && x.amount === 6000);
    const food = s.inv.food;
    const r = brickTown.act('deleteEntry', e.id); const s2 = brickTown.getState();
    return { ok: r.ok, take: r.take, waived: r.waived, friends: s2.inv.friends, food0: food, food: s2.inv.food, shops: s2.shops.length };
  });
  L.check('F9 delete treated entry only touches friend bricks', r9.ok && r9.friends === 0 && r9.food === r9.food0 && r9.shops >= 6, r9);

  // F10 大地圖：棒球場畫成 2×2
  await page.keyboard.press('KeyM');
  await page.waitForSelector('[data-testid=bigmap]');
  await page.waitForTimeout(300);
  await page.screenshot({ path: SHOT('08_bigmap') });
  await page.keyboard.press('Escape');

  // F11 重新整理：店（含 kind、span）、朋友磚頭都還在
  const before = await st();
  await page.reload();
  await page.waitForFunction(() => document.body.dataset.townReady === '1');
  await page.evaluate(() => brickTown.debugQuality && brickTown.debugQuality('keep'));
  const after = await st();
  const same = k => JSON.stringify(before[k]) === JSON.stringify(after[k]);
  L.check('F11 reload keeps shops, inv, carry, spent, ledger', ['shops', 'inv', 'carry', 'spent', 'ledger', 'land'].every(same), ['shops', 'inv', 'carry', 'spent', 'ledger', 'land'].filter(k => !same(k)));
  const pe = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  L.check('F12 no page errors', pe.length === 0, pe);
  await ctx.close(); await b.close(); server.close();
  const r = L.summary();
  process.exit(r.fails ? 1 : 0);
})();
