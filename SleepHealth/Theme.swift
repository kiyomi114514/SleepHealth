import SwiftUI
import UIKit

enum SleepTheme {
    // MARK: - Core Palette (shared across tabs & sheets)

    static let background = Color.dynamic(light: 0xF6F4FB, dark: 0x100E18)
    static let card = Color.dynamic(light: 0xFFFFFF, dark: 0x1D192A)
    static let accent = Color.dynamic(light: 0x7138C3, dark: 0xC8A4FF)
    static let warm = Color.dynamic(light: 0xE0780C, dark: 0xFFA133)

    // MARK: - Surfaces & Typography

    static let ink = Color.dynamic(light: 0x1C1629, dark: 0xF8F5FF)
    static let muted = Color.dynamic(light: 0x6B647A, dark: 0xB1A9C4)
    static let line = Color.dynamic(light: 0x12141C, lightAlpha: 0.075, dark: 0xFFFFFF, darkAlpha: 0.095)
    static let soft = Color.dynamic(light: 0x7138C3, lightAlpha: 0.09, dark: 0xB88DFF, darkAlpha: 0.16)
    static let pill = Color.dynamic(light: 0x12141C, lightAlpha: 0.045, dark: 0xFFFFFF, darkAlpha: 0.065)
    static let warmSoft = Color.dynamic(light: 0xF5941C, lightAlpha: 0.14, dark: 0xFFA133, darkAlpha: 0.17)

    // MARK: - Hero Card

    static let hero = Color.dynamic(light: 0xEDE4FF, dark: 0x30204A)
    static let heroLine = Color.dynamic(light: 0x7138C3, lightAlpha: 0.12, dark: 0xA4A2FF, darkAlpha: 0.14)
    static let heroUnit = Color.dynamic(light: 0x12141C, lightAlpha: 0.68, dark: 0xF3F4FA, darkAlpha: 0.72)
    static let heroReason = Color.dynamic(light: 0x5E5172, dark: 0xBDB2CE)
    static let cardShadow = Color.dynamic(light: 0x12162E, lightAlpha: 0.045, dark: 0x000000, darkAlpha: 0.26)

    // MARK: - Night Lake Scenery Palette

    struct SceneryPalette: Sendable {
        let sky1: Color
        let sky2: Color
        let sky3: Color
        let water: Color
        let far: Color
        let mid: Color
        let near: Color
        let pine: Color
        let front: Color
        let haze: Color
        let moon: Color
        let glowInner: Color
        let glowOuter: Color
        let shimmer: Color

        init(colorScheme: ColorScheme) {
            moon = Color(red: 1.0, green: 0.988, blue: 0.914)
            glowInner = Color(red: 1.0, green: 0.984, blue: 0.878).opacity(0.76)
            glowOuter = Color(red: 1.0, green: 0.941, blue: 0.796).opacity(0.0)
            shimmer = Color(red: 1.0, green: 0.973, blue: 0.898)

            if colorScheme == .dark {
                sky1 = Color(hex: 0x221338)
                sky2 = Color(hex: 0x603F92)
                sky3 = Color(hex: 0xD3A6DA)
                water = Color(hex: 0x674998)
                far = Color(hex: 0x8358A6)
                mid = Color(hex: 0x603F84)
                near = Color(hex: 0x472969)
                pine = Color(hex: 0x352055)
                front = Color(hex: 0x1B1030)
                haze = Color(hex: 0x30204A)
            } else {
                sky1 = Color(hex: 0xA181DF)
                sky2 = Color(hex: 0xDEC6FA)
                sky3 = Color(hex: 0xFFE1D7)
                water = Color(hex: 0xBE9EE7)
                far = Color(hex: 0xC0A3EA)
                mid = Color(hex: 0xA083D7)
                near = Color(hex: 0x8462BE)
                pine = Color(hex: 0x6C4AAB)
                front = Color(hex: 0x4B337F)
                haze = Color(hex: 0xEDE4FF)
            }
        }
    }
}

extension SleepStage {
    var color: Color {
        switch self {
        case .deep:
            Color.dynamic(light: 0x5935BD, dark: 0x7753E1)
        case .core:
            Color.dynamic(light: 0x9061E6, dark: 0xAE80FA)
        case .rem:
            Color.dynamic(light: 0xCE9BF1, dark: 0xECC0FA)
        case .awake:
            Color.dynamic(light: 0xFF9256, dark: 0xFF9256)
        case .unspecified:
            Color.dynamic(light: 0xA684EA, dark: 0xB999FA)
        }
    }
}

private extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }

    static func dynamic(
        light lightHex: UInt32,
        lightAlpha: CGFloat = 1,
        dark darkHex: UInt32,
        darkAlpha: CGFloat = 1
    ) -> Color {
        Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let hex = isDark ? darkHex : lightHex
            let alpha = isDark ? darkAlpha : lightAlpha
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255.0,
                green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                blue: CGFloat(hex & 0xFF) / 255.0,
                alpha: alpha
            )
        })
    }
}
