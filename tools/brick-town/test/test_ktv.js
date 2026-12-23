// [12/11] KTV 選歌：大螢幕前按空白鍵先選歌（六首原創短曲：快慢、大約幾秒、幾個音）；上下鍵、Enter、數字鍵、點一下；Esc／〔先不唱〕關掉
// 唱完〔再唱一首〕回到選歌、游標停在下一首；伴奏（前奏數拍子、每小節第一拍低音＋大鼓、剩下的拍子輕輕的）
// 剛跳出來的 0.4 秒內滑鼠、手指點的不算（雙擊、連點兩下）；手機橫拿兩欄、六首都看得到
// node test/test_ktv.js（MAC=1 跑電腦版的檔）
const L = require('../test_lib.js');
const { devices } = require('playwright');
const path = require('path');
const SHOT = n => path.join(L.DIR, 'shots', 'games', n + '.png');
require('fs').mkdirSync(path.join(L.DIR, 'shots', 'games'), { recursive: true });
const BANNED = ['失敗', '斷了', '可惜', '扣分', '降級', '落後', '排名', '贏過', '解鎖', '限時', '購買', '升級方案', '還沒做到', '比去年', '最好的一年', '升級', 'NT$'];
// 前三首：改版前的產生器算出來的指紋（每個音的時間：第幾個音，再加長度；FNV-1a）
const OLD_FP = ['a1f2c4bc', 'acaec1b4', '62025a5d'];
const fnv = s => { let x = 0x811c9dc5; for (let i = 0; i < s.length; i++) { x ^= s.charCodeAt(i); x = Math.imul(x, 0x01000193) >>> 0; } return x.toString(16); };
const fp = s => fnv(s.notes.map(n => n[0].toFixed(4) + ':' + n[1]).join(',') + '|' + s.len.toFixed(4));
(async () => {
  const { server, url } = await L.startServer();
  const b = await L.launch();
  let { ctx, page, errors } = await L.open(b, url, { viewport: { width: 1280, height: 800 } });
  await L.closeIntro(page);
  const info = () => page.evaluate(() => brickTown.mini());
  const picker = () => page.evaluate(() => {
    const s = document.querySelector('[data-testid=sheet]');
    if (!s || s.dataset.kind !== 'ktv-pick') return null;
    const body = s.querySelector('.sh-body').getBoundingClientRect(), sr = s.getBoundingClientRect();
    const rows = [...s.querySelectorAll('.ktv-row')].map(r => {
      const rr = r.getBoundingClientRect(), sub = r.querySelector('.kr-sub').getBoundingClientRect();
      return { k: Number(r.dataset.song), name: r.querySelector('.kr-name').textContent, sub: r.querySelector('.kr-sub').textContent, h: rr.height, w: rr.width, left: Math.round(rr.left),
        inBody: rr.top >= body.top - 1 && rr.bottom <= body.bottom + 1, inSheet: rr.left >= sr.left - 1 && rr.right <= sr.right + 1, subIn: sub.right <= rr.right + 1 };
    });
    const a = document.activeElement;
    return { title: s.querySelector('.sh-title').textContent, sub: (s.querySelector('.sh-sub') || {}).textContent, rows, focus: a && a.dataset ? a.dataset.song : null, onPanel: a === s, text: s.innerText };
  });
  const openPicker = async () => {   // 等選歌跳出來，再等過 0.4 秒（剛跳出來時點的不算）
    await page.waitForSelector('[data-testid=sheet][data-kind=ktv-pick]');
    await page.waitForTimeout(450);
  };
  const texts = [];
  await page.evaluate(() => brickTown.previewInside({ cat: 'friends', kind: 'ktv', size: 1, name: '好友歡唱' }));
  await page.evaluate(() => brickTown.goInside('screen0'));
  await page.click('canvas');

  // K1 大螢幕前的提示寫「選歌」；按空白鍵打開選歌，還沒開始唱；說明寫這台的按鍵名字
  const t1 = await page.evaluate(() => brickTown.target());
  await page.keyboard.press('Space');
  await page.waitForSelector('[data-testid=sheet][data-kind=ktv-pick]');
  const p1 = await picker();
  texts.push(p1.text);
  const names = p1.rows.map(r => r.name);
  L.check('K1 Space at the screen opens the song list (6 original songs, unique names, pace / seconds / notes, key name for this build); nothing started yet',
    t1 && t1.prompt.includes('選歌') && p1.title === '選一首歌' && p1.rows.length === 6 && new Set(names).size === 6 && p1.sub.includes(L.MAC ? '按 return 開始' : '按 Enter 開始') &&
    p1.rows.every(r => /^♪ /.test(r.name) && /(慢慢的|普通|輕快).*大約 \d+ 秒・\d+ 個音/.test(r.sub)) && (await info()) === null && p1.focus === '0',
    { prompt: t1 && t1.prompt, p1: { title: p1.title, sub: p1.sub, rows: p1.rows.map(r => r.name + '｜' + r.sub), focus: p1.focus } });
  await page.screenshot({ path: SHOT('k1_picker') });

  // K2 上下鍵移動（繞圈），Enter 開始那一首
  await page.keyboard.press('ArrowDown'); await page.keyboard.press('ArrowDown');
  const f2a = (await picker()).focus;
  await page.keyboard.press('ArrowUp'); await page.keyboard.press('ArrowUp'); await page.keyboard.press('ArrowUp');
  const f2b = (await picker()).focus;
  await page.keyboard.press('ArrowDown');
  await page.keyboard.press('Enter');
  await page.waitForFunction(() => brickTown.mini() && brickTown.mini().kind === 'ktv');
  let m = await info();
  const title2 = await page.evaluate(() => document.querySelector('.mh-title').textContent);
  L.check('K2 arrows move (wrapping), Enter starts the focused song; HUD title has its name', f2a === '2' && f2b === '5' && m.songK === 0 && m.phase === 'play' && title2 === '唱歌・' + m.song && !(await picker()), { f2a, f2b, songK: m.songK, title2 });
  await page.evaluate(() => brickTown.miniEnd());

  // K3 Esc 關掉：沒有開始；〔先不唱〕也一樣；數字鍵 5 直接開始第 5 首（圓舞曲：三拍子）
  await page.keyboard.press('Space');
  await openPicker();
  await page.keyboard.press('Escape');
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));
  const e3 = await info();
  await page.keyboard.press('Space');
  await openPicker();
  await page.click('[data-testid=sheet-close]');
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));
  const c3 = await info();
  await page.keyboard.press('Space');
  await openPicker();
  await page.keyboard.press('Digit5');
  await page.waitForFunction(() => brickTown.mini() && brickTown.mini().kind === 'ktv');
  m = await info();
  L.check('K3 Esc / 〔先不唱〕 close without starting; digit 5 starts song 5 (a waltz, 3 beats a bar)', e3 === null && c3 === null && m.songK === 4 && m.beats === 3 && m.song === '磚頭圓舞曲', { e3, c3, m: m && [m.songK, m.song, m.beats] });
  await page.evaluate(() => brickTown.miniEnd());

  // K3b 點到標題（焦點離開歌單）：↓ 回到游標那一首、數字鍵照樣有用；Ctrl＋數字不算
  await page.keyboard.press('Space');
  await openPicker();
  await page.keyboard.press('ArrowDown');   // 游標到第 2 首
  await page.click('.sheet[data-kind=ktv-pick] .sh-title');
  const lost = await picker();
  await page.keyboard.press('ArrowDown');
  const back3 = (await picker()).focus;
  await page.click('.sheet[data-kind=ktv-pick] .sh-title');
  await page.keyboard.press('Control+Digit3');
  const ctrl3 = { mini: await info(), open: !!(await picker()) };
  await page.keyboard.press('Digit3');
  await page.waitForFunction(() => brickTown.mini() && brickTown.mini().kind === 'ktv');
  m = await info();
  L.check('K3b after a click on the title, ↓ goes back to the cursor song and digit keys still work; Ctrl+digit does nothing',
    lost.focus == null && back3 === '1' && ctrl3.mini === null && ctrl3.open && m.songK === 2, { lostFocus: lost.focus, onPanel: lost.onPanel, back3, ctrl3: ctrl3.open, songK: m.songK });
  await page.evaluate(() => brickTown.miniEnd());

  // K3c 雙擊〔選歌〕的地方、雙擊〔再唱一首〕：第二下不會點到剛跳出來的歌單（沒開始唱、歌單還開著、游標在該在的那一首）
  await page.evaluate(() => { brickTown.miniStart('ktv', 0, { song: 1 }); brickTown.miniFreeze(true); brickTown.miniSim(60); });
  await page.waitForSelector('[data-testid=mini-end-big]');
  await page.waitForTimeout(450);
  await page.dblclick('[data-testid=mini-again]');
  await page.waitForTimeout(150);
  const dbl = { mini: await info(), p: await picker() };
  L.check('K3c double-click on 〔再唱一首〕: the second click does not start or close anything; the cursor is on the next song',
    dbl.mini === null && dbl.p && dbl.p.focus === '2', { mini: dbl.mini && dbl.mini.songK, focus: dbl.p && dbl.p.focus });
  await page.keyboard.press('Escape');
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));

  // K4 六首都不一樣：前三首跟以前一模一樣（每個音）、長度 20～40 秒、第 4 首有拉長的音、第 6 首每秒的音最多；每小節第一拍都有音
  const songs = await page.evaluate(() => [0, 1, 2, 3, 4, 5].map(k => brickTown.ktvNotes(k)));
  const fps = songs.slice(0, 3).map(fp);
  const nps = songs.map(s => s.notes.length / s.len);
  const noDownbeat = [];
  songs.forEach((s, k) => { const spb = 60 / s.bpm; for (let bar = 0; bar < s.bars; bar++) { const t = (s.lead + bar * s.beats) * spb; if (!s.notes.some(n => Math.abs(n[0] - t) < 1e-6)) noDownbeat.push([k, bar]); } });
  L.check('K4 six distinct songs: the first three note-for-note unchanged, 20–40 s each, song 4 has held notes, song 6 has the most notes per second, every bar starts with a note',
    fps.join(',') === OLD_FP.join(',') && songs.every(s => s.len >= 20 && s.len <= 40) && songs[3].notes.filter(n => n[2]).length >= 3 &&
    nps[5] > Math.max(...nps.slice(0, 5)) && noDownbeat.length === 0 && new Set(songs.map(s => s.notes.length + '|' + s.bpm)).size === 6,
    { fps, songs: songs.map(s => [s.name, s.notes.length, +s.len.toFixed(1), s.beats, s.notes.filter(n => n[2]).length]), nps: nps.map(x => +x.toFixed(3)), noDownbeat });
  // 拉長的音跟短的一樣，中間對準時間點（不然手機上照黃線按會晚）
  const cen = await page.evaluate(() => {
    const lane = document.createElement('div'); lane.id = 'mini-lane'; lane.style.visibility = 'hidden';
    const a = document.createElement('b'), c = document.createElement('b');
    a.className = 'ml-note'; c.className = 'ml-note long'; a.style.left = c.style.left = '50%';
    lane.append(a, c); document.body.append(lane);
    const ra = a.getBoundingClientRect(), rc = c.getBoundingClientRect(), out = { short: ra.left + ra.width / 2, long: rc.left + rc.width / 2, wl: rc.width, ws: ra.width };
    lane.remove();
    return out;
  });
  L.check('K4b a held note is drawn wider but centred on its time like a short one', Math.abs(cen.short - cen.long) < 0.5 && cen.wl > cen.ws * 1.4, cen);

  // K5 伴奏（快轉）：前奏一小節數拍子、每小節第一拍低音＋大鼓、剩下的拍子 hat；歌唱完就停；旋律每個音一聲
  const acc = await page.evaluate(async () => {
    const out = [];
    for (const k of [0, 3, 4]) {
      brickTown.miniStart('ktv', 0, { song: k });
      brickTown.miniFreeze(true);
      const x = brickTown.miniSim(60);
      out.push({ k, snd: x.snd, beatsHeard: x.beatsHeard, bars: x.bars, beats: x.beats, lead: x.lead, notes: x.notes, played: x.played, phase: x.phase });
      brickTown.miniEnd();
    }
    return out;
  });
  const okAcc = acc.every(a => a.snd.bass === a.bars && a.snd.kick === a.bars && a.snd.hat === a.lead + a.bars * (a.beats - 1) && a.beatsHeard === a.lead + a.bars * a.beats && a.snd.note === a.notes && a.played === a.notes);
  L.check('K5 backing: count-in, bass + kick on each bar, hats on the other beats, one melody sound per note, stops when the song ends', okAcc, acc.map(a => ({ k: a.k, snd: a.snd, beatsHeard: a.beatsHeard, bars: a.bars, lead: a.lead, notes: a.notes, phase: a.phase })));
  const r5 = {};
  for (const [n, k] of [['note', [392, 0.25]], ['note', [523, 0.6]], ['bass', 98], ['kick', null], ['hat', null]]) r5[n + (k && k[1] === 0.6 ? 'Long' : '')] = await page.evaluate(([n, k]) => brickTown.sfxRender(n, 1, k), [n, k]);
  L.check('K5b melody and backing sounds render (audible, not clipping)', Object.values(r5).every(r => r && r.peak >= 0.02 && r.peak <= 0.5 && r.dur < 0.7), r5);

  // K6 唱完：〔再唱一首〕回到選歌、游標在下一首；Enter 就唱下一首
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));
  await page.evaluate(() => brickTown.goInside('screen0'));
  await page.click('canvas');
  await page.keyboard.press('Space');
  await openPicker();
  await page.click('[data-testid=ktv-song-2]');
  await page.waitForFunction(() => brickTown.mini() && brickTown.mini().songK === 2);
  await page.evaluate(() => { brickTown.miniFreeze(true); brickTown.miniSim(60); });
  await page.waitForSelector('[data-testid=mini-end-big]');
  const endTxt = await page.evaluate(() => document.querySelector('[data-testid=sheet]').innerText);
  texts.push(endTxt);
  await page.waitForTimeout(450);
  await page.click('[data-testid=mini-again]');
  await page.waitForSelector('[data-testid=sheet][data-kind=ktv-pick]');
  const p6 = await picker();
  await page.keyboard.press('Enter');
  await page.waitForFunction(() => brickTown.mini() && brickTown.mini().kind === 'ktv');
  m = await info();
  L.check('K6 再唱一首 → back to the list with the cursor on the next song; Enter sings it', p6 && p6.focus === '3' && m.songK === 3 && m.phase === 'play', { focus: p6 && p6.focus, songK: m.songK });
  await page.evaluate(() => brickTown.miniEnd());
  await page.evaluate(() => { brickTown.miniStart('ktv', 0, { song: 5 }); brickTown.miniFreeze(true); brickTown.miniSim(60); });
  await page.waitForSelector('[data-testid=mini-end-big]');
  await page.waitForTimeout(450);
  await page.click('[data-testid=mini-again]');
  await page.waitForSelector('[data-testid=sheet][data-kind=ktv-pick]');
  const p6b = await picker();
  await page.keyboard.press('Escape');
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));
  L.check('K6b after the last song the cursor wraps to the first; Esc leaves nothing running', p6b && p6b.focus === '0' && (await info()) === null, { focus: p6b && p6b.focus });

  // K7 唱歌中按空白鍵（不是選歌）：照舊判定音符，不會又打開選歌
  await page.keyboard.press('Space');
  await openPicker();
  await page.keyboard.press('Digit1');
  await page.waitForFunction(() => brickTown.mini() && brickTown.mini().kind === 'ktv');
  await page.evaluate(() => brickTown.miniFreeze(true));
  await page.evaluate(s => brickTown.miniSim(s), Math.max(0, (await info()).nextIn));
  await page.keyboard.press('Space');
  const m7 = await info();
  L.check('K7 Space while singing judges a note (no picker reopens)', m7.perfect + m7.good === 1 && !(await picker()), { perfect: m7.perfect, good: m7.good });
  await page.evaluate(() => brickTown.miniEnd());

  // K7b 兩欄（矮的電腦視窗也會）：↓ 往下一列、→ 下一首
  await page.setViewportSize({ width: 900, height: 450 });
  await page.waitForTimeout(200);
  await page.keyboard.press('Space');
  await openPicker();
  await page.keyboard.press('ArrowDown');
  const g1 = (await picker()).focus;
  await page.keyboard.press('ArrowRight');
  const g2 = (await picker()).focus;
  const cols7 = new Set((await picker()).rows.map(r => r.left)).size;
  await page.keyboard.press('Escape');
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));
  await page.setViewportSize({ width: 1280, height: 800 });
  L.check('K7b two-column list (short window): ↓ moves down a row, → to the next song', cols7 === 2 && g1 === '2' && g2 === '3', { cols7, g1, g2 });

  const bad = BANNED.filter(w => texts.join('\n').includes(w));
  const pe = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  L.check('K8 no page errors, no banned words (desktop)', pe.length === 0 && bad.length === 0, { pe, bad });
  await ctx.close();

  // K9 手機（直拿、橫拿；橫拿再加上瀏海和底下橫條的空間）：右下按鈕寫〔選歌〕、點了跳出歌單；一首一列、列夠高、字在列裡面；
  // 橫拿兩欄、六首都看得到不用捲；直拿〔再唱一首〕時游標那一首捲到看得見；連點兩下不會誤點；點一下就唱
  for (const [dev, land, insets] of [['iPhone SE', false, false], ['iPhone 13', false, false], ['iPhone 13', true, false], ['iPhone 13', true, true], ['iPhone SE (3rd gen)', true, true], ['iPhone SE', true, true]]) {
    const d = Object.assign({}, devices[dev]);
    if (land) d.viewport = { width: d.viewport.height, height: d.viewport.width };
    ({ ctx, page, errors } = await L.open(b, url, d));
    await L.closeIntro(page);
    if (insets) await page.addStyleTag({ content: '.compact .sheet{padding-left:47px!important;padding-right:47px!important}.compact .sheet>.sh-actions{padding-bottom:27px!important}' });
    await page.evaluate(() => brickTown.previewInside({ cat: 'friends', kind: 'ktv', size: 1, name: '好友歡唱' }));
    await page.evaluate(() => brickTown.goInside('screen0'));
    await page.waitForTimeout(200);
    const act = await page.evaluate(() => { const a = document.querySelector('[data-testid=action-btn]'); return a ? { shown: !a.hidden && a.offsetParent !== null, text: a.textContent } : null; });
    await page.locator('[data-testid=action-btn]').tap({ timeout: 5000 });
    await page.waitForSelector('[data-testid=sheet][data-kind=ktv-pick]', { timeout: 5000 });
    await page.waitForTimeout(450);
    const p9 = await picker();
    const name = 'k9_picker_' + dev.replace(/[\s()]/g, '') + (land ? '_land' : '') + (insets ? '_insets' : '');
    await page.screenshot({ path: SHOT(name) });
    const lefts = new Set(p9.rows.map(r => r.left)).size;
    const ok9 = act && act.shown && act.text.includes('選歌') && p9 && p9.rows.length === 6 && p9.rows.every(r => r.h >= 44 && r.inSheet && r.subIn) &&
      (land ? (lefts === 2 && p9.rows.every(r => r.inBody)) : lefts === 1) && p9.sub.includes('點一首');
    // 連點兩下〔先不唱〕的位置以外：剛打開時點的不算（關掉再從按鈕連點兩下）
    await page.locator('[data-testid=sheet-close]').tap();
    await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));
    const box = await page.locator('[data-testid=action-btn]').boundingBox();
    await page.touchscreen.tap(box.x + box.width / 2, box.y + box.height / 2);
    await page.waitForTimeout(80);
    await page.touchscreen.tap(box.x + box.width / 2, box.y + box.height / 2);
    await page.waitForTimeout(150);
    const dbl9 = { open: !!(await picker()), mini: await info() };
    await page.waitForTimeout(400);
    await page.locator('[data-testid=ktv-song-1]').scrollIntoViewIfNeeded();
    await page.locator('[data-testid=ktv-song-1]').tap();
    await page.waitForFunction(() => brickTown.mini() && brickTown.mini().kind === 'ktv');
    const m9 = await info();
    // 直拿：第 4 首唱完按〔再唱一首〕，游標那一首（第 5 首）要捲到看得見
    let scrolled = null;
    if (!land) {
      await page.evaluate(() => { brickTown.miniEnd(); brickTown.miniStart('ktv', 0, { song: 3 }); brickTown.miniFreeze(true); brickTown.miniSim(60); });
      await page.waitForSelector('[data-testid=mini-end-big]');
      await page.waitForTimeout(450);
      await page.locator('[data-testid=mini-again]').tap();
      await page.waitForSelector('[data-testid=sheet][data-kind=ktv-pick]');
      const p9b = await picker();
      scrolled = p9b && p9b.focus === '4' && p9b.rows[4].inBody;
    }
    const pe9 = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
    L.check('K9 phone ' + dev + (land ? ' landscape' : '') + (insets ? ' (with safe-area insets)' : '') + ': 〔選歌〕 button opens the list, rows fit (2 columns, all six visible in landscape), a double tap does not mis-pick, a tap starts the song' + (land ? '' : ', the cursor song is scrolled into view after 再唱一首'),
      ok9 && dbl9.open && dbl9.mini === null && m9.songK === 1 && (land || scrolled) && pe9.length === 0,
      { act, rows: p9 && p9.rows.map(r => [Math.round(r.h), r.left, r.inBody, r.inSheet, r.subIn]), lefts, dbl9: { open: dbl9.open, mini: dbl9.mini && dbl9.mini.songK }, songK: m9.songK, scrolled, pe9, sub: p9 && p9.sub });
    await ctx.close();
  }
  const r = L.summary();
  await b.close(); server.close();
  process.exit(r.fails ? 1 : 0);
})();
