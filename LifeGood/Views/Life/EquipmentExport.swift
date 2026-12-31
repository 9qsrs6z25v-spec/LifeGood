import SwiftUI
import Combine

// MARK: - [v25.656] 機台詳情匯出（圖片＋文字）
//
// 使用者 12/7：機台詳情頁沒有匯出，要圖片和文字匯出。規格：tools/plans/equipment_export.md（v2，以那份為準）。
// 入口：SubordinateEquipmentView.swift 的 EquipmentDetailCard 右上「…」▸〔匯出圖片…〕〔匯出文字…〕→ 這支的 EquipmentExportSheet。
// 時間軸跟畫面同一份：EquipmentDetailCard.exportLines（那個檔案最後面，只交原始值 EqXLine）；
// 明細（內容、處理措施、完成時間、議程…）在這裡用 id 回查原始資料自己組。
//
// 這支只用 internal 的東西。別的檔案 private 的小零件（XSheet*、SubExportImage.clip、畫面上的小函式）都複製一份、
// 換 EqX 前綴，不跟原本的同名；複製畫面邏輯的地方都註明「畫面在 SubordinateEquipmentView.swift:行號，改一邊要改另一邊」。
//
// 寫法守則（沒有編譯環境；照 SubordinateExportSheet.swift:13-16）：
// • 每個 body 拆成小 View／computed var，字串在 ViewBuilder 外面組好；修飾器分層寫。
// • 選項頁上的每個數字、圖、文字、提醒都吃同一份 EquipmentExportSnapshot：打開時、選項改了、資料變了、按〔匯出〕時
//   在主執行緒重抽一次，body 只讀、不自己篩。
// • 日期一律 SubExportComposer.md／ymd／hm＋西曆（手機設民國曆也寫 2026），不用 DateFormatter。
// • 記住上次只寫 @AppStorage("equipment.exportOptions")（JSON 字串：勾選、期間、名字）；範圍、格式不記。
//   畫面的 equipment.timelineOnlyThis 只當初值（呼叫端傳進來），這裡不寫回去；每頁幾項讀共用的 export_items_per_page、不寫。
// • 出圖不拍畫面上的 View，另外寫靜態的列：沒有 Button、@State、跑馬燈字、maxHeight .infinity、無限 Spacer。
// • 寫給使用者的字不用人稱代名詞，用名字或「這位同仁」。

// MARK: - 選項頁

/// 機台詳情的匯出選項頁（spec §2）。EquipmentDetailCard：
///     .sheet(item: $exportRequest) { req in
///         EquipmentExportSheet(equipmentId: equipmentId, initialFormat: req.format,
///                              startOnlyThis: timelineOnlyThis,
///                              makeLines: { eq in exportLines(eq) }).appStores()
///     }
struct EquipmentExportSheet: View {
    let equipmentId: UUID
    /// 從哪個選單項目進來就先選哪一種（不記）
    let initialFormat: SubExportFormat
    /// 畫面上時間軸〔全部｜只看這台〕打開這頁那一刻選的（只當初值，不寫回去）
    let startOnlyThis: Bool
    /// 畫面那一份時間軸（EquipmentDetailCard.exportLines：這台＋直接上下游、新到舊、同一筆只列一次）
    let makeLines: @MainActor (ManagedEquipment) -> [EqXLine]

    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss
    /// 記住上次：勾選、期間、名字（JSON 字串；本機、不上 iCloud、不進 App Group）
    @AppStorage("equipment.exportOptions") private var optionsJSON: String = ""
    /// 每頁幾項：跟部屬匯出、別的分頁匯出共用同一個數字（這頁只讀、不改）
    @AppStorage("export_items_per_page") private var perPage: Int = 15
    @State private var options = EqXOptions()
    /// 〔圖片｜文字〕不記（選單決定）
    @State private var format: SubExportFormat
    /// 時間軸〔全部｜只看這台〕：這頁自己的，不記、不寫回畫面
    @State private var onlyThis: Bool
    /// 套好期間、範圍、名字、§3 規則、去重的一份（body 只讀這份）
    @State private var snapshot: EquipmentExportSnapshot? = nil
    /// 同一份組好的文字（底下那條「約 N 行・N 字」、很長的提醒）
    @State private var snapshotText: String = ""
    @State private var loaded = false
    /// 分享前提醒（含按下去那一刻抓的那一份、文字）
    @State private var ask: Pending? = nil
    /// 「正在產生圖片…（約 2 張）」
    @State private var busy: String? = nil
    @State private var share: SubExportSharePayload? = nil
    @State private var failure: EqXNote? = nil
    /// 部分張數出不來：分享面板關掉之後再說
    @State private var noteAfterShare: EqXNote? = nil
    /// 分享過一次 → 左上〔取消〕變〔完成〕
    @State private var sharedOnce = false
    /// 這台機台不在了（別台裝置同步過來刪掉、或在別的畫面刪掉）
    @State private var gone = false
    /// 按了〔好〕、正在關頁：不再重抽、不再跳一次「不在了」
    @State private var closing = false
    /// 資料變了 0.3 秒後重抽：Task 放在 class 裡，排程本身不觸發重畫（照 SubordinateExportSheet）
    @State private var debouncer = EqXDebouncer()

    private struct Pending: Identifiable {
        let id = UUID()
        let snapshot: EquipmentExportSnapshot
        let text: String
        let title: String
        let message: String
        let format: SubExportFormat
    }

    /// 明確寫出 init：有 private @State 時，合成的 memberwise init 是 private，EquipmentDetailCard 就叫不到
    init(equipmentId: UUID, initialFormat: SubExportFormat, startOnlyThis: Bool,
         makeLines: @escaping @MainActor (ManagedEquipment) -> [EqXLine]) {
        self.equipmentId = equipmentId
        self.initialFormat = initialFormat
        self.startOnlyThis = startOnlyThis
        self.makeLines = makeLines
        _format = State(initialValue: initialFormat)
        _onlyThis = State(initialValue: startOnlyThis)
    }

    // MARK: 外層（修飾器分層，每層各自型別檢查；分享前提醒和「圖片出不來」的 alert 掛在不同層）

    var body: some View {
        shareLayer
    }

    private var shareLayer: some View {
        askLayer
            .sheet(item: $share, onDismiss: { shareDismissed() }) { p in
                ShareSheet(items: p.items).appStores()
            }
    }

    private var askLayer: some View {
        lifecycleLayer
            .alert(ask?.title ?? "", isPresented: askShown, presenting: ask) { p in
                Button("取消", role: .cancel) { }
                Button("分享") { DispatchQueue.main.async { run(p) } }
            } message: { p in
                Text(p.message)
            }
    }

    private var lifecycleLayer: some View {
        stack
            .presentationDetents([.fraction(0.7), .large])
            .presentationDragIndicator(.visible)
            .presentationSizing(.form)
            .interactiveDismissDisabled(busy != nil)
            .onAppear { firstLoad() }
            .onDisappear { debouncer.cancel() }
            .onChange(of: options) { _, new in optionsChanged(new) }
            .onChange(of: onlyThis) { _, new in scopeChanged(new) }
            .onReceive(lifeStore.objectWillChange) { _ in scheduleRefresh() }
    }

    private var stack: some View {
        NavigationStack {
            pageBody
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbarItems }
                .alert(failure?.title ?? "", isPresented: failureShown, presenting: failure) { _ in
                    Button("好", role: .cancel) { }
                } message: { note in
                    Text(note.message)
                }
        }
        .alert("這台機台已經不在了", isPresented: $gone) {
            Button("好") { closeLater() }
        } message: {
            Text("可能是從別台裝置或別的畫面刪掉了；這份不會匯出。")
        }
    }

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(cancelTitle) { dismiss() }
                .keyboardShortcut(.cancelAction)
                .disabled(busy != nil)
        }
        ToolbarItem(placement: .principal) {
            EqXTitle(title: "匯出機台詳情", subtitle: subtitle)
        }
    }

    @ViewBuilder
    private var pageBody: some View {
        if let m = snapshot {
            page(m)
        } else {
            EqXLoading()
        }
    }

    // MARK: 頁面

    private func page(_ m: EquipmentExportSnapshot) -> some View {
        ScrollView {
            content(m)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 20)
        }
        .background(Color(.systemGroupedBackground))
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar(m) }
        .disabled(busy != nil)
        .overlay { busyLayer }
    }

    /// 〔圖片｜文字〕、時間軸範圍（有上下游的列才有）、期間、要放哪些（含敏感）、名字、不會匯出
    private func content(_ m: EquipmentExportSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            EqXFormatPicker(format: $format)
            scopeSection(m)
            EqXPeriodChips(period: $options.period, rangeText: EquipmentExportComposer.periodCore(m))
            EqXPickList(main: EquipmentExportComposer.pickRows(m),
                        sensitive: EquipmentExportComposer.sensitiveRows(m),
                        onToggle: { s in toggle(s) })
            EqXNameModeCard(masks: $options.masksNames)
            EqXNeverCard()
        }
    }

    /// 時間軸〔全部 N｜只看這台 M〕：這段期間有上下游機台帶過來的列才出現（spec §2）
    @ViewBuilder
    private func scopeSection(_ m: EquipmentExportSnapshot) -> some View {
        if m.hasNeighbourRows {
            EqXScopeCard(onlyThis: $onlyThis, allCount: m.allCount, mineCount: m.mineCount,
                         enabled: m.has(.timeline))
        }
    }

    /// 勾／取消一列（掛在時間軸底下的那幾列沒勾時間軸照樣可以勾，不自動幫忙勾別的）
    private func toggle(_ s: EqXSection) {
        var o: EqXOptions = options
        if o.sections.contains(s) {
            o.sections.remove(s)
        } else {
            o.sections.insert(s)
        }
        options = o
    }

    @ViewBuilder
    private var busyLayer: some View {
        if let b = busy {
            EqXBusyOverlay(text: b)
        }
    }

    // MARK: 底下那條

    private func bottomBar(_ m: EquipmentExportSnapshot) -> EqXBottomBar {
        let can = EquipmentExportComposer.canExport(m)
        let foot = footLines(m)
        let first: String = can.ok ? EquipmentExportComposer.countLine(m) : can.reason
        return EqXBottomBar(line1: first,
                            line1Muted: !can.ok,
                            line2: can.ok ? foot.text : "",
                            line2Warn: foot.warn,
                            line3: can.ok ? foot.extra : "",
                            buttonTitle: format == .image ? "匯出圖片" : "匯出文字",
                            enabled: can.ok && busy == nil,
                            action: { startExport() })
    }

    /// 底下那條第二行（藍字或橘字）與第三行（橘字）：圖片「約 N 張（每頁 P 項）」、文字「約 N 行・N 字」＋很長的提醒
    private func footLines(_ m: EquipmentExportSnapshot) -> (text: String, warn: Bool, extra: String) {
        switch format {
        case .image:
            let p = EqXFoot.pages(rows: m.pageRowCount, perPage: perPageValue, hint: "縮短期間")
            return (p.text, p.warn, "")
        case .text:
            let t = EqXFoot.text(snapshotText, hint: "縮短期間")
            return (t.text, false, t.extra)
        }
    }

    // MARK: 小工具

    private var perPageValue: Int { min(200, max(1, perPage)) }

    private var cancelTitle: String { sharedOnce ? "完成" : "取消" }

    /// 導覽列小字：機台名
    private var subtitle: String { snapshot?.board.name ?? "" }

    private var askShown: Binding<Bool> {
        Binding(get: { ask != nil }, set: { if !$0 { ask = nil } })
    }

    private var failureShown: Binding<Bool> {
        Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
    }

    // MARK: 載入、重抽

    private func firstLoad() {
        guard !loaded else { return }
        loaded = true
        let o: EqXOptions = EqXOptions.load(optionsJSON)
        options = o
        _ = rebuild(options: o)
    }

    /// 記住上次（只存勾選、期間、名字）＋重抽
    private func optionsChanged(_ new: EqXOptions) {
        optionsJSON = new.json()
        _ = rebuild(options: new)
    }

    /// 〔全部｜只看這台〕只改這份匯出（不寫 equipment.timelineOnlyThis，畫面不會跟著變）
    private func scopeChanged(_ new: Bool) {
        _ = rebuild(onlyThis: new)
    }

    /// 抽一次（主執行緒）：機台、畫面那一份時間軸、要回查的任務／報告／會議 → 套選項。
    /// 回傳這一次的，按〔匯出〕時直接用（不等 @State 下一拍）。機台不在了回 nil（跳提示、關頁）
    @discardableResult
    private func rebuild(options o: EqXOptions? = nil, onlyThis only: Bool? = nil) -> EquipmentExportSnapshot? {
        guard let eq = lifeStore.equipment(id: equipmentId) else {
            if !closing { gone = true }
            return nil
        }
        let lines: [EqXLine] = makeLines(eq)
        let source: EqXSource = EqXSource.make(store: lifeStore, equipment: eq, lines: lines)
        let useOptions: EqXOptions = o ?? options
        let useOnlyThis: Bool = only ?? onlyThis
        let snap: EquipmentExportSnapshot = EquipmentExportComposer.resolve(source, useOptions,
                                                                            onlyThis: useOnlyThis, now: Date())
        snapshot = snap
        snapshotText = EquipmentExportComposer.text(snap)
        return snap
    }

    /// 選項頁開著時資料變了（同步、別的畫面改了）：0.3 秒內沒有再變才重抽
    private func scheduleRefresh() {
        guard loaded, !closing else { return }
        debouncer.schedule { _ = rebuild() }
    }

    // MARK: 匯出

    /// 按〔匯出…〕：再抽一次 → 組文字（圖片也組，提醒拿這份掃名字）→ 提醒（提醒和內容同一份）
    private func startExport() {
        guard busy == nil, !gone, !closing else { return }
        guard let m = rebuild() else { return }
        guard EquipmentExportComposer.canExport(m).ok else { return }
        let text: String = EquipmentExportComposer.text(m)
        let pages: Int = SubExportComposer.pageEstimate(rows: m.pageRowCount, perPage: perPageValue)
        let w = EquipmentExportComposer.warning(m, text: text, format: format, pages: pages)
        ask = Pending(snapshot: m, text: text, title: w.title, message: w.message, format: format)
    }

    private func run(_ p: Pending) {
        guard p.format == .image else {
            presentShare([p.text])
            return
        }
        let n: Int = SubExportComposer.pageEstimate(rows: p.snapshot.pageRowCount, perPage: perPageValue)
        Task { @MainActor in
            busy = "正在產生圖片…（約 \(n) 張）"
            // 讓「正在產生」那一層先畫出來（出圖一次同步出完所有頁，中間插不進去）
            await Task.yield()
            try? await Task.sleep(nanoseconds: 50_000_000)
            let r: SubExportRenderResult = EquipmentExportImage.render(p.snapshot, perPage: perPageValue)
            busy = nil
            finish(r)
        }
    }

    private func finish(_ r: SubExportRenderResult) {
        let out = EqXFoot.outcome(r, hint: "縮短期間")
        if let f = out.failure {
            failure = f
            return
        }
        noteAfterShare = out.later
        presentShare(out.items)
    }

    private func presentShare(_ items: [Any]) {
        sharedOnce = true
        share = SubExportSharePayload(items: items)
    }

    private func shareDismissed() {
        guard let n = noteAfterShare else { return }
        noteAfterShare = nil
        DispatchQueue.main.async { failure = n }
    }

    private func closeLater() {
        closing = true
        debouncer.cancel()
        DispatchQueue.main.async { dismiss() }
    }
}

