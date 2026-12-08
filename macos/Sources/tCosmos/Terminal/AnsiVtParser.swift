import Foundation

public enum OscEvent: Equatable, Sendable {
    case titleChanged(String)
    case workingDirectoryChanged(String)
    case promptStart
    case commandStart
    case commandExecuted
    case commandFinished(Int32?)
    case progressChanged(TerminalProgressState)
}

public final class AnsiVtParser {
    private enum State {
        case ground
        case escape
        case escapeIntermediate
        case csi
        case osc
        case oscEscape
    }

    private var state: State = .ground
    private var utf8Buffer: [UInt8] = []
    private var csiBuffer: String = ""
    private var oscBuffer: [UInt8] = []
    private var escapeIntermediate: UInt8 = 0

    public var onOscEvent: ((OscEvent) -> Void)?
    public var onWriteResponse: ((Data) -> Void)?

    public init() {}

    public func feed(_ data: Data, into buffer: TerminalBuffer) {
        for byte in data {
            processByte(byte, into: buffer)
        }
        buffer.markDirty()
    }

    private func processByte(_ byte: UInt8, into buffer: TerminalBuffer) {
        switch state {
        case .ground:
            if byte == 0x1B { // ESC
                utf8Buffer.removeAll()
                state = .escape
                return
            }
            if byte < 0x20 || byte == 0x7F {
                utf8Buffer.removeAll()
                handleControlByte(byte, into: buffer)
                return
            }
            decodeUtf8AndPut(byte, into: buffer)

        case .escape:
            switch byte {
            case 0x5B: // '[' -> CSI
                csiBuffer.removeAll(keepingCapacity: true)
                state = .csi
            case 0x5D: // ']' -> OSC
                oscBuffer.removeAll(keepingCapacity: true)
                state = .osc
            case 0x28, 0x29, 0x2A, 0x2B: // charset designation ESC ( B etc.
                escapeIntermediate = byte
                state = .escapeIntermediate
            case 0x37: // ESC 7 save cursor
                buffer.saveCursor()
                state = .ground
            case 0x38: // ESC 8 restore cursor
                buffer.restoreCursor()
                state = .ground
            case 0x44: // ESC D index
                buffer.lineFeed()
                state = .ground
            case 0x45: // ESC E next line
                buffer.carriageReturn()
                buffer.lineFeed()
                state = .ground
            case 0x4D: // ESC M reverse index
                buffer.reverseIndex()
                state = .ground
            case 0x63: // ESC c full reset
                buffer.reset()
                state = .ground
            default:
                state = .ground
            }

        case .escapeIntermediate:
            // Consume final byte of 2-byte designation sequence.
            _ = escapeIntermediate
            state = .ground

        case .csi:
            if byte == 0x1B {
                state = .escape
                return
            }
            if byte < 0x20 {
                handleControlByte(byte, into: buffer)
                return
            }
            if byte >= 0x40 && byte <= 0x7E {
                dispatchCsi(final: Character(UnicodeScalar(byte)), paramsRaw: csiBuffer, into: buffer)
                csiBuffer.removeAll(keepingCapacity: true)
                state = .ground
            } else if csiBuffer.count < 256 {
                csiBuffer.append(Character(UnicodeScalar(byte)))
            }

        case .osc:
            if byte == 0x07 { // BEL terminates OSC
                dispatchOsc(String(decoding: oscBuffer, as: UTF8.self), into: buffer)
                oscBuffer.removeAll(keepingCapacity: true)
                state = .ground
            } else if byte == 0x1B {
                state = .oscEscape
            } else {
                let isImageSeq = oscBuffer.starts(with: Array("1337;".utf8))
                let maxLen = isImageSeq ? (5 * 1024 * 1024) : 8192
                if oscBuffer.count < maxLen {
                    oscBuffer.append(byte)
                }
            }

        case .oscEscape:
            if byte == 0x5C { // ST (ESC \)
                dispatchOsc(String(decoding: oscBuffer, as: UTF8.self), into: buffer)
                oscBuffer.removeAll(keepingCapacity: true)
                state = .ground
            } else {
                state = .ground
            }
        }
    }

    private func decodeUtf8AndPut(_ byte: UInt8, into buffer: TerminalBuffer) {
        if byte < 0x80 && utf8Buffer.isEmpty {
            buffer.putCharacter(Character(UnicodeScalar(byte)))
            return
        }
        utf8Buffer.append(byte)
        if utf8Buffer.count > 4 {
            utf8Buffer.removeAll()
            buffer.putCharacter("\u{FFFD}")
            return
        }
        if let decoded = String(bytes: utf8Buffer, encoding: .utf8) {
            utf8Buffer.removeAll()
            for ch in decoded {
                buffer.putCharacter(ch)
            }
        }
    }

