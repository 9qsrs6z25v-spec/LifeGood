import SwiftUI
import MapKit
import UIKit

// MARK: - 旅遊規劃的圖片分享（v25.409）
//
// 兩種圖：單段路線卡、整份行程（可分頁）。
//
// ⚠️ ImageRenderer 畫不出 SwiftUI 的 Map——那是包在 UIViewRepresentable 裡的
//    UIKit 元件，出圖時會變成一塊空白。所以圖片裡的地圖一律走 MKMapSnapshotter
//    先做成 UIImage，路線與大頭針再用 Core Graphics 自己疊上去。
//
// ⚠️ 版面裡不能有「沒有邊界的 Spacer / maxHeight: .infinity」：ImageRenderer 的
//    proposedSize 是 .unspecified，量到的理想高度會變成無限大，uiImage 直接回 nil，
//    出圖會安靜地失敗（教訓見 CompanyChronicleView 的註解）。

// MARK: - 地圖快照

enum TripMapSnapshot {

    struct Marker {
        let coordinate: CLLocationCoordinate2D
        let text: String
        let color: UIColor
        /// 住宿用床的符號取代數字
        let isLodging: Bool
        let isMustVisit: Bool
    }

    /// 畫一張帶路線與大頭針的地圖圖片。
    ///
    /// - Parameters:
    ///   - polylines: 真實路徑（畫實線）。沒有的段落放進 straights 畫虛線。
    ///   - markerScale: [v25.679] 大頭針、字、線的粗細的倍數。1＝原本的大小（給 820～900 寬的圖）；
    ///     整趟分享圖改成 430 寬之後地圖只有 382 寬，用 0.62（大頭針半徑 17 → 約 10.5）
    static func image(coordinates: [CLLocationCoordinate2D],
                      polylines: [(MKPolyline, UIColor)],
                      straights: [([CLLocationCoordinate2D], UIColor)],
                      markers: [Marker],
                      size: CGSize,
                      scale: CGFloat,
                      markerScale k: CGFloat = 1) async -> UIImage? {
        guard let region = region(for: coordinates, polylines: polylines.map(\.0)) else {
            return nil
        }
        let options = MKMapSnapshotter.Options()
        options.region = region
        options.size = size
        options.scale = scale
        options.mapType = .standard
        options.pointOfInterestFilter = .excludingAll
        // 分享出去的圖固定用淺色：對方可能在任何模式下看，深色底圖配白卡片很難看
        options.traitCollection = UITraitCollection(userInterfaceStyle: .light)

        guard let snapshot = try? await MKMapSnapshotter(options: options).start() else {
            return nil
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            snapshot.image.draw(at: .zero)

            for (polyline, color) in polylines {
                let path = bezier(for: coords(of: polyline), snapshot: snapshot)
                path.lineWidth = 7 * k
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                color.setStroke()
                path.stroke()
            }
            for (line, color) in straights {
                let path = bezier(for: line, snapshot: snapshot)
                path.lineWidth = 5 * k
                path.lineCapStyle = .round
                path.setLineDash([14 * k, 10 * k], count: 2, phase: 0)
                color.withAlphaComponent(0.65).setStroke()
                path.stroke()
            }
            for marker in markers {
                draw(marker, snapshot: snapshot, size: size, k: k)
            }
        }
    }

    private static func coords(of polyline: MKPolyline) -> [CLLocationCoordinate2D] {
        var out = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(),
                                           count: polyline.pointCount)
        polyline.getCoordinates(&out, range: NSRange(location: 0, length: polyline.pointCount))
        return out
    }

    private static func bezier(for line: [CLLocationCoordinate2D],
                               snapshot: MKMapSnapshotter.Snapshot) -> UIBezierPath {
        let path = UIBezierPath()
        for (i, c) in line.enumerated() {
            let p = snapshot.point(for: c)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        return path
    }

    private static func draw(_ marker: Marker,
                             snapshot: MKMapSnapshotter.Snapshot,
                             size: CGSize,
                             k: CGFloat) {
        let center = snapshot.point(for: marker.coordinate)
        // 超出畫面的點不畫：MKMapSnapshotter 的 region 會被地圖自己微調，
        // 邊緣的點有可能落在圖外，硬畫會在邊上留下半顆殘影
        guard center.x > -40, center.y > -40,
              center.x < size.width + 40, center.y < size.height + 40 else { return }

        let radius: CGFloat = 17 * k
        let rect = CGRect(x: center.x - radius, y: center.y - radius,
                          width: radius * 2, height: radius * 2)
        UIColor.white.setFill()
        UIBezierPath(ovalIn: rect.insetBy(dx: -2.5 * k, dy: -2.5 * k)).fill()
        marker.color.setFill()
        UIBezierPath(ovalIn: rect).fill()

        let label = marker.isLodging ? "宿" : marker.text
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: (marker.isLodging ? 15 : 17) * k, weight: .bold),
            .foregroundColor: UIColor.white
        ]
        let string = NSAttributedString(string: label, attributes: attributes)
        let textSize = string.size()
        string.draw(at: CGPoint(x: center.x - textSize.width / 2,
                                y: center.y - textSize.height / 2))

        if marker.isMustVisit {
            let starRect = CGRect(x: center.x + radius - 9 * k, y: center.y - radius - 9 * k,
                                  width: 20 * k, height: 20 * k)
            UIColor.white.setFill()
            UIBezierPath(ovalIn: starRect).fill()
            let star = NSAttributedString(string: "★", attributes: [
                .font: UIFont.systemFont(ofSize: 13 * k, weight: .bold),
                .foregroundColor: UIColor.systemOrange
            ])
            let s = star.size()
            star.draw(at: CGPoint(x: starRect.midX - s.width / 2,
                                  y: starRect.midY - s.height / 2))
        }
    }

    /// 把所有點與路線框進來，四周留一點邊。
    private static func region(for coordinates: [CLLocationCoordinate2D],
                               polylines: [MKPolyline]) -> MKCoordinateRegion? {
        var all = coordinates
        for polyline in polylines { all.append(contentsOf: coords(of: polyline)) }
        let lats = all.map(\.latitude), lons = all.map(\.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLon = lons.min(), let maxLon = lons.max() else { return nil }
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2,
                                           longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(latitudeDelta: max(0.004, (maxLat - minLat) * 1.45),
                                   longitudeDelta: max(0.004, (maxLon - minLon) * 1.45)))
    }
}

// MARK: - 版面共用

/// 分享圖固定用淺色配色，不跟著系統的深色模式跑：
/// 收到圖的人不會知道你當時開的是哪個模式，圖本身要自己成立。
enum TripCardStyle {
    static let paper = Color(red: 0.99, green: 0.99, blue: 1.00)
    static let card = Color.white
    static let ink = Color(red: 0.11, green: 0.10, blue: 0.16)
    static let subInk = Color(red: 0.42, green: 0.42, blue: 0.50)
    static let hairline = Color(red: 0.88, green: 0.88, blue: 0.92)

    /// 整張圖的外框寬度
    static let pageWidth: CGFloat = 900
    static let legWidth: CGFloat = 820
    /// 四邊留白。
    ///
    /// 圖片滿版到角落時，在 iPhone 上用相片 App 或訊息預覽都會被圓角螢幕吃掉四個角，
    /// 標題與頁碼剛好都在那裡。留一圈邊之後角落是底色，切到也無所謂。
    static let pageMargin: CGFloat = 26
    /// 卡片本體的寬度（外框扣掉左右留白）
    static var cardWidth: CGFloat { pageWidth - pageMargin * 2 }
    static var legCardWidth: CGFloat { legWidth - pageMargin * 2 }
}

// MARK: - 單段路線卡

/// 「這一段」的分享圖。版面刻意對著 App 裡那張詳情卡做，
/// 使用者說好看的就是那個樣子。
struct TripLegShareCard: View {
    let plan: TripPlan
    let index: Int
    /// 事先做好的地圖圖片（nil＝沒有座標或做不出來，版面會省略地圖）
    let mapImage: UIImage?

    private var slots: [TripPlan.Slot] { plan.timeline }
    private var to: TripPlan.Slot? {
        slots.indices.contains(index) && index > 0 ? slots[index] : nil
    }
    private var from: TripPlan.Slot? {
        slots.indices.contains(index - 1) ? slots[index - 1] : nil
    }
    private var dayColor: Color { TripDayPalette.color(to?.dayIndex ?? 0) }

