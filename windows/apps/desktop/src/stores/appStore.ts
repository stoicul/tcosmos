import { create } from "zustand";
import { ipc } from "../bridge/ipc";
import type {
  AppSettings,
  CreateSessionOutcome,
  CwdState,
  EnvironmentBaseMode,
  JobCleanupCapability,
  LaunchFailureReport,
  PlatformCapabilities,
  Profile,
  RecoveryMode,
  SessionEvent,
  SessionState,
  ShellKind,
  SplitDirection,
  SubprocessInfo,
  UpdateStatus,
  Workspace,
  WorkspacesDocument,
  WorkspaceTab,
} from "../bridge/types";
import {
  cloneLayoutWithFreshIds,
  closePane,
  collectPaneIds,
  collectTerminalLeaves,
  createTerminalLeaf,
  findPaneLeaf,
  makePaneId,
  splitPane,
  updatePaneCwd,
  updatePaneProfile,
  updatePaneTextColor,
  updatePaneTheme,
  updateSplitRatio,
} from "../features/workspaces/layoutTree";
import type { TerminalProgressState } from "../features/terminal/oscProgress";
import { getThemePreset, terminalRegistry } from "../features/terminal/terminalRegistry";

export function folderNameFromPath(rawPath?: string | null): string | null {
  if (!rawPath) return null;
  const trimmed = rawPath.trim();
  if (!trimmed) return null;
  if (trimmed === "/" || /^[A-Za-z]:\\?$/.test(trimmed)) return trimmed;
  const normalized = trimmed.replace(/[\\/]+$/, "");
  const parts = normalized.split(/[\\/]/).filter(Boolean);
  return parts.length > 0 ? parts[parts.length - 1] : trimmed;
}

export type ActiveModal =
  | { kind: "none" }
  | { kind: "commandPalette" }
  | { kind: "expose" }
  | { kind: "envInspector"; initialMode?: EnvironmentBaseMode; initialTab?: "vars" | "path" | "compare"; profileId?: string }
  | { kind: "doctor" }
  | { kind: "profileEditor"; profileId?: string | null }
  | { kind: "settings" };

export interface PaneRuntime {
  paneId: string;
  sessionId: string | null;
  profileId: string;
  profileName: string;
  shell: ShellKind;
  executable: string;
  pid: number | null;
  state: SessionState;
  envMode: EnvironmentBaseMode;
  cwd: CwdState | null;
  jobCleanup: JobCleanupCapability;
  exitCode: number | null;
  warnings: string[];
  failureReport: LaunchFailureReport | null;
  unreadActivity: boolean;
  dynamicTitle: string | null;
  theme: string | null;
  textColor?: string | null;
  commandRunning?: boolean;
  commandStartedAt?: number | null;
  lastCommandExitCode?: number | null;
  lastCommandDurationMs?: number | null;
  progress?: TerminalProgressState | null;
  listeningPorts?: number[];
  subprocesses?: SubprocessInfo[];
  isSleeping?: boolean;
}

interface AppStoreState {
  initialized: boolean;
  bootstrapError: string | null;
  capabilities: PlatformCapabilities | null;
  profiles: Profile[];
  defaultProfileId: string | null;
  settings: AppSettings;
  workspaces: Workspace[];
  activeWorkspaceId: string;
  focusedPaneId: string | null;
  panes: Record<string, PaneRuntime>;
  tabLastActiveAt: Record<string, number>;
  zoomedPaneByTabId: Record<string, string>;
  broadcastPaneIdsByTabId: Record<string, string[]>;
  focusMode: boolean;
  modal: ActiveModal;
  firstRunHintDismissed: boolean;
  appVersion: string;
  updateStatus: UpdateStatus;

  bootstrap: () => Promise<void>;
  checkForUpdates: (manual?: boolean) => Promise<void>;
  installAvailableUpdate: () => Promise<void>;
  refreshProfiles: () => Promise<void>;
  saveProfile: (profile: Profile, setAsDefault?: boolean) => Promise<void>;
  deleteProfile: (profileId: string) => Promise<void>;
  updateSettings: (patch: Partial<AppSettings>) => Promise<void>;
  setFontSize: (size: number) => void;

  createWorkspace: (name: string, defaultCwd?: string | null) => Promise<void>;
  switchWorkspace: (workspaceId: string) => Promise<void>;
  focusPaneLocation: (workspaceId: string, tabId: string, paneId: string) => Promise<void>;
  deleteWorkspace: (workspaceId: string) => Promise<void>;

  openNewTab: (profileId?: string, cwd?: string | null, theme?: string | null) => Promise<void>;
  duplicateTab: (tabId?: string) => Promise<void>;
  selectTab: (tabId: string) => void;
  cycleTab: (offset: 1 | -1) => void;
  closeTab: (tabId: string, force?: boolean) => Promise<void>;
  closeOtherTabs: (keepTabId: string) => Promise<void>;
  reorderTabs: (fromIndex: number, toIndex: number) => void;
  togglePinTab: (tabId: string) => void;
  sleepTab: (tabId: string, workspaceId?: string) => Promise<void>;
  wakeTab: (tabId: string, workspaceId?: string) => void;
  wakeTabForPane: (paneId: string) => void;
  sleepInactiveTabs: () => Promise<void>;
  sleepIdleTabsIfNeeded: (nowMs?: number) => Promise<void>;
  renameTab: (tabId: string, title: string) => void;
  setTabColor: (tabId: string, color: string | null) => void;
  setTabTheme: (tabId: string, theme: string | null) => void;

  splitActivePane: (direction: SplitDirection, profileId?: string, theme?: string | null) => Promise<void>;
  splitSpecificPane: (paneId: string, direction: SplitDirection, profileId?: string, theme?: string | null) => Promise<void>;
  closeSpecificPane: (paneId: string, force?: boolean) => Promise<void>;
  resizeSplit: (splitId: string, ratio: number) => void;
  focusPane: (paneId: string) => void;
  setPaneTheme: (paneId: string, theme: string | null) => void;
  setPaneTextColor: (paneId: string, textColor: string | null) => void;
  setPaneProgress: (paneId: string, progress: TerminalProgressState | null) => void;
  addPaneListeningPorts: (paneId: string, ports: number[]) => void;
  togglePaneZoom: (paneId?: string) => void;
  clearPaneZoom: (tabId?: string) => void;
  toggleTabBroadcast: () => void;
  togglePaneBroadcast: (paneId: string) => void;
  sendPaneInputBytes: (paneId: string, bytes: Uint8Array) => void;

  startPaneSession: (
    paneId: string,
    opts?: {
      profileId?: string;
      cwd?: string | null;
      envMode?: EnvironmentBaseMode | null;
      recoveryMode?: RecoveryMode | null;
      cols?: number;
      rows?: number;
    },
  ) => Promise<void>;
  retryPaneWithRecovery: (paneId: string, mode: RecoveryMode) => Promise<void>;

  setModal: (modal: ActiveModal) => void;
  toggleSidebar: () => void;
  toggleFocusMode: () => void;
  dismissFirstRunHint: () => void;
  persistWorkspaces: () => Promise<void>;
  syncLiveCwdsAndPersist: () => Promise<void>;
  syncSubprocesses: () => Promise<void>;
}

export const DEFAULT_SETTINGS: AppSettings = {
  schemaVersion: 1,
  theme: "midnight-slate",
  fontFamily: "'Cascadia Code', 'JetBrains Mono', Consolas, monospace",
  fontSize: 11,
  lineHeight: 1.25,
  scrollbackLines: 10000,
  rendererMode: "auto",
  copyOnSelect: false,
  confirmMultilinePaste: true,
  restoreWorkspaceOnStart: true,
  showSidebar: false,
  showShellSyntaxHints: false,
  defaultClosePolicy: "confirmIfActive",
  appOpacity: 1.0,
  terminalOpacity: 0.92,
  translucentChrome: true,
  backdropEffect: "none",
  ambientEffect: "none",
  ambientEffectIntensity: 0.55,
  shellIntegrationEnabled: true,
  separateTerminalHistory: true,
  tabSleepTimeoutMinutes: 15,
};

function makeTabId(): string {
  return `tab-${Math.random().toString(36).slice(2, 10)}`;
}

function makeWorkspaceId(): string {
  return `ws-${Math.random().toString(36).slice(2, 10)}`;
}

/** Stays below the backend's 256 KiB limit for a single input write. */
const INPUT_CHUNK_BYTES = 64 * 1024;

export const MIN_FONT_SIZE = 10;
export const MAX_FONT_SIZE = 28;

/**
 * Identifies the current launch of each pane. A pane gets a new epoch when its session is
 * (re)started and loses it when it is slept or closed, so events and launches that belong to
 * an earlier session can be told apart and ignored.
 */
const paneEpochs = new Map<string, number>();
let epochCounter = 0;

