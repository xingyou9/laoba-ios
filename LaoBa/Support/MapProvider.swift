import SwiftUI
import MapKit

/// 地图来源：Apple 原生 / 高德栅格瓦片 / 谷歌栅格瓦片 / 百度（需官方 SDK AK）
enum MapProvider: String, CaseIterable, Identifiable {
    case apple
    case amap
    case baidu
    case google

    var id: String { rawValue }

    var title: String {
        switch self {
        case .apple: return "Apple 地图"
        case .amap: return "高德地图"
        case .baidu: return "百度地图"
        case .google: return "谷歌地图"
        }
    }

    var credit: String {
        switch self {
        case .apple: return "Apple 地图"
        case .amap: return "© 高德地图"
        case .baidu: return "© 百度地图"
        case .google: return "© Google"
        }
    }

    /// 高德与谷歌可使用公开栅格瓦片（无需 SDK / Key）。百度瓦片为 BD09 私有投影，
    /// 必须接入百度地图 SDK 并配置 AK，这里不提供（选中时给出提示并回退到高德）。
    var usesRasterTiles: Bool {
        self == .amap || self == .google
    }

    /// 每个叠加层的瓦片模板：标准 / 卫星 / 混合
    func tileTemplates(for mode: MapStyleMode) -> [String] {
        switch self {
        case .amap:
            let standard = "https://webrd01.is.autonavi.com/appmaptile?lang=zh_cn&size=1&scale=1&style=8&x={x}&y={y}&z={z}"
            let satellite = "https://webst01.is.autonavi.com/appmaptile?style=6&x={x}&y={y}&z={z}"
            let label = "https://webst01.is.autonavi.com/appmaptile?style=8&x={x}&y={y}&z={z}"
            switch mode {
            case .standard: return [standard]
            case .imagery: return [satellite]
            case .hybrid: return [satellite, label]
            }
        case .google:
            let lyrs: String
            switch mode {
            case .standard: lyrs = "m"
            case .imagery: lyrs = "s"
            case .hybrid: lyrs = "y"
            }
            return ["https://mt1.google.com/vt/lyrs=\(lyrs)&x={x}&y={y}&z={z}"]
        default:
            return []
        }
    }
}

/// 瓦片地图标注种类
enum MapPinKind: String {
    case place
    case picked
    case active
    case vpn
}

/// 第三方瓦片地图（MKMapView）的标注对象
final class MapPinAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let title: String?
    let kind: MapPinKind

    init(kind: MapPinKind, coordinate: CLLocationCoordinate2D, title: String?) {
        self.kind = kind
        self.coordinate = coordinate
        self.title = title
        super.init()
    }
}

/// 基于 MKMapView + MKTileOverlay 的第三方栅格瓦片地图（高德 / 谷歌），支持标准、卫星、混合，
/// 并绘制收藏位置、选点、模拟点与 VPN 定位标注，且把拖动/缩放后的区域回写到绑定。
struct TileMapView: UIViewRepresentable {
    let provider: MapProvider
    let layer: MapStyleMode
    @Binding var region: MKCoordinateRegion
    let reloadToken: Int
    let pins: [MapPinAnnotation]
    var onTap: (CLLocationCoordinate2D) -> Void

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView(frame: .zero)
        map.delegate = context.coordinator
        map.showsCompass = false
        map.showsScale = false
        map.isRotateEnabled = false
        map.pointOfInterestFilter = .excludingAll
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        map.addGestureRecognizer(tap)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        context.coordinator.parent = self
        let key = "\(provider.rawValue)-\(layer.rawValue)"
        if context.coordinator.configuredKey != key {
            context.coordinator.configuredKey = key
            map.removeOverlays(map.overlays)
            let templates = provider.tileTemplates(for: layer)
            for (index, template) in templates.enumerated() {
                let overlay = MKTileOverlay(urlTemplate: template)
                overlay.canReplaceMapContent = index == 0
                overlay.minimumZ = 3
                overlay.maximumZ = 19
                overlay.tileSize = CGSize(width: 256, height: 256)
                map.addOverlay(overlay, level: .aboveLabels)
            }
            map.setRegion(region, animated: false)
            context.coordinator.lastToken = reloadToken
        } else if context.coordinator.lastToken != reloadToken {
            context.coordinator.lastToken = reloadToken
            map.setRegion(region, animated: true)
        }
        context.coordinator.syncPins(on: map, pins: pins)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: TileMapView
        var configuredKey = ""
        var lastToken = -1
        var lastPinKey = ""
        var pinCache: [String: (image: UIImage, anchorY: CGFloat)] = [:]

        init(_ parent: TileMapView) {
            self.parent = parent
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tile = overlay as? MKTileOverlay {
                let renderer = MKTileOverlayRenderer(tileOverlay: tile)
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let pin = annotation as? MapPinAnnotation else { return nil }
            let identifier = "tile-map-pin"
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: identifier)
                ?? MKAnnotationView(annotation: pin, reuseIdentifier: identifier)
            view.annotation = pin
            view.canShowCallout = false
            view.isEnabled = false
            let rendered = MainActor.assumeIsolated {
                renderedPin(kind: pin.kind, title: pin.title ?? "")
            }
            if let rendered {
                view.image = rendered.image
                view.frame = CGRect(origin: .zero, size: rendered.image.size)
                // 让标注尖端/中心落在真实经纬度上，避免整列偏移
                view.centerOffset = CGPoint(x: 0, y: rendered.image.size.height / 2 - rendered.anchorY)
            }
            return view
        }