// MARK: - 選項（記住上次：@AppStorage("equipment.exportOptions") 的 JSON 字串）

/// 要放哪些（spec §2）。存成字串陣列：以後多一種，舊版讀到不認得的字只略過那一個
private enum EqXSection: String, CaseIterable, Identifiable {
    case board, note, timeline, response, details, relations, tasks
    /// 敏感（出廠不勾）：任務、報告、會議的備註（可能 @ 到別的同仁）
    case itemNotes

    var id: String { rawValue }

    /// 出廠：全勾，敏感的不勾
    static let factory: Set<EqXSection> = [.board, .note, .timeline, .response, .details, .relations, .tasks]
    /// 自己寫得出東西的；警報處理回報、明細、備註是掛在時間軸底下的
    static let standalone: Set<EqXSection> = [.board, .note, .timeline, .relations, .tasks]
}

/// 這頁記住的（範圍、格式不記）。每個欄位 decodeIfPresent、讀不懂就用出廠值；
/// 不做 RawRepresentable（Codable＋RawRepresentable 塞 @AppStorage 會無限遞迴，照 SubExportOptions 的說明）
private struct EqXOptions: Equatable, Codable {
    var sections: Set<EqXSection> = EqXSection.factory
    var period: SubExportPeriod = .all
    /// 名字〔寫出名字｜改成「○○」〕：true＝改成○○（只換有欄位的名字）
    var masksNames = false

    /// 期間只有這四顆（v1 不做〔自訂…〕）
    static let periods: [SubExportPeriod] = [.all, .thisYear, .last3Months, .thisMonth]

    init() {}

    enum CodingKeys: String, CodingKey {
        case sections, period, masksNames
    }

    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let raw = try? c.decodeIfPresent([String].self, forKey: .sections) {
            sections = Set(raw.compactMap { EqXSection(rawValue: $0) })
        }
        if let raw = try? c.decodeIfPresent(String.self, forKey: .period),
           let p = SubExportPeriod(rawValue: raw), EqXOptions.periods.contains(p) {
            period = p
        }
        masksNames = (try? c.decodeIfPresent(Bool.self, forKey: .masksNames)) ?? masksNames
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(sections.map { $0.rawValue }.sorted(), forKey: .sections)
        try c.encode(period.rawValue, forKey: .period)
        try c.encode(masksNames, forKey: .masksNames)
    }

    /// 讀記住的那一包；空字串、讀不懂都回出廠，不會當掉
    static func load(_ json: String) -> EqXOptions {
        guard !json.isEmpty, let data = json.data(using: .utf8),
              let o = try? JSONDecoder().decode(EqXOptions.self, from: data) else { return EqXOptions() }
        return o
    }

    func json() -> String {
        guard let data = try? JSONEncoder().encode(self),
              let s = String(data: data, encoding: .utf8) else { return "" }
        return s
    }
}

// MARK: - 抽出來的原始資料（主執行緒抽一次；之後組字、出圖不碰 store）

/// 警報→處理任務（警報自動掛任務時寫進 equipmentLink.alarmId）
private struct EqXAlarmLinked {
    /// 處理人（部屬名字，空的寫「未命名」，照畫面）
    let ownerName: String
    let task: SubordinateTask
}

/// 一筆「掛在這台機台上的任務」＋持有人（關聯任務那一區）
private struct EqXRelatedSource {
    let task: SubordinateTask
    let ownerName: String
    /// 警報自動掛的（equipmentLink 指著這台）
    let isAlarm: Bool
}

/// 關聯機台的一台：名字＋「已停用・系統・部門・PM n・警報 n」（數字是全部紀錄）
private struct EqXRelation {
    let id: UUID
    let name: String
    let meta: String
    let direction: EquipmentLinkDirection
}

private struct EqXSource {
    let equipment: ManagedEquipment
    /// 畫面那一份時間軸（新到舊）
    let lines: [EqXLine]
    /// 時間軸上的任務／報告／會議用 id 回查原始資料
    let tasks: [UUID: SubordinateTask]
    let reports: [UUID: WeeklyReport]
    let meetings: [UUID: SubordinateMeeting]
    /// 這台的警報 id → 處理任務
    let alarmTasks: [UUID: EqXAlarmLinked]
    /// 關聯任務（未完成在前，同組依任務日期新到舊）
    let related: [EqXRelatedSource]
    /// 關聯機台（上游在前、下游在後）
    let relations: [EqXRelation]
    let isRetired: Bool
    let retiredAt: Date?
    let departmentName: String
    /// nil＝未指派負責人
    let ownerName: String?
    /// 提醒點名用：部屬＋組織人員＋名片
    let knownNames: [String]
    /// [v25.691] PM 停機、PM 完成復機、警報的圖案和顏色（照進階設定 → 機台時間軸項目，跟畫面同一套）
    let pmShutdownStyle: EquipmentLogStyle
    let pmRestoredStyle: EquipmentLogStyle
    let alarmStyle: EquipmentLogStyle

    @MainActor
    static func make(store: LifeStore, equipment eq: ManagedEquipment, lines: [EqXLine]) -> EqXSource {
        var wanted = Set<UUID>()
        for line in lines { wanted.insert(line.id) }
        var alarmIds = Set<UUID>()
        for a in eq.alarms { alarmIds.insert(a.id) }
        var tasks: [UUID: SubordinateTask] = [:]
        var reports: [UUID: WeeklyReport] = [:]
        var meetings: [UUID: SubordinateMeeting] = [:]
        var alarmTasks: [UUID: EqXAlarmLinked] = [:]
        var related: [EqXRelatedSource] = []
        for sub in store.subordinates {
            // 處理人的名字照 AlarmResponseDisclosure.linked（畫面在 SubordinateEquipmentView.swift:2244，改一邊要改另一邊）
            let handler: String = sub.name.isEmpty ? "未命名" : sub.name
            for t in sub.tasks {
                if wanted.contains(t.id) && tasks[t.id] == nil {
                    tasks[t.id] = t
                }
                // 警報→處理任務：照部屬順序、任務順序取第一筆（同畫面）
                if let link = t.equipmentLink, alarmIds.contains(link.alarmId), alarmTasks[link.alarmId] == nil {
                    alarmTasks[link.alarmId] = EqXAlarmLinked(ownerName: handler, task: t)
                }
                // 關聯任務：警報自動掛的＋手動關聯的（畫面在 SubordinateEquipmentView.swift:2661，改一邊要改另一邊）
                let isAlarm: Bool = t.equipmentLink?.equipmentId == eq.id
                let isManual: Bool = t.linkedEquipmentIds.contains(eq.id)
                if isAlarm || isManual {
                    related.append(EqXRelatedSource(task: t, ownerName: sub.name, isAlarm: isAlarm))
                }
            }
            for r in sub.weeklyReports where wanted.contains(r.id) && reports[r.id] == nil {
                reports[r.id] = r
            }
            for m in sub.meetings where wanted.contains(m.id) && meetings[m.id] == nil {
                meetings[m.id] = m
            }
        }
        // 未完成在前，同組再依任務日期新到舊（同畫面）
        let sortedRelated: [EqXRelatedSource] = related.sorted { (a: EqXRelatedSource, b: EqXRelatedSource) -> Bool in
            if a.task.isCompleted != b.task.isCompleted { return !a.task.isCompleted }
            return a.task.date > b.task.date
        }

        var relations: [EqXRelation] = []
        for n in store.relatedEquipment(of: eq.id, downstream: false) {
            relations.append(EqXRelation(id: n.id, name: n.name.isEmpty ? "未命名設備" : n.name,
                                         meta: eqxRelationMeta(n, store: store), direction: .upstream))
        }
        for n in store.relatedEquipment(of: eq.id, downstream: true) {
            relations.append(EqXRelation(id: n.id, name: n.name.isEmpty ? "未命名設備" : n.name,
                                         meta: eqxRelationMeta(n, store: store), direction: .downstream))
        }

        // 部門名、負責人名照 heroCard（畫面在 SubordinateEquipmentView.swift:1626，改一邊要改另一邊）
        let deptName: String = store.departments.first(where: { $0.id == eq.departmentId })?.name ?? ""
        var ownerName: String? = nil
        if let oid = eq.ownerId {
            let n: String = store.subordinates.first(where: { $0.id == oid })?.name ?? ""
            ownerName = n.isEmpty ? "未命名" : n
        }

        // 提醒點名用：部屬＋組織人員＋名片的名字（trim、2 字以上、去重；照 SubordinateExport.swift:700-708）
        var allNames: [String] = []
        for s in store.subordinates { allNames.append(s.name) }
        for p in store.orgPeople { allNames.append(p.name) }
        for c in store.businessCards { allNames.append(c.name) }
        var known: [String] = []
        var seen = Set<String>()
        for raw in allNames {
            let n: String = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard n.count >= 2, !seen.contains(n) else { continue }
            seen.insert(n)
            known.append(n)
        }

        return EqXSource(equipment: eq, lines: lines, tasks: tasks, reports: reports, meetings: meetings,
                         alarmTasks: alarmTasks, related: sortedRelated, relations: relations,
                         isRetired: store.isEquipmentRetired(eq.id), retiredAt: store.equipmentRetiredAt(eq.id),
                         departmentName: deptName, ownerName: ownerName, knownNames: known,
                         pmShutdownStyle: store.equipmentBuiltinStyle(EquipmentLogDefaults.pmShutdown),
                         pmRestoredStyle: store.equipmentBuiltinStyle(EquipmentLogDefaults.pmRestored),
                         alarmStyle: store.equipmentBuiltinStyle(EquipmentLogDefaults.alarm))
    }