/** Pane that last had focus in each tab, so returning to a split tab restores it. */
const lastFocusedPaneByTab = new Map<string, string>();

/** Pending multi-part writes per session; later input queues behind them to keep its order. */
const inputQueues = new Map<string, Promise<void>>();

let bootstrapInFlight: Promise<void> | null = null;
let subprocessSyncInFlight = false;

function errorMessage(err: unknown): string {
  return err instanceof Error ? err.message : String(err);
}

/** Closing is best effort: the session may already have ended on its own. */
async function closeSessionQuietly(sessionId: string, force: boolean): Promise<void> {
  try {
    await ipc.sessionsClose(sessionId, force ? "force" : "graceful");
  } catch (err) {
    console.warn("Session was not closed cleanly:", err);
  }
}

function cleanupPaneHistory(paneId: string): void {
  ipc.historyCleanupPane(paneId).catch(() => {});
}

/** Frees the terminals, sessions and history of panes that were removed from the layout. */
async function releasePanes(
  paneIds: string[],
  panes: Record<string, PaneRuntime>,
  force = false,
): Promise<void> {
  for (const pid of paneIds) {
    paneEpochs.delete(pid);
    terminalRegistry.dispose(pid);
  }
  await Promise.all(
    paneIds.map(async (pid) => {
      const sessionId = panes[pid]?.sessionId;
      if (sessionId) await closeSessionQuietly(sessionId, force);
      cleanupPaneHistory(pid);
    }),
  );
}

function sendSessionInput(sessionId: string, bytes: Uint8Array): void {
  const pending = inputQueues.get(sessionId);
  if (!pending && bytes.length <= INPUT_CHUNK_BYTES) {
    ipc.sessionsInput(sessionId, bytes).catch(() => {});
    return;
  }
  const next = (pending ?? Promise.resolve())
    .then(async () => {
      for (let i = 0; i < bytes.length; i += INPUT_CHUNK_BYTES) {
        await ipc.sessionsInput(sessionId, bytes.subarray(i, i + INPUT_CHUNK_BYTES));
      }
    })
    .catch(() => {})
    .then(() => {
      if (inputQueues.get(sessionId) === next) inputQueues.delete(sessionId);
    });
  inputQueues.set(sessionId, next);
}

function omitKeys<T>(record: Record<string, T>, keys: string[]): Record<string, T> {
  const next = { ...record };
  for (const key of keys) delete next[key];
  return next;
}

/** Marks panes as visited: awake and without an unread badge. */
function visitPanes(
  panes: Record<string, PaneRuntime>,
  paneIds: string[],
): Record<string, PaneRuntime> {
  const next = { ...panes };
  for (const pid of paneIds) {
    if (next[pid]) next[pid] = { ...next[pid], isSleeping: false, unreadActivity: false };
  }
  return next;
}

/** The pane that should get focus when a tab is shown. */
function preferredPaneId(tab: WorkspaceTab, zoomed: Record<string, string>): string | null {
  const ids = collectPaneIds(tab.layout);
  const candidates = [zoomed[tab.tabId], lastFocusedPaneByTab.get(tab.tabId)];
  return candidates.find((id): id is string => Boolean(id) && ids.includes(id!)) ?? ids[0] ?? null;
}

function isTypingOutsideTerminal(): boolean {
  if (typeof document === "undefined") return false;
  const el = document.activeElement;
  return Boolean(el?.matches("input, textarea, select") && !el.closest(".xterm"));
}

/** Gives the keyboard to the focused pane unless a dialog or another text field is in use. */
export function focusActiveTerminal(): void {
  setTimeout(() => {
    const { focusedPaneId, modal } = useAppStore.getState();
    if (!focusedPaneId || modal.kind !== "none") return;
    terminalRegistry.fit(focusedPaneId);
    if (!isTypingOutsideTerminal()) terminalRegistry.focus(focusedPaneId);
  }, 20);
}

