// =====================================================================
// [第 10 版] 店裡面：在自己的店門口按空白鍵走進去，走到門口再按一次走出來。
// • 走進去時小鎮整個藏起來（scene 第一層除了主角、鏡頭、燈光都藏），在原點蓋一間房間；主角換成房間裡的座標。
//   碰撞換成房間的牆和家具；不算磚頭塔、地圖邊界改成房間邊界；地面高度 0。
// • 房間：地板、四面牆（牆腳一直看得到；上半段各自一個 mesh，第三人稱時鏡頭那一側藏起來，像剖開的娃娃屋）、
//   天花板只在第一人稱看得到。店越大房間越大、家具越多。照店的種類擺設（13 類＋朋友的 4 種）。
// • 櫃台：打開店家卡（改名、擴大營業）。擴大營業、在大地圖蓋東西：先走到店外再照原本的動畫。
// • 存檔時主角位置記店門口（重新整理一定從外面開始）；小地圖、大地圖的主角標在店門口。
// • 畫面只有店名與擺設，沒有金額；不用紅、粉；家具都是方塊，原創外觀。
// • [第 10 版段 3] 保齡球館的球道、棒球場的打擊區可以玩（g_games.js）：球瓶每條球道一個 mesh（玩的那條換成會動的）。
// =====================================================================
let inShop = null;
const IN = { H: 3.0, T: 0.25, BASE: 0.55, DOOR: 1.6, BG: 0x223046 };
const IN_FIDX = { E: 0, W: 1, S: 4, N: 5 };   // 正面朝哪邊（+x 東、−x 西、+z 南、−z 北）是 box 的哪一面
function insideRoom(sh) {
  const z = clamp(sh.size || 1, 1, 3);
  return sh.span === 2 ? { w: [12, 13, 14][z - 1], d: [8, 9, 10][z - 1] } : { w: [7, 9, 11][z - 1], d: [6, 7, 8][z - 1] };
}

// ---------------- 零件 ----------------
function inPart() { return { geo: new Geo(), wall: { N: new Geo(), S: new Geo(), E: new Geo(), W: new Geo() }, ceil: new Geo(), cols: [], feats: new Set(), signs: [], counter: null, lanes: [], cages: [], tables: [], screens: [], extras: [] }; }
function tilesFront(base, front, dir, top) { const t = all6(base); t[IN_FIDX[dir]] = front; if (top != null) t[2] = top; return t; }
// 方塊（x、z 是中心，y 是底）；solid＝加碰撞框
function ib(P, x, y, z, w, h, d, tile, hex, solid, tiles) {
  const o = { x, y, z, w, h, d, c: hex == null ? WHITE : lin(hex) };
  if (tiles) o.tiles = tiles; else o.tile = tile == null ? TL.paint : tile;
  box(P.geo, o);
  if (solid) P.cols.push({ minx: x - w / 2, maxx: x + w / 2, minz: z - d / 2, maxz: z + d / 2 });
}
// 掛在牆上半段的東西（跟著那面牆藏起來）
function ibw(P, side, x, y, z, w, h, d, tile, hex) { box(P.wall[side], { x, y, z, w, h, d, tile: tile == null ? TL.paint : tile, c: lin(hex) }); }
// 天花板上的東西（只在第一人稱看得到）
function ibc(P, x, y, z, w, h, d, tile, hex) { box(P.ceil, { x, y, z, w, h, d, tile: tile == null ? TL.paint : tile, c: lin(hex) }); }
const IN_COLORS = [0x3B82C4, 0xE8B52E, 0x8CC152, 0x7E57C2, 0x2DB3C2, 0xF28C28, 0xFFFFFF, 0x4C5FC1];

function inTable(P, x, z, w, d, hex, h) {
  h = h || 0.72;
  ib(P, x, h, z, w, 0.08, d, TL.plank, hex);
  const leg = nmul(hex, 0.78);
  for (const [sx, sz] of [[-1, -1], [1, -1], [-1, 1], [1, 1]]) ib(P, x + sx * (w / 2 - 0.08), 0, z + sz * (d / 2 - 0.08), 0.1, h, 0.1, TL.plank, leg);
  P.cols.push({ minx: x - w / 2, maxx: x + w / 2, minz: z - d / 2, maxz: z + d / 2 });
}
function inStool(P, x, z, hex) { ib(P, x, 0, z, 0.08, 0.42, 0.08, TL.metal, 0x5A5F6B); ib(P, x, 0.42, z, 0.42, 0.08, 0.42, TL.paint, hex, true); }
// 椅子：face＝坐著面朝哪邊（椅背在反方向）
function inChair(P, x, z, face, hex) {
  const v = FACE_VEC[face];
  ib(P, x, 0, z, 0.46, 0.45, 0.46, TL.plank, hex, true);
  ib(P, x - v[0] * 0.2, 0.45, z - v[1] * 0.2, v[0] ? 0.07 : 0.46, 0.5, v[0] ? 0.46 : 0.07, TL.plank, nmul(hex, 0.85));
}
// 靠牆的櫃子、貨架、書櫃：沿著牆長 len，正面朝 face
function inShelf(P, x, z, len, face, front, hex, h, dep) {
  h = h || 1.9; dep = dep || 0.5;
  // [12/6] 背面離牆 1.5 cm（正面位置不變）：不跟牆腳點綴條的背面（貼牆）、牆上窗戶的背面（離牆 1 cm）疊在同一個平面
  const fv = FACE_VEC[face]; x += fv[0] * 0.0075; z += fv[1] * 0.0075; dep -= 0.015;
  const horiz = face === 'N' || face === 'S';
  ib(P, x, 0, z, horiz ? len : dep, h, horiz ? dep : len, null, hex, true, tilesFront(TL.plank, front, face));
}
// 兩面都有貨的中島架（沿 z 方向）
function inIsland(P, x, z, len, front, hex) {
  const t = all6(TL.plank); t[0] = front; t[1] = front;
  ib(P, x, 0, z, 0.7, 1.5, len, null, hex, true, t);
}
function inPlant(P, x, z, big) { ib(P, x, 0, z, 0.45, 0.4, 0.45, TL.crate, 0xB07A4A, true); ib(P, x, 0.4, z, 0.55, big ? 1.0 : 0.55, 0.55, TL.leaf, 0x4FA35B); }
function inRug(P, x, z, w, d, hex) { ib(P, x, 0, z, w, 0.02, d, TL.paint, hex); }
function inCrate(P, x, z, s, hex, y) { ib(P, x, y || 0, z, s, s, s, TL.crate, hex || 0xC8955A, !y); }
function inSofa(P, x, z, len, face, hex) {
  const horiz = face === 'N' || face === 'S', v = FACE_VEC[face];
  ib(P, x, 0, z, horiz ? len : 0.8, 0.42, horiz ? 0.8 : len, TL.paint, hex, true);
  ib(P, x - v[0] * 0.3, 0.42, z - v[1] * 0.3, horiz ? len : 0.2, 0.45, horiz ? 0.2 : len, TL.paint, nmul(hex, 0.86));
}
// 牆上的螢幕、看板（掛在 side 那面牆的上半段；正面朝房間裡）
function inBoard(P, side, a, y, w, h, frameHex, faceHex) {
  const R = P.room, hw = R.w / 2, hd = R.d / 2;
  if (side === 'N') { ibw(P, 'N', a, y, -hd + 0.04, w, h, 0.08, TL.metal, frameHex); ibw(P, 'N', a, y + 0.08, -hd + 0.09, w - 0.16, h - 0.16, 0.02, TL.white, faceHex); }
  else if (side === 'W') { ibw(P, 'W', -hw + 0.04, y, a, 0.08, h, w, TL.metal, frameHex); ibw(P, 'W', -hw + 0.09, y + 0.08, a, 0.02, h - 0.16, w - 0.16, TL.white, faceHex); }
  else if (side === 'E') { ibw(P, 'E', hw - 0.04, y, a, 0.08, h, w, TL.metal, frameHex); ibw(P, 'E', hw - 0.09, y + 0.08, a, 0.02, h - 0.16, w - 0.16, TL.white, faceHex); }
}
// 從天花板吊下來的燈（燈在家具那層，線也是；第三人稱也看得到）
function inHang(P, x, z, y, w, d, hex) { ib(P, x, y + 0.3, z, 0.03, IN.H - y - 0.3, 0.03, TL.metal, 0x4A4F5A); ib(P, x, y, z, w, 0.3, d, TL.paint, hex); }
// [12/13] 叫號燈＋抽號碼機（稅務、醫療、[12/14] 理財小站共用；號碼怎麼跳見 insideLive）。signX：叫號燈在北牆的 x；tx、tz：抽號碼機（螢幕朝東、走道那邊）；
// top：機器頂、「抽號碼」小牌子的底色；words：叫到之後那幾句（QUEUE_WORDS）
// [12/14] QUEUE_SIGN_X：店名招牌左邊、隔 0.3 m（三種大小都一樣）。手機直拿時畫面右上角是小地圖和按鈕，叫號燈放右邊會被擋住、站在抽號碼機前面看不到號碼
const QUEUE_SIGN_X = -2.4;
function inQueue(P, signX, tx, tz, top, words) {
  const hd = P.room.d / 2;
  // 只寫四位數、牌子 1.4×0.75：手機上第三人稱也看得清楚號碼（放在店名招牌旁邊，三種大小都不碰到）
  P.signs.push({ side: 'N', text: '請稍候', bg: '#2B2F3A', w: 1.4, h: 0.75, x: signX, y: 2.1, z: -hd + 0.04, ry: 0, role: 'queue' });
  ib(P, tx, 0, tz, 0.42, 1.25, 0.36, TL.metal, 0xC8CDD6, true);
  ib(P, tx, 1.25, tz, 0.46, 0.08, 0.4, TL.paint, parseInt(top.slice(1), 16));
  ib(P, tx + 0.22, 0.85, tz, 0.02, 0.26, 0.26, TL.paint, 0x8EC5F0);
  ib(P, tx + 0.22, 0.55, tz, 0.02, 0.04, 0.18, TL.paint, 0x2B2F3A);
  P.ticket = { x: tx, z: tz, spot: [tx + 0.62, tz] };   // 站在螢幕前面（走道那邊）抽號碼
  // 機器上面一塊「抽號碼」小牌子（南北兩面都有：進門回頭、從等候椅那邊都看得到）
  for (const [dz, ry] of [[0.006, 0], [-0.006, Math.PI]]) P.signs.push({ side: null, text: '抽號碼', bg: top, w: 0.46, h: 0.2, x: tx, y: 1.43, z: tz + dz, ry, role: 'ticket' });
  P.queueWords = words;
  P.feats.add('queue');
}
// 撞球（球心高 y＋半徑；不動的擺設用，跟會動的一樣大）
function inBall(geo, x, y, z, hex) { const s = POOL.R * 1.7; box(geo, { x, y: y + POOL.R - s / 2, z, w: s, h: s, d: s, tile: TL.paint, c: lin(hex) }); }
// 保齡球瓶（底座在 (x, y, z)，高 0.33）：細底、胖肚子、藍色脖子、小頭
function inPinShape(geo, x, y, z) {
  box(geo, { x, y, z, w: 0.08, h: 0.06, d: 0.08, tile: TL.white, c: WHITE });
  box(geo, { x, y: y + 0.06, z, w: 0.11, h: 0.13, d: 0.11, tile: TL.white, c: WHITE });
  box(geo, { x, y: y + 0.19, z, w: 0.07, h: 0.05, d: 0.07, tile: TL.paint, c: lin(0x24406E) });
  box(geo, { x, y: y + 0.24, z, w: 0.08, h: 0.09, d: 0.08, tile: TL.white, c: WHITE });
}
// 兩側區塊：桌椅、貨架放在 |x| ≥ 1.3（中間留一條走道到櫃台）
function sideX(R) { return 1.3 + (R.w / 2 - 1.65) / 2; }
function spread(n, a, b) { return n === 1 ? [(a + b) / 2] : Array.from({ length: n }, (_, k) => a + (b - a) * k / (n - 1)); }

