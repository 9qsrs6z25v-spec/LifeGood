import SwiftUI

// MARK: - 美化紀錄（VariableExpenseView）
// [2026-06 v1] 本次美化方向：
//   1. monthSummaryHeader：移除頂部內嵌「日均」文字，改以 KPI 橫列統一展示，
//      三格：今日花費 / 日均支出 / 近3月均值，對齊 IncomeView.kpiCell 規格
//   2. monthSummaryHeader：KPI 橫列與月進度條之間加入分隔線，提升視覺層次
//   3. emptyStateView：單層脈衝光環升級為雙層（外環延遲 0.3s 製造波紋），
//      並加入橘色 CTA 按鈕，對齊 FixedExpenseView.emptyStateView 設計規格
//   4. expenseListSections：加入交錯淡入 + 向上進場動畫，
//      對齊 FixedExpenseView.fixedExpenseSections 規格
// [2026-06 v2] 本次美化方向（ExpenseRow）：
//   5. 分類標籤 HStack 加入地點指示圖示（mappin.circle.fill，11pt 綠色）：
//      當 expense.placeLatitude != nil 時顯示，標示此筆消費已標注至美食地圖，
//      對齊 VariableExpenseView.searchable 可搜尋 placeAddress 的資訊揭露規格。
//   6. 右側 VStack 加入社交禮金收受人膠囊（gift.fill 圖示 + 粉紅色）：
//      當 expense.variableCategory == .social && socialRecipient 不為空時顯示，
//      補齊 diningMember 已顯示但 socialRecipient 未顯示的資訊不均衡問題，
//      對齊 AddExpenseView 社交禮金收受人 .pink 配色規格。
// [2026-06 v3] 本次美化方向（monthSummaryHeader 雙軌進度條）：
//   10. 月進度條從單軌升級為雙軌，對齊 IncomeView.summaryHeader / OverviewView.monthlyBalanceCard 規格：
//       ① 上軌（薄 3pt，white.opacity(0.44)）：月份進度；
//       ② 下軌（厚 6pt）：本月支出 vs 近3月均值比率，含月進度指示針（白色 2pt 豎棒）。
//   11. 下軌配色三段：比率 ≤ 月進度+8% → 白色；比率 > 月進度+8% → 暖黃警示；
//       比率 > 100%（超過月均）→ 粉紅警示色（超支）。
//   12. 近3月均值為零時降級回原有單軌，確保初次使用兼容，不破壞既有邏輯。
// [2026-06 v4] 本次美化方向（英雄卡玻璃光澤補齊）：
//   13. monthSummaryHeader 背景 ZStack 末層加入 LinearGradient [.white.opacity(0.18), .clear]
//       top→center 玻璃反光覆蓋層，對齊 OverviewView.monthlyBalanceCard v3 /
//       IncomeView.summaryHeader v4 / FinanceOverviewView.totalAssetsCard v3 英雄卡玻璃光澤規格；
//       補齊全 App 六張英雄卡中此張缺少的一層光澤（與 FixedExpenseView 同步補齊）。
//   14. 補入第三顆散景裝飾圓（中右 55pt，white.opacity(0.05)），
//       對齊 IncomeView.summaryHeader 三圓規格（右上主圓 + 左下次圓 + 中右微光），
//       讓色彩層次與其他英雄卡對齊。
// [2026-07 v5] 本次美化方向（monthSummaryHeader 大字金額防截斷）：
//   15. 「本月變動支出」32pt 大字金額補上 .lineLimit(1) + .minimumScaleFactor(0.5)，
//       對齊 IncomeView.summaryHeader / Finance/AddStockView / Finance/RealEstateView
//       等姊妹英雄卡既有的大字防截斷規格；金額位數很多（例如萬元以上）時自動縮小字級，
//       避免在小螢幕裝置上被裁切，且縮放下限仍維持可辨識大小（同步補齊 FixedExpenseView）。

