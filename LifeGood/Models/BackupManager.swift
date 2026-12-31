import Foundation
import UIKit

class BackupManager {
    static let shared = BackupManager()

    private let backupDir: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = docs.appendingPathComponent("Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private let minInterval: TimeInterval = 600   // 兩次快照最短間隔 10 分鐘
    // [v25.669] 不再一律只留 24 小時（使用者 12/10：快照留三種 1 小時前、3 小時前、1 天前）：
    // 見 cleanOldBackups 的分段保留、restoreChoices 的三個選項

    private var lastSnapshotDate: Date? {
        get { UserDefaults.standard.object(forKey: "lifegood_last_backup") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "lifegood_last_backup") }
    }

    // 防止並行快照：createSnapshotIfNeeded 由 .onAppear 與 .onChange(scenePhase) 兩處呼叫，
    // 冷啟動後立刻切背景（例如點通知進 App 又馬上切走）時兩者可能在同一秒內先後觸發，
    // 此時 lastSnapshotDate 尚未被前一次寫入更新，第二次呼叫會判斷「還沒到間隔」失敗而重跑一次，
    // 兩個背景佇列工作各自編碼並寫入同一個以秒為單位命名的檔案，造成競態覆寫與重複運算。
    // 比照 CloudSyncManager.isSyncing／EInvoiceSyncManager.isSyncing 既有寫法補上旗標。
    private var isSnapshotting = false

    // MARK: - 建立快照

    func createSnapshotIfNeeded(expense: ExpenseStore, finance: FinanceStore, life: LifeStore) {
        guard !isSnapshotting else { return }
        let now = Date()
        if let last = lastSnapshotDate, now.timeIntervalSince(last) < minInterval { return }
        createSnapshot(expense: expense, finance: finance, life: life)
    }

    /// preRestore：按〔復原〕之前存的那一份（一天內一定留著，復原的選單會列〔復原之前〕）
    @discardableResult
    func createSnapshot(expense: ExpenseStore, finance: FinanceStore, life: LifeStore, preRestore: Bool = false) -> URL? {
        guard !isSnapshotting else { return nil }
        // [v25.669] 資料檔鎖著時建出來的那幾份（記憶體是空的）、或三份加起來一筆都沒有：不存。
        // 以前空的也照存，空掉之後繼續用，好的快照就被一份一份擠掉
        if expense.loadedWhileLocked || finance.loadedWhileLocked || life.loadedWhileLocked { return nil }
        let counts = SnapshotCounts.current(expense: expense, finance: finance, life: life)
        guard counts.total > 0 else { return nil }
        isSnapshotting = true
        // 只有「讀取 @Published 屬性、組出 UnifiedExport 結構」需要在主執行緒完成（純 struct copy，很快）；
        // 實際 JSONEncoder 編碼本身不碰 @Published，改到背景佇列做，避免資料量大時（App 啟動／進背景這種
        // 執行窗口極短的時機）卡住主執行緒。與 FullBackup.export 已採用的模式一致。
        let payload = UnifiedExport.build(expense: expense, finance: finance, life: life)
        // 統一使用同一個 Date 實例：檔名時間戳與 lastSnapshotDate 保持一致，
        // 避免兩次 Date() 因執行緒切換產生些微落差造成 snapshotInfos() 比對偏差。
        let now = Date()
        let ts = Int(now.timeIntervalSince1970)
        // [v25.669] 檔名帶各幾筆（復原時列出來，看得出哪一份有資料）：backup_<秒>_e<記帳>_f<理財>_l<人生>[_pre].json
        let url = backupDir.appendingPathComponent(Self.fileName(ts: ts, counts: counts, preRestore: preRestore))
        // JSON 編碼、檔案寫入與清理都移到背景佇列，避免阻塞主執行緒造成 UI 卡頓
        // lastSnapshotDate 在寫入成功後才更新，避免 App 被 kill 時留下
        // 指向不存在檔案的時間戳，導致 debounce 誤判跳過下次快照。
        DispatchQueue.global(qos: .utility).async { [weak self] in
            do {
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                let data = try encoder.encode(payload)
                try data.write(to: url, options: .atomic)
                DispatchQueue.main.async { self?.lastSnapshotDate = now }
            } catch {
                // 編碼或寫入失敗：不更新時間戳，讓下次 createSnapshotIfNeeded 能再試一次
            }
            self?.cleanOldBackups()
            DispatchQueue.main.async { self?.isSnapshotting = false }
        }
        return url
    }

