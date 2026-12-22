import SwiftUI

enum MapBottomOverlayState: Equatable {
    case defaultSummary
    case stayDetail
    case rulerMeasure
}

enum MeasureToolMode: String, Equatable {
    case distance = "DISTANCE"
    case elevation = "ELEVATION"
}

struct MapScreen: View {
    @Environment(\.appPalette) private var palette

    let viewModel: MainViewModel
    let onBack: () -> Void
    let onOpenSettings: () -> Void

    @State private var selectedStayId: Int64? = nil
    @State private var stayCycleIndex: Int = 0
    @State private var selectedActivity: ActivityMode? = nil
    @State private var showMapLabels: Bool = true
    @State private var showDatePicker: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var editingStay: StayPointSnapshot? = nil

    // Camera triggers
    @State private var fitTrigger: Int = 0
    @State private var recenterTrigger: Int = 0
    @State private var focusStay: StayPointSnapshot? = nil
    @State private var focusStayTrigger: Int = 0

    // Ruler & Elevation Measure State
    @State private var activeMeasureTool: MeasureToolMode? = nil
    @State private var rulerPointA: TrackSnapPoint? = nil
    @State private var rulerPointB: TrackSnapPoint? = nil
    @State private var terrainElevA: ElevationSample? = nil
    @State private var terrainElevB: ElevationSample? = nil
    @State private var isLoadingElevA: Bool = false
    @State private var isLoadingElevB: Bool = false
    @State private var preferGpsElevation: Bool = false
    @State private var elevTaskA: Task<Void, Never>? = nil
    @State private var elevTaskB: Task<Void, Never>? = nil

    private var isToday: Bool {
        viewModel.selectedDate == viewModel.todayDate
    }

    private var hasTrack: Bool {
        !viewModel.segments.isEmpty
    }

    private var selectedStay: StayPointSnapshot? {
        guard let id = selectedStayId else { return nil }
        return viewModel.stayPoints.first(where: { $0.recordId == id })
    }

    private var overlayState: MapBottomOverlayState {
        if activeMeasureTool != nil { return .rulerMeasure }
        if selectedStay != nil { return .stayDetail }
        return .defaultSummary
    }

    private var controlsBottomPadding: CGFloat {
        switch overlayState {
        case .defaultSummary: return 176
        case .stayDetail: return 208
        case .rulerMeasure: return 248
        }
    }

    private var distAmberArgb: UInt32 { palette.isDark ? 0xFFFBBF24 : 0xFFF59E0B }
    private var elevEmeraldArgb: UInt32 { palette.isDark ? 0xFF34D399 : 0xFF059669 }

    private var activeMeasureAccentArgb: UInt32 {
        switch activeMeasureTool {
        case .elevation: return elevEmeraldArgb
        default: return distAmberArgb
        }
    }

    private var currentMeasurement: TrackMeasurement? {
        guard let a = rulerPointA, let b = rulerPointB else { return nil }
        return GeoMath.measureAlongTrack(pointA: a, pointB: b, segments: viewModel.segments)
    }

    var body: some View {
        ZStack {
            // 1. Full-screen custom editorial map
            TraceMapView(
                selectedDate: viewModel.selectedDate,
                segments: viewModel.segments,
                coloredSegments: viewModel.coloredSegments,
                selectedActivity: selectedActivity,
                stayPoints: viewModel.stayPoints,
                selectedStayId: selectedStayId,
                liveLatitude: viewModel.liveSnapshot.latitude,
                liveLongitude: viewModel.liveSnapshot.longitude,
                routeLineArgb: palette.routeLineArgb,
                accentArgb: palette.accentArgb,
                isDark: palette.isDark,
                showMapLabels: showMapLabels,
                isBackgroundPreview: false,
                isMeasureMode: activeMeasureTool != nil,
                measureAccentArgb: activeMeasureAccentArgb,
                rulerPointA: rulerPointA,
                rulerPointB: rulerPointB,
                rulerMeasurement: currentMeasurement,
                fitTrigger: fitTrigger,
                recenterTrigger: recenterTrigger,
                focusStay: focusStay,
                focusStayTrigger: focusStayTrigger,
                onSelectStay: { stay in
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
                        selectedActivity = nil
                        selectedStayId = stay.recordId
                        focusStay = stay
                        focusStayTrigger += 1
                    }
                },
                onMapTapBackground: {
                    withAnimation(.easeInOut(duration: 0.20)) {
                        selectedStayId = nil
                        selectedActivity = nil
                    }
                },
                onMapTapMeasure: { wgsLat, wgsLng in
                    handleMeasureTap(wgsLat: wgsLat, wgsLng: wgsLng)
                }
            )
            .ignoresSafeArea()

            // 2. Top floating navigation bar
            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                Spacer()
            }

            // 3. Top-right Activity Mode vertical dock + floating popover
            if !viewModel.activityStats.isEmpty && activeMeasureTool == nil {
                VStack {
                    HStack {
                        Spacer()
                        activityDockAndPopover
                    }
                    .padding(.top, 72)
                    .padding(.trailing, 16)
                    Spacer()
                }
            }

