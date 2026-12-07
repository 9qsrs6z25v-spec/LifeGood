// =====================================================================
// Mac 版（LifeGood 電腦版「磚頭小鎮」頁）：只在 build_mac.py 組進去，網頁試玩版沒有這一段。
// • 不用示範資料、不存 localStorage：磚頭由 App 傳進來的真實變動支出算（只在記憶體）。
//   [第 9 版] 別人請客的那頓（App 傳 hosted＝true）換朋友磚頭，不換原本分類的磚頭。
// • [第 9 版] 可以蓋店、取名、改名、擴大營業、鋪路、圈地。小鎮進度（店、路、圈的地、用掉的磚頭、位置、設定）
//   用 saveTown 訊息交給 App，App 驗過才存在這台 Mac；開頁時 App 先把存的放在 window.__lgTownSaved，這裡再整包驗一次。
//   庫存＝照帳算出來的 − 用掉的（最少 0；刪帳讓算出來的變少時不拆店）。App 說還不能存（canSave 不是 true）時不能蓋、不能鋪、不能圈。
// • 走到便利商店／超市／公司 → 請 App 打開原生的記帳表單；帳本按鈕 → 回到 App 的變動支出頁。
// • 畫面上只有磚頭數，不出現金額、品項、人名；不印 console。
// • [第 11 版] 手機 App 也用這一份：App 在頁面開始前放 window.__lgPhone = true → 文字換成手機的說法、右上多一個〔離開〕
//   （先把小鎮進度送出去，再送 close 請 App 關掉這頁）。訊息跟電腦版一樣，只多 close 一種。
// =====================================================================
const MAC_RATE = 500;
const MAC_PHONE = window.__lgPhone === true;
const MAC_HERE = MAC_PHONE ? '這支手機' : '這台 Mac';
const macSent = [];   // 測試用：沒有 App 的訊息通道時，送出的訊息記在這裡
function macPost(msg) {
  try {
    const hnd = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.lifegood;
    if (hnd && typeof hnd.postMessage === 'function') { hnd.postMessage(msg); return; }
  } catch (e) { /* 不影響畫面 */ }
  macSent.push(msg);
}
const MAC_NAME_TO_ID = Object.fromEntries(CATS.map(c => [c.name, c.id]));
let macEarned = null;   // 上一次照帳算出來的每類磚頭（第一次載入不播動畫）
let macCanSave = false; // App 說可以存才是 true（資料抓完、不是快照、不是比較新的版本存的）

// ---------------- 讀：App 存的小鎮（沒有、看不懂 → 空的小鎮） ----------------
function macBlank() {
  const s = store.makeDefault();
  s.shops = []; s.ledger = []; s.workDays = [];
  s.land = START_LAND; s.roads = START_ROADS.slice();
  s.inv = zero14(); s.carry = zero14(); s.spent = zero14();
  s.nextShopId = 1; s.nextId = 1;
  s.seenIntro = true;
  s.settings = { rate: MAC_RATE, sound: false, motion: 'auto', view: 'third' };
  return s;
}
function macFromSaved(t) {
  if (!t || typeof t !== 'object' || t.v !== 1) return null;
  const st = t.settings && typeof t.settings === 'object' ? t.settings : {};
  const s = store.validate({
    v: 1, createdOn: today(), seenIntro: true,
    settings: { rate: MAC_RATE, sound: st.sound === true, motion: ['auto', 'reduce', 'normal'].includes(st.motion) ? st.motion : 'auto', view: st.view === 'first' ? 'first' : 'third' },
    inv: zero14(), carry: zero14(), spent: t.spent, land: t.land, roads: t.roads, shops: t.shops,
    ledger: [], workDays: [], player: t.player, cam: t.cam, nextId: 1, nextShopId: t.nextShopId,
  });
  if (!s) return null;
  s.seenIntro = true;
  return s;
}
store.load = function () {
  let s = null;
  try { s = macFromSaved(window.__lgTownSaved); } catch (e) { s = null; }
  return s || macBlank();
};

