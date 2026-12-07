// 只編進 LifeGood（iPhone／iPad）；小鎮進度只存在這支手機（UserDefaults.standard 的 phone.town.state），不上 iCloud、不進 App Group、不寫 log、不 print
// [v25.657 第 11 版] 手機的磚頭小鎮（搶先試玩）：設定頁「搶先試玩」→ 全螢幕的 WKWebView，載入 App 裡附的 BrickTown.html。
// 跟電腦版是同一份檔（LifeGoodMac/BrickTown.html，也加進 iPhone target 的 Resources）；App 在頁面開始前放 window.__lgPhone = true，
// 頁面就換成手機的說法（不寫 Mac、不寫按鍵）、右上多〔離開〕（先送小鎮進度，再送 close）。
//
// • 入口只有 Xcode 裝的開發版、TestFlight 裝的版本看得到（PhoneTownGate：DEBUG，或 AppTransaction 的環境是 sandbox／xcode）；App Store 版看不到。
// • 傳進網頁的只有變動支出的 id、分類、整數金額（換磚頭用）和「別人請客」是／否（只讀分帳的 isHosted）；
//   不傳品項、備註、同行、分帳金額、名字、收入、帳號。網頁畫面只顯示磚頭數。
// • 只收六種訊息：ready、openExpense（分類要對得上 VariableCategory）、openIncome、openPage（variable／fixed）、saveTown（驗過才存）、close；別的一律不理。
// • 只載入 App 裡那一份 HTML（loadHTMLString，baseURL nil）；所有導覽（連結、拖進檔案）都擋掉、不開新視窗、不存網站資料。
// • 小鎮進度跟電腦版是分開的兩個（不上 iCloud）。驗證照電腦版 MacTownSave（LifeGoodMac/MacTownPage.swift），改一邊要改另一邊；
//   換磚頭的列照 MacTownRows（同一個檔案），改一邊要改另一邊。

import SwiftUI
import WebKit
import StoreKit

// MARK: - 入口：只有開發版、TestFlight 看得到

/// 這支 App 是不是 Xcode 裝的開發版或 TestFlight 版。第一次用到時查一次（App Store 的 AppTransaction）；查不到就當成不是。
/// 送審時 App Review 也是 sandbox 環境、分不出跟 TestFlight 的差別：所以 TestFlight 版還要這支手機自己在管理控制台
/// （關於連點、要密碼）打開 optInKey 才看得到入口；Xcode 開發版不用。
final class PhoneTownGate: ObservableObject {
    static let shared = PhoneTownGate()
    /// 管理控制台的本機開關（UserDefaults.standard；不同步、不進備份）
    static let optInKey = "phone.town.optIn"

    static var isDebugBuild: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    @Published private(set) var isAvailable: Bool

    private init() {
        #if DEBUG
        isAvailable = true
        #else
        isAvailable = false
        Task { @MainActor [weak self] in
            let ok: Bool = await PhoneTownGate.isTestBuild()
            self?.isAvailable = ok
        }
        #endif
    }

    /// TestFlight（sandbox）、Xcode（xcode）才是 true；App Store（production）、查不到都是 false
    private static func isTestBuild() async -> Bool {
        do {
            let result: VerificationResult<AppTransaction> = try await AppTransaction.shared
            let env: AppStore.Environment
            switch result {
            case .verified(let t):
                env = t.environment
            case .unverified(let t, _):
                env = t.environment
            }
            return env == .sandbox || env == .xcode
        } catch {
            return false
        }
    }
}

/// 設定頁「搶先試玩」那一塊：看得到才畫；點了全螢幕打開小鎮。
/// 放在 SettingsView 的「靈動島今日行程／桌面小工具／Apple Watch」那一組裡（List 那一層維持 10 個子項）
struct PhoneTownSettingsBlock: View {
    @ObservedObject private var gate = PhoneTownGate.shared
    @AppStorage(PhoneTownGate.optInKey) private var optIn = false
    @State private var showTown = false

