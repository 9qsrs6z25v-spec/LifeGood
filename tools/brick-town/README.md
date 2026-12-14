# 磚頭小鎮（電腦版小遊戲）原始碼

LifeGood 電腦版「磚頭小鎮」的原始碼、組裝腳本與測試。App 實際用的是組好的 `LifeGoodMac/BrickTown.html`（不要直接改那個檔，改這裡再組）。

## 檔案
- `src/`：分段原始碼，組裝順序 `a_core → b_world → c_play → d_ui → f_inside → g_games → e_main`（電腦版最後再加 `m_mac`）
  - `a_core`：資料、規則（磚頭怎麼算、蓋店、存檔格式檢查）
  - `b_world`：3D 小鎮（方塊、貼圖、招牌、建築）
  - `c_play`：主角、鏡頭、操作（鍵盤、滑鼠、觸控）
  - `d_ui`：面板、對話框、地圖、聲音（預設關）
  - `f_inside`：走進自己的店（店裡面的擺設、櫃台、出口）
  - `g_games`：店裡的小遊戲（保齡球館打保齡球、棒球場打擊練習、撞球館打撞球、KTV 唱歌）
  - `e_main`：主迴圈、開機、測試掛勾 `window.brickTown`
  - `m_mac`：電腦版覆寫層（接 App 的真資料、開記帳表單、本機存檔）
  - `head.html`：版面與樣式
- `build.sh`：組網頁試玩版 `town.html`（three.js 從 CDN 載入）
- `build_mac.py`：組電腦版 `mac_out/BrickTown.html`（內嵌 three.js r149、加 CSP、不連外部字型）
- `test/`、`test_mac/`：Playwright 測試（`node test/test_games.js` 等）；`test/look_games.js` 只截圖不檢查

## 使用
```
cd node && npm install          # three@0.149.0（只用 build/three.min.js 和 LICENSE）
bash build.sh                   # → town.html
python3 build_mac.py            # → mac_out/BrickTown.html，再複製到 LifeGoodMac/BrickTown.html
node test/test_games.js         # 需要 Playwright＋Chromium
node test/test_sound.js         # 小遊戲音效：預設關、每一種聲音離線量大小、快轉照數不出聲、背景／對話框時滾動聲停
node test/test_ktv.js           # KTV 選歌：六首原創短曲、上下鍵／數字鍵／點一下、再唱一首停在下一首、伴奏、手機版面
node test/test_target.js        # 撞球目標球的黃點（方向、長短、碰到別顆球或邊框就停、洞口那一點）、球碰球照剛好碰到那一刻算、打擊時手機提示變淡
node test/test_cheer.js         # 撞球「白球可能會進洞」的提醒（直接進、邊框線再過去一點、碰邊框反彈一次再擦進去）、KTV 唱完的煙火（點一下跳過、面板變淡、不碰天花板、減少動態效果）
node test/test_queue.js         # 叫號（稅務、醫療、理財小站）、店裡補的擺設：走路檢查（walkStats：走得到、不多繞、沒有圍起來的角落、沒有 0.55～0.75 m 的縫）、看得到的小東西、牌子真的看得到
# test_lib.js：頁面比 src/ 舊就直接報錯——改了原始碼要先 bash build.sh（網頁）、python3 build_mac.py（電腦版），再跑測試
node test/test_zfight.js        # 重疊閃爍檢查（店裡 17 種 × 3 種大小、小鎮每一種店 1～3 級）；修的時候用 test/zfight_report.js 看分類
```

## 規則（改的時候要守）
- 遊戲畫面不出現金額、人名；不用紅色、粉紅色；音效預設關；尊重「減少動態效果」。
- 小遊戲只是玩：不給磚頭、不改存檔、不留分數紀錄、不比較。
- 存檔只在本機；電腦版原始碼字面不出現「其他」（`build_mac.py` 會換成 \u 跳脫）。
- 原創外觀：不用任何現有遊戲的名字、角色、材質、介面；不用真實品牌、真實歌曲。
- 新加的方塊不要跟別的面疊在同一個平面、朝同一個方向（手機上會閃出鋸齒）：至少錯開 1 cm；`test_zfight.js` 會抓。
