import Foundation
import SwiftUI
import CryptoKit
import Security

// MARK: - Keychain

/// 轻量 Keychain 读写：GitHub 令牌只保存在系统钥匙串，不写入 UserDefaults 或代码
enum KeychainStore {
    static func save(_ value: String, service: String, account: String) {
        guard let data = value.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    static func read(service: String, account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(service: String, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - 云端模型

enum AccountChannel: String, Codable, CaseIterable {
    case email, phone, wechat, qq

    var label: String {
        switch self {
        case .email: return "邮箱"
        case .phone: return "手机号"
        case .wechat: return "微信"
        case .qq: return "QQ"
        }
    }

    var icon: String {
        switch self {
        case .email: return "envelope.fill"
        case .phone: return "iphone"
        case .wechat: return "message.fill"
        case .qq: return "bubble.left.and.bubble.right.fill"
        }
    }
}

/// 账号记录：密码与密保答案仅保存加盐 SHA-256 摘要，不保存明文
struct Account: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var identifier: String
    var channel: AccountChannel = .email
    var displayName: String = ""
    var salt: String
    var passwordHash: String
    var securityQuestion: String = ""
    var securityAnswerHash: String = ""
    var createdAt: Date = Date()
    var lastLoginAt: Date? = nil

    var maskedIdentifier: String {
        if channel == .phone, identifier.count == 11 {
            return identifier.prefix(3) + "****" + identifier.suffix(4)
        }
        if let at = identifier.firstIndex(of: "@") {
            let name = identifier[..<at]
            let domain = identifier[at...]
            let head = name.prefix(2)
            return "\(head)***\(domain)"
        }
        return identifier
    }
}

/// 作者通过 GitHub 仓库 cloud/notice.json 下发的远程提示框
struct RemoteNotice: Codable, Equatable, Identifiable {
    var id: String
    var title: String
    var body: String
    var active: Bool = true
    var updatedAt: Date? = nil

    enum CodingKeys: String, CodingKey {
        case id, title, body, active, updatedAt
    }

    init(id: String, title: String, body: String, active: Bool = true, updatedAt: Date? = nil) {
        self.id = id
        self.title = title
        self.body = body
        self.active = active
        self.updatedAt = updatedAt
    }

    /// 容错解码：手写的 notice.json 可省略 active / updatedAt
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        body = try container.decode(String.self, forKey: .body)
        active = try container.decodeIfPresent(Bool.self, forKey: .active) ?? true
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
    }
}

struct CloudAccountsFile: Codable {
    var users: [Account] = []
}

enum CloudError: LocalizedError {
    case config(String)
    case auth(code: Int)
    case server(code: Int, message: String)
    case network(String)
    case decode(String)

    var errorDescription: String? {
        switch self {
        case .config(let text): return text
        case .auth(let code):
            if code == 404 { return "仓库或路径不存在，请检查仓库名、分支与令牌权限" }
            return "GitHub 令牌无效或无权限（\(code)），请确认令牌具有 Contents 读写权限"
        case .server(let code, let message):
            return message.isEmpty ? "GitHub 返回错误（\(code)）" : "GitHub 返回错误（\(code)）：\(message)"
        case .network(let text): return text
        case .decode(let text): return text
        }
    }
}

// MARK: - 云端控制器（GitHub 作为数据库）

/// GitHub Contents API 客户端：读取/写入 cloud/notice.json 与 cloud/accounts.json。
/// 仓库所有者和仓库名保存在 UserDefaults，令牌只保存在 Keychain。
@MainActor
final class CloudController: ObservableObject {
    static let shared = CloudController()

    @Published var owner: String
    @Published var repo: String
    @Published var branch: String
    @Published var token: String
    @Published var statusText: String = ""
    @Published var busy: Bool = false

    private let defaults = UserDefaults.standard
    private let service = "com.laoba.multitool.cloud"
    private let tokenAccount = "github_token"

    private init() {
        owner = defaults.string(forKey: "cloud.owner") ?? "xingyou9"
        repo = defaults.string(forKey: "cloud.repo") ?? "laoba-ios"
        branch = defaults.string(forKey: "cloud.branch") ?? "main"
        token = KeychainStore.read(service: service, account: tokenAccount) ?? ""
    }

    var isConfigured: Bool {
        !owner.trimmingCharacters(in: .whitespaces).isEmpty && !repo.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var canPublish: Bool {
        isConfigured && !token.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var repoLabel: String {
        let o = owner.trimmingCharacters(in: .whitespaces)
        let r = repo.trimmingCharacters(in: .whitespaces)
        let b = branch.trimmingCharacters(in: .whitespaces)
        return "\(o)/\(r) @ \(b)"
    }

    func saveConfig() {
        owner = owner.trimmingCharacters(in: .whitespaces)
        repo = repo.trimmingCharacters(in: .whitespaces)
        branch = branch.trimmingCharacters(in: .whitespaces).isEmpty ? "main" : branch.trimmingCharacters(in: .whitespaces)
        token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        defaults.set(owner, forKey: "cloud.owner")
        defaults.set(repo, forKey: "cloud.repo")
        defaults.set(branch, forKey: "cloud.branch")
        if token.isEmpty {
            KeychainStore.delete(service: service, account: tokenAccount)
        } else {
            KeychainStore.save(token, service: service, account: tokenAccount)
        }
    }

    private var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    private var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    private func contentsURL(path: String, withRef: Bool) -> URL? {
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let escaped = clean.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? clean
        var text = "https://api.github.com/repos/\(owner)/\(repo)/contents/\(escaped)"
        if withRef {
            let b = branch.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? branch
            text += "?ref=\(b)"
        }
        return URL(string: text)
    }

    private func applyHeaders(_ request: inout URLRequest) {
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ShuApp", forHTTPHeaderField: "User-Agent")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        if !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
    }

    private struct GitHubFileResponse: Decodable {
        let content: String?
        let sha: String?
    }

    private struct GitHubErrorResponse: Decodable {
        let message: String?
    }

    private func errorMessage(from data: Data) -> String {
        (try? JSONDecoder().decode(GitHubErrorResponse.self, from: data))?.message ?? ""
    }

    struct CloudFile {
        let data: Data?
        let sha: String?
    }

    private func getFile(path: String) async throws -> CloudFile {
        guard isConfigured, let url = contentsURL(path: path, withRef: true) else {
            throw CloudError.config("请先填写 GitHub 仓库所有者和仓库名")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        applyHeaders(&request)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw CloudError.network("网络无响应")
        }
        if http.statusCode == 404 {
            // 文件尚不存在，或仓库为私有且令牌无效；调用方决定如何处理
            if token.isEmpty { return CloudFile(data: nil, sha: nil) }
            // 有令牌时继续探测仓库是否存在
            let message = errorMessage(from: data)
            if message.lowercased().contains("not found") { return CloudFile(data: nil, sha: nil) }
            throw CloudError.auth(code: 404)
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw CloudError.auth(code: http.statusCode)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw CloudError.server(code: http.statusCode, message: errorMessage(from: data))
        }
        let decoded = try JSONDecoder().decode(GitHubFileResponse.self, from: data)
        guard let content = decoded.content else { return CloudFile(data: nil, sha: decoded.sha) }
        let cleaned = content
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
        guard let raw = Data(base64Encoded: cleaned) else {
            throw CloudError.decode("云端文件内容解码失败")
        }
        return CloudFile(data: raw, sha: decoded.sha)
    }

    private func putFile(path: String, data: Data, message: String) async throws {
        guard canPublish else {
            throw CloudError.config("请先填写 GitHub 令牌（需 Contents 读写权限）")
        }
        for attempt in 0..<3 {
            let existing = try await getFile(path: path)
            guard let url = contentsURL(path: path, withRef: false) else {
                throw CloudError.config("仓库配置不完整")
            }
            var payload: [String: Any] = [
                "message": message,
                "content": data.base64EncodedString(),
                "branch": branch
            ]
            if let sha = existing.sha { payload["sha"] = sha }
            var request = URLRequest(url: url)
            request.httpMethod = "PUT"
            applyHeaders(&request)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: payload)
            let (responseData, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw CloudError.network("网络无响应")
            }
            if (200..<300).contains(http.statusCode) { return }
            if http.statusCode == 409, attempt < 2 {
                try? await Task.sleep(nanoseconds: 300_000_000)
                continue
            }
            if http.statusCode == 401 || http.statusCode == 403 || http.statusCode == 404 {
                throw CloudError.auth(code: http.statusCode)
            }
            throw CloudError.server(code: http.statusCode, message: errorMessage(from: responseData))
        }
        throw CloudError.network("云端写入冲突，请稍后重试")
    }

    // MARK: - 仓库连接测试

    private struct RepoInfo: Decodable {
        let fullName: String?
        let defaultBranch: String?
        let privateRepo: Bool?
        enum CodingKeys: String, CodingKey {
            case fullName = "full_name"
            case defaultBranch = "default_branch"
            case privateRepo = "private"
        }
    }

    /// 验证仓库与令牌是否可用，返回可读状态
    func testConnection() async -> String {
        guard isConfigured else { return "请先填写仓库所有者与仓库名" }
        let text = "https://api.github.com/repos/\(owner)/\(repo)"
        guard let url = URL(string: text) else { return "仓库地址格式不正确" }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        applyHeaders(&request)
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return "网络无响应" }
            if http.statusCode == 404 {
                return token.isEmpty ? "仓库不可访问：请检查仓库名，或填写令牌（私有仓库需要令牌）" : "仓库不存在或令牌无权访问（404）"
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                return "令牌无效或无权限（\(http.statusCode)）"
            }
            guard (200..<300).contains(http.statusCode) else {
                return "连接失败（\(http.statusCode)）：\(errorMessage(from: data))"
            }
            let info = try? JSONDecoder().decode(RepoInfo.self, from: data)
            let name = info?.fullName ?? "\(owner)/\(repo)"
            let branchName = info?.defaultBranch ?? branch
            let privacy = (info?.privateRepo ?? false) ? "私有仓库" : "公开仓库"
            let tokenState = token.isEmpty ? "未填写令牌（仅读取）" : "令牌已保存到钥匙串"
            return "已连接 \(name) · 默认分支 \(branchName) · \(privacy) · \(tokenState)"
        } catch {
            return "连接失败：\(error.localizedDescription)"
        }
    }

    // MARK: - 账号云端存储

    func fetchAccounts() async throws -> [Account] {
        let file = try await getFile(path: "cloud/accounts.json")
        guard let data = file.data, !data.isEmpty else { return [] }
        do {
            return try decoder.decode(CloudAccountsFile.self, from: data).users
        } catch {
            throw CloudError.decode("云端账号数据格式异常")
        }
    }

    func publishAccounts(_ accounts: [Account]) async throws {
        let payload = CloudAccountsFile(users: accounts)
        let data = try encoder.encode(payload)
        try await putFile(path: "cloud/accounts.json", data: data, message: "chore(cloud): sync accounts (\(accounts.count))")
    }

    // MARK: - 远程公告 / 提示框

    func fetchNotice() async throws -> RemoteNotice? {
        let file = try await getFile(path: "cloud/notice.json")
        guard let data = file.data, !data.isEmpty else { return nil }
        do {
            return try decoder.decode(RemoteNotice.self, from: data)
        } catch {
            throw CloudError.decode("云端公告格式异常")
        }
    }

    @discardableResult
    func publishNotice(_ notice: RemoteNotice) async throws -> RemoteNotice {
        let data = try encoder.encode(notice)
        try await putFile(path: "cloud/notice.json", data: data, message: "feat(notice): \(notice.title)")
        return notice
    }
}

// MARK: - 账号体系（本机 + GitHub 云端）

enum AccountError: LocalizedError {
    case invalidIdentifier(String)
    case weakPassword
    case mismatch
    case exists
    case notFound
    case wrongPassword
    case wrongAnswer
    case missingQuestion

