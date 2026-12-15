import SwiftUI
import Foundation

/// 天气快照（Apple 地图风格天气胶囊）
struct WeatherSnapshot: Equatable {
    var temperature: Double
    var apparent: Double
    var humidity: Double
    var wind: Double
    var code: Int
    var high: Double
    var low: Double
    var isLive: Bool

    static let fallback = WeatherSnapshot(
        temperature: 6, apparent: 4, humidity: 38, wind: 12,
        code: 3, high: 9, low: -1, isLive: false
    )

    var condition: String {
        switch code {
        case 0: return "晴"
        case 1, 2: return "晴间多云"
        case 3: return "多云"
        case 45, 48: return "有雾"
        case 51, 53, 55, 56, 57: return "毛毛雨"
        case 61, 63, 65, 66, 67: return "雨"
        case 71, 73, 75, 77: return "雪"
        case 80, 81, 82: return "阵雨"
        case 85, 86: return "阵雪"
        case 95, 96, 99: return "雷阵雨"
        default: return "多云"
        }
    }

    /// SF Symbol（多色渲染）
    var symbol: String {
        switch code {
        case 0: return "sun.max.fill"
        case 1, 2: return "cloud.sun.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82: return "cloud.rain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    var tint: Color {
        switch code {
        case 0, 1, 2: return LBTheme.amber
        case 45, 48, 3: return LBTheme.subInk
        case 71, 73, 75, 77, 85, 86: return LBTheme.cyan
        case 95, 96, 99: return LBTheme.indigo
        default: return LBTheme.blue
        }
    }
}

/// Open-Meteo 实时天气（免 Key），失败时保留离线示例数据
@MainActor
final class WeatherService: ObservableObject {
    @Published var snapshot: WeatherSnapshot = .fallback
    @Published var placeName: String = "当前位置"

    private var lastKey = ""
    private var task: Task<Void, Never>?

    private struct Response: Decodable {
        let current: Current
        let daily: Daily?
    }
    private struct Current: Decodable {
        let temperature2m: Double
        let apparentTemperature: Double
        let relativeHumidity2m: Double
        let weatherCode: Int
        let windSpeed10m: Double
        enum CodingKeys: String, CodingKey {
            case temperature2m = "temperature_2m"
            case apparentTemperature = "apparent_temperature"
            case relativeHumidity2m = "relative_humidity_2m"
            case weatherCode = "weather_code"
            case windSpeed10m = "wind_speed_10m"
        }
    }
    private struct Daily: Decodable {
        let temperature2mMax: [Double]
        let temperature2mMin: [Double]
        enum CodingKeys: String, CodingKey {
            case temperature2mMax = "temperature_2m_max"
            case temperature2mMin = "temperature_2m_min"
        }
    }

    func refresh(latitude: Double, longitude: Double, name: String, force: Bool = false) {
        placeName = name
        let key = String(format: "%.3f,%.3f", latitude, longitude)
        if !force && key == lastKey { return }

        let urlString = "https://api.open-meteo.com/v1/forecast?latitude=\(latitude)&longitude=\(longitude)&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,wind_speed_10m&daily=temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=1"
        guard let url = URL(string: urlString) else { return }
        task?.cancel()
        task = Task { [weak self] in
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 6
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return }
                let decoded = try JSONDecoder().decode(Response.self, from: data)
                guard !Task.isCancelled else { return }
                guard let self else { return }
                self.lastKey = key
                let current = decoded.current
                self.snapshot = WeatherSnapshot(
                    temperature: current.temperature2m,
                    apparent: current.apparentTemperature,
                    humidity: current.relativeHumidity2m,
                    wind: current.windSpeed10m,
                    code: current.weatherCode,
                    high: decoded.daily?.temperature2mMax.first ?? self.snapshot.high,
                    low: decoded.daily?.temperature2mMin.first ?? self.snapshot.low,
                    isLive: true
                )
            } catch {
                // 离线或请求失败：保留示例数据，不打断界面
            }
        }
    }
}
