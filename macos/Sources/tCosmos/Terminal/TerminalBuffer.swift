import Foundation
import ImageIO

public enum TerminalCellColor: Equatable, Sendable {
    case `default`
    case indexed(UInt8)
    case rgb(UInt8, UInt8, UInt8)
}

public struct TerminalCellAttributes: OptionSet, Equatable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let bold = TerminalCellAttributes(rawValue: 1 << 0)
    public static let dim = TerminalCellAttributes(rawValue: 1 << 1)
    public static let italic = TerminalCellAttributes(rawValue: 1 << 2)
    public static let underline = TerminalCellAttributes(rawValue: 1 << 3)
    public static let inverse = TerminalCellAttributes(rawValue: 1 << 4)
    public static let strikethrough = TerminalCellAttributes(rawValue: 1 << 5)
}

public struct TerminalCell: Equatable, Sendable {
    public var char: Character
    public var fg: TerminalCellColor
    public var bg: TerminalCellColor
    public var attrs: TerminalCellAttributes
    public var hyperlinkId: UInt32

    public static let blank = TerminalCell(char: " ", fg: .default, bg: .default, attrs: [], hyperlinkId: 0)

    public init(
        char: Character = " ",
        fg: TerminalCellColor = .default,
        bg: TerminalCellColor = .default,
        attrs: TerminalCellAttributes = [],
        hyperlinkId: UInt32 = 0
    ) {
        self.char = char
        self.fg = fg
        self.bg = bg
        self.attrs = attrs
        self.hyperlinkId = hyperlinkId
    }
}

public struct GridPoint: Equatable, Hashable, Comparable, Sendable {
    public var row: Int // absolute row index across scrollback + screen
    public var col: Int

    public init(row: Int, col: Int) {
        self.row = row
        self.col = col
    }

    public static func < (lhs: GridPoint, rhs: GridPoint) -> Bool {
        if lhs.row != rhs.row { return lhs.row < rhs.row }
        return lhs.col < rhs.col
    }
}

public struct TerminalCommandBlock: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var promptRow: Int
    public var commandStartRow: Int?
    public var commandStartCol: Int?
    public var outputStartRow: Int?
    public var endRow: Int?
    public var exitCode: Int32?
    public var isRunning: Bool
    public var commandText: String?
    public var startedAt: Date?
    public var finishedAt: Date?

    public init(
        id: UUID = UUID(),
        promptRow: Int,
        commandStartRow: Int? = nil,
        commandStartCol: Int? = nil,
        outputStartRow: Int? = nil,
        endRow: Int? = nil,
        exitCode: Int32? = nil,
        isRunning: Bool = false,
        commandText: String? = nil,
        startedAt: Date? = nil,
        finishedAt: Date? = nil
    ) {
        self.id = id
        self.promptRow = promptRow
        self.commandStartRow = commandStartRow
        self.commandStartCol = commandStartCol
        self.outputStartRow = outputStartRow
        self.endRow = endRow
        self.exitCode = exitCode
        self.isRunning = isRunning
        self.commandText = commandText
        self.startedAt = startedAt
        self.finishedAt = finishedAt
    }

    public var hasExecuted: Bool {
        outputStartRow != nil || isRunning || exitCode != nil
    }
}

public struct TerminalInlineImage: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var anchorRow: Int
    public let anchorCol: Int
    public let rowSpan: Int
    public let colSpan: Int
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let imageData: Data

    public init(
        id: UUID = UUID(),
        anchorRow: Int,
        anchorCol: Int,
        rowSpan: Int,
        colSpan: Int,
        pixelWidth: Int,
        pixelHeight: Int,
        imageData: Data
    ) {
        self.id = id
        self.anchorRow = anchorRow
        self.anchorCol = anchorCol
        self.rowSpan = rowSpan
        self.colSpan = colSpan
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.imageData = imageData
    }
}

public final class TerminalBuffer {
    public private(set) var cols: Int
    public private(set) var rows: Int
    public private(set) var maxScrollback: Int

    public private(set) var scrollback: [[TerminalCell]] = []
    public private(set) var primaryGrid: [[TerminalCell]]
    public private(set) var alternateGrid: [[TerminalCell]]
    public private(set) var isAlternateScreen: Bool = false