    // MARK: - 查詢可用快照

    /// 人生那一塊算哪幾類（＝快照裡有帶的那幾類；互評、公司地點不在快照裡）
    private static let lifeKeys = ["familyMembers", "milestones", "relationships", "pets", "schedules",
                                   "subordinates", "departments", "gradeTitles", "businessCards", "personalEvents",
                                   "orgPeople", "familyTasks", "equipmentPool", "tripPlans", "workouts"]


    private static func fileName(ts: Int, counts: SnapshotCounts, preRestore: Bool) -> String {
        "backup_\(ts)_e\(counts.money)_f\(counts.finance)_l\(counts.life)\(preRestore ? "_pre" : "").json"
    }

    /// 改檔名、刪檔、列選項都排隊（快照存完的清理在背景、設定頁列選項也在背景）
    private let fileLock = NSLock()

    /// [v25.669] 每一份快照：檔案、時間、各幾筆（舊檔名 backup_<秒>.json 沒有筆數＝nil）。新的在前
    func snapshotInfos() -> [SnapshotInfo] {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: backupDir,
            includingPropertiesForKeys: nil,
            options: .skipsHiddenFiles
        ) else { return [] }

        return files.compactMap { url -> SnapshotInfo? in
            guard url.pathExtension == "json" else { return nil }
            let name = url.deletingPathExtension().lastPathComponent
            guard name.hasPrefix("backup_") else { return nil }
            let parts = name.split(separator: "_").map(String.init)
            guard parts.count >= 2, let ts = TimeInterval(parts[1]) else { return nil }
            var counts: SnapshotCounts?
            if parts.count >= 5, parts[2].hasPrefix("e"), parts[3].hasPrefix("f"), parts[4].hasPrefix("l"),
               let e = Int(parts[2].dropFirst()), let f = Int(parts[3].dropFirst()), let l = Int(parts[4].dropFirst()) {
                counts = SnapshotCounts(money: e, finance: f, life: l)
            }
            return SnapshotInfo(url: url, date: Date(timeIntervalSince1970: ts), counts: counts,
                                preRestore: parts.last == "pre")
        }
        .sorted { $0.date > $1.date }
    }

    /// 舊版存的（檔名沒有筆數）：打開算一次各幾筆，改成新檔名（之後不用再打開）。打不開、看不懂＝nil
    private func withCounts(_ s: SnapshotInfo) -> SnapshotInfo? {
        if s.counts != nil { return s }
        guard let data = try? Data(contentsOf: s.url),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        func count(_ section: String, _ keys: [String]) -> Int {
            guard let d = obj[section] as? [String: Any] else { return 0 }
            return keys.reduce(0) { $0 + ((d[$1] as? [Any])?.count ?? 0) }
        }
        let c = SnapshotCounts(money: count("expense", ["expenses", "incomes"]),
                               finance: count("finance", ["insurances", "stocks", "vehicles", "realEstates"]),
                               life: count("life", Self.lifeKeys))
        let renamed = backupDir.appendingPathComponent(
            Self.fileName(ts: Int(s.date.timeIntervalSince1970), counts: c, preRestore: s.preRestore))
        let moved = (try? FileManager.default.moveItem(at: s.url, to: renamed)) != nil
        return SnapshotInfo(url: moved ? renamed : s.url, date: s.date, counts: c, preRestore: s.preRestore)
    }

    /// [v25.669] 復原可以挑的（使用者 12/10：1 小時前、3 小時前、1 天前）：各取「至少那麼久以前」最新、而且有資料的一份。
    /// 兩個選項落在同一份（例：一整天沒開 App，1 小時前那份其實是昨天的）就只列一次，用比較久的那個名字。
    /// 一天內按過〔復原〕：最前面多一個〔復原之前〕（按下去之前存的那一份）。會打開舊版的快照算筆數：不要在主執行緒叫
    func restoreChoices(now: Date = Date()) -> [RestoreChoice] {
        fileLock.lock()
        defer { fileLock.unlock() }
        let all = snapshotInfos()
        var resolved: [URL: SnapshotInfo] = [:]
        var unusable = Set<URL>()
        func usable(_ s: SnapshotInfo) -> SnapshotInfo? {
            if let r = resolved[s.url] { return r }
            if unusable.contains(s.url) { return nil }
            guard let r = withCounts(s), let c = r.counts, c.total > 0 else { unusable.insert(s.url); return nil }
            resolved[s.url] = r
            return r
        }
        var out: [RestoreChoice] = []
        for tier in RestoreChoice.Tier.allCases {
            var pick: SnapshotInfo?
            for s in all where now.timeIntervalSince(s.date) >= tier.minAge {
                if let u = usable(s) { pick = u; break }
            }
            guard let pick else { continue }
            if let i = out.firstIndex(where: { $0.snapshot.url == pick.url }) {
                out[i] = RestoreChoice(tier: tier, snapshot: pick)
            } else {
                out.append(RestoreChoice(tier: tier, snapshot: pick))
            }
        }
        if let pre = all.first(where: { $0.preRestore && now.timeIntervalSince($0.date) < 24 * 3600 }),
           let u = usable(pre), !out.contains(where: { $0.snapshot.url == u.url }) {
            out.insert(RestoreChoice(tier: nil, snapshot: u), at: 0)
        }
        return out
    }

    // MARK: - 復原

    func restore(from url: URL, expense: ExpenseStore, finance: FinanceStore, life: LifeStore) -> Bool {
        guard let data = try? Data(contentsOf: url) else { return false }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard (try? decoder.decode(UnifiedExport.self, from: data)) != nil else { return false }
        _ = UnifiedImporter.importData(
            data: data, mode: .replace,
            expense: expense, finance: finance, life: life
        )
        return true
    }

    // MARK: - 清理

    /// [v25.669] 照固定的時段保留（每一段看的是時鐘上的格子，不是跟上一份差多久：不會一份擠掉一份）：
    /// 一小時內的全部留；1～3 小時每 30 分鐘那一格留最新的一份；3～24 小時每 3 小時那一格留最新的一份；
    /// 超過一天只留最新的一份（「1 天前」）。按〔復原〕之前存的那一份一天內一定留。一筆都沒有的快照直接刪（以前的版本會存空的）。
    /// 一直開著 App 最多二十份左右；舊版檔名第一次在這裡打開算筆數、改名
    private func cleanOldBackups() {
        fileLock.lock()
        defer { fileLock.unlock() }
        let now = Date()
        var infos: [SnapshotInfo] = []
        for s in snapshotInfos() {
            guard let r = withCounts(s) else { continue }          // 打不開的不動
            if let c = r.counts, c.total == 0 {
                try? FileManager.default.removeItem(at: r.url)
                continue
            }
            infos.append(r)
        }
        var keep = Set<URL>()
        var usedSlots = Set<String>()
        var keptDay = false
        for s in infos {                                           // 新的在前：每一格第一個看到的就是最新的
            let age = now.timeIntervalSince(s.date)
            let ts = Int(s.date.timeIntervalSince1970)
            if age < 3600 || (s.preRestore && age < 24 * 3600) {
                keep.insert(s.url)
            } else if age < 3 * 3600 {
                if usedSlots.insert("m\(ts / 1800)").inserted { keep.insert(s.url) }
            } else if age < 24 * 3600 {
                if usedSlots.insert("h\(ts / 10800)").inserted { keep.insert(s.url) }
            } else if !keptDay {
                keep.insert(s.url); keptDay = true
            }
        }
        for s in infos where !keep.contains(s.url) {
            try? FileManager.default.removeItem(at: s.url)
        }
    }
}

