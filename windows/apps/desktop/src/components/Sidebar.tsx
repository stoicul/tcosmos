import React, { useState } from "react";
import {
  Activity,
  Columns,
  Edit3,
  FolderKanban,
  Layers,
  Maximize2,
  Minimize2,
  PanelLeftClose,
  PanelLeftOpen,
  Plus,
  RefreshCw,
  Search,
  Settings,
  Trash2,
} from "lucide-react";
import { shellShortBadge } from "../bridge/types";
import { useAppStore } from "../stores/appStore";

export const Sidebar: React.FC = () => {
  const settings = useAppStore((s) => s.settings);
  const focusMode = useAppStore((s) => s.focusMode);
  const workspaces = useAppStore((s) => s.workspaces);
  const activeWorkspaceId = useAppStore((s) => s.activeWorkspaceId);
  const profiles = useAppStore((s) => s.profiles);
  const defaultProfileId = useAppStore((s) => s.defaultProfileId);

  const createWorkspace = useAppStore((s) => s.createWorkspace);
  const switchWorkspace = useAppStore((s) => s.switchWorkspace);
  const deleteWorkspace = useAppStore((s) => s.deleteWorkspace);
  const openNewTab = useAppStore((s) => s.openNewTab);
  const splitActivePane = useAppStore((s) => s.splitActivePane);
  const refreshProfiles = useAppStore((s) => s.refreshProfiles);
  const setModal = useAppStore((s) => s.setModal);
  const toggleSidebar = useAppStore((s) => s.toggleSidebar);
  const toggleFocusMode = useAppStore((s) => s.toggleFocusMode);

  const [addingWs, setAddingWs] = useState(false);
  const [wsName, setWsName] = useState("");
  const [refreshing, setRefreshing] = useState(false);

  const handleCreateWs = async () => {
    if (!wsName.trim()) return;
    await createWorkspace(wsName.trim());
    setWsName("");
    setAddingWs(false);
  };

  const handleRefresh = async () => {
    setRefreshing(true);
    try {
      await refreshProfiles();
    } finally {
      setRefreshing(false);
    }
  };

  // Collapsed slim rail with all quick actions
  if (!settings.showSidebar) {
    return (
      <aside className="sidebar-collapsed-rail" aria-label="Collapsed Sidebar Rail">
        <div className="sidebar-collapsed-body">
          <button
            className="btn-icon"
            title="Expand Left Panel (Ctrl+B)"
            onClick={toggleSidebar}
          >
            <PanelLeftOpen size={15} />
          </button>
          <button
            className="btn-icon"
            title="New Default Shell Tab (Ctrl+Shift+T)"
            onClick={() => void openNewTab()}
          >
            <Plus size={15} />
          </button>
          <button
            className="btn-icon"
            title="Command Palette (Ctrl+Shift+P)"
            onClick={() => setModal({ kind: "commandPalette" })}
          >
            <Search size={14} />
          </button>
          <div style={{ width: 22, height: 1, background: "var(--border)", margin: "2px 0" }} />
          <div style={{ flex: 1 }} />
          <button
            className="btn-icon"
            title="Environment Inspector"
            onClick={() => setModal({ kind: "envInspector", initialMode: "inherit", initialTab: "vars" })}
          >
            <Layers size={14} />
          </button>
          <button
            className="btn-icon"
            title="System Doctor"
            onClick={() => setModal({ kind: "doctor" })}
          >
            <Activity size={14} />
          </button>
          <button
            className="btn-icon"
            title={focusMode ? "Exit Focus Mode" : "Focus Mode"}
            onClick={toggleFocusMode}
          >
            {focusMode ? <Minimize2 size={14} /> : <Maximize2 size={14} />}
          </button>
          <button
            className="btn-icon"
            title="Settings (Color Profiles & Transparency)"
            onClick={() => setModal({ kind: "settings" })}
          >
            <Settings size={14} />
          </button>
        </div>
      </aside>
    );
  }

  return (
    <aside className="sidebar" aria-label="Workspaces and Profiles">
      <div className="sidebar-top-group">
        <div className="sidebar-collapse-row">
          <div className="sidebar-brand-banner" title="Terminal Cosmos">
            <span className="sidebar-brand-title">Terminal Cosmos</span>
          </div>
          <div style={{ display: "inline-flex", alignItems: "center", gap: 2, flexShrink: 0 }}>
            <button
              className="btn-icon"
              title="Command Palette (Ctrl+Shift+P)"
              onClick={() => setModal({ kind: "commandPalette" })}
            >
              <Search size={13} />
            </button>
            <button
              className="btn-icon"
              title="Collapse Left Panel (Ctrl+B)"
              onClick={toggleSidebar}
            >
              <PanelLeftClose size={14} />
            </button>
          </div>
        </div>
      </div>

      <div>
        <div className="sidebar-section-header">
          <span>Workspaces</span>
          <button
            className="btn-icon"
            title="New Workspace"
            onClick={() => setAddingWs((v) => !v)}
          >
            <Plus size={13} />
          </button>
        </div>

        {addingWs && (
          <div style={{ display: "flex", gap: 4, padding: "2px 4px 6px" }}>
            <input
              autoFocus
              placeholder="Workspace name..."
              value={wsName}
              onChange={(e) => setWsName(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === "Enter") void handleCreateWs();
                if (e.key === "Escape") setAddingWs(false);
              }}
              style={{
                flex: 1,
                minWidth: 0,
                background: "var(--bg-root)",
                border: "1px solid var(--border-strong)",
                borderRadius: 5,
                padding: "4px 6px",
                fontSize: 12,
              }}
            />
            <button className="btn-primary" style={{ padding: "4px 7px" }} onClick={() => void handleCreateWs()}>
              Add
            </button>
          </div>
        )}

        <div className="sidebar-list">
          {workspaces.map((ws) => (
            <button
              key={ws.id}
              className={`sidebar-item ${ws.id === activeWorkspaceId ? "active" : ""}`}
              onClick={() => void switchWorkspace(ws.id)}
            >
              <span className="sidebar-item-main">
                <FolderKanban size={13} />
                <span className="sidebar-item-label">{ws.name}</span>
              </span>
              {workspaces.length > 1 && (
                <span className="sidebar-actions">
                  <span
                    className="btn-icon"
                    title="Delete workspace"
                    onClick={(e) => {
                      e.stopPropagation();
                      if (window.confirm(`Delete workspace "${ws.name}" and close its ${ws.tabs.length} tab(s)?`)) {
                        void deleteWorkspace(ws.id);
                      }
                    }}
                  >
                    <Trash2 size={12} />
                  </span>
                </span>
              )}
            </button>
          ))}
        </div>
      </div>

      <div>
        <div className="sidebar-section-header">
          <span>Shell Profiles</span>
          <div style={{ display: "flex", gap: 2 }}>
            <button
              className="btn-icon"
              title="Refresh native shell discovery"
              disabled={refreshing}
              onClick={() => void handleRefresh()}
            >
              <RefreshCw size={12} />
            </button>
            <button
              className="btn-icon"
              title="New Custom Profile"
              onClick={() => setModal({ kind: "profileEditor", profileId: null })}
            >
              <Plus size={13} />
            </button>
          </div>
        </div>

        <div className="sidebar-list">
          {profiles.map((p) => (
            <button
              key={p.id}
              className="sidebar-item"
              disabled={!p.available}
              title={
                p.available
                  ? `${p.name}\n${p.discoveredPath ?? ""}\nClick to open tab`
                  : p.unavailableReason ?? "Executable unavailable"
              }
              onClick={() => void openNewTab(p.id)}
            >
              <span className="sidebar-item-main">
                <span
                  className="tab-accent"
                  style={{ background: p.appearance.accentColor ?? "#38bdf8" }}
                />
                <span className="shell-badge">{shellShortBadge(p.shell)}</span>
                <span className="sidebar-item-label">
                  {p.name}
                  {p.id === defaultProfileId ? " ★" : ""}
                </span>
              </span>
              <span className="sidebar-actions">
                <span
                  className="btn-icon"
                  title="Split right with this profile"
                  onClick={(e) => {
                    e.stopPropagation();
                    void splitActivePane("horizontal", p.id);
                  }}
                >
                  <Columns size={12} />
                </span>
                <span
                  className="btn-icon"
                  title="Edit profile"
                  onClick={(e) => {
                    e.stopPropagation();
                    setModal({ kind: "profileEditor", profileId: p.id });
                  }}
                >
                  <Edit3 size={12} />
                </span>
              </span>
            </button>
          ))}
        </div>
      </div>

      <div style={{ marginTop: "auto", borderTop: "1px solid var(--border)", paddingTop: 10 }}>
        <div className="sidebar-section-header">
          <span>Tools &amp; App</span>
        </div>
        <div className="sidebar-list">
          <button
            className="sidebar-item"
            onClick={() => setModal({ kind: "envInspector", initialMode: "inherit", initialTab: "vars" })}
          >
            <span className="sidebar-item-main">
              <Layers size={13} />
              <span>Environment Inspector</span>
            </span>
          </button>
          <button className="sidebar-item" onClick={() => setModal({ kind: "doctor" })}>
            <span className="sidebar-item-main">
              <Activity size={13} />
              <span>System Doctor</span>
            </span>
          </button>
          <button className="sidebar-item" onClick={toggleFocusMode}>
            <span className="sidebar-item-main">
              {focusMode ? <Minimize2 size={13} /> : <Maximize2 size={13} />}
              <span>{focusMode ? "Exit Focus Mode" : "Focus Mode"}</span>
            </span>
          </button>
          <button className="sidebar-item" onClick={() => setModal({ kind: "settings" })}>
            <span className="sidebar-item-main">
              <Settings size={13} />
              <span>Settings</span>
            </span>
          </button>
        </div>
      </div>
    </aside>
  );
};
