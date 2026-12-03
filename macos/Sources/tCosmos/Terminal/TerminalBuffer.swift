import Foundation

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

    public static let blank = TerminalCell(char: " ", fg: .default, bg: .default, attrs: [])

    public init(
        char: Character = " ",
        fg: TerminalCellColor = .default,
        bg: TerminalCellColor = .default,
        attrs: TerminalCellAttributes = []
    ) {
        self.char = char
        self.fg = fg
        self.bg = bg
        self.attrs = attrs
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

    public var scrollTop: Int = 0
    public var scrollBottom: Int

    public var cursorVisible: Bool = true
    public var applicationCursorKeys: Bool = false
    public var bracketedPaste: Bool = false
    public var mouseTrackingEnabled: Bool = false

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
        let cell = TerminalCell(char: ch, fg: currentFg, bg: currentBg, attrs: currentAttrs)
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
                    scrollback.removeFirst(scrollback.count - maxScrollback)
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
        scrollTop = 0
        scrollBottom = rows - 1
        cursorVisible = true
        applicationCursorKeys = false
        bracketedPaste = false
        mouseTrackingEnabled = false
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
