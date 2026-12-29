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
    private static let ymdFmt = fmt("yyyy/M/d")

    static func md(_ d: Date) -> String { mdFmt.string(from: d) }
    static func mdhm(_ d: Date) -> String { mdhmFmt.string(from: d) }
    static func ymd(_ d: Date) -> String { ymdFmt.string(from: d) }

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

    /// 會議那一行：「12/30 (二) 14:00」，週期會議加「・週期」
    static func meetingStatus(_ m: SubordinateMeeting) -> String {
        let repeats = m.rule != nil || m.recurrence != nil
        return mdhm(m.date) + (repeats ? "・週期" : "")
    }

    /// 一件連著的事的兩行字（標題、「○○・部屬任務・截止 12/30」）
    static func lines(_ target: CalendarLinkTarget) -> (title: String, detail: String) {
        switch target {
        case .task(let sub, let t):
            return (taskTitle(t), "\(name(sub))・部屬任務・\(taskStatus(t))")
        case .meeting(let sub, let m):
            return (meetingTitle(m), "\(name(sub))・部屬會議・\(meetingStatus(m))")
        case .missing(let k):
            return ("這件\(k.label)已經刪除", "可以在編輯頁拿掉連結")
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
            let target = resolved(kind: kind, subId: subId, itemId: itemId)
            linkedRow(target)
            Button { onPick(.existing) } label: {
                Label("換一件", systemImage: "arrow.triangle.2.circlepath")
            }
            Button(role: .destructive) { draft = .none } label: {
                Text("拿掉連結")
            }
        case .create(let kind, let subId):
            createRow(kind: kind, subId: subId)
            Picker("新增成", selection: Binding(
                get: { kind },
                set: { draft = .create(kind: $0, subordinateId: subId) }
            )) {
                ForEach(CalendarLinkKind.allCases) { k in Text(k.label).tag(k) }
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

    /// 段落底下的說明（編輯頁的 footer 用）
    static func footer(_ draft: CalendarLinkDraft) -> String {
        switch draft {
        case .none:
            return "連起來之後，在事件卡片點一下就能打開那件部屬任務或會議。"
        case .existing:
            return "只是連起來，部屬那一件不會被改。"
        case .create(let kind, _):
            return kind == .task
                ? "按〔新增〕〔儲存〕時建好：主題照標題、內容照備註、截止照開始時間。"
                : "按〔新增〕〔儲存〕時建好：主題、時間、長度、備註照這一筆；不重複、不另外提醒（提醒照這一筆的設定）。"
        }
    }

    private func resolved(kind: CalendarLinkKind, subId: UUID, itemId: UUID) -> CalendarLinkTarget {
        let link = CalendarEventLink(id: itemId, kindRaw: kind.rawValue, subordinateId: subId, itemId: itemId)
        return lifeStore.calendarLinkTarget(link) ?? .missing(kind: kind)
    }

    private func linkedRow(_ target: CalendarLinkTarget) -> some View {
        let l = CalendarLinkFormat.lines(target)
        let missing: Bool = { if case .missing = target { return true } else { return false } }()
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
            Text("儲存時幫 \(who) 新增一筆\(kind.label)")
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
                    out.append(Row(id: m.id, subId: sub.id, title: CalendarLinkFormat.meetingTitle(m),
                                   detail: "\(who)・\(CalendarLinkFormat.meetingStatus(m))", done: false,
                                   distance: abs(m.date.timeIntervalSince(eventDate)),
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

    private var people: [Subordinate] {
        lifeStore.activeSubordinates
            .filter { passes([$0.name, $0.jobTitle, $0.department].joined(separator: " ")) }
            .sorted { a, b in
                if a.department != b.department { return a.department < b.department }
                return a.name < b.name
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
                        ForEach(CalendarLinkKind.allCases) { k in Text(k.label).tag(k) }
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
                Text(query.isEmpty ? "離這一筆的日子近的在前" : "搜尋結果")
            } footer: {
                if all.count > Self.listLimit {
                    Text("還有 \(all.count - Self.listLimit) 筆沒列出來，用上面的搜尋找。")
                } else {
                    Text("只列目前手下的部屬。都不是？")
                }
            }
            if all.count <= Self.listLimit {
                Section {
                    Button {
                        withAnimation { mode = .create; query = "" }
                    } label: {
                        Label("改成幫部屬新增一筆\(kind.shortLabel)", systemImage: "plus.circle")
                    }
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
        let list = people
        if list.isEmpty {
            Section {
                Text(query.isEmpty ? "目前手下還沒有部屬" : "找不到符合的部屬")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } else {
            Section {
                ForEach(list) { s in
                    Button {
                        onDone(.create(kind: kind, subordinateId: s.id))
                        dismiss()
                    } label: {
                        personRow(s)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("存這一筆時幫這位新增一筆\(kind.label)")
            } footer: {
                Text("已轉出的同仁不列。")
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
        let sub = [s.jobTitle, s.department]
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
                Label("連結的\(target.kind.label)", systemImage: "link")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.secondary)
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
                    .padding(12)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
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
                Label("我的行事曆連著這一件", systemImage: "calendar")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.secondary)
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
                Text("在我的行事曆點那一筆可以修改或拿掉連結。")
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
