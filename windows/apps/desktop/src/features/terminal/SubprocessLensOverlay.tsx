import React, { useEffect, useMemo, useRef, useState } from "react";
import { Check, Clock, Copy, Cpu, HardDrive, Minimize2, Square } from "lucide-react";
import { ipc } from "../../bridge/ipc";
import type { SubprocessInfo } from "../../bridge/types";
import { terminalRegistry } from "./terminalRegistry";

interface Props {
  paneId: string;
  sessionId: string | null;
  isRunning: boolean;
  subprocesses: SubprocessInfo[];
  accentColor: string;
  topOffset: number;
}

function displayName(proc: SubprocessInfo): string {
  const trimmed = proc.name.trim();
  if (trimmed) return trimmed.replace(/\.exe$/i, "");
  const first = proc.cmdline.trim().split(/\s+/)[0] ?? "";
  if (first) {
    const parts = first.replace(/[/\\]+$/, "").split(/[/\\]/);
    return (parts[parts.length - 1] || first).replace(/\.exe$/i, "");
  }
  return `pid ${proc.pid}`;
}

function displayCommand(proc: SubprocessInfo): string {
  const trimmed = proc.cmdline.trim();
  return trimmed || displayName(proc);
}

function parentLabel(proc: SubprocessInfo): string {
  if (proc.parentName && proc.parentName.trim()) {
    return `${proc.parentName.replace(/\.exe$/i, "")} (${proc.ppid})`;
  }
  return `PID ${proc.ppid}`;
}

function formatBytes(bytes: number): string {
  if (!bytes || bytes <= 0) return "—";
  const mb = bytes / (1024 * 1024);
  if (mb >= 1024) return `${(mb / 1024).toFixed(1)} GB`;
  if (mb >= 10) return `${mb.toFixed(0)} MB`;
  return `${mb.toFixed(1)} MB`;
}

function formatCpu(ms: number): string {
  const sec = ms / 1000;
  if (sec < 0.05) return "0.0s";
  if (sec < 60) return `${sec.toFixed(1)}s`;
  const mins = Math.floor(sec / 60);
  const rem = Math.floor(sec % 60);
  return `${mins}m ${rem}s`;
}

function formatUptime(startSec: number, nowMs: number): string {
  if (!startSec || startSec <= 0) return "—";
  const elapsed = Math.max(0, Math.floor(nowMs / 1000) - startSec);
  if (elapsed < 60) return `${elapsed}s`;
  if (elapsed < 3600) return `${Math.floor(elapsed / 60)}m ${elapsed % 60}s`;
  return `${Math.floor(elapsed / 3600)}h ${Math.floor((elapsed % 3600) / 60)}m`;
}

function leafFolder(path: string): string {
  const clean = path.replace(/[/\\]+$/, "");
  const parts = clean.split(/[/\\]/).filter(Boolean);
  return parts[parts.length - 1] || path;
}

