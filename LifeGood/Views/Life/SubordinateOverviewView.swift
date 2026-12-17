import SwiftUI
import UIKit

// MARK: - 美化紀錄（SubordinateOverviewView）
// [2026-06 v1] 本次美化方向：
//   1. sectionHeader：升級為「漸層 Capsule 左側條 + 彩色圓形圖示圈 + 計數徽章膠囊」，
//      對齊 LifeOverviewView / FinanceChartView.sectionHeader 視覺規格
//   2. 各區塊列（請假 / 會議 / 任務）：改用 36pt 漸層圓形圖示 + 細邊框，
//      加入列間 Divider（.leading 對齊）；標籤膠囊改 Capsule（對齊全域規格）
//   3. emptyHint：從純文字升級為「小型空狀態：40pt 圖示圓 + 主色 + 說明文字」，
//      視覺重量對齊 OverviewView.emptyPlaceholder
//   4. 整體加入交錯淡入 + 向上進場動畫（sectionAppeared），
//      對齊 LifeOverviewView.timelineRowsAppeared 動畫規格
//   5. 三個主區塊（請假 / 會議 / 任務）最外層加 shadow + 極細 overlay 邊框，
//      提升深色模式下的邊界感與層次，對齊 OverviewView categoryBreakdownSection
// [2026-06 v2] 本次美化方向：
//   6. summaryHeroCard：日期選取器上方新增藍綠漸層英雄卡，顯示部屬總人數 +
//      今日請假 / 今日會議 / 待辦任務三格 KPI；三顆散景裝飾圓 + 頂部玻璃光澤
//      （white.opacity(0.18)），對齊 SubordinateView.summaryStatsCard /
//      VariableExpenseView.monthSummaryHeader 英雄卡規格；
//      heroAppeared spring 進場動畫（透明度 + Y 位移 16pt），段落進場延遲 0.10s
//   7. 時間標籤 Capsule 升級：leaveRow / meetingRow / taskRow 中裸 clock + 時間文字
//      升級為 tertiarySystemFill 底色 Capsule 徽章，
//      對齊 CareerView v2 / OverviewView.recentRow 日期 Capsule 設計語言
//   8. 彩色膠囊補細邊框：leaveType / 會議時長 / 截止日 / 部屬姓名膠囊補
//      Capsule().stroke(color.opacity(0.22), lineWidth:0.6)，
//      對齊全 App 膠囊描邊規格（BusinessCardView v2 / StockDetailView v2）
//   9. 雙層 shadow 升級：各卡片由單層 black.opacity(0.06) 升級為雙層
//      （色調主光暈 + 黑底基礎陰影），提升立體感，
//      對齊 SubordinateDetailView.headerCard / FamilyMembersResumeView v2 規格
// [2026-06 v3] 本次美化方向：
//  10. heroKpiCell 補圖示圓：icon 參數原未渲染，補 28pt LinearGradient 白色半透明
//      圖示圓（white.opacity(0.20)）+ 圖示，讓每格 KPI 有視覺錨點，
//      對齊 vehicleKpiCell（VehicleDetailView）/ statsStrip（FamilyView）設計規格；
//      KPI 分隔線高度由 36 升為 48 以配合新高度
//  11. summaryHeroCard 散景圓升級：右上主圓由 90pt/opacity 0.10 升至
//      140pt/opacity 0.13，對齊全 App 三顆散景標準規格（140/90/55 pt）
//  12. summaryHeroCard「共 N 人」徽章：補
//      .overlay(Capsule().stroke(.white.opacity(0.30), lineWidth: 0.75))，
//      對齊全 App Capsule 計數徽章細邊框規格
//  13. summaryHeroCard shadow 強化：主色光暈 opacity 由 0.30 升至 0.38，
//      對齊 SubordinateDetailView.headerCard / MyCalendarView.calendarHeroCard 規格
//  14. leaveRow / meetingRow 圖示圓：補
//      .shadow(color: color.opacity(0.18), radius: 5, x: 0, y: 2)，
//      對齊 SubordinateDetailView.recordRow / meetingSection 規格
//  15. meetingItemOverviewRow / reportRow 切換按鈕：從裸 circle 圖示
//      升級為 36pt LinearGradient 漸層圓 ZStack，
//      對齊 taskRow / SubordinateDetailView.weeklyReportSection 視覺規格
// [2026-08 v4] 承接 v3 遺留缺口，taskRow 圖示圓補齊陰影統一：
//  16. taskRow 打勾圖示圓（36pt 漸層 Circle）複查後發現是本檔案四個列元件
//      （leaveRow / meetingRow / reportRow / meetingItemOverviewRow）中唯一
//      沒有 .shadow(color: accent.opacity(0.18), radius: 5, x: 0, y: 2) 的一個，
//      補齊後四列圖示圓陰影節奏完全統一。純視覺層調整，toggleTaskCompletion
//      等既有邏輯完全未變動。
//   （本檔案四個列元件圖示圓的 fill + stroke + shadow 節奏已全數收斂一致；
//    下次美化本檔案時可轉往其他仍留有待辦的畫面）

struct SubordinateOverviewView: View {
    @EnvironmentObject var lifeStore: LifeStore
    /// [v25.693] 部屬總覽收起來了：從我的行事曆右上〔部屬〕選單用 sheet 打開時，左上多一顆〔關閉〕
    var showsCloseButton = false
    @Environment(\.dismiss) private var dismiss
    @State private var selectedDate = Date()
    @State private var heroAppeared = false
    /// 看板蛋糕鈕開啟的生日名單視窗
    @State private var showBirthdaySheet = false
    /// [v25.348] 我的績效互評票
    @State private var showPerformanceSheet = false

    /// 今年我的票是否已送出（決定獎盃鈕亮不亮）
    private var hasSubmittedPerformance: Bool {
        let y = Calendar.current.component(.year, from: Date())
        return lifeStore.performanceBallot(year: y, raterId: PerformanceBallot.selfRaterId)?.isSubmitted == true
    }
    @State private var sectionAppeared = false
    @State private var showCompleted = false
    @State private var editTarget: OverviewEditTarget?
    /// [v25.443] 改會議條目的「開會時間」（改期／另外加開一場）
    @State private var sessionEdit: SessionEditTarget?

    struct SessionEditTarget: Identifiable {
        let id = UUID()
        let subId: UUID
        let meetingId: UUID
        let itemId: UUID
    }
    /// [v25.389] 逾期才打勾時跳出來問「要不要算壓線準時」的請求（見 LateCompletionGate）
    @State private var lateRequest: LateCompletionRequest?
    @State private var addPersonalKind: PersonalEventKind?   // 新增我的會議 / 事務
    @State private var subAddKind: SubAddKind?               // 新增部屬任務 / 會議 / 報告
    /// [v25.588 部屬匯出] 右上 ⤴ ▸〔匯出圖片…〕〔匯出文字…〕→ 選項頁 TeamExportSheet（先選再出）
    @State private var teamExportRequest: TeamExportRequest?
    /// [v25.590 轉組織 v1a-1] 看板下「待分派」卡點一列打開那一張交接單（要退回這一件：刪這一行、看板下那一行卡片、.sheet(item: $orgMoveSheet)）
    @State private var orgMoveSheet: OrgMoveSheetRequest?
    /// 暫時只看某位部屬（點項目上的人名膠囊設定；點 ✕ 或再點同一人取消）。
    /// 刻意用 @State 不落地：這是「看一眼」的臨時篩選，關掉頁面就重置。
    @State private var filterPersonId: UUID?

    /// 點擊總覽項目要開啟的編輯目標
    private enum OverviewEditTarget: Identifiable {
        case leave(subId: UUID, rec: SubordinateRecord)
        case meeting(subId: UUID, meeting: SubordinateMeeting)
        case task(subId: UUID, task: SubordinateTask)
        case report(subId: UUID, report: WeeklyReport)
        var id: String {
            switch self {
            case .leave(_, let r):   return "l_\(r.id.uuidString)"
            case .meeting(_, let m): return "m_\(m.id.uuidString)"
            case .task(_, let t):    return "t_\(t.id.uuidString)"
            case .report(_, let r):  return "r_\(r.id.uuidString)"
            }
        }
        /// 轉為預覽卡片參照
        var itemRef: SubordinateItemRef {
            switch self {
            case .leave(let s, let r):   return .leave(subId: s, rec: r)
            case .meeting(let s, let m): return .meeting(subId: s, meeting: m)
            case .task(let s, let t):    return .task(subId: s, task: t)
            case .report(let s, let r):  return .report(subId: s, report: r)
            }
        }
    }

    private let calendar = Calendar.current

    private func isSameDay(_ a: Date, _ b: Date) -> Bool {
        calendar.isDate(a, inSameDayAs: b)
    }

    // MARK: - 當日請假

    /// 各清單共用的部屬來源：套用「只看某人」篩選
    /// [v25.593 轉組織 v2] 只讀在職的（已轉出的人不在總覽；judge §3.6、brief §4-7）。要退回這一件：兩個 activeSubordinates 改回 subordinates
    private var visibleSubordinates: [Subordinate] {
        guard let pid = filterPersonId else { return lifeStore.activeSubordinates }
        return lifeStore.activeSubordinates.filter { $0.id == pid }
    }

    /// [v5] 判斷抽到 TeamDay.leaves（部屬今天小工具同一份），行為不變
    private var todayLeaves: [(sub: Subordinate, rec: SubordinateRecord)] {
        TeamDay.leaves(on: selectedDate, in: visibleSubordinates, calendar: calendar)
    }

    // MARK: - 當日會議

    private var todayMeetings: [(sub: Subordinate, meeting: SubordinateMeeting)] {
        visibleSubordinates.flatMap { sub in
            sub.meetings
                .filter { isSameDay($0.date, selectedDate) }
                .map { (sub, $0) }
        }
        .sorted { $0.meeting.date < $1.meeting.date }
    }

    // MARK: - 報告（本週全部 + 任何未完成 / 逾期）

    /// 報告呈現狀態（[v5] 搬到 TeamDay，部屬今天小工具的「週報逾期」同一個判斷）
    typealias ReportStatus = TeamDay.ReportStatus

    /// 顯示規則：本週的報告（含已完成）+ 任何未完成的報告（含逾期、未來週）
    /// 排序：未完成優先（逾期最前 → 日期舊到新），其後已完成（日期新到舊）
    /// [v5] 判斷抽到 TeamDay.reports（選取日所在的自然週＝TeamDay.weekInterval），行為不變
    private var displayedReports: [(sub: Subordinate, report: WeeklyReport, status: ReportStatus)] {
        TeamDay.reports(on: selectedDate, in: visibleSubordinates, calendar: calendar)
    }

    // MARK: - 當日任務（進行中或當日到期）

    /// [v5] 判斷抽到 TeamDay.dayTasks（開始日或截止日是選取日、未完成），行為不變
    private var todayTasks: [(sub: Subordinate, task: SubordinateTask)] {
        TeamDay.dayTasks(on: selectedDate, in: visibleSubordinates, calendar: calendar)
    }

