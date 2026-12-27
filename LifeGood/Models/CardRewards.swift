import Foundation

// MARK: - [v25.702] 信用卡累積刷卡＋哩程／紅利換算
//
// 使用者 12/27：卡片頁有每期帳單，但沒有這張卡的總計；想要一塊美觀又簡單的「這張卡總共刷了多少」，
// 方便換算成回饋（航空卡＝里程、別的卡＝紅利點數），而且可以拿銀行的數字來校正。
//
// • 累積（全部／今年／近 12 個月）照卡片頁同一份刷卡（WealthFacts.Card.entries：台幣、定期扣款一期一筆、到今天為止）。
// • 換算規則一張卡一筆（CardRewardRule），另存一個同步鍵 life_card_rewards_v1（最上層是陣列）：
//   財富帳本的卡片設定（WealthCardPrefs）沒有收「不認得的欄位」，還沒更新的 iPhone／iPad 存一次帳本就會把新欄位洗掉；
//   另外一個鍵它不認得、不會碰（同 v25.643 機台停用、v25.691 機台時間軸）。
//   照 id＋updatedAt 合併（iCloud 增量、第一次同步〔合併〕、備份合併匯入共用 CompetencyCoding.mergeList）。
//   〔不換算了〕不拿掉那一筆，改成 kind 空字串＋新的 updatedAt：另一台還沒同步的舊那份才不會把它長回來。
//   每一筆的 extra 收以後版本多加的欄位，這台存一次不會洗掉。
// • App 只照你填的比例估（每 NT$ 幾元得 1 哩／點、現金回饋幾 %；外幣刷卡可以另外一個比例；選幾個分類不算），
//   實際以銀行為準：填銀行帳上的累積和截至哪天，「全部」就用銀行的數字＋那天以後估的；也可以照銀行的數字回頭調整比例。
// • 隱私：這裡的數字只在 App 的卡片頁；通知、小工具、手錶、鎖定畫面、靈動島、App Group 一個字都沒加。財富頁右上的眼睛遮住時，
//   金額、哩數、點數、約值一律遮（哩數乘回去就是刷了多少）。
//
// 要退回這一件：刪這個檔案、Views/Life/CardRewardViews.swift（兩個的 pbx 也要拿掉），以及 LifeStore、CloudSyncManager、UnifiedExport、
// WealthCardData、WealthCardViews、MoneyArt 裡標 [v25.702] 的那幾行。

/// 換算成什麼
enum CardRewardKind: String, CaseIterable, Identifiable {
    case miles, points, cashback

    var id: String { rawValue }

    /// 選單上的字
    var title: String {
        switch self {
        case .miles: return "哩程"
        case .points: return "紅利點數"
        case .cashback: return "現金回饋"
        }
    }

    /// 沒填單位時用的字
    var defaultUnit: String {
        switch self {
        case .miles: return "哩"
        case .points: return "點"
        case .cashback: return "元"
        }
    }

    /// SF Symbols
    var icon: String {
        switch self {
        case .miles: return "airplane"
        case .points: return "gift.fill"
        case .cashback: return "dollarsign.circle.fill"
        }
    }
}

/// 一張卡的換算規則（id＝卡的里程碑 id）
struct CardRewardRule: Codable, Equatable, Identifiable {
    static let syncKey = "life_card_rewards_v1"

    let id: UUID
    /// CardRewardKind 的 rawValue；空字串（或讀不懂）＝不換算（〔不換算了〕的墓碑）
    var kind: String
    /// 單位的字（「哩」「點」「亞萬哩」）；空的照種類
    var unit: String
    /// 哩程、點數：每 NT$ rate 元得 1；現金回饋：rate %
    var rate: Double?
    /// 外幣刷卡（記帳時幣別不是台幣）的比例；nil＝跟一般一樣
    var overseasRate: Double?
    /// 不算回饋的分類（卡片頁刷卡那一列的分類字：「稅費」「保險」…）
    var excluded: [String]
    /// 1 單位約值多少台幣（選填；填了換算成台幣、跟年費比）
    var valuePerUnit: Double?
    /// 銀行帳上的累積（選填）與截至哪天
    var bankUnits: Double?
    var bankAsOf: Date?
    /// 寫入一律填；讀到 nil 當 distantPast
    var updatedAt: Date?
    /// 以後的版本多加的欄位原樣留著、原樣寫回
    var extra: [String: JSONValue]?

    init(id: UUID, kind: String, unit: String = "", rate: Double? = nil, overseasRate: Double? = nil,
         excluded: [String] = [], valuePerUnit: Double? = nil, bankUnits: Double? = nil, bankAsOf: Date? = nil,
         updatedAt: Date? = nil, extra: [String: JSONValue]? = nil) {
        self.id = id
        self.kind = kind
        self.unit = unit
        self.rate = rate
        self.overseasRate = overseasRate
        self.excluded = excluded
        self.valuePerUnit = valuePerUnit
        self.bankUnits = bankUnits
        self.bankAsOf = bankAsOf
        self.updatedAt = updatedAt
        self.extra = extra
    }

