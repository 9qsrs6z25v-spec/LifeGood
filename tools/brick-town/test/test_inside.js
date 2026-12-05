// [第 10 版] 店裡面：走進去、櫃台（改名、擴大營業）、走出來、碰撞、牆、存檔、17 種 × 3 個規模、手機
const L = require('../test_lib.js');
const path = require('path');
const SHOT = n => path.join(L.DIR, 'shots', 'in', 't_' + n + '.png');
(async () => {
  const { server, url } = await L.startServer();
  const b = await L.launch();
  let { ctx, page, errors } = await L.open(b, url, { viewport: { width: 1280, height: 800 } });
  await L.closeIntro(page);
  const inside = () => page.evaluate(() => brickTown.inside());

  // I1 店門口按 E → 走進去；小鎮藏起來；進門那一點沒有提示，往門口走一點才出現「走出店外」
  const door0 = await page.evaluate(() => { brickTown.goToDoor('shop-1'); return brickTown.getPlayer(); });
  const t0 = await page.evaluate(() => brickTown.target());
  await page.click('canvas');
  await page.keyboard.press('KeyE');
  await page.waitForTimeout(250);
  let I = await inside();
  check('I1 door target says 進入, E → inside shop-1 (9×7 for size 2)', t0 && t0.prompt.includes('進入「巷口麵店」') && I && I.id === 'shop-1' && I.w === 9 && I.d === 7 && I.features.includes('tables'), { t0, I });
  const vis1 = await page.evaluate(() => ({ conv: brickTown.buildingInfo('conv').meshes, shop: brickTown.buildingInfo('shop-1').meshes, t: brickTown.target(), p: brickTown.getPlayer() }));
  check('I1 town hidden, no stale prompt at the entry, player inShop', vis1.conv === 0 && vis1.shop === 0 && vis1.t === null && vis1.p.inShop === 'shop-1', vis1);
  await page.evaluate(() => brickTown.goInside([0, 3.0]));
  const tEx = await page.evaluate(() => brickTown.target());
  check('I1 near the door → 走出店外', tEx && tEx.kind === 'exit' && tEx.prompt.includes('走出店外'), tEx);
  await page.screenshot({ path: SHOT('01_inside') });

  // I2 櫃台 → 店家卡；用畫面改名 → 店外、店裡的招牌都換字，還留在店裡
  await page.evaluate(() => brickTown.goInside('counter'));
  const tCo = await page.evaluate(() => brickTown.target());
  await page.keyboard.press('Space');
  await page.waitForSelector('[data-testid=shop-name]');
  check('I2 counter target + Space → shop card', tCo && tCo.kind === 'counter' && (await page.textContent('[data-testid=shop-name]')) === '巷口麵店', tCo);
  await page.click('[data-testid=shop-rename]'); await page.waitForSelector('[data-testid=name-input]');
  await page.fill('[data-testid=name-input]', '巷口牛肉麵'); await page.click('[data-testid=name-ok]');
  await page.waitForTimeout(300);
  I = await inside();
  const sign2 = await page.evaluate(() => brickTown.shopVisual('shop-1').signText);
  check('I2 rename inside: room sign + outside sign, still inside', I && I.signs.includes('巷口牛肉麵') && sign2 === '巷口牛肉麵', { I: I && I.signs, sign2 });
  await page.keyboard.press('Escape');
  await page.waitForTimeout(150);

  // I3 牆擋得住：往門外、往牆外跳都會被擋在房間裡；櫃台也擋住
  const p3 = await page.evaluate(() => { brickTown.goInside([0, 9]); const a = brickTown.getPlayer(); brickTown.goInside([20, 0]); const c = brickTown.getPlayer(); brickTown.goInside([0, -2.4]); const d = brickTown.getPlayer(); return { a, c, d }; });
  check('I3 room bounds hold the player (door gap closed, walls, counter)', p3.a.z <= 3.5 - 0.34 && p3.c.x <= 4.5 - 0.34 && (p3.d.z >= -2.15 || Math.abs(p3.d.x) >= 1.6), p3);
  // 走路撞牆：按住 S 往門口走 1.2 秒，停在門裡面
  await page.evaluate(() => brickTown.goInside([0, 2.0]));
  await page.focus('#scene');
  await page.keyboard.down('KeyS'); await page.waitForTimeout(1200); await page.keyboard.up('KeyS');
  const p3b = await page.evaluate(() => brickTown.getPlayer());
  check('I3 walking into the doorway stops inside (no walking out)', p3b.inShop === 'shop-1' && p3b.z > 2.6 && p3b.z <= 3.5 - 0.34 + 1e-6, p3b);

  // I4 第三人稱鏡頭那一側的牆藏起來；第一人稱看得到四面牆和天花板
  I = await inside();
  const third = { hidden: I.wallsHidden, ceil: I.ceiling };
  await page.evaluate(() => brickTown.setView('first')); await page.waitForTimeout(250);
  I = await inside();
  const first = { hidden: I.wallsHidden, ceil: I.ceiling };
  await page.screenshot({ path: SHOT('02_first') });
  await page.evaluate(() => brickTown.setView('third')); await page.waitForTimeout(250);
  check('I4 third: camera-side wall hidden, no ceiling; first: all walls + ceiling', third.hidden.includes('S') && !third.ceil && first.hidden.length === 0 && first.ceil, { third, first });

  // I5 在店裡存檔：主角位置記店門口（重新整理從外面開始）
  const st5 = await page.evaluate(() => brickTown.getState());
  check('I5 saved position = shop door outside', Math.abs(st5.player.x - door0.x) < 0.01 && Math.abs(st5.player.z - door0.z) < 0.01, { saved: st5.player, door0 });

  // I6 櫃台擴大營業：先走到店外看長高（展示鏡頭），再進去房間變大
  await page.evaluate(() => brickTown.debugGrant('food', 5));
  await page.evaluate(() => brickTown.goToCounter('shop-1'));
  await page.keyboard.press('Space'); await page.waitForSelector('[data-testid=shop-expand]');
  await page.click('[data-testid=shop-expand]'); await page.click('[data-testid=shop-expand-ok]');
  await page.waitForTimeout(150);
  const e6 = await page.evaluate(() => ({ inside: brickTown.inside(), showcase: brickTown.cameraInfo().showcase, size: brickTown.getState().shops.find(s => s.id === 'shop-1').size, t: brickTown.target() }));
  check('I6 expand at the counter → walked out, showcase, size 3', e6.inside === null && e6.showcase === true && e6.size === 3 && e6.t && e6.t.id === 'shop-1', e6);
  await page.waitForTimeout(3500);
  await page.screenshot({ path: SHOT('03_expanded_outside') });
  await page.evaluate(() => brickTown.enterShop('shop-1'));
  I = await inside();
  check('I6 re-enter: room 11×8 for size 3', I && I.w === 11 && I.d === 8, I && [I.w, I.d]);

  // I7 從門口走出來：回到門口外面、面向街上；小鎮回來；碰撞換回小鎮
  await page.evaluate(() => brickTown.goInside('exit'));
  await page.keyboard.press('Space');
  await page.waitForTimeout(250);
  const o7 = await page.evaluate(() => ({ inside: brickTown.inside(), p: brickTown.getPlayer(), t: brickTown.target(), conv: brickTown.buildingInfo('conv').meshes, shop: brickTown.buildingInfo('shop-1').meshes }));
  check('I7 exit → outside at the door, town visible', o7.inside === null && o7.t && o7.t.id === 'shop-1' && o7.conv > 0 && o7.shop > 0 && Math.abs(o7.p.x - door0.x) < 0.01 && Math.abs(o7.p.z - door0.z) < 0.01, o7);
  const o7b = await page.evaluate(() => brickTown.teleportTo(-2, -10));   // 便利商店正中間 → 被放到門口（小鎮碰撞框回來了）
  check('I7 town colliders back (teleport into conv → put at its door)', Math.hypot(o7b.x + 2, o7b.z + 10) > 1, o7b);

  // I8 在店裡用「直接到門口」：先走出來再過去
  await page.evaluate(() => brickTown.enterShop('shop-1'));
  const g8 = await page.evaluate(() => { brickTown.goToDoor('conv'); return { inside: brickTown.inside(), t: brickTown.target() }; });
  check('I8 goToDoor while inside → leaves first, at conv door', g8.inside === null && g8.t && g8.t.id === 'conv', g8);

  // I9 重新整理（在店裡的時候）→ 從店門口外面開始
  await page.evaluate(() => brickTown.enterShop('shop-1'));
  await page.waitForTimeout(400);
  await page.reload();
  await page.waitForFunction(() => document.body.dataset.townReady === '1');
  await page.evaluate(() => brickTown.debugQuality && brickTown.debugQuality('keep'));
  const r9 = await page.evaluate(() => ({ inside: brickTown.inside(), t: brickTown.target() }));
  check('I9 reload while inside → outside at the shop door', r9.inside === null && r9.t && r9.t.id === 'shop-1', r9);

  // I10 17 種 × 3 個規模：都蓋得出來，有櫃台、有那一種的擺設、碰撞框、招牌是店名
  const FEAT = { food: 'tables', dailyNecessities: 'shelves', shopping: 'racks', education: 'bookshelves', medical: 'beds', social: 'teaTables', other: 'workbench', vehicle: 'carLift', stock: 'desks', realEstate: 'lobby', tax: 'waitingSeats', taxSaving: 'flowerShelves', entertainment: 'rides', ktv: 'screen', bowling: 'lanes', billiards: 'poolTables', stadium: 'cage' };
  const bad = [];
  for (const k of Object.keys(FEAT)) for (const size of [1, 2, 3]) {
    const fr = ['ktv', 'bowling', 'billiards', 'stadium'].includes(k);
    const r = await page.evaluate(s => { const ok = brickTown.previewInside(s); const i = brickTown.inside(); return { ok, i }; }, fr ? { cat: 'friends', kind: k, size, name: '好友店' } : { cat: k, size, name: '我的店' });
    const i = r.i;
    if (!r.ok || !i || !i.features.includes('counter') || !i.features.includes(FEAT[k]) || i.colliders < 6 || !i.signs.includes(fr ? '好友店' : '我的店') || i.size !== size) bad.push({ k, size, i });
  }
  await page.evaluate(() => brickTown.leaveShop());
  check('I10 all 17 kinds × 3 sizes build (counter, feature, colliders, sign)', bad.length === 0, bad.slice(0, 3));
  const pe = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  check('I11 no page errors (desktop)', pe.length === 0, pe);
  await ctx.close();

  // I12 手機：門口的按鈕寫「進入」→ 點了走進去；櫃台的按鈕寫「櫃台」
  const { devices } = require('playwright');
  ({ ctx, page, errors } = await L.open(b, url, Object.assign({}, devices['iPhone 13'])));
  await L.closeIntro(page);
  await page.evaluate(() => brickTown.goToDoor('shop-1'));
  await page.waitForTimeout(300);
  const btn1 = await page.textContent('#action-btn');
  await page.locator('#action-btn').tap();
  await page.waitForTimeout(300);
  const in12 = await page.evaluate(() => brickTown.inside());
  await page.evaluate(() => brickTown.goInside('counter'));
  await page.waitForTimeout(200);
  const btn2 = await page.textContent('#action-btn');
  await page.screenshot({ path: SHOT('04_phone') });
  const pe2 = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  check('I12 phone: 進入 → inside → 櫃台 button, no errors', btn1.trim() === '進入' && in12 && in12.id === 'shop-1' && btn2.trim() === '櫃台' && pe2.length === 0, { btn1, in12: in12 && in12.id, btn2, pe2 });
  await ctx.close(); await b.close(); server.close();
  const r = L.summary();
  process.exit(r.fails ? 1 : 0);
})();
function check(n, c, d) { return L.check(n, c, d); }
