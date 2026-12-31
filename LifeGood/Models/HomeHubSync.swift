import Foundation
import UIKit
import Combine
import CryptoKit
import BackgroundTasks

// MARK: - [v25.690] 家庭中樞：把資料自動送到自己家裡的 Mac mini（神經球 HUD）
//
// 中樞＝家裡 Mac mini 上自架的資料庫與網頁（~/home-hub；接收端是 api/app/lifegood.py 的 POST /api/lifegood/import）。
// 只走 Tailscale 或 https：內網網址（….ts.net）可以用 http，因為 Tailscale 那條線本身就加密；不是 ts.net 的一律要 https。
//
// • 預設關。要在「設定 → 進階設定 → 家庭中樞」填網址、金鑰，按〔儲存並測試〕成功才會開。
// • 送什麼：整份「匯出 JSON」（UnifiedExport，範圍「全部」，跟設定頁匯出的一樣；完整卡號、帳號只有密文，不含照片），
//   外加一包 App 算好的摘要（HomeHubSummary：本月收支、淨資產、接下來要繳），中樞直接照著顯示，不自己重算。
// • 什麼時候送：資料一改，防抖 20 秒；自動送兩次最少隔 10 分鐘（運動路線會讓整份很大）；離開 App 那一刻也送。
//   內容跟上次送成功的一樣就不送。按〔現在送一次〕不受這些限制。
// • 不送：三份資料還是鎖著時建出來的（DataGuard）、加入別人共享的那支（不然兩支會互相蓋來蓋去）。
// • 預設只送不收：中樞壞了、連不到，App 的資料一個字都不會變，只在設定頁寫原因。
//   [v25.694 D36] 設定頁打開「允許中樞寫回」才會來拿中樞排好的信（格式、規則在 HomeHubInbox.swift）：
//   開 App、回前景、iCloud 拉完、App 開著每 3 分鐘看一次；開著 iCloud 同步時等這一輪拉完才寫入；
//   [v25.701 H2] App 沒開著時，請系統大約每小時叫醒一次看信箱（BGAppRefreshTask；什麼時候叫醒由 iOS 決定，不保證）。
//   寫入後等 2 秒（存檔在背景寫）才記下、回報；有寫入就馬上送整份回中樞，不等 10 分鐘的間隔。
// • 金鑰只放這台的鑰匙圈；網址、開關、上次送的時間放 UserDefaults（不同步、不進備份）。不跟著轉址走，金鑰不會被帶去別的網站。

// MARK: 摘要

/// App 算好的一包數字。欄位名稱就是中樞那邊讀的名稱（lifegood.py 的 Summary），改了兩邊要一起改
struct HomeHubSummary: Encodable {
    static let currentVersion = 1

    var version = HomeHubSummary.currentVersion
    /// 「2026-12-15」這台的今天
    var day: String
    var appVersion: String
    var device: String
    var month: Month
    var wealth: Wealth
    var bills: [Bill]

    /// 本月收支（OverviewBoardData：跟收支總覽同一套）
    struct Month: Encodable {
        /// 「2026-12」
        var key: String
        var income: Double
        /// 拿來算「還能花」的收入（本月已入帳與近 6 個月中位數取大）
        var incomeBase: Double
        var incomeIsEstimate: Bool
        var variable: Double
        var fixed: Double
        /// 本月還能花（負的＝超支）
        var left: Double
        var perDay: Double
    }

    /// 淨資產（FinanceSnapshot：跟理財總覽同一套）＋存款（WealthFacts：跟財富頁同一套）
    struct Wealth: Encodable {
        var netWorth: Double
        var cash: Double
        /// 有幣別查不到匯率
        var cashApprox: Bool
        /// 扣完卡費與交割能用的
        var usable: Double
        var realEstate: Double
        var savings: Double
        var stock: Double
        var vehicle: Double
        var loans: Double
        var cardOwed: Double
        var pendingSettlement: Double
    }

    /// 接下來要繳（WidgetBillsBuilder：跟桌面小工具同一份，45 天內）
    struct Bill: Encodable {
        var id: String
        var kind: String
        var title: String
        var detail: String?
        /// 「2026-12-20」
        var due: String
        var amountText: String
        var isIncome: Bool
    }

