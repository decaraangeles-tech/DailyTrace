import SwiftUI

struct SettingsScreen: View {
    @Environment(\.appPalette) private var palette

    let viewModel: MainViewModel
    let onBack: () -> Void
    let onExportLocalJson: () -> Void
    let onImportLocalJson: (Bool) -> Void
    let onRestoreFromGoogleDrive: (Bool) -> Void

    @State private var guardExpanded: Bool = false
    @State private var importDialogSource: String? = nil // "local" or "drive"
    @State private var showDeleteDayConfirm: Bool = false
    @State private var showClearAllConfirm: Bool = false

    private let stayDurationOptions = [5, 10, 15, 20, 30]
    private let stayRadiusOptions = [30, 45, 60, 80, 100]
    private let recordingIntervalOptions = [2, 3, 5]

    var body: some View {
        VStack(spacing: 0) {
            // Header bar
            HStack(spacing: 12) {
                Button(action: onBack) {
                    ZStack {
                        Circle()
                            .fill(palette.cardSurface)
                        Circle()
                            .strokeBorder(palette.cardBorder, lineWidth: 0.5)
                        Image(systemName: "arrow.left")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                    }
                    .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回")

                Text("设置")
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.4)
                    .foregroundStyle(palette.textPrimary)

                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            // Main settings list
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    // Section 1: 后台运行
                    VStack(alignment: .leading, spacing: 0) {
                        minimalSectionTitle("后台运行")
                        MinimalGroupedCard {
                            backgroundGuardSection
                            insetDivider
                            switchRow(
                                title: "开机自动恢复记录",
                                subtitle: "重启设备后自动拉起定位服务",
                                isOn: viewModel.settings.autoStartOnBoot
                            ) { enabled in
                                viewModel.setAutoStartOnBoot(enabled)
                            }
                            insetDivider
                            VStack(alignment: .leading, spacing: 0) {
                                HStack {
                                    Text("轨迹打点间隔")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(palette.textPrimary)
                                    Spacer()
                                    Text("\(viewModel.settings.recordingIntervalSeconds) 秒")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(palette.isDark ? palette.accentPrimary : palette.accentPillFill)
                                }

                                Spacer().frame(height: 10)

                                MinimalSegmentedSelector(
                                    options: recordingIntervalOptions,
                                    selected: viewModel.settings.recordingIntervalSeconds,
                                    label: { "\($0)秒" },
                                    onSelect: { viewModel.setRecordingIntervalSeconds($0) }
                                )
                            }
                            .padding(18)
                        }
                    }

                    // Section 2: 停留识别
                    VStack(alignment: .leading, spacing: 0) {
                        minimalSectionTitle("停留识别")
                        MinimalGroupedCard(contentPadding: 18) {
                            VStack(alignment: .leading, spacing: 0) {
                                HStack {
                                    Text("停留打点时长")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(palette.textPrimary)
                                    Spacer()
                                    Text("\(viewModel.settings.stayThresholdMinutes) 分钟")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(palette.isDark ? palette.accentPrimary : palette.accentPillFill)
                                }

                                Spacer().frame(height: 10)

                                MinimalSegmentedSelector(
                                    options: stayDurationOptions,
                                    selected: viewModel.settings.stayThresholdMinutes,
                                    label: { "\($0)分" },
                                    onSelect: { viewModel.setStayThresholdMinutes($0) }
                                )

                                Spacer().frame(height: 18)
                                Rectangle()
                                    .fill(palette.dividerColor)
                                    .frame(height: 0.5)
                                Spacer().frame(height: 16)

                                HStack {
                                    Text("停留聚合半径")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(palette.textPrimary)
                                    Spacer()
                                    Text("\(viewModel.settings.stayRadiusMeters) 米")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(palette.isDark ? palette.accentPrimary : palette.accentPillFill)
                                }

                                Spacer().frame(height: 10)

                                MinimalSegmentedSelector(
                                    options: stayRadiusOptions,
                                    selected: viewModel.settings.stayRadiusMeters,
                                    label: { "\($0)m" },
                                    onSelect: { viewModel.setStayRadiusMeters($0) }
                                )
                            }
                        }
                    }

                    // Section 3: 外观
                    VStack(alignment: .leading, spacing: 0) {
                        minimalSectionTitle("外观")
                        MinimalGroupedCard {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("主题强调色")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(palette.textPrimary)

                                Spacer().frame(height: 14)

                                // 6 preset color chips
                                HStack(spacing: 0) {
                                    ForEach(ThemePaletteDefaults.presets) { preset in
                                        let isSelected = (viewModel.settings.themePresetId == preset.id)
                                        Button {
                                            viewModel.selectThemePreset(preset.id)
                                        } label: {
                                            VStack(spacing: 5) {
                                                ZStack {
                                                    Circle()
                                                        .fill(Color(argb: preset.accentArgb))
                                                        .frame(width: 34, height: 34)
                                                        .overlay(
                                                            Circle()
                                                                .strokeBorder(
                                                                    isSelected ? palette.textPrimary : Color.black.opacity(0.08),
                                                                    lineWidth: isSelected ? 2.0 : 0.5
                                                                )
                                                        )
                                                    if isSelected {
                                                        Image(systemName: "checkmark")
                                                            .font(.system(size: 14, weight: .bold))
                                                            .foregroundStyle(palette.obsidianSurface)
                                                    }
                                                }

                                                Text(preset.name)
                                                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                                                    .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                                                    .lineLimit(1)
                                                    .minimumScaleFactor(0.8)
                                            }
                                            .frame(maxWidth: .infinity)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }

                                Spacer().frame(height: 16)

                                Text("自定义色相")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(palette.textSecondary)

                                Spacer().frame(height: 10)

                                MinimalRainbowHueBar(
                                    currentHue: currentCustomHue(),
                                    onHueChange: { hue in
                                        let argb = AppThemePalette.hsvToArgb(h: hue, s: 0.72, v: 0.96)
                                        viewModel.setCustomAccentColor(argb)
                                    }
                                )
                            }
                            .padding(18)

                            insetDivider

                            switchRow(
                                title: "深色模式",
                                subtitle: "界面与地图底图同步切换",
                                isOn: viewModel.settings.darkMode
                            ) { dark in
                                viewModel.setDarkMode(dark)
                            }
                        }
                    }

                    // Section 4: 常用地点 (N) — only when non-empty
                    if !viewModel.savedPlaces.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            minimalSectionTitle("常用地点 (\(viewModel.savedPlaces.count))")
                            MinimalGroupedCard {
                                ForEach(Array(viewModel.savedPlaces.enumerated()), id: \.element.id) { idx, place in
                                    HStack(spacing: 12) {
                                        Image(systemName: "mappin.circle.fill")
                                            .font(.system(size: 19))
                                            .foregroundStyle(palette.isDark ? palette.accentPrimary : palette.accentPillFill)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(place.name)
                                                .font(.system(size: 15, weight: .medium))
                                                .foregroundStyle(palette.textPrimary)
                                                .lineLimit(1)

                                            let sub = (place.note?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                                                ? place.note!
                                                : String(format: "%.5f, %.5f", place.latitude, place.longitude)
                                            Text(sub)
                                                .font(.system(size: 12))
                                                .foregroundStyle(palette.textSecondary)
                                                .lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                        Button {
                                            viewModel.deleteSavedPlace(recordId: place.recordId)
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 16))
                                                .foregroundStyle(palette.textSecondary)
                                                .frame(width: 34, height: 34)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("删除")
                                    }
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 12)

                                    if idx < viewModel.savedPlaces.count - 1 {
                                        insetDivider
                                    }
                                }
                            }
                        }
                    }

                    // Section 5: 导出与云盘备份
                    VStack(alignment: .leading, spacing: 0) {
                        minimalSectionTitle("导出与云盘备份")
                        MinimalGroupedCard {
                            minimalListRow(
                                icon: "arrow.down.doc",
                                title: "导出当日轨迹 (.gpx)",
                                subtitle: viewModel.selectedDate
                            ) {
                                viewModel.exportSelectedDayGpx()
                            }
                            insetDivider
                            minimalListRow(
                                icon: "square.and.arrow.down",
                                title: "导出本地完整备份 (.json)",
                                subtitle: nil
                            ) {
                                onExportLocalJson()
                            }
                            insetDivider
                            minimalListRow(
                                icon: "doc.badge.arrow.up",
                                title: "从本地备份恢复",
                                subtitle: nil
                            ) {
                                importDialogSource = "local"
                            }
                            insetDivider
                            minimalListRow(
                                icon: "icloud.and.arrow.up",
                                title: "备份到 Google 云端硬盘",
                                subtitle: viewModel.settings.lastDriveBackupAtMs > 0
                                    ? DailyDateHelper.formatBackupTimestamp(viewModel.settings.lastDriveBackupAtMs)
                                    : nil
                            ) {
                                viewModel.backupToGoogleDrive()
                            }
                            insetDivider
                            minimalListRow(
                                icon: "icloud.and.arrow.down",
                                title: "从 Google 云端硬盘恢复",
                                subtitle: nil
                            ) {
                                importDialogSource = "drive"
                            }
                        }
                    }

                    // Section 6: 数据清理
                    VStack(alignment: .leading, spacing: 0) {
                        minimalSectionTitle("数据清理")
                        MinimalGroupedCard {
                            minimalListRow(
                                icon: "trash",
                                title: "删除当日记录",
                                subtitle: viewModel.selectedDate
                            ) {
                                showDeleteDayConfirm = true
                            }
                            insetDivider
                            minimalListRow(
                                icon: "trash.fill",
                                title: "清空全部本地数据",
                                subtitle: nil,
                                isDestructive: true
                            ) {
                                showClearAllConfirm = true
                            }
                        }
                    }

                    Spacer().frame(height: 16)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
        }
        .background(palette.backgroundBase.ignoresSafeArea())
        .onAppear {
            guardExpanded = !viewModel.guardStatus.allReady
            viewModel.trackingService.refreshGuardStatus()
        }
        // Import Mode Choice Dialog (Local / Google Drive)
        .confirmationDialog(
            importDialogSource == "drive" ? "从云端硬盘恢复" : "选择导入方式",
            isPresented: Binding(
                get: { importDialogSource != nil },
                set: { if !$0 { importDialogSource = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("合并导入") {
                let src = importDialogSource
                importDialogSource = nil
                if src == "drive" {
                    onRestoreFromGoogleDrive(false)
                } else {
                    onImportLocalJson(false)
                }
            }
            Button("清空覆盖", role: .destructive) {
                let src = importDialogSource
                importDialogSource = nil
                if src == "drive" {
                    onRestoreFromGoogleDrive(true)
                } else {
                    onImportLocalJson(true)
                }
            }
            Button("取消", role: .cancel) {
                importDialogSource = nil
            }
        } message: {
            Text(
                importDialogSource == "drive"
                    ? "将在系统文件选择器中选取「云端硬盘 (Google Drive)」里的 DailyTrace_Backup_*.json 备份文件。"
                    : "你可以与现有记录合并，或先清空本机再完全覆盖恢复。"
            )
        }
        // Delete Day Confirmation
        .alert("删除 \(viewModel.selectedDate) 记录", isPresented: $showDeleteDayConfirm) {
            Button("确认删除", role: .destructive) {
                viewModel.deleteSelectedDayData()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("确定要删除该日期的全部轨迹点与停留点吗？此操作无法撤销。")
        }
        // Clear All Data Confirmation
        .alert("清空全部本地数据", isPresented: $showClearAllConfirm) {
            Button("确认清空", role: .destructive) {
                viewModel.clearAllLocalData()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将永久删除本机所有日期的轨迹、停留点与常用地点。确定继续？")
        }
    }

    // MARK: - Section 1 Background Guard Expandable Card

    private var backgroundGuardSection: some View {
        let guardStatus = viewModel.guardStatus
        let ready = guardStatus.allReady

        return VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.22)) {
                    guardExpanded.toggle()
                }
            } label: {
                HStack(spacing: 12) {
                    Circle()
                        .fill(ready ? (palette.isDark ? palette.accentPrimary : palette.accentPillFill) : Color(argb: 0xFFF59E0B))
                        .frame(width: 9, height: 9)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(ready ? "持续后台守护已就绪" : "后台守护权限待完善")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                        Text(ready ? "息屏与锁屏后均可正常记录" : "点击补齐权限以防系统杀后台")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: guardExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 15)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if guardExpanded {
                insetDivider
                minimalPermissionRow(
                    title: "精确位置权限",
                    granted: guardStatus.hasFineLocation
                ) {
                    viewModel.trackingService.requestLocationWhenInUsePermission()
                }
                insetDivider
                minimalPermissionRow(
                    title: "后台定位（始终允许）",
                    granted: guardStatus.hasBackgroundLocation
                ) {
                    viewModel.trackingService.requestBackgroundLocationPermission()
                }
                insetDivider
                minimalPermissionRow(
                    title: "常驻通知权限",
                    granted: guardStatus.hasNotification
                ) {
                    viewModel.trackingService.requestNotificationPermission()
                }
                insetDivider
                minimalPermissionRow(
                    title: "忽略电池优化",
                    granted: guardStatus.ignoresBatteryOptimizations
                ) {
                    viewModel.trackingService.requestBackgroundRefreshSettings()
                }
                insetDivider
                minimalPermissionRow(
                    title: "健身运动（计步与出行识别）",
                    granted: guardStatus.hasActivityRecognition
                ) {
                    viewModel.trackingService.requestActivityRecognitionPermission()
                }
            }
        }
    }

    // MARK: - Helper Rows & Subcomponents

    private func minimalSectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .tracking(0.4)
            .foregroundStyle(palette.textSecondary)
            .padding(.leading, 10)
            .padding(.bottom, 8)
    }