    /// Xcode 開發版：直接看得到；TestFlight 版：還要打開管理控制台的本機開關；App Store 版：看不到
    private var shows: Bool { gate.isAvailable && (PhoneTownGate.isDebugBuild || optIn) }

    var body: some View {
        if shows {
            Section {
                Button {
                    showTown = true
                } label: {
                    PhoneTownSettingsRow()
                }
                // 掛在這一列上（掛在整個 Section 會分到標題、內容、說明三個地方）
                .fullScreenCover(isPresented: $showTown) {
                    PhoneTownPage().appStores()
                }
            } header: {
                Text("搶先試玩")
            } footer: {
                Text("只有 TestFlight 或 Xcode 裝的版本看得到。磚頭照變動支出換算，只在這支手機上算、只存在這支手機，跟電腦版的小鎮是分開的；畫面上只有磚頭數，沒有金額。")
            }
        }
    }
}

private struct PhoneTownSettingsRow: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "building.2.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Color.orange.gradient)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text("磚頭小鎮（測試版）")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text("變動支出換成磚頭，蓋自己的小鎮")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - 小鎮頁（全螢幕）

/// 小鎮裡走到便利商店／超市：在小鎮上面開記帳表單（帶好分類）
private struct PhoneTownAddExpense: Identifiable {
    let id = UUID()
    let category: VariableCategory
}

struct PhoneTownPage: View {
    @EnvironmentObject private var expenseStore: ExpenseStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var bridge = PhoneTownBridge()
    @State private var addExpense: PhoneTownAddExpense? = nil
    @State private var showAddIncome = false
    /// 〔帳本〕、家的〔打開固定支出〕：關掉小鎮，記帳模式切到那一頁（主畫面照這兩個鍵切）
    @AppStorage("appMode") private var appMode: String = AppMode.expense.rawValue
    @AppStorage("expense_feature") private var expenseFeatureRaw: String = ExpenseFeature.overview.rawValue

    var body: some View {
        incomeLayer
            .sheet(item: $addExpense) { a in
                AddExpenseView(expenseType: .variable, preset: AddExpensePreset(variableCategory: a.category))
                    .appStores()
            }
    }

    private var incomeLayer: some View {
        lifecycleLayer
            .sheet(isPresented: $showAddIncome) {
                AddIncomeView().appStores()
            }
    }

    private var lifecycleLayer: some View {
        page
            .onAppear { start() }
            .onReceive(expenseStore.$expenses) { list in
                bridge.update(rows: PhoneTownRows.make(list, split: ExpenseSplitStore.shared.index))
            }
            // 分帳變了（別人請客勾上、拿掉）也重算朋友磚頭。$book 在改值之前送出：用送來的那一份重建索引，不讀 shared.index
            .onReceive(ExpenseSplitStore.shared.$book) { book in
                bridge.update(rows: PhoneTownRows.make(expenseStore.expenses, split: ExpenseSplitIndex(book: book)))
            }
    }

    @ViewBuilder
    private var page: some View {
        if bridge.loadFailed {
            PhoneTownMissing { dismiss() }
        } else {
            PhoneTownWebView(bridge: bridge)
                // 頁面自己用 env(safe-area-inset-*) 讓開瀏海和底部（viewport-fit=cover）；鍵盤出來時照常縮（取名字要打字）
                .ignoresSafeArea(.container)
                // 深色模式時狀態列是白字、天空是淺藍：收起來（頁面自己用 env(safe-area-inset-top) 讓開瀏海）
                .statusBarHidden(true)
                .background(Color(red: 0.80, green: 0.92, blue: 1.0).ignoresSafeArea())
                .overlay(alignment: .topLeading) { fallbackClose }
        }
    }

