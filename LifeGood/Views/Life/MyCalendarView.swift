import SwiftUI
import EventKit
import MapKit
import UIKit

// MARK: - 美化紀錄（MyCalendarView）2026-06
// ① sectionHeader：漸層膠囊色條 + 計數膠囊，與 OverviewView / IncomeView 設計語言保持均值。
// ② eventRow：36pt 圓圈改用 LinearGradient（0.22→0.09 opacity, topLeading→bottomTrailing）填色
//    + shadow(color: .opacity(0.18), radius: 5, x: 0, y: 2)，與其他頁面卡片立體感一致。
// ③ weekDayCard：選中日加 shadow、寬度 54pt；今日小綠點標記；事件圓點 5pt + shadow。
// ④ 空狀態：emptyPlaceholder 卡片（雙環脈衝 + CTA），與 IncomeView / VariableExpenseView 一致。
// ⑤ appleCalendarBanner：overlay 邊框 + icon 背景圓 + 陰影。
// ⑥ 進場動畫：.opacity + .offset 彈跳進場（錯落延遲）。
// ⑦ upcomingMilestonesSection：新增 milestoneAccent() 輔助函式，各類別採獨立色彩，
//    圖示圓改 LinearGradient + shadow；類別標籤改圓角膠囊 badge，與 LifeOverviewView 一致。
// [2026-06 v2] 本次美化方向：
// ⑧ calendarHeroCard：新增藍色漸層英雄摘要卡（今日大字日期 + 月份/星期副標 +
//    今日事件計數白色膠囊 + 未來里程碑 KPI 膠囊 + 三欄 KPI 橫列：今日/本週七天/未來30天）
//    三顆散景裝飾圓 + 頂部玻璃光澤（white.opacity(0.18)），
//    對齊 FinanceOverviewView.totalAssetsCard / IncomeView.summaryHeader 英雄卡片規格；
//    heroCardAppeared spring 進場動畫（透明度 + Y 位移 20pt），位於 MacaronDatePicker 上方。
// ⑨ 三個 section 卡片（當日事件 / 本週快覽 / 未來里程碑）加入 overlay RoundedRectangle
//    stroke（separator.opacity(0.12), 0.75pt），提升深色模式邊界感，
//    對齊 OverviewView / IncomeView 全 App 卡片精緻規格。
// ⑩ eventRow 事件類型膠囊：補入 Capsule().stroke(ev.type.color.opacity(0.22), 0.6pt)，
//    對齊 OverviewView.categoryRow / LifeOverviewView.categoryBreakdownSection 膠囊邊框規格。
// ⑪ upcomingMilestonesSection 里程碑日期：從純 .caption2 tertiary 文字升級為
//    calendar 圖示 + tertiarySystemFill Capsule 徽章，
//    對齊 OverviewView.recentRow / CareerView v2 日期膠囊設計語言。
// [2026-08 v3] 補齊大字防截斷缺口：
// ⑫ calendarHeroCard 頂部 44pt 今日日期大字（Text("\(day)")）原本沒有 lineLimit／
//    minimumScaleFactor 防截斷保護，是同系列英雄卡 OverviewView／IncomeView／
//    FinanceOverviewView／FinanceChartView／ChartView／BusinessCardView／AddStockView
//    等皆已修過、本檔案仍缺的同型缺口——雖然日期數字固定 1～31（最多 2 位數），實務上不會被
//    裁切，但比照全 App 英雄卡大字一律加防護的規格補齊，維持視覺一致性。補上 .lineLimit(1) +
//    .minimumScaleFactor(0.6)，對齊卡片內「未來 30 天」KPI 膠囊已有的同型防護。純視覺層
//    調整，day／month／weekdayStr 等日期計算與行事曆資料邏輯完全未變動。
//    （下次美化本檔案時：英雄卡大字防截斷已補齊，可轉往其他仍留有待辦的畫面）
//
// [v25.558] 健康 v7b（build/v7b/brief.md §6 G2）：我的行事曆顯示運動，跟生日、紀念日、里程碑同一套
//   CalendarEvent／eventsOn／eventRow，不另寫一套列：
// • eventsOn 多收那一天的運動（WorkoutFacts.sessions(on:in:calendar:)，開始時間在那一天；App 記的、手錶帶進來的、
//   手動補記的都算）：「[figure.run] 晨跑 5.2 公里　〔運動〕　🕐 06:05 · 跑步・32:10」。字只用
//   WorkoutFacts.calendarTitle／calendarDetail（一套數字），排序照既有（有時間的照時間）。
// • CalendarEvent 多 workoutId（哪一趟）、iconName（那一種運動的圖示，騎車是單車）；EventType 多 .workout（運動橘 EB6834、「運動」），
//   「接下來 7 天」的彩點靠 type.color 自己多一顆橘點。
// • 點了（tapEvent）：運動 → openTarget = .workout(id) → 同一個 .sheet(item: $openTarget) { … .appStores() }
//   開 WorkoutDetailView(sessionId:)（看不擋訂閱，編輯、刪除成果頁自己擋）；其他照舊開預覽卡片。
// • 搜尋（searchHits）這版不加運動；CalendarDayItems（「今天」小工具的全天的事）也不收（運動有開始時間）。
//
// [v25.565] 財富 v4（wealth/build/v4/brief.md §6 G3；judge §6.6、§7.1）：我的行事曆顯示財富的日子，跟運動一樣走同一套
//   CalendarEvent／eventsOn／eventRow，不另寫一套列：
// • eventsOn 多收那一天的財富日子（WealthDates.items(on:facts:)，Models/WealthReminders.swift；數字只讀
//   lifeStore.wealthFacts 那一份）：繳款截止日（每張卡接下來 2 期；自己繳的橘、自動扣的灰）、交割日、卡片到期（那個月 1 號）。
//   「[creditcard.fill] CUBE 卡費　〔財富〕　☀ 全日 · 自己繳・NT$18,600」。結帳日不放。
//   記帳用 AppStores.expense（不加 @EnvironmentObject expenseStore：#Preview 沒注入會當掉）。
// • 財富帳戶的里程碑（銀行、信用卡、證券、保險的開戶日／核卡日；WealthDates.isWealthAccount）照舊列（第 9 題：帳戶都留著），
//   但類型改 .wealth、分類寫「財富」（不寫「成就」、不當里程碑）、不帶時間；灰字寫子分類＋哪一天（「信用卡・核卡日」，
//   wealthAccountDetail，不再跟膠囊重複寫「財富」）、圖示照子分類（FinanceSubCategory.icon）。
// • CalendarEvent 多 wealthAccountId（點了開哪一張卡／哪一個帳戶）、tint（自動扣的卡費灰；nil 用 type.color）；
//   EventType 多 .wealth（橘 F07A29、「財富」、banknote.fill）。eventRow 與「接下來 7 天」的彩點一律用 ev.tint ?? ev.type.color。
// • 點了（tapEvent）：財富 → openTarget = .wealth(id) → 同一個 .sheet(item: $openTarget) { … .appStores() }
//   開 WealthCardPage(accountId:)（看不擋訂閱，卡片頁自己擋編輯）。
// • **不送 Apple 行事曆**（AppleCalendarBridge 只寫個人行事曆事件與部屬生日提醒）；搜尋（searchHits）這版不加財富。
// • 規則同 CalendarDayItems（「今天」小工具的全天的事），改一邊改另一邊；小工具主畫面不寫金額、鎖定畫面只寫類別字。
//
// [v25.579] 定期轉帳 v2（transfer/judge.md §4.9；build/v2/brief.md §1-7、§6 G3）：我的行事曆顯示定期轉帳，照財富的日子同一套
//   CalendarEvent／eventsOn／eventRow，不另寫一套列：
// • 只放還在跑的規則：自己轉的每條接下來 2 期（財富橘）、銀行自動轉**每月**的接下來 2 期（灰，wealthAutoPayGray）、每週自動轉的不放（太多）。
//   「[arrow.left.arrow.right] 薪轉 → 台灣銀行　〔財富〕　☀ 全日 · 自己轉・NT$5,000」；財富頁右上眼睛遮住時（WealthMask）金額寫「NT$ ••••」。
//   字、數字全在 WealthDates.transferItems(facts:masked:)（Models/WealthTransferNotices.swift），這裡只挑日子、上色。
// • 一次算好、一天一天挑：body 預先計算那段先算 transferAll（一次 render 只展開一次轉帳），eventsOn(_:transfers:) 只挑那一天的；
//   搜尋模式下不算（同 allEventsMap）。
// • 點了照 .wealth(id) 開轉出帳戶的卡片頁（既有 openTarget）。**不送 Apple 行事曆**、搜尋不加。
// • **CalendarDayItems（今天小工具 → 手錶今天頁）不放轉帳**：transferItems 不在 WealthDates.all／items 裡，這份只有我的行事曆讀；
//   CalendarDayItems 一個字都沒改（「規則同 CalendarDayItems」這一條轉帳例外）。

/// 我的行事曆：彙整當日家庭紀念日、工作會議與任務、本週快覽、未來里程碑、Apple 行事曆事件。
struct MyCalendarView: View {
    @EnvironmentObject var lifeStore: LifeStore
    @EnvironmentObject var financeStore: FinanceStore
    /// [v25.579] 財富頁右上眼睛那一顆（這台裝置、不同步）：遮住時定期轉帳的金額寫「NT$ ••••」
    @AppStorage(WealthMask.storageKey) private var wealthMasked = false
    @StateObject private var appleCal = AppleCalendarBridge.shared
    /// [v25.454] 從靈動島點進來要打開哪一筆的卡片
    @ObservedObject private var deepLink = DeepLinkRouter.shared

    @State private var selectedDate = Date()
    @State private var addPersonalKind: PersonalEventKind?   // 新增我的會議 / 事務
    @State private var subAddKind: SubAddKind?               // 新增部屬任務 / 會議 / 報告
    @State private var previewCalendarItem: CalendarEventCard.Item?
    /// [v25.668] 點開卡片的那一列是哪一天（重複的個人事件寫「這一次」用；跟 previewCalendarItem 一起設）
    @State private var previewOccurrenceDay: Date?
    @State private var searchText = ""
    @State private var debouncedSearchText = ""
    @State private var showSubCompleted = false
    @State private var openTarget: CalendarOpenTarget?
    /// [v25.389] 逾期才打勾時跳出來問「要不要算壓線準時」的請求（見 LateCompletionGate）
    @State private var lateRequest: LateCompletionRequest?
    /// [v25.443] 改會議條目的「開會時間」（改期／另外加開一場）
    @State private var sessionEdit: SessionEditTarget?

    struct SessionEditTarget: Identifiable {
        let id = UUID()
        let subId: UUID
        let meetingId: UUID
        let itemId: UUID
    }
    /// 搜尋結果匯出圖片的分享面板
    @State private var searchSharePayload: CalendarSharePayload?
    /// 匯出前的每頁項目數選擇（PagedImageExporter 模組）
    @State private var askExportPageSize = false
    @State private var pendingExportQuery = ""
    /// [v25.693] 部屬總覽收起來了（使用者 12/17：跟這一頁重複性高）：右上〔部屬〕選單打開的那幾張
    @State private var showTeamOverview = false
    @State private var showBirthdaySheet = false
    @State private var showPerformanceSheet = false
    /// [v25.705] 員工 One on One（右上〔部屬〕選單〔我的績效互評〕下面那一顆）
    @State private var showOneOnOneSheet = false
    /// [v25.693] 交接那四張卡點標題、點交接提醒：打開那一張交接單（原本在部屬總覽）
    @State private var orgMoveSheet: OrgMoveSheetRequest?

    /// 從搜尋結果 / 已完成卡片點擊要開啟的編輯目標
    enum CalendarOpenTarget: Identifiable {
        case report(subId: UUID, report: WeeklyReport)
        case task(subId: UUID, task: SubordinateTask)
        case meeting(subId: UUID, meeting: SubordinateMeeting)
        case leave(subId: UUID, rec: SubordinateRecord)
        case milestone(LifeMilestone)
        case event(PersonalEvent)
        /// 兼任職務工作區；resolutionId 有值時直接打開那則重大決議
        case sideRole(roleId: UUID, resolutionId: UUID?)
        /// [健康 v7b] 運動：打開那一趟的成果頁
        case workout(UUID)
        /// [財富 v4] 財富的日子（卡費截止、交割、卡片到期）與財富帳戶的開戶日：打開那張卡／那個帳戶的卡片頁
        case wealth(UUID)
        var id: String {
            switch self {
            case .report(_, let r):  return "r_\(r.id.uuidString)"
            case .task(_, let t):    return "t_\(t.id.uuidString)"
            case .meeting(_, let m): return "m_\(m.id.uuidString)"
            case .leave(_, let rec): return "l_\(rec.id.uuidString)"
            case .milestone(let ms): return "ms_\(ms.id.uuidString)"
            case .event(let e):      return "e_\(e.id.uuidString)"
            case .sideRole(let rid, let res): return "srw_\(rid.uuidString)_\(res?.uuidString ?? "")"
            case .workout(let wid):  return "wk_\(wid.uuidString)"
            case .wealth(let aid):   return "wl_\(aid.uuidString)"
            }
        }
    }

    // 進場動畫旗標
    @State private var heroCardAppeared = false
    @State private var todayCardAppeared = false
    @State private var weekCardAppeared = false

