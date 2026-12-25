import Foundation
import SwiftData

@MainActor
final class TraceRepository {
    let modelContext: ModelContext
    var onDataDidChange: (() -> Void)?
    private var cachedRecordedDates: Set<String>? = nil

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    private func saveAndNotify() {
        do {
            try modelContext.save()
        } catch {
            // Keep running cleanly; SwiftData logs diagnostic errors internally.
        }
        onDataDidChange?()
    }

    // MARK: - Track Points

    func fetchTrackPoints(forDate date: String) -> [TrackPointSnapshot] {
        let targetDate = date
        let descriptor = FetchDescriptor<TrackPointEntity>(
            predicate: #Predicate<TrackPointEntity> { $0.date == targetDate },
            sortBy: [SortDescriptor(\.timestamp, order: .forward)]
        )
        let rows = (try? modelContext.fetch(descriptor)) ?? []
        return rows.map(TrackPointSnapshot.init(entity:))
    }

    func fetchAllTrackPoints() -> [TrackPointSnapshot] {
        let descriptor = FetchDescriptor<TrackPointEntity>(
            sortBy: [SortDescriptor(\.timestamp, order: .forward)]
        )
        let rows = (try? modelContext.fetch(descriptor)) ?? []
        return rows.map(TrackPointSnapshot.init(entity:))
    }

