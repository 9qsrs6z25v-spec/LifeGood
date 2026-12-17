// 店裡擺設（醫療、其他、不動產、稅務）：第三人稱從斜上方看整間
// node test/look_furnish.js <town3d> <輸出資料夾> <前綴>
const L = require(process.argv[2] + '/test_lib.js');
const path = require('path');
(async () => {
  const { server, url } = await L.startServer();
  const b = await L.launch();
  const out = process.argv[3], pre = process.argv[4] || 'x';
  const { ctx, page } = await L.open(b, url, { viewport: { width: 900, height: 640 } });
  await L.closeIntro(page);
  for (const cat of ['medical', 'other', 'realEstate', 'tax']) for (const size of [1, 3]) {
    await page.evaluate(s => brickTown.previewInside(s), { cat, size, name: '我的店' });
    await page.evaluate(() => brickTown.goInside('entry'));
    for (const [tag, yaw] of [['n', 3.14], ['s', 0]]) {
      await page.evaluate(y => brickTown.debugCam(y, 1.05, 11), yaw);
      await page.waitForTimeout(500);
      await page.screenshot({ path: path.join(out, `${pre}_${cat}_${size}_${tag}.png`) });
    }
  }
  await ctx.close(); await b.close(); server.close();
})();
