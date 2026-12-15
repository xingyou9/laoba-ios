import SwiftUI
import MapKit
import CoreLocation
import UIKit

enum MapStyleMode: String, CaseIterable, Identifiable {
    case standard
    case imagery
    case hybrid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "普通图"
        case .imagery: return "卫星图"
        case .hybrid: return "混合图"
        }
    }

    var style: MapStyle {
        switch self {
        case .standard: return .standard
        case .imagery: return .imagery
        case .hybrid: return .hybrid
        }
    }
}

struct MapHomeView: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var toast = ToastCenter()
    @StateObject private var locator = LocationProvider()

    @State private var camera: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 39.9087, longitude: 116.3975),
            span: MKCoordinateSpan(latitudeDelta: 0.04, longitudeDelta: 0.04)
        )
    )
    @State private var picked: CLLocationCoordinate2D?
    @State private var pickedName: String = "地图位置"
    @State private var searchText: String = ""
    @State private var results: [MKMapItem] = []
    @State private var searching = false
    @State private var styleMode: MapStyleMode = .standard
    @State private var showCoordInput = false
    @State private var showPlaces = false
    @State private var provider: MapProvider = .apple
    @State private var tileRegion: MKCoordinateRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 39.9087, longitude: 116.3975),
        span: MKCoordinateSpan(latitudeDelta: 0.04, longitudeDelta: 0.04)
    )
    @State private var reloadToken = 0
    @State private var showWeather = false
    @StateObject private var weather = WeatherService()
    @ObservedObject private var wloc = WlocController.shared

    var body: some View {
        ZStack {
            MapReader { proxy in
                if provider == .apple {
                Map(position: $camera) {
                    if let picked {
                        Annotation(pickedName.isEmpty ? "地图位置" : pickedName, coordinate: picked, anchor: .bottom) {
                            TeardropPin(color: LBTheme.blue, size: 32)
                                .overlay(alignment: .bottom) {
                                    MapPinLabel(text: pickedName.isEmpty ? "地图位置" : pickedName)
                                        .offset(y: 23)
                                }
                        }
                    }
                    ForEach(store.places) { place in
                        Annotation(place.name, coordinate: place.coordinate, anchor: .bottom) {
                            TeardropPin(color: LBTheme.indigo, size: 28)
                                .overlay(alignment: .bottom) {
                                    MapPinLabel(text: place.name)
                                        .offset(y: 21)
                                }
                        }
                    }
                    if let active = store.activePoint {
                        Annotation("当前模拟点", coordinate: active.coordinate) {
                            ActivePointBadge().offset(y: 18)
                        }
                    }
                    if let vpnCoord = wloc.current {
                        Annotation("VPN 定位", coordinate: vpnCoord) {
                            ZStack {
                                Circle()
                                    .fill(LBTheme.mint)
                                    .frame(width: 26, height: 26)
                                Image(systemName: "location.fill")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            .overlay(Circle().strokeBorder(Color.white, lineWidth: 2.5))
                            .shadow(color: Color.black.opacity(0.18), radius: 4, y: 2)
                        }
                    }
                }
                .mapStyle(styleMode.style)
                .onMapCameraChange(frequency: .onEnd) { context in
                    tileRegion = context.region
                }
                .onTapGesture { point in
                    if let coordinate = proxy.convert(point, from: .local) {
                        picked = coordinate
                        pickedName = "地图位置"
                        results = []
                        reverseName(for: coordinate)
                        weather.refresh(latitude: coordinate.latitude, longitude: coordinate.longitude, name: "地图位置")
                    }
                }
                } else {
                    TileMapView(provider: provider, layer: styleMode, region: $tileRegion, reloadToken: reloadToken, pins: tilePins) { coordinate in
                        picked = coordinate
                        pickedName = "地图位置"
                        results = []
                        reverseName(for: coordinate)
                        weather.refresh(latitude: coordinate.latitude, longitude: coordinate.longitude, name: "地图位置")
                    }
                    .ignoresSafeArea()
                }
            }
            .ignoresSafeArea()

            VStack(spacing: 10) {
                topBar
                if wloc.isConnected {
                    vpnBanner
                }
                HStack {
                    Spacer()
                    weatherChip
                }
                if showWeather {
                    weatherCard
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                Spacer(minLength: 0)
                HStack {
                    Spacer()
                    VStack(spacing: 10) {
                        GlassIconButton(icon: "location.fill") {
                            goCurrentLocation()
                        }
                        GlassIconButton(icon: "keyboard") {
                            showCoordInput = true
                        }
                    }
                }
                bottomPanel
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 98)
        }
        .toastOverlay(toast)
        .sheet(isPresented: $showCoordInput) {
            CoordinateInputSheet { coordinate, system in
                picked = coordinate
                pickedName = system == "BD09" ? "BD-09 坐标点" : (system == "GCJ02" ? "GCJ-02 坐标点" : "坐标输入点")
                results = []
                moveCamera(to: coordinate, spanDelta: 0.012)
                toast.show("位置已定位到地图")
            }
        }
        .sheet(isPresented: $showPlaces) {
            SavedPlacesSheet { place in
                moveCamera(to: place.coordinate, spanDelta: 0.012)
                picked = place.coordinate
                pickedName = place.name
                results = []
            }
            .environmentObject(store)
        }
        .onAppear {
            locator.onUpdate = { coordinate in
                picked = coordinate
                pickedName = "当前位置"
                moveCamera(to: coordinate, spanDelta: 0.008)
            }
            let center = camera.region?.center ?? tileRegion.center
            weather.refresh(latitude: center.latitude, longitude: center.longitude, name: "地图中心")
        }
        .onReceive(locator.$lastError.compactMap { $0 }) { message in
            toast.show(message)
        }
        .onChange(of: provider) { _, newValue in
            handleProviderChange(newValue)
        }
    }

    // MARK: - 地图来源与天气（Apple 地图风格悬浮胶囊）

    private func handleProviderChange(_ newValue: MapProvider) {
        if newValue == .baidu {
            toast.show("百度地图使用 BD09 私有投影，需接入百度地图 SDK 与 AK；已临时切换到高德地图")
            provider = .amap
            return
        }
        reloadToken += 1
        if newValue.usesRasterTiles {
            toast.show("已切换到\(newValue.title) · \(styleMode.title)")
        }
        let center = tileRegion.center
        weather.refresh(latitude: center.latitude, longitude: center.longitude, name: pickedName)
    }

    private var weatherChip: some View {
        Button {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                showWeather.toggle()
            }
            if showWeather, let picked {
                weather.refresh(latitude: picked.latitude, longitude: picked.longitude, name: pickedName, force: true)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: weather.snapshot.symbol)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(weather.snapshot.tint)
                Text("\(Int(weather.snapshot.temperature.rounded()))°")
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(LBTheme.ink)
            }
            .padding(.horizontal, 13)
            .frame(height: 38)
            .glassEffect(.regular.interactive(), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var weatherCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: weather.snapshot.symbol)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(weather.snapshot.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Int(weather.snapshot.temperature.rounded()))°")
                        .font(.system(size: 34, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(LBTheme.ink)
                    Text(weather.snapshot.condition)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(LBTheme.ink)
                }
                Spacer(minLength: 0)
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { showWeather = false }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(LBTheme.subInk.opacity(0.55))
                }
                .buttonStyle(.plain)
            }
            Text(weather.placeName)
                .font(.system(size: 13))
                .foregroundStyle(LBTheme.subInk)
            HStack(spacing: 10) {
                Text("最高 \(Int(weather.snapshot.high.rounded()))°")
                Text("最低 \(Int(weather.snapshot.low.rounded()))°")
                Text("体感 \(Int(weather.snapshot.apparent.rounded()))°")
            }
            .font(.system(size: 12))
            .monospacedDigit()
            .foregroundStyle(LBTheme.subInk)
            Divider().opacity(0.4)
            HStack(spacing: 26) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("湿度").font(.system(size: 11)).foregroundStyle(LBTheme.subInk)
                    Text("\(Int(weather.snapshot.humidity.rounded()))%")
                        .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("风速").font(.system(size: 11)).foregroundStyle(LBTheme.subInk)
                    Text("\(Int(weather.snapshot.wind.rounded())) km/h")
                        .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                }
            }
            .foregroundStyle(LBTheme.ink)
            Text(weather.snapshot.isLive ? "实时天气 · Open-Meteo" : "离线示例 · 联网后自动更新")
                .font(.system(size: 11))
                .foregroundStyle(LBTheme.subInk)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    /// 第三方瓦片地图的标注数据：收藏位置、选点、模拟点、VPN 定位
    private var tilePins: [MapPinAnnotation] {
        var items: [MapPinAnnotation] = []
        for place in store.places {
            items.append(MapPinAnnotation(kind: .place, coordinate: place.coordinate, title: place.name))
        }
        if let picked {
            items.append(MapPinAnnotation(
                kind: .picked,
                coordinate: picked,
                title: pickedName.isEmpty ? "地图位置" : pickedName
            ))
        }
        if let active = store.activePoint {
            items.append(MapPinAnnotation(kind: .active, coordinate: active.coordinate, title: active.name))
        }
        if let vpn = wloc.current {
            items.append(MapPinAnnotation(kind: .vpn, coordinate: vpn, title: "VPN 定位"))
        }
        return items
    }

    // MARK: - 顶部：搜索 + 图层 + 收藏

    private var topBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(LBTheme.subInk)
                    TextField("搜索地点", text: $searchText)
                        .font(.system(size: 15, weight: .medium))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit { performSearch() }
                    if searching {
                        ProgressView().controlSize(.small)
                    } else if !searchText.isEmpty {
                        Button {
                            searchText = ""
                            results = []
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(LBTheme.subInk.opacity(0.7))
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        performSearch()
                    } label: {
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(LBTheme.blue)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .frame(height: 46)
                .glassEffect(.regular, in: Capsule())

                Menu {
                    Picker("地图来源", selection: Binding(
                        get: { provider },
                        set: { newValue in
                            // 百度瓦片为私有投影且需官方 SDK，选中时仅提示、不切换，避免地图空白闪烁
                            if newValue == .baidu {
                                toast.show("百度地图需官方 SDK，已保留当前地图来源")
                            } else {
                                provider = newValue
                            }
                        }
                    )) {
                        ForEach(MapProvider.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    Picker("地图样式", selection: $styleMode) {
                        ForEach(MapStyleMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                } label: {
                    Image(systemName: "square.3.layers.3d")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(LBTheme.ink)
                        .frame(width: 46, height: 46)
                        .glassEffect(.regular.interactive(), in: Circle())
                }

                GlassIconButton(icon: "bookmark.fill", tint: LBTheme.indigo) {
                    showPlaces = true
                }
            }

            if !results.isEmpty {
                resultsPanel
            }
        }
    }

    private var resultsPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("搜索结果")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(LBTheme.subInk)
                Spacer()
                Button("收起") { results = [] }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(LBTheme.blue)
                    .buttonStyle(.plain)
            }
            .padding(.bottom, 6)

            ForEach(Array(results.prefix(5).enumerated()), id: \.offset) { _, item in
                Button {
                    select(item)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "mappin.circle.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(LBTheme.blue)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name ?? "地图位置")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(LBTheme.ink)
                                .lineLimit(1)
                            Text(item.placemark.title ?? "")
                                .font(.system(size: 11))
                                .foregroundStyle(LBTheme.subInk)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(LBTheme.subInk.opacity(0.6))
                    }
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if item.name != results.prefix(5).last?.name {
                    Divider().opacity(0.4)
                }
            }
        }
        .glassCard(corner: 24)
    }

    // MARK: - 底部：选点卡片 / 提示

    @ViewBuilder
    private var bottomPanel: some View {
        if let picked {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    TextField("位置名称", text: $pickedName)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(LBTheme.ink)
                    GlassTag(text: "GPS", icon: "scope")
                }

                HStack(spacing: 6) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(LBTheme.blue)
                    Text(String(format: "%.6f, %.6f", picked.latitude, picked.longitude))
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(LBTheme.subInk)
                    Spacer(minLength: 0)
                }

                HStack(spacing: 8) {
                    GlassActionButton(title: "传送", icon: "paperplane.fill", prominent: true) {
                        transmit(picked)
                    }
                    GlassActionButton(title: "保存", icon: "bookmark.fill", tint: LBTheme.indigo) {
                        saveCurrentPlace(picked)
                    }
                    GlassActionButton(title: "复制", icon: "doc.on.doc", tint: LBTheme.subInk) {
                        copyCurrentCoordinate(picked)
                    }
                }

                if let active = store.activePoint {
                    HStack(spacing: 6) {
                        Image(systemName: "location.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(LBTheme.mint)
                        Text("当前模拟点：\(active.name) · \(active.coordText)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(LBTheme.subInk)
                            .lineLimit(1)
                    }
                }
            }
            .glassCard(corner: 28)
        } else {
            HStack(spacing: 10) {
                Image(systemName: "hand.tap.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(LBTheme.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("点击地图任意位置选点")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(LBTheme.ink)
                    Text("也可以搜索地名、输入坐标，或从收藏中选择")
                        .font(.system(size: 11))
                        .foregroundStyle(LBTheme.subInk)
                }
                Spacer(minLength: 0)
            }
            .glassCard(corner: 24)
        }
    }

    // MARK: - 动作

    private func currentCenter() -> CLLocationCoordinate2D {
        if let picked { return picked }
        if let region = camera.region { return region.center }
        return CLLocationCoordinate2D(latitude: 39.9087, longitude: 116.3975)
    }

    private func moveCamera(to coordinate: CLLocationCoordinate2D, spanDelta: Double = 0.012) {
        let region = MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: spanDelta, longitudeDelta: spanDelta)
        )
        withAnimation(.easeInOut(duration: 0.5)) {
            camera = .region(region)
        }
        tileRegion = region
        reloadToken += 1
        weather.refresh(latitude: coordinate.latitude, longitude: coordinate.longitude, name: pickedName)
    }

    private func performSearch() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            toast.show("请输入查找内容")
            return
        }
        searching = true
        let center = currentCenter()
        Task {
            let items = await MapSearchService.search(query: query, around: center)
            searching = false
            results = items
            if items.isEmpty {
                toast.show("没有匹配结果，请重新搜索")
            }
        }
    }

    private func select(_ item: MKMapItem) {
        let coordinate = item.placemark.coordinate
        picked = coordinate
        pickedName = item.name ?? "地图位置"
        results = []
        moveCamera(to: coordinate, spanDelta: 0.01)
    }

    private func reverseName(for coordinate: CLLocationCoordinate2D) {
        Task {
            if let name = await MapSearchService.reverseName(for: coordinate), !name.isEmpty {
                pickedName = name
            }
        }
    }

    private func goCurrentLocation() {
        if let coordinate = locator.coordinate {
            picked = coordinate
            pickedName = "当前位置"
            moveCamera(to: coordinate, spanDelta: 0.008)
            return
        }
        locator.requestOnce()
    }

    private var vpnBanner: some View {
        Button {
            UserDefaults.standard.set(true, forKey: "routeModeVpn")
            NotificationCenter.default.post(name: .openWlocRoute, object: nil)
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(LBTheme.mint)
                    .frame(width: 8, height: 8)
                    .overlay(Circle().stroke(LBTheme.mint.opacity(0.25), lineWidth: 4))
                Text("VPN 定位")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
                Text(vpnBannerText)
                    .font(.system(size: 12))
                    .foregroundStyle(LBTheme.subInk)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(LBTheme.subInk)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var vpnBannerText: String {
        if let coord = wloc.current {
            return String(format: "%.5f, %.5f", coord.latitude, coord.longitude)
        }
        return wloc.isRunning ? "正在下发路线坐标" : "隧道已连接"
    }

    private func transmit(_ coordinate: CLLocationCoordinate2D) {
        let name = pickedName.trimmingCharacters(in: .whitespacesAndNewlines)
        let place = SavedPlace(
            name: name.isEmpty ? "地图位置" : name,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            system: "GPS"
        )
        store.activePoint = place
        store.addHistory(kind: .place, title: "位置已传送", detail: "\(place.name) · \(place.coordText)")
        toast.show("位置已传送")
    }

    private func saveCurrentPlace(_ coordinate: CLLocationCoordinate2D) {
        let name = pickedName.trimmingCharacters(in: .whitespacesAndNewlines)
        let place = SavedPlace(
            name: name.isEmpty ? "地图位置" : name,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            system: "GPS"
        )
        store.savePlace(place)
        toast.show("位置已保存")
    }

    private func copyCurrentCoordinate(_ coordinate: CLLocationCoordinate2D) {
        let text = String(format: "%.6f,%.6f", coordinate.latitude, coordinate.longitude)
        UIPasteboard.general.string = text
        toast.show("位置已复制到剪贴板")
    }
}

// MARK: - 地图标注

struct ActivePointBadge: View {
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "location.fill")
                .font(.system(size: 9, weight: .bold))
            Text("模拟点")
                .font(.system(size: 10, weight: .bold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(LBTheme.mint))
        .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
    }
}

