import Foundation

enum GpxExporter {
    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = TimeZone(secondsFromGMT: 0)
        return f
    }()

    static func buildGpx(
        date: String,
        points: [TrackPointSnapshot],
        stays: [StayPointSnapshot]
    ) -> String {
        let nowIso = isoFormatter.string(from: Date())
        var lines: [String] = []
        lines.append(#"<?xml version="1.0" encoding="UTF-8"?>"#)
        lines.append(#"<gpx version="1.1" creator="DailyTrace 2.0" xmlns="http://www.topografix.com/GPX/1/1">"#)
        lines.append("  <metadata>")
        lines.append("    <name>\(escapeXml("DailyTrace \(date)"))</name>")
        lines.append("    <time>\(nowIso)</time>")
        lines.append("  </metadata>")

        let sortedStays = stays.sorted { $0.startTime < $1.startTime }
        for stay in sortedStays {
            var descParts: [String] = [
                stay.formattedTimeRange,
                "停留 \(DailyDateHelper.formatDurationCn(stay.durationMs))"
            ]
            let addr = stay.autoAddress.trimmingCharacters(in: .whitespacesAndNewlines)
            if !addr.isEmpty {
                descParts.append(addr)
            }
            if let note = stay.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                descParts.append(note)
            }
            let desc = descParts.joined(separator: " · ")
            lines.append(String(format: #"  <wpt lat="%.7f" lon="%.7f">"#, stay.centerLat, stay.centerLng))
            lines.append("    <name>\(escapeXml(stay.displayTitle))</name>")
            lines.append("    <desc>\(escapeXml(desc))</desc>")
            lines.append("    <time>\(isoTimestamp(stay.startTime))</time>")
            lines.append("  </wpt>")
        }

        let segments = GeoMath.splitIntoSegments(points)
        if !segments.isEmpty {
            lines.append("  <trk>")
            lines.append("    <name>\(escapeXml("每日足迹 \(date)"))</name>")
            for seg in segments {
                lines.append("    <trkseg>")
                for pt in seg {
                    var ptXml = String(format: #"      <trkpt lat="%.7f" lon="%.7f">"#, pt.latitude, pt.longitude)
                    if let alt = pt.altitude, alt.isFinite {
                        ptXml += String(format: "<ele>%.1f</ele>", alt)
                    }
                    ptXml += "<time>\(isoTimestamp(pt.timestamp))</time></trkpt>"
                    lines.append(ptXml)
                }
                lines.append("    </trkseg>")
            }
            lines.append("  </trk>")
        }

        lines.append("</gpx>")
        return lines.joined(separator: "\n")
    }

    private static func isoTimestamp(_ ms: Int64) -> String {
        isoFormatter.string(from: Date(timeIntervalSince1970: Double(ms) / 1000.0))
    }

    private static func escapeXml(_ input: String) -> String {
        input
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