// MARK: - [v25.669] 快照的筆數、復原的選項

/// 一份快照裡三塊各幾筆（記帳＝支出＋收入；理財＝儲蓄險、股票、汽車、房地產；人生＝家人、里程碑、部屬、個人事件、名片…）
struct SnapshotCounts: Equatable {
    var money: Int
    var finance: Int
    var life: Int
    var total: Int { money + finance + life }

    /// 這台現在各幾筆（主執行緒；人生＝快照裡有帶的那幾類，互評、公司地點不在快照裡）
    static func current(expense: ExpenseStore, finance: FinanceStore, life: LifeStore) -> SnapshotCounts {
        let a = life.familyMembers.count + life.milestones.count + life.relationships.count + life.pets.count
        let b = life.schedules.count + life.subordinates.count + life.departments.count + life.gradeTitles.count
        let c = life.businessCards.count + life.personalEvents.count + life.orgPeople.count + life.familyTasks.count
        let d = life.equipmentPool.count + life.tripPlans.count + life.workouts.count
        let f = finance.insurances.count + finance.stocks.count + finance.vehicles.count + finance.realEstates.count
        return SnapshotCounts(money: expense.expenses.count + expense.incomes.count, finance: f, life: a + b + c + d)
    }
    /// 「記帳 736 筆・理財 43 筆・人生 1,205 筆」
    var summary: String {
        func n(_ v: Int) -> String { NumberFormatter.localizedString(from: NSNumber(value: v), number: .decimal) }
        return "記帳 \(n(money)) 筆・理財 \(n(finance)) 筆・人生 \(n(life)) 筆"
    }
}

