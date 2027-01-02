import SwiftUI

// MARK: - [v25.713] 開始充電：電費分兩次填
//
// 插槍時在記帳表單（汽車・電費）填起始電量 %、里程，按〔開始充電，充完再補〕先存起來；
// 記帳頁最上面（總覽、變動支出）留一張「充電中」卡片，這時候還不算支出。
// 充完點卡片，補結束 %、度數、金額，按〔新增〕才變成正式的電費（存成 Expense 照舊寫 evFromPct、evOdometer、evToPct、evKwh）。
// • 只存在這支手機（UserDefaults lifegood_ev_charging_v1）：不上 iCloud、不進備份、不上小工具／通知／手錶／鎖定畫面。
// • 一台車同時只有一筆充電中；同一台車再按〔開始充電〕會先問要不要換掉之前那一筆。
// • 插槍時已經填好的（充電站、付款、備註、照片、自己打的名稱或金額）一起留著，充完打開時帶回去。
// • 充電中那一筆的 id 就是存成電費那一筆的 id（照片檔名跟著同一個 id）。
// • Expense 一個欄位都沒加。

/// 一筆充電中（還沒補完、還不算支出）
struct EVChargingSession: Codable, Identifiable, Equatable {
    var id: UUID
    var vehicleId: UUID
    /// 開始充電的時間（表單的日期欄；充完存成電費時也是這個日期）
    var startedAt: Date
    var fromPct: Double?
    var odometer: Double?
    // 插槍時已經填好的（都是選填，有填才有）
    var title: String?
    var placeName: String?
    var placeAddress: String?
    var placeLatitude: Double?
    var placeLongitude: Double?
    var cardId: UUID?
    var bankId: UUID?
    var bankCurrency: String?
    var note: String?
    var photoFileNames: [String]?
    /// 自己打的金額（原幣，currencyCode）；上次在這家帶進來、沒改過的不算
    var amount: Double?
    var currencyCode: String?
    var kwh: Double?
    var toPct: Double?
    var updatedAt: Date

    /// 點卡片打開的記帳表單：跟從車子頁記電費同一份（汽車・電費、直接顯示車輛區），日期是開始充電那時候。
    /// @MainActor：AddVehicleView 是 View（主執行緒）；同 VehicleCardData.backfillPreset
    @MainActor
    static func finishPreset(_ s: EVChargingSession) -> AddExpensePreset {
        var p = AddVehicleView.makeVariablePreset(for: .electricity, vehicleId: s.vehicleId)
        p.date = s.startedAt
        return p
    }
}

/// 充電中的那幾筆（只存這支手機）
final class EVChargingStore: ObservableObject {
    static let shared = EVChargingStore()
    static let key = "lifegood_ev_charging_v1"

    @Published private(set) var sessions: [EVChargingSession] = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        sessions = Self.decode(defaults.data(forKey: Self.key))
    }

    /// 開始充電、先存著：同一個 id 換新的；同一台車的另一筆拿掉（已經問過要換掉），那一筆的照片沒被這一筆接走的刪掉
    func save(_ s: EVChargingSession) {
        let keep = Set(s.photoFileNames ?? [])
        for old in sessions where old.id != s.id && old.vehicleId == s.vehicleId {
            for name in old.photoFileNames ?? [] where !keep.contains(name) { Expense.deletePhoto(name) }
        }
        var next = sessions.filter { $0.id != s.id && $0.vehicleId != s.vehicleId }
        next.append(s)
        next.sort { $0.startedAt < $1.startedAt }
        sessions = next
        persist()
    }

    /// 補完、存成電費了：拿掉（照片已經是那一筆電費的，不刪）
    func finish(_ id: UUID) {
        guard sessions.contains(where: { $0.id == id }) else { return }
        sessions.removeAll { $0.id == id }
        persist()
    }

    /// 不記這次充電：拿掉，照片一起刪
    func discard(_ id: UUID) {
        guard let s = sessions.first(where: { $0.id == id }) else { return }
        for name in s.photoFileNames ?? [] { Expense.deletePhoto(name) }
        sessions.removeAll { $0.id == id }
        persist()
    }

    /// 設定「清除所有資料」（ExpenseStore.clearAll 叫）
    func clearAll() {
        for s in sessions {
            for name in s.photoFileNames ?? [] { Expense.deletePhoto(name) }
        }
        sessions = []
        persist()
    }

    private func persist() {
        if sessions.isEmpty {
            defaults.removeObject(forKey: Self.key)
        } else if let data = try? JSONEncoder().encode(sessions) {
            defaults.set(data, forKey: Self.key)
        }
    }

    /// 一筆讀不出來（以後的版本多了欄位型別不合）不要整包丟掉
    private static func decode(_ data: Data?) -> [EVChargingSession] {
        guard let data else { return [] }
        if let all = try? JSONDecoder().decode([EVChargingSession].self, from: data) { return all }
        let boxes = (try? JSONDecoder().decode([LossyBox].self, from: data)) ?? []
        return boxes.compactMap(\.value)
    }

    private struct LossyBox: Decodable {
        let value: EVChargingSession?
        init(from decoder: Decoder) throws {
            value = try? EVChargingSession(from: decoder)
        }
    }
}

