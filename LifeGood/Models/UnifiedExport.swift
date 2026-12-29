import Foundation

// MARK: - 統一匯出結構（記帳 + 理財 + 人生）

struct UnifiedExport: Codable {
    var version: String
    var exportDate: Date
    var expense: ExpenseBundle
    var finance: FinanceBundle
    var life: LifeBundle
    /// [v25.429] 這份檔案裝的是哪一塊。
    ///
    /// Optional 是為了舊備份——沒有這個欄位就是「全部」。存的是 rawValue 而不是
    /// enum 本身，將來多一種範圍時，舊版 App 讀到不認得的字也只會退回「全部」，
    /// 不會整份檔案解不出來。
    var scope: String?

    /// 這份檔案負責的範圍；認不得或沒寫就是全部
    var exportScope: Scope { Scope(rawValue: scope ?? "") ?? .all }

    /// 匯出範圍。
    ///
    /// ⚠️ 範圍不只是「少寫幾個欄位」——匯入的「取代」模式要跟著收斂，
    ///    否則拿一份只有旅遊的檔案去取代，會把記帳、部屬全部清空。
    ///    每一種範圍都必須說清楚它「擁有」哪些集合，見 applyUnified。
    enum Scope: String, Codable, CaseIterable, Identifiable {
        case all = "全部"
        case career = "職涯與組織"
        case trips = "旅遊規劃"
        case money = "記帳與理財"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .all: return "shippingbox.fill"
            case .career: return "building.2.fill"
            case .trips: return "airplane"
            case .money: return "dollarsign.circle.fill"
            }
        }

        var detail: String {
            switch self {
            case .all:
                return "記帳、理財、人生三模式的完整資料。要備份或換手機就用這個。"
            case .career:
                return "職涯里程碑與兼任職務、部屬、部門與職等、公司組織人員、名片、機台池。"
            case .trips:
                return "旅遊規劃的所有行程，加上旅行里程碑，以及已經關聯到這些行程的變動支出。"
            case .money:
                return "所有支出與收入、匯率、保險、股票、載具、房地產，以及財富類里程碑（銀行帳戶）。"
            }
        }

        /// 檔名要標出來，不然三個月後看到一堆 LifeGood_*.json 分不出誰是誰
        var fileTag: String {
            switch self {
            case .all: return ""
            case .career: return "_職涯"
            case .trips: return "_旅遊"
            case .money: return "_記帳理財"
            }
        }

        // MARK: 這個範圍擁有哪些集合

        /// 支出／收入／匯率整批由這份檔案負責（取代時可以整個換掉）
        var ownsAllExpenses: Bool { self == .all || self == .money }
        /// 有帶到一部分支出（旅遊只帶關聯到行程的那幾筆，取代時只能按 id 覆蓋）
        var carriesSomeExpenses: Bool { self == .trips }
        var carriesFinance: Bool { self == .all || self == .money }
        var carriesCareer: Bool { self == .all || self == .career }
        var carriesTrips: Bool { self == .all || self == .trips }
        /// 個人／家庭那一塊（個人檔案、家庭成員、關係、寵物、行程表、健康、個人事件、家庭待辦）
        var carriesPersonal: Bool { self == .all }

        /// 這份檔案負責哪幾類里程碑；nil＝全部。
        /// 里程碑是一個混著職涯、財富、旅行、家庭的集合，所以部分範圍的檔案
        /// 只能換掉自己那幾類，不能整批覆蓋。
        var milestoneCategories: Set<MilestoneCategory>? {
            switch self {
            case .all: return nil
            case .career: return [.career]
            case .trips: return [.travel]
            case .money: return [.achievement, .realEstate]
            }
        }
    }

    struct ExpenseBundle: Codable {
        var expenses: [Expense]
        var incomes: [Income]
        var currencyRates: [CurrencyRate]?
        /// [v25.615] 記帳那筆的細項（ExpenseKindBook；同步鍵 lifegood_expense_kinds_v1）。舊備份沒有，所以是 Optional；
        /// 只帶這份檔案裡那幾筆支出的（照定期轉帳跟著帳本走）
        var expenseKinds: ExpenseKindBook?
        /// [v25.634] 分帳（ExpenseSplitBook；同步鍵 lifegood_expense_splits_v1）。舊備份沒有，所以是 Optional；
        /// 只帶這份檔案裡那幾筆支出的
        var expenseSplits: ExpenseSplitBook?
    }

    struct FinanceBundle: Codable {
        var insurances: [SavingsInsurance]
        var stocks: [Stock]
        var vehicles: [Vehicle]
        var realEstates: [RealEstate]
        /// [v25.622] 每一期水電的度數、計費期間（UtilityReadingBook；同步鍵 lifegood_utility_readings_v1）。舊備份沒有，所以是 Optional；
        /// 跟房子走（完整備份、「記帳理財」才帶；一期水電都沒有就不帶）
        var utilityReadings: UtilityReadingBook?
    }

    struct LifeBundle: Codable {
        var profile: UserProfile?
        var familyMembers: [FamilyMember]?
        var milestones: [LifeMilestone]
        var relationships: [Relationship]
        var pets: [Pet]
        var schedules: [Schedule]
        var subordinates: [Subordinate]?
        var departments: [Department]?
        var gradeTitles: [GradeTitle]?
        var healthProfile: HealthProfile?
        var businessCards: [BusinessCard]?
        var personalEvents: [PersonalEvent]?
        var orgPeople: [OrgPerson]?
        var familyTasks: [FamilyTask]?
        /// 機台池（部門所屬設備）；舊備份沒有此欄位，其機台仍在各部屬的 equipments 裡，
        /// 匯入後由 migrateLegacyEquipmentsToPool() 搬遷
        var equipmentPool: [ManagedEquipment]?
        /// [v25.399] 旅遊規劃。舊備份沒有這個欄位，所以是 Optional——
        /// 少了它整份 LifeBundle 都會解不出來。
        var tripPlans: [TripPlan]?
        /// [v25.552] 運動紀錄（含路線、分段）。舊備份沒有這個欄位，所以是 Optional——少了它整份 LifeBundle 會解不出來。
        /// 以前完整備份、匯出、自動快照都沒帶：換手機還原後運動和路線全部不見（U1 C1）
        var workouts: [WorkoutSession]?
        /// [v25.553] 健康頁的設定（看板主角、每週目標）。舊備份沒有，所以是 Optional
        var workoutPrefs: WorkoutPrefs?
        /// [v25.554] Apple 健康的帳（不再帶進來的編號、兩筆都留、先不要接回）。舊備份沒有，所以是 Optional——
        /// 少了它，還原後刪掉的手錶紀錄下次同步會再被帶進來
        var workoutHealthLedger: WorkoutHealthLedger?
        /// [v25.557] 請假週。舊備份沒有，所以是 Optional
        var workoutLeave: WorkoutLeaveBook?
        /// [v25.563] 財富帳本（扣款帳戶的歷史、說明過的事…）。舊備份沒有，所以是 Optional——少了它整份 LifeBundle 會解不出來。
        /// 跟財富帳戶（里程碑「財富」類）一起走：完整備份、「記帳理財」匯出都帶
        var wealthBook: WealthBook?
        /// [v25.566] 財富帳本・定存那一包（WealthDepositBook）。舊備份沒有，所以是 Optional；跟財富帳本一起走
        var wealthDeposits: WealthDepositBook?
        /// [v25.568] 號碼密文那一包（WealthVaultBook：有效期限、保單號碼、票證號的密文）。舊備份沒有，所以是 Optional；
        /// 跟財富帳本一起走。**只有密文**（金鑰在鑰匙圈、不在備份裡；judge §7.1 備份「密文」）
        var wealthVault: WealthVaultBook?
        /// [v25.575] 定期轉帳那一包（WealthTransferBook）。舊備份沒有，所以是 Optional；跟財富帳本一起走
        var wealthTransfers: WealthTransferBook?
        /// [v25.702] 信用卡的哩程／紅利換算（CardRewardRule）。舊備份沒有，所以是 Optional；跟財富帳本一起走
        var cardRewards: [CardRewardRule]?
        /// [v25.703] 收入關聯房子、車子＋照片（IncomeLink）。舊備份沒有，所以是 Optional；跟財富帳本一起走（照片檔走完整備份的附件）
        var incomeLinks: [IncomeLink]?
        /// [v25.589] 轉組織 v0b：交出去時已逾期的帳（OrgHandoffBook）。舊備份沒有，所以是 Optional；跟部屬一起走（完整備份、「職涯」）
        var orgHandoffs: OrgHandoffBook?
        /// [v25.590] 轉組織 v1a-1：交接單（OrgMoveBook）。舊備份沒有，所以是 Optional；跟部屬一起走（完整備份、「職涯」）
        var orgMoves: OrgMoveBook?
        /// [v25.598] 轉組織 v5：組織重整、我自己調動（OrgReorgBook）。舊備份沒有，所以是 Optional；跟部屬一起走（完整備份、「職涯」）
        var orgReorgs: OrgReorgBook?
        /// [v25.643] 機台停用（EquipmentStatus）。舊備份沒有，所以是 Optional；跟機台池一起走（完整備份、「職涯」）
        var equipmentStatus: [EquipmentStatus]?
        /// [v25.691] 機台時間軸的自訂紀錄（Change 等）、項目設定。舊備份沒有，所以是 Optional；跟機台池一起走（完整備份、「職涯」）
        var equipmentLogs: [EquipmentLog]?
        var equipmentLogKinds: [EquipmentLogKind]?
        /// [v25.697] 機台警報的主旨（EquipmentAlarmSubject）。舊備份沒有，所以是 Optional；跟機台池一起走（完整備份、「職涯」）
        var equipmentAlarmSubjects: [EquipmentAlarmSubject]?
        /// [v25.705] 員工 One on One（OneOnOneRecord）。舊備份沒有，所以是 Optional；跟部屬一起走（完整備份、「職涯」）
        var oneOnOneTalks: [OneOnOneRecord]?
        /// [v25.707] 我的行事曆的事務／會議連到哪一件部屬任務、會議（CalendarEventLink）。舊備份沒有，所以是 Optional；
        /// 跟我的行事曆一起走（完整備份、「個人」）
        var calendarEventLinks: [CalendarEventLink]?
        /// [v25.599] 職能雷達 v1a-1：職能項目設定、評分（CompetencySetupBook、CompetencyRatingBook）。舊備份沒有，所以是 Optional；
        /// 跟部屬一起走（完整備份、「職涯」）
        var competencySetup: CompetencySetupBook?
        var competencyRatings: CompetencyRatingBook?
    }

    static func build(expense: ExpenseStore, finance: FinanceStore, life: LifeStore,
                      scope: Scope = .all) -> UnifiedExport {
        // 沒帶到的欄位一律留 nil（Optional）或空陣列。匯入端會依 scope 決定
        // 哪些集合歸這份檔案管，所以「空」不等於「請清空」。
        let plans = scope.carriesTrips ? life.tripPlans : []
        let planIds = Set(plans.map(\.id))

        let expenses: [Expense]
        if scope.ownsAllExpenses {
            expenses = expense.expenses
        } else if scope.carriesSomeExpenses {
            // 旅遊範圍帶上掛在這批行程上的變動支出——花費與照片跟著行程一起走，
            // 不然搬過去的行程相本會缺一半
            expenses = expense.expenses.filter {
                guard let pid = $0.linkedTripPlanId else { return false }
                return planIds.contains(pid)
            }
        } else {
            expenses = []
        }

        let milestones: [LifeMilestone]
        if let cats = scope.milestoneCategories {
            milestones = life.milestones.filter { cats.contains($0.category) }
        } else {
            milestones = life.milestones
        }

        return UnifiedExport(
            version: "2",
            exportDate: Date(),
            expense: ExpenseBundle(
                expenses: expenses,
                incomes: scope.ownsAllExpenses ? expense.incomes : [],
                currencyRates: scope.ownsAllExpenses ? expense.currencyRates : nil,
                // [v25.615] 細項只帶這份檔案裡那幾筆支出的；一筆支出都沒帶就不帶
                expenseKinds: expenses.isEmpty ? nil : ExpenseKindStore.shared.exportBook(for: Set(expenses.map(\.id))),
                // [v25.634] 分帳只帶這份檔案裡那幾筆支出的；一筆支出都沒帶就不帶
                expenseSplits: expenses.isEmpty ? nil : ExpenseSplitStore.shared.exportBook(for: Set(expenses.map(\.id)))),
            finance: FinanceBundle(
                insurances: scope.carriesFinance ? finance.insurances : [],
                stocks: scope.carriesFinance ? finance.stocks : [],
                vehicles: scope.carriesFinance ? finance.vehicles : [],
                realEstates: scope.carriesFinance ? finance.realEstates : [],
                // [v25.622] 度數只帶這份檔案裡那幾期的；不帶理財、或一期水電都沒有就不帶（舊備份＝nil，匯入時不動本機）
                utilityReadings: scope.carriesFinance ? UtilityReadingStore.shared.exportBook(forEstates: finance.realEstates) : nil
            ),
            life: LifeBundle(
                profile: scope.carriesPersonal ? life.profile : nil,
                familyMembers: scope.carriesPersonal ? life.familyMembers : nil,
                milestones: milestones,
                relationships: scope.carriesPersonal ? life.relationships : [],
                pets: scope.carriesPersonal ? life.pets : [],
                schedules: scope.carriesPersonal ? life.schedules : [],
                subordinates: scope.carriesCareer ? life.subordinates : nil,
                departments: scope.carriesCareer ? life.departments : nil,
                gradeTitles: scope.carriesCareer ? life.gradeTitles : nil,
                healthProfile: scope.carriesPersonal ? life.healthProfile : nil,
                businessCards: scope.carriesCareer ? life.businessCards : nil,
                personalEvents: scope.carriesPersonal ? life.personalEvents : nil,
                orgPeople: scope.carriesCareer ? life.orgPeople : nil,
                familyTasks: scope.carriesPersonal ? life.familyTasks : nil,
                equipmentPool: scope.carriesCareer ? life.equipmentPool : nil,
                tripPlans: scope.carriesTrips ? plans : nil,
                // [v25.552] 運動紀錄算「個人」那一塊：完整備份、自動快照（都是 .all）才帶
                workouts: scope.carriesPersonal ? life.workouts : nil,
                // [v25.553] 健康頁的設定跟運動紀錄一起走（個人那一塊）
                workoutPrefs: scope.carriesPersonal ? life.workoutPrefs : nil,
                // [v25.554] Apple 健康的帳也跟運動紀錄一起走
                workoutHealthLedger: scope.carriesPersonal ? life.workoutHealthLedger : nil,
                // [v25.557] 請假週也跟運動紀錄一起走
                workoutLeave: scope.carriesPersonal ? life.workoutLeave : nil,
                // [v25.563] 財富帳本跟財富帳戶一起走（完整備份、「記帳理財」）
                wealthBook: scope.carriesFinance ? life.wealthBook : nil,
                // [v25.566] 定存跟財富帳本一起走
                wealthDeposits: scope.carriesFinance ? life.wealthDeposits : nil,
                // [v25.568] 號碼密文跟財富帳本一起走（只有密文）
                wealthVault: scope.carriesFinance ? life.wealthVault : nil,
                // [v25.575] 定期轉帳跟財富帳本一起走
                wealthTransfers: scope.carriesFinance ? life.wealthTransfers : nil,
                // [v25.702] 信用卡的哩程／紅利換算跟財富帳本一起走
                cardRewards: scope.carriesFinance ? life.cardRewards : nil,
                // [v25.703] 收入關聯房子、車子＋照片跟財富帳本一起走
                incomeLinks: scope.carriesFinance ? life.incomeLinks : nil,
                // [v25.589] 轉組織 v0b：交出去時已逾期的帳跟部屬一起走（完整備份、「職涯」）
                orgHandoffs: scope.carriesCareer ? life.orgHandoffs : nil,
                // [v25.590] 轉組織 v1a-1：交接單跟部屬一起走（完整備份、「職涯」）
                orgMoves: scope.carriesCareer ? life.orgMoves : nil,
                // [v25.598] 轉組織 v5：組織重整、我自己調動跟部屬一起走（完整備份、「職涯」）
                orgReorgs: scope.carriesCareer ? life.orgReorgs : nil,
                // [v25.643] 機台停用跟機台池一起走（完整備份、「職涯」）
                equipmentStatus: scope.carriesCareer ? life.equipmentStatus : nil,
                // [v25.691] 機台時間軸的自訂紀錄、項目設定跟機台池一起走（完整備份、「職涯」）
                equipmentLogs: scope.carriesCareer ? life.equipmentLogs : nil,
                equipmentLogKinds: scope.carriesCareer ? life.equipmentLogKinds : nil,
                // [v25.697] 機台警報的主旨跟機台池一起走（完整備份、「職涯」）
                equipmentAlarmSubjects: scope.carriesCareer ? life.equipmentAlarmSubjects : nil,
                // [v25.705] 員工 One on One 跟部屬一起走（完整備份、「職涯」）
                oneOnOneTalks: scope.carriesCareer ? life.oneOnOneTalks : nil,
                // [v25.707] 我的行事曆 ↔ 部屬任務、會議跟我的行事曆一起走（完整備份、「個人」）
                calendarEventLinks: scope.carriesPersonal ? life.calendarEventLinks : nil,
                // [v25.599] 職能雷達 v1a-1：職能項目設定、評分跟部屬一起走（完整備份、「職涯」）
                competencySetup: scope.carriesCareer ? life.competencySetup : nil,
                competencyRatings: scope.carriesCareer ? life.competencyRatings : nil
            ),
            scope: scope.rawValue
        )
    }

    /// 這份檔案裡各類資料各有幾筆（給匯出前的預覽用）
    var itemCounts: [(label: String, count: Int)] {
        var out: [(String, Int)] = []
        func add(_ label: String, _ n: Int) { if n > 0 { out.append((label, n)) } }
        add("支出", expense.expenses.count)
        add("收入", expense.incomes.count)
        add("保險", finance.insurances.count)
        add("股票", finance.stocks.count)
        add("載具", finance.vehicles.count)
        add("房地產", finance.realEstates.count)
        add("里程碑", life.milestones.count)
        add("行程規劃", life.tripPlans?.count ?? 0)
        add("運動", life.workouts?.count ?? 0)
        add("部屬", life.subordinates?.count ?? 0)
        add("部門", life.departments?.count ?? 0)
        add("組織人員", life.orgPeople?.count ?? 0)
        add("名片", life.businessCards?.count ?? 0)
        add("機台", life.equipmentPool?.count ?? 0)
        add("家庭成員", life.familyMembers?.count ?? 0)
        add("寵物", life.pets.count)
        return out
    }
}

