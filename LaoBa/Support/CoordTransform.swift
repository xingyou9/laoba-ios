import Foundation
import CoreLocation

/// 坐标系转换：WGS84（GPS）<-> GCJ02（国测局）<-> BD09（百度）
/// 对应原 Android 版「BD09 坐标系 / GPS 坐标系」输入选项。
enum CoordTransform {
    private static let a = 6378245.0
    private static let ee = 0.00669342162296594323
    private static let xPi = Double.pi * 3000.0 / 180.0

    static func isOutOfChina(_ coord: CLLocationCoordinate2D) -> Bool {
        let lng = coord.longitude
        let lat = coord.latitude
        return lng < 72.004 || lng > 137.8347 || lat < 0.8293 || lat > 55.8271
    }

    private static func transformLat(_ x: Double, _ y: Double) -> Double {
        var ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * Double.pi) + 20.0 * sin(2.0 * x * Double.pi)) * 2.0 / 3.0
        ret += (20.0 * sin(y * Double.pi) + 40.0 * sin(y / 3.0 * Double.pi)) * 2.0 / 3.0
        ret += (160.0 * sin(y / 12.0 * Double.pi) + 320.0 * sin(y * Double.pi / 30.0)) * 2.0 / 3.0
        return ret
    }

    private static func transformLng(_ x: Double, _ y: Double) -> Double {
        var ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * Double.pi) + 20.0 * sin(2.0 * x * Double.pi)) * 2.0 / 3.0
        ret += (20.0 * sin(x * Double.pi) + 40.0 * sin(x / 3.0 * Double.pi)) * 2.0 / 3.0
        ret += (150.0 * sin(x / 12.0 * Double.pi) + 300.0 * sin(x / 30.0 * Double.pi)) * 2.0 / 3.0
        return ret
    }

    static func wgs84ToGcj02(_ coord: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        if isOutOfChina(coord) { return coord }
        let dLat = transformLat(coord.longitude - 105.0, coord.latitude - 35.0)
        let dLng = transformLng(coord.longitude - 105.0, coord.latitude - 35.0)
        let radLat = coord.latitude / 180.0 * Double.pi
        var magic = sin(radLat)
        magic = 1 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        let lat = coord.latitude + (dLat * 180.0) / ((a * (1 - ee)) / (magic * sqrtMagic) * Double.pi)
        let lng = coord.longitude + (dLng * 180.0) / (a / sqrtMagic * cos(radLat) * Double.pi)
        return CLLocationCoordinate2D(latitude: lat, longitude: lng)
    }

    static func gcj02ToWgs84(_ coord: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        if isOutOfChina(coord) { return coord }
        let gcj = wgs84ToGcj02(coord)
        return CLLocationCoordinate2D(
            latitude: coord.latitude * 2 - gcj.latitude,
            longitude: coord.longitude * 2 - gcj.longitude
        )
    }

    static func gcj02ToBd09(_ coord: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        let x = coord.longitude
        let y = coord.latitude
        let z = sqrt(x * x + y * y) + 0.00002 * sin(y * xPi)
        let theta = atan2(y, x) + 0.000003 * cos(x * xPi)
        return CLLocationCoordinate2D(latitude: z * sin(theta) + 0.006, longitude: z * cos(theta) + 0.0065)
    }

    static func bd09ToGcj02(_ coord: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        let x = coord.longitude - 0.0065
        let y = coord.latitude - 0.006
        let z = sqrt(x * x + y * y) - 0.00002 * sin(y * xPi)
        let theta = atan2(y, x) - 0.000003 * cos(x * xPi)
        return CLLocationCoordinate2D(latitude: z * sin(theta), longitude: z * cos(theta))
    }

    static func wgs84ToBd09(_ coord: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        gcj02ToBd09(wgs84ToGcj02(coord))
    }

    static func bd09ToWgs84(_ coord: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        gcj02ToWgs84(bd09ToGcj02(coord))
    }

    /// 按来源坐标系（GPS = WGS-84 / GCJ02 / BD09）转换为应用内部使用的 WGS-84 坐标
    static func toWGS84(_ coord: CLLocationCoordinate2D, system: String) -> CLLocationCoordinate2D {
        switch system {
        case "BD09": return bd09ToWgs84(coord)
        case "GCJ02": return gcj02ToWgs84(coord)
        default: return coord
        }
    }

    /// 从 WGS-84 转换为指定坐标系
    static func fromWGS84(_ coord: CLLocationCoordinate2D, system: String) -> CLLocationCoordinate2D {
        switch system {
        case "BD09": return wgs84ToBd09(coord)
        case "GCJ02": return wgs84ToGcj02(coord)
        default: return coord
        }
    }
}
