import SwiftUI
import MapKit
import UIKit

// MARK: - 旅遊地圖
// 資料來源：變動支出「娛樂」分類且已附經緯度的紀錄。
// 以「項目名稱|地址」聚合成去過的地點，撒點於地圖，並依台灣縣市分組呈現足跡。
// 沿用美食地圖（FoodMapView）驗證過的 MapKit / 照片顯示模式，主題色改為娛樂紫。

// MARK: - 美化紀錄（TravelMapView）2026-07
// [2026-07 v1] 首次美化方向（對齊已完成美化的 FoodMapView 娛樂紫姊妹頁規格，
// 拉齊兩頁視覺均值）：
//   1. 金額顯示改用共用 Double.ntdWanString（FinanceModels.swift），支援「萬 / 億」
//      量級自動切換（原本 TravelMapView 與 TravelSpotDetailSheet 各自維護一份只到
//      「萬」量級的 fmtShort/decimalFormatter，已移除重複程式碼），避免旅遊花費達億
//      量級時顯示過長。
//   2. statsCard／headerCard 英雄卡：補齊三顆散景裝飾圓 + 頂部玻璃光澤覆層
//      （LinearGradient [.white.opacity(0.18)→.clear] top→center），對齊
//      FoodMapView.statsCard／headerCard v3 三圓散景規格；加入 spring 進場動畫
//      （statsCardAppeared／cardAppeared），總花費大字補上 contentTransition(.numericText())。
//   3. spotRow：44pt 圖示圓補上陰影；新增「最近造訪」calendar 圖示膠囊徽章
//      （tertiarySystemFill），對齊 FoodMapView.restaurantRow 規格；金額改用主題紫
//      強調色 + contentTransition。
//   4. visitsSection 列行：34pt 圖示圓補齊 stroke 邊框；日期改為膠囊徽章樣式；
//      加入交錯淡入 + 向上進場動畫（visitsAppeared），對齊 StockDetailView
//      transactionsSection / FoodMapView.visitsSection stagger 規格。
//   5. companionCard 圖示圓補上漸層 + 陰影 + 邊框，姓名文字加入自適應縮放，避免長
//      姓名截斷。
//   6. 關閉按鈕維持 topBarLeading（左側），符合全 App 一致慣例。
//   7. 未變動任何地圖標註、資料聚合（aggregates／spotsByCity／cityOptions）、篩選
//      或排序等既有商業邏輯。
// [2026-07 v2] emptyOverlay／chip 補齊與 FoodMapView 姊妹頁仍缺的兩處均值差距：
//   8. emptyOverlay 原本只是單層 fill 圓配 0.94↔1.08 呼吸縮放，且「有照片」篩選導致
//      零筆時仍顯示「還沒有旅遊足跡／在娛樂支出記錄地點…」，會誤導使用者以為完全沒
//      記錄過，其實只是篩選條件太嚴。改為 photoOnly 感知：篩選中→灰階圖示 + 「目前
//      沒有附照片的地點／關閉右上角『有照片』開關可查看全部地點」提示且不做脈衝
//      （對齊 FoodMapView.emptyOverlay isPhotoFilter 分支）；真正尚無足跡→升級為
//      雙層脈衝光環 + 漸層底圓 + 細邊框，並改用可取消的 Task 排程（onAppear 先取消
//      前一個再排新的、onDisappear 一併取消歸零），對齊 FoodMapView／LifeOverviewView
//      既有雙層光環空狀態規格。背景改用 .ultraThinMaterial 圓角卡片，取代原本貼在地
//      圖上的不透明 systemGroupedBackground 色塊，深色模式下更自然融入地圖底色。
//   9. chip()：scaleEffect(isSelected ? 1.04 : 1.0) 缺少對應 .animation(value:)，切換
//      期間／縣市篩選時膠囊是瞬間跳變而非彈簧回彈，與姊妹頁 FoodMapView.chip 的
//      .spring(response:0.26, dampingFraction:0.72) 規格不一致；補上同款動畫修飾。
//   純視覺與空狀態文案調整，地圖標註、資料聚合、篩選或排序等既有商業邏輯完全未變動。
// [2026-07 v3] TravelAlbumSheet 空狀態補齊最後一處均值差距：
//   10. 原本用系統原生 ContentUnavailableView（純圖示 + 文字，無動畫），與本檔案
//       emptyOverlay 已升級的雙層脈衝光環規格不一致。改為 albumEmptyState：同款雙層
//       脈衝光環 + 漸層底圓 + 細邊框 + .ultraThinMaterial 圓角卡片，並用可取消的
//       Task 排程管理脈衝（onAppear 排程、onDisappear 取消歸零，避免 sheet 反覆開關
//       時重疊多個計時任務）。純視覺調整，相簿照片彙整（entries／photoNames 展開）
//       邏輯完全未變動。
//   純視覺與空狀態文案調整，地圖標註、資料聚合、篩選或排序等既有商業邏輯完全未變動。
// [2026-07 v4] 補上 v3 留下的待辦：listSheet／citySection 已於 FoodMapView v7 追上同款
//   圓角卡＋分隔線規格（兩姊妹頁已對齊，不再需要調整）；改為補齊真正剩下的空狀態缺口——
//   listSheet 內 spots 為空（多為 photoOnly「有照片」篩選到 0 筆，但 bottomOverlay「地點
//   清單」按鈕不受此篩選影響、仍可點開）時，原本 sortPicker 下方是一片空白，未提示原因。
//   新增 spotsListEmptyState：對齊 FoodMapView.restaurantListEmptyState 圓角卡規格，文案
//   沿用 emptyOverlay isPhotoFilter 分支用語，讓地圖層／清單 sheet 層兩處空狀態說法一致。
//   純視覺與空狀態文案調整，spotsByCity／排序等既有商業邏輯完全未變動。
// [2026-07 v5] sortPicker 互動元件統一：
//   11. listSheet 排序控制項原本是系統 .segmented Picker，是全 App／同型姊妹頁
//       FoodMapView.listSheet 排序功能唯一還在用系統元件的一處（FoodMapView 已改用
//       水平捲動 chip 列），兩姊妹頁清單 sheet 上半部視覺語言不一致。改為 ScrollView(.horizontal)
//       + 既有 chip() 助手（本檔案城市／期間篩選已在用，帶 spring(0.26/0.72) 選中動畫），
//       spacing/padding 對齊 FoodMapView 排序 chip 列規格（spacing 8、水平 padding 12）。
//       sort／FoodMapSort 綁定與排序邏輯（sortedSpots／spotsByCity）完全未變動，純互動
//       元件外觀替換。
//   （下次美化本檔案時，可從這裡接著找其他可統一之處，或轉往其他仍留有待辦的畫面）

