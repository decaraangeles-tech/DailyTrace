import Foundation
import SwiftUI

enum ActivityMode: String, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case walk = "WALK"
    case run = "RUN"
    case cycle = "CYCLE"

    var id: String { rawValue }

    var code: String { rawValue }

    var labelCn: String {
        switch self {
        case .walk: return "步行"
        case .run: return "跑步"
        case .cycle: return "骑行"
        }
    }

    func colorArgb(isDark: Bool) -> UInt32 {
        switch self {
        case .walk: return isDark ? 0xFF34D399 : 0xFF10B981
        case .run: return isDark ? 0xFFFB923C : 0xFFF97316
        case .cycle: return isDark ? 0xFF60A5FA : 0xFF2563EB
        }
    }

    func color(isDark: Bool) -> Color {
        Color(argb: colorArgb(isDark: isDark))
    }

    static func fromCode(_ code: String?) -> ActivityMode {
        switch code?.uppercased() {
        case "RUN": return .run
        case "CYCLE", "DRIVE": return .cycle
        default: return .walk
        }
    }
}

struct ActivitySegment: Equatable, Sendable {
    let mode: ActivityMode
    let points: [GeoPoint]
}

struct ActivityModeStats: Identifiable, Equatable, Sendable {
    var id: ActivityMode { mode }
    let mode: ActivityMode
    let distanceMeters: Double
    let durationMs: Int64
    let steps: Int

    var distanceKm: Double { distanceMeters / 1000.0 }

    var avgSpeedKmh: Double {
        guard durationMs > 0 else { return 0 }
        return (distanceMeters / (Double(durationMs) / 1000.0)) * 3.6
    }

    func formattedPace() -> String? {
        guard distanceMeters >= 100.0, durationMs >= 15_000 else { return nil }
        let secPerKm = (Double(durationMs) / 1000.0) / (distanceMeters / 1000.0)
        guard secPerKm.isFinite, secPerKm > 0, secPerKm <= 3600.0 else { return nil }
        let totalSec = Int(round(secPerKm))
        let mins = totalSec / 60
        let secs = totalSec % 60
        return String(format: "%d'%02d\"/km", mins, secs)
    }
}

struct DayActivityAnalysis: Equatable, Sendable {
    let coloredSegments: [ActivitySegment]
    let modeStats: [ActivityModeStats]
    let totalSteps: Int
    let walkDistanceMeters: Double

    static let empty = DayActivityAnalysis(
        coloredSegments: [],
        modeStats: [],
        totalSteps: 0,
        walkDistanceMeters: 0
    )
}

enum ActivityClassifier {
    static func classifySample(speedMps: Float, cadenceSpm: Float) -> ActivityMode {
        let kmh = max(0.0, Double(speedMps) * 3.6)
        let cadence = Double(cadenceSpm)
        if cadence >= 132.0 { return .run }
        if cadence >= 108.0 && kmh >= 7.2 { return .run }
        if cadence >= 32.0 && kmh < 8.5 { return .walk }
        if kmh >= 7.2 && cadence < 30.0 { return .cycle }
        if kmh >= 12.0 { return .cycle }
        if kmh >= 7.2 { return .run }
        return .walk
    }

