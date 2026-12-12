// [12/12] 稅務叫號：北牆的叫號燈（四位數）一號一號往上跳（平常 9 秒、手上有號碼時 3 秒）；門口左邊的抽號碼機可以抽一張（前面還有 3～5 位），叫到會提醒，到櫃台按一下辦好；
// 開著對話框時不跳；走出去就丟掉（不存）。工作室多了畫架下的防塵布、筆刷桶、草稿板、靠在南牆的三幅畫
// [12/13] 醫療也有叫號（藥櫃上面的叫號燈、門口左邊的抽號碼機，叫到去櫃台領藥）；KTV、餐廳補擺設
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
  L.check('Q1 tax office: queue sign shows four digits 0xxx (start depends on the shop), 抽號碼 label on the machine, ticket spot, feature queue',
    !!q1 && /^0\d{3}$/.test(q1.text) && q1.now >= 100 && q1.now < 180 && q.queue.now === start && other && other.now !== start && Array.isArray(q.ticket) && q.features.includes('queue') && q.signs.includes(q1.text) &&
    q.signs.filter(x => x === '抽號碼').length === 2,
    { q1, other, ticket: q.ticket, features: q.features });

  // Q2 平常 9 秒跳一號：8.5 秒還沒、9.5 秒跳了（叫號燈的字跟著換）
  await page.evaluate(() => brickTown.setSound(false));
  const a = await sim(8.5), b2 = await sim(1.0);
  texts.push(b2.queue.text);
  L.check('Q2 the number goes up by one every 9 s (sign text follows)', a.queue.now === start && b2.queue.now === start + 1 && b2.queue.text === String(start + 1).padStart(4, '0'), { a: a.queue, b: b2.queue });

  // Q3 聲音打開：每跳一號「叮咚」一聲；聲音關著：照樣跳、不出聲
  await page.evaluate(() => brickTown.setSound(true));
  const c0 = await page.evaluate(() => brickTown.sfxInfo().count);
  await sim(9.1);
  const s1 = await page.evaluate(() => brickTown.sfxInfo());
  await page.evaluate(() => brickTown.setSound(false));
  const c1 = await page.evaluate(() => brickTown.sfxInfo().count);
  const q3 = await sim(9.1);
  const c2 = await page.evaluate(() => brickTown.sfxInfo().count);
  const chimes = s1.log.filter(x => x.n === 'chime');
  L.check('Q3 sound on: one soft 叮咚 (chime, 0.3) per number without a ticket; sound off: still counts up, no sound',
    s1.count === c0 + 1 && chimes.length >= 1 && chimes[chimes.length - 1].v === 0.3 && !chimes[chimes.length - 1].k && s1.names.includes('chime') && q3.queue.now === start + 3 && c2 === c1,
    { c0, c1, c2, count: s1.count, chimes, now: q3.queue.now });

  // Q4a 從抽號碼機的東、北、西三面靠過去都有「抽號碼」；門口（西半邊）照舊是「走出店外」
  const faces = await page.evaluate(() => {
    const I = brickTown.inside(), hd = I.d / 2, tx = I.ticket[0] - 0.62, tz = I.ticket[1], out = {};
    const at = (k, x, z) => { brickTown.goInside([x, z]); const p = brickTown.getPlayer(); out[k] = { p: document.getElementById('prompt').textContent, x: +p.x.toFixed(2), z: +p.z.toFixed(2) }; };
    at('east', tx + 0.21 + 0.4, tz); at('north', tx, tz - 0.18 - 0.4); at('west', tx - 0.21 - 0.4, tz); at('door', -0.65, hd - 0.45); at('door2', -0.75, hd - 0.6);
    return out;
  });
  L.check('Q4a 抽號碼 from the east, north and west faces; the west half of the doorway still says 走出店外',
    faces.east.p.includes('抽號碼') && faces.north.p.includes('抽號碼') && faces.west.p.includes('抽號碼') && faces.door.p.includes('走出店外') && faces.door2.p.includes('走出店外'), faces);

  // Q4 站到抽號碼機前面：提示寫抽號碼；按空白鍵 → 抽到「0xxx 號」，前面還有 3～5 位；再按一次只說一次號碼，不會再抽
  await page.evaluate(() => brickTown.setSound(true));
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
  const f0 = await sim(2.9), f1 = await sim(0.2);
  let called = null, tCalled = 0;
  for (let k = 0; k < 40 && !called; k++) { const r = await sim(0.5); tCalled += 0.5; if (r.queue.called != null) called = r.queue; }
  const t5 = await toasts();
  const log5 = await page.evaluate(() => brickTown.sfxInfo().log.filter(x => x.n === 'chime'));
  texts.push(...t5);
  L.check('Q5 with a ticket the number moves every 3 s (0.8 chime); when it is yours: 叮咚叮 (call) + 輪到 0xxx 號了・請到櫃台, ticket cleared',
    f0.queue.now === n0 && f1.queue.now === n0 + 1 && called && called.called === mine && called.mine == null && called.now === mine &&
    t5.some(x => x.includes('輪到 ' + String(mine).padStart(4, '0') + ' 號了') && x.includes('請到櫃台')) &&
    log5.some(x => x.v === 0.8 && !x.k) && log5[log5.length - 1].k === 'call',
    { n0, f0: f0.queue.now, f1: f1.queue, called, tCalled, t5, log5: log5.slice(-4) });

  // Q5b 叫到之後到櫃台：提示「到櫃台辦事（0xxx 號）」；按一下「0xxx 號辦好了」；之後櫃台回到平常的樣子
  await page.evaluate(() => { for (const t of document.querySelectorAll('[data-testid=toast]')) t.remove(); });
  await page.evaluate(() => brickTown.goInside('counter'));
  const p5b = await prompt(), a5b = await page.evaluate(() => document.getElementById('action-btn').textContent);
  await page.keyboard.press('Space');
  await page.waitForTimeout(100);
  // 按完之後的提示：直接算（不等下一格畫面重畫，慢的機器上才不會讀到舊的）
  const t5b = await toasts(), q5b = (await inside()).queue, p5c = await page.evaluate(() => (brickTown.target() || {}).prompt || '');
  texts.push(p5b, ...t5b);
  L.check('Q5b after being called the counter says 到櫃台辦事（0xxx 號）; Space → 0xxx 號辦好了; then the counter is back to normal',
    p5b.includes('到櫃台辦事（' + String(mine).padStart(4, '0') + ' 號）') && a5b === '辦事' && t5b.some(x => x.includes(String(mine).padStart(4, '0') + ' 號辦好了')) && q5b.called == null && !p5c.includes('辦事'),
    { p5b, a5b, t5b, q5b, p5c });
  await page.evaluate(() => brickTown.setSound(false));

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

  // Q8 別的店沒有叫號（insideSim 不會出錯；12/13 起醫療也有，改用餐廳）；三種大小的稅務都有抽號碼機、而且從門口走得到
  await page.evaluate(() => brickTown.previewInside({ cat: 'food', size: 2, name: '小餐館' }));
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
    const west = await page.evaluate(() => { const S = brickTown.debugInsideCols(), hw = S.room.w / 2; return S.cols.some(c => Math.abs(c.minx + hw) < 1e-6 && Math.abs(c.maxx - (-hw + 0.3)) < 1e-6 && c.minz > 1.5); });
    const okC = await page.evaluate(() => brickTown.goInside('counter'));
    const pc = await prompt();
    studio.push({ size, feats: r.features, okC, pc, west });
    if (size === 2) {
      await page.evaluate(() => brickTown.goInside('entry'));
      await page.waitForTimeout(200);
      await page.screenshot({ path: SHOT('studio_props') });
    }
  }
  L.check('Q9 workshop has the new props (studioProps; canvases against the west wall south of the bench) at all sizes and the counter is still there', studio.every(x => x.feats.includes('studioProps') && x.feats.includes('workbench') && x.west && x.okC && x.pc.includes('櫃台')), studio);

  // M1 醫療：三種大小都有叫號燈（四位數，每間從自己的號碼開始）、兩面「抽號碼」、抽號碼機走得到；病床還在
  const med = [];
  for (const size of [1, 2, 3]) {
    await page.evaluate(s => brickTown.previewInside({ cat: 'medical', size: s, name: '小診所', id: 'med-' + s }) && brickTown.insideFreeze(true), size);
    const r = await inside();
    const ok = await page.evaluate(() => brickTown.goInside('ticket'));
    const pr = await prompt();
    med.push({ size, text: r.queue && r.queue.text, ticket: r.ticket, labels: r.signs.filter(x => x === '抽號碼').length, feats: r.features, ok, pr });
  }
  L.check('M1 medical (all sizes): queue sign with four digits, two 抽號碼 labels, a reachable ticket machine; the beds are still there',
    med.every(x => /^0\d{3}$/.test(x.text || '') && x.ticket && x.labels === 2 && x.feats.includes('queue') && x.feats.includes('beds') && x.ok && x.pr.includes('抽號碼')), med);

  // M2 醫療叫號：抽號碼 → 叫到「輪到 0xxx 號了・請到櫃台領藥」→ 櫃台「到櫃台領藥（0xxx 號）」→ 按一下「0xxx 號領好藥了・保重身體」→ 櫃台回到平常
  await page.evaluate(() => brickTown.previewInside({ cat: 'medical', size: 1, name: '小診所', id: 'med-flow' }) && brickTown.insideFreeze(true));
  await page.evaluate(() => { for (const t of document.querySelectorAll('[data-testid=toast]')) t.remove(); brickTown.goInside('ticket'); });
  await page.click('canvas');
  await page.keyboard.press('Space');
  await page.waitForTimeout(100);
  const mMine = (await inside()).queue.mine;
  let mCalled = null;
  for (let k = 0; k < 40 && !mCalled; k++) { const r = await sim(0.5); if (r.queue.called != null) mCalled = r.queue; }
  const mt1 = await toasts();
  await page.evaluate(() => { for (const t of document.querySelectorAll('[data-testid=toast]')) t.remove(); brickTown.goInside('counter'); });
  const mp = await prompt(), ma = await page.evaluate(() => document.getElementById('action-btn').textContent);
  await page.keyboard.press('Space');
  await page.waitForTimeout(100);
  const mt2 = await toasts(), mq = (await inside()).queue, mp2 = await page.evaluate(() => (brickTown.target() || {}).prompt || '');
  const pad = n => String(n).padStart(4, '0');
  texts.push(mp, mp2, ...mt1, ...mt2);
  L.check('M2 medical: take a number → 輪到 0xxx 號了・請到櫃台領藥 → counter 到櫃台領藥（0xxx 號）(button 領藥) → 0xxx 號領好藥了・保重身體 → counter back to normal',
    mMine != null && mCalled && mCalled.called === mMine && mt1.some(x => x.includes('輪到 ' + pad(mMine) + ' 號了') && x.includes('請到櫃台領藥')) &&
    mp.includes('到櫃台領藥（' + pad(mMine) + ' 號）') && ma === '領藥' && mt2.some(x => x.includes(pad(mMine) + ' 號領好藥了') && x.includes('保重身體')) && mq.called == null && !mp2.includes('領藥'),
    { mMine, mCalled, mt1, mp, ma, mt2, mp2 });
  await page.evaluate(() => brickTown.goInside('ticket'));
  await page.waitForTimeout(200);
  await page.screenshot({ path: SHOT('medical_queue') });

  // M3 KTV、餐廳補擺設（ktvProps、tableware）：三種大小都在，櫃台、出口照樣走得到
  const props = [];
  for (const [cat, kind, feat, name] of [['friends', 'ktv', 'ktvProps', '好友 KTV'], ['food', null, 'tableware', '小餐館']]) for (const size of [1, 2, 3]) {
    await page.evaluate(([c, k, s, n]) => brickTown.previewInside(Object.assign({ cat: c, size: s, name: n }, k ? { kind: k } : {})), [cat, kind, size, name]);
    const r = await inside();
    // 餐廳的今日推薦立牌擋得住人（擺設裡唯一新的實心東西）
    const board = cat !== 'food' ? true : await page.evaluate(() => { const S = brickTown.debugInsideCols(), hd = S.room.d / 2, near = (a, b) => Math.abs(a - b) < 1e-6;
      return S.cols.some(c => near(c.minx, 1.27) && near(c.maxx, 1.83) && near(c.minz, hd - 1.08) && near(c.maxz, hd - 0.82)); });
    const okC = await page.evaluate(() => brickTown.goInside('counter'));
    const pc = await prompt();
    const okE = await page.evaluate(() => brickTown.goInside('exit'));
    const pe2 = await prompt();
    props.push({ cat, size, feats: r.features, board, okC, pc, okE, pe2 });
    if (size === 2) { await page.evaluate(() => brickTown.goInside('entry')); await page.waitForTimeout(200); await page.screenshot({ path: SHOT(cat === 'food' ? 'food_props' : 'ktv_props') }); }
  }
  L.check('M3 KTV and restaurant props at every size (ktvProps / tableware; the specials board is solid); counter and exit still reachable', props.every(x => x.feats.includes(x.cat === 'food' ? 'tableware' : 'ktvProps') && x.board && x.okC && x.pc.includes('櫃台') && x.okE && x.pe2.includes('走出店外')), props);

  // 截圖：稅務的叫號燈、抽號碼機
  await page.evaluate(() => brickTown.previewInside({ cat: 'tax', size: 2, name: '稅務小站', id: 'tax-a' }));
  await page.evaluate(() => brickTown.goInside('ticket'));
  await page.waitForTimeout(200);
  await page.screenshot({ path: SHOT('tax_queue') });

  const pe = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  const bad = BANNED.filter(w => texts.join('\n').includes(w));
  L.check('Q10 no page errors, no banned words', pe.length === 0 && bad.length === 0, { pe, bad, texts });
  await ctx.close();

  // Q12 真的時間（不快轉、不停住）、而且打開「減少動態效果」：抽了號碼之後號碼自己會跳（叫號燈不算動畫）
  ({ ctx, page, errors } = await L.open(b, url, { viewport: { width: 1280, height: 800 }, reducedMotion: 'reduce' }));
  await L.closeIntro(page);
  await page.evaluate(() => { brickTown.previewInside({ cat: 'tax', size: 1, name: '稅務小站', id: 'tax-a' }); brickTown.goInside('ticket'); });
  await page.click('canvas');
  await page.keyboard.press('Space');
  const n12 = await page.evaluate(() => brickTown.inside().queue.now);
  const moved = await page.waitForFunction(n => brickTown.inside().queue.now > n, n12, { timeout: 20000 }).then(() => true, () => false);
  const rm12 = await page.evaluate(() => document.documentElement.classList.contains('reduce-motion'));
  L.check('Q12 with reduce-motion on and the real clock, the number moves by itself', moved && rm12, { moved, rm12, n12 });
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
