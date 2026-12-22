import Foundation

enum StayEvent: Sendable {
    case stayCreated(date: String, centerLat: Double, centerLng: Double, startTime: Int64, endTime: Int64, durationMs: Int64)
    case stayUpdated(recordId: Int64, centerLat: Double, centerLng: Double, endTime: Int64, durationMs: Int64)
    case stayEnded(recordId: Int64, centerLat: Double, centerLng: Double, endTime: Int64, durationMs: Int64)
}

final class StayPointDetector {
    var minDurationMs: Int64
    var baseRadiusMeters: Double
    let exitGraceMs: Int64

    private var candidateDate: String?
    private var centroidLat: Double = 0
    private var centroidLng: Double = 0
    private var sampleCount: Int = 0
    private var startTimeMs: Int64 = 0
    private var lastInsideTimeMs: Int64 = 0
    private var firstOutsideTimeMs: Int64? = nil
    private var activeStayRecordId: Int64? = nil

    init(
        minDurationMinutes: Int = 10,
        baseRadiusMeters: Int = 45,
        exitGraceMs: Int64 = 90_000
    ) {
        self.minDurationMs = Int64(min(max(minDurationMinutes, 5), 60)) * 60_000
        self.baseRadiusMeters = Double(min(max(baseRadiusMeters, 25), 120))
        self.exitGraceMs = exitGraceMs
    }

    func updateThresholds(minDurationMinutes: Int, baseRadiusMeters: Int) {
        self.minDurationMs = Int64(min(max(minDurationMinutes, 5), 60)) * 60_000
        self.baseRadiusMeters = Double(min(max(baseRadiusMeters, 25), 120))
    }

    func restoreOngoingStay(_ stay: StayPointSnapshot) {
        candidateDate = stay.date
        centroidLat = stay.centerLat
        centroidLng = stay.centerLng
        sampleCount = 20
        startTimeMs = stay.startTime
        lastInsideTimeMs = stay.endTime
        firstOutsideTimeMs = nil
        activeStayRecordId = stay.recordId
    }

    func attachCreatedStayRecordId(_ recordId: Int64) {
        activeStayRecordId = recordId
    }

    func process(
        date: String,
        lat: Double,
        lng: Double,
        accuracy: Float,
        timestampMs: Int64
    ) -> [StayEvent] {
        var events: [StayEvent] = []

        // First sample or midnight date rollover
        guard let curDate = candidateDate else {
            startCandidate(date: date, lat: lat, lng: lng, timestampMs: timestampMs)
            return events
        }

        if curDate != date {
            if let stayId = activeStayRecordId {
                let endTs = max(lastInsideTimeMs, startTimeMs)
                events.append(.stayEnded(
                    recordId: stayId,
                    centerLat: centroidLat,
                    centerLng: centroidLng,
                    endTime: endTs,
                    durationMs: max(0, endTs - startTimeMs)
                ))
            }
            startCandidate(date: date, lat: lat, lng: lng, timestampMs: timestampMs)
            return events
        }

        let effectiveRadius = baseRadiusMeters + min(max(Double(accuracy), 0.0), 25.0) * 0.5
        let dist = GeoMath.distanceMeters(lat1: centroidLat, lng1: centroidLng, lat2: lat, lng2: lng)

        if dist <= effectiveRadius {
            firstOutsideTimeMs = nil
            sampleCount += 1
            let weight = 1.0 / Double(min(sampleCount, 30))
            centroidLat += (lat - centroidLat) * weight
            centroidLng += (lng - centroidLng) * weight
            lastInsideTimeMs = max(lastInsideTimeMs, timestampMs)

            let duration = lastInsideTimeMs - startTimeMs
            if let stayId = activeStayRecordId {
                events.append(.stayUpdated(
                    recordId: stayId,
                    centerLat: centroidLat,
                    centerLng: centroidLng,
                    endTime: lastInsideTimeMs,
                    durationMs: duration
                ))
            } else if duration >= minDurationMs {
                events.append(.stayCreated(
                    date: curDate,
                    centerLat: centroidLat,
                    centerLng: centroidLng,
                    startTime: startTimeMs,
                    endTime: lastInsideTimeMs,
                    durationMs: duration
                ))
            }
        } else {
            let immediateExit = dist > effectiveRadius * 2.5
            let outsideElapsed: Int64
            if let firstOut = firstOutsideTimeMs {
                outsideElapsed = timestampMs - firstOut
            } else {
                firstOutsideTimeMs = timestampMs
                outsideElapsed = 0
            }

            if immediateExit || outsideElapsed >= exitGraceMs {
                if let stayId = activeStayRecordId {
                    let endTs = max(lastInsideTimeMs, startTimeMs)
                    events.append(.stayEnded(
                        recordId: stayId,
                        centerLat: centroidLat,
                        centerLng: centroidLng,
                        endTime: endTs,
                        durationMs: max(0, endTs - startTimeMs)
                    ))
                }
                startCandidate(date: date, lat: lat, lng: lng, timestampMs: timestampMs)
            }
        }

        return events
    }

    private func startCandidate(date: String, lat: Double, lng: Double, timestampMs: Int64) {
        candidateDate = date
        centroidLat = lat
        centroidLng = lng
        sampleCount = 1
        startTimeMs = timestampMs
        lastInsideTimeMs = timestampMs
        firstOutsideTimeMs = nil
        activeStayRecordId = nil
    }
}