    private static let timeFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "HH:mm"; return f
    }()
    private static let dayFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "M/d (E)"; return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let from, let to {
                header(from: from, to: to)
                if let mapImage {
                    Image(uiImage: mapImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: TripCardStyle.legCardWidth, height: 380)
                        .clipped()
                }
                facts(from: from, to: to)
            } else {
                Text("這一段找不到資料")
                    .font(.system(size: 20)).foregroundStyle(TripCardStyle.subInk)
                    .padding(40)
            }
            footer
        }
        .frame(width: TripCardStyle.legCardWidth)
        .background(TripCardStyle.card)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .padding(TripCardStyle.pageMargin)
        .background(TripCardStyle.paper)
    }

    private func header(from: TripPlan.Slot, to: TripPlan.Slot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: to.mode.icon)
                    .font(.system(size: 17, weight: .bold))
                Text(to.mode.rawValue)
                    .font(.system(size: 17, weight: .bold))
                if to.isEstimated {
                    Text("估算")
                        .font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.white.opacity(0.22), in: Capsule())
                }
                Spacer(minLength: 0)
                Text(Self.dayFmt.string(from: to.arrival))
                    .font(.system(size: 15, weight: .semibold))
                    .opacity(0.9)
            }
            .foregroundStyle(.white)

            Text(from.stop.displayName + "  →  " + to.stop.displayName)
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 22) {
                headerMetric(Self.timeFmt.string(from: from.departure)
                             + " – " + Self.timeFmt.string(from: to.arrival), "時間")
                if let s = to.travelSeconds {
                    headerMetric(TripRouter.durationText(s), "交通")
                }
                if let m = to.travelMeters {
                    headerMetric(TripRouter.distanceText(m), "距離")
                }
                Spacer(minLength: 0)
            }
        }
        .padding(28)
        .frame(width: TripCardStyle.legCardWidth, alignment: .leading)
        .background(
            LinearGradient(colors: [dayColor, dayColor.opacity(0.62)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
    }

    private func headerMetric(_ value: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 22, weight: .bold, design: .rounded))
            Text(title).font(.system(size: 12)).opacity(0.85)
        }
        .foregroundStyle(.white)
    }

    private func facts(from: TripPlan.Slot, to: TripPlan.Slot) -> some View {
        VStack(spacing: 0) {
            endpointRow(label: "從", slot: from, time: from.departure)
            Rectangle().fill(TripCardStyle.hairline).frame(height: 1)
            endpointRow(label: "到", slot: to, time: to.arrival)
            if !noteText(to).isEmpty {
                Rectangle().fill(TripCardStyle.hairline).frame(height: 1)
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 15)).foregroundStyle(TripCardStyle.subInk)
                    Text(noteText(to))
                        .font(.system(size: 14))
                        .foregroundStyle(TripCardStyle.subInk)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 28).padding(.vertical, 16)
            }
        }
    }

    private func endpointRow(label: String, slot: TripPlan.Slot, time: Date) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(label)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Circle().fill(TripDayPalette.color(slot.dayIndex)))
            VStack(alignment: .leading, spacing: 4) {
                Text(slot.stop.displayName)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(TripCardStyle.ink)
                    .fixedSize(horizontal: false, vertical: true)
                let address = slot.stop.address.trimmingCharacters(in: .whitespaces)
                if !address.isEmpty {
                    Text(address)
                        .font(.system(size: 14))
                        .foregroundStyle(TripCardStyle.subInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            Text(Self.timeFmt.string(from: time))
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(TripDayPalette.color(slot.dayIndex))
        }
        .padding(.horizontal, 28).padding(.vertical, 18)
    }

    /// 字串在 ViewBuilder 外組好
    private func noteText(_ slot: TripPlan.Slot) -> String {
        var parts: [String] = []
        if slot.isEstimated {
            if !slot.mode.supportsRouting {
                parts.append("\(slot.mode.rawValue)沒有路線服務可問，距離與時間是用直線估算的。")
            } else if slot.canRetryRouting {
                parts.append("這一段暫時沒拿到真實路線，距離與時間是用直線估算的。")
            } else {
                parts.append("地圖服務找不到這兩點之間的路，距離與時間是用直線估算的。")
            }
            if slot.mode.fixedOverheadMinutes > 0 {
                parts.append("已含 \(slot.mode.fixedOverheadMinutes) 分鐘報到與登機等固定耗時，不含去機場的路程。")
            }
        } else {
            parts.append("實際道路距離與行駛時間（依一般路況估算）。")
        }
        if slot.shortfallSeconds > 60 {
            parts.append("⚠️ 比指定抵達時間晚 " + TripRouter.durationText(slot.shortfallSeconds) + "。")
        } else if slot.idleSeconds > 300 {
            parts.append("抵達後到下一個指定時間之間空 " + TripRouter.durationText(slot.idleSeconds) + "。")
        }
        return parts.joined(separator: "")
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "map.fill")
                .font(.system(size: 12)).foregroundStyle(dayColor)
            Text(plan.displayTitle)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(TripCardStyle.subInk)
            Spacer(minLength: 0)
            Text("LifeGood 美好人生")
                .font(.system(size: 12)).foregroundStyle(TripCardStyle.subInk.opacity(0.7))
        }
        .padding(.horizontal, 28).padding(.vertical, 16)
        .frame(width: TripCardStyle.legCardWidth)
        .background(TripCardStyle.paper)
    }
}

// MARK: - 單一景點卡（v25.441）

/// 「這一站」的分享圖。版面對著 App 裡的景點卡做，但**只放傳出去有用的東西**：
/// 什麼時候到、待多久、在哪裡、底下有哪幾攤、備註、照片。
///
/// 刻意不放的：打卡狀態（那是自己的紀錄，對收圖的人沒意義）、
/// 交通方式與路線（那是「這一段」那張圖的事，混進來會變成兩張圖講同一件事）。
struct TripStopShareCard: View {
    let plan: TripPlan
    let stopId: UUID
    /// 事先做好的地圖圖片（nil＝沒有座標或做不出來，版面會省略地圖）
    let mapImage: UIImage?
    /// 最多帶幾張照片進來。帶太多會把圖拉得又長又重
    static let maxPhotos = 3

    private var slot: TripPlan.Slot? {
        plan.timeline.first { $0.stop.id == stopId }
    }
    private var dayColor: Color { TripDayPalette.color(slot?.dayIndex ?? 0) }