// MARK: - 匯出器

enum UnifiedExporter {
    static func exportJSON(expense: ExpenseStore, finance: FinanceStore, life: LifeStore) -> Data {
        exportJSON(UnifiedExport.build(expense: expense, finance: finance, life: life))
    }

    /// 純 payload 版本：只碰 struct 快照，不觸及 @Published，可安全在背景執行緒呼叫。
    static func exportJSON(_ payload: UnifiedExport) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(payload)) ?? Data()
    }

    static func exportCSV(expense: ExpenseStore, finance: FinanceStore, life: LifeStore) -> String {
        // [v25.568] 財富帳戶清單讀給網頁版的那一包（同一套數字；主執行緒先組好）
        exportCSV(UnifiedExport.build(expense: expense, finance: finance, life: life),
                  accounts: WealthWebFacts.make(life: life, expense: expense, finance: finance))
    }

    /// 純 payload 版本：只碰 struct 快照，不觸及 @Published，可安全在背景執行緒呼叫。
    /// [v25.568] accounts：財富帳戶清單（WealthWebFacts，主執行緒先用 WealthWebFacts.make 組好帶進來；judge §6.9：
    /// 暱稱、銀行、末 4 碼、存摺上、卡的結帳日／截止日，不含完整卡號、帳號、有效期限）。nil＝不寫這一段
    static func exportCSV(_ payload: UnifiedExport, accounts: WealthWebFacts? = nil) -> String {
        let expense = payload.expense
        let finance = payload.finance
        let life = payload.life
        let iso = ISO8601DateFormatter()
        var csv = ""

        // 記帳 - 支出
        csv += "## 支出 (Expenses)\n"
        // [v25.539] 加 fuelLiters（加油加了幾公升，選填；JSON 是 Expense 整筆編碼，自動帶上）
        // [v25.617] 最後多一欄「細項」（地價稅、罰款…；舊欄位一字不變、位置不變）
        // [v25.634] 最後再多兩欄「自己那份」「要還我還沒還」（只有數字、沒有名字；沒分帳＝amount、0；舊欄位一字不變、位置不變）
        csv += "id,title,amount,date,type,category,recurrence,fuelLiters,note,細項,自己那份,要還我還沒還\n"
        let kinds = ExpenseKindIndex(book: expense.expenseKinds ?? ExpenseKindBook())
        let splitIndex = ExpenseSplitIndex(book: expense.expenseSplits ?? ExpenseSplitBook())
        for e in expense.expenses.sorted(by: { $0.date < $1.date }) {
            let fields: [String] = [
                e.id.uuidString,
                esc(e.title),
                String(format: "%.2f", e.amount),
                iso.string(from: e.date),
                e.expenseType.rawValue,
                e.categoryName,
                e.recurrence?.rawValue ?? "",
                e.fuelLiters.map { String(format: "%.2f", $0) } ?? "",
                esc(e.note),
                esc(kinds.kind(of: e)?.kind.raw ?? ""),
                String(format: "%.2f", splitIndex.ownAmount(e)),
                String(format: "%.2f", splitIndex.outstanding(e))
            ]
            csv += fields.joined(separator: ",") + "\n"
        }
        csv += "\n"

        // 記帳 - 收入
        csv += "## 收入 (Incomes)\n"
        csv += "id,title,amount,date,category,period,isFixedSalary,note\n"
        for i in expense.incomes.sorted(by: { $0.date < $1.date }) {
            let fields: [String] = [
                i.id.uuidString,
                esc(i.title),
                String(format: "%.2f", i.amount),
                iso.string(from: i.date),
                i.category.rawValue,
                i.period.rawValue,
                i.isFixedSalary ? "Y" : "N",
                esc(i.note)
            ]
            csv += fields.joined(separator: ",") + "\n"
        }
        csv += "\n"

        // 理財 - 儲蓄險
        csv += "## 儲蓄險 (Savings Insurances)\n"
        csv += "id,name,company,currency,premiumAmount,paymentPeriod,annualRate,startDate,maturityDate,expectedReturn,currentValue,note\n"
        for s in finance.insurances {
            let fields: [String] = [
                s.id.uuidString,
                esc(s.name),
                esc(s.company),
                s.currencyCode,
                String(format: "%.2f", s.premiumAmount),
                s.paymentPeriod.rawValue,
                String(format: "%.4f", s.annualRate),
                iso.string(from: s.startDate),
                iso.string(from: s.maturityDate),
                String(format: "%.2f", s.expectedReturn),
                String(format: "%.2f", s.currentValue),
                esc(s.note)
            ]
            csv += fields.joined(separator: ",") + "\n"
        }
        csv += "\n"

        // 理財 - 股票
        csv += "## 股票 (Stocks)\n"
        csv += "id,symbol,name,purchaseDate,shares,purchasePrice,currentPrice,note\n"
        for s in finance.stocks {
            let fields: [String] = [
                s.id.uuidString,
                esc(s.symbol),
                esc(s.name),
                iso.string(from: s.purchaseDate),
                String(format: "%.4f", s.shares),
                String(format: "%.4f", s.purchasePrice),
                String(format: "%.4f", s.currentPrice),
                esc(s.note)
            ]
            csv += fields.joined(separator: ",") + "\n"
        }
        csv += "\n"

        // 理財 - 汽車
        csv += "## 汽車 (Vehicles)\n"
        // [v25.539] 加成交價（soldPrice）、估值更新日（valueUpdatedAt）：沒填是空白
        csv += "id,name,brand,powerType,purchaseDate,purchasePrice,currentValue,soldDate,soldPrice,valueUpdatedAt,note\n"
        for v in finance.vehicles {
            let fields: [String] = [
                v.id.uuidString,
                esc(v.name),
                esc(v.brand),
                v.powerType.rawValue,
                iso.string(from: v.purchaseDate),
                String(format: "%.2f", v.purchasePrice),
                String(format: "%.2f", v.currentValue),
                v.soldDate.map { iso.string(from: $0) } ?? "",
                v.soldPrice.map { String(format: "%.2f", $0) } ?? "",
                v.valueUpdatedAt.map { iso.string(from: $0) } ?? "",
                esc(v.note)
            ]
            csv += fields.joined(separator: ",") + "\n"
        }
        csv += "\n"

        // 理財 - 房地產
        csv += "## 房地產 (Real Estates)\n"
        csv += "id,name,city,address,purchaseDate,purchasePrice,currentValue,monthlyRental,soldDate,note\n"
        for r in finance.realEstates {
            let fields: [String] = [
                r.id.uuidString,
                esc(r.name),
                esc(r.city),
                esc(r.address),
                iso.string(from: r.purchaseDate),
                String(format: "%.2f", r.purchasePrice),
                String(format: "%.2f", r.currentValue),
                String(format: "%.2f", r.monthlyRental),
                r.soldDate.map { iso.string(from: $0) } ?? "",
                esc(r.note)
            ]
            csv += fields.joined(separator: ",") + "\n"
        }
        csv += "\n"

        // 理財 - 房地產巢狀明細（攤平成多個區段，以 realEstateId 連結回主表）
        if !finance.realEstates.isEmpty {
            csv += "## 房地產-樓層 (RE Floors)\n"
            csv += "realEstateId,realEstateName,floorNumber,area,functions\n"
            for r in finance.realEstates {
                for f in r.floors {
                    csv += [r.id.uuidString, esc(r.name), esc(f.floorNumber),
                            String(format: "%.2f", f.area),
                            esc(f.functions.map { $0.rawValue }.joined(separator: " / "))].joined(separator: ",") + "\n"
                }
            }
            csv += "\n"

            csv += "## 房地產-資產物件 (RE Floor Items)\n"
            csv += "realEstateId,realEstateName,floorNumber,itemPath\n"
            for r in finance.realEstates {
                for f in r.floors {
                    for path in flattenFloorItems(f.items, prefix: "") {
                        csv += [r.id.uuidString, esc(r.name), esc(f.floorNumber), esc(path)].joined(separator: ",") + "\n"
                    }
                }
            }
            csv += "\n"

            csv += "## 房地產-貸款 (RE Mortgages)\n"
            csv += "realEstateId,realEstateName,title,amountPerPeriod,totalPeriods,startDate\n"
            for r in finance.realEstates {
                for m in r.mortgageItems {
                    csv += [r.id.uuidString, esc(r.name), esc(m.title),
                            String(format: "%.2f", m.amount), String(m.totalPeriods),
                            iso.string(from: m.startDate)].joined(separator: ",") + "\n"
                }
            }
            csv += "\n"

            csv += "## 房地產-已支出 (RE Paid Items)\n"
            csv += "realEstateId,realEstateName,title,amount,date\n"
            for r in finance.realEstates {
                for p in r.paidItems {
                    csv += [r.id.uuidString, esc(r.name), esc(p.title),
                            String(format: "%.2f", p.amount), iso.string(from: p.date)].joined(separator: ",") + "\n"
                }
            }
            csv += "\n"

            csv += "## 房地產-變動支出 (RE Variable Expenses)\n"
            csv += "realEstateId,realEstateName,category,name,amount,date\n"
            for r in finance.realEstates {
                for v in r.variableExpenses {
                    csv += [r.id.uuidString, esc(r.name), esc(v.category.rawValue), esc(v.name),
                            String(format: "%.2f", v.amount), iso.string(from: v.date)].joined(separator: ",") + "\n"
                }
            }
            csv += "\n"

            csv += "## 房地產-附屬資產 (RE Property Assets)\n"
            csv += "realEstateId,realEstateName,category,name,brand,floorLocation,amount\n"
            for r in finance.realEstates {
                for a in r.propertyAssets {
                    csv += [r.id.uuidString, esc(r.name), esc(a.category.rawValue), esc(a.name),
                            esc(a.brand), esc(a.floorLocation), String(format: "%.2f", a.amount)].joined(separator: ",") + "\n"
                }
            }
            csv += "\n"

            csv += "## 房地產-土地權狀 (RE Land Deeds)\n"
            csv += "realEstateId,realEstateName,situation,number,area\n"
            for r in finance.realEstates {
                for d in r.landDeeds {
                    csv += [r.id.uuidString, esc(r.name), esc(d.situation), esc(d.number),
                            String(format: "%.2f", d.area)].joined(separator: ",") + "\n"
                }
            }
            csv += "\n"

            csv += "## 房地產-建物權狀 (RE Building Deeds)\n"
            csv += "realEstateId,realEstateName,situation,number,address,completionDate,usage,annex,area\n"
            for r in finance.realEstates {
                for d in r.buildingDeeds {
                    csv += [r.id.uuidString, esc(r.name), esc(d.situation), esc(d.number), esc(d.address),
                            d.completionDate.map { iso.string(from: $0) } ?? "", esc(d.usage), esc(d.annex),
                            String(format: "%.2f", d.area)].joined(separator: ",") + "\n"
                }
            }
            csv += "\n"

            csv += "## 房地產-保險 (RE Insurances)\n"
            csv += "realEstateId,realEstateName,policyNumber,amount\n"
            for r in finance.realEstates {
                for ins in r.insuranceItems {
                    csv += [r.id.uuidString, esc(r.name), esc(ins.policyNumber),
                            String(format: "%.2f", ins.amount)].joined(separator: ",") + "\n"
                }
            }
            csv += "\n"

            csv += "## 房地產-水電瓦斯繳費 (RE Utility Payments)\n"
            // [v25.622] 最後多 5 欄（表、度數、計費期間起迄「2026-07-13」、帳單標記；原本 6 欄一字不變、位置不變）。
            // 度數走 value(for:)（UtilityReadingCSV.columns），讀這份 payload 裡那一包（背景執行緒也安全，不讀 store）
            csv += "realEstateId,realEstateName,type,date,amount,note," + UtilityReadingCSV.extraHeader + "\n"
            let readingIndex = UtilityReadingIndex(book: finance.utilityReadings ?? UtilityReadingBook())
            for r in finance.realEstates {
                let slots = UtilityMeterSlotIndex(r.utilityMeterSlots())
                for u in r.utilityPayments {
                    let x: [String] = UtilityReadingCSV.columns(u, slots: slots, index: readingIndex)
                    csv += [r.id.uuidString, esc(r.name), esc(u.type.rawValue),
                            iso.string(from: u.date), String(format: "%.2f", u.amount), esc(u.note),
                            esc(x[0]), x[1], x[2], x[3], esc(x[4])].joined(separator: ",") + "\n"
                }
            }
            csv += "\n"

            csv += "## 房地產-文件 (RE Documents)\n"
            csv += "realEstateId,realEstateName,displayName,fileName,date,note\n"
            for r in finance.realEstates {
                for d in r.documents {
                    csv += [r.id.uuidString, esc(r.name), esc(d.displayName), esc(d.fileName),
                            iso.string(from: d.date), esc(d.note)].joined(separator: ",") + "\n"
                }
            }
            csv += "\n"

            csv += "## 房地產-電梯保養 (RE Elevator Maintenances)\n"
            csv += "realEstateId,realEstateName,date,hasPhoto\n"
            for r in finance.realEstates {
                for e in r.elevatorMaintenances {
                    csv += [r.id.uuidString, esc(r.name), iso.string(from: e.date),
                            e.photoFileName != nil ? "1" : "0"].joined(separator: ",") + "\n"
                }
            }
            csv += "\n"
        }

        // [v25.568] 財富帳戶清單（不含完整卡號、帳號、有效期限）
        if let accounts {
            csv += accounts.csvSection(esc: { (v: String) -> String in esc(v) })
        }

        // 人生 - 里程碑
        csv += "## 里程碑 (Milestones)\n"
        csv += "id,title,date,category,note\n"
        for m in life.milestones.sorted(by: { $0.date < $1.date }) {
            let fields: [String] = [
                m.id.uuidString,
                esc(m.title),
                iso.string(from: m.date),
                m.category.rawValue,
                esc(m.note)
            ]
            csv += fields.joined(separator: ",") + "\n"
        }

        // 人生 - 配偶協定
        // JSON 匯出／備份整包走 Codable 自動涵蓋；CSV 是逐欄手寫的，要另外補。
        // ⚠️ LifeBundle.familyMembers 是 Optional 陣列。直接 .flatMap 會呼叫到
        //    Optional.flatMap，閉包參數變成整個 [FamilyMember] 而不是單一成員。
        var agreementRows: [(member: FamilyMember, agreement: SpouseAgreement)] = []
        for m in life.familyMembers ?? [] {
            for a in m.agreements ?? [] { agreementRows.append((member: m, agreement: a)) }
        }
        if !agreementRows.isEmpty {
            csv += "\n## 協定 (Agreements)\n"
            csv += "memberId,memberName,title,category,agreedDate,status,party,amount,cadence,detail,note\n"
            let sortedRows = agreementRows.sorted { $0.agreement.agreedDate < $1.agreement.agreedDate }
            for row in sortedRows {
                let m = row.member
                let a = row.agreement
                let fields: [String] = [
                    m.id.uuidString,
                    esc(m.chineseName),
                    esc(a.title),
                    a.category.title,
                    iso.string(from: a.agreedDate),
                    a.status.title,
                    a.party?.title ?? "",
                    a.amount.map { String(Int($0)) } ?? "",
                    a.cadence?.title ?? "",
                    esc(a.detail),
                    esc(a.note)
                ]
                csv += fields.joined(separator: ",") + "\n"
            }
        }

        // 人生 - 兼任職務（含管理頁的四份子資料）
        // JSON 匯出／備份是整包走 Codable，新欄位自動涵蓋；CSV 是逐欄手寫的，
        // 不補在這裡就會變成「JSON 有、CSV 沒有」的靜默落差。
        let sideRoles = life.milestones
            .filter { $0.careerSubCategory == .sideRole }
            .sorted { $0.date < $1.date }
        if !sideRoles.isEmpty {
            csv += "\n## 兼任職務 (Side Roles)\n"
            csv += "id,roleName,org,startDate,endDate,isLead,workspaceEnabled,scope\n"
            for r in sideRoles {
                let fields: [String] = [
                    r.id.uuidString,
                    esc(r.sideRoleName ?? ""),
                    esc(r.sideRoleOrg ?? ""),
                    iso.string(from: r.date),
                    r.sideRoleEndDate.map { iso.string(from: $0) } ?? "",
                    (r.sideRoleIsLead ?? false) ? "1" : "0",
                    (r.sideRoleWorkspaceEnabled ?? false) ? "1" : "0",
                    esc(r.sideRoleScope ?? "")
                ]
                csv += fields.joined(separator: ",") + "\n"
            }

            csv += "\n## 兼任職務待辦 (Side Role Tasks)\n"
            csv += "roleId,roleName,content,assignees,dueDate,isCompleted,completedAt,note,linkedRecords\n"
            for r in sideRoles {
                let memberNames = Dictionary(
                    (r.sideRoleMembers ?? []).map { ($0.id, $0.name) },
                    uniquingKeysWith: { a, _ in a })
                for t in r.sideRoleTasks ?? [] {
                    let assignees = (t.assigneeIds ?? [])
                        .compactMap { memberNames[$0] }
                        .filter { !$0.isEmpty }
                        .joined(separator: "、")
                    // 連結的部屬紀錄：標明是自動建立的分身還是拉進來的既有紀錄，
                    // 匯出檔看得出「這件事在部屬那邊也有一筆」，不會誤以為重複登錄。
                    let linked = (t.links ?? []).map { link -> String in
                        let kind = link.kind == .task ? "任務" : "議程"
                        let origin = link.isAutoCreated ? "自動" : "連結"
                        return "\(kind)/\(origin)/\(link.itemId.uuidString)"
                    }.joined(separator: "、")
                    let fields: [String] = [
                        r.id.uuidString, esc(r.sideRoleName ?? ""), esc(t.content),
                        esc(assignees),
                        t.dueDate.map { iso.string(from: $0) } ?? "",
                        t.isCompleted ? "1" : "0",
                        t.completedAt.map { iso.string(from: $0) } ?? "",
                        esc(t.note), esc(linked)
                    ]
                    csv += fields.joined(separator: ",") + "\n"
                }
            }

            csv += "\n## 兼任職務成員 (Side Role Members)\n"
            csv += "roleId,roleName,name,dutyInRole,contact,note\n"
            for r in sideRoles {
                for m in r.sideRoleMembers ?? [] {
                    let fields: [String] = [
                        r.id.uuidString, esc(r.sideRoleName ?? ""), esc(m.name),
                        esc(m.dutyInRole), esc(m.contact), esc(m.note)
                    ]
                    csv += fields.joined(separator: ",") + "\n"
                }
            }

            csv += "\n## 兼任職務會議 (Side Role Meetings)\n"
            csv += "roleId,roleName,date,topic,attendees,decisions,note\n"
            for r in sideRoles {
                for mt in r.sideRoleMeetings ?? [] {
                    let fields: [String] = [
                        r.id.uuidString, esc(r.sideRoleName ?? ""),
                        iso.string(from: mt.date), esc(mt.topic),
                        esc(mt.attendees.joined(separator: "、")),
                        esc(mt.decisions), esc(mt.note)
                    ]
                    csv += fields.joined(separator: ",") + "\n"
                }
            }

            csv += "\n## 兼任職務重大決議 (Side Role Resolutions)\n"
            csv += "roleId,roleName,date,site,categories,initiator,title,content\n"
            for r in sideRoles {
                for res in r.sideRoleResolutions ?? [] {
                    let fields: [String] = [
                        r.id.uuidString, esc(r.sideRoleName ?? ""),
                        iso.string(from: res.date),
                        esc(res.site),
                        res.categories.joined(separator: "/"),
                        esc(res.initiator),
                        esc(res.title), esc(res.content)
                    ]
                    csv += fields.joined(separator: ",") + "\n"
                }
            }

            csv += "\n## 兼任職務重要日期 (Side Role Key Dates)\n"
            csv += "roleId,roleName,date,title,remindDaysBefore,note\n"
            for r in sideRoles {
                for k in r.sideRoleKeyDates ?? [] {
                    let fields: [String] = [
                        r.id.uuidString, esc(r.sideRoleName ?? ""),
                        iso.string(from: k.date), esc(k.title),
                        k.remindDaysBefore.map(String.init) ?? "",
                        esc(k.note)
                    ]
                    csv += fields.joined(separator: ",") + "\n"
                }
            }
        }

        // 人生 - 運動紀錄（[v25.552]）
        // JSON 匯出／備份走 LifeBundle.workouts 整筆 Codable（路線、分段都在）；CSV 一趟一列，路線只寫點數
        let workoutRows = (life.workouts ?? []).sorted { $0.date < $1.date }
        if !workoutRows.isEmpty {
            csv += "\n## 運動 (Workouts)\n"
            csv += "id,date,endedAt,title,sport,distanceKm,movingMinutes,climbM,kcal,kcalEstimated,source,routePoints,place,healthKitUUID,note\n"
            for w in workoutRows {
                csv += workoutCSVRow(w, iso: iso) + "\n"
            }
        }

        return csv
    }

    /// [v25.552] 運動紀錄的一列（數字跟健康頁同一套：主運動、移動時間、爬升只寫知道的）
    private static func workoutCSVRow(_ w: WorkoutSession, iso: ISO8601DateFormatter) -> String {
        let climb: Double? = w.cardioExercises.first.flatMap { WorkoutFacts.climb($0, in: w) }
        let climbText = climb.map { String(format: "%.0f", $0) } ?? ""
        let kcalText = w.activeEnergyKcal > 0 ? String(format: "%.0f", w.activeEnergyKcal) : ""
        let routeCount = w.firstRouteExercise?.route.count ?? 0
        let endedText = w.endedAt.map { iso.string(from: $0) } ?? ""
        let sourceText = WorkoutFacts.source(of: w)?.rawValue ?? ""
        var fields: [String] = []
        fields.append(w.id.uuidString)
        fields.append(iso.string(from: w.date))
        fields.append(endedText)
        fields.append(esc(w.displayTitle))
        fields.append(w.primarySport.displayName)
        fields.append(String(format: "%.2f", w.totalDistanceKm))
        fields.append(String(format: "%.2f", WorkoutFacts.movingMinutes(w)))
        fields.append(climbText)
        fields.append(kcalText)
        fields.append(w.kcalEstimated == true ? "1" : "0")
        fields.append(sourceText)
        fields.append(String(routeCount))
        fields.append(esc(w.place))
        fields.append(w.healthKitUUID ?? "")
        fields.append(esc(w.note))
        return fields.joined(separator: ",")
    }

    /// 把樓層物件樹攤平成「父 / 子 / 孫」路徑字串（給 CSV 用）
    private static func flattenFloorItems(_ items: [FloorItem], prefix: String) -> [String] {
        var rows: [String] = []
        for it in items {
            let path = prefix.isEmpty ? it.name : "\(prefix) / \(it.name)"
            rows.append(path)
            rows.append(contentsOf: flattenFloorItems(it.children, prefix: path))
        }
        return rows
    }

    private static func esc(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}