// MARK: - 字

enum EVChargingText {
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let dayTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "M/d HH:mm"
        return f
    }()

    /// 「14:05 開始」「昨天 22:10 開始」「1/2 14:05 開始」
    static func started(_ d: Date, now: Date, calendar cal: Calendar = .current) -> String {
        if cal.isDate(d, inSameDayAs: now) { return timeFormatter.string(from: d) + " 開始" }
        if let y = cal.date(byAdding: .day, value: -1, to: now), cal.isDate(d, inSameDayAs: y) {
            return "昨天 " + timeFormatter.string(from: d) + " 開始"
        }
        return dayTimeFormatter.string(from: d) + " 開始"
    }

    /// 「剛開始」「已 35 分」「已 1 小時 20 分」「已 2 天 3 小時」；開始時間填在以後的：nil
    static func elapsed(from d: Date, to now: Date) -> String? {
        let seconds = now.timeIntervalSince(d)
        guard seconds >= 0, seconds.isFinite else { return nil }
        let mins = Int(seconds / 60)
        if mins < 1 { return "剛開始" }
        if mins < 60 { return "已 \(mins) 分" }
        let h = mins / 60, m = mins % 60
        if h < 24 { return m == 0 ? "已 \(h) 小時" : "已 \(h) 小時 \(m) 分" }
        let days = h / 24, hh = h % 24
        return hh == 0 ? "已 \(days) 天" : "已 \(days) 天 \(hh) 小時"
    }

    /// 「30%」「30.5%」
    static func pct(_ v: Double) -> String {
        v == v.rounded() ? "\(Int(v))%" : String(format: "%.1f%%", v)
    }

    /// 「12,345」
    static func km(_ v: Double) -> String {
        FinanceItemText.number(v.rounded(), digits: 0)
    }

    /// 「從 30%・里程 12,345 公里」；都沒填：nil
    static func facts(_ s: EVChargingSession) -> String? {
        var parts: [String] = []
        if let p = s.fromPct { parts.append("從 " + pct(p)) }
        if let k = s.odometer { parts.append("里程 " + km(k) + " 公里") }
        return parts.isEmpty ? nil : parts.joined(separator: "・")
    }

    /// 「14:05 開始・已 1 小時 20 分」
    static func timeLine(_ s: EVChargingSession, now: Date) -> String {
        var parts = [started(s.startedAt, now: now)]
        if let e = elapsed(from: s.startedAt, to: now) { parts.append(e) }
        return parts.joined(separator: "・")
    }

    /// 「14:05 開始・從 30%・里程 12,345 公里」（記帳表單裡提到那一筆時）
    static func summary(_ s: EVChargingSession, now: Date) -> String {
        [started(s.startedAt, now: now), facts(s)].compactMap { $0 }.joined(separator: "・")
    }
}

// MARK: - 樣式

enum EVChargingStyle {
    /// 充電的青色：淺色模式用深一點的（白底上看得清楚），深色模式用系統青
    static let tint = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark ? UIColor.systemTeal : UIColor(red: 0.0, green: 0.45, blue: 0.52, alpha: 1)
    })
}

// MARK: - 記帳頁最上面的「充電中」卡片

/// 總覽（card：一張一張圓角卡）、變動支出（row：清單裡的列）共用；沒有充電中就什麼都不畫
struct EVChargingCards: View {
    enum Style { case card, row }

    @ObservedObject private var charging = EVChargingStore.shared
    @EnvironmentObject private var financeStore: FinanceStore
    let style: Style
    let onOpen: (EVChargingSession) -> Void
    let onDiscard: (EVChargingSession) -> Void

    var body: some View {
        ForEach(charging.sessions) { s in
            let name = financeStore.vehicles.first(where: { $0.id == s.vehicleId })?.name
            EVChargingRow(session: s, vehicleName: name, card: style == .card,
                          onOpen: { name == nil ? onDiscard(s) : onOpen(s) },
                          onDiscard: { onDiscard(s) })
        }
    }
}

