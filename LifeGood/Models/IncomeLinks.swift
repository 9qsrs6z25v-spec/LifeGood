import Foundation

// MARK: - [v25.703] 收入關聯房子、車子＋照片
//
// 使用者 12/27：收入有時候也要關聯房子或車子（房租、押金、賣房、賣車、出租車位…），而且要能加照片（收據、合約、匯款單）。
//
// • 存法照 v25.643 機台停用、v25.702 信用卡換算：Income 一個欄位都沒加——Income 的解碼沒有收「不認得的欄位」，
//   還沒更新的 iPhone／iPad 存一次記帳就會把新欄位洗掉；另外存一個同步鍵 life_income_links_v1（最上層是陣列，
//   一筆收入一筆，id＝Income.id），它不認得、不會碰。財富帳本也是 LifeStore 存「照收入 id 記的東西」（金額歷史），同一招。
//   照 id＋updatedAt 合併（iCloud 增量、第一次同步〔合併〕、備份合併匯入共用 CompetencyCoding.mergeList）。
//   拿掉關聯、刪掉收入不拿掉那一筆，改成空的＋新的 updatedAt：另一台還沒同步的舊那份才不會把它長回來。
//   每一筆的 extra 收以後版本多加的欄位，這台存一次不會洗掉。
// • 照片檔放在記帳照片的資料夾（ExpensePhotos，檔名「收入id_照片id.jpg」；Expense.savePhoto／deletePhoto／photoURL）：
//   iCloud 照片同步、完整備份、一鍵壓縮本來就涵蓋那個資料夾；那個資料夾沒有「沒人引用就刪」的清理，收入的照片不會被當成孤兒。
// • 房子、車子的卡片頁多一區「收入」（IncomeLinkViews.swift）：連到這一間／這一台的收入、單次合計、每月約多少；點了打開那筆收入，
//   〔＋ 記一筆收入〕先帶好這一間／這一台。
// • 隱私：這裡的字只在 App 內頁；通知、小工具、手錶、鎖定畫面、靈動島、App Group 一個字都沒加。
//
// 要退回這一件：刪這個檔案、Views/IncomeLinkViews.swift（兩個的 pbx 也要拿掉），以及 LifeStore、CloudSyncManager、UnifiedExport、
// AddIncomeView、IncomeView、RealEstateDetailView、VehicleDetailView 裡標 [v25.703] 的那幾行。

/// 一筆收入的關聯和照片（id＝Income.id）
struct IncomeLink: Codable, Equatable, Identifiable {
    static let syncKey = "life_income_links_v1"

    let id: UUID
    /// 連到哪一間房子（RealEstate.id）
    var realEstateId: UUID?
    /// 連到哪一台車（Vehicle.id）
    var vehicleId: UUID?
    /// 照片、PDF 的檔名（ExpensePhotos 資料夾）
    var photoFileNames: [String]
    /// 寫入一律填；讀到 nil 當 distantPast
    var updatedAt: Date?
    /// 以後的版本多加的欄位原樣留著、原樣寫回
    var extra: [String: JSONValue]?

    init(id: UUID, realEstateId: UUID? = nil, vehicleId: UUID? = nil, photoFileNames: [String] = [],
         updatedAt: Date? = nil, extra: [String: JSONValue]? = nil) {
        self.id = id
        self.realEstateId = realEstateId
        self.vehicleId = vehicleId
        self.photoFileNames = photoFileNames
        self.updatedAt = updatedAt
        self.extra = extra
    }

    /// 什麼都沒有（沒關聯、沒照片）
    var isEmpty: Bool { realEstateId == nil && vehicleId == nil && photoFileNames.isEmpty }
}

extension IncomeLink {
    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, realEstateId, vehicleId, photoFileNames, updatedAt
    }
    static let knownKeys: Set<String> = Set(CodingKeys.allCases.map { $0.rawValue })

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)          // 解不開＝這一筆丟掉（lossyDecodeArray 逐筆）
        realEstateId = try? c.decodeIfPresent(UUID.self, forKey: .realEstateId)
        vehicleId = try? c.decodeIfPresent(UUID.self, forKey: .vehicleId)
        photoFileNames = (try? c.decodeIfPresent([String].self, forKey: .photoFileNames)) ?? []
        updatedAt = try? c.decodeIfPresent(Date.self, forKey: .updatedAt)
        extra = CompetencyCoding.readExtra(decoder, known: Self.knownKeys)
    }

    func encode(to encoder: Encoder) throws {
        try CompetencyCoding.writeExtra(extra, encoder, known: Self.knownKeys)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(realEstateId, forKey: .realEstateId)
        try c.encodeIfPresent(vehicleId, forKey: .vehicleId)
        try c.encode(photoFileNames, forKey: .photoFileNames)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
    }

    /// 照 id 合併：同一筆取 updatedAt 新的（一樣新留 mine；拿掉關聯、刪掉收入的空那份比舊的新就贏）；只有一邊有就留著
    static func merged(_ mine: [IncomeLink], _ other: [IncomeLink]) -> [IncomeLink] {
        CompetencyCoding.mergeList(mine, other, key: { $0.id }, stamp: { $0.updatedAt ?? .distantPast }) ?? []
    }
}

