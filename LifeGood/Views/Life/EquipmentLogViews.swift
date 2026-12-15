import SwiftUI

// MARK: - [v25.691] 機台時間軸的自訂項目：畫面
//
// • EquipmentLogEditorSheet：機台詳情＋選單點了 Change（或自己加的項目）、時間軸那一列〔…〕▸〔編輯〕
// • EquipmentLogKindsView：設定 → 進階設定 → 機台時間軸項目（＋選單〔管理項目…〕也開這一頁）
// • EquipmentLogKindEditor：一種項目的名字、圖案、顏色
// 資料、合併、墓碑在 Models/EquipmentLogs.swift。
// 寫法守則（沒有編譯環境）：body 拆成小 View／computed var，字串在 ViewBuilder 外組好；寫給使用者的字不用人稱代名詞。

// MARK: - 新增、改一筆紀錄

/// 機台詳情要開哪一種、改哪一筆（.sheet(item:)）
struct EquipmentLogRequest: Identifiable {
    let id = UUID()
    /// 要記哪一種（EquipmentLogKind.id）
    let kindId: String
    /// 有值＝改這一筆；nil＝新增
    let editing: EquipmentLog?
}

/// 一筆 Change（或自己加的項目）：項目、時間、內容，按〔新增〕／〔儲存〕一次寫入
struct EquipmentLogEditorSheet: View {
    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss

    let equipmentId: UUID
    let request: EquipmentLogRequest

    @State private var kindId: String
    @State private var date: Date
    @State private var text: String

    init(equipmentId: UUID, request: EquipmentLogRequest) {
        self.equipmentId = equipmentId
        self.request = request
        _kindId = State(initialValue: request.editing?.kindId ?? request.kindId)
        _date = State(initialValue: request.editing?.date ?? Date())
        _text = State(initialValue: request.editing?.note ?? "")
    }

    private var isEditing: Bool { request.editing != nil }

    private var equipmentName: String {
        let n: String = lifeStore.equipmentPool.first(where: { $0.id == equipmentId })?.name ?? ""
        return n.isEmpty ? "未命名設備" : n
    }

    /// 現在選的那一種的樣子（那一種被刪了：照這一筆記的時候的樣子）
    private var style: EquipmentLogStyle {
        if let k = lifeStore.equipmentLogKind(kindId) { return EquipmentLogStyle(k) }
        if let lg = request.editing, lg.kindId == kindId { return lifeStore.equipmentLogStyle(lg) }
        return EquipmentLogStyle(name: "紀錄", icon: "square.and.pencil", colorKey: "blue")
    }

    /// 可以選的項目：沒拿掉的 Change 和自己加的（PM、警報存在機台上，不在這裡換）。
    /// 改舊的那一筆時，它原本那一種就算拿掉、刪掉了也照列（選了別種之後也還選得回來），存一次不會被換掉；
    /// 新增時從＋選單點的那一種也一定在（剛好在另一台被拿掉也一樣）
    private var choices: [EquipmentLogKind] {
        var list: [EquipmentLogKind] = lifeStore.equipmentLogKindsShown.filter { !EquipmentLogDefaults.isBuiltin($0.id) }
        let original: String = request.editing?.kindId ?? request.kindId
        for id in [original, kindId] where !id.isEmpty && !list.contains(where: { $0.id == id }) {
            if let k = lifeStore.equipmentLogKind(id) {
                list.append(k)
            } else if let lg = request.editing, lg.kindId == id {
                let s: EquipmentLogStyle = lifeStore.equipmentLogStyle(lg)
                list.append(EquipmentLogKind(id: lg.kindId, name: s.name, icon: s.icon, color: s.colorKey,
                                             order: Int.max, removed: true))
            }
        }
        return list
    }

    private var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// 改舊的那一筆：有改才能按〔儲存〕
    private var changed: Bool {
        guard let lg = request.editing else { return true }
        return lg.kindId != kindId || lg.date != date || lg.note != trimmedText
    }

    private var canSave: Bool { !kindId.isEmpty && changed }

    private var navTitle: String { (isEditing ? "編輯" : "新增") + style.name }

    private var placeholder: String {
        kindId == EquipmentLogDefaults.change
            ? "改了什麼（例：RF 功率 500W → 550W、更換 pump）"
            : "內容（選填）"
    }

