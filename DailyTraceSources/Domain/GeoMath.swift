import Foundation

struct GeoPoint: Equatable, Hashable, Sendable {
    let lat: Double
    let lng: Double
}

struct TrackSnapPoint: Equatable, Sendable {
    let latitude: Double
    let longitude: Double
    let segmentIndex: Int
    let edgeIndex: Int
    let edgeFraction: Double
    let cumulativeDistanceMeters: Double
    let timestampMs: Int64
    let altitudeMeters: Double?
}

struct TrackMeasurement: Equatable, Sendable {
    let distanceMeters: Double
    let durationMs: Int64
    let isAlongTrack: Bool
    let highlightedPoints: [GeoPoint]
}

enum GeoMath {
    private static let earthRadiusMeters: Double = 6_371_000.0

    static func distanceMeters(lat1: Double, lng1: Double, lat2: Double, lng2: Double) -> Double {
        let dLat = (lat2 - lat1) * .pi / 180.0
        let dLng = (lng2 - lng1) * .pi / 180.0
        let rLat1 = lat1 * .pi / 180.0
        let rLat2 = lat2 * .pi / 180.0
        let sinLat = sin(dLat / 2.0)
        let sinLng = sin(dLng / 2.0)
        let a = sinLat * sinLat + cos(rLat1) * cos(rLat2) * sinLng * sinLng
        let c = 2.0 * atan2(sqrt(max(0.0, a)), sqrt(max(0.0, 1.0 - a)))
        return earthRadiusMeters * c
    }

    static func angleDiffDegrees(_ a: Float, _ b: Float) -> Float {
        let raw = abs(a - b).truncatingRemainder(dividingBy: 360.0)
        return raw > 180.0 ? (360.0 - raw) : raw
    }

    static func splitIntoSegments(_ points: [TrackPointSnapshot]) -> [[TrackPointSnapshot]] {
        guard !points.isEmpty else { return [] }
        let sorted = points.sorted { $0.timestamp < $1.timestamp }
        var segments: [[TrackPointSnapshot]] = []
        var current: [TrackPointSnapshot] = [sorted[0]]

        for i in 1..<sorted.count {
            let prev = sorted[i - 1]
            let curr = sorted[i]
            let dtMs = max(0, curr.timestamp - prev.timestamp)
            let dist = distanceMeters(
                lat1: prev.latitude, lng1: prev.longitude,
                lat2: curr.latitude, lng2: curr.longitude
            )
            let speedMps = dtMs > 0 ? dist / (Double(dtMs) / 1000.0) : 0.0

            let isGap = (dtMs > 900_000 && dist > 250.0)
                || (dist > 2000.0)
                || (dist > 150.0 && speedMps > 89.0)

            if isGap {
                if !current.isEmpty {
                    segments.append(current)
                }
                current = [curr]
            } else {
                current.append(curr)
            }
        }
        if !current.isEmpty {
            segments.append(current)
        }
        return segments
    }

    static func totalDistanceMeters(_ points: [TrackPointSnapshot]) -> Double {
        let segments = splitIntoSegments(points)
        var total = 0.0
        for seg in segments where seg.count >= 2 {
            for i in 1..<seg.count {
                let d = distanceMeters(
                    lat1: seg[i - 1].latitude, lng1: seg[i - 1].longitude,
                    lat2: seg[i].latitude, lng2: seg[i].longitude
                )
                if d >= 2.0 {
                    total += d
                }
            }
        }
        return total
    }

    static func activeSpanMs(_ points: [TrackPointSnapshot]) -> Int64 {
        guard points.count >= 2 else { return 0 }
        var minTs = Int64.max
        var maxTs = Int64.min
        for p in points {
            if p.timestamp < minTs { minTs = p.timestamp }
            if p.timestamp > maxTs { maxTs = p.timestamp }
        }
        return max(0, maxTs - minTs)
    }

    static func smoothSegmentForDisplay(
        _ points: [GeoPoint],
        minStepMeters: Double = 1.2,
        dpEpsilonMeters: Double = 0.8
    ) -> [GeoPoint] {
        guard points.count >= 3 else { return points }

        // 1. Min-step filter (tight 1.2m threshold to preserve road curves)
        var filtered: [GeoPoint] = [points[0]]
        for i in 1..<(points.count - 1) {
            let last = filtered[filtered.count - 1]
            let d = distanceMeters(lat1: last.lat, lng1: last.lng, lat2: points[i].lat, lng2: points[i].lng)
            if d >= minStepMeters {
                filtered.append(points[i])
            }
        }
        filtered.append(points[points.count - 1])
        guard filtered.count >= 3 else { return filtered }

        // 2. Gentle 1-pass (0.15, 0.70, 0.15) smoothing only on closely spaced points (never cuts corners across gaps)
        var smoothed = filtered
        for i in 1..<(filtered.count - 1) {
            let p0 = filtered[i - 1]
            let p1 = filtered[i]
            let p2 = filtered[i + 1]
            let d1 = distanceMeters(lat1: p0.lat, lng1: p0.lng, lat2: p1.lat, lng2: p1.lng)
            let d2 = distanceMeters(lat1: p1.lat, lng1: p1.lng, lat2: p2.lat, lng2: p2.lng)
            if d1 <= 25.0 && d2 <= 25.0 {
                smoothed[i] = GeoPoint(
                    lat: 0.15 * p0.lat + 0.70 * p1.lat + 0.15 * p2.lat,
                    lng: 0.15 * p0.lng + 0.70 * p1.lng + 0.15 * p2.lng
                )
            }
        }

        // 3. Light Douglas-Peucker simplification (0.8m preserves exact turns)
        return douglasPeucker(smoothed, epsilonMeters: dpEpsilonMeters)
    }

