import Foundation

// MARK: - [v25.707] 我的行事曆的事務／會議 ↔ 部屬任務／部屬會議
//
// 使用者 12/29：新增行事曆的事務、會議時，想連到某位部屬的任務或會議；都還沒有的話，順手幫部屬新增一筆。
// 我的行事曆的編輯頁多一段「連結部屬」：〔連結既有的〕挑一件部屬任務或一場部屬會議，〔幫部屬新增一筆〕挑人、挑任務或會議，
// 按〔新增〕〔儲存〕時照這一筆的標題、日期、備註建好再連上。事件卡片看得到連的那一件（點了打開），
// 部屬任務、會議的卡片也看得到被我的行事曆哪幾筆連著。
//
// • 存法照 v25.703 收入關聯、v25.705 One on One：PersonalEvent 一個欄位都沒加——它的解碼沒有收「不認得的欄位」，
//   還沒更新的 iPhone／iPad 存一次行事曆就會把新欄位洗掉；另外存一個同步鍵 life_calendar_event_links_v1
//   （最上層是陣列，一個事件一筆，id＝PersonalEvent.id）。iCloud 增量、備份合併匯入照 id＋updatedAt 合併；
//   拿掉連結、刪掉事件不拿掉那一筆，改成空的墓碑（新的 updatedAt）：另一台還沒同步的舊那份才不會把它長回來。
//   每一筆的 extra 收以後版本多加的欄位，這台存一次不會洗掉。
// • 只記「連哪一件」：部屬任務、會議本身一個欄位都沒加、也不會被這裡改。任務、會議被移交給別人時照 id 找現在在誰身上
//   （taskHolderId／meetingHolderId）；被刪掉了就顯示「已經刪除」，讓使用者拿掉連結。
// • 新增的那一筆：任務＝主題照標題、內容照備註、截止照這一筆的開始時間；會議＝主題、開始時間、長度、備註照這一筆，
//   不設週期、不另外提醒（提醒照我的行事曆這一筆的設定，同一件事不會響兩次），也不寫進 Apple 行事曆。
//   重複的行程照「今天起下一次」的日子建（不然週會從一月開始，建出來的任務一出生就逾期）；
//   全日的：任務截止排在那天 23:59、會議排在那天 09:00 一小時（全日事件身上藏著的時分使用者看不到，不拿來用）。
// • 今天時間軸（靈動島、今天小工具、手錶）：我的行事曆一筆連著一場部屬會議、而且同一個時間，只留我的行事曆那一筆
//   （TodayAgenda；拿掉的是帶部屬名字的那一個，App Group 只會少字、不會多字）。
// • 隱私：只在 App 內頁。我的行事曆事件的標題、備註一個字都沒加（它們會進通知、Apple 行事曆），部屬名字不會跟著出去；
//   通知、小工具、手錶、鎖定畫面、靈動島、App Group 都沒碰。完整備份、「個人」匯出跟我的行事曆一起走。
//
// 要退回這一件：刪這個檔案、Views/Life/CalendarLinkViews.swift（兩個的 pbx 也要拿掉），以及 LifeStore、CloudSyncManager、
// UnifiedExport、MyCalendarView、SubordinateDetailView 裡標 [v25.707] 的那幾行。

/// 連的是部屬任務還是部屬會議
enum CalendarLinkKind: String, Codable, CaseIterable, Identifiable {
    case task
    case meeting

    var id: String { rawValue }
    var label: String { self == .task ? "部屬任務" : "部屬會議" }
    var shortLabel: String { self == .task ? "任務" : "會議" }
    var icon: String { self == .task ? "checklist" : "person.3.fill" }
}

/// 我的行事曆一筆事件連到哪一件部屬任務／會議（id＝PersonalEvent.id）
struct CalendarEventLink: Codable, Equatable, Identifiable {
    static let syncKey = "life_calendar_event_links_v1"

