import SwiftUI
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var account: AccountStore
    @StateObject private var toast = ToastCenter()
    @State private var showHistory = false
    @State private var showAgreement = false
    @State private var showAccount = false
    @State private var accountMode: AccountSheet.Mode = .login
    @State private var showChangePassword = false
    @State private var showAdmin = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                LBScreenTitle(title: "设置", subtitle: "账号 · 应用定向 · 地图 · 移动速度 · 关于")
                accountCard
                directedCard
                speedCard
                recordCard
                aboutCard
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .tabBarInset()
        }
        .toastOverlay(toast)
        .onChange(of: store.settings) { _, _ in
            store.save()
        }
        .sheet(isPresented: $showHistory) {
            HistorySheet()
                .environmentObject(store)
        }
        .sheet(isPresented: $showAgreement) {
            WelcomeView()
                .environmentObject(store)
        }
        .sheet(isPresented: $showAccount) {
            AccountSheet(initialMode: accountMode)
                .environmentObject(account)
        }
        .sheet(isPresented: $showChangePassword) {
            ChangePasswordSheet()
                .environmentObject(account)
        }
        .fullScreenCover(isPresented: $showAdmin) {
            AdminView()
                .environmentObject(account)
        }
    }

    // MARK: - 账号与云端

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(LBTheme.blue)
                Text("账号")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
                Spacer()
                GlassTag(text: CloudController.shared.canPublish ? "云端已连接" : "仅本机",
                         icon: CloudController.shared.canPublish ? "cloud.fill.badge.checkmark" : "iphone",
                         tint: CloudController.shared.canPublish ? LBTheme.mint : LBTheme.subInk)
            }

            if let user = account.currentAccount {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(LBTheme.blue.opacity(0.14))
                            .frame(width: 46, height: 46)
                        Image(systemName: user.channel.icon)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(LBTheme.blue)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(user.displayName)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(LBTheme.ink)
                        Text(user.maskedIdentifier)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(LBTheme.subInk)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                if !account.syncMessage.isEmpty {
                    Text(account.syncMessage)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(LBTheme.subInk)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        GlassActionButton(title: "修改密码", icon: "key.fill", tint: LBTheme.indigo, fillWidth: true) {
                            showChangePassword = true
                        }
                        GlassActionButton(title: "退出登录", icon: "rectangle.portrait.and.arrow.right",
                                          tint: LBTheme.red, fillWidth: true) {
                            account.logout()
                            toast.show("已退出登录")
                        }
                    }
                }
            } else {
                Text("登录后可同步账号到 GitHub 云端，支持邮箱 / 手机号注册、找回密码与修改密码。")
                    .font(.system(size: 12))
                    .foregroundStyle(LBTheme.subInk)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)

                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        GlassActionButton(title: "登录", icon: "person.fill.checkmark",
                                          tint: LBTheme.blue, prominent: true, fillWidth: true) {
                            accountMode = .login
                            showAccount = true
                        }
                        GlassActionButton(title: "注册账号", icon: "person.badge.plus",
                                          tint: LBTheme.indigo, fillWidth: true) {
                            accountMode = .register
                            showAccount = true
                        }
                    }
                }
            }

            Divider().opacity(0.35)

            Button {
                showAdmin = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "server.rack")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(LBTheme.blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("云端与后台")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(LBTheme.ink)
                        Text("GitHub 仓库配置 · 发布远程提示框 · 查看账号后台")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(LBTheme.subInk)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(LBTheme.subInk.opacity(0.6))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .glassCard(corner: 28)
    }

    // MARK: - 单应用定向

    private static let targetApps = ["微信", "钉钉", "支付宝", "高德地图", "运动健康", "全部应用"]

    private var directedCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(icon: "app.badge", title: "单应用定向")

            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("目标应用")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(LBTheme.ink)
                    Text("为所选应用单独保存路线、速度与步频配置")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(LBTheme.subInk)
                }
                Spacer(minLength: 8)
                Menu {
                    ForEach(Self.targetApps, id: \.self) { app in
                        Button(app) {
                            store.settings.targetApp = app
                            toast.show("已定向到：\(app)")
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(store.settings.targetApp)
                            .font(.system(size: 15, weight: .semibold))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(LBTheme.blue)
                }
            }

            Divider().opacity(0.35)

            Toggle(isOn: $store.settings.naturalCadence) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("自然步频波动")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(LBTheme.ink)
                    Text("步频随机快慢变化、偶有停顿，更接近真人走路")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(LBTheme.subInk)
                }
            }
            .tint(LBTheme.mint)
            .glassControl()

            Text("切换目标应用即切换对应配置档案，历史记录的步频统计会标注所属应用。")
                .font(.system(size: 12))
                .foregroundStyle(LBTheme.subInk)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .glassCard(corner: 16)
    }

    // MARK: - 速度设置

    private var speedCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(icon: "speedometer", title: "移动与偏移")

            numberRow(title: "步行速度", unit: "米/秒", value: $store.settings.walkSpeed, range: 0.3...3.0)
            Divider().opacity(0.35)
            numberRow(title: "跑步速度", unit: "米/秒", value: $store.settings.runSpeed, range: 1.0...8.0)
            Divider().opacity(0.35)
            numberRow(title: "驾驶速度", unit: "米/秒", value: $store.settings.bikeSpeed, range: 3.0...40.0)
            Divider().opacity(0.35)
            numberRow(title: "海拔高度", unit: "米", value: $store.settings.altitude, range: -500...9000)
            Divider().opacity(0.35)
            numberRow(title: "随机偏移", unit: "米（仅使用历史位置时生效）", value: $store.settings.randomOffset, range: 0...500)
        }
        .glassCard(corner: 28)
    }

    private func sectionHeader(icon: String, title: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(LBTheme.subInk)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LBTheme.ink)
        }
    }

    private func numberRow(title: String, unit: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
                Text(unit)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(LBTheme.subInk)
            }
            Spacer(minLength: 8)
            TextField("0", value: value, format: .number.precision(.fractionLength(0...1)))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(LBTheme.blue)
                .frame(width: 88)
                .padding(.vertical, 7)
                .padding(.horizontal, 10)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onChange(of: value.wrappedValue) { _, newValue in
                    let clamped = min(max(newValue, range.lowerBound), range.upperBound)
                    if clamped != newValue {
                        value.wrappedValue = clamped
                    }
                }
        }
    }

    // MARK: - 记录设置

    private var recordCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(icon: "clock.arrow.circlepath", title: "记录与显示")

            Button {
                showHistory = true
            } label: {
                HStack {
                    Text("历史记录")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(LBTheme.ink)
                    Spacer()
                    GlassTag(text: "\(store.history.count) 条", icon: "list.bullet", tint: LBTheme.indigo)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(LBTheme.subInk.opacity(0.6))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider().opacity(0.35)

            Stepper(value: $store.settings.historyDays, in: 1...30) {
                HStack {
                    Text("历史记录有效期")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(LBTheme.ink)
                    Spacer()
                    Text("\(store.settings.historyDays) 天")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(LBTheme.blue)
                }
            }
            .glassControl()

            Divider().opacity(0.35)

            Toggle(isOn: $store.settings.keepScreenAwake) {
                Text("保持屏幕常亮")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
            }
            .tint(LBTheme.blue)
            .glassControl()

            Toggle(isOn: $store.settings.tickSound) {
                Text("步频提示音")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
            }
            .tint(LBTheme.blue)
            .glassControl()

            Divider().opacity(0.35)

            VStack(alignment: .leading, spacing: 8) {
                Text("默认坐标系")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
                Picker("默认坐标系", selection: $store.settings.coordinateSystem) {
                    Text("WGS-84").tag("GPS")
                    Text("GCJ-02").tag("GCJ02")
                    Text("BD-09").tag("BD09")
                }
                .pickerStyle(.segmented)
                .glassSegmentedFrame()
            }
        }
        .glassCard(corner: 28)
    }

    // MARK: - 关于

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(icon: "info.circle", title: "关于")

            HStack {
                Text("版本号")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
                Spacer()
                Text(appVersion)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(LBTheme.subInk)
            }

            Text("術 · 账号同步、路线规划、步频节拍、NFC 工具与 VPN 隧道定位。")
                .font(.system(size: 12))
                .foregroundStyle(LBTheme.subInk)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    GlassActionButton(title: "查看使用协议", icon: "doc.text", tint: LBTheme.indigo) {
                        showAgreement = true
                    }
                    GlassActionButton(title: "恢复默认", icon: "arrow.counterclockwise", tint: LBTheme.subInk) {
                        store.resetSettings()
                        toast.show("已恢复默认设置")
                    }
                }
            }
        }
        .glassCard(corner: 28)
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

