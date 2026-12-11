import SwiftUI
import UIKit
import AVFoundation
import VisionKit
import Vision
import PhotosUI
import ImageIO

// MARK: - 掃電子發票（v25.660）
//
// 使用者要求：記支出的畫面有一顆相機按鈕，直接對發票下方兩個 QR Code 辨識；
// 有接 AI 就交給 AI 判斷要記什麼，沒有就簡單判斷分類、金額，付款沿用上一筆（上一筆用 A 卡，這一筆就預設 A 卡）。
//
// 流程（全部在這支手機上做；不會自己存檔，使用者按「新增」才算）：
//   ① 金額旁邊〔掃描電子發票〕→ 即時掃描（VisionKit DataScannerViewController，只認 QR Code）；
//      不支援即時掃描的裝置（例：較舊的 iPad、Mac）直接選照片，用 Vision 找照片裡的 QR Code。
//   ② EInvoiceQR.parse 讀出發票號碼、日期、含稅總計、賣方統編、品項（隨機碼、買方統編讀完就丟）。
//   ③ 記過的發票（備註裡有「電子發票 AB12345678」、或載具匯入過）先提醒，按〔照樣帶入〕才填；
//      已經帶入一張、又掃到記過的：表單先不動（存檔還是算前一張），按〔照樣帶入〕才換。
//   ④ 只填空的欄位：金額、日期（沒動過才改）、分類（沒動過才改：這家店上次記的 → 品名對自動分類規則）、
//      名稱（這家店上次記的名字）、備註（品項摘要）。付款不碰：打開表單時已經帶好上一筆的付款方式。
//   ⑤ 有接 AI（跟「說一句」同一個條件：選好服務、填好金鑰、訂閱）：只送品名、數量、單價、總金額，
//      請 AI 判斷分類和簡短名稱；回來時只改「還是剛才掃描填的」欄位，使用者改過的不動。
//   ⑥ 按「新增」存檔時，備註補一行「電子發票 AB12345678」（再掃同一張時認得出來），
//      並記住「這家店（賣方統編）→ 名稱、分類」（只存這支手機，不上 iCloud；AI 給的名稱不當成店名記）。
//   ✕：不要這張發票——它帶進來、還沒被改過的欄位清回去。
//
// 隱私：QR Code 內容只在記憶體裡，不 print、不寫 log、不存檔；不拍照存檔；
//      送 AI 的內容不含發票號碼、隨機碼、統編、日期、位置、人名、卡片。

// MARK: 金額旁邊的按鈕

struct InvoiceScanFieldButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "qrcode.viewfinder")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.orange)
                .padding(6)
                .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("掃描電子發票")
    }
}

// MARK: 開掃描器（掛在表單最外層：掛在列上的話，表單重畫時會被收掉）

enum InvoiceScanAlert: Identifiable {
    /// 沒有相機權限
    case noCamera
    /// 相機現在不能用（被別的 App 佔用、限制）
    case unavailable
    /// 照片裡找不到電子發票的 QR Code
    case notFound

    var id: Int {
        switch self {
        case .noCamera: return 0
        case .unavailable: return 1
        case .notFound: return 2
        }
    }
    var title: String {
        switch self {
        case .noCamera: return "沒有相機權限"
        case .unavailable: return "現在不能用相機掃描"
        case .notFound: return "找不到電子發票的 QR Code"
        }
    }
    var message: String {
        switch self {
        case .noCamera: return "可以到「設定 → LifeGood」打開相機，或改從相簿選一張拍好的發票照片。"
        case .unavailable: return "可以改從相簿選一張拍好的發票照片。"
        case .notFound: return "照片要拍到發票下方左右兩個 QR Code（至少左邊那個），拍清楚一點再試一次。"
        }
    }
}

struct InvoiceScanSheets: ViewModifier {
    @Binding var request: Bool
    let onResult: (EInvoiceQRData) -> Void

    @State private var showLive = false
    @State private var showPicker = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var alert: InvoiceScanAlert?

