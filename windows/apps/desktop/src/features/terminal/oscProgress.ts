export type TerminalProgressKind =
  | "hidden"
  | "normal"
  | "error"
  | "indeterminate"
  | "paused";

export interface TerminalProgressState {
  kind: TerminalProgressKind;
  percent: number | null;
}

const PROGRESS_PRIORITY: Record<TerminalProgressKind, number> = {
  hidden: 0,
  indeterminate: 1,
  normal: 2,
  paused: 3,
  error: 4,
};

/**
 * Parses an OSC 9;4 payload (either `"4;1;65"` received inside an OSC 9 handler
 * or `"9;4;1;65"` if passed with the leading code). Returns `null` for non-4 subcommands
 * such as `OSC 9;9` (CWD).
 */
export function parseOsc94Payload(raw: string): TerminalProgressState | null {
  const trimmed = raw.trim();
  const body = trimmed.startsWith("9;") ? trimmed.slice(2) : trimmed;
  const parts = body.split(";");
  if (parts[0] !== "4" || parts.length < 2) {
    return null;
  }

  const stateCode = Number.parseInt(parts[1].trim(), 10);
  if (!Number.isFinite(stateCode)) {
    return null;
  }

  const rawPercent =
    parts.length >= 3 && parts[2].trim().length > 0
      ? Number.parseInt(parts[2].trim(), 10)
      : null;
  const clamped =
    rawPercent !== null && Number.isFinite(rawPercent)
      ? Math.max(0, Math.min(100, rawPercent))
      : null;

  switch (stateCode) {
    case 0:
      return { kind: "hidden", percent: null };
    case 1:
      return { kind: "normal", percent: clamped ?? 0 };
    case 2:
      return { kind: "error", percent: clamped ?? 100 };
    case 3:
      return { kind: "indeterminate", percent: null };
    case 4:
      return { kind: "paused", percent: clamped ?? 0 };
    default:
      return null;
  }
}

export function mostProminentProgress(
  states: ReadonlyArray<TerminalProgressState | null | undefined>,
): TerminalProgressState | null {
  let best: TerminalProgressState | null = null;
  for (const s of states) {
    if (!s || s.kind === "hidden") continue;
    if (!best) {
      best = s;
      continue;
    }
    const pDiff = PROGRESS_PRIORITY[s.kind] - PROGRESS_PRIORITY[best.kind];
    if (pDiff > 0 || (pDiff === 0 && (s.percent ?? 0) > (best.percent ?? 0))) {
      best = s;
    }
  }
  return best;
}

export function formatProgressBadge(progress: TerminalProgressState): string {
  switch (progress.kind) {
    case "indeterminate":
      return "working…";
    case "paused":
      return `paused ${progress.percent ?? 0}%`;
    case "error":
      return `err ${progress.percent ?? 100}%`;
    case "normal":
      return `${progress.percent ?? 0}%`;
    case "hidden":
      return "";
  }
}
