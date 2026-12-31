import React, { useEffect } from "react";
import { getCurrentWindow } from "@tauri-apps/api/window";
import { Minimize2, Plus, Radio, X } from "lucide-react";
import { isTauriRuntime } from "./bridge/ipc";
import { shellSyntaxHint } from "./bridge/types";
import { AppLogo } from "./components/AppLogo";
import { CommandPalette } from "./components/CommandPalette";
import { ExposeModal } from "./components/ExposeModal";
import { Sidebar } from "./components/Sidebar";
import { StatusBar } from "./components/StatusBar";
import { TabBar } from "./components/TabBar";
import { DoctorModal } from "./features/diagnostics/DoctorModal";
import { EnvironmentInspectorModal } from "./features/diagnostics/EnvironmentInspectorModal";
import { ProfileEditorModal } from "./features/profiles/ProfileEditorModal";
import { SettingsModal } from "./features/settings/SettingsModal";
import { TerminalPane } from "./features/terminal/TerminalPane";
import { collectPaneIds, findPaneLeaf } from "./features/workspaces/layoutTree";
import { SplitTreeView } from "./features/workspaces/SplitTreeView";
import { requestCloseTab } from "./features/workspaces/closeTabs";
import { matchAppShortcut } from "./shortcuts";
import { DEFAULT_SETTINGS, focusActiveTerminal, useAppStore } from "./stores/appStore";

