import Foundation
import UIKit
import Combine
import CryptoKit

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
// • 只送不收：中樞壞了、連不到，App 的資料一個字都不會變，只在設定頁寫原因。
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

    @Published private(set) var isEnabled = UserDefaults.standard.bool(forKey: HomeHubSync.enabledKey)
    @Published private(set) var isSending = false
    @Published private(set) var lastSent = UserDefaults.standard.object(forKey: HomeHubSync.lastSentKey) as? Date
    @Published private(set) var lastError: String?

    private var expenseStore: ExpenseStore?
    private var financeStore: FinanceStore?
    private var lifeStore: LifeStore?
    private var cancellables = Set<AnyCancellable>()
    private var retry: Task<Void, Never>?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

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
        // 啟動後先讓 iCloud 拉完再送
        schedule(after: TimeInterval(Self.debounceSeconds))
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
        KeychainHelper.delete(for: Self.keyAccount)
        for k in [Self.enabledKey, Self.lastHashKey, Self.lastSentKey] { UserDefaults.standard.removeObject(forKey: k) }
        isEnabled = false
        lastSent = nil
        lastError = nil
    }

    func sendNow() async { await send(force: true) }

    /// 離開 App 那一刻（LifeGoodApp）：跟系統要一點時間送完
    func sendOnBackground() {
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
}