    /// 在主執行緒叫（讀三份 store）
    @MainActor
    static func make(expense: ExpenseStore, finance: FinanceStore, life: LifeStore, now: Date = Date()) -> HomeHubSummary {
        let board = OverviewBoardData.build(store: expense, now: now)
        let facts = life.wealthFacts(expense: expense, finance: finance, now: now)
        let snap = FinanceSnapshot.current(finance: finance, expense: expense, rates: FinanceRates(expense), now: now)
        let upcoming = WidgetBillsBuilder.snapshot(expense: expense, finance: finance, now: now)
        let money = WealthWebFacts.money
        let today = WealthCal.dayKey(now)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let month = Month(key: String(today.prefix(7)), income: money(board.income), incomeBase: money(board.base),
                          incomeIsEstimate: board.baseIsEstimate, variable: money(board.variable),
                          fixed: money(board.fixed), left: money(board.left), perDay: money(board.allowancePerDay))
        let wealth = Wealth(netWorth: money(snap.netWorth), cash: money(snap.value(.cash)), cashApprox: snap.cashApprox,
                            usable: money(facts.usable), realEstate: money(snap.realEstate), savings: money(snap.savings),
                            stock: money(snap.stock), vehicle: money(snap.vehicle), loans: money(snap.loans),
                            cardOwed: money(snap.cardOwed), pendingSettlement: money(snap.pendingSettlement))
        let bills: [Bill] = upcoming.items.map { b in
            Bill(id: b.id, kind: b.kind.label, title: b.title, detail: b.detail,
                 due: WealthCal.dayKey(b.dueDate), amountText: b.amountText, isIncome: b.isIncome)
        }
        return HomeHubSummary(day: today, appVersion: version, device: UIDevice.current.model,
                              month: month, wealth: wealth, bills: bills)
    }
}

/// 送出去的那一份：匯出 JSON 原本的欄位，最外層多一個 hub（摘要）
struct HomeHubPackage: Encodable {
    let export: UnifiedExport
    let summary: HomeHubSummary

    private enum CodingKeys: String, CodingKey { case hub }

    func encode(to encoder: Encoder) throws {
        try export.encode(to: encoder)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(summary, forKey: .hub)
    }

    /// 鍵照字母排，內容沒變 bytes 就一樣。純資料，可以在背景算
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }
}

// MARK: 傳送

enum HomeHubError: LocalizedError {
    case badAddress, missingKey, notReady, shareParticipant, wrongKey, oldHub, rejected(String), unreachable

    var errorDescription: String? {
        switch self {
        case .badAddress:       return "網址不對。請填 Tailscale 裡 Mac mini 的完整名稱，結尾是 .ts.net"
        case .missingKey:       return "還沒填金鑰"
        case .notReady:         return "資料還沒讀完，解鎖手機後再試一次"
        case .shareParticipant: return "這台加入了別人共享的資料，由主要那支手機送就好"
        case .wrongKey:         return "金鑰不對，請核對 Mac mini 的 ~/home-hub/.env 裡 API_KEY 後面那一串"
        case .oldHub:           return "中樞還是舊版，請在 Mac mini 雙擊「啟動家庭中樞.command」"
        case .rejected(let m):  return m
        case .unreachable:      return "連不到家庭中樞。請確認 Tailscale 開著、Mac mini 沒有關機"
        }
    }
}

struct HomeHubClient {
    let base: URL
    let key: String

