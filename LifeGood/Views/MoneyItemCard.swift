import SwiftUI
import CoreLocation

// MARK: - 收支項目的卡片（v25.524）
//
// 每一筆收支一張卡：左邊卡面（MoneyArt.swift 的 MoneyPanel：照片／衛星空照／分類插畫），
// 右邊名稱＋金額、分類色點＋分類＋地點或備註、一排玻璃膠囊（付款卡片、同行的人、
// 綁定的旅程…），底色是很淡的分類色。綁了旅程的支出，卡片底下多一條那座城市的天際線
// （行程卡的 TripCardSkyline）。
//
// 緊湊模式（使用者：「加緊湊也可以」）：左邊換成小方塊、一筆一行半，給一次要滑很多筆的時候用。
// 三頁（變動支出、收入、固定支出）共用同一個開關（MoneyItemCard.compactKey）。
//
// 這個檔案只管「長什麼樣子」；一筆支出／收入要變成什麼字，在下面的 MoneyItem 工廠函式裡，
// 點擊、左滑、刪除還是各頁自己管（行為跟原本一樣）。

private extension String {
    var moneyTrimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

// MARK: - 資料

/// 卡片上的一顆膠囊
struct MoneyItemChip: Hashable, Identifiable {
    let icon: String
    let text: String
    var tone: MoneyTone = .neutral
    var id: String { icon + "|" + text }
}

/// 繳費進度（貸款、儲蓄險）
struct MoneyItemProgress: Equatable {
    let fraction: Double
    let leading: String
    let trailing: String?
}

/// 股票卡面上的一根 K 棒（v25.527）
struct MoneyCandle: Equatable {
    let open: Double
    let high: Double
    let low: Double
    let close: Double
}

/// 綁了旅程的支出：卡片底下那條天際線
struct MoneyItemSkyline: Equatable {
    let landmarks: [TripLandmark]
    let seed: Int
}

struct MoneyItem: Identifiable, Equatable {
    enum AmountStyle: Equatable { case expense, income }

    let id: UUID
    var theme: MoneyArtTheme
    var seed: Int
    var title: String
    var amount: String
    var amountStyle: AmountStyle = .expense
    /// 金額後面的小字（/月）
    var unit: String? = nil
    var category: String
    var detail: String? = nil
    /// 卡面左上的小膠囊（時間、日期、週期）
    var badge: String? = nil
    var chips: [MoneyItemChip] = []
    var photoURL: URL? = nil
    var latitude: Double? = nil
    var longitude: Double? = nil
    /// 地址切出來的城市（手寫城市名用）
    var place: TripPlaceName.Place? = nil
    /// 訂閱服務：卡面上的大字母
    var monogram: String? = nil
    var skyline: MoneyItemSkyline? = nil
    var progress: MoneyItemProgress? = nil
    /// 已停止的固定支出、已結束的固定薪水：整張淡一點，但還在清單裡
    var dimmed: Bool = false
    /// [v25.527] 股票：卡面換成近期的 K 線（沒有日線快取就是一般的插畫）
    var candles: [MoneyCandle]? = nil
    /// [v25.527] 卡面左下的手寫字（沒給就寫分類的英文字；有城市名時寫城市）
    var scriptWord: String? = nil
    var scriptCaps: String? = nil
    /// [v25.527] 金額的字色（股票的損益：紅漲綠跌）；nil＝收入綠、其他一般字色
    var amountTone: MoneyTone? = nil
    /// [v25.553] 運動：卡面換成這一趟路線的形狀（已換成 0…1、最多 120 點；WorkoutFacts.routeShape）。
    /// 照股票 candles 的先例：有值就畫 WorkoutRoutePanel，不打任何地圖請求；nil＝運動主題插畫
    var route: WorkoutRouteShape? = nil
    /// [v25.564] 信用卡：卡面換成一張小卡片（WealthCardFacePanel；只有末四碼，遮住時「••••」）。nil＝照舊
    var cardFace: WealthCardFace? = nil
    /// [v25.553] VoiceOver 唸的一整句（運動卡：「10 月 15 日早上 6 點 05 分，河濱晨跑，跑步 5.2 公里，32 分 10 秒…」）；
    /// nil＝照舊把名稱、分類、金額、膠囊串起來唸
    var accessibilityText: String? = nil

    /// UUID 的雜湊每次開 App 都不一樣；紋理要每次都長一樣，所以用位元組算
    static func seed(_ id: UUID) -> Int {
        let u = id.uuid
        return Int(u.0) &* 31 &+ Int(u.5) &* 17 &+ Int(u.10) &* 7 &+ Int(u.15)
    }
}

// MARK: - 卡片

struct MoneyItemCard: View {
    let item: MoneyItem
    var compact: Bool = false
    /// [v25.678] 變動支出頁：金額變成一顆可以點的淡色膠囊，點了在金額上跳出小框直接改（ExpenseAmountPopover）。
    /// nil（其他頁）＝金額只是字，跟以前一樣
    var amountTap: MoneyAmountTap? = nil

    /// 緊湊模式的開關（變動支出、收入、固定支出三頁共用）
    static let compactKey = "money_items_compact"
    /// 卡面的寬
    static let panelWidth: CGFloat = 108

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        faded(Group {
            if compact {
                compactBody
            } else {
                fullBody
            }
        })
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(a11y)
    }

