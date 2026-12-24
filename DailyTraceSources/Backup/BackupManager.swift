import Foundation
import UniformTypeIdentifiers
import SwiftUI

// MARK: - Cross-Platform Android v2.9.0 Compatible JSON DTOs

struct UserSettingsDto: Codable, Sendable {
    var stayThresholdMinutes: Int = 10
    var stayRadiusMeters: Int = 45
    var recordingIntervalSeconds: Int = 3
    var autoStartOnBoot: Bool = true
    var themePresetId: String = ThemePaletteDefaults.defaultPresetId
    var customAccentArgb: Int64 = Int64(ThemePaletteDefaults.defaultAccentArgb)
    var darkMode: Bool = false

    init(settings: UserSettings) {
        self.stayThresholdMinutes = settings.stayThresholdMinutes
        self.stayRadiusMeters = settings.stayRadiusMeters
        self.recordingIntervalSeconds = settings.recordingIntervalSeconds
        self.autoStartOnBoot = settings.autoStartOnBoot
        self.themePresetId = settings.themePresetId
        self.customAccentArgb = Int64(settings.customAccentArgb)
        self.darkMode = settings.darkMode
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.stayThresholdMinutes = (try? c.decode(Int.self, forKey: .stayThresholdMinutes)) ?? 10
        self.stayRadiusMeters = (try? c.decode(Int.self, forKey: .stayRadiusMeters)) ?? 45
        self.recordingIntervalSeconds = (try? c.decode(Int.self, forKey: .recordingIntervalSeconds)) ?? 3
        self.autoStartOnBoot = (try? c.decode(Bool.self, forKey: .autoStartOnBoot)) ?? true
        self.themePresetId = (try? c.decode(String.self, forKey: .themePresetId)) ?? ThemePaletteDefaults.defaultPresetId
        self.customAccentArgb = (try? c.decode(Int64.self, forKey: .customAccentArgb)) ?? Int64(ThemePaletteDefaults.defaultAccentArgb)
        self.darkMode = (try? c.decode(Bool.self, forKey: .darkMode)) ?? false
    }

    func toUserSettings(preservingLastDriveBackupMs lastDriveMs: Int64) -> UserSettings {
        UserSettings(
            stayThresholdMinutes: min(max(stayThresholdMinutes, 5), 60),
            stayRadiusMeters: min(max(stayRadiusMeters, 25), 120),
            recordingIntervalSeconds: min(max(recordingIntervalSeconds, 1), 15),
            autoStartOnBoot: autoStartOnBoot,
            themePresetId: ThemePaletteDefaults.normalizeThemePresetId(themePresetId),
            customAccentArgb: UInt32(truncatingIfNeeded: customAccentArgb) | 0xFF000000,
            darkMode: darkMode,
            lastDriveBackupAtMs: lastDriveMs
        )
    }
}

struct TrackPointDto: Codable, Sendable {
    var date: String
    var latitude: Double
    var longitude: Double
    var accuracy: Float = 0
    var speed: Float = 0
    var bearing: Float = 0
    var timestamp: Int64
    var provider: String = "gps"
    var activityType: String = "WALK"
    var stepCadenceSpm: Float = 0
    var altitude: Double? = nil

    init(snapshot: TrackPointSnapshot) {
        self.date = snapshot.date
        self.latitude = snapshot.latitude
        self.longitude = snapshot.longitude
        self.accuracy = snapshot.accuracy
        self.speed = snapshot.speed
        self.bearing = snapshot.bearing
        self.timestamp = snapshot.timestamp
        self.provider = snapshot.provider
        self.activityType = snapshot.activityType
        self.stepCadenceSpm = snapshot.stepCadenceSpm
        self.altitude = snapshot.altitude
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.date = try c.decode(String.self, forKey: .date)
        self.latitude = try c.decode(Double.self, forKey: .latitude)
        self.longitude = try c.decode(Double.self, forKey: .longitude)
        self.accuracy = (try? c.decode(Float.self, forKey: .accuracy)) ?? 0
        self.speed = (try? c.decode(Float.self, forKey: .speed)) ?? 0
        self.bearing = (try? c.decode(Float.self, forKey: .bearing)) ?? 0
        self.timestamp = try c.decode(Int64.self, forKey: .timestamp)
        self.provider = (try? c.decode(String.self, forKey: .provider)) ?? "gps"
        self.activityType = (try? c.decode(String.self, forKey: .activityType)) ?? "WALK"
        self.stepCadenceSpm = (try? c.decode(Float.self, forKey: .stepCadenceSpm)) ?? 0
        self.altitude = try? c.decodeIfPresent(Double.self, forKey: .altitude)
    }

