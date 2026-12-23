import Foundation
import SwiftUI

// MARK: - 深層連結與推播的落點（v25.454）
//
// 從 App 外面點進來的路徑有兩條：
//   • 靈動島／鎖定畫面的即時動態（lifegood://today?stop=…）
//   • 旅遊規劃的跨裝置推播（點通知）
//
// 兩條都要做兩件事：先把分頁切到對的位置，再告訴那一頁「打開這一筆」。
// 分頁切換寫 @AppStorage 就生效（MainTabView 的導覽狀態全部是 @AppStorage）；
// 「打開這一筆」沒辦法用 UserDefaults 表達——它是一次性的動作，不是狀態——
// 所以放在這個 router 上，由目標頁面取走後清掉。

/// 一次性的「打開這一筆」請求。頁面取走後要清掉，不然返回上一頁又會再開一次。
///
/// ⚠️ 不要在 class 層級加 @MainActor：嚴格並行下會讓 View 裡的
///    `@StateObject private var x = X.shared` 編不過（LocationProvider 的教訓）。
///    只標註會改狀態的方法——而這裡連那個都不需要：所有呼叫點都已經在主執行緒上
///    （onAppear／onChange／onOpenURL 的閉包繼承 body 的 @MainActor，
///    推播回呼那條另外用 Task { @MainActor in } 包起來）。方法標了 @MainActor
///    反而會讓 View 的私有方法呼叫不到——View 的方法不是 isolated 的。
final class DeepLinkRouter: ObservableObject {
    static let shared = DeepLinkRouter()
    private init() {}

    /// [v25.455] 部屬會議提醒通知的 userInfo 鍵。點通知要知道是哪一場會議。
    static let meetingNotificationKey = "meeting_id"
    /// [財富 v4] 財富提醒通知（WealthReminders）的 userInfo 鍵：點了開哪一張卡／哪一個帳戶（UUID 字串）
    static let wealthNotificationKey = "wealth_account_id"

    /// 靈動島點進來要打開哪一筆行程的卡片（場次 id，格式見 DayTimelineLink）
    @Published private(set) var pendingTimelineStopId: String?
    /// 旅遊推播點進來要打開哪一份行程
    @Published private(set) var pendingTripPlanId: UUID?

    func requestTimelineStop(_ id: String?) {
        pendingTimelineStopId = id
    }

    /// 取走並清掉。沒有人要開的時候回 nil。
    func takeTimelineStop() -> String? {
        defer { pendingTimelineStopId = nil }
        return pendingTimelineStopId
    }

    func requestTripPlan(_ id: UUID?) {
        pendingTripPlanId = id
    }

    func takeTripPlan() -> UUID? {
        defer { pendingTripPlanId = nil }
        return pendingTripPlanId
    }

    // MARK: [v2] 小工具

    /// 小工具／控制項「新增支出」：MainTabView 取走後開 AddExpenseView（預填分類／車子、數字鍵盤跳出）
    @Published private(set) var pendingAddExpense: WidgetAddExpenseRequest?
    /// 小工具「接下來要繳」點某一列：固定支出、房子、車子、保單頁各取自己那一種，打開那一張
    @Published private(set) var pendingItem: DeepLinkItem?
    /// 這次啟動是從小工具點進來的（網址帶 src=widget）。設成 true 就不再改回：
    /// LaunchGate 看到就不播開場動畫、這次不跳「本次更新」
    @Published private(set) var widgetLaunch = false
    /// 每收到一個認得的網址就換一個：MainTabView 收到就關掉設定頁（停在設定頁也要能跳過去）
    @Published private(set) var routeToken = UUID()

    func requestAddExpense(_ request: WidgetAddExpenseRequest) {
        pendingAddExpense = request
    }

    /// 取走並清掉；沒有回 nil（沒有的時候不動 @Published，不會多一次重畫）
    func takeAddExpense() -> WidgetAddExpenseRequest? {
        guard let request = pendingAddExpense else { return nil }
        pendingAddExpense = nil
        return request
    }

    func requestItem(_ item: DeepLinkItem) {
        pendingItem = item
    }

    /// 固定支出頁取走「打開這一筆」。不是固定支出的請求就不動（留給那一頁）
    func takeFixedExpense() -> UUID? {
        guard case .fixedExpense(let id)? = pendingItem else { return nil }
        pendingItem = nil
        return id
    }

