import SwiftUI
import UIKit

// MARK: - [v25.678] 變動支出：點金額跳出小框，直接改金額
//
// 使用者：「變動支出的金額可以變成可以點開就像旅遊那種對話框，然後點開之後讓我編輯金額嗎，
// 因為是想直接改所以介面要簡單清晰，不失美觀」。
//
// • 樣子照行程時間軸的花費氣泡（TripPlanView.stopSpendDetail）：系統 popover、iPhone 上也是真的氣泡
//   （.presentationCompactAdaptation(.popover)）、寬 288、字級夾在 AX2、標頭是分類圖示＋跑馬燈名稱。
// • 只改金額：存下去的結果＝打開完整編輯頁、只改金額、按〔儲存〕會寫的那幾樣（ExpenseQuickAmount.apply）。
//   名稱、日期、分類、付款、照片、旅遊一個都不動；Expense 一個欄位都沒加。
// • 跟著金額走的三個地方一起改：銀行直接扣款那一筆（＝AddExpenseView.syncBankWithdrawal）、
//   車子身上的鏡像（＝syncVehicleVariableExpense 的金額）、房子那邊連到這筆的那一列（＝syncRealEstateVariableExpense 的金額）。
// • 小框不直接存、只給〔完整編輯〕的（ExpenseQuickAmount.blocker）：連著股票（金額照股數和價格算）、
//   股票或房子賣出的虧損（金額是那一頁算的）、有分帳（改金額要一起重新分）、連著的資料對不上
//   （車子或房子那邊有兩份、在別台別間、放錯章節；完整編輯存一次會整理好）。車子、房子那邊沒有那一列的
//  （複製出來的那筆）照樣可以改：兩邊的帳都從記帳的 linkedVehicleId／linkedRealEstateId 算起，那一列只是索引。
// • [v25.680] 不用系統鍵盤：使用者 12/12 回報「點了自動全選、跑數字鍵盤，點很多次都跳掉」（只有可以改的那幾筆會，
//   有分帳、沒有鍵盤的那筆不會）——系統鍵盤升起時整頁跟著縮，掛在清單列上的小框會被收掉。
//   改成小框自己的數字鍵（ExpenseQuickAmount.typing）：打開時只顯示金額，不選字、不跳鍵盤
//  （使用者：「預設不跑出鍵盤也不要選到數字窗格」），點金額或〔改金額〕才在小框裡展開數字鍵，數字接在後面打。
//   外幣照原幣改（存的是台幣：× 設定裡的匯率，跟完整編輯頁同一條）。
// • [v25.681] 我請客、別人請客的那筆也能直接改：使用者 12/12 傳來一筆被「有分帳」擋住、完整編輯裡寫我請客的截圖。
//   沒有人要還你，改金額只是照新金額重新分（ExpenseQuickAmount.splitDraft＝完整編輯頁只改金額、按〔儲存〕存的那一包）。
//   有人要還你（或已經還了）的照舊只給〔完整編輯〕；重新分會多人、少人、換角色的也是（別台改過同行人員）。

enum ExpenseQuickAmount {

    /// 小框不能直接存的原因
    enum Blocker: Equatable {
        /// 連著股票（linkedStockId）：買股票那筆的金額是股數 × 價格
        case stock
        /// 股票頁賣出虧損建的那筆（Stock.linkedExpenseId 指回它）：金額是虧損，股票頁存檔時重算
        case stockSale
        /// 有分帳、而且有人還沒還你（「要還我」那幾位還欠著；要還的是 0 元也算：照新金額重新分可能就要還了）
        case split
        /// [v25.681] 有分帳、要還你的都還了（列上的膠囊寫「已還清」）：還過錢的那一列鎖住，改金額要到完整編輯頁重新分
        case splitRepaid
        /// [v25.681] 我請客、別人請客的那筆，照完整編輯頁重新分會不一樣（多人、少人、換角色：別台改過同行人員）、
        /// 換成沒有同行人員的分類、別人請客卻有付款、別人請客的那頓兩台合併後又有人「要還我」：要到完整編輯頁看一次
        case splitPeople
        /// 房子賣出的虧損（RealEstate.saleLinkedExpenseId）：金額是房子頁每次存檔重算的（AddRealEstateView.syncSaleExpense）
        case estateSale
        /// 連著的資料對不上，見 blocker(_:finance:splits:life:)
        case links

        var message: String {
            switch self {
            case .stock: return "連著股票：金額照股數和價格算"
            case .stockSale: return "股票賣出的虧損：金額照股票頁算"
            case .split: return "有人要還你：改金額要一起重新分"
            case .splitRepaid: return "有人還過錢了：改金額要一起重新分"
            case .splitPeople: return "分帳跟同行人員、分類或付款對不上：按〔完整編輯〕看一次"
            case .estateSale: return "房子賣出的虧損：金額照房子頁算"
            case .links: return "連著的車子、房子或保單對不上：按〔完整編輯〕存一次就好"
            }
        }
    }