    let id: UUID
    /// "task"／"meeting"；nil＝拿掉連結（或事件刪掉了）的墓碑
    var kindRaw: String?
    /// 連的當下這件在誰身上（被移交之後照 itemId 找現在的人）
    var subordinateId: UUID?
    /// SubordinateTask.id／SubordinateMeeting.id
    var itemId: UUID?
    /// 寫入一律填；讀到 nil 當 distantPast
    var updatedAt: Date?
    /// 以後的版本多加的欄位原樣留著、原樣寫回
    var extra: [String: JSONValue]?

    init(id: UUID, kindRaw: String? = nil, subordinateId: UUID? = nil, itemId: UUID? = nil,
         updatedAt: Date? = nil, extra: [String: JSONValue]? = nil) {
        self.id = id
        self.kindRaw = kindRaw
        self.subordinateId = subordinateId
        self.itemId = itemId
        self.updatedAt = updatedAt
        self.extra = extra
    }

    var kind: CalendarLinkKind? { kindRaw.flatMap(CalendarLinkKind.init(rawValue:)) }
    /// 真的有連（不是墓碑）
    var isLive: Bool { kind != nil && itemId != nil && subordinateId != nil }
}

extension CalendarEventLink {
    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, kind, subordinateId, itemId, updatedAt
    }
    static let knownKeys: Set<String> = Set(CodingKeys.allCases.map { $0.rawValue })

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)                          // 解不開＝這一筆丟掉（lossyDecodeArray 逐筆）
        let k: String? = try? c.decodeIfPresent(String.self, forKey: .kind)
        kindRaw = k
        subordinateId = try? c.decodeIfPresent(UUID.self, forKey: .subordinateId)
        itemId = try? c.decodeIfPresent(UUID.self, forKey: .itemId)
        updatedAt = try? c.decodeIfPresent(Date.self, forKey: .updatedAt)
        extra = CompetencyCoding.readExtra(decoder, known: Self.knownKeys)
    }

    func encode(to encoder: Encoder) throws {
        try CompetencyCoding.writeExtra(extra, encoder, known: Self.knownKeys)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(kindRaw, forKey: .kind)
        try c.encodeIfPresent(subordinateId, forKey: .subordinateId)
        try c.encodeIfPresent(itemId, forKey: .itemId)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
    }

    /// 照 id 合併：同一筆取 updatedAt 新的（一樣新留 mine；拿掉連結的墓碑比舊的新就贏）；只有一邊有就留著
    static func merged(_ mine: [CalendarEventLink], _ other: [CalendarEventLink]) -> [CalendarEventLink] {
        CompetencyCoding.mergeList(mine, other, key: { $0.id }, stamp: { $0.updatedAt ?? .distantPast }) ?? []
    }
}

/// 編輯頁上「這一筆要連什麼」（存檔時才寫進 store）
enum CalendarLinkDraft: Equatable {
    /// 不連
    case none
    /// 連既有的那一件
    case existing(kind: CalendarLinkKind, subordinateId: UUID, itemId: UUID)
    /// 存檔時幫這位部屬新增一筆，再連上
    case create(kind: CalendarLinkKind, subordinateId: UUID)
}

/// 照 id 找到的那一件（現在在誰身上）
enum CalendarLinkTarget {
    case task(sub: Subordinate, task: SubordinateTask)
    case meeting(sub: Subordinate, meeting: SubordinateMeeting)
    /// 那一件被刪掉了（或那位部屬被刪了）
    case missing(kind: CalendarLinkKind)

    var kind: CalendarLinkKind {
        switch self {
        case .task: return .task
        case .meeting: return .meeting
        case .missing(let k): return k
        }
    }
}

extension LifeStore {
    /// 這一筆事件現在連著的（墓碑不算）
    func calendarLink(for eventId: UUID) -> CalendarEventLink? {
        calendarEventLinks.first { $0.id == eventId && $0.isLive }
    }