// ---------------- 每一種店的擺設 ----------------
// th：地板、牆、牆腳、點綴色、招牌底色、櫃台；furnish(P, R, sh, th)
// 貼圖編號（TL）開機畫貼圖時才有：第一次用到才建這張表
let IN_THEMES = null;
function inThemes() { if (!IN_THEMES) IN_THEMES = makeInThemes(); return IN_THEMES; }
function makeInThemes() { return {
  food: { floor: TL.plank, floorC: 0xC9A27A, wallC: 0xFFF3E0, accent: 0xF28C28, sign: '#E07B1A', counterC: 0xB5703C, counterFront: TL.shopWinB_food,
    furnish(P, R, sh, th) {
      const hw = R.w / 2, hd = R.d / 2, x = sideX(R);
      for (const sx of [-1, 1]) for (const z of spread(R.size, -hd + 2.3, hd - 1.6)) {
        inTable(P, sx * x, z, 0.9, 0.9, 0xC89B6A);
        inStool(P, sx * x - 0.75, z, th.accent); inStool(P, sx * x + 0.75, z, th.accent);
      }
      // 飲料櫃（左邊靠北牆）、菜單看板（右邊北牆）
      ib(P, -(hw - 0.6), 0, -hd + 0.35, 0.9, 1.9, 0.6, null, 0xDCE3EA, true, tilesFront(TL.metal, TL.winLit, 'S'));
      inBoard(P, 'N', hw - 1.3, 1.4, 1.5, 1.0, 0x5A4632, 0x2E3A33);
      for (let k = 0; k < 3; k++) ibw(P, 'N', hw - 1.3, 1.65 + k * 0.22, -hd + 0.11, 1.0, 0.06, 0.02, TL.white, 0xFFF3E0);
      if (R.size >= 2) { inPlant(P, -(hw - 0.5), hd - 0.5); inPlant(P, hw - 0.5, hd - 0.5); }
      // [12/13] 補擺設：每張桌上兩個碗（對著兩邊的椅子）、筷筒、面紙盒，桌子上方一盞吊燈；冰箱上面的時鐘；門口右邊的今日推薦立牌（兩面都是黑板）
      for (const sx of [-1, 1]) for (const z of spread(R.size, -hd + 2.3, hd - 1.6)) {
        const tx = sx * x;
        for (const bx of [-0.25, 0.25]) ib(P, tx + bx, 0.8, z, 0.16, 0.05, 0.16, TL.white, 0xFFFFFF);
        ib(P, tx, 0.8, z - 0.25, 0.07, 0.15, 0.07, TL.plank, 0x8A5A34);
        ib(P, tx, 0.95, z - 0.25, 0.04, 0.06, 0.04, TL.plank, 0xE8CDA0);
        ib(P, tx, 0.8, z + 0.25, 0.13, 0.08, 0.1, TL.white, 0xF4F7F8);
        inHang(P, tx, z, 2.1, 0.32, 0.32, 0xFFE2A8);
      }
      const ckx = -(hw - 0.6);
      inBoard(P, 'N', ckx, 2.12, 0.42, 0.42, 0x5A4632, 0xFFFFFF);
      ibw(P, 'N', ckx, 2.33, -hd + 0.115, 0.025, 0.11, 0.01, TL.paint, 0x2B2F3A);
      ibw(P, 'N', ckx + 0.04, 2.315, -hd + 0.125, 0.08, 0.03, 0.01, TL.paint, 0x2B2F3A);
      const ax = 1.55, az = hd - 0.95;
      ib(P, ax, 0, az, 0.56, 0.9, 0.26, TL.plank, 0x8A6A45, true);
      for (const s of [-1, 1]) {
        ib(P, ax, 0.12, az + s * 0.135, 0.46, 0.68, 0.01, TL.paint, 0x2E3A33);
        for (let k = 0; k < 3; k++) ib(P, ax, 0.62 - k * 0.15, az + s * 0.142, 0.3 - k * 0.06, 0.035, 0.004, TL.white, 0xFFF3E0);
      }
      P.feats.add('tableware');
      P.feats.add('tables');
    } },
  dailyNecessities: { floor: TL.slab, floorC: 0xE8E4D8, wallC: 0xF2F7EA, accent: 0x8CC152, sign: '#5E9E3A', counterC: 0xD8C8A8,
    furnish(P, R) {
      const hw = R.w / 2, hd = R.d / 2, len = R.d - 2.0;
      inShelf(P, -hw + 0.25, -0.4, len, 'E', TL.shopWinB_goods, 0xC8B48C);
      inShelf(P, hw - 0.25, -0.4, len, 'W', TL.shopWinB_goods, 0xC8B48C);
      if (R.size >= 2) for (const sx of [-1, 1]) inIsland(P, sx * (hw / 2 + 0.6), -0.2, R.d - 3.4, TL.shopWinB_goods, 0xC8B48C);
      if (R.size >= 3) for (const sx of [-1, 1]) {
        inCrate(P, sx * 1.9, hd - 1.0, 0.6, 0xC8955A);
        for (let k = 0; k < 4; k++) ib(P, sx * 1.9 - 0.15 + (k % 2) * 0.3, 0.6, hd - 1.15 + ((k / 2) | 0) * 0.3, 0.22, 0.18, 0.22, TL.paint, [0xFFD166, 0xF28C28, 0x8CC152, 0xFFD166][k]);
      }
      // [12/14] 補擺設：門口左邊一疊購物籃、門口右邊的冷凍櫃（1、2 級；3 級那裡是木箱；貼著南牆：往北放會把走道擠到只剩 0.69 m，主角過不去）、
      //   兩條靠牆走道底的北牆上掛分類牌（面向鏡頭：鏡頭都從南邊往北看，掛在側邊的看不到字）
      const kx = -1.35, kz = hd - 0.65;
      // 一個籃子：籃身 0.12 高、籃邊比籃身高出 5 mm、上一個籃子再隔 5 mm（面不疊在同一個高度才不會閃）；提把插在最上面那個裡面
      for (let k = 0; k < 3; k++) {
        const y0 = k * 0.13;
        ib(P, kx, y0, kz, 0.42, 0.12, 0.3, TL.paint, 0x5E9E3A, k === 0);
        ib(P, kx, y0 + 0.105, kz, 0.44, 0.02, 0.32, TL.paint, 0x3E7A2A);
      }
      ib(P, kx, 0.37, kz, 0.03, 0.12, 0.26, TL.metal, 0x8A8F99);
      if (R.size <= 2) {
        const fx = 1.55, fz = hd - 0.45;
        P.feats.add('freezer');
        ib(P, fx, 0, fz, 1.2, 0.8, 0.6, TL.white, 0xF4F7F8, true);
        ib(P, fx, 0.8, fz, 1.14, 0.03, 0.54, TL.white, 0xCFE8FF);
        for (let k = 0; k < 6; k++) ib(P, fx - 0.42 + (k % 3) * 0.42, 0.83, fz - 0.12 + ((k / 3) | 0) * 0.24, 0.26, 0.04, 0.18, TL.paint, [0x8EC5F0, 0xFFD166, 0x8CC152, 0xFFFFFF, 0xF28C28, 0x8EC5F0][k]);
      }
      for (const [sx, text] of [[-1, '清潔・衛生'], [1, '零食・飲料']]) {
        P.signs.push({ side: 'N', text, bg: '#5E9E3A', w: 1.0, h: 0.4, x: sx * (hw - 0.8), y: 2.3, z: -hd + 0.04, ry: 0, role: 'aisle' });
      }
      P.feats.add('groceryProps');
      P.feats.add('shelves');
    } },
  shopping: { floor: TL.plank, floorC: 0xE6D2B0, wallC: 0xFFF8E6, accent: 0xE8B52E, sign: '#C99A1E', counterC: 0xFFFFFF,
    furnish(P, R) {
      const hw = R.w / 2, hd = R.d / 2, x = sideX(R);
      // 衣架：兩根柱子＋橫桿＋掛著的衣服
      const rack = (cx, cz, len) => {
        for (const s of [-1, 1]) ib(P, cx, 0, cz + s * len / 2, 0.06, 1.65, 0.06, TL.metal, 0x8A8F99);
        ib(P, cx, 1.6, cz, 0.05, 0.05, len, TL.metal, 0x8A8F99);
        const n = Math.max(3, Math.round(len / 0.22));
        for (let k = 0; k < n; k++) ib(P, cx, 0.85, cz - len / 2 + 0.15 + k * (len - 0.3) / (n - 1), 0.5, 0.72, 0.07, TL.paint, IN_COLORS[k % IN_COLORS.length]);
        P.cols.push({ minx: cx - 0.3, maxx: cx + 0.3, minz: cz - len / 2, maxz: cz + len / 2 });
      };
      for (const sx of [-1, 1]) for (const z of spread(R.size, -hd + 2.4, hd - 1.8)) rack(sx * x, z, 1.4);
      // 鏡子（東牆）、展示桌（門口兩邊）、模特兒
      ibw(P, 'E', hw - 0.05, 0.6, -0.6, 0.06, 1.7, 0.9, TL.metal, 0xC9A227); ibw(P, 'E', hw - 0.09, 0.7, -0.6, 0.02, 1.5, 0.74, TL.white, 0xDDEEF5);
      if (R.size >= 2) for (const sx of [-1, 1]) { inTable(P, sx * 1.9, hd - 1.0, 1.0, 0.6, 0xE6D2B0, 0.6); for (let k = 0; k < 3; k++) ib(P, sx * 1.9 - 0.3 + k * 0.3, 0.68, hd - 1.0, 0.24, 0.12, 0.3, TL.paint, IN_COLORS[k + 1]); }
      ib(P, -(hw - 0.6), 0, hd - 0.6, 0.12, 0.8, 0.12, TL.white, 0xF4F4F4, true);
      ib(P, -(hw - 0.6), 0.8, hd - 0.6, 0.42, 0.55, 0.26, TL.paint, 0xE8B52E); ib(P, -(hw - 0.6), 1.35, hd - 0.6, 0.22, 0.22, 0.22, TL.white, 0xF4F4F4);
      P.feats.add('racks');
    } },
  education: { floor: TL.plank, floorC: 0x9C7A55, wallC: 0xF3EEDF, accent: 0x4C5FC1, sign: '#4C5FC1', counterC: 0x7A5A3A,
    furnish(P, R) {
      const hw = R.w / 2, hd = R.d / 2, x = sideX(R), len = R.d - 2.0;
      inShelf(P, -hw + 0.25, -0.4, len, 'E', TL.shopWinB_books, 0x7A5A3A, 2.3);
      inShelf(P, hw - 0.25, -0.4, len, 'W', TL.shopWinB_books, 0x7A5A3A, 2.3);
      const nw = hw - 1.75;
      if (nw > 0.6) for (const sx of [-1, 1]) inShelf(P, sx * (1.55 + nw / 2), -hd + 0.25, nw, 'S', TL.shopWinB_books, 0x7A5A3A, 2.3);
      const tables = R.size === 1 ? [[-1, 0.4]] : R.size === 2 ? [[-1, 0.4], [1, 0.4]] : [[-1, -0.6], [1, -0.6], [-1, 1.8], [1, 1.8]];
      for (const [sx, z] of tables) { const tx = sx * (x - 0.2); inTable(P, tx, z, 1.0, 0.8, 0xB08D63); inChair(P, tx, z + 0.75, 'N', 0x8A6A45); inChair(P, tx, z - 0.75, 'S', 0x8A6A45); }
      inRug(P, 0, 0.4, 1.6, R.d - 4.2, 0x6F7FD6);
      // [12/14] 補擺設：門口右邊的新書平台（一疊一疊的書＋推薦小卡；貼著南牆：往北放大店前面那條走道會窄到過不去）、每張看書桌一盞檯燈、西北角拿高處書的踏凳
      const bx = 1.7, bz = hd - 0.45;
      inTable(P, bx, bz, 1.0, 0.6, 0x8A6A45, 0.6);
      for (let k = 0; k < 4; k++) {
        const px = bx - 0.36 + k * 0.24, n = 2 + (k % 3);
        for (let j = 0; j < n; j++) ib(P, px, 0.68 + j * 0.05, bz - 0.04 + (j % 2) * 0.02, 0.18, 0.05, 0.24, TL.paint, IN_COLORS[(k * 3 + j) % IN_COLORS.length]);
      }
      ib(P, bx + 0.36, 0.68, bz + 0.2, 0.16, 0.2, 0.02, TL.white, 0xFFF3C4);
      for (const [sx, z] of tables) {
        const lx = sx * (x - 0.2) + 0.35, lz = z - 0.25;
        ib(P, lx, 0.8, lz, 0.14, 0.03, 0.14, TL.metal, 0x2B2F3A);
        ib(P, lx, 0.83, lz, 0.025, 0.32, 0.025, TL.metal, 0x2B2F3A);
        ib(P, lx - 0.06, 1.12, lz, 0.16, 0.08, 0.12, TL.paint, 0xFFE2A8);
      }
      const sx2 = -(hw - 0.85), sz2 = -hd + 1.0;
      ib(P, sx2, 0, sz2, 0.5, 0.25, 0.4, TL.plank, 0xB08D63, true);
      ib(P, sx2, 0.25, sz2 - 0.1, 0.5, 0.25, 0.2, TL.plank, 0xB08D63);
      P.feats.add('bookProps');
      P.feats.add('bookshelves');
    } },
  medical: { floor: TL.slab, floorC: 0xEEF6F7, wallC: 0xFFFFFF, accent: 0x2DB3C2, sign: '#2DB3C2', counterC: 0xFFFFFF,
    furnish(P, R) {
      const hw = R.w / 2, hd = R.d / 2;
      for (const z of spread(2 + R.size, -hd + 2.4, hd - 1.0)) inChair(P, -hw + 0.5, z, 'E', 0x2DB3C2);
      const beds = R.size >= 2 ? [-0.9, 1.5] : [0.2];
      for (const z of beds) {
        ib(P, hw - 0.75, 0, z, 0.95, 0.5, 1.9, TL.white, 0xF4F7F8, true);
        ib(P, hw - 0.75, 0.5, z + 0.25, 0.9, 0.12, 1.3, TL.paint, 0x7FD3DC);
        ib(P, hw - 0.75, 0.5, z - 0.7, 0.6, 0.16, 0.35, TL.white, 0xFFFFFF);
        ib(P, hw - 1.55, 0, z, 0.06, 1.8, 1.8, TL.paint, 0xBDEBEF, true);
      }
      // 藥櫃（北牆右邊）：白色，青綠十字
      const cx = hw - 1.0;
      ib(P, cx, 0, -hd + 0.3, 0.9, 1.6, 0.5, TL.white, 0xF7F9FA, true);
      ib(P, cx, 0.95, -hd + 0.56, 0.42, 0.12, 0.02, TL.paint, 0x2DB3C2); ib(P, cx, 0.8, -hd + 0.56, 0.12, 0.42, 0.02, TL.paint, 0x2DB3C2);
      // [12/13] 叫號燈＋門口左邊的抽號碼機：叫到號碼到櫃台領藥（跟稅務同一套）；[12/14] 叫號燈從藥櫃上面改到店名招牌左邊（手機直拿放右邊會被擋住）
      inQueue(P, QUEUE_SIGN_X, -1.7, hd - 0.55, '#167A86', QUEUE_WORDS.medical);
      inPlant(P, -hw + 0.5, -hd + 0.5, true);
      // [12/9] 補擺設：視力表（[12/14] 改到北牆右邊、藥櫃上面：左邊給叫號燈）、飲水機（西南角，候診椅旁）、門口右邊小盆栽
      const ex = cx;
      inBoard(P, 'N', ex, 1.75, 0.62, 0.95, 0x2DB3C2, 0xFFFFFF);
      for (let k = 0; k < 5; k++) ibw(P, 'N', ex, 2.42 - k * 0.14, -hd + 0.11, 0.36 - k * 0.06, 0.05, 0.02, TL.paint, 0x2B2F3A);
      const wx = -hw + 0.47, wz = hd - 0.4;
      ib(P, wx, 0, wz, 0.38, 1.0, 0.36, TL.white, 0xF4F7F8, true);
      ib(P, wx, 1.0, wz, 0.26, 0.38, 0.26, TL.paint, 0x9FD8F0);
      ib(P, wx + 0.21, 0.66, wz - 0.06, 0.04, 0.06, 0.06, TL.paint, 0x2DB3C2); ib(P, wx + 0.21, 0.66, wz + 0.06, 0.04, 0.06, 0.06, TL.paint, 0xF28C28);
      inPlant(P, hw - 0.5, hd - 0.5, false);
      // 走道鋪一條淡青色長地毯（門口地墊北邊到櫃台前；平的，不擋路）
      inRug(P, 0, 0.3, 1.2, R.d - 2.4, 0xCDEFF2);
      P.feats.add('beds');
    } },
  social: { floor: TL.plank, floorC: 0xB08D63, wallC: 0xF6EEDC, accent: 0xB39DDB, sign: '#7E6BB5', counterC: 0x8A6A45,
    furnish(P, R) {
      const hw = R.w / 2, hd = R.d / 2, x = sideX(R);
      for (const sx of [-1, 1]) for (const z of spread(R.size, -hd + 2.3, hd - 1.6)) {
        const tx = sx * x;
        inTable(P, tx, z, 0.9, 0.9, 0x8A6A45, 0.36);
        for (const [dx, dz] of [[0, 0.75], [0, -0.75], [0.75, 0], [-0.75, 0]]) ib(P, tx + dx, 0, z + dz, 0.48, 0.1, 0.48, TL.paint, 0xB39DDB);
        ib(P, tx, 0.44, z, 0.18, 0.16, 0.18, TL.paint, 0x8A5A34); ib(P, tx + 0.22, 0.44, z + 0.12, 0.08, 0.08, 0.08, TL.white, 0xFFFFFF); ib(P, tx - 0.2, 0.44, z - 0.14, 0.08, 0.08, 0.08, TL.white, 0xFFFFFF);
        inHang(P, tx, z, 2.0, 0.3, 0.3, 0xFFE2A8);
      }
      for (const [sx, sz] of [[-1, 1], [1, 1], [-1, -1]]) for (let k = 0; k < 3; k++) ib(P, sx * (hw - 0.35) + (k - 1) * 0.12, 0, sz * (hd - 0.4) + (k % 2) * 0.1, 0.08, 2.0 + k * 0.25, 0.08, TL.leaf, 0x6DBE5A, k === 1);
      ibw(P, 'W', -hw + 0.03, 0.9, -0.5, 0.02, 1.6, 0.6, TL.white, 0xFBF7EE); ibw(P, 'W', -hw + 0.05, 1.0, -0.5, 0.02, 1.4, 0.12, TL.paint, 0xB39DDB);
      P.feats.add('teaTables');
    } },
  other: { floor: TL.concrete, floorC: 0xCFC8BC, wallC: 0xF0EBE3, accent: 0xBFA98A, sign: '#8A7556', counterC: 0x9A8A6A,
    furnish(P, R) {
      const hw = R.w / 2, hd = R.d / 2, bl = Math.min(3.2, R.d - 2.8);
      inTable(P, -hw + 0.5, 0, 0.8, bl, 0xA88A62, 0.85);
      ib(P, -hw + 0.5, 0.93, -bl / 2 + 0.4, 0.3, 0.2, 0.25, TL.metal, 0x6E7681); ib(P, -hw + 0.55, 0.93, 0.2, 0.4, 0.25, 0.3, TL.paint, 0xBFA98A); ib(P, -hw + 0.45, 0.93, bl / 2 - 0.5, 0.08, 0.06, 0.45, TL.metal, 0x5A5F6B);
      ibw(P, 'W', -hw + 0.05, 1.3, 0, 0.06, 1.2, bl, TL.plank, 0xD9BF94);   // 工具板離牆 2 cm（背面不跟窗戶背面同平面）
      for (let k = 0; k < 5; k++) ibw(P, 'W', -hw + 0.08, 1.5 + (k % 2) * 0.4, -bl / 2 + 0.4 + k * (bl - 0.8) / 4, 0.04, 0.35, 0.08, TL.metal, 0x5A5F6B);
      // 畫架（右邊）
      const ex = sideX(R), ez = 0.2;
      for (const s of [-1, 1]) ib(P, ex + s * 0.3, 0, ez, 0.06, 1.6, 0.06, TL.plank, 0x8A6A45);
      ib(P, ex, 0, ez + 0.35, 0.06, 1.5, 0.06, TL.plank, 0x8A6A45);
      ib(P, ex, 0.75, ez - 0.05, 0.9, 0.7, 0.04, TL.white, 0xFFFFFF);
      ib(P, ex, 1.15, ez - 0.08, 0.8, 0.22, 0.02, TL.paint, 0x8EC5F0); ib(P, ex, 0.82, ez - 0.08, 0.8, 0.3, 0.02, TL.paint, 0x8CC152);
      P.cols.push({ minx: ex - 0.4, maxx: ex + 0.4, minz: ez - 0.15, maxz: ez + 0.45 });
      for (let k = 0; k < R.size + 1; k++) inCrate(P, hw - 0.5, hd - 0.6 - k * 0.7, 0.55);
      if (R.size >= 2) inCrate(P, hw - 0.5, hd - 0.6, 0.45, 0xB88552, 0.55);
      // [12/9] 補擺設：工作台的椅凳、吊燈、東北角放油漆罐的矮櫃、北牆左邊的時鐘
      inStool(P, -hw + 1.25, 0.6, 0xBFA98A);
      inHang(P, -hw + 0.55, 0, 2.05, 0.5, 0.5, 0xFFE2A8);
      inShelf(P, hw - 0.9, -hd + 0.25, 1.0, 'S', TL.plank, 0x8A6A45, 0.9, 0.4);
      for (let k = 0; k < 3; k++) {
        const cx = hw - 1.25 + k * 0.33;
        ib(P, cx, 0.9, -hd + 0.27, 0.22, 0.26, 0.22, TL.metal, 0xC8CDD6);
        ib(P, cx, 1.03, -hd + 0.27 + 0.111, 0.16, 0.1, 0.02, TL.paint, IN_COLORS[k]);
      }
      const ckx = -(hw - 1.0);
      ibw(P, 'N', ckx, 2.0, -hd + 0.03, 0.46, 0.46, 0.06, TL.plank, 0x8A6A45);
      ibw(P, 'N', ckx, 2.04, -hd + 0.07, 0.38, 0.38, 0.02, TL.white, 0xFFFFFF);
      ibw(P, 'N', ckx, 2.22, -hd + 0.09, 0.03, 0.14, 0.02, TL.paint, 0x2B2F3A); ibw(P, 'N', ckx + 0.075, 2.22, -hd + 0.09, 0.12, 0.03, 0.02, TL.paint, 0x2B2F3A);
      // [12/12] 再補：畫架下面的防塵布（滴了幾點顏料）、畫架旁的筆刷桶、油漆罐矮櫃上面的草稿板、門口左邊靠著南牆的三幅畫
      inRug(P, ex, ez + 0.15, 1.2, 1.0, 0xEFE6D3);
      for (const [dx, dz, c] of [[-0.38, -0.28, IN_COLORS[0]], [0.34, 0.36, IN_COLORS[1]], [0.12, -0.32, IN_COLORS[2]], [-0.2, 0.38, IN_COLORS[5]]]) ib(P, ex + dx, 0.02, ez + 0.15 + dz, 0.12, 0.004, 0.1, TL.paint, c);
      const bx = ex + 0.85, bz = ez - 0.1;
      ib(P, bx, 0, bz, 0.26, 0.3, 0.26, TL.metal, 0x9AA3AE, true);
      ib(P, bx, 0.3, bz, 0.3, 0.03, 0.3, TL.metal, 0x7D8794);
      for (const [dx, dz, hh, c] of [[-0.06, -0.04, 0.36, IN_COLORS[0]], [0.05, 0.03, 0.42, IN_COLORS[1]], [0.0, -0.07, 0.3, IN_COLORS[2]]]) {
        ib(P, bx + dx, 0.2, bz + dz, 0.03, hh, 0.03, TL.plank, 0xC89B6A);
        ib(P, bx + dx, 0.2 + hh, bz + dz, 0.045, 0.06, 0.045, TL.paint, c);
      }
      const sbx = hw - 0.9;
      inBoard(P, 'N', sbx, 1.35, 1.0, 0.7, 0x8A6A45, 0xF2EBDD);
      for (const [px, py, c] of [[-0.24, 1.66, IN_COLORS[0]], [0.2, 1.7, IN_COLORS[2]], [0.0, 1.45, IN_COLORS[5]]]) {
        ibw(P, 'N', sbx + px, py, -hd + 0.11, 0.3, 0.22, 0.02, TL.white, 0xFFFFFF);
        ibw(P, 'N', sbx + px, py + 0.05, -hd + 0.125, 0.16, 0.1, 0.01, TL.paint, c);
      }
      // 三幅畫靠在西牆（工作台南邊）、畫面朝東：預設鏡頭從南邊看得到畫的那一面
      const cvz = Math.max(2.1, hd - 1.0);
      for (const [dx, w, hh, dz, c] of [[0.09, 0.8, 1.0, 0, IN_COLORS[4]], [0.16, 0.65, 0.8, 0.05, IN_COLORS[1]], [0.23, 0.5, 0.6, -0.05, IN_COLORS[3]]]) {
        ib(P, -hw + dx, 0, cvz + dz, 0.04, hh, w, TL.plank, 0xD9BF94);
        ib(P, -hw + dx + 0.025, 0.08, cvz + dz, 0.01, hh - 0.16, w - 0.12, TL.paint, c);
      }
      P.cols.push({ minx: -hw, maxx: -hw + 0.3, minz: cvz - 0.45, maxz: cvz + 0.45 });
      P.feats.add('workbench');
      P.feats.add('studioProps');
    } },
  vehicle: { floor: TL.concrete, floorC: 0xB8BCC2, wallC: 0xE6E9EE, accent: 0x5D6D7E, sign: '#5D6D7E', counterC: 0x5D6D7E,
    furnish(P, R) {
      const hw = R.w / 2, hd = R.d / 2, x = sideX(R) + 0.1;
      const lift = (cx, carHex) => {
        for (const s of [-1, 1]) ib(P, cx + s * 0.75, 0, 0, 0.18, 1.9, 0.18, TL.metal, 0x3B6EA8);
        ib(P, cx, 0.85, 0, 1.3, 0.1, 2.3, TL.metal, 0x8A8F99);
        ib(P, cx, 1.17, 0, 1.0, 0.42, 2.1, TL.paint, carHex); ib(P, cx, 1.59, 0.1, 0.9, 0.36, 1.0, TL.win, 0xCFE3F5);
        for (const [dx, dz] of [[-0.5, -0.65], [0.5, -0.65], [-0.5, 0.65], [0.5, 0.65]]) ib(P, cx + dx, 0.95, dz, 0.16, 0.4, 0.4, TL.paint, 0x2B2B35);
        ib(P, cx, 0.005, 0, 1.6, 0.01, 2.7, TL.paint, 0xFFD166);
        P.cols.push({ minx: cx - 0.85, maxx: cx + 0.85, minz: -1.15, maxz: 1.15 });
      };
      lift(-x, 0x3B82C4);
      if (R.size >= 2) lift(x, 0x2FA36B);
      const tx = R.size >= 2 ? -x : x;
      for (let s = 0; s < 3; s++) for (let k = 0; k < 3; k++) ib(P, tx - 0.7 + s * 0.7, k * 0.24, hd - 0.9, 0.6, 0.22, 0.6, TL.paint, 0x2B2B35, k === 0);
      ib(P, hw - 0.3, 0, -hd + 1.0, 0.5, 1.1, 1.2, TL.metal, 0x3B6EA8, true);
      for (let k = 0; k < 3; k++) ib(P, hw - 0.56, 0.2 + k * 0.3, -hd + 1.0, 0.02, 0.04, 1.0, TL.white, 0xDDE3EA);
      for (const dz of [0, 0.7]) ib(P, -hw + 0.45, 0, -hd + 0.5 + dz, 0.6, 0.9, 0.6, TL.paint, 0x3B6EA8, true);
      // [12/15] 補擺設：北牆、店名招牌左邊的工具板（面向鏡頭：扳手、槌子、起子、捲尺）；每台升降機前面兩個三角錐；櫃台右邊的工具推車
      const pgx = -2.4;
      ibw(P, 'N', pgx, 1.2, -hd + 0.05, 1.2, 0.9, 0.04, TL.plank, 0xC8A87A);
      // 扳手三支（深灰、上面開口）、槌子、起子兩支、黃色捲尺（中間深色）
      for (const [ox, oy, w, h, c] of [[-0.42, 1.5, 0.05, 0.4, 0x5D6D7E], [-0.3, 1.55, 0.05, 0.31, 0x5D6D7E], [-0.18, 1.6, 0.04, 0.24, 0x5D6D7E],
        [0.02, 1.42, 0.04, 0.38, 0xB07A4A], [0.02, 1.8, 0.18, 0.07, 0x5D6D7E], [0.22, 1.45, 0.04, 0.22, 0x8A8F99], [0.22, 1.67, 0.06, 0.14, 0x3B82C4],
        [0.36, 1.45, 0.04, 0.22, 0x8A8F99], [0.36, 1.67, 0.06, 0.14, 0xFFD166], [0.12, 1.28, 0.16, 0.12, 0xFFD166]]) ibw(P, 'N', pgx + ox, oy, -hd + 0.08, w, h, 0.02, TL.metal, c);
      for (const [ox, top] of [[-0.42, 1.9], [-0.3, 1.86], [-0.18, 1.84]]) for (const s of [-1, 1]) ibw(P, 'N', pgx + ox + s * 0.035, top, -hd + 0.08, 0.035, 0.06, 0.02, TL.metal, 0x5D6D7E);
      ibw(P, 'N', pgx + 0.12, 1.31, -hd + 0.0925, 0.06, 0.06, 0.005, TL.metal, 0x2B2B35);
      for (const cx of R.size >= 2 ? [-x, x] : [-x]) for (const sx of [-1, 1]) {
        const ox = cx + sx * 0.6, oz = 1.35;
        ib(P, ox, 0, oz, 0.3, 0.04, 0.3, TL.paint, 0x2B2B35, true);
        ib(P, ox, 0.04, oz, 0.2, 0.16, 0.2, TL.paint, 0xF28C28);
        ib(P, ox, 0.2, oz, 0.15, 0.1, 0.15, TL.white, 0xFFFFFF);
        ib(P, ox, 0.3, oz, 0.11, 0.14, 0.11, TL.paint, 0xF28C28);
      }
      // 推車離北牆 0.55 m（再往前會在後面圍出一條走不到、或剛好 0.75 m 的窄巷）；車身本身就是實心的（碰撞跟看到的同一塊）
      const ctx2 = 2.15, ctz = -hd + 0.8;
      for (const [wx, wz] of [[-0.28, -0.18], [0.28, -0.18], [-0.28, 0.18], [0.28, 0.18]]) ib(P, ctx2 + wx, 0, ctz + wz, 0.08, 0.1, 0.08, TL.paint, 0x2B2B35);
      ib(P, ctx2, 0.1, ctz, 0.7, 0.6, 0.5, TL.metal, 0x3B6EA8, true);
      for (let k = 0; k < 3; k++) ib(P, ctx2, 0.2 + k * 0.17, ctz + 0.255, 0.6, 0.02, 0.01, TL.white, 0xDDE3EA);
      ib(P, ctx2 - 0.15, 0.7, ctz, 0.3, 0.04, 0.06, TL.metal, 0x8A8F99);
      ib(P, ctx2 + 0.18, 0.7, ctz + 0.05, 0.16, 0.06, 0.16, TL.paint, 0xFFD166);
      P.feats.add('garageProps');
      P.feats.add('carLift');
    } },
  stock: { floor: TL.slab, floorC: 0xE4EFE8, wallC: 0xF4FAF6, accent: 0x2FA36B, sign: '#2FA36B', counterC: 0xFFFFFF,
    furnish(P, R) {
      const hw = R.w / 2, hd = R.d / 2, x = sideX(R);
      for (const sx of [-1, 1]) for (const z of spread(R.size, -hd + 2.3, hd - 1.8)) {
        const dx = sx * x;
        inTable(P, dx, z, 1.2, 0.6, 0xF2F4F5);
        ib(P, dx, 0.8, z - 0.18, 0.7, 0.45, 0.06, TL.metal, 0x2B2F3A); ib(P, dx, 0.85, z - 0.14, 0.6, 0.35, 0.02, TL.white, 0x153826);
        for (let k = 0; k < 5; k++) ib(P, dx - 0.24 + k * 0.12, 0.88 + k * 0.05, z - 0.125, 0.1, 0.03, 0.01, TL.paint, 0x5FE0A0);
        inChair(P, dx, z + 0.6, 'N', 0x2FA36B);
      }
      // 大螢幕（西牆）：一路往上的線
      inBoard(P, 'W', -0.4, 1.0, Math.min(3.2, R.d - 2.6), 1.5, 0x2B2F3A, 0x153826);
      for (let k = 0; k < 8; k++) ibw(P, 'W', -hw + 0.11, 1.3 + k * 0.12, -1.7 + k * 0.4, 0.02, 0.06, 0.38, TL.paint, 0x5FE0A0);
      inPlant(P, hw - 0.5, hd - 0.5, true);
      // [12/14] 叫號燈（北牆、店名招牌左邊）＋門口左邊的抽號碼機：叫到號碼到櫃台辦理（跟稅務、醫療同一套）
      inQueue(P, QUEUE_SIGN_X, -1.7, hd - 0.55, '#1F7A50', QUEUE_WORDS.stock);
      P.feats.add('desks');
    } },
  realEstate: { floor: TL.plank, floorC: 0xB07A50, wallC: 0xFAF3E8, accent: 0xB5703C, sign: '#B5703C', counterC: 0x8A5A34,
    furnish(P, R) {
      const hw = R.w / 2, hd = R.d / 2;
      inRug(P, -(hw - 1.6), 0.2, 2.2, 2.4, 0xD9B48A);
      inSofa(P, -hw + 0.45, 0.2, 2.0, 'E', 0x8A5A34);
      inTable(P, -hw + 1.7, 0.2, 0.7, 1.1, 0xC89B6A, 0.4);
      // 信箱牆（東邊）
      const ml = Math.min(2.4, R.d - 3);
      ib(P, hw - 0.2575, 0, 0, 0.485, 1.7, ml, TL.metal, 0xB8BCC2, true);   // 背面離牆 1.5 cm（窗戶背面在 1 cm）
      for (let r = 0; r < 4; r++) for (let k = 0; k < 4; k++) ib(P, hw - 0.51, 0.3 + r * 0.35, -ml / 2 + 0.3 + k * (ml - 0.6) / 3, 0.02, 0.08, 0.3, TL.paint, 0x5A5F6B);
      // 房子模型（門口左邊）
      inTable(P, -1.9, hd - 1.0, 1.0, 0.6, 0xF2EBDD, 0.75);
      for (let k = 0; k < 2; k++) { ib(P, -2.15 + k * 0.5, 0.83, hd - 1.0, 0.3, 0.25, 0.3, TL.white, 0xFFFFFF); ib(P, -2.15 + k * 0.5, 1.08, hd - 1.0, 0.36, 0.1, 0.36, TL.paint, 0xB5703C); }
      if (R.size >= 2) { ibw(P, 'N', hw - 1.2, 0.55, -hd + 0.04, 1.2, 2.0, 0.06, TL.metal, 0xC9CED8); ibw(P, 'N', hw - 1.2, 0.55, -hd + 0.08, 0.04, 2.0, 0.02, TL.paint, 0x8A8F99); }
      inPlant(P, hw - 0.5, hd - 0.5, true);
      // [12/9] 補擺設：北牆左邊的物件照片牆（2×2，每張一棟小房子）、沙發旁的立燈、茶几上的咖啡杯
      const lx = -(hw - 1.25);
      inBoard(P, 'N', lx, 1.05, 1.3, 1.1, 0x8A5A34, 0xFAF3E8);
      for (const [px, py, sky, roof] of [[-0.3, 1.62, 0xBFE3F7, 0xB5703C], [0.3, 1.62, 0xCDEBD5, 0x4C5FC1], [-0.3, 1.18, 0xF7E3C2, 0x2FA36B], [0.3, 1.18, 0xBFE3F7, 0x8A5A34]]) {
        ibw(P, 'N', lx + px, py, -hd + 0.11, 0.5, 0.38, 0.02, TL.paint, sky);
        ibw(P, 'N', lx + px, py + 0.05, -hd + 0.13, 0.22, 0.16, 0.02, TL.white, 0xFFFFFF);
        ibw(P, 'N', lx + px, py + 0.21, -hd + 0.13, 0.28, 0.07, 0.02, TL.paint, roof);
      }
      const fx = -hw + 0.45, fz = -1.35;
      ib(P, fx, 0, fz, 0.3, 0.04, 0.3, TL.metal, 0x5A5F6B, true);
      ib(P, fx, 0.04, fz, 0.05, 1.3, 0.05, TL.metal, 0x5A5F6B);
      ib(P, fx, 1.34, fz, 0.4, 0.32, 0.4, TL.paint, 0xFFE2A8);
      ib(P, -hw + 1.7, 0.48, 0.0, 0.09, 0.09, 0.09, TL.white, 0xFFFFFF);
      // 走道鋪一條米色長地毯（門口地墊北邊到櫃台前；平的，不擋路）
      inRug(P, 0, 0.3, 1.2, R.d - 2.4, 0xE9D7BC);
      P.feats.add('lobby');
    } },
  tax: { floor: TL.slab, floorC: 0xE6E8EC, wallC: 0xF7F8FA, accent: 0x8A94A6, sign: '#6E7890', counterC: 0xC8CDD6,
    furnish(P, R) {
      const hw = R.w / 2, hd = R.d / 2, x = sideX(R);
      for (const sx of [-1, 1]) for (const z of spread(R.size, -hd + 2.6, hd - 1.4)) for (let k = 0; k < 3; k++) inChair(P, sx * x - 0.55 + k * 0.55, z, 'N', 0x8A94A6);
      ib(P, hw - 0.45, 0, hd - 0.9, 0.5, 1.3, 0.8, TL.plank, 0xC8CDD6, true);
      for (let k = 0; k < 3; k++) ib(P, hw - 0.71, 0.4 + k * 0.3, hd - 0.9, 0.02, 0.22, 0.6, TL.white, IN_COLORS[k]);
      // 叫號燈（北牆左邊）＋門口左邊的抽號碼機（[12/12]；12/13 改成跟醫療共用 inQueue，位置、顏色、字都一樣）；北牆右邊的公告欄、西南角盆栽
      inQueue(P, -(hw - 1.1), -1.7, hd - 0.55, '#6E7890', QUEUE_WORDS.tax);
      const nx = hw - 1.2;
      inBoard(P, 'N', nx, 1.15, 1.2, 0.85, 0x8A6A45, 0xD9BF94);
      for (const [px, py, c] of [[-0.33, 1.55, 0xFFFFFF], [0.02, 1.5, 0xFFF3B0], [0.34, 1.56, 0xFFFFFF], [-0.15, 1.27, 0xDDEBFF], [0.25, 1.26, 0xFFFFFF]]) {
        ibw(P, 'N', nx + px, py, -hd + 0.11, 0.24, 0.22, 0.02, TL.white, c);
      }
      inPlant(P, -hw + 0.5, hd - 0.5, false);
      // 櫃台前的黃色等候線（地上的線，不擋路）
      inRug(P, 0, -hd + 1.95, 2.2, 0.08, 0xE8B52E);
      P.feats.add('waitingSeats');
    } },
  taxSaving: { floor: TL.paver, floorC: 0xD8D2C0, wallC: 0xF2FAF5, accent: 0x7BC8A4, sign: '#4FA383', counterC: 0xC8955A, ceil: TL.glassHouse, ceilC: 0xDFF3EA,
    furnish(P, R) {
      const hw = R.w / 2, hd = R.d / 2, len = R.d - 2.2, flowers = [0xFFD166, 0x9B6BFF, 0xFFFFFF, 0xF28C28, 0x6FA8DC];
      for (const sx of [-1, 1]) {
        for (let t = 0; t < 3; t++) ib(P, sx * (hw - 0.25 - t * 0.3), 0, -0.3, 0.3, 0.95 - t * 0.3, len, TL.plank, 0xB07A4A, t === 0);
        P.cols.push({ minx: sx > 0 ? hw - 0.95 : -hw, maxx: sx > 0 ? hw : -hw + 0.95, minz: -0.3 - len / 2, maxz: -0.3 + len / 2 });
        for (let t = 0; t < 3; t++) for (let k = 0; k < Math.floor(len / 0.5); k++) {
          const fx = sx * (hw - 0.25 - t * 0.3), fz = -0.3 - len / 2 + 0.3 + k * 0.5, y = 0.95 - t * 0.3;
          ib(P, fx, y, fz, 0.18, 0.16, 0.18, TL.crate, 0xB07A4A); ib(P, fx, y + 0.16, fz, 0.16, 0.14, 0.16, TL.paint, flowers[(k + t * 2 + (sx > 0 ? 1 : 0)) % flowers.length]);
        }
      }
      if (R.size >= 2) { ib(P, 1.9, 0, 0.6, 1.4, 0.25, 1.1, TL.stone, 0xBFC6C9, true); ib(P, 1.9, 0.2, 0.6, 1.2, 0.06, 0.9, TL.water, 0x7EC8E3); }
      if (R.size >= 3) inPlant(P, -1.9, 1.2, true);
      ib(P, 1.6, 0, -hd + 1.0, 0.3, 0.3, 0.2, TL.metal, 0x7BC8A4); ib(P, 1.82, 0.22, -hd + 1.0, 0.18, 0.05, 0.05, TL.metal, 0x7BC8A4);
      // [12/15] 補擺設（實心的跟旁邊的東西留 ≥ 0.75 m 或 ≤ 0.55 m 的縫，主角 0.70 m 寬才不會卡；有字的牌子面向鏡頭）
      // 門口左邊的花桶架（貼南牆、實心）：木頭底座＋三個鐵桶，每桶一把花：桶口一圈葉子、短莖、三朵比桶子小的花（高低錯開，從上面看才像一把花、不像蓋子）
      const bkx = -1.7, bkz = hd - 0.45;
      ib(P, bkx, 0, bkz, 1.0, 0.25, 0.5, TL.plank, 0xB07A4A, true);
      for (let k = 0; k < 3; k++) {
        const bx = bkx - 0.32 + k * 0.32, c = flowers[(k * 2 + 1) % flowers.length];
        ib(P, bx, 0.25, bkz, 0.22, 0.26, 0.22, TL.metal, 0xA9B0B8);
        ib(P, bx, 0.51, bkz, 0.18, 0.05, 0.18, TL.leaf, 0x4FA35B);
        ib(P, bx, 0.56, bkz, 0.04, 0.12, 0.04, TL.leaf, 0x3E8E4E);
        for (const [dx, dz, y, sz] of [[-0.05, -0.035, 0.66, 0.1], [0.055, 0.025, 0.7, 0.1], [0, 0.065, 0.6, 0.09]]) ib(P, bx + dx, y, bkz + dz, sz, sz, sz, TL.paint, c);
      }
      // 門口右邊的包花檯（貼南牆、實心）：後面一卷牛皮紙、一束包好的花、一捲緞帶
      const wkx = 1.6, wkz = hd - 0.45;
      inTable(P, wkx, wkz, 1.0, 0.6, 0x8A6A45, 0.72);
      ib(P, wkx, 0.8, wkz + 0.2, 0.86, 0.12, 0.12, TL.paint, 0xD9B98C);
      ib(P, wkx - 0.2, 0.8, wkz - 0.06, 0.16, 0.1, 0.3, TL.paint, 0xD9B98C);
      ib(P, wkx - 0.2, 0.9, wkz - 0.06, 0.2, 0.1, 0.1, TL.paint, 0x9B6BFF);
      ib(P, wkx + 0.28, 0.8, wkz - 0.1, 0.1, 0.06, 0.1, TL.paint, 0x6FA8DC);
      // 北牆、店名招牌左邊的小黑板（面向鏡頭）
      P.signs.push({ side: 'N', text: '當季花束', bg: '#2F3B33', w: 1.3, h: 0.5, x: -2.4, y: 2.0, z: -hd + 0.04, ry: 0, role: 'board' });   // 1.3 寬：窄視窗字才看得清楚
      // 兩邊花架上面各吊兩盆（鐵桿從天花板下來、花盆、上面一叢葉子、垂下來三條藤；比人高，不擋路）
      for (const sx of [-1, 1]) for (const hz of [-0.3 - len / 4, -0.3 + len / 4]) {
        const hx = sx * (hw - 0.5), hy = 2.1;
        ib(P, hx, hy + 0.3, hz, 0.03, IN.H - hy - 0.3, 0.03, TL.metal, 0x4A4F5A);   // 桿子從葉子裡面開始（底面不跟葉子底面同一個高度）
        ib(P, hx, hy, hz, 0.3, 0.25, 0.3, TL.crate, 0xB07A4A);
        ib(P, hx, hy + 0.25, hz, 0.36, 0.1, 0.36, TL.leaf, 0x4FA35B);
        for (const [ox, oz, ln] of [[-0.17, 0.05, 0.42], [0.17, -0.04, 0.3], [0.02, 0.17, 0.36]]) ib(P, hx + ox, hy + 0.2 - ln, hz + oz, 0.05, ln, 0.05, TL.leaf, 0x3E8E4E);
      }
      P.feats.add('flowerProps');
      P.feats.add('flowerShelves');
    } },
  entertainment: { floor: TL.paint, floorC: 0xE9DDF7, wallC: 0xF1EAFB, accent: 0x7E57C2, sign: '#7E57C2', counterC: 0x7E57C2,
    furnish(P, R) {
      const hw = R.w / 2, hd = R.d / 2, x = sideX(R);
      // 小旋轉座椅（左）：平台、中間柱、四張小座椅、頂棚
      const cx = -x, cz = 0.2;
      ib(P, cx, 0, cz, 2.0, 0.2, 2.0, TL.paint, 0xFFF3C4, true);
      ib(P, cx, 0.2, cz, 0.12, 1.9, 0.12, TL.metal, 0xF2C14E);
      ib(P, cx, 2.1, cz, 2.2, 0.25, 2.2, TL.paint, 0x7E57C2);
      [[-0.6, -0.6], [0.6, -0.6], [-0.6, 0.6], [0.6, 0.6]].forEach(([dx, dz], k) => { ib(P, cx + dx, 0.2, cz + dz, 0.4, 0.35, 0.4, TL.paint, IN_COLORS[k]); ib(P, cx + dx, 0.55, cz + dz - 0.17, 0.4, 0.35, 0.06, TL.paint, IN_COLORS[k]); });
      // 夾娃娃風的彩球機（右）：四根柱子、頂、裡面的彩球
      const mx = x, mz = -hd + 2.4;
      ib(P, mx, 0, mz, 0.9, 0.9, 0.9, TL.paint, 0x7E57C2, true);
      for (const [dx, dz] of [[-0.42, -0.42], [0.42, -0.42], [-0.42, 0.42], [0.42, 0.42]]) ib(P, mx + dx, 0.9, mz + dz, 0.06, 0.8, 0.06, TL.metal, 0xF2C14E);
      ib(P, mx, 1.7, mz, 0.95, 0.2, 0.95, TL.paint, 0xF2C14E);
      for (let k = 0; k < 9; k++) ib(P, mx - 0.25 + (k % 3) * 0.25, 0.9 + ((k / 3) | 0) * 0.14, mz - 0.25 + ((k * 2) % 3) * 0.25, 0.16, 0.14, 0.16, TL.paint, IN_COLORS[k % IN_COLORS.length]);
      if (R.size >= 2) { ib(P, x, 0, hd - 1.3, 1.6, 0.35, 1.2, TL.paint, 0x7E57C2, true); for (let k = 0; k < 12; k++) ib(P, x - 0.6 + (k % 4) * 0.4, 0.35, hd - 1.7 + ((k / 4) | 0) * 0.4, 0.2, 0.12, 0.2, TL.paint, IN_COLORS[k % IN_COLORS.length]); }
      if (R.size >= 3) for (let k = 0; k < 5; k++) { const bx = -x + 0.8 + (k % 3) * 0.3, bz = hd - 1.0 + ((k / 3) | 0) * 0.3; ib(P, bx, 0, bz, 0.02, 1.8 + (k % 2) * 0.25, 0.02, TL.white, 0xFFFFFF); ib(P, bx, 1.8 + (k % 2) * 0.25, bz, 0.3, 0.36, 0.3, TL.paint, IN_COLORS[k]); }
      P.feats.add('rides');
    } },
  ktv: { floor: TL.paint, floorC: 0x1F2A44, wallC: 0x2A3558, baseC: 0x24406E, accent: 0xF2C14E, sign: '#24406E', counterC: 0x24406E, noWindows: true,
    furnish(P, R) {
      const hw = R.w / 2, hd = R.d / 2, sl = R.d - 3.0, sw = Math.min(3.0, R.d - 2.6);
      inBoard(P, 'W', -0.3, 0.9, sw, 1.6, 0x12151C, 0x3B2A6E);
      // [段 4] 唱歌的位置：螢幕前 1.7 m、面向螢幕
      P.screens.push({ k: P.screens.length, x: -hw + 0.13, z: -0.3, y: 2.25, w: sw - 0.4, spot: [-hw + 1.7, -0.3] });
      for (let k = 0; k < 4; k++) ibw(P, 'W', -hw + 0.11, 1.2 + k * 0.28, -0.3, 0.02, 0.08, 1.6 - k * 0.3, TL.paint, k % 2 ? 0x2DE0E8 : 0x9B6BFF);
      inSofa(P, hw - 0.45, -0.3, sl, 'W', 0x24406E);
      inTable(P, hw - 1.6, -0.3, 0.7, Math.min(1.8, sl - 0.4), 0x12151C, 0.42);
      ib(P, hw - 1.6, 0.5, -0.6, 0.08, 0.08, 0.3, TL.metal, 0x2B2B35); ib(P, hw - 1.5, 0.5, 0.1, 0.08, 0.08, 0.3, TL.metal, 0x2B2B35);
      for (const [side, a] of [['W', 0], ['E', 0], ['N', 0]]) {
        if (side === 'N') { ibw(P, 'N', a, 2.75, -hd + 0.05, R.w - 0.4, 0.06, 0.04, TL.paint, 0x2DE0E8); continue; }
        ibw(P, side, side === 'W' ? -hw + 0.05 : hw - 0.05, 2.75, a, 0.04, 0.06, R.d - 0.4, TL.paint, side === 'W' ? 0x9B6BFF : 0x2DE0E8);
      }
      ib(P, 0, 2.5, 0.2, 0.03, IN.H - 2.5, 0.03, TL.metal, 0x8A8F99); ib(P, 0, 2.2, 0.2, 0.35, 0.35, 0.35, TL.metal, 0xDDE3EA);
      if (R.size >= 2) { ib(P, -hw + 1.0, 0, hd - 1.5, 1.5, 0.2, 1.5, TL.paint, 0x2A3558, true); ib(P, -hw + 1.0, 0.2, hd - 1.5, 0.05, 1.3, 0.05, TL.metal, 0x8A8F99); ib(P, -hw + 1.0, 1.5, hd - 1.5, 0.1, 0.18, 0.1, TL.metal, 0x2B2B35); }
      if (R.size >= 3) for (const s of [-1, 1]) ib(P, -hw + 0.4, 0, -0.3 + s * 1.8, 0.5, 1.6, 0.5, TL.metal, 0x12151C, true);
      // [12/13] 補擺設：螢幕兩邊牆上的小音箱（大店本來就有落地的，不重複）；桌上兩杯飲料（吸管）、點歌平板、面紙盒；門口右邊牆上的服務鈴
      if (R.size < 3) for (const s of [-1, 1]) {
        const az = -0.3 + s * (sw / 2 + 0.35);
        ibw(P, 'W', -hw + 0.12, 1.9, az, 0.2, 0.36, 0.26, TL.metal, 0x12151C);
        ibw(P, 'W', -hw + 0.23, 1.98, az, 0.02, 0.2, 0.18, TL.metal, 0x2B2B35);
      }
      const kx = hw - 1.6;
      for (const [gx, gz, c] of [[kx - 0.15, -1.0, 0x9B6BFF], [kx + 0.15, -0.95, 0x2DE0E8]]) {
        ib(P, gx, 0.5, gz, 0.07, 0.13, 0.07, TL.white, 0xCFE8FF);
        ib(P, gx, 0.63, gz, 0.012, 0.07, 0.012, TL.paint, c);
      }
      ib(P, kx - 0.1, 0.5, -0.2, 0.17, 0.02, 0.24, TL.metal, 0x12151C);
      ib(P, kx - 0.1, 0.52, -0.2, 0.14, 0.006, 0.2, TL.white, 0x2DE0E8);
      ib(P, kx, 0.5, 0.42, 0.2, 0.08, 0.11, TL.white, 0xFFFFFF);
      ib(P, kx, 0.58, 0.42, 0.06, 0.03, 0.04, TL.white, 0xF4F7F8);
      ibw(P, 'S', 1.35, 1.15, hd - 0.03, 0.26, 0.34, 0.04, TL.metal, 0xC9CED8);
      ibw(P, 'S', 1.35, 1.27, hd - 0.06, 0.1, 0.1, 0.02, TL.paint, 0xF2C14E);
      P.feats.add('ktvProps');
      P.feats.add('screen'); P.feats.add('sofa');
    } },
  bowling: { floor: TL.slab, floorC: 0xE4E7EE, wallC: 0xEEF1F8, baseC: 0x24406E, accent: 0xF2C14E, sign: '#24406E', counterC: 0x24406E,
    furnish(P, R) {
      const hw = R.w / 2, hd = R.d / 2, per = R.size, z0 = -hd + 0.25, z1 = hd - 2.2, lz = (z0 + z1) / 2, ll = z1 - z0;
      for (const sx of [-1, 1]) for (let k = 0; k < per; k++) {
        const lx = sx * (1.95 + k * 1.3);
        ib(P, lx, 0, lz, 1.05, 0.04, ll, TL.plank, 0xE8CDA0);
        for (const s of [-1, 1]) ib(P, lx + s * 0.6, 0, lz, 0.14, 0.03, ll, TL.paint, 0x6E7681);
        ib(P, lx, 0.04, z1 - 0.02, 1.05, 0.01, 0.04, TL.paint, 0x24406E);
        // 十支球瓶（三角形，最前面一支朝玩家）：每條球道自己一個 mesh，打保齡球時換成會動的
        const L = { k: P.lanes.length, x: lx, z0, z1, deck: z0 + 1.15 }, pg = new Geo();
        for (const [px, pz] of bowlSpots(L)) inPinShape(pg, px, MG.DECK_Y, pz);
        P.extras.push({ key: 'pins' + L.k, geo: pg });
        P.lanes.push(L);
        P.cols.push({ minx: lx - 0.6, maxx: lx + 0.6, minz: -hd, maxz: z0 + 1.15 });
        ib(P, lx, 0, z1 + 0.8, 0.9, 0.4, 0.4, TL.paint, 0x24406E, true);
        ib(P, lx - 0.25, 0.4, z1 + 0.8, 0.22, 0.22, 0.22, TL.paint, [0x7E57C2, 0x2DB3C2, 0xF2C14E][k % 3]);
      }
      for (const sx of [-1, 1]) inBoard(P, 'N', sx * (2.0 + (per - 1) * 0.65), 2.0, per * 1.2, 0.7, 0x12151C, 0x24406E);
      P.feats.add('lanes'); P.feats.add('pins');
    } },
  billiards: { floor: TL.paint, floorC: 0x35503E, wallC: 0xEDE6D6, baseC: 0x5A3E28, accent: 0xF2C14E, sign: '#24406E', counterC: 0x5A3E28,
    furnish(P, R) {
      const hw = R.w / 2, hd = R.d / 2;
      const spots = R.size === 3 ? [[-2.3, 0.4], [2.3, 0.4], [-4.4, 0.4], [4.4, 0.4]] : R.size === 2 ? [[-2.5, 0.2], [2.5, 0.2]] : [[-2.1, 0.2], [2.1, 0.2]];
      const ballC = [0xFFD166, 0x3B82C4, 0x7E57C2, 0xF28C28, 0x2B2B35, 0x2FA36B];
      for (const [tx, tz] of spots) {
        // [段 4] 球台：檯面 0.95 × 1.95（頂 0.82），四邊木框比檯面高、六個洞；球和吊燈每台自己一個 mesh（打撞球時換成會動的、燈收起來）
        const T = { k: P.tables.length, x: tx, z: tz, HX: 0.475, HZ: 0.975, y: 0.82 }, tg = new Geo();
        ib(P, tx, 0, tz, 1.15, 0.72, 2.15, TL.plank, 0x6B4A30, true);
        ib(P, tx, 0.72, tz, 0.95, 0.1, 1.95, TL.paint, 0x2E8B57);
        for (const s of [-1, 1]) { ib(P, tx + s * 0.525, 0.72, tz, 0.1, 0.15, 2.15, TL.plank, 0x8A5A34); ib(P, tx, 0.72, tz + s * 1.025, 0.95, 0.15, 0.1, TL.plank, 0x8A5A34); }
        for (const [px, pz] of poolPockets(T)) ib(P, tx + px - Math.sign(px) * 0.055, 0.82, tz + pz - Math.sign(pz) * 0.055, 0.13, 0.005, 0.13, TL.paint, 0x12151C);
        for (const b of poolRack(T)) inBall(tg, tx + b.x, 0.82, tz + b.z, b.cue ? 0xFFFFFF : POOL_COLS[b.id - 1]);
        box(tg, { x: tx, y: 2.3, z: tz, w: 0.03, h: IN.H - 2.3, d: 0.03, tile: TL.metal, c: lin(0x4A4F5A) }); box(tg, { x: tx, y: 2.0, z: tz, w: 0.5, h: 0.3, d: 1.4, tile: TL.paint, c: lin(0x2E8B57) });
        P.extras.push({ key: 'tbl' + T.k, geo: tg });
        P.tables.push(T);
      }
      // 球桿架（西牆）
      ibw(P, 'W', -hw + 0.05, 0.6, -1.0, 0.06, 1.6, 1.2, TL.plank, 0x8A5A34);
      for (let k = 0; k < 5; k++) ibw(P, 'W', -hw + 0.1, 0.65, -1.45 + k * 0.22, 0.04, 1.5, 0.04, TL.plank, 0xD9B07A);
      if (R.size >= 2) for (const z of [hd - 1.0]) for (const s of [-1, 1]) inStool(P, s * 2.0, z, 0x8A5A34);
      P.feats.add('poolTables');
    } },
  stadium: { floor: TL.turfTop, floorC: 0x6DBE5A, wall: TL.fan, wallC: 0x3E5A48, baseC: 0x24406E, accent: 0xF2C14E, sign: '#24406E', counterC: 0x24406E, counterAt: 'E', noWindows: true,
    furnish(P, R) {
      const hw = R.w / 2, hd = R.d / 2;
      const lanes = R.size >= 3 ? [0, -hw / 2 - 0.4] : [0];
      for (const lx of lanes) {
        const hz = hd - 2.5;
        ib(P, lx, 0, hz, 0.45, 0.02, 0.45, TL.white, 0xFFFFFF);
        for (const s of [-1, 1]) { ib(P, lx + s * 0.62, 0, hz, 0.05, 0.015, 1.3, TL.white, 0xFFFFFF); ib(P, lx + s * 0.62, 0, hz - 0.62, 0.55, 0.015, 0.05, TL.white, 0xFFFFFF); ib(P, lx + s * 0.62, 0, hz + 0.62, 0.55, 0.015, 0.05, TL.white, 0xFFFFFF); }
        // 投球機＋前面的護網（中間一個小洞讓球出來）
        ib(P, lx, 0, -hd + 1.0, 0.7, 0.9, 0.7, TL.metal, 0x3B6EA8, true); ib(P, lx, 0.9, -hd + 1.0, 0.55, 0.5, 0.15, TL.metal, 0x8A8F99);
        const sz = -hd + 2.0;
        for (const s of [-1, 1]) ib(P, lx + s * 0.425, 0, sz, 0.45, 1.6, 0.06, TL.fan, 0x3E5A48);
        ib(P, lx, 0, sz, 0.4, 0.85, 0.06, TL.fan, 0x3E5A48); ib(P, lx, 1.35, sz, 0.4, 0.25, 0.06, TL.fan, 0x3E5A48);
        for (const y of [0.83, 1.33]) ib(P, lx, y, sz, 0.44, 0.03, 0.08, TL.metal, 0x8A8F99);
        P.cols.push({ minx: lx - 0.65, maxx: lx + 0.65, minz: sz - 0.03, maxz: sz + 0.03 });
        ib(P, lx - 0.9, 0, -hd + 1.0, 0.45, 0.45, 0.45, TL.crate, 0xC8955A, true);
        // 北牆上的「全壘打」看板（打擊練習打中看板＝全壘打）
        const C = { k: P.cages.length, x: lx, hz, mz: -hd + 1.0, sz, tx: lx, ty: 2.3, tw: 0.9, th: 0.45, hw, hd };
        P.signs.push({ side: 'N', text: '全壘打', bg: '#2FA36B', w: C.tw, h: C.th, x: C.tx, y: C.ty, z: -hd + 0.05, ry: 0, role: 'homerun' });
        P.cages.push(C);
      }
      if (lanes.length > 1) ib(P, -hw / 4 - 0.2, 0, -0.5, 0.06, 2.4, R.d - 3.0, TL.fan, 0x3E5A48, true);
      if (R.size >= 2) { inSofa(P, -hw + 0.45, hd - 1.6, 2.2, 'E', 0x24406E); ib(P, -hw + 0.2, 1.15, hd - 2.0, 0.4, 0.05, 1.4, TL.plank, 0x8A5A34); for (let k = 0; k < 3; k++) ib(P, -hw + 0.25, 1.2, hd - 2.4 + k * 0.4, 0.3, 0.22, 0.3, TL.paint, 0x24406E); }
      if (R.size >= 3) P.signs.push({ side: 'N', text: '打擊練習', bg: '#12151C', w: 2.2, h: 0.6, x: hw / 2 + 0.6, y: 2.25, z: -hd + 0.04, ry: 0 });
      P.feats.add('cage'); P.feats.add('homePlate');
    } },
}; }
function insideTheme(sh) { const T = inThemes(); return sh.cat === 'friends' ? T[sh.kind] || T.ktv : T[sh.cat] || T.other; }

