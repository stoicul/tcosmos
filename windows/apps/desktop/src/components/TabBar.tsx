import React, { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import {
  AlertTriangle,
  ArrowDownCircle,
  ChevronDown,
  Columns,
  CopyPlus,
  Edit3,
  LayoutGrid,
  Loader2,
  Maximize2,
  Minus,
  Moon,
  Pin,
  Plus,
  Radio,
  Rows,
  Settings,
  Sliders,
  X,
  Zap,
} from "lucide-react";
import { shellShortBadge, type BackdropEffect } from "../bridge/types";
import { OscProgressBar } from "../features/terminal/OscProgressBar";
import { formatProgressBadge, mostProminentProgress } from "../features/terminal/oscProgress";
import { getThemePreset, TERMINAL_THEME_LIST } from "../features/terminal/terminalRegistry";
import { collectPaneIds, findPaneLeaf } from "../features/workspaces/layoutTree";
import { requestCloseOtherTabs, requestCloseTab } from "../features/workspaces/closeTabs";
import { focusActiveTerminal, folderNameFromPath, useAppStore } from "../stores/appStore";
import { AppLogo } from "./AppLogo";

interface ContextMenuState {
  tabId: string;
  top: number;
  left: number;
}

export const TabBar: React.FC = () => {
  const workspaces = useAppStore((s) => s.workspaces);
  const activeWorkspaceId = useAppStore((s) => s.activeWorkspaceId);
  const profiles = useAppStore((s) => s.profiles);
  const panes = useAppStore((s) => s.panes);
  const zoomedPaneByTabId = useAppStore((s) => s.zoomedPaneByTabId);
  const broadcastPaneIdsByTabId = useAppStore((s) => s.broadcastPaneIdsByTabId);
  const settings = useAppStore((s) => s.settings);

  const selectTab = useAppStore((s) => s.selectTab);
  const openNewTab = useAppStore((s) => s.openNewTab);
  const duplicateTab = useAppStore((s) => s.duplicateTab);
  const reorderTabs = useAppStore((s) => s.reorderTabs);
  const togglePinTab = useAppStore((s) => s.togglePinTab);
  const sleepTab = useAppStore((s) => s.sleepTab);
  const wakeTab = useAppStore((s) => s.wakeTab);
  const renameTab = useAppStore((s) => s.renameTab);
  const setTabTheme = useAppStore((s) => s.setTabTheme);
  const splitSpecificPane = useAppStore((s) => s.splitSpecificPane);
  const updateSettings = useAppStore((s) => s.updateSettings);
  const setFontSize = useAppStore((s) => s.setFontSize);
  const setModal = useAppStore((s) => s.setModal);

  const [menuOpen, setMenuOpen] = useState(false);
  const [menuPos, setMenuPos] = useState<{ top: number; left: number }>({ top: 40, left: 100 });
  const [selectedThemeForNewTab, setSelectedThemeForNewTab] = useState<string>("");
  const [ctxMenu, setCtxMenu] = useState<ContextMenuState | null>(null);
  const [dragIndex, setDragIndex] = useState<number | null>(null);
  const [renamingId, setRenamingId] = useState<string | null>(null);
  const [renameText, setRenameText] = useState("");

  const triggerBtnRef = useRef<HTMLButtonElement | null>(null);
  const menuRef = useRef<HTMLDivElement | null>(null);
  const ctxMenuRef = useRef<HTMLDivElement | null>(null);
  const renameInputRef = useRef<HTMLInputElement | null>(null);
  const renameOriginalRef = useRef<string | null>(null);

  const ws = workspaces.find((w) => w.id === activeWorkspaceId);
  const tabs = ws?.tabs ?? [];

  useEffect(() => {
    if (!renamingId) return;
    const raf = requestAnimationFrame(() => {
      renameInputRef.current?.focus();
      renameInputRef.current?.select();
    });
    return () => cancelAnimationFrame(raf);
  }, [renamingId]);

  const startRenamingTab = (tabId: string, currentDisplayTitle: string) => {
    setCtxMenu(null);
    setMenuOpen(false);
    setRenameText(currentDisplayTitle);
    renameOriginalRef.current = currentDisplayTitle;
    setRenamingId(tabId);
  };

  const finishRenaming = (tabId: string, save: boolean) => {
    // Clearing the original also stops the blur that follows Enter or Escape from saving.
    const original = renameOriginalRef.current;
    renameOriginalRef.current = null;
    setRenamingId(null);
    // An unchanged name keeps the tab following its current folder.
    if (save && original !== null && renameText.trim() !== original) {
      renameTab(tabId, renameText);
    }
  };

  useEffect(() => {
    if (!menuOpen && !ctxMenu) return;
    const onMouseDown = (e: MouseEvent) => {
      const target = e.target as Node;
      if (
        menuOpen &&
        menuRef.current &&
        !menuRef.current.contains(target) &&
        triggerBtnRef.current &&
        !triggerBtnRef.current.contains(target)
      ) {
        setMenuOpen(false);
      }
      if (ctxMenu && ctxMenuRef.current && !ctxMenuRef.current.contains(target)) {
        setCtxMenu(null);
      }
    };
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        setMenuOpen(false);
        setCtxMenu(null);
      }
    };
    window.addEventListener("mousedown", onMouseDown);
    window.addEventListener("keydown", onKeyDown);
    return () => {
      window.removeEventListener("mousedown", onMouseDown);
      window.removeEventListener("keydown", onKeyDown);
    };
  }, [menuOpen, ctxMenu]);

  const toggleMenu = () => {
    setCtxMenu(null);
    if (!menuOpen && triggerBtnRef.current) {
      const rect = triggerBtnRef.current.getBoundingClientRect();
      const menuWidth = 290;
      const left = Math.max(8, Math.min(rect.left, window.innerWidth - menuWidth - 10));
      const top = Math.min(rect.bottom + 6, window.innerHeight - 120);
      setMenuPos({ top, left });
    }
    setMenuOpen((v) => !v);
  };

  const openTabContextMenu = (e: React.MouseEvent, tabId: string) => {
    e.preventDefault();
    e.stopPropagation();
    setMenuOpen(false);
    const menuWidth = 330;
    const estHeight = 450;
    const left = Math.max(8, Math.min(e.clientX, window.innerWidth - menuWidth - 10));
    const top = Math.max(8, Math.min(e.clientY + 4, window.innerHeight - estHeight - 10));
    setCtxMenu({ tabId, top, left });
  };

  const ctxTab = ctxMenu ? tabs.find((t) => t.tabId === ctxMenu.tabId) ?? null : null;
  const ctxPaneIds = ctxTab ? collectPaneIds(ctxTab.layout) : [];
  const ctxFirstPane = ctxPaneIds[0] ? panes[ctxPaneIds[0]] : undefined;
  const ctxCurrentTheme = ctxFirstPane?.theme ?? null;
  const ctxIsSleeping =
    ctxPaneIds.length > 0 && ctxPaneIds.every((id) => panes[id]?.isSleeping);

  return (
    <div className="tabbar-strip">
      <div className="tabbar-brand" title="Terminal Cosmos">
        <AppLogo size={26} />
      </div>
      <div className="tabbar-divider" />
      <div className="tabbar" role="tablist" aria-label="Terminal Tabs">
        {tabs.map((tab, idx) => {
          const isActive = tab.tabId === ws?.activeTabId;
          const paneIds = collectPaneIds(tab.layout);
          const isSleeping = paneIds.length > 0 && paneIds.every((id) => panes[id]?.isSleeping);
          const hasUnread = paneIds.some((id) => panes[id]?.unreadActivity);
          const firstPane = panes[paneIds[0]];
          const firstLeaf = paneIds[0] ? findPaneLeaf(tab.layout, paneIds[0]) : null;
          const fullPath = firstPane?.cwd
            ? firstPane.cwd.directory.kind === "windowsPath"
              ? firstPane.cwd.directory.path
              : `${firstPane.cwd.directory.distro}:${firstPane.cwd.directory.path}`
            : (firstLeaf?.cwd ?? null);
          const displayTitle = tab.customTitle
            ? tab.title
            : folderNameFromPath(fullPath) || tab.title;
          const tabProgress = mostProminentProgress(paneIds.map((id) => panes[id]?.progress));
          const isZoomed =
            paneIds.length > 1 &&
            Boolean(zoomedPaneByTabId[tab.tabId] && paneIds.includes(zoomedPaneByTabId[tab.tabId]));
          const isBroadcasting =
            paneIds.length > 1 &&
            (broadcastPaneIdsByTabId[tab.tabId] ?? []).filter((id) => paneIds.includes(id)).length > 1;
          const tabPorts = Array.from(
            new Set(paneIds.flatMap((id) => panes[id]?.listeningPorts ?? [])),
          ).sort((a, b) => a - b);
          const tabTooltip = [
            fullPath ?? "Double-click to rename · Right-click for theme & terminal settings",
            isSleeping ? "Sleeping to save memory & CPU (click to wake)" : null,
            tabPorts.length > 0 ? `Listening: ${tabPorts.map((p) => `:${p}`).join(", ")}` : null,
            isBroadcasting ? "Broadcast input active" : null,
            tabProgress ? `Progress: ${formatProgressBadge(tabProgress)}` : null,
          ]
            .filter(Boolean)
            .join("\n");

          return (
            <div
              key={tab.tabId}
              role="tab"
              aria-selected={isActive}
              title={tabTooltip}
              draggable
              onDragStart={() => setDragIndex(idx)}
              onDragOver={(e) => e.preventDefault()}
              onDrop={() => {
                if (dragIndex !== null && dragIndex !== idx) {
                  reorderTabs(dragIndex, idx);
                }
                setDragIndex(null);
              }}
              className={`tab-item ${isActive ? "active" : ""} ${isSleeping ? "sleeping" : ""}`}
              tabIndex={0}
              onClick={() => selectTab(tab.tabId)}
              onKeyDown={(e) => {
                if (e.target !== e.currentTarget) return;
                if (e.key === "Enter" || e.key === " ") {
                  e.preventDefault();
                  selectTab(tab.tabId);
                }
              }}
              onMouseDown={(e) => {
                // Middle click closes the tab, so keep it from starting auto-scroll.
                if (e.button === 1) e.preventDefault();
              }}
              onAuxClick={(e) => {
                if (e.button === 1) requestCloseTab(tab.tabId);
              }}
              onContextMenu={(e) => openTabContextMenu(e, tab.tabId)}
              onDoubleClick={(e) => {
                e.stopPropagation();
                startRenamingTab(tab.tabId, displayTitle);
              }}
            >
              {isSleeping ? (
                <span title="Sleeping tab" className="tab-sleep-icon">
                  <Moon size={11} />
                </span>
              ) : (
                <span
                  className="tab-accent"
                  style={{ background: tab.color ?? "#38bdf8" }}
                />
              )}
              {tab.pinned && (
                <span title="Pinned tab" style={{ display: "inline-flex", alignItems: "center" }}>
                  <Pin size={11} />
                </span>
              )}
              {isZoomed && (
                <span
                  title="Pane zoomed in this tab"
                  style={{ display: "inline-flex", alignItems: "center", color: "var(--accent)" }}
                >
                  <Maximize2 size={10} />
                </span>
              )}
              {isBroadcasting && (
                <span
                  title="Broadcast input active in this tab"
                  style={{ display: "inline-flex", alignItems: "center", color: "var(--warning, #fbbf24)" }}
                >
                  <Radio size={10} />
                </span>
              )}
              {renamingId === tab.tabId ? (
                <input
                  ref={renameInputRef}
                  value={renameText}
                  onChange={(e) => setRenameText(e.target.value)}
                  aria-label="Tab name"
                  onBlur={() => finishRenaming(tab.tabId, true)}
                  onKeyDown={(e) => {
                    e.stopPropagation();
                    if (e.key === "Enter" || e.key === "Escape") {
                      e.preventDefault();
                      finishRenaming(tab.tabId, e.key === "Enter");
                      focusActiveTerminal();
                    }
                  }}
                  onClick={(e) => e.stopPropagation()}
                  onMouseDown={(e) => e.stopPropagation()}
                  style={{
                    width: 120,
                    background: "var(--bg-elevated)",
                    border: "1px solid var(--accent)",
                    borderRadius: 4,
                    padding: "1px 5px",
                    fontSize: 12,
                  }}
                />
              ) : (
                <span className="tab-title">
                  {displayTitle}
                  {paneIds.length > 1 ? ` (${paneIds.length})` : ""}
                </span>
              )}
              {hasUnread && <span className="tab-unread-dot" title="Unread output" />}
              <button
                className="btn-icon tab-action-btn"
                style={{ padding: 2 }}
                title="Duplicate tab (Ctrl+Shift+D)"
                onClick={(e) => {
                  e.stopPropagation();
                  void duplicateTab(tab.tabId);
                }}
              >
                <CopyPlus size={11} />
              </button>
              {!tab.pinned && (
                <button
                  className="tab-close"
                  title="Close tab (Ctrl+Shift+W)"
                  aria-label={`Close ${tab.title}`}
                  onClick={(e) => {
                    e.stopPropagation();
                    requestCloseTab(tab.tabId);
                  }}
                >
                  <X size={12} />
                </button>
              )}
              {tabProgress && (
                <OscProgressBar progress={tabProgress} accentColor={tab.color ?? "#38bdf8"} />
              )}
            </div>
          );
        })}

        <div style={{ display: "inline-flex", alignItems: "center", gap: 2, flexShrink: 0 }}>
          <button
            className="btn-icon"
            title="New tab with default profile (Ctrl+Shift+T)"
            onClick={() => void openNewTab()}
          >
            <Plus size={14} />
          </button>
          <button
            ref={triggerBtnRef}
            className="btn-icon"
            title="New tab with shell & color theme..."
            onClick={toggleMenu}
          >
            <ChevronDown size={13} />
          </button>
        </div>
      </div>

      <UpdatePill />

      <div className="tabbar-tools">
        <button
          className="btn-icon"
          title="Workspace Exposé (Ctrl+Shift+O)"
          onClick={() => setModal({ kind: "expose" })}
        >
          <LayoutGrid size={13} />
        </button>
      </div>

      {/* Portaled New Tab Dropdown */}
      {menuOpen &&
        createPortal(
          <div
            ref={menuRef}
            className="dropdown-menu portal-dropdown new-tab-menu"
            style={{ top: menuPos.top, left: menuPos.left }}
          >
            <div className="dropdown-section-title">Color Profile</div>
            <div className="new-tab-theme-select-row">
              {(() => {
                const preview = getThemePreset(selectedThemeForNewTab || settings.theme);
                return (
                  <span
                    className="theme-dot-preview"
                    style={{
                      background: preview.swatchBg,
                      color: preview.swatchFg,
                      borderColor: preview.swatchAccent,
                      width: 24,
                      height: 22,
                      fontSize: 10,
                    }}
                  >
                    &gt;_
                  </span>
                );
              })()}
              <select
                aria-label="New tab color profile"
                value={selectedThemeForNewTab}
                onChange={(e) => setSelectedThemeForNewTab(e.target.value)}
                className="new-tab-theme-select"
              >
                <option value="">Default ({getThemePreset(settings.theme).label})</option>
                <optgroup label="macOS Classic">
                  {TERMINAL_THEME_LIST.filter((t) => t.group === "macOS Classic").map((t) => (
                    <option key={t.id} value={t.id}>
                      {t.label}
                    </option>
                  ))}
                </optgroup>
                <optgroup label="Developer">
                  {TERMINAL_THEME_LIST.filter((t) => t.group === "Developer").map((t) => (
                    <option key={t.id} value={t.id}>
                      {t.label}
                    </option>
                  ))}
                </optgroup>
              </select>
            </div>

            <div className="dropdown-section-title" style={{ marginTop: 6 }}>
              Launch Shell Tab
            </div>
            {profiles.map((p) => (
              <button
                key={p.id}
                className="sidebar-item"
                disabled={!p.available}
                onClick={() => {
                  setMenuOpen(false);
                  void openNewTab(p.id, null, selectedThemeForNewTab || null);
                }}
              >
                <span className="sidebar-item-main">
                  <span
                    className="tab-accent"
                    style={{ background: p.appearance.accentColor ?? "#38bdf8" }}
                  />
                  <span className="shell-badge">{shellShortBadge(p.shell)}</span>
                  <span className="sidebar-item-label">{p.name}</span>
                </span>
              </button>
            ))}

            {ws?.activeTabId && (
              <>
                <div style={{ borderTop: "1px solid var(--border)", margin: "4px 0" }} />
                <button
                  className="sidebar-item"
                  onClick={() => {
                    setMenuOpen(false);
                    void duplicateTab();
                  }}
                >
                  <span className="sidebar-item-main">
                    <CopyPlus size={13} />
                    <span>Duplicate Active Tab</span>
                  </span>
                  <span className="kbd">Ctrl+Shift+D</span>
                </button>
              </>
            )}
          </div>,
          document.body,
        )}

      {/* Portaled Right-Click Tab Context Menu */}
      {ctxMenu &&
        ctxTab &&
        createPortal(
          <div
            ref={ctxMenuRef}
            className="dropdown-menu portal-dropdown tab-context-menu"
            style={{ top: ctxMenu.top, left: ctxMenu.left }}
            onContextMenu={(e) => e.preventDefault()}
          >
            <div className="dropdown-section-title">Tab Actions — {ctxTab.title}</div>

            <div className="ctx-action-grid">
              <button
                className="sidebar-item"
                onClick={() => {
                  const curTitle = ctxTab.customTitle
                    ? ctxTab.title
                    : ctxFirstPane?.dynamicTitle || ctxTab.title;
                  startRenamingTab(ctxTab.tabId, curTitle);
                }}
              >
                <span className="sidebar-item-main">
                  <Edit3 size={12} />
                  <span>Rename</span>
                </span>
              </button>
              <button
                className="sidebar-item"
                onClick={() => {
                  setCtxMenu(null);
                  void duplicateTab(ctxTab.tabId);
                }}
              >
                <span className="sidebar-item-main">
                  <CopyPlus size={12} />
                  <span>Duplicate</span>
                </span>
              </button>
              <button
                className="sidebar-item"
                onClick={() => {
                  setCtxMenu(null);
                  selectTab(ctxTab.tabId);
                  if (ctxPaneIds[0]) {
                    void splitSpecificPane(ctxPaneIds[0], "horizontal");
                  }
                }}
              >
                <span className="sidebar-item-main">
                  <Columns size={12} />
                  <span>Split Right</span>
                </span>
              </button>
              <button
                className="sidebar-item"
                onClick={() => {
                  setCtxMenu(null);
                  selectTab(ctxTab.tabId);
                  if (ctxPaneIds[0]) {
                    void splitSpecificPane(ctxPaneIds[0], "vertical");
                  }
                }}
              >
                <span className="sidebar-item-main">
                  <Rows size={12} />
                  <span>Split Down</span>
                </span>
              </button>
              <button
                className="sidebar-item"
                onClick={() => {
                  togglePinTab(ctxTab.tabId);
                  setCtxMenu(null);
                }}
              >
                <span className="sidebar-item-main">
                  <Pin size={12} />
                  <span>{ctxTab.pinned ? "Unpin Tab" : "Pin Tab"}</span>
                </span>
              </button>
              <button
                className="sidebar-item"
                onClick={() => {
                  const id = ctxTab.tabId;
                  setCtxMenu(null);
                  if (ctxIsSleeping) {
                    wakeTab(id);
                  } else {
                    void sleepTab(id);
                  }
                }}
              >
                <span className="sidebar-item-main">
                  {ctxIsSleeping ? <Zap size={12} /> : <Moon size={12} />}
                  <span>{ctxIsSleeping ? "Wake Tab" : "Sleep Tab"}</span>
                </span>
              </button>
              {ctxFirstPane && (
                <button
                  className="sidebar-item"
                  onClick={() => {
                    setCtxMenu(null);
                    setModal({ kind: "profileEditor", profileId: ctxFirstPane.profileId });
                  }}
                >
                  <span className="sidebar-item-main">
                    <Sliders size={12} />
                    <span>Edit Profile</span>
                  </span>
                </button>
              )}
            </div>

            <div className="ctx-sep" />
            <div className="dropdown-section-title">Color Theme (This Tab)</div>
            <div className="theme-swatch-picker">
              <button
                className={`theme-swatch-pill ${!ctxCurrentTheme ? "selected" : ""}`}
                onClick={() => setTabTheme(ctxTab.tabId, null)}
              >
                <span>App Default</span>
              </button>
              {TERMINAL_THEME_LIST.map((t) => (
                <button
                  key={t.id}
                  className={`theme-swatch-pill ${ctxCurrentTheme === t.id ? "selected" : ""}`}
                  title={t.label}
                  onClick={() => setTabTheme(ctxTab.tabId, t.id)}
                >
                  <span
                    className="theme-dot-preview"
                    style={{
                      background: t.swatchBg,
                      color: t.swatchFg,
                      borderColor: t.swatchAccent,
                    }}
                  >
                    A
                  </span>
                  <span>{t.label.replace(" (macOS)", "")}</span>
                </button>
              ))}
            </div>

            <div className="ctx-sep" />
            <div className="dropdown-section-title">Terminal Window Settings</div>

            <div className="ctx-settings-box">
              <div className="ctx-setting-row">
                <span>Font Size</span>
                <div style={{ display: "inline-flex", alignItems: "center", gap: 6 }}>
                  <button
                    className="btn-secondary"
                    title="Decrease font size (Ctrl+-)"
                    style={{ padding: "2px 6px" }}
                    onClick={() => setFontSize(settings.fontSize - 1)}
                  >
                    <Minus size={11} />
                  </button>
                  <span className="mono" style={{ minWidth: 32, textAlign: "center" }}>
                    {settings.fontSize}px
                  </span>
                  <button
                    className="btn-secondary"
                    title="Increase font size (Ctrl+=)"
                    style={{ padding: "2px 6px" }}
                    onClick={() => setFontSize(settings.fontSize + 1)}
                  >
                    <Plus size={11} />
                  </button>
                </div>
              </div>

              <div className="ctx-setting-row">
                <span>
                  Background Opacity <strong className="mono">{Math.round(settings.terminalOpacity * 100)}%</strong>
                </span>
                <input
                  type="range"
                  min={35}
                  max={100}
                  step={2}
                  value={Math.round(settings.terminalOpacity * 100)}
                  onChange={(e) =>
                    void updateSettings({
                      terminalOpacity: Number(e.target.value) / 100,
                      appOpacity: 1.0,
                    })
                  }
                  style={{ width: 120 }}
                />
              </div>

              <div className="ctx-setting-row">
                <span>Glass Backdrop</span>
                <select
                  value={settings.backdropEffect}
                  onChange={(e) => {
                    const effect = e.target.value as BackdropEffect;
                    const patch: Partial<typeof settings> = {
                      backdropEffect: effect,
                      appOpacity: 1.0,
                    };
                    if (effect !== "none" && settings.terminalOpacity >= 0.99) {
                      patch.terminalOpacity = 0.8;
                    }
                    void updateSettings(patch);
                  }}
                  style={{
                    background: "var(--bg-root)",
                    border: "1px solid var(--border-strong)",
                    borderRadius: 5,
                    padding: "2px 6px",
                    fontSize: 11,
                  }}
                >
                  <option value="none">None (Clear)</option>
                  <option value="acrylic">Acrylic Blur</option>
                  <option value="mica">Mica</option>
                  <option value="tabbed">Tabbed</option>
                </select>
              </div>
            </div>

            <div className="ctx-sep" />
            <div style={{ display: "flex", flexDirection: "column", gap: 2 }}>
              <button
                className="sidebar-item"
                onClick={() => {
                  setCtxMenu(null);
                  setModal({ kind: "settings" });
                }}
              >
                <span className="sidebar-item-main">
                  <Settings size={12} />
                  <span>All Terminal &amp; App Settings...</span>
                </span>
              </button>
              {tabs.length > 1 && (
                <button
                  className="sidebar-item"
                  onClick={() => {
                    setCtxMenu(null);
                    requestCloseOtherTabs(ctxTab.tabId);
                  }}
                >
                  <span className="sidebar-item-main">
                    <X size={12} />
                    <span>Close Other Tabs</span>
                  </span>
                </button>
              )}
              {!ctxTab.pinned && (
                <button
                  className="sidebar-item"
                  style={{ color: "var(--danger)" }}
                  onClick={() => {
                    setCtxMenu(null);
                    requestCloseTab(ctxTab.tabId);
                  }}
                >
                  <span className="sidebar-item-main">
                    <X size={12} />
                    <span>Close Tab</span>
                  </span>
                </button>
              )}
            </div>
          </div>,
          document.body,
        )}
    </div>
  );
};

