import Foundation
import Observation
import UIKit

enum UiEffect: Equatable, Identifiable {
    case toast(id: UUID = UUID(), message: String)
    case shareGpx(PreparedShareFile)
    case shareToDrive(PreparedShareFile)

    var id: UUID {
        switch self {
        case .toast(let id, _): return id
        case .shareGpx(let file): return file.id
        case .shareToDrive(let file): return file.id
        }
    }
}

@MainActor
@Observable
final class MainViewModel {
    private(set) var todayDate: String
    private(set) var selectedDate: String
    private(set) var recordedDates: [String] = []

    private(set) var trackPoints: [TrackPointSnapshot] = []
    private(set) var segments: [[TrackPointSnapshot]] = []
    private(set) var coloredSegments: [ActivitySegment] = []
    private(set) var activityStats: [ActivityModeStats] = []
    private(set) var totalSteps: Int = 0
    private(set) var walkingDistanceKm: Double = 0.0
    private(set) var stayPoints: [StayPointSnapshot] = []
    private(set) var savedPlaces: [SavedPlaceSnapshot] = []
    private(set) var totalDistanceMeters: Double = 0.0
    private(set) var activeSpanMs: Int64 = 0

    private(set) var settings: UserSettings
    private(set) var liveSnapshot = LiveTrackingSnapshot()
    private(set) var guardStatus = BackgroundGuardStatus()
    private(set) var isBusy: Bool = false

    var toastMessage: String? = nil
    var pendingShareFile: PreparedShareFile? = nil

    private let repository: TraceRepository
    private let preferences: AppPreferences
    let trackingService: LocationTrackingService

    private var resolvingStayIds = Set<Int64>()
    private var toastClearTask: Task<Void, Never>? = nil
    private var isInBackground: Bool = false
    private var pendingReloadOnForeground: Bool = false

    var palette: AppThemePalette {
        AppThemePalette.fromAccent(
            argb: settings.resolvedAccentArgb,
            isDark: settings.darkMode
        )
    }

    init(repository: TraceRepository, preferences: AppPreferences) {
        self.repository = repository
        self.preferences = preferences

        let loadedSettings = preferences.load()
        self.settings = loadedSettings

        let today = DailyDateHelper.todayString()
        self.todayDate = today
        self.selectedDate = today

        self.isInBackground = (UIApplication.shared.applicationState == .background)
        self.trackingService = LocationTrackingService(repository: repository, settings: loadedSettings)
        self.liveSnapshot = trackingService.liveSnapshot
        self.guardStatus = trackingService.guardStatus

        repository.onDataDidChange = { [weak self] in
            guard let self else { return }
            if self.isInBackground {
                self.pendingReloadOnForeground = true
            } else {
                self.reloadAllState()
            }
        }
        trackingService.onLiveSnapshotChanged = { [weak self] snapshot in
            guard let self else { return }
            if !self.isInBackground {
                self.liveSnapshot = snapshot
            }
        }
        trackingService.onGuardStatusChanged = { [weak self] status in
            self?.guardStatus = status
        }

        if !isInBackground {
            reloadAllState()
        } else {
            pendingReloadOnForeground = true
        }
        trackingService.startTrackingIfAuthorized()
    }

    // MARK: - Reload & Midnight Rollover

    func reloadAllState() {
        recordedDates = repository.fetchRecordedDates()
        savedPlaces = repository.fetchSavedPlaces()

        let pts = repository.fetchTrackPoints(forDate: selectedDate)
        let stays = repository.fetchStayPoints(forDate: selectedDate)
        let hwSteps = repository.fetchDailySteps(forDate: selectedDate)

        trackPoints = pts
        stayPoints = stays
        segments = GeoMath.splitIntoSegments(pts)
        totalDistanceMeters = GeoMath.totalDistanceMeters(pts)
        activeSpanMs = GeoMath.activeSpanMs(pts)

        let analysis = ActivityClassifier.analyzeDay(points: pts, hardwareSteps: hwSteps)
        coloredSegments = analysis.coloredSegments
        activityStats = analysis.modeStats
        totalSteps = analysis.totalSteps
        walkingDistanceKm = analysis.walkDistanceMeters / 1000.0

        retryUnresolvedStayGeocoding(stays)
    }