            // 4. Bottom-right 5-button vertical tool dock
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    rightToolDock
                        .padding(.trailing, 16)
                        .padding(.bottom, controlsBottomPadding)
                        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: controlsBottomPadding)
                }
            }

            // 5. Bottom floating overlay cards (DEFAULT / STAY / RULER)
            VStack {
                Spacer()
                bottomOverlayCard
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
                    .animation(.spring(response: 0.34, dampingFraction: 0.86), value: overlayState)
            }

            // 6. Calendar modal
            if showDatePicker {
                TraceCalendarDialog(
                    selectedDate: viewModel.selectedDate,
                    todayDate: viewModel.todayDate,
                    recordedDates: viewModel.recordedDates,
                    onSelectDate: { date in
                        viewModel.selectDate(date)
                    },
                    onDismiss: { showDatePicker = false }
                )
                .transition(.opacity)
                .zIndex(50)
            }

            // 7. Rename stay dialog
            if let stay = editingStay {
                RenameStayDialog(
                    stay: stay,
                    onConfirm: { newName, newNote, saveFrequent in
                        viewModel.updateStayCustomName(
                            stay: stay,
                            newName: newName,
                            newNote: newNote,
                            saveAsFrequentPlace: saveFrequent
                        )
                        editingStay = nil
                    },
                    onDismiss: { editingStay = nil }
                )
                .transition(.opacity)
                .zIndex(60)
            }
        }
        .onChange(of: viewModel.selectedDate) { _, _ in
            selectedStayId = nil
            selectedActivity = nil
            stayCycleIndex = 0
            clearMeasurePoints()
        }
        .alert("删除当日足迹", isPresented: $showDeleteConfirm) {
            Button("确认删除", role: .destructive) {
                viewModel.deleteSelectedDayData()
                selectedStayId = nil
                clearMeasurePoints()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("确定删除 \(viewModel.selectedDate) 的全部轨迹点与停留记录吗？此操作无法撤销。")
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack {
            FloatingCircleButton(size: 46, action: onBack) {
                Image(systemName: "arrow.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(palette.floatingContent)
            }
            .accessibilityLabel("返回首页")

            Spacer()

            // Date switcher pill
            FloatingPill {
                HStack(spacing: 2) {
                    Button {
                        viewModel.stepDate(byDays: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.floatingContent)
                            .frame(width: 36, height: 46)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("前一天")

                    Button {
                        showDatePicker = true
                    } label: {
                        Text(DailyDateHelper.monthDayLabel(viewModel.selectedDate))
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(palette.floatingContent)
                            .padding(.horizontal, 6)
                            .frame(height: 46)
                    }
                    .buttonStyle(.plain)

                    Button {
                        if !isToday {
                            viewModel.stepDate(byDays: 1)
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(isToday ? palette.floatingContentSecondary.opacity(0.35) : palette.floatingContent)
                            .frame(width: 36, height: 46)
                    }
                    .buttonStyle(.plain)
                    .disabled(isToday)
                    .accessibilityLabel("后一天")
                }
                .padding(.horizontal, 4)
            }
            .frame(height: 46)
            .fixedSize(horizontal: true, vertical: false)

            Spacer()

            // More menu button
            Menu {
                Button {
                    viewModel.exportSelectedDayGpx()
                } label: {
                    Label("导出当日 GPX", systemImage: "square.and.arrow.up")
                }

                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Label("删除当日记录", systemImage: "trash")
                }

                Button {
                    onOpenSettings()
                } label: {
                    Label("设置", systemImage: "slider.horizontal.3")
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(palette.floatingSurface)
                    Circle()
                        .strokeBorder(palette.floatingBorder, lineWidth: 0.75)
                    Image(systemName: "ellipsis")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(palette.floatingContent)
                }
                .frame(width: 46, height: 46)
                .shadow(color: Color.black.opacity(palette.isDark ? 0.34 : 0.10), radius: 10, x: 0, y: 4)
            }
            .accessibilityLabel("更多操作")
        }
    }

    // MARK: - Top-Right Activity Dock + Animated Popover

    private var activityDockAndPopover: some View {
        let stats = viewModel.activityStats
        let selectedIndex = stats.firstIndex(where: { $0.mode == selectedActivity })
        let selectedStats = selectedIndex.map { stats[$0] }
        let popoverOffsetY = CGFloat(selectedIndex ?? 0) * 42.0

        return ZStack(alignment: .topTrailing) {
            // Floating Popover to the left of the dock
            if let active = selectedStats {
                ActivityModePopoverCard(
                    stats: active,
                    modeColor: active.mode.color(isDark: palette.isDark)
                )
                .padding(.trailing, 56)
                .offset(y: popoverOffsetY)
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
                .animation(.spring(response: 0.30, dampingFraction: 0.85), value: popoverOffsetY)
            }

            // Vertical mode capsule dock (42pt wide, cornerRadius 23pt)
            VStack(spacing: 0) {
                ForEach(stats) { item in
                    let isSel = (selectedActivity == item.mode)
                    let mColor = item.mode.color(isDark: palette.isDark)

                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            selectedStayId = nil
                            selectedActivity = isSel ? nil : item.mode
                        }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(isSel ? mColor : Color.clear)
                                .padding(3)
                            Image(systemName: activityIconName(item.mode))
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(isSel ? Color.white : mColor)
                        }
                        .frame(width: 42, height: 42)
                        .scaleEffect(isSel ? 1.04 : 1.0)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.mode.labelCn)
                }
            }
            .padding(.vertical, 4)
            .frame(width: 42)
            .background(
                RoundedRectangle(cornerRadius: 23, style: .continuous)
                    .fill(palette.floatingSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 23, style: .continuous)
                    .strokeBorder(palette.floatingBorder, lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(palette.isDark ? 0.34 : 0.10), radius: 10, x: 0, y: 4)
        }
    }

    private func activityIconName(_ mode: ActivityMode) -> String {
        switch mode {
        case .walk: return "figure.walk"
        case .run: return "figure.run"
        case .cycle: return "bicycle"
        }
    }

    // MARK: - Bottom-Right 5-Button Vertical Dock

    private var rightToolDock: some View {
        VStack(spacing: 10) {
            // 1. Track Distance Ruler
            let isDistActive = (activeMeasureTool == .distance)
            FloatingCircleButton(
                size: 42,
                backgroundOverride: isDistActive ? Color(argb: distAmberArgb) : nil
            ) {
                toggleMeasureTool(.distance)
            } content: {
                Image(systemName: "ruler")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isDistActive ? Color(argb: 0xFF141619) : palette.floatingContent)
            }
            .accessibilityLabel("轨迹测距")

            // 2. Elevation Tool
            let isElevActive = (activeMeasureTool == .elevation)
            FloatingCircleButton(
                size: 42,
                backgroundOverride: isElevActive ? Color(argb: elevEmeraldArgb) : nil
            ) {
                toggleMeasureTool(.elevation)
            } content: {
                Image(systemName: "mountain.2")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isElevActive ? Color.white : palette.floatingContent)
            }
            .accessibilityLabel("海拔测高")

            // 3. Toggle Map Labels
            FloatingCircleButton(
                size: 42,
                backgroundOverride: showMapLabels ? palette.accentPrimary : nil
            ) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showMapLabels.toggle()
                }
            } content: {
                Image(systemName: "square.3.layers.3d")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(showMapLabels ? palette.onAccent : palette.floatingContent)
            }
            .accessibilityLabel("切换地名")

            // 4. Fit Track Bounds
            FloatingCircleButton(size: 42) {
                fitTrigger += 1
            } content: {
                Image(systemName: "viewfinder")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(palette.floatingContent)
            }
            .accessibilityLabel("全览轨迹")

            // 5. Recenter to Live Location
            FloatingCircleButton(size: 42) {
                recenterTrigger += 1
            } content: {
                Image(systemName: "location.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.floatingContent)
            }
            .accessibilityLabel("回到当前位置")
        }
    }

    // MARK: - Bottom Animated Overlay Container

    @ViewBuilder
    private var bottomOverlayCard: some View {
        switch overlayState {
        case .defaultSummary:
            VStack(spacing: 8) {
                BottomTotalMileageCard(
                    totalDistanceMeters: viewModel.totalDistanceMeters,
                    activeSpanMs: viewModel.activeSpanMs,
                    stayCount: viewModel.stayPoints.count,
                    hasTrack: hasTrack,
                    onTapStaysPill: {
                        cycleToNextStay()
                    }
                )

                BottomWalkingStepsCard(
                    isToday: isToday,
                    steps: viewModel.totalSteps,
                    walkDistanceKm: viewModel.walkingDistanceKm,
                    isSelected: selectedActivity == .walk,
                    isDark: palette.isDark,
                    onClick: {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                            selectedActivity = (selectedActivity == .walk) ? nil : .walk
                        }
                    }
                )
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))

        case .stayDetail:
            if let stay = selectedStay {
                StayPointPopupCard(
                    stay: stay,
                    onEditClick: { editingStay = stay },
                    onDismiss: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            selectedStayId = nil
                        }
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

        case .rulerMeasure:
            if let tool = activeMeasureTool {
                TrackRulerCard(
                    activeTool: tool,
                    hasTrack: hasTrack,
                    pointA: rulerPointA,
                    pointB: rulerPointB,
                    measurement: currentMeasurement,
                    terrainElevA: terrainElevA,
                    terrainElevB: terrainElevB,
                    isLoadingElevA: isLoadingElevA,
                    isLoadingElevB: isLoadingElevB,
                    preferGpsElevation: preferGpsElevation,
                    onSelectTool: { nextTool in
                        if nextTool == .distance && !hasTrack {
                            viewModel.emitToast("当日暂无轨迹，已切换为自由选点测高")
                            activeMeasureTool = .elevation
                        } else {
                            activeMeasureTool = nextTool
                        }
                    },
                    onToggleElevationSource: {
                        preferGpsElevation.toggle()
                    },
                    onReset: {
                        clearMeasurePoints()
                    },
                    onClose: {
                        closeMeasureMode()
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    // MARK: - Interactions & Measure Logic

    private func cycleToNextStay() {
        guard !viewModel.stayPoints.isEmpty else { return }
        let idx = stayCycleIndex % viewModel.stayPoints.count
        let target = viewModel.stayPoints[idx]
        stayCycleIndex = (idx + 1) % viewModel.stayPoints.count
        withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
            selectedActivity = nil
            selectedStayId = target.recordId
            focusStay = target
            focusStayTrigger += 1
        }
    }

    private func toggleMeasureTool(_ tool: MeasureToolMode) {
        withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
            if activeMeasureTool == tool {
                closeMeasureMode()
            } else {
                selectedStayId = nil
                selectedActivity = nil
                if tool == .distance && !hasTrack {
                    activeMeasureTool = .elevation
                    viewModel.emitToast("当日暂无轨迹，已切换为自由选点测高")
                } else {
                    activeMeasureTool = tool
                }
            }
        }
    }

    private func closeMeasureMode() {
        activeMeasureTool = nil
        clearMeasurePoints()
    }

    private func clearMeasurePoints() {
        elevTaskA?.cancel()
        elevTaskB?.cancel()
        rulerPointA = nil
        rulerPointB = nil
        terrainElevA = nil
        terrainElevB = nil
        isLoadingElevA = false
        isLoadingElevB = false
        preferGpsElevation = false
    }

    private func handleMeasureTap(wgsLat: Double, wgsLng: Double) {
        guard let tool = activeMeasureTool else { return }

        let snapped: TrackSnapPoint
        if tool == .distance, hasTrack,
           let trackSnap = GeoMath.snapPointToTrack(tapLat: wgsLat, tapLng: wgsLng, segments: viewModel.segments) {
            snapped = trackSnap
        } else if tool == .elevation, hasTrack,
                  let nearSnap = GeoMath.snapPointToTrack(tapLat: wgsLat, tapLng: wgsLng, segments: viewModel.segments),
                  GeoMath.distanceMeters(lat1: wgsLat, lng1: wgsLng, lat2: nearSnap.latitude, lng2: nearSnap.longitude) <= 45.0 {
            snapped = nearSnap
        } else {
            // Free map point
            snapped = TrackSnapPoint(
                latitude: wgsLat,
                longitude: wgsLng,
                segmentIndex: -1,
                edgeIndex: -1,
                edgeFraction: 0,
                cumulativeDistanceMeters: 0,
                timestampMs: 0,
                altitudeMeters: nil
            )
        }

        if rulerPointA == nil || (rulerPointA != nil && rulerPointB != nil) {
            elevTaskA?.cancel()
            elevTaskB?.cancel()
            rulerPointA = snapped
            rulerPointB = nil
            terrainElevA = nil
            terrainElevB = nil
            isLoadingElevB = false
            fetchTerrainElevation(forPointA: true, lat: snapped.latitude, lng: snapped.longitude)
        } else {
            elevTaskB?.cancel()
            rulerPointB = snapped
            terrainElevB = nil
            fetchTerrainElevation(forPointA: false, lat: snapped.latitude, lng: snapped.longitude)
        }
    }

    private func fetchTerrainElevation(forPointA: Bool, lat: Double, lng: Double) {
        if forPointA {
            isLoadingElevA = true
            elevTaskA = Task {
                let sample = await ElevationResolver.shared.resolve(lat: lat, lng: lng)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    terrainElevA = sample
                    isLoadingElevA = false
                }
            }
        } else {
            isLoadingElevB = true
            elevTaskB = Task {
                let sample = await ElevationResolver.shared.resolve(lat: lat, lng: lng)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    terrainElevB = sample
                    isLoadingElevB = false
                }
            }
        }
    }
}