    private let calendar = Calendar.current

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()
    private static let calendarDateFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "M/d (EEE)"
        f.locale = Locale(identifier: "zh_TW"); return f
    }()

    var body: some View {
        let trimmedQuery = debouncedSearchText.trimmingCharacters(in: .whitespaces)
        // Pre-compute once per render: avoids 16 redundant eventsOn() + 6 upcomingMilestones calls。
        // 搜尋模式下只會渲染 searchResultsView，calendarHeroCard/todayEventsSection/weekPreviewSection
        // 都不會顯示，因此這段非輕量運算（eventsOn 掃描家人+里程碑+行事曆全量）只在非搜尋狀態才需要，
        // 避免使用者在搜尋框每敲一個字元都白白重算一次。
        let resolvedWeekDates = trimmedQuery.isEmpty ? weekDates : []
        let startOfSelectedDay = calendar.startOfDay(for: selectedDate)
        let startOfToday = calendar.startOfDay(for: Date())
        let heroIsToday = startOfSelectedDay == startOfToday
        let heroWeekDates: [Date] = trimmedQuery.isEmpty
            ? (heroIsToday ? resolvedWeekDates
                : (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: startOfToday) })
            : []
        // 非今日時 heroWeekDates 與 resolvedWeekDates 最多重疊 6 天，先算聯集只呼叫一次
        // eventsOn()（家人+里程碑+行事曆全量查詢，非輕量運算），weekEventsMap／heroEventsMap
        // 再各自從聯集結果取子集，避免重疊日期被 eventsOn() 重複掃描兩次。
        let allDates = trimmedQuery.isEmpty ? Array(Set(resolvedWeekDates).union(heroWeekDates)) : []
        // [v25.579] 定期轉帳一次 render 只展開一次（每次展開很重），eventsOn 只挑那一天的；搜尋模式下不算
        let transferAll: [WealthDateItem] = trimmedQuery.isEmpty ? transferItemsNow : []
        let allEventsMap = Dictionary(uniqueKeysWithValues: allDates.map { ($0, eventsOn($0, transfers: transferAll)) })
        let weekEventsMap = Dictionary(uniqueKeysWithValues: resolvedWeekDates.map { ($0, allEventsMap[$0] ?? []) })
        let heroEventsMap = heroIsToday ? weekEventsMap
            : Dictionary(uniqueKeysWithValues: heroWeekDates.map { ($0, allEventsMap[$0] ?? []) })
        let upcomingMS = trimmedQuery.isEmpty ? upcomingMilestones : []
        let heroTodayCount = heroEventsMap[startOfToday]?.count ?? 0
        let heroWeekTotal = heroWeekDates.reduce(0) { $0 + (heroEventsMap[$1]?.count ?? 0) }
        NavigationStack {
            AnyView(ScrollView {
              if !trimmedQuery.isEmpty {
                AnyView(searchResultsView(query: trimmedQuery))
                    .padding(.vertical)
              } else {
                AnyView(VStack(spacing: 16) {
                    AnyView(calendarHeroCard(todayEvCount: heroTodayCount, weekTotal: heroWeekTotal, upcomingCount: upcomingMS.count))
                        .opacity(heroCardAppeared ? 1 : 0)
                        .offset(y: heroCardAppeared ? 0 : 20)
                        .onAppear {
                            withAnimation(.spring(response: 0.52, dampingFraction: 0.80).delay(0.04)) {
                                heroCardAppeared = true
                            }
                        }
                        .onDisappear { heroCardAppeared = false }
                    // [v25.693] 交接那四張卡（今天生效、回來了、待分派、我接的）：原本在部屬總覽最上面。沒有就整張不出現、不佔位
                    orgMoveCards
                    MacaronDatePicker(selectedDate: $selectedDate)
                    appleCalendarBanner
                    AnyView(todayEventsSection(events: weekEventsMap[startOfSelectedDay] ?? []))
                        .opacity(todayCardAppeared ? 1 : 0)
                        .offset(y: todayCardAppeared ? 0 : 18)
                        .onAppear {
                            withAnimation(.spring(response: 0.52, dampingFraction: 0.80).delay(0.08)) {
                                todayCardAppeared = true
                            }
                        }
                        .onDisappear { todayCardAppeared = false }
                    AnyView(weekPreviewSection(weekDates: resolvedWeekDates, weekEventsMap: weekEventsMap))
                        .opacity(weekCardAppeared ? 1 : 0)
                        .offset(y: weekCardAppeared ? 0 : 18)
                        .onAppear {
                            withAnimation(.spring(response: 0.52, dampingFraction: 0.80).delay(0.16)) {
                                weekCardAppeared = true
                            }
                        }
                        .onDisappear { weekCardAppeared = false }
                    // 未來 30 天里程碑：區塊本體早已實作完成（含空狀態與「還有 N 個」溢出列），
                    // 但先前重整版面時漏了呼叫點，導致英雄卡「未來 30 天」計數旁始終看不到內容。
                    if !upcomingMS.isEmpty {
                        AnyView(upcomingMilestonesSection(milestones: upcomingMS))
                    }
                    // 部屬事項（請假 / 會議 / 任務 / 未完成會議 / 未完成任務）
                    // [v25.593 轉組織 v2] 只看在職的（全部都已轉出＝不出這一區）
                    if !lifeStore.activeSubordinates.isEmpty {
                        AnyView(subordinateAgendaSection(date: startOfSelectedDay))
                    }
                })
                .padding(.vertical)
              }
            }
            .background(Color(.systemGroupedBackground))
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .automatic),
                        prompt: "搜尋報告/會議/任務/里程碑/事件（標題或內容）")
            .navigationTitle("我的行事曆")
            .toolbar {
                // [v25.693] 〔部屬〕選單（部屬總覽、生日名單、我的績效互評）放在「＋」左邊
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 14) {
                        teamMenu
                        addMenu
                    }
                }
            })
            // [v25.535] 每個 sheet 都掛 .appStores()：Mac 上從右上角「＋」選「新增部屬任務」，
            // 「選擇部屬」拿不到 LifeStore 直接閃退（見 AppStores.swift）
            .sheet(item: $addPersonalKind) { kind in
                PersonalEventEditor(initialDate: selectedDate, editing: nil, initialKind: kind)
                    .appStores()
            }
            .sheet(item: $subAddKind) { kind in
                // [v25.692] 幫部屬請假：日期先帶行事曆選著的那一天
                AddSubItemSheet(kind: kind, initialDate: selectedDate)
                    .appStores()
            }
            .sheet(item: $previewCalendarItem) { item in
                CalendarEventCard(item: item, occurrenceDay: previewOccurrenceDay)
                    .appStores()
            }
            .sheet(item: $searchSharePayload) { payload in ShareSheet(items: payload.items).appStores() }
            .lateCompletionConfirm($lateRequest)
            .sheet(item: $sessionEdit) { t in
                MeetingSessionTimeSheet(subordinateId: t.subId, meetingId: t.meetingId,
                                        itemId: t.itemId)
                    .appStores()
            }
            .sheet(item: $openTarget) { target in
                openTargetSheet(target)
                    .appStores()
            }
            // [v25.693] 部屬總覽收進這一頁：右上〔部屬〕選單、交接卡片、小工具、交接提醒（拆出去：這一長串修飾器只多一個）
            .modifier(CalendarTeamSheets(showTeamOverview: $showTeamOverview,
                                         showBirthdaySheet: $showBirthdaySheet,
                                         showPerformanceSheet: $showPerformanceSheet,
                                         showOneOnOneSheet: $showOneOnOneSheet,   // [v25.705]
                                         orgMoveSheet: $orgMoveSheet,
                                         openTask: { openPendingTeamTask() },
                                         openBirthdays: { openPendingBirthdays() },
                                         openNotice: { id in openNoticeMove(id) }))
            .task {
                if appleCal.authorizationStatus == .notDetermined {
                    await appleCal.requestAccess()
                } else {
                    appleCal.refreshStatus()
                }
            }
            // [v25.454] 靈動島點進來。兩個時機都要接：
            //   • onAppear：冷啟動時網址比這一頁先到
            //   • onChange：已經停在這一頁時再點一次靈動島
            .onAppear { openPendingTimelineStop() }
            .onChange(of: deepLink.pendingTimelineStopId) { _, _ in openPendingTimelineStop() }
            .task(id: searchText) {
                guard !searchText.isEmpty else { debouncedSearchText = ""; return }
                try? await Task.sleep(nanoseconds: 300_000_000)
                debouncedSearchText = searchText
            }
        }
    }

    /// 點行事曆上的一筆打開的卡片（[v25.535] 從 sheet 閉包搬出來，外面才能統一掛 .appStores()）
    @ViewBuilder
    private func openTargetSheet(_ target: CalendarOpenTarget) -> some View {
        switch target {
        // 部屬報告/任務/會議/請假：先顯示預覽卡片，右上角「編輯」才進入編輯
        case .report(let subId, let report):
            SubordinateItemCard(ref: .report(subId: subId, report: report))
        case .task(let subId, let task):
            SubordinateItemCard(ref: .task(subId: subId, task: task))
        case .meeting(let subId, let meeting):
            SubordinateItemCard(ref: .meeting(subId: subId, meeting: meeting))
        case .leave(let subId, let rec):
            SubordinateItemCard(ref: .leave(subId: subId, rec: rec))
        case .milestone(let ms):
            CalendarEventCard(item: .milestone(ms))
        case .event(let ev):
            CalendarEventCard(item: .personalEvent(ev))
        case .sideRole(let rid, let resId):
            SideRoleWorkspaceView(roleId: rid, initialResolutionId: resId)
        case .workout(let wid):
            // [健康 v7b] 我的行事曆點運動那一列：那一趟的成果頁（看不擋訂閱；編輯、刪除成果頁自己擋）
            WorkoutDetailView(sessionId: wid)
        case .wealth(let aid):
            // [財富 v4] 我的行事曆點財富那一列：那張卡／那個帳戶的卡片頁（看不擋訂閱；編輯在卡片頁裡自己擋）
            WealthCardPage(accountId: aid)
        }
    }

    /// [v25.454] 把靈動島帶進來的場次換成畫面上的卡片。
    ///
    /// 以前這條連結只會把分頁切到這一頁，使用者還得自己在軸上找回剛剛看的那一場。
    /// 現在軸上選中的那一筆會跟著網址進來，直接開它的卡片。
    /// 認不出來（系統行事曆的事件，或那一筆已經被刪了）就只停在這一頁，不要彈空卡片。
    private func openPendingTimelineStop() {
        // [v25.693] 部屬那幾張（部屬總覽、生日名單、我的績效互評、交接單）開著：先收起來、等收好再開這一張
        //（同一頁同時只能開一張；收好要等一下，同 MainTabWidgetRoutes 等 0.6 秒）。
        // 以前部屬總覽是另一頁，點部屬會議提醒、靈動島切到這一頁時本來就會整頁收掉（審查 12/17）
        if deepLink.pendingTimelineStopId != nil && teamSheetOpen {
            showTeamOverview = false
            showBirthdaySheet = false
            showPerformanceSheet = false
            showOneOnOneSheet = false   // [v25.705]
            orgMoveSheet = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { openPendingTimelineStop() }
            return
        }
        guard let stopId = deepLink.takeTimelineStop(),
              let target = DayTimelineLink.resolve(stopId: stopId, store: lifeStore) else { return }
        switch target {
        case .meeting(let subId, let meeting):
            openTarget = .meeting(subId: subId, meeting: meeting)
        case .personalEvent(let event):
            // 靈動島的時間軸是今天的行程：這一次＝今天（卡片會再確認今天真的有這個事件）
            previewOccurrenceDay = Date()
            previewCalendarItem = .personalEvent(event)
        }
    }

    /// 右上角「＋」選單：新增我的會議／事務，或部屬任務／會議／報告
    private var addMenu: some View {
        Menu {
            Section("我的行事曆") {
                Button { DispatchQueue.main.async { addPersonalKind = .meeting } } label: { Label("新增會議", systemImage: "person.3.fill") }
                Button { DispatchQueue.main.async { addPersonalKind = .task } } label: { Label("新增事務", systemImage: "checklist") }
            }
            Section("部屬") {
                Button { DispatchQueue.main.async { subAddKind = .task } } label: { Label("新增部屬任務", systemImage: "checklist") }
                Button { DispatchQueue.main.async { subAddKind = .meeting } } label: { Label("新增部屬會議", systemImage: "person.3.fill") }
                Button { DispatchQueue.main.async { subAddKind = .report } } label: { Label("新增部屬報告", systemImage: "doc.text.fill") }
                // [v25.692] 先選部屬，再開既有的請假面板
                Button { DispatchQueue.main.async { subAddKind = .leave } } label: { Label("幫部屬請假", systemImage: "calendar.badge.clock") }
            }
        } label: {
            Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(.green)
        }
    }

    // MARK: - [v25.693] 部屬總覽收進這一頁

    /// 右上〔部屬〕選單：部屬總覽收起來之後，只有它有的東西從這裡開——部屬總覽（右上 ⤴ 匯出日報圖片、文字）、生日名單、我的績效互評。
    /// 今天或明天有人生日：圖示換成粉紅蛋糕（同部屬總覽看板的蛋糕鈕）
    private var teamMenu: some View {
        let birthdaySoon: Bool = hasBirthdaySoon
        return Menu {
            // [v25.614] 選單收起來那一輪先過，下一輪才開（照 StockLedgerCard.addLater）
            Button { DispatchQueue.main.async { showTeamOverview = true } } label: {
                Label("部屬總覽・匯出日報", systemImage: "person.3.sequence.fill")
            }
            Button { DispatchQueue.main.async { showBirthdaySheet = true } } label: {
                Label(birthdaySoon ? "生日名單（今明兩天有人生日）" : "生日名單", systemImage: "birthday.cake.fill")
            }
            Button { DispatchQueue.main.async { showPerformanceSheet = true } } label: {
                Label("我的績效互評", systemImage: "trophy.fill")
            }
            // [v25.705] 員工 One on One：每年跟目前手下每位談的內容和結果（OneOnOneViews.swift）
            Button { DispatchQueue.main.async { showOneOnOneSheet = true } } label: {
                Label("員工 One on One", systemImage: "bubble.left.and.bubble.right.fill")
            }
        } label: {
            Image(systemName: birthdaySoon ? "birthday.cake.fill" : "person.3.sequence.fill")
                .foregroundStyle(birthdaySoon ? Color.pink : Color.accentColor)
        }
        .accessibilityLabel(birthdaySoon ? "部屬，今明兩天有人生日" : "部屬")
    }

    /// 今天或明天有人生日（部屬＋公司組織人員；同部屬總覽蛋糕鈕亮燈的判斷 SubordinateOverviewView.hasBirthdaySoon）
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

    /// 交接那四張卡（今天生效、回來了、待分派、我接的；照部屬總覽同一個順序）：沒有就整張不出現、不佔位；點標題開那一張交接單
    @ViewBuilder
    private var orgMoveCards: some View {
        OrgMoveDueCard { id in orgMoveSheet = OrgMoveSheetRequest(moveId: id) }
            .padding(.horizontal)
        OrgMoveReturnCard { id in orgMoveSheet = OrgMoveSheetRequest(moveId: id) }
            .padding(.horizontal)
        OrgMovePendingCard { id in orgMoveSheet = OrgMoveSheetRequest(moveId: id) }
            .padding(.horizontal)
        OrgMoveMineCard { id in orgMoveSheet = OrgMoveSheetRequest(moveId: id) }
            .padding(.horizontal)
    }

    /// 小工具「部屬今天」點任務：開那件任務的預覽卡片（同部屬總覽 openPendingTask：任務已經交給別人就開真正持有人身上那件；
    /// 找不到就停在這一頁）。部屬總覽（sheet）開著時不取，讓總覽自己開（這一頁同時只能開一張）
    private func openPendingTeamTask() {
        guard !showTeamOverview else { return }
        // [v25.705] 員工 One on One 開著（可能正在打談話內容）：這次點擊收下就好，不疊第二張（疊不上去）、也不收掉它
        if showOneOnOneSheet { _ = DeepLinkRouter.shared.takeSubordinateTask(); return }
        guard let ref = DeepLinkRouter.shared.takeSubordinateTask(),
              let holderId = lifeStore.taskHolderId(ref.taskId, preferring: ref.subId),
              let sub = lifeStore.subordinates.first(where: { $0.id == holderId }),
              let task = sub.tasks.first(where: { $0.id == ref.taskId }) else { return }
        openTarget = .task(subId: sub.id, task: task)
    }

    /// 小工具點生日：生日名單（同部屬總覽的蛋糕鈕）。部屬總覽開著時讓總覽自己開
    private func openPendingBirthdays() {
        guard !showTeamOverview else { return }
        // [v25.705] 同上：員工 One on One 開著不疊生日名單（疊不上去，showBirthdaySheet 會一直卡在 true）
        if showOneOnOneSheet { _ = DeepLinkRouter.shared.takeBirthdays(); return }
        if DeepLinkRouter.shared.takeBirthdays() { showBirthdaySheet = true }
    }

    /// 點交接提醒（只有一張）：那張還在才開（同部屬總覽 openNoticeMove）。
    /// 部屬總覽（sheet）開著時這一頁不收（CalendarTeamSheets 的 onOrgMoveNotice(when:)）：讓總覽自己開，總覽上填到一半的表單不會被收掉。
    /// 別的 sheet、確認框開著就不開（SwiftUI 一次一張）；已經開著別張交接單：先關、下一輪再開；開著同一張就不動
    private func openNoticeMove(_ id: UUID) {
        guard let m = lifeStore.orgMoves.move(id), m.deletedAt == nil else { return }
        let req = OrgMoveSheetRequest(moveId: m.id)
        guard !otherCalendarSheetOpen else { return }
        if let cur = orgMoveSheet {
            guard cur.moveId != m.id else { return }
            orgMoveSheet = nil
            DispatchQueue.main.async { orgMoveSheet = req }
        } else {
            orgMoveSheet = req
        }
    }

    /// 這一頁除了交接單以外的 sheet、確認框有沒有開著（點交接提醒時用；搜尋結果匯出的「每頁項目數」確認框也算）
    private var otherCalendarSheetOpen: Bool {
        if addPersonalKind != nil || subAddKind != nil || previewCalendarItem != nil { return true }
        if searchSharePayload != nil || sessionEdit != nil || openTarget != nil || lateRequest != nil { return true }
        return showTeamOverview || showBirthdaySheet || showPerformanceSheet || showOneOnOneSheet || askExportPageSize
    }

    /// 部屬那幾張（部屬總覽、生日名單、我的績效互評、交接單）有沒有開著（點部屬會議提醒、靈動島時先收起來）
    private var teamSheetOpen: Bool {
        showTeamOverview || showBirthdaySheet || showPerformanceSheet || showOneOnOneSheet || orgMoveSheet != nil
    }

    /// 顯示 Apple 行事曆狀態 banner：未授權／拒絕時顯示，已授權則隱藏
    @ViewBuilder
    private var appleCalendarBanner: some View {
        if appleCal.authorizationStatus == .notDetermined {
            HStack(spacing: 12) {
                // 圖示背景圓
                ZStack {
                    Circle()
                        .fill(Color.blue.opacity(0.12))
                        .frame(width: 36, height: 36)
                    Image(systemName: "calendar.badge.plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.blue)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("連動 Apple 行事曆")
                        .font(.subheadline.weight(.semibold))
                    Text("授權後可在這裡看到 iOS 行事曆事件")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Button("開啟") {
                    Task { await appleCal.requestAccess() }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Color.blue)
                .clipShape(Capsule())
            }
            .padding(14)
            .background(Color(.systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.blue.opacity(0.12), lineWidth: 0.75)
            )
            .shadow(color: Color.blue.opacity(0.08), radius: 8, x: 0, y: 3)
            .shadow(color: .black.opacity(0.04), radius: 3, x: 0, y: 1)
            .padding(.horizontal)
        } else if appleCal.isDenied {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.orange.opacity(0.12))
                        .frame(width: 36, height: 36)
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.orange)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Apple 行事曆權限被拒")
                        .font(.subheadline.weight(.semibold))
                    Text("請到「設定 → LifeGood」開啟「行事曆」權限")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Button("設定") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Color.orange)
                .clipShape(Capsule())
            }
            .padding(14)
            .background(Color(.systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.orange.opacity(0.15), lineWidth: 0.75)
            )
            .shadow(color: Color.orange.opacity(0.10), radius: 8, x: 0, y: 3)
            .shadow(color: .black.opacity(0.04), radius: 3, x: 0, y: 1)
            .padding(.horizontal)
        }
    }

    // MARK: - 今日事件

    /// 統一的事件項目（含類型、標題、時間、副標）
    private struct CalendarEvent: Identifiable {
        let id: String
        let type: EventType
        let title: String
        let time: Date?
        let detail: String
        var personalEventId: UUID? = nil
        // [2026-07] 美化：取代先前塞進 detail 字串的「🔁」純文字表情符號，
        // 改用獨立布林旗標交由 eventRow 畫成與 clock／sun.max 同規格的 SF Symbol 徽章。
        var isRecurring: Bool = false
        var hasReminder: Bool = false
        /// [健康 v7b] 運動那一列：哪一趟（點了開成果頁）
        var workoutId: UUID? = nil
        /// [健康 v7b] 圖示換成那一種運動（figure.walk…）；nil 用 type.icon
        var iconName: String? = nil
        /// [財富 v4] 財富那一列：點了開哪一張卡／哪一個帳戶（WealthCardPage）
        var wealthAccountId: UUID? = nil
        /// [財富 v4] 這一列自己的顏色（自動扣的卡費灰）；nil 用 type.color
        var tint: Color? = nil
        /// [v25.668] 個人事件那一列：這一列是哪一天的（重複的事件點開卡片、匯出時寫「這一次」）
        var occurrenceDay: Date? = nil

        enum EventType {
            case birthday, anniversary, meeting, task, milestone, appleCalendar
            /// [健康 v7b] 運動（跑步、健走、騎車、登山、重訓）
            case workout
            /// [財富 v4] 財富：卡費截止／扣款、交割、卡片到期、財富帳戶的開戶日
            case wealth
            var icon: String {
                switch self {
                case .birthday:      return "gift.fill"
                case .anniversary:   return "heart.fill"
                case .meeting:       return "person.3.fill"
                case .task:          return "checklist"
                case .milestone:     return "flag.fill"
                case .appleCalendar: return "calendar"
                case .workout:       return "figure.run"
                case .wealth:        return "banknote.fill"
                }
            }
            var color: Color {
                switch self {
                case .birthday:      return Color(red: 0.99, green: 0.74, blue: 0.80)
                case .anniversary:   return Color(red: 0.95, green: 0.55, blue: 0.65)
                case .meeting:       return Color(red: 0.78, green: 0.71, blue: 0.89)
                case .task:          return Color(red: 0.66, green: 0.86, blue: 0.74)
                case .milestone:     return Color(red: 0.99, green: 0.80, blue: 0.65)
                case .appleCalendar: return Color(red: 0.45, green: 0.65, blue: 0.95)
                // 運動橘 EB6834（judge §3.14）
                case .workout:       return Color(red: 0.92, green: 0.41, blue: 0.20)
                // 財富橘 F07A29（自己繳的卡費、交割、卡片到期、開戶日；自動扣的卡費用 tint 灰）
                case .wealth:        return Color(red: 0.94, green: 0.48, blue: 0.16)
                }
            }
            var name: String {
                switch self {
                case .birthday: return "生日"
                case .anniversary: return "紀念日"
                case .meeting: return "會議"
                case .task: return "任務"
                case .milestone: return "里程碑"
                case .appleCalendar: return "系統行事曆"
                case .workout: return "運動"
                case .wealth: return "財富"
                }
            }
        }
    }

    /// [財富 v4] 自動扣的卡費（繳款截止那天會自己扣）畫灰色；自己繳的卡費、交割、卡片到期用財富橘（tint nil）
    private static let wealthAutoPayGray = Color(red: 0.56, green: 0.60, blue: 0.66)

    /// [財富 v4] 財富日子那一列的顏色：只有自動扣的卡費是灰的
    /// [v25.579] 銀行自動轉的定期轉帳也灰（自己轉的照財富橘）
    private static func wealthTint(_ item: WealthDateItem) -> Color? {
        if item.kind == .cardDue && !item.isManual { return wealthAutoPayGray }
        if item.kind == .transfer && !item.isManual { return wealthAutoPayGray }
        return nil
    }

    /// [v25.579] 我的行事曆的定期轉帳（今天起；自己轉的每條 2 期、自動轉每月的 2 期、每週自動轉的不放）。
    /// body 預先計算那段叫一次，再交給 eventsOn 一天一天挑；數字只讀 lifeStore.wealthFacts 那一份（記帳用 AppStores.expense，同財富的日子）
    private var transferItemsNow: [WealthDateItem] {
        let facts = lifeStore.wealthFacts(expense: AppStores.expense, finance: financeStore)
        return WealthDates.transferItems(facts: facts, masked: wealthMasked)
    }

    /// [財富 v4] 「接下來 7 天」的彩點與 eventRow 的顏色：這一列自己的顏色優先
    private func eventColor(_ ev: CalendarEvent) -> Color {
        ev.tint ?? ev.type.color
    }

    /// [財富 v4] 財富帳戶開戶日那一列的灰字：類型膠囊已經寫「財富」，這裡不再重複，
    /// 寫子分類＋那天是什麼日子（跟財富表單日期欄同一組字：銀行、證券「開戶日」，信用卡「核卡日」，保單「生效日」）
    private static func wealthAccountDetail(_ ms: LifeMilestone) -> String {
        guard let sub = ms.financeSubCategory else { return "財富" }
        switch sub {
        case .bank:       return "銀行・開戶日"
        case .creditCard: return "信用卡・核卡日"
        case .securities: return "證券・開戶日"
        case .insurance:  return "保險・生效日"
        }
    }

    /// 將生日 / 紀念日的「年份」對齊到當年（用於跨年比對）
    private func annualOccurrence(of date: Date, year: Int) -> Date {
        var comp = calendar.dateComponents([.month, .day], from: date)
        comp.year = year
        // Calendar.date(from:) 對不存在的日期（如非閏年 2/29）不回傳 nil，
        // 而是自動溢位到下個月（2/29 → 3/1），導致生日顯示在錯誤的月份。
        // 提前把 day 截至該年該月實際天數，確保 2/29 在非閏年對應到 2/28。
        if let month = comp.month, let day = comp.day {
            let refDate = calendar.date(from: DateComponents(year: year, month: month, day: 1)) ?? date
            let maxDay = calendar.range(of: .day, in: .month, for: refDate)?.count ?? day
            if day > maxDay { comp.day = maxDay }
        }
        return calendar.date(from: comp) ?? date
    }

    /// [v25.579] transfers：body 先算好的定期轉帳（WealthDates.transferItems，今天起全部）；這裡只挑這一天的
    private func eventsOn(_ day: Date, transfers: [WealthDateItem] = []) -> [CalendarEvent] {
        var events: [CalendarEvent] = []
        let year = calendar.component(.year, from: day)

        // 家庭生日（每年同一天）
        for member in lifeStore.familyMembers {
            if let bd = member.birthday {
                let occ = annualOccurrence(of: bd, year: year)
                if calendar.isDate(occ, inSameDayAs: day) {
                    let age = year - calendar.component(.year, from: bd)
                    events.append(CalendarEvent(
                        id: "bd-\(member.id.uuidString)",
                        type: .birthday,
                        title: "\(member.chineseName) 生日",
                        time: nil,
                        detail: age > 0 ? "\(age) 歲" : member.role.rawValue
                    ))
                }
            }
            if member.role == .spouse, let md = member.marriageDate {
                let occ = annualOccurrence(of: md, year: year)
                if calendar.isDate(occ, inSameDayAs: day) {
                    let years = year - calendar.component(.year, from: md)
                    events.append(CalendarEvent(
                        id: "anniv-\(member.id.uuidString)",
                        type: .anniversary,
                        title: "結婚紀念日",
                        time: nil,
                        detail: years > 0 ? "\(years) 週年" : "結婚紀念"
                    ))
                }
            }
        }

        // 部屬會議 / 部屬任務不再列入當日事件卡（下方已有獨立的部屬事項卡片）

        // 人生里程碑（精準日期）
        for ms in lifeStore.milestones where calendar.isDate(ms.date, inSameDayAs: day) {
            if WealthDates.isWealthAccount(ms) {
                // [財富 v4] 財富帳戶的開戶日／核卡日：照舊列（第 9 題），分類寫「財富」、點了開卡片頁。
                // 類型膠囊已經寫「財富」，灰字改寫子分類＋哪一天（「信用卡・核卡日」），圖示照子分類
                events.append(CalendarEvent(
                    id: "ms-\(ms.id.uuidString)",
                    type: .wealth,
                    title: ms.title,
                    time: nil,
                    detail: Self.wealthAccountDetail(ms),
                    iconName: ms.financeSubCategory?.icon,
                    wealthAccountId: ms.id
                ))
                continue
            }
            events.append(CalendarEvent(
                id: "ms-\(ms.id.uuidString)",
                type: .milestone,
                title: ms.title,
                time: ms.date,
                detail: ms.category.rawValue
            ))
        }

        // [財富 v4] 財富的日子：繳款截止（每張卡 2 期）、交割、卡片到期（WealthDates，只讀 wealthFacts 那一份）。
        // 記帳用 AppStores.expense（同一份；不加 @EnvironmentObject：#Preview 沒注入會當掉）
        let wFacts = lifeStore.wealthFacts(expense: AppStores.expense, finance: financeStore)
        for item in WealthDates.items(on: day, facts: wFacts) {
            events.append(CalendarEvent(
                id: item.id,
                type: .wealth,
                title: item.title,
                time: nil,
                detail: item.detail,
                iconName: item.icon,
                wealthAccountId: item.accountId,
                tint: Self.wealthTint(item)
            ))
        }

        // [v25.579] 定期轉帳：自己轉的橘、銀行自動轉每月的灰（wealthTint）；點了開轉出帳戶的卡片頁（.wealth）。不送 Apple 行事曆
        let d0 = WealthCal.day(day)
        for item in transfers where item.day == d0 {
            events.append(CalendarEvent(
                id: item.id,
                type: .wealth,
                title: item.title,
                time: nil,
                detail: item.detail,
                iconName: item.icon,
                wealthAccountId: item.accountId,
                tint: Self.wealthTint(item)
            ))
        }

        // 兼任職務的「重要日期」（尾牙的場勘日、彩排日等）。
        // 兼任里程碑的就任日本來就會被上面那段帶進行事曆，但卸任日與這些
        // 自訂日期不會——而它們才是使用者真正要被提醒的。
        for role in lifeStore.sideRoles {
            let roleName = SideRoleFormat.displayName(role)
            for kd in role.sideRoleKeyDates ?? []
            where calendar.isDate(kd.date, inSameDayAs: day) {
                events.append(CalendarEvent(
                    id: "srkd-\(kd.id.uuidString)",
                    type: .milestone,
                    title: kd.title.isEmpty ? roleName : "\(roleName)：\(kd.title)",
                    time: kd.date,
                    detail: "兼任職務"
                ))
            }
            if let end = role.sideRoleEndDate, calendar.isDate(end, inSameDayAs: day) {
                events.append(CalendarEvent(
                    id: "srend-\(role.id.uuidString)",
                    type: .milestone,
                    title: "\(roleName) 卸任",
                    time: end,
                    detail: "兼任職務"
                ))
            }
        }

        // Apple 系統行事曆（讀取自 EventKit）— 排除已從 LifeGood 同步出去的事件，避免重複
        if appleCal.hasAccess {
            let syncedIds = Set(lifeStore.personalEvents.compactMap { $0.ekEventIdentifier })
            for ev in appleCal.events(forDay: day, calendar: calendar) where !syncedIds.contains(ev.eventIdentifier) {
                let calName = ev.calendar?.title ?? "行事曆"
                let location = (ev.location?.trimmingCharacters(in: .whitespaces)) ?? ""
                var detailParts: [String] = [calName]
                if ev.isAllDay { detailParts.append("全日") }
                if !location.isEmpty { detailParts.append(location) }
                events.append(CalendarEvent(
                    id: "ek-\(ev.calendarItemIdentifier)-\(ev.startDate.timeIntervalSince1970)",
                    type: .appleCalendar,
                    title: (ev.title ?? "").isEmpty ? "(無標題)" : (ev.title ?? "(無標題)"),
                    time: ev.isAllDay ? nil : ev.startDate,
                    detail: detailParts.joined(separator: " · ")
                ))
            }
        }

        // 個人行事曆事件（事務 / 會議，含重複展開）
        for pe in lifeStore.personalEvents where pe.occurs(on: day, calendar: calendar) {
            let occTime = pe.occurrenceDate(on: day, calendar: calendar)
            let baseDetail: String = pe.durationMinutes > 0
                ? "\(pe.durationMinutes) 分鐘"
                : "全日"
            // [v25.707] 連著部屬任務、會議：放在備註前面（備註很長也看得到）
            let linked = CalendarLinkFormat.caption(lifeStore.calendarLinkTarget(for: pe.id))
            let withLink = linked.map { "\(baseDetail) · \($0)" } ?? baseDetail
            let withNote = pe.note.isEmpty ? withLink : "\(withLink) · \(pe.note)"
            events.append(CalendarEvent(
                id: "pe-\(pe.id.uuidString)-\(calendar.startOfDay(for: day).timeIntervalSince1970)",
                type: pe.kind == .meeting ? .meeting : .task,
                title: pe.title.isEmpty ? pe.kind.rawValue : pe.title,
                time: pe.durationMinutes > 0 ? occTime : nil,
                detail: withNote,
                personalEventId: pe.id,
                isRecurring: pe.recurrence != .none,
                hasReminder: pe.reminderMinutes >= 0,
                occurrenceDay: calendar.startOfDay(for: day)
            ))
        }

        // [健康 v7b] 運動（跑步、健走、騎車、登山、重訓；App 記的、手錶帶進來的、手動補記的都算）：開始時間在這一天
        for s in WorkoutFacts.sessions(on: day, in: lifeStore.workouts, calendar: calendar) {
            events.append(CalendarEvent(
                id: "wk-\(s.id.uuidString)",
                type: .workout,
                title: WorkoutFacts.calendarTitle(s),
                time: s.date,
                detail: WorkoutFacts.calendarDetail(s),
                workoutId: s.id,
                iconName: s.primarySport.icon
            ))
        }

        return events.sorted { (a, b) in
            switch (a.time, b.time) {
            case let (la?, lb?): return la < lb
            case (nil, _?): return true   // 全日事件排前
            case (_?, nil): return false
            default: return a.title < b.title
            }
        }
    }

    /// 當前選定日期顯示用（今天 → 「當日事件」、其他日 → 「2025/5/15 (Wed) 事件」）
    private var selectedDayHeaderTitle: String {
        if calendar.isDateInToday(selectedDate) { return "當日事件" }
        return "\(Self.calendarDateFormatter.string(from: selectedDate)) 事件"
    }

    /// 將當日事件解析為預覽卡片項目（個人事件/里程碑可編輯；系統行事曆可開啟；生日/紀念日唯讀）
    private func cardItem(for ev: CalendarEvent) -> CalendarEventCard.Item {
        if let pid = ev.personalEventId,
           let pe = lifeStore.personalEvents.first(where: { $0.id == pid }) {
            return .personalEvent(pe)
        }
        let fallbackDate = ev.time ?? calendar.startOfDay(for: selectedDate)
        switch ev.type {
        case .milestone:
            if ev.id.hasPrefix("ms-"),
               let uuid = UUID(uuidString: String(ev.id.dropFirst(3))),
               let ms = lifeStore.milestones.first(where: { $0.id == uuid }) {
                return .milestone(ms)
            }
            return .appleEvent(title: ev.title, time: ev.time, detail: ev.detail, date: fallbackDate)
        case .birthday:
            return .family(title: ev.title, detail: ev.detail, isBirthday: true)
        case .anniversary:
            return .family(title: ev.title, detail: ev.detail, isBirthday: false)
        case .appleCalendar, .meeting, .task, .workout, .wealth:
            // .workout、.wealth 不會走到（運動那一列點了走 tapEvent → 成果頁；財富 → 卡片頁）；放這裡只是讓 switch 窮舉
            return .appleEvent(title: ev.title, time: ev.time, detail: ev.detail, date: fallbackDate)
        }
    }

    /// [健康 v7b] 點當日事件一列：運動開那一趟的成果頁（同一個 sheet(item: $openTarget)），其他照舊開預覽卡片
    /// [財富 v4] 財富那一列（卡費、交割、卡片到期、開戶日）：開那張卡／那個帳戶的卡片頁（同一個 sheet）
    private func tapEvent(_ ev: CalendarEvent) {
        if let aid = ev.wealthAccountId {
            openTarget = .wealth(aid)
        } else if let wid = ev.workoutId {
            openTarget = .workout(wid)
        } else {
            previewOccurrenceDay = ev.occurrenceDay
            previewCalendarItem = cardItem(for: ev)
        }
    }

    private func todayEventsSection(events: [CalendarEvent]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader(selectedDayHeaderTitle,
                          icon: "calendar.badge.clock",
                          color: Color(red: 0.95, green: 0.55, blue: 0.65),
                          count: events.count)

            if events.isEmpty {
                emptyPlaceholder(
                    icon: "calendar",
                    title: "這天沒有特別事件",
                    subtitle: "新增事件或等待紀念日、里程碑到來"
                )
            } else {
                ForEach(Array(events.enumerated()), id: \.element.id) { idx, ev in
                    Button { tapEvent(ev) } label: { eventRow(ev) }
                        .buttonStyle(.plain)
                    if idx < events.count - 1 {
                        Divider().padding(.leading, 60)
                    }
                }
            }
        }
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        .padding(.horizontal)
    }

    private func eventRow(_ ev: CalendarEvent) -> some View {
        // [財富 v4] 這一列自己的顏色優先（自動扣的卡費灰），其他照 type.color
        let color: Color = eventColor(ev)
        return HStack(alignment: .top, spacing: 12) {
            // 圖示圓：36pt LinearGradient + shadow，與 IncomeView / VariableExpenseView 均值
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [color.opacity(0.22), color.opacity(0.09)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 36, height: 36)
                    .shadow(color: color.opacity(0.18), radius: 5, x: 0, y: 2)
                Circle()
                    .stroke(color.opacity(0.28), lineWidth: 0.75)
                    .frame(width: 36, height: 36)
                Image(systemName: ev.iconName ?? ev.type.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 4) {
                // 標題 + 類型膠囊
                HStack(spacing: 6) {
                    // [v25.520] 事件標題過長改跑馬燈（原本被切成「…」）
                    MarqueeText(ev.title)
                        .font(.subheadline.weight(.medium))
                    Text(ev.type.name)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(color.opacity(0.15))
                        .foregroundStyle(color)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(color.opacity(0.22), lineWidth: 0.6))
                }
                // 時間 + 詳情
                HStack(spacing: 6) {
                    if let t = ev.time {
                        HStack(spacing: 3) {
                            Image(systemName: "clock")
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                            Text(fmtTime(t))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    } else {
                        HStack(spacing: 3) {
                            Image(systemName: "sun.max")
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                            Text("全日")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    if !ev.detail.isEmpty {
                        Text("·").font(.caption2).foregroundStyle(.quaternary)
                        Text(ev.detail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    // 重複／提醒次要徽章：與同排「clock／sun.max」尺寸節奏對齊（9pt 圖示 + tertiary），
                    // 取代先前塞進 detail 字串的「🔁」純文字表情符號寫法。
                    if ev.isRecurring {
                        Image(systemName: "repeat")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                    }
                    if ev.hasReminder {
                        Image(systemName: "bell.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    // MARK: - 本週快覽（以選取日為中心向後 7 天）

    private func weekPreviewSection(weekDates: [Date], weekEventsMap: [Date: [CalendarEvent]]) -> some View {
        let totalCount = weekEventsMap.values.reduce(0) { $0 + $1.count }
        return VStack(alignment: .leading, spacing: 0) {
            sectionHeader("接下來 7 天",
                          icon: "calendar",
                          color: Color(red: 0.78, green: 0.71, blue: 0.89),
                          count: totalCount)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(weekDates, id: \.self) { date in
                        AnyView(weekDayCard(date: date, events: weekEventsMap[date] ?? []))
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 14)
            }
        }
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        .padding(.horizontal)
    }

    private var weekDates: [Date] {
        (0..<7).compactMap { offset in
            calendar.date(byAdding: .day, value: offset,
                          to: calendar.startOfDay(for: selectedDate))
        }
    }

    private func weekDayCard(date: Date, events: [CalendarEvent]) -> some View {
        let isSelected = calendar.isDate(date, inSameDayAs: selectedDate)
        let isToday = calendar.isDateInToday(date)
        let weekdayNames = ["日", "一", "二", "三", "四", "五", "六"]
        let weekdayIdx = calendar.component(.weekday, from: date) - 1
        let weekday = weekdayNames.indices.contains(weekdayIdx) ? weekdayNames[weekdayIdx] : ""
        let day = calendar.component(.day, from: date)

        return Button {
            withAnimation(.spring(response: 0.30, dampingFraction: 0.70)) {
                selectedDate = date
            }
        } label: {
            VStack(spacing: 5) {
                Text(weekday)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? .white : .secondary)
                Text("\(day)")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(isSelected ? .white : (isToday ? .green : .primary))

                // 今日標記：選中時不顯示（已有白色背景），未選中時顯示小綠點
                if isToday && !isSelected {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 4, height: 4)
                        .shadow(color: .green.opacity(0.5), radius: 2)
                } else if events.isEmpty {
                    Circle().fill(Color.clear).frame(width: 4, height: 4)
                } else {
                    // 事件彩點（最多 3 個）
                    HStack(spacing: 2) {
                        ForEach(0..<min(events.count, 3), id: \.self) { i in
                            Circle()
                                .fill(isSelected ? .white.opacity(0.90) : eventColor(events[i]))
                                .frame(width: 5, height: 5)
                                .shadow(
                                    color: isSelected ? .clear : eventColor(events[i]).opacity(0.45),
                                    radius: 1.5
                                )
                        }
                    }
                }
            }
            .frame(width: 54, height: 74)
            .background(
                ZStack {
                    if isSelected {
                        // 選中：綠色漸層底 + 輕微散景高光
                        LinearGradient(
                            colors: [Color.green, Color(red: 0.07, green: 0.52, blue: 0.38)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Circle()
                            .fill(.white.opacity(0.14))
                            .frame(width: 38, height: 38)
                            .offset(x: 14, y: -20)
                            .blur(radius: 8)
                    } else {
                        Color(.tertiarySystemFill)
                    }
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isSelected ? Color.white.opacity(0.35) : Color(.separator).opacity(0.12),
                            lineWidth: 0.75)
            )
            .shadow(
                color: isSelected ? Color.green.opacity(0.42) : .clear,
                radius: 8, x: 0, y: 4
            )
            .scaleEffect(isSelected ? 1.04 : 1.0)
            .animation(.spring(response: 0.30, dampingFraction: 0.72), value: isSelected)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 未來 30 天里程碑

    private var upcomingMilestones: [LifeMilestone] {
        let now = calendar.startOfDay(for: Date())
        let end = calendar.date(byAdding: .day, value: 30, to: now) ?? now
        return lifeStore.milestones
            .filter { $0.date >= now && $0.date <= end }
            .sorted { $0.date < $1.date }
    }

    private func upcomingMilestonesSection(milestones: [LifeMilestone]) -> some View {
        // 區塊標題用固定橙色，各里程碑列使用 milestoneAccent() 獨立色彩（與 LifeOverviewView 一致）
        let headerColor = Color(red: 0.99, green: 0.65, blue: 0.30)
        return VStack(alignment: .leading, spacing: 0) {
            sectionHeader("未來 30 天里程碑",
                          icon: "flag.fill",
                          color: headerColor,
                          count: milestones.count)

            if milestones.isEmpty {
                emptyPlaceholder(
                    icon: "flag",
                    title: "尚無排程的里程碑",
                    subtitle: "在人生頁新增里程碑後顯示於此"
                )
            } else {
                ForEach(Array(milestones.prefix(8).enumerated()), id: \.element.id) { idx, ms in
                    // 每列採各自類別色彩，統一色彩語言與 LifeOverviewView milestoneTimelineSection
                    let msColor = milestoneAccent(ms.category)
                    HStack(spacing: 12) {
                        // 圖示圓：36pt LinearGradient + shadow，與 eventRow 及其他頁面卡片均值
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [msColor.opacity(0.22), msColor.opacity(0.09)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 36, height: 36)
                                .shadow(color: msColor.opacity(0.18), radius: 5, x: 0, y: 2)
                            Circle()
                                .stroke(msColor.opacity(0.28), lineWidth: 0.75)
                                .frame(width: 36, height: 36)
                            Image(systemName: ms.category.icon)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(msColor)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            // [v25.520] 里程碑標題過長改跑馬燈（原本被切成「…」）
                            MarqueeText(ms.title)
                                .font(.subheadline.weight(.medium))
                            HStack(spacing: 5) {
                                HStack(spacing: 3) {
                                    Image(systemName: "calendar")
                                        .font(.system(size: 9, weight: .medium))
                                        .foregroundStyle(.secondary)
                                    Text(fmtDate(ms.date))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color(.tertiarySystemFill))
                                .clipShape(Capsule())
                                // 類別標籤：圓角膠囊 badge，與 IncomeView / VariableExpenseView 均值
                                // [財富 v4] 財富帳戶的開戶日寫「財富」（不寫「成就」）
                                Text(milestoneCategoryText(ms))
                                    .font(.system(size: 10, weight: .semibold))
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(msColor.opacity(0.14))
                                    .foregroundStyle(msColor)
                                    .clipShape(Capsule())
                            }
                        }
                        Spacer()
                        // 倒數天數膠囊：跟隨類別色彩
                        Text(daysUntil(ms.date))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(msColor)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(msColor.opacity(0.12))
                            .clipShape(Capsule())
                            .overlay(
                                Capsule()
                                    .stroke(msColor.opacity(0.25), lineWidth: 0.6)
                            )
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)

                    if idx < min(milestones.count, 8) - 1 {
                        Divider().padding(.leading, 62)
                    }
                }
                if milestones.count > 8 {
                    HStack(spacing: 5) {
                        ForEach(0..<3, id: \.self) { _ in
                            Circle()
                                .fill(Color(.tertiaryLabel))
                                .frame(width: 3, height: 3)
                        }
                        Text("還有 \(milestones.count - 8) 個里程碑")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
        }
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        .padding(.horizontal)
    }

    // MARK: - [v2] 英雄摘要卡

    private func calendarHeroCard(todayEvCount: Int, weekTotal: Int, upcomingCount: Int) -> some View {
        let day = calendar.component(.day, from: Date())
        let month = calendar.component(.month, from: Date())
        let weekdayNames = ["日", "一", "二", "三", "四", "五", "六"]
        let weekdayIdx = calendar.component(.weekday, from: Date()) - 1
        let weekdayStr = weekdayNames.indices.contains(weekdayIdx) ? weekdayNames[weekdayIdx] : ""

        return VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("我的行事曆")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                    HStack(alignment: .lastTextBaseline, spacing: 8) {
                        Text("\(day)")
                            .font(.system(size: 44, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(month) 月")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.80))
                            Text("週\(weekdayStr)")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white.opacity(0.60))
                        }
                    }
                    Text("今日 \(todayEvCount) 件事件")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(.white.opacity(0.20))
                        .clipShape(Capsule())
                        .foregroundStyle(.white)
                        .padding(.top, 1)
                }
                Spacer()
                if upcomingCount > 0 {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("未來 30 天")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.62))
                        HStack(spacing: 3) {
                            Image(systemName: "flag.fill")
                                .font(.system(size: 10, weight: .bold))
                            Text("\(upcomingCount) 個里程碑")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .foregroundStyle(Color(red: 0.72, green: 0.95, blue: 0.82))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.white.opacity(0.18))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.30), lineWidth: 0.75))
                    }
                }
            }

            Rectangle()
                .fill(.white.opacity(0.20))
                .frame(height: 0.5)
                .padding(.vertical, 14)

            HStack(spacing: 0) {
                HeroKpiCell(label: "今日", value: "\(todayEvCount) 件", icon: "sun.max.fill")
                HeroKpiDivider()
                HeroKpiCell(label: "本週七天", value: "\(weekTotal) 件", icon: "calendar")
                HeroKpiDivider()
                HeroKpiCell(label: "未來 30 天", value: "\(upcomingCount) 個", icon: "flag.fill")
            }
        }
        .padding(20)
        .heroCardShell(card: .calendar)
        .padding(.horizontal)
    }


    // MARK: - 部屬事項卡片（彙整自部屬總覽）

    private static let subAgendaFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW"); f.dateFormat = "M/d HH:mm"; return f
    }()
    private func subAgendaTime(_ d: Date) -> String { Self.subAgendaFmt.string(from: d) }

    // [v25.593 轉組織 v2] 部屬事項（請假、會議、報告、任務、未完成、已完成）只列在職的（judge §3.6、v2 brief §6-1）；
    // 搜尋照舊全部（找得到已轉出那位的舊紀錄）。要退回這一件：這幾支的 activeSubordinates 改回 subordinates
    private func subLeaves(on date: Date) -> [(sub: Subordinate, rec: SubordinateRecord)] {
        let d = calendar.startOfDay(for: date)
        return lifeStore.activeSubordinates.flatMap { sub in
            sub.records.filter { r in
                guard r.type == .leave else { return false }
                let s = calendar.startOfDay(for: r.date)
                let e = calendar.startOfDay(for: r.endDate ?? r.date)
                return d >= s && d <= e
            }.map { (sub: sub, rec: $0) }
        }
    }
    private func subMeetings(on date: Date) -> [(sub: Subordinate, meeting: SubordinateMeeting)] {
        lifeStore.activeSubordinates.flatMap { sub in
            sub.meetings.filter { calendar.isDate($0.date, inSameDayAs: date) }.map { (sub: sub, meeting: $0) }
        }
    }
    /// 報告呈現狀態（與部屬總覽一致）
    enum SubReportStatus { case overdue, thisWeek, pending, done }

    /// 顯示規則：所在週的未完成報告 + 任何未完成報告（含逾期、未來週）。
    /// 已完成一律不在此列出，改由底部「已完成」收合卡歸納。
    private func subReports(on date: Date) -> [(sub: Subordinate, report: WeeklyReport, status: SubReportStatus)] {
        let wk = calendar.dateInterval(of: .weekOfYear, for: date)
            ?? DateInterval(start: calendar.startOfDay(for: date), duration: 86_400)
        return lifeStore.activeSubordinates.flatMap { sub in
            sub.weeklyReports.compactMap { r -> (sub: Subordinate, report: WeeklyReport, status: SubReportStatus)? in
                if r.isCompleted { return nil }                      // 已完成 → 移至「已完成」收合卡
                let inWeek = wk.contains(r.date)
                if r.date < wk.start { return (sub, r, .overdue) }
                if inWeek            { return (sub, r, .thisWeek) }
                return (sub, r, .pending)
            }
        }
        .sorted { $0.report.date < $1.report.date }
    }
    /// 報告狀態 → 標籤文字與強調色
    private func subReportMeta(_ status: SubReportStatus) -> (label: String?, color: Color) {
        switch status {
        case .overdue:  return ("逾期", .red)
        case .thisWeek: return ("本週", .purple)
        case .pending:  return ("待辦", .orange)
        case .done:     return (nil, .green)
        }
    }

    private static let subReportDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "M/d (E)"
        return f
    }()

    private func subReportDateText(_ date: Date) -> String {
        Self.subReportDateFormatter.string(from: date)
    }

    /// 即將逾期任務：截止日「壓在當日」的未完成任務（使用者需求 v25.290）。
    /// 任務日期落在當日但截止日不在當日的，部屬總覽的「當日任務」已涵蓋——
    /// 行事曆這個區塊只管「今天非處理不可」的緊急項目。
    private func subTasks(on date: Date) -> [(sub: Subordinate, task: SubordinateTask)] {
        lifeStore.activeSubordinates.flatMap { sub in
            sub.tasks.filter { t in
                guard !t.isCompleted, let due = t.dueDate else { return false }
                return calendar.isDate(due, inSameDayAs: date)
            }.map { (sub: sub, task: $0) }
        }
    }
    /// [v25.443] 改用 itemContexts 而不是 allItems：要顯示並能修改「這一項在哪一場、
    /// 那一場什麼時候開」，就必須帶著場次，allItems 把那個資訊攤掉了。
    private var subIncompleteMeetingItems: [(sub: Subordinate, meeting: SubordinateMeeting,
                                             ctx: SubordinateMeeting.ItemContext)] {
        lifeStore.activeSubordinates.flatMap { sub in
            sub.meetings.flatMap { m in
                m.itemContexts.filter { !$0.item.isCompleted }
                    .map { (sub: sub, meeting: m, ctx: $0) }
            }
        }.sorted { $0.meeting.date > $1.meeting.date }
    }
    private var subIncompleteTasks: [(sub: Subordinate, task: SubordinateTask)] {
        lifeStore.activeSubordinates.flatMap { sub in
            sub.tasks.filter { !$0.isCompleted }.map { (sub: sub, task: $0) }
        }.sorted { ($0.task.dueDate ?? $0.task.date) < ($1.task.dueDate ?? $1.task.date) }
    }

    /// 當日事項（請假 / 報告 / 會議 / 任務）與下方「未完成待辦」之間的分隔線，讓兩組有明確空間區隔
    private var agendaGroupDivider: some View {
        HStack(spacing: 10) {
            Rectangle().fill(Color(.separator).opacity(0.5)).frame(height: 0.75)
            Text("未完成待辦")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .fixedSize()
            Rectangle().fill(Color(.separator).opacity(0.5)).frame(height: 0.75)
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
    }

    private func subordinateAgendaSection(date: Date) -> some View {
        let leaves = subLeaves(on: date)
        let reports = subReports(on: date)
        let meetings = subMeetings(on: date)
        let tasks = subTasks(on: date)
        let allIncompleteMeetings = subIncompleteMeetingItems
        let allIncompleteTasks = subIncompleteTasks
        return VStack(spacing: 16) {
            subAgendaCard("部屬請假", "calendar.badge.minus", .teal, count: leaves.count, empty: "當日無人請假") {
                ForEach(Array(leaves.enumerated()), id: \.offset) { _, it in
                    subAgendaRow(name: it.sub.name, lead: it.rec.leaveType?.rawValue ?? "請假",
                                 sub: it.rec.content, accent: .teal, icon: "calendar.badge.minus",
                                 onOpen: { openTarget = .leave(subId: it.sub.id, rec: it.rec) })
                }
            }
            subAgendaCard("部屬報告（本週/待辦）", "doc.text.fill", .purple, count: reports.count, empty: "本週無報告、無待辦報告") {
                ForEach(Array(reports.enumerated()), id: \.element.report.id) { _, it in
                    let meta = subReportMeta(it.status)
                    let dateStr = subReportDateText(it.report.date)
                    let detail = [meta.label.map { "\($0) · \(dateStr)" } ?? dateStr,
                                  it.report.note.isEmpty ? nil : it.report.note]
                        .compactMap { $0 }.joined(separator: " · ")
                    // 分類放在標題前面（【周報】xxx）——放後面不醒目（使用者回饋）
                    subAgendaCheckRow(name: it.sub.name,
                                      text: (it.report.reportType.isEmpty ? "" : "【\(it.report.reportType)】")
                                          + (it.report.topic.isEmpty ? "未命名報告" : it.report.topic),
                                      detail: detail,
                                      done: it.report.isCompleted, accent: meta.color,
                                      completedAt: it.report.completedAt, due: it.report.date,
                                      onOpen: { openTarget = .report(subId: it.sub.id, report: it.report) }) {
                        lateRequest = LateCompletionGate.report(
                            lifeStore, subordinateId: it.sub.id, report: it.report)
                    }
                }
            }
            subAgendaCard("部屬會議", "person.3.fill", .indigo, count: meetings.count, empty: "當日無會議") {
                ForEach(Array(meetings.enumerated()), id: \.offset) { _, it in
                    subAgendaRow(name: it.sub.name, lead: it.meeting.topic.isEmpty ? "未命名會議" : it.meeting.topic,
                                 sub: subAgendaTime(it.meeting.date), accent: .indigo, icon: "person.3.fill",
                                 onOpen: { openTarget = .meeting(subId: it.sub.id, meeting: it.meeting) })
                }
            }
            subAgendaCard("即將逾期任務", "exclamationmark.circle.fill", .cyan,
                          count: tasks.count, empty: "當日沒有壓截止日的任務") {
                ForEach(Array(tasks.enumerated()), id: \.offset) { _, it in
                    subAgendaCheckRow(name: it.sub.name,
                                      text: it.task.topic.isEmpty ? "未命名任務" : it.task.topic,
                                      detail: it.task.dueDate.map { "截止 " + subAgendaTime($0) },
                                      done: it.task.isCompleted, accent: .cyan,
                                      onOpen: { openTarget = .task(subId: it.sub.id, task: it.task) }) {
                        lateRequest = LateCompletionGate.task(
                            lifeStore, subordinateId: it.sub.id, task: it.task)
                    }
                }
            }

            agendaGroupDivider

            // [v25.671] 使用者 12/11：「我的行事曆與兼任的項目能像公司組織這樣用共用功能摺疊嗎」——
            // 未完成會議條目、未完成任務照部屬分組，一位一列，收成「會議條目／任務 N 項 ›」（共用的 ItemRow 摺疊）。
            // 展開後前面的圈照樣能打勾（一樣走 LateCompletionGate），點標題看內容；會議條目另有〔改開會時間〕
            subAgendaCard("未完成會議條目", "person.3.sequence.fill", .indigo,
                          count: allIncompleteMeetings.count, empty: "沒有未完成的會議條目") {
                let groups = groupedBySubordinate(allIncompleteMeetings) { $0.sub }
                ForEach(Array(groups.enumerated()), id: \.element.sub.id) { idx, g in
                    ItemRow(chips: meetingGroupChips(g.items.map { $0.ctx.item }),
                            title: g.sub.name.isEmpty ? "未命名" : g.sub.name,
                            disclosures: g.items.map { meetingItemLine($0.sub, $0.meeting, $0.ctx) },
                            disclosureLabel: "會議條目",
                            disclosureColor: .indigo,
                            leading: { ItemIconDisc(icon: "person.fill", color: .indigo, size: 30, iconSize: 12) })
                    if idx < groups.count - 1 { Divider().padding(.leading, 54) }
                }
            }
            subAgendaCard("未完成任務", "tray.full.fill", .orange,
                          count: allIncompleteTasks.count, empty: "沒有未完成任務") {
                let groups = groupedBySubordinate(allIncompleteTasks) { $0.sub }
                ForEach(Array(groups.enumerated()), id: \.element.sub.id) { idx, g in
                    ItemRow(chips: taskGroupChips(g.items.map { $0.task }),
                            title: g.sub.name.isEmpty ? "未命名" : g.sub.name,
                            disclosures: g.items.map { taskLine($0.sub, $0.task) },
                            disclosureLabel: "任務",
                            disclosureColor: .orange,
                            leading: { ItemIconDisc(icon: "person.fill", color: .orange, size: 30, iconSize: 12) })
                    if idx < groups.count - 1 { Divider().padding(.leading, 54) }
                }
            }
            // 所有已勾選完成的項目（報告/會議項目/任務）收合於最下方
            CompletedCollapsibleCard(entries: subCompletedEntries,
                                     expanded: $showSubCompleted,
                                     title: "已完成")
        }
        .padding(.horizontal)
    }

    // MARK: - [v25.671] 未完成會議條目、未完成任務：照部屬分組收起來

    /// 照部屬分組；部屬的順序＝第一次出現的順序（呼叫端已經排好：任務照截止日、會議條目照開會日）
    private func groupedBySubordinate<T>(_ items: [T], sub: (T) -> Subordinate) -> [(sub: Subordinate, items: [T])] {
        var order: [UUID] = []
        var map: [UUID: (sub: Subordinate, items: [T])] = [:]
        for it in items {
            let s = sub(it)
            if map[s.id] == nil {
                order.append(s.id)
                map[s.id] = (sub: s, items: [])
            }
            map[s.id]?.items.append(it)
        }
        return order.compactMap { map[$0] }
    }

    private static let subDayFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW"); f.dateFormat = "M/d"; return f
    }()
    private static let subHourFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW"); f.dateFormat = "HH:mm"; return f
    }()

    /// 截止日已經過了（以「日」為單位，同打勾時的逾期判斷）
    private func isPastDue(_ due: Date?) -> Bool {
        guard let due else { return false }
        return calendar.startOfDay(for: due) < calendar.startOfDay(for: Date())
    }

    /// 一位部屬那一列的膠囊：幾項、逾期幾項、最早哪天截止
    private func taskGroupChips(_ tasks: [SubordinateTask]) -> [ItemChip] {
        var out = [ItemChip(id: "n", text: "\(tasks.count) 項", color: .orange)]
        let late = tasks.filter { isPastDue($0.dueDate) }.count
        if late > 0 { out.append(ItemChip(id: "late", text: "逾期 \(late)", color: .red)) }
        if let first = tasks.compactMap(\.dueDate).min() {
            out.append(ItemChip(id: "first", text: "最早截止 " + Self.subDayFmt.string(from: first), color: .secondary))
        }
        return out
    }

    private func meetingGroupChips(_ items: [MeetingItem]) -> [ItemChip] {
        var out = [ItemChip(id: "n", text: "\(items.count) 項", color: .indigo)]
        let late = items.filter { isPastDue($0.dueDate) }.count
        if late > 0 { out.append(ItemChip(id: "late", text: "逾期 \(late)", color: .red)) }
        if let first = items.compactMap(\.dueDate).min() {
            out.append(ItemChip(id: "first", text: "最早截止 " + Self.subDayFmt.string(from: first), color: .secondary))
        }
        return out
    }

    /// 收在部屬底下的一筆任務：前面的圈可以打勾；點標題看截止、內容、備註；〔打開這筆任務〕進任務
    private func taskLine(_ sub: Subordinate, _ task: SubordinateTask) -> ItemDisclosure {
        var body: [String] = []
        if let due = task.dueDate {
            body.append("截止 " + subAgendaTime(due) + (isPastDue(due) ? "（已經過了）" : ""))
        }
        let content = task.content.trimmingCharacters(in: .whitespacesAndNewlines)
        if !content.isEmpty { body.append(content) }
        let note = task.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty { body.append("備註：" + note) }
        return ItemDisclosure(id: task.id.uuidString,
                              badge: task.dueDate.map { Self.subDayFmt.string(from: $0) },
                              title: task.topic.isEmpty ? "未命名任務" : task.topic,
                              meta: task.dueDate.map { Self.subHourFmt.string(from: $0) },
                              body: body.isEmpty ? "沒有寫內容" : body.joined(separator: "\n"),
                              actionLabel: "打開這筆任務",
                              action: { openTarget = .task(subId: sub.id, task: task) },
                              isChecked: task.isCompleted,
                              onCheck: {
                                  lateRequest = LateCompletionGate.task(lifeStore, subordinateId: sub.id, task: task)
                              })
    }

    /// 收在部屬底下的一個會議條目：前面的圈可以打勾；點標題看會議、開會時間、截止；
    /// 〔打開這場會議〕進會議、〔改開會時間〕同以前那顆開會時間膠囊（改期、另外加開一場）
    private func meetingItemLine(_ sub: Subordinate, _ meeting: SubordinateMeeting,
                                 _ ctx: SubordinateMeeting.ItemContext) -> ItemDisclosure {
        var session = "開會 " + subAgendaTime(ctx.sessionDate)
        if ctx.isCancelled { session += "（取消了）" } else if ctx.isAdHoc { session += "（臨時加開）" } else if ctx.isRescheduled { session += "（改過時間）" }
        var body = [(meeting.topic.isEmpty ? "會議" : meeting.topic), session]
        if let due = ctx.item.dueDate {
            body.append("截止 " + subAgendaTime(due) + (isPastDue(due) ? "（已經過了）" : ""))
        }
        return ItemDisclosure(id: ctx.item.id.uuidString,
                              badge: ctx.item.dueDate.map { Self.subDayFmt.string(from: $0) },
                              title: ctx.item.content.isEmpty ? "未填內容" : ctx.item.content,
                              meta: "開會 " + Self.subDayFmt.string(from: ctx.sessionDate),
                              body: body.joined(separator: "\n"),
                              actionLabel: "打開這場會議",
                              action: { openTarget = .meeting(subId: sub.id, meeting: meeting) },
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

    /// 全部已完成的部屬項目（不限日期），供底部收合卡使用；點一下開啟該項目
    private var subCompletedEntries: [CompletedEntry] {
        var out: [CompletedEntry] = []
        for sub in lifeStore.activeSubordinates {
            let who = sub.name.isEmpty ? "未命名" : sub.name
            for r in sub.weeklyReports where r.isCompleted {
                out.append(CompletedEntry(id: r.id, kind: .report, title: r.topic,
                                          subtitle: nil, completedAt: r.completedAt, due: r.date, who: who,
                                          onTap: { openTarget = .report(subId: sub.id, report: r) }))
            }
            for m in sub.meetings {
                for item in m.allItems where item.isCompleted {
                    out.append(CompletedEntry(id: item.id, kind: .meeting, title: item.content,
                                              subtitle: m.topic.isEmpty ? "會議" : m.topic,
                                              completedAt: item.completedAt, due: item.dueDate, who: who,
                                              onTap: { openTarget = .meeting(subId: sub.id, meeting: m) }))
                }
            }
            for t in sub.tasks where t.isCompleted {
                out.append(CompletedEntry(id: t.id, kind: .task, title: t.topic,
                                          subtitle: nil, completedAt: t.completedAt, due: t.dueDate, who: who,
                                          onTap: { openTarget = .task(subId: sub.id, task: t) }))
            }
        }
        return out
    }

    // MARK: - 搜尋（標題 + 內容）

    private struct SearchHit: Identifiable {
        let id: String
        let icon: String
        let color: Color
        let typeLabel: String
        let title: String
        let snippet: String?
        let date: Date
        let target: CalendarOpenTarget
    }

    private static let searchHitDateFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW"); f.dateFormat = "yyyy/M/d"; return f
    }()

    /// 跨部屬報告/會議/任務/請假 + 里程碑 + 個人事件，比對標題與內容/備註
    private func searchHits(_ q: String) -> [SearchHit] {
        func hit(_ fields: [String]) -> Bool { fields.contains { $0.localizedCaseInsensitiveContains(q) } }
        var out: [SearchHit] = []
        for sub in lifeStore.subordinates {
            let who = sub.name.isEmpty ? "未命名" : sub.name
            for r in sub.weeklyReports where hit([r.topic, r.note, r.reportType]) {
                out.append(SearchHit(id: "r_\(r.id)", icon: "doc.text.fill", color: .purple,
                    typeLabel: r.reportType.isEmpty ? "報告" : "報告・\(r.reportType)",
                    title: r.topic.isEmpty ? "未命名報告" : r.topic,
                    snippet: r.note.isEmpty ? who : "\(who)・\(r.note)", date: r.date,
                    target: .report(subId: sub.id, report: r)))
            }
            for t in sub.tasks where hit([t.topic, t.content, t.note]) {
                out.append(SearchHit(id: "t_\(t.id)", icon: "checklist", color: .cyan,
                    typeLabel: "任務", title: t.topic.isEmpty ? "未命名任務" : t.topic,
                    snippet: t.content.isEmpty ? who : "\(who)・\(t.content)", date: t.date,
                    target: .task(subId: sub.id, task: t)))
            }
            for m in sub.meetings {
                if hit([m.topic, m.note]) {
                    out.append(SearchHit(id: "m_\(m.id)", icon: "person.3.fill", color: .indigo,
                        typeLabel: "會議", title: m.topic.isEmpty ? "未命名會議" : m.topic,
                        snippet: who, date: m.date,
                        target: .meeting(subId: sub.id, meeting: m)))
                }
                for item in m.allItems where hit([item.content, item.note]) {
                    out.append(SearchHit(id: "mi_\(item.id)", icon: "person.3.sequence.fill", color: .indigo,
                        typeLabel: "會議項目", title: item.content.isEmpty ? "未填內容" : item.content,
                        snippet: "\(who)・\(m.topic.isEmpty ? "會議" : m.topic)", date: m.date,
                        target: .meeting(subId: sub.id, meeting: m)))
                }
            }
            for rec in sub.records where hit([rec.content, rec.note]) {
                out.append(SearchHit(id: "rec_\(rec.id)", icon: "calendar.badge.clock", color: .teal,
                    typeLabel: rec.type.rawValue, title: rec.content.isEmpty ? rec.type.rawValue : rec.content,
                    snippet: who, date: rec.date,
                    target: .leave(subId: sub.id, rec: rec)))
            }
        }
        for ms in lifeStore.milestones where hit([ms.title, ms.note]) {
            out.append(SearchHit(id: "ms_\(ms.id)", icon: "flag.fill", color: .pink,
                typeLabel: "里程碑", title: ms.title.isEmpty ? "未命名里程碑" : ms.title,
                snippet: ms.note.isEmpty ? nil : ms.note, date: ms.date,
                target: .milestone(ms)))
        }
        // 兼任職務：職務名稱／主辦單位／負責範圍，以及底下的會議紀錄與待辦。
        // 里程碑那一輪只吃 title 與 note，這些欄位全都搜不到。
        for role in lifeStore.sideRoles {
            let roleName = SideRoleFormat.displayName(role)
            if hit([role.sideRoleName ?? "", role.sideRoleOrg ?? "", role.sideRoleScope ?? ""]) {
                out.append(SearchHit(id: "sr_\(role.id)", icon: "person.badge.plus", color: .indigo,
                    typeLabel: "兼任職務", title: roleName,
                    snippet: SideRoleFormat.subtitle(role), date: role.date,
                    target: .sideRole(roleId: role.id, resolutionId: nil)))
            }
            for mt in role.sideRoleMeetings ?? []
            where hit([mt.topic, mt.decisions, mt.note, mt.attendees.joined(separator: "、")]) {
                out.append(SearchHit(id: "srmt_\(mt.id)", icon: "text.bubble.fill", color: .indigo,
                    typeLabel: "兼任會議", title: mt.topic.isEmpty ? "未命名會議" : mt.topic,
                    snippet: "\(roleName)　" + (mt.decisions.isEmpty ? mt.note : mt.decisions),
                    date: mt.date, target: .sideRole(roleId: role.id, resolutionId: nil)))
            }
            for tk in role.sideRoleTasks ?? [] where hit([tk.content, tk.note]) {
                out.append(SearchHit(id: "srtk_\(tk.id)", icon: "checklist", color: .indigo,
                    typeLabel: "兼任待辦", title: tk.content.isEmpty ? "未填內容" : tk.content,
                    snippet: roleName, date: tk.dueDate ?? role.date,
                    target: .sideRole(roleId: role.id, resolutionId: nil)))
            }
            for kd in role.sideRoleKeyDates ?? [] where hit([kd.title, kd.note]) {
                out.append(SearchHit(id: "srkd_\(kd.id)", icon: "calendar", color: .indigo,
                    typeLabel: "兼任日期", title: kd.title.isEmpty ? "未命名日期" : kd.title,
                    snippet: roleName, date: kd.date, target: .sideRole(roleId: role.id, resolutionId: nil)))
            }
            // 分類代碼也進索引：搜「CDA」就列出所有 CDA 的決議
            for r in role.sideRoleResolutions ?? []
            where hit([r.title, r.content, r.site,
                       r.categories.joined(separator: " "), r.initiator]) {
                let catPrefix = r.categories.isEmpty ? ""
                    : "[\(r.categories.joined(separator: "/"))] "
                out.append(SearchHit(id: "srres_\(r.id)", icon: "checkmark.seal.fill", color: .indigo,
                    typeLabel: "重大決議", title: catPrefix + (r.title.isEmpty ? "未填標題" : r.title),
                    snippet: "\(roleName)　" + r.content, date: r.date,
                    target: .sideRole(roleId: role.id, resolutionId: r.id)))
            }
        }
        for pe in lifeStore.personalEvents where hit([pe.title, pe.note, pe.location]) {
            out.append(SearchHit(id: "pe_\(pe.id)", icon: "calendar", color: .green,
                typeLabel: pe.kind.rawValue, title: pe.title.isEmpty ? "未命名事件" : pe.title,
                snippet: pe.note.isEmpty ? (pe.location.isEmpty ? nil : pe.location) : pe.note, date: pe.date,
                target: .event(pe)))
        }
        return out.sorted { $0.date > $1.date }
    }

    @ViewBuilder
    private func searchResultsView(query: String) -> some View {
        let hits = searchHits(query)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("搜尋結果").font(.headline)
                Spacer()
                Text("\(hits.count) 筆").font(.caption).foregroundStyle(.secondary)
                if !hits.isEmpty {
                    Button {
                        // 匯出前先選每頁項目數（PagedImageExporter 模組）
                        pendingExportQuery = query
                        askExportPageSize = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.subheadline)
                            .foregroundStyle(.green)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
            .exportPageSizeDialog(isPresented: $askExportPageSize, itemCount: hits.count) { per in
                exportSearchResults(query: pendingExportQuery,
                                    hits: searchHits(pendingExportQuery), perPage: per)
            }

            if hits.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.system(size: 32)).foregroundStyle(.secondary)
                    Text("找不到「\(query)」相關項目").font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 44)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(hits.enumerated()), id: \.element.id) { idx, h in
                        Button { openTarget = h.target } label: { searchHitRow(h) }
                        .buttonStyle(.plain)
                        if idx < hits.count - 1 { Divider().padding(.leading, 58) }
                    }
                }
                .background(Color(.systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
                .padding(.horizontal)

                Text("點一下可開啟該項目編輯")
                    .font(.caption2).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    /// 把目前的搜尋結果分頁產圖分享（PagedImageExporter 模組，v25.283）：
    /// 每一頁都重複抬頭（搜尋詞＋筆數），依使用者選的每頁項目數分頁、
    /// 頁尾帶頁碼與匯出戳記——不再用長圖硬切，第二頁不再沒頭沒尾。
    @MainActor
    private func exportSearchResults(query: String, hits: [SearchHit], perPage: Int) {
        guard !hits.isEmpty else { return }
        let header = AnyView(
            HStack {
                Text("🔍 我的行事曆搜尋「\(query)」")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(hits.count) 筆").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
        )
        let urls = PagedImageExporter.export(
            baseName: "行事曆搜尋_\(String(query.prefix(20)))",
            itemsPerPage: perPage,
            header: header,
            items: hits.map { h in AnyView(searchHitRow(h)) },
            decorate: { AnyView($0.environmentObject(lifeStore)) }
        )
        guard !urls.isEmpty else { return }
        searchSharePayload = CalendarSharePayload(items: urls)
    }

    private func searchHitRow(_ h: SearchHit) -> some View {
        HStack(spacing: 11) {
            ZStack {
                Circle().fill(LinearGradient(colors: [h.color.opacity(0.20), h.color.opacity(0.08)],
                    startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 34, height: 34)
                Image(systemName: h.icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(h.color)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    // [v25.520] 標題過長改跑馬燈（原本被切成「…」）。分頁匯出成圖片時
                    // 只畫一格靜態的：停在開頭、尾端放不下的被切掉，跟原本的「…」差不多
                    MarqueeText(h.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                    Text(h.typeLabel).font(.caption2.weight(.bold))
                        .padding(.horizontal, 6).padding(.vertical, 1.5)
                        .background(h.color.opacity(0.14)).foregroundStyle(h.color).clipShape(Capsule())
                }
                if let s = h.snippet, !s.isEmpty {
                    Text(s).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Text(Self.searchHitDateFormatter.string(from: h.date)).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func subAgendaCard<Content: View>(_ title: String, _ icon: String, _ color: Color,
                                              count: Int, empty: String,
                                              @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader(title, icon: icon, color: color, count: count)
            if count == 0 {
                Text(empty).font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 14).padding(.vertical, 10)
            } else {
                content()
            }
        }
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
    }

    private func subAgendaRow(name: String, lead: String, sub: String, accent: Color, icon: String,
                              onOpen: (() -> Void)? = nil) -> some View {
        Button { onOpen?() } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 12)).foregroundStyle(accent).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    // [v25.520] 會議主題過長改跑馬燈（原本被切成「…」）
                    MarqueeText(lead).font(.subheadline.weight(.medium))
                    if !sub.isEmpty { Text(sub).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 4)
                Text(name).font(.caption2).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(onOpen == nil)
    }

    private func subAgendaCheckRow(name: String, text: String, detail: String?, done: Bool,
                                   accent: Color, completedAt: Date? = nil, due: Date? = nil,
                                   extra: AnyView? = nil,
                                   onOpen: (() -> Void)? = nil,
                                   toggle: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Button(action: toggle) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16)).foregroundStyle(done ? Color.green : accent)
            }
            .buttonStyle(.plain)
            Button { onOpen?() } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        // [v25.520] 報告／任務／會議條目標題過長改一行跑馬燈（原本兩行後被切成「…」）
                        MarqueeText(text).font(.subheadline.weight(.medium))
                            .strikethrough(done, color: .secondary)
                            .foregroundStyle(done ? .secondary : .primary)
                        if let detail { Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                        if done { CompletionStamp(completedAt: completedAt, due: due) }
                    }
                    Spacer(minLength: 4)
                    Text(name).font(.caption2).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(onOpen == nil)
            // extra 擺在整列那顆 Button **外面**：放進去的話點它會先被外層
            // 的 onOpen 吃掉，變成怎麼點都是開會議編輯頁
            if let extra { extra }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .opacity(done ? 0.7 : 1)
    }

    // MARK: - 輔助元件

    // sectionHeader：漸層膠囊色條 + 計數膠囊，與 OverviewView 設計語言一致
    private func sectionHeader(_ title: String, icon: String, color: Color, count: Int) -> some View {
        HStack(spacing: 10) {
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [color, color.opacity(0.50)],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .frame(width: 4, height: 20)
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
            Text(title)
                .font(.subheadline.weight(.bold))
            Spacer()
            if count > 0 {
                Text("\(count) 筆")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(color)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(color.opacity(0.10))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(color.opacity(0.22), lineWidth: 0.75))
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    // emptyPlaceholder：帶圓形圖示的完整空狀態卡片，與 OverviewView emptyPlaceholder 一致
    private func emptyPlaceholder(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(.secondarySystemFill), Color(.systemFill)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 60, height: 60)
                Circle()
                    .stroke(Color(.separator).opacity(0.30), lineWidth: 0.75)
                    .frame(width: 60, height: 60)
                Image(systemName: icon)
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(Color(.secondaryLabel))
            }
            VStack(spacing: 5) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal)
    }

    private func fmtTime(_ d: Date) -> String { Self.timeFormatter.string(from: d) }
    private func fmtDate(_ d: Date) -> String { Self.calendarDateFormatter.string(from: d) }

    private func daysUntil(_ d: Date) -> String {
        let now = calendar.startOfDay(for: Date())
        let then = calendar.startOfDay(for: d)
        let days = calendar.dateComponents([.day], from: now, to: then).day ?? 0
        if days == 0 { return "今天" }
        if days == 1 { return "明天" }
        return "\(days) 天後"
    }

    /// [財富 v4] 未來 30 天里程碑的類別字：財富帳戶（銀行、信用卡、證券、保險）寫「財富」，其他照分類
    private func milestoneCategoryText(_ ms: LifeMilestone) -> String {
        WealthDates.isWealthAccount(ms) ? "財富" : ms.category.rawValue
    }

    // 里程碑類別色彩：與 LifeOverviewView.milestoneColor() 保持完全一致的色彩語言
    private func milestoneAccent(_ cat: MilestoneCategory) -> Color {
        switch cat {
        case .marriage:    return Color(red: 1.00, green: 0.40, blue: 0.60)
        case .family:      return Color(red: 1.00, green: 0.60, blue: 0.20)
        case .realEstate:  return Color(red: 0.42, green: 0.58, blue: 0.80)
        case .career:      return Color(red: 0.25, green: 0.60, blue: 0.95)
        case .education:   return Color(red: 0.45, green: 0.75, blue: 0.40)
        case .achievement: return Color(red: 0.20, green: 0.78, blue: 0.55)
        case .travel:      return Color(red: 0.55, green: 0.35, blue: 0.95)
        case .pet:         return Color(red: 0.90, green: 0.50, blue: 0.20)
        case .health:      return Color(red: 0.95, green: 0.28, blue: 0.32)
        case .other:       return Color.secondary
        }
    }
}

