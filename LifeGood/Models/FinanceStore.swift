import Foundation

class FinanceStore: ObservableObject {
    @Published var insurances: [SavingsInsurance] = [] { didSet { modifyID = UUID(); if !isLoading { saveInsurances() } } }
    @Published var stocks: [Stock] = [] { didSet { modifyID = UUID(); if !isLoading { saveStocks() } } }
    @Published var vehicles: [Vehicle] = [] { didSet { modifyID = UUID(); if !isLoading { saveVehicles() } } }
    @Published var realEstates: [RealEstate] = [] { didSet { modifyID = UUID(); if !isLoading { saveRealEstates() } } }
    /// [v25.527] 任何一筆理財資料變了就換一個（含雲端同步拉下來的）：理財看板用
    /// .task(id:) 只在資料真的變了才重算（同 ExpenseStore.modifyID）
    @Published private(set) var modifyID = UUID()

    private let insKey = "lifegood_insurances"
    private let stockKey = "lifegood_stocks"
    private let vehicleKey = "lifegood_vehicles"
    private let reKey = "lifegood_realestates"
    private var isLoading = false
    /// [v25.669] 這份是在資料檔鎖著的時候建出來的（手機重開機、還沒解鎖就被叫醒；DataGuard）：解鎖重讀之前一律不存
    private(set) var loadedWhileLocked = false
    /// [v25.669] 上次讀進來、存下去時四類一共幾筆（「整份突然變成 0 筆」的存檔就擋：canSave()）
    private var persistedItemCount = 0
    /// [v25.669] 清除所有資料、取代匯入、復原快照：這段期間整份變空是使用者要的，不擋
    private var allowEmptySave = false
    private let saveQueue = DispatchQueue(label: "com.lifegood.financestore.save", qos: .utility)
    /// 記錄每個 key 上次成功套用到 @Published 屬性的原始 Data，供 load() 判斷是否真的有變更，
    /// 避免雲端這輪只改了其中一個 key 時，其餘資料仍用「完全相同」的內容重新賦值造成無謂重繪。
    private var lastLoadedRawData: [String: Data] = [:]

    init() {
        // [v25.669] 資料檔鎖著（手機重開機還沒解鎖）：讀到的全是空的，先記下來、不存；解鎖後重讀
        loadedWhileLocked = DataGuard.defaultsLocked
        if loadedWhileLocked { DataGuard.noteLockedLoad() }
        load()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(reloadFromCloud),
            name: .cloudSyncDidPullChanges,
            object: nil
        )
        // [v25.622] 水電度數那一包變了（表單存檔、iCloud 合併、備份）：只跳 modifyID 讓房子卡片重算。
        // 用 selector（同一輪就跳；不用 addObserver(forName:queue: .main)，那會排到下一輪、同一次存檔算兩次）
        // 開 App 就建好度數那一包（同 ExpenseStore 的 ExpenseKindStore）：第一次 syncNow 拉下來之前就在聽、照 id 合併，
        // 不然拉到的雲端那包會直接蓋掉本機還沒推上去的度數
        _ = UtilityReadingStore.shared
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(utilityReadingsChanged(_:)),
            name: .utilityReadingsDidChange,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// [v25.669] 解鎖了（DataGuard.reloadStoresIfNeeded）：鎖著時建出來的這份重讀一次。只做一次
    func reloadIfLoadedLocked() {
        guard loadedWhileLocked, !DataGuard.defaultsLocked else { return }
        loadedWhileLocked = false
        lastLoadedRawData.removeAll()
        load()
    }

    /// [v25.669] 排隊中的存檔先寫完（直接改 UserDefaults 之前叫，不然舊的記憶體會蓋回去；主執行緒）
    func flushPendingSaves() {
        saveQueue.sync {}
    }

    /// [v25.669] 這段期間整份變空是使用者要的（清除所有資料、取代匯入、復原快照），存檔不擋
    func allowingEmptySave(_ body: () -> Void) {
        let was = allowEmptySave
        allowEmptySave = true
        body()
        allowEmptySave = was
    }

