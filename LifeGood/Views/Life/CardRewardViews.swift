import SwiftUI

// MARK: - [v25.702] 卡片頁「累積刷卡」＋換算表單（資料、算法在 Models/CardRewards.swift）
//
// • 位置：信用卡頁「每期帳單」下面、「年費與回饋小抄」上面（WealthCreditSections）。
// • 一張 MoneyChartCard：上面〔全部｜今年｜近 12 個月〕，大字刷了多少、一行筆數和平均每月；
//   設了換算＝下面一塊「約換到 61,728 哩」＋怎麼算的一行（＋銀行帳上的、約值多少、跟年費比）；沒設＝一顆〔換算成哩程或紅利〕。
// • 看不擋訂閱；設定換算（表單）要訂閱，跟〔編輯〕一樣（actions.present 第二個參數 true，卡片頁擋）。
// • 財富頁右上的眼睛遮住：金額、哩數、點數、約值都寫 ••••；筆數、日期照常。

/// 累積刷卡（每期帳單下面）
struct WealthCardSpendSection: View {
    let cardId: UUID
    let input: CardSpendInput
    let actions: WealthCardActions

    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.colorScheme) private var scheme
    @State private var period: CardSpendPeriod = .all

    /// 有在用的換算規則（〔不換算了〕的墓碑＝nil）
    private var rule: CardRewardRule? {
        guard let r = lifeStore.cardReward(cardId), r.isActive else { return nil }
        return r
    }

    private var theme: MoneyArtTheme {
        let kind: CardRewardKind = rule?.rewardKind ?? CardRewardMath.guessKind(cardName: input.cardName)
        return kind == .miles ? .cardMiles : .cardRewards
    }

    var body: some View {
        let s = CardRewardMath.summary(input: input, rule: rule, period: period, today: Date())
        MoneyChartCard(theme: theme, title: "累積刷卡", trailing: "\(s.count) 筆", content: AnyView(content(s)))
    }

    private func content(_ s: CardSpendSummary) -> some View {
        let pal = TripBoardPalette(scheme)
        return VStack(alignment: .leading, spacing: 14) {
            Picker("期間", selection: $period) {
                ForEach(CardSpendPeriod.allCases) { p in
                    Text(p.title).tag(p)
                }
            }
            .pickerStyle(.segmented)
            totalBlock(s, pal: pal)
            Divider()
            rewardBlock(s, pal: pal)
        }
        .padding(.horizontal, 16)
    }

    // MARK: 刷了多少

    private func totalBlock(_ s: CardSpendSummary, pal: TripBoardPalette) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(lead(s))
                .font(.caption.weight(.semibold))
                .foregroundStyle(pal.label)
            Text(input.masked ? WealthFormat.masked : "NT$" + WealthFormat.grouped(s.total.rounded(), decimals: 0))
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(pal.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(statLine(s))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func lead(_ s: CardSpendSummary) -> String {
        switch period {
        case .all:
            guard let f = s.first else { return "還沒有刷卡紀錄" }
            return "從 " + WealthFormat.ymd(f) + " 起刷了"
        case .year: return "今年刷了"
        case .last12: return "近 12 個月刷了"
        }
    }

    private func statLine(_ s: CardSpendSummary) -> String {
        guard s.count > 0 else { return "這段時間沒有刷這張卡" }
        if input.masked { return "\(s.count) 筆" }
        return "\(s.count) 筆・平均每月 " + WealthPageText.wan(s.monthlyAverage)
    }

    // MARK: 換到多少

    @ViewBuilder
    private func rewardBlock(_ s: CardSpendSummary, pal: TripBoardPalette) -> some View {
        if let r = rule, let kind = r.rewardKind, let units = s.units {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(theme.tintColor.opacity(0.14))
                            .frame(width: 44, height: 44)
                        Image(systemName: kind.icon)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(theme.ink(scheme))
                    }
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind == .cashback ? "約回饋" : "約換到")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(pal.label)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(unitsValue(units, kind: kind))
                                .font(.system(.title2, design: .rounded).weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(theme.ink(scheme))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            if kind != .cashback {
                                Text(r.unitText)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 8)
                    Button("調整") { openSheet() }
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(pal.hint)
                        .buttonStyle(.plain)
                        .fixedSize()
                }
                Text(CardRewardMath.ruleLine(r))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let bankLine = bankLine(s, rule: r) {
                    Text(bankLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let v = valueLine(units, rule: r) {
                    Text(v.text)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(v.good ? MoneyTone.good.color(pal) : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("照你填的比例估，實際以銀行為準")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        } else {
            setupButton(pal)
        }
    }

    private func unitsValue(_ units: Double, kind: CardRewardKind) -> String {
        if input.masked { return WealthCardText.dots }
        let t = CardRewardMath.unitsText(units)
        return kind == .cashback ? "NT$" + t : t
    }

    /// 「全部」有填銀行的數字：「銀行帳上 60,000 哩（12/1）＋之後估 1,728 哩」
    private func bankLine(_ s: CardSpendSummary, rule r: CardRewardRule) -> String? {
        guard period == .all, let bank = s.bankUnits, let asOf = s.bankAsOf, let after = s.afterBank else { return nil }
        let u = r.rewardKind == .cashback ? "元" : r.unitText
        if input.masked { return "銀行帳上的數字（" + WealthFormat.monthDay(asOf) + "）＋之後估的" }
        return "銀行帳上 " + CardRewardMath.unitsText(bank) + " " + u + "（" + WealthFormat.monthDay(asOf) + "）＋之後估 "
            + CardRewardMath.unitsText(after) + " " + u
    }

    /// 約值多少（填了 1 單位約值多少才有；現金回饋本身就是錢、不寫）。今年、近 12 個月跟年費比
    private func valueLine(_ units: Double, rule r: CardRewardRule) -> (text: String, good: Bool)? {
        guard r.rewardKind != .cashback, let v = r.valuePerUnit, v > 0 else { return nil }
        let worth = units * v
        if input.masked { return ("約值 " + WealthFormat.masked, false) }
        var text = "約值 NT$" + WealthFormat.grouped(worth.rounded(), decimals: 0)
        var good = false
        if period != .all, let fee = input.annualFee {
            if worth >= fee {
                text += "・已經超過年費 " + WealthFormat.grouped(fee.rounded(), decimals: 0) + " ✓"
                good = true
            } else {
                text += "・年費 " + WealthFormat.grouped(fee.rounded(), decimals: 0)
            }
        }
        return (text, good)
    }

    private func setupButton(_ pal: TripBoardPalette) -> some View {
        let kind = CardRewardMath.guessKind(cardName: input.cardName)
        return Button {
            openSheet()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: kind.icon)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(theme.ink(scheme))
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("換算成哩程或紅利")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(pal.ink)
                    Text("填每幾元得 1 哩、1 點（或回饋幾 %），就幫你算這張卡換到多少")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(MoneyPressStyle())
    }

    /// 換算表單（要訂閱：卡片頁擋）
    private func openSheet() {
        actions.present(.rewards(cardId, input), true)
    }
}

// MARK: - 換算表單

/// 設定一張卡怎麼換算（哩程／紅利點數／現金回饋、比例、外幣、不算的分類、約值、跟銀行對）
struct CardRewardSheet: View {
    let cardId: UUID
    let input: CardSpendInput

    @EnvironmentObject var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss

    @State private var kind: CardRewardKind = .miles
    @State private var unit = ""
    @State private var rateText = ""
    @State private var overseasText = ""
    @State private var excluded: Set<String> = []
    @State private var valueText = ""
    @State private var hasBank = false
    @State private var bankText = ""
    @State private var bankAsOf = Date()
    @State private var loaded = false
    @State private var confirmRemove = false

    /// 存著、有在用的那一份（〔不換算了〕的墓碑＝nil）
    private var existing: CardRewardRule? {
        guard let r = lifeStore.cardReward(cardId), r.isActive else { return nil }
        return r
    }

    private var unitShown: String {
        if kind == .cashback { return "元" }
        let u = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        return u.isEmpty ? kind.defaultUnit : u
    }

    var body: some View {
        NavigationStack {
            Form {
                kindSection
                rateSection
                if !input.categories.isEmpty {
                    excludedSection
                }
                if kind != .cashback {
                    valueSection
                }
                bankSection
                if existing != nil {
                    Section {
                        Button("不換算了", role: .destructive) { confirmRemove = true }
                    }
                }
            }
            .navigationTitle("換算回饋")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("儲存") { save() }
                        .bold()
                        .disabled(Self.number(rateText) == nil)
                }
            }
            .onAppear { load() }
            .confirmationDialog("不換算了？", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("不換算了", role: .destructive) {
                    lifeStore.removeCardReward(cardId)
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("累積刷卡照樣看得到，只是不再換算成哩程、點數或回饋。")
            }
        }
    }

    // MARK: 各段

    private var kindSection: some View {
        Section {
            Picker("換算成", selection: $kind) {
                ForEach(CardRewardKind.allCases) { k in
                    Text(k.title).tag(k)
                }
            }
            .pickerStyle(.segmented)
            if kind != .cashback {
                HStack {
                    Text("單位")
                    TextField(kind.defaultUnit, text: $unit)
                        .multilineTextAlignment(.trailing)
                }
            }
        } header: {
            Text("換算成什麼")
        } footer: {
            Text(kind == .miles ? "航空聯名卡多半是哩程；單位可以改成「亞萬哩」這種你看得懂的字。" : "")
        }
    }

    private var rateSection: some View {
        Section {
            numberRow(kind == .cashback ? "一般消費回饋" : "一般消費每 NT$",
                      text: $rateText, placeholder: kind == .cashback ? "1" : "20",
                      suffix: kind == .cashback ? "%" : "得 1 " + unitShown)
            numberRow(kind == .cashback ? "外幣刷卡回饋" : "外幣刷卡每 NT$",
                      text: $overseasText, placeholder: "選填",
                      suffix: kind == .cashback ? "%" : "得 1 " + unitShown)
        } header: {
            Text("怎麼算")
        } footer: {
            Text("照銀行的權益寫。外幣刷卡＝記帳時幣別不是台幣的那幾筆，空白＝跟一般一樣。")
        }
    }

    private var excludedSection: some View {
        Section {
            FlexibleChipWrap(items: input.categories) { c in
                categoryChip(c)
            }
            .padding(.vertical, 4)
        } header: {
            Text("不算回饋的分類")
        } footer: {
            Text("點一下變成不算（例如繳稅、保費多半沒有回饋），再點一下算回來。")
        }
    }

    private func categoryChip(_ c: String) -> some View {
        let off = excluded.contains(c)
        return Button {
            if off { excluded.remove(c) } else { excluded.insert(c) }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: off ? "nosign" : "checkmark")
                    .font(.system(size: 10, weight: .bold))
                Text(c)
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(off ? Color(.tertiarySystemFill) : Color.accentColor.opacity(0.14), in: Capsule())
            .foregroundStyle(off ? Color.secondary : Color.accentColor)
            .strikethrough(off)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(off ? c + "，不算回饋" : c + "，算回饋")
    }

    private var valueSection: some View {
        Section {
            numberRow("1 " + unitShown + " 約值 NT$", text: $valueText, placeholder: "選填", suffix: "")
        } header: {
            Text("約值多少（選填）")
        } footer: {
            Text("填了會換算成台幣；看「今年」「近 12 個月」時會跟年費比。")
        }
    }

    private var bankSection: some View {
        Section {
            Toggle("填銀行帳上的累積", isOn: $hasBank.animation(.easeInOut(duration: 0.2)))
            if hasBank {
                numberRow("累積", text: $bankText, placeholder: "0", suffix: unitShown)
                DatePicker("截至", selection: $bankAsOf, in: ...Date(), displayedComponents: .date)
                if let check = bankCheck {
                    Text(check.text)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if check.canAdjust {
                        Button("照銀行的數字調整比例") { adjust() }
                    }
                }
            }
        } header: {
            Text("跟銀行對一下（選填）")
        } footer: {
            Text("填了之後「全部」用銀行的數字，再加上那天以後估的；比例差很多的話可以照銀行的數字調整。")
        }
    }

    private func numberRow(_ label: String, text: Binding<String>, placeholder: String, suffix: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
            TextField(placeholder, text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
            if !suffix.isEmpty {
                Text(suffix)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
    }

    // MARK: 算

    /// 照表單現在的樣子組一份（還沒存）
    private var draft: CardRewardRule {
        let base = lifeStore.cardReward(cardId)
        // 這張卡沒刷過、但以前選過不算的分類照留（例如另一台記的）
        let known: [String] = input.categories.filter { excluded.contains($0) }
        let others: [String] = excluded.filter { !input.categories.contains($0) }.sorted()
        return CardRewardRule(id: cardId, kind: kind.rawValue,
                              unit: kind == .cashback ? "" : unit.trimmingCharacters(in: .whitespacesAndNewlines),
                              rate: Self.number(rateText), overseasRate: Self.number(overseasText),
                              excluded: known + others,
                              valuePerUnit: kind == .cashback ? nil : Self.number(valueText),
                              bankUnits: hasBank ? Self.number(bankText) : nil,
                              bankAsOf: hasBank ? WealthCal.day(bankAsOf) : nil,
                              updatedAt: base?.updatedAt, extra: base?.extra)
    }

    /// 「App 照上面的比例估到那天是 X 哩，比銀行少 3.2%」（銀行的數字、比例都填了才有）
    private var bankCheck: (text: String, canAdjust: Bool)? {
        let d = draft
        guard d.isActive, let bank = d.bankUnits else { return nil }
        let s = CardRewardMath.summary(input: input, rule: d, period: .all, today: Date())
        guard let est = s.estimateAtBank else { return nil }
        let u = unitShown
        let estText = input.masked ? WealthCardText.dots : CardRewardMath.unitsText(est)
        var text = "照上面的比例估到那天是 " + estText + " " + u
        var canAdjust = false
        if let diff = CardRewardMath.bankDiffPercent(estimate: est, bank: bank) {
            if Swift.abs(diff) < 0.5 {
                text += "，跟銀行差不多 ✓"
            } else {
                text += "，比銀行" + (diff > 0 ? "多 " : "少 ") + String(format: "%.1f", Swift.abs(diff)) + "%"
                canAdjust = est > 0.5
            }
        }
        return (text, canAdjust)
    }

    private func adjust() {
        let d = draft
        guard let bank = d.bankUnits else { return }
        let s = CardRewardMath.summary(input: input, rule: d, period: .all, today: Date())
        guard let est = s.estimateAtBank, let n = CardRewardMath.adjusted(d, estimate: est, bank: bank) else { return }
        if let r = n.rate { rateText = CardRewardMath.rateText(r) }
        if let o = n.overseasRate { overseasText = CardRewardMath.rateText(o) }
    }

    /// 打的數字（逗號、空白拿掉；不是數字、負的＝nil）
    static func number(_ text: String) -> Double? {
        let t = text.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let v = Double(t), v.isFinite, v > 0 else { return nil }
        return v
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let r = existing, let k = r.rewardKind else {
            kind = CardRewardMath.guessKind(cardName: input.cardName)
            return
        }
        kind = k
        unit = r.unit
        rateText = r.rate.map { CardRewardMath.rateText($0) } ?? ""
        overseasText = r.overseasRate.map { CardRewardMath.rateText($0) } ?? ""
        excluded = Set(r.excluded)
        valueText = r.valuePerUnit.map { CardRewardMath.rateText($0) } ?? ""
        if let b = r.bankUnits, let at = r.bankAsOf {
            hasBank = true
            bankText = CardRewardMath.rateText(b)
            bankAsOf = at
        }
    }

    private func save() {
        let d = draft
        guard d.isActive else { return }
        lifeStore.saveCardReward(d)
        dismiss()
    }
}
