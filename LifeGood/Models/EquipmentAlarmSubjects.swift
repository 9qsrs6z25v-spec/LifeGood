import Foundation

// MARK: - [v25.697] 機台警報的主旨
//
// 使用者 12/21：機台警報要分兩個欄位，一個主旨、一個內容；以後再有警報，這台發過的主旨給膠囊直接點選帶入。
//
// 存法照 v25.643 機台停用、v25.691 機台時間軸自訂紀錄：EquipmentAlarm、ManagedEquipment 一個欄位都沒加——
// 還沒更新的 iPhone／iPad 存一次機台池會用自己的欄位清單整包重寫、洗掉不認得的欄位；另外一個鍵它不認得、不會碰。
// • life_equipment_alarm_subjects_v1：一則警報一筆（EquipmentAlarmSubject，id 就是警報的 id，最上層是陣列）
// • 內容照舊存在警報上（EquipmentAlarm.content）：舊版看得到內容、改內容也不會弄丟主旨（警報的 id 不會變）
// 照 id＋updatedAt 合併（iCloud 增量、第一次同步〔合併〕、備份合併匯入共用 CompetencyCoding.mergeList）。
// 清掉主旨不拿掉那一筆，改成空字串＋新的 updatedAt：另一台還沒同步的舊那份才不會把它長回來。
// 刪警報、刪機台不動這裡（同 v25.691）：警報不在了，那一筆就用不到；用快照、備份救回來時跟著回來。
// 每一筆的 extra 收以後版本多加的欄位，這台存一次不會洗掉。
// 隱私：主旨在 App 內頁、機台匯出、部屬匯出、完整備份（含家庭中樞那一份），和自動掛的處理任務的內容。
// 任務標題不寫主旨：標題會抄進 App Group、畫在桌面的團隊小工具上。任務內容跟以前的警報內容一樣：開著〔提醒事項同步〕時
// 會變成 Apple 提醒事項那一筆的標題（以前就是這樣，這一版沒有多出新的地方）。
// 通知、這個 App 的小工具、手錶、鎖定畫面、靈動島、App Group 一個字都沒加。
//
// 要退回這一件：刪這個檔案（pbx 也要拿掉），以及 LifeStore、CloudSyncManager、UnifiedExport、SubordinateEquipmentView、
// EquipmentExport、SubordinateExport 裡標 [v25.697] 的那幾行。

/// 一則警報的主旨（另存一個鍵；內容照舊在 EquipmentAlarm.content）
struct EquipmentAlarmSubject: Codable, Equatable, Identifiable {
    static let syncKey = "life_equipment_alarm_subjects_v1"

    /// 哪一則警報（EquipmentAlarm.id）
    let id: UUID
    /// 哪一台（ManagedEquipment.id）
    var equipmentId: UUID
    /// 主旨（空字串＝清掉了）
    var subject: String
    /// 寫入一律填；讀到 nil 當 distantPast
    var updatedAt: Date?
    /// 以後的版本多加的欄位原樣留著、原樣寫回
    var extra: [String: JSONValue]?

    init(id: UUID, equipmentId: UUID, subject: String, updatedAt: Date? = nil,
         extra: [String: JSONValue]? = nil) {
        self.id = id
        self.equipmentId = equipmentId
        self.subject = subject
        self.updatedAt = updatedAt
        self.extra = extra
    }
}

extension EquipmentAlarmSubject {
    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, equipmentId, subject, updatedAt
    }
    static let knownKeys: Set<String> = Set(CodingKeys.allCases.map { $0.rawValue })

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)                     // 解不開＝這一筆丟掉（lossyDecodeArray 逐筆）
        equipmentId = try c.decode(UUID.self, forKey: .equipmentId)   // 不知道是哪一台＝這一筆丟掉
        subject = (try? c.decodeIfPresent(String.self, forKey: .subject)) ?? ""
        updatedAt = try? c.decodeIfPresent(Date.self, forKey: .updatedAt)
        extra = CompetencyCoding.readExtra(decoder, known: Self.knownKeys)
    }

    func encode(to encoder: Encoder) throws {
        try CompetencyCoding.writeExtra(extra, encoder, known: Self.knownKeys)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(equipmentId, forKey: .equipmentId)
        try c.encode(subject, forKey: .subject)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
    }

    /// 照 id 合併：同一則取 updatedAt 新的（一樣新留 mine；清掉的那份比舊的新就贏）；只有一邊有就留著
    static func merged(_ mine: [EquipmentAlarmSubject], _ other: [EquipmentAlarmSubject]) -> [EquipmentAlarmSubject] {
        CompetencyCoding.mergeList(mine, other, key: { $0.id }, stamp: { $0.updatedAt ?? .distantPast }) ?? []
    }
}

/// 膠囊的一顆：這台發過的一個主旨
struct EquipmentAlarmSuggestion: Identifiable, Hashable {
    /// 主旨（照最近一次寫的大小寫）
    let subject: String
    /// 這台發過幾次
    let count: Int
    /// 這個主旨最近一次寫的內容（空的往前找；舊的警報拿內容當主旨的那幾則不算）
    let lastContent: String
    var id: String { subject.lowercased() }
}

enum EquipmentAlarmText {
    /// 舊的警報沒有主旨時，內容多短可以直接當膠囊（只有一行、而且不超過這麼多字）
    static let legacySubjectMax = 20
    /// 膠囊最多幾顆
    static let suggestionLimit = 12

