import AppKit
import Foundation

public enum TerminalLinkKind: Equatable, Sendable {
    case url
    case filePath(line: Int?, col: Int?)
}

public struct DetectedTerminalLink: Equatable, Sendable {
    public let row: Int
    public let startCol: Int
    public let endCol: Int
    public let target: String
    public let displayText: String
    public let kind: TerminalLinkKind

    public init(
        row: Int = 0,
        startCol: Int,
        endCol: Int,
        target: String,
        displayText: String,
        kind: TerminalLinkKind
    ) {
        self.row = row
        self.startCol = startCol
        self.endCol = endCol
        self.target = target
        self.displayText = displayText
        self.kind = kind
    }

    public func contains(col: Int) -> Bool {
        col >= startCol && col <= endCol
    }
}

public struct DetectedColorSwatch: Equatable, Sendable {
    public let startCol: Int
    public let endCol: Int
    public let red: UInt8
    public let green: UInt8
    public let blue: UInt8
    public let alpha: Double

    public init(startCol: Int, endCol: Int, red: UInt8, green: UInt8, blue: UInt8, alpha: Double = 1.0) {
        self.startCol = startCol
        self.endCol = endCol
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public var nsColor: NSColor {
        NSColor(
            srgbRed: CGFloat(red) / 255.0,
            green: CGFloat(green) / 255.0,
            blue: CGFloat(blue) / 255.0,
            alpha: CGFloat(min(1.0, max(0.15, alpha)))
        )
    }
}

public enum TerminalPatternDetector {
    private static let urlRegex = try! NSRegularExpression(
        pattern: #"(?:https?://[^\s<>"'`\)\]}]+|localhost:\d{2,5}(?:/[^\s<>"'`\)\]}]*)?)"#,
        options: [.caseInsensitive]
    )

    private static let filePathRegex = try! NSRegularExpression(
        pattern: #"(?:(?<=\s)|^|["'(\[])((?:~|\.\.?|/)?(?:[A-Za-z0-9._-]+/)*[A-Za-z0-9._-]+\.[A-Za-z0-9]{1,10})(?::(\d+))?(?::(\d+))?(?=$|[\s"'`),;\]])"#,
        options: []
    )

