import SwiftUI

// MARK: - [v25.707] 我的行事曆的事務／會議 ↔ 部屬任務、部屬會議（畫面）
//
// 資料與規則見 Models/CalendarEventLinks.swift。這個檔案有：
// • CalendarLinkRows：我的行事曆編輯頁「連結部屬」那一段的內容（Section 本身、標題、sheet 由編輯頁掛：
//   sheet 掛在 Form 的 Section 上會讓外層編輯頁被一併收掉，見 MeetingItemsEditor 註解）。
// • CalendarLinkPickerSheet：挑既有的部屬任務／會議，或挑要幫誰新增一筆。
// • CalendarLinkedItemBlock：事件卡片上「連結的部屬任務／會議」那一塊（點了打開那一件的卡片）。
// • CalendarBacklinkBlock：部屬任務、會議卡片上「我的行事曆」那一塊（只顯示，不再往下開，免得卡片一路疊下去）。
// 隱私：只在 App 內頁；匯出的圖、文字都不帶（部屬卡片的匯出走 cardBody，這兩塊放在它外面）。

enum CalendarLinkFormat {
    private static func fmt(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = pattern
        return f
    }
    private static let mdFmt = fmt("M/d (E)")
    private static let mdhmFmt = fmt("M/d (E) HH:mm")
    private static let ymdEFmt = fmt("yyyy/M/d (E)")
    private static let ymdhmFmt = fmt("yyyy/M/d (E) HH:mm")
    private static let gregorian = Calendar(identifier: .gregorian)

    /// 今年的不寫年份，別年的寫（週期會議第一場在去年、截止在明年，才不會看成今年）
    private static func thisYear(_ d: Date) -> Bool {
        gregorian.component(.year, from: d) == gregorian.component(.year, from: Date())
    }
    static func md(_ d: Date) -> String { thisYear(d) ? mdFmt.string(from: d) : ymdEFmt.string(from: d) }
    static func mdhm(_ d: Date) -> String { thisYear(d) ? mdhmFmt.string(from: d) : ymdhmFmt.string(from: d) }

    /// 週期會議用哪一場：preferFuture＝從 ref 起的下一場（卡片上顯示用）；否則離 ref 最近的那一場（挑選頁照這一筆的日子排用）。
    /// 不是週期的就是會議本身的時間
    static func occurrence(_ m: SubordinateMeeting, near ref: Date, preferFuture: Bool) -> Date {
        guard m.rule != nil else { return m.date }
        let occs = m.expandedOccurrences(from: ref.addingTimeInterval(-200 * 86_400),
                                         horizon: ref.addingTimeInterval(400 * 86_400))
            .filter { !$0.isCancelled }
            .map(\.date)
        if preferFuture, let next = occs.filter({ $0 >= ref }).min() { return next }
        return occs.min(by: { abs($0.timeIntervalSince(ref)) < abs($1.timeIntervalSince(ref)) }) ?? m.date
    }

    static func name(_ s: Subordinate) -> String {
        let n = s.name.trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? "未命名" : n
    }

    static func taskTitle(_ t: SubordinateTask) -> String {
        let s = t.topic.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.isEmpty { return s }
        let c = t.content.trimmingCharacters(in: .whitespacesAndNewlines)
        return c.isEmpty ? "（未填主題）" : c
    }

    static func meetingTitle(_ m: SubordinateMeeting) -> String {
        let s = m.topic.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? "（未填主題）" : s
    }

    /// 任務那一行的狀態：「已完成」「截止 12/30 (二)」「沒有截止日」
    static func taskStatus(_ t: SubordinateTask) -> String {
        if t.isCompleted { return "已完成" }
        if let d = t.dueDate { return "截止 \(md(d))" }
        return "沒有截止日"
    }

    /// 會議那一行：「12/30 (二) 14:00」；週期會議寫下一場（挑選頁寫離這一筆最近的那一場）＋「・週期」
    static func meetingStatus(_ m: SubordinateMeeting, near ref: Date = Date(), preferFuture: Bool = true) -> String {
        guard m.rule != nil else { return mdhm(m.date) }
        return mdhm(occurrence(m, near: ref, preferFuture: preferFuture)) + "・週期"
    }

    /// 一件連著的事的兩行字（標題、「○○・部屬任務・截止 12/30」）
    static func lines(_ target: CalendarLinkTarget) -> (title: String, detail: String) {
        switch target {
        case .task(let sub, let t):
            return (taskTitle(t), "\(name(sub))・部屬任務・\(taskStatus(t))")
        case .meeting(let sub, let m):
            return (meetingTitle(m), "\(name(sub))・部屬會議・\(meetingStatus(m))")
        case .missing(let k):
            return ("這件\(k.label)已經刪除", "在我的行事曆按〔編輯〕可以換一件或拿掉連結")
        }
    }

