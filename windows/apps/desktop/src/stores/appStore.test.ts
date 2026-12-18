import { beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("../features/terminal/terminalRegistry", () => ({
  getThemePreset: (id: string) => ({ id, label: id, swatchAccent: "#38bdf8" }),
  terminalRegistry: {
    setProgressHandler: vi.fn(),
    setCwdResolver: vi.fn(),
    setInputHandler: vi.fn(),
    setPortsHandler: vi.fn(),
    applySettings: vi.fn(),
    applyPaneTheme: vi.fn(),
    applyPaneTextColor: vi.fn(),
    bindSession: vi.fn(),
    dispose: vi.fn(),
    fit: vi.fn(() => null),
    focus: vi.fn(),
    reset: vi.fn(),
    writeOutput: vi.fn(),
    writeLocalNotice: vi.fn(),
    syncSubprocessOffsets: vi.fn(),
  },
}));

import { ipc } from "../bridge/ipc";
import type { AvailableRelease } from "../bridge/types";
import { stepSnowAccumulation } from "../features/terminal/AmbientEffectOverlay";
import { extractCommandFromLine, projectCommandBlocks } from "../features/terminal/commandBlocks";
import {
  buildOpenHref,
  detectLineColors,
  detectLineLinks,
  resolveWindowsFileTarget,
} from "../features/terminal/linksAndColors";
import { mostProminentProgress, parseOsc94Payload } from "../features/terminal/oscProgress";
import { parseOsc1337InlineImage } from "../features/terminal/inlineImages";
import { extractListeningPorts } from "../features/terminal/portDetector";
import { useAppStore } from "./appStore";

const sampleRelease: AvailableRelease = {
  version: "0.2.0",
  tagName: "windows-v0.2.0",
  releaseNotes: "Auto-update support",
  htmlUrl: "https://github.com/stoicul/tcosmos/releases/tag/windows-v0.2.0",
  assetName: "tcosmos-desktop.exe",
  downloadUrl: "https://example.com/tcosmos-desktop.exe",
  assetSize: 10_000_000,
};

describe("appStore updater flow", () => {
  beforeEach(() => {
    vi.restoreAllMocks();
    useAppStore.setState({
      appVersion: "0.1.1",
      updateStatus: { kind: "idle" },
    });
  });

  it("sets updateStatus to available when a newer release is found", async () => {
    vi.spyOn(ipc, "updaterCheck").mockResolvedValue({
      currentVersion: "0.1.1",
      availableRelease: sampleRelease,
    });

    await useAppStore.getState().checkForUpdates(false);
    expect(useAppStore.getState().updateStatus).toEqual({
      kind: "available",
      release: sampleRelease,
    });
  });

  it("sets updateStatus to upToDate when no release is newer", async () => {
    vi.spyOn(ipc, "updaterCheck").mockResolvedValue({
      currentVersion: "0.2.0",
      availableRelease: null,
    });

    await useAppStore.getState().checkForUpdates(true);
    expect(useAppStore.getState().updateStatus.kind).toBe("upToDate");
    expect(useAppStore.getState().appVersion).toBe("0.2.0");
  });

  it("streams download/install progress and recovers to retryable failed state on error", async () => {
    useAppStore.setState({
      updateStatus: { kind: "available", release: sampleRelease },
    });
    vi.spyOn(ipc, "sessionsSnapshotCwds").mockResolvedValue({});
    vi.spyOn(ipc, "workspacesSave").mockResolvedValue();

    const observedStages: string[] = [];
    vi.spyOn(ipc, "updaterInstallAndRestart").mockImplementation(async (_rel, onProgress) => {
      onProgress({ stage: "downloading", progress: 0.5 });
      observedStages.push(useAppStore.getState().updateStatus.kind);
      onProgress({ stage: "installing" });
      observedStages.push(useAppStore.getState().updateStatus.kind);
      throw new Error("Simulated network drop");
    });

    await useAppStore.getState().installAvailableUpdate();
    expect(observedStages).toEqual(["downloading", "installing"]);
    expect(useAppStore.getState().updateStatus).toEqual({
      kind: "failed",
      message: "Simulated network drop",
      release: sampleRelease,
    });
  });
});

describe("OSC 9;4 progress parsing and pane zoom", () => {
  it("parses OSC 9;4 states and ignores OSC 9;9 CWD sequences", () => {
    expect(parseOsc94Payload("4;1;45")).toEqual({ kind: "normal", percent: 45 });
    expect(parseOsc94Payload("4;1;150")).toEqual({ kind: "normal", percent: 100 });
    expect(parseOsc94Payload("4;2")).toEqual({ kind: "error", percent: 100 });
    expect(parseOsc94Payload("4;3")).toEqual({ kind: "indeterminate", percent: null });
    expect(parseOsc94Payload("4;4;65")).toEqual({ kind: "paused", percent: 65 });
    expect(parseOsc94Payload("4;0")).toEqual({ kind: "hidden", percent: null });
    expect(parseOsc94Payload("9;C:\\Users\\alex")).toBeNull();

    expect(
      mostProminentProgress([
        { kind: "hidden", percent: null },
        { kind: "indeterminate", percent: null },
        { kind: "normal", percent: 80 },
        { kind: "paused", percent: 30 },
        { kind: "error", percent: 40 },
      ]),
    ).toEqual({ kind: "error", percent: 40 });
  });

  it("toggles pane zoom only on split tabs and cleans up on unzoom", () => {
    useAppStore.setState({
      activeWorkspaceId: "ws-1",
      focusedPaneId: "p1",
      zoomedPaneByTabId: {},
      workspaces: [
        {
          id: "ws-1",
          name: "Main",
          activeTabId: "tab-single",
          updatedAt: new Date().toISOString(),
          tabs: [
            {
              tabId: "tab-single",
              title: "Single",
              pinned: false,
              layout: { type: "terminal", paneId: "p1", profileId: "ps7" },
            },
            {
              tabId: "tab-split",
              title: "Split",
              pinned: false,
              layout: {
                type: "split",
                splitId: "s1",
                direction: "horizontal",
                ratio: 0.5,
                first: { type: "terminal", paneId: "p1", profileId: "ps7" },
                second: { type: "terminal", paneId: "p2", profileId: "ps7" },
              },
            },
          ],
        },
      ],
    });

    useAppStore.getState().togglePaneZoom("p1");
    expect(useAppStore.getState().zoomedPaneByTabId).toEqual({});

    useAppStore.setState((s) => ({
      workspaces: s.workspaces.map((w) => ({ ...w, activeTabId: "tab-split" })),
      focusedPaneId: "p2",
    }));

    useAppStore.getState().togglePaneZoom();
    expect(useAppStore.getState().zoomedPaneByTabId["tab-split"]).toBe("p2");

    useAppStore.getState().togglePaneZoom("p2");
    expect(useAppStore.getState().zoomedPaneByTabId["tab-split"]).toBeUndefined();
  });

  it("projects OSC 133 command blocks into rails, minimap ticks, and sticky headers", () => {
    expect(extractCommandFromLine("PS C:\\dev\\tcosmos> cargo test")).toBe("cargo test");
    expect(extractCommandFromLine("alex@mac ~/dev % npm run build")).toBe("npm run build");

    const snap = projectCommandBlocks(
      [
        {
          id: "b1",
          promptLine: 0,
          endLine: 3,
          exitCode: 0,
          isRunning: false,
          hasExecuted: true,
          commandText: "echo ok",
        },
        {
          id: "b2",
          promptLine: 4,
          endLine: 18,
          exitCode: 1,
          isRunning: false,
          hasExecuted: true,
          commandText: "npm test",
        },
      ],
      6,
      10,
      20,
    );

    expect(snap.ticks).toHaveLength(2);
    expect(snap.ticks[0].status).toBe("success");
    expect(snap.ticks[1].status).toBe("error");
    expect(snap.rails).toHaveLength(1);
    expect(snap.rails[0].id).toBe("b2");
    expect(snap.stickyBlock?.id).toBe("b2");
    expect(snap.stickyBlock?.commandText).toBe("npm test");
  });

  it("detects URLs, file:line paths, and inline hex/rgb color swatches", () => {
    const links = detectLineLinks("See https://example.com/docs, or src/App.tsx:42:10 and localhost:5173");
    expect(links.map((l) => l.target)).toEqual([
      "https://example.com/docs",
      "src/App.tsx",
      "http://localhost:5173",
    ]);
    expect(links[1].line).toBe(42);
    expect(links[1].col).toBe(10);
    expect(resolveWindowsFileTarget("src/App.tsx", "C:\\dev\\tcosmos")).toBe("C:\\dev\\tcosmos\\src\\App.tsx");
    expect(buildOpenHref(links[1], "C:\\dev\\tcosmos")).toBe("vscode://file/C:/dev/tcosmos/src/App.tsx:42:10");

    const colors = detectLineColors("accent #38BDF8 ok rgba(74, 222, 128, 0.8) hash deadbeef0123");
    expect(colors).toHaveLength(2);
    expect(colors[0].r).toBe(0x38);
    expect(colors[0].g).toBe(0xbd);
    expect(colors[0].b).toBe(0xf8);
    expect(colors[1].r).toBe(74);
    expect(colors[1].g).toBe(222);
    expect(colors[1].b).toBe(128);
  });

  it("extracts listening ports and toggles broadcast input across split panes", () => {
    expect(extractListeningPorts("Local: http://localhost:5173/ and Listening on port 8080")).toEqual([
      5173, 8080,
    ]);

    const sendSpy = vi.spyOn(ipc, "sessionsInput").mockResolvedValue();
    useAppStore.setState({
      activeWorkspaceId: "ws-1",
      broadcastPaneIdsByTabId: {},
      panes: {
        p1: {
          paneId: "p1",
          sessionId: "s1",
          profileId: "ps7",
          profileName: "PS7",
          shell: "powerShell7",
          executable: "pwsh.exe",
          pid: 1,
          state: "running",
          envMode: "inherit",
          cwd: null,
          jobCleanup: "notApplicable",
          exitCode: null,
          warnings: [],
          failureReport: null,
          unreadActivity: false,
          dynamicTitle: null,
          theme: null,
        },
        p2: {
          paneId: "p2",
          sessionId: "s2",
          profileId: "ps7",
          profileName: "PS7",
          shell: "powerShell7",
          executable: "pwsh.exe",
          pid: 2,
          state: "running",
          envMode: "inherit",
          cwd: null,
          jobCleanup: "notApplicable",
          exitCode: null,
          warnings: [],
          failureReport: null,
          unreadActivity: false,
          dynamicTitle: null,
          theme: null,
        },
      },
      workspaces: [
        {
          id: "ws-1",
          name: "Main",
          activeTabId: "tab-split",
          updatedAt: new Date().toISOString(),
          tabs: [
            {
              tabId: "tab-split",
              title: "Split",
              pinned: false,
              layout: {
                type: "split",
                splitId: "s1",
                direction: "horizontal",
                ratio: 0.5,
                first: { type: "terminal", paneId: "p1", profileId: "ps7" },
                second: { type: "terminal", paneId: "p2", profileId: "ps7" },
              },
            },
          ],
        },
      ],
    });

    useAppStore.getState().toggleTabBroadcast();
    expect(useAppStore.getState().broadcastPaneIdsByTabId["tab-split"]).toEqual(["p1", "p2"]);

    useAppStore.getState().sendPaneInputBytes("p1", new Uint8Array([97]));
    expect(sendSpy).toHaveBeenCalledTimes(2);
    expect(sendSpy).toHaveBeenCalledWith("s1", new Uint8Array([97]));
    expect(sendSpy).toHaveBeenCalledWith("s2", new Uint8Array([97]));

    useAppStore.getState().togglePaneBroadcast("p2");
    expect(useAppStore.getState().broadcastPaneIdsByTabId["tab-split"]).toBeUndefined();
  });

  it("parses OSC 1337 inline images safely", () => {
    const tinyPng =
      "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==";
    const parsed = parseOsc1337InlineImage(`File=name=dot.png;inline=1:${tinyPng}`);
    expect(parsed).toEqual({
      dataUrl: `data:image/png;base64,${tinyPng}`,
      name: "dot.png",
    });
    expect(parseOsc1337InlineImage(`File=inline=0:${tinyPng}`)).toBeNull();
  });

  it("jumps directly to a target workspace, tab, and pane via focusPaneLocation", async () => {
    vi.spyOn(ipc, "workspacesSave").mockResolvedValue();
    useAppStore.setState({
      activeWorkspaceId: "ws-1",
      focusedPaneId: "p1",
      modal: { kind: "expose" },
      workspaces: [
        {
          id: "ws-1",
          name: "One",
          activeTabId: "t1",
          updatedAt: new Date().toISOString(),
          tabs: [
            {
              tabId: "t1",
              title: "T1",
              pinned: false,
              layout: { type: "terminal", paneId: "p1", profileId: "ps7" },
            },
          ],
        },
        {
          id: "ws-2",
          name: "Two",
          activeTabId: "t2",
          updatedAt: new Date().toISOString(),
          tabs: [
            {
              tabId: "t2",
              title: "T2",
              pinned: false,
              layout: { type: "terminal", paneId: "p2", profileId: "ps7" },
            },
          ],
        },
      ],
    });

    await useAppStore.getState().focusPaneLocation("ws-2", "t2", "p2");
    expect(useAppStore.getState().activeWorkspaceId).toBe("ws-2");
    expect(useAppStore.getState().focusedPaneId).toBe("p2");
    expect(useAppStore.getState().modal).toEqual({ kind: "none" });
  });

  it("updates ambientEffect and ambientEffectIntensity in settings", async () => {
    vi.spyOn(ipc, "settingsSave").mockResolvedValue();
    await useAppStore.getState().updateSettings({
      ambientEffect: "snowfall",
      ambientEffectIntensity: 0.75,
    });
    expect(useAppStore.getState().settings.ambientEffect).toBe("snowfall");
    expect(useAppStore.getState().settings.ambientEffectIntensity).toBe(0.75);
  });

  it("piles up bottom snowdrift during inactivity and melts on typing or running commands", () => {
    let accum = 0;
    for (let i = 0; i < 200; i++) {
      accum = stepSnowAccumulation(accum, 0, false, 0.1);
    }
    expect(accum).toBe(1);

    const afterTyping = stepSnowAccumulation(accum, 0.4, false, 0.2);
    expect(afterTyping).toBeLessThan(1);
    expect(afterTyping).toBeGreaterThan(0.8);

    const afterRunning = stepSnowAccumulation(afterTyping, 0, true, 0.2);
    expect(afterRunning).toBeLessThan(afterTyping);
  });
});

describe("tab sleep and wake lifecycle", () => {
  beforeEach(() => {
    vi.restoreAllMocks();
    vi.spyOn(ipc, "workspacesSave").mockResolvedValue();
    vi.spyOn(ipc, "sessionsClose").mockResolvedValue();
  });

  it("auto-sleeps only idle unfocused tabs past timeout while sparing active and busy tabs", async () => {
    const now = 1_000_000_000;
    const stale = now - 20 * 60_000;
    const recent = now - 2 * 60_000;

    useAppStore.setState({
      activeWorkspaceId: "ws-1",
      focusedPaneId: "p-active",
      settings: {
        ...useAppStore.getState().settings,
        tabSleepTimeoutMinutes: 15,
      },
      workspaces: [
        {
          id: "ws-1",
          name: "Main",
          activeTabId: "t-active",
          updatedAt: new Date(now).toISOString(),
          tabs: [
            {
              tabId: "t-active",
              title: "Active",
              pinned: false,
              layout: { type: "terminal", paneId: "p-active", profileId: "ps7" },
            },
            {
              tabId: "t-idle-stale",
              title: "Idle Stale",
              pinned: false,
              layout: { type: "terminal", paneId: "p-idle-stale", profileId: "ps7" },
            },
            {
              tabId: "t-idle-recent",
              title: "Idle Recent",
              pinned: false,
              layout: { type: "terminal", paneId: "p-idle-recent", profileId: "ps7" },
            },
            {
              tabId: "t-busy-cmd",
              title: "Busy Command",
              pinned: false,
              layout: { type: "terminal", paneId: "p-busy-cmd", profileId: "ps7" },
            },
            {
              tabId: "t-busy-port",
              title: "Busy Server",
              pinned: false,
              layout: { type: "terminal", paneId: "p-busy-port", profileId: "ps7" },
            },
          ],
        },
      ],
      tabLastActiveAt: {
        "t-active": stale,
        "t-idle-stale": stale,
        "t-idle-recent": recent,
        "t-busy-cmd": stale,
        "t-busy-port": stale,
      },
      panes: {
        "p-active": makePaneRuntime("p-active", "s-active"),
        "p-idle-stale": {
          ...makePaneRuntime("p-idle-stale", "s-idle-stale"),
          cwd: {
            directory: { kind: "windowsPath", path: "C:\\src\\project-a" },
            source: "osc7",
            confidence: "confirmed",
            updatedAt: new Date(now).toISOString(),
          },
        },
        "p-idle-recent": makePaneRuntime("p-idle-recent", "s-idle-recent"),
        "p-busy-cmd": {
          ...makePaneRuntime("p-busy-cmd", "s-busy-cmd"),
          commandRunning: true,
        },
        "p-busy-port": {
          ...makePaneRuntime("p-busy-port", "s-busy-port"),
          listeningPorts: [3000],
        },
      },
    });

    await useAppStore.getState().sleepIdleTabsIfNeeded(now);

    const state = useAppStore.getState();
    expect(ipc.sessionsClose).toHaveBeenCalledTimes(1);
    expect(ipc.sessionsClose).toHaveBeenCalledWith("s-idle-stale", "graceful");

    expect(state.panes["p-idle-stale"].isSleeping).toBe(true);
    expect(state.panes["p-idle-stale"].sessionId).toBeNull();
    // Live CWD preserved into layout before sleeping
    const sleptTab = state.workspaces[0].tabs.find((t) => t.tabId === "t-idle-stale")!;
    expect(sleptTab.layout.type === "terminal" && sleptTab.layout.cwd).toBe("C:\\src\\project-a");

    // Active, recent, and busy tabs stay awake
    expect(state.panes["p-active"].isSleeping).toBeFalsy();
    expect(state.panes["p-idle-recent"].isSleeping).toBeFalsy();
    expect(state.panes["p-busy-cmd"].isSleeping).toBeFalsy();
    expect(state.panes["p-busy-port"].isSleeping).toBeFalsy();

    // Selecting a sleeping tab wakes it immediately
    state.selectTab("t-idle-stale");
    expect(useAppStore.getState().panes["p-idle-stale"].isSleeping).toBe(false);
  });
});

function makePaneRuntime(paneId: string, sessionId: string) {
  return {
    paneId,
    sessionId,
    profileId: "ps7",
    profileName: "PowerShell",
    shell: "powerShell7" as const,
    executable: "pwsh.exe",
    pid: 1234,
    state: "running" as const,
    envMode: "inherit" as const,
    cwd: null,
    jobCleanup: "notApplicable" as const,
    exitCode: null,
    warnings: [],
    failureReport: null,
    unreadActivity: false,
    dynamicTitle: null,
    theme: null,
    isSleeping: false,
  };
}
