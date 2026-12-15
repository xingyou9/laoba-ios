import SwiftUI

/// 全局配色：Apple 系统色板（浅色）+ iOS 27 液态玻璃
enum LBTheme {
    static let blue = Color(red: 0.000, green: 0.478, blue: 1.000)   // systemBlue #007AFF
    static let indigo = Color(red: 0.345, green: 0.337, blue: 0.839) // systemIndigo #5856D6
    static let cyan = Color(red: 0.196, green: 0.678, blue: 0.902)   // systemCyan #32ADE6
    static let ink = Color(red: 0.110, green: 0.110, blue: 0.118)    // label #1C1C1E
    static let subInk = Color(red: 0.420, green: 0.420, blue: 0.447) // secondaryLabel #6E6E73
    static let mint = Color(red: 0.204, green: 0.780, blue: 0.349)   // systemGreen #34C759
    static let amber = Color(red: 1.000, green: 0.584, blue: 0.000)  // systemOrange #FF9500
    static let red = Color(red: 1.000, green: 0.231, blue: 0.188)    // systemRed #FF3B30
    static let background = Color(red: 0.957, green: 0.961, blue: 0.973)
    static let card = Color.white.opacity(0.72)
    static let fill = Color(red: 0.471, green: 0.471, blue: 0.502).opacity(0.12) // tertiarySystemFill
    static let separator = Color(red: 0.235, green: 0.235, blue: 0.263).opacity(0.12)
}

/// 纸面雾蓝背景：以低饱和冷白纸面为底，仅左上留一层极淡水彩雾蓝，
/// 呼应应用图标的浅蓝水彩质感，同时让玻璃卡片保持干净的层次。
struct LiquidBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: Color(red: 0.969, green: 0.973, blue: 0.984), location: 0.00), // #F7F8FB
                    .init(color: Color(red: 0.953, green: 0.957, blue: 0.973), location: 0.58), // #F3F4F8
                    .init(color: Color(red: 0.933, green: 0.937, blue: 0.957), location: 1.00)  // #EEEFF4
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            GeometryReader { proxy in
                let w = proxy.size.width
                let h = proxy.size.height
                RadialGradient(
                    colors: [
                        Color(red: 0.910, green: 0.929, blue: 0.973).opacity(0.90), // #E8EDF8
                        Color(red: 0.910, green: 0.929, blue: 0.973).opacity(0.35),
                        Color(red: 0.910, green: 0.929, blue: 0.973).opacity(0.0)
                    ],
                    center: UnitPoint(x: 0.18, y: -0.04),
                    startRadius: 0,
                    endRadius: max(w, h) * 0.78
                )
                .frame(width: w, height: h)
            }
        }
        .ignoresSafeArea()
    }
}

/// 卡片容器：iOS 27 Liquid Glass 材质（圆角 24 连续曲率）
struct GlassCardModifier: ViewModifier {
    var corner: CGFloat = 24
    var tint: Color? = nil
    var interactive: Bool = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        glassSurface(content.padding(16), shape: shape)
            .contentShape(shape)
    }

    @ViewBuilder
    private func glassSurface<V: View, S: Shape>(_ content: V, shape: S) -> some View {
        if let tint {
            if interactive {
                content.glassEffect(.regular.tint(tint).interactive(), in: shape)
            } else {
                content.glassEffect(.regular.tint(tint), in: shape)
            }
        } else if interactive {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content.glassEffect(.regular, in: shape)
        }
    }
}

/// 轻量输入框 / 控件玻璃容器：把原生 TextField、Toggle、Stepper、Slider 等统一接入 Liquid Glass
struct GlassFieldModifier: ViewModifier {
    var corner: CGFloat = 14

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

struct GlassControlModifier: ViewModifier {
    var corner: CGFloat = 14

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

/// 分段选择器：外层套液态玻璃胶囊容器
struct GlassSegmented<SelectionValue: Hashable, Content: View>: View {
    let title: String
    @Binding var selection: SelectionValue
    @ViewBuilder var content: () -> Content

