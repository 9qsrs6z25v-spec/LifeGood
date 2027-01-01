import SwiftUI
import CoreLocation

// MARK: - [v25.711] 記帳：附近去過的店
//
// 使用者 1/1：打開記帳時，優先建議 500 公尺內去過的店。新增支出（變動）頁一打開，最上面就列出來，近的排前面，
// 不用先點名稱欄或打字；點一下帶入店名、地址（含座標）和分類，只剩金額要填。附近沒有去過的店，這一段不出現，原本的搜尋照舊。
//
// • 從哪裡找：以前記過帳、有座標的變動支出（沒有座標的舊紀錄不列；股票沒有地點不列）。
//   汽車、房地產的店名在 placeName（名稱欄被「車名-分類」「項目 N：房名-類別」佔著），其餘分類在 title（同 AddExpenseView.computePastSuggestions）。
// • 同一家店合併：店名一樣（不分大小寫）、座標在 80 公尺內；連鎖店不同分店照樣分開列。代表那一筆用最近一次去的（地址、座標、分類照它）。
// • 排法：近的在前；一樣近去過多的在前。最多 15 家，先列 4 家，其餘按〔再顯示〕。
// • 位置：LocationProvider.shared.lastLocation。太舊（10 分鐘以上）、太不準（誤差 300 公尺以上）不用，等新的位置到了再算；
//   位置比畫面晚到也會重算（NearbyPlacesTracker 收 lastLocation）。移動不到 25 公尺不重算。
// • 隱私：只在這台手機上比對距離，位置、店家都不送到任何地方；不存東西。
//
// 要退回這一件：刪這個檔（project.pbxproj 的 A01A/A01B000001001714 四行），AddExpenseView 標 [v25.711] 的幾處

/// 附近一家去過的店
struct NearbyVisitedPlace: Identifiable, Equatable {
    let id: String
    /// 店名（帶進名稱欄或地點列的字）
    let name: String
    /// 最近那一筆的名稱（汽車、房地產：名稱欄另外一欄，沒自動命名時帶它）
    let title: String
    let address: String?
    let latitude: Double
    let longitude: Double
    /// 離現在的位置多遠（公尺）
    let distance: CLLocationDistance
    /// 去過幾次（記過幾筆）
    let visits: Int
    /// 最近一次
    let lastDate: Date
    let category: VariableCategory
    let vehicleCategory: VehicleVariableCategory?
    let realEstateCategory: RealEstateExpenseCategory?
    let vehicleId: UUID?
    let realEstateId: UUID?
}

enum NearbyVisitedPlaces {
    /// 多近算附近
    static let radius: CLLocationDistance = 500
    /// 同名、這麼近算同一家
    static let sameStoreRadius: CLLocationDistance = 80
    /// 位置多舊就不用
    static let maxAge: TimeInterval = 10 * 60
    /// 位置誤差多大就不用
    static let maxAccuracy: CLLocationAccuracy = 300
    /// 最多列幾家
    static let limit = 15

    /// 這個位置夠新、夠準
    static func usable(_ loc: CLLocation, now: Date = Date()) -> Bool {
        loc.horizontalAccuracy >= 0 && loc.horizontalAccuracy <= maxAccuracy
            && now.timeIntervalSince(loc.timestamp) <= maxAge
    }