    /// [v25.669] 四類一共幾筆
    private var itemCount: Int { insurances.count + stocks.count + vehicles.count + realEstates.count }

    /// [v25.669] 存得下去嗎：鎖著時建出來的這份不存；四類整份突然變成 0 筆（原本 3 筆以上）也不存
    private func canSave() -> Bool {
        if loadedWhileLocked { return false }
        let n = itemCount
        if n == 0 && persistedItemCount >= 3 && !allowEmptySave {
            DataGuard.noteBlockedEmptySave("理財")
            return false
        }
        persistedItemCount = n
        return true
    }

    @objc private func reloadFromCloud(_ note: Notification) {
        // cloudSyncDidPullChanges 由 CloudSyncManager.handleKVChanges 在 main thread 上 post，
        // 與 LifeStore / ExpenseStore 保持一致：直接呼叫 load()，消除多一個 run-loop 的空窗期，
        // 避免該期間使用者操作觸發 save() 後被雲端資料覆蓋。
        // userInfo["keys"] 有帶入且與本 Store 無關時（例如只有 ExpenseStore/LifeStore 的資料
        // 變更）跳過重載，避免不相關畫面無謂重繪；未帶 keys（首次同步覆蓋／合併）維持全量重載。
        if let keys = note.userInfo?["keys"] as? [String],
           Set(keys).isDisjoint(with: [insKey, stockKey, vehicleKey, reKey]) {
            return
        }
        load()
    }

    /// [v25.622] 只跳 modifyID（不指派 realEstates、不存、不推：lifegood_realestates 一個 byte 都不動）
    @objc private func utilityReadingsChanged(_ note: Notification) {
        modifyID = UUID()
    }

    // MARK: - 儲蓄險 CRUD

    func add(_ item: SavingsInsurance) { insurances.append(item) }
    func update(_ item: SavingsInsurance) {
        if let i = insurances.firstIndex(where: { $0.id == item.id }) { insurances[i] = item }
    }
    func deleteInsurance(_ item: SavingsInsurance) { insurances.removeAll { $0.id == item.id } }

    // MARK: - 股票 CRUD

    func add(_ item: Stock) { stocks.append(item) }
    func update(_ item: Stock) {
        if let i = stocks.firstIndex(where: { $0.id == item.id }) { stocks[i] = item }
    }
    func deleteStock(_ item: Stock) {
        // [v25.543] 連同每筆股利的文件照片一起刪（同 deleteVehicle），不然檔案會留在手機和 iCloud 變孤兒
        Self.cleanupStockFiles(item)
        stocks.removeAll { $0.id == item.id }
    }

    /// [v25.543] 刪股票、清除所有資料共用：股利文件照片／PDF 的實體檔與雲端紀錄
    private static func cleanupStockFiles(_ item: Stock) {
        for d in item.dividends {
            for name in d.photoFileNames { StockDividend.deletePhoto(name) }
        }
    }

    /// 批次更新多筆股票現價：單次 @Published 觸發（一次重繪、一次 JSON 序列化、一次 CloudKit 推送），
    /// 避免逐筆 stocks[idx].currentPrice = price 造成 N 次串聯重繪。
    func batchUpdateStockPrices(_ updates: [UUID: Double]) {
        guard !updates.isEmpty else { return }
        var updated = stocks
        var changed = false
        for idx in updated.indices {
            if let price = updates[updated[idx].id], updated[idx].currentPrice != price {
                updated[idx].currentPrice = price
                changed = true
            }
        }
        // 報價與現有值完全相同時（例如休市或 API 回傳同一收盤價）跳過賦值，
        // 避免觸發不必要的 @Published 重繪與 CloudKit 推送。
        guard changed else { return }
        stocks = updated
    }

    // MARK: - 汽車 CRUD

