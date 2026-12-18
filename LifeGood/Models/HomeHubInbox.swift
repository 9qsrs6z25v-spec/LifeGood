import Foundation

// MARK: - [v25.694] 家庭中樞寫回（D36）：中樞排好的信，LifeGood 打開時來拿、寫進來、回報
//
// 介面照 Mac mini 的 ~/home-hub/docs/LifeGood寫回介面.md 第 1 版（中樞那一半是 api/app/lgwrite.py，D35）；
// 網址、欄位、回報代碼要改的話兩邊一起改，version 加 1。
//
// • 拿信：GET /api/lifegood/outbox/pending?app=&build=（只給等待中的、舊的在前、一次最多 100 筆）
// • 回報：POST /api/lifegood/outbox/results，每一封回 done 已寫入／already 本來就是這樣／gone 找不到那一筆、那一趟／rejected 不收
// • 只收四種：task.add 加家庭待辦、task.done 待辦設成完成或未完成、pack.add 加一件行李、pack.done 行李設成打勾或沒打勾。
//   內容一律是「設成什麼」，沒有「切換」：同一封重送、兩支手機都收到，結果都一樣
// • 新增的兩種直接拿信的編號當新資料的編號：已經有這個編號＝寫過了（already），不會變兩筆
// • 這台處理過的信記在 homehub_inbox_records（只在這台；不同步、不進備份）：又拿到同一封只回報、不再寫一次
//  （寫完之後在手機上又改了、刪了，重送的信不會把它改回去）
// • 什麼時候拿、要不要等 iCloud 拉完、回報、送整份回中樞，都在 HomeHubSync；這裡只有信的格式、判斷規則和寫入
// • 不收：卡號帳號、保險、股票買賣、薪資、部屬與公司組織、健康資料，也不改、不刪已經有的帳（中樞那邊也擋）

/// 回報給中樞的結果（代碼照介面文件，不要改）
enum HomeHubWriteResult: String, Codable {
    case done, already, gone, rejected

    /// 設定頁「最近幾筆」顯示的字
    var label: String {
        switch self {
        case .done:     return "已寫入"
        case .already:  return "本來就是這樣"
        case .gone:     return "找不到"
        case .rejected: return "沒有收"
        }
    }
}

// MARK: 信

/// 中樞給的一包信（GET …/outbox/pending 的回應）
struct HomeHubMailbox: Decodable {
    let version: Int
    let items: [HomeHubMail]

    private enum CodingKeys: String, CodingKey { case version, items }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = (try? c.decode(Int.self, forKey: .version)) ?? 0
        // 一封看不懂只跳過那一封（連編號都沒有的沒辦法回報），不要讓整包都收不了
        let slots = (try? c.decode([Slot].self, forKey: .items)) ?? []
        items = slots.compactMap { $0.mail }
    }

    private struct Slot: Decodable {
        let mail: HomeHubMail?

        init(from decoder: Decoder) throws {
            mail = try? HomeHubMail(from: decoder)
        }
    }
}

/// 一封信
struct HomeHubMail: Decodable {
    /// 中樞給的編號原樣（回報時原樣送回去；中樞比對不分大小寫）
    let idText: String
    let id: UUID
    let kind: String
    /// 在 HUD 按下去的時間
    let createdAt: Date?
    /// 誰按的（峰哥、安寶寶）
    let who: String
    let body: Body

    enum Body {
        case taskAdd(TaskAdd)
        case taskDone(TaskDone)
        case packAdd(PackAdd)
        case packDone(PackDone)
        /// 這一版還不會處理的種類
        case unknown
        /// 種類認得、內容看不懂
        case unreadable
    }

    /// 記錄、比對用的編號（一律小寫）
    var key: String { id.uuidString.lowercased() }