// ---------------- 房間外殼＋櫃台 ----------------
function inShell(P, th) {
  const R = P.room, w = R.w, d = R.d, hw = w / 2, hd = d / 2, T = IN.T, H = IN.H, B = IN.BASE, D = IN.DOOR / 2;
  const wallT = th.wall == null ? TL.paint : th.wall, wc = lin(th.wallC), bc = lin(th.baseC || nmul(th.accent, 0.9)), ac = lin(th.accent);
  box(P.geo, { x: 0, y: -0.25, z: 0, w: w + 2 * T, h: 0.25, d: d + 2 * T, tile: th.floor, c: lin(th.floorC) });
  const seg = (geo, x, z, sw, sd, y0, y1, c, tile) => box(geo, { x, y: y0, z, w: sw, h: y1 - y0, d: sd, tile: tile == null ? wallT : tile, c });
  // 北、東、西（牆腳一直看得到；上半段跟著那面牆）
  seg(P.geo, 0, -hd - T / 2, w + 2 * T, T, 0, B, bc, TL.paint); seg(P.wall.N, 0, -hd - T / 2, w + 2 * T, T, B, H, wc);
  seg(P.geo, hw + T / 2, 0, T, d, 0, B, bc, TL.paint); seg(P.wall.E, hw + T / 2, 0, T, d, B, H, wc);
  seg(P.geo, -hw - T / 2, 0, T, d, 0, B, bc, TL.paint); seg(P.wall.W, -hw - T / 2, 0, T, d, B, H, wc);
  // 南（門口 1.6 m；門楣 2.4 m）
  const sw = hw + T - D;
  for (const sx of [-1, 1]) { const cx = sx * (D + sw / 2); seg(P.geo, cx, hd + T / 2, sw, T, 0, B, bc, TL.paint); seg(P.wall.S, cx, hd + T / 2, sw, T, B, H, wc); }
  seg(P.wall.S, 0, hd + T / 2, IN.DOOR, T, 2.4, H, wc);
  // 牆腳上緣一圈點綴色
  // [12/6] 貼著牆面（不插進牆裡）、四條互不重疊：不然上緣會跟牆腳頂面疊在同一個平面上閃爍
  seg(P.geo, 0, -hd + 0.025, w, 0.05, B - 0.08, B, ac, TL.paint);
  seg(P.geo, hw - 0.025, 0, 0.05, d - 0.1, B - 0.08, B, ac, TL.paint); seg(P.geo, -hw + 0.025, 0, 0.05, d - 0.1, B - 0.08, B, ac, TL.paint);
  for (const sx of [-1, 1]) seg(P.geo, sx * (D + 0.04 + (hw - D - 0.04) / 2), hd - 0.025, hw - D - 0.04, 0.05, B - 0.08, B, ac, TL.paint);   // 從門框外緣開始
  // 門框（深色）、地墊、門外一小塊地
  // [12/6] 柱子往門洞裡突出 8 cm、埋進牆裡 4 cm；門楣比門上那段牆低一點：都不跟牆面落在同一個平面上（之前會閃出鋸齒白邊）
  const fc = lin(0x5A3E28);
  for (const sx of [-1, 1]) { seg(P.geo, sx * (D - 0.02), hd + T / 2, 0.12, T + 0.06, 0, B + 0.02, fc, TL.plank); seg(P.wall.S, sx * (D - 0.02), hd + T / 2, 0.12, T + 0.06, B + 0.02, 2.36, fc, TL.plank); }
  seg(P.wall.S, 0, hd + T / 2, IN.DOOR + 0.2, T + 0.06, 2.34, 2.5, fc, TL.plank);
  box(P.geo, { x: 0, y: 0, z: hd - 0.45, w: 1.3, h: 0.02, d: 0.7, tile: TL.paint, c: ac });
  box(P.geo, { x: 0, y: -0.25, z: hd + T + 0.7, w: 2.4, h: 0.25, d: 1.4, tile: TL.paver, c: lin(0xE4DCCB) });
  // 窗（東西牆上半段，亮的）
  if (!th.noWindows) for (const [side, x] of [['E', hw - 0.03], ['W', -hw + 0.03]]) for (const z of spread(Math.max(1, R.size), -hd + 1.4, hd - 1.8)) box(P.wall[side], { x, y: 1.25, z, w: 0.04, h: 1.0, d: 1.1, tile: TL.winLit, c: WHITE });
  // 天花板（第一人稱才看得到）＋兩盞燈
  box(P.ceil, { x: 0, y: H, z: 0, w: w + 2 * T, h: 0.2, d: d + 2 * T, tile: th.ceil == null ? TL.white : th.ceil, c: lin(th.ceilC || 0xF4EFE6) });
  for (const z of [-hd / 2, hd / 2]) box(P.ceil, { x: 0, y: H - 0.06, z, w: 1.2, h: 0.06, d: 0.3, tile: TL.white, c: lin(0xFFF6D8) });
  // 碰撞：四面牆（門口也擋住，出去要按空白鍵）
  P.cols.push({ minx: -hw - T, maxx: hw + T, minz: -hd - T, maxz: -hd }, { minx: -hw - T, maxx: hw + T, minz: hd, maxz: hd + T },
    { minx: hw, maxx: hw + T, minz: -hd - T, maxz: hd + T }, { minx: -hw - T, maxx: -hw, minz: -hd - T, maxz: hd + T });
  // 出口牌子（南牆裡面，門的上方）
  P.signs.push({ side: 'S', text: '出口', bg: '#2FA36B', w: 0.9, h: 0.36, x: 0, y: 2.7, z: hd - 0.05, ry: Math.PI, role: 'exit' });   // 在門楣上面、往前一點
}
function inCounter(P, th, sh) {
  const R = P.room, hw = R.w / 2, hd = R.d / 2, cc = th.counterC, top = nmul(cc, 0.8);
  if (th.counterAt === 'E') {
    const x = hw - 0.6, z = hd - 2.6;
    ib(P, x, 0, z, 0.7, 1.0, 2.2, null, cc, true, tilesFront(TL.plank, th.counterFront || TL.plank, 'W'));
    ib(P, x, 1.0, z, 0.85, 0.08, 2.4, TL.plank, top);
    P.signs.push({ side: 'E', text: sh.name, bg: th.sign, w: 2.4, h: 0.62, x: hw - 0.03, y: 2.05, z, ry: -Math.PI / 2, role: 'shopname' });
    P.counter = { x, z, spot: [x - 0.35 - 0.7, z] };
  } else {
    const z = -hd + 1.0;
    ib(P, 0, 0, z, 2.6, 1.0, 0.7, null, cc, true, tilesFront(TL.plank, th.counterFront || TL.plank, 'S'));
    ib(P, 0, 1.0, z, 2.8, 0.08, 0.85, TL.plank, top);
    P.signs.push({ side: 'N', text: sh.name, bg: th.sign, w: 2.8, h: 0.7, x: 0, y: 2.0, z: -hd + 0.03, ry: 0, role: 'shopname' });
    P.counter = { x: 0, z, spot: [0, z + 0.35 + 0.7] };
  }
  P.feats.add('counter');
}