export const SubprocessLensOverlay: React.FC<Props> = ({
  paneId,
  sessionId,
  isRunning,
  subprocesses,
  accentColor,
  topOffset,
}) => {
  const [expandedPid, setExpandedPid] = useState<number | null>(null);
  const [pinnedExited, setPinnedExited] = useState<SubprocessInfo | null>(null);
  const [outputText, setOutputText] = useState("");
  const [outputSource, setOutputSource] = useState<"file" | "pipe" | "pty">("pty");
  const [copiedCmd, setCopiedCmd] = useState(false);
  const [copiedOut, setCopiedOut] = useState(false);
  const [nowMs, setNowMs] = useState(() => Date.now());
  const outputRef = useRef<HTMLDivElement | null>(null);

  const activeProcess = useMemo(() => {
    if (expandedPid === null) return null;
    return subprocesses.find((p) => p.pid === expandedPid) ?? pinnedExited;
  }, [expandedPid, subprocesses, pinnedExited]);

  const activeExited = useMemo(() => {
    if (expandedPid === null) return false;
    return !subprocesses.some((p) => p.pid === expandedPid);
  }, [expandedPid, subprocesses]);

  useEffect(() => {
    if (!isRunning) {
      setExpandedPid(null);
      setPinnedExited(null);
      setOutputText("");
    }
  }, [isRunning]);

  useEffect(() => {
    if (expandedPid === null) return;
    const match = subprocesses.find((p) => p.pid === expandedPid);
    if (match) {
      setPinnedExited(match);
    }
  }, [expandedPid, subprocesses]);

  useEffect(() => {
    if (expandedPid === null || !activeProcess) return;
    let cancelled = false;

    const refresh = async () => {
      setNowMs(Date.now());
      if (activeProcess.stdoutPath && sessionId) {
        try {
          const tail = await ipc.sessionsReadSubprocessOutput(sessionId, activeProcess.pid);
          if (!cancelled) {
            setOutputSource("file");
            setOutputText(tail ?? "");
          }
          return;
        } catch {
          // Fall back to shared PTY capture if file read fails
        }
      }
      if (!cancelled) {
        setOutputSource(activeProcess.stdoutIsPipe ? "pipe" : "pty");
        setOutputText(
          terminalRegistry.getSubprocessPtyOutput(
            paneId,
            activeProcess.pid,
            activeProcess.stdoutIsPipe,
          ),
        );
      }
    };

    void refresh();
    const timer = window.setInterval(() => {
      void refresh();
    }, 650);

    return () => {
      cancelled = true;
      window.clearInterval(timer);
    };
  }, [expandedPid, activeProcess, paneId, sessionId]);

  useEffect(() => {
    if (outputRef.current) {
      outputRef.current.scrollTop = outputRef.current.scrollHeight;
    }
  }, [outputText]);

  if (!isRunning || (subprocesses.length === 0 && !activeProcess)) {
    return null;
  }

  const expandLens = (proc: SubprocessInfo) => {
    setExpandedPid(proc.pid);
    setPinnedExited(proc);
    setNowMs(Date.now());
  };

  const collapseLens = () => {
    setExpandedPid(null);
    setPinnedExited(null);
    setOutputText("");
  };

  if (activeProcess) {
    const dotColor = activeExited
      ? "var(--danger, #f87171)"
      : activeProcess.stdoutIsPipe
        ? "var(--warning, #fbbf24)"
        : accentColor;
    const sourceBadge =
      outputSource === "file" && activeProcess.stdoutPath
        ? `File: ${leafFolder(activeProcess.stdoutPath)}`
        : outputSource === "pipe"
          ? `Piped → ${parentLabel(activeProcess)}`
          : "Shared PTY stream";

    return (
      <div
        className="subprocess-lens-card"
        style={{ top: topOffset, "--lens-accent": accentColor } as React.CSSProperties}
        onMouseDown={(e) => e.stopPropagation()}
      >
        <div className="subprocess-lens-header">
          <span className="subprocess-dot" style={{ background: dotColor }} />
          <span className="subprocess-lens-title">{displayName(activeProcess)}</span>
          <span className="shell-badge mono">PID {activeProcess.pid}</span>
          {activeProcess.parentName && (
            <span
              className="shell-badge"
              style={{ color: accentColor }}
              title={`Spawned by ${parentLabel(activeProcess)}`}
            >
              from {activeProcess.parentName.replace(/\.exe$/i, "")}
            </span>
          )}
          <span
            className="shell-badge"
            style={{ color: activeExited ? "var(--danger, #f87171)" : dotColor }}
          >
            {activeExited ? "Exited" : "Running"}
          </span>
          <div style={{ marginLeft: "auto", display: "inline-flex", gap: 4 }}>
            {!activeExited && sessionId && (
              <button
                type="button"
                className="btn-icon"
                style={{ width: 22, height: 22, color: "var(--danger, #f87171)" }}
                title={`Terminate PID ${activeProcess.pid}`}
                onClick={() => {
                  void ipc.sessionsTerminateSubprocess(sessionId, activeProcess.pid);
                }}
              >
                <Square size={11} />
              </button>
            )}
            <button
              type="button"
              className="btn-icon"
              style={{ width: 22, height: 22 }}
              title="Minimize Lens"
              onClick={collapseLens}
            >
              <Minimize2 size={12} />
            </button>
          </div>
        </div>

        <div className="subprocess-lens-metrics">
          <span>
            <Clock size={10} /> {formatUptime(activeProcess.startTimeUnixSec, nowMs)}
          </span>
          <span>·</span>
          <span>
            <HardDrive size={10} /> {formatBytes(activeProcess.residentBytes)}
          </span>
          <span>·</span>
          <span>
            <Cpu size={10} /> CPU {formatCpu(activeProcess.cpuTimeMs)}
          </span>
        </div>

        {subprocesses.length > 1 && (
          <div className="subprocess-switcher-row">
            {subprocesses.map((peer) => {
              const selected = peer.pid === activeProcess.pid;
              return (
                <button
                  key={peer.pid}
                  type="button"
                  className={`subprocess-switcher-pill ${selected ? "selected" : ""}`}
                  style={selected ? { borderColor: accentColor } : undefined}
                  onClick={() => expandLens(peer)}
                >
                  <span
                    className="subprocess-dot small"
                    style={{
                      background: peer.stdoutIsPipe ? "var(--warning, #fbbf24)" : accentColor,
                    }}
                  />
                  <span>{displayName(peer)}</span>
                  <span className="mono" style={{ color: "var(--text-muted)", fontSize: 9.5 }}>
                    {peer.pid}
                  </span>
                </button>
              );
            })}
          </div>
        )}

        <div className="subprocess-lens-section">
          <div className="subprocess-lens-section-head">
            <span>COMMAND</span>
            {activeProcess.cwd && (
              <span className="mono" title={activeProcess.cwd} style={{ color: "var(--text-secondary)" }}>
                {leafFolder(activeProcess.cwd)}
              </span>
            )}
            <button
              type="button"
              className="btn-secondary"
              style={{ marginLeft: "auto", padding: "1px 6px", fontSize: 10, display: "inline-flex", alignItems: "center", gap: 3 }}
              onClick={() => {
                void navigator.clipboard?.writeText(displayCommand(activeProcess));
                setCopiedCmd(true);
                window.setTimeout(() => setCopiedCmd(false), 900);
              }}
            >
              {copiedCmd ? <Check size={9.5} /> : <Copy size={9.5} />}
              <span>{copiedCmd ? "Copied" : "Copy"}</span>
            </button>
          </div>
          <div className="subprocess-lens-command mono">{displayCommand(activeProcess)}</div>
        </div>

        <div className="subprocess-lens-section" style={{ flex: 1, minHeight: 0 }}>
          <div className="subprocess-lens-section-head">
            <span>OUTPUT</span>
            <span
              className="shell-badge"
              style={{
                color:
                  outputSource === "file"
                    ? "var(--success)"
                    : outputSource === "pipe"
                      ? "var(--warning, #fbbf24)"
                      : accentColor,
              }}
              title={
                outputSource === "file" && activeProcess.stdoutPath
                  ? `Tailing redirected file: ${activeProcess.stdoutPath}`
                  : outputSource === "pipe"
                    ? `Child stdout is piped directly to ${parentLabel(activeProcess)}`
                    : "Terminal processes share one ConPTY stream unless redirected to a file"
              }
            >
              {sourceBadge}
            </span>
            {outputText && (
              <button
                type="button"
                className="btn-secondary"
                style={{ marginLeft: "auto", padding: "1px 6px", fontSize: 10, display: "inline-flex", alignItems: "center", gap: 3 }}
                onClick={() => {
                  void navigator.clipboard?.writeText(outputText);
                  setCopiedOut(true);
                  window.setTimeout(() => setCopiedOut(false), 900);
                }}
              >
                {copiedOut ? <Check size={9.5} /> : <Copy size={9.5} />}
                <span>{copiedOut ? "Copied" : "Copy"}</span>
              </button>
            )}
          </div>
          <div ref={outputRef} className="subprocess-lens-output mono">
            {outputText ? (
              outputText
            ) : (
              <span style={{ color: "var(--text-muted)" }}>
                {activeExited
                  ? "No output captured for this subprocess."
                  : activeProcess.stdoutIsPipe
                    ? `Stdout/stderr is piped privately to ${parentLabel(activeProcess)}.`
                    : "Waiting for output..."}
              </span>
            )}
          </div>
        </div>
      </div>
    );
  }

  return (
    <div
      className="subprocess-bubble-column"
      style={{ top: topOffset }}
      onMouseDown={(e) => e.stopPropagation()}
    >
      {subprocesses.map((proc) => {
        const dotColor = proc.stdoutIsPipe ? "var(--warning, #fbbf24)" : accentColor;
        return (
          <button
            key={proc.pid}
            type="button"
            className="subprocess-bubble-chip"
            title={`Inspect ${displayName(proc)} (PID ${proc.pid}, from ${parentLabel(proc)}): ${displayCommand(proc)}`}
            onClick={() => expandLens(proc)}
          >
            <span className="subprocess-dot" style={{ background: dotColor }} />
            {proc.depth > 2 && <span className="subprocess-depth-arrow">↳</span>}
            <span className="subprocess-bubble-name">{displayName(proc)}</span>
            <span className="subprocess-bubble-pid mono">{proc.pid}</span>
          </button>
        );
      })}
    </div>
  );
};