    func add(_ item: Vehicle) { vehicles.append(item) }
    func update(_ item: Vehicle) {
        if let i = vehicles.firstIndex(where: { $0.id == item.id }) { vehicles[i] = item }
    }
    func deleteVehicle(_ item: Vehicle) {
        // 連同照片紀錄的實體檔案與雲端記錄一併刪除（同型寫法見 deleteRealEstate 裝潢照片清理）
        for pr in item.photoRecords {
            for name in pr.photoFileNames { VehiclePhotoRecord.deletePhoto(name) }
        }
        vehicles.removeAll { $0.id == item.id }
    }

    // MARK: - 房地產 CRUD

    func add(_ item: RealEstate) { realEstates.append(item) }
    func update(_ item: RealEstate) {
        if let i = realEstates.firstIndex(where: { $0.id == item.id }) { realEstates[i] = item }
    }
    func deleteRealEstate(_ item: RealEstate) {
        Self.cleanupRealEstateFiles(item)
        realEstates.removeAll { $0.id == item.id }
    }

    /// 刪除房地產時一併清掉電梯保養/水電繳費/裝潢照片/文件檔案，
    /// 否則檔案會永久留在磁碟並被 CloudKitManager.uploadAllLocalPhotos() 當成
    /// 「未上傳的本機照片」反覆重傳（對齊 UnifiedImporter.applyUnified 的清理方式）。
    private static func cleanupRealEstateFiles(_ item: RealEstate) {
        for up in item.utilityPayments {
            for name in up.photoFileNames { UtilityPayment.deletePhoto(name) }
        }
        for rp in item.renovationPhotos {
            for name in rp.photoFileNames { RenovationPhoto.deletePhoto(name) }
        }
        for em in item.elevatorMaintenances {
            em.photoFileNames.forEach { ElevatorMaintenance.deletePhoto($0) }
        }
        for doc in item.documents {
            RealEstateDocument.deleteDocument(doc.fileName)
        }
    }

    // MARK: - 統計

    var totalInsuranceValue: Double { insurances.reduce(0) { $0 + $1.currentValue } }
    var totalStockValue: Double { stocks.filter { !$0.isSold }.reduce(0) { $0 + $1.marketValue } }
    /// [v25.539] 不算已售出的車（同理財總覽淨資產、載具頁看板）：以前賣掉的車也加進去，人生頁的總資產會多算
    var totalVehicleValue: Double { vehicles.filter { !$0.isSold }.reduce(0) { $0 + $1.currentValue } }
    var totalRealEstateValue: Double { realEstates.filter { !$0.isSold }.reduce(0) { $0 + $1.currentValue } }
    var totalAssets: Double { totalInsuranceValue + totalStockValue + totalVehicleValue + totalRealEstateValue }

    var totalStockCost: Double { stocks.reduce(0) { $0 + $1.totalCost } }
    var totalStockProfitLoss: Double { stocks.reduce(0) { $0 + $1.profitLoss } }

    // [v25.532] 月租／月付房貸／月現金流已拿掉：房貸用的是另一套期數規則，現在一律讀 HouseFacts（FinanceCashFlow）

    // MARK: - 資產配置

    var assetAllocations: [AssetAllocation] {
        let ins = totalInsuranceValue
        let stk = totalStockValue
        let veh = totalVehicleValue
        let re  = totalRealEstateValue
        let total = ins + stk + veh + re
        guard total > 0 else { return [] }
        var result: [AssetAllocation] = []
        if ins > 0 { result.append(AssetAllocation(type: .savingsInsurance, value: ins, percentage: ins / total * 100)) }
        if stk > 0 { result.append(AssetAllocation(type: .stock,            value: stk, percentage: stk / total * 100)) }
        if veh > 0 { result.append(AssetAllocation(type: .vehicle,          value: veh, percentage: veh / total * 100)) }
        if re  > 0 { result.append(AssetAllocation(type: .realEstate,       value: re,  percentage: re  / total * 100)) }
        return result.sorted { $0.value > $1.value }
    }

    // MARK: - 持久化

