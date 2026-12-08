import Foundation

// MARK: - 電子發票證明聯的 QR Code（v25.660，純計算：不碰資料、不存檔、不上網）
//
// 證明聯下方左右兩個 QR Code（財政部「電子發票證明聯一維及二維條碼規格」）：
//   左邊：前 77 碼固定（都是英數字）
//     [0,10)  字軌號碼（2 個大寫英文 + 8 位數字）
//     [10,17) 開立日期（民國年 3 碼 + 月 2 碼 + 日 2 碼）
//     [17,21) 隨機碼
//     [21,29) 銷售額（未稅，16 進位；買受人非營業人時可能是 00000000，所以不用它）
//     [29,37) 總計額（含稅，16 進位）← 金額用這個
//     [37,45) 買方統編（一般消費者 00000000）
//     [45,53) 賣方統編
//     [53,77) 加密驗證資訊
//   接著用「:」分隔：營業人自行使用區、這個 QR Code 記了幾個品項、這張發票總共幾個品項、
//   中文編碼參數（0 Big5、1 UTF-8、2 Base64），之後是一組一組的「品名:數量:單價」。
//   右邊：「**」開頭，接著寫沒放完的「品名:數量:單價」。
//
// QR Code 裡沒有店名（只有賣方統編）、沒有時間（只有日期）。
// 品名可能缺、可能被截斷、編碼可能亂掉：品名只拿來猜分類、寫備註，金額、日期、發票號碼只看前 77 碼。
//
// 隱私：隨機碼、買方統編、加密驗證資訊一讀完就丟（不放進結果，不存、不送 AI）。
// 這支檔案不 print、不寫 log、不寫 UserDefaults。

/// 讀出來的一個品項
struct EInvoiceQRItem: Equatable {
    var name: String
    var quantity: Double
    var unitPrice: Double
}

/// 讀出來的發票（只留要用的）
struct EInvoiceQRData: Equatable {
    /// 字軌號碼，例：AB12345678
    var invNum: String
    /// 開立日期那一天的中午 12 點（QR Code 只有日期）
    var invDate: Date
    /// 含稅總計（元）
    var total: Int
    /// 賣方統編（8 碼）：記住「這一家記成什麼名字、什麼分類」用
    var sellerId: String
    var items: [EInvoiceQRItem]
    /// 這張發票總共幾個品項（QR Code 寫的；讀不到是 nil）
    var itemsTotal: Int?
}

enum EInvoiceQR {
    static let headerLength = 77

    /// 左邊那個 QR Code：前 77 碼的格式對得上
    static func isLeft(_ payload: String) -> Bool {
        let b = Array(payload.utf8)
        guard b.count >= headerLength else { return false }
        guard isUpper(b[0]), isUpper(b[1]) else { return false }
        // 字軌的 8 位數字、民國日期 7 碼、隨機碼 4 碼
        guard (2..<21).allSatisfy({ isDigit(b[$0]) }) else { return false }
        // 銷售額、總計額（16 進位）
        guard (21..<37).allSatisfy({ isHex(b[$0]) }) else { return false }
        // 買方、賣方統編
        return (37..<53).allSatisfy({ isDigit(b[$0]) })
    }

    /// 右邊那個：「**」開頭（不能用「含有 **」判斷：左邊的營業人自行使用區常常就是 **********）
    static func isRight(_ payload: String) -> Bool {
        payload.hasPrefix("**")
    }

    /// 解析。right 可以是 nil（只掃到左邊；左邊通常也記了前幾個品項）
    static func parse(left: String, right: String?) -> EInvoiceQRData? {
        guard isLeft(left) else { return nil }
        let b = Array(left.utf8)
        func ascii(_ r: Range<Int>) -> String { String(decoding: b[r], as: UTF8.self) }

        let invNum = ascii(0..<10)
        guard let invDate = rocDate(ascii(10..<17)),
              let total = Int(ascii(29..<37), radix: 16), total > 0 else { return nil }
        let sellerId = ascii(45..<53)

        var tail = String(decoding: b[headerLength...], as: UTF8.self)
        if let right, isRight(right) {
            // 右邊：去掉開頭的「*」（沒有品項時整個都是 *）和空白；兩邊接起來的地方剛好一個「:」
            var body = String(right.drop(while: { $0 == "*" })).trimmingCharacters(in: .whitespaces)
            if body.hasPrefix(":") { body.removeFirst() }
            if !body.isEmpty {
                let head = tail.hasSuffix(":") ? String(tail.dropLast()) : tail
                tail = head + ":" + body
            }
        }
        var fields = tail.components(separatedBy: ":")
        if fields.first == "" { fields.removeFirst() }

        var items: [EInvoiceQRItem] = []
        var itemsTotal: Int?
        if fields.count >= 4 {
            // 兩個 QR Code 一共記了幾項：讀到這麼多就停（後面可能是補充說明，不是品項）
            let inQR = Int(fields[1].trimmingCharacters(in: .whitespaces))
            let limit = inQR.map { min(50, max(0, $0)) } ?? 50
            itemsTotal = Int(fields[2].trimmingCharacters(in: .whitespaces))
            let encoding = fields[3].trimmingCharacters(in: .whitespaces)
            let rest = Array(fields.dropFirst(4))
            var i = 0
            var read = 0
            while i + 2 < rest.count && read < limit {
                // 數量、單價要是正常的數字（nan、inf、1e300 這種不收，後面轉整數才不會出事）
                guard let q = Double(rest[i + 1].trimmingCharacters(in: .whitespaces)),
                      let p = Double(rest[i + 2].trimmingCharacters(in: .whitespaces)),
                      q.isFinite, p.isFinite, abs(q) <= 1_000_000, abs(p) <= 100_000_000 else { break }
                if let name = decodeName(rest[i], encoding: encoding) {
                    items.append(EInvoiceQRItem(name: name, quantity: q, unitPrice: p))
                }
                i += 3
                read += 1
            }
        }
        return EInvoiceQRData(invNum: invNum, invDate: invDate, total: total,
                              sellerId: sellerId, items: items, itemsTotal: itemsTotal)
    }

