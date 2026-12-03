import XCTest
@testable import tCosmos

final class tCosmosTests: XCTestCase {
    func testAnsiParserCursorAndSgr() {
        let buffer = TerminalBuffer(cols: 40, rows: 10)
        let parser = AnsiVtParser()
        let seq = "\u{1B}[31mHello\u{1B}[0m\r\nWorld"
        parser.feed(Data(seq.utf8), into: buffer)

        XCTAssertEqual(buffer.primaryGrid[0][0].char, "H")
        XCTAssertEqual(buffer.primaryGrid[0][0].fg, .indexed(1))
        XCTAssertEqual(buffer.primaryGrid[1][0].char, "W")
        XCTAssertEqual(buffer.cursorX, 5)
        XCTAssertEqual(buffer.cursorY, 1)
    }

    func testAnsiParserAlternateScreenAndOsc7() {
        let buffer = TerminalBuffer(cols: 40, rows: 10)
        let parser = AnsiVtParser()
        var observedCwd: String?
        parser.onOscEvent = { evt in
            if case .workingDirectoryChanged(let path) = evt {
                observedCwd = path
            }
        }

        parser.feed(Data("Primary".utf8), into: buffer)
        parser.feed(Data("\u{1B}[?1049hAltScreen\u{1B}]7;file://localhost/Users/alex/dev\u{07}".utf8), into: buffer)

        XCTAssertTrue(buffer.isAlternateScreen)
        XCTAssertEqual(buffer.alternateGrid[0][0].char, "A")
        XCTAssertEqual(observedCwd, "/Users/alex/dev")

        parser.feed(Data("\u{1B}[?1049l".utf8), into: buffer)
        XCTAssertFalse(buffer.isAlternateScreen)
        XCTAssertEqual(buffer.primaryGrid[0][0].char, "P")
    }

    func testLayoutNodeSplitAndRemove() {
        let p1 = TerminalPaneConfig(paneId: "p1", profileId: "local.zsh")
        let p2 = TerminalPaneConfig(paneId: "p2", profileId: "local.bash")
        let root = LayoutNode.terminal(p1)
            .splitting(paneId: "p1", direction: .horizontal, newPane: p2)

        XCTAssertEqual(root.allPaneIds, ["p1", "p2"])
        let remaining = root.removing(paneId: "p1")
        XCTAssertEqual(remaining?.allPaneIds, ["p2"])
    }

    func testEnvironmentOverlaysAndPathDiagnostics() {
        let base: [String: String] = [
            "HOME": "/Users/test",
            "PATH": "/usr/bin:/usr/bin:/nonexistent_tcosmos_dir_123",
            "API_TOKEN": "secret123",
        ]
        let overlaid = EnvironmentService.applyOverlays(
            base: base,
            overlays: [
                .prependPath(name: "PATH", entry: "/opt/homebrew/bin"),
                .set(name: "FOO", value: "bar"),
                .remove(name: "API_TOKEN"),
            ]
        )

        XCTAssertEqual(overlaid["FOO"], "bar")
        XCTAssertNil(overlaid["API_TOKEN"])
        XCTAssertTrue(overlaid["PATH"]?.hasPrefix("/opt/homebrew/bin:") == true)

        let pathDiag = EnvironmentService.analyzePath(base["PATH"])
        XCTAssertEqual(pathDiag.duplicateCount, 1)
        XCTAssertGreaterThanOrEqual(pathDiag.missingCount, 1)
    }

    func testRecoveryArguments() {
        XCTAssertEqual(LaunchPlannerService.noProfileArguments(for: .zsh), ["--no-rcs", "-i"])
        XCTAssertEqual(LaunchPlannerService.noProfileArguments(for: .bash), ["--noprofile", "--norc", "-i"])
    }
}