    var errorDescription: String? {
        switch self {
        case .invalidIdentifier(let text): return text
        case .weakPassword: return "密码至少 6 位，需同时包含字母和数字"
        case .mismatch: return "两次输入的密码不一致"
        case .exists: return "该邮箱或手机号已注册，可直接登录"
        case .notFound: return "未找到该账号，请先注册"
        case .wrongPassword: return "密码不正确"
        case .wrongAnswer: return "密保答案不正确"
        case .missingQuestion: return "请填写密保问题与答案，用于找回密码"
        }
    }
}

/// 账号仓库：本机 JSON 持久化 + GitHub cloud/accounts.json 同步
@MainActor
final class AccountStore: ObservableObject {
    @Published var accounts: [Account] = []
    @Published var currentAccount: Account?
    @Published var isSyncing: Bool = false
    @Published var syncMessage: String = ""

    let cloud = CloudController.shared

    private let directory: URL
    private let fileURL: URL
    private let currentKey = "account.currentID"

    static let securityQuestions = [
        "你的第一所学校名称？",
        "你最喜欢的一本书？",
        "你的出生城市？",
        "你的宠物名字？"
    ]

    init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        directory = base.appendingPathComponent("LaoBa", isDirectory: true)
        fileURL = directory.appendingPathComponent("accounts.json")
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        load()
    }