    private var insetDivider: some View {
        Rectangle()
            .fill(palette.dividerColor)
            .frame(height: 0.5)
            .padding(.leading, 18)
    }

    private func minimalPermissionRow(
        title: String,
        granted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 14))
                .foregroundStyle(palette.textPrimary)
            Spacer()
            if granted {
                Text("已开启")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.isDark ? palette.accentPrimary : palette.accentPillFill)
            } else {
                Button(action: action) {
                    Text("去开启")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(palette.obsidianSurface))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
    }

    private func switchRow(
        title: String,
        subtitle: String,
        isOn: Bool,
        onToggle: @escaping (Bool) -> Void
    ) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            MinimalSpringSwitch(checked: isOn, onCheckedChange: onToggle)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
    }

    private func minimalListRow(
        icon: String,
        title: String,
        subtitle: String?,
        isDestructive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let tint: Color = isDestructive ? Color(argb: 0xFFEF4444) : palette.textPrimary
        let iconTint: Color = isDestructive
            ? Color(argb: 0xFFEF4444)
            : (palette.isDark ? palette.accentPrimary : palette.accentPillFill)

        return Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(iconTint)
                    .frame(width: 22)

                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.textSecondary.opacity(0.55))
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 15)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func currentCustomHue() -> Double {
        let argb = viewModel.settings.resolvedAccentArgb
        let (h, _, _) = AppThemePalette.argbToHsv(argb)
        return h
    }
}