    /// 「已停用・系統・部門・PM n・警報 n」（數字是全部紀錄）。
    /// 畫面在 SubordinateEquipmentView.swift:2488（EquipmentRelationCard.metaLine），改一邊要改另一邊
    static func eqxRelationMeta(_ eq: ManagedEquipment, store: LifeStore) -> String {
        var parts: [String] = []
        if store.isEquipmentRetired(eq.id) { parts.append("已停用") }
        if !eq.system.isEmpty { parts.append(eq.system) }
        if let did = eq.departmentId,
           let d = store.departments.first(where: { $0.id == did }) {
            let n: String = d.name.isEmpty ? d.code : d.name
            if !n.isEmpty { parts.append(n) }
        }
        parts.append("PM \(eq.pmRecords.count)")
        parts.append("警報 \(eq.alarms.count)")
        return parts.joined(separator: "・")
    }
}

// MARK: - 套好選項的一份（選項頁的數字、圖、文字、提醒都吃這份）

/// 細節一行（「內容」「分類」「處理措施」「備註」…；內容已去頭尾空白，空的不會進來）
private struct EqXDetail {
    let label: String
    let text: String
}

/// 警報底下的處理回報（狀態、處理人、處理措施、回復結果、完成時間；空的不寫）
private struct EqXResponse {
    let done: Bool
    /// 處理人（名字改成○○時已換掉）
    let handler: String
    let action: String
    let result: String
    /// 做完才有（沒做完不寫任何日子）
    let doneAt: Date?
}

/// 會議的一條議程（縮排一列）
private struct EqXAgenda {
    let id: UUID
    let text: String
    let done: Bool
    /// 勾了敏感〔備註〕才有
    let note: String
}

/// 時間軸的一列（已套好期間、範圍、名字、§3 規則、去重）
private struct EqXRow {
    let id: UUID
    let kind: EqXLine.Kind
    /// 這一列寫的日子：做完的任務／報告＝完成時間（不寫截止日）；別的照畫面（EqXLine.date）
    let date: Date
    /// 有沒有寫時分（沒標階段的 PM 只寫日期，照畫面）
    let showsTime: Bool
    /// 圖片的標題（內容空的用種類當標題）
    let title: String
    /// 原本有沒有內容（PM、警報空的時候文字版不寫那一段）
    let hasText: Bool
    /// 畫面的順序（同一刻的照畫面排）
    let order: Int
    var phase: PMPhase? = nil
    var daysSincePM: Int? = nil
    /// 任務／報告／會議的負責人（名字改成○○時已換掉）
    var owner: String? = nil
    var isDone: Bool = false
    var sourceName: String? = nil
    var sourceDirection: EquipmentLinkDirection? = nil
    var details: [EqXDetail] = []
    var response: EqXResponse? = nil
    var agenda: [EqXAgenda] = []
    /// 寫了任務、報告、會議（含議程）的備註
    var hasNote: Bool = false
    /// [v25.691] PM、警報、自訂紀錄的圖案和顏色（自訂紀錄的名字也在這裡；照進階設定，跟畫面同一套）
    var style: EquipmentLogStyle? = nil
}

/// 關聯任務的一列（每列一行：標題＋負責人＋「截止 M/d」或「完成 M/d」）
private struct EqXTaskRow {
    let id: UUID
    let title: String
    /// 負責人（名字改成○○時已換掉）
    let owner: String
    let isAlarm: Bool
    let isDone: Bool
    let when: String
}

/// 第一頁的機台資料（名字、已停用日期、系統、部門、負責人、四格；四格是全部紀錄，不跟期間）
private struct EqXBoard {
    let name: String
    /// 「已停用 2026/11/3」（舊資料沒日期就只有「已停用」）；沒停用＝nil
    let retiredText: String?
    let system: String
    let department: String
    /// nil＝未指派負責人；名字改成○○時已換掉
    let owner: String?
    let pmCount: Int
    let daysSincePM: Int?
    let alarmCount: Int
    let recentAlarms: Int

    /// 膠囊：已停用 日期／系統／部門／負責人或「未指派負責人」
    /// （畫面在 SubordinateEquipmentView.swift:1681，改一邊要改另一邊）
    var chips: [EqXBoardChip] {
        var out: [EqXBoardChip] = []
        if let r = retiredText {
            out.append(EqXBoardChip(id: "retired", text: r, icon: "nosign", color: Color.secondary))
        }
        if !system.isEmpty {
            out.append(EqXBoardChip(id: "system", text: EquipmentExportComposer.eqxClip(system),
                                    icon: "circle.hexagongrid.fill", color: Color.cyan))
        }
        if !department.isEmpty {
            out.append(EqXBoardChip(id: "department", text: EquipmentExportComposer.eqxClip(department),
                                    icon: "building.2.fill", color: Color.indigo))
        }
        if let o = owner {
            out.append(EqXBoardChip(id: "owner", text: EquipmentExportComposer.eqxClip("負責人 " + o),
                                    icon: "person.fill", color: Color.purple))
        } else {
            out.append(EqXBoardChip(id: "owner", text: "未指派負責人", icon: "person.slash", color: Color.secondary))
        }
        return out
    }

    /// 四格：PM 總數、距上次 PM（≥ 90 天橘色）、警報總數、30 天警報
    /// （畫面在 SubordinateEquipmentView.swift:1701，改一邊要改另一邊）
    var cells: [EqXKpi] {
        var dayText = "—"
        if let d = daysSincePM { dayText = "\(d) 天" }
        let dayColor: Color = (daysSincePM ?? 0) >= 90 ? Color.orange : Color.teal
        let alarmColor: Color = alarmCount == 0 ? Color.secondary : Color.red
        let recentColor: Color = recentAlarms == 0 ? Color.secondary : Color.red
        var out: [EqXKpi] = []
        out.append(EqXKpi(id: "pm", label: "PM 總數", value: "\(pmCount)", color: Color.green))
        out.append(EqXKpi(id: "since", label: "距上次 PM", value: dayText, color: dayColor))
        out.append(EqXKpi(id: "alarms", label: "警報總數", value: "\(alarmCount)", color: alarmColor))
        out.append(EqXKpi(id: "recent", label: "30 天警報", value: "\(recentAlarms)", color: recentColor))
        return out
    }
}

private struct EqXBoardChip: Identifiable {
    let id: String
    let text: String
    let icon: String
    let color: Color
}

private struct EqXKpi: Identifiable {
    let id: String
    let label: String
    let value: String
    let color: Color
}

/// 這一份的期間（頭尾那一天 00:00，含頭含尾；nil＝不限）＋現在。
/// 期間只切做完的、發生過的：還沒做完、還沒到的不管期間都列
private struct EqXPeriod {
    let start: Date?
    let end: Date?
    let now: Date
    let cal: Calendar

    var isAll: Bool { start == nil && end == nil }

    /// PM、警報：還沒到的照列；不然看那一天在不在期間裡
    func keeps(_ d: Date) -> Bool {
        if isAll { return true }
        if d > now { return true }
        return SubExportComposer.inRange(d, start, end, cal: cal)
    }

    /// 任務、報告：還沒做完的不管期間都列；做完的看完成那一天（沒有完成時間就看這一列的日子）
    func keepsWork(done: Bool, shown: Date) -> Bool {
        if !done { return true }
        return keeps(shown)
    }

    /// 會議：還沒到的、還有沒做完的議程的照列；不然看期間內有沒有開過（SubExportComposer.hadSession）
    func keepsMeeting(_ m: SubordinateMeeting, lineDate: Date) -> Bool {
        if isAll { return true }
        if lineDate > now { return true }
        if m.allItems.contains(where: { !$0.isCompleted }) { return true }
        return SubExportComposer.hadSession(m, start: start, end: end, now: now, cal: cal)
    }
}

/// 按〔匯出〕或選項改變時在主執行緒抽一次的那一份（spec §7）：期間、範圍、名字、§3 規則、去重都套好了
private struct EquipmentExportSnapshot {
    let options: EqXOptions
    let onlyThis: Bool
    let now: Date
    let rangeStart: Date?
    let rangeEnd: Date?
    let board: EqXBoard
    /// 機台備註（去頭尾空白）
    let note: String
    /// 時間軸（已套範圍；新到舊）
    let rows: [EqXRow]
    /// 〔全部 N｜只看這台 M〕：缺失、一對一、去重、期間都套過以後的列數
    let allCount: Int
    let mineCount: Int
    /// 期間內有處理回報的警報幾筆（處理任務是缺失的不算；選項頁那一列的件數）
    let responseCount: Int
    let relations: [EqXRelation]
    let tasks: [EqXTaskRow]
    let knownNames: [String]
    /// [v25.691] 時間軸圖例：停機、PM・復機、警報（顏色照進階設定）、任務、報告、會議，再加這份寫出來的自訂紀錄那幾種
    let legend: [EqXLegendItem]

    func has(_ s: EqXSection) -> Bool { options.sections.contains(s) }

    /// 這段期間有上下游機台帶過來的列（範圍選擇、標頭的「只看這台／含上下游」才出現）
    var hasNeighbourRows: Bool { allCount > mineCount }

    var scopeShown: Bool { has(.timeline) && hasNeighbourRows }

    var noteWritten: Bool { has(.note) && !note.isEmpty }

    var timelineWritten: Bool { has(.timeline) && !rows.isEmpty }

    var relationsWritten: Bool { has(.relations) && !relations.isEmpty }

    var tasksWritten: Bool { has(.tasks) && !tasks.isEmpty }

    var openTaskCount: Int {
        var n = 0
        for t in tasks where !t.isDone { n += 1 }
        return n
    }

    /// 真的寫出上下游機台帶過來的列
    var neighbourWritten: Bool {
        guard timelineWritten else { return false }
        for r in rows where r.sourceName != nil { return true }
        return false
    }

    /// 真的寫出任務、報告、會議（含議程）的備註
    var itemNotesWritten: Bool {
        guard timelineWritten else { return false }
        for r in rows where r.hasNote { return true }
        return false
    }

    /// 圖片的列數（「約 N 張」、DEBUG 斷言都用這個）：備註 1 列、時間軸每筆 1 列＋每條議程 1 列、關聯機台每台 1 列、關聯任務每筆 1 列
    var pageRowCount: Int {
        var n = 0
        if noteWritten { n += 1 }
        if has(.timeline) {
            for r in rows { n += 1 + r.agenda.count }
        }
        if has(.relations) { n += relations.count }
        if has(.tasks) { n += tasks.count }
        return n
    }