struct VariableExpenseView: View {
    @EnvironmentObject var store: ExpenseStore
    @EnvironmentObject var financeStore: FinanceStore
    @EnvironmentObject var lifeStore: LifeStore
    @State private var showingAddSheet = false
    @State private var selectedCategory: VariableCategory?
    @State private var expenseToEdit: Expense?
    /// 點列先開詳情卡片（FinanceItemCard 模組）；編輯是卡片右上的動作
    @State private var previewExpense: Expense?
    /// [v25.678] 點金額開的小框是哪一筆（nil＝沒開；ExpenseAmountPopover）
    @State private var amountEditId: UUID?
    @State private var visibleWeeks = 1
    @State private var searchText: String = ""
    @State private var listRowsAppeared = false
    /// [v25.526] 最上面的看板（天空＋市集）。放在 .task(id: store.modifyID) 裡算
    @State private var board = VariableBoardData()
    /// [v25.634] 誰還欠我入口（只有還沒還的總額大於 0 才出現）。跟看板一樣在 .task(id: store.modifyID) 裡算
    @State private var owed = SplitOwedSummary()
    @State private var owedSheet: SplitSheetToken? = nil
    /// [v25.713] 最上面的「充電中」：點了補上結束的那一筆、要〔不記這次充電〕的那一筆（EVChargingSessions.swift）
    @ObservedObject private var charging = EVChargingStore.shared
    @State private var finishingCharge: EVChargingSession?
    @State private var discardingCharge: EVChargingSession?
    @State private var debouncedSearchText: String = ""
    @State private var searchDebounceTask: Task<Void, Never>?
    @State private var cachedFilteredExpenses: [Expense] = []
    /// [v25.524] 緊湊模式（三頁共用一個開關）
    @AppStorage(MoneyItemCard.compactKey) private var compact = false
    /// [v25.524] 總覽的分類明信片點進來：切到這一頁並只看那一類（讀到就清掉）
    @AppStorage(VariableExpenseView.filterRequestKey) private var filterRequest = ""

    static let filterRequestKey = "variable_filter_request"

