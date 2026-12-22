import SwiftUI
import UIKit

struct ThemePreset: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let name: String
    let accentArgb: UInt32
}

enum ThemePaletteDefaults {
    static let defaultPresetId = "volt_lime"
    static let defaultAccentArgb: UInt32 = 0xFFA6FF54

    static let presets: [ThemePreset] = [
        ThemePreset(id: "volt_lime", name: "荧光青柠", accentArgb: 0xFFA6FF54),
        ThemePreset(id: "emerald_mint", name: "鲜活薄荷", accentArgb: 0xFF2FE684),
        ThemePreset(id: "electric_cyan", name: "冰川电蓝", accentArgb: 0xFF38C7FF),
        ThemePreset(id: "solar_amber", name: "炫彩琥珀", accentArgb: 0xFFFFA53B),
        ThemePreset(id: "hyper_coral", name: "元气珊瑚", accentArgb: 0xFFFF5E7E),
        ThemePreset(id: "neon_violet", name: "迷雾电紫", accentArgb: 0xFFA78BFA)
    ]

    static func normalizeThemePresetId(_ raw: String) -> String {
        switch raw {
        case "lavender_mist": return "neon_violet"
        case "ocean_blue": return "electric_cyan"
        case "forest_mint": return "volt_lime"
        case "coral_rose": return "hyper_coral"
        case "sunset_amber": return "solar_amber"
        default: return raw
        }
    }

    static func resolveAccentArgb(presetId: String, customAccentArgb: UInt32) -> UInt32 {
        let normalized = normalizeThemePresetId(presetId)
        if normalized == "custom" {
            return customAccentArgb | 0xFF000000
        }
        if let preset = presets.first(where: { $0.id == normalized }) {
            return preset.accentArgb
        }
        return defaultAccentArgb
    }
}

struct AppThemePalette: Equatable, Sendable {
    let isDark: Bool
    let accentArgb: UInt32
    let routeLineArgb: UInt32

    let accentPrimary: Color
    let accentPillFill: Color
    let accentSoft: Color
    let onAccent: Color
    let obsidianSurface: Color

    let floatingSurface: Color
    let floatingSurfaceSubtle: Color
    let floatingBorder: Color
    let floatingContent: Color
    let floatingContentSecondary: Color

    let backgroundBase: Color
    let cardSurface: Color
    let cardBorder: Color
    let dividerColor: Color
    let textPrimary: Color
    let textSecondary: Color

    static func fromAccent(argb: UInt32, isDark: Bool) -> AppThemePalette {
        let opaqueArgb: UInt32 = argb | 0xFF000000
        let accentPrimary = Color(argb: opaqueArgb)

        var (h, s, v) = argbToHsv(opaqueArgb)
        if h >= 65.0 && h <= 115.0 {
            h += 28.0
            if h >= 360.0 { h -= 360.0 }
        }
        s = min(max(s, 0.68), 0.90)
        v = min(max(v, 0.56), 0.76)
        let pillFillArgb = hsvToArgb(h: h, s: s, v: v)
        let accentPillFill = Color(argb: pillFillArgb)

        let onAccent = relativeLuminance(opaqueArgb) > 0.44
            ? Color(argb: 0xFF141619)
            : Color.white
        let obsidianSurface = Color(argb: 0xFF16181D)

        if isDark {
            return AppThemePalette(
                isDark: true,
                accentArgb: opaqueArgb,
                routeLineArgb: opaqueArgb,
                accentPrimary: accentPrimary,
                accentPillFill: accentPillFill,
                accentSoft: accentPrimary.opacity(0.18),
                onAccent: onAccent,
                obsidianSurface: obsidianSurface,
                floatingSurface: Color(argb: 0xFF1B1F27).opacity(0.90),
                floatingSurfaceSubtle: Color(argb: 0xFF1B1F27).opacity(0.78),
                floatingBorder: Color.white.opacity(0.12),
                floatingContent: Color(argb: 0xFFF5F7FA),
                floatingContentSecondary: Color(argb: 0xFFA0A8B4),
                backgroundBase: Color(argb: 0xFF0E1014),
                cardSurface: Color(argb: 0xFF171A21),
                cardBorder: Color.white.opacity(0.08),
                dividerColor: Color.white.opacity(0.08),
                textPrimary: Color(argb: 0xFFF5F7FA),
                textSecondary: Color(argb: 0xFF8E96A4)
            )
        } else {
            return AppThemePalette(
                isDark: false,
                accentArgb: opaqueArgb,
                routeLineArgb: pillFillArgb,
                accentPrimary: accentPrimary,
                accentPillFill: accentPillFill,
                accentSoft: accentPillFill.opacity(0.12),
                onAccent: onAccent,
                obsidianSurface: obsidianSurface,
                floatingSurface: Color.white.opacity(0.92),
                floatingSurfaceSubtle: Color.white.opacity(0.82),
                floatingBorder: Color(argb: 0xFF141619).opacity(0.07),
                floatingContent: Color(argb: 0xFF141619),
                floatingContentSecondary: Color(argb: 0xFF6B7280),
                backgroundBase: Color(argb: 0xFFF5F6F8),
                cardSurface: Color.white,
                cardBorder: Color(argb: 0xFF141619).opacity(0.06),
                dividerColor: Color(argb: 0xFF141619).opacity(0.06),
                textPrimary: Color(argb: 0xFF141619),
                textSecondary: Color(argb: 0xFF6E7684)
            )
        }
    }