    private func saveInsurances() {
        guard canSave() else { return }   // [v25.669]
        let snap = insurances; let key = insKey
        // 使用 pushAll() 統一走 2 秒防抖，避免連續編輯時繞過節流直接打 CloudKit
        saveQueue.async {
            if let d = try? JSONEncoder().encode(snap) { UserDefaults.standard.set(d, forKey: key) }
            CloudSyncManager.shared.pushAll()
        }
    }

    private func saveStocks() {
        guard canSave() else { return }   // [v25.669]
        let snap = stocks; let key = stockKey
        saveQueue.async {
            if let d = try? JSONEncoder().encode(snap) { UserDefaults.standard.set(d, forKey: key) }
            CloudSyncManager.shared.pushAll()
        }
    }

    private func saveVehicles() {
        guard canSave() else { return }   // [v25.669]
        let snap = vehicles; let key = vehicleKey
        saveQueue.async {
            if let d = try? JSONEncoder().encode(snap) { UserDefaults.standard.set(d, forKey: key) }
            CloudSyncManager.shared.pushAll()
        }
    }

    private func saveRealEstates() {
        guard canSave() else { return }   // [v25.669]
        let snap = realEstates; let key = reKey
        saveQueue.async {
            if let d = try? JSONEncoder().encode(snap) { UserDefaults.standard.set(d, forKey: key) }
            CloudSyncManager.shared.pushAll()
        }
    }

    private func load() {
        isLoading = true
        defer { isLoading = false }
        let decoder = JSONDecoder()
        // 各集合改用「逐筆容錯」解碼：單一筆損壞（例如舊資料/壞的 CloudKit 合併）
        // 不會讓整批保單/股票/車輛/房地產資料整批消失（對齊 LifeStore.lossyDecodeArray 的作法）
        if let v = lossyDecodeArray([SavingsInsurance].self, key: insKey, decoder: decoder) { insurances = v }
        if let v = lossyDecodeArray([Stock].self, key: stockKey, decoder: decoder) { stocks = v }
        if let v = lossyDecodeArray([Vehicle].self, key: vehicleKey, decoder: decoder) { vehicles = v }
        if let v = lossyDecodeArray([RealEstate].self, key: reKey, decoder: decoder) { realEstates = v }
        // [v25.669] 讀進來的就是存著的那份：之後整份變成 0 筆的存檔照這個數字擋
        persistedItemCount = itemCount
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

    func clearAll() {
        isLoading = true
        for item in realEstates { Self.cleanupRealEstateFiles(item) }
        for item in stocks { Self.cleanupStockFiles(item) }   // [v25.543] 股利文件照片也要清
        insurances.removeAll()
        stocks.removeAll()
        vehicles.removeAll()
        realEstates.removeAll()
        isLoading = false
        // [v25.669] 使用者按的「清除所有資料」：整份變空是要的，這四次存檔不擋
        allowingEmptySave {
            saveInsurances()
            saveStocks()
            saveVehicles()
            saveRealEstates()
        }
        // [v25.622] 水電度數那一包也清（寫一包空的推上去）
        UtilityReadingStore.shared.clearAll()
    }
}

// MARK: - 房地產刪除（v25.530）

/// 刪整間房子、或刪掉房子底下一筆連到記帳的項目時共用。
/// 以前有三份刪整間的程式（列表左滑、卡片右上、編輯頁取消回滾），三份都只刪記帳支出，
/// 沒刪銀行帳戶裡那筆扣款，銀行會留下對不到支出的幽靈提款；單筆左滑刪除也一樣。
/// 收成這一個地方：記帳支出（含照片）＋銀行扣款紀錄一起清，而且各個陣列只寫一次。
enum RealEstateDeletion {
    struct Summary {
        /// 會一起刪掉的記帳支出筆數（只算記帳裡真的找得到的）
        let expenseCount: Int
        /// 照片張數：記帳支出附的照片＋裝潢照片＋水電收據＋電梯保養照片
        let photoCount: Int
        let documentCount: Int
    }