    /// 已停止的固定支出、已結束的固定薪水：整張淡一點（0.58）。
    /// [v25.613] 陰影改畫在卡片底下那塊圓角形狀（cardShadow）之後，卡片是「形狀＋內容」兩層；
    /// 淡化要先合成一張再淡（compositingGroup），跟以前「整張卡（含陰影）一起淡」一樣，
    /// 底下那塊形狀才不會從半透明的卡片透出來。只有淡的卡才多這一次合成。
    @ViewBuilder
    private func faded<V: View>(_ card: V) -> some View {
        if item.dimmed {
            card
                .compositingGroup()
                .opacity(0.58)
        } else {
            card
        }
    }

    /// [v25.613] 卡片的陰影：畫在卡片底下一塊同樣大小、同樣圓角的實心形狀上，不再掛在整張卡上。
    /// 卡底（secondarySystemGroupedBackground）本來就是不透明、整塊蓋滿圓角，陰影的形狀跟以前一模一樣；
    /// 差別是卡片裡的東西（跑馬燈每一格、K 線、照片淡入）在動的時候，不用每一格都把整張卡重新合成一次算陰影。
    private func cardShadow(cornerRadius: CGFloat, darkOpacity: Double, lightOpacity: Double,
                            radius: CGFloat, y: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color(.secondarySystemGroupedBackground))
            .shadow(color: scheme == .dark ? Color.black.opacity(darkOpacity) : Color(tb: 0x1E3A6E, lightOpacity),
                    radius: radius, x: 0, y: y)
    }

    private var pal: TripBoardPalette { TripBoardPalette(scheme) }

    private var a11y: String {
        // [v25.553] 工廠函式給了一整句（運動卡）就唸它
        if let t = item.accessibilityText, !t.isEmpty { return t }
        var parts = [item.title, item.category, item.amount + (item.unit ?? "")]
        if let d = item.detail, !d.isEmpty { parts.append(d) }
        if let b = item.badge { parts.append(b) }
        parts += item.chips.map(\.text)
        if let p = item.progress {
            parts.append(p.leading)
            if let t = p.trailing { parts.append(t) }
        }
        return parts.joined(separator: "，")
    }

    // MARK: 一般

    private var fullBody: some View {
        let w = Self.panelWidth
        let hasSky = item.skyline != nil
        return VStack(alignment: .leading, spacing: 0) {
            titleRow
            metaRow
                .padding(.top, 3)
            if !item.chips.isEmpty {
                chipRow
                    .padding(.top, 8)
            }
            if let p = item.progress {
                progressRow(p)
                    .padding(.top, 9)
            }
        }
        .padding(.leading, w + 8)
        .padding(.trailing, 13)
        .padding(.top, 12)
        .padding(.bottom, hasSky ? 24 : 12)
        .frame(maxWidth: .infinity, minHeight: hasSky ? 114 : 106, alignment: .topLeading)
        .background(alignment: .bottomTrailing) {
            if let sky = item.skyline {
                TripCardSkyline(color: item.theme.tintColor, seed: sky.seed, landmarks: sky.landmarks,
                                planeTrail: true, ink: scheme == .dark ? .dayDark : .boardDay,
                                glow: 0, dark: scheme == .dark)
                    .equatable()
                    .frame(height: 18)
                    .padding(.leading, w + 4)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .background(alignment: .leading) {
            MoneyPanel(theme: item.theme, seed: item.seed, monogram: item.monogram, badge: item.badge,
                       photoURL: item.photoURL, latitude: item.latitude, longitude: item.longitude,
                       place: item.place, candles: item.candles, route: item.route, cardFace: item.cardFace,
                       scriptWord: item.scriptWord,
                       scriptCaps: item.scriptCaps, width: w)
                .frame(width: w)
                .clipShape(MoneyPanelShape())
        }
        .background { cardBase }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(scheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.04), lineWidth: 0.75)
        }
        // 以前：.shadow(color: scheme == .dark ? Color.black.opacity(0.32) : Color(tb: 0x1E3A6E, 0.08), radius: 6, x: 0, y: 2)
        .background {
            cardShadow(cornerRadius: 18, darkOpacity: 0.32, lightOpacity: 0.08, radius: 6, y: 2)
        }
    }

    /// 卡底：系統的卡片底色＋上面一層很淡的分類色（像行程卡的天空）
    private var cardBase: some View {
        ZStack {
            Color(.secondarySystemGroupedBackground)
            LinearGradient(colors: [item.theme.tintColor.opacity(scheme == .dark ? 0.16 : 0.10),
                                    item.theme.tintColor.opacity(0)],
                           startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.75))
        }
    }

    private var titleRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            MarqueeText(item.title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.primary)
            Spacer(minLength: 4)
            amountView
        }
    }

    /// [v25.678] 有 amountTap：金額變成一顆按鈕，小框（系統 popover）掛在它身上、箭頭指著金額。
    /// 按鈕用 .plain：List 裡預設樣式的按鈕會把整列變成那顆按鈕；點金額以外的地方照舊開詳情卡。
    /// [v25.680] 平常不畫底色（使用者：數字有底色會擁擠）；那一筆的小框開著時才把金額圈起來，看得出小框是哪一筆的。
    /// 圈圈畫在背景、往外伸（負的 padding 只套在背景上）：金額的位置、整張卡的排版跟 25.678 以前一模一樣
    @ViewBuilder
    private var amountView: some View {
        if let tap = amountTap {
            Button {
                tap.isPresented.wrappedValue = true
            } label: {
                amountText
                    .background {
                        if tap.isOpen {
                            Capsule()
                                .fill(item.theme.tintColor.opacity(scheme == .dark ? 0.26 : 0.16))
                                .padding(.horizontal, -7)
                                .padding(.vertical, -3)
                        }
                    }
                    // 金額只有一行字高：點的範圍往外多 8pt（還在卡片裡）
                    .contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(.plain)
            .popover(isPresented: tap.isPresented) {
                tap.popover()
            }
            .layoutPriority(1)
        } else {
            amountText
                .layoutPriority(1)
        }
    }

    private var amountText: some View {
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text(item.amount)
                .font(.system(.headline, design: .rounded).weight(.heavy))
                .monospacedDigit()
                .foregroundStyle(item.amountTone.map { $0.color(pal) }
                                 ?? (item.amountStyle == .income ? MoneyTone.good.color(pal) : Color.primary))
            if let unit = item.unit {
                Text(unit)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    private var metaRow: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(item.theme.tintColor)
                .frame(width: 6, height: 6)
            Text(item.category)
                .font(.caption.weight(.bold))
                .foregroundStyle(item.theme.ink(scheme))
                .lineLimit(1)
                .fixedSize()
            if let d = item.detail, !d.isEmpty {
                Text("・" + d)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    /// 膠囊一列放不下就少放幾顆（不換行、不捲動）
    private var chipRow: some View {
        ViewThatFits(in: .horizontal) {
            chipLine(item.chips)
            chipLine(Array(item.chips.prefix(2)))
            chipLine(Array(item.chips.prefix(1)))
            if let first = item.chips.first {
                MoneyItemChipView(chip: first)
            }
        }
    }

    private func chipLine(_ chips: [MoneyItemChip]) -> some View {
        HStack(spacing: 5) {
            ForEach(chips) { c in
                MoneyItemChipView(chip: c)
                    .fixedSize()
            }
        }
        .fixedSize()
    }

    private func progressRow(_ p: MoneyItemProgress) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(pal.progressTrack)
                    Capsule()
                        .fill(LinearGradient(colors: [item.theme.topColor, item.theme.bottomColor],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(5, geo.size.width * CGFloat(min(1, max(0, p.fraction)))))
                }
            }
            .frame(height: 5)
            HStack {
                Text(p.leading)
                Spacer(minLength: 6)
                if let t = p.trailing { Text(t) }
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }

    // MARK: 緊湊

    private var compactBody: some View {
        HStack(spacing: 10) {
            MoneyThumb(theme: item.theme, seed: item.seed, photoURL: item.photoURL, route: item.route,
                       cardFace: item.cardFace)
                .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 3) {
                MarqueeText(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                metaRow
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 3) {
                amountView
                if let b = item.badge {
                    Text(b)
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background { cardBase }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(scheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.04), lineWidth: 0.75)
        }
        // 以前：.shadow(color: scheme == .dark ? Color.black.opacity(0.28) : Color(tb: 0x1E3A6E, 0.06), radius: 4, x: 0, y: 1)
        .background {
            cardShadow(cornerRadius: 14, darkOpacity: 0.28, lightOpacity: 0.06, radius: 4, y: 1)
        }
    }
}

/// [v25.613] 欄位一樣（同一筆、同一種大小）就不重畫：股票頁背景抓報價、iCloud 同步、別的資料變了
/// 整頁重算時，沒變的卡片直接沿用。深淺色、字級是環境值，照樣會更新。
extension MoneyItemCard: Equatable {
    static func == (lhs: MoneyItemCard, rhs: MoneyItemCard) -> Bool {
        // [v25.678] 小框開關也要比（isOpen 是建卡片那一刻的值）：不比的話開小框時卡片被當成沒變、不重畫，
        // 金額上的 popover 看不到新的開關狀態，點了不會跳出來
        lhs.item == rhs.item && lhs.compact == rhs.compact
            && lhs.amountTap?.isOpen == rhs.amountTap?.isOpen
    }
}

/// [v25.678] 卡片上的金額可以點：點了在金額上跳出小框（變動支出頁的直接改金額）
struct MoneyAmountTap {
    /// 小框現在開著沒（建卡片那一刻抄下來的值；MoneyItemCard 的 == 比這個。
    /// 不能比 isPresented.wrappedValue：新舊兩張卡的 binding 讀的是同一個 @State，永遠一樣）
    let isOpen: Bool
    let isPresented: Binding<Bool>
    /// 小框的內容（呼叫端自己 .appStores()，那支回傳的就是 AnyView）
    let popover: () -> AnyView
}

/// 卡片上的一顆膠囊
struct MoneyItemChipView: View {
    let chip: MoneyItemChip
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: chip.icon)
                .font(.system(size: 9, weight: .bold))
            Text(chip.text)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(chip.tone == .neutral ? Color.secondary : chip.tone.color(TripBoardPalette(scheme)))
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .background(scheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.78), in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.09), lineWidth: 0.75))
    }
}

