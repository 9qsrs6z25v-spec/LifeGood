# 機台詳情匯出（圖片＋文字）施工規格 v2（12/7 規劃；第三輪審查後修正）

使用者 12/7 回報：機台詳情頁（EquipmentDetailCard，LifeGood/Views/Life/SubordinateEquipmentView.swift:1478 起）沒有匯出，要圖片和文字匯出。
研究結果（兩個 agent）＋審查（一個 agent）的重點都收在這份；寫程式的人照這份做，不用重讀研究。

## 0. 範圍
- 只做 iPhone／iPad App。電腦版沒有機台頁，也讀不到機台資料（MacCloud 只讀 5 個錢的鍵）。
- 機台詳情本來就要訂閱才開得到（三個開啟點都有鎖），匯出跟著頁面走，不另外鎖。
- 發版：25.656（1409）。原本排在這個位置的手機小鎮入口順延成 25.657。

## 1. 入口（右上只留兩格）
- 現在右上是〔複製〕〔編輯〕。再加一個會擠到 iPhone SE／mini（iOS 26 每個按鈕都有膠囊背景），標題「機台詳情」會被截斷。
- 做法（跟部屬卡片一樣）：右上一個 ToolbarItem，裡面 HStack(spacing: 16)：
  - 「…」（ellipsis.circle）選單：〔匯出圖片…〕(photo)〔匯出文字…〕(text.alignleft)、Divider、〔複製這台設備…〕(plus.square.on.square)
  - 〔編輯〕（bold，跟現在一樣）
- accessibilityLabel：「更多」。選單項目在下一個 runloop 才改 state（v25.614 規則）。
- Changelog 要有一行【調整】：〔複製〕收進右上「…」，改叫〔複製這台設備…〕。

## 2. 選項頁「匯出機台詳情」（一個 sheet）
- 〔圖片｜文字〕：SubExportFormat，從選單帶進來，可以切。
- 時間軸〔全部 N｜只看這台 M〕：只有這台有上下游紀錄時出現；用 EquipmentTimelineScopePicker（internal）綁本地 @State，
  初值讀 equipment.timelineOnlyThis，**不寫回去**（不然畫面後面跟著變）。
- 期間：〔全部〕〔今年〕〔近 3 個月〕〔本月〕（v1 不做〔自訂…〕）。預設〔全部〕。說明照部屬匯出：「期間只切做完的、發生過的」。
  呼叫 SubExportComposer.periodRange 要先 `var o = SubExportOptions(); o.period = p`。
- 要放哪些（勾選；預設全勾，敏感的不勾）：
  - 機台資料（名稱、已停用日期、系統、部門、負責人、四格數字）
  - 備註
  - 機台時間軸
  - 警報處理回報
  - 任務、報告、會議的明細（內容、日期、議程）
  - 關聯機台
  - 關聯任務
  - 敏感（出廠不勾，分享前提醒會點名）：任務、報告、會議的備註（可能 @ 到別的同仁）
- 名字：〔寫出名字｜改成「○○」〕，預設寫出名字。改成○○ **只換有欄位的名字**（負責人、處理人、任務／報告／會議的負責人）；
  內容、備註這些自己打的字不換，分享前提醒會列出裡面還有誰的名字（見 §6）。
- 每頁幾項：不用 exportPageSizeDialog（它的〔全部一頁〕會讓長圖變白圖）。讀共用的 @AppStorage("export_items_per_page")（部屬匯出也用這個），夾在 1…200，
  底下顯示「約 N 張（每頁 P 項）」，超過 20 張變橘色提醒（照 manyPages）。
- 文字很長（> 4,000 字）時提醒「很長，貼到 LINE 可能被截斷」（照 longTextChars）。
- 「不會匯出」小卡：缺失任務、任務分數、逾期與待回報標記、像一對一的會議。
- 〔匯出〕：什麼都沒勾、或勾了但一筆都沒有時不能按，並寫原因。
- 記住上次：@AppStorage("equipment.exportOptions")（JSON 字串，只存勾選、期間、名字模式；decodeIfPresent，看不懂用預設；
  本機、不上 iCloud、不進 App Group、不是 lifegood_*_vN）。範圍和格式不記。