// MARK: - Activity Mode Popover Card

private struct ActivityModePopoverCard: View {
    @Environment(\.appPalette) private var palette

    let stats: ActivityModeStats
    let modeColor: Color

    private var mainValueText: String {
        if stats.mode == .walk && stats.steps > 0 {
            return "\(DailyDateHelper.formatIntegerWithCommas(stats.steps)) 步"
        }
        return String(format: "%.2f km", stats.distanceKm)
    }

    private var secondaryParts: String {
        var parts: [String] = []
        if stats.mode == .walk && stats.distanceMeters >= 10.0 {
            parts.append(String(format: "%.2f km", stats.distanceKm))
        }
        if stats.durationMs >= 60_000 {
            parts.append(DailyDateHelper.formatDurationCn(stats.durationMs))
        }
        if stats.mode == .run, let pace = stats.formattedPace() {
            parts.append("配速 \(pace)")
        }
        if stats.mode == .cycle && stats.avgSpeedKmh >= 1.0 {
            parts.append(String(format: "均速 %.1f km/h", stats.avgSpeedKmh))
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                Circle()
                    .fill(modeColor)
                    .frame(width: 7, height: 7)
                Text(stats.mode.labelCn)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.floatingContentSecondary)
            }

            Text(mainValueText)
                .font(.system(size: 19, weight: .bold))
                .tracking(-0.3)
                .foregroundStyle(palette.floatingContent)