    public var cursorX: Int = 0
    public var cursorY: Int = 0
    public var savedCursorX: Int = 0
    public var savedCursorY: Int = 0
    public var savedFg: TerminalCellColor = .default
    public var savedBg: TerminalCellColor = .default
    public var savedAttrs: TerminalCellAttributes = []

    public var currentFg: TerminalCellColor = .default
    public var currentBg: TerminalCellColor = .default
    public var currentAttrs: TerminalCellAttributes = []
    public var currentHyperlinkId: UInt32 = 0

    private var hyperlinkTable: [UInt32: String] = [:]
    private var hyperlinkReverse: [String: UInt32] = [:]
    private var nextHyperlinkId: UInt32 = 1

    public var scrollTop: Int = 0
    public var scrollBottom: Int

    public var cursorVisible: Bool = true
    public var applicationCursorKeys: Bool = false
    public var bracketedPaste: Bool = false
    public var mouseTrackingEnabled: Bool = false

    public private(set) var commandBlocks: [TerminalCommandBlock] = []
    private var activeCommandBlockIndex: Int?
    private let maxCommandBlocks: Int = 500

    public private(set) var inlineImages: [TerminalInlineImage] = []
    private let maxInlineImages: Int = 24

    public private(set) var revision: UInt64 = 0

    public init(cols: Int = 80, rows: Int = 24, maxScrollback: Int = 5000) {
        let safeCols = max(10, cols)
        let safeRows = max(4, rows)
        self.cols = safeCols
        self.rows = safeRows
        self.maxScrollback = max(100, maxScrollback)
        self.primaryGrid = Self.makeEmptyGrid(cols: safeCols, rows: safeRows)
        self.alternateGrid = Self.makeEmptyGrid(cols: safeCols, rows: safeRows)
        self.scrollBottom = safeRows - 1
    }

    public var activeGrid: [[TerminalCell]] {
        get { isAlternateScreen ? alternateGrid : primaryGrid }
        set {
            if isAlternateScreen {
                alternateGrid = newValue
            } else {
                primaryGrid = newValue
            }
        }
    }

    public var totalLinesCount: Int {
        isAlternateScreen ? rows : (scrollback.count + rows)
    }

    public func line(atAbsoluteRow row: Int) -> [TerminalCell] {
        if isAlternateScreen {
            guard row >= 0 && row < rows else { return Self.makeBlankLine(cols: cols) }
            return alternateGrid[row]
        }
        if row < scrollback.count {
            return scrollback[max(0, row)]
        }
        let gridRow = row - scrollback.count
        guard gridRow >= 0 && gridRow < rows else { return Self.makeBlankLine(cols: cols) }
        return primaryGrid[gridRow]
    }

    public func markDirty() {
        revision &+= 1
    }

    public func resize(cols newCols: Int, rows newRows: Int) {
        let safeCols = max(10, newCols)
        let safeRows = max(4, newRows)
        if safeCols == cols && safeRows == rows { return }

        primaryGrid = Self.resizeGrid(primaryGrid, cols: safeCols, rows: safeRows)
        alternateGrid = Self.resizeGrid(alternateGrid, cols: safeCols, rows: safeRows)
        cols = safeCols
        rows = safeRows
        scrollTop = 0
        scrollBottom = safeRows - 1
        cursorX = min(max(0, cursorX), safeCols - 1)
        cursorY = min(max(0, cursorY), safeRows - 1)
        markDirty()
    }

    public func clearAll() {
        primaryGrid = Self.makeEmptyGrid(cols: cols, rows: rows)
        if !isAlternateScreen {
            scrollback.removeAll()
            commandBlocks.removeAll()
            activeCommandBlockIndex = nil
            hyperlinkTable.removeAll()
            hyperlinkReverse.removeAll()
            currentHyperlinkId = 0
            inlineImages.removeAll()
        }
        cursorX = 0
        cursorY = 0
        markDirty()
    }

    public func putCharacter(_ ch: Character) {
        if cursorX >= cols {
            cursorX = 0
            lineFeed()
        }
        let cell = TerminalCell(
            char: ch,
            fg: currentFg,
            bg: currentBg,
            attrs: currentAttrs,
            hyperlinkId: currentHyperlinkId
        )
        if isAlternateScreen {
            alternateGrid[cursorY][cursorX] = cell
        } else {
            primaryGrid[cursorY][cursorX] = cell
        }
        cursorX += 1
    }