    /// 換算成什麼（nil＝不換算）
    var rewardKind: CardRewardKind? { CardRewardKind(rawValue: kind) }

    /// 畫面上的單位字
    var unitText: String {
        let u = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        if !u.isEmpty { return u }
        return rewardKind?.defaultUnit ?? "點"
    }

    /// 有在用（種類認得、一般比例 > 0）
    var isActive: Bool {
        guard rewardKind != nil, let r = rate else { return false }
        return r > 0
    }
}

extension CardRewardRule {
    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, kind, unit, rate, overseasRate, excluded, valuePerUnit, bankUnits, bankAsOf, updatedAt
    }
    static let knownKeys: Set<String> = Set(CodingKeys.allCases.map { $0.rawValue })

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)          // 解不開＝這一筆丟掉（lossyDecodeArray 逐筆）
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? ""
        unit = (try? c.decodeIfPresent(String.self, forKey: .unit)) ?? ""
        rate = try? c.decodeIfPresent(Double.self, forKey: .rate)
        overseasRate = try? c.decodeIfPresent(Double.self, forKey: .overseasRate)
        excluded = (try? c.decodeIfPresent([String].self, forKey: .excluded)) ?? []
        valuePerUnit = try? c.decodeIfPresent(Double.self, forKey: .valuePerUnit)
        bankUnits = try? c.decodeIfPresent(Double.self, forKey: .bankUnits)
        bankAsOf = try? c.decodeIfPresent(Date.self, forKey: .bankAsOf)
        updatedAt = try? c.decodeIfPresent(Date.self, forKey: .updatedAt)
        extra = CompetencyCoding.readExtra(decoder, known: Self.knownKeys)
    }

    func encode(to encoder: Encoder) throws {
        try CompetencyCoding.writeExtra(extra, encoder, known: Self.knownKeys)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(unit, forKey: .unit)
        try c.encodeIfPresent(rate, forKey: .rate)
        try c.encodeIfPresent(overseasRate, forKey: .overseasRate)
        try c.encode(excluded, forKey: .excluded)
        try c.encodeIfPresent(valuePerUnit, forKey: .valuePerUnit)
        try c.encodeIfPresent(bankUnits, forKey: .bankUnits)
        try c.encodeIfPresent(bankAsOf, forKey: .bankAsOf)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
    }

    /// 照 id 合併：同一張卡取 updatedAt 新的（一樣新留 mine；〔不換算了〕的墓碑比舊的那份新就贏）；只有一邊有就留著
    static func merged(_ mine: [CardRewardRule], _ other: [CardRewardRule]) -> [CardRewardRule] {
        CompetencyCoding.mergeList(mine, other, key: { $0.id }, stamp: { $0.updatedAt ?? .distantPast }) ?? []
    }
}

// MARK: - 算

/// 一筆刷卡（卡片頁 build 時從 WealthFacts.Card.entries 抽出來；台幣）
struct CardSpendItem: Equatable {
    let date: Date
    let amount: Double
    /// 卡片頁刷卡那一列的分類字（WealthCardText.categoryName）
    let category: String
    /// 記帳時幣別不是台幣
    let foreign: Bool
}

/// 卡片頁交給「累積刷卡」那一區的（build 時抽一次；body 只算加總）
struct CardSpendInput: Equatable {
    var items: [CardSpendItem] = []
    /// 年費（沒填或 0＝nil）
    var annualFee: Double? = nil
    /// 卡名（換算表單猜種類用：名字有「航空」「哩」就先選哩程）
    var cardName: String = ""
    /// 財富頁右上的眼睛遮住
    var masked: Bool = false

    /// 這張卡刷過的分類（照刷的金額大到小；「不算回饋的分類」那一排用）
    var categories: [String] {
        var sum: [String: Double] = [:]
        for i in items { sum[i.category, default: 0] += i.amount }
        return sum.keys.sorted { a, b in
            let x = sum[a] ?? 0
            let y = sum[b] ?? 0
            if x != y { return x > y }
            return a < b
        }
    }
}

/// 看哪一段
enum CardSpendPeriod: String, CaseIterable, Identifiable {
    case all, year, last12

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部"
        case .year: return "今年"
        case .last12: return "近 12 個月"
        }
    }
}