    /// 我的行事曆那一列副標上的一小段（「連結 ○○ 的任務」）。沒連＝nil
    static func caption(_ target: CalendarLinkTarget?) -> String? {
        guard let target else { return nil }
        switch target {
        case .task(let sub, _): return "連結 \(name(sub)) 的任務"
        case .meeting(let sub, _): return "連結 \(name(sub)) 的會議"
        case .missing(let k): return "連結的\(k.shortLabel)已刪除"
        }
    }
}

/// 打開挑選頁要做什麼
enum CalendarLinkPickerMode: String, Identifiable {
    case existing
    case create
    var id: String { rawValue }
}

// MARK: - 編輯頁那一段

struct CalendarLinkRows: View {
    @EnvironmentObject var lifeStore: LifeStore
    @Binding var draft: CalendarLinkDraft
    let onPick: (CalendarLinkPickerMode) -> Void

    var body: some View {
        switch draft {
        case .none:
            Button { onPick(.existing) } label: {
                Label("連結既有的部屬任務或會議", systemImage: "link")
            }
            Button { onPick(.create) } label: {
                Label("幫部屬新增一筆任務或會議", systemImage: "plus.circle")
            }
        case .existing(let kind, let subId, let itemId):
            let target = Self.resolved(kind: kind, subId: subId, itemId: itemId, store: lifeStore)
            linkedRow(target)
            Button { onPick(.existing) } label: {
                Label("換一件", systemImage: "arrow.triangle.2.circlepath")
            }
            Button(role: .destructive) { draft = .none } label: {
                Text("拿掉連結")
            }
        case .create(let kind, let subId):
            createRow(kind: kind, subId: subId)
            // 已經寫了「部屬」：膠囊只寫任務、會議（特大字級時「部屬任務」會被截掉）
            Picker("新增成", selection: Binding(
                get: { kind },
                set: { draft = .create(kind: $0, subordinateId: subId) }
            )) {
                ForEach(CalendarLinkKind.allCases) { k in Text(k.shortLabel).tag(k) }
            }
            .pickerStyle(.segmented)
            Button { onPick(.create) } label: {
                Label("換人", systemImage: "person.crop.circle.badge.questionmark")
            }
            Button(role: .destructive) { draft = .none } label: {
                Text("不新增了")
            }
        }
    }

    /// 段落底下的說明（編輯頁的 footer 用）。allDay／repeats：這一筆是全日、有重複（新增的那一件用哪個時間要講清楚）
    static func footer(_ draft: CalendarLinkDraft, store: LifeStore, allDay: Bool, repeats: Bool) -> String {
        switch draft {
        case .none:
            return "連起來之後，在事件卡片點一下就能打開那件部屬任務或會議。" + bonusNote
        case .existing(let kind, let subId, let itemId):
            switch resolved(kind: kind, subId: subId, itemId: itemId, store: store) {
            case .missing:
                return "連著的那一件已經刪除，可以換一件或拿掉連結。"
            case .task(_, let t) where t.isDereliction:
                return "只是連起來，部屬那一件不會被改。缺失任務連了不加分。"
            default:
                return "只是連起來，部屬那一件不會被改。" + bonusNote
            }
        case .create(let kind, _):
            let when: String
            if kind == .task {
                when = allDay ? "截止排在那天 23:59" : "截止照開始時間"
            } else {
                when = allDay ? "排在那天 09:00、1 小時" : "時間、長度照這一筆"
            }
            let next = repeats ? "；重複的行程照今天起的下一次" : ""
            return (kind == .task
                ? "按〔新增〕或〔儲存〕時建好：主題照標題、內容照備註、\(when)\(next)。"
                : "按〔新增〕或〔儲存〕時建好：主題、備註照這一筆，\(when)\(next)；不設週期、不另外提醒（提醒照這一筆的設定），部屬事項裡也看得到這一場。")
                + bonusNote
        }
    }

    /// [v25.708] 連結的加分（評分權重調成 0 就不提）
    private static var bonusNote: String {
        let w = ScoreWeights.actCalendarLink
        return w > 0 ? "負責的部屬主動性 +\(w)（同一件只算一次；進階設定的評分權重可以調）。" : ""
    }