- 產圖中：覆蓋「正在產生圖片…（約 N 張）」、interactiveDismissDisabled；一張都出不來「圖片出不來」；部分出不來「有 N 張出不來」在分享面板關掉後才說；
  分享過一次後〔取消〕變〔完成〕。（照 SubordinateExportSheet.swift:346-382、750-764。）
- 機台在 sheet 開著時被刪掉：關掉 sheet 並提示（照 gone alert，SubordinateExportSheet.swift:161-165）。

## 3. 永遠不匯出
- **缺失任務整筆拿掉**（isDereliction）：時間軸（這台和上下游）、關聯任務、所有數字（全部 N／只看這台 M、未完成 a／全部 b、約 N 張、DEBUG 斷言）都不算。
  警報的自動任務如果被改成缺失：警報那一列照樣出（那是機台的事件），**處理回報整塊不出**。
- 任務分數、自訂分。
- 「逾期」「待回報」標記。做完的任務／報告：列的日期用完成時間，**不寫截止日**（兩個都寫就算得出逾期）；還沒做完的照寫「截止 M/d」。
- 處理措施、回復結果是空的就不寫那一行（不印「（未填）」「（尚未回報）」，那就是待回報）。
- 名稱像一對一的會議（SubExportComposer.isOneOnOneName）：整列不出去，也不算數。
- 檔名不放任何名字，也不放機台名（機台名是自己打的字，可能有人名）：固定「機台詳情_yyyyMMdd_HHmm[_N之M].jpg」。

## 4. 圖片（SubExportImage.renderPaged：430pt、一律淺色、.large 字級、每頁重複標頭、頁尾「第 N 頁／共 M 頁 · 美好人生 … 匯出」）
- 不拍畫面上的 View（有按鈕、＋、收合狀態、跑馬燈字、maxHeight .infinity 會出白圖）；另外寫靜態的列。
- 標頭：pageHeader(title: 「⚙️ {機台名}・機台詳情」, trailing: 期間；有上下游的列時再加「・只看這台／含上下游」)。
- 第一頁 board：齒輪方塊＋機台名＋膠囊（已停用 日期／系統／部門／負責人或「未指派負責人」）＋四格（PM 總數、距上次 PM ≥90 天橘色、警報總數、30 天警報），
  標「全部紀錄」（四格是全部的數字，不跟期間）。HeroKpiCell 是白字用在英雄卡，不適合；照 kpiRow 自己畫。
- 區塊：SubExportSectionTitle＋SubExportRow（都是 internal）：
  1. 💬 備註：一列全文；沒寫就整塊不放。
  2. ⏱ 機台時間軸（N）：**標題和六色圖例放在同一個 header View**（換頁時一起重複）：停機橘、PM・復機綠、警報紅、任務青、報告紫、會議靛。
     - 每列：種類膠囊、日期時間、內容（空的用種類當標題）；上下游來的列有「上游・X」「下游・X」；任務／報告／會議有負責人膠囊、已完成；警報有「PM 後 N 天」。
     - 警報下面直接放處理回報（狀態、處理人、處理措施、回復結果、完成時間；空的不寫）。
     - **去重**：這台自己的警報有處理回報時，那個警報的自動任務不再出一列（關聯任務那邊照樣列一行）。
     - 會議議程：每一項一個縮排列（算進「約 N 張」）。
  3. 🔗 關聯機台（N）：上游、下游兩組；每台：名稱＋「已停用・系統・部門・PM n・警報 n」（數字是全部紀錄）。
  4. 📋 關聯任務（未完成 a／全部 b）：未完成在前、做完的在後；每列一行：標題＋「{負責人}・截止 M/d」或「完成 M/d」；可以留「警報」標籤。
- 膠囊字數夾 26 字（照 SubExportImage.clip，private，要複製一份）；不用 maxHeight .infinity、不用無限 Spacer。
- #if DEBUG 斷言：.row 數＝「約 N 張」用的列數。

