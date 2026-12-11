// 只編進 LifeGoodMac；只寫白名單鍵、寫前重抓、條件寫入
// [v25.652 mac8] 磚頭小鎮頁：用 WKWebView 顯示 App 裡附的 BrickTown.html（方塊小鎮，three.js 內嵌，不連網）。
//
// • 小鎮本身不寫任何資料：走到便利商店／超市／公司只是請 MacEditCenter 打開原生表單（寫入照原本的路徑：先重抓、條件寫入）。
// • 傳進網頁的只有變動支出的 id、分類、整數金額（換磚頭用）；不傳品項、備註、同行、分帳、收入、帳號。網頁畫面只顯示磚頭數。
// • 只收五種訊息：ready、openExpense（分類要對得上 VariableCategory）、openIncome、openPage（variable／fixed）、
//   [v25.653] saveTown（town 要是字典，驗不過不存）；別的一律不理。
// • 只載入 App 裡那一份 HTML（loadHTMLString，baseURL nil）；所有導覽（拖進檔案、連結）都擋掉、不開新視窗、不存網站資料。
// • 不寫 log、不 print。
// • [v25.653 mac9] 可以蓋店、取名、改名、擴大營業、鋪路、圈地；別人請客的那頓換朋友磚頭（每列第 4 欄只傳是／否，
//   只讀 money.splitIndex.isHosted；不傳名字、不傳分帳金額）。小鎮進度：網頁送 saveTown → MacTownSave.clean 驗過 →
//   MacGameModel.saveTown 存進 mac.game.state.<雜湊> 的 "town"（只在 MacGameModel 讀寫 UserDefaults）。
//   開頁前把存的放進 window.__lgTownSaved（WKUserScript、只放 JSONSerialization 產生的字）；換帳號就重新載入。
//   App 說還不能存（快照、還沒抓完、比較新的版本存的）時傳 canSave＝false，網頁就不讓蓋。

import SwiftUI
import WebKit

struct MacTownPage: View {
    @EnvironmentObject private var money: MacMoneyStore
    @EnvironmentObject private var ui: MacUIState
    @EnvironmentObject private var edit: MacEditCenter
    @EnvironmentObject private var game: MacGameModel
    @StateObject private var bridge = MacTownBridge()

    var body: some View {
        Group {
            if bridge.loadFailed {
                MacTownMissing()
            } else {
                MacTownWebView(bridge: bridge)
            }
        }
        .onAppear {
            bridge.attach(edit: edit, ui: ui, game: game)
            bridge.update(rows: MacTownRows.make(money.expenses, split: money.splitIndex), canSave: game.townCanSave)
        }
        .onReceive(money.$expenses) { list in
            bridge.update(rows: MacTownRows.make(list, split: money.splitIndex), canSave: game.townCanSave)
        }
        // [v25.653 mac9] 分帳變了（別人請客勾上、拿掉）也重算朋友磚頭
        .onReceive(money.$splitIndex) { idx in
            bridge.update(rows: MacTownRows.make(money.expenses, split: idx), canSave: game.townCanSave)
        }
        // [v25.653 mac9] 遊戲重算過（抓完資料、換成快照、換帳號）：可不可以存跟著變
        .onReceive(game.$snapshot) { _ in
            bridge.update(canSave: game.townCanSave)
        }
    }
}

/// 找不到小鎮檔案時（不應該發生）
fileprivate struct MacTownMissing: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "cube")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("磚頭小鎮暫時打不開")
                .font(.headline)
            Text("重新打開 LifeGood 再試一次")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 換磚頭用的最少資料：變動支出、有分類、金額大於 0；照日期、再照 id 排（網頁照這個順序累積零頭）
/// [v25.657] 手機版 PhoneTownRows（LifeGood/Views/PhoneTownPage.swift）照抄這裡，改一邊要改另一邊
enum MacTownRows {
    static func make(_ list: [Expense], split: MacSplitIndex) -> [[Any]] {
        let rows = list.filter { e in
            e.expenseType == .variable && e.variableCategory != nil && e.amount.isFinite && e.amount >= 1
        }
        let sorted = rows.sorted { a, b in
            if a.date != b.date { return a.date < b.date }
            return a.id.uuidString < b.id.uuidString
        }
        var out: [[Any]] = []
        out.reserveCapacity(sorted.count)
        for e in sorted {
            guard let cat = e.variableCategory else { continue }
            let whole = min(e.amount.rounded(.down), 1_000_000_000)
            // [v25.653 mac9] 第 4 欄＝別人請客（只有是／否）→ 網頁換朋友磚頭、不換這個分類的磚頭
            out.append([e.id.uuidString, cat.rawValue, Int(whole), split.isHosted(e)])
        }
        return out
    }
}