    /// 勾了但一筆都沒有的區塊（文字最後一行、圖片最後一張的「（這段期間沒有：…）」）；備註沒寫就整塊不放、不列進來
    var emptyLabels: [String] {
        var out: [String] = []
        if has(.timeline) && rows.isEmpty { out.append("機台時間軸") }
        if has(.relations) && relations.isEmpty { out.append("關聯機台") }
        if has(.tasks) && tasks.isEmpty { out.append("關聯任務") }
        return out
    }
}

/// 時間軸一種的顏色、圖示、字、文字版開頭
private struct EqXLook {
    let label: String
    let icon: String
    let color: Color
    let emoji: String
}

/// 選項頁「要放哪些」的一列（字都在這裡組好，View 只畫）
private struct EqXPickRow: Identifiable {
    let section: EqXSection
    let title: String
    let caption: String?
    /// 要先勾別的才有作用（橘字；照樣可以勾）
    let blockedText: String?
    let countText: String?
    let isOn: Bool

    var id: String { section.rawValue }
}

// MARK: - 組字、套規則（純函式）

private enum EquipmentExportComposer {
    /// 檔名固定「機台詳情_yyyyMMdd_HHmm[_N之M].jpg」：不放任何名字，也不放機台名（機台名是自己打的字）
    static let fileBase = "機台詳情"
    /// 名字改成○○時，有欄位的名字（負責人、處理人、任務／報告／會議的負責人）換成這個
    static let maskText = "○○"

    // MARK: 套選項

    static func resolve(_ s: EqXSource, _ o: EqXOptions, onlyThis: Bool, now: Date) -> EquipmentExportSnapshot {
        let cal: Calendar = SubExportComposer.gregorian
        // periodRange 吃 SubExportOptions：先開一份、只設期間（spec §2）
        var po = SubExportOptions()
        po.period = o.period
        let range = SubExportComposer.periodRange(po, joinDate: nil, now: now, cal: cal)
        let p = EqXPeriod(start: range.start, end: range.end, now: now, cal: cal)
        let built = timelineRows(s, o, p)
        // 只看這台＝不列上下游機台帶過來的（畫面在 SubordinateEquipmentView.swift:1905，改一邊要改另一邊）
        var mine: [EqXRow] = []
        for r in built.rows where r.sourceName == nil {
            mine.append(r)
        }
        let rows: [EqXRow] = onlyThis ? mine : built.rows
        let tasks: [EqXTaskRow] = relatedRows(s, o, p)
        let board: EqXBoard = makeBoard(s, masks: o.masksNames, now: now, cal: cal)
        return EquipmentExportSnapshot(options: o, onlyThis: onlyThis, now: now,
                                       rangeStart: range.start, rangeEnd: range.end,
                                       board: board, note: SubExportComposer.trim(s.equipment.note),
                                       rows: rows, allCount: built.rows.count, mineCount: mine.count,
                                       responseCount: built.responseCount, relations: s.relations,
                                       tasks: tasks, knownNames: s.knownNames,
                                       legend: legendItems(s, rows: rows))
    }

    /// [v25.691] 圖例：出廠六格（前三格的顏色照進階設定）＋這份寫出來的自訂紀錄（同名只列一次、照寫出來的先後）
    static func legendItems(_ s: EqXSource, rows: [EqXRow]) -> [EqXLegendItem] {
        var out: [EqXLegendItem] = []
        out.append(EqXLegendItem(id: "停機", color: s.pmShutdownStyle.color))
        out.append(EqXLegendItem(id: "PM・復機", color: s.pmRestoredStyle.color))
        out.append(EqXLegendItem(id: "警報", color: s.alarmStyle.color))
        out.append(EqXLegendItem(id: "任務", color: Color.cyan))
        out.append(EqXLegendItem(id: "報告", color: Color.purple))
        out.append(EqXLegendItem(id: "會議", color: Color.indigo))
        var seen = Set<String>()
        for item in out { seen.insert(item.id) }
        for r in rows where r.kind == .log {
            guard let st = r.style, seen.insert(st.name).inserted else { continue }
            out.append(EqXLegendItem(id: st.name, color: st.color))
        }
        return out
    }

    /// 時間軸：畫面那一份 → 期間、缺失、一對一、名字、明細、去重。
    /// 去重：這台自己的警報出了處理回報時，那個警報的自動任務不再出一列（關聯任務那邊照樣列一行）
    static func timelineRows(_ s: EqXSource, _ o: EqXOptions, _ p: EqXPeriod) -> (rows: [EqXRow], responseCount: Int) {
        let wantResponse: Bool = o.sections.contains(.response)
        // 先看警報：期間內、處理任務不是缺失的才算有處理回報
        var skip = Set<UUID>()
        var responseCount = 0
        for line in s.lines where line.kind == .alarm {
            guard p.keeps(line.date), let linked = s.alarmTasks[line.id], !linked.task.isDereliction else { continue }
            responseCount += 1
            if wantResponse { skip.insert(linked.task.id) }
        }
        var out: [EqXRow] = []
        for (i, line) in s.lines.enumerated() {
            var row: EqXRow? = nil
            switch line.kind {
            case .pm:
                row = pmRow(line, order: i, s, p)
            case .alarm:
                row = alarmRow(line, order: i, s, o, p)
            case .log:   // [v25.691] Change 等自訂紀錄
                row = logRow(line, order: i, p)
            case .task:
                if !skip.contains(line.id) { row = taskRow(line, order: i, s, o, p) }
            case .report:
                row = reportRow(line, order: i, s, o, p)
            case .meeting:
                row = meetingRow(line, order: i, s, o, p)
            }
            if let r = row { out.append(r) }
        }
        // 做完的任務／報告改寫完成時間，所以照寫出來的日子重排（新到舊；同一刻照畫面的順序）：
        // 不然排的位置會透露截止日
        out.sort { (a: EqXRow, b: EqXRow) -> Bool in
            if a.date != b.date { return a.date > b.date }
            return a.order < b.order
        }
        return (out, responseCount)
    }

    static func pmRow(_ line: EqXLine, order: Int, _ s: EqXSource, _ p: EqXPeriod) -> EqXRow? {
        guard p.keeps(line.date) else { return nil }
        let txt: String = SubExportComposer.trim(line.text)
        let label: String = pmLabel(line.phase)
        // 有標階段的 PM 連時間一起寫（畫面在 SubordinateEquipmentView.swift:2058，改一邊要改另一邊）
        var r = EqXRow(id: line.id, kind: .pm, date: line.date, showsTime: line.phase != nil,
                       title: txt.isEmpty ? label : txt, hasText: !txt.isEmpty, order: order)
        r.phase = line.phase
        // [v25.691] 圖案、顏色照進階設定（畫面在 SubordinateEquipmentView.swift timelineStyle，改一邊要改另一邊）：
        // 一般 PM 跟 PM 完成復機同色、扳手
        switch line.phase {
        case .shutdown: r.style = s.pmShutdownStyle
        case .restored: r.style = s.pmRestoredStyle
        default: r.style = EquipmentLogStyle(name: label, icon: "wrench.fill", colorKey: s.pmRestoredStyle.colorKey)
        }
        return r
    }

    /// [v25.691] Change 等自訂紀錄：照 PM 的期間規則（還沒到的照列）；一律寫時分；內容空的用那一種的名字當標題
    static func logRow(_ line: EqXLine, order: Int, _ p: EqXPeriod) -> EqXRow? {
        guard p.keeps(line.date) else { return nil }
        let txt: String = SubExportComposer.trim(line.text)
        let name: String = line.logStyle?.name ?? "紀錄"
        var r = EqXRow(id: line.id, kind: .log, date: line.date, showsTime: true,
                       title: txt.isEmpty ? name : txt, hasText: !txt.isEmpty, order: order)
        r.style = line.logStyle ?? EquipmentLogStyle(name: name, icon: "square.and.pencil", colorKey: "blue")
        return r
    }

    static func alarmRow(_ line: EqXLine, order: Int, _ s: EqXSource, _ o: EqXOptions,
                         _ p: EqXPeriod) -> EqXRow? {
        guard p.keeps(line.date) else { return nil }
        // [v25.697] 有主旨就寫「主旨：內容」（只有一邊就寫那一邊）
        let txt: String = EquipmentAlarmText.joined(subject: SubExportComposer.trim(line.subject),
                                                    content: SubExportComposer.trim(line.text))
        var r = EqXRow(id: line.id, kind: .alarm, date: line.date, showsTime: true,
                       title: txt.isEmpty ? "警報" : txt, hasText: !txt.isEmpty, order: order)
        // 「PM 後 N 天」：EqXLine 帶過來的，跟畫面同一個算法（精確時間差；畫面在 SubordinateEquipmentView.swift:1759）
        r.daysSincePM = line.daysSincePM
        r.style = s.alarmStyle   // [v25.691] 圖案、顏色照進階設定
        // 處理任務被改成缺失：警報照樣出（那是機台的事件），處理回報整塊不出
        if o.sections.contains(.response), let linked = s.alarmTasks[line.id], !linked.task.isDereliction {
            r.response = makeResponse(linked, masks: o.masksNames)
        }
        return r
    }

    /// 處理回報（畫面在 SubordinateEquipmentView.swift:2244 起的 AlarmResponseDisclosure，改一邊要改另一邊）：
    /// 空的處理措施、回復結果不寫（不印「（未填）」）；完成時間只有做完才寫
    static func makeResponse(_ l: EqXAlarmLinked, masks: Bool) -> EqXResponse {
        let t: SubordinateTask = l.task
        let at: Date? = t.isCompleted ? t.completedAt : nil
        return EqXResponse(done: t.isCompleted, handler: masks ? maskText : l.ownerName,
                           action: SubExportComposer.trim(t.responseAction),
                           result: SubExportComposer.trim(t.responseResult),
                           doneAt: at)
    }

    /// 任務：缺失整筆拿掉；做完的寫完成時間、不寫截止日；明細照畫面 taskDetails（SubordinateEquipmentView.swift:1853，
    /// 改一邊要改另一邊），拿掉缺失、逾期、分數
    static func taskRow(_ line: EqXLine, order: Int, _ s: EqXSource, _ o: EqXOptions,
                        _ p: EqXPeriod) -> EqXRow? {
        // 找不到原始任務就不出（同一拍抽的，照理不會）
        guard let t = s.tasks[line.id], !t.isDereliction else { return nil }
        let done: Bool = t.isCompleted
        let shown: Date = done ? (t.completedAt ?? line.date) : line.date
        guard p.keepsWork(done: done, shown: shown) else { return nil }
        var r = EqXRow(id: line.id, kind: .task, date: shown, showsTime: true,
                       title: line.text, hasText: true, order: order)
        r.owner = ownerText(line.owner, masks: o.masksNames)
        r.isDone = done
        r.sourceName = line.sourceName
        r.sourceDirection = line.sourceDirection
        var det: [EqXDetail] = []
        if o.sections.contains(.details) {
            addDetail(&det, "內容", t.content)
            if !done, t.dueDate != nil {
                addDetail(&det, "任務日期", SubExportComposer.md(t.date, now: p.now, cal: p.cal))
            }
            if o.sections.contains(.response) {
                addDetail(&det, "處理措施", t.responseAction)
                addDetail(&det, "回復結果", t.responseResult)
            }
        }
        if o.sections.contains(.itemNotes) {
            r.hasNote = addDetail(&det, "備註", t.note)
        }
        r.details = det
        return r
    }

    /// 報告：做完的寫完成時間、不寫報告日；明細照畫面 reportDetails（SubordinateEquipmentView.swift:1869，改一邊要改另一邊）
    static func reportRow(_ line: EqXLine, order: Int, _ s: EqXSource, _ o: EqXOptions,
                          _ p: EqXPeriod) -> EqXRow? {
        guard let rep = s.reports[line.id] else { return nil }
        let done: Bool = rep.isCompleted
        let shown: Date = done ? (rep.completedAt ?? line.date) : line.date
        guard p.keepsWork(done: done, shown: shown) else { return nil }
        var r = EqXRow(id: line.id, kind: .report, date: shown, showsTime: true,
                       title: line.text, hasText: true, order: order)
        r.owner = ownerText(line.owner, masks: o.masksNames)
        r.isDone = done
        r.sourceName = line.sourceName
        r.sourceDirection = line.sourceDirection
        var det: [EqXDetail] = []
        if o.sections.contains(.details) {
            addDetail(&det, "分類", rep.reportType)
        }
        if o.sections.contains(.itemNotes) {
            r.hasNote = addDetail(&det, "備註", rep.note)
        }
        r.details = det
        return r
    }

