import Foundation
import CoreLocation

struct PersistedState: Codable {
    var places: [SavedPlace] = []
    var routes: [SavedRoute] = []
    var history: [HistoryItem] = []
    var settings: AppSettings = AppSettings()
    var lastNFCURL: String = ""
    var lastNFCPackage: String = ""
    var hasAcceptedAgreement: Bool = false
}

/// 应用数据仓库：位置、路线、历史、设置与 NFC 最近数据，统一落盘到 Application Support/LaoBa/state.json
@MainActor
final class AppStore: ObservableObject {
    @Published var places: [SavedPlace] = []
    @Published var routes: [SavedRoute] = []
    @Published var history: [HistoryItem] = []
    @Published var settings: AppSettings = AppSettings()
    @Published var lastNFCURL: String = ""
    @Published var lastNFCPackage: String = ""
    @Published var hasAcceptedAgreement: Bool = false

    /// 当前应用内「活动模拟点」，由地图页「传送」写入，供路线 / 步频页展示
    @Published var activePoint: SavedPlace?

    private let directory: URL
    private let stateURL: URL

    init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        directory = base.appendingPathComponent("LaoBa", isDirectory: true)
        stateURL = directory.appendingPathComponent("state.json")
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        load()
    }

    // MARK: - 持久化

    func load() {
        guard let data = try? Data(contentsOf: stateURL),
              let state = try? JSONDecoder().decode(PersistedState.self, from: data) else { return }
        places = state.places
        routes = state.routes
        history = state.history
        settings = state.settings
        if settings.targetApp.contains("全部应用") { settings.targetApp = "全部应用" }
        lastNFCURL = state.lastNFCURL
        lastNFCPackage = state.lastNFCPackage
        hasAcceptedAgreement = state.hasAcceptedAgreement
    }

    func save() {
        let state = PersistedState(
            places: places,
            routes: routes,
            history: history,
            settings: settings,
            lastNFCURL: lastNFCURL,
            lastNFCPackage: lastNFCPackage,
            hasAcceptedAgreement: hasAcceptedAgreement
        )
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: stateURL, options: .atomic)
    }

    // MARK: - 历史记录

    func acceptAgreement() {
        hasAcceptedAgreement = true
        save()
    }

    func addHistory(kind: HistoryKind, title: String, detail: String) {
        history.insert(HistoryItem(kind: kind, title: title, detail: detail), at: 0)
        purgeExpiredHistory()
        save()
    }

    func deleteHistory(_ item: HistoryItem) {
        history.removeAll { $0.id == item.id }
        save()
    }

    func clearHistory() {
        history.removeAll()
        save()
    }

    func purgeExpiredHistory() {
        let days = max(1, settings.historyDays)
        guard let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) else { return }
        history.removeAll { $0.createdAt < cutoff }
    }

    // MARK: - 位置

    @discardableResult
    func savePlace(_ place: SavedPlace) -> SavedPlace {
        if let index = places.firstIndex(where: { $0.id == place.id }) {
            places[index] = place
        } else {
            places.insert(place, at: 0)
        }
        addHistory(kind: .place, title: "位置已保存", detail: "\(place.name) · \(place.coordText)")
        return place
    }

    func deletePlace(_ place: SavedPlace) {
        places.removeAll { $0.id == place.id }
        save()
    }

    // MARK: - 路线

    @discardableResult
    func saveRoute(_ route: SavedRoute) -> SavedRoute {
        if let index = routes.firstIndex(where: { $0.id == route.id }) {
            routes[index] = route
        } else {
            routes.insert(route, at: 0)
        }
        addHistory(kind: .route, title: "路线已保存", detail: "\(route.name) · \(route.points.count) 个点")
        return route
    }

    func deleteRoute(_ route: SavedRoute) {
        routes.removeAll { $0.id == route.id }
        save()
    }

    // MARK: - 设置

    func resetSettings() {
        settings = AppSettings()
        save()
    }
}
