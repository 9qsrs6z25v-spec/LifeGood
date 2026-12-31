import SwiftUI

// MARK: - [v25.703] 房子、車子卡片頁的「收入」（資料在 Models/IncomeLinks.swift）
//
// • 房子、車子都放在「我的帳本」下面。列出連到這一間／這一台的收入（新到舊），最上面一列合計（單次合計、每月約多少）。
//   賣掉的房子：售出時 App 自己記的那筆「售出 X（獲利）」（RealEstate.saleLinkedIncomeId）也列進來，不用再連一次。
// • 一列用帳本同一個樣子（FinanceLedgerRow：日期塊、圓圈字、標題、小字、金額），有照片多一個小標籤；點一列＝打開那筆收入
//  （AddIncomeView(editing:)，可以改關聯、加照片）。
// • 沒有收入：一行〔＋ 記一筆收入（房租、押金、賣房）〕（同「照片」那一區沒有東西時的樣子）；有收入：標題右邊〔＋〕。
//   都會先帶好連到這一間／這一台。記收入不擋訂閱（同收入頁）。兩個彈出頁都 .appStores()。
// • 顏色照 App 的色系（金額用 MoneyTone.good、圓圈用收入分類色），金額照 MoneyFormat.short（「NT$2.5萬」）。

extension IncomeCategory {
    /// 收入分類的顏色（同收入表單上面那張卡；Assets 裡沒有 SalaryColor 那幾個，不能用 Color(color)；審查 12/27）
    var linkAccent: Color {
        switch self {
        case .salary:     return Color(red: 0.16, green: 0.74, blue: 0.50)
        case .bonus:      return Color(red: 1.00, green: 0.72, blue: 0.18)
        case .gift:       return Color(red: 1.00, green: 0.35, blue: 0.55)
        case .luck:       return Color(red: 0.68, green: 0.40, blue: 1.00)
        case .investment: return Color(red: 0.27, green: 0.67, blue: 0.99)
        }
    }
}

struct LinkedIncomeSection: View {
    enum Target: Equatable {
        case realEstate(UUID)
        case vehicle(UUID)
    }

    let target: Target

    @EnvironmentObject var expenseStore: ExpenseStore
    @EnvironmentObject var lifeStore: LifeStore
    @EnvironmentObject var financeStore: FinanceStore
    @Environment(\.colorScheme) private var scheme
    @State private var editingIncome: Income?
    @State private var adding = false
    @State private var viewer: CutePhotoDraft?

    /// 連到這一間／這一台的收入（新到舊）；賣掉的房子多算售出時記的那一筆
    private var incomes: [Income] {
        var ids: Set<UUID>
        switch target {
        case .realEstate(let id):
            ids = lifeStore.incomeIds(linkedToRealEstate: id)
            if let sale = financeStore.realEstates.first(where: { $0.id == id })?.saleLinkedIncomeId { ids.insert(sale) }
        case .vehicle(let id):
            ids = lifeStore.incomeIds(linkedToVehicle: id)
        }
        guard !ids.isEmpty else { return [] }
        return expenseStore.incomes.filter { ids.contains($0.id) }.sorted { $0.date > $1.date }
    }

    private var isSold: Bool {
        switch target {
        case .realEstate(let id): return financeStore.realEstates.first(where: { $0.id == id })?.isSold ?? false
        case .vehicle(let id): return financeStore.vehicles.first(where: { $0.id == id })?.soldDate != nil
        }
    }

