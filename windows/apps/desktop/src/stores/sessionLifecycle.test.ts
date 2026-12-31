import { beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("../features/terminal/terminalRegistry", () => ({
  getThemePreset: (id: string) => ({ id, label: id, swatchAccent: "#38bdf8" }),
  terminalRegistry: {
    setProgressHandler: vi.fn(),
    setCwdResolver: vi.fn(),
    setInputHandler: vi.fn(),
    setPortsHandler: vi.fn(),
    applySettings: vi.fn(),
    bindSession: vi.fn(),
    dispose: vi.fn(),
    fit: vi.fn(() => ({ cols: 80, rows: 24 })),
    focus: vi.fn(),
    writeOutput: vi.fn(),
    writeLocalNotice: vi.fn(),
  },
}));

import { ipc } from "../bridge/ipc";
import type { CreateSessionOutcome, LayoutNode, SessionEvent, WorkspaceTab } from "../bridge/types";
import { useAppStore, type PaneRuntime } from "./appStore";

const leaf = (paneId: string, textColor?: string): LayoutNode => ({
  type: "terminal",
  paneId,
  profileId: "ps7",
  textColor,
});

const split = (first: LayoutNode, second: LayoutNode): LayoutNode => ({
  type: "split",
  splitId: "split-1",
  direction: "horizontal",
  ratio: 0.5,
  first,
  second,
});

const tab = (tabId: string, layout: LayoutNode): WorkspaceTab => ({
  tabId,
  title: tabId,
  pinned: false,
  layout,
});

function runtime(paneId: string, patch: Partial<PaneRuntime> = {}): PaneRuntime {
  return {
    paneId,
    sessionId: `s-${paneId}`,
    profileId: "ps7",
    profileName: "PowerShell",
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
    ...patch,
  };
}

function setTabs(tabs: WorkspaceTab[], activeTabId: string, panes: PaneRuntime[], focused: string) {
  useAppStore.setState({
    initialized: true,
    bootstrapError: null,
    activeWorkspaceId: "ws-1",
    focusedPaneId: focused,
    modal: { kind: "none" },
    zoomedPaneByTabId: {},
    broadcastPaneIdsByTabId: {},
    tabLastActiveAt: {},
    panes: Object.fromEntries(panes.map((p) => [p.paneId, p])),
    workspaces: [
      { id: "ws-1", name: "One", tabs, activeTabId, updatedAt: "2026-01-01T00:00:00Z" },
    ],
  });
}

const store = () => useAppStore.getState();
const activeWorkspace = () => store().workspaces.find((w) => w.id === store().activeWorkspaceId)!;

function started(sessionId: string): CreateSessionOutcome {
  return {
    status: "started",
    session: { ...runtime("x"), sessionId, state: "running" },
  } as unknown as CreateSessionOutcome;
}

/** Captures launches so a test decides when each one finishes. */
function captureLaunches() {
  const launches: {
    emit: (ev: SessionEvent) => void;
    finish: (outcome: CreateSessionOutcome) => void;
    fail: (err: Error) => void;
  }[] = [];
  vi.spyOn(ipc, "sessionsCreate").mockImplementation(
    (_req, emit) =>
      new Promise((finish, fail) => {
        launches.push({ emit, finish, fail });
      }),
  );
  return launches;
}

const exited = (sessionId: string) =>
  ({ event: "processExited", sessionId, status: { exitCode: 0 } }) as unknown as SessionEvent;

beforeEach(() => {
  vi.restoreAllMocks();
  vi.spyOn(console, "warn").mockImplementation(() => {});
  vi.spyOn(console, "error").mockImplementation(() => {});
  vi.spyOn(ipc, "workspacesSave").mockResolvedValue();
  vi.spyOn(ipc, "historyCleanupPane").mockResolvedValue();
  vi.spyOn(ipc, "sessionsClose").mockResolvedValue();
});

describe("closing tabs and panes", () => {
  it("closes the tab once when its last pane is closed", async () => {
    setTabs([tab("t1", leaf("p1")), tab("t2", leaf("p2"))], "t1", [runtime("p1"), runtime("p2")], "p1");
    const open = new Set(["s-p1", "s-p2"]);
    vi.spyOn(ipc, "sessionsClose").mockImplementation(async (id) => {
      if (!open.delete(id)) throw new Error("session not found");
    });

    await store().closeSpecificPane("p1");

    expect(ipc.sessionsClose).toHaveBeenCalledTimes(1);
    expect(activeWorkspace().tabs.map((t) => t.tabId)).toEqual(["t2"]);
    expect(store().panes.p1).toBeUndefined();
  });

  it("removes the tab even when its session is already gone", async () => {
    setTabs([tab("t1", leaf("p1"))], "t1", [runtime("p1")], "p1");
    vi.spyOn(ipc, "sessionsClose").mockRejectedValue(new Error("session not found"));

    await store().closeTab("t1");

    expect(activeWorkspace().tabs).toEqual([]);
    expect(store().focusedPaneId).toBeNull();
  });

  it("keeps focus when a background tab is closed", async () => {
    setTabs(
      [tab("t1", split(leaf("p1"), leaf("p2"))), tab("t2", leaf("p3"))],
      "t1",
      [runtime("p1"), runtime("p2"), runtime("p3")],
      "p2",
    );
    await store().closeTab("t2");
    expect(store().focusedPaneId).toBe("p2");
  });

  it("keeps a tab that was opened while another one was closing", async () => {
    setTabs([tab("t1", leaf("p1")), tab("t2", leaf("p2"))], "t2", [runtime("p1"), runtime("p2")], "p2");
    let finishClose = () => {};
    vi.spyOn(ipc, "sessionsClose").mockImplementation(
      () => new Promise<void>((resolve) => (finishClose = resolve)),
    );

    const closing = store().closeTab("t1");
    await store().openNewTab("ps7");
    finishClose();
    await closing;

    expect(activeWorkspace().tabs).toHaveLength(2);
    expect(activeWorkspace().tabs[0].tabId).toBe("t2");
  });

  it("wakes the neighbour that becomes active", async () => {
    setTabs(
      [tab("t1", leaf("p1")), tab("t2", leaf("p2"))],
      "t2",
      [runtime("p1", { isSleeping: true, unreadActivity: true, sessionId: null }), runtime("p2")],
      "p2",
    );
    await store().closeTab("t2");
    expect(activeWorkspace().activeTabId).toBe("t1");
    expect(store().panes.p1).toMatchObject({ isSleeping: false, unreadActivity: false });
  });

  it("deletes a workspace together with its panes and shows the next one", async () => {
    setTabs([tab("t1", leaf("p1"))], "t1", [runtime("p1"), runtime("p2", { isSleeping: true })], "p1");
    useAppStore.setState((s) => ({
      workspaces: [
        ...s.workspaces,
        { ...s.workspaces[0], id: "ws-2", tabs: [tab("t2", leaf("p2"))], activeTabId: "t2" },
      ],
    }));

    await store().deleteWorkspace("ws-1");

    expect(store().activeWorkspaceId).toBe("ws-2");
    expect(store().focusedPaneId).toBe("p2");
    expect(store().panes.p1).toBeUndefined();
    expect(store().panes.p2.isSleeping).toBe(false);
  });
});

describe("tab focus", () => {
  it("returns to the pane that was last focused in a split tab", () => {
    setTabs(
      [tab("t1", split(leaf("p1"), leaf("p2"))), tab("t2", leaf("p3"))],
      "t1",
      [runtime("p1"), runtime("p2"), runtime("p3")],
      "p1",
    );
    store().focusPane("p2");
    store().selectTab("t2");
    store().selectTab("t1");
    expect(store().focusedPaneId).toBe("p2");
  });

  it("cycles through tabs in both directions", () => {
    setTabs([tab("t1", leaf("p1")), tab("t2", leaf("p2"))], "t2", [runtime("p1"), runtime("p2")], "p2");
    store().cycleTab(1);
    expect(activeWorkspace().activeTabId).toBe("t1");
    store().cycleTab(-1);
    expect(activeWorkspace().activeTabId).toBe("t2");
  });
});

describe("session launches", () => {
  it("ignores events from a session that was replaced by a restart", async () => {
    setTabs([tab("t1", leaf("p1", "#FBBF24"))], "t1", [runtime("p1", { sessionId: null })], "p1");
    const launches = captureLaunches();

    const first = store().startPaneSession("p1");
    launches[0].finish(started("s-old"));
    await first;
    const second = store().startPaneSession("p1");
    await vi.waitFor(() => expect(launches).toHaveLength(2));
    launches[1].finish(started("s-new"));
    await second;

    launches[0].emit(exited("s-old"));
    expect(store().panes.p1).toMatchObject({
      sessionId: "s-new",
      state: "running",
      textColor: "#FBBF24",
    });

    launches[1].emit(exited("s-new"));
    expect(store().panes.p1.state).toBe("exited");
  });

  it("leaves a slept pane able to wake when its old session reports its exit", async () => {
    setTabs([tab("t1", leaf("p1"))], "t1", [runtime("p1", { sessionId: null })], "p1");
    const launches = captureLaunches();
    const launch = store().startPaneSession("p1");
    launches[0].finish(started("s-1"));
    await launch;

    await store().sleepTab("t1");
    launches[0].emit(exited("s-1"));

    expect(store().panes.p1).toMatchObject({ state: "created", isSleeping: true });
  });

  it("ends a session that finishes launching after its pane was closed", async () => {
    setTabs([tab("t1", leaf("p1"))], "t1", [runtime("p1", { sessionId: null })], "p1");
    const launches = captureLaunches();

    const launch = store().startPaneSession("p1");
    await store().closeTab("t1");
    launches[0].finish(started("s-late"));
    await launch;

    expect(ipc.sessionsClose).toHaveBeenCalledWith("s-late", "force");
    expect(store().panes.p1).toBeUndefined();
  });

  it("marks the pane as failed when the launch call itself fails", async () => {
    setTabs([tab("t1", leaf("p1"))], "t1", [runtime("p1", { sessionId: null })], "p1");
    const launches = captureLaunches();
    const launch = store().startPaneSession("p1");
    launches[0].fail(new Error("no such profile"));
    await launch;
    expect(store().panes.p1.state).toBe("failed");
  });
});

describe("input", () => {
  it("splits large pastes and keeps later input behind them", async () => {
    setTabs([tab("t1", leaf("p1"))], "t1", [runtime("p1")], "p1");
    const received: number[] = [];
    vi.spyOn(ipc, "sessionsInput").mockImplementation(async (_id, data) => {
      expect(data.length).toBeLessThanOrEqual(256 * 1024);
      received.push(...data);
    });

    const paste = Uint8Array.from({ length: 300_000 }, (_, i) => i % 251);
    store().sendPaneInputBytes("p1", paste);
    store().sendPaneInputBytes("p1", new Uint8Array([255]));

    await vi.waitFor(() => expect(received).toHaveLength(300_001));
    expect(received.at(-1)).toBe(255);
    expect(received.slice(0, 300_000).every((b, i) => b === i % 251)).toBe(true);
  });
});

describe("loading saved state", () => {
  it("does not overwrite saved files that could not be loaded, and can retry", async () => {
    useAppStore.setState({ initialized: false, bootstrapError: null, workspaces: [], panes: {} });
    vi.spyOn(ipc, "settingsSave").mockResolvedValue();
    const load = vi
      .spyOn(ipc, "workspacesLoad")
      .mockRejectedValue(new Error("unsupported schema version 9"));

    await store().bootstrap();
    await store().persistWorkspaces();
    await store().updateSettings({ fontSize: 14 });

    expect(store().bootstrapError).toContain("unsupported schema version 9");
    expect(ipc.workspacesSave).not.toHaveBeenCalled();
    expect(ipc.settingsSave).not.toHaveBeenCalled();

    load.mockRestore();
    await store().bootstrap();
    expect(store()).toMatchObject({ initialized: true, bootstrapError: null });
  });
});