    /// 頁面一直沒說 ready、或說畫不出來（WebGL 開不起來）：給一顆原生的〔關閉〕，不會被關在裡面
    @ViewBuilder
    private var fallbackClose: some View {
        if bridge.needsNativeClose {
            Button {
                dismiss()
            } label: {
                Label("關閉", systemImage: "xmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
            }
            .padding(.leading, 16)
            .padding(.top, 8)
        }
    }

    /// 橋存著的四個動作只抓 Binding 和 dismiss，不抓整個頁面（頁面裡有 @StateObject bridge：抓了會變成 bridge → 動作 → 頁面 → bridge 的循環，
    /// 關掉小鎮之後 WKWebView 放不掉）
    private func start() {
        let addBinding: Binding<PhoneTownAddExpense?> = $addExpense
        let incomeBinding: Binding<Bool> = $showAddIncome
        let modeBinding: Binding<String> = $appMode
        let featureBinding: Binding<String> = $expenseFeatureRaw
        let close: DismissAction = dismiss
        bridge.onOpenExpense = { category in
            addBinding.wrappedValue = PhoneTownAddExpense(category: category)
        }
        bridge.onOpenIncome = {
            incomeBinding.wrappedValue = true
        }
        bridge.onOpenPage = { page in
            modeBinding.wrappedValue = AppMode.expense.rawValue
            featureBinding.wrappedValue = page.rawValue
            // 設定頁是 MainTabView 的 isSettingsActive：appMode 本來就是「記帳」時 onChange(of: appMode) 不會跑、
            // 關掉小鎮後還停在設定。換 routeToken，主畫面就把設定頁關掉（同小工具、交接提醒的做法）
            DeepLinkRouter.shared.markRoute()
            close()
        }
        bridge.onClose = {
            close()
        }
        bridge.start(rows: PhoneTownRows.make(expenseStore.expenses, split: ExpenseSplitStore.shared.index))
    }
}

/// 找不到小鎮檔案時（不應該發生）
private struct PhoneTownMissing: View {
    let close: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "cube")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("磚頭小鎮暫時打不開")
                .font(.headline)
            Text("關掉再打開一次試試看")
                .foregroundStyle(.secondary)
            Button("關閉") { close() }
                .buttonStyle(.borderedProminent)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }
}

/// 換磚頭用的最少資料：變動支出、有分類、金額 ≥ 1；照日期、再照 id 排（網頁照這個順序累積零頭）。
/// 照電腦版 MacTownRows（LifeGoodMac/MacTownPage.swift），改一邊要改另一邊
enum PhoneTownRows {
    static func make(_ list: [Expense], split: ExpenseSplitIndex) -> [[Any]] {
        let rows: [Expense] = list.filter { e in
            e.expenseType == .variable && e.variableCategory != nil && e.amount.isFinite && e.amount >= 1
        }
        let sorted: [Expense] = rows.sorted { a, b in
            if a.date != b.date { return a.date < b.date }
            return a.id.uuidString < b.id.uuidString
        }
        var out: [[Any]] = []
        out.reserveCapacity(sorted.count)
        for e in sorted {
            guard let cat = e.variableCategory else { continue }
            let whole: Double = min(e.amount.rounded(.down), 1_000_000_000)
            // 第 4 欄＝別人請客（只有是／否）→ 網頁換朋友磚頭、不換這個分類的磚頭
            let hosted: Bool = split.split(for: e)?.isHosted ?? false
            out.append([e.id.uuidString, cat.rawValue, Int(whole), hosted])
        }
        return out
    }
}

struct PhoneTownWebView: UIViewRepresentable {
    let bridge: PhoneTownBridge

    func makeUIView(context: Context) -> WKWebView {
        bridge.webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// WKUserContentController 會強引用 handler：用這個轉一手，頁面關掉時 bridge 才放得掉
private final class PhoneTownWeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: PhoneTownBridge?

    init(_ target: PhoneTownBridge) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        let body = message.body
        MainActor.assumeIsolated {
            target?.receive(body)
        }
    }
}