    // MARK: - 持久化

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode(CloudAccountsFile.self, from: data) else { return }
        accounts = decoded.users
        if let idText = UserDefaults.standard.string(forKey: currentKey), let id = UUID(uuidString: idText),
           let found = accounts.first(where: { $0.id == id }) {
            currentAccount = found
        }
    }

    private func saveLocal() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(CloudAccountsFile(users: accounts)) {
            try? data.write(to: fileURL, options: .atomic)
        }
        if let current = currentAccount {
            UserDefaults.standard.set(current.id.uuidString, forKey: currentKey)
        } else {
            UserDefaults.standard.removeObject(forKey: currentKey)
        }
    }

    // MARK: - 校验与摘要

    static func normalize(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text.contains("@") { return text }
        var digits = text.filter { $0.isNumber }
        if digits.count == 13 && digits.hasPrefix("86") { digits.removeFirst(2) }
        return digits
    }

    static func detectChannel(_ raw: String) -> AccountChannel? {
        let normalized = normalize(raw)
        if isValidEmail(normalized) { return .email }
        if isValidPhone(normalized) { return .phone }
        return nil
    }

    static func isValidEmail(_ text: String) -> Bool {
        let pattern = "^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$"
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    static func isValidPhone(_ text: String) -> Bool {
        let pattern = "^1[3-9]\\d{9}$"
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    static func isStrongPassword(_ text: String) -> Bool {
        guard text.count >= 6 else { return false }
        let hasLetter = text.range(of: "[A-Za-z]", options: .regularExpression) != nil
        let hasDigit = text.range(of: "\\d", options: .regularExpression) != nil
        return hasLetter && hasDigit
    }

    static func makeSalt() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func hash(_ text: String, salt: String) -> String {
        let digest = SHA256.hash(data: Data((salt + ":" + text).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - 注册

    @discardableResult
    func register(identifier raw: String, password: String, confirm: String,
                  displayName: String, question: String, answer: String) async throws -> Account {
        let identifier = Self.normalize(raw)
        guard let channel = Self.detectChannel(identifier) else {
            throw AccountError.invalidIdentifier("请输入有效的邮箱地址或 11 位手机号")
        }
        guard Self.isStrongPassword(password) else { throw AccountError.weakPassword }
        guard password == confirm else { throw AccountError.mismatch }
        let trimmedQuestion = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAnswer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuestion.isEmpty, !trimmedAnswer.isEmpty else { throw AccountError.missingQuestion }
        if accounts.contains(where: { $0.identifier == identifier }) { throw AccountError.exists }

        // 若配置了云端，注册前检查云端是否已有同名账号
        if cloud.isConfigured {
            if let remote = try? await cloud.fetchAccounts(),
               remote.contains(where: { $0.identifier == identifier }) {
                throw AccountError.exists
            }
        }

        let salt = Self.makeSalt()
        let account = Account(
            identifier: identifier,
            channel: channel,
            displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? (channel == .email ? String(identifier.split(separator: "@").first ?? "用户") : "用户\(identifier.suffix(4))")
                : displayName.trimmingCharacters(in: .whitespacesAndNewlines),
            salt: salt,
            passwordHash: Self.hash(password, salt: salt),
            securityQuestion: trimmedQuestion,
            securityAnswerHash: Self.hash(trimmedAnswer.lowercased(), salt: salt),
            createdAt: Date(),
            lastLoginAt: Date()
        )
        accounts.append(account)
        currentAccount = account
        saveLocal()
        await syncUp()
        return account
    }

    // MARK: - 登录

    @discardableResult
    func login(identifier raw: String, password: String) async throws -> Account {
        let identifier = Self.normalize(raw)
        guard !identifier.isEmpty else {
            throw AccountError.invalidIdentifier("请输入邮箱或手机号")
        }
        // 本机没有该账号时，尝试从 GitHub 云端拉取（跨设备登录）
        if !accounts.contains(where: { $0.identifier == identifier }), cloud.isConfigured {
            if let remote = try? await cloud.fetchAccounts() {
                merge(remote)
            }
        }
        guard var account = accounts.first(where: { $0.identifier == identifier }) else {
            throw AccountError.notFound
        }
        guard Self.hash(password, salt: account.salt) == account.passwordHash else {
            throw AccountError.wrongPassword
        }
        account.lastLoginAt = Date()
        if let index = accounts.firstIndex(where: { $0.id == account.id }) {
            accounts[index] = account
        }
        currentAccount = account
        saveLocal()
        await syncUp()
        return account
    }

    func logout() {
        currentAccount = nil
        saveLocal()
    }

    // MARK: - 找回密码（密保问题）

    func securityQuestion(for raw: String) async -> String? {
        let identifier = Self.normalize(raw)
        if let local = accounts.first(where: { $0.identifier == identifier }) {
            return local.securityQuestion
        }
        if cloud.isConfigured, let remote = try? await cloud.fetchAccounts() {
            merge(remote)
            if let found = accounts.first(where: { $0.identifier == identifier }) {
                return found.securityQuestion
            }
        }
        return nil
    }

    func resetPassword(identifier raw: String, answer: String, newPassword: String, confirm: String) async throws {
        let identifier = Self.normalize(raw)
        if !accounts.contains(where: { $0.identifier == identifier }), cloud.isConfigured {
            if let remote = try? await cloud.fetchAccounts() {
                merge(remote)
            }
        }
        guard let index = accounts.firstIndex(where: { $0.identifier == identifier }) else {
            throw AccountError.notFound
        }
        guard Self.isStrongPassword(newPassword) else { throw AccountError.weakPassword }
        guard newPassword == confirm else { throw AccountError.mismatch }
        let account = accounts[index]
        let answerHash = Self.hash(answer.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), salt: account.salt)
        guard account.securityAnswerHash == answerHash else { throw AccountError.wrongAnswer }

        let newSalt = Self.makeSalt()
        accounts[index].salt = newSalt
        accounts[index].passwordHash = Self.hash(newPassword, salt: newSalt)
        accounts[index].securityAnswerHash = Self.hash(answer.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), salt: newSalt)
        if currentAccount?.id == accounts[index].id {
            currentAccount = accounts[index]
        }
        saveLocal()
        await syncUp()
    }

    // MARK: - 修改密码 / 资料

    func changePassword(current rawPassword: String, newPassword: String, confirm: String) async throws {
        guard var account = currentAccount, let index = accounts.firstIndex(where: { $0.id == account.id }) else {
            throw AccountError.notFound
        }
        guard Self.hash(rawPassword, salt: account.salt) == account.passwordHash else {
            throw AccountError.wrongPassword
        }
        guard Self.isStrongPassword(newPassword) else { throw AccountError.weakPassword }
        guard newPassword == confirm else { throw AccountError.mismatch }
        let newSalt = Self.makeSalt()
        account.salt = newSalt
        account.passwordHash = Self.hash(newPassword, salt: newSalt)
        accounts[index] = account
        currentAccount = account
        saveLocal()
        await syncUp()
    }

    func updateDisplayName(_ name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var account = currentAccount,
              let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        account.displayName = trimmed
        accounts[index] = account
        currentAccount = account
        saveLocal()
        await syncUp()
    }

    // MARK: - 云端同步

    func refreshCloudStatus() async {
        guard cloud.isConfigured else {
            syncMessage = "未配置 GitHub 仓库，账号仅保存在本机"
            return
        }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let remote = try await cloud.fetchAccounts()
            merge(remote)
            if cloud.canPublish {
                try await cloud.publishAccounts(mergedList(with: remote))
                syncMessage = "已与 GitHub 同步 · 云端 \(max(remote.count, accounts.count)) 个账号"
            } else {
                syncMessage = "已读取云端 \(remote.count) 个账号（未填令牌，仅可读取）"
            }
        } catch {
            syncMessage = "同步失败：\(error.localizedDescription)"
        }
    }

    /// 将云端账号并入本机（按 identifier 去重，较新的登录时间优先）
    private func merge(_ remote: [Account]) {
        for item in remote {
            if let index = accounts.firstIndex(where: { $0.identifier == item.identifier }) {
                let localTime = accounts[index].lastLoginAt ?? accounts[index].createdAt
                let remoteTime = item.lastLoginAt ?? item.createdAt
                if remoteTime > localTime && currentAccount?.identifier != item.identifier {
                    accounts[index] = item
                }
            } else {
                accounts.append(item)
            }
        }
        if let current = currentAccount, let refreshed = accounts.first(where: { $0.id == current.id }) {
            currentAccount = refreshed
        }
        saveLocal()
    }

    private func mergedList(with remote: [Account]) -> [Account] {
        var result = remote
        for local in accounts {
            if let index = result.firstIndex(where: { $0.identifier == local.identifier }) {
                let localTime = local.lastLoginAt ?? local.createdAt
                let remoteTime = result[index].lastLoginAt ?? result[index].createdAt
                if localTime >= remoteTime || currentAccount?.identifier == local.identifier {
                    result[index] = local
                }
            } else {
                result.append(local)
            }
        }
        return result
    }

    private func syncUp() async {
        guard cloud.isConfigured else {
            syncMessage = "未配置 GitHub 仓库，账号仅保存在本机"
            return
        }
        guard cloud.canPublish else {
            syncMessage = "未填写 GitHub 令牌，账号已保存在本机；配置令牌后可同步到云端"
            return
        }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let remote = try await cloud.fetchAccounts()
            let merged = mergedList(with: remote)
            try await cloud.publishAccounts(merged)
            syncMessage = "已同步到 GitHub · 共 \(merged.count) 个账号"
        } catch {
            syncMessage = "已保存到本机，云端同步失败：\(error.localizedDescription)"
        }
    }
}