    private enum CodingKeys: String, CodingKey {
        case id, kind, who, data
        case createdAt = "created_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let text = try c.decode(String.self, forKey: .id)
        guard let uuid = UUID(uuidString: text) else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "id 不是 UUID")
        }
        idText = text
        id = uuid
        kind = (try? c.decode(String.self, forKey: .kind)) ?? ""
        let created = try? c.decode(String.self, forKey: .createdAt)
        createdAt = created.flatMap { HomeHubInbox.date(from: $0) }
        who = (try? c.decode(String.self, forKey: .who)) ?? ""
        switch kind {
        case "task.add":
            body = (try? c.decode(TaskAdd.self, forKey: .data)).map { Body.taskAdd($0) } ?? .unreadable
        case "task.done":
            body = (try? c.decode(TaskDone.self, forKey: .data)).map { Body.taskDone($0) } ?? .unreadable
        case "pack.add":
            body = (try? c.decode(PackAdd.self, forKey: .data)).map { Body.packAdd($0) } ?? .unreadable
        case "pack.done":
            body = (try? c.decode(PackDone.self, forKey: .data)).map { Body.packDone($0) } ?? .unreadable
        default:
            body = .unknown
        }
    }

    /// task.add 加一件家庭待辦
    struct TaskAdd: Decodable {
        var content: String
        var due: Date?
        var note: String
        /// 負責的家庭成員編號（0～10 個）
        var assignees: [UUID]

        private enum CodingKeys: String, CodingKey { case content, due, note, assignees }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            content = try c.decode(String.self, forKey: .content)
            // 沒有期限是 null；寫了卻看不懂就整封不收，不要默默變成沒有期限
            if let text = try c.decodeIfPresent(String.self, forKey: .due) {
                guard let d = HomeHubInbox.date(from: text) else {
                    throw DecodingError.dataCorruptedError(forKey: .due, in: c, debugDescription: "due 看不懂")
                }
                due = d
            } else {
                due = nil
            }
            note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
            let raw = try c.decodeIfPresent([String].self, forKey: .assignees) ?? []
            assignees = raw.compactMap { UUID(uuidString: $0) }
        }
    }

    /// task.done 待辦設成完成或未完成
    struct TaskDone: Decodable {
        var taskId: UUID
        var done: Bool
        /// 在 HUD 按下去的時間
        var at: Date

        private enum CodingKeys: String, CodingKey {
            case done, at
            case taskId = "task_id"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            taskId = try HomeHubInbox.uuid(c, .taskId)
            done = try c.decode(Bool.self, forKey: .done)
            let text = try c.decode(String.self, forKey: .at)
            guard let d = HomeHubInbox.date(from: text) else {
                throw DecodingError.dataCorruptedError(forKey: .at, in: c, debugDescription: "at 看不懂")
            }
            at = d
        }
    }

    /// pack.add 那一趟加一件行李（出門前要帶的那一份）
    struct PackAdd: Decodable {
        var tripId: UUID
        var name: String
        var quantity: Int
        var note: String

        private enum CodingKeys: String, CodingKey {
            case name, quantity, note
            case tripId = "trip_id"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            tripId = try HomeHubInbox.uuid(c, .tripId)
            name = try c.decode(String.self, forKey: .name)
            quantity = try c.decodeIfPresent(Int.self, forKey: .quantity) ?? 1
            note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        }
    }

    /// pack.done 行李設成打勾或沒打勾
    struct PackDone: Decodable {
        var tripId: UUID
        var itemId: UUID
        var done: Bool

        private enum CodingKeys: String, CodingKey {
            case done
            case tripId = "trip_id"
            case itemId = "item_id"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            tripId = try HomeHubInbox.uuid(c, .tripId)
            itemId = try HomeHubInbox.uuid(c, .itemId)
            done = try c.decode(Bool.self, forKey: .done)
        }
    }
}

// MARK: 回報、記錄

/// 回報的一筆（POST …/outbox/results）
struct HomeHubReport: Encodable {
    /// 中樞給的編號原樣
    let id: String
    let result: HomeHubWriteResult
    /// 給人看的原因（中樞最多收 200 字）
    let note: String
}

struct HomeHubReportBody: Encodable {
    let app: String
    let results: [HomeHubReport]
}

/// 一封信套用的結果
struct HomeHubWriteOutcome {
    let result: HomeHubWriteResult
    let note: String
    /// 設定頁那一行：「加行李：護照（東京五日）」
    let summary: String
}

/// 這台處理過的一封信：又拿到同一封只回報、不再寫一次；也是設定頁「最近幾筆」的來源
struct HomeHubInboxRecord: Codable, Identifiable {
    /// 信的編號（小寫）
    let id: String
    let kind: String
    let who: String
    let result: HomeHubWriteResult
    let note: String
    let summary: String
    /// 這台寫入（或判斷不寫）的時間
    let at: Date
    /// 中樞收到這一筆的回報了
    var reported: Bool
}

// MARK: 判斷規則、寫入

enum HomeHubInbox {
    /// 介面版本（介面文件第 1 版）；中樞給的不是這一版就整包不收
    static let version = 1
    /// 這台處理過的信（只在這台；不同步、不進備份）
    static let recordsKey = "homehub_inbox_records"
    /// 最多記幾筆、記多久（中樞只會重給還沒收到回報的，這樣綽綽有餘）
    static let keepCount = 300
    static let keepDays: Double = 90