    /// 所有部屬、所有日期的「未完成」任務總清單（逾期排最前，再依截止日 / 日期）
    /// [v5] 抽到 TeamDay.incompleteTasks（部屬今天小工具的任務順序同這一份），行為不變
    private var incompleteTasks: [(sub: Subordinate, task: SubordinateTask)] {
        TeamDay.incompleteTasks(in: visibleSubordinates)
    }

    /// 所有部屬、所有會議的「未完成」議程項目（依會議日期新到舊）
    ///
    /// [v25.443] 改用 itemContexts 而不是 allItems：要顯示並能修改「這一項在哪一場、
    /// 那一場什麼時候開」，就必須帶著場次，allItems 把那個資訊攤掉了。
    private var incompleteMeetingItems: [(sub: Subordinate, meeting: SubordinateMeeting,
                                          ctx: SubordinateMeeting.ItemContext)] {
        visibleSubordinates.flatMap { sub in
            sub.meetings.flatMap { m in
                m.itemContexts.filter { !$0.item.isCompleted }
                    .map { (sub: sub, meeting: m, ctx: $0) }
            }
        }
        .sorted { $0.meeting.date > $1.meeting.date }
    }


    /// [v4 裁定] 部屬總覽最上面轉組織那四張卡（沒有的那張是 EmptyView、不佔位；包成一個是為了外層 VStack 子 view 不超過 10 個）
    @ViewBuilder
    private var orgMoveCards: some View {
        // [v25.592 轉組織 v1b] 「今天生效」：到了、部門還沒改的（沒自動改的、卡住的；judge §3.5、§7 v1b 做好標準 3）。
        // 沒有就整張不出現、不佔位；點標題開那張交接單（同一個 orgMoveSheet）。要退回這一件：刪這兩行
        OrgMoveDueCard { id in orgMoveSheet = OrgMoveSheetRequest(moveId: id) }
            .padding(.horizontal)

        // [v25.597 轉組織 v4]「回來了」：暫時離開回來那天以後、代理的還沒還也還沒留的（〔還給林志豪〕〔留給代理人〕不用訂閱）。
        // 沒有就整張不出現、不佔位；點標題開那張交接單（同一個 orgMoveSheet）。要退回這一件：刪這兩行
        OrgMoveReturnCard { id in orgMoveSheet = OrgMoveSheetRequest(moveId: id) }
            .padding(.horizontal)

        // [v25.590 轉組織 v1a-1] 「待分派 N」〔分給…〕（judge §4.9；沒有待分派時整張不出現、不佔位；〔分給…〕不用訂閱）
        OrgMovePendingCard { id in orgMoveSheet = OrgMoveSheetRequest(moveId: id) }
            .padding(.horizontal)

        // [v25.593 轉組織 v2]「我接的（N）」：〔交出去〕給「我」的事（judge §3.6；沒有就整張不出現、不佔位；打勾不用訂閱）。
        // 要退回這一件：刪這兩行與檔尾的 OrgMoveMineCard
        OrgMoveMineCard { id in orgMoveSheet = OrgMoveSheetRequest(moveId: id) }
            .padding(.horizontal)
    }

    var body: some View {
        // body 單次計算，傳入各子區塊，避免各 section 各自重複 flatMap+filter+sort
        // （v25.118 補齊 reports／dayTasks／meetingItems／completedEntries 四項遺漏的同型快取，
        //  原本 reportSection／taskSection／meetingItemsCard 各自獨立呼叫 displayedReports／
        //  todayTasks／incompleteMeetingItems／overviewCompletedEntries，每次 body 重繪都各多跑一次
        //  O(subordinates × records) 全量掃描）
        let leaves    = todayLeaves
        let meetings  = todayMeetings
        let tasks     = incompleteTasks
        let reports   = displayedReports
        let dayTasks  = todayTasks
        let meetingItems = incompleteMeetingItems
        let completedEntries = overviewCompletedEntries
        return NavigationStack {
            AnyView(ScrollView {
                VStack(spacing: 16) {
                    AnyView(summaryHeroCard(leaveCnt: leaves.count,
                                    meetCnt:  meetings.count,
                                    taskCnt:  tasks.count))
                        .opacity(heroAppeared ? 1 : 0)
                        .offset(y: heroAppeared ? 0 : 16)
                        .animation(.spring(response: 0.52, dampingFraction: 0.80), value: heroAppeared)

                    // [v4 裁定] 轉組織那四張卡（今天生效、回來了、待分派、我接的）包成一個 @ViewBuilder（外層 VStack 子 view 不超過 10 個；畫面不變）。
                    // 要退回這一件：把 orgMoveCards 的內容貼回這裡
                    orgMoveCards

                    MacaronDatePicker(selectedDate: $selectedDate)

                    filterBanner

                    AnyView(leaveSection(leaves))
                        .opacity(sectionAppeared ? 1 : 0)
                        .offset(y: sectionAppeared ? 0 : 14)
                        .animation(.spring(response: 0.48, dampingFraction: 0.80).delay(0.05), value: sectionAppeared)

                    AnyView(reportSection(reports))
                        .opacity(sectionAppeared ? 1 : 0)
                        .offset(y: sectionAppeared ? 0 : 14)
                        .animation(.spring(response: 0.48, dampingFraction: 0.80).delay(0.11), value: sectionAppeared)

                    AnyView(meetingSection(meetings))
                        .opacity(sectionAppeared ? 1 : 0)
                        .offset(y: sectionAppeared ? 0 : 14)
                        .animation(.spring(response: 0.48, dampingFraction: 0.80).delay(0.15), value: sectionAppeared)

                    AnyView(taskSection(incompleteTasks: tasks, todayTasks: dayTasks,
                                meetingItems: meetingItems, completedEntries: completedEntries))
                        .opacity(sectionAppeared ? 1 : 0)
                        .offset(y: sectionAppeared ? 0 : 14)
                        .animation(.spring(response: 0.48, dampingFraction: 0.80).delay(0.19), value: sectionAppeared)
                }
                .padding(.vertical)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("部屬總覽")
            .onAppear {
                withAnimation(.spring(response: 0.52, dampingFraction: 0.80)) {
                    heroAppeared = true
                }
                withAnimation(.spring(response: 0.50, dampingFraction: 0.82).delay(0.10)) {
                    sectionAppeared = true
                }
            }
            .onDisappear { heroAppeared = false; sectionAppeared = false }
            .lateCompletionConfirm($lateRequest)
            // [v5] 部屬今天小工具：點任務列開那件任務的卡片、點生日開生日名單
            .onDeepLinkTeam(openTask: { openPendingTask() }, openBirthdays: { openPendingBirthdays() })
            // [v25.596 轉組織 v3] 點交接提醒（只有一張）：打開那張交接單（找不到就停在總覽）
            .onOrgMoveNotice { id in openNoticeMove(id) })
            .sheet(item: $editTarget) { target in
                // 點項目先顯示預覽卡片（右上角「編輯」才進入編輯）
                SubordinateItemCard(ref: target.itemRef)
                    .appStores()
            }
            .sheet(item: $sessionEdit) { t in
                MeetingSessionTimeSheet(subordinateId: t.subId, meetingId: t.meetingId,
                                        itemId: t.itemId)
                    .environmentObject(lifeStore)
                    .appStores()
            }
            .toolbar {
                // [v25.693] 從我的行事曆用 sheet 打開：左上〔關閉〕
                if showsCloseButton {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("關閉") { dismiss() }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 14) {
                        exportMenu
                        addMenu
                    }
                }
            }
            // [v25.588 部屬匯出] 匯出前先開選項頁（取代舊的分享面板＋每頁項目數對話框）
            .sheet(item: $teamExportRequest) { req in teamExportSheet(req) }
            // [v25.590 轉組織 v1a-1] 交接單頁（從「待分派」卡點標題）
            .sheet(item: $orgMoveSheet) { req in
                OrgMoveSheetView(moveId: req.moveId)
                    .appStores()
            }
            .sheet(item: $addPersonalKind) { kind in
                PersonalEventEditor(initialDate: selectedDate, editing: nil, initialKind: kind)
                    .appStores()
            }
            .sheet(item: $subAddKind) { kind in
                AddSubItemSheet(kind: kind)
                    .appStores()
            }
            .sheet(isPresented: $showBirthdaySheet) {
                BirthdayOverviewSheet()
                    .appStores()
            }
            .sheet(isPresented: $showPerformanceSheet) {
                PerformanceBallotView(raterId: PerformanceBallot.selfRaterId)
                    .appStores()
            }
        }
    }

    /// [v5] 部屬今天點任務：開那件任務的預覽卡片（同總覽點一列；已刪掉找不到就停在總覽）
    /// [v25.587 轉組織 v0a④] 小工具記下的是寫快照那時候的持有人；任務已經移交給別人就掃全部部屬（同卡片的 liveTask），
    /// 開真正持有人身上那件。（要退回這一件：改回只查 ref.subId 那一位。）
    private func openPendingTask() {
        guard let ref = DeepLinkRouter.shared.takeSubordinateTask(),
              let holderId = lifeStore.taskHolderId(ref.taskId, preferring: ref.subId),
              let sub = lifeStore.subordinates.first(where: { $0.id == holderId }),
              let task = sub.tasks.first(where: { $0.id == ref.taskId }) else { return }
        editTarget = .task(subId: sub.id, task: task)
    }

    /// [v5] 生日名單（看板蛋糕鈕同一個 sheet）
    private func openPendingBirthdays() {
        if DeepLinkRouter.shared.takeBirthdays() { showBirthdaySheet = true }
    }

    /// [v25.596 轉組織 v3] 點交接提醒（只有一張）：那張還在才開（同「待分派」卡點標題那一個 orgMoveSheet）；不在了就停在總覽。
    /// 已經開著別張交接單：先關、下一個 runloop 再開（同一個 sheet(item:) 直接換值不一定會重開）；開著同一張就不動。
    /// 其他 sheet 開著就不管（SwiftUI 一次一張；brief §10-2）
    private func openNoticeMove(_ id: UUID) {
        guard let m = lifeStore.orgMoves.move(id), m.deletedAt == nil else { return }
        // [v25.596 轉組織 v3 審查] 別的 sheet 開著時連 orgMoveSheet 都不設：設了也開不起來，留下一個沒顯示的值，
        // 關掉那張再點同一張時會被下面「開著同一張就不動」擋掉。要退回這一件：刪這一行與 otherOverviewSheetOpen
        guard !otherOverviewSheetOpen else { return }
        let req = OrgMoveSheetRequest(moveId: m.id)
        if let cur = orgMoveSheet {
            guard cur.moveId != m.id else { return }
            orgMoveSheet = nil
            DispatchQueue.main.async { orgMoveSheet = req }
        } else {
            orgMoveSheet = req
        }
    }

    /// [v25.596 轉組織 v3 審查] 部屬總覽上除了交接單以外的 sheet／確認框有沒有開著（點交接提醒時用；brief §10-2）
    private var otherOverviewSheetOpen: Bool {
        if editTarget != nil || sessionEdit != nil || teamExportRequest != nil { return true }
        if addPersonalKind != nil || subAddKind != nil || lateRequest != nil { return true }
        return showBirthdaySheet || showPerformanceSheet
    }

