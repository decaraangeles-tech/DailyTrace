import Foundation

enum ElevationSource: String, Equatable, Sendable {
    case terrain30m = "TERRAIN_30M"
    case terrain90m = "TERRAIN_90M"
    case gpsRecorded = "GPS_RECORDED"

    var labelCn: String {
        switch self {
        case .terrain30m, .terrain90m: return "地形海拔"
        case .gpsRecorded: return "GPS海拔"
        }
    }
}

struct ElevationSample: Equatable, Sendable {
    let meters: Double
    let source: ElevationSource
}

actor ElevationResolver {
    static let shared = ElevationResolver()

    private var cache: [String: ElevationSample] = [:]

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 4.0
        cfg.timeoutIntervalForResource = 5.0
        return URLSession(configuration: cfg)
    }()

    func resolve(lat: Double, lng: Double) async -> ElevationSample? {
        let key = String(format: "%.4f,%.4f", lat, lng)
        if let cached = cache[key] {
            return cached
        }

        // Concurrent race: OpenTopoData SRTM30m (2200ms) + Open-Meteo (3200ms)
        async let srtmTask: ElevationSample? = fetchOpenTopoDataSRTM30m(lat: lat, lng: lng, timeoutSeconds: 2.2)
        async let meteoTask: ElevationSample? = fetchOpenMeteo(lat: lat, lng: lng, timeoutSeconds: 3.2)

        if let srtm = await srtmTask {
            cache[key] = srtm
            return srtm
        }
        if let meteo = await meteoTask {
            cache[key] = meteo
            return meteo
        }

        // Late retry SRTM30m (1500ms)
        if let lateSrtm = await fetchOpenTopoDataSRTM30m(lat: lat, lng: lng, timeoutSeconds: 1.5) {
            cache[key] = lateSrtm
            return lateSrtm
        }

        // Fallback: Open-Elevation
        if let fallback = await fetchOpenElevation(lat: lat, lng: lng, timeoutSeconds: 3.5) {
            cache[key] = fallback
            return fallback
        }

        return nil
    }

    private func isValidElevation(_ value: Double) -> Bool {
        value.isFinite && value >= -500.0 && value <= 9000.0
    }

    private func fetchOpenTopoDataSRTM30m(lat: Double, lng: Double, timeoutSeconds: TimeInterval) async -> ElevationSample? {
        let urlStr = String(format: "https://api.opentopodata.org/v1/srtm30m?locations=%.6f,%.6f", lat, lng)
        guard let url = URL(string: urlStr) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        req.setValue("DailyTraceiOS/2.9", forHTTPHeaderField: "User-Agent")

        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
               let results = json["results"] as? [[String: Any]],
               let first = results.first,
               let elev = (first["elevation"] as? NSNumber)?.doubleValue,
               isValidElevation(elev) {
                return ElevationSample(meters: elev, source: .terrain30m)
            }
        } catch {
            return nil
        }
        return nil
    }

    private func fetchOpenMeteo(lat: Double, lng: Double, timeoutSeconds: TimeInterval) async -> ElevationSample? {
        let urlStr = String(format: "https://api.open-meteo.com/v1/elevation?latitude=%.6f&longitude=%.6f", lat, lng)
        guard let url = URL(string: urlStr) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        req.setValue("DailyTraceiOS/2.9", forHTTPHeaderField: "User-Agent")

        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
               let arr = json["elevation"] as? [NSNumber],
               let first = arr.first,
               isValidElevation(first.doubleValue) {
                return ElevationSample(meters: first.doubleValue, source: .terrain90m)
            }
        } catch {
            return nil
        }
        return nil
    }

    private func fetchOpenElevation(lat: Double, lng: Double, timeoutSeconds: TimeInterval) async -> ElevationSample? {
        let urlStr = String(format: "https://api.open-elevation.com/api/v1/lookup?locations=%.6f,%.6f", lat, lng)
        guard let url = URL(string: urlStr) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        req.setValue("DailyTraceiOS/2.9", forHTTPHeaderField: "User-Agent")

        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
               let results = json["results"] as? [[String: Any]],
               let first = results.first,
               let elev = (first["elevation"] as? NSNumber)?.doubleValue,
               isValidElevation(elev) {
                return ElevationSample(meters: elev, source: .terrain90m)
            }
        } catch {
            return nil
        }
        return nil
    }
}
