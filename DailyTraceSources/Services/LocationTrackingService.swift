import Foundation
import CoreLocation
import CoreMotion
import UserNotifications
import UIKit

@MainActor
final class LocationTrackingService: NSObject {
    private let locationManager = CLLocationManager()
    private let pedometer = CMPedometer()
    private let motionActivityManager = CMMotionActivityManager()
    private let stayDetector = StayPointDetector()

    // iOS 17+ background activity session keeps continuous GPS delivery alive while screen is locked
    private var backgroundActivitySession: CLBackgroundActivitySession? = nil

    private weak var repository: TraceRepository?
    private var currentSettings: UserSettings

    private(set) var liveSnapshot = LiveTrackingSnapshot()
    private(set) var guardStatus = BackgroundGuardStatus()

    var onLiveSnapshotChanged: ((LiveTrackingSnapshot) -> Void)?
    var onGuardStatusChanged: ((BackgroundGuardStatus) -> Void)?

    private static let departureFenceId = "dailytrace.departure.fence"
    private static let anchorLatKey = "dt_last_anchor_lat"
    private static let anchorLngKey = "dt_last_anchor_lng"
    private static let anchorTsKey = "dt_last_anchor_ts"

    private var isLocationListening = false
    private var isStationaryMode = false
    private var isMotionStationary = false
    private var lastMotionActivityMs: Int64 = 0

    private var stationaryAnchorLat: Double? = nil
    private var stationaryAnchorLng: Double? = nil
    private var stationarySinceMs: Int64 = 0

    private var lastGeofenceLat: Double? = nil
    private var lastGeofenceLng: Double? = nil
    private var lastPersistedAnchorLat: Double? = nil
    private var lastPersistedAnchorLng: Double? = nil
    private var lastPersistedAnchorMs: Int64 = 0

    private var lastSavedPoint: TrackPointSnapshot? = nil
    private var lastSavedBearing: Float? = nil
    private var lastPlaceGeocodeLat: Double? = nil
    private var lastPlaceGeocodeLng: Double? = nil
    private var lastPlaceGeocodeTimeMs: Int64 = 0

    private var currentStepCadenceSpm: Float = 0
    private var lastCadenceTimestampMs: Int64 = 0
    private var lastStepIncreaseMs: Int64 = 0
    private var lastObservedSteps: Int = 0
    private var isPedometerActive = false
    private var isMotionActivityActive = false
    private var pedometerDayDate: String = ""

    init(repository: TraceRepository, settings: UserSettings) {
        self.repository = repository
        self.currentSettings = settings
        super.init()

        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        // Keep distanceFilter = none so iOS never suspends lock-screen GPS updates
        locationManager.distanceFilter = kCLDistanceFilterNone
        // .otherNavigation avoids aggressive iOS .fitness auto-pausing in pocket/vehicle
        locationManager.activityType = .otherNavigation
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
                if hasMotion {
                    if !self.isPedometerActive { self.startPedometerUpdatesIfAvailable() }
                    if !self.isMotionActivityActive { self.startMotionActivityUpdatesIfAvailable() }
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
        startMotionActivityUpdatesIfAvailable()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.refreshGuardStatus()
        }
    }

    func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    // MARK: - Tracking Lifecycle (Continuous Lock-Screen Background Tracking)

    func startTrackingIfAuthorized() {
        let status = locationManager.authorizationStatus
        guard status == .authorizedWhenInUse || status == .authorizedAlways else {
            liveSnapshot.isRunning = false
            backgroundActivitySession?.invalidate()
            backgroundActivitySession = nil
            onLiveSnapshotChanged?(liveSnapshot)
            return
        }

        if Self.hasLocationBackgroundMode {
            locationManager.allowsBackgroundLocationUpdates = true
            if backgroundActivitySession == nil {
                backgroundActivitySession = CLBackgroundActivitySession()
            }
        }

        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.activityType = .otherNavigation
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.startUpdatingLocation()

        if !isLocationListening {
            isLocationListening = true
        }
        if status == .authorizedAlways {
            locationManager.startMonitoringSignificantLocationChanges()
            locationManager.startMonitoringVisits()
            if let lat = stationaryAnchorLat ?? liveSnapshot.latitude,
               let lng = stationaryAnchorLng ?? liveSnapshot.longitude {
                updateDepartureGeofence(lat: lat, lng: lng, force: false)
            }
        }

        liveSnapshot.isRunning = true
        onLiveSnapshotChanged?(liveSnapshot)
        startPedometerUpdatesIfAvailable()
        startMotionActivityUpdatesIfAvailable()
    }