    /// 今天或明天是否有人生日（部屬＋公司組織人員，看板蛋糕鈕亮燈判斷）
    private var hasBirthdaySoon: Bool {
        let cal = Calendar.current
        let today = Date()
        guard let tomorrow = cal.date(byAdding: .day, value: 1, to: today) else { return false }
        let keys = [cal.dateComponents([.month, .day], from: today),
                    cal.dateComponents([.month, .day], from: tomorrow)]
        return BirthdayOverviewSheet.birthdayPeople(in: lifeStore).contains { p in
            let c = cal.dateComponents([.month, .day], from: p.birthday)
            return keys.contains { $0.month == c.month && $0.day == c.day }
        }
    }

    /// 右上角匯出選單。[v25.588 部屬匯出] 先選再出：兩顆都開同一個選項頁（TeamExportSheet，從哪顆進來就先選哪種）。
    /// 舊的〔完整文字〕＋「圖片匯出」7 顆單區按鈕拿掉：選項頁勾一格就是以前那一顆，記住上次之後一樣兩下（design §8.2）。
    private var exportMenu: some View {
        Menu {
            // [v25.614] 選單收起來那一輪先過，下一輪才開（照 StockLedgerCard.addLater）
            Button { DispatchQueue.main.async { teamExportRequest = TeamExportRequest(format: .image) } } label: {
                Label("匯出圖片…", systemImage: "photo")
            }
            Button { DispatchQueue.main.async { teamExportRequest = TeamExportRequest(format: .text) } } label: {
                Label("匯出文字…", systemImage: "text.alignleft")
            }
        } label: {
            Image(systemName: "square.and.arrow.up")
        }
    }

    /// 右上角「＋」選單：新增我的會議／事務，或部屬任務／會議／報告
    private var addMenu: some View {
        Menu {
            Section("我的行事曆") {
                // [v25.614] 選單收起來那一輪先過，下一輪才開（照 StockLedgerCard.addLater）
                Button { DispatchQueue.main.async { addPersonalKind = .meeting } } label: { Label("新增會議", systemImage: "person.3.fill") }
                Button { DispatchQueue.main.async { addPersonalKind = .task } } label: { Label("新增事務", systemImage: "checklist") }
            }
            Section("部屬") {
                Button { DispatchQueue.main.async { subAddKind = .task } } label: { Label("新增部屬任務", systemImage: "checklist") }
                Button { DispatchQueue.main.async { subAddKind = .meeting } } label: { Label("新增部屬會議", systemImage: "person.3.fill") }
                Button { DispatchQueue.main.async { subAddKind = .report } } label: { Label("新增部屬報告", systemImage: "doc.text.fill") }
            }
        } label: {
            Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(.green)
        }
    }

    // MARK: - [v25.588 部屬匯出] 匯出：選項頁＋出圖
    //
    // 舊的 7 顆單區圖片（startExport／exportImagePaged／exportImage／exportImageContent）、〔完整文字〕（exportText）
    // 和它們的 DateFormatter（stampFmt、shareDateFmt…，沒固定西曆＝B9）都拿掉了：
    // 文字、提醒、件數在選項頁用 TeamExportComposer 組（西曆），這裡只負責出圖。
    // 留著：exportSectionTitle（出圖的區塊標題）、sliceTallImage（PerformanceExportView 在用）。

    /// 右上 ⤴ 開的選項頁。日期、「只看」照畫面帶進去（選項頁裡可以改，不回寫畫面）；
    /// 出圖叫 teamExportImage（用這一頁自己的列，出圖模式）。
    private func teamExportSheet(_ req: TeamExportRequest) -> AnyView {
        TeamExportSheet(initialFormat: req.format, day: selectedDate, onlyPersonId: filterPersonId,
                        makeImage: { model, perPage in teamExportImage(model, perPage: perPage) })
            .appStores()
    }

    /// 部屬總覽的圖（design §8.6）：每頁抬頭「📊 部屬總覽｜2026/10/28 (週三)」（右邊「只看：王小明」）、
    /// 看板（勾了才有，第 1 張開頭）、勾的區塊（照文字版順序：請假、報告、當日會議、未完成會議條目、當日任務、未完成任務、完成項目），
    /// 最後一張多一行灰字「（這天沒有：…）」。
    /// 資料一律取自 m（選項頁按〔匯出…〕那一刻 TeamExportComposer.resolve 的那一份），這裡不再篩一次；
    /// 0 列（只要看板、或勾的全是 0 筆）renderPaged 自己改整張一張（灰字放看板下面）。
    /// 檔名「部屬總覽_20261028_1020_1之2.jpg」（西曆、不放名字、不再帶區塊名）。
    @MainActor
    private func teamExportImage(_ m: TeamExportModel, perPage: Int?) -> SubExportRenderResult {
        let trailing: String = m.onlyPersonName.map { "只看：" + $0 } ?? ""
        let header = SubExportImage.pageHeader(title: "📊 部屬總覽｜" + TeamExportComposer.shareDate(m.day),
                                               trailing: trailing)
        let board: AnyView? = m.options.includeBoard ? teamExportBoard(m) : nil
        let empty: [String] = TeamExportComposer.emptyLabels(m)
        let note: String? = empty.isEmpty ? nil : "（這天沒有：" + empty.joined(separator: "、") + "）"
        var items: [PagedExportItem] = teamExportItems(m)
        if let note {
            items.append(.sectionHeader(AnyView(teamExportNote(note))))
        }
        return SubExportImage.renderPaged(baseName: SubExportComposer.teamFileBase, header: header, board: board,
                                          items: items, perPage: perPage, emptyNote: note, now: Date())
    }

    /// 出圖的看板：畫面上那張英雄卡（forExport：沒有獎盃、蛋糕按鈕），三格＝這份匯出的筆數（同文字版的「👥 共 3 人｜…」那一行）；
    /// 不是今天時「今日」改「當日」；「共 N 人」＝這份的人數（只看一位時是 1）。
    private func teamExportBoard(_ m: TeamExportModel) -> AnyView {
        AnyView(summaryHeroCard(leaveCnt: m.leaves.count, meetCnt: m.dayMeetings.count,
                                taskCnt: m.openTaskTotal, forExport: true,
                                dayWord: TeamExportComposer.dayWord(m), peopleCount: m.subs.count))
    }

    /// 各區：標題（.sectionHeader）＋每筆一列（.row）。列都是出圖模式：沒有跑馬燈、沒有可點的東西、
    /// 第二行的預覽字只放文字版也有的（請假事由要勾〔事由〕；任務內容、報告備註不放）。
    /// .row 的總數一定等於 m.pageRowCount（每筆一列；選項頁「約 N 張」才準）。
    @MainActor
    private func teamExportItems(_ m: TeamExportModel) -> [PagedExportItem] {
        let showReason: Bool = m.options.leaveReason
        var out: [PagedExportItem] = []
        if m.isSelected(.leaves) && !m.leaves.isEmpty {
            out.append(exportTitleItem("當日請假", icon: "calendar.badge.minus", color: .teal, count: m.leaves.count))
            for it in m.leaves {
                out.append(.row(AnyView(leaveRow(it.sub, it.rec, forExport: true, showReason: showReason))))
            }
        }
        if m.isSelected(.reports) && !m.reports.isEmpty {
            out.append(exportTitleItem("報告（本週 / 待辦）", icon: "doc.text.fill", color: .purple,
                                       count: m.reports.count))
            for it in m.reports {
                out.append(.row(AnyView(reportRow(it.sub, it.report, status: it.status, forExport: true))))
            }
        }
        if m.isSelected(.meetings) {
            if !m.dayMeetings.isEmpty {
                out.append(exportTitleItem("當日會議", icon: "person.3.fill", color: .indigo,
                                           count: m.dayMeetings.count))
                for it in m.dayMeetings {
                    out.append(.row(AnyView(meetingExportRow(it.sub, it.meeting))))
                }
            }
            if !m.meetingItems.isEmpty {
                out.append(exportTitleItem("未完成會議條目", icon: "person.3.sequence.fill", color: .indigo,
                                           count: m.meetingItems.count))
                for it in m.meetingItems {
                    out.append(.row(AnyView(meetingItemOverviewRow(it.sub, it.meeting, it.ctx, forExport: true))))
                }
            }
        }
        if m.isSelected(.tasks) {
            if !m.dayTasks.isEmpty {
                out.append(exportTitleItem("當日任務", icon: "checklist", color: .cyan, count: m.dayTasks.count))
                for it in m.dayTasks {
                    out.append(.row(AnyView(taskRow(it.sub, it.task, forExport: true))))
                }
            }
            if !m.openTasks.isEmpty {
                out.append(exportTitleItem("未完成任務", icon: "tray.full.fill", color: .orange,
                                           count: m.openTasks.count))
                for it in m.openTasks {
                    out.append(.row(AnyView(taskRow(it.sub, it.task, forExport: true))))
                }
            }
        }
        if m.isSelected(.completed) && !m.completed.isEmpty {
            let title: String = "完成項目（" + TeamExportComposer.completedRangeText(m) + "）"
            out.append(exportTitleItem(title, icon: "checkmark.circle.fill", color: .green, count: m.completed.count))
            for c in m.completed {
                out.append(.row(AnyView(completedExportRow(c))))
            }
        }
        #if DEBUG
        var rows = 0
        for item in out {
            if case .row = item { rows += 1 }
        }
        assert(rows == m.pageRowCount, "[v25.588] 部屬總覽出圖列數 \(rows) 跟 pageRowCount \(m.pageRowCount) 對不起來")
        #endif
        return out
    }

    private func exportTitleItem(_ title: String, icon: String, color: Color, count: Int) -> PagedExportItem {
        .sectionHeader(AnyView(exportSectionTitle(title, icon: icon, color: color, count: count)))
    }

