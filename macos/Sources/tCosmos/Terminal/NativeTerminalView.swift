import AppKit
import CoreText
import SwiftUI

public struct NativeTerminalView: NSViewRepresentable {
    @ObservedObject public var session: LiveTerminalSession
    public let paneId: String
    public let theme: TerminalThemePreset
    public let textColorOverride: NSColor?
    public let fontFamily: String
    public let fontSize: Double
    public let lineHeight: Double
    public let cursorStyle: CursorStyle
    public let cursorBlink: Bool
    public let copyOnSelect: Bool
    public let confirmMultilinePaste: Bool
    public let optionAsMeta: Bool
    public let searchQuery: String
    public let searchStep: Int
    public let promptJumpRequest: PromptJumpRequest?
    public let isFocused: Bool
    public let onFocus: () -> Void
    public let onRequestMultilinePaste: ((String) -> Void)?
    public let onRequestFind: (() -> Void)?
    public let onSplitRight: (() -> Void)?
    public let onSplitDown: (() -> Void)?
    public let onAdjustFontSize: ((Double) -> Void)?
    public let onResetFontSize: (() -> Void)?
    public let onHoveredBlockChanged: ((TerminalCommandBlock?, CGFloat) -> Void)?
    public let onStickyBlockChanged: ((TerminalCommandBlock?) -> Void)?
    public let onHoveredLinkChanged: ((DetectedTerminalLink?) -> Void)?
    public let onSendInputData: ((Data) -> Void)?

    public init(
        session: LiveTerminalSession,
        paneId: String,
        theme: TerminalThemePreset,
        textColorOverride: NSColor? = nil,
        fontFamily: String,
        fontSize: Double,
        lineHeight: Double,
        cursorStyle: CursorStyle = .block,
        cursorBlink: Bool = true,
        copyOnSelect: Bool,
        confirmMultilinePaste: Bool,
        optionAsMeta: Bool,
        searchQuery: String,
        searchStep: Int = 0,
        promptJumpRequest: PromptJumpRequest? = nil,
        isFocused: Bool,
        onFocus: @escaping () -> Void,
        onRequestMultilinePaste: ((String) -> Void)? = nil,
        onRequestFind: (() -> Void)? = nil,
        onSplitRight: (() -> Void)? = nil,
        onSplitDown: (() -> Void)? = nil,
        onAdjustFontSize: ((Double) -> Void)? = nil,
        onResetFontSize: (() -> Void)? = nil,
        onHoveredBlockChanged: ((TerminalCommandBlock?, CGFloat) -> Void)? = nil,
        onStickyBlockChanged: ((TerminalCommandBlock?) -> Void)? = nil,
        onHoveredLinkChanged: ((DetectedTerminalLink?) -> Void)? = nil,
        onSendInputData: ((Data) -> Void)? = nil
    ) {
        self.session = session
        self.paneId = paneId
        self.theme = theme
        self.textColorOverride = textColorOverride
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.lineHeight = lineHeight
        self.cursorStyle = cursorStyle
        self.cursorBlink = cursorBlink
        self.copyOnSelect = copyOnSelect
        self.confirmMultilinePaste = confirmMultilinePaste
        self.optionAsMeta = optionAsMeta
        self.searchQuery = searchQuery
        self.searchStep = searchStep
        self.promptJumpRequest = promptJumpRequest
        self.isFocused = isFocused
        self.onFocus = onFocus
        self.onRequestMultilinePaste = onRequestMultilinePaste
        self.onRequestFind = onRequestFind
        self.onSplitRight = onSplitRight
        self.onSplitDown = onSplitDown
        self.onAdjustFontSize = onAdjustFontSize
        self.onResetFontSize = onResetFontSize
        self.onHoveredBlockChanged = onHoveredBlockChanged
        self.onStickyBlockChanged = onStickyBlockChanged
        self.onHoveredLinkChanged = onHoveredLinkChanged
        self.onSendInputData = onSendInputData
    }

    public func makeNSView(context: Context) -> TerminalCanvasNSView {
        let view = TerminalCanvasNSView()
        view.session = session
        view.paneId = paneId
        applyProps(to: view)
        return view
    }

    public func updateNSView(_ nsView: TerminalCanvasNSView, context: Context) {
        let sessionChanged = nsView.session !== session || nsView.paneId != paneId
        if sessionChanged {
            nsView.session = session
            nsView.paneId = paneId
            nsView.scrollOffsetFromBottom = 0
            nsView.selectionStart = nil
            nsView.selectionEnd = nil
            nsView.resetBlockHoverAndStickyState()
        }
        let propsVisualChanged = applyProps(to: nsView)
        if sessionChanged {
            nsView.scheduleGridResize()
        }
        if let req = promptJumpRequest, req.paneId == paneId {
            nsView.handlePromptJumpRequest(req)
        }
        if isFocused && nsView.window?.firstResponder !== nsView {
            // Only steal first responder if no text field/sheet is currently editing.
            let currentFR = nsView.window?.firstResponder
            if !(currentFR is NSTextView) {
                nsView.window?.makeFirstResponder(nsView)
            }
        }
        let focusChanged = nsView.updateFocusedHint(isFocused)
        let revisionChanged = nsView.consumeBufferRevision(session.buffer.revision)
        if sessionChanged || revisionChanged {
            nsView.syncViewportMetadata()
        }
        if sessionChanged || propsVisualChanged || focusChanged || revisionChanged {
            nsView.needsDisplay = true
        }
    }

    @discardableResult
    private func applyProps(to view: TerminalCanvasNSView) -> Bool {
        var visualChanged = false
        if view.theme.id != theme.id {
            view.theme = theme
            visualChanged = true
        }
        if view.textColorOverride != textColorOverride {
            view.textColorOverride = textColorOverride
            visualChanged = true
        }
        if view.updateFont(family: fontFamily, size: fontSize, lineHeight: lineHeight) {
            visualChanged = true
        }
        if view.cursorStyle != cursorStyle {
            view.cursorStyle = cursorStyle
            visualChanged = true
        }
        view.cursorBlink = cursorBlink
        view.copyOnSelect = copyOnSelect
        view.confirmMultilinePaste = confirmMultilinePaste
        view.optionAsMeta = optionAsMeta
        view.onFocus = onFocus
        view.onRequestMultilinePaste = onRequestMultilinePaste
        view.onRequestFind = onRequestFind
        view.onSplitRight = onSplitRight
        view.onSplitDown = onSplitDown
        view.onAdjustFontSize = onAdjustFontSize
        view.onResetFontSize = onResetFontSize
        view.onHoveredBlockChanged = onHoveredBlockChanged
        view.onStickyBlockChanged = onStickyBlockChanged
        view.onHoveredLinkChanged = onHoveredLinkChanged
        view.onSendInputData = onSendInputData
        if view.updateSearch(query: searchQuery, step: searchStep) {
            visualChanged = true
        }
        return visualChanged
    }
}

public final class TerminalCanvasNSView: NSView, NSTextInputClient {
    public weak var session: LiveTerminalSession?
    public var paneId: String = ""
    public var theme: TerminalThemePreset = .cosmosDark
    public var textColorOverride: NSColor?
    public var cursorStyle: CursorStyle = .block
    public var cursorBlink: Bool = true {
        didSet {
            if cursorBlink != oldValue {
                restartBlinkTimer()
            }
        }
    }
    public var copyOnSelect: Bool = false
    public var confirmMultilinePaste: Bool = true
    public var optionAsMeta: Bool = true
    public var searchQuery: String = ""
    public var onFocus: (() -> Void)?
    public var onRequestMultilinePaste: ((String) -> Void)?
    public var onRequestFind: (() -> Void)?
    public var onSplitRight: (() -> Void)?
    public var onSplitDown: (() -> Void)?
    public var onAdjustFontSize: ((Double) -> Void)?
    public var onResetFontSize: (() -> Void)?
    public var onHoveredBlockChanged: ((TerminalCommandBlock?, CGFloat) -> Void)?
    public var onStickyBlockChanged: ((TerminalCommandBlock?) -> Void)?
    public var onHoveredLinkChanged: ((DetectedTerminalLink?) -> Void)?
    public var onSendInputData: ((Data) -> Void)?

    public var scrollOffsetFromBottom: Int = 0
    public var selectionStart: GridPoint?
    public var selectionEnd: GridPoint?

