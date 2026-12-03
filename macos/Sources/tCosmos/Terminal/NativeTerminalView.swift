import AppKit
import SwiftUI

public struct NativeTerminalView: NSViewRepresentable {
    @ObservedObject public var session: LiveTerminalSession
    public let theme: TerminalThemePreset
    public let fontFamily: String
    public let fontSize: Double
    public let lineHeight: Double
    public let copyOnSelect: Bool
    public let confirmMultilinePaste: Bool
    public let optionAsMeta: Bool
    public let searchQuery: String
    public let isFocused: Bool
    public let onFocus: () -> Void

    public init(
        session: LiveTerminalSession,
        theme: TerminalThemePreset,
        fontFamily: String,
        fontSize: Double,
        lineHeight: Double,
        copyOnSelect: Bool,
        confirmMultilinePaste: Bool,
        optionAsMeta: Bool,
        searchQuery: String,
        isFocused: Bool,
        onFocus: @escaping () -> Void
    ) {
        self.session = session
        self.theme = theme
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.lineHeight = lineHeight
        self.copyOnSelect = copyOnSelect
        self.confirmMultilinePaste = confirmMultilinePaste
        self.optionAsMeta = optionAsMeta
        self.searchQuery = searchQuery
        self.isFocused = isFocused
        self.onFocus = onFocus
    }

    public func makeNSView(context: Context) -> TerminalCanvasNSView {
        let view = TerminalCanvasNSView()
        view.session = session
        view.onFocus = onFocus
        applyProps(to: view)
        return view
    }

    public func updateNSView(_ nsView: TerminalCanvasNSView, context: Context) {
        if nsView.session !== session {
            nsView.session = session
            nsView.scrollOffsetFromBottom = 0
            nsView.selectionStart = nil
            nsView.selectionEnd = nil
        }
        nsView.onFocus = onFocus
        applyProps(to: nsView)
        if isFocused && nsView.window?.firstResponder !== nsView {
            nsView.window?.makeFirstResponder(nsView)
        }
        nsView.needsDisplay = true
    }

    private func applyProps(to view: TerminalCanvasNSView) {
        view.theme = theme
        view.updateFont(family: fontFamily, size: fontSize, lineHeight: lineHeight)
        view.copyOnSelect = copyOnSelect
        view.confirmMultilinePaste = confirmMultilinePaste
        view.optionAsMeta = optionAsMeta
        view.searchQuery = searchQuery
    }
}

public final class TerminalCanvasNSView: NSView, NSTextInputClient {
    public weak var session: LiveTerminalSession?
    public var theme: TerminalThemePreset = .cosmosDark
    public var copyOnSelect: Bool = false
    public var confirmMultilinePaste: Bool = true
    public var optionAsMeta: Bool = true
    public var searchQuery: String = ""
    public var onFocus: (() -> Void)?

    public var scrollOffsetFromBottom: Int = 0
    public var selectionStart: GridPoint?
    public var selectionEnd: GridPoint?