// MARK: - 台灣縣市解析（自地址字串推斷縣市）

enum TravelCityParser {
    /// 依「臺」正規化後可比對到的縣市（含直轄市與縣市）。
    static let names: [String] = [
        "基隆市", "臺北市", "新北市", "桃園市", "新竹市", "新竹縣", "苗栗縣",
        "臺中市", "彰化縣", "南投縣", "雲林縣", "嘉義市", "嘉義縣", "臺南市",
        "高雄市", "屏東縣", "宜蘭縣", "花蓮縣", "臺東縣", "澎湖縣", "金門縣", "連江縣"
    ]

    /// 從地址推斷縣市；找不到回傳空字串。會把「台」正規化為「臺」以相容兩種寫法。
    static func parse(_ address: String?) -> String {
        guard let address, !address.isEmpty else { return "" }
        let normalized = address.replacingOccurrences(of: "台", with: "臺")
        return names.first { normalized.contains($0) } ?? ""
    }
}

// MARK: - 旅遊地點聚合資料

struct TravelSpotAggregate: Identifiable {
    let id: String              // 以「名稱|地址」作 stable key
    let name: String
    let address: String
    let city: String            // 解析自地址；未知為 ""
    let coordinate: CLLocationCoordinate2D
    let visits: [Expense]

    var visitCount: Int { visits.count }
    var totalSpent: Double { visits.reduce(0) { $0 + $1.amount } }
    var averageSpent: Double { visitCount > 0 ? totalSpent / Double(visitCount) : 0 }
    var lastVisit: Date? { visits.map(\.date).max() }
    var photoNames: [String] { visits.flatMap { $0.photoFileNames } }

    /// 最常一起同行的家人 / 同伴
    var topCompanion: String? {
        var counts: [String: Int] = [:]
        for exp in visits {
            guard let raw = exp.diningMember, !raw.isEmpty else { continue }
            for name in raw.components(separatedBy: CharacterSet(charactersIn: ",、，"))
                .map({ $0.trimmingCharacters(in: .whitespaces) }) where !name.isEmpty {
                counts[name, default: 0] += 1
            }
        }
        return counts.max(by: { $0.value < $1.value })?.key
    }
}

// MARK: - 主畫面

struct TravelMapView: View {
    @EnvironmentObject var expenseStore: ExpenseStore
    /// [v25.399] 旅遊規劃的資料放在 LifeStore（這頁其餘內容來自 expenseStore 的娛樂支出）
    @EnvironmentObject var lifeStore: LifeStore
    @StateObject private var locationProvider = LocationProvider.shared
    /// [v25.454] 點旅遊的跨裝置通知進來時，要打開哪一份行程
    @ObservedObject private var deepLink = DeepLinkRouter.shared

    private let accent = Color(red: 0.68, green: 0.40, blue: 1.00)   // 娛樂紫

    @State private var range: FoodMapRange = .all
    @State private var sort: FoodMapSort = .visits
    @State private var selectedCity: String? = nil        // nil = 全部縣市
    @State private var selectedSpot: TravelSpotAggregate?
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var hasCenteredInitially = false
    @State private var showListSheet = false
    @State private var showAlbumSheet = false
    @State private var showPlanSheet = false
    @State private var photoOnly = false
    @State private var emptyIconPulse = false
    @State private var emptyIconPulseTask: Task<Void, Never>?
    @State private var statsCardAppeared = false