    /// 會議：名稱像一對一的整列不出去、也不算數；明細照畫面 meetingDetails／meetingSubItems
    /// （SubordinateEquipmentView.swift:1880、1889，改一邊要改另一邊）；議程每一項一個縮排列
    static func meetingRow(_ line: EqXLine, order: Int, _ s: EqXSource, _ o: EqXOptions,
                           _ p: EqXPeriod) -> EqXRow? {
        guard let mt = s.meetings[line.id], !SubExportComposer.isOneOnOneName(mt.topic) else { return nil }
        guard p.keepsMeeting(mt, lineDate: line.date) else { return nil }
        let wantDetails: Bool = o.sections.contains(.details)
        let wantNotes: Bool = o.sections.contains(.itemNotes)
        var r = EqXRow(id: line.id, kind: .meeting, date: line.date, showsTime: true,
                       title: line.text, hasText: true, order: order)
        r.owner = ownerText(line.owner, masks: o.masksNames)
        r.isDone = line.isDone
        r.sourceName = line.sourceName
        r.sourceDirection = line.sourceDirection
        var det: [EqXDetail] = []
        var hasNote = false
        if wantDetails {
            if mt.durationMinutes > 0 { addDetail(&det, "會議長度", "\(mt.durationMinutes) 分鐘") }
            if mt.isRecurring { addDetail(&det, "週期", "重複性會議") }
        }
        if wantNotes {
            if addDetail(&det, "備註", mt.note) { hasNote = true }
        }
        r.details = det
        if wantDetails {
            var agenda: [EqXAgenda] = []
            for item in mt.allItems {
                // 期間只切做完的：做完的議程看完成那一天（舊資料沒有完成時間就看這場會議的日子）；還沒做完的不管期間都列
                if item.isCompleted && !p.keeps(item.completedAt ?? line.date) { continue }
                let c: String = SubExportComposer.trim(item.content)
                let itemNote: String = wantNotes ? SubExportComposer.trim(item.note) : ""
                if !itemNote.isEmpty { hasNote = true }
                agenda.append(EqXAgenda(id: item.id, text: c.isEmpty ? "未填內容" : c,
                                        done: item.isCompleted, note: itemNote))
            }
            r.agenda = agenda
        }
        r.hasNote = hasNote
        return r
    }

    /// 空值不佔一行（照畫面 add，SubordinateEquipmentView.swift:1898）；回傳有沒有加
    @discardableResult
    static func addDetail(_ out: inout [EqXDetail], _ label: String, _ value: String) -> Bool {
        let v: String = SubExportComposer.trim(value)
        guard !v.isEmpty else { return false }
        out.append(EqXDetail(label: label, text: v))
        return true
    }

    /// 名字改成○○：只換有欄位的名字
    static func ownerText(_ owner: String?, masks: Bool) -> String? {
        guard let n = owner else { return nil }
        return masks ? maskText : n
    }

    static func pmLabel(_ phase: PMPhase?) -> String {
        switch phase {
        case .shutdown: return "PM 停機"
        case .restored: return "PM 完成復機"
        default: return "PM 保養"
        }
    }

    /// 時間軸每一種的顏色、圖示、字（畫面在 SubordinateEquipmentView.swift:1991，改一邊要改另一邊）；
    /// 文字版開頭：🔧 所有 PM、🚨 警報、✅ 只給做完的
    static func kindLook(_ r: EqXRow) -> EqXLook {
        switch r.kind {
        case .pm:
            // [v25.691] 圖案、顏色照進階設定（名字不變）
            if let st = r.style {
                return EqXLook(label: pmLabel(r.phase), icon: st.icon, color: st.color, emoji: "🔧")
            }
            switch r.phase {
            case .shutdown: return EqXLook(label: "PM 停機", icon: "pause.fill", color: Color.orange, emoji: "🔧")
            case .restored: return EqXLook(label: "PM 完成復機", icon: "checkmark", color: Color.green, emoji: "🔧")
            default: return EqXLook(label: "PM 保養", icon: "wrench.fill", color: Color.green, emoji: "🔧")
            }
        case .alarm:
            if let st = r.style {   // [v25.691]
                return EqXLook(label: "警報", icon: st.icon, color: st.color, emoji: "🚨")
            }
            return EqXLook(label: "警報", icon: "bell.fill", color: Color.red, emoji: "🚨")
        case .log:
            // [v25.691] Change 等自訂紀錄：名字、圖案、顏色照那一種；文字版開頭 📝
            let st: EquipmentLogStyle = r.style ?? EquipmentLogStyle(name: "紀錄", icon: "square.and.pencil", colorKey: "blue")
            return EqXLook(label: st.name, icon: st.icon, color: st.color, emoji: "📝")
        case .task:
            return EqXLook(label: "任務", icon: "checklist", color: Color.cyan, emoji: r.isDone ? "✅" : "📋")
        case .report:
            return EqXLook(label: "報告", icon: "doc.text.fill", color: Color.purple, emoji: r.isDone ? "✅" : "📄")
        case .meeting:
            return EqXLook(label: "會議", icon: "person.3.fill", color: Color.indigo, emoji: r.isDone ? "✅" : "👥")
        }
    }

    /// 「12/5 14:20」；沒標階段的 PM 只寫「2025/9/2」（今年不寫年）
    static func dateText(_ r: EqXRow, now: Date, cal: Calendar) -> String {
        let day: String = SubExportComposer.md(r.date, now: now, cal: cal)
        if !r.showsTime { return day }
        return day + " " + SubExportComposer.hm(r.date, cal: cal)
    }

    /// 「上游・CVD-01」「下游・冰機 A」（畫面在 SubordinateEquipmentView.swift:2075，改一邊要改另一邊）
    static func sourceText(_ name: String, _ dir: EquipmentLinkDirection) -> String {
        (dir == .upstream ? "上游・" : "下游・") + name
    }

    /// 「已完成回報｜王大同｜完成 12/6 09:10」「處理中｜王大同」
    static func responseStatus(_ x: EqXResponse, now: Date, cal: Calendar) -> String {
        let state: String = x.done ? "已完成回報" : "處理中"
        var s: String = state + "｜" + x.handler
        if let at = x.doneAt {
            let when: String = SubExportComposer.md(at, now: now, cal: cal) + " " + SubExportComposer.hm(at, cal: cal)
            s += "｜完成 " + when
        }
        return s
    }

    /// 膠囊太長會超出 430pt（ChipFlowLayout 照膠囊的理想寬度擺、不會折行），超過就截掉尾巴。
    /// 照 SubExportImage.clip（那支是 private，複製一份）；只用在膠囊，標題、內容一律整行折行、不截
    static func eqxClip(_ s: String, _ limit: Int = 26) -> String {
        guard s.count > limit, limit > 1 else { return s }
        return String(s.prefix(limit - 1)) + "…"
    }

    // MARK: 機台資料、關聯任務

    /// 機台資料。名字、部門、負責人照 heroCard（畫面在 SubordinateEquipmentView.swift:1626），
    /// 四格照 kpiRow（畫面在 SubordinateEquipmentView.swift:1701），改一邊要改另一邊；四格是全部紀錄，不跟期間
    static func makeBoard(_ s: EqXSource, masks: Bool, now: Date, cal: Calendar) -> EqXBoard {
        let eq: ManagedEquipment = s.equipment
        var retired: String? = nil
        if s.isRetired {
            var t = "已停用"
            if let at = s.retiredAt { t += " " + SubExportComposer.ymd(at, cal: cal) }
            retired = t
        }
        var owner: String? = nil
        if let n = s.ownerName { owner = masks ? maskText : n }
        let lastPM: Date? = eq.pmRecords.map { $0.date }.max()
        var days: Int? = nil
        if let last = lastPM { days = cal.dateComponents([.day], from: last, to: now).day }
        let cutoff: Date = cal.date(byAdding: .day, value: -30, to: now) ?? now
        var recent = 0
        for a in eq.alarms where a.date > cutoff { recent += 1 }
        return EqXBoard(name: eq.name.isEmpty ? "未命名設備" : eq.name, retiredText: retired,
                        system: SubExportComposer.trim(eq.system),
                        department: SubExportComposer.trim(s.departmentName),
                        owner: owner, pmCount: eq.pmRecords.count, daysSincePM: days,
                        alarmCount: eq.alarms.count, recentAlarms: recent)
    }

    /// 關聯任務：缺失整筆拿掉；還沒做完的不管期間都列、做完的看完成那一天；
    /// 每列「負責人・截止 M/d」或「完成 M/d」，不寫逾期、待回報、缺失
    /// （畫面在 SubordinateEquipmentView.swift:2866，改一邊要改另一邊）
    static func relatedRows(_ s: EqXSource, _ o: EqXOptions, _ p: EqXPeriod) -> [EqXTaskRow] {
        var out: [EqXTaskRow] = []
        for e in s.related {
            let t: SubordinateTask = e.task
            guard !t.isDereliction else { continue }
            let shown: Date = t.completedAt ?? (t.dueDate ?? t.date)
            guard p.keepsWork(done: t.isCompleted, shown: shown) else { continue }
            let name: String = SubExportComposer.trim(e.ownerName)
            var owner: String = name.isEmpty ? "未命名部屬" : name
            if o.masksNames { owner = maskText }
            out.append(EqXTaskRow(id: t.id, title: taskTitle(t), owner: owner, isAlarm: e.isAlarm,
                                  isDone: t.isCompleted, when: taskWhen(t, now: p.now, cal: p.cal)))
        }
        return out
    }

    /// 標題：主題→內容→「未命名任務」（畫面在 SubordinateEquipmentView.swift:2858，改一邊要改另一邊）
    static func taskTitle(_ t: SubordinateTask) -> String {
        let topic: String = t.topic.trimmingCharacters(in: .whitespaces)
        if !topic.isEmpty { return topic }
        let content: String = SubExportComposer.trim(t.content)
        if !content.isEmpty { return content }
        return "未命名任務"
    }

    /// 做完的只寫完成那天（不寫截止日：兩個都寫就算得出逾期）；還沒做完的照寫「截止 M/d」，沒有截止日寫「立案 M/d」
    static func taskWhen(_ t: SubordinateTask, now: Date, cal: Calendar) -> String {
        if t.isCompleted {
            if let at = t.completedAt { return "完成 " + SubExportComposer.md(at, now: now, cal: cal) }
            return "已完成"
        }
        if let due = t.dueDate { return "截止 " + SubExportComposer.md(due, now: now, cal: cal) }
        return "立案 " + SubExportComposer.md(t.date, now: now, cal: cal)
    }

    // MARK: 期間字

    /// 「全部」「2026/1/1～12/31」「2026/9/8～12/7」（照 SubExportComposer.periodCore；那支吃部屬的 SubExportModel，這裡另寫一份）
    static func periodCore(_ m: EquipmentExportSnapshot) -> String {
        let cal: Calendar = SubExportComposer.gregorian
        guard m.rangeStart != nil || m.rangeEnd != nil else { return "全部" }
        var head = "最早"
        if let s = m.rangeStart { head = SubExportComposer.ymd(s, cal: cal) }
        var tail = "今天"
        if let e = m.rangeEnd {
            if let s = m.rangeStart, cal.component(.year, from: e) == cal.component(.year, from: s) {
                tail = SubExportComposer.md(e, now: m.now, cal: cal)
            } else {
                tail = SubExportComposer.ymd(e, cal: cal)
            }
        }
        return head + "～" + tail
    }

