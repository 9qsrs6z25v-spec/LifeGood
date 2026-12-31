import SwiftUI
import UIKit

// MARK: - 完成準時度 UI（共用：部屬卡片 / 總覽 / 行事曆）

extension CompletionTiming {
    /// 標籤文字
    var label: String {
        switch self {
        case .ahead:   return "超前"
        case .onTime:  return "準時"
        case .overdue: return "逾期"
        }
    }
    /// 標籤顏色
    var color: Color {
        switch self {
        case .ahead:   return .green
        case .onTime:  return .blue
        case .overdue: return .red
        }
    }
    /// 標籤圖示
    var icon: String {
        switch self {
        case .ahead:   return "hare.fill"
        case .onTime:  return "checkmark.seal.fill"
        case .overdue: return "exclamationmark.triangle.fill"
        }
    }
}

/// 完成時間戳 + 準時度膠囊（打勾後顯示）。
/// completedAt 為 nil 時不顯示任何內容；due 為 nil 時只顯示時間戳、不判定準時度。
struct CompletionStamp: View {
    let completedAt: Date?
    let due: Date?

    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "M/d HH:mm"
        return f
    }()

    var body: some View {
        if let completedAt {
            let timing = completionTiming(completedAt: completedAt, due: due)
            HStack(spacing: 5) {
                HStack(spacing: 3) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 9))
                    Text("完成 \(Self.stampFormatter.string(from: completedAt))")
                }
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color(.tertiarySystemFill)).clipShape(Capsule())

                if let timing {
                    HStack(spacing: 3) {
                        Image(systemName: timing.icon).font(.system(size: 9))
                        Text(timing.label)
                    }
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(timing.color)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(timing.color.opacity(0.15)).clipShape(Capsule())
                }
            }
        }
    }
}

// MARK: - 逾期打勾的確認（共用：部屬卡片 / 總覽 / 行事曆）

/// [v25.389] 已經過了截止日才打勾時要問的那一句話。
///
/// 為什麼需要：有時候是自己太忙沒能當下按，但同仁其實是準時交的，
/// 照實押現在的時間會讓他白白背一個「逾期」，不公平。
struct LateCompletionRequest: Identifiable {
    let id = UUID()
    /// 顯示在對話框裡的項目名稱
    let title: String
    /// 截止時間
    let due: Date
    /// nil＝押現在（照實記逾期）；有值＝押這個時間（壓線，視為準時）
    let apply: (Date?) -> Void
}

/// 決定「這一下打勾要不要先問」的單一出入口。
///
/// 三種項目（任務／會議議程項目／報告）各一個方法，行為一致：
///   • 取消打勾、或根本不會被判逾期 → 直接切換，回傳 nil
///   • 會被判逾期 → 不動任何資料，回傳一個 request 讓畫面跳確認視窗
///
/// 打勾點散在部屬卡片、部屬總覽、我的行事曆共 12 處，判斷寫在這裡才不會
/// 12 份各自長歪。
enum LateCompletionGate {

    static func task(_ store: LifeStore, subordinateId: UUID,
                     task: SubordinateTask) -> LateCompletionRequest? {
        guard !task.isCompleted, wouldBeOverdue(due: task.dueDate), let due = task.dueDate else {
            store.toggleTaskCompletion(subordinateId: subordinateId, taskId: task.id)
            return nil
        }
        let name = task.topic.trimmingCharacters(in: .whitespaces)
        return LateCompletionRequest(title: name.isEmpty ? "這筆任務" : name, due: due) { stamp in
            store.toggleTaskCompletion(subordinateId: subordinateId, taskId: task.id,
                                       forcedCompletedAt: stamp)
        }
    }

    static func meetingItem(_ store: LifeStore, subordinateId: UUID, meetingId: UUID,
                            item: MeetingItem) -> LateCompletionRequest? {
        guard !item.isCompleted, wouldBeOverdue(due: item.dueDate), let due = item.dueDate else {
            store.toggleMeetingItemCompletion(subordinateId: subordinateId,
                                              meetingId: meetingId, itemId: item.id)
            return nil
        }
        let name = item.content.trimmingCharacters(in: .whitespacesAndNewlines)
        return LateCompletionRequest(title: name.isEmpty ? "這個議程項目" : name, due: due) { stamp in
            store.toggleMeetingItemCompletion(subordinateId: subordinateId, meetingId: meetingId,
                                              itemId: item.id, forcedCompletedAt: stamp)
        }
    }

    /// 報告沒有另外的截止欄位，它的「日期」就是該交的那一天
    static func report(_ store: LifeStore, subordinateId: UUID,
                       report: WeeklyReport) -> LateCompletionRequest? {
        guard !report.isCompleted, wouldBeOverdue(due: report.date) else {
            store.toggleWeeklyReportCompletion(subordinateId: subordinateId, reportId: report.id)
            return nil
        }
        let name = report.topic.trimmingCharacters(in: .whitespaces)
        return LateCompletionRequest(title: name.isEmpty ? "這份報告" : name, due: report.date) { stamp in
            store.toggleWeeklyReportCompletion(subordinateId: subordinateId, reportId: report.id,
                                               forcedCompletedAt: stamp)
        }
    }
}

extension View {
    /// 掛在畫面根層，配合 `@State var request: LateCompletionRequest?` 使用。
    func lateCompletionConfirm(_ request: Binding<LateCompletionRequest?>) -> some View {
        // titleVisibility 明寫 .visible：confirmationDialog 的預設是 .automatic，
        // 標題不保證會出現，而這裡的標題正是「為什麼會跳這個視窗」的答案
        confirmationDialog("已經超過截止時間", isPresented: Binding(
            get: { request.wrappedValue != nil },
            set: { if !$0 { request.wrappedValue = nil } }
        ), titleVisibility: .visible, presenting: request.wrappedValue) { req in
            Button("強制準時完成") {
                req.apply(onTimeCompletionStamp(due: req.due))
                request.wrappedValue = nil
            }
            Button("照實記錄逾期") {
                req.apply(nil)
                request.wrappedValue = nil
            }
            // 取消不呼叫 apply，所以什麼都不會被改到
            Button("取消", role: .cancel) { request.wrappedValue = nil }
        } message: { req in
            Text(LateCompletionRequest.message(req))
        }
    }
}

extension LateCompletionRequest {
    private static let dueFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "yyyy/M/d HH:mm"
        return f
    }()

    /// 對話框說明（在 ViewBuilder 外組好）
    static func message(_ req: LateCompletionRequest) -> String {
        "「\(req.title)」的截止時間是 " + dueFormatter.string(from: req.due) + "。\n"
            + "強制準時完成：把完成時間壓在截止的那一刻，算準時——自己太忙沒能當下按，"
            + "但事情本來就是準時做完的，用這個補回來。\n"
            + "照實記錄逾期：押上現在的時間，會標示為逾期。"
    }
}

// MARK: - 已完成項目收合卡（共用：部屬卡片 / 總覽 / 行事曆）

/// 已完成的單筆項目（報告 / 會議項目 / 任務）
struct CompletedEntry: Identifiable {
    enum Kind { case report, meeting, task
        var icon: String {
            switch self { case .report: return "doc.text.fill"; case .meeting: return "person.3.fill"; case .task: return "checklist" }
        }
        var color: Color {
            switch self { case .report: return .purple; case .meeting: return .indigo; case .task: return .cyan }
        }
        var label: String {
            switch self { case .report: return "報告"; case .meeting: return "會議"; case .task: return "任務" }
        }
    }
    let id: UUID
    let kind: Kind
    let title: String
    let subtitle: String?
    let completedAt: Date?
    let due: Date?
    /// [v25.671] 跨部屬的清單（我的行事曆、部屬總覽）寫是誰的；單一部屬的頁面不用填
    var who: String? = nil
    let onTap: () -> Void
}

/// [v25.443] 從部屬總覽／我的行事曆直接改「這一項要在哪一場、什麼時候談」。
///
/// 為什麼需要它：那兩個頁面上的會議條目只看得到**截止時間**（什麼時候要交），
/// 看不到也改不了**開會時間**（什麼時候談）。要改開會時間得點進整個會議編輯頁，
/// 在一堆欄位裡找到場次那一區——而排行程時最常做的就是「這件事往後挪一週」
/// 或「這件事不等例會了，另外找時間談」。
///
/// 兩個模式刻意分開，因為後果完全不同：
///   • 改這一場 → 整場會議（含同場其他議程項目）都跟著移動
///   • 另外加開 → 只有這一項搬到新的一場，其他項目留在原場次
struct MeetingSessionTimeSheet: View {
    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss

    let subordinateId: UUID
    let meetingId: UUID
    let itemId: UUID

    private enum Mode: String, CaseIterable, Identifiable {
        case move = "改這一場的時間"
        case extraSession = "另外加開一場"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .move
    @State private var date = Date()
    @State private var loaded = false

    private var meeting: SubordinateMeeting? {
        lifeStore.subordinates.first { $0.id == subordinateId }?
            .meetings.first { $0.id == meetingId }
    }
    private var context: SubordinateMeeting.ItemContext? {
        meeting?.itemContexts.first { $0.item.id == itemId }
    }

    private static let fmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "M/d (E) HH:mm"; return f
    }()

    var body: some View {
        NavigationStack {
            Form {
                if let context {
                    Section {
                        Text(context.item.content.isEmpty ? "未填內容" : context.item.content)
                            .font(.subheadline.weight(.medium))
                        LabeledContent("會議", value: meeting?.topic.isEmpty == false
                                       ? meeting!.topic : "未命名會議")
                        LabeledContent("目前開會時間",
                                       value: Self.fmt.string(from: context.sessionDate))
                        if let due = context.item.dueDate {
                            LabeledContent("項目截止", value: Self.fmt.string(from: due))
                        }
                        if context.isAdHoc {
                            badge("臨時加開的場次", color: .indigo)
                        }
                        if context.isCancelled {
                            badge("這一場已取消", color: .red)
                        }
                    } header: {
                        Text("這一項")
                    }

                    Section {
                        Picker("", selection: $mode) {
                            ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        DatePicker("時間", selection: $date)
                            .datePickerStyle(.compact)
                        if mode == .move, context.isRescheduled, let oid = context.occurrenceId {
                            Button("恢復原定時間") {
                                lifeStore.restoreMeetingSessionDate(
                                    subordinateId: subordinateId, meetingId: meetingId,
                                    occurrenceId: oid)
                                dismiss()
                            }
                            .font(.subheadline)
                        }
                    } header: {
                        Text(mode == .move ? "改到什麼時候" : "加開在什麼時候")
                    } footer: {
                        Text(modeFooter(context))
                    }
                } else {
                    Text("找不到這一項，可能已經被刪掉了。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("開會時間")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("儲存") { save() }.bold().disabled(context == nil)
                }
            }
            .onAppear {
                guard !loaded, let context else { return }
                loaded = true
                date = context.sessionDate
            }
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
    }

    /// 字串在 ViewBuilder 外組好
    private func modeFooter(_ context: SubordinateMeeting.ItemContext) -> String {
        switch mode {
        case .move:
            let others = sameSessionItemCount(context) - 1
            var s = "整場會議移動到新的時間。"
            if others > 0 {
                s += "同一場還有 \(others) 項議程，會一起跟著移動。"
            }
            if context.occurrenceId != nil && !context.isAdHoc {
                s += "原定時間會留著，之後可以恢復。"
            }
            return s
        case .extraSession:
            return "為這一項另外開一場，並把它搬過去；同一場的其他議程項目留在原本的時間。"
                + "新的一場會標成「臨時」。"
        }
    }

    private func sameSessionItemCount(_ context: SubordinateMeeting.ItemContext) -> Int {
        guard let meeting else { return 1 }
        return meeting.itemContexts.filter { $0.occurrenceId == context.occurrenceId }.count
    }

    private func save() {
        guard let context else { return }
        switch mode {
        case .move:
            lifeStore.setMeetingSessionDate(subordinateId: subordinateId, meetingId: meetingId,
                                            occurrenceId: context.occurrenceId, to: date)
        case .extraSession:
            lifeStore.conveneExtraMeetingSession(subordinateId: subordinateId,
                                                 meetingId: meetingId,
                                                 itemId: itemId, at: date)
        }
        dismiss()
    }
}

/// 已完成項目收合卡：可展開 / 收合，列出報告 / 會議 / 任務的完成項目 + 完成時間戳。
/// [v25.671] 使用者 12/11：「已完成 3 百多筆展開會 lag」——以前一展開就一次畫出全部（每一列還有跑馬燈）。
/// 改成照完成的月份分組（共用的 ItemRow 摺疊，同公司組織的「重大決議 N 項」）：展開只畫月份那幾列，
/// 點開哪個月才畫那個月的
/// [v25.675] 使用者 12/11：「已完成的右上角給我勾選，勾月份、周別就可以月份展開、再用周別展開，最多到年摺疊（Y2026、M601、W602）」——
/// 展開後標題列下面靠右〔年〕〔月〕〔週〕，照勾的層級一層層收起來（ItemRowTemplate 的 TimeFoldList；部屬卡片、我的行事曆、
/// 部屬總覽三個地方都是這張卡，勾選共用、只存這台）。點開哪一組才畫下一層，最底層照舊是〔已完成 N 項 ›〕
struct CompletedCollapsibleCard: View {
    let entries: [CompletedEntry]
    @Binding var expanded: Bool
    var title: String = "已完成"

    private static let stampFmt: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "M/d HH:mm"
        return f
    }()
    private static let dayFmt: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "M/d"
        return f
    }()

    private static func isLate(_ e: CompletedEntry) -> Bool {
        completionTiming(completedAt: e.completedAt, due: e.due) == .overdue
    }

    /// 照完成時間分層（沒有完成時間的放最後一組「沒有完成時間」）；每一筆收在最底層那一組，點開那一組才做
    private var foldEntries: [TimeFoldEntry] {
        entries.map { e in
            TimeFoldEntry(id: e.id.uuidString, date: e.completedAt, line: { line(e) },
                          late: Self.isLate(e), kind: e.kind.label)
        }
    }

    /// 最底層那一組的膠囊：幾筆、各類幾筆、逾期幾筆
    private func chips(_ list: [TimeFoldEntry]) -> [ItemChip] {
        var out = [ItemChip(id: "n", text: "\(list.count) 筆", color: .green)]
        for kind in [CompletedEntry.Kind.task, .report, .meeting] {
            let n = list.filter { $0.kind == kind.label }.count
            if n > 0 { out.append(ItemChip(id: "k-\(kind.label)", text: "\(kind.label) \(n)", color: kind.color)) }
        }
        let late = list.filter(\.late).count
        if late > 0 { out.append(ItemChip(id: "late", text: "逾期 \(late)", color: .red)) }
        return out
    }

    /// 收在最底層的一筆：標題前面寫類別，右邊寫誰的、完成日、有沒有逾期；點標題看完成時間、目標時間
    private func line(_ e: CompletedEntry) -> ItemDisclosure {
        var meta: [String] = []
        if let who = e.who, !who.isEmpty { meta.append(who) }
        if let done = e.completedAt { meta.append(Self.dayFmt.string(from: done)) }
        if Self.isLate(e) { meta.append("逾期") }
        var body: [String] = []
        if let sub = e.subtitle, !sub.isEmpty { body.append(sub) }
        if let done = e.completedAt {
            var s = "完成 " + Self.stampFmt.string(from: done)
            if let t = completionTiming(completedAt: done, due: e.due) { s += "（\(t.label)）" }
            body.append(s)
        }
        if let due = e.due { body.append("目標 " + Self.stampFmt.string(from: due)) }
        return ItemDisclosure(id: e.id.uuidString,
                              badge: e.kind.label,
                              title: e.title.isEmpty ? "未命名\(e.kind.label)" : e.title,
                              meta: meta.isEmpty ? nil : meta.joined(separator: "・"),
                              body: body.joined(separator: "\n"),
                              actionLabel: "打開這一項",
                              action: e.onTap)
    }

    var body: some View {
        if entries.isEmpty {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: 0) {
                // 標題列：整列點了展開／收起（同 25.671）
                Button {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { expanded.toggle() }
                } label: {
                    HStack(spacing: 10) {
                        Capsule()
                            .fill(LinearGradient(colors: [.green, .green.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                            .frame(width: 4, height: 18)
                        ZStack {
                            Circle()
                                .fill(LinearGradient(colors: [Color.green.opacity(0.20), Color.green.opacity(0.08)],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 28, height: 28)
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.green)
                        }
                        Text(title).font(.subheadline.weight(.bold)).foregroundStyle(.primary)
                        Spacer()
                        Text("\(entries.count) 筆")
                            .font(.caption2.weight(.semibold)).foregroundStyle(.green)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color.green.opacity(0.10)).clipShape(Capsule())
                            .overlay(Capsule().stroke(Color.green.opacity(0.22), lineWidth: 0.75))
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14).padding(.top, 13).padding(.bottom, expanded ? 9 : 13)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if expanded {
                    // [v25.675] 右上〔年〕〔月〕〔週〕：放在標題列下面靠右（三張卡、各種字級都同一個位置，不會擠掉標題）
                    HStack {
                        Spacer(minLength: 0)
                        TimeFoldLevelPicker(tint: .green)
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 6)
                    TimeFoldList(entries: foldEntries, newestFirst: true, noDateTitle: "沒有完成時間",
                                 disclosureLabel: title, color: .green, chips: chips)
                        .padding(.bottom, 6)
                }
            }
            .background(Color(.systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        }
    }
}

// MARK: - 美化紀錄（SubordinateDetailView）
// [2026-06] 本次美化方向：
//   1. headerCard：升級為藍色漸層英雄卡片，含縮寫頭像圓、姓名大字、
//      職等/部門白色膠囊徽章、入職日期 + spring 進場動畫（headerAppeared）；
//      statBadge 改為分隔線 KPI 橫列（白底半透明背景 + 計數大字），
//      對齊 SubordinateView.summaryStatsBar 設計語言
//   2. sectionHeader：升級為「漸層 Capsule 左側條 + 30pt 漸層圖示圓 +
//      .subheadline.weight(.bold) 標題 + 計數膠囊徽章」，
//      對齊 LifeOverviewView / CareerView section header 規格
//   3. recordRow：圖示從裸 `.caption` 升級為 36pt 漸層圓（含陰影），
//      所有標籤從 RoundedRectangle(cornerRadius:3) 改為 Capsule，
//      加入日期膠囊徽章，對齊 ExpenseRow / IncomeView.incomeRow 規格
//   4. meetingSection 列：圖示升級為 36pt 漸層圓，時長膠囊改 Capsule，
//      對齊 recordRow 規格；列間加 Divider 視覺分隔
//   5. taskSection 列：截止日標籤改 Capsule，列間加 Divider
//   6. emptyHint：從純文字升級為 40pt 圖示圓 + 文字，
//      對齊 SubordinateOverviewView.emptyHint 視覺規格
//   7. 所有 section 容器：加 shadow + 極細 overlay 邊框，
//      提升深色模式下的邊界感，對齊 OverviewView.categoryBreakdownSection
// [2026-06 v2] Tab 切換器升級：
//   8. detailTab Picker(.segmented) → @Namespace + matchedGeometryEffect 自訂彩色 Capsule Pill，
//      日常→藍色（person.2.fill）、評分系統→橘色（star.fill），
//      對齊 RealEstateDetailView.tabPicker / ChildDetailView.detailTab 設計規格；
//      Tab 切換時加 spring(response:0.3, dampingFraction:0.72) 動畫
//   9. tabSectionsAppeared：Tab 切換時重置進場動畫旗標並重播，
//      區塊以 opacity+Y offset stagger 進場，對齊 CareerView.milestoneListSection 規格
// [2026-06 v3] 英雄卡 + 圖示圓精修：
//  10. headerCard 背景：補第三顆散景圓（55pt, white.opacity(0.06), blur 8, offset(30,28)）
//      + 玻璃光澤高光覆層（LinearGradient [.white.opacity(0.18), .clear] top→center），
//      對齊 SubordinateOverviewView v2 / ChildDetailView v2 三圓散景 + 玻璃光澤規格。
//  11. headerCard shadow：從單層 black.opacity(0.42) 升級為雙層
//      （藍色主光暈 opacity 0.42 + 黑底基礎 0.09），提升立體感，
//      對齊 SubordinateOverviewView v3 / MyCalendarView.calendarHeroCard 雙層 shadow 規格。
//  12. joinDate 入職日期列：從裸 caption2 文字升級為 tertiarySystemFill 底色 Capsule 徽章
//      + calendar.badge.clock 圖示，對齊 CareerView.careerRow / OverviewView.recentRow 日期膠囊規格。
//  13. recordRow 圖示圓：補 Circle().stroke(color.opacity(0.22), lineWidth: 1.0)，
//      對齊 ChildDetailView v2 / SpouseResumeView v2 的 36pt 圓形邊框規格。
//  14. recordRow 假別/嚴重度膠囊：補 Capsule().stroke(color.opacity(0.22), lineWidth: 0.6)，
//      對齊 taskSection 截止日膠囊 / SubordinateOverviewView v2 彩色膠囊細邊框規格。
//  15. meetingSection 圖示圓：補 Circle().stroke(Color.indigo.opacity(0.22), lineWidth: 1.0)，
//      統一 meetingSection / recordSection 圖示圓邊框語言。

struct SubordinateDetailView: View {
    @EnvironmentObject var lifeStore: LifeStore
    @EnvironmentObject var subscription: SubscriptionManager
    @Environment(\.dismiss) private var dismiss

    let subordinateId: UUID
    /// [v25.674] 看哪一年的分數（跟部屬列表、人才矩陣同一個選擇；看板上可以換）
    @ObservedObject private var scoreYear = ScoreYearStore.shared
    @State private var showEdit = false
    @State private var showPromotion = false   // 升職表單
    @State private var showBirthdayReminder = false   // 生日提醒設定（看板鈴鐺）
    @State private var showPerformance = false   // [v25.348] 績效互評票
    @State private var showOneOnOne = false   // [v25.705] 這位同仁每一年的 One on One
    /// [v25.389] 逾期才打勾時跳出來問「要不要算壓線準時」的請求（見 LateCompletionGate）
    @State private var lateRequest: LateCompletionRequest?

    /// 生日徽章的月/日顯示
    static let birthdayFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW"); f.dateFormat = "M/d"; return f
    }()

    /// [v25.546] 年資（入職日到今天，年、小數一位）：「3.2」。無條件捨去到 0.1 年，不會多報；
    /// 沒填入職日、或入職日在未來（還沒報到）回 nil。用西曆算天數，手機設民國曆也一樣
    static func seniorityYears(from join: Date?, now: Date = Date()) -> String? {
        guard let join else { return nil }
        let cal = Calendar(identifier: .gregorian)
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: join), to: cal.startOfDay(for: now)).day ?? 0
        guard days >= 0 else { return nil }
        let tenths = (Double(days) / 365.2425 * 10).rounded(.down)
        return String(format: "%.1f", tenths / 10)
    }

    /// [v25.546] 姓名接上年資：「黃義超，3.2年資歷」（使用者指定的寫法）；沒有入職日就只寫姓名。
    /// [v25.549] 部屬列表的名字也用這一支，兩邊寫法一定一樣
    static func nameWithSeniority(_ name: String, joinDate: Date?, now: Date = Date()) -> String {
        guard !name.isEmpty, let years = seniorityYears(from: joinDate, now: now) else { return name }
        return "\(name)，\(years)年資歷"
    }

    /// [v25.546] 看板的姓名接上年資
    private var headerNameText: String {
        Self.nameWithSeniority(subordinate.name, joinDate: subordinate.joinDate)
    }
    @State private var showCompleted = false
    @State private var previewItem: SubordinateItemRef?
    @State private var addingType: SubordinateRecordType?
    @State private var editingRecord: SubordinateRecord?
    @State private var addingMeeting = false
    @State private var editingMeeting: SubordinateMeeting?
    @State private var addingTask = false
    @State private var editingTask: SubordinateTask?
    /// 任務清單暫時篩選：點機台膠囊只看該機台的警報任務、點系統別膠囊只看該系統（可疊加）
    @State private var taskFilterEquipmentId: UUID?
    @State private var taskFilterSystem: String?
    @State private var addingReport = false
    @State private var editingReport: WeeklyReport?
    @State private var showPremiumAlert = false
    @State private var shareItem: CardSharePayload?
    /// [v25.374] 匯出排名票失敗的說明（沒有票／出圖失敗）
    @State private var ballotExportError: String?
    /// [v25.375] 匯出排名票前的確認：這張圖等於公開他把誰排在後面
    @State private var confirmBallotExport = false
    /// [v25.588 部屬匯出] 「…」▸〔部屬卡片…〕〔匯出文字…〕→ 選項頁（先選再出）
    @State private var exportRequest: SubExportRequest?
    /// [v25.590 轉組織 v1a-1] 「…」〔轉組織〕→ 精靈；提示列〔看〕、接手那一區、歷程那一列 → 交接單頁
    ///（兩個 sheet 在 OrgMoveCardParts.swift 的 orgMoveCardSheets。要退回這一件：刪這兩行與用到的地方）
    @State private var orgMoveWizard: OrgMoveWizardRequest?
    @State private var orgMoveSheet: OrgMoveSheetRequest?
    /// [v25.593 轉組織 v2] 已轉出的卡片：「…」與最上面灰條〔回到我的部屬〕、「…」〔真的刪除…〕要問的那一框
    ///（框在 OrgMoveCardParts.swift 的 .subArchivedAsk。要退回這一件：刪這一行與用到的地方）
    @State private var archivedAsk: SubArchivedAsk?

    // 進場動畫旗標
    @State private var headerAppeared = false
    // Tab 區塊進場旗標：切換 Tab 時重置並重播
    @State private var tabSectionsAppeared = false
    /// tabSectionsAppeared 重播延遲任務：50ms 內快速切換 Tab 會疊出多個 asyncAfter，
    /// 較舊的一個可能在較新的已把旗標設回 true 之後才觸發，動畫倒退造成閃爍；
    /// 改用可取消的 Task（比照 MainTabView.micEnterTask 既有寫法），切換時先取消前一個再排新的。
    @State private var tabSectionsAppearTask: Task<Void, Never>?

    // [v25.599 職能雷達 v1a-1] 多一顆〔職能〕（順序＝分頁順序：主動性｜潛力性｜職能｜執掌；judge §4.1）。要退回這一件：刪 case skill
    enum DetailTab: String, CaseIterable { case daily = "主動性"; case rating = "潛力性"; case skill = "職能"; case duty = "執掌" }
    @State private var detailTab: DetailTab = .daily
    /// [v25.599 職能雷達 v1a-1] 分頁列：iPad（regular）才放①四顆都有徽章那一種。要退回這一件：刪這一行
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// 兼任職務：檢視中的職務（點卡片開該職務的管理頁）
    @State private var viewingSideRole: LifeMilestone?
    /// 「加入兼任職務」挑選面板
    @State private var showJoinSideRole = false
    // matchedGeometryEffect：Tab 指示器平滑滑動（對齊 RealEstateDetailView / ChildDetailView 規格）
    @Namespace private var tabNamespace

    init(subordinate: Subordinate) { self.subordinateId = subordinate.id }

    private var subordinate: Subordinate {
        lifeStore.subordinates.first(where: { $0.id == subordinateId }) ?? Subordinate(name: "")
    }

    private var gradeTitleText: String {
        if let gt = lifeStore.gradeTitles.first(where: { $0.id == subordinate.gradeTitleId }) {
            return "\(gt.grade) — \(gt.title)"
        }
        return subordinate.jobTitle
    }

    private var departmentText: String {
        if let dept = lifeStore.departments.first(where: { $0.id == subordinate.departmentId }) {
            return dept.code.isEmpty ? dept.name : "\(dept.code) \(dept.name)"
        }
        return subordinate.department
    }

    var body: some View {
        // mentionedItems 會對「全部部屬」的 tasks/meetings/reports 做一次全量標註掃描，
        // 整頁需要用到好幾次（mentionedSection 等），
        // 這裡只算一次快取供全部呼叫點共用，避免同一次 render 重複掃描。
        //（[v25.674] 看板上的「被標註」改看 sctx 那一年的，跟主動性分數同一個數）
        let mentionedItemsCache = mentionedItems
        // [v25.674] 這一年的分數（被標註、兼任待辦、議程項目也只數這一年的；跟部屬列表同一套，一個 body 只算一次）
        let sctx = lifeStore.makeScoreContext(year: scoreYear.year)
        return NavigationStack {
            AnyView(ScrollView {
                VStack(spacing: 16) {
                    // [v25.593 轉組織 v2] 已轉出：看板上方灰條＋〔回到我的部屬〕（在職的不佔位；OrgMoveCardParts.swift）。要退回這一件：刪這一行
                    SubArchivedBanner(personId: subordinateId, onReturn: askReturnToMine)
                    AnyView(headerCard(sctx: sctx))

                    // [v25.590 轉組織 v1a-1] 看板下提示列（原人、接手的人；沒事不佔位，judge §4.7）。要退回這一件：刪這一行
                    OrgMoveHintBars(personId: subordinateId, onOpen: openOrgMoveSheet)

                    // 自訂 Capsule Pill Tab 切換器（matchedGeometryEffect 讓指示器平滑滑動）
                    // [v25.599 職能雷達 v1a-1] 四顆放不下：整段搬到 tabBar（ViewThatFits 三種寬度，judge §4.2）。
                    // 要退回這一件：把 tabBar／tabRow／tabButton／selectTab 的內容搬回這裡、刪這一行
                    AnyView(tabBar(sctx: sctx))

                    if detailTab == .daily {
                        // [v25.590 轉組織 v1a-1] 「從王小明接手（4）・11/2」（還在交接中才有，judge §4.6）。要退回這一件：刪這一行
                        // [v25.591 轉組織 v1a-2] 會議、議程那一列點了開那場會議（onOpenMeeting）。要退回這一件：刪 onOpenMeeting 那個參數
                        OrgMoveReceivedCard(personId: subordinateId, onOpenMove: openOrgMoveSheet,
                                            onOpenTask: openTaskPreview, onOpenReport: openReportPreview,
                                            onOpenMeeting: openMeetingPreview)
                        AnyView(weeklyReportSection)
                            .opacity(tabSectionsAppeared ? 1 : 0)
                            .offset(y: tabSectionsAppeared ? 0 : 14)
                            .animation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.00), value: tabSectionsAppeared)
                        AnyView(meetingSection)
                            .opacity(tabSectionsAppeared ? 1 : 0)
                            .offset(y: tabSectionsAppeared ? 0 : 14)
                            .animation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.03), value: tabSectionsAppeared)
                        AnyView(taskSection)
                            .opacity(tabSectionsAppeared ? 1 : 0)
                            .offset(y: tabSectionsAppeared ? 0 : 14)
                            .animation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.05), value: tabSectionsAppeared)
                        AnyView(mentionedSection(mentionedItemsCache))
                            .opacity(tabSectionsAppeared ? 1 : 0)
                            .offset(y: tabSectionsAppeared ? 0 : 14)
                            .animation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.07), value: tabSectionsAppeared)
                        AnyView(sideRoleSection)
                            .opacity(tabSectionsAppeared ? 1 : 0)
                            .offset(y: tabSectionsAppeared ? 0 : 14)
                            .animation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.09), value: tabSectionsAppeared)
                        AnyView(recordSection(.leave))
                            .opacity(tabSectionsAppeared ? 1 : 0)
                            .offset(y: tabSectionsAppeared ? 0 : 14)
                            .animation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.10), value: tabSectionsAppeared)
                        AnyView(completedSection)
                            .opacity(tabSectionsAppeared ? 1 : 0)
                            .offset(y: tabSectionsAppeared ? 0 : 14)
                            .animation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.13), value: tabSectionsAppeared)
                    } else if detailTab == .duty {
                        SubordinateEquipmentSection(subordinateId: subordinateId)
                            .opacity(tabSectionsAppeared ? 1 : 0)
                            .offset(y: tabSectionsAppeared ? 0 : 14)
                            .animation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.00), value: tabSectionsAppeared)
                        SubordinateEquipmentTimelineSection(subordinateId: subordinateId)
                            .opacity(tabSectionsAppeared ? 1 : 0)
                            .offset(y: tabSectionsAppeared ? 0 : 14)
                            .animation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.05), value: tabSectionsAppeared)
                    } else if detailTab == .rating {
                        // [v25.599 職能雷達 v1a-1] 原本是最後的 else（編譯器抓不到），改成明寫 .rating；內容一字不改
                        AnyView(promotionSection)
                            .opacity(tabSectionsAppeared ? 1 : 0)
                            .offset(y: tabSectionsAppeared ? 0 : 14)
                            .animation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.00), value: tabSectionsAppeared)
                        AnyView(proConSection)
                            .opacity(tabSectionsAppeared ? 1 : 0)
                            .offset(y: tabSectionsAppeared ? 0 : 14)
                            .animation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.00), value: tabSectionsAppeared)
                        AnyView(recordSection(.achievement))
                            .opacity(tabSectionsAppeared ? 1 : 0)
                            .offset(y: tabSectionsAppeared ? 0 : 14)
                            .animation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.05), value: tabSectionsAppeared)
                        AnyView(recordSection(.improvement))
                            .opacity(tabSectionsAppeared ? 1 : 0)
                            .offset(y: tabSectionsAppeared ? 0 : 14)
                            .animation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.10), value: tabSectionsAppeared)
                        AnyView(recordSection(.fault))
                            .opacity(tabSectionsAppeared ? 1 : 0)
                            .offset(y: tabSectionsAppeared ? 0 : 14)
                            .animation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.15), value: tabSectionsAppeared)
                        AnyView(recordSection(.missOperation))
                            .opacity(tabSectionsAppeared ? 1 : 0)
                            .offset(y: tabSectionsAppeared ? 0 : 14)
                            .animation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.20), value: tabSectionsAppeared)
                    } else {
                        // [v25.599 職能雷達 v1a-1] 〔職能〕分頁（SubordinateCompetencyTab.swift）。要退回這一件：刪這一個 else 區塊
                        competencyTabContent
                    }
                }
                .padding(.vertical)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("部屬卡片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("關閉") { dismiss() } }
                // [v25.370] 原本是「分享／排名／升職／編輯」四顆並排，
                // 連同左邊的「關閉」把標題擠成「部屬...」。全部收進一顆溢出選單，
                // 標題才有位置完整顯示。
                ToolbarItem(placement: .topBarTrailing) {
                    // [v25.593 轉組織 v2] 選單內容搬到 cardMenuItems（已轉出只剩〔匯出〕〔回到我的部屬〕〔真的刪除…〕；在職照舊）。
                    // 要退回這一件：把 activeMenuItems、exportMenuItems 的內容搬回這個 Menu，刪 cardMenuItems／archivedMenuItems
                    Menu {
                        cardMenuItems
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(item: $shareItem) { item in ShareSheet(items: item.items).appStores() }
            // [v25.588 部屬匯出] 選項頁（提醒、產圖、分享面板都在選項頁裡，sheet 疊 sheet）
            .sheet(item: $exportRequest) { req in
                SubordinateExportSheet(subordinateId: subordinateId, initialFormat: req.format,
                                       mentioned: mentionedItemsCache)
                    .appStores()
            }
            // [v25.375] 這張圖會寫出這位同仁把每個人排第幾名，傳出去就收不回來了
            .alert("要匯出排名票嗎？", isPresented: $confirmBallotExport) {
                Button("取消", role: .cancel) {}
                Button("匯出") { exportBallotJPG() }
            } message: {
                Text(Self.ballotExportWarning)
            }
            // [v25.374] 匯出排名票的失敗說明
            .alert("匯出圖片", isPresented: Binding(
                get: { ballotExportError != nil },
                set: { if !$0 { ballotExportError = nil } }
            )) {
                Button("好") { ballotExportError = nil }
            } message: {
                Text(ballotExportError ?? "")
            }
            .sheet(isPresented: $showPromotion) { PromotionSheet(subordinateId: subordinateId).appStores() }
            // [v25.590 轉組織 v1a-1] 精靈、交接單頁兩個 .sheet(item:)＋.appStores()（包在 OrgMoveCardParts.swift）
            .orgMoveCardSheets(wizard: $orgMoveWizard, sheet: $orgMoveSheet)
            // [v25.593 轉組織 v2] 已轉出〔回到我的部屬〕〔真的刪除…〕那一框（OrgMoveCardParts.swift）。要退回這一件：刪這一行
            .subArchivedAsk($archivedAsk, onReturn: confirmReturnToMine, onDelete: confirmHardDelete))
            .sheet(item: $viewingSideRole) { role in
                // 不給跳回部屬明細：我們就是從那裡進來的，會無限疊 sheet
                SideRoleWorkspaceView(roleId: role.id, allowSubordinateJump: false)
                    .appStores()
            }
            .sheet(isPresented: $showJoinSideRole) {
                NavigationStack {
                    SideRoleJoinPicker(personId: subordinateId, personName: subordinate.name)
                }
                .appStores()
            }
            .sheet(isPresented: $showEdit) { AddSubordinateView(editing: subordinate).appStores() }
            .sheet(isPresented: $showBirthdayReminder) {
                BirthdayReminderSheet(subordinateId: subordinateId)
                    .appStores()
            }
            .sheet(isPresented: $showPerformance) {
                PerformanceBallotView(raterId: subordinateId)
                    .appStores()
            }
            // [v25.705] 這位同仁每一年的 One on One（OneOnOneViews.swift）
            .sheet(isPresented: $showOneOnOne) {
                OneOnOnePersonSheet(subordinateId: subordinateId)
                    .appStores()
            }
            .premiumLockAlert(isPresented: $showPremiumAlert)
            .lateCompletionConfirm($lateRequest)
            .sheet(item: $addingType) { type in
                RecordEditorSheet(subordinateId: subordinateId, type: type, editing: nil)
                    .appStores()
            }
            .sheet(item: $editingRecord) { rec in
                RecordEditorSheet(subordinateId: subordinateId, type: rec.type, editing: rec)
                    .appStores()
            }
            .sheet(isPresented: $addingMeeting) {
                MeetingEditorSheet(subordinateId: subordinateId, editing: nil)
                    .appStores()
            }
            .sheet(item: $editingMeeting) { m in
                MeetingEditorSheet(subordinateId: subordinateId, editing: m)
                    .appStores()
            }
            .sheet(isPresented: $addingReport) {
                WeeklyReportEditorSheet(subordinateId: subordinateId, editing: nil)
                    .appStores()
            }
            .sheet(item: $editingReport) { r in
                WeeklyReportEditorSheet(subordinateId: subordinateId, editing: r)
                    .appStores()
            }
            .sheet(isPresented: $addingTask) {
                TaskEditorSheet(subordinateId: subordinateId, editing: nil)
                    .appStores()
            }
            .sheet(item: $editingTask) { t in
                TaskEditorSheet(subordinateId: subordinateId, editing: t)
                    .appStores()
            }
            .sheet(item: $previewItem) { ref in
                SubordinateItemCard(ref: ref)
                    .appStores()
            }
        }
    }

    // MARK: - 英雄頭部卡片

    // [v25.674] 原本的 itemCredit（議程項目完成數）、sideRoleStat（兼任待辦完成數）只給分數用：
    // 改成 body 算好一次的 sctx（LifeStore.makeScoreContext(year:)，只數那一年的），跟部屬列表、人才矩陣同一套

    /// forExport：[v25.588] 匯出改用 SubordinateExportImage 的出圖專用看板，這個參數暫時沒人用
    /// （原本給舊的卡片出圖用：靜態圖跑馬燈捲不動，姓名維持原本的縮字）。
    private func headerCard(sctx: LifeStore.ScoreContext, forExport: Bool = false) -> some View {
        let initials = String(subordinate.name.prefix(2))
        // 一次計算所有類型計數，避免 KPI 橫列 5 個 statBadge 各自 O(n) 掃描 records
        // [v25.674] 分數下面兩列也只數 sctx.year 那一年的（不然 2027 年的分數下面還掛著 2026 年的缺點、Miss，像是沒重新算）。
        // 歸年方式跟分數同一套（ScoreYear）；下面的分頁清單照舊列全部
        let y = sctx.year
        let recordCounts = subordinate.records.reduce(into: [SubordinateRecordType: Int]()) {
            if ScoreYear.contains($1.date, y) { $0[$1.type, default: 0] += 1 }
        }
        let reportCount = subordinate.weeklyReports.filter { ScoreYear.contains(ScoreYear.reportDate($0), y) }.count
        let meetingCount = sctx.held[subordinate.id] ?? subordinate.meetings.filter { $0.heldIn(year: y) }.count
        let taskCount = subordinate.tasks.filter { ScoreYear.contains(ScoreYear.scoreDate($0), y) }.count
        return VStack(spacing: 0) {
            // 頂部：縮寫頭像 + 姓名 + 職等/部門膠囊
            HStack(alignment: .center, spacing: 14) {
                // 縮寫頭像圓（白色半透明底）
                ZStack {
                    Circle()
                        .fill(.white.opacity(0.25))
                        .frame(width: 54, height: 54)
                    Circle()
                        .stroke(.white.opacity(0.40), lineWidth: 1.5)
                        .frame(width: 54, height: 54)
                    Text(initials)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 6) {
                    // [v25.520] 姓名過長改跑馬燈（原本縮到 0.8 倍再切成「…」）。
                    // 匯出圖維持原本的縮字：靜態圖只畫一格，跑馬燈只會是一行「…」。
                    if forExport {
                        Text(headerNameText)
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    } else {
                        MarqueeText(headerNameText)
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                    }

                    // 職等 + 部門膠囊
                    HStack(spacing: 5) {
                        // [v25.593 轉組織 v2] 已轉出：最前面一顆灰膠囊「已轉出」（在職的不畫；OrgMoveCardParts.swift）。要退回這一件：刪這一行
                        SubArchivedHeroChip(archived: isArchivedCard)
                        if !gradeTitleText.isEmpty {
                            Text(gradeTitleText)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(.white.opacity(0.22))
                                .clipShape(Capsule())
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        if !departmentText.isEmpty {
                            Text(departmentText)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.white.opacity(0.88))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(.white.opacity(0.14))
                                .clipShape(Capsule())
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                }
                Spacer(minLength: 0)
            }

            // [v3] 入職日期 Capsule 徽章（對齊 CareerView / OverviewView.recentRow 規格）
            // [v25.275] 同一列補上生日＋星座徽章（入職右邊）與生日提醒鈴鐺（最右）
            if subordinate.joinDate != nil || subordinate.birthday != nil {
                HStack(spacing: 6) {
                    if let jd = subordinate.joinDate {
                        HStack(spacing: 4) {
                            Image(systemName: "calendar.badge.clock")
                                .font(.system(size: 9))
                            Text("入職 \(formatDate(jd))")
                                .font(.caption2.weight(.medium))
                        }
                        .foregroundStyle(.white.opacity(0.88))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(.white.opacity(0.16))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 0.6))
                    }
                    if let bd = subordinate.birthday {
                        HStack(spacing: 4) {
                            Image(systemName: "birthday.cake.fill")
                                .font(.system(size: 9))
                            Text("\(Self.birthdayFmt.string(from: bd))・\(zodiacSign(for: bd))")
                                .font(.caption2.weight(.medium))
                        }
                        .foregroundStyle(.white.opacity(0.88))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(.white.opacity(0.16))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 0.6))
                    }
                    Spacer()
                    if subordinate.birthday != nil {
                        // 生日提醒鈴鐺：已建立提醒時亮黃色
                        Button { showBirthdayReminder = true } label: {
                            Image(systemName: subordinate.birthdayEventId != nil ? "bell.fill" : "bell")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(subordinate.birthdayEventId != nil
                                                 ? Color.yellow : Color.white.opacity(0.88))
                                .padding(6)
                                .background(.white.opacity(0.16), in: Circle())
                                .overlay(Circle().stroke(.white.opacity(0.25), lineWidth: 0.6))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 10)
            }

            // 分數看板：主動性 / 潛力性 / 綜合
            // [v25.674] 只算 sctx.year 那一年（每年 1/1 重新算）；右上「評分 2026 年 ▾」可以換年
            HStack {
                Spacer(minLength: 0)
                ScoreYearMenu(years: ScoreYear.years(in: [subordinate]), onHero: true)
            }
            .padding(.top, 12)
            HStack(spacing: 0) {
                HeroKpiCell(label: "主動性", value: "\(sctx.proactivity(subordinate))",
                            icon: "bolt.fill")
                HeroKpiDivider()
                HeroKpiCell(label: "潛力性", value: "\(sctx.potential(subordinate))",
                            icon: "arrow.up.right.circle.fill")
                HeroKpiDivider()
                HeroKpiCell(label: "綜合", value: "\(sctx.overall(subordinate))",
                            icon: "star.fill")
            }
            .padding(.vertical, 10)
            .background(.white.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.18), lineWidth: 0.75))
            .padding(.top, 6)

            // 分隔線
            Rectangle()
                .fill(.white.opacity(0.20))
                .frame(height: 0.5)
                .padding(.vertical, 14)

            // [v25.674] 下面兩列只數這一年的（下面的分頁清單照舊列全部）
            HStack {
                Spacer(minLength: 0)
                Text(String(y) + " 年的筆數")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .padding(.bottom, 4)

            // KPI 橫列：優點 / 缺點 / 成就 / Miss / 請假
            HStack(spacing: 0) {
                HeroKpiCell(label: "優點", value: "\(recordCounts[.pro] ?? 0)",
                            icon: "hand.thumbsup.fill")
                HeroKpiDivider()
                HeroKpiCell(label: "缺點", value: "\(recordCounts[.con] ?? 0)",
                            icon: "hand.thumbsdown.fill")
                HeroKpiDivider()
                HeroKpiCell(label: "成就", value: "\(recordCounts[.achievement] ?? 0)",
                            icon: "trophy.fill")
                HeroKpiDivider()
                HeroKpiCell(label: "Miss", value: "\(recordCounts[.missOperation] ?? 0)",
                            icon: "exclamationmark.triangle.fill")
                HeroKpiDivider()
                HeroKpiCell(label: "請假", value: "\(recordCounts[.leave] ?? 0)",
                            icon: "calendar.badge.minus")
            }
            .padding(.vertical, 8)
            .background(.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 10))

            // 第二列 KPI：報告 / 會議 / 任務 / 被標註 / 請假
            HStack(spacing: 0) {
                HeroKpiCell(label: "報告", value: "\(reportCount)",
                            icon: "doc.text.fill")
                HeroKpiDivider()
                HeroKpiCell(label: "會議", value: "\(meetingCount)",
                            icon: "person.3.fill")
                HeroKpiDivider()
                HeroKpiCell(label: "任務", value: "\(taskCount)",
                            icon: "checklist")
                HeroKpiDivider()
                HeroKpiCell(label: "被標註", value: "\(sctx.mention(subordinate.id))",
                            icon: "at")
                HeroKpiDivider()
                HeroKpiCell(label: "請假", value: "\(recordCounts[.leave] ?? 0)",
                            icon: "calendar.badge.minus")
            }
            .padding(.vertical, 8)
            .background(.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .padding(.top, 8)
        }
        .padding(20)
        .heroCardShell(card: .subordinateDetail)
        .padding(.horizontal)
        .opacity(headerAppeared ? 1 : 0)
        .offset(y: headerAppeared ? 0 : 20)
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.78)) {
                headerAppeared = true
            }
        }
    }

    // KPI 單格：白色大數字 + 小標籤（對齊 FixedExpenseView 英雄卡 KPI 橫列規格）

    // 分數看板單格：大白數字 + 標籤

    // MARK: - 會議章節

    // MARK: - 報告章節

    private var weeklyReportSection: some View {
        let items = subordinate.weeklyReports.filter { !$0.isCompleted }.sorted { $0.date > $1.date }
        return VStack(alignment: .leading, spacing: 0) {
            sectionHeader("報告", icon: "doc.text.fill", color: .purple, count: items.count) {
                Button {
                    if subscription.isPremium { addingReport = true } else { showPremiumAlert = true }
                } label: {
                    Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(.purple)
                }
            }
            if items.isEmpty {
                emptyHint
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, r in
                    AnyView(HStack(alignment: .center, spacing: 10) {
                        Button {
                            lateRequest = LateCompletionGate.report(
                                lifeStore, subordinateId: subordinateId, report: r)
                        } label: {
                            Image(systemName: r.isCompleted ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(r.isCompleted ? Color.green : Color.purple)
                        }
                        .buttonStyle(.plain)

                        Button {
                            if subscription.isPremium { previewItem = .report(subId: subordinateId, report: r) } else { showPremiumAlert = true }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    // 分類膠囊放在標題前面——放後面不醒目（使用者回饋）
                                    if !r.reportType.isEmpty {
                                        Text(r.reportType)
                                            .font(.caption2.weight(.bold))
                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(Color.purple.opacity(0.14))
                                            .foregroundStyle(.purple)
                                            .clipShape(Capsule())
                                    }
                                    // [v25.520] 標題過長改跑馬燈（原本 lineLimit(1) 切成「…」）
                                    MarqueeText(r.topic.isEmpty ? "未命名報告" : r.topic)
                                        .font(.subheadline.weight(.medium))
                                        .strikethrough(r.isCompleted, color: .secondary)
                                        .foregroundStyle(r.isCompleted ? .secondary : .primary)
                                }
                                // [v25.590 轉組織 v1a-1] 日期膠囊旁邊多「交接自 王小明」「交接時已逾期」（judge §4.6；
                                // 拆到 reportDateRow，body 只留一個呼叫）。要退回這一件：這一行換回原本的日期膠囊
                                reportDateRow(r)
                                if !r.note.isEmpty {
                                    Text(r.note).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                if r.isCompleted {
                                    CompletionStamp(completedAt: r.completedAt, due: r.date)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    })
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .opacity(r.isCompleted ? 0.7 : 1)
                    if idx < items.count - 1 { Divider().padding(.leading, 64) }
                }
            }
        }
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        .padding(.horizontal)
    }

    // MARK: - [v25.590 轉組織 v1a-1] 交接單、接手那一區的小呼叫（畫面在 OrgMoveCardParts.swift）

    /// 週報列的「交接自」膠囊（字在 body 外組好；本檔有型別檢查逾時的前科）
    private func reportHandoverChips(_ r: WeeklyReport) -> [ItemChip] {
        OrgMoveCardData.chips(itemId: r.id, holderId: subordinateId)
    }

    /// 週報列的日期膠囊＋「交接自」膠囊（原本日期膠囊寫在 weeklyReportSection 的 body 裡；
    /// 拆出來讓那一大串 ForEach 少一層，沒有交接就跟以前一模一樣）
    private func reportDateRow(_ r: WeeklyReport) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 3) {
                Image(systemName: "calendar").font(.system(size: 8))
                Text(formatDate(r.date))
            }
            .font(.caption2.weight(.medium)).foregroundStyle(.secondary)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Color(.tertiarySystemFill)).clipShape(Capsule())
            OrgMoveHandoverChipRow(chips: reportHandoverChips(r))
        }
    }

    /// [v25.591 轉組織 v1a-2] 會議列的「交接自 王小明」（新會議 id＝單上的 newId、整場交出去的＝原 id，receivedChip 都查得到；
    /// 到交接完成日、沒有待分派就自動收）。字在 body 外組好（本檔有型別檢查逾時的前科）
    private func meetingHandoverChips(_ m: SubordinateMeeting) -> [ItemChip] {
        OrgMoveCardData.chips(itemId: m.id, holderId: subordinateId)
    }

    /// [v25.591 轉組織 v1a-2] 會議列日期那一行下面的「交接自」膠囊（沒有交接＝什麼都不畫、不佔位，跟以前一模一樣）。
    /// 不跟日期膠囊擠同一行：那一行已經有日期、時長、週期、待辦數，新會議（每週＋搬過來的議程）一定擠不下。
    /// 要退回這一件：刪這支、meetingHandoverChips 與 meetingSection 裡呼叫它的那一行
    private func meetingHandoverRow(_ m: SubordinateMeeting) -> some View {
        OrgMoveHandoverChipRow(chips: meetingHandoverChips(m))
    }

    /// [v25.592 轉組織 v1b]「…」〔轉組織〕的字（judge §4.1、§5-21；brief v1b §5-1）：這位有一張排好、部門還沒改的單
    ///（OrgMovePlan.plannedPrompt：planned 或 handed、沒墓碑）→「轉組織（11/1 排好了）」；沒有 →「轉組織」。
    /// 按了照舊開精靈（精靈自己跳〔打開那張〕〔取消那張、重排〕）。要退回這一件：刪這支，Label 改回 "轉組織"
    private var orgMoveMenuTitle: String {
        let book = lifeStore.orgMoves
        guard let prompt = OrgMovePlan.plannedPrompt(personId: subordinateId, book: book),
              let move = book.move(prompt.moveId) else { return "轉組織" }
        let day = OrgMovePlan.shortDay(move.effectiveKey)
        return day.isEmpty ? "轉組織（排好了）" : "轉組織（\(day) 排好了）"
    }

    // MARK: - [v25.593 轉組織 v2] 已轉出的卡片（唯讀感；judge §3.6、§4.7；brief v2 §5-1～§5-4）
    // 「已轉出」用交接單算（OrgMoveIndex.archived），部屬身上一個欄位都沒加。寫入一律在確認框按下去的下一個 runloop。

    /// 這位同仁是不是已轉出（body 外算；看板膠囊、區塊標頭〔＋〕、右上「…」都看它）
    private var isArchivedCard: Bool { OrgMoveIndex.isArchived(subordinateId) }

    /// 右上「…」：已轉出只剩〔匯出圖片 ▸〕〔匯出文字…〕、〔回到我的部屬〕〔真的刪除…〕；在職照舊
    @ViewBuilder
    private var cardMenuItems: some View {
        if isArchivedCard {
            archivedMenuItems
        } else {
            activeMenuItems
        }
    }

    /// 在職的「…」（v25.370 起的那幾顆，v25.593 只是從 body 搬來，一個字都沒改）
    @ViewBuilder
    private var activeMenuItems: some View {
        // [v25.614] 選單收起來那一輪先過，下一輪才開（照 StockLedgerCard.addLater）
        Button {
            DispatchQueue.main.async {
                if subscription.isPremium { showEdit = true }
                else { showPremiumAlert = true }
            }
        } label: {
            Label("編輯", systemImage: "square.and.pencil")
        }
        // 升職（使用者指定）：付費鎖比照編輯
        Button {
            DispatchQueue.main.async {
                if subscription.isPremium { showPromotion = true }
                else { showPremiumAlert = true }
            }
        } label: {
            Label("升職", systemImage: "arrow.up.circle.fill")
        }
        // [v25.590 轉組織 v1a-1] 轉組織（judge §4.1）：在〔升職〕下面；開始精靈要訂閱（judge §6）。
        // 要退回這一件：刪這一顆。
        Button {
            DispatchQueue.main.async {
                if subscription.isPremium { orgMoveWizard = OrgMoveWizardRequest(personId: subordinateId) }
                else { showPremiumAlert = true }
            }
        } label: {
            // [v25.592 轉組織 v1b] 排好、部門還沒改的那位寫「轉組織（11/1 排好了）」（字在 orgMoveMenuTitle 組好）。
            // 要退回這一件：改回 Label("轉組織", …)，刪 orgMoveMenuTitle
            Label(orgMoveMenuTitle, systemImage: "arrow.left.arrow.right.circle.fill")
        }
        // [v25.348] 績效互評：填這位同仁對大家的年度排名
        Button {
            DispatchQueue.main.async {
                if subscription.isPremium { showPerformance = true }
                else { showPremiumAlert = true }
            }
        } label: {
            Label("績效互評排名", systemImage: "trophy.fill")
        }
        // [v25.705] 員工 One on One：這位同仁每一年的談話內容和結果（看不用訂閱；新增、修改在那一頁裡擋）
        Button {
            DispatchQueue.main.async { showOneOnOne = true }
        } label: {
            Label("One on One 紀錄", systemImage: "bubble.left.and.bubble.right.fill")
        }
        Divider()
        exportMenuItems
    }

    /// [v25.593 轉組織 v2] 已轉出的「…」（judge §3.6：只剩〔匯出〕〔轉回來〕〔真的刪除〕；〔轉回來〕寫〔回到我的部屬〕）
    @ViewBuilder
    private var archivedMenuItems: some View {
        exportMenuItems
        // [v25.705] 轉出之前談過的 One on One 留著看（有紀錄才出現；那一頁不能再新增）
        if !lifeStore.oneOnOneRecords(of: subordinateId).isEmpty {
            Button {
                DispatchQueue.main.async { showOneOnOne = true }
            } label: {
                Label("One on One 紀錄", systemImage: "bubble.left.and.bubble.right.fill")
            }
        }
        Divider()
        Button {
            askReturnToMine()
        } label: {
            Label("回到我的部屬", systemImage: "arrow.uturn.backward.circle")
        }
        Button(role: .destructive) {
            askHardDelete()
        } label: {
            Label("真的刪除…", systemImage: "trash")
        }
    }

    /// 〔匯出圖片 ▸〕〔匯出文字…〕（在職、已轉出都有）
    /// [v25.374] 匯出圖片分成兩種內容：卡片本身／這位同仁填的排名票
    /// [v25.588 部屬匯出] 匯出前先開選項頁；排名票照舊走自己的確認框（不併進選項頁）
    @ViewBuilder
    private var exportMenuItems: some View {
        Menu {
            Button { exportRequest = SubExportRequest(format: .image) } label: {
                Label("部屬卡片…", systemImage: "person.text.rectangle")
            }
            Button { confirmBallotExport = true } label: {
                Label("這位同仁填的排名票", systemImage: "trophy")
            }
        } label: {
            Label("匯出圖片", systemImage: "photo")
        }
        Button { exportRequest = SubExportRequest(format: .text) } label: {
            Label("匯出文字…", systemImage: "text.alignleft")
        }
    }

    /// 〔回到我的部屬〕（灰條、「…」）：先問（字照 OrgMovePlan.returnAsk）；不用訂閱（把設錯的收回來，同〔復原〕）。
    /// 下一個 runloop 才跳框（從選單按下去時，選單先收完）
    private func askReturnToMine() {
        let ask = OrgMovePlan.returnAsk(personId: subordinateId, world: OrgMoveWorld(store: lifeStore))
        let req = SubArchivedAsk(kind: .returnToMine, title: ask.title, message: ask.message)
        DispatchQueue.main.async { archivedAsk = req }
    }

    /// 〔真的刪除…〕：要訂閱（同名單往左滑）；字照 subordinateDeleteConfirm，身上還有沒交出去的前面多一句（deleteOpenNote，只提醒不擋）
    private func askHardDelete() {
        guard subscription.isPremium else { showPremiumAlert = true; return }
        guard let s = lifeStore.subordinates.first(where: { $0.id == subordinateId }) else { return }
        let confirm = lifeStore.subordinateDeleteConfirm(s)
        let note = OrgMovePlan.deleteOpenNote(personId: subordinateId, world: OrgMoveWorld(store: lifeStore))
        let message: String = note.map { $0 + "\n" + confirm.message } ?? confirm.message
        let req = SubArchivedAsk(kind: .hardDelete, title: confirm.title, message: message)
        DispatchQueue.main.async { archivedAsk = req }
    }

    /// 框裡按〔回到我的部屬〕：下一個 runloop 記一張 back 的交接單（LifeStore 一次存檔、自己重排會議通知）
    private func confirmReturnToMine() {
        let store = lifeStore
        let id = subordinateId
        DispatchQueue.main.async { _ = store.returnArchivedSubordinate(id) }
    }

    /// 框裡按〔真的刪除〕：先關卡片，下一個 runloop 才刪（用 store 裡現在那一筆；問的期間人已經被刪了就什麼都不做。
    /// 同 SubordinateView.confirmDelete）
    private func confirmHardDelete() {
        let store = lifeStore
        let id = subordinateId
        dismiss()
        DispatchQueue.main.async {
            guard let fresh = store.subordinates.first(where: { $0.id == id }) else { return }
            store.deleteSubordinate(fresh)
        }
    }

    /// 打開交接單頁（看交接單不用訂閱，judge §6）
    private func openOrgMoveSheet(_ moveId: UUID) {
        orgMoveSheet = OrgMoveSheetRequest(moveId: moveId)
    }

    /// 接手那一區點一列待辦：開那件任務的預覽（照任務列的規矩要訂閱）。
    /// 先找這位同仁身上的；找不到（後來又換人了）再掃全部部屬，預覽開在現在的持有人身上
    private func openTaskPreview(_ taskId: UUID) {
        guard subscription.isPremium else { showPremiumAlert = true; return }
        if let t = subordinate.tasks.first(where: { $0.id == taskId }) {
            previewItem = .task(subId: subordinateId, task: t)
            return
        }
        for s in lifeStore.subordinates {
            if let t = s.tasks.first(where: { $0.id == taskId }) {
                previewItem = .task(subId: s.id, task: t)
                return
            }
        }
    }

    /// 接手那一區點一列週報：開那份週報的預覽（同上）
    private func openReportPreview(_ reportId: UUID) {
        guard subscription.isPremium else { showPremiumAlert = true; return }
        if let r = subordinate.weeklyReports.first(where: { $0.id == reportId }) {
            previewItem = .report(subId: subordinateId, report: r)
            return
        }
        for s in lifeStore.subordinates {
            if let r = s.weeklyReports.first(where: { $0.id == reportId }) {
                previewItem = .report(subId: s.id, report: r)
                return
            }
        }
    }

    /// [v25.591 轉組織 v1a-2] 接手那一區點一列會議（新會議、整場交出去的）、議程：開那場會議的預覽（照會議列的規矩要訂閱）。
    /// 先找持有人身上的（議程可能在別人的會議裡，例：王小明 1on1、林志豪的晨會）；找不到（後來又換人了）再掃全部部屬。
    /// 要退回這一件：刪這支與 OrgMoveReceivedCard 的 onOpenMeeting 參數
    private func openMeetingPreview(_ meetingId: UUID, _ holderId: UUID) {
        guard subscription.isPremium else { showPremiumAlert = true; return }
        if let h = lifeStore.subordinates.first(where: { $0.id == holderId }),
           let m = h.meetings.first(where: { $0.id == meetingId }) {
            previewItem = .meeting(subId: h.id, meeting: m)
            return
        }
        for s in lifeStore.subordinates {
            if let m = s.meetings.first(where: { $0.id == meetingId }) {
                previewItem = .meeting(subId: s.id, meeting: m)
                return
            }
        }
    }

    // MARK: - 已完成（報告 / 會議項目 / 任務）收合於最下方

    private var completedEntries: [CompletedEntry] {
        var out: [CompletedEntry] = []
        for r in subordinate.weeklyReports where r.isCompleted {
            out.append(CompletedEntry(id: r.id, kind: .report, title: r.topic,
                                      subtitle: r.note.isEmpty ? nil : r.note,
                                      completedAt: r.completedAt, due: r.date,
                                      onTap: { if subscription.isPremium { previewItem = .report(subId: subordinateId, report: r) } else { showPremiumAlert = true } }))
        }
        for m in subordinate.meetings {
            for item in m.allItems where item.isCompleted {
                out.append(CompletedEntry(id: item.id, kind: .meeting, title: item.content,
                                          subtitle: m.topic.isEmpty ? "會議" : m.topic,
                                          completedAt: item.completedAt, due: item.dueDate,
                                          onTap: { if subscription.isPremium { previewItem = .meeting(subId: subordinateId, meeting: m) } else { showPremiumAlert = true } }))
            }
        }
        for t in subordinate.tasks where t.isCompleted {
            out.append(CompletedEntry(id: t.id, kind: .task, title: t.topic,
                                      subtitle: t.content.isEmpty ? nil : t.content,
                                      completedAt: t.completedAt, due: t.dueDate,
                                      onTap: { if subscription.isPremium { previewItem = .task(subId: subordinateId, task: t) } else { showPremiumAlert = true } }))
        }
        return out
    }

    private var completedSection: some View {
        CompletedCollapsibleCard(entries: completedEntries, expanded: $showCompleted)
            .padding(.horizontal)
    }

    // MARK: - 被標註的項目（此部屬被 @ 標註的任務/會議/報告）

    /// 全部部屬的任務/會議/報告中，內容或備註 @ 標註到「本人」的項目
    private var mentionedItems: [SubordinateItemRef] {
        let me = subordinate.id
        let sortedPeople = MentionText.sortedByNameLengthDescending(lifeStore.mentionPeople())
        func hit(_ texts: String...) -> Bool {
            texts.contains { MentionText.mentionedIDs(in: $0, sortedPeople: sortedPeople).contains(me) }
        }
        var out: [SubordinateItemRef] = []
        for s in lifeStore.subordinates {
            for t in s.tasks where hit(t.content, t.note) {
                out.append(.task(subId: s.id, task: t))
            }
            for m in s.meetings {
                let itemsText = m.allItems.map(\.content).joined(separator: "\n")
                if hit(m.note, itemsText) { out.append(.meeting(subId: s.id, meeting: m)) }
            }
            for r in s.weeklyReports where hit(r.note) {
                out.append(.report(subId: s.id, report: r))
            }
        }
        return out
    }

    private func mentionedRowInfo(_ ref: SubordinateItemRef)
        -> (icon: String, color: Color, title: String, owner: String, kind: String) {
        func owner(_ id: UUID) -> String {
            let n = lifeStore.subordinates.first { $0.id == id }?.name ?? ""
            return n.isEmpty ? "未命名" : n
        }
        switch ref {
        case .task(let s, let t):
            // [v25.325] 應做未作為＝紅色缺失樣式
            return t.isDereliction
                ? ("exclamationmark.triangle.fill", .red, t.topic.isEmpty ? "未命名任務" : t.topic, owner(s), "缺失")
                : ("checklist", .cyan, t.topic.isEmpty ? "未命名任務" : t.topic, owner(s), "任務")
        case .meeting(let s, let m): return ("person.3.fill", .indigo, m.topic.isEmpty ? "未命名會議" : m.topic, owner(s), "會議")
        case .report(let s, let r):  return ("doc.text.fill", .purple, r.topic.isEmpty ? "未命名報告" : r.topic, owner(s), "報告")
        case .leave(let s, let rec): return ("calendar.badge.minus", .teal, rec.leaveType?.rawValue ?? "請假", owner(s), "請假")
        case .record(let s, let rec): return (rec.type.icon, colorFor(rec.type), rec.content.isEmpty ? rec.type.rawValue : rec.content, owner(s), rec.type.rawValue)
        }
    }

    private func mentionedSection(_ items: [SubordinateItemRef]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader("被標註的項目", icon: "at", color: .pink, count: items.count) { EmptyView() }
            if items.isEmpty {
                emptyHint
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, ref in
                    Button { previewItem = ref } label: { mentionedRow(ref) }
                        .buttonStyle(.plain)
                    if idx < items.count - 1 { Divider().padding(.leading, 58) }
                }
            }
        }
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        .padding(.horizontal)
    }

    // MARK: - 兼任職務參與

    /// 這位部屬參與了哪些兼任職務、各自負責幾則待辦。
    /// 掛在「主動性」分頁——兼任待辦本來就計入主動性分數，放這裡口徑一致。
    private var sideRoleSection: some View {
        let parts = lifeStore.sideRoleParticipations(of: subordinateId)
        return VStack(alignment: .leading, spacing: 0) {
            sectionHeader("兼任職務參與", icon: "person.badge.plus", color: .indigo,
                          count: parts.count) {
                Button {
                    guard subscription.isPremium else { showPremiumAlert = true; return }
                    showJoinSideRole = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.indigo)
                }
                .buttonStyle(.plain)
            }
            if parts.isEmpty {
                emptyHint
            } else {
                ForEach(Array(parts.enumerated()), id: \.element.role.id) { idx, p in
                    Button { viewingSideRole = p.role } label: { sideRoleRow(p.role, member: p.member) }
                        .buttonStyle(.plain)
                    if idx < parts.count - 1 { Divider().padding(.leading, 58) }
                }
            }
        }
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        .padding(.horizontal)
    }

    private func sideRoleRow(_ role: LifeMilestone, member: SideRoleMember) -> some View {
        let tasks = lifeStore.sideRoleTasks(of: member.id, in: role)
        let done = tasks.filter(\.isCompleted).count
        return HStack(spacing: 11) {
            ZStack {
                Circle().fill(LinearGradient(colors: [.indigo.opacity(0.20), .indigo.opacity(0.08)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 34, height: 34)
                Image(systemName: "person.badge.plus")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(.indigo)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    // [v25.520] 名稱過長改跑馬燈（原本 lineLimit(1) 切成「…」）
                    MarqueeText(SideRoleFormat.displayName(role))
                        .font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                    if role.isActiveSideRole {
                        Text("在任").font(.caption2.weight(.bold))
                            .padding(.horizontal, 6).padding(.vertical, 1.5)
                            .background(Color.indigo.opacity(0.14))
                            .foregroundStyle(.indigo).clipShape(Capsule())
                    }
                }
                Text([member.dutyInRole, SideRoleFormat.period(role)]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if !tasks.isEmpty {
                HStack(spacing: 3) {
                    Image(systemName: "checklist").font(.system(size: 9))
                    Text("\(done)/\(tasks.count)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(done == tasks.count ? .green : .indigo)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .background((done == tasks.count ? Color.green : Color.indigo).opacity(0.12))
                .clipShape(Capsule())
            }
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private func mentionedRow(_ ref: SubordinateItemRef) -> some View {
        let info = mentionedRowInfo(ref)
        return HStack(spacing: 11) {
            ZStack {
                Circle().fill(LinearGradient(colors: [info.color.opacity(0.20), info.color.opacity(0.08)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 34, height: 34)
                Image(systemName: info.icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(info.color)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    // [v25.520] 標題過長改跑馬燈（原本 lineLimit(1) 切成「…」）
                    MarqueeText(info.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                    Text(info.kind).font(.caption2.weight(.bold))
                        .padding(.horizontal, 6).padding(.vertical, 1.5)
                        .background(info.color.opacity(0.14)).foregroundStyle(info.color).clipShape(Capsule())
                }
                Text("來自 \(info.owner)").font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private var meetingSection: some View {
        let items = subordinate.meetings.sorted { $0.date > $1.date }
        return VStack(alignment: .leading, spacing: 0) {
            sectionHeader("會議", icon: "person.3.fill", color: .indigo, count: items.count) {
                Button {
                    if subscription.isPremium { addingMeeting = true }
                    else { showPremiumAlert = true }
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.indigo)
                }
            }
            if items.isEmpty {
                emptyHint
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, m in
                    AnyView(Button {
                        if subscription.isPremium { previewItem = .meeting(subId: subordinateId, meeting: m) }
                        else { showPremiumAlert = true }
                    } label: {
                        HStack(alignment: .center, spacing: 12) {
                            // [v3] 36pt 漸層圖示圓 + 陰影 + 細邊框（對齊 recordRow v3 規格）
                            ZStack {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [Color.indigo.opacity(0.20), Color.indigo.opacity(0.08)],
                                            startPoint: .topLeading, endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: 36, height: 36)
                                    .shadow(color: Color.indigo.opacity(0.18), radius: 5, x: 0, y: 2)
                                Circle()
                                    .stroke(Color.indigo.opacity(0.22), lineWidth: 1.0)
                                    .frame(width: 36, height: 36)
                                Image(systemName: "person.3.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.indigo)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                // [v25.520] 會議名過長改跑馬燈（原本 lineLimit(1) 切成「…」）
                                MarqueeText(m.topic.isEmpty ? "未命名會議" : m.topic)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                HStack(spacing: 5) {
                                    // 日期膠囊
                                    HStack(spacing: 3) {
                                        Image(systemName: "calendar")
                                            .font(.system(size: 8))
                                        Text(formatDateTime(m.date))
                                    }
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color(.tertiarySystemFill))
                                    .clipShape(Capsule())

                                    // 時長 Capsule
                                    Text("\(m.durationMinutes) 分鐘")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Color.indigo.opacity(0.12))
                                        .foregroundStyle(.indigo)
                                        .clipShape(Capsule())

                                    if let r = m.recurrence {
                                        Text(r.rawValue)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    let pending = m.allItems.filter { !$0.isCompleted }
                                    if !pending.isEmpty {
                                        Text("\(pending.count) 個待辦項目")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                // [v25.591 轉組織 v1a-2] 新會議、整場交過來的會議「交接自 王小明」。要退回這一件：刪這一行
                                meetingHandoverRow(m)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    })
                    .buttonStyle(.plain)

                    // 議程項目（僅未完成；已完成移至底部「已完成」收合區）
                    let pendingItems = m.allItems.filter { !$0.isCompleted }
                    if !pendingItems.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(pendingItems) { item in
                                meetingItemRow(meeting: m, item: item)
                            }
                        }
                        .padding(.leading, 64)
                        .padding(.trailing, 16)
                        .padding(.bottom, 8)
                    }

                    if idx < items.count - 1 {
                        Divider().padding(.leading, 64)
                    }
                }
            }
        }
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color(.separator).opacity(0.12), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        .padding(.horizontal)
    }

    /// 會議議程項目列：左側打勾圓圈（切換完成）+ 內容（完成時刪除線）。
    private func meetingItemRow(meeting m: SubordinateMeeting, item: MeetingItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                lateRequest = LateCompletionGate.meetingItem(
                    lifeStore, subordinateId: subordinateId, meetingId: m.id, item: item)
            } label: {
                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(item.isCompleted ? Color.green : Color.indigo.opacity(0.55))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.content.isEmpty ? "未填內容" : item.content)
                    .font(.caption)
                    .strikethrough(item.isCompleted, color: .secondary)
                    .foregroundStyle(item.isCompleted ? .secondary : .primary)
                    .lineLimit(3)
                if item.isCompleted {
                    CompletionStamp(completedAt: item.completedAt, due: item.dueDate)
                }
            }

            Spacer(minLength: 0)

            if let due = item.dueDate {
                let c = Calendar.current.dateComponents([.hour, .minute], from: due)
                Text((c.hour == 0 && c.minute == 0) ? formatDate(due) : formatDateTime(due))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 5)
        .opacity(item.isCompleted ? 0.7 : 1)
    }

    // MARK: - 任務章節

    private var taskSection: some View {
        // 僅顯示未完成；已完成移至底部「已完成」收合區
        let all = subordinate.tasks.filter { !$0.isCompleted }.sorted { $0.date > $1.date }
        // 機台／系統別篩選（點任務列上的膠囊設定；可疊加）
        let items = all.filter { t in
            // [v25.386] 機台篩選同時涵蓋兩種連結：警報自動掛的來源機台，與手動指定的關聯機台。
            // 原本只看 equipmentLink，點手動關聯的機台膠囊會篩出空清單。
            if let eid = taskFilterEquipmentId,
               t.equipmentLink?.equipmentId != eid, !t.linkedEquipmentIds.contains(eid) { return false }
            if let sys = taskFilterSystem, taskLinkInfo(t)?.system != sys { return false }
            return true
        }
        return VStack(alignment: .leading, spacing: 0) {
            sectionHeader("任務", icon: "checklist", color: .cyan, count: items.count) {
                Button {
                    if subscription.isPremium { addingTask = true }
                    else { showPremiumAlert = true }
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.cyan)
                }
            }
            taskFilterBanner
            if items.isEmpty {
                if all.isEmpty {
                    emptyHint
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.system(size: 13, weight: .medium)).foregroundStyle(.tertiary)
                        Text("沒有符合篩選的任務").font(.caption).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 16).padding(.bottom, 14)
                }
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, t in
                    taskItemRow(t)
                    if idx < items.count - 1 {
                        // ItemRow 的左內距 14 ＋ 勾選圈約 21 ＋ 間距 10
                        Divider().padding(.leading, 45)
                    }
                }
            }
        }
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color(.separator).opacity(0.12), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        .padding(.horizontal)
    }

    // MARK: - [v25.371] 任務列（套用 ItemRow 模板）

    /// 任務列。膠囊橫向捲軸、標題、內容預覽、可摺疊的細節全部交給模板，
    /// 這裡只負責把 SubordinateTask 翻譯成模板要的資料。
    private func taskItemRow(_ t: SubordinateTask) -> some View {
        ItemRow(
            chips: taskChips(t),
            title: t.topic.isEmpty ? "未命名任務" : t.topic,
            titleIsMuted: t.isCompleted,
            titleStrikethrough: t.isCompleted,
            preview: taskPreview(t),
            disclosures: taskDisclosures(t),
            disclosureLabel: "細節",
            disclosureColor: .cyan,
            onTap: {
                if subscription.isPremium { previewItem = .task(subId: subordinateId, task: t) }
                else { showPremiumAlert = true }
            },
            leading: {
                // 左側可點打勾圓圈：直接切換完成，不進編輯頁
                ItemCheckbox(isOn: t.isCompleted, color: .green, offColor: .cyan) {
                    lateRequest = LateCompletionGate.task(
                        lifeStore, subordinateId: subordinateId, task: t)
                }
            },
            accessory: {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        )
        .opacity(t.isCompleted ? 0.6 : 1)
    }

    /// 任務內容當預覽。以前列表上完全看不到內容，要點進去才知道這件事是什麼。
    private func taskPreview(_ t: SubordinateTask) -> String? {
        let c = t.content.trimmingCharacters(in: .whitespacesAndNewlines)
        return c.isEmpty ? nil : c
    }

    /// 膠囊。截止與缺失排在最前面——膠囊列是橫向捲軸，排前面的才一眼看得到。
    private func taskChips(_ t: SubordinateTask) -> [ItemChip] {
        var chips: [ItemChip] = []
        if let due = t.dueDate {
            let overdue = due < Date() && !t.isCompleted
            chips.append(ItemChip(id: "due", text: "截止 " + formatDate(due),
                                  color: overdue ? .red : .cyan, icon: "flag.fill"))
        }
        // [v25.325] 應做未作為
        if t.isDereliction {
            chips.append(ItemChip(id: "dereliction", text: "缺失", color: .red,
                                  icon: "exclamationmark.triangle.fill"))
        }
        // [v25.590 轉組織 v1a-1] 「交接自 王小明」（有交接備註多 💬）、灰色「交接時已逾期」；到交接完成日、
        // 沒有待分派就自動收（judge §4.6、第 10 題）。要退回這一件：刪這一行
        // [v25.591 轉組織 v1a-2] 改叫 chips(task:)：兼任分身換人後是新 id，再照 sideRoleLink.taskId 找（judge §4.6）。
        // 要退回這一件：改回 chips(itemId: t.id, holderId: subordinateId)
        chips.append(contentsOf: OrgMoveCardData.chips(task: t, holderId: subordinateId))
        // [v25.294] 自訂分數任務
        if let cs = t.customScore {
            chips.append(ItemChip(id: "score", text: taskScoreText(cs),
                                  color: cs >= 0 ? .green : .red))
        }
        // 與兼任待辦連動：打勾會同步兩邊，評分也只算一次
        if let back = t.sideRoleLink {
            chips.append(ItemChip(id: "sideRole", text: taskSideRoleName(back),
                                  color: .indigo, icon: "link"))
        }
        // [v25.385] 手動指定的關聯機台（與警報自動掛的來源機台分開，圖示也不同）
        // [v25.391] 多台就多顆膠囊
        for eq in t.linkedEquipmentIds.compactMap({ id in
            lifeStore.equipmentPool.first { $0.id == id }
        }) {
            // [v25.386] 比照警報機台膠囊，點一下暫時只看這台的任務（再點取消）
            let manualActive = taskFilterEquipmentId == eq.id
            chips.append(ItemChip(id: "linkedEq-" + eq.id.uuidString,
                                  text: eq.name.isEmpty ? "未命名設備" : eq.name,
                                  color: .teal, icon: "gearshape.2.fill",
                                  isActive: manualActive,
                                  onTap: {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    taskFilterEquipmentId = manualActive ? nil : eq.id
                }
            }))
        }
        // 機台警報任務：機台與系統別膠囊，點一下暫時篩選（再點取消）
        if let info = taskLinkInfo(t) {
            let eqActive = taskFilterEquipmentId == info.equipmentId
            chips.append(ItemChip(id: "equipment", text: info.name, color: .teal,
                                  icon: "gearshape.2.fill", isActive: eqActive,
                                  onTap: {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    taskFilterEquipmentId = eqActive ? nil : info.equipmentId
                }
            }))
            if !info.system.isEmpty {
                let sysActive = taskFilterSystem == info.system
                chips.append(ItemChip(id: "system", text: info.system, color: .cyan,
                                      isActive: sysActive,
                                      onTap: {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        taskFilterSystem = sysActive ? nil : info.system
                    }
                }))
            }
        }
        chips.append(ItemChip(id: "created", text: formatDateTime(t.date),
                              color: .secondary, icon: "calendar"))
        return chips
    }

    /// 字串在 ViewBuilder 外組好（本專案有型別檢查逾時的前科）
    private func taskScoreText(_ score: Int) -> String {
        score > 0 ? "+\(score)分" : "\(score)分"
    }

    private func taskSideRoleName(_ back: SideRoleBackLink) -> String {
        let name = lifeStore.milestones.first { $0.id == back.roleId }?
            .sideRoleName?.trimmingCharacters(in: .whitespaces) ?? ""
        return name.isEmpty ? "兼任職務" : name
    }

    /// 摺疊細節：備註與警報任務的處理措施／回復結果。
    /// 這三欄以前只存在編輯頁裡，列表上一個字都看不到。
    private func taskDisclosures(_ t: SubordinateTask) -> [ItemDisclosure] {
        var out: [ItemDisclosure] = []
        let note = t.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty {
            out.append(ItemDisclosure(id: "note", title: "備註", body: note))
        }
        let action = t.responseAction.trimmingCharacters(in: .whitespacesAndNewlines)
        if !action.isEmpty {
            out.append(ItemDisclosure(id: "action", title: "處理措施", body: action))
        }
        let result = t.responseResult.trimmingCharacters(in: .whitespacesAndNewlines)
        if !result.isEmpty {
            out.append(ItemDisclosure(id: "result", title: "回復結果", body: result))
        }
        return out
    }

    /// 機台警報任務的來源機台資訊（優先現查機台池——改名/改系統跟著更新；
    /// 機台被刪則退回連結建立當下的快照）
    private func taskLinkInfo(_ t: SubordinateTask) -> (equipmentId: UUID, name: String, system: String)? {
        guard let link = t.equipmentLink else { return nil }
        if let eq = lifeStore.equipmentPool.first(where: { $0.id == link.equipmentId }) {
            return (link.equipmentId, eq.name.isEmpty ? "未命名設備" : eq.name, eq.system)
        }
        return (link.equipmentId, link.equipmentName, link.system)
    }

    /// 任務機台／系統篩選中橫幅：說明目前條件、點 ✕ 全部清除
    @ViewBuilder
    private var taskFilterBanner: some View {
        if taskFilterEquipmentId != nil || taskFilterSystem != nil {
            let eqName: String? = taskFilterEquipmentId.map { eid in
                let n = lifeStore.equipmentPool.first { $0.id == eid }?.name ?? ""
                return n.isEmpty ? "未命名設備" : n
            }
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal.decrease.circle.fill")
                    .font(.system(size: 14)).foregroundStyle(.teal)
                Text("只看：" + [eqName, taskFilterSystem].compactMap { $0 }.joined(separator: "・"))
                    .font(.caption.weight(.semibold))
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        taskFilterEquipmentId = nil; taskFilterSystem = nil
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Color.teal.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 12).padding(.bottom, 6)
        }
    }

    // MARK: - 優缺點

    /// 歷程（潛力性分頁）：升職、轉組織混在同一條時間軸，新到舊；兩種都沒有時整卡隱藏。
    /// 升職紀錄由工具列「升職」按鈕（PromotionSheet）產生；轉組織那一列點了開交接單。
    /// [v25.590 轉組織 v1a-1] 原本叫「升職歷程」、只有升職（judge §4.7）。
    /// 要退回這一件：標題改回「升職歷程」、items 改回 `subordinate.promotions.sorted { $0.date > $1.date }`、列改回 promotionRow(p)。
    @ViewBuilder
    private var promotionSection: some View {
        let items = historyItems
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                sectionHeader("歷程", icon: "arrow.up.right.circle.fill", color: .orange,
                              count: items.count) { }
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    AnyView(historyRow(item))
                    if idx < items.count - 1 {
                        Divider().padding(.leading, 62)
                    }
                }
            }
            .background(Color(.systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color(.separator).opacity(0.12), lineWidth: 0.75)
            )
            .shadow(color: Color.orange.opacity(0.12), radius: 10, x: 0, y: 4)
            .shadow(color: .black.opacity(0.05), radius: 3, x: 0, y: 1)
            .padding(.horizontal)
        }
    }

    /// [v25.590 轉組織 v1a-1] 歷程的資料：升職＋轉組織（含已復原）新到舊排好（OrgMoveCardParts.swift）
    private var historyItems: [OrgMoveCardHistoryItem] {
        OrgMoveCardHistoryItem.items(promotions: subordinate.promotions, personId: subordinateId, store: lifeStore)
    }

    /// [v25.590 轉組織 v1a-1] 歷程的一列：升職照舊；轉組織點了開交接單（看交接單不用訂閱，judge §6）
    @ViewBuilder
    private func historyRow(_ item: OrgMoveCardHistoryItem) -> some View {
        switch item {
        case .promotion(let p):
            promotionRow(p)
        case .move(let row):
            Button {
                openOrgMoveSheet(row.moveId)
            } label: {
                OrgMoveHistoryRowView(row: row)
            }
            .buttonStyle(.plain)
        }
    }

    private func promotionRow(_ p: PromotionRecord) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(colors: [Color.orange.opacity(0.22), Color.orange.opacity(0.10)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    .frame(width: 36, height: 36)
                    .overlay(Circle().stroke(Color.orange.opacity(0.20), lineWidth: 0.75))
                    .shadow(color: Color.orange.opacity(0.18), radius: 5, x: 0, y: 2)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.orange)
            }
            VStack(alignment: .leading, spacing: 4) {
                // from → to（from 可能為空：首任職稱直接顯示 to）
                HStack(spacing: 5) {
                    if !p.fromTitle.isEmpty {
                        Text(p.fromTitle)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .strikethrough(false)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.orange)
                    }
                    Text(p.toTitle.isEmpty ? "—" : p.toTitle)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.primary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                HStack(spacing: 6) {
                    HStack(spacing: 3) {
                        Image(systemName: "calendar")
                            .font(.system(size: 9))
                        // [v25.591 轉組織 v1a-2] §8-14：手機設民國曆也寫西曆 2026/7/1（不是 115/7/1），跟旁邊轉組織那列一樣。
                        // 要退回這一件：改回 formatDate(p.date)
                        Text(formatGregorian(p.date))
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7).padding(.vertical, 2.5)
                    .background(Color(.tertiarySystemFill))
                    .clipShape(Capsule())
                    if !p.note.isEmpty {
                        Text(p.note)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var proConSection: some View {
        let items = subordinate.records.filter { $0.type == .pro || $0.type == .con }.sorted { $0.date > $1.date }
        return VStack(alignment: .leading, spacing: 0) {
            sectionHeader("優缺點", icon: "hand.thumbsup.fill", color: .green, count: items.count) {
                Menu {
                    // [v25.614] 選單收起來那一輪先過，下一輪才開（照 StockLedgerCard.addLater）
                    Button {
                        DispatchQueue.main.async {
                            if subscription.isPremium { addingType = .pro }
                            else { showPremiumAlert = true }
                        }
                    } label: { Label("優點", systemImage: "hand.thumbsup.fill") }
                    Button {
                        DispatchQueue.main.async {
                            if subscription.isPremium { addingType = .con }
                            else { showPremiumAlert = true }
                        }
                    } label: { Label("缺點", systemImage: "hand.thumbsdown.fill") }
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.green)
                }
            }
            if items.isEmpty {
                emptyHint
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, rec in
                    AnyView(recordRow(rec))
                    if idx < items.count - 1 {
                        Divider().padding(.leading, 64)
                    }
                }
            }
        }
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color(.separator).opacity(0.12), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        .padding(.horizontal)
    }

    // MARK: - 通用記錄章節

    private func recordSection(_ type: SubordinateRecordType) -> some View {
        let items = subordinate.records.filter { $0.type == type }.sorted { $0.date > $1.date }
        return VStack(alignment: .leading, spacing: 0) {
            sectionHeader(type.rawValue, icon: type.icon, color: colorFor(type), count: items.count) {
                Button {
                    if subscription.isPremium { addingType = type }
                    else { showPremiumAlert = true }
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(colorFor(type))
                }
            }
            if items.isEmpty {
                emptyHint
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, rec in
                    AnyView(recordRow(rec))
                    if idx < items.count - 1 {
                        Divider().padding(.leading, 64)
                    }
                }
            }
        }
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color(.separator).opacity(0.12), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        .padding(.horizontal)
    }

    // MARK: - Section Header（漸層側條 + 漸層圖示圓 + 計數膠囊）

    private func sectionHeader<Action: View>(
        _ title: String,
        icon: String,
        color: Color,
        count: Int? = nil,
        @ViewBuilder action: () -> Action
    ) -> some View {
        HStack(spacing: 10) {
            // 漸層 Capsule 側條
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [color, color.opacity(0.55)],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .frame(width: 4, height: 18)
            // 30pt 漸層圖示圓
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [color.opacity(0.20), color.opacity(0.08)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 30, height: 30)
                Circle()
                    .stroke(color.opacity(0.20), lineWidth: 1)
                    .frame(width: 30, height: 30)
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(color)
            }
            Text(title)
                .font(.subheadline.weight(.bold))
            Spacer()
            // 計數膠囊（有資料時顯示）
            if let c = count, c > 0 {
                Text("\(c) 筆")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(color)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(color.opacity(0.10))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(color.opacity(0.22), lineWidth: 0.75))
            }
            // [v25.593 轉組織 v2] 已轉出：藏區塊標頭右邊的〔＋〕（報告、會議、任務、兼任、優缺點、紀錄；唯讀為主，judge §3.6）。
            // 已經有的項目照樣點得開、改得到（修紀錄用）。要退回這一件：改回只有 action()
            if !isArchivedCard {
                action()
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    // MARK: - 通用記錄列（36pt 漸層圖示圓 + Capsule 標籤）

    private func recordRow(_ rec: SubordinateRecord) -> some View {
        let color = colorFor(rec.type)
        return Button {
            guard subscription.isPremium else { showPremiumAlert = true; return }
            previewItem = rec.type == .leave ? .leave(subId: subordinateId, rec: rec)
                                             : .record(subId: subordinateId, rec: rec)
        } label: {
            HStack(alignment: .center, spacing: 12) {
                // [v3] 36pt 漸層圖示圓 + 陰影 + 細邊框
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [color.opacity(0.22), color.opacity(0.09)],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 36, height: 36)
                        .shadow(color: color.opacity(0.20), radius: 5, x: 0, y: 2)
                    Circle()
                        .stroke(color.opacity(0.22), lineWidth: 1.0)
                        .frame(width: 36, height: 36)
                    Image(systemName: rec.type.icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(color)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(rec.content)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    HStack(spacing: 5) {
                        // 日期膠囊
                        HStack(spacing: 3) {
                            Image(systemName: "calendar")
                                .font(.system(size: 8))
                            Text(formatDate(rec.date))
                        }
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color(.tertiarySystemFill))
                        .clipShape(Capsule())

                        // [v3] 嚴重度 Capsule + stroke 細邊框（失誤操作）
                        if rec.type == .missOperation, let sev = rec.severity {
                            Text(sev.rawValue)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(severityColor(sev).opacity(0.15))
                                .foregroundStyle(severityColor(sev))
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(severityColor(sev).opacity(0.22), lineWidth: 0.6))
                        }
                        // [v3] 假別 Capsule + stroke 細邊框（請假）
                        if rec.type == .leave {
                            if let lt = rec.leaveType {
                                Text(lt.rawValue)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.teal.opacity(0.15))
                                    .foregroundStyle(.teal)
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(Color.teal.opacity(0.22), lineWidth: 0.6))
                            }
                            if let h = rec.leaveHours, h > 0 {
                                Text(h.truncatingRemainder(dividingBy: 1) == 0
                                     ? "\(Int(h))h" : String(format: "%.1fh", h))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        // 備註指示圖示
                        if !rec.note.isEmpty {
                            Image(systemName: "note.text")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 空狀態提示（40pt 圖示圓 + 文字，對齊 SubordinateOverviewView.emptyHint 規格）

    private var emptyHint: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(Color(.tertiarySystemFill))
                    .frame(width: 40, height: 40)
                Image(systemName: "tray")
                    .font(.system(size: 16, weight: .light))
                    .foregroundStyle(.secondary)
            }
            Text("尚無記錄")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }

    // Tab 主題色（對齊 ChildDetailView.tabTint 規格）
    private func tabTint(_ tab: DetailTab) -> Color {
        switch tab {
        case .daily: return Color(red: 0.22, green: 0.53, blue: 0.98)   // 藍
        case .rating: return Color(red: 0.96, green: 0.55, blue: 0.18)  // 橘
        case .skill: return CompetencyPalette.trait                      // [v25.599 職能雷達 v1a-1] 紫。要退回這一件：刪這一行
        case .duty: return Color(red: 0.18, green: 0.62, blue: 0.60)    // 藍綠
        }
    }

    private func tabIcon(_ tab: DetailTab) -> String {
        switch tab {
        case .daily: return "person.2.fill"
        case .rating: return "star.fill"
        case .skill: return "graduationcap.fill"   // [v25.599 職能雷達 v1a-1] 要退回這一件：刪這一行
        case .duty: return "wrench.and.screwdriver.fill"
        }
    }

    /// Tab 徽章數字：主動性/潛力性顯示分數，執掌顯示設備台數
    /// [v25.599 職能雷達 v1a-1] 改回傳 Int?：〔職能〕沒有徽章（nil）。要退回這一件：改回 Int、刪 .skill 那一行
    /// [v25.674] 分數是 sctx.year 那一年的（同看板）
    private func tabBadgeValue(_ tab: DetailTab, sctx: LifeStore.ScoreContext) -> Int? {
        switch tab {
        case .daily: return sctx.proactivity(subordinate)
        case .rating: return sctx.potential(subordinate)
        case .skill: return nil
        case .duty:   // [v25.643] 只算使用中的機台（同執掌分頁標題）
            let retired = lifeStore.retiredEquipmentIds
            return lifeStore.equipmentPool.filter { $0.ownerId == subordinateId && !retired.contains($0.id) }.count
        }
    }

    // MARK: - [v25.599 職能雷達 v1a-1] 分頁列四顆、三種寬度（judge §4.2、§1.4-3）
    // 要退回這一件：刪這一段（TabBarMode 到 competencyTabContent），把 tabButton 的樣子搬回 body 的分頁列

    /// ① full：四顆都有徽章、左右 16（只有 iPad）；② compact：只有選中那顆有徽章、左右 12（iPhone 從這裡開始）；
    /// ③ iconOnly：選中那顆圖示＋字＋徽章、其他只剩圖示（SE、字放大）
    private enum TabBarMode: String { case full, compact, iconOnly }

    private func tabBar(sctx: LifeStore.ScoreContext) -> some View {
        ViewThatFits(in: .horizontal) {
            if horizontalSizeClass == .regular {
                tabRow(.full, sctx: sctx)
            }
            tabRow(.compact, sctx: sctx)
            tabRow(.iconOnly, sctx: sctx)
        }
        .padding(4)
        .background(Color(.tertiarySystemFill))
        .clipShape(Capsule())
        .padding(.horizontal)
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.10)) {
                tabSectionsAppeared = true
            }
        }
        .onDisappear {
            // 畫面關閉時取消尚未觸發的 Tab 切換重播任務，避免 sheet 收合中途
            // 仍在 50ms 延遲內的 Task 補跑 withAnimation，在已消失的畫面上留下動畫殘留
            tabSectionsAppearTask?.cancel()
        }
    }

    private func tabRow(_ mode: TabBarMode, sctx: LifeStore.ScoreContext) -> some View {
        HStack(spacing: 0) {
            ForEach(DetailTab.allCases, id: \.self) { tab in
                tabButton(tab, mode: mode, badge: tabBadgeValue(tab, sctx: sctx))
            }
        }
    }

    private func tabButton(_ tab: DetailTab, mode: TabBarMode, badge: Int?) -> some View {
        let selected: Bool = detailTab == tab
        let showsText: Bool = mode != .iconOnly || selected
        let shownBadge: Int? = (mode == .full || selected) ? badge : nil
        let hPad: CGFloat = mode == .full ? 16 : 12
        let minSide: CGFloat? = mode == .iconOnly ? 44 : nil
        return Button {
            selectTab(tab)
        } label: {
            tabButtonLabel(tab, showsText: showsText, badge: shownBadge)
                .padding(.horizontal, hPad)
                .padding(.vertical, 9)
                .frame(minWidth: minSide, minHeight: minSide)
                .foregroundStyle(selected ? Color.white : Color.secondary)
                .background {
                    if selected {
                        Capsule()
                            .fill(tabTint(tab))
                            .matchedGeometryEffect(id: "subDetailTabIndicator-\(mode.rawValue)", in: tabNamespace)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tabAccessibilityLabel(tab, badge: badge))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func tabButtonLabel(_ tab: DetailTab, showsText: Bool, badge: Int?) -> some View {
        HStack(spacing: 5) {
            Image(systemName: tabIcon(tab))
                .font(showsText ? Font.caption2 : Font.subheadline)
            if showsText {
                Text(tab.rawValue)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            if let b = badge {
                Text("\(b)")
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
            }
        }
    }

    /// 按下分頁（內容＝原本分頁列 Button 的動作，一字不改）
    private func selectTab(_ tab: DetailTab) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.72)) {
            detailTab = tab
        }
        // 切換 Tab 時重置進場動畫，讓新 Tab 區塊重新滑入
        tabSectionsAppeared = false
        tabSectionsAppearTask?.cancel()
        tabSectionsAppearTask = Task {
            try? await Task.sleep(nanoseconds: 50_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) {
                tabSectionsAppeared = true
            }
        }
    }

    /// VoiceOver：「主動性，195 分」「潛力性，98 分」「職能」「執掌，4」（只剩圖示那幾顆也念得出來）
    private func tabAccessibilityLabel(_ tab: DetailTab, badge: Int?) -> String {
        guard let b = badge else { return tab.rawValue }
        switch tab {
        case .daily, .rating: return tab.rawValue + "，\(b) 分"
        case .skill, .duty: return tab.rawValue + "，\(b)"
        }
    }

    /// 〔職能〕分頁（新檔 SubordinateCompetencyTab.swift）＋其他分頁一樣的進場動畫
    private var competencyTabContent: some View {
        SubordinateCompetencyTab(subordinateId: subordinateId)
            .opacity(tabSectionsAppeared ? 1 : 0)
            .offset(y: tabSectionsAppeared ? 0 : 14)
            .animation(.spring(response: 0.45, dampingFraction: 0.82), value: tabSectionsAppeared)
    }

    // MARK: - 匯出圖片
    // [v25.588 部屬匯出] 部屬卡片的匯出改成先開選項頁（SubordinateExportSheet，新檔 SubordinateExport*.swift）；
    // 舊的直接出圖、直接出文字那幾支（連同時間戳格式）已刪。這裡只剩排名票（照舊自己的確認框）。

    /// 匯出排名票前的警語。字串在 ViewBuilder 外組好。
    /// [v25.588 部屬匯出] 去掉代名詞（E1 9-5、E2 B14）：改成「寫著這位同仁自己的名字」。
    private static let ballotExportWarning =
        "這張圖會完整寫出這位同仁把每一位同事排在第幾名，而且寫著這位同仁自己的名字。"
        + "傳出去之後就收不回來了，請確認收圖的人適合看到這些內容。"
        + "（如果只是要看年度結果，評分加總頁的匯出可以把評分者匿名。）"

    /// [v25.374] 匯出這位同仁填的績效互評排名票。
    /// 年度取「他有票的最新一年」，沒有任何票就用今年（會出一張空票，但至少講得出原因）。
    @MainActor
    private func exportBallotJPG() {
        guard subscription.isPremium else { showPremiumAlert = true; return }
        let years = lifeStore.performanceBallots
            .filter { $0.raterId == subordinateId }
            .map(\.year)
        let year = years.max() ?? Calendar.current.component(.year, from: Date())
        guard let ballot = lifeStore.performanceBallot(year: year, raterId: subordinateId),
              !ballot.groups.isEmpty else {
            ballotExportError = "\(subordinate.name.isEmpty ? "這位同仁" : subordinate.name)"
                + "還沒有填過績效互評排名，沒有內容可以匯出。"
                + "可以先從上面的「績效互評排名」代填一張。"
            return
        }
        let subName = subordinate.name.isEmpty ? "部屬" : subordinate.name
        let name = "績效互評_\(subName)_\(String(year))_"
            + PerformanceExporter.fileStampFmt.string(from: Date())
        let urls = PerformanceExporter.jpg(
            PerformanceBallotExportView(ballot: ballot).environmentObject(lifeStore),
            name: name)
        guard !urls.isEmpty else {
            ballotExportError = "出圖失敗，可能是內容太長。請減少排名組別後再試。"
            return
        }
        shareItem = CardSharePayload(items: urls)
    }

    private func colorFor(_ type: SubordinateRecordType) -> Color {
        switch type {
        case .pro: return .green; case .con: return .red
        case .achievement: return .orange; case .improvement: return .blue
        case .fault: return .pink; case .missOperation: return .purple
        case .leave: return .teal
        }
    }

    private func severityColor(_ s: MissOpSeverity) -> Color {
        switch s { case .minor: return .yellow; case .normal: return .orange; case .severe: return .red }
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy/M/d"; return f
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy/M/d HH:mm"; return f
    }()

    private func formatDate(_ date: Date) -> String {
        Self.dateFormatter.string(from: date)
    }

    private func formatDateTime(_ date: Date) -> String {
        Self.dateTimeFormatter.string(from: date)
    }

    /// [v25.591 轉組織 v1a-2] §8-14：西曆固定（手機設民國曆、佛曆也是 2026/7/1）。只給「歷程」升職那列用（dateFormatter 其他用處不動）。
    /// 要退回這一件：刪這兩個、promotionRow 改回 formatDate
    private static let gregorianDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy/M/d"
        return f
    }()

    private func formatGregorian(_ date: Date) -> String {
        Self.gregorianDateFormatter.string(from: date)
    }
}

// MARK: - 記錄編輯 Sheet

// MARK: - 美化紀錄（RecordEditorSheet）
// [2026-07 v1] 首次美化方向：本檔案主畫面（SubordinateDetailView）已有 3 版美化紀錄，
// 但四個編輯 Sheet（RecordEditorSheet／MeetingEditorSheet／TaskEditorSheet／
// WeeklyReportEditorSheet）皆未涵蓋，與主畫面漸層 icon 圓 / Capsule 徽章規格脫節。
// 本次先補齊最小的 RecordEditorSheet：
//   1. 新增 editorSectionHeader(_:icon:tint:) 統一 Section 標題（4pt 漸層色條 + 圖示 +
//      .subheadline.bold），對齊 AddVehicleView／AddStockView／RenovationPhotoEditor.
//      renoSectionHeader 規格，取代原本純文字 Section("...") 標題；色條沿用 accent
//      （對齊該記錄類型於列表 recordRow 使用的 colorFor 主題色，維持列表→編輯頁色彩延續）。
//   2. 「扣除休息」／「請假時數」原為純文字 HStack，改為彩色 Capsule 徽章（底色 12% +
//      細邊框）+ contentTransition(.numericText())，對齊 App 全域數值徽章規格；
//      並包在 leaveInfoAppeared spring 進場動畫內，對齊 AddVehicleView.calcSectionAppeared
//      「計算衍生值區塊」進場規格。
//   3. 嚴重度 Picker 下方補一列彩色圓點 + 文字即時預覽（沿用 severityColor 對照：
//      輕微黃／一般橘／嚴重紅，與 recordRow 嚴重度 Capsule 用色一致）。
//   4. 純視覺層調整，未動請假時數計算（computedLeaveHours／restDeductionHours）、
//      儲存／刪除邏輯或任何欄位驗證規則。
// （後續已於 [2026-07 v2]（見下方 MeetingEditorSheet 前的紀錄）補齊 MeetingEditorSheet／
//   TaskEditorSheet／WeeklyReportEditorSheet 三個編輯 Sheet 的統一 Section header 規格）

struct RecordEditorSheet: View {
    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss

    let subordinateId: UUID
    let type: SubordinateRecordType
    var editing: SubordinateRecord?
    var initialDate: Date? = nil   // 新請假時的預設日期（例如從班表格子帶入）

    @State private var content = ""
    @State private var date = Date()
    @State private var endDate = Date()
    @State private var note = ""
    @State private var severity: MissOpSeverity = .normal
    @State private var leaveType: LeaveType = .personal
    @State private var leaveInfoAppeared = false
    @State private var isSaving = false
    /// [v25.444] 這筆要記給誰。
    ///
    /// 以前人選寫死在「從誰的頁面開進來」那一刻，停在 A 的頁面想記 B 的請假，
    /// 整張表單會安靜地記到 A 身上——而且在 A 的頁面上看起來完全正常，
    /// 要到月底對帳才會發現。所以把它變成表單裡看得見、改得動的欄位。
    @State private var ownerId: UUID?
    @State private var showOwnerPicker = false

    /// 實際要寫入的那位（還沒載入前先用開啟時帶進來的）
    private var targetId: UUID { ownerId ?? subordinateId }
    private var targetName: String {
        let s = lifeStore.subordinates.first { $0.id == targetId }
        let n = s?.name.trimmingCharacters(in: .whitespaces) ?? ""
        return n.isEmpty ? "未命名" : n
    }
    /// 編輯既有紀錄時改了人＝要把這筆搬到另一個人身上
    private var isMovingOwner: Bool { editing != nil && targetId != subordinateId }

    /// 對齊主畫面 colorFor(_:) 主題色，讓編輯頁 Section 色條與列表列行同色系。
    private var accent: Color {
        switch type {
        case .pro: return .green; case .con: return .red
        case .achievement: return .orange; case .improvement: return .blue
        case .fault: return .pink; case .missOperation: return .purple
        case .leave: return .teal
        }
    }

    private func severityColor(_ s: MissOpSeverity) -> Color {
        switch s { case .minor: return .yellow; case .normal: return .orange; case .severe: return .red }
    }

    private var canSave: Bool {
        !content.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// 請假時數 = 逐日「請假區間 ∩ 當日班別上班時段」加總 − 休息時段重疊。
    /// 多日請假不再把下班時間與休假日灌進時數（先前用「總經過時間 − 休息」計算，
    /// 跨多日時會連下班與週末都算進去，主動性扣分失真）。
    private var computedLeaveHours: Double {
        max(0, workOverlapHours - restDeductionHours)
    }

    /// 當日的有效班別：有排班用排班（休息／時差假等無上班時間者回 nil）；
    /// 未排班時，平日視為日值班（未使用班表功能時的合理預設）、週末視為休假不計。
    private func effectiveShiftType(on day: Date, sub: Subordinate, cal: Calendar) -> ShiftType? {
        if let assigned = sub.shifts.first(where: { cal.isDate($0.date, inSameDayAs: day) })?.type {
            return assigned.hasWorkTime ? assigned : nil
        }
        let wd = cal.component(.weekday, from: day)
        return (wd == 1 || wd == 7) ? nil : .dayDuty
    }

    /// 逐日計算請假區間與「當日班別上班時段」的重疊時數（跨夜班別自動延伸到隔日）。
    private var workOverlapHours: Double {
        guard type == .leave, endDate > date,
              let sub = lifeStore.subordinates.first(where: { $0.id == subordinateId }) else { return 0 }
        let cal = Calendar.current
        let schedule = ShiftScheduleStore.shared.schedule
        var total = 0.0
        var day = cal.startOfDay(for: date)
        // endDate 的 FiveMinuteDateTimePicker 未設 maximumDate，使用者可拖到遠未來日期；
        // 逐日迴圈若不設上限，會在 Form body 重新求值（每次拖動選擇器）時同步跑天文數字次數，
        // 造成主執行緒卡死。夾在「請假開始日 + 366 天」內，與 SubordinateRosterView.buildLeaveLookup
        // 遠未來日期防護同一套思路。
        let cappedEnd = cal.date(byAdding: .day, value: 366, to: day) ?? cal.startOfDay(for: endDate)
        let last = min(cal.startOfDay(for: endDate), cappedEnd)
        while day <= last {
            if let shiftType = effectiveShiftType(on: day, sub: sub, cal: cal) {
                let wd = cal.component(.weekday, from: day)
                let isHoliday = (wd == 1 || wd == 7)
                if let r = schedule.range(for: shiftType, isHoliday: isHoliday),
                   let wStart = cal.date(byAdding: .minute, value: r.startMinutes, to: day),
                   // 跨夜班別（如小夜 16:00–00:00、假日大夜 20:30–08:30）endMinutes ≤ startMinutes，
                   // 換算成同日 Date 會比 wStart 早，多加 1440 分鐘（+1 天）延伸到隔日
                   let wEnd = cal.date(byAdding: .minute,
                                       value: r.endMinutes + (r.endMinutes <= r.startMinutes ? 1440 : 0),
                                       to: day), wEnd > wStart {
                    let s = max(date, wStart), e = min(endDate, wEnd)
                    if e > s { total += e.timeIntervalSince(s) / 3600 }
                }
            }
            guard let n = cal.date(byAdding: .day, value: 1, to: day) else { break }
            day = n
        }
        return total
    }

    /// 依當日班別的休息時段，計算需扣除的休息時數（跨日則逐日累加）。
    /// 班別解析與 workOverlapHours 同一套 effectiveShiftType，兩邊日曆口徑一致。
    private var restDeductionHours: Double {
        guard type == .leave, endDate > date,
              let sub = lifeStore.subordinates.first(where: { $0.id == subordinateId }) else { return 0 }
        let cal = Calendar.current
        let schedule = ShiftScheduleStore.shared.schedule
        var total = 0.0
        var day = cal.startOfDay(for: date)
        // 同 workOverlapHours：夾住遠未來 endDate，避免逐日迴圈跑出天文數字次數。
        let cappedEnd = cal.date(byAdding: .day, value: 366, to: day) ?? cal.startOfDay(for: endDate)
        let last = min(cal.startOfDay(for: endDate), cappedEnd)
        while day <= last {
            if let shift = effectiveShiftType(on: day, sub: sub, cal: cal),
               let rest = schedule.restRange(for: shift),
               let rStart = cal.date(byAdding: .minute, value: rest.startMinutes, to: day),
               // 休息時段可能跨午夜（如晚班 23:00–00:30，startMinutes > endMinutes，見
               // ShiftTimeRange／eveningShift 預設班別本身就跨日）。此時 endMinutes 換算成
               // 同一天的 Date 會比 rStart 還早，導致 rEnd > rStart 這個判斷失敗，整天的
               // 休息時段扣除被直接跳過（而非部分扣除），造成請假時數被高估。跨日時把
               // endMinutes 多加 1440 分鐘（+1 天）換算，其餘 clamp 邏輯不變。
               let rEnd = cal.date(byAdding: .minute,
                                    value: rest.endMinutes + (rest.endMinutes < rest.startMinutes ? 1440 : 0),
                                    to: day), rEnd > rStart {
                let s = max(date, rStart), e = min(endDate, rEnd)
                if e > s { total += e.timeIntervalSince(s) / 3600 }
            }
            guard let n = cal.date(byAdding: .day, value: 1, to: day) else { break }
            day = n
        }
        return total
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        showOwnerPicker = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "person.crop.circle")
                                .font(.system(size: 15)).foregroundStyle(accent)
                                .frame(width: 22)
                            Text(targetName)
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            Spacer(minLength: 0)
                            Text("更換")
                                .font(.caption.weight(.semibold)).foregroundStyle(accent)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } header: {
                    editorSectionHeader("記給誰", icon: "person.crop.circle")
                } footer: {
                    if isMovingOwner {
                        Label("儲存後這筆會從「\(originalName)」搬到「\(targetName)」",
                              systemImage: "arrow.left.arrow.right")
                            .foregroundStyle(.orange)
                    } else {
                        Text("從別人的頁面開進來時，這裡可以直接換人，不必關掉重開。")
                    }
                }
                Section {
                    TextField(placeholder, text: $content, axis: .vertical).lineLimit(2...5)
                } header: {
                    editorSectionHeader("內容", icon: "text.alignleft")
                }
                if type == .leave {
                    Section {
                        Picker("假別", selection: $leaveType) {
                            ForEach(LeaveType.allCases) { Text($0.rawValue).tag($0) }
                        }
                    } header: {
                        editorSectionHeader("請假資訊", icon: "calendar.badge.clock")
                    } footer: {
                        if leaveType.isScoreExempt {
                            Label("此假別（喪假／公假／病假）不列入主動性扣分", systemImage: "checkmark.shield")
                                .foregroundStyle(.teal)
                        }
                    }
                    // restDeductionHours 會逐日走訪 date...endDate 並對 sub.shifts 做線性掃描，
                    // FiveMinuteDateTimePicker 拖曳/捲動時每一格都觸發 Form body 重新求值。
                    // 先前把這兩行搬進下方 Section 的內容 closure 裡「只算一次」，但下面
                    // .animation(value:) 是掛在 Section 之外的修飾詞鏈上，看不到 Section
                    // closure 內的區域變數，只能改呼叫 computedLeaveHours（內部又重呼叫一次
                    // restDeductionHours），等於一次 render 其實還是重算 2 次。搬到 Section
                    // 外層、與 .animation 同一層級，兩處都能直接讀同一份已算好的值。
                    let deduction = restDeductionHours
                    let leaveHours = max(0, workOverlapHours - deduction)
                    Section {
                        HStack {
                            Text("開始時間")
                            Spacer()
                            FiveMinuteDateTimePicker(selection: $date).fixedSize()
                        }
                        HStack {
                            Text("結束時間")
                            Spacer()
                            FiveMinuteDateTimePicker(selection: $endDate, minimumDate: date,
                                                      maximumDate: Calendar.current.date(byAdding: .day, value: 366, to: date)).fixedSize()
                        }
                        if deduction > 0 {
                            HStack {
                                Text("扣除休息").foregroundStyle(.secondary)
                                Spacer()
                                Text(String(format: "−%.1f 小時", deduction))
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.orange)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Color.orange.opacity(0.12))
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(Color.orange.opacity(0.25), lineWidth: 0.6))
                                    .contentTransition(.numericText())
                            }
                        }
                        HStack {
                            Text("請假時數").foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.1f 小時", leaveHours))
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(.teal)
                                .padding(.horizontal, 9).padding(.vertical, 4)
                                .background(Color.teal.opacity(0.12))
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(Color.teal.opacity(0.25), lineWidth: 0.6))
                                .contentTransition(.numericText())
                        }
                    } header: {
                        editorSectionHeader("日期", icon: "calendar")
                    } footer: {
                        Text("僅計入上班時段：有排班依班表計，未排班的平日以日值班計，週末與休假日不計入時數。")
                    }
                    .opacity(leaveInfoAppeared ? 1 : 0)
                    .offset(y: leaveInfoAppeared ? 0 : 10)
                    .animation(.easeInOut(duration: 0.2), value: leaveHours)
                } else {
                    Section {
                        DatePicker("發生日期", selection: $date, displayedComponents: .date)
                    } header: {
                        editorSectionHeader("日期", icon: "calendar")
                    }
                }
                if type == .missOperation {
                    Section {
                        Picker("嚴重度", selection: $severity) {
                            ForEach(MissOpSeverity.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        HStack(spacing: 6) {
                            Circle().fill(severityColor(severity)).frame(width: 8, height: 8)
                            Text("目前嚴重度：\(severity.rawValue)")
                                .font(.caption).foregroundStyle(.secondary)
                            Spacer()
                        }
                    } header: {
                        editorSectionHeader("嚴重度", icon: "exclamationmark.triangle.fill")
                    }
                }
                Section {
                    MentionTextField(text: $note, placeholder: "選填（可打 @ 標註人員）", people: lifeStore.mentionPickPeople())
                } header: {
                    editorSectionHeader("備註", icon: "note.text", tint: Color(.systemGray2))
                }
                if editing != nil {
                    Section {
                        Button(role: .destructive) { deleteRecord() } label: { Label("刪除此記錄", systemImage: "trash") }
                    }
                }
            }
            .navigationTitle(editing != nil ? "編輯\(type.rawValue)" : "新增\(type.rawValue)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    // [美化 v25.99] 存檔中顯示同色 ProgressView，對齊 GradeTitleView v25.95／
                    // SubordinateView v25.94 等 isSaving 忙碌守衛按鈕載入狀態規格。
                    HStack(spacing: 6) {
                        if isSaving {
                            ProgressView().scaleEffect(0.7).tint(.green)
                        }
                        Button(editing != nil ? "儲存" : "新增") { save() }.bold().foregroundStyle(.green).disabled(!canSave || isSaving)
                    }
                }
            }
            .onAppear {
                loadEditing()
                withAnimation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.05)) {
                    leaveInfoAppeared = true
                }
            }
            .sheet(isPresented: $showOwnerPicker) {
                SubordinatePickerSheet(initial: targetId) { picked in
                    ownerId = picked
                }
                .environmentObject(lifeStore)
                .appStores()
            }
        }
    }

    /// 統一 Section 標題：4pt 漸層色條 + 圖示 + 粗體文字，對齊 AddVehicleView／AddStockView／
    /// RenovationPhotoEditor.renoSectionHeader 規格。tint 預設沿用 accent（依記錄類型主題色）。
    private func editorSectionHeader(_ title: String, icon: String, tint: Color? = nil) -> some View {
        let color = tint ?? accent
        return HStack(spacing: 8) {
            Capsule()
                .fill(LinearGradient(colors: [color, color.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                .frame(width: 4, height: 16)
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
            Text(title)
                .font(.subheadline.weight(.bold))
        }
    }

    private var placeholder: String {
        switch type {
        case .pro: return "描述優點（如：溝通能力強）"
        case .con: return "描述缺點（如：會議發言較少）"
        case .achievement: return "描述成就（如：完成 Q3 專案）"
        case .improvement: return "描述改善（如：文件撰寫變得清晰）"
        case .fault: return "描述缺失（如：忘記交付報告）"
        case .missOperation: return "描述事件（如：誤刪正式資料）"
        case .leave: return "請假事由（如：身體不適）"
        }
    }

    private var originalName: String {
        let s = lifeStore.subordinates.first { $0.id == subordinateId }
        let n = s?.name.trimmingCharacters(in: .whitespaces) ?? ""
        return n.isEmpty ? "未命名" : n
    }

    private func loadEditing() {
        if ownerId == nil { ownerId = subordinateId }
        guard let e = editing else {
            // 新請假：預設用點選的格子日期（無則今日），時間預設 08:30–17:30
            if type == .leave {
                let cal = Calendar.current
                let base = initialDate ?? Date()
                date = cal.date(bySettingHour: 8, minute: 30, second: 0, of: base) ?? base
                endDate = cal.date(bySettingHour: 17, minute: 30, second: 0, of: base) ?? base
            }
            return
        }
        content = e.content; date = e.date; note = e.note
        endDate = e.endDate ?? Calendar.current.date(byAdding: .hour, value: 8, to: e.date) ?? e.date
        severity = e.severity ?? .normal
        leaveType = e.leaveType ?? .personal
    }

    private func save() {
        guard !isSaving else { return }
        guard var sub = lifeStore.subordinates.first(where: { $0.id == targetId }) else { dismiss(); return }
        isSaving = true
        let rec = SubordinateRecord(
            id: editing?.id ?? UUID(), type: type,
            content: content.trimmingCharacters(in: .whitespaces),
            date: date, endDate: type == .leave ? endDate : nil,
            note: note.trimmingCharacters(in: .whitespaces),
            severity: type == .missOperation ? severity : nil,
            leaveType: type == .leave ? leaveType : nil,
            leaveHours: type == .leave ? computedLeaveHours : nil
        )
        // 換了人＝把這筆搬過去。先從原本那位身上拿掉，不然兩邊都會有一份。
        if isMovingOwner, let e = editing,
           var old = lifeStore.subordinates.first(where: { $0.id == subordinateId }) {
            old.records.removeAll { $0.id == e.id }
            lifeStore.update(old)
        }
        if let idx = sub.records.firstIndex(where: { $0.id == rec.id }) { sub.records[idx] = rec }
        else { sub.records.append(rec) }
        lifeStore.update(sub); dismiss()
    }

    private func deleteRecord() {
        guard !isSaving else { return }
        guard let e = editing, var sub = lifeStore.subordinates.first(where: { $0.id == subordinateId }) else { dismiss(); return }
        isSaving = true
        sub.records.removeAll { $0.id == e.id }
        lifeStore.update(sub); dismiss()
    }
}

// MARK: - 新增部屬項目（先選部屬，再開對應編輯器）

// MARK: - 美化紀錄（AddSubItemSheet）
// [2026-07 v1] 承接本檔案 MeetingEditorSheet／TaskEditorSheet／WeeklyReportEditorSheet
// v3 末尾待辦「本檔案其餘尚未套用漸層圖示圓規格的次要清單列」：
// 「選擇部屬」步驟的清單列先前是裸 26pt 單色圖示（固定寫死 .green，與 kind 無關），
// 是本檔案唯一未套用 36pt LinearGradient 漸層圖示圓（fill 0.22→0.09 + shadow + stroke
// 0.22 lineWidth 1.0）規格的清單列，與 recordRow／meetingSection 等既有列不一致。
// SubAddKind 新增 color 計算屬性（任務＝cyan／會議＝indigo／報告＝purple，沿用本檔案
// CompletedEntry.Kind.color 已建立的識別色慣例），清單列圖示改用該色套上標準漸層圓，
// 選到哪種項目就呈現對應色，與選完後開啟的編輯器 Section 識別色一致。
// 純視覺層調整，未變動 pickedSubId 選取、切換至對應 EditorSheet 等既有商業邏輯。
// [2026-07 v2] 承接 v1 末尾待辦：AddSubItemSheet 空狀態原本是系統原生 ContentUnavailableView
// （純圖示 + 文字，無動畫），與本檔案／SubordinateEquipmentView／SubordinateRosterView
// 等既有頁面級空狀態已升級的雙圈脈衝光環（double-pulse ring）規格不一致，是「選擇部屬」
// 這個入口畫面唯一還沒補上動態回饋的角落。改為 emptyState：62pt 雙圈 stroke 光環（外圈
// 1.35→1.62 縮放呼吸 + 內圈延遲 0.3s 錯開）+ 漸層底圓 + 細邊框，圖示與描述文字沿用原
// ContentUnavailableView 的 "person.2.slash" / 引導文案；主題色改用 kind.color（任務＝
// cyan／會議＝indigo／報告＝purple，對齊清單列已套用的識別色慣例），取代原本與 kind
// 無關的系統預設灰。動畫改用可取消的 Task 排程（onAppear 先取消前一個再排新的、
// onDisappear 一併取消歸零），對齊 SubordinateEquipmentView.emptyState 既有寫法，避免
// sheet 快速開關造成動畫殘留閃爍。純視覺層調整，pickedSubId 選取、切換至對應
// EditorSheet 等既有商業邏輯完全未變動。
// （下次美化本檔案時，可留意其餘子頁面是否仍有零星未套用漸層圖示圓／統一 Section 標頭
//   規格的角落）

// MARK: - 美化紀錄（SubordinateItemCard）
// [2026-08 v1] 本檔案最後一處從未美化過的畫面：部屬事項預覽卡（點任務/會議/報告/請假/
//   通用記錄列後彈出的唯讀卡片），titleBlock 圖示圓、field/richBlock 內容區塊皆是本檔案
//   碩果僅存的裸元件（無邊框/陰影/進場動畫），與同檔案其餘章節早已統一的視覺語言脫節：
//   1. titleBlock 44pt 圖示圓：補 Circle().stroke(color.opacity(0.22), lineWidth: 0.75) +
//      .shadow(color: color.opacity(0.18), radius: 5, y: 2)，對齊本檔案 meetingSection 等
//      章節、以及全 App StockDetailView／VehicleView／IncomeView 既有 44pt 圖示圓描邊＋陰影規格。
//   2. titleBlock 標題大字：補 .lineLimit(2) + .minimumScaleFactor(0.7)，任務/會議主題字數
//      不定，避免大字級輔助模式下超長標題被裁切或無限撐高版面。
//   3. field() / richBlock() 內容區塊：補 overlay(RoundedRectangle stroke separator.opacity(0.12))
//      細邊框，對齊本檔案卡片型容器（recordRow／meetingSection 等）皆有的邊界描邊規格，
//      深色模式下不再與背景融為一片。
//   4. cardBody 整體：新增 cardAppeared 進場動畫旗標（opacity 0+offset 12 → 1/0，
//      spring 0.46/0.82），對齊本檔案其餘 sheet／卡片一致採用的淡入進場規格，
//      取代原本無任何動畫、內容瞬間跳出的呈現方式。
//   純視覺層調整，任務/會議/報告/請假/記錄資料讀取、分享（JPG／文字）、@ 標註開啟連結、
//   編輯導頁等既有商業邏輯完全未變動。
//   （下次美化本檔案時，可轉往其他仍留有待辦的畫面）

/// 可從行事曆 / 部屬總覽的「＋」新增的部屬項目類型
enum SubAddKind: String, Identifiable, CaseIterable {
    case task, meeting, report
    /// [v25.692] 幫部屬請假（我的行事曆右上「＋」；選好人之後開既有的請假面板 RecordEditorSheet）
    case leave
    var id: String { rawValue }
    var title: String {
        switch self {
        case .task: return "部屬任務"
        case .meeting: return "部屬會議"
        case .report: return "部屬報告"
        case .leave: return "部屬請假"
        }
    }
    var icon: String {
        switch self {
        case .task: return "checklist"
        case .meeting: return "person.3.fill"
        case .report: return "doc.text.fill"
        case .leave: return "calendar.badge.clock"   // 跟請假面板「請假資訊」那一節同一個圖示
        }
    }
    /// 對齊全檔案「任務＝cyan／會議＝indigo／報告＝purple」識別色慣例（見 CompletedEntry.Kind.color）
    /// [v25.692] 請假＝teal（跟請假面板 RecordEditorSheet.accent 同色）
    var color: Color {
        switch self {
        case .task: return .cyan
        case .meeting: return .indigo
        case .report: return .purple
        case .leave: return .teal
        }
    }
}

/// 兩步驟 Sheet：先選部屬（單一 sheet 內切換內容，避免多 sheet 競態），選完直接進對應編輯器
struct AddSubItemSheet: View {
    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss
    let kind: SubAddKind
    /// [v25.692] 請假的預設日期（我的行事曆選著的那一天；nil＝今天）。任務、會議、報告用不到
    var initialDate: Date? = nil
    @State private var pickedSubId: UUID?
    @State private var emptyIconPulse = false
    @State private var emptyPulseTask: Task<Void, Never>?
    /// [v25.396] 部屬一多，從頭捲到尾找人很花時間
    @State private var query = ""
    /// [v25.709] 幫部屬請假：上一次挑的那一位（只記在這台、只記 id；挑了就記，最後沒存也算——下次多半還是同一位）
    @AppStorage("subAddPicker.lastLeaveSubId") private var lastLeaveSubIdRaw = ""
    /// [v25.709] 特大字級：時數膠囊放到名字下面（放右邊會把名字擠到剩兩個字）
    @Environment(\.dynamicTypeSize) private var typeSize

    /// [v25.709] 一位部屬那一年的請假（照人才矩陣〔統計圖表〕「請假時數」同一套：那一年的請假紀錄加總，沒填時數的一筆算 8 小時；
    /// 不分假別——跟評分扣分用的時數不同，那個不算病假、喪假、公假）
    struct LeaveTally {
        var hours: Double = 0
        var count: Int = 0
    }

    var body: some View {
        if let subId = pickedSubId {
            switch kind {
            case .task:    TaskEditorSheet(subordinateId: subId, editing: nil)
            case .meeting: MeetingEditorSheet(subordinateId: subId, editing: nil)
            case .report:  WeeklyReportEditorSheet(subordinateId: subId, editing: nil)
            // [v25.692] 既有的請假面板（部屬卡片、班表格子按請假開的同一張）；日期先帶行事曆選著的那一天、08:30–17:30
            case .leave:   RecordEditorSheet(subordinateId: subId, type: .leave, editing: nil, initialDate: initialDate)
            }
        } else {
            NavigationStack {
                Group {
                    // [v25.593 轉組織 v2] 挑人清單只列在職的（已轉出的不給新增；judge §3.6）。要退回這一件：改回 lifeStore.subordinates
                    if lifeStore.activeSubordinates.isEmpty {
                        emptyState
                    } else {
                        pickerList
                    }
                }
                .navigationTitle("選擇部屬")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
                }
            }
        }
    }

    // MARK: [v25.396] 挑人清單（可搜尋、依課別分組）

    private var pickerList: some View {
        let groups = groupedSubordinates
        // [v25.709] 幫部屬請假：最上面多兩段（搜尋時收起來，只看搜尋結果）——上一次挑的、今年請假時數最多的前三位；每一列都寫今年請假幾小時
        let isLeave = kind == .leave
        let tallies: [UUID: LeaveTally] = isLeave ? leaveTallies : [:]
        let showQuick = isLeave && query.trimmingCharacters(in: .whitespaces).isEmpty
        let last: Subordinate? = showQuick ? lastLeaveSub : nil
        let top: [Subordinate] = showQuick ? topLeave(tallies) : []
        return List {
            if let last {
                Section {
                    pickerRow(last, leave: tallies[last.id] ?? LeaveTally())
                } header: {
                    quickHeader("上次選的", icon: "clock.arrow.circlepath")
                }
            }
            if !top.isEmpty {
                Section {
                    ForEach(top) { sub in
                        pickerRow(sub, leave: tallies[sub.id])
                    }
                } header: {
                    quickHeader("\(yearLabel)請假時數最多", icon: "chart.bar.fill")
                } footer: {
                    Text("\(String(leaveYear)) 年的請假時數加總，不分假別：病假、喪假、公假也算，跟人才矩陣〔統計圖表〕的「請假時數」一樣，會比評分算進去的請假時數多。沒填時數的一筆算 8 小時。")
                }
            }
            if groups.isEmpty {
                Text("找不到符合「\(query)」的部屬")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(groups, id: \.title) { group in
                Section {
                    ForEach(group.people) { sub in
                        pickerRow(sub, leave: isLeave ? (tallies[sub.id] ?? LeaveTally()) : nil)
                    }
                } header: {
                    HStack(spacing: 6) {
                        // [v25.520] 課別名過長改跑馬燈（原本會折行）
                        MarqueeText(group.title)
                        Text("\(group.people.count)")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .background(kind.color.opacity(0.13))
                            .foregroundStyle(kind.color)
                            .clipShape(Capsule())
                    }
                }
            }
        }
        .searchable(text: $query, prompt: "搜尋姓名、課別、職稱、廠區")
    }

    /// 這位部屬的課別顯示名：優先用連動的部門資料，沒有才用他自己填的文字。
    /// 兩邊都空就歸到「未分課別」，不要讓沒分課的人整批消失。
    private func deptTitle(_ sub: Subordinate) -> String {
        if let did = sub.departmentId,
           let d = lifeStore.departments.first(where: { $0.id == did }) {
            let n = d.name.isEmpty ? d.code : d.name
            if !n.isEmpty { return n }
        }
        let raw = sub.department.trimmingCharacters(in: .whitespaces)
        return raw.isEmpty ? "未分課別" : raw
    }

    /// 搜尋比對：姓名、課別（含連動後的名稱）、職稱、廠區都能打
    private func matches(_ sub: Subordinate) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return true }
        let haystack = [sub.name, sub.department, sub.jobTitle, sub.plantArea, deptTitle(sub)]
            .joined(separator: " ")
            .lowercased()
        return haystack.contains(q)
    }

    /// 依課別分組，組內依姓名排序。
    /// 排序用 localizedStandardCompare 而不是 `<`：中文姓名用字串大小比出來的順序
    /// 是 Unicode 碼位序，看起來像亂排的。
    private var groupedSubordinates: [(title: String, people: [Subordinate])] {
        var buckets: [String: [Subordinate]] = [:]
        // [v25.593 轉組織 v2] 只列在職的（已轉出的收在部屬名單最下面，不給新增）。要退回這一件：改回 lifeStore.subordinates
        for sub in lifeStore.activeSubordinates where matches(sub) {
            buckets[deptTitle(sub), default: []].append(sub)
        }
        return buckets
            .map { (title: $0.key,
                    people: $0.value.sorted {
                        $0.name.localizedStandardCompare($1.name) == .orderedAscending
                    }) }
            .sorted { a, b in
                // 「未分課別」固定排最後，其餘依課別名稱
                if (a.title == "未分課別") != (b.title == "未分課別") {
                    return b.title == "未分課別"
                }
                return a.title.localizedStandardCompare(b.title) == .orderedAscending
            }
    }

    /// [v25.709] 最上面那兩段的標題（同課別標題的字級，前面多一個小圖示）
    private func quickHeader(_ title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(kind.color)
                .accessibilityHidden(true)
            Text(title)
        }
    }

    /// [v25.709] 算哪一年：請假那一天的那一年（我的行事曆選著的那一天；1/2 補記去年 12/30 的假，看的是去年的時數）
    private var leaveYear: Int { ScoreYear.of(initialDate ?? Date()) }
    /// 「今年」；不是今年寫「2026 年」
    private var yearLabel: String { leaveYear == ScoreYear.current ? "今年" : "\(String(leaveYear)) 年" }

    /// [v25.709] 那一年每一位在職部屬的請假（一次算好整批往下傳，不是每一列各掃一次）
    private var leaveTallies: [UUID: LeaveTally] {
        let year = leaveYear
        var out: [UUID: LeaveTally] = [:]
        for sub in lifeStore.activeSubordinates {
            var t = LeaveTally()
            for r in sub.records where r.type == .leave && ScoreYear.contains(r.date, year) {
                t.hours += r.leaveHours ?? 8
                t.count += 1
            }
            if t.count > 0 { out[sub.id] = t }
        }
        return out
    }

    /// [v25.709] 上一次挑的那一位（轉出、被刪了就不列）
    private var lastLeaveSub: Subordinate? {
        guard let id = UUID(uuidString: lastLeaveSubIdRaw) else { return nil }
        return lifeStore.activeSubordinates.first { $0.id == id }
    }

    /// [v25.709] 今年請假時數最多的前三位（一樣多照姓名；今年沒請假的不列）
    private func topLeave(_ tallies: [UUID: LeaveTally]) -> [Subordinate] {
        Array(lifeStore.activeSubordinates
            .filter { (tallies[$0.id]?.hours ?? 0) > 0 }
            .sorted { a, b in
                let ha = tallies[a.id]?.hours ?? 0, hb = tallies[b.id]?.hours ?? 0
                if ha != hb { return ha > hb }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
            .prefix(3))
    }

    /// [v25.709] 「24 小時」「4.5 小時」（先四捨五入到 0.1：時數是秒數換算的，加起來可能差一點點，不要印成 8.0）
    private static func hoursText(_ h: Double) -> String {
        let r = (h * 10).rounded() / 10
        return r.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(r)) 小時" : String(format: "%.1f 小時", r)
    }

    /// [v25.709] 「今年請假 3 次」「今年還沒請假」（不是今年就寫那一年）
    private func leaveLine(_ t: LeaveTally) -> String {
        t.count > 0 ? "\(yearLabel)請假 \(t.count) 次" : "\(yearLabel)還沒請假"
    }

    /// [v25.709] 時數膠囊（VoiceOver 前面已經唸過「今年請假 3 次」，這裡只唸「共 24 小時」）
    private func hoursCapsule(_ t: LeaveTally) -> some View {
        Text(Self.hoursText(t.hours))
            .font(.caption.weight(.bold))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(kind.color.opacity(0.13), in: Capsule())
            .foregroundStyle(kind.color)
            .accessibilityLabel("共 \(Self.hoursText(t.hours))")
    }

    /// leave：幫部屬請假時才有（今年請假幾小時、幾次；今年沒請假＝空的那一份）
    private func pickerRow(_ sub: Subordinate, leave: LeaveTally? = nil) -> some View {
        let ax = typeSize.isAccessibilitySize
        return Button {
            if kind == .leave { lastLeaveSubIdRaw = sub.id.uuidString }   // [v25.709] 記下這次挑的
            pickedSubId = sub.id
        } label: {
            HStack(spacing: 12) {
                // [v1] 36pt 漸層圖示圓 + 陰影 + 細邊框，對齊 recordRow／meetingSection
                // 等本檔案既有清單列規格；色彩用 kind.color（任務＝cyan／會議＝indigo／
                // 報告＝purple），與下方對應編輯器 Section 識別色一致。
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [kind.color.opacity(0.22), kind.color.opacity(0.09)],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 36, height: 36)
                        .shadow(color: kind.color.opacity(0.20), radius: 5, x: 0, y: 2)
                    Circle()
                        .stroke(kind.color.opacity(0.22), lineWidth: 1.0)
                        .frame(width: 36, height: 36)
                    Image(systemName: kind.icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(kind.color)
                }
                VStack(alignment: .leading, spacing: 2) {
                    // [v25.520] 姓名過長改跑馬燈（原本會折行）
                    MarqueeText(sub.name.isEmpty ? "未命名" : sub.name)
                        .foregroundStyle(.primary)
                    let subtitle = rowSubtitle(sub)
                    if !subtitle.isEmpty {
                        // 幫部屬請假：職稱、廠區一行（請假次數另外一行，不會在「今年請／假」中間斷開）；任務、會議、報告照舊
                        Text(subtitle).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(leave == nil ? nil : (ax ? 3 : 1))
                    }
                    // [v25.709] 那一年請假幾次；特大字級時時數膠囊也放這裡
                    if let leave {
                        Text(leaveLine(leave)).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(ax ? 3 : 1)
                        if ax && leave.count > 0 { hoursCapsule(leave) }
                    }
                }
                .layoutPriority(1)
                Spacer(minLength: 4)
                // [v25.709] 那一年請假總時數（幫部屬請假時才有；那一年沒請假不放）
                if let leave, leave.count > 0, !ax { hoursCapsule(leave) }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 字串在 ViewBuilder 外組好。課別已經是區塊標題了，這裡改列職稱與廠區。
    private func rowSubtitle(_ sub: Subordinate) -> String {
        [sub.jobTitle, sub.plantArea]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    // MARK: 空狀態（雙圈脈衝，對齊 SubordinateEquipmentView.emptyState 規格）

    /// [v25.593 轉組織 v2] 部屬都轉出了（挑人清單只列在職的，名單只剩最下面「已轉出」）：不叫人「先新增部屬」。
    /// 一位部屬都沒有的時候跟以前一字不差。要退回這一件：emptyState 兩行 Text 改回原本的字，刪這兩支
    private var emptyTitle: String {
        lifeStore.subordinates.isEmpty ? "尚無部屬" : "目前沒有在職的部屬"
    }

    private var emptyNote: String {
        if lifeStore.subordinates.isEmpty { return "請先在『部屬』頁新增部屬，才能建立\(kind.title)" }
        return "已轉出的同仁收在『部屬』頁最下面「已轉出」；要再交事情給這位同仁，先打開卡片按〔回到我的部屬〕"
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .stroke(kind.color.opacity(emptyIconPulse ? 0 : 0.28), lineWidth: 1.5)
                    .frame(width: 62, height: 62)
                    .scaleEffect(emptyIconPulse ? 1.35 : 1.0)
                    .animation(.easeOut(duration: 2.0).repeatForever(autoreverses: false), value: emptyIconPulse)
                Circle()
                    .stroke(kind.color.opacity(emptyIconPulse ? 0 : 0.14), lineWidth: 1)
                    .frame(width: 62, height: 62)
                    .scaleEffect(emptyIconPulse ? 1.62 : 1.0)
                    .animation(.easeOut(duration: 2.0).delay(0.3).repeatForever(autoreverses: false), value: emptyIconPulse)
                Circle()
                    .fill(LinearGradient(colors: [kind.color.opacity(0.16), kind.color.opacity(0.06)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 48, height: 48)
                    .overlay(Circle().stroke(kind.color.opacity(0.22), lineWidth: 1))
                Image(systemName: "person.2.slash")
                    .font(.system(size: 20, weight: .light)).foregroundStyle(kind.color.opacity(0.75))
            }
            .onAppear {
                emptyIconPulse = false
                emptyPulseTask?.cancel()
                emptyPulseTask = Task {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    guard !Task.isCancelled else { return }
                    emptyIconPulse = true
                }
            }
            .onDisappear {
                emptyPulseTask?.cancel()
                emptyIconPulse = false
            }
            Text(emptyTitle).font(.caption).foregroundStyle(.secondary)
            Text(emptyNote)
                .font(.caption2).foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }
}

// MARK: - 會議編輯 Sheet

// MARK: - 美化紀錄（MeetingEditorSheet／TaskEditorSheet／WeeklyReportEditorSheet）
// [2026-07 v2] 承接 RecordEditorSheet 上一版美化紀錄（[2026-07 v1]）末尾提及的待辦項目：
// 本次為這三個編輯 Sheet 補齊與 RecordEditorSheet 相同的統一 Section 標題規格
// （4pt 漸層色條 + 圖示 + .subheadline.bold，取代純文字 Section(標題) 字串），
// 主題色沿用各自項目在主畫面列表列（meetingSection／taskSection／weeklyReportSection）
// 已使用的識別色：會議＝indigo、任務＝cyan、報告＝purple；備註區一律用中性灰
// （對齊 RecordEditorSheet 備註區 tint: Color(.systemGray2) 的既有規格）。
// 另外會議項目清單原本無空狀態提示，新增時畫面會顯得空白，補上一列輕量文字提示。
// 純視覺層調整，未變動任何儲存／刪除／指派/週期換算等既有商業邏輯。
// [2026-07 v3] 承接上一版（v2）末尾待辦：TaskEditorSheet／WeeklyReportEditorSheet
// 的「標記為已完成」Toggle Section 原本是全檔唯一沒有 header 的 Section，
// 補上 editorSectionHeader("完成狀態", icon: "checkmark.seal.fill", tint: .green)，
// 綠色呼應 Toggle 開啟時的勾選綠，與 isCompleted 狀態語意一致；純視覺層調整，
// $isCompleted binding／save() 寫回 completedAt 等既有商業邏輯完全未變動。
// （「本檔案其餘尚未套用漸層圖示圓規格的次要清單列」已於 AddSubItemSheet [2026-07 v1]
//   處理完成，下次美化本檔案時可轉往其他仍留有待辦的畫面）
// [2026-08 v25.99] 本次美化方向（RecordEditorSheet／MeetingEditorSheet／TaskEditorSheet／
// WeeklyReportEditorSheet 工具列儲存按鈕補齊載入狀態）：
//   • 這四個編輯 Sheet 的 save() 皆自帶 isSaving 忙碌守衛（disabled(isSaving)）避免快速連點
//     造成重複紀錄，但按鈕本身在存檔期間毫無視覺提示。比照 GradeTitleView v25.95／
//     SubordinateView v25.94 等全 App 儲存按鈕載入狀態規格，於按鈕左側補上
//     HStack { if isSaving { ProgressView().scaleEffect(0.7).tint(.green) }；Button(...) }。
//   • 純視覺層調整，四個 save()／deleteRecord()／deleteMeeting()／deleteTask()／
//     deleteReport() 內部守衛判斷與請假時數計算、任務換人指派等既有商業邏輯完全未變動。
//   • 全 App 同型待辦清單（v25.96 OrganizationView 紀錄）已剩 MyCalendarView／
//     LifeFinanceView／ResumeView／ChildDetailView，下次可依序比照補齊。

struct MeetingEditorSheet: View {
    /// [v25.455] 說明一次寫成單一字串常數，不要在 Text(...) 裡用 + 串接
    static let meetingReminderFootnote =
        "這裡設的是整場會議的預設。**每一場都會提醒**——包含臨時加開的那些；"
        + "被取消的場次不會，改過期的場次用改過的時間。"
        + "某一場要不一樣（例如加開的那場想提前一小時準備），點開那一場單獨改即可。"
        + "往後 30 天內的場次會先排好，之後每次打開 App 會自動往後補。"
        + "鬧鐘模式一次只掛最近幾場（系統對鬧鐘數量有上限），所以長假不開 App 回來後，"
        + "請先打開一次 App 讓它補上。"

    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss

    let subordinateId: UUID
    var editing: SubordinateMeeting?

    @State private var topic = ""
    @State private var createdAt = Date()
    @State private var date = Date()
    @State private var durationText = "60"
    @State private var hasRecurrence = false
    @State private var frequency: MeetingRecurrence = .weekly
    /// 1=週日 … 7=週六
    @State private var weekdays: Set<Int> = []
    @State private var hasRuleEnd = false
    @State private var ruleEndDate = Date()
    @State private var items: [MeetingItem] = []
    @State private var occurrences: [MeetingOccurrence] = []
    @State private var note = ""
    @State private var isSaving = false
    /// [v25.332] 會議負責人（可移交給其他部屬）
    @State private var assignedSubId = UUID()
    /// [v25.589 轉組織 v0b①・v0a §5-5①] 打開那一刻「會議負責人」的值。卡片〔編輯〕開著的時候被移交，卡片重畫會用
    /// liveMeeting 重新 init 這一頁：subordinateId 變成新的持有人、assignedSubId（@State）還是原人——
    /// 拿 subordinateId 比會把「沒動」當成換人、存檔搬回原人。一律跟這個比（assignChanged）。同 TaskEditorSheet v0a⑦。
    @State private var openedSubId: UUID?
    /// [v25.589 轉組織 v0b①] 打開那一刻的那一筆會議（存檔時跟它比，只寫改過的欄位；LifeStore.mergedMeetingEdit）
    @State private var openedMeeting: SubordinateMeeting?
    /// [v25.589 轉組織 v0b①] 換人前要問的那一句（nil＝沒在問）
    @State private var moveNotice: HandoffNotice?
    /// [v25.391] 關聯機台（可多台）。掛在整場會議上，不是逐個議程項目。
    @State private var linkedEquipmentIds: [UUID] = []
    /// [v25.455] 開會前多久提醒（部屬會議在此之前完全沒有提醒）
    @State private var reminder: EventReminder = .none
    /// [v25.455] 用通知還是鬧鐘。nil＝跟隨設定頁的全域預設。
    @State private var alertStyle: MeetingAlertStyle?
    /// 正在編輯的場次（以原定日期為鍵）。用 .sheet(item:) 開——本檔案的 Sheet 一律走這個模式。
    @State private var editingOccurrence: DateBox?
    /// 正在新增的臨時場次（規則之外加開的一場），值是預設的開會時間
    @State private var creatingAdHoc: DateBox?
    /// 正在挑負責人的項目 id。狀態放這裡、.sheet 掛在 Form 根層——
    /// 掛在 Form 的 Section 上會讓外層編輯頁被一併收掉（見 MeetingItemsEditor 註解）。
    @State private var pickingAssigneeFor: IDBox?
    /// 有加開場次時，主場次（原本的會議時間＋議程）收進場次清單的第一個子項目，
    /// 點它開這個子頁編輯（使用者需求：版面與加開場次一致）
    @State private var showBaseSessionEditor = false

    /// 沒開週期但有加開場次 → 場次清單模式（主場次＋加開場次並列）
    private var hasAdHoc: Bool { occurrences.contains(where: \.isAdHoc) }

    /// [v25.589 轉組織 v0b①] 「會議負責人」有沒有動過：跟打開那一刻比（不跟會被重新 init 的 subordinateId 比）
    private var assignChanged: Bool { assignedSubId != (openedSubId ?? subordinateId) }

    /// 負責人姓名快取：sideRolePersonCandidates() 每次呼叫都會重建三種來源、做去重與排序，
    /// 直接在每一列裡呼叫會讓打字時每個字元都重算一次全公司名單。
    /// 編輯頁開著的期間人員名單不會變，所以 onAppear 建一次就好。
    @State private var peopleIndex: [UUID: SideRolePersonCandidate] = [:]

    /// 統一 Section 標題：4pt 漸層色條 + 圖示 + 粗體文字，對齊 RecordEditorSheet.editorSectionHeader 規格。
    private func editorSectionHeader(_ title: String, icon: String, tint: Color = .indigo) -> some View {
        HStack(spacing: 8) {
            Capsule()
                .fill(LinearGradient(colors: [tint, tint.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                .frame(width: 4, height: 16)
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
            Text(title)
                .font(.subheadline.weight(.bold))
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                // 會議資訊＝這個 Task 本身（名稱／何時立的／備註），與「什麼時候開」分開。
                Section {
                    TextField("Task 名稱", text: $topic)
                    HStack {
                        Text("產生時間")
                        Spacer()
                        FiveMinuteDateTimePicker(selection: $createdAt).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("備註").font(.caption).foregroundStyle(.secondary)
                        MentionTextField(text: $note, placeholder: "選填（可打 @ 標註人員）",
                                         people: lifeStore.mentionPickPeople())
                    }
                } header: {
                    editorSectionHeader("會議資訊", icon: "person.badge.clock")
                }

                // 沒開週期但有加開場次：主場次（原本的會議時間＋議程）與加開場次
                // 收進同一個「場次」清單，主場次列第一個子項目，版面一致；
                // 其餘情況維持原本的攤平版面（時間與議程直接顯示，不多一層）。
                if !hasRecurrence && hasAdHoc {
                    AnyView(unifiedSessionSection)
                    Section {
                        Toggle("設定週期", isOn: $hasRecurrence)
                        recurrenceControls
                    } header: {
                        editorSectionHeader("週期", icon: "repeat")
                    }
                } else {
                    Section {
                        HStack {
                            Text("開始時間")
                            Spacer()
                            FiveMinuteDateTimePicker(selection: $date).fixedSize()
                        }
                        HStack {
                            TextField("會議長度", text: $durationText).keyboardType(.numberPad)
                            Text("分鐘").foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("結束時間").foregroundStyle(.secondary)
                            Spacer()
                            Text(MeetingTimeFormat.rangeText(start: date, minutes: Int(durationText) ?? 60))
                                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                                .foregroundStyle(.indigo)
                        }
                        Toggle("設定週期", isOn: $hasRecurrence)
                        recurrenceControls
                    } header: {
                        editorSectionHeader("會議時間", icon: "calendar.badge.clock")
                    }

                    if hasRecurrence {
                        AnyView(occurrenceSection)
                    } else {
                        MeetingItemsEditor(items: $items, peopleIndex: peopleIndex,
                                           pickingAssigneeFor: $pickingAssigneeFor)
                        AnyView(adHocSection)
                    }
                }

                // [v25.455] 開會提醒。部屬會議在此之前完全沒有提醒欄位——
                // 它只會出現在時間軸與靈動島上，不會主動叫你。
                Section {
                    Picker("提前提醒", selection: $reminder) {
                        ForEach(EventReminder.allCases) { r in
                            Text(r.displayName).tag(r)
                        }
                    }
                    if reminder != .none {
                        MeetingAlertStylePicker(selection: $alertStyle)
                    }
                } header: {
                    editorSectionHeader("提醒", icon: "bell.badge", tint: .orange)
                } footer: {
                    Text(reminder == .none
                         ? "預設不提醒。週期會議設了提醒之後，每一場都會提醒（被取消的場次不會）。"
                         : Self.meetingReminderFootnote)
                }

                Section {
                    EquipmentLinkField(selection: $linkedEquipmentIds,
                                       preferredOwnerId: subordinateId)
                } header: {
                    editorSectionHeader("關聯機台", icon: "gearshape.2.fill", tint: .teal)
                } footer: {
                    Text(WeeklyReportEditorSheet.equipmentFootnote)
                }

                // [v25.332] 會議也能移交給其他部屬（比照任務編輯的「指派人員」）：
                // 原本會議只能掛在開會時選的那個人身上，掛錯人只能刪掉重建。
                // [v25.593 轉組織 v2] 挑人清單：在職的＋現在選著的那位（已轉出的會議打開來不會變空白；pickableSubordinates）。
                // 要退回這一件：ForEach 改回 lifeStore.subordinates
                Section {
                    Picker(selection: $assignedSubId) {
                        ForEach(lifeStore.pickableSubordinates(keeping: assignedSubId)) { s in
                            Text(s.name.isEmpty ? "未命名" : s.name).tag(s.id)
                        }
                    } label: {
                        Label("會議負責人", systemImage: "person.crop.circle.badge.checkmark")
                    }
                } header: {
                    editorSectionHeader("指派人員", icon: "person.crop.circle.badge.checkmark")
                } footer: {
                    // [v25.589 轉組織 v0b①] 原本：assignedSubId != subordinateId；字原本「議程項目的負責人設定不變」
                    if assignChanged {
                        Text("儲存後整場會議（含所有場次與議程項目）會移交給所選人員；已指派的議程負責人不變。")
                    }
                }

                if editing != nil {
                    Section {
                        Button(role: .destructive) { deleteMeeting() } label: { Label("刪除會議", systemImage: "trash") }
                    }
                }
            }
            .navigationTitle(editing != nil ? "編輯會議" : "新增會議")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    // [美化 v25.99] 存檔中顯示同色 ProgressView，對齊 RecordEditorSheet／
                    // GradeTitleView v25.95 等 isSaving 忙碌守衛按鈕載入狀態規格。
                    HStack(spacing: 6) {
                        if isSaving {
                            ProgressView().scaleEffect(0.7).tint(.green)
                        }
                        Button(editing != nil ? "儲存" : "新增") { save() }
                            .bold().foregroundStyle(.green)
                            .disabled(topic.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
                    }
                }
            }
            .sheet(item: $editingOccurrence) { box in
                MeetingOccurrenceEditor(scheduledDate: box.id,
                                        durationMinutes: Int(durationText) ?? 60,
                                        occurrence: occurrences.first { $0.scheduledDate == box.id },
                                        peopleIndex: peopleIndex,
                                        meetingReminderMinutes: reminder.rawValue,
                                        onSave: applyOccurrence)
                    .appStores()
            }
            .sheet(item: $creatingAdHoc) { box in
                MeetingOccurrenceEditor(scheduledDate: box.id,
                                        durationMinutes: Int(durationText) ?? 60,
                                        occurrence: nil,
                                        peopleIndex: peopleIndex,
                                        isAdHoc: true,
                                        meetingReminderMinutes: reminder.rawValue,
                                        onSave: applyOccurrence)
                    .appStores()
            }
            .sheet(isPresented: $showBaseSessionEditor) {
                MeetingBaseSessionEditor(date: $date, durationText: $durationText,
                                         items: $items, peopleIndex: peopleIndex)
                    .appStores()
            }
            .sheet(item: $pickingAssigneeFor) { box in
                NavigationStack {
                    MeetingAssigneePicker(
                        initial: items.first { $0.id == box.id }?.assigneeIds ?? [],
                        onDone: { ids in
                            guard let idx = items.firstIndex(where: { $0.id == box.id }) else { return }
                            items[idx].assigneeIds = ids
                        }
                    )
                }
                .appStores()
            }
            // 切換週期時就把議程項目搬到該去的地方：不重複的會議項目住在 items，
            // 有週期的會議住在各場次。等到存檔才搬的話，切換後畫面會先變成空的、
            // 存完又冒回來，使用者會以為資料掉了。
            .onChange(of: hasRecurrence) { _, on in
                if on {
                    guard !items.isEmpty else { return }
                    occurrences.append(MeetingOccurrence(scheduledDate: date, items: items))
                    items = []
                } else {
                    // 只把「規則生的」場次項目併回 items；臨時加開的場次保留原樣——
                    // 它們在沒有週期的模式下照樣存在（加開場次區），拆掉等於把
                    // 使用者親手加的那幾場砍成一團混在一起的項目清單。
                    items.append(contentsOf: occurrences.filter { !$0.isAdHoc }.flatMap(\.items))
                    occurrences.removeAll { !$0.isAdHoc }
                }
            }
            .onAppear {
                peopleIndex = Dictionary(lifeStore.sideRolePersonCandidates().map { ($0.id, $0) },
                                         uniquingKeysWith: { a, _ in a })
                assignedSubId = subordinateId
                openedSubId = subordinateId   // [v25.589 轉組織 v0b①] 打開那一刻的「會議負責人」
                if let e = editing {
                    topic = e.topic; date = e.date; createdAt = e.createdAt
                    durationText = "\(e.durationMinutes)"
                    if let r = e.rule {
                        hasRecurrence = true
                        frequency = r.frequency
                        weekdays = Set(r.weekdays)
                        if let end = r.endDate { hasRuleEnd = true; ruleEndDate = end }
                    }
                    items = e.items; note = e.note; occurrences = e.occurrences
                    linkedEquipmentIds = e.linkedEquipmentIds.filter { id in
                        lifeStore.equipmentPool.contains { $0.id == id }
                    }
                    reminder = EventReminder(rawValue: e.reminderMinutes) ?? .none
                    alertStyle = e.alertStyle
                    if openedMeeting == nil { openedMeeting = e }   // [v25.589 轉組織 v0b①] 只記一次
                } else {
                    // 新會議：預設時間用排程時段（整點/半點，過 18:00 則隔天 09:30）
                    date = FiveMinuteDateTimePicker.defaultSchedulingTime()
                    createdAt = Date()
                    ruleEndDate = Calendar.current.date(byAdding: .month, value: 3, to: Date()) ?? Date()
                }
            }
        }
        .modifier(HandoffNoticeAlert(notice: $moveNotice, onConfirm: { confirmMove() }))
    }

    // MARK: 週期規則

    private var currentRule: MeetingRecurrenceRule? {
        guard hasRecurrence else { return nil }
        return MeetingRecurrenceRule(frequency: frequency,
                                     weekdays: weekdays.sorted(),
                                     endDate: hasRuleEnd ? ruleEndDate : nil)
    }

    /// 週期設定控制（頻率／星期幾／結束日期）。攤平版面與場次清單版面共用，
    /// 抽出來避免兩邊各長一份慢慢歪掉。
    @ViewBuilder
    private var recurrenceControls: some View {
        if hasRecurrence {
            Picker("重複頻率", selection: $frequency) {
                ForEach(MeetingRecurrence.allCases) { Text($0.rawValue).tag($0) }
            }
            if frequency == .weekly || frequency == .biweekly {
                VStack(alignment: .leading, spacing: 6) {
                    Text("星期幾（不選＝沿用開始日的星期）")
                        .font(.caption).foregroundStyle(.secondary)
                    AnyView(weekdayChips)
                }
            }
            Toggle("設定結束日期", isOn: $hasRuleEnd)
            if hasRuleEnd {
                DatePicker("重複到", selection: $ruleEndDate, displayedComponents: .date)
            } else {
                Text("未設結束日期時，下方只列出未來三個月的場次。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private static let weekdayLabels = ["日", "一", "二", "三", "四", "五", "六"]

    private var weekdayChips: some View {
        HStack(spacing: 6) {
            ForEach(1...7, id: \.self) { wd in
                let on = weekdays.contains(wd)
                Button {
                    if on { weekdays.remove(wd) } else { weekdays.insert(wd) }
                } label: {
                    Text(Self.weekdayLabels[wd - 1])
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .background(on ? Color.indigo : Color(.tertiarySystemFill), in: Circle())
                        .foregroundStyle(on ? Color.white : Color.primary)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: 場次列表

    /// 用目前編輯中的內容組出一份暫時的會議，借它的展開邏輯算場次。
    /// 存檔前就要看得到場次，所以不能等寫進 store 才展開。
    private var draftMeeting: SubordinateMeeting {
        SubordinateMeeting(id: editing?.id ?? UUID(), topic: topic, date: date,
                           durationMinutes: Int(durationText) ?? 60,
                           rule: currentRule, items: items, note: note,
                           createdAt: createdAt, occurrences: occurrences,
                           linkedEquipmentIds: linkedEquipmentIds,
                           reminderMinutes: reminder.rawValue,
                           alertStyleRaw: alertStyle?.rawValue)
    }

    /// 場次清單的顯示窗：只列「七天前」之後的場次，最多 40 筆。
    /// 一個開了兩年的每週會議展開後上百場，全列出來會把編輯頁淹掉。
    private var visibleOccurrences: [ResolvedMeetingOccurrence] {
        let cal = Calendar.current
        let horizon = cal.date(byAdding: .month, value: 3, to: Date()) ?? Date()
        let floor = cal.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        let all = draftMeeting.expandedOccurrences(from: floor, horizon: horizon)
        let kept = all.filter { $0.date >= floor || $0.isMaterialised }
        return Array(kept.prefix(40))
    }

    @ViewBuilder
    private var occurrenceSection: some View {
        let list = visibleOccurrences
        Section {
            if list.isEmpty {
                Text("目前的週期設定沒有產生任何場次。若有指定星期幾，請確認開始日期之後有符合的日子。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(list) { occ in
                Button { editingOccurrence = DateBox(id: occ.scheduledDate) } label: {
                    occurrenceRow(occ)
                }
                .buttonStyle(.plain)
            }
            Button {
                creatingAdHoc = DateBox(id: FiveMinuteDateTimePicker.defaultSchedulingTime())
            } label: {
                Label("新增臨時場次", systemImage: "calendar.badge.plus").foregroundStyle(.indigo)
            }
        } header: {
            editorSectionHeader("場次（\(list.count)）", icon: "calendar.day.timeline.left")
        } footer: {
            Text("每一場各有自己的議程項目。點一場可以編輯項目、改期或取消那一場，不影響其他場次。臨時場次是在週期之外加開的一場，日期時間自由指定。")
                .font(.caption2)
        }
    }

    private func occurrenceRow(_ occ: ResolvedMeetingOccurrence) -> some View {
        let done = occ.items.filter(\.isCompleted).count
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(MeetingTimeFormat.dateTime24.string(from: occ.date))
                        .font(.subheadline.weight(.medium))
                        .strikethrough(occ.isCancelled, color: .secondary)
                        .foregroundStyle(occ.isCancelled ? Color.secondary : Color.primary)
                    if occ.isCancelled { occurrenceBadge("已取消", .red) }
                    else if occ.isMoved { occurrenceBadge("已改期", .orange) }
                    if occ.isAdHoc { occurrenceBadge("臨時", .indigo) }
                    // [v25.458] 這一場單獨設了提醒。沒有這顆徽章的話，
                    // 覆寫過的場次在清單上跟其他場完全長得一樣，看不出來。
                    if let text = sessionReminderBadge(occ) { occurrenceBadge(text, .orange) }
                }
                HStack(spacing: 8) {
                    if occ.isMoved {
                        Text("原定 \(MeetingTimeFormat.dateTime24.string(from: occ.scheduledDate))")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    if occ.items.isEmpty {
                        Text("尚無議程").font(.caption2).foregroundStyle(.tertiary)
                    } else {
                        Text("議程 \(done)/\(occ.items.count)")
                            .font(.caption2)
                            .foregroundStyle(done == occ.items.count ? Color.green : Color.secondary)
                    }
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    /// 這一場的提醒徽章文字；沒有單獨設過就回 nil（跟隨會議，不必標）
    private func sessionReminderBadge(_ occ: ResolvedMeetingOccurrence) -> String? {
        guard let o = occurrences.first(where: { $0.scheduledDate == occ.scheduledDate }),
              let mins = o.reminderMinutes else { return nil }
        let r = EventReminder(rawValue: mins) ?? .none
        return r == .none ? "不提醒" : "提醒 " + r.displayName
    }

    private func occurrenceBadge(_ text: String, _ tint: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(tint.opacity(0.14), in: Capsule())
            .foregroundStyle(tint)
    }

    /// 沒開週期時的「加開場次」：不必先設週期也能加額外的會議時間，
    /// 每一場有自己的日期時間與議程項目（使用者需求 v25.237）。
    @ViewBuilder
    private var adHocSection: some View {
        let list = occurrences.filter(\.isAdHoc).sorted { $0.effectiveDate < $1.effectiveDate }
        Section {
            ForEach(list) { occ in
                Button { editingOccurrence = DateBox(id: occ.scheduledDate) } label: {
                    occurrenceRow(resolvedAdHoc(occ))
                }
                .buttonStyle(.plain)
            }
            Button {
                creatingAdHoc = DateBox(id: FiveMinuteDateTimePicker.defaultSchedulingTime())
            } label: {
                Label("加開一場", systemImage: "calendar.badge.plus").foregroundStyle(.indigo)
            }
        } header: {
            editorSectionHeader("加開場次" + (list.isEmpty ? "" : "（\(list.count)）"),
                                icon: "calendar.badge.plus")
        } footer: {
            Text("臨時需要多開一場時用這裡，不必設定週期。每一場有自己的時間與議程項目。")
                .font(.caption2)
        }
    }

    /// 場次清單模式（沒開週期但有加開場次）：主場次列第一個子項目，
    /// 點開子頁編輯原本的會議時間與議程；加開場次接在後面，版面一致。
    @ViewBuilder
    private var unifiedSessionSection: some View {
        let list = occurrences.filter(\.isAdHoc).sorted { $0.effectiveDate < $1.effectiveDate }
        Section {
            Button { showBaseSessionEditor = true } label: { baseSessionRow }
                .buttonStyle(.plain)
            ForEach(list) { occ in
                Button { editingOccurrence = DateBox(id: occ.scheduledDate) } label: {
                    occurrenceRow(resolvedAdHoc(occ))
                }
                .buttonStyle(.plain)
            }
            Button {
                creatingAdHoc = DateBox(id: FiveMinuteDateTimePicker.defaultSchedulingTime())
            } label: {
                Label("加開一場", systemImage: "calendar.badge.plus").foregroundStyle(.indigo)
            }
        } header: {
            editorSectionHeader("場次（\(list.count + 1)）", icon: "calendar.day.timeline.left")
        } footer: {
            Text("主場次是這個會議原本的時間與議程；每一場（含加開）各有自己的時間與議程項目，點一場進入編輯。")
                .font(.caption2)
        }
    }

    /// 主場次列：外觀比照 occurrenceRow（時間＋議程進度＋徽章）
    private var baseSessionRow: some View {
        let done = items.filter(\.isCompleted).count
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(MeetingTimeFormat.dateTime24.string(from: date))
                        .font(.subheadline.weight(.medium))
                    occurrenceBadge("主場次", .teal)
                }
                if items.isEmpty {
                    Text("尚無議程").font(.caption2).foregroundStyle(.tertiary)
                } else {
                    Text("議程 \(done)/\(items.count)")
                        .font(.caption2)
                        .foregroundStyle(done == items.count ? Color.green : Color.secondary)
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    /// 把原始覆寫包成顯示用的展開結果（加開場次列共用 occurrenceRow 的外觀）
    private func resolvedAdHoc(_ o: MeetingOccurrence) -> ResolvedMeetingOccurrence {
        ResolvedMeetingOccurrence(scheduledDate: o.scheduledDate, date: o.effectiveDate,
                                  isCancelled: o.isCancelled, isMoved: o.movedTo != nil,
                                  items: o.items, isMaterialised: true, isAdHoc: o.isAdHoc)
    }

    /// 場次編輯完成後寫回。全部清空的場次直接回收，不留空殼在存檔裡。
    private func applyOccurrence(_ updated: MeetingOccurrence) {
        if let idx = occurrences.firstIndex(where: { $0.scheduledDate == updated.scheduledDate }) {
            if updated.isMeaningful { occurrences[idx] = updated }
            else { occurrences.remove(at: idx) }
        } else if updated.isMeaningful {
            occurrences.append(updated)
        }
    }

    private func save() {
        guard !isSaving else { return }
        let meeting = formMeeting
        // [v25.589 轉組織 v0b①・v0a §5-5①] 既有會議：存到這場會議現在的持有人身上（開著的時候被移交走了也不搬回原人）、
        // 只寫改過的欄位、「會議負責人」有換才搬（一次存檔）；換人前先問一句。（要退回這一件：刪掉這個 if。）
        if let e = editing {
            let holderId = lifeStore.meetingHolderId(e.id, preferring: subordinateId) ?? subordinateId
            let moveTo = moveTarget(holderId: holderId)
            if let to = moveTo, let n = lifeStore.meetingMoveNotice(e.id, from: holderId, to: to) {
                moveNotice = n
                return
            }
            commitEdit(meeting, holderId: holderId, moveTo: moveTo)
            return
        }
        isSaving = true
        // 新會議：照舊掛在「會議負責人」選的那位身上
        //（原本「先從原負責人移除、同 id 就地換」對新會議都不會發生，結果一樣）
        guard var target = lifeStore.subordinates.first(where: { $0.id == assignedSubId }) else { dismiss(); return }
        target.meetings.append(meeting)
        lifeStore.update(target)
        rebuildReminders()
        dismiss()
    }

    /// 存檔用的會議（原本 save 裡那一段，一字不改）。
    /// items ⇄ 場次的搬動已經在切換「設定週期」的當下就做掉了（見 onChange），這裡不再搬一次，否則會搬兩遍。
    private var formMeeting: SubordinateMeeting {
        var meeting = SubordinateMeeting(
            id: editing?.id ?? UUID(),
            topic: topic.trimmingCharacters(in: .whitespaces),
            date: date, durationMinutes: Int(durationText) ?? 60,
            rule: currentRule,
            items: items, note: note.trimmingCharacters(in: .whitespaces),
            createdAt: createdAt, occurrences: occurrences,
            linkedEquipmentIds: linkedEquipmentIds,
            reminderMinutes: reminder.rawValue,
            alertStyleRaw: alertStyle?.rawValue
        )
        meeting.pruneOccurrences()
        return meeting
    }

    /// [v25.589 轉組織 v0b①] 「會議負責人」有換、而且換的不是現在的持有人＝要搬
    private func moveTarget(holderId: UUID) -> UUID? {
        (assignChanged && assignedSubId != holderId) ? assignedSubId : nil
    }

    /// [v25.589 轉組織 v0b①] 真的存：LifeStore.saveMeetingFromEditor（只寫改過的欄位、要換人一起換，一次存檔）；會議通知照舊整批重排
    private func commitEdit(_ meeting: SubordinateMeeting, holderId: UUID, moveTo: UUID?) {
        isSaving = true
        lifeStore.saveMeetingFromEditor(meeting, opened: openedMeeting, holderId: holderId, moveTo: moveTo)
        rebuildReminders()
        dismiss()
    }

    /// [v25.589 轉組織 v0b①] 確認框按〔一起換〕〔換〕：確認框收起、下一個 runloop 才寫 store
    private func confirmMove() {
        guard !isSaving, let e = editing else { return }
        let holderId = lifeStore.meetingHolderId(e.id, preferring: subordinateId) ?? subordinateId
        let moveTo = moveTarget(holderId: holderId)
        let meeting = formMeeting
        DispatchQueue.main.async { commitEdit(meeting, holderId: holderId, moveTo: moveTo) }
    }

    private func deleteMeeting() {
        guard !isSaving else { return }
        // [v25.589 轉組織 v0b①] 從這場會議現在的持有人身上刪（開著的時候被移交走了也刪得到；同 v0a 任務刪除）
        // （要退回這一件：holderId 換回 subordinateId。）
        guard let e = editing else { dismiss(); return }
        let holderId = lifeStore.meetingHolderId(e.id, preferring: subordinateId) ?? subordinateId
        guard var sub = lifeStore.subordinates.first(where: { $0.id == holderId }) else { dismiss(); return }
        isSaving = true
        sub.meetings.removeAll { $0.id == e.id }
        lifeStore.update(sub)
        rebuildReminders()
        dismiss()
    }

    /// [v25.455] 整批重排提醒。
    ///
    /// 不做增量（「只排這一場」）有兩個理由：改一場週期會議會動到它所有場次；
    /// 而鬧鐘沒有「按來源取消」的介面（排的時候 id 是現場產生的），
    /// 只有整批重建才能把舊的清乾淨。整批重算是純記憶體計算，很便宜。
    private func rebuildReminders() {
        let events = lifeStore.personalEvents
        let subs = lifeStore.subordinates
        let trips = lifeStore.tripPlans
        Task { await ReminderCenter.rebuildAll(events: events, subordinates: subs,
                                               tripPlans: trips) }
    }
}

// MARK: - 議程項目編輯（會議本身與各場次共用）

/// 以原定日期當 id 的 .sheet(item:) 包裝。UUID 不是 Identifiable，Date 也不是。
struct DateBox: Identifiable { let id: Date }

/// 議程項目清單的編輯區塊。抽成獨立的 View 有兩個理由：
///   1. 不重複會議（項目在 meeting.items）與週期會議的單一場次（項目在
///      occurrence.items）要用同一份 UI，否則兩邊會慢慢長歪。
///   2. 挑負責人的 sheet 狀態跟著清單走，放在外層會讓兩處各維護一份。
/// 「這筆同時是某個兼任職務的待辦」徽章。
/// 使用者看到它才會知道：這裡打勾兼任那邊也會完成，而且評分不會被算兩次。
struct SideRoleLinkBadge: View {
    let back: SideRoleBackLink
    @EnvironmentObject var lifeStore: LifeStore

    var body: some View {
        let name = lifeStore.milestones.first { $0.id == back.roleId }?
            .sideRoleName?.trimmingCharacters(in: .whitespaces) ?? ""
        HStack(spacing: 3) {
            Image(systemName: "link")
                .font(.system(size: 7))
            Text(name.isEmpty ? "兼任職務" : name)
        }
        .font(.caption2.weight(.semibold))
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(Color.indigo.opacity(0.12))
        .foregroundStyle(.indigo)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Color.indigo.opacity(0.22), lineWidth: 0.6))
    }
}

/// ⚠️ 這是一個「整段 Section」的元件，要直接放在 Form 底下，不要再包一層 Section。
///    包在別人的 Section 裡的話，SwiftUI 會把它整組壓成單一列。
struct MeetingItemsEditor: View {
    @Binding var items: [MeetingItem]
    var title: String = "會議項目"
    var icon: String = "checklist"
    /// 由外層 onAppear 建好傳入：sideRolePersonCandidates() 每次呼叫都會重建
    /// 三種來源、去重與排序，放在每一列裡呼叫會讓打字時每個字元都重算全公司名單。
    let peopleIndex: [UUID: SideRolePersonCandidate]
    /// 挑負責人的彈頁狀態**由外層編輯頁持有**、.sheet 掛在編輯頁根層。
    /// ⚠️ 曾把 .sheet 掛在這個 Section 上（v25.229）：Form 的列由 UIKit 代管，
    /// 從列層級發起 sheet 會讓系統向上找錯簡報來源，彈出挑人頁的同時把
    /// 外層的會議編輯頁一併收掉——使用者按「指派負責人」就被踢出編輯、改到一半全丟。
    @Binding var pickingAssigneeFor: IDBox?

    @EnvironmentObject var lifeStore: LifeStore

    /// [v25.389] 這一列要不要出現「強制準時完成」：已勾完成、有截止時間，
    /// 而且完成戳記會被判逾期（已經壓過線的也要繼續顯示，否則開關會自己消失）。
    private func showForceOnTime(_ value: MeetingItem) -> Bool {
        guard value.isCompleted, value.dueDate != nil else { return false }
        if isOnTimeForced(completedAt: value.completedAt, due: value.dueDate) { return true }
        return wouldBeOverdue(at: value.completedAt ?? Date(), due: value.dueDate)
    }

    static func forceOnTimeFootnote(_ due: Date?) -> String {
        guard let due else { return "" }
        return "開啟後完成時間會押在截止時間（"
            + TaskEditorSheet.dueFootnoteFormatter.string(from: due)
            + "），視為準時；關閉則押上現在的時間。"
    }

    var body: some View {
        Section {
            if items.isEmpty {
                HStack {
                    Spacer()
                    Text("尚未新增項目").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.vertical, 6)
            }
            ForEach($items) { $item in
                itemEditor($item)
            }
            Button { items.append(MeetingItem()) } label: {
                Label("新增項目", systemImage: "plus.circle").foregroundStyle(.indigo)
            }
        } header: {
            // 對齊 MeetingEditorSheet.editorSectionHeader 規格（4pt 漸層色條 + 圖示 + 粗體）
            HStack(spacing: 8) {
                Capsule()
                    .fill(LinearGradient(colors: [.indigo, .indigo.opacity(0.55)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 4, height: 16)
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.indigo)
                Text(title).font(.subheadline.weight(.bold))
            }
        }
    }

    /// 單一議程項目。刻意抽成函式：本檔案曾因 ForEach 內大量巢狀 Binding
    /// 轉換撞上 Swift 型別推導逾時。
    @ViewBuilder
    private func itemEditor(_ item: Binding<MeetingItem>) -> some View {
        let value = item.wrappedValue
        VStack(alignment: .leading, spacing: 8) {
            if items.first?.id != value.id { Divider() }
            HStack {
                TextField("項目名稱", text: item.content)
                Button(role: .destructive) { items.removeAll { $0.id == value.id } } label: {
                    Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                }
                .buttonStyle(.plain)
            }

            // 負責人（多選）：部屬／名片／組織人員三種來源都可挑，可搜尋。
            Button { pickingAssigneeFor = IDBox(id: value.id) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "person.badge.plus")
                        .font(.system(size: 12)).foregroundStyle(.indigo)
                    Text(value.assigneeIds.isEmpty ? "指派負責人" : "負責人（\(value.assigneeIds.count)）")
                        .font(.subheadline)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            if !value.assigneeIds.isEmpty {
                FlexibleChipWrap(items: value.assigneeIds) { pid in
                    assigneeChip(pid, itemId: value.id)
                }
            }

            Toggle("設定截止時間", isOn: Binding(
                get: { value.dueDate != nil },
                set: { item.wrappedValue.dueDate = $0 ? (value.dueDate ?? FiveMinuteDateTimePicker.defaultSchedulingTime()) : nil }
            ))
            if value.dueDate != nil {
                DatePicker("截止", selection: Binding(
                    get: { item.wrappedValue.dueDate ?? Date() },
                    set: { item.wrappedValue.dueDate = $0 }
                ), displayedComponents: [.date, .hourAndMinute])
            }
            Toggle(isOn: Binding(
                get: { item.wrappedValue.isCompleted },
                set: { newVal in
                    item.wrappedValue.isCompleted = newVal
                    item.wrappedValue.completedAt = newVal ? (value.completedAt ?? Date()) : nil
                }
            )) {
                Label(value.isCompleted ? "已完成" : "未完成",
                      systemImage: value.isCompleted ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(value.isCompleted ? Color.green : Color.secondary)
            }
            forceOnTimeRow(item)
            MentionTextField(text: item.note, placeholder: "項目備註（可打 @ 標註人員）",
                             people: lifeStore.mentionPickPeople())
        }
    }

    /// [v25.389] 逾期才補登時，可以把完成時間壓回截止那一刻算準時。
    ///
    /// 這裡沒有自己的 @State：議程項目是動態陣列，開關狀態直接看 completedAt
    /// 是不是等於截止時間，所以切換即時寫回 completedAt。
    ///
    /// 抽成獨立函式（連同下面明確標了回傳型別的 Binding 工廠）是刻意的：
    /// itemEditor 本來就因為巢狀 Binding 太多撞過 Swift 型別推導逾時，
    /// 不該再往那個 VStack 裡塞第二層 Binding(get:set:)。
    @ViewBuilder
    private func forceOnTimeRow(_ item: Binding<MeetingItem>) -> some View {
        let value = item.wrappedValue
        if showForceOnTime(value) {
            Toggle(isOn: forceOnTimeBinding(item)) {
                Label("強制準時完成", systemImage: "checkmark.seal.fill")
            }
            .tint(.blue)
            Text(Self.forceOnTimeFootnote(value.dueDate))
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func forceOnTimeBinding(_ item: Binding<MeetingItem>) -> Binding<Bool> {
        Binding(
            get: {
                isOnTimeForced(completedAt: item.wrappedValue.completedAt,
                               due: item.wrappedValue.dueDate)
            },
            set: { on in
                guard let due = item.wrappedValue.dueDate else { return }
                item.wrappedValue.completedAt = on ? onTimeCompletionStamp(due: due) : Date()
            }
        )
    }

    /// 已選負責人膠囊。點一下即移除——挑錯人時不必再開一次挑人頁。
    private func assigneeChip(_ pid: UUID, itemId: UUID) -> some View {
        let person = peopleIndex[pid]
        return Button {
            guard let idx = items.firstIndex(where: { $0.id == itemId }) else { return }
            items[idx].assigneeIds.removeAll { $0 == pid }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: person?.kind.icon ?? "person.crop.circle.badge.questionmark")
                    .font(.system(size: 10))
                Text(person?.name ?? "已移除的人員")
                    .font(.caption)
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Color.indigo.opacity(person == nil ? 0.05 : 0.12), in: Capsule())
            .foregroundStyle(person == nil ? Color.secondary : Color.indigo)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 單一場次編輯

/// 週期會議中「某一場」的編輯頁：這一場自己的議程項目、改期、取消。
/// 改動只回寫給呼叫端（編輯頁的暫存陣列），按會議的「儲存」才真的落地，
/// 所以在會議編輯頁按「取消」時，場次的改動也會一起被丟掉。
struct MeetingOccurrenceEditor: View {
    let scheduledDate: Date
    let durationMinutes: Int
    /// 既有的覆寫；nil 表示這一場使用者還沒動過
    let occurrence: MeetingOccurrence?
    let peopleIndex: [UUID: SideRolePersonCandidate]
    /// 新增臨時場次模式：日期直接可編（沒有「原定／改期」的概念，這一場就不是規則生的）
    var isAdHoc: Bool = false
    /// [v25.458] 整場會議目前的提醒設定（-1＝不提醒）。
    /// 只用來把「跟隨會議」那一列的現值寫出來，讓人知道不改會是什麼結果。
    let meetingReminderMinutes: Int
    let onSave: (MeetingOccurrence) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var items: [MeetingItem] = []
    @State private var isCancelled = false
    @State private var isMoved = false
    @State private var movedTo = Date()
    @State private var adHocDate = Date()
    @State private var loaded = false
    /// [v25.458] 這一場自己的提醒；nil＝跟隨整場會議
    @State private var reminderOverride: EventReminder?
    @State private var alertStyle: MeetingAlertStyle?
    /// 挑負責人的彈頁：狀態在這裡、.sheet 掛在 Form 根層（掛在 Section 上
    /// 會把本編輯頁一併收掉，見 MeetingItemsEditor 註解）
    @State private var pickingAssigneeFor: IDBox?

    /// 這一場實際開會時間（時間列與存檔共用）
    private var effectiveStart: Date {
        if isAdHoc { return adHocDate }
        return isMoved ? movedTo : scheduledDate
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if isAdHoc {
                        HStack {
                            Text("日期時間")
                            Spacer()
                            FiveMinuteDateTimePicker(selection: $adHocDate).fixedSize()
                        }
                    } else {
                        HStack {
                            Text("原定")
                            Spacer()
                            Text(MeetingTimeFormat.dateTime24.string(from: scheduledDate))
                                .foregroundStyle(.secondary)
                        }
                        Toggle("改期", isOn: $isMoved)
                        if isMoved {
                            HStack {
                                Text("改到")
                                Spacer()
                                FiveMinuteDateTimePicker(selection: $movedTo).fixedSize()
                            }
                        }
                    }
                    HStack {
                        Text("時間").foregroundStyle(.secondary)
                        Spacer()
                        Text(MeetingTimeFormat.rangeText(start: effectiveStart,
                                                         minutes: durationMinutes))
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(.indigo)
                    }
                    if !isAdHoc {
                        Toggle(isOn: $isCancelled) {
                            Label("取消這一場", systemImage: "calendar.badge.minus")
                                .foregroundStyle(isCancelled ? Color.red : Color.primary)
                        }
                    }
                } header: {
                    Text("這一場")
                } footer: {
                    Text(isAdHoc
                         ? "臨時場次是在週期之外加開的一場，不影響原本的週期。"
                         : "取消或改期只影響這一場，週期本身不變。")
                }

                // [v25.458] 這一場自己的提醒。使用者回報：整場會議設一個提醒之後，
                // 臨時加開的那一場常常需要不一樣的提前時間。
                if !isCancelled {
                    Section {
                        Picker("提前提醒", selection: $reminderOverride) {
                            Text(followMeetingLabel).tag(EventReminder?.none)
                            ForEach(EventReminder.allCases) { r in
                                Text(r.displayName).tag(EventReminder?.some(r))
                            }
                        }
                        if let r = reminderOverride, r != .none {
                            MeetingAlertStylePicker(selection: $alertStyle)
                        }
                    } header: {
                        Text("這一場的提醒")
                    } footer: {
                        Text(reminderFooter)
                    }
                }

                MeetingItemsEditor(items: $items, title: "這一場的議程項目",
                                   peopleIndex: peopleIndex,
                                   pickingAssigneeFor: $pickingAssigneeFor)

                if occurrence?.isAdHoc == true {
                    Section {
                        Button(role: .destructive) {
                            // 交回一個「什麼狀態都沒有」的場次：applyOccurrence 對
                            // isMeaningful == false 的覆寫是直接回收，等同刪除這一場。
                            // 規則生的場次沒有這顆按鈕——它們用「取消」，刪了下次還是會長回來。
                            onSave(MeetingOccurrence(id: occurrence?.id ?? UUID(),
                                                     scheduledDate: scheduledDate))
                            dismiss()
                        } label: {
                            Label("刪除這一場臨時場次", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(isAdHoc ? "臨時場次" : "場次")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isAdHoc ? "新增" : "完成") { commit() }.bold().foregroundStyle(.green)
                }
            }
            .sheet(item: $pickingAssigneeFor) { box in
                NavigationStack {
                    MeetingAssigneePicker(
                        initial: items.first { $0.id == box.id }?.assigneeIds ?? [],
                        onDone: { ids in
                            guard let idx = items.firstIndex(where: { $0.id == box.id }) else { return }
                            items[idx].assigneeIds = ids
                        }
                    )
                }
                .appStores()
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                items = occurrence?.items ?? []
                isCancelled = occurrence?.isCancelled ?? false
                if let m = occurrence?.movedTo { isMoved = true; movedTo = m }
                else { movedTo = scheduledDate }
                adHocDate = scheduledDate
                reminderOverride = occurrence?.reminderMinutes.flatMap { EventReminder(rawValue: $0) }
                alertStyle = occurrence?.alertStyle
            }
        }
    }

    /// 「跟隨會議（15 分鐘前）」。整場設不提醒就寫出來，不要只寫「跟隨會議」
    /// 讓人以為會提醒。
    private var followMeetingLabel: String {
        let r = EventReminder(rawValue: meetingReminderMinutes) ?? .none
        return "跟隨會議（\(r.displayName)）"
    }

    /// 字串在 ViewBuilder 外組好
    private var reminderFooter: String {
        guard let r = reminderOverride else {
            return "這一場跟著整場會議的提醒設定走。改了整場的設定，這一場也會跟著變。"
        }
        if r == .none {
            return "只有這一場不提醒，其他場次不受影響。"
        }
        return "只改這一場：開會前 \(r.displayName)。整場會議的設定不受影響。"
    }

    private func commit() {
        // 臨時場次的 scheduledDate 就是使用者挑的日期；事後編輯（isAdHoc 已存在
        // occurrence 上）要保留旗標，否則議程清空的那一刻它會被回收、從清單上消失。
        onSave(MeetingOccurrence(id: occurrence?.id ?? UUID(),
                                 scheduledDate: isAdHoc ? adHocDate : scheduledDate,
                                 movedTo: isMoved ? movedTo : nil,
                                 isCancelled: isCancelled,
                                 items: items,
                                 isAdHoc: isAdHoc || (occurrence?.isAdHoc ?? false),
                                 reminderMinutes: reminderOverride?.rawValue,
                                 alertStyleRaw: alertStyle?.rawValue))
        dismiss()
    }
}

// MARK: - 主場次編輯（場次清單模式）

/// 主場次子頁：編輯會議原本的開始時間／長度與議程項目。
/// 只在「沒開週期但有加開場次」的場次清單模式使用——主場次收成第一個子項目後，
/// 原本攤平顯示的會議時間與議程改到這裡編輯。直接綁外層 @State（$date/$items），
/// 改了就是改到外層草稿，「完成」只是關頁。
struct MeetingBaseSessionEditor: View {
    @Environment(\.dismiss) private var dismiss

    @Binding var date: Date
    @Binding var durationText: String
    @Binding var items: [MeetingItem]
    let peopleIndex: [UUID: SideRolePersonCandidate]

    /// 挑負責人 sheet 狀態；掛在本頁 Form 根層（掛 Section 會收掉外層，見 MeetingItemsEditor 註解）
    @State private var pickingAssigneeFor: IDBox?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("開始時間")
                        Spacer()
                        FiveMinuteDateTimePicker(selection: $date).fixedSize()
                    }
                    HStack {
                        TextField("會議長度", text: $durationText).keyboardType(.numberPad)
                        Text("分鐘").foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("結束時間").foregroundStyle(.secondary)
                        Spacer()
                        Text(MeetingTimeFormat.rangeText(start: date, minutes: Int(durationText) ?? 60))
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(.indigo)
                    }
                } header: {
                    Text("這一場")
                } footer: {
                    Text("主場次是這個會議原本的時間；改這裡就是改會議本身的時間。")
                }

                MeetingItemsEditor(items: $items, title: "這一場的議程項目",
                                   peopleIndex: peopleIndex,
                                   pickingAssigneeFor: $pickingAssigneeFor)
            }
            .navigationTitle("主場次")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.bold().foregroundStyle(.green)
                }
            }
            .sheet(item: $pickingAssigneeFor) { box in
                NavigationStack {
                    MeetingAssigneePicker(
                        initial: items.first { $0.id == box.id }?.assigneeIds ?? [],
                        onDone: { ids in
                            guard let idx = items.firstIndex(where: { $0.id == box.id }) else { return }
                            items[idx].assigneeIds = ids
                        }
                    )
                }
                .appStores()
            }
        }
    }
}

// MARK: - 挑一位部屬（v25.444）

/// 單選一位部屬，可搜尋、依課別分組。
///
/// 為什麼需要它：部屬事項的編輯頁是從「目前這位部屬」開進來的，人選寫死在開啟的
/// 那一刻。使用者如果停在 A 的頁面、想記 B 的請假，整張表單會安安靜靜地記到 A 身上
/// ——而且存完之後在 A 的頁面上看起來完全正常，要到月底對帳才會發現。
/// 所以把「記給誰」變成表單裡看得見、改得動的一個欄位。
///
/// 版型比照既有的 MeetingAssigneePicker（搜尋列 + 課別分組），差別在這裡是單選、
/// 而且只從部屬裡挑——請假紀錄本來就只能掛在部屬身上。
struct SubordinatePickerSheet: View {
    let initial: UUID?
    let onPick: (UUID) -> Void

    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private func matches(_ s: Subordinate) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        return s.name.localizedCaseInsensitiveContains(q)
            || s.jobTitle.localizedCaseInsensitiveContains(q)
            || deptName(s).localizedCaseInsensitiveContains(q)
    }

    private func deptName(_ s: Subordinate) -> String {
        if let id = s.departmentId,
           let d = lifeStore.departments.first(where: { $0.id == id }) {
            return d.name.isEmpty ? d.code : d.name
        }
        return s.department
    }

    private var grouped: [(dept: String, people: [Subordinate])] {
        // [v25.593 轉組織 v2] 「記給誰」：在職的＋現在選著的那位（已轉出的放最後，打開舊紀錄不會沒有勾）。
        // 要退回這一件：改回 lifeStore.subordinates.filter(matches)
        let list = lifeStore.pickableSubordinates(keeping: initial).filter(matches)
        var order: [String] = []
        var map: [String: [Subordinate]] = [:]
        for s in list {
            let key = deptName(s).isEmpty ? "未分課別" : deptName(s)
            if map[key] == nil { order.append(key) }
            map[key, default: []].append(s)
        }
        // 明確標型別：本檔案曾因具名 tuple 的鏈式推導撞上 type-check 逾時
        return order.map { (dept: String) -> (dept: String, people: [Subordinate]) in
            (dept: dept, people: map[dept] ?? [])
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(grouped, id: \.dept) { group in
                    Section {
                        ForEach(group.people) { s in row(s) }
                    } header: {
                        HStack(spacing: 6) {
                            // [v25.520] 課別名過長改跑馬燈（原本會折行）
                            MarqueeText(group.dept)
                            Text("\(group.people.count)")
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 5).padding(.vertical, 1.5)
                                .background(Color.secondary.opacity(0.14), in: Capsule())
                        }
                    }
                }
                if grouped.isEmpty {
                    Text("找不到符合的部屬。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .searchable(text: $query, prompt: "搜尋姓名、職稱或課別")
            .navigationTitle("記給誰")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
        }
    }

    /// 單選：點一下就選定並關閉，不需要再按一次「完成」
    private func row(_ s: Subordinate) -> some View {
        let isOn = s.id == initial
        return Button {
            onPick(s.id)
            dismiss()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(isOn ? .teal : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    // [v25.520] 姓名過長改跑馬燈（原本會折行）
                    MarqueeText(s.name.isEmpty ? "未命名" : s.name)
                        .font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                    if !s.jobTitle.isEmpty {
                        Text(s.jobTitle).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 議程項目負責人挑選（部屬／名片／組織人員）

/// 議程項目的負責人挑選頁。與兼任職務的出席者挑選共用同一份候選清單
/// （sideRolePersonCandidates()，已處理「同一位部屬同時出現在名片列」的去重），
/// 但這裡存的是 **id 而非姓名**——負責人要能連回本人的紀錄，姓名快照做不到。
struct MeetingAssigneePicker: View {
    let initial: [UUID]
    let onDone: ([UUID]) -> Void

    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    /// 刻意用自己的 @State 而非 @Binding：外層是用 Binding(get:set:) 現組的，
    /// SwiftUI 追蹤不到它的相依性，打勾後畫面不會更新。改完按「完成」才寫回。
    @State private var selected: [UUID] = []

    private func matches(_ p: SideRolePersonCandidate) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        return p.name.localizedCaseInsensitiveContains(q)
            || p.subtitle.localizedCaseInsensitiveContains(q)
            || p.department.localizedCaseInsensitiveContains(q)
    }

    /// [v25.593 轉組織 v2 驗證] 議程負責人也是挑人清單（judge §3.6「所有挑人清單…議程負責人」）：不列已轉出的人；
    /// 已經指派給已轉出那位的照樣列著（打勾著、可以取消；同 pickableSubordinates(keeping:)）。
    /// 要退回這一件：刪這一支，grouped 改回 `lifeStore.sideRolePersonCandidates().filter(matches)`
    private func pickable(_ p: SideRolePersonCandidate) -> Bool {
        guard p.kind == .subordinate, OrgMoveIndex.isArchived(p.id) else { return true }
        return initial.contains(p.id)
    }

    private var grouped: [(dept: String, people: [SideRolePersonCandidate])] {
        let all: [SideRolePersonCandidate] = lifeStore.sideRolePersonCandidates()
        let list: [SideRolePersonCandidate] = all.filter { p in pickable(p) && matches(p) }
        var order: [String] = []
        var map: [String: [SideRolePersonCandidate]] = [:]
        for p in list {
            let key = p.department.isEmpty ? "未分部門" : p.department
            if map[key] == nil { order.append(key) }
            map[key, default: []].append(p)
        }
        // 明確標型別：本檔案曾因具名 tuple 的鏈式推導撞上 type-check 逾時
        return order.map { (dept: String) -> (dept: String, people: [SideRolePersonCandidate]) in
            (dept: dept, people: map[dept] ?? [])
        }
    }

    var body: some View {
        List {
            ForEach(grouped, id: \.dept) { group in
                Section(group.dept) {
                    ForEach(group.people) { p in row(p) }
                }
            }
            if grouped.isEmpty {
                Text("找不到符合的人。負責人只能從部屬、名片或組織人員中挑選。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .searchable(text: $query, prompt: "搜尋姓名、職稱或部門")
        .navigationTitle("指派負責人")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") { onDone(selected); dismiss() }.bold()
            }
        }
        .onAppear { selected = initial }
    }

    private func row(_ p: SideRolePersonCandidate) -> some View {
        let isOn = selected.contains(p.id)
        return Button {
            if isOn { selected.removeAll { $0 == p.id } } else { selected.append(p.id) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(isOn ? .indigo : .secondary)
                Image(systemName: p.kind.icon)
                    .font(.system(size: 12))
                    .foregroundStyle(.indigo.opacity(0.7))
                VStack(alignment: .leading, spacing: 1) {
                    // [v25.520] 姓名過長改跑馬燈（原本會折行）
                    MarqueeText(p.name).foregroundStyle(.primary)
                    if !p.subtitle.isEmpty {
                        Text(p.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - [v25.589 轉組織 v0b①] 換人前問一句（任務編輯頁、會議編輯頁共用；字在 LifeStore.taskMoveNotice／meetingMoveNotice）
// （要退回這一件：兩個編輯頁拿掉 .modifier(HandoffNoticeAlert…)、save 裡問的那段，這個型別可以留著不用。）
private struct HandoffNoticeAlert: ViewModifier {
    @Binding var notice: HandoffNotice?
    let onConfirm: () -> Void
    /// 上一次問的標題：收起那一瞬間 notice 已清成 nil，標題不閃成空的（同 SubordinateItemCard.shareAskTitle 的考量）
    @State private var lastTitle = ""

    /// 明確寫出 init：上面有 private 的 @State，合成的 memberwise init 會跟著變 private，
    /// 兩個編輯頁（別的型別）叫不到（同 CompanySiteSection、TaskEditorSheet 的寫法）。
    init(notice: Binding<HandoffNotice?>, onConfirm: @escaping () -> Void) {
        self._notice = notice
        self.onConfirm = onConfirm
    }

    private var shown: Binding<Bool> {
        Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })
    }

    func body(content: Content) -> some View {
        content
            .alert(notice?.title ?? lastTitle, isPresented: shown, presenting: notice) { n in
                actions(n)
            } message: { n in
                Text(n.message)
            }
            .onChange(of: notice) { _, n in
                if let n { lastTitle = n.title }
            }
    }

    @ViewBuilder
    private func actions(_ n: HandoffNotice) -> some View {
        if let label = n.confirm {
            Button(label) { onConfirm() }
            Button("取消", role: .cancel) { }
        } else {
            Button("好", role: .cancel) { }
        }
    }
}

// MARK: - 任務編輯 Sheet

struct TaskEditorSheet: View {
    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss

    let subordinateId: UUID
    var editing: SubordinateTask?
    /// [v25.386] 新任務的預設關聯機台（從機台詳情的「關聯任務」章節按＋進來時帶入）。
    /// 只在 editing == nil 時生效，編輯既有任務一律以任務自己存的值為準。
    var defaultEquipmentId: UUID?

    /// 明確寫出初始化：本型別有一堆 private @State，合成的 memberwise init 會是 private，
    /// 跨檔案（SubordinateEquipmentView 的關聯任務章節）就建不出來。
    init(subordinateId: UUID, editing: SubordinateTask? = nil, defaultEquipmentId: UUID? = nil) {
        self.subordinateId = subordinateId
        self.editing = editing
        self.defaultEquipmentId = defaultEquipmentId
    }

    @State private var topic = ""
    @State private var content = ""
    @State private var date = Date()
    @State private var hasDueDate = false
    @State private var dueDate = Date()
    @State private var note = ""
    @State private var isCompleted = false
    @State private var assignedSubId = UUID()   // 指派給哪位部屬（可換人處理）
    /// [v25.587 轉組織 v0a⑦] 打開那一刻「指派給」的值（onAppear 記下）。從卡片〔編輯〕打開時，卡片每次重畫都會用
    /// liveTask 的結果重新 init 這一頁（sheet 內容會因為上一頁重畫而重新 init，同 AddVehicleView v25.538）：
    /// 開著的時候任務被移交（另一台、還沒更新的 iPad），subordinateId 會變成新的持有人，assignedSubId（@State）卻還是原人——
    /// 拿 subordinateId 比，會把「指派給沒動」當成換人，存檔把任務搬回原人。所以「有沒有換人」一律跟這個比（assignChanged）。
    /// （要退回這一件：刪掉這個、onAppear 裡記它的那行、assignChanged，兩處 assignChanged 改回比 subordinateId。）
    @State private var openedSubId: UUID?
    /// [v25.589 轉組織 v0b②] 打開那一刻表單上的值（onAppear 記一次）；存檔時跟它比，只寫真的改過的欄位
    ///（原本整件重建：開著的時候手錶、另一台打的勾會被蓋掉——v0a §8-2）
    @State private var opened: TaskFormValues?
    /// [v25.589 轉組織 v0b①] 換人前要問的那一句（nil＝沒在問）
    @State private var moveNotice: HandoffNotice?
    @State private var isSaving = false
    /// 機台警報任務的回報欄位（一般任務不顯示）
    @State private var responseAction = ""
    @State private var responseResult = ""
    /// 任務分數（onAppear 帶入自訂值或全域預設；等於預設值時存檔存 nil＝跟隨預設）
    @State private var scoreValue = ScoreWeights.actTask
    /// [v25.325] 應做未作為（缺失）：開啟時任務轉為扣分事項、分數自動設 -1
    @State private var isDereliction = false
    /// [v25.385] 手動指定的關聯機台（[v25.391] 改多選）
    @State private var linkedEquipmentIds: [UUID] = []
    /// [v25.389] 強制準時完成：把完成時間壓在截止的那一刻，算準時。
    /// 太忙沒能在時間內按下去，但事情本來就是準時做完的，用這個補回來。
    @State private var forceOnTime = false

    /// [v25.587 轉組織 v0a⑦] 「指派給」有沒有動過：跟打開那一刻（openedSubId）比，不跟會被重新 init 的 subordinateId 比。
    /// 平常（開著時沒被移交）openedSubId ＝ subordinateId，跟原本一模一樣。
    private var assignChanged: Bool { assignedSubId != (openedSubId ?? subordinateId) }

    /// [v25.589 轉組織 v0b②] 表單上的欄位（onAppear 填的、save 讀的就是這幾個）
    private struct TaskFormValues: Equatable {
        var topic: String
        var content: String
        var date: Date
        var hasDueDate: Bool
        var dueDate: Date
        var note: String
        var isCompleted: Bool
        var forceOnTime: Bool
        var responseAction: String
        var responseResult: String
        var scoreValue: Int
        var isDereliction: Bool
        var linkedEquipmentIds: [UUID]
    }

    private var formValues: TaskFormValues {
        TaskFormValues(topic: topic, content: content, date: date, hasDueDate: hasDueDate, dueDate: dueDate,
                       note: note, isCompleted: isCompleted, forceOnTime: forceOnTime,
                       responseAction: responseAction, responseResult: responseResult,
                       scoreValue: scoreValue, isDereliction: isDereliction, linkedEquipmentIds: linkedEquipmentIds)
    }

    /// 機台選單的候選：這位部屬負責的機台排前面，其餘照名稱排。
    /// 最常見的情況是「這件事跟我自己顧的機台有關」，不該從整個機台池裡慢慢找。
    private var equipmentOptions: [ManagedEquipment] {
        let byName: (ManagedEquipment, ManagedEquipment) -> Bool = {
            ($0.name.isEmpty ? "未命名設備" : $0.name)
                .localizedStandardCompare($1.name.isEmpty ? "未命名設備" : $1.name) == .orderedAscending
        }
        let mine = lifeStore.equipmentPool.filter { $0.ownerId == subordinateId }.sorted(by: byName)
        let others = lifeStore.equipmentPool.filter { $0.ownerId != subordinateId }.sorted(by: byName)
        return mine + others
    }

    private func equipmentPickerLabel(_ eq: ManagedEquipment) -> String {
        let name = eq.name.isEmpty ? "未命名設備" : eq.name
        return eq.system.isEmpty ? name : name + "（" + eq.system + "）"
    }

    private static let equipmentPickerFootnote =
        "把任務掛到某台機台上，之後在任務列表與任務卡片都會顯示是哪一台。"
        + "這位部屬負責的機台排在選單最前面。與警報自動掛上的任務不同，指定機台不需要回報處理措施。"

    /// 機台警報任務的來源機台顯示（優先現查機台池，機台被刪則用連結快照）
    private func equipmentDisplay(_ link: EquipmentAlarmLink) -> (name: String, system: String) {
        if let eq = lifeStore.equipmentPool.first(where: { $0.id == link.equipmentId }) {
            return (eq.name.isEmpty ? "未命名設備" : eq.name, eq.system)
        }
        return (link.equipmentName, link.system)
    }

    /// 統一 Section 標題：4pt 漸層色條 + 圖示 + 粗體文字，對齊 RecordEditorSheet.editorSectionHeader 規格。
    private func editorSectionHeader(_ title: String, icon: String, tint: Color = .cyan) -> some View {
        HStack(spacing: 8) {
            Capsule()
                .fill(LinearGradient(colors: [tint, tint.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                .frame(width: 4, height: 16)
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
            Text(title)
                .font(.subheadline.weight(.bold))
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("任務主題", text: $topic)
                    MentionTextField(text: $content, placeholder: "任務內容（可打 @ 標註人員）", people: lifeStore.mentionPickPeople())
                    HStack {
                        Text("任務日期")
                        Spacer()
                        FiveMinuteDateTimePicker(selection: $date).fixedSize()
                    }
                    Toggle("設定截止日", isOn: $hasDueDate)
                    if hasDueDate {
                        HStack {
                            Text("截止日期")
                            Spacer()
                            FiveMinuteDateTimePicker(selection: $dueDate).fixedSize()
                        }
                    }
                    // [v25.325] 應做未作為（缺失）：開啟即轉為扣分事項，分數自動 -1
                    // [v25.331] 改在 Toggle 的 Binding setter 裡帶分數：原本用 onChange(of:)，
                    // onAppear 載入既有缺失任務（false→true）也會觸發，把已存的自訂分數
                    // （例如 -3）一律洗回 -1，等於每次編輯都偷改分數。只有使用者親手切換才動。
                    Toggle(isOn: Binding(
                        get: { isDereliction },
                        set: { on in
                            isDereliction = on
                            // 開＝自動設 -1（仍可用下方加減微調）；關＝回到全域預設
                            scoreValue = on ? -1 : ScoreWeights.actTask
                        }
                    )) {
                        Label("應做未作為（缺失）",
                              systemImage: isDereliction ? "exclamationmark.triangle.fill" : "exclamationmark.triangle")
                            .foregroundStyle(isDereliction ? .red : .primary)
                    }
                    .tint(.red)
                    // [v25.294] 任務自訂分數：右側加減調整，可正可負；等於全域預設值
                    // 時存 nil（跟隨進階設定的「完成任務」權重，日後調整會跟著變）
                    HStack(spacing: 10) {
                        Text("任務分數")
                        if scoreValue == ScoreWeights.actTask {
                            Text("預設")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color(.tertiarySystemFill))
                                .foregroundStyle(.secondary)
                                .clipShape(Capsule())
                        }
                        Spacer()
                        Button { scoreValue -= 1 } label: {
                            Image(systemName: "minus.circle.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(Color(.systemGray3))
                        }
                        .buttonStyle(.borderless)
                        Text(scoreValue > 0 ? "+\(scoreValue)" : "\(scoreValue)")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(scoreValue > 0 ? Color.green
                                             : scoreValue < 0 ? Color.red : Color.secondary)
                            .frame(minWidth: 36)
                            .monospacedDigit()
                        Button { scoreValue += 1 } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(.green)
                        }
                        .buttonStyle(.borderless)
                    }
                } header: {
                    editorSectionHeader("任務資訊", icon: "checklist")
                } footer: {
                    Text(isDereliction
                         ? "應做未作為＝缺失事項：完成（結案）時計 \(scoreValue) 分（可用加減微調）。卡片與列表會以紅色缺失樣式顯示。"
                         : "完成這個任務時計入主動性評分的分數（可正可負）。沒有調整就跟隨進階設定的「完成任務」權重（目前 +\(ScoreWeights.actTask)）。")
                }
                // [v25.593 轉組織 v2] 挑人清單：在職的＋現在選著的那位（已轉出的任務打開來不會變空白；pickableSubordinates）。
                // 要退回這一件：ForEach 改回 lifeStore.subordinates
                Section {
                    Picker(selection: $assignedSubId) {
                        ForEach(lifeStore.pickableSubordinates(keeping: assignedSubId)) { s in
                            Text(s.name.isEmpty ? "未命名" : s.name).tag(s.id)
                        }
                    } label: {
                        Label("指派給", systemImage: "person.crop.circle.badge.checkmark")
                    }
                } header: {
                    editorSectionHeader("指派人員", icon: "person.crop.circle.badge.checkmark")
                } footer: {
                    if assignChanged {   // [v25.587 轉組織 v0a⑦] 原本：assignedSubId != subordinateId
                        Text("儲存後此任務會移交給所選人員。")
                    }
                }
                // [v25.385] 手動指定關聯機台。警報自動掛的任務已經有來源機台了，
                // 那一種走下面的「警報處理回報」，這裡就不再重複問一次。
                if editing?.equipmentLink == nil {
                    Section {
                        EquipmentLinkField(selection: $linkedEquipmentIds,
                                           preferredOwnerId: subordinateId)
                    } header: {
                        editorSectionHeader("關聯機台", icon: "gearshape.2.fill", tint: .teal)
                    } footer: {
                        Text(Self.equipmentPickerFootnote)
                    }
                }
                // 機台警報任務：顯示來源機台並要求回報處理措施與回復結果
                if let link = editing?.equipmentLink {
                    Section {
                        let info = equipmentDisplay(link)
                        HStack(spacing: 8) {
                            Image(systemName: "gearshape.2.fill")
                                .font(.system(size: 13, weight: .semibold)).foregroundStyle(.teal)
                            Text(info.name).font(.subheadline.weight(.medium))
                            if !info.system.isEmpty {
                                Text(info.system)
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.cyan.opacity(0.12)).foregroundStyle(.cyan)
                                    .clipShape(Capsule())
                            }
                            Spacer()
                        }
                        TextField("處理措施（做了什麼處置）", text: $responseAction, axis: .vertical)
                            .lineLimit(1...4)
                        TextField("回復結果（處置後狀況如何）", text: $responseResult, axis: .vertical)
                            .lineLimit(1...4)
                    } header: {
                        editorSectionHeader("警報處理回報", icon: "bell.badge.fill", tint: .red)
                    } footer: {
                        Text("這是機台警報自動掛上的任務：請回報處理措施與回復結果，完成後照常打勾關閉任務。")
                    }
                }
                Section {
                    Toggle(isOn: $isCompleted) {
                        Label("標記為已完成", systemImage: isCompleted ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isCompleted ? .green : .primary)
                    }
                    .tint(.green)
                    if showForceOnTime {
                        Toggle(isOn: $forceOnTime) {
                            Label("強制準時完成", systemImage: "checkmark.seal.fill")
                                .foregroundStyle(forceOnTime ? .blue : .primary)
                        }
                        .tint(.blue)
                    }
                } header: {
                    editorSectionHeader("完成狀態", icon: "checkmark.seal.fill", tint: .green)
                } footer: {
                    if showForceOnTime { Text(forceOnTimeFootnote) }
                }
                Section {
                    MentionTextField(text: $note, placeholder: "選填（可打 @ 標註人員）", people: lifeStore.mentionPickPeople())
                } header: {
                    editorSectionHeader("備註", icon: "note.text", tint: Color(.systemGray2))
                }
                if editing != nil {
                    Section {
                        Button(role: .destructive) { deleteTask() } label: { Label("刪除任務", systemImage: "trash") }
                    }
                }
            }
            .navigationTitle(editing != nil ? "編輯任務" : "新增任務")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    // [美化 v25.99] 存檔中顯示同色 ProgressView，對齊 RecordEditorSheet／
                    // GradeTitleView v25.95 等 isSaving 忙碌守衛按鈕載入狀態規格。
                    HStack(spacing: 6) {
                        if isSaving {
                            ProgressView().scaleEffect(0.7).tint(.green)
                        }
                        Button(editing != nil ? "儲存" : "新增") { save() }
                            .bold().foregroundStyle(.green)
                            .disabled(topic.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
                    }
                }
            }
            .onAppear {
                assignedSubId = subordinateId
                openedSubId = subordinateId   // [v25.587 轉組織 v0a⑦] 打開那一刻的「指派給」
                if let e = editing {
                    fillForm(from: e)   // [v25.589 轉組織 v0b②] 只填一次、記成 opened
                } else {
                    // 新任務：預設時間用排程時段（整點/半點，過 18:00 則隔天 09:30）
                    date = FiveMinuteDateTimePicker.defaultSchedulingTime()
                    dueDate = date
                    // [v25.386] 從機台詳情按＋進來時先選好那台機台（機台仍在才帶）
                    linkedEquipmentIds = defaultEquipmentId.flatMap { id in
                        lifeStore.equipmentPool.contains { $0.id == id } ? [id] : nil
                    } ?? []
                }
            }
        }
        .modifier(HandoffNoticeAlert(notice: $moveNotice, onConfirm: { confirmMove() }))
    }

    /// [v25.589 轉組織 v0b②] 既有任務填表：只填一次（onAppear 再跑時不把你剛改的欄位蓋回去）；
    /// 先組好 v 再一次指派（不在同一支裡回讀剛設的 @State），填進去的值記成 opened（存檔時跟它比）。
    /// （要退回這一件：onAppear 換回原本那一段直接用 e 填的寫法。）
    private func fillForm(from e: SubordinateTask) {
        guard opened == nil else { return }
        // 機台可能已經被刪掉，帶回來之前先濾掉查不到的
        let eqIds = e.linkedEquipmentIds.filter { id in lifeStore.equipmentPool.contains { $0.id == id } }
        let v = TaskFormValues(
            topic: e.topic, content: e.content, date: e.date,
            hasDueDate: e.dueDate != nil, dueDate: e.dueDate ?? dueDate, note: e.note,
            isCompleted: e.isCompleted,
            // 已經是壓線補登的就把開關打開，不然再存一次會看不出它被強制過
            forceOnTime: isOnTimeForced(completedAt: e.completedAt, due: e.dueDate),
            responseAction: e.responseAction, responseResult: e.responseResult,
            scoreValue: e.customScore ?? ScoreWeights.actTask, isDereliction: e.isDereliction,
            linkedEquipmentIds: eqIds)
        topic = v.topic; content = v.content; date = v.date
        hasDueDate = v.hasDueDate; dueDate = v.dueDate; note = v.note
        isCompleted = v.isCompleted; forceOnTime = v.forceOnTime
        responseAction = v.responseAction; responseResult = v.responseResult
        scoreValue = v.scoreValue; isDereliction = v.isDereliction
        linkedEquipmentIds = v.linkedEquipmentIds
        opened = v
    }

    /// 「強制準時完成」這一列要不要出現：已勾完成、有截止日，而且**會被判逾期**。
    ///
    /// 判斷刻意用 editing?.completedAt ?? Date()（而不是把 forceOnTime 算進去），
    /// 這樣開關打開後條件不會跟著翻轉、整列自己消失又把開關重設回去。
    private var showForceOnTime: Bool {
        guard isCompleted, hasDueDate else { return false }
        return forceOnTime || wouldBeOverdue(at: editing?.completedAt ?? Date(), due: dueDate)
    }

    private var forceOnTimeFootnote: String {
        "開啟後完成時間會押在截止時間（" + Self.dueFootnoteFormatter.string(from: dueDate)
            + "），視為準時。太忙沒能當下按、但事情其實是準時做完的，用這個補回來；"
            + "關閉則照實押上現在的時間，會標示為逾期。"
    }

    static let dueFootnoteFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "yyyy/M/d HH:mm"
        return f
    }()

    private func save() {
        guard !isSaving else { return }
        // [v25.589 轉組織 v0b①②] 既有任務：只寫改過的欄位、要換人一起換（LifeStore.saveTaskFromEditor，一次存檔）；
        // 換人前先問一句（兼任〔一起換〕、做完了、已逾期、缺失不能換）。（要退回這一件：刪掉這個 if。）
        if let e = editing, let o = opened {
            let holderId = lifeStore.taskHolderId(e.id, preferring: subordinateId) ?? subordinateId
            let moveTo = moveTarget(holderId: holderId)
            if let to = moveTo,
               let n = lifeStore.taskMoveNotice(e.id, from: holderId, to: to,
                                                finalIsDereliction: isDereliction != o.isDereliction ? isDereliction : nil,
                                                finalIsCompleted: isCompleted != o.isCompleted ? isCompleted : nil,
                                                formDue: editedFutureDue(o)) {
                moveNotice = n
                return
            }
            commitEdit(e, o, holderId: holderId, moveTo: moveTo)
            return
        }
        isSaving = true
        let task = formTask(id: editing?.id ?? UUID())
        // [v25.587 轉組織 v0a⑦] 這件現在在誰身上：編輯頁開著的時候被移交走了（另一台、還沒更新的 iPad），
        // 存到真正持有人身上、不 append 回原人（不然同一件在兩個人身上各一筆）。新任務照舊放 subordinateId。
        // 「指派給」沒動（assignChanged：跟打開那一刻比）＝留在現在持有人身上；有換人才從現在持有人搬走。
        // 都找不到（被刪了）照舊存回原人。
        // （要退回這一件：holderId 換回 subordinateId、targetId 換回 assignedSubId。）
        // [v25.589 轉組織 v0b②] 既有任務都走上面那個 if；這裡只剩新任務（與 opened 沒記到的保險路）。
        let holderId: UUID = editing == nil ? subordinateId
            : (lifeStore.taskHolderId(task.id, preferring: subordinateId) ?? subordinateId)
        let targetId = assignChanged ? assignedSubId : holderId
        // 換人：先從現在持有者移除該任務
        if targetId != holderId,
           var old = lifeStore.subordinates.first(where: { $0.id == holderId }) {
            old.tasks.removeAll { $0.id == task.id }
            lifeStore.update(old)
        }
        // 寫入目標人員（同一人則原地更新 / 新增；換人則加到新人員）
        guard var target = lifeStore.subordinates.first(where: { $0.id == targetId }) else { dismiss(); return }
        if let idx = target.tasks.firstIndex(where: { $0.id == task.id }) { target.tasks[idx] = task }
        else { target.tasks.append(task) }
        lifeStore.update(target)
        // Apple 提醒事項同步（開啟時才動作）
        lifeStore.syncReminderForSubordinateTask(subordinateId: targetId, taskId: task.id)
        dismiss()
    }

    /// 表單整件組成一筆任務（原本 save 裡那一段，一字不改；id 換成參數）。
    /// [v25.589 轉組織 v0b②] 新任務存檔用；既有任務只在「開著的時候被刪了」才當 fallback 整件存回。
    private func formTask(id: UUID) -> SubordinateTask {
        // 完成時間：強制準時→押截止時間；否則原本未完成→改完成時記下現在、
        // 維持完成則沿用舊時間；取消完成則清空
        let completedAt: Date? = {
            guard isCompleted else { return nil }
            if forceOnTime, hasDueDate { return onTimeCompletionStamp(due: dueDate) }
            return editing?.completedAt ?? Date()
        }()
        return SubordinateTask(
            id: id,
            topic: topic.trimmingCharacters(in: .whitespaces),
            content: content.trimmingCharacters(in: .whitespaces),
            date: date, dueDate: hasDueDate ? dueDate : nil,
            note: note.trimmingCharacters(in: .whitespaces),
            isCompleted: isCompleted, completedAt: completedAt,
            // 重建時保留既有欄位——不帶的話存個檔就把兼任連結/提醒對應/機台連結洗掉
            sideRoleLink: editing?.sideRoleLink,
            reminderId: editing?.reminderId,
            equipmentLink: editing?.equipmentLink,
            linkedEquipmentIds: linkedEquipmentIds,
            responseAction: responseAction.trimmingCharacters(in: .whitespacesAndNewlines),
            responseResult: responseResult.trimmingCharacters(in: .whitespacesAndNewlines),
            // 等於全域預設＝視同沒自訂（存 nil，進階設定調整權重時跟著變）；
            // 缺失任務一律存明確分數（預設 -1），不跟隨全域權重
            customScore: isDereliction ? scoreValue
                : (scoreValue == ScoreWeights.actTask ? nil : scoreValue),
            isDereliction: isDereliction
        )
    }

    /// [v25.589 轉組織 v0b①] 「指派給」有換、而且換的不是現在的持有人＝要搬
    private func moveTarget(holderId: UUID) -> UUID? {
        (assignChanged && assignedSubId != holderId) ? assignedSubId : nil
    }

    /// [v25.589 轉組織 v0b①] 表單上的截止日「有改、而且比現在晚」才給（接手的人用這個；沒給就照規矩算新的）
    private func editedFutureDue(_ o: TaskFormValues) -> Date? {
        guard hasDueDate, hasDueDate != o.hasDueDate || dueDate != o.dueDate, dueDate > Date() else { return nil }
        return dueDate
    }

    /// [v25.589 轉組織 v0b①②] 真的存：只寫改過的欄位（applyEdits）＋要換人一起換；開著的時候被刪了才用 formTask 整件存回。
    /// Apple 提醒事項：saveTaskFromEditor 批次結束後自己重寫，這條路不再呼叫 syncReminderForSubordinateTask。
    /// ⚠️ edit 閉包裡不准讀 lifeStore（inout 改 subordinates[si].tasks[ti] 的時候呼叫；只吃事先算好的 cur、o）。
    private func commitEdit(_ e: SubordinateTask, _ o: TaskFormValues, holderId: UUID, moveTo: UUID?) {
        isSaving = true
        let cur = formValues
        let fallback = formTask(id: e.id)
        let newDue = editedFutureDue(o)
        lifeStore.saveTaskFromEditor(e.id, holderId: holderId, moveTo: moveTo, newDue: newDue,
                                     fallback: fallback) { t in
            Self.applyEdits(&t, cur: cur, opened: o)
        }
        dismiss()
    }

    /// [v25.589 轉組織 v0b①] 確認框按〔一起換〕〔換〕：確認框收起、下一個 runloop 才寫 store
    private func confirmMove() {
        guard !isSaving, let e = editing, let o = opened else { return }
        let holderId = lifeStore.taskHolderId(e.id, preferring: subordinateId) ?? subordinateId
        let moveTo = moveTarget(holderId: holderId)
        DispatchQueue.main.async { commitEdit(e, o, holderId: holderId, moveTo: moveTo) }
    }

    /// [v25.589 轉組織 v0b②] 跟打開那一刻（o）比，只把改過的欄位寫進 store 裡現在那一筆（t）。static、只吃參數（不准讀 lifeStore）。
    /// 完成時間：照原本的規矩（強制準時→押截止；剛改成完成→現在；本來就完成→沿用 store 現在的；取消完成→清空）。
    /// 「本來就完成」看 store 現在的那一筆（wasDone）：開著的時候手錶先打了勾、表單也勾了，完成時間留手錶那一刻。
    private static func applyEdits(_ t: inout SubordinateTask, cur: TaskFormValues, opened o: TaskFormValues) {
        if cur.topic != o.topic { t.topic = cur.topic.trimmingCharacters(in: .whitespaces) }
        if cur.content != o.content { t.content = cur.content.trimmingCharacters(in: .whitespaces) }
        if cur.date != o.date { t.date = cur.date }
        let dueEdited = cur.hasDueDate != o.hasDueDate || (cur.hasDueDate && cur.dueDate != o.dueDate)
        if dueEdited { t.dueDate = cur.hasDueDate ? cur.dueDate : nil }
        if cur.note != o.note { t.note = cur.note.trimmingCharacters(in: .whitespaces) }
        if cur.isCompleted != o.isCompleted || cur.forceOnTime != o.forceOnTime || (cur.forceOnTime && dueEdited) {
            let wasDone = t.isCompleted
            t.isCompleted = cur.isCompleted
            if !cur.isCompleted {
                t.completedAt = nil
            } else if cur.forceOnTime, cur.hasDueDate {
                t.completedAt = onTimeCompletionStamp(due: cur.dueDate)
            } else if !wasDone || t.completedAt == nil {
                t.completedAt = Date()
            }
        }
        if cur.responseAction != o.responseAction {
            t.responseAction = cur.responseAction.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if cur.responseResult != o.responseResult {
            t.responseResult = cur.responseResult.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if cur.scoreValue != o.scoreValue || cur.isDereliction != o.isDereliction {
            t.isDereliction = cur.isDereliction
            // 等於全域預設＝視同沒自訂（存 nil）；缺失一律存明確分數（同原本）
            t.customScore = cur.isDereliction ? cur.scoreValue
                : (cur.scoreValue == ScoreWeights.actTask ? nil : cur.scoreValue)
        }
        if cur.linkedEquipmentIds != o.linkedEquipmentIds { t.linkedEquipmentIds = cur.linkedEquipmentIds }
    }

    private func deleteTask() {
        guard !isSaving else { return }
        // [v25.587 轉組織 v0a⑦] 從真正持有人身上刪（開著的時候被移交走了也刪得到）
        // （要退回這一件：holderId 換回 subordinateId。）
        guard let e = editing else { dismiss(); return }
        let holderId = lifeStore.taskHolderId(e.id, preferring: subordinateId) ?? subordinateId
        guard var sub = lifeStore.subordinates.first(where: { $0.id == holderId }) else { dismiss(); return }
        isSaving = true
        ReminderBridge.shared.deleteAsync(id: e.reminderId)
        sub.tasks.removeAll { $0.id == e.id }
        lifeStore.update(sub); dismiss()
    }
}

// MARK: - 生日提醒設定（Apple 行事曆）

/// 生日提醒的對象：部屬看板鈴鐺、公司組織人員卡片鈴鐺共用同一張設定頁
enum BirthdayReminderTarget {
    case subordinate(UUID)
    case orgPerson(UUID)
}

/// 鈴鐺開啟的生日提醒設定：提前 N 天提醒（數字輸入）、連續提醒 N 年，
/// 寫入 Apple 行事曆為「每年重複」的全日事件（提前 N 天上午 9:00 跳提醒）。
/// 已建立過則更新同一個事件（birthdayEventId 對應），不會重複建立。
/// [v25.292] 通用化：部屬與公司組織人員都可用（target 決定讀寫哪個集合），
/// 並把部門／職稱等身分資訊寫進行事曆事件的標題與內容。
struct BirthdayReminderSheet: View {
    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var appleCal = AppleCalendarBridge.shared

    let target: BirthdayReminderTarget

    init(subordinateId: UUID) { self.target = .subordinate(subordinateId) }
    init(orgPersonId: UUID) { self.target = .orgPerson(orgPersonId) }

    @State private var daysBeforeText = "1"
    @State private var yearsText = "5"
    /// 無限期：不設迄日，每年提醒直到手動移除
    @State private var noEndDate = false
    /// 寫入哪個行事曆（比照新增會議的可寫入行事曆 Picker）
    @State private var selectedCalendarId: String?
    /// 上次選過的行事曆：下次開設定頁直接預填
    @AppStorage("birthday_reminder_last_calendar_id") private var lastCalendarIdRaw = ""
    @State private var resultMessage: String?
    @State private var isWorking = false

    /// 依 target 解出目前這個人的顯示資料與行事曆事件內容素材。
    /// roleLine 進事件標題（🎂 姓名 生日｜部門 職稱）；extraNotes 進事件內容補充行。
    private var info: (name: String, birthday: Date?, eventId: String?,
                       roleLine: String?, extraNotes: [String], key: String)? {
        switch target {
        case .subordinate(let id):
            guard let s = lifeStore.subordinates.first(where: { $0.id == id }) else { return nil }
            let dept = departmentName(id: s.departmentId, fallback: s.department)
            let role = [dept, s.jobTitle].filter { !$0.isEmpty }.joined(separator: " ")
            var lines = ["身分：我的部屬"]
            if !dept.isEmpty { lines.append("部門：\(dept)") }
            if !s.jobTitle.isEmpty { lines.append("職稱：\(s.jobTitle)") }
            if let jd = s.joinDate { lines.append("到職：\(Self.fullDateFmt.string(from: jd))") }
            return (s.name, s.birthday, s.birthdayEventId,
                    role.isEmpty ? nil : role, lines, id.uuidString)
        case .orgPerson(let id):
            guard let p = lifeStore.orgPeople.first(where: { $0.id == id }) else { return nil }
            let dept = departmentName(id: p.departmentId, fallback: "")
            let role = [dept, p.jobTitle].filter { !$0.isEmpty }.joined(separator: " ")
            var lines = ["身分：公司組織人員"]
            if !dept.isEmpty { lines.append("部門：\(dept)") }
            if !p.jobTitle.isEmpty { lines.append("職稱：\(p.jobTitle)") }
            return (p.name, p.birthday, p.birthdayEventId,
                    role.isEmpty ? nil : role, lines, id.uuidString)
        }
    }

    private func departmentName(id: UUID?, fallback: String) -> String {
        if let id, let d = lifeStore.departments.first(where: { $0.id == id }),
           !d.name.isEmpty { return d.name }
        return fallback
    }

    /// 事件 id 寫回對應集合（建立成功／移除後）
    private func storeEventId(_ id: String?) {
        switch target {
        case .subordinate(let sid):
            if var s = lifeStore.subordinates.first(where: { $0.id == sid }) {
                s.birthdayEventId = id; lifeStore.update(s)
            }
        case .orgPerson(let pid):
            if var p = lifeStore.orgPeople.first(where: { $0.id == pid }) {
                p.birthdayEventId = id; lifeStore.update(p)
            }
        }
    }

    private static let fullDateFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW"); f.dateFormat = "yyyy/M/d"; return f
    }()

    var body: some View {
        NavigationStack {
            Form {
                if let person = info, let bd = person.birthday {
                    Section {
                        HStack {
                            Text("生日")
                            Spacer()
                            Text("\(Self.fullDateFmt.string(from: bd))・\(zodiacSign(for: bd))")
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("提前提醒")
                            Spacer()
                            TextField("1", text: $daysBeforeText)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 60)
                            Text("天").foregroundStyle(.secondary)
                        }
                        Toggle("無限期提醒", isOn: $noEndDate)
                        if !noEndDate {
                            HStack {
                                Text("連續提醒")
                                Spacer()
                                TextField("5", text: $yearsText)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 60)
                                Text("年").foregroundStyle(.secondary)
                            }
                        }
                        // 寫入哪個行事曆（比照新增會議：色點＋名稱，可寫入的才列出）
                        if appleCal.hasAccess, !appleCal.writableCalendars.isEmpty {
                            Picker("寫入行事曆", selection: $selectedCalendarId) {
                                ForEach(appleCal.writableCalendars, id: \.calendarIdentifier) { c in
                                    HStack {
                                        Circle().fill(Color(cgColor: c.cgColor)).frame(width: 10, height: 10)
                                        Text(c.title)
                                    }
                                    .tag(c.calendarIdentifier as String?)
                                }
                            }
                        } else if appleCal.authorizationStatus == .notDetermined {
                            Text("建立時將跳出 Apple 行事曆授權，授權後可選擇寫入的行事曆。")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("生日提醒")
                    } footer: {
                        Text(noEndDate
                             ? "寫入 Apple 行事曆：從下一次生日起、每年重複（無限期，直到手動移除），提前 \(Int(daysBeforeText) ?? 1) 天的上午 9:00 跳提醒。"
                             : "寫入 Apple 行事曆：從下一次生日起、每年重複連續 \(Int(yearsText) ?? 5) 年的全日事件，提前 \(Int(daysBeforeText) ?? 1) 天的上午 9:00 跳提醒。")
                    }

                    Section {
                        Button {
                            createReminder(person: person, birthday: bd)
                        } label: {
                            HStack {
                                if isWorking { ProgressView().scaleEffect(0.8) }
                                Label(person.eventId != nil ? "更新提醒" : "建立提醒",
                                      systemImage: "bell.badge.fill")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .disabled(isWorking || (Int(daysBeforeText) ?? -1) < 0
                                  || (!noEndDate && (Int(yearsText) ?? 0) < 1))

                        if let eid = person.eventId {
                            Button(role: .destructive) {
                                removeReminder(eventId: eid)
                            } label: {
                                Label("移除提醒", systemImage: "bell.slash")
                                    .frame(maxWidth: .infinity)
                            }
                            .disabled(isWorking)
                        }
                    }

                    if let msg = resultMessage {
                        Section {
                            Label(msg, systemImage: msg.contains("失敗") ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .font(.subheadline)
                                .foregroundStyle(msg.contains("失敗") ? .red : .green)
                        }
                    }
                } else {
                    Text("請先在編輯畫面填入生日。")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("生日提醒")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("關閉") { dismiss() } }
            }
            .task {
                // 開頁即請求授權（notDetermined 才會跳系統框），拿到後才有行事曆可選
                if appleCal.authorizationStatus == .notDetermined {
                    await appleCal.requestAccess()
                }
                prefillCalendarSelection()
            }
            .onChange(of: selectedCalendarId) { _, newValue in
                if let id = newValue { lastCalendarIdRaw = id }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    /// 預填行事曆選擇：既有提醒所在的行事曆 → 上次選過的 → 系統預設
    private func prefillCalendarSelection() {
        guard appleCal.hasAccess, selectedCalendarId == nil else { return }
        let writableIds = appleCal.writableCalendars.map { $0.calendarIdentifier }
        if let eid = info?.eventId,
           let current = appleCal.calendarId(ofEvent: eid),
           writableIds.contains(current) {
            selectedCalendarId = current
        } else if !lastCalendarIdRaw.isEmpty, writableIds.contains(lastCalendarIdRaw) {
            selectedCalendarId = lastCalendarIdRaw
        } else {
            selectedCalendarId = appleCal.defaultCalendarId
        }
    }

    private func createReminder(person: (name: String, birthday: Date?, eventId: String?,
                                         roleLine: String?, extraNotes: [String], key: String),
                                birthday: Date) {
        isWorking = true
        resultMessage = nil
        let days = max(0, Int(daysBeforeText) ?? 1)
        let years: Int? = noEndDate ? nil : max(1, Int(yearsText) ?? 5)
        Task { @MainActor in
            let bridge = AppleCalendarBridge.shared
            if !bridge.hasAccess { await bridge.requestAccess() }
            guard bridge.hasAccess else {
                resultMessage = "建立失敗：沒有行事曆存取權限，請到 iOS 設定開啟。"
                isWorking = false
                return
            }
            // 剛拿到授權的情況：Picker 還沒預填過，這裡補一次（用預設/上次選的行事曆）
            if selectedCalendarId == nil { prefillCalendarSelection() }
            let id = bridge.writeBirthdayReminder(existingId: person.eventId,
                                                  name: person.name.isEmpty ? "同仁" : person.name,
                                                  birthday: birthday,
                                                  daysBefore: days, years: years,
                                                  calendarId: selectedCalendarId,
                                                  roleLine: person.roleLine,
                                                  extraNotes: person.extraNotes,
                                                  personKey: person.key)
            if let id {
                storeEventId(id)
                resultMessage = years.map { "已建立：每年提醒連續 \($0) 年、提前 \(days) 天上午 9:00。" }
                    ?? "已建立：每年提醒（無限期）、提前 \(days) 天上午 9:00。"
            } else {
                resultMessage = "建立失敗：寫入行事曆時發生問題。"
            }
            isWorking = false
        }
    }

    private func removeReminder(eventId: String) {
        isWorking = true
        Task { @MainActor in
            AppleCalendarBridge.shared.delete(eventIdentifier: eventId)
            storeEventId(nil)
            resultMessage = "已移除生日提醒。"
            isWorking = false
        }
    }
}

// MARK: - 報告編輯

struct WeeklyReportEditorSheet: View {
    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss

    let subordinateId: UUID
    var editing: WeeklyReport?

    @State private var topic = ""
    @State private var date = Date()
    @State private var note = ""
    @State private var isCompleted = false
    @State private var isSaving = false
    /// [v25.389] 強制準時完成：把完成時間壓在報告日期那一刻，算準時。
    /// 報告沒有另外的截止欄位，它的「日期」就是該交的那一天。
    @State private var forceOnTime = false
    /// [v25.391] 關聯機台（可多台）
    @State private var linkedEquipmentIds: [UUID] = []
    /// 報告分類（空＝未分類）
    @State private var reportType = ""
    /// 自訂分類的輸入暫存
    @State private var customTypeInput = ""

    /// 分類膠囊清單：內建四種 + 全部部屬報告裡 key 過的自訂分類（新到舊、去重、上限 8）。
    /// [修正 v25.291] 目前選取中的分類（例如剛按 + 新增、還沒存檔的自訂分類）一定要出現在
    /// 膠囊列，否則按 + 後畫面毫無變化，使用者會以為文字被吃掉。
    private var typeSuggestions: [String] {
        var out = WeeklyReport.builtinTypes
        var seen = Set(out)
        let current = reportType.trimmingCharacters(in: .whitespaces)
        if !current.isEmpty && !seen.contains(current) {
            seen.insert(current); out.append(current)
        }
        let customs = lifeStore.subordinates
            .flatMap(\.weeklyReports)
            .sorted { $0.date > $1.date }
            .map { $0.reportType.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !seen.contains($0) }
        for c in customs where !seen.contains(c) {
            seen.insert(c); out.append(c)
            if out.count >= WeeklyReport.builtinTypes.count + 8 { break }
        }
        return out
    }

    /// 統一 Section 標題：4pt 漸層色條 + 圖示 + 粗體文字，對齊 RecordEditorSheet.editorSectionHeader 規格。
    private func editorSectionHeader(_ title: String, icon: String, tint: Color = .purple) -> some View {
        HStack(spacing: 8) {
            Capsule()
                .fill(LinearGradient(colors: [tint, tint.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                .frame(width: 4, height: 16)
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
            Text(title)
                .font(.subheadline.weight(.bold))
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("報告題目", text: $topic)
                    HStack {
                        Text("日期")
                        Spacer()
                        FiveMinuteDateTimePicker(selection: $date).fixedSize()
                    }
                } header: {
                    editorSectionHeader("報告", icon: "doc.text.fill")
                }
                Section {
                    FlexibleChipWrap(items: typeSuggestions) { t in
                        reportTypeChip(t)
                    }
                    .padding(.vertical, 2)
                    HStack(spacing: 8) {
                        TextField("自訂分類（例：季報、專案結案）", text: $customTypeInput)
                            .onSubmit { addCustomType() }
                        Button { addCustomType() } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 18)).foregroundStyle(.green)
                        }
                        .buttonStyle(.borderless)
                        .disabled(customTypeInput.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: {
                    editorSectionHeader("分類", icon: "tag.fill")
                } footer: {
                    Text("點膠囊選擇（再點取消）。自訂過的分類會自動出現在膠囊列，下次直接點選。")
                }
                Section {
                    EquipmentLinkField(selection: $linkedEquipmentIds,
                                       preferredOwnerId: subordinateId)
                } header: {
                    editorSectionHeader("關聯機台", icon: "gearshape.2.fill", tint: .teal)
                } footer: {
                    Text(Self.equipmentFootnote)
                }
                Section {
                    Toggle(isOn: $isCompleted) {
                        Label("標記為已完成", systemImage: isCompleted ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isCompleted ? .green : .primary)
                    }
                    .tint(.green)
                    if showForceOnTime {
                        Toggle(isOn: $forceOnTime) {
                            Label("強制準時完成", systemImage: "checkmark.seal.fill")
                                .foregroundStyle(forceOnTime ? .blue : .primary)
                        }
                        .tint(.blue)
                    }
                } header: {
                    editorSectionHeader("完成狀態", icon: "checkmark.seal.fill", tint: .green)
                } footer: {
                    if showForceOnTime { Text(forceOnTimeFootnote) }
                }
                Section {
                    MentionTextField(text: $note, placeholder: "選填（可打 @ 標註人員）", people: lifeStore.mentionPickPeople())
                } header: {
                    editorSectionHeader("備註", icon: "note.text", tint: Color(.systemGray2))
                }
                if editing != nil {
                    Section {
                        Button(role: .destructive) { deleteReport() } label: { Label("刪除報告", systemImage: "trash") }
                    }
                }
            }
            .navigationTitle(editing != nil ? "編輯報告" : "新增報告")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    // [美化 v25.99] 存檔中顯示同色 ProgressView，對齊 RecordEditorSheet／
                    // GradeTitleView v25.95 等 isSaving 忙碌守衛按鈕載入狀態規格。
                    HStack(spacing: 6) {
                        if isSaving {
                            ProgressView().scaleEffect(0.7).tint(.green)
                        }
                        Button(editing != nil ? "儲存" : "新增") { save() }
                            .bold().foregroundStyle(.green)
                            .disabled(topic.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
                    }
                }
            }
            .onAppear {
                if let e = editing {
                    topic = e.topic; date = e.date; note = e.note; isCompleted = e.isCompleted
                    reportType = e.reportType
                    forceOnTime = isOnTimeForced(completedAt: e.completedAt, due: e.date)
                    linkedEquipmentIds = e.linkedEquipmentIds.filter { id in
                        lifeStore.equipmentPool.contains { $0.id == id }
                    }
                } else {
                    date = FiveMinuteDateTimePicker.defaultSchedulingTime()
                }
            }
        }
    }

    static let equipmentFootnote =
        "標記這件事跟哪幾台機台有關（可複選）。設定後從機台詳情的時間軸與「關聯項目」"
        + "也看得到這一筆，兩邊都查得到。這只是標記，不會要求回報處理措施。"

    /// 「強制準時完成」要不要出現：已勾完成，而且這個戳記會被判逾期。
    /// 判斷不把 forceOnTime 算進去，開關打開後這一列才不會自己消失。
    private var showForceOnTime: Bool {
        guard isCompleted else { return false }
        return forceOnTime || wouldBeOverdue(at: editing?.completedAt ?? Date(), due: date)
    }

    private var forceOnTimeFootnote: String {
        "開啟後完成時間會押在報告日期（" + TaskEditorSheet.dueFootnoteFormatter.string(from: date)
            + "），視為準時。太忙沒能當下按、但報告其實是準時交的，用這個補回來；"
            + "關閉則照實押上現在的時間，會標示為逾期。"
    }

    /// 分類膠囊：點選/取消（單選——一份報告就是一種報告）
    private func reportTypeChip(_ t: String) -> some View {
        let on = reportType == t
        return Button {
            reportType = on ? "" : t
        } label: {
            Text(t)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(on ? Color.purple.opacity(0.18) : Color(.tertiarySystemFill), in: Capsule())
                .foregroundStyle(on ? Color.purple : Color.secondary)
                .overlay(Capsule().stroke(on ? Color.purple.opacity(0.4) : .clear, lineWidth: 1))
        }
        .buttonStyle(.borderless)
    }

    private func addCustomType() {
        let t = customTypeInput.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        reportType = t
        customTypeInput = ""
    }

    private func save() {
        guard !isSaving else { return }
        // [v25.587 轉組織 v0a⑦] 存到這份週報現在的持有人身上（編輯頁開著時被移交走了也一樣，不 append 回原人）；
        // 新的照舊放 subordinateId；都找不到（被刪了）照舊存回原人。（要退回這一件：holderId 換回 subordinateId。）
        let holderId: UUID = editing.flatMap { lifeStore.reportHolderId($0.id, preferring: subordinateId) } ?? subordinateId
        guard var sub = lifeStore.subordinates.first(where: { $0.id == holderId }) else { dismiss(); return }
        isSaving = true
        // [修正 v25.291] 若自訂分類輸入框還有沒按 + 的文字，儲存時直接視同已確認，
        // 避免使用者 key 完直接按儲存導致分類遺失。
        let pendingType = customTypeInput.trimmingCharacters(in: .whitespaces)
        let finalType = pendingType.isEmpty ? reportType.trimmingCharacters(in: .whitespaces) : pendingType
        // 強制準時→押報告日期；否則仍完成→沿用既有戳記（首次完成記為現在）
        let stamp: Date? = {
            guard isCompleted else { return nil }
            if forceOnTime { return onTimeCompletionStamp(due: date) }
            return editing?.completedAt ?? Date()
        }()
        let report = WeeklyReport(
            id: editing?.id ?? UUID(),
            topic: topic.trimmingCharacters(in: .whitespaces),
            date: date,
            note: note.trimmingCharacters(in: .whitespaces),
            isCompleted: isCompleted,
            completedAt: stamp,
            reportType: finalType,
            linkedEquipmentIds: linkedEquipmentIds
        )
        if let idx = sub.weeklyReports.firstIndex(where: { $0.id == report.id }) { sub.weeklyReports[idx] = report }
        else { sub.weeklyReports.append(report) }
        lifeStore.update(sub); dismiss()
    }

    private func deleteReport() {
        guard !isSaving else { return }
        // [v25.587 轉組織 v0a⑦] 從真正持有人身上刪（開著的時候被移交走了也刪得到）
        // （要退回這一件：holderId 換回 subordinateId。）
        guard let e = editing else { dismiss(); return }
        let holderId = lifeStore.reportHolderId(e.id, preferring: subordinateId) ?? subordinateId
        guard var sub = lifeStore.subordinates.first(where: { $0.id == holderId }) else { dismiss(); return }
        isSaving = true
        sub.weeklyReports.removeAll { $0.id == e.id }
        lifeStore.update(sub); dismiss()
    }
}

// MARK: - 5 分鐘間隔 + 24 小時制日期時間選擇器

/// 包裝 UIDatePicker：分鐘只允許 5 的倍數，並強制 24 小時制（維持繁體中文）。
/// SwiftUI 原生 DatePicker 無法設定 minuteInterval，故以 UIViewRepresentable 實作。
struct FiveMinuteDateTimePicker: UIViewRepresentable {
    @Binding var selection: Date
    var minimumDate: Date? = nil
    var maximumDate: Date? = nil

    func makeUIView(context: Context) -> UIDatePicker {
        let picker = UIDatePicker()
        picker.datePickerMode = .dateAndTime
        picker.preferredDatePickerStyle = .compact
        picker.minuteInterval = 5
        picker.locale = Self.hour24Locale
        picker.minimumDate = minimumDate
        picker.maximumDate = maximumDate
        picker.date = selection
        picker.addTarget(context.coordinator,
                         action: #selector(Coordinator.valueChanged(_:)),
                         for: .valueChanged)
        picker.setContentHuggingPriority(.required, for: .horizontal)
        picker.setContentCompressionResistancePriority(.required, for: .horizontal)
        return picker
    }

    func updateUIView(_ picker: UIDatePicker, context: Context) {
        picker.minuteInterval = 5
        picker.locale = Self.hour24Locale
        picker.minimumDate = minimumDate
        picker.maximumDate = maximumDate
        if picker.date != selection { picker.date = selection }
    }

    /// 回報固有大小，避免在 Form 的 HStack 中被 Spacer 壓縮到幾乎消失
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIDatePicker, context: Context) -> CGSize? {
        let intrinsic = uiView.intrinsicContentSize
        if intrinsic.width > 0 && intrinsic.height > 0 { return intrinsic }
        return uiView.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject {
        let parent: FiveMinuteDateTimePicker
        init(_ parent: FiveMinuteDateTimePicker) { self.parent = parent }
        @objc func valueChanged(_ sender: UIDatePicker) { parent.selection = sender.date }
    }

    /// 維持繁中、但強制 0–23 小時制
    private static var hour24Locale: Locale {
        var components = Locale.Components(locale: Locale(identifier: "zh_Hant_TW"))
        components.hourCycle = .zeroToTwentyThree
        return Locale(components: components)
    }

    /// 新增任務 / 會議的預設時間：
    /// 1. 無條件進位到下一個整點或半點（:00 / :30）
    /// 2. 若不在 09:00–18:00 範圍內 → 改用 09:30（晚上 18:00 後用「隔天」09:30，清晨太早用「當天」09:30）
    static func defaultSchedulingTime(from now: Date = Date()) -> Date {
        let cal = Calendar.current
        let hourNow = cal.component(.hour, from: now)
        let minuteNow = cal.component(.minute, from: now)

        // 進位到下一個 :00 / :30
        let rounded: Date
        if minuteNow == 0 {
            rounded = cal.date(bySettingHour: hourNow, minute: 0, second: 0, of: now) ?? now
        } else if minuteNow <= 30 {
            rounded = cal.date(bySettingHour: hourNow, minute: 30, second: 0, of: now) ?? now
        } else {
            let base = cal.date(bySettingHour: hourNow, minute: 0, second: 0, of: now) ?? now
            rounded = cal.date(byAdding: .hour, value: 1, to: base) ?? now
        }

        // 落在 09:00–18:00（含邊界）就直接用
        let h = cal.component(.hour, from: rounded)
        let m = cal.component(.minute, from: rounded)
        let withinWindow = h >= 9 && (h < 18 || (h == 18 && m == 0))
        if withinWindow { return rounded }

        // 否則改用 09:30：晚上（now 已過 18:00）用隔天，清晨太早用當天
        let dayAnchor = hourNow >= 18 ? (cal.date(byAdding: .day, value: 1, to: now) ?? now) : now
        return cal.date(bySettingHour: 9, minute: 30, second: 0, of: dayAnchor) ?? now
    }

    /// 把時間對齊到最接近的 5 分鐘倍數（秒歸零）。用於「即時紀錄」類（如育兒）的預設值，
    /// 這類是記錄當下發生的事，不適合套用排程用的 09:30 規則。
    static func roundedToFiveMinutes(_ date: Date) -> Date {
        let cal = Calendar.current
        let minute = cal.component(.minute, from: date)
        let second = cal.component(.second, from: date)
        let target = Int((Double(minute) / 5.0).rounded()) * 5
        let base = cal.date(byAdding: .second, value: -second, to: date) ?? date
        return cal.date(byAdding: .minute, value: target - minute, to: base) ?? date
    }
}

// MARK: - @標註（名片 / 部屬）系統

/// 可被 @ 標註的人員（來源：部屬 + 名片）
struct MentionPerson: Identifiable, Hashable {
    enum Kind: String { case sub, card }
    let id: UUID
    let kind: Kind
    let name: String
    let subtitle: String
}

extension LifeStore {
    /// 供 @ 標註使用的人員清單（部屬 + 名片）
    ///
    /// ⚠️ 每新增一位有部門的部屬，syncOrgPersonFor(subordinate:) 會**自動**幫他建一張
    ///    名片。所以「全部部屬 + 全部名片」會讓同一個人在挑人清單裡出現兩次
    ///    （一列標「部屬」、一列標「名片」，名字一模一樣），這是使用者長期回報
    ///    「選人時常常出現兩個相同的名字」的原因。
    ///
    ///    凡是能循「名片 ← 組織人員 → 部屬」連回某位部屬的名片一律不列，
    ///    部屬身分才是這個人的正典 id。
    ///
    ///    去重不影響既有文字：標註在文字裡是以「@名字」純文字儲存、顯示時才依名字
    ///    解析成連結（見 MentionText），不是存 id。也不影響評分：mentionedCounts()
    ///    產生的計數表本來就只有 counts[部屬 id] 會被 proactivityScore 讀取，
    ///    先前多出來的那份名片計數從來沒有人用。
    func mentionPeople() -> [MentionPerson] {
        var out: [MentionPerson] = []
        let listedSubIds = Set(subordinates.map(\.id))
        let cardIdsOwnedBySubordinates = Set(
            orgPeople.compactMap { p -> UUID? in
                guard let sid = p.linkedSubordinateId, listedSubIds.contains(sid) else { return nil }
                return p.linkedBusinessCardId
            }
        )
        for s in subordinates where !s.name.trimmingCharacters(in: .whitespaces).isEmpty {
            out.append(MentionPerson(id: s.id, kind: .sub, name: s.name,
                                     subtitle: s.jobTitle.isEmpty ? s.department : s.jobTitle))
        }
        for c in businessCards where !c.name.trimmingCharacters(in: .whitespaces).isEmpty
            && !cardIdsOwnedBySubordinates.contains(c.id) {
            out.append(MentionPerson(id: c.id, kind: .card, name: c.name, subtitle: c.company))
        }
        return out
    }

    /// [v25.593 轉組織 v2] @ 標註「挑人」用：不列已轉出的人（連到這位的名片本來就不列：mentionPeople 的去重看全部部屬）。
    /// 解析、算分、顯示連結照舊用 mentionPeople()（全部；手打的「@王小明」照樣變連結、照樣算被標註）。
    /// 只給 MentionTextField 的 people（本檔 8 處）。要退回這一件：那 8 處改回 mentionPeople()，刪這支
    func mentionPickPeople() -> [MentionPerson] {
        mentionPeople().filter { $0.kind != .sub || !OrgMoveIndex.isArchived($0.id) }
    }

    /// 一次掃描所有部屬的任務/會議/報告，統計每個人被 @ 標註到的「項目數」。
    /// 同一項目同一人只計一次。用於主動性加分與看板「被標註」計數。
    func mentionedCounts() -> [UUID: Int] { mentionedCounts(year: nil) }

    /// [v25.674] year：只數那一年的項目（任務、報告看完成時間〔沒有 → 截止日 → 建立／報告日〕；
    /// 會議的備註看那一年有沒有開、議程項目看項目自己的日期——週期會議 2025 年那一場標註的，不會每一年都再算一次）；nil＝全部
    func mentionedCounts(year: Int?) -> [UUID: Int] {
        // 人員清單只排序一次，往下傳給每筆任務/會議/報告的 mentionedIDs，
        // 避免同一份清單在巢狀迴圈中被重複 filter + sort。
        let sortedPeople = MentionText.sortedByNameLengthDescending(mentionPeople())
        var counts: [UUID: Int] = [:]
        for s in subordinates {
            for t in s.tasks {
                if let y = year, !ScoreYear.contains(ScoreYear.scoreDate(t), y) { continue }
                let ids = MentionText.mentionedIDs(in: t.content, sortedPeople: sortedPeople)
                    .union(MentionText.mentionedIDs(in: t.note, sortedPeople: sortedPeople))
                for id in ids { counts[id, default: 0] += 1 }
            }
            for m in s.meetings {
                var ids = MentionText.mentionedIDs(in: m.note, sortedPeople: sortedPeople)
                // 備註有標註才查那一年有沒有開（週期會議展開比較花時間）
                if let y = year, !ids.isEmpty, !m.heldIn(year: y) { ids = [] }
                if let y = year {
                    for c in m.itemContexts where ScoreYear.contains(ScoreYear.itemDate(c), y) {
                        ids.formUnion(MentionText.mentionedIDs(in: c.item.content, sortedPeople: sortedPeople))
                        ids.formUnion(MentionText.mentionedIDs(in: c.item.note, sortedPeople: sortedPeople))
                    }
                } else {
                    for item in m.allItems {
                        ids.formUnion(MentionText.mentionedIDs(in: item.content, sortedPeople: sortedPeople))
                        ids.formUnion(MentionText.mentionedIDs(in: item.note, sortedPeople: sortedPeople))
                    }
                }
                for id in ids { counts[id, default: 0] += 1 }
            }
            for r in s.weeklyReports {
                if let y = year, !ScoreYear.contains(ScoreYear.reportDate(r), y) { continue }
                for id in MentionText.mentionedIDs(in: r.note, sortedPeople: sortedPeople) { counts[id, default: 0] += 1 }
            }
        }
        return counts
    }
}

/// 標註文字工具：文字內以乾淨的 `@名字` 儲存，顯示時再依名字解析為可點連結。
enum MentionText {
    /// 插入時使用的純文字（只有名字，不含代碼）
    static func plainToken(for p: MentionPerson) -> String { "@\(p.name)" }

    /// 取出文字中所有被 @ 標註且能對應到人員的 id（用於「被標註的項目」）
    static func mentionedIDs(in raw: String, people: [MentionPerson]) -> Set<UUID> {
        mentionedIDs(in: raw, sortedPeople: sortedByNameLengthDescending(people))
    }

    /// 以最長名字優先比對，避免「王」先於「王小明」誤配
    static func sortedByNameLengthDescending(_ people: [MentionPerson]) -> [MentionPerson] {
        people.filter { !$0.name.isEmpty }.sorted { $0.name.count > $1.name.count }
    }

    /// 供呼叫端在迴圈中重複解析多筆文字時使用：人員清單先排序一次再重複傳入，
    /// 避免每呼叫一次就重新 filter + sort 整份人員清單。
    static func mentionedIDs(in raw: String, sortedPeople: [MentionPerson]) -> Set<UUID> {
        var ids = Set<UUID>()
        var s = Substring(raw)
        while let atIdx = s.firstIndex(of: "@") {
            let afterAt = s[s.index(after: atIdx)...]
            if let p = sortedPeople.first(where: { afterAt.hasPrefix($0.name) }) {
                ids.insert(p.id)
                s = afterAt[afterAt.index(afterAt.startIndex, offsetBy: p.name.count)...]
            } else {
                s = afterAt
            }
        }
        return ids
    }

    /// 將文字內的 `@名字` 依人員清單解析為可點連結（藍字）；找不到對應者則維持純文字。
    static func attributed(_ raw: String, people: [MentionPerson]) -> AttributedString {
        // 以最長名字優先比對，避免「王」先於「王小明」誤配
        let sorted = people.filter { !$0.name.isEmpty }.sorted { $0.name.count > $1.name.count }
        var out = AttributedString()
        var s = Substring(raw)
        while let atIdx = s.firstIndex(of: "@") {
            out += AttributedString(String(s[s.startIndex..<atIdx]))          // @ 前的文字
            let afterAt = s[s.index(after: atIdx)...]
            if let p = sorted.first(where: { afterAt.hasPrefix($0.name) }) {
                var link = AttributedString("@\(p.name)")
                link.link = URL(string: "lifegood://person/\(p.kind.rawValue)/\(p.id.uuidString)")
                link.foregroundColor = .blue
                out += link
                s = afterAt[afterAt.index(afterAt.startIndex, offsetBy: p.name.count)...]
            } else {
                out += AttributedString("@")
                s = afterAt
            }
        }
        out += AttributedString(String(s))
        return out
    }
}

/// 帶 @ 標註下拉選單的輸入框（純文字 + 建議清單）
struct MentionTextField: View {
    @Binding var text: String
    var placeholder: String
    var lineLimit: ClosedRange<Int> = 2...6
    let people: [MentionPerson]

    @State private var activeQuery: String? = nil

    private var suggestions: [MentionPerson] {
        guard let q = activeQuery else { return [] }
        let query = q.lowercased()
        let base = query.isEmpty ? people : people.filter { $0.name.lowercased().contains(query) }
        return Array(base.prefix(8))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(placeholder, text: $text, axis: .vertical)
                .lineLimit(lineLimit)
                .onChange(of: text) { _, v in updateQuery(v) }

            if !suggestions.isEmpty {
                VStack(spacing: 0) {
                    ForEach(suggestions) { p in
                        Button { insert(p) } label: { row(p) }
                            .buttonStyle(.plain)
                        if p.id != suggestions.last?.id { Divider().padding(.leading, 50) }
                    }
                }
                .background(Color(.tertiarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(.separator).opacity(0.25), lineWidth: 0.75))
            }
        }
    }

    private func row(_ p: MentionPerson) -> some View {
        let tint: Color = p.kind == .sub ? .blue : .teal
        return HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [tint.opacity(0.20), tint.opacity(0.08)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 28, height: 28)
                Circle().stroke(tint.opacity(0.22), lineWidth: 1).frame(width: 28, height: 28)
                Image(systemName: p.kind == .sub ? "person.fill" : "person.crop.rectangle.stack.fill")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
            }
            VStack(alignment: .leading, spacing: 1) {
                // [v25.77] 補齊 lineLimit/minimumScaleFactor，對齊下方 subtitle 與 headerCard subordinate.name 規格
                // [v25.520] 改跑馬燈（原本縮到 0.8 倍再切成「…」），跟 headerCard 的姓名一致
                MarqueeText(p.name).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                if !p.subtitle.isEmpty {
                    Text(p.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Text(p.kind == .sub ? "部屬" : "名片")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 6).padding(.vertical, 1.5)
                .background(tint.opacity(0.14))
                .foregroundStyle(tint)
                .clipShape(Capsule())
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    /// 偵測游標前最後一段 `@查詢`（其後不能有空白/換行；@ 前須為開頭或空白）
    private func updateQuery(_ s: String) {
        guard let atRange = s.range(of: "@", options: .backwards) else { activeQuery = nil; return }
        let after = s[atRange.upperBound...]
        if after.contains(where: { $0 == " " || $0 == "\n" || $0 == "\t" }) { activeQuery = nil; return }
        if atRange.lowerBound > s.startIndex {
            let before = s[s.index(before: atRange.lowerBound)]
            if before != " " && before != "\n" && before != "\t" { activeQuery = nil; return }
        }
        activeQuery = String(after)
    }

    private func insert(_ p: MentionPerson) {
        guard let atRange = text.range(of: "@", options: .backwards) else { activeQuery = nil; return }
        text.replaceSubrange(atRange.lowerBound..<text.endIndex, with: MentionText.plainToken(for: p) + " ")
        activeQuery = nil
    }
}

// MARK: - 美化紀錄（MentionTextField）
// [2026-08 v1] 首次美化：MentionTextField 自 4b07cbb 導入後（供 RecordEditorSheet／
// MeetingEditorSheet／TaskEditorSheet／WeeklyReportEditorSheet 共用的 @ 標註輸入框），
// row(_:) 建議清單列一直沿用裸 24pt 單色 SF Symbol 圖示（無底圓）+ 純文字 kind 標籤
// （無底色），與本檔案 meetingItemOverviewRow／CompletedCollapsibleCard 等既有列的
// 28-36pt LinearGradient 漸層圖示圓（fill 0.20→0.08 + stroke 0.22 lineWidth 1）與
// Capsule 底色標籤規格不一致。改為：圖示套上 28pt 漸層圓（依 kind 用 blue／teal 識別色）
// + stroke 描邊；trailing 的「部屬」/「名片」標籤改用 Capsule().fill(color.opacity(0.14))
// 包底色，與 kind.color 標籤慣例一致。Divider 對齊縮排隨圖示加寬同步從 40→50。
// 純視覺調整，未變動 updateQuery／insert／suggestions 等既有 @ 標註邏輯。
// [v25.77] row(_:) 主要一行 p.name（部屬姓名或名片自填姓名，長度不可控）自 v1 改版後
// 只有下方 p.subtitle 補了 lineLimit(1)，p.name 本身反而沒有防截斷，與同檔案 headerCard
// 的 Text(subordinate.name)（.lineLimit(1) + .minimumScaleFactor(0.8)）規格不一致。
// 「輔助模式：特大」字級下，@ 標註建議清單較長的姓名會換行，把 trailing 的「部屬」/「名片」
// 膠囊擠出原本的垂直置中對齊。補上 .lineLimit(1) + .minimumScaleFactor(0.8)，對齊
// headerCard 相同規格。純視覺調整，未變動任何 @ 標註邏輯。

// MARK: - 部屬事項預覽卡（點開先看卡片，右上角編輯才進入編輯）

/// 部屬事項參照（任務 / 會議 / 報告 / 請假）
enum SubordinateItemRef: Identifiable {
    case task(subId: UUID, task: SubordinateTask)
    case meeting(subId: UUID, meeting: SubordinateMeeting)
    case report(subId: UUID, report: WeeklyReport)
    case leave(subId: UUID, rec: SubordinateRecord)
    case record(subId: UUID, rec: SubordinateRecord)   // 通用記錄（優點/缺點/成就/改善/缺失/Miss Operation）
    var id: String {
        switch self {
        case .task(_, let t):    return "t_\(t.id.uuidString)"
        case .meeting(_, let m): return "m_\(m.id.uuidString)"
        case .report(_, let r):  return "r_\(r.id.uuidString)"
        case .leave(_, let rec): return "l_\(rec.id.uuidString)"
        case .record(_, let rec): return "rec_\(rec.id.uuidString)"
        }
    }
}

/// UUID 的 .sheet(item:) 包裝（UUID 不是 Identifiable）。
/// 不能是 private：MeetingItemsEditor（internal）的 @Binding 屬性用到它，
/// 屬性的型別存取層級不能比屬性所屬的型別窄，否則編譯錯誤。
struct IDBox: Identifiable { let id: UUID }

/// 分享項目的 Identifiable 包裝（供 .sheet(item:) 使用）：可裝圖片暫存檔 URL 或純文字
private struct CardSharePayload: Identifiable { let id = UUID(); let items: [Any] }

struct SubordinateItemCard: View {
    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss
    let ref: SubordinateItemRef

    @State private var showEdit = false
    @State private var openSub: Subordinate?
    @State private var openCard: IDBox?
    @State private var shareItem: CardSharePayload?
    /// [v25.324] 會議卡片就地「加開一場」（免進編輯頁）
    @State private var quickSessionTarget: QuickSessionTarget?
    /// [v25.346] 會議場次右側「＋」就地新增議程項目（免進編輯頁）
    @State private var quickItemTarget: QuickItemTarget?
    // [v1] 卡片內容進場動畫旗標，對齊本檔案其餘 sheet／卡片一致採用的淡入進場規格
    @State private var cardAppeared = false
    /// [v25.389] 逾期才打勾時跳出來問「要不要算壓線準時」的請求（見 LateCompletionGate）
    @State private var lateRequest: LateCompletionRequest?
    /// [v25.588 部屬匯出] 分享這一件之前的短提醒（design §4.4）；按〔分享〕才出圖／出字
    @State private var shareAsk: ItemShareAsk?

    /// [v25.588 部屬匯出] 短提醒的內容（按下〔匯出圖片〕〔匯出文字〕那一刻用最新資料組好）
    private struct ItemShareAsk: Identifiable {
        let id = UUID()
        let isImage: Bool
        let title: String
        let message: String
    }

    struct QuickSessionTarget: Identifiable {
        let subId: UUID
        let meetingId: UUID
        var id: UUID { meetingId }
    }
    /// scheduledDate＝nil 代表不分場次的會議（項目放 meeting.items）
    struct QuickItemTarget: Identifiable {
        let subId: UUID
        let meetingId: UUID
        let scheduledDate: Date?
        var id: String { "\(meetingId.uuidString)_\(scheduledDate?.timeIntervalSince1970 ?? -1)" }
    }

    // [v25.656] 固定西曆：手機設民國曆時，卡片和分享出去的圖、文字不能印 115 年
    private static let dateFmt: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "zh_Hant_TW"); f.dateFormat = "yyyy/M/d (E) HH:mm"; return f
    }()
    private func fmt(_ d: Date) -> String { Self.dateFmt.string(from: d) }
    private static let dateOnlyFmt: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "zh_Hant_TW"); f.dateFormat = "yyyy/M/d (E)"; return f
    }()
    /// 有設定時間（非午夜 00:00）才顯示時分，否則僅顯示日期。
    private func fmtDue(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return (c.hour == 0 && c.minute == 0) ? Self.dateOnlyFmt.string(from: d) : Self.dateFmt.string(from: d)
    }

    // MARK: - 分享為圖片

    // [v25.656] 檔名的時間也固定西曆（同 PagedImageExporter）
    private static let stampFmt: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd_HHmm"; return f
    }()

    /// 把卡片內容渲染成 JPG 並開啟系統分享面板（對齊 TalentMatrixView.exportJPG 既有寫法）。
    @MainActor
    private func shareJPG() {
        let content = VStack(alignment: .leading, spacing: 16) { cardBody(forExport: true) }
            .frame(width: 420)
            .padding(20)
            .background(Color(.systemBackground))
            .environmentObject(lifeStore)
            // [v25.588 部屬匯出] 出圖一律淺色：手機開深色模式時不再出一張黑底圖（design §4.4、§6.4-5）
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: content)
        var measured = CGSize.zero
        renderer.render { size, _ in measured = size }
        renderer.scale = ImageExportLimits.safeScale(for: measured)
        guard let ui = renderer.uiImage, !ImageExportLimits.isBlank(ui),
              let data = ui.jpegData(compressionQuality: 0.95) else { return }
        let name = "\(navTitle)_\(Self.stampFmt.string(from: Date())).jpg"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url)
            shareItem = CardSharePayload(items: [url])
        } catch { }
    }

    /// 把卡片內容組成 Emoji 排版純文字並開啟系統分享面板
    /// （LINE／訊息可直接貼上顯示，比 HTML 檔案更適合聊天分享）。
    private func shareText() {
        shareItem = CardSharePayload(items: [shareTextContent()])
    }

    // MARK: - [v25.588 部屬匯出] 分享前的短提醒（design §1.2、§4.4）

    /// alert 的開關：有提醒就開、關掉就清（不在 body 裡現組 Binding）
    private var shareAskShown: Binding<Bool> {
        Binding(get: { shareAsk != nil },
                set: { if !$0 { shareAsk = nil } })
    }

    /// alert 標題（字在 body 外組好；收起那一瞬間 shareAsk 已清成 nil，標題也不閃成空的）
    private var shareAskTitle: String {
        shareAsk?.title ?? "要分享這一件嗎？"
    }

    /// 提醒按〔分享〕：等 alert 收完（下一個 runloop）再出圖／出字、開分享面板
    private func confirmShareAsk(_ ask: ItemShareAsk) {
        let isImage = ask.isImage
        DispatchQueue.main.async {
            if isImage { shareJPG() } else { shareText() }
        }
    }

    /// 按下〔匯出圖片〕〔匯出文字〕那一刻，照這一件「最新的」資料（liveTask／liveMeeting／liveReport）組提醒。
    private func makeShareAsk(isImage: Bool) -> ItemShareAsk {
        let facts = shareFacts(isImage: isImage)
        let w = SubExportComposer.itemShareWarning(facts, isImage: isImage)
        return ItemShareAsk(isImage: isImage, title: w.title, message: w.message)
    }

    /// 這一件會寫出哪些敏感的東西。文字版沒有寫負責人（E2 B15，這版不修），所以文字不說名字。
    private func shareFacts(isImage: Bool) -> SubExportComposer.ItemShareFacts {
        var f = SubExportComposer.ItemShareFacts(subjectName: "")
        f.writesName = isImage
        let holder: UUID
        switch ref {
        case .task(let refSubId, let snap):
            let live = liveTask(refSubId, snap)
            holder = live.0
            f.dereliction = live.1.isDereliction
            // [v25.656] 圖片卡不再畫「任務分數」那一列（文字版本來就沒有）→ 提醒也不再提分數
            f.taskScore = false
            // [v25.658] 方案二：圖片卡的狀態列會寫「逾期 N 天」（算法同 taskStatusRow）→ 提醒要點名；文字版沒有寫狀態
            f.overdue = isImage && taskOverdue(live.1)
        case .meeting(let refSubId, let snap):
            let live = liveMeeting(refSubId, snap)
            holder = live.0
            let items: [MeetingItem] = live.1.allItems
            f.oneOnOne = SubExportComposer.isOneOnOneName(live.1.topic) && !items.isEmpty
            let who = assigneeFacts(items, holder: live.0)
            f.assigneeNames = who.others
            // 文字版的議程列會寫負責人名字：持有人自己也是某一條的負責人時，文字版也會寫出持有人的名字
            if who.includesHolder { f.writesName = true }
        case .report(let refSubId, let snap):
            holder = liveReport(refSubId, snap).0
        case .leave(let subId, let snap):
            holder = subId
            let rec: SubordinateRecord = liveRecord(subId, snap)
            f.leaveReason = !SubExportComposer.trim(rec.content).isEmpty
        case .record(let subId, _):
            holder = subId
            f.evaluation = true
        }
        f.subjectName = lifeStore.subordinates.first(where: { $0.id == holder })?.name ?? ""
        return f
    }

    /// 議程負責人：others＝不是持有人本人的那幾位（名字來源同 assigneeNames：挑人清單那份反查；去重、照出現順序）；
    /// includesHolder＝持有人自己也是某一條的負責人（卡片的議程列會寫出持有人的名字）。
    private func assigneeFacts(_ items: [MeetingItem], holder: UUID) -> (others: [String], includesHolder: Bool) {
        let holderName = SubExportComposer.trim(lifeStore.subordinates.first(where: { $0.id == holder })?.name ?? "")
        let pairs: [(UUID, String)] = lifeStore.sideRolePersonCandidates().map { ($0.id, $0.name) }
        let nameById: [UUID: String] = Dictionary(pairs, uniquingKeysWith: { a, _ in a })
        var seen = Set<String>()
        var out: [String] = []
        var includesHolder = false
        for item in items {
            for pid in item.assigneeIds {
                guard let raw = nameById[pid] else { continue }
                let name = SubExportComposer.trim(raw)
                if name.isEmpty { continue }
                if pid == holder || name == holderName { includesHolder = true; continue }
                if seen.insert(name).inserted { out.append(name) }
            }
        }
        return (out, includesHolder)
    }

    /// 請假、紀錄的最新那一筆（找不到才退回快照；同 cardBody、shareTextContent 的寫法）
    private func liveRecord(_ subId: UUID, _ snap: SubordinateRecord) -> SubordinateRecord {
        lifeStore.subordinates.first(where: { $0.id == subId })?.records.first(where: { $0.id == snap.id }) ?? snap
    }

    /// [v25.588 部屬匯出] 請假卡文字第一行：「🌴 請假｜10/23（五）特休 8 小時」（西曆；不拿事由當標題，E2 §2.4）
    private func leaveShareHeadline(_ rec: SubordinateRecord) -> String {
        let g = SubExportComposer.gregorian
        var tail: [String] = []
        if let lt = rec.leaveType { tail.append(lt.rawValue) }
        if let h = rec.leaveHours, h > 0 { tail.append(SubExportComposer.hoursText(h)) }
        return "🌴 請假｜" + SubExportComposer.md(rec.date, wd: true, now: Date(), cal: g)
            + tail.joined(separator: " ")
    }

    private static let weekdayShort = ["日", "一", "二", "三", "四", "五", "六"]

    private func ruleSummary(_ r: MeetingRecurrenceRule) -> String {
        var s = r.frequency.rawValue
        if (r.frequency == .weekly || r.frequency == .biweekly), !r.weekdays.isEmpty {
            let days = r.weekdays.sorted().compactMap { wd -> String? in
                guard wd >= 1 && wd <= 7 else { return nil }
                return "週" + Self.weekdayShort[wd - 1]
            }
            if !days.isEmpty { s += "（\(days.joined(separator: "、"))）" }
        }
        if let end = r.endDate { s += "，至 \(Self.dateOnlyFmt.string(from: end))" }
        return s
    }

    /// 卡片上只列「七天前」之後、最多 12 場——這是預覽卡不是完整清單，
    /// 開了兩年的每週會議展開後上百場，全塞進來會把卡片拉到看不完。
    private func displayOccurrences(of m: SubordinateMeeting) -> [ResolvedMeetingOccurrence] {
        let cal = Calendar.current
        let horizon = cal.date(byAdding: .month, value: 3, to: Date()) ?? Date()
        let floor = cal.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        let all = m.expandedOccurrences(from: floor, horizon: horizon)
        let kept = all.filter { $0.date >= floor || !$0.items.isEmpty }
        return Array(kept.prefix(12))
    }

    @ViewBuilder
    private func occurrenceBlock(_ occ: ResolvedMeetingOccurrence,
                                 meeting: SubordinateMeeting, subId: UUID,
                                 forExport: Bool = false) -> some View {
        let head = MeetingTimeFormat.dateTime24.string(from: occ.date)
            + (occ.isCancelled ? "（已取消）" : occ.isMoved ? "（已改期）" : "")
            + (occ.isAdHoc ? "（臨時）" : "")
        if occ.items.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: occ.isCancelled ? "calendar.badge.minus" : "calendar")
                    .font(.system(size: 11))
                Text(head).font(.caption)
                Text("尚無議程").font(.caption2).foregroundStyle(.tertiary)
                Spacer(minLength: 0)
                // [v25.346] 場次右側「＋」：就地新增這一場的議程項目（取消的場次不給加）
                if !forExport && !occ.isCancelled {
                    quickItemButton(subId: subId, meetingId: meeting.id, scheduledDate: occ.scheduledDate)
                }
            }
            .foregroundStyle(occ.isCancelled ? Color.red.opacity(0.8) : Color.secondary)
            .padding(.horizontal, 4)
        } else {
            agendaBlock(title: head, items: occ.items, meeting: meeting, subId: subId,
                        scheduledDate: occ.scheduledDate, forExport: forExport || occ.isCancelled)
        }
    }

    /// [v25.346] 場次／議程區塊右側的「＋」鈕
    private func quickItemButton(subId: UUID, meetingId: UUID, scheduledDate: Date?) -> some View {
        Button {
            quickItemTarget = QuickItemTarget(subId: subId, meetingId: meetingId, scheduledDate: scheduledDate)
        } label: {
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.indigo)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("新增議程項目")
    }

    private func agendaBlock(title: String, items: [MeetingItem],
                             meeting: SubordinateMeeting, subId: UUID,
                             scheduledDate: Date? = nil, forExport: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if !forExport {
                    quickItemButton(subId: subId, meetingId: meeting.id, scheduledDate: scheduledDate)
                }
            }
            ForEach(items) { item in
                agendaRow(item, meetingId: meeting.id, subId: subId)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding().background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        // [v1] 補 overlay 細邊框，對齊 field()／richBlock() 同批補齊規格
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
    }

    private func agendaRow(_ item: MeetingItem, meetingId: UUID, subId: UUID) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Button {
                lateRequest = LateCompletionGate.meetingItem(
                    lifeStore, subordinateId: subId, meetingId: meetingId, item: item)
            } label: {
                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15)).foregroundStyle(item.isCompleted ? Color.green : Color.indigo)
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 2) {
                Text(MentionText.attributed(item.content.isEmpty ? "未填內容" : item.content, people: people))
                    .font(.subheadline).tint(.blue)
                    .strikethrough(item.isCompleted, color: .secondary)
                    .foregroundStyle(item.isCompleted ? Color.secondary : Color.primary)
                if let who = assigneeNames(item.assigneeIds) {
                    Label(who, systemImage: "person.2.fill")
                        .font(.caption2).foregroundStyle(.indigo)
                }
                if let due = item.dueDate {
                    Label(fmtDue(due), systemImage: "clock")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                if let back = item.sideRoleLink { SideRoleLinkBadge(back: back) }
                if !item.note.isEmpty {
                    Text(MentionText.attributed(item.note, people: people))
                        .font(.caption2).tint(.blue).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if item.isCompleted, let at = item.completedAt {
                Text(fmtDue(at)).font(.caption2).foregroundStyle(.green)
            }
        }
    }

    /// 匯出文字用的議程列（會議本身與各場次共用一份格式）
    private func agendaLines(_ items: [MeetingItem]) -> [String] {
        var lines: [String] = []
        for item in items {
            var row = "\(item.isCompleted ? "✅" : "⬜️") \(item.content.isEmpty ? "未填內容" : item.content)"
            if let who = assigneeNames(item.assigneeIds) { row += "｜👤 \(who)" }
            lines.append(row)
            if item.isCompleted, let at = item.completedAt {
                lines.append("　└ 🏁 \(fmtDue(at)) 完成")
            } else if let due = item.dueDate {
                lines.append("　└ ⏰ 截止 \(fmtDue(due))")
            }
            if !item.note.isEmpty { lines.append("　└ 💬 \(item.note)") }
        }
        return lines
    }

    /// 負責人可能來自部屬／名片／組織人員三種來源，統一走挑人清單那份反查。
    private func assigneeNames(_ ids: [UUID]) -> String? {
        let names = ids.compactMap { lifeStore.sideRolePerson($0)?.name }
        return names.isEmpty ? nil : names.joined(separator: "、")
    }

    private func shareTextContent() -> String {
        let divider = "━━━━━━━━━━━━━━"
        var lines: [String] = []
        switch ref {
        case .task(let refSubId, let snap):
            let (subId, t) = liveTask(refSubId, snap)
            lines.append("📋 任務｜\(t.topic.isEmpty ? "未命名任務" : t.topic)")
            lines.append(divider)
            if let info = cardEquipmentInfo(t.equipmentLink) {
                lines.append("⚙️ 來源機台：\(info.name)" + (info.system.isEmpty ? "" : "（\(info.system)）"))
            }
            let linkedNames = equipmentNameList(t.linkedEquipmentIds)
            if !linkedNames.isEmpty { lines.append("⚙️ 關聯機台：" + linkedNames) }
            lines.append("🗓 任務日期：\(fmt(t.date))")
            if let due = t.dueDate { lines.append("⏰ 截止日期：\(fmt(due))") }
            if t.isCompleted, let at = t.completedAt { lines.append("✅ 完成時間：\(fmt(at))") }
            if !t.content.isEmpty { lines.append(""); lines.append("📝 內容"); lines.append(t.content) }
            if t.equipmentLink != nil {
                lines.append(""); lines.append("🛠 處理措施")
                lines.append(t.responseAction.isEmpty ? "（尚未回報）" : t.responseAction)
                lines.append(""); lines.append("📣 回復結果")
                lines.append(t.responseResult.isEmpty ? "（尚未回報）" : t.responseResult)
            }
            if !t.note.isEmpty { lines.append(""); lines.append("💬 備註"); lines.append(t.note) }
        case .meeting(let refSubId, let snap):
            let (subId, m) = liveMeeting(refSubId, snap)
            lines.append("👥 會議｜\(m.topic.isEmpty ? "未命名會議" : m.topic)")
            lines.append(divider)
            lines.append("🕐 會議時間：\(fmt(m.date)) – \(MeetingTimeFormat.time24.string(from: m.endDate))")
            lines.append("⏱ 會議長度：\(m.durationMinutes) 分鐘")
            if let r = m.rule { lines.append("🔁 週期：\(ruleSummary(r))") }
            let meetingEqs = equipmentNameList(m.linkedEquipmentIds)
            if !meetingEqs.isEmpty { lines.append("⚙️ 關聯機台：" + meetingEqs) }
            if m.isRecurring || !m.occurrences.isEmpty {
                // 有週期、或不開週期但有加開場次：都依場次分段
                for occ in displayOccurrences(of: m) {
                    lines.append("")
                    var head = "📅 \(MeetingTimeFormat.dateTime24.string(from: occ.date))"
                    if occ.isCancelled { head += "（已取消）" }
                    else if occ.isMoved { head += "（原定 \(MeetingTimeFormat.dateTime24.string(from: occ.scheduledDate))）" }
                    if occ.isAdHoc { head += "（臨時）" }
                    lines.append(head)
                    if occ.items.isEmpty { lines.append("　（尚無議程）") }
                    else { lines.append(contentsOf: agendaLines(occ.items)) }
                }
            } else if !m.allItems.isEmpty {
                let done = m.allItems.filter(\.isCompleted).count
                lines.append("")
                lines.append("📌 議程項目（\(done)/\(m.allItems.count) 完成）")
                lines.append(contentsOf: agendaLines(m.allItems))
            }
            if !m.note.isEmpty { lines.append(""); lines.append("💬 備註"); lines.append(m.note) }
            lines.append(""); lines.append("🗓 會議產生：\(fmt(m.createdAt))")
        case .report(let refSubId, let snap):
            // [v25.587 轉組織 v0a⑦] 已移交給別人也找得到最新那份（liveReport）
            let r = liveReport(refSubId, snap).1
            lines.append("📄 報告｜\(r.topic.isEmpty ? "未命名報告" : r.topic)")
            lines.append(divider)
            if !r.reportType.isEmpty { lines.append("🏷 分類：\(r.reportType)") }
            lines.append("🗓 報告日期：\(fmt(r.date))")
            let reportEqs = equipmentNameList(r.linkedEquipmentIds)
            if !reportEqs.isEmpty { lines.append("⚙️ 關聯機台：" + reportEqs) }
            if r.isCompleted, let at = r.completedAt { lines.append("✅ 完成時間：\(fmt(at))") }
            if !r.note.isEmpty { lines.append(""); lines.append("💬 備註"); lines.append(r.note) }
        case .leave(let subId, let snap):
            // [v25.588 部屬匯出] 第一行不再拿事由當標題；事由有填才放在分隔線下一行（你點進這一筆、自己要分享的，照寫）
            let rec = liveRecord(subId, snap)
            lines.append(leaveShareHeadline(rec))
            lines.append(divider)
            if !SubExportComposer.trim(rec.content).isEmpty { lines.append("📝 事由：\(rec.content)") }
            lines.append("🗓 日期：\(fmt(rec.date))")
            if let end = rec.endDate { lines.append("🗓 結束：\(fmt(end))") }
            if let lt = rec.leaveType { lines.append("🌴 假別：\(lt.rawValue)") }
            if let hours = rec.leaveHours, hours > 0 { lines.append("⏱ 時數：\(String(format: "%g", hours)) 小時") }
            if !rec.note.isEmpty { lines.append(""); lines.append("💬 備註"); lines.append(rec.note) }
        case .record(let subId, let snap):
            let rec = lifeStore.subordinates.first { $0.id == subId }?.records.first { $0.id == snap.id } ?? snap
            let emoji: String = {
                switch rec.type {
                case .pro: return "👍"; case .con: return "👎"
                case .achievement: return "🏆"; case .improvement: return "📈"
                case .fault: return "⚠️"; case .missOperation: return "❌"
                case .leave: return "🌴"
                }
            }()
            lines.append("\(emoji) \(rec.type.rawValue)｜\(rec.content.isEmpty ? "未填內容" : rec.content)")
            lines.append(divider)
            lines.append("🗓 日期：\(fmt(rec.date))")
            if let end = rec.endDate { lines.append("🗓 結束：\(fmt(end))") }
            if let lt = rec.leaveType { lines.append("🌴 假別：\(lt.rawValue)") }
            if let hours = rec.leaveHours, hours > 0 { lines.append("⏱ 時數：\(String(format: "%g", hours)) 小時") }
            if let sev = rec.severity { lines.append("⚠️ 嚴重度：\(sev.rawValue)") }
            if !rec.note.isEmpty { lines.append(""); lines.append("💬 備註"); lines.append(rec.note) }
        }
        return lines.joined(separator: "\n")
    }

    var body: some View {
        NavigationStack {
            AnyView(ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    cardBody(forExport: false)
                }
                .padding()
                // [v1] 淡入 + 向上進場動畫，對齊本檔案其餘卡片規格
                .opacity(cardAppeared ? 1 : 0)
                .offset(y: cardAppeared ? 0 : 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(navTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("關閉") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 16) {
                        Menu {
                            // [v25.588 部屬匯出] 先跳短提醒，按〔分享〕才出
                            Button { shareAsk = makeShareAsk(isImage: true) } label: { Label("匯出圖片", systemImage: "photo") }
                            Button { shareAsk = makeShareAsk(isImage: false) } label: { Label("匯出文字", systemImage: "text.alignleft") }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        Button("編輯") { showEdit = true }.bold().foregroundStyle(.green)
                    }
                }
            })
            .lateCompletionConfirm($lateRequest)
            .sheet(isPresented: $showEdit) { editor.appStores() }
            .sheet(item: $openSub) { s in SubordinateDetailView(subordinate: s).appStores() }
            .sheet(item: $openCard) { box in BusinessCardDetailView(cardId: box.id).appStores() }
            .sheet(item: $shareItem) { item in ShareSheet(items: item.items).appStores() }
            // [v25.588 部屬匯出] 分享前短提醒；〔分享〕之後放下一個 runloop 再出圖／出字（等 alert 收完再開分享面板）
            .alert(shareAskTitle, isPresented: shareAskShown, presenting: shareAsk) { ask in
                Button("取消", role: .cancel) { }
                Button("分享") { confirmShareAsk(ask) }
            } message: { ask in
                Text(ask.message)
            }
            .sheet(item: $quickSessionTarget) { t in
                MeetingQuickAddSessionSheet(subId: t.subId, meetingId: t.meetingId)
                    .appStores()
            }
            .sheet(item: $quickItemTarget) { t in
                MeetingQuickAddItemSheet(subId: t.subId, meetingId: t.meetingId, scheduledDate: t.scheduledDate)
                    .appStores()
            }
            .environment(\.openURL, OpenURLAction { url in handleMention(url) })
            .onAppear {
                withAnimation(.spring(response: 0.46, dampingFraction: 0.82)) {
                    cardAppeared = true
                }
            }
        }
    }

    private var navTitle: String {
        switch ref {
        case .task: return "任務"
        case .meeting: return "會議"
        case .report: return "報告"
        case .leave: return "請假"
        case .record(_, let rec): return rec.type.rawValue
        }
    }

    /// 供標註解析用的人員清單
    private var people: [MentionPerson] { lifeStore.mentionPeople() }

    /// 通用記錄類型對應色（與 SubordinateDetailView.colorFor 一致）
    private func recordColor(_ type: SubordinateRecordType) -> Color {
        switch type {
        case .pro: return .green; case .con: return .red
        case .achievement: return .orange; case .improvement: return .blue
        case .fault: return .pink; case .missOperation: return .purple
        case .leave: return .teal
        }
    }

    @ViewBuilder
    private func cardBody(forExport: Bool) -> some View {
        // 每個 case 都從 lifeStore 取最新資料（編輯儲存後即時反映），找不到才退回快照。
        // forExport：匯出圖片模式——editBlock 空欄位整塊隱藏、有內容也不帶鉛筆鈕
        switch ref {
        case .task(let refSubId, let snap):
            let (subId, t) = liveTask(refSubId, snap)
            // [v25.325] 應做未作為＝紅色缺失抬頭
            titleBlock(icon: t.isDereliction ? "exclamationmark.triangle.fill" : "checklist",
                       color: t.isDereliction ? .red : .cyan,
                       title: t.topic.isEmpty ? "未命名任務" : t.topic,
                       forExport: forExport)
            if t.isDereliction {
                field("性質", "應做未作為（缺失）")
            }
            AnyView(ownerBlock(subId: subId, accent: .cyan))
            taskStatusRow(t)
            // [v25.707] 我的行事曆哪幾筆連著這一件（只顯示；匯出的圖、文字不帶）
            if !forExport { CalendarBacklinkBlock(itemId: t.id) }
            // [v25.590 轉組織 v1a-1] 「11/2 交接自 王小明（原訂 10/20）・備註：…」（有才出現；出圖不放、分享文字不加，
            // judge §4.6）。要退回這一件：刪這一行
            // [v25.591 轉組織 v1a-2] 改叫 previewLine(task:)（兼任分身照 sideRoleLink.taskId）。要退回這一件：改回 previewLine(itemId: t.id, …)
            OrgMoveReceivedPreviewLine(text: OrgMoveCardData.previewLine(task: t, holderId: subId, hidden: forExport))
            // [v25.331] 卡片補顯示任務分數：編輯頁改了分數，卡片原本完全沒地方看得到
            // [v25.656] 匯出圖片不畫分數（分數、考評不進分享圖）；畫面上照樣看得到
            if !forExport {
                field("任務分數", taskScoreText(t))
            }
            if let info = cardEquipmentInfo(t.equipmentLink) {
                field("來源機台", info.name + (info.system.isEmpty ? "" : "（\(info.system)）"))
            }
            // [v25.385] 手動指定的關聯機台（[v25.391] 可多台）
            let linkedNames = equipmentNameList(t.linkedEquipmentIds)
            if !linkedNames.isEmpty { field("關聯機台", linkedNames) }
            field("任務日期", fmt(t.date))
            if let due = t.dueDate { field("截止日期", fmt(due)) }
            if t.isCompleted, let at = t.completedAt { field("完成時間", fmt(at)) }
            editBlock("內容", t.content, accent: .cyan, forExport: forExport) { new in
                lifeStore.mutateSubordinateTaskFields(subordinateId: subId, taskId: t.id) { $0.content = new }
                // 內容是提醒事項的標題來源，一併更新（開啟同步時才動作）
                lifeStore.syncReminderForSubordinateTask(subordinateId: subId, taskId: t.id)
            }
            if t.equipmentLink != nil {
                editBlock("處理措施", t.responseAction, accent: .red, emptyHint: "（尚未回報）", forExport: forExport) { new in
                    lifeStore.mutateSubordinateTaskFields(subordinateId: subId, taskId: t.id) { $0.responseAction = new }
                }
                editBlock("回復結果", t.responseResult, accent: .red, emptyHint: "（尚未回報）", forExport: forExport) { new in
                    lifeStore.mutateSubordinateTaskFields(subordinateId: subId, taskId: t.id) { $0.responseResult = new }
                }
            }
            editBlock("備註", t.note, accent: .cyan, forExport: forExport) { new in
                lifeStore.mutateSubordinateTaskFields(subordinateId: subId, taskId: t.id) { $0.note = new }
            }
        case .meeting(let refSubId, let snap):
            let (subId, m) = liveMeeting(refSubId, snap)
            titleBlock(icon: "person.3.fill", color: .indigo, title: m.topic.isEmpty ? "未命名會議" : m.topic,
                       forExport: forExport)
            AnyView(ownerBlock(subId: subId, accent: .indigo))
            // [v25.707] 我的行事曆哪幾筆連著這一場（只顯示；匯出的圖、文字不帶；放在場次前面，週期會議場次很多也看得到）
            if !forExport { CalendarBacklinkBlock(itemId: m.id) }
            // [v25.591 轉組織 v1a-2] 新會議、整場交過來的會議：同任務那一行「11/2 交接自 王小明・備註：…」（會議列膠囊有 💬 時看得到備註；
            // 出圖不放）。要退回這一件：刪這一行
            OrgMoveReceivedPreviewLine(text: OrgMoveCardData.previewLine(itemId: m.id, holderId: subId, hidden: forExport))
            field("會議時間", "\(fmt(m.date)) – \(MeetingTimeFormat.time24.string(from: m.endDate))")
            field("會議長度", "\(m.durationMinutes) 分鐘")
            if let r = m.rule { field("週期", ruleSummary(r)) }
            // [v25.391] 關聯機台（可多台）
            let meetingEqs = equipmentNameList(m.linkedEquipmentIds)
            if !meetingEqs.isEmpty { field("關聯機台", meetingEqs) }
            if m.isRecurring || !m.occurrences.isEmpty {
                // 有週期、或不開週期但有加開場次：議程項目屬於各場次，
                // 攤平顯示會看不出哪一項是哪一場的
                ForEach(displayOccurrences(of: m)) { occ in
                    AnyView(occurrenceBlock(occ, meeting: m, subId: subId, forExport: forExport))
                }
            } else if !m.allItems.isEmpty {
                AnyView(agendaBlock(title: "議程項目", items: m.allItems, meeting: m, subId: subId,
                            scheduledDate: nil, forExport: forExport))
            } else if !forExport {
                // 不分場次且還沒有任何議程：給一個可加項目的空區塊
                AnyView(agendaBlock(title: "議程項目（尚無）", items: [], meeting: m, subId: subId,
                            scheduledDate: nil, forExport: false))
            }
            // [v25.324] 就地加開一場（免進編輯頁）：接在場次/議程正下方
            if !forExport {
                Button {
                    quickSessionTarget = QuickSessionTarget(subId: subId, meetingId: m.id)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "calendar.badge.plus")
                            .font(.system(size: 13, weight: .semibold))
                        Text("加開一場").font(.subheadline.weight(.semibold))
                        Spacer()
                    }
                    .foregroundStyle(.indigo)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color.indigo.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.indigo.opacity(0.18), lineWidth: 0.75))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            editBlock("備註", m.note, accent: .indigo, forExport: forExport) { new in
                lifeStore.mutateSubordinateMeetingFields(subordinateId: subId, meetingId: m.id) { $0.note = new }
            }
            // 會議產生時間放最下面（使用者需求：匯出時押在底部，字樣「會議產生」）
            field("會議產生", fmt(m.createdAt))
        case .report(let refSubId, let snap):
            // [v25.587 轉組織 v0a⑦] subId＝現在的持有人（已移交給別人也是），下面的負責人、就地改備註都寫到那位身上
            let (subId, r) = liveReport(refSubId, snap)
            titleBlock(icon: "doc.text.fill", color: .purple, title: r.topic.isEmpty ? "未命名報告" : r.topic,
                       forExport: forExport)
            AnyView(ownerBlock(subId: subId, accent: .purple))
            // [v25.590 轉組織 v1a-1] 同任務：交接自哪一位那一行（出圖不放）。要退回這一件：刪這一行
            OrgMoveReceivedPreviewLine(text: OrgMoveCardData.previewLine(itemId: r.id, holderId: subId, hidden: forExport))
            if !r.reportType.isEmpty { field("分類", r.reportType) }
            field("報告日期", fmt(r.date))
            // [v25.391] 關聯機台（可多台）
            let reportEqs = equipmentNameList(r.linkedEquipmentIds)
            if !reportEqs.isEmpty { field("關聯機台", reportEqs) }
            if r.isCompleted, let at = r.completedAt { field("完成時間", fmt(at)) }
            editBlock("備註", r.note, accent: .purple, forExport: forExport) { new in
                lifeStore.mutateWeeklyReportFields(subordinateId: subId, reportId: r.id) { $0.note = new }
            }
        case .leave(let subId, let snap):
            let rec = lifeStore.subordinates.first { $0.id == subId }?.records.first { $0.id == snap.id } ?? snap
            titleBlock(icon: "calendar.badge.minus", color: .teal, title: rec.leaveType?.rawValue ?? "請假",
                       forExport: forExport)
            AnyView(ownerBlock(subId: subId, accent: .teal))
            field("開始", fmt(rec.date))
            if let end = rec.endDate { field("結束", fmt(end)) }
            if let h = rec.leaveHours { field("請假時數", String(format: "%.1f 小時", h)) }
            editBlock("事由", rec.content, accent: .teal, forExport: forExport) { new in
                lifeStore.mutateSubordinateRecordFields(subordinateId: subId, recordId: rec.id) { $0.content = new }
            }
            editBlock("備註", rec.note, accent: .teal, forExport: forExport) { new in
                lifeStore.mutateSubordinateRecordFields(subordinateId: subId, recordId: rec.id) { $0.note = new }
            }
        case .record(let subId, let snap):
            let rec = lifeStore.subordinates.first { $0.id == subId }?.records.first { $0.id == snap.id } ?? snap
            titleBlock(icon: rec.type.icon, color: recordColor(rec.type), title: rec.type.rawValue,
                       forExport: forExport)
            AnyView(ownerBlock(subId: subId, accent: recordColor(rec.type)))
            field("日期", fmt(rec.date))
            if let end = rec.endDate { field("結束", fmt(end)) }
            if let sev = rec.severity { field("嚴重度", sev.rawValue) }
            editBlock("內容", rec.content, accent: recordColor(rec.type), forExport: forExport) { new in
                lifeStore.mutateSubordinateRecordFields(subordinateId: subId, recordId: rec.id) { $0.content = new }
            }
            editBlock("備註", rec.note, accent: recordColor(rec.type), forExport: forExport) { new in
                lifeStore.mutateSubordinateRecordFields(subordinateId: subId, recordId: rec.id) { $0.note = new }
            }
        }
    }

    // MARK: - 負責部屬資訊卡 / 任務狀態列

    /// [v25.332] 任務／會議先查開卡片時的持有人，找不到（已移交給別人）再掃全部部屬，
    /// 回傳「目前持有人 id ＋ 最新資料」；都找不到才退回快照。移交後卡片不必關掉重開。
    private func liveTask(_ subId: UUID, _ snap: SubordinateTask) -> (UUID, SubordinateTask) {
        if let t = lifeStore.subordinates.first(where: { $0.id == subId })?.tasks.first(where: { $0.id == snap.id }) {
            return (subId, t)
        }
        for s in lifeStore.subordinates {
            if let t = s.tasks.first(where: { $0.id == snap.id }) { return (s.id, t) }
        }
        return (subId, snap)
    }
    private func liveMeeting(_ subId: UUID, _ snap: SubordinateMeeting) -> (UUID, SubordinateMeeting) {
        if let m = lifeStore.subordinates.first(where: { $0.id == subId })?.meetings.first(where: { $0.id == snap.id }) {
            return (subId, m)
        }
        for s in lifeStore.subordinates {
            if let m = s.meetings.first(where: { $0.id == snap.id }) { return (s.id, m) }
        }
        return (subId, snap)
    }
    /// [v25.587 轉組織 v0a⑦] 週報題目同任務、會議：先查開卡片時的持有人，找不到（已移交給別人）再掃全部部屬。
    /// 預覽（cardBody）、分享文字（shareTextContent）、編輯（editor）三處都用它；都找不到才退回快照。
    /// （要退回這一件：三處改回 `lifeStore.subordinates.first { $0.id == subId }?.weeklyReports.first { $0.id == snap.id } ?? snap`。）
    private func liveReport(_ subId: UUID, _ snap: WeeklyReport) -> (UUID, WeeklyReport) {
        if let holder = lifeStore.reportHolderId(snap.id, preferring: subId),
           let r = lifeStore.subordinates.first(where: { $0.id == holder })?.weeklyReports.first(where: { $0.id == snap.id }) {
            return (holder, r)
        }
        return (subId, snap)
    }

    /// 負責部屬資訊卡：姓名＋職等職稱＋部門＋廠區，點擊可開啟該部屬卡片。
    /// 職等/部門優先用 id 對照（gradeTitles/departments），沒有再退回文字欄位，
    /// 與 SubordinateDetailView.gradeTitleText/departmentText 同一套解析。
    @ViewBuilder
    private func ownerBlock(subId: UUID, accent: Color) -> some View {
        if let sub = lifeStore.subordinates.first(where: { $0.id == subId }) {
            let gradeTitle: String = {
                if let gt = lifeStore.gradeTitles.first(where: { $0.id == sub.gradeTitleId }) {
                    return "\(gt.grade) — \(gt.title)"
                }
                return sub.jobTitle
            }()
            let dept: String = {
                if let d = lifeStore.departments.first(where: { $0.id == sub.departmentId }) {
                    return d.code.isEmpty ? d.name : "\(d.code) \(d.name)"
                }
                return sub.department
            }()
            Button {
                openSub = sub
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        Circle().fill(LinearGradient(colors: [accent.opacity(0.22), accent.opacity(0.08)],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 36, height: 36)
                        Circle().stroke(accent.opacity(0.22), lineWidth: 0.75).frame(width: 36, height: 36)
                        Image(systemName: "person.fill")
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(accent)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text("負責部屬").font(.caption2).foregroundStyle(.secondary)
                            Text(sub.name.isEmpty ? "未命名" : sub.name)
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        }
                        // 職稱 / 部門 / 廠區 膠囊列（有值才顯示）
                        HStack(spacing: 5) {
                            if !gradeTitle.isEmpty {
                                Text(gradeTitle)
                                    .font(.system(size: 10, weight: .semibold))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(accent.opacity(0.10)).foregroundStyle(accent)
                                    .clipShape(Capsule())
                            }
                            if !dept.isEmpty {
                                Text(dept)
                                    .font(.system(size: 10, weight: .semibold))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color(.tertiarySystemFill)).foregroundStyle(.secondary)
                                    .clipShape(Capsule())
                            }
                            if !sub.plantArea.isEmpty {
                                Text("\(sub.plantArea) 廠區")
                                    .font(.system(size: 10, weight: .semibold))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color(.tertiarySystemFill)).foregroundStyle(.secondary)
                                    .clipShape(Capsule())
                            }
                        }
                        .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// [v25.391] 關聯機台名稱清單（可多台）。名稱現撈，查不到的（已刪除）直接略過。
    private func equipmentNameList(_ ids: [UUID]) -> String {
        ids.compactMap { id in lifeStore.equipmentPool.first { $0.id == id } }
            .map { eq in
                let n = eq.name.isEmpty ? "未命名設備" : eq.name
                return eq.system.isEmpty ? n : n + "（" + eq.system + "）"
            }
            .joined(separator: "、")
    }

    /// 機台警報任務的來源機台（優先現查機台池，機台被刪則用連結快照）
    private func cardEquipmentInfo(_ link: EquipmentAlarmLink?) -> (name: String, system: String)? {
        guard let link else { return nil }
        if let eq = lifeStore.equipmentPool.first(where: { $0.id == link.equipmentId }) {
            return (eq.name.isEmpty ? "未命名設備" : eq.name, eq.system)
        }
        return (link.equipmentName, link.system)
    }

    /// 任務狀態列：已完成（綠）／逾期 N 天（紅）／進行中（青）
    /// [v25.331] 任務分數文字：缺失＝存明確分數（預設 -1）；一般任務未自訂＝跟隨全域預設
    private func taskScoreText(_ t: SubordinateTask) -> String {
        if t.isDereliction {
            let s = t.customScore ?? -1
            return "\(s) 分（缺失扣分）"
        }
        if let c = t.customScore {
            return (c > 0 ? "+\(c)" : "\(c)") + " 分（自訂）"
        }
        return "+\(ScoreWeights.actTask) 分（預設）"
    }

    /// [v25.658] 狀態列會不會寫「逾期 N 天」（跟 taskStatusRow 同一個算法：沒完成、有截止日、截止日那天已經過了）
    private func taskOverdue(_ t: SubordinateTask) -> Bool {
        guard !t.isCompleted, let due = t.dueDate else { return false }
        let days = Calendar.current.dateComponents(
            [.day],
            from: Calendar.current.startOfDay(for: due),
            to: Calendar.current.startOfDay(for: Date())
        ).day ?? 0
        return days > 0
    }

    private func taskStatusRow(_ t: SubordinateTask) -> some View {
        let (text, color): (String, Color) = {
            if t.isCompleted { return ("已完成", .green) }
            if let due = t.dueDate {
                let days = Calendar.current.dateComponents(
                    [.day],
                    from: Calendar.current.startOfDay(for: due),
                    to: Calendar.current.startOfDay(for: Date())
                ).day ?? 0
                if days > 0 { return ("逾期 \(days) 天", .red) }
            }
            return ("進行中", .cyan)
        }()
        return HStack {
            Text("狀態").font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text(text)
                .font(.system(size: 13, weight: .bold))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(color.opacity(0.12)).foregroundStyle(color)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(color.opacity(0.25), lineWidth: 0.6))
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
    }

    // [v1] 補 Circle().stroke + shadow，對齊本檔案 meetingSection 等章節既有 44pt 圖示圓規格；
    // 標題補 lineLimit + minimumScaleFactor，避免超長主題在大字級輔助模式下裁切或撐高版面。
    // [v25.520] 畫面上標題過長改一行跑馬燈（原本 lineLimit(2)＋縮到 0.7 倍，再長就切成「…」）；
    // 匯出圖片（forExport，ImageRenderer 靜態渲染）捲不動，維持兩行＋縮字。
    private func titleBlock(icon: String, color: Color, title: String, forExport: Bool = false) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(LinearGradient(colors: [color.opacity(0.22), color.opacity(0.08)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 44, height: 44)
                    .shadow(color: color.opacity(0.18), radius: 5, x: 0, y: 2)
                Circle().stroke(color.opacity(0.22), lineWidth: 0.75).frame(width: 44, height: 44)
                Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(color)
            }
            if forExport {
                Text(title).font(.title3.weight(.bold)).foregroundStyle(.primary)
                    .lineLimit(2).minimumScaleFactor(0.7)
            } else {
                MarqueeText(title).font(.title3.weight(.bold)).foregroundStyle(.primary)
            }
            Spacer(minLength: 0)
        }
    }

    // [v1] 補 overlay 細邊框，對齊本檔案其餘卡片型容器（recordRow／meetingSection 等）皆有的邊界描邊規格
    private func field(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
    }

    /// 就地編輯區塊：InlineEditBlock 模板＋@ 標註渲染＋各實體的寫回閉包。
    /// 取代原本唯讀的 richBlock——改一小格字不必再進完整編輯頁（點右上鉛筆、存檔即回寫）。
    /// forExport＝匯出圖片模式：空欄位整塊隱藏（匯出不需要「未填」佔位與鉛筆），
    /// 有內容則靜態全文顯示。
    @ViewBuilder
    private func editBlock(_ label: String, _ content: String, accent: Color = .blue,
                           emptyHint: String = "（未填）", forExport: Bool = false,
                           onSave: @escaping (String) -> Void) -> some View {
        if forExport {
            if !content.trimmingCharacters(in: .whitespaces).isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(label).font(.caption).foregroundStyle(.secondary)
                    Text(MentionText.attributed(content, people: people))
                        .font(.subheadline).foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .tint(.blue)
                }
                .padding().background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
            }
        } else {
            InlineEditBlock(title: label, text: content, emptyHint: emptyHint, accent: accent,
                            displayText: { Text(MentionText.attributed($0, people: people)) },
                            onSave: onSave)
        }
    }

    /// [v25.331] 編輯頁一律帶 store 裡的最新資料，而非開卡片時的快照。
    /// 原本傳快照：卡片上用鉛筆就地改過內容／備註、或已經進編輯頁存過一次，再按「編輯」
    /// 時表單仍是舊值，一存檔就把先前的修改整個蓋回去——看起來就像「儲存了但卡片沒更新」。
    @ViewBuilder
    private var editor: some View {
        switch ref {
        case .task(let refSubId, let snap):
            let (subId, live) = liveTask(refSubId, snap)
            TaskEditorSheet(subordinateId: subId, editing: live)
        case .meeting(let refSubId, let snap):
            let (subId, live) = liveMeeting(refSubId, snap)
            MeetingEditorSheet(subordinateId: subId, editing: live)
        case .report(let refSubId, let snap):
            // [v25.587 轉組織 v0a⑦] 編輯頁帶現在的持有人＋最新那份（liveReport）
            let (subId, live) = liveReport(refSubId, snap)
            WeeklyReportEditorSheet(subordinateId: subId, editing: live)
        case .leave(let subId, let snap):
            let live = lifeStore.subordinates.first { $0.id == subId }?.records.first { $0.id == snap.id } ?? snap
            RecordEditorSheet(subordinateId: subId, type: live.type, editing: live)
        case .record(let subId, let snap):
            let live = lifeStore.subordinates.first { $0.id == subId }?.records.first { $0.id == snap.id } ?? snap
            RecordEditorSheet(subordinateId: subId, type: live.type, editing: live)
        }
    }

    /// 點標註連結 → 開啟該人員的部屬卡片 / 名片
    private func handleMention(_ url: URL) -> OpenURLAction.Result {
        guard url.scheme == "lifegood", url.host == "person" else { return .systemAction }
        let parts = url.pathComponents.filter { $0 != "/" }   // [kind, uuid]
        guard parts.count == 2, let uid = UUID(uuidString: parts[1]) else { return .handled }
        if parts[0] == "sub" {
            if let s = lifeStore.subordinates.first(where: { $0.id == uid }) { openSub = s }
        } else if parts[0] == "card" {
            if lifeStore.businessCards.contains(where: { $0.id == uid }) { openCard = IDBox(id: uid) }
        }
        return .handled
    }
}

// MARK: - 升職表單

/// 部屬升職：選新職等職稱＋生效日期＋備註。儲存時寫入升職紀錄（卡片〔潛力性〕「歷程」）
/// （from/to 存當時職稱快照文字）並更新部屬的 gradeTitleId。
struct PromotionSheet: View {
    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss
    let subordinateId: UUID

    @State private var selectedGradeTitleId: UUID?
    @State private var effectiveDate = Date()
    @State private var note = ""

    private var subordinate: Subordinate? {
        lifeStore.subordinates.first { $0.id == subordinateId }
    }

    /// 目前職稱文字（同部屬卡片 gradeTitleText 規則）
    private var currentTitleText: String {
        guard let sub = subordinate else { return "" }
        if let gt = lifeStore.gradeTitles.first(where: { $0.id == sub.gradeTitleId }) {
            return "\(gt.grade) — \(gt.title)"
        }
        return sub.jobTitle
    }

    private func titleText(_ gt: GradeTitle) -> String {
        gt.grade.isEmpty ? gt.title : "\(gt.grade) — \(gt.title)"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("目前職稱") {
                    Text(currentTitleText.isEmpty ? "（未設定）" : currentTitleText)
                        .foregroundStyle(currentTitleText.isEmpty ? .secondary : .primary)
                }
                Section {
                    if lifeStore.gradeTitles.isEmpty {
                        Text("尚未建立職等職稱。請先到「職等職稱」頁新增，再回來升職。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("升任職稱", selection: $selectedGradeTitleId) {
                            Text("請選擇").tag(UUID?.none)
                            ForEach(lifeStore.gradeTitles) { gt in
                                Text(titleText(gt)).tag(Optional(gt.id))
                            }
                        }
                    }
                } header: {
                    Text("升任職稱")
                } footer: {
                    // [v25.590 轉組織 v1a-1] 卡片上「升職歷程」改名「歷程」（judge §4.7）。要退回這一件：字改回「升職歷程」
                    Text("升職會記入「歷程」（保留升職前後職稱的快照），並同步更新部屬目前職稱。")
                }
                Section {
                    DatePicker("生效日期", selection: $effectiveDate, displayedComponents: .date)
                    TextField("備註（選填，例如晉升原因）", text: $note)
                }
                Section {
                    Button {
                        applyPromotion()
                    } label: {
                        Label("確認升職", systemImage: "arrow.up.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .foregroundStyle(.orange).bold()
                    .disabled(!canPromote)
                }
            }
            .navigationTitle("升職")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            }
        }
    }

    private var canPromote: Bool {
        guard let sel = selectedGradeTitleId else { return false }
        return sel != subordinate?.gradeTitleId
    }

    private func applyPromotion() {
        // [v25.589 轉組織 v0b⑤] 改走 LifeStore.promoteSubordinate（一次存檔）：歷程 +1、職等換、部屬 jobTitle 照原本清空
        //（自訂職稱文字已被職等職稱取代）；組織人員的職等、職稱跟著，自動產生的名片職稱也跟著（原本整筆寫回部屬、不走同步：
        // 組織人員停在舊職等）。（要退回這一件：換回原本的 var sub＝…、lifeStore.subordinates[idx] = sub。）
        guard lifeStore.subordinates.contains(where: { $0.id == subordinateId }),
              let sel = selectedGradeTitleId,
              let target = lifeStore.gradeTitles.first(where: { $0.id == sel }) else { return }
        let record = PromotionRecord(
            date: effectiveDate,
            fromTitle: currentTitleText,
            toTitle: titleText(target),
            toGradeTitleId: sel,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        lifeStore.promoteSubordinate(subordinateId, to: sel, record: record)
        lifeStore.saveCompetencyPromotionMilestone(subordinateId, record: record)   // [v25.607 職能雷達 v5b] 升職前的職能分數留一份（生效日之前有評分才存）。要退回這一件：刪這一行
        dismiss()
    }
}

// MARK: - 就地加開場次（v25.324：會議卡片直接加開，免進編輯頁）

/// 會議卡片「加開一場」的輕量表單：只挑日期時間，一鍵寫入臨時場次。
/// 議程項目之後在卡片上點該場次即可編輯（與編輯頁加開的臨時場次同一種東西）。
struct MeetingQuickAddSessionSheet: View {
    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss

    let subId: UUID
    let meetingId: UUID

    @State private var date = FiveMinuteDateTimePicker.defaultSchedulingTime()

    private var meetingTopic: String {
        let t = lifeStore.subordinates.first { $0.id == subId }?
            .meetings.first { $0.id == meetingId }?.topic ?? ""
        return t.isEmpty ? "未命名會議" : t
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "person.3.fill")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.indigo)
                        // [v25.520] 會議名過長改跑馬燈（原本 lineLimit(1) 切成「…」）
                        MarqueeText(meetingTopic).font(.subheadline.weight(.medium))
                        Spacer()
                        Text("臨時場次")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Color.indigo.opacity(0.12)).foregroundStyle(.indigo)
                            .clipShape(Capsule())
                    }
                    HStack {
                        Text("開會時間")
                        Spacer()
                        FiveMinuteDateTimePicker(selection: $date).fixedSize()
                    }
                } footer: {
                    Text("臨時場次是在原本時間（或週期）之外加開的一場，日期時間自由指定。加開後在卡片上點該場次即可填議程、改期或取消。")
                }
            }
            .navigationTitle("加開一場")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("加開") {
                        lifeStore.mutateSubordinateMeetingFields(
                            subordinateId: subId, meetingId: meetingId
                        ) { m in
                            m.occurrences.append(MeetingOccurrence(scheduledDate: date, isAdHoc: true))
                        }
                        dismiss()
                    }
                    .bold().foregroundStyle(.indigo)
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - 就地新增議程項目（會議卡片場次右側「＋」）

/// [v25.346] 免進編輯頁直接為某一場（或不分場次的會議）新增一則議程項目。
/// scheduledDate 有值＝該場次：已有落地的場次就直接加進去，還沒落地（規則推導出來的場次）
/// 就先建一筆 MeetingOccurrence 再加——與 MeetingOccurrenceEditor 存檔時的做法一致。
struct MeetingQuickAddItemSheet: View {
    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss

    let subId: UUID
    let meetingId: UUID
    let scheduledDate: Date?

    @State private var content = ""
    @State private var note = ""
    @State private var assigneeIds: [UUID] = []
    @State private var hasDue = false
    @State private var dueDate = FiveMinuteDateTimePicker.defaultSchedulingTime()
    @State private var showPicker = false

    private var meetingTopic: String {
        let t = lifeStore.subordinates.first { $0.id == subId }?
            .meetings.first { $0.id == meetingId }?.topic ?? ""
        return t.isEmpty ? "未命名會議" : t
    }
    private var assigneeText: String {
        let names = assigneeIds.compactMap { lifeStore.sideRolePerson($0)?.name }
        return names.isEmpty ? "未指派" : names.joined(separator: "、")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "person.3.fill")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.indigo)
                        // [v25.520] 會議名過長改跑馬燈（原本 lineLimit(1) 切成「…」）
                        MarqueeText(meetingTopic).font(.subheadline.weight(.medium))
                        Spacer()
                        Text(scheduledDate.map { MeetingTimeFormat.dateTime24.string(from: $0) } ?? "不分場次")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Color.indigo.opacity(0.12)).foregroundStyle(.indigo)
                            .clipShape(Capsule())
                    }
                    MentionTextField(text: $content, placeholder: "議程項目內容（可打 @ 標註人員）",
                                     people: lifeStore.mentionPickPeople())
                }
                Section {
                    Button {
                        showPicker = true
                    } label: {
                        HStack {
                            Label("負責人", systemImage: "person.2.fill")
                            Spacer()
                            Text(assigneeText).foregroundStyle(assigneeIds.isEmpty ? .secondary : .primary)
                                .lineLimit(1)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                    .foregroundStyle(.primary)
                    Toggle(isOn: Binding(get: { hasDue }, set: { on in hasDue = on; if on { dueDate = FiveMinuteDateTimePicker.defaultSchedulingTime() } })) {
                        Label("截止日期", systemImage: "clock")
                    }
                    if hasDue {
                        HStack {
                            Text("截止")
                            Spacer()
                            FiveMinuteDateTimePicker(selection: $dueDate).fixedSize()
                        }
                    }
                    MentionTextField(text: $note, placeholder: "備註（選填）", people: lifeStore.mentionPickPeople())
                } footer: {
                    Text("議程項目完成的分數計給指派的負責人；沒指派才計給會議負責人。")
                }
            }
            .navigationTitle("新增議程項目")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("新增") { save() }
                        .bold().foregroundStyle(.indigo)
                        .disabled(content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .sheet(isPresented: $showPicker) {
                NavigationStack {
                    MeetingAssigneePicker(initial: assigneeIds, onDone: { assigneeIds = $0 })
                }
                .appStores()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func save() {
        let item = MeetingItem(content: content.trimmingCharacters(in: .whitespacesAndNewlines),
                               assigneeIds: assigneeIds,
                               dueDate: hasDue ? dueDate : nil,
                               note: note.trimmingCharacters(in: .whitespacesAndNewlines))
        lifeStore.mutateSubordinateMeetingFields(subordinateId: subId, meetingId: meetingId) { m in
            guard let sd = scheduledDate else { m.items.append(item); return }
            if let idx = m.occurrences.firstIndex(where: { $0.scheduledDate == sd }) {
                m.occurrences[idx].items.append(item)
            } else {
                m.occurrences.append(MeetingOccurrence(scheduledDate: sd, items: [item]))
            }
        }
        dismiss()
    }
}