    var body: some View {
        Picker(title, selection: $selection, content: content)
            .pickerStyle(.segmented)
            .padding(4)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

extension View {
    /// 输入框玻璃底（自带内边距）
    func glassField(corner: CGFloat = 14) -> some View {
        modifier(GlassFieldModifier(corner: corner))
    }

    /// Toggle / Stepper / Slider 等控件的玻璃包裹（自带内边距）
    func glassControl(corner: CGFloat = 14) -> some View {
        modifier(GlassControlModifier(corner: corner))
    }

    /// 分段选择器的玻璃外框（无额外内边距）
    func glassSegmentedFrame(corner: CGFloat = 14) -> some View {
        self
            .padding(4)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

extension View {
    func glassCard(corner: CGFloat = 24, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(GlassCardModifier(corner: corner, tint: tint, interactive: interactive))
    }

    /// 长列表底部留白，避免内容被悬浮标签栏遮挡
    func tabBarInset() -> some View {
        safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 104)
        }
    }
}

/// 页面大标题（iOS Large Title 规格：32pt Bold，紧字距）
struct LBScreenTitle: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 32, weight: .bold))
                .tracking(-0.8)
                .foregroundStyle(Color(red: 0.07, green: 0.07, blue: 0.08))
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(LBTheme.subInk)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 胶囊标签：同色半透明底 + 同色文字
struct GlassTag: View {
    let text: String
    var icon: String? = nil
    var tint: Color = LBTheme.blue

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
            }
            Text(text).font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tint.opacity(0.12), in: Capsule())
    }
}

/// 操作按钮：iOS 27 玻璃胶囊。prominent 为浅色清透玻璃 + 蓝色文字，次要为透明玻璃 + 同色文字
struct GlassActionButton: View {
    let title: String
    var icon: String? = nil
    var tint: Color = LBTheme.blue
    var prominent: Bool = false
    var fillWidth: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            label
                .foregroundStyle(tint)
                .padding(.horizontal, prominent ? 18 : 16)
                .padding(.vertical, prominent ? 13 : 11)
                .frame(maxWidth: fillWidth ? .infinity : nil)
                .modifier(GlassButtonSurface(prominent: prominent, tint: tint))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var label: some View {
        HStack(spacing: 6) {
            if let icon {
                Image(systemName: icon).font(.system(size: 14, weight: .semibold))
            }
            Text(title).font(.system(size: 15, weight: .semibold))
        }
    }
}

private struct GlassButtonSurface: ViewModifier {
    let prominent: Bool
    let tint: Color

    @ViewBuilder
    func body(content: Content) -> some View {
        if prominent {
            // 浅色通透玻璃：不再使用深蓝色实心填充，仅保留淡色着色与白色高光描边
            content
                .glassEffect(.regular.tint(tint.opacity(0.16)).interactive(), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.62), lineWidth: 0.5))
        } else {
            content.glassEffect(.regular.interactive(), in: Capsule())
        }
    }
}

/// 圆形悬浮玻璃图标按钮（地图控件与卡片操作）
struct GlassIconButton: View {
    let icon: String
    var tint: Color = LBTheme.ink
    var size: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .glassEffect(.regular.interactive(), in: Circle())
        }
        .buttonStyle(.plain)
    }
}

/// 统计小卡片：玻璃材质
struct StatTile: View {
    let title: String
    let value: String
    var unit: String = ""
    var tint: Color = LBTheme.blue

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(LBTheme.subInk)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 24, weight: .bold))
                    .tracking(-0.4)
                    .monospacedDigit()
                    .foregroundStyle(LBTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(tint)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// 空状态占位
struct EmptyHint: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .regular))
                .foregroundStyle(Color.black.opacity(0.22))
                .padding(.bottom, 2)
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(LBTheme.ink)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(LBTheme.subInk)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
        }
        .frame(maxWidth: .infinity)
        .glassCard(corner: 24)
    }
}