// MARK: - MinimalSpringSwitch (Exact 46 x 26pt Spring Switch)

private struct MinimalSpringSwitch: View {
    @Environment(\.appPalette) private var palette

    let checked: Bool
    let onCheckedChange: (Bool) -> Void

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                onCheckedChange(!checked)
            }
        } label: {
            ZStack(alignment: checked ? .trailing : .leading) {
                Capsule()
                    .fill(
                        checked
                            ? (palette.isDark ? palette.accentPrimary : palette.accentPillFill)
                            : palette.textSecondary.opacity(0.24)
                    )
                    .frame(width: 46, height: 26)

                Circle()
                    .fill(Color.white)
                    .frame(width: 22, height: 22)
                    .shadow(color: Color.black.opacity(0.16), radius: 2, x: 0, y: 1)
                    .padding(2)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - MinimalSegmentedSelector (Exact 34pt Height Segmented Pill Row)

private struct MinimalSegmentedSelector<T: Hashable>: View {
    @Environment(\.appPalette) private var palette

    let options: [T]
    let selected: T
    let label: (T) -> String
    let onSelect: (T) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.self) { item in
                let isSelected = (item == selected)
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        onSelect(item)
                    }
                } label: {
                    Text(label(item))
                        .font(.system(size: 13, weight: isSelected ? .bold : .medium))
                        .foregroundStyle(isSelected ? Color.white : palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isSelected ? palette.obsidianSurface : Color.clear)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(palette.backgroundBase)
        )
    }
}

