import SwiftUI

// [v25.634] PeoplePickerSheet：記帳表單的「同行人員」和社交禮金的「收受人」共用的選人清單
// （judge_companions §C6；build/companions1/brief.md §2 G1 1–4）。
// - 名單由 AddExpenseView 組好傳進來（家人、人際關係、部屬・課別、公司・部門、名片；同行人員前面多「最近一起吃過」）。
// - 搜尋（組名、姓名、小字）；搜尋框打的字名單裡沒有 → 最上面〔＋ 加「名字」〕（SplitPeople.addRow 檢查「、」逗號分號、20 字）。
// - 打的名字只放進 selection（存檔照舊串進 diningMember／socialRecipient），不建人際關係、不寫 store、不寫 UserDefaults。
// - 已還錢的人（lockedNames）不能取消：跳提示。
// - 每一列都是 fileprivate struct（純值＋closure）、清單包 AnyView（25.618 記帳表單閃退的教訓：型別不要疊太深）。
// - [v25.684] 整批選：使用者「目前選人系統都一個一個選，有辦法讓我搜尋組織直接帶入整批人嗎」（想請全課的同仁吃飯）。
//   ① 搜尋框打部門、課別的名字 → 最上面「整批帶入」：組織圖的部門連下面的部門、部屬和組織圖的同事一起，點一下全部選進來（PeopleBatchBuilder）；
//   ② 每一組標題右邊〔全選〕：搜尋時只選看得到的那幾位（例如打公司名，名片只剩那家公司的人，一次選完）。
//   全部都選了再點一次＝全部取消（已還錢的人留著）；名字不合格的跳過；只改 selection，不寫任何東西。
// - [v25.698] 名單不跳：使用者 12/21「選人打勾完上面又跳一個出來，很不好操作」——「已選」那一區原本照現在選的人排，
//   勾一個就多一列、下面整個名單往下推一列，手指下一下點到上一位。改成「已選」只列打開那一刻選的人（pinned），
//   開著的時候勾、取消都只換打勾、不加列也不拿掉列；搜尋完回到名單（整個名單本來就換過一次）才照現在選的重排。
//   要退回這一件：刪 pinned、init 裡那一行、onChange(of: searching)，「已選」那一區改回照 selection.sorted()、picked: true。
// - [v25.699] 照習慣帶入：使用者 12/22 問「是不是依照我選的習慣預設幫我選好」，選了〔最上面一鍵帶入〕（不自動勾：家人以外的人勾了，
//   分帳預設是「要還我」，自動勾好沒注意到會多出不存在的欠款）。同行人員選單最上面最多兩列（PeopleHabitBuilder，打開選單時算一次）：
//   ① 上次記一樣名稱時一起的人；② 最近 90 天最常一起的那一組（同一組 2 次以上、2 人以上）。點一下全部勾、全部都勾了再點一次全部取消（同〔全選〕）。
//   帶入的人排進「已選」（一次整批帶入，看得到帶了誰；取消時列照留、變成沒勾，名單不跳）。只讀帳本、不存任何東西、不出 App。
//   要退回這一件：刪 PeopleHabit、PeopleHabitBuilder、PeopleHabitRow、habits 參數與那一區、bringHabit，以及 AddExpenseView 標 [v25.699] 的那幾行。

/// 哪一個選單（sheet(item:) 的 item）
enum PeoplePickerKind: String, Identifiable {
    case dining, social

    var id: String { rawValue }
}

/// 名單上的一個人：名字（存檔就是存名字）＋一行小字（部門、職稱、公司）
struct PeopleCandidate: Identifiable, Equatable {
    let name: String
    let detail: String

    var id: String { name }

    init(name: String, detail: String) {
        self.name = name
        self.detail = detail
    }
}

/// 名單的一組（組名當 id：同名的組在組名單時已經併成一組）
struct PeopleGroup: Identifiable, Equatable {
    let title: String
    let people: [PeopleCandidate]

    var id: String { title }

    init(title: String, people: [PeopleCandidate]) {
        self.title = title
        self.people = people
    }
}

/// [v25.684] 整批帶入的一個單位：組織圖的部門（連下面的部門），或沒連到部門的部屬手打的課別字
struct PeopleBatch: Identifiable, Equatable {
    /// "dept:<部門 id>"／"text:<課別字>"
    let id: String
    /// 單位名（部門名稱，沒有名稱用代碼；手打的課別字）
    let title: String
    /// 搜尋比對用（名稱、代碼、課別字；去前後空白、沒有空的）
    let keys: [String]
    /// 帶入的名字（去重、照名字排；在職的部屬＋沒離職的組織同事；已轉出、已離職的不算）
    let names: [String]
    /// 「含 檢驗一課、檢驗二課」「部屬的課別」（沒有＝""）
    let note: String
}

/// [v25.684] 整批帶入的名單（純函式；AddExpenseView 打開選人單時算一次放在 @State，不存）
enum PeopleBatchBuilder {
    /// 一個單位至少幾個人才列（一個人直接點那一列就好）
    static let minPeople = 2
    /// 搜尋時最多列幾個單位（打「課」會比對到每一個課：多的寫一行請你打完整一點）
    static let maxShown = 6

