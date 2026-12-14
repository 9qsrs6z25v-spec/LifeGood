// 共用：本機伺服器、開頁面（three 走本機 route、Google Fonts 擋掉）
const { chromium } = require('playwright');
const fs = require('fs'), http = require('http'), path = require('path');
const DIR = __dirname;
// MAC=1：拿電腦版組出來的 BrickTown.html 跑同一套測試（假的 App 訊息通道）
const MAC = !!process.env.MAC;
const PAGE = MAC ? path.join(DIR, 'mac_out', 'BrickTown.html') : path.join(DIR, 'town.html');
const THREE_JS = path.join(DIR, 'node/node_modules/three/build/three.min.js');
// [12/15] 頁面比 src/ 裡最新的檔還舊＝忘了重組（電腦版的檔現在是唯一出貨的，跑到舊的會以為新程式有問題、或把舊的放進 App）
function checkFresh() {
  const newest = Math.max(...fs.readdirSync(path.join(DIR, 'src')).map(f => fs.statSync(path.join(DIR, 'src', f)).mtimeMs));
  if (fs.statSync(PAGE).mtimeMs + 1 < newest) throw new Error((MAC ? 'mac_out/BrickTown.html' : 'town.html') + ' is older than src/: run ' + (MAC ? 'python3 build_mac.py' : 'bash build.sh') + ' first');
}
function writeHarness() {
  checkFresh();
  fs.writeFileSync(path.join(DIR, 'harness.html'), MAC ? fs.readFileSync(PAGE, 'utf8')
    : '<!doctype html><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1">' + fs.readFileSync(PAGE, 'utf8'));
}
function startServer() {
  writeHarness();
  return new Promise(res => {
    const server = http.createServer((q, s) => {
      const f = path.join(DIR, decodeURIComponent(q.url.split('?')[0]));
      if (!f.startsWith(DIR) || !fs.existsSync(f) || fs.statSync(f).isDirectory()) { s.writeHead(404); return s.end(); }
      s.writeHead(200, { 'content-type': 'text/html; charset=utf-8' }); fs.createReadStream(f).pipe(s);
    }).listen(0, '127.0.0.1', () => res({ server, url: `http://127.0.0.1:${server.address().port}/harness.html` }));
  });
}
async function launch() {
  return chromium.launch({ args: ['--use-gl=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });
}
async function open(browser, url, ctxOpts = {}, o = {}) {
  const ctx = await browser.newContext({ viewport: { width: 1280, height: 800 }, timezoneId: 'Asia/Taipei', ...ctxOpts });
  if (MAC) await ctx.addInitScript(() => { window.__msgs = []; window.webkit = { messageHandlers: { lifegood: { postMessage: m => window.__msgs.push(JSON.parse(JSON.stringify(m))) } } }; });
  if (o.init) await ctx.addInitScript(o.init, o.initArg);
  const page = await ctx.newPage();
  const errors = [], logs = [];
  page.on('pageerror', e => errors.push(String(e)));
  page.on('console', m => { if (m.type() === 'error') errors.push('console.error: ' + m.text()); else logs.push(m.text()); });
  page.on('dialog', d => { errors.push('native dialog: ' + d.type()); d.dismiss(); });
  await page.route('https://cdn.jsdelivr.net/npm/three@0.149.0/**', r => r.fulfill({ path: THREE_JS, contentType: 'application/javascript' }));
  await page.route(/fonts\.(googleapis|gstatic)\.com/, r => r.abort());
  if (o.before) await o.before(page);
  await page.goto(url);
  await page.waitForFunction(() => document.body.dataset.townReady === '1', null, { timeout: 30000 });
  // swiftshader 只有幾 fps：鎖住畫質，不讓自動調低畫質關掉陰影、雲、外圈地形（截圖才有代表性）；測自動調低的測試帶 o.autoQuality
  if (!o.autoQuality) await page.evaluate(() => { if (window.brickTown && typeof brickTown.debugQuality === 'function') brickTown.debugQuality('keep'); });
  return { ctx, page, errors, logs };
}
async function closeIntro(page) {
  const b = page.locator('[data-testid=intro-start]');
  if (await b.count()) await b.click();
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));
}
let fails = 0, passes = 0;
const results = [];
function check(name, cond, detail) {
  if (cond) { passes++; results.push('PASS ' + name); console.log('PASS', name); }
  else { fails++; results.push('FAIL ' + name + (detail !== undefined ? ' :: ' + JSON.stringify(detail) : '')); console.log('FAIL', name, detail !== undefined ? JSON.stringify(detail) : ''); }
}
function summary() { console.log(`\n${passes} passed, ${fails} failed`); return { passes, fails, results }; }
const sleep = ms => new Promise(r => setTimeout(r, ms));
module.exports = { DIR, PAGE, MAC, startServer, launch, open, closeIntro, check, summary, sleep, writeHarness };
