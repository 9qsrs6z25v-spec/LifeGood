import Foundation
import SwiftUI

class ExpenseStore: ObservableObject {
    @Published var expenses: [Expense] = [] {
        didSet { if !isLoading { save() } }
    }
    @Published var incomes: [Income] = [] {
        didSet { if !isLoading { save() } }
    }
    @Published var currencyRates: [CurrencyRate] = [] {
        didSet { if !isLoading { saveCurrencyRates() } }
    }
    /// 每次 save() 或 cloud reload 後都更新，供 ChartView 偵測內容異動（含支出金額/分類/日期編輯）
    @Published private(set) var modifyID: UUID = UUID()

    private let saveKey = "lifegood_expenses"
    private let incomeKey = "lifegood_incomes"
    private let currencyRatesKey = "lifegood_currency_rates"
    private var isLoading = false
    /// [v25.669] 這份是在資料檔鎖著的時候建出來的（手機重開機、還沒解鎖就被叫醒；DataGuard）：解鎖重讀之前一律不存
    private(set) var loadedWhileLocked = false
    /// [v25.669] 上次讀進來、存下去時支出＋收入一共幾筆（「整份突然變成 0 筆」的存檔就擋：save()）
    private var persistedItemCount = 0
    /// [v25.669] 清除所有資料、取代匯入、復原快照：這段期間整份變空是使用者要的，不擋
    private var allowEmptySave = false
    private let saveQueue = DispatchQueue(label: "com.lifegood.expensestore.save", qos: .utility)
    /// 記錄每個 key 上次成功套用到 @Published 屬性的原始 Data，供 load() 判斷是否真的有變更，
    /// 避免雲端這輪只改了其中一個 key 時，其餘資料仍用「完全相同」的內容重新賦值造成無謂重繪。
    private var lastLoadedRawData: [String: Data] = [:]

