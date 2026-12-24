import Foundation
import SwiftData

enum DailyTraceIdGenerator {
    private static let lock = NSLock()
    private static var lastId: Int64 = Int64(Date().timeIntervalSince1970 * 1000) * 1000

    static func nextId() -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        let candidate = Int64(Date().timeIntervalSince1970 * 1000) * 1000
        if candidate > lastId {
            lastId = candidate
        } else {
            lastId += 1
        }
        return lastId
    }
}

@Model
final class TrackPointEntity {
    var date: String
    var latitude: Double
    var longitude: Double
    var accuracy: Float
    var speed: Float
    var bearing: Float
    var timestamp: Int64
    var provider: String
    var activityType: String
    var stepCadenceSpm: Float
    var altitude: Double?

    init(
        date: String,
        latitude: Double,
        longitude: Double,
        accuracy: Float = 0,
        speed: Float = 0,
        bearing: Float = 0,
        timestamp: Int64,
        provider: String = "gps",
        activityType: String = "WALK",
        stepCadenceSpm: Float = 0,
        altitude: Double? = nil
    ) {
        self.date = date
        self.latitude = latitude
        self.longitude = longitude
        self.accuracy = accuracy
        self.speed = speed
        self.bearing = bearing
        self.timestamp = timestamp
        self.provider = provider
        self.activityType = activityType
        self.stepCadenceSpm = stepCadenceSpm
        self.altitude = altitude
    }
}

@Model
final class StayPointEntity {
    var recordId: Int64
    var date: String
    var centerLat: Double
    var centerLng: Double
    var startTime: Int64
    var endTime: Int64
    var durationMs: Int64
    var autoName: String
    var autoAddress: String
    var customName: String?
    var note: String?
    var geocodeResolved: Bool

    init(
        recordId: Int64 = DailyTraceIdGenerator.nextId(),
        date: String,
        centerLat: Double,
        centerLng: Double,
        startTime: Int64,
        endTime: Int64,
        durationMs: Int64,
        autoName: String = "",
        autoAddress: String = "",
        customName: String? = nil,
        note: String? = nil,
        geocodeResolved: Bool = false
    ) {
        self.recordId = recordId
        self.date = date
        self.centerLat = centerLat
        self.centerLng = centerLng
        self.startTime = startTime
        self.endTime = endTime
        self.durationMs = durationMs
        self.autoName = autoName
        self.autoAddress = autoAddress
        self.customName = customName
        self.note = note
        self.geocodeResolved = geocodeResolved
    }
}

@Model
final class SavedPlaceEntity {
    var recordId: Int64
    var name: String
    var latitude: Double
    var longitude: Double
    var radiusMeters: Int
    var note: String?
    var createdAt: Int64

    init(
        recordId: Int64 = DailyTraceIdGenerator.nextId(),
        name: String,
        latitude: Double,
        longitude: Double,
        radiusMeters: Int = 60,
        note: String? = nil,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.recordId = recordId
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.radiusMeters = radiusMeters
        self.note = note
        self.createdAt = createdAt
    }
}

@Model
final class DailyStepEntity {
    var date: String
    var steps: Int
    var updatedAt: Int64

    init(
        date: String,
        steps: Int,
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) {
        self.date = date
        self.steps = steps
        self.updatedAt = updatedAt
    }
}

// MARK: - Thread-Safe Value Snapshots (for GeoMath, ActivityClassifier, MapKit, Backup)

struct TrackPointSnapshot: Equatable, Hashable, Sendable {
    let date: String
    let latitude: Double
    let longitude: Double
    let accuracy: Float
    let speed: Float
    let bearing: Float
    let timestamp: Int64
    let provider: String
    let activityType: String
    let stepCadenceSpm: Float
    let altitude: Double?

    init(entity: TrackPointEntity) {
        self.date = entity.date
        self.latitude = entity.latitude
        self.longitude = entity.longitude
        self.accuracy = entity.accuracy
        self.speed = entity.speed
        self.bearing = entity.bearing
        self.timestamp = entity.timestamp
        self.provider = entity.provider
        self.activityType = entity.activityType
        self.stepCadenceSpm = entity.stepCadenceSpm
        self.altitude = entity.altitude
    }

