export type CommandBlockStatus = "running" | "success" | "error" | "idle";

export interface CommandBlockInput {
  id: string;
  promptLine: number;
  endLine: number | null;
  exitCode: number | null;
  isRunning: boolean;
  hasExecuted: boolean;
  commandText: string | null;
}

export interface CommandBlockRail {
  id: string;
  topPct: number;
  heightPct: number;
  status: CommandBlockStatus;
  commandText: string | null;
  promptLine: number;
  hasExecuted: boolean;
}

export interface CommandMinimapTick {
  id: string;
  topPct: number;
  line: number;
  status: CommandBlockStatus;
  commandText: string | null;
}

export interface StickyCommandBlock {
  id: string;
  commandText: string | null;
  status: CommandBlockStatus;
  exitCode: number | null;
  promptLine: number;
}

export interface VisibleColorSwatch {
  key: string;
  visualRow: number;
  startCol: number;
  endCol: number;
  hasLeadingSpace: boolean;
  cssColor: string;
  rows: number;
  cols: number;
}

export interface VisibleInlineImage {
  id: string;
  visualRow: number;
  rows: number;
  dataUrl: string;
  name: string | null;
}

export interface CommandBlockSnapshot {
  rails: CommandBlockRail[];
  ticks: CommandMinimapTick[];
  stickyBlock: StickyCommandBlock | null;
  colorSwatches?: VisibleColorSwatch[];
  inlineImages?: VisibleInlineImage[];
}

export function resolveBlockStatus(block: Pick<CommandBlockInput, "isRunning" | "exitCode" | "hasExecuted">): CommandBlockStatus {
  if (block.isRunning) return "running";
  if (block.exitCode !== null) {
    return block.exitCode === 0 ? "success" : "error";
  }
  return block.hasExecuted ? "running" : "idle";
}

export function extractCommandFromLine(rawLine: string): string | null {
  const trimmed = rawLine.trim();
  if (!trimmed) return null;

  // Strip common prompt suffixes (PowerShell `PS ...>`, Bash/Zsh `$ `, `% `, `❯ `, `➜ `, `# `, `> `)
  const markers = ["❯ ", "➜ ", "$ ", "% ", "# ", "> "];
  let bestIndex = -1;
  let markerLen = 0;
  for (const m of markers) {
    const idx = trimmed.lastIndexOf(m);
    if (idx > bestIndex) {
      bestIndex = idx;
      markerLen = m.length;
    }
  }
  if (bestIndex >= 0) {
    const after = trimmed.slice(bestIndex + markerLen).trim();
    if (after.length > 0) return after;
  }
  return trimmed;
}

export function projectCommandBlocks(
  blocks: ReadonlyArray<CommandBlockInput>,
  viewportY: number,
  rows: number,
  totalLines: number,
): CommandBlockSnapshot {
  const safeRows = Math.max(1, rows);
  const safeTotal = Math.max(1, totalLines);
  const viewTop = Math.max(0, viewportY);
  const viewBottom = viewTop + safeRows - 1;

  const rails: CommandBlockRail[] = [];
  const ticks: CommandMinimapTick[] = [];
  let stickyBlock: StickyCommandBlock | null = null;

  for (const block of blocks) {
    const bStart = Math.max(0, block.promptLine);
    const bEnd = block.endLine !== null ? Math.max(bStart, block.endLine) : Math.max(bStart, safeTotal - 1);
    const status = resolveBlockStatus(block);

    ticks.push({
      id: block.id,
      topPct: Math.min(99.5, Math.max(0, (bStart / safeTotal) * 100)),
      line: bStart,
      status,
      commandText: block.commandText,
    });

    if (block.hasExecuted && bStart < viewTop && bEnd >= viewTop) {
      stickyBlock = {
        id: block.id,
        commandText: block.commandText,
        status,
        exitCode: block.exitCode,
        promptLine: bStart,
      };
    }

    if (bEnd < viewTop || bStart > viewBottom) {
      continue;
    }

    const visStart = Math.max(0, bStart - viewTop);
    const visEnd = Math.min(safeRows - 1, bEnd - viewTop);
    if (visEnd < visStart) continue;

    rails.push({
      id: block.id,
      topPct: (visStart / safeRows) * 100,
      heightPct: Math.max(1.5, ((visEnd - visStart + 1) / safeRows) * 100),
      status,
      commandText: block.commandText,
      promptLine: bStart,
      hasExecuted: block.hasExecuted,
    });
  }

  return { rails, ticks, stickyBlock };
}