    private func handleControlByte(_ byte: UInt8, into buffer: TerminalBuffer) {
        switch byte {
        case 0x08: // BS
            buffer.backspace()
        case 0x09: // TAB
            buffer.tab()
        case 0x0A, 0x0B, 0x0C: // LF / VT / FF
            buffer.lineFeed()
        case 0x0D: // CR
            buffer.carriageReturn()
        default:
            break
        }
    }

    private func dispatchCsi(final: Character, paramsRaw: String, into buffer: TerminalBuffer) {
        let isPrivate = paramsRaw.hasPrefix("?")
        let cleanRaw = isPrivate ? String(paramsRaw.dropFirst()) : paramsRaw
        let cleaned = cleanRaw.trimmingCharacters(in: CharacterSet(charactersIn: ">=! "))
        let params: [Int] = cleaned.isEmpty
            ? []
            : cleaned.split(separator: ";", omittingEmptySubsequences: false).map { Int($0) ?? 0 }

        func param(_ index: Int, default defaultValue: Int) -> Int {
            guard index < params.count else { return defaultValue }
            return params[index] == 0 ? defaultValue : params[index]
        }

        if isPrivate {
            switch final {
            case "h":
                for p in params { setPrivateMode(p, enabled: true, into: buffer) }
            case "l":
                for p in params { setPrivateMode(p, enabled: false, into: buffer) }
            default:
                break
            }
            return
        }

        switch final {
        case "A": // CUU
            buffer.setCursor(x: buffer.cursorX, y: max(buffer.scrollTop, buffer.cursorY - param(0, default: 1)))
        case "B": // CUD
            buffer.setCursor(x: buffer.cursorX, y: min(buffer.scrollBottom, buffer.cursorY + param(0, default: 1)))
        case "C": // CUF
            buffer.setCursor(x: buffer.cursorX + param(0, default: 1), y: buffer.cursorY)
        case "D": // CUB
            buffer.setCursor(x: buffer.cursorX - param(0, default: 1), y: buffer.cursorY)
        case "E": // CNL
            buffer.setCursor(x: 0, y: buffer.cursorY + param(0, default: 1))
        case "F": // CPL
            buffer.setCursor(x: 0, y: buffer.cursorY - param(0, default: 1))
        case "G": // CHA
            buffer.setCursor(x: param(0, default: 1) - 1, y: buffer.cursorY)
        case "H", "f": // CUP / HVP
            let row = param(0, default: 1) - 1
            let col = param(1, default: 1) - 1
            buffer.setCursor(x: col, y: row)
        case "d": // VPA
            buffer.setCursor(x: buffer.cursorX, y: param(0, default: 1) - 1)
        case "J": // ED
            buffer.eraseDisplay(mode: params.first ?? 0)
        case "K": // EL
            buffer.eraseLine(mode: params.first ?? 0)
        case "L": // IL
            buffer.insertLines(param(0, default: 1))
        case "M": // DL
            buffer.deleteLines(param(0, default: 1))
        case "@": // ICH
            buffer.insertBlankChars(param(0, default: 1))
        case "P": // DCH
            buffer.deleteChars(param(0, default: 1))
        case "X": // ECH
            buffer.eraseChars(param(0, default: 1))
        case "S": // SU
            buffer.scrollUp(lines: param(0, default: 1))
        case "T": // SD
            buffer.scrollDown(lines: param(0, default: 1))
        case "r": // DECSTBM
            let top = max(0, param(0, default: 1) - 1)
            let bottom = min(buffer.rows - 1, param(1, default: buffer.rows) - 1)
            if top < bottom {
                buffer.scrollTop = top
                buffer.scrollBottom = bottom
            }
            buffer.setCursor(x: 0, y: 0)
        case "s":
            buffer.saveCursor()
        case "u":
            buffer.restoreCursor()
        case "n": // DSR
            if (params.first ?? 0) == 6 {
                let reply = "\u{1B}[\(buffer.cursorY + 1);\(buffer.cursorX + 1)R"
                if let data = reply.data(using: .utf8) {
                    onWriteResponse?(data)
                }
            }
        case "m": // SGR
            applySgr(params.isEmpty ? [0] : params, into: buffer)
        default:
            break
        }
    }

    private func setPrivateMode(_ mode: Int, enabled: Bool, into buffer: TerminalBuffer) {
        switch mode {
        case 1:
            buffer.applicationCursorKeys = enabled
        case 25:
            buffer.cursorVisible = enabled
        case 47, 1047, 1049:
            if enabled {
                buffer.enterAlternateScreen()
            } else {
                buffer.exitAlternateScreen()
            }
        case 2004:
            buffer.bracketedPaste = enabled
        case 1000, 1002, 1003, 1006:
            buffer.mouseTrackingEnabled = enabled
        default:
            break
        }
    }

