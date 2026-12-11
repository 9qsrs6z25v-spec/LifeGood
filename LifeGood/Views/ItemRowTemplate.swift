import SwiftUI

// MARK: - 通用項目列模板（v25.354）
//
// 從兼任職務「重大決議」列收斂而成的列式項目模板，三個組成部分：
//   1. 膠囊橫向捲軸（ItemChipBar）：標籤多到擠爆標題時自己左右捲，不壓縮標題
//   2. 標題與預覽（標題一行、放不下跑馬燈〔v25.520〕；預覽限行數）
//   3. 摺疊子項目（ItemDisclosure）：預設收合成一顆計數膠囊，
//      展開列出子項目標題，再點一次在原地展開看內文
//
// 各區域需要的額外元素用「插槽」補：
//   • leading   ：勾選框、日期塊、名次徽章……（ItemCheckbox / ItemDateBadge 可直接用）
//   • accessory ：右側的分數、金額、選單按鈕
//   • progress  ：標題下方的進度條（ItemProgress）
//   • extra     ：其他自訂內容（地圖、迷你圖表……）
//
// ── 為什麼用 AnyView 當插槽 ──
// 本專案有過 SwiftUI 型別深度爆棧的事故（見 SideRoleView.sectionBox 的註解），
// 巢狀泛型插槽會讓每一層呼叫端的型別再長一截。這裡刻意只留兩個泛型
// （Leading / Accessory）並提供 EmptyView 版的便利初始化，其餘插槽走 AnyView：
// 列式項目數量有限，抹型別的成本遠低於編譯期爆掉的風險。
//
// ── 用法 ──
//   ItemRow(
//       chips: [ItemChip(text: "#003", color: .purple), ItemChip(text: "9/11", color: .indigo)],
//       title: "廢水系統改善決議",
//       preview: "本次確認改善方案與預算……",
//       disclosures: refs.map { ItemDisclosure(id: $0.id.uuidString, title: $0.title, body: $0.content) },
//       onTap: { open(item) }
//   )
// 需要勾選框與進度條時：
//   ItemRow(leading: { ItemCheckbox(isOn: task.isDone) { toggle() } },
//           chips: chips, title: task.title,
//           progress: ItemProgress(value: 0.4, color: .orange, label: "4 / 10"),
//           accessory: { Text("120").font(.headline) })

// MARK: - 資料型別

/// 膠囊。可點（篩選）時給 onTap；active 代表目前正被用來篩選，會加深並帶 ✕
struct ItemChip: Identifiable {
    let id: String
    var text: String
    var color: Color
    /// 膠囊前面的小字（例：「發起」）
    var leadingLabel: String?
    var icon: String?
    var isActive: Bool
    var onTap: (() -> Void)?

    init(id: String? = nil, text: String, color: Color = .secondary,
         leadingLabel: String? = nil, icon: String? = nil,
         isActive: Bool = false, onTap: (() -> Void)? = nil) {
        self.id = id ?? "\(leadingLabel ?? "")-\(text)"
        self.text = text
        self.color = color
        self.leadingLabel = leadingLabel
        self.icon = icon
        self.isActive = isActive
        self.onTap = onTap
    }
}

/// 摺疊子項目。body 是展開後看到的內文；action 是展開後右下的跳轉動作
struct ItemDisclosure: Identifiable {
    let id: String
    var badge: String?
    /// [v25.675] 標題前那顆小膠囊的顏色（nil＝跟摺疊區同色；例：逾期的那一筆寫紅色〔逾期〕）
    var badgeColor: Color?
    var title: String
    var meta: String?
    var body: String
    var actionLabel: String?
    var action: (() -> Void)?
    /// [v25.671] 子項目前面的勾選圈（onCheck 是 nil 就不畫）：我的行事曆收起來的任務、會議條目照樣能直接打勾
    var isChecked: Bool
    var onCheck: (() -> Void)?
    /// [v25.671] 展開後第二顆動作（例：會議條目的〔改開會時間〕）
    var secondaryActionLabel: String?
    var secondaryAction: (() -> Void)?

    init(id: String, badge: String? = nil, badgeColor: Color? = nil, title: String, meta: String? = nil,
         body: String, actionLabel: String? = nil, action: (() -> Void)? = nil,
         isChecked: Bool = false, onCheck: (() -> Void)? = nil,
         secondaryActionLabel: String? = nil, secondaryAction: (() -> Void)? = nil) {
        self.id = id; self.badge = badge; self.badgeColor = badgeColor; self.title = title
        self.meta = meta; self.body = body
        self.actionLabel = actionLabel; self.action = action
        self.isChecked = isChecked; self.onCheck = onCheck
        self.secondaryActionLabel = secondaryActionLabel; self.secondaryAction = secondaryAction
    }
}

/// 標題下方的進度條
struct ItemProgress {
    var value: Double          // 0...1
    var color: Color
    var label: String?

    init(value: Double, color: Color = .green, label: String? = nil) {
        self.value = min(max(value, 0), 1); self.color = color; self.label = label
    }
}

// MARK: - 主體

struct ItemRow<Leading: View, Accessory: View>: View {

    // 內容
    var chips: [ItemChip] = []
    var title: String
    var titleIsMuted: Bool = false
    var titleStrikethrough: Bool = false
    /// 點標題的動作（例：以這個人篩選）。有值時標題右邊會留一個可點的熱區
    var titleTap: (() -> Void)?
    /// 標題目前正被拿來篩選：加底色並附 ✕
    var titleIsFiltering: Bool = false
    var preview: String?
    var previewLineLimit: Int = 3
    var progress: ItemProgress?
    var disclosures: [ItemDisclosure] = []
    /// 摺疊區的標題，例：「參照前案」「子任務」
    var disclosureLabel: String = "子項目"
    var disclosureColor: Color = .indigo
    var extra: AnyView?
    /// [v25.360] 由外部強制展開子項目清單（搜尋跳轉時用）。
    /// 列自己的展開狀態仍然有效，兩者取聯集。
    var forceOpen: Bool = false
    /// [v25.360] 要標亮並自動展開內文的子項目 id（搜尋命中的那一筆）
    var highlightId: String?
    var onTap: (() -> Void)?

    // MARK: 版面（v25.502）

