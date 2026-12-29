import SwiftUI

// MARK: - [v25.706] 兼任職務全域搜尋
//
// 兼任職務頁（SideRoleHubView）上面的搜尋欄：一次搜全部職務的待辦、重要日期、會議紀錄、重大決議、成員，
// 以及職務本身（名稱、主辦單位、負責範圍）。原本只能一個一個職務點進去，各自在管理頁裡搜。
//
// • 比對規則（管理頁裡的搜尋也改用同一套，從這頁點進去看到的筆數才會一樣）：
//   - 空白（半形、全形都算）分開的每個關鍵字都要找得到（「尾牙 預算」＝同時有尾牙和預算）。
//   - 不分大小寫、全形半形（ＣＤＡ 找得到 CDA）。
//   - 日期照年月日比，不是比字：「2025」「2025/3」「3/15」「3月」「2025年3月」都認得；
//     「2025/1」不會連 2025/10、2025/11 一起找出來。
//   - 決議的流水號（#003）也找得到。
// • 只在這頁有：職務名稱本身符合的字，不用再出現在每一筆裡（「尾牙 預算」＝尾牙那個職務裡提到預算的）。
//   點職務標題打開管理頁時，帶過去的是扣掉職務名稱之後的字，管理頁列出來的就是這頁看到的那幾筆。
// • 已停用管理頁的職務也搜得到（資料都還在），標「已停用」。
// • 點一筆直接打開那一筆（待辦、日期、會議的編輯頁；決議卡片；成員明細），關掉回到搜尋結果。
// • 隱私：只在 App 內頁；不存搜尋紀錄、不加任何儲存鍵，通知、小工具、手錶、鎖定畫面都沒有。
//
// 要退回這一件：刪這個檔（project.pbxproj 的 A01A/A01B000001001711 四行），
// SideRoleView.swift 標 [v25.706] 的幾處改回原本的 matches(_:)／不帶 initialQuery

