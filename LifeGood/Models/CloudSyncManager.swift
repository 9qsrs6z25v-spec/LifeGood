import Foundation
import CloudKit
import Combine

/// 對外的同步開關 / 狀態 ObservableObject。
///
/// 介面與舊版 NSUbiquitousKeyValueStore 版本相容（`pushAll`、`push(key:)`、
/// `syncNow`、`isEnabled`、`isAccountAvailable`、`lastSyncDate`、`lastChangeReason`），
/// 底層改由 `CloudKitManager` 走 CloudKit Private Database。
final class CloudSyncManager: ObservableObject {
    static let shared = CloudSyncManager()

    // MARK: - 同步的 UserDefaults keys（含照片無法走 KV 的所有結構化資料）

    static let syncKeys: [String] = [
        // ExpenseStore
        "lifegood_expenses",
        // [v25.615] 記帳那筆的細項（地價稅、罰款…；ExpenseKindBook，ExpenseKinds.swift；單獨一個鍵：還沒更新的 iPad 不認得、不會碰。
        // Expense 一個欄位都沒加。收到增量更新時 ExpenseKindStore.reloadFromCloud 照 id＋updatedAt 合併，不整包換掉；第一次同步〔合併〕見 resolveInitialSync）
        "lifegood_expense_kinds_v1",
        // [v25.634] 分帳（我請／要還我、每人多少、還款；ExpenseSplitBook，ExpenseSplits.swift）；舊版不認得這個鍵＝不碰。
        // Expense 一個欄位都沒加。收到增量更新時 ExpenseSplitStore.reloadFromCloud 一個人一個人合併，不整包換掉；第一次同步〔合併〕見 resolveInitialSync）
        "lifegood_expense_splits_v1",
        "lifegood_incomes",
        "lifegood_currency_rates",
        // FinanceStore
        "lifegood_insurances",
        "lifegood_stocks",
        "lifegood_vehicles",
        "lifegood_realestates",
        // [v25.622] 每一期水電的度數、計費期間（UtilityReadingBook，UtilityReadings.swift）；單獨一個鍵：還沒更新的 iPad 不認得、不會碰。
        // UtilityPayment／RealEstate 一個欄位都沒加。收到增量更新時 UtilityReadingStore.reloadFromCloud 照 id＋updatedAt 合併，不整包換掉；第一次同步〔合併〕見 resolveInitialSync）
        "lifegood_utility_readings_v1",
        // LifeStore
        "life_profile",
        "life_family",
        "life_milestones",
        "life_relationships",
        "life_pets",
        "life_schedules",
        "life_subordinates",
        "life_departments",
        "life_grade_titles",
        "life_business_cards",
        "life_personal_events",
        "life_org_people",
        "life_health_profile",
        "life_family_tasks",
        "life_equipment_pool",
        "life_performance_ballots",
        "life_workouts",
        "life_company_sites",
        "life_trip_plans",
        // [v25.553] 健康頁的設定（看板主角、每週目標）
        "life_workout_prefs",
        // [v25.554] Apple 健康的帳（不再帶進來的編號、兩筆都留、舊紀錄先不要接回）
        "life_workout_health",
        // [v25.557] 請假週（單獨一個鍵：還沒更新的 iPad 不會把它蓋掉）
        "life_workout_leave",
        // [v25.563] 財富帳本（同上，單獨一個鍵：扣款帳戶的歷史、說明過的事…；WealthBook.swift）
        "life_wealth_book_v1",
        // [v25.566] 財富帳本・定存那一包（單獨一個鍵：v25.563–565 的 iPad 存帳本會洗掉它不認得的欄位，這個鍵它不碰）
        "life_wealth_deposits_v1",
        // [v25.568] 號碼密文那一包（有效期限、保單號碼、票證號；只有密文。同上，單獨一個鍵：25.564–567 的 iPad 存帳本會洗掉它不認得的欄位）
        "life_wealth_vault_v1",
        // [v25.575] 定期轉帳那一包（WealthTransferBook；單獨一個鍵：還沒更新的 iPad 不認得、不會碰。你和太太各加各的：
        // 收到增量更新時 LifeStore.reloadFromCloud 照 id＋updatedAt 合併，不整包換掉）
        "life_wealth_transfers_v1",
        // [v25.589] 轉組織 v0b：一筆一筆換人時「交出去時已逾期」的帳（OrgHandoffBook；單獨一個鍵：還沒更新的 iPad 不認得、不會碰。
        // 兩台各換各的人：收到增量更新時 LifeStore.reloadFromCloud 照 id 取聯集，不整包換掉）
        "life_org_handoffs_v1",
        // [v25.590] 轉組織 v1a-1：交接單（OrgMoveBook；單獨一個鍵：還沒更新的 iPad 不認得、不會碰。
        // 兩台各改一列：收到增量更新時 LifeStore.reloadFromCloud 逐張、逐列合併，不整包換掉）
        "life_org_moves_v1",
        // [v25.598] 轉組織 v5：組織重整（部門改名、合併、拆成兩個）、我自己調動（OrgReorgBook；單獨一個鍵：還沒更新的 iPad 不認得、不會碰。
        // 「已併入」不加在部門上。兩台各做各的：收到增量更新時 LifeStore.reloadFromCloud 照 id 各取後改的，不整包換掉）
        "life_org_reorgs_v1",
        // [v25.599] 職能雷達 v1a-1：職能項目設定（CompetencySetupBook）、評分（CompetencyRatingBook）。單獨兩個鍵：還沒更新的 iPad 不認得、不會碰；
        // 部屬身上一個欄位都沒加。收到增量更新時 LifeStore.reloadFromCloud 照 id 合併（評分同一張逐格），第一次同步〔合併〕見 resolveInitialSync
        "life_competency_setup_v1",
        "life_competency_ratings_v1",
        // [v25.643] 機台停用（EquipmentStatus，LifeStore.swift 檔尾；單獨一個鍵：還沒更新的 iPhone／iPad 不認得、不會碰。ManagedEquipment 一個欄位都沒加。
        // 收到增量更新時 LifeStore.reloadFromCloud 照 id＋updatedAt 合併；最上層是陣列，第一次同步〔合併〕走 mergeBlob 照 id 合）
        EquipmentStatus.syncKey,
        // [v25.568] 給網頁版的財富數字（WealthWebFacts：App 算好寫的，網頁版照讀；App 自己不讀。只有合計、暱稱、後 4 碼，沒有完整號碼、有效期限）
        "life_wealth_facts_v1",
        // 股票每週市值快照（英雄卡背景折線）：同步安全性依賴「先拉後推」順序——
        // 少用的裝置會先拉到主力機的完整歷史，記錄本週快照時是在完整清單上加點再推回，
        // 歷史只增不減；不需自訂合併邏輯
        "stock_value_weekly_history",
        // [v25.527] 理財每個月的淨資產（FinanceHistory.key）：同上，先拉後推、歷史只增不減
        "finance_month_records_v1",
        // 進階設定＋AI 供應商選擇的打包 blob（KV 機制只搬 Data，散裝 Double/Int/Bool
        // 由 AppPreferenceSync 推送前打包／拉取後解包）
        AppPreferenceSync.blobKey
    ]

    private static let enabledKey = "icloud_sync_enabled"
    private static let lastSyncKey = "icloud_last_sync_date"

    // MARK: - Published State

    // isEnabled 只在主執行緒被寫入（Settings Toggle／init），但 PhotoCloudSync.upload/delete
    // 會從背景執行緒（Task.detached 的相片壓縮／上傳流程）讀取，@Published 本身不保證跨執行緒讀寫安全。
    // 比照 CloudKitManager.accountStatus 既有的 NSLock 鏡射寫法，另存一份鎖保護的鏡像值供背景執行緒讀取。
    private let isEnabledLock = NSLock()
    private var _isEnabledThreadSafe: Bool = false
    var isEnabledThreadSafe: Bool {
        isEnabledLock.lock(); defer { isEnabledLock.unlock() }
        return _isEnabledThreadSafe
    }