// MARK: - 匯入器

enum UnifiedImporter {
    enum Mode {
        case merge
        case replace
    }

    struct ImportResult {
        var expenses: Int = 0
        var incomes: Int = 0
        var insurances: Int = 0
        var stocks: Int = 0
        var vehicles: Int = 0
        var realEstates: Int = 0
        var familyMembers: Int = 0
        var milestones: Int = 0
        var relationships: Int = 0
        var pets: Int = 0
        var schedules: Int = 0
        var businessCards: Int = 0
        var personalEvents: Int = 0
        var orgPeople: Int = 0
        /// [v25.552] 運動紀錄
        var workouts: Int = 0

        /// [v25.670] 檔案讀不懂時，哪一格讀不懂（只寫欄位的路徑，不寫內容）
        var failure: String?

        /// [v25.669] 一筆都沒進來（檔案看不懂、或裡面沒有這幾類）
        var isEmpty: Bool {
            let a = expenses + incomes + insurances + stocks + vehicles
            let b = realEstates + familyMembers + milestones + relationships + pets
            let c = schedules + businessCards + personalEvents + orgPeople + workouts
            return a + b + c == 0
        }

        var summary: String {
            var parts: [String] = []
            if expenses > 0 { parts.append("支出 \(expenses)") }
            if incomes > 0 { parts.append("收入 \(incomes)") }
            if insurances > 0 { parts.append("儲蓄險 \(insurances)") }
            if stocks > 0 { parts.append("股票 \(stocks)") }
            if vehicles > 0 { parts.append("汽車 \(vehicles)") }
            if realEstates > 0 { parts.append("房地產 \(realEstates)") }
            if familyMembers > 0 { parts.append("家庭 \(familyMembers)") }
            if milestones > 0 { parts.append("里程碑 \(milestones)") }
            if relationships > 0 { parts.append("人脈 \(relationships)") }
            if pets > 0 { parts.append("寵物 \(pets)") }
            if schedules > 0 { parts.append("行程 \(schedules)") }
            if businessCards > 0 { parts.append("名片 \(businessCards)") }
            if personalEvents > 0 { parts.append("個人行程 \(personalEvents)") }
            if orgPeople > 0 { parts.append("組織人脈 \(orgPeople)") }
            if workouts > 0 { parts.append("運動 \(workouts)") }
            return parts.isEmpty ? "沒有資料" : parts.joined(separator: "、")
        }
    }

