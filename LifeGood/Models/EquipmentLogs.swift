import SwiftUI

// MARK: - [v25.691] 機台時間軸的自訂項目（Change 等）
//
// 使用者 12/15：機台詳情時間軸右上＋只有 PM 停機、PM 完成復機（和警報）可以選，想多一個「Change」，把參數、硬體變更記下來；
// 而且要在進階設定自己新增、刪除項目，設定圖案和顏色。
//
// 存法照 v25.643 機台停用（EquipmentStatus）：ManagedEquipment、EquipmentPMRecord 一個欄位都沒加——還沒更新的 iPhone／iPad
// 存一次機台池會用自己的欄位清單整包重寫、洗掉不認得的欄位；另外兩個鍵它不認得、不會碰。
// • life_equipment_logs_v1：一筆一筆的紀錄（EquipmentLog，最上層是陣列）
// • life_equipment_log_kinds_v1：項目設定（EquipmentLogKind，最上層是陣列）。出廠四種寫在程式裡（EquipmentLogDefaults）、
//   不寫進去；這一包只存「改過的出廠項目」和「自己加的」，剛升級、什麼都沒改的那台不會推一個空陣列上去
// 兩包都照 id＋updatedAt 合併（iCloud 增量、第一次同步〔合併〕、備份合併匯入共用 CompetencyCoding.mergeList）。
// 刪除不拿掉那一筆，改成墓碑＋新的 updatedAt：另一台還沒同步的舊那份才不會把它長回來。
// 每一筆的 extra 收以後版本多加的欄位，這台存一次不會洗掉。
//
// PM 停機、PM 完成復機、警報照舊存在機台上（pmRecords、alarms），這裡只管它們的圖案、顏色、＋選單的順序和要不要放；
// 名字不能改（停機、復機切出保養區間，警報自動掛任務給負責人，意思不能變）。
// 隱私：這裡的字只在 App 內頁；通知、小工具、手錶、鎖定畫面、靈動島、App Group 一個字都沒加。
//
// 要退回這一件：刪這個檔案、EquipmentLogViews.swift，以及 LifeStore、CloudSyncManager、UnifiedExport、SettingsView、
// SubordinateEquipmentView、EquipmentExport 裡標 [v25.691] 的那幾行（兩個新檔的 pbx 也要拿掉）。

/// 時間軸上的一種項目（進階設定 → 機台時間軸項目）
struct EquipmentLogKind: Codable, Equatable, Identifiable {
    static let syncKey = "life_equipment_log_kinds_v1"

    /// 出廠四種是固定代號（pmShutdown、pmRestored、alarm 跟 TimelineQuickAddKind 的 rawValue 一樣；change）；自己加的是 UUID 字串
    var id: String
    /// 名字（PM 停機、PM 完成復機、警報這三種不能改：畫的時候一律用出廠的名字）
    var name: String
    /// SF Symbols 的名字
    var icon: String
    /// 色票代碼（EquipmentLogPalette.keys）
    var color: String
    /// ＋選單、設定頁的順序（小的在前）
    var order: Int
    /// 拿掉了：出廠的＝不放在＋選單（設定頁可以加回來）；自己加的＝刪掉（墓碑，不再列）。已經記的紀錄都照留
    var removed: Bool
    /// 名字、圖案、顏色上次改的時間（distantPast＝沒改過；讀到 nil 也當 distantPast）
    var updatedAt: Date?
    /// 順序上次改的時間（nil＝跟 updatedAt 一樣）
    var orderAt: Date?
    /// 拿掉、加回來上次改的時間（nil＝跟 updatedAt 一樣）
    var removedAt: Date?
    /// 以後的版本多加的欄位原樣留著、原樣寫回（這台存一次不會洗掉）
    var extra: [String: JSONValue]?

    init(id: String, name: String, icon: String, color: String, order: Int,
         removed: Bool = false, updatedAt: Date? = nil, orderAt: Date? = nil, removedAt: Date? = nil,
         extra: [String: JSONValue]? = nil) {
        self.id = id
        self.name = name
        self.icon = icon
        self.color = color
        self.order = order
        self.removed = removed
        self.updatedAt = updatedAt
        self.orderAt = orderAt
        self.removedAt = removedAt
        self.extra = extra
    }