    var body: some View {
        let spots = aggregates
        return NavigationStack {
            ZStack(alignment: .topLeading) {
                mapContent(spots)

                topOverlay
                    .padding(.top, 8)
                    .padding(.horizontal, 10)

                bottomOverlay(count: spots.count)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.horizontal, 12)
                    // [v25.663] Apple 地圖左下角的「法律資訊」不能被蓋住（地圖的使用規定）：卡片底下留 34pt
                    .padding(.bottom, 34)

                if spots.isEmpty {
                    emptyOverlay
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                LocationProvider.shared.requestIfNeeded()
                tryInitialCenter(spots)
                openPlanSheetIfRequested()
            }
            // [v25.454] 通知點進來：先把「旅遊規劃」這張 sheet 掀開，
            // 裡面的 TripPlanListView 再接手打開那一份行程（它才有 openPlanId）。
            // 這裡刻意不取走 pendingTripPlanId——取走了下一層就沒東西可讀。
            .onChange(of: deepLink.pendingTripPlanId) { _, _ in openPlanSheetIfRequested() }
            .onChange(of: locationProvider.lastLocation) { _, _ in tryInitialCenter(spots) }
            .onChange(of: spots.count) { _, _ in tryInitialCenter(spots) }
            .sheet(item: $selectedSpot) { spot in
                TravelSpotDetailSheet(spot: spot)
                    .environmentObject(expenseStore)
                    .appStores()
            }
            .sheet(isPresented: $showListSheet) { listSheet(spots).appStores() }
            .sheet(isPresented: $showPlanSheet) {
                TripPlanListView()
                    .environmentObject(lifeStore)
                    .environmentObject(expenseStore)
                    .appStores()
            }
            .sheet(isPresented: $showAlbumSheet) {
                // [模板化] 改用共用 MapAlbumSheet（旅遊/美食/醫療三地圖共用），
                // 新增依地點/依月份分組切換與摘要列；照片彙整邏輯不變
                MapAlbumSheet(
                    title: "旅遊相簿",
                    accent: accent,
                    emptyTitle: "還沒有旅遊照片",
                    emptyHint: "在「娛樂」變動支出記錄時附上照片，\n或在旅遊規劃的景點裡加照片，\n這裡就會集結成相簿。",
                    items: albumItems
                )
                .appStores()
            }
        }
    }

    // MARK: - 相簿

    /// 旅遊相簿要收哪些照片。
    ///
    /// [v25.439] 兩個來源，因為「去過哪裡」本來就有兩條記錄路徑：
    ///   • 娛樂變動支出附的照片（這一頁其餘內容的來源）
    ///   • 旅遊規劃景點裡加的照片
    /// 以前只收前者，於是同一趟旅行的照片被拆成兩半——行程裡拍的在行程的相本，
    /// 記帳時拍的在這裡，兩邊都不完整。相簿的意義就是收攏，所以兩邊都要進來。
    ///
    /// 一律依「地點名稱」分組，所以同一家店在記帳與行程各留過照片時會併在一起——
    /// 那本來就是同一個地方。
    private var albumItems: [AlbumPhotoItem] {
        // ⚠️ 用 aggregates 而不是 spots：spots 是 body 裡的一個區域變數
        //（let spots = aggregates），computed property 看不到它
        var items = aggregates.flatMap { spot in
            spot.visits.flatMap { v in
                v.photoFileNames.map {
                    AlbumPhotoItem(id: $0, url: Expense.photoURL(for: $0),
                                   group: spot.name, date: v.date)
                }
            }
        }
        for plan in lifeStore.tripPlans {
            // timeline 每次取用都重算，一趟取一次就好
            for slot in plan.timeline where !slot.stop.photoFileNames.isEmpty {
                for name in slot.stop.photoFileNames {
                    items.append(AlbumPhotoItem(
                        // 景點照片與支出照片存在不同資料夾，萬一撞名，
                        // 相簿的 id 不能跟著撞
                        id: "trip-" + name,
                        url: TripStop.photoURL(name),
                        group: slot.stop.displayName,
                        // 打過卡就用真正到的時間，沒有就用排程推算的那天
                        date: slot.stop.actualArrival ?? slot.arrival))
                }
            }
        }
        return items
    }

    // MARK: - 地圖底層