    public func carriageReturn() {
        cursorX = 0
    }

    public func backspace() {
        if cursorX > 0 {
            cursorX -= 1
        }
    }

    public func tab() {
        let nextStop = min(cols - 1, ((cursorX / 8) + 1) * 8)
        cursorX = nextStop
    }

    public func lineFeed() {
        if cursorY == scrollBottom {
            scrollUp(lines: 1)
        } else if cursorY < rows - 1 {
            cursorY += 1
        }
    }

    public func reverseIndex() {
        if cursorY == scrollTop {
            scrollDown(lines: 1)
        } else if cursorY > 0 {
            cursorY -= 1
        }
    }

    public func scrollUp(lines count: Int) {
        let n = max(1, count)
        var grid = activeGrid
        let top = max(0, min(scrollTop, rows - 1))
        let bottom = max(top, min(scrollBottom, rows - 1))

        for _ in 0..<n {
            if !isAlternateScreen && top == 0 {
                scrollback.append(grid[0])
                if scrollback.count > maxScrollback {
                    let dropped = scrollback.count - maxScrollback
                    scrollback.removeFirst(dropped)
                    shiftCommandBlocks(by: -dropped)
                    shiftInlineImages(by: -dropped)
                }
            }
            if top < bottom {
                for r in top..<bottom {
                    grid[r] = grid[r + 1]
                }
            }
            grid[bottom] = Self.makeBlankLine(cols: cols)
        }
        activeGrid = grid
    }

    public func scrollDown(lines count: Int) {
        let n = max(1, count)
        var grid = activeGrid
        let top = max(0, min(scrollTop, rows - 1))
        let bottom = max(top, min(scrollBottom, rows - 1))

        for _ in 0..<n {
            if bottom > top {
                for r in stride(from: bottom, to: top, by: -1) {
                    grid[r] = grid[r - 1]
                }
            }
            grid[top] = Self.makeBlankLine(cols: cols)
        }
        activeGrid = grid
    }

    public func setCursor(x: Int, y: Int) {
        cursorX = min(max(0, x), cols - 1)
        cursorY = min(max(0, y), rows - 1)
    }

    public func eraseDisplay(mode: Int) {
        var grid = activeGrid
        switch mode {
        case 0: // cursor to end
            for c in cursorX..<cols {
                grid[cursorY][c] = .blank
            }
            if cursorY + 1 < rows {
                for r in (cursorY + 1)..<rows {
                    grid[r] = Self.makeBlankLine(cols: cols)
                }
            }
        case 1: // start to cursor
            for r in 0..<cursorY {
                grid[r] = Self.makeBlankLine(cols: cols)
            }
            for c in 0...min(cursorX, cols - 1) {
                grid[cursorY][c] = .blank
            }
        case 2, 3: // entire screen (3 also clears scrollback)
            grid = Self.makeEmptyGrid(cols: cols, rows: rows)
            if mode == 3 && !isAlternateScreen {
                scrollback.removeAll()
                commandBlocks.removeAll()
                activeCommandBlockIndex = nil
                hyperlinkTable.removeAll()
                hyperlinkReverse.removeAll()
                currentHyperlinkId = 0
                inlineImages.removeAll()
            }
        default:
            break
        }
        activeGrid = grid
    }

    public func eraseLine(mode: Int) {
        var grid = activeGrid
        switch mode {
        case 0:
            for c in cursorX..<cols { grid[cursorY][c] = .blank }
        case 1:
            for c in 0...min(cursorX, cols - 1) { grid[cursorY][c] = .blank }
        case 2:
            grid[cursorY] = Self.makeBlankLine(cols: cols)
        default:
            break
        }
        activeGrid = grid
    }

    public func insertBlankChars(_ count: Int) {
        let n = min(max(1, count), cols - cursorX)
        guard n > 0 else { return }
        var grid = activeGrid
        var row = grid[cursorY]
        for c in stride(from: cols - 1, through: cursorX + n, by: -1) {
            row[c] = row[c - n]
        }
        for c in cursorX..<(cursorX + n) {
            row[c] = .blank
        }
        grid[cursorY] = row
        activeGrid = grid
    }

    public func deleteChars(_ count: Int) {
        let n = min(max(1, count), cols - cursorX)
        guard n > 0 else { return }
        var grid = activeGrid
        var row = grid[cursorY]
        for c in cursorX..<(cols - n) {
            row[c] = row[c + n]
        }
        for c in (cols - n)..<cols {
            row[c] = .blank
        }
        grid[cursorY] = row
        activeGrid = grid
    }

