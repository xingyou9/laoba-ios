import Foundation
import CoreLocation

// MARK: - 数据模型

struct SavedPlace: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var latitude: Double
    var longitude: Double
    var system: String = "GPS"
    var createdAt: Date = Date()

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var coordText: String {
        String(format: "%.6f, %.6f", latitude, longitude)
    }
}

struct RoutePoint: Codable, Hashable {
    var latitude: Double
    var longitude: Double

    init(_ coordinate: CLLocationCoordinate2D) {
        latitude = coordinate.latitude
        longitude = coordinate.longitude
    }

    init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

struct SavedRoute: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var points: [RoutePoint]
    var createdAt: Date = Date()
    var preferredSpeed: Double = 3.6

    var distanceMeters: Double {
        guard points.count > 1 else { return 0 }
        var total = 0.0
        for index in 1..<points.count {
            let a = CLLocation(latitude: points[index - 1].latitude, longitude: points[index - 1].longitude)
            let b = CLLocation(latitude: points[index].latitude, longitude: points[index].longitude)
            total += a.distance(from: b)
        }
        return total
    }

    var coordinates: [CLLocationCoordinate2D] {
        points.map { $0.coordinate }
    }

    /// 依次列出各分段中心，用于编辑态打点预览
    var indexLabeledPoints: [(index: Int, coordinate: CLLocationCoordinate2D)] {
        points.enumerated().map { (offset: $0.offset, coordinate: $0.element.coordinate) }
    }
}

enum HistoryKind: String, Codable {
    case place, route, nfc, step

    var icon: String {
        switch self {
        case .place: return "mappin.and.ellipse"
        case .route: return "point.topleft.down.to.point.bottomright.curvepath"
        case .nfc: return "dot.radiowaves.right"
        case .step: return "figure.run"
        }
    }

    var label: String {
        switch self {
        case .place: return "位置"
        case .route: return "路线"
        case .nfc: return "NFC"
        case .step: return "步频"
        }
    }
}

struct HistoryItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var kind: HistoryKind
    var title: String
    var detail: String
    var createdAt: Date = Date()
}

struct AppSettings: Codable, Equatable {
    var walkSpeed: Double = 1.2
    var runSpeed: Double = 3.6
    var bikeSpeed: Double = 10.0
    var altitude: Double = 55.0
    var randomOffset: Double = 10.0
    var historyDays: Int = 7
    var coordinateSystem: String = "GPS"
    var keepScreenAwake: Bool = true
    var tickSound: Bool = true
    var targetApp: String = "全部应用"
    var naturalCadence: Bool = true
}

// MARK: - 路线几何计算

struct RouteGeometry {
    let points: [RoutePoint]
    let cumulative: [Double]
    let total: Double

    init(points: [RoutePoint]) {
        self.points = points
        var acc: [Double] = [0]
        var sum = 0.0
        if points.count > 1 {
            for index in 1..<points.count {
                let a = CLLocation(latitude: points[index - 1].latitude, longitude: points[index - 1].longitude)
                let b = CLLocation(latitude: points[index].latitude, longitude: points[index].longitude)
                sum += a.distance(from: b)
                acc.append(sum)
            }
        }
        cumulative = acc
        total = sum
    }

    /// 沿折线前进 traveled 米后的坐标与方位角
    func position(at traveled: Double) -> (coordinate: CLLocationCoordinate2D, bearing: Double) {
        guard let first = points.first else {
            return (CLLocationCoordinate2D(latitude: 39.9087, longitude: 116.3975), 0)
        }
        guard points.count > 1, total > 0 else { return (first.coordinate, 0) }
        let distance = min(max(traveled, 0), total)
        for index in 1..<points.count where distance <= cumulative[index] {
            let segStart = cumulative[index - 1]
            let segLength = cumulative[index] - segStart
            let t = segLength > 0 ? (distance - segStart) / segLength : 0
            let a = points[index - 1]
            let b = points[index]
            let lat = a.latitude + (b.latitude - a.latitude) * t
            let lng = a.longitude + (b.longitude - a.longitude) * t
            return (
                CLLocationCoordinate2D(latitude: lat, longitude: lng),
                Self.bearing(from: a.coordinate, to: b.coordinate)
            )
        }
        let last = points[points.count - 1]
        let prev = points[points.count - 2]
        return (last.coordinate, Self.bearing(from: prev.coordinate, to: last.coordinate))
    }

    static func bearing(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * Double.pi / 180
        let lat2 = b.latitude * Double.pi / 180
        let dLon = (b.longitude - a.longitude) * Double.pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let deg = atan2(y, x) * 180 / Double.pi
        return deg >= 0 ? deg : deg + 360
    }
}

// MARK: - 路线导入（剪贴板 JSON / 文本）

enum RouteImport {
    /// 支持格式：
    /// 1. {"name":"x","points":[[lat,lng],[lat,lng]]}
    /// 2. {"name":"x","points":[{"lat":..,"lng":..}, ...]}
    /// 3. [[lat,lng], ...] 或 [{"lat":..,"lng":..}, ...]
    /// 4. 纯文本每行 "lat,lng"
    static func parse(_ text: String) -> (name: String, points: [RoutePoint])? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let data = trimmed.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) {
            var name = "导入的路线"
            var raw: [[Double]] = []

            if let dict = object as? [String: Any] {
                if let n = dict["name"] as? String, !n.trimmingCharacters(in: .whitespaces).isEmpty {
                    name = n
                }
                raw = pairs(from: dict["points"])
            } else {
                raw = pairs(from: object)
            }

            let points = raw
                .filter { valid(lat: $0[0], lng: $0[1]) }
                .map { RoutePoint(latitude: $0[0], longitude: $0[1]) }
            if points.count >= 2 { return (name, points) }
        }

        var linePoints: [RoutePoint] = []
        for line in trimmed.components(separatedBy: .newlines) {
            let parts = line.split(whereSeparator: { $0 == "," || $0 == "，" || $0 == " " || $0 == "\t" })
            guard parts.count >= 2,
                  let lat = Double(parts[0]),
                  let lng = Double(parts[1]),
                  valid(lat: lat, lng: lng) else { continue }
            linePoints.append(RoutePoint(latitude: lat, longitude: lng))
        }
        return linePoints.count >= 2 ? ("导入的路线", linePoints) : nil
    }

    private static func valid(lat: Double, lng: Double) -> Bool {
        lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180 && !(lat == 0 && lng == 0)
    }

    private static func pairs(from value: Any?) -> [[Double]] {
        if let array = value as? [[Any]] {
            return array.compactMap { pair in
                guard pair.count >= 2,
                      let lat = (pair[0] as? NSNumber)?.doubleValue,
                      let lng = (pair[1] as? NSNumber)?.doubleValue else { return nil }
                return [lat, lng]
            }
        }
        if let array = value as? [[String: Any]] {
            return array.compactMap { item in
                let lat = (item["lat"] as? NSNumber)?.doubleValue ?? (item["latitude"] as? NSNumber)?.doubleValue
                let lng = (item["lng"] as? NSNumber)?.doubleValue
                    ?? (item["lon"] as? NSNumber)?.doubleValue
                    ?? (item["longitude"] as? NSNumber)?.doubleValue
                guard let lat, let lng else { return nil }
                return [lat, lng]
            }
        }
        return []
    }
}