export const useAppStore = create<AppStoreState>((set, get) => {
  terminalRegistry.setProgressHandler((paneId, progress) => {
    get().setPaneProgress(paneId, progress);
  });
  terminalRegistry.setCwdResolver((paneId) => {
    const cwd = get().panes[paneId]?.cwd;
    if (!cwd) return null;
    return cwd.directory.kind === "windowsPath" ? cwd.directory.path : cwd.directory.path;
  });
  terminalRegistry.setInputHandler((paneId, bytes) => {
    get().sendPaneInputBytes(paneId, bytes);
  });
  terminalRegistry.setPortsHandler((paneId, ports) => {
    get().addPaneListeningPorts(paneId, ports);
  });

  async function loadInitialState(): Promise<void> {
    const [caps, profRes, loadedSettings, loadedWs] = await Promise.all([
      ipc.capabilities(),
      ipc.profilesList(),
      ipc.settingsLoad(),
      ipc.workspacesLoad(),
    ]);

    const profiles = profRes.profiles;
    const defaultProfileId =
      profRes.defaultProfileId ??
      profiles.find((p) => p.available)?.id ??
      profiles[0]?.id ??
      null;

    let workspaces = loadedWs.workspaces;
    let activeWorkspaceId = loadedWs.activeWorkspaceId ?? workspaces[0]?.id ?? "";

    if (workspaces.length === 0) {
      const wsId = makeWorkspaceId();
      workspaces = [
        {
          id: wsId,
          name: "Default Workspace",
          defaultCwd: null,
          defaultProfileId,
          tabs: [],
          activeTabId: null,
          updatedAt: new Date().toISOString(),
        },
      ];
      activeWorkspaceId = wsId;
    }

    const mergedSettings: AppSettings = {
      ...DEFAULT_SETTINGS,
      ...loadedSettings,
    };

    // Hydrate runtime metadata entries for all restored panes across saved workspaces.
    // Non-active restored tabs start in sleeping state until visited.
    const hydratedPanes: Record<string, PaneRuntime> = {};
    const initialTabActivity: Record<string, number> = {};
    const bootNow = Date.now();
    if (mergedSettings.restoreWorkspaceOnStart) {
      for (const wsItem of workspaces) {
        const wsActiveTabId = wsItem.activeTabId ?? wsItem.tabs[0]?.tabId ?? null;
        for (const tab of wsItem.tabs) {
          initialTabActivity[tab.tabId] = bootNow;
          const isInitialActiveTab =
            wsItem.id === activeWorkspaceId && tab.tabId === wsActiveTabId;
          for (const leaf of collectTerminalLeaves(tab.layout)) {
            const prof = profiles.find((p) => p.id === leaf.profileId);
            hydratedPanes[leaf.paneId] = {
              paneId: leaf.paneId,
              sessionId: null,
              profileId: leaf.profileId,
              profileName: prof?.name ?? leaf.profileId,
              shell: prof?.shell ?? "custom",
              executable: prof?.discoveredPath ?? "",
              pid: null,
              state: "created",
              envMode: prof?.environment.base ?? "inherit",
              cwd: leaf.cwd
                ? {
                    directory: { kind: "windowsPath", path: leaf.cwd },
                    source: "launchDirectory",
                    confidence: "lastKnown",
                    updatedAt: new Date().toISOString(),
                  }
                : null,
              jobCleanup: "notApplicable",
              exitCode: null,
              warnings: [],
              failureReport: null,
              unreadActivity: false,
              dynamicTitle: null,
              theme: leaf.theme ?? null,
              textColor: leaf.textColor ?? null,
              isSleeping: !isInitialActiveTab,
            };
          }
        }
      }
    }

    set({
      initialized: true,
      bootstrapError: null,
      capabilities: caps,
      profiles,
      defaultProfileId,
      settings: mergedSettings,
      workspaces,
      activeWorkspaceId,
      panes: hydratedPanes,
      tabLastActiveAt: initialTabActivity,
    });

    ipc
      .windowSetAppearance(mergedSettings.appOpacity, mergedSettings.backdropEffect)
      .catch(() => {});

    const activeWs = workspaces.find((w) => w.id === activeWorkspaceId) ?? workspaces[0];
    if (activeWs && activeWs.tabs.length > 0 && mergedSettings.restoreWorkspaceOnStart) {
      const firstTab =
        activeWs.tabs.find((t) => t.tabId === activeWs.activeTabId) ?? activeWs.tabs[0];
      const paneIds = collectPaneIds(firstTab.layout);
      if (paneIds[0]) {
        set({ focusedPaneId: paneIds[0] });
      }
    } else if (defaultProfileId) {
      if (activeWs && activeWs.tabs.length > 0 && !mergedSettings.restoreWorkspaceOnStart) {
        set((s) => ({
          workspaces: s.workspaces.map((w) =>
            w.id === activeWs.id ? { ...w, tabs: [], activeTabId: null } : w,
          ),
        }));
      }
      await get().openNewTab(defaultProfileId);
    }
  }

  return {
  initialized: false,
  bootstrapError: null,
  capabilities: null,
  profiles: [],
  defaultProfileId: null,
  settings: DEFAULT_SETTINGS,
  workspaces: [],
  activeWorkspaceId: "",
  focusedPaneId: null,
  panes: {},
  tabLastActiveAt: {},
  zoomedPaneByTabId: {},
  broadcastPaneIdsByTabId: {},
  focusMode: false,
  modal: { kind: "none" },
  firstRunHintDismissed: false,
  appVersion: "0.1.1",
  updateStatus: { kind: "idle" },

  bootstrap() {
    if (get().initialized) return Promise.resolve();
    bootstrapInFlight ??= loadInitialState()
      .catch((err) => {
        console.error("Failed to load saved state:", err);
        set({ bootstrapError: errorMessage(err) });
      })
      .finally(() => {
        bootstrapInFlight = null;
      });
    return bootstrapInFlight;
  },
  async refreshProfiles() {
    const res = await ipc.profilesRefresh();
    set({
      profiles: res.profiles,
      defaultProfileId: res.defaultProfileId ?? get().defaultProfileId,
    });
  },

  async saveProfile(profile, setAsDefault) {
    const res = await ipc.profilesSave(profile, setAsDefault);
    set({
      profiles: res.profiles,
      defaultProfileId: res.defaultProfileId ?? get().defaultProfileId,
    });
  },

  async deleteProfile(profileId) {
    const res = await ipc.profilesDelete(profileId);
    set({
      profiles: res.profiles,
      defaultProfileId: res.defaultProfileId ?? get().defaultProfileId,
    });
  },

  async updateSettings(patch) {
    const prev = get().settings;
    const next = { ...prev, ...patch };
    set({ settings: next });
    terminalRegistry.applySettings(next);
    if (
      patch.appOpacity !== undefined ||
      patch.backdropEffect !== undefined
    ) {
      ipc.windowSetAppearance(next.appOpacity, next.backdropEffect).catch(() => {});
    }
    // Never replace a settings file that could not be loaded.
    if (!get().initialized) return;
    try {
      await ipc.settingsSave(next);
    } catch (err) {
      console.error("Failed to save settings:", err);
    }
  },

  setFontSize(size) {
    const fontSize = Math.min(MAX_FONT_SIZE, Math.max(MIN_FONT_SIZE, size));
    if (fontSize !== get().settings.fontSize) void get().updateSettings({ fontSize });
  },

  async createWorkspace(name, defaultCwd) {
    const wsId = makeWorkspaceId();
    const ws: Workspace = {
      id: wsId,
      name: name.trim() || "Workspace",
      defaultCwd: defaultCwd ?? null,
      defaultProfileId: get().defaultProfileId,
      tabs: [],
      activeTabId: null,
      updatedAt: new Date().toISOString(),
    };
    set((s) => ({
      workspaces: [...s.workspaces, ws],
      activeWorkspaceId: wsId,
    }));
    await get().openNewTab(ws.defaultProfileId ?? undefined, ws.defaultCwd);
    await get().persistWorkspaces();
  },

  async focusPaneLocation(workspaceId, tabId, paneId) {
    const targetWs = get().workspaces.find((w) => w.id === workspaceId);
    const targetTab = targetWs?.tabs.find((t) => t.tabId === tabId);
    if (!targetWs || !targetTab) return;

    if (get().activeWorkspaceId !== workspaceId) {
      set({ activeWorkspaceId: workspaceId });
    }
    get().selectTab(tabId);
    const paneIds = collectPaneIds(targetTab.layout);
    const resolvedPane = paneIds.includes(paneId) ? paneId : paneIds[0] ?? null;
    if (resolvedPane) {
      get().focusPane(resolvedPane);
    }
    set({ modal: { kind: "none" } });
    await get().persistWorkspaces();
  },

  async switchWorkspace(workspaceId) {
    const target = get().workspaces.find((w) => w.id === workspaceId);
    if (!target) return;
    set({ activeWorkspaceId: workspaceId });
    if (target.tabs.length === 0) {
      await get().openNewTab(target.defaultProfileId ?? undefined, target.defaultCwd);
    } else {
      const tab = target.tabs.find((t) => t.tabId === target.activeTabId) ?? target.tabs[0];
      get().selectTab(tab.tabId);
    }
    await get().persistWorkspaces();
  },

  async deleteWorkspace(workspaceId) {
    const state = get();
    const ws = state.workspaces.find((w) => w.id === workspaceId);
    if (!ws || state.workspaces.length <= 1) return;

    const tabIds = ws.tabs.map((t) => t.tabId);
    const paneIds = ws.tabs.flatMap((t) => collectPaneIds(t.layout));
    set((s) => ({
      workspaces: s.workspaces.filter((w) => w.id !== workspaceId),
      panes: omitKeys(s.panes, paneIds),
      zoomedPaneByTabId: omitKeys(s.zoomedPaneByTabId, tabIds),
      broadcastPaneIdsByTabId: omitKeys(s.broadcastPaneIdsByTabId, tabIds),
      tabLastActiveAt: omitKeys(s.tabLastActiveAt, tabIds),
    }));
    tabIds.forEach((id) => lastFocusedPaneByTab.delete(id));

    if (state.activeWorkspaceId === workspaceId) {
      set({ focusedPaneId: null });
      await get().switchWorkspace(get().workspaces[0].id);
    } else {
      void get().persistWorkspaces();
    }
    await releasePanes(paneIds, state.panes);
  },

  async openNewTab(profileIdArg, cwdArg, themeArg) {
    const state = get();
    const profileId =
      profileIdArg ??
      state.defaultProfileId ??
      state.profiles.find((p) => p.available)?.id ??
      state.profiles[0]?.id;
    if (!profileId) return;

    const profile = state.profiles.find((p) => p.id === profileId);
    const ws = state.workspaces.find((w) => w.id === state.activeWorkspaceId);
    if (!ws) return;

    // Inherit focused pane's CWD if compatible and no explicit cwd requested (Section 9).
    let inheritedCwd = cwdArg ?? ws.defaultCwd ?? null;
    if (!inheritedCwd && state.focusedPaneId) {
      const curPane = state.panes[state.focusedPaneId];
      if (curPane?.cwd?.directory.kind === "windowsPath") {
        inheritedCwd = curPane.cwd.directory.path;
      }
    }

    const effectiveTheme =
      themeArg ??
      (profile?.appearance.theme && profile.appearance.theme !== "default"
        ? profile.appearance.theme
        : null);
    const themeSwatch = effectiveTheme ? getThemePreset(effectiveTheme).swatchAccent : null;

    const paneId = makePaneId();
    const tabId = makeTabId();
    const newTab: WorkspaceTab = {
      tabId,
      title: folderNameFromPath(inheritedCwd) ?? profile?.name ?? "Terminal",
      color: themeSwatch ?? profile?.appearance.accentColor ?? null,
      pinned: false,
      layout: createTerminalLeaf(profileId, inheritedCwd, paneId, effectiveTheme),
    };

    set((s) => ({
      workspaces: s.workspaces.map((w) =>
        w.id === ws.id
          ? {
              ...w,
              tabs: [...w.tabs, newTab],
              activeTabId: tabId,
              updatedAt: new Date().toISOString(),
            }
          : w,
      ),
      focusedPaneId: paneId,
      tabLastActiveAt: { ...s.tabLastActiveAt, [tabId]: Date.now() },
      panes: {
        ...s.panes,
        [paneId]: {
          paneId,
          sessionId: null,
          profileId,
          profileName: profile?.name ?? profileId,
          shell: profile?.shell ?? "custom",
          executable: profile?.discoveredPath ?? "",
          pid: null,
          state: "created",
          envMode: profile?.environment.base ?? "inherit",
          cwd: null,
          jobCleanup: "notApplicable",
          exitCode: null,
          warnings: [],
          failureReport: null,
          unreadActivity: false,
          dynamicTitle: null,
          theme: effectiveTheme,
          textColor: null,
        },
      },
    }));

    void get().persistWorkspaces();
  },

  async duplicateTab(tabIdArg) {
    const state = get();
    const ws = state.workspaces.find((w) => w.id === state.activeWorkspaceId);
    if (!ws) return;
    const sourceTabId = tabIdArg ?? ws.activeTabId;
    const sourceIndex = ws.tabs.findIndex((t) => t.tabId === sourceTabId);
    if (sourceIndex < 0) return;
    const sourceTab = ws.tabs[sourceIndex];

    const { tree, paneMapping } = cloneLayoutWithFreshIds(sourceTab.layout, (oldPaneId) => {
      const rt = state.panes[oldPaneId];
      if (rt?.cwd?.directory.kind === "windowsPath") {
        return rt.cwd.directory.path;
      }
      return undefined;
    });

    const newTabId = makeTabId();
    const dupTab: WorkspaceTab = {
      tabId: newTabId,
      title: sourceTab.title,
      customTitle: sourceTab.customTitle,
      color: sourceTab.color ?? null,
      pinned: false,
      layout: tree,
    };

    const nextTabs = [...ws.tabs];
    nextTabs.splice(sourceIndex + 1, 0, dupTab);

    const newPanes: Record<string, PaneRuntime> = { ...state.panes };
    for (const item of paneMapping) {
      const profile = state.profiles.find((p) => p.id === item.profileId);
      const sourceRt = state.panes[item.oldPaneId];
      const theme = item.theme ?? sourceRt?.theme ?? null;
      newPanes[item.newPaneId] = {
        paneId: item.newPaneId,
        sessionId: null,
        profileId: item.profileId,
        profileName: profile?.name ?? item.profileId,
        shell: profile?.shell ?? "custom",
        executable: profile?.discoveredPath ?? "",
        pid: null,
        state: "created",
        envMode: sourceRt?.envMode ?? profile?.environment.base ?? "inherit",
        cwd: null,
        jobCleanup: "notApplicable",
        exitCode: null,
        warnings: [],
        failureReport: null,
        unreadActivity: false,
        dynamicTitle: null,
        theme,
        textColor: item.textColor ?? sourceRt?.textColor ?? null,
      };
    }

    set((s) => ({
      workspaces: s.workspaces.map((w) =>
        w.id === ws.id
          ? {
              ...w,
              tabs: nextTabs,
              activeTabId: newTabId,
              updatedAt: new Date().toISOString(),
            }
          : w,
      ),
      focusedPaneId: paneMapping[0]?.newPaneId ?? s.focusedPaneId,
      tabLastActiveAt: { ...s.tabLastActiveAt, [newTabId]: Date.now() },
      panes: newPanes,
    }));

    void get().persistWorkspaces();
  },

  selectTab(tabId) {
    const state = get();
    const ws = state.workspaces.find((w) => w.id === state.activeWorkspaceId);
    const tab = ws?.tabs.find((t) => t.tabId === tabId);
    if (!ws || !tab) return;

    const paneIds = collectPaneIds(tab.layout);
    set((s) => ({
      workspaces: s.workspaces.map((w) =>
        w.id === ws.id ? { ...w, activeTabId: tabId } : w,
      ),
      focusedPaneId: preferredPaneId(tab, s.zoomedPaneByTabId),
      panes: visitPanes(s.panes, paneIds),
      tabLastActiveAt: { ...s.tabLastActiveAt, [tabId]: Date.now() },
    }));
    focusActiveTerminal();
    void get().persistWorkspaces();
  },

  cycleTab(offset) {
    const ws = get().workspaces.find((w) => w.id === get().activeWorkspaceId);
    if (!ws || ws.tabs.length < 2) return;
    const idx = ws.tabs.findIndex((t) => t.tabId === ws.activeTabId);
    get().selectTab(ws.tabs[(idx + offset + ws.tabs.length) % ws.tabs.length].tabId);
  },

  async closeTab(tabId, force = false) {
    const state = get();
    const ws = state.workspaces.find((w) => w.id === state.activeWorkspaceId);
    const tab = ws?.tabs.find((t) => t.tabId === tabId);
    if (!ws || !tab) return;

    const paneIds = collectPaneIds(tab.layout);
    const idx = ws.tabs.findIndex((t) => t.tabId === tabId);
    const remainingTabs = ws.tabs.filter((t) => t.tabId !== tabId);
    const wasActive = ws.activeTabId === tabId;
    const nextTab = wasActive ? remainingTabs[Math.max(0, idx - 1)] ?? null : null;

    // Update the layout first so the tab disappears at once, then end its sessions.
    set((s) => {
      const panes = omitKeys(s.panes, paneIds);
      const activity = omitKeys(s.tabLastActiveAt, [tabId]);
      return {
        workspaces: s.workspaces.map((w) =>
          w.id === ws.id
            ? {
                ...w,
                tabs: remainingTabs,
                activeTabId: wasActive ? nextTab?.tabId ?? null : w.activeTabId,
                updatedAt: new Date().toISOString(),
              }
            : w,
        ),
        focusedPaneId: wasActive
          ? nextTab && preferredPaneId(nextTab, s.zoomedPaneByTabId)
          : s.focusedPaneId,
        panes: nextTab ? visitPanes(panes, collectPaneIds(nextTab.layout)) : panes,
        zoomedPaneByTabId: omitKeys(s.zoomedPaneByTabId, [tabId]),
        broadcastPaneIdsByTabId: omitKeys(s.broadcastPaneIdsByTabId, [tabId]),
        tabLastActiveAt: nextTab ? { ...activity, [nextTab.tabId]: Date.now() } : activity,
      };
    });
    lastFocusedPaneByTab.delete(tabId);
    focusActiveTerminal();
    void get().persistWorkspaces();

    await releasePanes(paneIds, state.panes, force);
  },

  async closeOtherTabs(keepTabId) {
    const state = get();
    const ws = state.workspaces.find((w) => w.id === state.activeWorkspaceId);
    if (!ws) return;
    // Select the kept tab first so closing the others never wakes a neighbour.
    get().selectTab(keepTabId);
    const toClose = ws.tabs.filter((t) => t.tabId !== keepTabId && !t.pinned);
    await Promise.all(toClose.map((tab) => get().closeTab(tab.tabId)));
  },

  reorderTabs(fromIndex, toIndex) {
    set((s) => ({
      workspaces: s.workspaces.map((w) => {
        if (w.id !== s.activeWorkspaceId) return w;
        const copy = [...w.tabs];
        if (fromIndex < 0 || fromIndex >= copy.length || toIndex < 0 || toIndex >= copy.length) {
          return w;
        }
        const [moved] = copy.splice(fromIndex, 1);
        copy.splice(toIndex, 0, moved);
        return { ...w, tabs: copy, updatedAt: new Date().toISOString() };
      }),
    }));
    void get().persistWorkspaces();
  },

  togglePinTab(tabId) {
    set((s) => ({
      workspaces: s.workspaces.map((w) =>
        w.id === s.activeWorkspaceId
          ? {
              ...w,
              tabs: w.tabs.map((t) => (t.tabId === tabId ? { ...t, pinned: !t.pinned } : t)),
            }
          : w,
      ),
    }));
    void get().persistWorkspaces();
  },

  async sleepTab(tabId, workspaceIdArg) {
    const state = get();
    const targetWsId = workspaceIdArg ?? state.activeWorkspaceId;
    const ws = state.workspaces.find((w) => w.id === targetWsId);
    const tab = ws?.tabs.find((t) => t.tabId === tabId);
    if (!ws || !tab) return;

    const paneIds = collectPaneIds(tab.layout);
    let updatedLayout = tab.layout;

    for (const pid of paneIds) {
      const cwd = state.panes[pid]?.cwd;
      if (cwd?.directory.kind === "windowsPath" && cwd.directory.path) {
        updatedLayout = updatePaneCwd(updatedLayout, pid, cwd.directory.path);
      }
      paneEpochs.delete(pid);
      terminalRegistry.dispose(pid);
    }

    set((s) => {
      const nextPanes = { ...s.panes };
      for (const pid of paneIds) {
        const cur = nextPanes[pid];
        if (cur) {
          nextPanes[pid] = {
            ...cur,
            sessionId: null,
            pid: null,
            state: "created",
            exitCode: null,
            unreadActivity: false,
            dynamicTitle: null,
            commandRunning: false,
            commandStartedAt: null,
            progress: null,
            listeningPorts: [],
            subprocesses: [],
            isSleeping: true,
          };
        }
      }
      return {
        panes: nextPanes,
        workspaces: s.workspaces.map((w) =>
          w.id === targetWsId
            ? {
                ...w,
                tabs: w.tabs.map((t) =>
                  t.tabId === tabId ? { ...t, layout: updatedLayout } : t,
                ),
              }
            : w,
        ),
      };
    });

    void get().persistWorkspaces();
    await Promise.all(
      paneIds.map(async (pid) => {
        const sessionId = state.panes[pid]?.sessionId;
        if (sessionId) await closeSessionQuietly(sessionId, false);
      }),
    );
  },

  wakeTab(tabId, workspaceIdArg) {
    const state = get();
    const targetWsId = workspaceIdArg ?? state.activeWorkspaceId;
    const ws = state.workspaces.find((w) => w.id === targetWsId);
    const tab = ws?.tabs.find((t) => t.tabId === tabId);
    if (!ws || !tab) return;

    const paneIds = collectPaneIds(tab.layout);
    const now = Date.now();
    set((s) => ({
      panes: visitPanes(s.panes, paneIds),
      tabLastActiveAt: { ...s.tabLastActiveAt, [tabId]: now },
    }));
  },

  wakeTabForPane(paneId) {
    const state = get();
    for (const ws of state.workspaces) {
      const tab = ws.tabs.find((t) => collectPaneIds(t.layout).includes(paneId));
      if (tab) {
        get().wakeTab(tab.tabId, ws.id);
        set({ focusedPaneId: paneId });
        return;
      }
    }
  },

  async sleepInactiveTabs() {
    for (const ws of get().workspaces) {
      for (const tab of ws.tabs) {
        // Re-read the state: the user may have switched tabs while an earlier one was closing.
        if (isActiveTab(get(), ws.id, tab.tabId)) continue;
        if (isTabIdleAndSafeToSleep(tab, get().panes)) {
          await get().sleepTab(tab.tabId, ws.id);
        }
      }
    }
  },

  async sleepIdleTabsIfNeeded(nowMs = Date.now()) {
    const state = get();
    const timeoutMinutes = state.settings.tabSleepTimeoutMinutes ?? 0;
    if (timeoutMinutes <= 0) return;
    const cutoffMs = timeoutMinutes * 60_000;

    for (const ws of state.workspaces) {
      for (const tab of ws.tabs) {
        const latestState = get();
        if (isActiveTab(latestState, ws.id, tab.tabId)) continue;
        if (!isTabIdleAndSafeToSleep(tab, latestState.panes)) {
          continue;
        }
        const lastActive = latestState.tabLastActiveAt[tab.tabId] ?? nowMs;
        if (nowMs - lastActive >= cutoffMs) {
          await get().sleepTab(tab.tabId, ws.id);
        }
      }
    }
  },

  renameTab(tabId, title) {
    const cleaned = title.trim();
    if (!cleaned) return;
    set((s) => ({
      workspaces: s.workspaces.map((w) =>
        w.id === s.activeWorkspaceId
          ? {
              ...w,
              tabs: w.tabs.map((t) =>
                t.tabId === tabId ? { ...t, title: cleaned, customTitle: true } : t,
              ),
              updatedAt: new Date().toISOString(),
            }
          : w,
      ),
    }));
    void get().persistWorkspaces();
  },

  setTabColor(tabId, color) {
    set((s) => ({
      workspaces: s.workspaces.map((w) =>
        w.id === s.activeWorkspaceId
          ? {
              ...w,
              tabs: w.tabs.map((t) => (t.tabId === tabId ? { ...t, color } : t)),
            }
          : w,
      ),
    }));
    void get().persistWorkspaces();
  },

  setTabTheme(tabId, theme) {
    const state = get();
    const ws = state.workspaces.find((w) => w.id === state.activeWorkspaceId);
    const tab = ws?.tabs.find((t) => t.tabId === tabId);
    if (!tab) return;
    const paneIds = collectPaneIds(tab.layout);
    for (const pid of paneIds) {
      get().setPaneTheme(pid, theme);
    }
  },

  async splitActivePane(direction, profileIdArg, themeArg) {
    const paneId = get().focusedPaneId;
    if (!paneId) return;
    await get().splitSpecificPane(paneId, direction, profileIdArg, themeArg);
  },

  async splitSpecificPane(paneId, direction, profileIdArg, themeArg) {
    const state = get();
    const ws = state.workspaces.find((w) => w.id === state.activeWorkspaceId);
    const activeTab = ws?.tabs.find((t) => t.tabId === ws.activeTabId);
    if (!ws || !activeTab) return;

    const existingPane = state.panes[paneId];
    const profileId =
      profileIdArg ?? existingPane?.profileId ?? state.defaultProfileId ?? state.profiles[0]?.id;
    if (!profileId) return;
    const profile = state.profiles.find((p) => p.id === profileId);

    const inheritedCwd =
      existingPane?.cwd?.directory.kind === "windowsPath"
        ? existingPane.cwd.directory.path
        : ws.defaultCwd ?? null;

    const effectiveTheme =
      themeArg !== undefined
        ? themeArg
        : existingPane?.theme ??
          (profile?.appearance.theme && profile.appearance.theme !== "default"
            ? profile.appearance.theme
            : null);

    const { tree, newPaneId } = splitPane(
      activeTab.layout,
      paneId,
      direction,
      profileId,
      inheritedCwd,
      effectiveTheme,
    );
    if (!newPaneId) return;

    set((s) => {
      const nextZoomed = { ...s.zoomedPaneByTabId };
      delete nextZoomed[activeTab.tabId];
      return {
        workspaces: s.workspaces.map((w) =>
          w.id === ws.id
            ? {
                ...w,
                tabs: w.tabs.map((t) => (t.tabId === activeTab.tabId ? { ...t, layout: tree } : t)),
                updatedAt: new Date().toISOString(),
              }
            : w,
        ),
        focusedPaneId: newPaneId,
        zoomedPaneByTabId: nextZoomed,
        panes: {
          ...s.panes,
          [newPaneId]: {
            paneId: newPaneId,
            sessionId: null,
            profileId,
            profileName: profile?.name ?? profileId,
            shell: profile?.shell ?? "custom",
            executable: profile?.discoveredPath ?? "",
            pid: null,
            state: "created",
            envMode: profile?.environment.base ?? "inherit",
            cwd: null,
            jobCleanup: "notApplicable",
            exitCode: null,
            warnings: [],
            failureReport: null,
            unreadActivity: false,
            dynamicTitle: null,
            theme: effectiveTheme,
            textColor: existingPane?.textColor ?? null,
          },
        },
      };
    });

    void get().persistWorkspaces();
  },

  async closeSpecificPane(paneId, force = false) {
    const state = get();
    const ws = state.workspaces.find((w) => w.id === state.activeWorkspaceId);
    if (!ws) return;
    const ownerTab = ws.tabs.find((t) => collectPaneIds(t.layout).includes(paneId));
    if (!ownerTab) return;

    const nextTree = closePane(ownerTab.layout, paneId);
    if (!nextTree) {
      await get().closeTab(ownerTab.tabId, force);
      return;
    }

    const remainingPanes = collectPaneIds(nextTree);
    set((s) => {
      const nextPanes = { ...s.panes };
      delete nextPanes[paneId];
      const nextZoomed = { ...s.zoomedPaneByTabId };
      if (remainingPanes.length <= 1 || nextZoomed[ownerTab.tabId] === paneId) {
        delete nextZoomed[ownerTab.tabId];
      }
      const nextBroadcast = { ...s.broadcastPaneIdsByTabId };
      if (nextBroadcast[ownerTab.tabId]) {
        const filtered = nextBroadcast[ownerTab.tabId].filter((id) => id !== paneId);
        if (filtered.length <= 1) {
          delete nextBroadcast[ownerTab.tabId];
        } else {
          nextBroadcast[ownerTab.tabId] = filtered;
        }
      }
      return {
        workspaces: s.workspaces.map((w) =>
          w.id === ws.id
            ? {
                ...w,
                tabs: w.tabs.map((t) =>
                  t.tabId === ownerTab.tabId ? { ...t, layout: nextTree } : t,
                ),
                updatedAt: new Date().toISOString(),
              }
            : w,
        ),
        focusedPaneId:
          s.focusedPaneId === paneId ? remainingPanes[0] ?? null : s.focusedPaneId,
        panes: nextPanes,
        zoomedPaneByTabId: nextZoomed,
        broadcastPaneIdsByTabId: nextBroadcast,
      };
    });
    focusActiveTerminal();
    void get().persistWorkspaces();

    await releasePanes([paneId], state.panes, force);
  },

  resizeSplit(splitId, ratio) {
    set((s) => ({
      workspaces: s.workspaces.map((w) =>
        w.id === s.activeWorkspaceId
          ? {
              ...w,
              tabs: w.tabs.map((t) =>
                t.tabId === w.activeTabId
                  ? { ...t, layout: updateSplitRatio(t.layout, splitId, ratio) }
                  : t,
              ),
            }
          : w,
      ),
    }));
  },

  focusPane(paneId) {
    set((s) => ({
      focusedPaneId: paneId,
      panes: s.panes[paneId]
        ? { ...s.panes, [paneId]: { ...s.panes[paneId], unreadActivity: false } }
        : s.panes,
    }));
    terminalRegistry.focus(paneId);
  },

  setPaneProgress(paneId, progress) {
    set((s) => {
      const cur = s.panes[paneId];
      if (!cur) return {};
      const next = progress && progress.kind !== "hidden" ? progress : null;
      if (
        cur.progress?.kind === next?.kind &&
        cur.progress?.percent === next?.percent
      ) {
        return {};
      }
      return {
        panes: {
          ...s.panes,
          [paneId]: { ...cur, progress: next },
        },
      };
    });
  },

  togglePaneZoom(paneIdArg) {
    const state = get();
    const ws = state.workspaces.find((w) => w.id === state.activeWorkspaceId);
    const activeTab = ws?.tabs.find((t) => t.tabId === ws.activeTabId);
    if (!activeTab) return;
    const paneIds = collectPaneIds(activeTab.layout);
    if (paneIds.length <= 1) {
      if (state.zoomedPaneByTabId[activeTab.tabId]) {
        set((s) => {
          const next = { ...s.zoomedPaneByTabId };
          delete next[activeTab.tabId];
          return { zoomedPaneByTabId: next };
        });
      }
      return;
    }
    const targetId = paneIdArg ?? state.focusedPaneId ?? paneIds[0];
    if (!targetId || !paneIds.includes(targetId)) return;

    const currentlyZoomed = state.zoomedPaneByTabId[activeTab.tabId] === targetId;
    set((s) => {
      const next = { ...s.zoomedPaneByTabId };
      if (currentlyZoomed) {
        delete next[activeTab.tabId];
      } else {
        next[activeTab.tabId] = targetId;
      }
      return {
        zoomedPaneByTabId: next,
        focusedPaneId: targetId,
      };
    });
    focusActiveTerminal();
  },

  clearPaneZoom(tabIdArg) {
    const state = get();
    const ws = state.workspaces.find((w) => w.id === state.activeWorkspaceId);
    const tabId = tabIdArg ?? ws?.activeTabId;
    if (!tabId || !state.zoomedPaneByTabId[tabId]) return;
    set((s) => {
      const next = { ...s.zoomedPaneByTabId };
      delete next[tabId];
      return { zoomedPaneByTabId: next };
    });
  },

  addPaneListeningPorts(paneId, ports) {
    if (ports.length === 0) return;
    set((s) => {
      const cur = s.panes[paneId];
      if (!cur) return {};
      const merged = Array.from(new Set([...(cur.listeningPorts ?? []), ...ports])).sort(
        (a, b) => a - b,
      );
      const prev = cur.listeningPorts ?? [];
      if (merged.length === prev.length && merged.every((p, idx) => p === prev[idx])) {
        return {};
      }
      return {
        panes: {
          ...s.panes,
          [paneId]: { ...cur, listeningPorts: merged },
        },
      };
    });
  },

  toggleTabBroadcast() {
    const state = get();
    const ws = state.workspaces.find((w) => w.id === state.activeWorkspaceId);
    const activeTab = ws?.tabs.find((t) => t.tabId === ws.activeTabId);
    if (!activeTab) return;
    const paneIds = collectPaneIds(activeTab.layout);
    if (paneIds.length <= 1) {
      if (state.broadcastPaneIdsByTabId[activeTab.tabId]) {
        set((s) => {
          const next = { ...s.broadcastPaneIdsByTabId };
          delete next[activeTab.tabId];
          return { broadcastPaneIdsByTabId: next };
        });
      }
      return;
    }

    const current = (state.broadcastPaneIdsByTabId[activeTab.tabId] ?? []).filter((id) =>
      paneIds.includes(id),
    );
    set((s) => {
      const next = { ...s.broadcastPaneIdsByTabId };
      if (current.length > 1) {
        delete next[activeTab.tabId];
      } else {
        next[activeTab.tabId] = paneIds;
      }
      return { broadcastPaneIdsByTabId: next };
    });
  },

  togglePaneBroadcast(paneId) {
    const state = get();
    const ws = state.workspaces.find((w) => w.id === state.activeWorkspaceId);
    const activeTab = ws?.tabs.find((t) => t.tabId === ws.activeTabId);
    if (!activeTab) return;
    const paneIds = collectPaneIds(activeTab.layout);
    if (paneIds.length <= 1 || !paneIds.includes(paneId)) return;

    const current = (state.broadcastPaneIdsByTabId[activeTab.tabId] ?? []).filter((id) =>
      paneIds.includes(id),
    );
    set((s) => {
      const next = { ...s.broadcastPaneIdsByTabId };
      if (current.length <= 1) {
        next[activeTab.tabId] = paneIds;
      } else if (current.includes(paneId)) {
        const remaining = current.filter((id) => id !== paneId);
        if (remaining.length <= 1) {
          delete next[activeTab.tabId];
        } else {
          next[activeTab.tabId] = remaining;
        }
      } else {
        next[activeTab.tabId] = [...current, paneId];
      }
      return { broadcastPaneIdsByTabId: next };
    });
  },

  sendPaneInputBytes(paneId, bytes) {
    if (bytes.length === 0) return;
    const state = get();
    let targets = [paneId];
    let matchedTabId: string | null = null;
    for (const ws of state.workspaces) {
      for (const tab of ws.tabs) {
        const ids = collectPaneIds(tab.layout);
        if (ids.includes(paneId)) {
          matchedTabId = tab.tabId;
          const synced = (state.broadcastPaneIdsByTabId[tab.tabId] ?? []).filter((id) =>
            ids.includes(id),
          );
          if (ids.length > 1 && synced.length > 1 && synced.includes(paneId)) {
            targets = synced;
          }
          break;
        }
      }
    }
    if (matchedTabId) {
      set((s) => ({
        tabLastActiveAt: { ...s.tabLastActiveAt, [matchedTabId!]: Date.now() },
      }));
    }
    for (const targetId of targets) {
      const sid = state.panes[targetId]?.sessionId;
      if (sid) sendSessionInput(sid, bytes);
    }
  },

  setPaneTheme(paneId, theme) {
    const settings = get().settings;
    terminalRegistry.applyPaneTheme(paneId, theme, settings);
    const swatchColor = theme ? getThemePreset(theme).swatchAccent : null;
    set((s) => ({
      panes: s.panes[paneId]
        ? { ...s.panes, [paneId]: { ...s.panes[paneId], theme } }
        : s.panes,
      workspaces: s.workspaces.map((w) =>
        w.id === s.activeWorkspaceId
          ? {
              ...w,
              tabs: w.tabs.map((t) => {
                const contains = collectPaneIds(t.layout).includes(paneId);
                return {
                  ...t,
                  color: contains && swatchColor ? swatchColor : t.color,
                  layout: updatePaneTheme(t.layout, paneId, theme),
                };
              }),
            }
          : w,
      ),
    }));
    void get().persistWorkspaces();
  },

  setPaneTextColor(paneId, textColor) {
    const settings = get().settings;
    terminalRegistry.applyPaneTextColor(paneId, textColor, settings);
    set((s) => ({
      panes: s.panes[paneId]
        ? { ...s.panes, [paneId]: { ...s.panes[paneId], textColor } }
        : s.panes,
      workspaces: s.workspaces.map((w) =>
        w.id === s.activeWorkspaceId
          ? {
              ...w,
              tabs: w.tabs.map((t) => ({
                ...t,
                layout: updatePaneTextColor(t.layout, paneId, textColor),
              })),
            }
          : w,
      ),
    }));
    void get().persistWorkspaces();
  },

  async startPaneSession(paneId, opts = {}) {
    const state = get();
    const leaf = state.workspaces
      .flatMap((w) => w.tabs)
      .map((t) => findPaneLeaf(t.layout, paneId))
      .find((l) => l !== null);

    const profileId = opts.profileId ?? leaf?.profileId ?? state.panes[paneId]?.profileId ?? state.defaultProfileId;
    if (!profileId) return;
    const profile = state.profiles.find((p) => p.id === profileId);

    const epoch = ++epochCounter;
    paneEpochs.set(paneId, epoch);
    const isCurrent = () => paneEpochs.get(paneId) === epoch;

    // Close any prior session bound to this pane before starting a fresh one.
    const prevSessionId = state.panes[paneId]?.sessionId;
    if (prevSessionId) {
      await closeSessionQuietly(prevSessionId, false);
      if (!isCurrent()) return;
      terminalRegistry.bindSession(paneId, null);
    }

    const preservedTheme = leaf?.theme ?? state.panes[paneId]?.theme ?? null;
    const preservedTextColor = leaf?.textColor ?? state.panes[paneId]?.textColor ?? null;
    const cols = opts.cols ?? 120;
    const rows = opts.rows ?? 30;

    set((s) => ({
      panes: {
        ...s.panes,
        [paneId]: {
          paneId,
          sessionId: null,
          profileId,
          profileName: profile?.name ?? profileId,
          shell: profile?.shell ?? "custom",
          executable: profile?.discoveredPath ?? "",
          pid: null,
          state: "starting",
          envMode: opts.envMode ?? profile?.environment.base ?? "inherit",
          cwd: null,
          jobCleanup: "notApplicable",
          exitCode: null,
          warnings: [],
          failureReport: null,
          unreadActivity: false,
          dynamicTitle: null,
          theme: preservedTheme,
          textColor: preservedTextColor,
        },
      },
    }));

    let outcome: CreateSessionOutcome;
    try {
      outcome = await ipc.sessionsCreate(
        {
          profileId,
          cwd: opts.cwd ?? leaf?.cwd ?? null,
          envMode: opts.envMode ?? null,
          recoveryMode: opts.recoveryMode ?? null,
          paneId,
          cols,
          rows,
        },
        (ev: SessionEvent) => {
          if (isCurrent()) {
            handleSessionEvent(paneId, ev, get, set);
          } else if (ev.event === "output") {
            // Keep acknowledging a replaced session so it can drain and exit.
            ipc.sessionsAck(ev.sessionId, ev.endOffset).catch(() => {});
          }
        },
      );
    } catch (err) {
      if (!isCurrent()) return;
      terminalRegistry.writeLocalNotice(
        paneId,
        `\r\n\x1b[31m[Could not start the shell: ${errorMessage(err)}]\x1b[0m\r\n`,
      );
      set((s) =>
        s.panes[paneId]
          ? { panes: { ...s.panes, [paneId]: { ...s.panes[paneId], state: "failed" } } }
          : {},
      );
      return;
    }

    if (!isCurrent()) {
      // The pane was closed, slept or restarted while this launch was in progress.
      if (outcome.status === "started") {
        await closeSessionQuietly(outcome.session.sessionId, true);
      }
      if (!get().panes[paneId]) cleanupPaneHistory(paneId);
      return;
    }

    if (outcome.status === "started") {
      const sInfo = outcome.session;
      terminalRegistry.bindSession(paneId, sInfo.sessionId, { cols, rows });
      set((s) => {
        // Events can arrive before the launch call returns; keep what they reported.
        const early = s.panes[paneId];
        const exitedEarly = early?.state === "exited";
        return {
          panes: {
            ...s.panes,
            [paneId]: {
              ...early,
              paneId,
              sessionId: sInfo.sessionId,
              profileId: sInfo.profileId,
              profileName: sInfo.profileName,
              shell: sInfo.shell,
              executable: sInfo.executable,
              pid: sInfo.pid,
              state: exitedEarly ? "exited" : sInfo.state,
              envMode: sInfo.envMode,
              cwd: early?.cwd ?? sInfo.cwd,
              jobCleanup: sInfo.jobCleanup,
              exitCode: exitedEarly ? early.exitCode : null,
              warnings: sInfo.warnings,
              failureReport: null,
              unreadActivity: false,
              dynamicTitle: early?.dynamicTitle ?? null,
            },
          },
        };
      });
      // Sync exact measured xterm dimensions once session is bound.
      setTimeout(() => terminalRegistry.fit(paneId), 20);
    } else {
      terminalRegistry.bindSession(paneId, null);
      set((s) => ({
        panes: {
          ...s.panes,
          [paneId]: {
            ...(s.panes[paneId] ?? {}),
            paneId,
            sessionId: null,
            state: "failed",
            failureReport: outcome.report,
          },
        },
      }));
    }
  },

  async retryPaneWithRecovery(paneId, mode) {
    const state = get();
    const cur = state.panes[paneId];
    const targetProfileId =
      mode.kind === "alternateProfile" ? mode.profileId : cur?.profileId ?? state.defaultProfileId;
    if (!targetProfileId) return;

    if (mode.kind === "alternateProfile") {
      set((s) => ({
        workspaces: s.workspaces.map((w) =>
          w.id === s.activeWorkspaceId
            ? {
                ...w,
                tabs: w.tabs.map((t) => ({
                  ...t,
                  layout: updatePaneProfile(t.layout, paneId, targetProfileId),
                })),
              }
            : w,
        ),
      }));
    }

    terminalRegistry.reset(paneId);
    const fitted = terminalRegistry.fit(paneId);
    await get().startPaneSession(paneId, {
      profileId: targetProfileId,
      recoveryMode: mode,
      cols: fitted.cols,
      rows: fitted.rows,
    });
  },

  setModal(modal) {
    set({ modal });
  },

  toggleSidebar() {
    void get().updateSettings({ showSidebar: !get().settings.showSidebar });
  },

  toggleFocusMode() {
    set((s) => ({ focusMode: !s.focusMode }));
  },

  dismissFirstRunHint() {
    set({ firstRunHintDismissed: true });
    void get().updateSettings({ showShellSyntaxHints: false });
  },

  async persistWorkspaces() {
    const s = get();
    // Until the saved state is loaded there is nothing to save, only a file to overwrite.
    if (!s.initialized) return;
    const doc: WorkspacesDocument = {
      schemaVersion: 1,
      activeWorkspaceId: s.activeWorkspaceId,
      workspaces: s.workspaces,
    };
    try {
      await ipc.workspacesSave(doc);
    } catch (err) {
      console.error("Failed to persist workspaces:", err);
    }
  },

  async syncLiveCwdsAndPersist() {
    try {
      const snapshot = await ipc.sessionsSnapshotCwds();
      const s = get();
      let changed = false;
      const nextPanes = { ...s.panes };
      let nextWorkspaces = s.workspaces;

      for (const [paneId, pane] of Object.entries(s.panes)) {
        if (!pane.sessionId) continue;
        // Never let Win32 PEB process inspection overwrite an OSC-confirmed directory
        // (e.g. PowerShell `cd` updates SessionState/OSC 7/9;9 without always changing Win32 PEB CWD).
        if (
          pane.cwd &&
          (pane.cwd.source === "osc7" ||
            pane.cwd.source === "osc99" ||
            pane.cwd.source === "osc633")
        ) {
          continue;
        }
        const liveCwd = snapshot[pane.sessionId];
        if (!liveCwd || liveCwd.directory.kind !== "windowsPath") continue;

        const currentPath =
          pane.cwd?.directory.kind === "windowsPath" ? pane.cwd.directory.path : null;
        const newPath = liveCwd.directory.path;

        if (!currentPath || currentPath.toLowerCase() !== newPath.toLowerCase()) {
          changed = true;
          nextPanes[paneId] = { ...pane, cwd: liveCwd };
          nextWorkspaces = nextWorkspaces.map((w) => ({
            ...w,
            tabs: w.tabs.map((t) => {
              const firstPaneId = collectPaneIds(t.layout)[0];
              const folder = !t.customTitle && firstPaneId === paneId ? folderNameFromPath(newPath) : null;
              return {
                ...t,
                title: folder ?? t.title,
                layout: updatePaneCwd(t.layout, paneId, newPath),
              };
            }),
          }));
        }
      }

      if (changed) {
        set({ panes: nextPanes, workspaces: nextWorkspaces });
      }
      await get().persistWorkspaces();
    } catch (err) {
      console.error("Failed to sync live CWDs:", err);
      await get().persistWorkspaces();
    }
  },

  async syncSubprocesses() {
    const s = get();
    const hasRunning = Object.values(s.panes).some(
      (p) => Boolean(p.sessionId) && p.state === "running",
    );
    if (!hasRunning || subprocessSyncInFlight) return;
    subprocessSyncInFlight = true;
    try {
      const snapshot = await ipc.sessionsSnapshotSubprocesses();
      const latest = get();
      let changed = false;
      const nextPanes = { ...latest.panes };

      for (const [paneId, pane] of Object.entries(latest.panes)) {
        if (!pane.sessionId) continue;
        const nextSubs = pane.state === "running" ? (snapshot[pane.sessionId] ?? []) : [];
        const prevSubs = pane.subprocesses ?? [];
        const same =
          prevSubs.length === nextSubs.length &&
          prevSubs.every((a, i) => {
            const b = nextSubs[i];
            return (
              a.pid === b.pid &&
              a.ppid === b.ppid &&
              a.depth === b.depth &&
              a.cmdline === b.cmdline &&
              a.cwd === b.cwd &&
              a.stdoutPath === b.stdoutPath &&
              a.stdoutIsPipe === b.stdoutIsPipe &&
              a.residentBytes === b.residentBytes &&
              a.cpuTimeMs === b.cpuTimeMs
            );
          });
        if (!same) {
          changed = true;
          nextPanes[paneId] = { ...pane, subprocesses: nextSubs };
          terminalRegistry.syncSubprocessOffsets(
            paneId,
            nextSubs.map((sub) => sub.pid),
          );
        }
      }

      if (changed) {
        set({ panes: nextPanes });
      }
    } catch {
      // Best-effort polling; ignore transient IPC errors
    } finally {
      subprocessSyncInFlight = false;
    }
  },

  async checkForUpdates(manual = false) {
    const current = get().updateStatus;
    if (
      current.kind === "checking" ||
      current.kind === "downloading" ||
      current.kind === "extracting" ||
      current.kind === "installing"
    ) {
      return;
    }

    if (manual) {
      set({ updateStatus: { kind: "checking" } });
    }

    try {
      const res = await ipc.updaterCheck(manual);
      const latestStatus = get().updateStatus;
      if (
        latestStatus.kind === "downloading" ||
        latestStatus.kind === "extracting" ||
        latestStatus.kind === "installing"
      ) {
        return;
      }

      if (res.availableRelease) {
        set({
          appVersion: res.currentVersion,
          updateStatus: { kind: "available", release: res.availableRelease },
        });
      } else if (manual || latestStatus.kind !== "available") {
        set({
          appVersion: res.currentVersion,
          updateStatus: { kind: "upToDate", checkedAt: Date.now() },
        });
      }
    } catch (err) {
      if (manual) {
        set({
          updateStatus: {
            kind: "failed",
            message: err instanceof Error ? err.message : String(err),
            release: null,
          },
        });
      }
    }
  },

  async installAvailableUpdate() {
    const status = get().updateStatus;
    const release =
      status.kind === "available" || status.kind === "failed" ? status.release : null;
    if (!release) return;

    set({ updateStatus: { kind: "downloading", release, progress: 0 } });
    try {
      await get().syncLiveCwdsAndPersist();
      await ipc.updaterInstallAndRestart(release, (ev) => {
        if (ev.stage === "downloading") {
          set({ updateStatus: { kind: "downloading", release, progress: ev.progress } });
        } else if (ev.stage === "extracting") {
          set({ updateStatus: { kind: "extracting", release } });
        } else if (ev.stage === "installing") {
          set({ updateStatus: { kind: "installing", release } });
        }
      });
    } catch (err) {
      set({
        updateStatus: {
          kind: "failed",
          message: err instanceof Error ? err.message : String(err),
          release,
        },
      });
    }
  },
};
});

