import SwiftUI
import Charts
import UIKit

// MARK: - 評分權重（進階設定可調）

/// 部屬評分的加減分權重：進階設定 → 評分權重 可調整，未調整時用出廠值。
/// 存 UserDefaults（key 與 ScoreWeightSettingsView 的 @AppStorage 共用）——
/// Subordinate 的評分函式在模型層拿不到 store／environment，直接讀 UserDefaults。
/// 全部存「幅度」（正整數），扣分項套用時取負。
enum ScoreWeights {
    static func intValue(_ key: String, _ def: Int) -> Int {
        UserDefaults.standard.object(forKey: key) == nil
            ? def : UserDefaults.standard.integer(forKey: key)
    }
    // 潛力（記錄式）
    static var potBase: Int       { intValue("score_pot_base", 80) }
    static var potPro: Int        { intValue("score_pot_pro", 2) }
    static var potCon: Int        { intValue("score_pot_con", 2) }
    static var potAch: Int        { intValue("score_pot_ach", 3) }
    static var potImp: Int        { intValue("score_pot_imp", 1) }
    static var potFault: Int      { intValue("score_pot_fault", 3) }
    static var potMissMinor: Int  { intValue("score_pot_miss_minor", 1) }
    static var potMissNormal: Int { intValue("score_pot_miss_normal", 2) }
    static var potMissSevere: Int { intValue("score_pot_miss_severe", 4) }
    // 主動性（日常）
    static var actBase: Int       { intValue("score_act_base", 60) }
    static var actTask: Int       { intValue("score_act_task", 3) }
    static var actItem: Int       { intValue("score_act_item", 1) }
    /// [v25.334] 會議掛名基本分：每掛名一場會議（負責人）固定加這個分數
    static var actMeetingOwner: Int { intValue("score_act_meeting_owner", 1) }
    static var actReport: Int     { intValue("score_act_report", 3) }
    static var actMention: Int    { intValue("score_act_mention", 2) }
    static var actSideRole: Int   { intValue("score_act_side_role", 3) }
    static var actLeavePer8h: Int { intValue("score_act_leave_per8h", 2) }
    /// 逾期 Offset：每一項逾期未完成（任務＋報告）固定扣 X 分。
    /// 預設 0＝不扣（維持既有行為）；設了之後逾期的影響一目了然，不用另外算。
    static var actOverdue: Int    { intValue("score_act_overdue", 0) }
    /// [v25.708] 我的行事曆的事務、會議連到部屬任務／會議：每連著一件，那一件現在的負責人加這個分數（同一件被好幾筆連著只算一次）
    static var actCalendarLink: Int { intValue("score_act_calendar_link", 1) }
}

// MARK: - [v25.674] 評分年度

/// 部屬評分照年度算（使用者 12/11：「2027 年的分數應該要重新計算」——去年常常 MO、缺失的人，今年沒有就不該還被扣）。
/// 每年 1/1 起潛力、主動性都從基礎分重新開始；以前的年度隨時切回去看（紀錄都還在，只是不算進別的年度）。
///
/// 每一筆歸到哪一年：
/// ・紀錄（優點、缺點、成就、進步、缺失、疏失、請假）：紀錄日期
/// ・完成的任務：完成時間（舊資料沒有完成時間 → 截止日 → 建立那天）；完成的報告：完成時間（沒有 → 報告日）
/// ・應做未作為（缺失）的任務：任務日期（事情發生那天；12/20 記的缺失隔年 1/5 才結案，扣分照樣算在 12/20 那一年）
/// ・完成的議程項目：完成時間（沒有 → 截止日 → 那一場開會那天）；完成的兼任待辦：完成時間（沒有 → 截止日；都沒有就不算進任何一年）
/// ・逾期：截止日（報告看報告日）；交出去時已逾期的：原本的截止日
/// ・會議掛名：那一年有開（週期會議看那一年有沒有沒取消的場次）
/// ・被標註：那一項的日期（同上；會議的備註看那一年有沒有開，議程項目看項目自己的日期）
/// 年份一律用西曆、手機現在的時區（手機設成民國曆也一樣是 2027；出國換時區也跟著換）。
enum ScoreYear {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone.autoupdatingCurrent   // 跟 OrgMovePlan.calendar 一樣：手機換時區就跟著換
        return c
    }()
    static var current: Int { calendar.component(.year, from: Date()) }
    static func of(_ d: Date) -> Int { calendar.component(.year, from: d) }
    static func contains(_ d: Date, _ year: Int) -> Bool { of(d) == year }

    /// [v25.708] 我的行事曆一筆事件在 year 那一年有沒有發生（行事曆連結加分用）：不重複＝開始那天在那一年；
    /// 重複＝那一年裡真的有一次（照 occurs(on:) 一天一天看，最多看一年；只有連著部屬的事件才會問）
    static func eventActive(_ e: PersonalEvent, in year: Int) -> Bool {
        if e.recurrence == .none { return contains(e.date, year) }
        let b = bounds(year)
        let first = max(b.start, calendar.startOfDay(for: e.date))
        var last = b.end
        if let end = e.recurrenceEndDate, let after = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end)) {
            last = min(last, after)
        }
        var day = first
        while day < last {
            if e.occurs(on: day, calendar: calendar) { return true }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return false
    }
    /// 那一年的 1/1 00:00 到隔年 1/1 00:00
    static func bounds(_ year: Int) -> (start: Date, end: Date) {
        let s: Date = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date.distantPast
        let e: Date = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? Date.distantFuture
        return (s, e)
    }
    /// 績效互評的年度是用手機目前的曆法算的（民國曆是 115）：換成西元年。
    /// 帶上現在的紀元（農曆這種六十年一輪的曆法，沒給紀元會算到很久以前）
    static func gregorian(fromCurrent y: Int) -> Int {
        let cal = Calendar.current
        let era = cal.component(.era, from: Date())
        guard let d = cal.date(from: DateComponents(era: era, year: y, month: 7, day: 1)) else { return y }
        return of(d)
    }
    static func taskDate(_ t: SubordinateTask) -> Date { t.completedAt ?? t.dueDate ?? t.date }
    /// 任務算分歸哪一年：應做未作為（缺失）看任務日期（事情發生那天，不是結案那天），其他看 taskDate
    static func scoreDate(_ t: SubordinateTask) -> Date { t.isDereliction ? t.date : taskDate(t) }
    static func reportDate(_ r: WeeklyReport) -> Date { r.completedAt ?? r.date }
    /// 議程項目：完成時間（沒有 → 截止日 → 那一場開會那天；週期會議的每一場各有各的日子）
    static func itemDate(_ c: SubordinateMeeting.ItemContext) -> Date { c.item.completedAt ?? c.item.dueDate ?? c.sessionDate }
    static func sideRoleDate(_ t: SideRoleTask) -> Date? { t.completedAt ?? t.dueDate }

    /// 可以選的年份：今年＋這些人的紀錄、任務、報告、會議出現過的年份（新到舊）。
    /// 明年的不列（明年 1 月截止的任務、排好的會議不會讓 12 月就出現〔2027 年〕）
    static func years(in subs: [Subordinate]) -> [Int] {
        var ys = Set<Int>([current])
        for m in subs {
            for r in m.records { ys.insert(of(r.date)) }
            for t in m.tasks { ys.insert(of(scoreDate(t))) }
            for r in m.weeklyReports { ys.insert(of(reportDate(r))) }
            for mt in m.meetings { ys.insert(of(mt.date)) }
        }
        let now: Int = current
        return ys.filter { $0 <= now }.sorted(by: >)
    }

    /// 一月、而且看的是今年：大家剛從基礎分重新開始，一兩筆就會讓分數、顏色動（列表、人才矩陣寫一行說明，免得以為資料不見）
    static var freshYear: Bool { calendar.component(.month, from: Date()) == 1 }
}

/// [v25.674] 現在看哪一年的分數（部屬列表、人才矩陣、部屬卡片、匯出共用同一個選擇）。
/// 不存檔：每次打開 App 都從今年開始；跨年那天沒有特別選過的話自動換成新的一年
final class ScoreYearStore: ObservableObject {
    static let shared = ScoreYearStore()
    /// nil＝跟著今年走
    @Published var picked: Int?
    var year: Int { picked ?? ScoreYear.current }
    func pick(_ y: Int) { picked = (y == ScoreYear.current) ? nil : y }
    /// 正在看以前的年度（年份膠囊改成橘色，免得以為是今年的分數）
    var isPast: Bool { year != ScoreYear.current }
    /// 一月、看今年（見 ScoreYear.freshYear）
    var isFreshYear: Bool { picked == nil && ScoreYear.freshYear }
}

/// [v25.674]「評分 2026 年 ▾」：換看哪一年的分數。onHero＝放在漸層看板上（白字）
struct ScoreYearMenu: View {
    @ObservedObject private var store = ScoreYearStore.shared
    let years: [Int]
    var onHero: Bool = false

    static func text(_ y: Int) -> String {
        y == ScoreYear.current ? String(y) + " 年（今年）" : String(y) + " 年"
    }

    /// 選單裡的年份（現在看的那一年一定在裡面：例如在列表選了別人才有的年份）
    private var shown: [Int] { Array(Set(years + [store.year])).sorted(by: >) }

    var body: some View {
        Menu {
            ForEach(shown, id: \.self) { y in
                Button { store.pick(y) } label: {
                    if y == store.year { Label(Self.text(y), systemImage: "checkmark") } else { Text(Self.text(y)) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "calendar")
                    .font(.system(size: 9, weight: .semibold))
                Text("評分 " + String(store.year) + " 年")
                    .font(.system(size: 10, weight: .semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(labelBackground)
            .foregroundStyle(onHero ? Color.white : (store.isPast ? Color.orange : Color.indigo))
            .clipShape(Capsule())
        }
        .accessibilityLabel("評分年度：" + Self.text(store.year))
    }

    /// 看以前的年度：橘底（一眼看得出不是今年的分數）
    private var labelBackground: Color {
        if store.isPast { return Color.orange.opacity(onHero ? 0.85 : 0.18) }
        return onHero ? Color.white.opacity(0.20) : Color.indigo.opacity(0.12)
    }
}

/// [v25.674] 年度膠囊（人才矩陣、統計圖表共用；點了換整個部屬評分看的年度）
struct ScoreYearCapsules: View {
    @ObservedObject private var store = ScoreYearStore.shared
    let years: [Int]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Text("評分年度")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(Array(Set(years + [store.year])).sorted(by: >), id: \.self) { y in
                    Button {
                        store.pick(y)
                    } label: {
                        Text(String(y))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(y == store.year ? (store.isPast ? Color.orange : Color.indigo) : Color(.secondarySystemBackground))
                            .foregroundStyle(y == store.year ? Color.white : Color.primary)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ScoreYearMenu.text(y))
                }
            }
            .padding(.horizontal)
        }
    }
}

extension SubordinateMeeting {
    /// [v25.674] 這一年有沒有開：不重複的看開會那天；週期會議看那一年有沒有沒取消的場次（臨時加開的也算）
    func heldIn(year: Int) -> Bool {
        if rule == nil, ScoreYear.contains(date, year) { return true }
        let b = ScoreYear.bounds(year)
        if date >= b.end && occurrences.isEmpty { return false }   // 那一年之後才開始
        // 「重複到 2030/12/31」的週期會議只展開到那一年底（不然每次都從頭走到 2030）；
        // 範圍外改過期的場次 expandedOccurrences 照樣會補回來，結果一樣
        var m = self
        if var r = m.rule, let e = r.endDate, e > b.end {
            r.endDate = b.end
            m.rule = r
        }
        return m.expandedOccurrences(from: b.start, horizon: b.end).contains { o in
            !o.isCancelled && o.date >= b.start && o.date < b.end
        }
    }
}

// MARK: - 部屬評分（潛力 / 主動性）

extension Subordinate {
    /// 潛力分數（記錄式評分；與部屬列表的評分一致）：
    /// 基礎 80，優點/成就/進步加分，缺點/缺失/疏失扣分。請假不計入（已反映在主動性）。
    ///
    /// ⚠️ **沒有 100 分上限**（使用者要求，v25.230）。原本夾在 0~100，
    ///    表現特別突出的人一旦頂到 100 就再也看不出差異——同樣是 100 分，
    ///    可能是剛好達標，也可能是超標三倍。散布圖的座標軸走 domain()
    ///    依實際最大最小值自動縮放，scoreColor 的 `case 90...` 也是開放區間，
    ///    所以破百不會撐破任何畫面。下限仍保留 0。
    ///
    /// [v25.674] 只算 year 那一年的紀錄（ScoreYear：每年 1/1 從基礎分重新開始）
    func potentialScore(year: Int) -> Int {
        // 權重走 ScoreWeights（進階設定可調；未調整＝出廠值 80／+2／-2／+3／+1／-3／-1/-2/-4）
        var score = Double(ScoreWeights.potBase)
        for rec in records where ScoreYear.contains(rec.date, year) {
            switch rec.type {
            case .pro:         score += Double(ScoreWeights.potPro)
            case .con:         score -= Double(ScoreWeights.potCon)
            case .achievement: score += Double(ScoreWeights.potAch)
            case .improvement: score += Double(ScoreWeights.potImp)
            case .fault:       score -= Double(ScoreWeights.potFault)
            case .missOperation:
                switch rec.severity {
                case .minor:  score -= Double(ScoreWeights.potMissMinor)
                case .normal: score -= Double(ScoreWeights.potMissNormal)
                case .severe: score -= Double(ScoreWeights.potMissSevere)
                case .none:   score -= Double(ScoreWeights.potMissNormal)
                }
            case .leave:
                break   // 請假不計入潛力（已反映在主動性）
            }
        }
        return max(0, Int(score.rounded()))
    }