            if !secondaryParts.isEmpty {
                Text(secondaryParts)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.floatingContentSecondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(palette.floatingSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(palette.floatingBorder, lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(palette.isDark ? 0.36 : 0.10), radius: 12, x: 0, y: 6)
    }
}

// MARK: - Bottom Total Mileage Card (Exact v2.9.0)

private struct BottomTotalMileageCard: View {
    @Environment(\.appPalette) private var palette

    let totalDistanceMeters: Double
    let activeSpanMs: Int64
    let stayCount: Int
    let hasTrack: Bool
    let onTapStaysPill: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            // Left 40pt circle with route icon
            ZStack {
                Circle()
                    .fill(palette.accentPillFill.opacity(palette.isDark ? 0.22 : 0.14))
                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(palette.isDark ? palette.accentPrimary : palette.accentPillFill)
            }
            .frame(width: 40, height: 40)
            .accessibilityLabel("当日总里程")

            Spacer().frame(width: 12)

            if !hasTrack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("总里程")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.floatingContentSecondary)
                    Text("当日暂无轨迹记录")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(palette.floatingContentSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                // Distance column
                VStack(alignment: .leading, spacing: 2) {
                    Text("总里程")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.floatingContentSecondary)

                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(String(format: "%.2f", totalDistanceMeters / 1000.0))
                            .font(.system(size: 19, weight: .bold))
                            .tracking(-0.4)
                            .foregroundStyle(palette.floatingContent)
                        Text(" km")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.floatingContentSecondary)
                    }
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if activeSpanMs >= 60_000 {
                    Rectangle()
                        .fill(palette.dividerColor)
                        .frame(width: 0.75, height: 28)
                        .padding(.horizontal, 10)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("历时")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.floatingContentSecondary)
                        Text(DailyDateHelper.formatDurationCn(activeSpanMs))
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(palette.floatingContent)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if stayCount > 0 {
                Spacer().frame(width: 8)
                Button(action: onTapStaysPill) {
                    Text("\(stayCount)处停留")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(palette.onAccent)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(palette.accentPrimary))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(palette.floatingSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(palette.floatingBorder, lineWidth: 0.75)
        )
        .shadow(color: Color.black.opacity(palette.isDark ? 0.34 : 0.10), radius: 12, x: 0, y: 6)
    }
}

