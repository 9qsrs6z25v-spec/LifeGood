// [12/6] 重疊閃爍（z-fighting）檢查：店裡 17 種 × 3 種大小、小鎮（含每一種店 1～3 級的外觀）
// 只算「看起來不一樣」的重疊（顏色或貼圖不同）；完全一樣的兩個面疊在一起看不出來，另外列數量。
// node test/test_zfight.js [--list]：--list 印出全部找到的位置（修的時候用）
const L = require('../test_lib.js');
const { zscan } = require('./zfight_lib.js');
const LIST = process.argv.includes('--list');
const INSIDE = ['interior'];
const TOWN = ['building', 'tower', 'terrain', 'ride', 'lamps', 'glass', 'fence', 'decal'];
const KINDS = ['food', 'dailyNecessities', 'shopping', 'education', 'medical', 'social', 'other', 'vehicle', 'stock', 'realEstate', 'tax', 'taxSaving', 'entertainment'];
const FRIENDS = ['ktv', 'bowling', 'billiards', 'stadium'];
(async () => {
  const { server, url } = await L.startServer();
  const b = await L.launch();
  const { ctx, page, errors } = await L.open(b, url, { viewport: { width: 1280, height: 800 } });
  await L.closeIntro(page);
  const scan = kinds => page.evaluate(([src, kinds]) => { const f = new Function('return ' + src)(); return f({ kinds }); }, [zscan.toString(), kinds]);
  const show = (tag, r) => {
    const bad = r.found.filter(f => !f.same), same = r.found.length - bad.length;
    console.log(tag, 'quads', r.quads, 'overlaps', bad.length, 'same-look', same);
    if (LIST) for (const f of bad.slice(0, 40)) console.log('   ', JSON.stringify(f));
    return bad;
  };

  // 1) 店裡：17 種 × 3 種大小
  const insideBad = [];
  for (const k of KINDS.concat(FRIENDS)) for (const size of [1, 2, 3]) {
    const fr = FRIENDS.includes(k);
    await page.evaluate(s => brickTown.previewInside(s), fr ? { cat: 'friends', kind: k, size, name: '好友店' } : { cat: k, size, name: '我的店' });
    const r = await scan(INSIDE);
    const bad = show('inside ' + k + ' ' + size, r);
    for (const f of bad) insideBad.push(Object.assign({ where: k + '/' + size }, f));
  }
  await page.evaluate(() => brickTown.leaveShop());
  L.check('Z1 no overlapping faces inside any shop (17 kinds × 3 sizes)', insideBad.length === 0, insideBad.slice(0, 6));

  // 2) 小鎮（試玩的示範資料）
  const r0 = await scan(TOWN);
  const town0 = show('town seed', r0);

  // 3) 每一種店都蓋一間：1 級 → 2 級 → 3 級，各掃一次（找空地、不夠就圈地；磚頭用測試掛勾給）
  if (L.MAC) await page.evaluate(() => lgTown.setData({ v: 1, expenses: [], canSave: true }));   // 電腦版：App 說可以存才蓋得了
  const built = await page.evaluate(([kinds, friends]) => {
    for (const k of kinds) brickTown.debugGrant(k, 400);
    brickTown.debugGrant('friends', 400);
    brickTown.debugGrant('transportation', 400);
    const ids = [], fails = [];
    const tryBuild = (cat, kind) => {
      for (let i = 0; i < 400; i++) { const r = brickTown.act('buildShop', i, cat, '', kind); if (r && r.ok) return r.shop.id; }
      return null;
    };
    const claimSome = n => { let c = 0; for (let i = 0; i < 400 && c < n; i++) { const r = brickTown.act('claimLand', i); if (r && r.ok) c++; } return c; };
    for (const k of kinds.concat(friends)) {
      const fr = friends.includes(k);
      let id = tryBuild(fr ? 'friends' : k, fr ? k : undefined);
      for (let t = 0; !id && t < 6; t++) { claimSome(4); id = tryBuild(fr ? 'friends' : k, fr ? k : undefined); }
      if (id) ids.push(id); else fails.push(k);
    }
    return { ids, fails };
  }, [KINDS, FRIENDS]);
  await page.waitForTimeout(6000);   // 蓋好的動畫跑完
  const townBad = [...town0.map(f => Object.assign({ where: 'seed' }, f))];
  for (const size of [1, 2, 3]) {
    if (size > 1) {
      await page.evaluate(ids => { for (const id of ids) brickTown.act('expandShop', id); }, built.ids);
      await page.waitForTimeout(6000);
    }
    const r = await scan(TOWN);
    for (const f of show('town shops size ' + size, r)) townBad.push(Object.assign({ where: 'size' + size }, f));
  }
  const sizes = await page.evaluate(ids => ids.map(id => { const s = brickTown.getState().shops.find(x => x.id === id); return s && s.size; }), built.ids);
  L.check('Z2 built every kind (13 + 4 friends) and expanded to size 3', built.fails.length === 0 && built.ids.length === 17 && sizes.every(s => s === 3), { fails: built.fails, sizes });
  // 同一個位置在不同掃描重複出現只算一次
  const uniq = new Map();
  for (const f of townBad) uniq.set(JSON.stringify([f.n, f.d, f.uv2, f.tiles, f.colors]), f);
  L.check('Z3 no overlapping faces in the town (seed + every kind of shop at sizes 1-3)', uniq.size === 0, [...uniq.values()].slice(0, 6));
  const pe = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  L.check('Z4 no page errors', pe.length === 0, pe);
  await ctx.close(); await b.close(); server.close();
  const r = L.summary();
  process.exit(r.fails ? 1 : 0);
})();