// MARK: - 历史记录

struct HistorySheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var toast = ToastCenter()

    var body: some View {
        ZStack {
            LiquidBackground()

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Text("历史记录")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(LBTheme.ink)
                    Spacer()
                    if !store.history.isEmpty {
                        Button {
                            store.clearHistory()
                            toast.show("已清空历史记录")
                        } label: {
                            Text("清空")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Color.red.opacity(0.85))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .glassEffect(.regular.interactive(), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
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

                if store.history.isEmpty {
                    EmptyHint(
                        icon: "clock.arrow.circlepath",
                        title: "暂无历史记录",
                        message: "保存位置、完成模拟路线、读取 NFC 标签或步频模拟后，会在这里留下记录。"
                    )
                    Spacer(minLength: 0)
                } else {
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 10) {
                            ForEach(store.history) { item in
                                historyRow(item)
                            }
                        }
                        .padding(.bottom, 20)
                    }
                }
            }
            .padding(22)
        }
        .toastOverlay(toast)
        .presentationDetents([.large])
        .presentationBackground(.clear)
        .presentationDragIndicator(.visible)
    }

    private func historyRow(_ item: HistoryItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(tint(for: item.kind).opacity(0.16))
                    .frame(width: 38, height: 38)
                Image(systemName: item.kind.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint(for: item.kind))
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
                Text(item.detail)
                    .font(.system(size: 12))
                    .foregroundStyle(LBTheme.subInk)
                    .lineLimit(2)
                Text("\(item.kind.label) · \(LBFormat.time(item.createdAt))")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(LBTheme.subInk.opacity(0.8))
            }

            Spacer(minLength: 0)

            Button {
                store.deleteHistory(item)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.red.opacity(0.8))
                    .frame(width: 32, height: 32)
                    .glassEffect(.regular.interactive(), in: Circle())
            }
            .buttonStyle(.plain)
        }
        .glassCard(corner: 22)
    }

    private func tint(for kind: HistoryKind) -> Color {
        switch kind {
        case .place: return LBTheme.blue
        case .route: return LBTheme.indigo
        case .nfc: return LBTheme.mint
        case .step: return LBTheme.amber
        }
    }
}
