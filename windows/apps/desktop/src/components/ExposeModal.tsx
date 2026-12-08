import React, { useMemo, useState } from "react";
import { LayoutGrid, Search, X } from "lucide-react";
import { shellShortBadge, type Workspace, type WorkspaceTab } from "../bridge/types";
import { OscProgressBar } from "../features/terminal/OscProgressBar";
import { getThemePreset, terminalRegistry } from "../features/terminal/terminalRegistry";
import { collectTerminalLeaves, type TerminalLeaf } from "../features/workspaces/layoutTree";
import { folderNameFromPath, useAppStore, type PaneRuntime } from "../stores/appStore";

type ExposeFilter = "all" | "running" | "errors" | "ports";

interface ExposeCardItem {
  id: string;
  workspace: Workspace;
  tab: WorkspaceTab;
  leaf: TerminalLeaf;
  paneIndex: number;
  totalPanes: number;
  runtime: PaneRuntime | undefined;
  isFocused: boolean;
  previewLines: string[];
  cwdPath: string;
  cwdLeaf: string;
}

export const ExposeModal: React.FC = () => {
  const workspaces = useAppStore((s) => s.workspaces);
  const activeWorkspaceId = useAppStore((s) => s.activeWorkspaceId);
  const focusedPaneId = useAppStore((s) => s.focusedPaneId);
  const panes = useAppStore((s) => s.panes);
  const settings = useAppStore((s) => s.settings);
  const setModal = useAppStore((s) => s.setModal);
  const focusPaneLocation = useAppStore((s) => s.focusPaneLocation);

  const [query, setQuery] = useState("");
  const [filter, setFilter] = useState<ExposeFilter>("all");

  const allCards = useMemo<ExposeCardItem[]>(() => {
    const cards: ExposeCardItem[] = [];
    for (const ws of workspaces) {
      for (const tab of ws.tabs) {
        const leaves = collectTerminalLeaves(tab.layout);
        leaves.forEach((leaf, idx) => {
          const rt = panes[leaf.paneId];
          const cwdPath =
            rt?.cwd?.directory.kind === "windowsPath"
              ? rt.cwd.directory.path
              : rt?.cwd?.directory.kind === "wslPath"
                ? `${rt.cwd.directory.distro}:${rt.cwd.directory.path}`
                : leaf.cwd ?? "";
          const cwdLeaf = folderNameFromPath(cwdPath) ?? tab.title;
          const isFocused =
            ws.id === activeWorkspaceId &&
            tab.tabId === ws.activeTabId &&
            leaf.paneId === focusedPaneId;

          cards.push({
            id: `${ws.id}-${tab.tabId}-${leaf.paneId}`,
            workspace: ws,
            tab,
            leaf,
            paneIndex: idx,
            totalPanes: leaves.length,
            runtime: rt,
            isFocused,
            previewLines: terminalRegistry.getTailPreviewLines(leaf.paneId, 5),
            cwdPath,
            cwdLeaf,
          });
        });
      }
    }
    return cards;
  }, [workspaces, activeWorkspaceId, focusedPaneId, panes]);

  const filteredCards = useMemo(() => {
    const q = query.trim().toLowerCase();
    return allCards.filter((card) => {
      const rt = card.runtime;
      if (filter === "running" && !rt?.commandRunning) return false;
      if (filter === "errors" && rt?.state !== "failed" && (rt?.lastCommandExitCode ?? 0) === 0) {
        return false;
      }
      if (filter === "ports" && !(rt?.listeningPorts && rt.listeningPorts.length > 0)) {
        return false;
      }
      if (!q) return true;
      const portHit = rt?.listeningPorts?.some((p) => String(p).includes(q)) ?? false;
      const previewHit = card.previewLines.some((line) => line.toLowerCase().includes(q));
      return (
        card.workspace.name.toLowerCase().includes(q) ||
        card.tab.title.toLowerCase().includes(q) ||
        card.cwdPath.toLowerCase().includes(q) ||
        (rt?.profileName.toLowerCase().includes(q) ?? false) ||
        (rt?.dynamicTitle?.toLowerCase().includes(q) ?? false) ||
        portHit ||
        previewHit
      );
    });
  }, [allCards, filter, query]);

  const grouped = useMemo(() => {
    return workspaces
      .map((ws) => ({
        workspace: ws,
        cards: filteredCards.filter((c) => c.workspace.id === ws.id),
      }))
      .filter((g) => g.cards.length > 0);
  }, [workspaces, filteredCards]);

  return (
    <div className="modal-backdrop" onClick={() => setModal({ kind: "none" })}>
      <div
        className="modal-box expose-modal"
        onClick={(e) => e.stopPropagation()}
        role="dialog"
        aria-label="Workspace Exposé"
      >
        <div className="modal-header" style={{ flexDirection: "column", alignItems: "stretch", gap: 10 }}>
          <div style={{ display: "flex", alignItems: "center", justifyContent: "space-between", gap: 10 }}>
            <h2>
              <LayoutGrid size={16} color="var(--accent)" />
              <span>Workspace Exposé</span>
              <span className="shell-badge" style={{ marginLeft: 4 }}>
                {workspaces.length} workspaces · {allCards.length} panes
              </span>
            </h2>
            <div style={{ display: "inline-flex", alignItems: "center", gap: 6 }}>
              <span className="shell-badge mono">Ctrl+Shift+O</span>
              <button className="btn-icon" title="Close (Esc)" onClick={() => setModal({ kind: "none" })}>
                <X size={15} />
              </button>
            </div>
          </div>

          <div style={{ display: "flex", alignItems: "center", gap: 8 }}>
            <div className="expose-search-wrap">
              <Search size={13} color="var(--text-muted)" />
              <input
                autoFocus
                placeholder="Filter by workspace, folder, shell, port, or output..."
                value={query}
                onChange={(e) => setQuery(e.target.value)}
              />
            </div>

            <div style={{ display: "inline-flex", gap: 4 }}>
              {(
                [
                  ["all", "All"],
                  ["running", "Running"],
                  ["errors", "Errors"],
                  ["ports", "Listening Ports"],
                ] as const
              ).map(([id, label]) => (
                <button
                  key={id}
                  type="button"
                  className={`expose-filter-pill ${filter === id ? "active" : ""}`}
                  onClick={() => setFilter(id)}
                >
                  {label}
                </button>
              ))}
            </div>
          </div>
        </div>

        <div className="modal-body" style={{ gap: 16 }}>
          {grouped.length === 0 ? (
            <div style={{ padding: 28, textAlign: "center", color: "var(--text-muted)" }}>
              No matching terminal panes
            </div>
          ) : (
            grouped.map((group) => (
              <div key={group.workspace.id} className="expose-group">
                <div className="expose-group-header">
                  <span className="tab-accent" style={{ background: "var(--accent)" }} />
                  <span>{group.workspace.name}</span>
                  <span className="shell-badge">{group.cards.length} pane(s)</span>
                </div>

                <div className="expose-grid">
                  {group.cards.map((card) => {
                    const preset = getThemePreset(card.leaf.theme ?? settings.theme);
                    const rt = card.runtime;
                    return (
                      <button
                        key={card.id}
                        type="button"
                        className={`expose-card ${card.isFocused ? "focused" : ""}`}
                        onClick={() =>
                          void focusPaneLocation(
                            card.workspace.id,
                            card.tab.tabId,
                            card.leaf.paneId,
                          )
                        }
                      >
                        <div className="expose-card-header">
                          <span className="tab-accent" style={{ background: preset.swatchAccent }} />
                          <span className="expose-card-title">
                            {card.tab.customTitle ? card.tab.title : card.cwdLeaf}
                          </span>
                          {card.totalPanes > 1 && (
                            <span className="shell-badge">
                              Pane {card.paneIndex + 1}/{card.totalPanes}
                            </span>
                          )}
                          <span style={{ marginLeft: "auto" }}>
                            {rt?.commandRunning ? (
                              <span className="shell-badge" style={{ color: "var(--accent)" }}>
                                running…
                              </span>
                            ) : rt?.lastCommandExitCode !== undefined &&
                              rt.lastCommandExitCode !== null ? (
                              <span
                                className="shell-badge mono"
                                style={{
                                  color:
                                    rt.lastCommandExitCode === 0
                                      ? "var(--success)"
                                      : "var(--danger, #f87171)",
                                }}
                              >
                                {rt.lastCommandExitCode === 0
                                  ? "✓"
                                  : `exit ${rt.lastCommandExitCode}`}
                              </span>
                            ) : null}
                          </span>
                          {rt?.progress && rt.progress.kind !== "hidden" && (
                            <OscProgressBar
                              progress={rt.progress}
                              accentColor={preset.swatchAccent}
                            />
                          )}
                        </div>

                        <div
                          className="expose-preview"
                          style={{
                            background: preset.swatchBg,
                            color: preset.swatchFg,
                          }}
                        >
                          {card.previewLines.length === 0 ? (
                            <span style={{ opacity: 0.45 }}>
                              {rt ? "Shell ready" : "Session sleeping (click to open)"}
                            </span>
                          ) : (
                            card.previewLines.map((line, i) => (
                              <div key={i} className="expose-preview-line">
                                {line}
                              </div>
                            ))
                          )}
                        </div>

                        <div className="expose-card-footer">
                          <span className="shell-badge">
                            {shellShortBadge(rt?.shell ?? "custom")}
                          </span>
                          {rt?.listeningPorts?.slice(0, 2).map((port) => (
                            <span key={port} className="port-pill" style={{ pointerEvents: "none" }}>
                              <span className="port-pill-dot" />
                              <span>:{port}</span>
                            </span>
                          ))}
                          <span className="expose-card-cwd" title={card.cwdPath}>
                            {card.cwdPath}
                          </span>
                        </div>
                      </button>
                    );
                  })}
                </div>
              </div>
            ))
          )}
        </div>
      </div>
    </div>
  );
};