    static func analyzeDay(
        points: [TrackPointSnapshot],
        hardwareSteps: Int
    ) -> DayActivityAnalysis {
        let segments = GeoMath.splitIntoSegments(points)
        if segments.isEmpty {
            let safeSteps = max(0, hardwareSteps)
            var stats: [ActivityModeStats] = []
            if safeSteps >= 20 {
                stats.append(ActivityModeStats(mode: .walk, distanceMeters: 0, durationMs: 0, steps: safeSteps))
            }
            return DayActivityAnalysis(
                coloredSegments: [],
                modeStats: stats,
                totalSteps: safeSteps,
                walkDistanceMeters: 0
            )
        }

        struct Edge {
            let from: TrackPointSnapshot
            let to: TrackPointSnapshot
            let distMeters: Double
            let dtMs: Int64
            let speedMps: Double
            let cadenceSpm: Double
            var mode: ActivityMode
        }

        var allColoredSegments: [ActivitySegment] = []
        var distByMode: [ActivityMode: Double] = [.walk: 0, .run: 0, .cycle: 0]
        var durByMode: [ActivityMode: Int64] = [.walk: 0, .run: 0, .cycle: 0]

        for seg in segments {
            guard seg.count >= 2 else { continue }

            var edges: [Edge] = []
            edges.reserveCapacity(seg.count - 1)
            for i in 0..<(seg.count - 1) {
                let a = seg[i]
                let b = seg[i + 1]
                let dist = GeoMath.distanceMeters(
                    lat1: a.latitude, lng1: a.longitude,
                    lat2: b.latitude, lng2: b.longitude
                )
                let dtMs = max(1000, b.timestamp - a.timestamp)
                let calcSpeed = dist / (Double(dtMs) / 1000.0)
                let sensorSpeed = Double(max(a.speed, b.speed))
                let effSpeed = sensorSpeed > 0.2 ? min(sensorSpeed, max(calcSpeed * 1.4, 2.0)) : calcSpeed
                let cadence = Double(max(a.stepCadenceSpm, b.stepCadenceSpm))
                edges.append(Edge(
                    from: a,
                    to: b,
                    distMeters: dist,
                    dtMs: dtMs,
                    speedMps: effSpeed,
                    cadenceSpm: cadence,
                    mode: .walk
                ))
            }

            // 5-edge sliding window (i-2 ... i+2) classification
            for i in 0..<edges.count {
                let lo = max(0, i - 2)
                let hi = min(edges.count - 1, i + 2)
                var wDist = 0.0
                var wDurMs: Int64 = 0
                var maxCadence = 0.0
                var sumCadence = 0.0
                var cadenceCount = 0

                for j in lo...hi {
                    wDist += edges[j].distMeters
                    wDurMs += edges[j].dtMs
                    if edges[j].cadenceSpm > 0 {
                        maxCadence = max(maxCadence, edges[j].cadenceSpm)
                        sumCadence += edges[j].cadenceSpm
                        cadenceCount += 1
                    }
                }
                let winSpeedMps = wDurMs > 0 ? wDist / (Double(wDurMs) / 1000.0) : edges[i].speedMps
                let winCadence = cadenceCount > 0 ? max(maxCadence * 0.65, sumCadence / Double(cadenceCount)) : 0.0
                edges[i].mode = classifySample(speedMps: Float(winSpeedMps), cadenceSpm: Float(winCadence))
            }

            // Group consecutive same-mode runs and smooth short glitches (< 50s)
            struct Run {
                var mode: ActivityMode
                var startIdx: Int
                var endIdx: Int // inclusive
                var durationMs: Int64
            }

            func buildRuns(_ list: [Edge]) -> [Run] {
                guard !list.isEmpty else { return [] }
                var runs: [Run] = []
                var start = 0
                var curMode = list[0].mode
                var curDur: Int64 = list[0].dtMs
                for i in 1..<list.count {
                    if list[i].mode == curMode {
                        curDur += list[i].dtMs
                    } else {
                        runs.append(Run(mode: curMode, startIdx: start, endIdx: i - 1, durationMs: curDur))
                        start = i
                        curMode = list[i].mode
                        curDur = list[i].dtMs
                    }
                }
                runs.append(Run(mode: curMode, startIdx: start, endIdx: list.count - 1, durationMs: curDur))
                return runs
            }

            var runs = buildRuns(edges)
            if runs.count >= 3 {
                for rIdx in 1..<(runs.count - 1) {
                    if runs[rIdx].durationMs < 50_000 && runs[rIdx - 1].mode == runs[rIdx + 1].mode {
                        let neighborMode = runs[rIdx - 1].mode
                        for eIdx in runs[rIdx].startIdx...runs[rIdx].endIdx {
                            edges[eIdx].mode = neighborMode
                        }
                    }
                }
                runs = buildRuns(edges)
            }

            for run in runs {
                var pts: [GeoPoint] = []
                pts.reserveCapacity(run.endIdx - run.startIdx + 2)
                pts.append(GeoPoint(lat: edges[run.startIdx].from.latitude, lng: edges[run.startIdx].from.longitude))
                for eIdx in run.startIdx...run.endIdx {
                    let e = edges[eIdx]
                    pts.append(GeoPoint(lat: e.to.latitude, lng: e.to.longitude))
                    if e.distMeters >= 2.0 {
                        distByMode[run.mode, default: 0] += e.distMeters
                    }
                    durByMode[run.mode, default: 0] += e.dtMs
                }
                allColoredSegments.append(ActivitySegment(mode: run.mode, points: pts))
            }
        }

        let walkDist = distByMode[.walk] ?? 0
        let runDist = distByMode[.run] ?? 0
        let cycleDist = distByMode[.cycle] ?? 0

        let estWalkSteps = walkDist / 0.72
        let estRunSteps = runDist / 0.95
        let estTotalSteps = Int(round(estWalkSteps + estRunSteps))

        let totalSteps = hardwareSteps > 0 ? hardwareSteps : estTotalSteps
        let walkSteps: Int
        let runSteps: Int
        if hardwareSteps > 0 {
            let sumEst = estWalkSteps + estRunSteps
            if sumEst > 1.0 {
                let walkRatio = estWalkSteps / sumEst
                walkSteps = Int(round(Double(hardwareSteps) * walkRatio))
                runSteps = max(0, hardwareSteps - walkSteps)
            } else {
                walkSteps = hardwareSteps
                runSteps = 0
            }
        } else {
            walkSteps = Int(round(estWalkSteps))
            runSteps = Int(round(estRunSteps))
        }

        var modeStats: [ActivityModeStats] = []
        if walkDist >= 15.0 || walkSteps >= 20 {
            modeStats.append(ActivityModeStats(
                mode: .walk,
                distanceMeters: walkDist,
                durationMs: durByMode[.walk] ?? 0,
                steps: walkSteps
            ))
        }
        if runDist >= 50.0 {
            modeStats.append(ActivityModeStats(
                mode: .run,
                distanceMeters: runDist,
                durationMs: durByMode[.run] ?? 0,
                steps: runSteps
            ))
        }
        if cycleDist >= 50.0 {
            modeStats.append(ActivityModeStats(
                mode: .cycle,
                distanceMeters: cycleDist,
                durationMs: durByMode[.cycle] ?? 0,
                steps: 0
            ))
        }

        return DayActivityAnalysis(
            coloredSegments: allColoredSegments,
            modeStats: modeStats,
            totalSteps: totalSteps,
            walkDistanceMeters: walkDist
        )
    }
}