struct SnapshotInfo: Equatable {
    let url: URL
    let date: Date
    /// 舊版的快照檔名沒有筆數
    let counts: SnapshotCounts?
    /// 按〔復原〕之前存的那一份
    var preRestore: Bool = false
}

struct RestoreChoice: Identifiable, Equatable {
    enum Tier: CaseIterable {
        case hour1, hour3, day1
        /// 至少多久以前
        var minAge: TimeInterval {
            switch self {
            case .hour1: return 3600
            case .hour3: return 3 * 3600
            case .day1:  return 24 * 3600
            }
        }
        var label: String {
            switch self {
            case .hour1: return "1 小時前"
            case .hour3: return "3 小時前"
            case .day1:  return "1 天前"
            }
        }
    }
    /// nil＝〔復原之前〕（按復原之前存的那一份）
    let tier: Tier?
    let snapshot: SnapshotInfo
    var id: URL { snapshot.url }
    var label: String { tier?.label ?? "復原之前" }
}

// MARK: - [v25.669] 資料保護：手機還沒解鎖時不讀、不存

/// 手機重開機後、第一次解鎖之前，iPhone 會把 App 的資料檔鎖住：這時讀 UserDefaults 全部讀到空的。
/// 以前 App 在這段時間被叫醒（鎖定畫面按通知的按鈕、控制中心、手錶、iCloud 推播），三份資料就以「空的」建起來，
/// 解鎖後點開 App 看到全空；那時再存任何一筆，空的就整份寫回去蓋掉真的資料（使用者 12/10 回報）。
///
/// 認法：直接試著打開偏好設定檔（三份資料都在裡面）。檔案在、卻打不開＝鎖著。
/// 鎖著時建出來的那幾份記住 loadedWhileLocked：一律不存，解鎖、回前景時 reloadStoresIfNeeded() 重讀。
enum DataGuard {
    /// Library/Preferences/<bundle id>.plist
    private static let prefsPath: String? = {
        guard let id = Bundle.main.bundleIdentifier,
              let lib = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first else { return nil }
        return lib.appendingPathComponent("Preferences", isDirectory: true)
            .appendingPathComponent("\(id).plist").path
    }()

    /// 資料檔現在打不開（手機重開機、還沒第一次解鎖）。任何執行緒都可以問
    static var defaultsLocked: Bool {
        guard let path = prefsPath, FileManager.default.fileExists(atPath: path) else { return false }
        guard let handle = FileHandle(forReadingAtPath: path) else { return true }
        try? handle.close()
        return false
    }

    // MARK: 診斷（設定頁「資料復原」那一段顯示；只在這台）

    static let lockedLoadsKey = "lifegood_guard_locked_loads_v1"
    static let blockedSavesKey = "lifegood_guard_blocked_saves_v1"
    private static let diagLock = NSLock()
    /// 鎖著時記的（那時寫不進 UserDefaults），解鎖後 flushDiagnostics() 補寫
    private static var pendingLockedLoads = 0
    private static var pendingLockedAt: Date?
    /// 有一份資料是鎖著時建出來的、還沒重讀
    private static var lockedStoresPending = false

    /// 三份資料有一份是鎖著時建出來的、還沒重讀（記憶體是空的）：小工具、財富摘要這段時間不寫。任何執行緒都可以問
    static var storesNotReady: Bool {
        diagLock.lock()
        defer { diagLock.unlock() }
        return lockedStoresPending
    }

    /// 某一份資料在鎖著時建出來了（一次啟動只算一次）
    static func noteLockedLoad() {
        diagLock.lock()
        lockedStoresPending = true
        if pendingLockedAt == nil { pendingLockedLoads += 1; pendingLockedAt = Date() }
        diagLock.unlock()
    }

    /// 擋下一次「整份變成 0 筆」的存檔（what：哪一份）
    static func noteBlockedEmptySave(_ what: String) {
        guard !defaultsLocked else { return }
        bump(blockedSavesKey, note: what, at: Date())
    }

