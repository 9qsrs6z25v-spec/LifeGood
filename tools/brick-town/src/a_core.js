// =====================================================================
// CONST：分類、磚頭、地標、地圖
// =====================================================================
const G = 12, CELL = 4;
const SAVE_KEY = 'lifegood.brickTown.demo';
const RATES = [100, 300, 500, 1000];
const CATS = [
  { id: 'food', name: '飲食', brick: '食物磚頭', color: '#F28C28', type: '餐飲店', cands: ['街角小吃', '家常麵館', '早安早餐店'] },
  { id: 'transportation', name: '交通', brick: '交通磚頭', color: '#3B82C4', type: null, cands: [] },
  { id: 'vehicle', name: '汽車', brick: '汽車磚頭', color: '#5D6D7E', type: '保養廠', cands: ['巷口保養廠', '順順車行', '小輪保養站'] },
  { id: 'stock', name: '股票', brick: '股票磚頭', color: '#2FA36B', type: '理財小站', cands: ['小小理財站', '穩穩理財屋', '慢慢存小站'] },
  { id: 'realEstate', name: '房地產', brick: '房產磚頭', color: '#B5703C', type: '公寓', cands: ['向陽公寓', '綠蔭小宅', '晴天公寓'] },
  { id: 'tax', name: '稅費', brick: '稅費磚頭', color: '#8A94A6', type: '服務處', cands: ['鎮民服務處', '街坊服務站', '便民小站'] },
  { id: 'taxSaving', name: '節稅', brick: '節稅磚頭', color: '#7BC8A4', type: '花房', cands: ['省省花房', '小芽溫室', '綠綠花房'] },
  { id: 'entertainment', name: '娛樂', brick: '娛樂磚頭', color: '#7E57C2', type: '遊樂設施', cands: ['小小遊樂園', '星光樂園', '週末樂園'] },
  { id: 'shopping', name: '購物', brick: '購物磚頭', color: '#E8B52E', type: '商店', cands: ['街角選物', '小日子商店', '好物小舖'] },
  { id: 'dailyNecessities', name: '日用品', brick: '日用品磚頭', color: '#8CC152', type: '雜貨店', cands: ['轉角雜貨', '好日子雜貨', '巷口雜貨'] },
  { id: 'medical', name: '醫療', brick: '醫療磚頭', color: '#2DB3C2', type: '診所', cands: ['巷口診所', '安心藥局', '健康小站'] },
  { id: 'education', name: '教育', brick: '教育磚頭', color: '#4C5FC1', type: '書店', cands: ['小巷書店', '午後書房', '讀讀書屋'] },
  { id: 'social', name: '社交', brick: '社交磚頭', color: '#B39DDB', type: '茶館', cands: ['老友茶館', '聚聚茶屋', '街坊茶室'] },
  { id: 'other', name: '其他', brick: '其他磚頭', color: '#BFA98A', type: '工作室', cands: ['小小工作室', '手作小屋', '角落工坊'] },
];
// [第 9 版] 朋友磚頭：只從「朋友請客」（別人請客、我沒付錢）的那頓來，照那頓的金額換；不是記帳分類，記帳的分類格不出現。
// 那頓不再換原本分類的磚頭（完全分開算）。藍底金邊，跟 14 種分得開，不用紅、粉。
const FRIEND = { id: 'friends', name: '朋友請客', brick: '朋友磚頭', color: '#24406E', stripe: '#F2C14E', type: 'KTV、保齡球館、撞球館、棒球場', cands: [] };
const BRICKS = [...CATS, FRIEND];
const CAT = Object.fromEntries(BRICKS.map(c => [c.id, c]));
// 記帳分類（14 種）：記帳、帳本驗證只認這些
const ECAT = Object.fromEntries(CATS.map(c => [c.id, c]));
const SHOP_CATS = CATS.filter(c => c.id !== 'transportation');
const INCOME_CATS = [
  { id: 'salary', name: '薪水', color: '#C9A227' },
  { id: 'bonus', name: '獎金', color: '#E39B3A' },
  { id: 'gift', name: '禮金', color: '#6FAF8F' },
  { id: 'luck', name: '確幸', color: '#9C8AD0' },
  { id: 'investment', name: '投資', color: '#4F8FBF' },
];
const ICAT = Object.fromEntries(INCOME_CATS.map(c => [c.id, c]));
// s：碰撞框邊長（方塊畫風：牆 3 塊寬＋地基石，三個規模一樣 3.25；規模差別靠樓層與裝飾）
const SIZES = {
  1: { s: 3.25, name: '一層樓小店', cost: 3 },
  2: { s: 3.25, name: '兩層樓', cost: 3 },
  3: { s: 3.25, name: '三層樓大店', cost: 5 },
};
// [第 9 版] 朋友磚頭蓋的店：三種一格（3 塊）＋大型棒球場（2×2 四格、12 塊；擴大營業 6、8 塊）
const FRIEND_KINDS = {
  ktv: { name: 'KTV', cost: 3, span: 1, cands: ['好友歡唱 KTV', '週末歡唱', '麥克風小站'] },
  bowling: { name: '保齡球館', cost: 3, span: 1, cands: ['全倒保齡球館', '好球保齡', '週末保齡球'] },
  billiards: { name: '撞球館', cost: 3, span: 1, cands: ['巷口撞球', '一桿進洞', '好友撞球館'] },
  stadium: { name: '棒球場', cost: 12, span: 2, cands: ['好友棒球場', '週末球場', '全壘打球場'] },
};
const FRIEND_KIND_IDS = ['ktv', 'bowling', 'billiards', 'stadium'];
const STADIUM_S = 7.25;
const STADIUM_SIZES = { 1: { name: '球場', cost: 12 }, 2: { name: '加蓋看台的球場', cost: 6 }, 3: { name: '夜間球場', cost: 8 } };
// 店佔哪幾格（棒球場：左上那格＝sh.i，再加右、下、右下）、中心與大小、類型名、規模名、擴大營業要幾塊
function shopCells(sh) { return sh.span === 2 ? [sh.i, sh.i + 1, sh.i + G, sh.i + G + 1] : [sh.i]; }
function shopBox(sh) { const [x, z] = cellCenter(sh.c, sh.r); return sh.span === 2 ? { x: x + CELL / 2, z: z + CELL / 2, s: STADIUM_S } : { x, z, s: SIZES[sh.size].s }; }
function shopTypeName(sh) { return sh.cat === 'friends' ? (FRIEND_KINDS[sh.kind] || FRIEND_KINDS.ktv).name : CAT[sh.cat].type; }
function shopSizeName(sh, size) { const z = size || sh.size; return sh.span === 2 ? STADIUM_SIZES[z].name : SIZES[z].name; }
function expandCost(sh) { return sh.span === 2 ? STADIUM_SIZES[sh.size + 1].cost : SIZES[sh.size + 1].cost; }
// 這筆帳的磚頭算哪一種（朋友請客的那頓＝朋友磚頭）
const brickKey = e => (e.treated ? 'friends' : e.cat);
const FACE_VEC = { N: [0, -1], S: [0, 1], E: [1, 0], W: [-1, 0] };
const FACE_RY = { S: 0, E: Math.PI / 2, W: -Math.PI / 2, N: Math.PI };
const PLAZA = [65, 66, 77, 78];
const PLAZA_SET = new Set(PLAZA);
const START_ROADS = [52, 53, 54, 55, 64, 67, 76, 79, 88, 89, 90, 91];
const SPAWN = { x: -2, z: 2.6, yaw: 0 };
const CAM_DEFAULT = { yaw: 0, pitch: 0.75, dist: 12 };
const PLAYER_R = 0.35;
const LIMIT = 19.65;
const TOWER_R = 0.9;