    public func eraseChars(_ count: Int) {
        let n = min(max(1, count), cols - cursorX)
        guard n > 0 else { return }
        var grid = activeGrid
        for c in cursorX..<(cursorX + n) {
            grid[cursorY][c] = .blank
        }
        activeGrid = grid
    }

    public func insertLines(_ count: Int) {
        guard cursorY >= scrollTop && cursorY <= scrollBottom else { return }
        let savedTop = scrollTop
        scrollTop = cursorY
        scrollDown(lines: count)
        scrollTop = savedTop
    }

    public func deleteLines(_ count: Int) {
        guard cursorY >= scrollTop && cursorY <= scrollBottom else { return }
        let savedTop = scrollTop
        scrollTop = cursorY
        scrollUp(lines: count)
        scrollTop = savedTop
    }

    public func enterAlternateScreen() {
        guard !isAlternateScreen else { return }
        savedCursorX = cursorX
        savedCursorY = cursorY
        isAlternateScreen = true
        alternateGrid = Self.makeEmptyGrid(cols: cols, rows: rows)
        cursorX = 0
        cursorY = 0
        scrollTop = 0
        scrollBottom = rows - 1
    }

    public func exitAlternateScreen() {
        guard isAlternateScreen else { return }
        isAlternateScreen = false
        cursorX = min(savedCursorX, cols - 1)
        cursorY = min(savedCursorY, rows - 1)
        scrollTop = 0
        scrollBottom = rows - 1
    }

    public func saveCursor() {
        savedCursorX = cursorX
        savedCursorY = cursorY
        savedFg = currentFg
        savedBg = currentBg
        savedAttrs = currentAttrs
    }

    public func restoreCursor() {
        cursorX = min(max(0, savedCursorX), cols - 1)
        cursorY = min(max(0, savedCursorY), rows - 1)
        currentFg = savedFg
        currentBg = savedBg
        currentAttrs = savedAttrs
    }

    public func reset() {
        isAlternateScreen = false
        primaryGrid = Self.makeEmptyGrid(cols: cols, rows: rows)
        alternateGrid = Self.makeEmptyGrid(cols: cols, rows: rows)
        cursorX = 0
        cursorY = 0
        currentFg = .default
        currentBg = .default
        currentAttrs = []
        currentHyperlinkId = 0
        hyperlinkTable.removeAll()
        hyperlinkReverse.removeAll()
        scrollTop = 0
        scrollBottom = rows - 1
        cursorVisible = true
        applicationCursorKeys = false
        bracketedPaste = false
        mouseTrackingEnabled = false
        commandBlocks.removeAll()
        activeCommandBlockIndex = nil
        inlineImages.removeAll()
    }

    // MARK: - OSC 133 Command Blocks

    public var currentAbsoluteRow: Int {
        isAlternateScreen ? cursorY : (scrollback.count + cursorY)
    }

    public func markPromptStart() {
        guard !isAlternateScreen else { return }
        let absRow = currentAbsoluteRow
        if let idx = activeCommandBlockIndex, idx < commandBlocks.count {
            if commandBlocks[idx].isRunning {
                commandBlocks[idx].isRunning = false
                commandBlocks[idx].endRow = max(commandBlocks[idx].promptRow, absRow - 1)
                commandBlocks[idx].finishedAt = Date()
            } else if !commandBlocks[idx].hasExecuted && commandBlocks[idx].promptRow == absRow {
                // Duplicate prompt start on the exact same row; reuse it.
                return
            }
        }
        commandBlocks.append(TerminalCommandBlock(promptRow: absRow))
        if commandBlocks.count > maxCommandBlocks {
            commandBlocks.removeFirst(commandBlocks.count - maxCommandBlocks)
        }
        activeCommandBlockIndex = commandBlocks.count - 1
        markDirty()
    }

    public func markCommandStart() {
        guard !isAlternateScreen else { return }
        let absRow = currentAbsoluteRow
        if activeCommandBlockIndex == nil || activeCommandBlockIndex! >= commandBlocks.count {
            commandBlocks.append(TerminalCommandBlock(promptRow: absRow))
            activeCommandBlockIndex = commandBlocks.count - 1
        }
        guard let idx = activeCommandBlockIndex else { return }
        commandBlocks[idx].commandStartRow = absRow
        commandBlocks[idx].commandStartCol = cursorX
        markDirty()
    }