/// 三頁右上角的「緊湊／一般」切換鈕
struct MoneyCompactToggle: View {
    @Binding var compact: Bool

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { compact.toggle() }
        } label: {
            Image(systemName: compact ? "rectangle.grid.1x2" : "list.bullet")
                .font(.body.weight(.semibold))
        }
        .accessibilityLabel(compact ? "改成一般卡片" : "改成緊湊列表")
    }
}

// MARK: - 標頭

/// 一天一組的日期標頭：日曆的大數字＋月份與星期＋「今天／昨天」，右邊當天幾筆、合計
struct MoneyDayHeader: View {
    let date: Date
    let count: Int
    let total: String
    /// 合計的字色（收入用 .good 的綠）；nil＝一般字色
    var totalTone: MoneyTone? = nil

    @Environment(\.colorScheme) private var scheme

    private static let monthFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "M 月"
        return f
    }()
    private static let yearMonthFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "yyyy/M"
        return f
    }()
    private static let weekFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "EEE"
        return f
    }()

    var body: some View {
        let cal = Calendar.current
        let day = cal.component(.day, from: date)
        let thisYear = cal.isDate(date, equalTo: Date(), toGranularity: .year)
        let tag: String? = cal.isDateInToday(date) ? "今天" : (cal.isDateInYesterday(date) ? "昨天" : nil)
        HStack(alignment: .center, spacing: 8) {
            Text(day < 10 ? "0\(day)" : "\(day)")
                .font(.system(.title, design: .rounded).weight(.heavy))
                .monospacedDigit()
                .foregroundStyle(.primary)
            VStack(alignment: .leading, spacing: 0) {
                Text(thisYear ? Self.monthFmt.string(from: date) : Self.yearMonthFmt.string(from: date))
                Text(Self.weekFmt.string(from: date))
            }
            .font(.caption2.weight(.bold))
            .foregroundStyle(.secondary)
            if let tag {
                Text(tag)
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color(tb: 0x2F7FE8), in: Capsule())
            }
            Spacer(minLength: 6)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(count) 筆・")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(total)
                    .font(.system(.subheadline, design: .rounded).weight(.heavy))
                    .monospacedDigit()
                    .foregroundStyle(totalTone.map { $0.color(TripBoardPalette(scheme)) } ?? Color.primary)
            }
            .lineLimit(1)
            .fixedSize()
        }
        .textCase(nil)
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
    }
}