    func toSnapshot() -> TrackPointSnapshot {
        TrackPointSnapshot(
            date: date,
            latitude: latitude,
            longitude: longitude,
            accuracy: accuracy,
            speed: speed,
            bearing: bearing,
            timestamp: timestamp,
            provider: provider,
            activityType: activityType,
            stepCadenceSpm: stepCadenceSpm,
            altitude: altitude
        )
    }
}

struct StayPointDto: Codable, Sendable {
    var date: String
    var centerLat: Double
    var centerLng: Double
    var startTime: Int64
    var endTime: Int64
    var durationMs: Int64
    var autoName: String = ""
    var autoAddress: String = ""
    var customName: String? = nil
    var note: String? = nil
    var geocodeResolved: Bool = false

    init(snapshot: StayPointSnapshot) {
        self.date = snapshot.date
        self.centerLat = snapshot.centerLat
        self.centerLng = snapshot.centerLng
        self.startTime = snapshot.startTime
        self.endTime = snapshot.endTime
        self.durationMs = snapshot.durationMs
        self.autoName = snapshot.autoName
        self.autoAddress = snapshot.autoAddress
        self.customName = snapshot.customName
        self.note = snapshot.note
        self.geocodeResolved = snapshot.geocodeResolved
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.date = try c.decode(String.self, forKey: .date)
        self.centerLat = try c.decode(Double.self, forKey: .centerLat)
        self.centerLng = try c.decode(Double.self, forKey: .centerLng)
        self.startTime = try c.decode(Int64.self, forKey: .startTime)
        self.endTime = try c.decode(Int64.self, forKey: .endTime)
        self.durationMs = (try? c.decode(Int64.self, forKey: .durationMs)) ?? max(0, endTime - startTime)
        self.autoName = (try? c.decode(String.self, forKey: .autoName)) ?? ""
        self.autoAddress = (try? c.decode(String.self, forKey: .autoAddress)) ?? ""
        self.customName = try? c.decodeIfPresent(String.self, forKey: .customName)
        self.note = try? c.decodeIfPresent(String.self, forKey: .note)
        self.geocodeResolved = (try? c.decode(Bool.self, forKey: .geocodeResolved)) ?? !autoName.isEmpty
    }

    func toSnapshot() -> StayPointSnapshot {
        StayPointSnapshot(
            recordId: DailyTraceIdGenerator.nextId(),
            date: date,
            centerLat: centerLat,
            centerLng: centerLng,
            startTime: startTime,
            endTime: endTime,
            durationMs: durationMs,
            autoName: autoName,
            autoAddress: autoAddress,
            customName: customName,
            note: note,
            geocodeResolved: geocodeResolved
        )
    }
}