    /// 房地產頁取走「打開這一間」
    func takeHouse() -> UUID? {
        guard case .house(let id)? = pendingItem else { return nil }
        pendingItem = nil
        return id
    }

    /// 載具頁取走「打開這一台」
    func takeVehicle() -> UUID? {
        guard case .vehicle(let id)? = pendingItem else { return nil }
        pendingItem = nil
        return id
    }

    /// 儲蓄險頁取走「打開這一張」
    func takeInsurance() -> UUID? {
        guard case .insurance(let id)? = pendingItem else { return nil }
        pendingItem = nil
        return id
    }

    /// [v4] 股票頁取走「打開這一檔」（股票今天小工具）
    func takeStock() -> UUID? {
        guard case .stock(let id)? = pendingItem else { return nil }
        pendingItem = nil
        return id
    }

    /// [財富 v4] 財富頁取走「打開這張卡／這個帳戶」（小工具卡費、交割列；財富提醒通知）
    func takeWealthAccount() -> UUID? {
        guard case .wealthAccount(let id)? = pendingItem else { return nil }
        pendingItem = nil
        return id
    }

    func markWidgetLaunch() {
        if !widgetLaunch { widgetLaunch = true }
    }

    func markRoute() {
        routeToken = UUID()
    }

    // MARK: [v3] 小工具

    /// [v3] 說一句：MainTabView 取走後叫 AIQuickVoiceSession.shared.begin()。
    /// 存 UUID 不存 Bool：連按兩次控制項，第二次也會換值、onChange 收得到
    @Published private(set) var pendingVoice: UUID?
    /// [v3] 記帳台「新增收入」：MainTabView 取走後開 AddIncomeView
    @Published private(set) var pendingAddIncome: UUID?

    func requestVoice() {
        pendingVoice = UUID()
    }

    /// 取走並清掉；沒有回 false（沒有的時候不動 @Published，不會多一次重畫）
    func takeVoice() -> Bool {
        guard pendingVoice != nil else { return false }
        pendingVoice = nil
        return true
    }

    func requestAddIncome() {
        pendingAddIncome = UUID()
    }

    /// 取走並清掉；沒有回 false
    func takeAddIncome() -> Bool {
        guard pendingAddIncome != nil else { return false }
        pendingAddIncome = nil
        return true
    }

    // MARK: [v4] 小工具

    /// [v4] 金價匯率小工具 → 設定、展開「自訂幣別匯率」。MainTabView 看到非 nil 就打開設定頁（不取走），
    /// 設定頁取走後展開那一塊。存 UUID 不存 Bool：停在設定頁再點一次也會換值、onChange 收得到
    @Published private(set) var pendingSettingsCurrency: UUID?

    func requestSettingsCurrency() {
        pendingSettingsCurrency = UUID()
    }

    /// 取走並清掉；沒有回 false（沒有的時候不動 @Published，不會多一次重畫）
    func takeSettingsCurrency() -> Bool {
        guard pendingSettingsCurrency != nil else { return false }
        pendingSettingsCurrency = nil
        return true
    }

    // MARK: [v5] 小工具

    /// [v5] 部屬今天、今天（大）點生日 → 部屬總覽打開生日名單（BirthdayOverviewSheet）。
    /// 存 UUID 不存 Bool：停在部屬總覽再點一次也會換值、onChange 收得到
    @Published private(set) var pendingBirthdays: UUID?

    func requestBirthdays() {
        pendingBirthdays = UUID()
    }

    /// 部屬總覽取走並清掉；沒有回 false（沒有的時候不動 @Published，不會多一次重畫）
    func takeBirthdays() -> Bool {
        guard pendingBirthdays != nil else { return false }
        pendingBirthdays = nil
        return true
    }

    /// [v5] 部屬總覽取走「打開這件任務」（部屬今天點任務列）。不是部屬任務的請求就不動（留給那一頁）
    func takeSubordinateTask() -> (subId: UUID, taskId: UUID)? {
        guard case .subordinateTask(let subId, let taskId)? = pendingItem else { return nil }
        pendingItem = nil
        return (subId, taskId)
    }

    // MARK: [健康 v7] 跑步即時動態

    /// [健康 v7] 鎖定畫面／靈動島的跑步卡點進來（lifegood://life/health/run）：健康頁取走後打開跑步畫面
    ///（正在跑就回到那一趟；剛跑完回到成果頁；沒在跑開開始畫面）。存 UUID 不存 Bool：停在健康頁再點一次也會換值、onChange 收得到
    @Published private(set) var pendingHealthRun: UUID?

