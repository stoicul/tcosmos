import React, { useEffect, useMemo, useRef, useState } from "react";
import { Search, X } from "lucide-react";
import { TERMINAL_THEME_LIST, terminalRegistry } from "../features/terminal/terminalRegistry";
import { requestCloseTab } from "../features/workspaces/closeTabs";
import { DEFAULT_SETTINGS, useAppStore } from "../stores/appStore";

interface CommandItem {
  id: string;
  label: string;
  category: string;
  run: () => void;
}

export const CommandPalette: React.FC = () => {
  const profiles = useAppStore((s) => s.profiles);
  const workspaces = useAppStore((s) => s.workspaces);
  const activeWorkspaceId = useAppStore((s) => s.activeWorkspaceId);
  const panes = useAppStore((s) => s.panes);
  const focusedPaneId = useAppStore((s) => s.focusedPaneId);
  const openNewTab = useAppStore((s) => s.openNewTab);
  const duplicateTab = useAppStore((s) => s.duplicateTab);
  const cycleTab = useAppStore((s) => s.cycleTab);
  const setFontSize = useAppStore((s) => s.setFontSize);
  const sleepTab = useAppStore((s) => s.sleepTab);
  const wakeTab = useAppStore((s) => s.wakeTab);
  const sleepInactiveTabs = useAppStore((s) => s.sleepInactiveTabs);
  const splitActivePane = useAppStore((s) => s.splitActivePane);
  const switchWorkspace = useAppStore((s) => s.switchWorkspace);
  const setPaneTheme = useAppStore((s) => s.setPaneTheme);
  const setModal = useAppStore((s) => s.setModal);
  const toggleSidebar = useAppStore((s) => s.toggleSidebar);
  const toggleFocusMode = useAppStore((s) => s.toggleFocusMode);
  const togglePaneZoom = useAppStore((s) => s.togglePaneZoom);
  const toggleTabBroadcast = useAppStore((s) => s.toggleTabBroadcast);
  const settings = useAppStore((s) => s.settings);
  const updateSettings = useAppStore((s) => s.updateSettings);
  const updateStatus = useAppStore((s) => s.updateStatus);
  const checkForUpdates = useAppStore((s) => s.checkForUpdates);
  const installAvailableUpdate = useAppStore((s) => s.installAvailableUpdate);

  const [query, setQuery] = useState("");
  const [selectedIdx, setSelectedIdx] = useState(0);
  const listRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    listRef.current?.querySelector(".palette-item.selected")?.scrollIntoView({ block: "nearest" });
  }, [selectedIdx]);

  const items = useMemo<CommandItem[]>(() => {
    const list: CommandItem[] = [
      {
        id: "new-tab",
        label: "New Tab (Ctrl+Shift+T)",
        category: "Tab",
        run: () => void openNewTab(),
      },
      {
        id: "close-tab",
        label: "Close Active Tab (Ctrl+Shift+W)",
        category: "Tab",
        run: () => requestCloseTab(),
      },
      {
        id: "next-tab",
        label: "Next Tab (Ctrl+Tab)",
        category: "Tab",
        run: () => cycleTab(1),
      },
      {
        id: "previous-tab",
        label: "Previous Tab (Ctrl+Shift+Tab)",
        category: "Tab",
        run: () => cycleTab(-1),
      },
      {
        id: "duplicate-tab",
        label: "Duplicate Active Tab (Ctrl+Shift+D)",
        category: "Tab",
        run: () => void duplicateTab(),
      },
      {
        id: "sleep-wake-active-tab",
        label: (() => {
          const ws = workspaces.find((w) => w.id === activeWorkspaceId);
          const tab = ws?.tabs.find((t) => t.tabId === ws.activeTabId);
          if (!tab) return "Sleep Active Tab";
          const sleeping = tab.layout.type === "terminal"
            ? Boolean(panes[tab.layout.paneId]?.isSleeping)
            : Boolean(focusedPaneId && panes[focusedPaneId]?.isSleeping);
          return sleeping ? "Wake Active Tab" : "Sleep Active Tab";
        })(),
        category: "Tab",
        run: () => {
          const ws = workspaces.find((w) => w.id === activeWorkspaceId);
          const tab = ws?.tabs.find((t) => t.tabId === ws.activeTabId);
          if (!tab) return;
          const sleeping = focusedPaneId ? Boolean(panes[focusedPaneId]?.isSleeping) : false;
          if (sleeping) {
            wakeTab(tab.tabId);
          } else {
            void sleepTab(tab.tabId);
          }
        },
      },
      {
        id: "sleep-inactive-tabs",
        label: "Sleep All Idle Background Tabs",
        category: "Tab",
        run: () => void sleepInactiveTabs(),
      },
      {
        id: "split-right",
        label: "Split Active Pane Right (Horizontal)",
        category: "Layout",
        run: () => void splitActivePane("horizontal"),
      },
      {
        id: "split-down",
        label: "Split Active Pane Down (Vertical)",
        category: "Layout",
        run: () => void splitActivePane("vertical"),
      },
      {
        id: "toggle-sidebar",
        label: "Collapse / Expand Left Panel (Ctrl+B)",
        category: "View",
        run: () => toggleSidebar(),
      },
      {
        id: "font-larger",
        label: "Increase Font Size (Ctrl+=)",
        category: "View",
        run: () => setFontSize(settings.fontSize + 1),
      },
      {
        id: "font-smaller",
        label: "Decrease Font Size (Ctrl+-)",
        category: "View",
        run: () => setFontSize(settings.fontSize - 1),
      },
      {
        id: "font-reset",
        label: "Reset Font Size (Ctrl+0)",
        category: "View",
        run: () => setFontSize(DEFAULT_SETTINGS.fontSize),
      },
      {
        id: "toggle-focus",
        label: "Toggle Focus Mode",
        category: "View",
        run: () => toggleFocusMode(),
      },
      {
        id: "open-expose",
        label: "Open Workspace Exposé (Ctrl+Shift+O)",
        category: "View",
        run: () => setModal({ kind: "expose" }),
      },
      {
        id: "toggle-pane-zoom",
        label: "Toggle Pane Zoom (Ctrl+Shift+Z)",
        category: "Layout",
        run: () => togglePaneZoom(),
      },
      {
        id: "toggle-broadcast",
        label: "Toggle Broadcast Input / Sync Panes (Ctrl+Shift+B)",
        category: "Layout",
        run: () => toggleTabBroadcast(),
      },
      {
        id: "prev-prompt",
        label: "Jump to Previous Prompt (Ctrl+Shift+Up)",
        category: "Terminal",
        run: () => {
          if (focusedPaneId) terminalRegistry.jumpPreviousPrompt(focusedPaneId);
        },
      },
      {
        id: "next-prompt",
        label: "Jump to Next Prompt (Ctrl+Shift+Down)",
        category: "Terminal",
        run: () => {
          if (focusedPaneId) terminalRegistry.jumpNextPrompt(focusedPaneId);
        },
      },
      {
        id: "open-env",
        label: "Open Environment Inspector & Diff",
        category: "Diagnostics",
        run: () => setModal({ kind: "envInspector", initialMode: "inherit", initialTab: "vars" }),
      },
      {
        id: "open-doctor",
        label: "Open System Doctor (Read-Only Diagnostics)",
        category: "Diagnostics",
        run: () => setModal({ kind: "doctor" }),
      },
      {
        id: "new-profile",
        label: "Create New Custom Profile",
        category: "Profiles",
        run: () => setModal({ kind: "profileEditor", profileId: null }),
      },
      {
        id: "open-settings",
        label: "Open Settings (Themes & Transparency)",
        category: "Settings",
        run: () => setModal({ kind: "settings" }),
      },
      {
        id: "toggle-snowfall",
        label:
          settings.ambientEffect === "snowfall"
            ? "Ambient Effect: Disable Snowfall"
            : "Ambient Effect: Enable Snowfall",
        category: "Appearance",
        run: () =>
          void updateSettings({
            ambientEffect: settings.ambientEffect === "snowfall" ? "none" : "snowfall",
          }),
      },
      {
        id: "check-updates",
        label: "Check for Updates",
        category: "App",
        run: () => void checkForUpdates(true),
      },
    ];

    const availableRelease =
      updateStatus.kind === "available" || updateStatus.kind === "failed"
        ? updateStatus.release
        : null;
    if (availableRelease) {
      list.unshift({
        id: "install-update",
        label: `Update Available: Install v${availableRelease.version} & Restart`,
        category: "App",
        run: () => void installAvailableUpdate(),
      });
    }

    for (const t of TERMINAL_THEME_LIST) {
      list.push({
        id: `new-tab-theme-${t.id}`,
        label: `New Tab with Theme: ${t.label}`,
        category: "Color Profile",
        run: () => void openNewTab(undefined, null, t.id),
      });
      if (focusedPaneId) {
        list.push({
          id: `apply-theme-${t.id}`,
          label: `Apply Color Theme to Active Terminal: ${t.label}`,
          category: "Color Profile",
          run: () => setPaneTheme(focusedPaneId, t.id),
        });
      }
    }

    for (const p of profiles) {
      if (!p.available) continue;
      list.push({
        id: `launch-${p.id}`,
        label: `New Tab: ${p.name}`,
        category: "Shell",
        run: () => void openNewTab(p.id),
      });
      list.push({
        id: `split-${p.id}`,
        label: `Split Right: ${p.name}`,
        category: "Shell",
        run: () => void splitActivePane("horizontal", p.id),
      });
    }

    for (const w of workspaces) {
      list.push({
        id: `ws-${w.id}`,
        label: `Switch Workspace: ${w.name}`,
        category: "Workspace",
        run: () => void switchWorkspace(w.id),
      });
    }

    return list;
  }, [
    profiles,
    workspaces,
    activeWorkspaceId,
    panes,
    focusedPaneId,
    settings.ambientEffect,
    settings.fontSize,
    updateStatus,
    checkForUpdates,
    installAvailableUpdate,
  ]);

  const filtered = items.filter(
    (it) =>
      it.label.toLowerCase().includes(query.trim().toLowerCase()) ||
      it.category.toLowerCase().includes(query.trim().toLowerCase()),
  );

  const execute = (item: CommandItem | undefined) => {
    if (!item) return;
    setModal({ kind: "none" });
    item.run();
  };

  return (
    <div className="modal-backdrop" onClick={() => setModal({ kind: "none" })}>
      <div
        className="modal-box narrow"
        onClick={(e) => e.stopPropagation()}
        role="dialog"
        aria-label="Command Palette"
      >
        <div className="modal-header" style={{ padding: "10px 14px" }}>
          <Search size={15} color="var(--text-muted)" />
          <input
            autoFocus
            placeholder="Type a command, color theme, shell profile, or workspace..."
            value={query}
            onChange={(e) => {
              setQuery(e.target.value);
              setSelectedIdx(0);
            }}
            onKeyDown={(e) => {
              if (e.key === "ArrowDown") {
                e.preventDefault();
                setSelectedIdx((i) => Math.max(0, Math.min(filtered.length - 1, i + 1)));
              } else if (e.key === "ArrowUp") {
                e.preventDefault();
                setSelectedIdx((i) => Math.max(0, i - 1));
              } else if (e.key === "Enter") {
                e.preventDefault();
                execute(filtered[selectedIdx]);
              } else if (e.key === "Escape") {
                setModal({ kind: "none" });
              }
            }}
            style={{
              flex: 1,
              background: "transparent",
              border: "none",
              outline: "none",
              fontSize: 13,
            }}
          />
          <button className="btn-icon" title="Close (Esc)" onClick={() => setModal({ kind: "none" })}>
            <X size={15} />
          </button>
        </div>

        <div ref={listRef} className="modal-body" style={{ padding: 8, maxHeight: 380, gap: 2 }}>
          {filtered.length === 0 ? (
            <div style={{ padding: 14, color: "var(--text-muted)", textAlign: "center" }}>
              No matching commands
            </div>
          ) : (
            filtered.map((item, idx) => (
              <button
                key={item.id}
                className={`palette-item ${idx === selectedIdx ? "selected" : ""}`}
                onMouseMove={() => setSelectedIdx(idx)}
                onClick={() => execute(item)}
              >
                <span>{item.label}</span>
                <span className="shell-badge">{item.category}</span>
              </button>
            ))
          )}
        </div>
      </div>
    </div>
  );
};