/// 一段的結果
struct CardSpendSummary: Equatable {
    /// 刷了多少（台幣；退款是負的、照算）
    var total: Double = 0
    var count: Int = 0
    /// 這一段第一筆的日子
    var first: Date? = nil
    /// 平均每月（第一筆那天到今天；不滿一個月當一個月）
    var monthlyAverage: Double = 0
    /// 估的回饋（沒設換算＝nil）。「全部」有填銀行的數字時＝銀行的＋那天以後估的
    var units: Double? = nil
    /// 「全部」有填銀行的數字：銀行帳上的、那天以後估的、App 估到那天的（對照差多少）
    var bankUnits: Double? = nil
    var bankAsOf: Date? = nil
    var afterBank: Double? = nil
    var estimateAtBank: Double? = nil
}

enum CardRewardMath {
    /// 一筆刷卡估多少（不算的分類＝0；外幣刷卡有另外的比例就用那個）
    static func units(of item: CardSpendItem, rule: CardRewardRule) -> Double {
        guard let kind = rule.rewardKind, !rule.excluded.contains(item.category) else { return 0 }
        var r: Double? = rule.rate
        if item.foreign, let o = rule.overseasRate, o > 0 { r = o }
        guard let rate = r, rate > 0 else { return 0 }
        switch kind {
        case .miles, .points: return item.amount / rate
        case .cashback: return item.amount * rate / 100
        }
    }

    /// 這一段從哪天起（nil＝全部）
    static func start(of period: CardSpendPeriod, today: Date) -> Date? {
        let cal = WealthCal.calendar
        switch period {
        case .all:
            return nil
        case .year:
            var comps = cal.dateComponents([.year], from: today)
            comps.month = 1
            comps.day = 1
            return cal.date(from: comps).map { cal.startOfDay(for: $0) }
        case .last12:
            return WealthCal.addDays(1, to: WealthCal.addMonths(-12, to: WealthCal.day(today)))
        }
    }

    static func summary(input: CardSpendInput, rule: CardRewardRule?, period: CardSpendPeriod, today: Date) -> CardSpendSummary {
        let end: Date = WealthCal.day(today)
        let from: Date? = start(of: period, today: today)
        let items: [CardSpendItem] = input.items.filter { i in
            let d = WealthCal.day(i.date)
            if d > end { return false }
            if let f = from, d < f { return false }
            return true
        }
        var s = CardSpendSummary()
        s.count = items.count
        s.total = items.reduce(0.0) { $0 + $1.amount }
        s.first = items.map { WealthCal.day($0.date) }.min()
        // 平均每月從哪天起算：全部＝第一筆那天；今年、近 12 個月＝這一段第一天（這張卡在這一段以前就刷過的話；
        // 不然季節才刷的卡，今年只有 10–12 月刷，會被除成 3 個月、平均灌大好幾倍；審查 12/27）
        let firstEver: Date? = input.items.map { WealthCal.day($0.date) }.filter { $0 <= end }.min()
        var avgFrom: Date? = s.first
        if let f = from, let fe = firstEver, s.first != nil { avgFrom = Swift.max(f, fe) }
        if let f = avgFrom {
            let days = Double(Swift.max(1, WealthCal.days(from: f, to: end) + 1))
            let months = Swift.max(1.0, days / 30.4375)
            s.monthlyAverage = s.total / months
        }
        guard let r = rule, r.isActive else { return s }
        let estimated: Double = items.reduce(0.0) { $0 + units(of: $1, rule: r) }
        s.units = estimated
        if period == .all, let bank = r.bankUnits, bank >= 0, let asOf = r.bankAsOf {
            let cut = WealthCal.day(asOf)
            let before = items.filter { WealthCal.day($0.date) <= cut }.reduce(0.0) { $0 + units(of: $1, rule: r) }
            let after = items.filter { WealthCal.day($0.date) > cut }.reduce(0.0) { $0 + units(of: $1, rule: r) }
            s.bankUnits = bank
            s.bankAsOf = cut
            s.afterBank = after
            s.estimateAtBank = before
            s.units = bank + after
        }
        return s
    }

    /// 差多少以內才給〔照銀行的數字調整比例〕（%）：差一點點多半是銀行逐筆捨去零頭、比例小數；差很多多半是銀行的數字含
    /// App 沒記到的刷卡（開卡比記帳早）、換過的、加碼活動，那不是比例錯，一鍵調整會把比例調到離譜（審查 12/27）
    static let adjustLimitPercent: Double = 20

    /// App 估到銀行那天的，比銀行帳上的多（正）或少（負）幾 %（銀行是 0 或算不出來＝nil）
    static func bankDiffPercent(estimate: Double, bank: Double) -> Double? {
        guard bank > 0.5, estimate.isFinite else { return nil }
        return (estimate - bank) / bank * 100
    }