// MARK: - MinimalRainbowHueBar (Exact 9-Stop Rainbow Bar from SettingsScreen.kt)

private struct MinimalRainbowHueBar: View {
    let currentHue: Double
    let onHueChange: (Double) -> Void

    private let spectrumColors: [Color] = [
        Color(argb: 0xFFFF4D4F),
        Color(argb: 0xFFFFA53B),
        Color(argb: 0xFFA6FF54),
        Color(argb: 0xFF2FE684),
        Color(argb: 0xFF38C7FF),
        Color(argb: 0xFF6366F1),
        Color(argb: 0xFFA78BFA),
        Color(argb: 0xFFFF5E7E),
        Color(argb: 0xFFFF4D4F)
    ]

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1.0)
            let thumbSize: CGFloat = 22
            let fraction = min(max(currentHue / 360.0, 0.0), 1.0)
            let thumbX = thumbSize / 2.0 + CGFloat(fraction) * max(0, width - thumbSize)
            let previewColor = Color(argb: AppThemePalette.hsvToArgb(h: currentHue, s: 0.72, v: 0.96))

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: spectrumColors,
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(height: 8)

                Circle()
                    .fill(previewColor)
                    .frame(width: thumbSize, height: thumbSize)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 2.5))
                    .shadow(color: Color.black.opacity(0.24), radius: 4, x: 0, y: 2)
                    .position(x: thumbX, y: 14)
            }
            .frame(height: 28)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let clampedX = min(max(value.location.x, 0), width)
                        let newHue = Double(clampedX / width) * 360.0
                        onHueChange(newHue)
                    }
            )
        }
        .frame(height: 28)
    }
}
