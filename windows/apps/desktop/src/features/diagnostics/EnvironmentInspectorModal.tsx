import React, { useEffect, useState } from "react";
import { Eye, EyeOff, GitCompare, Layers, RefreshCw, ShieldCheck, X } from "lucide-react";
import { ipc } from "../../bridge/ipc";
import type {
  EnvironmentBaseMode,
  EnvironmentDiagnosticReport,
  EnvironmentDiffReport,
} from "../../bridge/types";
import { useAppStore } from "../../stores/appStore";

interface Props {
  initialMode?: EnvironmentBaseMode;
  initialTab?: "vars" | "path" | "compare";
  profileId?: string;
}

export const EnvironmentInspectorModal: React.FC<Props> = ({
  initialMode = "inherit",
  initialTab = "vars",
  profileId,
}) => {
  const setModal = useAppStore((s) => s.setModal);
  const profiles = useAppStore((s) => s.profiles);

  const [tab, setTab] = useState<"vars" | "path" | "compare">(initialTab);
  const [mode, setMode] = useState<EnvironmentBaseMode>(initialMode);
  const [selectedProfileId, setSelectedProfileId] = useState<string>(profileId ?? "");
  const [checkPaths, setCheckPaths] = useState(false);
  const [revealNonSensitive, setRevealNonSensitive] = useState(false);
  const [filter, setFilter] = useState("");
  const [report, setReport] = useState<EnvironmentDiagnosticReport | null>(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const [compareBase, setCompareBase] = useState<EnvironmentBaseMode>("inherit");
  const [compareTarget, setCompareTarget] = useState<EnvironmentBaseMode>("fresh");
  const [diff, setDiff] = useState<EnvironmentDiffReport | null>(null);

  const loadInspection = async () => {
    setLoading(true);
    setError(null);
    try {
      const res = await ipc.inspectEnvironment({
        mode,
        profileId: selectedProfileId || null,
        checkPaths,
        revealNonSensitive,
      });
      setReport(res);
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    } finally {
      setLoading(false);
    }
  };

  const loadDiff = async () => {
    setLoading(true);
    setError(null);
    try {
      const res = await ipc.compareEnvironments(compareBase, compareTarget);
      setDiff(res);
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    if (tab !== "compare") {
      void loadInspection();
    } else {
      void loadDiff();
    }
  }, [tab, mode, selectedProfileId, checkPaths, revealNonSensitive, compareBase, compareTarget]);

  const filteredVars = (report?.variables ?? []).filter((v) =>
    v.name.toLowerCase().includes(filter.trim().toLowerCase()),
  );

  return (
    <div className="modal-backdrop" onClick={() => setModal({ kind: "none" })}>
      <div className="modal-box" onClick={(e) => e.stopPropagation()} role="dialog" aria-label="Environment Inspector">
        <div className="modal-header">
          <h2>
            <Layers size={16} />
            <span>Windows Environment Inspector & Diff</span>
          </h2>
          <button className="btn-icon" onClick={() => setModal({ kind: "none" })} title="Close" aria-label="Close">
            <X size={16} />
          </button>
        </div>

        <div className="modal-body">
          {error && (
            <div className="alert-box warn" role="alert">
              Could not inspect the environment: {error}
            </div>
          )}
          <div className="subtabs">
            <button
              className={`subtab ${tab === "vars" ? "active" : ""}`}
              onClick={() => setTab("vars")}
            >
              Variables & Block Size
            </button>
            <button
              className={`subtab ${tab === "path" ? "active" : ""}`}
              onClick={() => setTab("path")}
            >
              PATH & PSModulePath Analysis
            </button>
            <button
              className={`subtab ${tab === "compare" ? "active" : ""}`}
              onClick={() => setTab("compare")}
            >
              <GitCompare size={13} /> Compare Modes
            </button>
          </div>

          {tab !== "compare" && (
            <>
              <div style={{ display: "flex", flexWrap: "wrap", gap: 10, alignItems: "center" }}>
                <select
                  value={mode}
                  onChange={(e) => setMode(e.target.value as EnvironmentBaseMode)}
                  style={{
                    background: "var(--bg-root)",
                    border: "1px solid var(--border-strong)",
                    borderRadius: 6,
                    padding: "5px 8px",
                  }}
                >
                  <option value="inherit">Base: Inherit (Host Process)</option>
                  <option value="fresh">Base: Fresh Windows Login (CreateEnvironmentBlock)</option>
                  <option value="minimal">Base: Minimal Diagnostic</option>
                </select>

                <select
                  value={selectedProfileId}
                  onChange={(e) => setSelectedProfileId(e.target.value)}
                  style={{
                    background: "var(--bg-root)",
                    border: "1px solid var(--border-strong)",
                    borderRadius: 6,
                    padding: "5px 8px",
                  }}
                >
                  <option value="">No profile overlay</option>
                  {profiles.map((p) => (
                    <option key={p.id} value={p.id}>
                      Overlay: {p.name}
                    </option>
                  ))}
                </select>

                <button
                  className="btn-secondary"
                  onClick={() => setRevealNonSensitive((v) => !v)}
                  title="Sensitive variables (TOKEN, SECRET, PASSWORD, KEY) always remain redacted"
                >
                  {revealNonSensitive ? <EyeOff size={13} /> : <Eye size={13} />}
                  <span>{revealNonSensitive ? "Hide Values" : "Reveal Non-Sensitive"}</span>
                </button>

                {tab === "path" && (
                  <label style={{ display: "flex", alignItems: "center", gap: 6, fontSize: 12 }}>
                    <input
                      type="checkbox"
                      checked={checkPaths}
                      onChange={(e) => setCheckPaths(e.target.checked)}
                    />
                    Verify local PATH directories (skips UNC)
                  </label>
                )}

                <button className="btn-icon" title="Refresh environment inspection" onClick={() => void loadInspection()} disabled={loading}>
                  <RefreshCw size={14} />
                </button>
              </div>

              {report && (
                <>
                  <div className="stat-cards">
                    <div className="stat-card">
                      <div className="stat-label">Variables</div>
                      <div className="stat-value">{report.variableCount}</div>
                    </div>
                    <div className="stat-card">
                      <div className="stat-label">UTF-16 Block Size</div>
                      <div className="stat-value mono">{report.totalUtf16BlockUnits.toLocaleString()}</div>
                    </div>
                    <div className="stat-card">
                      <div className="stat-label">Largest Variable</div>
                      <div className="stat-value mono" style={{ fontSize: 13 }}>
                        {report.maxVariableName ?? "—"} ({report.maxVariableValueUtf16Len})
                      </div>
                    </div>
                    <div className="stat-card">
                      <div className="stat-label">PATH Entries / Dupes</div>
                      <div className="stat-value">
                        {report.pathDiagnostics.entryCount} / {report.pathDiagnostics.duplicateCandidateCount}
                      </div>
                    </div>
                  </div>

                  {report.warnings.length > 0 && (
                    <div className="alert-box warn">
                      <strong>Measured Environment Warnings:</strong>
                      <ul style={{ margin: "4px 0 0 18px", padding: 0 }}>
                        {report.warnings.map((w, i) => (
                          <li key={i}>{w}</li>
                        ))}
                      </ul>
                    </div>
                  )}

                  {tab === "vars" && (
                    <>
                      <input
                        placeholder="Filter environment variable name..."
                        value={filter}
                        onChange={(e) => setFilter(e.target.value)}
                        style={{
                          background: "var(--bg-root)",
                          border: "1px solid var(--border-strong)",
                          borderRadius: 6,
                          padding: "6px 10px",
                        }}
                      />
                      <table className="data-table">
                        <thead>
                          <tr>
                            <th>Name</th>
                            <th>UTF-16 Length</th>
                            <th>Source</th>
                            <th>Value Preview</th>
                          </tr>
                        </thead>
                        <tbody>
                          {filteredVars.map((v) => (
                            <tr key={v.name}>
                              <td className="mono">
                                {v.name}
                                {v.isHiddenDrive && (
                                  <span className="shell-badge" style={{ marginLeft: 6 }}>
                                    hidden-drive
                                  </span>
                                )}
                              </td>
                              <td className="mono">{v.valueUtf16Len}</td>
                              <td>{v.source}</td>
                              <td className="mono" style={{ maxWidth: 340, overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>
                                {v.isSensitive ? (
                                  <span style={{ color: "var(--warning)" }}>
                                    <ShieldCheck size={12} style={{ verticalAlign: "middle", marginRight: 4 }} />
                                    redacted (sensitive)
                                  </span>
                                ) : v.valuePreview !== null && v.valuePreview !== undefined ? (
                                  v.valuePreview || "<empty>"
                                ) : (
                                  <span style={{ color: "var(--text-muted)" }}>&lt;lengths-only&gt;</span>
                                )}
                              </td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    </>
                  )}

                  {tab === "path" && (
                    <div style={{ display: "flex", flexDirection: "column", gap: 12 }}>
                      <div className="alert-box info">
                        PATH has <strong>{report.pathDiagnostics.entryCount}</strong> entries (
                        <strong>{report.pathDiagnostics.totalUtf16Len}</strong> UTF-16 units).
                        Previewed deduplication would reduce to{" "}
                        <strong>{report.pathDiagnostics.proposedDedupEntryCount}</strong> entries.
                        tCosmos never auto-truncates or modifies your Windows PATH.
                      </div>

                      <div className="stat-card">
                        <div className="stat-label">PSModulePath Diagnostics</div>
                        <div style={{ marginTop: 4, fontSize: 12 }}>
                          Present: <strong>{report.psModulePathDiagnostics.present ? "Yes" : "No"}</strong> · Entries:{" "}
                          <strong>{report.psModulePathDiagnostics.entryCount}</strong> · UTF-16 Length:{" "}
                          <strong className="mono">{report.psModulePathDiagnostics.totalUtf16Len}</strong> · PS 5.1 paths:{" "}
                          <strong>{report.psModulePathDiagnostics.hasPowershell51Paths ? "Yes" : "No"}</strong> · PS 7 paths:{" "}
                          <strong>{report.psModulePathDiagnostics.hasPowershell7Paths ? "Yes" : "No"}</strong>
                        </div>
                      </div>

                      <table className="data-table">
                        <thead>
                          <tr>
                            <th>#</th>
                            <th>PATH Entry</th>
                            <th>Flags</th>
                          </tr>
                        </thead>
                        <tbody>
                          {report.pathDiagnostics.entries.map((entry) => (
                            <tr key={entry.index}>
                              <td className="mono">{entry.index + 1}</td>
                              <td className="mono" style={{ wordBreak: "break-all" }}>
                                {entry.raw || "<empty segment>"}
                              </td>
                              <td>
                                {entry.isDuplicateCandidate && <span className="shell-badge">duplicate</span>}{" "}
                                {entry.isUncOrNetwork && <span className="shell-badge">UNC</span>}{" "}
                                {entry.hasUnresolvedPlaceholder && <span className="shell-badge">%VAR%</span>}{" "}
                                {entry.hasMalformedQuotes && <span className="shell-badge">bad-quotes</span>}{" "}
                                {entry.exists === false && (
                                  <span className="shell-badge" style={{ color: "var(--danger)" }}>
                                    missing
                                  </span>
                                )}
                              </td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    </div>
                  )}
                </>
              )}
            </>
          )}

          {tab === "compare" && (
            <div style={{ display: "flex", flexDirection: "column", gap: 12 }}>
              <div style={{ display: "flex", gap: 10, alignItems: "center" }}>
                <select
                  value={compareBase}
                  onChange={(e) => setCompareBase(e.target.value as EnvironmentBaseMode)}
                  style={{
                    background: "var(--bg-root)",
                    border: "1px solid var(--border-strong)",
                    borderRadius: 6,
                    padding: "5px 8px",
                  }}
                >
                  <option value="inherit">Base: Inherit</option>
                  <option value="fresh">Base: Fresh Windows Login</option>
                  <option value="minimal">Base: Minimal Diagnostic</option>
                </select>
                <span>→</span>
                <select
                  value={compareTarget}
                  onChange={(e) => setCompareTarget(e.target.value as EnvironmentBaseMode)}
                  style={{
                    background: "var(--bg-root)",
                    border: "1px solid var(--border-strong)",
                    borderRadius: 6,
                    padding: "5px 8px",
                  }}
                >
                  <option value="fresh">Against: Fresh Windows Login</option>
                  <option value="minimal">Against: Minimal Diagnostic</option>
                  <option value="inherit">Against: Inherit</option>
                </select>
                <button className="btn-icon" title="Refresh environment diff" onClick={() => void loadDiff()} disabled={loading}>
                  <RefreshCw size={14} />
                </button>
              </div>

              {diff && (
                <>
                  <div className="stat-cards">
                    <div className="stat-card">
                      <div className="stat-label">UTF-16 Block Delta</div>
                      <div className="stat-value mono" style={{ fontSize: 14 }}>
                        {diff.baseTotalUtf16Units} → {diff.targetTotalUtf16Units}
                      </div>
                    </div>
                    <div className="stat-card">
                      <div className="stat-label">Added</div>
                      <div className="stat-value" style={{ color: "var(--success)" }}>
                        +{diff.added.length}
                      </div>
                    </div>
                    <div className="stat-card">
                      <div className="stat-label">Removed</div>
                      <div className="stat-value" style={{ color: "var(--danger)" }}>
                        -{diff.removed.length}
                      </div>
                    </div>
                    <div className="stat-card">
                      <div className="stat-label">Changed / Same</div>
                      <div className="stat-value">
                        {diff.changed.length} / {diff.unchangedCount}
                      </div>
                    </div>
                  </div>

                  <table className="data-table">
                    <thead>
                      <tr>
                        <th>Change</th>
                        <th>Variable Name</th>
                        <th>UTF-16 Length (Base → Target)</th>
                      </tr>
                    </thead>
                    <tbody>
                      {diff.added.map((it) => (
                        <tr key={`add-${it.name}`}>
                          <td style={{ color: "var(--success)" }}>+ Added</td>
                          <td className="mono">{it.name}</td>
                          <td className="mono">— → {it.targetUtf16Len ?? 0}</td>
                        </tr>
                      ))}
                      {diff.changed.map((it) => (
                        <tr key={`chg-${it.name}`}>
                          <td style={{ color: "var(--warning)" }}>~ Changed</td>
                          <td className="mono">{it.name}</td>
                          <td className="mono">
                            {it.baseUtf16Len ?? 0} → {it.targetUtf16Len ?? 0}
                          </td>
                        </tr>
                      ))}
                      {diff.removed.map((it) => (
                        <tr key={`rem-${it.name}`}>
                          <td style={{ color: "var(--danger)" }}>- Removed</td>
                          <td className="mono">{it.name}</td>
                          <td className="mono">{it.baseUtf16Len ?? 0} → —</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </>
              )}
            </div>
          )}
        </div>
      </div>
    </div>
  );
};
