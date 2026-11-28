// 只編進 LifeGoodMac；只寫白名單鍵、寫前重抓、條件寫入
// [v25.649 mac8] 磚頭小鎮頁：用 WKWebView 顯示 App 裡附的 BrickTown.html（方塊小鎮，three.js 內嵌，不連網）。
//
// • 小鎮本身不寫任何資料：走到便利商店／超市／公司只是請 MacEditCenter 打開原生表單（寫入照原本的路徑：先重抓、條件寫入）。
// • 傳進網頁的只有變動支出的 id、分類、整數金額（換磚頭用）；不傳品項、備註、同行、分帳、收入、帳號。網頁畫面只顯示磚頭數。
// • 只收四種訊息：ready、openExpense（分類要對得上 VariableCategory）、openIncome、openPage（variable／fixed）；別的一律不理。
// • 只載入 App 裡那一份 HTML（loadHTMLString，baseURL nil）；所有導覽（拖進檔案、連結）都擋掉、不開新視窗、不存網站資料。
// • 不寫 log、不 print。這一版不存小鎮進度（下一版蓋店時才存，只存 UserDefaults 的 mac.game.state）。

import SwiftUI
import WebKit

struct MacTownPage: View {
    @EnvironmentObject private var money: MacMoneyStore
    @EnvironmentObject private var ui: MacUIState
    @EnvironmentObject private var edit: MacEditCenter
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
            bridge.attach(edit: edit, ui: ui)
            bridge.update(rows: MacTownRows.make(money.expenses))
        }
        .onReceive(money.$expenses) { list in
            bridge.update(rows: MacTownRows.make(list))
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
enum MacTownRows {
    static func make(_ list: [Expense]) -> [[Any]] {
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
            out.append([e.id.uuidString, cat.rawValue, Int(whole)])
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
    private weak var edit: MacEditCenter?
    private weak var ui: MacUIState?
    private var ready = false
    private var rows: [[Any]] = []

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        config.userContentController.add(MacTownWeakHandler(self), name: Self.handlerName)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsMagnification = false
        webView.allowsBackForwardNavigationGestures = false
        load()
    }

    func attach(edit: MacEditCenter, ui: MacUIState) {
        self.edit = edit
        self.ui = ui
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
        let payload: [String: Any] = ["v": 1, "expenses": rows]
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
