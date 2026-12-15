import SwiftUI
import MapKit
import CoreLocation
import UIKit
import Combine

struct RouteRunView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var toast = ToastCenter()

    private let route: SavedRoute
    private let geometry: RouteGeometry
    private let tick = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    @State private var traveled: Double = 0
    @State private var running = true
    @State private var finished = false
    @State private var following = true
    @State private var speed: Double
    @State private var camera: MapCameraPosition

    init(route: SavedRoute) {
        self.route = route
        self.geometry = RouteGeometry(points: route.points)
        _speed = State(initialValue: route.preferredSpeed > 0 ? route.preferredSpeed : 3.6)
        _camera = State(initialValue: .region(Self.fitRegion(for: route.points)))
    }

    var body: some View {
        ZStack {
            Map(position: $camera, interactionModes: [.pan, .zoom]) {
                MapPolyline(coordinates: route.points.map { $0.coordinate })
                    .stroke(
                        LBTheme.blue.opacity(0.30),
                        style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round)
                    )

                let track = traveledCoordinates
                if track.count >= 2 {
                    MapPolyline(coordinates: track)
                        .stroke(
                            LBTheme.blue,
                            style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round)
                        )
                }

                Annotation("起点", coordinate: startCoordinate) {
                    EndpointBadge(text: "起", tint: LBTheme.mint)
                }

                if let last = route.points.last {
                    Annotation("终点", coordinate: last.coordinate) {
                        EndpointBadge(text: "终", tint: LBTheme.indigo)
                    }
                }

                Annotation("模拟位置", coordinate: currentPosition.coordinate) {
                    SimMarker(bearing: currentPosition.bearing)
                }
            }
            .mapStyle(.standard)
            .ignoresSafeArea()

            VStack(spacing: 12) {
                topBar
                Spacer(minLength: 0)
                controlCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 12)
        }
        .toastOverlay(toast)
        .onReceive(tick) { _ in
            advance()
        }
        .onAppear {
            if store.settings.keepScreenAwake {
                UIApplication.shared.isIdleTimerDisabled = true
            }
        }
        .onDisappear {
            running = false
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    // MARK: - 顶部

    private var topBar: some View {
        HStack(spacing: 10) {
            GlassIconButton(icon: "xmark", tint: LBTheme.subInk) {
                close()
            }
            Spacer()
            Text(route.name)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(LBTheme.ink)
                .lineLimit(1)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassEffect(.regular, in: Capsule())
            Spacer()
            GlassIconButton(
                icon: "location.fill",
                tint: following ? LBTheme.blue : LBTheme.subInk
            ) {
                following.toggle()
            }
        }
    }

    // MARK: - 底部控制卡

    private var controlCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(finished ? "模拟完成" : (running ? "模拟路线中" : "已暂停"))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(LBTheme.ink)
                Spacer(minLength: 0)
                Text("\(Int(progress * 100))%")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(LBTheme.blue)
            }

            ProgressView(value: progress)
                .progressViewStyle(.linear)
                .tint(LBTheme.blue)

            HStack(spacing: 0) {
                runStat(title: "已模拟", value: LBFormat.distance(traveled), unit: LBFormat.distanceUnit(traveled))
                runStat(title: "总里程", value: LBFormat.distance(geometry.total), unit: LBFormat.distanceUnit(geometry.total))
                runStat(title: "用时", value: LBFormat.duration(elapsed), unit: "")
                runStat(title: "剩余", value: LBFormat.duration(remainingTime), unit: "")
            }

            HStack(spacing: 12) {
                infoChip(icon: "speedometer", text: String(format: "%.1f m/s", speed))
                infoChip(icon: "figure.run", text: cadence > 0 ? "\(cadence) 步/分" : "骑行模式")
                infoChip(icon: "mountain.2", text: String(format: "海拔 %.0f m", store.settings.altitude))
                Spacer(minLength: 0)
            }

            Picker("速度模式", selection: $speed) {
                Text("步行 1.2").tag(1.2)
                Text("跑步 3.6").tag(3.6)
                Text("骑行 10").tag(10.0)
            }
            .pickerStyle(.segmented)
            .glassSegmentedFrame()
            .disabled(finished)

            HStack(spacing: 8) {
                if finished {
                    GlassActionButton(title: "重新模拟", icon: "arrow.counterclockwise", prominent: true, fillWidth: true) {
                        restart()
                    }
                } else {
                    GlassActionButton(
                        title: running ? "暂停" : "继续",
                        icon: running ? "pause.fill" : "play.fill",
                        prominent: true,
                        fillWidth: true
                    ) {
                        running.toggle()
                    }
                    GlassActionButton(title: "重置", icon: "arrow.counterclockwise", tint: LBTheme.subInk) {
                        restart()
                    }
                }
            }
        }
        .glassCard(corner: 28)
    }

    private func runStat(title: String, value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(LBTheme.subInk)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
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

    private func infoChip(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(LBTheme.blue)
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(LBTheme.subInk)
                .lineLimit(1)
        }
    }

    // MARK: - 计算属性

    private var startCoordinate: CLLocationCoordinate2D {
        route.points.first?.coordinate ?? CLLocationCoordinate2D(latitude: 39.9087, longitude: 116.3975)
    }

    private var currentPosition: (coordinate: CLLocationCoordinate2D, bearing: Double) {
        geometry.position(at: traveled)
    }

    private var progress: Double {
        guard geometry.total > 0 else { return 0 }
        return min(max(traveled / geometry.total, 0), 1)
    }

    private var remaining: Double {
        max(0, geometry.total - traveled)
    }

    private var elapsed: Double {
        speed > 0 ? traveled / speed : 0
    }

    private var remainingTime: Double {
        speed > 0 ? remaining / speed : 0
    }

    private var totalTime: Double {
        speed > 0 ? geometry.total / speed : 0
    }

    private var cadence: Int {
        if speed >= 6 { return 0 }
        if speed >= 2.4 { return 176 }
        return 120
    }

    private var traveledCoordinates: [CLLocationCoordinate2D] {
        guard geometry.points.count >= 2 else { return [] }
        var coordinates: [CLLocationCoordinate2D] = [geometry.points[0].coordinate]
        for index in 1..<geometry.points.count {
            if geometry.cumulative[index] <= traveled {
                coordinates.append(geometry.points[index].coordinate)
            } else {
                break
            }
        }
        coordinates.append(currentPosition.coordinate)
        return coordinates
    }

    // MARK: - 逻辑

    private func advance() {
        guard running, !finished, geometry.points.count >= 2, geometry.total > 0 else { return }
        let step = speed * 0.25
        let next = traveled + step
        if next >= geometry.total {
            traveled = geometry.total
            running = false
            finished = true
            complete()
        } else {
            traveled = next
            if following {
                withAnimation(.linear(duration: 0.25)) {
                    camera = .region(
                        MKCoordinateRegion(
                            center: currentPosition.coordinate,
                            span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                        )
                    )
                }
            }
        }
    }

    private func complete() {
        UIApplication.shared.isIdleTimerDisabled = false
        let averageSpeed = max(speed, 0.1)
        let totalSteps = Int((geometry.total / averageSpeed) * Double(cadence) / 60.0)
        let distanceText = "\(LBFormat.distance(geometry.total))\(LBFormat.distanceUnit(geometry.total))"
        var detail = "\(route.name) · \(distanceText) · 用时 \(LBFormat.duration(totalTime))"
        if totalSteps > 0 {
            detail += " · 约 \(totalSteps) 步"
        }
        store.addHistory(kind: .route, title: "模拟路线完成", detail: detail)
        toast.show("模拟路线完成 · \(distanceText)")
    }

    private func restart() {
        traveled = 0
        finished = false
        running = true
        withAnimation(.easeInOut(duration: 0.4)) {
            camera = .region(Self.fitRegion(for: route.points))
        }
    }

    private func close() {
        running = false
        UIApplication.shared.isIdleTimerDisabled = false
        dismiss()
    }

    static func fitRegion(for points: [RoutePoint]) -> MKCoordinateRegion {
        let fallback = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 39.9087, longitude: 116.3975),
            span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
        )
        guard let first = points.first else { return fallback }
        let lats = points.map { $0.latitude }
        let lngs = points.map { $0.longitude }
        let minLat = lats.min() ?? first.latitude
        let maxLat = lats.max() ?? first.latitude
        let minLng = lngs.min() ?? first.longitude
        let maxLng = lngs.max() ?? first.longitude
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLng + maxLng) / 2),
            span: MKCoordinateSpan(
                latitudeDelta: max(0.006, (maxLat - minLat) * 1.8),
                longitudeDelta: max(0.006, (maxLng - minLng) * 1.8)
            )
        )
    }
}

private struct EndpointBadge: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background(Circle().fill(tint))
            .overlay(Circle().stroke(Color.white, lineWidth: 2))
            .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
    }
}

private struct SimMarker: View {
    let bearing: Double

    var body: some View {
        ZStack {
            Circle()
                .fill(LBTheme.blue.opacity(0.22))
                .frame(width: 48, height: 48)
            Circle()
                .fill(LBTheme.blue)
                .frame(width: 30, height: 30)
                .shadow(color: Color.black.opacity(0.18), radius: 5, y: 2)
            Image(systemName: "location.north.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .rotationEffect(.degrees(bearing))
        }
    }
}
