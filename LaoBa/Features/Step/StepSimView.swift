import SwiftUI
import UIKit
import MapKit
import CoreLocation
import AudioToolbox

struct StepSimView: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var toast = ToastCenter()

    @State private var cadence: Double = 176
    @State private var running = false
    @State private var steps: Int = 0
    @State private var elapsed: Double = 0
    @State private var baseElapsed: Double = 0
    @State private var startedAt: Date?
    @State private var timer: Timer?
    @State private var liveCadence: Double = 176
    @StateObject private var motion = MotionCadence()
    @State private var cadenceGen = NaturalCadence()

    /// 所选路线的 UUID 字符串；空字符串表示自由模式
    @AppStorage("stepRouteID") private var stepRouteID: String = ""
    @State private var routeCamera: MapCameraPosition = .region(StepSimView.defaultRegion)

    private let strideMeters: Double = 0.75

    private static let defaultRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 39.9087, longitude: 116.3975),
        span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
    )

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                LBScreenTitle(title: "步频模拟", subtitle: "节拍器 · 体感摇晃 · 路线步频")

                routeCard
                ringCard
                statsGrid
                tipCard
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .tabBarInset()
        }
        .toastOverlay(toast)
        .onChange(of: cadence) { _, _ in
            liveCadence = cadence
        }
        .onChange(of: stepRouteID) { _, _ in
            syncRouteCamera()
        }
        .onAppear {
            if !stepRouteID.isEmpty {
                let exists = UUID(uuidString: stepRouteID).flatMap { id in
                    store.routes.contains(where: { $0.id == id && $0.points.count >= 2 })
                } ?? false
                if !exists { stepRouteID = "" }
            }
            syncRouteCamera()
        }
        .onReceive(motion.$detectedBPM) { bpm in
            guard motion.isRunning, bpm >= 80 else { return }
            cadence = min(240, max(100, bpm))
        }
        .onDisappear {
            if running { stop() }
            stopTimer()
            motion.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    // MARK: - 路线选择

    private var activeRoute: SavedRoute? {
        guard !stepRouteID.isEmpty, let id = UUID(uuidString: stepRouteID) else { return nil }
        return store.routes.first(where: { $0.id == id && $0.points.count >= 2 })
    }

    private var routeGeometry: RouteGeometry? {
        guard let route = activeRoute else { return nil }
        return RouteGeometry(points: route.points)
    }

    private var routeTraveled: Double {
        guard let geometry = routeGeometry, geometry.total > 0 else { return 0 }
        return min(Double(steps) * strideMeters, geometry.total)
    }

    private var routeProgress: Double {
        guard let geometry = routeGeometry, geometry.total > 0 else { return 0 }
        return min(max(routeTraveled / geometry.total, 0), 1)
    }

    private var routeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("模拟路线")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
                Spacer()
                Text(activeRoute == nil ? "自由模式" : "沿路线模拟")
                    .font(.system(size: 12))
                    .foregroundStyle(LBTheme.subInk)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    routeChip(nil)
                    ForEach(store.routes) { route in
                        if route.points.count >= 2 {
                            routeChip(route)
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            if let route = activeRoute, let geometry = routeGeometry, geometry.total > 0 {
                routeProgressPanel(route: route, geometry: geometry)
            } else if store.routes.isEmpty {
                Text("暂无已保存路线，可在「模拟路线」中绘制并保存后再来选择。")
                    .font(.system(size: 12))
                    .foregroundStyle(LBTheme.subInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .glassCard(corner: 26)
    }

    private func routeChip(_ route: SavedRoute?) -> some View {
        let selected: Bool = {
            if let route { return activeRoute?.id == route.id }
            return activeRoute == nil
        }()
        return Button {
            selectRoute(route)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(route?.name ?? "自由模式")
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                Text(routeSubtitle(route))
                    .font(.system(size: 11))
                    .opacity(selected ? 0.85 : 0.65)
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? LBTheme.blue : LBTheme.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .glassEffect(
                selected ? .regular.tint(LBTheme.blue.opacity(0.14)).interactive() : .regular.interactive(),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(selected ? LBTheme.blue.opacity(0.16) : Color.clear, lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
    }

    private func routeSubtitle(_ route: SavedRoute?) -> String {
        guard let route else { return "不选择路线" }
        let distance = route.distanceMeters
        return "\(LBFormat.distance(distance)) \(LBFormat.distanceUnit(distance)) · \(route.points.count) 个点"
    }

    private func selectRoute(_ route: SavedRoute?) {
        guard !running else {
            toast.show("模拟中，先停止再切换路线")
            return
        }
        let nextID = route?.id.uuidString ?? ""
        guard nextID != stepRouteID else { return }
        stepRouteID = nextID
        resetCounters()
        syncRouteCamera()
        if let route {
            toast.show("已选择路线：\(route.name)")
        } else {
            toast.show("已切换为自由模式")
        }
    }

    private func syncRouteCamera() {
        guard let route = activeRoute, route.points.count >= 2 else { return }
        routeCamera = .region(RouteRunView.fitRegion(for: route.points))
    }

    private func routeProgressPanel(route: SavedRoute, geometry: RouteGeometry) -> some View {
        let total = geometry.total
        let traveled = routeTraveled
        let position = geometry.position(at: traveled)
        let track = trackCoordinates(geometry: geometry, traveled: traveled, current: position.coordinate)
        let remainingDistance = max(0, total - traveled)
        let speedPerSecond = Double(cadence) * strideMeters / 60.0
        let eta = speedPerSecond > 0 ? remainingDistance / speedPerSecond : 0

        return VStack(spacing: 10) {
            Map(position: $routeCamera, interactionModes: []) {
                MapPolyline(coordinates: route.points.map { $0.coordinate })
                    .stroke(
                        LBTheme.blue.opacity(0.26),
                        style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)
                    )
                if track.count >= 2 {
                    MapPolyline(coordinates: track)
                        .stroke(
                            LBTheme.blue,
                            style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)
                        )
                }
                if let first = route.points.first {
                    Annotation("起点", coordinate: first.coordinate) {
                        StepEndpointBadge(text: "起", tint: LBTheme.mint)
                    }
                    .annotationTitles(.hidden)
                }
                if let last = route.points.last {
                    Annotation("终点", coordinate: last.coordinate) {
                        StepEndpointBadge(text: "终", tint: LBTheme.indigo)
                    }
                    .annotationTitles(.hidden)
                }
                Annotation("步频位置", coordinate: position.coordinate) {
                    StepRouteMarker()
                }
                .annotationTitles(.hidden)
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .frame(height: 190)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5)
            )
            .allowsHitTesting(false)

            ProgressView(value: routeProgress)
                .progressViewStyle(.linear)
                .tint(LBTheme.blue)

            HStack(spacing: 0) {
                routeStat(title: "已走", value: LBFormat.distance(traveled), unit: LBFormat.distanceUnit(traveled))
                routeStat(title: "全程", value: LBFormat.distance(total), unit: LBFormat.distanceUnit(total))
                routeStat(title: "剩余", value: LBFormat.distance(remainingDistance), unit: LBFormat.distanceUnit(remainingDistance))
                routeStat(title: "预计", value: LBFormat.duration(eta), unit: "")
            }

            HStack(spacing: 6) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(LBTheme.blue)
                Text(positionLine(route: route, position: position.coordinate))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(LBTheme.subInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
        }
    }

    private func positionLine(route: SavedRoute, position: CLLocationCoordinate2D) -> String {
        let percent = Int((routeProgress * 100).rounded())
        let lat = String(format: "%.6f", position.latitude)
        let lng = String(format: "%.6f", position.longitude)
        return "\(route.name) · \(percent)% · \(lat), \(lng)"
    }

    private func trackCoordinates(
        geometry: RouteGeometry,
        traveled: Double,
        current: CLLocationCoordinate2D
    ) -> [CLLocationCoordinate2D] {
        guard geometry.points.count >= 2 else { return [] }
        var coordinates: [CLLocationCoordinate2D] = [geometry.points[0].coordinate]
        for index in 1..<geometry.points.count where geometry.cumulative[index] <= traveled {
            coordinates.append(geometry.points[index].coordinate)
        }
        coordinates.append(current)
        return coordinates
    }

    private func routeStat(title: String, value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(LBTheme.subInk)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(LBTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(LBTheme.blue)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 节拍环

    private var ringCard: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .stroke(Color(red: 0.898, green: 0.898, blue: 0.918), lineWidth: 14)
                    .frame(width: 212, height: 212)
                Circle()
                    .trim(from: 0, to: ringFraction)
                    .stroke(
                        LBTheme.blue,
                        style: StrokeStyle(lineWidth: 14, lineCap: .round)
                    )
                    .frame(width: 212, height: 212)
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.25), value: ringFraction)

                VStack(spacing: 2) {
                    Text("\(Int((running ? liveCadence : cadence).rounded()))")
                        .font(.system(size: 56, weight: .bold))
                        .tracking(-1)
                        .monospacedDigit()
                        .foregroundStyle(LBTheme.ink)
                        .contentTransition(.numericText())
                    Text("步 / 分钟")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(LBTheme.subInk)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(running ? LBTheme.mint : LBTheme.subInk.opacity(0.5))
                            .frame(width: 7, height: 7)
                        Text(running ? "模拟中" : "已停止")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(running ? LBTheme.mint : LBTheme.subInk)
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.top, 4)

            VStack(spacing: 6) {
                Slider(value: $cadence, in: 100...240, step: 1)
                    .tint(LBTheme.blue)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                HStack {
                    Text("100 慢走")
                    Spacer()
                    Text("240 冲刺")
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(LBTheme.subInk)
            }

            HStack(spacing: 8) {
                presetButton(120)
                presetButton(160)
                presetButton(176)
                presetButton(190)
            }

            HStack(spacing: 8) {
                modeChip(
                    title: store.settings.naturalCadence ? "自然波动 开" : "自然波动 关",
                    icon: "waveform.path",
                    active: store.settings.naturalCadence
                ) {
                    store.settings.naturalCadence.toggle()
                    store.save()
                }
                modeChip(
                    title: motion.isRunning ? "摇晃检测 开" : "摇晃检测",
                    icon: "iphone.gen3.radiowaves.left.and.right",
                    active: motion.isRunning
                ) {
                    toggleShake()
                }
            }

            HStack(spacing: 8) {
                GlassActionButton(
                    title: running ? "停止模拟" : "开始模拟",
                    icon: running ? "stop.fill" : "play.fill",
                    tint: LBTheme.blue,
                    prominent: true,
                    fillWidth: true
                ) {
                    if running {
                        stop()
                        toast.show("步频模拟已结束")
                    } else {
                        start()
                    }
                }

                if !running && steps > 0 {
                    GlassActionButton(title: "清零", icon: "arrow.counterclockwise", tint: LBTheme.subInk) {
                        resetCounters()
                    }
                }
            }
        }
        .glassCard(corner: 16)
    }

    private func presetButton(_ value: Double) -> some View {
        Button {
            cadence = value
        } label: {
            Text("\(Int(value))")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(cadence == value ? LBTheme.blue : LBTheme.ink)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background {
                    if cadence == value {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.white.opacity(0.78))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(LBTheme.blue.opacity(0.16), lineWidth: 0.5)
                            )
                    } else {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(LBTheme.fill)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private func modeChip(title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                Text(title).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(active ? LBTheme.blue : LBTheme.ink)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(active ? Color.white.opacity(0.78) : LBTheme.fill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(active ? LBTheme.blue.opacity(0.16) : Color.clear, lineWidth: 0.5)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func toggleShake() {
        if motion.isRunning {
            motion.stop()
            toast.show("已关闭摇晃检测")
            return
        }
        motion.start()
        if motion.isAvailable {
            toast.show("摇晃手机即可检测步频，步频会随晃动快慢变化")
        } else {
            toast.show("当前设备不支持运动传感器")
        }
    }

    // MARK: - 统计

    private var statsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            StatTile(title: "已模拟步数", value: "\(steps)", unit: "步", tint: LBTheme.blue)
            StatTile(title: "已用时", value: LBFormat.duration(elapsed), unit: "", tint: LBTheme.indigo)
            StatTile(
                title: "估算距离",
                value: LBFormat.distance(simulatedDistance),
                unit: LBFormat.distanceUnit(simulatedDistance),
                tint: LBTheme.mint
            )
            StatTile(title: "当前节拍", value: "\(Int((running ? liveCadence : cadence).rounded()))", unit: "步/分", tint: LBTheme.amber)
        }
    }

    private var tipCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LBTheme.blue)
            VStack(alignment: .leading, spacing: 4) {
                Text("节拍、摇晃检测与自动摇摆共同驱动步频节奏，步数与距离随节拍实时统计。")
                Text("路线步频：在页面上方选择「模拟路线」中已保存的路线后，步数按每步 0.75 m 换算为沿路线行进的距离，地图标记实时推进，到达终点自动结束并写入历史。")
                Text("自然波动：开启后步频会随机加快或放慢，并偶发短暂停顿，模拟真人走路节奏；关闭则为匀速节拍。")
                Text("摇晃检测：手持手机自然摆动，应用读取加速度计估算当前步频并驱动节拍；需在系统设置中允许「运动与健身」权限。")
            }
            .font(.system(size: 12, weight: .regular))
            .foregroundStyle(LBTheme.subInk)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
        }
        .glassCard(corner: 16)
    }

    private var ringFraction: Double {
        let bpm = running ? liveCadence : cadence
        return min(max((bpm - 100) / 140, 0), 1)
    }

    private var simulatedDistance: Double {
        Double(steps) * strideMeters
    }

    // MARK: - 节拍器逻辑

    private func start() {
        stopTimer()
        if let geometry = routeGeometry, geometry.total > 0, Double(steps) * strideMeters >= geometry.total - 0.0001 {
            // 已走完整条路线：重新从起点开始
            steps = 0
            elapsed = 0
            baseElapsed = 0
        }
        running = true
        startedAt = Date()
        liveCadence = cadence
        cadenceGen.reset()
        scheduleNextTick()
        if store.settings.keepScreenAwake {
            UIApplication.shared.isIdleTimerDisabled = true
        }
    }

    private func scheduleNextTick() {
        stopTimer()
        let base = max(60.0, cadence)
        var interval = 60.0 / base
        if store.settings.naturalCadence {
            if cadenceGen.shouldPause() { interval = Double.random(in: 1.2...2.4) }
            else { interval = cadenceGen.nextInterval(baseBPM: base) }
            liveCadence = min(240, max(90, 60.0 / interval))
        } else {
            liveCadence = base
        }
        let newTimer = Timer.scheduledTimer(withTimeInterval: max(0.22, interval), repeats: false) { _ in
            guard running else { return }
            stepTick()
            if running { scheduleNextTick() }
        }
        newTimer.tolerance = interval * 0.06
        timer = newTimer
    }

    private func stepTick() {
        steps += 1
        if let startedAt {
            elapsed = baseElapsed + Date().timeIntervalSince(startedAt)
        }
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred(intensity: 0.5)
        if store.settings.tickSound {
            AudioServicesPlaySystemSound(1104)
        }
        if let route = activeRoute, let geometry = routeGeometry, geometry.total > 0,
           Double(steps) * strideMeters >= geometry.total {
            let name = route.name
            stop()
            toast.show("已到达终点 · \(name)")
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func resetCounters() {
        stopTimer()
        running = false
        steps = 0
        elapsed = 0
        baseElapsed = 0
        startedAt = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func stop() {
        stopTimer()
        running = false
        if let startedAt {
            elapsed = baseElapsed + Date().timeIntervalSince(startedAt)
        }
        baseElapsed = elapsed
        startedAt = nil
        UIApplication.shared.isIdleTimerDisabled = false
        if steps > 0 {
            let route = activeRoute
            let total = routeGeometry?.total ?? 0
            let distance = route != nil ? min(Double(steps) * strideMeters, total) : simulatedDistance
            var detail = ""
            var title = "步频模拟"
            if let route {
                let percent = total > 0 ? Int((min(1, distance / total) * 100).rounded()) : 0
                title = "步频路线模拟"
                detail = "沿「\(route.name)」· 进度 \(percent)% · "
            }
            detail += "\(Int(cadence.rounded())) 步/分 · \(steps) 步 · 用时 \(LBFormat.duration(elapsed)) · 约 \(LBFormat.distance(distance))\(LBFormat.distanceUnit(distance)) · 目标 \(store.settings.targetApp)"
            store.addHistory(kind: .step, title: title, detail: detail)
        }
    }
}

// MARK: - 地图标注

private struct StepEndpointBadge: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(Circle().fill(tint))
            .overlay(Circle().stroke(Color.white, lineWidth: 2))
            .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
    }
}

private struct StepRouteMarker: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(LBTheme.blue.opacity(0.22))
                .frame(width: 38, height: 38)
            Circle()
                .fill(LBTheme.blue)
                .frame(width: 22, height: 22)
                .shadow(color: Color.black.opacity(0.18), radius: 4, y: 2)
            Circle()
                .fill(Color.white)
                .frame(width: 8, height: 8)
        }
    }
}