    public func markCommandExecuted() {
        guard !isAlternateScreen else { return }
        let absRow = currentAbsoluteRow
        if activeCommandBlockIndex == nil || activeCommandBlockIndex! >= commandBlocks.count {
            commandBlocks.append(TerminalCommandBlock(promptRow: max(0, absRow - 1)))
            activeCommandBlockIndex = commandBlocks.count - 1
        }
        guard let idx = activeCommandBlockIndex else { return }
        let cmdText = extractCommandText(for: commandBlocks[idx], executedAtRow: absRow)
        commandBlocks[idx].outputStartRow = absRow
        commandBlocks[idx].isRunning = true
        commandBlocks[idx].startedAt = Date()
        if let cmdText, !cmdText.isEmpty {
            commandBlocks[idx].commandText = cmdText
        }
        markDirty()
    }

    public func markCommandFinished(exitCode: Int32?) {
        guard !isAlternateScreen else { return }
        guard let idx = activeCommandBlockIndex, idx < commandBlocks.count else { return }
        let absRow = currentAbsoluteRow
        let minEnd = commandBlocks[idx].outputStartRow ?? commandBlocks[idx].promptRow
        let computedEnd: Int
        if cursorX > 0 {
            computedEnd = max(minEnd, absRow)
        } else {
            computedEnd = max(minEnd, absRow - 1)
        }
        commandBlocks[idx].endRow = computedEnd
        commandBlocks[idx].exitCode = exitCode
        commandBlocks[idx].isRunning = false
        commandBlocks[idx].finishedAt = Date()
        markDirty()
    }

    public func commandBlock(atAbsoluteRow row: Int) -> TerminalCommandBlock? {
        for block in commandBlocks.reversed() {
            let start = block.promptRow
            let end = block.endRow ?? (block.isRunning ? max(start, totalLinesCount - 1) : start)
            if row >= start && row <= end {
                return block
            }
        }
        return nil
    }

    public func commandBlockOutputText(_ block: TerminalCommandBlock) -> String {
        let startRow = block.outputStartRow ?? (block.promptRow + 1)
        let endRow = block.endRow ?? max(startRow, totalLinesCount - 1)
        guard startRow <= endRow, endRow >= 0 else { return "" }
        return text(
            from: GridPoint(row: max(0, startRow), col: 0),
            to: GridPoint(row: min(totalLinesCount - 1, endRow), col: max(0, cols - 1))
        )
    }

    public func previousPromptRow(before currentTopRow: Int) -> Int? {
        commandBlocks
            .map(\.promptRow)
            .last { $0 < currentTopRow }
    }

    public func nextPromptRow(after currentTopRow: Int) -> Int? {
        commandBlocks
            .map(\.promptRow)
            .first { $0 > currentTopRow }
    }

    public func tailPreviewLines(maxLines: Int = 6) -> [String] {
        guard maxLines > 0, totalLinesCount > 0 else { return [] }
        var collected: [String] = []
        for row in stride(from: totalLinesCount - 1, through: 0, by: -1) {
            let raw = String(line(atAbsoluteRow: row).map(\.char))
                .replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
            if !raw.isEmpty {
                collected.append(raw)
                if collected.count >= maxLines { break }
            }
        }
        return collected.reversed()
    }

    // MARK: - OSC 8 Hyperlinks

    public func setHyperlink(uri: String?) {
        guard let uri, !uri.isEmpty else {
            currentHyperlinkId = 0
            return
        }
        if let existing = hyperlinkReverse[uri] {
            currentHyperlinkId = existing
            return
        }
        if hyperlinkTable.count > 2000 {
            hyperlinkTable.removeAll()
            hyperlinkReverse.removeAll()
        }
        let id = nextHyperlinkId
        nextHyperlinkId &+= 1
        if nextHyperlinkId == 0 { nextHyperlinkId = 1 }
        hyperlinkTable[id] = uri
        hyperlinkReverse[uri] = id
        currentHyperlinkId = id
    }

    public func hyperlinkURI(for id: UInt32) -> String? {
        guard id != 0 else { return nil }
        return hyperlinkTable[id]
    }

