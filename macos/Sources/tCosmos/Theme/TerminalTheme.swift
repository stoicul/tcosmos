import AppKit
import SwiftUI

public enum CosmosBrandTheme {
    public static let royalBlue = Color(red: 0.145, green: 0.388, blue: 0.922)     // #2563EB
    public static let deepCharcoal = Color(red: 0.043, green: 0.059, blue: 0.090)  // #0B0F17
    public static let skyAccent = Color(red: 0.220, green: 0.741, blue: 0.973)     // #38BDF8

    public static let stateRunning = Color(red: 0.290, green: 0.871, blue: 0.502)  // #4ADE80
    public static let stateWarning = Color(red: 0.984, green: 0.749, blue: 0.141)  // #FBBF24
    public static let stateInfo = Color(red: 0.231, green: 0.510, blue: 0.965)     // #3B82F6
    public static let stateError = Color(red: 0.973, green: 0.443, blue: 0.443)    // #F87171
}

/// Design tokens matching the Windows edition's dark-cosmos palette (`app.css`).
public enum CosmosUI {
    public static let bgRoot = Color(hex: 0x0B0F17)
    public static let bgSurface = Color(hex: 0x111827)
    public static let bgElevated = Color(hex: 0x161F30)
    public static let bgHover = Color(hex: 0x1E293B)
    public static let bgActive = Color(hex: 0x243247)
    public static let border = Color(hex: 0x1F2D42)
    public static let borderStrong = Color(hex: 0x2E415E)
    public static let textPrimary = Color(hex: 0xE5EDF7)
    public static let textSecondary = Color(hex: 0x94A3B8)
    public static let textMuted = Color(hex: 0x64748B)
    public static let accent = Color(hex: 0x38BDF8)
    public static let accentStrong = Color(hex: 0x0284C7)
    public static let success = Color(hex: 0x4ADE80)
    public static let warning = Color(hex: 0xFBBF24)
    public static let danger = Color(hex: 0xF87171)

    public static func chromeSurface(translucent: Bool, opacity: Double) -> Color {
        if translucent {
            let alpha = max(0.25, min(0.88, opacity))
            return bgSurface.opacity(alpha)
        }
        return bgSurface
    }

    public static func chromeElevated(translucent: Bool, opacity: Double) -> Color {
        if translucent {
            let alpha = max(0.28, min(0.90, opacity))
            return bgElevated.opacity(alpha)
        }
        return bgElevated
    }

    public static func activeTabSurface(translucent: Bool, opacity: Double) -> Color {
        if translucent {
            let alpha = max(0.30, min(0.88, opacity))
            return bgRoot.opacity(alpha)
        }
        return bgRoot
    }
}

public extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }

    init?(hexString: String?) {
        guard var clean = hexString?.trimmingCharacters(in: .whitespacesAndNewlines), !clean.isEmpty else {
            return nil
        }
        if clean.hasPrefix("#") { clean.removeFirst() }
        if clean.count == 3 {
            clean = clean.map { "\($0)\($0)" }.joined()
        }
        guard clean.count == 6, let val = UInt32(clean, radix: 16) else {
            return nil
        }
        self.init(hex: val)
    }

    var hexString: String? {
        guard let cg = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        let r = Int(round(cg.redComponent * 255))
        let g = Int(round(cg.greenComponent * 255))
        let b = Int(round(cg.blueComponent * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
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

    public var hexString: String {
        String(format: "#%02X%02X%02X", r, g, b)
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

    public var shortLabel: String {
        label.replacingOccurrences(of: " (macOS)", with: "")
    }

    public static func preset(for id: String) -> TerminalThemePreset {
        let resolvedId = id == "nord" ? "midnight-slate" : id
        return allPresets.first(where: { $0.id == resolvedId }) ?? cosmosDark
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
        accent: RGBColor(0x60A5FA),
        ansi: [
            RGBColor(0x000000), RGBColor(0x990000), RGBColor(0x00A600), RGBColor(0x999900),
            RGBColor(0x0000B2), RGBColor(0xB200B2), RGBColor(0x00A6B2), RGBColor(0xBFBFBF),
            RGBColor(0x666666), RGBColor(0xE50000), RGBColor(0x00D900), RGBColor(0xE5E500),
            RGBColor(0x0000FF), RGBColor(0xE500E5), RGBColor(0x00E5E5), RGBColor(0xFFFFFF),
        ]
    )

    public static let grass = TerminalThemePreset(
        id: "grass",
        label: "Grass (macOS)",
        group: .macOSClassic,
        isLight: false,
        background: RGBColor(0x13773D),
        foreground: RGBColor(0xFFF0A5),
        cursor: RGBColor(0x8C2800),
        cursorText: RGBColor(0xFFF0A5),
        selection: RGBColor(0xB64926),
        accent: RGBColor(0x86EFAC),
        ansi: [
            RGBColor(0x000000), RGBColor(0xBB0000), RGBColor(0x00BB00), RGBColor(0xE7B000),
            RGBColor(0x0000A3), RGBColor(0x950062), RGBColor(0x00BBBB), RGBColor(0xBBBBBB),
            RGBColor(0x555555), RGBColor(0xBB0000), RGBColor(0x00BB00), RGBColor(0xE7B000),
            RGBColor(0x0000BB), RGBColor(0xFF55FF), RGBColor(0x55FFFF), RGBColor(0xFFFFFF),
        ]
    )

    public static let redSands = TerminalThemePreset(
        id: "red-sands",
        label: "Red Sands (macOS)",
        group: .macOSClassic,
        isLight: false,
        background: RGBColor(0x7A251E),
        foreground: RGBColor(0xD7C9A7),
        cursor: RGBColor(0xFFFFFF),
        cursorText: RGBColor(0x7A251E),
        selection: RGBColor(0xA4A390),
        accent: RGBColor(0xF97316),
        ansi: [
            RGBColor(0x000000), RGBColor(0xFF3F00), RGBColor(0x00BB00), RGBColor(0xE7B000),
            RGBColor(0x0072FF), RGBColor(0xBB00BB), RGBColor(0x00BBBB), RGBColor(0xBBBBBB),
            RGBColor(0x555555), RGBColor(0xBB0000), RGBColor(0x00BB00), RGBColor(0xE7B000),
            RGBColor(0x0072AE), RGBColor(0xFF55FF), RGBColor(0x55FFFF), RGBColor(0xFFFFFF),
        ]
    )

    public static let manPage = TerminalThemePreset(
        id: "man-page",
        label: "Man Page (macOS)",
        group: .macOSClassic,
        isLight: true,
        background: RGBColor(0xFEF49C),
        foreground: RGBColor(0x000000),
        cursor: RGBColor(0x7F7F7F),
        cursorText: RGBColor(0xFEF49C),
        selection: RGBColor(0xBFB875),
        accent: RGBColor(0xCA8A04),
        ansi: [
            RGBColor(0x000000), RGBColor(0xCC0000), RGBColor(0x00A600), RGBColor(0x999900),
            RGBColor(0x0000B2), RGBColor(0xB200B2), RGBColor(0x00A6B2), RGBColor(0xBFBFBF),
            RGBColor(0x666666), RGBColor(0xE50000), RGBColor(0x00D900), RGBColor(0xE5E500),
            RGBColor(0x0000FF), RGBColor(0xE500E5), RGBColor(0x00E5E5), RGBColor(0xE5E5E5),
        ]
    )

    public static let novel = TerminalThemePreset(
        id: "novel",
        label: "Novel (macOS)",
        group: .macOSClassic,
        isLight: true,
        background: RGBColor(0xDFDBC3),
        foreground: RGBColor(0x3B2322),
        cursor: RGBColor(0x73635A),
        cursorText: RGBColor(0xDFDBC3),
        selection: RGBColor(0xA4A390),
        accent: RGBColor(0x92400E),
        ansi: [
            RGBColor(0x000000), RGBColor(0xCC0000), RGBColor(0x009600), RGBColor(0xD06B00),
            RGBColor(0x0000CC), RGBColor(0xCC00CC), RGBColor(0x0087CC), RGBColor(0xCCCCCC),
            RGBColor(0x808080), RGBColor(0xCC0000), RGBColor(0x009600), RGBColor(0xD06B00),
            RGBColor(0x0000CC), RGBColor(0xCC00CC), RGBColor(0x0087CC), RGBColor(0xFFFFFF),
        ]
    )

    public static let silverAerogel = TerminalThemePreset(
        id: "silver-aerogel",
        label: "Silver Aerogel (macOS)",
        group: .macOSClassic,
        isLight: true,
        background: RGBColor(0x929292),
        foreground: RGBColor(0x000000),
        cursor: RGBColor(0xE2E2E2),
        cursorText: RGBColor(0x000000),
        selection: RGBColor(0x65678A),
        accent: RGBColor(0xCBD5E1),
        ansi: [
            RGBColor(0x000000), RGBColor(0x990000), RGBColor(0x00A600), RGBColor(0x999900),
            RGBColor(0x0000B2), RGBColor(0xB200B2), RGBColor(0x00A6B2), RGBColor(0xBFBFBF),
            RGBColor(0x666666), RGBColor(0xE50000), RGBColor(0x00D900), RGBColor(0xE5E500),
            RGBColor(0x0000FF), RGBColor(0xE500E5), RGBColor(0x00E5E5), RGBColor(0xE5E5E5),
        ]
    )

    public static let basicLight = TerminalThemePreset(
        id: "basic-light",
        label: "Basic Light (macOS)",
        group: .macOSClassic,
        isLight: true,
        background: RGBColor(0xFFFFFF),
        foreground: RGBColor(0x0F172A),
        cursor: RGBColor(0x475569),
        cursorText: RGBColor(0xFFFFFF),
        selection: RGBColor(0xBAE6FD),
        accent: RGBColor(0x0284C7),
        ansi: [
            RGBColor(0x1E293B), RGBColor(0xDC2626), RGBColor(0x16A34A), RGBColor(0xCA8A04),
            RGBColor(0x2563EB), RGBColor(0x9333EA), RGBColor(0x0891B2), RGBColor(0xCBD5E1),
            RGBColor(0x64748B), RGBColor(0xEF4444), RGBColor(0x22C55E), RGBColor(0xEAB308),
            RGBColor(0x3B82F6), RGBColor(0xA855F7), RGBColor(0x06B6D4), RGBColor(0xF8FAFC),
        ]
    )

    public static let dracula = TerminalThemePreset(
        id: "dracula",
        label: "Dracula",
        group: .developer,
        isLight: false,
        background: RGBColor(0x282A36),
        foreground: RGBColor(0xF8F8F2),
        cursor: RGBColor(0xF8F8F2),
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

    public static let tokyoNight = TerminalThemePreset(
        id: "tokyo-night",
        label: "Tokyo Night",
        group: .developer,
        isLight: false,
        background: RGBColor(0x1A1B26),
        foreground: RGBColor(0xC0CAF5),
        cursor: RGBColor(0xC0CAF5),
        cursorText: RGBColor(0x1A1B26),
        selection: RGBColor(0x33467C),
        accent: RGBColor(0x7AA2F7),
        ansi: [
            RGBColor(0x15161E), RGBColor(0xF7768E), RGBColor(0x9ECE6A), RGBColor(0xE0AF68),
            RGBColor(0x7AA2F7), RGBColor(0xBB9AF7), RGBColor(0x7DCFFF), RGBColor(0xA9B1D6),
            RGBColor(0x414868), RGBColor(0xF7768E), RGBColor(0x9ECE6A), RGBColor(0xE0AF68),
            RGBColor(0x7AA2F7), RGBColor(0xBB9AF7), RGBColor(0x7DCFFF), RGBColor(0xC0CAF5),
        ]
    )

    public static let midnightSlate = TerminalThemePreset(
        id: "midnight-slate",
        label: "Nord Slate",
        group: .developer,
        isLight: false,
        background: RGBColor(0x0F141C),
        foreground: RGBColor(0xD8DEE9),
        cursor: RGBColor(0x88C0D0),
        cursorText: RGBColor(0x0F141C),
        selection: RGBColor(0x2E3C50),
        accent: RGBColor(0x88C0D0),
        ansi: [
            RGBColor(0x1B222C), RGBColor(0xBF616A), RGBColor(0xA3BE8C), RGBColor(0xEBCB8B),
            RGBColor(0x81A1C1), RGBColor(0xB48EAD), RGBColor(0x88C0D0), RGBColor(0xE5E9F0),
            RGBColor(0x4C566A), RGBColor(0xD08770), RGBColor(0xA3BE8C), RGBColor(0xEBCB8B),
            RGBColor(0x81A1C1), RGBColor(0xB48EAD), RGBColor(0x8FBCBB), RGBColor(0xECEFF4),
        ]
    )

    public static let solarizedDark = TerminalThemePreset(
        id: "solarized-dark",
        label: "Solarized Dark",
        group: .developer,
        isLight: false,
        background: RGBColor(0x002B36),
        foreground: RGBColor(0x93A1A1),
        cursor: RGBColor(0x93A1A1),
        cursorText: RGBColor(0x002B36),
        selection: RGBColor(0x073642),
        accent: RGBColor(0x2AA198),
        ansi: [
            RGBColor(0x073642), RGBColor(0xDC322F), RGBColor(0x859900), RGBColor(0xB58900),
            RGBColor(0x268BD2), RGBColor(0xD33682), RGBColor(0x2AA198), RGBColor(0xEEE8D5),
            RGBColor(0x002B36), RGBColor(0xCB4B16), RGBColor(0x586E75), RGBColor(0x657B83),
            RGBColor(0x839496), RGBColor(0x6C71C4), RGBColor(0x93A1A1), RGBColor(0xFDF6E3),
        ]
    )

    public static let gruvboxDark = TerminalThemePreset(
        id: "gruvbox-dark",
        label: "Gruvbox Dark",
        group: .developer,
        isLight: false,
        background: RGBColor(0x282828),
        foreground: RGBColor(0xEBDBB2),
        cursor: RGBColor(0xEBDBB2),
        cursorText: RGBColor(0x282828),
        selection: RGBColor(0x504945),
        accent: RGBColor(0xFABD2F),
        ansi: [
            RGBColor(0x282828), RGBColor(0xCC241D), RGBColor(0x98971A), RGBColor(0xD79921),
            RGBColor(0x458588), RGBColor(0xB16286), RGBColor(0x689D6A), RGBColor(0xA89984),
            RGBColor(0x928374), RGBColor(0xFB4934), RGBColor(0xB8BB26), RGBColor(0xFABD2F),
            RGBColor(0x83A598), RGBColor(0xD3869B), RGBColor(0x8EC07C), RGBColor(0xEBDBB2),
        ]
    )

    public static let allPresets: [TerminalThemePreset] = [
        cosmosDark,
        proDark,
        homebrew,
        ocean,
        grass,
        redSands,
        manPage,
        novel,
        silverAerogel,
        basicLight,
        dracula,
        tokyoNight,
        midnightSlate,
        solarizedDark,
        gruvboxDark,
    ]
}