    /// 逾期件數（逾期 Offset 用）。
    /// [v25.302 使用者指定] 一旦逾期，扣分就**定案**——事後補完成不會拿回逾期扣分
    ///（逾期任務補打勾＝完成 +3、逾期 -3，淨 0 分），所以計數包含兩種：
    /// ・逾期未完成：截止日已過、還沒完成
    /// ・逾期才完成：完成時間晚於截止日（舊資料沒記完成時間的從寬不計）
    /// 任務需未連兼任（連結的那份由兼任側計）；報告以報告日為截止。
    /// [v25.589 轉組織 v0b] 再加「交出去時已逾期、扣分留在這位」的件數（overdueHandedCount；judge §13 第 2 題）。
    /// 只改這一處：列表、人才矩陣、明細頁、圖表同一個數。
    var overdueOpenCount: Int {
        let own = overdueOwnIds
        return own.count + Self.handedOverdueExtra(personId: id, own: own)
    }

    /// [v25.674] 那一年到期的逾期件數（評分用）：任務看截止日、報告看報告日、交出去時已逾期的看原本的截止日
    func overdueCount(year: Int) -> Int {
        overdueOwnIds(year: year).count + overdueHandedCount(year: year)
    }

    /// 自己身上照算逾期的任務、週報 id（原本 overdueOpenCount 的兩段，原封不動）
    /// [v25.590 轉組織 v1a-1] 交接單上待分派、還沒分好的機台：交接之後才到期的警報任務不算這位（人已經調走、機台還沒分；
    /// judge §2.6 pendingEquipment、§3.3、第 5 題）。分好時跟著搬、截止改成分好那天＋3 天（LifeStore.resolveOrgMovePending）
    private var overdueOwnIds: Set<UUID> { overdueOwnIds(year: nil) }

    /// year：只算那一年到期的（任務看截止日、報告看報告日）；nil＝全部
    private func overdueOwnIds(year: Int?) -> Set<UUID> {
        let now = Date()
        let pendingEq: [UUID: Date] = OrgMoveIndex.pendingEquipment[id] ?? [:]
        // [v25.597 轉組織 v4] 留停那一段到期的不算逾期；〔暫停〕的週報這段期間到期的不算（judge §7 v4「留停不算請假、不扣分」）。
        // 沒有暫時離開的人不查（快的那條路）。要退回這一件：刪 hasLeave／hasPaused 與下面兩個 if
        let hasLeave: Bool = OrgMoveIndex.away[id] != nil
        let hasPaused: Bool = !OrgMoveIndex.pausedReports.isEmpty
        let pid = id
        let t = tasks.filter { t in
            guard t.sideRoleLink == nil, let due = t.dueDate else { return false }
            if let y = year, !ScoreYear.contains(due, y) { return false }
            if let eid = t.equipmentLink?.equipmentId, let handed = pendingEq[eid], due >= handed { return false }
            if hasLeave, OrgMoveIndex.onLeave(pid, dayKey: OrgMovePlan.dayKey(due)) { return false }
            if t.isCompleted {
                guard let done = t.completedAt else { return false }
                return done > due
            }
            return due < now
        }.map(\.id)
        let r = weeklyReports.filter { r in
            if let y = year, !ScoreYear.contains(r.date, y) { return false }
            if hasLeave || hasPaused {
                let k = OrgMovePlan.dayKey(r.date)
                if hasPaused, OrgMoveIndex.reportPaused(r.id, dayKey: k) { return false }
                if hasLeave, OrgMoveIndex.onLeave(pid, dayKey: k) { return false }
            }
            if r.isCompleted {
                guard let done = r.completedAt else { return false }
                return done > r.date
            }
            return r.date < now
        }.map(\.id)
        return Set(t).union(r)
    }

    /// [v25.597 轉組織 v4] 算請假扣分的那幾筆：留停那一段（生效日～回來那天前一天）的請假不算（judge §7 v4；主動性不被扣到 0）
    private var scoredLeaveRecords: [SubordinateRecord] {
        let leaves = records.filter { $0.type == .leave && !($0.leaveType?.isScoreExempt ?? false) }
        guard OrgMoveIndex.away[id] != nil else { return leaves }
        let pid = id
        return leaves.filter { !OrgMoveIndex.onLeave(pid, dayKey: OrgMovePlan.dayKey($0.date)) }
    }

    /// [v25.589 轉組織 v0b] 交出去時已逾期、扣分留在這位的件數（OrgHandoffIndex，查 life_org_handoffs_v1 那一包）：
    /// 記在這位名下、而且這位身上現在沒有照算逾期的那幾筆——還沒更新的 iPad 把任務存回這位身上、陣列那邊已經算到了，
    /// 就不重複扣（judge §1.4-8）。例（逾期 Offset 2）：王小明 T1（10/20 截止）10/28 交給陳怡君 → 王小明照樣 2 件（T1、T4）191、
    /// 陳怡君 0 件（新截止 11/4）172；舊 iPad 把 T1 存回王小明身上 → 王小明照樣 2 件。
    var overdueHandedCount: Int {
        Self.handedOverdueExtra(personId: id, own: overdueOwnIds)
    }

    /// [v25.674] 交出去時已逾期、原本截止在 year 那一年的件數（不跟自己身上的重複算）
    func overdueHandedCount(year: Int) -> Int {
        handedOverdueIds(year: year).count
    }

    private func handedOverdueIds(year: Int) -> Set<UUID> {
        guard let handed = OrgHandoffIndex.overdueIds[id], !handed.isEmpty else { return [] }
        let years: [UUID: Int] = OrgHandoffIndex.dueYear[id] ?? [:]
        return handed.subtracting(overdueOwnIds).filter { (years[$0] ?? ScoreYear.current) == year }
    }

    /// [v25.590 轉組織 v1a-1] 「（E-03 腔體漏率改善 → 陳怡君）」；兩件以上「（E-03 腔體漏率改善 → 陳怡君 等 2 件）」（只在 App 的明細裡）
    private func handedOverdueDetail(year: Int) -> String {
        let ids = handedOverdueIds(year: year)
        guard !ids.isEmpty else { return "" }
        let names = OrgHandoffIndex.labels[id] ?? [:]
        let shown: [String] = ids.compactMap { names[$0] }.sorted()
        guard let first = shown.first else { return "" }
        return ids.count > 1 ? "（\(first) 等 \(ids.count) 件）" : "（\(first)）"
    }

    private static func handedOverdueExtra(personId: UUID, own: Set<UUID>) -> Int {
        guard let handed = OrgHandoffIndex.overdueIds[personId], !handed.isEmpty else { return 0 }
        return handed.subtracting(own).count
    }

    /// 主動性分數（日常）：完成任務 / 完成會議議程項目 / 報告加分、被標註加分，請假時數扣分。
    /// 與潛力分數一樣**沒有 100 分上限**（見上方說明），下限仍為 0。
    /// mentionedCount = 此人被其他項目 @ 標註的項目數（由 LifeStore 計算後傳入）。
    /// sideRoleDone = 此人在兼任職務裡完成的待辦數（由 LifeStore.sideRoleTaskCounts() 傳入）——
    ///   兼任職務是本職以外的實際工作量，完成的事該和本職任務同權重計分（每項 +3）。
    ///
    /// ⚠️ sideRoleDone **刻意不給預設值**。給了預設值，任何忘記傳的呼叫點都會靜默算成 0，
    ///    同一個人在列表、人才矩陣、明細頁就會顯示三個不同的分數，而且完全不會編譯錯。
    ///    設成必填的話漏掉就編不過——這裡寧可編譯失敗。
    /// itemDone = 此人名下的已完成議程項目數（由 LifeStore.meetingItemCredits() 傳入）——
    ///   [v25.334] 議程項目的分數看「項目指派給誰」：有指派部屬就計給該部屬（多人各計一次），
    ///   沒指派才計給會議掛名的負責人；掛名本身另有每場固定的基本分（actMeetingOwner）。
    ///   與 sideRoleDone 一樣刻意不給預設值：漏傳會靜默算成 0。
    /// [v25.674] 只算 year 那一年的（ScoreYear）；mentionedCount、sideRoleDone、itemDone 也要是那一年的（LifeStore.makeScoreContext(year:)）
    /// heldMeetings：那一年掛名的會議場數（ScoreContext 整批算好一次傳進來，週期會議不用每次重新展開）；nil＝這裡自己算
    /// [v25.708] calendarLinked：那一年被我的行事曆連著的任務、會議件數（LifeStore.calendarLinkCredits；同 sideRoleDone 刻意不給預設值）
    func proactivityScore(year: Int, mentionedCount: Int = 0, sideRoleDone: Int, itemDone: Int, calendarLinked: Int,
                          heldMeetings: Int? = nil) -> Int {
        // 連到兼任待辦的紀錄跳過：那是「同一件事的另一面」，已由 sideRoleDone
        // 以 +3 計過一次。不跳的話同一件事會被計兩次分（本職 +3／+1 再加兼任 +3）。
        // [v25.294] 任務可帶自訂分數（可正可負）；沒自訂的跟隨全域權重
        // [v25.674] 缺失（應做未作為）算在事情發生那一年（ScoreYear.scoreDate），不是結案那一年
        let taskPoints = tasks.filter { $0.isCompleted && $0.sideRoleLink == nil && ScoreYear.contains(ScoreYear.scoreDate($0), year) }
            .reduce(0) { $0 + ($1.customScore ?? ScoreWeights.actTask) }
        let completedItems = itemDone
        let ownedMeetings = heldMeetings ?? meetings.filter { $0.heldIn(year: year) }.count
        let completedReports = weeklyReports.filter { $0.isCompleted && ScoreYear.contains(ScoreYear.reportDate($0), year) }.count
        // 喪假／公假／病假為非個人意願的假別，不列入扣分（LeaveType.isScoreExempt）
        // [v25.597 轉組織 v4] 留停那一段的請假不算（scoredLeaveRecords）。要退回這一件：改回
        // `records.filter { $0.type == .leave && !($0.leaveType?.isScoreExempt ?? false) }.reduce(…)`
        let leaveHours = scoredLeaveRecords.filter { ScoreYear.contains($0.date, year) }.reduce(0.0) { $0 + ($1.leaveHours ?? 8) }
        // 權重走 ScoreWeights（進階設定可調；出廠值同原本：60／+3／+1／+3／+2／+3／每 8h -2）
        var score = Double(ScoreWeights.actBase)
        score += Double(taskPoints)                                  // 完成任務（含每題自訂分）
        score += Double(ownedMeetings * ScoreWeights.actMeetingOwner) // 每掛名一場會議的基本分
        score += Double(completedItems * ScoreWeights.actItem)       // 每完成一個議程項目（看指派給誰；顆粒最小，權重刻意壓低）
        score += Double(completedReports * ScoreWeights.actReport)   // 每完成一份報告
        score += Double(mentionedCount * ScoreWeights.actMention)    // 每被標註一項
        score += Double(sideRoleDone * ScoreWeights.actSideRole)     // 每完成一項兼任待辦（與本職任務同權重）
        score += Double(calendarLinked * ScoreWeights.actCalendarLink) // [v25.708] 每一件被我的行事曆連著的任務、會議
        score -= leaveHours / 8 * Double(ScoreWeights.actLeavePer8h) // 每請假 8 小時
        // 逾期 Offset：每項逾期未完成固定扣 X 分（預設 0＝不扣）；[v25.674] 只算那一年到期的
        score -= Double(overdueCount(year: year) * ScoreWeights.actOverdue)
        return max(0, Int(score.rounded()))
    }