@MainActor
final class PhoneTownBridge: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    static let handlerName = "lifegood"

    let webView: WKWebView
    @Published private(set) var loadFailed = false
    /// 頁面一直沒說 ready（10 秒）、或說畫不出來：顯示原生的〔關閉〕
    @Published private(set) var needsNativeClose = false

    var onOpenExpense: ((VariableCategory) -> Void)?
    var onOpenIncome: (() -> Void)?
    var onOpenPage: ((ExpenseFeature) -> Void)?
    var onClose: (() -> Void)?

    private let content: WKUserContentController
    private var ready = false
    private var started = false
    private var rows: [[Any]] = []
    /// 存的那份讀得懂（或還沒有）才可以存；讀不懂的不蓋掉（可能是比較新的版本存的）
    private var canSave = false
    /// 網頁那一邊被系統收掉後重新載入過幾次（最多兩次，不會一直重來）
    private var reloads = 0

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        content = config.userContentController
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        content.add(PhoneTownWeakHandler(self), name: Self.handlerName)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsLinkPreview = false
        webView.isOpaque = false
        webView.backgroundColor = .clear
        // 小鎮自己處理拖曳、雙指；網頁本身不捲、不彈、不放大
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
    }

    /// 第一次打開：先把存的小鎮放進頁面（window.__lgTownSaved），再載入
    func start(rows newRows: [[Any]]) {
        rows = newRows
        guard !started else { push(); return }
        started = true
        let saved = PhoneTownStore.load()
        canSave = saved.canSave
        content.removeAllUserScripts()
        content.addUserScript(WKUserScript(source: Self.seed(saved.town), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        load()
        // 10 秒還沒 ready：多一顆原生的〔關閉〕
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard let self, !self.ready else { return }
            self.needsNativeClose = true
        }
    }

    /// 只放 JSONSerialization 產生的字（App 驗過的小鎮；沒有＝null）
    static func seed(_ town: [String: Any]?) -> String {
        let head = "window.__lgPhone = true;\n"
        guard let town, JSONSerialization.isValidJSONObject(town),
              let data = try? JSONSerialization.data(withJSONObject: town),
              let json = String(data: data, encoding: .utf8) else { return head + "window.__lgTownSaved = null;" }
        return head + "window.__lgTownSaved = " + json + ";"
    }

    private func load() {
        guard let url = Bundle.main.url(forResource: "BrickTown", withExtension: "html"),
              let html = try? String(contentsOf: url, encoding: .utf8) else {
            loadFailed = true
            return
        }
        webView.loadHTMLString(html, baseURL: nil)
    }

    /// 帳本變了就重新傳（網頁自己算磚頭、比對上一次多了幾塊；一樣的資料再傳一次也不會跳提示）
    func update(rows newRows: [[Any]]) {
        rows = newRows
        push()
    }

    private func push() {
        guard ready else { return }
        let payload: [String: Any] = ["v": 1, "expenses": rows, "canSave": canSave]
        guard JSONSerialization.isValidJSONObject(payload),
              let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.lgTown && window.lgTown.setData(" + json + ")", completionHandler: nil)
    }

    // MARK: 網頁送來的訊息（只認得這幾種）

    func receive(_ body: Any) {
        guard let dict = body as? [String: Any], let type = dict["type"] as? String else { return }
        switch type {
        case "ready":
            ready = true
            // 畫不出來（WebGL 開不起來）：頁面上可能沒有〔離開〕，給原生的〔關閉〕
            needsNativeClose = (dict["ok"] as? Bool) == false
            push()
        case "openExpense":
            guard let raw = dict["category"] as? String, let category = VariableCategory(rawValue: raw) else { return }
            onOpenExpense?(category)
        case "openIncome":
            onOpenIncome?()
        case "openPage":
            guard let page = dict["page"] as? String else { return }
            if page == "variable" { onOpenPage?(.variable) } else if page == "fixed" { onOpenPage?(.fixed) }
        case "saveTown":
            // 驗不過、現在不能存 → 不存，跟網頁說這次沒存到
            guard let town = dict["town"] as? [String: Any] else { return }
            if !(canSave && PhoneTownStore.save(town)) {
                webView.evaluateJavaScript("window.lgTown && window.lgTown.saved(false)", completionHandler: nil)
            }
        case "close":
            onClose?()
        default:
            return
        }
    }

    // MARK: 只准載入一開始那一份；點連結、拖進東西都擋掉

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        let url = navigationAction.request.url
        let isInitial = navigationAction.navigationType == .other && (url == nil || url?.absoluteString == "about:blank")
        return isInitial ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        nil
    }

    /// 網頁那一邊被系統收掉（在背景太久、記憶體不夠）：畫面變空白、頁面上的〔離開〕也不見了。
    /// WebKit 自己的重新載入會被上面擋掉，所以先給原生的〔關閉〕，再用存著的最新那份小鎮重新載入
    ///（不能沿用一開始放進去的那份：這次蓋的店、鋪的路會被舊的蓋掉）。重新 ready 之後原生〔關閉〕會再收起來。
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        ready = false
        needsNativeClose = true
        reloads += 1
        guard reloads <= 2 else { return }
        let saved = PhoneTownStore.load()
        canSave = saved.canSave
        content.removeAllUserScripts()
        content.addUserScript(WKUserScript(source: Self.seed(saved.town), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        load()
    }
}