## 5. 文字（照部屬匯出的格式；日期一律 SubExportComposer.md／ymd／hm(cal: .gregorian)）
```
⚙️ {機台名}｜機台詳情
🗓 期間：全部（還沒做完、還沒到的不管期間都列）｜只看這台
━━━━━━━━━━━━━━
🚫 已停用 2026/11/3
系統：{系統}｜部門：{部門}｜負責人：{名字或「未指派」}
全部紀錄：PM 12・距上次 PM 18 天・警報 5・30 天警報 1

💬 備註
{備註全文}

⏱ 機台時間軸（23）
🚨 12/5 14:20｜警報｜{內容}｜PM 後 18 天
　處理：已完成回報｜{處理人}｜完成 12/6 09:10
　處理措施：…
　回復結果：…
🔧 11/17 08:00｜PM 停機｜{內容}
🔧 11/17 16:30｜PM 完成復機｜{內容}
🔧 2025/9/2｜PM 保養｜{內容}
📋 12/8 17:00｜任務｜{主題}｜{負責人}｜上游・{機台}
　內容：…
✅ 12/3 10:00｜任務｜{主題}｜{負責人}
📄 12/1 09:00｜報告｜{主題}｜{負責人}
👥 11/28 10:00｜會議｜{主題}｜{負責人}
　⬜️ {議程}
　✅ {議程}

🔗 關聯機台（3）
上游：
• {機台}（系統・部門・PM 3・警報 1）
下游：
• {機台}（已停用・…）

📋 關聯任務（未完成 2／全部 5）
⬜️ {標題}｜{負責人}｜截止 12/10
✅ {標題}｜{負責人}｜完成 12/3

（這段期間沒有：報告）
━━━━━━━━━━━━━━
美好人生・2026/12/7 10:20 匯出
```
- 🔧＝所有 PM；✅ 只給做完的；系統、部門空的就不寫那一段；勾了但沒有東西的區塊收成最後一行「（這段期間沒有：…）」；頁尾用 footer(now:)。
- 分享走 ShareSheet（系統面板裡就有「拷貝」）。

## 6. 分享前提醒（每次都問；提醒和內容是按〔匯出〕那一刻抓的同一份）
- 一律先組出文字（圖片匯出也組），用這份文字掃名字；圖上不放文字沒有的欄位。
- known 名單自己重建：部屬＋組織人員＋名片，去空白、至少 2 個字、去重（照 SubordinateExport.swift:700-708）。otherNames＋namesPhrase。
- 標題「要分享這台機台的紀錄嗎？」
- 訊息：「這份（文字）／這張圖／這幾張圖會寫出{A、B、C 等 N 位同仁}的名字，和這台機台的 PM、警報、處理回報、任務。[含：任務、報告、會議的備註。][也含上下游機台的任務、報告、會議。]傳出去就收不回來了，請確認收的人適合看到。」
- 沒有任何名字時拿掉名字那句：「這份會寫出這台機台的紀錄（PM、警報…）。傳出去就收不回來了，請確認收的人適合看到。」
- 名字改成○○、但內容裡還掃得到名字：加一句「內容、備註裡還有 A、B 的名字，不會換掉。」
- 〔取消〕〔分享〕；按〔分享〕後下一個 runloop 才出圖／開分享面板。提醒 alert 和失敗 alert 掛在不同層（照 SubordinateExportSheet.swift:121-166）。

## 7. 程式怎麼做（不能在這裡編譯：盡量少動舊程式、只用 internal 的東西）
- **畫面程式一行都不改**（只加東西）：
  - SubordinateEquipmentView.swift 同一個檔案裡加 `extension EquipmentDetailCard { func exportLines(_ eq: ManagedEquipment) -> [EqXLine] }`：
    同檔 extension 可以叫 private 的 entries(_:)，把 CardEntry 轉成新的 internal struct EqXLine（只放原始值：id、kind、date、text、daysSincePM、phase、
    ownerId、isDone、sourceName、sourceDirection、itemId），**不放任何已經排好的日期字串**（卡片的 DateFormatter 沒固定西曆，民國曆會印 115 年）。
  - 工具列改成 §1 的「…」選單＋〔編輯〕；加一個 `.sheet(item: $exportRequest)`（SubExportRequest，internal）開 EquipmentExportSheet，
    傳 `makeLines: { exportLines($0) }`（照 TeamExportSheet 拿頁面 closure 的做法）。