    /// 這幾則警報發過的主旨（膠囊用）：新到舊、同一個主旨只列一次（不分大小寫、去頭尾空白），最多 limit 顆。
    /// 舊的警報沒有主旨：內容只有一行、而且不長就拿內容當主旨（以前都把「高溫警報」這種寫在內容）
    static func suggestions(alarms: [EquipmentAlarm], subjects: [UUID: String],
                            limit: Int = suggestionLimit) -> [EquipmentAlarmSuggestion] {
        let sorted: [EquipmentAlarm] = alarms.sorted { $0.date > $1.date }
        var order: [String] = []
        var subjectOf: [String: String] = [:]
        var countOf: [String: Int] = [:]
        var contentOf: [String: String] = [:]
        for al in sorted {
            let content: String = al.content.trimmingCharacters(in: .whitespacesAndNewlines)
            var subject: String = subjects[al.id] ?? ""
            var fromContent = false
            if subject.isEmpty {
                guard !content.isEmpty, !content.contains("\n"), content.count <= legacySubjectMax else { continue }
                subject = content
                fromContent = true
            }
            let key: String = subject.lowercased()
            if let n = countOf[key] {
                countOf[key] = n + 1
                if (contentOf[key] ?? "").isEmpty && !fromContent { contentOf[key] = content }
            } else {
                order.append(key)
                subjectOf[key] = subject
                countOf[key] = 1
                contentOf[key] = fromContent ? "" : content
            }
        }
        var out: [EquipmentAlarmSuggestion] = []
        for key in order.prefix(limit) {
            guard let s = subjectOf[key] else { continue }
            out.append(EquipmentAlarmSuggestion(subject: s, count: countOf[key] ?? 1, lastContent: contentOf[key] ?? ""))
        }
        return out
    }

    /// 匯出用的一行：「主旨：內容」；只有一邊就只寫那一邊；都空＝空字串（兩邊都已經去頭尾空白）
    static func joined(subject: String, content: String) -> String {
        if subject.isEmpty { return content }
        if content.isEmpty { return subject }
        return subject + "：" + content
    }
}

// MARK: - 讀、寫（LifeStore 的 equipmentAlarmSubjects；存檔、同步走 LifeStore 本來的那一條）

extension LifeStore {
    /// 警報 id → 主旨（去頭尾空白；空的不放）。迴圈裡用這個，不要每則警報掃一次
    var alarmSubjectMap: [UUID: String] {
        var m: [UUID: String] = [:]
        for s in equipmentAlarmSubjects {
            let t: String = s.subject.trimmingCharacters(in: .whitespacesAndNewlines)
            m[s.id] = t.isEmpty ? nil : t
        }
        return m
    }

    /// 一則警報的主旨（去頭尾空白；沒有＝空字串）
    func alarmSubject(_ alarmId: UUID) -> String {
        guard let s = equipmentAlarmSubjects.last(where: { $0.id == alarmId }) else { return "" }
        return s.subject.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 這台發過的主旨（新增警報的膠囊）
    func alarmSubjectSuggestions(equipmentId: UUID) -> [EquipmentAlarmSuggestion] {
        guard let eq = equipmentPool.first(where: { $0.id == equipmentId }) else { return [] }
        return EquipmentAlarmText.suggestions(alarms: eq.alarms, subjects: alarmSubjectMap)
    }

    /// 寫主旨（一次可以寫好幾則：機台編輯表單存檔）。跟存著的一樣就跳過；全部都沒變就不存檔、不推同步。
    /// 一定要在 createTasksForNewAlarms 之前寫：掛任務時照這裡的主旨寫任務內容
    func setAlarmSubjects(_ items: [(alarmId: UUID, equipmentId: UUID, subject: String)], now: Date = Date()) {
        var list: [EquipmentAlarmSubject] = equipmentAlarmSubjects
        var changed = false
        for it in items {
            let t: String = it.subject.trimmingCharacters(in: .whitespacesAndNewlines)
            if let i = list.lastIndex(where: { $0.id == it.alarmId }) {
                if list[i].subject == t && list[i].equipmentId == it.equipmentId { continue }
                list[i].subject = t
                list[i].equipmentId = it.equipmentId
                list[i].updatedAt = now
                changed = true
            } else {
                if t.isEmpty { continue }   // 沒有主旨、也沒存過：不用寫
                list.append(EquipmentAlarmSubject(id: it.alarmId, equipmentId: it.equipmentId, subject: t, updatedAt: now))
                changed = true
            }
        }
        if changed { equipmentAlarmSubjects = list }
    }

    /// 自動掛的處理任務：標題、內容。
    /// 標題照舊只有機台名：任務標題會抄進 App Group、畫在桌面的團隊小工具上（WidgetLifeExtras.taskRow），主旨不能跟著出去（審查 12/21）。
    /// 主旨寫在內容：「主旨：內容」（只有一邊就寫那一邊；都沒有照舊「警報（未填內容）」）。
    /// 內容不是只留在 App 裡：開著〔提醒事項同步〕時會變成 Apple 提醒事項的標題（LifeStore.syncReminderForSubordinateTask），
    /// 以前的警報內容就是這樣出去的，主旨跟它同一類；要再收緊就改那邊，不要改回標題
    func alarmTaskText(_ al: EquipmentAlarm, equipmentName name: String) -> (topic: String, content: String) {
        let topic: String = "機台警報處理：\(name)"
        let subject: String = alarmSubject(al.id)
        if subject.isEmpty {
            return (topic, al.content.isEmpty ? "警報（未填內容）" : al.content)   // 沒有主旨：跟以前一模一樣
        }
        let content: String = al.content.trimmingCharacters(in: .whitespacesAndNewlines)
        return (topic, EquipmentAlarmText.joined(subject: subject, content: content))
    }
}