const cellCenter = (c, r) => [(c - 5.5) * CELL, (r - 5.5) * CELL];
const cellOf = (x, z) => [Math.floor(x / CELL + 6), Math.floor(z / CELL + 6)];
const inGrid = (c, r) => c >= 0 && c < G && r >= 0 && r < G;
function doorPoint(x, z, face, depth) {
  const v = FACE_VEC[face], k = depth / 2 + 0.6;
  return [x + v[0] * k, z + v[1] * k];
}
const LANDMARKS = [
  { id: 'conv', name: '便利商店', c: 5, r: 3, face: 'S', sx: 3.25, sz: 3.25, verb: '進入便利商店' },
  { id: 'super', name: '超市', c: 8, r: 5, face: 'W', sx: 3.25, sz: 4.0, verb: '進入超市' },
  { id: 'office', name: '公司', c: 3, r: 5, face: 'E', sx: 3.25, sz: 3.25, verb: '進入公司' },
  { id: 'home', name: '家', c: 6, r: 8, face: 'N', sx: 3.25, sz: 3.25, verb: '進家門' },
  { id: 'post', name: '郵局', c: 3, r: 7, face: 'E', sx: 3.25, sz: 3.25, verb: '進入郵局' },
];
for (const L of LANDMARKS) {
  L.i = L.r * G + L.c;
  [L.x, L.z] = cellCenter(L.c, L.r);
  L.door = doorPoint(L.x, L.z, L.face, (L.face === 'S' || L.face === 'N') ? L.sz : L.sx);
}
const LMAP = Object.fromEntries(LANDMARKS.map(L => [L.id, L]));
const LANDMARK_CELLS = new Set(LANDMARKS.map(L => L.i));

const START_LAND = (() => {
  let s = '';
  for (let i = 0; i < G * G; i++) {
    const c = i % G, r = (i / G) | 0;
    if (c === 0 || r === 0 || c === G - 1 || r === G - 1) s += 'B';
    else if (c >= 3 && c <= 8 && r >= 3 && r <= 8) s += 'O';
    else s += 'W';
  }
  return s;
})();