// MARK: - 個人行事曆事件編輯器

// MARK: - 美化紀錄（PersonalEventEditor）2026-07
// 本檔案先前僅美化過 MyCalendarView 主畫面（英雄卡／sectionHeader／eventRow 等），
// 新增/編輯個人事件的 Form 表單一直維持系統預設純文字 Section("...") 標題，
// 與 RecordEditorSheet／MeetingEditorSheet／TaskEditorSheet／WeeklyReportEditorSheet
// 已套用的統一 Section header 規格不一致。本次補齊：
// ① 新增 editorSectionHeader(_:icon:tint:)，比照上述編輯 Sheet 規格
//    （4pt 漸層色條 + 圖示 + .subheadline.bold），取代「基本資訊／時間／重複／提醒／
//    Apple 行事曆／備註」六個 Section 的純文字標題。
// ② tint 預設依目前選取的事件類型動態切換（會議＝indigo／事務＝cyan），
//    對齊本檔案 eventRow／CalendarEventCard 既有的會議＝indigo、事務＝cyan 配色；
//    「基本資訊」標題圖示也隨 kind.icon 同步切換，備註區沿用全 App 一致的中性灰。
// ③ 純視覺層調整，未變動任何新增／編輯／刪除／Apple 行事曆同步／通知排程等既有商業邏輯。
//
// [2026-07 v2] 本次美化方向（承接上方待辦：CalendarEventCard 預覽卡片）：
// ④ titleBlock：從裸 icon 圓 + 標題文字，升級為依事件類型變色的漸層英雄卡
//    （會議＝indigo／事務＝cyan／里程碑＝橘／系統行事曆＝藍／生日＝粉金／紀念日＝玫瑰紅），
//    補齊雙散景圓 + 頂部玻璃光澤，對齊 StockDetailView／SubordinateDetailView 等其他
//    「閃卡」詳情頁英雄卡規格；卡內另加類型 Capsule 徽章（沿用 navTitle 文案）。
// ⑤ 新增 heroGradientColors：與純顯示用的淺色 accent（icon/欄位/按鈕沿用不變）分開，
//    改用手調深色調兩色，避免 family 粉色系等淺色 accent 直接當滿版背景時白字對比不足。
// ⑥ 新增 cardAppeared 進場動畫（spring 淡入 + Y 位移 14pt），對齊全 App detail sheet
//    開啟時的英雄卡進場規格。
// ⑦ 純顯示層調整，未變動事件／里程碑／Apple 行事曆／家人紀念日詳情欄位、編輯、
//    開啟系統行事曆等既有商業邏輯。
// [2026-07 v3] 本次美化方向（承接上方待辦）：
// ⑧ 新增 CalendarEventCard.cardSectionHeader(_:icon:tint:)，比照 PersonalEventEditor.
//    editorSectionHeader 規格（4pt 漸層色條 + 圖示 + .subheadline.bold），補上「詳細資訊」
//    （info.circle，沿用卡片 accent）與「備註」（note.text，中性灰，對齊 editorSectionHeader
//    備註區配色）兩個標頭，取代 infoCard 原本完全無標頭的裸欄位列，以及 noteBlock 原本
//    純 caption 字級「備註」二字標籤。
// ⑨ 純視覺層調整，未變動 fields／noteText 欄位資料來源、編輯、刪除等既有商業邏輯。
// [2026-07 v4] 本次美化方向（承接 v3 末尾待辦：eventRow「重複」「提醒」徽章）：
// ⑩ 主畫面 eventRow 先前把重複狀態塞進 detail 字串裡（"🔁 " 純文字表情符號前綴），
//    是全檔案唯一用 emoji 而非 SF Symbol 表達狀態的地方，與同排 clock／sun.max 兩個
//    9pt SF Symbol + tertiary 灰階圖示的既有節奏不一致。CalendarEvent 新增
//    isRecurring／hasReminder 兩個純顯示用布林欄位（預設 false，不影響既有呼叫端），
//    eventRow 改用 "repeat" 與 "bell.fill" 兩枚 9pt SF Symbol 徽章，套用與 clock／
//    sun.max 完全相同的尺寸／配色規格，達成「次要徽章統一尺寸節奏」。
// ⑪ 個人事件先前只顯示重複狀態、從未顯示是否有設提醒；hasReminder 依 pe.reminderMinutes
//    >= 0 判斷（-1 = 不提醒，沿用既有語意，未新增或變更任何提醒排程邏輯），純粹補齊
//    主畫面可視性，不影響 NotificationManager 既有的排程/取消/重新排程行為。
// ⑫ 純視覺層調整，未變動 eventsOn()／occurs()／reminderMinutes 讀寫、通知排程、
//    Apple 行事曆同步等既有商業邏輯。
// [2026-07 v5] 補齊 v4 留下的待辦（本檔案並無獨立 monthGrid 元件，僅 weekDayCard
// 一個月曆格狀元件，故改為直接檢視 weekDayCard 本身）：
// ⑬ weekDayCard 54×74pt 圓角卡片先前只有 background + shadow，缺少 overlay 細邊框，
//    與同檔案 appleCalendarBanner、三個 section 卡片（當日事件／本週快覽／未來里程碑）
//    既有的 RoundedRectangle stroke 規格不一致，深色模式下卡片邊界較模糊。補上
//    overlay(RoundedRectangle(cornerRadius: 14).stroke(...))：選中時 white.opacity(0.35)
//    （對齊 TravelMapView.statsCard 白色徽章邊框慣例），未選中時 separator.opacity(0.12)
//    （對齊本檔案 section 卡片既有邊框規格），純視覺層調整，不影響選取／事件點呈現邏輯。
// ⑭ 純視覺層調整，未變動 weekDates／selectedDate 綁定、weekEventsMap 等既有商業邏輯。
// [2026-08 v25.100] 本次美化方向（PersonalEventEditor 工具列儲存按鈕補齊載入狀態）：
//  ⑮ PersonalEventEditor.save() 自帶 isSaving 忙碌守衛（disabled(isSaving)）避免快速連點造成
//     重複事件／重複行事曆項目／重複通知，但按鈕本身在存檔期間毫無視覺提示。比照
//     SubordinateDetailView v25.99／OrganizationView v25.96 等全 App 儲存按鈕載入狀態規格，
//     於按鈕左側補上 HStack { if isSaving { ProgressView().scaleEffect(0.7).tint(.green) }；
//     Button(...) }。
//  ⑯ 純視覺層調整，performSave() 內部守衛判斷、Apple 行事曆同步與通知排程等既有商業邏輯
//     完全未變動。全 App 同型待辦清單（v25.96 OrganizationView 紀錄）已剩 LifeFinanceView／
//     ResumeView／ChildDetailView，下次可依序比照補齊。
//   （下次美化本檔案時，可轉往其他仍留有待辦的畫面）

