import MapKit
import CoreLocation

enum MapSearchService {
    /// 关键字搜索地点（返回前 8 条）
    static func search(query: String, around center: CLLocationCoordinate2D) async -> [MKMapItem] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.region = MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: 0.35, longitudeDelta: 0.35)
        )
        do {
            let response = try await MKLocalSearch(request: request).start()
            return Array(response.mapItems.prefix(8))
        } catch {
            return []
        }
    }

    /// 逆地理编码：把选中坐标转成可读地名
    static func reverseName(for coordinate: CLLocationCoordinate2D) async -> String? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let geocoder = CLGeocoder()
        guard let placemarks = try? await geocoder.reverseGeocodeLocation(location),
              let placemark = placemarks.first else { return nil }
        let parts = [placemark.name, placemark.locality, placemark.subLocality].compactMap { $0 }
        let unique = parts.reduce(into: [String]()) { result, value in
            if !result.contains(value) { result.append(value) }
        }
        return unique.isEmpty ? nil : unique.joined(separator: " ")
    }
}
