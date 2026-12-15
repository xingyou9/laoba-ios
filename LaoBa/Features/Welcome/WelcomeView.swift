import SwiftUI

struct WelcomeView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var showRefuseHint = false

    var body: some View {
        ZStack {
            LiquidBackground()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    emblem
                        .padding(.top, 46)

                    VStack(spacing: 6) {
                        Text("術")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(LBTheme.ink)
                        Text("模拟路线 · 地图 · 步频 · NFC 工具")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(LBTheme.subInk)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: "doc.text.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(LBTheme.blue)
                            Text("使用协议与隐私说明")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(LBTheme.ink)
                        }

                        Text("""
                        1. 请勿将本应用用于违反法律法规或平台规则的用途。
                        2. 地图底图与天气数据来自公开服务，路线与坐标仅用于规划与演示。
                        3. NFC 标签读取需要支持 NFC 的 iPhone，并在签名时配置 NFC 权限。
                        4. 位置、路线、历史与设置数据保存在本机。
                        5. 点击「同意并继续」即表示您已阅读并接受以上条款。
                        """)
                        .font(.system(size: 13))
                        .foregroundStyle(LBTheme.ink.opacity(0.82))
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .glassCard(corner: 28)

                    if showRefuseHint {
                        Text("需同意协议后才能继续使用")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.red.opacity(0.85))
                    }

                    VStack(spacing: 10) {
                        GlassActionButton(
                            title: "同意并继续",
                            icon: "checkmark.shield.fill",
                            prominent: true,
                            fillWidth: true
                        ) {
                            store.acceptAgreement()
                            dismiss()
                        }

                        Button {
                            showRefuseHint = true
                        } label: {
                            Text("不同意")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(LBTheme.subInk)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 30)
                }
                .padding(.horizontal, 22)
            }
        }
        .interactiveDismissDisabled(true)
    }

    private var emblem: some View {
        Image("AppIconArt")
            .resizable()
            .interpolation(.high)
            .scaledToFill()
            .frame(width: 104, height: 104)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5)
            )
            .shadow(color: Color.black.opacity(0.18), radius: 14, y: 8)
    }
}