/// 收入表單「關聯房子或車子」選的那一個
enum IncomeLinkTarget: Hashable {
    case none
    case realEstate(UUID)
    case vehicle(UUID)

    var realEstateId: UUID? {
        if case .realEstate(let id) = self { return id }
        return nil
    }

    var vehicleId: UUID? {
        if case .vehicle(let id) = self { return id }
        return nil
    }

    /// 存著的那一筆 → 選單上的那一格（兩個都有時房子優先；表單只給選一個）
    static func of(_ link: IncomeLink?) -> IncomeLinkTarget {
        if let r = link?.realEstateId { return .realEstate(r) }
        if let v = link?.vehicleId { return .vehicle(v) }
        return .none
    }
}

/// 房子、車子卡片頁「收入」那一區的數字（純函式）
struct IncomeLinkTotals: Equatable {
    /// 單次的合計（到今天為止；日期還沒到的也算進「之後」）
    var onceTotal: Double = 0
    var onceCount: Int = 0
    /// 週期性、還在收的：換算每月（每年的 ÷ 12）
    var monthly: Double = 0
    var recurringCount: Int = 0

    static func make(_ incomes: [Income], today: Date) -> IncomeLinkTotals {
        var t = IncomeLinkTotals()
        let day = Calendar.current.startOfDay(for: today)
        for i in incomes {
            switch i.period {
            case .once:
                t.onceTotal += i.amount
                t.onceCount += 1
            case .monthly, .yearly:
                if let end = i.endDate, Calendar.current.startOfDay(for: end) < day { continue }
                t.monthly += i.period == .monthly ? i.amount : i.amount / 12
                t.recurringCount += 1
            }
        }
        return t
    }
}

// MARK: - 讀、寫（LifeStore 的 incomeLinks；存檔、同步走 LifeStore 本來的那一條）

extension LifeStore {
    /// 這筆收入的關聯和照片（空的那份也回）
    func incomeLink(_ incomeId: UUID) -> IncomeLink? {
        incomeLinks.last(where: { $0.id == incomeId })
    }

    /// 連到這一間房子的收入 id
    func incomeIds(linkedToRealEstate id: UUID) -> Set<UUID> {
        Set(incomeLinks.filter { $0.realEstateId == id }.map { $0.id })
    }

    /// 連到這一台車的收入 id
    func incomeIds(linkedToVehicle id: UUID) -> Set<UUID> {
        Set(incomeLinks.filter { $0.vehicleId == id }.map { $0.id })
    }

    /// 存一筆收入的關聯和照片（收入表單〔新增〕〔儲存〕）。跟存著的一樣就不寫、不推同步；沒存過又是空的也不寫
    func setIncomeLink(_ incomeId: UUID, target: IncomeLinkTarget, photos: [String], now: Date = Date()) {
        var list: [IncomeLink] = incomeLinks
        if let i = list.lastIndex(where: { $0.id == incomeId }) {
            let cur = list[i]
            if cur.realEstateId == target.realEstateId && cur.vehicleId == target.vehicleId
                && cur.photoFileNames == photos { return }
            list[i].realEstateId = target.realEstateId
            list[i].vehicleId = target.vehicleId
            list[i].photoFileNames = photos
            list[i].updatedAt = now
        } else {
            let link = IncomeLink(id: incomeId, realEstateId: target.realEstateId, vehicleId: target.vehicleId,
                                  photoFileNames: photos, updatedAt: now)
            if link.isEmpty { return }
            list.append(link)
        }
        incomeLinks = list
    }

    /// 刪掉一筆收入時：照片檔一起刪（本機和 iCloud），那一筆改成空的（新的 updatedAt：另一台的舊那份同步過來不會長回來）
    func forgetIncome(_ incomeId: UUID, now: Date = Date()) {
        guard let i = incomeLinks.lastIndex(where: { $0.id == incomeId }) else { return }
        let photos = incomeLinks[i].photoFileNames
        if incomeLinks[i].isEmpty { return }
        for name in photos { Expense.deletePhoto(name) }
        var list: [IncomeLink] = incomeLinks
        list[i].realEstateId = nil
        list[i].vehicleId = nil
        list[i].photoFileNames = []
        list[i].updatedAt = now
        incomeLinks = list
    }
}