    /// 三組各自的時間（合併時各取後改的）
    var styleStamp: Date { updatedAt ?? .distantPast }
    var orderStamp: Date { orderAt ?? updatedAt ?? .distantPast }
    var removedStamp: Date { removedAt ?? updatedAt ?? .distantPast }
}

extension EquipmentLogKind {
    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, name, icon, color, order, removed, updatedAt, orderAt, removedAt
    }
    static let knownKeys: Set<String> = Set(CodingKeys.allCases.map { $0.rawValue })

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)          // 解不開＝這一筆丟掉（lossyDecodeArray 逐筆）
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        icon = (try? c.decodeIfPresent(String.self, forKey: .icon)) ?? ""
        color = (try? c.decodeIfPresent(String.self, forKey: .color)) ?? ""
        order = (try? c.decodeIfPresent(Int.self, forKey: .order)) ?? 0
        removed = (try? c.decodeIfPresent(Bool.self, forKey: .removed)) ?? false
        updatedAt = try? c.decodeIfPresent(Date.self, forKey: .updatedAt)
        orderAt = try? c.decodeIfPresent(Date.self, forKey: .orderAt)
        removedAt = try? c.decodeIfPresent(Date.self, forKey: .removedAt)
        extra = CompetencyCoding.readExtra(decoder, known: Self.knownKeys)
    }

    func encode(to encoder: Encoder) throws {
        try CompetencyCoding.writeExtra(extra, encoder, known: Self.knownKeys)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(icon, forKey: .icon)
        try c.encode(color, forKey: .color)
        try c.encode(order, forKey: .order)
        try c.encode(removed, forKey: .removed)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
        try c.encodeIfPresent(orderAt, forKey: .orderAt)
        try c.encodeIfPresent(removedAt, forKey: .removedAt)
    }

    /// 照 id 合併（iCloud 增量、備份合併匯入共用）；只有一邊有就留著。
    /// 同一種分三組各取後改的：名字圖案顏色看 updatedAt、順序看 orderAt、拿掉加回來看 removedAt（一樣新留 mine）——
    /// 一台拖曳換順序、另一台同時換顏色，兩邊改的都留得住；刪掉的墓碑不會被另一台換顏色長回來
    static func merged(_ mine: [EquipmentLogKind], _ other: [EquipmentLogKind]) -> [EquipmentLogKind] {
        var out: [EquipmentLogKind] = mine
        var index: [String: Int] = [:]
        for (i, k) in out.enumerated() { index[k.id] = i }
        for o in other {
            if let i = index[o.id] {
                out[i] = combined(out[i], o)
            } else {
                index[o.id] = out.count
                out.append(o)
            }
        }
        return out
    }

    /// 同一種的兩份合成一份（a＝mine，一樣新留 a）
    static func combined(_ a: EquipmentLogKind, _ b: EquipmentLogKind) -> EquipmentLogKind {
        var r: EquipmentLogKind = a
        if b.styleStamp > a.styleStamp {
            r.name = b.name
            r.icon = b.icon
            r.color = b.color
            r.updatedAt = b.updatedAt
            r.extra = b.extra
        }
        if b.orderStamp > a.orderStamp {
            r.order = b.order
            r.orderAt = b.orderStamp
        } else {
            r.orderAt = a.orderStamp
        }
        if b.removedStamp > a.removedStamp {
            r.removed = b.removed
            r.removedAt = b.removedStamp
        } else {
            r.removedAt = a.removedStamp
        }
        return r
    }
}

/// 機台時間軸上的一筆自訂紀錄（Change 等）。PM、警報不在這裡（照舊存在機台上）
struct EquipmentLog: Codable, Equatable, Identifiable {
    static let syncKey = "life_equipment_logs_v1"

    let id: UUID
    /// 哪一台（ManagedEquipment.id）
    var equipmentId: UUID
    /// 哪一種（EquipmentLogKind.id）
    var kindId: String
    /// 記的那一刻那一種的名字、圖案、顏色：另一台還沒同步到那一種、或讀不到那一種時照這個畫
    var kindName: String
    var kindIcon: String
    var kindColor: String
    /// 發生時間（含時分）
    var date: Date
    /// 內容（改了哪個參數、換了什麼零件…）
    var note: String
    /// 刪掉了（墓碑：不再列；另一台還沒同步的舊那份不會把它長回來）
    var deleted: Bool
    /// 寫入一律填；讀到 nil 當 distantPast
    var updatedAt: Date?
    /// 以後的版本多加的欄位原樣留著、原樣寫回
    var extra: [String: JSONValue]?