// ---------------- 蓋一間（只在記憶體；走出去就丟掉） ----------------
function insideBuild(sh) {
  const R = Object.assign({ size: clamp(sh.size || 1, 1, 3) }, insideRoom(sh));
  const th = insideTheme(sh), P = inPart();
  P.room = R;
  inShell(P, th);
  inCounter(P, th, sh);
  th.furnish(P, R, sh, th);
  const group = new THREE.Group();
  const main = geoMesh(P.geo, MAT.atlas, 'interior');
  main.castShadow = true; main.receiveShadow = true;
  group.add(main);
  const walls = {};
  for (const side of ['N', 'S', 'E', 'W']) {
    const g = new THREE.Group();
    const m = geoMesh(P.wall[side], MAT.atlas, 'interior');
    m.receiveShadow = true;
    g.add(m);
    group.add(g);
    walls[side] = g;
  }
  const ceil = geoMesh(P.ceil, MAT.atlas, 'interior');
  ceil.visible = false;
  group.add(ceil);
  const extras = {};
  for (const x of P.extras) { const m = geoMesh(x.geo, MAT.atlas, 'interior'); m.castShadow = true; m.receiveShadow = true; group.add(m); extras[x.key] = m; }
  const signs = [];
  for (const s of P.signs) {
    const m = makeSign(s.text, s.bg, s.w, s.h, { role: s.role || 'room' });
    m.position.set(s.x, s.y, s.z);
    if (s.ry) m.rotation.y = s.ry;
    (walls[s.side] || group).add(m);
    signs.push(m);
  }
  return { R, th, group, walls, ceil, signs, cols: P.cols, counter: P.counter, feats: [...P.feats], lanes: P.lanes, cages: P.cages, tables: P.tables, screens: P.screens, extras, ticket: P.ticket || null, queueWords: P.queueWords || null };
}
function disposeInside(S) {
  S.group.traverse(o => { if (o.isMesh && o.geometry && !o.userData.sign) o.geometry.dispose(); });
  for (const m of S.signs) { if (m.geometry) m.geometry.dispose(); releaseSign(m.userData.sign); }
}