    private var baseFont: NSFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    private var boldFont: NSFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .bold)
    private var cellWidth: CGFloat = 8
    private var cellHeight: CGFloat = 17
    private var fontAscent: CGFloat = 13

    private var lastFontFamily: String = ""
    private var lastFontSize: Double = 0
    private var lastLineHeight: Double = 0
    private var markedTextStorage = NSMutableAttributedString()

    public override var acceptsFirstResponder: Bool { true }
    public override var isFlipped: Bool { true }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        updateFont(family: "SF Mono", size: 13, lineHeight: 1.25)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        updateFont(family: "SF Mono", size: 13, lineHeight: 1.25)
    }

    public func updateFont(family: String, size: Double, lineHeight: Double) {
        guard family != lastFontFamily || size != lastFontSize || lineHeight != lastLineHeight else { return }
        lastFontFamily = family
        lastFontSize = size
        lastLineHeight = lineHeight

        let cgSize = CGFloat(max(9, min(32, size)))
        let candidate = NSFont(name: family, size: cgSize)
            ?? NSFont.monospacedSystemFont(ofSize: cgSize, weight: .regular)
        baseFont = candidate
        boldFont = NSFontManager.shared.convert(candidate, toHaveTrait: .boldFontMask)

        let advance = ("W" as NSString).size(withAttributes: [.font: baseFont])
        cellWidth = max(5, ceil(advance.width))
        let rawLineHeight = ceil(baseFont.ascender - baseFont.descender + baseFont.leading)
        cellHeight = max(rawLineHeight, ceil(cgSize * CGFloat(max(1.0, lineHeight))))
        fontAscent = baseFont.ascender
        recomputePtyGridSize()
    }

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        recomputePtyGridSize()
    }

    private func recomputePtyGridSize() {
        guard let session else { return }
        let horizontalPadding: CGFloat = 16
        let verticalPadding: CGFloat = 12
        let usableW = max(80, bounds.width - horizontalPadding)
        let usableH = max(40, bounds.height - verticalPadding)
        let cols = max(20, Int(floor(usableW / cellWidth)))
        let rows = max(5, Int(floor(usableH / cellHeight)))
        if cols != session.buffer.cols || rows != session.buffer.rows {
            session.resize(cols: cols, rows: rows)
        }
    }

    public override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // Clear transparent canvas so parent NSVisualEffectView / opacity shines through.
        ctx.clear(bounds)
        guard let session else { return }

        let buffer = session.buffer
        let padX: CGFloat = 8
        let padY: CGFloat = 6

        let totalLines = buffer.totalLinesCount
        let maxOffset = max(0, totalLines - buffer.rows)
        let clampedOffset = min(max(0, scrollOffsetFromBottom), maxOffset)
        let topAbsRow = max(0, totalLines - buffer.rows - clampedOffset)

        let selectionRange: (GridPoint, GridPoint)? = {
            guard let s = selectionStart, let e = selectionEnd, s != e else { return nil }
            return (min(s, e), max(s, e))
        }()

        let searchMatches = searchQuery.isEmpty ? [] : buffer.search(query: searchQuery)

        for visualRow in 0..<buffer.rows {
            let absRow = topAbsRow + visualRow
            let cells = buffer.line(atAbsoluteRow: absRow)
            let y = padY + CGFloat(visualRow) * cellHeight

            for col in 0..<min(cells.count, buffer.cols) {
                let cell = cells[col]
                let x = padX + CGFloat(col) * cellWidth
                let cellRect = CGRect(x: x, y: y, width: cellWidth, height: cellHeight)

                let isSelected: Bool = {
                    guard let (selA, selB) = selectionRange else { return false }
                    let pt = GridPoint(row: absRow, col: col)
                    return pt >= selA && pt <= selB
                }()

                let isSearchHit = !searchMatches.isEmpty && searchMatches.contains {
                    $0.row == absRow && col >= $0.col && col < ($0.col + searchQuery.count)
                }

                var fgColor = resolveColor(cell.fg, isForeground: true)
                var bgColor = resolveColor(cell.bg, isForeground: false)

                if cell.attrs.contains(.inverse) {
                    swap(&fgColor, &bgColor)
                }
                if isSelected {
                    bgColor = theme.selection.nsColor
                } else if isSearchHit {
                    bgColor = NSColor.systemYellow.withAlphaComponent(0.35)
                }

                if let bg = bgColor {
                    ctx.setFillColor(bg.cgColor)
                    ctx.fill(cellRect)
                }

                if cell.char != " " {
                    var finalFg = fgColor ?? theme.foreground.nsColor
                    if cell.attrs.contains(.dim) {
                        finalFg = finalFg.withAlphaComponent(0.6)
                    }
                    let font = cell.attrs.contains(.bold) ? boldFont : baseFont
                    var attrs: [NSAttributedString.Key: Any] = [
                        .font: font,
                        .foregroundColor: finalFg,
                    ]
                    if cell.attrs.contains(.underline) {
                        attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
                    }
                    if cell.attrs.contains(.strikethrough) {
                        attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                    }
                    let str = String(cell.char) as NSString
                    str.draw(at: CGPoint(x: x, y: y + (cellHeight - fontAscent) * 0.25), withAttributes: attrs)
                }
            }
        }

        // Draw cursor when scrolled to live bottom.
        if clampedOffset == 0 && buffer.cursorVisible {
            let cx = padX + CGFloat(buffer.cursorX) * cellWidth
            let cy = padY + CGFloat(buffer.cursorY) * cellHeight
            let cursorRect = CGRect(x: cx, y: cy, width: cellWidth, height: cellHeight)
            let isFirstResponder = window?.firstResponder === self
            if isFirstResponder {
                ctx.setFillColor(theme.cursor.nsColor.withAlphaComponent(0.75).cgColor)
                ctx.fill(cursorRect)
            } else {
                ctx.setStrokeColor(theme.cursor.nsColor.cgColor)
                ctx.setLineWidth(1.2)
                ctx.stroke(cursorRect.insetBy(dx: 0.6, dy: 0.6))
            }
        }
    }

    private func resolveColor(_ color: TerminalCellColor, isForeground: Bool) -> NSColor? {
        switch color {
        case .default:
            return isForeground ? theme.foreground.nsColor : nil
        case .indexed(let idx):
            return xterm256Color(idx)
        case .rgb(let r, let g, let b):
            return RGBColor(r: r, g: g, b: b).nsColor
        }
    }

    private func xterm256Color(_ index: UInt8) -> NSColor {
        let i = Int(index)
        if i < 16 {
            return theme.ansi[i].nsColor
        }
        if i < 232 {
            let offset = i - 16
            let rIdx = offset / 36
            let gIdx = (offset % 36) / 6
            let bIdx = offset % 6
            let levels: [CGFloat] = [0, 95, 135, 175, 215, 255].map { $0 / 255.0 }
            return NSColor(srgbRed: levels[rIdx], green: levels[gIdx], blue: levels[bIdx], alpha: 1.0)
        }
        let gray = CGFloat(8 + (i - 232) * 10) / 255.0
        return NSColor(srgbRed: gray, green: gray, blue: gray, alpha: 1.0)
    }

    // MARK: - Mouse & Scroll

    private func gridPoint(for event: NSEvent) -> GridPoint {
        let local = convert(event.locationInWindow, from: nil)
        guard let buffer = session?.buffer else { return GridPoint(row: 0, col: 0) }
        let col = min(max(0, Int((local.x - 8) / cellWidth)), buffer.cols - 1)
        let visualRow = min(max(0, Int((local.y - 6) / cellHeight)), buffer.rows - 1)
        let totalLines = buffer.totalLinesCount
        let maxOffset = max(0, totalLines - buffer.rows)
        let clampedOffset = min(max(0, scrollOffsetFromBottom), maxOffset)
        let absRow = max(0, totalLines - buffer.rows - clampedOffset) + visualRow
        return GridPoint(row: absRow, col: col)
    }

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        onFocus?()
        let pt = gridPoint(for: event)
        selectionStart = pt
        selectionEnd = pt
        needsDisplay = true
    }

    public override func mouseDragged(with event: NSEvent) {
        selectionEnd = gridPoint(for: event)
        needsDisplay = true
    }

    public override func mouseUp(with event: NSEvent) {
        if copyOnSelect,
           let s = selectionStart,
           let e = selectionEnd,
           s != e,
           let text = session?.buffer.text(from: s, to: e),
           !text.isEmpty {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }

    public override func scrollWheel(with event: NSEvent) {
        guard let session else { return }
        if session.buffer.isAlternateScreen {
            let lines = Int(event.scrollingDeltaY > 0 ? 1 : -1)
            let seq = lines > 0 ? "\u{1B}[A" : "\u{1B}[B"
            session.write(text: seq)
            return
        }
        let delta = Int(round(event.scrollingDeltaY / 3.0))
        if delta != 0 {
            let maxOffset = max(0, session.buffer.totalLinesCount - session.buffer.rows)
            scrollOffsetFromBottom = min(max(0, scrollOffsetFromBottom + delta), maxOffset)
            needsDisplay = true
        }
    }

    // MARK: - Keyboard & Clipboard

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command, let chars = event.charactersIgnoringModifiers?.lowercased() {
            switch chars {
            case "c":
                copySelection()
                return true
            case "v":
                pasteClipboard()
                return true
            case "k":
                session?.buffer.clearAll()
                scrollOffsetFromBottom = 0
                needsDisplay = true
                return true
            default:
                break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    public override func keyDown(with event: NSEvent) {
        guard let session else { return }
        scrollOffsetFromBottom = 0

        if let special = translateSpecialKey(event, appCursor: session.buffer.applicationCursorKeys) {
            session.write(text: special)
            return
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.control),
           let scalar = event.charactersIgnoringModifiers?.unicodeScalars.first {
            let code = scalar.value
            if code >= 0x40 && code <= 0x7E {
                let ctrlByte = UInt8(code & 0x1F)
                session.write(data: Data([ctrlByte]))
                return
            }
        }

        if optionAsMeta && flags.contains(.option),
           let chars = event.charactersIgnoringModifiers, !chars.isEmpty {
            session.write(text: "\u{1B}\(chars)")
            return
        }

        interpretKeyEvents([event])
    }

    private func translateSpecialKey(_ event: NSEvent, appCursor: Bool) -> String? {
        switch event.keyCode {
        case 36, 76: return "\r"        // Return / Keypad Enter
        case 51: return "\u{7F}"        // Backspace (DEL)
        case 48: return event.modifierFlags.contains(.shift) ? "\u{1B}[Z" : "\t"
        case 53: return "\u{1B}"        // Escape
        case 126: return appCursor ? "\u{1B}OA" : "\u{1B}[A" // Up
        case 125: return appCursor ? "\u{1B}OB" : "\u{1B}[B" // Down
        case 124: return appCursor ? "\u{1B}OC" : "\u{1B}[C" // Right
        case 123: return appCursor ? "\u{1B}OD" : "\u{1B}[D" // Left
        case 115: return "\u{1B}[H"     // Home
        case 119: return "\u{1B}[F"     // End
        case 116: return "\u{1B}[5~"    // PageUp
        case 121: return "\u{1B}[6~"    // PageDown
        case 117: return "\u{1B}[3~"    // Forward Delete
        case 122: return "\u{1B}OP"     // F1
        case 120: return "\u{1B}OQ"     // F2
        case 99:  return "\u{1B}OR"     // F3
        case 118: return "\u{1B}OS"     // F4
        case 96:  return "\u{1B}[15~"   // F5
        case 97:  return "\u{1B}[17~"   // F6
        case 98:  return "\u{1B}[18~"   // F7
        case 100: return "\u{1B}[19~"   // F8
        case 101: return "\u{1B}[20~"   // F9
        case 109: return "\u{1B}[21~"   // F10
        case 103: return "\u{1B}[23~"   // F11
        case 111: return "\u{1B}[24~"   // F12
        default: return nil
        }
    }

    public func copySelection() {
        guard let s = selectionStart,
              let e = selectionEnd,
              s != e,
              let text = session?.buffer.text(from: s, to: e),
              !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    public func pasteClipboard() {
        guard let session,
              let text = NSPasteboard.general.string(forType: .string),
              !text.isEmpty else { return }

        if confirmMultilinePaste && text.contains("\n") {
            let alert = NSAlert()
            alert.messageText = "Paste Multiple Lines?"
            alert.informativeText = "Clipboard contains \(text.components(separatedBy: .newlines).count) lines. Pasting may execute multiple commands immediately."
            alert.addButton(withTitle: "Paste")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() != .alertFirstButtonReturn {
                return
            }
        }

        if session.buffer.bracketedPaste {
            session.write(text: "\u{1B}[200~\(text)\u{1B}[201~")
        } else {
            session.write(text: text)
        }
    }

    // MARK: - NSTextInputClient

    public func insertText(_ string: Any, replacementRange: NSRange) {
        markedTextStorage = NSMutableAttributedString()
        let text: String
        if let s = string as? String {
            text = s
        } else if let attr = string as? NSAttributedString {
            text = attr.string
        } else {
            return
        }
        session?.write(text: text)
    }

    public func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        if let s = string as? String {
            markedTextStorage = NSMutableAttributedString(string: s)
        } else if let attr = string as? NSAttributedString {
            markedTextStorage = NSMutableAttributedString(attributedString: attr)
        }
    }

    public func unmarkText() {
        markedTextStorage = NSMutableAttributedString()
    }

    public func selectedRange() -> NSRange { NSRange(location: NSNotFound, length: 0) }
    public func markedRange() -> NSRange {
        markedTextStorage.length > 0 ? NSRange(location: 0, length: markedTextStorage.length) : NSRange(location: NSNotFound, length: 0)
    }
    public func hasMarkedText() -> Bool { markedTextStorage.length > 0 }
    public func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    public func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    public func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let window else { return .zero }
        let local = NSRect(x: 8, y: 24, width: cellWidth, height: cellHeight)
        let winRect = convert(local, to: nil)
        return window.convertToScreen(winRect)
    }
    public func characterIndex(for point: NSPoint) -> Int { 0 }
}