    init(request: Binding<Bool>, onResult: @escaping (EInvoiceQRData) -> Void) {
        _request = request
        self.onResult = onResult
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: request) { _, wanted in
                guard wanted else { return }
                request = false
                Task { @MainActor in await start() }
            }
            .fullScreenCover(isPresented: $showLive) {
                InvoiceScannerScreen(
                    onResult: { data in
                        showLive = false
                        onResult(data)
                    },
                    onPickPhoto: {
                        showLive = false
                        later { showPicker = true }
                    },
                    onUnavailable: {
                        showLive = false
                        later { alert = .unavailable }
                    })
                .appStores()
            }
            .photosPicker(isPresented: $showPicker, selection: $pickedItem, matching: .images)
            .onChange(of: pickedItem) { _, item in
                guard let item else { return }
                pickedItem = nil
                Task { @MainActor in await readPhoto(item) }
            }
            .alert(alert?.title ?? "",
                   isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } }),
                   presenting: alert) { a in
                Button("從相簿選照片") { later { showPicker = true } }
                if a == .noCamera {
                    Button("去設定") { openAppSettings() }
                }
                Button("取消", role: .cancel) {}
            } message: { a in
                Text(a.message)
            }
    }

    /// 相機：裝置支援即時掃描 → 問權限 → 開；不支援 → 直接選照片
    @MainActor
    private func start() async {
        guard DataScannerViewController.isSupported else {
            showPicker = true
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .notDetermined:
            if await AVCaptureDevice.requestAccess(for: .video) {
                openLive()
            } else {
                alert = .noCamera
            }
        case .authorized:
            openLive()
        default:
            alert = .noCamera
        }
    }

    @MainActor
    private func openLive() {
        if DataScannerViewController.isAvailable {
            showLive = true
        } else {
            alert = .unavailable
        }
    }

    /// 照片：找照片裡的 QR Code（照片只在記憶體裡，讀完就丟）
    @MainActor
    private func readPhoto(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            alert = .notFound
            return
        }
        let payloads = await InvoiceQRPhotoReader.payloads(from: data)
        if let result = EInvoiceQR.parse(payloads: payloads) {
            onResult(result)
        } else {
            alert = .notFound
        }
    }

    /// 上一個畫面收起來的動畫先過（約 0.35 秒），再開下一個，不然會被吃掉
    private func later(_ work: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            work()
        }
    }

    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

// MARK: 即時掃描畫面

struct InvoiceScannerScreen: View {
    let onResult: (EInvoiceQRData) -> Void
    let onPickPhoto: () -> Void
    let onUnavailable: () -> Void

    @State private var left: String?
    @State private var right: String?
    /// 讀到左邊的那一刻：再等右邊 2 秒，等不到就只用左邊（金額、日期都在左邊）
    @State private var leftSeenAt: Date?
    @State private var finished = false
    @State private var unreadable = false

    init(onResult: @escaping (EInvoiceQRData) -> Void,
         onPickPhoto: @escaping () -> Void,
         onUnavailable: @escaping () -> Void) {
        self.onResult = onResult
        self.onPickPhoto = onPickPhoto
        self.onUnavailable = onUnavailable
    }

    var body: some View {
        ZStack {
            InvoiceQRScannerView(onPayloads: { take($0) }, onUnavailable: onUnavailable)
                .ignoresSafeArea()
            VStack(spacing: 12) {
                Text(statusText)
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(.top, 12)
                Spacer()
                HStack(spacing: 12) {
                    scannerButton("取消", icon: "xmark") { onCancel() }
                    scannerButton("從相簿選照片", icon: "photo.on.rectangle") {
                        // 關畫面的動畫期間「只用左邊」的 2 秒剛好到，也不要再帶進表單
                        finished = true
                        onPickPhoto()
                    }
                    if left != nil && !finished {
                        scannerButton("只用左邊這個", icon: "checkmark") { finish() }
                    }
                }
                .padding(.bottom, 24)
            }
            .padding(.horizontal, 16)
        }
        .background(Color.black)
        .task(id: leftSeenAt) {
            guard leftSeenAt != nil else { return }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            finish()
        }
    }

    @Environment(\.dismiss) private var dismiss

    private func onCancel() {
        finished = true
        dismiss()
    }

