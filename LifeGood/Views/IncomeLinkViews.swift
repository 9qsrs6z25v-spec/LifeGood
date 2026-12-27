import SwiftUI

// MARK: - [v25.703] 房子、車子卡片頁的「收入」（資料在 Models/IncomeLinks.swift）
//
// • 房子：帳本下面；車子：帳本下面。列出連到這一間／這一台的收入（新到舊），最上面一列合計（單次合計、每月約多少）。
// • 點一列＝打開那筆收入（AddIncomeView(editing:)，可以改關聯、加照片）；標題右邊〔＋〕、沒有收入時那一列＝〔記一筆收入〕，
//   先帶好連到這一間／這一台（AddIncomeView(presetRealEstateId:／presetVehicleId:)）。記收入不擋訂閱（同收入頁）。
// • 兩個彈出頁都 .appStores()。

struct LinkedIncomeSection: View {
    enum Target: Equatable {
        case realEstate(UUID)
        case vehicle(UUID)
    }

    let target: Target

    @EnvironmentObject var expenseStore: ExpenseStore
    @EnvironmentObject var lifeStore: LifeStore
    @State private var editingIncome: Income?
    @State private var adding = false

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "zh_TW")
        f.dateFormat = "yyyy/M/d"
        return f
    }()

    /// 連到這一間／這一台的收入（新到舊）
    private var incomes: [Income] {
        let ids: Set<UUID>
        switch target {
        case .realEstate(let id): ids = lifeStore.incomeIds(linkedToRealEstate: id)
        case .vehicle(let id): ids = lifeStore.incomeIds(linkedToVehicle: id)
        }
        guard !ids.isEmpty else { return [] }
        return expenseStore.incomes.filter { ids.contains($0.id) }.sorted { $0.date > $1.date }
    }

    var body: some View {
        let list = incomes
        VStack(alignment: .leading, spacing: 10) {
            FinanceCardHeader(title: "收入", trailing: list.isEmpty ? nil : "\(list.count) 筆",
                              addLabel: "記一筆收入", onAdd: { adding = true })
            if list.isEmpty {
                emptyRow
            } else {
                VStack(spacing: 0) {
                    summaryRow(IncomeLinkTotals.make(list, today: Date()))
                    ForEach(list) { inc in
                        Divider().padding(.leading, 62)
                        row(inc)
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
    }

    private var addView: AddIncomeView {
        switch target {
        case .realEstate(let id): return AddIncomeView(editing: nil, presetRealEstateId: id)
        case .vehicle(let id): return AddIncomeView(editing: nil, presetVehicleId: id)
        }
    }

    private var hint: String {
        switch target {
        case .realEstate: return "例如房租、押金、賣房的錢；收據、合約可以拍照放在那一筆"
        case .vehicle: return "例如賣車、出租車位、保險理賠；單據可以拍照放在那一筆"
        }
    }

    private var emptyRow: some View {
        Button {
            adding = true
        } label: {
            VStack(spacing: 4) {
                Text("＋ 記一筆收入")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.green)
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .padding(.vertical, 8)
            .padding(.horizontal, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(MoneyPressStyle())
        .modifier(FinanceCardChrome())
    }

    /// 「單次合計 NT$120,000（3 筆）」「每月約 NT$25,000（還在收的 1 筆）」
    private func summaryRow(_ t: IncomeLinkTotals) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if t.onceCount > 0 {
                summaryLine("單次合計", value: Self.money(t.onceTotal), note: "\(t.onceCount) 筆")
            }
            if t.recurringCount > 0 {
                summaryLine("每月約", value: Self.money(t.monthly), note: "還在收的 \(t.recurringCount) 筆")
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

    private func summaryLine(_ label: String, value: String, note: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Color.green)
            Text("（" + note + "）")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }

    private func row(_ inc: Income) -> some View {
        let color = Color(inc.category.color)
        let photos: Int = lifeStore.incomeLink(inc.id)?.photoFileNames.count ?? 0
        return Button {
            editingIncome = inc
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(color.opacity(0.15))
                        .frame(width: 36, height: 36)
                    Image(systemName: inc.category.icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(color)
                }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(inc.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(detail(inc))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(amountText(inc))
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.green)
                    if photos > 0 {
                        Label("\(photos)", systemImage: "photo")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("\(photos) 張照片")
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(MoneyPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("打開這筆收入")
    }

    /// 「投資・每月・2026/1/5 起」「投資・單次・2026/12/1」「每月・2025/3/1 起・到 2026/2/28」
    private func detail(_ inc: Income) -> String {
        var parts: [String] = [inc.category.rawValue]
        let d = Self.dateFmt.string(from: inc.date)
        switch inc.period {
        case .once:
            parts.append("單次")
            parts.append(d)
        case .monthly, .yearly:
            parts.append(inc.period.rawValue)
            var span = d + " 起"
            if let end = inc.endDate { span += "・到 " + Self.dateFmt.string(from: end) }
            parts.append(span)
        }
        return parts.joined(separator: "・")
    }

    private func amountText(_ inc: Income) -> String {
        let base = "+" + WealthFormat.grouped(inc.amount.rounded(), decimals: 0)
        switch inc.period {
        case .once: return base
        case .monthly: return base + "／月"
        case .yearly: return base + "／年"
        }
    }

    private static func money(_ v: Double) -> String {
        "NT$" + WealthFormat.grouped(v.rounded(), decimals: 0)
    }
}