    /// 存完的結果
    enum Outcome: Equatable {
        case saved
        /// 金額跟原本一樣（或不是正數）：什麼都沒寫
        case unchanged
        case blocked(Blocker)
        /// 那一筆已經不在了（小框開著時在別台刪掉）
        case gone
        /// 小框開著時那一筆的幣別在別台改了：打的數字是舊幣別，不存，重新帶一次
        case changed
    }

    // MARK: 金額欄

    /// 原幣 → 台幣的倍數＝AddExpenseView.currencyMultiplier：NT$ 是 1；
    /// 設定裡第一筆同名、大於 0 的匯率（列上 MoneyItemContext.rate 也是第一筆）；查不到當 1
    static func multiplier(code: String, rates: [CurrencyRate]) -> Double {
        if code == "NT$" { return 1 }
        if let r = rates.first(where: { $0.code == code }), r.rate > 0 { return r.rate }
        return 1
    }

    /// 打開時金額欄的字：外幣照原幣（存的台幣 ÷ 匯率），最多 2 位小數、去掉尾巴的 0（＝完整編輯頁 loadEditing）
    static func fieldText(_ e: Expense, rates: [CurrencyRate]) -> String {
        ExpenseAmountEdit.fieldText(e.amount / multiplier(code: e.currencyCode, rates: rates))
    }

    /// [v25.680] 小框的數字鍵按一下：數字接在後面（只有「0」時換掉，不寫成 05）、小數點只能一個
    ///（空的時候補 0）、⌫ 刪最後一個字；小數最多 2 位、整數最多 13 位（ExpenseAmountEdit.fieldText 寫得出來的長度），
    /// 超過的那一下不理。不認得的鍵原樣回傳
    static func typing(_ text: String, key: String) -> String {
        if key == "⌫" { return text.isEmpty ? text : String(text.dropLast()) }
        if key == "." {
            if text.contains(".") { return text }
            return text.isEmpty ? "0." : text + "."
        }
        guard key.count == 1, let ch = key.first, ch.isASCII, ch.isNumber else { return text }
        if let dot = text.firstIndex(of: ".") {
            guard text[text.index(after: dot)...].count < 2 else { return text }
            return text + key
        }
        if text == "0" { return key }
        guard text.count < 13 else { return text }
        return text + key
    }

    /// 打字中的數字加千分位（「12345.6」→「12,345.6」、「12.」→「12.」）；小數點後面照打的寫
    static func grouping(_ text: String) -> String {
        guard !text.isEmpty else { return "" }
        let parts = text.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        let whole = String(parts[0])
        var out = ""
        for (i, ch) in whole.enumerated() {
            if i > 0 && (whole.count - i) % 3 == 0 { out.append(",") }
            out.append(ch)
        }
        if out.isEmpty { out = "0" }
        if parts.count > 1 { return out + "." + String(parts[1]) }
        return out
    }

    /// 金額欄的字 → 數字（看不懂、不是大於 0 的有限數字＝nil）
    static func value(_ text: String) -> Double? {
        guard let v = ExpenseAmountEdit.number(text), v.isFinite, v > 0 else { return nil }
        return v
    }

    /// 跟打開時一樣（"235" 跟 "235.0" 算一樣；＝ExpenseAmountEdit.isUnchanged 比數值那段）。
    /// 一樣就不存：外幣不照現在的匯率重算、不捨小數
    static func isUnchanged(_ text: String, loaded: String) -> Bool {
        guard let a = ExpenseAmountEdit.number(text), let b = ExpenseAmountEdit.number(loaded) else { return false }
        return a == b
    }

    // MARK: 能不能直接存

    /// 車子身上指到這筆的鏡像
    enum CarMirror: Equatable {
        /// 沒有任何鏡像指到這筆（沒連車子；或連著車子但沒有鏡像：複製出來的那筆就是這樣。
        /// v25.539 起車子的錢讀記帳的 linkedVehicleId，鏡像只是索引——沒有就不用寫）
        case unlinked
        /// 剛好一份、在 linkedVehicleId 那台的變動支出第 index 列
        case one(vehicleId: UUID, index: Int)
        case mismatch
    }

    static func vehicleMirror(_ e: Expense, vehicles: [Vehicle]) -> CarMirror {
        var hits: [(vehicleId: UUID, index: Int)] = []
        var stray = false
        for v in vehicles {
            if v.fixedExpenses.contains(where: { $0.linkedExpenseId == e.id }) { stray = true }
            for (i, x) in v.variableExpenses.enumerated() where x.linkedExpenseId == e.id {
                hits.append((vehicleId: v.id, index: i))
            }
        }
        if hits.isEmpty && !stray { return .unlinked }
        guard let vid = e.linkedVehicleId, !stray, hits.count == 1, hits[0].vehicleId == vid else { return .mismatch }
        return .one(vehicleId: vid, index: hits[0].index)
    }