    @Published var isEnabled: Bool {
        didSet {
            isEnabledLock.lock(); _isEnabledThreadSafe = isEnabled; isEnabledLock.unlock()
            // [v25.669] 解鎖後重讀開關（reloadSettingsIfLoadedLocked）：只是把存著的值讀回來，不寫回、不開始第一次同步
            if reloadingSettings { return }
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled {
                beginInitialSync()
            }
        }
    }

    /// [v25.669] 開關是在資料檔鎖著時讀的（手機重開機還沒解鎖：讀到 false，這一整個 App 行程都當作沒開同步）
    private var settingsLoadedLocked = false
    /// [v25.669] 重讀開關中：isEnabled 的 didSet 不寫回、不開始第一次同步
    private var reloadingSettings = false

    /// [v25.669] 解鎖了（DataGuard.reloadStoresIfNeeded）：鎖著時讀的開關、上次同步時間重讀一次
    func reloadSettingsIfLoadedLocked() {
        guard settingsLoadedLocked, !DataGuard.defaultsLocked else { return }
        settingsLoadedLocked = false
        reloadingSettings = true
        isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        reloadingSettings = false
        if let date = UserDefaults.standard.object(forKey: Self.lastSyncKey) as? Date {
            lastSyncDate = date
        }
    }

    /// 首次開啟同步、且雲端已有資料時的待決狀態（由 SettingsView 跳出選項詢問使用者）
    @Published var pendingInitialSync: InitialSyncInfo? = nil

    struct InitialSyncInfo: Identifiable {
        let id = UUID()
        let cloudItemCount: Int        // 雲端目前約有幾筆資料（給使用者參考）
        let cloudBlobs: [String: Data] // 預讀到的雲端資料（用於覆蓋／合併）
    }

    enum InitialSyncChoice {
        case overwriteCloud   // 以這台覆蓋雲端
        case overwriteLocal   // 以雲端覆蓋這台
        case mergeLocalWins   // 合併，重複以本機為準
        case mergeCloudWins   // 合併，重複以雲端為準
    }

    // 防抖：2 秒內多次 pushAll() 合併為一次
    private var pushDebounceTimer: Timer?
    // 防止並行 sync：syncNow + onChange(scenePhase) 同時觸發時只執行一次
    // 改為 @Published：讓設定頁「立即同步」按鈕能顯示同步中轉圈（先前是私有變數，
    // 按下去毫無視覺回饋，使用者回報「不太有按鈕感覺」）。
    // didSet 看門狗：使用者回報「同步中…」跨日不結束——任何一條路徑的 completion 沒回來
    // （網路中斷、系統掛起操作），isSyncing 就永遠卡 true，之後所有同步（含手動立即同步）
    // 都被 guard 跳過，整個同步系統死鎖。改為旗標升起自動起 3 分鐘看門狗，逾時強制重置。
    @Published private(set) var isSyncing = false {
        didSet {
            if isSyncing { armSyncWatchdog() }
            else {
                syncWatchdogTimer?.invalidate(); syncWatchdogTimer = nil
                syncProgressText = nil
            }
        }
    }
    /// 上傳進度文字（例「上傳照片 12/87」）；供設定頁「同步中…」列顯示即時進度
    @Published private(set) var syncProgressText: String?
    private var syncWatchdogTimer: Timer?

    /// isSyncing 升起後 3 分鐘未落下即強制重置（等待「覆蓋/合併」使用者選擇屬合法長等待，
    /// 另給 10 分鐘，仍未選擇視為放棄、關回同步開關避免永久卡死）。
    private func armSyncWatchdog() {
        syncWatchdogTimer?.invalidate()
        syncWatchdogTimer = Timer.scheduledTimer(withTimeInterval: 180, repeats: false) { [weak self] _ in
            guard let self, self.isSyncing else { return }
            if self.pendingInitialSync != nil {
                self.syncWatchdogTimer = Timer.scheduledTimer(withTimeInterval: 600, repeats: false) { [weak self] _ in
                    guard let self, self.isSyncing, self.pendingInitialSync != nil else { return }
                    self.cancelInitialSync()
                    self.setSyncError("雲端整合選擇逾時未完成，同步已暫停。重新開啟「啟用 iCloud 同步」即可再次選擇。")
                }
                return
            }
            self.isSyncing = false
            // 同步取消進行中的照片上傳迴圈，避免下一輪「立即同步」與殘留迴圈疊加
            CloudKitManager.shared.cancelPhotoSweep()
            self.setSyncError("同步逾時（超過 3 分鐘無回應），已自動重置。請再按一次「立即同步」。")
        }
    }

    @Published private(set) var isAccountAvailable: Bool = false
    @Published private(set) var lastSyncDate: Date?
    @Published private(set) var lastChangeReason: ChangeReason = .none
    /// 最近一次 CloudKit 失敗的可讀訊息（成功同步後清空）；給 SettingsView 顯示
    @Published private(set) var lastErrorMessage: String?

    enum ChangeReason: String {
        case none = ""
        case serverChange = "從 iCloud 收到更新"
        case initialSync = "初次同步完成"
        case quotaViolation = "超過 iCloud 配額"
        case accountChange = "iCloud 帳號已變更"
    }

    // MARK: - Init