    /// 照 id 找連著的那一件現在的樣子（被移交了找現在的人；不見了＝missing）
    func calendarLinkTarget(_ link: CalendarEventLink) -> CalendarLinkTarget? {
        guard let kind = link.kind, let itemId = link.itemId else { return nil }
        switch kind {
        case .task:
            guard let h = taskHolderId(itemId, preferring: link.subordinateId),
                  let sub = subordinates.first(where: { $0.id == h }),
                  let t = sub.tasks.first(where: { $0.id == itemId }) else { return .missing(kind: .task) }
            return .task(sub: sub, task: t)
        case .meeting:
            guard let h = meetingHolderId(itemId, preferring: link.subordinateId),
                  let sub = subordinates.first(where: { $0.id == h }),
                  let m = sub.meetings.first(where: { $0.id == itemId }) else { return .missing(kind: .meeting) }
            return .meeting(sub: sub, meeting: m)
        }
    }

    func calendarLinkTarget(for eventId: UUID) -> CalendarLinkTarget? {
        calendarLink(for: eventId).flatMap { calendarLinkTarget($0) }
    }

    /// 編輯頁打開時的樣子（沒連＝.none）
    func calendarLinkDraft(for eventId: UUID) -> CalendarLinkDraft {
        guard let l = calendarLink(for: eventId), let k = l.kind, let item = l.itemId, let sub = l.subordinateId
        else { return .none }
        return .existing(kind: k, subordinateId: sub, itemId: item)
    }

    /// 連上（同一件就不寫、不推同步）
    func setCalendarLink(eventId: UUID, kind: CalendarLinkKind, subordinateId: UUID, itemId: UUID, now: Date = Date()) {
        if let cur = calendarLink(for: eventId), cur.kind == kind, cur.itemId == itemId, cur.subordinateId == subordinateId {
            return
        }
        let keep = calendarEventLinks.first { $0.id == eventId }?.extra
        let rec = CalendarEventLink(id: eventId, kindRaw: kind.rawValue, subordinateId: subordinateId, itemId: itemId,
                                    updatedAt: now, extra: keep)
        var list = calendarEventLinks
        if let i = list.firstIndex(where: { $0.id == eventId }) { list[i] = rec } else { list.append(rec) }
        calendarEventLinks = list
    }

    /// 拿掉連結（或事件刪掉了）：有連著才改成墓碑
    func clearCalendarLink(eventId: UUID, now: Date = Date()) {
        guard let i = calendarEventLinks.firstIndex(where: { $0.id == eventId }), calendarEventLinks[i].isLive else { return }
        var list = calendarEventLinks
        list[i] = CalendarEventLink(id: eventId, updatedAt: now, extra: nil)
        calendarEventLinks = list
    }