    /// 房子那邊連到這筆的那一列放在哪一章
    enum EstateList: Equatable {
        case paid, utility, variable, insurance, asset
    }

    enum EstateHit: Equatable {
        /// 房子那邊沒有任何一列指到這筆（沒連房子；或連著房子但沒有那一列：複製出來的那筆就是這樣。
        /// 房子卡的帳從記帳的 linkedRealEstateId 算起（HouseLedger），沒有那一列就不用寫）
        case unlinked
        case one(estateId: UUID, list: EstateList, index: Int)
        case mismatch
    }

    /// 剛好一列、在 linkedRealEstateId 那間、而且放在分類對應的那一章才算對得上：
    /// 房屋價金→已支出（paidItems）、水電瓦斯→繳費紀錄（utilityPayments）、其餘分類→變動支出（variableExpenses）；
    /// 房子編輯頁的保險、附屬資產建出來的那兩種，哪個分類都只寫金額（＝syncRealEstateVariableExpense 開頭那段）。
    /// 分類沒存（nil）照完整編輯頁當「其他」
    static func estateItem(_ e: Expense, estates: [RealEstate]) -> EstateHit {
        var hits: [(estateId: UUID, list: EstateList, index: Int)] = []
        var stray = false
        for re in estates {
            // 房貸那一列、舊版單筆房貸連結（RealEstate.linkedExpenseId）指到一筆變動支出＝對不上
            if re.mortgageItems.contains(where: { $0.linkedExpenseId == e.id }) || re.linkedExpenseId == e.id { stray = true }
            for (i, x) in re.paidItems.enumerated() where x.linkedExpenseId == e.id {
                hits.append((estateId: re.id, list: .paid, index: i))
            }
            for (i, x) in re.utilityPayments.enumerated() where x.linkedExpenseId == e.id {
                hits.append((estateId: re.id, list: .utility, index: i))
            }
            for (i, x) in re.variableExpenses.enumerated() where x.linkedExpenseId == e.id {
                hits.append((estateId: re.id, list: .variable, index: i))
            }
            for (i, x) in re.insuranceItems.enumerated() where x.linkedExpenseId == e.id {
                hits.append((estateId: re.id, list: .insurance, index: i))
            }
            for (i, x) in re.propertyAssets.enumerated() where x.linkedExpenseId == e.id {
                hits.append((estateId: re.id, list: .asset, index: i))
            }
        }
        if hits.isEmpty && !stray { return .unlinked }
        guard let rid = e.linkedRealEstateId, !stray, hits.count == 1, hits[0].estateId == rid else { return .mismatch }
        let category = e.realEstateExpenseCategory ?? .other
        let fits: Bool
        switch hits[0].list {
        case .insurance, .asset: fits = true
        case .paid: fits = category == .housePayment
        case .utility: fits = category == .utility
        case .variable: fits = category != .housePayment && category != .utility
        }
        return fits ? .one(estateId: rid, list: hits[0].list, index: hits[0].index) : .mismatch
    }

    /// 小框能不能直接存（nil＝可以）
    /// 1. 不是變動支出 → .links（這個小框只給變動支出頁）
    /// 2. 股票賣出的虧損 → .stockSale；連著股票 → .stock
    /// 3. 有分帳：有人還沒還你 → .split；要還你的都還了 → .splitRepaid；
    ///    [v25.681] 我請客、別人請客的那筆照新金額重新分，重新分會不一樣（splitDraft 是 nil）、
    ///    別人請客的那頓又有人「要還我」（兩台合併）→ .splitPeople。房子賣出的虧損 → .estateSale
    /// 4. 車子、保險、房子同時連了兩種以上（完整編輯頁一次只認一種）、保單反向連到這筆、
    ///    車子的鏡像或房子那一列對不上（vehicleMirror／estateItem 是 .mismatch）→ .links
    static func blocker(_ e: Expense, finance: FinanceStore, splits: ExpenseSplitIndex, life: LifeStore) -> Blocker? {
        guard e.expenseType == .variable else { return .links }
        if finance.stocks.contains(where: { $0.linkedExpenseId == e.id }) { return .stockSale }
        if e.linkedStockId != nil { return .stock }
        if let s = splits.split(for: e) {
            let live = s.liveShares
            // 還沒還（要還的是 0 元也算：照新金額重新分可能就要還了）；別人請客的那頓記帳算 0、沒有人要還你
            let unpaid = !s.isHosted && live.contains(where: { x in x.owes && (x.outstanding >= 0.5 || !x.hasRepayment) })
            if unpaid { return .split }
            if live.contains(where: { x in x.hasRepayment }) { return .splitRepaid }
            if live.contains(where: { x in x.owes }) { return .splitPeople }
            if splitDraft(e, split: s, total: e.amount, life: life) == nil { return .splitPeople }
        }
        if finance.realEstates.contains(where: { $0.saleLinkedExpenseId == e.id }) { return .estateSale }
        let links = [e.linkedVehicleId != nil, e.linkedInsuranceId != nil, e.linkedRealEstateId != nil]
        if links.filter({ $0 }).count > 1 { return .links }
        if finance.insurances.contains(where: { $0.linkedExpenseId == e.id }) { return .links }
        if vehicleMirror(e, vehicles: finance.vehicles) == .mismatch { return .links }
        if estateItem(e, estates: finance.realEstates) == .mismatch { return .links }
        return nil
    }

