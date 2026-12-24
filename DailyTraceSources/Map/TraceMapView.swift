import SwiftUI
import MapKit
import CoreLocation

// MARK: - Single-Pass FastRouteOverlay (Exact v2.9.0 Styling & Ruler Highlighting)

struct RenderPolylineSegment {
    let mapPoints: [MKMapPoint]
    let color: UIColor
    let width: CGFloat
    let isCasing: Bool
}

final class FastRouteOverlay: NSObject, MKOverlay {
    let coordinate: CLLocationCoordinate2D
    let boundingMapRect: MKMapRect
    let renderSegments: [RenderPolylineSegment]
    let signature: Int

    init(renderSegments: [RenderPolylineSegment], signature: Int) {
        self.renderSegments = renderSegments
        self.signature = signature

        var unionRect = MKMapRect.null
        for seg in renderSegments {
            for pt in seg.mapPoints {
                let r = MKMapRect(x: pt.x, y: pt.y, width: 0.1, height: 0.1)
                unionRect = unionRect.isNull ? r : unionRect.union(r)
            }
        }
        if unionRect.isNull {
            let center = CLLocationCoordinate2D(latitude: 30.5928, longitude: 114.305)
            self.coordinate = center
            let p = MKMapPoint(center)
            self.boundingMapRect = MKMapRect(x: p.x - 1000, y: p.y - 1000, width: 2000, height: 2000)
        } else {
            let padded = unionRect.insetBy(dx: -5000, dy: -5000)
            self.boundingMapRect = padded
            self.coordinate = MKMapPoint(x: padded.midX, y: padded.midY).coordinate
        }
        super.init()
    }
}

final class FastRouteOverlayRenderer: MKOverlayRenderer {
    private let routeOverlay: FastRouteOverlay

    init(overlay: FastRouteOverlay) {
        self.routeOverlay = overlay
        super.init(overlay: overlay)
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        let scaleFactor = 1.0 / max(zoomScale, 0.00001)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        for seg in routeOverlay.renderSegments where seg.mapPoints.count >= 2 {
            context.beginPath()
            let first = point(for: seg.mapPoints[0])
            context.move(to: first)
            for i in 1..<seg.mapPoints.count {
                context.addLine(to: point(for: seg.mapPoints[i]))
            }
            context.setStrokeColor(seg.color.cgColor)
            context.setLineWidth(seg.width * scaleFactor)
            context.strokePath()
        }
    }
}

// MARK: - Custom Annotations (Stay Points, Live Dot, Ruler Pins A & B)

final class StayPointAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D
    let stay: StayPointSnapshot
    let isSelected: Bool
    let isOngoing: Bool

    init(stay: StayPointSnapshot, isSelected: Bool, isOngoing: Bool) {
        let gcj = CoordTransform.wgs84ToGcj02(lat: stay.centerLat, lng: stay.centerLng)
        self.coordinate = CLLocationCoordinate2D(latitude: gcj.lat, longitude: gcj.lng)
        self.stay = stay
        self.isSelected = isSelected
        self.isOngoing = isOngoing
        super.init()
    }
}

final class LiveDotAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D

    init(wgsLat: Double, wgsLng: Double) {
        let gcj = CoordTransform.wgs84ToGcj02(lat: wgsLat, lng: wgsLng)
        self.coordinate = CLLocationCoordinate2D(latitude: gcj.lat, longitude: gcj.lng)
        super.init()
    }
}

final class RulerPinAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D
    let label: String
    let fillArgb: UInt32

    init(wgsLat: Double, wgsLng: Double, label: String, fillArgb: UInt32) {
        let gcj = CoordTransform.wgs84ToGcj02(lat: wgsLat, lng: wgsLng)
        self.coordinate = CLLocationCoordinate2D(latitude: gcj.lat, longitude: gcj.lng)
        self.label = label
        self.fillArgb = fillArgb
        super.init()
    }
}

// MARK: - Canvas Marker Image Factories (Exact v2.9.0 Dimensions & Colors)

