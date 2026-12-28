import SwiftUI

// MARK: - [v25.705] 員工 One on One 的畫面（資料在 Models/OneOnOne.swift）
//
// • OneOnOneView：我的行事曆右上〔部屬〕→〔員工 One on One〕。選年度，目前手下每位一列（照部門分、照名單原本的順序，
//   記了也不換位置），寫談過幾次、最近哪天；按〔＋〕直接記一次，點名字看這位同仁每一年的紀錄。
// • OneOnOnePersonView：一位同仁每一年的談話內容和結果（新的年度在前）。部屬卡片右上「…」〔One on One 紀錄〕也開這一頁。
// • OneOnOneEditor：談話日期、算在哪一年、談話內容、結果；新增時上面附上一次的結果，方便接著追。
// • 看紀錄不用訂閱；新增、修改要訂閱（同部屬卡片的優缺點、功過紀錄）。
// • 隱私：這裡的字只在 App 內頁；通知、小工具、手錶、鎖定畫面、靈動島、App Group 一個字都沒加。
//
// 要退回這一件：刪這個檔案（pbx 也要拿掉）與 Models/OneOnOne.swift 開頭寫的那幾處。

/// 打開編輯頁要帶的東西（新增：editing 是 nil）
struct OneOnOneEditRequest: Identifiable {
    let id = UUID()
    let subordinateId: UUID
    /// 新增時預設算在哪一年
    let year: Int
    let editing: OneOnOneRecord?
}

/// 日期字（只在這幾頁用）
enum OneOnOneFormat {
    private static let ymdFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW"); f.dateFormat = "yyyy/M/d"; return f
    }()
    private static let mdFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW"); f.dateFormat = "M/d"; return f
    }()

    static func ymd(_ d: Date) -> String { ymdFmt.string(from: d) }
    static func md(_ d: Date) -> String { mdFmt.string(from: d) }
    static var thisYear: Int { Calendar.current.component(.year, from: Date()) }

    /// 同仁的名字（空的寫「未命名」）
    static func name(_ s: Subordinate?) -> String {
        guard let s, !s.name.isEmpty else { return "未命名" }
        return s.name
    }

    /// 同仁的部門名（照部屬卡片 deptName：有連到部門用部門名、沒名字用代號；沒連就用手填的）
    static func department(_ s: Subordinate, in store: LifeStore) -> String {
        if let id = s.departmentId, let d = store.departments.first(where: { $0.id == id }) {
            return d.name.isEmpty ? d.code : d.name
        }
        return s.department
    }
}

// MARK: - 員工 One on One（全部的人）

struct OneOnOneView: View {
    @EnvironmentObject var lifeStore: LifeStore
    @EnvironmentObject var subscription: SubscriptionManager
    @Environment(\.dismiss) private var dismiss

    @State private var year: Int = OneOnOneFormat.thisYear
    @State private var showFilter: Filter = .all
    @State private var editRequest: OneOnOneEditRequest?
    @State private var showPremiumAlert = false
    /// 打勾圖示、〔＋〕的框跟著字級放大（固定的框在特大字級會蓋到名字、箭頭）
    @ScaledMetric(relativeTo: .title3) private var markWidth: CGFloat = 28
    @ScaledMetric(relativeTo: .title2) private var plusSize: CGFloat = 36

    enum Filter: Hashable { case all, pending, done }

    /// 一位同仁在這一年的狀態
    private struct Row: Identifiable {
        let person: Subordinate
        let count: Int
        let latest: OneOnOneRecord?
        var id: UUID { person.id }
        var done: Bool { count > 0 }
    }

    private struct DeptGroup: Identifiable {
        let name: String
        let rows: [Row]
        var id: String { name }
    }

    /// 可以選的年度：今年、去年＋有紀錄的年度（新的在前）
    private var yearOptions: [Int] {
        let now = OneOnOneFormat.thisYear
        var set = Set(lifeStore.oneOnOneYears)
        set.formUnion([now, now - 1, year])
        return set.sorted(by: >)
    }