    private var baseFont: NSFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    private var boldFont: NSFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .bold)
    private var italicFont: NSFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    private var boldItalicFont: NSFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .bold)
    private var asciiGlyphsRegular: [CGGlyph] = Array(repeating: 0, count: 128)
    private var asciiGlyphsBold: [CGGlyph] = Array(repeating: 0, count: 128)
    private var asciiGlyphsItalic: [CGGlyph] = Array(repeating: 0, count: 128)
    private var asciiGlyphsBoldItalic: [CGGlyph] = Array(repeating: 0, count: 128)
    private var cellWidth: CGFloat = 8
    private var cellHeight: CGFloat = 17
    private var rawLineHeight: CGFloat = 16

    private var lastFontFamily: String = ""
    private var lastFontSize: Double = 0
    private var lastLineHeight: Double = 0
    private var lastSearchStep: Int = 0
    private var activeMatchIndex: Int = 0
    private var lastRenderedBufferRevision: UInt64 = .max
    private var lastIsFocusedHint: Bool = false
    private var colorSwatchCacheRevision: UInt64 = .max
    private var colorSwatchCache: [Int: [DetectedColorSwatch]] = [:]
    private var windowObservers: [NSObjectProtocol] = []
    private var markedTextStorage = NSMutableAttributedString()
    private var cursorBlinkOn: Bool = true
    private var blinkTimer: Timer?
    private var trackingArea: NSTrackingArea?
    private var hoveredBlockId: UUID?
    private var lastReportedHoveredId: UUID?
    private var lastReportedHoveredY: CGFloat = -1
    private var lastReportedStickyBlock: TerminalCommandBlock?
    private var lastHandledJumpNonce: Int = 0
    private var isDraggingScrollbar: Bool = false
    private var contextMenuBlock: TerminalCommandBlock?
    private var hoveredLink: DetectedTerminalLink?
    private var lastReportedLink: DetectedTerminalLink?
    private var commandKeyHeld: Bool = false
    private var contextMenuLink: DetectedTerminalLink?
    private var decodedImageCache: [UUID: NSImage] = [:]

    public override var acceptsFirstResponder: Bool { true }
    public override var isFlipped: Bool { true }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        _ = updateFont(family: "SF Mono", size: 13, lineHeight: 1.25)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        _ = updateFont(family: "SF Mono", size: 13, lineHeight: 1.25)
    }

    deinit {
        blinkTimer?.invalidate()
        for obs in windowObservers {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    public func consumeBufferRevision(_ revision: UInt64) -> Bool {
        if revision != lastRenderedBufferRevision {
            lastRenderedBufferRevision = revision
            return true
        }
        return false
    }

    public func updateFocusedHint(_ focused: Bool) -> Bool {
        let changed = focused != lastIsFocusedHint
        lastIsFocusedHint = focused
        refreshBlinkTimerState()
        return changed
    }

    public override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok {
            cursorBlinkOn = true
            refreshBlinkTimerState()
            invalidateCursorRect()
        }
        return ok
    }

    public override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok {
            cursorBlinkOn = true
            refreshBlinkTimerState()
            invalidateCursorRect()
        }
        return ok
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    public func resetBlockHoverAndStickyState() {
        hoveredBlockId = nil
        lastReportedHoveredId = nil
        lastReportedHoveredY = -1
        lastReportedStickyBlock = nil
        DispatchQueue.main.async { [weak self] in
            self?.onHoveredBlockChanged?(nil, 0)
            self?.onStickyBlockChanged?(nil)
        }
    }

    public func handlePromptJumpRequest(_ req: PromptJumpRequest) {
        guard req.nonce != lastHandledJumpNonce else { return }
        lastHandledJumpNonce = req.nonce
        if let targetRow = req.targetRow {
            scrollPromptIntoView(targetRow)
        } else if req.direction < 0 {
            jumpToPreviousPrompt()
        } else if req.direction > 0 {
            jumpToNextPrompt()
        }
    }

    public func jumpToPreviousPrompt() {
        guard let buffer = session?.buffer, !buffer.isAlternateScreen else { return }
        let totalLines = buffer.totalLinesCount
        let maxOffset = max(0, totalLines - buffer.rows)
        let clampedOffset = min(max(0, scrollOffsetFromBottom), maxOffset)
        let topAbsRow = max(0, totalLines - buffer.rows - clampedOffset)
        if let target = buffer.previousPromptRow(before: topAbsRow) {
            scrollPromptIntoView(target)
        }
    }

    public func jumpToNextPrompt() {
        guard let buffer = session?.buffer, !buffer.isAlternateScreen else { return }
        let totalLines = buffer.totalLinesCount
        let maxOffset = max(0, totalLines - buffer.rows)
        let clampedOffset = min(max(0, scrollOffsetFromBottom), maxOffset)
        let topAbsRow = max(0, totalLines - buffer.rows - clampedOffset)
        if let target = buffer.nextPromptRow(after: topAbsRow) {
            scrollPromptIntoView(target)
        } else {
            scrollOffsetFromBottom = 0
            syncViewportMetadata()
            needsDisplay = true
        }
    }

    private func scrollPromptIntoView(_ absRow: Int) {
        guard let buffer = session?.buffer else { return }
        let totalLines = buffer.totalLinesCount
        let maxOffset = max(0, totalLines - buffer.rows)
        let targetTop = max(0, min(absRow, max(0, totalLines - buffer.rows)))
        let desiredOffset = totalLines - buffer.rows - targetTop
        scrollOffsetFromBottom = min(max(0, desiredOffset), maxOffset)
        syncViewportMetadata()
        needsDisplay = true
    }

    public func syncViewportMetadata() {
        guard let buffer = session?.buffer else { return }
        if buffer.isAlternateScreen {
            if lastReportedStickyBlock != nil {
                lastReportedStickyBlock = nil
                DispatchQueue.main.async { [weak self] in
                    self?.onStickyBlockChanged?(nil)
                }
            }
            return
        }

        let totalLines = buffer.totalLinesCount
        let maxOffset = max(0, totalLines - buffer.rows)
        let clampedOffset = min(max(0, scrollOffsetFromBottom), maxOffset)
        let topAbsRow = max(0, totalLines - buffer.rows - clampedOffset)

        let sticky: TerminalCommandBlock? = buffer.commandBlocks.last { block in
            guard block.hasExecuted else { return false }
            let endRow = block.endRow ?? max(block.promptRow, totalLines - 1)
            return block.promptRow < topAbsRow && endRow >= topAbsRow
        }

        if sticky != lastReportedStickyBlock {
            lastReportedStickyBlock = sticky
            DispatchQueue.main.async { [weak self] in
                self?.onStickyBlockChanged?(sticky)
            }
        }
    }

    private var shouldBlinkNow: Bool {
        guard cursorBlink,
              let win = window,
              win.isKeyWindow,
              win.occlusionState.contains(.visible),
              win.firstResponder === self else {
            return false
        }
        return true
    }

    private func cursorDirtyRect() -> CGRect {
        guard let buffer = session?.buffer else { return bounds }
        let padX: CGFloat = 12
        let padY: CGFloat = 6
        let cx = padX + CGFloat(buffer.cursorX) * cellWidth
        let cy = padY + CGFloat(buffer.cursorY) * cellHeight
        return CGRect(x: cx - 2, y: cy - 2, width: cellWidth + 4, height: cellHeight + 4)
    }

    private func invalidateCursorRect() {
        setNeedsDisplay(cursorDirtyRect())
    }

    private func restartBlinkTimer() {
        blinkTimer?.invalidate()
        blinkTimer = nil
        cursorBlinkOn = true
        invalidateCursorRect()
        refreshBlinkTimerState()
    }

    public func refreshBlinkTimerState() {
        if shouldBlinkNow {
            guard blinkTimer == nil else { return }
            let timer = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: true) { [weak self] _ in
                guard let self else { return }
                guard self.shouldBlinkNow else {
                    self.refreshBlinkTimerState()
                    return
                }
                self.cursorBlinkOn.toggle()
                self.invalidateCursorRect()
            }
            timer.tolerance = 0.08
            blinkTimer = timer
        } else {
            if blinkTimer != nil {
                blinkTimer?.invalidate()
                blinkTimer = nil
            }
            if !cursorBlinkOn {
                cursorBlinkOn = true
                invalidateCursorRect()
            }
        }
    }

    @discardableResult
    public func updateSearch(query: String, step: Int) -> Bool {
        let queryChanged = query != searchQuery
        let stepChanged = step != lastSearchStep
        searchQuery = query
        lastSearchStep = step
        guard queryChanged || stepChanged else { return false }
        guard !query.isEmpty, let buffer = session?.buffer else {
            activeMatchIndex = 0
            return true
        }
        let matches = buffer.search(query: query)
        guard !matches.isEmpty else {
            activeMatchIndex = 0
            return true
        }
        if queryChanged {
            activeMatchIndex = matches.count - 1
        } else if stepChanged {
            let delta = step >= 0 ? 1 : -1
            activeMatchIndex = (activeMatchIndex + delta + matches.count) % matches.count
        } else {
            activeMatchIndex = min(activeMatchIndex, matches.count - 1)
        }
        if queryChanged || stepChanged {
            scrollToRow(matches[activeMatchIndex].row)
        }
        return true
    }

    private func scrollToRow(_ absRow: Int) {
        guard let buffer = session?.buffer else { return }
        let totalLines = buffer.totalLinesCount
        let maxOffset = max(0, totalLines - buffer.rows)
        let currentTop = max(0, totalLines - buffer.rows - scrollOffsetFromBottom)
        let currentBottom = currentTop + buffer.rows - 1
        if absRow < currentTop || absRow > currentBottom {
            let targetTop = max(0, absRow - buffer.rows / 3)
            let desiredOffset = totalLines - buffer.rows - targetTop
            scrollOffsetFromBottom = min(max(0, desiredOffset), maxOffset)
        }
    }

    @discardableResult
    public func updateFont(family: String, size: Double, lineHeight: Double) -> Bool {
        guard family != lastFontFamily || size != lastFontSize || lineHeight != lastLineHeight else { return false }
        lastFontFamily = family
        lastFontSize = size
        lastLineHeight = lineHeight

        let cgSize = CGFloat(max(9, min(32, size)))
        let cleanFamily = family
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " '\"")) }
            .first { !$0.isEmpty } ?? "SF Mono"

        let candidate = NSFont(name: cleanFamily, size: cgSize)
            ?? NSFont(name: "SF Mono", size: cgSize)
            ?? NSFont.monospacedSystemFont(ofSize: cgSize, weight: .regular)
        baseFont = candidate
        boldFont = NSFontManager.shared.convert(candidate, toHaveTrait: .boldFontMask)
        italicFont = NSFontManager.shared.convert(candidate, toHaveTrait: .italicFontMask)
        boldItalicFont = NSFontManager.shared.convert(boldFont, toHaveTrait: .italicFontMask)
        asciiGlyphsRegular = Self.buildAsciiGlyphTable(for: baseFont)
        asciiGlyphsBold = Self.buildAsciiGlyphTable(for: boldFont)
        asciiGlyphsItalic = Self.buildAsciiGlyphTable(for: italicFont)
        asciiGlyphsBoldItalic = Self.buildAsciiGlyphTable(for: boldItalicFont)

        let advance = ("W" as NSString).size(withAttributes: [.font: baseFont])
        cellWidth = max(5, ceil(advance.width))
        rawLineHeight = ceil(baseFont.ascender - baseFont.descender + baseFont.leading)
        cellHeight = max(rawLineHeight, ceil(cgSize * CGFloat(max(1.0, lineHeight))))
        recomputePtyGridSize()
        return true
    }

    private static func buildAsciiGlyphTable(for font: NSFont) -> [CGGlyph] {
        var chars = [UniChar](repeating: 0, count: 128)
        for i in 0..<128 {
            chars[i] = UniChar(i)
        }
        var glyphs = [CGGlyph](repeating: 0, count: 128)
        CTFontGetGlyphsForCharacters(font as CTFont, &chars, &glyphs, 128)
        return glyphs
    }

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        scheduleGridResize()
    }

    public override func layout() {
        super.layout()
        scheduleGridResize()
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        for obs in windowObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        windowObservers.removeAll()
        if let win = window {
            let names: [NSNotification.Name] = [
                NSWindow.didBecomeKeyNotification,
                NSWindow.didResignKeyNotification,
                NSWindow.didChangeOcclusionStateNotification,
            ]
            for name in names {
                let token = NotificationCenter.default.addObserver(
                    forName: name,
                    object: win,
                    queue: .main
                ) { [weak self] _ in
                    self?.refreshBlinkTimerState()
                    self?.invalidateCursorRect()
                }
                windowObservers.append(token)
            }
        }
        refreshBlinkTimerState()
        scheduleGridResize()
    }

    public func scheduleGridResize() {
        guard bounds.width >= 40, bounds.height >= 24 else { return }
        DispatchQueue.main.async { [weak self] in
            self?.recomputePtyGridSize()
        }
    }

    private func recomputePtyGridSize() {
        guard let session else { return }
        guard bounds.width >= 40, bounds.height >= 24, cellWidth > 0, cellHeight > 0 else { return }
        let horizontalPadding: CGFloat = 24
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

        ctx.clear(dirtyRect)
        guard let session else { return }

        let buffer = session.buffer
        let padX: CGFloat = 12
        let padY: CGFloat = 6

        let totalLines = buffer.totalLinesCount
        let maxOffset = max(0, totalLines - buffer.rows)
        let clampedOffset = min(max(0, scrollOffsetFromBottom), maxOffset)
        let topAbsRow = max(0, totalLines - buffer.rows - clampedOffset)
        let bottomAbsRow = topAbsRow + buffer.rows - 1

        let firstVisualRow = max(0, Int(floor((dirtyRect.minY - padY) / cellHeight)))
        let lastVisualRow = min(buffer.rows - 1, Int(ceil((dirtyRect.maxY - padY) / cellHeight)))

        if colorSwatchCacheRevision != buffer.revision {
            colorSwatchCache.removeAll(keepingCapacity: true)
            colorSwatchCacheRevision = buffer.revision
        }

        // Draw OSC 133 left-gutter command status rails and subtle hover tint.
        if !buffer.isAlternateScreen && !buffer.commandBlocks.isEmpty && (dirtyRect.minX < padX + 2 || hoveredBlockId != nil) {
            for block in buffer.commandBlocks {
                let bStart = block.promptRow
                let bEnd = block.endRow ?? (block.isRunning ? max(bStart, totalLines - 1) : bStart)
                if bEnd < topAbsRow || bStart > bottomAbsRow { continue }

                let visStart = max(0, bStart - topAbsRow)
                let visEnd = min(buffer.rows - 1, bEnd - topAbsRow)
                guard visEnd >= visStart else { continue }
                if visEnd < firstVisualRow || visStart > lastVisualRow { continue }

                let railY = padY + CGFloat(visStart) * cellHeight + 2
                let railH = max(4, CGFloat(visEnd - visStart + 1) * cellHeight - 4)
                let isHovered = (hoveredBlockId == block.id)

                if isHovered && block.hasExecuted {
                    let hoverBgRect = CGRect(
                        x: 10,
                        y: padY + CGFloat(visStart) * cellHeight,
                        width: max(0, bounds.width - 20),
                        height: CGFloat(visEnd - visStart + 1) * cellHeight
                    )
                    if hoverBgRect.intersects(dirtyRect) {
                        ctx.setFillColor(theme.accent.nsColor.withAlphaComponent(0.045).cgColor)
                        ctx.fill(hoverBgRect)
                    }
                }

                let railRect = CGRect(x: 4, y: railY, width: 3, height: railH)
                if railRect.intersects(dirtyRect) {
                    let railColor: NSColor
                    if block.isRunning {
                        railColor = theme.accent.nsColor.withAlphaComponent(isHovered ? 1.0 : 0.92)
                    } else if let code = block.exitCode {
                        if code == 0 {
                            railColor = NSColor(srgbRed: 0.29, green: 0.87, blue: 0.50, alpha: isHovered ? 1.0 : 0.68)
                        } else {
                            railColor = NSColor(srgbRed: 0.97, green: 0.44, blue: 0.44, alpha: isHovered ? 1.0 : 0.92)
                        }
                    } else if block.hasExecuted {
                        railColor = theme.accent.nsColor.withAlphaComponent(isHovered ? 0.85 : 0.45)
                    } else {
                        railColor = effectiveForeground.withAlphaComponent(isHovered ? 0.36 : 0.16)
                    }

                    let railPath = CGPath(roundedRect: railRect, cornerWidth: 1.5, cornerHeight: 1.5, transform: nil)
                    ctx.addPath(railPath)
                    ctx.setFillColor(railColor.cgColor)
                    ctx.fillPath()
                }
            }
        }

        let selectionRange: (GridPoint, GridPoint)? = {
            guard let s = selectionStart, let e = selectionEnd, s != e else { return nil }
            return (min(s, e), max(s, e))
        }()

        let searchMatches = searchQuery.isEmpty ? [] : buffer.search(query: searchQuery)
        let activeMatch: GridPoint? = (!searchMatches.isEmpty && activeMatchIndex < searchMatches.count)
            ? searchMatches[activeMatchIndex]
            : nil
        let textVerticalOffset = max(0, (cellHeight - rawLineHeight) * 0.5)
        let defaultFg = effectiveForeground
        let defaultBg = theme.background.nsColor
        let selectionBg = theme.selection.nsColor
        let activeSearchBg = NSColor.systemOrange.withAlphaComponent(0.65)
        let searchHitBg = NSColor.systemYellow.withAlphaComponent(0.30)
        let hyperlinkColor = theme.accent.nsColor.withAlphaComponent(0.45).cgColor

        if firstVisualRow <= lastVisualRow {
            var runGlyphs: [CGGlyph] = []
            var runPositions: [CGPoint] = []
            runGlyphs.reserveCapacity(buffer.cols)
            runPositions.reserveCapacity(buffer.cols)

            for visualRow in firstVisualRow...lastVisualRow {
                let absRow = topAbsRow + visualRow
                let cells = buffer.line(atAbsoluteRow: absRow)
                let y = padY + CGFloat(visualRow) * cellHeight
                let lineCount = min(cells.count, buffer.cols)
                if lineCount == 0 { continue }

                // Pass 1: Batched background fills
                var bgRunStart = -1
                var bgRunColor: NSColor? = nil
                for col in 0..<lineCount {
                    let cell = cells[col]
                    let isSelected: Bool = {
                        guard let (selA, selB) = selectionRange else { return false }
                        let pt = GridPoint(row: absRow, col: col)
                        return pt >= selA && pt <= selB
                    }()
                    let isActiveSearchHit = activeMatch.map {
                        $0.row == absRow && col >= $0.col && col < ($0.col + searchQuery.count)
                    } ?? false
                    let isSearchHit = !isActiveSearchHit && !searchMatches.isEmpty && searchMatches.contains {
                        $0.row == absRow && col >= $0.col && col < ($0.col + searchQuery.count)
                    }

                    var bgColor = resolveColor(cell.bg, isForeground: false)
                    if cell.attrs.contains(.inverse) {
                        bgColor = resolveColor(cell.fg, isForeground: true) ?? defaultFg
                    }
                    if isSelected {
                        bgColor = selectionBg
                    } else if isActiveSearchHit {
                        bgColor = activeSearchBg
                    } else if isSearchHit {
                        bgColor = searchHitBg
                    }

                    if let bg = bgColor {
                        if let currentBg = bgRunColor, currentBg == bg {
                            // Extend current background run
                        } else {
                            if let currentBg = bgRunColor, bgRunStart >= 0 {
                                ctx.setFillColor(currentBg.cgColor)
                                ctx.fill(CGRect(
                                    x: padX + CGFloat(bgRunStart) * cellWidth,
                                    y: y,
                                    width: CGFloat(col - bgRunStart) * cellWidth,
                                    height: cellHeight
                                ))
                            }
                            bgRunStart = col
                            bgRunColor = bg
                        }
                    } else if let currentBg = bgRunColor, bgRunStart >= 0 {
                        ctx.setFillColor(currentBg.cgColor)
                        ctx.fill(CGRect(
                            x: padX + CGFloat(bgRunStart) * cellWidth,
                            y: y,
                            width: CGFloat(col - bgRunStart) * cellWidth,
                            height: cellHeight
                        ))
                        bgRunStart = -1
                        bgRunColor = nil
                    }
                }
                if let currentBg = bgRunColor, bgRunStart >= 0 {
                    ctx.setFillColor(currentBg.cgColor)
                    ctx.fill(CGRect(
                        x: padX + CGFloat(bgRunStart) * cellWidth,
                        y: y,
                        width: CGFloat(lineCount - bgRunStart) * cellWidth,
                        height: cellHeight
                    ))
                }

                // Pass 2: Batched CoreText glyph runs (exact cell-grid alignment) + vector/Unicode fallback
                var runStyleKey: UInt8 = 255
                var runColor: NSColor? = nil

                func flushGlyphRun() {
                    guard !runGlyphs.isEmpty, let color = runColor else { return }
                    let font = fontForStyleKey(runStyleKey)
                    ctx.saveGState()
                    ctx.setFillColor(color.cgColor)
                    ctx.setTextDrawingMode(.fill)
                    ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
                    CTFontDrawGlyphs(font as CTFont, &runGlyphs, &runPositions, runGlyphs.count, ctx)
                    ctx.restoreGState()
                    runGlyphs.removeAll(keepingCapacity: true)
                    runPositions.removeAll(keepingCapacity: true)
                }

                for col in 0..<lineCount {
                    let cell = cells[col]
                    let x = padX + CGFloat(col) * cellWidth

                    if cell.char != " " {
                        var fgColor = resolveColor(cell.fg, isForeground: true)
                        if cell.attrs.contains(.inverse) {
                            fgColor = resolveColor(cell.bg, isForeground: false) ?? defaultBg
                        }
                        var finalFg = fgColor ?? defaultFg
                        if cell.attrs.contains(.dim) {
                            finalFg = finalFg.withAlphaComponent(0.58)
                        }

                        let singleScalar: UInt32? = (cell.char.unicodeScalars.count == 1)
                            ? cell.char.unicodeScalars.first?.value
                            : nil

                        if let scalar = singleScalar, scalar >= 0x2500 {
                            let cellRect = CGRect(x: x, y: y, width: cellWidth, height: cellHeight)
                            if TerminalVectorGlyphs.draw(
                                scalar: scalar,
                                in: cellRect,
                                color: finalFg,
                                context: ctx
                            ) {
                                continue
                            }
                        }

                        let isBold = cell.attrs.contains(.bold)
                        let isItalic = cell.attrs.contains(.italic)
                        let styleKey: UInt8 = (isBold ? 1 : 0) | (isItalic ? 2 : 0)

                        if let scalar = singleScalar, scalar >= 33, scalar < 127 {
                            let glyph = asciiGlyph(for: Int(scalar), styleKey: styleKey)
                            if glyph != 0 {
                                if styleKey != runStyleKey || runColor != finalFg {
                                    flushGlyphRun()
                                    runStyleKey = styleKey
                                    runColor = finalFg
                                }
                                let font = fontForStyleKey(styleKey)
                                let baselineY = y + textVerticalOffset + font.ascender
                                runGlyphs.append(glyph)
                                runPositions.append(CGPoint(x: x, y: -baselineY))

                                if cell.attrs.contains(.underline) {
                                    ctx.setFillColor(finalFg.cgColor)
                                    ctx.fill(CGRect(x: x, y: baselineY + 1.5, width: cellWidth, height: 1.0))
                                }
                                if cell.attrs.contains(.strikethrough) {
                                    ctx.setFillColor(finalFg.cgColor)
                                    ctx.fill(CGRect(x: x, y: y + cellHeight * 0.5, width: cellWidth, height: 1.0))
                                }
                                if cell.hyperlinkId != 0 {
                                    ctx.setFillColor(hyperlinkColor)
                                    ctx.fill(CGRect(x: x, y: y + cellHeight - 1.5, width: cellWidth, height: 1.0))
                                }
                                continue
                            }
                        }

                        // Non-ASCII / fallback font / emoji / combining cluster
                        flushGlyphRun()
                        let font = fontForStyleKey(styleKey)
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
                        str.draw(at: CGPoint(x: x, y: y + textVerticalOffset), withAttributes: attrs)
                    }

                    if cell.hyperlinkId != 0 {
                        ctx.setFillColor(hyperlinkColor)
                        ctx.fill(CGRect(x: x, y: y + cellHeight - 1.5, width: cellWidth, height: 1.0))
                    }
                }
                flushGlyphRun()

                // Pass 3: Hyperlink underlines for spaces + hovered link + cached color swatches
                if let hl = hoveredLink, hl.row == absRow {
                    let sCol = max(0, hl.startCol)
                    let eCol = min(lineCount - 1, hl.endCol)
                    if sCol <= eCol {
                        let ulX = padX + CGFloat(sCol) * cellWidth
                        let ulW = CGFloat(eCol - sCol + 1) * cellWidth
                        ctx.setFillColor(theme.accent.nsColor.withAlphaComponent(commandKeyHeld ? 1.0 : 0.72).cgColor)
                        ctx.fill(CGRect(x: ulX, y: y + cellHeight - 2.0, width: ulW, height: 1.5))
                    }
                }

                let colorSwatches = cachedColorSwatches(forAbsRow: absRow, cells: cells, lineCount: lineCount)
                for swatch in colorSwatches {
                    let sCol = max(0, swatch.startCol)
                    let eCol = min(lineCount - 1, swatch.endCol)
                    if sCol <= eCol {
                        let ulX = padX + CGFloat(sCol) * cellWidth
                        let ulW = CGFloat(eCol - sCol + 1) * cellWidth
                        ctx.setFillColor(swatch.nsColor.cgColor)
                        ctx.fill(CGRect(x: ulX, y: y + cellHeight - 2.0, width: ulW, height: 2.0))

                        // When preceded by a whitespace cell, paint a crisp inline color chip inside it.
                        if sCol > 0 && cells[sCol - 1].char == " " {
                            let chipSize = min(8.0, max(5.5, cellWidth - 1.5))
                            let chipX = padX + CGFloat(sCol - 1) * cellWidth + (cellWidth - chipSize) * 0.5
                            let chipY = y + (cellHeight - chipSize) * 0.5
                            let chipRect = CGRect(x: chipX, y: chipY, width: chipSize, height: chipSize)
                            let chipPath = CGPath(roundedRect: chipRect, cornerWidth: 2.0, cornerHeight: 2.0, transform: nil)
                            ctx.addPath(chipPath)
                            ctx.setFillColor(swatch.nsColor.cgColor)
                            ctx.fillPath()
                            ctx.addPath(chipPath)
                            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.35).cgColor)
                            ctx.setLineWidth(0.75)
                            ctx.strokePath()
                        }
                    }
                }
            }
        }

        // Draw OSC 1337 inline images overlapping the visible viewport.
        if !buffer.isAlternateScreen && !buffer.inlineImages.isEmpty {
            let viewportRect = CGRect(
                x: padX,
                y: padY,
                width: CGFloat(buffer.cols) * cellWidth,
                height: CGFloat(buffer.rows) * cellHeight
            )
            if viewportRect.intersects(dirtyRect) {
                ctx.saveGState()
                ctx.clip(to: viewportRect)
                for img in buffer.inlineImages {
                    let imgEndRow = img.anchorRow + img.rowSpan - 1
                    if imgEndRow < topAbsRow || img.anchorRow > bottomAbsRow { continue }

                    let boxX = padX + CGFloat(img.anchorCol) * cellWidth
                    let boxY = padY + CGFloat(img.anchorRow - topAbsRow) * cellHeight
                    let boxW = CGFloat(img.colSpan) * cellWidth
                    let boxH = CGFloat(img.rowSpan) * cellHeight
                    let boxRect = CGRect(x: boxX, y: boxY, width: boxW, height: boxH)
                    if !boxRect.intersects(dirtyRect) { continue }

                    let nsImg: NSImage
                    if let cached = decodedImageCache[img.id] {
                        nsImg = cached
                    } else if let created = NSImage(data: img.imageData) {
                        decodedImageCache[img.id] = created
                        if decodedImageCache.count > 32 {
                            decodedImageCache.removeAll(keepingCapacity: true)
                            decodedImageCache[img.id] = created
                        }
                        nsImg = created
                    } else {
                        continue
                    }

                    let pxW = max(1.0, CGFloat(img.pixelWidth))
                    let pxH = max(1.0, CGFloat(img.pixelHeight))
                    let scale = min(boxW / pxW, boxH / pxH)
                    let drawW = pxW * scale
                    let drawH = pxH * scale
                    let drawRect = CGRect(x: boxX, y: boxY, width: drawW, height: drawH)

                    let bgPath = CGPath(roundedRect: drawRect, cornerWidth: 4, cornerHeight: 4, transform: nil)
                    ctx.saveGState()
                    ctx.addPath(bgPath)
                    ctx.clip()
                    nsImg.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: nil)
                    ctx.restoreGState()
                }
                ctx.restoreGState()
            }
        }

        // Draw cursor when scrolled to live bottom.
        if clampedOffset == 0 && buffer.cursorVisible {
            let cx = padX + CGFloat(buffer.cursorX) * cellWidth
            let cy = padY + CGFloat(buffer.cursorY) * cellHeight
            let cursorBounds = CGRect(x: cx - 1, y: cy - 1, width: cellWidth + 2, height: cellHeight + 2)
            if cursorBounds.intersects(dirtyRect) {
                let isActiveCursor = (window?.firstResponder === self) && (window?.isKeyWindow == true)

                if !isActiveCursor {
                    let cursorRect = CGRect(x: cx, y: cy, width: cellWidth, height: cellHeight)
                    ctx.setStrokeColor(theme.cursor.nsColor.withAlphaComponent(0.7).cgColor)
                    ctx.setLineWidth(1.2)
                    ctx.stroke(cursorRect.insetBy(dx: 0.6, dy: 0.6))
                } else if !cursorBlink || cursorBlinkOn {
                    ctx.setFillColor(theme.cursor.nsColor.withAlphaComponent(0.85).cgColor)
                    switch cursorStyle {
                    case .block:
                        let cursorRect = CGRect(x: cx, y: cy, width: cellWidth, height: cellHeight)
                        ctx.fill(cursorRect)
                        // Draw character under block cursor in cursorText color for crisp legibility.
                        let gridRow = buffer.cursorY
                        let gridCol = buffer.cursorX
                        let line = buffer.line(atAbsoluteRow: buffer.totalLinesCount - buffer.rows + gridRow)
                        if gridCol < line.count, line[gridCol].char != " " {
                            let chStr = String(line[gridCol].char) as NSString
                            chStr.draw(
                                at: CGPoint(x: cx, y: cy + textVerticalOffset),
                                withAttributes: [
                                    .font: line[gridCol].attrs.contains(.bold) ? boldFont : baseFont,
                                    .foregroundColor: theme.cursorText.nsColor,
                                ]
                            )
                        }
                    case .bar:
                        ctx.fill(CGRect(x: cx, y: cy + 1, width: 2.0, height: cellHeight - 2))
                    case .underline:
                        ctx.fill(CGRect(x: cx, y: cy + cellHeight - 2.5, width: cellWidth, height: 2.0))
                    }
                }
            }
        }

        // Draw scrollbar minimap (command prompt/error ticks, search ticks, and scroll thumb).
        let hasMinimapTicks = !buffer.isAlternateScreen && (!buffer.commandBlocks.isEmpty || !searchMatches.isEmpty)
        if (maxOffset > 0 || hasMinimapTicks) && dirtyRect.maxX >= bounds.width - 12 {
            let trackX = bounds.width - 8
            let trackW: CGFloat = 5
            let trackH = max(24, bounds.height - 12)

            if hasMinimapTicks {
                let trackBg = CGPath(roundedRect: CGRect(x: trackX, y: 6, width: trackW, height: trackH), cornerWidth: 2, cornerHeight: 2, transform: nil)
                ctx.addPath(trackBg)
                ctx.setFillColor(NSColor.white.withAlphaComponent(0.05).cgColor)
                ctx.fillPath()

                let denom = CGFloat(max(1, totalLines))
                if !buffer.isAlternateScreen {
                    for block in buffer.commandBlocks {
                        let frac = min(1.0, max(0.0, CGFloat(block.promptRow) / denom))
                        let tickY = 6 + (trackH - 2.5) * frac
                        let tickColor: NSColor
                        if block.isRunning {
                            tickColor = theme.accent.nsColor.withAlphaComponent(0.95)
                        } else if let code = block.exitCode {
                            tickColor = code == 0
                                ? NSColor(srgbRed: 0.29, green: 0.87, blue: 0.50, alpha: 0.85)
                                : NSColor(srgbRed: 0.97, green: 0.44, blue: 0.44, alpha: 0.95)
                        } else {
                            tickColor = effectiveForeground.withAlphaComponent(0.28)
                        }
                        ctx.setFillColor(tickColor.cgColor)
                        ctx.fill(CGRect(x: trackX, y: tickY, width: trackW, height: 2.5))
                    }
                }

                for match in searchMatches {
                    let frac = min(1.0, max(0.0, CGFloat(match.row) / denom))
                    let tickY = 6 + (trackH - 2) * frac
                    ctx.setFillColor(NSColor.systemYellow.withAlphaComponent(0.9).cgColor)
                    ctx.fill(CGRect(x: trackX, y: tickY, width: trackW, height: 2.0))
                }
            }

            if maxOffset > 0 {
                let visibleFraction = CGFloat(buffer.rows) / CGFloat(max(1, totalLines))
                let thumbH = max(22, trackH * visibleFraction)
                let scrollProgress = 1.0 - (CGFloat(clampedOffset) / CGFloat(max(1, maxOffset)))
                let thumbY = 6 + (trackH - thumbH) * scrollProgress
                let thumbRect = CGRect(x: trackX, y: thumbY, width: trackW, height: thumbH)
                let thumbPath = CGPath(roundedRect: thumbRect, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)
                ctx.addPath(thumbPath)
                ctx.setFillColor(theme.accent.nsColor.withAlphaComponent(clampedOffset > 0 ? 0.65 : 0.28).cgColor)
                ctx.fillPath()
            }
        }
    }

    private func fontForStyleKey(_ styleKey: UInt8) -> NSFont {
        switch styleKey {
        case 1: return boldFont
        case 2: return italicFont
        case 3: return boldItalicFont
        default: return baseFont
        }
    }

    private func asciiGlyph(for codePoint: Int, styleKey: UInt8) -> CGGlyph {
        switch styleKey {
        case 1: return asciiGlyphsBold[codePoint]
        case 2: return asciiGlyphsItalic[codePoint]
        case 3: return asciiGlyphsBoldItalic[codePoint]
        default: return asciiGlyphsRegular[codePoint]
        }
    }

    private func cachedColorSwatches(
        forAbsRow absRow: Int,
        cells: [TerminalCell],
        lineCount: Int
    ) -> [DetectedColorSwatch] {
        if let cached = colorSwatchCache[absRow] {
            return cached
        }
        // Fast pre-check before allocating a String or running regexes.
        var mightContainColor = false
        for i in 0..<lineCount {
            let ch = cells[i].char
            if ch == "#" || ch == "r" || ch == "R" {
                mightContainColor = true
                break
            }
        }
        let result: [DetectedColorSwatch]
        if mightContainColor {
            let lineStr = String(cells[0..<lineCount].map(\.char))
            result = TerminalPatternDetector.detectColors(in: lineStr)
        } else {
            result = []
        }
        colorSwatchCache[absRow] = result
        return result
    }

    private var effectiveForeground: NSColor {
        textColorOverride ?? theme.foreground.nsColor
    }

    private func resolveColor(_ color: TerminalCellColor, isForeground: Bool) -> NSColor? {
        switch color {
        case .default:
            return isForeground ? effectiveForeground : nil
        case .indexed(let idx):
            return xterm256Color(idx)
        case .rgb(let r, let g, let b):
            return RGBColor(r: r, g: g, b: b).nsColor
        }
    }

    private static let xtermExtendedColors: [NSColor] = {
        let levels: [CGFloat] = [0, 95, 135, 175, 215, 255].map { $0 / 255.0 }
        var table: [NSColor] = []
        table.reserveCapacity(240)
        for i in 16..<256 {
            if i < 232 {
                let offset = i - 16
                let rIdx = offset / 36
                let gIdx = (offset % 36) / 6
                let bIdx = offset % 6
                table.append(NSColor(srgbRed: levels[rIdx], green: levels[gIdx], blue: levels[bIdx], alpha: 1.0))
            } else {
                let gray = CGFloat(8 + (i - 232) * 10) / 255.0
                table.append(NSColor(srgbRed: gray, green: gray, blue: gray, alpha: 1.0))
            }
        }
        return table
    }()

    private func xterm256Color(_ index: UInt8) -> NSColor {
        let i = Int(index)
        if i < 16 {
            return theme.ansi[i].nsColor
        }
        return Self.xtermExtendedColors[i - 16]
    }

    // MARK: - Mouse, Context Menu & Scroll

    private func gridPoint(for event: NSEvent) -> GridPoint {
        let local = convert(event.locationInWindow, from: nil)
        guard let buffer = session?.buffer else { return GridPoint(row: 0, col: 0) }
        let col = min(max(0, Int((local.x - 12) / cellWidth)), buffer.cols - 1)
        let visualRow = min(max(0, Int((local.y - 6) / cellHeight)), buffer.rows - 1)
        let totalLines = buffer.totalLinesCount
        let maxOffset = max(0, totalLines - buffer.rows)
        let clampedOffset = min(max(0, scrollOffsetFromBottom), maxOffset)
        let absRow = max(0, totalLines - buffer.rows - clampedOffset) + visualRow
        return GridPoint(row: absRow, col: col)
    }

    private func scrollToMinimapY(_ y: CGFloat) {
        guard let buffer = session?.buffer else { return }
        let totalLines = buffer.totalLinesCount
        let maxOffset = max(0, totalLines - buffer.rows)
        guard maxOffset > 0 else { return }
        let trackH = max(24, bounds.height - 12)
        let frac = min(1.0, max(0.0, (y - 6) / trackH))
        let targetTop = Int(round(frac * CGFloat(maxOffset)))
        scrollOffsetFromBottom = min(max(0, maxOffset - targetTop), maxOffset)
        syncViewportMetadata()
        needsDisplay = true
    }

    private func linkAt(point: GridPoint) -> DetectedTerminalLink? {
        guard let buffer = session?.buffer else { return nil }
        let cells = buffer.line(atAbsoluteRow: point.row)
        let lineStr = String(cells.prefix(buffer.cols).map(\.char))
        let osc8 = buffer.hyperlinkRanges(atAbsoluteRow: point.row)
        return TerminalPatternDetector
            .detectLinks(in: lineStr, row: point.row, osc8Ranges: osc8)
            .first { $0.contains(col: point.col) }
    }

    public override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        let nextCmd = event.modifierFlags.contains(.command)
        if nextCmd != commandKeyHeld {
            commandKeyHeld = nextCmd
            if hoveredLink != nil {
                if commandKeyHeld {
                    NSCursor.pointingHand.set()
                } else {
                    NSCursor.arrow.set()
                }
                needsDisplay = true
            }
        }
    }

    public override func mouseMoved(with event: NSEvent) {
        commandKeyHeld = event.modifierFlags.contains(.command)
        let local = convert(event.locationInWindow, from: nil)
        let pt = gridPoint(for: event)

        let nextLink = (local.x >= 12 && local.x < bounds.width - 14) ? linkAt(point: pt) : nil
        if nextLink != hoveredLink {
            hoveredLink = nextLink
            needsDisplay = true
        }
        if nextLink != lastReportedLink {
            lastReportedLink = nextLink
            DispatchQueue.main.async { [weak self] in
                self?.onHoveredLinkChanged?(nextLink)
            }
        }
        if commandKeyHeld && nextLink != nil {
            NSCursor.pointingHand.set()
        } else {
            NSCursor.arrow.set()
        }

        guard let buffer = session?.buffer, !buffer.isAlternateScreen else {
            if hoveredBlockId != nil {
                hoveredBlockId = nil
                lastReportedHoveredId = nil
                DispatchQueue.main.async { [weak self] in self?.onHoveredBlockChanged?(nil, 0) }
                needsDisplay = true
            }
            return
        }
        let matched = buffer.commandBlock(atAbsoluteRow: pt.row)
        let totalLines = buffer.totalLinesCount
        let maxOffset = max(0, totalLines - buffer.rows)
        let clampedOffset = min(max(0, scrollOffsetFromBottom), maxOffset)
        let topAbsRow = max(0, totalLines - buffer.rows - clampedOffset)

        let topY: CGFloat = matched.map { block in
            let visStart = max(0, block.promptRow - topAbsRow)
            return 6 + CGFloat(visStart) * cellHeight
        } ?? 0

        if hoveredBlockId != matched?.id {
            hoveredBlockId = matched?.id
            needsDisplay = true
        }
        if lastReportedHoveredId != matched?.id || abs(lastReportedHoveredY - topY) > 2 {
            lastReportedHoveredId = matched?.id
            lastReportedHoveredY = topY
            let blockToSend = (matched?.hasExecuted == true && local.x < bounds.width - 14) ? matched : nil
            DispatchQueue.main.async { [weak self] in
                self?.onHoveredBlockChanged?(blockToSend, topY)
            }
        }
    }

    public override func mouseExited(with event: NSEvent) {
        if hoveredLink != nil || lastReportedLink != nil {
            hoveredLink = nil
            lastReportedLink = nil
            DispatchQueue.main.async { [weak self] in
                self?.onHoveredLinkChanged?(nil)
            }
            NSCursor.arrow.set()
            needsDisplay = true
        }
        if hoveredBlockId != nil || lastReportedHoveredId != nil {
            hoveredBlockId = nil
            lastReportedHoveredId = nil
            lastReportedHoveredY = -1
            DispatchQueue.main.async { [weak self] in
                self?.onHoveredBlockChanged?(nil, 0)
            }
            needsDisplay = true
        }
    }

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        onFocus?()
        cursorBlinkOn = true

        let local = convert(event.locationInWindow, from: nil)
        if let buffer = session?.buffer,
           local.x >= bounds.width - 14,
           buffer.totalLinesCount > buffer.rows {
            isDraggingScrollbar = true
            scrollToMinimapY(local.y)
            return
        }
        isDraggingScrollbar = false

        let pt = gridPoint(for: event)
        guard let buffer = session?.buffer else { return }

        if event.modifierFlags.contains(.command), let link = linkAt(point: pt) {
            TerminalPatternDetector.openLink(link, cwd: session?.cwd.path)
            return
        }

        if event.clickCount == 2 {
            // Word selection
            let line = buffer.line(atAbsoluteRow: pt.row)
            guard pt.col < line.count else { return }
            let isWordChar: (Character) -> Bool = { ch in
                ch.isLetter || ch.isNumber || ch == "_" || ch == "-" || ch == "." || ch == "/"
            }
            var startCol = pt.col
            var endCol = pt.col
            while startCol > 0 && isWordChar(line[startCol - 1].char) {
                startCol -= 1
            }
            while endCol + 1 < line.count && isWordChar(line[endCol + 1].char) {
                endCol += 1
            }
            selectionStart = GridPoint(row: pt.row, col: startCol)
            selectionEnd = GridPoint(row: pt.row, col: endCol)
            needsDisplay = true
            return
        }

        if event.clickCount >= 3 {
            // Line selection
            selectionStart = GridPoint(row: pt.row, col: 0)
            selectionEnd = GridPoint(row: pt.row, col: max(0, buffer.cols - 1))
            needsDisplay = true
            return
        }

        selectionStart = pt
        selectionEnd = pt
        needsDisplay = true
    }

    public override func mouseDragged(with event: NSEvent) {
        if isDraggingScrollbar {
            let local = convert(event.locationInWindow, from: nil)
            scrollToMinimapY(local.y)
            return
        }
        selectionEnd = gridPoint(for: event)
        needsDisplay = true
    }

    public override func mouseUp(with event: NSEvent) {
        if isDraggingScrollbar {
            isDraggingScrollbar = false
            return
        }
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

    private func makeContextMenuItem(
        title: String,
        action: Selector,
        symbol: String,
        isEnabled: Bool = true
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = isEnabled
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)) {
            image.isTemplate = true
            item.image = image
        }
        return item
    }

    public override func menu(for event: NSEvent) -> NSMenu? {
        window?.makeFirstResponder(self)
        onFocus?()

        let menu = NSMenu(title: "Terminal")
        let pt = gridPoint(for: event)
        contextMenuBlock = session?.buffer.commandBlock(atAbsoluteRow: pt.row)
        contextMenuLink = linkAt(point: pt)

        if let link = contextMenuLink {
            let openTitle: String
            let openSymbol: String
            switch link.kind {
            case .url:
                openTitle = "Open URL"
                openSymbol = "arrow.up.right.square"
            case .filePath:
                openTitle = "Open File"
                openSymbol = "doc.text"
            }
            menu.addItem(makeContextMenuItem(title: openTitle, action: #selector(ctxOpenLink), symbol: openSymbol))
            menu.addItem(makeContextMenuItem(title: "Copy Link Target", action: #selector(ctxCopyLinkTarget), symbol: "link"))
            menu.addItem(.separator())
        }

        let hasSelection = selectionStart != nil && selectionEnd != nil && selectionStart != selectionEnd
        menu.addItem(makeContextMenuItem(title: "Copy", action: #selector(ctxCopy), symbol: "doc.on.doc", isEnabled: hasSelection))
        menu.addItem(makeContextMenuItem(title: "Paste", action: #selector(ctxPaste), symbol: "doc.on.clipboard"))
        menu.addItem(makeContextMenuItem(title: "Select All", action: #selector(ctxSelectAll), symbol: "square.dashed"))

        if let block = contextMenuBlock, block.hasExecuted {
            menu.addItem(.separator())
            if let cmd = block.commandText, !cmd.isEmpty {
                menu.addItem(makeContextMenuItem(title: "Copy Block Command", action: #selector(ctxCopyBlockCommand), symbol: "terminal"))
            }
            menu.addItem(makeContextMenuItem(title: "Copy Block Output", action: #selector(ctxCopyBlockOutput), symbol: "text.alignleft"))
            if let cmd = block.commandText, !cmd.isEmpty, session?.state == .running {
                menu.addItem(makeContextMenuItem(title: "Rerun Command", action: #selector(ctxRerunBlockCommand), symbol: "arrow.clockwise"))
            }
        }

        if let buffer = session?.buffer, !buffer.commandBlocks.isEmpty {
            menu.addItem(.separator())
            menu.addItem(makeContextMenuItem(title: "Previous Prompt (⌘↑)", action: #selector(ctxPrevPrompt), symbol: "arrow.up"))
            menu.addItem(makeContextMenuItem(title: "Next Prompt (⌘↓)", action: #selector(ctxNextPrompt), symbol: "arrow.down"))
        }

        menu.addItem(.separator())
        menu.addItem(makeContextMenuItem(title: "Find in Terminal...", action: #selector(ctxFind), symbol: "magnifyingglass"))
        menu.addItem(makeContextMenuItem(title: "Clear Scrollback", action: #selector(ctxClear), symbol: "trash"))

        menu.addItem(.separator())
        menu.addItem(makeContextMenuItem(title: "Split Right", action: #selector(ctxSplitRight), symbol: "rectangle.split.2x1"))
        menu.addItem(makeContextMenuItem(title: "Split Down", action: #selector(ctxSplitDown), symbol: "rectangle.split.1x2"))

        return menu
    }

    @objc private func ctxCopy() { copySelection() }
    @objc private func ctxPaste() { pasteClipboard() }
    @objc private func ctxSelectAll() { selectAllText() }
    @objc private func ctxOpenLink() {
        guard let link = contextMenuLink else { return }
        TerminalPatternDetector.openLink(link, cwd: session?.cwd.path)
    }
    @objc private func ctxCopyLinkTarget() {
        guard let link = contextMenuLink else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link.displayText, forType: .string)
    }
    @objc private func ctxCopyBlockCommand() {
        guard let cmd = contextMenuBlock?.commandText, !cmd.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(cmd, forType: .string)
    }
    @objc private func ctxCopyBlockOutput() {
        guard let block = contextMenuBlock, let text = session?.buffer.commandBlockOutputText(block), !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
    @objc private func ctxRerunBlockCommand() {
        guard let cmd = contextMenuBlock?.commandText, !cmd.isEmpty else { return }
        session?.rerunCommand(cmd)
    }
    @objc private func ctxPrevPrompt() { jumpToPreviousPrompt() }
    @objc private func ctxNextPrompt() { jumpToNextPrompt() }
    @objc private func ctxFind() { onRequestFind?() }
    @objc private func ctxClear() {
        session?.buffer.clearAll()
        scrollOffsetFromBottom = 0
        resetBlockHoverAndStickyState()
        needsDisplay = true
    }
    @objc private func ctxSplitRight() { onSplitRight?() }
    @objc private func ctxSplitDown() { onSplitDown?() }

    public override func scrollWheel(with event: NSEvent) {
        guard let session else { return }
        if session.buffer.isAlternateScreen {
            let lines = Int(event.scrollingDeltaY > 0 ? 1 : -1)
            let seq = lines > 0 ? "\u{1B}[A" : "\u{1B}[B"
            sendInput(text: seq)
            return
        }
        let delta = Int(round(event.scrollingDeltaY / 3.0))
        if delta != 0 {
            let maxOffset = max(0, session.buffer.totalLinesCount - session.buffer.rows)
            scrollOffsetFromBottom = min(max(0, scrollOffsetFromBottom + delta), maxOffset)
            syncViewportMetadata()
            needsDisplay = true
        }
    }

    // MARK: - Keyboard & Clipboard

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return false }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let baseMods = flags.intersection([.command, .option, .control])

        if baseMods == .command && !flags.contains(.shift) {
            if let action = TerminalKeyTranslator.commandNavigationAction(
                keyCode: event.keyCode,
                charactersIgnoringModifiers: event.charactersIgnoringModifiers
            ) {
                switch action {
                case .sendText(let seq):
                    scrollOffsetFromBottom = 0
                    cursorBlinkOn = true
                    sendInput(text: seq)
                case .previousPromptOrScrollPageUp:
                    if let buffer = session?.buffer, !buffer.commandBlocks.isEmpty {
                        jumpToPreviousPrompt()
                    } else {
                        scrollScrollback(lines: max(1, (session?.buffer.rows ?? 24) - 2))
                    }
                case .nextPromptOrScrollPageDown:
                    if let buffer = session?.buffer, !buffer.commandBlocks.isEmpty {
                        jumpToNextPrompt()
                    } else {
                        scrollScrollback(lines: -max(1, (session?.buffer.rows ?? 24) - 2))
                    }
                case .scrollToTop:
                    if let buffer = session?.buffer {
                        scrollScrollback(lines: max(0, buffer.totalLinesCount - buffer.rows))
                    }
                case .scrollToBottom:
                    scrollOffsetFromBottom = 0
                    syncViewportMetadata()
                    needsDisplay = true
                case .scrollLineUp:
                    scrollScrollback(lines: 1)
                case .scrollLineDown:
                    scrollScrollback(lines: -1)
                }
                return true
            }
        }

        if baseMods == .command, let chars = event.charactersIgnoringModifiers?.lowercased() {
            switch chars {
            case "c" where !flags.contains(.shift):
                copySelection()
                return true
            case "v" where !flags.contains(.shift):
                pasteClipboard()
                return true
            case "a" where !flags.contains(.shift):
                selectAllText()
                return true
            case "k" where !flags.contains(.shift):
                session?.buffer.clearAll()
                scrollOffsetFromBottom = 0
                resetBlockHoverAndStickyState()
                needsDisplay = true
                return true
            case "=", "+":
                onAdjustFontSize?(1)
                return true
            case "-" where !flags.contains(.shift):
                onAdjustFontSize?(-1)
                return true
            case "0" where !flags.contains(.shift):
                onResetFontSize?()
                return true
            default:
                break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    private func scrollScrollback(lines delta: Int) {
        guard let buffer = session?.buffer, !buffer.isAlternateScreen else { return }
        let maxOffset = max(0, buffer.totalLinesCount - buffer.rows)
        let next = min(max(0, scrollOffsetFromBottom + delta), maxOffset)
        if next != scrollOffsetFromBottom {
            scrollOffsetFromBottom = next
            syncViewportMetadata()
            needsDisplay = true
        }
    }

    public override func keyDown(with event: NSEvent) {
        guard let session else { return }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])

        if let scrollAction = TerminalKeyTranslator.scrollbackAction(
            keyCode: event.keyCode,
            modifiers: flags,
            isAlternateScreen: session.buffer.isAlternateScreen,
            pageRows: session.buffer.rows
        ) {
            switch scrollAction {
            case .scrollBy(let delta):
                scrollScrollback(lines: delta)
            case .scrollToBottom:
                scrollOffsetFromBottom = 0
                syncViewportMetadata()
                needsDisplay = true
            }
            return
        }

        scrollOffsetFromBottom = 0
        cursorBlinkOn = true

        if let special = TerminalKeyTranslator.translateSpecialKey(
            keyCode: event.keyCode,
            modifiers: flags,
            appCursor: session.buffer.applicationCursorKeys
        ) {
            sendInput(text: special)
            return
        }

        if flags.contains(.control), !flags.contains(.command),
           let ctrlData = TerminalKeyTranslator.translateControlKey(
               keyCode: event.keyCode,
               charactersIgnoringModifiers: event.charactersIgnoringModifiers
           ) {
            sendInput(data: ctrlData)
            return
        }

        if optionAsMeta && flags.contains(.option) && !flags.contains(.command),
           let chars = event.charactersIgnoringModifiers, !chars.isEmpty {
            sendInput(text: "\u{1B}\(chars)")
            return
        }

        interpretKeyEvents([event])
    }

    public func selectAllText() {
        guard let buffer = session?.buffer, buffer.totalLinesCount > 0 else { return }
        selectionStart = GridPoint(row: 0, col: 0)
        selectionEnd = GridPoint(row: buffer.totalLinesCount - 1, col: max(0, buffer.cols - 1))
        needsDisplay = true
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

        if confirmMultilinePaste && (text.contains("\n") || text.contains("\r")) {
            if let onRequestMultilinePaste {
                onRequestMultilinePaste(text)
                return
            }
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
            sendInput(text: "\u{1B}[200~\(text)\u{1B}[201~")
        } else {
            sendInput(text: text)
        }
    }

    private func sendInput(text: String) {
        guard let data = text.data(using: .utf8) else { return }
        sendInput(data: data)
    }

    private func sendInput(data: Data) {
        if let onSendInputData {
            onSendInputData(data)
        } else {
            session?.write(data: data)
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
        sendInput(text: text)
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

// MARK: - macOS Terminal Key Translation

public enum TerminalKeyTranslator {
    public enum CommandAction: Equatable {
        case sendText(String)
        case previousPromptOrScrollPageUp
        case nextPromptOrScrollPageDown
        case scrollToTop
        case scrollToBottom
        case scrollLineUp
        case scrollLineDown
    }

    public enum ScrollAction: Equatable {
        case scrollBy(Int)
        case scrollToBottom
    }

    public static func commandNavigationAction(
        keyCode: UInt16,
        charactersIgnoringModifiers: String?
    ) -> CommandAction? {
        switch keyCode {
        case 123: return .sendText("\u{01}")        // Cmd+Left -> Ctrl+A (beginning of line)
        case 124: return .sendText("\u{05}")        // Cmd+Right -> Ctrl+E (end of line)
        case 51:  return .sendText("\u{15}")        // Cmd+Backspace -> Ctrl+U (delete to line start)
        case 117: return .sendText("\u{0B}")        // Cmd+ForwardDelete -> Ctrl+K (delete to line end)
        case 126: return .previousPromptOrScrollPageUp   // Cmd+Up
        case 125: return .nextPromptOrScrollPageDown     // Cmd+Down
        case 115: return .scrollToTop               // Cmd+Home
        case 119: return .scrollToBottom            // Cmd+End
        case 116: return .scrollLineUp              // Cmd+PageUp
        case 121: return .scrollLineDown            // Cmd+PageDown
        default:
            if charactersIgnoringModifiers == "." {
                return .sendText("\u{03}")          // Cmd+. -> Ctrl+C (interrupt)
            }
            return nil
        }
    }

    public static func scrollbackAction(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags,
        isAlternateScreen: Bool,
        pageRows: Int
    ) -> ScrollAction? {
        guard !isAlternateScreen else { return nil }
        let nonShift = modifiers.intersection([.command, .option, .control])
        guard nonShift.isEmpty else { return nil }
        let pageStep = max(1, pageRows - 2)
        switch keyCode {
        case 116: return .scrollBy(pageStep)        // PageUp / Fn+Up
        case 121: return .scrollBy(-pageStep)       // PageDown / Fn+Down
        default: return nil
        }
    }

    public static func translateSpecialKey(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags,
        appCursor: Bool
    ) -> String? {
        let hasShift = modifiers.contains(.shift)
        let hasOption = modifiers.contains(.option)
        let hasControl = modifiers.contains(.control)
        let hasCommand = modifiers.contains(.command)
        let xtermMod = 1 + (hasShift ? 1 : 0) + (hasOption ? 2 : 0) + (hasControl ? 4 : 0)

        // macOS Terminal.app word navigation & word deletion with Option
        if hasOption && !hasCommand && !hasControl && !hasShift {
            switch keyCode {
            case 123: return "\u{1B}b"              // Option+Left -> backward-word
            case 124: return "\u{1B}f"              // Option+Right -> forward-word
            case 51:  return "\u{1B}\u{7F}"         // Option+Backspace -> backward-kill-word
            case 117: return "\u{1B}d"              // Option+ForwardDelete -> kill-word
            default: break
            }
        }

        if hasControl && !hasCommand && !hasOption && keyCode == 51 {
            return "\u{08}"                         // Ctrl+Backspace -> BS
        }

        switch keyCode {
        case 36, 76: return "\r"                    // Return / Keypad Enter
        case 51:     return "\u{7F}"                // Backspace (DEL)
        case 48:     return hasShift ? "\u{1B}[Z" : "\t"
        case 53:     return hasOption ? "\u{1B}\u{1B}" : "\u{1B}" // Escape
        case 126:    return csiCursor("A", mod: xtermMod, appCursor: appCursor) // Up
        case 125:    return csiCursor("B", mod: xtermMod, appCursor: appCursor) // Down
        case 124:    return csiCursor("C", mod: xtermMod, appCursor: appCursor) // Right
        case 123:    return csiCursor("D", mod: xtermMod, appCursor: appCursor) // Left
        case 115:    return xtermMod > 1 ? "\u{1B}[1;\(xtermMod)H" : "\u{1B}[H" // Home
        case 119:    return xtermMod > 1 ? "\u{1B}[1;\(xtermMod)F" : "\u{1B}[F" // End
        case 116:    return xtermMod > 1 ? "\u{1B}[5;\(xtermMod)~" : "\u{1B}[5~" // PageUp
        case 121:    return xtermMod > 1 ? "\u{1B}[6;\(xtermMod)~" : "\u{1B}[6~" // PageDown
        case 117:    return xtermMod > 1 ? "\u{1B}[3;\(xtermMod)~" : "\u{1B}[3~" // Forward Delete
        case 122:    return xtermMod > 1 ? "\u{1B}[1;\(xtermMod)P" : "\u{1B}OP"  // F1
        case 120:    return xtermMod > 1 ? "\u{1B}[1;\(xtermMod)Q" : "\u{1B}OQ"  // F2
        case 99:     return xtermMod > 1 ? "\u{1B}[1;\(xtermMod)R" : "\u{1B}OR"  // F3
        case 118:    return xtermMod > 1 ? "\u{1B}[1;\(xtermMod)S" : "\u{1B}OS"  // F4
        case 96:     return csiTilde(15, mod: xtermMod) // F5
        case 97:     return csiTilde(17, mod: xtermMod) // F6
        case 98:     return csiTilde(18, mod: xtermMod) // F7
        case 100:    return csiTilde(19, mod: xtermMod) // F8
        case 101:    return csiTilde(20, mod: xtermMod) // F9
        case 109:    return csiTilde(21, mod: xtermMod) // F10
        case 103:    return csiTilde(23, mod: xtermMod) // F11
        case 111:    return csiTilde(24, mod: xtermMod) // F12
        default:     return nil
        }
    }

    public static func translateControlKey(
        keyCode: UInt16,
        charactersIgnoringModifiers: String?
    ) -> Data? {
        if keyCode == 49 || charactersIgnoringModifiers == " " {
            return Data([0x00])                    // Ctrl+Space -> NUL
        }
        if let scalar = charactersIgnoringModifiers?.unicodeScalars.first {
            let code = scalar.value
            if code >= 0x40 && code <= 0x7E {
                return Data([UInt8(code & 0x1F)])
            }
            switch scalar {
            case "/", "-", "_":
                return Data([0x1F])                 // Ctrl+/ or Ctrl+- -> US (undo)
            case "2", "@":
                return Data([0x00])
            case "6", "^":
                return Data([0x1E])
            default:
                break
            }
        }
        return nil
    }

    private static func csiCursor(_ final: String, mod: Int, appCursor: Bool) -> String {
        if mod > 1 {
            return "\u{1B}[1;\(mod)\(final)"
        }
        return appCursor ? "\u{1B}O\(final)" : "\u{1B}[\(final)"
    }

    private static func csiTilde(_ num: Int, mod: Int) -> String {
        mod > 1 ? "\u{1B}[\(num);\(mod)~" : "\u{1B}[\(num)~"
    }
}