    /// 這間房子身上連到記帳的支出 id：貸款、房屋價金、變動支出、保險、附屬資產、水電，
    /// 加上舊版單筆房貸連結和售出虧損那一筆。
    static func linkedExpenseIds(of estate: RealEstate) -> Set<UUID> {
        var ids = Set<UUID>()
        estate.mortgageItems.forEach { if let id = $0.linkedExpenseId { ids.insert(id) } }
        estate.paidItems.forEach { if let id = $0.linkedExpenseId { ids.insert(id) } }
        estate.variableExpenses.forEach { if let id = $0.linkedExpenseId { ids.insert(id) } }
        estate.insuranceItems.forEach { if let id = $0.linkedExpenseId { ids.insert(id) } }
        estate.propertyAssets.forEach { if let id = $0.linkedExpenseId { ids.insert(id) } }
        estate.utilityPayments.forEach { if let id = $0.linkedExpenseId { ids.insert(id) } }
        if let id = estate.linkedExpenseId { ids.insert(id) }
        if let id = estate.saleLinkedExpenseId { ids.insert(id) }
        return ids
    }

    static func summary(of estate: RealEstate, expenseStore: ExpenseStore) -> Summary {
        let ids = linkedExpenseIds(of: estate)
        let linked = expenseStore.expenses.filter { ids.contains($0.id) }
        var photos = linked.reduce(0) { $0 + $1.photoFileNames.count }
        photos += estate.renovationPhotos.reduce(0) { $0 + $1.photoFileNames.count }
        photos += estate.utilityPayments.reduce(0) { $0 + $1.photoFileNames.count }
        photos += estate.elevatorMaintenances.reduce(0) { $0 + $1.photoFileNames.count }
        return Summary(expenseCount: linked.count, photoCount: photos, documentCount: estate.documents.count)
    }

    /// 刪整間之前的確認文字，例如「會一起刪掉連到這間房子的 81 筆記帳支出（含銀行扣款紀錄）、48 張照片和 3 份文件，不能復原。」
    static func confirmMessage(_ s: Summary) -> String {
        var parts: [String] = []
        if s.expenseCount > 0 { parts.append("\(s.expenseCount) 筆記帳支出（含銀行扣款紀錄）") }
        if s.photoCount > 0 { parts.append("\(s.photoCount) 張照片") }
        if s.documentCount > 0 { parts.append("\(s.documentCount) 份文件") }
        guard !parts.isEmpty else { return "這間房子會從理財裡刪除，不能復原。" }
        let list = parts.count == 1 ? parts[0] : parts.dropLast().joined(separator: "、") + "和 " + parts[parts.count - 1]
        return "會一起刪掉連到這間房子的 \(list)，不能復原。"
    }

    /// 刪掉這些記帳支出（含照片）和它們在銀行帳戶裡的扣款紀錄。
    /// 銀行那邊不只看支出上記的 linkedBankMilestoneId：所有帳戶裡 linkedExpenseId 對得上的都清掉，
    /// 連以前換過扣款帳戶留下的舊紀錄也一起收乾淨。expenses、milestones 各只寫一次。
    static func removeExpenses(_ ids: Set<UUID>, expenseStore: ExpenseStore, lifeStore: LifeStore) {
        guard !ids.isEmpty else { return }
        if expenseStore.expenses.contains(where: { ids.contains($0.id) }) {
            for exp in expenseStore.expenses where ids.contains(exp.id) {
                for name in exp.photoFileNames { Expense.deletePhoto(name) }
            }
            // [v25.669] 你按的刪除：記帳剛好只剩這幾筆、刪完變 0 筆也照存（整份變空的檢查不擋）
            expenseStore.allowingEmptySave { expenseStore.expenses.removeAll { ids.contains($0.id) } }
        }
        removeBankRecords(linkedTo: ids, lifeStore: lifeStore)
        VehicleMirrors.removeMirrors(of: ids)
    }