    /// 照銀行的數字調整比例：App 估到那天的跟銀行帳上的一樣（一般、外幣兩個比例一起等比例調；四捨五入到小數兩位）。
    /// 算不出來（銀行是 0、估的是 0、沒設比例）＝nil
    static func adjusted(_ rule: CardRewardRule, estimate: Double, bank: Double) -> CardRewardRule? {
        guard let kind = rule.rewardKind, bank > 0.5, estimate > 0.5, let base = rule.rate, base > 0 else { return nil }
        let f = estimate / bank
        func fix(_ v: Double) -> Double {
            let n: Double
            switch kind {
            case .miles, .points: n = v * f
            case .cashback: n = v / f
            }
            return (n * 100).rounded() / 100
        }
        var out = rule
        out.rate = fix(base)
        if let o = rule.overseasRate, o > 0 { out.overseasRate = fix(o) }
        guard let nr = out.rate, nr > 0 else { return nil }
        return out
    }

    /// 卡名猜種類（表單第一次打開、還沒設換算時的橫幅）：有「航空」「哩」「里程」「萬里通」「mile」就是哩程；
    /// 有「現金回饋」「回饋」是現金回饋；不然紅利點數。「國泰」不算（國泰世華的卡大多不是航空卡；國泰航空的有「航空」）
    static func guessKind(cardName: String) -> CardRewardKind {
        let n = cardName.lowercased()
        for k in ["航空", "哩", "里程", "萬里通", "mile", "airline", "華航", "長榮", "星宇"] where n.contains(k) {
            return .miles
        }
        if n.contains("現金回饋") || n.contains("回饋") || n.contains("cash") { return .cashback }
        return .points
    }

    /// 「12,345」（小數捨去：銀行給的哩數、點數都是整數）
    static func unitsText(_ v: Double) -> String {
        WealthFormat.grouped(v < 0 ? -(-v).rounded(.down) : v.rounded(.down), decimals: 0)
    }

    /// 表單欄位的字：最多小數 6 位、去尾 0（打開表單再存一次不會把 0.425 變成 0.43；審查 12/27）
    static func fieldText(_ v: Double) -> String {
        var s = String(format: "%.6f", v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }

    /// 比例的字：「20」「18.5」（去尾 0）
    static func rateText(_ v: Double) -> String {
        var s = String(format: "%.2f", v)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }

    /// 怎麼算的一行：「每 NT$20 得 1 哩・外幣每 NT$15・不算：稅費、保險」「回饋 1.5%・外幣 3%」
    static func ruleLine(_ rule: CardRewardRule) -> String {
        guard let kind = rule.rewardKind, let r = rule.rate, r > 0 else { return "" }
        var parts: [String] = []
        switch kind {
        case .miles, .points:
            parts.append("每 NT$" + rateText(r) + " 得 1 " + rule.unitText)
            if let o = rule.overseasRate, o > 0 { parts.append("外幣每 NT$" + rateText(o)) }
        case .cashback:
            parts.append("回饋 " + rateText(r) + "%")
            if let o = rule.overseasRate, o > 0 { parts.append("外幣 " + rateText(o) + "%") }
        }
        if !rule.excluded.isEmpty {
            parts.append("不算：" + rule.excluded.joined(separator: "、"))
        }
        return parts.joined(separator: "・")
    }
}

// MARK: - 讀、寫（LifeStore 的 cardRewards；存檔、同步走 LifeStore 本來的那一條）

extension LifeStore {
    /// 這張卡的換算規則（〔不換算了〕的墓碑也回；畫面用 isActive 判斷）
    func cardReward(_ cardId: UUID) -> CardRewardRule? {
        cardRewards.last(where: { $0.id == cardId })
    }

    /// 存一張卡的換算規則（表單〔儲存〕）。跟存著的一樣（不看 updatedAt）就不寫、不推同步
    func saveCardReward(_ rule: CardRewardRule, now: Date = Date()) {
        var r = rule
        var list: [CardRewardRule] = cardRewards
        if let i = list.lastIndex(where: { $0.id == rule.id }) {
            var old = list[i]
            old.updatedAt = nil
            r.updatedAt = nil
            r.extra = list[i].extra
            if old == r { return }
            r.updatedAt = now
            list[i] = r
        } else {
            r.updatedAt = now
            list.append(r)
        }
        cardRewards = list
    }

    /// 〔不換算了〕：改成墓碑（kind 空字串、新的 updatedAt）；另一台的舊那份同步過來不會長回來
    func removeCardReward(_ cardId: UUID, now: Date = Date()) {
        guard let i = cardRewards.lastIndex(where: { $0.id == cardId }), !cardRewards[i].kind.isEmpty else { return }
        var list: [CardRewardRule] = cardRewards
        let extra = list[i].extra
        list[i] = CardRewardRule(id: cardId, kind: "", updatedAt: now, extra: extra)
        cardRewards = list
    }
}