    /// 嘗試匯入統一格式。若失敗則退回舊版（僅支出陣列）
    static func importData(
        data: Data,
        mode: Mode,
        expense: ExpenseStore,
        finance: FinanceStore,
        life: LifeStore
    ) -> ImportResult {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        // [v25.670] 讀不懂時記下是哪一格（最後回傳的「沒有匯入任何資料」會寫出來）
        var unifiedError: Error?
        let decoded: UnifiedExport?
        do {
            decoded = try decoder.decode(UnifiedExport.self, from: data)
        } catch {
            decoded = nil
            unifiedError = error
        }
        if let payload = decoded {
            // [v25.669] 取代（含復原快照）：整份變空是這份檔案要的，三份資料的「整份突然變成 0 筆」存檔檢查這段期間不擋
            guard mode == .replace else {
                return applyUnified(payload, mode: mode, expense: expense, finance: finance, life: life)
            }
            var result = ImportResult()
            expense.allowingEmptySave {
                finance.allowingEmptySave {
                    life.allowingEmptySave {
                        result = applyUnified(payload, mode: mode, expense: expense, finance: finance, life: life)
                    }
                }
            }
            return result
        }

        // 舊版：純支出陣列
        if let legacyExpenses = try? decoder.decode([Expense].self, from: data) {
            var result = ImportResult()
            switch mode {
            case .merge:
                let existing = Set(expense.expenses.map(\.id))
                let add = legacyExpenses.filter { !existing.contains($0.id) }
                expense.expenses.append(contentsOf: add)
                result.expenses = add.count
            case .replace:
                expense.allowingEmptySave { expense.expenses = legacyExpenses }   // [v25.669] 取代不擋
                result.expenses = legacyExpenses.count
            }
            return result
        }

        var none = ImportResult()
        none.failure = unifiedError.map(describeDecodeError) ?? "檔案不是 LifeGood 的備份"
        return none
    }