enum SideRoleSearch {
    /// 比對選項：不分大小寫、全形半形、重音
    static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]

    /// 搜尋字切成關鍵字（半形、全形空白、換行都算分隔）
    static func tokens(_ query: String) -> [String] {
        query.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
    }

    static func contains(_ text: String, _ token: String) -> Bool {
        !text.isEmpty && text.range(of: token, options: options) != nil
    }

    // MARK: 一筆可以搜的內容

    /// 一筆資料拿來比對的內容：標題、其餘欄位（帶欄位名，結果列上的摘錄用）、日期
    struct Doc {
        var title: String
        var body: [(label: String, text: String)] = []
        var dates: [Date] = []
    }

    static func doc(task t: SideRoleTask, in role: LifeMilestone) -> Doc {
        Doc(title: t.content,
            body: [("負責", SideRoleFormat.assigneeNames(t, in: role)),
                   ("分類", t.categories.joined(separator: "、")),
                   ("備註", t.note)],
            dates: [t.dueDate].compactMap { $0 })
    }

    static func doc(keyDate k: SideRoleKeyDate) -> Doc {
        Doc(title: k.title, body: [("備註", k.note)], dates: [k.date])
    }

    static func doc(member m: SideRoleMember) -> Doc {
        Doc(title: m.name, body: [("職責", m.dutyInRole), ("聯絡", m.contact), ("備註", m.note)])
    }

    static func doc(meeting mt: SideRoleMeeting) -> Doc {
        Doc(title: mt.topic,
            body: [("決議", mt.decisions), ("出席", mt.attendees.joined(separator: "、")), ("備註", mt.note)],
            dates: [mt.date])
    }

    /// 欄位名照這個職務自訂的（廠區／系統分類／決議發起人改過名字就用改過的）；只比對時不用給
    static func doc(resolution r: SideRoleResolution,
                    schema: SideRoleResolutionSchema = SideRoleResolutionSchema()) -> Doc {
        Doc(title: r.title,
            body: [("內容", r.content),
                   (schema.category, r.categories.joined(separator: "、")),
                   (schema.site, r.site),
                   (schema.initiator, r.initiator),
                   ("流水號", r.serialLabel)],
            dates: [r.date])
    }

    static func doc(role: LifeMilestone) -> Doc {
        var body: [(label: String, text: String)] = []
        let name = role.sideRoleName?.trimmingCharacters(in: .whitespaces) ?? ""
        if !name.isEmpty && name != role.title { body.append(("名稱", role.title)) }
        body.append(("主辦單位", role.sideRoleOrg ?? ""))
        body.append(("負責範圍", role.sideRoleScope ?? ""))
        return Doc(title: SideRoleFormat.displayName(role), body: body)
    }

    // MARK: 比對

    /// 每個關鍵字都要在標題、其餘欄位或日期其中一個找得到（沒有關鍵字＝一律通過）
    static func matches(_ d: Doc, tokens: [String]) -> Bool {
        tokens.allSatisfy { matches(d, token: $0) }
    }

    static func matches(_ d: Doc, token: String) -> Bool {
        if contains(d.title, token) { return true }
        if d.body.contains(where: { contains($0.text, token) }) { return true }
        if !d.dates.isEmpty, let dt = DateToken(token) {
            return d.dates.contains { dt.matches($0) }
        }
        return false
    }

    /// 職務名稱、主辦單位、負責範圍已經符合的字拿掉，剩下的才要每一筆都有。
    /// 全部都被職務吃掉（只搜職務名稱）就照原本的字比：職務列出來之外，內容提到這幾個字的也列出來
    static func itemTokens(_ tokens: [String], role: LifeMilestone) -> [String] {
        let roleDoc = doc(role: role)
        let rest = tokens.filter { t in
            !(contains(roleDoc.title, t) || roleDoc.body.contains { contains($0.text, t) })
        }
        return rest.isEmpty ? tokens : rest
    }

    // MARK: 日期關鍵字

    /// 「2025」「2025/3」「2025/3/15」「3/15」「3月」「2025年3月5日」：照年月日比
    struct DateToken {
        var year: Int?
        var month: Int?
        var day: Int?

        init?(_ raw: String) {
            var s = raw.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? raw
            let hasMonthWord = s.contains("月")
            for (from, to) in [("年", "/"), ("月", "/"), ("日", ""), ("號", ""), ("-", "/"), (".", "/")] {
                s = s.replacingOccurrences(of: from, with: to)
            }
            let parts = s.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
            // 只收數字（「2025-001」這種編號、「+3」都不算日期）；年 4 位、月日最多 2 位
            guard !parts.isEmpty, parts.count <= 3,
                  parts.allSatisfy({ p in !p.isEmpty && p.count <= 4 && p.allSatisfy { $0.isASCII && $0.isNumber } })
            else { return nil }
            let n = parts.compactMap { Int($0) }
            guard n.count == parts.count else { return nil }
            func isYear(_ i: Int) -> Bool { parts[i].count == 4 && (1900...2200).contains(n[i]) }
            guard parts.indices.allSatisfy({ isYear($0) || parts[$0].count <= 2 }) else { return nil }
            switch n.count {
            case 1:
                if isYear(0) { year = n[0] }
                else if hasMonthWord, (1...12).contains(n[0]) { month = n[0] }
                else { return nil }
            case 2:
                if isYear(0) {
                    guard (1...12).contains(n[1]) else { return nil }
                    year = n[0]; month = n[1]
                } else {
                    guard (1...12).contains(n[0]), (1...31).contains(n[1]) else { return nil }
                    month = n[0]; day = n[1]
                }
            default:
                guard isYear(0), (1...12).contains(n[1]), (1...31).contains(n[2]) else { return nil }
                year = n[0]; month = n[1]; day = n[2]
            }
        }

        func matches(_ date: Date) -> Bool {
            let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
            if let year, c.year != year { return false }
            if let month, c.month != month { return false }
            if let day, c.day != day { return false }
            return true
        }
    }

    // MARK: 畫面用

    /// 關鍵字畫成粗體靛藍（同一段有好幾個關鍵字都標）
    static func highlighted(_ text: String, tokens: [String]) -> AttributedString {
        var out = AttributedString()
        var rest = Substring(text)
        while !rest.isEmpty {
            var best: Range<Substring.Index>?
            for t in tokens {
                guard let r = rest.range(of: t, options: options) else { continue }
                if let b = best {
                    if r.lowerBound < b.lowerBound || (r.lowerBound == b.lowerBound && r.upperBound > b.upperBound) {
                        best = r
                    }
                } else {
                    best = r
                }
            }
            guard let b = best, b.lowerBound < b.upperBound else {
                out += AttributedString(String(rest))
                break
            }
            out += AttributedString(String(rest[rest.startIndex..<b.lowerBound]))
            var piece = AttributedString(String(rest[b]))
            piece.foregroundColor = .indigo
            piece.inlinePresentationIntent = .stronglyEmphasized
            out += piece
            rest = rest[b.upperBound...]
        }
        return out
    }

    /// 長內容只留關鍵字前後一小段（換行收成空白），結果列上兩行就看得到找到的地方
    static func excerpt(_ text: String, tokens: [String], before: Int = 14, length: Int = 64) -> String? {
        let flat = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard let hit = tokens.compactMap({ flat.range(of: $0, options: options) })
                .min(by: { $0.lowerBound < $1.lowerBound }) else { return nil }
        let start = flat.index(hit.lowerBound, offsetBy: -before, limitedBy: flat.startIndex) ?? flat.startIndex
        let end = flat.index(start, offsetBy: length, limitedBy: flat.endIndex) ?? flat.endIndex
        var s = String(flat[start..<max(end, hit.upperBound)])
        if start > flat.startIndex { s = "…" + s }
        if max(end, hit.upperBound) < flat.endIndex { s += "…" }
        return s
    }
}