    private func mapContent(_ spots: [TravelSpotAggregate]) -> some View {
        let maxCount = spots.map(\.visitCount).max() ?? 1
        return Map(position: $cameraPosition) {
            ForEach(spots) { spot in
                Annotation(spot.name, coordinate: spot.coordinate) {
                    Button {
                        selectedSpot = spot
                    } label: {
                        let sz = pinSize(spot.visitCount, maxCount: maxCount)
                        ZStack {
                            Circle()
                                .fill(pinColor(spot.visitCount))
                                .frame(width: sz, height: sz)
                                .shadow(radius: 2)
                            Text("\(spot.visitCount)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .ignoresSafeArea(edges: .bottom)
    }

    // MARK: - 上層 overlay：標題 + 期間 + 縣市篩選

    private var topOverlay: some View {
        let cities = cityOptions
        return HStack(alignment: .top, spacing: 8) {
            Text("旅遊地圖")
                .font(.subheadline.weight(.bold))
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .shadow(color: .black.opacity(0.12), radius: 3, y: 1)

            VStack(alignment: .leading, spacing: 4) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(FoodMapRange.allCases) { r in
                            chip(r.rawValue, isSelected: range == r) { range = r }
                        }
                    }
                }
                if !cities.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            chip("全部縣市", isSelected: selectedCity == nil) { selectedCity = nil }
                            ForEach(cities, id: \.self) { city in
                                chip(city, isSelected: selectedCity == city) {
                                    selectedCity = (selectedCity == city) ? nil : city
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 下層：清單、相簿、規劃、只看有照片（一張卡片四格）
    //
    // [v25.663] 使用者：這排排版不好，小畫面手機更看不出有按鈕。原本是可以橫捲的膠囊列（v25.416），
    // 第三顆〔旅遊規劃〕被捲到外面、只露出一個字，又被釘在右邊的〔有照片〕蓋住。
    // 改成一張卡片裡四格等寬（圖示在上、字在下）：最窄的手機也一次看得到四顆，不用捲。

    private func bottomOverlay(count: Int) -> some View {
        MapBottomDock(accent: accent, items: [
            MapDockItem(id: "list", icon: "list.bullet.rectangle", title: "地點清單",
                        badge: "\(count)", voiceOver: "地點清單，\(count) 個地點") { showListSheet = true },
            MapDockItem(id: "album", icon: "photo.stack", title: "旅遊相簿") { showAlbumSheet = true },
            // [v25.399] 這頁其他按鈕看的是「去過」的地方，這顆看的是「要去」的地方
            MapDockItem(id: "plan", icon: "map", title: "旅遊規劃",
                        badge: lifeStore.tripPlans.isEmpty ? nil : "\(lifeStore.tripPlans.count)",
                        voiceOver: lifeStore.tripPlans.isEmpty
                            ? "旅遊規劃" : "旅遊規劃，\(lifeStore.tripPlans.count) 份行程") { showPlanSheet = true },
            // 這一格是篩選開關不是入口：開著時整格上色
            MapDockItem(id: "photo", icon: photoOnly ? "photo.fill" : "photo", title: "只看有照片",
                        toggleOn: photoOnly, voiceOver: "只看有照片的地點") { photoOnly.toggle() },
        ])
    }

    // MARK: - 空狀態（雙層脈衝光環 + 漸層底圓，photoOnly 篩選中另用灰階提示不做脈衝）

    private var emptyOverlay: some View {
        let isPhotoFilter = photoOnly
        return VStack(spacing: 14) {
            ZStack {
                if !isPhotoFilter {
                    // 外層脈衝光環
                    Circle()
                        .stroke(accent.opacity(emptyIconPulse ? 0 : 0.25), lineWidth: 1.5)
                        .frame(width: 100, height: 100)
                        .scaleEffect(emptyIconPulse ? 1.35 : 1.0)
                        .animation(.easeOut(duration: 2.0).repeatForever(autoreverses: false), value: emptyIconPulse)
                    // 內層脈衝光環（延遲 0.3s 製造波紋層次）
                    Circle()
                        .stroke(accent.opacity(emptyIconPulse ? 0 : 0.13), lineWidth: 1)
                        .frame(width: 100, height: 100)
                        .scaleEffect(emptyIconPulse ? 1.60 : 1.0)
                        .animation(.easeOut(duration: 2.0).delay(0.3).repeatForever(autoreverses: false), value: emptyIconPulse)
                }
                Circle()
                    .fill(
                        LinearGradient(
                            colors: isPhotoFilter
                                ? [Color(.systemFill), Color(.secondarySystemFill)]
                                : [accent.opacity(0.85), accent.opacity(0.50)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 60, height: 60)
                    .overlay(Circle().stroke(.white.opacity(isPhotoFilter ? 0 : 0.30), lineWidth: 0.75))
                Image(systemName: isPhotoFilter ? "photo" : "airplane.departure")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(isPhotoFilter ? Color.secondary : Color.white)
            }
            .onAppear {
                emptyIconPulseTask?.cancel()
                emptyIconPulse = false
                guard !isPhotoFilter else { return }
                emptyIconPulseTask = Task {
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    guard !Task.isCancelled else { return }
                    emptyIconPulse = true
                }
            }
            // [除錯] photoOnly 切換不會改變外層 ZStack 的身分，單靠 onAppear/onDisappear
            // 不會在篩選切換時重觸發；空清單時來回切一次「有照片」篩選會讓脈衝動畫永久
            // 停止（對齊 FoodMapView.emptyOverlay 的既有修法，改用 onChange 明確驅動）。
            .onChange(of: photoOnly) { _, filtering in
                emptyIconPulseTask?.cancel()
                emptyIconPulse = false
                if !filtering {
                    emptyIconPulseTask = Task {
                        try? await Task.sleep(nanoseconds: 300_000_000)
                        guard !Task.isCancelled else { return }
                        emptyIconPulse = true
                    }
                }
            }
            .onDisappear {
                emptyIconPulseTask?.cancel()
                emptyIconPulse = false
            }

            Text(isPhotoFilter ? "目前沒有附照片的地點" : "還沒有旅遊足跡")
                .font(.headline)
            Text(isPhotoFilter
                 ? "關閉下方的「只看有照片」可查看全部地點"
                 : "在「娛樂」變動支出記錄時選擇地點（並可附照片），\n這裡就會標出你去過的地方。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 28)
        .padding(.horizontal, 24)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.14), radius: 14, y: 4)
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 清單 sheet（統計卡 + 依縣市分組）

    private func listSheet(_ spots: [TravelSpotAggregate]) -> some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    AnyView(statsCard(spots))
                    sortPicker
                    if spots.isEmpty {
                        spotsListEmptyState
                    } else {
                        ForEach(spotsByCity(spots), id: \.city) { group in
                            AnyView(citySection(group.city, items: group.items))
                        }
                    }
                }
                .padding(.vertical, 16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("旅遊清單")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("關閉") { showListSheet = false }
                }
            }
        }
    }

    private var sortPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(FoodMapSort.allCases) { s in
                    chip(s.rawValue, isSelected: sort == s) { sort = s }
                }
            }
            .padding(.horizontal, 12)
        }
    }

    /// listSheet 篩選後（多為 photoOnly「有照片」開關）0 筆時的卡片式提示，
    /// 對齊 FoodMapView.restaurantListEmptyState 圓角卡規格；文案沿用 emptyOverlay
    /// isPhotoFilter 分支用語，讓兩個空狀態（地圖層／清單 sheet 層）說法一致。
    private var spotsListEmptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: photoOnly ? "photo" : "figure.walk.circle")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.tertiary)
            Text(photoOnly ? "目前沒有附照片的地點" : "還沒有旅遊足跡")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if photoOnly {
                Text("關閉下方的「只看有照片」可查看全部地點")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
        .padding(.horizontal)
    }

    private func citySection(_ city: String, items: [TravelSpotAggregate]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "mappin.and.ellipse").font(.caption).foregroundStyle(accent)
                // [v25.520] 縣市名過長改跑馬燈（原本折行）
                MarqueeText(city).font(.subheadline.weight(.bold))
                Spacer()
                Text("\(items.count) 個地點")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(accent.opacity(0.10)).clipShape(Capsule())
                    .overlay(Capsule().stroke(accent.opacity(0.22), lineWidth: 0.75))
            }
            .padding(.horizontal).padding(.top, 12).padding(.bottom, 8)

            ForEach(Array(items.enumerated()), id: \.element.id) { idx, spot in
                Button {
                    showListSheet = false
                    // 等 sheet 關閉再開另一張詳細 sheet，避免同一 run loop 內兩個 sheet
                    // 的關閉／開啟互相搶跑，對齊 FoodMapView 同型修復。
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        selectedSpot = spot
                    }
                } label: {
                    AnyView(spotRow(spot))
                }
                .buttonStyle(.plain)
                if idx < items.count - 1 { Divider().padding(.leading, 60) }
            }
        }
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(.separator).opacity(0.12), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        .padding(.horizontal)
    }

    private func spotRow(_ spot: TravelSpotAggregate) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [accent.opacity(0.22), accent.opacity(0.08)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 44, height: 44)
                    .shadow(color: accent.opacity(0.22), radius: 6, x: 0, y: 3)
                Circle().stroke(accent.opacity(0.22), lineWidth: 0.75).frame(width: 44, height: 44)
                Image(systemName: "figure.walk").font(.system(size: 17, weight: .semibold)).foregroundStyle(accent)
            }
            VStack(alignment: .leading, spacing: 4) {
                // [v25.520] 地點名稱過長改跑馬燈（原本切成「…」）
                MarqueeText(spot.name.isEmpty ? "未命名地點" : spot.name)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                HStack(spacing: 5) {
                    Text("造訪 \(spot.visitCount) 次")
                        .font(.caption2.weight(.semibold)).foregroundStyle(accent)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(accent.opacity(0.10)).clipShape(Capsule())
                        .overlay(Capsule().stroke(accent.opacity(0.22), lineWidth: 0.6))
                    if let last = spot.lastVisit {
                        HStack(spacing: 3) {
                            Image(systemName: "calendar").font(.system(size: 8, weight: .medium))
                            Text(fmtRelative(last)).font(.system(size: 9, weight: .medium))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color(.tertiarySystemFill)).clipShape(Capsule())
                    }
                    if !spot.photoNames.isEmpty {
                        Label("\(spot.photoNames.count)", systemImage: "photo")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(spot.totalSpent.ntdWanString)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.42, green: 0.16, blue: 0.82))
                    .contentTransition(.numericText())
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    // MARK: - 統計英雄卡（娛樂紫漸層）

    private func statsCard(_ spots: [TravelSpotAggregate]) -> some View {
        let total = spots.reduce(0) { $0 + $1.totalSpent }
        let visits = spots.reduce(0) { $0 + $1.visitCount }
        let cityCount = Set(spots.map(\.city).filter { !$0.isEmpty }).count
        let mostVisited = spots.max(by: { $0.visitCount < $1.visitCount })

        return VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("旅遊足跡紀錄").font(.caption).foregroundStyle(.white.opacity(0.80))
                    Text(total.ntdWanString)
                        .heroBigValueFont()
                        .foregroundStyle(.white).minimumScaleFactor(0.6).lineLimit(1)
                        .contentTransition(.numericText())
                }
                Spacer()
                Text("\(spots.count) 個地點")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 11).padding(.vertical, 5)
                    .background(.white.opacity(0.22)).clipShape(Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.35), lineWidth: 0.75))
                    .foregroundStyle(.white)
            }
            HStack(spacing: 0) {
                HeroKpiCell(label: "造訪總次", value: "\(visits) 次", icon: "figure.walk")
                HeroKpiDivider()
                HeroKpiCell(label: "足跡縣市", value: "\(cityCount) 個", icon: "map.fill")
                HeroKpiDivider()
                HeroKpiCell(label: "最常去", value: mostVisited?.name ?? "—", icon: "star.fill")
            }
            .padding(.vertical, 10)
            .background(.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .padding(.top, 12)
        }
        .padding(.horizontal, 20).padding(.vertical, 18)
        .heroCardShell(card: .travelMapStats)
        .padding(.horizontal)
        .opacity(statsCardAppeared ? 1 : 0)
        .offset(y: statsCardAppeared ? 0 : 20)
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.78)) {
                statsCardAppeared = true
            }
        }
        .onDisappear { statsCardAppeared = false }
    }


    private func chip(_ text: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 11).padding(.vertical, 6)
                .background(isSelected ? AnyShapeStyle(accent) : AnyShapeStyle(.ultraThinMaterial))
                .foregroundStyle(isSelected ? .white : .primary)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(.primary.opacity(isSelected ? 0 : 0.08), lineWidth: 0.6))
                .scaleEffect(isSelected ? 1.04 : 1.0)
                .shadow(color: .black.opacity(isSelected ? 0.14 : 0), radius: 3, y: 1)
        }
        .buttonStyle(.plain)
        // 補上選中彈簧動畫，對齊 FoodMapView.chip 規格，避免膠囊縮放瞬間跳變
        .animation(.spring(response: 0.26, dampingFraction: 0.72), value: isSelected)
    }

    // MARK: - 通知點進來

    /// [v25.454] 有待開的行程就把「旅遊規劃」掀開。
    /// 已經開著的時候不重設——重設會讓 sheet 關了再開。
    private func openPlanSheetIfRequested() {
        guard deepLink.pendingTripPlanId != nil, !showPlanSheet else { return }
        showPlanSheet = true
    }

    // MARK: - 地圖初始置中

    private func tryInitialCenter(_ spots: [TravelSpotAggregate]) {
        guard !hasCenteredInitially else { return }
        if let loc = locationProvider.lastLocation {
            cameraPosition = .region(MKCoordinateRegion(
                center: loc.coordinate, latitudinalMeters: 10000, longitudinalMeters: 10000))
            hasCenteredInitially = true
            return
        }
        guard !spots.isEmpty else { return }
        let lats = spots.map(\.coordinate.latitude)
        let lons = spots.map(\.coordinate.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else { return }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        let span = MKCoordinateSpan(
            latitudeDelta: max(0.01, (maxLat - minLat) * 1.4),
            longitudeDelta: max(0.01, (maxLon - minLon) * 1.4))
        cameraPosition = .region(MKCoordinateRegion(center: center, span: span))
        hasCenteredInitially = true
    }

    // MARK: - 資料聚合

    private var entertainmentExpensesWithLocation: [Expense] {
        expenseStore.expenses.filter { exp in
            exp.expenseType == .variable
            && exp.variableCategory == .entertainment
            && exp.placeLatitude != nil
            && exp.placeLongitude != nil
            && range.contains(exp.date)
        }
    }

    private var aggregates: [TravelSpotAggregate] {
        let groups = Dictionary(grouping: entertainmentExpensesWithLocation) { exp in
            "\(exp.title)|\(exp.placeAddress ?? "")"
        }
        var all: [TravelSpotAggregate] = groups.compactMap { key, exps in
            guard let first = exps.first,
                  let lat = first.placeLatitude,
                  let lon = first.placeLongitude else { return nil }
            return TravelSpotAggregate(
                id: key,
                name: first.title,
                address: first.placeAddress ?? "",
                city: TravelCityParser.parse(first.placeAddress),
                coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                visits: exps)
        }
        if photoOnly { all = all.filter { !$0.photoNames.isEmpty } }
        if let city = selectedCity { all = all.filter { $0.city == city } }
        return all
    }

    private func sortedSpots(_ base: [TravelSpotAggregate]) -> [TravelSpotAggregate] {
        switch sort {
        case .visits: return base.sorted { $0.visitCount > $1.visitCount }
        case .spent:  return base.sorted { $0.totalSpent > $1.totalSpent }
        case .recent: return base.sorted { ($0.lastVisit ?? .distantPast) > ($1.lastVisit ?? .distantPast) }
        }
    }

    /// 依縣市分組（未知縣市歸「其他」），組內套用目前排序，組別依地點數多寡排列。
    private func spotsByCity(_ spots: [TravelSpotAggregate]) -> [(city: String, items: [TravelSpotAggregate])] {
        Dictionary(grouping: spots) { $0.city.isEmpty ? "其他" : $0.city }
            .map { (city: $0.key, items: sortedSpots($0.value)) }
            .sorted { a, b in
                if a.items.count != b.items.count { return a.items.count > b.items.count }
                return a.city < b.city
            }
    }

    private var cityOptions: [String] {
        var set = Set<String>()
        for exp in entertainmentExpensesWithLocation {
            let c = TravelCityParser.parse(exp.placeAddress)
            if !c.isEmpty { set.insert(c) }
        }
        return set.sorted()
    }

    // MARK: - 地圖 pin 樣式

    private func pinSize(_ count: Int, maxCount: Int) -> CGFloat {
        let ratio = Double(count) / Double(max(1, maxCount))
        return CGFloat(22 + ratio * 22)
    }

    private func pinColor(_ count: Int) -> Color {
        if count >= 10 { return Color(red: 0.42, green: 0.16, blue: 0.82) }
        if count >= 5 { return accent }
        if count >= 2 { return Color(red: 0.80, green: 0.62, blue: 1.0) }
        return .blue
    }

    // MARK: - 格式化

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy/M/d"; return f
    }()

    private func fmtRelative(_ date: Date) -> String {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: date),
                                      to: cal.startOfDay(for: Date())).day ?? 0
        if days == 0 { return "今天" }
        if days == 1 { return "昨天" }
        if days < 7 { return "\(days) 天前" }
        if days < 30 { return "\(days / 7) 週前" }
        return Self.dateFormatter.string(from: date)
    }
}