    /// 解鎖之後把鎖著時記的寫進去
    static func flushDiagnostics() {
        diagLock.lock()
        let n = pendingLockedLoads
        let at = pendingLockedAt
        pendingLockedLoads = 0
        pendingLockedAt = nil
        diagLock.unlock()
        guard n > 0, let at, !defaultsLocked else { return }
        bump(lockedLoadsKey, by: n, note: "", at: at)
    }

    private static func bump(_ key: String, by n: Int = 1, note: String, at: Date) {
        var d = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        d["count"] = ((d["count"] as? Int) ?? 0) + n
        d["last"] = at
        d["what"] = note
        UserDefaults.standard.set(d, forKey: key)
    }

    private static let diagFmt: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "zh_Hant_TW"); f.dateFormat = "M/d HH:mm"; return f
    }()

    /// 設定頁那幾行：「手機重開機、還沒輸入密碼時被叫醒，先不讀資料：2 次（最近 12/10 08:12）」；都沒有＝空的
    static func diagnosticsLines() -> [String] {
        var out: [String] = []
        if let d = UserDefaults.standard.dictionary(forKey: lockedLoadsKey), let n = d["count"] as? Int, n > 0 {
            let last = (d["last"] as? Date).map { "（最近 \(diagFmt.string(from: $0))）" } ?? ""
            out.append("手機重開機、還沒輸入密碼時被叫醒，先不讀資料：\(n) 次\(last)")
        }
        if let d = UserDefaults.standard.dictionary(forKey: blockedSavesKey), let n = d["count"] as? Int, n > 0 {
            let what = (d["what"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let last = (d["last"] as? Date).map { "（最近一次 \(diagFmt.string(from: $0))" + (what.map { "，\($0)" } ?? "") + "）" } ?? ""
            out.append("擋下整份變成 0 筆的存檔：\(n) 次\(last)")
        }
        return out
    }

    /// 解鎖了、回前景：鎖著時建出來的那幾份重讀一次（主執行緒呼叫；還鎖著就什麼都不做）
    static func reloadStoresIfNeeded() {
        guard !defaultsLocked else { return }
        let anyLocked = AppStores.life.loadedWhileLocked || AppStores.expense.loadedWhileLocked
            || AppStores.finance.loadedWhileLocked || ExpenseKindStore.shared.loadedWhileLocked
            || ExpenseSplitStore.shared.loadedWhileLocked || UtilityReadingStore.shared.loadedWhileLocked
        // 檔案打得開了，UserDefaults 卻還讀不到檔案裡的資料（同一個 App 從鎖著一路開著，iOS 還給舊的空白內容）：
        // 這次不重讀、不存，畫面請使用者回主畫面再打開；App 一到背景就結束，下次打開重新讀
        if anyLocked && !defaultsServeFile() {
            DataGuardNotice.shared.needsRelaunch = true
            if UIApplication.shared.applicationState == .background { exit(0) }
            return
        }
        AppStores.life.reloadIfLoadedLocked()
        AppStores.expense.reloadIfLoadedLocked()
        AppStores.finance.reloadIfLoadedLocked()
        ExpenseKindStore.shared.reloadIfLoadedLocked()
        ExpenseSplitStore.shared.reloadIfLoadedLocked()
        UtilityReadingStore.shared.reloadIfLoadedLocked()
        CloudSyncManager.shared.reloadSettingsIfLoadedLocked()
        diagLock.lock()
        lockedStoresPending = false
        diagLock.unlock()
        flushDiagnostics()
    }

    /// 解鎖後 UserDefaults 真的讀得到檔案裡的資料嗎：先叫 iOS 重讀一次，再拿檔案裡有的幾個資料鍵比一比。
    /// 沒有檔案（全新安裝）、讀不懂：不擋
    private static func defaultsServeFile() -> Bool {
        guard let path = prefsPath, let data = FileManager.default.contents(atPath: path),
              let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
        else { return true }
        CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
        let probes = ["lifegood_expenses", "lifegood_incomes", "life_milestones", "life_subordinates",
                      "life_family", "life_personal_events", "life_business_cards", "lifegood_insurances"]
        return probes.allSatisfy { plist[$0] == nil || UserDefaults.standard.object(forKey: $0) != nil }
    }
}

/// [v25.669] 解鎖後 iOS 還給舊的空白內容時（DataGuard.reloadStoresIfNeeded）：畫面請使用者回主畫面再打開一次（LaunchGate 顯示）
final class DataGuardNotice: ObservableObject {
    static let shared = DataGuardNotice()
    @Published var needsRelaunch = false
}
