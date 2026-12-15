import SwiftUI
import UIKit
import CoreLocation

/// 「模拟路线」内的 wloc / LocalDevVPN 定位模式
struct WlocModeView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var wloc = WlocController.shared
    @StateObject private var toast = ToastCenter()

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private var route: SavedRoute? {
        if let id = wloc.selectedRouteID, let hit = store.routes.first(where: { $0.id == id }) {
            return hit
        }
        return store.routes.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            hero
            steps

            if !wloc.isConnected && wloc.opened {
                codeCard
            }

            if !wloc.isConnected {
                actions
            }

            if wloc.isConnected {
                liveCard
                routePanel
                logConsole
                GlassActionButton(title: "断开隧道", icon: "xmark.circle", tint: LBTheme.red, fillWidth: true) {
                    wloc.disconnect()
                    toast.show("隧道已断开")
                }
            }
        }
        .toastOverlay(toast)
        .onAppear {
            wloc.refreshTunnel()
        }
    }

    // MARK: - 隧道状态

    private var hero: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(LBTheme.blue)
                    .frame(width: 54, height: 54)
                    .shadow(color: LBTheme.blue.opacity(0.32), radius: 12, y: 6)
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("LocalDevVPN 隧道")
                        .font(.system(size: 18, weight: .bold))
                        .tracking(-0.4)
                        .foregroundStyle(LBTheme.ink)
                    GlassTag(
                        text: wloc.isConnected ? "已连接" : "未连接",
                        tint: wloc.isConnected ? LBTheme.mint : LBTheme.blue
                    )
                }
                Text(wloc.isConnected ? "本机隧道已就绪 · WGS-84 → GCJ-02 实时换算" : "通过本机 VPN 隧道接管定位，按路线持续回放")
                    .font(.system(size: 12))
                    .foregroundStyle(LBTheme.subInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .glassCard(corner: 26)
    }

    private var steps: some View {
        let step1 = wloc.opened || wloc.isConnected
        let step2 = wloc.isConnected
        let step3 = wloc.isRunning || wloc.progress > 0
        return VStack(spacing: 0) {
            stepRow(
                1,
                title: "启动 LocalDevVPN 隧道",
                detail: step1 ? "已在 LocalDevVPN 中开启本地 VPN" : "在 LocalDevVPN 内开启隧道开关",
                done: step1,
                buttonTitle: step1 ? nil : "打开",
                action: { wloc.openLocalDevVPN() }
            )
            Divider().opacity(0.35)
            stepRow(
                2,
                title: "配对本地隧道",
                detail: step2 ? "\(wloc.tunnelInterface ?? "utun") · 127.0.0.1:51820" : "输入下方 6 位配对码完成配对",
                done: step2,
                buttonTitle: (!step2 && step1) ? "连接" : nil,
                action: { connectTunnel() }
            )
            Divider().opacity(0.35)
            stepRow(
                3,
                title: "下发路线坐标",
                detail: step3 ? "按所选路线与速度持续推送 WGS-84 坐标" : "连接后选择路线并开始下发",
                done: step3
            )
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .glassCard(corner: 26)
    }

    private func stepRow(
        _ index: Int,
        title: String,
        detail: String,
        done: Bool,
        buttonTitle: String? = nil,
        action: @escaping () -> Void = {}
    ) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(done ? LBTheme.mint : Color(red: 0.47, green: 0.47, blue: 0.50).opacity(0.14))
                    .frame(width: 30, height: 30)
                if done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                } else {
                    Text("\(index)")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(LBTheme.subInk)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(LBTheme.subInk)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if let buttonTitle {
                Button(action: action) {
                    Text(buttonTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LBTheme.blue)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .glassEffect(.regular.interactive(), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 12)
    }

    private var codeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("在 LocalDevVPN 中输入以下配对码完成本机隧道配对")
                .font(.system(size: 11.5))
                .foregroundStyle(LBTheme.subInk)
            HStack(alignment: .center, spacing: 10) {
                Text(wloc.pairCode)
                    .font(.system(size: 30, weight: .bold, design: .monospaced))
                    .tracking(4)
                    .foregroundStyle(LBTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Button {
                    UIPasteboard.general.string = wloc.pairCode
                    toast.show("配对码已复制")
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 12, weight: .semibold))
                        Text("复制")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(LBTheme.blue)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .glassEffect(.regular.interactive(), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .glassCard(corner: 22, tint: LBTheme.blue.opacity(0.10))
    }

    @ViewBuilder
    private var actions: some View {
        if !wloc.opened {
            GlassActionButton(
                title: "打开 LocalDevVPN",
                icon: "shield.lefthalf.filled",
                prominent: true,
                fillWidth: true
            ) {
                wloc.openLocalDevVPN()
                toast.show("已请求打开 LocalDevVPN")
            }
        } else {
            HStack(spacing: 8) {
                GlassActionButton(
                    title: wloc.isPairing ? "连接中…" : "连接隧道",
                    icon: "link",
                    prominent: true,
                    fillWidth: true
                ) {
                    connectTunnel()
                }
                GlassActionButton(title: "重新生成", tint: LBTheme.subInk) {
                    wloc.regenerateCode()
                    toast.show("已生成新的配对码")
                }
            }
        }
    }

    private func connectTunnel() {
        if wloc.connect() {
            toast.show("LocalDevVPN 隧道已连接")
        } else {
            toast.show("未检测到隧道，请先开启 LocalDevVPN 本地 VPN")
        }
    }

    // MARK: - 实时下发

    private var liveCard: some View {
        let coord = wloc.current ?? route?.coordinates.first ?? CLLocationCoordinate2D(latitude: 39.9087, longitude: 116.3975)
        let gcj = CoordTransform.wgs84ToGcj02(coord)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("隧道下发")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
                Spacer()
                Text(liveStateText)
                    .font(.system(size: 12))
                    .foregroundStyle(LBTheme.subInk)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                coordCell("WGS-84 纬度", String(format: "%.6f", coord.latitude))
                coordCell("WGS-84 经度", String(format: "%.6f", coord.longitude))
                coordCell("GCJ-02 纬度", String(format: "%.6f", gcj.latitude))
                coordCell("GCJ-02 经度", String(format: "%.6f", gcj.longitude))
            }

            ProgressView(value: wloc.progress)
                .progressViewStyle(.linear)
                .tint(LBTheme.blue)

            HStack(alignment: .top, spacing: 8) {
                statColumn("进度", "\(Int((wloc.progress * 100).rounded()))%")
                statColumn("已走", "\(LBFormat.distance(wloc.traveled)) \(LBFormat.distanceUnit(wloc.traveled))")
                statColumn("用时", LBFormat.duration(wloc.elapsed))
                statColumn("海拔", "\(Int(wloc.altitude.rounded())) m")
            }
        }
        .glassCard(corner: 26)
    }

    private var liveStateText: String {
        if wloc.isRunning { return "推送中 · 10 Hz" }
        if wloc.progress >= 1 { return "已完成" }
        return "待命"
    }

    private func coordCell(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(LBTheme.subInk)
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(LBTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            Color(red: 0.47, green: 0.47, blue: 0.50).opacity(0.10),
            in: RoundedRectangle(cornerRadius: 15, style: .continuous)
        )
    }

    private func statColumn(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(LBTheme.subInk)
            Text(value)
                .font(.system(size: 15, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(LBTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 路线与速度

    private var routePanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("回放路线")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
                Spacer()
                if let route {
                    Text("\(LBFormat.distance(route.distanceMeters)) \(LBFormat.distanceUnit(route.distanceMeters)) · \(LBFormat.duration(route.distanceMeters / max(wloc.speed, 0.1)))")
                        .font(.system(size: 12))
                        .foregroundStyle(LBTheme.subInk)
                }
            }

            if store.routes.isEmpty {
                Text("暂无路线，请先在「本机回放」中点击 + 绘制路线。")
                    .font(.system(size: 13))
                    .foregroundStyle(LBTheme.subInk)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.routes) { item in
                            routeChip(item)
                        }
                    }
                    .padding(.vertical, 2)
                }

                Picker("回放速度", selection: speedBinding) {
                    Text("步行 1.2").tag(1.2)
                    Text("跑步 3.6").tag(3.6)
                    Text("骑行 10").tag(10.0)
                }
                .pickerStyle(.segmented)

                HStack(spacing: 8) {
                    GlassActionButton(
                        title: toggleTitle,
                        icon: wloc.isRunning ? "pause.fill" : "play.fill",
                        prominent: true,
                        fillWidth: true
                    ) {
                        toggle()
                    }
                    GlassActionButton(title: "重置", tint: LBTheme.subInk) {
                        wloc.reset()
                        toast.show("已重置回放进度")
                    }
                }
            }
        }
        .glassCard(corner: 26)
    }

    private var toggleTitle: String {
        if wloc.isRunning { return "暂停下发" }
        if wloc.progress >= 1 { return "重新开始" }
        return "开始下发坐标"
    }

    private func routeChip(_ item: SavedRoute) -> some View {
        let selected = route?.id == item.id
        let distance = item.distanceMeters
        return Button {
            guard !wloc.isRunning else {
                toast.show("回放中，先暂停再切换路线")
                return
            }
            wloc.selectRoute(item.id)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                Text("\(LBFormat.distance(distance)) \(LBFormat.distanceUnit(distance)) · \(item.points.count) 个点")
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

    private var speedBinding: Binding<Double> {
        Binding(
            get: { wloc.speed },
            set: { value in
                if !wloc.setSpeed(value) {
                    toast.show("回放中，先暂停再调整速度")
                }
            }
        )
    }

    private func toggle() {
        if wloc.isRunning {
            wloc.pause()
            return
        }
        guard wloc.isConnected else {
            toast.show("请先连接 LocalDevVPN 隧道")
            return
        }
        guard let route, route.points.count >= 2 else {
            toast.show("请先创建至少 2 个点的路线")
            return
        }
        _ = wloc.toggle(route: route, store: store)
    }

    // MARK: - 日志

    private var logConsole: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("隧道日志")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text("\(wloc.logs.count) 条")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.5))
            }

            if wloc.logs.isEmpty {
                Text("等待启动 LocalDevVPN 隧道…")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.42))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(wloc.logs) { line in
                                HStack(alignment: .top, spacing: 8) {
                                    Text(Self.timeFormatter.string(from: line.time))
                                        .foregroundStyle(.white.opacity(0.42))
                                    Text(line.text)
                                        .foregroundStyle(line.ok ? Color(red: 0.49, green: 0.91, blue: 0.63) : Color.white.opacity(0.88))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .font(.system(size: 11, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(line.id)
                            }
                        }
                    }
                    .frame(maxHeight: 136)
                    .onChange(of: wloc.logs.count) { _, _ in
                        if let last = wloc.logs.last {
                            withAnimation(.easeOut(duration: 0.15)) {
                                proxy.scrollTo(last.id, anchor: .bottom)
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(
            Color(red: 0.118, green: 0.118, blue: 0.137).opacity(0.90),
            in: RoundedRectangle(cornerRadius: 26, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
        )
    }
}