// MARK: - 搜尋結果

struct SideRoleSearchHit: Identifiable {
    enum Kind: Int, CaseIterable, Identifiable {
        case role, task, keyDate, meeting, resolution, member
        var id: Int { rawValue }

        var label: String {
            switch self {
            case .role: return "職務"
            case .task: return "待辦"
            case .keyDate: return "重要日期"
            case .meeting: return "會議"
            case .resolution: return "重大決議"
            case .member: return "成員"
            }
        }
        var icon: String {
            switch self {
            case .role: return "person.badge.plus"
            case .task: return "checklist"
            case .keyDate: return "calendar"
            case .meeting: return "text.bubble.fill"
            case .resolution: return "checkmark.seal.fill"
            case .member: return "person.fill"
            }
        }
        var color: Color {
            switch self {
            case .role: return .indigo
            case .task: return .indigo
            case .keyDate: return .orange
            case .meeting: return .teal
            case .resolution: return .purple
            case .member: return .blue
            }
        }
        /// 篩選膠囊的順序（職務放最後：多半是順便找到的）
        static let chipOrder: [Kind] = [.task, .keyDate, .meeting, .resolution, .member, .role]
    }

    let kind: Kind
    let roleId: UUID
    let itemId: UUID
    let title: String
    /// 第二行：日期、截止、出席人數這類（不含找到的那一段）
    let detail: String
    /// 第三行：在標題以外的欄位找到時，那個欄位的一小段（「備註：…預算…」）
    let snippet: String?
    let date: Date?
    let titleHit: Bool
    /// 已完成的待辦（排在沒完成的後面、圖示換成打勾）
    let done: Bool

    var id: String { "\(kind.rawValue)_\(itemId.uuidString)" }
}

/// 一個職務的搜尋結果
struct SideRoleSearchGroup: Identifiable {
    let role: LifeMilestone
    let hits: [SideRoleSearchHit]
    /// 點職務標題打開管理頁時帶過去的搜尋字（扣掉職務名稱符合的字）
    let workspaceQuery: String
    var id: UUID { role.id }
}