enum MapMarkerArtwork {
    static func liveDotImage(accentArgb: UInt32) -> UIImage {
        let size = CGSize(width: 32, height: 32)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let center = CGPoint(x: 16, y: 16)

            // Outer translucent accent halo (alpha 52/255, r=14.5)
            cg.setFillColor(UIColor(argb: accentArgb, alphaOverride: 52.0 / 255.0).cgColor)
            cg.fillEllipse(in: CGRect(x: center.x - 14.5, y: center.y - 14.5, width: 29, height: 29))

            // White ring (r=8)
            cg.setFillColor(UIColor.white.cgColor)
            cg.fillEllipse(in: CGRect(x: center.x - 8, y: center.y - 8, width: 16, height: 16))

            // Accent core (r=5.2)
            cg.setFillColor(UIColor(argb: accentArgb).cgColor)
            cg.fillEllipse(in: CGRect(x: center.x - 5.2, y: center.y - 5.2, width: 10.4, height: 10.4))
        }
    }

    static func stayDotImage(
        accentArgb: UInt32,
        isSelected: Bool,
        isOngoing: Bool,
        isDark: Bool
    ) -> UIImage {
        let size = CGSize(width: 34, height: 34)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let center = CGPoint(x: 17, y: 17)

            if isSelected || isOngoing {
                let haloAlpha: CGFloat = isSelected ? (74.0 / 255.0) : (42.0 / 255.0)
                let haloR: CGFloat = 34.0 * 0.46
                cg.setFillColor(UIColor(argb: accentArgb, alphaOverride: haloAlpha).cgColor)
                cg.fillEllipse(in: CGRect(x: center.x - haloR, y: center.y - haloR, width: haloR * 2, height: haloR * 2))
            }

            // Drop shadow
            let shadowAlpha: CGFloat = isDark ? (120.0 / 255.0) : (48.0 / 255.0)
            let shadowR: CGFloat = isSelected ? 9.4 : 7.2
            cg.setFillColor(UIColor(white: 0, alpha: shadowAlpha).cgColor)
            cg.fillEllipse(in: CGRect(x: center.x - shadowR, y: center.y + 1.0 - shadowR, width: shadowR * 2, height: shadowR * 2))

            // White ring
            let ringR: CGFloat = isSelected ? 9.0 : 6.8
            cg.setFillColor(UIColor.white.cgColor)
            cg.fillEllipse(in: CGRect(x: center.x - ringR, y: center.y - ringR, width: ringR * 2, height: ringR * 2))

            // Inner accent dot
            let dotR: CGFloat = isSelected ? 6.0 : 4.4
            cg.setFillColor(UIColor(argb: accentArgb).cgColor)
            cg.fillEllipse(in: CGRect(x: center.x - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2))
        }
    }

    static func rulerPinImage(label: String, fillArgb: UInt32, isDark: Bool) -> UIImage {
        let size = CGSize(width: 30, height: 32)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let center = CGPoint(x: 15, y: 15)

            let shadowAlpha: CGFloat = isDark ? (130.0 / 255.0) : (65.0 / 255.0)
            cg.setFillColor(UIColor(white: 0, alpha: shadowAlpha).cgColor)
            cg.fillEllipse(in: CGRect(x: center.x - 13, y: center.y + 1.5 - 13, width: 26, height: 26))

            cg.setFillColor(UIColor.white.cgColor)
            cg.fillEllipse(in: CGRect(x: center.x - 12.5, y: center.y - 12.5, width: 25, height: 25))

            cg.setFillColor(UIColor(argb: fillArgb).cgColor)
            cg.fillEllipse(in: CGRect(x: center.x - 10, y: center.y - 10, width: 20, height: 20))

            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 11.5, weight: .bold),
                .foregroundColor: UIColor.white
            ]
            let text = NSAttributedString(string: label, attributes: attrs)
            let textSize = text.size()
            let rect = CGRect(
                x: center.x - textSize.width / 2.0,
                y: center.y - textSize.height / 2.0,
                width: textSize.width,
                height: textSize.height
            )
            text.draw(in: rect)
        }
    }
}

