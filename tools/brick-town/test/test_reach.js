// 店裡走得到：每一種店 × 三種大小，從進門的位置走得到櫃台前面、走得到出口（主角半徑 0.35）
// node test/test_reach.js
const L = require('../test_lib.js');
(async () => {
  const { server, url } = await L.startServer();
  const b = await L.launch();
  const { ctx, page } = await L.open(b, url, { viewport: { width: 900, height: 640 } });
  await L.closeIntro(page);
  const KINDS = ['food', 'dailyNecessities', 'shopping', 'education', 'medical', 'social', 'other', 'vehicle', 'stock', 'realEstate', 'tax', 'taxSaving', 'entertainment'];
  const bad = [];
  for (const cat of KINDS) for (const size of [1, 2, 3]) {
    const r = await page.evaluate(spec => {
      brickTown.previewInside(spec);
      const S = brickTown.debugInsideCols(), R = S.room, hw = R.w / 2, hd = R.d / 2, pr = S.r, st = 0.05;
      const cols = S.cols;
      const free = (x, z) => !cols.some(c => x + pr > c.minx && x - pr < c.maxx && z + pr > c.minz && z - pr < c.maxz);
      const nx = Math.round(R.w / st), nz = Math.round(R.d / st);
      const key = (i, j) => i * (nz + 1) + j;
      const toI = x => Math.round((x + hw) / st), toJ = z => Math.round((z + hd) / st);
      const start = [0, hd - 1.6];
      const seen = new Uint8Array((nx + 1) * (nz + 1));
      const q = [[toI(start[0]), toJ(start[1])]];
      if (!free(start[0], start[1])) return { startBlocked: true };
      seen[key(q[0][0], q[0][1])] = 1;
      while (q.length) {
        const [i, j] = q.pop();
        for (const [di, dj] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
          const a = i + di, c = j + dj;
          if (a < 0 || c < 0 || a > nx || c > nz || seen[key(a, c)]) continue;
          if (!free(-hw + a * st, -hd + c * st)) continue;
          seen[key(a, c)] = 1; q.push([a, c]);
        }
      }
      const near = (x, z) => { for (let a = -2; a <= 2; a++) for (let c = -2; c <= 2; c++) { const i = toI(x) + a, j = toJ(z) + c; if (i >= 0 && j >= 0 && i <= nx && j <= nz && seen[key(i, j)]) return true; } return false; };
      const cs = S.counter, ex = S.exit, T = brickTown.inside().ticket;   // [12/12] 稅務：抽號碼機前面也要走得到
      let reach = 0; for (const v of seen) reach += v;
      // 反向驗證：櫃台本體（北邊那種在 (0, −hd＋1.0)）一定走不到，免得這個檢查什麼都放行
      const solid = cs && cs[0] === 0 ? !near(0, -hd + 1.0) : true;
      return { counter: cs ? near(cs[0], cs[1]) : null, exit: ex ? near(ex[0], ex[1] - 0.2) : null, solid, reach, ticket: T ? near(T[0], T[1]) : null };
    }, { cat, size, name: '我的店' });
    if (r.startBlocked || !r.counter || !r.exit || !r.solid || ((cat === 'tax' || cat === 'medical' || cat === 'stock') && !r.ticket)) bad.push({ cat, size, r });
  }
  await page.evaluate(() => brickTown.leaveShop());
  L.check('R1 every kind × size: from the entry the player reaches the counter and the exit (and never walks through the counter); tax, medical and the finance station: also the ticket machine', bad.length === 0, bad);
  await ctx.close(); await b.close(); server.close();
  const res = L.summary();
  process.exit(res.fails ? 1 : 0);
})();
