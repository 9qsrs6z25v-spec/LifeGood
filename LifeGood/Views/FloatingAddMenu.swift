import SwiftUI
import UIKit

// MARK: - 浮動記帳按鈕（v25.659，原本在 MainTabView.swift 裡）
//
// 使用者要求：
//   • 點一下＝記一筆支出（以前點一下會先跳「新增收入／新增支出」兩顆，要再點一次）
//   • 按住再放開才跳選單：記一筆收入；上班時間多「新增部屬任務／報告／會議」；
//     出遊期間多「新增旅遊站點／記一筆旅遊花費」
//
// 「上班中」App 原本沒有這個狀態，用已經填過的資料推算（QuickAddContext.resolve）：
//   目前是管理職（最近一筆本職異動不是離職、最近一筆職位異動勾了管理職）、有在職部屬、
//   今天不是「旅遊期間不管部屬會議」的那幾天，再加上下面任一個：
//   ① 平日，班別時間設定的「日值班」上班前 1 小時到下班後 3 小時
//   ② 前 1 小時到後 2 小時之間有部屬會議、我的行事曆的會議
// 「出遊中」：今天落在某一趟旅遊行程的期間內（好幾趟重疊時取最晚出發的那趟，跟記帳的「關聯旅遊」同一個排法）。
//
// 選單在按住的那一刻才算（不在 body 裡算），過了下班時間不會還掛著上班的選項。
// 這些狀態只在 App 畫面上用：不寫進小工具、手錶、通知、靈動島，選單上也不寫任何人名。
// 唯一新增的偏好（「按住有更多」的提示看過沒）只存這支手機的 UserDefaults，不上 iCloud。
//
// 拖曳手勢的 onChanged 幾乎每個像素都會觸發一次，所以這顆按鈕一直是獨立的 View：
// 拖曳只會重畫按鈕自己，不會讓整個 MainTabView（分頁殼層）跟著重算。

/// 浮動按鈕要打開的那一頁（MainTabView 用一個 .sheet(item:) 開，一次只會有一個）
enum FabDestination: Identifiable {
    case expense
    case income
    case subItem(SubAddKind)
    /// insertAt：插在第幾站前面（nil＝加在最後）
    case tripStop(planId: UUID, insertAt: Int?)
    case tripExpense(planId: UUID, stopId: UUID?)

    var id: String {
        switch self {
        case .expense: return "expense"
        case .income: return "income"
        case .subItem(let kind): return "sub-" + kind.rawValue
        case .tripStop(let planId, let insertAt):
            return "stop-" + planId.uuidString + "-" + String(insertAt ?? -1)
        case .tripExpense(let planId, let stopId):
            return "trip-" + planId.uuidString + "-" + (stopId?.uuidString ?? "none")
        }
    }
}

/// 每一頁都是既有的畫面；存不存由使用者在那一頁按儲存決定，這裡不寫任何資料
struct FabDestinationSheet: View {
    let destination: FabDestination

    var body: some View {
        switch destination {
        case .expense:
            AddExpenseView(expenseType: .variable)
        case .income:
            AddIncomeView()
        case .subItem(let kind):
            // 先選部屬、再進編輯頁（跟部屬總覽、我的行事曆右上「＋」同一個畫面）
            AddSubItemSheet(kind: kind)
        case .tripStop(let planId, let insertAt):
            TripStopEditorSheet(planId: planId, editing: nil, insertAt: insertAt)
                // 行程頁沒開著，沒有人幫新的站算路線（行程頁只在畫面上時才算）：收起來後補算一次
                .onDisappear {
                    Task { @MainActor in await TripRouteRefresher.refresh(planId: planId, life: AppStores.life) }
                }
        case .tripExpense(let planId, let stopId):
            // 跟旅遊行程頁某一站的〔記一筆〕一樣：帶好行程、站別
            AddExpenseView(expenseType: .variable,
                           preset: AddExpensePreset(linkedTripPlanId: planId, linkedTripStopId: stopId))
        }
    }
}

// MARK: - 按住那一刻的情境

/// 純計算，不改任何資料
struct QuickAddContext {
    /// 上班中：選單多「新增部屬任務／報告／會議」
    var atWork = false
    /// 出遊中的那一趟
    var tripPlanId: UUID?
    /// 新增站點插在第幾站前面（nil＝加在最後）
    var tripInsertAt: Int?
    /// 現在人在哪一站（打過卡、還沒離開）
    var tripCurrentStopId: UUID?

