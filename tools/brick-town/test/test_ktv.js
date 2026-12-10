// [12/11] KTV 選歌：大螢幕前按空白鍵先選歌（六首原創短曲：快慢、大約幾秒、幾個音）；上下鍵、Enter、數字鍵、點一下；Esc／〔先不唱〕關掉
// 唱完〔再唱一首〕回到選歌、游標停在下一首；伴奏（前奏數拍子、每小節第一拍低音＋大鼓、其他拍輕輕的拍子）
// node test/test_ktv.js（MAC=1 跑電腦版的檔）
const L = require('../test_lib.js');
const { devices } = require('playwright');
const path = require('path');
const SHOT = n => path.join(L.DIR, 'shots', 'games', n + '.png');
require('fs').mkdirSync(path.join(L.DIR, 'shots', 'games'), { recursive: true });
const BANNED = ['失敗', '斷了', '可惜', '扣分', '降級', '落後', '排名', '贏過', '解鎖', '限時', '購買', '升級方案', '還沒做到', '比去年', '最好的一年', '升級', 'NT$'];
(async () => {
  const { server, url } = await L.startServer();
  const b = await L.launch();
  let { ctx, page, errors } = await L.open(b, url, { viewport: { width: 1280, height: 800 } });
  await L.closeIntro(page);
  const info = () => page.evaluate(() => brickTown.mini());
  const picker = () => page.evaluate(() => {
    const s = document.querySelector('[data-testid=sheet]');
    if (!s || s.dataset.kind !== 'ktv-pick') return null;
    const rows = [...s.querySelectorAll('.ktv-row')].map(r => ({ k: Number(r.dataset.song), name: r.querySelector('.kr-name').textContent, sub: r.querySelector('.kr-sub').textContent, h: r.getBoundingClientRect().height, w: r.getBoundingClientRect().width }));
    const a = document.activeElement;
    return { title: s.querySelector('.sh-title').textContent, sub: (s.querySelector('.sh-sub') || {}).textContent, rows, focus: a && a.dataset ? a.dataset.song : null, text: s.innerText };
  });
  const texts = [];
  await page.evaluate(() => brickTown.previewInside({ cat: 'friends', kind: 'ktv', size: 1, name: '好友歡唱' }));
  await page.evaluate(() => brickTown.goInside('screen0'));
  await page.click('canvas');

  // K1 大螢幕前的提示寫「選歌」；按空白鍵打開選歌，還沒開始唱
  const t1 = await page.evaluate(() => brickTown.target());
  await page.keyboard.press('Space');
  await page.waitForSelector('[data-testid=sheet][data-kind=ktv-pick]');
  const p1 = await picker();
  texts.push(p1.text);
  const names = p1.rows.map(r => r.name);
  L.check('K1 Space at the screen opens the song list (6 original songs, unique names, pace / seconds / notes); nothing started yet',
    t1 && t1.prompt.includes('選歌') && p1.title === '選一首歌' && p1.rows.length === 6 && new Set(names).size === 6 &&
    p1.rows.every(r => /^♪ /.test(r.name) && /(慢慢的|普通|輕快).*大約 \d+ 秒・\d+ 個音/.test(r.sub)) && (await info()) === null && p1.focus === '0',
    { prompt: t1 && t1.prompt, p1: { title: p1.title, rows: p1.rows.map(r => r.name + '｜' + r.sub), focus: p1.focus } });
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
  await page.waitForSelector('[data-testid=sheet][data-kind=ktv-pick]');
  await page.keyboard.press('Escape');
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));
  const e3 = await info();
  await page.keyboard.press('Space');
  await page.waitForSelector('[data-testid=sheet][data-kind=ktv-pick]');
  await page.click('[data-testid=sheet-close]');
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));
  const c3 = await info();
  await page.keyboard.press('Space');
  await page.waitForSelector('[data-testid=sheet][data-kind=ktv-pick]');
  await page.keyboard.press('Digit5');
  await page.waitForFunction(() => brickTown.mini() && brickTown.mini().kind === 'ktv');
  m = await info();
  L.check('K3 Esc / 〔先不唱〕 close without starting; digit 5 starts song 5 (a waltz, 3 beats a bar)', e3 === null && c3 === null && m.songK === 4 && m.beats === 3 && m.song === '磚頭圓舞曲', { e3, c3, m: m && [m.songK, m.song, m.beats] });
  await page.evaluate(() => brickTown.miniEnd());

  // K4 六首都不一樣：前三首跟以前一模一樣（音數）、長度 20～40 秒、第 4 首有拉長的音、第 6 首半拍音最多
  const songs = await page.evaluate(async () => {
    const out = [];
    for (let k = 0; k < 6; k++) { brickTown.miniStart('ktv', 0, { song: k }); const x = brickTown.mini(); out.push({ k: x.songK, name: x.song, notes: x.notes, len: x.len, beats: x.beats, bars: x.bars, bpm: x.bpm, longNotes: x.longNotes }); brickTown.miniEnd(); }
    return out;
  });
  const dens = songs.map(s => s.notes / (s.bars * s.beats));
  L.check('K4 six distinct songs: the first three unchanged, 20–40 s each, song 4 has held notes, song 6 is the busiest',
    songs.map(s => s.notes).slice(0, 3).join(',') === '55,52,54' && songs.every(s => s.len >= 20 && s.len <= 40) && songs[3].longNotes >= 3 && dens[5] === Math.max(...dens) && new Set(songs.map(s => s.notes + '|' + s.bpm)).size === 6,
    songs.map(s => [s.name, s.notes, +s.len.toFixed(1), s.beats, s.longNotes]));

  // K5 伴奏（快轉）：前奏一小節數拍子、每小節第一拍低音＋大鼓、其他拍 hat；歌唱完就停；旋律每個音一聲
  const acc = await page.evaluate(async () => {
    const out = [];
    for (const k of [0, 4]) {
      brickTown.miniStart('ktv', 0, { song: k });
      brickTown.miniFreeze(true);
      const x = brickTown.miniSim(60);
      out.push({ k, snd: x.snd, beatsHeard: x.beatsHeard, bars: x.bars, beats: x.beats, lead: x.lead, notes: x.notes, played: x.played, phase: x.phase });
      brickTown.miniEnd();
    }
    return out;
  });
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]') || document.querySelector('[data-testid=sheet]').dataset.kind !== 'mini-end').catch(() => {});
  const okAcc = acc.every(a => a.snd.bass === a.bars && a.snd.kick === a.bars && a.snd.hat === a.lead + a.bars * (a.beats - 1) && a.beatsHeard === a.lead + a.bars * a.beats && a.snd.note === a.notes && a.played === a.notes);
  L.check('K5 backing: count-in, bass + kick on each bar, hats on the other beats, one melody sound per note, stops when the song ends', okAcc, acc.map(a => ({ k: a.k, snd: a.snd, beatsHeard: a.beatsHeard, bars: a.bars, lead: a.lead, notes: a.notes, phase: a.phase })));
  // 每一種伴奏的聲音畫得出來
  const r5 = {};
  for (const [n, k] of [['note', [392, 0.25]], ['bass', 98], ['kick', null], ['hat', null]]) r5[n] = await page.evaluate(([n, k]) => brickTown.sfxRender(n, 1, k), [n, k]);
  L.check('K5b melody and backing sounds render (audible, not clipping)', Object.values(r5).every(r => r && r.peak >= 0.02 && r.peak <= 0.6 && r.dur < 0.7), r5);

  // K6 唱完：〔再唱一首〕回到選歌、游標在下一首；Enter 就唱下一首
  // 先讓結算卡跳出來（快轉到唱完）
  if (await page.$('[data-testid=sheet]')) { await page.click('[data-testid=mini-back]').catch(() => {}); }
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));
  await page.evaluate(() => brickTown.goInside('screen0'));
  await page.click('canvas');
  await page.keyboard.press('Space');
  await page.waitForSelector('[data-testid=sheet][data-kind=ktv-pick]');
  await page.click('[data-testid=ktv-song-2]');
  await page.waitForFunction(() => brickTown.mini() && brickTown.mini().songK === 2);
  await page.evaluate(() => { brickTown.miniFreeze(true); brickTown.miniSim(60); });
  await page.waitForSelector('[data-testid=mini-end-big]');
  const endTxt = await page.evaluate(() => document.querySelector('[data-testid=sheet]').innerText);
  texts.push(endTxt);
  await page.click('[data-testid=mini-again]');
  await page.waitForSelector('[data-testid=sheet][data-kind=ktv-pick]');
  const p6 = await picker();
  await page.keyboard.press('Enter');
  await page.waitForFunction(() => brickTown.mini() && brickTown.mini().kind === 'ktv');
  m = await info();
  L.check('K6 再唱一首 → back to the list with the cursor on the next song; Enter sings it', p6 && p6.focus === '3' && m.songK === 3 && m.phase === 'play', { focus: p6 && p6.focus, songK: m.songK });
  await page.evaluate(() => brickTown.miniEnd());
  // 最後一首唱完，下一首繞回第一首
  await page.evaluate(() => { brickTown.miniStart('ktv', 0, { song: 5 }); brickTown.miniFreeze(true); brickTown.miniSim(60); });
  await page.waitForSelector('[data-testid=mini-end-big]');
  await page.click('[data-testid=mini-again]');
  await page.waitForSelector('[data-testid=sheet][data-kind=ktv-pick]');
  const p6b = await picker();
  await page.keyboard.press('Escape');
  await page.waitForFunction(() => !document.querySelector('[data-testid=sheet]'));
  L.check('K6b after the last song the cursor wraps to the first; Esc leaves nothing running', p6b && p6b.focus === '0' && (await info()) === null, { focus: p6b && p6b.focus });

  // K7 唱歌中按空白鍵（不是選歌）：照舊判定音符，不會又打開選歌
  await page.keyboard.press('Space');
  await page.waitForSelector('[data-testid=sheet][data-kind=ktv-pick]');
  await page.keyboard.press('Digit1');
  await page.waitForFunction(() => brickTown.mini() && brickTown.mini().kind === 'ktv');
  await page.evaluate(() => brickTown.miniFreeze(true));
  const n7 = await page.evaluate(() => { const x = brickTown.mini(); return x.nextIn; });
  await page.evaluate(s => brickTown.miniSim(s), Math.max(0, (await info()).nextIn));
  await page.keyboard.press('Space');
  const m7 = await info();
  L.check('K7 Space while singing judges a note (no picker reopens)', m7.perfect + m7.good === 1 && !(await picker()), { n7, perfect: m7.perfect, good: m7.good });
  await page.evaluate(() => brickTown.miniEnd());

  const bad = BANNED.filter(w => texts.join('\n').includes(w));
  const pe = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
  L.check('K8 no page errors, no banned words (desktop)', pe.length === 0 && bad.length === 0, { pe, bad });
  await ctx.close();

  // K9 手機（直拿、橫拿）：一首一列、點一下就開始；字放得下、列夠高（≥ 44px）、不用左右捲
  for (const [dev, land] of [['iPhone SE', false], ['iPhone 13', false], ['iPhone 13', true]]) {
    const d = Object.assign({}, devices[dev]);
    if (land) d.viewport = { width: d.viewport.height, height: d.viewport.width };
    ({ ctx, page, errors } = await L.open(b, url, d));
    await L.closeIntro(page);
    await page.evaluate(() => brickTown.previewInside({ cat: 'friends', kind: 'ktv', size: 1, name: '好友歡唱' }));
    await page.evaluate(() => brickTown.goInside('screen0'));
    await page.locator('[data-testid=action-btn], #act-btn, .act-btn').first().tap().catch(async () => { await page.evaluate(() => brickTown.interact()); });
    await page.waitForSelector('[data-testid=sheet][data-kind=ktv-pick]', { timeout: 5000 }).catch(async () => { await page.evaluate(() => brickTown.interact()); await page.waitForSelector('[data-testid=sheet][data-kind=ktv-pick]'); });
    const p9 = await picker();
    const vw = await page.evaluate(() => ({ w: window.innerWidth, sw: document.documentElement.scrollWidth, keys: [...document.querySelectorAll('.ktv-row .k')].filter(e => e.offsetParent !== null).length,
      clip: [...document.querySelectorAll('.ktv-row .kr-sub, .ktv-row .kr-name')].some(e => e.scrollWidth > e.clientWidth + 1) }));
    await page.screenshot({ path: SHOT('k9_picker_' + dev.replace(/\s/g, '') + (land ? '_land' : '')) });
    await page.locator('[data-testid=ktv-song-1]').scrollIntoViewIfNeeded();
    await page.tap('[data-testid=ktv-song-1]');
    await page.waitForFunction(() => brickTown.mini() && brickTown.mini().kind === 'ktv');
    const m9 = await info();
    const pe9 = errors.filter(e => !/fonts\.(googleapis|gstatic)|Failed to load resource/.test(e));
    L.check('K9 phone ' + dev + (land ? ' landscape' : '') + ': rows ≥ 44px, fit the width, no key hints, tap starts the song, no errors',
      p9 && p9.rows.length === 6 && p9.rows.every(r => r.h >= 44 && r.w <= vw.w) && vw.sw <= vw.w && vw.keys === 0 && !vw.clip && m9.songK === 1 && pe9.length === 0 && p9.sub.includes('點一首'),
      { rows: p9 && p9.rows.map(r => [Math.round(r.h), Math.round(r.w)]), vw, songK: m9.songK, pe9, sub: p9 && p9.sub });
    await ctx.close();
  }
  const r = L.summary();
  await b.close(); server.close();
  process.exit(r.fails ? 1 : 0);
})();