// MARK: - 存讀（UserDefaults.standard 的 phone.town.state；只有這支手機）

enum PhoneTownStore {
    static let key = "phone.town.state"

    /// 存的那份：讀得懂就給頁面；沒有＝空的小鎮、可以存；有但讀不懂＝空的小鎮、不准存（不蓋掉，可能是比較新的版本存的）
    static func load() -> (town: [String: Any]?, canSave: Bool) {
        guard let stored = UserDefaults.standard.object(forKey: key) else { return (nil, true) }
        // 不是字典（以後的版本換了存法）、或驗不過：都當成讀不懂，不蓋掉
        guard let raw = stored as? [String: Any], let town = PhoneTownSave.clean(raw) else { return (nil, false) }
        return (town, true)
    }

    /// 驗過才存；驗不過回 false
    static func save(_ raw: [String: Any]) -> Bool {
        guard let town = PhoneTownSave.clean(raw) else { return false }
        UserDefaults.standard.set(town, forKey: key)
        return true
    }
}

/// 小鎮進度：只留白名單欄位、每個值都驗範圍；有一項不對整包不收（nil）。
/// 存之前（網頁送來）、讀出來（本機那份）都過這一關；網頁讀回去時還會照網頁的規則（地、格子、店不能疊）再整包驗一次。
/// 沒有金額、帳的 id、人名（店名是使用者在小鎮裡自己取的字）。
/// 照電腦版 MacTownSave（LifeGoodMac/MacTownPage.swift），改一邊要改另一邊
enum PhoneTownSave {
    /// 15 種磚頭（14 類＋朋友磚頭）的 id；交通磚頭不能蓋店
    static let brickIDs: [String] = ["food", "transportation", "vehicle", "stock", "realEstate", "tax", "taxSaving",
                                     "entertainment", "shopping", "dailyNecessities", "medical", "education", "social", "other", "friends"]
    static let friendKinds: [String] = ["ktv", "bowling", "billiards", "stadium"]
    /// 12 × 12 格
    static let cells = 144

    static func clean(_ t: [String: Any]) -> [String: Any]? {
        guard t["v"] as? Int == 1 else { return nil }
        guard let land = t["land"] as? String, land.unicodeScalars.count == cells,
              land.unicodeScalars.allSatisfy({ c in c == "B" || c == "W" || c == "O" }) else { return nil }
        guard let rawShops = t["shops"] as? [Any], rawShops.count <= cells else { return nil }
        var shops: [[String: Any]] = []
        var ids: Set<String> = []
        for x in rawShops {
            guard let sh = x as? [String: Any], let one = shop(sh), let id = one["id"] as? String, !ids.contains(id) else { return nil }
            ids.insert(id)
            shops.append(one)
        }
        guard let rawRoads = t["roads"] as? [Any], rawRoads.count <= cells else { return nil }
        var roads: [Int] = []
        for x in rawRoads {
            guard let i = x as? Int, i >= 0, i < cells, !roads.contains(i) else { return nil }
            roads.append(i)
        }
        guard let rawSpent = t["spent"] as? [String: Any] else { return nil }
        var spent: [String: Int] = [:]
        for k in brickIDs {
            // 沒有＝0
            guard let v = rawSpent[k] else {
                spent[k] = 0
                continue
            }
            guard let n = v as? Int, n >= 0, n <= 10_000_000 else { return nil }
            spent[k] = n
        }
        guard let next = t["nextShopId"] as? Int, next >= 1, next <= 1_000_000 else { return nil }
        var out: [String: Any] = ["v": 1, "land": land, "shops": shops, "roads": roads, "spent": spent,
                                  "nextShopId": next, "settings": settings(t["settings"])]
        // 位置、鏡頭看不懂就不放（網頁從廣場開始）
        if let p = t["player"] as? [String: Any], let x = number(p["x"], limit: 200), let z = number(p["z"], limit: 200),
           let yaw = number(p["yaw"], limit: 1_000) {
            out["player"] = ["x": x, "z": z, "yaw": yaw]
        }
        if let c = t["cam"] as? [String: Any], let yaw = number(c["yaw"], limit: 1_000), let pitch = number(c["pitch"], limit: 2),
           let dist = number(c["dist"], limit: 50) {
            out["cam"] = ["yaw": yaw, "pitch": pitch, "dist": dist]
        }
        return out
    }

