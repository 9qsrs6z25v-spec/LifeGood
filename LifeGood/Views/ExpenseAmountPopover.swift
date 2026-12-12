import SwiftUI
import UIKit
import Combine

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
// • 金額欄用系統的數字鍵盤（小框只有 4 列高，鍵盤升起時系統自己把氣泡挪到鍵盤上面）；
//   打開約 0.45 秒後自動給焦點、整串選起來，直接打就是新金額。外幣照原幣改（存的是台幣：× 設定裡的匯率，跟完整編輯頁同一條）。

enum ExpenseQuickAmount {

    /// 小框不能直接存的原因
    enum Blocker: Equatable {
        /// 連著股票（linkedStockId）：買股票那筆的金額是股數 × 價格
        case stock
        /// 股票頁賣出虧損建的那筆（Stock.linkedExpenseId 指回它）：金額是虧損，股票頁存檔時重算
        case stockSale
        /// 有分帳（ExpenseSplitIndex.split(for:)；別人請客那種也算）
        case split
        /// 房子賣出的虧損（RealEstate.saleLinkedExpenseId）：金額是房子頁每次存檔重算的（AddRealEstateView.syncSaleExpense）
        case estateSale
        /// 連著的資料對不上，見 blocker(_:finance:splits:)
        case links

        var message: String {
            switch self {
            case .stock: return "連著股票：金額照股數和價格算"
            case .stockSale: return "股票賣出的虧損：金額照股票頁算"
            case .split: return "有分帳：改金額要一起重新分"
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

    /// 打字時過濾：只留數字和一個小數點（全形數字換半形；地區的小數點符號當成「.」），
    /// 小數最多 2 位、整數最多 13 位（ExpenseAmountEdit.fieldText 寫得出來的長度），其他字直接丟掉
    static func sanitized(_ raw: String, decimalSeparator: String = Locale.current.decimalSeparator ?? ".") -> String {
        var out = ""
        var hasDot = false
        var whole = 0
        var fraction = 0
        for ch in raw {
            let scalars = Array(ch.unicodeScalars)
            guard scalars.count == 1 else { continue }
            let v = scalars[0].value
            var digit: UInt32? = nil
            if v >= 0x30 && v <= 0x39 { digit = v - 0x30 }
            if v >= 0xFF10 && v <= 0xFF19 { digit = v - 0xFF10 }
            if let d = digit {
                if hasDot {
                    guard fraction < 2 else { continue }
                    fraction += 1
                } else {
                    guard whole < 13 else { continue }
                    whole += 1
                }
                out += String(d)
                continue
            }
            let s = String(ch)
            let isDot = s == "." || s == "．" || s == decimalSeparator
            if isDot && !hasDot {
                hasDot = true
                out += "."
            }
        }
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
    /// 3. 有分帳 → .split；房子賣出的虧損 → .estateSale
    /// 4. 車子、保險、房子同時連了兩種以上（完整編輯頁一次只認一種）、保單反向連到這筆、
    ///    車子的鏡像或房子那一列對不上（vehicleMirror／estateItem 是 .mismatch）→ .links
    static func blocker(_ e: Expense, finance: FinanceStore, splits: ExpenseSplitIndex) -> Blocker? {
        guard e.expenseType == .variable else { return .links }
        if finance.stocks.contains(where: { $0.linkedExpenseId == e.id }) { return .stockSale }
        if e.linkedStockId != nil { return .stock }
        if splits.split(for: e) != nil { return .split }
        if finance.realEstates.contains(where: { $0.saleLinkedExpenseId == e.id }) { return .estateSale }
        let links = [e.linkedVehicleId != nil, e.linkedInsuranceId != nil, e.linkedRealEstateId != nil]
        if links.filter({ $0 }).count > 1 { return .links }
        if finance.insurances.contains(where: { $0.linkedExpenseId == e.id }) { return .links }
        if vehicleMirror(e, vehicles: finance.vehicles) == .mismatch { return .links }
        if estateItem(e, estates: finance.realEstates) == .mismatch { return .links }
        return nil
    }

    // MARK: 存

    /// 只改金額。typed 是小框裡打的數字（外幣是原幣），code 是小框上寫的幣別。
    /// 照 id 重新抓最新的那筆（小框開著時 iCloud 可能改過）：幣別變了就不存（.changed），再檢查一次能不能直接存；
    /// 台幣金額＝typed × 現在設定裡的匯率（＝完整編輯頁改了金額時的 amountForSave）。
    /// 順序照完整編輯頁：車子、房子 → 記帳本身 → 銀行
    @discardableResult
    static func apply(expenseId: UUID, typed: Double, code: String, store: ExpenseStore, life: LifeStore,
                      finance: FinanceStore, splits: ExpenseSplitIndex) -> Outcome {
        guard typed.isFinite, typed > 0 else { return .unchanged }
        guard let before = store.expenses.first(where: { $0.id == expenseId }) else { return .gone }
        guard before.currencyCode == code else { return .changed }
        if let b = blocker(before, finance: finance, splits: splits) { return .blocked(b) }
        let newAmount = typed * multiplier(code: before.currencyCode, rates: store.currencyRates)
        guard newAmount.isFinite, newAmount > 0 else { return .unchanged }
        if before.amount == newAmount { return .unchanged }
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

    /// 打開那一刻 store 裡的那一筆（找不到就用 expense）
    @State private var current: Expense? = nil
    @State private var text = ""
    @State private var loaded = ""
    @State private var blocker: ExpenseQuickAmount.Blocker? = nil
    @State private var didLoad = false
    @State private var didSelectAll = false
    /// 小框自己的那一格（UIKit 的 UITextField，弱參照）：幣別在別台改過、重新帶好之後要再整串選一次
    @State private var fieldRef = FieldRef()
    /// 存的時候發現那一筆在別台改過幣別：重新帶好、寫一行請你再確認
    @State private var notice: String? = nil
    @FocusState private var focused: Bool

    /// 小框那一格的弱參照（放在 @State 裡的是這個盒子，不是 UITextField 本身）
    final class FieldRef {
        weak var field: UITextField?
    }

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

    private var shown: Expense { current ?? expense }
    private var code: String { shown.currencyCode }
    private var isNTD: Bool { FinanceRates.isNTD(code) }
    private var rate: Double { ExpenseQuickAmount.multiplier(code: code, rates: store.currencyRates) }
    private var canSave: Bool { blocker == nil && ExpenseQuickAmount.value(text) != nil }

    var body: some View {
        let theme = MoneyArtTheme.of(shown)
        let c = theme.tintColor
        let ink = theme.ink(scheme)
        VStack(alignment: .leading, spacing: 0) {
            header(c)
                .padding(.bottom, 10)
            amountBox(c: c, ink: ink)
            subLine
                .padding(.top, 6)
            buttons(c: c, ink: ink)
                .padding(.top, 12)
        }
        .padding(14)
        // 寬度照行程的花費氣泡：288 ＋ 兩側 16pt 安全邊 ＝ 320，最小的 iPhone 直向（375pt）氣泡也指得到金額
        .frame(width: 288)
        .fixedSize(horizontal: false, vertical: true)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        // 鍵盤升起時由系統挪氣泡；裡面不再照鍵盤縮一次（縮了「儲存」那一列會被擠掉）
        .ignoresSafeArea(.keyboard)
        // iPhone 上預設會退化成 sheet，指定 .popover 才會是真的氣泡
        .presentationCompactAdaptation(.popover)
        .onAppear { load() }
        .task {
            load()
            guard blocker == nil else { return }
            // 等氣泡彈出的動畫播完再給焦點（太早給，鍵盤會被吃掉）
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled, blocker == nil else { return }
            focused = true
        }
        .onChange(of: text) { _, v in
            let s = ExpenseQuickAmount.sanitized(v)
            if s != v { text = s }
            // 重新帶好之後開始打字：那一行提醒就收起來
            if notice != nil && s != loaded { notice = nil }
        }
        // 第一次拿到焦點時把整串選起來：直接打就換成新金額，按刪除鍵一次清空
        // 通知是整個 App 的：只認數字鍵盤、字跟這一格一樣的那個（iPad 兩個視窗時另一邊的欄位不算）
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
            guard !didSelectAll, let field = note.object as? UITextField,
                  field.keyboardType == .decimalPad, (field.text ?? "") == text else { return }
            didSelectAll = true
            fieldRef.field = field
            Self.selectAll(field)
        }
    }

    /// 下一輪再選：這一輪 UIKit 還會把游標放回它想放的地方
    private static func selectAll(_ field: UITextField) {
        DispatchQueue.main.async {
            field.selectedTextRange = field.textRange(from: field.beginningOfDocument, to: field.endOfDocument)
        }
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

    private func amountBox(c: Color, ink: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(isNTD ? "NT$" : code)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
            if blocker == nil {
                TextField(loaded, text: $text)
                    .keyboardType(.decimalPad)
                    .focused($focused)
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(ink)
                    // 游標、反白跟字同色（深色模式是提亮的分類色）
                    .tint(ink)
                    .submitLabel(.done)
                    .onSubmit { save() }
                    .accessibilityLabel("金額")
            } else {
                Text(ExpenseQuickAmount.number(ExpenseQuickAmount.value(loaded) ?? 0))
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(c.opacity(scheme == .dark ? 0.18 : 0.10),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(focused ? c.opacity(0.6) : Color.primary.opacity(0.08), lineWidth: focused ? 1.5 : 0.75)
        }
        .contentShape(Rectangle())
        .onTapGesture { if blocker == nil { focused = true } }
    }

    /// 金額框下面那一行：改不了的原因；可以改的寫原本多少（外幣多寫現在這個數約多少台幣）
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

    /// 〔儲存〕〔完整編輯〕的底是壓暗的分類色（白字 4.5 以上）；只掛在按鈕上——掛在整個小框的話，
    /// 金額欄的游標和反白也會變成這個深色，深色模式下幾乎看不到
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

    private func load(force: Bool = false) {
        guard force || !didLoad else { return }
        didLoad = true
        let latest = store.expenses.first(where: { $0.id == expense.id }) ?? expense
        current = latest
        let t = ExpenseQuickAmount.fieldText(latest, rates: store.currencyRates)
        loaded = t
        text = t
        blocker = ExpenseQuickAmount.blocker(latest, finance: financeStore, splits: ExpenseSplitStore.shared.index)
    }

    private func save() {
        guard blocker == nil, let v = ExpenseQuickAmount.value(text) else { return }
        if ExpenseQuickAmount.isUnchanged(text, loaded: loaded) {
            dismiss()
            return
        }
        let outcome = ExpenseQuickAmount.apply(expenseId: shown.id, typed: v, code: code, store: store,
                                               life: lifeStore, finance: financeStore,
                                               splits: ExpenseSplitStore.shared.index)
        switch outcome {
        case .saved, .unchanged, .gone:
            dismiss()
        case .blocked(let b):
            focused = false
            withAnimation(.easeOut(duration: 0.2)) { blocker = b }
        case .changed:
            load(force: true)
            notice = "這筆剛在別台改過幣別，金額重新帶好了，請再確認一次"
            if let field = fieldRef.field { Self.selectAll(field) }
        }
    }
}