- 新檔 LifeGood/Views/Life/EquipmentExport.swift（只進 LifeGood target）：
  - EquipmentExportSnapshot：按〔匯出〕或選項改變時在 main actor 抓一次（不要每次 body 都算）；套好期間、範圍、名字、§3 規則、去重。
    任務／報告／會議的明細用 itemId 回查原始物件自己組（日期用西曆 helper）。
  - 從畫面複製的小段（加註「畫面在 SubordinateEquipmentView.swift:…，改一邊要改另一邊」）：警報→處理任務查找（2212-2219）、
    關聯機台 metaLine（2456-2468）、關聯任務清單／標題／meta（2629-2646、2826-2848，拿掉逾期、待回報、缺失）、kpiRow 計算（1669-1676）、「PM 後 N 天」（1727-1730，跟畫面一樣用精確時間差）。
  - EquipmentExportComposer：純函式：text、warning、names、檔名 base。
  - EquipmentExportImage：靜態 SwiftUI 列＋board＋header，組 [PagedExportItem] 給 SubExportImage.renderPaged。
  - EquipmentExportSheet：**明確寫 internal init**（有 @State private 時合成的 memberwise init 是 private，別的檔案叫不到）：
    `init(equipmentId: UUID, initialFormat: SubExportFormat, startOnlyThis: Bool, makeLines: @escaping @MainActor (ManagedEquipment) -> [EqXLine])`，`_format = State(initialValue: initialFormat)`。
  - XSheet* 都是 private：複製成這個檔案的 private 型別、換前綴（EqXBottomBar、EqXBusyOverlay、EqXPeriodChips、EqXFoot、EqXNote、EqXNeverCard），不要同名。
  - 寫法：body 拆成小的 computed var；字串在 ViewBuilder 外面組；modifier 分層；不用第三人稱代名詞（用名字或「這位同仁」）。
- project.pbxproj：只加四行（PBXBuildFile、PBXFileReference path = EquipmentExport.swift、Life 群組 A01D000001000008 的一行 child、LifeGood target Sources 一行），
  ID 先 grep 確定沒被用過（A01A000001001613 已經用了）；版本號全部改 1409／25.656。
- 發版檢查：`python3 tools/release-checks/check_release.py bd2c1c4 --pbx-files --allow LifeGood/Views/Life/SubordinateEquipmentView.swift LifeGood/Views/Life/EquipmentExport.swift`（要 ALL PASS）。
  不要動 SubordinateExport*.swift（要用的 private 東西就複製）。
- Changelog 25.656：【新增】機台詳情匯出圖片、文字；【調整】〔複製〕收進「…」；【說明】不會匯出的東西；【待確認】測試步驟；【之後】手機小鎮入口改成 25.657。
  不寫 Changelog 禁用字（分類「其餘」那兩個字、第三人稱代名詞、親屬稱謂、範例假名、遊戲不用的字；寫「圖片出不來」，不寫「出圖失敗」）。

## 8. 要測的（給使用者）
1. 右上「…」→〔匯出圖片…〕：挑一台紀錄很多、有上下游的機台；看分頁、標頭、頁尾、顏色（手機開深色模式也一樣是淺色）。
2. 〔全部｜只看這台〕、期間切換：「約 N 張」跟著變；匯出的內容跟著變；畫面上機台詳情的〔全部｜只看這台〕不會被改到。
3. 名字改成○○：負責人、處理人變○○；內容裡自己打的名字還在，分享前提醒有點名。
4. 一筆「應做未作為（缺失）」的任務掛在這台（和上下游的機台）：圖、文字都不會出現，數字也不算。
5. 名稱像「一對一」的會議掛在這台：不會出現。
6. 有警報＋處理任務：處理回報在警報下面，自動任務不會再重複一列。
7. 手機設成民國曆：圖、文字、檔名的年份都是 2026。
8. 〔匯出文字…〕貼到 LINE 看格式；很長時有提醒。
9. 已停用的機台、沒有負責人、沒有任何紀錄的機台各匯一次；一筆都沒有時〔匯出〕不能按。
10. iPhone SE／mini（iOS 18、iOS 26，含放大顯示）：右上不擠、標題不被截斷；〔複製這台設備…〕在「…」裡照樣能用。
11. iPad 分割畫面：圖一樣 430 寬。