    /// 圖片每頁標頭右邊：期間；有上下游的列時再加「・只看這台／含上下游」
    static func headerTrailing(_ m: EquipmentExportSnapshot) -> String {
        var s: String = periodCore(m)
        if m.scopeShown { s += m.onlyThis ? "・只看這台" : "・含上下游" }
        return s
    }

    /// 文字第二行：「全部（還沒做完、還沒到的不管期間都列）｜只看這台」
    static func periodLine(_ m: EquipmentExportSnapshot) -> String {
        var s: String = periodCore(m) + "（還沒做完、還沒到的不管期間都列）"
        if m.scopeShown { s += m.onlyThis ? "｜只看這台" : "｜含上下游" }
        return s
    }

    static func emptyLine(_ labels: [String]) -> String {
        "（這段期間沒有：" + labels.joined(separator: "、") + "）"
    }

    // MARK: 文字（spec §5；照部屬匯出的格式）

    static func text(_ m: EquipmentExportSnapshot) -> String {
        var lines: [String] = []
        lines.append("⚙️ " + m.board.name + "｜機台詳情")
        lines.append("🗓 期間：" + periodLine(m))
        lines.append(SubExportComposer.divider)
        if m.has(.board) { appendBoard(&lines, m) }
        if m.noteWritten {
            lines.append("")
            lines.append("💬 備註")
            lines.append(m.note)
        }
        if m.timelineWritten {
            lines.append("")
            appendTimeline(&lines, m)
        }
        if m.relationsWritten {
            lines.append("")
            appendRelations(&lines, m)
        }
        if m.tasksWritten {
            lines.append("")
            appendTasks(&lines, m)
        }
        let empty: [String] = m.emptyLabels
        if !empty.isEmpty {
            lines.append("")
            lines.append(emptyLine(empty))
        }
        lines.append(SubExportComposer.divider)
        lines.append(SubExportComposer.footer(now: m.now))
        return lines.joined(separator: "\n")
    }

    /// 「🚫 已停用 2026/11/3」「系統：…｜部門：…｜負責人：…」「全部紀錄：PM 12・距上次 PM 18 天・警報 5・30 天警報 1」
    static func appendBoard(_ lines: inout [String], _ m: EquipmentExportSnapshot) {
        let b: EqXBoard = m.board
        if let r = b.retiredText { lines.append("🚫 " + r) }
        var parts: [String] = []
        if !b.system.isEmpty { parts.append("系統：" + b.system) }
        if !b.department.isEmpty { parts.append("部門：" + b.department) }
        let owner: String = b.owner ?? "未指派"
        parts.append("負責人：" + owner)
        lines.append(parts.joined(separator: "｜"))
        var kpi: [String] = []
        kpi.append("PM \(b.pmCount)")
        if let d = b.daysSincePM { kpi.append("距上次 PM \(d) 天") }
        kpi.append("警報 \(b.alarmCount)")
        kpi.append("30 天警報 \(b.recentAlarms)")
        lines.append("全部紀錄：" + kpi.joined(separator: "・"))
    }

    static func appendTimeline(_ lines: inout [String], _ m: EquipmentExportSnapshot) {
        let cal: Calendar = SubExportComposer.gregorian
        lines.append("⏱ 機台時間軸（\(m.rows.count)）")
        for r in m.rows {
            lines.append(timelineLine(r, m, cal: cal))
            if let resp = r.response {
                lines.append("　處理：" + responseStatus(resp, now: m.now, cal: cal))
                if !resp.action.isEmpty { lines.append("　處理措施：" + resp.action) }
                if !resp.result.isEmpty { lines.append("　回復結果：" + resp.result) }
            }
            for d in r.details {
                lines.append("　" + d.label + "：" + d.text)
            }
            for a in r.agenda {
                let mark: String = a.done ? "✅ " : "⬜️ "
                lines.append("　" + mark + a.text)
                if !a.note.isEmpty { lines.append("　　備註：" + a.note) }
            }
        }
    }

    /// 「🚨 12/5 14:20｜警報｜{內容}｜PM 後 18 天」「📋 12/8 17:00｜任務｜{主題}｜{負責人}｜上游・{機台}」
    static func timelineLine(_ r: EqXRow, _ m: EquipmentExportSnapshot, cal: Calendar) -> String {
        let style: EqXLook = kindLook(r)
        var row: String = style.emoji + " " + dateText(r, now: m.now, cal: cal) + "｜" + style.label
        switch r.kind {
        case .pm:
            if r.hasText { row += "｜" + r.title }
        case .alarm:
            if r.hasText { row += "｜" + r.title }
            if let n = r.daysSincePM { row += "｜PM 後 \(n) 天" }
        case .log:   // [v25.691]
            if r.hasText { row += "｜" + r.title }
        case .task, .report, .meeting:
            row += "｜" + r.title
            if let o = r.owner { row += "｜" + o }
            if let src = r.sourceName, let dir = r.sourceDirection { row += "｜" + sourceText(src, dir) }
        }
        return row
    }

    /// 「🔗 關聯機台（3）」上游、下游兩組；每台「• {機台}（系統・部門・PM 3・警報 1）」
    static func appendRelations(_ lines: inout [String], _ m: EquipmentExportSnapshot) {
        lines.append("🔗 關聯機台（\(m.relations.count)）")
        var ups: [EqXRelation] = []
        var downs: [EqXRelation] = []
        for x in m.relations {
            if x.direction == .upstream {
                ups.append(x)
            } else {
                downs.append(x)
            }
        }
        if !ups.isEmpty {
            lines.append("上游：")
            for x in ups { lines.append("• " + x.name + "（" + x.meta + "）") }
        }
        if !downs.isEmpty {
            lines.append("下游：")
            for x in downs { lines.append("• " + x.name + "（" + x.meta + "）") }
        }
    }

    /// 「📋 關聯任務（未完成 2／全部 5）」；「⬜️ {標題}｜警報｜{負責人}｜截止 12/10」「✅ {標題}｜{負責人}｜完成 12/3」
    static func appendTasks(_ lines: inout [String], _ m: EquipmentExportSnapshot) {
        lines.append("📋 關聯任務（未完成 \(m.openTaskCount)／全部 \(m.tasks.count)）")
        for t in m.tasks {
            let mark: String = t.isDone ? "✅ " : "⬜️ "
            var row: String = mark + t.title
            if t.isAlarm { row += "｜警報" }
            row += "｜" + t.owner + "｜" + t.when
            lines.append(row)
        }
    }

    // MARK: 能不能按、底下那條

    /// 什麼都沒勾、只勾了掛在時間軸底下的、或勾了但一筆都沒有：不能按，並寫原因
    static func canExport(_ m: EquipmentExportSnapshot) -> (ok: Bool, reason: String) {
        let picked: Set<EqXSection> = m.options.sections
        if picked.isEmpty { return (false, "至少選一樣") }
        if picked.isDisjoint(with: EqXSection.standalone) {
            return (false, "警報處理回報、明細、備註要先勾「機台時間軸」")
        }
        let writesSomething: Bool = m.has(.board) || m.noteWritten || m.timelineWritten
            || m.relationsWritten || m.tasksWritten
        if !writesSomething { return (false, "這段期間沒有東西可以匯出") }
        return (true, "")
    }

    /// 「機台資料・備註・時間軸 23・關聯機台 3・關聯任務 5」（只列勾了的）
    static func countLine(_ m: EquipmentExportSnapshot) -> String {
        var parts: [String] = []
        if m.has(.board) { parts.append("機台資料") }
        if m.noteWritten { parts.append("備註") }
        if m.has(.timeline) { parts.append("時間軸 \(m.rows.count)") }
        if m.has(.relations) { parts.append("關聯機台 \(m.relations.count)") }
        if m.has(.tasks) { parts.append("關聯任務 \(m.tasks.count)") }
        return parts.joined(separator: "・")
    }

    // MARK: 選項頁的勾選清單

    static func pickRows(_ m: EquipmentExportSnapshot) -> [EqXPickRow] {
        let needTimeline: String? = m.has(.timeline) ? nil : "要先勾「機台時間軸」才有作用"
        let noteCount: String = m.note.isEmpty ? "沒寫" : "有"
        var out: [EqXPickRow] = []
        out.append(EqXPickRow(section: .board, title: "機台資料",
                              caption: "名稱、已停用日期、系統、部門、負責人、四格數字（全部紀錄）",
                              blockedText: nil, countText: nil, isOn: m.has(.board)))
        out.append(EqXPickRow(section: .note, title: "備註", caption: "這台機台的備註全文；沒寫就不放",
                              blockedText: nil, countText: noteCount, isOn: m.has(.note)))
        out.append(EqXPickRow(section: .timeline, title: "機台時間軸", caption: "PM、警報、自訂項目的紀錄、任務、報告、會議",
                              blockedText: nil, countText: countText(m.rows.count, unit: "筆"),
                              isOn: m.has(.timeline)))
        out.append(EqXPickRow(section: .response, title: "警報處理回報",
                              caption: "放在警報下面：狀態、處理人、處理措施、回復結果、完成時間",
                              blockedText: needTimeline, countText: countText(m.responseCount, unit: "筆"),
                              isOn: m.has(.response)))
        out.append(EqXPickRow(section: .details, title: "任務、報告、會議的明細", caption: "內容、日期、議程",
                              blockedText: needTimeline, countText: nil, isOn: m.has(.details)))
        out.append(EqXPickRow(section: .relations, title: "關聯機台", caption: "上游、下游（數字是全部紀錄）",
                              blockedText: nil, countText: countText(m.relations.count, unit: "台"),
                              isOn: m.has(.relations)))
        out.append(EqXPickRow(section: .tasks, title: "關聯任務", caption: "警報自動掛的＋手動關聯的",
                              blockedText: nil, countText: countText(m.tasks.count, unit: "筆"),
                              isOn: m.has(.tasks)))
        return out
    }

    static func sensitiveRows(_ m: EquipmentExportSnapshot) -> [EqXPickRow] {
        let needTimeline: String? = m.has(.timeline) ? nil : "要先勾「機台時間軸」才有作用"
        var out: [EqXPickRow] = []
        out.append(EqXPickRow(section: .itemNotes, title: "任務、報告、會議的備註", caption: "可能 @ 到別的同仁",
                              blockedText: needTimeline, countText: nil, isOn: m.has(.itemNotes)))
        return out
    }

    static func countText(_ n: Int, unit: String) -> String {
        n == 0 ? "沒有" : "\(n) \(unit)"
    }

    // MARK: 分享前提醒（spec §6：每次都問；提醒和內容是按〔匯出〕那一刻抓的同一份）

    /// text 傳 text(m) 組好的那一份（圖片匯出也組），用這份掃名字
    static func warning(_ m: EquipmentExportSnapshot, text: String, format: SubExportFormat,
                        pages: Int) -> (title: String, message: String) {
        let who: String
        switch format {
        case .text: who = "這份"
        case .image: who = pages > 1 ? "這幾張圖" : "這張圖"
        }
        let names: [String] = SubExportComposer.otherNames(in: text, known: m.knownNames, subject: "")
        let parts: [String] = writtenParts(m)
        let what: String = parts.isEmpty ? "紀錄" : parts.joined(separator: "、")
        var msg: String
        if !names.isEmpty && !m.options.masksNames {
            let phrase: String = SubExportComposer.namesPhrase(names)
            msg = "\(who)會寫出\(phrase)的名字，和這台機台的\(what)。"
        } else {
            msg = "\(who)會寫出這台機台的紀錄（\(what)）。"
            if !names.isEmpty {
                // 名字改成○○只換得掉有欄位的；內容、備註裡自己打的還在
                let phrase: String = SubExportComposer.namesPhrase(names)
                msg += "內容、備註裡還有\(phrase)的名字，不會換掉。"
            }
        }
        if m.itemNotesWritten { msg += "含：任務、報告、會議的備註。" }
        if m.neighbourWritten { msg += "也含上下游機台的任務、報告、會議。" }
        msg += "傳出去就收不回來了，請確認收的人適合看到。"
        return ("要分享這台機台的紀錄嗎？", msg)
    }