    /// 時間：ISO 8601、帶時區（介面文件說不帶小數秒；帶了也看得懂）
    static func date(from text: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: text) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: text)
    }

    /// 編號欄位：字串 → UUID（大小寫都可以）
    static func uuid<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) throws -> UUID {
        let text = try c.decode(String.self, forKey: key)
        guard let id = UUID(uuidString: text) else {
            throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "不是 UUID")
        }
        return id
    }

    /// 行李同名比對：不分大小寫、全形半形、前後空白（介面文件 pack.add）
    static func sameNameKey(_ name: String) -> String {
        let half = name.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? name
        return half.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// 設定頁那一行用：太長的截掉
    static func clip(_ text: String, _ limit: Int = 40) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count > limit ? String(t.prefix(limit)) + "…" : t
    }

    static func kindLabel(_ kind: String) -> String {
        switch kind {
        case "task.add":  return "加待辦"
        case "task.done": return "待辦打勾"
        case "pack.add":  return "加行李"
        case "pack.done": return "行李打勾"
        default:          return clip(kind, 20)
        }
    }

    private static func timeText(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "M/d HH:mm"
        return f.string(from: date)
    }

    private static func tripName(_ trip: TripPlan) -> String {
        let t = clip(trip.title, 20)
        return t.isEmpty ? "未命名的旅程" : t
    }

    /// 套用一封信。只在主執行緒叫；三份資料是解鎖後讀的、這一輪 iCloud 拉完了，HomeHubSync 先看過
    @MainActor
    static func apply(_ mail: HomeHubMail, life: LifeStore, now: Date = Date()) -> HomeHubWriteOutcome {
        switch mail.body {
        case .taskAdd(let a):
            return addTask(a, mail: mail, life: life, now: now)
        case .taskDone(let d):
            return setTask(d, life: life, now: now)
        case .packAdd(let p):
            return addPack(p, mail: mail, life: life)
        case .packDone(let p):
            return setPack(p, life: life)
        case .unknown:
            return HomeHubWriteOutcome(result: .rejected, note: "這一版 LifeGood 還不會處理",
                                       summary: "還不會處理的種類（\(kindLabel(mail.kind))）")
        case .unreadable:
            return HomeHubWriteOutcome(result: .rejected, note: "內容看不懂",
                                       summary: "\(kindLabel(mail.kind))：內容看不懂")
        }
    }

    /// task.add：拿信的編號當待辦的編號；負責的人只留 App 裡還在的家庭成員
    @MainActor
    private static func addTask(_ a: HomeHubMail.TaskAdd, mail: HomeHubMail, life: LifeStore, now: Date) -> HomeHubWriteOutcome {
        let content = a.content.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = a.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = "加待辦：" + clip(content)
        guard !content.isEmpty, content.count <= 200, note.count <= 500, a.assignees.count <= 10 else {
            return HomeHubWriteOutcome(result: .rejected, note: "內容格式不對", summary: summary)
        }
        // 同一封信寫過了（這台寫的，或另一支手機寫好同步過來）
        if life.familyTasks.contains(where: { $0.id == mail.id }) {
            return HomeHubWriteOutcome(result: .already, note: "這件待辦已經在了", summary: summary)
        }
        let members = Set(life.familyMembers.map { $0.id })
        var assignees: [UUID] = []
        for id in a.assignees where members.contains(id) && !assignees.contains(id) {
            assignees.append(id)
        }
        let task = FamilyTask(id: mail.id, content: content, assigneeIds: assignees,
                              createdAt: min(mail.createdAt ?? now, now), dueDate: a.due, note: note)
        life.upsertFamilyTask(task)
        let missing = Set(a.assignees).subtracting(members).count
        return HomeHubWriteOutcome(result: .done,
                                   note: missing > 0 ? "有 \(missing) 位負責的人在 App 裡找不到，沒有指派" : "",
                                   summary: summary)
    }

    /// task.done：設成完成或未完成。要設成未完成、手機上打勾的時間卻比 HUD 按下去還晚：以手機為準
    @MainActor
    private static func setTask(_ d: HomeHubMail.TaskDone, life: LifeStore, now: Date) -> HomeHubWriteOutcome {
        let want = d.done ? "完成" : "未完成"
        guard var task = life.familyTasks.first(where: { $0.id == d.taskId }) else {
            return HomeHubWriteOutcome(result: .gone, note: "這件待辦在 App 裡不在了", summary: "待辦設成\(want)")
        }
        let summary = "待辦設成\(want)：" + clip(task.content)
        if task.isCompleted == d.done {
            return HomeHubWriteOutcome(result: .already, note: "本來就是\(want)", summary: summary)
        }
        if !d.done, let finished = task.completedAt, finished > d.at {
            return HomeHubWriteOutcome(result: .already, note: "手機上 \(timeText(finished)) 才打勾，以手機為準",
                                       summary: summary)
        }
        task.isCompleted = d.done
        task.completedAt = d.done ? min(d.at, now) : nil
        life.upsertFamilyTask(task)
        return HomeHubWriteOutcome(result: .done, note: "", summary: summary)
    }

    /// pack.add：加進那一趟「出門前要帶的」；拿信的編號當行李的編號，同名的已經有了就不加
    @MainActor
    private static func addPack(_ p: HomeHubMail.PackAdd, mail: HomeHubMail, life: LifeStore) -> HomeHubWriteOutcome {
        let name = p.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = p.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let what = clip(name) + (p.quantity > 1 ? " ×\(p.quantity)" : "")
        guard let trip = life.tripPlans.first(where: { $0.id == p.tripId }) else {
            return HomeHubWriteOutcome(result: .gone, note: "這一趟在 App 裡不在了", summary: "加行李：" + what)
        }
        let summary = "加行李：\(what)（\(tripName(trip))）"
        guard !name.isEmpty, name.count <= 100, (1...99).contains(p.quantity), note.count <= 200 else {
            return HomeHubWriteOutcome(result: .rejected, note: "內容格式不對", summary: summary)
        }
        if trip.packingItems.contains(where: { $0.id == mail.id }) {
            return HomeHubWriteOutcome(result: .already, note: "這件行李已經在了", summary: summary)
        }
        let key = sameNameKey(name)
        if trip.packingItems.contains(where: { sameNameKey($0.name) == key }) {
            return HomeHubWriteOutcome(result: .already, note: "這一趟已經有同名的行李", summary: summary)
        }
        life.addTripChecklistItem(planId: trip.id, kind: .packing,
                                  TripChecklistItem(id: mail.id, name: name, quantity: p.quantity, note: note))
        return HomeHubWriteOutcome(result: .done, note: "", summary: summary)
    }

    /// pack.done：設成打勾或沒打勾（只看出門前要帶的那一份）
    @MainActor
    private static func setPack(_ p: HomeHubMail.PackDone, life: LifeStore) -> HomeHubWriteOutcome {
        let want = p.done ? "打勾" : "沒打勾"
        guard let trip = life.tripPlans.first(where: { $0.id == p.tripId }) else {
            return HomeHubWriteOutcome(result: .gone, note: "這一趟在 App 裡不在了", summary: "行李設成\(want)")
        }
        guard var item = trip.packingItems.first(where: { $0.id == p.itemId }) else {
            return HomeHubWriteOutcome(result: .gone, note: "這件行李在 App 裡不在了",
                                       summary: "行李設成\(want)（\(tripName(trip))）")
        }
        let summary = "行李設成\(want)：\(clip(item.displayName))（\(tripName(trip))）"
        if item.isDone == p.done {
            return HomeHubWriteOutcome(result: .already, note: p.done ? "本來就打勾了" : "本來就沒打勾", summary: summary)
        }
        item.isDone = p.done
        life.updateTripChecklistItem(planId: trip.id, kind: .packing, item)
        return HomeHubWriteOutcome(result: .done, note: "", summary: summary)
    }

    // MARK: 這台處理過的

    static func loadRecords() -> [HomeHubInboxRecord] {
        guard let data = UserDefaults.standard.data(forKey: recordsKey),
              let list = try? JSONDecoder().decode([HomeHubInboxRecord].self, from: data) else { return [] }
        return list
    }

    private static func store(_ list: [HomeHubInboxRecord]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: recordsKey)
        }
    }

    /// 記下這一批（新的在最前面；同一封只留一筆；超過 300 筆、90 天的丟掉）。回傳記好的整份
    static func remember(_ new: [HomeHubInboxRecord], now: Date = Date()) -> [HomeHubInboxRecord] {
        let ids = Set(new.map { $0.id })
        let cutoff = now.addingTimeInterval(-keepDays * 86_400)
        let old = loadRecords().filter { !ids.contains($0.id) && $0.at > cutoff }
        let list = Array((Array(new.reversed()) + old).prefix(keepCount))
        store(list)
        return list
    }

    /// 中樞收到回報了：標起來（設定頁不再寫「還沒回報」）。回傳記好的整份
    static func markReported(_ keys: Set<String>) -> [HomeHubInboxRecord] {
        var list = loadRecords()
        var changed = false
        for i in list.indices where keys.contains(list[i].id) && !list[i].reported {
            list[i].reported = true
            changed = true
        }
        if changed { store(list) }
        return list
    }
}