    func requestHealthRun() {
        pendingHealthRun = UUID()
    }

    /// 健康頁取走並清掉；沒有回 false（沒有的時候不動 @Published，不會多一次重畫）
    func takeHealthRun() -> Bool {
        guard pendingHealthRun != nil else { return false }
        pendingHealthRun = nil
        return true
    }

    // MARK: [健康 v7b] 今天（大）運動那一行

    /// [健康 v7b] 「今天（大）」最下面那一行寫今天那一趟時點進來（lifegood://life/health?id=<UUID>）：健康頁取走後打開那一趟的成果頁。
    /// 每次換一個 token：停在健康頁再點同一趟也會換值、onChange 收得到
    @Published private(set) var pendingHealthSession: DeepLinkHealthSession?

    func requestHealthSession(_ id: UUID) {
        pendingHealthSession = DeepLinkHealthSession(token: UUID(), sessionId: id)
    }

    /// 健康頁取走並清掉；沒有回 nil（沒有的時候不動 @Published）
    func takeHealthSession() -> UUID? {
        guard let p = pendingHealthSession else { return nil }
        pendingHealthSession = nil
        return p.sessionId
    }
}

/// [健康 v7b] 「打開這一趟的成果頁」的請求（token 每次新的：同一趟再點一次也是新的值）
struct DeepLinkHealthSession: Equatable {
    let token: UUID
    let sessionId: UUID
}

/// [v2] 小工具「新增支出」的請求（WidgetLink.apply 建、MainTabView 取走）。
/// 三個都 nil＝空白表單；categoryKey＝VariableCategory.rawValue；
/// vehicleId＋vehicleCategoryKey（VehicleVariableCategory.rawValue）＝從車子記（Taycan 電費）
struct WidgetAddExpenseRequest: Identifiable, Equatable {
    let id = UUID()
    let categoryKey: String?
    let vehicleId: UUID?
    let vehicleCategoryKey: String?
}

/// [v2] 「打開這一筆」：小工具「接下來要繳」點某一列
enum DeepLinkItem: Equatable {
    case fixedExpense(UUID)
    case house(UUID)
    case vehicle(UUID)
    case insurance(UUID)
    /// [v4] 股票今天小工具：打開那一檔的股票卡片（StockView → StockDetailView）
    case stock(UUID)
    /// [v5] 部屬今天點任務列：部屬總覽打開那件任務的預覽卡片（SubordinateItemCard）
    case subordinateTask(subId: UUID, taskId: UUID)
    /// [財富 v4] 財富頁打開那張卡／那個帳戶的卡片頁（WealthCardPage）：小工具「接下來要繳」的卡費、交割列、財富提醒通知
    case wealthAccount(UUID)
}

/// [v2] 列表頁收「打開這一筆」的兩個時機：冷啟動時網址比這一頁先到（onAppear）、
/// 已經停在這一頁時再點一次（onChange）。照 MyCalendarView 收靈動島的寫法，
/// 包成一個修飾器，列表頁那一長串修飾器只多一個。
private struct DeepLinkItemReceiver: ViewModifier {
    @ObservedObject private var deepLink = DeepLinkRouter.shared
    /// 不叫 open：open 是存取層級的關鍵字（open(set)），放在敘述開頭呼叫容易被當成宣告修飾詞
    let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
    }

    func body(content: Content) -> some View {
        content
            .onAppear { action() }
            .onChange(of: deepLink.pendingItem) { _, _ in action() }
    }
}

extension View {
    /// [v2] 固定支出、載具、房地產、儲蓄險頁：收到「打開這一筆」時呼叫 action（action 裡自己 take 自己那一種）
    /// [v4] 股票頁也用（takeStock）
    func onDeepLinkItem(_ action: @escaping () -> Void) -> some View {
        modifier(DeepLinkItemReceiver(action: action))
    }
}

/// [v4] 設定頁收「展開自訂幣別匯率」的兩個時機（同 DeepLinkItemReceiver）：MainTabView 剛把設定頁打開（onAppear）、
/// 已經停在設定頁時再點一次（onChange）。包成一個修飾器，設定頁那一長串修飾器只多一個
private struct DeepLinkSettingsReceiver: ViewModifier {
    @ObservedObject private var deepLink = DeepLinkRouter.shared
    let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
    }

    func body(content: Content) -> some View {
        content
            .onAppear { action() }
            .onChange(of: deepLink.pendingSettingsCurrency) { _, _ in action() }
    }
}

