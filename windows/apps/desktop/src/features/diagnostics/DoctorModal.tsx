import React, { useEffect, useState } from "react";
import { Activity, Check, Copy, RefreshCw, X } from "lucide-react";
import { ipc } from "../../bridge/ipc";
import { shellLabel, type DoctorReport } from "../../bridge/types";
import { useAppStore } from "../../stores/appStore";

export const DoctorModal: React.FC = () => {
  const setModal = useAppStore((s) => s.setModal);
  const [report, setReport] = useState<DoctorReport | null>(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [copied, setCopied] = useState(false);

  const load = async () => {
    setLoading(true);
    setError(null);
    try {
      const res = await ipc.doctor(true);
      setReport(res);
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    void load();
  }, []);

  const copyRedactedJson = async () => {
    if (!report) return;
    await navigator.clipboard?.writeText(JSON.stringify(report, null, 2));
    setCopied(true);
    setTimeout(() => setCopied(false), 2000);
  };

  return (
    <div className="modal-backdrop" onClick={() => setModal({ kind: "none" })}>
      <div className="modal-box" onClick={(e) => e.stopPropagation()} role="dialog" aria-label="tCosmos Doctor">
        <div className="modal-header">
          <h2>
            <Activity size={16} />
            <span>tCosmos Doctor — Read-Only System Diagnostics</span>
          </h2>
          <div style={{ display: "flex", gap: 6 }}>
            <button className="btn-secondary" onClick={() => void copyRedactedJson()} disabled={!report}>
              {copied ? <Check size={13} /> : <Copy size={13} />}
              <span>{copied ? "Copied JSON" : "Copy Redacted Report"}</span>
            </button>
            <button className="btn-icon" onClick={() => void load()} disabled={loading} title="Refresh">
              <RefreshCw size={15} />
            </button>
            <button className="btn-icon" onClick={() => setModal({ kind: "none" })} title="Close" aria-label="Close">
              <X size={16} />
            </button>
          </div>
        </div>

        <div className="modal-body">
          {error && (
            <div className="alert-box warn" role="alert">
              Could not run the checks: {error}
            </div>
          )}
          {!report && loading && <div role="status">Running checks...</div>}
          {report && (
            <>
              <div className="stat-cards">
                <div className="stat-card">
                  <div className="stat-label">Operating System</div>
                  <div className="stat-value" style={{ fontSize: 13 }}>
                    {report.capabilities.osVersion}
                  </div>
                </div>
                <div className="stat-card">
                  <div className="stat-label">Architecture</div>
                  <div className="stat-value mono" style={{ fontSize: 14 }}>
                    {report.capabilities.architecture}
                  </div>
                </div>
                <div className="stat-card">
                  <div className="stat-label">ConPTY Backend</div>
                  <div
                    className="stat-value"
                    style={{
                      fontSize: 14,
                      color: report.capabilities.conptySupported ? "var(--success)" : "var(--danger)",
                    }}
                  >
                    {report.capabilities.conptySupported ? "Native Win32 Ready" : "Unavailable"}
                  </div>
                </div>
                <div className="stat-card">
                  <div className="stat-label">Job Object Cleanup</div>
                  <div className="stat-value" style={{ fontSize: 14 }}>
                    {report.capabilities.jobObjectTreeCleanup ? "Enabled" : "Degraded"}
                  </div>
                </div>
              </div>

              <div>
                <div className="sidebar-section-header">Discovered Shell Profiles</div>
                <table className="data-table">
                  <thead>
                    <tr>
                      <th>Name</th>
                      <th>Shell</th>
                      <th>Status</th>
                      <th>Executable (Redacted)</th>
                    </tr>
                  </thead>
                  <tbody>
                    {report.discoveredProfiles.map((p) => (
                      <tr key={p.id}>
                        <td>{p.name}</td>
                        <td>{shellLabel(p.shell)}</td>
                        <td style={{ color: p.available ? "var(--success)" : "var(--danger)" }}>
                          {p.available ? "Available" : p.unavailableReason ?? "Missing"}
                        </td>
                        <td className="mono">{p.executable ?? "—"}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>

              {report.recentFailures.length > 0 && (
                <div>
                  <div className="sidebar-section-header">Recent Launch Failures</div>
                  <table className="data-table">
                    <thead>
                      <tr>
                        <th>Time</th>
                        <th>Profile</th>
                        <th>Stage</th>
                        <th>Exit Code</th>
                      </tr>
                    </thead>
                    <tbody>
                      {report.recentFailures.map((f) => (
                        <tr key={f.sessionId}>
                          <td className="mono">{new Date(f.occurredAt).toLocaleTimeString()}</td>
                          <td>{f.profileId}</td>
                          <td className="mono">{f.stage}</td>
                          <td className="mono">{f.exitCode ?? "—"}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}

              <div>
                <div className="sidebar-section-header">Structured Diagnostic Events (Redacted)</div>
                <div
                  style={{
                    maxHeight: 200,
                    overflowY: "auto",
                    border: "1px solid var(--border)",
                    borderRadius: 6,
                    background: "var(--bg-root)",
                    padding: 8,
                    fontFamily: "var(--font-mono)",
                    fontSize: 11,
                  }}
                >
                  {report.recentEvents.length === 0 ? (
                    <div style={{ color: "var(--text-muted)" }}>No diagnostic events recorded yet.</div>
                  ) : (
                    report.recentEvents.map((ev) => (
                      <div key={ev.id} style={{ padding: "2px 0", borderBottom: "1px solid rgba(31,45,66,0.4)" }}>
                        <span style={{ color: "var(--text-muted)" }}>
                          {new Date(ev.timestamp).toLocaleTimeString()}
                        </span>{" "}
                        <span style={{ color: "var(--accent)" }}>[{ev.category}]</span>{" "}
                        <span>{ev.message}</span>
                      </div>
                    ))
                  )}
                </div>
              </div>

              <div className="alert-box info">
                {report.notes.map((n, i) => (
                  <div key={i}>• {n}</div>
                ))}
              </div>
            </>
          )}
        </div>
      </div>
    </div>
  );
};