/// 固定支出一個分類一組的標頭：分類插畫的小方塊＋分類名＋幾項，右邊每月合計
struct MoneyGroupHeader: View {
    let theme: MoneyArtTheme
    let title: String
    let count: Int
    let total: String
    /// 「3 項」的單位（股票是「檔」、保單是「張」）
    var unit: String = "項"

    var body: some View {
        HStack(spacing: 9) {
            MoneyArtwork(theme: theme, seed: theme.id, layout: .thumb)
                .equatable()
                .frame(width: 30, height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(title)
                .font(.headline)
                .foregroundStyle(.primary)
            Text("\(count) \(unit)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Text(total)
                .font(.system(.subheadline, design: .rounded).weight(.heavy))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .textCase(nil)
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
    }
}

/// 頁面上一段的標頭（總覽「本月花在哪裡」「最近交易」、圖表頁）
struct MoneySectionHeader: View {
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title3.weight(.heavy))
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing)
                    .font(.system(.caption, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 圖表卡（圖表頁每張圖一張）

/// 圖表頁的一張卡：上方一條插畫橫幅（手寫字 Trends／Spending…），下面標題列與圖。
///
/// 內容用 AnyView 傳進來：圖表本身（Swift Charts）的型別已經很深，這裡再包一層泛型
/// 會讓型別更深（本專案踩過泛型型別太深、demangle 時 stack overflow 的閃退）。
struct MoneyChartCard: View {
    let theme: MoneyArtTheme
    let title: String
    var trailing: String? = nil
    let content: AnyView

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MoneyArtwork(theme: theme, seed: theme.id, layout: .banner)
                .equatable()
                .frame(height: 58)
                .overlay(alignment: .leading) {
                    MoneyArtScript(word: theme.word, caps: theme.caps, maxWidth: 240, size: 25)
                        .padding(.leading, 14)
                        .padding(.bottom, 8)
                }
                .clipShape(MoneyBannerShape())
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                if let trailing {
                    Text(trailing)
                        .font(.system(.caption, design: .rounded).weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(theme.ink(scheme))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(theme.tintColor.opacity(0.12), in: Capsule())
                        .overlay(Capsule().stroke(theme.tintColor.opacity(0.25), lineWidth: 0.75))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .accessibilityElement(children: .combine)
            content
                .padding(.top, 10)
                .padding(.bottom, 14)
        }
        .background {
            ZStack {
                Color(.secondarySystemGroupedBackground)
                LinearGradient(colors: [theme.tintColor.opacity(scheme == .dark ? 0.12 : 0.06),
                                        theme.tintColor.opacity(0)],
                               startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.6))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(scheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.04), lineWidth: 0.75)
        }
        .shadow(color: scheme == .dark ? Color.black.opacity(0.32) : Color(tb: 0x1E3A6E, 0.08),
                radius: 8, x: 0, y: 3)
        .padding(.horizontal)
    }
}

// MARK: - 分類明信片（總覽「本月花在哪裡」）

struct MoneyCategoryPostcard: View {
    let theme: MoneyArtTheme
    let name: String
    let amount: String
    let share: Double
    let count: Int
    /// 比上個月同一段時間（↑20%／↓8%／持平）；上個月那段時間沒花就是 nil
    let change: String?
    let changeTone: MoneyTone
    /// [v25.527] 理財總覽的明信片：底下那一行換成自己的字（「房貸還要繳 756萬」）
    var customFooter: Text? = nil
    var customFooterA11y: String? = nil

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let pal = TripBoardPalette(scheme)
        let ink = theme.ink(scheme)
        VStack(alignment: .leading, spacing: 0) {
            MoneyArtwork(theme: theme, seed: theme.id, layout: .banner)
                .equatable()
                .frame(height: 74)
                .overlay(alignment: .bottomLeading) {
                    MoneyArtScript(word: theme.word, caps: theme.caps, maxWidth: 150)
                        .padding(.leading, 10)
                        .padding(.bottom, 17)
                }
                .clipShape(MoneyBannerShape())
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(name)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(MoneyFormat.percent(share))
                        .font(.system(.caption2, design: .rounded).weight(.heavy))
                        .monospacedDigit()
                        .foregroundStyle(ink)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(theme.tintColor.opacity(0.12), in: Capsule())
                        .overlay(Capsule().stroke(theme.tintColor.opacity(0.25), lineWidth: 0.75))
                }
                Text(amount)
                    .font(.system(.title3, design: .rounded).weight(.heavy))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.top, 2)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(pal.progressTrack)
                        Capsule()
                            .fill(LinearGradient(colors: [theme.topColor, theme.bottomColor],
                                                 startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(4, geo.size.width * CGFloat(min(1, max(0, share)))))
                    }
                }
                .frame(height: 4)
                .padding(.top, 6)
                footer(pal)
                    .padding(.top, 6)
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 11)
        }
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(scheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.04), lineWidth: 0.75)
        }
        .shadow(color: scheme == .dark ? Color.black.opacity(0.32) : Color(tb: 0x1E3A6E, 0.08),
                radius: 6, x: 0, y: 2)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name + "，" + amount + "，占 " + MoneyFormat.percent(share)
                            + (customFooterA11y.map { "，" + $0 }
                               ?? ("，\(count) 筆" + (change.map { "，比上月同期 " + $0 } ?? ""))))
    }

    private func footer(_ pal: TripBoardPalette) -> some View {
        Group {
            if let customFooter {
                customFooter
            } else if let change {
                Text("\(count) 筆・比上月同期 \(Text(change).foregroundStyle(changeTone.color(pal)))")
            } else {
                Text("\(count) 筆")
            }
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// 一條分類比例的彩帶（明信片上面那條、圖表頁的甜甜圈下面）
struct MoneyShareRibbon: View {
    struct Segment: Equatable {
        let theme: MoneyArtTheme
        let value: Double
    }
    let segments: [Segment]

    var body: some View {
        GeometryReader { geo in
            let total = max(segments.reduce(0) { $0 + $1.value }, 0.0001)
            let gap: CGFloat = 2
            let usable = max(0, geo.size.width - gap * CGFloat(max(0, segments.count - 1)))
            HStack(spacing: gap) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, s in
                    LinearGradient(colors: [s.theme.topColor, s.theme.bottomColor],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(width: max(3, usable * CGFloat(s.value / total)))
                }
            }
        }
        .frame(height: 12)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

// MARK: - 一筆資料 → 卡片要寫的字

/// 卡片會用到的對照表（卡片名、銀行名、旅程名、旅程的站）。一頁算一次，傳給每一張卡。
struct MoneyItemContext {
    private let milestoneTitles: [UUID: String]
    private let cardNames: [UUID: String]
    private let bankNames: [UUID: String]
    private let tripTitles: [UUID: String]
    private let stops: [UUID: TripStop]
    private let rates: [String: Double]
    /// [v25.703] 收入連到的房子、車子、照片張數（收入列的小膠囊；IncomeLinks.swift）
    private let linkChipMap: [UUID: [MoneyItemChip]]

    init(lifeStore: LifeStore, store: ExpenseStore) {
        var titles: [UUID: String] = [:]
        var cards: [UUID: String] = [:]
        var banks: [UUID: String] = [:]
        for m in lifeStore.milestones {
            titles[m.id] = m.title
            if let c = m.cardName { cards[m.id] = c }
            if let b = m.bankName { banks[m.id] = b }
        }
        milestoneTitles = titles
        cardNames = cards
        bankNames = banks
        var trips: [UUID: String] = [:]
        var stopMap: [UUID: TripStop] = [:]
        for p in lifeStore.tripPlans {
            trips[p.id] = p.title
            for s in p.stops { stopMap[s.id] = s }
        }
        tripTitles = trips
        stops = stopMap
        var r: [String: Double] = [:]
        for rate in store.currencyRates where r[rate.code] == nil {
            r[rate.code] = rate.rate
        }
        rates = r
        // [v25.703] 收入連到哪一間房子、哪一台車（名字照理財那邊現在的；找不到＝那一間／那一台刪掉了，不畫）、幾張照片
        var linkChips: [UUID: [MoneyItemChip]] = [:]
        if !lifeStore.incomeLinks.isEmpty {
            let finance = AppStores.finance
            var houses: [UUID: String] = [:]
            for re in finance.realEstates { houses[re.id] = re.name }
            var cars: [UUID: String] = [:]
            for v in finance.vehicles { cars[v.id] = v.name }
            for l in lifeStore.incomeLinks where !l.isEmpty {
                var chips: [MoneyItemChip] = []
                if let rid = l.realEstateId, let n = houses[rid] {
                    let t = n.trimmingCharacters(in: .whitespacesAndNewlines)
                    chips.append(MoneyItemChip(icon: "house.fill", text: MoneyBoardText.short(t.isEmpty ? "房子" : t, max: 6)))
                } else if let vid = l.vehicleId, let n = cars[vid] {
                    let t = n.trimmingCharacters(in: .whitespacesAndNewlines)
                    chips.append(MoneyItemChip(icon: "car.fill", text: MoneyBoardText.short(t.isEmpty ? "車子" : t, max: 6)))
                }
                if !l.photoFileNames.isEmpty {
                    chips.append(MoneyItemChip(icon: "photo", text: "\(l.photoFileNames.count) 張"))
                }
                if !chips.isEmpty { linkChips[l.id] = chips }
            }
        }
        linkChipMap = linkChips
    }

    /// [v25.703] 這筆收入連到的房子／車子、照片張數的膠囊（沒有＝空）
    func incomeLinkChips(_ incomeId: UUID) -> [MoneyItemChip] { linkChipMap[incomeId] ?? [] }

    func tripTitle(_ id: UUID?) -> String? { id.flatMap { tripTitles[$0] } }
    func stop(_ id: UUID?) -> TripStop? { id.flatMap { stops[$0] } }
    func rate(_ code: String) -> Double? { rates[code] }

    /// 信用卡用卡名、銀行用銀行名（＋外幣帳戶的幣別）；跟原本列表上的扣款膠囊同一個規則
    func payment(cardId: UUID?, bankId: UUID?, bankCurrency: String?) -> MoneyItemChip? {
        if let id = cardId, let title = milestoneTitles[id] {
            return MoneyItemChip(icon: "creditcard.fill", text: cardNames[id] ?? title)
        }
        if let id = bankId, let title = milestoneTitles[id] {
            let name = bankNames[id] ?? title
            let currency = bankCurrency ?? "NT$"
            return MoneyItemChip(icon: "building.columns.fill",
                                 text: currency == "NT$" ? name : name + " · " + currency)
        }
        return nil
    }
}

extension MoneyItem {
    private static let decimal: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f
    }()

    private static let dueFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "M/d"
        return f
    }()

    private static let endFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "yyyy/M"
        return f
    }()

    /// 金額：外幣輸入的照原幣顯示（存的是台幣等值，除回匯率）；儲蓄險存的本來就是原幣。
    /// 跟原本 ExpenseRow／FixedExpenseRow 的 formattedAmount 同一個規則。
    static func amountText(_ e: Expense, ctx: MoneyItemContext) -> String {
        let code = e.currencyCode
        guard code != "NT$", code != "TWD", !code.isEmpty else { return e.amount.ntdWanString }
        let isSavingsIns = e.fixedCategory == .insurance && e.insuranceSubCategory == .savings
        let value: Double
        if isSavingsIns {
            value = e.amount
        } else if let rate = ctx.rate(code), rate > 0 {
            value = e.amount / rate
        } else {
            value = e.amount
        }
        return code + " " + (decimal.string(from: NSNumber(value: value)) ?? "0")
    }

    /// 名稱：使用者打的名字照用（全域清單裡店名是唯一的地點線索，見 stopRowLabel 的說明）；
    /// 沒打名字才退到備註或分類名
    /// [v25.526] 拿掉 private：收支看板的「最大一筆」、列車的下一站也用這個名字
    static func title(_ e: Expense) -> String {
        let t = e.title.moneyTrimmed
        return t.isEmpty ? e.stopRowLabel(suppressing: []).primary : t
    }

    /// 變動支出（也用在總覽的最近交易）
    static func expense(_ e: Expense, ctx: MoneyItemContext, badge: String?) -> MoneyItem {
        let kinds = ExpenseKindStore.shared.index    // [v25.617] 列上的字「汽車 - 罰款」「房地產 - 地價稅」
        let seed = Self.seed(e.id)
        let title = Self.title(e)
        // 位置：自己的座標，沒有就借綁定的那一站
        let stop = ctx.stop(e.linkedTripStopId)
        let lat = e.placeLatitude ?? stop?.latitude
        let lon = e.placeLongitude ?? stop?.longitude
        let address = (e.placeAddress?.moneyTrimmed).flatMap { $0.isEmpty ? nil : $0 }
            ?? (stop?.address.moneyTrimmed).flatMap { $0.isEmpty ? nil : $0 }
        let place = address.flatMap { TripPlaceName.parse($0) }

        // 副標：汽車的地點（加油站、停車場）、備註；都沒有才寫地址
        var parts: [String] = []
        if let p = e.placeName?.moneyTrimmed, !p.isEmpty, p != title { parts.append(p) }
        let memo = e.note.moneyTrimmed
        if !memo.isEmpty, memo != title { parts.append(memo) }
        if parts.isEmpty, let a = address { parts.append(TripCardText.addressWithoutPostal(a)) }

        var chips: [MoneyItemChip] = []
        if let pay = ctx.payment(cardId: e.linkedCreditCardMilestoneId, bankId: e.linkedBankMilestoneId,
                                 bankCurrency: e.linkedBankCurrency) {
            chips.append(pay)
        }
        if let m = e.diningMember?.moneyTrimmed, !m.isEmpty {
            chips.append(MoneyItemChip(icon: "person.2.fill", text: m))
        }
        // [v25.634] 分帳膠囊：有人還沒還＝橘「2 人要還」、全部還清＝綠「已還清」、全部我請＝不加（不寫金額；index 查表）
        if let sc = ExpenseSplitStore.shared.index.chip(e) {
            // [v25.649] 別人請客：禮物圖示、一般色
            if sc == .hosted {
                chips.append(MoneyItemChip(icon: "gift", text: sc.text))
            } else {
                chips.append(MoneyItemChip(icon: sc == .settled ? "checkmark.circle.fill" : "hourglass",
                                           text: sc.text, tone: sc == .settled ? .good : .warn))
            }
        }
        if e.variableCategory == .social, let r = e.socialRecipient?.moneyTrimmed, !r.isEmpty {
            chips.append(MoneyItemChip(icon: "gift.fill", text: r))
        }
        let trip = ctx.tripTitle(e.linkedTripPlanId)
        if let trip {
            chips.append(MoneyItemChip(icon: "airplane", text: trip))
        }
        if let k = e.evKwh, k > 0 {
            chips.append(MoneyItemChip(icon: "bolt.car.fill", text: String(format: "%.1f kWh", k)))
        }
        let photos = e.photoFileNames.filter { !$0.lowercased().hasSuffix(".pdf") }
        if photos.count >= 2 {
            chips.append(MoneyItemChip(icon: "photo.on.rectangle", text: "\(photos.count)"))
        }

        return MoneyItem(
            id: e.id, theme: MoneyArtTheme.of(e), seed: seed, title: title,
            amount: amountText(e, ctx: ctx), category: e.displayCategoryName(kinds: kinds),
            detail: parts.isEmpty ? nil : parts.joined(separator: "・"),
            badge: badge, chips: chips,
            photoURL: photos.first.map { Expense.photoURL(for: $0) },
            latitude: lat, longitude: lon, place: place,
            skyline: e.linkedTripPlanId != nil && trip != nil
                ? MoneyItemSkyline(landmarks: TripLandmark.forCity(place?.zh), seed: seed)
                : nil)
    }

    /// 固定支出
    static func fixed(_ e: Expense, ctx: MoneyItemContext, financeStore: FinanceStore,
                      now: Date = Date()) -> MoneyItem {
        let kinds = ExpenseKindStore.shared.index    // [v25.617] 列上的字「稅費・地價稅」、插畫照 FixedGroup（稅費那張）
        let seed = Self.seed(e.id)
        let title = Self.title(e)
        let theme = MoneyArtTheme.of(FixedGroup.of(e, kinds: kinds))
        let cal = Calendar.current
        let isSavingsIns = e.fixedCategory == .insurance && e.insuranceSubCategory == .savings
        let foreign = e.currencyCode != "NT$" && e.currencyCode != "TWD" && !e.currencyCode.isEmpty

        let unit: String?
        switch e.recurrence {
        case .monthly: unit = "/月"
        case .quarterly: unit = "/季"
        case .yearly: unit = "/年"
        case .none: unit = nil
        }

        var chips: [MoneyItemChip] = []
        if e.isFixedEnded {
            chips.append(MoneyItemChip(icon: "stop.circle.fill", text: e.endReason?.rawValue ?? "已停止",
                                       tone: .warn))
        } else if let due = e.nextFixedDueDate(onOrAfter: now, calendar: cal) {
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: now),
                                          to: cal.startOfDay(for: due)).day ?? 0
            let text: String
            switch days {
            case ...0: text = "今天扣款"
            case 1: text = "明天扣款"
            case 2...31: text = dueFmt.string(from: due) + "・\(days) 天後"
            default: text = dueFmt.string(from: due) + " 扣款"
            }
            chips.append(MoneyItemChip(icon: "calendar", text: text, tone: days <= 1 ? .warn : .neutral))
        }
        // 季繳、年繳：月均
        if let rec = e.recurrence, rec != .monthly {
            let monthly: Double = rec == .quarterly ? e.amount / 3 : e.amount / 12
            if monthly > 0 {
                let text = isSavingsIns && foreign
                    ? e.currencyCode + " " + (decimal.string(from: NSNumber(value: monthly)) ?? "0")
                    : monthly.ntdWanString
                chips.append(MoneyItemChip(icon: "arrow.down.to.line", text: "月均 " + text))
            }
        }
        if let pay = ctx.payment(cardId: e.linkedCreditCardMilestoneId, bankId: e.linkedBankMilestoneId,
                                 bankCurrency: e.linkedBankCurrency) {
            chips.append(pay)
        }
        if e.effectivelyTaxDeductible {
            chips.append(MoneyItemChip(icon: "leaf.fill", text: "節稅", tone: .good))
        }

        // 繳費進度：貸款（[v25.532] 期數讀 Expense.loanPeriods，跟房屋卡片同一套）、儲蓄險（連結保單的期數）
        var progress: MoneyItemProgress? = nil
        if e.fixedCategory == .loan {
            if let s = e.moneyLoanSchedule(now: now, calendar: cal) {
                progress = MoneyItemProgress(
                    fraction: Double(s.elapsed) / Double(s.total),
                    leading: s.isDone ? "已繳清" : "已繳 \(s.elapsed)／\(s.total) 期",
                    trailing: s.isDone || s.left <= 0 ? nil : "還要繳 " + s.left.ntdWanString)
            }
        } else if isSavingsIns {
            let ins = e.linkedInsuranceId.flatMap { id in financeStore.insurances.first { $0.id == id } }
                ?? financeStore.insurances.first { $0.linkedExpenseId == e.id }
            if let ins, ins.totalPeriods > 0 {
                let elapsed = ins.elapsedPeriods
                let total = ins.totalPeriods
                progress = MoneyItemProgress(
                    fraction: min(1, Double(elapsed) / Double(total)),
                    leading: elapsed >= total ? "已繳滿" : "已繳 \(elapsed)／\(total) 期",
                    trailing: nil)
            }
        }

        var detail: String? = nil
        let memo = e.note.moneyTrimmed
        if !memo.isEmpty, memo != title {
            detail = memo
        } else if e.fixedCategory == .loan, let rate = e.loanRate, rate > 0 {
            detail = String(format: "利率 %.3g%%", rate)
        }

        var monogram: String? = nil
        if e.fixedCategory == .subscription, let first = title.first {
            monogram = String(first).uppercased()
        }

        return MoneyItem(
            id: e.id, theme: theme, seed: seed, title: title,
            amount: amountText(e, ctx: ctx), unit: unit, category: e.displayCategoryName(kinds: kinds),
            detail: detail, badge: e.recurrence?.rawValue, chips: chips,
            photoURL: e.photoFileNames.first { !$0.lowercased().hasSuffix(".pdf") }
                .map { Expense.photoURL(for: $0) },
            monogram: monogram, progress: progress, dimmed: e.isFixedEnded)
    }

    /// 收入
    static func income(_ i: Income, ctx: MoneyItemContext, badge: String?, now: Date = Date()) -> MoneyItem {
        let seed = Self.seed(i.id)
        let t = i.title.moneyTrimmed
        var chips: [MoneyItemChip] = []
        if let pay = ctx.payment(cardId: nil, bankId: i.linkedBankMilestoneId,
                                 bankCurrency: i.linkedBankCurrency) {
            chips.append(pay)
        }
        if i.period != .once {
            chips.append(MoneyItemChip(icon: "repeat", text: i.period.rawValue))
        }
        var ended = false
        if i.isFixedSalary, let end = i.endDate {
            ended = !i.isActive(in: now)
            let label = (i.endReason?.rawValue ?? "結束") + " " + endFmt.string(from: end)
            chips.append(MoneyItemChip(icon: i.endReason?.icon ?? "calendar.badge.exclamationmark",
                                       text: label, tone: ended ? .neutral : .warn))
        }
        if i.linkedStockId != nil {
            chips.append(MoneyItemChip(icon: "chart.line.uptrend.xyaxis", text: "連結股票"))
        }
        chips.append(contentsOf: ctx.incomeLinkChips(i.id))   // [v25.703] 連到的房子／車子、照片張數
        let memo = i.note.moneyTrimmed
        return MoneyItem(
            id: i.id, theme: MoneyArtTheme.of(i.category), seed: seed,
            title: t.isEmpty ? i.category.rawValue : t,
            amount: "+" + i.amount.ntdWanString, amountStyle: .income,
            category: i.category.rawValue,
            detail: memo.isEmpty || memo == t ? nil : memo,
            badge: badge, chips: chips, dimmed: ended)
    }
}