    func prepareForBackground() {
        let status = locationManager.authorizationStatus
        guard status == .authorizedWhenInUse || status == .authorizedAlways else { return }

        if Self.hasLocationBackgroundMode {
            locationManager.allowsBackgroundLocationUpdates = true
            if backgroundActivitySession == nil {
                backgroundActivitySession = CLBackgroundActivitySession()
            }
        }

        let lat = liveSnapshot.latitude ?? stationaryAnchorLat ?? lastSavedPoint?.latitude
        let lng = liveSnapshot.longitude ?? stationaryAnchorLng ?? lastSavedPoint?.longitude
        if let lat, let lng {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            persistLastAnchor(lat: lat, lng: lng, timestampMs: nowMs, force: true)
            if status == .authorizedAlways {
                updateDepartureGeofence(lat: lat, lng: lng, force: true)
            }
        }
    }

    private func handleBackgroundWakeupTrigger(source: String) {
        isStationaryMode = false
        isMotionStationary = false
        startTrackingIfAuthorized()
    }

    private func updateDepartureGeofence(lat: Double, lng: Double, force: Bool) {
        guard locationManager.authorizationStatus == .authorizedAlways,
              CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else {
            return
        }
        if !force, let gLat = lastGeofenceLat, let gLng = lastGeofenceLng {
            let moved = GeoMath.distanceMeters(lat1: gLat, lng1: gLng, lat2: lat, lng2: lng)
            if moved < 120.0 { return }
        }

        for existing in locationManager.monitoredRegions where existing.identifier == Self.departureFenceId {
            locationManager.stopMonitoring(for: existing)
        }
        let radius = min(100.0, max(50.0, locationManager.maximumRegionMonitoringDistance))
        let region = CLCircularRegion(
            center: CLLocationCoordinate2D(latitude: lat, longitude: lng),
            radius: radius,
            identifier: Self.departureFenceId
        )
        region.notifyOnExit = true
        region.notifyOnEntry = false
        locationManager.startMonitoring(for: region)
        lastGeofenceLat = lat
        lastGeofenceLng = lng
    }

    private func persistLastAnchor(lat: Double, lng: Double, timestampMs: Int64, force: Bool = false) {
        if !force, let pLat = lastPersistedAnchorLat, let pLng = lastPersistedAnchorLng {
            let moved = GeoMath.distanceMeters(lat1: pLat, lng1: pLng, lat2: lat, lng2: lng)
            if moved < 25.0 && (timestampMs - lastPersistedAnchorMs) < 60_000 {
                return
            }
        }
        let defaults = UserDefaults.standard
        defaults.set(lat, forKey: Self.anchorLatKey)
        defaults.set(lng, forKey: Self.anchorLngKey)
        defaults.set(NSNumber(value: timestampMs), forKey: Self.anchorTsKey)
        lastPersistedAnchorLat = lat
        lastPersistedAnchorLng = lng
        lastPersistedAnchorMs = timestampMs
    }