useAppStore.subscribe((s, prev) => {
  if (!s.focusedPaneId || s.focusedPaneId === prev.focusedPaneId) return;
  const tabId = findTabIdForPane(s.workspaces, s.focusedPaneId);
  if (tabId) lastFocusedPaneByTab.set(tabId, s.focusedPaneId);
});

function isActiveTab(state: AppStoreState, workspaceId: string, tabId: string): boolean {
  return (
    state.activeWorkspaceId === workspaceId &&
    state.workspaces.find((w) => w.id === workspaceId)?.activeTabId === tabId
  );
}

function isTabIdleAndSafeToSleep(
  tab: WorkspaceTab,
  panes: Record<string, PaneRuntime>,
): boolean {
  const paneIds = collectPaneIds(tab.layout);
  if (paneIds.length === 0) return false;
  const runtimes = paneIds.map((pid) => panes[pid]).filter(Boolean);
  if (runtimes.length === 0) return false;

  const hasLiveSession = runtimes.some(
    (rt) => !rt.isSleeping && Boolean(rt.sessionId),
  );
  if (!hasLiveSession) return false;

  for (const rt of runtimes) {
    if (rt.state === "starting" || rt.state === "failed") return false;
    if (
      rt.commandRunning ||
      (rt.subprocesses && rt.subprocesses.length > 0) ||
      (rt.listeningPorts && rt.listeningPorts.length > 0) ||
      (rt.progress != null && rt.progress.kind !== "hidden")
    ) {
      return false;
    }
  }
  return true;
}

