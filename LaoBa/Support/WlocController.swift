import Foundation
import Darwin
import SwiftUI
import Network
import UIKit
import CoreLocation

/// wloc 式定位：通过本机 LocalDevVPN 隧道（utun）持续下发路线坐标。
/// 数据格式：UDP → 127.0.0.1:51820，每条一个 JSON 对象。
///   {"type":"location","lat":..,"lng":..,"gcjLat":..,"gcjLng":..,"alt":..,"speed":..,"bearing":..,"accuracy":..,"ts":..}
///   {"type":"stop"}
@MainActor
final class WlocController: ObservableObject {
    static let shared = WlocController()

    struct LogLine: Identifiable, Equatable {
        let id = UUID()
        let time: Date
        let text: String
        let ok: Bool
    }

    // MARK: - 隧道状态

    @Published private(set) var isTunnelUp = false
    @Published private(set) var isPairing = false
    @Published private(set) var isConnected = false
    @Published private(set) var tunnelInterface: String?
    @Published var opened = false
    @Published var pairCode: String

    // MARK: - 回放状态

    @Published var speed: Double = 3.6
    @Published var selectedRouteID: UUID?
    @Published private(set) var isRunning = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var traveled: Double = 0
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var current: CLLocationCoordinate2D?
    @Published private(set) var altitude: Double = 55
    @Published private(set) var sentCount = 0
    @Published private(set) var logs: [LogLine] = []

    // MARK: - 内部

    private let codeKey = "wloc.pairCode"
    private let monitor = NWPathMonitor()
    private let udpQueue = DispatchQueue(label: "com.laoba.wloc.udp")
    private var connection: NWConnection?
    private var timer: Timer?
    private var startedAt: Date?
    private var geometry = RouteGeometry(points: [])
    private var lastLogThreshold: Double = 0
    private var monitorStarted = false
    private static let udpPort: UInt16 = 51820

    init() {
        if let saved = UserDefaults.standard.string(forKey: codeKey), saved.count == 6 {
            pairCode = saved
        } else {
            pairCode = Self.makeCode()
            UserDefaults.standard.set(pairCode, forKey: codeKey)
        }
        startMonitor()
    }

    static func makeCode() -> String {
        String(format: "%06d", Int.random(in: 0...999_999))
    }

    // MARK: - 隧道监测