// MARK: - [v25.693] 部屬總覽收進我的行事曆：那幾張 sheet、小工具與交接提醒的接收

/// 拆成一個修飾器：MyCalendarView 那一長串修飾器只多一個（型別檢查少一段）。
/// 小工具「部屬今天」點任務、點生日，交接提醒，以前都到部屬總覽；總覽收起來之後由這一頁接
///（AppNavigation.goToSubordinateOverview 改成切到我的行事曆）。要退回這一件：刪這個 struct 與 MyCalendarView 標 [v25.693] 的地方
private struct CalendarTeamSheets: ViewModifier {
    @Binding var showTeamOverview: Bool
    @Binding var showBirthdaySheet: Bool
    @Binding var showPerformanceSheet: Bool
    @Binding var showOneOnOneSheet: Bool   // [v25.705] 員工 One on One
    @Binding var orgMoveSheet: OrgMoveSheetRequest?
    let openTask: () -> Void
    let openBirthdays: () -> Void
    let openNotice: (UUID) -> Void

    func body(content: Content) -> some View {
        content
            // 部屬總覽（右上 ⤴ 匯出日報圖片、文字都在裡面；左上〔關閉〕）
            .sheet(isPresented: $showTeamOverview) {
                SubordinateOverviewView(showsCloseButton: true)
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
            // [v25.705] 員工 One on One
            .sheet(isPresented: $showOneOnOneSheet) {
                OneOnOneView()
                    .appStores()
            }
            .sheet(item: $orgMoveSheet) { req in
                OrgMoveSheetView(moveId: req.moveId)
                    .appStores()
            }
            .onDeepLinkTeam(openTask: openTask, openBirthdays: openBirthdays)
            // 部屬總覽（sheet）開著時不收交接提醒：讓總覽自己開（它會看自己有沒有別的表單開著，不會被收掉）
            .onOrgMoveNotice(when: { !showTeamOverview }) { id in openNotice(id) }
    }
}

struct PersonalEventEditor: View {
    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss

