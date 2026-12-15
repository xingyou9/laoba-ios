import SwiftUI

/// 轻量全局提示条（液态玻璃浮层，顶部滑入）
@MainActor
final class ToastCenter: ObservableObject {
    @Published var message: String?
    private var dismissTask: Task<Void, Never>?

    func show(_ text: String, duration: Double = 2.0) {
        dismissTask?.cancel()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
            message = text
        }
        dismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0.3, duration) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                self?.message = nil
            }
        }
    }
}

private struct ToastOverlay: ViewModifier {
    @ObservedObject var center: ToastCenter

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let message = center.message {
                Text(message)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 11)
                    .glassEffect(.regular.tint(Color.black.opacity(0.42)), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.5))
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
    }
}

extension View {
    func toastOverlay(_ center: ToastCenter) -> some View {
        modifier(ToastOverlay(center: center))
    }
}