    /// [v25.681] 我請客、別人請客的那筆，小框存的分帳＝完整編輯頁打開這筆、只改金額、按〔儲存〕會存的那一包
    /// （AddExpenseView.splitSaved：選了的人＝diningMember＋分帳裡還在的人，照「本人、家人名單」排、去掉本人；
    /// 家人預設我請；ExpenseSplitMath.resolve 照新金額平分，手改的不動，〔全部算○○的〕照新金額整筆再分一次）。
    /// nil＝要到完整編輯頁看一次，小框不默默改：
    /// • 分類沒有同行人員（完整編輯頁存檔會把分帳拿掉）；
    /// • 別人請客卻有付款（完整編輯頁存檔會把付款改成不指定）；
    /// • 重新分之後人、角色跟原本不一樣（別台改過同行人員、名字前後有空白、同名兩列）：
    ///   完整編輯頁會照預設角色多一列，不是家人的是「要還我」，不能在小框裡默默多一個人要還你
    static func splitDraft(_ e: Expense, split: ExpenseSplit, total: Double, life: LifeStore) -> ExpenseSplitDraft? {
        guard let category = e.variableCategory, WalletAutoRecord.memberCategories.contains(category) else { return nil }
        if split.isHosted && (e.linkedBankMilestoneId != nil || e.linkedCreditCardMilestoneId != nil) { return nil }
        // ＝AddExpenseView.splitMeName／familyNames／splitFamily／splitOthers
        let me = life.profile.chineseName.trimmingCharacters(in: .whitespaces)
        var familyOrder: [String] = []
        if !life.profile.chineseName.isEmpty { familyOrder.append(life.profile.chineseName) }
        var family = Set<String>()
        for m in life.familyMembers where !m.chineseName.isEmpty {
            familyOrder.append(m.chineseName)
            let n = m.chineseName.trimmingCharacters(in: .whitespaces)
            if !n.isEmpty { family.insert(n) }
        }
        family.remove(me)
        let selected = SplitPeople.loadedMembers(diningMember: e.diningMember, split: split)
        let names = SplitPeople.ordered(selected, familyOrder: familyOrder).filter { $0 != me }
        let draft = ExpenseSplitMath.resolve(edited: nil, loaded: split, names: names, family: family, total: total)
        // 只換金額：同樣那幾列（照 id）、角色一個都沒變
        let before: [UUID: String] = Dictionary(split.liveShares.map { s in (s.id, s.role) },
                                                uniquingKeysWith: { first, _ in first })
        guard draft.rows.count == before.count,
              draft.rows.allSatisfy({ r in before[r.id] == r.role }) else { return nil }
        return draft
    }

    // MARK: 存