    let initialDate: Date
    let editing: PersonalEvent?
    /// 新增時的預設類型（會議 / 事務）；編輯既有事件時忽略
    let initialKind: PersonalEventKind

    private static let mdhmFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "M/d HH:mm"; return f
    }()
    private static let hmFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()

    @State private var title: String = ""
    @State private var kind: PersonalEventKind = .meeting
    @State private var date: Date = Date()
    @State private var durationMinutes: Int = 30
    @State private var note: String = ""
    @State private var recurrence: EventRecurrence = .none
    @State private var hasRecurrenceEnd: Bool = false
    @State private var recurrenceEndDate: Date = Date().addingTimeInterval(60 * 60 * 24 * 90)
    @State private var reminder: EventReminder = .none
    /// [v25.455] 這一筆要用通知還是鬧鐘。nil＝跟隨設定頁的全域預設。
    @State private var alertStyle: MeetingAlertStyle?
    @State private var showDeleteConfirm = false
    // 防止連續點擊「新增/儲存」在 performSave() 的多個 await 中間隙並發觸發，
    // 各自用不同 UUID 建立事件而互相偵測不到對方，造成重複事件／重複行事曆項目／重複通知
    // （同型修復見 SubscriptionManager.purchaseInProgress）。
    @State private var isSaving = false
    @State private var permissionDeniedAlert = false
    // Apple 行事曆連動
    @State private var location: String = ""
    @State private var syncToAppleCalendar: Bool = false
    @State private var selectedAppleCalendarId: String?
    // 上一次新增事件用的設定，新事件預填用
    @AppStorage("calendar.lastSyncToAppleCalendar") private var lastSyncToAppleCalendar: Bool = false
    @AppStorage("calendar.lastAppleCalendarId") private var lastAppleCalendarIdRaw: String = ""
    @StateObject private var appleCal = AppleCalendarBridge.shared