    private static func douglasPeucker(
        _ points: [GeoPoint],
        epsilonMeters: Double
    ) -> [GeoPoint] {
        guard points.count >= 3 else { return points }

        var keep = Array(repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true

        var stack: [(Int, Int)] = [(0, points.count - 1)]
        while let (start, end) = stack.popLast() {
            if end <= start + 1 { continue }
            var maxDist = 0.0
            var splitIdx = start
            let a = points[start]
            let b = points[end]
            for i in (start + 1)..<end {
                let d = perpendicularDistanceMeters(point: points[i], lineStart: a, lineEnd: b)
                if d > maxDist {
                    maxDist = d
                    splitIdx = i
                }
            }
            if maxDist > epsilonMeters {
                keep[splitIdx] = true
                stack.append((start, splitIdx))
                stack.append((splitIdx, end))
            }
        }

        var result: [GeoPoint] = []
        result.reserveCapacity(points.count)
        for i in 0..<points.count where keep[i] {
            result.append(points[i])
        }
        return result
    }

    private static func perpendicularDistanceMeters(
        point p: GeoPoint,
        lineStart a: GeoPoint,
        lineEnd b: GeoPoint
    ) -> Double {
        let midLatRad = ((a.lat + b.lat) * 0.5) * .pi / 180.0
        let metersPerDegLng = 111_320.0 * cos(midLatRad)
        let metersPerDegLat = 111_132.0

        let abX = (b.lng - a.lng) * metersPerDegLng
        let abY = (b.lat - a.lat) * metersPerDegLat
        let apX = (p.lng - a.lng) * metersPerDegLng
        let apY = (p.lat - a.lat) * metersPerDegLat

        let abLenSq = abX * abX + abY * abY
        if abLenSq < 1e-6 {
            return hypot(apX, apY)
        }
        let t = min(max((apX * abX + apY * abY) / abLenSq, 0.0), 1.0)
        let projX = abX * t
        let projY = abY * t
        return hypot(apX - projX, apY - projY)
    }

    // MARK: - Track Snapping & Ruler Measurement (Exact v2.9.0 Planar Projection)

    static func snapPointToTrack(
        tapLat: Double,
        tapLng: Double,
        segments: [[TrackPointSnapshot]]
    ) -> TrackSnapPoint? {
        var bestSnap: TrackSnapPoint? = nil
        var bestDist = Double.greatestFiniteMagnitude
        var runningCumulative = 0.0

        for (segIdx, seg) in segments.enumerated() {
            guard !seg.isEmpty else { continue }
            if seg.count == 1 {
                let p = seg[0]
                let d = distanceMeters(lat1: tapLat, lng1: tapLng, lat2: p.latitude, lng2: p.longitude)
                if d < bestDist {
                    bestDist = d
                    bestSnap = TrackSnapPoint(
                        latitude: p.latitude,
                        longitude: p.longitude,
                        segmentIndex: segIdx,
                        edgeIndex: 0,
                        edgeFraction: 0.0,
                        cumulativeDistanceMeters: runningCumulative,
                        timestampMs: p.timestamp,
                        altitudeMeters: p.altitude
                    )
                }
                continue
            }

            var segCum = runningCumulative
            for edgeIdx in 0..<(seg.count - 1) {
                let a = seg[edgeIdx]
                let b = seg[edgeIdx + 1]
                let edgeLen = distanceMeters(lat1: a.latitude, lng1: a.longitude, lat2: b.latitude, lng2: b.longitude)

                let midLatRad = ((a.latitude + b.latitude) * 0.5) * .pi / 180.0
                let mPerLng = 111_320.0 * cos(midLatRad)
                let mPerLat = 111_132.0

                let abX = (b.longitude - a.longitude) * mPerLng
                let abY = (b.latitude - a.latitude) * mPerLat
                let apX = (tapLng - a.longitude) * mPerLng
                let apY = (tapLat - a.latitude) * mPerLat

                let abLenSq = abX * abX + abY * abY
                let frac: Double
                if abLenSq < 1e-6 {
                    frac = 0.0
                } else {
                    frac = min(max((apX * abX + apY * abY) / abLenSq, 0.0), 1.0)
                }

                let projLat = a.latitude + (b.latitude - a.latitude) * frac
                let projLng = a.longitude + (b.longitude - a.longitude) * frac
                let distToTap = distanceMeters(lat1: tapLat, lng1: tapLng, lat2: projLat, lng2: projLng)

                if distToTap < bestDist {
                    bestDist = distToTap
                    let interpTs = a.timestamp + Int64(Double(b.timestamp - a.timestamp) * frac)
                    let interpAlt = interpolateAltitude(seg: seg, edgeIdx: edgeIdx, frac: frac)
                    bestSnap = TrackSnapPoint(
                        latitude: projLat,
                        longitude: projLng,
                        segmentIndex: segIdx,
                        edgeIndex: edgeIdx,
                        edgeFraction: frac,
                        cumulativeDistanceMeters: segCum + edgeLen * frac,
                        timestampMs: interpTs,
                        altitudeMeters: interpAlt
                    )
                }

                segCum += edgeLen
            }
            runningCumulative = segCum
        }

        return bestSnap
    }

    private static func interpolateAltitude(seg: [TrackPointSnapshot], edgeIdx: Int, frac: Double) -> Double? {
        let a = seg[edgeIdx]
        let b = seg[edgeIdx + 1]
        if let altA = a.altitude, let altB = b.altitude {
            return altA + (altB - altA) * frac
        }
        if let altA = a.altitude { return altA }
        if let altB = b.altitude { return altB }

        // Search +/- 1..2 neighbors as in v2.9.0
        for offset in 1...2 {
            let leftIdx = edgeIdx - offset
            if leftIdx >= 0, let alt = seg[leftIdx].altitude { return alt }
            let rightIdx = edgeIdx + 1 + offset
            if rightIdx < seg.count, let alt = seg[rightIdx].altitude { return alt }
        }
        return nil
    }

    static func measureAlongTrack(
        pointA: TrackSnapPoint,
        pointB: TrackSnapPoint,
        segments: [[TrackPointSnapshot]]
    ) -> TrackMeasurement {
        // Free map points (negative segmentIndex) or empty segments -> straight line
        if pointA.segmentIndex < 0 || pointB.segmentIndex < 0 || segments.isEmpty {
            let straight = distanceMeters(
                lat1: pointA.latitude, lng1: pointA.longitude,
                lat2: pointB.latitude, lng2: pointB.longitude
            )
            return TrackMeasurement(
                distanceMeters: straight,
                durationMs: abs(pointB.timestampMs - pointA.timestampMs),
                isAlongTrack: false,
                highlightedPoints: [
                    GeoPoint(lat: pointA.latitude, lng: pointA.longitude),
                    GeoPoint(lat: pointB.latitude, lng: pointB.longitude)
                ]
            )
        }

        let ordered: (TrackSnapPoint, TrackSnapPoint)
        if pointA.segmentIndex < pointB.segmentIndex ||
           (pointA.segmentIndex == pointB.segmentIndex &&
            (pointA.edgeIndex < pointB.edgeIndex ||
             (pointA.edgeIndex == pointB.edgeIndex && pointA.edgeFraction <= pointB.edgeFraction))) {
            ordered = (pointA, pointB)
        } else {
            ordered = (pointB, pointA)
        }

        let start = ordered.0
        let end = ordered.1

        // Only trace continuously along the same segment; across disjoint gap segments use straight line
        guard start.segmentIndex == end.segmentIndex,
              start.segmentIndex >= 0,
              start.segmentIndex < segments.count else {
            let dist = abs(end.cumulativeDistanceMeters - start.cumulativeDistanceMeters)
            return TrackMeasurement(
                distanceMeters: dist,
                durationMs: abs(end.timestampMs - start.timestampMs),
                isAlongTrack: true,
                highlightedPoints: [
                    GeoPoint(lat: start.latitude, lng: start.longitude),
                    GeoPoint(lat: end.latitude, lng: end.longitude)
                ]
            )
        }

        let seg = segments[start.segmentIndex]
        var highlighted: [GeoPoint] = [GeoPoint(lat: start.latitude, lng: start.longitude)]
        if start.edgeIndex < end.edgeIndex {
            let firstVertex = start.edgeIndex + 1
            let lastVertex = min(end.edgeIndex, seg.count - 1)
            if firstVertex <= lastVertex {
                for idx in firstVertex...lastVertex {
                    highlighted.append(GeoPoint(lat: seg[idx].latitude, lng: seg[idx].longitude))
                }
            }
        }
        highlighted.append(GeoPoint(lat: end.latitude, lng: end.longitude))

        var alongDist = 0.0
        for i in 1..<highlighted.count {
            alongDist += distanceMeters(
                lat1: highlighted[i - 1].lat, lng1: highlighted[i - 1].lng,
                lat2: highlighted[i].lat, lng2: highlighted[i].lng
            )
        }

        return TrackMeasurement(
            distanceMeters: alongDist,
            durationMs: abs(end.timestampMs - start.timestampMs),
            isAlongTrack: true,
            highlightedPoints: highlighted
        )
    }
}
