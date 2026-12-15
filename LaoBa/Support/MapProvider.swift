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

/// 基于 MKMapView + MKTileOverlay 的第三方栅格瓦片地图（高德 / 谷歌），支持标准、卫星、混合。
struct TileMapView: UIViewRepresentable {
    let provider: MapProvider
    let layer: MapStyleMode
    @Binding var region: MKCoordinateRegion
    let reloadToken: Int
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
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: TileMapView
        var configuredKey = ""
        var lastToken = -1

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

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let map = gesture.view as? MKMapView else { return }
            let point = gesture.location(in: map)
            let coordinate = map.convert(point, toCoordinateFrom: map)
            parent.onTap(coordinate)
        }
    }
}