    static func argbToHsv(_ argb: UInt32) -> (Double, Double, Double) {
        let r = Double((argb >> 16) & 0xFF) / 255.0
        let g = Double((argb >> 8) & 0xFF) / 255.0
        let b = Double(argb & 0xFF) / 255.0

        let maxVal = max(r, max(g, b))
        let minVal = min(r, min(g, b))
        let delta = maxVal - minVal

        var h: Double = 0.0
        if delta > 1e-6 {
            if maxVal == r {
                h = 60.0 * (((g - b) / delta).truncatingRemainder(dividingBy: 6.0))
            } else if maxVal == g {
                h = 60.0 * (((b - r) / delta) + 2.0)
            } else {
                h = 60.0 * (((r - g) / delta) + 4.0)
            }
            if h < 0 { h += 360.0 }
        }
        let s = maxVal <= 1e-6 ? 0.0 : (delta / maxVal)
        return (h, s, maxVal)
    }

    static func hsvToArgb(h: Double, s: Double, v: Double) -> UInt32 {
        let hue = ((h.truncatingRemainder(dividingBy: 360.0)) + 360.0).truncatingRemainder(dividingBy: 360.0)
        let sat = min(max(s, 0.0), 1.0)
        let val = min(max(v, 0.0), 1.0)

        let c = val * sat
        let x = c * (1.0 - abs(((hue / 60.0).truncatingRemainder(dividingBy: 2.0)) - 1.0))
        let m = val - c

        let (r1, g1, b1): (Double, Double, Double)
        switch hue {
        case 0..<60: (r1, g1, b1) = (c, x, 0)
        case 60..<120: (r1, g1, b1) = (x, c, 0)
        case 120..<180: (r1, g1, b1) = (0, c, x)
        case 180..<240: (r1, g1, b1) = (0, x, c)
        case 240..<300: (r1, g1, b1) = (x, 0, c)
        default: (r1, g1, b1) = (c, 0, x)
        }

        let r = UInt32(round((r1 + m) * 255.0)) & 0xFF
        let g = UInt32(round((g1 + m) * 255.0)) & 0xFF
        let b = UInt32(round((b1 + m) * 255.0)) & 0xFF
        return 0xFF000000 | (r << 16) | (g << 8) | b
    }

    static func relativeLuminance(_ argb: UInt32) -> Double {
        func linearize(_ channel: UInt32) -> Double {
            let c = Double(channel & 0xFF) / 255.0
            return c <= 0.03928 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
        }
        let r = linearize(argb >> 16)
        let g = linearize(argb >> 8)
        let b = linearize(argb)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }
}

extension Color {
    init(argb: UInt32) {
        let a = Double((argb >> 24) & 0xFF) / 255.0
        let r = Double((argb >> 16) & 0xFF) / 255.0
        let g = Double((argb >> 8) & 0xFF) / 255.0
        let b = Double(argb & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    static func lerpArgb(_ a: UInt32, _ b: UInt32, fraction tRaw: Double) -> Color {
        let t = min(max(tRaw, 0.0), 1.0)
        let aA = Double((a >> 24) & 0xFF)
        let rA = Double((a >> 16) & 0xFF)
        let gA = Double((a >> 8) & 0xFF)
        let bA = Double(a & 0xFF)

        let aB = Double((b >> 24) & 0xFF)
        let rB = Double((b >> 16) & 0xFF)
        let gB = Double((b >> 8) & 0xFF)
        let bB = Double(b & 0xFF)

        return Color(
            .sRGB,
            red: (rA + (rB - rA) * t) / 255.0,
            green: (gA + (gB - gA) * t) / 255.0,
            blue: (bA + (bB - bA) * t) / 255.0,
            opacity: (aA + (aB - aA) * t) / 255.0
        )
    }
}

extension UIColor {
    convenience init(argb: UInt32) {
        let a = CGFloat((argb >> 24) & 0xFF) / 255.0
        let r = CGFloat((argb >> 16) & 0xFF) / 255.0
        let g = CGFloat((argb >> 8) & 0xFF) / 255.0
        let b = CGFloat(argb & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: a)
    }

    convenience init(argb: UInt32, alphaOverride: CGFloat) {
        let r = CGFloat((argb >> 16) & 0xFF) / 255.0
        let g = CGFloat((argb >> 8) & 0xFF) / 255.0
        let b = CGFloat(argb & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: alphaOverride)
    }
}

private struct ThemePaletteKey: EnvironmentKey {
    static let defaultValue: AppThemePalette = AppThemePalette.fromAccent(
        argb: ThemePaletteDefaults.defaultAccentArgb,
        isDark: false
    )
}

extension EnvironmentValues {
    var appPalette: AppThemePalette {
        get { self[ThemePaletteKey.self] }
        set { self[ThemePaletteKey.self] = newValue }
    }
}
