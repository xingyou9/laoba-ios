import SwiftUI

// MARK: - 账号中心（登录 / 注册 / 找回密码）

struct AccountSheet: View {
    enum Mode: String, CaseIterable, Identifiable {
        case login = "登录"
        case register = "注册"
        case forgot = "找回密码"

        var id: String { rawValue }
    }

    @EnvironmentObject private var account: AccountStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var toast = ToastCenter()

    @State private var mode: Mode = .login
    @State private var identifier = ""
    @State private var password = ""
    @State private var confirm = ""
    @State private var displayName = ""
    @State private var question = AccountStore.securityQuestions[0]
    @State private var answer = ""
    @State private var newPassword = ""
    @State private var loadedQuestion: String?
    @State private var errorText: String?
    @State private var thirdPartyHint: String?
    @State private var busy = false

    init(initialMode: Mode = .login) {
        _mode = State(initialValue: initialMode)
    }

    var body: some View {
        ZStack {
            LiquidBackground()

            VStack(alignment: .leading, spacing: 14) {
                header

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        GlassSegmented(title: "账号操作", selection: $mode) {
                            ForEach(Mode.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        .onChange(of: mode) { _, _ in
                            errorText = nil
                            thirdPartyHint = nil
                            loadedQuestion = nil
                        }

                        switch mode {
                        case .login: loginForm
                        case .register: registerForm
                        case .forgot: forgotForm
                        }

                        thirdPartyCard
                    }
                    .padding(.bottom, 24)
                }
            }
            .padding(22)
        }
        .toastOverlay(toast)
        .presentationDetents([.large])
        .presentationBackground(.clear)
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("账号")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(LBTheme.ink)
                Text("邮箱 / 手机号注册登录，数据同步至 GitHub 云端")
                    .font(.system(size: 12))
                    .foregroundStyle(LBTheme.subInk)
            }
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(LBTheme.subInk)
                    .frame(width: 36, height: 36)
                    .glassEffect(.regular.interactive(), in: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: 登录

    private var loginForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            fieldLabel("邮箱或手机号")
            TextField("name@example.com 或 13800138000", text: $identifier)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.emailAddress)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LBTheme.ink)
                .glassField()

            fieldLabel("密码")
            SecureField("请输入密码", text: $password)
                .textContentType(.password)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LBTheme.ink)
                .glassField()

            errorBanner

            GlassActionButton(title: busy ? "登录中…" : "登录", icon: "arrow.right.circle.fill",
                              tint: LBTheme.blue, prominent: true, fillWidth: true) {
                submitLogin()
            }
            .disabled(busy)
            .opacity(busy ? 0.6 : 1)

            Text("登录后账号会保存到本机，并在配置了 GitHub 令牌时自动同步到云端仓库。")
                .font(.system(size: 11))
                .foregroundStyle(LBTheme.subInk)
                .lineSpacing(2)
        }
        .glassCard(corner: 24)
    }

    // MARK: 注册

    private var registerForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            fieldLabel("邮箱或手机号")
            TextField("name@example.com 或 13800138000", text: $identifier)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.emailAddress)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LBTheme.ink)
                .glassField()

            fieldLabel("昵称（可选）")
            TextField("显示在账号卡片上", text: $displayName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LBTheme.ink)
                .glassField()

            fieldLabel("设置密码（至少 6 位，含字母和数字）")
            SecureField("请输入密码", text: $password)
                .textContentType(.newPassword)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LBTheme.ink)
                .glassField()

            fieldLabel("确认密码")
            SecureField("再次输入密码", text: $confirm)
                .textContentType(.newPassword)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LBTheme.ink)
                .glassField()

            fieldLabel("密保问题（用于找回密码）")
            Menu {
                ForEach(AccountStore.securityQuestions, id: \.self) { item in
                    Button(item) { question = item }
                }
            } label: {
                HStack {
                    Text(question)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(LBTheme.ink)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(LBTheme.blue)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .frame(maxWidth: .infinity)
                .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)

            fieldLabel("密保答案")
            TextField("请牢记答案，找回密码时需要", text: $answer)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LBTheme.ink)
                .glassField()

            errorBanner

            GlassActionButton(title: busy ? "注册中…" : "注册并登录", icon: "person.badge.plus",
                              tint: LBTheme.blue, prominent: true, fillWidth: true) {
                submitRegister()
            }
            .disabled(busy)
            .opacity(busy ? 0.6 : 1)

            Text("密码与密保答案仅以加盐 SHA-256 摘要保存，不保存明文；云端数据写入仓库 cloud/accounts.json。")
                .font(.system(size: 11))
                .foregroundStyle(LBTheme.subInk)
                .lineSpacing(2)
        }
        .glassCard(corner: 24)
    }

    // MARK: 找回密码

    private var forgotForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            fieldLabel("邮箱或手机号")
            TextField("name@example.com 或 13800138000", text: $identifier)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.emailAddress)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LBTheme.ink)
                .glassField()

            GlassActionButton(title: "查询密保问题", icon: "questionmark.circle", tint: LBTheme.indigo, fillWidth: true) {
                Task { await loadQuestion() }
            }
            .disabled(busy)

            if let loadedQuestion {
                fieldLabel("密保问题")
                Text(loadedQuestion)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                fieldLabel("密保答案")
                TextField("注册时填写的答案", text: $answer)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
                    .glassField()

                fieldLabel("新密码（至少 6 位，含字母和数字）")
                SecureField("请输入新密码", text: $newPassword)
                    .textContentType(.newPassword)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
                    .glassField()

                fieldLabel("确认新密码")
                SecureField("再次输入新密码", text: $confirm)
                    .textContentType(.newPassword)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
                    .glassField()

                GlassActionButton(title: busy ? "提交中…" : "重置密码", icon: "key.radiowaves.forward",
                                  tint: LBTheme.blue, prominent: true, fillWidth: true) {
                    submitReset()
                }
                .disabled(busy)
                .opacity(busy ? 0.6 : 1)
            }

            errorBanner

            Text("未接入短信/邮件验证码服务，找回密码通过注册时设置的密保问题校验身份。")
                .font(.system(size: 11))
                .foregroundStyle(LBTheme.subInk)
                .lineSpacing(2)
        }
        .glassCard(corner: 24)
    }

    // MARK: 第三方登录说明

    private var thirdPartyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "link.circle.fill")
                    .foregroundStyle(LBTheme.indigo)
                Text("第三方登录")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
            }

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    GlassActionButton(title: "微信登录", icon: "message.fill", tint: LBTheme.mint, fillWidth: true) {
                        thirdPartyHint = "微信登录需要微信开放平台 AppID、AppSecret 与服务端换取令牌，当前安装包未配置这些资质，无法完成真实授权。请使用邮箱或手机号注册登录。"
                        toast.show("微信登录未配置开放平台资质")
                    }
                    GlassActionButton(title: "QQ 登录", icon: "bubble.left.and.bubble.right.fill", tint: LBTheme.cyan, fillWidth: true) {
                        thirdPartyHint = "QQ 登录需要 QQ 互联 AppID、AppKey 与服务端回调，当前安装包未配置这些资质，无法完成真实授权。请使用邮箱或手机号注册登录。"
                        toast.show("QQ 登录未配置互联资质")
                    }
                }
            }

            if let thirdPartyHint {
                Text(thirdPartyHint)
                    .font(.system(size: 12))
                    .foregroundStyle(LBTheme.subInk)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .glassCard(corner: 24)
    }

    // MARK: 小组件

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(LBTheme.subInk)
    }

    @ViewBuilder
    private var errorBanner: some View {
        if let errorText {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                Text(errorText)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(LBTheme.red)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular.tint(LBTheme.red.opacity(0.12)), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    // MARK: 动作

    private func submitLogin() {
        errorText = nil
        busy = true
        Task {
            do {
                _ = try await account.login(identifier: identifier, password: password)
                toast.show("登录成功")
                try? await Task.sleep(nanoseconds: 350_000_000)
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }

    private func submitRegister() {
        errorText = nil
        busy = true
        Task {
            do {
                _ = try await account.register(identifier: identifier, password: password, confirm: confirm,
                                               displayName: displayName, question: question, answer: answer)
                toast.show("注册成功，已登录")
                try? await Task.sleep(nanoseconds: 350_000_000)
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }

    private func loadQuestion() async {
        errorText = nil
        busy = true
        if let found = await account.securityQuestion(for: identifier) {
            loadedQuestion = found
            if found.isEmpty {
                errorText = "该账号未设置密保问题，无法自助找回"
            }
        } else {
            loadedQuestion = nil
            errorText = "未找到该账号，请检查邮箱或手机号，或先注册"
        }
        busy = false
    }

    private func submitReset() {
        errorText = nil
        busy = true
        Task {
            do {
                try await account.resetPassword(identifier: identifier, answer: answer,
                                                newPassword: newPassword, confirm: confirm)
                toast.show("密码已重置，请使用新密码登录")
                password = ""
                confirm = ""
                answer = ""
                newPassword = ""
                loadedQuestion = nil
                mode = .login
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }
}

// MARK: - 修改密码

struct ChangePasswordSheet: View {
    @EnvironmentObject private var account: AccountStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var toast = ToastCenter()

    @State private var oldPassword = ""
    @State private var newPassword = ""
    @State private var confirm = ""
    @State private var errorText: String?
    @State private var busy = false

    var body: some View {
        ZStack {
            LiquidBackground()

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("修改密码")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(LBTheme.ink)
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(LBTheme.subInk)
                            .frame(width: 36, height: 36)
                            .glassEffect(.regular.interactive(), in: Circle())
                    }
                    .buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 12) {
                    label("当前密码")
                    SecureField("请输入当前密码", text: $oldPassword)
                        .textContentType(.password)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(LBTheme.ink)
                        .glassField()

                    label("新密码（至少 6 位，含字母和数字）")
                    SecureField("请输入新密码", text: $newPassword)
                        .textContentType(.newPassword)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(LBTheme.ink)
                        .glassField()

                    label("确认新密码")
                    SecureField("再次输入新密码", text: $confirm)
                        .textContentType(.newPassword)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(LBTheme.ink)
                        .glassField()

                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(LBTheme.red)
                    }

                    GlassActionButton(title: busy ? "保存中…" : "保存新密码", icon: "checkmark.circle.fill",
                                      tint: LBTheme.blue, prominent: true, fillWidth: true) {
                        save()
                    }
                    .disabled(busy)
                    .opacity(busy ? 0.6 : 1)
                }
                .glassCard(corner: 24)

                Spacer(minLength: 0)
            }
            .padding(22)
        }
        .toastOverlay(toast)
        .presentationDetents([.medium, .large])
        .presentationBackground(.clear)
        .presentationDragIndicator(.visible)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(LBTheme.subInk)
    }

    private func save() {
        errorText = nil
        busy = true
        Task {
            do {
                try await account.changePassword(current: oldPassword, newPassword: newPassword, confirm: confirm)
                toast.show("密码已修改")
                try? await Task.sleep(nanoseconds: 350_000_000)
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }
}

// MARK: - 作者后台（GitHub 云端控制）

struct AdminView: View {
    @EnvironmentObject private var account: AccountStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var cloud = CloudController.shared
    @StateObject private var toast = ToastCenter()

    @State private var noticeTitle = ""
    @State private var noticeBody = ""
    @State private var noticeActive = true
    @State private var remoteAccounts: [Account] = []
    @State private var loadingAccounts = false
    @State private var backendError: String?
    @State private var checking = false

    var body: some View {
        ZStack {
            LiquidBackground()

            VStack(alignment: .leading, spacing: 12) {
                header

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        connectionCard
                        noticeCard
                        backendCard
                        securityNote
                    }
                    .padding(.bottom, 24)
                }
            }
            .padding(22)
        }
        .toastOverlay(toast)
        .presentationDetents([.large])
        .presentationBackground(.clear)
        .presentationDragIndicator(.visible)
        .task {
            cloud.statusText = await cloud.testConnection()
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("云端后台")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(LBTheme.ink)
                Text("GitHub 作为数据库 · 账号同步 · 发布提示框")
                    .font(.system(size: 12))
                    .foregroundStyle(LBTheme.subInk)
            }
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(LBTheme.subInk)
                    .frame(width: 36, height: 36)
                    .glassEffect(.regular.interactive(), in: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: 仓库配置

    private var connectionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(icon: "shippingbox.fill", title: "GitHub 仓库连接")

            label("仓库所有者")
            TextField("xingyou9", text: $cloud.owner)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LBTheme.ink)
                .glassField()

            label("仓库名称")
            TextField("laoba-ios", text: $cloud.repo)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LBTheme.ink)
                .glassField()

            label("分支")
            TextField("main", text: $cloud.branch)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LBTheme.ink)
                .glassField()

            label("Personal Access Token（仅存钥匙串，需 Contents 读写权限）")
            SecureField("ghp_… 或 github_pat_…", text: $cloud.token)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundStyle(LBTheme.ink)
                .glassField()

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    GlassActionButton(title: "保存配置", icon: "square.and.arrow.down.fill",
                                      tint: LBTheme.blue, prominent: true, fillWidth: true) {
                        cloud.saveConfig()
                        toast.show("仓库配置已保存")
                        Task { cloud.statusText = await cloud.testConnection() }
                    }
                    GlassActionButton(title: checking ? "检测中…" : "测试连接", icon: "antenna.radiowaves.left.and.right",
                                      tint: LBTheme.indigo, fillWidth: true) {
                        checking = true
                        Task {
                            cloud.statusText = await cloud.testConnection()
                            checking = false
                        }
                    }
                    .disabled(checking)
                }
            }

            if !cloud.statusText.isEmpty {
                Text(cloud.statusText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(LBTheme.subInk)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .glassCard(corner: 24)
    }

    // MARK: 发布提示框

    private var noticeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(icon: "bell.badge.fill", title: "远程提示框")

            label("标题")
            TextField("例如：版本更新提醒", text: $noticeTitle)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LBTheme.ink)
                .glassField()

            label("内容")
            TextField("输入要推送到所有客户端的内容", text: $noticeBody, axis: .vertical)
                .lineLimit(3...6)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(LBTheme.ink)
                .glassField()

            Toggle(isOn: $noticeActive) {
                Text("启用并推送到客户端")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
            }
            .tint(LBTheme.blue)
            .glassControl()

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    GlassActionButton(title: "发布提示框", icon: "paperplane.fill",
                                      tint: LBTheme.blue, prominent: true, fillWidth: true) {
                        publishNotice()
                    }
                    GlassActionButton(title: "立即检查", icon: "arrow.clockwise",
                                      tint: LBTheme.indigo, fillWidth: true) {
                        Task {
                            await NoticeCenter.shared.refresh()
                            if NoticeCenter.shared.pending != nil {
                                toast.show("已下发新提示框")
                                dismiss()
                            } else {
                                toast.show("暂无新提示（或已读）")
                            }
                        }
                    }
                }
            }

            Text("发布后写入仓库 cloud/notice.json；客户端启动或回到前台时自动拉取，仅弹窗一次，不会自动跳转或修改系统设置。")
                .font(.system(size: 11))
                .foregroundStyle(LBTheme.subInk)
                .lineSpacing(2)
        }
        .glassCard(corner: 24)
    }

    // MARK: 后台账号查看

    private var backendCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(icon: "person.2.fill", title: "账号后台")

            HStack {
                GlassTag(text: "本机 \(account.accounts.count)", icon: "iphone", tint: LBTheme.indigo)
                GlassTag(text: "云端 \(remoteAccounts.count)", icon: "cloud.fill", tint: LBTheme.blue)
                if let current = account.currentAccount {
                    GlassTag(text: current.maskedIdentifier, icon: "person.fill.checkmark", tint: LBTheme.mint)
                }
                Spacer(minLength: 0)
            }

            GlassActionButton(title: loadingAccounts ? "读取中…" : "刷新云端账号列表",
                              icon: "arrow.triangle.2.circlepath", tint: LBTheme.blue, fillWidth: true) {
                Task { await loadRemoteAccounts() }
            }
            .disabled(loadingAccounts)

            if let backendError {
                Text(backendError)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(LBTheme.red)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if remoteAccounts.isEmpty {
                Text("云端尚无账号记录。注册新账号并配置令牌后，账号会自动写入 cloud/accounts.json。")
                    .font(.system(size: 12))
                    .foregroundStyle(LBTheme.subInk)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 8) {
                    ForEach(remoteAccounts) { item in
                        remoteRow(item)
                    }
                }
            }
        }
        .glassCard(corner: 24)
    }

    private func remoteRow(_ item: Account) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                Circle()
                    .fill(LBTheme.blue.opacity(0.12))
                    .frame(width: 34, height: 34)
                Image(systemName: item.channel.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(LBTheme.blue)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.displayName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LBTheme.ink)
                Text("\(item.maskedIdentifier) · \(item.channel.label)")
                    .font(.system(size: 12))
                    .foregroundStyle(LBTheme.subInk)
                Text("注册 \(LBFormat.time(item.createdAt))" + (item.lastLoginAt.map { " · 最近登录 \(LBFormat.time($0))" } ?? ""))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(LBTheme.subInk.opacity(0.85))
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var securityNote: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("安全说明")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(LBTheme.ink)
            Text("• 令牌仅保存在本机钥匙串，不会打包进安装包或上传到仓库。\n• cloud/accounts.json 只保存加盐 SHA-256 摘要，但公开仓库中的账号列表可被他人读取；建议使用私有仓库，或仅由作者在本机配置令牌。\n• 微信 / QQ 授权登录与短信 / 邮件验证码需要对应平台的开发者资质和服务端，本安装包未内置。")
                .font(.system(size: 11))
                .foregroundStyle(LBTheme.subInk)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .glassCard(corner: 20)
    }

    private func sectionHeader(icon: String, title: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(LBTheme.blue)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LBTheme.ink)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(LBTheme.subInk)
    }

    // MARK: 动作

    private func publishNotice() {
        let title = noticeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = noticeBody.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !body.isEmpty else {
            toast.show("请填写提示标题和内容")
            return
        }
        cloud.saveConfig()
        guard cloud.canPublish else {
            toast.show("请先填写 GitHub 令牌")
            return
        }
        let notice = RemoteNotice(id: UUID().uuidString, title: title, body: body, active: noticeActive, updatedAt: Date())
        cloud.busy = true
        Task {
            do {
                try await cloud.publishNotice(notice)
                NoticeCenter.shared.resetSeen()
                toast.show(noticeActive ? "提示框已发布到 GitHub" : "已保存为停用状态")
                noticeTitle = ""
                noticeBody = ""
            } catch {
                backendError = error.localizedDescription
                toast.show("发布失败：\(error.localizedDescription)")
            }
            cloud.busy = false
        }
    }

    private func loadRemoteAccounts() async {
        backendError = nil
        loadingAccounts = true
        do {
            remoteAccounts = try await cloud.fetchAccounts()
            toast.show(remoteAccounts.isEmpty ? "云端暂无账号" : "已读取 \(remoteAccounts.count) 个云端账号")
        } catch {
            backendError = error.localizedDescription
        }
        loadingAccounts = false
    }
}
