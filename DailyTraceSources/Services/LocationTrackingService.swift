import Foundation
import CoreLocation
import CoreMotion
import UserNotifications
import UIKit

@MainActor
final class LocationTrackingService: NSObject {
    private let locationManager = CLLocationManager()
    private let pedometer = CMPedometer()
    private let stayDetector = StayPointDetector()

    private weak var repository: TraceRepository?
    private var currentSettings: UserSettings

    private(set) var liveSnapshot = LiveTrackingSnapshot()
    private(set) var guardStatus = BackgroundGuardStatus()

    var onLiveSnapshotChanged: ((LiveTrackingSnapshot) -> Void)?
    var onGuardStatusChanged: ((BackgroundGuardStatus) -> Void)?

    private var isLocationListening = false
    private var isStationaryMode = false
    private var stationaryAnchorLat: Double? = nil
    private var stationaryAnchorLng: Double? = nil
    private var stationarySinceMs: Int64 = 0

    private var lastSavedPoint: TrackPointSnapshot? = nil
    private var lastSavedBearing: Float? = nil
    private var lastPlaceGeocodeLat: Double? = nil
    private var lastPlaceGeocodeLng: Double? = nil
    private var lastPlaceGeocodeTimeMs: Int64 = 0

    private var currentStepCadenceSpm: Float = 0
    private var lastCadenceTimestampMs: Int64 = 0
    private var isPedometerActive = false
    private var pedometerDayDate: String = ""

    init(repository: TraceRepository, settings: UserSettings) {
        self.repository = repository
        self.currentSettings = settings
        super.init()

        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.activityType = .fitness
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.showsBackgroundLocationIndicator = true

        if Self.hasLocationBackgroundMode {
            locationManager.allowsBackgroundLocationUpdates = true
        }

        stayDetector.updateThresholds(
            minDurationMinutes: settings.stayThresholdMinutes,
            baseRadiusMeters: settings.stayRadiusMeters
        )

        restoreTodayStateFromRepository()
        refreshGuardStatus()
    }