// [幾天前, 種類(x 花費／i 收入), 分類, 品項, 金額]
const SEED = [
  [18, 'x', 'food', '蛋餅豆漿', 75], [17, 'x', 'transportation', '捷運儲值', 500], [16, 'x', 'food', '雞腿便當', 120],
  [15, 'x', 'dailyNecessities', '衛生紙', 389], [14, 'x', 'food', '火鍋聚餐', 1180], [13, 'x', 'transportation', '計程車', 285],
  [12, 'x', 'food', '超市買菜', 860], [12, 'x', 'medical', '看診掛號', 150], [10, 'x', 'dailyNecessities', '洗衣精', 259],
  [9, 'i', 'salary', '這個月薪水', 42000], [9, 'x', 'food', '牛肉麵', 210], [9, 'x', 'entertainment', '電影票', 560],
  [8, 'x', 'transportation', '高鐵回家', 1040], [7, 'i', 'luck', '發票中獎', 200], [7, 'x', 'food', '手搖飲', 65],
  [6, 'x', 'dailyNecessities', '牙膏牙刷', 172], [6, 'x', 'shopping', '帆布鞋', 1290], [5, 'x', 'food', '早午餐', 420],
  [5, 'x', 'social', '朋友生日禮物', 650], [4, 'x', 'transportation', '公車', 25], [4, 'x', 'education', '小說', 380],
  [3, 'x', 'food', '水果', 350], [3, 'x', 'entertainment', '桌遊', 330], [2, 'x', 'food', '飯糰咖啡', 95],
  [2, 'x', 'dailyNecessities', '收納箱', 900], [1, 'x', 'food', '家庭聚餐', 1125],
];