// MARK: - Bottom Walking Steps Card (Exact v2.9.0)

private struct BottomWalkingStepsCard: View {
    @Environment(\.appPalette) private var palette

    let isToday: Bool
    let steps: Int
    let walkDistanceKm: Double
    let isSelected: Bool
    let isDark: Bool
    let onClick: () -> Void

    var body: some View {
        let walkColor = ActivityMode.walk.color(isDark: isDark)

        Button(action: onClick) {
            HStack(spacing: 0) {
                ZStack {
                    Circle()
                        .fill(walkColor.opacity(isSelected ? 1.0 : (isDark ? 0.22 : 0.14)))
                    Image(systemName: "figure.walk")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.white : walkColor)
                }
                .frame(width: 40, height: 40)
                .accessibilityLabel("步行数据")

                Spacer().frame(width: 12)

                // Steps column
                VStack(alignment: .leading, spacing: 2) {
                    Text(isToday ? "今日步数" : "当日步数")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.floatingContentSecondary)

                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(DailyDateHelper.formatIntegerWithCommas(steps))
                            .font(.system(size: 19, weight: .bold))
                            .tracking(-0.4)
                            .foregroundStyle(palette.floatingContent)
                        Text(" 步")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.floatingContentSecondary)
                    }
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Rectangle()
                    .fill(palette.dividerColor)
                    .frame(width: 0.75, height: 28)
                    .padding(.horizontal, 10)

                // Walking distance column
                VStack(alignment: .leading, spacing: 2) {
                    Text("步行距离")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.floatingContentSecondary)

                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(String(format: "%.2f", walkDistanceKm))
                            .font(.system(size: 19, weight: .bold))
                            .tracking(-0.4)
                            .foregroundStyle(palette.floatingContent)
                        Text(" km")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.floatingContentSecondary)
                    }
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(palette.floatingSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(
                        isSelected ? walkColor : palette.floatingBorder,
                        lineWidth: isSelected ? 1.25 : 0.75
                    )
            )
            .shadow(color: Color.black.opacity(palette.isDark ? 0.34 : 0.10), radius: 12, x: 0, y: 6)
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.2), value: isSelected)
    }
}

// MARK: - Stay Point Popup Card (Exact v2.9.0)

private struct StayPointPopupCard: View {
    @Environment(\.appPalette) private var palette