    /// [v25.670] 讀不懂的那一格：「檔案讀不懂（life › workouts › 第 3 筆 › date）」。只寫欄位名稱和第幾筆，不寫內容
    static func describeDecodeError(_ error: Error) -> String {
        guard let e = error as? DecodingError else { return "檔案讀不懂" }
        func path(_ keys: [CodingKey]) -> String {
            keys.map { k in k.intValue.map { "第 \($0 + 1) 筆" } ?? k.stringValue }.joined(separator: " › ")
        }
        switch e {
        case .typeMismatch(_, let c), .valueNotFound(_, let c), .dataCorrupted(let c):
            let p = path(c.codingPath)
            return p.isEmpty ? "檔案讀不懂（不是 JSON，或檔案不完整）" : "檔案讀不懂（\(p)）"
        case .keyNotFound(let key, let c):
            let p = path(c.codingPath + [key])
            return "檔案少了一格（\(p)）"
        @unknown default:
            return "檔案讀不懂"
        }
    }

    private static func applyUnified(
        _ payload: UnifiedExport,
        mode: Mode,
        expense: ExpenseStore,
        finance: FinanceStore,
        life: LifeStore
    ) -> ImportResult {
        var result = ImportResult()

        // [v25.429] 這份檔案負責哪一塊。
        //
        // 「取代」必須跟著範圍收斂，否則拿一份只有旅遊的檔案去取代，
        // 會把記帳、部屬全部清空——那是使用者絕對沒有要的。原則是：
        // 只換掉這份檔案「擁有」的集合，沒帶到的一律原封不動；
        // 只擁有一部分的（旅遊帶的那幾筆支出、部分類別的里程碑）按 id 覆蓋。
        let scope = payload.exportScope

        switch mode {
        case .replace:
            if scope.ownsAllExpenses {
                let incomingIds = Set(payload.expense.expenses.map(\.id))
                for old in expense.expenses where !incomingIds.contains(old.id) {
                    for name in old.photoFileNames { Expense.deletePhoto(name) }
                }
            }
            // [v25.703] 收入的照片（存在收入關聯那一包，下面整包換掉）：新資料裡沒有的照片檔一起刪，不留孤兒（同上面支出的照片）
            if scope.carriesFinance, let incomingLinks = payload.life.incomeLinks {
                let keep: Set<String> = Set(incomingLinks.flatMap { $0.photoFileNames })
                for l in life.incomeLinks {
                    for name in l.photoFileNames where !keep.contains(name) { Expense.deletePhoto(name) }
                }
            }
            // RealEstate 內嵌的電梯保養/水電繳費/裝潢照片/文件檔案未隨 replace 匯入被清掉的話，
            // 舊檔案會永久留在磁碟上並被 CloudKitManager.uploadAllLocalPhotos() 當成「未上傳的本機照片」
            // 反覆重傳，對齊上面 Expense 的清理方式，只清掉被 replace 淘汰、不在新資料中的 RealEstate。
            let incomingRealEstateIds = scope.carriesFinance
                ? Set(payload.finance.realEstates.map(\.id))
                : Set(finance.realEstates.map(\.id))      // 不碰財務時等於一筆都不淘汰
            for old in finance.realEstates where !incomingRealEstateIds.contains(old.id) {
                for up in old.utilityPayments {
                    for name in up.photoFileNames { UtilityPayment.deletePhoto(name) }
                }
                for rp in old.renovationPhotos {
                    for name in rp.photoFileNames { RenovationPhoto.deletePhoto(name) }
                }
                for em in old.elevatorMaintenances {
                    em.photoFileNames.forEach { ElevatorMaintenance.deletePhoto($0) }
                }
                for doc in old.documents {
                    RealEstateDocument.deleteDocument(doc.fileName)
                }
            }
            // FamilyMember 內嵌的兒女記錄照片／家庭相簿照片、BusinessCard／OrgPerson 各自的
            // 大頭照，若未隨 replace 匯入被清掉，同樣會變成孤兒檔案並被
            // CloudKitManager.uploadAllLocalPhotos() 當成「未上傳的本機照片」反覆重傳，
            // 對齊上面 Expense／RealEstate 的清理方式；三者皆為 optional 欄位，只在匯入檔
            // 實際帶有該類資料（下方才會整批覆蓋本機）時才清理，避免匯入檔未帶該類別時
            // 誤刪本機既有照片。
            if scope.carriesPersonal, let members = payload.life.familyMembers {
                let incomingMemberIds = Set(members.map(\.id))
                for old in life.familyMembers where !incomingMemberIds.contains(old.id) {
                    for record in old.childRecords {
                        if let name = record.photoFileName { ChildRecord.deletePhoto(name) }
                    }
                    for photo in old.familyPhotos {
                        if let name = photo.photoFileName { FamilyAlbumPhoto.deletePhoto(name) }
                    }
                }
            }
            if scope.carriesCareer, let cards = payload.life.businessCards {
                let incomingCardIds = Set(cards.map(\.id))
                for old in life.businessCards where !incomingCardIds.contains(old.id) {
                    if let name = old.photoFileName { BusinessCard.deletePhoto(name) }
                }
            }
            if scope.carriesCareer, let people = payload.life.orgPeople {
                let incomingPeopleIds = Set(people.map(\.id))
                for old in life.orgPeople where !incomingPeopleIds.contains(old.id) {
                    if let name = old.photoFileName { OrgPerson.deletePhoto(name) }
                }
            }
            // expense／life 各自的多筆屬性指派原本各自觸發一次 save()（ExpenseStore 每次
            // 都把 expenses+incomes 兩份一起重編碼；LifeStore 每次都把全部 13 個集合一起重編碼），
            // 還原/覆蓋整批匯入時最多分別造成 2 次與 13 次完全重複的編碼與畫面重繪；
            // 比照 GradeTitleView 既有的 withBatch 用法，改成各自只存檔一次。
            expense.withBatch {
                if scope.ownsAllExpenses {
                    expense.expenses = payload.expense.expenses
                    expense.incomes = payload.expense.incomes
                    if let rates = payload.expense.currencyRates { expense.currencyRates = rates }
                } else if scope.carriesSomeExpenses {
                    // 只帶了一部分（旅遊關聯的那幾筆）：按 id 覆蓋，
                    // 其餘的支出不是這份檔案管的，一筆都不能動
                    let incoming = Set(payload.expense.expenses.map(\.id))
                    expense.expenses = expense.expenses.filter { !incoming.contains($0.id) }
                        + payload.expense.expenses
                }
            }
            // [v25.615] 細項：備份裡有才換（舊備份沒有＝不動本機的）。整批記帳歸這份檔案管才整包換；旅遊那幾筆照 id 換
            if let kb = payload.expense.expenseKinds {
                if scope.ownsAllExpenses {
                    ExpenseKindStore.shared.importReplacingAll(kb)
                } else if scope.carriesSomeExpenses {
                    ExpenseKindStore.shared.importReplacing(ids: Set(payload.expense.expenses.map(\.id)), with: kb)
                }
            }
            // [v25.634] 分帳：同上（備份裡有才換；整批記帳歸這份檔案管才整包換；旅遊那幾筆照 id 換）
            if let sb = payload.expense.expenseSplits {
                if scope.ownsAllExpenses {
                    ExpenseSplitStore.shared.importReplacingAll(sb)
                } else if scope.carriesSomeExpenses {
                    ExpenseSplitStore.shared.importReplacing(ids: Set(payload.expense.expenses.map(\.id)), with: sb)
                }
            }
            if scope.carriesFinance {
                finance.insurances = payload.finance.insurances
                finance.stocks = payload.finance.stocks
                finance.vehicles = payload.finance.vehicles
                finance.realEstates = payload.finance.realEstates
            }
            // [v25.622] 度數：備份裡有才換（舊備份沒有＝不動本機的）；理財整批歸這份檔案管才換
            if scope.carriesFinance, let rb = payload.finance.utilityReadings {
                UtilityReadingStore.shared.importReplacingAll(rb)
            }
            life.withBatch {
                // 里程碑是職涯、財富、旅行、家庭混在一起的一個集合，
                // 部分範圍的檔案只換掉自己那幾類，其他類別留著
                if let cats = scope.milestoneCategories {
                    life.milestones = life.milestones.filter { !cats.contains($0.category) }
                        + payload.life.milestones
                } else {
                    life.milestones = payload.life.milestones
                }
                if scope.carriesPersonal {
                    if let profile = payload.life.profile { life.profile = profile }
                    if let members = payload.life.familyMembers { life.familyMembers = members }
                    life.relationships = payload.life.relationships
                    life.pets = payload.life.pets
                    life.schedules = payload.life.schedules
                    if let hp = payload.life.healthProfile { life.healthProfile = hp }
                    if let events = payload.life.personalEvents { life.personalEvents = events }
                    if let cl = payload.life.calendarEventLinks { life.calendarEventLinks = cl }   // [v25.707] 舊備份沒有（nil）就不動本機的
                    if let ft = payload.life.familyTasks { life.familyTasks = ft }
                    // [v25.552] 運動紀錄：舊備份沒有這個欄位（nil）就不動本機的，免得還原舊備份把運動清光
                    if let w = payload.life.workouts { life.workouts = w }
                    // [v25.553] 健康頁的設定：舊備份沒有（nil）就不動本機的
                    if let wp = payload.life.workoutPrefs { life.workoutPrefs = wp }
                    // [v25.554] Apple 健康的帳：舊備份沒有（nil）就不動本機的
                    if let hl = payload.life.workoutHealthLedger { life.workoutHealthLedger = hl }
                    // [v25.557] 請假週：舊備份沒有（nil）就不動本機的
                    if let lb = payload.life.workoutLeave { life.workoutLeave = lb }
                }
                if scope.carriesCareer {
                    if let subs = payload.life.subordinates { life.subordinates = subs }
                    if let depts = payload.life.departments { life.departments = depts }
                    if let gts = payload.life.gradeTitles { life.gradeTitles = gts }
                    if let cards = payload.life.businessCards { life.businessCards = cards }
                    if let people = payload.life.orgPeople { life.orgPeople = people }
                    if let pool = payload.life.equipmentPool { life.equipmentPool = pool }
                    if let es = payload.life.equipmentStatus { life.equipmentStatus = es }   // [v25.643] 舊備份沒有（nil）就不動本機的
                    if let el = payload.life.equipmentLogs { life.equipmentLogs = el }       // [v25.691] 同上
                    if let ek = payload.life.equipmentLogKinds { life.equipmentLogKinds = ek }   // [v25.691] 同上
                    if let ea = payload.life.equipmentAlarmSubjects { life.equipmentAlarmSubjects = ea }   // [v25.697] 同上
                    if let oo = payload.life.oneOnOneTalks { life.oneOnOneTalks = oo }   // [v25.705] 同上
                    // 舊格式備份的機台在各部屬身上——覆蓋匯入後立刻搬進機台池
                    life.migrateLegacyEquipmentsToPool()
                }
                if scope.carriesTrips, let plans = payload.life.tripPlans {
                    life.tripPlans = plans
                }
                // [v25.563] 財富帳本：舊備份沒有（nil）就不動本機的
                if scope.carriesFinance, let wb = payload.life.wealthBook {
                    life.wealthBook = wb
                }
                // [v25.566] 定存：舊備份沒有（nil）就不動本機的
                if scope.carriesFinance, let wd = payload.life.wealthDeposits {
                    life.wealthDeposits = wd
                }
                // [v25.568] 號碼密文：舊備份沒有（nil）就不動本機的
                if scope.carriesFinance, let wv = payload.life.wealthVault {
                    life.wealthVault = wv
                }
                // [v25.575] 定期轉帳：舊備份沒有（nil）就不動本機的
                if scope.carriesFinance, let wt = payload.life.wealthTransfers {
                    life.wealthTransfers = wt
                }
                // [v25.702] 信用卡的哩程／紅利換算：舊備份沒有（nil）就不動本機的
                if scope.carriesFinance, let cr = payload.life.cardRewards {
                    life.cardRewards = cr
                }
                // [v25.703] 收入關聯房子、車子＋照片：舊備份沒有（nil）就不動本機的
                if scope.carriesFinance, let il = payload.life.incomeLinks {
                    life.incomeLinks = il
                }
                // [v25.589] 轉組織 v0b：交出去時已逾期的帳：舊備份沒有（nil）就不動本機的
                if scope.carriesCareer, let oh = payload.life.orgHandoffs {
                    life.orgHandoffs = oh
                }
                // [v25.590] 轉組織 v1a-1：交接單：舊備份沒有（nil）就不動本機的
                if scope.carriesCareer, let om = payload.life.orgMoves {
                    life.orgMoves = om
                }
                // [v25.598] 轉組織 v5：組織重整、我自己調動：舊備份沒有（nil）就不動本機的
                if scope.carriesCareer, let rb = payload.life.orgReorgs {
                    life.orgReorgs = rb
                }
                // [v25.599] 職能雷達 v1a-1：職能項目設定、評分：舊備份沒有（nil）就不動本機的
                if scope.carriesCareer, let cs = payload.life.competencySetup {
                    life.competencySetup = cs
                }
                if scope.carriesCareer, let cr = payload.life.competencyRatings {
                    life.competencyRatings = cr
                }
            }

            result.expenses = payload.expense.expenses.count
            result.incomes = payload.expense.incomes.count
            result.insurances = payload.finance.insurances.count
            result.stocks = payload.finance.stocks.count
            result.vehicles = payload.finance.vehicles.count
            result.realEstates = payload.finance.realEstates.count
            result.familyMembers = payload.life.familyMembers?.count ?? 0
            result.milestones = payload.life.milestones.count
            result.relationships = payload.life.relationships.count
            result.pets = payload.life.pets.count
            result.schedules = payload.life.schedules.count
            result.businessCards = payload.life.businessCards?.count ?? 0
            result.personalEvents = payload.life.personalEvents?.count ?? 0
            result.orgPeople = payload.life.orgPeople?.count ?? 0
            result.workouts = scope.carriesPersonal ? (payload.life.workouts?.count ?? 0) : 0

        case .merge:
            // expense／life 的多筆屬性合併原本各自散落多處、各自觸發一次 save()（ExpenseStore
            // 每次都把 expenses+incomes 一起重編碼；LifeStore 每次都把全部 13 個集合一起重編碼），
            // 合併匯入一份涵蓋多類別的備份時會造成多次完全重複的編碼與畫面重繪；
            // 比照 GradeTitleView 既有的 withBatch 用法，改成各自只存檔一次（finance 的
            // 4 個集合各自獨立存檔互不重疊，不受此問題影響，維持原樣）。
            expense.withBatch {
                if let rates = payload.expense.currencyRates {
                    let newRates = mergeItems(existing: expense.currencyRates, incoming: rates)
                    expense.currencyRates.append(contentsOf: newRates)
                }
                let newExpenses = mergeItems(existing: expense.expenses, incoming: payload.expense.expenses)
                expense.expenses.append(contentsOf: newExpenses)
                result.expenses = newExpenses.count

                let newIncomes = mergeItems(existing: expense.incomes, incoming: payload.expense.incomes)
                expense.incomes.append(contentsOf: newIncomes)
                result.incomes = newIncomes.count
            }
            // [v25.615] 細項：照 id 合併（同一筆取後改的、墓碑勝過比它舊的；一樣新留本機的）
            if let kb = payload.expense.expenseKinds {
                ExpenseKindStore.shared.importMerging(kb)
            }
            // [v25.634] 分帳：一個人一個人合（還款聯集；一樣新留本機的）
            if let sb = payload.expense.expenseSplits {
                ExpenseSplitStore.shared.importMerging(sb)
            }

            life.withBatch {
                // 個人檔案為單一物件：合併模式僅在本機尚無資料時填入，避免匯入別人的備份就把
                // 自己的姓名/生日等個人資料覆蓋掉；比照下方健康檔案既有的合併寫法。
                if let profile = payload.life.profile, life.profile.isEmpty { life.profile = profile }
                // 健康檔案為單一物件：合併模式僅在本機尚無資料時填入，避免覆蓋既有健康檔案
                if let hp = payload.life.healthProfile, life.healthProfile.isEmpty { life.healthProfile = hp }
                if let members = payload.life.familyMembers {
                    // 既有成員（同 id）過去整筆被 mergeItems 丟棄，導致對方備份裡的疫苗接種、
                    // 兒女記錄等子項目在合併模式下永遠進不來；比照下方部屬（subordinates）的
                    // 深度合併寫法：既有成員補進新的子項目、不存在的成員整筆新增。
                    var arr = life.familyMembers
                    var addedMembers = 0
                    for inc in members {
                        if let idx = arr.firstIndex(where: { $0.id == inc.id }) {
                            var m = arr[idx]
                            appendNewByID(&m.childRecords, inc.childRecords)
                            appendNewByID(&m.dailyRecords, inc.dailyRecords)
                            appendNewByID(&m.familyEvents, inc.familyEvents)
                            appendNewByID(&m.familyPhotos, inc.familyPhotos)
                            // 疫苗接種：同一劑次（scheduleId）本機已有紀錄則保留本機，
                            // 僅補上本機缺少的施打日期/備註；本機沒有的劑次整筆帶入。
                            for v in inc.vaccinations {
                                if let vi = m.vaccinations.firstIndex(where: { $0.scheduleId == v.scheduleId }) {
                                    if m.vaccinations[vi].administeredDate == nil, let d = v.administeredDate {
                                        m.vaccinations[vi].administeredDate = d
                                    }
                                    if m.vaccinations[vi].note.isEmpty, !v.note.isEmpty {
                                        m.vaccinations[vi].note = v.note
                                    }
                                } else {
                                    m.vaccinations.append(v)
                                }
                            }
                            // 基本欄位僅在本機空缺時補上，不覆蓋本機既有資料
                            if m.birthday == nil { m.birthday = inc.birthday }
                            if m.birthYear == nil { m.birthYear = inc.birthYear }
                            arr[idx] = m
                        } else {
                            arr.append(inc)
                            addedMembers += 1
                        }
                    }
                    life.familyMembers = arr
                    result.familyMembers = addedMembers
                }

                let newMs = mergeItems(existing: life.milestones, incoming: payload.life.milestones)
                life.milestones.append(contentsOf: newMs)
                result.milestones = newMs.count

                let newRel = mergeItems(existing: life.relationships, incoming: payload.life.relationships)
                life.relationships.append(contentsOf: newRel)
                result.relationships = newRel.count

                let newPets = mergeItems(existing: life.pets, incoming: payload.life.pets)
                life.pets.append(contentsOf: newPets)
                result.pets = newPets.count

                let newSchs = mergeItems(existing: life.schedules, incoming: payload.life.schedules)
                life.schedules.append(contentsOf: newSchs)
                result.schedules = newSchs.count

                if let subs = payload.life.subordinates {
                    // 既有部屬：補進新的子項目（班表/任務/會議/報告/紀錄）；不存在的部屬整筆新增
                    var arr = life.subordinates
                    let cal = Calendar.current
                    // [v25.587 轉組織 v0a③] 任務、週報、會議的 id 已經在本機任何一位部屬身上就不補（見檔尾 HeldSubordinateItemIds）
                    var held = HeldSubordinateItemIds(arr)
                    for inc in subs {
                        if let idx = arr.firstIndex(where: { $0.id == inc.id }) {
                            var s = arr[idx]
                            appendNewByID(&s.records,  inc.records)
                            // [v25.587 轉組織 v0a③] 原本：appendNewByID(&s.meetings／tasks／weeklyReports, …)（只看這一位身上有沒有）
                            HeldSubordinateItemIds.appendNew(&s.meetings, inc.meetings, held: &held.meetings)
                            HeldSubordinateItemIds.appendNew(&s.tasks,    inc.tasks,    held: &held.tasks)
                            HeldSubordinateItemIds.appendNew(&s.weeklyReports, inc.weeklyReports, held: &held.reports)
                            appendNewByID(&s.equipments, inc.equipments)
                            var existingShiftDays = Set(s.shifts.map { cal.startOfDay(for: $0.date) })
                            // [v25.591 轉組織 v1a-2] 交接單交出去、清掉的那幾天不補回原人（judge §2.4；要退回這一件：刪 handed 與 continue 那一行）
                            let handed = OrgMoveIndex.handedShiftDays[s.id] ?? []
                            for sh in inc.shifts {
                                let day = cal.startOfDay(for: sh.date)
                                if handed.contains(OrgMovePlan.dayKey(sh.date)) { continue }
                                if !existingShiftDays.contains(day) {
                                    s.shifts.append(sh)
                                    existingShiftDays.insert(day)
                                }
                            }
                            if s.plantArea.isEmpty, !inc.plantArea.isEmpty { s.plantArea = inc.plantArea }
                            if s.joinDate == nil { s.joinDate = inc.joinDate }
                            arr[idx] = s
                        } else {
                            // [v25.587 轉組織 v0a③] 本機沒有的部屬整筆加回：已經在別人身上的任務、週報、會議拿掉（原本：arr.append(inc)）
                            var add = inc
                            held.stripHeld(&add)
                            arr.append(add)
                        }
                    }
                    life.subordinates = arr
                }

                if let depts = payload.life.departments {
                    let newDepts = mergeItems(existing: life.departments, incoming: depts)
                    life.departments.append(contentsOf: newDepts)
                }

                if let gts = payload.life.gradeTitles {
                    let newGts = mergeItems(existing: life.gradeTitles, incoming: gts)
                    life.gradeTitles.append(contentsOf: newGts)
                }

                if let cards = payload.life.businessCards {
                    let newCards = mergeItems(existing: life.businessCards, incoming: cards)
                    life.businessCards.append(contentsOf: newCards)
                    result.businessCards = newCards.count
                }

                if let events = payload.life.personalEvents {
                    let newEvents = mergeItems(existing: life.personalEvents, incoming: events)
                    life.personalEvents.append(contentsOf: newEvents)
                    result.personalEvents = newEvents.count
                }
                // [v25.707] 我的行事曆 ↔ 部屬任務、會議：照 id＋updatedAt 合併（同 iCloud；拿掉連結的墓碑比舊的那份新就贏）
                if let cl = payload.life.calendarEventLinks {
                    let merged = CalendarEventLink.merged(life.calendarEventLinks, cl)
                    if merged != life.calendarEventLinks { life.calendarEventLinks = merged }
                }

                if let people = payload.life.orgPeople {
                    let newPeople = mergeItems(existing: life.orgPeople, incoming: people)
                    life.orgPeople.append(contentsOf: newPeople)
                    result.orgPeople = newPeople.count
                }

                if let ft = payload.life.familyTasks {
                    let newTasks = mergeItems(existing: life.familyTasks, incoming: ft)
                    life.familyTasks.append(contentsOf: newTasks)
                }

                if let pool = payload.life.equipmentPool {
                    let newEq = mergeItems(existing: life.equipmentPool, incoming: pool)
                    life.equipmentPool.append(contentsOf: newEq)
                }

                if let plans = payload.life.tripPlans {
                    let newPlans = mergeItems(existing: life.tripPlans, incoming: plans)
                    life.tripPlans.append(contentsOf: newPlans)
                }

                // [v25.552] 運動紀錄：同一筆（同 id）留本機的（本機可能編輯過、寫過 Apple 健康編號），沒有的整筆加進來
                if let w = payload.life.workouts {
                    let newW = mergeItems(existing: life.workouts, incoming: w)
                    life.workouts.append(contentsOf: newW)
                    result.workouts = newW.count
                }
                // [v25.553] 健康頁的設定是單一物件：合併只在本機什麼都沒設過時帶進來（同健康檔案的寫法）
                if let wp = payload.life.workoutPrefs, life.workoutPrefs.isEmpty { life.workoutPrefs = wp }
                // [v25.554] Apple 健康的帳：兩邊的清單取聯集（不再帶進來的編號不會因為合併而少掉）
                if let hl = payload.life.workoutHealthLedger {
                    let merged = life.workoutHealthLedger.merged(with: hl)
                    if merged != life.workoutHealthLedger { life.workoutHealthLedger = merged }
                }
                // [v25.557] 請假週：兩邊取聯集
                if let lb = payload.life.workoutLeave {
                    let merged = life.workoutLeave.merged(with: lb)
                    if merged != life.workoutLeave { life.workoutLeave = merged }
                }
                // [v25.563] 財富帳本：本機有的設定留本機的、本機沒有的帶進來；說明過的事取聯集
                if let wb = payload.life.wealthBook {
                    let merged = life.wealthBook.merged(with: wb)
                    if merged != life.wealthBook { life.wealthBook = merged }
                }
                // [v25.566] 定存：同一個 id 留本機的、本機沒有的帶進來
                if let wd = payload.life.wealthDeposits {
                    let merged = life.wealthDeposits.merged(with: wd)
                    if merged != life.wealthDeposits { life.wealthDeposits = merged }
                }
                // [v25.568] 號碼密文：本機有的留本機的、本機沒有的帶進來
                if let wv = payload.life.wealthVault {
                    let merged = life.wealthVault.merged(with: wv)
                    if merged != life.wealthVault { life.wealthVault = merged }
                }
                // [v25.575] 定期轉帳：照 id 合併（同一條取最後改的新的、同一期的註記取新的、墓碑勝過比它舊的；一樣新留本機的）
                if let wt = payload.life.wealthTransfers {
                    let merged = life.wealthTransfers.merged(with: wt)
                    if merged != life.wealthTransfers { life.wealthTransfers = merged }
                }
                // [v25.702] 信用卡的哩程／紅利換算：照 id＋updatedAt 合併（同 iCloud；〔不換算了〕的墓碑比舊的新就贏）
                if let cr = payload.life.cardRewards {
                    let merged = CardRewardRule.merged(life.cardRewards, cr)
                    if merged != life.cardRewards { life.cardRewards = merged }
                }
                // [v25.703] 收入關聯房子、車子＋照片：照 id＋updatedAt 合併（同 iCloud）
                if let il = payload.life.incomeLinks {
                    let merged = IncomeLink.merged(life.incomeLinks, il)
                    if merged != life.incomeLinks { life.incomeLinks = merged }
                }
                // [v25.589] 轉組織 v0b：交出去時已逾期的帳：照 id 取聯集（一筆寫下去就不再改，兩邊一樣）
                if let oh = payload.life.orgHandoffs {
                    let merged = life.orgHandoffs.merged(with: oh)
                    if merged != life.orgHandoffs { life.orgHandoffs = merged }
                }
                // [v25.590] 轉組織 v1a-1：交接單：逐張、逐列合併（同一列取後改的；同 iCloud）
                if let om = payload.life.orgMoves {
                    let merged = life.orgMoves.merged(with: om)
                    if merged != life.orgMoves { life.orgMoves = merged }
                }
                // [v25.598] 轉組織 v5：組織重整、我自己調動：照 id 各取後改的（同 iCloud）
                if let rb = payload.life.orgReorgs {
                    let merged = life.orgReorgs.merged(with: rb)
                    if merged != life.orgReorgs { life.orgReorgs = merged }
                }
                // [v25.599] 職能雷達 v1a-1：設定照 id 各取後改的、評分同一張逐格合併（同 iCloud；一樣新留本機的）
                if let cs = payload.life.competencySetup {
                    let merged = life.competencySetup.merged(with: cs)
                    if merged != life.competencySetup { life.competencySetup = merged }
                }
                if let cr = payload.life.competencyRatings {
                    let merged = life.competencyRatings.merged(with: cr)
                    if merged != life.competencyRatings { life.competencyRatings = merged }
                }
                // [v25.643] 機台停用：照 id＋updatedAt 合併（同 iCloud）
                if let es = payload.life.equipmentStatus {
                    let merged = EquipmentStatus.merged(life.equipmentStatus, es)
                    if merged != life.equipmentStatus { life.equipmentStatus = merged }
                }
                // [v25.691] 機台時間軸的自訂紀錄、項目設定：照 id＋updatedAt 合併（同 iCloud；刪掉的墓碑比舊的那份新就贏）
                if let el = payload.life.equipmentLogs {
                    let merged = EquipmentLog.merged(life.equipmentLogs, el)
                    if merged != life.equipmentLogs { life.equipmentLogs = merged }
                }
                if let ek = payload.life.equipmentLogKinds {
                    let merged = EquipmentLogKind.merged(life.equipmentLogKinds, ek)
                    if merged != life.equipmentLogKinds { life.equipmentLogKinds = merged }
                }
                // [v25.697] 機台警報的主旨：照 id＋updatedAt 合併（同 iCloud；清掉的那份比舊的新就贏）
                if let ea = payload.life.equipmentAlarmSubjects {
                    let merged = EquipmentAlarmSubject.merged(life.equipmentAlarmSubjects, ea)
                    if merged != life.equipmentAlarmSubjects { life.equipmentAlarmSubjects = merged }
                }
                // [v25.705] 員工 One on One：照 id＋updatedAt 合併（同 iCloud；刪掉的墓碑比舊的那份新就贏）
                if let oo = payload.life.oneOnOneTalks {
                    let merged = OneOnOneRecord.merged(life.oneOnOneTalks, oo)
                    if merged != life.oneOnOneTalks { life.oneOnOneTalks = merged }
                }
                // 舊格式備份的機台上面 appendNewByID 進了部屬的 equipments——搬進機台池
                life.migrateLegacyEquipmentsToPool()
            }

            let newIns = mergeItems(existing: finance.insurances, incoming: payload.finance.insurances)
            finance.insurances.append(contentsOf: newIns)
            result.insurances = newIns.count

            // 股票：既有股票（同 id）補進新的交易/股利子項目，不存在的股票整筆新增；
            // 比照上方家庭成員/部屬的深度合併寫法，避免另一台裝置新增的交易紀錄在合併模式下被丟棄。
            var stockArr = finance.stocks
            var newStockCount = 0
            for inc in payload.finance.stocks {
                if let idx = stockArr.firstIndex(where: { $0.id == inc.id }) {
                    var s = stockArr[idx]
                    // 併入前先把「僅有彙總欄位、無逐筆交易」的舊資料補種成原始買入，
                    // 否則下方重算會把本機既有持股當成 0 蓋掉（同型呼叫序見 StockDetailView）
                    s.seedTransactionsFromLegacyIfNeeded()
                    let beforeTx = s.transactions.count
                    let beforeDiv = s.dividends.count
                    appendNewByID(&s.transactions, inc.transactions)
                    appendNewByID(&s.dividends, inc.dividends)
                    if s.transactions.count != beforeTx || s.dividends.count != beforeDiv {
                        // 有實際併入新交易/股利才重算 shares/均價/已售出狀態——
                        // 過去漏了這步，卡片內交易變多、外層清單股數卻停在合併前舊值。
                        // 計數有成長保證 transactions/dividends 非空，重算不會誤清舊欄位。
                        s.recomputeFromTransactions()
                    }
                    stockArr[idx] = s
                } else {
                    stockArr.append(inc)
                    newStockCount += 1
                }
            }
            finance.stocks = stockArr
            result.stocks = newStockCount

            // 車輛：既有車輛補進新的定期/變動支出子項目，不存在的車輛整筆新增。
            var vehicleArr = finance.vehicles
            var newVehicleCount = 0
            for inc in payload.finance.vehicles {
                if let idx = vehicleArr.firstIndex(where: { $0.id == inc.id }) {
                    var v = vehicleArr[idx]
                    appendNewByID(&v.fixedExpenses, inc.fixedExpenses)
                    appendNewByID(&v.variableExpenses, inc.variableExpenses)
                    appendNewByID(&v.photoRecords, inc.photoRecords)
                    vehicleArr[idx] = v
                } else {
                    vehicleArr.append(inc)
                    newVehicleCount += 1
                }
            }
            finance.vehicles = vehicleArr
            result.vehicles = newVehicleCount

            // 房地產：既有房地產（同 id）過去整筆被 mergeItems 丟棄，導致對方備份新增的水電繳費、
            // 裝潢照片、文件等子項目在合併模式下永遠進不來，附件位元組又已被 FullBackup.restore
            // 無條件寫入磁碟，造成沒有任何項目指向的孤兒檔案；改為既有房地產補進新的子項目。
            var reArr = finance.realEstates
            var newRECount = 0
            for inc in payload.finance.realEstates {
                if let idx = reArr.firstIndex(where: { $0.id == inc.id }) {
                    var re = reArr[idx]
                    appendNewByID(&re.mortgageItems, inc.mortgageItems)
                    appendNewByID(&re.paidItems, inc.paidItems)
                    appendNewByID(&re.variableExpenses, inc.variableExpenses)
                    appendNewByID(&re.elevatorMaintenances, inc.elevatorMaintenances)
                    appendNewByID(&re.landDeeds, inc.landDeeds)
                    appendNewByID(&re.buildingDeeds, inc.buildingDeeds)
                    appendNewByID(&re.floors, inc.floors)
                    appendNewByID(&re.insuranceItems, inc.insuranceItems)
                    appendNewByID(&re.propertyAssets, inc.propertyAssets)
                    appendNewByID(&re.utilityPayments, inc.utilityPayments)
                    appendNewByID(&re.extraMeters, inc.extraMeters)
                    appendNewByID(&re.renovationPhotos, inc.renovationPhotos)
                    appendNewByID(&re.documents, inc.documents)
                    reArr[idx] = re
                } else {
                    reArr.append(inc)
                    newRECount += 1
                }
            }
            finance.realEstates = reArr
            result.realEstates = newRECount
            // [v25.622] 度數：照 id 合併（同一期取後改的、墓碑勝過比它舊的；一樣新留本機的）
            if scope.carriesFinance, let rb = payload.finance.utilityReadings {
                UtilityReadingStore.shared.importMerging(rb)
            }
        }

        // [v25.568] 匯入的是 v7 以前的備份（號碼還是明碼）：照新版第一次打開那樣搬成密文（這台封不了的整筆不動，下次再搬）
        life.migrateWealthSecrets()
        return result
    }