function findTabIdForPane(workspaces: Workspace[], paneId: string): string | null {
  for (const ws of workspaces) {
    for (const tab of ws.tabs) {
      if (collectPaneIds(tab.layout).includes(paneId)) {
        return tab.tabId;
      }
    }
  }
  return null;
}

function handleSessionEvent(
  paneId: string,
  ev: SessionEvent,
  get: () => AppStoreState,
  set: (partial: Partial<AppStoreState> | ((s: AppStoreState) => Partial<AppStoreState>)) => void,
) {
  switch (ev.event) {
    case "output": {
      // Bypass React state entirely for terminal bytes (Section 3 & 10)!
      const bytes = new Uint8Array(ev.data);
      terminalRegistry.writeOutput(paneId, ev.sessionId, bytes, ev.endOffset);
      // Mark unread badge ONLY if pane belongs to an inactive tab.
      const st = get();
      const ws = st.workspaces.find((w) => w.id === st.activeWorkspaceId);
      const activeTab = ws?.tabs.find((t) => t.tabId === ws.activeTabId);
      const isVisible = activeTab ? collectPaneIds(activeTab.layout).includes(paneId) : false;
      const tabId = findTabIdForPane(st.workspaces, paneId);
      const now = Date.now();
      const needsUnread = !isVisible && Boolean(st.panes[paneId]) && !st.panes[paneId].unreadActivity;
      const lastRecorded = tabId ? st.tabLastActiveAt[tabId] ?? 0 : now;
      if (needsUnread || (tabId && now - lastRecorded > 5_000)) {
        set((s) => ({
          panes: needsUnread
            ? {
                ...s.panes,
                [paneId]: { ...s.panes[paneId], unreadActivity: true },
              }
            : s.panes,
          tabLastActiveAt: tabId
            ? { ...s.tabLastActiveAt, [tabId]: now }
            : s.tabLastActiveAt,
        }));
      }
      break;
    }
    case "state": {
      set((s) => {
        const cur = s.panes[paneId];
        if (!cur) return {};
        return {
          panes: {
            ...s.panes,
            [paneId]: { ...cur, state: ev.state },
          },
        };
      });
      break;
    }
    case "processExited": {
      const code = ev.status.exitCode ?? null;
      terminalRegistry.writeLocalNotice(
        paneId,
        `\r\n\x1b[90m[Process exited with code ${code ?? "unknown"}]\x1b[0m\r\n`,
      );
      set((s) => {
        const cur = s.panes[paneId];
        if (!cur) return {};
        return {
          panes: {
            ...s.panes,
            [paneId]: {
              ...cur,
              state: "exited",
              exitCode: code,
              commandRunning: false,
              commandStartedAt: null,
              progress: null,
              listeningPorts: [],
              subprocesses: [],
            },
          },
        };
      });
      break;
    }
    case "metadata": {
      if (ev.metadata.kind === "workingDirectory") {
        const cwd: CwdState = {
          directory: ev.metadata.directory,
          source: ev.metadata.source,
          confidence: ev.metadata.confidence,
          updatedAt: ev.metadata.updatedAt,
        };
        const persistedPath =
          cwd.directory.kind === "windowsPath" ? cwd.directory.path : null;
        set((s) => {
          const cur = s.panes[paneId];
          if (!cur) return {};
          return {
            panes: {
              ...s.panes,
              [paneId]: { ...cur, cwd },
            },
            workspaces: persistedPath
              ? s.workspaces.map((w) => ({
                  ...w,
                  tabs: w.tabs.map((t) => {
                    const firstPaneId = collectPaneIds(t.layout)[0];
                    const folder =
                      !t.customTitle && firstPaneId === paneId
                        ? folderNameFromPath(persistedPath)
                        : null;
                    return {
                      ...t,
                      title: folder ?? t.title,
                      layout: updatePaneCwd(t.layout, paneId, persistedPath),
                    };
                  }),
                }))
              : s.workspaces,
          };
        });
        if (persistedPath) {
          void get().persistWorkspaces();
        }
      } else if (ev.metadata.kind === "titleChanged") {
        const title = ev.metadata.title;
        set((s) => {
          const cur = s.panes[paneId];
          if (!cur) return {};
          return {
            panes: {
              ...s.panes,
              [paneId]: { ...cur, dynamicTitle: title },
            },
          };
        });
      } else if (ev.metadata.kind === "commandExecuted") {
        const now = Date.now();
        set((s) => {
          const cur = s.panes[paneId];
          if (!cur) return {};
          return {
            panes: {
              ...s.panes,
              [paneId]: {
                ...cur,
                commandRunning: true,
                commandStartedAt: now,
              },
            },
          };
        });
      } else if (ev.metadata.kind === "commandFinished") {
        const exitCode = ev.metadata.exitCode ?? null;
        const now = Date.now();
        set((s) => {
          const cur = s.panes[paneId];
          if (!cur) return {};
          const durationMs =
            cur.commandStartedAt != null ? Math.max(0, now - cur.commandStartedAt) : null;
          return {
            panes: {
              ...s.panes,
              [paneId]: {
                ...cur,
                commandRunning: false,
                commandStartedAt: null,
                lastCommandExitCode: exitCode,
                lastCommandDurationMs: durationMs,
                progress: null,
                listeningPorts: [],
              },
            },
          };
        });
      } else if (ev.metadata.kind === "promptStart") {
        set((s) => {
          const cur = s.panes[paneId];
          if (!cur || (!cur.commandRunning && !cur.progress && !(cur.listeningPorts?.length))) return {};
          return {
            panes: {
              ...s.panes,
              [paneId]: {
                ...cur,
                commandRunning: false,
                commandStartedAt: null,
                progress: null,
                listeningPorts: [],
              },
            },
          };
        });
      }
      break;
    }
    case "launchFailure": {
      set((s) => {
        const cur = s.panes[paneId];
        if (!cur) return {};
        return {
          panes: {
            ...s.panes,
            [paneId]: { ...cur, state: "failed", failureReport: ev.report },
          },
        };
      });
      break;
    }
    case "error": {
      terminalRegistry.writeLocalNotice(
        paneId,
        `\r\n\x1b[31m[Session error (${ev.stage}): ${ev.message}]\x1b[0m\r\n`,
      );
      break;
    }
    case "outputClosed":
      break;
  }
}
