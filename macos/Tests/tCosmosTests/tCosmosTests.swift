import AppKit
import CoreText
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

    func testSemVerParsingAndComparison() {
        XCTAssertEqual(SemVer(parsing: "macos-v0.1.0"), SemVer(major: 0, minor: 1, patch: 0))
        XCTAssertEqual(SemVer(parsing: "windows-v1.2.3"), SemVer(major: 1, minor: 2, patch: 3))
        XCTAssertEqual(SemVer(parsing: "v0.10.2"), SemVer(major: 0, minor: 10, patch: 2))
        XCTAssertLessThan(SemVer(parsing: "0.1.9")!, SemVer(parsing: "0.1.10")!)
        XCTAssertLessThan(SemVer(parsing: "0.1.10")!, SemVer(parsing: "0.2.0")!)
        XCTAssertNil(SemVer(parsing: "not-a-version"))
    }

    func testSelectLatestMacReleaseFiltersPlatformAndDrafts() {
        let releases: [GitHubRelease] = [
            GitHubRelease(
                tagName: "windows-v9.9.9",
                name: "Windows 9.9.9",
                body: nil,
                draft: false,
                prerelease: false,
                htmlUrl: "https://example.com/win",
                publishedAt: nil,
                assets: [GitHubReleaseAsset(name: "tCosmos-windows-v9.9.9-x64.zip", browserDownloadUrl: "https://example.com/win.zip", size: 100)]
            ),
            GitHubRelease(
                tagName: "macos-v0.3.0",
                name: "Draft",
                body: nil,
                draft: true,
                prerelease: false,
                htmlUrl: "https://example.com/draft",
                publishedAt: nil,
                assets: [GitHubReleaseAsset(name: "tCosmos-macos-v0.3.0-arm64.zip", browserDownloadUrl: "https://example.com/draft.zip", size: 100)]
            ),
            GitHubRelease(
                tagName: "macos-v0.2.0",
                name: "macOS 0.2.0",
                body: "New features",
                draft: false,
                prerelease: false,
                htmlUrl: "https://example.com/0.2.0",
                publishedAt: nil,
                assets: []
            ),
            GitHubRelease(
                tagName: "macos-v0.1.2",
                name: "macOS 0.1.2",
                body: "Bug fixes",
                draft: false,
                prerelease: false,
                htmlUrl: "https://example.com/0.1.2",
                publishedAt: nil,
                assets: [GitHubReleaseAsset(name: "tCosmos-macos-v0.1.2-arm64.zip", browserDownloadUrl: "https://example.com/0.1.2.zip", size: 5242880)]
            ),
        ]

        let selected = UpdateService.selectLatestUpdate(from: releases, currentVersion: "0.1.0")
        XCTAssertEqual(selected?.tagName, "macos-v0.1.2")
        XCTAssertEqual(selected?.version, "0.1.2")
        XCTAssertEqual(selected?.assetName, "tCosmos-macos-v0.1.2-arm64.zip")

        XCTAssertNil(UpdateService.selectLatestUpdate(from: releases, currentVersion: "0.1.2"))
    }

    func testAnsiParserOsc94ProgressAndPriority() {
        let buffer = TerminalBuffer(cols: 40, rows: 10)
        let parser = AnsiVtParser()
        var events: [TerminalProgressState] = []
        parser.onOscEvent = { evt in
            if case .progressChanged(let state) = evt {
                events.append(state)
            }
        }

        let seq = [
            "\u{1B}]9;4;1;45\u{07}",
            "\u{1B}]9;4;1;150\u{1B}\\",
            "\u{1B}]9;4;2\u{07}",
            "\u{1B}]9;4;3\u{07}",
            "\u{1B}]9;4;4;70\u{07}",
            "\u{1B}]9;4;0\u{07}",
            "\u{1B}]9;9;C:\\Users\\alex\u{07}",
        ].joined()

        parser.feed(Data(seq.utf8), into: buffer)

        XCTAssertEqual(events, [
            TerminalProgressState(kind: .normal, percent: 45),
            TerminalProgressState(kind: .normal, percent: 100),
            TerminalProgressState(kind: .error, percent: 100),
            TerminalProgressState(kind: .indeterminate, percent: nil),
            TerminalProgressState(kind: .paused, percent: 70),
            TerminalProgressState(kind: .hidden, percent: nil),
        ])

        let aggregated = TerminalProgressState.mostProminent(in: [
            TerminalProgressState(kind: .hidden, percent: nil),
            TerminalProgressState(kind: .indeterminate, percent: nil),
            TerminalProgressState(kind: .normal, percent: 80),
            TerminalProgressState(kind: .paused, percent: 30),
            TerminalProgressState(kind: .error, percent: 55),
        ])
        XCTAssertEqual(aggregated, TerminalProgressState(kind: .error, percent: 55))
    }

    @MainActor
    func testAppStatePaneZoomToggleAndGuards() {
        let state = AppState()
        let p1 = TerminalPaneConfig(paneId: "p1", profileId: "local.zsh")
        let p2 = TerminalPaneConfig(paneId: "p2", profileId: "local.zsh")
        let tabSingle = WorkspaceTab(tabId: "t-single", title: "Single", layout: .terminal(p1))
        let tabSplit = WorkspaceTab(
            tabId: "t-split",
            title: "Split",
            layout: .terminal(p1).splitting(paneId: "p1", direction: .horizontal, newPane: p2)
        )
        let ws = Workspace(id: "ws-1", name: "Main", tabs: [tabSingle, tabSplit], activeTabId: "t-single")
        state.workspaces = [ws]
        state.activeWorkspaceId = ws.id
        state.focusedPaneId = "p1"

        // Single-pane tab cannot zoom
        state.togglePaneZoom("p1")
        XCTAssertNil(state.activeZoomedPaneId)

        // Split tab toggles zoom on and off
        state.workspaces[0].activeTabId = "t-split"
        state.focusedPaneId = "p2"
        state.togglePaneZoom()
        XCTAssertEqual(state.activeZoomedPaneId, "p2")
        XCTAssertTrue(state.isPaneZoomed("p2"))
        XCTAssertFalse(state.isPaneZoomed("p1"))

        state.togglePaneZoom("p2")
        XCTAssertNil(state.activeZoomedPaneId)
    }

    func testTerminalBufferCommandBlocksAndPromptNavigation() {
        let buffer = TerminalBuffer(cols: 40, rows: 6, maxScrollback: 100)
        let parser = AnsiVtParser()

        let stream = [
            "\u{1B}]133;A\u{07}$ \u{1B}]133;B\u{07}echo hi\r\n\u{1B}]133;C\u{07}hi\r\n\u{1B}]133;D;0\u{07}",
            "\u{1B}]133;A\u{07}$ \u{1B}]133;B\u{07}false\r\n\u{1B}]133;C\u{07}err line\r\n\u{1B}]133;D;1\u{07}",
        ].joined()

        parser.feed(Data(stream.utf8), into: buffer)

        XCTAssertEqual(buffer.commandBlocks.count, 2)
        XCTAssertEqual(buffer.commandBlocks[0].commandText, "echo hi")
        XCTAssertEqual(buffer.commandBlocks[0].exitCode, 0)
        XCTAssertEqual(buffer.commandBlockOutputText(buffer.commandBlocks[0]), "hi")

        XCTAssertEqual(buffer.commandBlocks[1].commandText, "false")
        XCTAssertEqual(buffer.commandBlocks[1].exitCode, 1)
        XCTAssertEqual(buffer.commandBlockOutputText(buffer.commandBlocks[1]), "err line")

        let secondPrompt = buffer.commandBlocks[1].promptRow
        XCTAssertEqual(buffer.previousPromptRow(before: secondPrompt), buffer.commandBlocks[0].promptRow)
        XCTAssertEqual(buffer.nextPromptRow(after: buffer.commandBlocks[0].promptRow), secondPrompt)
    }

    func testOsc8HyperlinksPatternLinksAndColorSwatches() {
        let buffer = TerminalBuffer(cols: 60, rows: 5)
        let parser = AnsiVtParser()
        let osc8Seq = "\u{1B}]8;;https://github.com/stoicul/tcosmos\u{07}repo\u{1B}]8;;\u{07} src/App.tsx:42:10 #38BDF8"
        parser.feed(Data(osc8Seq.utf8), into: buffer)

        let ranges = buffer.hyperlinkRanges(atAbsoluteRow: 0)
        XCTAssertEqual(ranges.count, 1)
        XCTAssertEqual(ranges[0].range, 0..<4)
        XCTAssertEqual(ranges[0].uri, "https://github.com/stoicul/tcosmos")

        let lineStr = String(buffer.line(atAbsoluteRow: 0).map(\.char))
        let links = TerminalPatternDetector.detectLinks(in: lineStr, row: 0, osc8Ranges: ranges)
        XCTAssertEqual(links.count, 2)
        XCTAssertEqual(links[0].target, "https://github.com/stoicul/tcosmos")
        XCTAssertEqual(links[1].target, "src/App.tsx")
        XCTAssertEqual(links[1].kind, .filePath(line: 42, col: 10))

        let colors = TerminalPatternDetector.detectColors(in: "accent #38BDF8 green rgb(74, 222, 128) sha deadbeef0123")
        XCTAssertEqual(colors.count, 2)
        XCTAssertEqual(colors[0].red, 0x38)
        XCTAssertEqual(colors[0].green, 0xBD)
        XCTAssertEqual(colors[0].blue, 0xF8)
        XCTAssertEqual(colors[1].red, 74)
        XCTAssertEqual(colors[1].green, 222)
        XCTAssertEqual(colors[1].blue, 128)

        let resolved = TerminalPatternDetector.resolveFilePath("src/App.tsx", cwd: "/Users/alex/dev")
        XCTAssertEqual(resolved, "/Users/alex/dev/src/App.tsx")
    }

    func testGitPorcelainV2Parser() {
        let sample = """
        # branch.oid abc1234567890
        # branch.head main
        # branch.upstream origin/main
        # branch.ab +2 -1
        1 .M N... 100644 100644 100644 aaa bbb src/App.tsx
        ? untracked.txt
        """
        let status = GitContextService.parsePorcelainV2(sample)
        XCTAssertEqual(status?.branch, "main")
        XCTAssertEqual(status?.dirtyCount, 2)
        XCTAssertEqual(status?.ahead, 2)
        XCTAssertEqual(status?.behind, 1)
        XCTAssertEqual(status?.isDetached, false)
        XCTAssertEqual(status?.badgeText, "main • 2✎ ↑2 ↓1")
    }

    @MainActor
    func testAppStateBroadcastToggleAndCleanup() {
        let state = AppState()
        let p1 = TerminalPaneConfig(paneId: "p1", profileId: "local.zsh")
        let p2 = TerminalPaneConfig(paneId: "p2", profileId: "local.zsh")
        let p3 = TerminalPaneConfig(paneId: "p3", profileId: "local.zsh")
        let layout = LayoutNode.terminal(p1)
            .splitting(paneId: "p1", direction: .horizontal, newPane: p2)
            .splitting(paneId: "p2", direction: .vertical, newPane: p3)
        let tab = WorkspaceTab(tabId: "t1", title: "Split", layout: layout)
        let ws = Workspace(id: "ws-1", name: "Main", tabs: [tab], activeTabId: "t1")
        state.workspaces = [ws]
        state.activeWorkspaceId = ws.id

        state.toggleTabBroadcast()
        XCTAssertEqual(state.activeBroadcastPaneIds, Set(["p1", "p2", "p3"]))
        XCTAssertTrue(state.isPaneBroadcasting("p2"))

        // Remove p3 from broadcast -> p1 & p2 remain synced
        state.togglePaneBroadcast("p3")
        XCTAssertEqual(state.activeBroadcastPaneIds, Set(["p1", "p2"]))
        XCTAssertFalse(state.isPaneBroadcasting("p3"))

        // Remove p2 -> <=1 pane remains, so broadcast turns off automatically
        state.togglePaneBroadcast("p2")
        XCTAssertTrue(state.activeBroadcastPaneIds.isEmpty)
    }

    func testOsc1337InlineImageParsingAndPlacement() {
        let buffer = TerminalBuffer(cols: 40, rows: 15)
        let parser = AnsiVtParser()
        // 1x1 PNG base64
        let tinyPng = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
        let seq = "\u{1B}]1337;File=inline=1;width=4;height=2:\(tinyPng)\u{07}"
        parser.feed(Data(seq.utf8), into: buffer)

        XCTAssertEqual(buffer.inlineImages.count, 1)
        XCTAssertEqual(buffer.inlineImages[0].anchorRow, 0)
        XCTAssertEqual(buffer.inlineImages[0].colSpan, 4)
        XCTAssertEqual(buffer.inlineImages[0].rowSpan, 2)
        XCTAssertEqual(buffer.inlineImages[0].pixelWidth, 1)
        XCTAssertEqual(buffer.inlineImages[0].pixelHeight, 1)
        XCTAssertEqual(buffer.cursorY, 2)
    }

    @MainActor
    func testTailPreviewLinesAndFocusPaneLocation() {
        let buffer = TerminalBuffer(cols: 40, rows: 10)
        let parser = AnsiVtParser()
        parser.feed(Data("line1\r\n\r\nline2\r\nline3\r\n".utf8), into: buffer)
        XCTAssertEqual(buffer.tailPreviewLines(maxLines: 2), ["line2", "line3"])

        let state = AppState()
        let p1 = TerminalPaneConfig(paneId: "p1", profileId: "local.zsh")
        let p2 = TerminalPaneConfig(paneId: "p2", profileId: "local.zsh")
        let ws1 = Workspace(id: "ws-1", name: "One", tabs: [WorkspaceTab(tabId: "t1", title: "T1", layout: .terminal(p1))], activeTabId: "t1")
        let ws2 = Workspace(id: "ws-2", name: "Two", tabs: [WorkspaceTab(tabId: "t2", title: "T2", layout: .terminal(p2))], activeTabId: "t2")
        state.workspaces = [ws1, ws2]
        state.activeWorkspaceId = "ws-1"
        state.focusedPaneId = "p1"

        state.focusPaneLocation(workspaceId: "ws-2", tabId: "t2", paneId: "p2")
        XCTAssertEqual(state.activeWorkspaceId, "ws-2")
        XCTAssertEqual(state.focusedPaneId, "p2")
    }

    func testAmbientEffectSettingsBackwardCompat() throws {
        let legacyJson = #"{"schemaVersion":1,"themeId":"cosmos-dark"}"#
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(legacyJson.utf8))
        XCTAssertEqual(decoded.ambientEffect, .none)
        XCTAssertEqual(decoded.ambientEffectIntensity, 0.55, accuracy: 0.001)

        var custom = AppSettings()
        custom.ambientEffect = .snowfall
        custom.ambientEffectIntensity = 0.8
        let encoded = try JSONEncoder().encode(custom)
        let roundTrip = try JSONDecoder().decode(AppSettings.self, from: encoded)
        XCTAssertEqual(roundTrip.ambientEffect, .snowfall)
        XCTAssertEqual(roundTrip.ambientEffectIntensity, 0.8, accuracy: 0.001)
    }

    func testSnowDriftAccumulationAndCap() {
        var accum = 0.0
        for _ in 0..<250 {
            accum = SnowDriftModel.stepAccumulation(
                current: accum,
                activityLevel: 0.0,
                isCommandRunning: false,
                dt: 0.1
            )
        }
        XCTAssertEqual(accum, 1.0, accuracy: 0.0001)

        // When active (typing, output, or running command), piled snow melts down without dropping below zero
        let afterActivity = SnowDriftModel.stepAccumulation(
            current: accum,
            activityLevel: 0.9,
            isCommandRunning: true,
            dt: 0.2
        )
        XCTAssertLessThan(afterActivity, 1.0)
        XCTAssertGreaterThan(afterActivity, 0.8)
    }

    func testSeparateTerminalHistoryLaunchPlansAndSettings() throws {
        let defaults = AppSettings()
        XCTAssertTrue(defaults.separateTerminalHistory)

        var custom = AppSettings()
        custom.separateTerminalHistory = false
        let encoded = try JSONEncoder().encode(custom)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: encoded)
        XCTAssertFalse(decoded.separateTerminalHistory)

        let zshProfile = ShellProfile(
            id: "test.zsh",
            name: "Zsh",
            shell: .zsh,
            executablePath: "/bin/zsh",
            args: ["-l"]
        )
        let planA = try LaunchPlannerService.buildPlan(
            request: LaunchRequest(
                profile: zshProfile,
                paneId: "pane-alpha",
                separateTerminalHistory: true
            )
        )
        let planB = try LaunchPlannerService.buildPlan(
            request: LaunchRequest(
                profile: zshProfile,
                paneId: "pane-beta",
                separateTerminalHistory: true
            )
        )
        let planShared = try LaunchPlannerService.buildPlan(
            request: LaunchRequest(
                profile: zshProfile,
                paneId: "pane-alpha",
                separateTerminalHistory: false
            )
        )

        XCTAssertNotNil(planA.environment["TCOSMOS_HISTFILE"])
        XCTAssertNotNil(planB.environment["TCOSMOS_HISTFILE"])
        XCTAssertNotEqual(planA.environment["TCOSMOS_HISTFILE"], planB.environment["TCOSMOS_HISTFILE"])
        XCTAssertEqual(planA.environment["HISTFILE"], planA.environment["TCOSMOS_HISTFILE"])
        XCTAssertNil(planShared.environment["TCOSMOS_HISTFILE"])
    }

    func testMacTerminalNavigationAndEditingShortcuts() {
        // Option word navigation & deletion
        XCTAssertEqual(
            TerminalKeyTranslator.translateSpecialKey(keyCode: 123, modifiers: .option, appCursor: false),
            "\u{1B}b"
        )
        XCTAssertEqual(
            TerminalKeyTranslator.translateSpecialKey(keyCode: 124, modifiers: .option, appCursor: false),
            "\u{1B}f"
        )
        XCTAssertEqual(
            TerminalKeyTranslator.translateSpecialKey(keyCode: 51, modifiers: .option, appCursor: false),
            "\u{1B}\u{7F}"
        )
        XCTAssertEqual(
            TerminalKeyTranslator.translateSpecialKey(keyCode: 117, modifiers: .option, appCursor: false),
            "\u{1B}d"
        )

        // Command line navigation, line deletion, and interrupt
        XCTAssertEqual(
            TerminalKeyTranslator.commandNavigationAction(keyCode: 123, charactersIgnoringModifiers: nil),
            .sendText("\u{01}")
        )
        XCTAssertEqual(
            TerminalKeyTranslator.commandNavigationAction(keyCode: 124, charactersIgnoringModifiers: nil),
            .sendText("\u{05}")
        )
        XCTAssertEqual(
            TerminalKeyTranslator.commandNavigationAction(keyCode: 51, charactersIgnoringModifiers: nil),
            .sendText("\u{15}")
        )
        XCTAssertEqual(
            TerminalKeyTranslator.commandNavigationAction(keyCode: 117, charactersIgnoringModifiers: nil),
            .sendText("\u{0B}")
        )
        XCTAssertEqual(
            TerminalKeyTranslator.commandNavigationAction(keyCode: 47, charactersIgnoringModifiers: "."),
            .sendText("\u{03}")
        )

        // Control+Arrow and Control+Space / Control+/
        XCTAssertEqual(
            TerminalKeyTranslator.translateSpecialKey(keyCode: 123, modifiers: .control, appCursor: false),
            "\u{1B}[1;5D"
        )
        XCTAssertEqual(
            TerminalKeyTranslator.translateControlKey(keyCode: 49, charactersIgnoringModifiers: " "),
            Data([0x00])
        )
        XCTAssertEqual(
            TerminalKeyTranslator.translateControlKey(keyCode: 44, charactersIgnoringModifiers: "/"),
            Data([0x1F])
        )

        // PageUp/PageDown scrolls in normal screen, sends escape sequence in alternate screen
        XCTAssertEqual(
            TerminalKeyTranslator.scrollbackAction(keyCode: 116, modifiers: [], isAlternateScreen: false, pageRows: 30),
            .scrollBy(28)
        )
        XCTAssertNil(
            TerminalKeyTranslator.scrollbackAction(keyCode: 116, modifiers: [], isAlternateScreen: true, pageRows: 30)
        )
    }

    @MainActor
    func testAppSettingsTabSleepTimeoutDefaultsAndPersistence() throws {
        let legacyJson = #"{"schemaVersion":1,"themeId":"cosmos-dark"}"#
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(legacyJson.utf8))
        XCTAssertEqual(decoded.tabSleepTimeoutMinutes, 15)

        var custom = decoded
        custom.tabSleepTimeoutMinutes = 30
        let encoded = try JSONEncoder().encode(custom)
        let roundtripped = try JSONDecoder().decode(AppSettings.self, from: encoded)
        XCTAssertEqual(roundtripped.tabSleepTimeoutMinutes, 30)
    }

    @MainActor
    func testTabSleepStateAndGuards() {
        let state = AppState()
        let pActive = TerminalPaneConfig(paneId: "p-active", profileId: "local.zsh")
        let pBg = TerminalPaneConfig(paneId: "p-bg", profileId: "local.zsh", cwd: "/tmp")
        let activeTab = WorkspaceTab(tabId: "t-active", title: "Active", layout: .terminal(pActive))
        let bgTab = WorkspaceTab(tabId: "t-bg", title: "Background", layout: .terminal(pBg))
        let ws = Workspace(id: "ws-1", name: "Main", tabs: [activeTab, bgTab], activeTabId: "t-active")
        state.workspaces = [ws]
        state.activeWorkspaceId = ws.id
        state.focusedPaneId = "p-active"

        // Without live sessions, panes are considered sleeping
        XCTAssertTrue(state.isTabSleeping(activeTab))
        XCTAssertTrue(state.isTabSleeping(bgTab))
        XCTAssertTrue(state.isPaneSleeping("p-bg"))

        // Auto-sleep must not trigger when no live sessions exist or timeout is 0
        XCTAssertFalse(state.canAutoSleepTab(bgTab, workspaceId: ws.id))
        state.settings.tabSleepTimeoutMinutes = 0
        XCTAssertFalse(state.canAutoSleepTab(activeTab, workspaceId: ws.id))
    }

    func testSubprocessStructuralEqualityIgnoresVolatileMetrics() {
        let base = SubprocessInfo(
            pid: 4242,
            ppid: 1000,
            parentName: "node",
            depth: 2,
            name: "esbuild",
            cmdline: "esbuild --service",
            cwd: "/tmp",
            stdoutPath: nil,
            stderrPath: nil,
            stdoutIsPipe: true,
            stderrIsPipe: false,
            listeningPorts: [3000],
            isForeground: true,
            stateCode: 2,
            startTimeSec: 1700000000,
            residentBytes: 10_000_000,
            cpuTimeNs: 500_000
        )
        let tickLater = SubprocessInfo(
            pid: 4242,
            ppid: 1000,
            parentName: "node",
            depth: 2,
            name: "esbuild",
            cmdline: "esbuild --service",
            cwd: "/tmp",
            stdoutPath: nil,
            stderrPath: nil,
            stdoutIsPipe: true,
            stderrIsPipe: false,
            listeningPorts: [3000],
            isForeground: true,
            stateCode: 2,
            startTimeSec: 1700000000,
            residentBytes: 12_500_000,
            cpuTimeNs: 950_000
        )
        let portAdded = SubprocessInfo(
            pid: 4242,
            ppid: 1000,
            parentName: "node",
            depth: 2,
            name: "esbuild",
            cmdline: "esbuild --service",
            cwd: "/tmp",
            stdoutPath: nil,
            stderrPath: nil,
            stdoutIsPipe: true,
            stderrIsPipe: false,
            listeningPorts: [3000, 5173],
            isForeground: true,
            stateCode: 2,
            startTimeSec: 1700000000,
            residentBytes: 12_500_000,
            cpuTimeNs: 950_000
        )

        XCTAssertNotEqual(base, tickLater)
        XCTAssertTrue(base.matchesStructurally(tickLater))
        XCTAssertFalse(base.matchesStructurally(portAdded))
    }

    func testStorageServiceDeduplicatesIdenticalWorkspaceSaves() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tcosmos-storage-dedup-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let storage = StorageService(appSupportDirectory: tmpDir)
        let pane = TerminalPaneConfig(paneId: "p1", profileId: "local.zsh", cwd: "/tmp")
        let tab = WorkspaceTab(tabId: "t1", title: "tmp", layout: .terminal(pane))
        let ws = Workspace(id: "w1", name: "Main", tabs: [tab], activeTabId: "t1")
        let doc = WorkspacesDocument(schemaVersion: 1, activeWorkspaceId: "w1", workspaces: [ws])

        storage.saveWorkspaces(doc)
        let url = tmpDir.appendingPathComponent("workspaces.json")
        let attrs1 = try FileManager.default.attributesOfItem(atPath: url.path)
        let inode1 = attrs1[.systemFileNumber] as? NSNumber

        // Saving identical document should be a no-op (no atomic rewrite -> same inode)
        storage.saveWorkspaces(doc)
        let attrs2 = try FileManager.default.attributesOfItem(atPath: url.path)
        let inode2 = attrs2[.systemFileNumber] as? NSNumber
        XCTAssertEqual(inode1, inode2)
    }

    func testCoreTextFlippedGlyphOrientationMatchesAppKit() throws {
        let font = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        let width = 32
        let height = 32

        func renderAndFindBounds(_ drawBlock: (CGContext) -> Void) -> (minY: Int, maxY: Int, topInk: Int, bottomInk: Int) {
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: width,
                pixelsHigh: height,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: width * 4,
                bitsPerPixel: 32
            )!
            NSGraphicsContext.saveGraphicsState()
            let baseCtx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
            baseCtx.translateBy(x: 0, y: CGFloat(height))
            baseCtx.scaleBy(x: 1, y: -1)
            let gctx = NSGraphicsContext(cgContext: baseCtx, flipped: true)
            NSGraphicsContext.current = gctx
            drawBlock(gctx.cgContext)
            NSGraphicsContext.restoreGraphicsState()

            var minY = height
            var maxY = -1
            for y in 0..<height {
                for x in 0..<width {
                    if let c = rep.colorAt(x: x, y: y), c.alphaComponent > 0.1 {
                        minY = min(minY, y)
                        maxY = max(maxY, y)
                    }
                }
            }
            let midY = (minY + maxY) / 2
            var topInk = 0
            var bottomInk = 0
            for y in minY...max(minY, maxY) {
                for x in 0..<width {
                    if let c = rep.colorAt(x: x, y: y), c.alphaComponent > 0.1 {
                        if y <= midY { topInk += 1 } else { bottomInk += 1 }
                    }
                }
            }
            return (minY, maxY, topInk, bottomInk)
        }

        // Draw an asymmetric glyph ('L') both ways and compare vertical bounds + right-side-up orientation
        let nsBounds = renderAndFindBounds { _ in
            ("L" as NSString).draw(
                at: CGPoint(x: 6, y: 6),
                withAttributes: [.font: font, .foregroundColor: NSColor.white]
            )
        }

        let ctBounds = renderAndFindBounds { ctx in
            var ch: UniChar = 76 // 'L'
            var glyph: CGGlyph = 0
            CTFontGetGlyphsForCharacters(font as CTFont, &ch, &glyph, 1)
            var pos = CGPoint(x: 6, y: -(6 + font.ascender))
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.setTextDrawingMode(.fill)
            ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
            CTFontDrawGlyphs(font as CTFont, &glyph, &pos, 1, ctx)
        }

        XCTAssertGreaterThan(ctBounds.bottomInk, ctBounds.topInk)
        XCTAssertGreaterThan(nsBounds.bottomInk, nsBounds.topInk)
        XCTAssertLessThanOrEqual(abs(ctBounds.minY - nsBounds.minY), 2)
        XCTAssertLessThanOrEqual(abs(ctBounds.maxY - nsBounds.maxY), 2)
    }
}