extension View {
    /// [v4] 設定頁：收到「展開自訂幣別匯率」時呼叫 action（action 裡自己 takeSettingsCurrency）
    func onDeepLinkSettingsCurrency(_ action: @escaping () -> Void) -> some View {
        modifier(DeepLinkSettingsReceiver(action: action))
    }
}

/// [v5] 部屬總覽收「打開這件任務」「打開生日名單」的時機（同 DeepLinkItemReceiver）：冷啟動時網址比這一頁先到
///（onAppear 兩個都叫）、已經停在部屬總覽時再點一次（onChange）。包成一個修飾器，總覽那一長串修飾器只多一個
private struct DeepLinkTeamReceiver: ViewModifier {
    @ObservedObject private var deepLink = DeepLinkRouter.shared
    let openTask: () -> Void
    let openBirthdays: () -> Void

    init(openTask: @escaping () -> Void, openBirthdays: @escaping () -> Void) {
        self.openTask = openTask
        self.openBirthdays = openBirthdays
    }

    func body(content: Content) -> some View {
        content
            .onAppear {
                openTask()
                openBirthdays()
            }
            .onChange(of: deepLink.pendingItem) { _, _ in openTask() }
            .onChange(of: deepLink.pendingBirthdays) { _, _ in openBirthdays() }
    }
}

extension View {
    /// [v5] 部屬總覽：收到「打開這件任務」時呼叫 openTask（裡面自己 takeSubordinateTask）、
    /// 收到「打開生日名單」時呼叫 openBirthdays（裡面自己 takeBirthdays）
    func onDeepLinkTeam(openTask: @escaping () -> Void, openBirthdays: @escaping () -> Void) -> some View {
        modifier(DeepLinkTeamReceiver(openTask: openTask, openBirthdays: openBirthdays))
    }
}

/// [健康 v7] 健康頁收「打開跑步畫面」的兩個時機（同 DeepLinkItemReceiver）：冷啟動時網址比這一頁先到（onAppear）、
/// 已經停在健康頁時再點一次（onChange）。包成一個修飾器，健康頁那一長串修飾器只多一個
private struct DeepLinkHealthRunReceiver: ViewModifier {
    @ObservedObject private var deepLink = DeepLinkRouter.shared
    let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
    }

    func body(content: Content) -> some View {
        content
            .onAppear { action() }
            .onChange(of: deepLink.pendingHealthRun) { _, _ in action() }
    }
}

extension View {
    /// [健康 v7] 健康頁：收到「打開跑步畫面」時呼叫 action（action 裡自己 takeHealthRun）
    func onDeepLinkHealthRun(_ action: @escaping () -> Void) -> some View {
        modifier(DeepLinkHealthRunReceiver(action: action))
    }
}

/// [健康 v7b] 健康頁收「打開這一趟的成果頁」的兩個時機（同 DeepLinkHealthRunReceiver）：冷啟動時網址比這一頁先到（onAppear）、
/// 已經停在健康頁時再點一次（onChange）
private struct DeepLinkHealthSessionReceiver: ViewModifier {
    @ObservedObject private var deepLink = DeepLinkRouter.shared
    let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
    }

    func body(content: Content) -> some View {
        content
            .onAppear { action() }
            .onChange(of: deepLink.pendingHealthSession) { _, _ in action() }
    }
}

extension View {
    /// [健康 v7b] 健康頁：收到「打開這一趟的成果頁」時呼叫 action（action 裡自己 takeHealthSession）
    func onDeepLinkHealthSession(_ action: @escaping () -> Void) -> some View {
        modifier(DeepLinkHealthSessionReceiver(action: action))
    }
}

// MARK: - 分頁切換

/// 寫 MainTabView 的導覽 @AppStorage。
///
/// ⚠️ 一定要用列舉的 rawValue，不要寫字面字串——v25.454 修的 bug 就是這個：
///    appMode 的 rawValue 是中文「人生」，原本的程式碼寫了 "life"，
///    AppMode(rawValue: "life") 解不出來就靜靜退回 .expense，
///    於是點靈動島永遠跳到記帳頁。用列舉的話，哪天 rawValue 改了編譯器會攔下來。
enum AppNavigation {