    /// 標題橫向貫穿。
    ///
    /// 預設 false，所有既有畫面維持原樣。
    ///
    /// 為什麼要有這個模式：行程時間軸那一列，左邊是時間欄（52pt）加打卡圈
    /// 加編號圈，右邊是拖曳把手與「…」，中間留給標題的只剩 207pt——
    /// 不到畫面寬度的一半。「福岡 Anpanman Kodomo Museum in Mall」因此折成
    /// 三行。一站的名字是這一列的主角，主角分到的寬度比配角少，
    /// 怎麼排都不會好看。
    ///
    /// 開啟後：指示器、標題、右側動作自成**一列**，標題吃掉整條剩餘寬度；
    /// 其餘內容（膠囊、地址、附註）排在底下，縮排 bodyInset 對齊標題的起點。
    /// 順便把膠囊從標題**上面**移到**下面**——名字該先被讀到。
    var spansTitle: Bool = false

    /// [v25.503] spansTitle 模式下，標題左邊那一個小東西（例：編號圈）。
    ///
    /// 做成 AnyView 而不是第三個泛型插槽：Swift 的泛型參數沒有預設值，
    /// 多開一個就要替所有便利初始化補 `where TitleLeading == EmptyView`，
    /// 為了一顆編號圈不值得。這個檔案的 extra 本來就是這樣處理的。
    var titleLeading: AnyView?

    /// spansTitle 模式下，`leading` 不在標題那一列，而在標題**底下**那一列的
    /// 最左邊（行程時間軸放的是時間欄）。這個值不再需要，留著只是不想動
    /// 既有呼叫端的參數順序。
    var bodyInset: CGFloat = 0

    /// 列底下的淡色分隔線。
    ///
    /// 時間軸上一站接一站，中間只有一條很淡的交通資訊，區塊與區塊之間
    /// 沒有邊界——眼睛要自己判斷哪幾行屬於同一站。一條髮絲線就夠了。
    var showsSeparator: Bool = false
    /// 分隔線從列的左緣往右縮多少。
    /// 14＝切齊內容（iOS 原生清單的樣子）；0＝整條貫穿。
    var separatorInset: CGFloat = 14

    /// [v25.509] 列的底圖（畫在不透明底色之上、內容之下）。
    ///
    /// 為什麼非得開這個參數不可：ItemRow **自己就鋪了一層不透明的
    /// `Color(.systemBackground)`**。呼叫端在外面掛 `.background { … }`
    /// 是沒有用的——那一層被壓在這張白紙底下，一個像素都看不到。
    /// v25.507／25.508 的藝術層就是這樣整整兩版都沒畫出來，
    /// 而我每一版都說「推上去了」。
    var backdrop: AnyView?

    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var accessory: () -> Accessory

    /// 哪些子項目展開了內文（列自己管，呼叫端不用傳狀態進來）
    @State private var openBodies: Set<String> = []
    @State private var listOpen = false
    /// [v25.520] 出圖模式（見檔尾「出圖模式」）：標題改回完整折行，不用跑馬燈
    @Environment(\.itemRowChipsWrap) private var exportLayout

    /// 明確寫出初始化，不靠合成的 memberwise init——
    /// 上面有 private 的 @State，合成版會跟著變成 private，跨檔案叫不到。
    init(chips: [ItemChip] = [], title: String, titleIsMuted: Bool = false,
         titleStrikethrough: Bool = false, titleTap: (() -> Void)? = nil,
         titleIsFiltering: Bool = false,
         preview: String? = nil, previewLineLimit: Int = 3,
         progress: ItemProgress? = nil, disclosures: [ItemDisclosure] = [],
         disclosureLabel: String = "子項目", disclosureColor: Color = .indigo,
         extra: AnyView? = nil, forceOpen: Bool = false, highlightId: String? = nil,
         onTap: (() -> Void)? = nil,
         spansTitle: Bool = false, titleLeading: AnyView? = nil,
         bodyInset: CGFloat = 0,
         showsSeparator: Bool = false, separatorInset: CGFloat = 14,
         backdrop: AnyView? = nil,
         @ViewBuilder leading: @escaping () -> Leading,
         @ViewBuilder accessory: @escaping () -> Accessory) {
        self.chips = chips
        self.title = title
        self.titleIsMuted = titleIsMuted
        self.titleStrikethrough = titleStrikethrough
        self.titleTap = titleTap
        self.titleIsFiltering = titleIsFiltering
        self.preview = preview
        self.previewLineLimit = previewLineLimit
        self.progress = progress
        self.disclosures = disclosures
        self.disclosureLabel = disclosureLabel
        self.disclosureColor = disclosureColor
        self.extra = extra
        self.forceOpen = forceOpen
        self.highlightId = highlightId
        self.onTap = onTap
        self.spansTitle = spansTitle
        self.titleLeading = titleLeading
        self.bodyInset = bodyInset
        self.showsSeparator = showsSeparator
        self.separatorInset = separatorInset
        self.backdrop = backdrop
        self.leading = leading
        self.accessory = accessory
    }