// =====================================================================
// util：日期、金額格式、亂數、顏色
// =====================================================================
const pad2 = n => String(n).padStart(2, '0');
const ymdOf = d => d.getFullYear() + '-' + pad2(d.getMonth() + 1) + '-' + pad2(d.getDate());
const today = () => ymdOf(new Date());
function parseYmd(s) {
  if (typeof s !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(s)) return null;
  const [y, m, d] = s.split('-').map(Number);
  const dt = new Date(y, m - 1, d);
  if (dt.getFullYear() !== y || dt.getMonth() !== m - 1 || dt.getDate() !== d) return null;
  return dt;
}
const validYmd = s => !!parseYmd(s);
function addDays(s, n) { const d = parseYmd(s); d.setDate(d.getDate() + n); return ymdOf(d); }
const money = n => 'NT$' + Number(n).toLocaleString('en-US');
const clen = s => [...s].length;
const daysInMonth = (y, m) => new Date(y, m + 1, 0).getDate();
const mdOf = s => { const d = parseYmd(s); return d ? (d.getMonth() + 1) + '/' + d.getDate() : s; };
const slashDate = s => { const d = parseYmd(s); return d ? d.getFullYear() + '/' + (d.getMonth() + 1) + '/' + d.getDate() : s; };
function rng(seed) {
  let a = (seed >>> 0) || 1;
  return () => {
    a = (a + 0x6D2B79F5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
function hexRgb(h) { const n = parseInt(h.slice(1), 16); return [(n >> 16) & 255, (n >> 8) & 255, n & 255]; }
function rgbHex(r, g, b) { return '#' + [r, g, b].map(v => Math.max(0, Math.min(255, Math.round(v))).toString(16).padStart(2, '0')).join('').toUpperCase(); }
function mixHex(a, b, t) { const A = hexRgb(a), B = hexRgb(b); return rgbHex(A[0] + (B[0] - A[0]) * t, A[1] + (B[1] - A[1]) * t, A[2] + (B[2] - A[2]) * t); }
function mulHex(a, k) { const A = hexRgb(a); return rgbHex(A[0] * k, A[1] * k, A[2] * k); }
const CN_DIGITS = '〇一二三四五六七八九';
function cnNum(k) {
  if (k < 10) return CN_DIGITS[k];
  if (k < 20) return '十' + (k % 10 ? CN_DIGITS[k % 10] : '');
  return CN_DIGITS[(k / 10) | 0] + '十' + (k % 10 ? CN_DIGITS[k % 10] : '');
}
function neighborsOf(i) { // 順序：南、東、西、北
  const c = i % G, r = (i / G) | 0, out = [];
  for (const [f, dc, dr] of [['S', 0, 1], ['E', 1, 0], ['W', -1, 0], ['N', 0, -1]]) {
    const cc = c + dc, rr = r + dr;
    if (inGrid(cc, rr)) out.push({ f, i: rr * G + cc });
  }
  return out;
}
// 磚頭庫存、零頭、用掉的：14 種分類＋朋友磚頭（名字沿用 14）
const zero14 = () => Object.fromEntries(BRICKS.map(c => [c.id, 0]));
const sum14 = o => BRICKS.reduce((a, c) => a + (o[c.id] || 0), 0);
const deepCopy = o => JSON.parse(JSON.stringify(o));

// =====================================================================
// rules：純函式（只動傳進來的 state，回傳 { ok, ... }；ok:false 時 state 不動）
// =====================================================================
const rules = (() => {
  const AMOUNT_WHY = '金額請填 1 以上的整數';
  function parseAmount(v, max) {
    let n;
    if (typeof v === 'number') n = v;
    else if (typeof v === 'string' && /^\s*\d+\s*$/.test(v)) n = Number(v.trim());
    else return { ok: false, why: AMOUNT_WHY };
    if (!Number.isFinite(n) || !Number.isInteger(n) || n < 1) return { ok: false, why: AMOUNT_WHY };
    if (n > max) return { ok: false, why: '金額最多填到 ' + money(max) };
    return { ok: true, n };
  }
  const stripCtl = v => String(v == null ? '' : v).replace(/[\u0000-\u001f\u007f-\u009f]/g, '');
  function cleanItem(v) {
    const t = stripCtl(v).replace(/\s+/g, ' ').trim();
    return [...t].slice(0, 30).join('');
  }
  function cleanName(v) { return stripCtl(v).replace(/\s+/g, ' ').trim(); }
  function stamp(s) {
    let last = 0;
    for (const e of s.ledger) if (e.createdAt > last) last = e.createdAt;
    return Math.max(Date.now(), last + 1);
  }
  function pickDate(date) {
    if (date == null || date === '') return { ok: true, d: today() };
    if (!validYmd(date)) return { ok: false, why: '日期請選一個真的日期' };
    return { ok: true, d: date };
  }
  const idx = i => Number.isInteger(i) && i >= 0 && i < G * G;
  function hasThing(s, i) {
    return s.roads.includes(i) || LANDMARK_CELLS.has(i) || PLAZA_SET.has(i) || s.shops.some(sh => shopCells(sh).includes(i));
  }
  function canBuildHere(s, i) { return idx(i) && s.land[i] === 'O' && !hasThing(s, i); }
  function roadAdjacent(s, i) { return idx(i) && neighborsOf(i).some(n => s.roads.includes(n.i) || PLAZA_SET.has(n.i)); }
  function claimable(s, i) { return idx(i) && s.land[i] === 'W' && neighborsOf(i).some(n => s.land[n.i] === 'O'); }
  // 門朝向：先找旁邊的馬路或廣場（南、東、西、北）；都沒有時，挑第一個門口走得到的方向
  // （門口那格不是邊界、不是地標、也沒有別家店），都不行才面南
  function faceFor(s, i) {
    const nb = neighborsOf(i);
    for (const n of nb) if (s.roads.includes(n.i) || PLAZA_SET.has(n.i)) return n.f;
    for (const n of nb) if (s.land[n.i] !== 'B' && !LANDMARK_CELLS.has(n.i) && !s.shops.some(sh => shopCells(sh).includes(n.i))) return n.f;
    return 'S';
  }
  // [第 9 版] 棒球場：a＝左上那格；四格都要是自己的空地
  function stadiumOk(s, a) {
    if (!idx(a)) return false;
    const c = a % G, r = (a / G) | 0;
    if (c + 1 >= G || r + 1 >= G) return false;
    return [a, a + 1, a + G, a + G + 1].every(j => canBuildHere(s, j));
  }
  // 站在 i 這格時，蓋得下棒球場的四格正方形（i 在左上、右上、左下、右下的順序）
  function stadiumAnchors(s, i) {
    if (!idx(i)) return [];
    const c = i % G, r = (i / G) | 0, out = [];
    for (const [dc, dr] of [[0, 0], [-1, 0], [0, -1], [-1, -1]]) {
      const ac = c + dc, ar = r + dr;
      if (ac < 0 || ar < 0) continue;
      const a = ar * G + ac;
      if (stadiumOk(s, a)) out.push(a);
    }
    return out;
  }
  // 棒球場的大門：外面那兩格先找馬路或廣場（南、東、西、北），再找兩格都走得到的，都不行才面南
  function faceForBlock(s, a) {
    const c = a % G, r = (a / G) | 0;
    const sides = [['S', [[c, r + 2], [c + 1, r + 2]]], ['E', [[c + 2, r], [c + 2, r + 1]]], ['W', [[c - 1, r], [c - 1, r + 1]]], ['N', [[c, r - 1], [c + 1, r - 1]]]];
    const cellsOf = cs => cs.filter(([cc, rr]) => inGrid(cc, rr)).map(([cc, rr]) => rr * G + cc);
    for (const [f, cs] of sides) if (cellsOf(cs).some(j => s.roads.includes(j) || PLAZA_SET.has(j))) return f;
    for (const [f, cs] of sides) {
      const js = cellsOf(cs);
      if (js.length === 2 && js.every(j => s.land[j] !== 'B' && !LANDMARK_CELLS.has(j) && !s.shops.some(sh => shopCells(sh).includes(j)))) return f;
    }
    return 'S';
  }
  function defaultShopName(s, cat, kind) {
    const C = cat === 'friends' ? FRIEND_KINDS[kind] : CAT[cat];
    if (!C || !C.cands.length) return '新的小店';
    const used = new Set(s.shops.map(x => x.name));
    for (const n of C.cands) if (!used.has(n)) return n;
    for (let k = 2; k < 100; k++) { const n = C.cands[0] + cnNum(k) + '號店'; if (!used.has(n)) return n; }
    return C.cands[0];
  }
  function addExpense(s, o = {}) {
    const a = parseAmount(o.amount, 1000000); if (!a.ok) return a;
    const cat = o.cat; if (!ECAT[cat]) return { ok: false, why: '請選一個分類' };
    const d = pickDate(o.date); if (!d.ok) return d;
    const item = cleanItem(o.item) || CAT[cat].name;
    const R = s.settings.rate;
    // [第 9 版] 朋友請客的那頓：換朋友磚頭（自己的零頭），不換原本分類的磚頭
    const k = o.treated ? 'friends' : cat;
    const total = s.carry[k] + a.n;
    const b = Math.floor(total / R);
    const createdAt = stamp(s);
    s.carry[k] = total - b * R;
    s.inv[k] += b;
    const entry = { id: 'e' + (s.nextId++), kind: 'expense', amount: a.n, cat, item, date: d.d, rate: R, bricks: b, createdAt, seed: !!o.seed };
    if (o.treated) entry.treated = true;
    s.ledger.push(entry);
    return { ok: true, entry, bricks: b, carry: s.carry[k], key: k };
  }
  function addIncome(s, o = {}) {
    const a = parseAmount(o.amount, 10000000); if (!a.ok) return a;
    const cat = o.cat; if (!ICAT[cat]) return { ok: false, why: '請選一個分類' };
    const d = pickDate(o.date); if (!d.ok) return d;
    const item = cleanItem(o.item) || ICAT[cat].name;
    const entry = { id: 'e' + (s.nextId++), kind: 'income', amount: a.n, cat, item, date: d.d, createdAt: stamp(s), seed: !!o.seed };
    s.ledger.push(entry);
    return { ok: true, entry };
  }
  function checkIn(s, ymd) {
    if (!validYmd(ymd)) return { ok: false, why: '日期請選一個真的日期' };
    if (s.workDays.includes(ymd)) return { ok: true, already: true };
    s.workDays.push(ymd); s.workDays.sort();
    return { ok: true, already: false };
  }
  function undoCheckIn(s, ymd) {
    const k = s.workDays.indexOf(ymd);
    if (k < 0) return { ok: false, why: '這天沒有打卡' };
    s.workDays.splice(k, 1);
    return { ok: true };
  }
  function buildShop(s, i, cat, name, kind) {
    if (cat !== 'friends' && !canBuildHere(s, i)) return { ok: false, why: '這格不能蓋店，換一塊自己的空地試試' };
    const C = CAT[cat];
    if (!C) return { ok: false, why: '請選一種磚頭' };
    if (cat === 'transportation') return { ok: false, why: '交通磚頭用來鋪馬路、圈地' };
    // [第 9 版] 朋友磚頭：選 KTV／保齡球館／撞球館（一格 3 塊）或棒球場（i＝四格的左上那格、12 塊）
    let K = null, span = 1, cost = 3;
    if (cat === 'friends') {
      K = FRIEND_KINDS[kind];
      if (!K) return { ok: false, why: '請選要蓋哪一種' };
      span = K.span; cost = K.cost;
      if (span === 2 ? !stadiumOk(s, i) : !canBuildHere(s, i)) {
        return { ok: false, why: span === 2 ? '棒球場要四格自己的空地排成正方形' : '這格不能蓋店，換一塊自己的空地試試' };
      }
    }
    if (s.inv[cat] < cost) return { ok: false, why: '再 ' + (cost - s.inv[cat]) + ' 塊就夠' };
    let nm = cleanName(name);
    if (!nm) nm = defaultShopName(s, cat, kind);
    if (clen(nm) > 12) return { ok: false, why: '店名最多 12 個字' };
    const shop = { id: 'shop-' + s.nextShopId, i, c: i % G, r: (i / G) | 0, cat, name: nm, size: 1, face: span === 2 ? faceForBlock(s, i) : faceFor(s, i), builtOn: today(), used: cost };
    if (K) { shop.kind = kind; shop.span = span; }
    s.nextShopId++;
    s.inv[cat] -= cost; s.spent[cat] += cost;
    s.shops.push(shop);
    return { ok: true, shop };
  }
  function expandShop(s, shopId) {
    const shop = s.shops.find(x => x.id === shopId);
    if (!shop) return { ok: false, why: '找不到這家店' };
    if (shop.size >= 3) return { ok: false, why: shop.span === 2 ? '已經是夜間球場了' : '已經是三層樓大店了' };
    const cost = expandCost(shop);
    if (s.inv[shop.cat] < cost) return { ok: false, why: '再 ' + (cost - s.inv[shop.cat]) + ' 塊' + CAT[shop.cat].brick + '就能擴大營業' };
    s.inv[shop.cat] -= cost; s.spent[shop.cat] += cost;
    shop.size += 1; shop.used += cost;
    return { ok: true, shop, cost };
  }
  function renameShop(s, shopId, name) {
    const shop = s.shops.find(x => x.id === shopId);
    if (!shop) return { ok: false, why: '找不到這家店' };
    const nm = cleanName(name);
    if (!nm) return { ok: false, why: '店名請填 1～12 個字' };
    if (clen(nm) > 12) return { ok: false, why: '店名最多 12 個字' };
    shop.name = nm;
    return { ok: true, shop };
  }
  function layRoad(s, i) {
    if (!canBuildHere(s, i)) return { ok: false, why: '這格不能鋪馬路' };
    if (!roadAdjacent(s, i)) return { ok: false, why: '旁邊要有馬路才接得起來' };
    if (s.inv.transportation < 1) return { ok: false, why: '交通磚頭 0 塊，記一筆交通費就有了' };
    s.roads.push(i);
    s.inv.transportation -= 1; s.spent.transportation += 1;
    return { ok: true, i };
  }
  function claimLand(s, i) {
    if (!claimable(s, i)) return { ok: false, why: '這塊地要先圈旁邊的地，才接得上小鎮' };
    if (s.inv.transportation < 1) return { ok: false, why: '交通磚頭 0 塊，記一筆交通費就有了' };
    s.land = s.land.slice(0, i) + 'O' + s.land.slice(i + 1);
    s.inv.transportation -= 1; s.spent.transportation += 1;
    return { ok: true, i };
  }
  // §13.2 刪一筆：拿掉那筆後，把同分類剩下的帳照記帳順序（createdAt，同時間照帳本順序）
  // 各用自己當時的比率從 0 重算一遍。want = 重算前（各筆現在記著的磚數合計）− 重算後；
  // 零頭 = 重算後的零頭；庫存只收到 0 為止（take），已經用掉、收不回來的不追（waived）。
  // 少數情況（刪掉的那筆用貴的比率吃掉了零頭，後面那筆是便宜的比率）重算後反而比較多，就把差的補回庫存（give）。
  function catEntries(s, k) {
    return s.ledger.map((e, n) => [e, n]).filter(([e]) => e.kind === 'expense' && brickKey(e) === k)
      .sort((a, b) => (a[0].createdAt - b[0].createdAt) || (a[1] - b[1])).map(x => x[0]);
  }
  function replayCat(list) {
    let carry = 0, total = 0;
    const bricks = [];
    for (const e of list) {
      const t = carry + e.amount, b = Math.floor(t / e.rate);
      carry = t - b * e.rate; total += b; bricks.push(b);
    }
    return { carry, total, bricks };
  }
  function calcDelete(s, e) {
    if (e.kind === 'income') return { want: 0, take: 0, waived: 0, give: 0, carryAfter: null, rest: null, rebricks: null };
    const k = brickKey(e), list = catEntries(s, k);
    const before = list.reduce((a, x) => a + x.bricks, 0);
    const rest = list.filter(x => x !== e);
    const r = replayCat(rest);
    const delta = before - r.total;
    const want = Math.max(0, delta), give = Math.max(0, -delta);
    const take = Math.min(want, s.inv[k]);
    return { want, take, waived: want - take, give, carryAfter: r.carry, rest, rebricks: r.bricks };
  }
  const pubDelete = r => ({ want: r.want, take: r.take, waived: r.waived, give: r.give, carryAfter: r.carryAfter });
  function previewDelete(s, entryId) {
    const e = s.ledger.find(x => x.id === entryId);
    if (!e) return { ok: false, why: '找不到這筆帳' };
    return Object.assign({ ok: true, entry: e }, pubDelete(calcDelete(s, e)));
  }
  function deleteEntry(s, entryId) {
    const k = s.ledger.findIndex(x => x.id === entryId);
    if (k < 0) return { ok: false, why: '找不到這筆帳' };
    const e = s.ledger[k];
    const r = calcDelete(s, e);
    if (e.kind === 'expense') {
      const k2 = brickKey(e);
      s.inv[k2] += r.give - r.take;
      s.carry[k2] = r.carryAfter;
      r.rest.forEach((x, n) => { x.bricks = r.rebricks[n]; });
    }
    s.ledger.splice(k, 1);
    return Object.assign({ ok: true, entry: e }, pubDelete(r));
  }
  function setRate(s, rate) {
    const r = Number(rate);
    if (!RATES.includes(r)) return { ok: false, why: '比率只能選 100、300、500 或 1000' };
    s.settings.rate = r;
    return { ok: true, rate: r };
  }
  return {
    addExpense, addIncome, checkIn, undoCheckIn, canBuildHere, roadAdjacent, claimable, buildShop, expandShop, renameShop,
    layRoad, claimLand, previewDelete, deleteEntry, setRate, faceFor, defaultShopName, parseAmount, cleanName, hasThing,
    stadiumOk, stadiumAnchors, faceForBlock,
  };
})();
const MUTATING = new Set(['addExpense', 'addIncome', 'checkIn', 'undoCheckIn', 'buildShop', 'expandShop', 'renameShop', 'layRoad', 'claimLand', 'deleteEntry', 'setRate']);

// =====================================================================
// store：預設資料、讀寫、驗證
// =====================================================================
const store = (() => {
  let canSave = true;
  function blank(t) {
    return {
      v: 1, createdOn: t, savedAt: null, seenIntro: false,
      settings: { rate: 500, sound: false, motion: 'auto', view: 'third' },
      inv: zero14(), carry: zero14(), spent: zero14(),
      land: START_LAND, roads: START_ROADS.slice(), shops: [], ledger: [], workDays: [],
      player: { x: SPAWN.x, z: SPAWN.z, yaw: SPAWN.yaw }, cam: Object.assign({}, CAM_DEFAULT),
      nextId: 1, nextShopId: 1,
    };
  }
  function makeDefault(t) {
    t = t || today();
    const s = blank(t);
    for (const [ago, kind, cat, item, amount] of SEED) {
      const o = { amount, cat, item, date: addDays(t, -ago), seed: true };
      if (kind === 'x') rules.addExpense(s, o); else rules.addIncome(s, o);
    }
    const a = rules.buildShop(s, 42, 'food', '巷口麵店');
    rules.expandShop(s, a.shop.id);
    a.shop.builtOn = addDays(t, -10);
    const b = rules.buildShop(s, 80, 'dailyNecessities', '小日子雜貨');
    b.shop.builtOn = addDays(t, -6);
    const d0 = parseYmd(t);
    for (let d = 1; d < d0.getDate(); d++) {
      const dt = new Date(d0.getFullYear(), d0.getMonth(), d);
      const w = dt.getDay();
      if (w >= 1 && w <= 5) s.workDays.push(ymdOf(dt));
    }
    return s;
  }
  const isNat = n => Number.isInteger(n) && n >= 0;
  const fin = n => typeof n === 'number' && Number.isFinite(n);
  function obj14(o) {
    if (!o || typeof o !== 'object') return null;
    const out = {};
    for (const c of BRICKS) {
      // 朋友磚頭是第 9 版才有：舊存檔沒有這一欄＝0（整包照樣讀得進來）
      if (c.id === 'friends' && o[c.id] === undefined) { out[c.id] = 0; continue; }
      if (!isNat(o[c.id])) return null;
      out[c.id] = o[c.id];
    }
    return out;
  }
  function validate(o) {
    if (!o || typeof o !== 'object' || o.v !== 1) return null;
    const land = o.land;
    if (typeof land !== 'string' || land.length !== G * G || /[^BWO]/.test(land)) return null;
    for (let i = 0; i < G * G; i++) {
      const c = i % G, r = (i / G) | 0, edge = c === 0 || r === 0 || c === G - 1 || r === G - 1;
      if (edge !== (land[i] === 'B')) return null;
    }
    for (const i of LANDMARK_CELLS) if (land[i] !== 'O') return null;
    for (const i of PLAZA) if (land[i] !== 'O') return null;
    const st = o.settings;
    if (!st || !RATES.includes(st.rate) || typeof st.sound !== 'boolean' || !['auto', 'reduce', 'normal'].includes(st.motion)) return null;
    const inv = obj14(o.inv), carry = obj14(o.carry), spent = obj14(o.spent);
    if (!inv || !carry || !spent) return null;
    if (!Array.isArray(o.shops)) return null;
    const shopCells = new Set(), shopIds = new Set();
    const shops = [];
    for (const sh of o.shops) {
      if (!sh || typeof sh !== 'object' || typeof sh.id !== 'string' || shopIds.has(sh.id)) return null;
      if (!Number.isInteger(sh.i) || sh.i < 0 || sh.i >= G * G) return null;
      if (!CAT[sh.cat] || sh.cat === 'transportation') return null;
      // [第 9 版] 朋友磚頭的店要有 kind；棒球場佔 2×2（sh.i＝左上那格）
      const isF = sh.cat === 'friends';
      if (isF && !FRIEND_KINDS[sh.kind]) return null;
      const span = isF ? FRIEND_KINDS[sh.kind].span : 1;
      if (span === 2 && ((sh.i % G) + 1 >= G || ((sh.i / G) | 0) + 1 >= G)) return null;
      const cells = span === 2 ? [sh.i, sh.i + 1, sh.i + G, sh.i + G + 1] : [sh.i];
      for (const j of cells) if (land[j] !== 'O' || shopCells.has(j) || LANDMARK_CELLS.has(j) || PLAZA_SET.has(j)) return null;
      if (![1, 2, 3].includes(sh.size) || !FACE_VEC[sh.face]) return null;
      if (typeof sh.name !== 'string' || clen(sh.name) < 1 || clen(sh.name) > 12) return null;
      if (!isNat(sh.used)) return null;
      shopIds.add(sh.id); for (const j of cells) shopCells.add(j);
      const n = { id: sh.id, i: sh.i, c: sh.i % G, r: (sh.i / G) | 0, cat: sh.cat, name: sh.name, size: sh.size, face: sh.face,
        builtOn: validYmd(sh.builtOn) ? sh.builtOn : today(), used: sh.used };
      if (isF) { n.kind = sh.kind; n.span = span; }
      shops.push(n);
    }
    if (!Array.isArray(o.roads)) return null;
    const rs = new Set();
    for (const i of o.roads) {
      if (!Number.isInteger(i) || i < 0 || i >= G * G || land[i] !== 'O' || rs.has(i)) return null;
      if (LANDMARK_CELLS.has(i) || PLAZA_SET.has(i) || shopCells.has(i)) return null;
      rs.add(i);
    }
    if (!Array.isArray(o.ledger)) return null;
    const ledger = [], ids = new Set();
    for (const e of o.ledger) {
      if (!e || typeof e !== 'object' || typeof e.id !== 'string' || ids.has(e.id)) return null;
      if (!validYmd(e.date) || !Number.isInteger(e.amount) || e.amount < 1) return null;
      if (e.kind === 'expense') {
        if (!ECAT[e.cat] || e.amount > 1000000 || !RATES.includes(e.rate) || !isNat(e.bricks)) return null;
      } else if (e.kind === 'income') {
        if (!ICAT[e.cat] || e.amount > 10000000) return null;
      } else return null;
      ids.add(e.id);
      const item = typeof e.item === 'string' && e.item ? e.item : (e.kind === 'expense' ? CAT[e.cat].name : ICAT[e.cat].name);
      const n = { id: e.id, kind: e.kind, amount: e.amount, cat: e.cat, item, date: e.date };
      if (e.kind === 'expense') { n.rate = e.rate; n.bricks = e.bricks; }
      n.createdAt = fin(e.createdAt) ? e.createdAt : 0;
      n.seed = !!e.seed;
      if (e.kind === 'expense' && e.treated === true) n.treated = true;   // 跟記帳時同一個順序（放最後）
      ledger.push(n);
    }
    if (!Array.isArray(o.workDays) || o.workDays.some(d => !validYmd(d))) return null;
    const workDays = [...new Set(o.workDays)].sort();
    const s = blank(validYmd(o.createdOn) ? o.createdOn : today());
    s.savedAt = typeof o.savedAt === 'string' ? o.savedAt : null;
    s.seenIntro = !!o.seenIntro;
    // view 是 v2 才有的設定：缺少或不合法一律當第三人稱，不影響整包驗證（v1 存檔原封不動讀進來）
    s.settings = { rate: st.rate, sound: st.sound, motion: st.motion, view: st.view === 'first' ? 'first' : 'third' };
    s.inv = inv; s.carry = carry; s.spent = spent; s.land = land; s.roads = [...rs]; s.shops = shops; s.ledger = ledger; s.workDays = workDays;
    const p = o.player;
    if (p && fin(p.x) && fin(p.z) && fin(p.yaw) && Math.abs(p.x) <= LIMIT && Math.abs(p.z) <= LIMIT) s.player = { x: p.x, z: p.z, yaw: p.yaw };
    const cm = o.cam;
    if (cm && fin(cm.yaw) && fin(cm.pitch) && fin(cm.dist)) {
      s.cam = { yaw: cm.yaw, pitch: Math.min(1.25, Math.max(0.35, cm.pitch)), dist: Math.min(22, Math.max(6, cm.dist)) };
    }
    let maxE = 0; for (const e of ledger) { const n = parseInt(e.id.slice(1), 10); if (n > maxE) maxE = n; }
    let maxS = 0; for (const sh of shops) { const n = parseInt(sh.id.split('-')[1], 10); if (n > maxS) maxS = n; }
    s.nextId = Math.max(isNat(o.nextId) ? o.nextId : 1, maxE + 1);
    s.nextShopId = Math.max(isNat(o.nextShopId) ? o.nextShopId : 1, maxS + 1);
    return s;
  }
  function load() {
    let raw;
    try { raw = window.localStorage.getItem(SAVE_KEY); }
    catch (e) { canSave = false; return makeDefault(); }
    if (raw == null) return makeDefault();
    try {
      const o = JSON.parse(raw);
      if (!o || o.v !== 1) { console.info('磚頭小鎮：存檔版本不同，從示範資料開始'); return makeDefault(); }
      const s = validate(o);
      if (!s) { console.info('磚頭小鎮：存檔內容對不上，從示範資料開始'); return makeDefault(); }
      return s;
    } catch (e) {
      console.info('磚頭小鎮：存檔讀不懂，從示範資料開始');
      return makeDefault();
    }
  }
  function write(s) {
    if (!canSave) return false;
    try { window.localStorage.setItem(SAVE_KEY, JSON.stringify(s)); return true; }
    catch (e) { canSave = false; return false; }
  }
  return { load, write, makeDefault, validate, canSave: () => canSave };
})();