// MARK: - 地點詳細 Sheet

struct TravelSpotDetailSheet: View {
    @EnvironmentObject var expenseStore: ExpenseStore
    @Environment(\.dismiss) private var dismiss

    let spot: TravelSpotAggregate
    private let accent = Color(red: 0.68, green: 0.40, blue: 1.00)

    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var viewingPhotoURL: IdentifiableURL?
    @State private var cardAppeared = false
    @State private var visitsAppeared = false

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "yyyy/M/d (E)"; return f
    }()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    Map(position: $cameraPosition) {
                        Marker(spot.name, coordinate: spot.coordinate).tint(.purple)
                    }
                    .mapStyle(.standard(pointsOfInterest: .excludingAll))
                    .frame(height: 190)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal)

                    AnyView(headerCard)
                    if !spot.photoNames.isEmpty { photoGallerySection }
                    if let companion = spot.topCompanion { companionCard(companion) }
                    AnyView(visitsSection)
                }
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            // [v25.520] 地點名稱過長改跑馬燈（inline 導覽列、本畫面沒有 principal 項目）
            .marqueeNavigationTitle(spot.name.isEmpty ? "地點" : spot.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("關閉") { dismiss() } }
            }
            .onAppear {
                cameraPosition = .region(MKCoordinateRegion(
                    center: spot.coordinate, latitudinalMeters: 1200, longitudinalMeters: 1200))
            }
            // [v25.472] 這個景點的照片整組帶進去
            .sheet(item: $viewingPhotoURL) { wrapper in
                PhotoLightbox(urls: spot.photoNames.map { Expense.photoURL(for: $0) },
                              current: wrapper.url)
                    .appStores()
            }
        }
    }

    private var headerCard: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                // [v25.520] 地點名稱過長改跑馬燈（原本折兩行＋縮字；導覽列也寫著全名）
                MarqueeText(spot.name.isEmpty ? "未命名地點" : spot.name)
                    .font(.title3.bold()).foregroundStyle(.white)
                if !spot.address.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "mappin").font(.caption2)
                        Text(spot.address).font(.caption).lineLimit(1)
                    }
                    .foregroundStyle(.white.opacity(0.85))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 0) {
                detailKpi(icon: "figure.walk", label: "造訪", value: "\(spot.visitCount) 次")
                detailKpi(icon: "dollarsign.circle", label: "累計", value: spot.totalSpent.ntdWanString)
                detailKpi(icon: "chart.bar", label: "平均", value: spot.averageSpent.ntdWanString)
            }
            .padding(.top, 14)
        }
        .padding(.horizontal, 20).padding(.vertical, 18)
        .heroCardShell(card: .travelMapDetail)
        .padding(.horizontal)
        .opacity(cardAppeared ? 1 : 0)
        .offset(y: cardAppeared ? 0 : 20)
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.78)) {
                cardAppeared = true
            }
        }
    }

    private func detailKpi(icon: String, label: String, value: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 16)).foregroundStyle(.white.opacity(0.85))
            Text(value).font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption2).foregroundStyle(.white.opacity(0.68))
        }
        .frame(maxWidth: .infinity)
    }

    private func companionCard(_ name: String) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [.white.opacity(0.30), .white.opacity(0.14)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 36, height: 36)
                    .shadow(color: .black.opacity(0.10), radius: 4, x: 0, y: 2)
                Circle().stroke(.white.opacity(0.25), lineWidth: 0.75).frame(width: 36, height: 36)
                Image(systemName: "person.2.fill").font(.system(size: 15)).foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("最常同行").font(.caption2).foregroundStyle(.white.opacity(0.8))
                // [v25.520] 同行者名字過長改跑馬燈（原本縮字）
                MarqueeText(name).font(.subheadline.weight(.bold)).foregroundStyle(.white)
            }
            Spacer()
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
        .background(
            LinearGradient(colors: [.pink.opacity(0.9), .pink.opacity(0.6)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal)
    }

    private var photoGallerySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("照片", icon: "photo.stack", trailing: "\(spot.photoNames.count) 張")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(spot.photoNames, id: \.self) { name in
                        let url = Expense.photoURL(for: name)
                        Button { viewingPhotoURL = IdentifiableURL(url: url) } label: {
                            photoThumb(url: url, width: 110, height: 90)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal)
    }

    private var visitsSection: some View {
        let sorted = spot.visits.sorted { $0.date > $1.date }
        return VStack(alignment: .leading, spacing: 8) {
            sectionHeader("造訪紀錄", icon: "clock.arrow.circlepath", trailing: "\(sorted.count) 筆")
            VStack(spacing: 0) {
                ForEach(Array(sorted.enumerated()), id: \.element.id) { idx, exp in
                    AnyView(HStack(spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(LinearGradient(colors: [accent.opacity(0.18), accent.opacity(0.07)],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 34, height: 34)
                                .overlay(Circle().stroke(accent.opacity(0.18), lineWidth: 0.75))
                            Image(systemName: "calendar").font(.system(size: 13, weight: .medium)).foregroundStyle(accent.opacity(0.85))
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(Self.dateFmt.string(from: exp.date))
                                .font(.system(size: 11, weight: .semibold)).foregroundStyle(accent)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(accent.opacity(0.10)).clipShape(Capsule())
                                .overlay(Capsule().stroke(accent.opacity(0.22), lineWidth: 0.6))
                            if let m = exp.diningMember, !m.isEmpty {
                                HStack(spacing: 3) {
                                    Image(systemName: "person.2.fill").font(.system(size: 9))
                                    Text(m).font(.system(size: 10, weight: .medium))
                                }
                                .foregroundStyle(.pink)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.pink.opacity(0.10)).clipShape(Capsule())
                                .overlay(Capsule().stroke(Color.pink.opacity(0.22), lineWidth: 0.6))
                            }
                        }
                        Spacer(minLength: 4)
                        Text(exp.amount.ntdWanString)
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .contentTransition(.numericText())
                    })
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .opacity(visitsAppeared ? 1 : 0)
                    .offset(y: visitsAppeared ? 0 : 10)
                    .animation(
                        .spring(response: 0.44, dampingFraction: 0.82).delay(0.05 * Double(min(idx, 10))),
                        value: visitsAppeared
                    )
                    if idx < sorted.count - 1 { Divider().padding(.leading, 58) }
                }
            }
        }
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal)
        .onAppear {
            withAnimation(.spring(response: 0.50, dampingFraction: 0.82).delay(0.08)) {
                visitsAppeared = true
            }
        }
    }

    private func sectionHeader(_ title: String, icon: String, trailing: String) -> some View {
        HStack(spacing: 10) {
            Capsule().fill(LinearGradient(colors: [accent, accent.opacity(0.55)],
                                          startPoint: .top, endPoint: .bottom)).frame(width: 4, height: 18)
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(accent)
            Text(title).font(.subheadline.weight(.bold))
            Spacer()
            Text(trailing)
                .font(.caption2.weight(.semibold)).foregroundStyle(accent)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(accent.opacity(0.10)).clipShape(Capsule())
                .overlay(Capsule().stroke(accent.opacity(0.22), lineWidth: 0.75))
        }
        .padding(.horizontal)
    }
}