    /// 目前手下（在職）的每一位、這一年談了幾次（照名單原本的順序）
    private func rows(year: Int) -> [Row] {
        let records = lifeStore.oneOnOneRecords(year: year)
        var byPerson: [UUID: [OneOnOneRecord]] = [:]
        for r in records { byPerson[r.subordinateId, default: []].append(r) }
        return lifeStore.activeSubordinates.map { s in
            let list = byPerson[s.id] ?? []
            return Row(person: s, count: list.count, latest: list.first)
        }
    }

    /// 已轉出、但這一年有談話紀錄的同仁（放最下面，只能看）
    private func archivedRows(year: Int) -> [Row] {
        let records = lifeStore.oneOnOneRecords(year: year)
        let activeIds = Set(lifeStore.activeSubordinates.map { $0.id })
        var byPerson: [UUID: [OneOnOneRecord]] = [:]
        for r in records where !activeIds.contains(r.subordinateId) { byPerson[r.subordinateId, default: []].append(r) }
        return lifeStore.subordinates.compactMap { s in
            guard let list = byPerson[s.id], !list.isEmpty else { return nil }
            return Row(person: s, count: list.count, latest: list.first)
        }
    }

    /// 照部門分（部門照部門頁的順序，沒分部門的放最後）
    private func grouped(_ rows: [Row]) -> [DeptGroup] {
        var order: [String: Int] = [:]
        for (i, d) in lifeStore.departments.enumerated() {
            let n = d.name.isEmpty ? d.code : d.name
            if order[n] == nil { order[n] = i }
        }
        var buckets: [String: [Row]] = [:]
        var names: [String] = []
        for r in rows {
            let raw = OneOnOneFormat.department(r.person, in: lifeStore).trimmingCharacters(in: .whitespaces)
            let key = raw.isEmpty ? "未分部門" : raw
            if buckets[key] == nil { names.append(key) }
            buckets[key, default: []].append(r)
        }
        let sorted = names.sorted { a, b in
            if a == "未分部門" { return false }
            if b == "未分部門" { return true }
            let ia = order[a] ?? Int.max, ib = order[b] ?? Int.max
            return ia != ib ? ia < ib : a.localizedStandardCompare(b) == .orderedAscending
        }
        return sorted.map { DeptGroup(name: $0, rows: buckets[$0] ?? []) }
    }

