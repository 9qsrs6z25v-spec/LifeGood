// [12/12] 稅務叫號：北牆的叫號燈一號一號往上跳（平常 9 秒、手上有號碼時 3 秒）；門口左邊的抽號碼機可以抽一張（前面還有 3～5 位），叫到會提醒；
// 開著對話框時不跳；走出去就丟掉（不存）。工作室多了畫架下的防塵布、筆刷桶、草稿板、靠在南牆的三幅畫
// node test/test_queue.js（MAC=1 跑電腦版的檔）
const L = require('../test_lib.js');
const path = require('path');
const SHOT = n => path.join(L.DIR, 'shots', 'inside', n + '.png');
require('fs').mkdirSync(path.join(L.DIR, 'shots', 'inside'), { recursive: true });
const BANNED = ['失敗', '斷了', '可惜', '扣分', '降級', '落後', '排名', '贏過', '解鎖', '限時', '購買', '升級方案', '還沒做到', '比去年', '最好的一年', '升級', 'NT$'];
(async () => {
  const { server, url } = await L.startServer();
  const b = await L.launch();
  let { ctx, page, errors } = await L.open(b, url, { viewport: { width: 1280, height: 800 } });
  await L.closeIntro(page);
  const texts = [];
  const inside = () => page.evaluate(() => brickTown.inside());
  const sim = s => page.evaluate(x => brickTown.insideSim(x), s);
  const toasts = () => page.evaluate(() => [...document.querySelectorAll('[data-testid=toast]')].map(t => t.textContent));
  const prompt = () => page.evaluate(() => document.getElementById('prompt').textContent);

  // Q1 稅務：叫號燈寫「請 0xxx 號」（每間店從自己的號碼開始）；有抽號碼機
  await page.evaluate(() => brickTown.previewInside({ cat: 'tax', size: 1, name: '稅務小站', id: 'tax-a' }) && brickTown.insideFreeze(true));
  let q = await inside();
  const q1 = q.queue, start = q1 && q1.now;
  await page.evaluate(() => brickTown.previewInside({ cat: 'tax', size: 1, name: '稅務小站', id: 'tax-b' }) && brickTown.insideFreeze(true));
  const other = (await inside()).queue;
  await page.evaluate(() => brickTown.previewInside({ cat: 'tax', size: 1, name: '稅務小站', id: 'tax-a' }) && brickTown.insideFreeze(true));
  q = await inside();
  texts.push(q1 && q1.text);
  L.check('Q1 tax office: queue sign reads 請 0xxx 號 (start depends on the shop), ticket machine spot, feature queue',
    !!q1 && /^請 0\d{3} 號$/.test(q1.text) && q1.now >= 100 && q1.now < 180 && q.queue.now === start && other && other.now !== undefined && Array.isArray(q.ticket) && q.features.includes('queue') && q.signs.includes(q1.text),
    { q1, other, ticket: q.ticket, features: q.features });

  // Q2 平常 9 秒跳一號：8.5 秒還沒、9.5 秒跳了（叫號燈的字跟著換）
  await page.evaluate(() => brickTown.setSound(false));
  const a = await sim(8.5), b2 = await sim(1.0);
  texts.push(b2.queue.text);
  L.check('Q2 the number goes up by one every 9 s (sign text follows)', a.queue.now === start && b2.queue.now === start + 1 && b2.queue.text === '請 ' + String(start + 1).padStart(4, '0') + ' 號', { a: a.queue, b: b2.queue });

  // Q3 聲音打開：每跳一號「叮咚」一聲；聲音關著：照樣跳、不出聲
  await page.evaluate(() => brickTown.setSound(true));
  const c0 = await page.evaluate(() => brickTown.sfxInfo().count);
  await sim(9.1);
  const s1 = await page.evaluate(() => brickTown.sfxInfo());
  await page.evaluate(() => brickTown.setSound(false));
  const c1 = await page.evaluate(() => brickTown.sfxInfo().count);
  const q3 = await sim(9.1);
  const c2 = await page.evaluate(() => brickTown.sfxInfo().count);
  const chimes = s1.log.filter(x => x.n === 'chime').length;
  L.check('Q3 sound on: one 叮咚 (chime) per number; sound off: still counts up, no sound', s1.count === c0 + 1 && chimes >= 1 && s1.names.includes('chime') && q3.queue.now === start + 3 && c2 === c1, { c0, c1, c2, count: s1.count, chimes, now: q3.queue.now });

  // Q4 站到抽號碼機前面：提示寫抽號碼；按空白鍵 → 抽到「0xxx 號」，前面還有 3～5 位；再按一次只說一次號碼，不會再抽
  await page.evaluate(() => brickTown.goInside('ticket'));
  await page.click('canvas');
  const p4 = await prompt();
  await page.keyboard.press('Space');
  await page.waitForTimeout(100);
  const t4 = await toasts();
  q = await inside();
  const mine = q.queue.mine, ahead = mine - q.queue.now;
  const p4b = await prompt();
  await page.keyboard.press('Space');
  await page.waitForTimeout(100);
  const t4b = await toasts();
  const q4b = (await inside()).queue;
  texts.push(p4, p4b, ...t4, ...t4b);
  L.check('Q4 at the ticket machine: prompt 抽號碼; Space → 抽到 0xxx 號・前面還有 N 位 (3–5); again → just repeats the number',
    p4.includes('抽號碼') && mine != null && ahead >= 3 && ahead <= 5 && t4.some(x => x.includes('抽到 ' + String(mine).padStart(4, '0') + ' 號') && x.includes('前面還有 ' + ahead + ' 位')) &&
    p4b.includes(String(mine).padStart(4, '0')) && q4b.mine === mine && t4b.some(x => x.includes('你的號碼是 ' + String(mine).padStart(4, '0'))),
    { p4, p4b, t4, t4b, mine, ahead });

  // Q5 手上有號碼時 3 秒跳一號；叫到時提醒「輪到 0xxx 號了・請到櫃台」，號碼收回去
  await page.evaluate(() => { for (const t of document.querySelectorAll('[data-testid=toast]')) t.remove(); });
  const n0 = (await inside()).queue.now;
  const f1 = await sim(3.1);
  let called = null, tCalled = 0;
  for (let k = 0; k < 40 && !called; k++) { const r = await sim(0.5); tCalled += 0.5; if (r.queue.called != null) called = r.queue; }
  const t5 = await toasts();
  texts.push(...t5);
  L.check('Q5 with a ticket the number moves every 3 s; when it is yours: 輪到 0xxx 號了・請到櫃台, ticket cleared',
    f1.queue.now === n0 + 1 && called && called.called === mine && called.mine == null && called.now === mine && t5.some(x => x.includes('輪到 ' + String(mine).padStart(4, '0') + ' 號了') && x.includes('請到櫃台')),
    { n0, f1: f1.queue, called, tCalled, t5 });

  // Q6 開著對話框（地圖）的時候不跳
  const before6 = (await inside()).queue.now;
  await page.keyboard.press('KeyM');
  await page.waitForTimeout(150);
  const open6 = await page.evaluate(() => !!document.querySelector('[data-testid=sheet]'));
  const q6 = await sim(20);
  await page.keyboard.press('Escape');
  await page.waitForTimeout(150);
  L.check('Q6 a dialog open → the queue waits', open6 && q6.queue.now === before6, { open6, before6, now: q6.queue.now });

  // Q7 走出去再進來：號碼回到這間店的起點、手上沒有號碼；存檔裡沒有叫號
  await page.evaluate(() => brickTown.goInside('ticket'));
  await page.keyboard.press('Space');
  await page.waitForTimeout(80);
  const had = (await inside()).queue.mine;
  await page.evaluate(() => brickTown.leaveShop());
  await page.evaluate(() => brickTown.previewInside({ cat: 'tax', size: 1, name: '稅務小站', id: 'tax-a' }) && brickTown.insideFreeze(true));
  const q7 = (await inside()).queue;
  const saved = await page.evaluate(() => JSON.stringify(brickTown.getState()));
  L.check('Q7 leaving drops the ticket; coming back starts again; nothing saved', had != null && q7.mine == null && q7.now === start && !/queue|ticket|請 0/.test(saved), { had, q7 });

  // Q8 別的店沒有叫號（insideSim 不會出錯）；三種大小的稅務都有抽號碼機、而且從門口走得到
  await page.evaluate(() => brickTown.previewInside({ cat: 'medical', size: 2, name: '小診所' }));
  const q8 = await sim(30);
  const reach = [];
  for (const size of [1, 2, 3]) {
    await page.evaluate(s => brickTown.previewInside({ cat: 'tax', size: s, name: '稅務小站' }), size);
    const r = await inside();
    const ok = await page.evaluate(() => brickTown.goInside('ticket'));
    const pr = await prompt();
    reach.push({ size, ok, ticket: r.ticket, prompt: pr, cols: r.colliders });
  }
  L.check('Q8 other shops have no queue; every tax size has a reachable ticket spot with the 抽號碼 prompt', q8.queue === null && q8.ticket === null && reach.every(x => x.ok && x.ticket && x.prompt.includes('抽號碼')), { q8: q8.queue, reach });

  // Q9 工作室：畫架下的防塵布、筆刷桶、草稿板、三幅畫（feature studioProps）；三種大小都還走得到櫃台、出口
  const studio = [];
  for (const size of [1, 2, 3]) {
    await page.evaluate(s => brickTown.previewInside({ cat: 'other', size: s, name: '小工作室' }), size);
    const r = await inside();
    const okC = await page.evaluate(() => brickTown.goInside('counter'));
    const pc = await prompt();
    studio.push({ size, feats: r.features, okC, pc });
    if (size === 2) {
      await page.evaluate(() => brickTown.goInside('entry'));
      await page.waitForTimeout(200);
      await page.screenshot({ path: SHOT('studio_props') });
    }
  }
  L.check('Q9 workshop has the new props (studioProps) at all sizes and the counter is still there', studio.every(x => x.feats.includes('studioProps') && x.feats.includes('workbench') && x.okC && x.pc.includes('櫃台')), studio);

  // 截圖：稅務的叫號燈、抽號碼機
  await page.evaluate(() => brickTown.previewInside({ cat: 'tax', size: 2, name: '稅務小站', id: 'tax-a' }));
  await page.evaluate(() => brickTown.goInside('ticket'));
  await page.waitForTimeout(200);
  await page.screenshot({ path: SHOT('tax_queue') });

  const pe = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  const bad = BANNED.filter(w => texts.join('\n').includes(w));
  L.check('Q10 no page errors, no banned words', pe.length === 0 && bad.length === 0, { pe, bad, texts });
  await ctx.close();

  // Q11 手機：站到抽號碼機前面，右下按鈕寫「抽號碼」，點一下抽到
  const { devices } = require('playwright');
  ({ ctx, page, errors } = await L.open(b, url, Object.assign({}, devices['iPhone 13'])));
  await L.closeIntro(page);
  await page.evaluate(() => { brickTown.previewInside({ cat: 'tax', size: 1, name: '稅務小站', id: 'tax-a' }); brickTown.insideFreeze(true); brickTown.goInside('ticket'); });
  await page.waitForTimeout(300);
  const act = await page.evaluate(() => { const a = document.getElementById('action-btn'); return a && !a.hidden ? a.textContent : null; });
  await page.locator('#action-btn').tap();
  await page.waitForTimeout(150);
  const q11 = await page.evaluate(() => brickTown.inside().queue);
  const pe11 = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  L.check('Q11 phone: action button says 抽號碼 and a tap takes a number', act === '抽號碼' && q11.mine != null && pe11.length === 0, { act, q11, pe11 });
  await ctx.close();
  await b.close(); server.close();
  const r = L.summary();
  process.exit(r.fails ? 1 : 0);
})();