    private init() {
        self.settingsLoadedLocked = DataGuard.defaultsLocked   // [v25.669]
        self.isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        if let date = UserDefaults.standard.object(forKey: Self.lastSyncKey) as? Date {
            self.lastSyncDate = date
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAccountStatusChanged),
            name: CloudKitManager.accountStatusDidChangeNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleKVChanges(_:)),
            name: CloudKitManager.didPullKVChangesNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePhotoChanges(_:)),
            name: CloudKitManager.didPullPhotoChangesNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSyncError(_:)),
            name: CloudKitManager.didEncounterErrorNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSyncProgress(_:)),
            name: CloudKitManager.syncProgressNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleSharingStateChanged(_:)),
            name: CloudKitManager.sharingStateDidChangeNotification,
            object: nil
        )

        // 啟動時取一次帳號狀態
        CloudKitManager.shared.refreshAccountStatus { [weak self] status in
            self?.updateAccountStatus(status)
        }
    }

    // MARK: - Account

    func updateAccountStatus() {
        CloudKitManager.shared.refreshAccountStatus { [weak self] status in
            self?.updateAccountStatus(status)
        }
    }

    private func updateAccountStatus(_ status: CKAccountStatus) {
        let avail = (status == .available)
        DispatchQueue.main.async { [weak self] in
            self?.isAccountAvailable = avail
        }
    }

    /// 上傳進度：更新顯示文字，並「餵看門狗」——首次全量上傳幾百張照片
    /// 合法地超過 3 分鐘，只要進度仍在推進就不該被看門狗誤判為卡死強制重置。
    @objc private func handleSyncProgress(_ note: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.syncProgressText = note.userInfo?["text"] as? String
            if self.isSyncing, self.syncProgressText != nil { self.armSyncWatchdog() }
        }
    }

    /// 共享狀態變更（接受邀請／退出共享）：資料區已切換（共享 zone ↔ 自己的 zone），
    /// 重跑「覆蓋/合併」初始流程，讓使用者決定本機資料與新資料區的整合方式。
    @objc private func handleSharingStateChanged(_ note: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let joined = (note.userInfo?["joined"] as? Bool) ?? false
            // 未開同步的裝置：接受邀請視同想要同步，自動開啟開關再走初始流程
            if joined, !self.isEnabled { self.isEnabled = true }
            guard self.isEnabled, self.isAccountAvailable else { return }
            self.forceResetSyncState()
            self.lastErrorMessage = nil
            self.repromptInitialSync()
        }
    }

    @objc private func handleAccountStatusChanged() {
        let status = CloudKitManager.shared.accountStatus
        updateAccountStatus(status)
        DispatchQueue.main.async { [weak self] in
            self?.lastChangeReason = .accountChange
        }
    }

    // MARK: - Push（給 Stores 呼叫）

    /// 單一 key 的變更推送至 iCloud（不走 2 秒防抖，已無外部呼叫者；保留為 private 防止繞過節流）
    private func push(key: String) {
        guard isEnabled, isAccountAvailable else { return }
        guard Self.syncKeys.contains(key) else { return }
        if let data = UserDefaults.standard.data(forKey: key) {
            CloudKitManager.shared.pushKV(key: key, data: data) { [weak self] _ in
                self?.markSynced()
            }
        }
    }

    /// 任何 Store 的 save() 都會觸發：2 秒防抖後將所有 sync key 一次推送
    /// 可從任意執行緒呼叫；@Published 屬性的讀寫統一在主執行緒完成，避免資料競態。
    func pushAll() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, self.isEnabled, self.isAccountAvailable else { return }
            self.pushDebounceTimer?.invalidate()
            self.pushDebounceTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: false) { [weak self] _ in
                self?.flushPushAll()
            }
        }
    }

    private func flushPushAll() {
        // isSyncing 期間跳過：避免與進行中的 performSync 並行打同一批 key 導致 serverRecordChanged 衝突
        guard isEnabled, isAccountAvailable, !isSyncing else { return }
        isSyncing = true
        CloudKitManager.shared.pushAllKV(keys: Self.syncKeys) { [weak self] allOK in
            // 只在全部 key 都推送成功才 markSynced()，避免失敗的一輪被誤標為已同步
            // （清空 lastErrorMessage、更新 lastSyncDate，讓 UI 誤以為已同步且延後下次重試）。
            self?.isSyncing = false
            if allOK { self?.markSynced() }
        }
    }

    /// 手動再跑一次「覆蓋／合併」選擇流程（即使已啟用同步），方便日後重新統一兩端資料
    func repromptInitialSync() {
        guard isAccountAvailable else { return }
        beginInitialSync()
    }

    /// 開啟同步時：建立 zone/subscription，非破壞性預讀雲端。
    /// - 雲端沒資料 → 直接把本機推上去（種子）。
    /// - 雲端已有資料 → 設定 pendingInitialSync，由 UI 詢問使用者要覆蓋還是合併。
    ///
    /// 全程以 isSyncing 守衛：避免使用者連續點擊「立即同步」與「重新選擇同步方式」時，
    /// 此流程與 performSync() 並行打同一批 key 造成 serverRecordChanged 衝突。
    private func beginInitialSync() {
        guard !isSyncing else { return }
        isSyncing = true
        CloudKitManager.shared.bootstrap { [weak self] ok in
            // bootstrap completion 可能由 CloudKit 背景佇列呼叫，
            // 強制回主執行緒再修改 isSyncing，避免競態條件
            DispatchQueue.main.async { [weak self] in
                guard let self = self, ok else { self?.isSyncing = false; return }
                CloudKitManager.shared.fetchAllKVToMemory { [weak self] cloudBlobs in
                    guard let self = self else { return }
                    let count = Self.itemCount(cloudBlobs)
                    if count == 0 {
                        // 雲端沒資料：把本機推上去當種子，不需詢問
                        CloudKitManager.shared.pushAllKV(keys: Self.syncKeys) { [weak self] pushOK in
                            CloudKitManager.shared.uploadAllLocalPhotos {
                                self?.isSyncing = false
                                if pushOK { self?.markSynced() }
                                DispatchQueue.main.async { [weak self] in self?.lastChangeReason = .initialSync }
                            }
                        }
                    } else {
                        // 保持 isSyncing = true 直到使用者做出覆蓋／合併選擇（resolveInitialSync）
                        // 或取消（cancelInitialSync），避免決策期間被自動同步搶跑。
                        DispatchQueue.main.async { [weak self] in
                            self?.pendingInitialSync = InitialSyncInfo(cloudItemCount: count, cloudBlobs: cloudBlobs)
                        }
                    }
                }
            }
        }
    }

    /// 使用者在首次同步選項中做出選擇後執行
    func resolveInitialSync(_ choice: InitialSyncChoice) {
        let cloudBlobs = pendingInitialSync?.cloudBlobs ?? [:]
        pendingInitialSync = nil
        let defaults = UserDefaults.standard

        switch choice {
        case .overwriteCloud:
            // 用本機覆蓋雲端：本機不動，下方直接 push 即可
            break
        case .overwriteLocal:
            // 用雲端覆蓋本機：把預讀到的雲端資料寫回本機，再通知各 Store 重載
            // 雲端從未寫入過的 key（例如另一台裝置從未使用過的資料類別）也要一併清空本機，
            // 否則「覆蓋本機」只會覆蓋雲端已有的類別，其餘本機舊資料會殘留並在下方 pushAllKV 時被誤傳回雲端。
            for key in Self.syncKeys {
                if let data = cloudBlobs[key] {
                    defaults.set(data, forKey: key)
                } else {
                    defaults.removeObject(forKey: key)
                }
            }
            NotificationCenter.default.post(name: .cloudSyncDidPullChanges, object: nil)
        case .mergeLocalWins, .mergeCloudWins:
            let localWins = (choice == .mergeLocalWins)
            let keys = Set(Self.syncKeys).union(cloudBlobs.keys)
            for key in keys {
                // [v25.599 職能雷達 v1a-1] 這兩個鍵最上層是物件（Book），mergeBlob 會整包留勝方、另一邊的評分不見：
                // 解成 Book 逐筆（評分逐格）合併；解不開、或有一邊格式比這台新才退回原本的 mergeBlob（judge §2.4 第 7 處）。
                // 要退回這一件：刪這個 if 與 else 那一層
                if CompetencySync.handles(key),
                   let merged = CompetencySync.mergeInitialBlob(key: key, local: defaults.data(forKey: key),
                                                                cloud: cloudBlobs[key], localWins: localWins) {
                    defaults.set(merged, forKey: key)
                // [v25.615] 記帳的細項那一包最上層也是物件：照 id 合併（ExpenseKindSync；解不開才退回 mergeBlob）。要退回這一件：刪這個 else if
                } else if ExpenseKindSync.handles(key),
                          let merged = ExpenseKindSync.mergeInitialBlob(local: defaults.data(forKey: key),
                                                                        cloud: cloudBlobs[key], localWins: localWins) {
                    defaults.set(merged, forKey: key)
                // [v25.622] 水電度數那一包最上層也是物件：照 id 合併（UtilityReadingSync；解不開才退回 mergeBlob）。要退回這一件：刪這個 else if
                } else if UtilityReadingSync.handles(key),
                          let merged = UtilityReadingSync.mergeInitialBlob(local: defaults.data(forKey: key),
                                                                           cloud: cloudBlobs[key], localWins: localWins) {
                    defaults.set(merged, forKey: key)
                // [v25.634] 分帳那一包最上層也是物件：一個人一個人合併（ExpenseSplitSync；解不開才退回 mergeBlob）。要退回這一件：刪這個 else if
                } else if ExpenseSplitSync.handles(key),
                          let merged = ExpenseSplitSync.mergeInitialBlob(local: defaults.data(forKey: key),
                                                                         cloud: cloudBlobs[key], localWins: localWins) {
                    defaults.set(merged, forKey: key)
                } else if let merged = Self.mergeBlob(local: defaults.data(forKey: key),
                                                      cloud: cloudBlobs[key],
                                                      localWins: localWins) {
                    defaults.set(merged, forKey: key)
                }
            }
            NotificationCenter.default.post(name: .cloudSyncDidPullChanges, object: nil)
        }

        // 「以雲端覆蓋本機」時先清空前綴託管的命名空間：unpack() 在雲端沒有 blob 時
        // 會直接 return，本機的樣式覆寫會原封不動留下、再被下方 pushAllKV 推回雲端。
        if choice == .overwriteLocal { HeroStyleStore.shared.resetNamespace() }
        // 覆蓋本機／合併後：進階設定 blob 也可能剛被雲端值覆蓋，解包回散裝鍵
        AppPreferenceSync.unpack()

        // 把（覆蓋／合併後的）本機資料推回雲端，並上傳本機照片
        isSyncing = true
        CloudKitManager.shared.pushAllKV(keys: Self.syncKeys) { [weak self] pushOK in
            CloudKitManager.shared.uploadAllLocalPhotos {
                self?.isSyncing = false
                if pushOK { self?.markSynced() }
                DispatchQueue.main.async { [weak self] in self?.lastChangeReason = .initialSync }
            }
        }
    }

    /// 使用者在首次同步選項中取消 → 關回同步開關
    func cancelInitialSync() {
        pendingInitialSync = nil
        isSyncing = false
        isEnabled = false
    }

    /// 計算一批 KV blob 內的資料筆數：陣列型 blob 加總元素數；
    /// 非陣列（物件型，如 life_profile／life_health_profile 為單一 Codable struct）
    /// 只要能解出非空物件就算 1 筆，避免被誤判為「雲端沒資料」而略過覆蓋／合併詢問、
    /// 靜默把本機資料當種子推上去覆蓋雲端既有資料。
    static func itemCount(_ blobs: [String: Data]) -> Int {
        var n = 0
        for (_, data) in blobs {
            if let arr = (try? JSONSerialization.jsonObject(with: data)) as? [Any] {
                n += arr.count
            } else if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], !obj.isEmpty {
                n += 1
            }
        }
        return n
    }

    /// 以 id 為鍵合併兩個陣列型 KV blob；重複的同一筆由 localWins 決定以哪邊為準。
    /// 非陣列（設定類）blob 無法逐筆合併，直接採用勝方版本。
    static func mergeBlob(local: Data?, cloud: Data?, localWins: Bool) -> Data? {
        func arr(_ d: Data?) -> [[String: Any]]? {
            guard let d else { return nil }
            return (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]]
        }
        guard let localArr = arr(local), let cloudArr = arr(cloud) else {
            // 其中一邊不是物件陣列 → 用勝方資料
            return localWins ? (local ?? cloud) : (cloud ?? local)
        }
        func idOf(_ o: [String: Any]) -> String? {
            if let s = o["id"] as? String { return s }
            if let n = o["id"] as? NSNumber { return n.stringValue }
            return nil
        }
        var byId: [String: [String: Any]] = [:]
        var order: [String] = []
        let loserFirst = localWins ? cloudArr : localArr
        let winnerSecond = localWins ? localArr : cloudArr
        for o in loserFirst { if let i = idOf(o) { if byId[i] == nil { order.append(i) }; byId[i] = o } }
        for o in winnerSecond { if let i = idOf(o) { if byId[i] == nil { order.append(i) }; byId[i] = o } }
        let merged = order.compactMap { byId[$0] }
        return try? JSONSerialization.data(withJSONObject: merged)
    }

    /// 手動觸發同步：刷新帳號狀態 → 拉取 → 推送
    /// 開放給「使用者明確要求同步」用的入口；忽略節流
    func syncNow() {
        performSync(force: true)
    }

    /// 給 scenePhase 變動時自動觸發的入口：30 秒內已同步過就跳過，
    /// 避免使用者快速切換 App 時頻繁拉雲端造成畫面閃爍
    func syncNowIfDue() {
        performSync(force: false)
    }

    private func performSync(force: Bool) {
        guard !isSyncing else { return }
        if !force, let last = lastSyncDate,
           Date().timeIntervalSince(last) < 30 {
            // 30 秒內已同步，跳過
            return
        }
        isSyncing = true
        CloudKitManager.shared.refreshAccountStatus { [weak self] status in
            guard let self = self else { return }
            self.updateAccountStatus(status)
            guard status == .available, self.isEnabled else {
                // refreshAccountStatus 已確保回到主執行緒
                if self.isEnabled {
                    self.setSyncError("iCloud 帳號不可用，同步中止。請到 設定 → Apple ID → iCloud 確認已登入並開啟 LifeGood。")
                }
                self.isSyncing = false
                return
            }
            CloudKitManager.shared.bootstrap { [weak self] ok in
                // bootstrap completion 可能由 CloudKit 背景佇列呼叫，
                // 強制回主執行緒再修改 isSyncing，避免競態條件
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    guard ok else {
                        self.setSyncError("iCloud 初始化失敗（建立資料區/拉取變更），請稍後再試。")
                        self.isSyncing = false
                        return
                    }
                    CloudKitManager.shared.fetchChanges { [weak self] ok in
                        // [v25.592 轉組織 v1b] 這一輪拉完了（不管有沒有變更）：轉組織到期那天「這一輪 iCloud 拉取成功」才自動改部門
                        //（OrgMoveDueCenter；judge §7 v1b）。下一個 runloop 才發：排在各 Store 收到 .cloudSyncDidPullChanges 重新載入之後。
                        // 要退回這一件：刪這三行
                        DispatchQueue.main.async {
                            NotificationCenter.default.post(name: .cloudSyncDidFinishPull, object: nil, userInfo: ["ok": ok])
                        }
                        // fetchChanges completion 已保證在主執行緒執行，直接重置旗標
                        // 拉取失敗時不推送：避免以過期本地資料覆蓋雲端（潛在資料遺失）
                        guard ok else {
                            self?.setSyncError("拉取雲端變更失敗，本次未推送（避免以過期資料覆蓋雲端）。")
                            self?.isSyncing = false
                            return
                        }
                        // 等 push／上傳實際完成才重置 isSyncing、且只在全部成功時才 markSynced()，
                        // 避免失敗的一輪被誤標為已同步（清空錯誤訊息、讓 30 秒節流延後下次重試）。
                        CloudKitManager.shared.pushAllKV(keys: Self.syncKeys) { [weak self] pushOK in
                            CloudKitManager.shared.uploadAllLocalPhotos {
                                self?.isSyncing = false
                                if pushOK { self?.markSynced() }
                                else { self?.setSyncError("部分資料推送失敗，請稍後再按一次「立即同步」。") }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Pull（被 CloudKitManager 通知）

    @objc private func handleKVChanges(_ note: Notification) {
        // 必須在主執行緒發送通知，避免各 Store 的 reloadFromCloud 在背景執行緒
        // 修改 @Published 屬性造成競態條件
        // 附帶轉發 CloudKitManager 算出的實際變更 key（userInfo["keys"]），讓各 Store 只在
        // 自己負責的 key 有異動時才 load()，避免任一 Store 的雲端變更都讓所有 Store 全量重載、
        // 觸發不相關畫面（圖表／組織圖／行事曆等）不必要的重繪與進場動畫重播。
        let keys = note.userInfo?["keys"] as? [String]
        // 進階設定 blob 從雲端更新：解包回散裝 @AppStorage 鍵，畫面即時生效
        if keys == nil || keys?.contains(AppPreferenceSync.blobKey) == true {
            AppPreferenceSync.unpack()
        }
        DispatchQueue.main.async { [weak self] in
            self?.lastChangeReason = .serverChange
            self?.markSynced()
            var userInfo: [AnyHashable: Any]? = nil
            if let keys { userInfo = ["keys": keys] }
            NotificationCenter.default.post(name: .cloudSyncDidPullChanges, object: nil, userInfo: userInfo)
        }
    }

    private static let errorTimeFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()

    @objc private func handleSyncError(_ note: Notification) {
        let msg = note.userInfo?["message"] as? String
        DispatchQueue.main.async { [weak self] in
            // 帶上發生時間：讓使用者能分辨「同步錯誤」列顯示的是剛剛的錯誤還是舊殘留
            self?.lastErrorMessage = msg.map { "[\(Self.errorTimeFmt.string(from: Date()))] \($0)" }
        }
    }

    @objc private func handlePhotoChanges(_ note: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.lastChangeReason = .serverChange
            self?.markSynced()
            NotificationCenter.default.post(name: .cloudSyncPhotosDidUpdate, object: nil)
        }
    }

    // MARK: - Helpers

    /// 手動強制重置同步狀態：給設定頁「同步中」列的「重置」按鈕使用。
    /// 看門狗（3 分鐘）之外的即時逃生口——任何未知路徑卡住 isSyncing 都能立即解鎖。
    func forceResetSyncState() {
        pendingInitialSync = nil
        isSyncing = false
        // 真正取消進行中的照片上傳迴圈：先前重置只放下旗標、舊迴圈仍在背景跑，
        // 再按「立即同步」會疊上第二輪，兩組進度數字交錯跳動且照片重複上傳
        CloudKitManager.shared.cancelPhotoSweep()
        setSyncError("已手動重置同步狀態，請再按一次「立即同步」。")
    }

    /// 同步中止/失敗時把原因寫進 lastErrorMessage（設定頁「同步錯誤」列會顯示），
    /// 取代先前 guard 直接 return 的靜默失敗——按了立即同步卻毫無動靜、無從診斷。
    private func setSyncError(_ message: String) {
        let stamped = "[\(Self.errorTimeFmt.string(from: Date()))] \(message)"
        if Thread.isMainThread { lastErrorMessage = stamped }
        else { DispatchQueue.main.async { self.lastErrorMessage = stamped } }
    }

    private func markSynced() {
        let now = Date()
        // @Published 屬性與 UserDefaults 必須在同一執行緒/批次寫入，
        // 避免非主執行緒路徑下 UserDefaults 先更新完畢、lastSyncDate 尚未更新，
        // 導致 syncNowIfDue 在空窗內讀到舊值而誤觸一次完整同步。
        if Thread.isMainThread {
            lastSyncDate = now
            lastErrorMessage = nil
            UserDefaults.standard.set(now, forKey: Self.lastSyncKey)
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.lastSyncDate = now
                self?.lastErrorMessage = nil
                UserDefaults.standard.set(now, forKey: Self.lastSyncKey)
            }
        }
    }
}

extension Notification.Name {
    /// iCloud 拉到結構化資料變更後發送，Store 收到應重新從 UserDefaults 載入
    static let cloudSyncDidPullChanges = Notification.Name("cloudSyncDidPullChanges")
    /// iCloud 拉到照片變更後發送，UI 需重新載入圖片
    static let cloudSyncPhotosDidUpdate = Notification.Name("cloudSyncPhotosDidUpdate")
    /// [v25.592 轉組織 v1b] 手動／回前景的那一輪拉取做完了（不管有沒有變更；userInfo["ok"]＝拉取成功）。
    /// 在 .cloudSyncDidPullChanges 之後才發（各 Store 已經載入新的資料）
    static let cloudSyncDidFinishPull = Notification.Name("cloudSyncDidFinishPull")
}

// MARK: - 進階設定／AI 偏好打包同步

/// KV 同步機制只搬「Data 型別」的 UserDefaults 值，@AppStorage 的散裝
/// Double/Int/Bool/String（進階設定的模板參數、AI 供應商選擇）不會被搬。
/// 解法：打包成單一 JSON blob 進 syncKeys——每次推送前（CloudKitManager.pushAllKV
/// 開頭）打包、拉取到 blob 變更後（handleKVChanges／resolveInitialSync）解包。
/// 衝突語意：最後推送者贏（模板偏好可容忍）。
/// 注意：AI 的 API Key 存 Keychain、不進此 blob——Key 走 iCloud 鑰匙圈
/// （kSecAttrSynchronizable）同步，端對端加密且不進 App 的 CloudKit 資料區。
enum AppPreferenceSync {
    static let blobKey = "app_preferences_blob_v1"

    /// 要同步的散裝偏好鍵（新增進階設定參數時記得補進來）
    static let scalarKeys: [String] = [
        // 趨勢曲線模板
        "hero_trend_point_count", "hero_trend_opacity", "hero_trend_line_width",
        "hero_trend_blur", "hero_trend_left_pos", "hero_trend_right_pos",
        "hero_trend_rot_x", "hero_trend_rot_y", "hero_trend_rot_z",
        "hero_trend_end_opacity", "hero_trend_show_end_label",
        // 股票量柱
        "hero_volume_bar_opacity",
        // 英雄卡樣式
        "hero_card_corner_radius", "hero_card_bokeh", "hero_card_shine",
        "hero_card_shadow", "hero_card_kpi_value_size",
        // 法人連續買超天數
        "inst_streak_days",
        // [v25.376] 部屬評分權重（進階設定 → 評分權重）。
        // 這些鍵一直漏在同步之外：同一個部屬在 iPhone 與 iPad 上會算出不同的
        // 主動性／潛力分數。v25.372 之後績效互評的最終分數也吃綜合分數，
        // 兩台裝置連「評分加總」的名次都可能不一樣，所以一定要跟著走。
        "score_act_base", "score_act_task", "score_act_item", "score_act_meeting_owner",
        "score_act_report", "score_act_mention", "score_act_side_role",
        "score_act_leave_per8h", "score_act_overdue",
        "score_pot_base", "score_pot_ach", "score_pot_pro", "score_pot_imp",
        "score_pot_con", "score_pot_fault", "score_pot_miss_minor",
        "score_pot_miss_normal", "score_pot_miss_severe",
        // [v25.376] 績效互評：我自己評分時採用的職等（決定我那張票的權重）。
        // 草稿階段就要一致，不然同一張票在另一台裝置上的權重會不同。
        "perf_self_grade_id",
        // 語音 AI 助手：供應商選擇（API Key 走 iCloud 鑰匙圈，不在此）
        "LifeGood.ai.activeProvider"
    ]

    /// 前綴託管的命名空間：整片掃描搬運，不逐把列舉。
    /// 英雄卡樣式（hs.）的鍵數是「24 卡 × 8 項」量級，硬列舉必爆炸。
    static let managedPrefixes = ["hs."]
    /// blob 內宣告本次推送涵蓋哪些前綴——舊版 App 推的 blob 沒有這把，
    /// 解包端據此判斷「可不可以刪本機多出來的鍵」（墓碑語意）
    private static let markerKey = "__managedPrefixes"

    /// 推送前呼叫：把散裝值打包成 blob。內容沒變就不重寫，
    /// 避免每輪同步都讓 blob 變髒、觸發無謂推送。
    static func pack() {
        let d = UserDefaults.standard
        var dict: [String: Any] = [:]
        for k in scalarKeys {
            if let v = d.object(forKey: k), v is NSNumber || v is String {
                dict[k] = v
            }
        }
        // 前綴託管的鍵整片收進來（dictionaryRepresentation 全程只呼叫一次）
        let all = d.dictionaryRepresentation()
        for (k, v) in all where managedPrefixes.contains(where: k.hasPrefix) {
            if v is NSNumber || v is String { dict[k] = v }
        }
        dict[markerKey] = managedPrefixes
        guard let data = try? JSONSerialization.data(withJSONObject: dict,
                                                     options: [.sortedKeys]) else { return }
        if d.data(forKey: blobKey) != data {
            d.set(data, forKey: blobKey)
        }
    }

    /// 拉取到 blob 變更後呼叫：解包回散裝鍵（值相同不重寫，畫面即時生效）
    static func unpack() {
        let d = UserDefaults.standard
        guard let data = d.data(forKey: blobKey),
              let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            HeroStyleStore.shared.invalidate()
            return
        }
        // 墓碑語意：對方有宣告同一前綴，才刪本機多出來的鍵——
        // 「取消覆寫」是刪鍵，沒有這段就同步不過去。舊版 App 的 blob 沒有 marker，
        // 只做加法、不會把新版的覆寫整片清光。
        let peer = (dict[markerKey] as? [String]) ?? []
        let all = d.dictionaryRepresentation()
        for pre in managedPrefixes where peer.contains(pre) {
            let incoming = Set(dict.keys.filter { $0.hasPrefix(pre) })
            for k in all.keys where k.hasPrefix(pre) && !incoming.contains(k) {
                d.removeObject(forKey: k)
            }
        }
        for (k, v) in dict where k != markerKey
            && (scalarKeys.contains(k) || managedPrefixes.contains(where: k.hasPrefix)) {
            if let old = d.object(forKey: k) as? NSNumber, let new = v as? NSNumber,
               old == new { continue }
            if let old = d.object(forKey: k) as? String, let new = v as? String,
               old == new { continue }
            d.set(v, forKey: k)
        }
        HeroStyleStore.shared.invalidate()
    }
}

// MARK: - [v25.669] iCloud 先停下來：一類資料整份突然變空（或只剩一點點）

/// 一類資料（一個同步的鍵）被擋下來、等使用者決定
struct SyncHold: Codable, Identifiable, Equatable {
    enum Direction: String, Codable {
        /// iCloud 送來的那份把這台有資料的整份清空
        case incoming
        /// 這台要推的那份把 iCloud 上有資料的整份清空
        case outgoing
    }
    let key: String
    let direction: Direction
    /// 這台那時候幾筆
    let localCount: Int
    /// incoming：iCloud 送來的那份幾筆；outgoing：iCloud 上那時候幾筆
    let cloudCount: Int
    let at: Date
    /// 按了〔先不要〕的時間（一天之內不再自己跳出來；設定頁那一行隨時可以點）
    var snoozedAt: Date?
    /// [v25.670] 收支合併時一次要刪 10 筆以上才停下來的（不是看筆數變空）：只有決定、或之後合併不再刪那麼多才拿掉
    var fromMerge: Bool?
    var id: String { direction.rawValue + "|" + key }
}

/// 使用者 12/10 回報：開 App、點小工具時資料整份被清空，匯入備份後另一台也還是空的。
/// 一台手機變空之後，它推上 iCloud 的空陣列會被每一台照單全收（收支的三方合併也把它當成「每一筆都被刪了」）。
/// 這裡記住每一類上次跟 iCloud 對齊時幾筆；推、拉之前看一下，整份突然變空就先不推、不套用，問使用者。
/// 只存在這台的 UserDefaults（不同步）。CloudKitManager 的佇列、主執行緒都會叫：狀態用鎖保護，畫面讀 holds
final class SyncSafety: ObservableObject {
    static let shared = SyncSafety()

    /// 等使用者決定的（主執行緒）
    @Published private(set) var holds: [SyncHold] = []
    /// 提示現在要不要跳出來（SyncSafetyAlert 讀；開場、本次更新、沒存完的運動都過了才真的跳）
    @Published private(set) var asking = false
    /// 使用者自己在設定頁點了那一行：這次不用等開場（從小工具點進來那次也問）
    @Published private(set) var userRequested = false

    /// 這段時間這一類以這台為準的方式
    enum TrustMode {
        /// 清除所有資料、〔我真的刪掉了〕：這台的就是對的（變空也推上去；iCloud 送來的不套用）
        case exact
        /// 匯入、復原快照：兩邊合在一起（iCloud 送來的跟這台的合併，誰都不刪；推上去照樣檢查）
        case union
    }

    private let lock = NSLock()
    private var loaded = false
    private var holdsMirror: [SyncHold] = []
    /// 每一類上次跟 iCloud 對齊時幾筆（推成功、拉下來寫進去之後記）
    private var counts: [String: Int] = [:]
    /// 以這台為準的那幾類：到什麼時候、哪一種。那一類推成功就結束
    private var trust: [String: (until: Date, mode: TrustMode)] = [:]

    private static let holdsKey = "lifegood_sync_holds_v1"
    private static let countsKey = "lifegood_kv_counts_v1"

    /// 會看的那幾類（有一筆一筆資料的；設定、匯率、歷史紀錄、帳本類那幾包不看）
    static let guardedKeys: Set<String> = [
        "lifegood_expenses", "lifegood_incomes",
        "lifegood_insurances", "lifegood_stocks", "lifegood_vehicles", "lifegood_realestates",
        "life_family", "life_milestones", "life_relationships", "life_pets", "life_schedules",
        "life_subordinates", "life_departments", "life_grade_titles", "life_business_cards",
        "life_personal_events", "life_org_people", "life_family_tasks", "life_equipment_pool",
        "life_performance_ballots", "life_workouts", "life_company_sites", "life_trip_plans"
    ]

    /// 提示裡的名字
    static func label(_ key: String) -> String {
        switch key {
        case "lifegood_expenses": return "支出"
        case "lifegood_incomes": return "收入"
        case "lifegood_insurances": return "儲蓄險"
        case "lifegood_stocks": return "股票"
        case "lifegood_vehicles": return "汽車"
        case "lifegood_realestates": return "房地產"
        case "life_family": return "家人"
        case "life_milestones": return "里程碑"
        case "life_relationships": return "人脈"
        case "life_pets": return "寵物"
        case "life_schedules": return "行程表"
        case "life_subordinates": return "部屬"
        case "life_departments": return "部門"
        case "life_grade_titles": return "職等"
        case "life_business_cards": return "名片"
        case "life_personal_events": return "個人事件"
        case "life_org_people": return "組織人員"
        case "life_family_tasks": return "家庭待辦"
        case "life_equipment_pool": return "機台"
        case "life_performance_ballots": return "互評"
        case "life_workouts": return "運動"
        case "life_company_sites": return "公司地點"
        case "life_trip_plans": return "旅遊規劃"
        default: return "資料"
        }
    }

    private init() {}

    /// 鎖內呼叫：第一次用到才讀（資料檔鎖著時不讀，也不會寫）
    private func loadIfNeededLocked() {
        guard !loaded, !DataGuard.defaultsLocked else { return }
        loaded = true
        let d = UserDefaults.standard
        if let data = d.data(forKey: Self.holdsKey),
           let h = try? JSONDecoder().decode([SyncHold].self, from: data) {
            holdsMirror = h
        }
        counts = (d.dictionary(forKey: Self.countsKey) as? [String: Int]) ?? [:]
    }

    /// App 打開時叫一次（主執行緒）：上次沒決定的再問（按過〔先不要〕、還不到一天的不問）
    func start() {
        publish()
    }

    // MARK: 算幾筆

    /// 一份資料幾筆：陣列＝幾個；物件＝最上層每個陣列加起來；看不懂＝nil（不判斷）
    static func itemCount(_ data: Data?) -> Int? {
        guard let data, let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
        if let a = obj as? [Any] { return a.count }
        if let d = obj as? [String: Any] {
            return d.values.reduce(0) { $0 + (($1 as? [Any])?.count ?? 0) }
        }
        return nil
    }

    /// 整份突然變空：原本 3 筆以上變成 0 筆，或原本 30 筆以上只剩不到一成
    static func isDrastic(from old: Int, to new: Int) -> Bool {
        (old >= 3 && new == 0) || (old >= 30 && new * 10 < old)
    }

    /// [v25.670] 一次少這麼多筆就先問（使用者 12/10：匯入的 34 筆固定支出一同步又被刪掉）
    static let bulkLimit = 10

    // MARK: 以這台為準（匯入、復原、清除、我真的刪掉了）

    /// 這幾類這段時間以這台為準。exact 最多一小時、union 最多 30 分鐘；那一類推成功（pushSucceeded）就結束
    func trustLocal(keys: Set<String>, mode: TrustMode) {
        let until = Date().addingTimeInterval(mode == .exact ? 3600 : 1800)
        lock.lock()
        for k in keys where Self.guardedKeys.contains(k) { trust[k] = (until: until, mode: mode) }
        lock.unlock()
    }

    /// 會看的那幾類現在存的內容（匯入、復原、清除之前先記一份，做完比一比哪幾類真的變了）
    static func guardedData() -> [String: Data] {
        var out: [String: Data] = [:]
        for k in guardedKeys {
            if let d = UserDefaults.standard.data(forKey: k) { out[k] = d }
        }
        return out
    }

    /// 跟之前記的那一份比，內容變了的那幾類
    static func changedKeys(since before: [String: Data]) -> Set<String> {
        let now = guardedData()
        return guardedKeys.filter { before[$0] != now[$0] }
    }

    /// 鎖內：這一類現在是不是以這台為準（過期的順手拿掉）
    private func trustModeLocked(_ key: String) -> TrustMode? {
        guard let t = trust[key] else { return nil }
        if t.until <= Date() { trust[key] = nil; return nil }
        return t.mode
    }

    // MARK: 推、拉之前問（CloudKitManager、ExpenseStore 叫；任何執行緒）

    enum IncomingDecision {
        /// 照舊寫進這台
        case apply
        /// 先不寫，等使用者決定
        case hold
        /// 清除、〔我真的刪掉了〕之後：這台為準，不寫、把這台的推上去
        case keepLocal
        /// 匯入、復原之後：跟這台的合在一起（誰都不刪），寫進這台、推上去
        case merge
    }

    /// iCloud 送來的這份會不會把這台有資料的整份清空
    func checkIncoming(key: String, incoming: Data, local: Data?) -> IncomingDecision {
        guard Self.guardedKeys.contains(key) else { return .apply }
        lock.lock()
        loadIfNeededLocked()
        switch trustModeLocked(key) {
        case .exact?: lock.unlock(); return .keepLocal
        case .union?: lock.unlock(); return .merge
        case nil: break
        }
        // [v25.670] 收支以外的那幾類是整份換掉：一次少 10 筆以上（別台刪的、或這台新記還沒推的會被蓋掉）也先問。
        // 收支是一筆一筆合併，少幾筆由 ExpenseStore 合併完再看（holdMergeDeletion）
        guard let lc = Self.itemCount(local), let ic = Self.itemCount(incoming),
              Self.isDrastic(from: lc, to: ic) || (!LedgerMerge.handles(key) && lc - ic >= Self.bulkLimit) else {
            // 這份沒問題（iCloud 那邊好了、或這台被補回來了）：這一類之前照筆數等著問的那件不用問了
            let cleared = removeHoldsLocked(key, includingMerge: false)
            lock.unlock()
            if cleared { publish() }
            return .apply
        }
        addHoldLocked(SyncHold(key: key, direction: .incoming, localCount: lc, cloudCount: ic, at: Date()))
        lock.unlock()
        publish()
        return .hold
    }

    /// pushAllKV 推之前（照上次跟 iCloud 對齊時幾筆）：這份會把 iCloud 上有資料的整份清空＝記下來、回 true（這次不推）
    func shouldHoldOutgoing(key: String, data: Data) -> Bool {
        guard Self.guardedKeys.contains(key) else { return false }
        lock.lock()
        loadIfNeededLocked()
        let old = counts[key]
        lock.unlock()
        guard let old else { return false }
        return holdOutgoingIfDrastic(key: key, data: data, cloudCount: old)
    }

    /// 寫進 iCloud 之前（modifyKV 抓到 iCloud 上現在那一筆）：剛更新、還沒記過筆數也擋得住
    func shouldHoldOutgoing(key: String, data: Data, cloudData: Data?) -> Bool {
        guard Self.guardedKeys.contains(key), let cloud = Self.itemCount(cloudData) else { return false }
        return holdOutgoingIfDrastic(key: key, data: data, cloudCount: cloud)
    }

    private func holdOutgoingIfDrastic(key: String, data: Data, cloudCount old: Int) -> Bool {
        lock.lock()
        loadIfNeededLocked()
        if trustModeLocked(key) == .exact { lock.unlock(); return false }
        guard let new = Self.itemCount(data), Self.isDrastic(from: old, to: new) else {
            lock.unlock(); return false
        }
        addHoldLocked(SyncHold(key: key, direction: .outgoing, localCount: new, cloudCount: old, at: Date()))
        lock.unlock()
        publish()
        return true
    }

    /// 這一類正在等使用者決定（先不推）。「這台變少了」那件：這台現在的已經補回來（不再差那麼多）就不用問了
    func isHeld(_ key: String, current data: Data?) -> Bool {
        lock.lock()
        loadIfNeededLocked()
        guard let i = holdsMirror.firstIndex(where: { $0.key == key }) else { lock.unlock(); return false }
        let h = holdsMirror[i]
        if h.direction == .outgoing, h.fromMerge != true, let n = Self.itemCount(data), !Self.isDrastic(from: h.cloudCount, to: n) {
            holdsMirror.remove(at: i)
            persistHoldsLocked()
            lock.unlock()
            publish()
            return false
        }
        lock.unlock()
        return true
    }

    /// 拉下來寫進這台之後：記下 iCloud 上這一類現在幾筆
    func recordCloudCount(key: String, data: Data) {
        guard Self.guardedKeys.contains(key), let n = Self.itemCount(data) else { return }
        lock.lock()
        loadIfNeededLocked()
        if loaded, counts[key] != n {
            counts[key] = n
            UserDefaults.standard.set(counts, forKey: Self.countsKey)
        }
        lock.unlock()
    }

    /// [v25.670] 收支合併完會一次刪 10 筆以上（ExpenseStore）：記下來問使用者（按過〔先不要〕的照樣先不問）
    func holdMergeDeletion(key: String, direction: SyncHold.Direction, localCount: Int, cloudCount: Int) {
        lock.lock()
        loadIfNeededLocked()
        var h = SyncHold(key: key, direction: direction, localCount: localCount, cloudCount: cloudCount, at: Date())
        h.fromMerge = true
        addHoldLocked(h)
        lock.unlock()
        publish()
    }

    /// [v25.670] 收支這一輪合併沒有一次刪那麼多：之前因為合併停下來的那件不用問了
    func clearMergeHolds(_ key: String) {
        lock.lock()
        loadIfNeededLocked()
        let before = holdsMirror.count
        holdsMirror.removeAll { $0.key == key && $0.fromMerge == true }
        let changed = holdsMirror.count != before
        if changed { persistHoldsLocked() }
        lock.unlock()
        if changed { publish() }
    }

    /// 推成功：記下 iCloud 上現在幾筆；以這台為準的那段時間到這裡結束
    func pushSucceeded(key: String, data: Data) {
        recordCloudCount(key: key, data: data)
        lock.lock()
        trust[key] = nil
        lock.unlock()
    }

    private func addHoldLocked(_ h: SyncHold) {
        var h = h
        // 同一件事（同一類、同一個方向）還沒決定又來一次：按過〔先不要〕的照樣先不問
        if let old = holdsMirror.first(where: { $0.id == h.id }) { h.snoozedAt = old.snoozedAt }
        holdsMirror.removeAll { $0.key == h.key }
        holdsMirror.append(h)
        persistHoldsLocked()
    }

    /// 鎖內：拿掉這一類等著問的（回傳有沒有拿掉）。includingMerge＝false：收支合併停下來的那件留著
    private func removeHoldsLocked(_ key: String, includingMerge: Bool) -> Bool {
        let before = holdsMirror.count
        holdsMirror.removeAll { $0.key == key && (includingMerge || $0.fromMerge != true) }
        guard holdsMirror.count != before else { return false }
        persistHoldsLocked()
        return true
    }

    private func persistHoldsLocked() {
        guard loaded else { return }
        if holdsMirror.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.holdsKey)
        } else if let d = try? JSONEncoder().encode(holdsMirror) {
            UserDefaults.standard.set(d, forKey: Self.holdsKey)
        }
    }

    /// 把等著問的那幾件交給畫面（主執行緒）。ask：有還沒按過〔先不要〕的就準備跳出來（使用者剛按了按鈕時不馬上跳）
    private func publish(ask: Bool = true) {
        lock.lock()
        loadIfNeededLocked()
        let h = holdsMirror
        lock.unlock()
        let apply = {
            self.holds = h
            if h.isEmpty {
                self.asking = false
                self.userRequested = false
            } else if ask, h.contains(where: Self.isOpen) {
                self.asking = true
            }
        }
        if Thread.isMainThread { apply() } else { DispatchQueue.main.async(execute: apply) }
    }

    /// 還沒按過〔先不要〕、或按過但已經超過一天
    private static func isOpen(_ h: SyncHold) -> Bool {
        h.snoozedAt.map { Date().timeIntervalSince($0) > 24 * 3600 } ?? true
    }

    /// 現在要問哪一個方向（主執行緒）：先問 iCloud 送來的，再問這台變少的
    var directionToAsk: SyncHold.Direction? {
        guard asking else { return nil }
        let open = holds.filter(Self.isOpen)
        if open.contains(where: { $0.direction == .incoming }) { return .incoming }
        if open.contains(where: { $0.direction == .outgoing }) { return .outgoing }
        return nil
    }

    /// 按了按鈕之後：提示先收起來；另一個方向還有要問的，等收完再問
    private func scheduleNextAsk() {
        asking = false
        guard holds.contains(where: Self.isOpen) else { userRequested = false; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            if self.holds.contains(where: Self.isOpen) { self.asking = true }
        }
    }

    // MARK: 使用者決定（主執行緒）

    enum Choice {
        /// 兩邊合在一起（建議；誰都不刪）
        case keepData
        /// 變空的那邊是對的（真的刪掉了）
        case acceptEmpty
    }

    /// 同一個方向的全部一起決定
    func resolve(_ direction: SyncHold.Direction, choice: Choice) {
        asking = false
        lock.lock()
        let keys = holdsMirror.filter { $0.direction == direction }.map(\.key)
        holdsMirror.removeAll { $0.direction == direction }
        persistHoldsLocked()
        if direction == .outgoing && choice == .acceptEmpty {
            let until = Date().addingTimeInterval(3600)
            for k in keys { trust[k] = (until: until, mode: TrustMode.exact) }
        }
        lock.unlock()
        publish(ask: false)
        scheduleNextAsk()
        guard !keys.isEmpty else { return }
        switch (direction, choice) {
        case (_, .keepData):
            // 保留這台的資料／從 iCloud 拿回來：抓 iCloud 上那一份，跟這台的合在一起，寫進這台、推上去
            CloudKitManager.shared.applyCloudCopy(keys: keys, union: true)
        case (.incoming, .acceptEmpty):
            // 這台也刪掉：換成 iCloud 上的
            CloudKitManager.shared.applyCloudCopy(keys: keys, union: false)
        case (.outgoing, .acceptEmpty):
            // 我真的刪掉了：這幾類照這台的推上去。收支還有 iCloud 那份等著合併（inbox）：叫 ExpenseStore 再合併一次
            //（這段時間以這台為準：iCloud 那份當 base、inbox 清掉、照這台的推）
            CloudKitManager.shared.forgetPushed(keys: keys)
            let ledgerKeys = keys.filter { LedgerMerge.handles($0) }
            if !ledgerKeys.isEmpty {
                NotificationCenter.default.post(name: .cloudSyncDidPullChanges, object: nil, userInfo: ["keys": ledgerKeys])
            }
            CloudSyncManager.shared.pushAll()
        }
    }

    /// 〔先不要〕：這個方向的一天之內不再自己跳出來（擋著的那幾類照樣先不推、不套用）
    func snooze(_ direction: SyncHold.Direction) {
        asking = false
        lock.lock()
        let now = Date()
        for i in holdsMirror.indices where holdsMirror[i].direction == direction { holdsMirror[i].snoozedAt = now }
        persistHoldsLocked()
        lock.unlock()
        publish(ask: false)
        scheduleNextAsk()
    }

    /// 設定頁那一行：現在就再問一次（按過〔先不要〕的也問；不用等開場，從小工具點進來那次也問）
    func askAgain() {
        lock.lock()
        loadIfNeededLocked()
        for i in holdsMirror.indices { holdsMirror[i].snoozedAt = nil }
        persistHoldsLocked()
        let h = holdsMirror
        lock.unlock()
        holds = h
        guard !h.isEmpty else { return }
        userRequested = true
        asking = false
        DispatchQueue.main.async { self.asking = true }
    }

    /// 數字（736、1,205）
    private static func n(_ v: Int) -> String {
        NumberFormatter.localizedString(from: NSNumber(value: v), number: .decimal)
    }

    /// 這台這一類現在幾筆（讀不到就用記下來的）
    private static func localNow(_ h: SyncHold) -> Int {
        itemCount(UserDefaults.standard.data(forKey: h.key)) ?? h.localCount
    }

    /// 提示的標題、內容（主執行緒）
    func title(for direction: SyncHold.Direction) -> String {
        direction == .incoming ? "iCloud 送來的資料變少了" : "這台的資料變少了"
    }

    func message(for direction: SyncHold.Direction) -> String {
        let hs = holds.filter { $0.direction == direction }
        if direction == .incoming {
            let cloud = hs.map { h -> String in
                let gone = Self.localNow(h) - h.cloudCount
                return "\(Self.label(h.key))只剩 \(Self.n(h.cloudCount)) 筆" + (gone > 0 ? "（少了 \(Self.n(gone)) 筆）" : "")
            }.joined(separator: "、")
            let local = hs.map { "\(Self.label($0.key)) \(Self.n(Self.localNow($0))) 筆" }.joined(separator: "、")
            return "iCloud 上的\(cloud)，這台還有\(local)。可能是別台裝置出了問題，也可能是你在別台刪掉的。\n"
                + "選〔保留這台的資料〕：兩邊合在一起放回 iCloud，別台也會拿回來。決定之前，這幾類先不同步。"
        }
        let pairs = hs.map { "\(Self.label($0.key))只剩 \(Self.n(Self.localNow($0))) 筆（iCloud 上有 \(Self.n($0.cloudCount)) 筆）" }
            .joined(separator: "、")
        return "這台的\(pairs)，比 iCloud 上少，先不上傳。\n"
            + "選〔我真的刪掉了〕，iCloud 和別台裝置上的也會一起刪掉。決定之前，這幾類先不同步。"
    }
}