// ---------------- 走進去、走出來 ----------------
let inFadeEl = null;
function insideFade() {
  if (reduceMotion() || !el.canvas) return;
  if (!inFadeEl) { inFadeEl = h('div', { class: 'in-fade', 'aria-hidden': 'true' }); el.canvas.insertAdjacentElement('afterend', inFadeEl); }
  inFadeEl.classList.remove('go'); void inFadeEl.offsetWidth; inFadeEl.classList.add('go');
}
// opt.preview：測試看擺設用（不是真的店；走出來回到原地）
function enterShop(id, opt) {
  if (inShop || !renderer || curSheet) return false;
  const sh = (opt && opt.preview) || state.shops.find(s => s.id === id);
  if (!sh) return false;
  const B = insideBuild(sh);
  const ret = { x: player.x, z: player.z, yaw: player.yaw, camYaw: cam.yaw, fpYaw: fpv.yaw, fpPitch: fpv.pitch };
  inShop = { id: sh.id, sh, room: B.R, group: B.group, walls: B.walls, ceil: B.ceil, signs: B.signs, cols: B.cols, counter: B.counter, feats: B.feats,
    lanes: B.lanes, cages: B.cages, tables: B.tables, screens: B.screens, extras: B.extras, ticket: B.ticket,
    exit: [0, B.R.d / 2 - 0.45], ret, saved: [], townCols: colliders, bg: scene.background, fog: scene.fog, preview: !!(opt && opt.preview) };
  // [12/12] 稅務的叫號燈：從這間店自己的號碼開始（每間不一樣，走出去就丟掉，不存）
  const qs = B.signs.find(m => m.userData.signRole === 'queue');
  inShop.queue = qs ? { sign: qs, now: queueStart(sh.id), t: 0, mine: null, called: null, k: 0, words: B.queueWords || QUEUE_WORDS.tax } : null;
  if (qs) setSignText(qs, queueText(inShop.queue.now));
  colliders = B.cols;
  scene.add(B.group);
  scene.background = new THREE.Color(IN.BG); scene.fog = null;
  player.x = 0; player.z = B.R.d / 2 - 1.6; player.y = 0; player.vx = player.vz = 0; player.yaw = 0;
  fpv.yaw = 0; fpv.pitch = FP_PITCH; cam.yaw = 0;
  camFx.on = false; camFx.w = 0;
  insideTick();
  applyViewVisibility(); syncPlayerMesh();
  updateCamera(0, true);
  insideTick();
  mapDirty = true; lastPromptKey = '#';
  updateTarget();
  insideFade();
  beep(SND.tick);
  return true;
}
function leaveShop(quiet) {
  const S = inShop;
  if (!S) return false;
  if (mini) endMini(true);
  scene.remove(S.group);
  disposeInside(S);
  for (const [o, v] of S.saved) o.visible = v;
  colliders = S.townCols;
  scene.background = S.bg; scene.fog = S.fog;
  inShop = null;
  cam.yaw = S.ret.camYaw;
  if (!S.preview && state.shops.some(s => s.id === S.id)) placeAtDoor(S.id);
  else { teleportTo(S.ret.x, S.ret.z, S.ret.yaw); fpv.yaw = S.ret.fpYaw; fpv.pitch = S.ret.fpPitch; }
  mapDirty = true; lastPromptKey = '#';
  if (!quiet) { insideFade(); beep(SND.tick); }
  return true;
}
// ---------------- [12/12] 稅務叫號：螢幕上的號碼一號一號往上跳；抽了號碼之後跳快一點，叫到你的號碼會提醒 ----------------
// GAP：平常幾秒跳一號；FAST：手上有號碼時；前面還有 3～5 位。聲音打開時每跳一號「叮咚」一聲。開著對話框時不跳
const QUEUE = { GAP: 9, FAST: 3, AHEAD: 3 };
// [12/13] 叫到號碼之後的那幾句：稅務到櫃台辦事、醫療到櫃台領藥、[12/14] 理財小站到櫃台辦理
const QUEUE_WORDS = {
  tax: { call: '請到櫃台', prompt: '到櫃台辦事', action: '辦事', done: ' 號辦好了', thanks: '謝謝你耐心等候' },
  medical: { call: '請到櫃台領藥', prompt: '到櫃台領藥', action: '領藥', done: ' 號領好藥了', thanks: '保重身體' },
  // [12/14] 理財小站
  stock: { call: '請到櫃台辦理', prompt: '到櫃台辦理', action: '辦理', done: ' 號辦好了', thanks: '謝謝你耐心等候' },
};
const queuePad = n => String(n).padStart(4, '0');
const queueText = n => queuePad(n);   // 叫號燈只寫四位數（字才夠大）
function queueStart(id) {
  let h = 0;
  for (const ch of String(id || '')) h = (h * 31 + ch.codePointAt(0)) >>> 0;
  return 100 + h % 80;
}
// force：測試快轉（insideSim）；frozen：測試把真的時間停住（insideFreeze），只用快轉算
function insideLive(dt, force) {
  const S = inShop, Q = S && S.queue;
  if (!Q || mini || curSheet || (Q.frozen && !force)) return;
  Q.t += dt;
  if (Q.t < (Q.mine != null ? QUEUE.FAST : QUEUE.GAP)) return;
  Q.t = 0; Q.now++;
  setSignText(Q.sign, queueText(Q.now));
  if (Q.mine != null && Q.now >= Q.mine) {
    // 叫到你：三聲的「叮咚叮」（跟平常的不一樣）；到櫃台按一下才算辦好（Q.called）
    sfx('chime', 1, 'call');
    toast('輪到 ' + queuePad(Q.mine) + ' 號了', Q.words.call);
    Q.called = Q.mine; Q.mine = null;
    lastPromptKey = '#';
  } else sfx('chime', Q.mine != null ? 0.8 : 0.3);   // 沒抽號碼時小聲一點（站久了不吵）
}
// 抽號碼機：沒有號碼就抽一張（前面還有 3～5 位）；已經有了就再說一次是幾號
function insideTakeTicket() {
  const Q = inShop && inShop.queue;
  if (!Q) return false;
  if (Q.mine != null) { toast('你的號碼是 ' + queuePad(Q.mine), '前面還有 ' + (Q.mine - Q.now) + ' 位'); beep(SND.tick); return true; }
  // [12/14] 已經叫到你了（還沒去櫃台）：再按只是再說一次，不會重抽一張（重抽會把叫到的號碼弄丟、櫃台就不辦了）
  if (Q.called != null) { toast('輪到 ' + queuePad(Q.called) + ' 號了', Q.words.call); beep(SND.tick); return true; }
  const ahead = QUEUE.AHEAD + (Q.k++ % 3);
  Q.mine = Q.now + ahead; Q.t = 0; Q.called = null;
  toast('抽到 ' + queuePad(Q.mine) + ' 號', '前面還有 ' + ahead + ' 位，叫到會提醒你');
  beep(SND.tick);
  lastPromptKey = '#';
  return true;
}