export const App: React.FC = () => {
  const bootstrap = useAppStore((s) => s.bootstrap);
  const bootstrapError = useAppStore((s) => s.bootstrapError);
  const workspaces = useAppStore((s) => s.workspaces);
  const activeWorkspaceId = useAppStore((s) => s.activeWorkspaceId);
  const focusedPaneId = useAppStore((s) => s.focusedPaneId);
  const panes = useAppStore((s) => s.panes);
  const zoomedPaneByTabId = useAppStore((s) => s.zoomedPaneByTabId);
  const broadcastPaneIdsByTabId = useAppStore((s) => s.broadcastPaneIdsByTabId);
  const settings = useAppStore((s) => s.settings);
  const focusMode = useAppStore((s) => s.focusMode);
  const modal = useAppStore((s) => s.modal);
  const firstRunHintDismissed = useAppStore((s) => s.firstRunHintDismissed);

  const openNewTab = useAppStore((s) => s.openNewTab);
  const duplicateTab = useAppStore((s) => s.duplicateTab);
  const setModal = useAppStore((s) => s.setModal);
  const toggleSidebar = useAppStore((s) => s.toggleSidebar);
  const toggleFocusMode = useAppStore((s) => s.toggleFocusMode);
  const togglePaneZoom = useAppStore((s) => s.togglePaneZoom);
  const cycleTab = useAppStore((s) => s.cycleTab);
  const setFontSize = useAppStore((s) => s.setFontSize);
  const toggleTabBroadcast = useAppStore((s) => s.toggleTabBroadcast);
  const dismissFirstRunHint = useAppStore((s) => s.dismissFirstRunHint);
  const syncLiveCwdsAndPersist = useAppStore((s) => s.syncLiveCwdsAndPersist);
  const syncSubprocesses = useAppStore((s) => s.syncSubprocesses);
  const sleepIdleTabsIfNeeded = useAppStore((s) => s.sleepIdleTabsIfNeeded);
  const checkForUpdates = useAppStore((s) => s.checkForUpdates);

  useEffect(() => {
    void bootstrap();
  }, [bootstrap]);

  // Check for new GitHub Releases shortly after startup and every 10 minutes in the background.
  useEffect(() => {
    if (!isTauriRuntime()) return;
    const startupTimer = window.setTimeout(() => {
      void checkForUpdates(false);
    }, 2_000);
    const intervalTimer = window.setInterval(() => {
      void checkForUpdates(false);
    }, 10 * 60_000);

    return () => {
      window.clearTimeout(startupTimer);
      window.clearInterval(intervalTimer);
    };
  }, [checkForUpdates]);

  // Periodically snapshot live process CWDs (Win32 PEB fallback) and flush right before window close.
  useEffect(() => {
    if (!isTauriRuntime()) return;

    const timer = window.setInterval(() => {
      void syncLiveCwdsAndPersist();
    }, 15_000);

    const subprocTimer = window.setInterval(() => {
      void syncSubprocesses();
    }, 750);

    const sleepTimer = window.setInterval(() => {
      void sleepIdleTabsIfNeeded();
    }, 30_000);

    let unlisten: (() => void) | undefined;
    let closing = false;
    void getCurrentWindow()
      .onCloseRequested(async (event) => {
        if (closing) return;
        closing = true;
        event.preventDefault();
        try {
          await syncLiveCwdsAndPersist();
        } finally {
          await getCurrentWindow().destroy();
        }
      })
      .then((fn) => {
        unlisten = fn;
      })
      .catch(() => {});

    return () => {
      window.clearInterval(timer);
      window.clearInterval(subprocTimer);
      window.clearInterval(sleepTimer);
      if (unlisten) unlisten();
    };
  }, [syncLiveCwdsAndPersist, syncSubprocesses, sleepIdleTabsIfNeeded]);

  useEffect(() => {
    const toggleModal = (kind: "commandPalette" | "expose") =>
      setModal({ kind: modal.kind === kind ? "none" : kind });

    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === "Escape" && modal.kind !== "none") {
        setModal({ kind: "none" });
        return;
      }
      const shortcut = matchAppShortcut(e);
      // The focused pane handles its own search shortcut.
      if (!shortcut || shortcut === "findInTerminal") return;
      e.preventDefault();

      if (shortcut === "commandPalette" || shortcut === "expose") {
        toggleModal(shortcut);
        return;
      }
      const { fontSize } = useAppStore.getState().settings;
      if (shortcut === "toggleSidebar") toggleSidebar();
      else if (shortcut === "fontLarger") setFontSize(fontSize + 1);
      else if (shortcut === "fontSmaller") setFontSize(fontSize - 1);
      else if (shortcut === "fontReset") setFontSize(DEFAULT_SETTINGS.fontSize);
      if (modal.kind !== "none") return;

      if (shortcut === "nextTab") cycleTab(1);
      else if (shortcut === "previousTab") cycleTab(-1);
      // Holding the keys down must not open or close a series of tabs.
      if (e.repeat) return;
      if (shortcut === "newTab") void openNewTab();
      else if (shortcut === "closeTab") requestCloseTab();
      else if (shortcut === "duplicateTab") void duplicateTab();
      else if (shortcut === "togglePaneZoom") togglePaneZoom();
      else if (shortcut === "toggleBroadcast") toggleTabBroadcast();
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [
    modal.kind,
    setModal,
    toggleSidebar,
    setFontSize,
    cycleTab,
    openNewTab,
    duplicateTab,
    togglePaneZoom,
    toggleTabBroadcast,
  ]);

  // Hand the keyboard back to the terminal when a dialog closes.
  useEffect(() => {
    if (modal.kind === "none") focusActiveTerminal();
  }, [modal.kind]);

  const activeWorkspace = workspaces.find((w) => w.id === activeWorkspaceId);
  const activeTab = activeWorkspace?.tabs.find((t) => t.tabId === activeWorkspace.activeTabId);
  const activeTabPaneIds = activeTab ? collectPaneIds(activeTab.layout) : [];
  const rawZoomedId = activeTab ? zoomedPaneByTabId[activeTab.tabId] : undefined;
  const zoomedLeaf =
    activeTab && activeTabPaneIds.length > 1 && rawZoomedId && activeTabPaneIds.includes(rawZoomedId)
      ? findPaneLeaf(activeTab.layout, rawZoomedId)
      : null;
  const activeBroadcastPaneIds =
    activeTab && activeTabPaneIds.length > 1
      ? (broadcastPaneIdsByTabId[activeTab.tabId] ?? []).filter((id) => activeTabPaneIds.includes(id))
      : [];
  const focusedPane = focusedPaneId ? panes[focusedPaneId] : undefined;
  const isTerminalTranslucent =
    settings.backdropEffect !== "none" ||
    settings.terminalOpacity < 0.99 ||
    settings.translucentChrome;
  const isChromeTranslucent = settings.translucentChrome;
  const chromeAlpha = isChromeTranslucent
    ? Math.max(0.25, Math.min(0.88, settings.terminalOpacity))
    : 1;

  return (
    <div
      className={`app-shell ${isTerminalTranslucent ? "translucent-terminal" : ""} ${isChromeTranslucent ? "translucent-chrome" : ""}`}
      style={{ "--chrome-alpha": chromeAlpha.toFixed(2) } as React.CSSProperties}
    >
      {!focusMode && <TabBar />}

      <div className="main-body">
        {!focusMode && <Sidebar />}

        <main className="workspace-area">
          {settings.showShellSyntaxHints && !firstRunHintDismissed && focusedPane && !focusMode && (
            <div className="syntax-banner">
              <span>
                <strong>Real Shell Mode ({focusedPane.profileName}):</strong>{" "}
                {shellSyntaxHint(focusedPane.shell)}
              </span>
              <button
                className="btn-icon"
                title="Hide shell syntax hint"
                onClick={dismissFirstRunHint}
              >
                <X size={13} />
              </button>
            </div>
          )}

          {activeBroadcastPaneIds.length > 1 && !focusMode && (
            <div className="broadcast-banner">
              <span style={{ display: "inline-flex", alignItems: "center", gap: 6 }}>
                <Radio size={13} />
                <strong>Broadcast Input Active:</strong>
                <span>Typing is mirrored across {activeBroadcastPaneIds.length} synced panes.</span>
              </span>
              <button
                className="btn-secondary"
                style={{ padding: "2px 8px", fontSize: 11 }}
                onClick={toggleTabBroadcast}
              >
                Stop Broadcast (Ctrl+Shift+B)
              </button>
            </div>
          )}

          <div className="pane-stage">
            {activeTab ? (
              zoomedLeaf ? (
                <>
                  <TerminalPane
                    key={zoomedLeaf.paneId}
                    paneId={zoomedLeaf.paneId}
                    profileId={zoomedLeaf.profileId}
                    initialTheme={zoomedLeaf.theme}
                  />
                  <button
                    className="pane-zoom-pill"
                    title={`Restore all ${activeTabPaneIds.length} split panes (Ctrl+Shift+Z)`}
                    onClick={() => togglePaneZoom(zoomedLeaf.paneId)}
                  >
                    <Minimize2 size={12} />
                    <span>Zoomed (1 of {activeTabPaneIds.length}) · Ctrl+Shift+Z</span>
                  </button>
                </>
              ) : (
                <SplitTreeView key={activeTab.tabId} node={activeTab.layout} />
              )
            ) : bootstrapError ? (
              <div className="empty-state" role="alert">
                <AppLogo size={44} />
                <div className="empty-state-title">Your saved workspaces could not be loaded</div>
                <div className="mono empty-state-detail">{bootstrapError}</div>
                <div>The saved files have not been changed, and nothing is saved until this is fixed.</div>
                <button className="btn-primary" onClick={() => void bootstrap()}>
                  Try Again
                </button>
              </div>
            ) : (
              <div className="empty-state">
                <AppLogo size={44} />
                <div className="empty-state-title">No open terminal tabs</div>
                <div>Choose a native Windows shell from the sidebar or start your default shell.</div>
                <button className="btn-primary" onClick={() => void openNewTab()}>
                  <Plus size={14} /> Open Default Shell
                </button>
              </div>
            )}

            {focusMode && (
              <button
                className="btn-secondary focus-exit-btn"
                title="Exit Focus Mode"
                onClick={toggleFocusMode}
              >
                <Minimize2 size={13} />
                <span>Exit Focus</span>
              </button>
            )}
          </div>
        </main>
      </div>

      {!focusMode && <StatusBar />}

      {modal.kind === "commandPalette" && <CommandPalette />}
      {modal.kind === "expose" && <ExposeModal />}
      {modal.kind === "envInspector" && (
        <EnvironmentInspectorModal
          initialMode={modal.initialMode}
          initialTab={modal.initialTab}
          profileId={modal.profileId}
        />
      )}
      {modal.kind === "doctor" && <DoctorModal />}
      {modal.kind === "profileEditor" && <ProfileEditorModal initialProfileId={modal.profileId} />}
      {modal.kind === "settings" && <SettingsModal />}
    </div>
  );
};
