import SwiftUI

struct HomeScreen: View {
    @Environment(\.appPalette) private var palette

    let viewModel: MainViewModel
    let onOpenMap: () -> Void
    let onOpenSettings: () -> Void
    let onRequestPermissions: () -> Void

    @State private var showDatePicker = false
    @State private var currentPage: Int? = 364

    private let totalPages = 365
    private let todayPageIndex = 364

    private var recordedSet: Set<String> {
        Set(viewModel.recordedDates)
    }

    private func dateString(forPage page: Int) -> String {
        let offsetFromToday = page - todayPageIndex
        return DailyDateHelper.addingDays(offsetFromToday, to: viewModel.todayDate)
    }

    private func pageIndex(forDate ymd: String) -> Int {
        let daysAgo = DailyDateHelper.daysBetween(from: ymd, to: viewModel.todayDate)
        return min(max(todayPageIndex - daysAgo, 0), todayPageIndex)
    }

    var body: some View {
        ZStack {
            // 1. Ambient blurred background map (exact v2.9.0 preview style)
            TraceMapView(
                selectedDate: viewModel.selectedDate,
                segments: viewModel.segments,
                coloredSegments: viewModel.coloredSegments,
                selectedActivity: nil,
                stayPoints: viewModel.stayPoints,
                selectedStayId: nil,
                liveLatitude: viewModel.liveSnapshot.latitude,
                liveLongitude: viewModel.liveSnapshot.longitude,
                routeLineArgb: palette.accentArgb,
                accentArgb: palette.accentArgb,
                isDark: palette.isDark,
                showMapLabels: false,
                isBackgroundPreview: true,
                isMeasureMode: false,
                measureAccentArgb: palette.accentArgb,
                rulerPointA: nil,
                rulerPointB: nil,
                rulerMeasurement: nil,
                fitTrigger: 0,
                recenterTrigger: 0,
                focusStay: nil,
                focusStayTrigger: 0
            )
            .blur(radius: 15)
            .scaleEffect(1.06)
            .ignoresSafeArea()

            // 2. Exact 4-stop vertical atmospheric scrim from HomeScreen.kt
            LinearGradient(
                stops: [
                    .init(color: Color(argb: 0xFF0E141B).opacity(palette.isDark ? 0.42 : 0.14), location: 0.0),
                    .init(color: Color(argb: 0xFF101820).opacity(palette.isDark ? 0.34 : 0.10), location: 0.28),
                    .init(color: Color(argb: 0xFF0E151C).opacity(palette.isDark ? 0.56 : 0.24), location: 0.55),
                    .init(color: Color(argb: 0xFF090E13).opacity(palette.isDark ? 0.86 : 0.46), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            // 3. Foreground chrome
            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 18)
                    .padding(.top, 10)

                Spacer()

                bottomCarouselSection
                    .padding(.bottom, 20)
            }

            // 4. Calendar dialog overlay
            if showDatePicker {
                TraceCalendarDialog(
                    selectedDate: viewModel.selectedDate,
                    todayDate: viewModel.todayDate,
                    recordedDates: viewModel.recordedDates,
                    onSelectDate: { date in
                        viewModel.selectDate(date)
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            currentPage = pageIndex(forDate: date)
                        }
                    },
                    onDismiss: { showDatePicker = false }
                )
                .transition(.opacity)
                .zIndex(50)
            }
        }
        .onAppear {
            currentPage = pageIndex(forDate: viewModel.selectedDate)
        }
        .onChange(of: viewModel.selectedDate) { _, newDate in
            let target = pageIndex(forDate: newDate)
            if currentPage != target {
                withAnimation(.easeInOut(duration: 0.25)) {
                    currentPage = target
                }
            }
        }
        .onChange(of: currentPage) { _, newPage in
            guard let page = newPage else { return }
            let targetDate = dateString(forPage: page)
            if targetDate != viewModel.selectedDate {
                viewModel.selectDate(targetDate)
            }
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack {
            // Left live status / permission pill (exact 40pt height, accentPillFill)
            let isLive = viewModel.liveSnapshot.isRunning && viewModel.guardStatus.hasFineLocation
            Button {
                if !isLive {
                    onRequestPermissions()
                } else {
                    onOpenMap()
                }
            } label: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 6, height: 6)
                    Text(isLive ? "持续记录中" : "开启定位")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 16)
                .frame(height: 40)
                .background(Capsule().fill(palette.accentPillFill))
                .shadow(color: palette.accentPillFill.opacity(0.32), radius: 10, x: 0, y: 4)
            }
            .buttonStyle(.plain)

            Spacer()