    /// 這份真的寫出來的（照順序）：基本資料、備註、PM、警報、處理回報、任務、報告、會議、關聯機台
    static func writtenParts(_ m: EquipmentExportSnapshot) -> [String] {
        var hasPM = false
        var hasAlarm = false
        var hasResponse = false
        var hasTask = false
        var hasReport = false
        var hasMeeting = false
        var logNames: [String] = []   // [v25.691] 寫出來的自訂紀錄那幾種（Change…；同名只列一次）
        if m.timelineWritten {
            for r in m.rows {
                switch r.kind {
                case .pm: hasPM = true
                case .alarm:
                    hasAlarm = true
                    if r.response != nil { hasResponse = true }
                case .task: hasTask = true
                case .report: hasReport = true
                case .meeting: hasMeeting = true
                case .log:
                    let n: String = r.style?.name ?? "紀錄"
                    if !logNames.contains(n) { logNames.append(n) }
                }
            }
        }
        if m.tasksWritten { hasTask = true }
        var parts: [String] = []
        if m.has(.board) { parts.append("基本資料") }
        if m.noteWritten { parts.append("備註") }
        if hasPM { parts.append("PM") }
        if hasAlarm { parts.append("警報") }
        parts.append(contentsOf: logNames)   // [v25.691]
        if hasResponse { parts.append("處理回報") }
        if hasTask { parts.append("任務") }
        if hasReport { parts.append("報告") }
        if hasMeeting { parts.append("會議") }
        if m.relationsWritten { parts.append("關聯機台") }
        return parts
    }
}

// MARK: - 出圖（SubExportImage.renderPaged：430pt、一律淺色、.large 字級、每頁重複標頭、頁尾頁碼）

private enum EquipmentExportImage {
    /// 標頭「⚙️ {機台名}・機台詳情」＋右邊期間（有上下游的列再加範圍）；第一頁 board；各區；最後的「（這段期間沒有：…）」
    @MainActor
    static func render(_ m: EquipmentExportSnapshot, perPage: Int) -> SubExportRenderResult {
        let header: AnyView = SubExportImage.pageHeader(title: "⚙️ \(m.board.name)・機台詳情",
                                                         trailing: EquipmentExportComposer.headerTrailing(m))
        let board: AnyView? = m.has(.board) ? AnyView(EqXBoardView(board: m.board)) : nil
        let empty: [String] = m.emptyLabels
        let note: String? = empty.isEmpty ? nil : EquipmentExportComposer.emptyLine(empty)
        return SubExportImage.renderPaged(baseName: EquipmentExportComposer.fileBase, header: header, board: board,
                                          items: items(m), perPage: perPage, emptyNote: note, now: m.now)
    }

    /// 各區：標題（.sectionHeader）＋列（.row）。.row 的總數一定等於 m.pageRowCount（選項頁「約 N 張」才準）。
    /// 一筆都沒有的區塊不畫標題，收成最後一個 .sectionHeader 灰字「（這段期間沒有：…）」
    @MainActor
    static func items(_ m: EquipmentExportSnapshot) -> [PagedExportItem] {
        var out: [PagedExportItem] = []
        if m.noteWritten {
            out.append(.sectionHeader(AnyView(SubExportSectionTitle(title: "備註", icon: "text.alignleft",
                                                                    color: Color.teal, badge: ""))))
            out.append(.row(AnyView(EqXTextRow(text: m.note))))
        }
        if m.timelineWritten {
            // 標題和六色圖例放在同一個 header View（換頁時一起重複）
            out.append(.sectionHeader(AnyView(EqXTimelineHeader(count: m.rows.count, items: m.legend))))   // [v25.691] 圖例照設定
            for r in m.rows {
                out.append(.row(timelineRowView(r, m)))
                for a in r.agenda {
                    out.append(.row(AnyView(EqXAgendaRow(text: a.text, done: a.done, note: a.note))))
                }
            }
        }
        if m.relationsWritten {
            let badge: String = "\(m.relations.count) 台"
            out.append(.sectionHeader(AnyView(SubExportSectionTitle(title: "關聯機台",
                                                                    icon: "point.3.connected.trianglepath.dotted",
                                                                    color: Color.teal, badge: badge))))
            for x in m.relations {
                out.append(.row(relationRowView(x)))
            }
        }
        if m.tasksWritten {
            let badge: String = "未完成 \(m.openTaskCount)／全部 \(m.tasks.count)"
            out.append(.sectionHeader(AnyView(SubExportSectionTitle(title: "關聯任務", icon: "checklist",
                                                                    color: Color.cyan, badge: badge))))
            for t in m.tasks {
                out.append(.row(taskRowView(t)))
            }
        }
        let empty: [String] = m.emptyLabels
        if !empty.isEmpty {
            out.append(.sectionHeader(AnyView(SubExportEmptyNote(text: EquipmentExportComposer.emptyLine(empty)))))
        }
        #if DEBUG
        var rowCount = 0
        for item in out {
            if case .row = item { rowCount += 1 }
        }
        assert(rowCount == m.pageRowCount, "[v25.656] 機台詳情出圖列數 \(rowCount) 跟 pageRowCount \(m.pageRowCount) 對不起來")
        #endif
        return out
    }

    /// 時間軸一列：種類膠囊、日期時間、PM 後 N 天（警報）、上游・X／下游・X、負責人、已完成；標題＝內容（空的用種類）；
    /// 警報底下直接放處理回報（狀態、處理人、處理措施、回復結果、完成時間；空的不寫）
    /// （膠囊照畫面 cardTimelineRow，SubordinateEquipmentView.swift:2019，改一邊要改另一邊）
    @MainActor
    static func timelineRowView(_ r: EqXRow, _ m: EquipmentExportSnapshot) -> AnyView {
        let cal: Calendar = SubExportComposer.gregorian
        let style: EqXLook = EquipmentExportComposer.kindLook(r)
        var chips = SubExportChips()
        chips.add(style.label, style.color)
        chips.add(EquipmentExportComposer.dateText(r, now: m.now, cal: cal))
        if r.kind == .alarm, let n = r.daysSincePM {
            chips.add("PM 後 \(n) 天", Color.orange)
        }
        if let src = r.sourceName, let dir = r.sourceDirection {
            let srcText: String = EquipmentExportComposer.eqxClip(EquipmentExportComposer.sourceText(src, dir))
            chips.add(srcText, dir.color, icon: dir.icon)
        }
        if let o = r.owner {
            chips.add(EquipmentExportComposer.eqxClip(o), Color.secondary, icon: "person.fill")
        }
        if r.owner != nil && r.isDone {
            chips.add("已完成", Color.green, icon: "checkmark.circle.fill")
        }
        var det = SubExportDetails()
        if let resp = r.response {
            det.add("處理", EquipmentExportComposer.responseStatus(resp, now: m.now, cal: cal))
            det.add("處理措施", resp.action)
            det.add("回復結果", resp.result)
        }
        for d in r.details {
            det.add(d.label, d.text)
        }
        return AnyView(SubExportRow(lead: .disc(style.icon, style.color), chips: chips.list, title: r.title,
                                    details: det.list))
    }

    /// 關聯機台一台：〔上游〕或〔下游〕膠囊；機台名；「已停用・系統・部門・PM n・警報 n」
    @MainActor
    static func relationRowView(_ x: EqXRelation) -> AnyView {
        let dirText: String = x.direction == .upstream ? "上游" : "下游"
        var chips = SubExportChips()
        chips.add(dirText, x.direction.color, icon: x.direction.icon)
        var det = SubExportDetails()
        det.add("", x.meta)
        return AnyView(SubExportRow(lead: .disc("gearshape.2.fill", x.direction.color), chips: chips.list,
                                    title: x.name, details: det.list))
    }

    /// 關聯任務一筆：〔警報〕〔負責人〕〔截止 M/d／完成 M/d〕；標題
    @MainActor
    static func taskRowView(_ t: EqXTaskRow) -> AnyView {
        var chips = SubExportChips()
        if t.isAlarm { chips.add("警報", Color.orange) }
        chips.add(EquipmentExportComposer.eqxClip(t.owner), Color.secondary, icon: "person.fill")
        let whenColor: Color = t.isDone ? Color.green : Color.secondary
        chips.add(t.when, whenColor)
        let lead: SubExportRowLead
        if t.isDone {
            lead = .done(Color.green)
        } else if t.isAlarm {
            lead = .disc("bell.fill", Color.orange)
        } else {
            lead = .disc("checklist", Color.cyan)
        }
        return AnyView(SubExportRow(lead: lead, chips: chips.list, title: t.title))
    }
}

// MARK: - 出圖專用的 View（純靜態：沒有 Button、@State、onAppear、跑馬燈字、maxHeight .infinity、無限 Spacer）

/// 第一頁的機台資料：齒輪方塊＋機台名＋膠囊＋四格（標「全部紀錄」）。
/// 照畫面 heroCard＋kpiRow 的外觀自己畫（HeroKpiCell 是白字、用在英雄卡，這裡不適合）
private struct EqXBoardView: View {
    let board: EqXBoard

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            identityRow
            kpiSection
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var identityRow: some View {
        HStack(alignment: .top, spacing: 13) {
            gearTile
            VStack(alignment: .leading, spacing: 6) {
                Text(board.name)
                    .font(.title3.bold())
                    .foregroundStyle(Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                chipRow
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var gearTile: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(LinearGradient(colors: [Color.teal, Color.cyan],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: "gearshape.2.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.white)
        }
        .frame(width: 50, height: 50)
    }

    private var chipRow: some View {
        ChipFlowLayout(spacing: 5) {
            ForEach(board.chips) { c in
                EqXBoardChipView(chip: c)
            }
        }
    }

    private var kpiSection: some View {
        VStack(alignment: .trailing, spacing: 6) {
            Text("全部紀錄")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Color.secondary)
            HStack(spacing: 8) {
                ForEach(board.cells) { c in
                    EqXKpiCellView(cell: c)
                }
            }
        }
    }
}

/// 機台資料的膠囊（照畫面 heroCard 的膠囊樣式）
private struct EqXBoardChipView: View {
    let chip: EqXBoardChip

    var body: some View {
        Label(chip.text, systemImage: chip.icon)
            .font(.system(size: 10, weight: .bold))
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(chip.color.opacity(0.12))
            .foregroundStyle(chip.color)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(chip.color.opacity(0.22), lineWidth: 0.6))
    }
}

/// 四格的一格（照畫面 kpiCell）
private struct EqXKpiCellView: View {
    let cell: EqXKpi

    var body: some View {
        VStack(spacing: 3) {
            Text(cell.value)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(cell.color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(cell.label)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Color.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(cell.color.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(cell.color.opacity(0.14), lineWidth: 0.75))
    }
}

/// 六色圖例的一格
private struct EqXLegendItem: Identifiable {
    let id: String
    let color: Color

    /// 停機橘、PM・復機綠、警報紅、任務青、報告紫、會議靛（畫面的標頭只有前三種；匯出把關聯項目也標上）
    static let all: [EqXLegendItem] = [
        EqXLegendItem(id: "停機", color: Color.orange),
        EqXLegendItem(id: "PM・復機", color: Color.green),
        EqXLegendItem(id: "警報", color: Color.red),
        EqXLegendItem(id: "任務", color: Color.cyan),
        EqXLegendItem(id: "報告", color: Color.purple),
        EqXLegendItem(id: "會議", color: Color.indigo),
    ]
}

private struct EqXLegendDot: View {
    let item: EqXLegendItem

    var body: some View {
        HStack(spacing: 3) {
            Circle()
                .fill(item.color)
                .frame(width: 7, height: 7)
            Text(item.id)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Color.secondary)
        }
    }
}

/// 時間軸那一區的標題＋六色圖例（同一個 header View：換頁時一起重複）
/// [v25.691] 圖例改吃 snapshot 算好的那一份（前三格的顏色照進階設定，後面加這份寫出來的自訂紀錄）
private struct EqXTimelineHeader: View {
    let count: Int
    let items: [EqXLegendItem]

    private var badge: String { "\(count) 筆" }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SubExportSectionTitle(title: "機台時間軸", icon: "chart.xyaxis.line", color: Color.indigo, badge: badge)
            ChipFlowLayout(spacing: 10) {
                ForEach(items) { item in
                    EqXLegendDot(item: item)
                }
            }
            .padding(.leading, 14)
        }
    }
}

/// 會議議程一列（往右縮到分隔線的位置）：空心圓＝還沒做完、綠勾＝做完（只是記號，不是按鈕）；勾了備註多一行
private struct EqXAgendaRow: View {
    let text: String
    let done: Bool
    let note: String