struct MacTownWebView: NSViewRepresentable {
    let bridge: MacTownBridge

    func makeNSView(context: Context) -> WKWebView {
        bridge.webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

/// WKUserContentController 會強引用 handler：用這個轉一手，頁面關掉時 bridge 才放得掉
fileprivate final class MacTownWeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: MacTownBridge?

    init(_ target: MacTownBridge) {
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
final class MacTownBridge: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    static let handlerName = "lifegood"

    let webView: WKWebView
    @Published private(set) var loadFailed = false
    private let content: WKUserContentController
    private weak var edit: MacEditCenter?
    private weak var ui: MacUIState?
    private weak var game: MacGameModel?
    private var ready = false
    private var rows: [[Any]] = []
    /// [v25.653 mac9] App 說可不可以存（傳給網頁；不能存時網頁不讓蓋）
    private var canSave = false
    /// [v25.653 mac9] 載入過了沒、用哪個帳號雜湊讀的小鎮（換帳號就重新載入）
    private var didLoad = false
    private var loadedHash: String? = nil

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        content = config.userContentController
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        content.add(MacTownWeakHandler(self), name: Self.handlerName)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsMagnification = false
        webView.allowsBackForwardNavigationGestures = false
    }

    func attach(edit: MacEditCenter, ui: MacUIState, game: MacGameModel) {
        self.edit = edit
        self.ui = ui
        self.game = game
        loadIfNeeded()
    }

    /// [v25.653 mac9] 第一次、或換了帳號：先把那個帳號存的小鎮放進頁面（window.__lgTownSaved），再載入
    private func loadIfNeeded() {
        guard let game else { return }
        let saved = game.townSaved()
        if didLoad && saved.hash == loadedHash { return }
        didLoad = true
        loadedHash = saved.hash
        ready = false
        content.removeAllUserScripts()
        content.addUserScript(WKUserScript(source: Self.seed(saved.town), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        load()
    }

    /// 只放 JSONSerialization 產生的字（App 驗過的小鎮；沒有＝null）
    static func seed(_ town: [String: Any]?) -> String {
        guard let town, JSONSerialization.isValidJSONObject(town),
              let data = try? JSONSerialization.data(withJSONObject: town),
              let json = String(data: data, encoding: .utf8) else { return "window.__lgTownSaved = null;" }
        return "window.__lgTownSaved = " + json + ";"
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
    func update(rows newRows: [[Any]], canSave can: Bool) {
        rows = newRows
        canSave = can
        loadIfNeeded()
        push()
    }

    /// [v25.653 mac9] 只有「可不可以存」可能變了（遊戲重算過）
    func update(canSave can: Bool) {
        loadIfNeeded()
        guard can != canSave else { return }
        canSave = can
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
            push()
            webView.window?.makeFirstResponder(webView)
        case "openExpense":
            guard let raw = dict["category"] as? String, let category = VariableCategory(rawValue: raw) else { return }
            edit?.newExpense(category: category)
        case "openIncome":
            edit?.newIncome()
        case "openPage":
            guard let page = dict["page"] as? String else { return }
            if page == "variable" { ui?.page = .variable } else if page == "fixed" { ui?.page = .fixed }
        case "saveTown":
            // [v25.653 mac9] 驗不過、現在不能存 → 不存，跟網頁說這次沒存到
            guard let town = dict["town"] as? [String: Any] else { return }
            if game?.saveTown(town) != true {
                webView.evaluateJavaScript("window.lgTown && window.lgTown.saved(false)", completionHandler: nil)
            }
        default:
            return
        }
    }

    // MARK: 只准載入一開始那一份；拖進檔案、點連結都擋掉

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        let url = navigationAction.request.url
        let isInitial = navigationAction.navigationType == .other && (url == nil || url?.absoluteString == "about:blank")
        return isInitial ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        nil
    }
}

/// [v25.653 mac9] 小鎮進度（mac.game.state.<雜湊> 裡的 "town"）：只留白名單欄位、每個值都驗範圍；有一項不對整包不收（nil）。
/// 存之前（網頁送來）、讀出來（本機那份）都過這一關；網頁讀回去時還會照網頁的規則（地、格子、店不能疊）再整包驗一次。
/// 沒有金額、帳的 id、人名（店名是使用者在小鎮裡自己取的字）。
/// [v25.657] 手機版 PhoneTownSave（LifeGood/Views/PhoneTownPage.swift）照抄這裡；小鎮檔兩邊共用，改一邊要改另一邊
enum MacTownSave {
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
            // 朋友磚頭是這版才有：沒有＝0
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
