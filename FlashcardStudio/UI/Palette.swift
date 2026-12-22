import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255, opacity: opacity)
    }

    /// One colour for light mode and another for dark.
    init(light: UInt32, dark: UInt32, darkOpacity: Double = 1) {
        self.init(UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            let alpha = traits.userInterfaceStyle == .dark ? darkOpacity : 1
            return UIColor(red: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                           blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
        })
    }
}

/// Colours follow the web app: violet on lavender, with amber rather than red for a wrong answer.
enum Palette {
    static let bg = Color(light: 0xfbf9ff, dark: 0x12101c)
    static let card = Color(light: 0xffffff, dark: 0x1c192b)
    static let track = Color(light: 0xf1eefa, dark: 0x2a263d)
    static let edge = Color(light: 0xe6e1f3, dark: 0x3b3652)
    static let text = Color(light: 0x231d3d, dark: 0xf4f2fb)
    static let muted = Color(light: 0x625b7c, dark: 0xb3adc8)
    static let main = Color(light: 0x5b48d9, dark: 0xa99cff)
    static let mainEdge = Color(light: 0x3f2fb0, dark: 0x7566d6)
    static let mainInk = Color(light: 0xffffff, dark: 0x17122e)

    static let accent = Color(light: 0x2563eb, dark: 0x2f6fed)
    static let green = Color(light: 0x17966b, dark: 0x3ecf8e)
    static let greenSoft = Color(light: 0xe4f6ef, dark: 0x173528)
    static let greenInk = Color(light: 0x0b6446, dark: 0x7fe3b6)
    static let orange = Color(light: 0xf76b15, dark: 0xff8a3d)
    static let orangeSoft = Color(light: 0xfff0e5, dark: 0x3a2618)
    static let orangeInk = Color(light: 0xa64206, dark: 0xffb585)
    /// A wrong answer: something to try again, not an alarm
    static let retry = Color(light: 0xe08a2c, dark: 0xf0a04b)
    static let retrySoft = Color(light: 0xfff6ea, dark: 0x372a1c)
    static let retryInk = Color(light: 0x8a4b06, dark: 0xffce9a)
    static let red = Color(hex: 0xe5484d)
    static let redSoft = Color(light: 0xfdecec, dark: 0x3a1f22)
    static let redInk = Color(light: 0xa3262b, dark: 0xffa3a3)
    static let violet = Color(light: 0x6d5cff, dark: 0x8b7dff)
    static let violetSoft = Color(light: 0xefedff, dark: 0x27243f)
    static let violetInk = Color(light: 0x4b3bd6, dark: 0xc4bcff)
    static let blueSoft = Color(light: 0xe8efff, dark: 0x1c2a45)
    static let blueInk = Color(light: 0x1d4ed8, dark: 0x9cc0ff)

    /// The dark panel behind the goal ring and results
    static let night = Color(hex: 0x2c2163)
    static let glowOne = Color(hex: 0x8df0ff)
    static let glowTwo = Color(hex: 0x4a6bff)
    static let lit = Color(hex: 0xd8fbff)
    static let miss = Color(hex: 0xff9d5c)
}