    private static let timeFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "HH:mm"; return f
    }()
    private static let dayFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "M/d (E)"; return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let slot {
                header(slot)
                if let mapImage {
                    Image(uiImage: mapImage)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: TripCardStyle.legCardWidth, height: 340)
                        .clipped()
                }
                facts(slot)
                photos(slot.stop)
            } else {
                Text("這一站找不到資料")
                    .font(.system(size: 20)).foregroundStyle(TripCardStyle.subInk)
                    .padding(40)
            }
            footer
        }
        .frame(width: TripCardStyle.legCardWidth)
        .background(TripCardStyle.card)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .padding(TripCardStyle.pageMargin)
        .background(TripCardStyle.paper)
    }

    private func header(_ slot: TripPlan.Slot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("第 \(slot.dayIndex + 1) 天")
                    .font(.system(size: 15, weight: .bold))
                Text(Self.dayFmt.string(from: slot.arrival))
                    .font(.system(size: 15, weight: .semibold)).opacity(0.9)
                if slot.stop.isMustVisit {
                    Text("★ 必去")
                        .font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.white.opacity(0.22), in: Capsule())
                }
                if slot.stop.isOvernight {
                    Text("住宿")
                        .font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.white.opacity(0.22), in: Capsule())
                }
                Spacer(minLength: 0)
                Text("\(slot.index + 1)")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(0.22)))
            }
            .foregroundStyle(.white)

            Text(slot.stop.displayName)
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 22) {
                headerMetric(Self.timeFmt.string(from: slot.arrival)
                             + " – " + Self.timeFmt.string(from: slot.departure), "在這裡")
                if !slot.stop.isOvernight, slot.stop.dwellMinutes > 0 {
                    headerMetric("\(slot.stop.dwellMinutes) 分", "停留")
                }
                if !slot.stop.subSpots.isEmpty {
                    headerMetric("\(slot.stop.subSpots.count)", "子地點")
                }
                Spacer(minLength: 0)
            }
        }
        .padding(28)
        .frame(width: TripCardStyle.legCardWidth, alignment: .leading)
        .background(
            LinearGradient(colors: [dayColor, dayColor.opacity(0.62)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
    }

    private func headerMetric(_ value: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 22, weight: .bold, design: .rounded))
            Text(title).font(.system(size: 12)).opacity(0.85)
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder
    private func facts(_ slot: TripPlan.Slot) -> some View {
        let address = slot.stop.address.trimmingCharacters(in: .whitespaces)
        let note = slot.stop.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let weather = weatherLine(slot)
        VStack(spacing: 0) {
            if let weather {
                factRow(icon: weather.icon, text: weather.text)
            }
            if !address.isEmpty {
                if weather != nil { hairline }
                factRow(icon: "mappin.circle.fill", text: address)
            }
            if !slot.stop.subSpots.isEmpty {
                if !address.isEmpty { hairline }
                factRow(icon: "list.bullet.indent", text: subSpotText(slot.stop))
            }
            if !note.isEmpty {
                if !address.isEmpty || !slot.stop.subSpots.isEmpty { hairline }
                factRow(icon: "text.alignleft", text: note)
            }
        }
    }

    private var hairline: some View {
        Rectangle().fill(TripCardStyle.hairline).frame(height: 1)
    }

    private func factRow(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 17)).foregroundStyle(dayColor)
                .frame(width: 24)
            Text(text)
                .font(.system(size: 16))
                .foregroundStyle(TripCardStyle.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28).padding(.vertical, 18)
    }

    /// [v25.450] 那天的天氣。沒有座標、超出預報範圍、還沒抓到 → nil（整列不出現）。
    /// 字串在 ViewBuilder 外組好。
    private func weatherLine(_ slot: TripPlan.Slot) -> (icon: String, text: String)? {
        guard let c = slot.stop.coordinate,
              TripWeatherStore.isWithinForecastRange(slot.arrival),
              let day = TripWeatherStore.shared.forecast(at: c, on: slot.arrival) else {
            return nil
        }
        var parts = [day.conditionText + " " + day.temperatureText]
        if day.showsRain { parts.append("降雨機率 " + day.rainText) }
        if day.uvIndex >= 6 { parts.append("紫外線 \(day.uvIndex)（\(day.uvLabel)）") }
        if let sunset = day.sunset {
            parts.append("日落 " + Self.timeFmt.string(from: sunset))
        }
        return (day.symbolName, parts.joined(separator: "・"))
    }

    /// 字串在 ViewBuilder 外組好
    private func subSpotText(_ stop: TripStop) -> String {
        stop.subSpots.map { s in
            s.displayName + (s.minutes > 0 ? "（\(s.minutes) 分）" : "")
        }.joined(separator: "、")
    }

    /// 照片橫著鋪一排。讀圖失敗的就跳過——分享圖裡出現一塊灰色破圖比沒有照片更糟。
    /// [v25.519] 封面那張排第一（跟時間軸卡片上看到的同一張）
    @ViewBuilder
    private func photos(_ stop: TripStop) -> some View {
        let images = stop.photoFileNamesCoverFirst.prefix(Self.maxPhotos).compactMap {
            UIImage(contentsOfFile: TripStop.photoURL($0).path)
        }
        if !images.isEmpty {
            HStack(spacing: 10) {
                ForEach(Array(images.enumerated()), id: \.offset) { _, img in
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(height: 180)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(.horizontal, 28).padding(.vertical, 18)
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "map.fill")
                .font(.system(size: 12)).foregroundStyle(dayColor)
            Text(plan.displayTitle)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(TripCardStyle.subInk)
            Spacer(minLength: 0)
            Text("LifeGood 美好人生")
                .font(.system(size: 12)).foregroundStyle(TripCardStyle.subInk.opacity(0.7))
        }
        .padding(.horizontal, 28).padding(.vertical, 16)
        .frame(width: TripCardStyle.legCardWidth)
        .background(TripCardStyle.paper)
    }
}

// MARK: - 整份行程（單頁）

/// 行程分享圖的一頁。slots 是這一頁要畫的那幾站。
///
/// [v25.679] 使用者 12/12：「旅遊匯出圖片功能跟旅遊介面差太多了，介面很漂亮，匯出圖片怎麼變成那麼樸素」。
/// 改成跟行程頁一樣的樣子，零件直接用行程頁那一套（不畫第二份）：
///   • 上面是看板：TripBoardHeader（天空、雲、樓群、地標、公路／航廈／鐵道／步道、Have a nice trip!、大字時間）；
///     第一頁再加六格數字（TripBoardGrid，圖示圓＋右下插圖）和交通方式、必去的膠囊（TripBoardChipView）
///   • 第一頁有路線地圖卡（地圖還是 MKMapSnapshotter 先做成圖：ImageRenderer 畫不出 Map）
///   • 時間軸：日期標頭（當天色膠囊＋日期＋站數＋地平線）、每一站一張卡（天空跟著抵達時間，TripCardSky；
///     晚上、深夜整張深色）、卡底一條天際線（TripCardSkyline，進入一座城市的那一站畫地標）、
///     站與站之間一顆路段膠囊（TripLegStreetArt 小街道圖＋方式＋時間距離）
/// 不放：花費、相本、照片（住宿格畫向量的床；照片常常是收據）、行程進度、現在在、提醒、行前清單的進度。
/// 版面寬 430pt（跟大手機一樣，元件照 App 的比例排），出圖倍率照 TripImageExporter 的預算（最多 3 倍）；
/// 深淺色、字級固定（淺色、.large）：收到圖的人不會知道你當時開的是哪個模式。
struct TripPlanShareCard: View {
    let plan: TripPlan
    let slots: [TripPlan.Slot]
    let pageIndex: Int
    let pageCount: Int
    /// 只有第一頁會帶地圖
    let mapImage: UIImage?
    /// 看板的樣貌（TripBoardData.shape；整趟同一份）
    let board: TripBoardData
    /// 航廈招牌、路標上的城市名（查不到是 nil：招牌不寫字，不猜）
    let sign: String?
    /// 每一站地址切出的城市（index ＝ slot.index；卡底地標用）
    let places: [TripPlaceName.Place?]
    /// 這一頁開頭那一站是前一晚的住宿、從前一頁帶過來的（一天一張、指定某一天；TripImageExporter.carriesStay）。
    /// 帶過來只是為了讓這一天的第一段路有起點：不再畫一張卡，只畫「幾點從住宿出發」那一列
    let carriedStay: Bool

    init(plan: TripPlan, slots: [TripPlan.Slot], pageIndex: Int, pageCount: Int, mapImage: UIImage?,
         board: TripBoardData, sign: String?, places: [TripPlaceName.Place?], carriedStay: Bool) {
        self.plan = plan
        self.slots = slots
        self.pageIndex = pageIndex
        self.pageCount = pageCount
        self.mapImage = mapImage
        self.board = board
        self.sign = sign
        self.places = places
        self.carriedStay = carriedStay
    }

    /// 這一頁真的要畫成卡片的那幾站（扣掉帶過來的住宿）
    private var bodySlots: [TripPlan.Slot] { carriedStay ? Array(slots.dropFirst()) : slots }
    /// 第一張要畫的卡在 slots 裡的位置
    private var firstShown: Int { carriedStay ? 1 : 0 }

    /// 整張圖的寬（大手機的寬）與四邊留白
    static let width: CGFloat = 430
    static let margin: CGFloat = 14
    /// 看板、地圖卡、時間軸卡片的寬
    static var contentWidth: CGFloat { width - margin * 2 }
    /// 地圖卡裡那張地圖的大小（卡片左右各留 10）
    static var mapSize: CGSize { CGSize(width: contentWidth - 20, height: 250) }
    /// 時間軸卡片左邊時間欄的寬（路段膠囊、住宿那一列也從這裡對齊）
    private static let timeWidth: CGFloat = 50
    private static let badgeSize: CGFloat = 28