extension SideRoleSearch {
    /// 全部職務的搜尋結果（照傳進來的職務順序；沒找到的職務不列）
    static func groups(roles: [LifeMilestone], tokens: [String]) -> [SideRoleSearchGroup] {
        guard !tokens.isEmpty else { return [] }
        return roles.compactMap { role in
            let group = hits(in: role, tokens: tokens)
            return group.hits.isEmpty ? nil : group
        }
    }

    static func hits(in role: LifeMilestone, tokens: [String]) -> SideRoleSearchGroup {
        let itemTokens = itemTokens(tokens, role: role)
        let schema = role.sideRoleResolutionSchema ?? SideRoleResolutionSchema()
        var out: [SideRoleSearchHit] = []

        func add(_ d: Doc, kind: SideRoleSearchHit.Kind, itemId: UUID, empty: String,
                 detail: [String], date: Date?, done: Bool = false) {
            let title = d.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let titleHit = tokens.contains { contains(title, $0) }
            // 摘錄：標題以外第一個找到關鍵字的欄位（只在日期符合時不放摘錄，日期在第二行就看得到）
            var snippet: String?
            for f in d.body {
                let text = f.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty, let ex = excerpt(text, tokens: tokens) {
                    snippet = "\(f.label)：\(ex)"
                    break
                }
            }
            out.append(SideRoleSearchHit(kind: kind, roleId: role.id, itemId: itemId,
                                         title: title.isEmpty ? empty : title,
                                         detail: detail.filter { !$0.isEmpty }.joined(separator: "・"),
                                         snippet: snippet, date: date, titleHit: titleHit, done: done))
        }

        // 職務本身：全部的字都對得上職務名稱、主辦單位或負責範圍才列這一列
        let roleDoc = doc(role: role)
        if matches(roleDoc, tokens: tokens) {
            add(roleDoc, kind: .role, itemId: role.id, empty: "（未命名職務）",
                detail: [SideRoleSearchHit.Kind.role.label, SideRoleFormat.period(role)], date: nil)
        }
        for t in role.sideRoleTasks ?? [] {
            let d = doc(task: t, in: role)
            guard matches(d, tokens: itemTokens) else { continue }
            add(d, kind: .task, itemId: t.id, empty: "（未填內容）",
                detail: [SideRoleSearchHit.Kind.task.label,
                         t.dueDate.map { "截止 \(SideRoleFormat.date($0))" } ?? "",
                         t.isCompleted ? "已完成" : ""],
                date: t.dueDate ?? t.completedAt, done: t.isCompleted)
        }
        for k in role.sideRoleKeyDates ?? [] {
            let d = doc(keyDate: k)
            guard matches(d, tokens: itemTokens) else { continue }
            add(d, kind: .keyDate, itemId: k.id, empty: "（未命名）",
                detail: [SideRoleSearchHit.Kind.keyDate.label, SideRoleFormat.date(k.date)], date: k.date)
        }
        for mt in role.sideRoleMeetings ?? [] {
            let d = doc(meeting: mt)
            guard matches(d, tokens: itemTokens) else { continue }
            add(d, kind: .meeting, itemId: mt.id, empty: "（未填主題）",
                detail: [SideRoleSearchHit.Kind.meeting.label, SideRoleFormat.date(mt.date),
                         mt.attendees.isEmpty ? "" : "\(mt.attendees.count) 人出席"],
                date: mt.date)
        }
        for r in role.sideRoleResolutions ?? [] {
            let d = doc(resolution: r, schema: schema)
            guard matches(d, tokens: itemTokens) else { continue }
            add(d, kind: .resolution, itemId: r.id, empty: "（未填標題）",
                detail: [SideRoleSearchHit.Kind.resolution.label, r.serialLabel, SideRoleFormat.date(r.date)],
                date: r.date)
        }
        for m in role.sideRoleMembers ?? [] {
            let d = doc(member: m)
            guard matches(d, tokens: itemTokens) else { continue }
            add(d, kind: .member, itemId: m.id, empty: "（未填姓名）",
                detail: [SideRoleSearchHit.Kind.member.label], date: nil)
        }

        // 職務那一列最前面；再來標題就有的、沒完成的、新的在前（沒有日期的放後面）
        let sorted = out.enumerated().sorted { a, b in
            let x = a.element, y = b.element
            if (x.kind == .role) != (y.kind == .role) { return x.kind == .role }
            if x.titleHit != y.titleHit { return x.titleHit }
            if x.done != y.done { return !x.done }
            switch (x.date, y.date) {
            case let (l?, r?) where l != r: return l > r
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.offset < b.offset
            }
        }.map(\.element)
        return SideRoleSearchGroup(role: role, hits: sorted, workspaceQuery: itemTokens.joined(separator: " "))
    }