    @MainActor
    static func resolve(life: LifeStore, now: Date = Date(), calendar cal: Calendar = .current) -> QuickAddContext {
        var ctx = QuickAddContext()
        if let trip = currentTrip(life, now: now, cal: cal) {
            ctx.tripPlanId = trip.id
            ctx.tripInsertAt = insertIndex(trip, now: now, cal: cal)
            ctx.tripCurrentStopId = currentStopIndex(trip, now: now, cal: cal).map { trip.stops[$0].id }
        }
        ctx.atWork = canAssign(life)
            && !life.hidesMeetings(on: now)
            && (inWorkHours(now, cal: cal) || hasMeetingNearby(life, now: now, cal: cal))
        return ctx
    }

    /// 目前可以交辦部屬事項：最近一筆本職異動不是離職、最近一筆職位異動勾了管理職
    /// （跟 LifeStore.myCurrentManagedUnit 同一套，但不要求填管理單位），而且有在職的部屬
    /// （沒有的話「選擇部屬」那一頁是空的）
    @MainActor
    static func canAssign(_ life: LifeStore) -> Bool {
        guard !life.activeSubordinates.isEmpty else { return false }
        let positionSubs: Set<CareerSubCategory> = [.join, .promote, .transfer, .demote]
        let employmentSubs: Set<CareerSubCategory> = [.join, .promote, .salaryAdjust,
                                                      .transfer, .demote, .resign]
        let careers = life.milestones
            .filter { m in
                guard m.category == .career, let sub = m.careerSubCategory else { return false }
                return employmentSubs.contains(sub)
            }
            .sorted { $0.date > $1.date }
        if careers.first?.careerSubCategory == .resign { return false }
        guard let latest = careers.first(where: { positionSubs.contains($0.careerSubCategory ?? .join) }) else {
            return false
        }
        return latest.isManagerial == true
    }

    /// 平日、日值班上班前 1 小時到下班後 3 小時（早到、加班都算）。
    /// 班別時間沿用部屬排班的「班別時間設定」（只存在這支手機，沒改過＝08:30–17:30）
    static func inWorkHours(_ now: Date, cal: Calendar) -> Bool {
        let weekday = cal.component(.weekday, from: now)
        guard weekday != 1, weekday != 7,
              let r = ShiftScheduleStore.shared.schedule.range(for: .dayDuty, isHoliday: false) else { return false }
        let day = cal.startOfDay(for: now)
        // 下班時間比上班時間早＝跨夜，延伸到隔天（跟請假時數的算法一樣）
        let endMinutes = r.endMinutes + (r.endMinutes <= r.startMinutes ? 1440 : 0)
        guard let from = cal.date(byAdding: .minute, value: r.startMinutes - 60, to: day),
              let to = cal.date(byAdding: .minute, value: endMinutes + 180, to: day) else { return false }
        return now >= from && now < to
    }