    /// 店名：汽車、房地產在 placeName，其餘分類在 title
    static func storeName(_ e: Expense) -> String {
        let raw: String = (e.variableCategory == .vehicle || e.variableCategory == .realEstate) ? (e.placeName ?? "") : e.title
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private struct Hit {
        let expense: Expense
        let name: String
        let key: String
        let location: CLLocation
        let distance: CLLocationDistance
    }

    private struct Group {
        var rep: Hit
        var count: Int
    }

    static func find(expenses: [Expense], near here: CLLocation) -> [NearbyVisitedPlace] {
        // 先用經緯度框掉遠的（不用每一筆都算距離）；500 公尺約 0.0045 度緯度
        let lat0 = here.coordinate.latitude
        let lon0 = here.coordinate.longitude
        let dLat = radius / 111_000 * 1.2
        let cosLat = max(0.01, cos(lat0 * .pi / 180))
        let dLon = dLat / cosLat

        var hits: [Hit] = []
        for e in expenses where e.expenseType == .variable {
            guard let cat = e.variableCategory, cat != .stock,
                  let la = e.placeLatitude, let lo = e.placeLongitude,
                  abs(la - lat0) <= dLat, abs(lo - lon0) <= dLon else { continue }
            let name = storeName(e)
            guard !name.isEmpty else { continue }
            let loc = CLLocation(latitude: la, longitude: lo)
            let d = here.distance(from: loc)
            guard d <= radius else { continue }
            hits.append(Hit(expense: e, name: name, key: name.lowercased(), location: loc, distance: d))
        }
        guard !hits.isEmpty else { return [] }

        // 同一家店合併（新的先看：代表那一筆就是最近一次去的）
        hits.sort { $0.expense.date > $1.expense.date }
        var groups: [Group] = []
        for h in hits {
            if let i = groups.firstIndex(where: {
                $0.rep.key == h.key && $0.rep.location.distance(from: h.location) <= sameStoreRadius
            }) {
                groups[i].count += 1
            } else {
                groups.append(Group(rep: h, count: 1))
            }
        }

        let sorted = groups.sorted { a, b in
            // 差不到 10 公尺算一樣近（定位本來就有誤差），去過多的在前
            if abs(a.rep.distance - b.rep.distance) >= 10 { return a.rep.distance < b.rep.distance }
            if a.count != b.count { return a.count > b.count }
            return a.rep.expense.date > b.rep.expense.date
        }
        return sorted.prefix(limit).map { g in
            let e = g.rep.expense
            return NearbyVisitedPlace(
                id: "\(g.rep.key)|\(e.id.uuidString)",
                name: g.rep.name,
                title: e.title.trimmingCharacters(in: .whitespacesAndNewlines),
                address: e.placeAddress,
                latitude: g.rep.location.coordinate.latitude,
                longitude: g.rep.location.coordinate.longitude,
                distance: g.rep.distance,
                visits: g.count,
                lastDate: e.date,
                category: e.variableCategory ?? .other,
                vehicleCategory: e.vehicleExpenseCategory,
                realEstateCategory: e.realEstateExpenseCategory,
                vehicleId: e.linkedVehicleId,
                realEstateId: e.linkedRealEstateId)
        }
    }

    /// 「約 120 公尺」（20 公尺內寫「20 公尺內」）
    static func distanceText(_ d: CLLocationDistance) -> String {
        if d < 20 { return "20 公尺內" }
        return "約 \(Int((d / 10).rounded()) * 10) 公尺"
    }

    private static let mdFmt: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "M/d"
        return f
    }()
    private static let ymdFmt: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "yyyy/M/d"
        return f
    }()

    /// 「上次 12/20」；不是今年的寫年份
    static func lastText(_ d: Date) -> String {
        let cal = Calendar(identifier: .gregorian)
        let sameYear = cal.component(.year, from: d) == cal.component(.year, from: Date())
        return "上次 " + (sameYear ? mdFmt.string(from: d) : ymdFmt.string(from: d))
    }
}

// MARK: - 位置到了就算（掛在記帳表單上）

/// 表單出現時、位置更新時算一次附近去過的店（移動不到 25 公尺不重算）。打字、改金額都不會重算
struct NearbyPlacesTracker: ViewModifier {
    let enabled: Bool
    let expenses: [Expense]
    @Binding var places: [NearbyVisitedPlace]
    @State private var computedAt: CLLocation?

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard enabled else { return }
                LocationProvider.shared.requestIfNeeded()
                refresh(LocationProvider.shared.lastLocation)
            }
            .onReceive(LocationProvider.shared.$lastLocation) { loc in
                guard enabled else { return }
                refresh(loc)
            }
    }

    private func refresh(_ loc: CLLocation?) {
        guard let loc, NearbyVisitedPlaces.usable(loc) else { return }
        if let prev = computedAt, prev.distance(from: loc) < 25 { return }
        computedAt = loc
        places = NearbyVisitedPlaces.find(expenses: expenses, near: loc)
    }
}

// MARK: - 表單最上面那一段

struct NearbyVisitedSection: View {
    let places: [NearbyVisitedPlace]
    let onPick: (NearbyVisitedPlace) -> Void

    @State private var showAll = false
    /// 先列幾家
    private static let firstCount = 4

    var body: some View {
        let shown = showAll ? places : Array(places.prefix(Self.firstCount))
        let more = places.count - Self.firstCount
        Section {
            ForEach(shown) { p in
                Button {
                    onPick(p)
                } label: {
                    NearbyVisitedRow(place: p)
                }
                .buttonStyle(.plain)
            }
            if more > 0 {
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showAll.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: showAll ? "chevron.up.circle.fill" : "chevron.down.circle.fill")
                            .accessibilityHidden(true)
                        Text(showAll ? "收起來" : "再顯示 \(more) 家")
                            .font(.subheadline.weight(.medium))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.blue)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            HStack(spacing: 6) {
                Image(systemName: "location.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.blue)
                    .accessibilityHidden(true)
                Text("附近去過的店")
            }
        } footer: {
            Text("500 公尺內以前記過帳的店，近的在前；點一下帶入店名、地址和分類，再填金額就好。")
        }
    }
}

struct NearbyVisitedRow: View {
    let place: NearbyVisitedPlace
    @Environment(\.dynamicTypeSize) private var typeSize

    private var detail: String {
        var parts: [String] = [NearbyVisitedPlaces.distanceText(place.distance), place.category.rawValue]
        if place.visits > 1 { parts.append("去過 \(place.visits) 次") }
        parts.append(NearbyVisitedPlaces.lastText(place.lastDate))
        return parts.joined(separator: "・")
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(place.category.accentColor.opacity(0.15))
                    .frame(width: 32, height: 32)
                Image(systemName: place.category.icon)
                    .foregroundStyle(place.category.accentColor)
                    .font(.callout)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                MarqueeText(place.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                if let a = place.address?.trimmingCharacters(in: .whitespacesAndNewlines), !a.isEmpty {
                    Text(a)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "plus.circle.fill")
                .foregroundStyle(.green)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("帶入店名、地址和分類")
    }
}