    /// 使用者填的網址 → 可以用的網址。沒寫 http 就補；ts.net 用 http 沒寫埠號補 8000。不合規矩回 nil
    static func baseURL(from text: String) -> URL? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if !t.contains("://") { t = "http://" + t }
        guard let c = URLComponents(string: t), let scheme = c.scheme?.lowercased(),
              let host = c.host?.lowercased(), !host.isEmpty, c.user == nil, c.password == nil else { return nil }
        let isTailnet = host.hasSuffix(".ts.net")
        guard scheme == "https" || (scheme == "http" && isTailnet) else { return nil }
        var out = URLComponents()
        out.scheme = scheme
        out.host = host
        out.port = c.port ?? (scheme == "http" ? 8000 : nil)
        return out.url
    }

    /// 連得到、金鑰對、中樞是有 LifeGood 的那一版
    func check() async throws {
        var req = URLRequest(url: base.appendingPathComponent("api/lifegood/collections"))
        req.timeoutInterval = 10
        _ = try await send(req)
    }

    /// body：HomeHubPackage 的 JSON。壓縮後送（NSData 的 zlib＝沒有檔頭的 deflate，中樞照 deflate-raw 解）
    func upload(_ body: Data, exportedAt: Date) async throws {
        let packed = try (body as NSData).compressed(using: .zlib) as Data
        var c = URLComponents(url: base.appendingPathComponent("api/lifegood/import"), resolvingAgainstBaseURL: false)
        c?.queryItems = [URLQueryItem(name: "source", value: "App"),
                         URLQueryItem(name: "exported_at", value: ISO8601DateFormatter().string(from: exportedAt))]
        guard let url = c?.url else { throw HomeHubError.badAddress }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("deflate-raw", forHTTPHeaderField: "X-Hub-Encoding")
        req.httpBody = packed
        _ = try await send(req)
    }

    /// [v25.694] 寫回信箱：等待中的信（舊的在前，一次最多 100 筆）。中樞沒有信箱（404、405）丟 oldHub
    func pendingMail(app: String, build: String) async throws -> [HomeHubMail] {
        var c = URLComponents(url: base.appendingPathComponent("api/lifegood/outbox/pending"), resolvingAgainstBaseURL: false)
        c?.queryItems = [URLQueryItem(name: "app", value: app), URLQueryItem(name: "build", value: build)]
        guard let url = c?.url else { throw HomeHubError.badAddress }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        let data = try await send(req)
        guard let box = try? JSONDecoder().decode(HomeHubMailbox.self, from: data),
              box.version == HomeHubInbox.version else {
            throw HomeHubError.rejected("中樞的信看不懂，請把 LifeGood 更新到最新版")
        }
        return box.items
    }

    /// [v25.694] 回報寫好了沒（done／already／gone／rejected）；重複回報中樞不會改第一次的結果
    func report(_ results: [HomeHubReport], app: String) async throws {
        var req = URLRequest(url: base.appendingPathComponent("api/lifegood/outbox/results"))
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(HomeHubReportBody(app: app, results: results))
        _ = try await send(req)
    }

    private func send(_ request: URLRequest) async throws -> Data {
        var req = request
        req.setValue(key, forHTTPHeaderField: "X-API-Key")
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw HomeHubError.unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw HomeHubError.unreachable }
        switch http.statusCode {
        case 200..<300: return data
        case 401:       throw HomeHubError.wrongKey
        case 404, 405:  throw HomeHubError.oldHub
        default:
            struct Detail: Decodable { var detail: String }
            let text = (try? JSONDecoder().decode(Detail.self, from: data))?.detail
            throw HomeHubError.rejected(text ?? "家庭中樞回了錯誤（\(http.statusCode)）")
        }
    }

    /// 不跟著轉址走：金鑰只給使用者填的那一台
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}

// MARK: 什麼時候送

@MainActor
final class HomeHubSync: ObservableObject {
    static let shared = HomeHubSync()

    private static let enabledKey = "homehub_enabled"
    private static let addressKey = "homehub_address"
    private static let lastSentKey = "homehub_last_sent"
    private static let lastHashKey = "homehub_last_hash"
    private static let keyAccount = "homehub_api_key"
    private static let debounceSeconds = 20
    private static let minInterval: TimeInterval = 600
    /// [v25.694] 允許中樞寫回（預設關）
    private static let writeBackKey = "homehub_writeback"
    /// 自動看信箱最少隔幾秒（回前景、iCloud 拉完都會叫，不要連敲）
    private static let receiveGap: TimeInterval = 30
    /// App 開著時多久看一次有沒有新的信
    private static let receivePoll: TimeInterval = 180
    /// iCloud 拉完幾秒內算「剛拉過」（照 OrgMoveDueCenter）
    private static let pullFresh: TimeInterval = 120

    @Published private(set) var isEnabled = UserDefaults.standard.bool(forKey: HomeHubSync.enabledKey)
    @Published private(set) var isSending = false
    @Published private(set) var lastSent = UserDefaults.standard.object(forKey: HomeHubSync.lastSentKey) as? Date
    @Published private(set) var lastError: String?
    /// [v25.694] 中樞寫回
    @Published private(set) var writeBack = UserDefaults.standard.bool(forKey: HomeHubSync.writeBackKey)
    @Published private(set) var isReceiving = false
    /// 這次打開 App 之後，最後一次看到信箱的時間
    @Published private(set) var lastChecked: Date?
    /// 寫回的狀態（等 iCloud、錯誤原因）；nil＝沒事
    @Published private(set) var receiveStatus: String?
    @Published private(set) var receiveFailed = false
    /// 這台處理過的信（新的在前；設定頁列最近幾筆）
    @Published private(set) var inboxRecords = HomeHubInbox.loadRecords()