    init() {
        // [v25.669] 資料檔鎖著（手機重開機還沒解鎖）：讀到的全是空的，先記下來、不補、不合併、不存；解鎖後重讀
        loadedWhileLocked = DataGuard.defaultsLocked
        if loadedWhileLocked { DataGuard.noteLockedLoad() }
        load()
        if !loadedWhileLocked { runLoadRepairs() }
        #if DEBUG
        let ledgerGolden = LedgerMergeGolden.run()
        print("LedgerMerge 自我檢查 \(ledgerGolden.passed)/\(ledgerGolden.total) 通過")
        if !ledgerGolden.allPassed {
            assertionFailure("LedgerMerge 黃金案例失敗：\(ledgerGolden.failures.prefix(5))")
        }
        #endif
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(reloadFromCloud),
            name: .cloudSyncDidPullChanges,
            object: nil
        )
        // [v25.615] 細項（地價稅、罰款…）存在另一個鍵（ExpenseKinds.swift）：那一包變了（自己存、iCloud 合併、備份）只跳 modifyID，
        // 用 modifyID 當 task key／onChange 的畫面（房屋卡、固定支出頁…）就會重算。不指派 expenses、不存、不推
        _ = ExpenseKindStore.shared
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(kindBookChanged(_:)),
            name: .expenseKindsDidChange,
            object: nil
        )
        // [v25.634] 分帳（我請／要還我）存在另一個鍵（ExpenseSplits.swift）：那一包變了只跳 modifyID（統計、列上的膠囊重算）。
        // 不指派 expenses、不存、不推
        _ = ExpenseSplitStore.shared
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(splitBookChanged(_:)),
            name: .expenseSplitsDidChange,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// [v25.347] 一次性補算：貸款類固定支出依「貸款年限」推出最後一期扣款日。
    ///
    /// 在這之前，固定支出沒有結束日，展開迴圈一律跑到「今天」——所以繳清多年的房貸／車貸
    /// 仍然每個月從銀行餘額扣款、每個月計入月固定支出，而且過去的歷史曲線也是錯的。
    /// 這裡只補「有填年限、且還沒有結束日」的貸款；已經填過結束日的完全不動，
    /// 使用者之後也可以在編輯頁自行修改（提前清償、轉貸都可能與推算不同）。
    private func backfillLoanEndDates() {
        var updated = expenses
        var changed = false
        for i in updated.indices {
            let e = updated[i]
            guard e.expenseType == .fixed, e.recurrence != nil,
                  e.fixedCategory == .loan, e.endDate == nil,
                  let suggested = e.suggestedEndDate else { continue }
            updated[i].endDate = suggested
            // 只有「推算的最後一期已經過去」才敢標成繳清；還在繳的留白，
            // 避免把進行中的貸款寫成已繳清。
            if suggested < Date() { updated[i].endReason = .paidOff }
            changed = true
        }
        guard changed else { return }
        // 一次寫回再存一次檔：直接在迴圈裡改 expenses[i] 會讓 didSet 每筆都觸發 save()
        isLoading = true
        expenses = updated
        isLoading = false
        save()
    }

    /// 讀進來之後：補貸款結束日、把上次留下來還沒合併的雲端收支併進來（init 一次；鎖著時建出來的那份等解鎖重讀之後才做）
    private func runLoadRepairs() {
        backfillLoanEndDates()
        // [v25.640 mac1] 上次 App 被關掉時留下、還沒合併的雲端收支（inbox）：先合併、再讀一次（judge_mac §O4-1-8；sim: NewDevice.restart）
        if LedgerSyncState.shared.hasInbox(saveKey) || LedgerSyncState.shared.hasInbox(incomeKey) {
            let ledgerExpensesMerged = ledgerMergeInbox(saveKey)
            let ledgerIncomesMerged = ledgerMergeInbox(incomeKey)
            load()
            if ledgerExpensesMerged || ledgerIncomesMerged { save() }
        }
    }

    /// [v25.669] 解鎖了（DataGuard.reloadStoresIfNeeded）：鎖著時建出來的這份重讀一次，再補做上面那些。只做一次
    func reloadIfLoadedLocked() {
        guard loadedWhileLocked, !DataGuard.defaultsLocked else { return }
        loadedWhileLocked = false
        lastLoadedRawData.removeAll()
        if load() { modifyID = UUID() }
        runLoadRepairs()
    }

    /// [v25.669] 排隊中的存檔先寫完（直接改 UserDefaults 之前叫，不然舊的記憶體會蓋回去；主執行緒）
    func flushPendingSaves() {
        saveQueue.sync {}
    }

    /// [v25.669] 這段期間整份變空是使用者要的（取代匯入、復原快照），存檔不擋
    func allowingEmptySave(_ body: () -> Void) {
        let was = allowEmptySave
        allowEmptySave = true
        body()
        allowEmptySave = was
    }

    @objc private func reloadFromCloud(_ note: Notification) {
        // [v25.669] 鎖著時建出來的這份（記憶體是空的）：不合併、不重讀（inbox 留著，解鎖重讀之後 runLoadRepairs 再合併）
        if loadedWhileLocked { return }
        // userInfo["keys"] 是這次雲端拉取實際變更的 key；若有帶入且與本 Store 無關（例如
        // 只有 FinanceStore/LifeStore 的資料變更），就跳過整批重載，避免圖表等畫面無謂重繪。
        // 未帶 keys（例如首次同步覆蓋／合併）維持原本全量重載行為。
        if let keys = note.userInfo?["keys"] as? [String],
           Set(keys).isDisjoint(with: [saveKey, incomeKey, currencyRatesKey]) {
            return
        }
        // [v25.640 mac1] 收支兩個鍵：雲端那份在 inbox，跟 base、記憶體三方合併（judge_mac §O4-1-7）。
        // 沒帶 keys（覆蓋、合併、還原、共享切換）＝整包流程：清掉 base／inbox，照今天整包讀（退回以前的行為）
        // 合併結果跟雲端不一樣的那個鍵，等 load() 把另一個鍵（雲端原 bytes）讀進記憶體之後才 save()：
        // save() 會把兩個陣列一起寫，先存的話另一個鍵會被記憶體裡的舊資料蓋回去
        var ledgerNeedsSave = false
        if let keys = note.userInfo?["keys"] as? [String] {
            for key in [saveKey, incomeKey] where keys.contains(key) {
                if ledgerMergeInbox(key) { ledgerNeedsSave = true }
                CloudKitManager.shared.ledgerResetDefer(key)      // 合併完：延後的原因沒了，次數歸零
            }
        } else {
            LedgerSyncState.shared.clear(saveKey)
            LedgerSyncState.shared.clear(incomeKey)
        }
        // load() 內部已按 key 比對原始 Data，只有真的有變更才回傳 true；
        // 藉此避免這 3 個 key 只有其中一個變更時，其餘未變的資料仍觸發 ChartView 重算。
        if load() {
            modifyID = UUID()
        }
        if ledgerNeedsSave { save() }                       // [v25.640 mac1] 寫 UserDefaults＋pushAll（推送時雲端＝base）
    }

    /// [v25.640 mac1] 主執行緒：inbox（雲端）× base × 記憶體 三方合併（judge_mac §O4-1-7；sim: NewDevice.reload）
    /// 合併結果＝雲端 → UserDefaults 寫雲端原 bytes（跟以前一樣，外面的 load() 讀進來），回 false；
    /// 不一樣 → 指派給陣列（isLoading 期間）、這個鍵先寫進 UserDefaults、鎖住 lastLoadedRawData，回 true：呼叫端在 load() 之後 save()
    ///（寫 UserDefaults＋pushAll；推送時雲端＝base）。不在這裡 save()：另一個鍵的雲端原 bytes 還沒讀進記憶體。
    private func ledgerMergeInbox(_ key: String) -> Bool {
        guard let schema = LedgerMerge.schema(for: key), let remote = LedgerSyncState.shared.inbox(key) else { return false }
        // [v25.669] iCloud 這份把這台有帳的整份清空（或只剩一點點）：三方合併會把它當成「每一筆都被別台刪了」。
        // 先不合併、inbox 留著（收支先不推），問使用者（SyncSafety）。清除、〔我真的刪掉了〕之後：這台為準，
        // iCloud 那份當 base、inbox 清掉，下一輪把這台的推上去。匯入、復原之後：兩邊合在一起（下面 base 當成空的）
        let localNow: Data? = key == saveKey ? (try? JSONEncoder().encode(expenses)) : (try? JSONEncoder().encode(incomes))
        var unionMerge = false
        switch SyncSafety.shared.checkIncoming(key: key, incoming: remote, local: localNow) {
        case .apply:
            break
        case .hold:
            return false
        case .keepLocal:
            LedgerSyncState.shared.setBase(key, remote)
            LedgerSyncState.shared.clearInbox(key, ifEqual: remote)
            CloudKitManager.shared.ledgerResetDefer(key)
            CloudSyncManager.shared.pushAll()
            return false
        case .merge:
            unionMerge = true
        }
        saveQueue.sync {}                                   // 排隊中的舊快照先寫完（記憶體比 UserDefaults 新）
        var base = LedgerSyncState.shared.base(key)
        let local: Data? = key == saveKey ? (try? JSONEncoder().encode(expenses)) : (try? JSONEncoder().encode(incomes))
        // [v25.669] 這台的帳比上次跟 iCloud 對齊時（base）少很多：多半是以前的版本在手機還沒解鎖時把帳清空了，base 還是清空前那份。
        // 照 base 三方合併會把 iCloud 上每一筆都當成「這台刪掉的」→ 兩邊合在一起（base 當成空的，誰都不刪）
        if !unionMerge, let b = SyncSafety.itemCount(base), let l = SyncSafety.itemCount(local), SyncSafety.isDrastic(from: b, to: l) {
            unionMerge = true
        }
        if unionMerge { base = Data("[]".utf8) }
        let merged = local.flatMap { l in LedgerMerge.threeWay(schema, base: base, local: l, remote: remote) }
        // [v25.670] 使用者 12/10：匯入的 34 筆固定支出，一同步就被當成「別台刪掉的」又刪掉。
        // 合併完會一次少掉這台 10 筆以上（別台刪的），或一次刪掉 iCloud 上 10 筆以上（這台刪的）：先不寫、inbox 留著，問使用者（SyncSafety）。
        // 匯入、復原之後（兩邊合在一起）不會少，不用看
        if !unionMerge, let r = merged {
            let localIds: Set<String> = key == saveKey
                ? Set(expenses.map { $0.id.uuidString })
                : Set(incomes.map { $0.id.uuidString })
            let resultIds = Set(r.array.compactMap { ($0 as? [String: Any])?["id"] as? String })
            let lost = localIds.subtracting(resultIds).count
            if lost >= SyncSafety.bulkLimit {
                // 提示寫「只剩 N 筆（少了 lost 筆）」：N＝這台的減掉會被刪的
                SyncSafety.shared.holdMergeDeletion(key: key, direction: .incoming,
                                                    localCount: localIds.count, cloudCount: localIds.count - lost)
                return false
            }
            if r.removed.count >= SyncSafety.bulkLimit {
                SyncSafety.shared.holdMergeDeletion(key: key, direction: .outgoing,
                                                    localCount: localIds.count, cloudCount: SyncSafety.itemCount(remote) ?? 0)
                return false
            }
            SyncSafety.shared.clearMergeHolds(key)
        }
        // 先把 UserDefaults 換成新的那份、再升 base、清 inbox（順序不能反）：CloudKit 佇列上的 modifyKV
        // 看到 inbox 清了、base＝雲端時，UserDefaults 一定已經是新的，才認得出手上那份是合併前讀的舊資料
        guard let r = merged, !r.equalsRemote else {
            UserDefaults.standard.set(remote, forKey: key)    // 跟以前一樣：雲端原 bytes，外面的 load() 讀進來
            LedgerSyncState.shared.setBase(key, remote)
            LedgerSyncState.shared.clearInbox(key, ifEqual: remote)
            return false
        }
        isLoading = true
        if key == saveKey {
            expenses = ledgerDecode([Expense].self, r.data)
        } else {
            incomes = ledgerDecode([Income].self, r.data)
        }
        isLoading = false
        // 只寫這個鍵（saveQueue 剛排乾、主執行緒上不會再排進新的）；兩個陣列一起寫、推送交給呼叫端 load() 之後的 save()
        let ledgerFresh: Data? = key == saveKey ? (try? JSONEncoder().encode(expenses)) : (try? JSONEncoder().encode(incomes))
        if let ledgerFresh { UserDefaults.standard.set(ledgerFresh, forKey: key) }
        lastLoadedRawData[key] = UserDefaults.standard.data(forKey: key)   // 外面的 load() 不准用舊的蓋掉合併結果
        LedgerSyncState.shared.setBase(key, remote)
        LedgerSyncState.shared.clearInbox(key, ifEqual: remote)
        return true
    }

    /// [v25.640 mac1] 合併結果解回陣列：整批 → 失敗再逐筆（FailableDecodable，跳過看不懂的那筆；同 lossyDecodeArray）
    private func ledgerDecode<T: Decodable>(_ type: [T].Type, _ data: Data) -> [T] {
        let decoder = JSONDecoder()
        if let items = try? decoder.decode([T].self, from: data) { return items }
        if let raw = try? decoder.decode([FailableDecodable<T>].self, from: data) {
            return raw.compactMap { $0.value }
        }
        return []
    }

    /// [v25.615] 細項那一包變了：只讓畫面重算（新的 private 函式；不指派 expenses、不 save、不推）
    @objc private func kindBookChanged(_ note: Notification) {
        modifyID = UUID()
    }

    /// [v25.634] 分帳那一包變了：只讓畫面重算（不指派 expenses、不 save、不推）
    @objc private func splitBookChanged(_ note: Notification) {
        modifyID = UUID()
    }

    /// [v25.634] 這筆算你自己的錢（統計一律用這個加，不要直接加 e.amount）：變動支出有分帳＝amount − 要還我（已還、沒還都扣），
    /// 最少 0；沒有分帳、或不是變動支出＝原樣 e.amount（ExpenseSplitIndex.ownAmount；O(1) 查表）
    func ownAmount(_ e: Expense) -> Double {
        ExpenseSplitStore.shared.index.ownAmount(e)
    }

    // MARK: - 支出 CRUD

    func add(_ expense: Expense) {
        expenses.append(expense)
    }

    /// 批次新增多筆支出：只觸發一次 didSet → save() → CloudKit push，
    /// 避免逐筆 add() 造成 N 次序列化與 N 次 CloudKit 推送。
    func addExpenses(_ items: [Expense]) {
        guard !items.isEmpty else { return }
        expenses.append(contentsOf: items)
    }

    func update(_ expense: Expense) {
        if let index = expenses.firstIndex(where: { $0.id == expense.id }) {
            expenses[index] = expense
        }
    }

    func delete(_ expense: Expense) {
        for name in expense.photoFileNames { Expense.deletePhoto(name) }
        expenses.removeAll { $0.id == expense.id }
        // [v25.538] 車子身上指到這筆的鏡像一起清（見 VehicleMirrors）
        VehicleMirrors.removeMirrors(of: [expense.id])
        // [v25.615] 有細項的寫墓碑（另一台還沒同步的舊細項不會長回來）
        ExpenseKindStore.shared.recordDelete(ids: [expense.id])
        // [v25.634] 有分帳的寫墓碑（存摺上已經入帳的還款留著）
        ExpenseSplitStore.shared.recordDelete(ids: [expense.id])
    }

    func delete(at offsets: IndexSet, from list: [Expense]) {
        let validOffsets = offsets.filter { $0 < list.count }
        let idsToDelete = Set(validOffsets.map { list[$0].id })
        for exp in expenses where idsToDelete.contains(exp.id) {
            for name in exp.photoFileNames { Expense.deletePhoto(name) }
        }
        expenses.removeAll { idsToDelete.contains($0.id) }
        VehicleMirrors.removeMirrors(of: idsToDelete)
        // [v25.615] 有細項的寫墓碑
        ExpenseKindStore.shared.recordDelete(ids: idsToDelete)
        // [v25.634] 有分帳的寫墓碑
        ExpenseSplitStore.shared.recordDelete(ids: idsToDelete)
    }

    // MARK: - 收入 CRUD

    func add(_ income: Income) { incomes.append(income) }

    func update(_ income: Income) {
        if let i = incomes.firstIndex(where: { $0.id == income.id }) { incomes[i] = income }
    }

    func deleteIncome(_ income: Income) {
        incomes.removeAll { $0.id == income.id }
    }

    func deleteIncome(at offsets: IndexSet, from list: [Income]) {
        let validOffsets = offsets.filter { $0 < list.count }
        let ids = Set(validOffsets.map { list[$0].id })
        incomes.removeAll { ids.contains($0.id) }
    }

    // MARK: - 收入統計

    var currentMonthIncomes: [Income] {
        let calendar = Calendar.current
        let now = Date()
        return incomes.filter {
            calendar.isDate($0.date, equalTo: now, toGranularity: .month)
        }
    }

    /// 本月收入合計（單次收入 + 週期收入的月等效金額）
    var currentMonthIncomeTotal: Double {
        let calendar = Calendar.current
        let now = Date()

        // 單次收入：只計本月實際紀錄的
        let onceTotal = incomes
            .filter { $0.period == .once && calendar.isDate($0.date, equalTo: now, toGranularity: .month) }
            .reduce(0) { $0 + $1.amount }

        // 週期性收入：建立日期 <= 本月、且尚未結束（固定薪水設有結束日者，結束月後不再計入）的，換算為月金額
        let recurringTotal = incomes
            .filter { $0.period != .once && calendar.startOfDay(for: $0.date) <= calendar.startOfDay(for: now) && $0.isActive(in: now, calendar: calendar) }
            .reduce(0) { $0 + $1.monthlyAmount }

        return onceTotal + recurringTotal
    }

    /// 本月收支餘額
    var currentMonthBalance: Double {
        currentMonthIncomeTotal - currentMonthTotal
    }

    /// 當月是否有實際收入紀錄
    var hasCurrentMonthIncome: Bool { currentMonthIncomeTotal > 0 }

    /// 過去月份收入中位數（用於當月無收入時預估）
    var estimatedMonthlyIncome: Double {
        let calendar = Calendar.current
        let now = Date()

        var monthlyTotals: [Double] = []
        for i in 1...6 {
            guard let monthDate = calendar.date(byAdding: .month, value: -i, to: now) else { continue }
            let total = incomeTotal(for: monthDate)
            if total > 0 { monthlyTotals.append(total) }
        }

        guard !monthlyTotals.isEmpty else { return 0 }
        let sorted = monthlyTotals.sorted()
        let count = sorted.count
        if count % 2 == 0 {
            return (sorted[count / 2 - 1] + sorted[count / 2]) / 2
        }
        return sorted[count / 2]
    }

    // MARK: - 預算基準（v25.522）

    /// 這個月拿來算「錢花了幾成、每天還能花多少」的收入基準。
    ///
    /// ⚠️ 不能直接用「本月已入帳」：月初薪水還沒進來、只有一筆幾百塊的配息入帳時，
    ///    分母就是那幾百塊，比例會變成「本月支出已超出 638%」（使用者實機截圖，
    ///    10/5 一筆 NT$530 配息、薪水 25 號才入帳）。原本只有「本月一筆收入都沒有」
    ///    才改用近 6 個月中位數，只要有一筆就整個換成實際入帳。
    ///    改成取「本月已入帳」與「近 6 個月中位數」較大的那個：薪水進來之後自然就用實際的。
    var budgetBaseIncome: Double {
        max(currentMonthIncomeTotal, estimatedMonthlyIncome)
    }

    /// 預算基準是不是用預估的（本月實際入帳還比近 6 個月中位數少）
    var budgetBaseIsEstimate: Bool {
        estimatedMonthlyIncome > currentMonthIncomeTotal
    }

    /// [v2 小工具] 那一天打開 App 時的「本月收入」：currentMonthIncomeTotal 的指定日版本，
    /// 規則逐字一樣，只是 now 換成 day（WidgetMoneyExtras.nextMonthBoard 算下個月 1–7 號用）。
    /// 原本的 currentMonthIncomeTotal 不改。
    func monthIncomeTotal(asOf day: Date) -> Double {
        let calendar = Calendar.current

        // 單次收入：只計那個月實際紀錄的
        let onceTotal = incomes
            .filter { $0.period == .once && calendar.isDate($0.date, equalTo: day, toGranularity: .month) }
            .reduce(0) { $0 + $1.amount }

        // 週期性收入：建立日期 <= 那一天、且那時還沒結束的，換算為月金額
        let recurringTotal = incomes
            .filter { $0.period != .once && calendar.startOfDay(for: $0.date) <= calendar.startOfDay(for: day) && $0.isActive(in: day, calendar: calendar) }
            .reduce(0) { $0 + $1.monthlyAmount }

        return onceTotal + recurringTotal
    }

    /// [v2 小工具] 那一天的「近 6 個月收入中位數」：estimatedMonthlyIncome 的指定日版本，
    /// 規則逐字一樣，只是 now 換成 day。原本的 estimatedMonthlyIncome 不改。
    func estimatedMonthlyIncome(asOf day: Date) -> Double {
        let calendar = Calendar.current

        var monthlyTotals: [Double] = []
        for i in 1...6 {
            guard let monthDate = calendar.date(byAdding: .month, value: -i, to: day) else { continue }
            let total = incomeTotal(for: monthDate)
            if total > 0 { monthlyTotals.append(total) }
        }

        guard !monthlyTotals.isEmpty else { return 0 }
        let sorted = monthlyTotals.sorted()
        let count = sorted.count
        if count % 2 == 0 {
            return (sorted[count / 2 - 1] + sorted[count / 2]) / 2
        }
        return sorted[count / 2]
    }

    /// 指定月份的固定支出月等值（跟「本月固定支出」同一套規則：週期換算成月、只算當時有效的）
    func fixedMonthlyTotal(for date: Date) -> Double {
        projectedFixedTotal(for: date, period: .monthly, calendar: Calendar.current)
    }

    /// 今年累計收入（每年 1/1 重新起算）：逐月加總今年 1 月至本月的收入合計，
    /// 單次收入計實際發生月份、週期收入依月金額逐月累計（年薪攤 12 個月），
    /// 固定薪水設有結束日者結束月後不再計入（與 incomeTotal(for:) 同一套規則）。
    var yearToDateIncomeTotal: Double {
        let calendar = Calendar.current
        let now = Date()
        let currentMonth = calendar.component(.month, from: now)
        var comps = calendar.dateComponents([.year], from: now)
        comps.day = 1
        var total: Double = 0
        for month in 1...currentMonth {
            comps.month = month
            if let monthDate = calendar.date(from: comps) {
                total += incomeTotal(for: monthDate)
            }
        }
        return total
    }

    /// 計算指定月份的收入合計
    private func incomeTotal(for date: Date) -> Double {
        let calendar = Calendar.current
        guard let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: date)),
              let monthEnd = calendar.date(byAdding: .month, value: 1, to: monthStart) else { return 0 }

        // 週期收入計入上限：過去月份用該月月底（monthEnd）；若查詢月份含今天（本月），
        // 上限改收斂到「明天 00:00」，避免把本月尚未到期（起始日晚於今天）的固定薪水提前算入，
        // 與 currentMonthIncomeTotal 的 startOfDay(date) <= startOfDay(now) 規則保持一致。
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())) ?? monthEnd
        let recurringCutoff = min(monthEnd, tomorrow)

        let onceTotal = incomes
            .filter { $0.period == .once && calendar.isDate($0.date, equalTo: date, toGranularity: .month) }
            .reduce(0) { $0 + $1.amount }

        let recurringTotal = incomes
            .filter { $0.period != .once && $0.date < recurringCutoff && $0.isActive(in: date, calendar: calendar) }
            .reduce(0) { $0 + $1.monthlyAmount }

        return onceTotal + recurringTotal
    }

    // MARK: - 篩選

    var variableExpenses: [Expense] {
        expenses
            .filter { $0.expenseType == .variable }
            .sorted { $0.date > $1.date }
    }

    var fixedExpenses: [Expense] {
        expenses
            .filter { $0.expenseType == .fixed }
            .sorted { $0.date > $1.date }
    }

    // MARK: - 本月統計

    var currentMonthExpenses: [Expense] {
        let calendar = Calendar.current
        let now = Date()
        return expenses.filter {
            calendar.isDate($0.date, equalTo: now, toGranularity: .month)
        }
    }

    var currentMonthVariableTotal: Double {
        currentMonthExpenses
            .filter { $0.expenseType == .variable }
            .reduce(0) { $0 + ownAmount($1) }
    }

    /// 本月固定支出：所有建立日期 <= 本月的固定支出，依週期換算為月金額
    var currentMonthFixedTotal: Double {
        let calendar = Calendar.current
        let now = Date()
        return projectedFixedTotal(for: now, period: .monthly, calendar: calendar)
    }

    var currentMonthTotal: Double {
        currentMonthVariableTotal + currentMonthFixedTotal
    }

    // MARK: - 今日統計

    var todayTotal: Double {
        let calendar = Calendar.current
        let today = Date()

        // 變動支出：只計今天實際紀錄的
        let variableToday = expenses
            .filter { $0.expenseType == .variable && calendar.isDateInToday($0.date) }
            .reduce(0) { $0 + ownAmount($1) }

        // 固定支出：依週期換算每日金額
        let fixedDaily = projectedFixedTotal(for: today, period: .daily, calendar: calendar)

        return variableToday + fixedDaily
    }

    // MARK: - 分類統計

    func variableCategoryTotals(for month: Date? = nil) -> [(category: VariableCategory, amount: Double)] {
        let target = month ?? Date()
        let calendar = Calendar.current
        let filtered = expenses.filter {
            $0.expenseType == .variable &&
            calendar.isDate($0.date, equalTo: target, toGranularity: .month)
        }

        var totals: [VariableCategory: Double] = [:]
        for expense in filtered {
            if let cat = expense.variableCategory {
                totals[cat, default: 0] += ownAmount(expense)
            }
        }

        return totals.map { (category: $0.key, amount: $0.value) }
            .sorted { $0.amount > $1.amount }
    }

    // MARK: - 固定支出週期換算

    /// 將固定支出金額依據週期換算為指定時間區間的等效金額
    /// - Parameters:
    ///   - expense: 固定支出
    ///   - period: 目標時間區間
    /// - Returns: 換算後的金額
    /// 支出的 NT$ 等值金額。儲蓄險的 amount 以「原幣別」存值（未乘匯率，
    /// 見 AddExpenseView.saveExpense），其餘支出（含外幣保費）存的已是換算後 NT$；
    /// 所有 NT$ 加總統計一律經此換算，否則 USD 5,000 會被當成 NT$5,000 加總而嚴重低估。
    /// 找不到對應匯率時退回原值（使用者未設定匯率的舊行為）。
    func ntdValue(of expense: Expense) -> Double {
        let code = expense.currencyCode
        guard expense.fixedCategory == .insurance,
              expense.insuranceSubCategory == .savings,
              code != "NT$", code != "TWD", !code.isEmpty,
              let rate = currencyRates.first(where: { $0.code == code }), rate.rate > 0
        else { return expense.amount }
        return expense.amount * rate.rate
    }

    // MARK: - 金額顯示與合計（v25.466）

    /// 一組支出的台幣合計。
    ///
    /// ⚠️ 直接加 ntdValue 就對了，**不要**按 currencyCode 篩選或排除外幣。
    ///    非儲蓄險的支出存檔時就已經用設定裡的匯率換算成台幣了
    ///    （AddExpenseView：`rawAmount * currencyMultiplier`），currencyCode 只是
    ///    記錄使用者當初輸入的幣別。拿 currencyCode == "NT$" 去篩，會把一筆
    ///    早就換算好的日圓消費當成「外幣、算不進來」整筆丟掉，合計因此少算。
    ///    旅遊的花費合計（v25.424／25.464／25.465）就是踩到這個，v25.466 修正。
    func ntdTotal(_ list: [Expense]) -> Double {
        list.reduce(0) { $0 + ntdValue(of: $1) }
    }

    /// 台幣合計文字。
    ///
    /// [v25.469] 走全 App 共用的 ntdWanString：一萬以上用「萬」、一億以上用「億」
    /// （NT$13.8萬），一萬以下照常寫完整金額。合計是用來「一眼知道量級」的數字，
    /// 完整位數只會把窄欄位擠爆（時間軸的時間欄只有 52pt）。
    /// 逐筆的金額仍然寫完整——那是要核對的數字，不是看量級的。
    func ntdTotalText(_ list: [Expense]) -> String {
        ntdTotal(list).ntdWanString
    }

    /// 單筆支出的顯示金額文字：外幣顯示使用者當初輸入的原幣金額（例「JPY 3,000」），
    /// 台幣顯示「NT$1,200」。
    ///
    /// 外幣要把存檔的台幣等值**除回去**才是當初輸入的數字——與
    /// VariableExpenseView.formattedAmount 同一套規則。集中在這裡，
    /// 免得每個要列支出的頁面各長一份、各錯一次。
    func displayAmountText(_ e: Expense) -> String {
        let code = e.currencyCode
        let isSavingsIns = e.fixedCategory == .insurance && e.insuranceSubCategory == .savings
        guard !isSavingsIns, code != "NT$", code != "TWD", !code.isEmpty else {
            let amount = Self.plainDecimal.string(from: NSNumber(value: e.amount)) ?? "\(Int(e.amount))"
            return (isSavingsIns && code != "NT$" && !code.isEmpty ? code + " " : "NT$") + amount
        }
        let shown: Double
        if let rate = currencyRates.first(where: { $0.code == code }), rate.rate > 0 {
            shown = e.amount / rate.rate
        } else {
            shown = e.amount
        }
        let amount = Self.plainDecimal.string(from: NSNumber(value: shown)) ?? "\(Int(shown))"
        return code + " " + amount
    }

    // MARK: - 站內清單（v25.515）

    /// 站內清單的排序。花費氣泡與景點卡**必須**共用這一支。
    ///
    /// ⚠️ 不能只比 date：同一站每一筆的 date 完全相同（記帳表單是從行程帶進來的，
    ///    preset 帶的是那一站的 arrival，而表單的 DatePicker 只有 .date，
    ///    使用者改不到時分）。Swift 的 sorted 在語意上不保證穩定，所以第二、
    ///    第三層鍵要顯式寫出來，否則同一份資料每次重繪順序可能不同。
    ///    金額降序順便讓「都沒填備註」的那種清單至少變成一條可比較的金額階梯。
    ///    也正因為順序不是內容決定的，那些列不可以標①②③當區分——刪一筆全跳號。
    func stopRowSorted(_ list: [Expense]) -> [Expense] {
        list.sorted { a, b in
            if a.date != b.date { return a.date > b.date }
            let x = ntdValue(of: a), y = ntdValue(of: b)
            if x != y { return x > y }
            return a.id.uuidString < b.id.uuidString
        }
    }

    /// 單筆台幣、完整位數。逐筆是拿去跟收據核對的數字，不走 ntdWanString 的「萬」量級。
    func ntdPlainText(of e: Expense) -> String { Self.ntdPlainText(ntdValue(of: e)) }

    /// 一組支出的台幣合計、完整位數。
    ///
    /// ⚠️ 值一律走 ntdTotal，**不要**改成「逐列四捨五入再相加」。那樣算會讓氣泡寫
    ///    NT$699、它指著的那塊招牌（走 ntdTotalText → ntdTotal）寫 NT$698，
    ///    把一個要滑一下才比得出來的不一致，換成一個同時出現在畫面上的。
    ///    逐列 180+399+120=699 對上合計 698 是**顯示捨入**：非儲蓄險的 amount
    ///    存檔時已經是 rawAmount × 匯率的小數（179.55／399.00／119.70），
    ///    逐列各自四捨五入後相加 ≠ 總和四捨五入。要讓它字面上加得起來，
    ///    唯一正確的位置是存檔時就把台幣值 .rounded()——那是改資料，不是改顯示。
    func ntdPlainTotalText(_ list: [Expense]) -> String { Self.ntdPlainText(ntdTotal(list)) }

    static func ntdPlainText(_ v: Double) -> String {
        "NT$" + (plainDecimal.string(from: NSNumber(value: v)) ?? "0")
    }

    private static let plainDecimal: NumberFormatter = {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = 0
        return f
    }()

    private func projectedAmount(for expense: Expense, in period: TimePeriod) -> Double {
        guard expense.expenseType == .fixed, let recurrence = expense.recurrence else {
            return expense.amount
        }

        // 外幣儲蓄險先換算 NT$ 再投射（修正：原本 USD 原幣金額被直接當 NT$）
        let amount = ntdValue(of: expense)
        switch (recurrence, period) {
        // 每月 → 各區間
        case (.monthly, .daily):    return amount / 30.0
        case (.monthly, .weekly):   return amount / 4.33
        case (.monthly, .monthly):  return amount
        case (.monthly, .quarterly): return amount * 3.0
        case (.monthly, .yearly):   return amount * 12.0
        // 每季 → 各區間
        case (.quarterly, .daily):    return amount / 91.0
        case (.quarterly, .weekly):   return amount / 13.0
        case (.quarterly, .monthly):  return amount / 3.0
        case (.quarterly, .quarterly): return amount
        case (.quarterly, .yearly):   return amount * 4.0
        // 每年 → 各區間
        case (.yearly, .daily):    return amount / 365.0
        case (.yearly, .weekly):   return amount / 52.0
        case (.yearly, .monthly):  return amount / 12.0
        case (.yearly, .quarterly): return amount / 4.0
        case (.yearly, .yearly):   return amount
        }
    }

    /// 計算某個時間點的固定支出投射總額（只計入建立日期 <= periodDate 的固定支出）
    private func projectedFixedTotal(for periodDate: Date, period: TimePeriod, calendar: Calendar) -> Double {
        // 只計入「固定且有週期」的支出；過去這裡誤傳整個 expenses，導致每筆變動支出的
        // 全額被當成固定支出累加（projectedAmount 對非固定項目會直接回傳 amount），
        // 使「本月固定支出」看板灌入全部變動消費而暴增。
        let allFixed = expenses.filter { $0.expenseType == .fixed && $0.recurrence != nil }
        return projectedFixedTotal(from: allFixed, for: periodDate, period: period, calendar: calendar)
    }

    /// 同上，但接受已預先篩選（expenseType == .fixed && recurrence != nil）的子集合，
    /// 避免在迴圈中重複掃描整份支出陣列。
    private func projectedFixedTotal(from fixedExpenses: [Expense], for periodDate: Date,
                                     period: TimePeriod, calendar: Calendar) -> Double {
        let dayOfPeriod = calendar.startOfDay(for: periodDate)
        // [v25.347] 除了「已經開始」，也要求「還沒結束」——否則取消的訂閱、繳完的貸款
        // 會永遠留在月固定支出裡，連過去月份的歷史曲線也是錯的。
        let active = fixedExpenses.filter { $0.isFixedActive(on: dayOfPeriod, calendar: calendar) }
        return active.reduce(0) { $0 + projectedAmount(for: $1, in: period) }
    }

    // MARK: - 英雄卡背景趨勢序列（HeroTrendBackground 模板用，月粒度）
    // 從第一筆紀錄的月份一路畫到本月（使用者指定「從頭開始」）；每月一點，
    // 超過 10 點的壓縮交給 HeroTrendSeries.averaged 分桶移動平均處理。

    /// 「單月收入」逐月序列（含週期收入投射，與收入頁月統計同規則）
    func heroIncomeSeries() -> [HeroTrendPoint] {
        monthlyHeroSeries(firstDate: incomes.map(\.date).min()) { monthStart, _ in
            incomeTotal(for: monthStart)
        }
    }

    /// 「單月變動支出」逐月序列
    func heroVariableSeries() -> [HeroTrendPoint] {
        let cal = Calendar.current
        let variable = expenses.filter { $0.expenseType == .variable }
        return monthlyHeroSeries(firstDate: variable.map(\.date).min()) { monthStart, _ in
            variable
                .filter { cal.isDate($0.date, equalTo: monthStart, toGranularity: .month) }
                .reduce(0) { $0 + ownAmount($1) }
        }
    }

    /// 「月固定支出」逐月序列——各月月底當時已存在的固定項目投射月額
    /// （隨新增項目逐月墊高的階梯曲線；外幣儲蓄險經 ntdValue 換算 NT$）
    func heroFixedSeries() -> [HeroTrendPoint] {
        let cal = Calendar.current
        let fixed = expenses.filter { $0.expenseType == .fixed && $0.recurrence != nil }
        return monthlyHeroSeries(firstDate: fixed.map(\.date).min()) { _, monthEnd in
            projectedFixedTotal(from: fixed, for: monthEnd, period: .monthly, calendar: cal)
        }
    }

    /// 共用：從最早紀錄的月份到本月，每月產生一點；
    /// valueFor 收到（月初、該月結算時點——過去月份為月底、本月收斂到現在）。
    /// 安全上限 480 個月（40 年）：防止誤存的離譜日期（如 1970）造成上千次逐月計算。
    private func monthlyHeroSeries(firstDate: Date?,
                                   valueFor: (Date, Date) -> Double) -> [HeroTrendPoint] {
        guard let firstDate else { return [] }
        let cal = Calendar.current
        let now = Date()
        guard let currentMonth = cal.date(from: cal.dateComponents([.year, .month], from: now)),
              let firstMonth = cal.date(from: cal.dateComponents([.year, .month], from: firstDate)) else {
            return []
        }
        let monthsBetween = cal.dateComponents([.month], from: firstMonth, to: currentMonth).month ?? 0
        let count = min(monthsBetween + 1, 480)
        guard count >= 1 else { return [] }
        var out: [HeroTrendPoint] = []
        for back in stride(from: count - 1, through: 0, by: -1) {
            guard let monthStart = cal.date(byAdding: .month, value: -back, to: currentMonth) else { continue }
            let nextMonth = cal.date(byAdding: .month, value: 1, to: monthStart) ?? monthStart
            let monthEnd = min(nextMonth.addingTimeInterval(-1), now)
            out.append(HeroTrendPoint(date: monthStart, value: valueFor(monthStart, monthEnd)))
        }
        return out
    }

    // MARK: - 圖表資料

    func chartData(for period: TimePeriod) -> [ChartDataPoint] {
        let calendar = Calendar.current
        let now = Date()

        switch period {
        case .daily:
            return dailyData(calendar: calendar, now: now)
        case .weekly:
            return weeklyData(calendar: calendar, now: now)
        case .monthly:
            return monthlyData(calendar: calendar, now: now)
        case .quarterly:
            return quarterlyData(calendar: calendar, now: now)
        case .yearly:
            return yearlyData(calendar: calendar, now: now)
        }
    }

    /// 取得指定時間區間的起始日期（與 chartData 視窗一致）
    func periodStart(for period: TimePeriod, now: Date = Date(), calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        switch period {
        case .daily:
            return calendar.date(byAdding: .day, value: -29, to: today) ?? today
        case .weekly:
            return calendar.date(byAdding: .weekOfYear, value: -11, to: today) ?? today
        case .monthly:
            return calendar.date(byAdding: .month, value: -11, to: today) ?? today
        case .quarterly:
            return calendar.date(byAdding: .month, value: -7 * 3, to: today) ?? today
        case .yearly:
            return calendar.date(byAdding: .year, value: -4, to: today) ?? today
        }
    }

    /// 變動支出依分類加總（時間範圍與趨勢圖一致）
    func variableBreakdown(for period: TimePeriod) -> [(category: VariableCategory, amount: Double)] {
        let calendar = Calendar.current
        let now = Date()
        let start = periodStart(for: period, now: now, calendar: calendar)
        var dict: [VariableCategory: Double] = [:]
        for e in expenses where e.expenseType == .variable && e.date >= start && e.date <= now {
            guard let cat = e.variableCategory else { continue }
            dict[cat, default: 0] += ownAmount(e)
        }
        return dict.map { ($0.key, $0.value) }.sorted { $0.1 > $1.1 }
    }

    /// 固定支出依分類加總（用 projectedAmount 投射至所選時間單位，所以比例不受區間影響）
    /// [v25.617] 分組改 FixedGroup：有稅類／規費細項的「其他」歸「稅費」（各組合計跟以前一樣，只是稅費從其他拆出來；讀不到類別的照舊不算）
    func fixedBreakdown(for period: TimePeriod) -> [(group: FixedGroup, amount: Double)] {
        let calendar = Calendar.current
        let now = Date()
        let kinds = ExpenseKindStore.shared.index
        var dict: [FixedGroup: Double] = [:]
        for e in expenses where e.expenseType == .fixed && e.recurrence != nil
            && e.isFixedActive(on: now, calendar: calendar) {
            guard e.fixedCategory != nil else { continue }
            dict[FixedGroup.of(e, kinds: kinds), default: 0] += projectedAmount(for: e, in: period)
        }
        return dict.map { ($0.key, $0.value) }.sorted { $0.1 > $1.1 }
    }

    private static let chartDayFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "M/d"; return f
    }()
    private static let chartMonthFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy/M"; return f
    }()

    private func dailyData(calendar: Calendar, now: Date) -> [ChartDataPoint] {
        let formatter = Self.chartDayFormatter
        let allFixed = expenses.filter { $0.expenseType == .fixed && $0.recurrence != nil }

        // 預先將 30 天內的變動支出依「當日 startOfDay」分組（O(n) 一次掃描），
        // 避免原本 O(30×n) 的逐日 filter
        let cutoff = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -29, to: now) ?? now)
        var variableByDay: [Date: Double] = [:]
        for e in expenses where e.expenseType == .variable {
            let day = calendar.startOfDay(for: e.date)
            if day >= cutoff { variableByDay[day, default: 0] += ownAmount(e) }
        }

        var results: [ChartDataPoint] = []
        for dayOffset in (0..<30).reversed() {
            guard let date = calendar.date(byAdding: .day, value: -dayOffset, to: now) else { continue }
            let startOfDay = calendar.startOfDay(for: date)
            let variableTotal = variableByDay[startOfDay] ?? 0
            let fixedTotal = projectedFixedTotal(from: allFixed, for: startOfDay, period: .daily, calendar: calendar)
            results.append(ChartDataPoint(
                label: formatter.string(from: date),
                amount: variableTotal + fixedTotal,
                date: startOfDay
            ))
        }
        return results
    }

    private func weeklyData(calendar: Calendar, now: Date) -> [ChartDataPoint] {
        let formatter = Self.chartDayFormatter
        let allFixed = expenses.filter { $0.expenseType == .fixed && $0.recurrence != nil }

        // 預先計算每週的起訖時間（O(12)），再以「日期偏移量 ÷ 7」直接計算週索引（真正 O(n)），
        // 修正原本 O(n×12) 內層迴圈與注釋不符的問題。
        var weekRanges: [(start: Date, end: Date)] = []
        for weekOffset in (0..<12).reversed() {
            guard let ws = calendar.date(byAdding: .weekOfYear, value: -weekOffset, to: now) else { continue }
            let startOfWs = calendar.startOfDay(for: ws)
            guard let we = calendar.date(byAdding: .day, value: 7, to: startOfWs) else { continue }
            weekRanges.append((startOfWs, we))
        }
        var variableByWeek: [Date: Double] = [:]
        if let cutoff = weekRanges.first?.start {
            for e in expenses where e.expenseType == .variable {
                let eDay = calendar.startOfDay(for: e.date)
                guard eDay >= cutoff,
                      let dayOffset = calendar.dateComponents([.day], from: cutoff, to: eDay).day else { continue }
                let weekIndex = dayOffset / 7
                guard weekIndex < weekRanges.count else { continue }
                variableByWeek[weekRanges[weekIndex].start, default: 0] += ownAmount(e)
            }
        }

        var results: [ChartDataPoint] = []
        for range in weekRanges {
            let variableTotal = variableByWeek[range.start] ?? 0
            let fixedTotal = projectedFixedTotal(from: allFixed, for: range.start, period: .weekly, calendar: calendar)
            results.append(ChartDataPoint(
                label: formatter.string(from: range.start),
                amount: variableTotal + fixedTotal,
                date: range.start
            ))
        }
        return results
    }

    private func monthlyData(calendar: Calendar, now: Date) -> [ChartDataPoint] {
        let formatter = Self.chartMonthFormatter
        let allFixed = expenses.filter { $0.expenseType == .fixed && $0.recurrence != nil }

        // 預先建立月份對照（year*100+month → representative Date），O(n) 分組
        var monthDates: [(key: Int, date: Date)] = []
        for monthOffset in (0..<12).reversed() {
            guard let d = calendar.date(byAdding: .month, value: -monthOffset, to: now) else { continue }
            let key = calendar.component(.year, from: d) * 100 + calendar.component(.month, from: d)
            monthDates.append((key, d))
        }
        let validKeys = Set(monthDates.map(\.key))
        var variableByMonth: [Int: Double] = [:]
        for e in expenses where e.expenseType == .variable {
            let k = calendar.component(.year, from: e.date) * 100 + calendar.component(.month, from: e.date)
            if validKeys.contains(k) { variableByMonth[k, default: 0] += ownAmount(e) }
        }

        var results: [ChartDataPoint] = []
        for (key, date) in monthDates {
            let variableTotal = variableByMonth[key] ?? 0
            let fixedTotal = projectedFixedTotal(from: allFixed, for: date, period: .monthly, calendar: calendar)
            results.append(ChartDataPoint(
                label: formatter.string(from: date),
                amount: variableTotal + fixedTotal,
                date: date
            ))
        }
        return results
    }

    private func quarterlyData(calendar: Calendar, now: Date) -> [ChartDataPoint] {
        let allFixed = expenses.filter { $0.expenseType == .fixed && $0.recurrence != nil }

        // 預先建立季度對照（year*10+quarter），O(n) 分組
        var quarterInfo: [(key: Int, year: Int, quarter: Int, date: Date)] = []
        for quarterOffset in (0..<8).reversed() {
            guard let d = calendar.date(byAdding: .month, value: -quarterOffset * 3, to: now) else { continue }
            let y = calendar.component(.year, from: d)
            let q = (calendar.component(.month, from: d) - 1) / 3 + 1
            quarterInfo.append((y * 10 + q, y, q, d))
        }
        let validKeys = Set(quarterInfo.map(\.key))
        var variableByQuarter: [Int: Double] = [:]
        for e in expenses where e.expenseType == .variable {
            let y = calendar.component(.year, from: e.date)
            let q = (calendar.component(.month, from: e.date) - 1) / 3 + 1
            let k = y * 10 + q
            if validKeys.contains(k) { variableByQuarter[k, default: 0] += ownAmount(e) }
        }

        var results: [ChartDataPoint] = []
        for info in quarterInfo {
            let variableTotal = variableByQuarter[info.key] ?? 0
            let fixedTotal = projectedFixedTotal(from: allFixed, for: info.date, period: .quarterly, calendar: calendar)
            results.append(ChartDataPoint(
                label: "\(info.year)Q\(info.quarter)",
                amount: variableTotal + fixedTotal,
                date: info.date
            ))
        }
        return results
    }

    private func yearlyData(calendar: Calendar, now: Date) -> [ChartDataPoint] {
        let allFixed = expenses.filter { $0.expenseType == .fixed && $0.recurrence != nil }

        // 預先建立年份清單，O(n) 分組後直接查字典
        var yearDates: [(year: Int, date: Date)] = []
        for yearOffset in (0..<5).reversed() {
            guard let d = calendar.date(byAdding: .year, value: -yearOffset, to: now) else { continue }
            yearDates.append((calendar.component(.year, from: d), d))
        }
        let validYears = Set(yearDates.map(\.year))
        var variableByYear: [Int: Double] = [:]
        for e in expenses where e.expenseType == .variable {
            let y = calendar.component(.year, from: e.date)
            if validYears.contains(y) { variableByYear[y, default: 0] += ownAmount(e) }
        }

        var results: [ChartDataPoint] = []
        for (year, date) in yearDates {
            let variableTotal = variableByYear[year] ?? 0
            // 固定支出：依週期換算成年度金額（每月×12、每季×4、每年×1）
            let fixedTotal = projectedFixedTotal(from: allFixed, for: date, period: .yearly, calendar: calendar)
            results.append(ChartDataPoint(
                label: "\(year)",
                amount: variableTotal + fixedTotal,
                date: date
            ))
        }
        return results
    }

    // MARK: - 持久化

    private func save() {
        // [v25.669] 鎖著時建出來的這份（記憶體是空的）：解鎖重讀之前一律不存，不然空的會整份寫回去蓋掉真的帳
        if loadedWhileLocked { return }
        // [v25.669] 支出＋收入整份突然變成 0 筆（原本 3 筆以上）：不寫。清除所有資料、取代匯入、復原快照放行
        let itemCount = expenses.count + incomes.count
        if itemCount == 0 && persistedItemCount >= 3 && !allowEmptySave {
            DataGuard.noteBlockedEmptySave("記帳")
            return
        }
        persistedItemCount = itemCount
        modifyID = UUID()
        let expSnap = expenses
        let incSnap = incomes
        let expKey = saveKey
        let incKey = incomeKey
        saveQueue.async {
            if let data = try? JSONEncoder().encode(expSnap) {
                UserDefaults.standard.set(data, forKey: expKey)
            }
            if let data = try? JSONEncoder().encode(incSnap) {
                UserDefaults.standard.set(data, forKey: incKey)
            }
            CloudSyncManager.shared.pushAll()
        }
    }

    /// 自動更新自訂幣別匯率：認得的幣別帶入即時匯率，認不得的維持手動值。
    /// 設定頁的按鈕與 App 啟動時的靜默更新共用這一份——邏輯只有一處。
    @MainActor
    func autoUpdateCurrencyRates() async -> FXRateService.UpdateOutcome {
        var outcome = FXRateService.UpdateOutcome()
        // 幣別文字 → ISO；認不得的記下原文，設定頁的結果訊息要指名道姓
        var isoOf: [UUID: String] = [:]
        for r in currencyRates {
            let label = r.code.trimmingCharacters(in: .whitespaces)
            guard !label.isEmpty else { continue }
            if let iso = FXRateService.isoCode(for: label) { isoOf[r.id] = iso }
            else { outcome.unknown.append(label) }
        }
        guard !isoOf.isEmpty else { return outcome }

        let wanted = Array(Set(isoOf.values))
        let fetched = await FXRateService.fetchRates(isoCodes: wanted)
        outcome.failedIso = Set(wanted).subtracting(fetched.keys).sorted()

        var newRates = currencyRates
        var changed = false
        for idx in newRates.indices {
            guard let iso = isoOf[newRates[idx].id], let rate = fetched[iso] else { continue }
            // updated 計「成功帶入」而非「數值有變」——匯率剛好沒動時回報 0 筆
            // 會讓使用者以為更新失敗
            outcome.updated += 1
            if newRates[idx].rate != rate { newRates[idx].rate = rate; changed = true }
            // 美金順帶同步股票市值換算用的全域匯率，兩處口徑一致
            if iso == "USD" { UserDefaults.standard.set(rate, forKey: Stock.usdTwdRateKey) }
        }
        // 數值沒變就不寫回：didSet 會觸發存檔與 CloudKit 推送，沒必要白跑一趟
        if changed { currencyRates = newRates }
        // [小工具 v4] 記下匯率是幾點更新的（金價匯率小工具抓不到價時寫「10/13 10:42 的價」）。
        // 匯率剛好沒變時 currencyRates 不會變、小工具快照的寫手接不到，所以自己叫一次
        if outcome.updated > 0 {
            AppQuoteClock.rememberRates()
            WidgetSnapshotWriter.shared.noteQuotesUpdated()
        }
        return outcome
    }

    private func saveCurrencyRates() {
        // [v25.669] 鎖著時建出來的這份：不存（同 save）
        if loadedWhileLocked { return }
        let snap = currencyRates
        let key = currencyRatesKey
        // 使用 pushAll() 而非 push(key:)，統一走 2 秒防抖，
        // 避免匯率連續更新時繞過節流直接打 CloudKit
        saveQueue.async {
            if let data = try? JSONEncoder().encode(snap) {
                UserDefaults.standard.set(data, forKey: key)
            }
            CloudSyncManager.shared.pushAll()
        }
    }

    /// 供外部（匯入／還原等一次操作觸及 expenses/incomes/currencyRates 多筆屬性）使用：
    /// 暫停期間每筆 didSet 都不觸發 save()，body 結束後才統一存檔一次，
    /// 避免例如「還原備份」同時指派 expenses 與 incomes 時，save() 各自把兩個陣列一起重複編碼兩次。
    /// 用法與 LifeStore.withBatch(_:) 一致。
    func withBatch(_ body: () -> Void) {
        isLoading = true
        defer { isLoading = false }
        body()
        save()
        saveCurrencyRates()
    }

    @discardableResult
    private func load() -> Bool {
        isLoading = true
        defer { isLoading = false }
        let decoder = JSONDecoder()
        var changed = false
        // 逐筆容錯解碼：單一筆損壞（舊資料格式／CloudKit 合併壞掉）不會讓整批記帳/收入資料消失
        if let v = lossyDecodeArray([Expense].self, key: saveKey, decoder: decoder) { expenses = v; changed = true }
        if let v = lossyDecodeArray([Income].self, key: incomeKey, decoder: decoder) { incomes = v; changed = true }
        if let v = lossyDecodeArray([CurrencyRate].self, key: currencyRatesKey, decoder: decoder) { currencyRates = v; changed = true }
        // [v25.669] 讀進來的就是存著的那份：之後整份變成 0 筆的存檔照這個數字擋
        persistedItemCount = expenses.count + incomes.count
        return changed
    }

    /// 讀取 key 目前在 UserDefaults 的原始 Data；若與上次成功套用的內容完全相同則回傳 nil，
    /// 讓呼叫端略過解碼／賦值，避免同一批資料重複觸發 @Published 造成無謂重繪。
    private func rawDataIfChanged(_ key: String) -> Data? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        if lastLoadedRawData[key] == data { return nil }
        lastLoadedRawData[key] = data
        return data
    }

    /// 逐筆容錯解碼：先試整批，失敗再逐筆解、跳過損壞的元素，保留其餘資料。
    /// key 不存在、或與上次套用的內容相同 → 回傳 nil（不覆蓋現有值）；存在且有變更但全空 → 回傳 []。
    private func lossyDecodeArray<Element: Decodable>(
        _ type: [Element].Type, key: String, decoder: JSONDecoder
    ) -> [Element]? {
        guard let data = rawDataIfChanged(key) else { return nil }
        if let items = try? decoder.decode([Element].self, from: data) { return items }
        if let raw = try? decoder.decode([FailableDecodable<Element>].self, from: data) {
            return raw.compactMap { $0.value }
        }
        return nil
    }

    /// 包裝單一元素，解碼失敗時不丟錯、回傳 nil
    private struct FailableDecodable<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws {
            value = try? T(from: decoder)
        }
    }

    // MARK: - 匯出

    func exportJSON() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(expenses)) ?? Data()
    }

    func exportCSV() -> String {
        var csv = "id,title,amount,date,type,category,recurrence,note\n"
        let formatter = ISO8601DateFormatter()
        for e in expenses.sorted(by: { $0.date < $1.date }) {
            let fields: [String] = [
                e.id.uuidString,
                csvEscape(e.title),
                String(format: "%.2f", e.amount),
                formatter.string(from: e.date),
                e.expenseType.rawValue,
                e.categoryName,
                e.recurrence?.rawValue ?? "",
                csvEscape(e.note)
            ]
            csv += fields.joined(separator: ",") + "\n"
        }
        return csv
    }

    private func csvEscape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    // MARK: - 匯入

    enum ImportMode {
        case merge    // 合併（跳過重複 ID）
        case replace  // 取代全部
    }

    func importJSON(data: Data, mode: ImportMode = .merge) -> Int {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let imported = try? decoder.decode([Expense].self, from: data) else {
            return 0
        }
        switch mode {
        case .merge:
            let existingIDs = Set(expenses.map(\.id))
            let newExpenses = imported.filter { !existingIDs.contains($0.id) }
            expenses.append(contentsOf: newExpenses)
            return newExpenses.count
        case .replace:
            let count = imported.count
            expenses = imported
            return count
        }
    }

    // MARK: - 清除

    func clearAll() {
        // 清除支出附帶的照片
        for exp in expenses {
            for name in exp.photoFileNames { Expense.deletePhoto(name) }
        }
        isLoading = true
        expenses.removeAll()
        incomes.removeAll()
        currencyRates.removeAll()
        isLoading = false
        // [v25.669] 使用者按的「清除所有資料」：整份變空是要的，這次存檔不擋
        allowingEmptySave { save() }
        saveCurrencyRates()
        // [v25.615] 細項那一包一起清（寫一包空的推上去）
        ExpenseKindStore.shared.clearAll()
        // [v25.634] 分帳那一包一起清（寫一包空的推上去）
        ExpenseSplitStore.shared.clearAll()
    }
}