    init(
        date: String,
        latitude: Double,
        longitude: Double,
        accuracy: Float = 0,
        speed: Float = 0,
        bearing: Float = 0,
        timestamp: Int64,
        provider: String = "gps",
        activityType: String = "WALK",
        stepCadenceSpm: Float = 0,
        altitude: Double? = nil
    ) {
        self.date = date
        self.latitude = latitude
        self.longitude = longitude
        self.accuracy = accuracy
        self.speed = speed
        self.bearing = bearing
        self.timestamp = timestamp
        self.provider = provider
        self.activityType = activityType
        self.stepCadenceSpm = stepCadenceSpm
        self.altitude = altitude
    }
}

struct StayPointSnapshot: Identifiable, Equatable, Hashable, Sendable {
    var id: Int64 { recordId }
    let recordId: Int64
    let date: String
    let centerLat: Double
    let centerLng: Double
    let startTime: Int64
    let endTime: Int64
    let durationMs: Int64
    let autoName: String
    let autoAddress: String
    let customName: String?
    let note: String?
    let geocodeResolved: Bool

    init(entity: StayPointEntity) {
        self.recordId = entity.recordId
        self.date = entity.date
        self.centerLat = entity.centerLat
        self.centerLng = entity.centerLng
        self.startTime = entity.startTime
        self.endTime = entity.endTime
        self.durationMs = entity.durationMs
        self.autoName = entity.autoName
        self.autoAddress = entity.autoAddress
        self.customName = entity.customName
        self.note = entity.note
        self.geocodeResolved = entity.geocodeResolved
    }

    init(
        recordId: Int64,
        date: String,
        centerLat: Double,
        centerLng: Double,
        startTime: Int64,
        endTime: Int64,
        durationMs: Int64,
        autoName: String,
        autoAddress: String,
        customName: String?,
        note: String?,
        geocodeResolved: Bool
    ) {
        self.recordId = recordId
        self.date = date
        self.centerLat = centerLat
        self.centerLng = centerLng
        self.startTime = startTime
        self.endTime = endTime
        self.durationMs = durationMs
        self.autoName = autoName
        self.autoAddress = autoAddress
        self.customName = customName
        self.note = note
        self.geocodeResolved = geocodeResolved
    }

    var displayTitle: String {
        if let custom = customName?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        let auto = autoName.trimmingCharacters(in: .whitespacesAndNewlines)
        return auto.isEmpty ? "未知地点" : auto
    }

    var displayAddress: String {
        let addr = autoAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        if !addr.isEmpty {
            return addr
        }
        return String(format: "%.5f, %.5f", centerLat, centerLng)
    }

    var formattedTimeRange: String {
        "\(DailyDateHelper.formatHHmm(startTime)) – \(DailyDateHelper.formatHHmm(endTime))"
    }

    func isOngoing(nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> Bool {
        endTime >= nowMs - 120_000
    }
}

struct SavedPlaceSnapshot: Identifiable, Equatable, Hashable, Sendable {
    var id: Int64 { recordId }
    let recordId: Int64
    let name: String
    let latitude: Double
    let longitude: Double
    let radiusMeters: Int
    let note: String?
    let createdAt: Int64

    init(entity: SavedPlaceEntity) {
        self.recordId = entity.recordId
        self.name = entity.name
        self.latitude = entity.latitude
        self.longitude = entity.longitude
        self.radiusMeters = entity.radiusMeters
        self.note = entity.note
        self.createdAt = entity.createdAt
    }

    init(
        recordId: Int64,
        name: String,
        latitude: Double,
        longitude: Double,
        radiusMeters: Int,
        note: String?,
        createdAt: Int64
    ) {
        self.recordId = recordId
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.radiusMeters = radiusMeters
        self.note = note
        self.createdAt = createdAt
    }
}

// MARK: - Settings & AppPreferences (Exact v2.9.0 Keys & Defaults)

struct UserSettings: Equatable, Sendable {
    var stayThresholdMinutes: Int = 10
    var stayRadiusMeters: Int = 45
    var recordingIntervalSeconds: Int = 3
    var autoStartOnBoot: Bool = true
    var themePresetId: String = ThemePaletteDefaults.defaultPresetId
    var customAccentArgb: UInt32 = ThemePaletteDefaults.defaultAccentArgb
    var darkMode: Bool = false
    var lastDriveBackupAtMs: Int64 = 0