    var body: some View {
        VStack(spacing: 0) {
            if spansTitle { spanningLayout } else { inlineLayout }
            if showsSeparator {
                Rectangle()
                    .fill(Color(.separator).opacity(0.55))
                    .frame(height: 0.5)
                    .padding(.leading, separatorInset)
            }
        }
        .background {
            // 底色仍然不透明（清單要靠它蓋住捲動時後面的東西），
            // 底圖疊在它上面、內容下面。
            ZStack {
                Color(.systemBackground)
                if let backdrop { backdrop }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onTap?() }
    }

    /// 原本的樣子：左指示器、中間一疊內容、右動作。
    private var inlineLayout: some View {
        HStack(alignment: .top, spacing: 10) {
            leading()
            VStack(alignment: .leading, spacing: 5) {
                if !chips.isEmpty { ItemChipBar(chips: chips) }
                titleView
                if let p = progress { progressBar(p) }
                if let preview, !preview.isEmpty {
                    Text(preview)
                        .font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(previewLineLimit)
                }
                if let extra { extra }
                if !disclosures.isEmpty { disclosureSection }
            }
            Spacer(minLength: 0)
            accessory()
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    /// 標題以外的內容。兩種版面共用，差別只在它被放在哪裡。
    private var contentStack: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let p = progress { progressBar(p) }
            if let preview, !preview.isEmpty {
                Text(preview)
                    .font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(previewLineLimit)
            }
            if !chips.isEmpty { ItemChipBar(chips: chips) }
            if let extra { extra }
            if !disclosures.isEmpty { disclosureSection }
        }
    }

    /// [v25.503] 標題貫穿：名字從最左邊一路排到最右邊。
    ///
    /// v25.502 的版本只讓標題跨過指示器，時間欄還擋在它左邊，所以寬度只從
    /// 189 加到 226pt——長站名照樣折三行。使用者說的是「標題在最上面就可以
    /// **貫穿全部**」，意思是連時間欄一起跨過去。
    ///
    /// 現在的結構：
    ///
    ///   ────────────────────────────────────────────  ← 區塊下緣的全寬細線
    ///   ㉘  THE ROYAL PARL CANVAS FUKUOKA NAKASU  ≡ ⋯  ← 標題列
    ///   00:04 │ 〒810-0801 福岡縣福岡市博多區中洲 56-20
    ///   10:38 │ 實際停留 10 小時 34 分
    ///   實際  │ ☀24°/17°  ☎092 291 1188
    ///
    /// 標題因此有 307pt——「THE ROYAL PARL CANVAS FUKUOKA NAKASU」剛好一行。
    private var spanningLayout: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                if let titleLeading { titleLeading }
                // 不用 Spacer 把右邊的動作推過去，改讓標題自己吃掉剩餘寬度。
                //
                // HStack 的 spacing 是**每一對相鄰元素之間**都算一次，所以
                // 夾一個 Spacer(minLength: 0) 進來不是「零寬度」——它是
                // 8pt ＋ 0 ＋ 8pt，白白從標題身上拿走 16pt。
                titleView
                    .frame(maxWidth: .infinity, alignment: .leading)
                accessory()
            }
            // 底下才是「左欄 ＋ 內容」兩欄。左欄放的是時間（行程時間軸），
            // 它在標題底下，不再跟標題搶寬度。
            HStack(alignment: .top, spacing: 10) {
                leading()
                contentStack
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }

    // MARK: 標題