    /// 搜尋欄剛點開、還沒打字時的建議：最常用的分類、人名，和這個月
    static func suggestions(roles: [LifeMilestone], now: Date = Date()) -> (categories: [String], people: [String], month: String) {
        var catCount: [String: Int] = [:]
        var peopleCount: [String: Int] = [:]
        for role in roles {
            for t in role.sideRoleTasks ?? [] {
                for c in t.categories { catCount[c.trimmingCharacters(in: .whitespaces), default: 0] += 1 }
            }
            for r in role.sideRoleResolutions ?? [] {
                for c in r.categories { catCount[c.trimmingCharacters(in: .whitespaces), default: 0] += 1 }
            }
            for m in role.sideRoleMembers ?? [] {
                peopleCount[m.name.trimmingCharacters(in: .whitespaces), default: 0] += 1
            }
            for mt in role.sideRoleMeetings ?? [] {
                for a in mt.attendees { peopleCount[a.trimmingCharacters(in: .whitespaces), default: 0] += 1 }
            }
        }
        func top(_ d: [String: Int], _ n: Int) -> [String] {
            d.filter { !$0.key.isEmpty }
                .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
                .prefix(n).map(\.key)
        }
        let c = Calendar.current.dateComponents([.year, .month], from: now)
        return (top(catCount, 6), top(peopleCount, 6), "\(c.year ?? 2000)/\(c.month ?? 1)")
    }
}

// MARK: - 點一筆要打開什麼

struct SideRoleSearchOpen: Identifiable {
    enum Target {
        case task(SideRoleTask)
        case keyDate(SideRoleKeyDate)
        case meeting(SideRoleMeeting)
        case resolution(UUID)
        case member(UUID)
        /// 打開整個管理頁，搜尋欄先填好這些字
        case workspace(query: String)
    }
    let id: String
    let roleId: UUID
    let target: Target

    /// 點一筆：照 id 到 store 找現在的那一筆（找不到＝剛在別台刪掉了，就打開那個職務）
    static func make(_ hit: SideRoleSearchHit, store: LifeStore, workspaceQuery: String) -> SideRoleSearchOpen {
        let role = store.milestones.first { $0.id == hit.roleId }
        let rid = hit.roleId
        let fallback = SideRoleSearchOpen(id: "ws_\(rid.uuidString)_\(hit.id)", roleId: rid,
                                          target: .workspace(query: workspaceQuery))
        switch hit.kind {
        case .role:
            return SideRoleSearchOpen(id: "ws_\(rid.uuidString)", roleId: rid, target: .workspace(query: ""))
        case .task:
            guard let t = role?.sideRoleTasks?.first(where: { $0.id == hit.itemId }) else { return fallback }
            return SideRoleSearchOpen(id: hit.id, roleId: rid, target: .task(t))
        case .keyDate:
            guard let k = role?.sideRoleKeyDates?.first(where: { $0.id == hit.itemId }) else { return fallback }
            return SideRoleSearchOpen(id: hit.id, roleId: rid, target: .keyDate(k))
        case .meeting:
            guard let m = role?.sideRoleMeetings?.first(where: { $0.id == hit.itemId }) else { return fallback }
            return SideRoleSearchOpen(id: hit.id, roleId: rid, target: .meeting(m))
        case .resolution:
            guard role?.sideRoleResolutions?.contains(where: { $0.id == hit.itemId }) == true else { return fallback }
            return SideRoleSearchOpen(id: hit.id, roleId: rid, target: .resolution(hit.itemId))
        case .member:
            guard role?.sideRoleMembers?.contains(where: { $0.id == hit.itemId }) == true else { return fallback }
            return SideRoleSearchOpen(id: hit.id, roleId: rid, target: .member(hit.itemId))
        }
    }
}