    private var markIcon: String { done ? "checkmark.circle.fill" : "circle" }

    private var markColor: Color { done ? Color.green : Color.secondary.opacity(0.6) }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: markIcon)
                .font(.system(size: 16))
                .foregroundStyle(markColor)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                noteLine
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 44)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var noteLine: some View {
        if !note.isEmpty {
            SubExportDetailLine(detail: SubExportDetail(id: 0, label: "備註", text: note))
        }
    }
}

/// 一列全文（機台備註；整行折行、不截）
private struct EqXTextRow: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Color.primary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 選項頁的小零件（照 SubordinateExportSheet.swift 的 XSheet*，那些是 private，複製一份換 EqX 前綴；全部系統色）

/// 圖片一張都出不來、部分張數出不來的說明
private struct EqXNote: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// 底下那條第二、三行的字＋出圖結果的處理（照 XSheetFoot；hint＝「縮短期間」）
private enum EqXFoot {
    static func pages(rows: Int, perPage: Int, hint: String) -> (text: String, warn: Bool) {
        if rows == 0 { return ("1 張（只有機台資料）", false) }
        let n: Int = SubExportComposer.pageEstimate(rows: rows, perPage: perPage)
        if n > SubExportComposer.manyPages {
            return ("約 \(n) 張，很多；可以\(hint)，或到別的分頁的匯出把每頁項目數改大", true)
        }
        return ("約 \(n) 張（每頁 \(perPage) 項）", false)
    }

    static func text(_ s: String, hint: String) -> (text: String, extra: String) {
        let st = SubExportComposer.textStats(s)
        let base: String = "約 \(st.lines.formatted()) 行・\(st.chars.formatted()) 字"
        let long: Bool = st.chars > SubExportComposer.longTextChars
        return (base, long ? "很長，貼到 LINE 可能被截斷；可以\(hint)或改用圖片" : "")
    }

    /// urls 空的＝一張都出不來（說原因）；比預期少＝照樣分享出得來的，分享面板關掉後說
    static func outcome(_ r: SubExportRenderResult, hint: String) -> (items: [Any], failure: EqXNote?, later: EqXNote?) {
        if r.urls.isEmpty {
            let msg: String = "圖片一張都出不來，可能是內容太長。可以\(hint)再試一次，或到別的分頁的匯出把每頁項目數改小。"
            return ([], EqXNote(title: "圖片出不來", message: msg), nil)
        }
        var later: EqXNote? = nil
        if r.urls.count < r.expected {
            let miss: Int = r.expected - r.urls.count
            later = EqXNote(title: "有 \(miss) 張出不來",
                            message: "有 \(miss) 張出不來，已略過；到別的分頁的匯出把每頁項目數改小可以補")
        }
        let items: [Any] = r.urls.map { $0 as Any }
        return (items, nil, later)
    }
}

/// 選項頁開著時資料變了：0.3 秒內沒有再變才做（照 XSheetDebouncer）。
/// 不用 Combine 的 .debounce 直接掛 onReceive：body 每次重算都會換一個新的 publisher、重新訂閱，等著的那一拍會被丟掉。
private final class EqXDebouncer {
    private var task: Task<Void, Never>?

    func schedule(_ work: @escaping @MainActor () -> Void) {
        task?.cancel()
        task = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            work()
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }
}

/// 白卡（深色模式照系統）
private struct EqXCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// 小標＋右邊一句（藍字或橘字）
private struct EqXSectionLabel: View {
    let title: String
    var trailing: String = ""
    var trailingColor: Color = .accentColor

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            if !trailing.isEmpty {
                Text(trailing)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(trailingColor)
                    .multilineTextAlignment(.trailing)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// 導覽列中間兩行：「匯出機台詳情」＋機台名
private struct EqXTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 1) {
            Text(title)
                .font(.headline)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

/// 〔圖片｜文字〕（不記）
private struct EqXFormatPicker: View {
    @Binding var format: SubExportFormat

    var body: some View {
        Picker("匯出成", selection: $format) {
            ForEach(SubExportFormat.allCases) { f in
                Text(f.label).tag(f)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}

/// 時間軸〔全部 N｜只看這台 M〕（EquipmentTimelineScopePicker 綁這頁自己的 @State；不寫回畫面）
private struct EqXScopeCard: View {
    @Binding var onlyThis: Bool
    let allCount: Int
    let mineCount: Int
    /// 沒勾「機台時間軸」時淡掉、不能切
    let enabled: Bool

    private var caption: String {
        enabled ? "只改這份匯出，機台詳情畫面上的〔全部｜只看這台〕不會跟著變。" : "要先勾「機台時間軸」才有作用。"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            EqXSectionLabel(title: "時間軸")
            EquipmentTimelineScopePicker(onlyThis: $onlyThis, allCount: allCount, mineCount: mineCount)
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.4)
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }
}

/// 期間：小標右邊藍字「2026/1/1～12/31」＋〔全部〕〔今年〕〔近 3 個月〕〔本月〕（v1 不做〔自訂…〕）
private struct EqXPeriodChips: View {
    @Binding var period: SubExportPeriod
    let rangeText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            EqXSectionLabel(title: "期間", trailing: rangeText)
            HStack(spacing: 6) {
                ForEach(EqXOptions.periods) { p in
                    EqXSegmentChip(title: p.label, isOn: period == p) { period = p }
                }
            }
            Text("期間只切做完的、發生過的")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }
}

/// 等寬膠囊（照 XSheetSegmentChip）
private struct EqXSegmentChip: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(isOn ? Color.white : Color.primary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(isOn ? Color.accentColor : Color(.secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }
}

/// 方框勾
private struct EqXCheckBox: View {
    let isOn: Bool

    var body: some View {
        Image(systemName: isOn ? "checkmark.square.fill" : "square")
            .font(.title3)
            .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
            .accessibilityHidden(true)
    }
}

/// 一列的長相：方框勾＋名字＋小字一行（blockedText 橘、不然 caption 灰）＋右邊件數（「沒有」「沒寫」或淡掉的列灰）
private struct EqXPickFace: View {
    let title: String
    let caption: String?
    let blockedText: String?
    let countText: String?
    let isOn: Bool

    private var isBlocked: Bool { blockedText != nil }

    private var smallText: String? { blockedText ?? caption }

    private var titleColor: Color { isBlocked ? Color.secondary : Color.primary }

    private var smallColor: Color { isBlocked ? Color.orange : Color.secondary }

    private var countColor: Color {
        (isBlocked || countText == "沒有" || countText == "沒寫") ? Color.secondary : Color.primary
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            EqXCheckBox(isOn: isOn)
            texts
            Spacer(minLength: 6)
            countLabel
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(titleColor)
                .fixedSize(horizontal: false, vertical: true)
            smallLine
        }
    }

    @ViewBuilder
    private var smallLine: some View {
        if let s = smallText {
            Text(s)
                .font(.caption)
                .foregroundStyle(smallColor)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var countLabel: some View {
        if let c = countText {
            Text(c)
                .font(.headline)
                .foregroundStyle(countColor)
                .lineLimit(1)
        }
    }
}

/// 一列（整列一顆按鈕；VoiceOver：「名字，件數，已勾選／沒勾，小字」）
private struct EqXPickRowView: View {
    let title: String
    let caption: String?
    let blockedText: String?
    let countText: String?
    let isOn: Bool
    let action: () -> Void

    private var spoken: String {
        var parts: [String] = [title]
        if let c = countText { parts.append(c) }
        parts.append(isOn ? "已勾選" : "沒勾")
        if let s = blockedText ?? caption { parts.append(s) }
        return parts.joined(separator: "，")
    }

    var body: some View {
        Button(action: action) {
            EqXPickFace(title: title, caption: caption, blockedText: blockedText,
                        countText: countText, isOn: isOn)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(isOn ? AccessibilityTraits.isSelected : AccessibilityTraits())
    }
}

/// 一段清單：小標（敏感那段右邊橘字「分享前會提醒」）＋白卡
private struct EqXPickGroup: View {
    let title: String
    let trailing: String
    let rows: [EqXPickRow]
    let onToggle: (EqXSection) -> Void

    private var lastId: String? { rows.last?.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            EqXSectionLabel(title: title, trailing: trailing, trailingColor: .orange)
            EqXCard {
                ForEach(rows) { row in
                    rowView(row)
                    if row.id != lastId {
                        Divider()
                    }
                }
            }
        }
    }

    private func rowView(_ row: EqXPickRow) -> EqXPickRowView {
        let s: EqXSection = row.section
        return EqXPickRowView(title: row.title, caption: row.caption, blockedText: row.blockedText,
                              countText: row.countText, isOn: row.isOn, action: { onToggle(s) })
    }
}

/// 要放哪些（預設全勾）＋敏感（出廠不勾，分享前提醒會點名）
private struct EqXPickList: View {
    let main: [EqXPickRow]
    let sensitive: [EqXPickRow]
    let onToggle: (EqXSection) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            EqXPickGroup(title: "要放哪些", trailing: "", rows: main, onToggle: onToggle)
            EqXPickGroup(title: "敏感（出廠不勾）", trailing: "分享前會提醒", rows: sensitive, onToggle: onToggle)
        }
    }
}

/// 名字〔寫出名字｜改成「○○」〕（只換有欄位的名字：負責人、處理人、任務／報告／會議的負責人）
private struct EqXNameModeCard: View {
    @Binding var masks: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            EqXSectionLabel(title: "名字")
            Picker("名字", selection: $masks) {
                Text("寫出名字").tag(false)
                Text("改成「○○」").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text("改成「○○」只換負責人、處理人這類欄位；內容、備註裡自己打的名字不會換，分享前會提醒。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }
}

/// 不會匯出（spec §2「不會匯出」小卡）
private struct EqXNeverCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("不會匯出")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("缺失任務、任務分數、逾期與待回報標記、像一對一的會議")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }
}

/// 底下那條（.bar 背景）：左兩、三行（件數；藍字約幾張／幾行幾字，或橘字）＋右邊大按鈕
private struct EqXBottomBar: View {
    let line1: String
    let line1Muted: Bool
    let line2: String
    let line2Warn: Bool
    let line3: String
    let buttonTitle: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            texts
            Button(action: action) {
                Text(buttonTitle)
                    .font(.headline)
                    .lineLimit(1)
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!enabled)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(line1)
                .font(.footnote)
                .foregroundStyle(line1Muted ? Color.secondary : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
            if !line2.isEmpty {
                Text(line2)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(line2Warn ? Color.orange : Color.accentColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !line3.isEmpty {
                Text(line3)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 產圖中：整頁蓋一層半透明＋ProgressView＋「正在產生圖片…（約 2 張）」（不能中途停止）
private struct EqXBusyOverlay: View {
    let text: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.22)
                .ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                Text(text)
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .accessibilityElement(children: .combine)
    }
}

/// 還沒抽好（一打開那一拍）
private struct EqXLoading: View {
    var body: some View {
        ProgressView()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
    }
}