    /// 組織圖的部門：自己＋ downstreamIds 往下的部門（繞圈、重複的只走一次）裡的人。已併入的部門不列，
    /// 但人還掛在已併入的舊部門的，算在最後併進的那個部門（OrgReorgIndex.finalTarget）。
    /// 部屬沒連到部門（或連到的部門已經刪掉）時：手打的課別字剛好是某一個部門的名稱、代碼（OrgReorgPlan.autoTexts）就算在那個部門
    /// （同「部屬・課別」那一組把連到的、手打的合在一起）；對不到、或對到兩個以上的，照課別字自己一個單位。
    /// 部屬和連到它的組織同事是同一個人：只算一次、名字照部屬的；組織那邊標了已離職的，部屬也不算（審查）
    static func batches(departments: [Department], subordinates: [Subordinate], orgPeople: [OrgPerson]) -> [PeopleBatch] {
        var byId: [UUID: Department] = [:]
        for d in departments where byId[d.id] == nil { byId[d.id] = d }
        let live = OrgReorgPlan.pickable(departments)
        // 課別字 → 部門（名稱、代碼、「代碼 — 名稱」…；同一個字對到兩個部門的不算）
        var textOwner: [String: UUID] = [:]
        var textShared = Set<String>()
        for d in live {
            for t in OrgReorgPlan.autoTexts(code: d.code, name: d.name) where !t.isEmpty {
                if let o = textOwner[t], o != d.id { textShared.insert(t) } else { textOwner[t] = d.id }
            }
        }
        for t in textShared { textOwner[t] = nil }
        var namesIn: [UUID: [String]] = [:]
        func put(_ dept: UUID, _ raw: String) {
            let n = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !n.isEmpty else { return }
            namesIn[OrgReorgIndex.finalTarget(dept), default: []].append(n)
        }
        func existing(_ id: UUID?) -> UUID? {
            guard let id, byId[id] != nil else { return nil }
            return id
        }
        // 部屬 ↔ 組織同事（linkedSubordinateId）
        var linkedPerson: [UUID: OrgPerson] = [:]
        var leftLinked = Set<UUID>()
        for p in orgPeople {
            guard let sid = p.linkedSubordinateId else { continue }
            if p.isInactive { leftLinked.insert(sid) } else { linkedPerson[sid] = p }
        }
        var counted = Set<UUID>()
        var textBuckets: [String: [String]] = [:]
        for s in subordinates where !OrgMoveIndex.isArchived(s.id) && !leftLinked.contains(s.id) {
            let n = s.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !n.isEmpty else { continue }
            let raw = s.department.trimmingCharacters(in: .whitespaces)
            if let d = existing(s.departmentId) ?? textOwner[raw] ?? existing(linkedPerson[s.id]?.departmentId) {
                put(d, n)
                counted.insert(s.id)
            } else if !raw.isEmpty {
                textBuckets[raw, default: []].append(n)
                counted.insert(s.id)
            }
        }
        for p in orgPeople where !p.isInactive {
            if let sid = p.linkedSubordinateId, counted.contains(sid) { continue }   // 部屬那邊算過了
            if let d = existing(p.departmentId) { put(d, p.name) }
        }

        var out: [PeopleBatch] = []
        var parentOf: [UUID: UUID] = [:]
        for d in live {
            var order: [UUID] = []
            var seen = Set<UUID>()
            var stack: [UUID] = [d.id]
            while let cur = stack.popLast() {
                guard !seen.contains(cur), let dep = byId[cur] else { continue }
                seen.insert(cur)
                if cur != d.id && OrgReorgIndex.isMerged(cur) { continue }   // 併掉的舊部門：人已經算在留下的那個
                order.append(cur)
                stack.append(contentsOf: dep.downstreamIds.reversed())
            }
            for c in d.downstreamIds where parentOf[c] == nil { parentOf[c] = d.id }
            var names: [String] = []
            var used = Set<String>()
            for id in order {
                for n in namesIn[id] ?? [] where !used.contains(n) {
                    used.insert(n)
                    names.append(n)
                }
            }
            let title = OrgReorgPlan.short(code: d.code, name: d.name)
            guard names.count >= minPeople, !title.isEmpty else { continue }
            let subs: [String] = order.dropFirst().compactMap { id in byId[id] }
                .map { x in OrgReorgPlan.short(code: x.code, name: x.name) }.filter { x in !x.isEmpty }
            let keys: [String] = [d.name, d.code].map { x in x.trimmingCharacters(in: .whitespaces) }.filter { x in !x.isEmpty }
            out.append(PeopleBatch(id: "dept:" + d.id.uuidString, title: title, keys: keys, names: sortedNames(names), note: subNote(subs)))
        }
        // 同名的部門（一廠、二廠都有「行政課」）：有代碼的寫「代碼 — 名稱」，沒有的在小字寫屬於哪個單位
        var titleCount: [String: Int] = [:]
        for b in out { titleCount[b.title, default: 0] += 1 }
        out = out.map { (b: PeopleBatch) -> PeopleBatch in
            guard (titleCount[b.title] ?? 0) > 1, b.id.hasPrefix("dept:"), let id = UUID(uuidString: String(b.id.dropFirst(5))), let d = byId[id] else { return b }
            let code = d.code.trimmingCharacters(in: .whitespaces)
            if !code.isEmpty { return PeopleBatch(id: b.id, title: OrgReorgPlan.label(code: d.code, name: d.name), keys: b.keys, names: b.names, note: b.note) }
            guard let pid = parentOf[id], let pd = byId[pid] else { return b }
            let pn = OrgReorgPlan.short(code: pd.code, name: pd.name)
            guard !pn.isEmpty else { return b }
            return PeopleBatch(id: b.id, title: b.title, keys: b.keys, names: b.names, note: b.note.isEmpty ? "屬於 \(pn)" : "屬於 \(pn)・" + b.note)
        }
        for (raw, list) in textBuckets {
            let names = sortedNames(Array(Set(list)))
            guard names.count >= minPeople else { continue }
            out.append(PeopleBatch(id: "text:" + raw, title: raw, keys: [raw], names: names, note: "部屬的課別"))
        }
        return out.sorted { a, b in
            if a.title != b.title { return a.title.localizedStandardCompare(b.title) == .orderedAscending }
            return a.id < b.id
        }
    }