// MARK: - TraceMapView (UIViewRepresentable)

struct TraceMapView: UIViewRepresentable {
    let selectedDate: String
    let segments: [[TrackPointSnapshot]]
    let coloredSegments: [ActivitySegment]
    let selectedActivity: ActivityMode?
    let stayPoints: [StayPointSnapshot]
    let selectedStayId: Int64?
    let liveLatitude: Double?
    let liveLongitude: Double?

    let routeLineArgb: UInt32
    let accentArgb: UInt32
    let isDark: Bool
    let showMapLabels: Bool
    let isBackgroundPreview: Bool
    let isMeasureMode: Bool
    let measureAccentArgb: UInt32

    let rulerPointA: TrackSnapPoint?
    let rulerPointB: TrackSnapPoint?
    let rulerMeasurement: TrackMeasurement?

    let fitTrigger: Int
    let recenterTrigger: Int
    let focusStay: StayPointSnapshot?
    let focusStayTrigger: Int

    var onSelectStay: (StayPointSnapshot) -> Void = { _ in }
    var onMapTapBackground: () -> Void = {}
    var onMapTapMeasure: (Double, Double) -> Void = { _, _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView(frame: .zero)
        mapView.delegate = context.coordinator
        mapView.mapType = .standard
        mapView.showsCompass = false
        mapView.showsScale = false
        mapView.showsTraffic = false
        mapView.showsBuildings = false
        mapView.showsUserLocation = false
        mapView.isPitchEnabled = false
        mapView.isRotateEnabled = false
        mapView.pointOfInterestFilter = .excludingAll

        mapView.isUserInteractionEnabled = !isBackgroundPreview
        mapView.isScrollEnabled = !isBackgroundPreview
        mapView.isZoomEnabled = !isBackgroundPreview
        mapView.backgroundColor = isDark ? UIColor(argb: 0xFF151B23) : UIColor(argb: 0xFFE2EAEF)
        if let zoomRange = MKMapView.CameraZoomRange(
            minCenterCoordinateDistance: 80,
            maxCenterCoordinateDistance: 25_000_000
        ) {
            mapView.cameraZoomRange = zoomRange
        }

        // Default center: Wuhan (30.5928, 114.305)
        let defaultCenter = CoordTransform.wgs84ToGcj02(lat: 30.5928, lng: 114.305)
        let initialZoom = isBackgroundPreview ? 14.6 : 15.6
        setCamera(
            on: mapView,
            gcjLat: defaultCenter.lat,
            gcjLng: defaultCenter.lng,
            zoom: initialZoom,
            animated: false
        )

        let tapGesture = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleMapTap(_:)))
        tapGesture.delegate = context.coordinator
        tapGesture.cancelsTouchesInView = false
        mapView.addGestureRecognizer(tapGesture)

        context.coordinator.syncTileOverlays(on: mapView, isDark: isDark, showLabels: showMapLabels)
        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        let coord = context.coordinator
        coord.parent = self

        mapView.backgroundColor = isDark ? UIColor(argb: 0xFF151B23) : UIColor(argb: 0xFFE2EAEF)
        mapView.isUserInteractionEnabled = !isBackgroundPreview

        // 1. Tile Overlays
        coord.syncTileOverlays(on: mapView, isDark: isDark, showLabels: showMapLabels)

        // 2. Route + Ruler Overlay
        coord.syncRouteOverlay(on: mapView)

        // 3. Annotations (Stays, Live Dot, Ruler A/B)
        coord.syncAnnotations(on: mapView)

        // 4. Camera Actions (Initial fit / Date changed / Fit button / Recenter / Focus Stay)
        let dataReady = !segments.isEmpty || !stayPoints.isEmpty || (liveLatitude != nil && liveLongitude != nil)
        let dateChanged = coord.lastFittedDate != selectedDate
        let wasInitialFit = !coord.didInitialFit
        let fitRequested = (fitTrigger != coord.lastFitTrigger)

        if (dateChanged && dataReady) || (wasInitialFit && dataReady) || fitRequested {
            coord.lastFittedDate = selectedDate
            coord.didInitialFit = true
            coord.lastFitTrigger = fitTrigger
            let shouldAnimate = fitRequested && !wasInitialFit && !dateChanged && !isBackgroundPreview
            fitCameraToRouteOrLive(on: mapView, animated: shouldAnimate)
        } else if dateChanged {
            coord.lastFittedDate = selectedDate
        }

        if recenterTrigger != coord.lastRecenterTrigger {
            coord.lastRecenterTrigger = recenterTrigger
            if let lat = liveLatitude, let lng = liveLongitude {
                let gcj = CoordTransform.wgs84ToGcj02(lat: lat, lng: lng)
                setCamera(on: mapView, gcjLat: gcj.lat, gcjLng: gcj.lng, zoom: 16.5, animated: true)
            }
        }

        if focusStayTrigger != coord.lastFocusStayTrigger, let stay = focusStay {
            coord.lastFocusStayTrigger = focusStayTrigger
            let gcj = CoordTransform.wgs84ToGcj02(lat: stay.centerLat, lng: stay.centerLng)
            let curZoom = currentZoomLevel(of: mapView)
            setCamera(on: mapView, gcjLat: gcj.lat, gcjLng: gcj.lng, zoom: max(curZoom, 16.2), animated: true)
        }
    }

    private func setCamera(
        on mapView: MKMapView,
        gcjLat: Double,
        gcjLng: Double,
        zoom: Double,
        animated: Bool
    ) {
        let clampedZoom = min(max(zoom, 3.0), 18.0)
        let latDelta = 360.0 / pow(2.0, clampedZoom)
        let cosLat = max(cos(gcjLat * .pi / 180.0), 0.1)
        let lngDelta = latDelta / cosLat
        let region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: gcjLat, longitude: gcjLng),
            span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lngDelta)
        )
        mapView.setRegion(region, animated: animated)
    }

    private func currentZoomLevel(of mapView: MKMapView) -> Double {
        let delta = max(mapView.region.span.latitudeDelta, 0.0001)
        return log2(360.0 / delta)
    }

    private func fitCameraToRouteOrLive(on mapView: MKMapView, animated: Bool) {
        var minLat = Double.greatestFiniteMagnitude
        var maxLat = -Double.greatestFiniteMagnitude
        var minLng = Double.greatestFiniteMagnitude
        var maxLng = -Double.greatestFiniteMagnitude
        var count = 0

        for seg in segments {
            for pt in seg {
                let gcj = CoordTransform.wgs84ToGcj02(lat: pt.latitude, lng: pt.longitude)
                minLat = min(minLat, gcj.lat)
                maxLat = max(maxLat, gcj.lat)
                minLng = min(minLng, gcj.lng)
                maxLng = max(maxLng, gcj.lng)
                count += 1
            }
        }
        for stay in stayPoints {
            let gcj = CoordTransform.wgs84ToGcj02(lat: stay.centerLat, lng: stay.centerLng)
            minLat = min(minLat, gcj.lat)
            maxLat = max(maxLat, gcj.lat)
            minLng = min(minLng, gcj.lng)
            maxLng = max(maxLng, gcj.lng)
            count += 1
        }

        if count == 0 {
            if let lat = liveLatitude, let lng = liveLongitude {
                let gcj = CoordTransform.wgs84ToGcj02(lat: lat, lng: lng)
                setCamera(
                    on: mapView,
                    gcjLat: gcj.lat,
                    gcjLng: gcj.lng,
                    zoom: isBackgroundPreview ? 14.6 : 15.8,
                    animated: animated
                )
            }
            return
        }

        // Exact v2.9.0 padding: minSpan 0.004°, north +0.24, south +0.36, east/west +0.18
        let rawLatSpan = max(maxLat - minLat, 0.004)
        let rawLngSpan = max(maxLng - minLng, 0.004)

        let padNorth = rawLatSpan * 0.24
        let padSouth = rawLatSpan * 0.36
        let padHoriz = rawLngSpan * 0.18

        let north = maxLat + padNorth
        let south = minLat - padSouth
        let east = maxLng + padHoriz
        let west = minLng - padHoriz

        let centerLat = (north + south) * 0.5
        let centerLng = (east + west) * 0.5
        let latDelta = max(north - south, 0.004)
        let lngDelta = max(east - west, 0.004)

        let region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: centerLat, longitude: centerLng),
            span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lngDelta)
        )
        mapView.setRegion(region, animated: animated)
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        var parent: TraceMapView

        private var baseTileOverlay: EditorialBaseTileOverlay?
        private var labelTileOverlay: QuadRetinaLabelTileOverlay?
        private var currentRouteOverlay: FastRouteOverlay?

        private var currentIsDark: Bool?
        private var currentShowLabels: Bool?
        private var lastRouteSignature: Int = 0
        private var lastAnnotationSignature: Int = 0

        var lastFittedDate: String = ""
        var didInitialFit: Bool = false
        var lastFitTrigger: Int = 0
        var lastRecenterTrigger: Int = 0
        var lastFocusStayTrigger: Int = 0

        init(parent: TraceMapView) {
            self.parent = parent
            super.init()
        }

        func syncTileOverlays(on mapView: MKMapView, isDark: Bool, showLabels: Bool) {
            if currentIsDark != isDark {
                if let oldBase = baseTileOverlay { mapView.removeOverlay(oldBase) }
                if let oldLabel = labelTileOverlay { mapView.removeOverlay(oldLabel) }
                let newBase = EditorialBaseTileOverlay(isDark: isDark)
                baseTileOverlay = newBase
                // Always place base tile overlay at .aboveLabels so Apple's native grid & duplicate labels never bleed through
                mapView.insertOverlay(newBase, at: 0, level: .aboveLabels)
                labelTileOverlay = nil
                currentIsDark = isDark
                currentShowLabels = nil
            }

            if currentShowLabels != showLabels {
                if let oldLabel = labelTileOverlay {
                    mapView.removeOverlay(oldLabel)
                    labelTileOverlay = nil
                }
                if showLabels {
                    let newLabel = QuadRetinaLabelTileOverlay(isDark: isDark)
                    labelTileOverlay = newLabel
                    if let base = baseTileOverlay {
                        mapView.insertOverlay(newLabel, above: base)
                    } else {
                        mapView.addOverlay(newLabel, level: .aboveLabels)
                    }
                }
                currentShowLabels = showLabels
            }
        }

        func syncRouteOverlay(on mapView: MKMapView) {
            var hasher = Hasher()
            hasher.combine(parent.selectedDate)
            hasher.combine(parent.isDark)
            hasher.combine(parent.isBackgroundPreview)
            hasher.combine(parent.routeLineArgb)
            hasher.combine(parent.selectedActivity?.rawValue ?? "")
            hasher.combine(parent.isMeasureMode)
            hasher.combine(parent.measureAccentArgb)
            hasher.combine(parent.segments.count)
            for s in parent.segments {
                hasher.combine(s.count)
                if let last = s.last { hasher.combine(last.timestamp) }
            }
            hasher.combine(parent.coloredSegments.count)
            for cs in parent.coloredSegments {
                hasher.combine(cs.mode.rawValue)
                hasher.combine(cs.points.count)
            }
            if let rm = parent.rulerMeasurement {
                hasher.combine(rm.distanceMeters)
                hasher.combine(rm.isAlongTrack)
                hasher.combine(rm.highlightedPoints.count)
            }
            let sig = hasher.finalize()
            guard sig != lastRouteSignature else { return }
            lastRouteSignature = sig

            var renderSegs: [RenderPolylineSegment] = []
            let hasMeasurementHighlight = (parent.rulerMeasurement != nil)

            if !parent.isBackgroundPreview && !parent.coloredSegments.isEmpty {
                // Draw dimmed segments first, then highlighted mode segments on top
                var normalSegs: [RenderPolylineSegment] = []
                var focusedSegs: [RenderPolylineSegment] = []

                for cs in parent.coloredSegments where cs.points.count >= 2 {
                    let smoothed = GeoMath.smoothSegmentForDisplay(cs.points)
                    guard smoothed.count >= 2 else { continue }
                    let mapPts = smoothed.map { pt -> MKMapPoint in
                        let gcj = CoordTransform.wgs84ToGcj02(lat: pt.lat, lng: pt.lng)
                        return MKMapPoint(CLLocationCoordinate2D(latitude: gcj.lat, longitude: gcj.lng))
                    }
                    let baseArgb = cs.mode.colorArgb(isDark: parent.isDark)
                    if hasMeasurementHighlight {
                        let color = UIColor(argb: baseArgb, alphaOverride: 88.0 / 255.0)
                        normalSegs.append(RenderPolylineSegment(mapPoints: mapPts, color: color, width: 2.6, isCasing: false))
                    } else if let selected = parent.selectedActivity {
                        if cs.mode == selected {
                            let color = UIColor(argb: baseArgb)
                            focusedSegs.append(RenderPolylineSegment(mapPoints: mapPts, color: color, width: 4.6, isCasing: false))
                        } else {
                            let color = UIColor(argb: baseArgb, alphaOverride: 66.0 / 255.0)
                            normalSegs.append(RenderPolylineSegment(mapPoints: mapPts, color: color, width: 2.4, isCasing: false))
                        }
                    } else {
                        let color = UIColor(argb: baseArgb)
                        normalSegs.append(RenderPolylineSegment(mapPoints: mapPts, color: color, width: 3.6, isCasing: false))
                    }
                }
                renderSegs.append(contentsOf: normalSegs)
                renderSegs.append(contentsOf: focusedSegs)
            } else {
                // Background preview or single-color fallback
                let baseColor = hasMeasurementHighlight
                    ? UIColor(argb: parent.routeLineArgb, alphaOverride: 88.0 / 255.0)
                    : UIColor(argb: parent.routeLineArgb)
                let width: CGFloat = parent.isBackgroundPreview ? 4.0 : 3.6

                for seg in parent.segments where seg.count >= 2 {
                    let raw = seg.map { GeoPoint(lat: $0.latitude, lng: $0.longitude) }
                    let smoothed = GeoMath.smoothSegmentForDisplay(raw)
                    guard smoothed.count >= 2 else { continue }
                    let mapPts = smoothed.map { pt -> MKMapPoint in
                        let gcj = CoordTransform.wgs84ToGcj02(lat: pt.lat, lng: pt.lng)
                        return MKMapPoint(CLLocationCoordinate2D(latitude: gcj.lat, longitude: gcj.lng))
                    }
                    renderSegs.append(RenderPolylineSegment(mapPoints: mapPts, color: baseColor, width: width, isCasing: false))
                }
            }

            // Ruler highlighted segment (casing + core)
            if let rm = parent.rulerMeasurement, rm.highlightedPoints.count >= 2 {
                let mapPts = rm.highlightedPoints.map { pt -> MKMapPoint in
                    let gcj = CoordTransform.wgs84ToGcj02(lat: pt.lat, lng: pt.lng)
                    return MKMapPoint(CLLocationCoordinate2D(latitude: gcj.lat, longitude: gcj.lng))
                }
                let coreWidth: CGFloat = rm.isAlongTrack ? 5.2 : 4.2
                let casingColor = parent.isDark
                    ? UIColor(red: 17.0 / 255.0, green: 24.0 / 255.0, blue: 39.0 / 255.0, alpha: 235.0 / 255.0)
                    : UIColor(white: 1.0, alpha: 245.0 / 255.0)
                let coreColor = UIColor(argb: parent.measureAccentArgb)

                renderSegs.append(RenderPolylineSegment(mapPoints: mapPts, color: casingColor, width: coreWidth + 4.5, isCasing: true))
                renderSegs.append(RenderPolylineSegment(mapPoints: mapPts, color: coreColor, width: coreWidth, isCasing: false))
            }

            if let old = currentRouteOverlay {
                mapView.removeOverlay(old)
            }
            if !renderSegs.isEmpty {
                let next = FastRouteOverlay(renderSegments: renderSegs, signature: sig)
                currentRouteOverlay = next
                if let lbl = labelTileOverlay {
                    mapView.insertOverlay(next, above: lbl)
                } else if let base = baseTileOverlay {
                    mapView.insertOverlay(next, above: base)
                } else {
                    mapView.addOverlay(next, level: .aboveLabels)
                }
            } else {
                currentRouteOverlay = nil
            }
        }

        func syncAnnotations(on mapView: MKMapView) {
            var hasher = Hasher()
            hasher.combine(parent.isDark)
            hasher.combine(parent.accentArgb)
            hasher.combine(parent.isBackgroundPreview)
            hasher.combine(parent.isMeasureMode)
            hasher.combine(parent.selectedStayId ?? -1)
            hasher.combine(parent.liveLatitude ?? -999)
            hasher.combine(parent.liveLongitude ?? -999)
            for st in parent.stayPoints {
                hasher.combine(st.recordId)
                hasher.combine(st.centerLat)
                hasher.combine(st.centerLng)
                hasher.combine(st.endTime)
                hasher.combine(st.customName ?? "")
            }
            if let a = parent.rulerPointA {
                hasher.combine(a.latitude)
                hasher.combine(a.longitude)
            }
            if let b = parent.rulerPointB {
                hasher.combine(b.latitude)
                hasher.combine(b.longitude)
            }

            let sig = hasher.finalize()
            guard sig != lastAnnotationSignature else { return }
            lastAnnotationSignature = sig

            mapView.removeAnnotations(mapView.annotations)
            var nextAnnotations: [MKAnnotation] = []

            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

            // 1. Stay Points (deduplicated within 22m, selected-first then duration-desc; hidden in background preview)
            var visibleStays: [StayPointSnapshot] = []
            if !parent.isBackgroundPreview {
                let sortedStays = parent.stayPoints.sorted { lhs, rhs in
                    let lSel = lhs.recordId == parent.selectedStayId
                    let rSel = rhs.recordId == parent.selectedStayId
                    if lSel != rSel { return lSel }
                    return lhs.durationMs > rhs.durationMs
                }
                for stay in sortedStays {
                    let tooClose = visibleStays.contains { existing in
                        GeoMath.distanceMeters(
                            lat1: existing.centerLat, lng1: existing.centerLng,
                            lat2: stay.centerLat, lng2: stay.centerLng
                        ) < 22.0
                    }
                    if !tooClose {
                        visibleStays.append(stay)
                        nextAnnotations.append(StayPointAnnotation(
                            stay: stay,
                            isSelected: stay.recordId == parent.selectedStayId,
                            isOngoing: stay.isOngoing(nowMs: nowMs)
                        ))
                    }
                }
            }

            // 2. Live Location Dot (hidden if within 28m of any stay point when not background preview)
            if let lat = parent.liveLatitude, let lng = parent.liveLongitude {
                let nearStay = !parent.isBackgroundPreview && visibleStays.contains { stay in
                    GeoMath.distanceMeters(lat1: stay.centerLat, lng1: stay.centerLng, lat2: lat, lng2: lng) < 28.0
                }
                if !nearStay {
                    nextAnnotations.append(LiveDotAnnotation(wgsLat: lat, wgsLng: lng))
                }
            }

            // 3. Ruler Pins A & B
            if let a = parent.rulerPointA {
                let fillA: UInt32 = parent.isDark ? 0xFF34D399 : 0xFF10B981
                nextAnnotations.append(RulerPinAnnotation(wgsLat: a.latitude, wgsLng: a.longitude, label: "A", fillArgb: fillA))
            }
            if let b = parent.rulerPointB {
                let fillB: UInt32 = parent.isDark ? 0xFFFBBF24 : 0xFFEA580C
                nextAnnotations.append(RulerPinAnnotation(wgsLat: b.latitude, wgsLng: b.longitude, label: "B", fillArgb: fillB))
            }

            if !nextAnnotations.isEmpty {
                mapView.addAnnotations(nextAnnotations)
            }
        }

        // MARK: - MKMapViewDelegate

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let tile = overlay as? MKTileOverlay {
                return MKTileOverlayRenderer(tileOverlay: tile)
            }
            if let route = overlay as? FastRouteOverlay {
                return FastRouteOverlayRenderer(overlay: route)
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if let stayAnn = annotation as? StayPointAnnotation {
                let id = "StayPin"
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: id)
                    ?? MKAnnotationView(annotation: stayAnn, reuseIdentifier: id)
                view.annotation = stayAnn
                view.canShowCallout = false
                view.image = MapMarkerArtwork.stayDotImage(
                    accentArgb: parent.accentArgb,
                    isSelected: stayAnn.isSelected,
                    isOngoing: stayAnn.isOngoing,
                    isDark: parent.isDark
                )
                view.centerOffset = .zero
                view.alpha = parent.isMeasureMode ? 0.55 : 1.0
                view.displayPriority = .required
                view.zPriority = stayAnn.isSelected ? .max : .defaultSelected
                return view
            }

            if let liveAnn = annotation as? LiveDotAnnotation {
                let id = "LiveDot"
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: id)
                    ?? MKAnnotationView(annotation: liveAnn, reuseIdentifier: id)
                view.annotation = liveAnn
                view.canShowCallout = false
                view.image = MapMarkerArtwork.liveDotImage(accentArgb: parent.accentArgb)
                view.centerOffset = .zero
                view.isEnabled = false
                view.displayPriority = .required
                view.zPriority = .defaultUnselected
                return view
            }

            if let pinAnn = annotation as? RulerPinAnnotation {
                let id = "RulerPin"
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: id)
                    ?? MKAnnotationView(annotation: pinAnn, reuseIdentifier: id)
                view.annotation = pinAnn
                view.canShowCallout = false
                view.image = MapMarkerArtwork.rulerPinImage(
                    label: pinAnn.label,
                    fillArgb: pinAnn.fillArgb,
                    isDark: parent.isDark
                )
                view.centerOffset = .zero
                view.isEnabled = false
                view.displayPriority = .required
                view.zPriority = .max
                return view
            }

            return nil
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            mapView.deselectAnnotation(view.annotation, animated: false)
            guard !parent.isMeasureMode else { return }
            if let stayAnn = view.annotation as? StayPointAnnotation {
                parent.onSelectStay(stayAnn.stay)
            }
        }

        // MARK: - Tap Gesture Handling

        @objc func handleMapTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended,
                  let mapView = gesture.view as? MKMapView,
                  !parent.isBackgroundPreview else {
                return
            }
            let pt = gesture.location(in: mapView)

            if parent.isMeasureMode {
                let gcjCoord = mapView.convert(pt, toCoordinateFrom: mapView)
                let wgs = CoordTransform.gcj02ToWgs84(lat: gcjCoord.latitude, lng: gcjCoord.longitude)
                parent.onMapTapMeasure(wgs.lat, wgs.lng)
                return
            }

            // If tapped near a stay pin, let didSelect or manual hit-test select it cleanly
            for ann in mapView.annotations {
                if let stayAnn = ann as? StayPointAnnotation,
                   let annView = mapView.view(for: stayAnn) {
                    let hitRect = annView.frame.insetBy(dx: -8, dy: -8)
                    if hitRect.contains(pt) {
                        parent.onSelectStay(stayAnn.stay)
                        return
                    }
                }
            }

            parent.onMapTapBackground()
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}