    init(id: UUID = UUID(), equipmentId: UUID, kindId: String, kindName: String, kindIcon: String,
         kindColor: String, date: Date, note: String, deleted: Bool = false,
         updatedAt: Date? = nil, extra: [String: JSONValue]? = nil) {
        self.id = id
        self.equipmentId = equipmentId
        self.kindId = kindId
        self.kindName = kindName
        self.kindIcon = kindIcon
        self.kindColor = kindColor
        self.date = date
        self.note = note
        self.deleted = deleted
        self.updatedAt = updatedAt
        self.extra = extra
    }
}

extension EquipmentLog {
    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, equipmentId, kindId, kindName, kindIcon, kindColor, date, note, deleted, updatedAt
    }
    static let knownKeys: Set<String> = Set(CodingKeys.allCases.map { $0.rawValue })

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)                     // 解不開＝這一筆丟掉（lossyDecodeArray 逐筆）
        equipmentId = try c.decode(UUID.self, forKey: .equipmentId)   // 不知道是哪一台＝這一筆丟掉
        kindId = (try? c.decodeIfPresent(String.self, forKey: .kindId)) ?? ""
        kindName = (try? c.decodeIfPresent(String.self, forKey: .kindName)) ?? ""
        kindIcon = (try? c.decodeIfPresent(String.self, forKey: .kindIcon)) ?? ""
        kindColor = (try? c.decodeIfPresent(String.self, forKey: .kindColor)) ?? ""
        date = (try? c.decodeIfPresent(Date.self, forKey: .date)) ?? .distantPast
        note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
        deleted = (try? c.decodeIfPresent(Bool.self, forKey: .deleted)) ?? false
        updatedAt = try? c.decodeIfPresent(Date.self, forKey: .updatedAt)
        extra = CompetencyCoding.readExtra(decoder, known: Self.knownKeys)
    }

    func encode(to encoder: Encoder) throws {
        try CompetencyCoding.writeExtra(extra, encoder, known: Self.knownKeys)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(equipmentId, forKey: .equipmentId)
        try c.encode(kindId, forKey: .kindId)
        try c.encode(kindName, forKey: .kindName)
        try c.encode(kindIcon, forKey: .kindIcon)
        try c.encode(kindColor, forKey: .kindColor)
        try c.encode(date, forKey: .date)
        try c.encode(note, forKey: .note)
        try c.encode(deleted, forKey: .deleted)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
    }

    /// 照 id 合併：同一筆取 updatedAt 新的（一樣新留 mine；墓碑比它舊的那份新就贏）；只有一邊有就留著
    static func merged(_ mine: [EquipmentLog], _ other: [EquipmentLog]) -> [EquipmentLog] {
        CompetencyCoding.mergeList(mine, other, key: { $0.id }, stamp: { $0.updatedAt ?? .distantPast }) ?? []
    }
}

// MARK: - 出廠的四種

enum EquipmentLogDefaults {
    static let pmShutdown = "pmShutdown"
    static let pmRestored = "pmRestored"
    static let alarm = "alarm"
    static let change = "change"

    /// 出廠四種（順序就是＋選單原本的順序，Change 接在警報後面）
    static let kinds: [EquipmentLogKind] = [
        EquipmentLogKind(id: pmShutdown, name: "PM 停機", icon: "pause.fill", color: "orange", order: 0),
        EquipmentLogKind(id: pmRestored, name: "PM 完成復機", icon: "checkmark", color: "green", order: 1),
        EquipmentLogKind(id: alarm, name: "警報", icon: "bell.fill", color: "red", order: 2),
        EquipmentLogKind(id: change, name: "Change", icon: "slider.horizontal.3", color: "blue", order: 3)
    ]

    /// 內建三種：存在機台上的 PM、警報（名字不能改；拿掉只是不放在＋選單）
    static func isBuiltin(_ id: String) -> Bool {
        id == pmShutdown || id == pmRestored || id == alarm
    }

    /// 出廠四種（拿掉＝不放在＋選單，可以加回來；自己加的拿掉＝刪掉）
    static func isDefault(_ id: String) -> Bool {
        isBuiltin(id) || id == change
    }