    /// 綜合分數＝潛力與主動性的平均（部屬列表左側顯示用）
    func overallScore(year: Int, mentionedCount: Int = 0, sideRoleDone: Int, itemDone: Int, calendarLinked: Int,
                      heldMeetings: Int? = nil) -> Int {
        Int(((Double(potentialScore(year: year))
              + Double(proactivityScore(year: year, mentionedCount: mentionedCount, sideRoleDone: sideRoleDone, itemDone: itemDone,
                                        calendarLinked: calendarLinked, heldMeetings: heldMeetings)))
             / 2).rounded())
    }

    /// 潛力評分的計算明細（分組條目 + 加減分）
    func potentialBreakdown(year: Int) -> [(label: String, points: Int)] {
        var items: [(String, Int)] = [("基礎分", ScoreWeights.potBase)]
        var pro = 0, con = 0, ach = 0, imp = 0, fault = 0
        var mMinor = 0, mNormal = 0, mSevere = 0
        for r in records where ScoreYear.contains(r.date, year) {
            switch r.type {
            case .pro:         pro += 1
            case .con:         con += 1
            case .achievement: ach += 1
            case .improvement: imp += 1
            case .fault:       fault += 1
            case .missOperation:
                switch r.severity {
                case .minor:  mMinor += 1
                case .severe: mSevere += 1
                default:      mNormal += 1
                }
            case .leave:       break   // 不計入潛力
            }
        }
        if ach > 0   { items.append(("成就 ×\(ach)", ach * ScoreWeights.potAch)) }
        if pro > 0   { items.append(("優點 ×\(pro)", pro * ScoreWeights.potPro)) }
        if imp > 0   { items.append(("進步 ×\(imp)", imp * ScoreWeights.potImp)) }
        if con > 0   { items.append(("缺點 ×\(con)", -con * ScoreWeights.potCon)) }
        if fault > 0 { items.append(("缺失 ×\(fault)", -fault * ScoreWeights.potFault)) }
        if mMinor > 0  { items.append(("疏失·輕微 ×\(mMinor)", -mMinor * ScoreWeights.potMissMinor)) }
        if mNormal > 0 { items.append(("疏失·一般 ×\(mNormal)", -mNormal * ScoreWeights.potMissNormal)) }
        if mSevere > 0 { items.append(("疏失·嚴重 ×\(mSevere)", -mSevere * ScoreWeights.potMissSevere)) }
        return items
    }

    /// 主動性評分的計算明細（分組條目 + 加減分）
    func proactivityBreakdown(year: Int, mentionedCount: Int = 0, sideRoleDone: Int, itemDone: Int,
                              calendarLinked: Int) -> [(label: String, points: Int)] {
        var items: [(String, Int)] = [("基礎分", ScoreWeights.actBase)]
        // 連到兼任待辦的紀錄跳過：那是「同一件事的另一面」，已由 sideRoleDone
        // 以 +3 計過一次。不跳的話同一件事會被計兩次分（本職 +3／+1 再加兼任 +3）。
        // [v25.294] 自訂分數的任務獨立成一列（金額＝各任務自訂分加總），與預設分任務分開看
        // [v25.674] 每一項只算 year 那一年的（同 proactivityScore(year:)）
        let doneTasks = tasks.filter { $0.isCompleted && $0.sideRoleLink == nil && ScoreYear.contains(ScoreYear.scoreDate($0), year) }
        let defaultTasks = doneTasks.filter { $0.customScore == nil }.count
        let customTasks = doneTasks.compactMap(\.customScore)
        let completedItems = itemDone
        let completedReports = weeklyReports.filter { $0.isCompleted && ScoreYear.contains(ScoreYear.reportDate($0), year) }.count
        // 喪假／公假／病假為非個人意願的假別，不列入扣分（LeaveType.isScoreExempt）
        // [v25.597 轉組織 v4] 留停那一段的請假不算（scoredLeaveRecords）。要退回這一件：改回
        // `records.filter { $0.type == .leave && !($0.leaveType?.isScoreExempt ?? false) }.reduce(…)`
        let leaveHours = scoredLeaveRecords.filter { ScoreYear.contains($0.date, year) }.reduce(0.0) { $0 + ($1.leaveHours ?? 8) }
        let heldMeetings = meetings.filter { $0.heldIn(year: year) }.count
        if heldMeetings > 0 { items.append(("會議掛名 ×\(heldMeetings)", heldMeetings * ScoreWeights.actMeetingOwner)) }
        if defaultTasks > 0 { items.append(("完成任務 ×\(defaultTasks)", defaultTasks * ScoreWeights.actTask)) }
        if !customTasks.isEmpty { items.append(("完成任務（自訂分）×\(customTasks.count)", customTasks.reduce(0, +))) }
        if completedItems > 0 { items.append(("完成議程項目（指派給我）×\(completedItems)", completedItems * ScoreWeights.actItem)) }
        if completedReports > 0 { items.append(("完成報告 ×\(completedReports)", completedReports * ScoreWeights.actReport)) }
        if mentionedCount > 0 { items.append(("被標註 ×\(mentionedCount)", mentionedCount * ScoreWeights.actMention)) }
        if sideRoleDone > 0 { items.append(("完成兼任待辦 ×\(sideRoleDone)", sideRoleDone * ScoreWeights.actSideRole)) }
        // [v25.708] 權重調成 0 就不列（同逾期 Offset）
        if calendarLinked > 0 && ScoreWeights.actCalendarLink > 0 {
            items.append(("我的行事曆連結 ×\(calendarLinked)", calendarLinked * ScoreWeights.actCalendarLink))
        }
        if leaveHours > 0 {
            let h = leaveHours.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(leaveHours))" : String(format: "%.1f", leaveHours)
            items.append(("請假 \(h) 小時", -Int((leaveHours / 8 * Double(ScoreWeights.actLeavePer8h)).rounded())))
        }
        // 逾期 Offset（設定 > 0 時才顯示這一列；含逾期未完成＋逾期才完成）
        // [v25.589 轉組織 v0b] 拆兩列：自己身上的、交出去時已逾期的（任務已經不在這位身上還被扣，要看得懂為什麼）；兩列加起來＝overdueOpenCount
        let own = overdueOwnIds(year: year).count
        let handed = overdueHandedCount(year: year)
        if ScoreWeights.actOverdue > 0 && own > 0 {
            items.append(("逾期（含補完成）×\(own)", -own * ScoreWeights.actOverdue))
        }
        if ScoreWeights.actOverdue > 0 && handed > 0 {
            items.append(("交出去時已逾期 ×\(handed)" + handedOverdueDetail(year: year), -handed * ScoreWeights.actOverdue))
        }
        return items
    }
}

// MARK: - 美化紀錄（TalentMatrixView）
// [2026-06 v1] 本次美化方向：
//   1. emptyHint：從單一平面圖示 + 純文字，升級為雙層脈衝光環（indigo）
//      + 44pt LinearGradient 漸層底圓 + 標題/說明文字，
//      對齊 VariableExpenseView.emptyStateView / SubordinateView.emptyState 設計規格；
//      emptyPulse spring 動畫。
//   2. quadrantLegend：從裸露 VStack，升級為完整卡片（白底 + shadow + overlay 邊框），
//      頂部加 Capsule 漸層側條 + 方格圖示 + .subheadline.bold「象限圖例」section header，
//      對齊 StockDetailView.transactionsSection / SubordinateView sectionHeader 設計語言。
//   3. legendRow：從簡易 10pt 圓點 + 純文字，升級為 28pt LinearGradient 漸層圓（含 stroke）
//      + 主標題（.caption.semibold）+ 副說明（.caption2），
//      對齊 FinanceChartView.allocationChart 圖例列規格。
//   4. breakdownCard 標頭：從姓名 + 純文字分數，升級為 40pt 動態漸層圓（依象限色）
//      + 姓名 .subheadline.bold + 主動 / 潛力 capsule 分數徽章（帶 stroke 邊框），
//      對齊 SubordinateView.subordinateRow / StockDetailView.transactionRow 圖示圓規格。
//   5. breakdownGroup：title 列從裸 HStack，升級為 3pt Capsule 漸層側條 + .subheadline.bold
//      + 分數 capsule 徽章（帶 stroke），對齊 VariableExpenseView section header 規格；
//      明細列分數從純色字升級為彩色 Capsule 膠囊（綠加 / 紅扣），
//      對齊 StockDetailView.infoRow 損益膠囊規格。
// [2026-06 v2] 本次美化方向：
//   6. summaryHeroCard：deptFilter 下方新增藍紫漸層英雄摘要卡，顯示篩選後人數大字 +
//      部門膠囊副標 + 四格 KPI 橫列（明星/潛力股/苦勞型/待加強計數），
//      三顆散景裝飾圓 + 頂部玻璃光澤（white.opacity(0.18)→clear），
//      heroCardAppeared spring 進場動畫（opacity + Y 位移 18pt），
//      對齊 SubordinateView.summaryStatsBar / SubordinateDetailView.headerCard 設計語言。
//   7. deptFilter 選取態升級：selectedDeptId != nil 時 pill 從 secondarySystemBackground
//      改為 indigo 淺底色（opacity 0.10）+ indigo 文字 + 細邊框（0.6pt），
//      對齊 VariableExpenseView.FilterChip 選取態規格。
//   8. chartSectionHeader：chart 上方新增 Capsule 漸層側條 + chart.dots.scatter 圖示 +
//      「散布圖分析」標題 + 人數計數膠囊，
//      對齊 SubordinateView.activeSubordinatesSectionHeader / TaxOverviewView sectionHeader 規格。
//   9. 主 VStack 包裹於 ScrollView：因英雄卡 + 散布圖 + 圖例總高超出螢幕，
//      包裹 ScrollView 使用戶可自然上滑查閱圖例；breakdownCard 懸浮層維持 ZStack 疊加不受影響。
// [2026-06 v3] 本次美化方向：
//  10. chart 散布點標籤：從灰色純文字升級為彩色 Capsule 徽章（顏色對應象限），
//      視覺上名字與點顏色一致，對齊全 App Capsule stroke 膠囊規格。
//  11. legendRow 人數徽章：各象限圖例列右側新增「X 人」Capsule 計數膠囊，
//      對齊 SubordinateView / TaxOverviewView sectionHeader 計數膠囊規格。
//  12. breakdownCard 象限標籤：評分卡頭部在主動/潛力分數膠囊旁新增「明星/潛力股/
//      苦勞型/待加強」象限膠囊，顏色對應象限色，直觀顯示矩陣位置。
//  13. heroKpiCell 計數著色：KPI 格象限人數從固定白色改為對應象限色（>0 時），
//      視覺對照更直觀，對齊 FinanceChartView.heroKpiCell 動態著色規格。
//  14. chart + quadrantLegend 進場動畫：補 opacity 淡入（延遲 0.10s / 0.18s），
//      與英雄卡 heroCardAppeared spring 動畫形成視覺梯次感。
//  15. 象限人數計算抽取為 computed properties（starCount / potentialCount /
//      hardWorkerCount / needsImprovCount）+ quadrantLabel() helper，
//      供英雄卡與圖例雙用，消除重複計算。
// [2026-07 v4] 補齊 breakdownGroup 分隔線主題色：原本沿用系統灰色 Divider()，
//   是本檔案唯一還沒套用主題色分隔線的元素——同檔案 breakdownCard 卡片外框、
//   summaryHeroCard 內部分隔線皆早已改用對應主題色的 Rectangle().fill(color.opacity)
//   細線（對齊 FamilyOverviewMap.HouseView / ChildVaccineScheduleView 既有規格）。
//   改為 Rectangle().fill(color.opacity(0.20)).frame(height: 0.5)，跟隨呼叫端傳入的
//   主動性／潛力主題色，與 .regularMaterial 卡片背景更協調。純視覺層調整，
//   分數計算、items 明細列內容等既有商業邏輯完全未變動。
//   （下次美化本檔案時，可轉往其他仍留有待辦的畫面）

