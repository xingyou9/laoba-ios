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
    @State private var tab: AppTab = .map
    @State private var showWelcome = false

    var body: some View {
        ZStack(alignment: .bottom) {
            LiquidBackground()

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

            GlassTabBar(selection: $tab)
                .padding(.bottom, 4)
        }
        .onAppear {
            store.purgeExpiredHistory()
            if !store.hasAcceptedAgreement {
                showWelcome = true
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