        @MainActor
        private func renderedPin(kind: MapPinKind, title: String) -> (image: UIImage, anchorY: CGFloat)? {
            let cacheKey = "\(kind.rawValue)|\(title)"
            if let cached = pinCache[cacheKey] { return cached }
            let content = TileMapPinView(kind: kind, title: title)
            let renderer = ImageRenderer(content: content)
            let displayScale = UITraitCollection.current.displayScale
            renderer.scale = displayScale > 0 ? displayScale : 2
            guard let image = renderer.uiImage else { return nil }
            let anchorY: CGFloat
            switch kind {
            case .place: anchorY = 4 + 28 * 1.41421356
            case .picked: anchorY = 4 + 32 * 1.41421356
            case .active: anchorY = 4 + 12
            case .vpn: anchorY = 4 + 13
            }
            let result = (image, anchorY)
            pinCache[cacheKey] = result
            return result
        }

        func syncPins(on map: MKMapView, pins: [MapPinAnnotation]) {
            let key = pins.map {
                "\($0.kind.rawValue)|\($0.title ?? "")|\(String(format: "%.6f", $0.coordinate.latitude))|\(String(format: "%.6f", $0.coordinate.longitude))"
            }.joined(separator: ";")
            guard key != lastPinKey else { return }
            lastPinKey = key
            let existing = map.annotations.compactMap { $0 as? MapPinAnnotation }
            if !existing.isEmpty { map.removeAnnotations(existing) }
            // 高德瓦片为 GCJ-02 投影，标注按同坐标系换算后绘制，才能与道路对齐
            let displayPins: [MapPinAnnotation]
            if parent.provider == .amap {
                displayPins = pins.map {
                    MapPinAnnotation(
                        kind: $0.kind,
                        coordinate: CoordTransform.wgs84ToGcj02($0.coordinate),
                        title: $0.title
                    )
                }
            } else {
                displayPins = pins
            }
            if !displayPins.isEmpty { map.addAnnotations(displayPins) }
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            let newRegion = mapView.region
            let current = parent.region
            let moved = abs(newRegion.center.latitude - current.center.latitude) > 1e-6
                || abs(newRegion.center.longitude - current.center.longitude) > 1e-6
                || abs(newRegion.span.latitudeDelta - current.span.latitudeDelta) > 1e-6
            guard moved else { return }
            let binding = parent.$region
            DispatchQueue.main.async {
                binding.wrappedValue = newRegion
            }
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let map = gesture.view as? MKMapView else { return }
            let point = gesture.location(in: map)
            let raw = map.convert(point, toCoordinateFrom: map)
            // 高德瓦片上点到的屏幕位置是 GCJ-02 坐标，换回 WGS-84 再保存
            let coordinate = parent.provider == .amap ? CoordTransform.gcj02ToWgs84(raw) : raw
            parent.onTap(coordinate)
        }
    }
}

// MARK: - 标注视觉（SwiftUI，供瓦片地图栅格化与 Apple 地图共用）

/// 收藏位置 / 选点水滴标记：外接正方形内旋转 45°，尖端精确落在底部中心
struct TeardropPin: View {
    let color: Color
    var size: CGFloat = 30

    var body: some View {
        let side = size * 1.41421356
        ZStack {
            let shape = UnevenRoundedRectangle(
                topLeadingRadius: size / 2,
                bottomLeadingRadius: 3,
                bottomTrailingRadius: size / 2,
                topTrailingRadius: size / 2,
                style: .continuous
            )
            shape
                .fill(color)
                .overlay(shape.strokeBorder(Color.white, lineWidth: 2.5))
                .frame(width: size, height: size)
                .rotationEffect(.degrees(-45))
            Circle()
                .fill(Color.white)
                .frame(width: size * 0.28, height: size * 0.28)
        }
        .frame(width: side, height: side)
        .shadow(color: .black.opacity(0.2), radius: 2.5, y: 1.5)
    }
}

/// 地图标注下方的名称胶囊
struct MapPinLabel: View {
    let text: String
    var color: Color = Color(red: 0.16, green: 0.16, blue: 0.18).opacity(0.84)

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.white)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .frame(maxWidth: 132)
            .background(Capsule().fill(color))
    }
}

/// 第三方瓦片地图上栅格化的标注视图
private struct TileMapPinView: View {
    let kind: MapPinKind
    let title: String

    var body: some View {
        VStack(spacing: 3) {
            marker
            MapPinLabel(text: labelText, color: labelColor)
        }
        .padding(4)
    }

    @ViewBuilder private var marker: some View {
        switch kind {
        case .place:
            TeardropPin(color: LBTheme.indigo, size: 28)
        case .picked:
            TeardropPin(color: LBTheme.blue, size: 32)
        case .active:
            ZStack {
                Circle().fill(LBTheme.mint).frame(width: 24, height: 24)
                Image(systemName: "figure.walk")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
            }
            .overlay(Circle().strokeBorder(Color.white, lineWidth: 2.5))
            .frame(width: 24, height: 24)
            .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
        case .vpn:
            ZStack {
                Circle().fill(LBTheme.mint).frame(width: 26, height: 26)
                Image(systemName: "location.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
            }
            .overlay(Circle().strokeBorder(Color.white, lineWidth: 2.5))
            .frame(width: 26, height: 26)
            .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
        }
    }

    private var labelText: String {
        switch kind {
        case .place: return title.isEmpty ? "收藏位置" : title
        case .picked: return title.isEmpty ? "地图位置" : title
        case .active: return title.isEmpty ? "模拟点" : "模拟点 · \(title)"
        case .vpn: return "VPN 定位"
        }
    }

    private var labelColor: Color {
        switch kind {
        case .place, .picked: return Color(red: 0.16, green: 0.16, blue: 0.18).opacity(0.84)
        case .active, .vpn: return LBTheme.mint
        }
    }
}
