import React from "react";
import type { TerminalProgressState } from "./oscProgress";

interface Props {
  progress: TerminalProgressState;
  accentColor?: string;
}

export const OscProgressBar: React.FC<Props> = ({ progress, accentColor }) => {
  if (progress.kind === "hidden") return null;

  const color =
    progress.kind === "error"
      ? "var(--danger, #f87171)"
      : progress.kind === "paused"
        ? "var(--warning, #fbbf24)"
        : accentColor ?? "var(--accent, #38bdf8)";

  const pct = Math.max(0, Math.min(100, progress.percent ?? 0));

  return (
    <div
      className="osc-progress-track"
      aria-hidden="true"
      style={{ "--progress-color": color } as React.CSSProperties}
    >
      {progress.kind === "indeterminate" ? (
        <div className="osc-progress-indeterminate" />
      ) : (
        <div
          className="osc-progress-fill"
          style={{ width: `${pct}%` }}
        />
      )}
    </div>
  );
};
