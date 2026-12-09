// [第 9 版] Mac 版 BrickTown.html：蓋店、存小鎮（saveTown）、讀回來、朋友磚頭、還不能存時擋住
const { chromium } = require('playwright');
const path = require('path');
const FILE = process.argv[2] || path.join(__dirname, '..', 'mac_out', 'BrickTown.html');
let pass = 0, fail = 0;
const check = (n, c, d) => { if (c) { pass++; console.log('PASS', n); } else { fail++; console.log('FAIL', n, JSON.stringify(d)); } };
const ROWS = [['a', '飲食', 1200, false], ['b', '飲食', 300, false], ['t1', '交通', 1000, false], ['h1', '飲食', 6000, true]];
async function openPage(b, saved) {
  const ctx = await b.newContext({ viewport: { width: 1280, height: 800 }, timezoneId: 'Asia/Taipei' });
  await ctx.addInitScript(s => {
    window.__msgs = [];
    window.webkit = { messageHandlers: { lifegood: { postMessage: m => window.__msgs.push(JSON.parse(JSON.stringify(m))) } } };
    if (s !== undefined) window.__lgTownSaved = s;
  }, saved);
  const page = await ctx.newPage();
  const errors = [], reqs = [];
  page.on('pageerror', e => errors.push(String(e)));
  page.on('console', m => { if (!/GL Driver Message/.test(m.text())) errors.push('console.' + m.type() + ': ' + m.text()); });
  page.on('request', r => { if (!r.url().startsWith('file:')) reqs.push(r.url()); });
  await page.goto('file://' + FILE);
  await page.waitForFunction(() => document.body.dataset.townReady === '1', null, { timeout: 60000 });
  await page.waitForFunction(() => window.__msgs.some(m => m.type === 'ready'));
  await page.evaluate(() => brickTown.debugQuality && brickTown.debugQuality('keep'));
  return { ctx, page, errors, reqs };
}
const saves = page => page.evaluate(() => window.__msgs.filter(m => m.type === 'saveTown'));
(async () => {
  const b = await chromium.launch({ args: ['--use-gl=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });
  let { ctx, page, errors, reqs } = await openPage(b);

  // M1 還不能存（canSave 不是 true）：不能蓋，不送 saveTown
  await page.evaluate(r => lgTown.setData({ v: 1, expenses: r }), ROWS);
  const m1 = await page.evaluate(() => ({ inv: lgTown.inv(), can: lgTown.canSave(), r: brickTown.act('buildShop', 42, 'food', '巷口麵店') }));
  await page.waitForTimeout(400);
  check('M1 hosted meal → 12 friend bricks, food 3, transport 2', m1.inv.friends === 12 && m1.inv.food === 3 && m1.inv.transportation === 2, m1.inv);
  check('M1 canSave false → build refused, nothing saved', m1.can === false && m1.r.ok === false && m1.r.why.includes('資料還沒準備好') && (await saves(page)).length === 0, m1);

  // M2 可以存：蓋店 → 送一份 saveTown（只有小鎮那幾樣，沒有庫存、零頭、帳、金額）
  await page.evaluate(r => lgTown.setData({ v: 1, expenses: r, canSave: true }), ROWS);
  const m2 = await page.evaluate(() => brickTown.act('buildShop', 42, 'food', '巷口麵店'));
  // [12/9] 存檔是排一下才送：最多等 3 秒等到第一份（機器忙的時候 0.5 秒會等不到），再多等 0.3 秒確認沒有多送一份
  await page.waitForFunction(() => window.__msgs.some(m => m.type === 'saveTown'), null, { timeout: 3000 }).catch(() => {});
  await page.waitForTimeout(300);
  let sv = await saves(page);
  const t2 = sv.length ? sv[sv.length - 1].town : null;
  check('M2 build ok, one saveTown with the shop', m2.ok && sv.length === 1 && t2 && t2.v === 1 && t2.shops.length === 1 && t2.shops[0].i === 42 && t2.shops[0].name === '巷口麵店' && t2.shops[0].used === 3 && t2.spent.food === 3, { m2, t2 });
  const keys2 = t2 ? Object.keys(t2).sort().join(',') : '';
  check('M2 town has only whitelisted keys (no inv/carry/ledger)', keys2 === 'cam,land,nextShopId,player,roads,settings,shops,spent,v', keys2);
  const raw2 = JSON.stringify(t2);
  check('M2 no expense ids or amounts in the message', !raw2.includes('"h1"') && !raw2.includes('6000') && !raw2.includes('NT$'), raw2.slice(0, 160));
  check('M2 inventory = computed − spent (food 0)', (await page.evaluate(() => lgTown.inv())).food === 0);

  // M3 新的一筆飲食 1500 → 照帳算 6 塊 − 用掉 3 → 3 塊，跳 +3
  await page.evaluate(r => lgTown.setData({ v: 1, expenses: r.concat([['c', '飲食', 1500, false]]), canSave: true }), ROWS);
  await page.waitForTimeout(300);
  const m3 = await page.evaluate(() => ({ inv: lgTown.inv(), toast: document.getElementById('toasts').textContent }));
  check('M3 new expense: food 3 (6 − 3), toast +3 without NT$', m3.inv.food === 3 && m3.toast.includes('+3 食物磚頭') && !m3.toast.includes('NT$'), m3);

  // M4 圈 27、28（交通 2 塊）→ 在 27 蓋棒球場（朋友 12 塊）
  const m4 = await page.evaluate(() => {
    const a = brickTown.act('claimLand', 27), c = brickTown.act('claimLand', 28);
    const s = brickTown.act('buildShop', 27, 'friends', '好友棒球場', 'stadium');
    return [a.ok, c.ok, s.ok, s.shop && s.shop.span, lgTown.inv().friends, lgTown.inv().transportation];
  });
  await page.waitForTimeout(600);
  sv = await saves(page);
  const t4 = sv[sv.length - 1].town;
  const st4 = t4.shops.find(x => x.kind === 'stadium');
  check('M4 claim ×2 + stadium on Mac, inventory used', m4[0] && m4[1] && m4[2] && m4[3] === 2 && m4[4] === 0 && m4[5] === 0, m4);
  check('M4 saved town has the stadium (kind, no span), claimed land, spent', st4 && st4.i === 27 && st4.span === undefined && t4.land[27] === 'O' && t4.land[28] === 'O' && t4.spent.friends === 12 && t4.spent.transportation === 2, { st4, spent: t4.spent });
  await page.waitForTimeout(4500);
  await page.screenshot({ path: path.join(__dirname, 'mac9_stadium.png') });

  // M4b [第 10 版] 走到自己蓋的店門口按 E → 走進店裡；櫃台按 E → 店家卡；用畫面改名 → 店裡、店外招牌換字、送 saveTown
  const shop1 = (await page.evaluate(() => brickTown.getState().shops.find(x => x.cat === 'food'))).id;
  await page.evaluate(id => brickTown.goToDoor(id), shop1);
  await page.waitForTimeout(300);
  await page.click('canvas');
  await page.keyboard.press('KeyE');
  await page.waitForTimeout(300);
  const in4b = await page.evaluate(() => brickTown.inside());
  await page.evaluate(() => brickTown.goInside('counter'));
  await page.keyboard.press('KeyE');
  await page.waitForTimeout(300);
  const card = await page.evaluate(() => { const s = document.querySelector('[data-testid=sheet]'); return s && { kind: s.dataset.kind, name: (document.querySelector('[data-testid=shop-name]') || {}).textContent }; });
  check('M4b shop door → walks in; counter → shop card on Mac', in4b && in4b.id === shop1 && card && card.name === '巷口麵店', { in4b: in4b && in4b.id, card });
  const nSave = (await saves(page)).length;
  await page.click('[data-testid=shop-rename]');
  await page.waitForSelector('[data-testid=name-input]');
  await page.fill('[data-testid=name-input]', '阿姨麵店');
  await page.click('[data-testid=name-ok]');
  await page.waitForTimeout(600);
  const sv4b = await saves(page);
  const vis4b = await page.evaluate(id => brickTown.shopVisual(id), shop1);
  const roomSigns = await page.evaluate(() => (brickTown.inside() || {}).signs || []);
  check('M4b rename from the card → sign + saveTown', vis4b && vis4b.signText === '阿姨麵店' && roomSigns.includes('阿姨麵店') && sv4b.length === nSave + 1 && sv4b[sv4b.length - 1].town.shops.some(x => x.name === '阿姨麵店'), { sign: vis4b && vis4b.signText, roomSigns, n: sv4b.length - nSave });
  await page.keyboard.press('Escape');
  await page.waitForTimeout(150);
  await page.evaluate(() => brickTown.leaveShop());

  // M5 只有位置變：10 秒內不再送（走路時 3 秒存一次太勤）
  const n5 = (await saves(page)).length;
  await page.evaluate(() => brickTown.teleport(5, 7));
  await page.mouse.move(640, 400); await page.mouse.wheel(0, 200); await page.waitForTimeout(800);
  check('M5 position-only change within 10 s → no extra saveTown', (await saves(page)).length === n5, (await saves(page)).length - n5);

  // M6 App 說沒存到 → 提示
  await page.evaluate(() => lgTown.saved(false));
  await page.waitForTimeout(200);
  check('M6 saved(false) → toast', (await page.evaluate(() => document.getElementById('toasts').textContent)).includes('小鎮進度這次沒存到'));

  // M7 磚頭面板有朋友磚頭那一列、沒有金額
  await page.evaluate(() => brickTown.goToDoor('conv'));
  await page.keyboard.press('KeyB'); await page.waitForSelector('[data-testid=brick-row-friends]');
  const bt = await page.evaluate(() => document.querySelector('[data-testid=sheet]').textContent);
  check('M7 bricks panel lists friend bricks, no NT$, no 之後', bt.includes('朋友磚頭') && !bt.includes('NT$') && !bt.includes('之後可以'), bt.slice(0, 160));
  await page.keyboard.press('Escape');
  const vis = await page.evaluate(() => document.body.innerText);
  check('M7 no amounts / trial text visible', !vis.includes('NT$') && !vis.includes('試玩') && !vis.includes('示範'), vis.slice(0, 160));
  check('M7 no network, no errors', reqs.length === 0 && errors.length === 0, { reqs, errors });
  const lastTown = (await saves(page)).slice(-1)[0].town;
  await ctx.close();

  // M8 重新打開：App 把存的放進 window.__lgTownSaved → 店、路、地、用掉的都回來；庫存照帳重算
  ({ ctx, page, errors, reqs } = await openPage(b, lastTown));
  const m8a = await page.evaluate(() => brickTown.getState());
  check('M8 reload restores shops (with stadium span 2), land, spent', m8a.shops.length === 2 && m8a.shops.some(x => x.kind === 'stadium' && x.span === 2) && m8a.land[27] === 'O' && m8a.spent.friends === 12 && m8a.spent.food === 3, { shops: m8a.shops.map(x => [x.name, x.i, x.kind, x.span]), spent: m8a.spent });
  await page.evaluate(r => lgTown.setData({ v: 1, expenses: r.concat([['c', '飲食', 1500, false]]), canSave: true }), ROWS);
  const m8b = await page.evaluate(() => lgTown.inv());
  check('M8 inventory recomputed: food 3, friends 0, transport 0', m8b.food === 3 && m8b.friends === 0 && m8b.transportation === 0, m8b);
  const vis8 = await page.evaluate(id => brickTown.shopVisual(id), m8a.shops.find(x => x.kind === 'stadium').id);
  check('M8 stadium drawn after reload', vis8 && Math.abs(vis8.collider.w - 7.25) < 0.01, vis8 && vis8.collider);
  check('M8 no errors', errors.length === 0 && reqs.length === 0, { errors, reqs });
  // 刪帳讓照帳算的變少：庫存最少 0，店不拆
  await page.evaluate(() => lgTown.setData({ v: 1, expenses: [['a', '飲食', 500, false]], canSave: true }));
  const m8c = await page.evaluate(() => ({ inv: lgTown.inv(), shops: brickTown.getState().shops.length }));
  check('M8 fewer expenses: inventory floors at 0, shops kept', m8c.inv.food === 0 && m8c.inv.friends === 0 && m8c.shops === 2, m8c);
  await ctx.close();

  // M9 看不懂的存檔（店蓋在公司那格、版本 2、型別不對）→ 空的小鎮、不報錯
  for (const [label, bad] of [['shop on a landmark', Object.assign({}, lastTown, { shops: [{ id: 'shop-1', i: 41, cat: 'food', name: 'x', size: 1, face: 'S', used: 3 }] })],
    ['v 2', Object.assign({}, lastTown, { v: 2 })], ['land not a string', Object.assign({}, lastTown, { land: 5 })], ['null', null]]) {
    ({ ctx, page, errors, reqs } = await openPage(b, bad));
    const s9 = await page.evaluate(() => brickTown.getState());
    check('M9 ' + label + ' → blank town, no errors', s9.shops.length === 0 && s9.spent.food === 0 && errors.length === 0, { shops: s9.shops.length, errors });
    await ctx.close();
  }
  console.log(`\n${pass} passed, ${fail} failed`);
  await b.close();
  process.exit(fail ? 1 : 0);
})();