    /// 一家店：id（shop-數字）、格子、磚頭種類（不是交通）、規模 1～3、門朝哪邊、用了幾塊、店名 1～12 個字（沒有控制字元）；
    /// 朋友磚頭的店要有 kind（KTV、保齡球館、撞球館、棒球場）；開店日期看不懂就不放
    private static func shop(_ sh: [String: Any]) -> [String: Any]? {
        guard let id = sh["id"] as? String, id.hasPrefix("shop-"), id.count <= 12,
              let n = Int(String(id.dropFirst(5))), n >= 1 else { return nil }
        guard let i = sh["i"] as? Int, i >= 0, i < cells else { return nil }
        guard let cat = sh["cat"] as? String, brickIDs.contains(cat), cat != "transportation" else { return nil }
        guard let size = sh["size"] as? Int, size >= 1, size <= 3 else { return nil }
        guard let face = sh["face"] as? String, ["N", "E", "S", "W"].contains(face) else { return nil }
        guard let used = sh["used"] as? Int, used >= 0, used <= 1_000_000 else { return nil }
        guard let name = sh["name"] as? String, name.unicodeScalars.count >= 1, name.unicodeScalars.count <= 12,
              name.unicodeScalars.allSatisfy({ c in c.value >= 0x20 && (c.value < 0x7F || c.value > 0x9F) }) else { return nil }
        var out: [String: Any] = ["id": id, "i": i, "cat": cat, "size": size, "face": face, "used": used, "name": name]
        if cat == "friends" {
            guard let kind = sh["kind"] as? String, friendKinds.contains(kind) else { return nil }
            out["kind"] = kind
        }
        if let d = sh["builtOn"] as? String, isDay(d) {
            out["builtOn"] = d
        }
        return out
    }

    /// 聲音、減少動態效果、視角；看不懂的換預設值
    private static func settings(_ x: Any?) -> [String: Any] {
        let s = x as? [String: Any] ?? [:]
        let motion = s["motion"] as? String ?? ""
        return ["sound": s["sound"] as? Bool ?? false,
                "motion": ["auto", "reduce", "normal"].contains(motion) ? motion : "auto",
                "view": (s["view"] as? String) == "first" ? "first" : "third"]
    }

    /// 有限的數字、絕對值不超過 limit
    private static func number(_ x: Any?, limit: Double) -> Double? {
        guard let d = x as? Double, d.isFinite, abs(d) <= limit else { return nil }
        return d
    }

    /// "2026-12-04" 這樣的字（四碼年、兩碼月、兩碼日）
    private static func isDay(_ d: String) -> Bool {
        let u = Array(d.unicodeScalars)
        guard u.count == 10, u[4] == "-", u[7] == "-" else { return false }
        for (k, c) in u.enumerated() where k != 4 && k != 7 {
            guard c.value >= 0x30 && c.value <= 0x39 else { return false }
        }
        return true
    }
}