    static func defaultKind(_ id: String) -> EquipmentLogKind? {
        kinds.first { $0.id == id }
    }

    /// ＋選單用的圖示：出廠三種沒換圖案時用原本選單那一顆（實心圓、有小點的鈴）；換過、或自己加的就用選的那一個
    static func menuIcon(id: String, icon: String) -> String {
        if id == pmShutdown && icon == "pause.fill" { return "pause.circle.fill" }
        if id == pmRestored && icon == "checkmark" { return "checkmark.circle.fill" }
        if id == alarm && icon == "bell.fill" { return "bell.badge.fill" }
        return icon
    }
}

// MARK: - 色票、圖案

/// 設定頁能選的顏色（存代碼；讀不懂的代碼一律畫藍色）
enum EquipmentLogPalette {
    static let keys: [String] = ["blue", "teal", "cyan", "mint", "green", "yellow", "orange",
                                 "red", "pink", "purple", "indigo", "brown", "gray"]

    static func color(_ key: String) -> Color {
        switch key {
        case "teal": return .teal
        case "cyan": return .cyan
        case "mint": return .mint
        case "green": return .green
        case "yellow": return .yellow
        case "orange": return .orange
        case "red": return .red
        case "pink": return .pink
        case "purple": return .purple
        case "indigo": return .indigo
        case "brown": return .brown
        case "gray": return .gray
        default: return .blue
        }
    }

    /// 給 VoiceOver 念的名字
    static func label(_ key: String) -> String {
        switch key {
        case "teal": return "藍綠"
        case "cyan": return "青色"
        case "mint": return "薄荷綠"
        case "green": return "綠色"
        case "yellow": return "黃色"
        case "orange": return "橘色"
        case "red": return "紅色"
        case "pink": return "粉紅"
        case "purple": return "紫色"
        case "indigo": return "靛色"
        case "brown": return "咖啡色"
        case "gray": return "灰色"
        default: return "藍色"
        }
    }
}

/// 設定頁能選的一個圖案（SF Symbols 名字＋給 VoiceOver 念的名字）
struct EquipmentLogIconChoice: Identifiable, Hashable {
    let symbol: String
    let label: String
    var id: String { symbol }

    /// 只放 iOS 17 一定有的符號；出廠三種原本的圖案也在裡面（換掉之後還換得回來）
    static let all: [EquipmentLogIconChoice] = [
        EquipmentLogIconChoice(symbol: "slider.horizontal.3", label: "參數"),
        EquipmentLogIconChoice(symbol: "gearshape.fill", label: "齒輪"),
        EquipmentLogIconChoice(symbol: "gearshape.2.fill", label: "兩個齒輪"),
        EquipmentLogIconChoice(symbol: "wrench.fill", label: "扳手"),
        EquipmentLogIconChoice(symbol: "wrench.and.screwdriver.fill", label: "工具"),
        EquipmentLogIconChoice(symbol: "hammer.fill", label: "鎚子"),
        EquipmentLogIconChoice(symbol: "screwdriver.fill", label: "起子"),
        EquipmentLogIconChoice(symbol: "cpu", label: "晶片"),
        EquipmentLogIconChoice(symbol: "memorychip", label: "記憶體"),
        EquipmentLogIconChoice(symbol: "bolt.fill", label: "電"),
        EquipmentLogIconChoice(symbol: "powerplug.fill", label: "插頭"),
        EquipmentLogIconChoice(symbol: "thermometer", label: "溫度"),
        EquipmentLogIconChoice(symbol: "drop.fill", label: "水"),
        EquipmentLogIconChoice(symbol: "wind", label: "風"),
        EquipmentLogIconChoice(symbol: "flame.fill", label: "火"),
        EquipmentLogIconChoice(symbol: "arrow.triangle.2.circlepath", label: "更換"),
        EquipmentLogIconChoice(symbol: "arrow.left.arrow.right", label: "對調"),
        EquipmentLogIconChoice(symbol: "arrow.up.arrow.down", label: "調高調低"),
        EquipmentLogIconChoice(symbol: "shippingbox.fill", label: "零件"),
        EquipmentLogIconChoice(symbol: "testtube.2", label: "試管"),
        EquipmentLogIconChoice(symbol: "waveform.path.ecg", label: "波形"),
        EquipmentLogIconChoice(symbol: "chart.line.uptrend.xyaxis", label: "趨勢"),
        EquipmentLogIconChoice(symbol: "square.and.pencil", label: "紀錄"),
        EquipmentLogIconChoice(symbol: "doc.text.fill", label: "文件"),
        EquipmentLogIconChoice(symbol: "magnifyingglass", label: "檢查"),
        EquipmentLogIconChoice(symbol: "checkmark.seal.fill", label: "驗收"),
        EquipmentLogIconChoice(symbol: "exclamationmark.triangle.fill", label: "注意"),
        EquipmentLogIconChoice(symbol: "lightbulb.fill", label: "想法"),
        EquipmentLogIconChoice(symbol: "sparkles", label: "清潔"),
        EquipmentLogIconChoice(symbol: "flag.fill", label: "旗子"),
        EquipmentLogIconChoice(symbol: "tag.fill", label: "標籤"),
        EquipmentLogIconChoice(symbol: "star.fill", label: "星星"),
        EquipmentLogIconChoice(symbol: "pause.fill", label: "暫停"),
        EquipmentLogIconChoice(symbol: "play.fill", label: "開始"),
        EquipmentLogIconChoice(symbol: "checkmark", label: "打勾"),
        EquipmentLogIconChoice(symbol: "bell.fill", label: "鈴")
    ]
}