    private var footerText: String {
        "會跟 PM、警報排在同一條時間軸，方便對照前後的警報。項目可以在 設定 → 進階設定 → 機台時間軸項目 新增、刪除、換圖案和顏色。"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    headerRow
                    if choices.count > 1 {
                        kindPicker
                    }
                    DatePicker("時間", selection: $date, displayedComponents: [.date, .hourAndMinute])
                    TextField(placeholder, text: $text, axis: .vertical)
                        .lineLimit(2...6)
                } footer: {
                    Text(footerText)
                }
            }
            .navigationTitle(navTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? "儲存" : "新增") { save() }
                        .bold()
                        .disabled(!canSave)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    /// 機台名（放不下跑馬燈）＋這一種的膠囊
    private var headerRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "gearshape.2.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.teal)
            MarqueeText(equipmentName)
                .font(.subheadline.weight(.medium))
            Spacer()
            EquipmentLogKindChip(style: style)
        }
    }

    private var kindPicker: some View {
        Picker("項目", selection: $kindId) {
            ForEach(choices) { k in
                Text(Self.choiceLabel(k)).tag(k.id)
            }
        }
    }

    private static func choiceLabel(_ k: EquipmentLogKind) -> String {
        k.removed ? k.name + "（已拿掉）" : k.name
    }

    private func save() {
        let note: String = trimmedText
        if let lg = request.editing {
            lifeStore.updateEquipmentLog(id: lg.id, kindId: kindId, date: date, note: note)
        } else if lifeStore.equipmentPool.contains(where: { $0.id == equipmentId }) {
            lifeStore.addEquipmentLog(equipmentId: equipmentId, kindId: kindId, date: date, note: note)
        }
        dismiss()
    }
}

/// 一種項目的膠囊（圖案＋名字，那一種的顏色）
struct EquipmentLogKindChip: View {
    let style: EquipmentLogStyle

    var body: some View {
        Label(style.name, systemImage: style.icon)
            .font(.system(size: 10, weight: .bold))
            .lineLimit(1)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(style.color.opacity(0.12))
            .foregroundStyle(style.color)
            .clipShape(Capsule())
    }
}

