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
            ctx.tripInsertAt = insertIndex(trip, now: now)
            ctx.tripCurrentStopId = trip.currentStopId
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
                    for occ in meeting.expandedOccurrences(from: expandFrom, horizon: to) where !occ.isCancelled {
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

    /// 新增的站插在哪裡：
    ///   ① 現在人在某一站（打過卡、還沒離開）→ 那一站後面
    ///   ② 有打卡離開過的站 → 最後離開的那一站後面
    ///   ③ 照時間軸，還沒到的第一站前面（第一站都還沒到就不動它，加在最後）
    ///   ④ 都不是 → 加在最後
    static func insertIndex(_ plan: TripPlan, now: Date) -> Int? {
        if let cur = plan.currentStopId, let i = plan.stops.firstIndex(where: { $0.id == cur }) {
            return i + 1
        }
        if let i = plan.stops.lastIndex(where: { $0.actualDeparture != nil }) {
            return i + 1
        }
        if let next = plan.timeline.first(where: { $0.arrival > now }), next.index > 0 {
            return next.index
        }
        return nil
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
        }
    }
}

// MARK: - 浮動按鈕

struct FloatingActionButtonView: View {
    @Binding var destination: FabDestination?

    @State private var showQuickAdd = false
    @State private var fabOffset: CGSize = .zero
    @State private var fabDragOffset: CGSize = .zero
    /// 按住打開選單之後放開手指，按鈕本身的「點一下」也會觸發一次：那一下不算（選單留著）
    @State private var openedByHold = false
    /// 按住那一刻排好的選單
    @State private var menuGroups: [[FabMenuItem]] = []
    /// 收起時按鈕的寬度：拖曳的左右邊界、打開時按鈕維持同寬（不會一打開就縮到另一邊）
    @State private var closedWidth: CGFloat = 110
    @State private var showPremiumAlert = false
    @State private var showHint = false
    /// 「點一下記支出；按住有更多」的提示只出現一次（只存這支手機，不上 iCloud）
    @AppStorage("fab_hold_hint_shown") private var holdHintShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(destination: Binding<FabDestination?>) {
        _destination = destination
    }