    private func applySgr(_ params: [Int], into buffer: TerminalBuffer) {
        var i = 0
        while i < params.count {
            let code = params[i]
            switch code {
            case 0:
                buffer.currentFg = .default
                buffer.currentBg = .default
                buffer.currentAttrs = []
            case 1: buffer.currentAttrs.insert(.bold)
            case 2: buffer.currentAttrs.insert(.dim)
            case 3: buffer.currentAttrs.insert(.italic)
            case 4: buffer.currentAttrs.insert(.underline)
            case 7: buffer.currentAttrs.insert(.inverse)
            case 9: buffer.currentAttrs.insert(.strikethrough)
            case 22: buffer.currentAttrs.remove([.bold, .dim])
            case 23: buffer.currentAttrs.remove(.italic)
            case 24: buffer.currentAttrs.remove(.underline)
            case 27: buffer.currentAttrs.remove(.inverse)
            case 29: buffer.currentAttrs.remove(.strikethrough)
            case 30...37:
                buffer.currentFg = .indexed(UInt8(code - 30))
            case 38:
                if i + 2 < params.count && params[i + 1] == 5 {
                    buffer.currentFg = .indexed(UInt8(clamping: params[i + 2]))
                    i += 2
                } else if i + 4 < params.count && params[i + 1] == 2 {
                    buffer.currentFg = .rgb(
                        UInt8(clamping: params[i + 2]),
                        UInt8(clamping: params[i + 3]),
                        UInt8(clamping: params[i + 4])
                    )
                    i += 4
                }
            case 39:
                buffer.currentFg = .default
            case 40...47:
                buffer.currentBg = .indexed(UInt8(code - 40))
            case 48:
                if i + 2 < params.count && params[i + 1] == 5 {
                    buffer.currentBg = .indexed(UInt8(clamping: params[i + 2]))
                    i += 2
                } else if i + 4 < params.count && params[i + 1] == 2 {
                    buffer.currentBg = .rgb(
                        UInt8(clamping: params[i + 2]),
                        UInt8(clamping: params[i + 3]),
                        UInt8(clamping: params[i + 4])
                    )
                    i += 4
                }
            case 49:
                buffer.currentBg = .default
            case 90...97:
                buffer.currentFg = .indexed(UInt8(8 + code - 90))
            case 100...107:
                buffer.currentBg = .indexed(UInt8(8 + code - 100))
            default:
                break
            }
            i += 1
        }
    }

    private func dispatchOsc(_ raw: String, into buffer: TerminalBuffer) {
        guard let semi = raw.firstIndex(of: ";") else { return }
        let code = String(raw[..<semi])
        let payload = String(raw[raw.index(after: semi)...])

        switch code {
        case "0", "1", "2":
            onOscEvent?(.titleChanged(payload))
        case "7":
            if let path = parseOsc7Path(payload) {
                onOscEvent?(.workingDirectoryChanged(path))
            }
        case "8":
            // OSC 8 ; params ; uri
            if let semi = payload.firstIndex(of: ";") {
                let uri = String(payload[payload.index(after: semi)...])
                buffer.setHyperlink(uri: uri.isEmpty ? nil : uri)
            } else {
                buffer.setHyperlink(uri: nil)
            }
        case "9":
            if let progress = TerminalProgressState.parseOsc94(payload) {
                onOscEvent?(.progressChanged(progress))
            }
        case "133":
            let parts = payload.split(separator: ";")
            guard let kind = parts.first else { return }
            switch kind {
            case "A":
                buffer.markPromptStart()
                onOscEvent?(.promptStart)
            case "B":
                buffer.markCommandStart()
                onOscEvent?(.commandStart)
            case "C":
                buffer.markCommandExecuted()
                onOscEvent?(.commandExecuted)
            case "D":
                let exitCode = parts.count > 1 ? Int32(parts[1]) : nil
                buffer.markCommandFinished(exitCode: exitCode)
                onOscEvent?(.commandFinished(exitCode))
            default:
                break
            }
        case "1337":
            buffer.placeInlineImage(osc1337Payload: payload)
        default:
            break
        }
    }

    private func parseOsc7Path(_ payload: String) -> String? {
        if payload.hasPrefix("file://") {
            if let url = URL(string: payload) {
                return url.path
            }
            let afterScheme = payload.dropFirst("file://".count)
            if let slashIdx = afterScheme.firstIndex(of: "/") {
                let rawPath = String(afterScheme[slashIdx...])
                return rawPath.removingPercentEncoding ?? rawPath
            }
        }
        if payload.hasPrefix("/") {
            return payload.removingPercentEncoding ?? payload
        }
        return nil
    }
}