    /// 只清銀行扣款／入帳紀錄（linkedExpenseId 在 ids 裡的）；沒有對得上的帳戶就不動 milestones。
    static func removeBankRecords(linkedTo ids: Set<UUID>, lifeStore: LifeStore) {
        guard !ids.isEmpty else { return }
        func isLinked(_ d: BankDeposit) -> Bool {
            guard let id = d.linkedExpenseId else { return false }
            return ids.contains(id)
        }
        var milestones = lifeStore.milestones
        var changed = false
        for i in milestones.indices {
            guard let deposits = milestones[i].bankDeposits, deposits.contains(where: isLinked) else { continue }
            milestones[i].bankDeposits = deposits.filter { !isLinked($0) }
            changed = true
        }
        if changed { lifeStore.milestones = milestones }
    }

    /// 刪整間房子：連到的記帳支出＋銀行扣款、售出獲利那筆收入＋它的入帳紀錄、房子本身（含照片與文件檔案）。
    /// 其他還指著這間房子、但不在房子陣列裡的支出（例如手動連過去的管理費），只解除連結、不刪，
    /// 免得刪掉你沒預期的帳，也不會留下指向不存在房子的連結。
    static func deleteEstate(_ estate: RealEstate, financeStore: FinanceStore,
                             expenseStore: ExpenseStore, lifeStore: LifeStore) {
        let ids = linkedExpenseIds(of: estate)
        var bankIds = ids
        if let incomeId = estate.saleLinkedIncomeId { bankIds.insert(incomeId) }

        var expenses = expenseStore.expenses
        for exp in expenses where ids.contains(exp.id) {
            for name in exp.photoFileNames { Expense.deletePhoto(name) }
        }
        expenses.removeAll { ids.contains($0.id) }
        for i in expenses.indices where expenses[i].linkedRealEstateId == estate.id {
            expenses[i].linkedRealEstateId = nil
        }
        // [v25.669] 你按的刪除：記帳剛好只剩這間房子的帳、刪完變 0 筆也照存（整份變空的檢查不擋）
        expenseStore.allowingEmptySave {
            expenseStore.expenses = expenses
            if let incomeId = estate.saleLinkedIncomeId {
                lifeStore.forgetIncome(incomeId)   // [v25.703] 那筆收入的照片、關聯一起清
                expenseStore.incomes.removeAll { $0.id == incomeId }
            }
        }
        removeBankRecords(linkedTo: bankIds, lifeStore: lifeStore)
        VehicleMirrors.removeMirrors(of: ids, financeStore: financeStore)
        financeStore.deleteRealEstate(estate)
    }
}

// MARK: - 車子身上的記帳鏡像（v25.538）

/// 車子的 fixedExpenses／variableExpenses 是記帳支出的「鏡像」（linkedExpenseId 指回去）。
/// 以前只有變動／固定支出清單的左滑刪除會順手清它，記帳卡片刪除、電子發票撤銷匯入、
/// 刪房子連帶刪的支出都不清，車子這邊留下指向不存在支出的項目，每月養車照算。
/// 所有刪支出的路都呼叫這一個（ExpenseStore.delete 已經接上）。
enum VehicleMirrors {
    static func removeMirrors(of expenseIds: Set<UUID>, financeStore: FinanceStore = AppStores.finance) {
        guard !expenseIds.isEmpty else { return }
        func hit(_ id: UUID?) -> Bool { id.map { expenseIds.contains($0) } ?? false }
        var vehicles = financeStore.vehicles
        var changed = false
        for i in vehicles.indices {
            let before = vehicles[i].fixedExpenses.count + vehicles[i].variableExpenses.count
            vehicles[i].fixedExpenses.removeAll { hit($0.linkedExpenseId) }
            vehicles[i].variableExpenses.removeAll { hit($0.linkedExpenseId) }
            if vehicles[i].fixedExpenses.count + vehicles[i].variableExpenses.count != before { changed = true }
        }
        // 一次寫回：vehicles 的 didSet 會存檔＋同步
        if changed { financeStore.vehicles = vehicles }
    }
}

// MARK: - 刪整台車（v25.538）

/// 以前三個地方各寫一份刪車（列表左滑、卡片、編輯頁取消），都只刪鏡像連到的支出，
/// 不清銀行扣款紀錄，只靠 linkedVehicleId 連過來的支出變成指向不存在車子的孤兒；
/// 列表左滑還沒有確認框。現在收成一份，並讓你選要不要連記帳一起刪。
enum VehicleDeletion {
    enum Mode {
        /// 只刪車子：連到它的記帳支出留著，只是不再算在這台車（分類、度數照留，記帳統計不變）
        case unlinkOnly
        /// 連記帳一起刪：支出、收據照片、銀行扣款紀錄都刪
        case withExpenses
    }

