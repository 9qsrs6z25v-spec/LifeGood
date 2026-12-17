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

    @EnvironmentObject var subscription: SubscriptionManager
    @State private var query = ""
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
         pendingFriends: Binding<Set<String>>, friendKeys: Set<String>?, batches: [PeopleBatch] = []) {
        self.title = title
        self.prompt = prompt
        self.subtitle = subtitle
        self.groups = groups
        _selection = selection
        self.meName = meName
        self.lockedNames = lockedNames
        self.allowTyping = allowTyping
        self.accent = accent
        _pendingFriends = pendingFriends
        self.friendKeys = friendKeys
        self.batches = batches
    }

    var body: some View {
        NavigationStack {
            AnyView(pickerList)
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { pickerToolbar }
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
                pendingFriends.remove(name)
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
        pendingFriends = pendingFriends.intersection(kept)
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
                selection.remove(n)
                pendingFriends.remove(n)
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
                Section {
                    PeopleNoneRow(picked: selection.isEmpty, onTap: { clearAll() })
                }
                if !selection.isEmpty {
                    Section("已選（\(selection.count)）") {
                        ForEach(selection.sorted(), id: \.self) { name in
                            if canSaveFriend(name) {
                                PeoplePickedFriendRow(title: name, locked: isLocked(name), marked: pendingFriends.contains(name),
                                                      onToggle: { toggle(name) }, onMark: { markFriend(name) })
                            } else {
                                PeoplePickerRow(title: name, detail: "", picked: true, locked: isLocked(name),
                                                blocked: !PersonLedger.canPick(name), onToggle: { toggle(name) })
                            }
                        }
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
                        PeoplePickerRow(title: c.name, detail: c.detail, picked: selection.contains(c.name),
                                        locked: isLocked(c.name), blocked: !PersonLedger.canPick(c.name),
                                        onToggle: { toggle(c.name) })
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
    let locked: Bool
    let marked: Bool
    let onToggle: () -> Void
    let onMark: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onToggle) {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.green)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).foregroundStyle(Color.primary)
                        if marked {
                            Text(FriendText.pendingMarked).font(.caption).foregroundStyle(.green)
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
            Button(marked ? FriendText.unmarkFriend : FriendText.saveAsFriend, action: onMark)
                .font(.caption.weight(.semibold))
                .buttonStyle(.borderless)
        }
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
                Image(systemName: all ? "checkmark.circle.fill" : "person.3.fill")
                    .foregroundStyle(all ? Color.green : Color.accentColor)
                    .frame(minWidth: 26)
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

/// [v25.684] 一組的標題＋右邊〔全選（N）〕／〔取消全選〕（.borderless：List 的標題裡也點得到）
fileprivate struct PeopleGroupHeader: View {
    let title: String
    let total: Int
    let picked: Int
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
            Spacer(minLength: 8)
            if total >= 2 {
                Button(picked >= total ? "取消全選" : "全選（\(total)）") { onTap() }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderless)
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