    private func loadPersistedAnchor() -> (lat: Double, lng: Double, ts: Int64)? {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: Self.anchorLatKey) != nil,
              defaults.object(forKey: Self.anchorLngKey) != nil,
              let tsNum = defaults.object(forKey: Self.anchorTsKey) as? NSNumber else {
            return nil
        }
        let lat = defaults.double(forKey: Self.anchorLatKey)
        let lng = defaults.double(forKey: Self.anchorLngKey)
        let ts = tsNum.int64Value
        guard lat.isFinite, lng.isFinite, abs(lat) <= 90.0, abs(lng) <= 180.0,
              !(abs(lat) < 0.0001 && abs(lng) < 0.0001),
              ts > 0 else {
            return nil
        }
        return (lat, lng, ts)
    }

    func refreshTodayStepsOnResume() {
        let today = DailyDateHelper.todayString()
        if pedometerDayDate != today {
            stopPedometer()
            startPedometerUpdatesIfAvailable()
        } else {
            queryTodayPedometerSnapshot()
        }
        if !isMotionActivityActive {
            startMotionActivityUpdatesIfAvailable()
        }
    }

    // MARK: - CoreMotion Pedometer & Activity Sensor (Anti-Drift + Real-Time Cadence)

    private func startMotionActivityUpdatesIfAvailable() {
        guard CMMotionActivityManager.isActivityAvailable(), !isMotionActivityActive else { return }
        isMotionActivityActive = true
        motionActivityManager.startActivityUpdates(to: .main) { [weak self] activity in
            guard let activity else { return }
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let clearlyMoving = activity.walking || activity.running || activity.cycling || activity.automotive
            let isStill = activity.stationary
            let confident = activity.confidence != .low
            Task { @MainActor [weak self] in
                guard let self else { return }
                if clearlyMoving && confident {
                    self.isMotionStationary = false
                    self.lastMotionActivityMs = nowMs
                } else if isStill && !clearlyMoving && confident {
                    self.isMotionStationary = true
                    self.lastMotionActivityMs = nowMs
                }
            }
        }
    }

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
        lastObservedSteps = 0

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
                if steps > self.lastObservedSteps {
                    self.lastObservedSteps = steps
                    self.lastStepIncreaseMs = nowMs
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
                guard let self else { return }
                if steps > self.lastObservedSteps {
                    self.lastObservedSteps = steps
                }
                self.repository?.upsertDailySteps(date: dayStr, steps: steps)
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
        let age = nowMs - lastCadenceTimestampMs
        if age >= -5_000 && age <= 18_000 {
            return currentStepCadenceSpm
        }
        return 0
    }

    private func hasRecentSteps(nowMs: Int64) -> Bool {
        let age = nowMs - lastStepIncreaseMs
        return age >= -5_000 && age <= 15_000
    }

    private func isReliableMotionStationary(nowMs: Int64) -> Bool {
        let age = nowMs - lastMotionActivityMs
        return isMotionStationary && age >= -5_000 && age <= 60_000 && !hasRecentSteps(nowMs: nowMs)
    }

    // MARK: - Core Location Processing (Precision Interval + Anti-Drift + Lock-Screen Batch Support)

    private func handleIncomingLocation(_ location: CLLocation) {
        let hAcc = location.horizontalAccuracy
        // Reject invalid or very poor fixes (> 55m); track persistence further gates at <= 35m
        guard hAcc >= 0, hAcc <= 55.0 else { return }

        let lat = location.coordinate.latitude
        let lng = location.coordinate.longitude
        guard lat.isFinite, lng.isFinite, abs(lat) <= 90.0, abs(lng) <= 180.0 else { return }
        if abs(lat) < 0.0001 && abs(lng) < 0.0001 { return }

        let nowMs = Int64(location.timestamp.timeIntervalSince1970 * 1000)
        let wallMs = Int64(Date().timeIntervalSince1970 * 1000)
        // Allow up to 10 minutes for iOS batched background delivery while screen is locked
        if wallMs - nowMs > 600_000 { return }

        let dateStr = DailyDateHelper.formatYmd(timestampMs: nowMs)
        let rawSpeed = location.speed >= 0 ? Float(location.speed) : 0
        let rawBearing = location.course >= 0 ? Float(location.course) : -1
        let cadence = freshStepCadence(nowMs: nowMs)

        // 1. Update stationary / moving state WITHOUT throttling CoreLocation distanceFilter
        let anchorThreshold = max(14.0, min(hAcc * 0.9, 24.0))
        if let anchorLat = stationaryAnchorLat, let anchorLng = stationaryAnchorLng {
            let anchorDist = GeoMath.distanceMeters(lat1: anchorLat, lng1: anchorLng, lat2: lat, lng2: lng)
            let looksStill = (anchorDist <= anchorThreshold && rawSpeed < 0.7 && cadence < 28.0)
                || (isReliableMotionStationary(nowMs: nowMs) && anchorDist <= max(28.0, hAcc * 1.4) && rawSpeed < 1.0)
            if looksStill {
                if !isStationaryMode && (nowMs - stationarySinceMs) >= 30_000 {
                    isStationaryMode = true
                    updateDepartureGeofence(lat: anchorLat, lng: anchorLng, force: false)
                }
            } else if hAcc <= 25.0 || anchorDist >= max(25.0, hAcc * 1.35) {
                stationaryAnchorLat = lat
                stationaryAnchorLng = lng
                stationarySinceMs = nowMs
                isStationaryMode = false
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

        // 3. Persist track point when accuracy <= 35m (or <= 45m while actively moving on GPS warmup)
        let canPersist = (hAcc <= 35.0) || (hAcc <= 45.0 && (rawSpeed >= 1.2 || cadence >= 28.0))
        if canPersist {
            persistTrackPointIfNeeded(
                date: dateStr,
                lat: lat,
                lng: lng,
                accuracy: Float(hAcc),
                speed: rawSpeed,
                bearing: rawBearing,
                altitude: extractReliableAltitude(location),
                timestampMs: nowMs,
                cadence: cadence
            )
            persistLastAnchor(lat: lat, lng: lng, timestampMs: nowMs)
            updateDepartureGeofence(lat: lat, lng: lng, force: false)
        }

        // 4. Process stay point detection continuously (even indoors with 35-55m accuracy)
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
        timestampMs: Int64,
        cadence: Float
    ) {
        guard let repo = repository else { return }

        let intervalMs = Int64(min(max(currentSettings.recordingIntervalSeconds, 1), 15)) * 1000
        var shouldSave = false
        var effectiveSpeed = speed

        if let prev = lastSavedPoint, prev.date == date {
            let dtMs = timestampMs - prev.timestamp
            // Enforce monotonic timestamps and minimum 1s floor
            if dtMs < 1000 { return }

            let dist = GeoMath.distanceMeters(lat1: prev.latitude, lng1: prev.longitude, lat2: lat, lng2: lng)
            let calcSpeed = Float(dist / (Double(dtMs) / 1000.0))

            // 1. Impossible GPS teleport guard
            if dist > 150.0 && calcSpeed > 80.0 {
                return
            }
            // 2. Poor-accuracy spike guard (indoor Wi-Fi jump)
            if accuracy > 20.0 && dist > 45.0 && calcSpeed > 22.0 && speed < 3.0 {
                return
            }

            if effectiveSpeed < 0.3 && dtMs >= 1000 {
                effectiveSpeed = calcSpeed
            }

            // 3. Anti-indoor-spiderweb guard: if phone is stationary, ignore drift inside uncertainty circle
            let motionStill = isReliableMotionStationary(nowMs: timestampMs)
            if isStationaryMode || motionStill {
                let breakoutDist = max(22.0, Double(accuracy) * 1.35)
                let clearOutdoorMove = (accuracy <= 18.0 && speed >= 1.2 && dist >= 6.0)
                    || (accuracy <= 25.0 && speed >= 1.5 && dist >= 8.0)
                    || (cadence >= 30.0 && accuracy <= 22.0 && dist >= 4.0)
                    || (accuracy <= 22.0 && dist >= breakoutDist)
                    || (dist >= max(40.0, Double(accuracy) * 1.5))
                if clearOutdoorMove {
                    isStationaryMode = false
                    isMotionStationary = false
                    stationaryAnchorLat = lat
                    stationaryAnchorLng = lng
                    stationarySinceMs = timestampMs
                    shouldSave = true
                } else {
                    return
                }
            } else {
                // 4. Moving mode: honor user-selected 2s / 3s / 5s interval + sharp turn capture
                // Require displacement >= 1.8m (and outside micro-jitter when accuracy is mediocre)
                let jitterFloor = accuracy > 16.0 ? max(3.0, Double(accuracy) * 0.45) : 1.8
                let isSharpTurn: Bool
                if bearing >= 0, let prevBearing = lastSavedBearing, accuracy <= 20.0 {
                    isSharpTurn = GeoMath.angleDiffDegrees(bearing, prevBearing) >= 15.0 && dist >= max(2.0, jitterFloor)
                } else {
                    isSharpTurn = false
                }

                if dtMs >= intervalMs && dist >= jitterFloor {
                    shouldSave = true
                } else if isSharpTurn {
                    shouldSave = true
                } else if dtMs >= max(intervalMs, 3000) && dist >= max(jitterFloor, 4.0) {
                    shouldSave = true
                }
            }
        } else {
            // First point of the day: accept normal GPS warmup fixes and seed departure origin if woken by geofence
            shouldSave = (accuracy <= 35.0) || (accuracy <= 45.0 && (speed >= 1.2 || cadence >= 28.0))
            if shouldSave, let anchor = loadPersistedAnchor() {
                let anchorAgeMs = timestampMs - anchor.ts
                let distFromAnchor = GeoMath.distanceMeters(
                    lat1: anchor.lat, lng1: anchor.lng,
                    lat2: lat, lng2: lng
                )
                if anchorAgeMs >= 0 && anchorAgeMs <= 86_400_000 && distFromAnchor >= 40.0 && distFromAnchor <= 500.0 {
                    let targetDate = Date(timeIntervalSince1970: Double(timestampMs) / 1000.0)
                    let startOfDayMs = Int64(Calendar.current.startOfDay(for: targetDate).timeIntervalSince1970 * 1000)
                    let estTravelSec = min(max(Int64(distFromAnchor / 3.0), 15), 120)
                    let seedTs = max(startOfDayMs, timestampMs - estTravelSec * 1000)
                    if seedTs <= timestampMs - 5_000 {
                        let seedPoint = TrackPointSnapshot(
                            date: date,
                            latitude: anchor.lat,
                            longitude: anchor.lng,
                            accuracy: accuracy,
                            speed: max(0.5, effectiveSpeed),
                            bearing: max(0, bearing),
                            timestamp: seedTs,
                            provider: "anchor",
                            activityType: ActivityClassifier.classifySample(speedMps: effectiveSpeed, cadenceSpm: cadence).code,
                            stepCadenceSpm: cadence,
                            altitude: altitude
                        )
                        repo.insertTrackPoint(seedPoint)
                        lastSavedPoint = seedPoint
                    }
                }
            }
        }

        guard shouldSave else { return }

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
        // Sort batched lock-screen fixes chronologically so trajectories never jump backwards
        let ordered = locations.sorted { $0.timestamp < $1.timestamp }
        Task { @MainActor [weak self] in
            guard let self else { return }
            for loc in ordered {
                self.handleIncomingLocation(loc)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        let regionId = region.identifier
        Task { @MainActor [weak self] in
            self?.handleBackgroundWakeupTrigger(source: "exit:\(regionId)")
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        let isDeparture = (visit.departureDate != .distantFuture)
        Task { @MainActor [weak self] in
            if isDeparture {
                self?.handleBackgroundWakeupTrigger(source: "visit_departure")
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {
        // Ignore transient region monitoring errors; continuous updates & SLC remain active.
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Ignore transient kCLErrorLocationUnknown; CoreLocation retries automatically.
    }
}