    /// 最後一張的灰字「（這天沒有：當日會議）」（同文字版最後一行）
    private func teamExportNote(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// [v25.588 部屬匯出] 當日會議的出圖列。畫面上的 meetingRow 主題是跑馬燈（靜態圖捲不動）、底下掛一串可打勾的議程按鈕；
    /// 出圖改走 ItemRow 出圖模式：主題整行折行、膠囊 時間／分鐘／人（不能點）。
    /// 不列議程：議程在「未完成會議條目」那一區（同文字版）。
    private func meetingExportRow(_ sub: Subordinate, _ meeting: SubordinateMeeting) -> some View {
        ItemRow(
            chips: meetingChips(sub, meeting, forExport: true),
            title: meeting.topic.isEmpty ? "未命名會議" : meeting.topic,
            leading: { ItemIconDisc(icon: "person.3.fill", color: .indigo, iconSize: 12) }
        )
    }

    /// [v25.588 部屬匯出] 完成項目的出圖列（畫面上的「已完成」是可收合、可點的按鈕列，出圖另寫這支靜態的）：
    /// 綠勾圓、膠囊〔報告／議程／任務〕〔名字（議程是「名字・會議名」）〕〔完成 10/27 16:05〕、標題整行折行。
    /// 不畫準時／逾期章：部屬總覽沒有「逾期、準時」那個開關（同文字版只寫日子）。
    private func completedExportRow(_ c: TeamExportModel.CompletedLine) -> some View {
        ItemRow(
            chips: completedExportChips(c),
            title: c.title,
            leading: { ItemIconDisc(icon: "checkmark.circle.fill", color: .green) }
        )
    }

    private func completedExportChips(_ c: TeamExportModel.CompletedLine) -> [ItemChip] {
        let g = SubExportComposer.gregorian
        let look = completedKindLook(c.kind)
        var chips: [ItemChip] = [ItemChip(id: "kind", text: look.label, color: look.color)]
        if !c.subtitle.isEmpty {
            chips.append(ItemChip(id: "who", text: c.subtitle, color: .secondary))
        }
        if let at = c.at {
            let when: String = "完成 " + SubExportComposer.shortMD(at, cal: g) + " " + SubExportComposer.hm(at, cal: g)
            chips.append(ItemChip(id: "at", text: when, color: .green, icon: "clock"))
        }
        return chips
    }

    /// 完成項目種類的字與顏色（照畫面「已完成」CompletedEntry.Kind 的顏色：報告紫、會議靛、任務青；議程寫「議程」同文字版）
    private func completedKindLook(_ k: SubExportCompletedKind) -> (label: String, color: Color) {
        switch k {
        case .report: return ("報告", .purple)
        case .agenda: return ("議程", .indigo)
        case .task: return ("任務", .cyan)
        }
    }

    /// 模組分頁用的區塊標題：sectionHeader 的無內距版（模組自己會加水平內距）
    private func exportSectionTitle(_ title: String, icon: String, color: Color, count: Int) -> some View {
        HStack(spacing: 10) {
            Capsule()
                .fill(LinearGradient(colors: [color, color.opacity(0.55)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 4, height: 18)
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
            Text(title).font(.subheadline.weight(.bold))
            Spacer()
            Text("\(count) 筆")
                .font(.caption2.weight(.semibold)).foregroundStyle(color)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(color.opacity(0.10)).clipShape(Capsule())
                .overlay(Capsule().stroke(color.opacity(0.22), lineWidth: 0.75))
        }
    }

    /// 長圖切頁：超過 maxPageHeightPt 就依像素座標裁成多張。
    /// 相鄰兩頁重疊 24pt——切線落在一列文字中間時，那行字在下一頁還能完整看到。
    static func sliceTallImage(_ image: UIImage, maxPageHeightPt: CGFloat) -> [UIImage] {
        guard image.size.height > maxPageHeightPt * 1.2, let cg = image.cgImage else { return [image] }
        let scale = image.scale
        let overlapPt: CGFloat = 24
        let pageHeightPx = Int(maxPageHeightPt * scale)
        let overlapPx = Int(overlapPt * scale)
        let totalPx = cg.height
        var pages: [UIImage] = []
        var yPx = 0
        while yPx < totalPx {
            let h = min(pageHeightPx, totalPx - yPx)
            // 最後一小截（不足 1/4 頁）併入前一頁，避免尾頁只有兩行
            if h < pageHeightPx / 4, var last = pages.popLast().flatMap({ $0.cgImage }) {
                let mergedTop = max(0, totalPx - pageHeightPx)
                if let merged = cg.cropping(to: CGRect(x: 0, y: mergedTop,
                                                       width: cg.width,
                                                       height: totalPx - mergedTop)) {
                    last = merged
                }
                pages.append(UIImage(cgImage: last, scale: scale, orientation: image.imageOrientation))
                break
            }
            guard let slice = cg.cropping(to: CGRect(x: 0, y: yPx, width: cg.width, height: h)) else { break }
            pages.append(UIImage(cgImage: slice, scale: scale, orientation: image.imageOrientation))
            if yPx + h >= totalPx { break }
            yPx += pageHeightPx - overlapPx
        }
        return pages.isEmpty ? [image] : pages
    }

    // MARK: - 請假

    private func leaveSection(_ leaves: [(sub: Subordinate, rec: SubordinateRecord)]) -> some View {
        return VStack(alignment: .leading, spacing: 0) {
            sectionHeader("請假", icon: "calendar.badge.minus", color: .teal, count: leaves.count)

            if leaves.isEmpty {
                emptyHint("當日無人請假", icon: "calendar.badge.minus", color: .teal)
            } else {
                ForEach(Array(leaves.enumerated()), id: \.element.rec.id) { idx, item in
                    leaveRow(item.sub, item.rec)

                    if idx < leaves.count - 1 {
                        Divider().padding(.leading, 62)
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
        .shadow(color: Color.teal.opacity(0.12), radius: 10, x: 0, y: 4)
        .shadow(color: .black.opacity(0.05), radius: 3, x: 0, y: 1)
        .padding(.horizontal)
    }

    // MARK: - 報告彙整

    private func reportSection(_ reports: [(sub: Subordinate, report: WeeklyReport, status: ReportStatus)]) -> some View {
        // 已完成移至底部「已完成」收合區，這裡只顯示未完成（逾期/本週/待辦）
        let rows = reports.filter { $0.status != .done }
        return VStack(alignment: .leading, spacing: 0) {
            sectionHeader("報告（本週 / 待辦）", icon: "doc.text.fill", color: .purple, count: rows.count)

            if rows.isEmpty {
                emptyHint("本週無報告、無待辦報告", icon: "doc.text.fill", color: .purple)
            } else {
                ForEach(Array(rows.enumerated()), id: \.element.report.id) { idx, item in
                    reportRow(item.sub, item.report, status: item.status)

                    if idx < rows.count - 1 {
                        Divider().padding(.leading, 62)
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
        .shadow(color: Color.purple.opacity(0.12), radius: 10, x: 0, y: 4)
        .shadow(color: .black.opacity(0.05), radius: 3, x: 0, y: 1)
        .padding(.horizontal)
    }

    /// 狀態標籤文案與顏色
    private func reportStatusBadge(_ status: ReportStatus) -> (text: String, color: Color)? {
        switch status {
        case .overdue:  return ("逾期", .red)
        case .thisWeek: return ("本週", .purple)
        case .pending:  return ("待辦", .orange)
        case .done:     return nil
        }
    }

    /// [v25.355] 改用共用的 ItemRow 模板：左側漸層圓＝可點的完成勾選，
    /// 報告類型／狀態／人員／日期改走膠囊橫向捲軸。
    /// [v25.588 部屬匯出] forExport＝出圖模式（teamExportItems 用）：整列、勾選圓、人名膠囊都不能點，
    /// 不放備註預覽（文字版沒有備註）。畫面上的呼叫不傳，照舊。
    private func reportRow(_ sub: Subordinate, _ report: WeeklyReport, status: ReportStatus,
                           forExport: Bool = false) -> some View {
        let accent: Color = report.isCompleted ? .green : .purple
        var tap: (() -> Void)? = nil
        var toggle: (() -> Void)? = nil
        if !forExport {
            tap = { editTarget = .report(subId: sub.id, report: report) }
            toggle = {
                lateRequest = LateCompletionGate.report(
                    lifeStore, subordinateId: sub.id, report: report)
            }
        }
        let preview: String? = forExport ? nil : report.note
        return ItemRow(
            chips: reportChips(sub, report, status: status, forExport: forExport),
            title: report.topic.isEmpty ? "未命名報告" : report.topic,
            titleIsMuted: report.isCompleted,
            titleStrikethrough: report.isCompleted,
            preview: preview,
            previewLineLimit: 1,
            extra: report.isCompleted
                ? AnyView(CompletionStamp(completedAt: report.completedAt, due: report.date))
                : nil,
            onTap: tap,
            leading: {
                ItemIconDisc(icon: report.isCompleted ? "checkmark.circle.fill" : "circle",
                             color: accent, action: toggle)
            }
        )
        .opacity(report.isCompleted ? 0.7 : 1)
    }

    private func reportChips(_ sub: Subordinate, _ report: WeeklyReport,
                             status: ReportStatus, forExport: Bool = false) -> [ItemChip] {
        var chips: [ItemChip] = []
        // 分類膠囊排在最前面——放後面不醒目（使用者回饋）
        if !report.reportType.isEmpty {
            chips.append(ItemChip(id: "type", text: report.reportType, color: .purple))
        }
        if let badge = reportStatusBadge(status) {
            chips.append(ItemChip(id: "status", text: badge.text, color: badge.color))
        }
        chips.append(personItemChip(sub, tint: .purple, forExport: forExport))
        chips.append(ItemChip(id: "date", text: reportDateText(report.date),
                              color: .secondary, icon: "calendar"))
        return chips
    }

    private static let reportDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "M/d (E)"
        return f
    }()

    private func reportDateText(_ date: Date) -> String {
        Self.reportDateFormatter.string(from: date)
    }

    // MARK: - 會議

    private func meetingSection(_ meetings: [(sub: Subordinate, meeting: SubordinateMeeting)]) -> some View {
        return VStack(alignment: .leading, spacing: 0) {
            sectionHeader("會議", icon: "person.3.fill", color: .indigo, count: meetings.count)

            if meetings.isEmpty {
                emptyHint("當日無會議", icon: "person.3.fill", color: .indigo)
            } else {
                ForEach(Array(meetings.enumerated()), id: \.element.meeting.id) { idx, item in
                    AnyView(meetingRow(item.sub, item.meeting))

                    if idx < meetings.count - 1 {
                        Divider().padding(.leading, 62)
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
        .shadow(color: Color.indigo.opacity(0.12), radius: 10, x: 0, y: 4)
        .shadow(color: .black.opacity(0.05), radius: 3, x: 0, y: 1)
        .padding(.horizontal)
    }

    // MARK: - 任務

    private func taskSection(incompleteTasks tasks: [(sub: Subordinate, task: SubordinateTask)],
                              todayTasks: [(sub: Subordinate, task: SubordinateTask)],
                              meetingItems: [(sub: Subordinate, meeting: SubordinateMeeting,
                                              ctx: SubordinateMeeting.ItemContext)],
                              completedEntries: [CompletedEntry]) -> some View {
        VStack(spacing: 16) {
            // 當日任務（選取日期、未完成）
            taskGroupCard(title: "當日任務", icon: "checklist", color: .cyan,
                          items: todayTasks, emptyText: "當日無任務")

            // 未完成會議條目（跨所有部屬 / 會議的未完成議程項目）
            meetingItemsCard(meetingItems)

            // 未完成任務（跨所有日期 / 部屬的待辦總清單，逾期排最前）
            // [v25.675] 照截止日分年／月／週收起來（右上角勾；同已完成）
            incompleteTaskFoldCard(tasks)

            // 已完成（報告 / 會議項目 / 任務，可收合；無已完成時不顯示）
            CompletedCollapsibleCard(entries: completedEntries, expanded: $showCompleted)
        }
        .padding(.horizontal)
    }

    /// 跨所有部屬的已完成項目（報告 / 會議議程項目 / 任務），供底部收合卡使用
    private var overviewCompletedEntries: [CompletedEntry] {
        var out: [CompletedEntry] = []
        for sub in visibleSubordinates {
            let who = sub.name.isEmpty ? "未命名" : sub.name
            for r in sub.weeklyReports where r.isCompleted {
                out.append(CompletedEntry(id: r.id, kind: .report, title: r.topic,
                                          subtitle: nil, completedAt: r.completedAt, due: r.date, who: who,
                                          onTap: { editTarget = .report(subId: sub.id, report: r) }))
            }
            for m in sub.meetings {
                for item in m.allItems where item.isCompleted {
                    out.append(CompletedEntry(id: item.id, kind: .meeting, title: item.content,
                                              subtitle: m.topic.isEmpty ? "會議" : m.topic,
                                              completedAt: item.completedAt, due: item.dueDate, who: who,
                                              onTap: { editTarget = .meeting(subId: sub.id, meeting: m) }))
                }
            }
            for t in sub.tasks where t.isCompleted {
                out.append(CompletedEntry(id: t.id, kind: .task, title: t.topic,
                                          subtitle: nil, completedAt: t.completedAt, due: t.dueDate, who: who,
                                          onTap: { editTarget = .task(subId: sub.id, task: t) }))
            }
        }
        return out
    }

    /// 未完成會議條目卡
    /// [v25.675] 使用者 12/11：「部屬總覽的已完成及未完成也用相同規格」——右上角勾〔年〕〔月〕〔週〕，
    /// 照截止日（沒有截止日看那一場開會那天）一層層收起來，最早的在上面；點開哪一組才畫下一層。
    /// 每一筆前面的圈照樣能打勾、點標題看會議和時間，〔打開這場會議〕〔改開會時間〕同以前那一列（我的行事曆 25.671 同一套）。
    /// 出圖（teamExportItems）照舊一筆一列（meetingItemOverviewRow forExport），不受影響
    private func meetingItemsCard(_ items: [(sub: Subordinate, meeting: SubordinateMeeting,
                                             ctx: SubordinateMeeting.ItemContext)]) -> some View {
        cardWrap {
            VStack(alignment: .leading, spacing: 0) {
                sectionHeader("未完成會議條目", icon: "person.3.sequence.fill", color: .indigo,
                              count: items.count, fold: !items.isEmpty)
                if items.isEmpty {
                    emptyHint("沒有未完成的會議條目", icon: "person.3.sequence.fill", color: .indigo)
                } else {
                    let now = Date()
                    // 每一筆是誰的（最底層那一列寫有誰、點名字只看這位）
                    let people: [String: Subordinate] = Dictionary(items.map { ($0.ctx.item.id.uuidString, $0.sub) },
                                                                   uniquingKeysWith: { a, _ in a })
                    TimeFoldList(entries: items.map { it in
                                     TimeFoldEntry(id: it.ctx.item.id.uuidString,
                                                   date: it.ctx.item.dueDate ?? it.ctx.sessionDate,
                                                   line: { meetingItemFoldLine(it.sub, it.meeting, it.ctx) },
                                                   late: it.ctx.item.dueDate.map { $0 < now } ?? false)
                                 },
                                 newestFirst: false, noDateTitle: "沒有日期",
                                 disclosureLabel: "會議條目", color: .indigo,
                                 chips: { foldGroupChips($0, color: .indigo, people: people) })
                        .padding(.bottom, 6)
                }
            }
        }
    }

    /// [v25.675] 未完成任務卡：照截止日（沒有截止日看任務日期，同以前的排序）分年／月／週收起來，最早的在上面。
    /// 每一筆前面的圈照樣能打勾（逾期才打勾一樣先問）、點標題看截止、內容、備註，〔打開這筆任務〕進任務。
    /// 出圖照舊一筆一列（taskRow forExport）
    private func incompleteTaskFoldCard(_ items: [(sub: Subordinate, task: SubordinateTask)]) -> some View {
        cardWrap {
            VStack(alignment: .leading, spacing: 0) {
                sectionHeader("未完成任務", icon: "tray.full.fill", color: .orange, count: items.count,
                              fold: !items.isEmpty)
                if items.isEmpty {
                    emptyHint("沒有未完成任務", icon: "tray.full.fill", color: .orange)
                } else {
                    let now = Date()
                    let people: [String: Subordinate] = Dictionary(items.map { ($0.task.id.uuidString, $0.sub) },
                                                                   uniquingKeysWith: { a, _ in a })
                    TimeFoldList(entries: items.map { it in
                                     TimeFoldEntry(id: it.task.id.uuidString,
                                                   date: it.task.dueDate ?? it.task.date,
                                                   line: { taskFoldLine(it.sub, it.task) },
                                                   late: TeamDay.isOverdue(it.task, at: now))
                                 },
                                 newestFirst: false, noDateTitle: "沒有日期",
                                 disclosureLabel: "任務", color: .orange,
                                 chips: { foldGroupChips($0, color: .orange, people: people) })
                        .padding(.bottom, 6)
                }
            }
        }
    }

    /// [v25.675] 最底層那一組的膠囊：幾筆、逾期幾筆、每位幾筆（名字膠囊點了只看這位，再點一次取消；同以前每一列的名字膠囊）。
    /// 名字膠囊的 id 用「p-部屬 id」：同一排好幾顆，id 不能撞（personItemChip 的 id 都是 "person"）
    private func foldGroupChips(_ list: [TimeFoldEntry], color: Color, people: [String: Subordinate]) -> [ItemChip] {
        var out = [ItemChip(id: "n", text: "\(list.count) 筆", color: color)]
        let late = list.filter(\.late).count
        if late > 0 { out.append(ItemChip(id: "late", text: "逾期 \(late)", color: .red)) }
        var counts: [UUID: Int] = [:]
        var subs: [UUID: Subordinate] = [:]
        for e in list {
            guard let s = people[e.id] else { continue }
            counts[s.id, default: 0] += 1
            if subs[s.id] == nil { subs[s.id] = s }
        }
        let order: [UUID] = counts.keys.sorted { a, b in
            let ca: Int = counts[a] ?? 0
            let cb: Int = counts[b] ?? 0
            if ca != cb { return ca > cb }
            return (subs[a]?.name ?? "") < (subs[b]?.name ?? "")
        }
        for pid in order {
            guard let s = subs[pid] else { continue }
            let active: Bool = filterPersonId == pid
            let name: String = s.name.isEmpty ? "未命名" : s.name
            out.append(ItemChip(id: "p-" + pid.uuidString, text: name + " " + String(counts[pid] ?? 0),
                                color: active ? .indigo : .secondary,
                                isActive: active,
                                onTap: {
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                        filterPersonId = active ? nil : pid
                                    }
                                }))
        }
        return out
    }

    private static let foldDayFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW"); f.dateFormat = "M/d"; return f
    }()

    /// [v25.675] 收在年／月／週底下的一個會議條目：右邊寫誰的、截止（沒有截止寫開會那天）；
    /// 點標題看會議、開會時間、截止；〔打開這場會議〕〔改開會時間〕同以前那一列的開會時間膠囊（改期、另外加開一場）
    private func meetingItemFoldLine(_ sub: Subordinate, _ meeting: SubordinateMeeting,
                                     _ ctx: SubordinateMeeting.ItemContext) -> ItemDisclosure {
        let who = sub.name.isEmpty ? "未命名" : sub.name
        let now = Date()
        var meta: [String] = [who]
        var session = "開會 " + fmtDateTime(ctx.sessionDate)
        if ctx.isCancelled { session += "（取消了）" } else if ctx.isAdHoc { session += "（臨時加開）" } else if ctx.isRescheduled { session += "（改過時間）" }
        var body: [String] = [who + "・" + (meeting.topic.isEmpty ? "未命名會議" : meeting.topic), session]
        if let due = ctx.item.dueDate {
            meta.append("截止 " + Self.foldDayFmt.string(from: due))
            if due < now { meta.append("逾期") }
            body.append("截止 " + fmtDateTime(due) + (due < now ? "（已經過了）" : ""))
        } else {
            meta.append("開會 " + Self.foldDayFmt.string(from: ctx.sessionDate))
        }
        let note = ctx.item.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty { body.append("備註：" + note) }
        let late: Bool = ctx.item.dueDate.map { $0 < now } ?? false
        return ItemDisclosure(id: ctx.item.id.uuidString,
                              badge: late ? "逾期" : nil,
                              badgeColor: late ? .red : nil,
                              title: ctx.item.content.isEmpty ? "未填內容" : ctx.item.content,
                              meta: meta.joined(separator: "・"),
                              body: body.joined(separator: "\n"),
                              actionLabel: "打開這場會議",
                              action: { editTarget = .meeting(subId: sub.id, meeting: meeting) },
                              isChecked: ctx.item.isCompleted,
                              onCheck: {
                                  lateRequest = LateCompletionGate.meetingItem(
                                      lifeStore, subordinateId: sub.id, meetingId: meeting.id, item: ctx.item)
                              },
                              secondaryActionLabel: "改開會時間",
                              secondaryAction: {
                                  sessionEdit = SessionEditTarget(subId: sub.id, meetingId: meeting.id, itemId: ctx.item.id)
                              })
    }

    /// [v25.675] 收在年／月／週底下的一筆未完成任務：右邊寫誰的、截止（沒有截止寫開始那天）、逾期；
    /// 點標題看截止、內容、備註、機台；〔打開這筆任務〕進任務
    private func taskFoldLine(_ sub: Subordinate, _ task: SubordinateTask) -> ItemDisclosure {
        let who = sub.name.isEmpty ? "未命名" : sub.name
        let late = TeamDay.isOverdue(task, at: Date())
        var meta: [String] = [who]
        var body: [String] = []
        if let due = task.dueDate {
            meta.append("截止 " + Self.foldDayFmt.string(from: due))
            body.append("截止 " + fmtDateTime(due) + (late ? "（已經過了）" : ""))
        } else {
            meta.append("開始 " + Self.foldDayFmt.string(from: task.date))
            body.append("開始 " + fmtDateTime(task.date) + "（沒有截止日）")
        }
        if late { meta.append("逾期") }
        if let link = task.equipmentLink {
            let eq = lifeStore.equipmentPool.first { $0.id == link.equipmentId }
            let eqName = eq.map { $0.name.isEmpty ? "未命名設備" : $0.name } ?? link.equipmentName
            let sys = eq?.system ?? link.system
            body.append("機台 " + eqName + (sys.isEmpty ? "" : "・" + sys))
        }
        let content = task.content.trimmingCharacters(in: .whitespacesAndNewlines)
        if !content.isEmpty { body.append(content) }
        let note = task.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty { body.append("備註：" + note) }
        // 標題前的小膠囊：逾期、缺失（應做未作為）寫紅色，打開那一組一眼看得到是哪幾筆
        var badge: String? = nil
        if task.isDereliction { badge = late ? "缺失・逾期" : "缺失" } else if late { badge = "逾期" }
        return ItemDisclosure(id: task.id.uuidString,
                              badge: badge,
                              badgeColor: badge == nil ? nil : .red,
                              title: task.topic.isEmpty ? "未命名任務" : task.topic,
                              meta: meta.joined(separator: "・"),
                              body: body.joined(separator: "\n"),
                              actionLabel: "打開這筆任務",
                              action: { editTarget = .task(subId: sub.id, task: task) },
                              isChecked: task.isCompleted,
                              onCheck: {
                                  lateRequest = LateCompletionGate.task(lifeStore, subordinateId: sub.id, task: task)
                              })
    }

    /// [v25.459] 改走共用的 ItemRow 模板。
    ///
    /// 同一頁的 reportRow／leaveRow／taskRow 早就是 ItemRow 了，只有兩個會議列還是
    /// 手刻的——膠囊擺在一個不會捲動的 HStack 裡，四顆膠囊（會議名稱／截止／開會時間／
    /// 負責人）放不下時 SwiftUI 會去壓縮它們，膠囊裡的文字就被迫換行，
    /// 變成使用者看到的「換行滿奇怪的」。
    ///
    /// ItemChipBar 的做法是橫向捲動 + 單行 + 左右隱沒漸層：放不下就捲，不換行；
    /// 出圖時自動改成換行版（itemRowChipsWrap），分享圖片不會把膠囊捲出畫面。
    ///
    /// 順帶收斂：原本手刻的 36pt 漸層圓與 ItemIconDisc 規格完全相同
    ///（0.22→0.08 漸層、0.18/5/0/2 陰影、0.22 描邊、36pt），換過去沒有視覺差異。
    /// 版面上唯一的變化是膠囊從標題下方移到標題上方——那正是其餘三列的排法。
    /// [v25.588 部屬匯出] forExport＝出圖模式（teamExportItems 用）：整列、勾選圓、開會時間膠囊、人名膠囊都不能點
    ///（人名膠囊不帶「只看」的 ✕）。畫面上的呼叫不傳，照舊。
    private func meetingItemOverviewRow(_ sub: Subordinate, _ meeting: SubordinateMeeting,
                                       _ ctx: SubordinateMeeting.ItemContext,
                                       forExport: Bool = false) -> some View {
        let item = ctx.item
        let accent: Color = item.isCompleted ? .green : .indigo
        var tap: (() -> Void)? = nil
        var toggle: (() -> Void)? = nil
        if !forExport {
            tap = { editTarget = .meeting(subId: sub.id, meeting: meeting) }
            toggle = {
                lateRequest = LateCompletionGate.meetingItem(
                    lifeStore, subordinateId: sub.id, meetingId: meeting.id, item: item)
            }
        }
        return ItemRow(
            chips: meetingItemChips(sub, meeting, ctx, forExport: forExport),
            title: item.content.isEmpty ? "未填內容" : item.content,
            titleIsMuted: item.isCompleted,
            titleStrikethrough: item.isCompleted,
            onTap: tap,
            leading: {
                ItemIconDisc(icon: item.isCompleted ? "checkmark.circle.fill" : "circle",
                             color: accent, action: toggle)
            }
        )
    }

    private func meetingChips(_ sub: Subordinate, _ meeting: SubordinateMeeting,
                              forExport: Bool = false) -> [ItemChip] {
        [ItemChip(id: "time", text: fmtTime(meeting.date), color: .secondary, icon: "clock"),
         ItemChip(id: "dur", text: "\(meeting.durationMinutes) 分鐘", color: .indigo),
         personItemChip(sub, forExport: forExport)]
    }

    private func meetingItemChips(_ sub: Subordinate, _ meeting: SubordinateMeeting,
                                  _ ctx: SubordinateMeeting.ItemContext,
                                  forExport: Bool = false) -> [ItemChip] {
        var chips: [ItemChip] = [
            ItemChip(id: "meeting", text: meeting.topic.isEmpty ? "未命名會議" : meeting.topic,
                     color: .indigo)
        ]
        if let due = ctx.item.dueDate {
            chips.append(ItemChip(id: "due", text: "截止 \(fmtDateTime(due))",
                                  color: due < Date() ? .red : .indigo, icon: "flag.fill"))
        }
        chips.append(sessionItemChip(sub, meeting, ctx, forExport: forExport))
        chips.append(personItemChip(sub, forExport: forExport))
        return chips
    }

    /// 開會時間膠囊。點一下開「開會時間」表單（改期／另外加開一場）。
    ///
    /// [v25.459] 原本是「日曆圖示＋時間＋改期箭頭」三段。ItemChip 只有一個前置圖示，
    /// 所以改成用圖示本身表達狀態。臨時加開與改期在資料上互斥
    ///（setMeetingSessionDate 對臨時場次是直接改 scheduledDate 並清掉 movedTo），
    /// 所以一個圖示就夠，不會有兩種狀態同時成立卻只顯示一種。
    private func sessionItemChip(_ sub: Subordinate, _ meeting: SubordinateMeeting,
                                 _ ctx: SubordinateMeeting.ItemContext,
                                 forExport: Bool = false) -> ItemChip {
        let icon: String = ctx.isAdHoc ? "calendar.badge.plus"
            : (ctx.isRescheduled ? "arrow.triangle.swap" : "calendar")
        let text: String = "開會 \(fmtDateTime(ctx.sessionDate))"
        let color: Color = ctx.isCancelled ? .secondary : .teal
        // [v25.588 部屬匯出] 出圖：同一顆膠囊、不能點
        if forExport {
            return ItemChip(id: "session", text: text, color: color, icon: icon)
        }
        return ItemChip(id: "session", text: text,
                        color: color,
                        icon: icon,
                        onTap: {
                            sessionEdit = SessionEditTarget(subId: sub.id, meetingId: meeting.id,
                                                            itemId: ctx.item.id)
                        })
    }

    /// 請假列的姓名是粗體主標不是膠囊，篩選中在旁邊放一顆獨立的 ✕
    private var clearFilterX: some View {
        Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { filterPersonId = nil }
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 13)).foregroundStyle(.indigo)
        }
        .buttonStyle(.plain)
    }

    /// 篩選中橫幅：清單只剩一個人時，最上面要看得出「為什麼別人都不見了」
    private var filterBanner: some View {
        Group {
            if let pid = filterPersonId,
               let sub = lifeStore.subordinates.first(where: { $0.id == pid }) {
                HStack(spacing: 8) {
                    Image(systemName: "line.3.horizontal.decrease.circle.fill")
                        .font(.system(size: 14)).foregroundStyle(.indigo)
                    Text("只看：\(sub.name.isEmpty ? "未命名" : sub.name)")
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            filterPersonId = nil
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16)).foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Color.indigo.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.indigo.opacity(0.20), lineWidth: 0.6))
                .padding(.horizontal)
            }
        }
    }

    private func taskGroupCard(title: String, icon: String, color: Color,
                               items: [(sub: Subordinate, task: SubordinateTask)],
                               emptyText: String) -> some View {
        cardWrap {
            VStack(alignment: .leading, spacing: 0) {
                sectionHeader(title, icon: icon, color: color, count: items.count)
                if items.isEmpty {
                    emptyHint(emptyText, icon: icon, color: color)
                } else {
                    ForEach(Array(items.enumerated()), id: \.element.task.id) { idx, item in
                        taskRow(item.sub, item.task)
                        if idx < items.count - 1 { Divider().padding(.leading, 62) }
                    }
                }
            }
        }
    }

    /// 任務卡片外框（三個任務分組共用：底色 + 圓角 + 細邊框 + 陰影）
    private func cardWrap<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .background(Color(.systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color(.separator).opacity(0.12), lineWidth: 0.75)
            )
            .shadow(color: .black.opacity(0.08), radius: 10, x: 0, y: 4)
            .shadow(color: .black.opacity(0.04), radius: 3, x: 0, y: 1)
    }

    // MARK: - 列元件

    /// [v25.355] 改用共用的 ItemRow 模板。標題仍是人名（可點＝以這個人篩選），
    /// 假別／時數／時間改走膠囊橫向捲軸。
    /// [v25.588 部屬匯出] forExport＝出圖模式（teamExportItems 用）：標題、整列不能點（沒有「只看」的 ✕）；
    /// 第二行的事由**預設不出去**——只有 showReason（細項〔事由〕勾了）才放，前面寫「事由：」（同文字版）。
    /// 畫面上的呼叫不傳，照舊（畫面第二行照樣是事由）。
    private func leaveRow(_ sub: Subordinate, _ rec: SubordinateRecord,
                          forExport: Bool = false, showReason: Bool = true) -> some View {
        var titleTap: (() -> Void)? = nil
        var tap: (() -> Void)? = nil
        var preview: String? = rec.content
        if forExport {
            let reason = rec.content.trimmingCharacters(in: .whitespacesAndNewlines)
            preview = (showReason && !reason.isEmpty) ? "事由：" + reason : nil
        } else {
            titleTap = {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    filterPersonId = filterPersonId == sub.id ? nil : sub.id
                }
            }
            tap = { editTarget = .leave(subId: sub.id, rec: rec) }
        }
        let title: String = (forExport && sub.name.isEmpty) ? "未命名" : sub.name
        return ItemRow(
            chips: leaveChips(rec),
            title: title,
            titleTap: titleTap,
            titleIsFiltering: !forExport && filterPersonId == sub.id,
            preview: preview,
            previewLineLimit: forExport ? 8 : 1,
            onTap: tap,
            leading: { ItemIconDisc(icon: "calendar.badge.minus", color: .teal, iconSize: 14) }
        )
    }

    private func leaveChips(_ rec: SubordinateRecord) -> [ItemChip] {
        var chips: [ItemChip] = []
        if let lt = rec.leaveType {
            chips.append(ItemChip(id: "type", text: lt.rawValue, color: .teal))
        }
        if let h = rec.leaveHours, h > 0 {
            let text = h.truncatingRemainder(dividingBy: 1) == 0
                ? "\(Int(h))h" : String(format: "%.1fh", h)
            chips.append(ItemChip(id: "hours", text: text, color: .secondary))
        }
        chips.append(ItemChip(id: "time", text: leaveTimeText(rec), color: .secondary, icon: "clock"))
        return chips
    }

    private func leaveTimeText(_ rec: SubordinateRecord) -> String {
        guard let end = rec.endDate else { return fmtTime(rec.date) }
        return fmtTime(rec.date) + " ~ " + fmtTime(end)
    }

    private func meetingRow(_ sub: Subordinate, _ meeting: SubordinateMeeting) -> some View {
        HStack(alignment: .center, spacing: 12) {
            // v3：補 shadow，對齊 SubordinateDetailView.meetingSection 規格
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.indigo.opacity(0.22), Color.indigo.opacity(0.08)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 36, height: 36)
                    .shadow(color: Color.indigo.opacity(0.18), radius: 5, x: 0, y: 2)
                Circle()
                    .stroke(Color.indigo.opacity(0.22), lineWidth: 1)
                    .frame(width: 36, height: 36)
                Image(systemName: "person.3.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.indigo)
            }

            VStack(alignment: .leading, spacing: 4) {
                MarqueeText(meeting.topic.isEmpty ? "未命名會議" : meeting.topic)
                    .font(.subheadline.weight(.semibold))
                // [v25.459] 膠囊改走共用的 ItemChipBar（橫向捲動、單行、左右隱沒漸層）。
                // 這一列刻意沒有整列換成 ItemRow：它底下掛著一串可以逐項打勾的議程項目，
                // 而 ItemRow 的 disclosures 是「可展開的文字子項目」，表達不了那些打勾
                // 按鈕——整列換過去會把打勾功能弄掉。所以只換膠囊這一段。
                ItemChipBar(chips: meetingChips(sub, meeting))
                if !meeting.allItems.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(meeting.allItems) { item in
                            HStack(alignment: .top, spacing: 6) {
                                Button {
                                    lateRequest = LateCompletionGate.meetingItem(
                                        lifeStore, subordinateId: sub.id, meetingId: meeting.id, item: item)
                                } label: {
                                    Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 13))
                                        .foregroundStyle(item.isCompleted ? Color.green : Color.indigo.opacity(0.55))
                                }
                                .buttonStyle(.plain)
                                Text(item.content.isEmpty ? "未填內容" : item.content)
                                    .font(.caption2)
                                    .strikethrough(item.isCompleted, color: .secondary)
                                    .foregroundStyle(item.isCompleted ? .secondary : .primary)
                                    .lineLimit(2)
                            }
                            .opacity(item.isCompleted ? 0.7 : 1)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 4)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .onTapGesture { editTarget = .meeting(subId: sub.id, meeting: meeting) }
    }

    /// [v25.355] 改用共用的 ItemRow 模板：左側漸層圓＝可點的完成勾選，
    /// 人員／時間／截止／設備／系統改走膠囊橫向捲軸（分類多也不會把標題擠掉）。
    /// [v25.588 部屬匯出] forExport＝出圖模式（teamExportItems 用）：整列、勾選圓、人名膠囊都不能點；
    /// 不放內容預覽（文字版沒有內容）；膠囊多〔立案 M/d〕（沒截止的）、〔缺失任務〕（紅，同文字版「⚠️ 缺失任務」）。
    /// 畫面上的呼叫不傳，照舊。
    private func taskRow(_ sub: Subordinate, _ task: SubordinateTask,
                         forExport: Bool = false) -> some View {
        let isOverdue = TeamDay.isOverdue(task, at: Date())   // [v5] 部屬今天小工具的「逾期」同一個判斷
        let accent: Color = task.isCompleted ? .green : (isOverdue ? .red : .cyan)
        let icon = task.isCompleted
            ? "checkmark.circle.fill"
            : (isOverdue ? "exclamationmark.circle.fill" : "circle")
        var tap: (() -> Void)? = nil
        var toggle: (() -> Void)? = nil
        if !forExport {
            tap = { editTarget = .task(subId: sub.id, task: task) }
            toggle = {
                lateRequest = LateCompletionGate.task(
                    lifeStore, subordinateId: sub.id, task: task)
            }
        }
        let preview: String? = forExport ? nil : task.content
        return ItemRow(
            chips: taskChips(sub, task, isOverdue: isOverdue, forExport: forExport),
            title: task.topic.isEmpty ? "未命名任務" : task.topic,
            titleIsMuted: task.isCompleted,
            titleStrikethrough: task.isCompleted,
            preview: preview,
            previewLineLimit: 2,
            extra: task.isCompleted
                ? AnyView(CompletionStamp(completedAt: task.completedAt, due: task.dueDate))
                : nil,
            onTap: tap,
            leading: {
                ItemIconDisc(icon: icon, color: accent, iconSize: 16, action: toggle)
            }
        )
        .opacity(task.isCompleted ? 0.6 : 1)
    }

    private func taskChips(_ sub: Subordinate, _ task: SubordinateTask,
                           isOverdue: Bool, forExport: Bool = false) -> [ItemChip] {
        var chips: [ItemChip] = [personItemChip(sub, forExport: forExport)]
        chips.append(ItemChip(id: "time", text: fmtTime(task.date), color: .secondary, icon: "clock"))
        if let due = task.dueDate {
            chips.append(ItemChip(id: "due", text: "截止 \(fmtDateTime(due))",
                                  color: isOverdue ? .red : .cyan,
                                  icon: isOverdue ? "exclamationmark.triangle.fill" : "clock.badge"))
        } else if forExport {
            // [v25.588 部屬匯出] 出圖：沒截止的寫立案日（西曆，同文字版「立案 6/2」）
            let created: String = "立案 " + SubExportComposer.shortMD(task.date, cal: SubExportComposer.gregorian)
            chips.append(ItemChip(id: "created", text: created, color: .secondary, icon: "calendar"))
        }
        if forExport && task.isDereliction {
            chips.append(ItemChip(id: "dereliction", text: "缺失任務", color: .red,
                                  icon: "exclamationmark.triangle.fill"))
        }
        // 機台警報任務：來源機台＋系統別（顯示用；篩選在部屬明細頁）
        if let link = task.equipmentLink {
            let eq = lifeStore.equipmentPool.first { $0.id == link.equipmentId }
            let eqName = eq.map { $0.name.isEmpty ? "未命名設備" : $0.name } ?? link.equipmentName
            chips.append(ItemChip(id: "eq", text: eqName, color: .teal, icon: "gearshape.2.fill"))
            let sys = eq?.system ?? link.system
            if !sys.isEmpty {
                chips.append(ItemChip(id: "sys", text: sys, color: .cyan))
            }
        }
        return chips
    }

    /// 人員膠囊（可點＝以這個人篩選，點第二次取消）
    /// [v25.588 部屬匯出] forExport：出圖用的同一顆膠囊——不能點、不帶「只看」的加深與 ✕（那是畫面上的狀態）
    private func personItemChip(_ sub: Subordinate, tint: Color = .secondary,
                                forExport: Bool = false) -> ItemChip {
        if forExport {
            return ItemChip(id: "person", text: sub.name.isEmpty ? "未命名" : sub.name, color: tint)
        }
        let active = filterPersonId == sub.id
        return ItemChip(id: "person", text: sub.name.isEmpty ? "未命名" : sub.name,
                        color: active ? .indigo : tint,
                        isActive: active,
                        onTap: {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                filterPersonId = active ? nil : sub.id
                            }
                        })
    }

    // MARK: - 英雄摘要卡

    /// [v25.588 部屬匯出] 出圖多兩個有預設值的參數（畫面上的呼叫一個字不改）：
    /// dayWord＝KPI 標籤的「今日／當日」（匯出的那天不是今天就寫「當日」）；peopleCount＝「共 N 人」（nil＝全部部屬，照舊）。
    /// forExport 時不加外層水平內距：出圖模組（PagedImageExporter／SubExportSinglePage）自己會加 20。
    private func summaryHeroCard(leaveCnt: Int, meetCnt: Int, taskCnt: Int,
                                 forExport: Bool = false, dayWord: String = "今日",
                                 peopleCount: Int? = nil) -> some View {
        // [v25.593 轉組織 v2]「共 N 人」只算在職的。要退回這一件：activeSubordinates 改回 subordinates
        let people: Int = peopleCount ?? lifeStore.activeSubordinates.count
        let outerPadding: CGFloat? = forExport ? 0 : nil
        return VStack(alignment: .leading, spacing: 12) {
            // 標題列
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.22))
                        .frame(width: 36, height: 36)
                    Image(systemName: "person.3.sequence.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Text("部屬總覽")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                Spacer()
                // [v25.295] 生日蛋糕鈕：今天或明天有人生日就亮起來（粉紅），
                // 否則黑白（半透明白）；點開生日名單視窗。匯出圖不畫按鈕。
                // [v25.348] 績效評分鈕（蛋糕左邊）：填「我」的年度同儕排名。
                // 已送出今年的票 → 亮橘色；還沒送出 → 半透明白，和蛋糕鈕同一套規格。
                if !forExport {
                    Button { showPerformanceSheet = true } label: {
                        Image(systemName: "trophy.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(hasSubmittedPerformance ? Color.orange : Color.white.opacity(0.45))
                            .padding(7)
                            .background(hasSubmittedPerformance ? Color.white.opacity(0.92)
                                        : Color.white.opacity(0.16), in: Circle())
                            .overlay(Circle().stroke(.white.opacity(0.30), lineWidth: 0.75))
                            .shadow(color: hasSubmittedPerformance ? Color.orange.opacity(0.45) : .clear,
                                    radius: 5, x: 0, y: 2)
                    }
                    .buttonStyle(.plain)
                }
                if !forExport {
                    Button { showBirthdaySheet = true } label: {
                        Image(systemName: "birthday.cake.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(hasBirthdaySoon ? Color.pink : Color.white.opacity(0.45))
                            .padding(7)
                            .background(hasBirthdaySoon ? Color.white.opacity(0.92)
                                        : Color.white.opacity(0.16), in: Circle())
                            .overlay(Circle().stroke(.white.opacity(0.30), lineWidth: 0.75))
                            .shadow(color: hasBirthdaySoon ? Color.pink.opacity(0.45) : .clear,
                                    radius: 5, x: 0, y: 2)
                    }
                    .buttonStyle(.plain)
                }
                Text("共 \(people) 人")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.88))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color.white.opacity(0.20))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.30), lineWidth: 0.75))
            }

            Rectangle()
                .fill(Color.white.opacity(0.22))
                .frame(height: 0.5)

            HStack(spacing: 0) {
                HeroKpiCell(label: "\(dayWord)請假", value: "\(leaveCnt)",
                            icon: "calendar.badge.minus")
                HeroKpiDivider()
                HeroKpiCell(label: "\(dayWord)會議", value: "\(meetCnt)",
                            icon: "person.3.fill")
                HeroKpiDivider()
                HeroKpiCell(label: "待辦任務", value: "\(taskCnt)",
                            icon: "tray.full.fill")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .heroCardShell(card: .subordinateOverview)
        .padding(.horizontal, outerPadding)
    }


    // MARK: - 輔助元件

    /// 區塊標題列：漸層 Capsule 左條 + 彩色圖示圓 + 計數徽章膠囊
    /// [v25.675] fold：標題列下面靠右多一排〔年〕〔月〕〔週〕（未完成會議條目、未完成任務；跟已完成同一個勾選、同一個位置）
    private func sectionHeader(_ title: String, icon: String, color: Color, count: Int, fold: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeaderRow(title, icon: icon, color: color, count: count)
            if fold {
                HStack {
                    Spacer(minLength: 0)
                    TimeFoldLevelPicker(tint: color)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 6)
            }
        }
    }

    private func sectionHeaderRow(_ title: String, icon: String, color: Color, count: Int) -> some View {
        HStack(spacing: 10) {
            // 漸層 Capsule 左側條（對齊 LifeOverviewView / OverviewView 規格）
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [color, color.opacity(0.55)],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .frame(width: 4, height: 18)

            // 彩色圖示圓
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [color.opacity(0.20), color.opacity(0.08)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 28, height: 28)
                Circle()
                    .stroke(color.opacity(0.22), lineWidth: 0.75)
                    .frame(width: 28, height: 28)
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(color)
            }

            Text(title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.primary)

            Spacer()

            // 計數徽章膠囊
            Text(count > 0 ? "\(count) 筆" : "無")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(count > 0 ? color : Color(.tertiaryLabel))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(count > 0 ? color.opacity(0.10) : Color(.tertiarySystemFill))
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(count > 0 ? color.opacity(0.22) : Color.clear, lineWidth: 0.75)
                )
        }
        .padding(.horizontal, 14)
        .padding(.top, 13)
        .padding(.bottom, 9)
    }

    /// 空狀態提示：小型圖示圓 + 說明文字（對齊 OverviewView.emptyPlaceholder 精簡版）
    private func emptyHint(_ text: String, icon: String, color: Color) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color(.secondarySystemFill))
                    .frame(width: 32, height: 32)
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .light))
                    .foregroundStyle(Color(.secondaryLabel))
            }
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .padding(.bottom, 2)
    }

    private static let fmtTimeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()
    private static let fmtDateTimeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "M/d HH:mm"; return f
    }()

    private func fmtTime(_ date: Date) -> String {
        Self.fmtTimeFormatter.string(from: date)
    }

    private func fmtDateTime(_ date: Date) -> String {
        Self.fmtDateTimeFormatter.string(from: date)
    }
}