// MARK: - 远程提示中心

/// 拉取作者发布在 GitHub 的 cloud/notice.json，并以玻璃弹窗下发提示
@MainActor
final class NoticeCenter: ObservableObject {
    static let shared = NoticeCenter()

    @Published var pending: RemoteNotice?
    @Published var lastChecked: Date?
    @Published var lastError: String?

    private let seenKey = "notice.lastSeenID"
    private let cloud = CloudController.shared

    func refresh() async {
        guard cloud.isConfigured else { return }
        do {
            let notice = try await cloud.fetchNotice()
            lastChecked = Date()
            lastError = nil
            guard let notice, notice.active else { return }
            if UserDefaults.standard.string(forKey: seenKey) != notice.id {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
                    pending = notice
                }
            }
        } catch {
            // 公共仓库未配置令牌 / 离线时静默忽略，不打断使用
            lastError = error.localizedDescription
        }
    }

    func dismiss() {
        if let current = pending {
            UserDefaults.standard.set(current.id, forKey: seenKey)
        }
        withAnimation(.easeOut(duration: 0.22)) {
            pending = nil
        }
    }

    /// 作者调试用：清除已读记录，让当前公告再次弹出
    func resetSeen() {
        UserDefaults.standard.removeObject(forKey: seenKey)
    }
}