    // 地點自動完成（Apple Maps POI + 過去用過的地點）
    @StateObject private var locationCompleter = RestaurantSearchCompleter()
    @StateObject private var locationProvider = LocationProvider.shared
    @FocusState private var locationFieldFocused: Bool
    @State private var locationSuppressNextUpdate: Bool = false
    @State private var locationExpandedSuggestions: Bool = false
    @State private var locationDebounceTask: Task<Void, Never>?
    @State private var locationDebouncedQuery: String = ""
    /// [v25.707] 連結部屬任務、部屬會議（或存檔時幫部屬新增一筆）：表單上的、打開那一刻的（沒動就不寫，別台剛改的不會被蓋回去）、挑選頁
    @State private var linkDraft: CalendarLinkDraft = .none
    @State private var openedLinkDraft: CalendarLinkDraft = .none
    @State private var linkPicker: CalendarLinkPickerMode?
    /// 使用者動過「連結部屬」（挑過、拿掉過）：挑回打開時的同一件也照寫（打開之後別台拿掉了，這裡才不會因為「看起來一樣」就不寫）
    @State private var linkEdited = false
    /// 存檔前發現要幫忙新增的那位已經轉出或不在了：說明，不存
    @State private var linkProblem: String?

    /// [v25.614] 打開那一刻就填好：新增時第一格就是你按的那一種（〔新增事務〕不先閃「會議」），編輯舊的一筆第一眼就有字。
    /// 以前在 onAppear 才填（第一拍是預設的會議、空白，下一拍才換）。Apple 行事曆那幾個要讀設定、行事曆清單，照舊在 onAppear
    init(initialDate: Date, editing: PersonalEvent?, initialKind: PersonalEventKind = .meeting) {
        self.initialDate = initialDate
        self.editing = editing
        self.initialKind = initialKind
        if let e = editing {
            _title = State(initialValue: e.title)
            _kind = State(initialValue: e.kind)
            _date = State(initialValue: e.date)
            _durationMinutes = State(initialValue: e.durationMinutes)
            _note = State(initialValue: e.note)
            _recurrence = State(initialValue: e.recurrence)
            if let endDate = e.recurrenceEndDate {
                _hasRecurrenceEnd = State(initialValue: true)
                _recurrenceEndDate = State(initialValue: endDate)
            }
            _reminder = State(initialValue: EventReminder(rawValue: e.reminderMinutes) ?? EventReminder.none)
            _alertStyle = State(initialValue: e.alertStyle)
            _location = State(initialValue: e.location)
            _syncToAppleCalendar = State(initialValue: e.syncToAppleCalendar)
            _selectedAppleCalendarId = State(initialValue: e.appleCalendarId)
            // [v25.707] 這一筆連著哪一件（init 拿不到環境物件；AppStores.life 就是 .appStores() 放進來的那一份）
            let draft = AppStores.life.calendarLinkDraft(for: e.id)
            _linkDraft = State(initialValue: draft)
            _openedLinkDraft = State(initialValue: draft)
        } else {
            _kind = State(initialValue: initialKind)
            _date = State(initialValue: Self.newEventDate(on: initialDate))
        }
    }

    /// 新事件的開始時間：那一天＋預設排程時間的時、分（以前 onAppear 那幾行照搬）
    private static func newEventDate(on initialDate: Date) -> Date {
        let cal = Calendar.current
        let sched = FiveMinuteDateTimePicker.defaultSchedulingTime()
        let timeComp = cal.dateComponents([.hour, .minute], from: sched)
        var dayComp = cal.dateComponents([.year, .month, .day], from: initialDate)
        dayComp.hour = timeComp.hour
        dayComp.minute = timeComp.minute
        return cal.date(from: dayComp) ?? initialDate
    }

    /// 常用長度選項（分鐘），0 = 全日
    private let durationOptions: [(label: String, minutes: Int)] = [
        ("全日", 0),
        ("15 分鐘", 15),
        ("30 分鐘", 30),
        ("1 小時", 60),
        ("90 分鐘", 90),
        ("2 小時", 120),
        ("半天 (4h)", 240),
        ("一天 (8h)", 480)
    ]

    /// 統一 Section 標題：4pt 漸層色條 + 圖示 + 粗體文字，對齊 RecordEditorSheet／MeetingEditorSheet／
    /// TaskEditorSheet.editorSectionHeader 規格。tint 預設依目前選取的事件類型
    /// （會議＝indigo／事務＝cyan，沿用 CalendarEventCard.color 相同配色）。
    private func editorSectionHeader(_ title: String, icon: String, tint: Color? = nil) -> some View {
        let color = tint ?? (kind == .meeting ? .indigo : .cyan)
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

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("類型", selection: $kind) {
                        ForEach(PersonalEventKind.allCases) { k in
                            Label(k.rawValue, systemImage: k.icon).tag(k)
                        }
                    }
                    TextField("標題", text: $title)
                } header: {
                    editorSectionHeader("基本資訊", icon: kind.icon)
                }

                // [v25.707] 連結部屬任務、部屬會議，或存檔時幫部屬新增一筆（手下沒有部屬、也沒連著東西就不出現）
                if !lifeStore.activeSubordinates.isEmpty || linkDraft != .none {
                    AnyView(linkSection)
                }

                Section {
                    if durationMinutes == 0 {
                        // 全天事件：只選日期
                        DatePicker("開始", selection: $date, displayedComponents: .date)
                    } else {
                        // 有長度：日期 + 時間（分鐘 5 倍數、24 小時制）
                        HStack {
                            Text("開始")
                            Spacer()
                            FiveMinuteDateTimePicker(selection: $date).fixedSize()
                        }
                    }
                    Picker("長度", selection: $durationMinutes) {
                        ForEach(durationOptions, id: \.minutes) { opt in
                            Text(opt.label).tag(opt.minutes)
                        }
                    }
                    if durationMinutes > 0 {
                        HStack {
                            Text("結束").foregroundStyle(.secondary)
                            Spacer()
                            Text(formatEnd(date: date, minutes: durationMinutes))
                                .font(.subheadline)
                                .foregroundStyle(.green)
                        }
                    }
                } header: {
                    editorSectionHeader("時間", icon: "clock")
                }

                Section {
                    Picker("頻率", selection: $recurrence) {
                        ForEach(EventRecurrence.allCases) { r in
                            Text(r.rawValue).tag(r)
                        }
                    }
                    if recurrence != .none {
                        Toggle("設定結束日", isOn: $hasRecurrenceEnd)
                        if hasRecurrenceEnd {
                            DatePicker("結束於", selection: $recurrenceEndDate, in: date..., displayedComponents: .date)
                        }
                    }
                } header: {
                    editorSectionHeader("重複", icon: "repeat")
                }

                Section {
                    Picker("提前提醒", selection: $reminder) {
                        ForEach(EventReminder.allCases) { r in
                            Text(r.displayName).tag(r)
                        }
                    }
                    if reminder != .none {
                        Text(reminderHint)
                            .font(.caption2).foregroundStyle(.secondary)
                        // [v25.455] 不提醒的時候不顯示——沒有要提醒，用哪種方式是空問題
                        MeetingAlertStylePicker(selection: $alertStyle)
                    }
                } header: {
                    editorSectionHeader("提醒", icon: "bell.badge")
                }

                AnyView(appleCalendarSection)

                Section {
                    TextField("選填備註", text: $note, axis: .vertical).lineLimit(3)
                } header: {
                    editorSectionHeader("備註", icon: "note.text", tint: Color(.systemGray2))
                }

                if editing != nil {
                    Section {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("刪除事件", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle(editing == nil ? "新增事件" : "編輯事件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    // [美化 v25.100] 存檔中顯示同色 ProgressView，對齊 SubordinateDetailView v25.99／
                    // OrganizationView v25.96 等 isSaving 忙碌守衛按鈕載入狀態規格。
                    HStack(spacing: 6) {
                        if isSaving {
                            ProgressView().scaleEffect(0.7).tint(.green)
                        }
                        Button(editing == nil ? "新增" : "儲存") { save() }
                            .bold().foregroundStyle(.green)
                            .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
                    }
                }
            }
            .alert("確定刪除？", isPresented: $showDeleteConfirm) {
                Button("刪除", role: .destructive) { delete() }
                Button("取消", role: .cancel) {}
            }
            .alert("通知權限被拒", isPresented: $permissionDeniedAlert) {
                Button("好") {}
            } message: {
                Text("請至 iOS 設定 → LifeGood → 通知 開啟，否則無法收到提醒。")
            }
            // [v25.707] 挑既有的部屬任務／會議、挑要幫誰新增（掛在 Form 根層：掛在 Section 上會把這一頁一起收掉）
            .sheet(item: $linkPicker) { mode in
                CalendarLinkPickerSheet(mode: mode, eventKind: kind, eventDate: date, current: linkDraft) { picked in
                    linkDraft = picked
                    linkEdited = true
                }
                .appStores()
            }
            .onChange(of: linkDraft) { _, _ in linkEdited = true }
            .alert("沒辦法幫這位部屬新增", isPresented: Binding(
                get: { linkProblem != nil },
                set: { if !$0 { linkProblem = nil } }
            )) {
                Button("好") { linkProblem = nil }
            } message: {
                Text(linkProblem ?? "")
            }
            .onAppear {
                // [v25.614] 其他欄位 init 就填好了（編輯舊的一筆、新增的類型和日期）；這裡只剩要讀設定、行事曆清單的 Apple 行事曆
                if editing == nil {
                    // Apple 行事曆：用上次新增時的設定預填
                    syncToAppleCalendar = lastSyncToAppleCalendar
                    if !lastAppleCalendarIdRaw.isEmpty {
                        // 若上次選的行事曆仍存在且可寫入，沿用；否則 fallback 預設
                        let writableIds = appleCal.writableCalendars.map { $0.calendarIdentifier }
                        if writableIds.contains(lastAppleCalendarIdRaw) {
                            selectedAppleCalendarId = lastAppleCalendarIdRaw
                        }
                    }
                }
                // 預設行事曆 ID（若使用者尚未選擇）
                if selectedAppleCalendarId == nil {
                    selectedAppleCalendarId = appleCal.defaultCalendarId
                }
            }
            // 使用者改動時即時記下，方便下次新事件預填
            .onChange(of: syncToAppleCalendar) { _, newValue in
                if editing == nil { lastSyncToAppleCalendar = newValue }
            }
            .onChange(of: selectedAppleCalendarId) { _, newValue in
                if editing == nil, let id = newValue { lastAppleCalendarIdRaw = id }
            }
            // 避免 300ms 防抖期間關閉表單後，Task 仍在背景驅動地點搜尋（對齊 AddExpenseView 的修復）
            .onDisappear { locationDebounceTask?.cancel() }
        }
    }

    /// [v25.707] 「連結部屬」那一段（內容在 CalendarLinkViews.swift）
    private var linkSection: some View {
        Section {
            CalendarLinkRows(draft: $linkDraft) { mode in linkPicker = mode }
        } header: {
            editorSectionHeader("連結部屬", icon: "link", tint: .indigo)
        } footer: {
            Text(CalendarLinkRows.footer(linkDraft, store: lifeStore, allDay: durationMinutes == 0,
                                         repeats: recurrence != .none))
        }
    }