// MARK: - 生日名單視窗（看板蛋糕鈕）

/// 看板蛋糕鈕彈出的生日名單：今天／明天生日的人（部屬＋公司組織人員，去重），
/// 並附未來 30 天內即將到來的生日。顯示姓名、星座、日期。
struct BirthdayOverviewSheet: View {
    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss

    struct Person: Identifiable {
        let id: UUID
        let name: String
        let birthday: Date
        /// 身分描述（部屬・職稱／組織人員・部門）
        let roleLine: String
    }

    /// 全部有填生日的人：部屬＋在職組織人員；已連動到「有生日的部屬」的
    /// 組織人員跳過（同一個人不重複列）。
    /// [v25.593 轉組織 v2] 只列在職的部屬；連到已轉出部屬的組織人員也跳過（judge §3.6 生日名單標在職）。
    /// 要退回這一件：activeSubordinates 改回 subordinates、刪 isArchived 那一行
    static func birthdayPeople(in store: LifeStore) -> [Person] {
        var out: [Person] = []
        var subIdsWithBirthday = Set<UUID>()
        for s in store.activeSubordinates {
            guard let bd = s.birthday else { continue }
            subIdsWithBirthday.insert(s.id)
            let role = ["部屬", s.jobTitle].filter { !$0.isEmpty }.joined(separator: "・")
            out.append(Person(id: s.id, name: s.name.isEmpty ? "未命名" : s.name,
                              birthday: bd, roleLine: role))
        }
        for p in store.orgPeople where !p.isInactive {
            guard let bd = p.birthday else { continue }
            if let linked = p.linkedSubordinateId, subIdsWithBirthday.contains(linked) { continue }
            if let linked = p.linkedSubordinateId, OrgMoveIndex.isArchived(linked) { continue }
            let dept = p.departmentId.flatMap { id in
                store.departments.first { $0.id == id }?.name
            } ?? ""
            let role = ["組織人員", dept].filter { !$0.isEmpty }.joined(separator: "・")
            out.append(Person(id: p.id, name: p.name.isEmpty ? "未命名" : p.name,
                              birthday: bd, roleLine: role))
        }
        return out
    }

