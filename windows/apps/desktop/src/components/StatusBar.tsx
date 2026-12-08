import React from "react";
import { Activity, Layers, ShieldCheck, Terminal } from "lucide-react";
import { shellLabel } from "../bridge/types";
import { useAppStore } from "../stores/appStore";

export const StatusBar: React.FC = () => {
  const focusedPaneId = useAppStore((s) => s.focusedPaneId);
  const pane = useAppStore((s) => (focusedPaneId ? s.panes[focusedPaneId] : undefined));
  const capabilities = useAppStore((s) => s.capabilities);
  const setModal = useAppStore((s) => s.setModal);

  const cwdText = pane?.cwd
    ? pane.cwd.directory.kind === "windowsPath"
      ? pane.cwd.directory.path
      : `${pane.cwd.directory.distro}:${pane.cwd.directory.path}`
    : "—";

  return (
    <footer className="statusbar">
      <div className="statusbar-group">
        <span style={{ display: "inline-flex", alignItems: "center", gap: 5, color: "var(--text-primary)" }}>
          <Terminal size={12} />
          <strong>{pane ? shellLabel(pane.shell) : "No Active Session"}</strong>
        </span>
        {pane?.pid ? <span className="mono">PID {pane.pid}</span> : null}
        <span
          className="mono"
          title={
            pane?.cwd
              ? `Working directory (${pane.cwd.source} / ${pane.cwd.confidence})`
              : "Working directory"
          }
          style={{ maxWidth: 360, overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}
        >
          {cwdText}
        </span>
      </div>

      <div className="statusbar-group">
        {pane && (
          <button
            className="btn-icon"
            title="Open Environment Inspector"
            style={{ padding: "1px 6px", fontSize: 11 }}
            onClick={() =>
              setModal({
                kind: "envInspector",
                initialMode: pane.envMode,
                profileId: pane.profileId,
              })
            }
          >
            <Layers size={11} />
            <span>Env: {pane.envMode}</span>
          </button>
        )}

        {pane?.jobCleanup === "fullJobObject" && (
          <span title="Windows Job Object process-tree cleanup active" style={{ display: "inline-flex", alignItems: "center", gap: 4 }}>
            <ShieldCheck size={11} color="var(--success)" />
            <span>Job Tree</span>
          </span>
        )}

        <button
          className="btn-icon"
          title="Open System Doctor"
          style={{ padding: "1px 6px", fontSize: 11 }}
          onClick={() => setModal({ kind: "doctor" })}
        >
          <Activity size={11} />
          <span>{capabilities?.conptySupported ? "ConPTY Ready" : "Doctor"}</span>
        </button>
      </div>
    </footer>
  );
};