    /// [v25.520] 標題一行，放不下就跑馬燈（使用者：「標題如果過長就變成跑馬燈」）。
    ///
    /// 原本是 `fixedSize(horizontal: false, vertical: true)` 完整折行（v25.345 起，
    /// 為了不要截成「…」）。跑馬燈一樣看得到全名，而且每一列高度一致。
    /// MarqueeText 的版面跟 `Text.lineLimit(1)` 一樣（貼著字、擠不下被壓縮），
    /// 所以 inline／spansTitle 兩種版面、titleTap 的 ✕ 位置都不用動。
    /// 刪除線、淡色都用 View 版本的修飾子從外面掛，跑馬燈裡的字吃得到。
    @ViewBuilder
    private var titleView: some View {
        if let titleTap {
            Button(action: titleTap) {
                HStack(spacing: 4) {
                    titleLabel
                    if titleIsFiltering {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12)).foregroundStyle(.indigo)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            titleLabel
        }
    }

    /// 標題字本身。出圖模式（ImageRenderer 靜態圖）維持原本的完整折行：
    /// 靜態圖只畫一格、跑馬燈捲不動，會變成一行「…」，分享出去的圖就少字了
    /// （部屬卡片 exportJPG、部屬總覽 exportImage／分頁匯出都會畫 ItemRow）。
    /// 兩支型別不同，所以不能先 let 一個共用的再分支。
    @ViewBuilder
    private var titleLabel: some View {
        if exportLayout {
            Text(title.isEmpty ? "（未填標題）" : title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(titleIsMuted ? Color.secondary : Color.primary)
                .strikethrough(titleStrikethrough, color: .secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            MarqueeText(title.isEmpty ? "（未填標題）" : title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(titleIsMuted ? Color.secondary : Color.primary)
                .strikethrough(titleStrikethrough, color: .secondary)
        }
    }

    // MARK: 進度條

    private func progressBar(_ p: ItemProgress) -> some View {
        HStack(spacing: 7) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(.tertiarySystemFill))
                    Capsule()
                        .fill(LinearGradient(colors: [p.color, p.color.opacity(0.65)],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(0, geo.size.width * p.value))
                }
            }
            .frame(height: 5)
            if let label = p.label {
                Text(label)
                    .font(.system(size: 10, weight: .bold).monospacedDigit())
                    .foregroundStyle(p.color)
            }
        }
    }

    // MARK: 摺疊子項目

    private var disclosureSection: some View {
        // 自己展開的，或外部（搜尋跳轉）要求展開的
        let isOpen = listOpen || forceOpen
        return VStack(alignment: .leading, spacing: 5) {
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { listOpen.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "list.bullet.indent")
                        .font(.system(size: 9, weight: .bold))
                    Text("\(disclosureLabel) \(disclosures.count) 項")
                        .font(.system(size: 10, weight: .bold))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                }
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background(disclosureColor.opacity(0.12), in: Capsule())
                .overlay(Capsule().stroke(disclosureColor.opacity(0.22), lineWidth: 0.6))
                .foregroundStyle(disclosureColor)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            if isOpen {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(disclosures) { d in disclosureLine(d) }
                }
                .padding(.leading, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    @ViewBuilder
    private func disclosureLine(_ d: ItemDisclosure) -> some View {
        let isHit = d.id == highlightId
        let open = openBodies.contains(d.id) || isHit
        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: 6) {
            // [v25.671] 勾選圈放在標題那顆按鈕外面（放進去的話點圈會先被「展開內文」吃掉）
            if let onCheck = d.onCheck {
                Button(action: onCheck) {
                    Image(systemName: d.isChecked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15))
                        .foregroundStyle(d.isChecked ? Color.green : disclosureColor)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    if open { openBodies.remove(d.id) } else { openBodies.insert(d.id) }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: open ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(disclosureColor.opacity(0.7))
                        .frame(width: 10)
                    if let badge = d.badge, !badge.isEmpty {
                        Text(badge)
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background((d.badgeColor ?? disclosureColor).opacity(0.12), in: Capsule())
                            .foregroundStyle(d.badgeColor ?? disclosureColor)
                    }
                    // [v25.520] 子項目標題（例：參照前案的決議名）一行、放不下跑馬燈。
                    // 原本收合時截成「…」、展開時折三行；現在兩種狀態都是同一行，
                    // 展開時列高也不會因為標題突然變高而跳一下。
                    // 出圖模式照舊（收合一行、展開最多三行）：靜態圖裡跑馬燈捲不動。
                    if exportLayout {
                        Text(d.title.isEmpty ? "（未填標題）" : d.title)
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(open ? 3 : 1)
                            .multilineTextAlignment(.leading)
                    } else {
                        MarqueeText(d.title.isEmpty ? "（未填標題）" : d.title)
                            .font(.system(size: 11, weight: .semibold))
                    }
                    if let meta = d.meta, !meta.isEmpty {
                        // [v25.671] 一行；先給右邊小字它要的寬度，標題放不下就跑馬燈
                        Text(meta).font(.system(size: 9)).foregroundStyle(.secondary)
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                    Spacer(minLength: 4)
                }
                .padding(.horizontal, isHit ? 5 : 0)
                .padding(.vertical, isHit ? 3 : 0)
                .background(isHit ? disclosureColor.opacity(0.14) : .clear,
                            in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }

            if open {
                Text(d.body.isEmpty ? "（未填內容）" : d.body)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.tertiarySystemFill))
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                // [v25.671] 沒有動作就不放這一列（空的 HStack 也會多佔一點高度）
                if (d.actionLabel != nil && d.action != nil)
                    || (d.secondaryActionLabel != nil && d.secondaryAction != nil) {
                    HStack(spacing: 14) {
                        if let label = d.actionLabel, let action = d.action {
                            Button(action: action) {
                                HStack(spacing: 4) {
                                    Text(label).font(.system(size: 10, weight: .bold))
                                    Image(systemName: "arrow.up.forward.app").font(.system(size: 10, weight: .bold))
                                }
                                .foregroundStyle(disclosureColor)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        // [v25.671] 第二顆動作（例：〔改開會時間〕）
                        if let label = d.secondaryActionLabel, let action = d.secondaryAction {
                            Button(action: action) {
                                HStack(spacing: 4) {
                                    Text(label).font(.system(size: 10, weight: .bold))
                                    Image(systemName: "calendar").font(.system(size: 10, weight: .bold))
                                }
                                .foregroundStyle(disclosureColor)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(.leading, 2)
    }
}

// MARK: - 便利初始化（沒有 leading／accessory 時不用寫空的 closure）

extension ItemRow where Leading == EmptyView, Accessory == EmptyView {
    init(chips: [ItemChip] = [], title: String, titleIsMuted: Bool = false,
         titleStrikethrough: Bool = false, titleTap: (() -> Void)? = nil,
         titleIsFiltering: Bool = false,
         preview: String? = nil, previewLineLimit: Int = 3,
         progress: ItemProgress? = nil, disclosures: [ItemDisclosure] = [],
         disclosureLabel: String = "子項目", disclosureColor: Color = .indigo,
         extra: AnyView? = nil, forceOpen: Bool = false, highlightId: String? = nil,
         onTap: (() -> Void)? = nil) {
        self.init(chips: chips, title: title, titleIsMuted: titleIsMuted,
                  titleStrikethrough: titleStrikethrough, titleTap: titleTap,
                  titleIsFiltering: titleIsFiltering, preview: preview,
                  previewLineLimit: previewLineLimit, progress: progress,
                  disclosures: disclosures, disclosureLabel: disclosureLabel,
                  disclosureColor: disclosureColor, extra: extra,
                  forceOpen: forceOpen, highlightId: highlightId, onTap: onTap,
                  leading: { EmptyView() }, accessory: { EmptyView() })
    }
}

extension ItemRow where Leading == EmptyView {
    init(chips: [ItemChip] = [], title: String, titleIsMuted: Bool = false,
         titleStrikethrough: Bool = false, titleTap: (() -> Void)? = nil,
         titleIsFiltering: Bool = false,
         preview: String? = nil, previewLineLimit: Int = 3,
         progress: ItemProgress? = nil, disclosures: [ItemDisclosure] = [],
         disclosureLabel: String = "子項目", disclosureColor: Color = .indigo,
         extra: AnyView? = nil, forceOpen: Bool = false, highlightId: String? = nil,
         onTap: (() -> Void)? = nil,
         @ViewBuilder accessory: @escaping () -> Accessory) {
        self.init(chips: chips, title: title, titleIsMuted: titleIsMuted,
                  titleStrikethrough: titleStrikethrough, titleTap: titleTap,
                  titleIsFiltering: titleIsFiltering, preview: preview,
                  previewLineLimit: previewLineLimit, progress: progress,
                  disclosures: disclosures, disclosureLabel: disclosureLabel,
                  disclosureColor: disclosureColor, extra: extra,
                  forceOpen: forceOpen, highlightId: highlightId, onTap: onTap,
                  leading: { EmptyView() }, accessory: accessory)
    }
}

extension ItemRow where Accessory == EmptyView {
    init(chips: [ItemChip] = [], title: String, titleIsMuted: Bool = false,
         titleStrikethrough: Bool = false, titleTap: (() -> Void)? = nil,
         titleIsFiltering: Bool = false,
         preview: String? = nil, previewLineLimit: Int = 3,
         progress: ItemProgress? = nil, disclosures: [ItemDisclosure] = [],
         disclosureLabel: String = "子項目", disclosureColor: Color = .indigo,
         extra: AnyView? = nil, forceOpen: Bool = false, highlightId: String? = nil,
         onTap: (() -> Void)? = nil,
         @ViewBuilder leading: @escaping () -> Leading) {
        self.init(chips: chips, title: title, titleIsMuted: titleIsMuted,
                  titleStrikethrough: titleStrikethrough, titleTap: titleTap,
                  titleIsFiltering: titleIsFiltering, preview: preview,
                  previewLineLimit: previewLineLimit, progress: progress,
                  disclosures: disclosures, disclosureLabel: disclosureLabel,
                  disclosureColor: disclosureColor, extra: extra,
                  forceOpen: forceOpen, highlightId: highlightId, onTap: onTap,
                  leading: leading, accessory: { EmptyView() })
    }
}

// MARK: - 出圖模式

private struct ItemRowChipsWrapKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// [v25.371] 把膠囊列從「橫向捲動」改成「自動換行」。
    /// ImageRenderer 出的是靜態圖，捲不動＝捲出畫面的膠囊等於整個消失
    /// （出圖的版面有固定寬度，ScrollView 只會把超出的部分裁掉）。
    /// 匯出前在最外層掛 `.environment(\.itemRowChipsWrap, true)`，
    /// 底下所有 ItemRow 自動改用換行排版，呼叫端一行都不用改。
    /// [v25.520] 同一個旗標也讓 ItemRow 的標題、子項目標題改回靜態折行（不用跑馬燈），
    /// 部屬卡片英雄卡姓名、執掌分頁的機台名也讀它——等於「這是靜態出圖」。
    var itemRowChipsWrap: Bool {
        get { self[ItemRowChipsWrapKey.self] }
        set { self[ItemRowChipsWrapKey.self] = newValue }
    }
}

// MARK: - 膠囊橫向捲軸

/// 標籤列。多到放不下時自己左右捲，不會把標題擠掉。
/// 出圖模式（itemRowChipsWrap）下改成換行，避免捲出畫面的膠囊在圖片裡不見。
struct ItemChipBar: View {
    let chips: [ItemChip]
    @Environment(\.itemRowChipsWrap) private var wrapChips

    var body: some View {
        if wrapChips {
            ChipFlowLayout(spacing: 6) {
                ForEach(chips) { chip in chipEntry(chip) }
            }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(chips) { chip in chipEntry(chip) }
                }
                // 膠囊本身可能有點按行為；留一點垂直空間避免描邊被裁掉
                .padding(.vertical, 1)
            }
            .scrollEdgeFade()
        }
    }

    @ViewBuilder
    private func chipEntry(_ chip: ItemChip) -> some View {
        if let label = chip.leadingLabel, !label.isEmpty {
            HStack(spacing: 3) {
                Text(label).font(.caption2).foregroundStyle(.secondary)
                chipBody(chip)
            }
        } else {
            chipBody(chip)
        }
    }

    @ViewBuilder
    private func chipBody(_ chip: ItemChip) -> some View {
        if let onTap = chip.onTap {
            Button(action: onTap) { chipLabel(chip) }
                .buttonStyle(.borderless)
        } else {
            chipLabel(chip)
        }
    }

    private func chipLabel(_ chip: ItemChip) -> some View {
        HStack(spacing: 3) {
            if let icon = chip.icon {
                Image(systemName: icon).font(.system(size: 8, weight: .bold))
            }
            Text(chip.text)
            if chip.isActive {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
            }
        }
        .font(.system(size: 10, weight: .bold))
        .foregroundStyle(chip.color)
        .lineLimit(1)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(chip.color.opacity(chip.isActive ? 0.25 : 0.14))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(chip.color.opacity(chip.isActive ? 0.5 : 0.25), lineWidth: 0.6))
    }
}

// MARK: - 常用的 leading 元件

/// 勾選框。放在 ItemRow 的 leading 插槽
struct ItemCheckbox: View {
    let isOn: Bool
    var color: Color = .green
    /// [v25.371] 未勾選時的圈圈顏色。預設淡灰；有些區域（部屬任務）習慣用章節色，
    /// 沒有這個參數就只能在呼叫端自己重刻一顆按鈕。
    var offColor: Color = Color.secondary.opacity(0.45)
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 19))
                .foregroundStyle(isOn ? color : offColor)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 1)
    }
}

/// 36pt 漸層圖示圓。部屬總覽那套列左側的標準樣式：
/// 給 action 就是可點的（勾選／切換狀態），不給就是純圖示。
struct ItemIconDisc: View {
    let icon: String
    var color: Color = .secondary
    var size: CGFloat = 36
    var iconSize: CGFloat = 15
    var action: (() -> Void)?