    private var statusText: String {
        if unreadable { return "這個 QR Code 讀不出金額，換一張發票試試" }
        if left != nil && right == nil { return "讀到左邊了，右邊那個也放進畫面（品名比較完整）" }
        return "把發票下方左右兩個 QR Code 一起放進畫面"
    }

    private func scannerButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .foregroundStyle(.white)
                .background(.black.opacity(0.55), in: Capsule())
        }
    }

    /// 掃描器每次回報畫面上所有的 QR Code：分出左邊、右邊；兩個都到、或左邊已經寫了全部品項就結束
    private func take(_ payloads: [String]) {
        guard !finished else { return }
        for p in payloads {
            if EInvoiceQR.isLeft(p) {
                if left != p {
                    left = p
                    leftSeenAt = Date()
                    unreadable = false
                }
            } else if EInvoiceQR.isRight(p) {
                right = p
            }
        }
        guard let l = left else { return }
        if right != nil || EInvoiceQR.leftHasAllItems(l) { finish() }
    }

    private func finish() {
        guard !finished, let l = left else { return }
        guard let data = EInvoiceQR.parse(left: l, right: right) else {
            unreadable = true
            return
        }
        finished = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        onResult(data)
    }
}

/// VisionKit 的即時掃描器，包一層 UIViewController：出現後才開始掃（startScanning 要在畫面上了才有效）、離開就停
struct InvoiceQRScannerView: UIViewControllerRepresentable {
    let onPayloads: ([String]) -> Void
    let onUnavailable: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPayloads: onPayloads, onUnavailable: onUnavailable) }

    func makeUIViewController(context: Context) -> InvoiceScannerHost {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .accurate,
            recognizesMultipleItems: true,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: true,
            isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        let coordinator = context.coordinator
        // 開不了相機（startScanning 丟錯）：不要留一片黑畫面，收起來說明
        return InvoiceScannerHost(scanner: scanner, onStartFailed: { coordinator.onUnavailable() })
    }

    func updateUIViewController(_ host: InvoiceScannerHost, context: Context) {
        context.coordinator.onPayloads = onPayloads
        context.coordinator.onUnavailable = onUnavailable
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onPayloads: ([String]) -> Void
        var onUnavailable: () -> Void

        init(onPayloads: @escaping ([String]) -> Void, onUnavailable: @escaping () -> Void) {
            self.onPayloads = onPayloads
            self.onUnavailable = onUnavailable
        }

        func dataScanner(_ dataScanner: DataScannerViewController,
                         didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            report(allItems)
        }

        func dataScanner(_ dataScanner: DataScannerViewController,
                         didUpdate updatedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            report(allItems)
        }

        func dataScanner(_ dataScanner: DataScannerViewController,
                         becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            onUnavailable()
        }

        private func report(_ items: [RecognizedItem]) {
            var out: [String] = []
            for item in items {
                if case .barcode(let code) = item, let s = code.payloadStringValue, !s.isEmpty {
                    out.append(s)
                }
            }
            if !out.isEmpty { onPayloads(out) }
        }
    }
}

final class InvoiceScannerHost: UIViewController {
    let scanner: DataScannerViewController
    private let onStartFailed: () -> Void