    /// 只改金額。typed 是小框裡打的數字（外幣是原幣），code 是小框上寫的幣別。
    /// 照 id 重新抓最新的那筆（小框開著時 iCloud 可能改過）：幣別變了就不存（.changed），再檢查一次能不能直接存；
    /// 台幣金額＝typed × 現在設定裡的匯率（＝完整編輯頁改了金額時的 amountForSave）。
    /// 順序照完整編輯頁：車子、房子 → 記帳本身 → 分帳（下一個 runloop）→ 銀行
    @discardableResult
    static func apply(expenseId: UUID, typed: Double, code: String, store: ExpenseStore, life: LifeStore,
                      finance: FinanceStore, splitStore: ExpenseSplitStore) -> Outcome {
        guard typed.isFinite, typed > 0 else { return .unchanged }
        guard let before = store.expenses.first(where: { $0.id == expenseId }) else { return .gone }
        guard before.currencyCode == code else { return .changed }
        let splits = splitStore.index
        if let b = blocker(before, finance: finance, splits: splits, life: life) { return .blocked(b) }
        let newAmount = typed * multiplier(code: before.currencyCode, rates: store.currencyRates)
        guard newAmount.isFinite, newAmount > 0 else { return .unchanged }
        if before.amount == newAmount { return .unchanged }
        // [v25.681] 我請客、別人請客：照新金額重新分（什麼都還沒寫之前算好；算不出來就整筆不存）
        var splitSaved: ExpenseSplitDraft? = nil
        if let s = splits.split(for: before) {
            guard let d = splitDraft(before, split: s, total: newAmount, life: life) else { return .blocked(.splitPeople) }
            splitSaved = d
        }
        var after = before
        after.amount = newAmount

        // 車子的鏡像：只換金額（id、分類、日期不動）
        if case .one(let vid, let i) = vehicleMirror(before, vehicles: finance.vehicles),
           var v = finance.vehicles.first(where: { $0.id == vid }), i < v.variableExpenses.count {
            v.variableExpenses[i].amount = newAmount
            finance.update(v)
        }
        // 房子那一列：只換金額（名稱、日期、水電的表、照片不動）
        if case .one(let rid, let list, let i) = estateItem(before, estates: finance.realEstates),
           var re = finance.realEstates.first(where: { $0.id == rid }) {
            var wrote = false
            switch list {
            case .paid:
                if i < re.paidItems.count { re.paidItems[i].amount = newAmount; wrote = true }
            case .utility:
                if i < re.utilityPayments.count { re.utilityPayments[i].amount = newAmount; wrote = true }
            case .variable:
                if i < re.variableExpenses.count { re.variableExpenses[i].amount = newAmount; wrote = true }
            case .insurance:
                if i < re.insuranceItems.count { re.insuranceItems[i].amount = newAmount; wrote = true }
            case .asset:
                if i < re.propertyAssets.count { re.propertyAssets[i].amount = newAmount; wrote = true }
            }
            if wrote { finance.update(re) }
        }
        store.update(after)
        // 分帳存在另一個鍵（Expense 一個欄位都沒加）：跟完整編輯頁一樣下一個 runloop 才寫（小框先收）
        if let d = splitSaved {
            DispatchQueue.main.async { splitStore.recordSave(expenseId: expenseId, draft: d) }
        }
        syncBankWithdrawal(after, life: life, store: store)
        return .saved
    }

    /// ＝AddExpenseView.syncBankWithdrawal(for:previous:) 變動支出、帳戶沒換的那一段：
    /// 先拿掉這個帳戶裡指到這筆的扣款；刷卡的到此為止（卡費在顯示時照月份彙總，本來就不該有單筆扣款），
    /// 直接扣款的照新金額再寫一筆（金額、幣別走 FinanceRates.bankAmount：扣外幣子帳戶要換匯）。
    /// 連股票自己有交割帳戶的那段不用：連著股票的小框不存（blocker 擋掉）
    static func syncBankWithdrawal(_ e: Expense, life: LifeStore, store: ExpenseStore) {
        guard let bankId = e.linkedBankMilestoneId,
              var ms = life.milestones.first(where: { $0.id == bankId }) else { return }
        var list = ms.bankDeposits ?? []
        let countBefore = list.count
        list.removeAll { $0.linkedExpenseId == e.id }
        if e.linkedCreditCardMilestoneId == nil {
            let w = FinanceRates(store).bankAmount(of: e, ntd: store.ntdValue(of: e))
            list.append(BankDeposit(
                id: UUID(), date: e.date, amount: w.amount,
                currencyCode: w.code,
                isWithdrawal: true, linkedExpenseId: e.id
            ))
        } else if list.count == countBefore {
            return
        }
        ms.bankDeposits = list
        life.update(ms)
    }

    // MARK: 字

    private static let grouped: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 2
        return f
    }()

    /// 「1,235」「19.99」（最多 2 位小數、千分位；不帶幣別）
    static func number(_ v: Double) -> String {
        grouped.string(from: NSNumber(value: v)) ?? ExpenseAmountEdit.fieldText(v)
    }

    /// 「NT$1,235」「美金 19.99」（最多 2 位小數、千分位）
    static func money(_ v: Double, code: String) -> String {
        let n = number(v)
        return FinanceRates.isNTD(code) ? "NT$" + n : code + " " + n
    }
}

// MARK: - 小框

struct ExpenseAmountPopover: View {
    /// 打開時那一筆（標頭的名稱、時間、分類色；存檔時照 id 重新抓最新的）
    let expense: Expense
    /// 〔完整編輯〕：呼叫端先收小框、等它收完才開編輯頁（popover 上直接疊 sheet 會被吃掉）
    let onFullEdit: (Expense) -> Void

