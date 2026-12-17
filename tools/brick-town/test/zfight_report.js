// 重疊閃爍的分類報表（修的時候用）：node test/zfight_report.js inside food 1 | town 3
const L = require('../test_lib.js');
const { zscan } = require('./zfight_lib.js');
const [, , mode, a1, a2] = process.argv;
const TOWN = ['building', 'tower', 'terrain', 'ride', 'lamps', 'glass', 'fence', 'decal'];
const KINDS = ['food', 'dailyNecessities', 'shopping', 'education', 'medical', 'social', 'other', 'vehicle', 'stock', 'realEstate', 'tax', 'taxSaving', 'entertainment'];
const FRIENDS = ['ktv', 'bowling', 'billiards', 'stadium'];
(async () => {
  const { server, url } = await L.startServer();
  const b = await L.launch();
  const { ctx, page } = await L.open(b, url, { viewport: { width: 1280, height: 800 } });
  await L.closeIntro(page);
  const scan = kinds => page.evaluate(([src, kinds]) => { const f = new Function('return ' + src)(); return f({ kinds }); }, [zscan.toString(), kinds]);
  let r;
  if (mode === 'inside') {
    const fr = FRIENDS.includes(a1);
    await page.evaluate(s => brickTown.previewInside(s), fr ? { cat: 'friends', kind: a1, size: +a2, name: '好友店' } : { cat: a1, size: +a2, name: '我的店' });
    r = await scan(['interior']);
  } else {
    if (a1 && a1 !== '0') {
      await page.evaluate(([kinds, friends, size]) => {
        for (const k of kinds) brickTown.debugGrant(k, 400); brickTown.debugGrant('friends', 400); brickTown.debugGrant('transportation', 400);
        const tryBuild = (cat, kind) => { for (let i = 0; i < 400; i++) { const r = brickTown.act('buildShop', i, cat, '', kind); if (r && r.ok) return r.shop.id; } return null; };
        const claimSome = n => { let c = 0; for (let i = 0; i < 400 && c < n; i++) { const r = brickTown.act('claimLand', i); if (r && r.ok) c++; } return c; };
        const ids = [];
        for (const k of kinds.concat(friends)) { const fr = friends.includes(k); let id = tryBuild(fr ? 'friends' : k, fr ? k : undefined); for (let t = 0; !id && t < 6; t++) { claimSome(4); id = tryBuild(fr ? 'friends' : k, fr ? k : undefined); } if (id) ids.push(id); }
        for (let s = 1; s < size; s++) for (const id of ids) brickTown.act('expandShop', id);
      }, [KINDS, FRIENDS, +a1]);
      await page.waitForTimeout(7000);
    }
    r = await scan(TOWN);
  }
  const bad = r.found.filter(f => process.env.SAME ? f.same : !f.same);
  const groups = new Map();
  for (const f of bad) {
    const k = [f.kinds.join('+'), f.n.join(','), f.tiles.join('+'), f.colors.join(' vs ')].join(' | ');
    if (!groups.has(k)) groups.set(k, []);
    groups.get(k).push(f);
  }
  console.log('quads', r.quads, 'overlaps', bad.length, 'groups', groups.size);
  for (const [k, list] of [...groups].sort((a, b) => b[1].length - a[1].length)) {
    const ds = [...new Set(list.map(f => f.d))].slice(0, 6).join(' ');
    console.log(String(list.length).padStart(4), k, '| d:', ds, '| e.g. at', JSON.stringify(list[0].at), 'area', list[0].area, '| local n', JSON.stringify(list[0].ln), 'A', JSON.stringify(list[0].locA), 'B', JSON.stringify(list[0].locB), list[0].sameMesh ? 'same mesh' : 'two meshes');
  }
  await ctx.close(); await b.close(); server.close();
})();
