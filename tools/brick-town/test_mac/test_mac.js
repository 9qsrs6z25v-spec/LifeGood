// Mac 版 BrickTown.html：假的訊息通道、真資料換磚頭、門口送出開表單
const { chromium } = require('playwright');
const path = require('path');
const FILE = process.argv[2] || path.join(__dirname, '..', 'mac_out', 'BrickTown.html');
let pass = 0, fail = 0;
const check = (n, c, d) => { if (c) { pass++; console.log('PASS', n); } else { fail++; console.log('FAIL', n, JSON.stringify(d)); } };
(async () => {
  const b = await chromium.launch({ args: ['--use-gl=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });
  const ctx = await b.newContext({ viewport: { width: 1280, height: 800 }, timezoneId: 'Asia/Taipei' });
  await ctx.addInitScript(() => { window.__msgs = []; window.webkit = { messageHandlers: { lifegood: { postMessage: m => window.__msgs.push(JSON.parse(JSON.stringify(m))) } } }; });
  const page = await ctx.newPage();
  const errors = [], reqs = [];
  page.on('pageerror', e => errors.push(String(e)));
  page.on('console', m => { if (!/GL Driver Message/.test(m.text())) errors.push('console.' + m.type() + ': ' + m.text()); });
  page.on('request', r => { if (!r.url().startsWith('file:')) reqs.push(r.url()); });
  await page.goto('file://' + FILE);
  await page.waitForFunction(() => document.body.dataset.townReady === '1', null, { timeout: 60000 });
  await page.waitForFunction(() => window.__msgs.some(m => m.type === 'ready'));
  const r0 = await page.evaluate(() => ({ ready: window.__msgs.find(m => m.type === 'ready'), badge: !!document.querySelector('[data-testid=hud-badge]'), sheet: !!document.querySelector('[data-testid=sheet]'), st: brickTown.getState() }));
  check('ready posted with ok', r0.ready && r0.ready.ok === true, r0.ready);
  check('no trial badge, no intro sheet', !r0.badge && !r0.sheet, r0);
  check('no seed shops/ledger, zero bricks', r0.st.shops.length === 0 && r0.st.ledger.length === 0 && Object.values(r0.st.inv).every(v => v === 0), r0.st.shops);
  // 真資料：飲食 1200 + 300 → 3 塊；日用品 499 → 0；其他 500 → 1；不認得的分類略過
  const other = await page.evaluate(() => '其他');
  const ok1 = await page.evaluate(o => lgTown.setData({ v: 1, expenses: [['a', '飲食', 1200, 1], ['b', '飲食', 300, 2], ['c', '日用品', 499, 3], ['d', o, 500, 4], ['e', '不存在', 9999, 5], ['f', '交通', -50, 6]] }), other);
  const inv1 = await page.evaluate(() => lgTown.inv());
  const hud1 = await page.evaluate(() => document.querySelector('[data-testid=brick-total]').dataset.count);
  check('setData ok, bricks by amount with carry', ok1 && inv1.food === 3 && inv1.dailyNecessities === 0 && inv1.other === 1 && inv1.transportation === 0, inv1);
  check('HUD total 4', hud1 === '4', hud1);
  const t1 = await page.evaluate(() => document.querySelectorAll('#toasts > *').length);
  check('first load: no toast', t1 === 0, t1);
  // 新的一筆：日用品 1 → 500 → +1 塊，跳 toast，沒有金額
  await page.evaluate(o => lgTown.setData({ v: 1, expenses: [['a', '飲食', 1200, 1], ['b', '飲食', 300, 2], ['c', '日用品', 499, 3], ['g', '日用品', 1, 7], ['d', o, 500, 4]] }), other);
  await page.waitForTimeout(300);
  const toastText = await page.evaluate(() => document.getElementById('toasts').textContent);
  check('new brick toast without NT$', toastText.includes('+1') && toastText.includes('日用品磚頭') && !toastText.includes('NT$'), toastText);
  // 門口
  const door = async id => { await page.evaluate(i => { brickTown.goToDoor(i); }, id); await page.waitForTimeout(200); await page.keyboard.press('KeyE'); await page.waitForTimeout(200); return page.evaluate(() => window.__msgs.slice(-1)[0]); };
  await page.click('canvas');
  let m = await door('conv'); check('conv → openExpense 飲食', m && m.type === 'openExpense' && m.category === '飲食', m);
  m = await door('super'); check('super → openExpense 日用品', m && m.type === 'openExpense' && m.category === '日用品', m);
  m = await door('office'); check('office → openIncome', m && m.type === 'openIncome', m);
  await page.keyboard.press('KeyL'); await page.waitForTimeout(200);
  m = await page.evaluate(() => window.__msgs.slice(-1)[0]); check('L → openPage variable', m && m.type === 'openPage' && m.page === 'variable', m);
  await page.evaluate(() => brickTown.goToDoor('home')); await page.waitForTimeout(200); await page.keyboard.press('KeyE'); await page.waitForTimeout(200);
  const hk = await page.evaluate(() => { const s = document.querySelector('[data-testid=sheet]'); return s && s.dataset.kind; });
  check('home → info card', hk === 'info', hk);
  await page.keyboard.press('Escape'); await page.waitForTimeout(150);
  // 磚頭面板：沒有金額
  await page.keyboard.press('KeyB'); await page.waitForTimeout(200);
  const bt = await page.evaluate(() => document.querySelector('[data-testid=sheet]').textContent);
  check('bricks panel has no NT$ / 零頭 amount', !bt.includes('NT$') && bt.includes('食物磚頭'), bt.slice(0, 120));
  await page.screenshot({ path: path.join(__dirname, 'mac_bricks.png') });
  await page.keyboard.press('Escape'); await page.waitForTimeout(150);
  await page.keyboard.press('KeyM'); await page.waitForTimeout(300);
  await page.screenshot({ path: path.join(__dirname, 'mac_map.png') });
  await page.keyboard.press('Escape');
  await page.evaluate(() => brickTown.goToDoor('conv')); await page.waitForTimeout(800);
  await page.screenshot({ path: path.join(__dirname, 'mac_conv.png') });
  const vis = await page.evaluate(() => document.body.innerText);
  check('no trial text visible', !vis.includes('試玩') && !vis.includes('示範') && !vis.includes('NT$'), vis.slice(0, 200));
  check('no network requests', reqs.length === 0, reqs);
  check('no page errors / console output', errors.length === 0, errors);
  console.log(`\n${pass} passed, ${fail} failed`);
  await b.close();
  process.exit(fail ? 1 : 0);
})();