    private static func mergeItems<T: Identifiable>(existing: [T], incoming: [T]) -> [T] {
        let existingIDs = Set(existing.map(\.id))
        return incoming.filter { !existingIDs.contains($0.id) }
    }

    /// 只補進 dst 中不存在（依 id）的項目；家庭成員與部屬深度合併共用。
    private static func appendNewByID<T: Identifiable>(_ dst: inout [T], _ src: [T]) {
        let ids = Set(dst.map(\.id))
        dst.append(contentsOf: src.filter { !ids.contains($0.id) })
    }
}

// MARK: - 單獨匯出：部屬資料（含班表 / 任務 / 會議 / 請假等紀錄）

struct SubordinateExport: Codable {
    var kind: String = "subordinates"   // 供匯入時辨識檔案類型
    var version: String = "1"
    var exportDate: Date = Date()
    var subordinates: [Subordinate]
    var departments: [Department]?      // 一併帶出被參照的部門 / 職等，匯入後仍能正確顯示
    var gradeTitles: [GradeTitle]?
}

enum SubordinateExporter {
    static func exportJSON(life: LifeStore) -> Data {
        exportJSON(SubordinateExport(
            subordinates: life.subordinates,
            departments: life.departments,
            gradeTitles: life.gradeTitles
        ))
    }

