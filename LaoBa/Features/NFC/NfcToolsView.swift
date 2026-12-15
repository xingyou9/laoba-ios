import SwiftUI
import CoreNFC
import UIKit

struct NfcToolsView: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var toast = ToastCenter()
    @StateObject private var reader = NFCReaderCoordinator()

    @State private var urlText = ""
    @State private var packageText = ""
    @State private var didLoad = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                LBScreenTitle(title: "NFC 工具", subtitle: "读取标签 · 自动填入 · 跳转测试")
                statusCard
                fieldsCard
                actionCard
                recentCard
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .tabBarInset()
        }
        .toastOverlay(toast)
        .onAppear {
            if !didLoad {
                urlText = store.lastNFCURL
                packageText = store.lastNFCPackage
                didLoad = true
            }
            bindReader()
        }
    }

    // MARK: - 读取状态卡

    private var statusCard: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LBTheme.blue.opacity(0.11))
                        .frame(width: 52, height: 52)
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(LBTheme.blue)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("NFC 标签读取器")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(LBTheme.ink)
                    Text(statusLine)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(LBTheme.subInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            GlassActionButton(
                title: reader.isScanning ? "正在扫描，请靠近标签…" : "开始扫描 NFC 标签",
                icon: "dot.radiowaves.left.and.right",
                prominent: true,
                fillWidth: true
            ) {
                guard !reader.isScanning else { return }
                reader.begin()
            }
        }
        .glassCard(corner: 28)
    }

    private var statusLine: String {
        if reader.isScanning {
            return "正在读取，请将 iPhone 顶部靠近 NFC 标签"
        }
        if reader.isAvailable {
            return "本机 NFC 可用；靠近标签将自动填入链接与应用包名"
        }
        return "本机不支持 NFC 读取或未配置 NFC 权限，可手动填写下方内容"
    }

    // MARK: - 链接与包名

    private var fieldsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            fieldRow(title: "跳转链接", placeholder: "https://example.com", text: $urlText, keyboard: .URL)
            Divider().opacity(0.35)
            fieldRow(title: "应用包名（必填）", placeholder: "com.example.app", text: $packageText, keyboard: .asciiCapable)

            Text("靠近 NFC 标签将自动填入链接与包名（若标签中有）；也可以手动填写完整 URL 与包名后点击「模拟 NFC」。")
                .font(.system(size: 11))
                .foregroundStyle(LBTheme.subInk)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .glassCard(corner: 28)
    }

    private func fieldRow(title: String, placeholder: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(LBTheme.subInk)
            HStack(spacing: 8) {
                TextField(placeholder, text: text)
                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    .foregroundStyle(LBTheme.ink)
                    .keyboardType(keyboard)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Button {
                    copy(text.wrappedValue, label: title)
                } label: {
                    Text("复制")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(LBTheme.blue)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(LBTheme.fill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 模拟 NFC 操作卡

    private var actionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("模拟 NFC")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(LBTheme.ink)
                Spacer()
                GlassTag(text: "链接校验", icon: "checkmark.seal.fill", tint: LBTheme.blue)
            }

            Text("校验跳转链接与应用包名后生成跳转请求，同时把「包名 + 链接」复制到剪贴板，并调用系统打开该链接完成跳转。")
                .font(.system(size: 12))
                .foregroundStyle(LBTheme.subInk)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                GlassActionButton(title: "模拟 NFC", icon: "paperplane.fill", prominent: true, fillWidth: true) {
                    simulate()
                }

                ShareLink(item: shareText) {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 14, weight: .semibold))
                        Text("分享")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(LBTheme.indigo)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(LBTheme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .glassCard(corner: 28)
    }

    // MARK: - 最近记录

    @ViewBuilder
    private var recentCard: some View {
        let recent = Array(store.history.filter { $0.kind == .nfc }.prefix(3))
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("最近 NFC 记录")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(LBTheme.ink)
                ForEach(recent) { item in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(LBTheme.blue)
                            .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(LBTheme.ink)
                            Text(item.detail)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(LBTheme.subInk)
                                .lineLimit(2)
                            Text(LBFormat.time(item.createdAt))
                                .font(.system(size: 10))
                                .foregroundStyle(LBTheme.subInk.opacity(0.8))
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .glassCard(corner: 24)
        }
    }

    private var shareText: String {
        let url = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        let pkg = packageText.trimmingCharacters(in: .whitespacesAndNewlines)
        return "NFC 模拟数据\n链接：\(url)\n包名：\(pkg)"
    }

    // MARK: - 动作

    private func bindReader() {
        reader.onScan = { scan in
            if let url = scan.url, !url.isEmpty {
                urlText = url
                store.lastNFCURL = url
            }
            if let pkg = scan.packageName, !pkg.isEmpty {
                packageText = pkg
                store.lastNFCPackage = pkg
            }
            store.save()

            let parts = [scan.url, scan.packageName].compactMap { $0 }
            if parts.isEmpty {
                toast.show("标签读取成功，但未包含链接或包名")
            } else {
                store.addHistory(kind: .nfc, title: "NFC 标签读取成功", detail: parts.joined(separator: " · "))
                toast.show("标签读取成功，已自动填入")
            }
        }
        reader.onError = { message in
            toast.show(message)
        }
    }

    private func copy(_ value: String, label: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            toast.show("没有可复制的数据")
            return
        }
        UIPasteboard.general.string = trimmed
        toast.show("已复制：\(label)")
    }

    private func simulate() {
        let url = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        let pkg = packageText.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !pkg.isEmpty else {
            toast.show("请填写应用包名")
            return
        }
        guard !url.isEmpty else {
            toast.show("请填写跳转 URL")
            return
        }
        guard let target = URL(string: url),
              let scheme = target.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            toast.show("跳转 URL 格式不正确，请以 http:// 或 https:// 开头")
            return
        }

        store.lastNFCURL = url
        store.lastNFCPackage = pkg
        UIPasteboard.general.string = "\(pkg)\n\(url)"
        store.addHistory(kind: .nfc, title: "已发送模拟跳转", detail: "\(url) · \(pkg)")

        UIApplication.shared.open(target, options: [:]) { success in
            if success {
                toast.show("已复制包名与链接，并尝试打开链接")
            } else {
                toast.show("跳转失败：未找到可打开该链接的应用")
            }
        }
    }
}