/// 一種項目畫出來的樣子（名字、圖案、顏色）
struct EquipmentLogStyle: Equatable {
    let name: String
    let icon: String
    let colorKey: String

    var color: Color { EquipmentLogPalette.color(colorKey) }

    init(name: String, icon: String, colorKey: String) {
        self.name = name
        self.icon = icon
        self.colorKey = colorKey
    }

    init(_ kind: EquipmentLogKind) {
        self.init(name: kind.name, icon: kind.icon, colorKey: kind.color)
    }
}

// MARK: - 讀、寫（LifeStore 的 equipmentLogs、equipmentLogKinds；存檔、同步走 LifeStore 本來的那一條）

extension LifeStore {
    /// 畫面用的全部項目：出廠四種（套上改過的）＋自己加的（含拿掉、刪掉的），照順序。
    /// 內建三種的名字一律用出廠的；名字、圖案、顏色空的（讀壞了）補出廠的
    var equipmentLogKindsAll: [EquipmentLogKind] {
        var byId: [String: EquipmentLogKind] = [:]
        for d in EquipmentLogDefaults.kinds { byId[d.id] = d }
        for k in equipmentLogKinds {
            var m = k
            if let d = EquipmentLogDefaults.defaultKind(k.id) {
                if EquipmentLogDefaults.isBuiltin(k.id) || m.name.trimmingCharacters(in: .whitespaces).isEmpty {
                    m.name = d.name
                }
                if m.icon.isEmpty { m.icon = d.icon }
                if m.color.isEmpty { m.color = d.color }
            } else {
                if m.name.trimmingCharacters(in: .whitespaces).isEmpty { m.name = "未命名項目" }
                if m.icon.isEmpty { m.icon = "square.and.pencil" }
                if m.color.isEmpty { m.color = "blue" }
            }
            byId[k.id] = m
        }
        return byId.values.sorted { a, b in
            if a.order != b.order { return a.order < b.order }
            return a.id < b.id
        }
    }

    /// ＋選單、設定頁上面那一區：沒拿掉的
    var equipmentLogKindsShown: [EquipmentLogKind] {
        equipmentLogKindsAll.filter { !$0.removed }
    }

    /// 設定頁「拿掉的項目」：拿掉的出廠項目（自己加的刪掉就不列）
    var equipmentLogKindsHiddenDefaults: [EquipmentLogKind] {
        equipmentLogKindsAll.filter { $0.removed && EquipmentLogDefaults.isDefault($0.id) }
    }

    func equipmentLogKind(_ id: String) -> EquipmentLogKind? {
        equipmentLogKindsAll.first { $0.id == id }
    }

    /// 一種項目的樣子（出廠的照改過的；找不到就用出廠的；都沒有＝nil）
    func equipmentKindStyle(_ id: String) -> EquipmentLogStyle? {
        if let k = equipmentLogKind(id) { return EquipmentLogStyle(k) }
        return nil
    }

