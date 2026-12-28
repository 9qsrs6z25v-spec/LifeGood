import Foundation

// MARK: - [v25.705] 員工 One on One
//
// 使用者 12/28：每年要跟每位部屬 One on One。我的行事曆右上〔部屬〕選單在〔我的績效互評〕下面多一個〔員工 One on One〕：
// 選年度，看目前手下每位談過了沒，按〔＋〕記這次的談話內容和結果；部屬卡片右上「…」〔One on One 紀錄〕看這位同仁每一年的。
//
// • 存法照 v25.697 機台警報主旨、v25.703 收入關聯：Subordinate 一個欄位都沒加——Subordinate 的解碼沒有收「不認得的欄位」，
//   還沒更新的 iPhone／iPad 存一次部屬就會把新欄位洗掉；另外存一個同步鍵 life_one_on_ones_v1（最上層是陣列，談一次一筆），
//   它不認得、不會碰。照 id＋updatedAt 合併（iCloud 增量、第一次同步〔合併〕、備份合併匯入共用 CompetencyCoding.mergeList）。
//   刪掉不拿掉那一筆，改成內容清空的墓碑（deleted＋新的 updatedAt）：另一台還沒同步的舊那份才不會把它長回來。
//   每一筆的 extra 收以後版本多加的欄位，這台存一次不會洗掉。
// • 「算在哪一年」另外存（year）：年底的面談常常隔年一月才談完、才補記，照日期算會掉到隔年。新增時預設頁面上選的那一年。
// • 真的刪除一位部屬時，這位同仁的談話一併改成墓碑（LifeStore.deleteSubordinate）；轉出不動（已轉出的人照樣在 subordinates 裡）。
// • 隱私：談話內容、結果只在 App 內頁；通知、小工具、手錶、鎖定畫面、靈動島、App Group 一個字都沒加；
//   部屬卡片的匯出圖片、匯出文字也不帶。完整備份、「職涯」匯出跟部屬一起走。
//
// 要退回這一件：刪這個檔案、Views/Life/OneOnOneViews.swift（兩個的 pbx 也要拿掉），以及 LifeStore、CloudSyncManager、UnifiedExport、
// MyCalendarView、SubordinateDetailView 裡標 [v25.705] 的那幾行。

/// 跟一位部屬談一次（One on One）
struct OneOnOneRecord: Codable, Equatable, Identifiable {
    static let syncKey = "life_one_on_ones_v1"

    let id: UUID
    /// 跟誰談（Subordinate.id）
    var subordinateId: UUID
    /// 算在哪一年（年底的面談隔年初才談完也算得對）
    var year: Int
    /// 談話日期
    var date: Date
    /// 談話內容
    var content: String
    /// 結果（共識、後續要追的事）
    var result: String
    /// 刪掉的墓碑（內容已清空）
    var deleted: Bool
    /// 寫入一律填；讀到 nil 當 distantPast
    var updatedAt: Date?
    /// 以後的版本多加的欄位原樣留著、原樣寫回
    var extra: [String: JSONValue]?

    init(id: UUID = UUID(), subordinateId: UUID, year: Int, date: Date, content: String = "", result: String = "",
         deleted: Bool = false, updatedAt: Date? = nil, extra: [String: JSONValue]? = nil) {
        self.id = id
        self.subordinateId = subordinateId
        self.year = year
        self.date = date
        self.content = content
        self.result = result
        self.deleted = deleted
        self.updatedAt = updatedAt
        self.extra = extra
    }
}