    init(scanner: DataScannerViewController, onStartFailed: @escaping () -> Void) {
        self.scanner = scanner
        self.onStartFailed = onStartFailed
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { return nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        addChild(scanner)
        scanner.view.frame = view.bounds
        scanner.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(scanner.view)
        scanner.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !scanner.isScanning else { return }
        do {
            try scanner.startScanning()
        } catch {
            onStartFailed()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        scanner.stopScanning()
    }
}

// MARK: 從照片找 QR Code（Vision，在背景執行緒，只在記憶體裡）

enum InvoiceQRPhotoReader {
    static func payloads(from data: Data) async -> [String] {
        await withCheckedContinuation { (cont: CheckedContinuation<[String], Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                cont.resume(returning: InvoiceQRPhotoReader.detect(data))
            }
        }
    }

    private static func detect(_ data: Data) -> [String] {
        guard let image = downsample(data, maxPixel: 3000) else { return [] }
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        return (request.results ?? []).compactMap { $0.payloadStringValue }
    }

    /// 縮到長邊 3000 像素以內（太大的照片很吃記憶體），方向照 EXIF 轉正
    private static func downsample(_ data: Data, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

// MARK: 這家店上次記成什麼（只存這支手機，不上 iCloud）

enum InvoiceSellerMemory {
    static let key = "einvoice_scan_sellers"
    private static let limit = 200

    struct Entry: Codable {
        var title: String
        var category: String
        var at: Date
    }

    static func lookup(_ sellerId: String) -> Entry? {
        load()[sellerId]
    }

    /// 存檔時叫：名稱是分類名（名稱空白時的預設）就不記名稱
    static func remember(sellerId: String, title: String, category: VariableCategory) {
        guard sellerId.count == 8, sellerId != "00000000" else { return }
        var all = load()
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        // 這次沒有店名（空白、只是分類名、或 AI 給的）：留著之前記的店名
        let name = (t.isEmpty || t == category.rawValue) ? (all[sellerId]?.title ?? "") : String(t.prefix(40))
        all[sellerId] = Entry(title: name, category: category.rawValue, at: Date())
        if all.count > limit {
            let keep = all.sorted { $0.value.at > $1.value.at }.prefix(limit)
            all = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
        if let data = try? JSONEncoder().encode(all) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static func load() -> [String: Entry] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let all = try? JSONDecoder().decode([String: Entry].self, from: data) else { return [:] }
        return all
    }
}

// MARK: AI 判斷（只送品名、數量、單價、總金額）

struct InvoiceAISuggestion: Equatable {
    var category: VariableCategory?
    var title: String?
}

enum InvoiceAIRefiner {
    /// 跟「說一句」同一個條件：選好 AI 服務、填好金鑰，而且是訂閱
    @MainActor
    static var isAvailable: Bool {
        AISettingsStore.shared.isReady && SubscriptionManager.shared.isPremium
    }

    static func suggest(items: [EInvoiceQRItem], total: Int) async throws -> InvoiceAISuggestion {
        let text = try await AIExpenseParserService.shared.completeText(
            system: systemPrompt, prompt: prompt(items: items, total: total), maxTokens: 300)
        return parse(text)
    }

    static let systemPrompt = """
    你是記帳助手。使用者掃了一張台灣的電子發票，下面是發票上的品項和總金額（沒有店名）。
    請判斷這筆支出最適合的分類，並給一個簡短的名稱。
    只回一行 JSON，不要其他文字：{"category":"…","title":"…"}
    category 只能是這幾個其中之一：飲食、交通、娛樂、購物、日用品、醫療、教育、社交。
    title 最多 10 個字，寫買了什麼（例：早餐、咖啡、文具、加油），不要寫店名、不要寫金額。
    """

    /// 送出去的就只有這些：總金額＋最多 20 個品項（品名最多 30 字）
    static func prompt(items: [EInvoiceQRItem], total: Int) -> String {
        let lines = items.prefix(20).map { item -> String in
            let q = item.quantity == item.quantity.rounded()
                ? String(Int(item.quantity)) : String(format: "%.2f", item.quantity)
            let p = item.unitPrice == item.unitPrice.rounded()
                ? String(Int(item.unitPrice)) : String(format: "%.2f", item.unitPrice)
            return "- " + String(item.name.prefix(30)) + " ×" + q + "（單價 " + p + " 元）"
        }
        return "總金額：NT$" + String(total) + "\n品項：\n" + lines.joined(separator: "\n")
    }

    /// 回來的字裡找第一個 { 到最後一個 }；分類只收上面那 8 個
    static func parse(_ text: String) -> InvoiceAISuggestion {
        guard let open = text.firstIndex(of: "{"), let close = text.lastIndex(of: "}"), open < close,
              let data = String(text[open...close]).data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return InvoiceAISuggestion()
        }
        var out = InvoiceAISuggestion()
        if let raw = obj["category"] as? String,
           let cat = AIVariableCategoryMapper.map(raw), EInvoiceQR.scanCategories.contains(cat) {
            out.category = cat
        }
        if let raw = obj["title"] as? String {
            let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { out.title = String(t.prefix(10)) }
        }
        return out
    }
}

// MARK: 這一張掃了什麼（給表單、結果列看）

/// 一張發票帶進表單的值（欄位還是這個值＝使用者沒改過：AI、再掃一張可以換掉，✕ 會清回去）
struct InvoiceFilledValues {
    var amount: String?
    /// 填金額時把幣別改成台幣，改之前選的是哪一個（✕ 清掉金額時放回去）
    var currencyBefore: String?
    var date: Date?
    var category: VariableCategory?
    var title: String?
    var note: String?
}

struct InvoiceScanState {
    let data: EInvoiceQRData
    /// 這一次掃描的代號：AI 回來時對不上（又掃了一張、按了 ✕）就不套
    let run: UUID
    /// 這一張記過了：沒有帶入，等使用者按〔照樣帶入〕
    var isDuplicate = false
    /// 已經帶入一張之後又掃到記過的：表單先不動（存檔還是算前一張），按〔照樣帶入〕才換成這一張
    var pendingDuplicate: EInvoiceQRData?
    var filled = InvoiceFilledValues()
    /// AI 給的名稱：存檔時不把它當成這家店的店名記住
    var aiTitle: String?
    /// 表單已經有不一樣的金額：發票上的金額（沒有改，請核對）
    var amountConflict: Int?
    var ai: AIState = .off

    enum AIState: Equatable {
        case off
        case working
        case done(String)
        case failed
    }

    init(data: EInvoiceQRData, run: UUID) {
        self.data = data
        self.run = run
    }

    /// 要提醒「記過了」的發票號碼
    var duplicateInvNum: String? {
        isDuplicate ? data.invNum : pendingDuplicate?.invNum
    }

    /// 「電子發票 AB-12345678・12/8・3 項」
    var headline: String {
        let num = data.invNum.count == 10
            ? String(data.invNum.prefix(2)) + "-" + String(data.invNum.suffix(8)) : data.invNum
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let c = cal.dateComponents([.month, .day], from: data.invDate)
        var s = "電子發票 " + num + "・" + String(c.month ?? 0) + "/" + String(c.day ?? 0)
        let count = max(data.items.count, data.itemsTotal ?? 0)
        if count > 0 { s += "・" + String(count) + " 項" }
        return s
    }
}

// MARK: 金額下面那一列：讀到什麼、哪些是發票帶進來的、AI 判斷到哪

struct InvoiceScanResultRow: View {
    let scan: InvoiceScanState
    /// 「付款沿用上一筆：○○」（沒有選付款方式＝nil）
    let paymentText: String?
    /// 現在還是發票帶進來的欄位（「金額、分類、備註」）
    let filledFields: [String]
    let onApplyAnyway: () -> Void
    let onDetach: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "qrcode")
                    .foregroundStyle(.orange)
                Text(scan.headline)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Button(action: onDetach) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("不要這張發票")
            }
            if let dup = scan.duplicateInvNum {
                Text(scan.isDuplicate
                     ? "這張發票（" + dup + "）已經記過了，沒有帶入。"
                     : "剛剛掃的發票（" + dup + "）已經記過了，沒有帶入；下面還是前一張。")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                Button("照樣帶入", action: onApplyAnyway)
                    .font(.footnote.weight(.semibold))
                    .buttonStyle(.borderless)
            }
            if !scan.isDuplicate {
                if !filledFields.isEmpty {
                    Text("從發票帶入：" + filledFields.joined(separator: "、") + "，請核對")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let conflict = scan.amountConflict {
                    Text("發票上是 NT$" + String(conflict) + "，跟已經填的金額不一樣，沒有改，請核對")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let paymentText {
                    Text(paymentText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                aiLine
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var aiLine: some View {
        switch scan.ai {
        case .off:
            EmptyView()
        case .working:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("AI 判斷中…（只送品名、數量、單價和總金額）")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        case .done(let text):
            Text("AI 判斷：" + text)
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .failed:
            Text("AI 沒有判斷出來，先用手機上的規則判斷")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}