    public func hyperlinkRanges(atAbsoluteRow row: Int) -> [(range: Range<Int>, uri: String)] {
        let cells = line(atAbsoluteRow: row)
        var out: [(range: Range<Int>, uri: String)] = []
        var col = 0
        while col < cells.count {
            let hid = cells[col].hyperlinkId
            if hid != 0, let uri = hyperlinkTable[hid] {
                let start = col
                while col < cells.count && cells[col].hyperlinkId == hid {
                    col += 1
                }
                out.append((range: start..<col, uri: uri))
            } else {
                col += 1
            }
        }
        return out
    }

    // MARK: - OSC 1337 Inline Images

    @discardableResult
    public func placeInlineImage(osc1337Payload payload: String) -> Bool {
        guard !isAlternateScreen else { return false }
        guard payload.hasPrefix("File=") else { return false }
        let afterFile = payload.dropFirst("File=".count)
        guard let colonIdx = afterFile.firstIndex(of: ":") else { return false }

        let argsRaw = String(afterFile[..<colonIdx])
        let base64Raw = String(afterFile[afterFile.index(after: colonIdx)...])
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var isInline = false
        var requestedCols: Int?
        var requestedRows: Int?

        for param in argsRaw.split(separator: ";") {
            let kv = param.split(separator: "=", maxSplits: 1)
            guard kv.count == 2 else { continue }
            let k = kv[0].trimmingCharacters(in: .whitespaces).lowercased()
            let v = kv[1].trimmingCharacters(in: .whitespaces).lowercased()
            if k == "inline" && (v == "1" || v == "true") {
                isInline = true
            } else if k == "width", let n = Int(v), n > 0 {
                requestedCols = n
            } else if k == "height", let n = Int(v), n > 0 {
                requestedRows = n
            }
        }

        guard isInline, !base64Raw.isEmpty, let imageData = Data(base64Encoded: base64Raw, options: .ignoreUnknownCharacters) else {
            return false
        }
        guard imageData.count <= 4 * 1024 * 1024 else { return false }

        var pxW = 320
        var pxH = 200
        if let src = CGImageSourceCreateWithData(imageData as CFData, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            if let w = props[kCGImagePropertyPixelWidth] as? Int, w > 0 { pxW = w }
            if let h = props[kCGImagePropertyPixelHeight] as? Int, h > 0 { pxH = h }
        }

        let approxCellW = 8.0
        let approxCellH = 16.5
        let maxAvailCols = max(4, cols - cursorX)
        let naturalCols = max(4, Int(ceil(Double(pxW) / approxCellW)))
        let colSpan = min(maxAvailCols, max(2, requestedCols ?? naturalCols))
        let aspectRows = Int(ceil((Double(colSpan) * approxCellW * (Double(pxH) / Double(max(1, pxW)))) / approxCellH))
        let rowSpan = min(max(1, rows - 1), min(24, max(2, requestedRows ?? aspectRows)))

        let startAbsRow = currentAbsoluteRow
        let startCol = cursorX

        let item = TerminalInlineImage(
            anchorRow: startAbsRow,
            anchorCol: startCol,
            rowSpan: rowSpan,
            colSpan: colSpan,
            pixelWidth: pxW,
            pixelHeight: pxH,
            imageData: imageData
        )
        inlineImages.append(item)
        if inlineImages.count > maxInlineImages {
            inlineImages.removeFirst(inlineImages.count - maxInlineImages)
        }

        for _ in 0..<rowSpan {
            lineFeed()
        }
        carriageReturn()
        markDirty()
        return true
    }

    private func shiftInlineImages(by delta: Int) {
        guard delta != 0, !inlineImages.isEmpty else { return }
        var kept: [TerminalInlineImage] = []
        kept.reserveCapacity(inlineImages.count)
        for var img in inlineImages {
            img.anchorRow += delta
            if img.anchorRow + img.rowSpan > 0 {
                kept.append(img)
            }
        }
        inlineImages = kept
    }