// MARK: - 坐标输入弹层

struct CoordinateInputSheet: View {
    @Environment(\.dismiss) private var dismiss

    let onConfirm: (CLLocationCoordinate2D, String) -> Void

    @State private var latitudeText = ""
    @State private var longitudeText = ""
    @State private var system = "GPS"
    @State private var errorText: String?

    var body: some View {
        ZStack {
            LiquidBackground()

            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("输入位置")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(LBTheme.ink)
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(LBTheme.subInk)
                            .frame(width: 34, height: 34)
                            .glassEffect(.regular.interactive(), in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                Picker("坐标系", selection: $system) {
                    Text("WGS-84").tag("GPS")
                    Text("GCJ-02").tag("GCJ02")
                    Text("BD-09").tag("BD09")
                }
                .pickerStyle(.segmented)
                .glassSegmentedFrame()

                inputField(title: "纬度", placeholder: "例如 39.908700", text: $latitudeText)
                inputField(title: "经度", placeholder: "例如 116.397500", text: $longitudeText)

                if let errorText {
                    Text(errorText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.red.opacity(0.85))
                }

                HStack(spacing: 10) {
                    GlassActionButton(title: "取消", tint: LBTheme.subInk) {
                        dismiss()
                    }
                    GlassActionButton(title: "传送", icon: "paperplane.fill", prominent: true, fillWidth: true) {
                        confirm()
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(22)
        }
        .presentationDetents([.height(460)])
        .presentationBackground(.clear)
        .presentationDragIndicator(.visible)
    }

    private func inputField(title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(LBTheme.subInk)
            TextField(placeholder, text: text)
                .keyboardType(.numbersAndPunctuation)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func confirm() {
        let latText = latitudeText.trimmingCharacters(in: .whitespacesAndNewlines)
        let lngText = longitudeText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let lat = Double(latText), let lng = Double(lngText),
              lat >= -90, lat <= 90, lng >= -180, lng <= 180 else {
            errorText = "输入有误，请检查输入是否合法"
            return
        }
        let source = CLLocationCoordinate2D(latitude: lat, longitude: lng)
        let wgs = CoordTransform.toWGS84(source, system: system)
        onConfirm(wgs, system)
        dismiss()
    }
}

// MARK: - 收藏位置列表

struct SavedPlacesSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let onSelect: (SavedPlace) -> Void

    var body: some View {
        ZStack {
            LiquidBackground()

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("收藏的位置")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(LBTheme.ink)
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(LBTheme.subInk)
                            .frame(width: 34, height: 34)
                            .glassEffect(.regular.interactive(), in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                if store.places.isEmpty {
                    EmptyHint(
                        icon: "bookmark",
                        title: "暂无收藏位置",
                        message: "在地图页选中位置后点击「保存」，即可在这里快速调用。"
                    )
                    Spacer(minLength: 0)
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 10) {
                            ForEach(store.places) { place in
                                HStack(spacing: 10) {
                                    Button {
                                        onSelect(place)
                                        dismiss()
                                    } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: "mappin.circle.fill")
                                                .font(.system(size: 24, weight: .semibold))
                                                .foregroundStyle(LBTheme.blue)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(place.name)
                                                    .font(.system(size: 15, weight: .semibold))
                                                    .foregroundStyle(LBTheme.ink)
                                                    .lineLimit(1)
                                                Text("\(place.coordText) · \(place.system)")
                                                    .font(.system(size: 11, design: .monospaced))
                                                    .foregroundStyle(LBTheme.subInk)
                                                    .lineLimit(1)
                                            }
                                            Spacer(minLength: 0)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        store.deletePlace(place)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(Color.red.opacity(0.8))
                                            .frame(width: 34, height: 34)
                                            .glassEffect(.regular.interactive(), in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                }
                                .glassCard(corner: 22)
                            }
                        }
                        .padding(.bottom, 20)
                    }
                }
            }
            .padding(22)
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(.clear)
        .presentationDragIndicator(.visible)
    }
}
