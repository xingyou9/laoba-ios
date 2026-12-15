import SwiftUI
import MapKit
import CoreLocation

struct RouteEditorView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var toast = ToastCenter()

    private let existingRoute: SavedRoute?

    @State private var name: String
    @State private var points: [RoutePoint]
    @State private var speed: Double
    @State private var camera: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 39.9087, longitude: 116.3975),
            span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
        )
    )

    init(route: SavedRoute?) {
        existingRoute = route
        _name = State(initialValue: route?.name ?? "")
        _points = State(initialValue: route?.points ?? [])
        _speed = State(initialValue: route?.preferredSpeed ?? 3.6)
    }

    var body: some View {
        ZStack {
            MapReader { proxy in
                Map(position: $camera) {
                    if points.count > 1 {
                        MapPolyline(coordinates: points.map { $0.coordinate })
                            .stroke(
                                LBTheme.blue.opacity(0.88),
                                style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)
                            )
                    }
                    ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                        Annotation("\(index + 1)", coordinate: point.coordinate) {
                            Text("\(index + 1)")
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(index == 0 ? LBTheme.mint : LBTheme.blue))
                                .overlay(Circle().stroke(Color.white, lineWidth: 2))
                                .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
                        }
                    }
                }
                .mapStyle(.standard)
                .onTapGesture { screenPoint in
                    if let coordinate = proxy.convert(screenPoint, from: .local) {
                        points.append(RoutePoint(coordinate))
                    }
                }
            }
            .ignoresSafeArea()

            VStack(spacing: 12) {
                topBar
                Spacer(minLength: 0)
                bottomPanel
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 12)
        }
        .toastOverlay(toast)
        .onAppear {
            fitCameraToPoints()
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            GlassIconButton(icon: "xmark", tint: LBTheme.subInk) {
                dismiss()
            }
            Spacer()
            Text(existingRoute == nil ? "绘制路线" : "编辑路线")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(LBTheme.ink)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassEffect(.regular, in: Capsule())
            Spacer()
            GlassTag(text: "点按地图打点", icon: "hand.tap.fill")
        }
    }

    private var bottomPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                TextField("路线名称", text: $name)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(LBTheme.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                GlassTag(text: "\(points.count) 个点", icon: "mappin", tint: LBTheme.indigo)
            }

            HStack(spacing: 14) {
                HStack(spacing: 5) {
                    Image(systemName: "ruler")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(LBTheme.blue)
                    Text("总距离 \(LBFormat.distance(distance)) \(LBFormat.distanceUnit(distance))")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LBTheme.ink)
                }
                HStack(spacing: 5) {
                    Image(systemName: "clock")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(LBTheme.indigo)
                    Text("预计 \(LBFormat.duration(speed > 0 ? distance / speed : 0))")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LBTheme.ink)
                }
                Spacer(minLength: 0)
            }

            Picker("速度模式", selection: $speed) {
                Text("步行 1.2").tag(1.2)
                Text("跑步 3.6").tag(3.6)
                Text("骑行 10").tag(10.0)
            }
            .pickerStyle(.segmented)
            .glassSegmentedFrame()

            HStack(spacing: 8) {
                GlassActionButton(title: "撤销", icon: "arrow.uturn.backward", tint: LBTheme.subInk) {
                    if !points.isEmpty { points.removeLast() }
                }
                GlassActionButton(title: "清空", icon: "trash", tint: LBTheme.subInk) {
                    points.removeAll()
                }
                GlassActionButton(title: "保存", icon: "checkmark", prominent: true, fillWidth: true) {
                    save()
                }
            }
        }
        .glassCard(corner: 28)
    }

    private var distance: Double {
        SavedRoute(name: name, points: points).distanceMeters
    }

    private func fitCameraToPoints() {
        guard let first = points.first else { return }
        let lats = points.map { $0.latitude }
        let lngs = points.map { $0.longitude }
        let minLat = lats.min() ?? first.latitude
        let maxLat = lats.max() ?? first.latitude
        let minLng = lngs.min() ?? first.longitude
        let maxLng = lngs.max() ?? first.longitude
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLng + maxLng) / 2)
        let span = MKCoordinateSpan(
            latitudeDelta: max(0.006, (maxLat - minLat) * 1.8),
            longitudeDelta: max(0.006, (maxLng - minLng) * 1.8)
        )
        camera = .region(MKCoordinateRegion(center: center, span: span))
    }

    private func save() {
        guard points.count >= 2 else {
            toast.show("至少需要 2 个点才能保存路线")
            return
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "路线 \(store.routes.count + 1)" : trimmed
        let saved = SavedRoute(
            id: existingRoute?.id ?? UUID(),
            name: finalName,
            points: points,
            createdAt: existingRoute?.createdAt ?? Date(),
            preferredSpeed: speed
        )
        store.saveRoute(saved)
        dismiss()
    }
}