/// 一筆充電中：點一下補上結束；長按、往左滑可以〔不記這次充電〕
struct EVChargingRow: View {
    let session: EVChargingSession
    /// nil：那台車已經不在了（點了只問要不要拿掉）
    let vehicleName: String?
    /// 總覽的圓角卡（整張卡都點得到、長按整張浮起來）；false＝清單裡的列
    let card: Bool
    let onOpen: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "bolt.car.fill")
                    .font(.title3)
                    .foregroundStyle(EVChargingStyle.tint)
                    .frame(width: 30)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("充電中")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(EVChargingStyle.tint)
                        Text(vehicleName ?? "車子已經不在了")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(vehicleName == nil ? Color.secondary : Color.primary)
                            .lineLimit(1)
                    }
                    TimelineView(.everyMinute) { ctx in
                        Text(EVChargingText.timeLine(session, now: ctx.date))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let facts = EVChargingText.facts(session) {
                        Text(facts)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(vehicleName == nil ? "點一下拿掉這一筆" : "點一下補結束 %、度數、金額（還不算支出）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(card ? 14 : 0)
            .background {
                if card {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(.secondarySystemGroupedBackground))
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(EVChargingStyle.tint.opacity(0.35), lineWidth: 1)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: card ? 16 : 0, style: .continuous))
        }
        .buttonStyle(.plain)
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: card ? 16 : 8, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityHint(vehicleName == nil ? "點兩下拿掉這一筆" : "點兩下補上結束電量、度數和金額")
        .accessibilityAction(named: "不記這次充電") { onDiscard() }
        .contextMenu {
            if vehicleName != nil {
                Button { onOpen() } label: { Label("補上結束", systemImage: "square.and.pencil") }
            }
            Button(role: .destructive) { onDiscard() } label: { Label("不記這次充電", systemImage: "trash") }
        }
        // 不用 role: .destructive：那會讓清單一按就把這列滑掉，按〔取消〕也回不來（坑 #12）；改用紅色 tint，按了先問
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button { onDiscard() } label: { Label("不記這次充電", systemImage: "trash") }
                .tint(.red)
        }
    }
}

// MARK: - 補上結束的表單、〔不記這次充電〕的確認（掛在頁面根層：掛在清單的列上會被回收）

struct EVChargingSheets: ViewModifier {
    @Binding var finishing: EVChargingSession?
    @Binding var discarding: EVChargingSession?

    func body(content: Content) -> some View {
        content
            .sheet(item: $finishing) { s in
                AddExpenseView(expenseType: .variable, preset: EVChargingSession.finishPreset(s), chargingSession: s)
                    .appStores()
            }
            .confirmationDialog("不記這次充電？", isPresented: discardShown, titleVisibility: .visible,
                                presenting: discarding) { s in
                Button("不記這次充電", role: .destructive) { EVChargingStore.shared.discard(s.id) }
                Button("取消", role: .cancel) {}
            } message: { s in
                Text(Self.discardMessage(s))
            }
    }

    private var discardShown: Binding<Bool> {
        Binding(get: { discarding != nil }, set: { if !$0 { discarding = nil } })
    }

    private static func discardMessage(_ s: EVChargingSession) -> String {
        let head = EVChargingText.started(s.startedAt, now: Date()) + "的這次充電會拿掉，不會記成電費"
        return (s.photoFileNames ?? []).isEmpty ? head + "。" : head + "，拍的照片一起刪掉。"
    }
}

/// 記帳表單：同一台車已經有一筆充電中，又按〔開始充電〕時先問
struct EVChargingReplaceDialog: ViewModifier {
    @Binding var ask: EVChargingSession?
    let onConfirm: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog("換掉之前那一筆充電中？", isPresented: shown, titleVisibility: .visible,
                                   presenting: ask) { _ in
            Button("換成這一次") { onConfirm() }
            Button("取消", role: .cancel) {}
        } message: { s in
            Text("這台車還有一筆充電中（" + EVChargingText.summary(s, now: Date()) + "），還沒補完。換成這一次的話，那一次不會記成電費"
                 + ((s.photoFileNames ?? []).isEmpty ? "。" : "，那一次拍的照片也會刪掉。"))
        }
    }

    private var shown: Binding<Bool> {
        Binding(get: { ask != nil }, set: { if !$0 { ask = nil } })
    }
}