    let stay: StayPointSnapshot
    let onEditClick: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        FloatingFrostedCard(cornerRadius: 24, contentPadding: 20) {
            // Drag handle bar (34 x 3.5)
            HStack {
                Spacer()
                Capsule()
                    .fill(palette.floatingContentSecondary.opacity(0.28))
                    .frame(width: 34, height: 3.5)
                Spacer()
            }

            Spacer().frame(height: 12)

            // Title + address + optional note + close button
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(stay.displayTitle)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(palette.floatingContent)
                        .lineLimit(1)

                    Text(stay.displayAddress)
                        .font(.system(size: 12))
                        .lineSpacing(3)
                        .foregroundStyle(palette.floatingContentSecondary)
                        .lineLimit(2)

                    if let note = stay.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                        Text("备注：\(note)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.isDark ? palette.accentPrimary : palette.accentPillFill)
                            .lineLimit(1)
                            .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button(action: onDismiss) {
                    ZStack {
                        Circle()
                            .fill(palette.floatingContent.opacity(0.08))
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(palette.floatingContentSecondary)
                    }
                    .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭卡片")
            }

            Spacer().frame(height: 14)

            // Bottom accent pill with time range + duration + rename button
            HStack {
                HStack(spacing: 9) {
                    Circle()
                        .fill(palette.onAccent)
                        .frame(width: 7, height: 7)
                    Text("\(stay.formattedTimeRange) · 停留\(DailyDateHelper.formatDurationCn(stay.durationMs))")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(palette.onAccent)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button(action: onEditClick) {
                    Text("改名")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .background(Capsule().fill(palette.obsidianSurface))
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(Capsule().fill(palette.accentPrimary))
        }
    }
}

// MARK: - Track Ruler & Elevation Card (Exact v2.9.0)

private struct TrackRulerCard: View {
    @Environment(\.appPalette) private var palette

    let activeTool: MeasureToolMode
    let hasTrack: Bool
    let pointA: TrackSnapPoint?
    let pointB: TrackSnapPoint?
    let measurement: TrackMeasurement?
    let terrainElevA: ElevationSample?
    let terrainElevB: ElevationSample?
    let isLoadingElevA: Bool
    let isLoadingElevB: Bool
    let preferGpsElevation: Bool
    let onSelectTool: (MeasureToolMode) -> Void
    let onToggleElevationSource: () -> Void
    let onReset: () -> Void
    let onClose: () -> Void

    private var distAmber: Color { Color(argb: palette.isDark ? 0xFFFBBF24 : 0xFFF59E0B) }
    private var elevEmerald: Color { Color(argb: palette.isDark ? 0xFF34D399 : 0xFF059669) }
    private var dropCoral: Color { Color(argb: palette.isDark ? 0xFFFB923C : 0xFFEA580C) }
    private var pinGreen: Color { Color(argb: palette.isDark ? 0xFF34D399 : 0xFF10B981) }
    private var pinOrange: Color { Color(argb: palette.isDark ? 0xFFFBBF24 : 0xFFEA580C) }

    private var gpsElevA: ElevationSample? {
        pointA?.altitudeMeters.map { ElevationSample(meters: $0, source: .gpsRecorded) }
    }
    private var gpsElevB: ElevationSample? {
        pointB?.altitudeMeters.map { ElevationSample(meters: $0, source: .gpsRecorded) }
    }

    private var canSwitchSource: Bool {
        terrainElevA != nil && terrainElevB != nil && gpsElevA != nil && gpsElevB != nil
    }

    private var resolvedPair: (ElevationSample, ElevationSample)? {
        if preferGpsElevation, let gA = gpsElevA, let gB = gpsElevB {
            return (gA, gB)
        }
        if let tA = terrainElevA, let tB = terrainElevB {
            return (tA, tB)
        }
        if let gA = gpsElevA, let gB = gpsElevB {
            return (gA, gB)
        }
        return nil
    }

    private var singleElevA: ElevationSample? {
        if preferGpsElevation, let gA = gpsElevA { return gA }
        return terrainElevA ?? gpsElevA
    }

    var body: some View {
        FloatingFrostedCard(cornerRadius: 24, contentPadding: 16) {
            // Header row: segmented pill (测距 | 测高) + 重选 + Close
            HStack {
                HStack(spacing: 2) {
                    toolChip(
                        title: "测距",
                        icon: "ruler",
                        isActive: activeTool == .distance,
                        activeBg: distAmber,
                        activeFg: Color(argb: 0xFF141619)
                    ) {
                        onSelectTool(.distance)
                    }

                    toolChip(
                        title: "测高",
                        icon: "mountain.2",
                        isActive: activeTool == .elevation,
                        activeBg: elevEmerald,
                        activeFg: Color.white
                    ) {
                        onSelectTool(.elevation)
                    }
                }
                .padding(3)
                .background(Capsule().fill(palette.floatingContent.opacity(0.07)))

                Spacer()

                HStack(spacing: 6) {
                    if pointA != nil {
                        Button(action: onReset) {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 12, weight: .semibold))
                                Text("重选")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .foregroundStyle(palette.floatingContentSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(palette.floatingContent.opacity(0.07)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("重新选点")
                    }

                    Button(action: onClose) {
                        ZStack {
                            Circle()
                                .fill(palette.floatingContent.opacity(0.08))
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(palette.floatingContentSecondary)
                        }
                        .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("退出测量")
                }
            }

            Spacer().frame(height: 12)

            if let a = pointA, let b = pointB, let m = measurement {
                twoPointBody(pointA: a, pointB: b, measurement: m)
            } else if let a = pointA {
                onePointBody(pointA: a)
            } else {
                emptyPromptBody
            }
        }
    }

    private func toolChip(
        title: String,
        icon: String,
        isActive: Bool,
        activeBg: Color,
        activeFg: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .bold))
            }
            .foregroundStyle(isActive ? activeFg : palette.floatingContentSecondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(Capsule().fill(isActive ? activeBg : Color.clear))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func twoPointBody(
        pointA a: TrackSnapPoint,
        pointB b: TrackSnapPoint,
        measurement m: TrackMeasurement
    ) -> some View {
        let distTitle = m.isAlongTrack ? "沿轨迹距离" : "两点直线距离"
        let distValText: String = m.distanceMeters >= 1000.0
            ? String(format: "%.2f", m.distanceMeters / 1000.0)
            : "\(Int(round(m.distanceMeters)))"
        let distUnit = m.distanceMeters >= 1000.0 ? " km" : " m"

        HStack(spacing: 8) {
            // Left metric card: Distance
            let distSelected = (activeTool == .distance)
            Button { onSelectTool(.distance) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Image(systemName: "ruler")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(distAmber)
                        Text(distTitle)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.floatingContentSecondary)
                            .lineLimit(1)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(distValText)
                            .font(.system(size: 22, weight: .bold))
                            .tracking(-0.5)
                            .foregroundStyle(palette.floatingContent)
                        Text(distUnit)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.floatingContentSecondary)
                    }
                    .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(palette.floatingContent.opacity(distSelected ? 0.08 : 0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(distSelected ? distAmber.opacity(0.65) : palette.dividerColor, lineWidth: distSelected ? 1.0 : 0.5)
                )
            }
            .buttonStyle(.plain)

            // Right metric card: Elevation Delta
            let elevSelected = (activeTool == .elevation)
            Button { onSelectTool(.elevation) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    if let pair = resolvedPair {
                        let delta = Int(round(pair.1.meters - pair.0.meters))
                        let trendLabel = delta > 0 ? "↑上升" : (delta < 0 ? "↓下降" : "持平")
                        let trendColor = delta > 0 ? elevEmerald : (delta < 0 ? dropCoral : palette.floatingContentSecondary)
                        let signPrefix = delta > 0 ? "+" : (delta < 0 ? "-" : "")
                        let absFormatted = DailyDateHelper.formatIntegerWithCommas(abs(delta))

                        HStack(spacing: 4) {
                            Image(systemName: "mountain.2")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(elevEmerald)
                            Text("高度差")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.floatingContentSecondary)
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            Text(trendLabel)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(trendColor)
                        }

                        HStack(alignment: .firstTextBaseline, spacing: 1) {
                            Text("\(signPrefix)\(absFormatted)")
                                .font(.system(size: 22, weight: .bold))
                                .tracking(-0.5)
                                .foregroundStyle(palette.floatingContent)
                            Text(" m")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(palette.floatingContentSecondary)
                        }
                        .lineLimit(1)
                    } else {
                        HStack(spacing: 4) {
                            Image(systemName: "mountain.2")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(elevEmerald)
                            Text("高度差")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.floatingContentSecondary)
                        }
                        Text((isLoadingElevA || isLoadingElevB) ? "海拔查询中…" : "需联网查询")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.floatingContentSecondary)
                            .padding(.top, 4)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(palette.floatingContent.opacity(elevSelected ? 0.08 : 0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(elevSelected ? elevEmerald.opacity(0.65) : palette.dividerColor, lineWidth: elevSelected ? 1.0 : 0.5)
                )
            }
            .buttonStyle(.plain)
        }

        Spacer().frame(height: 10)

        // Footer row: A -> B elevations & duration / source switcher
        HStack(spacing: 6) {
            endpointBadge("A", color: pinGreen)
            Text(endpointInfoText(snap: a, sample: resolvedPair?.0))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.floatingContentSecondary)
                .lineLimit(1)

            Text("→")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(palette.floatingContentSecondary.opacity(0.6))

            endpointBadge("B", color: pinOrange)
            Text(endpointInfoText(snap: b, sample: resolvedPair?.1))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.floatingContentSecondary)
                .lineLimit(1)

            Spacer(minLength: 4)

            if canSwitchSource, let pair = resolvedPair {
                Button(action: onToggleElevationSource) {
                    Text("\(pair.0.source.labelCn) ⇄")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(elevEmerald)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(elevEmerald.opacity(0.14)))
                }
                .buttonStyle(.plain)
            } else {
                Text(footerModeLabel(measurement: m))
                    .font(.system(size: 11))
                    .foregroundStyle(palette.floatingContentSecondary)
                    .lineLimit(1)
            }
        }
    }

    private func endpointInfoText(snap: TrackSnapPoint, sample: ElevationSample?) -> String {
        if let s = sample {
            return "\(DailyDateHelper.formatIntegerWithCommas(Int(round(s.meters)))) m"
        }
        if snap.timestampMs > 0 {
            return DailyDateHelper.formatHHmm(snap.timestampMs)
        }
        return "--"
    }

    private func footerModeLabel(measurement m: TrackMeasurement) -> String {
        if m.isAlongTrack {
            if m.durationMs >= 60_000 {
                return "历时 \(DailyDateHelper.formatDurationCn(m.durationMs)) · 沿实际足迹"
            }
            return "沿实际足迹测算"
        }
        return "地图自由选点测高"
    }

    @ViewBuilder
    private func onePointBody(pointA a: TrackSnapPoint) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                endpointBadge("A", color: pinGreen)
                if a.timestampMs > 0 {
                    Text("已选起点 A（\(DailyDateHelper.formatHHmm(a.timestampMs))）")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(palette.floatingContent)
                } else {
                    Text("已选起点 A")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(palette.floatingContent)
                }

                Spacer()

                if let elev = singleElevA {
                    Text("海拔 \(DailyDateHelper.formatIntegerWithCommas(Int(round(elev.meters)))) m")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(elevEmerald)
                } else if isLoadingElevA {
                    Text("海拔查询中…")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.floatingContentSecondary)
                }
            }

            Text(
                activeTool == .distance
                    ? "请再点击轨迹上另一点 B，同步得出轨迹距离与高度差"
                    : "请再点击地图上另一点 B，计算两点海拔高度差"
            )
            .font(.system(size: 12))
            .foregroundStyle(palette.floatingContentSecondary)
        }
    }

    private var emptyPromptBody: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(
                activeTool == .distance
                    ? "点击地图上的轨迹线选择起点 A"
                    : "点击地图上任意位置选择起点 A"
            )
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(palette.floatingContent)

            Text(
                activeTool == .distance
                    ? "选定 A、B 两点后，精确计算两点间沿轨迹活动距离与高度差"
                    : "选定 A、B 两点后，精确计算两点海拔高度差与轨迹距离"
            )
            .font(.system(size: 12))
            .foregroundStyle(palette.floatingContentSecondary)
        }
    }

    private func endpointBadge(_ text: String, color: Color) -> some View {
        ZStack {
            Circle().fill(color)
            Text(text)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color.white)
        }
        .frame(width: 18, height: 18)
    }
}