const UpdatePill: React.FC = () => {
  const updateStatus = useAppStore((s) => s.updateStatus);
  const installAvailableUpdate = useAppStore((s) => s.installAvailableUpdate);

  if (updateStatus.kind === "available") {
    return (
      <button
        className="update-pill available"
        title={`New release ${updateStatus.release.tagName} is available. Click to download, install, and restart.`}
        onClick={() => void installAvailableUpdate()}
      >
        <ArrowDownCircle size={12} />
        <span>Update available · v{updateStatus.release.version}</span>
      </button>
    );
  }

  if (updateStatus.kind === "downloading") {
    const pct =
      updateStatus.progress != null ? Math.round(updateStatus.progress * 100) : null;
    return (
      <div
        className="update-pill downloading"
        title={`Downloading ${updateStatus.release.assetName} in the background...`}
      >
        <span
          className="update-pill-fill"
          style={{ width: `${pct ?? 35}%` }}
        />
        <Loader2 size={12} className="spin-icon" />
        <span className="mono" style={{ position: "relative" }}>
          Updating v{updateStatus.release.version} ({pct != null ? `${pct}%` : "..."})
        </span>
      </div>
    );
  }

  if (updateStatus.kind === "extracting" || updateStatus.kind === "installing") {
    return (
      <div className="update-pill installing">
        <Loader2 size={12} className="spin-icon" />
        <span>
          {updateStatus.kind === "extracting"
            ? `Unpacking v${updateStatus.release.version}...`
            : `Installing v${updateStatus.release.version} & restarting...`}
        </span>
      </div>
    );
  }

  if (updateStatus.kind === "failed" && updateStatus.release) {
    return (
      <button
        className="update-pill failed"
        title={`Update failed: ${updateStatus.message}. Click to retry.`}
        onClick={() => void installAvailableUpdate()}
      >
        <AlertTriangle size={12} />
        <span>Update failed · Retry v{updateStatus.release.version}</span>
      </button>
    );
  }

  return null;
};