// ---------------- 存：只把小鎮那幾樣交給 App（不放磚頭庫存、零頭、帳） ----------------
let macLastTown = '', macLastAt = -1e9;
function macTownOf(s) {
  const shops = s.shops.map(sh => {
    const o = { id: sh.id, i: sh.i, cat: sh.cat, name: sh.name, size: sh.size, face: sh.face, builtOn: sh.builtOn, used: sh.used };
    if (sh.kind) o.kind = sh.kind;
    return o;
  });
  return {
    v: 1, shops, roads: s.roads.slice(), land: s.land, spent: Object.assign({}, s.spent), nextShopId: s.nextShopId,
    settings: { sound: s.settings.sound, motion: s.settings.motion, view: s.settings.view },
  };
}
// 店、路、地、設定變了馬上送；只有位置變的話隔 10 秒以上才送（走路時 3 秒存一次太勤）
store.write = function (s) {
  if (!s || !macCanSave) return false;
  const town = macTownOf(s);
  const key = JSON.stringify(town);
  const now = performance.now();
  if (key === macLastTown && now - macLastAt < 10000) return true;
  macLastTown = key; macLastAt = now;
  if (s.player) town.player = { x: s.player.x, z: s.player.z, yaw: s.player.yaw };
  if (s.cam) town.cam = { yaw: s.cam.yaw, pitch: s.cam.pitch, dist: s.cam.dist };
  macPost({ type: 'saveTown', town });
  return true;
};
// [第 11 版] 手機〔離開〕：位置剛變也馬上送一次（不等 10 秒），再請 App 關掉這頁。
// 用 saveNow：先把現在的位置抄進 state、清掉排著的那次存檔，再交給 store.write（直接 write 會送出幾秒前的位置）
function macLeave() {
  if (state && macCanSave) { macLastTown = ''; macLastAt = -1e9; saveNow(); }
  macPost({ type: 'close' });
}
// App 說還不能存的時候不能蓋、不能鋪、不能圈（蓋了存不起來，下次打開就不見了）
const macDoAction = doAction;
doAction = function (name, ...args) {
  if (MUTATING.has(name) && !macCanSave) return { ok: false, why: '資料還沒準備好，等一下再蓋' };
  return macDoAction(name, ...args);
};

// ---------------- 照帳換磚頭：每一類各自累積零頭（照建立順序；App 已經排好：日期、再 id） ----------------
function macCompute(list) {
  const inv = zero14(), carry = zero14();
  for (const row of list) {
    if (!Array.isArray(row) || row.length < 3) continue;
    const id = MAC_NAME_TO_ID[row[1]];
    const amt = row[2];
    if (!id || typeof amt !== 'number' || !Number.isFinite(amt) || amt <= 0) continue;
    const k = row[3] === true ? 'friends' : id;   // [第 9 版] 別人請客的那頓換朋友磚頭
    const tot = carry[k] + Math.floor(amt);
    inv[k] += Math.floor(tot / MAC_RATE);
    carry[k] = tot % MAC_RATE;
  }
  return { inv, carry };
}
function macSetData(payload) {
  if (!state || !payload || payload.v !== 1 || !Array.isArray(payload.expenses)) return false;
  macCanSave = payload.canSave === true;
  const r = macCompute(payload.expenses);
  const prev = macEarned;
  macEarned = r.inv;
  for (const c of BRICKS) state.inv[c.id] = Math.max(0, r.inv[c.id] - state.spent[c.id]);
  state.carry = r.carry;
  if (el.brickTotal) refreshHud();
  mapDirty = true;
  lastPromptKey = '';
  if (prev) {
    const gained = BRICKS.filter(c => r.inv[c.id] > prev[c.id]);
    if (gained.length) {
      const c = gained[0], n = r.inv[c.id] - prev[c.id];
      const l2 = '+' + n + ' ' + c.brick + (gained.length > 1 ? '（還有 ' + (gained.length - 1) + ' 種）' : '');
      toast('記好了', l2);
      floatText('+' + n + ' ' + c.brick);
      if (renderer) fxGain(c.id, n);
      beep(SND.brick);
    }
  }
  if (curSheet && curSheet.kind === 'bricks') openBricks();
  return true;
}
window.lgTown = Object.freeze({
  setData: macSetData,
  saved: ok => { if (ok === false) toast('小鎮進度這次沒存到', '等一下再試一次'); },
  sent: () => macSent.slice(),
  inv: () => Object.assign({}, state ? state.inv : {}),
  canSave: () => macCanSave,
});

// ---------------- 門口 ----------------
function openDoor(id) {
  if (id === 'conv') macPost({ type: 'openExpense', category: CAT.food.name });
  else if (id === 'super') macPost({ type: 'openExpense', category: CAT.dailyNecessities.name });
  else if (id === 'office') macPost({ type: 'openIncome' });
  else if (id === 'home') openHome();
  else if (id === 'post') openPost();
  else enterShop(id);   // [第 10 版] 自己蓋的店：走進去（店家卡在櫃台；保齡球館、棒球場、撞球館、KTV 裡面有小遊戲）
}
function openHome() {
  openSheet({ kind: 'info', title: '家', body: [para('這裡之後會用來看固定支出：房租、水電、保險、訂閱⋯⋯' + (MAC_PHONE ? '現在可以在 App 的固定支出看。' : '現在可以在左邊的「固定支出」看。'))],
    actions: [closeBtn('知道了'), btn('打開固定支出', { tid: 'go-fixed', onclick: () => { closeSheet(); macPost({ type: 'openPage', page: 'fixed' }); } }, 'pri')], focus: 'panel' });
}
function openPost() {
  openSheet({ kind: 'info', title: '郵局', body: [para('這裡之後會用來看「誰還欠我」。' + (MAC_PHONE ? '現在可以在 App 裡點開有分帳的那一筆，按〔看誰還欠我〕。' : '現在可以在左邊的變動支出下面看。'))], actions: [closeBtn('知道了')], focus: 'panel' });
}
function openLedger() { macPost({ type: 'openPage', page: 'variable' }); }