    @EnvironmentObject private var store: ExpenseStore
    @EnvironmentObject private var financeStore: FinanceStore
    @EnvironmentObject private var lifeStore: LifeStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 打開那一刻 store 裡的那一筆（找不到就用 expense）
    @State private var current: Expense? = nil
    /// 現在的金額（數字鍵一個一個打；打開時＝原本的金額，最多 2 位小數）
    @State private var text = ""
    @State private var loaded = ""
    @State private var blocker: ExpenseQuickAmount.Blocker? = nil
    @State private var didLoad = false
    /// [v25.680] 數字鍵打開了沒。預設關（使用者：「預設不跑出鍵盤也不要選到數字窗格」）：點金額或〔改金額〕才打開
    @State private var editing = false
    /// 數字鍵打開的那一刻：之後 0.35 秒內的按鍵不理（連點〔改金額〕的第二下會落在剛長出來的鍵上）
    @State private var editStartedAt: Date = .distantPast
    /// 剛剛那一下打不進去（小數已經兩位、整數 13 位、第二個小數點）：下面那行改寫要先刪
    @State private var rejected = false
    /// 存的時候發現那一筆在別台改過幣別：重新帶好、寫一行請你再確認
    @State private var notice: String? = nil
    /// iPad、Mac（跑 iPad 版）接實體鍵盤時直接打數字、⌫、Return（HardwareAmountKeys；iPhone 不掛）
    @FocusState private var keysFocused: Bool

    /// 明寫 init：@EnvironmentObject／@FocusState private（沒有初始值）可能讓合成的 memberwise init 變 private
    init(expense: Expense, onFullEdit: @escaping (Expense) -> Void) {
        self.expense = expense
        self.onFullEdit = onFullEdit
    }

