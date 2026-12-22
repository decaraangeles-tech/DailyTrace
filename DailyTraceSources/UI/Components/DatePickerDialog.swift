import SwiftUI

struct TraceCalendarDialog: View {
    @Environment(\.appPalette) private var palette

    let selectedDate: String
    let todayDate: String
    let recordedDates: [String]
    let onSelectDate: (String) -> Void
    let onDismiss: () -> Void

    @State private var displayedYear: Int
    @State private var displayedMonth: Int

    private let weekdayHeaders = ["一", "二", "三", "四", "五", "六", "日"]
    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        return cal
    }()

    init(
        selectedDate: String,
        todayDate: String,
        recordedDates: [String],
        onSelectDate: @escaping (String) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.selectedDate = selectedDate
        self.todayDate = todayDate
        self.recordedDates = recordedDates
        self.onSelectDate = onSelectDate
        self.onDismiss = onDismiss

        let base = DailyDateHelper.parseYmd(selectedDate) ?? Date()
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents([.year, .month], from: base)
        _displayedYear = State(initialValue: comps.year ?? 2026)
        _displayedMonth = State(initialValue: comps.month ?? 1)
    }

    private var recordedSet: Set<String> {
        Set(recordedDates)
    }

    private var canGoNextMonth: Bool {
        let today = DailyDateHelper.parseYmd(todayDate) ?? Date()
        let c = calendar.dateComponents([.year, .month], from: today)
        let ty = c.year ?? 2026
        let tm = c.month ?? 1
        return displayedYear < ty || (displayedYear == ty && displayedMonth < tm)
    }

    private var monthDaySlots: [String?] {
        var dc = DateComponents()
        dc.year = displayedYear
        dc.month = displayedMonth
        dc.day = 1
        dc.hour = 12
        guard let firstDay = calendar.date(from: dc),
              let dayRange = calendar.range(of: .day, in: .month, for: firstDay) else {
            return []
        }

        // Convert Sunday=1..Saturday=7 to Monday=0..Sunday=6
        let weekday = calendar.component(.weekday, from: firstDay)
        let leadingBlanks = (weekday + 5) % 7

        var slots: [String?] = Array(repeating: nil, count: leadingBlanks)
        for day in dayRange {
            slots.append(String(format: "%04d-%02d-%02d", displayedYear, displayedMonth, day))
        }
        while slots.count % 7 != 0 {
            slots.append(nil)
        }
        return slots
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 16) {
                // Month navigation header
                HStack {
                    Button {
                        shiftMonth(-1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(palette.backgroundBase))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("上个月")

                    Spacer()

                    Text("\(displayedYear)年 \(displayedMonth)月")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(palette.textPrimary)

                    Spacer()

                    Button {
                        if canGoNextMonth { shiftMonth(1) }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(canGoNextMonth ? palette.textPrimary : palette.textSecondary.opacity(0.35))
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(palette.backgroundBase))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canGoNextMonth)
                    .accessibilityLabel("下个月")
                }

                // Weekday labels
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                    ForEach(weekdayHeaders, id: \.self) { label in
                        Text(label)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                            .frame(height: 24)
                    }
                }

                // Days grid
                let slots = monthDaySlots
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                    ForEach(Array(slots.enumerated()), id: \.offset) { _, ymdOpt in
                        if let ymd = ymdOpt {
                            dayCell(ymd: ymd)
                        } else {
                            Color.clear.frame(height: 40)
                        }
                    }
                }

                // Legend
                HStack(spacing: 6) {
                    Circle()
                        .fill(palette.isDark ? palette.accentPrimary : palette.accentPillFill)
                        .frame(width: 6, height: 6)
                    Text("圆点表示当天有足迹")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                }
                .padding(.top, 2)

                // Bottom action row
                HStack {
                    Button {
                        onSelectDate(todayDate)
                        onDismiss()
                    } label: {
                        Text("回到今天")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.isDark ? palette.accentPrimary : palette.accentPillFill)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        onDismiss()
                    } label: {
                        Text("关闭")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(palette.cardSurface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(palette.cardBorder, lineWidth: 0.75)
            )
            .shadow(color: Color.black.opacity(0.28), radius: 22, x: 0, y: 10)
            .padding(.horizontal, 24)
        }
    }

    @ViewBuilder
    private func dayCell(ymd: String) -> some View {
        let dayNum = Int(ymd.suffix(2)) ?? 1
        let isSelected = (ymd == selectedDate)
        let isToday = (ymd == todayDate)
        let isFuture = (ymd > todayDate)
        let hasRecord = recordedSet.contains(ymd)

        Button {
            guard !isFuture else { return }
            onSelectDate(ymd)
            onDismiss()
        } label: {
            VStack(spacing: 2) {
                ZStack {
                    if isSelected {
                        Circle()
                            .fill(palette.accentPrimary)
                            .frame(width: 30, height: 30)
                    } else if isToday {
                        Circle()
                            .strokeBorder(palette.accentPrimary, lineWidth: 1.2)
                            .frame(width: 30, height: 30)
                    }

                    Text("\(dayNum)")
                        .font(.system(size: 14, weight: isSelected || isToday ? .bold : .medium))
                        .foregroundStyle(
                            isSelected
                                ? palette.onAccent
                                : (isFuture ? palette.textSecondary.opacity(0.32) : palette.textPrimary)
                        )
                }
                .frame(width: 30, height: 30)

                Circle()
                    .fill(
                        hasRecord
                            ? (isSelected ? palette.accentPrimary : (palette.isDark ? palette.accentPrimary : palette.accentPillFill))
                            : Color.clear
                    )
                    .frame(width: 4.5, height: 4.5)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 40)
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
    }

    private func shiftMonth(_ delta: Int) {
        var nextMonth = displayedMonth + delta
        var nextYear = displayedYear
        if nextMonth < 1 {
            nextMonth = 12
            nextYear -= 1
        } else if nextMonth > 12 {
            nextMonth = 1
            nextYear += 1
        }
        displayedYear = nextYear
        displayedMonth = nextMonth
    }
}