    /// [v25.707] 存了事件之後才寫連結（沒動就不寫）。〔幫部屬新增〕照這一筆建好那一件再連上；建好之後表單改成「連著那一件」，
    /// 這一次存檔中間再被叫一次也不會多建一筆
    @MainActor
    private func applyLink(to event: PersonalEvent) {
        guard linkEdited || linkDraft != openedLinkDraft else { return }
        switch linkDraft {
        case .none:
            lifeStore.clearCalendarLink(eventId: event.id)
        case .existing(let k, let s, let i):
            lifeStore.setCalendarLink(eventId: event.id, kind: k, subordinateId: s, itemId: i)
        case .create(let k, let s):
            let newId = k == .task
                ? lifeStore.addSubordinateTask(fromEvent: event, subordinateId: s)
                : lifeStore.addSubordinateMeeting(fromEvent: event, subordinateId: s)
            guard let id = newId else { return }
            lifeStore.setCalendarLink(eventId: event.id, kind: k, subordinateId: s, itemId: id)
            linkDraft = .existing(kind: k, subordinateId: s, itemId: id)
        }
        openedLinkDraft = linkDraft
        linkEdited = false
    }

    @ViewBuilder
    private var appleCalendarSection: some View {
        Section {
            Toggle(isOn: $syncToAppleCalendar) {
                Label("同步到 Apple 行事曆", systemImage: "calendar.badge.plus")
            }
            .tint(.blue)
            .disabled(appleCal.isDenied)

            if syncToAppleCalendar {
                if appleCal.hasAccess {
                    if !appleCal.writableCalendars.isEmpty {
                        Picker("寫入行事曆", selection: $selectedAppleCalendarId) {
                            ForEach(appleCal.writableCalendars, id: \.calendarIdentifier) { c in
                                HStack {
                                    Circle().fill(Color(cgColor: c.cgColor)).frame(width: 10, height: 10)
                                    Text(c.title)
                                }
                                .tag(c.calendarIdentifier as String?)
                            }
                        }
                    }
                    AnyView(locationAutocompleteField)
                } else if appleCal.authorizationStatus == .notDetermined {
                    Text("儲存時將跳出 Apple 行事曆授權")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        } header: {
            editorSectionHeader("Apple 行事曆", icon: "calendar.badge.plus")
        } footer: {
            if appleCal.isDenied {
                Text("Apple 行事曆權限被拒，無法寫入。請至「設定 → LifeGood」開啟。")
                    .foregroundStyle(.orange)
            } else if syncToAppleCalendar && editing?.ekEventIdentifier != nil {
                Text("關閉開關並儲存，會把 Apple 行事曆中對應的事件一起移除。")
            } else {
                Text("打開後，事件會寫入並同步到 Apple 行事曆。地點 / 提醒 / 重複都會帶過去。")
            }
        }
    }

    // MARK: - 地點自動完成

    @ViewBuilder
    private var locationAutocompleteField: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "mappin.and.ellipse")
                    .foregroundStyle(.blue)
                    .frame(width: 20)
                TextField("地點（選填）", text: $location)
                    .focused($locationFieldFocused)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                if !location.isEmpty {
                    Button {
                        location = ""
                        locationExpandedSuggestions = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            if locationFieldFocused {
                AnyView(locationSuggestionsList)
            }
        }
        .onAppear {
            LocationProvider.shared.requestIfNeeded()
            locationCompleter.setRegion(LocationProvider.shared.searchRegion)
            locationDebouncedQuery = location
            if !location.isEmpty { locationCompleter.queryFragment = location }
        }
        .onChange(of: location) { _, newValue in
            if locationSuppressNextUpdate {
                locationSuppressNextUpdate = false
                // 選取建議項目屬於使用者明確動作，非逐字輸入，立即同步不必等防抖
                locationDebouncedQuery = newValue
                return
            }
            locationExpandedSuggestions = false
            locationDebounceTask?.cancel()
            locationDebounceTask = Task {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                locationCompleter.queryFragment = newValue
                // [效能] allLocationSuggestions 原本直接讀取 location（每個按鍵字元都觸發一次
                // 對 lifeStore.personalEvents 的全量掃描），比照本檔案其餘搜尋欄位（電子發票／
                // 診所地點自動完成）既有的 300ms 防抖規格，本地歷史地點比對也改讀防抖後的值。
                locationDebouncedQuery = newValue
            }
        }
        .onChange(of: locationProvider.lastLocation) { _, _ in
            locationCompleter.setRegion(LocationProvider.shared.searchRegion)
            if !location.isEmpty { locationCompleter.queryFragment = location }
        }
    }

    @ViewBuilder
    private var locationSuggestionsList: some View {
        let all = allLocationSuggestions
        if !all.isEmpty {
            let limit = 20
            let visible = locationExpandedSuggestions ? all : Array(all.prefix(limit))
            let hiddenCount = max(0, all.count - limit)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(visible) { item in
                        Button { applyLocationSuggestion(item) } label: {
                            locationSuggestionRow(item)
                        }
                        .buttonStyle(.plain)
                        Divider().padding(.leading, 44)
                    }
                    if !locationExpandedSuggestions && hiddenCount > 0 {
                        Button {
                            locationExpandedSuggestions = true
                        } label: {
                            HStack {
                                Image(systemName: "chevron.down.circle.fill").foregroundStyle(.blue)
                                Text("顯示更多 (\(hiddenCount))")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.blue)
                                Spacer()
                            }
                            .padding(.vertical, 10)
                            .padding(.horizontal, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else if locationExpandedSuggestions && all.count > limit {
                        Button {
                            locationExpandedSuggestions = false
                        } label: {
                            HStack {
                                Image(systemName: "chevron.up.circle.fill").foregroundStyle(.secondary)
                                Text("收合")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                            .padding(.vertical, 10)
                            .padding(.horizontal, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 240)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.ultraThinMaterial)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.secondary.opacity(0.15), lineWidth: 0.5)
            )
        }
    }

    private func locationSuggestionRow(_ item: CalendarLocationSuggestion) -> CalendarLocationSuggestionRow {
        CalendarLocationSuggestionRow(item: item,
                                      distance: item.completion.map { locationCompleter.distance(for: $0) })
    }

    /// 合併過去 PersonalEvent 用過的地點 + Apple Maps 結果
    private var allLocationSuggestions: [CalendarLocationSuggestion] {
        let q = locationDebouncedQuery.trimmingCharacters(in: .whitespaces).lowercased()
        var seen: Set<String> = []
        var output: [CalendarLocationSuggestion] = []

        for ev in lifeStore.personalEvents
            where !ev.location.trimmingCharacters(in: .whitespaces).isEmpty {
            if !q.isEmpty && !ev.location.lowercased().contains(q) { continue }
            let key = "past|\(ev.location.lowercased())"
            if seen.contains(key) { continue }
            seen.insert(key)
            output.append(CalendarLocationSuggestion(
                id: key, source: .past, title: ev.location,
                subtitle: "", completion: nil
            ))
        }

        for c in locationCompleter.results {
            let key = "apple|\(c.title.lowercased())|\(c.subtitle.lowercased())"
            if seen.contains(key) { continue }
            seen.insert(key)
            output.append(CalendarLocationSuggestion(
                id: key, source: .apple, title: c.title,
                subtitle: c.subtitle, completion: c
            ))
        }

        return output
    }

    private func applyLocationSuggestion(_ item: CalendarLocationSuggestion) {
        locationSuppressNextUpdate = true
        switch item.source {
        case .past:
            location = item.title
        case .apple:
            // 地點欄位帶「名稱 - 地址」較完整；若無 subtitle 則只帶名稱
            if item.subtitle.isEmpty {
                location = item.title
            } else {
                location = "\(item.title) - \(item.subtitle)"
            }
        }
        locationExpandedSuggestions = false
        locationFieldFocused = false
    }

    /// 提醒提示文字
    private var reminderHint: String {
        guard reminder != .none else { return "" }
        let cal = Calendar.current
        let fire = cal.date(byAdding: .minute, value: -reminder.rawValue, to: date) ?? date
        let timeStr = Self.mdhmFormatter.string(from: fire)
        if recurrence == .none {
            return "首次提醒：\(timeStr)"
        } else {
            return "首次提醒：\(timeStr)，之後依「\(recurrence.rawValue)」重複"
        }
    }

    private func save() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespaces)
        guard !trimmedTitle.isEmpty, !isSaving else { return }
        // [v25.707] 要幫忙新增的那位：挑的時候在職，存的時候可能已經轉出、被刪了——先說，不存（事件也先不存，免得存了一半）
        if case .create(_, let s) = linkDraft, !lifeStore.canCreateCalendarLinkedItem(for: s) {
            linkProblem = "這位部屬已經轉出或不在名單上了。請在「連結部屬」換人，或按〔不新增了〕再存。"
            return
        }
        isSaving = true
        Task { await performSave(trimmedTitle: trimmedTitle) }
    }

    @MainActor
    private func performSave(trimmedTitle: String) async {
        defer { isSaving = false }
        // 先按目前 form 內容組事件
        var event = PersonalEvent(
            id: editing?.id ?? UUID(),
            title: trimmedTitle,
            kind: kind,
            date: date,
            durationMinutes: durationMinutes,
            note: note.trimmingCharacters(in: .whitespaces),
            recurrence: recurrence,
            recurrenceEndDate: (recurrence != .none && hasRecurrenceEnd) ? recurrenceEndDate : nil,
            reminderMinutes: reminder.rawValue,
            location: location.trimmingCharacters(in: .whitespaces),
            syncToAppleCalendar: syncToAppleCalendar,
            appleCalendarId: selectedAppleCalendarId,
            ekEventIdentifier: editing?.ekEventIdentifier,
            alertStyleRaw: alertStyle?.rawValue
        )

        // Apple 行事曆同步
        if syncToAppleCalendar {
            // 還沒拿權限就先請求
            if appleCal.authorizationStatus == .notDetermined {
                await appleCal.requestAccess()
            }
            if appleCal.hasAccess {
                if let newId = appleCal.writeOrUpdate(from: event, calendarId: selectedAppleCalendarId ?? appleCal.defaultCalendarId) {
                    event.ekEventIdentifier = newId
                }
            }
        } else if let oldId = editing?.ekEventIdentifier {
            // 從同步切回不同步 → 刪掉 EKEvent
            appleCal.delete(eventIdentifier: oldId)
            event.ekEventIdentifier = nil
        }

        if let idx = lifeStore.personalEvents.firstIndex(where: { $0.id == event.id }) {
            lifeStore.personalEvents[idx] = event
        } else {
            lifeStore.personalEvents.append(event)
        }
        // [v25.707] 連結部屬任務、會議（新增的部屬會議不另外提醒；下面整批重排時一起算進去）
        applyLink(to: event)

        // 排程提醒（會自動覆蓋舊的）
        if reminder != .none {
            // [v25.455] 選了鬧鐘就要鬧鐘權限，選了通知才要通知權限——
            // 問錯一個的話，使用者會在不需要的對話框上按同意，真正要的那個卻沒問到。
            let granted: Bool
            if MeetingAlertPreference.effective(event.alertStyle) == .alarm {
                granted = await MeetingAlarmScheduler.shared.requestAuthorization()
            } else {
                granted = await NotificationManager.shared.requestAuthorization()
            }
            if !granted {
                permissionDeniedAlert = true
            }
        }
        // [v25.455] 整批重排：這一筆可能從通知改成鬧鐘（或反過來），
        // 只排新的那一種會把舊的那一種留在系統裡，到時候響兩次。
        await ReminderCenter.rebuildAll(events: lifeStore.personalEvents,
                                        subordinates: lifeStore.subordinates,
                                        tripPlans: lifeStore.tripPlans)
        dismiss()
    }

    private func delete() {
        guard let e = editing else { return }
        NotificationManager.shared.cancel(eventId: e.id)
        if let ekId = e.ekEventIdentifier {
            appleCal.delete(eventIdentifier: ekId)
        }
        lifeStore.personalEvents.removeAll { $0.id == e.id }
        // [v25.707] 事件刪了，連結改成墓碑（部屬那一件留著）
        lifeStore.clearCalendarLink(eventId: e.id)
        // [v25.455] 鬧鐘沒有「按來源 id 取消」這種介面（排的時候 id 是現場產生的），
        // 整批重排才會把這一筆的鬧鐘清掉。
        let remaining = lifeStore.personalEvents
        let subs = lifeStore.subordinates
        let trips = lifeStore.tripPlans
        Task { await ReminderCenter.rebuildAll(events: remaining, subordinates: subs,
                                               tripPlans: trips) }
        dismiss()
    }

    private func formatEnd(date: Date, minutes: Int) -> String {
        let end = Calendar.current.date(byAdding: .minute, value: minutes, to: date) ?? date
        let f = Calendar.current.isDate(end, inSameDayAs: date) ? Self.hmFormatter : Self.mdhmFormatter
        return f.string(from: end)
    }
}

// MARK: - 行事曆地點候選資料型別

fileprivate struct CalendarLocationSuggestion: Identifiable {
    enum Source { case past, apple }
    let id: String
    let source: Source
    let title: String
    let subtitle: String
    let completion: MKLocalSearchCompletion?

    var iconName: String {
        source == .past ? "clock.arrow.circlepath" : "mappin"
    }
    var iconColor: Color {
        source == .past ? .green : .blue
    }
}

/// [v25.619] 地點建議清單的一列。獨立 struct：型別不再一路串進行程表單（理由同 25.618 記帳表單的 PlaceSuggestionRow）
fileprivate struct CalendarLocationSuggestionRow: View {
    let item: CalendarLocationSuggestion
    /// 外層 nil＝這筆沒有 completion（不顯示距離）；裡面 nil＝有 completion 但量不到距離
    let distance: CLLocationDistance??

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(item.iconColor.opacity(0.15)).frame(width: 28, height: 28)
                Image(systemName: item.iconName)
                    .foregroundStyle(item.iconColor)
                    .font(.caption)
            }
            VStack(alignment: .leading, spacing: 1) {
                // [v25.520] 地點名稱過長改跑馬燈（原本被切成「…」）
                MarqueeText(item.title).font(.subheadline.weight(.medium))
                if !item.subtitle.isEmpty {
                    Text(item.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
                    // [v25.499] 距離。使用者回報：搜尋只跳地址、沒有距離，
                    // 常常不知道該選哪一個。past 來源沒有座標可算，所以只有
                    // Apple Maps 那幾筆有。
            if let meters = distance {
                PlaceDistanceBadge(meters: meters)
            }
            Image(systemName: "arrow.up.left").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 6).padding(.horizontal, 8)
        .contentShape(Rectangle())
    }
}

// MARK: - 行事曆事件預覽卡片（點事件先看卡片，右上角「編輯」才進入編輯）
// 個人事件 / 里程碑可編輯；系統行事曆事件提供「在行事曆開啟」；生日 / 紀念日為唯讀資訊。

struct CalendarEventCard: View {
    enum Item: Identifiable {
        case personalEvent(PersonalEvent)
        case milestone(LifeMilestone)
        case appleEvent(title: String, time: Date?, detail: String, date: Date)
        case family(title: String, detail: String, isBirthday: Bool)

