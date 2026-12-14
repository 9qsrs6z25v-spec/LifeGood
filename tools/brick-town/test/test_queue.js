// [12/12] 稅務叫號：北牆的叫號燈（四位數）一號一號往上跳（平常 9 秒、手上有號碼時 3 秒）；門口左邊的抽號碼機可以抽一張（前面還有 3～5 位），叫到會提醒，到櫃台按一下辦好；
// 開著對話框時不跳；走出去就丟掉（不存）。工作室多了畫架下的防塵布、筆刷桶、草稿板、靠在南牆的三幅畫
// [12/13] 醫療也有叫號（藥櫃上面的叫號燈、門口左邊的抽號碼機，叫到去櫃台領藥）；KTV、餐廳補擺設
// [12/14] 理財小站也有叫號（叫到到櫃台辦理）；書店、雜貨店補擺設
// node test/test_queue.js（MAC=1 跑電腦版的檔）
const L = require('../test_lib.js');
const path = require('path');
const SHOT = n => path.join(L.DIR, 'shots', 'inside', n + '.png');
require('fs').mkdirSync(path.join(L.DIR, 'shots', 'inside'), { recursive: true });
// [12/15] 走路檢查（F2、M3 共用；整個丟進頁面裡跑）：centers＝新擺設實心方塊裡的一點（找包住它、而且不大 < 1.5 m 的那塊）
//   5 cm 的格子、八個方向；主角跟遊戲 pushOut 一樣是圓的，半徑少算 2 cm 當格子的誤差。回傳：
//   solid 每一點都找得到實心方塊；worst 從門口走到站得開的地方（離東西 0.4 m 以上）跟拿掉新擺設比最多多繞幾公尺；lost 被圍起來走不到的空地（m²）；
//   tight 新擺設跟別的東西（牆除外；兩個新擺設之間也算）0.55～0.75 m 的縫（主角 0.70 m 寬，這種縫看畫面快慢有時卡住）；counter、exit 從門口真的走得到；
//   lostAll [12/15] 被圍起來走不到的空地，連貼著東西的窄地方也算（lost 只算站得開的，小角落會漏掉）
const walkStats = centers => {
  const S = brickTown.debugInsideCols(), R = S.room, hw = R.w / 2, hd = R.d / 2, pr = S.r, st = 0.05;
  const own = centers.map(([x, z]) => S.cols.find(k => k.minx < x && x < k.maxx && k.minz < z && z < k.maxz && k.maxx - k.minx < 1.5 && k.maxz - k.minz < 1.5) || null);
  const ownSet = new Set(own.filter(Boolean));
  const nx = Math.round(R.w / st), nz = Math.round(R.d / st), N = (nx + 1) * (nz + 1);
  const d2 = (k, x, z) => { const dx = Math.max(k.minx - x, 0, x - k.maxx), dz = Math.max(k.minz - z, 0, z - k.maxz); return dx * dx + dz * dz; };
  const re = pr - 0.02;
  const grid = cols => { const F = new Uint8Array(N); for (let i = 0; i <= nx; i++) for (let j = 0; j <= nz; j++) { const x = -hw + i * st, z = -hd + j * st; F[i * (nz + 1) + j] = cols.some(k => d2(k, x, z) < re * re) ? 0 : 1; } return F; };
  const bfs = F => {
    const D = new Int32Array(N).fill(-1), s0 = Math.round(hw / st) * (nz + 1) + Math.round((2 * hd - 1.6) / st);
    if (!F[s0]) return D;
    const q = [s0]; D[s0] = 0;
    for (let h = 0; h < q.length; h++) {
      const v = q[h], i = (v / (nz + 1)) | 0, j = v % (nz + 1);
      for (const [a, b] of [[1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [1, -1], [-1, 1], [-1, -1]]) { const ii = i + a, jj = j + b; if (ii < 0 || jj < 0 || ii > nx || jj > nz) continue; const w = ii * (nz + 1) + jj; if (!F[w] || D[w] >= 0) continue; D[w] = D[v] + 1; q.push(w); }
    }
    return D;
  };
  const Fa = grid(S.cols), Da = bfs(Fa), Db = bfs(grid(S.cols.filter(k => !ownSet.has(k))));
  let worst = 0, lost = 0, lostAll = 0;
  for (let i = 0; i <= nx; i++) for (let j = 0; j <= nz; j++) {
    const v = i * (nz + 1) + j, x = -hw + i * st, z = -hd + j * st;
    if (Db[v] < 0 || !Fa[v]) continue;
    const roomy = !S.cols.some(k => d2(k, x, z) < 0.16);
    if (Da[v] < 0) { lostAll += st * st; if (roomy) lost += st * st; continue; }
    if (roomy) worst = Math.max(worst, (Da[v] - Db[v]) * st);
  }
  const isWall = k => k.maxx - k.minx >= R.w || k.maxz - k.minz >= R.d;
  const gap = (a, b) => Math.hypot(Math.max(0, a.minx - b.maxx, b.minx - a.maxx), Math.max(0, a.minz - b.maxz, b.minz - a.maxz));
  const tight = [];
  const ownL = [...ownSet];
  for (const a of ownL) for (const b of S.cols) {
    if (b === a || isWall(b) || (ownSet.has(b) && ownL.indexOf(b) < ownL.indexOf(a))) continue;   // 兩個新擺設之間只量一次
    const g = gap(a, b); if (g > 0.55 && g < 0.75) tight.push(+g.toFixed(3));
  }
  const reach = (x, z) => { for (let a = -2; a <= 2; a++) for (let c = -2; c <= 2; c++) { const i = Math.round((x + hw) / st) + a, j = Math.round((z + hd) / st) + c; if (i >= 0 && j >= 0 && i <= nx && j <= nz && Da[i * (nz + 1) + j] >= 0) return true; } return false; };
  return { solid: own.every(Boolean), worst: +worst.toFixed(2), lost: +lost.toFixed(3), lostAll: +lostAll.toFixed(3), tight, counter: S.counter ? reach(S.counter[0], S.counter[1]) : null, exit: reach(S.exit[0], S.exit[1] - 0.2), hd, hw };
};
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

  // M3 KTV、餐廳補擺設（ktvProps、tableware）：三種大小都在；[12/15] 櫃台、出口從門口真的走得到（walkStats；以前用 goInside 瞬移、擋住了也看不出來），
  //   餐廳的今日推薦立牌是實心的、不會讓人多繞、旁邊沒有卡人的縫
  const props = [];
  for (const [cat, kind, feat, name] of [['friends', 'ktv', 'ktvProps', '好友 KTV'], ['food', null, 'tableware', '小餐館']]) for (const size of [1, 2, 3]) {
    await page.evaluate(([c, k, s, n]) => brickTown.previewInside(Object.assign({ cat: c, size: s, name: n }, k ? { kind: k } : {})), [cat, kind, size, name]);
    const r = await inside();
    // 餐廳的今日推薦立牌（擺設裡唯一新的實心東西，(1.55, hd − 0.95)）；KTV 的新擺設都不擋路
    const g = await page.evaluate(walkStats, cat === 'food' ? [[1.55, r.d / 2 - 0.95]] : []);
    props.push({ cat, size, feats: r.features, g });
    if (size === 2) { await page.evaluate(() => brickTown.goInside('entry')); await page.waitForTimeout(200); await page.screenshot({ path: SHOT(cat === 'food' ? 'food_props' : 'ktv_props') }); }
  }
  L.check('M3 KTV and restaurant props at every size (ktvProps / tableware; the specials board is solid); walking from the entry reaches the counter and the exit, at most 1.5 m extra to any roomy spot, no walled-off floor, no 0.55-0.75 m slits',
    props.every(x => x.feats.includes(x.cat === 'food' ? 'tableware' : 'ktvProps') && x.g.solid && x.g.counter && x.g.exit && x.g.worst <= 1.5 && x.g.lost <= 0.3 && x.g.lostAll <= 0.05 && x.g.tight.length === 0), props.map(x => ({ cat: x.cat, size: x.size, g: x.g })));

  // F1 理財小站：三種大小都有叫號燈（北牆、店名招牌左邊 x −2.4，不碰到店名招牌）、兩面「抽號碼」；抽號碼機前面那一點是空的
  //   （goInside 剛好站在那裡、沒被推開；從門口真的走得到是 test_reach R1 在看）；
  //   叫到「請到櫃台辦理」→ 櫃台「到櫃台辦理（0xxx 號）」(按鈕 辦理) →「0xxx 號辦好了・謝謝你耐心等候」
  const signAt = (r, role) => (r.signsAt || []).filter(x => x.role === role);
  // [12/15] 牌子真的看得到多少（在畫面裡、沒被按鈕蓋住、沒被東西擋住；Q13 同一套），是不是跟店名招牌掛在同一面牆
  const signSeen = role => {
    const T = window.THREE, sc = brickTown.debugScene().scene, canvas = document.getElementById('scene');
    let cam = null, sign = null, name = null;
    sc.traverse(o => { if (o.isCamera && !cam) cam = o; if (o.isMesh && o.userData.signRole === role) sign = o; if (o.isMesh && o.userData.signRole === 'shopname') name = o; });
    if (!cam || !sign) return null;
    const shown = o => { for (let q = o; q; q = q.parent) if (!q.visible) return false; return true; };
    const sameWall = !!name && sign.parent === name.parent;
    if (!shown(sign)) return { pct: 0, sameWall };
    const solid = []; sc.traverse(o => { if (o.isMesh && (o.userData.kind === 'interior' || o === sign) && shown(o)) solid.push(o); });
    cam.updateMatrixWorld(); sign.updateMatrixWorld(true);
    const W = innerWidth, H = innerHeight, hw = sign.userData.signW / 2, hh = sign.userData.signH / 2, rc = new T.Raycaster(), eye = new T.Vector3().setFromMatrixPosition(cam.matrixWorld);
    let tot = 0, ok = 0;
    for (let i = 0; i <= 10; i++) for (let j = 0; j <= 4; j++) {
      tot++;
      const p = new T.Vector3(-hw * 0.95 + 1.9 * hw * i / 10, -hh * 0.9 + 1.8 * hh * j / 4, 0.002).applyMatrix4(sign.matrixWorld), sp = p.clone().project(cam);
      const x = (sp.x + 1) / 2 * W, y = (1 - sp.y) / 2 * H;
      if (x < 0 || y < 0 || x >= W || y >= H || sp.z > 1) continue;
      let top = null;
      for (const q of document.elementsFromPoint(x, y)) {
        if (q === canvas) { top = q; break; }
        const cs = getComputedStyle(q), paints = q.tagName === 'BUTTON' || q.tagName === 'CANVAS' || (cs.backgroundColor !== 'rgba(0, 0, 0, 0)' && cs.backgroundColor !== 'transparent') || cs.backgroundImage !== 'none';
        if (paints && cs.visibility !== 'hidden' && +cs.opacity > 0.05) { top = q; break; }
      }
      if (top !== canvas) continue;
      rc.set(eye, p.clone().sub(eye).normalize());
      const hit = rc.intersectObjects(solid, false)[0];
      if (!hit || (hit.object !== sign && hit.distance < eye.distanceTo(p) - 0.01)) continue;
      ok++;
    }
    return { pct: Math.round(100 * ok / tot), sameWall };
  };
  const signGap = (a, b) => Math.max(Math.abs(a.x - b.x) - (a.w + b.w) / 2, Math.abs(a.y - b.y) - (a.h + b.h) / 2);   // > 0：兩塊牌子沒疊在一起
  const onSpot = async spot => { const p = await page.evaluate(() => brickTown.getPlayer()); return Math.hypot(p.x - spot[0], p.z - spot[1]); };
  const fin = [];
  for (const size of [1, 2, 3]) {
    await page.evaluate(s => brickTown.previewInside({ cat: 'stock', size: s, name: '小小理財站', id: 'fin-' + s }) && brickTown.insideFreeze(true), size);
    const r = await inside();
    await page.evaluate(() => brickTown.goInside('ticket'));
    const off = r.ticket ? await onSpot(r.ticket) : null;
    const pr = await prompt();
    const qs = signAt(r, 'queue')[0], nm = signAt(r, 'shopname')[0];
    fin.push({ size, text: r.queue && r.queue.text, ticket: r.ticket, labels: r.signs.filter(x => x === '抽號碼').length, feats: r.features, off, pr,
      signX: qs ? qs.x : null, gapToName: qs && nm ? +signGap(qs, nm).toFixed(3) : null });
    texts.push(...r.signs);
  }
  await page.evaluate(() => brickTown.previewInside({ cat: 'stock', size: 1, name: '小小理財站', id: 'fin-flow' }) && brickTown.insideFreeze(true));
  await page.evaluate(() => { for (const t of document.querySelectorAll('[data-testid=toast]')) t.remove(); brickTown.goInside('ticket'); });
  await page.click('canvas');
  await page.keyboard.press('Space');
  await page.waitForTimeout(100);
  const q0 = (await inside()).queue, fMine = q0 ? q0.mine : null;
  let fCalled = null;
  for (let k = 0; k < 40 && !fCalled && fMine != null; k++) { const r = await sim(0.5); if (r.queue && r.queue.called != null) fCalled = r.queue; }
  const ft1 = await toasts();
  // F1b 叫到的時候還站在抽號碼機前面：提示「看你的號碼（0xxx 號）」；再按只是再說一次「輪到 0xxx 號了」，不會重抽一張（重抽會把叫到的號碼弄丟）
  await page.evaluate(() => { for (const t of document.querySelectorAll('[data-testid=toast]')) t.remove(); });
  const fbp = await page.evaluate(() => (brickTown.target() || {}).prompt || '');
  await page.keyboard.press('Space');
  await page.waitForTimeout(100);
  const fbt = await toasts(), fbq = (await inside()).queue;
  await page.evaluate(() => { for (const t of document.querySelectorAll('[data-testid=toast]')) t.remove(); brickTown.goInside('counter'); });
  const fp = await prompt(), fa = await page.evaluate(() => document.getElementById('action-btn').textContent);
  await page.keyboard.press('Space');
  await page.waitForTimeout(100);
  const ft2 = await toasts(), fq = (await inside()).queue, fp2 = await page.evaluate(() => (brickTown.target() || {}).prompt || '');
  const fpad = n => String(n).padStart(4, '0');
  texts.push(fp, fp2, fbp, ...ft1, ...fbt, ...ft2);
  L.check('F1 finance station (all sizes): queue sign on the north wall left of the shop name (x −2.4, not touching it), two 抽號碼 labels, the machine spot is free; flow 請到櫃台辦理 → 到櫃台辦理（0xxx 號）(button 辦理) → 0xxx 號辦好了・謝謝你耐心等候 → counter back to normal; the desks are still there',
    fin.every(x => /^0\d{3}$/.test(x.text || '') && x.ticket && x.labels === 2 && x.feats.includes('queue') && x.feats.includes('desks') && x.off != null && x.off < 1e-6 && x.pr.includes('抽號碼') &&
      x.signX != null && Math.abs(x.signX + 2.4) < 1e-9 && x.gapToName > 0.25) &&
    fMine != null && !!fCalled && fCalled.called === fMine && ft1.some(x => x.includes('輪到 ' + fpad(fMine) + ' 號了') && x.includes('請到櫃台辦理')) &&
    fp.includes('到櫃台辦理（' + fpad(fMine) + ' 號）') && fa === '辦理' && ft2.some(x => x.includes(fpad(fMine) + ' 號辦好了') && x.includes('謝謝你耐心等候')) && !!fq && fq.called == null && !fp2.includes('辦理'),
    { fin, fMine, fCalled, ft1, fp, fa, ft2, fp2 });
  L.check('F1b called while still at the ticket machine: prompt 看你的號碼（0xxx 號）; pressing repeats 輪到 0xxx 號了・請到櫃台辦理 instead of drawing a new ticket; the counter still offers 辦理',
    fMine != null && fbp.includes('看你的號碼（' + fpad(fMine) + ' 號）') && fbt.some(x => x.includes('輪到 ' + fpad(fMine) + ' 號了') && x.includes('請到櫃台辦理')) &&
    !!fbq && fbq.called === fMine && fbq.mine == null && fp.includes('到櫃台辦理（' + fpad(fMine) + ' 號）'), { fbp, fbt, fbq, fp });
  await page.evaluate(() => brickTown.goInside('ticket'));
  await page.waitForTimeout(200);
  await page.screenshot({ path: SHOT('finance_queue') });

  // F2 書店、雜貨店補擺設（bookProps、groceryProps）：三種大小都在；新書平台、踏凳、購物籃、冷凍櫃（只有 1、2 級）是實心的；
  //   雜貨店兩塊分類牌掛在北牆、面向鏡頭、在貨架上面、不碰店名招牌；
  //   走路（5 cm 的格子、八個方向；主角跟遊戲 pushOut 一樣是圓的，半徑少算 2 cm 當格子的誤差）：從門口到店裡每一個走得到的地方，
  //   跟拿掉這些新擺設比最多多繞 1.5 m、被圍起來走不到的空地 ≤ 0.3 m²（只看站得開的地方：離東西 0.4 m 以上；貼牆那種剛好 0.7 m 的細縫本來就不會去走。
  //   大的雜貨店木箱西南邊那一小塊：以前可以從木箱跟南牆中間剛好 0.7 m 的縫鑽過去，購物籃擋住那條縫之後從北邊繞，多 1.0 m）；
  //   新擺設跟別的東西（牆除外）之間不留 0.55～0.75 m 的縫（主角 0.70 m 寬：這種縫有時過得去、有時卡住，看畫面快慢；上面少算的 2 cm 也由這條補）
  await page.evaluate(() => { for (const t of document.querySelectorAll('[data-testid=toast]')) t.remove(); });
  const shops2 = [];
  for (const [cat, name] of [['education', '小巷書店'], ['dailyNecessities', '轉角雜貨']]) for (const size of [1, 2, 3]) {
    await page.evaluate(([c, s, n]) => brickTown.previewInside({ cat: c, size: s, name: n }), [cat, size, name]);
    const r = await inside();
    const hw2 = r.w / 2, hd2 = r.d / 2;
    // 找新擺設的實心方塊：平台、冷凍櫃用靠北邊一點的 hd − 0.72（往北挪了也還找得到，才會由走路、縫的檢查來抓）
    const g = await page.evaluate(walkStats, cat === 'education' ? [[1.7, hd2 - 0.72], [-(hw2 - 0.85), -hd2 + 1.0]] : [[-1.35, hd2 - 0.65]].concat(size <= 2 ? [[1.55, hd2 - 0.72]] : []));
    const nm = signAt(r, 'shopname')[0], aisle = signAt(r, 'aisle');
    const aisleOk = cat !== 'dailyNecessities' || (aisle.length === 2 && aisle.map(x => x.text).sort().join('|') === ['清潔・衛生', '零食・飲料'].sort().join('|') &&
      aisle.every(x => Math.abs(x.z - (-g.hd + 0.04)) < 1e-6 && Math.abs(x.ry) < 1e-9 && x.y - x.h / 2 > 1.9 && x.y + x.h / 2 < 3.0 && !!nm && signGap(x, nm) > 0.2 && Math.abs(x.x) < g.hw - 0.3));
    shops2.push({ cat, size, feats: r.features, signs: r.signs, g, aisleOk, freezer: r.features.includes('freezer') });
    texts.push(...r.signs);
    if (size === 2) { await page.evaluate(() => brickTown.goInside('entry')); await page.waitForTimeout(200); await page.screenshot({ path: SHOT(cat === 'education' ? 'book_props' : 'grocery_props') }); }
  }
  L.check('F2 bookstore and grocery props at every size (solid new-book table, step stool, basket stack, freezer only at sizes 1-2; aisle signs on the north wall facing the camera); walking: at most 1.5 m extra to any roomy spot, no walled-off floor, no 0.55-0.75 m slits next to the new props',
    shops2.every(x => x.feats.includes(x.cat === 'education' ? 'bookProps' : 'groceryProps') && x.g.solid && x.g.counter && x.g.exit && x.g.worst <= 1.5 && x.g.lost <= 0.3 && x.g.lostAll <= 0.05 && x.g.tight.length === 0 && x.aisleOk &&
      (x.cat !== 'dailyNecessities' || x.freezer === (x.size <= 2))), shops2.map(x => ({ cat: x.cat, size: x.size, g: x.g, aisleOk: x.aisleOk, freezer: x.freezer })));

  // F3 看得到的小東西也在該在的地方（只看朝上的面：高度、大小、位置）：每張看書桌一盞檯燈（燈罩頂 1.20 m）、新書平台上 11 本書（平台頂 0.68 m 起一本 5 cm）、
  //   踏凳上面那一階（0.5 m）；雜貨店三個籃子的籃邊（y0＋0.125）、提把（0.49 m）、冷凍櫃的蓋子（0.83 m，1、2 級）
  const upFaces = () => page.evaluate(() => {
    const out = [], sc = brickTown.debugScene().scene;
    sc.traverse(m => {
      if (!m.isMesh || m.userData.kind !== 'interior') return;
      const pos = m.geometry && m.geometry.attributes.position, nor = m.geometry && m.geometry.attributes.normal;
      if (!pos || !nor || pos.count % 4) return;
      m.updateMatrixWorld(true);
      const e = m.matrixWorld.elements;
      for (let q = 0; q < pos.count; q += 4) {
        if (nor.getY(q) < 0.999) continue;
        let x0 = Infinity, x1 = -Infinity, z0 = Infinity, z1 = -Infinity, y = 0;
        for (let k = 0; k < 4; k++) { const x = pos.getX(q + k), yy = pos.getY(q + k), z = pos.getZ(q + k); const wx = e[0] * x + e[4] * yy + e[8] * z + e[12], wy = e[1] * x + e[5] * yy + e[9] * z + e[13], wz = e[2] * x + e[6] * yy + e[10] * z + e[14]; x0 = Math.min(x0, wx); x1 = Math.max(x1, wx); z0 = Math.min(z0, wz); z1 = Math.max(z1, wz); y += wy / 4; }
        out.push({ y: Math.round(y * 1000) / 1000, x: (x0 + x1) / 2, z: (z0 + z1) / 2, w: Math.round((x1 - x0) * 1000) / 1000, d: Math.round((z1 - z0) * 1000) / 1000 });
      }
    });
    return out;
  });
  const near = (a, b) => Math.abs(a - b) < 2e-3;
  const props3 = [];
  for (const [cat, name] of [['education', '小巷書店'], ['dailyNecessities', '轉角雜貨']]) for (const size of [1, 2, 3]) {
    await page.evaluate(([c, s, n]) => brickTown.previewInside({ cat: c, size: s, name: n }), [cat, size, name]);
    const r = await inside(), hw = r.w / 2, hd = r.d / 2, F = await upFaces();
    const count = (y, w, d, rect) => F.filter(f => near(f.y, y) && near(f.w, w) && near(f.d, d) && (!rect || (f.x > rect[0] && f.x < rect[1] && f.z > rect[2] && f.z < rect[3]))).length;
    // 大的面會切成幾塊小格（貼圖一格一格）：加起來的面積
    const area = (y, rect) => +F.filter(f => near(f.y, y) && f.x > rect[0] && f.x < rect[1] && f.z > rect[2] && f.z < rect[3]).reduce((n, f) => n + f.w * f.d, 0).toFixed(4);
    if (cat === 'education') {
      const books = [0.73, 0.78, 0.83, 0.88].reduce((n, y) => n + count(y, 0.18, 0.24, [1.15, 2.25, hd - 0.8, hd - 0.1]), 0);
      props3.push({ cat, size, lamps: count(1.2, 0.16, 0.12), tables: { 1: 1, 2: 2, 3: 4 }[size], books, step: count(0.5, 0.5, 0.2, [-hw + 0.5, -hw + 1.2, -hd + 0.6, -hd + 1.2]) });
    } else {
      const rims = [0.125, 0.255, 0.385].reduce((n, y) => n + count(y, 0.44, 0.32, [-1.6, -1.1, hd - 0.85, hd - 0.45]), 0);
      props3.push({ cat, size, rims, handle: count(0.49, 0.03, 0.26, [-1.6, -1.1, hd - 0.85, hd - 0.45]), lid: area(0.83, [0.9, 2.2, hd - 0.8, hd - 0.1]) });
    }
  }
  L.check('F3 the small visible parts are where they belong: a lamp on every reading table, 11 books on the new-book table, the stool\'s top step; three basket rims and the handle; the freezer lid at sizes 1-2 only',
    props3.every(x => x.cat === 'education' ? x.lamps === x.tables && x.books === 11 && x.step === 1 : x.rims === 3 && x.handle === 1 && Math.abs(x.lid - (x.size <= 2 ? 1.14 * 0.54 : 0)) < 0.01), props3);

  // F4 [12/15] 花店（節稅）、修車廠（交通）補擺設，三種大小：花桶架、包花檯、三角錐、工具推車是實心的、找得到；走路檢查（walkStats：櫃台、出口走得到、
  //   最多多繞 1.5 m、沒有被圍起來的空地、新擺設旁邊沒有 0.55～0.75 m 的縫）；花店北牆的小黑板「當季花束」面向鏡頭、在店名招牌左邊、不碰到它
  const shops4 = [];
  for (const [cat, name] of [['taxSaving', '綠意花坊'], ['vehicle', '巷口車行']]) for (const size of [1, 2, 3]) {
    await page.evaluate(([c, s, n]) => brickTown.previewInside({ cat: c, size: s, name: n }), [cat, size, name]);
    const r = await inside(), hw4 = r.w / 2, hd4 = r.d / 2;
    const liftX = 1.3 + (hw4 - 1.65) / 2 + 0.1;   // sideX(R) + 0.1（升降機中心）
    const centers = cat === 'taxSaving' ? [[-1.7, hd4 - 0.45], [1.6, hd4 - 0.45]]
      : [[2.15, -hd4 + 0.8]].concat((size >= 2 ? [-liftX, liftX] : [-liftX]).flatMap(cx => [[cx - 0.6, 1.35], [cx + 0.6, 1.35]]));
    const g = await page.evaluate(walkStats, centers);
    const nm = signAt(r, 'shopname')[0], bd = signAt(r, 'board');
    const boardOk = cat !== 'taxSaving' || (bd.length === 1 && bd[0].text === '當季花束' && Math.abs(bd[0].z - (-hd4 + 0.04)) < 1e-6 && Math.abs(bd[0].ry) < 1e-9 &&
      bd[0].x < 0 && !!nm && signGap(bd[0], nm) > 0.2 && bd[0].y + bd[0].h / 2 < 3.0);
    let seen = null;
    if (cat === 'taxSaving') { await page.evaluate(() => brickTown.goInside('entry')); await page.waitForTimeout(150); seen = await page.evaluate(signSeen, 'board'); }
    shops4.push({ cat, size, feats: r.features, g, boardOk: boardOk && (cat !== 'taxSaving' || (!!seen && seen.sameWall && seen.pct >= 90)), seen, n: centers.length });
    texts.push(...r.signs);
    if (size === 2) { await page.evaluate(() => brickTown.goInside('entry')); await page.waitForTimeout(200); await page.screenshot({ path: SHOT(cat === 'taxSaving' ? 'flower_props' : 'garage_props') }); }
  }
  L.check('F4 flower shop and car shop props at every size (solid bucket stand, wrapping table, cones, tool cart); walking reaches the counter and the exit, at most 1.5 m extra, no walled-off floor (even narrow), no 0.55-0.75 m slits (new-new too); the 當季花束 board hangs on the shop name\'s wall left of it, facing the camera, ≥ 90% seen from the entry',
    shops4.every(x => x.feats.includes(x.cat === 'taxSaving' ? 'flowerProps' : 'garageProps') && x.g.solid && x.g.counter && x.g.exit && x.g.worst <= 1.5 && x.g.lost <= 0.3 && x.g.lostAll <= 0.05 && x.g.tight.length === 0 && x.boardOk),
    shops4.map(x => ({ cat: x.cat, size: x.size, g: x.g, boardOk: x.boardOk, seen: x.seen, n: x.n })));

  // F5 [12/15] 看得到的小東西在該在的地方（朝上的面：高度、大小、位置；每一個都對到自己的位置，下面撐著的東西也在）：
  //   花桶架：三個桶（頂 0.51）上一圈葉子（0.56）、短莖（0.68）、九朵小花（0.69／0.76／0.80）；包花檯桌面（0.8）上的牛皮紙卷（0.92）；四盆吊盆各在自己的位置（葉頂 2.45）
  //   修車廠：每個三角錐四層（0.04、0.2、0.3、頂 0.44）在自己的位置；推車車面（0.7）、四個輪子（0.1）；工具板前面的槌子頭（1.87）
  const props5 = [];
  for (const [cat, name] of [['taxSaving', '綠意花坊'], ['vehicle', '巷口車行']]) for (const size of [1, 2, 3]) {
    await page.evaluate(([c, s, n]) => brickTown.previewInside({ cat: c, size: s, name: n }), [cat, size, name]);
    const r = await inside(), hw5 = r.w / 2, hd5 = r.d / 2, F = await upFaces();
    const count = (y, w, d, rect) => F.filter(f => near(f.y, y) && near(f.w, w) && near(f.d, d) && (!rect || (f.x > rect[0] && f.x < rect[1] && f.z > rect[2] && f.z < rect[3]))).length;
    const at = (y, w, d, x, z) => count(y, w, d, [x - 0.03, x + 0.03, z - 0.03, z + 0.03]);
    if (cat === 'taxSaving') {
      const len = r.d - 2.2, stand = [-2.3, -1.1, hd5 - 0.8, hd5 - 0.1], table = [1.1, 2.1, hd5 - 0.8, hd5 - 0.1];
      props5.push({ cat, size, buckets: count(0.51, 0.22, 0.22, stand), tufts: count(0.56, 0.18, 0.18, stand), stems: count(0.68, 0.04, 0.04, stand),
        blooms: count(0.69, 0.09, 0.09, stand) + count(0.76, 0.1, 0.1, stand) + count(0.8, 0.1, 0.1, stand),
        tableTop: count(0.8, 1.0, 0.6, table), roll: count(0.92, 0.86, 0.12, table),
        pots: [-1, 1].flatMap(sx => [-0.3 - len / 4, -0.3 + len / 4].map(z => at(2.45, 0.36, 0.36, sx * (hw5 - 0.5), z))) });
    } else {
      const liftX = 1.3 + (hw5 - 1.65) / 2 + 0.1, coneXs = (size >= 2 ? [-liftX, liftX] : [-liftX]).flatMap(cx => [cx - 0.6, cx + 0.6]);
      props5.push({ cat, size, cones: coneXs.map(x => at(0.44, 0.11, 0.11, x, 1.35)),
        coneParts: coneXs.map(x => at(0.04, 0.3, 0.3, x, 1.35) + at(0.2, 0.2, 0.2, x, 1.35) + at(0.3, 0.15, 0.15, x, 1.35)),
        cart: at(0.7, 0.7, 0.5, 2.15, -hd5 + 0.8), wheels: count(0.1, 0.08, 0.08, [1.75, 2.55, -hd5 + 0.4, -hd5 + 1.2]),
        hammer: count(1.87, 0.18, 0.02, [-2.6, -2.2, -hd5 + 0.07, -hd5 + 0.2]) });
    }
  }
  L.check('F5 the small visible parts are where they belong and rest on something: buckets, leaf tufts, stems and nine small blooms on the stand; the paper roll on the wrapping table top; each hanging planter at its own spot; every cone (four layers) at its own spot; the tool cart top on four wheels; the hammer on the tool board',
    props5.every(x => x.cat === 'taxSaving'
      ? x.buckets === 3 && x.tufts === 3 && x.stems === 3 && x.blooms === 9 && x.tableTop === 1 && x.roll === 1 && x.pots.length === 4 && x.pots.every(n => n === 1)
      : x.cones.every(n => n === 1) && x.coneParts.every(n => n === 3) && x.cart === 1 && x.wheels === 4 && x.hammer === 1), props5);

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

  // Q13 [12/14] 手機直拿：站在門口、抽號碼機前面時，叫號燈至少 9 成看得到——在畫面裡、沒被右上角小地圖和按鈕蓋住（畫面上那一點最上面是 3D 畫布）、
  //   也沒被店裡的東西擋住（從鏡頭往那一點，第一個碰到的是叫號燈）。理財小站、醫療（12/14 從右邊改到店名招牌左邊）、稅務，三種大小
  const seen13 = [];
  for (const cat of ['stock', 'medical', 'tax']) for (const size of [1, 2, 3]) for (const spot of ['entry', 'ticket']) {
    await page.evaluate(([c, s, sp]) => { brickTown.previewInside({ cat: c, size: s, name: '小小店', id: 'q13-' + c + s }); brickTown.insideFreeze(true); for (const t of document.querySelectorAll('[data-testid=toast]')) t.remove(); brickTown.goInside(sp); }, [cat, size, spot]);
    await page.waitForTimeout(250);
    const v = await page.evaluate(() => {
      const T = window.THREE, sc = brickTown.debugScene().scene, canvas = document.getElementById('scene');
      let cam = null, sign = null;
      sc.traverse(o => { if (o.isCamera && !cam) cam = o; if (o.isMesh && o.userData.signRole === 'queue') sign = o; });
      if (!cam || !sign) return null;
      const shown = o => { for (let q = o; q; q = q.parent) if (!q.visible) return false; return true; };
      const solid = []; sc.traverse(o => { if (o.isMesh && (o.userData.kind === 'interior' || o === sign) && shown(o)) solid.push(o); });
      cam.updateMatrixWorld(); sign.updateMatrixWorld(true);
      const W = innerWidth, H = innerHeight, hw = sign.userData.signW / 2, hh = sign.userData.signH / 2, rc = new T.Raycaster(), eye = new T.Vector3().setFromMatrixPosition(cam.matrixWorld);
      let tot = 0, ok = 0; const why = {};
      for (let i = 0; i <= 10; i++) for (let j = 0; j <= 4; j++) {
        tot++;
        const p = new T.Vector3(-hw * 0.95 + 1.9 * hw * i / 10, -hh * 0.9 + 1.8 * hh * j / 4, 0.002).applyMatrix4(sign.matrixWorld), sp = p.clone().project(cam);
        const x = (sp.x + 1) / 2 * W, y = (1 - sp.y) / 2 * H;
        if (x < 0 || y < 0 || x >= W || y >= H || sp.z > 1) { why.off = (why.off || 0) + 1; continue; }
        let top = null;
        for (const q of document.elementsFromPoint(x, y)) {
          if (q === canvas) { top = q; break; }
          const cs = getComputedStyle(q);
          const paints = q.tagName === 'BUTTON' || q.tagName === 'CANVAS' || (cs.backgroundColor !== 'rgba(0, 0, 0, 0)' && cs.backgroundColor !== 'transparent') || cs.backgroundImage !== 'none';
          if (paints && cs.visibility !== 'hidden' && +cs.opacity > 0.05) { top = q; break; }
        }
        if (top !== canvas) { const k = top ? (top.id || top.getAttribute('data-testid') || top.tagName) : 'none'; why[k] = (why[k] || 0) + 1; continue; }
        rc.set(eye, p.clone().sub(eye).normalize());
        const hit = rc.intersectObjects(solid, false)[0];
        if (!hit || (hit.object !== sign && hit.distance < eye.distanceTo(p) - 0.01)) { why.blocked = (why.blocked || 0) + 1; continue; }
        ok++;
      }
      return { pct: Math.round(100 * ok / tot), why };
    });
    seen13.push({ cat, size, spot, pct: v ? v.pct : null, why: v ? v.why : null });
  }
  await page.evaluate(() => { brickTown.previewInside({ cat: 'stock', size: 2, name: '小小理財站', id: 'q13-shot' }); brickTown.insideFreeze(true); brickTown.goInside('ticket'); });
  await page.waitForTimeout(250);
  await page.screenshot({ path: SHOT('finance_queue_phone') });
  const pe13 = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  L.check('Q13 phone portrait: at the entry and at the ticket machine at least 90% of the queue sign is on screen, not under the HUD and not hidden by furniture (finance station, medical, tax; sizes 1-3); no page errors',
    seen13.length === 18 && seen13.every(x => x.pct != null && x.pct >= 90) && pe13.length === 0, seen13.filter(x => !(x.pct >= 90)).concat([{ min: Math.min(...seen13.map(x => x.pct == null ? -1 : x.pct)), pe13: pe13.slice(0, 3) }]));
  await ctx.close();
  await b.close(); server.close();
  const r = L.summary();
  process.exit(r.fails ? 1 : 0);
})();