    /// 搜尋字比對名稱、代碼（不分大小寫、包含就算）；完全一樣的排前面。最多 maxShown 個，more＝沒列出來的有幾個
    static func matching(_ all: [PeopleBatch], query: String) -> (list: [PeopleBatch], more: Int) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return ([], 0) }
        let hits = all.filter { b in b.keys.contains { k in k.lowercased().contains(q) } }
        let exact = hits.filter { b in b.keys.contains { k in k.lowercased() == q } }
        let rest = hits.filter { b in !b.keys.contains { k in k.lowercased() == q } }
        let ordered = exact + rest
        return (Array(ordered.prefix(maxShown)), max(0, ordered.count - maxShown))
    }

    private static func sortedNames(_ list: [String]) -> [String] {
        list.sorted { a, b in a.localizedStandardCompare(b) == .orderedAscending }
    }

    /// 「含 檢驗一課、檢驗二課」；超過 3 個「含 一課、二課、三課 等 5 個單位」
    private static func subNote(_ subs: [String]) -> String {
        guard !subs.isEmpty else { return "" }
        if subs.count <= 3 { return "含 " + subs.joined(separator: "、") }
        return "含 " + subs.prefix(3).joined(separator: "、") + " 等 \(subs.count) 個單位"
    }
}

/// [v25.699] 選人單最上面「照習慣帶入」的一列
struct PeopleHabit: Identifiable, Equatable {
    enum Kind: String {
        /// 上次記一樣名稱時一起的人
        case sameTitle
        /// 最近 90 天最常一起的那一組
        case frequent
    }
    let kind: Kind
    /// 一起的人（照那一筆存的順序；可能有本人）
    let names: [String]
    /// 上次記的名稱（sameTitle 才有）
    let title: String
    /// 最近 90 天這一組一起幾次（frequent 才有）
    let count: Int

    var id: String { kind.rawValue }
}

/// [v25.699] 照帳本算「照習慣帶入」（純函式；AddExpenseView 打開同行人員選單時算一次放在 @State，不存）
enum PeopleHabitBuilder {
    /// 最常一起看最近幾天
    static let days = 90
    /// 同一組至少一起幾次才算習慣
    static let minCount = 2
    /// 最常一起的那一組至少幾個人（一個人直接在名單點就好）
    static let minPeople = 2

    /// excluding＝正在編輯的那一筆（不然「上次」就是它自己）
    static func habits(expenses: [Expense], title: String, excluding: UUID?, now: Date, calendar: Calendar) -> [PeopleHabit] {
        var out: [PeopleHabit] = []
        // ① 上次記一樣名稱（比對法同錢包自動記帳：小寫、拿掉所有空白）、有同行人員的最新一筆
        let key: String = WalletAutoRecord.titleKey(title)
        if !key.isEmpty {
            var best: Expense? = nil
            for e in expenses where e.id != excluding && e.expenseType == .variable
                && WalletAutoRecord.cleanMember(e.diningMember) != nil && WalletAutoRecord.titleKey(e.title) == key {
                if let b = best, e.date <= b.date { continue }
                best = e
            }
            if let b = best {
                let names: [String] = SplitPeople.names(in: b.diningMember)
                if !names.isEmpty {
                    out.append(PeopleHabit(kind: .sameTitle, names: names,
                                           title: b.title.trimmingCharacters(in: .whitespacesAndNewlines), count: 0))
                }
            }
        }
        // ② 最近 90 天最常一起的那一組（一模一樣的這幾個人；一樣多照最近一次新的）
        let today: Date = calendar.startOfDay(for: now)
        let cutoff: Date = calendar.date(byAdding: .day, value: -days, to: today) ?? today
        var count: [String: Int] = [:]
        var latest: [String: Expense] = [:]
        for e in expenses where e.id != excluding && e.expenseType == .variable && e.date >= cutoff {
            let names: [String] = SplitPeople.names(in: e.diningMember)
            guard names.count >= minPeople else { continue }
            let k: String = names.sorted().joined(separator: "\u{1F}")
            count[k, default: 0] += 1
            if let l = latest[k], l.date >= e.date { continue }
            latest[k] = e
        }
        var bestKey: String? = nil
        for (k, n) in count where n >= minCount {
            guard let cur = bestKey else { bestKey = k; continue }
            let cn: Int = count[cur] ?? 0
            let cd: Date = latest[cur]?.date ?? .distantPast
            let d: Date = latest[k]?.date ?? .distantPast
            if n > cn || (n == cn && (d > cd || (d == cd && k < cur))) { bestKey = k }
        }
        if let k = bestKey, let e = latest[k] {
            let names: [String] = SplitPeople.names(in: e.diningMember)
            // 跟 ① 是同一組就不再列一次
            let same: Bool = out.first.map { h in Set(h.names) == Set(names) } ?? false
            if !same {
                out.append(PeopleHabit(kind: .frequent, names: names, title: "", count: count[k] ?? 0))
            }
        }
        return out
    }
}