    /// 純 payload 版本：只碰 struct 快照，不觸及 @Published，可安全在背景執行緒呼叫。
    static func exportJSON(_ payload: SubordinateExport) -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return (try? enc.encode(payload)) ?? Data()
    }
}

enum SubordinateImporter {
    struct Result {
        var added = 0
        var updated = 0
        var recordsMerged = 0
        var meetingsMerged = 0
        var tasksMerged = 0
        var reportsMerged = 0
        var shiftsMerged = 0
        var departmentsAdded = 0
        var gradeTitlesAdded = 0
        var summary: String {
            "新增 \(added) 人、更新 \(updated) 人；班別 +\(shiftsMerged)、任務 +\(tasksMerged)、會議 +\(meetingsMerged)、報告 +\(reportsMerged)、紀錄 +\(recordsMerged)"
        }
    }

    /// 從 JSON 內容判斷是否為「部屬資料」匯出檔（kind == "subordinates"）
    static func isSubordinateExport(_ data: Data) -> Bool {
        struct Probe: Codable { var kind: String? }
        return (try? JSONDecoder().decode(Probe.self, from: data))?.kind == "subordinates"
    }

    static func importData(data: Data, mode: UnifiedImporter.Mode, life: LifeStore) -> Result {
        var r = Result()
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let payload = try? dec.decode(SubordinateExport.self, from: data) else { return r }

        // 部門／職等／部屬最多各觸發一次 life.subordinates/departments/gradeTitles 的指派，
        // 每次都各自觸發 LifeStore.save() 把全部 13 個集合一起重編碼；比照 UnifiedImporter
        // 既有的 withBatch 用法，整段包起來只存檔一次。
        life.withBatch {
            // 部門 / 職等：補進缺少的（依 id），讓部屬參照能正確顯示
            if let depts = payload.departments {
                let ids = Set(life.departments.map(\.id))
                let add = depts.filter { !ids.contains($0.id) }
                if !add.isEmpty { life.departments.append(contentsOf: add); r.departmentsAdded = add.count }
            }
            if let gts = payload.gradeTitles {
                let ids = Set(life.gradeTitles.map(\.id))
                let add = gts.filter { !ids.contains($0.id) }
                if !add.isEmpty { life.gradeTitles.append(contentsOf: add); r.gradeTitlesAdded = add.count }
            }

            switch mode {
            case .replace:
                life.subordinates = payload.subordinates
                r.added = payload.subordinates.count

            case .merge:
                var subs = life.subordinates
                // [v25.587 轉組織 v0a③] 任務、週報、會議的 id 已經在本機任何一位部屬身上就不補（見檔尾 HeldSubordinateItemIds）
                var held = HeldSubordinateItemIds(subs)
                for inc in payload.subordinates {
                    // 對應現有部屬：先比 id，再退而求其次比「同名同部門」
                    let idx = subs.firstIndex(where: { $0.id == inc.id })
                        ?? subs.firstIndex(where: { !inc.name.isEmpty && $0.name == inc.name && $0.department == inc.department })
                    if let idx = idx {
                        var s = subs[idx]
                        r.recordsMerged  += appendNew(&s.records,  inc.records)
                        // [v25.587 轉組織 v0a③] 原本：appendNew(&s.meetings／tasks／weeklyReports, …)（只看這一位身上有沒有）；
                        // 「任務 +N」只算真的補進來的
                        r.meetingsMerged += HeldSubordinateItemIds.appendNew(&s.meetings, inc.meetings, held: &held.meetings)
                        r.tasksMerged    += HeldSubordinateItemIds.appendNew(&s.tasks,    inc.tasks,    held: &held.tasks)
                        r.reportsMerged  += HeldSubordinateItemIds.appendNew(&s.weeklyReports, inc.weeklyReports, held: &held.reports)
                        // [v25.591 轉組織 v1a-2] 交接單交出去、清掉的那幾天不補回原人（要退回這一件：改回 appendNewShifts(&s.shifts, inc.shifts)）
                        let handedDays = OrgMoveIndex.handedShiftDays[s.id] ?? []
                        r.shiftsMerged   += appendNewShifts(&s.shifts, inc.shifts.filter { !handedDays.contains(OrgMovePlan.dayKey($0.date)) })
                        _ = appendNew(&s.equipments, inc.equipments)
                        if s.plantArea.isEmpty, !inc.plantArea.isEmpty { s.plantArea = inc.plantArea }
                        if s.joinDate == nil { s.joinDate = inc.joinDate }
                        subs[idx] = s
                        r.updated += 1
                    } else {
                        // [v25.587 轉組織 v0a③] 整筆新增：已經在別人身上的任務、週報、會議拿掉（原本：subs.append(inc)）
                        var add = inc
                        held.stripHeld(&add)
                        subs.append(add); r.added += 1
                    }
                }
                life.subordinates = subs   // withBatch 內：與其餘 department/gradeTitle 變更合併只存檔一次
            }
            // 匯入資料若帶有舊格式的部屬機台（equipments），搬進機台池
            life.migrateLegacyEquipmentsToPool()
        }
        return r
    }