    /// 前 1 小時到後 2 小時之間有會議（正在開的也算）：部屬會議、我的行事曆的會議。
    /// 週末、晚上開會也算上班。不查系統行事曆（那要問權限，而且不一定是工作）
    @MainActor
    static func hasMeetingNearby(_ life: LifeStore, now: Date, cal: Calendar) -> Bool {
        let from = now.addingTimeInterval(-3600)
        let to = now.addingTimeInterval(7200)
        func overlaps(_ start: Date, minutes: Int) -> Bool {
            start <= to && start.addingTimeInterval(Double(max(0, minutes)) * 60) >= from
        }
        // 部屬會議（旅遊期間藏起來的不算；已轉出的同仁不算）
        if !life.hidesMeetings(on: now) {
            let expandFrom = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: from)) ?? from
            for sub in life.activeSubordinates {
                for meeting in sub.meetings {
                    // 有結束日的週期會議，展開會一路走到結束日（最多 1200 步）：只要看到這個時段，
                    // 拿一份把結束日縮到時段結尾的拷貝去展開（時段裡的場次一樣，不改到資料）
                    var bounded = meeting
                    if let end = bounded.rule?.endDate, end > to { bounded.rule?.endDate = to }
                    for occ in bounded.expandedOccurrences(from: expandFrom, horizon: to) where !occ.isCancelled {
                        if overlaps(occ.date, minutes: meeting.durationMinutes) { return true }
                    }
                }
            }
        }
        // 我的行事曆：會議（全日的不算）
        let days = Set([cal.startOfDay(for: from), cal.startOfDay(for: to)])
        for event in life.personalEvents where event.kind == .meeting && event.durationMinutes > 0 {
            for day in days where event.occurs(on: day, calendar: cal) {
                if overlaps(event.occurrenceDate(on: day, calendar: cal), minutes: event.durationMinutes) {
                    return true
                }
            }
        }
        return false
    }

    /// 今天落在哪一趟旅遊的期間內；好幾趟重疊時取最晚出發的那一趟
    @MainActor
    static func currentTrip(_ life: LifeStore, now: Date, cal: Calendar) -> TripPlan? {
        let day = cal.startOfDay(for: now)
        return life.tripPlans
            .filter { plan in
                day >= cal.startOfDay(for: plan.startDate) && day <= cal.startOfDay(for: plan.endDate)
            }
            .max { $0.startDate < $1.startDate }
    }

    /// 新增的站插在哪裡（只信最近的打卡：前幾天忘了打離開、後來不打卡了，都不該把新的站拉回那一天）：
    ///   ① 現在人在某一站（currentStopIndex）→ 那一站後面
    ///   ② 今天有打卡離開的站 → 最後離開的那一站後面；再往後、排定的離開時間已經過了又沒打卡到的站跳過
    ///      （還在往下一站的路上、只是比預定晚一點：新的站排在下一站前面，不會被排到下一站後面）
    ///   ③ 今天沒打過卡 → 照時間軸，還沒到的第一站前面（第一站都還沒到、或每一站的時間都過了＝加在最後）
    static func insertIndex(_ plan: TripPlan, now: Date, cal: Calendar) -> Int? {
        let count = plan.stops.count
        guard count > 0 else { return nil }
        if let current = currentStopIndex(plan, now: now, cal: cal) {
            return current + 1 >= count ? nil : current + 1
        }
        let timeline = plan.timeline
        var afterDeparted: Int?
        var lastOut: Date?
        for (i, stop) in plan.stops.enumerated() {
            guard let out = stop.actualDeparture, cal.isDate(out, inSameDayAs: now) else { continue }
            if lastOut == nil || out >= (lastOut ?? out) {
                lastOut = out
                afterDeparted = i + 1
            }
        }
        if var idx = afterDeparted {
            while idx < count, idx < timeline.count,
                  timeline[idx].departure <= now, timeline[idx].stop.actualArrival == nil {
                idx += 1
            }
            return idx >= count ? nil : idx
        }
        if let next = timeline.first(where: { $0.arrival > now }), next.index > 0 {
            return next.index
        }
        return nil
    }

    /// 現在人在哪一站：打卡到了、還沒打卡離開，而且是今天到的，或是過夜的站、還沒過退房時間 2 小時
    /// （昨晚住進飯店，今天早上人還在那裡；忘了打退房的，過了退房時間 2 小時就不算）。
    /// 好幾站都這樣：取最晚到的那一站
    static func currentStopIndex(_ plan: TripPlan, now: Date, cal: Calendar) -> Int? {
        var best: (index: Int, at: Date)?
        for (i, stop) in plan.stops.enumerated() {
            guard let arrived = stop.actualArrival, stop.actualDeparture == nil else { continue }
            var recent = cal.isDate(arrived, inSameDayAs: now)
            if !recent && stop.isOvernight {
                let checkOut = TripStop.nextCheckOut(after: arrived, minutesOfDay: stop.checkOutMinutesOfDay)
                recent = now < checkOut.addingTimeInterval(2 * 3600)
            }
            guard recent else { continue }
            if best == nil || arrived >= (best?.at ?? arrived) { best = (i, arrived) }
        }
        return best?.index
    }
}

// MARK: - 從浮動按鈕加了站之後補算路線

/// 行程頁只在畫面上時才補算路線（TripPlanView 的 .task）；從浮動按鈕加的站，行程頁沒開著，
/// 新的站和下一站的交通時間會一直是 0／舊的，手錶、今天的時間軸都照錯的時間排。
/// 編輯頁收起來後補算一次；寫回前比對站的順序、交通方式（跟 TripPlanView.recalculate 同一套守門，
/// 算的期間又改了行程就不寫回），只把算好的路段搬到現在那一份上（不蓋掉別的改動）。
enum TripRouteRefresher {
    @MainActor
    static func refresh(planId: UUID, life: LifeStore) async {
        guard var p = life.tripPlan(id: planId), p.stops.count >= 2 else { return }
        let changed = await TripRouter.fillMissingLegs(&p)
        guard changed, var live = life.tripPlan(id: planId),
              live.stops.map(\.id) == p.stops.map(\.id),
              live.stops.map(\.legModeOverride) == p.stops.map(\.legModeOverride),
              live.travelMode == p.travelMode else { return }
        live.adoptLegs(from: p)
        life.upsertTripPlan(live)
    }
}

// MARK: - 選單上的一顆

struct FabMenuItem: Identifiable {
    let id: String
    let title: String
    let icon: String
    let colors: [Color]
    /// 訂閱功能、還沒訂閱：按了跳「訂閱功能僅供閱覽」
    let locked: Bool
    let destination: FabDestination