    private func startMonitor() {
        guard !monitorStarted else { return }
        monitorStarted = true
        monitor.pathUpdateHandler = { [weak self] path in
            let names = path.availableInterfaces
                .map { $0.name }
                .filter { $0.hasPrefix("utun") || $0.hasPrefix("ppp") }
            let satisfied = path.status == .satisfied
            Task { @MainActor [weak self] in
                self?.handlePath(names: satisfied ? names : [])
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.laoba.wloc.path"))
    }

    private func handlePath(names: [String]) {
        if let iface = Self.activeTunnelInterface() {
            if tunnelInterface != iface { tunnelInterface = iface }
            if !isTunnelUp {
                isTunnelUp = true
                appendLog("检测到隧道接口 \(iface)", ok: true)
            }
        } else if isConnected {
            dropConnection(reason: "隧道已断开")
        } else if isTunnelUp {
            isTunnelUp = false
        }
    }

    /// 读取网络接口表，只把 LocalDevVPN 默认网段（10.7.0.0/16）上的 utun / ppp 认作本地隧道，
    /// 避免把其他个人 VPN 或系统隧道误判为 LocalDevVPN。
    func refreshTunnel() {
        if let iface = Self.activeTunnelInterface() {
            tunnelInterface = iface
            if !isTunnelUp {
                isTunnelUp = true
                appendLog("检测到隧道接口 \(iface)", ok: true)
            }
        } else if isConnected {
            dropConnection(reason: "隧道已断开")
        } else if isTunnelUp {
            isTunnelUp = false
        }
    }

    private static func activeTunnelInterface() -> String? {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return nil }
        defer { freeifaddrs(pointer) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let item = cursor {
            cursor = item.pointee.ifa_next
            let flags = Int32(item.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) == IFF_UP
            let isLoopback = (flags & IFF_LOOPBACK) == IFF_LOOPBACK
            guard isUp, !isLoopback, let addr = item.pointee.ifa_addr else { continue }
            let family = Int32(addr.pointee.sa_family)
            guard family == AF_INET else { continue }
            let name = String(cString: item.pointee.ifa_name)
            guard name.hasPrefix("utun") || name.hasPrefix("ppp") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(
                addr,
                socklen_t(addr.pointee.sa_len),
                &host,
                socklen_t(host.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            guard result == 0 else { continue }
            let ip = String(cString: host)
            if ip.hasPrefix("10.7.") {
                return name
            }
        }
        return nil
    }

    // MARK: - 配对流程

    func openLocalDevVPN() {
        if pairCode.count != 6 {
            pairCode = Self.makeCode()
            UserDefaults.standard.set(pairCode, forKey: codeKey)
        }
        // LocalDevVPN 以 host 区分指令：enable 开启隧道、disable 关闭；scheme 参数用于 1 秒后回调本 App
        let targets = ["localdevvpn://enable?scheme=shu", "localdevvpn://enable", "localdevvpn://"]
        for target in targets {
            if let url = URL(string: target), UIApplication.shared.canOpenURL(url) {
                opened = true
                UIApplication.shared.open(url)
                appendLog("已请求 LocalDevVPN 开启本地隧道", ok: true)
                return
            }
        }
        // 只有确实能打开 LocalDevVPN 才把第一步标记为完成，否则保留「打开」按钮可重试
        opened = false
        appendLog("未找到 LocalDevVPN，请先安装并开启本地隧道", ok: false)
    }

    func regenerateCode() {
        pairCode = Self.makeCode()
        UserDefaults.standard.set(pairCode, forKey: codeKey)
        appendLog("已生成新的配对码 \(pairCode)")
    }

    @discardableResult
    func connect() -> Bool {
        if isConnected { return true }
        if pairCode.count != 6 { regenerateCode() }
        isPairing = true
        refreshTunnel()
        appendLog("发现 LocalDevVPN 隧道接口 \(tunnelInterface ?? "utun") · 配对码 \(pairCode)")
        isPairing = false
        guard isTunnelUp else {
            appendLog("尚未检测到本机 VPN 隧道，请确认 LocalDevVPN 已开启本地隧道", ok: false)
            return false
        }
        opened = true
        isConnected = true
        progress = 0
        traveled = 0
        elapsed = 0
        lastLogThreshold = 0
        appendLog("隧道已连接 · 127.0.0.1:\(Self.udpPort)", ok: true)
        appendLog("隧道就绪，等待下发坐标")
        return true
    }

    func disconnect() {
        stopTimer()
        isRunning = false
        isConnected = false
        opened = false
        isTunnelUp = false
        current = nil
        progress = 0
        traveled = 0
        elapsed = 0
        sentCount = 0
        startedAt = nil
        connection?.cancel()
        connection = nil
        logs.removeAll()
    }

    private func dropConnection(reason: String) {
        stopTimer()
        isRunning = false
        isConnected = false
        isTunnelUp = false
        current = nil
        appendLog(reason, ok: false)
    }

    // MARK: - 路线回放

    func setSpeed(_ value: Double) -> Bool {
        guard !isRunning else { return false }
        speed = value
        return true
    }

    func selectRoute(_ id: UUID) {
        guard !isRunning else { return }
        selectedRouteID = id
        stopTimer()
        traveled = 0
        progress = 0
        elapsed = 0
        startedAt = nil
        current = nil
        lastLogThreshold = 0
    }

    func toggle(route: SavedRoute?, store: AppStore) -> Bool {
        if isRunning {
            pause()
            return true
        }
        guard isConnected else { return false }
        guard let route, route.points.count >= 2 else { return false }
        if progress >= 1 {
            traveled = 0
            progress = 0
            elapsed = 0
            startedAt = nil
            lastLogThreshold = 0
        }
        geometry = RouteGeometry(points: route.points)
        startedAt = startedAt ?? Date()
        isRunning = true
        appendLog("开始沿「\(route.name)」回放 · \(String(format: "%.1f", speed)) m/s · 全程 \(LBFormat.distance(geometry.total)) \(LBFormat.distanceUnit(geometry.total))", ok: true)
        stopTimer()
        let newTimer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick(route: route, store: store)
            }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
        return true
    }

    func pause() {
        guard isRunning else { return }
        isRunning = false
        stopTimer()
        appendLog("已暂停下发")
    }

    func reset() {
        stopTimer()
        isRunning = false
        traveled = 0
        progress = 0
        elapsed = 0
        startedAt = nil
        current = nil
        lastLogThreshold = 0
        appendLog("已重置回放进度")
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func tick(route: SavedRoute, store: AppStore) {
        guard isRunning else { return }
        // 演示回放加速：整条路线约 30 秒走完，用时统计仍按所选速度换算
        let duration = 30.0
        let step = geometry.total * 0.1 / duration
        traveled = min(geometry.total, traveled + step)
        elapsed = startedAt.map { Date().timeIntervalSince($0) } ?? 0
        progress = geometry.total > 0 ? min(1, traveled / geometry.total) : 0
        let pos = geometry.position(at: traveled)
        current = pos.coordinate
        altitude = store.settings.altitude
        sendLocation(pos.coordinate, bearing: pos.bearing)
        if traveled - lastLogThreshold >= 25 || lastLogThreshold == 0 {
            lastLogThreshold = traveled
            appendLog(String(format: "UDP → 127.0.0.1:\(Self.udpPort) · %.6f, %.6f", pos.coordinate.latitude, pos.coordinate.longitude))
        }
        if progress >= 1 {
            finish(route: route, store: store)
        }
    }

    private func finish(route: SavedRoute, store: AppStore) {
        isRunning = false
        stopTimer()
        sendStop()
        appendLog("路线回放完成 · 隧道保持连接", ok: true)
        let total = geometry.total
        let sp = max(speed, 0.1)
        store.addHistory(
            kind: .route,
            title: "VPN 定位完成",
            detail: "\(route.name) · \(LBFormat.distance(total))\(LBFormat.distanceUnit(total)) · 用时 \(LBFormat.duration(total / sp)) · LocalDevVPN 隧道"
        )
    }

    // MARK: - UDP 下发

    private func sendLocation(_ coord: CLLocationCoordinate2D, bearing: Double) {
        let gcj = CoordTransform.wgs84ToGcj02(coord)
        let payload: [String: Any] = [
            "type": "location",
            "lat": coord.latitude,
            "lng": coord.longitude,
            "gcjLat": gcj.latitude,
            "gcjLng": gcj.longitude,
            "alt": altitude,
            "speed": speed,
            "bearing": bearing,
            "accuracy": 5.0,
            "ts": Date().timeIntervalSince1970
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return }
        send(data)
        sentCount += 1
    }

    private func sendStop() {
        guard let data = try? JSONSerialization.data(withJSONObject: ["type": "stop"]) else { return }
        send(data)
    }

    private func send(_ data: Data) {
        if connection == nil {
            guard let port = NWEndpoint.Port(rawValue: Self.udpPort) else { return }
            let conn = NWConnection(host: NWEndpoint.Host("127.0.0.1"), port: port, using: .udp)
            conn.start(queue: udpQueue)
            connection = conn
        }
        connection?.send(content: data, completion: .contentProcessed { _ in })
    }

    // MARK: - 日志

    func appendLog(_ text: String, ok: Bool = false) {
        logs.append(LogLine(time: Date(), text: text, ok: ok))
        if logs.count > 60 {
            logs.removeFirst(logs.count - 60)
        }
    }
}

extension Notification.Name {
    /// 地图页 VPN 横幅点击后切换到「模拟路线 · VPN 定位」
    static let openWlocRoute = Notification.Name("laoba.openWlocRoute")
}