struct PeoplePickerSheet: View {
    let title: String
    let prompt: String
    /// 標題下面一行小字（同行人員：ExpenseSplitText.pickerSubtitle；收受人 nil）
    let subtitle: String?
    let groups: [PeopleGroup]
    @Binding private var selection: Set<String>
    /// 本人的名字：不是 nil 也不是空的才有「我（…）」那一列（收受人傳 nil）
    let meName: String?
    /// 已還錢的人：不能取消勾選
    let lockedNames: Set<String>
    /// 搜尋框打的字可以直接加（〔＋ 加「名字」〕）
    let allowTyping: Bool
    /// 〔完成〕、「已選 N」膠囊的顏色（同行人員綠、收受人粉）
    let accent: Color
    /// [v25.636] 〔存成朋友〕點了的名字（AddExpenseView 存檔時才存；選人單本身不寫任何東西）
    @Binding private var pendingFriends: Set<String>
    /// [v25.636] 名單上已經有的名字 key（PersonLedger.knownKeys）；nil＝沒有〔存成朋友〕
    let friendKeys: Set<String>?
    /// [v25.684] 搜尋時最上面「整批帶入」的單位（PeopleBatchBuilder.batches；空的＝沒有那一區）
    let batches: [PeopleBatch]
    /// [v25.699] 最上面「照習慣帶入」（PeopleHabitBuilder.habits；空的＝沒有那一區。收受人不給）
    let habits: [PeopleHabit]

    @EnvironmentObject var subscription: SubscriptionManager
    @State private var query = ""
    /// [v25.698] 「已選」那一區列的名字：打開那一刻選的（搜尋完回到名單時照現在選的重排）。勾、取消不動它：名單才不會跳
    @State private var pinned: [String]
    @State private var lockedAlert = false
    @State private var premiumAlert = false
    @Environment(\.dismiss) private var dismiss

    init(title: String, prompt: String, subtitle: String?, groups: [PeopleGroup], selection: Binding<Set<String>>,
         meName: String?, lockedNames: Set<String>, allowTyping: Bool, accent: Color) {
        self.init(title: title, prompt: prompt, subtitle: subtitle, groups: groups, selection: selection, meName: meName,
                  lockedNames: lockedNames, allowTyping: allowTyping, accent: accent,
                  pendingFriends: .constant([]), friendKeys: nil)
    }

    /// [v25.636] 多〔存成朋友〕；[v25.684] 多「整批帶入」的單位
    init(title: String, prompt: String, subtitle: String?, groups: [PeopleGroup], selection: Binding<Set<String>>,
         meName: String?, lockedNames: Set<String>, allowTyping: Bool, accent: Color,
         pendingFriends: Binding<Set<String>>, friendKeys: Set<String>?, batches: [PeopleBatch] = [],
         habits: [PeopleHabit] = []) {
        self.title = title
        self.prompt = prompt
        self.subtitle = subtitle
        self.groups = groups
        _selection = selection
        _pinned = State(initialValue: selection.wrappedValue.sorted())   // [v25.698]
        self.meName = meName
        self.lockedNames = lockedNames
        self.allowTyping = allowTyping
        self.accent = accent
        _pendingFriends = pendingFriends
        self.friendKeys = friendKeys
        self.batches = batches
        self.habits = habits
    }

    var body: some View {
        NavigationStack {
            AnyView(pickerList)
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { pickerToolbar }
                // [v25.698] 搜尋完回到名單（整個名單本來就換過一次）：「已選」照現在選的重排（搜尋時加的、整批帶入的排進來）
                .onChange(of: searching) { _, now in
                    if !now { pinned = selection.sorted() }
                }
                .alert(ExpenseSplitText.pickerLocked, isPresented: $lockedAlert) {
                    Button("知道了", role: .cancel) {}
                }
                .premiumLockAlert(isPresented: $premiumAlert)
        }
    }

    // MARK: - 算好的值（body 只拿結果）

    /// 搜尋字（去前後空白）
    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var searching: Bool { !trimmedQuery.isEmpty }

    /// 本人的名字（去空白；空的＝沒有「我」那一列）
    private var me: String? {
        guard let n = meName?.trimmingCharacters(in: .whitespaces), !n.isEmpty else { return nil }
        return n
    }

