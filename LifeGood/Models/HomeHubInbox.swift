import Foundation

// MARK: - [v25.694] 家庭中樞寫回（D36）：中樞排好的信，LifeGood 打開時來拿、寫進來、回報
//
// 介面照 Mac mini 的 ~/home-hub/docs/LifeGood寫回介面.md 第 1 版（中樞那一半是 api/app/lgwrite.py，D35）；
// 網址、欄位、回報代碼要改的話兩邊一起改，version 加 1。
//
// • 拿信：GET /api/lifegood/outbox/pending?app=&build=（只給等待中的、舊的在前、一次最多 100 筆）
// • 回報：POST /api/lifegood/outbox/results，每一封回 done 已寫入／already 本來就是這樣／gone 找不到那一筆、那一趟／rejected 不收
// • 只收八種：task.add 加家庭待辦、task.done 待辦設成完成或未完成、pack.add 加一件行李、pack.done 行李設成打勾或沒打勾，
//   [v25.695 G19] shift.set 部屬某一天設成哪一班（或清掉）、leave.add 部屬加一筆請假，
//   [v25.696 H13、H14] expense.add 記一筆變動支出、income.add 記一筆單次收入（台幣；不連股票、房地產、汽車，不收薪水、獎金）。
//   [v25.701] 多收十一種：sub.task.done 部屬任務設成完成或未完成（交接要追的待辦也是這種）、sub.task.add 交辦一件、equip.alarm.report 警報回報、
//   equip.pm PM 停機／完成復機、meeting.item.done 會議決議打勾、bill.paid 卡費標成已繳、utility.add 記一期水電瓦斯、milestone.add 記一件家人的事、
//   card.add 加名片、trip.add 加一趟旅遊、growth.add 記身高體重；expense.add 多一個 trip_id（掛到哪一趟，可以沒有）。規則在檔案最下面那個 extension。
//   內容一律是「設成什麼」，沒有「切換」：同一封重送、兩支手機都收到，結果都一樣
// • 新增的兩種直接拿信的編號當新資料的編號：已經有這個編號＝寫過了（already），不會變兩筆
// • 這台處理過的信記在 homehub_inbox_records（只在這台；不同步、不進備份）：又拿到同一封只回報、不再寫一次
//  （寫完之後在手機上又改了、刪了，重送的信不會把它改回去）
// • 什麼時候拿、要不要等 iCloud 拉完、回報、送整份回中樞，都在 HomeHubSync；這裡只有信的格式、判斷規則和寫入
// • 不收：卡號帳號、保險、股票買賣、薪資、部屬與公司組織、健康資料，也不改、不刪已經有的帳（中樞那邊也擋）。
//   例外：部屬的班別、請假（25.695 起，峰哥 2026-12-19 決定）、任務、警報回報、會議決議（25.701 起，峰哥 2026-12-25 決定）；已轉出的同仁一律不動（回 gone）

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
        /// [v25.695 G19] 部屬某一天的班別、加一筆請假
        case shiftSet(ShiftSet)
        case leaveAdd(LeaveAdd)
        /// [v25.696 H13、H14] 記一筆變動支出、單次收入
        case expenseAdd(ExpenseAdd)
        case incomeAdd(IncomeAdd)
        /// [v25.701]
        case subTaskDone(SubTaskDone)
        case subTaskAdd(SubTaskAdd)
        case alarmReport(AlarmReport)
        case equipPM(EquipPM)
        case meetingItemDone(MeetingItemDone)
        case billPaid(BillPaid)
        case utilityAdd(UtilityAdd)
        case milestoneAdd(MilestoneAdd)
        case cardAdd(CardAdd)
        case tripAdd(TripAdd)
        case growthAdd(GrowthAdd)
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
        case "shift.set":
            body = (try? c.decode(ShiftSet.self, forKey: .data)).map { Body.shiftSet($0) } ?? .unreadable
        case "leave.add":
            body = (try? c.decode(LeaveAdd.self, forKey: .data)).map { Body.leaveAdd($0) } ?? .unreadable
        case "expense.add":
            body = (try? c.decode(ExpenseAdd.self, forKey: .data)).map { Body.expenseAdd($0) } ?? .unreadable
        case "income.add":
            body = (try? c.decode(IncomeAdd.self, forKey: .data)).map { Body.incomeAdd($0) } ?? .unreadable
        case "sub.task.done":
            body = (try? c.decode(SubTaskDone.self, forKey: .data)).map { Body.subTaskDone($0) } ?? .unreadable
        case "sub.task.add":
            body = (try? c.decode(SubTaskAdd.self, forKey: .data)).map { Body.subTaskAdd($0) } ?? .unreadable
        case "equip.alarm.report":
            body = (try? c.decode(AlarmReport.self, forKey: .data)).map { Body.alarmReport($0) } ?? .unreadable
        case "equip.pm":
            body = (try? c.decode(EquipPM.self, forKey: .data)).map { Body.equipPM($0) } ?? .unreadable
        case "meeting.item.done":
            body = (try? c.decode(MeetingItemDone.self, forKey: .data)).map { Body.meetingItemDone($0) } ?? .unreadable
        case "bill.paid":
            body = (try? c.decode(BillPaid.self, forKey: .data)).map { Body.billPaid($0) } ?? .unreadable
        case "utility.add":
            body = (try? c.decode(UtilityAdd.self, forKey: .data)).map { Body.utilityAdd($0) } ?? .unreadable
        case "milestone.add":
            body = (try? c.decode(MilestoneAdd.self, forKey: .data)).map { Body.milestoneAdd($0) } ?? .unreadable
        case "card.add":
            body = (try? c.decode(CardAdd.self, forKey: .data)).map { Body.cardAdd($0) } ?? .unreadable
        case "trip.add":
            body = (try? c.decode(TripAdd.self, forKey: .data)).map { Body.tripAdd($0) } ?? .unreadable
        case "growth.add":
            body = (try? c.decode(GrowthAdd.self, forKey: .data)).map { Body.growthAdd($0) } ?? .unreadable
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

    /// [v25.695 G19] shift.set 部屬那一天設成哪一班（type 是 null＝清掉那天的班別）。
    /// was＝HUD 送出時看到的原本班別（null＝那天沒排班）：手機上已經改過、跟 was 不一樣，就以手機為準
    struct ShiftSet: Decodable {
        var subId: UUID
        /// 那一天的 0 點（這支手機的時區）
        var day: Date
        var type: ShiftType?
        var was: ShiftType?

        private enum CodingKeys: String, CodingKey {
            case day, type, was
            case subId = "sub_id"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            subId = try HomeHubInbox.uuid(c, .subId)
            day = try HomeHubInbox.day(c, .day)
            type = try HomeHubInbox.shift(c, .type)
            was = try HomeHubInbox.shift(c, .was)
        }
    }

    /// [v25.695 G19] leave.add 部屬那一天加一筆請假。hours 是 null＝整個班（照那天的班別和這支手機的班別時間算）
    struct LeaveAdd: Decodable {
        var subId: UUID
        var day: Date
        var leaveType: LeaveType
        var hours: Double?
        var content: String
        var note: String

        private enum CodingKeys: String, CodingKey {
            case day, hours, content, note
            case subId = "sub_id"
            case leaveType = "leave_type"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            subId = try HomeHubInbox.uuid(c, .subId)
            day = try HomeHubInbox.day(c, .day)
            let raw = try c.decode(String.self, forKey: .leaveType)
            guard let t = LeaveType(rawValue: raw) else {
                throw DecodingError.dataCorruptedError(forKey: .leaveType, in: c, debugDescription: "假別看不懂")
            }
            leaveType = t
            hours = try c.decodeIfPresent(Double.self, forKey: .hours)
            content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
            note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        }
    }

    /// [v25.696 H13] expense.add 記一筆變動支出（台幣）。分類只收不用連別的資料的那幾種（HomeHubInbox.expenseCategories）
    struct ExpenseAdd: Decodable {
        var title: String
        var amount: Double
        var category: VariableCategory
        var day: Date
        var note: String
        /// [v25.701 H16] 掛到哪一趟旅遊（沒有就不掛）
        var tripId: UUID?

        private enum CodingKeys: String, CodingKey {
            case title, amount, category, day, note
            case tripId = "trip_id"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            title = try c.decode(String.self, forKey: .title)
            amount = try c.decode(Double.self, forKey: .amount)
            let raw = try c.decode(String.self, forKey: .category)
            guard let cat = VariableCategory(rawValue: raw), HomeHubInbox.expenseCategories.contains(cat) else {
                throw DecodingError.dataCorruptedError(forKey: .category, in: c, debugDescription: "分類不收")
            }
            category = cat
            day = try HomeHubInbox.day(c, .day)
            note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
            tripId = try HomeHubInbox.uuidOrNil(c, .tripId)
        }
    }

    /// [v25.696 H14] income.add 記一筆單次收入（台幣）：禮金、確幸、投資
    struct IncomeAdd: Decodable {
        var title: String
        var amount: Double
        var category: IncomeCategory
        var day: Date
        var note: String

        private enum CodingKeys: String, CodingKey { case title, amount, category, day, note }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            title = try c.decode(String.self, forKey: .title)
            amount = try c.decode(Double.self, forKey: .amount)
            let raw = try c.decode(String.self, forKey: .category)
            guard let cat = IncomeCategory(rawValue: raw), HomeHubInbox.incomeCategories.contains(cat) else {
                throw DecodingError.dataCorruptedError(forKey: .category, in: c, debugDescription: "分類不收")
            }
            category = cat
            day = try HomeHubInbox.day(c, .day)
            note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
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
    /// [v25.696] 從中樞記帳能用的分類：股票、房地產、汽車、節稅要連到別的資料，不收；收入只收單次的禮金、確幸、投資（薪水、獎金不從中樞寫）
    static let expenseCategories: Set<VariableCategory> = [.food, .transportation, .entertainment, .shopping, .dailyNecessities,
                                                           .medical, .education, .social, .tax, .other]
    static let incomeCategories: Set<IncomeCategory> = [.gift, .luck, .investment]
    /// 一筆最多記多少（中樞也擋）
    static let maxAmount: Double = 10_000_000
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

    /// [v25.701] 可以沒有的編號：null、沒有這個欄位＝nil；有寫卻不是 UUID 就整封不收
    static func uuidOrNil<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) throws -> UUID? {
        guard let text = try c.decodeIfPresent(String.self, forKey: key) else { return nil }
        guard let id = UUID(uuidString: text) else {
            throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "不是 UUID")
        }
        return id
    }

    /// [v25.701] 時間欄位（一定要有、看不懂就整封不收）
    static func time<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) throws -> Date {
        let text = try c.decode(String.self, forKey: key)
        guard let d = date(from: text) else {
            throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "時間看不懂")
        }
        return d
    }

    /// [v25.695] 日子欄位「2026-12-22」→ 這支手機時區那一天的 0 點。
    /// 用西元曆解析（手機設成民國曆也不會差 1911 年），startOfDay 照 App 其他地方用 Calendar.current
    static func day<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) throws -> Date {
        let text = try c.decode(String.self, forKey: key)
        let parts = text.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        var greg = Calendar(identifier: .gregorian)
        greg.timeZone = TimeZone.current
        guard text.count == 10, parts.count == 3, let y = parts[0], let m = parts[1], let d = parts[2] else {
            throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "日子看不懂")
        }
        let comps = DateComponents(calendar: greg, timeZone: greg.timeZone, year: y, month: m, day: d)
        guard comps.isValidDate(in: greg), let date = greg.date(from: comps) else {
            throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "沒有這一天")
        }
        return Calendar.current.startOfDay(for: date)
    }

    /// [v25.695] 班別欄位：null（或沒有這個欄位）＝沒有班；有寫就要是 ShiftType 認得的字，不然整封不收
    static func shift<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) throws -> ShiftType? {
        guard let raw = try c.decodeIfPresent(String.self, forKey: key) else { return nil }
        guard let t = ShiftType(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "班別看不懂")
        }
        return t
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
        case "shift.set": return "改班別"
        case "leave.add": return "加請假"
        case "expense.add": return "記支出"
        case "income.add": return "記收入"
        case "sub.task.done": return "部屬任務打勾"
        case "sub.task.add": return "交辦"
        case "equip.alarm.report": return "警報回報"
        case "equip.pm": return "機台 PM"
        case "meeting.item.done": return "會議決議打勾"
        case "bill.paid": return "卡費已繳"
        case "utility.add": return "記水電瓦斯"
        case "milestone.add": return "記家人的事"
        case "card.add":  return "加名片"
        case "trip.add":  return "加旅遊"
        case "growth.add": return "記身高體重"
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
    static func apply(_ mail: HomeHubMail, life: LifeStore, expense: ExpenseStore, finance: FinanceStore,
                      now: Date = Date()) -> HomeHubWriteOutcome {
        switch mail.body {
        case .taskAdd(let a):
            return addTask(a, mail: mail, life: life, now: now)
        case .taskDone(let d):
            return setTask(d, life: life, now: now)
        case .packAdd(let p):
            return addPack(p, mail: mail, life: life)
        case .packDone(let p):
            return setPack(p, life: life)
        case .shiftSet(let s):
            return setShift(s, life: life)
        case .leaveAdd(let l):
            return addLeave(l, mail: mail, life: life)
        case .expenseAdd(let e):
            return addExpense(e, mail: mail, expense: expense, life: life, now: now)
        case .incomeAdd(let i):
            return addIncome(i, mail: mail, expense: expense, now: now)
        case .subTaskDone(let d):
            return setSubTask(d, life: life, now: now)
        case .subTaskAdd(let a):
            return addSubTask(a, mail: mail, life: life, now: now)
        case .alarmReport(let r):
            return reportAlarm(r, life: life, now: now)
        case .equipPM(let p):
            return addPM(p, mail: mail, life: life, now: now)
        case .meetingItemDone(let d):
            return setMeetingItem(d, life: life, now: now)
        case .billPaid(let b):
            return setBillPaid(b, life: life, now: now)
        case .utilityAdd(let u):
            return addUtility(u, mail: mail, expense: expense, finance: finance, now: now)
        case .milestoneAdd(let m):
            return addMilestone(m, mail: mail, life: life, now: now)
        case .cardAdd(let c):
            return addCard(c, mail: mail, life: life, now: now)
        case .tripAdd(let t):
            return addTrip(t, mail: mail, life: life)
        case .growthAdd(let g):
            return addGrowth(g, mail: mail, life: life, now: now)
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

    // MARK: [v25.695 G19] 部屬的班別、請假

    private static func personName(_ sub: Subordinate) -> String {
        let n = clip(sub.name, 12)
        return n.isEmpty ? "未命名" : n
    }

    /// 「12/22（二）」
    static func dayLabel(_ day: Date) -> String {
        var greg = Calendar(identifier: .gregorian)
        greg.timeZone = TimeZone.current
        let c = greg.dateComponents([.month, .day, .weekday], from: day)
        let names = ["日", "一", "二", "三", "四", "五", "六"]
        let wd = ((c.weekday ?? 1) - 1 + 7) % 7
        return "\(c.month ?? 0)/\(c.day ?? 0)（\(names[wd])）"
    }

    /// 「4 小時」「2.5 小時」
    static func hoursText(_ h: Double) -> String {
        h == h.rounded() ? "\(Int(h)) 小時" : String(format: "%.1f 小時", h)
    }

    /// shift.set：那一天的班別是「那一天的第一筆排班」（跟 TeamDay、班表格子一樣）。
    /// 已經是要設的那一班＝already；手機上的跟 HUD 看到的（was）不一樣＝手機上改過了，以手機為準
    @MainActor
    private static func setShift(_ s: HomeHubMail.ShiftSet, life: LifeStore) -> HomeHubWriteOutcome {
        let want = s.type.map { "→ " + $0.shortLabel } ?? "清掉班別"
        guard let sub = life.subordinates.first(where: { $0.id == s.subId }) else {
            return HomeHubWriteOutcome(result: .gone, note: "這位同仁在 App 裡不在了", summary: "改班別：\(dayLabel(s.day)) \(want)")
        }
        let summary = "改班別：\(personName(sub)) \(dayLabel(s.day)) \(want)"
        if life.isArchived(sub.id) {
            return HomeHubWriteOutcome(result: .gone, note: "這位同仁已經轉出，不排班", summary: summary)
        }
        let cal = Calendar.current
        let current = sub.shifts.first(where: { cal.isDate($0.date, inSameDayAs: s.day) })?.type
        if current == s.type {
            return HomeHubWriteOutcome(result: .already, note: current.map { "本來就是\($0.shortLabel)" } ?? "本來就沒排班", summary: summary)
        }
        if current != s.was {
            return HomeHubWriteOutcome(result: .already, note: "手機上已經是\(current?.shortLabel ?? "沒排班")，以手機為準", summary: summary)
        }
        life.setShift(subordinateId: sub.id, date: s.day, type: s.type)
        return HomeHubWriteOutcome(result: .done, note: "", summary: summary)
    }

    /// 請假的起訖時間和時數。有效班別跟請假編輯頁（RecordEditorSheet.effectiveShiftType）同一套：
    /// 那天有排、而且是有上班時間的班就用它；排休、時差假＝沒有；沒排班的平日當日值班、週末沒有。
    /// • 整個班（hours 是 nil）：從那一班的上班時間請到下班（跨夜的延到隔天），時數＝上班時段−休息時段；那天沒有要上班的班回 nil
    /// • 幾小時：從那一班的上班時間開始（沒有班就 08:30，跟編輯頁的預設一樣），碰到休息時段往後延，時數就是選的時數
    static func leaveSpan(sub: Subordinate, day: Date, hours: Double?, schedule: ShiftSchedule,
                          cal: Calendar = .current) -> (start: Date, end: Date, hours: Double)? {
        let wd = cal.component(.weekday, from: day)
        let holiday = (wd == 1 || wd == 7)
        var shift: ShiftType? = holiday ? nil : .dayDuty
        if let assigned = sub.shifts.first(where: { cal.isDate($0.date, inSameDayAs: day) })?.type {
            shift = assigned.hasWorkTime ? assigned : nil
        }
        func window(_ r: ShiftTimeRange?, crossIfEqual: Bool) -> (start: Date, end: Date)? {
            guard let r = r, let s = cal.date(byAdding: .minute, value: r.startMinutes, to: day) else { return nil }
            let cross = crossIfEqual ? r.endMinutes <= r.startMinutes : r.endMinutes < r.startMinutes
            guard let e = cal.date(byAdding: .minute, value: r.endMinutes + (cross ? 1440 : 0), to: day), e > s else { return nil }
            return (s, e)
        }
        let work = shift.flatMap { window(schedule.range(for: $0, isHoliday: holiday), crossIfEqual: true) }
        let rest = shift.flatMap { window(schedule.restRange(for: $0), crossIfEqual: false) }
        func restHours(_ from: Date, _ to: Date) -> Double {
            guard let r = rest else { return 0 }
            return max(0, min(r.end, to).timeIntervalSince(max(r.start, from))) / 3600
        }
        guard let h = hours else {
            guard let w = work else { return nil }
            return (w.start, w.end, max(0, w.end.timeIntervalSince(w.start) / 3600 - restHours(w.start, w.end)))
        }
        let start = work?.start ?? cal.date(bySettingHour: 8, minute: 30, second: 0, of: day) ?? day
        var end = start.addingTimeInterval(h * 3600)
        for _ in 0..<3 {   // 休息時段只有一段：最多延兩次就停
            let next = start.addingTimeInterval((h + restHours(start, end)) * 3600)
            if abs(next.timeIntervalSince(end)) < 1 { break }
            end = next
        }
        return (start, end, h)
    }

    /// leave.add：拿信的編號當請假紀錄的編號（寫過了＝already）；那天已經有同一種假的請假也不加。
    /// 事由沒寫就用假別當事由（App 的請假一定有事由）；備註沒寫就記「從家庭中樞排（誰）」
    @MainActor
    private static func addLeave(_ l: HomeHubMail.LeaveAdd, mail: HomeHubMail, life: LifeStore) -> HomeHubWriteOutcome {
        let what = "\(l.leaveType.rawValue) \(l.hours.map { hoursText($0) } ?? "整個班")"
        guard var sub = life.subordinates.first(where: { $0.id == l.subId }) else {
            return HomeHubWriteOutcome(result: .gone, note: "這位同仁在 App 裡不在了", summary: "加請假：\(dayLabel(l.day)) \(what)")
        }
        let summary = "加請假：\(personName(sub)) \(dayLabel(l.day)) \(what)"
        if life.isArchived(sub.id) {
            return HomeHubWriteOutcome(result: .gone, note: "這位同仁已經轉出，不加請假", summary: summary)
        }
        let content = l.content.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = l.note.trimmingCharacters(in: .whitespacesAndNewlines)
        var hoursOK = true   // 幾小時：0.5～24、以半小時為單位（中樞也擋）
        if let h = l.hours {
            hoursOK = h >= 0.5 && h <= 24 && (h * 2).rounded() == h * 2
        }
        guard content.count <= 100, note.count <= 200, hoursOK else {
            return HomeHubWriteOutcome(result: .rejected, note: "內容格式不對", summary: summary)
        }
        if sub.records.contains(where: { $0.id == mail.id }) {
            return HomeHubWriteOutcome(result: .already, note: "這筆請假已經在了", summary: summary)
        }
        let cal = Calendar.current
        // 那天（請假的開始到結束那幾天，含頭尾）已經有同一種假：跟 TeamDay 的請假判斷一樣
        let same = sub.records.contains { r in
            guard r.type == .leave, r.leaveType == l.leaveType else { return false }
            let first = cal.startOfDay(for: r.date)
            let last = cal.startOfDay(for: r.endDate ?? r.date)
            return first <= l.day && l.day <= last
        }
        if same {
            return HomeHubWriteOutcome(result: .already, note: "那天已經有一筆\(l.leaveType.rawValue)", summary: summary)
        }
        guard let span = leaveSpan(sub: sub, day: l.day, hours: l.hours, schedule: ShiftScheduleStore.shared.schedule, cal: cal) else {
            return HomeHubWriteOutcome(result: .rejected, note: "那天沒有要上班的班（週末沒排班、排休或時差假），整個班算不出時數，請選幾小時",
                                       summary: summary)
        }
        let who = mail.who.trimmingCharacters(in: .whitespacesAndNewlines)
        let rec = SubordinateRecord(id: mail.id, type: .leave,
                                    content: content.isEmpty ? l.leaveType.rawValue : content,
                                    date: span.start, endDate: span.end,
                                    note: note.isEmpty ? (who.isEmpty ? "從家庭中樞排" : "從家庭中樞排（\(clip(who, 10))）") : note,
                                    severity: nil, leaveType: l.leaveType, leaveHours: span.hours)
        sub.records.append(rec)
        life.update(sub)
        return HomeHubWriteOutcome(result: .done, note: "", summary: summary)
    }

    // MARK: [v25.696 H13、H14] 記帳

    /// 「NT$1,234」（小數最多兩位）
    static func moneyText(_ v: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .decimal
        f.maximumFractionDigits = 2
        return "NT$" + (f.string(from: NSNumber(value: v)) ?? String(v))
    }

    /// 記帳的時間：今天記的用現在，前幾天的記在那天中午（HUD 只選日子）
    static func entryTime(_ day: Date, now: Date, cal: Calendar = .current) -> Date {
        if cal.isDate(day, inSameDayAs: now) { return now }
        return cal.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
    }

    /// 金額、名稱、備註、日子都在範圍內（中樞也擋；日子不能是明天以後）
    private static func ledgerOK(title: String, note: String, amount: Double, day: Date, now: Date) -> Bool {
        guard !title.isEmpty, title.count <= 60, note.count <= 200 else { return false }
        guard amount.isFinite, amount > 0, amount <= maxAmount else { return false }
        return day <= Calendar.current.startOfDay(for: now)
    }

    /// expense.add：拿信的編號當這筆支出的編號（寫過了＝already）；那天已經有一筆名稱、金額都一樣的變動支出也不記
    ///（多半是手機上記過了；真的有兩筆請在 App 裡記）
    @MainActor
    private static func addExpense(_ e: HomeHubMail.ExpenseAdd, mail: HomeHubMail, expense: ExpenseStore, life: LifeStore,
                                   now: Date) -> HomeHubWriteOutcome {
        let title = e.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = e.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = "記支出：\(clip(title, 20)) \(moneyText(e.amount))（\(e.category.rawValue)，\(dayLabel(e.day))）"
        guard ledgerOK(title: title, note: note, amount: e.amount, day: e.day, now: now) else {
            return HomeHubWriteOutcome(result: .rejected, note: "內容格式不對", summary: summary)
        }
        if expense.expenses.contains(where: { $0.id == mail.id }) {
            return HomeHubWriteOutcome(result: .already, note: "這筆支出已經在了", summary: summary)
        }
        let cal = Calendar.current
        let key = sameNameKey(title)
        let twin = expense.expenses.contains { x in
            guard x.expenseType == .variable, cal.isDate(x.date, inSameDayAs: e.day) else { return false }
            return abs(x.amount - e.amount) < 0.005 && sameNameKey(x.title) == key
        }
        if twin {
            return HomeHubWriteOutcome(result: .already, note: "那天已經有一筆名稱、金額都一樣的支出，沒有再記", summary: summary)
        }
        var item = Expense(id: mail.id, title: title, amount: e.amount, date: entryTime(e.day, now: now, cal: cal),
                           expenseType: .variable, variableCategory: e.category, note: note)
        // [v25.701 H16] 掛到那一趟旅遊；那一趟在 App 裡不在了就照記、不掛，跟中樞說一聲
        var said = ""
        if let tid = e.tripId {
            if life.tripPlans.contains(where: { $0.id == tid }) {
                item.linkedTripPlanId = tid
            } else {
                said = "那一趟旅遊在 App 裡不在了，支出記了、沒有掛旅遊"
            }
        }
        expense.add(item)
        return HomeHubWriteOutcome(result: .done, note: said, summary: summary)
    }

    /// income.add：單次收入；規則跟 expense.add 一樣（信的編號、同一天名稱金額一樣的不再記）
    @MainActor
    private static func addIncome(_ i: HomeHubMail.IncomeAdd, mail: HomeHubMail, expense: ExpenseStore, now: Date) -> HomeHubWriteOutcome {
        let title = i.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = i.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = "記收入：\(clip(title, 20)) \(moneyText(i.amount))（\(i.category.rawValue)，\(dayLabel(i.day))）"
        guard ledgerOK(title: title, note: note, amount: i.amount, day: i.day, now: now) else {
            return HomeHubWriteOutcome(result: .rejected, note: "內容格式不對", summary: summary)
        }
        if expense.incomes.contains(where: { $0.id == mail.id }) {
            return HomeHubWriteOutcome(result: .already, note: "這筆收入已經在了", summary: summary)
        }
        let cal = Calendar.current
        let key = sameNameKey(title)
        let twin = expense.incomes.contains { x in
            guard x.period == .once, cal.isDate(x.date, inSameDayAs: i.day) else { return false }
            return abs(x.amount - i.amount) < 0.005 && sameNameKey(x.title) == key
        }
        if twin {
            return HomeHubWriteOutcome(result: .already, note: "那天已經有一筆名稱、金額都一樣的收入，沒有再記", summary: summary)
        }
        let item = Income(id: mail.id, title: title, amount: i.amount, date: entryTime(i.day, now: now, cal: cal),
                          category: i.category, period: .once, isFixedSalary: false, note: note)
        expense.add(item)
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

// MARK: - [v25.701] 多收的十一種：信的格式（欄位照 LifeGood寫回介面.md 第 7 節）

extension HomeHubMail {
    /// sub.task.done 部屬任務設成完成或未完成
    struct SubTaskDone: Decodable {
        var subId: UUID
        var taskId: UUID
        var done: Bool
        var at: Date

        private enum CodingKeys: String, CodingKey {
            case done, at
            case subId = "sub_id"
            case taskId = "task_id"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            subId = try HomeHubInbox.uuid(c, .subId)
            taskId = try HomeHubInbox.uuid(c, .taskId)
            done = try c.decode(Bool.self, forKey: .done)
            at = try HomeHubInbox.time(c, .at)
        }
    }

    /// sub.task.add 交辦一件給一位部屬
    struct SubTaskAdd: Decodable {
        var subId: UUID
        var topic: String
        var content: String
        var due: Date?

        private enum CodingKeys: String, CodingKey {
            case topic, content, due
            case subId = "sub_id"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            subId = try HomeHubInbox.uuid(c, .subId)
            topic = try c.decode(String.self, forKey: .topic)
            content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
            due = try c.decodeIfPresent(String.self, forKey: .due) == nil ? nil : try HomeHubInbox.time(c, .due)
        }
    }

    /// equip.alarm.report 警報任務的處理措施、回復結果；done＝順便把任務設成完成。
    /// was_action、was_result＝HUD 送出時看到的內容（手機上後來改過就以手機為準）
    struct AlarmReport: Decodable {
        var subId: UUID
        var taskId: UUID
        var action: String
        var result: String
        var wasAction: String
        var wasResult: String
        var done: Bool
        var at: Date

        private enum CodingKeys: String, CodingKey {
            case action, result, done, at
            case subId = "sub_id"
            case taskId = "task_id"
            case wasAction = "was_action"
            case wasResult = "was_result"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            subId = try HomeHubInbox.uuid(c, .subId)
            taskId = try HomeHubInbox.uuid(c, .taskId)
            action = try c.decode(String.self, forKey: .action)
            result = try c.decode(String.self, forKey: .result)
            wasAction = try c.decodeIfPresent(String.self, forKey: .wasAction) ?? ""
            wasResult = try c.decodeIfPresent(String.self, forKey: .wasResult) ?? ""
            done = try c.decode(Bool.self, forKey: .done)
            at = try HomeHubInbox.time(c, .at)
        }
    }

    /// equip.pm 機台 PM 停機、完成復機
    struct EquipPM: Decodable {
        var equipmentId: UUID
        var phase: PMPhase
        var at: Date
        var note: String

        private enum CodingKeys: String, CodingKey {
            case phase, at, note
            case equipmentId = "equipment_id"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            equipmentId = try HomeHubInbox.uuid(c, .equipmentId)
            let raw = try c.decode(String.self, forKey: .phase)
            guard let p = PMPhase(rawValue: raw) else {
                throw DecodingError.dataCorruptedError(forKey: .phase, in: c, debugDescription: "PM 階段看不懂")
            }
            phase = p
            at = try HomeHubInbox.time(c, .at)
            note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        }
    }

    /// meeting.item.done 會議決議設成完成或未完成
    struct MeetingItemDone: Decodable {
        var subId: UUID
        var meetingId: UUID
        var itemId: UUID
        var done: Bool
        var at: Date

        private enum CodingKeys: String, CodingKey {
            case done, at
            case subId = "sub_id"
            case meetingId = "meeting_id"
            case itemId = "item_id"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            subId = try HomeHubInbox.uuid(c, .subId)
            meetingId = try HomeHubInbox.uuid(c, .meetingId)
            itemId = try HomeHubInbox.uuid(c, .itemId)
            done = try c.decode(Bool.self, forKey: .done)
            at = try HomeHubInbox.time(c, .at)
        }
    }

    /// bill.paid 一期卡費標成已繳（paid 是 false＝取消已繳）。key 是哪一期（「2026-12」，照 App 送給中樞的帳單編號）
    struct BillPaid: Decodable {
        var cardId: UUID
        var key: String
        var paid: Bool
        var day: Date

        private enum CodingKeys: String, CodingKey {
            case key, paid, day
            case cardId = "card_id"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            cardId = try HomeHubInbox.uuid(c, .cardId)
            key = try c.decode(String.self, forKey: .key)
            paid = try c.decode(Bool.self, forKey: .paid)
            day = try HomeHubInbox.day(c, .day)
        }
    }

    /// utility.add 記一期水電瓦斯帳單。meter_id 是哪個表（沒有＝那一種只有一個表）；度數、計費期間可以沒有
    struct UtilityAdd: Decodable {
        var estateId: UUID
        var type: UtilityType
        var meterId: String?
        /// 繳費日
        var day: Date
        var amount: Double
        var usage: Double?
        /// 計費期間「2026-08-17」～「2026-10-18」
        var start: String?
        var end: String?
        var note: String

        private enum CodingKeys: String, CodingKey {
            case type, day, amount, usage, start, end, note
            case estateId = "estate_id"
            case meterId = "meter_id"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            estateId = try HomeHubInbox.uuid(c, .estateId)
            let raw = try c.decode(String.self, forKey: .type)
            guard let t = UtilityType(rawValue: raw) else {
                throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "帳單種類看不懂")
            }
            type = t
            meterId = try c.decodeIfPresent(String.self, forKey: .meterId)
            day = try HomeHubInbox.day(c, .day)
            amount = try c.decode(Double.self, forKey: .amount)
            usage = try c.decodeIfPresent(Double.self, forKey: .usage)
            start = try c.decodeIfPresent(String.self, forKey: .start)
            end = try c.decodeIfPresent(String.self, forKey: .end)
            note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        }
    }

    /// milestone.add 記一件家人的事。member_id 是哪一位（沒有＝全家）
    struct MilestoneAdd: Decodable {
        var title: String
        var day: Date
        var memberId: UUID?
        var note: String

        private enum CodingKeys: String, CodingKey {
            case title, day, note
            case memberId = "member_id"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            title = try c.decode(String.self, forKey: .title)
            day = try HomeHubInbox.day(c, .day)
            memberId = try HomeHubInbox.uuidOrNil(c, .memberId)
            note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        }
    }

    /// card.add 加一張名片（不收照片）
    struct CardAdd: Decodable {
        var name: String
        var company: String
        var jobTitle: String
        var phone: String
        var email: String
        var note: String

        private enum CodingKeys: String, CodingKey {
            case name, company, phone, email, note
            case jobTitle = "job_title"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            company = try c.decodeIfPresent(String.self, forKey: .company) ?? ""
            jobTitle = try c.decodeIfPresent(String.self, forKey: .jobTitle) ?? ""
            phone = try c.decodeIfPresent(String.self, forKey: .phone) ?? ""
            email = try c.decodeIfPresent(String.self, forKey: .email) ?? ""
            note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        }
    }

    /// trip.add 加一趟旅遊（只有名稱、出發時間、幾天；景點在 App 裡排）
    struct TripAdd: Decodable {
        var title: String
        var start: Date
        var days: Int
        var note: String

        private enum CodingKeys: String, CodingKey { case title, start, days, note }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            title = try c.decode(String.self, forKey: .title)
            start = try HomeHubInbox.time(c, .start)
            days = try c.decode(Int.self, forKey: .days)
            note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        }
    }

    /// growth.add 小孩的身高（公分）、體重（公斤），至少一個
    struct GrowthAdd: Decodable {
        var memberId: UUID
        var day: Date
        var height: Double?
        var weight: Double?
        var note: String

        private enum CodingKeys: String, CodingKey {
            case day, height, weight, note
            case memberId = "member_id"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            memberId = try HomeHubInbox.uuid(c, .memberId)
            day = try HomeHubInbox.day(c, .day)
            height = try c.decodeIfPresent(Double.self, forKey: .height)
            weight = try c.decodeIfPresent(Double.self, forKey: .weight)
            note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        }
    }
}

// MARK: - [v25.701] 多收的十一種：判斷規則、寫入
//
// 共同規矩跟前面八種一樣：新增的拿信的編號當資料的編號（寫過了＝already）；打勾類照 task.done（手機上比較晚打勾以手機為準）；
// 找不到、已轉出、停用＝gone；內容不對＝rejected。

extension HomeHubInbox {
    private static func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    private static func out(_ result: HomeHubWriteResult, _ note: String, _ summary: String) -> HomeHubWriteOutcome {
        HomeHubWriteOutcome(result: result, note: note, summary: summary)
    }

    /// 「從家庭中樞記（峰哥）」
    private static func fromHub(_ mail: HomeHubMail, _ verb: String) -> String {
        let who = trim(mail.who)
        return who.isEmpty ? "從家庭中樞\(verb)" : "從家庭中樞\(verb)（\(clip(who, 10))）"
    }

    private static func memberName(_ m: FamilyMember) -> String {
        let zh = trim(m.chineseName)
        let en = trim(m.englishName)
        return clip(zh.isEmpty ? (en.isEmpty ? m.role.rawValue : en) : zh, 12)
    }

    private static func taskName(_ t: SubordinateTask) -> String {
        let topic = trim(t.topic)
        return clip(topic.isEmpty ? (trim(t.content).isEmpty ? "未命名的任務" : t.content) : topic, 24)
    }

    /// 打勾類共用：已經是這樣、手機上比較晚打勾＝already 的那句；nil＝要改
    private static func keepReason(isDone: Bool, doneAt: Date?, want: Bool, at: Date) -> String? {
        if isDone == want { return want ? "本來就是完成" : "本來就是未完成" }
        if !want, let finished = doneAt, finished > at { return "手機上 \(timeText(finished)) 才打勾，以手機為準" }
        return nil
    }

    /// 任務換過人（轉組織、改指派）也找得到現在在誰那裡；已轉出的不動
    @MainActor
    private static func holder(of taskId: UUID, preferring subId: UUID, life: LifeStore) -> (sub: Subordinate, task: SubordinateTask)? {
        guard let id = life.taskHolderId(taskId, preferring: subId), !life.isArchived(id),
              let sub = life.subordinates.first(where: { $0.id == id }),
              let task = sub.tasks.first(where: { $0.id == taskId }) else { return nil }
        return (sub, task)
    }

    /// sub.task.done
    @MainActor
    private static func setSubTask(_ d: HomeHubMail.SubTaskDone, life: LifeStore, now: Date) -> HomeHubWriteOutcome {
        let want = d.done ? "完成" : "未完成"
        guard let h = holder(of: d.taskId, preferring: d.subId, life: life) else {
            return out(.gone, "這件任務在 App 裡不在了", "部屬任務設成\(want)")
        }
        let summary = "部屬任務設成\(want)：\(personName(h.sub)) \(taskName(h.task))"
        if let why = keepReason(isDone: h.task.isCompleted, doneAt: h.task.completedAt, want: d.done, at: d.at) {
            return out(.already, why, summary)
        }
        life.toggleTaskCompletion(subordinateId: h.sub.id, taskId: h.task.id, forcedCompletedAt: d.done ? min(d.at, now) : nil)
        return out(.done, "", summary)
    }

    /// sub.task.add
    @MainActor
    private static func addSubTask(_ a: HomeHubMail.SubTaskAdd, mail: HomeHubMail, life: LifeStore, now: Date) -> HomeHubWriteOutcome {
        let topic = trim(a.topic)
        let content = trim(a.content)
        guard let sub = life.subordinates.first(where: { $0.id == a.subId }), !life.isArchived(a.subId) else {
            return out(.gone, "這位同仁在 App 裡不在了或已經轉出", "交辦：" + clip(topic, 24))
        }
        let summary = "交辦：\(personName(sub)) \(clip(topic, 24))"
        guard !topic.isEmpty, topic.count <= 60, content.count <= 500 else { return out(.rejected, "內容格式不對", summary) }
        if life.taskHolderId(mail.id) != nil { return out(.already, "這件任務已經在了", summary) }
        let task = SubordinateTask(id: mail.id, topic: topic, content: content, date: min(mail.createdAt ?? now, now),
                                   dueDate: a.due, note: fromHub(mail, "交辦"))
        var edited = sub
        edited.tasks.append(task)
        life.update(edited)
        life.syncReminderForSubordinateTask(subordinateId: sub.id, taskId: task.id)
        return out(.done, "", summary)
    }

    /// equip.alarm.report：只寫警報自動掛的那種任務。手機上的處理措施、回復結果跟 HUD 看到的不一樣＝手機上改過了，以手機為準
    @MainActor
    private static func reportAlarm(_ r: HomeHubMail.AlarmReport, life: LifeStore, now: Date) -> HomeHubWriteOutcome {
        let action = trim(r.action)
        let result = trim(r.result)
        guard let h = holder(of: r.taskId, preferring: r.subId, life: life) else {
            return out(.gone, "這件警報任務在 App 裡不在了", "警報回報")
        }
        let summary = "警報回報：\(clip(h.task.equipmentLink?.equipmentName ?? taskName(h.task), 20))"
        guard h.task.equipmentLink != nil else { return out(.rejected, "這件不是警報任務", summary) }
        guard !action.isEmpty || !result.isEmpty, action.count <= 500, result.count <= 500 else {
            return out(.rejected, "內容格式不對", summary)
        }
        let nowAction = trim(h.task.responseAction)
        let nowResult = trim(h.task.responseResult)
        let sameText = nowAction == action && nowResult == result
        if !sameText, nowAction != trim(r.wasAction) || nowResult != trim(r.wasResult) {
            return out(.already, "手機上已經改過回報內容，以手機為準", summary)
        }
        let finish = r.done && !h.task.isCompleted
        if sameText && !finish { return out(.already, "本來就是這樣", summary) }
        if !sameText {
            life.mutateSubordinateTaskFields(subordinateId: h.sub.id, taskId: h.task.id) { t in
                t.responseAction = action
                t.responseResult = result
            }
        }
        if finish {
            life.toggleTaskCompletion(subordinateId: h.sub.id, taskId: h.task.id, forcedCompletedAt: min(r.at, now))
        }
        return out(.done, "", summary)
    }

    /// equip.pm：照機台詳情「＋」的寫法加一筆。最後一筆已經是同一個階段＝already（停機中不會再停一次）
    @MainActor
    private static func addPM(_ p: HomeHubMail.EquipPM, mail: HomeHubMail, life: LifeStore, now: Date) -> HomeHubWriteOutcome {
        let note = trim(p.note)
        let what = p.phase == .shutdown ? "PM 停機" : "PM 完成復機"
        guard var eq = life.equipment(id: p.equipmentId) else { return out(.gone, "這台機台在 App 裡不在了", what) }
        let summary = "\(what)：\(clip(eq.name.isEmpty ? "未命名設備" : eq.name, 20)) \(timeText(p.at))"
        if life.isEquipmentRetired(eq.id) { return out(.gone, "這台機台已經停用", summary) }
        guard note.count <= 200, p.at <= now.addingTimeInterval(300) else { return out(.rejected, "時間或內容不對", summary) }
        if eq.pmRecords.contains(where: { $0.id == mail.id }) { return out(.already, "這筆已經在了", summary) }
        let last = eq.pmRecords.filter { $0.phase != nil }.max { $0.date < $1.date }
        if let l = last {
            if l.phase == p.phase {
                return out(.already, "手機上 \(timeText(l.date)) 就已經是\(p.phase == .shutdown ? "停機中" : "復機了")", summary)
            }
            if p.at < l.date { return out(.rejected, "時間比手機上最後一筆 PM（\(timeText(l.date))）還早", summary) }
        } else if p.phase == .restored {
            return out(.rejected, "這台沒有停機紀錄，不能記復機", summary)
        }
        eq.pmRecords.append(EquipmentPMRecord(id: mail.id, date: min(p.at, now), note: note, phase: p.phase))
        life.upsertEquipment(eq)
        return out(.done, "", summary)
    }

    /// meeting.item.done
    @MainActor
    private static func setMeetingItem(_ d: HomeHubMail.MeetingItemDone, life: LifeStore, now: Date) -> HomeHubWriteOutcome {
        let want = d.done ? "完成" : "未完成"
        guard let sid = life.meetingHolderId(d.meetingId, preferring: d.subId), !life.isArchived(sid),
              let meeting = life.subordinates.first(where: { $0.id == sid })?.meetings.first(where: { $0.id == d.meetingId }),
              let item = meeting.allItems.first(where: { $0.id == d.itemId }) else {
            return out(.gone, "這項決議在 App 裡不在了", "會議決議設成\(want)")
        }
        let summary = "會議決議設成\(want)：\(clip(item.content, 24))"
        if let why = keepReason(isDone: item.isCompleted, doneAt: item.completedAt, want: d.done, at: d.at) {
            return out(.already, why, summary)
        }
        life.toggleMeetingItemCompletion(subordinateId: sid, meetingId: meeting.id, itemId: item.id,
                                         forcedCompletedAt: d.done ? min(d.at, now) : nil)
        return out(.done, "", summary)
    }

    /// bill.paid：只有信用卡卡費有「已繳」可以標（固定支出、房貸 App 照扣款日算，沒有這個欄位）。
    /// 從哪個帳戶繳照這張卡這一期原本的扣款帳戶、繳全額；要改請在 App 的財富頁改
    @MainActor
    private static func setBillPaid(_ b: HomeHubMail.BillPaid, life: LifeStore, now: Date) -> HomeHubWriteOutcome {
        let what = b.paid ? "標成已繳" : "取消已繳"
        guard let card = life.milestones.first(where: { $0.id == b.cardId && $0.financeSubCategory == .creditCard }) else {
            return out(.gone, "這張卡在 App 裡不在了", "卡費\(what)")
        }
        let summary = "卡費\(what)：\(clip(trim(card.cardName ?? "").isEmpty ? "信用卡" : (card.cardName ?? ""), 16)) \(b.key)"
        guard b.key.count == 7, b.day <= Calendar.current.startOfDay(for: now) else { return out(.rejected, "內容格式不對", summary) }
        let prefs = life.wealthBook.card(card.id)
        let paidAt = prefs.statements?[b.key]?.paidDate
        if b.paid {
            if paidAt != nil { return out(.already, "本來就標已繳了", summary) }
            let payer = WealthCardCycle.payer(statementKey: b.key, linked: card.linkedBankMilestoneId, history: prefs.payFrom)
            life.markStatementPaid(cardId: card.id, key: b.key, date: b.day, account: payer, amount: nil)
        } else {
            if paidAt == nil { return out(.already, "本來就沒有標已繳", summary) }
            life.clearStatementPaid(cardId: card.id, key: b.key)
        }
        return out(.done, "", summary)
    }

    /// utility.add：照繳費表單的寫法記一期（一筆連到房子的支出＋一期繳費＋度數和計費期間）。不指定扣款帳戶、沒有照片，要補請在 App 補
    @MainActor
    private static func addUtility(_ u: HomeHubMail.UtilityAdd, mail: HomeHubMail, expense: ExpenseStore, finance: FinanceStore,
                                   now: Date) -> HomeHubWriteOutcome {
        let note = trim(u.note)
        guard var estate = finance.realEstates.first(where: { $0.id == u.estateId }) else {
            return out(.gone, "這間房子在 App 裡不在了", "記\(u.type.rawValue)")
        }
        let summary = "記\(u.type.rawValue)：\(clip(estate.name, 14)) \(moneyText(u.amount))（\(dayLabel(u.day))）"
        guard u.amount.isFinite, u.amount > 0, u.amount <= maxAmount, note.count <= 200,
              u.day <= Calendar.current.startOfDay(for: now) else {
            return out(.rejected, "內容格式不對", summary)
        }
        if u.usage != nil, UtilityReadingIndex.validUsage(u.usage) == nil { return out(.rejected, "度數不對", summary) }
        let hasPeriod = u.start != nil || u.end != nil
        if hasPeriod, UtilityReadingIndex.validPeriod(start: u.start, end: u.end, paidOn: u.day) == nil {
            return out(.rejected, "計費期間不對（最長 6 個月、離繳費日不能太遠）", summary)
        }
        if estate.utilityPayments.contains(where: { $0.id == mail.id }) { return out(.already, "這一期已經在了", summary) }
        let slots = estate.utilityMeterSlots().filter { $0.type == u.type }
        if let mid = u.meterId, !slots.contains(where: { $0.id == mid }) { return out(.gone, "這個表在 App 裡不在了", summary) }
        if u.meterId == nil, slots.count > 1 { return out(.rejected, "這間房子有 \(slots.count) 個\(u.type.rawValue)的表，要選是哪一個", summary) }
        let cal = Calendar.current
        let index = UtilityReadingStore.shared.index
        let twin = estate.utilityPayments.contains { p in
            guard p.type == u.type, p.meterId == u.meterId || p.meterId == nil || u.meterId == nil else { return false }
            if cal.isDate(p.date, inSameDayAs: u.day), abs(p.amount - u.amount) < 0.005 { return true }
            guard let e = u.end, let v = index.value(for: p) else { return false }
            return v.period?.endKey == e
        }
        if twin { return out(.already, "這個表這一期已經記過了，沒有再記", summary) }
        let when = entryTime(u.day, now: now, cal: cal)
        let bill = Expense(title: "\(estate.name) - \(u.type.rawValue)", amount: u.amount, date: when,
                           expenseType: .variable, variableCategory: .realEstate, linkedRealEstateId: estate.id,
                           realEstateExpenseCategory: .utility, note: note)
        expense.add(bill)
        var record = UtilityPayment(id: mail.id, type: u.type, date: when, amount: u.amount, note: note, linkedExpenseId: bill.id)
        record.meterId = u.meterId
        estate.utilityPayments.append(record)
        UtilityReadingStore.shared.recordSave(paymentId: mail.id, estateId: estate.id, type: u.type, opened: .empty,
                                              edited: UtilityReadingDraft(usage: u.usage, startKey: hasPeriod ? u.start : nil,
                                                                          endKey: hasPeriod ? u.end : nil))
        finance.update(estate)
        UtilityHighNoticeCenter.shared.afterSave(estateId: estate.id, paymentId: mail.id, type: u.type)
        return out(.done, "", summary)
    }

    /// milestone.add：小孩、毛孩記在成長紀錄的「紀念時刻」；父母、兄弟姊妹、親屬記在那位的紀錄；配偶、全家記成人生里程碑（家庭）
    @MainActor
    private static func addMilestone(_ m: HomeHubMail.MilestoneAdd, mail: HomeHubMail, life: LifeStore, now: Date) -> HomeHubWriteOutcome {
        let title = trim(m.title)
        let note = trim(m.note)
        var member: FamilyMember?
        if let id = m.memberId {
            guard let found = life.familyMembers.first(where: { $0.id == id }) else {
                return out(.gone, "這位家人在 App 裡不在了", "記家人的事：" + clip(title, 24))
            }
            member = found
        }
        let summary = "記家人的事：\(member.map { memberName($0) } ?? "全家") \(clip(title, 24))（\(dayLabel(m.day))）"
        let cal = Calendar.current
        guard !title.isEmpty, title.count <= 60, note.count <= 200, m.day <= cal.startOfDay(for: now) else {
            return out(.rejected, "內容格式不對", summary)
        }
        let when = entryTime(m.day, now: now, cal: cal)
        let key = sameNameKey(title)
        let said = "那天已經有一筆一樣的，沒有再記"
        switch member?.role {
        case .some(.son), .some(.daughter), .some(.pet):
            guard let who = member else { break }
            if who.childRecords.contains(where: { $0.id == mail.id
                || (cal.isDate($0.date, inSameDayAs: m.day) && sameNameKey($0.title) == key) }) { return out(.already, said, summary) }
            life.mutateFamilyMember(who.id) { x in
                x.childRecords.append(ChildRecord(id: mail.id, type: .memorable, date: when, title: title, note: note))
            }
            return out(.done, "", summary)
        case .none, .some(.spouse):
            break
        default:
            guard let who = member else { break }
            if who.familyEvents.contains(where: { $0.id == mail.id
                || (cal.isDate($0.date, inSameDayAs: m.day) && sameNameKey($0.title) == key) }) { return out(.already, said, summary) }
            life.mutateFamilyMember(who.id) { x in
                x.familyEvents.append(FamilyEvent(id: mail.id, date: when, title: title, content: note))
            }
            return out(.done, "", summary)
        }
        if life.milestones.contains(where: { $0.id == mail.id
            || ($0.category == .family && cal.isDate($0.date, inSameDayAs: m.day) && sameNameKey($0.title) == key) }) {
            return out(.already, said, summary)
        }
        let full = member.map { note.isEmpty ? memberName($0) : memberName($0) + "：" + note } ?? note
        life.add(LifeMilestone(id: mail.id, title: title, date: when, category: .family, note: full))
        return out(.done, "", summary)
    }

    /// 電話只比數字
    private static func digits(_ s: String) -> String { s.filter { $0.isASCII && $0.isNumber } }

    /// card.add：同名同公司、或同一支電話的已經有了就不加
    @MainActor
    private static func addCard(_ c: HomeHubMail.CardAdd, mail: HomeHubMail, life: LifeStore, now: Date) -> HomeHubWriteOutcome {
        let name = trim(c.name)
        let company = trim(c.company)
        let phone = trim(c.phone)
        let summary = "加名片：\(clip(name, 12))\(company.isEmpty ? "" : "（\(clip(company, 14))）")"
        guard !name.isEmpty, name.count <= 40, company.count <= 60, c.jobTitle.count <= 40, phone.count <= 40,
              c.email.count <= 80, c.note.count <= 200 else {
            return out(.rejected, "內容格式不對", summary)
        }
        if life.businessCards.contains(where: { $0.id == mail.id }) { return out(.already, "這張名片已經在了", summary) }
        let number = digits(phone)
        let twin = life.businessCards.contains { x in
            if sameNameKey(x.name) == sameNameKey(name), sameNameKey(x.company) == sameNameKey(company) { return true }
            return number.count >= 8 && x.phones.contains { digits($0) == number }
        }
        if twin { return out(.already, "已經有同名同公司、或同一支電話的名片，沒有再加", summary) }
        let extra = trim(c.note)
        life.add(BusinessCard(id: mail.id, name: name, company: company, jobTitle: trim(c.jobTitle), phone: phone,
                              email: trim(c.email), note: extra.isEmpty ? fromHub(mail, "加") : extra, date: min(mail.createdAt ?? now, now)))
        return out(.done, "", summary)
    }

    /// trip.add：同一天出發、同名的已經有了就不加。App 的行程沒有「幾天」的欄位（照景點算），天數寫在備註
    @MainActor
    private static func addTrip(_ t: HomeHubMail.TripAdd, mail: HomeHubMail, life: LifeStore) -> HomeHubWriteOutcome {
        let title = trim(t.title)
        let note = trim(t.note)
        let summary = "加旅遊：\(clip(title, 20))（\(dayLabel(t.start))起 \(t.days) 天）"
        guard !title.isEmpty, title.count <= 60, (1...60).contains(t.days), note.count <= 200 else {
            return out(.rejected, "內容格式不對", summary)
        }
        if life.tripPlans.contains(where: { $0.id == mail.id }) { return out(.already, "這一趟已經在了", summary) }
        let cal = Calendar.current
        if life.tripPlans.contains(where: { cal.isDate($0.startDate, inSameDayAs: t.start) && sameNameKey($0.title) == sameNameKey(title) }) {
            return out(.already, "同一天出發、同名的已經有了，沒有再加", summary)
        }
        let days = "共 \(t.days) 天"
        life.upsertTripPlan(TripPlan(id: mail.id, title: title, startDate: t.start, note: note.isEmpty ? days : days + "\n" + note))
        return out(.done, "", summary)
    }

    /// growth.add：只收小孩；那天已經有一筆成長記錄＝以手機為準，不再加
    @MainActor
    private static func addGrowth(_ g: HomeHubMail.GrowthAdd, mail: HomeHubMail, life: LifeStore, now: Date) -> HomeHubWriteOutcome {
        var parts: [String] = []
        if let h = g.height { parts.append(String(format: "%.1f 公分", h)) }
        if let w = g.weight { parts.append(String(format: "%.1f 公斤", w)) }
        let what = parts.joined(separator: "、")
        guard let child = life.familyMembers.first(where: { $0.id == g.memberId && ($0.role == .son || $0.role == .daughter) }) else {
            return out(.gone, "這位小孩在 App 裡不在了", "記身高體重：" + what)
        }
        let summary = "記身高體重：\(memberName(child)) \(what)（\(dayLabel(g.day))）"
        let cal = Calendar.current
        let heightOK = g.height.map { $0.isFinite && $0 >= 30 && $0 <= 230 } ?? true
        let weightOK = g.weight.map { $0.isFinite && $0 >= 1 && $0 <= 200 } ?? true
        let note = trim(g.note)
        guard !parts.isEmpty, heightOK, weightOK, note.count <= 200, g.day <= cal.startOfDay(for: now) else {
            return out(.rejected, "內容格式不對", summary)
        }
        if child.childRecords.contains(where: { $0.id == mail.id || ($0.type == .growth && cal.isDate($0.date, inSameDayAs: g.day)) }) {
            return out(.already, "那天已經有一筆成長記錄，以手機為準", summary)
        }
        life.mutateFamilyMember(child.id) { x in
            x.childRecords.append(ChildRecord(id: mail.id, type: .growth, date: entryTime(g.day, now: now, cal: cal), title: "成長記錄",
                                              note: note, heightCm: g.height, weightKg: g.weight))
        }
        return out(.done, "", summary)
    }
}