/// 一種項目的圓形圖示（設定頁、預覽共用；跟時間軸的節點同一個樣子）
struct EquipmentLogKindDisc: View {
    let style: EquipmentLogStyle
    var size: CGFloat = 30

    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [style.color.opacity(0.24), style.color.opacity(0.10)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle()
                .stroke(style.color.opacity(0.30), lineWidth: 0.75)
            Image(systemName: style.icon)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(style.color)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - 設定 → 進階設定 → 機台時間軸項目

/// 要開哪一種的編輯頁（.sheet(item:)；kind nil＝新增）
struct EquipmentLogKindEditRequest: Identifiable {
    let id = UUID()
    let kind: EquipmentLogKind?
}

/// 機台詳情＋選單的項目：點一列換名字、圖案、顏色；〔編輯〕拖曳換順序；往左滑拿掉（出廠的）或刪除（自己加的）；〔新增項目〕
struct EquipmentLogKindsView: View {
    /// 從機台詳情＋選單〔管理項目…〕用 sheet 打開時右上多一顆〔完成〕（從設定頁推進來時不用）
    var showsDoneButton: Bool = false

    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss

    @State private var editing: EquipmentLogKindEditRequest?
    @State private var pendingDelete: EquipmentLogKind?
    @State private var showDeleteConfirm = false

    init(showsDoneButton: Bool = false) {
        self.showsDoneButton = showsDoneButton
    }

    var body: some View {
        List {
            shownSection
            addSection
            hiddenSection
        }
        .navigationTitle("機台時間軸項目")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent }
        .sheet(item: $editing) { req in
            EquipmentLogKindEditor(request: req)
                .appStores()
        }
        .alert("刪除這個項目？", isPresented: $showDeleteConfirm, presenting: pendingDelete) { k in
            Button("刪除", role: .destructive) { lifeStore.removeEquipmentLogKind(id: k.id) }
            Button("取消", role: .cancel) {}
        } message: { k in
            Text(Self.deleteMessage(k, count: lifeStore.equipmentLogCount(kindId: k.id)))
        }
    }

    /// 〔編輯〕一律在右上（說明寫的就是右上）；從機台詳情用 sheet 打開時左上多一顆〔關閉〕（跟機台詳情同一個字，
    /// 不用「完成」：拖曳時〔編輯〕會變成〔完成〕，兩顆同名會按錯）
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if showsDoneButton {
            ToolbarItem(placement: .topBarLeading) {
                Button("關閉") { dismiss() }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            EditButton()
        }
    }

    // MARK: 區塊

    private var shownSection: some View {
        let shown: [EquipmentLogKind] = lifeStore.equipmentLogKindsShown
        return Section {
            ForEach(shown) { k in
                kindRow(k)
            }
            .onMove { from, to in move(shown, from, to) }
        } header: {
            Text("＋選單裡的項目")
        } footer: {
            Text(Self.shownFooter)
        }
    }

    private var addSection: some View {
        Section {
            Button {
                editing = EquipmentLogKindEditRequest(kind: nil)
            } label: {
                Label("新增項目", systemImage: "plus.circle.fill")
            }
        } footer: {
            Text("例：軟體更新、校正、換料、清機。記下來的會跟 PM、警報排在同一條時間軸。")
        }
    }

    @ViewBuilder
    private var hiddenSection: some View {
        let hidden: [EquipmentLogKind] = lifeStore.equipmentLogKindsHiddenDefaults
        if !hidden.isEmpty {
            Section {
                ForEach(hidden) { k in
                    hiddenRow(k)
                }
            } header: {
                Text("拿掉的項目")
            } footer: {
                Text("拿掉只是不放在＋選單，已經記的紀錄照留在時間軸上。")
            }
        }
    }

    // MARK: 列

    private func kindRow(_ k: EquipmentLogKind) -> some View {
        let isDefault: Bool = EquipmentLogDefaults.isDefault(k.id)
        return Button {
            editing = EquipmentLogKindEditRequest(kind: k)
        } label: {
            HStack(spacing: 12) {
                EquipmentLogKindDisc(style: EquipmentLogStyle(k))
                VStack(alignment: .leading, spacing: 2) {
                    Text(k.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(Self.rowNote(k))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // 不用 .destructive：那個角色會讓列先被畫成刪掉（自己加的要先問，按〔取消〕列要還在）
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button {
                askRemove(k)
            } label: {
                Label(isDefault ? "拿掉" : "刪除", systemImage: isDefault ? "eye.slash" : "trash")
            }
            .tint(isDefault ? Color.gray : Color.red)
        }
    }

    private func hiddenRow(_ k: EquipmentLogKind) -> some View {
        // 已經有同名的項目在＋選單裡：先不給加回來（兩個同名的選單分不出來），說明要先改掉那一個的名字
        let clash: Bool = Self.nameClash(k, in: lifeStore.equipmentLogKindsShown)
        return HStack(spacing: 12) {
            EquipmentLogKindDisc(style: EquipmentLogStyle(k))
                .opacity(0.5)
            VStack(alignment: .leading, spacing: 2) {
                Text(k.name)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if clash {
                    Text("＋選單已經有同名的項目，先把那一個改名才能加回來")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 8)
            Button("加回來") {
                lifeStore.restoreEquipmentLogKind(id: k.id)
            }
            .buttonStyle(.borderless)
            .font(.subheadline.weight(.semibold))
            .disabled(clash)
        }
    }

    /// 這一種的名字跟 list 裡別的那一種一樣（不分大小寫、去頭尾空白）
    static func nameClash(_ k: EquipmentLogKind, in list: [EquipmentLogKind]) -> Bool {
        let n: String = k.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !n.isEmpty else { return false }
        return list.contains { o in
            o.id != k.id && o.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == n
        }
    }

    // MARK: 字（在 ViewBuilder 外組好）

    private static let shownFooter: String =
        "點一列換圖案和顏色；右上〔編輯〕可以拖曳換順序，往左滑可以拿掉或刪除。PM 停機、PM 完成復機、警報是內建的：名字不能改，拿掉只是不放在＋選單。"

    private static func rowNote(_ k: EquipmentLogKind) -> String {
        switch k.id {
        case EquipmentLogDefaults.pmShutdown: return "內建・開始保養、機台停下來"
        case EquipmentLogDefaults.pmRestored: return "內建・保養完、機台恢復運轉"
        case EquipmentLogDefaults.alarm: return "內建・會自動掛任務給機台負責人"
        case EquipmentLogDefaults.change: return "參數、硬體變更"
        default: return "自己加的"
        }
    }

    private static func deleteMessage(_ k: EquipmentLogKind, count: Int) -> String {
        if count == 0 { return "「\(k.name)」還沒有記過紀錄，刪掉之後＋選單就不再有它。" }
        return "「\(k.name)」已經記了 \(count) 筆：那些紀錄照留在時間軸上、照原本的名字和顏色顯示，只是＋選單不再有它。"
    }

    // MARK: 動作

    private func move(_ shown: [EquipmentLogKind], _ from: IndexSet, _ to: Int) {
        var ids: [String] = shown.map { $0.id }
        ids.move(fromOffsets: from, toOffset: to)
        lifeStore.reorderEquipmentLogKinds(ids)
    }

    /// 出廠的直接拿掉（可以加回來）；自己加的先問（有紀錄的會說幾筆）
    private func askRemove(_ k: EquipmentLogKind) {
        if EquipmentLogDefaults.isDefault(k.id) {
            lifeStore.removeEquipmentLogKind(id: k.id)
        } else {
            pendingDelete = k
            showDeleteConfirm = true
        }
    }
}

// MARK: - 一種項目：名字、圖案、顏色

/// 新增或改一種。內建三種的名字不能改；出廠四種有〔恢復預設〕〔從＋選單拿掉〕，自己加的有〔刪除這個項目〕
struct EquipmentLogKindEditor: View {
    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss

    let request: EquipmentLogKindEditRequest

    @State private var name: String
    @State private var icon: String
    @State private var color: String
    @State private var confirmRemove = false

    init(request: EquipmentLogKindEditRequest) {
        self.request = request
        _name = State(initialValue: request.kind?.name ?? "")
        _icon = State(initialValue: request.kind?.icon ?? "square.and.pencil")
        _color = State(initialValue: request.kind?.color ?? "teal")
    }

    private var kindId: String? { request.kind?.id }

    private var isBuiltin: Bool { kindId.map { EquipmentLogDefaults.isBuiltin($0) } ?? false }

    private var isDefault: Bool { kindId.map { EquipmentLogDefaults.isDefault($0) } ?? false }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// 跟別的項目同名：＋選單裡的，加上拿掉的出廠項目（之後加回來會撞名）；自己加、已經刪掉的不算
    private var duplicateName: Bool {
        let n: String = trimmedName.lowercased()
        guard !n.isEmpty else { return false }
        return lifeStore.equipmentLogKindsAll.contains { k in
            k.id != kindId
                && (!k.removed || EquipmentLogDefaults.isDefault(k.id))
                && k.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == n
        }
    }

    private var tooLong: Bool { trimmedName.count > 16 }

    /// 現在畫面上的樣子（預覽、圖案格子的底色）
    private var previewStyle: EquipmentLogStyle {
        EquipmentLogStyle(name: trimmedName.isEmpty ? "未命名項目" : trimmedName, icon: icon, colorKey: color)
    }

    /// 打開的那一刻的樣子（沒改就不寫、不推同步）
    private var unchanged: Bool {
        guard let k = request.kind else { return false }
        return k.name == trimmedName && k.icon == icon && k.color == color
    }

    private var canSave: Bool {
        if isBuiltin { return !unchanged }
        return !trimmedName.isEmpty && !duplicateName && !tooLong && !unchanged
    }

    private var navTitle: String { request.kind == nil ? "新增項目" : "編輯項目" }

    var body: some View {
        NavigationStack {
            Form {
                previewSection
                nameSection
                iconSection
                colorSection
                actionSection
            }
            .navigationTitle(navTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(request.kind == nil ? "新增" : "儲存") { save() }
                        .bold()
                        .disabled(!canSave)
                }
            }
            .alert(removeTitle, isPresented: $confirmRemove) {
                Button(isDefault ? "拿掉" : "刪除", role: .destructive) { remove() }
                Button("取消", role: .cancel) {}
            } message: {
                Text(removeMessage)
            }
        }
    }

    // MARK: 區塊

    private var previewSection: some View {
        Section {
            HStack(spacing: 12) {
                EquipmentLogKindDisc(style: previewStyle, size: 34)
                EquipmentLogKindChip(style: previewStyle)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 2)
        } header: {
            Text("時間軸上的樣子")
        }
    }

    @ViewBuilder
    private var nameSection: some View {
        Section {
            if isBuiltin {
                Text(name)
                    .foregroundStyle(.secondary)
            } else {
                TextField("例：軟體更新、校正、換料", text: $name)
            }
        } header: {
            Text("名字")
        } footer: {
            Text(nameFooter)
        }
    }

    private var nameFooter: String {
        if isBuiltin {
            return "內建項目的名字不能改：PM 停機、PM 完成復機會切出保養中的區間，警報會自動掛任務給機台負責人。"
        }
        if duplicateName { return "已經有同名的項目了（拿掉的也算），換一個名字。" }
        if tooLong { return "名字最多 16 個字。" }
        return "＋選單和時間軸上會寫這個名字。"
    }

    private var iconSection: some View {
        Section {
            LazyVGrid(columns: Self.gridColumns, spacing: 10) {
                ForEach(EquipmentLogIconChoice.all) { c in
                    iconCell(c)
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("圖案")
        }
    }

    private var colorSection: some View {
        Section {
            LazyVGrid(columns: Self.gridColumns, spacing: 12) {
                ForEach(EquipmentLogPalette.keys, id: \.self) { key in
                    colorCell(key)
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("顏色")
        }
    }

    @ViewBuilder
    private var actionSection: some View {
        if request.kind != nil {
            Section {
                if isDefault {
                    Button("恢復預設的圖案和顏色") { resetToDefault() }
                }
                Button(role: .destructive) {
                    confirmRemove = true
                } label: {
                    Text(isDefault ? "從＋選單拿掉" : "刪除這個項目")
                }
            } footer: {
                Text(isDefault ? "拿掉只是不放在＋選單，已經記的紀錄照留；在上一頁「拿掉的項目」可以加回來。"
                               : "刪掉之後＋選單不再有它；已經記的紀錄照留在時間軸上。")
            }
        }
    }

    private static let gridColumns: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: 10), count: 6)

    // MARK: 格子

    private func iconCell(_ c: EquipmentLogIconChoice) -> some View {
        let selected: Bool = c.symbol == icon
        let tint: Color = EquipmentLogPalette.color(color)
        return Button {
            icon = c.symbol
        } label: {
            Image(systemName: c.symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(selected ? tint : Color.secondary)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(selected ? tint.opacity(0.16) : Color(.tertiarySystemFill))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? tint : Color.clear, lineWidth: 1.5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(c.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func colorCell(_ key: String) -> some View {
        let selected: Bool = key == color
        let c: Color = EquipmentLogPalette.color(key)
        return Button {
            color = key
        } label: {
            ZStack {
                Circle()
                    .fill(c)
                    .frame(width: 30, height: 30)
                if selected {
                    Circle()
                        .stroke(c, lineWidth: 2)
                        .frame(width: 38, height: 38)
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(EquipmentLogPalette.label(key))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: 字

    private var removeTitle: String { isDefault ? "從＋選單拿掉？" : "刪除這個項目？" }

    private var removeMessage: String {
        let n: String = request.kind?.name ?? ""
        if isDefault { return "「\(n)」不再放在＋選單；已經記的紀錄照留，在上一頁「拿掉的項目」可以加回來。" }
        let count: Int = kindId.map { lifeStore.equipmentLogCount(kindId: $0) } ?? 0
        if count == 0 { return "「\(n)」還沒有記過紀錄，刪掉之後＋選單就不再有它。" }
        return "「\(n)」已經記了 \(count) 筆：那些紀錄照留在時間軸上、照原本的名字和顏色顯示，只是＋選單不再有它。"
    }

    // MARK: 動作

    private func resetToDefault() {
        guard let id = kindId, let d = EquipmentLogDefaults.defaultKind(id) else { return }
        icon = d.icon
        color = d.color
        if !isBuiltin { name = d.name }
    }

    private func save() {
        if let k0 = request.kind {
            // 用現在 store 裡的那一份（開著的時候另一台改了順序、拿掉了，不蓋回去）；只換名字、圖案、顏色
            var k: EquipmentLogKind = lifeStore.equipmentLogKind(k0.id) ?? k0
            if !isBuiltin { k.name = trimmedName }
            k.icon = icon
            k.color = color
            lifeStore.saveEquipmentLogKind(k)
        } else {
            let k = EquipmentLogKind(id: UUID().uuidString, name: trimmedName, icon: icon, color: color,
                                     order: lifeStore.nextEquipmentLogKindOrder)
            lifeStore.saveEquipmentLogKind(k)
        }
        dismiss()
    }

    private func remove() {
        if let id = kindId { lifeStore.removeEquipmentLogKind(id: id) }
        dismiss()
    }
}