            // Right calendar & settings glass buttons (exact 42pt circles)
            HStack(spacing: 10) {
                homeGlassCircleButton(accessibilityLabel: "选择日期") {
                    showDatePicker = true
                } content: {
                    Image(systemName: "calendar")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(palette.floatingContent)
                }

                homeGlassCircleButton(accessibilityLabel: "设置") {
                    onOpenSettings()
                } content: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(palette.floatingContent)
                }
            }
        }
    }

    private func homeGlassCircleButton<Content: View>(
        accessibilityLabel: String,
        action: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(palette.floatingSurfaceSubtle)
                Circle()
                    .strokeBorder(palette.floatingBorder, lineWidth: 0.75)
                content()
            }
            .frame(width: 42, height: 42)
            .shadow(color: Color.black.opacity(palette.isDark ? 0.30 : 0.10), radius: 8, x: 0, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    // MARK: - Bottom 365-Day Peeking Carousel

    private var bottomCarouselSection: some View {
        VStack(spacing: 12) {
            GeometryReader { geo in
                let cardWidth = max(260, geo.size.width - 56)
                let sideMargin = max(16, (geo.size.width - cardWidth) / 2.0)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(0..<totalPages, id: \.self) { page in
                            dayPagerCard(page: page)
                                .frame(width: cardWidth, height: 228)
                                .id(page)
                                .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                    content
                                        .scaleEffect(phase.isIdentity ? 1.0 : 0.92)
                                        .opacity(phase.isIdentity ? 1.0 : 0.72)
                                        .offset(y: phase.isIdentity ? 0 : 6)
                                }
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, sideMargin, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $currentPage)
            }
            .frame(height: 236)

            if !viewModel.guardStatus.allReady {
                Button {
                    onOpenSettings()
                } label: {
                    Text("完善后台权限，息屏持续不漏轨 →")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.86))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(Color.black.opacity(palette.isDark ? 0.42 : 0.30))
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func dayPagerCard(page: Int) -> some View {
        let ymd = dateString(forPage: page)
        let isToday = (ymd == viewModel.todayDate)
        let isSelected = (ymd == viewModel.selectedDate)
        let hasRecord = recordedSet.contains(ymd)

        let cardBackground: AnyShapeStyle = palette.isDark
            ? AnyShapeStyle(
                LinearGradient(
                    colors: [Color(argb: 0xFF191D25), Color(argb: 0xFF28303E)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            : AnyShapeStyle(palette.floatingSurface)

        let primaryTitle: String = {
            if isSelected && viewModel.totalDistanceMeters > 0 {
                return String(format: "%.2f km", viewModel.totalDistanceMeters / 1000.0)
            }
            if isToday { return "今日记录中" }
            if hasRecord { return "有足迹记录" }
            return "暂无足迹"
        }()

        let subtitle: String = {
            if isToday && isSelected && viewModel.totalSteps > 0 {
                return "今日 \(DailyDateHelper.formatIntegerWithCommas(viewModel.totalSteps)) 步 · 查看轨迹"
            }
            return "查看当日轨迹"
        }()

        let dotColor: Color = {
            if isToday || hasRecord {
                return palette.isDark ? palette.accentPrimary : palette.accentPillFill
            }
            return palette.textSecondary.opacity(0.28)
        }()

        VStack(alignment: .leading, spacing: 0) {
            // Card top header: year/weekday + big date + status dot
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(DailyDateHelper.yearAndWeekdayLabel(ymd, todayYmd: viewModel.todayDate))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.textSecondary)

                    Text(DailyDateHelper.monthDayLabel(ymd))
                        .font(.system(size: 36, weight: .bold))
                        .tracking(-1.0)
                        .foregroundStyle(palette.textPrimary)
                }

                Spacer()

                Circle()
                    .fill(dotColor)
                    .frame(width: 10, height: 10)
                    .padding(.top, 6)
            }

            Spacer()

            // Bottom 58pt primary accent CTA pill
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(AppThemePalette.relativeLuminance(palette.accentArgb) > 0.44 ? 0.42 : 0.20))
                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color(argb: 0xFF141619))
                }
                .frame(width: 42, height: 42)

                VStack(alignment: .leading, spacing: 2) {
                    Text(primaryTitle)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(palette.onAccent)
                        .lineLimit(1)

                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.onAccent.opacity(0.80))
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: "arrow.right")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.onAccent)
            }
            .padding(.leading, 8)
            .padding(.trailing, 20)
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(Capsule().fill(palette.accentPrimary))
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(palette.floatingBorder, lineWidth: 0.8)
        )
        .shadow(color: Color.black.opacity(palette.isDark ? 0.42 : 0.14), radius: 18, x: 0, y: 10)
        .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .onTapGesture {
            if isSelected {
                onOpenMap()
            } else {
                viewModel.selectDate(ymd)
                withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                    currentPage = page
                }
            }
        }
    }
}