    var body: some View {
        if let action {
            Button(action: action) { disc }
                .buttonStyle(.plain)
        } else {
            disc
        }
    }

    private var disc: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [color.opacity(0.22), color.opacity(0.08)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: size, height: size)
                .shadow(color: color.opacity(0.18), radius: 5, x: 0, y: 2)
            Circle()
                .stroke(color.opacity(0.22), lineWidth: 1)
                .frame(width: size, height: size)
            Image(systemName: icon)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(color)
        }
        .contentShape(Circle())
    }
}

/// 日期塊（大字日、小字月）。放在 ItemRow 的 leading 插槽
struct ItemDateBadge: View {
    let date: Date
    var color: Color = .secondary

    private static let dayFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "d"; return f
    }()
    private static let monthFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "M月"; return f
    }()

    var body: some View {
        VStack(spacing: 1) {
            Text(Self.dayFmt.string(from: date))
                .font(.system(size: 15, weight: .black, design: .rounded))
                .foregroundStyle(color)
            Text(Self.monthFmt.string(from: date))
                .font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
        }
        .frame(width: 34)
    }
}

// MARK: - 橫向捲軸的隱沒感（v25.415 / 抽成共用 v25.416）

/// 橫向捲軸兩側的淡出遮罩。
///
/// 內容超出寬度時，SwiftUI 預設是硬生生切一刀，看起來像版面壞掉；
/// 淡出之後就變成「捲進去了」。**只淡「那一側真的還有東西」的那一邊**——
/// 已經捲到底還淡，反而會看起來像沒對齊。
struct ScrollEdgeFade: ViewModifier {
    /// 淡出的寬度。太窄看不出來、太寬會把整個項目吃掉；18pt 大約是一個字的寬度。
    var width: CGFloat = 18

    @State private var edges = Edges()

    struct Edges: Equatable {
        var leading = false
        var trailing = false
    }

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Edges.self) { geo in
                Edges(
                    leading: geo.contentOffset.x > 1,
                    trailing: geo.contentOffset.x + geo.containerSize.width
                        < geo.contentSize.width - 1)
            } action: { _, new in
                // 捲動過程中值不變就不要一直觸發動畫
                guard new != edges else { return }
                withAnimation(.easeOut(duration: 0.18)) { edges = new }
            }
            .mask(mask)
    }

    /// 用三段固定寬度拼出來而不是 GeometryReader 讀寬度算比例：
    /// 這個修飾器會用在長清單的每一列上，每列塞一個 GeometryReader 不划算；
    /// 而且容器有多寬跟「隱沒感該有多長」本來就沒有關係。
    private var mask: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: edges.leading ? width : 0)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: edges.trailing ? width : 0)
        }
    }
}