    /// 卡面左上的時間
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let groupDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M月d日 EEEE"
        f.locale = Locale(identifier: "zh_TW")
        return f
    }()

    /// 分組 key 專用（含年份，"yyyy-MM-dd"），對齊 IncomeView 同型修復：groupDateFormatter 沒有
    /// 年份，跨年資料若同月同日同星期幾會被 Dictionary 分組誤合併成同一個 Section。
    private static let groupKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "zh_TW")
        return f
    }()

    private static let currencyFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "TWD"
        f.currencySymbol = "NT$"
        f.maximumFractionDigits = 0
        return f
    }()

    var filteredExpenses: [Expense] { cachedFilteredExpenses }

    private func buildFilteredExpenses() -> [Expense] {
        var list = store.variableExpenses
        if let category = selectedCategory {
            list = list.filter { $0.variableCategory == category }
        }
        let q = debouncedSearchText.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            // [v25.616] 搜尋也比對列上的字（「汽車 - 罰款」）
            let kinds = ExpenseKindStore.shared.index
            list = list.filter { exp in
                exp.title.lowercased().contains(q)
                    || exp.note.lowercased().contains(q)
                    || exp.categoryName.lowercased().contains(q)
                    || exp.displayCategoryName(kinds: kinds).lowercased().contains(q)
                    || (exp.placeAddress?.lowercased().contains(q) ?? false)
                    || (exp.placeName?.lowercased().contains(q) ?? false)
                    || (exp.diningMember?.lowercased().contains(q) ?? false)
                    || (exp.socialRecipient?.lowercased().contains(q) ?? false)
                    || (exp.taxSavingSubCategory?.rawValue.lowercased().contains(q) ?? false)
                    || (exp.socialSubCategory?.rawValue.lowercased().contains(q) ?? false)
            }
        }
        return list
    }

    var body: some View {
        NavigationStack {
            AnyView(List {
                // [v25.713] 充電中（插槍時先記的電費，還不算支出）：點一下補結束 %、度數、金額
                if !charging.sessions.isEmpty {
                    Section {
                        EVChargingCards(style: .row, onOpen: { finishingCharge = $0 },
                                        onDiscard: { discardingCharge = $0 })
                    }
                }
                Section {
                    // [v25.526] 英雄卡（三格 KPI＋雙軌進度條＋超支小字）換成看板：天空＋市集
                    // （一家店一個分類，店面寬＝這個月那一類花多少），見 MoneyBoards.swift
                    VariableBoard(data: board)
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 4)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    // [v25.634] 有分帳的飯只算自己那份：這個月扣了多少（G4 在 VariableBoardData.build 算；沒扣＝nil 不顯示）
                    if let note = board.splitNote {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 6)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
                // [v25.634] 誰還欠我（看板和分類中間；只有欠款時出現）
                if owed.showsEntry {
                    Section {
                        OwedEntryRow(summary: owed, onTap: { owedSheet = SplitSheetToken() })
                    }
                }
                Section {
                    categoryFilter
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                let expenses = filteredExpenses
                if expenses.isEmpty {
                    Section {
                        emptyStateView
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                } else {
                    expenseListSectionsFor(expenses)
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            // onAppear/onDisappear 掛在 List 本身（而非 expenseListSectionsFor 內每個日期分組的
            // ForEach）：List 延遲載入各 Section，掛在 ForEach 上等同掛在每組各自的子視圖上，
            // 捲動使某組進出可視範圍就各自觸發一次，所有列共用的 listRowsAppeared 旗標會被
            // 反覆重置，導致可視列表捲動時無謂淡出又重播進場動畫。改掛在 List 本身，
            // 比照 FamilyView 既有寫法，確保只在畫面進出時各觸發一次。
            .onAppear {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.82).delay(0.05)) {
                    listRowsAppeared = true
                }
            }
            .onDisappear {
                listRowsAppeared = false
            })
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("變動支出")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    MoneyCompactToggle(compact: $compact)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.green)
                    }
                }
            }
            .onAppear { applyFilterRequest() }
            .onChange(of: filterRequest) { _, _ in applyFilterRequest() }
            .sheet(isPresented: $showingAddSheet) {
                AddExpenseView(expenseType: .variable)
                    .appStores()
            }
            .sheet(item: $expenseToEdit) { expense in
                AddExpenseView(expenseType: .variable, editingExpense: expense)
                    .appStores()
            }
            // [v25.634] 詳情卡＋誰還欠我兩個 sheet 收成一個修飾器（body 25.633 是 19 層，多掛一個 .sheet 會變 20）
            // [v25.713] 充電中補上結束、〔不記這次充電〕也收在這一個修飾器裡（不多一層）
            .modifier(VariableCardSheets(previewExpense: $previewExpense, owedSheet: $owedSheet,
                                         finishingCharge: $finishingCharge, discardingCharge: $discardingCharge))
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "搜尋名稱 / 備註 / 分類 / 地點"
            )
            .onChange(of: searchText) { _, newValue in
                searchDebounceTask?.cancel()
                searchDebounceTask = Task {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    guard !Task.isCancelled else { return }
                    debouncedSearchText = newValue
                }
            }
            .onDisappear { searchDebounceTask?.cancel() }
            .task(id: store.modifyID) {
                // .task 每次出現都會重跑（切回這頁、跨過午夜再打開），日期相關的數字跟著更新
                board = VariableBoardData.build(store: store)
                owed = ExpenseSplitStore.shared.index.owedSummary(expenses: store.expenses, now: Date(), calendar: .current)
            }
            .task(id: "\(store.modifyID)-\(selectedCategory?.rawValue ?? "")-\(debouncedSearchText)") {
                cachedFilteredExpenses = buildFilteredExpenses()
                // [v25.678] 開著小框的那一筆不在清單裡了：開關清掉（那一列回來時小框才不會自己跳出來）
                if let id = amountEditId, !cachedFilteredExpenses.contains(where: { $0.id == id }) {
                    amountEditId = nil
                }
            }
        }
    }

    /// 總覽的分類明信片點進來：套上那一類的篩選，然後把請求清掉（下次手動切回來不會又被篩）
    private func applyFilterRequest() {
        guard !filterRequest.isEmpty else { return }
        if let c = VariableCategory(rawValue: filterRequest) {
            selectedCategory = c
        }
        filterRequest = ""
    }

    // MARK: - 分類篩選

    private var categoryFilter: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(title: "全部", isSelected: selectedCategory == nil) {
                    selectedCategory = nil
                }

                ForEach(VariableCategory.allCases) { category in
                    FilterChip(
                        title: category.rawValue,
                        icon: category.icon,
                        isSelected: selectedCategory == category
                    ) {
                        selectedCategory = category
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
        }
        .background(Color(.systemBackground))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [Color(.separator).opacity(0.22), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: 1)
        }
    }

    // MARK: - 空狀態

    @State private var emptyIconPulse = false
    @State private var emptyPulseTask: Task<Void, Never>?

    private var emptyStateView: some View {
        let isSearching = !searchText.trimmingCharacters(in: .whitespaces).isEmpty
        let accent = Color(red: 1.00, green: 0.62, blue: 0.22)
        return VStack(spacing: 24) {
            ZStack {
                if !isSearching {
                    // 外層脈衝光環
                    Circle()
                        .stroke(accent.opacity(emptyIconPulse ? 0 : 0.25), lineWidth: 1.5)
                        .frame(width: 108, height: 108)
                        .scaleEffect(emptyIconPulse ? 1.35 : 1.0)
                        .animation(
                            .easeOut(duration: 2.0).repeatForever(autoreverses: false),
                            value: emptyIconPulse
                        )
                    // 內層脈衝光環（延遲 0.3s，製造波紋層次）
                    Circle()
                        .stroke(accent.opacity(emptyIconPulse ? 0 : 0.13), lineWidth: 1)
                        .frame(width: 108, height: 108)
                        .scaleEffect(emptyIconPulse ? 1.62 : 1.0)
                        .animation(
                            .easeOut(duration: 2.0).delay(0.3).repeatForever(autoreverses: false),
                            value: emptyIconPulse
                        )
                }
                // 主圓圈（漸層底 + 細邊框）
                Circle()
                    .fill(
                        LinearGradient(
                            colors: isSearching
                                ? [Color(.systemFill), Color(.secondarySystemFill)]
                                : [accent.opacity(0.15), accent.opacity(0.06)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 88, height: 88)
                    .overlay(
                        Circle()
                            .stroke(
                                isSearching ? Color.clear : accent.opacity(0.22),
                                lineWidth: 1.2
                            )
                    )
                Image(systemName: isSearching ? "magnifyingglass" : "bag")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(isSearching ? .secondary : accent.opacity(0.72))
            }
            .onAppear {
                emptyIconPulse = false
                emptyPulseTask?.cancel()
                if !isSearching {
                    emptyPulseTask = Task {
                        try? await Task.sleep(nanoseconds: 300_000_000)
                        guard !Task.isCancelled else { return }
                        emptyIconPulse = true
                    }
                }
            }
            // [除錯] isSearching 只是本地計算值，不會改變外層 ZStack 的身分，
            // 單靠 onAppear/onDisappear 不會在搜尋文字變化時重觸發；空清單時
            // 搜尋一次再清空會讓脈衝動畫永久停止（對齊 FoodMapView.emptyOverlay 的既有修法）。
            .onChange(of: isSearching) { _, searching in
                emptyPulseTask?.cancel()
                emptyIconPulse = false
                if !searching {
                    emptyPulseTask = Task {
                        try? await Task.sleep(nanoseconds: 300_000_000)
                        guard !Task.isCancelled else { return }
                        emptyIconPulse = true
                    }
                }
            }
            .onDisappear {
                emptyPulseTask?.cancel()
            }

            VStack(spacing: 10) {
                Text(isSearching ? "找不到符合的支出" : "尚無變動支出紀錄")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary.opacity(0.75))
                Text(isSearching ? "換個關鍵字試試" : "變動支出包含日常消費、飲食、\n娛樂、購物等非固定費用")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
            }

            if !isSearching {
                Button {
                    showingAddSheet = true
                } label: {
                    Label("新增第一筆支出", systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 12)
                        .background(
                            LinearGradient(
                                colors: [accent, Color(red: 0.86, green: 0.36, blue: 0.06)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .clipShape(Capsule())
                        .shadow(color: Color(red: 0.86, green: 0.36, blue: 0.06).opacity(0.35), radius: 10, y: 5)
                }
                .buttonStyle(.plain)
            }

        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
    }

    // MARK: - 支出列表（List sections，包在外層的 List 內）

    @ViewBuilder
    private func expenseListSectionsFor(_ expenses: [Expense]) -> some View {
        let allGroups = groupedByDate(expenses)
        let isSearching = !searchText.trimmingCharacters(in: .whitespaces).isEmpty
        let cutoff = Calendar.current.date(byAdding: .day, value: -7 * visibleWeeks, to: Date()) ?? Date()
        // 搜尋時不限制週數，顯示所有符合的結果
        let visibleGroups = isSearching ? allGroups : allGroups.filter { group in
            guard let d = group.value.first?.date else { return false }
            return d >= cutoff
        }
        let hiddenGroups: [(key: String, value: [Expense])] = isSearching ? [] : allGroups.filter { group in
            guard let d = group.value.first?.date else { return true }
            return d < cutoff
        }
        let hiddenCount = hiddenGroups.reduce(0) { $0 + $1.value.count }

        // [v25.524] 每一筆改成交易卡（MoneyItemCard），日期標頭改成日曆式（MoneyDayHeader）
        let ctx = MoneyItemContext(lifeStore: lifeStore, store: store)

        ForEach(Array(visibleGroups.enumerated()), id: \.element.key) { groupIdx, group in
            let expenses = group.value
            let dayDate = expenses.first?.date ?? Date()
            Section(header: MoneyDayHeader(date: dayDate, count: expenses.count,
                                           total: formatCurrency(expenses.reduce(0.0) { $0 + $1.amount }))) {
                ForEach(Array(expenses.enumerated()), id: \.element.id) { rowIdx, expense in
                    MoneyItemCard(item: rowItem(expense, ctx: ctx,
                                                badge: Self.timeFormatter.string(from: expense.date)),
                                  compact: compact,
                                  amountTap: amountTap(for: expense))
                        .listRowInsets(EdgeInsets(top: compact ? 4 : 6, leading: 16,
                                                  bottom: compact ? 4 : 6, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .contentShape(Rectangle())
                        .onTapGesture { previewExpense = expense }
                        // [v25.678] VoiceOver：卡片整張是一個元素（金額那顆膠囊點不到），改金額放在動作裡
                        .accessibilityAction(named: Text("改金額")) { amountEditId = expense.id }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                if let idx = expenses.firstIndex(where: { $0.id == expense.id }) {
                                    deleteWithSync(offsets: IndexSet(integer: idx), from: expenses)
                                }
                            } label: { Label("刪除", systemImage: "trash") }

                            Button {
                                duplicateExpense(expense)
                            } label: { Label("複製", systemImage: "doc.on.doc") }
                            .tint(.blue)
                        }
                        .opacity(listRowsAppeared ? 1 : 0)
                        .offset(y: listRowsAppeared ? 0 : 12)
                        .animation(
                            .spring(response: 0.44, dampingFraction: 0.82)
                                .delay(0.04 * Double(min(groupIdx * 3 + rowIdx, 14))),
                            value: listRowsAppeared
                        )
                }
            }
        }

        if hiddenCount > 0 {
            Section {
                Button {
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
                        visibleWeeks += 1
                    }
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(Color.green.opacity(0.12))
                                .frame(width: 36, height: 36)
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(.green)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("展開更早一週")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                            Text("還有 \(hiddenCount) 筆隱藏中")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(hiddenCount)")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.green.opacity(0.12))
                            .foregroundStyle(.green)
                            .clipShape(Capsule())
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.green)
                    }
                    .padding(.vertical, 2)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// 刪除變動支出時同步刪除理財連結項目
    private func deleteWithSync(offsets: IndexSet, from list: [Expense]) {
        for index in offsets {
            let expense = list[index]
            // 同步刪除房地產底下連到這筆的項目。[v25.530] 以前只清變動支出和水電，
            // 刪掉「房屋價金」那筆時 paidItems 留下孤兒，還繼續算進已支出和總額；
            // 保險、附屬資產也一樣，比照 FixedExpenseView 五個陣列都清。
            if let reId = expense.linkedRealEstateId,
               var re = financeStore.realEstates.first(where: { $0.id == reId }) {
                re.paidItems.removeAll { $0.linkedExpenseId == expense.id }
                re.variableExpenses.removeAll { $0.linkedExpenseId == expense.id }
                re.insuranceItems.removeAll { $0.linkedExpenseId == expense.id }
                re.propertyAssets.removeAll { $0.linkedExpenseId == expense.id }
                // [v25.530] 水電繳費的收據照片存在 UtilityPhotos，跟支出照片是兩份；紀錄拿掉前先刪，不然變孤兒檔
                for up in re.utilityPayments where up.linkedExpenseId == expense.id {
                    up.photoFileNames.forEach { UtilityPayment.deletePhoto($0) }
                }
                re.utilityPayments.removeAll { $0.linkedExpenseId == expense.id }
                financeStore.update(re)
            }
            // 同步解除股票連結（僅在該股票確實連結的是這筆被刪除的支出時才解除，
            // 避免複製支出產生的重複 linkedStockId 誤刪原始支出的連結）
            if let stockId = expense.linkedStockId,
               var stock = financeStore.stocks.first(where: { $0.id == stockId }),
               stock.linkedExpenseId == expense.id {
                stock.linkedExpenseId = nil
                financeStore.update(stock)
            }
            // 同步刪除銀行扣款記錄
            if let bankId = expense.linkedBankMilestoneId,
               var ms = lifeStore.milestones.first(where: { $0.id == bankId }) {
                ms.bankDeposits?.removeAll { $0.linkedExpenseId == expense.id }
                lifeStore.update(ms)
            }
        }
        // [v25.538] 車子身上指到這些支出的鏡像由 store.delete 一起清（VehicleMirrors：每台車的定期、變動都看）。
        // 以前在上面迴圈只清 linkedVehicleId 那台的變動清單，改連過別台車留下的鏡像會變孤兒、繼續算進那台車。
        store.delete(at: offsets, from: list)
    }

    /// 複製支出：全部欄位複製，日期改為現在
    private func duplicateExpense(_ expense: Expense) {
        // [v25.538] 「只刪車子，記帳留著」之後 linkedVehicleId 會清掉、子分類留著，那種也算汽車支出
        let isVehicleExpense = expense.linkedVehicleId != nil || expense.vehicleExpenseCategory != nil
        let title: String = isVehicleExpense ? Self.vehicleCopyTitle(expense.title) : expense.title
        var copy = Expense(
            id: UUID(),
            title: title,
            amount: expense.amount,
            date: Date(),
            expenseType: expense.expenseType,
            variableCategory: expense.variableCategory,
            fixedCategory: expense.fixedCategory,
            recurrence: expense.recurrence,
            insuranceSubCategory: expense.insuranceSubCategory,
            loanSubCategory: expense.loanSubCategory,
            linkedInsuranceId: expense.linkedInsuranceId,
            linkedStockId: expense.linkedStockId,
            linkedRealEstateId: expense.linkedRealEstateId,
            linkedVehicleId: expense.linkedVehicleId,
            vehicleExpenseCategory: expense.vehicleExpenseCategory,
            realEstateExpenseCategory: expense.realEstateExpenseCategory,
            taxSavingSubCategory: expense.taxSavingSubCategory,
            socialSubCategory: expense.socialSubCategory,
            socialRecipient: expense.socialRecipient,
            taxDeductibleOverride: expense.taxDeductibleOverride,
            note: expense.note,
            currencyCode: expense.currencyCode,
            diningMember: expense.diningMember,
            linkedBankMilestoneId: expense.linkedBankMilestoneId,
            linkedBankCurrency: expense.linkedBankCurrency,
            linkedCreditCardMilestoneId: expense.linkedCreditCardMilestoneId,
            placeName: expense.placeName,
            placeAddress: expense.placeAddress,
            placeLatitude: expense.placeLatitude,
            placeLongitude: expense.placeLongitude
        )
        // [v25.538] 汽車支出的複本：車子、分類照上面帶，度數也帶（複製多半是同一種充電，量不同再改）；
        // 里程錶和起訖電量不帶（ev 欄位不在 init 裡，本來就是空的），不然兩筆同里程會算出 0 公里的區間。
        // 不用補車子身上的鏡像：v25.539 起卡片讀記帳的 linkedVehicleId。
        copy.evKwh = expense.evKwh
        // [v25.539] 公升數跟度數一樣帶（同一家加油站加滿，量通常差不多，不同再改）；里程錶照舊不帶
        copy.fuelLiters = expense.fuelLiters
        // [v25.634] 分帳不複製（新的那筆照全額算；名字照舊帶在 diningMember）
        store.add(copy)
        // [v25.616] 複製帶細項（原本那筆有細項才寫；推的不寫）
        ExpenseKindStore.shared.recordCopy(from: expense, to: copy)
        writeDuplicateWithdrawal(for: copy)
    }

    /// [v25.678] 列上的金額：點了在金額上跳出小框直接改（ExpenseAmountPopover）。
    /// isOpen 抄當下的值給卡片比（MoneyItemCard 的 ==），開關時那張卡才會重畫
    private func amountTap(for expense: Expense) -> MoneyAmountTap {
        let id = expense.id
        return MoneyAmountTap(
            isOpen: amountEditId == id,
            isPresented: Binding(
                get: { amountEditId == id },
                set: { open in
                    if open {
                        amountEditId = id
                    } else if amountEditId == id {
                        amountEditId = nil
                    }
                }),
            popover: {
                ExpenseAmountPopover(expense: expense, onFullEdit: { e in openFullEditor(e) })
                    // 那一列不見了（搜尋把它篩掉、別台把它改到別天或刪掉）時，小框跟著收、但系統不會把開關寫回 false：
                    // 這裡補清，不然那一列回來時小框會自己再跳出來。只清自己那一筆（別的小框已經開了就不動）
                    .onDisappear {
                        if amountEditId == id { amountEditId = nil }
                    }
                    .appStores()
            })
    }

    /// [v25.678] 小框的〔完整編輯〕：先收小框，等它收完（0.6 秒）才開編輯頁。
    /// popover 收起來的同時開 sheet 會被吃掉（iOS 26 前一個 presentation 還沒收完）；開的是 store 裡最新的那筆
    /// 這 0.6 秒裡又開了別的（另一個小框、詳情卡、新增、誰還欠我）就不開：iOS 26 會把疊上去的那個吃掉，
    /// expenseToEdit 卻留著，之後在不對的時候跳出來（同 LifeFinanceView.reopenAfterSheet 的做法）
    private func openFullEditor(_ e: Expense) {
        amountEditId = nil
        let id = e.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard amountEditId == nil, previewExpense == nil, expenseToEdit == nil,
                  !showingAddSheet, owedSheet == nil,
                  let latest = store.expenses.first(where: { $0.id == id }) else { return }
            expenseToEdit = latest
        }
    }

    /// [v25.616] 列上的卡：分類字換成有細項的說法（「汽車 - 罰款」；沒細項照 categoryName）
    private func rowItem(_ e: Expense, ctx: MoneyItemContext, badge: String?) -> MoneyItem {
        var item = MoneyItem.expense(e, ctx: ctx, badge: badge)
        item.category = e.displayCategoryName(kinds: ExpenseKindStore.shared.index)
        return item
    }

    /// [v25.562] 複製出來的支出也要從銀行扣（以前只寫記帳，銀行少扣一次）。比照複製收入（IncomeView.duplicateIncome）：
    /// 刷卡（用卡費彙總）、週期固定支出（逐期展開）、連到自己有交割帳戶的股票（銀行只看股票的交割紀錄）都不寫單筆；
    /// 其他有連銀行的寫一筆扣款，金額走 FinanceRates.bankAmount（扣外幣子帳戶要換匯，跟記帳頁同一支）。
    private func writeDuplicateWithdrawal(for copy: Expense) {
        guard copy.linkedCreditCardMilestoneId == nil else { return }
        if copy.expenseType == .fixed, copy.recurrence != nil { return }
        if let sid = copy.linkedStockId,
           financeStore.stocks.first(where: { $0.id == sid })?.hasOwnSettlementAccount == true { return }
        guard let bankId = copy.linkedBankMilestoneId,
              var ms = lifeStore.milestones.first(where: { $0.id == bankId }) else { return }
        let withdrawal = FinanceRates(store).bankAmount(of: copy, ntd: store.ntdValue(of: copy))
        var list = ms.bankDeposits ?? []
        list.append(BankDeposit(
            id: UUID(), date: copy.date, amount: withdrawal.amount,
            currencyCode: withdrawal.code,
            isWithdrawal: true, linkedExpenseId: copy.id
        ))
        ms.bankDeposits = list
        lifeStore.update(ms)
    }

    /// [v25.538] 舊的自動標題「項目 3：Model 3-加油」複製時去掉「項目 N：」（刪掉中間一筆就會重號，新的記帳也不再加編號），
    /// 剩「Model 3-加油」；你自己取的名字照抄。
    private static func vehicleCopyTitle(_ title: String) -> String {
        guard let r = title.range(of: "^項目\\s*[0-9]+\\s*[：:]\\s*", options: .regularExpression) else { return title }
        let rest = String(title[r.upperBound...])
        return rest.isEmpty ? title : rest
    }

    // MARK: - 依日期分組

    private func groupedByDate(_ expenses: [Expense]) -> [(key: String, value: [Expense])] {
        let grouped = Dictionary(grouping: expenses) { expense in
            Self.groupKeyFormatter.string(from: expense.date)
        }

        return grouped.sorted { pair1, pair2 in
            guard let date1 = pair1.value.first?.date,
                  let date2 = pair2.value.first?.date else { return false }
            return date1 > date2
        }
    }

    private func formatCurrency(_ value: Double) -> String {
        value.ntdWanString
    }
}

// MARK: - 詳情卡、誰還欠我（v25.634）

/// 點列開詳情卡（原本掛在 body 上那個 sheet 搬進來，內容一字沒改）＋誰還欠我清單（點一頓開詳情卡）
fileprivate struct VariableCardSheets: ViewModifier {
    @Binding var previewExpense: Expense?
    @Binding var owedSheet: SplitSheetToken?
    @Binding var finishingCharge: EVChargingSession?
    @Binding var discardingCharge: EVChargingSession?

    func body(content: Content) -> some View {
        content
            .sheet(item: $previewExpense) { expense in
                FinanceItemCard(target: .variableExpense(expense.id))
                    .appStores()
            }
            .sheet(item: $owedSheet) { _ in
                OwedListView(opensCards: true)
                    .appStores()
            }
            .modifier(EVChargingSheets(finishing: $finishingCharge, discarding: $discardingCharge))
    }
}

// MARK: - 誰還欠我入口（v25.634）

/// 變動支出頁「誰還欠我　2 人・NT$750 ›」；有一筆超過 30 天時下一行橘字「有 1 筆等了 35 天」
fileprivate struct OwedEntryRow: View {
    let summary: SplitOwedSummary
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                Image(systemName: "person.2.fill")
                    .font(.subheadline)
                    .foregroundStyle(.orange)
                OwedEntryTitle(late: ExpenseSplitText.owedLate(summary))
                Spacer(minLength: 8)
                Text(ExpenseSplitText.owedEntryValue(summary))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
    }
}

fileprivate struct OwedEntryTitle: View {
    let late: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(ExpenseSplitText.owedTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            if let l = late {
                Text(l)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }
}

// MARK: - 篩選標籤

struct FilterChip: View {
    let title: String
    var icon: String?
    let isSelected: Bool
    /// 選中狀態的背景色；預設 .green，可傳入分類特有色彩（如 CareerView 的子分類色）
    var tint: Color = .green
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .font(.caption)
                }
                Text(title)
                    .font(.caption.weight(isSelected ? .semibold : .regular))
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(isSelected ? tint : Color(.secondarySystemFill))
            .foregroundStyle(isSelected ? .white : .primary)
            .clipShape(Capsule())
            .shadow(
                color: isSelected ? tint.opacity(0.30) : .clear,
                radius: 6, x: 0, y: 3
            )
        }
        .buttonStyle(.plain)
        .scaleEffect(isSelected ? 1.04 : 1.0)
        .animation(.spring(response: 0.26, dampingFraction: 0.72), value: isSelected)
    }
}

#Preview {
    VariableExpenseView()
        .environmentObject(ExpenseStore())
}