    private var expenseStore: ExpenseStore?
    private var financeStore: FinanceStore?
    private var lifeStore: LifeStore?
    private var cancellables = Set<AnyCancellable>()
    private var retry: Task<Void, Never>?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var receiveTimer: Task<Void, Never>?
    private var lastReceiveTry: Date?
    /// iCloud 這一輪拉取成功的時間（.cloudSyncDidFinishPull）
    private var lastPullOK: Date?
    /// 有新的信、在等這一輪 iCloud 拉完才寫
    private var waitingPull = false

    private init() {}

    var address: String { UserDefaults.standard.string(forKey: Self.addressKey) ?? "" }
    var hasKey: Bool { !(KeychainHelper.read(for: Self.keyAccount) ?? "").isEmpty }

    /// 啟動時呼叫一次（第二次起什麼都不做）：掛監聽，開著的話等一下送一次
    func start(expense: ExpenseStore, finance: FinanceStore, life: LifeStore) {
        guard expenseStore == nil else { return }
        expenseStore = expense
        financeStore = finance
        lifeStore = life
        expense.objectWillChange
            .merge(with: finance.objectWillChange)
            .merge(with: life.objectWillChange)
            .debounce(for: .seconds(Self.debounceSeconds), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.sendIfDue() }
            .store(in: &cancellables)
        // [v25.694] 中樞寫回：iCloud 這一輪拉完了（跟 OrgMoveDueCenter 同一個通知）。開著同步時要拉完才寫入
        NotificationCenter.default.publisher(for: .cloudSyncDidFinishPull)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in self?.cloudPullFinished(ok: (note.userInfo?["ok"] as? Bool) ?? false) }
            .store(in: &cancellables)
        // 啟動後先讓 iCloud 拉完再送
        schedule(after: TimeInterval(Self.debounceSeconds))
        // 開場動畫先跑完再看信箱（沒打開寫回什麼都不做）
        scheduleReceive(after: 5)
    }

    /// 設定頁〔儲存並測試〕：連得上才存、才打開，然後馬上送第一次。key 空白＝沿用已經存的
    func connect(address text: String, key typed: String) async {
        guard !isSending else { return }
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = trimmed.isEmpty ? (KeychainHelper.read(for: Self.keyAccount) ?? "") : trimmed
        isSending = true
        lastError = nil
        do {
            guard let base = HomeHubClient.baseURL(from: text) else { throw HomeHubError.badAddress }
            guard !key.isEmpty else { throw HomeHubError.missingKey }
            try await HomeHubClient(base: base, key: key).check()
            guard KeychainHelper.save(key, for: Self.keyAccount) else { throw HomeHubError.rejected("金鑰存不進這台的鑰匙圈") }
            UserDefaults.standard.set(base.absoluteString, forKey: Self.addressKey)
            UserDefaults.standard.set(true, forKey: Self.enabledKey)
            UserDefaults.standard.removeObject(forKey: Self.lastHashKey)
            isEnabled = true
            isSending = false
            await send(force: true)
        } catch {
            isSending = false
            lastError = error.localizedDescription
        }
    }

    /// 停止自動送，金鑰一起從這台刪掉（中樞裡已經收到的資料不動）
    func disconnect() {
        retry?.cancel()
        receiveTimer?.cancel()
        receiveTimer = nil
        KeychainHelper.delete(for: Self.keyAccount)
        // [v25.694] 寫回一起關（處理過的紀錄留著：又連上同一個中樞時不會再寫一次）
        for k in [Self.enabledKey, Self.lastHashKey, Self.lastSentKey, Self.writeBackKey] { UserDefaults.standard.removeObject(forKey: k) }
        isEnabled = false
        lastSent = nil
        lastError = nil
        writeBack = false
        waitingPull = false
        receiveStatus = nil
        receiveFailed = false
    }

    func sendNow() async { await send(force: true) }

    /// 離開 App 那一刻（LifeGoodApp）：跟系統要一點時間送完
    func sendOnBackground() {
        // [v25.694] App 開著時每 3 分鐘看一次信箱的那一條：離開就停（回前景 appBecameActive 重排）
        receiveTimer?.cancel()
        receiveTimer = nil
        guard isEnabled, !isSending, backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "LifeGoodHomeHub") { [weak self] in
            self?.endBackgroundTask()
        }
        Task { [weak self] in
            await self?.send(force: false)
            self?.endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    /// 回前景（LifeGoodApp）：上次在外面沒連上的，這時候補送；內容沒變就不送
    func appBecameActive() {
        let wait = Self.minInterval - Date().timeIntervalSince(lastSent ?? .distantPast)
        schedule(after: max(wait, TimeInterval(Self.debounceSeconds)))
        // [v25.694] 中樞寫回：回前景看一次信箱（開著 iCloud 同步時，有新的信才等這一輪拉完再寫）
        scheduleReceive(after: 2)
    }

    /// 自動送：離上次送成功不到 10 分鐘就排到那時候（重排會蓋掉前一個）
    private func sendIfDue() {
        schedule(after: Self.minInterval - Date().timeIntervalSince(lastSent ?? .distantPast))
    }

    private func schedule(after seconds: TimeInterval) {
        retry?.cancel()
        guard isEnabled else { return }
        retry = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0, min(seconds, 3600)) * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            // 已經輪到了：放掉這個把手，送到一半時資料又改，schedule 的 cancel 不會把這次傳送砍掉
            self.retry = nil
            if self.isSending {
                self.schedule(after: 30)
            } else {
                await self.send(force: false)
            }
        }
    }

    private func send(force: Bool) async {
        guard isEnabled, !isSending else { return }
        guard let e = expenseStore, let f = financeStore, let l = lifeStore else { return }
        isSending = true
        defer { isSending = false }
        do {
            if DataGuard.storesNotReady { throw HomeHubError.notReady }
            if CloudKitManager.shared.isShareParticipant { throw HomeHubError.shareParticipant }
            guard let base = HomeHubClient.baseURL(from: address) else { throw HomeHubError.badAddress }
            guard let key = KeychainHelper.read(for: Self.keyAccount), !key.isEmpty else { throw HomeHubError.missingKey }
            let client = HomeHubClient(base: base, key: key)
            // 先敲門：沒連上 Tailscale 時就不用花力氣打包整份
            try await client.check()
            let now = Date()
            var export = UnifiedExport.build(expense: e, finance: f, life: l)
            // 匯出時間另外寫在網址上：不放進內容，才比得出「跟上次一樣」
            export.exportDate = Date(timeIntervalSince1970: 0)
            let package = HomeHubPackage(export: export, summary: HomeHubSummary.make(expense: e, finance: f, life: l, now: now))
            let (body, hash) = try await Task.detached(priority: .utility) { () -> (Data, String) in
                let data = try package.encoded()
                let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                return (data, digest)
            }.value
            if !force, UserDefaults.standard.string(forKey: Self.lastHashKey) == hash {
                lastError = nil
                return
            }
            try await client.upload(body, exportedAt: now)
            // 送的途中按了〔停止〕：不要把狀態寫回去
            guard isEnabled else { return }
            UserDefaults.standard.set(hash, forKey: Self.lastHashKey)
            UserDefaults.standard.set(now, forKey: Self.lastSentKey)
            lastSent = now
            lastError = nil
        } catch {
            guard isEnabled else { return }
            lastError = error.localizedDescription
        }
    }

    // MARK: 中樞寫回（v25.694，D36；信的格式、判斷規則在 HomeHubInbox.swift）

    /// 設定頁「允許中樞寫回」（預設關）。打開就馬上看一次信箱
    func setWriteBack(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.writeBackKey)
        writeBack = on
        waitingPull = false
        receiveStatus = nil
        receiveFailed = false
        if on {
            Task { await self.receiveNow() }
        } else {
            receiveTimer?.cancel()
            receiveTimer = nil
        }
    }

    /// 設定頁的開關（$hub.writeBackSwitch）
    var writeBackSwitch: Bool {
        get { writeBack }
        set { setWriteBack(newValue) }
    }

    /// 設定頁〔現在收一次〕：不管 30 秒的間隔；開著 iCloud 同步、這一輪還沒拉完就先叫它拉
    func receiveNow() async {
        await receive(manual: true)
        // 看完 App 還在前景、沒有排著的：3 分鐘後再看
        if receiveTimer == nil, UIApplication.shared.applicationState == .active {
            scheduleReceive(after: Self.receivePoll)
        }
    }

    /// 開著 iCloud 同步時：這一輪拉成功 2 分鐘內才寫入（旅遊、待辦是整份同步，沒拉完就寫，推上去會蓋掉另一支手機剛改的）
    private var pullOK: Bool {
        guard CloudSyncManager.shared.isEnabled else { return true }
        guard let t = lastPullOK else { return false }
        return Date().timeIntervalSince(t) < Self.pullFresh
    }

    /// iCloud 這一輪拉完：成功就記時間；在等的、或一陣子沒看信箱了，看一次
    private func cloudPullFinished(ok: Bool) {
        guard ok else { return }
        lastPullOK = Date()
        guard isEnabled, writeBack else { return }
        if waitingPull || Date().timeIntervalSince(lastReceiveTry ?? .distantPast) >= Self.receiveGap {
            scheduleReceive(after: 1)
        }
    }

    /// 排一次看信箱（重排會蓋掉前一個）；看完 App 還在前景就 3 分鐘後再看
    private func scheduleReceive(after seconds: TimeInterval) {
        receiveTimer?.cancel()
        receiveTimer = nil
        guard isEnabled, writeBack else { return }
        receiveTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0, min(seconds, 3600)) * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.receiveTimer = nil
            await self.receive(manual: false)
            if self.receiveTimer == nil, UIApplication.shared.applicationState == .active {
                self.scheduleReceive(after: Self.receivePoll)
            }
        }
    }

    private static var appVersion: (version: String, build: String) {
        let info = Bundle.main.infoDictionary
        return ((info?["CFBundleShortVersionString"] as? String) ?? "", (info?["CFBundleVersion"] as? String) ?? "")
    }

    /// 拿信 → 寫入 → 等存檔 → 記下 → 回報 → 有寫入就送整份回中樞
    private func receive(manual: Bool) async {
        guard isEnabled, writeBack, !isReceiving, let life = lifeStore, let expense = expenseStore,
              let finance = financeStore else { return }
        if !manual, !waitingPull, Date().timeIntervalSince(lastReceiveTry ?? .distantPast) < Self.receiveGap { return }
        isReceiving = true
        defer { isReceiving = false }
        lastReceiveTry = Date()
        do {
            if DataGuard.storesNotReady { throw HomeHubError.notReady }
            if CloudKitManager.shared.isShareParticipant { throw HomeHubError.shareParticipant }
            guard let base = HomeHubClient.baseURL(from: address) else { throw HomeHubError.badAddress }
            guard let key = KeychainHelper.read(for: Self.keyAccount), !key.isEmpty else { throw HomeHubError.missingKey }
            let client = HomeHubClient(base: base, key: key)
            let app = Self.appVersion
            var mails: [HomeHubMail] = []
            var noMailbox = false
            do {
                mails = try await client.pendingMail(app: app.version, build: app.build)
            } catch HomeHubError.oldHub {
                // 中樞還沒有寫回信箱（404、405）：當成沒有信
                noMailbox = true
            }
            // 拿的途中按了停止、關了寫回
            guard isEnabled, writeBack else { return }
            lastChecked = Date()
            if mails.isEmpty {
                waitingPull = false
                receiveStatus = noMailbox ? "中樞還沒有寫回的信箱" : nil
                receiveFailed = false
                return
            }
            // 這台處理過的：只回報，不再寫一次（寫完之後在手機上又改了、刪了，重送的信不會把它改回去）
            let known = Dictionary(HomeHubInbox.loadRecords().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            var reports: [HomeHubReport] = []
            var reportKeys = Set<String>()
            var fresh: [HomeHubMail] = []
            for mail in mails {
                if let r = known[mail.key] {
                    reports.append(HomeHubReport(id: mail.idText, result: r.result, note: r.note))
                    reportKeys.insert(mail.key)
                } else {
                    fresh.append(mail)
                }
            }
            var wrote = false
            if !fresh.isEmpty {
                if pullOK {
                    waitingPull = false
                    let now = Date()
                    var made: [HomeHubInboxRecord] = []
                    for mail in fresh {
                        let o = HomeHubInbox.apply(mail, life: life, expense: expense, finance: finance, now: now)
                        if o.result == .done { wrote = true }
                        made.append(HomeHubInboxRecord(id: mail.key, kind: mail.kind, who: mail.who, result: o.result,
                                                       note: o.note, summary: o.summary, at: now, reported: false))
                        reports.append(HomeHubReport(id: mail.idText, result: o.result, note: o.note))
                        reportKeys.insert(mail.key)
                    }
                    // 存檔是在背景寫的（LifeStore.save）：等 2 秒，寫好了才記下、回報。
                    // 這 2 秒內 App 被關掉：沒記下，下次拿到同一封再套一次，編號、「設成什麼」都一樣，不會變兩筆
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    inboxRecords = HomeHubInbox.remember(made)
                } else {
                    // 開著 iCloud 同步、這一輪還沒拉完：先不寫，拉完（cloudPullFinished）再來一次
                    waitingPull = true
                    if manual {
                        CloudSyncManager.shared.syncNow()
                    } else {
                        CloudSyncManager.shared.syncNowIfDue()
                    }
                }
            }
            if !reports.isEmpty {
                try await client.report(reports, app: app.version)
                inboxRecords = HomeHubInbox.markReported(reportKeys)
            }
            receiveStatus = waitingPull ? "有 \(fresh.count) 筆等 iCloud 同步完再寫入" : nil
            receiveFailed = false
            // 有寫入：馬上把整份送回中樞，HUD 才看得到（不等 10 分鐘的間隔；內容一樣就不送）
            if wrote { await sendAfterWrite() }
        } catch {
            guard isEnabled, writeBack else { return }
            receiveStatus = error.localizedDescription
            receiveFailed = true
        }
    }

    // MARK: [v25.701 H2] 背景也看信箱（BGAppRefreshTask）

    /// 跟 Info.plist 的 BGTaskSchedulerPermittedIdentifiers 一字不差（不在那個清單裡，登記時會閃退，所以先檢查）
    private nonisolated static let refreshId = "com.lifegood.app.homehub.refresh"
    private static let refreshEvery: TimeInterval = 3600
    private nonisolated static var refreshAllowed: Bool {
        let ids = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
        return ids.contains(refreshId)
    }

    /// 一定要在 didFinishLaunching 結束前登記一次（AppDelegate）
    nonisolated static func registerBackgroundRefresh() {
        guard refreshAllowed else { return }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshId, using: .main) { task in
            Task { @MainActor in HomeHubSync.shared.runBackgroundRefresh(task) }
        }
    }

    /// 離開 App 那一刻排下一次；沒連結、沒打開寫回就不排（排過的拿掉）
    func scheduleBackgroundRefresh() {
        guard Self.refreshAllowed else { return }
        guard isEnabled, writeBack else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshId)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshId)
        request.earliestBeginDate = Date(timeIntervalSinceNow: Self.refreshEvery)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// 系統叫醒了：大約有 30 秒。開著 iCloud 同步時一樣要等這一輪拉完才寫（最多等 15 秒，等不到就留給下一次、或打開 App 時）
    private func runBackgroundRefresh(_ task: BGTask) {
        scheduleBackgroundRefresh()
        let work = Task { [weak self] in
            guard let self else { task.setTaskCompleted(success: false); return }
            // App 沒開著、被系統叫醒：畫面沒跑過，三份資料在這裡接上（跟 LifeGoodApp 用同一份）
            self.start(expense: AppStores.expense, finance: AppStores.finance, life: AppStores.life)
            guard self.isEnabled, self.writeBack else { task.setTaskCompleted(success: true); return }
            await self.receive(manual: true)
            var waited = 0
            while (self.waitingPull || self.isReceiving), waited < 15, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                waited += 1
            }
            task.setTaskCompleted(success: !Task.isCancelled && !self.receiveFailed)
        }
        task.expirationHandler = { work.cancel() }
    }

    /// 寫回之後：手上那次傳送送完（最多等 1 分鐘），再送一次整份
    private func sendAfterWrite() async {
        var waited = 0
        while isSending && waited < 60 {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            waited += 1
        }
        await send(force: false)
    }
}
