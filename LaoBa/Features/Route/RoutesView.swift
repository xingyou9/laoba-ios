import SwiftUI
import UIKit

struct RoutesView: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var toast = ToastCenter()

    @State private var editingRoute: SavedRoute?
    @State private var runningRoute: SavedRoute?
    @State private var showNewEditor = false
    @AppStorage("routeModeVpn") private var vpnMode = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                header

                Picker("模式", selection: $vpnMode) {
                    Text("本机回放").tag(false)
                    Text("VPN 定位").tag(true)
                }
                .pickerStyle(.segmented)
                .glassSegmentedFrame()

                if vpnMode {
                    WlocModeView(toast: toast)
                } else {
                    overview

                    if store.routes.isEmpty {
                        EmptyHint(
                            icon: "arrow.triangle.turn.up.right.diamond",
                            title: "还没有路线",
                            message: "点击「新建」在地图上逐点绘制路线，或从剪贴板导入 JSON / 坐标文本。"
                        )
                    } else {
                        ForEach(store.routes) { route in
                            routeCard(route)
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .tabBarInset()
        }
        .toastOverlay(toast)
        .fullScreenCover(isPresented: $showNewEditor) {
            RouteEditorView(route: nil)
                .environmentObject(store)
        }
        .fullScreenCover(item: $editingRoute) { route in
            RouteEditorView(route: route)
                .environmentObject(store)
        }
        .fullScreenCover(item: $runningRoute) { route in
            RouteRunView(route: route)
                .environmentObject(store)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            LBScreenTitle(title: "模拟路线", subtitle: "本机回放 · VPN 定位 · 路线管理")
            Spacer()
            if !vpnMode {
            Menu {
                Button {
                    showNewEditor = true
                } label: {
                    Label("新建路线", systemImage: "plus")
                }
                Button {
                    importFromClipboard()
                } label: {
                    Label("导入路线（剪贴板）", systemImage: "doc.on.clipboard")
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(LBTheme.blue)
                    .frame(width: 46, height: 46)
                    .glassEffect(.regular.tint(LBTheme.blue.opacity(0.16)).interactive(), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.62), lineWidth: 0.5))
            }
            }
        }
    }

    private var overview: some View {
        HStack(spacing: 10) {
            StatTile(
                title: "路线数量",
                value: "\(store.routes.count)",
                unit: "条",
                tint: LBTheme.blue
            )
            StatTile(
                title: "总里程",
                value: LBFormat.distance(totalDistance),
                unit: LBFormat.distanceUnit(totalDistance),
                tint: LBTheme.indigo
            )
        }
    }

    private var totalDistance: Double {
        store.routes.reduce(0) { $0 + $1.distanceMeters }
    }

    private func routeCard(_ route: SavedRoute) -> some View {
        let distance = route.distanceMeters
        let speed = route.preferredSpeed > 0 ? route.preferredSpeed : store.settings.runSpeed
        let duration = speed > 0 ? distance / speed : 0

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(route.name)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(LBTheme.ink)
                        .lineLimit(1)
                    Text("\(route.points.count) 个点 · 保存于 \(LBFormat.time(route.createdAt))")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(LBTheme.subInk)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Button {
                    store.deleteRoute(route)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.red.opacity(0.8))
                        .frame(width: 32, height: 32)
                        .glassEffect(.regular.interactive(), in: Circle())
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                GlassTag(
                    text: "\(LBFormat.distance(distance)) \(LBFormat.distanceUnit(distance))",
                    icon: "ruler",
                    tint: LBTheme.blue
                )
                GlassTag(
                    text: LBFormat.duration(duration),
                    icon: "clock",
                    tint: LBTheme.indigo
                )
                GlassTag(
                    text: String(format: "%.1f m/s", speed),
                    icon: "speedometer",
                    tint: LBTheme.mint
                )
            }

            HStack(spacing: 8) {
                GlassActionButton(title: "编辑", icon: "pencil", tint: LBTheme.subInk) {
                    editingRoute = route
                }
                GlassActionButton(title: "开始模拟", icon: "play.fill", prominent: true, fillWidth: true) {
                    runningRoute = route
                }
            }
        }
        .glassCard(corner: 28)
    }

    private func importFromClipboard() {
        guard let text = UIPasteboard.general.string else {
            toast.show("剪贴板为空")
            return
        }
        guard let parsed = RouteImport.parse(text) else {
            toast.show("剪贴板内容无法识别为路线")
            return
        }
        let route = SavedRoute(name: parsed.name, points: parsed.points)
        store.saveRoute(route)
        toast.show("已导入路线：\(route.name)")
    }
}