    private static let hexColorRegex = try! NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9_])#([0-9A-Fa-f]{6})(?![0-9A-Fa-f])"#,
        options: []
    )

    private static let rgbColorRegex = try! NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9_])rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})(?:\s*,\s*([01](?:\.\d+)?|\.\d+))?\s*\)"#,
        options: [.caseInsensitive]
    )

    public static func detectLinks(
        in lineText: String,
        row: Int = 0,
        osc8Ranges: [(range: Range<Int>, uri: String)] = []
    ) -> [DetectedTerminalLink] {
        var results: [DetectedTerminalLink] = []

        for entry in osc8Ranges {
            guard !entry.range.isEmpty, !entry.uri.isEmpty else { continue }
            let startCol = entry.range.lowerBound
            let endCol = entry.range.upperBound - 1
            let kind: TerminalLinkKind = entry.uri.hasPrefix("file://")
                ? .filePath(line: nil, col: nil)
                : .url
            results.append(
                DetectedTerminalLink(
                    row: row,
                    startCol: startCol,
                    endCol: endCol,
                    target: entry.uri,
                    displayText: entry.uri,
                    kind: kind
                )
            )
        }

        let nsLine = lineText as NSString
        let fullRange = NSRange(location: 0, length: nsLine.length)

        // 1. HTTP/HTTPS and localhost:PORT URLs
        for match in urlRegex.matches(in: lineText, options: [], range: fullRange) {
            guard let swiftRange = Range(match.range, in: lineText) else { continue }
            var raw = String(lineText[swiftRange])
            while let last = raw.last, [".", ",", ";", ":"].contains(last) {
                raw.removeLast()
            }
            guard !raw.isEmpty else { continue }
            let startCol = lineText.distance(from: lineText.startIndex, to: swiftRange.lowerBound)
            let endCol = startCol + raw.count - 1
            if results.contains(where: { !(endCol < $0.startCol || startCol > $0.endCol) }) {
                continue
            }
            let target = raw.lowercased().hasPrefix("http") ? raw : "http://\(raw)"
            results.append(
                DetectedTerminalLink(
                    row: row,
                    startCol: startCol,
                    endCol: endCol,
                    target: target,
                    displayText: raw,
                    kind: .url
                )
            )
        }

        // 2. File paths (especially file.ext:line[:col] or paths containing '/')
        for match in filePathRegex.matches(in: lineText, options: [], range: fullRange) {
            let pathRange = match.range(at: 1)
            guard pathRange.location != NSNotFound,
                  let swiftPathRange = Range(pathRange, in: lineText) else { continue }

            let pathStr = String(lineText[swiftPathRange])
            let lineNum: Int? = {
                let r = match.range(at: 2)
                guard r.location != NSNotFound, let sr = Range(r, in: lineText) else { return nil }
                return Int(lineText[sr])
            }()
            let colNum: Int? = {
                let r = match.range(at: 3)
                guard r.location != NSNotFound, let sr = Range(r, in: lineText) else { return nil }
                return Int(lineText[sr])
            }()

            // Avoid false positives on domain names or version strings unless they contain '/' or ':line'.
            let looksLikePath = pathStr.contains("/") || lineNum != nil
            if !looksLikePath { continue }
            // Skip if it looks like part of a URL already matched.
            let fullMatchRange = match.range
            guard let fullSwiftRange = Range(fullMatchRange, in: lineText) else { continue }
            let matchedText = String(lineText[fullSwiftRange])
            let startCol = lineText.distance(from: lineText.startIndex, to: fullSwiftRange.lowerBound)
            let endCol = startCol + matchedText.count - 1
            if results.contains(where: { !(endCol < $0.startCol || startCol > $0.endCol) }) {
                continue
            }

            results.append(
                DetectedTerminalLink(
                    row: row,
                    startCol: startCol,
                    endCol: endCol,
                    target: pathStr,
                    displayText: matchedText,
                    kind: .filePath(line: lineNum, col: colNum)
                )
            )
        }

        return results.sorted { $0.startCol < $1.startCol }
    }

    public static func detectColors(in lineText: String) -> [DetectedColorSwatch] {
        guard lineText.contains("#") || lineText.localizedCaseInsensitiveContains("rgb") else {
            return []
        }

        var swatches: [DetectedColorSwatch] = []
        let nsLine = lineText as NSString
        let fullRange = NSRange(location: 0, length: nsLine.length)

        for match in hexColorRegex.matches(in: lineText, options: [], range: fullRange) {
            guard let fullSwift = Range(match.range, in: lineText),
                  let hexSwift = Range(match.range(at: 1), in: lineText) else { continue }
            let hexStr = String(lineText[hexSwift])
            guard let val = UInt32(hexStr, radix: 16) else { continue }
            let r = UInt8((val >> 16) & 0xFF)
            let g = UInt8((val >> 8) & 0xFF)
            let b = UInt8(val & 0xFF)
            let startCol = lineText.distance(from: lineText.startIndex, to: fullSwift.lowerBound)
            let endCol = lineText.distance(from: lineText.startIndex, to: fullSwift.upperBound) - 1
            swatches.append(DetectedColorSwatch(startCol: startCol, endCol: endCol, red: r, green: g, blue: b))
        }

        for match in rgbColorRegex.matches(in: lineText, options: [], range: fullRange) {
            guard let fullSwift = Range(match.range, in: lineText),
                  let rRange = Range(match.range(at: 1), in: lineText),
                  let gRange = Range(match.range(at: 2), in: lineText),
                  let bRange = Range(match.range(at: 3), in: lineText),
                  let r = Int(lineText[rRange]), (0...255).contains(r),
                  let g = Int(lineText[gRange]), (0...255).contains(g),
                  let b = Int(lineText[bRange]), (0...255).contains(b) else { continue }

            var alpha = 1.0
            let aRange = match.range(at: 4)
            if aRange.location != NSNotFound, let aSwift = Range(aRange, in: lineText),
               let parsedA = Double(lineText[aSwift]) {
                alpha = min(1.0, max(0.0, parsedA))
            }
            let startCol = lineText.distance(from: lineText.startIndex, to: fullSwift.lowerBound)
            let endCol = lineText.distance(from: lineText.startIndex, to: fullSwift.upperBound) - 1
            swatches.append(
                DetectedColorSwatch(
                    startCol: startCol,
                    endCol: endCol,
                    red: UInt8(r),
                    green: UInt8(g),
                    blue: UInt8(b),
                    alpha: alpha
                )
            )
        }

        return swatches.sorted { $0.startCol < $1.startCol }
    }

    public static func resolveFilePath(_ rawPath: String, cwd: String?) -> String {
        if rawPath.hasPrefix("file://"), let url = URL(string: rawPath) {
            return url.path
        }
        if rawPath.hasPrefix("~/") {
            return (NSHomeDirectory() as NSString).appendingPathComponent(String(rawPath.dropFirst(2)))
        }
        if rawPath.hasPrefix("/") {
            return URL(fileURLWithPath: rawPath).standardizedFileURL.path
        }
        let base = (cwd?.isEmpty == false ? cwd! : NSHomeDirectory())
        return URL(fileURLWithPath: rawPath, relativeTo: URL(fileURLWithPath: base, isDirectory: true))
            .standardizedFileURL.path
    }

    @MainActor
    public static func openLink(_ link: DetectedTerminalLink, cwd: String?) {
        switch link.kind {
        case .url:
            if let url = URL(string: link.target) {
                NSWorkspace.shared.open(url)
            }
        case .filePath(let line, let col):
            let resolved = resolveFilePath(link.target, cwd: cwd)
            guard FileManager.default.fileExists(atPath: resolved) else { return }

            if let line {
                let locSuffix = col.map { ":\(line):\($0)" } ?? ":\(line)"
                if NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.todesktop.230313mzl4w4u92") != nil,
                   let cursorUrl = URL(string: "cursor://file\(resolved)\(locSuffix)") {
                    NSWorkspace.shared.open(cursorUrl)
                    return
                }
                if NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode") != nil,
                   let vscodeUrl = URL(string: "vscode://file\(resolved)\(locSuffix)") {
                    NSWorkspace.shared.open(vscodeUrl)
                    return
                }
            }
            NSWorkspace.shared.open(URL(fileURLWithPath: resolved))
        }
    }
}