    private static let timeFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "M/d HH:mm"
        return f
    }()

    /// 數字鍵：一排四個、三排（打開時小框只多長 116pt；排成手機那樣 4 排會多 188pt，
    /// 小框長高之後系統可能把它挪到金額的另一邊、或在小螢幕上把〔儲存〕那一列切掉）
    private static let keyRows: [[String]] = [["1", "2", "3", "⌫"], ["4", "5", "6", "."], ["7", "8", "9", "0"]]

    private var shown: Expense { current ?? expense }
    private var code: String { shown.currencyCode }
    private var isNTD: Bool { FinanceRates.isNTD(code) }
    private var rate: Double { ExpenseQuickAmount.multiplier(code: code, rates: store.currencyRates) }
    /// 有改才能存：沒改的〔儲存〕是灰的（連點〔改金額〕的第二下落在它身上也不會關掉小框；不改就點外面關）
    private var canSave: Bool {
        blocker == nil && ExpenseQuickAmount.value(text) != nil && !ExpenseQuickAmount.isUnchanged(text, loaded: loaded)
    }
    /// iPad、Mac 才接實體鍵盤（iPhone 一律不掛 focusable，免得動到點按）
    private var takesHardwareKeys: Bool {
        ProcessInfo.processInfo.isiOSAppOnMac || UIDevice.current.userInterfaceIdiom == .pad
    }

    var body: some View {
        // 放得下就照原本的高度；系統給的高度不夠（小螢幕、大字、搜尋的鍵盤還開著）就整張可以捲，〔儲存〕不會被切掉
        ViewThatFits(in: .vertical) {
            card
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                card
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        // 寬度照行程的花費氣泡：288 ＋ 兩側 16pt 安全邊 ＝ 320，最小的 iPhone 直向（375pt）氣泡也指得到金額
        .frame(width: 288)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        // 搜尋欄的鍵盤還開著時由系統挪氣泡；裡面不再照鍵盤縮一次
        .ignoresSafeArea(.keyboard)
        .modifier(HardwareAmountKeys(enabled: takesHardwareKeys && editing && blocker == nil,
                                     focused: $keysFocused,
                                     onKey: { k in press(k) },
                                     onReturn: { if canSave { save() } }))
        // iPhone 上預設會退化成 sheet，指定 .popover 才會是真的氣泡
        .presentationCompactAdaptation(.popover)
        .onAppear { load() }
    }

    private var card: some View {
        let theme = MoneyArtTheme.of(shown)
        let c = theme.tintColor
        let ink = theme.ink(scheme)
        return VStack(alignment: .leading, spacing: 0) {
            header(c)
                .padding(.bottom, 10)
            amountBox(c: c, ink: ink)
            subLine
                .padding(.top, 6)
            if editing && blocker == nil {
                keypad
                    .padding(.top, 8)
                    .transition(.opacity)
            }
            buttons(c: c, ink: ink)
                .padding(.top, 12)
        }
        .padding(14)
        .frame(width: 288)
    }

    private func header(_ c: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: shown.variableCategory?.icon ?? "cart.fill")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(c)
            MarqueeText(MoneyItem.title(shown))
                .font(.caption.weight(.bold))
            Spacer(minLength: 4)
            Text(Self.timeFmt.string(from: shown.date))
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize()
        }
    }

    /// 金額那一格。平常只是一個大數字（細框、沒有底色）；點了才有底色、框變分類色、尾巴一條游標，右邊一顆清除
    private func amountBox(c: Color, ink: Color) -> some View {
        let active = editing && blocker == nil
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return HStack(alignment: .center, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(isNTD ? "NT$" : code)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
                amountText(ink: ink)
            }
            // VoiceOver：幣別＋數字唸成一個（「金額 NT$ 235」），還沒打開數字鍵時是一顆按鈕
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(amountA11y)
            .accessibilityHint(Text(active || blocker != nil ? "" : "點兩下開始改金額"))
            .accessibilityAddTraits(active || blocker != nil ? [] : .isButton)
            .accessibilityAction { startEditing() }
            if active {
                // 游標：一直亮著的細條（不閃，看得出「接著打在這裡」就好）。用字的顏色：
                // 壓暗的分類色在深色模式的底上幾乎看不到
                RoundedRectangle(cornerRadius: 1)
                    .fill(ink)
                    .frame(width: 2, height: 26)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 4)
            if active {
                if !text.isEmpty {
                    Button {
                        text = ""
                        notice = nil
                        rejected = false
                        announce()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 17))
                            .foregroundStyle(.tertiary)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除金額")
                }
            } else if blocker == nil {
                Image(systemName: "pencil")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(minHeight: 50)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(active ? c.opacity(scheme == .dark ? 0.18 : 0.10) : Color.clear, in: shape)
        .overlay {
            shape.stroke(active ? c.opacity(0.6) : Color.primary.opacity(0.10), lineWidth: active ? 1.5 : 0.75)
        }
        .contentShape(Rectangle())
        .onTapGesture { startEditing() }
        .accessibilityElement(children: .contain)
    }

    /// 大數字：打的時候加千分位；全部刪掉時寫一個淡淡的 0
    @ViewBuilder
    private func amountText(ink: Color) -> some View {
        if editing && blocker == nil && text.isEmpty {
            Text("0")
                .font(.system(.title, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.tertiary)
        } else {
            Text(displayNumber)
                .font(.system(.title, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }

    /// VoiceOver 唸的：「金額 NT$ 235」（字串在 ViewBuilder 外組好）
    private var amountA11y: String {
        "金額 " + (isNTD ? "NT$" : code) + " " + (editing && blocker == nil && text.isEmpty ? "0" : displayNumber)
    }

    /// 打開時（還沒打開數字鍵、或改不了）照存的寫（千分位、最多 2 位小數）；打開數字鍵之後寫正在打的
    private var displayNumber: String {
        if editing && blocker == nil { return ExpenseQuickAmount.grouping(text) }
        return ExpenseQuickAmount.number(ExpenseQuickAmount.value(loaded) ?? 0)
    }

    /// 金額框下面那一行：改不了的原因；還沒打開數字鍵寫「點一下金額就能改」；打開了寫原本多少（外幣多寫約多少台幣）
    @ViewBuilder
    private var subLine: some View {
        if let b = blocker {
            Label(b.message, systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else if let n = notice {
            Label(n, systemImage: "arrow.triangle.2.circlepath")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else if !editing {
            Text("點一下金額就能改")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if rejected {
            Label("這裡打不進去了：先按 ⌫ 或右邊的 ⓧ 刪掉再打", systemImage: "exclamationmark.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            let original = "原本 " + ExpenseQuickAmount.money(ExpenseQuickAmount.value(loaded) ?? 0, code: code)
            if !isNTD, rate != 1, let v = ExpenseQuickAmount.value(text) {
                // 沒改：寫原本存的台幣；改了：寫「新的」約多少（照現在設定裡的匯率），不讓人以為是原本那個數換算的
                let ntdText: String = ExpenseQuickAmount.isUnchanged(text, loaded: loaded)
                    ? "・約 " + ExpenseSplitText.ntd(shown.amount)
                    : "・新的約 " + ExpenseSplitText.ntd(v * rate)
                Text(original + ntdText)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            } else {
                Text(original)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// 小框自己的數字鍵（不用系統鍵盤：系統鍵盤升起時整頁跟著縮，小框會被收掉）
    private var keypad: some View {
        VStack(spacing: 6) {
            ForEach(Self.keyRows, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(row, id: \.self) { k in
                        keyButton(k)
                    }
                }
            }
        }
    }

    private func keyButton(_ k: String) -> some View {
        Button {
            press(k)
        } label: {
            ZStack {
                if k == "⌫" {
                    Image(systemName: "delete.left")
                        .font(.system(size: 18, weight: .semibold))
                } else {
                    Text(k)
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                }
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(QuickAmountKeyStyle(dark: scheme == .dark))
        .accessibilityLabel(k == "⌫" ? "刪除" : (k == "." ? "小數點" : k))
    }

    /// 〔儲存〕〔改金額〕〔完整編輯〕的底是壓暗的分類色（白字 4.5 以上）
    private func buttons(c: Color, ink: Color) -> some View {
        HStack(spacing: 10) {
            if blocker == nil {
                Button {
                    onFullEdit(shown)
                } label: {
                    HStack(spacing: 4) {
                        Text("完整編輯").font(.caption.weight(.semibold))
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                    }
                    .foregroundStyle(ink)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
                if editing {
                    Button {
                        save()
                    } label: {
                        Text("儲存")
                            .font(.subheadline.weight(.bold))
                            .frame(minWidth: 64)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(TripInk.solid(c))
                    .disabled(!canSave)
                } else {
                    Button {
                        startEditing()
                    } label: {
                        Text("改金額")
                            .font(.subheadline.weight(.bold))
                            .frame(minWidth: 64)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(TripInk.solid(c))
                }
            } else {
                Spacer(minLength: 0)
                Button {
                    onFullEdit(shown)
                } label: {
                    Text("完整編輯")
                        .font(.subheadline.weight(.bold))
                        .frame(minWidth: 64)
                }
                .buttonStyle(.borderedProminent)
                .tint(TripInk.solid(c))
            }
        }
    }

    private func startEditing() {
        guard blocker == nil, !editing else { return }
        editStartedAt = Date()
        if reduceMotion {
            editing = true
        } else {
            withAnimation(.easeOut(duration: 0.18)) { editing = true }
        }
        if takesHardwareKeys { keysFocused = true }
    }

    /// 剛打開數字鍵的 0.35 秒內不收按鍵、不存（連點的第二下）
    private var inputReady: Bool { Date().timeIntervalSince(editStartedAt) > 0.35 }

    private func press(_ k: String) {
        guard editing, blocker == nil, inputReady else { return }
        let next = ExpenseQuickAmount.typing(text, key: k)
        guard next != text else {
            // 打不進去：重一點震一下、下面那行說要先刪（「0」再按 0、空的再按 ⌫ 不算，那兩個本來就沒事）
            let noop = (k == "⌫" && text.isEmpty) || (k == "0" && text == "0")
            if !noop {
                rejected = true
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.9)
            }
            return
        }
        text = next
        notice = nil
        rejected = false
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
        announce()
    }

    /// VoiceOver 開著時，每按一下唸出現在的金額（不然要滑回金額那一格才聽得到打了什麼）
    private func announce() {
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: amountA11y)
    }

    private func load(force: Bool = false) {
        guard force || !didLoad else { return }
        didLoad = true
        let latest = store.expenses.first(where: { $0.id == expense.id }) ?? expense
        current = latest
        let t = ExpenseQuickAmount.fieldText(latest, rates: store.currencyRates)
        loaded = t
        text = t
        blocker = ExpenseQuickAmount.blocker(latest, finance: financeStore, splits: ExpenseSplitStore.shared.index,
                                             life: lifeStore)
    }

    private func save() {
        guard blocker == nil, inputReady, let v = ExpenseQuickAmount.value(text) else { return }
        if ExpenseQuickAmount.isUnchanged(text, loaded: loaded) {
            dismiss()
            return
        }
        let outcome = ExpenseQuickAmount.apply(expenseId: shown.id, typed: v, code: code, store: store,
                                               life: lifeStore, finance: financeStore,
                                               splitStore: ExpenseSplitStore.shared)
        switch outcome {
        case .saved, .unchanged, .gone:
            dismiss()
        case .blocked(let b):
            withAnimation(.easeOut(duration: 0.2)) {
                editing = false
                blocker = b
            }
        case .changed:
            load(force: true)
            notice = "這筆剛在別台改過幣別，金額重新帶好了，請再確認一次"
        }
    }
}

/// iPad、Mac（跑 iPad 版）接實體鍵盤：數字、小數點、⌫、Return（＝〔儲存〕）。
/// 只在 enabled 時掛 focusable（iPhone 一律不掛：不是文字欄位，不會叫出鍵盤，但也不去動 iPhone 的點按）
private struct HardwareAmountKeys: ViewModifier {
    let enabled: Bool
    @FocusState.Binding var focused: Bool
    let onKey: (String) -> Void
    let onReturn: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .focusable()
                .focused($focused)
                .focusEffectDisabled()
                .onKeyPress(characters: CharacterSet(charactersIn: "0123456789.")) { press in
                    for ch in press.characters { onKey(String(ch)) }
                    return .handled
                }
                .onKeyPress(.delete) {
                    onKey("⌫")
                    return .handled
                }
                .onKeyPress(.return) {
                    onReturn()
                    return .handled
                }
        } else {
            content
        }
    }
}

/// 小框數字鍵的樣子：淡淡的圓角底，按下去深一點、縮一點
private struct QuickAmountKeyStyle: ButtonStyle {
    let dark: Bool

    func makeBody(configuration: Configuration) -> some View {
        let base: Double = dark ? 0.10 : 0.06
        let pressed: Double = dark ? 0.22 : 0.14
        return configuration.label
            .background(Color.primary.opacity(configuration.isPressed ? pressed : base),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}