    var resolvedAccentArgb: UInt32 {
        ThemePaletteDefaults.resolveAccentArgb(
            presetId: themePresetId,
            customAccentArgb: customAccentArgb
        )
    }
}

@MainActor
final class AppPreferences {
    private let defaults: UserDefaults

    private enum Keys {
        static let stayThresholdMinutes = "stay_threshold_minutes"
        static let stayRadiusMeters = "stay_radius_meters"
        static let recordingIntervalSeconds = "recording_interval_seconds"
        static let autoStartOnBoot = "auto_start_on_boot"
        static let themePresetId = "theme_preset_id"
        static let customAccentArgb = "custom_accent_argb"
        static let darkMode = "dark_mode"
        static let lastDriveBackupAtMs = "last_drive_backup_at_ms"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> UserSettings {
        let stayMinRaw = defaults.object(forKey: Keys.stayThresholdMinutes) as? Int ?? 10
        let stayRadRaw = defaults.object(forKey: Keys.stayRadiusMeters) as? Int ?? 45
        let recIntervalRaw = defaults.object(forKey: Keys.recordingIntervalSeconds) as? Int ?? 3
        let autoStart = defaults.object(forKey: Keys.autoStartOnBoot) as? Bool ?? true
        let rawPreset = defaults.string(forKey: Keys.themePresetId) ?? ThemePaletteDefaults.defaultPresetId
        let presetId = ThemePaletteDefaults.normalizeThemePresetId(rawPreset)
        let customNum = defaults.object(forKey: Keys.customAccentArgb) as? NSNumber
        let customArgb = customNum.map { UInt32(truncating: $0) } ?? ThemePaletteDefaults.defaultAccentArgb
        let darkMode = defaults.object(forKey: Keys.darkMode) as? Bool ?? false
        let lastDriveMs = (defaults.object(forKey: Keys.lastDriveBackupAtMs) as? NSNumber)?.int64Value ?? 0

        return UserSettings(
            stayThresholdMinutes: min(max(stayMinRaw, 5), 60),
            stayRadiusMeters: min(max(stayRadRaw, 25), 120),
            recordingIntervalSeconds: min(max(recIntervalRaw, 1), 15),
            autoStartOnBoot: autoStart,
            themePresetId: presetId,
            customAccentArgb: customArgb | 0xFF000000,
            darkMode: darkMode,
            lastDriveBackupAtMs: lastDriveMs
        )
    }

    func save(_ settings: UserSettings) {
        defaults.set(min(max(settings.stayThresholdMinutes, 5), 60), forKey: Keys.stayThresholdMinutes)
        defaults.set(min(max(settings.stayRadiusMeters, 25), 120), forKey: Keys.stayRadiusMeters)
        defaults.set(min(max(settings.recordingIntervalSeconds, 1), 15), forKey: Keys.recordingIntervalSeconds)
        defaults.set(settings.autoStartOnBoot, forKey: Keys.autoStartOnBoot)
        defaults.set(ThemePaletteDefaults.normalizeThemePresetId(settings.themePresetId), forKey: Keys.themePresetId)
        defaults.set(NSNumber(value: settings.customAccentArgb | 0xFF000000), forKey: Keys.customAccentArgb)
        defaults.set(settings.darkMode, forKey: Keys.darkMode)
        defaults.set(NSNumber(value: settings.lastDriveBackupAtMs), forKey: Keys.lastDriveBackupAtMs)
    }
}

// MARK: - Live Tracking & Background Guard Status

struct LiveTrackingSnapshot: Equatable, Sendable {
    var isRunning: Bool = false
    var isStationary: Bool = false
    var latitude: Double? = nil
    var longitude: Double? = nil
    var accuracy: Float? = nil
    var speedMps: Float = 0
    var currentPlaceName: String = ""
    var lastUpdateTimeMs: Int64 = 0
}

struct BackgroundGuardStatus: Equatable, Sendable {
    var hasFineLocation: Bool = false
    var hasBackgroundLocation: Bool = false
    var hasNotification: Bool = false
    var ignoresBatteryOptimizations: Bool = false
    var hasActivityRecognition: Bool = false