    /// 排好的幾組：記一筆收入、上班、出遊（離按鈕最近的是記一筆收入那一組）
    static func groups(for ctx: QuickAddContext, premium: Bool) -> [[FabMenuItem]] {
        var out: [[FabMenuItem]] = [[
            FabMenuItem(id: "income", title: "記一筆收入", icon: "plus.circle.fill",
                        colors: FabPalette.green, locked: false, destination: .income)
        ]]
        if ctx.atWork {
            // 順序照使用者說的：任務、報告、會議。部屬功能是訂閱功能（跟部屬頁的＋一樣）
            out.append([SubAddKind.task, .report, .meeting].map { kind in
                FabMenuItem(id: "sub-" + kind.rawValue, title: "新增" + kind.title, icon: kind.icon,
                            colors: FabPalette.colors(for: kind), locked: !premium,
                            destination: .subItem(kind))
            })
        }
        if let planId = ctx.tripPlanId {
            out.append([
                FabMenuItem(id: "trip-stop", title: "新增旅遊站點", icon: "mappin.and.ellipse",
                            colors: FabPalette.blue, locked: !premium,
                            destination: .tripStop(planId: planId, insertAt: ctx.tripInsertAt)),
                // 記帳是免費功能：掛在這趟旅遊底下記一筆，不鎖
                FabMenuItem(id: "trip-expense", title: "記一筆旅遊花費", icon: "suitcase.fill",
                            colors: FabPalette.orange, locked: false,
                            destination: .tripExpense(planId: planId, stopId: ctx.tripCurrentStopId))
            ])
        }
        return out
    }
}

/// 選單顏色：白字要看得清楚，所以都比系統色深一點
enum FabPalette {
    static let green = [Color(red: 0.16, green: 0.74, blue: 0.50), Color(red: 0.07, green: 0.50, blue: 0.38)]
    static let blue = [Color(red: 0.20, green: 0.56, blue: 0.96), Color(red: 0.08, green: 0.38, blue: 0.80)]
    static let orange = [Color(red: 0.98, green: 0.62, blue: 0.22), Color(red: 0.86, green: 0.42, blue: 0.08)]
    static let closed = [Color(.systemGray), Color(.systemGray2)]

    /// 任務＝青、會議＝靛、報告＝紫（跟部屬頁的識別色同一套）
    static func colors(for kind: SubAddKind) -> [Color] {
        switch kind {
        case .task: return [Color(red: 0.10, green: 0.66, blue: 0.80), Color(red: 0.04, green: 0.46, blue: 0.62)]
        case .meeting: return [Color(red: 0.40, green: 0.44, blue: 0.95), Color(red: 0.24, green: 0.27, blue: 0.78)]
        case .report: return [Color(red: 0.66, green: 0.42, blue: 0.94), Color(red: 0.48, green: 0.24, blue: 0.78)]
        // [v25.692] 請假＝藍綠（浮動按鈕的選單目前沒有放請假；switch 要每一種都寫）
        case .leave: return [Color(red: 0.12, green: 0.64, blue: 0.62), Color(red: 0.05, green: 0.45, blue: 0.44)]
        }
    }
}

// MARK: - 浮動按鈕

struct FloatingActionButtonView: View {
    @Binding var destination: FabDestination?

    @State private var showQuickAdd = false
    /// [v25.662] 停在哪裡：靠左／靠右、上下比例（0＝最低、1＝最高；小於 0＝沒拖過，用預設高度）。
    /// 拖完放開就記下來，下次打開 App 還在那裡（只存這支手機 UserDefaults，不上 iCloud）
    @State private var posOnLeft: Bool
    @State private var posYRatio: Double
    @State private var fabDragOffset: CGSize = .zero
    /// 按住打開選單之後放開手指，按鈕本身的「點一下」也會觸發一次：那一下不算（選單留著）
    @State private var openedByHold = false
    /// 手指正按在按鈕上。新的一次按下會把上一次留下的 openedByHold 作廢：
    /// 按住後手指滑到選單上才放開，放開的那一下不會來，不作廢的話會吃掉下一次點 ╳
    @GestureState private var pressing = false
    /// 按住那一刻排好的選單
    @State private var menuGroups: [[FabMenuItem]] = []
    /// 收起時按鈕的寬度：拖曳的左右邊界、打開時按鈕維持同寬（不會一打開就縮到另一邊）
    /// [v25.661] 按鈕是圓形的 💰（使用者：只顯示一個 💰 就好），收起、打開都是這個大小
    private static let fabSize: CGFloat = 52
    /// 按著不放時外圈白線畫到哪（0→1，半秒畫滿就跳選單）
    @State private var holdProgress: CGFloat = 0
    @State private var showPremiumAlert = false
    @State private var showHint = false
    /// 「點一下記支出；按住有更多」的提示：真的露出 2 秒（或按過這顆）才算看過。只存這支手機，不上 iCloud。
    /// [v25.661] 按鈕換成只有 💰、沒有字，換一個 key 讓提示再出現一次
    @AppStorage("fab_hint_icon_shown") private var holdHintShown = false
    /// VoiceOver：選單打開後焦點放到「記一筆收入」
    @AccessibilityFocusState private var focusedItem: String?
    /// 選單一顆的字大約多高（跟著字級變大；再加上下各 12pt 的內距）：只用來決定選單放按鈕上面還是下面
    @ScaledMetric(relativeTo: .subheadline) private var rowTextHeight: CGFloat = 20
    /// 提示一行字大約多高（提示通常兩行）
    @ScaledMetric(relativeTo: .footnote) private var hintLineHeight: CGFloat = 18
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    init(destination: Binding<FabDestination?>) {
        _destination = destination
        let defaults = UserDefaults.standard
        _posOnLeft = State(initialValue: defaults.bool(forKey: Self.posLeftKey))
        _posYRatio = State(initialValue: defaults.object(forKey: Self.posYKey) as? Double ?? -1)
    }

