import Foundation
import CoreLocation

struct ResolvedPlace: Equatable, Sendable {
    let name: String
    let address: String
    let resolved: Bool
}

actor PlaceNameResolver {
    static let shared = PlaceNameResolver()

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 6.0
        cfg.timeoutIntervalForResource = 8.0
        return URLSession(configuration: cfg)
    }()

    func resolve(lat: Double, lng: Double) async -> ResolvedPlace {
        // 1. Native CLGeocoder (preferred zh-Hans)
        if let native = await resolveViaCLGeocoder(lat: lat, lng: lng) {
            return native
        }
        // 2. Nominatim fallback
        if let nominatim = await resolveViaNominatim(lat: lat, lng: lng) {
            return nominatim
        }
        // 3. BigDataCloud fallback
        if let bdc = await resolveViaBigDataCloud(lat: lat, lng: lng) {
            return bdc
        }
        let coords = String(format: "%.5f, %.5f", lat, lng)
        return ResolvedPlace(name: "未知地点", address: coords, resolved: false)
    }

    private func resolveViaCLGeocoder(lat: Double, lng: Double) async -> ResolvedPlace? {
        let location = CLLocation(latitude: lat, longitude: lng)
        let geocoder = CLGeocoder()
        let locale = Locale(identifier: "zh_CN")
        do {
            let placemarks = try await geocoder.reverseGeocodeLocation(location, preferredLocale: locale)
            guard let pm = placemarks.first else { return nil }
            let poi = pm.areasOfInterest?.first?.trimmingCharacters(in: .whitespacesAndNewlines)
            let nameCandidate = [
                poi,
                pm.name,
                pm.thoroughfare,
                pm.subLocality,
                pm.locality
            ]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty })

            let addressParts = [
                pm.administrativeArea,
                pm.locality,
                pm.subLocality,
                pm.thoroughfare,
                pm.subThoroughfare
            ]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

            var dedupedParts: [String] = []
            for part in addressParts {
                if dedupedParts.last != part {
                    dedupedParts.append(part)
                }
            }
            let fullAddress = dedupedParts.joined()
            guard let title = nameCandidate, !title.isEmpty else { return nil }
            return ResolvedPlace(
                name: title,
                address: fullAddress.isEmpty ? title : fullAddress,
                resolved: true
            )
        } catch {
            return nil
        }
    }

    private func resolveViaNominatim(lat: Double, lng: Double) async -> ResolvedPlace? {
        let urlStr = String(
            format: "https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=%.6f&lon=%.6f&accept-language=zh-CN&zoom=18",
            lat, lng
        )
        guard let url = URL(string: urlStr) else { return nil }
        var req = URLRequest(url: url)
        req.setValue("DailyTraceiOS/2.9", forHTTPHeaderField: "User-Agent")

        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            let name = (json["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let displayName = (json["display_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let addr = json["address"] as? [String: Any]
            let fallbackTitle = [
                name,
                addr?["amenity"] as? String,
                addr?["building"] as? String,
                addr?["road"] as? String,
                addr?["suburb"] as? String,
                addr?["city"] as? String
            ]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty })

            guard let title = fallbackTitle, !title.isEmpty else { return nil }
            return ResolvedPlace(
                name: title,
                address: displayName.isEmpty ? title : displayName,
                resolved: true
            )
        } catch {
            return nil
        }
    }

    private func resolveViaBigDataCloud(lat: Double, lng: Double) async -> ResolvedPlace? {
        let urlStr = String(
            format: "https://api.bigdatacloud.net/data/reverse-geocode-client?latitude=%.6f&longitude=%.6f&localityLanguage=zh",
            lat, lng
        )
        guard let url = URL(string: urlStr) else { return nil }
        var req = URLRequest(url: url)
        req.setValue("DailyTraceiOS/2.9", forHTTPHeaderField: "User-Agent")

        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            let locality = (json["locality"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let city = (json["city"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let principal = (json["principalSubdivision"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            let title = [locality, city, principal].first(where: { !$0.isEmpty }) ?? ""
            guard !title.isEmpty else { return nil }
            let full = [principal, city, locality].filter { !$0.isEmpty }.joined()
            return ResolvedPlace(name: title, address: full.isEmpty ? title : full, resolved: true)
        } catch {
            return nil
        }
    }
}