/// 搜尋結果點進去的那一頁（各自的 sheet 本來就自己帶 NavigationStack 的，這裡照管理頁的開法）
struct SideRoleSearchDestination: View {
    let open: SideRoleSearchOpen

    var body: some View {
        switch open.target {
        case .task(let t):
            NavigationStack { SideRoleTaskEditor(roleId: open.roleId, task: t) }
        case .keyDate(let k):
            NavigationStack { SideRoleKeyDateEditor(roleId: open.roleId, keyDate: k) }
        case .meeting(let m):
            NavigationStack { SideRoleMeetingEditor(roleId: open.roleId, meeting: m) }
        case .resolution(let id):
            SideRoleResolutionCard(roleId: open.roleId, resolutionId: id)
        case .member(let id):
            SideRoleMemberDetailView(roleId: open.roleId, memberId: id)
        case .workspace(let q):
            SideRoleWorkspaceView(roleId: open.roleId, initialQuery: q)
        }
    }
}

// MARK: - 結果畫面（兼任職務頁搜尋中時取代職務卡片）

struct SideRoleGlobalSearchResults: View {
    @EnvironmentObject var lifeStore: LifeStore

    let query: String
    /// 類型篩選（nil＝全部）
    @Binding var kind: SideRoleSearchHit.Kind?
    let onOpen: (SideRoleSearchOpen) -> Void

    /// 每個職務先列幾筆、按「再顯示」多幾筆（只是顯示窗；換了搜尋字就重來）
    @State private var shown: [UUID: Int] = [:]
    @ScaledMetric(relativeTo: .subheadline) private var iconSize: CGFloat = 30

    /// 搜尋範圍：有管理頁的職務＋已停用管理頁、但資料還在的（兼任職務頁上列得出來的那些）
    private var roles: [LifeMilestone] { lifeStore.sideRoleWorkspaces + lifeStore.dormantSideRoles }