    /// 距離下一次生日還有幾天（0＝今天、1＝明天；只比月日、跨年自動進位）
    private func daysUntilNextBirthday(_ bd: Date) -> Int {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var comps = cal.dateComponents([.month, .day], from: bd)
        comps.year = cal.component(.year, from: today)
        guard var next = cal.date(from: comps) else { return .max }
        if next < today {
            comps.year = (comps.year ?? 0) + 1
            next = cal.date(from: comps) ?? next
        }
        return cal.dateComponents([.day], from: today, to: cal.startOfDay(for: next)).day ?? .max
    }

    private var grouped: (today: [Person], tomorrow: [Person], upcoming: [(Person, Int)]) {
        let all = Self.birthdayPeople(in: lifeStore)
        var today: [Person] = [], tomorrow: [Person] = []
        var upcoming: [(Person, Int)] = []
        for p in all {
            switch daysUntilNextBirthday(p.birthday) {
            case 0: today.append(p)
            case 1: tomorrow.append(p)
            case let d where d <= 30: upcoming.append((p, d))
            default: break
            }
        }
        upcoming.sort { $0.1 < $1.1 }
        return (today, tomorrow, Array(upcoming.prefix(10)))
    }

    private static let mdFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW"); f.dateFormat = "M/d"; return f
    }()

    var body: some View {
        let g = grouped
        NavigationStack {
            List {
                if g.today.isEmpty && g.tomorrow.isEmpty && g.upcoming.isEmpty {
                    Section {
                        HStack(spacing: 10) {
                            Image(systemName: "birthday.cake")
                                .foregroundStyle(.secondary)
                            Text("30 天內沒有人生日")
                                .foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                    }
                }
                if !g.today.isEmpty {
                    Section("🎂 今天生日") {
                        ForEach(g.today) { personRow($0, highlight: true) }
                    }
                }
                if !g.tomorrow.isEmpty {
                    Section("🎁 明天生日") {
                        ForEach(g.tomorrow) { personRow($0, highlight: true) }
                    }
                }
                if !g.upcoming.isEmpty {
                    Section("即將到來（30 天內）") {
                        ForEach(g.upcoming, id: \.0.id) { pair in
                            personRow(pair.0, highlight: false, daysLeft: pair.1)
                        }
                    }
                }
            }
            .navigationTitle("生日名單")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("關閉") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func personRow(_ p: Person, highlight: Bool, daysLeft: Int? = nil) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(highlight
                          ? LinearGradient(colors: [.pink, .orange],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                          : LinearGradient(colors: [Color(.systemGray4), Color(.systemGray5)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 32, height: 32)
                Image(systemName: "birthday.cake.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 2) {
                MarqueeText(p.name)
                    .font(.subheadline.weight(.semibold))
                if !p.roleLine.isEmpty {
                    Text(p.roleLine)
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(zodiacSign(for: p.birthday))
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Color.purple.opacity(0.12))
                    .foregroundStyle(.purple)
                    .clipShape(Capsule())
                HStack(spacing: 4) {
                    Text(Self.mdFmt.string(from: p.birthday))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    if let d = daysLeft {
                        Text("\(d) 天後")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - [v25.593 轉組織 v2] 部屬總覽「我接的（N）」

/// 〔交出去〕給「我」的待辦、週報、自己加的一項（judge §3.6「這件我先接」；orgmove/build/v2/brief.md §4-10）。
/// 放在「待分派」卡下面；沒有還沒收掉的就整張不出現、不佔位。左邊圓圈打勾＝收掉（不用訂閱：把開始了的交接做完）；
/// 點標題開那張交接單（onOpenMove）。字照 OrgMovePlan.mineRows（「從王小明・10/28・原訂 11/5」）。
/// 這裡的字只在 App 內頁；通知、小工具、手錶一個字都沒加。要退回這一件：刪這兩個 struct 與總覽 body 那兩行
/// [v25.693] 拿掉 private：部屬總覽收起來之後，我的行事曆最上面也放這一張（MyCalendarView.orgMoveCards）
struct OrgMoveMineCard: View {
    /// 點一列的標題：打開那一張交接單（moveId）
    let onOpenMove: (UUID) -> Void

    @EnvironmentObject var lifeStore: LifeStore

    var body: some View {
        content(currentRows())
    }

    /// 沒有〔交出去〕給「我」、還沒收掉的就不建 OrgMoveWorld（部屬總覽每次重畫都會叫到）
    private func currentRows() -> [OrgMoveMineRow] {
        let book = lifeStore.orgMoves
        guard Self.hasOpen(book) else { return [] }
        return OrgMovePlan.mineRows(book: book, world: OrgMoveWorld(store: lifeStore))
    }

    /// 先粗篩一次（mineRows 的條件再嚴一點：那一列要做了）
    private static func hasOpen(_ book: OrgMoveBook) -> Bool {
        let me: UUID = OrgMovePlan.meId
        let handOut: String = OrgMoveAction.handOut.rawValue
        return book.live.contains { m in
            m.wasApplied && !m.isUndone && m.allLines.contains { l in
                l.action == handOut && l.toId == me && l.checkedAt == nil
            }
        }
    }

    @ViewBuilder
    private func content(_ rows: [OrgMoveMineRow]) -> some View {
        if rows.isEmpty {
            EmptyView()
        } else {
            card(rows)
        }
    }

    private func card(_ rows: [OrgMoveMineRow]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(rows.count)
            ForEach(rows) { r in
                Divider()
                    .padding(.leading, 14)
                rowView(r)
            }
            Divider()
                .padding(.leading, 14)
            footnote
        }
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color(.separator).opacity(0.12), lineWidth: 0.75)
        )
        .shadow(color: Color.teal.opacity(0.12), radius: 10, x: 0, y: 4)
        .shadow(color: Color.black.opacity(0.05), radius: 3, x: 0, y: 1)
    }

    private func header(_ n: Int) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "tray.and.arrow.down.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.teal)
                .frame(width: 28, height: 28)
                .background(Color.teal.opacity(0.14), in: Circle())
            Text("我接的（\(n)）")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func rowView(_ r: OrgMoveMineRow) -> some View {
        let open = onOpenMove
        let moveId = r.moveId
        return OrgMoveMineRowView(row: r, onOpen: { open(moveId) }, onCheck: { check(r) })
    }

    private var footnote: some View {
        Text("交出去給我的事：不在任何人的清單、不算分；做完了打勾收掉")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
    }

    /// 打勾收掉（不用訂閱；沒有 sheet、確認框，直接寫）。交接單那一列變「✓ 11/3 收掉了（我接的）」，〔還沒收掉〕在交接單長按
    private func check(_ r: OrgMoveMineRow) {
        let store = lifeStore
        withAnimation(.easeInOut(duration: 0.2)) {
            store.setOrgMoveMineChecked(r.moveId, lineId: r.lineId, checked: true)
        }
    }
}

/// 「我接的」一列：左邊圓圈（收掉）｜標題＋灰字「從王小明・10/28・原訂 11/5」（點了開交接單）。點的範圍跟圓圈分開（不巢狀）
private struct OrgMoveMineRowView: View {
    let row: OrgMoveMineRow
    let onOpen: () -> Void
    let onCheck: () -> Void

    private var titleText: String {
        let t = row.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "（沒有標題）" : t
    }

    private var checkLabel: String {
        "收掉「" + titleText + "」"
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            checkButton
            openButton
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var checkButton: some View {
        Button(action: onCheck) {
            Image(systemName: "circle")
                .font(.system(size: 22))
                .foregroundStyle(Color.secondary)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(checkLabel)
    }

    private var openButton: some View {
        Button(action: onOpen) {
            label
        }
        .buttonStyle(.plain)
        .accessibilityHint("打開交接單")
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(titleText)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
            Text(row.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