extension OneOnOneRecord {
    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, subordinateId, year, date, content, result, deleted, updatedAt
    }
    static let knownKeys: Set<String> = Set(CodingKeys.allCases.map { $0.rawValue })

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)                          // 解不開＝這一筆丟掉（lossyDecodeArray 逐筆）
        subordinateId = try c.decode(UUID.self, forKey: .subordinateId)
        let d: Date? = try? c.decodeIfPresent(Date.self, forKey: .date)
        date = d ?? .distantPast
        let y: Int? = try? c.decodeIfPresent(Int.self, forKey: .year)
        year = y ?? Calendar.current.component(.year, from: d ?? Date())
        let ct: String? = try? c.decodeIfPresent(String.self, forKey: .content)
        content = ct ?? ""
        let rs: String? = try? c.decodeIfPresent(String.self, forKey: .result)
        result = rs ?? ""
        let del: Bool? = try? c.decodeIfPresent(Bool.self, forKey: .deleted)
        deleted = del ?? false
        updatedAt = try? c.decodeIfPresent(Date.self, forKey: .updatedAt)
        extra = CompetencyCoding.readExtra(decoder, known: Self.knownKeys)
    }

    func encode(to encoder: Encoder) throws {
        try CompetencyCoding.writeExtra(extra, encoder, known: Self.knownKeys)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(subordinateId, forKey: .subordinateId)
        try c.encode(year, forKey: .year)
        try c.encode(date, forKey: .date)
        try c.encode(content, forKey: .content)
        try c.encode(result, forKey: .result)
        try c.encode(deleted, forKey: .deleted)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
    }

    /// 照 id 合併：同一筆取 updatedAt 新的（一樣新留 mine；刪掉的墓碑比舊的新就贏）；只有一邊有就留著
    static func merged(_ mine: [OneOnOneRecord], _ other: [OneOnOneRecord]) -> [OneOnOneRecord] {
        CompetencyCoding.mergeList(mine, other, key: { $0.id }, stamp: { $0.updatedAt ?? .distantPast }) ?? []
    }

    /// 談話內容、結果都是空的（存不下去）
    static func isBlank(content: String, result: String) -> Bool {
        content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// 編輯頁〔帶入大綱〕的字（只在欄位是空的時候帶；不存成設定）
enum OneOnOneOutline {
    static let content = "・這段時間做得好的：\n・遇到的困難：\n・想學、想發展的方向：\n・需要我幫忙的："
    static let result = "・談好的共識：\n・之後要追的事："
}

// MARK: - 讀、寫（LifeStore 的 oneOnOneTalks；存檔、同步走 LifeStore 本來的那一條）

extension LifeStore {
    /// 還在的談話（不含墓碑）
    var liveOneOnOneTalks: [OneOnOneRecord] { oneOnOneTalks.filter { !$0.deleted } }

    /// 這位同仁的談話：新的年度在前、同一年日期新的在前
    func oneOnOneRecords(of subordinateId: UUID) -> [OneOnOneRecord] {
        liveOneOnOneTalks
            .filter { $0.subordinateId == subordinateId }
            .sorted { a, b in a.year != b.year ? a.year > b.year : a.date > b.date }
    }

    /// 這一年的談話（照日期新的在前）
    func oneOnOneRecords(year: Int) -> [OneOnOneRecord] {
        liveOneOnOneTalks.filter { $0.year == year }.sorted { $0.date > $1.date }
    }

    /// 有談話的年度（新的在前）
    var oneOnOneYears: [Int] {
        Set(liveOneOnOneTalks.map { $0.year }).sorted(by: >)
    }

    /// 新增或改一筆（編輯頁〔儲存〕）。跟存著的一樣就不寫、不推同步
    func saveOneOnOne(_ record: OneOnOneRecord, now: Date = Date()) {
        var r = record
        r.deleted = false
        var list: [OneOnOneRecord] = oneOnOneTalks
        if let i = list.lastIndex(where: { $0.id == r.id }) {
            let cur = list[i]
            if !cur.deleted && cur.subordinateId == r.subordinateId && cur.year == r.year && cur.date == r.date
                && cur.content == r.content && cur.result == r.result { return }
            r.extra = cur.extra
            r.updatedAt = now
            list[i] = r
        } else {
            r.updatedAt = now
            list.append(r)
        }
        oneOnOneTalks = list
    }

    /// 刪掉一筆：改成內容清空的墓碑（新的 updatedAt：另一台的舊那份同步過來不會長回來）
    func deleteOneOnOne(_ id: UUID, now: Date = Date()) {
        guard let i = oneOnOneTalks.lastIndex(where: { $0.id == id }), !oneOnOneTalks[i].deleted else { return }
        var list: [OneOnOneRecord] = oneOnOneTalks
        list[i] = Self.oneOnOneTombstone(list[i], now: now)
        oneOnOneTalks = list
    }

    /// 真的刪除一位部屬時：這位同仁的談話全部改成墓碑（deleteSubordinate 在 isLoading 裡呼叫，最後由它存檔）
    func forgetOneOnOnes(of subordinateId: UUID, now: Date = Date()) {
        guard oneOnOneTalks.contains(where: { $0.subordinateId == subordinateId && !$0.deleted }) else { return }
        oneOnOneTalks = oneOnOneTalks.map { r in
            (r.subordinateId == subordinateId && !r.deleted) ? Self.oneOnOneTombstone(r, now: now) : r
        }
    }

    private static func oneOnOneTombstone(_ r: OneOnOneRecord, now: Date) -> OneOnOneRecord {
        OneOnOneRecord(id: r.id, subordinateId: r.subordinateId, year: r.year, date: r.date,
                       content: "", result: "", deleted: true, updatedAt: now, extra: nil)
    }
}