    var allReady: Bool {
        hasFineLocation &&
        hasBackgroundLocation &&
        hasNotification &&
        ignoresBatteryOptimizations &&
        hasActivityRecognition
    }
}

// MARK: - Date & Duration Formatting Helpers (Exact v2.9.0 Chinese Formats)

enum DailyDateHelper {
    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        return cal
    }()

    static func todayString(now: Date = Date()) -> String {
        formatYmd(now)
    }

    static func formatYmd(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }

    static func formatYmd(timestampMs: Int64) -> String {
        formatYmd(Date(timeIntervalSince1970: Double(timestampMs) / 1000.0))
    }

    static func parseYmd(_ str: String) -> Date? {
        let parts = str.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]) else { return nil }
        var dc = DateComponents()
        dc.year = y
        dc.month = m
        dc.day = d
        dc.hour = 12
        return calendar.date(from: dc)
    }

    static func addingDays(_ days: Int, to ymd: String) -> String {
        guard let date = parseYmd(ymd),
              let shifted = calendar.date(byAdding: .day, value: days, to: date) else {
            return ymd
        }
        return formatYmd(shifted)
    }

    static func daysBetween(from fromYmd: String, to toYmd: String) -> Int {
        guard let d1 = parseYmd(fromYmd), let d2 = parseYmd(toYmd) else { return 0 }
        let start1 = calendar.startOfDay(for: d1)
        let start2 = calendar.startOfDay(for: d2)
        return calendar.dateComponents([.day], from: start1, to: start2).day ?? 0
    }

    static func monthDayLabel(_ ymd: String) -> String {
        guard let date = parseYmd(ymd) else { return ymd }
        let c = calendar.dateComponents([.month, .day], from: date)
        return "\(c.month ?? 1)月\(c.day ?? 1)日"
    }

    static func yearAndWeekdayLabel(_ ymd: String, todayYmd: String) -> String {
        let diff = daysBetween(from: ymd, to: todayYmd)
        let prefix: String
        switch diff {
        case 0: prefix = "今天"
        case 1: prefix = "昨天"
        case 2: prefix = "前天"
        default:
            if let date = parseYmd(ymd) {
                let y = calendar.component(.year, from: date)
                prefix = "\(y)年"
            } else {
                prefix = ""
            }
        }
        guard let date = parseYmd(ymd) else { return prefix }
        let weekday = chineseWeekday(for: date)
        return "\(prefix) · \(weekday)"
    }

    static func chineseWeekday(for date: Date) -> String {
        switch calendar.component(.weekday, from: date) {
        case 1: return "星期日"
        case 2: return "星期一"
        case 3: return "星期二"
        case 4: return "星期三"
        case 5: return "星期四"
        case 6: return "星期五"
        case 7: return "星期六"
        default: return ""
        }
    }

    static func formatHHmm(_ timestampMs: Int64) -> String {
        let date = Date(timeIntervalSince1970: Double(timestampMs) / 1000.0)
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    static func formatBackupTimestamp(_ timestampMs: Int64) -> String {
        let date = Date(timeIntervalSince1970: Double(timestampMs) / 1000.0)
        let c = calendar.dateComponents([.month, .day, .hour, .minute], from: date)
        return String(format: "%02d-%02d %02d:%02d", c.month ?? 1, c.day ?? 1, c.hour ?? 0, c.minute ?? 0)
    }

    static func formatBackupFilenameTimestamp(_ date: Date = Date()) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(
            format: "%04d%02d%02d_%02d%02d",
            c.year ?? 2026,
            c.month ?? 1,
            c.day ?? 1,
            c.hour ?? 0,
            c.minute ?? 0
        )
    }

    static func formatDurationCn(_ durationMs: Int64) -> String {
        let totalMinutes = max(1, durationMs / 60_000)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 && minutes > 0 {
            return "\(hours)小时\(minutes)分钟"
        } else if hours > 0 {
            return "\(hours)小时"
        } else {
            return "\(minutes)分钟"
        }
    }

    static func formatDurationShort(_ durationMs: Int64) -> String {
        let totalMinutes = max(1, durationMs / 60_000)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 && minutes > 0 {
            return "\(hours)h \(minutes)m"
        } else if hours > 0 {
            return "\(hours)h"
        } else {
            return "\(minutes)m"
        }
    }

    static func formatIntegerWithCommas(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}
