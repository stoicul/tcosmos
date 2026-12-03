import React, { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import {
  Columns,
  Palette,
  RefreshCw,
  Rows,
  Search,
  X,
} from "lucide-react";
import { shellShortBadge } from "../../bridge/types";
import { useAppStore } from "../../stores/appStore";
import { LaunchFailurePanel } from "../diagnostics/LaunchFailurePanel";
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

  const hostRef = useRef<HTMLDivElement | null>(null);
  const startedRef = useRef(false);
  const themeBtnRef = useRef<HTMLButtonElement | null>(null);
  const themeMenuRef = useRef<HTMLDivElement | null>(null);

  const [searchOpen, setSearchOpen] = useState(false);
  const [searchQuery, setSearchQuery] = useState("");
  const [themeMenuOpen, setThemeMenuOpen] = useState(false);
  const [themeMenuPos, setThemeMenuPos] = useState<{ top: number; left: number }>({ top: 80, left: 200 });
  const [pendingMultilinePaste, setPendingMultilinePaste] = useState<string | null>(null);

  const isFocused = focusedPaneId === paneId;
  const profile = profiles.find((p) => p.id === (pane?.profileId ?? profileId));
  const activeThemeId = pane?.theme ?? initialTheme ?? null;
  const themePreset = getThemePreset(activeThemeId ?? settings.theme);

  useEffect(() => {
    if (!hostRef.current) return;
    terminalRegistry.ensure(paneId, settings, activeThemeId, (text) => {
      setPendingMultilinePaste(text);
    });
    const fitted = terminalRegistry.mount(paneId, hostRef.current, settings, activeThemeId);

    if (!startedRef.current && (!pane || pane.state === "created")) {
      startedRef.current = true;
      void startPaneSession(paneId, {
        profileId,
        cols: fitted.cols,
        rows: fitted.rows,
      });
    }

    const observer = new ResizeObserver(() => {
      terminalRegistry.fit(paneId);
    });
    observer.observe(hostRef.current);

    return () => {
      observer.disconnect();
    };
  }, [paneId]);

  useEffect(() => {
    terminalRegistry.applyPaneTheme(paneId, activeThemeId, settings);
  }, [paneId, activeThemeId, settings.theme, settings.terminalOpacity, settings.backdropEffect]);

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
    };
    const onMouseDown = (e: MouseEvent) => {
      if (!themeMenuOpen) return;
      const target = e.target as Node;
      if (
        themeMenuRef.current &&
        !themeMenuRef.current.contains(target) &&
        themeBtnRef.current &&
        !themeBtnRef.current.contains(target)
      ) {
        setThemeMenuOpen(false);
      }
    };
    window.addEventListener("keydown", onKeyDown);
    window.addEventListener("mousedown", onMouseDown);
    return () => {
      window.removeEventListener("keydown", onKeyDown);
      window.removeEventListener("mousedown", onMouseDown);
    };
  }, [isFocused, searchOpen, themeMenuOpen, paneId]);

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

  const paneStyle = {
    background: paneBgColor,
    "--pane-scroll-track": hexToRgba(themePreset.swatchBg, Math.min(0.85, settings.terminalOpacity)),
    "--pane-scroll-thumb": hexToRgba(themePreset.swatchAccent, 0.48),
    "--pane-scroll-thumb-hover": hexToRgba(themePreset.swatchAccent, 0.82),
  } as React.CSSProperties;

  return (
    <div
      className={`terminal-pane ${isFocused ? "focused" : ""}`}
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
          <span className="shell-badge" title="Active color profile for this terminal">
            {themePreset.label.replace(" (macOS)", "")}
          </span>
          {pane?.envMode && pane.envMode !== "inherit" && (
            <span className="shell-badge" style={{ color: "var(--warning)" }}>
              env:{pane.envMode}
            </span>
          )}
        </div>

        <div className="pane-header-right">
          <button
            ref={themeBtnRef}
            className="btn-icon"
            title="Change Color Profile for this terminal"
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
      </div>

      {searchOpen && (
        <div className="pane-searchbar" onMouseDown={(e) => e.stopPropagation()}>
          <input
            autoFocus
            placeholder="Find in scrollback..."
            value={searchQuery}
            onChange={(e) => {
              setSearchQuery(e.target.value);
              terminalRegistry.searchNext(paneId, e.target.value);
            }}
            onKeyDown={(e) => {
              if (e.key === "Enter") {
                if (e.shiftKey) {
                  terminalRegistry.searchPrevious(paneId, searchQuery);
                } else {
                  terminalRegistry.searchNext(paneId, searchQuery);
                }
              }
            }}
          />
          <button
            className="btn-secondary"
            onClick={() => terminalRegistry.searchPrevious(paneId, searchQuery)}
          >
            Prev
          </button>
          <button
            className="btn-secondary"
            onClick={() => terminalRegistry.searchNext(paneId, searchQuery)}
          >
            Next
          </button>
          <button className="btn-icon" onClick={() => setSearchOpen(false)}>
            <X size={13} />
          </button>
        </div>
      )}

      <div
        ref={hostRef}
        className="xterm-host"
        style={{
          display: pane?.failureReport ? "none" : "block",
          background: "transparent",
        }}
      />

      {pane?.failureReport && <LaunchFailurePanel paneId={paneId} report={pane.failureReport} />}

      {pendingMultilinePaste !== null && (
        <div className="modal-backdrop" onClick={() => setPendingMultilinePaste(null)}>
          <div className="modal-box narrow" onClick={(e) => e.stopPropagation()} role="dialog">
            <div className="modal-header">
              <h2>Confirm Multi-line Paste</h2>
              <button className="btn-icon" onClick={() => setPendingMultilinePaste(null)}>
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
              <button className="btn-secondary" onClick={() => setPendingMultilinePaste(null)}>
                Cancel
              </button>
              <button
                className="btn-primary"
                onClick={() => {
                  const text = pendingMultilinePaste;
                  setPendingMultilinePaste(null);
                  terminalRegistry.sendPasteText(paneId, text);
                  terminalRegistry.focus(paneId);
                }}
              >
                Paste into Terminal
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
};