    var body: some View {
        let tokens = SideRoleSearch.tokens(query)
        let all = SideRoleSearch.groups(roles: roles, tokens: tokens)
        let counts: [SideRoleSearchHit.Kind: Int] = all.flatMap(\.hits).reduce(into: [:]) { $0[$1.kind, default: 0] += 1 }
        // 選的類型這次搜不到：當作全部（膠囊列上也只剩有結果的類型，看到的就是選到的）
        let active: SideRoleSearchHit.Kind? = kind.flatMap { (counts[$0] ?? 0) > 0 ? $0 : nil }
        let groups: [SideRoleSearchGroup] = all.compactMap { g in
            guard let k = active else { return g }
            let hs = g.hits.filter { $0.kind == k }
            return hs.isEmpty ? nil : SideRoleSearchGroup(role: g.role, hits: hs, workspaceQuery: g.workspaceQuery)
        }
        let total = all.reduce(0) { $0 + $1.hits.count }
        let base = groups.count == 1 ? 20 : 5

        return VStack(spacing: 12) {
            if total == 0 {
                emptyState
            } else {
                summary(total: total, roleCount: all.count, counts: counts, active: active)
                ForEach(groups) { g in
                    groupCard(g, tokens: tokens, limit: shown[g.role.id] ?? base)
                }
                Text("點一筆直接打開；點職務名稱打開那個職務，只看符合的。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
            }
        }
        .padding(.top, 4)
        .onChange(of: query) { _, _ in shown = [:] }
    }

    // MARK: 上方：筆數＋類型膠囊

    private func summary(total: Int, roleCount: Int, counts: [SideRoleSearchHit.Kind: Int],
                         active: SideRoleSearchHit.Kind?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(roleCount > 1 ? "找到 \(total) 筆・\(roleCount) 個職務" : "找到 \(total) 筆")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("全部 \(total)", selected: active == nil) { kind = nil }
                    ForEach(SideRoleSearchHit.Kind.chipOrder) { k in
                        if let n = counts[k], n > 0 {
                            chip("\(k.label) \(n)", selected: active == k) {
                                kind = (active == k) ? nil : k
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func chip(_ text: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { action() }
        } label: {
            Text(text)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12).padding(.vertical, 6)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(selected ? Color.indigo : Color(.secondarySystemBackground), in: Capsule())
                .overlay(Capsule().stroke(Color.indigo.opacity(selected ? 0 : 0.18), lineWidth: 0.75))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: 一個職務一張卡

    private func groupCard(_ g: SideRoleSearchGroup, tokens: [String], limit: Int) -> some View {
        let role = g.role
        let visible = Array(g.hits.prefix(limit))
        let more = g.hits.count - visible.count
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                onOpen(SideRoleSearchOpen(id: "ws_\(role.id.uuidString)_q", roleId: role.id,
                                          target: .workspace(query: g.workspaceQuery)))
            } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        MarqueeText(SideRoleFormat.displayName(role))
                            .font(.subheadline.weight(.semibold))
                        Text(SideRoleFormat.subtitle(role))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .layoutPriority(1)
                    Spacer(minLength: 4)
                    if role.isActiveSideRole && role.hasSideRoleWorkspace {
                        badge("在任", color: .indigo)
                    } else if !role.hasSideRoleWorkspace {
                        badge("已停用", color: .secondary)
                    }
                    Text("\(g.hits.count) 筆")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background(Color.indigo.opacity(0.06))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("打開這個職務，只看符合的")

            ForEach(visible) { hit in
                Divider().padding(.leading, 14)
                Button {
                    onOpen(SideRoleSearchOpen.make(hit, store: lifeStore, workspaceQuery: g.workspaceQuery))
                } label: {
                    hitRow(hit, tokens: tokens)
                }
                .buttonStyle(.plain)
            }

            if more > 0 {
                Divider().padding(.leading, 14)
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        shown[role.id] = limit + 10
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                        Text("再顯示 \(min(10, more)) 筆（還有 \(more) 筆）")
                            .font(.caption.weight(.semibold))
                        Spacer()
                    }
                    .foregroundStyle(.indigo)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.04), radius: 6, x: 0, y: 2)
        .padding(.horizontal, 16)
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }

    private func hitRow(_ hit: SideRoleSearchHit, tokens: [String]) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                Circle().fill(hit.kind.color.opacity(0.14))
                Image(systemName: hit.done ? "checkmark.circle.fill" : hit.kind.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(hit.kind.color)
            }
            .frame(width: iconSize, height: iconSize)
            VStack(alignment: .leading, spacing: 3) {
                Text(SideRoleSearch.highlighted(hit.title, tokens: tokens))
                    .font(.subheadline)
                    .foregroundStyle(hit.done ? .secondary : .primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(hit.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let s = hit.snippet {
                    Text(SideRoleSearch.highlighted(s, tokens: tokens))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // MARK: 找不到

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 30))
                .foregroundStyle(.indigo.opacity(0.5))
            Text("找不到「\(query.trimmingCharacters(in: .whitespacesAndNewlines))」")
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 4) {
                Text("・空白分開好幾個字，要每個字都有才算，例如「尾牙 預算」")
                Text("・也能搜日期，例如 2025/3、3/15、3月")
                Text("・決議可以搜流水號，例如 #003")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 40)
        .frame(maxWidth: .infinity)
    }
}