struct SavedPlaceDto: Codable, Sendable {
    var name: String
    var latitude: Double
    var longitude: Double
    var radiusMeters: Int = 60
    var note: String? = nil
    var createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)

    init(snapshot: SavedPlaceSnapshot) {
        self.name = snapshot.name
        self.latitude = snapshot.latitude
        self.longitude = snapshot.longitude
        self.radiusMeters = snapshot.radiusMeters
        self.note = snapshot.note
        self.createdAt = snapshot.createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try c.decode(String.self, forKey: .name)
        self.latitude = try c.decode(Double.self, forKey: .latitude)
        self.longitude = try c.decode(Double.self, forKey: .longitude)
        self.radiusMeters = (try? c.decode(Int.self, forKey: .radiusMeters)) ?? 60
        self.note = try? c.decodeIfPresent(String.self, forKey: .note)
        self.createdAt = (try? c.decode(Int64.self, forKey: .createdAt)) ?? Int64(Date().timeIntervalSince1970 * 1000)
    }

    func toSnapshot() -> SavedPlaceSnapshot {
        SavedPlaceSnapshot(
            recordId: DailyTraceIdGenerator.nextId(),
            name: name,
            latitude: latitude,
            longitude: longitude,
            radiusMeters: radiusMeters,
            note: note,
            createdAt: createdAt
        )
    }
}

struct DailyTraceBackupPayload: Codable, Sendable {
    var formatVersion: Int = 2
    var exportedAtMs: Int64
    var settings: UserSettingsDto?
    var trackPoints: [TrackPointDto] = []
    var stayPoints: [StayPointDto] = []
    var savedPlaces: [SavedPlaceDto] = []

    init(
        formatVersion: Int = 2,
        exportedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        settings: UserSettingsDto?,
        trackPoints: [TrackPointDto],
        stayPoints: [StayPointDto],
        savedPlaces: [SavedPlaceDto]
    ) {
        self.formatVersion = formatVersion
        self.exportedAtMs = exportedAtMs
        self.settings = settings
        self.trackPoints = trackPoints
        self.stayPoints = stayPoints
        self.savedPlaces = savedPlaces
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.formatVersion = (try? c.decode(Int.self, forKey: .formatVersion)) ?? 2
        self.exportedAtMs = (try? c.decode(Int64.self, forKey: .exportedAtMs)) ?? Int64(Date().timeIntervalSince1970 * 1000)
        self.settings = try? c.decodeIfPresent(UserSettingsDto.self, forKey: .settings)
        self.trackPoints = (try? c.decode([TrackPointDto].self, forKey: .trackPoints)) ?? []
        self.stayPoints = (try? c.decode([StayPointDto].self, forKey: .stayPoints)) ?? []
        self.savedPlaces = (try? c.decode([SavedPlaceDto].self, forKey: .savedPlaces)) ?? []
    }
}

struct PreparedShareFile: Identifiable, Equatable, Sendable {
    let id = UUID()
    let fileURL: URL
    let filename: String
}

struct DailyTraceJsonDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

enum BackupManager {
    static func defaultBackupFilename() -> String {
        "DailyTrace_Backup_\(DailyDateHelper.formatBackupFilenameTimestamp()).json"
    }

    static func defaultGpxFilename(date: String) -> String {
        "DailyTrace_\(date).gpx"
    }

    static func encodeBackup(
        settings: UserSettings,
        trackPoints: [TrackPointSnapshot],
        stayPoints: [StayPointSnapshot],
        savedPlaces: [SavedPlaceSnapshot]
    ) throws -> Data {
        let payload = DailyTraceBackupPayload(
            formatVersion: 2,
            exportedAtMs: Int64(Date().timeIntervalSince1970 * 1000),
            settings: UserSettingsDto(settings: settings),
            trackPoints: trackPoints.map(TrackPointDto.init(snapshot:)),
            stayPoints: stayPoints.map(StayPointDto.init(snapshot:)),
            savedPlaces: savedPlaces.map(SavedPlaceDto.init(snapshot:))
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        return try encoder.encode(payload)
    }

    static func decodeBackup(from data: Data) throws -> DailyTraceBackupPayload {
        let decoder = JSONDecoder()
        return try decoder.decode(DailyTraceBackupPayload.self, from: data)
    }

    static func writeTempShareFile(data: Data, filename: String) throws -> PreparedShareFile {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("DailyTraceExports", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(filename)
        try data.write(to: url, options: .atomic)
        return PreparedShareFile(fileURL: url, filename: filename)
    }
}