    func fetchLastTrackPoint(forDate date: String) -> TrackPointSnapshot? {
        let targetDate = date
        var descriptor = FetchDescriptor<TrackPointEntity>(
            predicate: #Predicate<TrackPointEntity> { $0.date == targetDate },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return (try? modelContext.fetch(descriptor))?.first.map(TrackPointSnapshot.init(entity:))
    }

    func insertTrackPoint(_ snapshot: TrackPointSnapshot) {
        let entity = TrackPointEntity(
            date: snapshot.date,
            latitude: snapshot.latitude,
            longitude: snapshot.longitude,
            accuracy: snapshot.accuracy,
            speed: snapshot.speed,
            bearing: snapshot.bearing,
            timestamp: snapshot.timestamp,
            provider: snapshot.provider,
            activityType: snapshot.activityType,
            stepCadenceSpm: snapshot.stepCadenceSpm,
            altitude: snapshot.altitude
        )
        modelContext.insert(entity)
        cachedRecordedDates?.insert(snapshot.date)
        saveAndNotify()
    }

    // MARK: - Stay Points

    func fetchStayPoints(forDate date: String) -> [StayPointSnapshot] {
        let targetDate = date
        let descriptor = FetchDescriptor<StayPointEntity>(
            predicate: #Predicate<StayPointEntity> { $0.date == targetDate },
            sortBy: [SortDescriptor(\.startTime, order: .forward)]
        )
        let rows = (try? modelContext.fetch(descriptor)) ?? []
        return rows.map(StayPointSnapshot.init(entity:))
    }

    func fetchAllStayPoints() -> [StayPointSnapshot] {
        let descriptor = FetchDescriptor<StayPointEntity>(
            sortBy: [SortDescriptor(\.startTime, order: .forward)]
        )
        let rows = (try? modelContext.fetch(descriptor)) ?? []
        return rows.map(StayPointSnapshot.init(entity:))
    }

    func fetchLatestStayPoint(forDate date: String) -> StayPointSnapshot? {
        let targetDate = date
        var descriptor = FetchDescriptor<StayPointEntity>(
            predicate: #Predicate<StayPointEntity> { $0.date == targetDate },
            sortBy: [SortDescriptor(\.endTime, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return (try? modelContext.fetch(descriptor))?.first.map(StayPointSnapshot.init(entity:))
    }

    @discardableResult
    func insertStayPoint(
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
    ) -> StayPointSnapshot {
        let matchedPlace = findMatchingSavedPlace(lat: centerLat, lng: centerLng)
        let finalCustomName = customName ?? matchedPlace?.name
        let finalNote = note ?? matchedPlace?.note

        let entity = StayPointEntity(
            recordId: DailyTraceIdGenerator.nextId(),
            date: date,
            centerLat: centerLat,
            centerLng: centerLng,
            startTime: startTime,
            endTime: endTime,
            durationMs: durationMs,
            autoName: autoName,
            autoAddress: autoAddress,
            customName: finalCustomName,
            note: finalNote,
            geocodeResolved: geocodeResolved
        )
        modelContext.insert(entity)
        cachedRecordedDates?.insert(date)
        saveAndNotify()
        return StayPointSnapshot(entity: entity)
    }

    func updateStayTiming(
        recordId: Int64,
        centerLat: Double,
        centerLng: Double,
        endTime: Int64,
        durationMs: Int64
    ) {
        let targetId = recordId
        var descriptor = FetchDescriptor<StayPointEntity>(
            predicate: #Predicate<StayPointEntity> { $0.recordId == targetId }
        )
        descriptor.fetchLimit = 1
        guard let entity = (try? modelContext.fetch(descriptor))?.first else { return }
        entity.centerLat = centerLat
        entity.centerLng = centerLng
        entity.endTime = endTime
        entity.durationMs = durationMs
        saveAndNotify()
    }

    func updateStayAutoPlace(
        recordId: Int64,
        autoName: String,
        autoAddress: String,
        geocodeResolved: Bool
    ) {
        let targetId = recordId
        var descriptor = FetchDescriptor<StayPointEntity>(
            predicate: #Predicate<StayPointEntity> { $0.recordId == targetId }
        )
        descriptor.fetchLimit = 1
        guard let entity = (try? modelContext.fetch(descriptor))?.first else { return }
        entity.autoName = autoName
        entity.autoAddress = autoAddress
        entity.geocodeResolved = geocodeResolved
        saveAndNotify()
    }

    func updateStayCustomInfo(
        recordId: Int64,
        customName: String?,
        note: String?
    ) {
        let targetId = recordId
        var descriptor = FetchDescriptor<StayPointEntity>(
            predicate: #Predicate<StayPointEntity> { $0.recordId == targetId }
        )
        descriptor.fetchLimit = 1
        guard let entity = (try? modelContext.fetch(descriptor))?.first else { return }
        let trimmedName = customName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        entity.customName = (trimmedName?.isEmpty == false) ? trimmedName : nil
        entity.note = (trimmedNote?.isEmpty == false) ? trimmedNote : nil
        saveAndNotify()
    }

    // MARK: - Saved Places

    func fetchSavedPlaces() -> [SavedPlaceSnapshot] {
        let descriptor = FetchDescriptor<SavedPlaceEntity>(
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        let rows = (try? modelContext.fetch(descriptor)) ?? []
        return rows.map(SavedPlaceSnapshot.init(entity:))
    }

    func findMatchingSavedPlace(lat: Double, lng: Double) -> SavedPlaceSnapshot? {
        let places = fetchSavedPlaces()
        var best: SavedPlaceSnapshot? = nil
        var bestDist = Double.greatestFiniteMagnitude
        for place in places {
            let d = GeoMath.distanceMeters(lat1: lat, lng1: lng, lat2: place.latitude, lng2: place.longitude)
            if d <= Double(max(place.radiusMeters, 30)) && d < bestDist {
                bestDist = d
                best = place
            }
        }
        return best
    }

    func upsertSavedPlace(
        name: String,
        latitude: Double,
        longitude: Double,
        radiusMeters: Int,
        note: String?
    ) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let descriptor = FetchDescriptor<SavedPlaceEntity>()
        let all = (try? modelContext.fetch(descriptor)) ?? []

        if let existing = all.first(where: {
            $0.name == trimmed ||
            GeoMath.distanceMeters(lat1: $0.latitude, lng1: $0.longitude, lat2: latitude, lng2: longitude) <= 35.0
        }) {
            existing.name = trimmed
            existing.latitude = latitude
            existing.longitude = longitude
            existing.radiusMeters = max(radiusMeters, 45)
            existing.note = (note?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? note : nil
        } else {
            let entity = SavedPlaceEntity(
                recordId: DailyTraceIdGenerator.nextId(),
                name: trimmed,
                latitude: latitude,
                longitude: longitude,
                radiusMeters: max(radiusMeters, 45),
                note: (note?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? note : nil
            )
            modelContext.insert(entity)
        }
        saveAndNotify()
    }

    func deleteSavedPlace(recordId: Int64) {
        let targetId = recordId
        let descriptor = FetchDescriptor<SavedPlaceEntity>(
            predicate: #Predicate<SavedPlaceEntity> { $0.recordId == targetId }
        )
        let rows = (try? modelContext.fetch(descriptor)) ?? []
        for row in rows {
            modelContext.delete(row)
        }
        saveAndNotify()
    }

    // MARK: - Daily Steps

    func fetchDailySteps(forDate date: String) -> Int {
        let targetDate = date
        var descriptor = FetchDescriptor<DailyStepEntity>(
            predicate: #Predicate<DailyStepEntity> { $0.date == targetDate }
        )
        descriptor.fetchLimit = 1
        return (try? modelContext.fetch(descriptor))?.first?.steps ?? 0
    }

    func upsertDailySteps(date: String, steps: Int) {
        let safeSteps = max(0, steps)
        let targetDate = date
        var descriptor = FetchDescriptor<DailyStepEntity>(
            predicate: #Predicate<DailyStepEntity> { $0.date == targetDate }
        )
        descriptor.fetchLimit = 1
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

        if let existing = (try? modelContext.fetch(descriptor))?.first {
            if safeSteps > existing.steps {
                existing.steps = safeSteps
                existing.updatedAt = nowMs
                saveAndNotify()
            }
        } else if safeSteps > 0 {
            let entity = DailyStepEntity(date: date, steps: safeSteps, updatedAt: nowMs)
            modelContext.insert(entity)
            saveAndNotify()
        }
    }

    // MARK: - Recorded Dates & Bulk Operations

    func fetchRecordedDates() -> [String] {
        if let cached = cachedRecordedDates {
            return cached.sorted(by: >)
        }
        var dates = Set<String>()
        if let pts = try? modelContext.fetch(FetchDescriptor<TrackPointEntity>()) {
            for p in pts { dates.insert(p.date) }
        }
        if let stays = try? modelContext.fetch(FetchDescriptor<StayPointEntity>()) {
            for s in stays { dates.insert(s.date) }
        }
        cachedRecordedDates = dates
        return dates.sorted(by: >)
    }

    func deleteDayData(date: String) {
        let targetDate = date
        let ptDesc = FetchDescriptor<TrackPointEntity>(
            predicate: #Predicate<TrackPointEntity> { $0.date == targetDate }
        )
        if let pts = try? modelContext.fetch(ptDesc) {
            for p in pts { modelContext.delete(p) }
        }

        let stayDesc = FetchDescriptor<StayPointEntity>(
            predicate: #Predicate<StayPointEntity> { $0.date == targetDate }
        )
        if let stays = try? modelContext.fetch(stayDesc) {
            for s in stays { modelContext.delete(s) }
        }

        let stepDesc = FetchDescriptor<DailyStepEntity>(
            predicate: #Predicate<DailyStepEntity> { $0.date == targetDate }
        )
        if let steps = try? modelContext.fetch(stepDesc) {
            for st in steps { modelContext.delete(st) }
        }

        cachedRecordedDates = nil
        saveAndNotify()
    }

    func clearAllData() {
        if let pts = try? modelContext.fetch(FetchDescriptor<TrackPointEntity>()) {
            for p in pts { modelContext.delete(p) }
        }
        if let stays = try? modelContext.fetch(FetchDescriptor<StayPointEntity>()) {
            for s in stays { modelContext.delete(s) }
        }
        if let places = try? modelContext.fetch(FetchDescriptor<SavedPlaceEntity>()) {
            for pl in places { modelContext.delete(pl) }
        }
        if let steps = try? modelContext.fetch(FetchDescriptor<DailyStepEntity>()) {
            for st in steps { modelContext.delete(st) }
        }
        cachedRecordedDates = nil
        saveAndNotify()
    }

    // MARK: - Backup Import (Merge & Replace — Exact Android v2.9.0 Semantics)

    func importBackup(
        trackPoints: [TrackPointSnapshot],
        stayPoints: [StayPointSnapshot],
        savedPlaces: [SavedPlaceSnapshot],
        replaceExisting: Bool
    ) -> (importedPoints: Int, importedStays: Int) {
        if replaceExisting {
            if let pts = try? modelContext.fetch(FetchDescriptor<TrackPointEntity>()) {
                for p in pts { modelContext.delete(p) }
            }
            if let stays = try? modelContext.fetch(FetchDescriptor<StayPointEntity>()) {
                for s in stays { modelContext.delete(s) }
            }
            if let places = try? modelContext.fetch(FetchDescriptor<SavedPlaceEntity>()) {
                for pl in places { modelContext.delete(pl) }
            }
        }

        var existingPointTimestamps = Set<Int64>()
        var existingStayKeys = Set<String>()
        var existingPlaceNames = Set<String>()

        if !replaceExisting {
            if let pts = try? modelContext.fetch(FetchDescriptor<TrackPointEntity>()) {
                for p in pts { existingPointTimestamps.insert(p.timestamp) }
            }
            if let stays = try? modelContext.fetch(FetchDescriptor<StayPointEntity>()) {
                for s in stays { existingStayKeys.insert("\(s.date)_\(s.startTime)") }
            }
            if let places = try? modelContext.fetch(FetchDescriptor<SavedPlaceEntity>()) {
                for pl in places { existingPlaceNames.insert(pl.name) }
            }
        }

        var insertedPoints = 0
        for pt in trackPoints {
            if !replaceExisting && existingPointTimestamps.contains(pt.timestamp) {
                continue
            }
            existingPointTimestamps.insert(pt.timestamp)
            modelContext.insert(TrackPointEntity(
                date: pt.date,
                latitude: pt.latitude,
                longitude: pt.longitude,
                accuracy: pt.accuracy,
                speed: pt.speed,
                bearing: pt.bearing,
                timestamp: pt.timestamp,
                provider: pt.provider,
                activityType: pt.activityType,
                stepCadenceSpm: pt.stepCadenceSpm,
                altitude: pt.altitude
            ))
            insertedPoints += 1
        }

        var insertedStays = 0
        for st in stayPoints {
            let key = "\(st.date)_\(st.startTime)"
            if !replaceExisting && existingStayKeys.contains(key) {
                continue
            }
            existingStayKeys.insert(key)
            modelContext.insert(StayPointEntity(
                recordId: DailyTraceIdGenerator.nextId(),
                date: st.date,
                centerLat: st.centerLat,
                centerLng: st.centerLng,
                startTime: st.startTime,
                endTime: st.endTime,
                durationMs: st.durationMs,
                autoName: st.autoName,
                autoAddress: st.autoAddress,
                customName: st.customName,
                note: st.note,
                geocodeResolved: st.geocodeResolved
            ))
            insertedStays += 1
        }

        for pl in savedPlaces {
            if !replaceExisting && existingPlaceNames.contains(pl.name) {
                continue
            }
            existingPlaceNames.insert(pl.name)
            modelContext.insert(SavedPlaceEntity(
                recordId: DailyTraceIdGenerator.nextId(),
                name: pl.name,
                latitude: pl.latitude,
                longitude: pl.longitude,
                radiusMeters: pl.radiusMeters,
                note: pl.note,
                createdAt: pl.createdAt
            ))
        }

        cachedRecordedDates = nil
        saveAndNotify()
        return (insertedPoints, insertedStays)
    }
}