extension View {
    /// 橫向捲軸兩側淡出，讓超出畫面的內容看起來是捲進去而不是被切掉。
    /// 只能用在 ScrollView 上（靠捲動幾何判斷哪一側還有內容）。
    func scrollEdgeFade(width: CGFloat = 18) -> some View {
        modifier(ScrollEdgeFade(width: width))
    }

    /// [v25.481] 把直向捲動內容的寬度釘死成容器寬度：這一頁只能上下捲。
    ///
    /// 為什麼需要：直向 ScrollView 問內容「你理想多寬」的時候，**橫向捲軸會老實
    /// 回答它整條內容的寬度**——時間軸上的膠囊列、照片條、摘要卡的日期色帶都是
    /// 橫向捲軸，七天的日期膠囊排開就是五、六百點。那個數字會變成外層捲動區域
    /// 的內容寬度，於是整頁多出一兩百點的空白、可以左右拖，但實際排版仍然是
    /// 螢幕寬（卡片量起來一樣是 螢幕寬 − 32），拖出去的地方什麼都沒有。
    ///
    /// v25.474 修掉了同一個毛病的另一個來源（換行膠囊容器被問到理想寬度時回報
    /// 「全部排成一列」的總寬）。那次是治標的一個洞；橫向捲軸是天生如此，
    /// 沒辦法一個一個改，所以改成在容器這一端把寬度釘死。
    ///
    /// 釘死之後萬一真的有東西比螢幕寬，它會被切掉而不是變成可以拖——
    /// 這是刻意的：那種情況是版面有問題，應該修版面，不是讓整頁跟著歪。
    func scrollVerticalOnly() -> some View {
        containerRelativeFrame(.horizontal, alignment: .leading)
    }
}

// MARK: - 細進度條（v25.422）

/// 細進度條。版型取自底部導覽上方那條匯出進度條，抽出來讓別的地方也能用。
///
/// 用在「使用者按了之後要等，但畫面上看不出在等什麼」的地方——
/// 最典型的就是從 iCloud 相簿選照片：原圖還在雲端時要先下載，
/// 沒有任何提示的話看起來就像沒選到。
struct ThinProgressBar: View {
    let label: String
    /// 0...1；nil＝不知道總量，畫成來回跑的不確定進度
    var fraction: Double?
    var tint: Color = Color(red: 0.16, green: 0.74, blue: 0.50)
    var icon: String = "arrow.down.circle.fill"

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 5) {
                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: [tint, tint.opacity(0.65)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: icon)
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 14, height: 14)
                Text(label)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                Spacer(minLength: 0)
            }
            if let fraction {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(tint.opacity(0.14))
                            .overlay(Capsule().stroke(tint.opacity(0.22), lineWidth: 0.6))
                        Capsule()
                            .fill(LinearGradient(colors: [tint, tint.opacity(0.7)],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(0, geo.size.width * min(1, max(0, fraction))))
                            .shadow(color: tint.opacity(0.40), radius: 3)
                            .animation(.linear(duration: 0.2), value: fraction)
                    }
                }
                .frame(height: 3)
            } else {
                // 不知道總量時用系統的不確定進度條，不要自己假裝在跑
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(tint)
                    .frame(height: 3)
            }
        }
    }
}

// MARK: - [v25.675] 照「年／月／週」分層收起來（已完成、未完成共用）
//
// 使用者 12/11：「已完成的右上角給我勾選，勾月份、周別，就可以月份展開、再用周別展開，最多到年摺疊（Y2026、M601、W602）。
// 我的行事曆的已完成也是這樣，部屬總覽的已完成及未完成也用相同規格。」
// ・標題列下面靠右〔年〕〔月〕〔週〕勾選：勾哪幾層就照哪幾層一層層收起來（大到小：年 › 月 › 週）；三個地方共用同一個選擇（只存這台）。
//   月、週至少要留一個：只剩年的話一年幾百筆會一次攤開（25.671 解決的卡頓會回來），那一格會變淡、點了寫原因
// ・標籤：Y2026＝2026 年；M601＝2026 年 1 月（年份最後一碼＋兩位數月份）；W602＝2026 年第 2 週（ISO：週一到週日，有當年第一個週四的那週是第 1 週）。
//   週放在月、年底下時，副標的日期只寫落在那個月、那一年的那幾天（跨月那週在兩個月各寫各的）
// ・最底層那一組是 ItemRow：點〔標籤 N 項 ›〕才展開每一筆（展開前不畫）；上面幾層是可以點開的標題列，點開才畫下一層
// ・沒有日期的放最後一組

/// 分層
enum TimeFoldLevel: String, CaseIterable, Identifiable {
    case year = "Y", month = "M", week = "W"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .year: return "年"
        case .month: return "月"
        case .week: return "週"
        }
    }
}

/// 勾了哪幾層（部屬卡片、我的行事曆、部屬總覽共用；只存這台，不同步）
final class TimeFoldSettings: ObservableObject {
    static let shared = TimeFoldSettings()
    static let storageKey = "lifegood_fold_levels_v1"
    @Published private(set) var levels: Set<TimeFoldLevel>

    private init() {
        let raw: String = UserDefaults.standard.string(forKey: Self.storageKey) ?? "M"
        let s = Set(raw.compactMap { TimeFoldLevel(rawValue: String($0)) })
        // 月、週至少一個（存的是空的或只有年：補回月）
        levels = (s.contains(.month) || s.contains(.week)) ? s : s.union([.month])
    }

    /// 由大到小（年 → 月 → 週）
    var ordered: [TimeFoldLevel] { TimeFoldLevel.allCases.filter { levels.contains($0) } }

    /// 這一格現在取消不掉：取消了就沒有月也沒有週（只剩年的話一年幾百筆會一次攤開）
    func isLocked(_ l: TimeFoldLevel) -> Bool {
        guard levels.contains(l) else { return false }
        var s = levels
        s.remove(l)
        return !(s.contains(.month) || s.contains(.week))
    }

    /// 勾／取消；取消不掉的那一格（isLocked）不動，回 false
    @discardableResult
    func toggle(_ l: TimeFoldLevel) -> Bool {
        var s = levels
        if s.contains(l) {
            guard !isLocked(l) else { return false }
            s.remove(l)
        } else {
            s.insert(l)
        }
        levels = s
        let raw: String = TimeFoldLevel.allCases.filter { s.contains($0) }.map(\.rawValue).joined()
        UserDefaults.standard.set(raw, forKey: Self.storageKey)
        return true
    }
}