    /// 內建三種的樣子（PM 停機、PM 完成復機、警報；一般 PM 用 PM 完成復機的顏色、扳手）。一定有
    func equipmentBuiltinStyle(_ id: String) -> EquipmentLogStyle {
        if let s = equipmentKindStyle(id) { return s }
        return EquipmentLogStyle(name: "紀錄", icon: "square.and.pencil", colorKey: "blue")
    }

    /// 一筆紀錄的樣子：那一種還在（含拿掉、刪掉的墓碑）照那一種；不然照記的那一刻存的
    func equipmentLogStyle(_ log: EquipmentLog, kinds: [EquipmentLogKind]? = nil) -> EquipmentLogStyle {
        let list: [EquipmentLogKind] = kinds ?? equipmentLogKindsAll
        if let k = list.first(where: { $0.id == log.kindId }) { return EquipmentLogStyle(k) }
        let name: String = log.kindName.trimmingCharacters(in: .whitespaces)
        return EquipmentLogStyle(name: name.isEmpty ? "紀錄" : name,
                                 icon: log.kindIcon.isEmpty ? "square.and.pencil" : log.kindIcon,
                                 colorKey: log.kindColor.isEmpty ? "blue" : log.kindColor)
    }

    /// 這台的紀錄（刪掉的不列），新到舊
    func equipmentLogs(for equipmentId: UUID) -> [EquipmentLog] {
        equipmentLogs.filter { $0.equipmentId == equipmentId && !$0.deleted }
            .sorted { $0.date > $1.date }
    }

    /// 這一種一共記了幾筆（刪掉的不算；機台已經刪掉的也不算：那幾筆看不到了。設定頁刪除前的提醒）
    func equipmentLogCount(kindId: String) -> Int {
        let alive = Set(equipmentPool.map { $0.id })
        return equipmentLogs.filter { $0.kindId == kindId && !$0.deleted && alive.contains($0.equipmentId) }.count
    }

    // MARK: 紀錄
    //
    // 刪機台時不動這裡的紀錄（v25.643 機台停用也一樣）：機台不在了，那幾筆就看不到（畫面、匯出都照機台篩）；
    // 用快照、備份把機台救回來時，那幾筆跟著回來。要是刪機台時一起標成刪掉，那個比較新的墓碑會在救回來之後
    // 從另一台同步回來，把 Change 又蓋掉（審查 12/15）。

    /// 新增一筆（機台詳情＋選單）。一次存檔
    func addEquipmentLog(equipmentId: UUID, kindId: String, date: Date, note: String, now: Date = Date()) {
        let style: EquipmentLogStyle = equipmentKindStyle(kindId)
            ?? EquipmentLogStyle(name: "紀錄", icon: "square.and.pencil", colorKey: "blue")
        let log = EquipmentLog(equipmentId: equipmentId, kindId: kindId, kindName: style.name,
                               kindIcon: style.icon, kindColor: style.colorKey, date: date,
                               note: note, updatedAt: now)
        var list: [EquipmentLog] = equipmentLogs
        list.append(log)
        equipmentLogs = list
    }

    /// 改一筆（項目、時間、內容）。沒變就不寫（不推同步）
    func updateEquipmentLog(id: UUID, kindId: String, date: Date, note: String, now: Date = Date()) {
        guard let i = equipmentLogs.firstIndex(where: { $0.id == id }) else { return }
        var log: EquipmentLog = equipmentLogs[i]
        if log.kindId == kindId && log.date == date && log.note == note && !log.deleted { return }
        if log.kindId != kindId, let style = equipmentKindStyle(kindId) {
            log.kindName = style.name
            log.kindIcon = style.icon
            log.kindColor = style.colorKey
        }
        log.kindId = kindId
        log.date = date
        log.note = note
        log.deleted = false
        log.updatedAt = now
        var list: [EquipmentLog] = equipmentLogs
        list[i] = log
        equipmentLogs = list
    }

    /// 刪一筆：改成墓碑（另一台的舊那份同步過來不會長回來）
    func deleteEquipmentLog(id: UUID, now: Date = Date()) {
        guard let i = equipmentLogs.firstIndex(where: { $0.id == id }), !equipmentLogs[i].deleted else { return }
        var list: [EquipmentLog] = equipmentLogs
        list[i].deleted = true
        list[i].updatedAt = now
        equipmentLogs = list
    }

