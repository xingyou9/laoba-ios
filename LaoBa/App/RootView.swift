import SwiftUI

enum AppTab: Int, CaseIterable, Identifiable {
    case map = 0
    case route
    case step
    case nfc
    case settings

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .map: return "地图"
        case .route: return "模拟路线"
        case .step: return "步频"
        case .nfc: return "NFC"
        case .settings: return "设置"
        }
    }

    var icon: String {
        switch self {
        case .map: return "map.fill"
        case .route: return "arrow.triangle.turn.up.right.diamond.fill"
        case .step: return "figure.run"
        case .nfc: return "dot.radiowaves.right"
        case .settings: return "gearshape.fill"
        }
    }
}

/// 悬浮液态玻璃标签栏（iOS 26 起原生材质，iOS 27 自动沿用）
struct GlassTabBar: View {
    @Binding var selection: AppTab
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(AppTab.allCases) { tab in
                Button {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) {
                        selection = tab
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 18, weight: .semibold))
                            .frame(height: 22)
                        Text(tab.title)
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(selection == tab ? LBTheme.blue : LBTheme.subInk)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if selection == tab {
                            Capsule()
                                .fill(LBTheme.blue.opacity(0.16))
                                .overlay(
                                    Capsule().strokeBorder(Color.white.opacity(0.55), lineWidth: 0.5)
                                )
                                .matchedGeometryEffect(id: "selectedTab", in: namespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .glassEffect(.regular, in: Capsule())
        .padding(.horizontal, 16)
    }
}

struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var accountStore = AccountStore()
    @StateObject private var noticeCenter = NoticeCenter.shared
    @State private var tab: AppTab = .map
    @State private var showWelcome = false

    var body: some View {
        ZStack {
            LiquidBackground()

            ZStack(alignment: .bottom) {
                Group {
                    switch tab {
                    case .map:
                        MapHomeView()
                    case .route:
                        RoutesView()
                    case .step:
                        StepSimView()
                    case .nfc:
                        NfcToolsView()
                    case .settings:
                        SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .environmentObject(accountStore)

                GlassTabBar(selection: $tab)
                    .padding(.bottom, 4)
            }

            if let notice = noticeCenter.pending {
                RemoteNoticeOverlay(notice: notice) {
                    noticeCenter.dismiss()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
                .zIndex(10)
            }
        }
        .onAppear {
            store.purgeExpiredHistory()
            if !store.hasAcceptedAgreement {
                showWelcome = true
            }
            Task { await noticeCenter.refresh() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await noticeCenter.refresh() }
            }
        }
        .fullScreenCover(isPresented: $showWelcome) {
            WelcomeView()
                .environmentObject(store)
        }
        .onReceive(NotificationCenter.default.publisher(for: .openWlocRoute)) { _ in
            withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) {
                tab = .route
            }
        }
    }
}

/// 作者通过 GitHub 下发的远程提示框（液态玻璃弹窗）
struct RemoteNoticeOverlay: View {
    let notice: RemoteNotice
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.18)
                .ignoresSafeArea()
                .onTapGesture { onClose() }

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(LBTheme.blue.opacity(0.14))
                            .frame(width: 40, height: 40)
                        Image(systemName: "bell.badge.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(LBTheme.blue)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("来自作者的提示")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(LBTheme.subInk)
                        Text(notice.title)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(LBTheme.ink)
                    }
                    Spacer(minLength: 0)
                }

                Text(notice.body)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(LBTheme.ink)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                GlassActionButton(title: "知道了", icon: "checkmark.circle.fill",
                                  tint: LBTheme.blue, prominent: true, fillWidth: true) {
                    onClose()
                }
            }
            .padding(20)
            .frame(maxWidth: 330)
            .glassEffect(.regular.tint(LBTheme.blue.opacity(0.08)), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.62), lineWidth: 0.6)
            )
            .shadow(color: Color.black.opacity(0.10), radius: 24, y: 10)
            .padding(.horizontal, 24)
        }
    }
}