        var id: String {
            switch self {
            case .personalEvent(let e): return "pe_\(e.id.uuidString)"
            case .milestone(let m):     return "ms_\(m.id.uuidString)"
            case .appleEvent(let t, let time, _, let d):
                return "ek_\(t)_\(time?.timeIntervalSince1970 ?? 0)_\(d.timeIntervalSince1970)"
            case .family(let t, _, let b): return "fam_\(b ? "b" : "a")_\(t)"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var lifeStore: LifeStore
    /// 打開卡片時帶進來的那一筆（只用來認是哪一筆；畫面一律讀下面的 item）
    private let initialItem: Item
    @State private var showEdit = false
    // [v2] titleBlock 英雄卡進場動畫旗標
    @State private var cardAppeared = false
    /// [v25.536] 備註就地編輯（右邊小筆）
    @State private var isEditingNote = false
    @State private var noteDraft = ""
    @FocusState private var noteFocused: Bool
    /// [v25.668] 個人事件匯出（照部屬任務卡片 SubordinateItemCard 的寫法）：右上 ⤴〔匯出圖片〕〔匯出文字〕→
    /// 先跳短提醒（點名會寫出哪幾樣），按〔分享〕才出圖／出字、開分享面板
    @State private var shareAsk: EventShareAsk?
    @State private var shareItem: CalendarSharePayload?
    /// 出圖、存檔失敗的說明（做不出來時明白說，不默默沒反應）
    @State private var exportError: String?

    /// [v25.668] 分享前短提醒的內容（按下〔匯出圖片〕〔匯出文字〕那一刻用最新資料組好）
    private struct EventShareAsk: Identifiable {
        let id = UUID()
        let isImage: Bool
        let title: String
        let message: String
    }

    /// [v25.668] 從我的行事曆點進來的那一天（重複的個人事件寫「這一次」；搜尋等其他入口沒有＝nil，寫「第一次」）
    private let occurrenceDay: Date?

    init(item: Item, occurrenceDay: Date? = nil) {
        self.initialItem = item
        self.occurrenceDay = occurrenceDay
    }

    /// [v25.536] 個人事件、里程碑一律讀 store 裡最新的那一份。
    /// 以前卡片拿的是打開那一刻的副本：按「編輯」存檔、或改了備註，卡片還是舊的字（使用者回報）。
    private var item: Item {
        switch initialItem {
        case .personalEvent(let e):
            return lifeStore.personalEvents.first(where: { $0.id == e.id }).map { .personalEvent($0) } ?? initialItem
        case .milestone(let m):
            return lifeStore.milestones.first(where: { $0.id == m.id }).map { .milestone($0) } ?? initialItem
        default:
            return initialItem
        }
    }

    /// 這一筆已經被刪掉了（在編輯頁按了刪除）：卡片沒東西可看，自己關掉
    private var isRemoved: Bool {
        switch initialItem {
        case .personalEvent(let e): return !lifeStore.personalEvents.contains(where: { $0.id == e.id })
        case .milestone(let m):     return !lifeStore.milestones.contains(where: { $0.id == m.id })
        default:                    return false
        }
    }

    /// 只有 App 自己的資料（個人事件、里程碑）能就地改備註；系統行事曆、生日紀念日是唯讀
    private var canEditNote: Bool {
        switch initialItem {
        case .personalEvent, .milestone: return !isRemoved
        default: return false
        }
    }

    // [v25.668] 固定西曆（同 v25.656 任務詳情卡）：手機設民國曆時，卡片和匯出的圖、文字不能印 115 年
    private static let gregorian = Calendar(identifier: .gregorian)
    private static let dtFmt: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "zh_Hant_TW"); f.dateFormat = "yyyy/M/d (E) HH:mm"; return f
    }()
    private static let dFmt: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "zh_Hant_TW"); f.dateFormat = "yyyy/M/d (E)"; return f
    }()
    /// 重複結束日「2027/3/1」（不帶星期，放在括號裡才不會兩層括號）
    private static let dShortFmt: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "zh_Hant_TW"); f.dateFormat = "yyyy/M/d"; return f
    }()
    /// 文字版的結束時間「15:00」
    private static let hmFmt: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "zh_Hant_TW"); f.dateFormat = "HH:mm"; return f
    }()
    /// 匯出圖片的檔名時間（固定西曆、不跟手機語系；檔名不放標題）
    private static let stampFmt: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd_HHmm"; return f
    }()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    titleBlock
                    if !fields.isEmpty { infoCard }
                    // [v25.707] 連著的部屬任務、會議（點了打開那一件的卡片；匯出的圖、文字不帶）
                    if case .personalEvent(let e) = item, !isRemoved { CalendarLinkedItemBlock(eventId: e.id) }
                    if canEditNote || !noteText.isEmpty { noteBlock }
                    if case .appleEvent(_, _, _, let date) = item { openInCalendarButton(date) }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(navTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("關閉") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) { trailingButton }
            }
            .sheet(isPresented: $showEdit) { editor.appStores() }
            // [v25.668] 個人事件匯出：分享面板、分享前的短提醒、出圖失敗的說明
            .sheet(item: $shareItem) { p in ShareSheet(items: p.items).appStores() }
            .alert(shareAskTitle, isPresented: shareAskShown, presenting: shareAsk) { ask in
                Button("取消", role: .cancel) { }
                Button("分享") { confirmShareAsk(ask) }
            } message: { ask in
                Text(ask.message)
            }
            .alert("匯出圖片", isPresented: Binding(
                get: { exportError != nil },
                set: { if !$0 { exportError = nil } }
            )) {
                Button("好") { exportError = nil }
            } message: {
                Text(exportError ?? "")
            }
            .onChange(of: isRemoved) { _, gone in
                // 晚一點關：編輯頁還在往下收，同時關卡片會被系統擋掉
                if gone { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { dismiss() } }
            }
        }
    }

    @ViewBuilder private var trailingButton: some View {
        switch item {
        case .personalEvent:
            // [v25.668] 個人事件：〔編輯〕左邊多一顆分享鈕 ▸〔匯出圖片〕〔匯出文字〕（同部屬任務卡片、重大決議卡片）
            HStack(spacing: 16) {
                Menu {
                    Button { shareAsk = makeShareAsk(isImage: true) } label: { Label("匯出圖片", systemImage: "photo") }
                    Button { shareAsk = makeShareAsk(isImage: false) } label: { Label("匯出文字", systemImage: "text.alignleft") }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(isRemoved)
                Button(editButtonTitle) { showEdit = true }.bold()
            }
        case .milestone:
            Button(editButtonTitle) { showEdit = true }.bold()
        default:
            EmptyView()
        }
    }

    /// [v25.564] 財富帳戶（銀行、信用卡、證券戶、保單）開的是財富的卡片頁（看得到餘額、帳單；編輯在卡片頁裡）
    private var editButtonTitle: String {
        if case .milestone(let m) = item, Self.isWealthAccount(m) { return "打開" }
        return "編輯"
    }

    private static func isWealthAccount(_ m: LifeMilestone) -> Bool {
        m.category == .achievement && m.financeSubCategory != nil
    }

    @ViewBuilder private var editor: some View {
        switch item {
        case .personalEvent(let e): PersonalEventEditor(initialDate: e.date, editing: e)
        case .milestone(let m):
            if Self.isWealthAccount(m) {
                WealthCardPage(accountId: m.id)
            } else {
                AddMilestoneView(editing: m)
            }
        default: EmptyView()
        }
    }

    // MARK: - 標頭 / 樣式

    private var navTitle: String {
        switch item {
        case .personalEvent: return "個人事件"
        case .milestone:     return "里程碑"
        case .appleEvent:    return "系統行事曆"
        case .family(_, _, let b): return b ? "生日" : "紀念日"
        }
    }

    private var accent: Color {
        switch item {
        case .personalEvent(let e): return e.kind == .meeting ? .indigo : .cyan
        case .milestone:            return Color(red: 0.99, green: 0.65, blue: 0.30)
        case .appleEvent:           return Color(red: 0.45, green: 0.65, blue: 0.95)
        case .family(_, _, let b):  return b ? Color(red: 0.99, green: 0.74, blue: 0.80) : Color(red: 0.95, green: 0.55, blue: 0.65)
        }
    }

    private var icon: String {
        switch item {
        case .personalEvent(let e): return e.kind == .meeting ? "person.3.fill" : "checklist"
        case .milestone(let m):     return m.category.icon
        case .appleEvent:           return "calendar"
        case .family(_, _, let b):  return b ? "gift.fill" : "heart.fill"
        }
    }

    private var titleText: String {
        switch item {
        case .personalEvent(let e): return e.title.isEmpty ? e.kind.rawValue : e.title
        case .milestone(let m):     return m.title.isEmpty ? "里程碑" : m.title
        case .appleEvent(let t, _, _, _): return t
        case .family(let t, _, _):  return t
        }
    }

    private var noteText: String {
        switch item {
        case .personalEvent(let e): return e.note
        case .milestone(let m):     return m.note
        default: return ""
        }
    }

    /// 卡片欄位（標籤、值）
    private var fields: [(String, String)] {
        switch item {
        case .personalEvent(let e):
            var out: [(String, String)] = [("類型", e.kind.rawValue)]
            let t = timeRow(e)
            out.append((t.label, e.durationMinutes > 0 ? Self.dtFmt.string(from: t.start) : Self.dFmt.string(from: t.start) + " 全日"))
            if e.durationMinutes > 0 { out.append(("長度", "\(e.durationMinutes) 分鐘")) }
            if e.recurrence != .none { out.append(("重複", recurrenceText(e))) }
            if !e.location.isEmpty { out.append(("地點", e.location)) }
            return out
        case .milestone(let m):
            return [("分類", m.category.rawValue), ("日期", Self.dFmt.string(from: m.date))]
        case .appleEvent(_, let time, let detail, let date):
            var out: [(String, String)] = [("時間", time.map { Self.dtFmt.string(from: $0) } ?? (Self.dFmt.string(from: date) + " 全日"))]
            if !detail.isEmpty { out.append(("詳情", detail)) }
            return out
        case .family(_, let detail, _):
            return detail.isEmpty ? [] : [("資訊", detail)]
        }
    }

    /// [v2] 依事件類型變色的深色調漸層（top→bottom），供 titleBlock 英雄卡背景使用；
    /// 與純顯示用的淺色 accent（icon/欄位/按鈕）分開，避免淺色系（如 family 粉色系）
    /// 直接當滿版背景時白色文字對比不足。
    private var heroGradientColors: (top: Color, bottom: Color) {
        switch item {
        case .personalEvent(let e):
            return e.kind == .meeting
                ? (Color(red: 0.36, green: 0.32, blue: 0.86), Color(red: 0.20, green: 0.42, blue: 0.90))
                : (Color(red: 0.10, green: 0.62, blue: 0.70), Color(red: 0.04, green: 0.46, blue: 0.56))
        case .milestone:
            return (Color(red: 1.00, green: 0.62, blue: 0.28), Color(red: 0.88, green: 0.38, blue: 0.05))
        case .appleEvent:
            return (Color(red: 0.32, green: 0.56, blue: 0.95), Color(red: 0.14, green: 0.38, blue: 0.85))
        case .family(_, _, let isBirthday):
            return isBirthday
                ? (Color(red: 0.98, green: 0.55, blue: 0.62), Color(red: 0.88, green: 0.30, blue: 0.42))
                : (Color(red: 0.92, green: 0.45, blue: 0.55), Color(red: 0.75, green: 0.22, blue: 0.35))
        }
    }

    /// [v2] 從裸 icon + 標題文字，升級為依類型變色的漸層英雄卡（雙散景圓 + 頂部玻璃光澤），
    /// 對齊 StockDetailView／SubordinateDetailView 等其他「閃卡」詳情頁英雄卡規格。
    /// [v25.668] 拆成本體（titleBlockContent，匯出圖片也用）＋畫面上的進場動畫
    private var titleBlock: some View {
        titleBlockContent()
            .opacity(cardAppeared ? 1 : 0)
            .offset(y: cardAppeared ? 0 : 14)
            .onAppear {
                withAnimation(.spring(response: 0.50, dampingFraction: 0.78)) { cardAppeared = true }
            }
    }

    /// 英雄卡本體（畫面、匯出圖片共用；匯出不帶進場動畫，ImageRenderer 才不會畫出一張透明的）。
    /// forExport：標題不限兩行（圖片捲不動，長標題整段寫出來，不切成「…」）
    private func titleBlockContent(forExport: Bool = false) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(.white.opacity(0.25))
                    .frame(width: 52, height: 52)
                Circle()
                    .stroke(.white.opacity(0.40), lineWidth: 1.25)
                    .frame(width: 52, height: 52)
                Image(systemName: icon)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(navTitle)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.82))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.white.opacity(0.18))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.28), lineWidth: 0.6))
                Text(titleText)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(forExport ? nil : 2)
                    .minimumScaleFactor(forExport ? 1 : 0.85)
                    .fixedSize(horizontal: false, vertical: forExport)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        // 事件卡的漸層依事件類型換色（會議／個人／里程碑／系統行事曆／家人生日等），
        // 走 runtimeColors；使用者在進階設定指定的顏色仍然優先。
        .heroCardShell(card: .calendarEvent,
                       runtimeColors: [heroGradientColors.top, heroGradientColors.bottom])
    }

    /// [v3] infoCard／noteBlock 共用標頭，比照 PersonalEventEditor.editorSectionHeader 規格
    /// （4pt 漸層色條 + 圖示 + .subheadline.bold），補上 v2 只做完 titleBlock 英雄卡、
    /// 下方兩張卡片卻仍是無標頭裸內容區塊的落差。tint 預設沿用卡片既有 accent（依事件
    /// 類型變色），備註沿用 editorSectionHeader 同款中性灰，純視覺調整、欄位資料不變。
    private func cardSectionHeader(_ title: String, icon: String, tint: Color? = nil) -> some View {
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
            Spacer(minLength: 0)
        }
    }

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            cardSectionHeader("詳細資訊", icon: "info.circle")
            VStack(spacing: 0) {
                ForEach(Array(fields.enumerated()), id: \.offset) { idx, f in
                    HStack {
                        Text(f.0).font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        Text(f.1).font(.subheadline.weight(.medium)).multilineTextAlignment(.trailing)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    if idx < fields.count - 1 { Divider().padding(.leading, 14) }
                }
            }
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    /// [v25.536] 備註：右邊一支小筆，點了原地變成輸入框＋取消／儲存，不用進整個編輯頁
    ///（跟部屬任務卡片、項目卡的 InlineEditBlock 同一種用法，只是標頭留在卡片外面）
    private var noteBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                cardSectionHeader("備註", icon: "note.text", tint: Color(.systemGray2))
                if canEditNote && !isEditingNote { notePencil }
            }
            noteBody
                .padding()
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    private var notePencil: some View {
        Button {
            noteDraft = noteText
            withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                isEditingNote = true
            }
            // 輸入框要先出現才接得住焦點，晚一拍再放游標（鍵盤才會自己跳出來）
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { noteFocused = true }
        } label: {
            Image(systemName: "pencil.circle.fill")
                .font(.system(size: 21))
                .foregroundStyle(accent)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("修改備註")
    }

    @ViewBuilder
    private var noteBody: some View {
        if isEditingNote {
            noteEditor
        } else if noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("還沒有備註，點右上的筆就能直接寫")
                .font(.subheadline).italic()
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(noteText)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }

    private var noteEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("備註", text: $noteDraft, axis: .vertical)
                .lineLimit(3...14)
                .font(.subheadline)
                .focused($noteFocused)
                .padding(8)
                .background(Color(.tertiarySystemFill))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            HStack(spacing: 12) {
                Spacer()
                Button("取消") {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                        isEditingNote = false
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .buttonStyle(.borderless)
                Button {
                    saveNote(noteDraft)
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                        isEditingNote = false
                    }
                } label: {
                    Text("儲存")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).padding(.vertical, 5)
                        .background(accent, in: Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.borderless)
            }
        }
    }

    /// 寫回 store。個人事件跟編輯頁存檔走同一條路：有同步 Apple 行事曆的，那邊的備註一起改；
    /// 提醒通知的內文會帶備註，所以提醒整批重排。
    private func saveNote(_ raw: String) {
        let new = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch initialItem {
        case .personalEvent(let e):
            guard let idx = lifeStore.personalEvents.firstIndex(where: { $0.id == e.id }),
                  lifeStore.personalEvents[idx].note != new else { return }
            var ev = lifeStore.personalEvents[idx]
            ev.note = new
            let bridge = AppleCalendarBridge.shared
            if ev.syncToAppleCalendar, bridge.hasAccess,
               let newId = bridge.writeOrUpdate(from: ev, calendarId: ev.appleCalendarId ?? bridge.defaultCalendarId) {
                ev.ekEventIdentifier = newId
            }
            lifeStore.personalEvents[idx] = ev
            let events = lifeStore.personalEvents
            let subs = lifeStore.subordinates
            let trips = lifeStore.tripPlans
            Task { await ReminderCenter.rebuildAll(events: events, subordinates: subs, tripPlans: trips) }
        case .milestone(let m):
            guard let idx = lifeStore.milestones.firstIndex(where: { $0.id == m.id }),
                  lifeStore.milestones[idx].note != new else { return }
            lifeStore.milestones[idx].note = new
        default:
            break
        }
    }

    // MARK: - [v25.668] 個人事件匯出（圖片、文字）

    /// 重複的事件、點進來的那一天真的有這個事件（照最新的設定算：改過時間、重複也對）→ 那一次的開始時間；其餘 nil
    private static func occurrenceStart(_ e: PersonalEvent, day: Date?) -> Date? {
        guard e.recurrence != .none, let day, e.occurs(on: day) else { return nil }
        return e.occurrenceDate(on: day)
    }

    /// 時間那一列（卡片、匯出共用）：不重複＝「時間」；重複的事件有點進來的那一天＝「這一次」，
    /// 沒有（從搜尋打開、或那天已經沒有這個事件）＝「第一次」。收到的人才不會把第一次的日期當成這一次
    private func timeRow(_ e: PersonalEvent) -> (label: String, start: Date) {
        if let occ = Self.occurrenceStart(e, day: occurrenceDay) { return ("這一次", occ) }
        return (e.recurrence == .none ? "時間" : "第一次", e.date)
    }

    /// 「每週（2026/9/3 起，到 2027/3/1）」：上面寫的是「這一次」時，第一次的日期寫在這裡；有結束日寫到哪天
    private func recurrenceText(_ e: PersonalEvent) -> String {
        var notes: [String] = []
        if Self.occurrenceStart(e, day: occurrenceDay) != nil { notes.append("\(Self.dShortFmt.string(from: e.date)) 起") }
        if let end = e.recurrenceEndDate { notes.append("到 \(Self.dShortFmt.string(from: end))") }
        return notes.isEmpty ? e.recurrence.rawValue : e.recurrence.rawValue + "（" + notes.joined(separator: "，") + "）"
    }

    /// 文字版的時間：「2026/12/10 (四) 14:00 – 15:00」；跨日寫出結束那天；全日「2026/12/10 (四) 全日」
    private static func timeRangeText(_ e: PersonalEvent, start: Date) -> String {
        guard e.durationMinutes > 0 else { return dFmt.string(from: start) + " 全日" }
        let end = start.addingTimeInterval(TimeInterval(e.durationMinutes) * 60)
        let sameDay = gregorian.isDate(start, inSameDayAs: end)
        return dtFmt.string(from: start) + " – " + (sameDay ? hmFmt.string(from: end) : dtFmt.string(from: end))
    }

    /// 匯出圖片的內容：英雄卡＋詳細資訊＋備註（有寫才放）。不帶鉛筆、輸入框、空白提示、進場動畫
    @ViewBuilder private var exportBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            titleBlockContent(forExport: true)
            if !fields.isEmpty { infoCard }
            let note = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !note.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    cardSectionHeader("備註", icon: "note.text", tint: Color(.systemGray2))
                    Text(note)
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }

    /// alert 的開關：有提醒就開、關掉就清（不在 body 裡現組 Binding）
    private var shareAskShown: Binding<Bool> {
        Binding(get: { shareAsk != nil },
                set: { if !$0 { shareAsk = nil } })
    }

    /// alert 標題（收起那一瞬間 shareAsk 已清成 nil，標題也不閃成空的）
    private var shareAskTitle: String {
        shareAsk?.title ?? "要分享這一件嗎？"
    }

    /// 按下〔匯出圖片〕〔匯出文字〕那一刻，照最新的那一筆組提醒：點名會寫出哪幾樣（有填地點、備註才提）
    private func makeShareAsk(isImage: Bool) -> EventShareAsk {
        var parts: [String] = ["標題", "時間"]
        if case .personalEvent(let e) = item {
            if !e.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append("地點") }
            if !e.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append("備註") }
        }
        let head = parts.dropLast().joined(separator: "、")
        let last = parts.last ?? ""
        let list = head.isEmpty ? last : head + "和" + last
        let message = (isImage ? "這張" : "這份") + "會寫出這件事的" + list + "。傳出去就收不回來了。"
        return EventShareAsk(isImage: isImage, title: "要分享這一件嗎？", message: message)
    }

    /// 提醒按〔分享〕：等 alert 收完（下一個 runloop）再出圖／出字、開分享面板
    private func confirmShareAsk(_ ask: EventShareAsk) {
        let isImage = ask.isImage
        DispatchQueue.main.async {
            if isImage { shareJPG() } else { shareText() }
        }
    }

    /// 把卡片畫成 JPG 開分享面板（同 SubordinateItemCard.shareJPG：寬度固定、一律淺色、量過大小再決定倍率、檢查不是空白）
    @MainActor
    private func shareJPG() {
        guard case .personalEvent = item else { return }
        let content = exportBody
            .frame(width: 420)
            .padding(20)
            .background(Color(.systemGroupedBackground))
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: content)
        var measured = CGSize.zero
        renderer.render { size, _ in measured = size }
        renderer.scale = ImageExportLimits.safeScale(for: measured)
        guard let ui = renderer.uiImage, !ImageExportLimits.isBlank(ui),
              let data = ui.jpegData(compressionQuality: 0.95) else {
            exportError = "圖片做不出來，請再試一次；還是不行可以改用〔匯出文字〕。"
            return
        }
        let name = "個人事件_\(Self.stampFmt.string(from: Date())).jpg"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url)
            shareItem = CalendarSharePayload(items: [url])
        } catch {
            exportError = "圖片存不起來，請再試一次。"
        }
    }

    /// 文字版開分享面板（LINE、訊息可以直接貼）
    private func shareText() {
        guard let text = shareTextContent() else { return }
        shareItem = CalendarSharePayload(items: [text])
    }

    /// 文字版：照部屬任務卡片的 Emoji 排版。提醒時間、有沒有同步 Apple 行事曆都不寫
    private func shareTextContent() -> String? {
        guard case .personalEvent(let e) = item else { return nil }
        var lines: [String] = []
        lines.append("\(e.kind == .meeting ? "👥" : "📋") \(e.kind.rawValue)｜\(titleText)")
        lines.append("━━━━━━━━━━━━━━")
        let t = timeRow(e)
        lines.append("🕐 \(t.label)：" + Self.timeRangeText(e, start: t.start))
        if e.durationMinutes > 0 { lines.append("⏱ 長度：\(e.durationMinutes) 分鐘") }
        if e.recurrence != .none { lines.append("🔁 重複：" + recurrenceText(e)) }
        let place = e.location.trimmingCharacters(in: .whitespacesAndNewlines)
        if !place.isEmpty { lines.append("📍 地點：\(place)") }
        let note = e.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty { lines.append(""); lines.append("💬 備註"); lines.append(note) }
        return lines.joined(separator: "\n")
    }

    private func openInCalendarButton(_ date: Date) -> some View {
        Button {
            AppleCalendarBridge.shared.openInAppleCalendar(at: date)
        } label: {
            Label("在「行事曆」App 開啟", systemImage: "arrow.up.forward.app")
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(accent.opacity(0.12))
                .foregroundStyle(accent)
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    MyCalendarView()
        .environmentObject(LifeStore())
        .environmentObject(FinanceStore())
}


/// 分享項目的 Identifiable 包裝（供 .sheet(item:) 使用）
private struct CalendarSharePayload: Identifiable { let id = UUID(); let items: [Any] }