    // MARK: 項目設定
    //
    // 一種分三組各記時間（名字圖案顏色 updatedAt、順序 orderAt、拿掉加回來 removedAt），合併時各取後改的（EquipmentLogKind.merged）。
    // 所以每個動作只動自己那一組的時間、另外兩組照存著的那一份：拖曳換順序不會把另一台剛換的顏色蓋回去。

    /// 在 list 裡改一種：從存著的那一份出發（沒存過＝畫面上的出廠那一份，三組時間都當沒改過），改完放回去。找不到＝nil
    private func kindList(_ list: [EquipmentLogKind], changing id: String,
                          _ change: (inout EquipmentLogKind) -> Void) -> [EquipmentLogKind]? {
        var k: EquipmentLogKind
        if let stored = list.last(where: { $0.id == id }) {
            k = stored
            k.orderAt = stored.orderStamp
            k.removedAt = stored.removedStamp
        } else if let shown = equipmentLogKind(id) {
            k = shown
            k.updatedAt = .distantPast
            k.orderAt = .distantPast
            k.removedAt = .distantPast
        } else {
            return nil
        }
        change(&k)
        if EquipmentLogDefaults.isBuiltin(k.id), let d = EquipmentLogDefaults.defaultKind(k.id) { k.name = d.name }
        var out: [EquipmentLogKind] = list.filter { $0.id != id }
        out.append(k)
        return out
    }

    /// 新增一種（自己加的）或改一種的名字、圖案、顏色（設定頁〔新增〕〔儲存〕）。內建三種的名字不寫進去（一律用出廠的）
    func saveEquipmentLogKind(_ kind: EquipmentLogKind, now: Date = Date()) {
        if equipmentLogKind(kind.id) == nil {
            var k: EquipmentLogKind = kind
            k.updatedAt = now
            k.orderAt = now
            k.removedAt = now
            var list: [EquipmentLogKind] = equipmentLogKinds
            list.append(k)
            equipmentLogKinds = list
            return
        }
        guard let list = kindList(equipmentLogKinds, changing: kind.id, { x in
            x.name = kind.name
            x.icon = kind.icon
            x.color = kind.color
            x.updatedAt = now
        }) else { return }
        equipmentLogKinds = list
    }

    /// 新的一種要排在哪（目前最後面＋1）
    var nextEquipmentLogKindOrder: Int {
        (equipmentLogKindsAll.map { $0.order }.max() ?? 0) + 1
    }

    /// 拿掉一種：出廠的＝不放在＋選單；自己加的＝刪掉（墓碑）。已經記的紀錄都照留
    func removeEquipmentLogKind(id: String, now: Date = Date()) {
        guard let cur = equipmentLogKind(id), !cur.removed,
              let list = kindList(equipmentLogKinds, changing: id, { x in
                  x.removed = true
                  x.removedAt = now
              }) else { return }
        equipmentLogKinds = list
    }

    /// 拿掉的出廠項目加回來（放回原本的順序）
    func restoreEquipmentLogKind(id: String, now: Date = Date()) {
        guard EquipmentLogDefaults.isDefault(id), let cur = equipmentLogKind(id), cur.removed,
              let list = kindList(equipmentLogKinds, changing: id, { x in
                  x.removed = false
                  x.removedAt = now
              }) else { return }
        equipmentLogKinds = list
    }

    /// 換順序（設定頁拖曳）：照傳進來的順序重新編號，有變的那幾種才寫、只動順序那一組
    func reorderEquipmentLogKinds(_ orderedIds: [String], now: Date = Date()) {
        let all: [EquipmentLogKind] = equipmentLogKindsAll
        // 拿掉的出廠項目（不在拖曳清單裡）排到最後面，加回來的時候不會跟別人撞號（自己加、已經刪掉的不再列，不用動）
        let hidden: [String] = all.filter { !orderedIds.contains($0.id) && EquipmentLogDefaults.isDefault($0.id) }.map { $0.id }
        let wanted: [String] = orderedIds + hidden
        var list: [EquipmentLogKind] = equipmentLogKinds
        var changed = false
        for (i, id) in wanted.enumerated() {
            guard let cur = all.first(where: { $0.id == id }), cur.order != i,
                  let next = kindList(list, changing: id, { x in
                      x.order = i
                      x.orderAt = now
                  }) else { continue }
            list = next
            changed = true
        }
        if changed { equipmentLogKinds = list }
    }
}
