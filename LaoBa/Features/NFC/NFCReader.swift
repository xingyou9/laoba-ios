import Foundation
import CoreNFC

struct NFCScanResult: Equatable {
    var url: String?
    var packageName: String?
}

/// 解析 NDEF 消息：URI 记录（TNF WellKnown "U"）与 Android 外部类型 "android.com:pkg"
enum NFCPayloadParser {
    private static let uriPrefixes: [String] = [
        "", "http://www.", "https://www.", "http://", "https://", "tel:", "mailto:",
        "ftp://anonymous:anonymous@", "ftp://ftp.", "ftps://", "sftp://", "smb://", "nfs://",
        "ftp://", "dav://", "news:", "telnet://", "imap:", "rtsp://", "urn:", "pop:", "sip:",
        "sips:", "tftp:", "btspp://", "btl2cap://", "btgoep://", "tcpobex://", "irdaobex://",
        "file://", "urn:epc:id:", "urn:epc:tag:", "urn:epc:pat:", "urn:epc:raw:", "urn:epc:",
        "urn:nfc:"
    ]

    static func parse(messages: [NFCNDEFMessage]) -> NFCScanResult {
        var url: String?
        var packageName: String?

        for message in messages {
            for record in message.records {
                let type = String(data: record.type, encoding: .utf8) ?? ""

                if record.typeNameFormat == .nfcWellKnown, type == "U" {
                    if url == nil, let decoded = decodeURI(record.payload) {
                        url = decoded
                    }
                } else if record.typeNameFormat == .nfcExternal, type.lowercased() == "android.com:pkg" {
                    if packageName == nil,
                       let decoded = String(data: record.payload, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                       !decoded.isEmpty {
                        packageName = decoded
                    }
                } else if url == nil,
                          let text = String(data: record.payload, encoding: .utf8)?
                            .trimmingCharacters(in: .whitespacesAndNewlines),
                          text.hasPrefix("http://") || text.hasPrefix("https://") {
                    url = text
                }
            }
        }
        return NFCScanResult(url: url, packageName: packageName)
    }

    static func decodeURI(_ payload: Data) -> String? {
        guard let prefixByte = payload.first else { return nil }
        let index = Int(prefixByte)
        let prefix = index < uriPrefixes.count ? uriPrefixes[index] : ""
        guard let body = String(data: Data(payload.dropFirst()), encoding: .utf8) else { return nil }
        let value = prefix + body
        return value.isEmpty ? nil : value
    }
}

/// CoreNFC NDEF 读取会话封装
final class NFCReaderCoordinator: NSObject, ObservableObject, NFCNDEFReaderSessionDelegate {
    @Published var isScanning = false
    @Published var statusText = "等待扫描"

    var onScan: ((NFCScanResult) -> Void)?
    var onError: ((String) -> Void)?
    /// 必须强引用会话，否则 begin 返回后会话被释放，标签靠近时没有任何回调
    private var session: NFCNDEFReaderSession?

    var isAvailable: Bool {
        NFCNDEFReaderSession.readingAvailable
    }

    func begin() {
        guard NFCNDEFReaderSession.readingAvailable else {
            statusText = "本机不支持 NFC 读取"
            onError?("本机不支持 NFC 读取，请手动填写下方内容")
            return
        }
        session?.invalidate()
        let newSession = NFCNDEFReaderSession(delegate: self, queue: nil, invalidateAfterFirstRead: true)
        newSession.alertMessage = "请将 iPhone 靠近 NFC 标签"
        session = newSession
        isScanning = true
        statusText = "正在读取 NFC 标签…"
        newSession.begin()
    }

    // MARK: - NFCNDEFReaderSessionDelegate

    func readerSession(_ session: NFCNDEFReaderSession, didDetectNDEFs messages: [NFCNDEFMessage]) {
        let result = NFCPayloadParser.parse(messages: messages)
        DispatchQueue.main.async {
            self.isScanning = false
            self.statusText = "标签读取成功"
            self.onScan?(result)
        }
    }

    func readerSession(_ session: NFCNDEFReaderSession, didInvalidateWithError error: Error) {
        let message = error.localizedDescription
        DispatchQueue.main.async {
            self.isScanning = false
            self.session = nil
            if let nfcError = error as? NFCReaderError {
                switch nfcError.code {
                case .readerSessionInvalidationErrorFirstNDEFTagRead,
                     .readerSessionInvalidationErrorUserCanceled:
                    self.statusText = "等待扫描"
                    return
                default:
                    break
                }
            }
            self.statusText = "读取失败"
            self.onError?(message)
        }
    }
}