    static func resolved(kind: CalendarLinkKind, subId: UUID, itemId: UUID, store: LifeStore) -> CalendarLinkTarget {
        let link = CalendarEventLink(id: itemId, kindRaw: kind.rawValue, subordinateId: subId, itemId: itemId)
        return store.calendarLinkTarget(link) ?? .missing(kind: kind)
    }

    private func linkedRow(_ target: CalendarLinkTarget) -> some View {
        var l = CalendarLinkFormat.lines(target)
        let missing: Bool = { if case .missing = target { return true } else { return false } }()
        // 已經在編輯頁了：不叫人「去編輯頁」
        if missing { l.detail = "按下面〔換一件〕或〔拿掉連結〕" }
        return HStack(spacing: 10) {
            Image(systemName: missing ? "exclamationmark.circle" : target.kind.icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(missing ? Color.secondary : Color.indigo)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(l.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(missing ? .secondary : .primary)
                    .lineLimit(2)
                Text(l.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func createRow(kind: CalendarLinkKind, subId: UUID) -> some View {
        let who = lifeStore.subordinates.first(where: { $0.id == subId }).map(CalendarLinkFormat.name) ?? "這位部屬"
        return HStack(spacing: 10) {
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.green)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text("存檔時幫 \(who) 新增一筆\(kind.label)")
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 挑選頁

struct CalendarLinkPickerSheet: View {
    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss

    let eventDate: Date
    let current: CalendarLinkDraft
    let onDone: (CalendarLinkDraft) -> Void

    @State private var mode: CalendarLinkPickerMode
    @State private var kind: CalendarLinkKind
    @State private var query = ""

    /// 一次最多列幾筆（再多用搜尋找）
    private static let listLimit = 80

    init(mode: CalendarLinkPickerMode, eventKind: PersonalEventKind, eventDate: Date,
         current: CalendarLinkDraft, onDone: @escaping (CalendarLinkDraft) -> Void) {
        self.eventDate = eventDate
        self.current = current
        self.onDone = onDone
        _mode = State(initialValue: mode)
        // 預設：已經選過的那一種；沒有就照事件類型（會議→部屬會議、事務→部屬任務）
        let k: CalendarLinkKind
        switch current {
        case .existing(let ck, _, _), .create(let ck, _): k = ck
        case .none: k = eventKind == .meeting ? .meeting : .task
        }
        _kind = State(initialValue: k)
    }

    private struct Row: Identifiable {
        let id: UUID
        let subId: UUID
        let title: String
        let detail: String
        let done: Bool
        /// 排序用：離這一筆事件的日子多遠（秒）
        let distance: TimeInterval
        let searchText: String
    }

    private var words: [String] { SideRoleSearch.tokens(query) }

    private func passes(_ text: String) -> Bool {
        words.allSatisfy { text.range(of: $0, options: SideRoleSearch.options) != nil }
    }

    private var rows: [Row] {
        var out: [Row] = []
        for sub in lifeStore.activeSubordinates {
            let who = CalendarLinkFormat.name(sub)
            switch kind {
            case .task:
                for t in sub.tasks {
                    let ref = t.dueDate ?? t.date
                    out.append(Row(id: t.id, subId: sub.id, title: CalendarLinkFormat.taskTitle(t),
                                   detail: "\(who)・\(CalendarLinkFormat.taskStatus(t))", done: t.isCompleted,
                                   distance: abs(ref.timeIntervalSince(eventDate)),
                                   searchText: [who, t.topic, t.content, t.note].joined(separator: " ")))
                }
            case .meeting:
                for m in sub.meetings {
                    // 週期會議照離這一筆最近的那一場排、也寫那一場（不是第一場）
                    let near = CalendarLinkFormat.occurrence(m, near: eventDate, preferFuture: false)
                    out.append(Row(id: m.id, subId: sub.id, title: CalendarLinkFormat.meetingTitle(m),
                                   detail: "\(who)・\(CalendarLinkFormat.meetingStatus(m, near: eventDate, preferFuture: false))",
                                   done: false,
                                   distance: abs(near.timeIntervalSince(eventDate)),
                                   searchText: [who, m.topic, m.note].joined(separator: " ")))
                }
            }
        }
        // 沒做完的在前；再來離這一筆的日子近的在前（同一天的會排最上面）
        return out.filter { passes($0.searchText) }.sorted { a, b in
            if a.done != b.done { return !a.done }
            if a.distance != b.distance { return a.distance < b.distance }
            return a.title < b.title
        }
    }

    /// 課別顯示名：優先用連動的部門資料，沒有才用自己填的文字；兩邊都空＝未分課別（同 AddSubItemSheet.deptTitle）
    private func deptTitle(_ sub: Subordinate) -> String {
        if let did = sub.departmentId, let d = lifeStore.departments.first(where: { $0.id == did }) {
            let n = d.name.isEmpty ? d.code : d.name
            if !n.isEmpty { return n }
        }
        let raw = sub.department.trimmingCharacters(in: .whitespaces)
        return raw.isEmpty ? "未分課別" : raw
    }

    /// 照課別分組（未分課別排最後），組內照姓名；用 localizedStandardCompare，中文姓名才不會像亂排
    private var peopleGroups: [(title: String, people: [Subordinate])] {
        var buckets: [String: [Subordinate]] = [:]
        for sub in lifeStore.activeSubordinates
        where passes([sub.name, sub.jobTitle, sub.department, sub.plantArea, deptTitle(sub)].joined(separator: " ")) {
            buckets[deptTitle(sub), default: []].append(sub)
        }
        return buckets
            .map { (title: $0.key,
                    people: $0.value.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) }
            .sorted { a, b in
                if (a.title == "未分課別") != (b.title == "未分課別") { return b.title == "未分課別" }
                return a.title.localizedStandardCompare(b.title) == .orderedAscending
            }
    }

    private var currentItemId: UUID? {
        if case .existing(_, _, let i) = current { return i }
        return nil
    }

    private var currentSubId: UUID? {
        if case .create(_, let s) = current { return s }
        return nil
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("類型", selection: $kind) {
                        ForEach(CalendarLinkKind.allCases) { k in Text(k.shortLabel).tag(k) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }
                if mode == .existing {
                    existingList
                } else {
                    peopleList
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: mode == .existing ? "搜尋主題、內容或部屬" : "搜尋姓名、職稱或部門")
            .navigationTitle(mode == .existing ? "連結部屬\(kind.shortLabel)" : "幫誰新增\(kind.shortLabel)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
            }
        }
    }

    // MARK: 既有的任務／會議

    @ViewBuilder
    private var existingList: some View {
        let all = rows
        if all.isEmpty {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(query.isEmpty ? "目前手下還沒有\(kind.label)" : "找不到符合的\(kind.label)")
                        .font(.subheadline.weight(.semibold))
                    Text("可以改成幫部屬新增一筆，存這一筆的時候一起建好。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
                Button {
                    withAnimation { mode = .create; query = "" }
                } label: {
                    Label("改成幫部屬新增一筆\(kind.shortLabel)", systemImage: "plus.circle")
                }
            }
        } else {
            Section {
                ForEach(all.prefix(Self.listLimit)) { r in
                    Button {
                        onDone(.existing(kind: kind, subordinateId: r.subId, itemId: r.id))
                        dismiss()
                    } label: {
                        itemRow(r)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text(query.isEmpty
                     ? (kind == .task ? "沒做完的在前，再照離這一筆的日子排" : "離這一筆的日子近的在前")
                     : "搜尋結果")
            } footer: {
                if all.count > Self.listLimit {
                    Text("還有 \(all.count - Self.listLimit) 筆沒列出來，用上面的搜尋找。")
                } else {
                    Text("只列目前手下部屬的\(kind.label)。")
                }
            }
            // 列不完的時候也要找得到：都不是就改成新增一筆
            Section {
                Button {
                    withAnimation { mode = .create; query = "" }
                } label: {
                    Label("都不是？改成幫部屬新增一筆\(kind.shortLabel)", systemImage: "plus.circle")
                }
            }
        }
    }

    private func itemRow(_ r: Row) -> some View {
        HStack(spacing: 10) {
            Image(systemName: r.done ? "checkmark.circle.fill" : kind.icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(r.done ? Color.secondary : Color.indigo)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.title)
                    .font(.subheadline)
                    .foregroundStyle(r.done ? .secondary : .primary)
                    .lineLimit(2)
                Text(r.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            if r.id == currentItemId {
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel("目前連著這一件")
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // MARK: 幫誰新增

    @ViewBuilder
    private var peopleList: some View {
        let groups = peopleGroups
        if groups.isEmpty {
            Section {
                Text(query.isEmpty ? "目前手下還沒有部屬" : "找不到符合的部屬")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } footer: {
                Text("存檔時會幫挑的那一位新增一筆\(kind.label)。已轉出的同仁不列。")
            }
        } else {
            ForEach(Array(groups.enumerated()), id: \.element.title) { i, g in
                Section {
                    ForEach(g.people) { s in
                        Button {
                            onDone(.create(kind: kind, subordinateId: s.id))
                            dismiss()
                        } label: {
                            personRow(s)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text(g.title)
                } footer: {
                    if i == groups.count - 1 {
                        Text("存檔時會幫挑的那一位新增一筆\(kind.label)。已轉出的同仁不列。")
                    }
                }
            }
        }
        Section {
            Button {
                withAnimation { mode = .existing; query = "" }
            } label: {
                Label("改成連結既有的\(kind.label)", systemImage: "link")
            }
        }
    }

    private func personRow(_ s: Subordinate) -> some View {
        let sub = [s.jobTitle, s.plantArea]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "・")
        return HStack(spacing: 10) {
            Image(systemName: "person.crop.circle")
                .font(.system(size: 18))
                .foregroundStyle(Color.indigo)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(CalendarLinkFormat.name(s))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if !sub.isEmpty {
                    Text(sub)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            if s.id == currentSubId {
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel("目前選的是這一位")
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 事件卡片上那一塊

/// 打開連著的那一件（部屬任務、會議卡片）
private struct CalendarLinkOpen: Identifiable {
    let ref: SubordinateItemRef
    var id: String { ref.id }
}

struct CalendarLinkedItemBlock: View {
    @EnvironmentObject var lifeStore: LifeStore
    let eventId: UUID
    @State private var open: CalendarLinkOpen?

    var body: some View {
        if let target = lifeStore.calendarLinkTarget(for: eventId) {
            let l = CalendarLinkFormat.lines(target)
            let ref: SubordinateItemRef? = {
                switch target {
                case .task(let sub, let t): return .task(subId: sub.id, task: t)
                case .meeting(let sub, let m): return .meeting(subId: sub.id, meeting: m)
                case .missing: return nil
                }
            }()
            VStack(alignment: .leading, spacing: 8) {
                // 標頭照卡片上「詳細資訊」「備註」那一種（色條＋圖示＋粗體字）
                CalendarLinkSectionHeader(title: "連結的\(target.kind.label)", icon: "link", tint: .indigo)
                Button {
                    if let ref { open = CalendarLinkOpen(ref: ref) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: ref == nil ? "exclamationmark.circle" : target.kind.icon)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(ref == nil ? Color.secondary : Color.indigo)
                            .frame(width: 26)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ref == nil ? .secondary : .primary)
                                .multilineTextAlignment(.leading)
                                .lineLimit(3)
                            Text(l.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                                .lineLimit(3)
                        }
                        Spacer(minLength: 0)
                        if ref != nil {
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(ref == nil)
                .accessibilityHint(ref == nil ? "" : "打開這件的卡片")
            }
            .sheet(item: $open) { o in
                SubordinateItemCard(ref: o.ref)
                    .appStores()
            }
        }
    }
}

// MARK: - 部屬任務、會議卡片上那一塊

struct CalendarBacklinkBlock: View {
    @EnvironmentObject var lifeStore: LifeStore
    let itemId: UUID

    var body: some View {
        let events = lifeStore.calendarEvents(linkedTo: itemId)
        if !events.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                CalendarLinkSectionHeader(title: "我的行事曆連著這一件", icon: "calendar", tint: .green)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(events.enumerated()), id: \.element.id) { i, e in
                        if i > 0 { Divider().padding(.leading, 44) }
                        HStack(spacing: 10) {
                            Image(systemName: e.kind.icon)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(e.kind == .meeting ? Color.indigo : Color.cyan)
                                .frame(width: 24)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.title.isEmpty ? e.kind.rawValue : e.title)
                                    .font(.subheadline)
                                    .lineLimit(2)
                                Text(eventDetail(e))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .accessibilityElement(children: .combine)
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
                Text("在我的行事曆點那一筆、按〔編輯〕可以修改或拿掉連結。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func eventDetail(_ e: PersonalEvent) -> String {
        let when = e.durationMinutes > 0 ? CalendarLinkFormat.mdhm(e.date) : CalendarLinkFormat.md(e.date) + "・全日"
        return "\(e.kind.rawValue)・\(when)" + (e.recurrence != .none ? "・\(e.recurrence.rawValue)" : "")
    }
}

/// 卡片上一塊的標頭：4pt 漸層色條＋圖示＋粗體字（同我的行事曆事件卡片的 cardSectionHeader）
struct CalendarLinkSectionHeader: View {
    let title: String
    let icon: String
    let tint: Color

    var body: some View {
        HStack(spacing: 8) {
            Capsule()
                .fill(LinearGradient(colors: [tint, tint.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                .frame(width: 4, height: 16)
                .accessibilityHidden(true)
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(.bold))
            Spacer(minLength: 0)
        }
        .accessibilityAddTraits(.isHeader)
    }
}