    /// 搜尋：組名、姓名、小字（照 25.537 收受人的比對法：lowercased、contains）
    private var filteredGroups: [PeopleGroup] {
        let q = trimmedQuery.lowercased()
        guard !q.isEmpty else { return groups }
        return groups.compactMap { g in
            let groupHit = g.title.lowercased().contains(q)
            let people: [PeopleCandidate] = groupHit ? g.people : g.people.filter { c in
                c.name.lowercased().contains(q) || c.detail.lowercased().contains(q)
            }
            return people.isEmpty ? nil : PeopleGroup(title: g.title, people: people)
        }
    }

    /// 搜尋時「我」那一列要不要出現（打的字是本人名字的一部分）
    private var meHit: Bool {
        guard let m = me, searching else { return false }
        return m.lowercased().contains(trimmedQuery.lowercased())
    }

    /// 名單上所有名字＋已選的＋本人（打的字跟這些一模一樣就不出現加入列）
    private var knownNames: Set<String> {
        var out = selection
        for g in groups {
            for c in g.people { out.insert(c.name) }
        }
        if let m = me { out.insert(m) }
        return out
    }

    /// 最上面〔＋ 加「名字」〕那一列（沒在搜尋、不准打字、或名單裡已經有＝nil）
    private var addRow: SplitAddRow? {
        guard allowTyping, searching else { return nil }
        return SplitPeople.addRow(query: query, knownNames: knownNames)
    }

    // MARK: - 動作（只改 selection／query；不寫 store）

    private func toggle(_ name: String) {
        if selection.contains(name) {
            if lockedNames.contains(name) {
                lockedAlert = true
            } else {
                selection.remove(name)
                // [v25.698] 〔存成朋友〕的記號留著：點錯馬上勾回來，記號還在（存檔時只存真的存進這筆的名字：PersonLedger.pendingToSave）
            }
        } else {
            // [v25.635] 名單裡不合格的名字（有「、」逗號分號換行、超過 20 字）不能勾（列本身也灰掉）；不幫使用者改名
            guard PersonLedger.canPick(name) else { return }
            selection.insert(name)
        }
    }

    /// 「不指定」：清空（已還錢的人留著）
    private func clearAll() {
        let kept = selection.intersection(lockedNames)
        if !kept.isEmpty { lockedAlert = true }
        selection = kept
        // [v25.698] 〔存成朋友〕的記號留著（同 toggle：存檔時只存真的存進這筆的名字）
    }

    /// [v25.636] 「已選」那一列有沒有〔存成朋友〕：可以打字的選單、名字合格、名單外
    private func canSaveFriend(_ name: String) -> Bool {
        guard allowTyping, let keys = friendKeys, PersonLedger.canPick(name) else { return false }
        let k = PersonLedger.key(name)
        return !k.isEmpty && !keys.contains(k)
    }

    /// [v25.636] 〔存成朋友〕／〔不存了〕：只改 pendingFriends（存檔時才寫）；要訂閱
    private func markFriend(_ name: String) {
        guard subscription.isPremium else { premiumAlert = true; return }
        if pendingFriends.contains(name) {
            pendingFriends.remove(name)
        } else {
            pendingFriends.insert(name)
        }
    }

    private func add(_ row: SplitAddRow) {
        guard row.enabled else { return }
        selection.insert(row.name)
        query = ""
    }

    private func isLocked(_ name: String) -> Bool {
        lockedNames.contains(name) && selection.contains(name)
    }

    /// [v25.684] 一整組／一整批裡能勾的名字（名字不合格的跳過）
    private func pickableNames(_ names: [String]) -> [String] {
        names.filter { n in PersonLedger.canPick(n) }
    }

    private func pickedCount(_ names: [String]) -> Int {
        pickableNames(names).filter { n in selection.contains(n) }.count
    }

    /// [v25.684] 整組／整批：還有沒勾的 → 全部勾；已經全部勾了 → 全部取消（已還錢的人留著，跳提示）
    private func toggleMany(_ names: [String]) {
        let list = pickableNames(names)
        guard !list.isEmpty else { return }
        if list.allSatisfy({ n in selection.contains(n) }) {
            var keptLocked = false
            for n in list {
                if lockedNames.contains(n) { keptLocked = true; continue }
                selection.remove(n)   // [v25.698] 〔存成朋友〕的記號留著（同 toggle）
            }
            if keptLocked { lockedAlert = true }
        } else {
            selection.formUnion(list)
        }
    }

    /// [v25.684] 「整批帶入」那一列：搜尋字留著（那一列變成「都帶入了」、上面寫已選 N；再點一次全部取消。
    /// 審查：清掉的話列表一下子換掉，手指剛好落在「不指定」會把人全清掉）
    private func toggleBatch(_ b: PeopleBatch) {
        toggleMany(b.names)
    }

    /// [v25.699] 「照習慣帶入」：同〔全選〕（還有沒勾的 → 全部勾；都勾了 → 全部取消）。
    /// 帶入的人排進「已選」（整批帶入一次，看得到帶了誰）；取消不拿掉列（變成沒勾，名單不跳）
    private func bringHabit(_ h: PeopleHabit) {
        toggleMany(h.names)
        let now: Set<String> = Set(pinned).union(selection)
        if now.count != pinned.count { pinned = now.sorted() }
    }