    var body: some View {
        let list = incomes
        let pal = TripBoardPalette(scheme)
        VStack(alignment: .leading, spacing: 10) {
            FinanceCardHeader(title: "收入", trailing: list.isEmpty ? nil : "\(list.count) 筆",
                              addLabel: "記一筆收入", onAdd: list.isEmpty ? nil : { adding = true })
            if list.isEmpty {
                emptyRow(pal)
            } else {
                VStack(spacing: 0) {
                    if list.count > 1 {
                        summaryRow(IncomeLinkTotals.make(list, today: Date()), pal: pal)
                        Divider().padding(.leading, 14)
                    }
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, inc in
                        if i > 0 { Divider().padding(.leading, 76) }
                        row(inc, pal: pal)
                    }
                }
                .modifier(FinanceCardChrome())
            }
        }
        .sheet(item: $editingIncome) { inc in
            AddIncomeView(editing: inc).appStores()
        }
        .sheet(isPresented: $adding) {
            addView.appStores()
        }
        .sheet(item: $viewer) { d in
            CutePhotoViewer(draft: d)
        }
    }

    private var addView: AddIncomeView {
        switch target {
        case .realEstate(let id): return AddIncomeView(editing: nil, presetRealEstateId: id)
        case .vehicle(let id): return AddIncomeView(editing: nil, presetVehicleId: id)
        }
    }

    private var emptyText: String {
        switch target {
        case .realEstate: return isSold ? "＋ 記一筆收入（押金退回、尾款）" : "＋ 記一筆收入（房租、押金、賣房）"
        case .vehicle: return isSold ? "＋ 記一筆收入（賣車的錢、尾款）" : "＋ 記一筆收入（賣車、出租車位、保險理賠）"
        }
    }

    private func emptyRow(_ pal: TripBoardPalette) -> some View {
        Button {
            adding = true
        } label: {
            HStack(spacing: 8) {
                Text(emptyText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(pal.hint)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(MoneyPressStyle())
        .modifier(FinanceCardChrome())
    }

    /// 「單次合計 NT$12萬（3 筆）」「每月約 NT$2.5萬（還在收的 1 筆）」（兩筆以上才有；一筆就看那一列）
    private func summaryRow(_ t: IncomeLinkTotals, pal: TripBoardPalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if t.onceCount > 0 {
                summaryLine("單次合計", value: MoneyFormat.short(t.onceTotal), note: "\(t.onceCount) 筆", pal: pal)
            }
            if t.recurringCount > 0 {
                summaryLine("每月約", value: MoneyFormat.short(t.monthly), note: "還在收的 \(t.recurringCount) 筆", pal: pal)
            }
            if t.onceCount == 0 && t.recurringCount == 0 {
                Text("週期性的收入都已經結束了")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private func summaryLine(_ label: String, value: String, note: String, pal: TripBoardPalette) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                summaryLabel(label)
                summaryValue(value, pal: pal)
                summaryNote(note)
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    summaryLabel(label)
                    summaryValue(value, pal: pal)
                }
                summaryNote(note)
            }
        }
    }

    private func summaryLabel(_ t: String) -> some View {
        Text(t).font(.subheadline).foregroundStyle(.secondary)
    }

    private func summaryValue(_ t: String, pal: TripBoardPalette) -> some View {
        Text(t)
            .font(.system(.title3, design: .rounded).weight(.bold))
            .monospacedDigit()
            .foregroundStyle(MoneyTone.good.color(pal))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private func summaryNote(_ t: String) -> some View {
        Text("（" + t + "）").font(.caption).foregroundStyle(.secondary)
    }

    private func row(_ inc: Income, pal: TripBoardPalette) -> some View {
        let photos: [String] = lifeStore.incomeLink(inc.id)?.photoFileNames ?? []
        let ended: Bool = isEnded(inc)
        return HStack(spacing: 0) {
            Button {
                editingIncome = inc
            } label: {
                FinanceLedgerRow(dayText: HouseCardFormat.day(inc.date), monthText: HouseCardFormat.ym(inc.date),
                                 glyph: String(inc.category.rawValue.prefix(1)), markColor: inc.category.linkAccent,
                                 title: inc.title, detail: detail(inc), amountText: amountText(inc),
                                 accessibilityText: spoken(inc, photos: photos.count))
                    .opacity(ended ? 0.55 : 1)
                    .contentShape(Rectangle())
            }
            .buttonStyle(MoneyPressStyle())
            .accessibilityHint("打開這筆收入")
            if !photos.isEmpty {
                // 照片數：點了看照片（同帳本那一列的收據小鈕）
                Button {
                    viewer = CutePhotoDraft(urls: photos.map { Expense.photoURL(for: $0) }, title: inc.title,
                                            note: "", date: inc.date, kind: .expense)
                } label: {
                    FinancePhotoBadge(count: photos.count, pal: pal)
                        .padding(.trailing, 14)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(MoneyPressStyle())
                .accessibilityLabel("看照片，\(photos.count) 張")
            }
        }
    }

    /// 週期性的收入已經結束（結束日過了）：那一列淡一點
    private func isEnded(_ inc: Income) -> Bool {
        guard inc.period != .once, let end = inc.endDate else { return false }
        return Calendar.current.startOfDay(for: end) < Calendar.current.startOfDay(for: Date())
    }

    /// 「單次」「每月・到 2026/2/28」「每年」（分類在圓圈裡）
    private func detail(_ inc: Income) -> String {
        switch inc.period {
        case .once:
            return inc.category.rawValue + "・單次"
        case .monthly, .yearly:
            var s = inc.category.rawValue + "・" + inc.period.rawValue
            if let end = inc.endDate { s += "・到 " + HouseCardFormat.ymd(end) }
            return s
        }
    }

    private func amountText(_ inc: Income) -> String {
        let base = "+" + MoneyFormat.short(inc.amount)
        switch inc.period {
        case .once: return base
        case .monthly: return base + "／月"
        case .yearly: return base + "／年"
        }
    }

    /// VoiceOver：「房租，每月 2.5 萬元，2026 年 1 月 5 日起，3 張照片」
    private func spoken(_ inc: Income, photos: Int) -> String {
        let c = HouseCardFormat.calendar.dateComponents([.year, .month, .day], from: inc.date)
        let day = "\(c.year ?? 0) 年 \(c.month ?? 0) 月 \(c.day ?? 0) 日"
        var parts: [String] = [inc.title]
        switch inc.period {
        case .once: parts.append(WealthPageText.spoken(inc.amount)); parts.append(day)
        case .monthly: parts.append("每月 " + WealthPageText.spoken(inc.amount)); parts.append(day + "起")
        case .yearly: parts.append("每年 " + WealthPageText.spoken(inc.amount)); parts.append(day + "起")
        }
        if isEnded(inc) { parts.append("已經結束") }
        if photos > 0 { parts.append("\(photos) 張照片") }
        return parts.joined(separator: "，")
    }
}
