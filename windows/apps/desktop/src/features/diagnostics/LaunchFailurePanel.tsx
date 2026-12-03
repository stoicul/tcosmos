import React, { useState } from "react";
import { AlertTriangle, Check, Copy, Edit3, GitCompare, RefreshCw, ShieldAlert } from "lucide-react";
import { ipc } from "../../bridge/ipc";
import { shellLabel, type LaunchFailureReport, type RecoveryMode } from "../../bridge/types";
import { useAppStore } from "../../stores/appStore";

interface Props {
  paneId: string;
  report: LaunchFailureReport;
}

export const LaunchFailurePanel: React.FC<Props> = ({ paneId, report }) => {
  const retryPaneWithRecovery = useAppStore((s) => s.retryPaneWithRecovery);
  const setModal = useAppStore((s) => s.setModal);
  const [copied, setCopied] = useState(false);
  const [retrying, setRetrying] = useState(false);

  const handleRecovery = async (mode: RecoveryMode) => {
    setRetrying(true);
    try {
      await retryPaneWithRecovery(paneId, mode);
    } finally {
      setRetrying(false);
    }
  };

  const handleCopyRedacted = async () => {
    const text = await ipc.formatRedactedFailure(report, false);
    await navigator.clipboard?.writeText(text);
    setCopied(true);
    setTimeout(() => setCopied(false), 2000);
  };

  return (
    <div className="failure-panel" role="region" aria-label="Shell launch failure diagnostics">
      <div className="failure-card">
        <div className="failure-title">
          <AlertTriangle size={18} />
          <span>Shell Launch Failure — {report.profileName}</span>
        </div>

        <div className="kv-grid">
          <span className="kv-label">Shell</span>
          <span>{shellLabel(report.shell)}</span>

          <span className="kv-label">Executable</span>
          <span className="mono">{report.executable || "<unresolved>"}</span>

          <span className="kv-label">Working Directory</span>
          <span className="mono">{report.cwd}</span>

          <span className="kv-label">Environment Mode</span>
          <span className="mono">{report.envMode}</span>

          <span className="kv-label">Failure Stage</span>
          <span>
            <strong className="mono">{report.stage}</strong> — {report.stageSummary}
          </span>

          {report.exitCode !== null && report.exitCode !== undefined && (
            <>
              <span className="kv-label">Exit Code</span>
              <span className="mono">{report.exitCode}</span>
            </>
          )}

          {report.nativeError && (
            <>
              <span className="kv-label">Native Win32 Error</span>
              <span className="mono">
                {report.nativeError.operation}
                {report.nativeError.osCode != null ? ` (Win32=${report.nativeError.osCode})` : ""}
                : {report.nativeError.message}
              </span>
            </>
          )}
        </div>

        {report.startupOutput.trim().length > 0 && (
          <div>
            <div className="kv-label" style={{ marginBottom: 4 }}>
              Captured Startup Output (local view only; excluded from redacted exports by default)
            </div>
            <div className="code-box">{report.startupOutput}</div>
          </div>
        )}

        {report.environmentFindings.length > 0 && (
          <div>
            <div className="kv-label" style={{ marginBottom: 4 }}>
              Environment Findings (measured UTF-16 metrics; no values exposed)
            </div>
            <ul style={{ margin: "4px 0 0 18px", padding: 0, lineHeight: 1.55, color: "#cbd5e1" }}>
              {report.environmentFindings.map((finding, idx) => (
                <li key={idx}>{finding}</li>
              ))}
            </ul>
          </div>
        )}

        <div className="alert-box info">
          <ShieldAlert size={14} style={{ verticalAlign: "middle", marginRight: 6 }} />
          Recovery launches apply <strong>only to this new session</strong>. Your Windows registry,
          system PATH, and shell profiles are never modified.
        </div>

        <div className="recovery-actions">
          {report.suggestedRecoveries.map((item, idx) => (
            <button
              key={idx}
              className={idx === 0 ? "btn-primary" : "btn-secondary"}
              disabled={retrying}
              title={item.description}
              onClick={() => void handleRecovery(item.mode)}
            >
              <RefreshCw size={13} />
              <span>{item.label}</span>
            </button>
          ))}

          <button
            className="btn-secondary"
            onClick={() =>
              setModal({
                kind: "envInspector",
                initialMode: report.envMode,
                initialTab: "compare",
                profileId: report.profileId,
              })
            }
          >
            <GitCompare size={13} />
            <span>Compare Environment</span>
          </button>

          <button className="btn-secondary" onClick={() => void handleCopyRedacted()}>
            {copied ? <Check size={13} /> : <Copy size={13} />}
            <span>{copied ? "Copied Redacted Report" : "Copy Redacted Report"}</span>
          </button>

          <button
            className="btn-secondary"
            onClick={() => setModal({ kind: "profileEditor", profileId: report.profileId })}
          >
            <Edit3 size={13} />
            <span>Edit Profile</span>
          </button>
        </div>
      </div>
    </div>
  );
};