/// 一筆：日期（nil＝沒有日期，排最後一組）；line 等那一組真的畫出來才做（收著的不花時間）
struct TimeFoldEntry: Identifiable {
    let id: String
    let date: Date?
    let line: () -> ItemDisclosure
    /// 逾期（每一層那一列寫逾期幾筆）
    var late: Bool = false
    /// 種類（「任務」「報告」「會議」；最底層那一列的膠囊寫各類幾筆）
    var kind: String = ""
}

/// 一組（某一年、某一月、某一週；或「沒有日期」）
struct TimeFoldGroup: Identifiable {
    /// 路徑：「Y2026/M202601/W202602」（同一層同名的組在不同的上一層底下不會撞）
    let id: String
    /// 「Y2026」「M601」「W602」「沒有截止日」
    let title: String
    /// 「2026 年」「2026 年 1 月」「1/5～1/11」
    let subtitle: String
    var entries: [TimeFoldEntry]
    var children: [TimeFoldGroup]
}

enum TimeFold {
    /// 年、月：西曆、手機現在的時區（手機設成民國曆也一樣是 Y2026）
    static let greg: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone.autoupdatingCurrent
        return c
    }()
    /// 週：ISO（週一開始；有當年第一個週四的那週是第 1 週）
    static let iso: Calendar = {
        var c = Calendar(identifier: .iso8601)
        c.timeZone = TimeZone.autoupdatingCurrent
        return c
    }()

    private static func two(_ n: Int) -> String { n < 10 ? "0" + String(n) : String(n) }

    /// 某一天在某一層的鍵（「M202601」；分組用）
    static func key(_ d: Date, _ l: TimeFoldLevel) -> String {
        switch l {
        case .year:
            return "Y" + String(greg.component(.year, from: d))
        case .month:
            let c = greg.dateComponents([.year, .month], from: d)
            return "M" + String(c.year ?? 0) + two(c.month ?? 0)
        case .week:
            let c = iso.dateComponents([.yearForWeekOfYear, .weekOfYear], from: d)
            return "W" + String(c.yearForWeekOfYear ?? 0) + two(c.weekOfYear ?? 0)
        }
    }

    /// 這一組涵蓋的時間：那一年、那個月、那一週；放在上一層底下時只算落在上一層裡的那一段（跨月的週切成兩段）
    static func span(_ d: Date, _ l: TimeFoldLevel, within: DateInterval?) -> DateInterval? {
        let iv: DateInterval?
        switch l {
        case .year: iv = greg.dateInterval(of: .year, for: d)
        case .month: iv = greg.dateInterval(of: .month, for: d)
        case .week: iv = iso.dateInterval(of: .weekOfYear, for: d)
        }
        guard let whole = iv else { return nil }
        guard let w = within, let cut = whole.intersection(with: w), cut.duration > 0 else { return whole }
        return cut
    }

    /// 某一天在某一層的標題、副標（每一組只算一次）；週的副標寫 span 那一段的頭尾（「4/1～4/5」）
    static func label(_ d: Date, _ l: TimeFoldLevel, within: DateInterval?) -> (title: String, subtitle: String) {
        switch l {
        case .year:
            let y: Int = greg.component(.year, from: d)
            return ("Y" + String(y), String(y) + " 年")
        case .month:
            let c = greg.dateComponents([.year, .month], from: d)
            let y: Int = c.year ?? 0
            let m: Int = c.month ?? 0
            return ("M" + String(y % 10) + two(m), String(y) + " 年 " + String(m) + " 月")
        case .week:
            let c = iso.dateComponents([.yearForWeekOfYear, .weekOfYear], from: d)
            let y: Int = c.yearForWeekOfYear ?? 0
            let w: Int = c.weekOfYear ?? 0
            var range = ""
            if let iv = span(d, .week, within: within) {
                let last: Date = iv.end.addingTimeInterval(-1)
                let a = greg.dateComponents([.month, .day], from: iv.start)
                let b = greg.dateComponents([.month, .day], from: last)
                let head: String = String(a.month ?? 0) + "/" + String(a.day ?? 0)
                let tail: String = String(b.month ?? 0) + "/" + String(b.day ?? 0)
                range = head == tail ? head : head + "～" + tail
            }
            return ("W" + String(y % 10) + two(w), range)
        }
    }

    /// levels：由大到小；newestFirst：已完成新到舊、未完成舊到新（最早到期的在上面）；沒有日期的放最後一組 noDateTitle
    static func groups(_ entries: [TimeFoldEntry], levels: [TimeFoldLevel], newestFirst: Bool, noDateTitle: String) -> [TimeFoldGroup] {
        let dated: [TimeFoldEntry] = entries.filter { $0.date != nil }.sorted { a, b in
            let da: Date = a.date ?? .distantPast
            let db: Date = b.date ?? .distantPast
            return newestFirst ? da > db : da < db
        }
        let undated: [TimeFoldEntry] = entries.filter { $0.date == nil }
        var out: [TimeFoldGroup] = build(dated, levels: levels.isEmpty ? [.month] : levels, path: "", within: nil)
        if !undated.isEmpty {
            out.append(TimeFoldGroup(id: "none", title: noDateTitle, subtitle: "", entries: undated, children: []))
        }
        return out
    }

    /// entries 已經照時間排好：照第一次出現的順序分組，組的順序就跟著對了
    private static func build(_ entries: [TimeFoldEntry], levels: [TimeFoldLevel], path: String,
                              within: DateInterval?) -> [TimeFoldGroup] {
        guard let l = levels.first else { return [] }
        let rest: [TimeFoldLevel] = Array(levels.dropFirst())
        var order: [String] = []
        var titles: [String: (title: String, subtitle: String)] = [:]
        var spans: [String: DateInterval] = [:]
        var items: [String: [TimeFoldEntry]] = [:]
        for e in entries {
            guard let d = e.date else { continue }
            let k: String = key(d, l)
            if items[k] == nil {
                order.append(k)
                titles[k] = label(d, l, within: within)
                if let sp = span(d, l, within: within) { spans[k] = sp }
                items[k] = []
            }
            items[k]?.append(e)
        }
        return order.map { k in
            let id: String = path.isEmpty ? k : path + "/" + k
            let list: [TimeFoldEntry] = items[k] ?? []
            let t: (title: String, subtitle: String) = titles[k] ?? (title: k, subtitle: "")
            return TimeFoldGroup(id: id, title: t.title, subtitle: t.subtitle, entries: list,
                                 children: rest.isEmpty ? [] : build(list, levels: rest, path: id, within: spans[k]))
        }
    }
}