    private static let posLeftKey = "fab_pos_left"
    private static let posYKey = "fab_pos_y_ratio"
    /// 沒拖過的預設高度：按鈕中心在可用高度的 56%（使用者圈的位置：右邊、大約一半再低一點，不要貼著分頁列）
    private static let defaultCenterRatio: CGFloat = 0.56

    var body: some View {
        GeometryReader { geo in
            let fabHeight: CGFloat = 52
            let hPad: CGFloat = 20         // 距左/右邊距
            let bottomPad: CGFloat = 80    // 距下緣（避開底部 Tab Bar）
            let topMargin: CGFloat = 120   // 不可拖至此線以上（避開頂部子功能列）

            // 拖曳上下界（offset 相對於 bottom-right 自然錨點）
            let leftLimit = -(geo.size.width - Self.fabSize - 2 * hPad)
            let topLimit = -(geo.size.height - fabHeight - bottomPad - topMargin)

            let rest = restOffset(height: geo.size.height, leftLimit: leftLimit, topLimit: topLimit,
                                  fabHeight: fabHeight, bottomPad: bottomPad)
            let liveX = clamp(rest.width + fabDragOffset.width, leftLimit, 0)
            let liveY = clamp(rest.height + fabDragOffset.height, topLimit, 0)
            let onLeft = liveX < leftLimit / 2
            let fabTop = geo.size.height - bottomPad - fabHeight + liveY
            let menuSpot = MenuSpot(fabTop: fabTop, fabHeight: fabHeight, height: menuHeight,
                                    screenHeight: geo.size.height, bottomReserve: bottomPad)
            let hintSpot = MenuSpot(fabTop: fabTop, fabHeight: fabHeight, height: 2 * hintLineHeight + 16,
                                    screenHeight: geo.size.height, bottomReserve: bottomPad)

            ZStack {
                if showQuickAdd {
                    // 點選單外面任何地方都收起來
                    Color.clear
                        .contentShape(Rectangle())
                        .ignoresSafeArea()
                        .onTapGesture { closeMenu() }
                        .accessibilityHidden(true)
                }
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        fabStack(onLeft: onLeft, menuSpot: menuSpot, hintSpot: hintSpot,
                                 width: max(120, geo.size.width - 2 * hPad))
                            .offset(x: liveX, y: liveY)
                            .gesture(dragGesture(rest: rest, leftLimit: leftLimit, topLimit: topLimit))
                            .padding(.trailing, hPad)
                            .padding(.bottom, bottomPad)
                    }
                }
            }
        }
        .ignoresSafeArea(.keyboard)
        .premiumLockAlert(isPresented: $showPremiumAlert)
        .task { await showHoldHintOnce() }
        // 別處開了畫面（小工具、記帳台的新增收入）、App 退到背景：選單收起來
        .onChange(of: destination != nil) { _, opened in
            if opened { closeMenu() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { closeMenu() }
        }
    }

    // MARK: 拖曳（移動位置、放開吸左右邊）

    /// 停著的位置（offset 相對於右下角的自然錨點）：靠左或靠右；上下照記下來的比例
    private func restOffset(height: CGFloat, leftLimit: CGFloat, topLimit: CGFloat,
                            fabHeight: CGFloat, bottomPad: CGFloat) -> CGSize {
        let range = max(0, -topLimit)
        var ratio: CGFloat
        if posYRatio >= 0 {
            ratio = CGFloat(posYRatio)
        } else {
            // 沒拖過：按鈕中心放在可用高度的 56%
            let lowestTop = height - bottomPad - fabHeight
            let wantTop = height * Self.defaultCenterRatio - fabHeight / 2
            ratio = range > 0 ? (lowestTop - wantTop) / range : 0
        }
        ratio = clamp(ratio, 0, 1)
        return CGSize(width: posOnLeft ? leftLimit : 0, height: -ratio * range)
    }

    private func dragGesture(rest: CGSize, leftLimit: CGFloat, topLimit: CGFloat) -> some Gesture {
        DragGesture()
            .onChanged { v in
                // 選單開著（通常是剛按住打開、手指還在抖）不算拖曳：不收選單、不移動
                guard !showQuickAdd else { return }
                hideHint(seen: true)
                fabDragOffset = v.translation
            }
            .onEnded { v in
                guard !showQuickAdd else {
                    fabDragOffset = .zero
                    return
                }
                let finalX = clamp(rest.width + v.translation.width, leftLimit, 0)
                let finalY = clamp(rest.height + v.translation.height, topLimit, 0)
                // 水平吸邊：靠近哪邊就吸過去；上下記成比例（換手機大小、轉橫也放得對）
                let snappedLeft = finalX < (leftLimit / 2)
                let range = -topLimit
                let ratio = range > 0 ? Double(-finalY / range) : 0
                withAnimation(.spring(response: 0.4, dampingFraction: 0.72)) {
                    posOnLeft = snappedLeft
                    posYRatio = ratio
                    fabDragOffset = .zero
                }
                UserDefaults.standard.set(snappedLeft, forKey: Self.posLeftKey)
                UserDefaults.standard.set(ratio, forKey: Self.posYKey)
            }
    }

    // MARK: 按鈕＋選單
    //
    // 選單、提示用 overlay 掛在按鈕上：不佔版面，打開時按鈕不會被擠動。
    // 按鈕在左邊就靠左對齊、在右邊就靠右對齊；寬度最多到螢幕兩邊各留 20pt，字太大會自己縮小。
    // 上下位置由 MenuSpot 決定：上面放得下放上面（底邊貼著按鈕上方 12pt），不然放下面（頂邊貼著按鈕下方 12pt），
    // 都放不下就從螢幕上緣往下排。貼邊用 alignmentGuide，選單實際多高都貼得剛好（不靠估的高度）。

    private func fabStack(onLeft: Bool, menuSpot: MenuSpot, hintSpot: MenuSpot, width: CGFloat) -> some View {
        mainButton
            .overlay(alignment: menuSpot.alignment(onLeft: onLeft)) {
                if showQuickAdd {
                    placed(menuList(onLeft: onLeft, below: menuSpot.below)
                            .frame(width: width, alignment: onLeft ? .leading : .trailing)
                            .fixedSize(horizontal: false, vertical: true),
                           at: menuSpot)
                        .transition(menuTransition(spot: menuSpot, onLeft: onLeft))
                }
            }
            .overlay(alignment: hintSpot.alignment(onLeft: onLeft)) {
                if showHint && !showQuickAdd {
                    placed(hintBubble
                            .frame(width: min(240, width), alignment: onLeft ? .leading : .trailing)
                            .fixedSize(horizontal: false, vertical: true),
                           at: hintSpot)
                        .transition(.opacity)
                        // 提示只是看的：不擋底下的點擊，也不會變成拖曳按鈕的把手
                        .allowsHitTesting(false)
                }
            }
    }

    @ViewBuilder
    private func placed<Content: View>(_ content: Content, at spot: MenuSpot) -> some View {
        switch spot.place {
        case .above:
            // 底邊在按鈕上緣上方 12pt
            content.alignmentGuide(VerticalAlignment.top) { d in d[VerticalAlignment.bottom] + 12 }
        case .below:
            // 頂邊在按鈕下緣下方 12pt
            content.alignmentGuide(VerticalAlignment.bottom) { d in d[VerticalAlignment.top] - 12 }
        case .pinnedTop:
            content.offset(y: spot.pinnedOffsetY)
        }
    }

    private var mainButton: some View {
        Button {
            tapMain()
        } label: {
            ZStack {
                if showQuickAdd {
                    // 打開時是「╳」：點了是收起來，不是記一筆
                    Image(systemName: "xmark")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                } else {
                    // [v25.661] 只放一個 💰（不寫字，比較不會擋到畫面）
                    Text("💰")
                        .font(.system(size: 26))
                }
            }
            .frame(width: Self.fabSize, height: Self.fabSize)
            .background(fabGradientBackground(colors: showQuickAdd ? FabPalette.closed : FabPalette.green))
            .clipShape(Circle())
            .overlay(Circle().stroke(Color.white.opacity(0.22), lineWidth: 0.75))
            // 按著不放：外圈一圈白線慢慢畫滿（半秒），看得出「按著還會有東西」
            .overlay(holdRing)
            // 按下去縮一點點（放開彈回）
            .scaleEffect(pressing && !reduceMotion ? 0.92 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: pressing)
            // 深色基礎陰影 + 綠色光暈（展開時光暈消隱）
            .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
            .shadow(color: showQuickAdd ? .clear : Color.green.opacity(0.38), radius: 14, y: 6)
        }
        // 按住半秒（跟系統的長按一樣；手指沒移動超過 10pt）打開選單；移動超過就是拖曳，照舊移動按鈕
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5, maximumDistance: 10)
                .updating($pressing) { value, state, _ in state = value }
                .onEnded { _ in openMenuByHold() }
        )
        .onChange(of: pressing) { _, down in
            if down {
                openedByHold = false
                // [v25.661] 手指一碰到就輕震一下：讓人感覺到這顆有反應，按著不放滿半秒會再震一下、跳選單
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                if !reduceMotion && !showQuickAdd {
                    withAnimation(.linear(duration: 0.5)) { holdProgress = 1 }
                }
            } else {
                // 放開、滑走、或已經跳出選單：白線馬上收掉（不要倒著畫回去）
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { holdProgress = 0 }
            }
        }
        .accessibilityLabel(showQuickAdd ? "收起選單" : "記支出")
        .accessibilityHint(showQuickAdd ? "" : "按住可以記收入等更多項目")
        // VoiceOver、切換控制沒辦法「按住」：給一個動作打開選單
        .accessibilityAction(named: "更多記錄選項") { openMenu() }
    }

    /// 按著不放時外圈的白線（點一下、拖曳時一下就收掉）
    private var holdRing: some View {
        Circle()
            .trim(from: 0, to: holdProgress)
            .stroke(Color.white.opacity(0.95), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .padding(2.5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func menuList(onLeft: Bool, below: Bool) -> some View {
        // 離按鈕最近的是「記一筆收入」：選單在按鈕上面時整組倒過來排（每一組裡面照原本順序）
        let items = (below ? menuGroups : Array(menuGroups.reversed())).flatMap { $0 }
        return VStack(alignment: onLeft ? .leading : .trailing, spacing: 10) {
            ForEach(items) { item in
                menuButton(item)
            }
        }
        .accessibilityElement(children: .contain)
        // VoiceOver 兩指劃 Z：收起選單
        .accessibilityAction(.escape) { closeMenu() }
    }

    private func menuButton(_ item: FabMenuItem) -> some View {
        Button {
            pick(item)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: item.icon)
                Text(item.title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if item.locked {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                }
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(fabGradientBackground(colors: item.colors))
            .foregroundStyle(.white)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.75))
            .shadow(color: (item.colors.last ?? Color.green).opacity(0.45), radius: 10, y: 5)
        }
        .accessibilityLabel(item.locked ? item.title + "，訂閱功能" : item.title)
        .accessibilityFocused($focusedItem, equals: item.id)
    }

    private var hintBubble: some View {
        Text("點一下 💰 記支出；按住不放（會震一下）可以記收入等更多項目")
            .font(.footnote.weight(.medium))
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
            // VoiceOver 從按鈕的提示就聽得到這句
            .accessibilityHidden(true)
    }

    // MARK: 動作

    private func tapMain() {
        hideHint(seen: true)
        if openedByHold {
            // 按住打開選單、放開手指的那一下：選單留著
            openedByHold = false
            return
        }
        if showQuickAdd {
            closeMenu()
        } else {
            destination = .expense
        }
    }

    private func openMenuByHold() {
        guard !showQuickAdd else { return }
        openedByHold = true
        openMenu()
    }

    private func openMenu() {
        guard !showQuickAdd else { return }
        hideHint(seen: true)
        // 情境在按下去的這一刻才算（上班時間、今天的旅遊）
        let ctx = QuickAddContext.resolve(life: AppStores.life)
        menuGroups = FabMenuItem.groups(for: ctx, premium: SubscriptionManager.shared.isPremium)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(menuAnimation) { showQuickAdd = true }
        if UIAccessibility.isVoiceOverRunning {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { focusedItem = "income" }
        }
    }

    private func closeMenu() {
        openedByHold = false
        focusedItem = nil
        guard showQuickAdd else { return }
        withAnimation(menuAnimation) { showQuickAdd = false }
    }

    private func pick(_ item: FabMenuItem) {
        closeMenu()
        if item.locked {
            showPremiumAlert = true
            return
        }
        let target = item.destination
        // 選單收起來那一輪先過，下一輪才開（v25.614 的慣例）
        DispatchQueue.main.async { destination = target }
    }

    // MARK: 一次性的提示
    //
    // 開 App 的前兩秒有開場畫面，接著常常是「本次更新」：等畫面上沒有東西蓋著
    // （連續兩次檢查都清空）才出來；露出 2 秒、中間沒被蓋住才算看過。這次沒等到就下次打開 App 再試。

    private func showHoldHintOnce() async {
        guard !holdHintShown else { return }
        var clearStreak = 0
        for _ in 0..<120 {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if Task.isCancelled || holdHintShown { return }
            clearStreak = hintCanShow() ? clearStreak + 1 : 0
            if clearStreak >= 2 { break }
        }
        guard clearStreak >= 2 else { return }
        withAnimation(.easeInOut(duration: 0.25)) { showHint = true }
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        if Task.isCancelled { return }
        if showHint && hintCanShow() { holdHintShown = true }
        try? await Task.sleep(nanoseconds: 4_000_000_000)
        hideHint(seen: false)
    }

    private func hintCanShow() -> Bool {
        destination == nil && !showQuickAdd && Self.screenIsClear()
    }

    /// App 在前景、最上面沒有 sheet／全螢幕畫面蓋著。
    /// App 自己開在最上層的視窗（手機條碼的白底、說一句的面板）不會讓主畫面「出示」東西，要另外看
    @MainActor
    private static func screenIsClear() -> Bool {
        if CarrierBarcodePresenter.shared.isShowing || AIQuickVoiceSession.shared.phase != .idle { return false }
        for scene in UIApplication.shared.connectedScenes {
            guard let ws = scene as? UIWindowScene, ws.activationState == .foregroundActive else { continue }
            return ws.keyWindow?.rootViewController?.presentedViewController == nil
        }
        return false
    }

    /// seen：使用者動了這顆按鈕（點、按住、拖）＝看過了
    private func hideHint(seen: Bool) {
        guard showHint else { return }
        if seen { holdHintShown = true }
        withAnimation(.easeInOut(duration: 0.25)) { showHint = false }
    }

    // MARK: 版面小工具

    /// 整份選單大約多高
    private var menuHeight: CGFloat {
        let count = CGFloat(max(1, menuGroups.reduce(0) { $0 + $1.count }))
        return count * (rowTextHeight + 24) + (count - 1) * 10
    }

    /// 選單（或提示）放哪：上面放得下放上面，不然下面，都放不下（字很大、項目多）就從螢幕上緣往下排
    /// （這時可能蓋到按鈕；點外面一樣收起來）。分頁列畫在按鈕這一層上面，被蓋到的那幾顆按不到，
    /// 所以「下面放得下」只算到分頁列上緣。高度用估的，只拿來決定放哪一邊
    private struct MenuSpot {
        enum Place { case above, below, pinnedTop }
        let place: Place
        /// pinnedTop 時：選單上緣相對按鈕上緣
        let pinnedOffsetY: CGFloat

        /// 選單在按鈕下面（離按鈕最近的「記一筆收入」排第一個）
        var below: Bool { place != .above }

        init(fabTop: CGFloat, fabHeight: CGFloat, height: CGFloat, screenHeight: CGFloat, bottomReserve: CGFloat) {
            let gap: CGFloat = 12
            let usableTop: CGFloat = 8
            // 按鈕最低只到這裡（再下面是分頁列）
            let usableBottom = screenHeight - bottomReserve
            if fabTop - gap - height >= usableTop {
                place = .above
            } else if fabTop + fabHeight + gap + height <= usableBottom {
                place = .below
            } else {
                place = .pinnedTop
            }
            pinnedOffsetY = usableTop - fabTop
        }

        /// 貼著按鈕的哪個角
        func alignment(onLeft: Bool) -> Alignment {
            switch place {
            case .below: return onLeft ? .bottomLeading : .bottomTrailing
            case .above, .pinnedTop: return onLeft ? .topLeading : .topTrailing
            }
        }
    }

    private var menuAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.7)
    }

    /// 從按鈕那個角長出來、縮回去
    private func menuTransition(spot: MenuSpot, onLeft: Bool) -> AnyTransition {
        if reduceMotion { return .opacity }
        let anchor: UnitPoint
        switch spot.place {
        case .above: anchor = onLeft ? .bottomLeading : .bottomTrailing
        case .below, .pinnedTop: anchor = onLeft ? .topLeading : .topTrailing
        }
        return .scale(scale: 0.82, anchor: anchor).combined(with: .opacity)
    }

    // [v4] 主按鈕／選單共用：漸層底 + 頂部 glass shine 白色高光，
    //      對齊 chartHeroCard／全 App 英雄卡片 glass shine 統一規格
    private func fabGradientBackground(colors: [Color]) -> some View {
        ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            LinearGradient(colors: [.white.opacity(0.18), .clear], startPoint: .top, endPoint: .center)
        }
    }

    private func clamp(_ value: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> CGFloat {
        min(upper, max(lower, value))
    }
}