    struct Summary {
        /// 連到這台車、記帳裡真的找得到的支出筆數
        let expenseCount: Int
        /// 照片紀錄（行照、保單、保養單…）的張數：兩種刪法都會刪
        let photoRecordCount: Int
        /// 那些支出附的收據照片：跟著支出走（只刪車子時留著）
        let receiptCount: Int
    }

    /// 這台車的支出：鏡像指到的，加上記帳裡 linkedVehicleId 指著它的
    static func linkedExpenseIds(of vehicle: Vehicle, expenses: [Expense]) -> Set<UUID> {
        var ids = Set<UUID>()
        vehicle.fixedExpenses.forEach { if let id = $0.linkedExpenseId { ids.insert(id) } }
        vehicle.variableExpenses.forEach { if let id = $0.linkedExpenseId { ids.insert(id) } }
        for e in expenses where e.linkedVehicleId == vehicle.id { ids.insert(e.id) }
        return ids
    }

    static func summary(of vehicle: Vehicle, expenseStore: ExpenseStore) -> Summary {
        let ids = linkedExpenseIds(of: vehicle, expenses: expenseStore.expenses)
        let linked = expenseStore.expenses.filter { ids.contains($0.id) }
        let receipts = linked.reduce(0) { $0 + $1.photoFileNames.count }
        let records = vehicle.photoRecords.reduce(0) { $0 + $1.photoFileNames.count }
        return Summary(expenseCount: linked.count, photoRecordCount: records, receiptCount: receipts)
    }

    /// 確認框的說明：先講兩顆都會刪的照片紀錄，再講兩顆的差別
    static func confirmMessage(_ s: Summary) -> String {
        var lines: [String] = []
        if s.photoRecordCount > 0 {
            lines.append("這台車的 \(s.photoRecordCount) 張照片紀錄（行照、保單、保養單…）兩種刪法都會刪掉。")
        }
        if s.expenseCount > 0 {
            let receipt = s.receiptCount > 0 ? "、\(s.receiptCount) 張收據" : ""
            lines.append("連到這台車的 \(s.expenseCount) 筆記帳支出：選「只刪車子」會留在記帳裡，只是不再算在這台車；選「連記帳一起刪」會連同銀行扣款紀錄\(receipt)一起刪掉。")
        }
        lines.append("不能復原。")
        return lines.joined(separator: "\n")
    }

    static func delete(_ vehicle: Vehicle, mode: Mode, financeStore: FinanceStore,
                       expenseStore: ExpenseStore, lifeStore: LifeStore) {
        let ids = linkedExpenseIds(of: vehicle, expenses: expenseStore.expenses)
        switch mode {
        case .withExpenses:
            RealEstateDeletion.removeExpenses(ids, expenseStore: expenseStore, lifeStore: lifeStore)
        case .unlinkOnly:
            // 只解除連結：子分類、度數、里程都留著，記帳那邊的「汽車 - 電費」統計不變
            var expenses = expenseStore.expenses
            var changed = false
            for i in expenses.indices where expenses[i].linkedVehicleId == vehicle.id {
                expenses[i].linkedVehicleId = nil
                changed = true
            }
            if changed { expenseStore.expenses = expenses }
        }
        // 車子本身（照片紀錄的檔案與 iCloud 備份一起刪）；鏡像跟著車子消失
        financeStore.deleteVehicle(vehicle)
    }
}