    private static let timeFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "HH:mm"; return f
    }()
    private static let dayFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "M/d (E)"; return f
    }()

    /// 整頁的底：跟 App 的分組底色同一個感覺，看板與卡片浮在上面
    private static let pageTop = Color(tb: 0xEEF3FA)
    private static let pageBottom = Color(tb: 0xF5F6FA)

    private var pal: TripBoardPalette { TripBoardPalette(.light) }
    private var accent: Color { TripDayPalette.color(0) }
    private var isFirstPage: Bool { pageIndex == 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            boardCard
            if let mapImage {
                mapCard(mapImage)
            }
            timeline
            footer
        }
        .padding(.horizontal, Self.margin)
        .padding(.top, Self.margin + 2)
        .padding(.bottom, Self.margin)
        .frame(width: Self.width, alignment: .topLeading)
        .background(LinearGradient(colors: [Self.pageTop, Self.pageBottom],
                                   startPoint: .top, endPoint: .bottom))
        // 分享圖固定用淺色、預設字級（看板的格子用 @ScaledMetric，跟著字級放大）
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }

    // MARK: 看板

    /// 右上那顆膠囊寫哪一段：好幾張寫「第 2／4 張」；只有一張但只涵蓋一部分寫「第 3 天」或「5 站」
    private var shareTag: String? {
        if pageCount > 1 { return pageText }
        return partialLabel
    }

    /// 「第 2／4 張」（膠囊、頁尾同一個寫法）
    private var pageText: String { "第 \(pageIndex + 1)／\(pageCount) 張" }

    /// 這一張只涵蓋整趟的一部分時要寫出是哪一段；整趟都在就回 nil。
    /// [v25.476] 標頭的數字講的是整趟，不講清楚這張是哪一段的話，收到圖的人會以為七天的行程只有五站。
    /// 帶過來的住宿不算（指定第 2 天要寫「第 2 天」，不是「5 站」）
    private var partialLabel: String? {
        let shown = bodySlots
        guard shown.count < plan.stops.count else { return nil }
        let days = Set(shown.map(\.dayIndex)).sorted()
        if days.count == 1, let d = days.first { return "第 \(d + 1) 天" }
        return "\(shown.count) 站"
    }

    private var boardCard: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            TripBoardHeader(data: board, sign: sign, openChecklist: {}, forShare: true, shareTag: shareTag)
            if isFirstPage {
                VStack(alignment: .leading, spacing: 8) {
                    // 相本、花費不放（分享出去的圖不帶照片和金額）；住宿格沒有照片網址＝畫向量的床
                    TripBoardGrid(stats: board.stats, art: board.art, album: nil, spend: nil,
                                  cardWidth: Self.contentWidth, openAlbum: {}, openExpenses: {})
                    if !board.chips.isEmpty {
                        ChipFlowLayout(spacing: 6) {
                            ForEach(board.chips) { chip in
                                TripBoardChipView(chip: chip, pal: pal)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 14)
            }
        }
        .frame(width: Self.contentWidth, alignment: .leading)
        .background(LinearGradient(colors: [pal.boardTop, pal.boardBottom],
                                   startPoint: .top, endPoint: .bottom))
        .clipShape(shape)
        .overlay { shape.stroke(pal.cardStroke, lineWidth: 0.8) }
        .background {
            shape.fill(pal.boardBottom)
                .shadow(color: pal.cardShadow, radius: 18, x: 0, y: 8)
        }
    }

    // MARK: 地圖卡

    private func mapCard(_ image: UIImage) -> some View {
        let size = Self.mapSize
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "map.fill")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(pal.inkDate)
                Text("路線地圖")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(pal.ink)
                Spacer(minLength: 6)
                if mapDays.count > 1 {
                    HStack(spacing: 3) {
                        ForEach(Array(mapDays.prefix(8)), id: \.self) { d in
                            Circle()
                                .fill(TripDayPalette.color(d))
                                .frame(width: 7, height: 7)
                        }
                    }
                    Text("依天分色")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(pal.label)
                }
            }
            .padding(.horizontal, 4)
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(10)
        .frame(width: Self.contentWidth, alignment: .leading)
        .modifier(TripBoardCellChrome(pal: pal, radius: 20))
    }

    /// 地圖上畫了哪幾天（整趟）
    private var mapDays: [Int] {
        Array(Set(plan.timeline.map(\.dayIndex))).sorted()
    }

    // MARK: 時間軸

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 0) {
            timelineTitle
            ForEach(Array(slots.enumerated()), id: \.element.id) { offset, slot in
                // 帶過來的住宿不畫卡（下一站上面的「幾點從住宿出發」那一列就是它）
                if offset >= firstShown {
                    if needsDayHeader(at: offset) {
                        dayHeader(slot, isFirst: offset == firstShown)
                    }
                    if let stay = resumeStay(at: offset) {
                        resumeRow(stay, dayIndex: slot.dayIndex)
                    }
                    if slot.index > 0 {
                        legCapsule(slot)
                    }
                    stopCard(slot)
                        .padding(.vertical, 4)
                }
            }
        }
    }

    private var timelineTitle: some View {
        HStack(spacing: 8) {
            Capsule()
                .fill(LinearGradient(colors: [accent, accent.opacity(0.5)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 4, height: 16)
            Image(systemName: "clock.badge.checkmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(accent)
            Text("時間軸")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(pal.ink)
            Spacer(minLength: 6)
            Text(titleCountText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(pal.label)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 2)
    }

    /// 「第 3 天・5 站」「13 站」（字串在 ViewBuilder 外組好；帶過來的住宿不算）
    private var titleCountText: String {
        let shown = bodySlots
        let days = Set(shown.map(\.dayIndex))
        if shown.count < plan.stops.count, days.count == 1, let d = days.first {
            return "第 \(d + 1) 天・\(shown.count) 站"
        }
        return "\(shown.count) 站"
    }

    private func needsDayHeader(at offset: Int) -> Bool {
        guard slots.indices.contains(offset) else { return false }
        // 每一頁第一張卡一定重畫日期，不然翻到第二張圖不知道是哪一天
        if offset == firstShown { return true }
        return slots[offset].dayIndex != slots[offset - 1].dayIndex
    }

    /// 「第 1 天」膠囊＋日期＋這一頁這一天有幾站＋地平線（跟行程頁的日期標頭同一個樣子，只是不能點）
    private func dayHeader(_ slot: TripPlan.Slot, isFirst: Bool) -> some View {
        let c = TripDayPalette.color(slot.dayIndex)
        let date = Calendar.current.date(byAdding: .day, value: slot.dayIndex, to: plan.startDate)
            ?? plan.startDate
        let count = bodySlots.filter { $0.dayIndex == slot.dayIndex }.count
        return HStack(spacing: 8) {
            Text("第 \(slot.dayIndex + 1) 天")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(TripInk.solid(c), in: Capsule())
            Text(Self.dayFmt.string(from: date))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(TripInk.text(c, .light))
            Text("\(count) 站")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(pal.label)
            TripPlanDetailView.DayHorizonRule(color: c)
                .frame(maxWidth: .infinity)
                .frame(height: 14)
        }
        .padding(.horizontal, 4)
        .padding(.top, isFirst ? 8 : 18)
        .padding(.bottom, 4)
    }

    /// 前一站是過夜的地方、而且真的換了一天：新的一天開頭寫「幾點從哪裡出發」（行程頁 overnightResumeRow 的樣子）
    private func resumeStay(at offset: Int) -> TripPlan.Slot? {
        guard offset > 0, slots.indices.contains(offset) else { return nil }
        let prev = slots[offset - 1]
        guard prev.stop.isOvernight, prev.dayIndex != slots[offset].dayIndex else { return nil }
        return prev
    }

    private func resumeRow(_ stay: TripPlan.Slot, dayIndex: Int) -> some View {
        let c = TripDayPalette.color(dayIndex)
        let ink = TripInk.text(c, .light)
        return HStack(spacing: 8) {
            Image(systemName: "bed.double.fill")
                .font(.system(size: 10))
                .foregroundStyle(ink)
            Text(Self.timeFmt.string(from: stay.departure))
                .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(ink)
            Text("從「" + stay.stop.displayName + "」出發")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(pal.label)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(c.opacity(0.08), in: Capsule())
        .padding(.top, 6)
    }

    // MARK: 路段膠囊

    /// 兩站之間：小街道圖＋方式＋時間距離（行程頁 TripLegCapsule 的樣子，不能按、沒有 ⊕）。
    /// 左邊空出時間欄＋序號圈的寬，對齊卡片裡的站名
    private func legCapsule(_ slot: TripPlan.Slot) -> some View {
        let c = TripDayPalette.color(slot.dayIndex)
        let late = slot.shortfallSeconds > 60
        let ink: Color = late ? Color(tb: 0xC0262D) : pal.label
        return HStack(spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: slot.mode.icon)
                    .font(.system(size: 10, weight: .bold))
                if slot.isModeOverridden {
                    // [v25.403] 單獨指定過交通方式的段落要分得出來
                    Text(slot.mode.rawValue)
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(c.opacity(0.14), in: Capsule())
                        .foregroundStyle(TripInk.text(c, .light))
                }
                Text(legText(slot))
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                if slot.isEstimated {
                    // [v25.399／403] 估算的數字一定要標「估」
                    Text("估")
                        .font(.system(size: 8, weight: .bold))
                        .padding(.horizontal, 3).padding(.vertical, 1)
                        .background(Color.orange.opacity(0.18), in: Capsule())
                        .foregroundStyle(TripInk.text(.orange, .light))
                }
            }
            .foregroundStyle(ink)
            .lineLimit(1)
            // 字很長（「2 小時 30 分・250.4 km・差 1 小時 趕不上」）時先縮字，不撐出圖外
            .minimumScaleFactor(0.75)
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .layoutPriority(1)
            // 裝飾用的小街道圖：填滿文字右邊（街廓是種子化的灰塊、路線是當天色，讀不出任何東西）；
            // 讓位的時候它先縮（同行程頁 TripLegCapsule）
            TripLegStreetArt(color: c, seed: slot.index, style: Self.legArt(slot.mode), icon: slot.mode.icon)
                .frame(minWidth: 0, maxWidth: .infinity)
                .frame(height: 20)
                .padding(.trailing, 8)
        }
        .frame(height: 28)
        .background(late ? Color(tb: 0xFDECEC) : Color.white.opacity(0.75), in: Capsule())
        .overlay {
            Capsule().stroke(late ? Color(tb: 0xC0262D, 0.35) : Color.white.opacity(0.95), lineWidth: 0.75)
        }
        .padding(.leading, Self.timeWidth + 12 + Self.badgeSize / 2 - 2)
        .padding(.top, 6)
        .padding(.bottom, 2)
    }

    private static func legArt(_ mode: TripTravelMode) -> TripLegStreetArt.Style {
        switch mode {
        case .walking: return .walk
        case .plane: return .flight
        case .driving, .transit: return .road
        }
    }

    /// 字串在 ViewBuilder 外組好：「34 分・28.0 km」「等 20 分」「差 10 分趕不上」
    private func legText(_ slot: TripPlan.Slot) -> String {
        var t: String
        if let s = slot.travelSeconds {
            t = TripRouter.durationText(s)
            if let m = slot.travelMeters, m > 0 { t += "・" + TripRouter.distanceText(m) }
        } else {
            t = "未計算路線"
        }
        if slot.shortfallSeconds > 60 {
            t += "・差 " + TripRouter.durationText(slot.shortfallSeconds) + " 趕不上"
        } else if slot.idleSeconds > 300 {
            t += "・等 " + TripRouter.durationText(slot.idleSeconds)
        }
        return t
    }

    // MARK: 一站一張卡

    private func stopCard(_ slot: TripPlan.Slot) -> some View {
        let c = TripDayPalette.color(slot.dayIndex)
        // 天空跟著這一站的抵達時間（往下看像看著一天過去）；晚上、深夜整張卡是深色
        let sky = TripCardSky(time: TripSkyTime.of(slot.arrival), pageDark: false, seed: slot.index)
        let scheme = sky.scheme
        let base = sky.base ?? Color.white
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                timeColumn(slot, c: c, sky: sky)
                numberBadge(slot, c: c)
                infoColumn(slot, c: c, sky: sky)
            }
            .padding(.leading, 12)
            .padding(.trailing, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)
            TripCardSkyline(color: c, seed: slot.index, landmarks: landmarks(for: slot),
                            planeTrail: flyNext(after: slot), ink: sky.skyline, glow: sky.glow,
                            dark: scheme == .dark)
                .frame(maxWidth: .infinity)
                .frame(height: 16)
        }
        .frame(width: Self.contentWidth, alignment: .leading)
        .background {
            ZStack {
                base
                // 天空只是淡淡一層：卡頂最濃、往下淡出（行程頁卡片同一套色票）
                LinearGradient(stops: [.init(color: sky.top, location: 0),
                                       .init(color: sky.mid, location: 0.45),
                                       .init(color: sky.mid.opacity(0), location: 0.9)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .clipShape(shape)
        .overlay {
            shape.stroke(sky.isNight ? Color.white.opacity(0.08) : Color.white.opacity(0.9), lineWidth: 0.75)
        }
        .background {
            shape.fill(base)
                .shadow(color: Color(tb: 0x1E3A6E, sky.isNight ? 0.22 : 0.10), radius: 8, x: 0, y: 3)
        }
        .environment(\.colorScheme, scheme)
    }

    /// 地標只畫在「進入這座城市」的那一站（同行程頁：二十站都在福岡，福岡塔只出現一次）；
    /// 每一頁的第一站、換日的第一站也算進入
    private func landmarks(for slot: TripPlan.Slot) -> [TripLandmark] {
        let place = places.indices.contains(slot.index) ? places[slot.index] : nil
        guard let place else { return [] }
        let prev: TripPlaceName.Place? = (slot.index > 0 && places.indices.contains(slot.index - 1))
            ? places[slot.index - 1] : nil
        let firstOnPage = bodySlots.first?.id == slot.id
        let firstOfDay = slot.index == 0 || slots.first(where: { $0.index == slot.index - 1 })?.dayIndex != slot.dayIndex
        let enters = firstOnPage || firstOfDay || prev?.key != place.key
        return enters ? TripLandmark.forCity(place.zh) : []
    }

    /// 下一段要搭飛機：卡底多一條虛線航線（同行程頁）
    private func flyNext(after slot: TripPlan.Slot) -> Bool {
        let all = plan.stops
        let next = slot.index + 1
        guard all.indices.contains(next) else { return false }
        return plan.effectiveMode(at: next) == .plane
    }

    private func timeColumn(_ slot: TripPlan.Slot, c: Color, sky: TripCardSky) -> some View {
        let late = slot.shortfallSeconds > 60
        let dark = sky.scheme == .dark
        let lateInk: Color = dark ? Color(tb: 0xFF8A8A) : Color(tb: 0xC0262D)
        return VStack(alignment: .trailing, spacing: 1) {
            Text(Self.timeFmt.string(from: slot.arrival))
                .font(.system(size: 18, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(late ? lateInk : TripInk.text(c, sky.scheme))
            Text(departureText(slot))
                .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(sky.ink.opacity(0.85))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(width: Self.timeWidth, alignment: .trailing)
    }

    /// 「→ 09:50」；跨過午夜加「翌」，否則 07:00 看起來像同一天早上就走了
    private func departureText(_ slot: TripPlan.Slot) -> String {
        let t = Self.timeFmt.string(from: slot.departure)
        return Calendar.current.isDate(slot.departure, inSameDayAs: slot.arrival) ? "→ " + t : "翌 " + t
    }

    private func numberBadge(_ slot: TripPlan.Slot, c: Color) -> some View {
        ZStack(alignment: .topTrailing) {
            // 白字壓在壓暗的當天色上（同行程頁 TripCardBadge）；原色配白字在橘、綠、青那幾天不到 4.5
            Circle()
                .fill(TripInk.solid(c))
                .overlay {
                    Circle().fill(LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0)],
                                                 startPoint: .top, endPoint: .center))
                }
                .frame(width: Self.badgeSize, height: Self.badgeSize)
                .overlay {
                    if slot.stop.isOvernight {
                        Image(systemName: "bed.double.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    } else {
                        Text("\(slot.index + 1)")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                    }
                }
                .overlay { Circle().stroke(Color.white.opacity(0.9), lineWidth: 1.5) }
            if slot.stop.isMustVisit {
                Image(systemName: "star.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color(tb: 0xF59E0B))
                    .padding(2)
                    .background(Circle().fill(Color.white))
                    .offset(x: 6, y: -6)
            }
        }
        .frame(width: Self.badgeSize, height: Self.badgeSize)
        .padding(.top, 1)
    }

    private func infoColumn(_ slot: TripPlan.Slot, c: Color, sky: TripCardSky) -> some View {
        let chips = chipTexts(slot)
        // 跟行程頁卡片同一個寫法：整理過、拿掉開頭的〒郵遞區號（TripCardText.addressWithoutPostal）
        let address = TripCardText.addressWithoutPostal(slot.stop.displayAddress)
            .trimmingCharacters(in: .whitespaces)
        let note = slot.stop.note.trimmingCharacters(in: .whitespacesAndNewlines)
        let subs = subSpotText(slot)
        return VStack(alignment: .leading, spacing: 5) {
            Text(slot.stop.displayName)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            if !chips.isEmpty {
                ChipFlowLayout(spacing: 5) {
                    ForEach(chips) { chip in
                        chipView(chip, c: c, scheme: sky.scheme)
                    }
                }
            }
            if !address.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Image(systemName: "mappin")
                        .font(.system(size: 9, weight: .bold))
                    Text(address)
                        .font(.system(size: 12))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(sky.ink)
            }
            if let subs {
                Text(subs)
                    .font(.system(size: 12))
                    .foregroundStyle(sky.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !note.isEmpty {
                Text(note)
                    .font(.system(size: 12))
                    .foregroundStyle(sky.ink.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 子地點「・展望台（30 分）、商店街」
    private func subSpotText(_ slot: TripPlan.Slot) -> String? {
        guard !slot.stop.subSpots.isEmpty else { return nil }
        return "・" + slot.stop.subSpots.map { s in
            let n = s.name.trimmingCharacters(in: .whitespaces)
            return (n.isEmpty ? "未命名" : n) + (s.minutes > 0 ? "（\(s.minutes) 分）" : "")
        }.joined(separator: "、")
    }

    /// 卡片上的一顆膠囊
    private struct CardChip: Identifiable {
        enum Tone { case day, must, weather }
        let icon: String?
        let text: String
        let tone: Tone
        var id: String { text }
    }

    private func chipTexts(_ slot: TripPlan.Slot) -> [CardChip] {
        var out: [CardChip] = []
        if slot.stop.isMustVisit { out.append(CardChip(icon: "star.fill", text: "必去", tone: .must)) }
        if slot.stop.isOvernight {
            // 「隔天」要照實算：凌晨 01:00 入住、09:00 退房是同一天（同行程頁的狀態面板）
            let nextDay = !Calendar.current.isDate(slot.departure, inSameDayAs: slot.arrival)
            let t = Self.timeFmt.string(from: slot.departure)
            out.append(CardChip(icon: "bed.double.fill",
                                text: nextDay ? "過夜・隔天 " + t + " 出發" : "過夜・退房 " + t + " 出發",
                                tone: .day))
        } else if slot.stop.dwellMinutes > 0 {
            out.append(CardChip(icon: nil, text: "停留 \(slot.stop.dwellMinutes) 分", tone: .day))
        }
        if slot.isFixedArrival { out.append(CardChip(icon: "pin.fill", text: "指定抵達", tone: .day)) }
        // [v25.450] 天氣也放進來：分享行程給同伴時「那天會不會下雨」跟「幾點到」一樣要一起看
        if let w = weather(slot) {
            var t = w.conditionText + " " + w.temperatureText
            if w.showsRain { t += "・雨 " + w.rainText }
            out.append(CardChip(icon: w.symbolName, text: t, tone: .weather))
        }
        return out
    }

    /// 沒有座標、超出預報範圍、還沒抓到 → nil（整顆不出現）
    private func weather(_ slot: TripPlan.Slot) -> TripDayWeather? {
        guard let c = slot.stop.coordinate, TripWeatherStore.isWithinForecastRange(slot.arrival) else {
            return nil
        }
        return TripWeatherStore.shared.forecast(at: c, on: slot.arrival)
    }

    /// 這一頁有沒有放天氣（有就要在頁尾標出處：Apple 規定）
    private var showsWeather: Bool {
        slots.contains { weather($0) != nil }
    }

    private func chipView(_ chip: CardChip, c: Color, scheme: ColorScheme) -> some View {
        let dark = scheme == .dark
        let text: Color
        let fill: Color
        switch chip.tone {
        case .day:
            text = TripInk.text(c, scheme)
            fill = dark ? Color.white.opacity(0.10) : c.opacity(0.12)
        case .must:
            text = dark ? Color(tb: 0xFFD37A) : Color(tb: 0x7A4E00)
            fill = dark ? Color(tb: 0x3B2F12) : Color(tb: 0xFFF3D6)
        case .weather:
            text = dark ? Color(tb: 0xBFD6FF) : Color(tb: 0x1F4F8F)
            fill = dark ? Color.white.opacity(0.10) : Color(tb: 0xE6F0FE)
        }
        return HStack(spacing: 3) {
            if let icon = chip.icon {
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .bold))
                    .symbolRenderingMode(chip.tone == .weather ? SymbolRenderingMode.multicolor : SymbolRenderingMode.monochrome)
            }
            Text(chip.text)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
        }
        .fixedSize()
        .foregroundStyle(text)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(fill, in: Capsule())
    }

    // MARK: 頁尾

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "map.fill")
                .font(.system(size: 11))
                .foregroundStyle(accent)
            Text(plan.displayTitle)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(pal.label)
                .lineLimit(1)
            if pageCount > 1 {
                // 名字太長時縮的是名字，頁碼一定看得到
                Text(pageText)
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(pal.label)
                    .fixedSize()
            }
            Spacer(minLength: 6)
            if showsWeather {
                // Apple 規定：顯示了 WeatherKit 的資料就必須標示出處（圖片裡放不了連結，寫出處就好）
                HStack(spacing: 2) {
                    Image(systemName: "apple.logo").font(.system(size: 8))
                    Text("天氣")
                }
                .font(.system(size: 10))
                .foregroundStyle(pal.label.opacity(0.8))
            }
            Text("LifeGood 美好人生")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(pal.label.opacity(0.8))
        }
        .padding(.horizontal, 6)
        .padding(.top, 2)
    }
}

// MARK: - 出圖

enum TripImageExporter {

    /// 點陣圖的尺寸預算。超過的話 pngData()／jpegData() 會**安靜地回 nil**
    ///（記憶體不足時不丟錯），使用者只看到「出圖失敗」。所以先把倍率壓進預算。
    /// [v25.679] 長邊 10,000 → 16,000：整趟分享圖改成手機寬（430）之後變得又窄又長，
    /// 47 站一張原本只能出 1.2 倍（約 520 px 寬，字糊掉）；16,000 還在 GPU 材質上限 16,384 以內，
    /// 記憶體照樣由 maxPixels 管（47 站約 2 倍、840 px 寬）
    private static let maxSide: CGFloat = 16_000
    private static let maxPixels: CGFloat = 24_000_000
    private static let maxScale: CGFloat = 3

    @MainActor
    static func render<V: View>(_ view: V) -> UIImage? {
        let renderer = ImageRenderer(content: view)
        renderer.proposedSize = .unspecified
        var size: CGSize = .zero
        renderer.render { measured, _ in size = measured }
        guard size.width > 0, size.height > 0 else { return nil }
        renderer.scale = fittingScale(for: size)
        return renderer.uiImage
    }

    private static func fittingScale(for size: CGSize) -> CGFloat {
        let longest = max(size.width, size.height)
        let area = size.width * size.height
        guard longest > 0, area > 0 else { return 1 }
        return max(1, min(maxScale, min(maxSide / longest, (maxPixels / area).squareRoot())))
    }

    @MainActor
    static func writeJPG<V: View>(_ view: V, name: String) -> URL? {
        guard let image = render(view),
              let data = image.jpegData(compressionQuality: 0.92) else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(sanitized(name) + ".jpg")
        do {
            try data.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    /// 檔名不能帶 /、: 這些字元，行程名稱是使用者自由輸入的
    private static func sanitized(_ name: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let cleaned = name.components(separatedBy: bad).joined(separator: "_")
        return cleaned.isEmpty ? "行程" : String(cleaned.prefix(60))
    }

    static let stampFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd_HHmm"; return f
    }()

    // MARK: 地圖素材

    /// 單段路線的地圖圖片
    static func legMapImage(plan: TripPlan, index: Int,
                            polyline: MKPolyline?) async -> UIImage? {
        let slots = plan.timeline
        guard slots.indices.contains(index), index > 0,
              let a = slots[index - 1].stop.coordinate,
              let b = slots[index].stop.coordinate else { return nil }
        let color = UIColor(TripDayPalette.color(slots[index].dayIndex))
        let markers = [
            TripMapSnapshot.Marker(coordinate: a, text: "\(index)",
                                   color: UIColor(TripDayPalette.color(slots[index - 1].dayIndex)),
                                   isLodging: slots[index - 1].stop.isOvernight,
                                   isMustVisit: slots[index - 1].stop.isMustVisit),
            TripMapSnapshot.Marker(coordinate: b, text: "\(index + 1)", color: color,
                                   isLodging: slots[index].stop.isOvernight,
                                   isMustVisit: slots[index].stop.isMustVisit)
        ]
        return await TripMapSnapshot.image(
            coordinates: [a, b],
            polylines: polyline.map { [($0, color)] } ?? [],
            straights: polyline == nil ? [([a, b], color)] : [],
            markers: markers,
            size: CGSize(width: TripCardStyle.legCardWidth, height: 380),
            scale: 2)
    }

    /// [v25.441] 單一景點的地圖圖片。只有一個大頭針，鏡頭拉到「認得出是哪裡」的範圍。
    static func stopMapImage(plan: TripPlan, stopId: UUID) async -> UIImage? {
        let slots = plan.timeline
        guard let slot = slots.first(where: { $0.stop.id == stopId }),
              let c = slot.stop.coordinate else { return nil }
        let color = UIColor(TripDayPalette.color(slot.dayIndex))
        return await TripMapSnapshot.image(
            coordinates: [c],
            polylines: [],
            straights: [],
            markers: [TripMapSnapshot.Marker(coordinate: c, text: "\(slot.index + 1)",
                                             color: color,
                                             isLodging: slot.stop.isOvernight,
                                             isMustVisit: slot.stop.isMustVisit)],
            size: CGSize(width: TripCardStyle.legCardWidth, height: 340),
            scale: 2)
    }

    /// 整份行程的總覽地圖（只放在第一頁）。[v25.679] 大小照新版分享圖的地圖卡（TripPlanShareCard.mapSize），
    /// 圖上 1pt＝分享圖 1pt，所以用 3 倍、大頭針縮成 0.62
    static func planMapImage(plan: TripPlan) async -> UIImage? {
        let slots = plan.timeline
        let pinned = slots.filter { $0.stop.coordinate != nil }
        guard pinned.count >= 2 else { return nil }

        var straights: [([CLLocationCoordinate2D], UIColor)] = []
        for i in 1..<slots.count {
            guard let a = slots[i - 1].stop.coordinate,
                  let b = slots[i].stop.coordinate else { continue }
            let color = UIColor(TripDayPalette.color(slots[i].dayIndex))
            // 總覽圖逐段去要真實路徑會打幾十次網路，而且縮到這個比例根本看不出差別，
            // 所以整張圖一律畫直線；要看真實路線請開 App 裡的行程路線地圖。
            straights.append(([a, b], color))
        }
        let markers = pinned.map { slot in
            TripMapSnapshot.Marker(
                coordinate: slot.stop.coordinate ?? CLLocationCoordinate2D(),
                text: "\(slot.index + 1)",
                color: UIColor(TripDayPalette.color(slot.dayIndex)),
                isLodging: slot.stop.isOvernight,
                isMustVisit: slot.stop.isMustVisit)
        }
        return await TripMapSnapshot.image(
            coordinates: pinned.compactMap { $0.stop.coordinate },
            polylines: [],
            straights: straights,
            markers: markers,
            size: TripPlanShareCard.mapSize,
            scale: 3,
            markerScale: 0.62)
    }

    // MARK: 分頁

    enum PageMode: Hashable, Identifiable {
        case single
        /// [v25.476] 只出某一天，一張。
        ///
        /// 使用者回報：切成幾張其實用不太到，真正會做的是「整趟一張」或
        /// 「我只想分享第三天」。後者原本做不到——`byDay` 是把每一天都出成
        /// 一張，想單獨傳某一天還得自己從七張裡挑。
        case day(Int)
        case byDay
        case count(Int)

        var id: String {
            switch self {
            case .single: return "1"
            case .day(let d): return "d\(d)"
            case .byDay: return "day"
            case .count(let n): return "n\(n)"
            }
        }

        var label: String {
            switch self {
            case .single: return "一整張"
            case .day(let d): return "第 \(d + 1) 天"
            case .byDay: return "一天一張"
            case .count(let n): return "\(n) 張"
            }
        }
    }

    /// [v25.679] 這一頁開頭那一站是不是前一晚的住宿、從前一頁帶過來的（一天一張、指定某一天才會）。
    /// 是的話分享圖不再畫它的卡，只在下一站上面寫「幾點從住宿出發」（TripPlanShareCard.carriedStay）
    static func carriesStay(_ pages: [[TripPlan.Slot]], index: Int, mode: PageMode) -> Bool {
        guard pages.indices.contains(index), pages[index].count > 1,
              let first = pages[index].first, first.stop.isOvernight else { return false }
        switch mode {
        case .byDay:
            guard index > 0, let prevLast = pages[index - 1].last else { return false }
            return prevLast.id == first.id
        case .day(let d):
            return first.dayIndex != d
        case .single, .count:
            return false
        }
    }

    /// 把時間軸切成幾頁。
    ///
    /// 依天切時，過夜的那一站會同時出現在前一天的結尾與隔天的開頭——它本來就是
    /// 兩天共用的那一站，只出現在其中一頁的話，另一頁會冒出一段不知從哪來的路。
    static func paginate(_ slots: [TripPlan.Slot], mode: PageMode) -> [[TripPlan.Slot]] {
        guard !slots.isEmpty else { return [] }
        switch mode {
        case .single:
            return [slots]
        case .day(let d):
            // 直接借 byDay 的切法，取出那一天那一頁：住宿接續的規則
            // （前一天的住宿站要留在這一頁開頭）才不會又寫一次。
            // byDay 的頁是按順序來的，而第 d 天的那些站只會出現在
            // 「第 d 天」那一頁的本文、以及「第 d+1 天」那一頁的開頭，
            // 所以由前往後找第一頁含有這一天的，就是本文那一頁。
            let byDay = paginate(slots, mode: .byDay)
            return byDay.first { page in page.contains { $0.dayIndex == d } }.map { [$0] } ?? []
        case .byDay:
            var pages: [[TripPlan.Slot]] = []
            var current: [TripPlan.Slot] = []
            for slot in slots {
                if let last = current.last, last.dayIndex != slot.dayIndex {
                    pages.append(current)
                    // 換日：前一站如果是住宿，這一頁也從它開始，路才接得起來
                    current = last.stop.isOvernight ? [last, slot] : [slot]
                } else {
                    current.append(slot)
                }
            }
            if !current.isEmpty { pages.append(current) }
            return pages
        case .count(let n):
            let pages = max(1, min(n, slots.count))
            let per = Int((Double(slots.count) / Double(pages)).rounded(.up))
            return stride(from: 0, to: slots.count, by: max(1, per)).map { start in
                Array(slots[start..<min(start + per, slots.count)])
            }
        }
    }
}

// MARK: - 行程圖片匯出畫面

/// 選要切成幾張、要不要帶地圖，看一眼預覽再分享。
struct TripPlanImageExportSheet: View {
    @Environment(\.dismiss) private var dismiss

    let plan: TripPlan

    /// [v25.476] 分享方式。先問「要分享什麼」，再問細節——
    /// 原本第一個問題是「要切成幾張」，但那是三個選項裡最少用的那一個。
    private enum ExportKind: String, CaseIterable, Identifiable {
        case whole, oneDay, split
        var id: String { rawValue }
        var label: String {
            switch self {
            case .whole: return "整趟一張"
            case .oneDay: return "指定某一天"
            case .split: return "切成多張"
            }
        }
        var icon: String {
            switch self {
            case .whole: return "doc.text.image"
            case .oneDay: return "calendar.day.timeline.left"
            case .split: return "rectangle.split.3x1"
            }
        }
    }

    @State private var kind: ExportKind = .whole
    /// 「指定某一天」選的是第幾天（0 起算）
    @State private var pickedDay = 0
    @State private var didPickDefaultDay = false
    /// 「切成多張」選的切法
    @State private var splitMode: TripImageExporter.PageMode = .byDay
    @State private var includeMap = true
    @State private var previewImage: UIImage?
    @State private var isPreviewing = false
    @State private var isExporting = false
    @State private var previewTask: Task<Void, Never>?
    @State private var mapImage: UIImage?
    @State private var mapLoaded = false
    @State private var shareURLs: ShareURLs?
    @State private var failed = false

    private struct ShareURLs: Identifiable {
        let id = UUID()
        let urls: [URL]
    }

    private let accent = TripDayPalette.color(0)

    private var slots: [TripPlan.Slot] { plan.timeline }

    /// 這趟有哪幾天（時間軸上真的有站的那幾天）
    private var dayIndices: [Int] {
        Array(Set(slots.map(\.dayIndex))).sorted()
    }

    /// 單日行程沒有「第幾天」可選，也沒有「一天一張」可切
    private var isMultiDay: Bool { dayIndices.count > 1 }

    private var kinds: [ExportKind] {
        var out: [ExportKind] = [.whole]
        if isMultiDay { out.append(.oneDay) }
        // 站數太少時連「切成多張」都不給：切出來會是幾張只有一兩站的圖
        if !splitOptions.isEmpty { out.append(.split) }
        return out
    }

    /// 「切成多張」底下的切法。站數不夠就不要給一堆只有一兩站的分頁選項。
    private var splitOptions: [TripImageExporter.PageMode] {
        var out: [TripImageExporter.PageMode] = []
        if isMultiDay { out.append(.byDay) }
        for n in [2, 3, 4, 6] where n < slots.count { out.append(.count(n)) }
        return out
    }

    /// 真正要出圖的切法。三個選項各自管自己的細節，合在這裡。
    private var mode: TripImageExporter.PageMode {
        switch kind {
        case .whole: return .single
        case .oneDay: return .day(pickedDay)
        case .split: return splitOptions.contains(splitMode) ? splitMode
            : (splitOptions.first ?? .single)
        }
    }

    private var pages: [[TripPlan.Slot]] {
        TripImageExporter.paginate(slots, mode: mode)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    optionCard
                    previewCard
                }
                .padding(.vertical)
            }
            .background(Color(.systemGroupedBackground))
            // [v25.679] 新版分享圖是手機寬、比較長，預覽跟著變長：分享鈕釘在下面，不用捲到底才按得到
            .safeAreaInset(edge: .bottom) {
                exportButton
                    .padding(.top, 8)
                    .padding(.bottom, 6)
                    .background(Color(.systemGroupedBackground).opacity(0.96))
            }
            .navigationTitle("分享成圖片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("關閉") { dismiss() } }
            }
            .task { await loadMap() }
            // 預設挑今天那一天。一次性：這張表上面還會疊分享面板，
            // 它關掉時 onAppear 可能再跑一次，不能把使用者選的那天蓋回去。
            .onAppear {
                guard !didPickDefaultDay else { return }
                didPickDefaultDay = true
                pickedDay = defaultDay
            }
            .onChange(of: mode) { _, _ in schedulePreview() }
            .onChange(of: includeMap) { _, _ in schedulePreview() }
            .onDisappear { previewTask?.cancel() }
            .sheet(item: $shareURLs) { item in
                ShareSheet(items: item.urls)
                    .appStores()
            }
            .alert("出圖失敗", isPresented: $failed) {
                Button("好", role: .cancel) {}
            } message: {
                Text("這份行程太長，圖片做不出來。試試切成更多張，或關掉地圖再試一次。")
            }
        }
    }

    // MARK: 選項

    private var optionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("要分享什麼")
                .font(.subheadline.weight(.semibold))
            // 第一層：整趟／某一天／切成多張。三個並排，不用捲
            HStack(spacing: 8) {
                ForEach(kinds) { option in
                    Button {
                        kind = option
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: option.icon)
                                .font(.system(size: 14, weight: .semibold))
                            Text(option.label)
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(option == kind ? accent : Color(.tertiarySystemFill),
                                    in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(option == kind ? .white : .primary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            // 第二層：選了哪一天／怎麼切
            if kind == .oneDay { dayChips }
            if kind == .split { splitChips }
            Toggle(isOn: $includeMap) {
                VStack(alignment: .leading, spacing: 1) {
                    // 只有一張時不要講「第一張」——那會讓人以為還有第二張
                    Text(pages.count > 1 ? "第一張帶路線地圖" : "帶路線地圖")
                        .font(.subheadline)
                    Text("把所有景點畫在地圖上，依天分色")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .tint(accent)
            .disabled(mapImage == nil && mapLoaded)
            Text(summaryText)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal)
    }

    /// 「指定某一天」的日期膠囊。顏色沿用時間軸那一天的色系，
    /// 跟行程頁對得起來（第 3 天在哪一頁都是同一個橘）。
    private var dayChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(dayIndices, id: \.self) { d in
                    let c = TripDayPalette.color(d)
                    Button {
                        pickedDay = d
                    } label: {
                        HStack(spacing: 5) {
                            Circle().fill(d == pickedDay ? Color.white : c)
                                .frame(width: 6, height: 6)
                            Text(dayChipText(d))
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(d == pickedDay ? c : Color(.tertiarySystemFill),
                                    in: Capsule())
                        .foregroundStyle(d == pickedDay ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    /// 「第 3 天 10/5」
    private func dayChipText(_ d: Int) -> String {
        let date = Calendar.current.date(byAdding: .day, value: d, to: plan.startDate)
            ?? plan.startDate
        return "第 \(d + 1) 天 " + Self.chipDayFmt.string(from: date)
    }

    private static let chipDayFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_Hant_TW")
        f.dateFormat = "M/d"; return f
    }()

    /// 預設挑哪一天：今天就在這趟裡的話就是今天，否則第一天。
    /// 出門在外要分享的九成是「今天走了哪些地方」。
    private var defaultDay: Int {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let start = cal.startOfDay(for: plan.startDate)
        guard let diff = cal.dateComponents([.day], from: start, to: today).day,
              dayIndices.contains(diff) else { return dayIndices.first ?? 0 }
        return diff
    }

    /// 「切成多張」底下的切法膠囊
    private var splitChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(splitOptions) { option in
                    Button {
                        splitMode = option
                    } label: {
                        Text(option.label)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(option == mode ? accent : Color(.tertiarySystemFill),
                                        in: Capsule())
                            .foregroundStyle(option == mode ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    /// 字串在 ViewBuilder 外組好
    private var summaryText: String {
        let all = pages
        // 帶過來的住宿不算站數（分享圖上它只是「幾點從住宿出發」那一列）
        let counts = all.indices.map { i in
            all[i].count - (TripImageExporter.carriesStay(all, index: i, mode: mode) ? 1 : 0)
        }
        var t = pages.count == 1 ? "會產生 1 張圖片" : "會產生 \(pages.count) 張圖片"
        if pages.count > 1, let least = counts.min(), let most = counts.max() {
            t += least == most ? "，每張 \(most) 站" : "，每張 \(least)～\(most) 站"
        } else if let first = counts.first {
            t += "，共 \(first) 站"
        }
        // 真的有帶前一晚的住宿過來才講（指定第 1 天、沒有過夜的行程不講）
        let carried = all.indices.contains { i in TripImageExporter.carriesStay(all, index: i, mode: mode) }
        if case .day = mode, carried {
            t += "。開頭寫前一晚的住宿幾點出發，這一天的第一段路才接得起來。"
        }
        if mode == .byDay && carried {
            t += "。隔天那一張的開頭寫前一晚的住宿幾點出發，路才接得起來。"
        }
        if mapImage == nil && mapLoaded {
            t += "\n（這份行程有座標的景點不到兩個，做不出地圖）"
        }
        // [v25.679] 分享圖是手機寬：站很多的一整張會長到只能用不到 2 倍出圖，字會糊。看預覽實際用的倍率講一聲
        if let img = previewImage, img.scale < 1.95 {
            t += "\n這張很長，存出來的字會比較糊；改用〔切成多張〕會清楚很多。"
        }
        return t
    }

    // MARK: 預覽

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("預覽").font(.subheadline.weight(.semibold))
                if pages.count > 1 {
                    Text("第 1 張").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                if isPreviewing { ProgressView().scaleEffect(0.6) }
            }
            if let previewImage {
                Image(uiImage: previewImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .stroke(Color(.separator).opacity(0.2), lineWidth: 0.75))
            } else {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(.tertiarySystemFill))
                    .frame(height: 220)
                    .overlay(
                        Text(isPreviewing ? "正在產生預覽…" : "預覽產生失敗")
                            .font(.caption).foregroundStyle(.secondary)
                    )
            }
        }
        .padding(14)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal)
    }

    private var exportButton: some View {
        Button {
            Task { await export() }
        } label: {
            HStack(spacing: 6) {
                if isExporting {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: "square.and.arrow.up")
                }
                Text(isExporting ? "正在產生…"
                     : (pages.count <= 1 ? "產生並分享" : "產生並分享 \(pages.count) 張"))
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(LinearGradient(colors: [accent, accent.opacity(0.75)],
                                       startPoint: .leading, endPoint: .trailing))
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .disabled(isExporting || pages.isEmpty)
        .padding(.horizontal)
    }

    // MARK: 產生

    @MainActor
    private func loadMap() async {
        guard !mapLoaded else { return }
        // 分享圖是同步畫出來的，畫的當下只讀得到快取——先把天氣抓齊，
        // 不然圖上會缺一塊而且不會有任何提示
        await TripWeatherStore.shared.preload(
            plan.timeline
                .filter { TripWeatherStore.isWithinForecastRange($0.arrival) }
                .compactMap { $0.stop.coordinate })
        // [v25.679] 看板的招牌：內建表查得到就不連網，查不到才問 Apple（跟行程頁看板同一支）。
        // 查到的存在 TripPlaceNameStore，出圖時才讀（card(at:)）：行程頁那邊還在查的話，按分享時多半已經查到了
        let all = plan.timeline
        if let city = TripBoardCity.pick(slots: all, places: all.map { TripPlaceName.parse($0.stop.address) }) {
            await TripPlaceNameStore.shared.resolveIfNeeded(place: city.place, coordinate: city.coordinate)
        }
        mapImage = await TripImageExporter.planMapImage(plan: plan)
        mapLoaded = true
        schedulePreview()
    }

    private func schedulePreview() {
        previewTask?.cancel()
        isPreviewing = true
        previewTask = Task {
            // 選項連按時不要每按一次就畫一張大圖
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                previewImage = TripImageExporter.render(card(at: 0))
                isPreviewing = false
            }
        }
    }

    @MainActor
    private func card(at index: Int) -> TripPlanShareCard {
        // 時間軸、城市、看板資料各算一次（plan.timeline 每叫一次就重排整條）
        let timeline = plan.timeline
        let places = timeline.map { TripPlaceName.parse($0.stop.address) }
        let all = TripImageExporter.paginate(timeline, mode: mode)
        let board = TripBoardData.shape(plan: plan, slots: timeline, places: places)
        // 航廈招牌／路標的城市名（同行程頁看板的 citySign）：查不到是 nil，招牌不寫字
        let sign = board.city.flatMap { c in
            TripPlaceNameStore.shared.resolved(place: c.place, coordinate: c.coordinate)?.romaji.uppercased()
        }
        return TripPlanShareCard(
            plan: plan,
            slots: all.indices.contains(index) ? all[index] : [],
            pageIndex: index,
            pageCount: all.count,
            mapImage: (index == 0 && includeMap) ? mapImage : nil,
            // [v25.679] 看板跟行程頁同一支（TripBoardData.shape）：分享圖不放照片和金額
            board: board,
            sign: sign,
            places: places,
            carriedStay: TripImageExporter.carriesStay(all, index: index, mode: mode))
    }

    @MainActor
    private func export() async {
        guard !isExporting else { return }
        isExporting = true
        defer { isExporting = false }

        let stamp = TripImageExporter.stampFormatter.string(from: Date())
        var urls: [URL] = []
        for index in pages.indices {
            // 每張之間讓一下，長行程出圖時畫面才不會整個凍住
            await Task.yield()
            let suffix = pages.count > 1 ? "_\(index + 1)" : ""
            guard let url = TripImageExporter.writeJPG(
                card(at: index),
                name: "\(plan.displayTitle)_\(stamp)\(suffix)") else { continue }
            urls.append(url)
        }
        guard !urls.isEmpty else { failed = true; return }
        shareURLs = ShareURLs(urls: urls)
    }
}
