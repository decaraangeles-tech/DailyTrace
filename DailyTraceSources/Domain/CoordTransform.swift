import Foundation
import CoreLocation

enum CoordTransform {
    private static let pi = Double.pi
    private static let axis: Double = 6378245.0
    private static let ee: Double = 0.00669342162296594323

    static func outOfChina(lat: Double, lng: Double) -> Bool {
        if lng < 72.004 || lng > 137.8347 { return true }
        if lat < 0.8293 || lat > 55.8271 { return true }
        return false
    }

    static func wgs84ToGcj02(lat: Double, lng: Double) -> (lat: Double, lng: Double) {
        if outOfChina(lat: lat, lng: lng) {
            return (lat, lng)
        }
        var dLat = transformLat(x: lng - 105.0, y: lat - 35.0)
        var dLng = transformLng(x: lng - 105.0, y: lat - 35.0)
        let radLat = lat / 180.0 * pi
        var magic = sin(radLat)
        magic = 1.0 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        dLat = (dLat * 180.0) / ((axis * (1.0 - ee)) / (magic * sqrtMagic) * pi)
        dLng = (dLng * 180.0) / (axis / sqrtMagic * cos(radLat) * pi)
        return (lat + dLat, lng + dLng)
    }

    static func wgs84ToGcj02(_ coord: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        let pair = wgs84ToGcj02(lat: coord.latitude, lng: coord.longitude)
        return CLLocationCoordinate2D(latitude: pair.lat, longitude: pair.lng)
    }

    static func gcj02ToWgs84(lat: Double, lng: Double) -> (lat: Double, lng: Double) {
        if outOfChina(lat: lat, lng: lng) {
            return (lat, lng)
        }
        let gcj = wgs84ToGcj02(lat: lat, lng: lng)
        let dLat = gcj.lat - lat
        let dLng = gcj.lng - lng
        return (lat - dLat, lng - dLng)
    }

    static func gcj02ToWgs84(_ coord: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        let pair = gcj02ToWgs84(lat: coord.latitude, lng: coord.longitude)
        return CLLocationCoordinate2D(latitude: pair.lat, longitude: pair.lng)
    }

    private static func transformLat(x: Double, y: Double) -> Double {
        var ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * pi) + 20.0 * sin(2.0 * x * pi)) * 2.0 / 3.0
        ret += (20.0 * sin(y * pi) + 40.0 * sin(y / 3.0 * pi)) * 2.0 / 3.0
        ret += (160.0 * sin(y / 12.0 * pi) + 320.0 * sin(y * pi / 30.0)) * 2.0 / 3.0
        return ret
    }

    private static func transformLng(x: Double, y: Double) -> Double {
        var ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * pi) + 20.0 * sin(2.0 * x * pi)) * 2.0 / 3.0
        ret += (20.0 * sin(x * pi) + 40.0 * sin(x / 3.0 * pi)) * 2.0 / 3.0
        ret += (150.0 * sin(x / 12.0 * pi) + 300.0 * sin(x / 30.0 * pi)) * 2.0 / 3.0
        return ret
    }
}