/// 〔年〕〔月〕〔週〕勾選（勾哪幾層就照哪幾層收起來）。取消不掉的那一格畫淡一點，點了寫原因
struct TimeFoldLevelPicker: View {
    @ObservedObject private var fold = TimeFoldSettings.shared
    var tint: Color = .green
    @State private var showLockHint = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 3) {
            HStack(spacing: 4) {
                ForEach(TimeFoldLevel.allCases) { l in
                    levelButton(l, on: fold.levels.contains(l), locked: fold.isLocked(l))
                }
            }
            if showLockHint {
                Text("月、週至少要留一個")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            }
        }
        .fixedSize()
    }

    private func levelButton(_ l: TimeFoldLevel, on: Bool, locked: Bool) -> some View {
        let hint: String = locked ? "月、週至少要留一個，這一格現在不能取消" : (on ? "點一下取消" : "點一下勾選")
        return Button {
            if fold.isLocked(l) {
                withAnimation(.easeInOut(duration: 0.2)) { showLockHint = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                    withAnimation(.easeInOut(duration: 0.2)) { showLockHint = false }
                }
            } else {
                withAnimation(.easeInOut(duration: 0.2)) { _ = fold.toggle(l) }
            }
        } label: {
            HStack(spacing: 2) {
                Image(systemName: on ? "checkmark.square.fill" : "square")
                    .font(.system(size: 10, weight: .semibold))
                Text(l.label)
                    .font(.system(size: 11, weight: .semibold))
            }
            .padding(.horizontal, 6).padding(.vertical, 4)
            .foregroundStyle(on ? tint : Color.secondary)
            .background((on ? tint : Color.secondary).opacity(on ? 0.12 : 0.08), in: Capsule())
            .opacity(locked ? 0.55 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("照" + l.label + "收起來")
        .accessibilityHint(hint)
        .accessibilityAddTraits(on ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }
}

/// 照勾的層級一層層收起來的清單（最底層那一組是 ItemRow：點〔disclosureLabel N 項 ›〕展開每一筆）
struct TimeFoldList: View {
    @ObservedObject private var fold = TimeFoldSettings.shared
    let entries: [TimeFoldEntry]
    var newestFirst: Bool = true
    var noDateTitle: String = "沒有日期"
    var disclosureLabel: String
    var color: Color
    /// 每一組那一列的膠囊（幾筆、各類幾筆、逾期幾筆…）
    var chips: ([TimeFoldEntry]) -> [ItemChip]
    @State private var open: Set<String> = []

    var body: some View {
        let levels: [TimeFoldLevel] = fold.ordered
        let groups: [TimeFoldGroup] = TimeFold.groups(entries, levels: levels, newestFirst: newestFirst, noDateTitle: noDateTitle)
        // 兩層以上時，最上面一層是可以點開的標題列；「沒有日期」那一組（直接是 ItemRow）往右對齊標題列的圖示
        let alignLeaves: Bool = levels.count > 1
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(groups.enumerated()), id: \.element.id) { idx, g in
                TimeFoldNode(group: g, depth: 0, alignLeaves: alignLeaves, open: $open,
                             label: disclosureLabel, color: color, chips: chips)
                if idx < groups.count - 1 { Divider().padding(.leading, alignLeaves ? 74 : 54) }
            }
        }
    }
}

/// 一組：沒有下一層＝ItemRow（子項目收在膠囊裡）；有下一層＝可以點開的標題列，點開才畫下一層。
/// 對齊：標題列的日曆圖示在 14＋indent＋22（箭頭 14、間距 8）；下一層再往右 14。
/// 最底層的 ItemRow 自己左邊留 14，所以在第二層以下（或上面有標題列的時候）補 indent＋22，圖示才會落在同一欄
private struct TimeFoldNode: View {
    let group: TimeFoldGroup
    let depth: Int
    let alignLeaves: Bool
    @Binding var open: Set<String>
    let label: String
    let color: Color
    let chips: ([TimeFoldEntry]) -> [ItemChip]

    private var indent: CGFloat { CGFloat(depth) * 14 }

    var body: some View {
        if group.children.isEmpty {
            ItemRow(chips: chips(group.entries),
                    title: group.title,
                    preview: group.subtitle.isEmpty ? nil : group.subtitle,
                    previewLineLimit: 1,
                    disclosures: group.entries.map { $0.line() },
                    disclosureLabel: label,
                    disclosureColor: color,
                    leading: { ItemIconDisc(icon: "calendar", color: color, size: 30, iconSize: 12) })
                .padding(.leading, (depth > 0 || alignLeaves) ? indent + 22 : 0)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                header
                if open.contains(group.id) {
                    ForEach(group.children) { c in
                        Divider().padding(.leading, indent + 88)
                        TimeFoldNode(group: c, depth: depth + 1, alignLeaves: alignLeaves, open: $open,
                                     label: label, color: color, chips: chips)
                    }
                }
            }
        }
    }

    private var header: some View {
        let isOpen: Bool = open.contains(group.id)
        let late: Int = group.entries.filter(\.late).count
        let count: String = String(group.entries.count) + " 筆"
        let lateText: String = late > 0 ? "，逾期 " + String(late) : ""
        let a11y: String = group.title + "，" + group.subtitle + "，" + count + lateText
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                if isOpen { open.remove(group.id) } else { open.insert(group.id) }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(color)
                    .frame(width: 14)
                ItemIconDisc(icon: "calendar", color: color, size: 30, iconSize: 12)
                VStack(alignment: .leading, spacing: 1) {
                    Text(group.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                    if !group.subtitle.isEmpty {
                        Text(group.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 4)
                if late > 0 {
                    Text("逾期 " + String(late))
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.red.opacity(0.10), in: Capsule())
                        .foregroundStyle(Color.red)
                }
                Text(count)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(color.opacity(0.10), in: Capsule())
                    .foregroundStyle(color)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .padding(.leading, indent)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(a11y)
        .accessibilityHint(isOpen ? "點一下收起來" : "點一下展開")
    }
}