// MARK: - 人才矩陣（主動性 × 潛力 散布圖）

private struct MatrixShareURL: Identifiable { let id = UUID(); let url: URL }

struct TalentMatrixView: View {
    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss
    /// [v25.674] 看哪一年的分數（跟部屬列表、部屬卡片同一個選擇）
    @ObservedObject private var scoreYear = ScoreYearStore.shared
    @AppStorage("talentMatrixDeptFilter") private var deptFilterRaw = ""  // 逗號分隔 UUID；空=全部部門
    @State private var selected: Subordinate?
    @State private var shareItem: MatrixShareURL?
    /// [v25.320] 分頁：0＝人才矩陣、1＝統計圖表
    @State private var tab = 0
    /// [v25.603 職能雷達 v3] 縱軸：潛力｜本職學能｜人格特質（不記住：每次打開都從潛力開始，照〔含已轉出〕）
    @State private var yAxis: TalentCompAxis = .potential
    /// [v25.603 v3]〔看職能〕那位的〔職能〕分頁（sheet(item:)＋.appStores()）
    @State private var compPerson: TalentCompPersonRequest?
    /// [v25.603 v3] 縱軸是職能時，匯出前先問「圖上有名字和本職學能分數，確定要分享嗎？」
    @State private var confirmCompExport = false

    /// 目前選取的部門（多選，持久化於 @AppStorage）
    private var selectedDeptIds: Set<UUID> {
        Set(deptFilterRaw.split(separator: ",").compactMap { UUID(uuidString: String($0)) })
    }
    private func toggleDept(_ id: UUID) {
        var s = selectedDeptIds
        if s.contains(id) { s.remove(id) } else { s.insert(id) }
        deptFilterRaw = s.map(\.uuidString).joined(separator: ",")
    }
    private func deptName(_ d: Department) -> String {
        d.name.isEmpty ? (d.code.isEmpty ? "未命名部門" : d.code) : d.name
    }
    // [v1] 空狀態脈衝動畫旗標
    @State private var emptyPulse = false
    // [v2] 英雄摘要卡進場動畫旗標
    @State private var heroCardAppeared = false
    // [v3] 散布圖 + 圖例進場動畫旗標
    @State private var chartAppeared = false
    @State private var legendAppeared = false
    /// [v25.593 轉組織 v2]〔含已轉出〕：預設只畫在職的（judge §3.6）；開了連已轉出的一起畫（點、名字用灰）。
    /// 不記住（每次打開都從只看在職的開始）
    @State private var includeArchived = false

    /// [v25.593 轉組織 v2] 預設 activeSubordinates；〔含已轉出〕開了用全部。要退回這一件：base 改回 lifeStore.subordinates
    private var members: [Subordinate] {
        let ids = selectedDeptIds
        let base: [Subordinate] = includeArchived ? lifeStore.subordinates : lifeStore.activeSubordinates
        return base.filter { ids.isEmpty || ($0.departmentId.map { ids.contains($0) } ?? false) }
    }

    /// [v25.593 轉組織 v2] 有已轉出的人才出現〔含已轉出〕那一顆
    private var hasArchived: Bool {
        lifeStore.subordinates.contains { OrgMoveIndex.isArchived($0.id) }
    }

    /// 各成員含被標註加分的主動性分數 + X 軸中位數，由呼叫端（body / exportContent）
    /// 以 lifeStore.mentionedCounts() 對 members 一次算好整批後打包傳入，避免 proactivity(_:)
    /// 被圖表/象限統計/圖例/明細卡等十餘處呼叫點各自重新觸發一次全量 mentionedCounts()
    /// 掃描（O(全部部屬 × 任務/會議/報告) 的重複計算，members 數愈多重複次數愈多）。
    private struct AxisContext {
        /// [v25.674] 這一份是哪一年的分數（西元）
        let year: Int
        let mentionCounts: [UUID: Int]
        /// 部屬 id → 兼任待辦（完成／總數）。與 mentionCounts 同樣一次算好整批傳入。
        let sideRoleCounts: [UUID: (done: Int, total: Int)]
        /// [v25.334] 部屬 id → 名下已完成議程項目數（看項目指派）
        let itemCredits: [UUID: Int]
        /// [v25.708] 部屬 id → 被我的行事曆連著的任務、會議件數
        let calendarLinks: [UUID: Int]
        let scores: [UUID: Int]
        let xRange: ClosedRange<Double>
        let xMid: Double
        let potentialScores: [UUID: Int]
        let yRange: ClosedRange<Double>
        let yMid: Double
        /// [v25.603 職能雷達 v3] 縱軸是本職學能／人格特質時才有（yRange、yMid 換成它的）；nil＝縱軸是潛力，跟以前一模一樣
        var comp: CompMatrixAxis? = nil
    }
    private func makeAxisContext() -> AxisContext {
        // [v25.674] 只算 scoreYear.year 那一年（被標註、兼任待辦、議程項目也是那一年的）
        let sctx = lifeStore.makeScoreContext(year: scoreYear.year)
        let scores = Dictionary(members.map { ($0.id, sctx.proactivity($0)) }, uniquingKeysWith: { first, _ in first })
        let range = domain(members.map { scores[$0.id] ?? 0 })
        let potentialScores = Dictionary(members.map { ($0.id, sctx.potential($0)) }, uniquingKeysWith: { first, _ in first })
        let yRange = domain(members.map { potentialScores[$0.id] ?? 0 })
        return AxisContext(
            year: sctx.year, mentionCounts: sctx.mentions, sideRoleCounts: sctx.sideRoles, itemCredits: sctx.itemCredits,
            calendarLinks: sctx.calendarLinks, scores: scores, xRange: range, xMid: (range.lowerBound + range.upperBound) / 2,
            potentialScores: potentialScores, yRange: yRange, yMid: (yRange.lowerBound + yRange.upperBound) / 2
        )
    }
    /// 含被標註加分的主動性分數（由 ctx.scores 查表，O(1)）
    private func proactivity(_ m: Subordinate, _ ctx: AxisContext) -> Int {
        ctx.scores[m.id] ?? 0
    }
    /// 潛力分數（由 ctx.potentialScores 查表，O(1)）
    private func potential(_ m: Subordinate, _ ctx: AxisContext) -> Int {
        ctx.potentialScores[m.id] ?? 0
    }

    // MARK: [v25.603 職能雷達 v3] 縱軸切換（radar/judge_v3.md §C；radar/build/v3/brief.md §4 G1）
    // 縱軸是潛力（或沒設過職能項目、或不是第一頁）＝makeAxisContext() 原封不動，下面幾支在 comp nil 時都回原本的值。
    // 要退回這一件：body、exportContent 改回 makeAxisContext()，刪這一段與 brief §4 G1 列的那幾行

    /// 主動性那幾項照抄 makeAxisContext()；縱軸是職能時 yRange、yMid 換成 LifeStore.competencyMatrixAxis 算好的（中線＝能獨立）
    private func axisContext() -> AxisContext {
        let base: AxisContext = makeAxisContext()
        guard tab == 0, let area = yAxis.area, lifeStore.competencyMatrixOptions.contains(area) else { return base }
        let comp: CompMatrixAxis = lifeStore.competencyMatrixAxis(members: members, area: area, proactivity: base.scores,
                                                                  potential: base.potentialScores, xMid: base.xMid,
                                                                  potentialMid: base.yMid)
        return AxisContext(year: base.year, mentionCounts: base.mentionCounts, sideRoleCounts: base.sideRoleCounts,
                           itemCredits: base.itemCredits, calendarLinks: base.calendarLinks,   // [v25.708]
                           scores: base.scores, xRange: base.xRange, xMid: base.xMid,
                           potentialScores: base.potentialScores, yRange: comp.range, yMid: comp.mid, comp: comp)
    }

    /// 縱軸的數：潛力＝潛力原值（跟以前一樣）；職能＝comp.values（沒評的人不畫，不會被問到）
    private func yValue(_ m: Subordinate, _ ctx: AxisContext) -> Double {
        if let c = ctx.comp { return c.values[m.id] ?? 0 }
        return Double(potential(m, ctx))
    }

    /// 畫點的人：潛力＝members（跟以前一樣）；職能＝這一區有評的人（象限人數、四格 KPI 也只算這些人）
    private func plotMembers(_ ctx: AxisContext) -> [Subordinate] {
        guard let c = ctx.comp else { return members }
        return members.filter { c.values[$0.id] != nil }
    }

    /// 圖例「高潛力・高主動」的「潛力」（職能時「本職學能」「人格特質」）
    private func yWord(_ ctx: AxisContext) -> String {
        ctx.comp?.axisName ?? "潛力"
    }

    /// 明細卡頂上那顆膠囊：潛力「潛力 86」（跟以前一樣）；職能「本職學能 58.3」
    private func yCapsuleText(_ m: Subordinate, _ ctx: AxisContext) -> String {
        if let c = ctx.comp { return c.capsuleTexts[m.id] ?? c.axisName }
        return "潛力 \(potential(m, ctx))"
    }

    /// 縱軸的字：潛力「潛力（評分系統）」（跟以前一樣）；職能「本職學能（職能評分 0–100）」
    private func yAxisTitle(_ ctx: AxisContext) -> String {
        ctx.comp?.chartLabel ?? "潛力（評分系統）"
    }

    /// 縱軸切換列的選項（沒設過職能項目＝空：不出現切換）
    private var compAxisOptions: [TalentCompAxis] {
        let areas: [CompetencyTeamArea] = lifeStore.competencyMatrixOptions
        return areas.isEmpty ? [] : TalentCompAxis.options(areas)
    }

    /// 「兩種看法不一樣的人」點一列＝在圖上選那個人（打開原本的明細卡）
    private func selectMember(_ id: UUID) {
        guard let m = members.first(where: { $0.id == id }) else { return }
        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { selected = m }
    }

    /// 明細卡〔看職能〕：打開那位的〔職能〕分頁（只是看，不擋訂閱）
    private func openCompetency(_ m: Subordinate) {
        let n: String = m.name.trimmingCharacters(in: .whitespacesAndNewlines)
        compPerson = TalentCompPersonRequest(id: m.id, name: n.isEmpty ? "這位同仁" : n)
    }

    /// 工具列〔匯出 JPG〕：一律先問（[v25.658] 方案二：縱軸是潛力也有名字和分數，分享前要點名；以前潛力是直接匯出）
    @MainActor
    private func requestExport(_ ctx: AxisContext) {
        confirmCompExport = true
    }

    /// [v25.658] 縱軸是潛力時的提醒（職能照 CompMatrixAxis.exportConfirmText）
    static let potentialExportConfirmText = "圖上有名字和潛力、主動性分數，確定要分享嗎？"