    /// [v25.708] 評分：部屬 id → 那一年被我的行事曆連著的任務、會議件數。
    /// • 計給那一件現在的負責人（被移交了算新的人）；同一件被好幾筆連著只算一次；連著的那一件被刪了不算。
    /// • 不重複的行事曆：算在那一筆開始的那一年。重複的行事曆：那一年真的有一次（ScoreYear.eventActive），而且連著的那一件也是那一年的
    ///   （任務看完成→截止→任務日期、會議看那一年有沒有開）——不然一筆從去年排到以後的週會，會讓去年、明年、後年都多一分。事件被刪了不算。
    /// • 應做未作為（缺失）的任務不算：連著缺失不該變成加分。
    /// year＝nil：不分年度
    func calendarLinkCredits(year: Int?) -> [UUID: Int] {
        let live = calendarEventLinks.filter { $0.isLive }
        guard !live.isEmpty else { return [:] }
        let events = Dictionary(personalEvents.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var items: [UUID: Set<UUID>] = [:]
        for link in live {
            guard let e = events[link.id] else { continue }
            if let y = year, !ScoreYear.eventActive(e, in: y) { continue }
            let repeatsYear: Int? = e.recurrence == .none ? nil : year
            switch calendarLinkTarget(link) {
            case .task(let sub, let t)? where !t.isDereliction:
                if let y = repeatsYear, !ScoreYear.contains(ScoreYear.taskDate(t), y) { continue }
                items[sub.id, default: []].insert(t.id)
            case .meeting(let sub, let m)?:
                if let y = repeatsYear, !m.heldIn(year: y) { continue }
                items[sub.id, default: []].insert(m.id)
            default:
                continue
            }
        }
        return items.mapValues { $0.count }
    }

    /// 連著這一件部屬任務／會議的我的行事曆事件（事件被刪掉的不算；照開始時間排）
    func calendarEvents(linkedTo itemId: UUID) -> [PersonalEvent] {
        let ids = Set(calendarEventLinks.filter { $0.isLive && $0.itemId == itemId }.map { $0.id })
        guard !ids.isEmpty else { return [] }
        return personalEvents.filter { ids.contains($0.id) }.sorted { $0.date < $1.date }
    }

    /// 能不能幫這位部屬新增（還在、沒轉出；存檔前再確認一次，挑的時候在職、存的時候可能已經轉出了）
    func canCreateCalendarLinkedItem(for subordinateId: UUID) -> Bool {
        subordinates.contains(where: { $0.id == subordinateId }) && !isArchived(subordinateId)
    }

    /// 新增的那一筆要用哪一天哪個時間：重複的行程用今天起的下一次（一年內找不到就用第一次）；全日的回那天 00:00
    static func calendarLinkAnchor(for e: PersonalEvent, now: Date = Date(), calendar cal: Calendar = .current) -> Date {
        var start = e.date
        if e.recurrence != .none {
            let today = cal.startOfDay(for: now)
            for offset in 0...400 {
                guard let day = cal.date(byAdding: .day, value: offset, to: today) else { break }
                if e.occurs(on: day, calendar: cal) {
                    start = e.occurrenceDate(on: day, calendar: cal)
                    break
                }
            }
        }
        return e.durationMinutes > 0 ? start : cal.startOfDay(for: start)
    }

    /// 照我的行事曆這一筆幫部屬新增一件任務（主題＝標題、內容＝備註、截止＝開始時間；全日＝那天 23:59）。回傳新任務的 id；人不在了、轉出了回 nil。
    /// @MainActor：Apple 提醒事項同步（syncReminderForSubordinateTask）只能在主執行緒叫
    @MainActor
    func addSubordinateTask(fromEvent e: PersonalEvent, subordinateId: UUID, now: Date = Date()) -> UUID? {
        guard canCreateCalendarLinkedItem(for: subordinateId),
              var sub = subordinates.first(where: { $0.id == subordinateId }) else { return nil }
        let cal = Calendar.current
        let anchor = Self.calendarLinkAnchor(for: e, now: now, calendar: cal)
        let due = e.durationMinutes > 0 ? anchor
            : (cal.date(bySettingHour: 23, minute: 59, second: 0, of: anchor) ?? anchor)
        let task = SubordinateTask(topic: e.title.trimmingCharacters(in: .whitespacesAndNewlines),
                                   content: e.note.trimmingCharacters(in: .whitespacesAndNewlines),
                                   date: now, dueDate: due)
        sub.tasks.append(task)
        update(sub)
        // Apple 提醒事項同步（開著才動作；同部屬卡片新增任務）
        syncReminderForSubordinateTask(subordinateId: subordinateId, taskId: task.id)
        return task.id
    }

    /// 照我的行事曆這一筆幫部屬新增一場會議（主題、開始時間、長度、備註照這一筆；全日＝那天 09:00 一小時；不設週期、不另外提醒）
    @MainActor
    func addSubordinateMeeting(fromEvent e: PersonalEvent, subordinateId: UUID, now: Date = Date()) -> UUID? {
        guard canCreateCalendarLinkedItem(for: subordinateId),
              var sub = subordinates.first(where: { $0.id == subordinateId }) else { return nil }
        let cal = Calendar.current
        let anchor = Self.calendarLinkAnchor(for: e, now: now, calendar: cal)
        let start = e.durationMinutes > 0 ? anchor
            : (cal.date(bySettingHour: 9, minute: 0, second: 0, of: anchor) ?? anchor)
        let meeting = SubordinateMeeting(topic: e.title.trimmingCharacters(in: .whitespacesAndNewlines),
                                         date: start,
                                         durationMinutes: e.durationMinutes > 0 ? e.durationMinutes : 60,
                                         note: e.note.trimmingCharacters(in: .whitespacesAndNewlines),
                                         createdAt: now)
        sub.meetings.append(meeting)
        update(sub)
        return meeting.id
    }
}