// MARK: - Rename Stay Dialog (Exact v2.9.0)

private struct RenameStayDialog: View {
    @Environment(\.appPalette) private var palette

    let stay: StayPointSnapshot
    let onConfirm: (String, String, Bool) -> Void
    let onDismiss: () -> Void

    @State private var nameText: String
    @State private var noteText: String
    @State private var saveAsFrequent: Bool = true

    init(
        stay: StayPointSnapshot,
        onConfirm: @escaping (String, String, Bool) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.stay = stay
        self.onConfirm = onConfirm
        self.onDismiss = onDismiss
        _nameText = State(initialValue: stay.customName ?? stay.autoName)
        _noteText = State(initialValue: stay.note ?? "")
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(alignment: .leading, spacing: 14) {
                Text("修改地点名称")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(palette.textPrimary)

                VStack(alignment: .leading, spacing: 6) {
                    Text("地点名称")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.textSecondary)

                    TextField("例如：家、公司、常去咖啡馆", text: $nameText)
                        .font(.system(size: 15))
                        .foregroundStyle(palette.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(palette.backgroundBase)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(palette.cardBorder, lineWidth: 0.75)
                        )
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("备注（可选）")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.textSecondary)

                    TextField("备注（可选）", text: $noteText)
                        .font(.system(size: 15))
                        .foregroundStyle(palette.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(palette.backgroundBase)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(palette.cardBorder, lineWidth: 0.75)
                        )
                }

                Button {
                    saveAsFrequent.toggle()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: saveAsFrequent ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 18))
                            .foregroundStyle(saveAsFrequent ? (palette.isDark ? palette.accentPrimary : palette.accentPillFill) : palette.textSecondary)
                        Text("记住为常用地点（下次自动识别）")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                    }
                    .padding(.vertical, 2)
                }
                .buttonStyle(.plain)

                HStack(spacing: 12) {
                    Spacer()

                    Button("取消") {
                        onDismiss()
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)

                    Button {
                        onConfirm(nameText, noteText, saveAsFrequent)
                    } label: {
                        Text("保存")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(palette.onAccent)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(palette.accentPrimary))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            }
            .padding(22)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(palette.cardSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(palette.cardBorder, lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(0.28), radius: 22, x: 0, y: 10)
            .padding(.horizontal, 26)
        }
    }
}