    static func goToMyCalendar() {
        let d = UserDefaults.standard
        d.set(AppMode.life.rawValue, forKey: "appMode")
        d.set(LifeFeature.career.rawValue, forKey: "life_feature")
        d.set(ManagementFeature.calendar.rawValue, forKey: "management_feature")
    }

    static func goToTravelMap() {
        let d = UserDefaults.standard
        d.set(AppMode.life.rawValue, forKey: "appMode")
        d.set(LifeFeature.travelMap.rawValue, forKey: "life_feature")
    }

    /// [v25.545] 「還能花」小工具 → 收支「總覽」。鍵名照 MainTabView 的 @AppStorage
    ///（"appMode"、"expense_feature"）；AppMode.expense 的 rawValue 是「記帳」。
    static func goToExpenseOverview() {
        let d = UserDefaults.standard
        d.set(AppMode.expense.rawValue, forKey: "appMode")
        d.set(ExpenseFeature.overview.rawValue, forKey: "expense_feature")
    }

    /// [v2] 「接下來要繳」→ 收支「固定支出」
    static func goToFixedExpenses() {
        let d = UserDefaults.standard
        d.set(AppMode.expense.rawValue, forKey: "appMode")
        d.set(ExpenseFeature.fixed.rawValue, forKey: "expense_feature")
    }

    /// [v2] 小工具「新增支出」：新增支出的表單開在「變動支出」頁上面最自然（存完就看得到那一筆）
    static func goToVariableExpenses() {
        let d = UserDefaults.standard
        d.set(AppMode.expense.rawValue, forKey: "appMode")
        d.set(ExpenseFeature.variable.rawValue, forKey: "expense_feature")
    }

    /// [v3] 記帳台「新增收入」：表單開在收支「收入」頁上面（存完就看得到那一筆）
    static func goToIncome() {
        let d = UserDefaults.standard
        d.set(AppMode.expense.rawValue, forKey: "appMode")
        d.set(ExpenseFeature.income.rawValue, forKey: "expense_feature")
    }

    /// [v2] 「接下來要繳」→ 理財的房地產／載具／儲蓄險。鍵名照 MainTabView 的 @AppStorage
    ///（"appMode"、"finance_feature"）；AppMode.finance 的 rawValue 是「理財」。
    /// 沒訂閱照樣切過去：付費頁本來就是「訂閱功能僅供閱覽」（決定 5 只擋會改資料的）
    static func goToFinance(_ feature: FinanceFeature) {
        let d = UserDefaults.standard
        d.set(AppMode.finance.rawValue, forKey: "appMode")
        d.set(feature.rawValue, forKey: "finance_feature")
    }

    /// [v5] 部屬今天、今天（大）的部屬那幾行 → 人生 › 職涯 › 部屬總覽（鍵名照 goToMyCalendar）
    /// [v25.693] 部屬總覽收起來了：改到我的行事曆（點任務、點生日、交接提醒都由我的行事曆接：onDeepLinkTeam、onOrgMoveNotice）
    static func goToSubordinateOverview() {
        let d = UserDefaults.standard
        d.set(AppMode.life.rawValue, forKey: "appMode")
        d.set(LifeFeature.career.rawValue, forKey: "life_feature")
        d.set(ManagementFeature.calendar.rawValue, forKey: "management_feature")
    }

    /// [財富 v4] 理財「存款」明信片、小工具卡費／交割列、財富提醒通知 → 人生 › 財富（鍵名照 goToHealth）
    static func goToWealth() {
        let d = UserDefaults.standard
        d.set(AppMode.life.rawValue, forKey: "appMode")
        d.set(LifeFeature.finance.rawValue, forKey: "life_feature")
    }

    /// [健康 v7] 跑步即時動態 → 人生 › 健康（鍵名照 goToTravelMap）
    static func goToHealth() {
        let d = UserDefaults.standard
        d.set(AppMode.life.rawValue, forKey: "appMode")
        d.set(LifeFeature.health.rawValue, forKey: "life_feature")
    }