    func refreshOnAppForeground() {
        isInBackground = false
        pendingReloadOnForeground = false
        refreshTodayIfRolledOver()
        trackingService.refreshGuardStatus()
        trackingService.startTrackingIfAuthorized()
        trackingService.refreshTodayStepsOnResume()
        liveSnapshot = trackingService.liveSnapshot
        reloadAllState()
    }

    func handleAppDidEnterBackground() {
        isInBackground = true
        EditorialBaseTileOverlay.clearMemoryCache()
        QuadRetinaLabelTileOverlay.clearMemoryCache()
        trackingService.prepareForBackground()
    }

    func refreshTodayIfRolledOver() {
        let nowToday = DailyDateHelper.todayString()
        if nowToday != todayDate {
            let wasViewingOldToday = (selectedDate == todayDate)
            todayDate = nowToday
            if wasViewingOldToday {
                selectedDate = nowToday
            }
            reloadAllState()
        }
    }

    // MARK: - Date Selection

    func selectDate(_ date: String) {
        let clamped = date > todayDate ? todayDate : date
        guard clamped != selectedDate else { return }
        selectedDate = clamped
        reloadAllState()
    }

    func stepDate(byDays delta: Int) {
        let next = DailyDateHelper.addingDays(delta, to: selectedDate)
        if next > todayDate { return }
        selectDate(next)
    }

    // MARK: - Settings Mutations

    func setStayThresholdMinutes(_ minutes: Int) {
        var next = settings
        next.stayThresholdMinutes = min(max(minutes, 5), 60)
        commitSettings(next)
    }

    func setStayRadiusMeters(_ meters: Int) {
        var next = settings
        next.stayRadiusMeters = min(max(meters, 25), 120)
        commitSettings(next)
    }

    func setRecordingIntervalSeconds(_ seconds: Int) {
        var next = settings
        next.recordingIntervalSeconds = min(max(seconds, 1), 15)
        commitSettings(next)
    }

    func setAutoStartOnBoot(_ enabled: Bool) {
        var next = settings
        next.autoStartOnBoot = enabled
        commitSettings(next)
    }

    func selectThemePreset(_ presetId: String) {
        var next = settings
        next.themePresetId = ThemePaletteDefaults.normalizeThemePresetId(presetId)
        commitSettings(next)
    }

    func setCustomAccentColor(_ argb: UInt32) {
        var next = settings
        next.themePresetId = "custom"
        next.customAccentArgb = argb | 0xFF000000
        commitSettings(next)
    }

    func setDarkMode(_ dark: Bool) {
        var next = settings
        next.darkMode = dark
        commitSettings(next)
    }

    private func commitSettings(_ next: UserSettings) {
        settings = next
        preferences.save(next)
        trackingService.applySettings(next)
    }

    // MARK: - Stay & Saved Place Actions

    func updateStayCustomName(
        stay: StayPointSnapshot,
        newName: String,
        newNote: String,
        saveAsFrequentPlace: Bool
    ) {
        let trimmedName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNote = newNote.trimmingCharacters(in: .whitespacesAndNewlines)

        repository.updateStayCustomInfo(
            recordId: stay.recordId,
            customName: trimmedName.isEmpty ? nil : trimmedName,
            note: trimmedNote.isEmpty ? nil : trimmedNote
        )

        if saveAsFrequentPlace && !trimmedName.isEmpty {
            let radius = max(settings.stayRadiusMeters, 60)
            repository.upsertSavedPlace(
                name: trimmedName,
                latitude: stay.centerLat,
                longitude: stay.centerLng,
                radiusMeters: radius,
                note: trimmedNote.isEmpty ? nil : trimmedNote
            )
            emitToast("已保存地点名称「\(trimmedName)」并加入常用地点")
        } else {
            emitToast("地点名称已更新")
        }
    }

    func deleteSavedPlace(recordId: Int64) {
        repository.deleteSavedPlace(recordId: recordId)
        emitToast("已移除常用地点")
    }

    func deleteSelectedDayData() {
        let target = selectedDate
        repository.deleteDayData(date: target)
        emitToast("已删除 \(target) 的足迹记录")
    }

    func clearAllLocalData() {
        repository.clearAllData()
        emitToast("已清空全部本地足迹数据")
    }

    // MARK: - Export & Backup Actions

