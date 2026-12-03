import AppKit
import SwiftUI

public enum CosmosBrandTheme {
    public static let royalBlue = Color(red: 0.14, green: 0.39, blue: 0.92)     // #2563EB
    public static let deepCharcoal = Color(red: 0.08, green: 0.10, blue: 0.16)  // #141A29
    public static let skyAccent = Color(red: 0.22, green: 0.74, blue: 0.97)     // #38BDF8

    public static let stateRunning = Color(red: 0.06, green: 0.78, blue: 0.50)  // #10B981
    public static let stateWarning = Color(red: 0.96, green: 0.62, blue: 0.07)  // #F59E0B
    public static let stateInfo = Color(red: 0.23, green: 0.51, blue: 0.96)     // #3B82F6
    public static let stateError = Color(red: 0.94, green: 0.27, blue: 0.27)    // #EF4444
}

public struct RGBColor: Equatable, Sendable {
    public let r: UInt8
    public let g: UInt8
    public let b: UInt8

    public init(_ hex: UInt32) {
        self.r = UInt8((hex >> 16) & 0xFF)
        self.g = UInt8((hex >> 8) & 0xFF)
        self.b = UInt8(hex & 0xFF)
    }

    public init(r: UInt8, g: UInt8, b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    public var nsColor: NSColor {
        NSColor(
            srgbRed: CGFloat(r) / 255.0,
            green: CGFloat(g) / 255.0,
            blue: CGFloat(b) / 255.0,
            alpha: 1.0
        )
    }

    public var swiftUIColor: Color {
        Color(nsColor: nsColor)
    }
}

public enum TerminalThemeGroup: String, Sendable {
    case developer = "Developer"
    case macOSClassic = "macOS Classic"
}

public struct TerminalThemePreset: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let group: TerminalThemeGroup
    public let isLight: Bool
    public let background: RGBColor
    public let foreground: RGBColor
    public let cursor: RGBColor
    public let cursorText: RGBColor
    public let selection: RGBColor
    public let accent: RGBColor
    public let ansi: [RGBColor] // 16 entries (0..7 normal, 8..15 bright)

    public static func preset(for id: String) -> TerminalThemePreset {
        allPresets.first(where: { $0.id == id }) ?? cosmosDark
    }

    public static let cosmosDark = TerminalThemePreset(
        id: "cosmos-dark",
        label: "Cosmos Dark",
        group: .developer,
        isLight: false,
        background: RGBColor(0x0B0F17),
        foreground: RGBColor(0xE2E8F0),
        cursor: RGBColor(0x38BDF8),
        cursorText: RGBColor(0x0B0F17),
        selection: RGBColor(0x1E3A5F),
        accent: RGBColor(0x38BDF8),
        ansi: [
            RGBColor(0x0F172A), RGBColor(0xF87171), RGBColor(0x4ADE80), RGBColor(0xFACC15),
            RGBColor(0x60A5FA), RGBColor(0xC084FC), RGBColor(0x22D3EE), RGBColor(0xE2E8F0),
            RGBColor(0x475569), RGBColor(0xFCA5A5), RGBColor(0x86EFAC), RGBColor(0xFDE047),
            RGBColor(0x93C5FD), RGBColor(0xD8B4FE), RGBColor(0x67E8F9), RGBColor(0xF8FAFC),
        ]
    )

    public static let proDark = TerminalThemePreset(
        id: "pro-dark",
        label: "Pro (macOS)",
        group: .macOSClassic,
        isLight: false,
        background: RGBColor(0x000000),
        foreground: RGBColor(0xF2F2F2),
        cursor: RGBColor(0x4D4D4D),
        cursorText: RGBColor(0xFFFFFF),
        selection: RGBColor(0x414141),
        accent: RGBColor(0xA3A3A3),
        ansi: [
            RGBColor(0x000000), RGBColor(0x990000), RGBColor(0x00A600), RGBColor(0x999900),
            RGBColor(0x2009DB), RGBColor(0xB200B2), RGBColor(0x00A6B2), RGBColor(0xBFBFBF),
            RGBColor(0x666666), RGBColor(0xE50000), RGBColor(0x00D900), RGBColor(0xE5E500),
            RGBColor(0x0000FF), RGBColor(0xE500E5), RGBColor(0x00E5E5), RGBColor(0xE5E5E5),
        ]
    )

    public static let homebrew = TerminalThemePreset(
        id: "homebrew",
        label: "Homebrew (macOS)",
        group: .macOSClassic,
        isLight: false,
        background: RGBColor(0x000000),
        foreground: RGBColor(0x00FF00),
        cursor: RGBColor(0x38FE27),
        cursorText: RGBColor(0x000000),
        selection: RGBColor(0x0900E9),
        accent: RGBColor(0x00D900),
        ansi: [
            RGBColor(0x000000), RGBColor(0x990000), RGBColor(0x00A600), RGBColor(0x999900),
            RGBColor(0x0000B2), RGBColor(0xB200B2), RGBColor(0x00A6B2), RGBColor(0xBFBFBF),
            RGBColor(0x666666), RGBColor(0xE50000), RGBColor(0x00D900), RGBColor(0xE5E500),
            RGBColor(0x0000FF), RGBColor(0xE500E5), RGBColor(0x00E5E5), RGBColor(0xE5E5E5),
        ]
    )