    /// [v5] 今天（大）「家庭待辦」→ 人生 › 家庭（FamilyView，家庭待辦在這一頁）。
    /// family_mgmt_feature 清成 ""：停在配偶／兒女履歷時也回到 FamilyView。
    /// 沒有任何家人時 MainTabView 會落在人生總覽（lifeContent 的 .family 分支）
    static func goToFamily() {
        let d = UserDefaults.standard
        d.set(AppMode.life.rawValue, forKey: "appMode")
        d.set(LifeFeature.family.rawValue, forKey: "life_feature")
        d.set("", forKey: "family_mgmt_feature")
    }
}

// MARK: - 靈動島：網址 → 要打開的卡片

/// 時間軸上那一筆對應到哪一張卡
enum TimelineRouteTarget {
    /// 部屬會議 → SubordinateItemCard
    case meeting(subId: UUID, meeting: SubordinateMeeting)
    /// 我的行事曆的個人事件 → CalendarEventCard
    case personalEvent(PersonalEvent)
}

extension DayTimelineLink {

    /// 主 App 收到 lifegood://today 時要落在哪裡。
    ///
    /// [v25.469] 軸上多了旅遊景點之後，落點不再只有「我的行事曆」：
    /// 景點要開的是那一趟行程，開到行事曆去等於什麼也沒找到。
    /// 需要 store 是因為場次 id 只帶 UUID 的前 8 碼（ContentState 有 4KB 上限），
    /// 要還原成真正的行程得查一次。
    @discardableResult
    static func apply(_ url: URL, store: LifeStore) -> Bool {
        guard isTodayLink(url) else { return false }
        let stop = stopId(from: url)
        if let stop, stop.first == "t" {
            let prefix = String(stop.dropFirst().prefix(8)).uppercased()
            if let plan = store.tripPlans.first(where: { $0.id.uuidString.hasPrefix(prefix) }) {
                AppNavigation.goToTravelMap()
                DeepLinkRouter.shared.requestTripPlan(plan.id)
                return true
            }
            // 那趟行程已經被刪掉了：退回行事曆，至少不是停在原地沒反應
        }
        AppNavigation.goToMyCalendar()
        DeepLinkRouter.shared.requestTimelineStop(stop)
        return true
    }

    /// [v25.455] 反過來組一個「指向某場部屬會議」的場次 id。
    ///
    /// 給鬧鐘警示上的「打開 LifeGood」用：那裡只有會議 id，沒有場次時間。
    /// 時間那一段（epoch）在 resolve 時並沒有被用到——反查只看來源字母與 UUID 前
    /// 8 碼——所以補 0 就夠，不需要把開會時間一路傳下來。
    /// 格式必須與 TodayAgenda.stopId（v25.545 前在 DayTimelineController）一致，
    /// 長度也要過 resolve 的 > 9 檢查。
    static func stopIdForMeeting(uuidString: String) -> String {
        "m" + String(uuidString.prefix(8)) + "0"
    }

    /// 把場次 id 還原成實際的那一筆。
    ///
    /// id 的長相是「來源字母 + UUID 前 8 碼 + 開始時間的 epoch」
    ///（TodayAgenda.stopId，v25.545 前在 DayTimelineController；當初為了擠進 ContentState 的 4KB 上限
    /// 才只放 8 碼，不是完整 UUID）。8 碼 hex 在個人資料量下碰撞機率可以忽略。
    ///
    /// 系統行事曆（'e'）的事件回 nil——它的 id 來自 EventKit，不在我們的資料裡，
    /// 沒有對應的卡片可以開，就只切到行事曆頁。
    /// 旅遊景點（'t'）也回 nil：它在 apply 就被接走開旅遊了，不會走到這裡。
    static func resolve(stopId: String, store: LifeStore) -> TimelineRouteTarget? {
        guard let kind = stopId.first, stopId.count > 9 else { return nil }
        let uuidPrefix = String(stopId.dropFirst().prefix(8)).uppercased()
        switch kind {
        case "m":
            for sub in store.subordinates {
                if let m = sub.meetings.first(where: { $0.id.uuidString.hasPrefix(uuidPrefix) }) {
                    return .meeting(subId: sub.id, meeting: m)
                }
            }
            return nil
        case "p":
            if let e = store.personalEvents.first(where: { $0.id.uuidString.hasPrefix(uuidPrefix) }) {
                return .personalEvent(e)
            }
            return nil
        default:
            return nil
        }
    }
}

// MARK: - 小工具／靈動島：網址的總入口（v25.545）

extension WidgetLink {