    var body: some View {
        let all = rows(year: year)
        let doneCount = all.filter { $0.done }.count
        let shown: [Row] = {
            switch showFilter {
            case .all: return all
            case .pending: return all.filter { !$0.done }
            case .done: return all.filter { $0.done }
            }
        }()
        let archived = showFilter == .pending ? [] : archivedRows(year: year)
        NavigationStack {
            List {
                summarySection(total: all.count, done: doneCount)
                if all.isEmpty {
                    Section {
                        Text("還沒有部屬。到部屬頁新增之後，這裡會列出每一位。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else if shown.isEmpty {
                    Section {
                        Text(showFilter == .pending ? "\(String(year)) 年每一位都談過了。" : "\(String(year)) 年還沒有記任何一位。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(grouped(shown)) { g in
                        Section {
                            ForEach(g.rows) { r in personLink(r, canAdd: true) }
                        } header: {
                            Text(g.name).lineLimit(1)
                        }
                    }
                }
                if !archived.isEmpty {
                    Section {
                        ForEach(archived) { r in personLink(r, canAdd: false) }
                    } header: {
                        Text("已轉出的同仁")
                    } footer: {
                        Text("已經不在手下，留著這一年的紀錄可以看。")
                    }
                }
            }
            .listStyle(.insetGrouped)
            // 照 id 推頁：在〔待談〕記了第一次、在〔已談〕刪掉這一年最後一次，那一列從清單消失，打開的那一頁也不會被收回去
            .navigationDestination(for: UUID.self) { id in
                OneOnOnePersonView(subordinateId: id, focusYear: year)
            }
            .navigationTitle("員工 One on One")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("關閉") { dismiss() } }
            }
            .sheet(item: $editRequest) { req in
                OneOnOneEditor(request: req)
                    .appStores()
            }
            .premiumLockAlert(isPresented: $showPremiumAlert)
        }
    }

    // MARK: 上面那一塊：年度、談了幾位

    private func summarySection(total: Int, done: Int) -> some View {
        Section {
            HStack(spacing: 14) {
                OneOnOneProgressRing(done: done, total: total)
                VStack(alignment: .leading, spacing: 4) {
                    Text(total == 0 ? "\(String(year)) 年" : "\(String(year)) 年已談 \(done) 位")
                        .font(.headline)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(summaryDetail(total: total, done: done))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            Picker("年度", selection: $year) {
                ForEach(yearOptions, id: \.self) { y in
                    Text("\(String(y)) 年").tag(y)
                }
            }
            .pickerStyle(.menu)
            if total > 0 {
                Picker("顯示", selection: $showFilter) {
                    Text("全部 \(total)").tag(Filter.all)
                    Text("待談 \(total - done)").tag(Filter.pending)
                    Text("已談 \(done)").tag(Filter.done)
                }
                .pickerStyle(.segmented)
            }
        } footer: {
            Text("點名字看這位同仁每一年的談話內容和結果；按〔＋〕記一次。")
        }
    }

    private func summaryDetail(total: Int, done: Int) -> String {
        if total == 0 { return "目前手下還沒有部屬。" }
        if done >= total { return "目前手下 \(total) 位都談過了。" }
        return "目前手下 \(total) 位，待談 \(total - done) 位。"
    }

    // MARK: 一位一列

    private func personLink(_ r: Row, canAdd: Bool) -> some View {
        NavigationLink(value: r.person.id) {
            HStack(spacing: 10) {
                // 打勾的圖示一律佔同一個寬度：記了、刪了，名字不會左右跳
                ZStack {
                    Image(systemName: r.done ? "checkmark.circle.fill" : "circle.dashed")
                        .font(.title3)
                        .foregroundStyle(r.done ? Color.green : Color.secondary)
                }
                .frame(width: markWidth)
                VStack(alignment: .leading, spacing: 2) {
                    MarqueeText(OneOnOneFormat.name(r.person))
                        .font(.subheadline.weight(.semibold))
                    Text(rowDetail(r))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .layoutPriority(1)
                Spacer(minLength: 6)
                if canAdd {
                    Button {
                        startAdd(r.person.id)
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(Color.accentColor)
                            .frame(width: plusSize, height: plusSize)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("跟\(OneOnOneFormat.name(r.person))記一次談話")
                }
            }
        }
    }

    /// 「已談 3/5・職稱」：談了沒放最前面，職稱很長、字很大被截掉的是職稱
    private func rowDetail(_ r: Row) -> String {
        var parts: [String] = []
        if let last = r.latest {
            parts.append(r.count > 1 ? "談過 \(r.count) 次・最近 \(OneOnOneFormat.md(last.date))" : "已談 \(OneOnOneFormat.md(last.date))")
        } else {
            parts.append("待談")
        }
        let title = r.person.jobTitle.trimmingCharacters(in: .whitespaces)
        if !title.isEmpty { parts.append(title) }
        return parts.joined(separator: "・")
    }

    private func startAdd(_ personId: UUID) {
        guard subscription.isPremium else { showPremiumAlert = true; return }
        editRequest = OneOnOneEditRequest(subordinateId: personId, year: year, editing: nil)
    }
}

/// 談了幾位的小圓圈（不動畫）
private struct OneOnOneProgressRing: View {
    let done: Int
    let total: Int
    /// 圈圈跟著字級放大（「12/12」在特大字級才放得下）
    @ScaledMetric(relativeTo: .caption) private var size: CGFloat = 54

    var body: some View {
        let fraction: Double = total > 0 ? min(1, Double(done) / Double(total)) : 0
        ZStack {
            Circle()
                .stroke(Color(.systemGray5), lineWidth: 6)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(Color.green, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(total > 0 ? "\(done)/\(total)" : "—")
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, 6)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - 一位同仁每一年的紀錄

/// 部屬卡片右上「…」〔One on One 紀錄〕：自己一個 NavigationStack＋左上〔關閉〕
struct OneOnOnePersonSheet: View {
    @Environment(\.dismiss) private var dismiss
    let subordinateId: UUID

    var body: some View {
        NavigationStack {
            OneOnOnePersonView(subordinateId: subordinateId, focusYear: nil)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("關閉") { dismiss() } }
                }
        }
    }
}

struct OneOnOnePersonView: View {
    @EnvironmentObject var lifeStore: LifeStore
    @EnvironmentObject var subscription: SubscriptionManager

    let subordinateId: UUID
    /// 從員工 One on One 點進來時那一頁選的年度（〔＋〕預設算在這一年）；nil＝今年
    let focusYear: Int?

    @State private var editRequest: OneOnOneEditRequest?
    @State private var showPremiumAlert = false

    private var person: Subordinate? { lifeStore.subordinates.first(where: { $0.id == subordinateId }) }
    /// 已轉出：只能看、改舊的，不再新增
    private var isArchived: Bool { OrgMoveIndex.isArchived(subordinateId) }
    private var addYear: Int { focusYear ?? OneOnOneFormat.thisYear }

    var body: some View {
        let records = lifeStore.oneOnOneRecords(of: subordinateId)
        let years: [Int] = {
            var seen = Set<Int>(), out: [Int] = []
            for r in records where !seen.contains(r.year) { seen.insert(r.year); out.append(r.year) }
            return out
        }()
        List {
            headerSection(records)
            if !isArchived && !records.contains(where: { $0.year == addYear }) {
                Section {
                    Button {
                        startAdd()
                    } label: {
                        Label("記 \(String(addYear)) 年的 One on One", systemImage: "plus.circle.fill")
                    }
                }
            }
            ForEach(years, id: \.self) { y in
                let list = records.filter { $0.year == y }
                Section {
                    ForEach(list) { r in recordRow(r) }
                } header: {
                    HStack {
                        Text("\(String(y)) 年")
                        Spacer()
                        Text("\(list.count) 次")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("One on One 紀錄")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if !isArchived {
                    Button {
                        startAdd()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("記一次談話")
                }
            }
        }
        .sheet(item: $editRequest) { req in
            OneOnOneEditor(request: req)
                .appStores()
        }
        .premiumLockAlert(isPresented: $showPremiumAlert)
    }

    private func headerSection(_ records: [OneOnOneRecord]) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                MarqueeText(OneOnOneFormat.name(person))
                    .font(.headline)
                if let p = person {
                    let line = [p.jobTitle, OneOnOneFormat.department(p, in: lifeStore)]
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                        .joined(separator: "・")
                    if !line.isEmpty {
                        Text(line)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Text(statLine(records))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 2)
            .accessibilityElement(children: .combine)
        }
    }

    private func statLine(_ records: [OneOnOneRecord]) -> String {
        var s: String
        if let latest = records.max(by: { $0.date < $1.date }) {
            s = "共談過 \(records.count) 次・最近 \(OneOnOneFormat.ymd(latest.date))"
        } else {
            s = "還沒有 One on One 紀錄"
        }
        if isArchived { s += "（已轉出）" }
        return s
    }

    private func recordRow(_ r: OneOnOneRecord) -> some View {
        Button {
            guard subscription.isPremium else { showPremiumAlert = true; return }
            editRequest = OneOnOneEditRequest(subordinateId: subordinateId, year: r.year, editing: r)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                    Text(OneOnOneFormat.ymd(r.date))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                    if Calendar.current.component(.year, from: r.date) != r.year {
                        Text("算在 \(String(r.year)) 年")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                block("談話內容", r.content)
                block("結果", r.result)
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("點兩下修改")
    }

    @ViewBuilder
    private func block(_ title: String, _ text: String) -> some View {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(t)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func startAdd() {
        guard subscription.isPremium else { showPremiumAlert = true; return }
        editRequest = OneOnOneEditRequest(subordinateId: subordinateId, year: addYear, editing: nil)
    }
}

// MARK: - 記一次、改一次

struct OneOnOneEditor: View {
    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss

    let request: OneOnOneEditRequest

    @State private var date: Date
    @State private var year: Int
    @State private var content: String
    @State private var result: String
    /// 打開時的樣子（有沒有改過、要不要問放棄）。放 @State：畫面重建時不會重算（過了半夜「今天」變了也不會變成改過）
    @State private var original: [String]
    /// 按過〔新增〕〔儲存〕〔放棄修改〕〔刪除〕：關掉時不用再幫忙存
    @State private var finished = false
    @State private var confirmDiscard = false
    @State private var confirmDelete = false
    /// 新增那一筆的 id（按兩下〔新增〕也只會是同一筆）
    @State private var newId = UUID()

    /// 一打開就是存著的樣子（在 init 填好：不用 onAppear 再填，日期的 onChange 不會被「載入」叫到）
    init(request: OneOnOneEditRequest) {
        self.request = request
        let e = request.editing
        let d: Date = e?.date ?? Date()
        let y: Int = e?.year ?? request.year
        let c: String = e?.content ?? ""
        let r: String = e?.result ?? ""
        _date = State(initialValue: d)
        _year = State(initialValue: y)
        _content = State(initialValue: c)
        _result = State(initialValue: r)
        _original = State(initialValue: [OneOnOneFormat.ymd(d), String(y), c, r])
    }

    private var isNew: Bool { request.editing == nil }
    private var person: Subordinate? { lifeStore.subordinates.first(where: { $0.id == request.subordinateId }) }
    private var isBlank: Bool { OneOnOneRecord.isBlank(content: content, result: result) }

    private var snapshot: [String] {
        [OneOnOneFormat.ymd(date), String(year), content, result]
    }
    private var hasChanges: Bool { snapshot != original }

    /// 算在哪一年可以選：今年往前 5 年、明年，再加上現在選的、日期那一年
    private var yearChoices: [Int] {
        let now = OneOnOneFormat.thisYear
        var set = Set((now - 5)...(now + 1))
        set.insert(year)
        set.insert(Calendar.current.component(.year, from: date))
        return set.sorted(by: >)
    }

    /// 上一次的談話：照現在選的年度、日期，排在這一次前面最近的那一次（補記去年的，不會拿今年的當上一次）
    private var previous: OneOnOneRecord? {
        let all = lifeStore.oneOnOneRecords(of: request.subordinateId).filter { $0.id != request.editing?.id }
        return all.first { ($0.year, $0.date) < (year, date) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("同仁") {
                        Text(OneOnOneFormat.name(person))
                            .lineLimit(1)
                    }
                    DatePicker("談話日期", selection: $date, displayedComponents: .date)
                    Picker("算在哪一年", selection: $year) {
                        ForEach(yearChoices, id: \.self) { y in
                            Text("\(String(y)) 年").tag(y)
                        }
                    }
                } footer: {
                    Text("年底的面談隔年初才談完，可以算在前一年。")
                }
                if let prev = previous {
                    previousSection(prev)
                }
                Section {
                    TextEditor(text: $content)
                        .frame(minHeight: 150)
                        .accessibilityLabel("談話內容")
                } header: {
                    fieldHeader("談話內容", isEmpty: content.isEmpty) { content = OneOnOneOutline.content }
                }
                Section {
                    TextEditor(text: $result)
                        .frame(minHeight: 110)
                        .accessibilityLabel("結果")
                } header: {
                    fieldHeader("結果", isEmpty: result.isEmpty) { result = OneOnOneOutline.result }
                } footer: {
                    Text("跟部屬的紀錄一樣同步到 iCloud；不會出現在通知、小工具、手錶和鎖定畫面。")
                }
                if !isNew {
                    Section {
                        Button(role: .destructive) {
                            confirmDelete = true
                        } label: {
                            Label("刪除這次談話", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "記一次 One on One" : "修改 One on One")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { cancel() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(isNew ? "新增" : "儲存") { save() }
                        .bold()
                        .disabled(isBlank)
                }
            }
            .interactiveDismissDisabled(hasChanges)
            .confirmationDialog("要放棄這次的修改嗎？", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("放棄修改", role: .destructive) { finished = true; dismiss() }
                Button("繼續編輯", role: .cancel) {}
            }
            .alert("要刪除這次談話嗎？", isPresented: $confirmDelete) {
                Button("取消", role: .cancel) {}
                Button("刪除", role: .destructive) { delete() }
            } message: {
                Text("談話內容和結果會一起刪掉，別的裝置同步之後也會刪掉。")
            }
            // 點部屬會議提醒、靈動島時，我的行事曆會先把部屬那幾張收起來（MyCalendarView.openPendingTimelineStop）；
            // 往下滑擋得住、程式收擋不住：打到一半的字先幫忙存起來，不要整段不見
            .onDisappear {
                if !finished && hasChanges && !isBlank { finished = true; persist() }
            }
            .onChange(of: date) { old, new in
                // 算在哪一年原本跟著日期：日期換年就跟著換；特別選過別年就不動
                let cal = Calendar.current
                if year == cal.component(.year, from: old) { year = cal.component(.year, from: new) }
            }
        }
    }

    private func fieldHeader(_ title: String, isEmpty: Bool, fill: @escaping () -> Void) -> some View {
        HStack {
            Text(title)
            Spacer()
            if isEmpty {
                Button("帶入大綱", action: fill)
                    .font(.caption)
                    .textCase(nil)
            }
        }
    }

    private func previousSection(_ prev: OneOnOneRecord) -> some View {
        let res = prev.result.trimmingCharacters(in: .whitespacesAndNewlines)
        let showsResult = !res.isEmpty
        let text = showsResult ? res : prev.content.trimmingCharacters(in: .whitespacesAndNewlines)
        return Section {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        } header: {
            Text("上一次（\(OneOnOneFormat.ymd(prev.date))）的\(showsResult ? "結果" : "談話內容")")
        }
    }

    private func cancel() {
        if hasChanges { confirmDiscard = true } else { dismiss() }
    }

    private func save() {
        guard !isBlank else { return }
        finished = true
        // 什麼都沒改就按〔儲存〕：不寫（打開之後別台改過的新內容，才不會被這頁打開時的舊內容蓋回去）
        if isNew || hasChanges { persist() }
        dismiss()
    }

    /// 寫進 LifeStore（〔新增〕〔儲存〕、被收掉時幫忙存都走這裡；不關頁面）
    private func persist() {
        let rec = OneOnOneRecord(id: request.editing?.id ?? newId,
                                 subordinateId: request.subordinateId,
                                 year: year,
                                 date: date,
                                 content: content.trimmingCharacters(in: .whitespacesAndNewlines),
                                 result: result.trimmingCharacters(in: .whitespacesAndNewlines),
                                 extra: request.editing?.extra)
        lifeStore.saveOneOnOne(rec)
    }

    private func delete() {
        finished = true
        if let e = request.editing { lifeStore.deleteOneOnOne(e.id) }
        dismiss()
    }
}