    func makeBackupJsonData() -> Result<Data, Error> {
        do {
            let data = try BackupManager.encodeBackup(
                settings: settings,
                trackPoints: repository.fetchAllTrackPoints(),
                stayPoints: repository.fetchAllStayPoints(),
                savedPlaces: repository.fetchSavedPlaces()
            )
            return .success(data)
        } catch {
            return .failure(error)
        }
    }

    func handleLocalExportResult(_ result: Result<URL, Error>) {
        switch result {
        case .success:
            emitToast("完整本地备份导出成功")
        case .failure(let error):
            emitToast("导出备份失败：\(error.localizedDescription)")
        }
    }

    func importLocalBackup(from url: URL, replaceExisting: Bool) {
        isBusy = true
        defer { isBusy = false }

        let needsScope = url.startAccessingSecurityScopedResource()
        defer {
            if needsScope { url.stopAccessingSecurityScopedResource() }
        }

        do {
            let data = try Data(contentsOf: url)
            let payload = try BackupManager.decodeBackup(from: data)

            if let settingsDto = payload.settings {
                let merged = settingsDto.toUserSettings(preservingLastDriveBackupMs: settings.lastDriveBackupAtMs)
                commitSettings(merged)
            }

            let stats = repository.importBackup(
                trackPoints: payload.trackPoints.map { $0.toSnapshot() },
                stayPoints: payload.stayPoints.map { $0.toSnapshot() },
                savedPlaces: payload.savedPlaces.map { $0.toSnapshot() },
                replaceExisting: replaceExisting
            )

            if replaceExisting {
                emitToast("覆盖恢复完成：\(stats.importedPoints) 个轨迹点，\(stats.importedStays) 处停留")
            } else {
                emitToast("合并导入完成：\(stats.importedPoints) 个轨迹点，\(stats.importedStays) 处停留")
            }
        } catch {
            emitToast("导入备份失败：文件格式无效")
        }
    }

    func backupToGoogleDrive() {
        isBusy = true
        defer { isBusy = false }

        switch makeBackupJsonData() {
        case .success(let data):
            do {
                let prepared = try BackupManager.writeTempShareFile(
                    data: data,
                    filename: BackupManager.defaultBackupFilename()
                )
                var next = settings
                next.lastDriveBackupAtMs = Int64(Date().timeIntervalSince1970 * 1000)
                commitSettings(next)
                pendingShareFile = prepared
            } catch {
                emitToast("准备云盘备份失败：\(error.localizedDescription)")
            }
        case .failure(let error):
            emitToast("准备云盘备份失败：\(error.localizedDescription)")
        }
    }

    func exportSelectedDayGpx() {
        let date = selectedDate
        let pts = repository.fetchTrackPoints(forDate: date)
        let stays = repository.fetchStayPoints(forDate: date)

        if pts.isEmpty && stays.isEmpty {
            emitToast("\(date) 暂无可导出的轨迹数据")
            return
        }

        isBusy = true
        defer { isBusy = false }

        let gpxText = GpxExporter.buildGpx(date: date, points: pts, stays: stays)
        guard let data = gpxText.data(using: .utf8) else {
            emitToast("导出 GPX 失败：编码异常")
            return
        }
        do {
            let prepared = try BackupManager.writeTempShareFile(
                data: data,
                filename: BackupManager.defaultGpxFilename(date: date)
            )
            pendingShareFile = prepared
        } catch {
            emitToast("导出 GPX 失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Unresolved Stay Reverse-Geocoding Retry

    private func retryUnresolvedStayGeocoding(_ stays: [StayPointSnapshot]) {
        for stay in stays {
            let needsGeocode = !stay.geocodeResolved || stay.autoName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            guard needsGeocode, !resolvingStayIds.contains(stay.recordId) else { continue }
            resolvingStayIds.insert(stay.recordId)

            let recordId = stay.recordId
            let lat = stay.centerLat
            let lng = stay.centerLng

            Task { [weak self] in
                let resolved = await PlaceNameResolver.shared.resolve(lat: lat, lng: lng)
                await MainActor.run {
                    guard let self else { return }
                    self.resolvingStayIds.remove(recordId)
                    if resolved.resolved {
                        self.repository.updateStayAutoPlace(
                            recordId: recordId,
                            autoName: resolved.name,
                            autoAddress: resolved.address,
                            geocodeResolved: true
                        )
                    }
                }
            }
        }
    }

    // MARK: - Toast Helper

    func emitToast(_ message: String) {
        toastMessage = message
        toastClearTask?.cancel()
        toastClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }
}
