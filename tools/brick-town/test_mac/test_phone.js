// [第 11 版] 手機 App 用同一份 BrickTown.html：App 放 window.__lgPhone = true
// → 觸控操作、文字換成手機的說法（不寫 Mac、不寫按鍵）、右上〔離開〕（先送小鎮進度、再送 close）
// node test_mac/test_phone.js [BrickTown.html 路徑]
const { chromium } = require('playwright');
const path = require('path');
const FILE = process.argv[2] || path.join(__dirname, '..', 'mac_out', 'BrickTown.html');
let pass = 0, fail = 0;
const check = (n, c, d) => { if (c) { pass++; console.log('PASS', n); } else { fail++; console.log('FAIL', n, JSON.stringify(d)); } };
const ROWS = [['a', '飲食', 1200, false], ['b', '飲食', 300, false], ['t1', '交通', 1000, false], ['h1', '飲食', 6000, true]];
const PHONE = { viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true, deviceScaleFactor: 1, timezoneId: 'Asia/Taipei' };
const MAC = { viewport: { width: 1280, height: 800 }, timezoneId: 'Asia/Taipei' };
async function openPage(b, phone) {
  const ctx = await b.newContext(phone ? PHONE : MAC);
  await ctx.addInitScript(ph => {
    window.__msgs = [];
    window.webkit = { messageHandlers: { lifegood: { postMessage: m => window.__msgs.push(JSON.parse(JSON.stringify(m))) } } };
    if (ph) window.__lgPhone = true;
  }, phone);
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
const sheetText = page => page.evaluate(() => { const s = document.querySelector('[data-testid=sheet]'); return s ? s.innerText : ''; });
const msgs = page => page.evaluate(() => window.__msgs.slice());
(async () => {
  const b = await chromium.launch({ args: ['--use-gl=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });

  // P0 電腦版（沒有 __lgPhone）：沒有〔離開〕，設定寫「這台 Mac」
  {
    const { ctx, page, errors } = await openPage(b, false);
    const leave = await page.locator('[data-testid=btn-leave]').count();
    await page.click('[data-testid=btn-settings]');
    const t = await sheetText(page);
    check('P0 Mac build without the phone flag: no leave button, settings say this Mac', leave === 0 && t.includes('這台 Mac') && t.includes('V 鍵'), { leave, t: t.slice(-120) });
    check('P0 no page errors', errors.length === 0, errors);
    await ctx.close();
  }

  const { ctx, page, errors, reqs } = await openPage(b, true);

  // P1 觸控模式、〔離開〕在右上那一排最上面、整個看得到、沒疊到別的按鈕
  const p1 = await page.evaluate(() => {
    const r = id => { const e = document.querySelector('[data-testid=' + id + ']'); if (!e || e.hidden) return null; const b = e.getBoundingClientRect(); return { x: b.x, y: b.y, w: b.width, h: b.height }; };
    const col = document.querySelector('#hud-tr .hud-btns');
    return { touch: document.documentElement.classList.contains('touch') || document.body.classList.contains('touch') || !!document.querySelector('.touch'),
      joy: r('joystick'), leave: r('btn-leave'), ledger: r('btn-ledger'), map: r('btn-map'), set: r('btn-settings'),
      first: col && col.firstElementChild && col.firstElementChild.dataset.testid, vw: innerWidth, vh: innerHeight };
  });
  const inView = q => q && q.x >= 0 && q.y >= 0 && q.x + q.w <= p1.vw && q.y + q.h <= p1.vh;
  const apart = (a, c) => a && c && (a.y + a.h <= c.y || c.y + c.h <= a.y || a.x + a.w <= c.x || c.x + c.w <= a.x);
  check('P1 phone: touch mode with joystick; leave button first in the top-right column, on screen, not overlapping',
    p1.touch && !!p1.joy && p1.first === 'btn-leave' && inView(p1.leave) && p1.leave.h >= 44 && apart(p1.leave, p1.ledger) && apart(p1.leave, p1.map) && apart(p1.leave, p1.set), p1);

  // P2 資料進來、可以存：蓋店 → 送 saveTown
  await page.evaluate(r => lgTown.setData({ v: 1, expenses: r, canSave: true }), ROWS);
  const p2 = await page.evaluate(() => brickTown.act('buildShop', 42, 'food', '巷口麵店'));
  await page.waitForTimeout(400);
  const s2 = (await msgs(page)).filter(m => m.type === 'saveTown');
  check('P2 bricks from App rows; building sends saveTown', p2 && p2.ok && s2.length >= 1 && s2[s2.length - 1].town.shops.some(x => x.name === '巷口麵店'), { p2, n: s2.length });

  // P3 設定：寫「這支手機」、跟電腦版分開；不寫 Mac、不寫按鍵；小遊戲按鈕在
  await page.tap('[data-testid=btn-settings]');
  const t3 = await sheetText(page);
  const tries = await page.locator('[data-testid^=try-]').count();
  check('P3 phone settings: this phone, separate from the Mac town, no Mac or key names, 4 mini-game buttons',
    t3.includes('這支手機') && t3.includes('跟電腦版的小鎮是分開的') && !/Mac|V 鍵|空白鍵|Esc/.test(t3) && tries === 4, { t3: t3.slice(-200), tries });
  await page.tap('[data-testid=sheet-close]');
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));

  // P4 家：走到門口、點右下按鈕 → 說明寫 App 的固定支出；〔打開固定支出〕→ openPage fixed
  await page.evaluate(() => brickTown.goToDoor('home'));
  await page.waitForSelector('[data-testid=action-btn]:not([hidden])');
  await page.tap('[data-testid=action-btn]');
  await page.waitForSelector('[data-testid=sheet]');
  const t4 = await sheetText(page);
  await page.tap('[data-testid=go-fixed]');
  await page.waitForTimeout(200);
  const m4 = (await msgs(page)).filter(m => m.type === 'openPage');
  check('P4 home door on phone: text points to the App, button sends openPage fixed', t4.includes('App 的固定支出') && !t4.includes('左邊') && m4.length && m4[m4.length - 1].page === 'fixed', { t4, m4 });

  // P5 郵局：寫〔看誰還欠我〕，不寫「左邊」
  await page.evaluate(() => brickTown.goToDoor('post'));
  await page.waitForSelector('[data-testid=action-btn]:not([hidden])');
  await page.tap('[data-testid=action-btn]');
  await page.waitForSelector('[data-testid=sheet]');
  const t5 = await sheetText(page);
  check('P5 post office on phone: points to the owed list in the App', t5.includes('〔看誰還欠我〕') && !t5.includes('左邊'), t5);
  await page.tap('[data-testid=sheet-close]');
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));

  // P6 小遊戲在手機：設定 → 保齡球館 → 走進去；點右下按鈕開始打；離開
  await page.tap('[data-testid=btn-settings]');
  await page.tap('[data-testid=try-bowling]');
  await page.waitForFunction(() => brickTown.getPlayer().inShop);
  await page.evaluate(() => brickTown.insideGo && brickTown.insideGo('lane0'));
  await page.waitForTimeout(300);
  const lane = await page.evaluate(() => { const b = document.querySelector('[data-testid=action-btn]'); return b && !b.hidden ? b.innerText : null; });
  if (lane) await page.tap('[data-testid=action-btn]');
  await page.waitForTimeout(500);
  const p6 = await page.evaluate(() => brickTown.getPlayer());
  check('P6 mini-game reachable by touch (venue button → lane → action button starts bowling)', p6.inShop && p6.mini === 'bowling', { lane, p6 });
  await page.evaluate(() => { brickTown.miniEnd && brickTown.miniEnd(); brickTown.leaveShop(); });
  await page.waitForTimeout(300);

  // P7 畫面上（HUD）沒有 Mac
  const hud = await page.evaluate(() => document.getElementById('hud').innerText);
  check('P7 HUD text has no Mac', !/Mac/.test(hud), hud.slice(0, 200));

  // P8〔離開〕：先送一份 saveTown（含位置），最後一則是 close
  await page.evaluate(() => brickTown.teleport(5, 7));
  await page.waitForTimeout(400);   // 傳送那一次排著的存檔先過
  // 真的走 1.5 秒（走路時每 3 秒才存一次位置），一停就按〔離開〕：送出去的要是現在的位置，不是走路一開始存的那個
  const start = await page.evaluate(() => brickTown.getPlayer());
  await page.keyboard.down('KeyW');
  await page.waitForTimeout(1500);
  await page.keyboard.up('KeyW');
  const want = await page.evaluate(() => brickTown.getPlayer());
  const before = (await msgs(page)).length;
  await page.tap('[data-testid=btn-leave]');
  await page.waitForTimeout(200);
  const after = (await msgs(page)).slice(before);
  const last = after[after.length - 1], prev = after[after.length - 2];
  check('P8 leave: flushes saveTown with the CURRENT position, then posts close',
    Math.hypot(want.x - start.x, want.z - start.z) > 1 &&
    last && last.type === 'close' && prev && prev.type === 'saveTown' && prev.town.player &&
    Math.hypot(prev.town.player.x - want.x, prev.town.player.z - want.z) < 0.3,
    { walked: Math.hypot(want.x - start.x, want.z - start.z), types: after.map(m => m.type), sent: prev && prev.town && prev.town.player, want: { x: want.x, z: want.z } });

  // P9 還不能存的時候〔離開〕只送 close
  await page.evaluate(r => lgTown.setData({ v: 1, expenses: r, canSave: false }), ROWS);
  const b9 = (await msgs(page)).length;
  await page.tap('[data-testid=btn-leave]');
  await page.waitForTimeout(200);
  const a9 = (await msgs(page)).slice(b9).map(m => m.type);
  check('P9 leave while saving is not allowed: only close', a9.length === 1 && a9[0] === 'close', a9);

  check('P10 no page errors, no network requests', errors.length === 0 && reqs.length === 0, { errors, reqs });
  await ctx.close(); await b.close();
  console.log(`\n${pass} passed, ${fail} failed`);
  process.exit(fail ? 1 : 0);
})();
