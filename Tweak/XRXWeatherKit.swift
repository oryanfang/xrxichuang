// 取 Apple 天气（WeatherKit，和系统天气 App 同一个服务 weatherd）的当前天况。
// SpringBoard 里直接调公开接口就行，不用加 entitlement。
import Foundation
import CoreLocation
import WeatherKit

@objc(XRXWeatherKitFetcher)
final class XRXWeatherKitFetcher: NSObject {
    // completion 在主线程回调：成功给天况名（WeatherCondition.rawValue，如 drizzle / rain / heavyRain），失败给错误描述
    @objc(fetchWithLatitude:longitude:completion:)
    static func fetch(latitude: Double, longitude: Double,
                      completion: @escaping (String?, String?) -> Void) {
        Task {
            do {
                let location = CLLocation(latitude: latitude, longitude: longitude)
                let current = try await WeatherService.shared.weather(for: location, including: .current)
                let name = current.condition.rawValue
                DispatchQueue.main.async { completion(name, nil) }
            } catch {
                let message = String(describing: error)
                DispatchQueue.main.async { completion(nil, message) }
            }
        }
    }
}