    private func shiftCommandBlocks(by delta: Int) {
        guard delta != 0, !commandBlocks.isEmpty else { return }
        var updated: [TerminalCommandBlock] = []
        updated.reserveCapacity(commandBlocks.count)
        for var block in commandBlocks {
            block.promptRow += delta
            if let csr = block.commandStartRow { block.commandStartRow = csr + delta }
            if let osr = block.outputStartRow { block.outputStartRow = osr + delta }
            if let er = block.endRow { block.endRow = er + delta }
            let lastRow = block.endRow ?? block.outputStartRow ?? block.promptRow
            if lastRow >= 0 {
                block.promptRow = max(0, block.promptRow)
                if let csr = block.commandStartRow { block.commandStartRow = max(0, csr) }
                if let osr = block.outputStartRow { block.outputStartRow = max(0, osr) }
                updated.append(block)
            }
        }
        commandBlocks = updated
        activeCommandBlockIndex = commandBlocks.isEmpty ? nil : (commandBlocks.count - 1)
    }

    private func extractCommandText(for block: TerminalCommandBlock, executedAtRow: Int) -> String? {
        if let startRow = block.commandStartRow {
            let startCol = max(0, block.commandStartCol ?? 0)
            let lastCmdRow = max(startRow, executedAtRow - (cursorX == 0 ? 1 : 0))
            let raw = text(
                from: GridPoint(row: startRow, col: startCol),
                to: GridPoint(row: lastCmdRow, col: max(0, cols - 1))
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            if !raw.isEmpty { return raw }
        }

        // Fallback when 133;B is absent (e.g. Zsh/Bash preexec): inspect the prompt line(s).
        let lastRow = max(block.promptRow, executedAtRow - 1)
        let rawLine = text(
            from: GridPoint(row: block.promptRow, col: 0),
            to: GridPoint(row: lastRow, col: max(0, cols - 1))
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawLine.isEmpty else { return nil }

        // Strip common shell prompt suffixes like "% ", "$ ", "❯ ", "➜ ", "# ", "> ".
        for marker in ["❯ ", "➜ ", "$ ", "% ", "# ", "> "] {
            if let range = rawLine.range(of: marker, options: .backwards) {
                let candidate = String(rawLine[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !candidate.isEmpty {
                    return candidate
                }
            }
        }
        return rawLine
    }

    public func text(from start: GridPoint, to end: GridPoint) -> String {
        let a = min(start, end)
        let b = max(start, end)
        let maxRow = totalLinesCount - 1
        guard maxRow >= 0 else { return "" }
        let rStart = min(max(0, a.row), maxRow)
        let rEnd = min(max(0, b.row), maxRow)
        var linesOut: [String] = []

        for r in rStart...rEnd {
            let cells = line(atAbsoluteRow: r)
            let cStart = (r == rStart) ? min(max(0, a.col), cells.count) : 0
            let cEnd = (r == rEnd) ? min(max(0, b.col), cells.count - 1) : (cells.count - 1)
            if cStart <= cEnd && cStart < cells.count {
                let raw = String(cells[cStart...cEnd].map(\.char))
                let trimmed = raw.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
                linesOut.append(trimmed)
            } else {
                linesOut.append("")
            }
        }
        return linesOut.joined(separator: "\n")
    }

    public func search(query: String) -> [GridPoint] {
        guard !query.isEmpty else { return [] }
        var matches: [GridPoint] = []
        let lower = query.lowercased()
        for r in 0..<totalLinesCount {
            let lineStr = String(line(atAbsoluteRow: r).map(\.char)).lowercased()
            var searchStart = lineStr.startIndex
            while let range = lineStr.range(of: lower, range: searchStart..<lineStr.endIndex) {
                let col = lineStr.distance(from: lineStr.startIndex, to: range.lowerBound)
                matches.append(GridPoint(row: r, col: col))
                searchStart = range.upperBound
            }
        }
        return matches
    }

    private static func makeBlankLine(cols: Int) -> [TerminalCell] {
        Array(repeating: TerminalCell.blank, count: cols)
    }

    private static func makeEmptyGrid(cols: Int, rows: Int) -> [[TerminalCell]] {
        Array(repeating: makeBlankLine(cols: cols), count: rows)
    }

    private static func resizeGrid(_ grid: [[TerminalCell]], cols: Int, rows: Int) -> [[TerminalCell]] {
        var newGrid = makeEmptyGrid(cols: cols, rows: rows)
        let copyRows = min(grid.count, rows)
        for r in 0..<copyRows {
            let copyCols = min(grid[r].count, cols)
            for c in 0..<copyCols {
                newGrid[r][c] = grid[r][c]
            }
        }
        return newGrid
    }
}