// MARK: -（旅遊相簿已模板化為共用 MapAlbumSheet，見 MapAlbumSheet.swift）

// MARK: - 共用縮圖

private func photoThumb(url: URL, width: CGFloat, height: CGFloat) -> some View {
    AsyncThumbnailView(url: url, size: CGSize(width: width, height: height))
}


// MARK: - [v25.663] 地圖頁下面那一排（旅遊地圖、美食地圖共用）
//
// 一張卡片裡幾格等寬：圖示在上、字在下，字放不下自己縮小（不換行、不捲）。
// 開關（只看有照片）開著時整格上色；入口的數字標在圖示右上角。

struct MapDockItem: Identifiable {
    let id: String
    let icon: String
    let title: String
    var badge: String? = nil
    /// 開關的那一格：nil＝不是開關；true／false＝開著／關著（開著時整格上色）
    var toggleOn: Bool? = nil
    /// VoiceOver 唸的（沒給就唸 title）
    var voiceOver: String? = nil
    let action: () -> Void
}

struct MapBottomDock: View {
    let accent: Color
    let items: [MapDockItem]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                Button(action: item.action) {
                    cell(item)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.voiceOver ?? item.title)
                .accessibilityAddTraits(item.toggleOn == true ? .isSelected : [])
            }
        }
        .padding(6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
    }

    private func cell(_ item: MapDockItem) -> some View {
        let on = item.toggleOn == true
        return VStack(spacing: 3) {
            Image(systemName: item.icon)
                .font(.system(size: 19, weight: .semibold))
                .frame(height: 24)
                .overlay(alignment: .topTrailing) {
                    if let badge = item.badge {
                        Text(badge)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(accent, in: Capsule())
                            .fixedSize()
                            .offset(x: 16, y: -6)
                    }
                }
            Text(item.title)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(on ? Color.white : Color.primary)
        .frame(maxWidth: .infinity, minHeight: 50)
        .background(on ? AnyShapeStyle(accent) : AnyShapeStyle(Color.clear),
                    in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .contentShape(Rectangle())
    }
}