    /// 主 App 收到 lifegood:// 的唯一入口（LifeGoodApp.onOpenURL）。
    ///
    /// 解析在共用檔（WidgetLink.parse，小工具組網址用同一份）；「切到哪一頁」碰得到
    /// AppMode／ExpenseFeature，只能寫在 App 側——v25.454 的教訓（共用檔寫 "life"，
    /// rawValue 其實是「人生」，點靈動島永遠跳錯頁）。
    ///
    /// - lifegood://today…：原封不動交給 DayTimelineLink.apply（靈動島既有行為一個字都不改；
    ///   旅遊景點開那一趟、其他開我的行事曆那一場的卡片）
    /// - lifegood://expense/overview：收支「總覽」
    /// - [v2] lifegood://add/expense…：切到變動支出、請 MainTabView 開新增支出（預填分類／車子、數字鍵盤跳出）
    /// - [v2] lifegood://expense/fixed…、lifegood://finance/house|vehicle|insurance…：切頁，帶 id 就請那一頁打開那一張
    /// - 認不得的網址回 false、什麼都不做（跟以前只認 today 時一樣）
    ///
    /// [v2] 控制項「記一筆」（LifeGoodOpenIntent → WidgetOpenAppHandoff）也走這裡，跟 onOpenURL 同一個總入口。
    /// route.fromWidget（網址帶 src=widget）→ markWidgetLaunch：不播開場動畫、這次不跳本次更新（LaunchGate）；
    /// 每個認得的網址都換 routeToken：MainTabView 收到就關掉設定頁。
    ///
    /// [v3] - lifegood://add/expense?voice=1…：說一句——**不切頁、不換 routeToken**（不關設定頁、不關 sheet），
    ///        請 MainTabView 叫 AIQuickVoiceSession 在目前這一頁開始聽
    ///      - lifegood://add/income…：切到收支「收入」、請 MainTabView 開新增收入
    ///      - lifegood://life/trip?id=…：切到人生「旅遊地圖」，那一份還在就打開它（跟旅遊推播點進來同一條：
    ///        TravelMapView 掀開旅遊規劃、TripPlanListView 打開那一份）；不帶 id、或那一份刪掉了就只停在旅遊地圖
    ///
    /// [v4] - lifegood://finance/stock?id=…：切到理財「股票」，帶 id 就請股票頁打開那一檔的卡片（StockDetailView）；
    ///        不帶 id（沒有持股時）只切頁
    ///      - lifegood://finance/overview…：切到理財「總覽」（淨資產小工具）
    ///      - lifegood://settings/currency…：打開設定頁、展開「自訂幣別匯率」（金價匯率小工具）。
    ///        **不換 routeToken**（換了 MainTabView 會先把設定頁關掉），由 MainTabView 打開設定頁、設定頁展開那一塊
    ///
    /// [v5] - lifegood://life/team…：切到人生 › 職涯 › 部屬總覽
    ///      - lifegood://life/team/task?sub=…&task=…：切到部屬總覽，請它打開那件任務的預覽卡片
    ///        （SubordinateItemCard；已刪掉找不到就停在總覽）；兩個 id 少一個時 parse 就當成 .team
    ///      - lifegood://life/birthdays…：切到部屬總覽，請它打開生日名單（BirthdayOverviewSheet）
    ///      - lifegood://life/family/tasks…：切到人生 › 家庭（FamilyView，家庭待辦在這一頁）
    ///      四個都換 routeToken（停在設定頁也會先關掉）
    ///
    /// [健康 v7] - lifegood://life/health/run…：切到人生 › 健康，請健康頁打開跑步畫面（換 routeToken：停在設定頁也會先關掉）
    ///           （[健康 v7b] 控制項「開始跑步」也是這個網址）
    /// [健康 v7b] - lifegood://life/health?id=…：切到人生 › 健康；帶 id 就請健康頁打開那一趟的成果頁（找不到就停在健康頁）
    /// [財富 v4] - lifegood://life/wealth?id=…：切到人生 › 財富；帶 id 就請財富頁打開那張卡／那個帳戶（找不到就停在財富頁）
    /// [手機條碼 v25.628] - lifegood://expense/barcode…：**不切頁、不換 routeToken**（不關設定頁、不關開著的表單），
    ///           CarrierBarcodePresenter 蓋一層自己的視窗（全螢幕白底條碼、螢幕調到最亮；同說一句的做法）
    @discardableResult
    static func apply(_ url: URL, store: LifeStore) -> Bool {
        guard let route = parse(url) else { return false }
        let router = DeepLinkRouter.shared
        if route.fromWidget { router.markWidgetLaunch() }
        // [手機條碼 v25.628 審查修] 條碼視窗回主畫面後還留著（回來還要給店員掃）；這時從別的小工具、控制項、通知要去別的地方，
        // 先收掉（還原亮度、交還 key），不然要去的那一頁、記一筆的表單都被蓋在條碼底下。呼叫點都在主執行緒
        // （onOpenURL、WidgetOpenAppHandoff、通知的 Task { @MainActor }）：同一輪就收，表單與鍵盤才出在主視窗
        if route.destination != .carrierBarcode {
            if Thread.isMainThread {
                MainActor.assumeIsolated { CarrierBarcodePresenter.shared.hide() }
            } else {
                Task { @MainActor in CarrierBarcodePresenter.shared.hide() }
            }
        }
        // [v3] 說一句不關設定頁（主控定案 5）：只有它不換 routeToken
        // [v4] 設定 › 自訂幣別匯率也不換：換了 MainTabView 會先把設定頁關掉
        // [手機條碼 v25.628] 全螢幕條碼也不換：蓋在最上面，〔完成〕後回到原本那一頁
        if route.destination != .voiceRecord && route.destination != .settingsCurrency
            && route.destination != .carrierBarcode { router.markRoute() }
        switch route.destination {
        case .today:
            return DayTimelineLink.apply(url, store: store)
        case .expenseOverview:
            AppNavigation.goToExpenseOverview()
            return true
        case .addExpense(let categoryKey, let vehicleId, let vehicleCategoryKey):
            AppNavigation.goToVariableExpenses()
            router.requestAddExpense(WidgetAddExpenseRequest(categoryKey: categoryKey,
                                                             vehicleId: vehicleId,
                                                             vehicleCategoryKey: vehicleCategoryKey))
            return true
        case .fixedExpense(let id):
            AppNavigation.goToFixedExpenses()
            if let id { router.requestItem(.fixedExpense(id)) }
            return true
        case .financeHouse(let id):
            AppNavigation.goToFinance(.realEstate)
            if let id { router.requestItem(.house(id)) }
            return true
        case .financeVehicle(let id):
            AppNavigation.goToFinance(.vehicle)
            if let id { router.requestItem(.vehicle(id)) }
            return true
        case .financeInsurance(let id):
            AppNavigation.goToFinance(.insurance)
            if let id { router.requestItem(.insurance(id)) }
            return true
        case .voiceRecord:
            // 不切頁：在哪一頁都直接聽（畫面在自己的視窗，蓋在所有頁面與 sheet 上面）
            router.requestVoice()
            return true
        case .addIncome:
            AppNavigation.goToIncome()
            router.requestAddIncome()
            return true
        case .trip(let id):
            AppNavigation.goToTravelMap()
            if let id, store.tripPlan(id: id) != nil { router.requestTripPlan(id) }
            return true
        case .financeStock(let id):
            AppNavigation.goToFinance(.stock)
            if let id { router.requestItem(.stock(id)) }
            return true
        case .financeOverview:
            AppNavigation.goToFinance(.overview)
            return true
        case .settingsCurrency:
            router.requestSettingsCurrency()
            return true
        case .team:
            AppNavigation.goToSubordinateOverview()
            return true
        case .teamTask(let subId, let taskId):
            AppNavigation.goToSubordinateOverview()
            router.requestItem(.subordinateTask(subId: subId, taskId: taskId))
            return true
        case .birthdays:
            AppNavigation.goToSubordinateOverview()
            router.requestBirthdays()
            return true
        case .familyTasks:
            AppNavigation.goToFamily()
            return true
        case .healthRun:
            AppNavigation.goToHealth()
            router.requestHealthRun()
            return true
        case .health(let id):
            AppNavigation.goToHealth()
            if let id { router.requestHealthSession(id) }
            return true
        case .wealth(let id):
            AppNavigation.goToWealth()
            if let id { router.requestItem(.wealthAccount(id)) }
            return true
        case .carrierBarcode:
            // [手機條碼 v25.628] 冷啟動時視窗場景還沒好：show() 自己等到前景（最多 3 秒）
            Task { @MainActor in
                CarrierBarcodePresenter.shared.show()
            }
            return true
        }
    }
}
