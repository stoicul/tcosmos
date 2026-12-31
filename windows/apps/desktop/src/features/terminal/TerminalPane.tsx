import React, { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import {
  AlignLeft,
  ArrowDown,
  ArrowUp,
  CheckSquare,
  Clipboard,
  Columns,
  Copy,
  ExternalLink,
  Link2,
  Maximize2,
  Minimize2,
  Moon,
  Palette,
  Radio,
  RefreshCw,
  RotateCw,
  Rows,
  Search,
  Terminal,
  Trash2,
  X,
  Zap,
} from "lucide-react";
import { shellShortBadge } from "../../bridge/types";
import { focusActiveTerminal, useAppStore } from "../../stores/appStore";
import { LaunchFailurePanel } from "../diagnostics/LaunchFailurePanel";
import { collectPaneIds } from "../workspaces/layoutTree";
import { AmbientEffectOverlay } from "./AmbientEffectOverlay";
import { OscProgressBar } from "./OscProgressBar";
import { SubprocessLensOverlay } from "./SubprocessLensOverlay";
import type { CommandBlockSnapshot } from "./commandBlocks";
import { openExternalLink } from "./linksAndColors";
import { formatProgressBadge } from "./oscProgress";
import {
  getThemePreset,
  hexToRgba,
  TERMINAL_THEME_LIST,
  terminalRegistry,
} from "./terminalRegistry";

interface Props {
  paneId: string;
  profileId: string;
  initialTheme?: string | null;
}

export const TerminalPane: React.FC<Props> = ({ paneId, profileId, initialTheme }) => {
  const settings = useAppStore((s) => s.settings);
  const pane = useAppStore((s) => s.panes[paneId]);
  const profiles = useAppStore((s) => s.profiles);
  const focusedPaneId = useAppStore((s) => s.focusedPaneId);
  const focusPane = useAppStore((s) => s.focusPane);
  const startPaneSession = useAppStore((s) => s.startPaneSession);
  const splitSpecificPane = useAppStore((s) => s.splitSpecificPane);
  const closeSpecificPane = useAppStore((s) => s.closeSpecificPane);
  const setPaneTheme = useAppStore((s) => s.setPaneTheme);
  const setPaneTextColor = useAppStore((s) => s.setPaneTextColor);
  const togglePaneZoom = useAppStore((s) => s.togglePaneZoom);
  const togglePaneBroadcast = useAppStore((s) => s.togglePaneBroadcast);
  const wakeTabForPane = useAppStore((s) => s.wakeTabForPane);
  const workspaces = useAppStore((s) => s.workspaces);
  const activeWorkspaceId = useAppStore((s) => s.activeWorkspaceId);
  const zoomedPaneByTabId = useAppStore((s) => s.zoomedPaneByTabId);
  const broadcastPaneIdsByTabId = useAppStore((s) => s.broadcastPaneIdsByTabId);

  const hostRef = useRef<HTMLDivElement | null>(null);
  const startedRef = useRef(false);
  const themeBtnRef = useRef<HTMLButtonElement | null>(null);
  const themeMenuRef = useRef<HTMLDivElement | null>(null);
  const contextMenuRef = useRef<HTMLDivElement | null>(null);

  const [searchOpen, setSearchOpen] = useState(false);
  const [searchQuery, setSearchQuery] = useState("");
  const [searchMissed, setSearchMissed] = useState(false);
  const [themeMenuOpen, setThemeMenuOpen] = useState(false);
  const [themeMenuPos, setThemeMenuPos] = useState<{ top: number; left: number }>({ top: 80, left: 200 });
  const [pendingMultilinePaste, setPendingMultilinePaste] = useState<string | null>(null);
  const [blockSnapshot, setBlockSnapshot] = useState<CommandBlockSnapshot>({
    rails: [],
    ticks: [],
    stickyBlock: null,
  });
  const [hoveredRailId, setHoveredRailId] = useState<string | null>(null);
  const [hoveredLinkHint, setHoveredLinkHint] = useState<string | null>(null);
  const [contextMenu, setContextMenu] = useState<{
    left: number;
    top: number;
    hasSelection: boolean;
    block: { id: string; commandText: string | null; hasExecuted: boolean } | null;
    linkHint: string | null;
  } | null>(null);

  const isFocused = focusedPaneId === paneId;
  const activeWs = workspaces.find((w) => w.id === activeWorkspaceId);
  const activeTab = activeWs?.tabs.find((t) => t.tabId === activeWs.activeTabId);
  const activeTabPaneIds = activeTab ? collectPaneIds(activeTab.layout) : [];
  const activeTabPaneCount = activeTabPaneIds.length;
  const isZoomed =
    activeTab !== undefined &&
    activeTabPaneCount > 1 &&
    zoomedPaneByTabId[activeTab.tabId] === paneId;
  const syncedPanes = activeTab
    ? (broadcastPaneIdsByTabId[activeTab.tabId] ?? []).filter((id) => activeTabPaneIds.includes(id))
    : [];
  const isBroadcasting = activeTabPaneCount > 1 && syncedPanes.length > 1 && syncedPanes.includes(paneId);
  const profile = profiles.find((p) => p.id === (pane?.profileId ?? profileId));
  const activeThemeId = pane?.theme ?? initialTheme ?? null;
  const activeTextColor = pane?.textColor ?? null;
  const themePreset = getThemePreset(activeThemeId ?? settings.theme);

  const isPaneSleeping = Boolean(pane?.isSleeping);

  useEffect(() => {
    if (isPaneSleeping) {
      startedRef.current = false;
      return;
    }
    if (!hostRef.current) return;
    terminalRegistry.ensure(
      paneId,
      settings,
      activeThemeId,
      (text) => {
        setPendingMultilinePaste(text);
      },
      activeTextColor,
    );
    const fitted = terminalRegistry.mount(
      paneId,
      hostRef.current,
      settings,
      activeThemeId,
      activeTextColor,
    );

    if (!startedRef.current && (!pane || pane.state === "created")) {
      startedRef.current = true;
      void startPaneSession(paneId, {
        profileId,
        cols: fitted.cols,
        rows: fitted.rows,
      });
    }

    if (useAppStore.getState().focusedPaneId === paneId) focusActiveTerminal();

    const observer = new ResizeObserver(() => {
      terminalRegistry.fit(paneId);
    });
    observer.observe(hostRef.current);

    const unsubscribeBlocks = terminalRegistry.subscribeBlocks(paneId, setBlockSnapshot);
    const unsubscribeLinks = terminalRegistry.subscribeLinkHover(paneId, setHoveredLinkHint);

    return () => {
      observer.disconnect();
      unsubscribeBlocks();
      unsubscribeLinks();
    };
  }, [paneId, isPaneSleeping]);

  useEffect(() => {
    terminalRegistry.applyPaneTheme(paneId, activeThemeId, settings);
  }, [paneId, activeThemeId, settings.theme, settings.terminalOpacity, settings.backdropEffect]);

  useEffect(() => {
    terminalRegistry.applyPaneTextColor(paneId, activeTextColor, settings);
  }, [paneId, activeTextColor]);

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (isFocused && e.ctrlKey && e.shiftKey && e.code === "KeyF") {
        e.preventDefault();
        setSearchOpen((v) => !v);
      }
      if (searchOpen && e.key === "Escape") {
        setSearchOpen(false);
        terminalRegistry.focus(paneId);
      }
      if (themeMenuOpen && e.key === "Escape") {
        setThemeMenuOpen(false);
      }
      if (contextMenu && e.key === "Escape") {
        setContextMenu(null);
      }
    };
    const onMouseDown = (e: MouseEvent) => {
      const target = e.target as Node;
      if (
        themeMenuOpen &&
        themeMenuRef.current &&
        !themeMenuRef.current.contains(target) &&
        themeBtnRef.current &&
        !themeBtnRef.current.contains(target)
      ) {
        setThemeMenuOpen(false);
      }
      if (
        contextMenu &&
        contextMenuRef.current &&
        !contextMenuRef.current.contains(target)
      ) {
        setContextMenu(null);
      }
    };
    window.addEventListener("keydown", onKeyDown);
    window.addEventListener("mousedown", onMouseDown);
    return () => {
      window.removeEventListener("keydown", onKeyDown);
      window.removeEventListener("mousedown", onMouseDown);
    };
  }, [isFocused, searchOpen, themeMenuOpen, contextMenu, paneId]);

  const closeSearch = () => {
    setSearchOpen(false);
    terminalRegistry.focus(paneId);
  };

  const runSearch = (direction: "next" | "previous") => {
    const found =
      direction === "next"
        ? terminalRegistry.searchNext(paneId, searchQuery)
        : terminalRegistry.searchPrevious(paneId, searchQuery);
    setSearchMissed(searchQuery !== "" && !found);
  };

  const closePasteDialog = (accept: boolean) => {
    if (accept && pendingMultilinePaste !== null) {
      terminalRegistry.sendPasteText(paneId, pendingMultilinePaste);
    }
    setPendingMultilinePaste(null);
    terminalRegistry.focus(paneId);
  };

  const handleClose = () => {
    const policy = profile?.closePolicy ?? settings.defaultClosePolicy;
    const isActive = pane?.state === "running" || pane?.state === "starting";
    if (
      policy === "alwaysConfirm" ||
      (policy === "confirmIfActive" && isActive)
    ) {
      if (!window.confirm(`Close active ${pane?.profileName ?? "terminal"} session?`)) {
        return;
      }
    }
    void closeSpecificPane(paneId);
  };

  const handleRestart = () => {
    terminalRegistry.reset(paneId);
    const fitted = terminalRegistry.fit(paneId);
    const liveCwd =
      pane?.cwd?.directory.kind === "windowsPath" ? pane.cwd.directory.path : undefined;
    void startPaneSession(paneId, {
      profileId: pane?.profileId ?? profileId,
      cwd: liveCwd,
      cols: fitted.cols,
      rows: fitted.rows,
    });
  };

  const stateClass =
    pane?.state === "running"
      ? "running"
      : pane?.state === "failed"
        ? "failed"
        : pane?.state === "starting" || pane?.state === "validating"
          ? "starting"
          : "exited";

  const paneBgColor =
    settings.terminalOpacity < 0.99 || settings.backdropEffect !== "none"
      ? hexToRgba(themePreset.swatchBg, settings.terminalOpacity)
      : themePreset.swatchBg;
  const profileAmbientColor = profile?.appearance.accentColor || themePreset.swatchAccent;

  const paneStyle = {
    background: paneBgColor,
    "--pane-scroll-track": hexToRgba(themePreset.swatchBg, Math.min(0.85, settings.terminalOpacity)),
    "--pane-scroll-thumb": hexToRgba(themePreset.swatchAccent, 0.48),
    "--pane-scroll-thumb-hover": hexToRgba(themePreset.swatchAccent, 0.82),
  } as React.CSSProperties;

  return (
    <div
      className={`terminal-pane ${isFocused ? "focused" : ""} ${isBroadcasting ? "broadcasting" : ""}`}
      style={paneStyle}
      onMouseDown={() => focusPane(paneId)}
    >
      <div className="pane-header">
        <div className="pane-header-left">
          <span
            className="tab-accent"
            style={{ background: themePreset.swatchAccent }}
          />
          <span className="shell-badge">{shellShortBadge(pane?.shell ?? profile?.shell ?? "custom")}</span>
          <span className="sidebar-item-label" style={{ fontWeight: 500 }}>
            {pane?.dynamicTitle || pane?.profileName || profile?.name || "Terminal"}
          </span>
          <span className={`state-pill ${stateClass}`}>{pane?.state ?? "starting"}</span>
          {pane?.cwd?.directory.kind === "windowsPath" && (() => {
            const fullPath = pane.cwd.directory.path;
            const segments = fullPath.replace(/[\\/]+$/, "").split(/[\\/]/);
            const leafName = segments[segments.length - 1] || fullPath;
            return (
              <span
                className="shell-badge mono"
                title={`Current folder: ${fullPath} (${pane.cwd.source})`}
                style={{ maxWidth: 160, overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}
              >
                {leafName}
              </span>
            );
          })()}
          {pane?.commandRunning ? (
            <span className="shell-badge" style={{ color: "var(--accent)" }} title="Command running">
              running…
            </span>
          ) : pane?.lastCommandExitCode !== undefined && pane.lastCommandExitCode !== null ? (
            <span
              className="shell-badge mono"
              title={`Last command exit code: ${pane.lastCommandExitCode}`}
              style={{
                color: pane.lastCommandExitCode === 0 ? "var(--success)" : "var(--danger, #f87171)",
              }}
            >
              {pane.lastCommandExitCode === 0 ? "✓" : `exit ${pane.lastCommandExitCode}`}
              {pane.lastCommandDurationMs != null && pane.lastCommandDurationMs >= 1000
                ? ` ${(pane.lastCommandDurationMs / 1000).toFixed(1)}s`
                : ""}
            </span>
          ) : null}
          {pane?.progress && pane.progress.kind !== "hidden" && (
            <span
              className="shell-badge mono"
              title={`Terminal progress (OSC 9;4): ${formatProgressBadge(pane.progress)}`}
              style={{
                color:
                  pane.progress.kind === "error"
                    ? "var(--danger, #f87171)"
                    : pane.progress.kind === "paused"
                      ? "var(--warning, #fbbf24)"
                      : themePreset.swatchAccent,
              }}
            >
              {formatProgressBadge(pane.progress)}
            </span>
          )}
          {pane?.listeningPorts && pane.listeningPorts.length > 0 && (
            <>
              {pane.listeningPorts.slice(0, 3).map((port) => (
                <button
                  key={port}
                  type="button"
                  className="port-pill"
                  title={`Listening port ${port} — click to open http://localhost:${port}`}
                  onClick={(e) => {
                    e.stopPropagation();
                    openExternalLink(`http://localhost:${port}`);
                  }}
                >
                  <span className="port-pill-dot" />
                  <span>:{port}</span>
                </button>
              ))}
              {pane.listeningPorts.length > 3 && (
                <span className="shell-badge" style={{ color: "var(--success)" }}>
                  +{pane.listeningPorts.length - 3}
                </span>
              )}
            </>
          )}
          {isBroadcasting && (
            <span
              className="shell-badge"
              style={{ color: "var(--warning, #fbbf24)", fontWeight: 700 }}
              title={`Broadcast input active across ${syncedPanes.length} panes (Ctrl+Shift+B)`}
            >
              SYNC
            </span>
          )}
          <span className="shell-badge" title="Active color profile for this terminal">
            {themePreset.label.replace(" (macOS)", "")}
          </span>
          {pane?.envMode && pane.envMode !== "inherit" && (
            <span
              className="shell-badge"
              title={`Environment mode: ${pane.envMode}`}
              style={{ color: "var(--warning)" }}
            >
              env:{pane.envMode}
            </span>
          )}
        </div>

        <div className="pane-header-right">
          <button
            ref={themeBtnRef}
            className="btn-icon"
            title="Change Color Profile & Text Color for this terminal"
            style={activeTextColor ? { color: activeTextColor } : undefined}
            onClick={(e) => {
              e.stopPropagation();
              if (!themeMenuOpen && themeBtnRef.current) {
                const rect = themeBtnRef.current.getBoundingClientRect();
                const menuWidth = 310;
                const left = Math.max(8, Math.min(rect.right - menuWidth, window.innerWidth - menuWidth - 10));
                const top = Math.min(rect.bottom + 6, window.innerHeight - 120);
                setThemeMenuPos({ top, left });
              }
              setThemeMenuOpen((v) => !v);
            }}
          >
            <Palette size={13} />
          </button>

          {themeMenuOpen &&
            createPortal(
              <div
                ref={themeMenuRef}
                className="dropdown-menu portal-dropdown pane-theme-menu"
                style={{ top: themeMenuPos.top, left: themeMenuPos.left }}
                onMouseDown={(e) => e.stopPropagation()}
              >
                <div className="dropdown-section-title">Terminal Text Color</div>
                <div style={{ display: "flex", alignItems: "center", gap: 6, flexWrap: "wrap", padding: "2px 4px 8px" }}>
                  <button
                    className={`theme-swatch-pill ${!activeTextColor ? "selected" : ""}`}
                    title="Use theme default text color"
                    onClick={() => setPaneTextColor(paneId, null)}
                  >
                    <span>Default</span>
                  </button>
                  {[
                    { label: "Ice", hex: "#E5EDF7" },
                    { label: "White", hex: "#FFFFFF" },
                    { label: "Phosphor Green", hex: "#4ADE80" },
                    { label: "Sky Blue", hex: "#38BDF8" },
                    { label: "Amber", hex: "#FBBF24" },
                    { label: "Coral", hex: "#FB923C" },
                    { label: "Rose", hex: "#F472B6" },
                    { label: "Violet", hex: "#A78BFA" },
                    { label: "Slate", hex: "#94A3B8" },
                  ].map((c) => {
                    const selected = activeTextColor?.toLowerCase() === c.hex.toLowerCase();
                    return (
                      <button
                        key={c.hex}
                        title={`${c.label} (${c.hex})`}
                        onClick={() => setPaneTextColor(paneId, c.hex)}
                        style={{
                          width: 16,
                          height: 16,
                          padding: 0,
                          borderRadius: "50%",
                          background: c.hex,
                          border: selected ? "2px solid #ffffff" : "1px solid var(--border-strong)",
                          boxShadow: selected ? "0 0 0 1px var(--accent)" : undefined,
                        }}
                      />
                    );
                  })}
                  <input
                    type="color"
                    title="Pick custom text color"
                    value={activeTextColor ?? themePreset.swatchFg}
                    onChange={(e) => setPaneTextColor(paneId, e.target.value.toUpperCase())}
                    style={{
                      width: 24,
                      height: 20,
                      padding: 0,
                      border: "1px solid var(--border-strong)",
                      borderRadius: 4,
                      background: "transparent",
                      cursor: "pointer",
                      marginLeft: "auto",
                    }}
                  />
                </div>
                <div style={{ borderTop: "1px solid var(--border)", margin: "2px 0 6px" }} />
                <div className="dropdown-section-title">Terminal Color Profile</div>
                <div className="theme-swatch-picker">
                  <button
                    className={`theme-swatch-pill ${!activeThemeId ? "selected" : ""}`}
                    onClick={() => {
                      setPaneTheme(paneId, null);
                      setThemeMenuOpen(false);
                    }}
                  >
                    <span>App Default</span>
                  </button>
                  {TERMINAL_THEME_LIST.map((t) => (
                    <button
                      key={t.id}
                      className={`theme-swatch-pill ${activeThemeId === t.id ? "selected" : ""}`}
                      onClick={() => {
                        setPaneTheme(paneId, t.id);
                        setThemeMenuOpen(false);
                      }}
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
              </div>,
              document.body,
            )}

          <button
            className="btn-icon"
            title="Search terminal (Ctrl+Shift+F)"
            onClick={(e) => {
              e.stopPropagation();
              setSearchOpen((v) => !v);
            }}
          >
            <Search size={13} />
          </button>
          <button
            className="btn-icon"
            title="Split Right"
            onClick={(e) => {
              e.stopPropagation();
              void splitSpecificPane(paneId, "horizontal");
            }}
          >
            <Columns size={13} />
          </button>
          <button
            className="btn-icon"
            title="Split Down"
            onClick={(e) => {
              e.stopPropagation();
              void splitSpecificPane(paneId, "vertical");
            }}
          >
            <Rows size={13} />
          </button>
          {activeTabPaneCount > 1 && (
            <>
              <button
                className={`btn-icon ${isBroadcasting ? "active-warning" : ""}`}
                title={
                  isBroadcasting
                    ? "Remove Pane from Broadcast Input (Ctrl+Shift+B)"
                    : "Broadcast Input Across Panes (Ctrl+Shift+B)"
                }
                onClick={(e) => {
                  e.stopPropagation();
                  togglePaneBroadcast(paneId);
                }}
              >
                <Radio size={13} />
              </button>
              <button
                className={`btn-icon ${isZoomed ? "active-accent" : ""}`}
                title={isZoomed ? "Restore Split Panes (Ctrl+Shift+Z)" : "Zoom Pane (Ctrl+Shift+Z)"}
                onClick={(e) => {
                  e.stopPropagation();
                  togglePaneZoom(paneId);
                }}
              >
                {isZoomed ? <Minimize2 size={13} /> : <Maximize2 size={13} />}
              </button>
            </>
          )}
          {(pane?.state === "exited" || pane?.state === "failed") && (
            <button
              className="btn-icon"
              title="Restart session"
              onClick={(e) => {
                e.stopPropagation();
                handleRestart();
              }}
            >
              <RefreshCw size={13} />
            </button>
          )}
          <button
            className="btn-icon"
            title="Close pane"
            onClick={(e) => {
              e.stopPropagation();
              handleClose();
            }}
          >
            <X size={13} />
          </button>
        </div>
        {pane?.progress && pane.progress.kind !== "hidden" && (
          <OscProgressBar progress={pane.progress} accentColor={themePreset.swatchAccent} />
        )}
      </div>

      {searchOpen && (
        <div className="pane-searchbar" onMouseDown={(e) => e.stopPropagation()}>
          <input
            autoFocus
            placeholder="Find in scrollback..."
            aria-label="Find in scrollback"
            value={searchQuery}
            onChange={(e) => {
              const query = e.target.value;
              setSearchQuery(query);
              const found = terminalRegistry.searchNext(paneId, query, true);
              setSearchMissed(query !== "" && !found);
            }}
            onKeyDown={(e) => {
              if (e.key === "Enter") {
                runSearch(e.shiftKey ? "previous" : "next");
              }
            }}
          />
          <button
            className="btn-secondary"
            title="Previous match (Shift+Enter)"
            onClick={() => runSearch("previous")}
          >
            Prev
          </button>
          <button
            className="btn-secondary"
            title="Next match (Enter)"
            onClick={() => runSearch("next")}
          >
            Next
          </button>
          {searchMissed && (
            <span className="search-no-results" role="status">
              No results
            </span>
          )}
          <button className="btn-icon" title="Close search (Esc)" onClick={closeSearch}>
            <X size={13} />
          </button>
        </div>
      )}

      <div
        className="xterm-stage"
        style={{ display: pane?.failureReport || isPaneSleeping ? "none" : "flex" }}
        onMouseLeave={() => setHoveredRailId(null)}
        onContextMenu={(e) => {
          e.preventDefault();
          e.stopPropagation();
          focusPane(paneId);
          const menuW = 228;
          const menuH = 340;
          const left = Math.max(8, Math.min(e.clientX, window.innerWidth - menuW - 8));
          const top = Math.max(8, Math.min(e.clientY, window.innerHeight - menuH - 8));
          setContextMenu({
            left,
            top,
            hasSelection: terminalRegistry.hasSelection(paneId),
            block: terminalRegistry.getBlockAtClientY(paneId, e.clientY),
            linkHint: hoveredLinkHint,
          });
        }}
      >
        <div
          className="profile-ambient-glow"
          aria-hidden="true"
          style={{ "--ambient-color": profileAmbientColor } as React.CSSProperties}
        />
        <div
          ref={hostRef}
          className="xterm-host"
          style={{ background: "transparent" }}
        />

        {settings.ambientEffect && settings.ambientEffect !== "none" && (
          <AmbientEffectOverlay
            paneId={paneId}
            effect={settings.ambientEffect}
            intensity={settings.ambientEffectIntensity ?? 0.55}
            isCommandRunning={Boolean(pane?.commandRunning)}
          />
        )}

        {/* OSC 1337 Inline Image Thumbnails */}
        {blockSnapshot.inlineImages && blockSnapshot.inlineImages.length > 0 && (
          <div className="inline-image-overlay">
            {blockSnapshot.inlineImages.map((img) => (
              <div
                key={img.id}
                className="inline-image-card"
                style={{
                  top: `calc(${((img.visualRow / img.rows) * 100).toFixed(2)}% + 4px)`,
                }}
                onMouseDown={(e) => e.stopPropagation()}
              >
                <img src={img.dataUrl} alt={img.name ?? "Terminal image"} />
                <button
                  type="button"
                  className="inline-image-close"
                  title="Dismiss inline image"
                  onClick={() => terminalRegistry.dismissInlineImage(paneId, img.id)}
                >
                  <X size={10} />
                </button>
              </div>
            ))}
          </div>
        )}

        {/* Inline Hex / RGB Color Preview Swatches */}
        {blockSnapshot.colorSwatches && blockSnapshot.colorSwatches.length > 0 && (
          <div className="color-swatch-overlay" aria-hidden="true">
            {blockSnapshot.colorSwatches.map((sw) => {
              const widthCols = Math.max(1, sw.endCol - sw.startCol + 1);
              return (
                <React.Fragment key={sw.key}>
                  <span
                    className="color-swatch-underline"
                    style={{
                      top: `calc(${(((sw.visualRow + 1) / sw.rows) * 100).toFixed(3)}% - 2px)`,
                      left: `${((sw.startCol / sw.cols) * 100).toFixed(3)}%`,
                      width: `${((widthCols / sw.cols) * 100).toFixed(3)}%`,
                      background: sw.cssColor,
                    }}
                  />
                  {sw.hasLeadingSpace && (
                    <span
                      className="color-swatch-chip"
                      style={{
                        top: `calc(${(((sw.visualRow + 0.5) / sw.rows) * 100).toFixed(3)}% - 3.5px)`,
                        left: `calc(${(((sw.startCol - 0.5) / sw.cols) * 100).toFixed(3)}% - 3.5px)`,
                        background: sw.cssColor,
                      }}
                    />
                  )}
                </React.Fragment>
              );
            })}
          </div>
        )}

        {/* Hovered Link Hint Pill */}
        {hoveredLinkHint && !searchOpen && (
          <div className="terminal-link-hint" aria-hidden="true">
            <span>Ctrl+Click: {hoveredLinkHint}</span>
          </div>
        )}

        {/* OSC 133 Left-Gutter Status Rails */}
        {blockSnapshot.rails.length > 0 && (
          <div className="command-gutter-overlay" aria-hidden="true">
            {blockSnapshot.rails.map((rail) => {
              const isHovered = hoveredRailId === rail.id;
              return (
                <div
                  key={rail.id}
                  className={`command-gutter-rail status-${rail.status} ${isHovered ? "hovered" : ""}`}
                  style={{
                    top: `calc(6px + (100% - 12px) * ${(rail.topPct / 100).toFixed(4)})`,
                    height: `max(4px, calc((100% - 12px) * ${(rail.heightPct / 100).toFixed(4)} - 2px))`,
                  }}
                  title={rail.commandText ? `${rail.commandText} (${rail.status})` : `Command (${rail.status})`}
                  onMouseEnter={() => {
                    if (rail.hasExecuted) setHoveredRailId(rail.id);
                  }}
                />
              );
            })}
          </div>
        )}

        {/* OSC 133 Right-Edge Prompt/Error Scrollbar Minimap */}
        {blockSnapshot.ticks.length > 0 && (
          <div className="command-minimap-overlay">
            {blockSnapshot.ticks.map((tick) => (
              <button
                key={tick.id}
                type="button"
                className={`command-minimap-tick status-${tick.status}`}
                style={{ top: `${tick.topPct.toFixed(2)}%` }}
                title={tick.commandText ? `Jump to: ${tick.commandText}` : `Jump to prompt (line ${tick.line + 1})`}
                onClick={(e) => {
                  e.stopPropagation();
                  terminalRegistry.scrollToLine(paneId, tick.line);
                }}
              />
            ))}
          </div>
        )}

        {/* Sticky Running / Scrolled Command Header */}
        {blockSnapshot.stickyBlock && !searchOpen && (
          <div
            className="sticky-command-bar"
            onMouseDown={(e) => e.stopPropagation()}
          >
            <span className={`sticky-status-dot status-${blockSnapshot.stickyBlock.status}`} />
            <span className="sticky-command-text">
              {blockSnapshot.stickyBlock.commandText || "Command Block"}
            </span>
            {blockSnapshot.stickyBlock.status === "running" ? (
              <span className="shell-badge" style={{ color: "var(--accent)" }}>running…</span>
            ) : blockSnapshot.stickyBlock.exitCode !== null ? (
              <span
                className="shell-badge mono"
                style={{
                  color:
                    blockSnapshot.stickyBlock.exitCode === 0
                      ? "var(--success)"
                      : "var(--danger, #f87171)",
                }}
              >
                {blockSnapshot.stickyBlock.exitCode === 0
                  ? "✓"
                  : `exit ${blockSnapshot.stickyBlock.exitCode}`}
              </span>
            ) : null}
            <div style={{ marginLeft: "auto", display: "inline-flex", gap: 4 }}>
              <button
                type="button"
                className="btn-secondary"
                style={{ padding: "2px 6px", fontSize: 10.5 }}
                onClick={() => {
                  const out = terminalRegistry.getBlockOutputText(paneId, blockSnapshot.stickyBlock!.id);
                  if (out) void navigator.clipboard?.writeText(out);
                }}
              >
                Copy Output
              </button>
              <button
                type="button"
                className="btn-secondary"
                style={{ padding: "2px 6px", fontSize: 10.5, display: "inline-flex", alignItems: "center", gap: 3 }}
                onClick={() => terminalRegistry.scrollToLine(paneId, blockSnapshot.stickyBlock!.promptLine)}
              >
                <ArrowUp size={10} /> Prompt
              </button>
            </div>
          </div>
        )}

        {/* Subprocess Bubbles & Lens Inspector (top-right, depth >= 2) */}
        {!searchOpen && (
          <SubprocessLensOverlay
            paneId={paneId}
            sessionId={pane?.sessionId ?? null}
            isRunning={pane?.state === "running"}
            subprocesses={pane?.subprocesses ?? []}
            accentColor={themePreset.swatchAccent}
            topOffset={blockSnapshot.stickyBlock ? 34 : 8}
          />
        )}
      </div>

      {contextMenu &&
        createPortal(
          <div
            ref={contextMenuRef}
            className="dropdown-menu portal-dropdown terminal-context-menu"
            style={{ left: contextMenu.left, top: contextMenu.top }}
            onMouseDown={(e) => e.stopPropagation()}
            onContextMenu={(e) => e.preventDefault()}
          >
            {contextMenu.linkHint && (
              <>
                <button
                  type="button"
                  className="terminal-ctx-item"
                  onClick={() => {
                    openExternalLink(contextMenu.linkHint!);
                    setContextMenu(null);
                  }}
                >
                  <ExternalLink size={13} />
                  <span>Open Link</span>
                </button>
                <button
                  type="button"
                  className="terminal-ctx-item"
                  onClick={() => {
                    void navigator.clipboard?.writeText(contextMenu.linkHint!);
                    setContextMenu(null);
                  }}
                >
                  <Link2 size={13} />
                  <span>Copy Link Target</span>
                </button>
                <div className="ctx-sep" />
              </>
            )}

            <button
              type="button"
              className="terminal-ctx-item"
              disabled={!contextMenu.hasSelection}
              onClick={() => {
                terminalRegistry.copySelection(paneId);
                setContextMenu(null);
                terminalRegistry.focus(paneId);
              }}
            >
              <Copy size={13} />
              <span>Copy</span>
            </button>
            <button
              type="button"
              className="terminal-ctx-item"
              onClick={() => {
                setContextMenu(null);
                void terminalRegistry.pasteFromClipboard(paneId);
                terminalRegistry.focus(paneId);
              }}
            >
              <Clipboard size={13} />
              <span>Paste</span>
            </button>
            <button
              type="button"
              className="terminal-ctx-item"
              onClick={() => {
                terminalRegistry.selectAll(paneId);
                setContextMenu(null);
                terminalRegistry.focus(paneId);
              }}
            >
              <CheckSquare size={13} />
              <span>Select All</span>
            </button>

            {contextMenu.block && contextMenu.block.hasExecuted && (
              <>
                <div className="ctx-sep" />
                {contextMenu.block.commandText && (
                  <button
                    type="button"
                    className="terminal-ctx-item"
                    onClick={() => {
                      void navigator.clipboard?.writeText(contextMenu.block!.commandText!);
                      setContextMenu(null);
                    }}
                  >
                    <Terminal size={13} />
                    <span>Copy Block Command</span>
                  </button>
                )}
                <button
                  type="button"
                  className="terminal-ctx-item"
                  onClick={() => {
                    const out = terminalRegistry.getBlockOutputText(paneId, contextMenu.block!.id);
                    if (out) void navigator.clipboard?.writeText(out);
                    setContextMenu(null);
                  }}
                >
                  <AlignLeft size={13} />
                  <span>Copy Block Output</span>
                </button>
                {contextMenu.block.commandText && pane?.state === "running" && (
                  <button
                    type="button"
                    className="terminal-ctx-item"
                    onClick={() => {
                      terminalRegistry.rerunCommand(paneId, contextMenu.block!.commandText!);
                      setContextMenu(null);
                      terminalRegistry.focus(paneId);
                    }}
                  >
                    <RotateCw size={13} />
                    <span>Rerun Command</span>
                  </button>
                )}
              </>
            )}

            {blockSnapshot.rails.length > 0 && (
              <>
                <div className="ctx-sep" />
                <button
                  type="button"
                  className="terminal-ctx-item"
                  onClick={() => {
                    terminalRegistry.jumpPreviousPrompt(paneId);
                    setContextMenu(null);
                  }}
                >
                  <ArrowUp size={13} />
                  <span>Previous Prompt</span>
                </button>
                <button
                  type="button"
                  className="terminal-ctx-item"
                  onClick={() => {
                    terminalRegistry.jumpNextPrompt(paneId);
                    setContextMenu(null);
                  }}
                >
                  <ArrowDown size={13} />
                  <span>Next Prompt</span>
                </button>
              </>
            )}

            <div className="ctx-sep" />
            <button
              type="button"
              className="terminal-ctx-item"
              onClick={() => {
                setSearchOpen(true);
                setContextMenu(null);
              }}
            >
              <Search size={13} />
              <span>Find in Terminal...</span>
            </button>
            <button
              type="button"
              className="terminal-ctx-item"
              onClick={() => {
                terminalRegistry.clearScrollback(paneId);
                setContextMenu(null);
                terminalRegistry.focus(paneId);
              }}
            >
              <Trash2 size={13} />
              <span>Clear Scrollback</span>
            </button>

            <div className="ctx-sep" />
            <button
              type="button"
              className="terminal-ctx-item"
              onClick={() => {
                setContextMenu(null);
                void splitSpecificPane(paneId, "horizontal");
              }}
            >
              <Columns size={13} />
              <span>Split Right</span>
            </button>
            <button
              type="button"
              className="terminal-ctx-item"
              onClick={() => {
                setContextMenu(null);
                void splitSpecificPane(paneId, "vertical");
              }}
            >
              <Rows size={13} />
              <span>Split Down</span>
            </button>
          </div>,
          document.body,
        )}

      {isPaneSleeping && (
        <div className="sleeping-pane-state">
          <Moon size={28} color="var(--text-secondary)" />
          <div style={{ fontSize: 14, fontWeight: 600, color: "var(--text-primary)" }}>
            Terminal is sleeping
          </div>
          {pane?.cwd?.directory.kind === "windowsPath" && (
            <div className="mono sleeping-pane-cwd">{pane.cwd.directory.path}</div>
          )}
          <div style={{ fontSize: 12, color: "var(--text-secondary)" }}>
            Shell process stopped to save memory and CPU.
          </div>
          <button
            type="button"
            className="btn-primary"
            onClick={() => wakeTabForPane(paneId)}
          >
            <Zap size={13} />
            <span>Wake Terminal</span>
          </button>
        </div>
      )}

      {pane?.failureReport && <LaunchFailurePanel paneId={paneId} report={pane.failureReport} />}

      {pendingMultilinePaste !== null &&
        createPortal(
          <div
            className="modal-backdrop"
            onMouseDown={(e) => e.stopPropagation()}
            onClick={() => closePasteDialog(false)}
            onKeyDown={(e) => {
              if (e.key === "Escape") closePasteDialog(false);
            }}
          >
            <div
              className="modal-box narrow"
              onClick={(e) => e.stopPropagation()}
              role="dialog"
              aria-modal="true"
              aria-label="Confirm multi-line paste"
            >
              <div className="modal-header">
                <h2>Confirm Multi-line Paste</h2>
                <button
                  className="btn-icon"
                  title="Cancel paste (Esc)"
                  onClick={() => closePasteDialog(false)}
                >
                  <X size={15} />
                </button>
              </div>
              <div className="modal-body">
                <p style={{ margin: 0, color: "var(--text-secondary)" }}>
                  Clipboard contains multiple lines ({pendingMultilinePaste.split(/\r?\n/).length} lines).
                  Multi-line text may execute commands immediately depending on the active shell.
                </p>
                <div className="code-box" style={{ color: "var(--text-primary)" }}>
                  {pendingMultilinePaste.slice(0, 1200)}
                  {pendingMultilinePaste.length > 1200 ? "\n... (truncated preview)" : ""}
                </div>
              </div>
              <div className="modal-footer">
                <button className="btn-secondary" onClick={() => closePasteDialog(false)}>
                  Cancel
                </button>
                <button
                  autoFocus
                  className="btn-primary"
                  onClick={() => closePasteDialog(true)}
                >
                  Paste into Terminal
                </button>
              </div>
            </div>
          </div>,
          document.body,
        )}
    </div>
  );
};