    /// [v25.699] 「照習慣帶入」那一列的名字：只列勾得到的（名字有分號、太長的勾不了，不列出來；審查），本人寫「我」
    private func habitNames(_ h: PeopleHabit) -> String {
        pickableNames(h.names).map { n in n == me ? "我" : n }.joined(separator: "、")
    }

    // MARK: - 清單

    private var pickerList: some View {
        let shown = filteredGroups
        let showMe = searching ? meHit : (me != nil)
        let found = searching ? PeopleBatchBuilder.matching(batches, query: trimmedQuery) : (list: [PeopleBatch](), more: 0)
        // 打的字剛好是單位名（「品保課」）：不出〔＋ 加「品保課」〕（會加一個叫品保課的人，分帳還多一份要還我；審查）
        let unitTyped = found.list.contains { b in b.keys.contains { k in k.lowercased() == trimmedQuery.lowercased() } }
        let adding = unitTyped ? nil : addRow
        return List {
            if !searching {
                if let s = subtitle, !s.isEmpty {
                    Section {
                        Text(s).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                // [v25.699] 照習慣帶入（打開時就在、開著的時候不會出現消失；點了才勾，不會自己勾）
                let shownHabits: [PeopleHabit] = habits.filter { h in !pickableNames(h.names).isEmpty }
                if !shownHabits.isEmpty {
                    Section {
                        ForEach(shownHabits) { h in
                            PeopleHabitRow(kind: h.kind, names: habitNames(h), title: h.title, count: h.count,
                                           total: pickableNames(h.names).count, picked: pickedCount(h.names),
                                           onTap: { bringHabit(h) })
                        }
                    } header: {
                        Text("照習慣帶入").textCase(nil)
                    }
                }
                Section {
                    PeopleNoneRow(picked: selection.isEmpty, onTap: { clearAll() })
                }
                // [v25.698] 只列 pinned（打開那一刻選的）：勾、取消只換打勾，不加列、不拿掉列（名單不跳）。
                // 取消的那一列留著、變成沒勾，點錯馬上勾得回來（自己打的名字也不用重打）
                if !pinned.isEmpty {
                    Section {
                        ForEach(pinned, id: \.self) { name in
                            let picked: Bool = selection.contains(name)
                            if canSaveFriend(name) {
                                PeoplePickedFriendRow(title: name, picked: picked, locked: isLocked(name),
                                                      marked: picked && pendingFriends.contains(name),
                                                      onToggle: { toggle(name) }, onMark: { markFriend(name) })
                            } else {
                                PeoplePickerRow(title: name, detail: "", picked: picked, locked: isLocked(name),
                                                blocked: !PersonLedger.canPick(name), onToggle: { toggle(name) })
                            }
                        }
                    } header: {
                        PeoplePickedHeader(count: selection.count,
                                           below: selection.subtracting(pinned).count)
                    }
                }
            }
            if !found.list.isEmpty {
                Section {
                    ForEach(found.list) { b in
                        PeopleBatchRow(title: b.title, note: b.note, total: pickableNames(b.names).count,
                                       picked: pickedCount(b.names), skipped: b.names.count - pickableNames(b.names).count,
                                       onTap: { toggleBatch(b) })
                    }
                } header: {
                    Text("整批帶入").textCase(nil)
                } footer: {
                    if found.more > 0 {
                        Text("還有 \(found.more) 個單位，名字打完整一點就找得到")
                    }
                }
            }
            if let row = adding {
                Section {
                    PeopleAddRowView(row: row, onAdd: { add(row) })
                }
            }
            if showMe, let m = me {
                Section {
                    PeoplePickerRow(title: ExpenseSplitText.meLabel(m), detail: "", picked: selection.contains(m),
                                    locked: isLocked(m), blocked: !PersonLedger.canPick(m), onToggle: { toggle(m) })
                }
            }
            if searching && shown.isEmpty && !showMe && adding == nil {
                Text("找不到符合「\(trimmedQuery)」的人")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(shown) { g in
                Section {
                    ForEach(g.people) { c in
                        // [v25.698] 名單外的名字（例如「最近一起吃過」裡以前打的名字）在下面勾也有〔存成朋友〕：
                        // 開著的時候新勾的人不排進「已選」，原本只有那一區有這顆鈕（審查）
                        if canSaveFriend(c.name) {
                            PeoplePickedFriendRow(title: c.name, detail: c.detail, picked: selection.contains(c.name),
                                                  locked: isLocked(c.name),
                                                  marked: selection.contains(c.name) && pendingFriends.contains(c.name),
                                                  onToggle: { toggle(c.name) }, onMark: { markFriend(c.name) })
                        } else {
                            PeoplePickerRow(title: c.name, detail: c.detail, picked: selection.contains(c.name),
                                            locked: isLocked(c.name), blocked: !PersonLedger.canPick(c.name),
                                            onToggle: { toggle(c.name) })
                        }
                    }
                } header: {
                    // [v25.684] 標題右邊〔全選〕（搜尋時只算看得到的那幾位）；一組只有一位不放
                    PeopleGroupHeader(title: g.title, total: pickableNames(g.people.map { c in c.name }).count,
                                      picked: pickedCount(g.people.map { c in c.name }),
                                      onTap: { toggleMany(g.people.map { c in c.name }) })
                }
            }
        }
    }

    @ToolbarContentBuilder
    private var pickerToolbar: some ToolbarContent {
        // 關閉鈕一律置左（全 App 規則，同 25.537 收受人選單 v4）
        ToolbarItem(placement: .topBarLeading) {
            Button("完成") { dismiss() }
                .bold().foregroundStyle(accent)
        }
        if !selection.isEmpty {
            ToolbarItem(placement: .principal) {
                PeoplePickerTitle(title: title, count: selection.count, accent: accent)
            }
        }
    }
}

// MARK: - 列（純值＋closure）

/// 一個人一列（從 AddExpenseView 的 SocialRecipientRow 搬過來；多一個 locked：已還錢的人旁邊一個鎖）
/// [v25.635] blocked：名字不合格（PersonLedger.canPick 不過）→ 沒勾的灰掉、不能點、下面一行小字；已經勾著的舊資料照舊可以點掉
fileprivate struct PeoplePickerRow: View {
    let title: String
    let detail: String
    let picked: Bool
    let locked: Bool
    let blocked: Bool
    let onToggle: () -> Void

    var body: some View {
        Button {
            onToggle()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(picked ? Color.green : Color.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .foregroundStyle(blocked && !picked ? Color.secondary : Color.primary)
                    if !detail.isEmpty {
                        Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if blocked {
                        Text(PersonLedgerText.pickerBlockedNote).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if locked {
                    Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(blocked && !picked)
    }
}

/// [v25.636] 「已選」那一列＋右邊〔存成朋友〕（兩顆鈕都 .borderless，List 才不會一起觸發）
fileprivate struct PeoplePickedFriendRow: View {
    let title: String
    /// [v25.698] 下面名單那一列的小字（部門、職稱；「已選」那一區沒有）。一開始就在、不會跟著勾選出現消失
    var detail: String = ""
    /// [v25.698] 「已選」那一區開著的時候不拿掉列：取消的那一列留著、變成沒勾（〔存成朋友〕也先收起來）
    let picked: Bool
    let locked: Bool
    let marked: Bool
    let onToggle: () -> Void
    let onMark: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onToggle) {
                HStack(spacing: 10) {
                    Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(picked ? Color.green : Color.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        // [v25.698] 「會存成朋友」改成名字後面一個小記號（原本多一行字：點了列會變高、下面的名單跟著跳）
                        // 記號一直排著、沒記號時透明：名字的寬度不變，不會因為多一個記號折成兩行（審查）
                        HStack(spacing: 4) {
                            Text(title).foregroundStyle(Color.primary)
                            Image(systemName: "person.crop.circle.badge.checkmark")
                                .font(.caption)
                                .foregroundStyle(.green)
                                .opacity(marked ? 1 : 0)
                                .accessibilityLabel(FriendText.pendingMarked)
                                .accessibilityHidden(!marked)
                        }
                        if !detail.isEmpty {
                            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer()
                    if locked {
                        Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            // [v25.698] 右邊那一格寬度固定（〔存成朋友〕〔不存了〕兩個字疊著、只顯示一個），勾、取消、按記號都不會讓名字重新折行。
            // 沒勾的時候字是透明的，點那一格＝勾這個人（不是點了沒反應）；勾了才是〔存成朋友〕〔不存了〕
            Button {
                if picked { onMark() } else { onToggle() }
            } label: {
                ZStack {
                    Text(FriendText.saveAsFriend).opacity(picked && !marked ? 1 : 0)
                    Text(FriendText.unmarkFriend).opacity(picked && marked ? 1 : 0)
                }
                .font(.caption.weight(.semibold))
                .fixedSize()
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(marked ? FriendText.unmarkFriend : FriendText.saveAsFriend)
            .accessibilityHidden(!picked)
        }
    }
}

/// [v25.698] 「已選（N）」＋右邊「另 n 位在下面勾著」（開著的時候新勾的人不排進這一區，名單才不會跳；
/// 一行字、高度不變：數字變了也不會把下面的名單推動）
fileprivate struct PeoplePickedHeader: View {
    let count: Int
    let below: Int

    var body: some View {
        HStack(spacing: 8) {
            Text("已選（\(count)）")
                .lineLimit(1)
                .layoutPriority(1)   // 字放大時右邊那行先截，這行不折成兩行（折了標題變高、名單又跳）
            Spacer(minLength: 8)
            if below > 0 {
                Text("另 \(below) 位在下面勾著")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .textCase(nil)
    }
}

/// 「不指定」那一列
fileprivate struct PeopleNoneRow: View {
    let picked: Bool
    let onTap: () -> Void

    var body: some View {
        Button {
            onTap()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(picked ? Color.green : Color.secondary)
                Text("不指定")
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 〔＋ 加「張家瑋」〕；名字不行時灰掉、下面一行小字
fileprivate struct PeopleAddRowView: View {
    let row: SplitAddRow
    let onAdd: () -> Void

    var body: some View {
        Button {
            onAdd()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .foregroundStyle(row.enabled ? Color.accentColor : Color.secondary)
                if let m = row.message {
                    Text(m).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!row.enabled)
    }
}

/// [v25.684] 「整批帶入」的一個單位：「帶入「品保課」全部 12 人」＋小字（含哪些單位、已選幾位）；全部選了＝打勾、再點一次全部取消
fileprivate struct PeopleBatchRow: View {
    let title: String
    let note: String
    let total: Int
    let picked: Int
    /// 名字有逗號、「、」、分號或太長（PersonLedger.canPick 不過）沒帶入的人數：寫出來，標題不寫「全部」
    let skipped: Int
    let onTap: () -> Void

    private var all: Bool { total > 0 && picked >= total }

    private var line: String {
        var parts: [String] = []
        if all { parts.append("再點一次全部取消") } else if picked > 0 { parts.append("已選 \(picked)／\(total)") }
        if skipped > 0 { parts.append("\(skipped) 位名字有逗號或太長，沒帶入") }
        if !note.isEmpty { parts.append(note) }
        return parts.joined(separator: "・")
    }

    var body: some View {
        Button {
            onTap()
        } label: {
            HStack(spacing: 10) {
                // [v25.699] 兩個圖示疊著、只顯示一個：換圖示時寬度不變，標題不會重新折行
                ZStack {
                    Image(systemName: "person.3.fill")
                        .foregroundStyle(Color.accentColor)
                        .opacity(all ? 0 : 1)
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.green)
                        .opacity(all ? 1 : 0)
                }
                .frame(minWidth: 26)
                .accessibilityHidden(true)   // 狀態寫在字裡（都帶入了／已選幾位），疊著的兩個圖示不念
                VStack(alignment: .leading, spacing: 1) {
                    Text(all ? "「\(title)」\(total) 人都帶入了" : (skipped > 0 ? "帶入「\(title)」\(total) 人" : "帶入「\(title)」全部 \(total) 人"))
                        .foregroundStyle(Color.primary)
                    if !line.isEmpty {
                        Text(line).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(total == 0)
    }
}

/// [v25.699] 「照習慣帶入」的一列：名字（最多兩行）＋一行小字（上次記什麼時一起／最近 90 天一起幾次；都勾了寫再點一次全部取消）。
/// 勾不勾只換圖示和小字（一行），列的高度不變
fileprivate struct PeopleHabitRow: View {
    let kind: PeopleHabit.Kind
    let names: String
    let title: String
    let count: Int
    let total: Int
    let picked: Int
    let onTap: () -> Void

    private var all: Bool { total > 0 && picked >= total }

    private var icon: String {
        kind == .sameTitle ? "clock.arrow.circlepath" : "person.2.fill"
    }

    private var note: String {
        if all { return "都帶入了・再點一次全部取消" }
        let base: String
        switch kind {
        case .sameTitle:
            let t: String = title.count > 12 ? String(title.prefix(12)) + "…" : title
            base = "上次記「\(t)」時一起"
        case .frequent:
            base = "最近 \(PeopleHabitBuilder.days) 天一起 \(count) 次"
        }
        return picked > 0 ? base + "・已選 \(picked)／\(total)" : base + "・點一下全部勾"
    }

    var body: some View {
        Button {
            onTap()
        } label: {
            HStack(spacing: 10) {
                // 兩個圖示疊著、只顯示一個：寬度一直是比較寬的那個，換圖示時名字不會重新折行（審查）
                ZStack {
                    Image(systemName: icon)
                        .foregroundStyle(Color.accentColor)
                        .opacity(all ? 0 : 1)
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.green)
                        .opacity(all ? 1 : 0)
                }
                .frame(minWidth: 26)
                .accessibilityHidden(true)   // 狀態寫在字裡（都帶入了／已選幾位），疊著的兩個圖示不念
                VStack(alignment: .leading, spacing: 1) {
                    Text(names)
                        .foregroundStyle(Color.primary)
                        .lineLimit(2)
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// [v25.684] 一組的標題＋右邊〔全選（N）〕／〔取消全選〕（.borderless：List 的標題裡也點得到）
fileprivate struct PeopleGroupHeader: View {
    let title: String
    let total: Int
    let picked: Int
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            // [v25.698] 一行、右邊的鈕寬度固定（兩種字疊著只顯示一個）：勾到最後一位時〔全選〕變〔取消全選〕，
            // 標題不會重新折行、這一組不會跟著上下跳（審查）
            Text(title)
                .lineLimit(1)
            Spacer(minLength: 8)
            if total >= 2 {
                Button { onTap() } label: {
                    ZStack {
                        Text("全選（\(total)）").opacity(picked >= total ? 0 : 1)
                        Text("取消全選").opacity(picked >= total ? 1 : 0)
                    }
                    .fixedSize()
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.borderless)
                .accessibilityLabel(picked >= total ? "取消全選" : "全選（\(total)）")
            }
        }
        .textCase(nil)
    }
}

/// 工具列中間：標題＋「已選 N」膠囊（有選人才出現）
fileprivate struct PeoplePickerTitle: View {
    let title: String
    let count: Int
    let accent: Color

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.headline)
            Text("已選 \(count)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(accent)
                .padding(.horizontal, 7).padding(.vertical, 2.5)
                .background(accent.opacity(0.12))
                .clipShape(Capsule())
        }
    }
}