    public static let ocean = TerminalThemePreset(
        id: "ocean",
        label: "Ocean (macOS)",
        group: .macOSClassic,
        isLight: false,
        background: RGBColor(0x224FBC),
        foreground: RGBColor(0xFFFFFF),
        cursor: RGBColor(0x7F7F7F),
        cursorText: RGBColor(0xFFFFFF),
        selection: RGBColor(0x216DFF),
        accent: RGBColor(0x7DD3FC),
        ansi: [
            RGBColor(0x000000), RGBColor(0x990000), RGBColor(0x00A600), RGBColor(0x999900),
            RGBColor(0x0000B2), RGBColor(0xB200B2), RGBColor(0x00A6B2), RGBColor(0xBFBFBF),
            RGBColor(0x666666), RGBColor(0xE50000), RGBColor(0x00D900), RGBColor(0xE5E500),
            RGBColor(0x0000FF), RGBColor(0xE500E5), RGBColor(0x00E5E5), RGBColor(0xE5E5E5),
        ]
    )

    public static let dracula = TerminalThemePreset(
        id: "dracula",
        label: "Dracula",
        group: .developer,
        isLight: false,
        background: RGBColor(0x282A36),
        foreground: RGBColor(0xF8F8F2),
        cursor: RGBColor(0xFF79C6),
        cursorText: RGBColor(0x282A36),
        selection: RGBColor(0x44475A),
        accent: RGBColor(0xBD93F9),
        ansi: [
            RGBColor(0x21222C), RGBColor(0xFF5555), RGBColor(0x50FA7B), RGBColor(0xF1FA8C),
            RGBColor(0xBD93F9), RGBColor(0xFF79C6), RGBColor(0x8BE9FD), RGBColor(0xF8F8F2),
            RGBColor(0x6272A4), RGBColor(0xFF6E6E), RGBColor(0x69FF94), RGBColor(0xFFFFA5),
            RGBColor(0xD6ACFF), RGBColor(0xFF92DF), RGBColor(0xA4FFFF), RGBColor(0xFFFFFF),
        ]
    )

    public static let nord = TerminalThemePreset(
        id: "nord",
        label: "Nord",
        group: .developer,
        isLight: false,
        background: RGBColor(0x2E3440),
        foreground: RGBColor(0xD8DEE9),
        cursor: RGBColor(0x88C0D0),
        cursorText: RGBColor(0x2E3440),
        selection: RGBColor(0x434C5E),
        accent: RGBColor(0x88C0D0),
        ansi: [
            RGBColor(0x3B4252), RGBColor(0xBF616A), RGBColor(0xA3BE8C), RGBColor(0xEBCB8B),
            RGBColor(0x81A1C1), RGBColor(0xB48EAD), RGBColor(0x88C0D0), RGBColor(0xE5E9F0),
            RGBColor(0x4C566A), RGBColor(0xBF616A), RGBColor(0xA3BE8C), RGBColor(0xEBCB8B),
            RGBColor(0x81A1C1), RGBColor(0xB48EAD), RGBColor(0x8FBCBB), RGBColor(0xECEFF4),
        ]
    )

    public static let tokyoNight = TerminalThemePreset(
        id: "tokyo-night",
        label: "Tokyo Night",
        group: .developer,
        isLight: false,
        background: RGBColor(0x1A1B26),
        foreground: RGBColor(0xC0CAF5),
        cursor: RGBColor(0x7AA2F7),
        cursorText: RGBColor(0x1A1B26),
        selection: RGBColor(0x283457),
        accent: RGBColor(0x7AA2F7),
        ansi: [
            RGBColor(0x15161E), RGBColor(0xF7768E), RGBColor(0x9ECE6A), RGBColor(0xE0AF68),
            RGBColor(0x7AA2F7), RGBColor(0xBB9AF7), RGBColor(0x7DCFFF), RGBColor(0xA9B1D6),
            RGBColor(0x414868), RGBColor(0xF7768E), RGBColor(0x9ECE6A), RGBColor(0xE0AF68),
            RGBColor(0x7AA2F7), RGBColor(0xBB9AF7), RGBColor(0x7DCFFF), RGBColor(0xC0CAF5),
        ]
    )

    public static let silverAerogel = TerminalThemePreset(
        id: "silver-aerogel",
        label: "Silver Aerogel (macOS)",
        group: .macOSClassic,
        isLight: true,
        background: RGBColor(0xDFDFDF),
        foreground: RGBColor(0x111827),
        cursor: RGBColor(0x2563EB),
        cursorText: RGBColor(0xFFFFFF),
        selection: RGBColor(0xB3D7FF),
        accent: RGBColor(0x2563EB),
        ansi: [
            RGBColor(0x000000), RGBColor(0x990000), RGBColor(0x00A600), RGBColor(0x999900),
            RGBColor(0x0000B2), RGBColor(0xB200B2), RGBColor(0x00A6B2), RGBColor(0x555555),
            RGBColor(0x666666), RGBColor(0xE50000), RGBColor(0x00D900), RGBColor(0xE5E500),
            RGBColor(0x0000FF), RGBColor(0xE500E5), RGBColor(0x00E5E5), RGBColor(0x222222),
        ]
    )

    public static let allPresets: [TerminalThemePreset] = [
        cosmosDark,
        proDark,
        homebrew,
        ocean,
        silverAerogel,
        dracula,
        nord,
        tokyoNight,
    ]
}