    /// 民國 yyyMMdd → 那一天中午 12 點（西曆，跟手機設成民國曆無關）
    static func rocDate(_ s: String) -> Date? {
        guard s.count == 7, s.allSatisfy({ $0.isASCII && $0.isNumber }),
              let rocYear = Int(s.prefix(3)),
              let month = Int(s.dropFirst(3).prefix(2)),
              let day = Int(s.suffix(2)),
              rocYear > 0, (1...12).contains(month), (1...31).contains(day) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        var c = DateComponents()
        c.year = rocYear + 1911
        c.month = month
        c.day = day
        c.hour = 12
        guard let date = cal.date(from: c),
              cal.component(.day, from: date) == day else { return nil }   // 2 月 30 日這種不收
        return date
    }

    /// 品名：Base64 的先解開；Big5 的轉回原本的位元組再解；有亂碼（U+FFFD）、控制字元、空白的不要；最多 30 個字
    static func decodeName(_ raw: String, encoding: String) -> String? {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if encoding == "2" {
            guard let data = Data(base64Encoded: name),
                  let decoded = String(data: data, encoding: .utf8) else { return nil }
            name = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if encoding == "0", let bytes = name.data(using: .isoLatin1), bytes.contains(where: { $0 >= 0x80 }) {
            // Big5：系統不知道是 Big5，多半把位元組當 Latin-1 解成亂碼。轉回原本的位元組再用 Big5 解，解不開就不要
            //（本來就是正常中文的轉不回 Latin-1，照原樣；純英數的照原樣）
            guard let decoded = String(data: bytes, encoding: big5) else { return nil }
            name = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !name.isEmpty,
              !name.unicodeScalars.contains(where: { $0 == "\u{FFFD}" || CharacterSet.controlCharacters.contains($0) })
        else { return nil }
        return String(name.prefix(30))
    }

    /// 備註用的品項摘要：「冰拿鐵×1、可頌×2」；太多項只寫前 6 項＋「等 N 項」
    static func itemSummary(_ items: [EInvoiceQRItem], itemsTotal: Int?) -> String {
        guard !items.isEmpty else { return "" }
        let shown = items.prefix(6).map { item -> String in
            let q = item.quantity == item.quantity.rounded()
                ? String(Int(item.quantity)) : String(format: "%.2f", item.quantity)
            return item.name + "×" + q
        }
        let count = max(items.count, itemsTotal ?? 0)
        let more = count > shown.count ? "等 \(count) 項" : ""
        return shown.joined(separator: "、") + more
    }

    /// 一次拿到好幾個 QR Code（照片、掃描器）：挑出左邊、右邊再解析
    static func parse(payloads: [String]) -> EInvoiceQRData? {
        guard let left = payloads.first(where: isLeft) else { return nil }
        return parse(left: left, right: payloads.first(where: isRight))
    }

    /// 左邊自己就寫完了兩個 QR Code 要記的品項（「二維條碼記了幾項」是左右合計；0 項也算）：不用等右邊
    static func leftHasAllItems(_ left: String) -> Bool {
        guard isLeft(left) else { return false }
        let b = Array(left.utf8)
        var fields = String(decoding: b[headerLength...], as: UTF8.self).components(separatedBy: ":")
        if fields.first == "" { fields.removeFirst() }
        guard fields.count >= 4, let inQR = Int(fields[1].trimmingCharacters(in: .whitespaces)) else { return false }
        // 左邊實際寫了幾組「品名:數量:單價」
        let rest = Array(fields.dropFirst(4))
        var i = 0
        var read = 0
        while i + 2 < rest.count,
              Double(rest[i + 1].trimmingCharacters(in: .whitespaces)) != nil,
              Double(rest[i + 2].trimmingCharacters(in: .whitespaces)) != nil {
            read += 1
            i += 3
        }
        return read >= inQR
    }

    /// 掃發票能直接帶的分類：汽車、股票、房地產、稅費、節稅要連資產或選細項，不自動帶；其他也不帶（等於沒判斷出來）
    static let scanCategories: Set<VariableCategory> = [.food, .transportation, .entertainment, .shopping,
                                                         .dailyNecessities, .medical, .education, .social]

    /// 備註裡的發票資訊，跟載具匯入同一個寫法（EInvoiceSyncManager.invoiceNoteTag）
    static func noteTag(_ invNum: String) -> String {
        "電子發票 " + invNum
    }

    /// 備註補上「電子發票 AB12345678」：空的直接放，否則換行接在後面；已經有了就不重複加
    static func noteAdding(invNum: String, to note: String) -> String {
        let tag = noteTag(invNum)
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return tag }
        if trimmed.contains(tag) { return note }
        return trimmed + "\n" + tag
    }

    private static let big5 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
        CFStringEncoding(CFStringEncodings.big5.rawValue)))

    private static func isUpper(_ c: UInt8) -> Bool { c >= 65 && c <= 90 }
    private static func isDigit(_ c: UInt8) -> Bool { c >= 48 && c <= 57 }
    private static func isHex(_ c: UInt8) -> Bool { isDigit(c) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102) }
}