    private static var hasLocationBackgroundMode: Bool {
        guard let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String] else {
            return false
        }
        return modes.contains("location")
    }

    func applySettings(_ settings: UserSettings) {
        currentSettings = settings
        stayDetector.updateThresholds(
            minDurationMinutes: settings.stayThresholdMinutes,
            baseRadiusMeters: settings.stayRadiusMeters
        )
    }

    private func restoreTodayStateFromRepository() {
        guard let repo = repository else { return }
        let today = DailyDateHelper.todayString()
        lastSavedPoint = repo.fetchLastTrackPoint(forDate: today)
        if let last = lastSavedPoint {
            liveSnapshot.latitude = last.latitude
            liveSnapshot.longitude = last.longitude
            liveSnapshot.accuracy = last.accuracy
            liveSnapshot.lastUpdateTimeMs = last.timestamp
        }
        if let latestStay = repo.fetchLatestStayPoint(forDate: today), latestStay.isOngoing() {
            stayDetector.restoreOngoingStay(latestStay)
            liveSnapshot.currentPlaceName = latestStay.displayTitle
        }
    }

    // MARK: - Permissions & Guard Status

    func refreshGuardStatus() {
        let auth = locationManager.authorizationStatus
        let hasWhenInUseOrAlways = (auth == .authorizedWhenInUse || auth == .authorizedAlways)
        let isFullAccuracy = (locationManager.accuracyAuthorization == .fullAccuracy)
        let hasFine = hasWhenInUseOrAlways && isFullAccuracy
        let hasAlways = (auth == .authorizedAlways)
        let bgRefreshOk = (UIApplication.shared.backgroundRefreshStatus == .available)
            && !ProcessInfo.processInfo.isLowPowerModeEnabled

        let motionAuth = CMPedometer.authorizationStatus()
        let hasMotion: Bool
        if !CMPedometer.isStepCountingAvailable() {
            hasMotion = true
        } else {
            hasMotion = (motionAuth == .authorized)
        }

        UNUserNotificationCenter.current().getNotificationSettings { [weak self] notifSettings in
            let notifGranted = (notifSettings.authorizationStatus == .authorized
                || notifSettings.authorizationStatus == .provisional)
            Task { @MainActor [weak self] in
                guard let self else { return }
                let updated = BackgroundGuardStatus(
                    hasFineLocation: hasFine,
                    hasBackgroundLocation: hasAlways,
                    hasNotification: notifGranted,
                    ignoresBatteryOptimizations: bgRefreshOk,
                    hasActivityRecognition: hasMotion
                )
                self.guardStatus = updated
                self.onGuardStatusChanged?(updated)

                if hasWhenInUseOrAlways && !self.isLocationListening {
                    self.startTrackingIfAuthorized()
                }
                if hasMotion && !self.isPedometerActive {
                    self.startPedometerUpdatesIfAvailable()
                }
            }
        }
    }

    func requestLocationWhenInUsePermission() {
        let status = locationManager.authorizationStatus
        if status == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        } else if status == .denied || status == .restricted || locationManager.accuracyAuthorization != .fullAccuracy {
            openAppSettings()
        } else {
            startTrackingIfAuthorized()
        }
    }

    func requestBackgroundLocationPermission() {
        let status = locationManager.authorizationStatus
        switch status {
        case .notDetermined:
            locationManager.requestAlwaysAuthorization()
        case .authorizedWhenInUse:
            locationManager.requestAlwaysAuthorization()
            // On iOS, if already prompted once, opening Settings lets user switch directly to "Always"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self else { return }
                if self.locationManager.authorizationStatus != .authorizedAlways {
                    self.openAppSettings()
                }
            }
        case .authorizedAlways:
            startTrackingIfAuthorized()
        default:
            openAppSettings()
        }
    }

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            if settings.authorizationStatus == .notDetermined {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { _, _ in
                    Task { @MainActor [weak self] in
                        self?.refreshGuardStatus()
                    }
                }
            } else if settings.authorizationStatus == .denied {
                Task { @MainActor [weak self] in
                    self?.openAppSettings()
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.refreshGuardStatus()
                }
            }
        }
    }

    func requestBackgroundRefreshSettings() {
        openAppSettings()
    }

    func requestActivityRecognitionPermission() {
        let status = CMPedometer.authorizationStatus()
        if status == .denied || status == .restricted {
            openAppSettings()
            return
        }
        startPedometerUpdatesIfAvailable()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.refreshGuardStatus()
        }
    }

    func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    // MARK: - Tracking Lifecycle

    func startTrackingIfAuthorized() {
        let status = locationManager.authorizationStatus
        guard status == .authorizedWhenInUse || status == .authorizedAlways else {
            liveSnapshot.isRunning = false
            onLiveSnapshotChanged?(liveSnapshot)
            return
        }
        if !isLocationListening {
            isLocationListening = true
            locationManager.desiredAccuracy = kCLLocationAccuracyBest
            locationManager.distanceFilter = isStationaryMode ? 6.0 : kCLDistanceFilterNone
            locationManager.startUpdatingLocation()
            if status == .authorizedAlways {
                locationManager.startMonitoringSignificantLocationChanges()
            }
        }
        liveSnapshot.isRunning = true
        onLiveSnapshotChanged?(liveSnapshot)
        startPedometerUpdatesIfAvailable()
    }

    func refreshTodayStepsOnResume() {
        let today = DailyDateHelper.todayString()
        if pedometerDayDate != today {
            stopPedometer()
            startPedometerUpdatesIfAvailable()
        } else {
            queryTodayPedometerSnapshot()
        }
    }

    // MARK: - CoreMotion Pedometer (Steps & Real-Time Cadence)

    private func startPedometerUpdatesIfAvailable() {
        guard CMPedometer.isStepCountingAvailable() else { return }
        let today = DailyDateHelper.todayString()
        if isPedometerActive && pedometerDayDate == today {
            queryTodayPedometerSnapshot()
            return
        }
        stopPedometer()
        pedometerDayDate = today
        isPedometerActive = true

        let startOfDay = Calendar.current.startOfDay(for: Date())
        queryTodayPedometerSnapshot()

        pedometer.startUpdates(from: startOfDay) { [weak self] data, _ in
            guard let data else { return }
            let steps = data.numberOfSteps.intValue
            let cadenceSpm: Float
            if let cadence = data.currentCadence?.doubleValue, cadence.isFinite, cadence >= 0 {
                cadenceSpm = Float(cadence * 60.0)
            } else {
                cadenceSpm = 0
            }
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            Task { @MainActor [weak self] in
                guard let self else { return }
                let curDay = DailyDateHelper.todayString()
                if curDay != self.pedometerDayDate {
                    self.startPedometerUpdatesIfAvailable()
                    return
                }
                if cadenceSpm > 0 {
                    self.currentStepCadenceSpm = cadenceSpm
                    self.lastCadenceTimestampMs = nowMs
                }
                self.repository?.upsertDailySteps(date: curDay, steps: steps)
            }
        }
    }

    private func queryTodayPedometerSnapshot() {
        guard CMPedometer.isStepCountingAvailable() else { return }
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let now = Date()
        let dayStr = DailyDateHelper.formatYmd(now)
        pedometer.queryPedometerData(from: startOfDay, to: now) { [weak self] data, _ in
            guard let data else { return }
            let steps = data.numberOfSteps.intValue
            Task { @MainActor [weak self] in
                self?.repository?.upsertDailySteps(date: dayStr, steps: steps)
            }
        }
    }

    private func stopPedometer() {
        if isPedometerActive {
            pedometer.stopUpdates()
            isPedometerActive = false
        }
    }

    private func freshStepCadence(nowMs: Int64) -> Float {
        if nowMs - lastCadenceTimestampMs <= 18_000 {
            return currentStepCadenceSpm
        }
        return 0
    }

    // MARK: - Core Location Processing (Exact v2.9.0 Adaptive Filtering & Stay Detection)

    private func handleIncomingLocation(_ location: CLLocation) {
        let hAcc = location.horizontalAccuracy
        guard hAcc >= 0, hAcc <= 65.0 else { return }
        let lat = location.coordinate.latitude
        let lng = location.coordinate.longitude
        guard lat.isFinite, lng.isFinite, abs(lat) <= 90.0, abs(lng) <= 180.0 else { return }
        if abs(lat) < 0.0001 && abs(lng) < 0.0001 { return }

        let nowMs = Int64(location.timestamp.timeIntervalSince1970 * 1000)
        // Ignore very stale cached fixes (> 30 seconds old)
        let wallMs = Int64(Date().timeIntervalSince1970 * 1000)
        if wallMs - nowMs > 30_000 { return }

        let dateStr = DailyDateHelper.formatYmd(timestampMs: nowMs)
        let rawSpeed = location.speed >= 0 ? Float(location.speed) : 0
        let rawBearing = location.course >= 0 ? Float(location.course) : -1

        // 1. Update adaptive stationary / moving mode
        if let anchorLat = stationaryAnchorLat, let anchorLng = stationaryAnchorLng {
            let anchorDist = GeoMath.distanceMeters(lat1: anchorLat, lng1: anchorLng, lat2: lat, lng2: lng)
            if anchorDist <= 12.0 && rawSpeed < 0.8 {
                if !isStationaryMode && (nowMs - stationarySinceMs) >= 45_000 {
                    isStationaryMode = true
                    locationManager.distanceFilter = 6.0
                }
            } else {
                stationaryAnchorLat = lat
                stationaryAnchorLng = lng
                stationarySinceMs = nowMs
                if isStationaryMode {
                    isStationaryMode = false
                    locationManager.distanceFilter = kCLDistanceFilterNone
                }
            }
        } else {
            stationaryAnchorLat = lat
            stationaryAnchorLng = lng
            stationarySinceMs = nowMs
        }

        // 2. Update live snapshot immediately
        liveSnapshot.isRunning = true
        liveSnapshot.isStationary = isStationaryMode
        liveSnapshot.latitude = lat
        liveSnapshot.longitude = lng
        liveSnapshot.accuracy = Float(hAcc)
        liveSnapshot.speedMps = rawSpeed
        liveSnapshot.lastUpdateTimeMs = nowMs
        onLiveSnapshotChanged?(liveSnapshot)

        // 3. Persist track point with exact v2.9.0 drift/turn/heartbeat filtering
        persistTrackPointIfNeeded(
            date: dateStr,
            lat: lat,
            lng: lng,
            accuracy: Float(hAcc),
            speed: rawSpeed,
            bearing: rawBearing,
            altitude: extractReliableAltitude(location),
            timestampMs: nowMs
        )

        // 4. Process stay point detection
        processStayDetection(date: dateStr, lat: lat, lng: lng, accuracy: Float(hAcc), timestampMs: nowMs)

        // 5. Periodic live place name update
        maybeUpdateLivePlaceName(lat: lat, lng: lng, nowMs: nowMs)
    }

    private func extractReliableAltitude(_ location: CLLocation) -> Double? {
        let vAcc = location.verticalAccuracy
        let alt = location.altitude
        guard vAcc >= 0.1, vAcc <= 80.0, alt >= -500.0, alt <= 9000.0 else {
            return nil
        }
        return alt
    }

    private func persistTrackPointIfNeeded(
        date: String,
        lat: Double,
        lng: Double,
        accuracy: Float,
        speed: Float,
        bearing: Float,
        altitude: Double?,
        timestampMs: Int64
    ) {
        guard let repo = repository else { return }

        var shouldSave = false
        var effectiveSpeed = speed

        if let prev = lastSavedPoint, prev.date == date {
            let dtMs = timestampMs - prev.timestamp
            if dtMs < 1000 { return }

            let dist = GeoMath.distanceMeters(lat1: prev.latitude, lng1: prev.longitude, lat2: lat, lng2: lng)
            let calcSpeed = Float(dist / (Double(dtMs) / 1000.0))

            // Impossible jump guard (> 150m & > 89 m/s ≈ 320 km/h)
            if dist > 150.0 && calcSpeed > 89.0 {
                return
            }

            if effectiveSpeed < 0.3 && dtMs >= 1000 {
                effectiveSpeed = calcSpeed
            }

            let minDist = min(max(Double(accuracy) * 0.25, 2.5), 6.0)
            let isSharpTurn: Bool
            if bearing >= 0, let prevBearing = lastSavedBearing {
                isSharpTurn = GeoMath.angleDiffDegrees(bearing, prevBearing) >= 18.0 && dist >= 3.2
            } else {
                isSharpTurn = false
            }

            if isStationaryMode {
                if (dtMs >= 60_000 && dist >= 2.5) || dtMs >= 180_000 {
                    shouldSave = true
                }
            } else {
                if dist >= 5.0 || isSharpTurn || (dist >= minDist && (effectiveSpeed >= 0.8 || dtMs >= 6000)) {
                    shouldSave = true
                }
            }
        } else {
            shouldSave = true
        }

        guard shouldSave else { return }

        let cadence = freshStepCadence(nowMs: timestampMs)
        let mode = ActivityClassifier.classifySample(speedMps: effectiveSpeed, cadenceSpm: cadence)
        let point = TrackPointSnapshot(
            date: date,
            latitude: lat,
            longitude: lng,
            accuracy: accuracy,
            speed: effectiveSpeed,
            bearing: max(0, bearing),
            timestamp: timestampMs,
            provider: "gps",
            activityType: mode.code,
            stepCadenceSpm: cadence,
            altitude: altitude
        )
        repo.insertTrackPoint(point)
        lastSavedPoint = point
        if bearing >= 0 {
            lastSavedBearing = bearing
        }
    }

    private func processStayDetection(
        date: String,
        lat: Double,
        lng: Double,
        accuracy: Float,
        timestampMs: Int64
    ) {
        guard let repo = repository else { return }
        let events = stayDetector.process(
            date: date,
            lat: lat,
            lng: lng,
            accuracy: accuracy,
            timestampMs: timestampMs
        )

        for event in events {
            switch event {
            case let .stayCreated(stayDate, cLat, cLng, startTs, endTs, durMs):
                let created = repo.insertStayPoint(
                    date: stayDate,
                    centerLat: cLat,
                    centerLng: cLng,
                    startTime: startTs,
                    endTime: endTs,
                    durationMs: durMs
                )
                stayDetector.attachCreatedStayRecordId(created.recordId)
                let recordId = created.recordId
                Task { [weak self] in
                    let resolved = await PlaceNameResolver.shared.resolve(lat: cLat, lng: cLng)
                    await MainActor.run {
                        self?.repository?.updateStayAutoPlace(
                            recordId: recordId,
                            autoName: resolved.name,
                            autoAddress: resolved.address,
                            geocodeResolved: resolved.resolved
                        )
                        if resolved.resolved {
                            self?.liveSnapshot.currentPlaceName = created.customName ?? resolved.name
                            self?.onLiveSnapshotChanged?(self?.liveSnapshot ?? LiveTrackingSnapshot())
                        }
                    }
                }

            case let .stayUpdated(recordId, cLat, cLng, endTs, durMs):
                repo.updateStayTiming(
                    recordId: recordId,
                    centerLat: cLat,
                    centerLng: cLng,
                    endTime: endTs,
                    durationMs: durMs
                )

            case let .stayEnded(recordId, cLat, cLng, endTs, durMs):
                repo.updateStayTiming(
                    recordId: recordId,
                    centerLat: cLat,
                    centerLng: cLng,
                    endTime: endTs,
                    durationMs: durMs
                )
            }
        }
    }

    private func maybeUpdateLivePlaceName(lat: Double, lng: Double, nowMs: Int64) {
        if let lastLat = lastPlaceGeocodeLat, let lastLng = lastPlaceGeocodeLng {
            let moved = GeoMath.distanceMeters(lat1: lastLat, lng1: lastLng, lat2: lat, lng2: lng)
            if moved < 120.0 && (nowMs - lastPlaceGeocodeTimeMs) < 180_000 {
                return
            }
        }
        lastPlaceGeocodeLat = lat
        lastPlaceGeocodeLng = lng
        lastPlaceGeocodeTimeMs = nowMs

        if let saved = repository?.findMatchingSavedPlace(lat: lat, lng: lng) {
            liveSnapshot.currentPlaceName = saved.name
            onLiveSnapshotChanged?(liveSnapshot)
            return
        }

        Task { [weak self] in
            let resolved = await PlaceNameResolver.shared.resolve(lat: lat, lng: lng)
            if resolved.resolved {
                await MainActor.run {
                    guard let self else { return }
                    self.liveSnapshot.currentPlaceName = resolved.name
                    self.onLiveSnapshotChanged?(self.liveSnapshot)
                }
            }
        }
    }
}

extension LocationTrackingService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in
            self?.refreshGuardStatus()
            self?.startTrackingIfAuthorized()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            for loc in locations {
                self.handleIncomingLocation(loc)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Ignore transient kCLErrorLocationUnknown; CoreLocation retries automatically.
    }
}
