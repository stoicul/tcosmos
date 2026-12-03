import React, { useEffect } from "react";
import { getCurrentWindow } from "@tauri-apps/api/window";
import { Minimize2, Plus, X } from "lucide-react";
import { isTauriRuntime } from "./bridge/ipc";
import { shellSyntaxHint } from "./bridge/types";
import { CommandPalette } from "./components/CommandPalette";
import { Sidebar } from "./components/Sidebar";
import { StatusBar } from "./components/StatusBar";
import { TabBar } from "./components/TabBar";
import { DoctorModal } from "./features/diagnostics/DoctorModal";
import { EnvironmentInspectorModal } from "./features/diagnostics/EnvironmentInspectorModal";
import { ProfileEditorModal } from "./features/profiles/ProfileEditorModal";
import { SettingsModal } from "./features/settings/SettingsModal";
import { SplitTreeView } from "./features/workspaces/SplitTreeView";
import { useAppStore } from "./stores/appStore";

export const App: React.FC = () => {
  const bootstrap = useAppStore((s) => s.bootstrap);
  const workspaces = useAppStore((s) => s.workspaces);
  const activeWorkspaceId = useAppStore((s) => s.activeWorkspaceId);
  const focusedPaneId = useAppStore((s) => s.focusedPaneId);
  const panes = useAppStore((s) => s.panes);
  const settings = useAppStore((s) => s.settings);
  const focusMode = useAppStore((s) => s.focusMode);
  const modal = useAppStore((s) => s.modal);
  const firstRunHintDismissed = useAppStore((s) => s.firstRunHintDismissed);

  const openNewTab = useAppStore((s) => s.openNewTab);
  const duplicateTab = useAppStore((s) => s.duplicateTab);
  const setModal = useAppStore((s) => s.setModal);
  const toggleSidebar = useAppStore((s) => s.toggleSidebar);
  const toggleFocusMode = useAppStore((s) => s.toggleFocusMode);
  const dismissFirstRunHint = useAppStore((s) => s.dismissFirstRunHint);
  const syncLiveCwdsAndPersist = useAppStore((s) => s.syncLiveCwdsAndPersist);

  useEffect(() => {
    void bootstrap();
  }, [bootstrap]);

  // Periodically snapshot live process CWDs (Win32 PEB fallback) and flush right before window close.
  useEffect(() => {
    if (!isTauriRuntime()) return;

    const timer = window.setInterval(() => {
      void syncLiveCwdsAndPersist();
    }, 15_000);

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
      if (unlisten) unlisten();
    };
  }, [syncLiveCwdsAndPersist]);

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.ctrlKey && e.shiftKey && e.code === "KeyP") {
        e.preventDefault();
        setModal(modal.kind === "commandPalette" ? { kind: "none" } : { kind: "commandPalette" });
      } else if (e.ctrlKey && !e.shiftKey && !e.altKey && e.code === "KeyB") {
        e.preventDefault();
        toggleSidebar();
      } else if (e.ctrlKey && e.shiftKey && e.code === "KeyD") {
        e.preventDefault();
        void duplicateTab();
      } else if (e.key === "Escape" && modal.kind !== "none") {
        setModal({ kind: "none" });
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [modal.kind, setModal, toggleSidebar, duplicateTab]);

  const activeWorkspace = workspaces.find((w) => w.id === activeWorkspaceId);
  const activeTab = activeWorkspace?.tabs.find((t) => t.tabId === activeWorkspace.activeTabId);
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
      <div className="main-body">
        {!focusMode && <Sidebar />}

        <main className="workspace-area">
          {!focusMode && <TabBar />}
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

          <div className="pane-stage">
            {activeTab ? (
              <SplitTreeView key={activeTab.tabId} node={activeTab.layout} />
            ) : (
              <div
                style={{
                  flex: 1,
                  display: "flex",
                  flexDirection: "column",
                  alignItems: "center",
                  justifyContent: "center",
                  gap: 12,
                  color: "var(--text-secondary)",
                }}
              >
                <div style={{ fontSize: 16, fontWeight: 600, color: "var(--text-primary)" }}>
                  No open terminal tabs
                </div>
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