    var body: some View {
        GeometryReader { geo in
            let fabHeight: CGFloat = 52
            let hPad: CGFloat = 20         // 距左/右邊距
            let bottomPad: CGFloat = 80    // 距下緣（避開底部 Tab Bar）
            let topMargin: CGFloat = 120   // 不可拖至此線以上（避開頂部子功能列）

            // 拖曳上下界（offset 相對於 bottom-right 自然錨點）
            let leftLimit = -(geo.size.width - closedWidth - 2 * hPad)
            let topLimit = -(geo.size.height - fabHeight - bottomPad - topMargin)

            let liveX = clamp(fabOffset.width + fabDragOffset.width, leftLimit, 0)
            let liveY = clamp(fabOffset.height + fabDragOffset.height, topLimit, 0)
            let onLeft = liveX < leftLimit / 2
            let fabTop = geo.size.height - bottomPad - fabHeight + liveY
            let below = menuGoesBelow(fabTop: fabTop, fabHeight: fabHeight, height: geo.size.height)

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
                        fabStack(onLeft: onLeft, below: below)
                            .offset(x: liveX, y: liveY)
                            .gesture(dragGesture(leftLimit: leftLimit, topLimit: topLimit))
                            .padding(.trailing, hPad)
                            .padding(.bottom, bottomPad)
                    }
                }
            }
        }
        .ignoresSafeArea(.keyboard)
        .premiumLockAlert(isPresented: $showPremiumAlert)
        .task { await showHoldHintOnce() }
    }

    // MARK: 拖曳（移動位置、放開吸左右邊）

    private func dragGesture(leftLimit: CGFloat, topLimit: CGFloat) -> some Gesture {
        DragGesture()
            .onChanged { v in
                // 選單開著（通常是剛按住打開、手指還在抖）不算拖曳：不收選單、不移動
                guard !showQuickAdd else { return }
                hideHint()
                fabDragOffset = v.translation
            }
            .onEnded { v in
                guard !showQuickAdd else {
                    fabDragOffset = .zero
                    return
                }
                let finalX = clamp(fabOffset.width + v.translation.width, leftLimit, 0)
                let finalY = clamp(fabOffset.height + v.translation.height, topLimit, 0)
                // 水平吸邊：靠近哪邊就吸過去
                let snappedX: CGFloat = finalX < (leftLimit / 2) ? leftLimit : 0
                withAnimation(.spring(response: 0.4, dampingFraction: 0.72)) {
                    fabOffset = CGSize(width: snappedX, height: finalY)
                    fabDragOffset = .zero
                }
            }
    }

    // MARK: 按鈕＋選單
    //
    // 選單、提示用 overlay 掛在按鈕上：不佔版面，打開時按鈕不會被擠動；
    // 按鈕在左邊就靠左對齊、在右邊就靠右對齊；被拖到上面、上面放不下時改放在按鈕下面。

    private func fabStack(onLeft: Bool, below: Bool) -> some View {
        mainButton
            .overlay(alignment: overlayAlignment(onLeft: onLeft, below: below)) {
                if showQuickAdd {
                    menuList(onLeft: onLeft, below: below)
                        .fixedSize()
                        .offset(y: below ? 64 : -64)
                        .transition(menuTransition(below: below))
                } else if showHint {
                    hintBubble
                        .frame(width: 220, alignment: onLeft ? .leading : .trailing)
                        .fixedSize(horizontal: false, vertical: true)
                        .offset(y: below ? 64 : -64)
                        .transition(.opacity)
                }
            }
    }

    private var mainButton: some View {
        Button {
            tapMain()
        } label: {
            HStack(spacing: 6) {
                // 打開時是「╳」：點了是收起來，不是記一筆
                Image(systemName: showQuickAdd ? "xmark" : "plus")
                    .font(.title3.weight(.bold))
                if !showQuickAdd {
                    Text("記支出")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(minWidth: showQuickAdd ? closedWidth : 52, minHeight: 52)
            .background(fabGradientBackground(colors: showQuickAdd ? FabPalette.closed : FabPalette.green))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.75))
            // 深色基礎陰影 + 綠色光暈（展開時光暈消隱）
            .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
            .shadow(color: showQuickAdd ? .clear : Color.green.opacity(0.38), radius: 14, y: 6)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { w in
                if !showQuickAdd, abs(w - closedWidth) > 0.5 { closedWidth = w }
            }
        }
        // 按住 0.4 秒（手指沒移動超過 10pt）打開選單；移動超過就是拖曳，照舊移動按鈕
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.4, maximumDistance: 10)
                .onEnded { _ in openMenuByHold() }
        )
        .accessibilityLabel(showQuickAdd ? "收起選單" : "記支出")
        .accessibilityHint(showQuickAdd ? "" : "按住可以記收入等更多項目")
        // VoiceOver、切換控制沒辦法「按住」：給一個動作打開選單
        .accessibilityAction(named: "更多記錄選項") { openMenu() }
    }

    private func menuList(onLeft: Bool, below: Bool) -> some View {
        // 離按鈕最近的是「記一筆收入」：選單在按鈕上面時整組倒過來排（每一組裡面照原本順序）
        let items = (below ? menuGroups : Array(menuGroups.reversed())).flatMap { $0 }
        return VStack(alignment: onLeft ? .leading : .trailing, spacing: 10) {
            ForEach(items) { item in
                menuButton(item)
            }
        }
    }

    private func menuButton(_ item: FabMenuItem) -> some View {
        Button {
            pick(item)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: item.icon)
                Text(item.title)
                    .lineLimit(1)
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
    }

    private var hintBubble: some View {
        Text("點一下記支出；按住可以記收入等更多項目")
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
        hideHint()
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
        hideHint()
        // 情境在按下去的這一刻才算（上班時間、今天的旅遊）
        let ctx = QuickAddContext.resolve(life: AppStores.life)
        menuGroups = FabMenuItem.groups(for: ctx, premium: SubscriptionManager.shared.isPremium)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(menuAnimation) { showQuickAdd = true }
        // VoiceOver：選單出來了，讓焦點重新找
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }

    private func closeMenu() {
        openedByHold = false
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

    private func showHoldHintOnce() async {
        guard !holdHintShown else { return }
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        guard !Task.isCancelled, !holdHintShown, !showQuickAdd else { return }
        holdHintShown = true
        withAnimation(.easeInOut(duration: 0.25)) { showHint = true }
        try? await Task.sleep(nanoseconds: 6_000_000_000)
        hideHint()
    }

    private func hideHint() {
        guard showHint else { return }
        withAnimation(.easeInOut(duration: 0.25)) { showHint = false }
    }

    // MARK: 版面小工具

    /// 按鈕被拖到上面、上面放不下整份選單時，改放在按鈕下面（下面空間比較大才換）
    private func menuGoesBelow(fabTop: CGFloat, fabHeight: CGFloat, height: CGFloat) -> Bool {
        let count = CGFloat(max(1, menuGroups.reduce(0) { $0 + $1.count }))
        let need = count * 46 + (count - 1) * 10 + 12
        let roomAbove = fabTop
        let roomBelow = height - (fabTop + fabHeight)
        return roomAbove < need && roomBelow > roomAbove
    }

    private func overlayAlignment(onLeft: Bool, below: Bool) -> Alignment {
        switch (onLeft, below) {
        case (true, true): return .topLeading
        case (true, false): return .bottomLeading
        case (false, true): return .topTrailing
        case (false, false): return .bottomTrailing
        }
    }

    private var menuAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.7)
    }

    private func menuTransition(below: Bool) -> AnyTransition {
        if reduceMotion { return .opacity }
        return .scale(scale: 0.82, anchor: below ? .top : .bottom).combined(with: .opacity)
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