    /// 中線旁的字「能獨立（50）」（線本身就是原本那條 RuleMark(y: ctx.yMid)；這條只放字）
    private func compMidRule(_ c: CompMatrixAxis) -> some ChartContent {
        RuleMark(y: .value("能獨立", c.mid))
            .foregroundStyle(Color.clear)
            .annotation(position: .top, alignment: .leading, spacing: 2) {
                Text(c.midLabel)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
    }

    /// [v25.598 轉組織 v5] 篩選選單列的部門：已併入的不列；現在勾著的已併入部門照列（才取消得掉）
    private var filterableDepartments: [Department] {
        let ids = selectedDeptIds
        return lifeStore.departments.filter { !OrgReorgIndex.isMerged($0.id) || ids.contains($0.id) }
    }

    /// 篩選摘要（全部部門 / 單一部門名 / N 個部門）
    private var selectedDeptName: String {
        let ids = selectedDeptIds
        if ids.isEmpty { return "全部部門" }
        if ids.count == 1, let d = lifeStore.departments.first(where: { ids.contains($0.id) }) { return deptName(d) }
        return "\(ids.count) 個部門"
    }

    var body: some View {
        // 每個 body 求值只算一次（含被標註加分的主動性分數 + X 軸中位數），
        // 供英雄卡 KPI、散布圖、象限圖例、明細卡共用，取代原本每處各自呼叫
        // lifeStore.mentionedCounts() 的重複全量掃描。
        let ctx = axisContext()
        return NavigationStack {
            // [v2] ZStack：ScrollView 為底層主內容；breakdownCard 懸浮層疊加其上
            ZStack {
                ScrollView {
                    VStack(spacing: 12) {
                        // [v25.320] 分頁：人才矩陣（既有）／統計圖表（年度統計）
                        // [v25.348] 第三頁：績效互評的年度加總排名
                        Picker("頁面", selection: $tab) {
                            Text("人才矩陣").tag(0)
                            Text("統計圖表").tag(1)
                            Text("評分加總").tag(2)
                            Text("職能").tag(3)   // [v25.602 職能雷達 v2] 課的總覽。要退回這一件：刪這一行與下面 tab == 3 那兩行
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)
                        // 評分加總有自己的年度／課別篩選，不套用上方的部門篩選列
                        // [v25.593 轉組織 v2] 部門篩選旁多〔含已轉出〕（filterRow）
                        if tab != 2 { filterRow }
                        if tab == 2 {
                            PerformanceSummaryView()
                        } else if members.isEmpty {
                            emptyHint
                        } else if tab == 3 {
                            CompetencyTeamView(members: members)   // [v25.602 職能雷達 v2] 部門篩選、〔含已轉出〕共用上面那一排
                        } else if tab == 0 {
                            // [v25.603 職能雷達 v3] 縱軸切換（沒設過職能項目不出現，畫面跟 v2 一樣）
                            if !compAxisOptions.isEmpty {
                                TalentCompAxisPicker(selection: $yAxis, options: compAxisOptions)
                            }
                            // [v25.674] 評分年度（每年 1/1 從基礎分重新算；跟統計圖表、部屬列表同一個選擇）
                            ScoreYearCapsules(years: ScoreYear.years(in: members))
                            if scoreYear.isFreshYear {
                                Text("今年剛開始，大家都還在基礎分附近，位置會一直變；看去年點上面的年份。")
                                    .font(.caption).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal)
                            }
                            if ctx.comp != nil {
                                Text("評分年度只換主動性；職能看最新的評分。")
                                    .font(.caption).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal)
                            }
                            // [v2] 英雄摘要卡 + section header
                            summaryHeroCard(ctx)
                            chartSectionHeader
                            chart(ctx)
                            if let u = ctx.comp?.unratedText { TalentCompUnratedLine(text: u) }   // [v25.603 v3]
                            quadrantLegend(ctx)
                            if let c = ctx.comp, c.showsDiffCard {   // [v25.603 v3]
                                TalentCompDiffCard(axis: c, onSelect: { selectMember($0) })
                            }
                        } else {
                            TalentStatsView(members: members,
                                            proactivity: ctx.scores,
                                            potential: ctx.potentialScores)
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }

                // 點選某點 → 展開計算明細指示窗；點窗外關閉
                if let m = selected {
                    Color.black.opacity(0.18)
                        .ignoresSafeArea()
                        .onTapGesture {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) { selected = nil }
                        }
                    breakdownCard(m, ctx)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                        .zIndex(1)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("人才矩陣")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("完成") { dismiss() } }
                // [v25.321] 分享鈕跟著分頁走：矩陣分頁＝原本的整張矩陣匯出；
                // 統計分頁的分享選單由 TalentStatsView 自帶（單張圖卡也有小分享鈕）
                if tab == 0 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { requestExport(ctx) } label: { Label("匯出 JPG", systemImage: "square.and.arrow.up") }
                    }
                }
            }
            .sheet(item: $shareItem) { item in ShareSheet(items: [item.url]).appStores() }
            // [v25.603 v3]〔看職能〕sheet＋縱軸是職能時匯出前先問（按〔分享〕後下一輪才匯出）
            .modifier(TalentCompMatrixSheets(compPerson: $compPerson, confirmExport: $confirmCompExport,
                                             confirmText: ctx.comp?.exportConfirmText ?? Self.potentialExportConfirmText,
                                             onExport: { Task { @MainActor in exportJPG() } }))
            // [v25.603 v3] 換縱軸先收起明細卡（同部門篩選）
            .onChange(of: yAxis) { _, _ in
                selected = nil
            }
            // 部門篩選變更後 members／ctx 會改用新篩選重新計算，若明細卡仍開著且
            // 選取的成員不在新篩選範圍內，卡片會顯示用 ?? 0 頂替的空分數、卻仍疊在畫面上，
            // 呈現自相矛盾的資料，因此篩選一變就先收起明細卡。
            .onChange(of: deptFilterRaw) { _, _ in
                selected = nil
            }
            // 所選部門被刪除時，從篩選中移除該部門 id（對齊 SubordinateView 既有修復規格：用 id 陣列
            // 觀察，避免 Department 需 Equatable）。GradeTitleView.deleteDepartment 刪除部門時只會
            // 清空受影響 Subordinate/OrgPerson 的 departmentId，不會主動清理這裡持久化的
            // talentMatrixDeptFilter，若不處理，殘留的孤兒 UUID 會讓 members 篩不到任何人、
            // 畫面顯示「所選部門沒有部屬」的空狀態假象，且已刪除的部門不再出現在篩選選單裡，
            // 使用者難以察覺原因，只能記得手動切回「全部部門」。
            .onChange(of: lifeStore.departments.map(\.id)) { _, ids in
                let validIds = Set(ids)
                let filtered = selectedDeptIds.intersection(validIds)
                if filtered != selectedDeptIds {
                    deptFilterRaw = filtered.map(\.uuidString).joined(separator: ",")
                }
            }
        }
    }

    /// [v25.593 轉組織 v2] 篩選列：部門＋〔含已轉出〕（有已轉出的人才出現）
    private var filterRow: some View {
        HStack(spacing: 8) {
            deptFilter
            if hasArchived { archivedToggle }
        }
        .padding(.horizontal)
    }

    /// [v25.593 轉組織 v2]〔含已轉出〕開關（膠囊樣式同部門篩選）；一切換就先收起明細卡（同部門篩選變更）
    private var archivedToggle: some View {
        let on = includeArchived
        let a11yValue: String = on ? "開" : "關"
        return Button {
            selected = nil
            includeArchived.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                Text("含已轉出").lineLimit(1)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(on ? Color.indigo : Color.secondary)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(on ? Color.indigo.opacity(0.10) : Color(.secondarySystemBackground))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Color.indigo.opacity(on ? 0.22 : 0.0), lineWidth: 0.6))
        }
        .buttonStyle(.plain)
        .accessibilityValue(a11yValue)
    }

    // [v2] 選取特定部門時改為 indigo 淺底 + 細邊框，對齊 FilterChip 選取態規格；支援多選
    // [v25.593 轉組織 v2] 左右留白移到 filterRow
    private var deptFilter: some View {
        let isFiltered = !selectedDeptIds.isEmpty
        return Menu {
            Button { deptFilterRaw = "" } label: {
                if selectedDeptIds.isEmpty { Label("全部部門", systemImage: "checkmark") }
                else { Text("全部部門") }
            }
            // [v25.598 轉組織 v5] 已併入的部門不列（現在勾著的照列，才取消得掉）。要退回這一件：改回 ForEach(lifeStore.departments)
            ForEach(filterableDepartments) { d in
                Button { toggleDept(d.id) } label: {
                    if selectedDeptIds.contains(d.id) { Label(deptName(d), systemImage: "checkmark") }
                    else { Text(deptName(d)) }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                Text(selectedDeptName).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(isFiltered ? Color.indigo : Color.primary)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(isFiltered ? Color.indigo.opacity(0.10) : Color(.secondarySystemBackground))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Color.indigo.opacity(isFiltered ? 0.22 : 0.0), lineWidth: 0.6))
        }
    }

    // MARK: - 匯出 JPG

    /// 匯出整頁（摘要 + 散布圖 + 圖例）為 JPG 並開啟分享
    @MainActor
    private func exportJPG() {
        let content = exportContent
            .frame(width: 420)
            .padding(20)
            .background(Color(.systemBackground))
            .environmentObject(lifeStore)
        let renderer = ImageRenderer(content: content)
        var measured = CGSize.zero
        renderer.render { size, _ in measured = size }
        renderer.scale = ImageExportLimits.safeScale(for: measured)
        guard let ui = renderer.uiImage, !ImageExportLimits.isBlank(ui),
              let data = ui.jpegData(compressionQuality: 0.95) else { return }
        let name = "人才矩陣_\(Self.stampFormatter.string(from: Date())).jpg"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url)
            shareItem = MatrixShareURL(url: url)
        } catch { }
    }

    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd_HHmm"; return f
    }()

    /// [v25.593 轉組織 v2] 匯出照畫面：〔含已轉出〕開著時右上多「・含已轉出」
    private var exportFilterText: String {
        includeArchived ? selectedDeptName + "・含已轉出" : selectedDeptName
    }

    /// 供 ImageRenderer 使用的靜態版面（不含互動）
    private var exportContent: some View {
        let ctx = axisContext()
        return VStack(spacing: 14) {
            HStack {
                Image(systemName: "chart.dots.scatter").foregroundStyle(.indigo)
                Text("人才矩陣").font(.headline)
                Spacer()
                // [v25.674] 縱軸是職能時只有主動性跟年度，職能是最新的評分
                Text((ctx.comp == nil ? String(ctx.year) + " 年・" : "主動性 " + String(ctx.year) + " 年・職能看最新・") + exportFilterText)
                    .font(.caption).foregroundStyle(.secondary)
            }
            if members.isEmpty {
                Text("尚無部屬資料").font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 40)
            } else {
                summaryHeroCard(ctx)
                chart(ctx)
                if let u = ctx.comp?.unratedText { TalentCompUnratedLine(text: u) }   // [v25.603 v3]
                quadrantLegend(ctx)
            }
        }
    }

    // MARK: - [v2] 英雄摘要卡（藍紫漸層 + 散景 + 玻璃光澤 + 四格 KPI）

    private func summaryHeroCard(_ ctx: AxisContext) -> some View {
        let total = members.count

        return VStack(spacing: 0) {
            // 頂部：人數大字 + 部門膠囊副標
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text("\(total)")
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                VStack(alignment: .leading, spacing: 3) {
                    Text("人")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                    Text(selectedDeptName)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.82))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(.white.opacity(0.18))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.28), lineWidth: 0.6))
                }
                Spacer()
            }
            .padding(.bottom, 14)

            Rectangle()
                .fill(.white.opacity(0.20))
                .frame(height: 0.5)
                .padding(.bottom, 12)

            // KPI 四格：明星 / 潛力股 / 苦勞型 / 待加強
            HStack(spacing: 0) {
                heroKpiCell(count: starCount(ctx), label: "明星", icon: "star.fill", color: .green)
                HeroKpiDivider()
                heroKpiCell(count: potentialCount(ctx), label: "潛力股", icon: "arrow.up.right.circle.fill", color: Color(red: 0.50, green: 0.65, blue: 1.0))
                HeroKpiDivider()
                heroKpiCell(count: hardWorkerCount(ctx), label: "苦勞型", icon: "hammer.fill", color: Color(red: 1.0, green: 0.78, blue: 0.35))
                HeroKpiDivider()
                heroKpiCell(count: needsImprovCount(ctx), label: "待加強", icon: "exclamationmark.triangle.fill", color: Color(red: 1.0, green: 0.50, blue: 0.50))
            }
            .padding(.vertical, 8)
            .background(.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .heroCardShell(card: .talentMatrix)
        .padding(.horizontal)
        .opacity(heroCardAppeared ? 1 : 0)
        .offset(y: heroCardAppeared ? 0 : 18)
        .onAppear {
            withAnimation(.spring(response: 0.52, dampingFraction: 0.78)) {
                heroCardAppeared = true
            }
        }
    }

    // [v3] KPI 單格：>0 時數字用象限對應色，視覺對照更直觀
    // 薄轉接層：排法／字級／圖示圓一律交給 HeroKpiCell，這裡只負責把
    // count 轉字串並決定「有沒有人」的灰階狀態，避免呼叫端把 count 算兩次。
    private func heroKpiCell(count: Int, label: String, icon: String, color: Color) -> HeroKpiCell {
        HeroKpiCell(label: label, value: "\(count)", icon: icon,
                    valueColor: count > 0 ? color : .white.opacity(0.38))
    }

    // MARK: - [v2] 散布圖 Section Header（Capsule 側條 + 計數膠囊）

    private var chartSectionHeader: some View {
        HStack(spacing: 10) {
            Capsule()
                .fill(LinearGradient(
                    colors: [.indigo, .indigo.opacity(0.55)],
                    startPoint: .top, endPoint: .bottom
                ))
                .frame(width: 4, height: 16)
            Image(systemName: "chart.dots.scatter")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.indigo)
            Text("散布圖分析")
                .font(.subheadline.weight(.bold))
            Spacer()
            Text("\(members.count) 人")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.indigo)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Color.indigo.opacity(0.10))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Color.indigo.opacity(0.22), lineWidth: 0.6))
        }
        .padding(.horizontal)
    }

    // 自動縮放：軸範圍取所有成員的最小～最大，留一點邊距
    private func domain(_ values: [Int]) -> ClosedRange<Double> {
        let v = values.map(Double.init)
        guard let lo = v.min(), let hi = v.max() else { return 0...100 }
        if lo == hi { return max(0, lo - 5)...(hi + 5) }
        let pad = (hi - lo) * 0.12
        return (lo - pad)...(hi + pad)
    }

    // [v3] 象限人數（供英雄卡 + 圖例雙用，消除重複計算；ctx 已預算好分數與 X/Y 軸中位數）
    // [v25.603 v3] members → plotMembers(ctx)、Double(potential) → yValue（縱軸是潛力時兩個都跟以前一樣）
    private func starCount(_ ctx: AxisContext) -> Int        { plotMembers(ctx).filter { Double(proactivity($0, ctx)) >= ctx.xMid && yValue($0, ctx) >= ctx.yMid }.count }
    private func potentialCount(_ ctx: AxisContext) -> Int   { plotMembers(ctx).filter { Double(proactivity($0, ctx)) < ctx.xMid  && yValue($0, ctx) >= ctx.yMid }.count }
    private func hardWorkerCount(_ ctx: AxisContext) -> Int  { plotMembers(ctx).filter { Double(proactivity($0, ctx)) >= ctx.xMid && yValue($0, ctx) < ctx.yMid  }.count }
    private func needsImprovCount(_ ctx: AxisContext) -> Int { plotMembers(ctx).filter { Double(proactivity($0, ctx)) < ctx.xMid  && yValue($0, ctx) < ctx.yMid  }.count }

    // [v3] 象限標籤 helper（依個人分數回傳名稱與對應色）
    private func quadrantLabel(_ m: Subordinate, _ ctx: AxisContext) -> (name: String, color: Color) {
        let hiX = Double(proactivity(m, ctx)) >= ctx.xMid
        let hiY = yValue(m, ctx) >= ctx.yMid
        switch (hiY, hiX) {
        case (true, true):   return ("明星", .green)
        case (true, false):  return ("潛力股", .blue)
        case (false, true):  return ("苦勞型", .orange)
        default:             return ("待加強", .red)
        }
    }

    private func pointColor(_ m: Subordinate, _ ctx: AxisContext) -> Color {
        // [v25.593 轉組織 v2]〔含已轉出〕開著時，已轉出的點、名字、明細卡用灰
        if OrgMoveIndex.isArchived(m.id) { return .gray }
        let hiX = Double(proactivity(m, ctx)) >= ctx.xMid
        let hiY = yValue(m, ctx) >= ctx.yMid
        switch (hiY, hiX) {
        case (true, true):   return .green     // 高潛力高主動：明星
        case (true, false):  return .blue      // 高潛力低主動：潛力股
        case (false, true):  return .orange    // 低潛力高主動：苦勞型
        case (false, false): return .red        // 低潛力低主動：待加強
        }
    }

    private func chart(_ ctx: AxisContext) -> some View {
        Chart {
            // 象限分隔線
            RuleMark(x: .value("主動性中位", ctx.xMid))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(Color(.separator))
            RuleMark(y: .value("潛力中位", ctx.yMid))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(Color(.separator))
            if let c = ctx.comp {
                compMidRule(c)   // [v25.603 v3] 中線旁「能獨立（50）」
            }

            ForEach(plotMembers(ctx)) { m in
                PointMark(
                    x: .value("主動性", proactivity(m, ctx)),
                    y: .value(LocalizedStringKey(yWord(ctx)), yValue(m, ctx))
                )
                .symbolSize(140)
                .foregroundStyle(pointColor(m, ctx))
                // [v3] 升級為彩色 Capsule 徽章，顏色對應象限色，與散點視覺一致
                .annotation(position: .top, spacing: 1) {
                    Text(m.name.isEmpty ? "未命名" : m.name)
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(pointColor(m, ctx))
                        .lineLimit(1)
                        .padding(.horizontal, 5).padding(.vertical, 1.5)
                        .background(pointColor(m, ctx).opacity(0.10))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(pointColor(m, ctx).opacity(0.22), lineWidth: 0.5))
                }
            }
        }
        .chartXScale(domain: ctx.xRange)
        .chartYScale(domain: ctx.yRange)
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(Color.clear).contentShape(Rectangle())
                    .onTapGesture { loc in selectNearest(at: loc, proxy: proxy, geo: geo, ctx: ctx) }
            }
        }
        .chartXAxisLabel("主動性（日常：任務 / 會議完成、出勤）", alignment: .center)
        .chartYAxisLabel(LocalizedStringKey(yAxisTitle(ctx)))
        .frame(height: 380)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.separator).opacity(0.15), lineWidth: 0.75))
        .padding(.horizontal)
        // [v3] 進場淡入，英雄卡後輕微延遲呈現
        .opacity(chartAppeared ? 1 : 0)
        .onAppear {
            withAnimation(.easeOut(duration: 0.38).delay(0.10)) { chartAppeared = true }
        }
    }

    // [v1] 升級為白底卡片 + Capsule 漸層側條 section header，對齊全 App 設計語言
    private func quadrantLegend(_ ctx: AxisContext) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Capsule()
                    .fill(LinearGradient(
                        colors: [.indigo, .indigo.opacity(0.55)],
                        startPoint: .top, endPoint: .bottom
                    ))
                    .frame(width: 4, height: 16)
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.indigo)
                Text("象限圖例")
                    .font(.subheadline.weight(.bold))
                Spacer()
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 6)

            legendRow(.green,  "明星",  "高\(yWord(ctx))・高主動", count: starCount(ctx))
            legendRow(.blue,   "潛力股", "高\(yWord(ctx))・低主動", count: potentialCount(ctx))
            legendRow(.orange, "苦勞型", "低\(yWord(ctx))・高主動", count: hardWorkerCount(ctx))
            legendRow(.red,    "待加強", "低\(yWord(ctx))・低主動", count: needsImprovCount(ctx))

            Spacer(minLength: 10)
        }
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.separator).opacity(0.10), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        .padding(.horizontal)
        // [v3] 進場淡入，最後出現形成視覺梯次
        .opacity(legendAppeared ? 1 : 0)
        .onAppear {
            withAnimation(.easeOut(duration: 0.38).delay(0.18)) { legendAppeared = true }
        }
    }

    // [v1] 升級為 28pt 漸層圓 + stroke + 主/副標題，對齊 FinanceChartView 圖例列規格
    // [v3] 新增 count 人數膠囊，讓圖例同時顯示各象限實際人數
    private func legendRow(_ color: Color, _ title: String, _ subtitle: String, count: Int) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(LinearGradient(
                        colors: [color.opacity(0.22), color.opacity(0.09)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ))
                    .frame(width: 28, height: 28)
                Circle()
                    .stroke(color.opacity(0.20), lineWidth: 0.75)
                    .frame(width: 28, height: 28)
                Circle().fill(color).frame(width: 9, height: 9)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            // [v3] 象限人數膠囊
            Text("\(count) 人")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(color)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(color.opacity(0.10))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(color.opacity(0.22), lineWidth: 0.5))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
    }

    // 找最靠近點擊位置的成員（命中半徑 50pt）
    private func selectNearest(at loc: CGPoint, proxy: ChartProxy, geo: GeometryProxy, ctx: AxisContext) {
        guard let anchor = proxy.plotFrame else { return }
        let rect = geo[anchor]
        var best: Subordinate?
        var bestDist = CGFloat.greatestFiniteMagnitude
        for m in plotMembers(ctx) {
            guard let px = proxy.position(forX: proactivity(m, ctx)),
                  let py = proxy.position(forY: yValue(m, ctx)) else { continue }
            let p = CGPoint(x: rect.minX + px, y: rect.minY + py)
            let d = hypot(p.x - loc.x, p.y - loc.y)
            if d < bestDist { bestDist = d; best = m }
        }
        if let best, bestDist < 50 {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { selected = best }
        }
    }

    // [v1] breakdownCard 標頭：40pt 動態漸層圓 + 姓名 + 分數 Capsule 徽章
    private func breakdownCard(_ m: Subordinate, _ ctx: AxisContext) -> some View {
        let accent = pointColor(m, ctx)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                // 40pt 依象限色的漸層圓，對齊 SubordinateView.subordinateRow 規格
                ZStack {
                    Circle()
                        .fill(LinearGradient(
                            colors: [accent.opacity(0.26), accent.opacity(0.10)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        ))
                        .frame(width: 40, height: 40)
                        .shadow(color: accent.opacity(0.20), radius: 6, x: 0, y: 3)
                    Circle()
                        .stroke(accent.opacity(0.22), lineWidth: 0.75)
                        .frame(width: 40, height: 40)
                    Image(systemName: "person.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(accent)
                }
                VStack(alignment: .leading, spacing: 5) {
                    // [v25.520] 姓名放不下改一行跑馬燈（原本會折成多行）
                    MarqueeText(m.name.isEmpty ? "未命名" : m.name)
                        .font(.subheadline.weight(.bold))
                    // [v25.597 轉組織 v4] 留停中的同仁：名字下面一顆「留停中・不扣分」（只在 App 內；要退回這一件：刪這一行）
                    TalentAwayBadge(personId: m.id)
                    // [v3] 象限標籤：直觀顯示此人的矩陣位置，對應象限色
                    let ql = quadrantLabel(m, ctx)
                    HStack(spacing: 5) {
                        Text("主動 \(proactivity(m, ctx))")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.blue)
                            .padding(.horizontal, 7).padding(.vertical, 2.5)
                            .background(Color.blue.opacity(0.10))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(Color.blue.opacity(0.22), lineWidth: 0.5))
                        Text(yCapsuleText(m, ctx))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.indigo)
                            .padding(.horizontal, 7).padding(.vertical, 2.5)
                            .background(Color.indigo.opacity(0.10))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(Color.indigo.opacity(0.22), lineWidth: 0.5))
                        Text(ql.name)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(ql.color)
                            .padding(.horizontal, 7).padding(.vertical, 2.5)
                            .background(ql.color.opacity(0.10))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(ql.color.opacity(0.25), lineWidth: 0.75))
                    }
                }
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) { selected = nil }
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 12)

            // [v25.603 v3] 縱軸是職能：「本職學能 58.3（評了 9 格）」〔看職能〕；潛力的分數拆解照舊在下面
            if let c = ctx.comp {
                TalentCompDetailRow(text: c.detailTexts[m.id] ?? c.axisName, onOpen: { openCompetency(m) })
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // [v25.674] 都是 ctx.year 那一年的
                    breakdownGroup("主動性（日常・\(String(ctx.year)) 年）", color: .blue, total: proactivity(m, ctx), items: m.proactivityBreakdown(year: ctx.year, mentionedCount: ctx.mentionCounts[m.id] ?? 0,
                                                                  sideRoleDone: ctx.sideRoleCounts[m.id]?.done ?? 0,
                                                                  itemDone: ctx.itemCredits[m.id] ?? 0,
                                                                  calendarLinked: ctx.calendarLinks[m.id] ?? 0))
                    breakdownGroup("潛力（評分・\(String(ctx.year)) 年）", color: .indigo, total: potential(m, ctx), items: m.potentialBreakdown(year: ctx.year))
                }
                .padding(.vertical, 4)
            }
            .frame(maxHeight: 300)
        }
        .padding(16)
        .frame(maxWidth: 320)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color(.separator).opacity(0.2), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.22), radius: 22, x: 0, y: 10)
        .contentShape(Rectangle())
        .onTapGesture { }   // 吸收點擊，避免點到卡片本身就關閉
        .padding(.horizontal, 24)
    }

    // [v1] 升級為 Capsule 側條 + 分數 Capsule 徽章；明細列加分/扣分改彩色膠囊
    // [v4] 分隔線改用主題色 Rectangle 細線，取代系統灰色 Divider()
    private func breakdownGroup(_ title: String, color: Color, total: Int,
                                items: [(label: String, points: Int)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Capsule()
                    .fill(LinearGradient(
                        colors: [color, color.opacity(0.55)],
                        startPoint: .top, endPoint: .bottom
                    ))
                    .frame(width: 3, height: 14)
                Text(title).font(.subheadline.weight(.bold))
                Spacer()
                Text("\(total) 分")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(color)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(color.opacity(0.10))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(color.opacity(0.22), lineWidth: 0.5))
            }
            Rectangle().fill(color.opacity(0.20)).frame(height: 0.5)
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                HStack {
                    Text(it.label).font(.caption).foregroundStyle(.primary)
                    Spacer()
                    let ptColor: Color = it.points >= 0 ? .green : .red
                    Text(it.points >= 0 ? "+\(it.points)" : "\(it.points)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ptColor)
                        .monospacedDigit()
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(ptColor.opacity(0.09))
                        .clipShape(Capsule())
                }
            }
        }
    }

    // [v1] 升級為雙層脈衝光環 + 漸層底圓，對齊全 App 空狀態設計規格
    private var emptyHint: some View {
        VStack(spacing: 14) {
            Spacer()
            ZStack {
                Circle()
                    .fill(Color.indigo.opacity(0.06))
                    .frame(width: 90, height: 90)
                    .scaleEffect(emptyPulse ? 1.18 : 1.0)
                    .animation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true), value: emptyPulse)
                Circle()
                    .fill(Color.indigo.opacity(0.04))
                    .frame(width: 68, height: 68)
                    .scaleEffect(emptyPulse ? 1.22 : 1.0)
                    .animation(.easeInOut(duration: 1.8).repeatForever(autoreverses: true).delay(0.3), value: emptyPulse)
                ZStack {
                    Circle()
                        .fill(LinearGradient(
                            colors: [Color.indigo.opacity(0.24), Color.indigo.opacity(0.10)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        ))
                        .frame(width: 52, height: 52)
                        .shadow(color: Color.indigo.opacity(0.18), radius: 8, x: 0, y: 4)
                    Circle()
                        .stroke(Color.indigo.opacity(0.20), lineWidth: 0.75)
                        .frame(width: 52, height: 52)
                    Image(systemName: "chart.dots.scatter")
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(Color.indigo.opacity(0.65))
                }
            }
            .onAppear { emptyPulse = true }
            .onDisappear { emptyPulse = false }
            Text(selectedDeptIds.isEmpty ? "尚無部屬資料" : "所選部門沒有部屬")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("請先新增部屬並記錄評分")
                .font(.caption)
                .foregroundStyle(.tertiary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 統計圖表分頁（v25.320；v25.321 加分享）

/// 人才矩陣的第二分頁：以人為單位的年度統計橫條圖。
/// 年度膠囊切換（資料裡出現過的年份）；部門篩選沿用矩陣頁的選擇。
/// 分享：工具列選單可選「全部圖表一張圖」或單一圖表；每張圖卡右上也有小分享鈕。
struct TalentStatsView: View {
    @EnvironmentObject var lifeStore: LifeStore
    let members: [Subordinate]
    /// 由矩陣頁一次算好的分數（含被標註加分），避免此處重算造成分數不一致
    /// [v25.674] 是 ScoreYearStore 那一年的（矩陣頁跟這頁共用同一個年度選擇，換年兩邊一起變）
    let proactivity: [UUID: Int]
    let potential: [UUID: Int]

    @ObservedObject private var scoreYear = ScoreYearStore.shared
    private var year: Int { scoreYear.year }
    @State private var shareItem: MatrixShareURL?
    /// [v25.327] 匯出前的「顯示名字」選擇（chartId nil＝全部圖表）
    @State private var pendingExport: PendingStatExport?
    /// [v25.658] 方案二：選好名字之後、真的匯出之前先問（點名圖上有誰的名字、哪幾種分數；掛在選名字那一頁上）
    @State private var statConfirm: PendingStatConfirm?

    struct PendingStatConfirm: Identifiable {
        let id = UUID()
        let pending: PendingStatExport
        let focus: String?
        let message: String
    }

    struct PendingStatExport: Identifiable {
        let id = UUID()
        let chartId: String?
    }

    /// 資料裡出現過的年份，新到舊；保底含今年（[v25.674] 西曆，跟評分年度同一套：ScoreYear.years）
    private var availableYears: [Int] { ScoreYear.years(in: members) }

    private func inYear(_ d: Date) -> Bool { ScoreYear.contains(d, year) }

    private func name(_ m: Subordinate) -> String { m.name.isEmpty ? "未命名" : m.name }

    // MARK: 年度統計值

    private func leaveHours(_ m: Subordinate) -> Double {
        m.records.filter { $0.type == .leave && inYear($0.date) }
            .reduce(0.0) { $0 + ($1.leaveHours ?? 8) }
    }
    private func tasksDone(_ m: Subordinate) -> Int {
        // [v25.326] 應做未作為（缺失）不算「完成的任務」——那是扣分事項的結案，
        // 混進完成柱狀圖會把缺失多的人墊高成高產出
        m.tasks.filter { $0.isCompleted && !$0.isDereliction && inYear(ScoreYear.taskDate($0)) }.count
    }
    private func reportsDone(_ m: Subordinate) -> Int {
        m.weeklyReports.filter { $0.isCompleted && inYear(ScoreYear.reportDate($0)) }.count
    }
    private func plusRecords(_ m: Subordinate) -> Int {
        m.records.filter { inYear($0.date)
            && ($0.type == .pro || $0.type == .achievement || $0.type == .improvement) }.count
    }
    private func minusRecords(_ m: Subordinate) -> Int {
        m.records.filter { inYear($0.date)
            && ($0.type == .con || $0.type == .fault || $0.type == .missOperation) }.count
    }

    // MARK: 圖表定義（畫面與分享共用同一份）

    private struct StatChart: Identifiable {
        let title: String
        let icon: String
        let color: Color
        let unit: String
        let values: [(name: String, value: Double)]
        var footer: String? = nil
        var id: String { title }
    }

    private var charts: [StatChart] {
        [
            StatChart(title: "請假時數（\(year) 年）", icon: "calendar.badge.minus", color: .orange,
                      unit: "小時", values: members.map { (name($0), leaveHours($0)) },
                      footer: "含所有假別（病假／喪假／公假等不計分假別也列入時數）。"),
            StatChart(title: "任務完成數（\(year) 年）", icon: "checklist", color: .green,
                      unit: "件", values: members.map { (name($0), Double(tasksDone($0))) },
                      footer: "以完成時間歸入年度；含兼任連動任務，不含「應做未作為（缺失）」。"),
            StatChart(title: "報告完成數（\(year) 年）", icon: "doc.text.fill", color: .purple,
                      unit: "份", values: members.map { (name($0), Double(reportsDone($0))) }),
            StatChart(title: "加分紀錄（\(year) 年）", icon: "hand.thumbsup.fill", color: .teal,
                      unit: "筆", values: members.map { (name($0), Double(plusRecords($0))) },
                      footer: "優點＋成就＋進步的紀錄筆數。"),
            StatChart(title: "扣分紀錄（\(year) 年）", icon: "hand.thumbsdown.fill", color: .red,
                      unit: "筆", values: members.map { (name($0), Double(minusRecords($0))) },
                      footer: "缺點＋缺失＋疏失的紀錄筆數。"),
            // [v25.674] 逾期、分數也照年度（評分每年 1/1 重新算）
            StatChart(title: "逾期件數（\(year) 年）", icon: "exclamationmark.triangle.fill", color: .pink,
                      unit: "件", values: members.map { (name($0), Double($0.overdueCount(year: year))) },
                      footer: "這一年到期的：逾期未完成＋逾期才完成（與逾期扣分同一套定義）。"),
            StatChart(title: "主動性分數（\(year) 年）", icon: "bolt.fill", color: .indigo,
                      unit: "分", values: members.map { (name($0), Double(proactivity[$0.id] ?? 0)) }),
            StatChart(title: "潛力分數（\(year) 年）", icon: "star.fill", color: .blue,
                      unit: "分", values: members.map { (name($0), Double(potential[$0.id] ?? 0)) }),
            // [v25.322] 總分＝主動性與潛力的平均（與部屬列表的綜合分數同一套算法）
            StatChart(title: "總分（\(year) 年）", icon: "trophy.fill",
                      color: Color(red: 0.85, green: 0.65, blue: 0.13),
                      unit: "分",
                      values: members.map {
                          (name($0),
                           ((Double(proactivity[$0.id] ?? 0) + Double(potential[$0.id] ?? 0)) / 2).rounded())
                      },
                      footer: "主動性與潛力的平均，與部屬列表左側的綜合分數一致。")
        ]
    }

    var body: some View {
        VStack(spacing: 12) {
            // 年度膠囊（[v25.674] 跟人才矩陣同一個：在部屬列表選了這些人沒有資料的年份，也看得到是哪一年）
            ScoreYearCapsules(years: availableYears)

            ForEach(charts) { c in
                statsBarCard(c)
                    .padding(.horizontal)
            }
        }
        // [v25.321] 統計分頁的工具列分享選單（矩陣分頁的匯出鈕只在矩陣分頁出現）
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    // [v25.614] 選單收起來那一輪先過，下一輪才開（照 StockLedgerCard.addLater）
                    Button { DispatchQueue.main.async { pendingExport = PendingStatExport(chartId: nil) } } label: {
                        Label("全部圖表（一張圖）", systemImage: "square.grid.2x2")
                    }
                    Divider()
                    ForEach(charts) { c in
                        Button { DispatchQueue.main.async { pendingExport = PendingStatExport(chartId: c.id) } } label: {
                            Label(c.title, systemImage: c.icon)
                        }
                    }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
        .sheet(item: $shareItem) { item in ShareSheet(items: [item.url]).appStores() }
        // [v25.327] 匯出前選「顯示名字」：全部顯示，或只顯示某個人（其他人匿名為 同仁1、同仁2…）
        .sheet(item: $pendingExport) { pending in
            NavigationStack {
                List {
                    Section {
                        Button { performExport(pending, focus: nil) } label: {
                            Label("全部顯示", systemImage: "person.3.fill")
                                .foregroundStyle(.indigo)
                        }
                    } footer: {
                        Text("只顯示某個人時，其他人的長條仍會保留（看得出相對位置），但名字以「同仁1、同仁2…」匿名；團隊平均照常顯示。")
                    }
                    Section("只顯示這個人的名字") {
                        ForEach(members) { m in
                            Button { performExport(pending, focus: name(m)) } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "person.crop.circle")
                                        .foregroundStyle(.secondary)
                                    // [v25.520] 姓名放不下改一行跑馬燈（原本會折成多行）
                                    MarqueeText(name(m)).foregroundStyle(.primary)
                                }
                            }
                        }
                    }
                }
                .navigationTitle("匯出顯示名字")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { pendingExport = nil }
                    }
                }
                // [v25.658] 方案二：分享前一定問；〔分享〕之後下一個 runloop 才關這頁、出圖
                .alert("要分享部屬統計嗎？", isPresented: statConfirmShown, presenting: statConfirm) { c in
                    Button("取消", role: .cancel) { }
                    Button("分享") { DispatchQueue.main.async { runExport(c.pending, focus: c.focus) } }
                } message: { c in
                    Text(c.message)
                }
            }
            .presentationDetents([.medium, .large])
            .appStores()
        }
    }

    /// [v25.658] 選好名字：先問（圖上有誰的名字、哪幾種分數），按〔分享〕才 runExport
    private func performExport(_ pending: PendingStatExport, focus: String?) {
        statConfirm = PendingStatConfirm(pending: pending, focus: focus, message: statConfirmMessage(pending, focus: focus))
    }

    private var statConfirmShown: Binding<Bool> {
        Binding(get: { statConfirm != nil }, set: { if !$0 { statConfirm = nil } })
    }

    /// 「這張圖會寫出 5 位同仁的名字和總分、扣分紀錄。傳出去就收不回來了，請確認收的人適合看到。」
    /// 只顯示某一位時寫那一位的名字（其他人是同仁1、同仁2…）；任務完成數、報告完成數不算分數、不點名
    private func statConfirmMessage(_ pending: PendingStatExport, focus: String?) -> String {
        let picked: [StatChart]
        if let chartId = pending.chartId, let c = charts.first(where: { $0.id == chartId }) {
            picked = [c]
        } else {
            picked = charts
        }
        let plain: Set<String> = ["任務完成數", "報告完成數"]
        let sensitive: [String] = picked.map { c in c.title.components(separatedBy: "（").first ?? c.title }
            .filter { t in !plain.contains(t) }
        let who: String = focus.map { f in "\(f)的名字（其他人寫成同仁1、同仁2…）" } ?? "\(members.count) 位同仁的名字"
        let what: String = sensitive.isEmpty ? "" : "和" + sensitive.joined(separator: "、")
        let noun: String = picked.count > 1 ? "這張圖（全部圖表）" : "這張圖"
        let rank: String = focus.map { f in "；\(f)那一條會寫排第幾名、比團隊平均高或低多少" } ?? ""
        return noun + "會寫出" + who + what + rank + "。傳出去就收不回來了，請確認收的人適合看到。"
    }

    /// 依選擇執行匯出：focus nil＝全名；有 focus＝其他成員匿名（同一次匯出中編號一致）
    @MainActor
    private func runExport(_ pending: PendingStatExport, focus: String?) {
        pendingExport = nil
        if let chartId = pending.chartId, let c = charts.first(where: { $0.id == chartId }) {
            exportChart(maskedChart(c, focus: focus), highlight: focus)
        } else {
            exportAll(focus: focus)
        }
    }

    /// 匿名化：focus 以外的成員名字換成「同仁N」。編號依 members 順序固定，
    /// 同一批匯出的每張圖編號一致（同仁1 在每張圖都是同一個人）。
    private func maskedChart(_ c: StatChart, focus: String?) -> StatChart {
        guard let focus else { return c }
        var alias: [String: String] = [:]
        var n = 0
        for m in members {
            let mn = name(m)
            guard mn != focus, alias[mn] == nil else { continue }
            n += 1
            alias[mn] = "同仁\(n)"
        }
        return StatChart(title: c.title, icon: c.icon, color: c.color, unit: c.unit,
                         values: c.values.map { (alias[$0.name] ?? $0.name, $0.value) },
                         footer: c.footer)
    }

    /// 橫條圖卡：依數值大到小排序、零值不畫（全部為零顯示空狀態提示）。
    /// forExport＝分享渲染版：隱藏右上小分享鈕。
    /// [v25.395] highlight：指定某個名字要被強調（只挑一個人匯出時用）。
    /// 做法是「聚光燈」——被指定的那位維持原本的主題色，其餘的條淡化到 0.28，
    /// 名字與數值也一併加粗上色。只把某一條變色是不夠的：十幾條同色條並排時，
    /// 單靠一條的色差在縮圖上根本看不出來，要把其他人壓暗才會跳出來。
    @ViewBuilder
    private func statsBarCard(_ c: StatChart, forExport: Bool = false,
                              highlight: String? = nil) -> some View {
        // [v25.322] 團隊平均：對「全部成員」取平均（含 0 值的人，才是真平均），
        // 以灰色條插進排序裡當對照基準
        let avg = c.values.isEmpty ? 0 : c.values.reduce(0.0) { $0 + $1.value } / Double(c.values.count)
        let withAvg = c.values.filter { $0.value > 0 }
            + (avg > 0 ? [(name: "團隊平均", value: avg)] : [])
        let sorted = withAvg.sorted { $0.value > $1.value }
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Capsule()
                    .fill(LinearGradient(colors: [c.color, c.color.opacity(0.55)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 4, height: 16)
                Image(systemName: c.icon)
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(c.color)
                Text(c.title).font(.subheadline.weight(.bold))
                if let h = highlight {
                    Text(h)
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 7).padding(.vertical, 2.5)
                        .background(c.color.opacity(0.15))
                        .foregroundStyle(c.color)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(c.color.opacity(0.35), lineWidth: 0.8))
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer()
                // [v25.321] 單張圖卡的小分享鈕
                if !forExport {
                    Button { pendingExport = PendingStatExport(chartId: c.id) } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(c.color)
                            .padding(5)
                            .background(c.color.opacity(0.10), in: Circle())
                    }
                    .buttonStyle(.borderless)
                }
            }
            if sorted.isEmpty {
                Text("此範圍沒有資料")
                    .font(.caption).foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 10)
            } else {
                Chart(Array(sorted.enumerated()), id: \.offset) { _, item in
                    BarMark(
                        x: .value(c.unit, item.value),
                        y: .value("成員", item.name)
                    )
                    .foregroundStyle(barStyle(item.name, chart: c, highlight: highlight))
                    .cornerRadius(3)
                    .annotation(position: .trailing, spacing: 4) {
                        let on = (highlight != nil && item.name == highlight)
                        Text(item.value == item.value.rounded()
                             ? String(format: "%.0f", item.value)
                             : String(format: "%.1f", item.value))
                            .font(.system(size: on ? 10 : 9, weight: on ? .heavy : .semibold))
                            .foregroundStyle(on ? c.color : Color.secondary)
                    }
                }
                .chartXAxis {
                    AxisMarks { _ in AxisGridLine() }
                }
                // [v25.395] 被強調的那個人，左側的名字也要加粗上色——
                // 只有條變色的話，看圖的人得先自己數到第幾條才知道是誰
                .chartYAxis {
                    AxisMarks(preset: .aligned, position: .leading) { value in
                        AxisValueLabel {
                            if let n = value.as(String.self) {
                                let on = (highlight != nil && n == highlight)
                                Text(n)
                                    .font(.system(size: on ? 11 : 10,
                                                  weight: on ? .heavy : .regular))
                                    .foregroundStyle(on ? c.color : Color.secondary)
                            }
                        }
                    }
                }
                .frame(height: max(60, CGFloat(sorted.count) * 30))
                if let rank = rankLine(highlight, in: sorted, unit: c.unit) {
                    Text(rank)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(c.color)
                }
            }
            if let footer = c.footer {
                Text(footer).font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(14)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
    }

    /// 條的填色。團隊平均永遠是灰的（它是基準不是人）；有指定強調對象時，
    /// 其餘的人壓到 0.28 當背景。沒有指定就維持原本全部同色。
    private func barStyle(_ name: String, chart c: StatChart,
                          highlight: String?) -> AnyShapeStyle {
        if name == "團隊平均" { return AnyShapeStyle(Color(.systemGray2).gradient) }
        guard let highlight else { return AnyShapeStyle(c.color.gradient) }
        return name == highlight
            ? AnyShapeStyle(c.color.gradient)
            : AnyShapeStyle(c.color.opacity(0.28).gradient)
    }

    /// 強調對象在這張圖裡排第幾。只挑一個人匯出時，「第幾名」往往才是真正想問的事。
    /// 名次不把「團隊平均」那條算進去——它不是人。
    private func rankLine(_ highlight: String?,
                          in sorted: [(name: String, value: Double)],
                          unit: String) -> String? {
        guard let highlight else { return nil }
        let people = sorted.filter { $0.name != "團隊平均" }
        guard let idx = people.firstIndex(where: { $0.name == highlight }) else {
            // 值為 0 的人不會進圖（statsBarCard 會濾掉），這時講清楚比留白好
            return highlight + "：此項目沒有資料"
        }
        let value = people[idx].value
        let valueText = value == value.rounded()
            ? String(format: "%.0f", value) : String(format: "%.1f", value)
        var line = highlight + "：\(valueText) \(unit)・第 \(idx + 1) 名／共 \(people.count) 人"
        if let avg = sorted.first(where: { $0.name == "團隊平均" })?.value, avg > 0 {
            let diff = value - avg
            let diffText = abs(diff) == abs(diff).rounded()
                ? String(format: "%.0f", abs(diff)) : String(format: "%.1f", abs(diff))
            line += diff >= 0 ? "・高於團隊平均 \(diffText)" : "・低於團隊平均 \(diffText)"
        }
        return line
    }

    // MARK: 分享（單張圖卡／全部圖表；規格對齊全 App：寬 420、scale ≥3、JPG 0.95、戳記）

    private static let statsStampFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd_HHmm"; return f
    }()
    private static let statsDisplayStampFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "yyyy/M/d HH:mm"; return f
    }()

    @MainActor
    private func renderAndShare(_ content: some View, baseName: String) {
        let framed = content
            .frame(width: 420)
            .padding(16)
            .background(Color(.systemGroupedBackground))
            .environmentObject(lifeStore)
        let renderer = ImageRenderer(content: framed)
        var measured = CGSize.zero
        renderer.render { size, _ in measured = size }
        renderer.scale = ImageExportLimits.safeScale(for: measured)
        guard let ui = renderer.uiImage, !ImageExportLimits.isBlank(ui),
              let data = ui.jpegData(compressionQuality: 0.95) else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(baseName)_\(Self.statsStampFmt.string(from: Date())).jpg")
        do {
            try data.write(to: url)
            shareItem = MatrixShareURL(url: url)
        } catch { }
    }

    @MainActor
    private func exportChart(_ c: StatChart, highlight: String? = nil) {
        let content = VStack(alignment: .leading, spacing: 10) {
            statsBarCard(c, forExport: true, highlight: highlight)
            Text("美好人生・\(Self.statsDisplayStampFmt.string(from: Date())) 匯出")
                .font(.caption2).foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        let safe = c.title.components(separatedBy: CharacterSet(charactersIn: "（）/ ")).joined()
        renderAndShare(content, baseName: "部屬統計_\(safe)")
    }

    @MainActor
    private func exportAll(focus: String? = nil) {
        let content = VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("📊 部屬統計圖表｜\(year) 年")
                    .font(.subheadline.weight(.semibold))
                Spacer()
            }
            ForEach(charts.map { maskedChart($0, focus: focus) }) { c in
                statsBarCard(c, forExport: true, highlight: focus)
            }
            Text("美好人生・\(Self.statsDisplayStampFmt.string(from: Date())) 匯出")
                .font(.caption2).foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        renderAndShare(content, baseName: "部屬統計_全部圖表")
    }
}

// MARK: - [v25.597 轉組織 v4] 人才矩陣「留停中」（judge §7 v4：留停不算請假、不扣分；只在 App 內，小工具、通知不寫）

/// 今天留停中的同仁名字下面那一顆「留停中・不扣分」（其他人不佔位置）。要退回這一件：刪這個 struct 與列表那一行
private struct TalentAwayBadge: View {
    let personId: UUID

    private var text: String? {
        OrgMovePlan.talentAwayBadge(personId: personId, todayKey: OrgMovePlan.dayKey(Date()))
    }

    var body: some View {
        if let t = text {
            Text(t + "・不扣分")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(Color.secondary.opacity(0.12))
                .clipShape(Capsule())
        }
    }
}