    /// 依 id 加入現有陣列中尚未存在的項目，回傳新增筆數
    private static func appendNew<T: Identifiable>(_ arr: inout [T], _ incoming: [T]) -> Int {
        let ids = Set(arr.map(\.id))
        let add = incoming.filter { !ids.contains($0.id) }
        arr.append(contentsOf: add)
        return add.count
    }

    /// 班別以「同一天」去重：該天已有班別就保留現有、不覆蓋
    private static func appendNewShifts(_ arr: inout [SubordinateShift], _ incoming: [SubordinateShift]) -> Int {
        let cal = Calendar.current
        var existingDays = Set(arr.map { cal.startOfDay(for: $0.date) })
        var added = 0
        for sh in incoming {
            let day = cal.startOfDay(for: sh.date)
            if !existingDays.contains(day) {
                arr.append(sh)
                existingDays.insert(day)
                added += 1
            }
        }
        return added
    }
}

// MARK: - [v25.587 轉組織 v0a③] 合併匯入：同一筆不在兩個人身上

/// 合併匯入舊備份時，任務、週報、會議的 id **已經在本機任何一位部屬身上**就不補——
/// 不然一筆一筆移交出去的那件，會在原人身上「長回來」（同一件兩個人各一筆）。
/// 不用查交接單：同一個 id 本來就只該在一個人身上。紀錄、執掌設備（舊格式）、班照舊（班的規則是 v1a）。
/// 用在兩處：UnifiedImporter 的合併（完整備份／職涯匯入）、SubordinateImporter.importData 的 .merge（單獨匯入部屬資料檔）。
/// 「取代」模式不經過這裡。
/// （要退回這一件：兩個呼叫點改回 appendNewByID／appendNew，整筆新增的那一位改回直接 append，這個型別可以刪掉。）
fileprivate struct HeldSubordinateItemIds {
    var tasks: Set<UUID>
    var meetings: Set<UUID>
    var reports: Set<UUID>

    init(_ subs: [Subordinate]) {
        tasks = Set(subs.flatMap { $0.tasks.map(\.id) })
        meetings = Set(subs.flatMap { $0.meetings.map(\.id) })
        reports = Set(subs.flatMap { $0.weeklyReports.map(\.id) })
        // [v25.590 轉組織 v1a-1] 交接單上〔不要了〕的任務、週報也當成「已經有了」：舊備份不把它們補回原人身上（judge §2.4、C15）。
        //（要退回這一件：刪掉這兩行。）
        tasks.formUnion(OrgMoveIndex.droppedItemIds)
        reports.formUnion(OrgMoveIndex.droppedItemIds)
    }

    /// 只補 held 裡沒有的；補進來的記進 held（同一份備份兩個人都有同一筆時只補第一個）。回傳補了幾筆
    @discardableResult
    static func appendNew<T: Identifiable>(_ dst: inout [T], _ src: [T],
                                           held: inout Set<UUID>) -> Int where T.ID == UUID {
        var added: [T] = []
        for x in src where !held.contains(x.id) {
            added.append(x)
            held.insert(x.id)   // 同一份備份裡同一個 id 出現兩次也只補一次
        }
        dst.append(contentsOf: added)
        return added.count
    }

    /// 本機沒有的部屬整筆加回來時：身上已經在別人那邊的任務、週報、會議拿掉，剩下的記進 held
    mutating func stripHeld(_ s: inout Subordinate) {
        let t = tasks, m = meetings, r = reports
        s.tasks.removeAll { t.contains($0.id) }
        s.meetings.removeAll { m.contains($0.id) }
        s.weeklyReports.removeAll { r.contains($0.id) }
        for x in s.tasks { tasks.insert(x.id) }
        for x in s.meetings { meetings.insert(x.id) }
        for x in s.weeklyReports { reports.insert(x.id) }
    }
}