// MARK: - 貸款的期數（v25.526 從 MoneyItem.fixed 抽出來：固定支出看板的「貸款還要繳」也要用）

struct MoneyLoanSchedule: Equatable {
    /// 已經繳了幾期。[v25.532] 是真正的期數（季繳一季算一期），不是月數；
    /// 第一期＝起始日＋1 個週期、扣款日 ≤ 今天才算繳了，跟房屋卡片同一套（Expense.loanPeriods）
    let elapsed: Int
    let total: Int
    /// 每期金額（季繳就是一季的錢）
    let perPeriod: Double
    /// 每月要繳多少（季繳 ÷ 3、年繳 ÷ 12）
    let monthly: Double

    var isDone: Bool { elapsed >= total }
    /// 還要繳：剩下的期數 × 每期金額（含利息）
    var left: Double { Double(max(0, total - elapsed)) * perPeriod }
}

extension Expense {
    /// 貸款繳到第幾期。不是貸款、或沒填年限也沒結束日是 nil。
    /// [v25.532] 改讀 loanPeriods：不再用「總貸款金額 ÷ 月付」推期數——那是本金、沒算利息，推出來會少一截。
    func moneyLoanSchedule(now: Date = Date(), calendar cal: Calendar = .current) -> MoneyLoanSchedule? {
        guard let rec = recurrence, let p = loanPeriods(asOf: now, calendar: cal) else { return nil }
        let months = Double(max(1, rec.periodMonths))
        return MoneyLoanSchedule(elapsed: p.paid, total: p.total, perPeriod: amount, monthly: amount / months)
    }
}