// 每一格畫之前：新加到 scene 的小鎮東西也藏起來；鏡頭那一側的牆上半段藏起來；天花板只在第一人稱
function insideTick() {
  const S = inShop;
  if (!S || !camera) return;
  for (const o of scene.children) {
    if (o === S.group || o === player.group || o === camera || o.isLight || !o.visible) continue;
    o.visible = false; S.saved.push([o, true]);
  }
  const fp = viewMode() === 'first', c = camera.position, hw = S.room.w / 2, hd = S.room.d / 2, m = 0.05;
  S.walls.N.visible = fp || c.z >= -hd + m;
  S.walls.S.visible = fp || c.z <= hd - m;
  S.walls.E.visible = fp || c.x <= hw - m;
  S.walls.W.visible = fp || c.x >= -hw + m;
  S.ceil.visible = fp || (!!mini && c.y < IN.H - 0.1);   // 小遊戲鏡頭比天花板低（打擊練習）：天花板要在
}
// 店裡的目標：櫃台（店家卡）、門口（走出去）
function insideTarget() {
  const S = inShop, pre = isTouch ? '點右下按鈕' : '按空白鍵';
  const dEx = Math.hypot(player.x - S.exit[0], player.z - S.exit[1]);
  const dCo = S.counter ? Math.hypot(player.x - S.counter.spot[0], player.z - S.counter.spot[1]) : 99;
  // [12/12] 稅務叫到你的號碼之後：櫃台先辦事（按一下就辦好），再按才是店家卡
  if (dCo < 1.1 && dCo <= dEx && S.queue && S.queue.called != null)
    return { kind: 'counter', id: S.id + '#counter#q' + S.queue.called, label: '櫃台', prompt: pre + S.queue.words.prompt + '（' + queuePad(S.queue.called) + ' 號）', action: S.queue.words.action };
  if (dCo < 1.1 && dCo <= dEx) return { kind: 'counter', id: S.id + '#counter', label: '櫃台', prompt: pre + (S.preview ? '看看櫃台' : '在櫃台打開店家卡（改名、擴大營業）'), action: '櫃台' };
  // [段 3] 小遊戲：球道前面（犯規線附近）、本壘板旁邊
  for (const L of S.lanes) if (Math.abs(player.x - L.x) < 0.62 && player.z > L.z1 - 1.3 && player.z < L.z1 + 0.6)
    return { kind: 'game', id: S.id + '#lane' + L.k, game: 'bowling', lane: L.k, label: '保齡球道', prompt: pre + '打保齡球（一局 ' + MG.FRAMES + ' 格）', action: '打球' };
  for (const C of S.cages) if (Math.abs(player.x - C.x) < 1.1 && Math.abs(player.z - C.hz) < 0.9)
    return { kind: 'game', id: S.id + '#cage' + C.k, game: 'batting', lane: C.k, label: '打擊區', prompt: pre + '打擊練習（一輪 ' + MG.PITCHES + ' 球）', action: '打擊' };
  for (const T of S.tables) if (Math.hypot(Math.max(0, Math.abs(player.x - T.x) - 0.575), Math.max(0, Math.abs(player.z - T.z) - 1.075)) < 0.7)
    return { kind: 'game', id: S.id + '#table' + T.k, game: 'billiards', lane: T.k, label: '球台', prompt: pre + '打撞球（把 ' + POOL.BALLS + ' 顆彩球打進洞）', action: '撞球' };
  for (const V of S.screens) if (Math.hypot(player.x - V.spot[0], player.z - V.spot[1]) < 1.0)
    return { kind: 'game', id: S.id + '#screen' + V.k, game: 'ktv', lane: V.k, label: '大螢幕', prompt: pre + '選歌、唱歌（跟著節拍按，一首大約 30 秒）', action: '選歌' };
  // [12/12] 稅務的抽號碼機：看離機器（0.42×0.36）多遠，東、北、西三面靠過去都行；門口那一段一律是出口
  if (S.ticket && S.queue) {
    const Q = S.queue, dTk = Math.hypot(Math.max(0, Math.abs(player.x - S.ticket.x) - 0.21), Math.max(0, Math.abs(player.z - S.ticket.z) - 0.18));
    if (dTk < 0.55 && dTk <= dEx && player.x <= -IN.DOOR / 2) return Q.mine != null || Q.called != null
      ? { kind: 'ticket', id: S.id + '#ticket', label: '抽號碼機', prompt: pre + '看你的號碼（' + queuePad(Q.mine != null ? Q.mine : Q.called) + ' 號）', action: '號碼' }
      : { kind: 'ticket', id: S.id + '#ticket', label: '抽號碼機', prompt: pre + '抽號碼', action: '抽號碼' };
  }
  if (dEx < 1.0) return { kind: 'exit', id: S.id + '#exit', label: '出口', prompt: pre + '走出店外', action: '出去' };
  return null;
}
function insideInteract(t) {
  if (t.kind === 'exit') return leaveShop();
  if (t.kind === 'ticket') return insideTakeTicket();
  if (t.kind === 'counter' && inShop.queue && inShop.queue.called != null) {
    const n = inShop.queue.called;
    inShop.queue.called = null;
    toast(queuePad(n) + inShop.queue.words.done, inShop.queue.words.thanks);
    beep(SND.tick);
    lastPromptKey = '#';
    return true;
  }
  if (t.kind === 'counter' && !inShop.preview) return openShopCard(inShop.id);
  if (t.kind === 'game') return t.game === 'ktv' ? openKtvPicker(t.lane, 0) : startMini(t.game, t.lane);   // [12/11] 唱歌先選歌
  return false;
}
// 改名：店裡牆上的招牌也換字
function insideRename(sh) {
  if (!inShop || inShop.id !== sh.id) return;
  inShop.sh = sh;
  for (const m of inShop.signs) if (m.userData.signRole === 'shopname') setSignText(m, sh.name);
}
// 店裡的點（測試掛勾用）：counter、exit、entry 或 [x, z]
function insideGo(spot) {
  const S = inShop;
  if (!S) return false;
  const lm = typeof spot === 'string' && /^(lane|cage|table|screen)(\d+)$/.exec(spot), L = lm && lm[1] === 'lane' ? S.lanes[+lm[2]] : null, C = lm && lm[1] === 'cage' ? S.cages[+lm[2]] : null, Tb = lm && lm[1] === 'table' ? S.tables[+lm[2]] : null, Vs = lm && lm[1] === 'screen' ? S.screens[+lm[2]] : null;
  const p = spot === 'counter' && S.counter ? S.counter.spot : spot === 'exit' ? [S.exit[0], S.exit[1] - 0.2] : spot === 'entry' ? [0, S.room.d / 2 - 1.6] : spot === 'ticket' && S.ticket ? S.ticket.spot.slice() : L ? [L.x, L.z1 + 0.2] : C ? [C.x - 0.6, C.hz + 0.3] : Tb ? [Tb.x, Tb.z + 1.075 + 0.5] : Vs ? Vs.spot.slice() : Array.isArray(spot) ? spot : null;
  if (!p) return false;
  player.x = Number(p[0]) || 0; player.z = Number(p[1]) || 0; player.vx = player.vz = 0;
  pushOut();
  syncPlayerMesh();
  updateCamera(0, true);
  insideTick();
  lastPromptKey = '#';
  updateTarget();
  return true;
}
function insideInfo() {
  const S = inShop;
  if (!S) return null;
  const hidden = ['N', 'S', 'E', 'W'].filter(k => !S.walls[k].visible);
  return { id: S.id, name: S.sh.name, cat: S.sh.cat, kind: S.sh.kind || null, size: S.room.size, w: S.room.w, d: S.room.d, features: S.feats.slice(),
    wallsHidden: hidden, ceiling: S.ceil.visible, counter: S.counter ? S.counter.spot.slice() : null, exit: S.exit.slice(), preview: S.preview,
    signs: S.signs.map(m => m.userData.signText), colliders: S.cols.length,
    signsAt: S.signs.map(m => ({ text: m.userData.signText, role: m.userData.signRole, x: m.position.x, y: m.position.y, z: m.position.z, ry: m.rotation.y, w: m.userData.signW, h: m.userData.signH })), townHidden: S.saved.length, lanes: S.lanes.length, cages: S.cages.length, tables: S.tables.length, screens: S.screens.length,
    ticket: S.ticket ? S.ticket.spot.slice() : null, queue: S.queue ? { now: S.queue.now, mine: S.queue.mine, called: S.queue.called, t: S.queue.t, text: S.queue.sign.userData.signText } : null };
}