// ---------------- 磚頭庫存（只有塊數與進度條，沒有金額） ----------------
function openBricks() {
  const rows = BRICKS.map(c => {
    const n = state.inv[c.id], cr = state.carry[c.id];
    const bar = h('div', { class: 'bar' }, h('i', { style: 'width:' + (Math.min(1, cr / MAC_RATE) * 100).toFixed(1) + '%;background:' + c.color }));
    return h('div', { class: 'inv-row', tid: 'brick-row-' + c.id, 'data-count': String(n) },
      brickIcoOf(c),
      h('div', { class: 'nm' }, h('span', { text: c.brick }), h('b', { text: '×' + n })),
      h('div', { class: 'sub' }, h('span', { text: '下一塊' }), bar, h('span', { text: c.type ? '可以蓋：' + c.type : '可以：鋪馬路、圈地' })));
  });
  openSheet({ kind: 'bricks', title: '磚頭庫存', sub: '變動支出照金額換磚頭，每一類各自累積；別人請客的那頓換朋友磚頭', body: [h('div', { class: 'blist' }, rows)], actions: [closeBtn()], focus: 'panel' });
}

// ---------------- 設定（Mac／手機：聲音、減少動態效果、視角；跟小鎮一起存在這台裝置） ----------------
function openSettings() {
  const sw = h('button', { type: 'button', class: 'switch', role: 'switch', 'aria-checked': String(state.settings.sound), tid: 'sound-toggle' }, h('span', { class: 'tr' }), h('span', { text: state.settings.sound ? '聲音開著' : '聲音關著' }));
  sw.addEventListener('click', () => {
    state.settings.sound = !state.settings.sound;
    sw.setAttribute('aria-checked', String(state.settings.sound));
    sw.lastChild.textContent = state.settings.sound ? '聲音開著' : '聲音關著';
    if (state.settings.sound) { ensureAudio(); beep(SND.tick); }
    scheduleSave();
  });
  const motions = h('div', { class: 'radios', role: 'radiogroup', 'aria-label': '減少動態效果' },
    [['auto', '跟系統一樣（預設）'], ['reduce', '減少'], ['normal', '正常']].map(([v, t]) => radioRow('motion', v, t, state.settings.motion === v, 'motion-' + v, val => { state.settings.motion = val; applyMotion(); scheduleSave(); })));
  const views = h('div', { class: 'radios', role: 'radiogroup', 'aria-label': '視角' },
    [['third', '第三人稱（預設）'], ['first', '第一人稱']].map(([v, t]) => radioRow('view', v, t, viewMode() === v, 'view-' + v, val => { setView(val); scheduleSave(); })));
  const body = [
    h('div', { class: 'set-sec' }, h('h3', { text: '聲音' }), sw),
    h('div', { class: 'set-sec' }, h('h3', { text: '減少動態效果' }), motions),
    h('div', { class: 'set-sec' }, h('h3', { text: '視角' }), views, para('第一人稱看不到自己，地上的框和提示列照樣會出現。' + (MAC_PHONE ? '' : '也可以按 V 鍵切換。'), { class: 'note' })),
    // [第 10 版] 店裡的小遊戲：不用先蓋，直接走進場館玩（不存、不改小鎮）
    h('div', { class: 'set-sec' }, h('h3', { text: '店裡的小遊戲' }),
      para('不用先蓋，直接走進場館玩一玩；從出口出來會回到原本的地方，小鎮不會改到。自己蓋的保齡球館、棒球場、撞球館、KTV 走進去也能玩。', { class: 'note' }),
      h('div', { class: 'row-btns' }, [['bowling', '保齡球館'], ['stadium', '棒球場（打擊練習）'], ['billiards', '撞球館'], ['ktv', 'KTV（唱歌）']].map(([k, t]) => btn(t, { tid: 'try-' + k, onclick: () => { closeSheet(); tryVenue(k); } })))),
    para('磚頭只在' + MAC_HERE + '上算，不會上傳；蓋的店、鋪的路、圈的地也只存在' + MAC_HERE + (MAC_PHONE ? '（跟電腦版的小鎮是分開的）。' : '。'), { class: 'fine' }),
  ];
  openSheet({ kind: 'settings', title: '設定', body, actions: [closeBtn()], focus: 'panel' });
}

// 電腦版走進去的場館用一般名字（不寫「示範」）
TRY_VENUES.bowling[0] = '保齡球館'; TRY_VENUES.stadium[0] = '棒球場'; TRY_VENUES.billiards[0] = '撞球館'; TRY_VENUES.ktv[0] = 'KTV';

// [第 11 版] 手機：右上按鈕最上面加〔離開〕
if (MAC_PHONE) {
  const col = document.querySelector('#hud-tr .hud-btns');
  if (col) {
    const b = h('button', { class: 'hud-btn', type: 'button', id: 'btn-leave', tid: 'btn-leave', text: '離開' });
    b.addEventListener('click', () => macLeave());
    col.insertBefore(b, col.firstChild);
  }
}

// App 收到 ready 才把資料傳進來（boot 的 DOMContentLoaded 在前面先註冊，所以先跑完）
document.addEventListener('DOMContentLoaded', () => { setTimeout(() => macPost({ type: 'ready', ok: !!renderer }), 0); });
