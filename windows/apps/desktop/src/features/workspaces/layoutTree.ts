import type { LayoutNode, SplitDirection } from "../../bridge/types";

export type TerminalLeaf = Extract<LayoutNode, { type: "terminal" }>;

export function makePaneId(): string {
  return `pane-${Math.random().toString(36).slice(2, 10)}`;
}

export function makeSplitId(): string {
  return `split-${Math.random().toString(36).slice(2, 10)}`;
}

export function createTerminalLeaf(
  profileId: string,
  cwd?: string | null,
  paneId?: string,
  theme?: string | null,
  textColor?: string | null,
): LayoutNode {
  return {
    type: "terminal",
    paneId: paneId ?? makePaneId(),
    profileId,
    title: null,
    cwd: cwd ?? null,
    theme: theme ?? null,
    textColor: textColor ?? null,
  };
}

/**
 * Clone a layout tree with fresh paneIds and splitIds for tab duplication.
 * Preserves profileIds, split ratios/directions, per-pane color themes, and CWDs.
 */
export function cloneLayoutWithFreshIds(
  node: LayoutNode,
  cwdLookup?: (oldPaneId: string) => string | null | undefined,
): { tree: LayoutNode; paneMapping: Array<{ oldPaneId: string; newPaneId: string; profileId: string; cwd?: string | null; theme?: string | null; textColor?: string | null }> } {
  if (node.type === "terminal") {
    const newPaneId = makePaneId();
    const resolvedCwd = cwdLookup?.(node.paneId) ?? node.cwd ?? null;
    const leaf: LayoutNode = {
      type: "terminal",
      paneId: newPaneId,
      profileId: node.profileId,
      title: node.title ?? null,
      cwd: resolvedCwd,
      theme: node.theme ?? null,
      textColor: node.textColor ?? null,
    };
    return {
      tree: leaf,
      paneMapping: [
        {
          oldPaneId: node.paneId,
          newPaneId,
          profileId: node.profileId,
          cwd: resolvedCwd,
          theme: node.theme ?? null,
          textColor: node.textColor ?? null,
        },
      ],
    };
  }
  const left = cloneLayoutWithFreshIds(node.first, cwdLookup);
  const right = cloneLayoutWithFreshIds(node.second, cwdLookup);
  return {
    tree: {
      type: "split",
      splitId: makeSplitId(),
      direction: node.direction,
      ratio: node.ratio,
      first: left.tree,
      second: right.tree,
    },
    paneMapping: [...left.paneMapping, ...right.paneMapping],
  };
}

/**
 * Split a target terminal pane into two panes (horizontal = side-by-side, vertical = top/bottom).
 */
export function splitPane(
  node: LayoutNode,
  targetPaneId: string,
  direction: SplitDirection,
  newProfileId: string,
  newCwd?: string | null,
  newTheme?: string | null,
): { tree: LayoutNode; newPaneId: string | null } {
  if (node.type === "terminal") {
    if (node.paneId !== targetPaneId) {
      return { tree: node, newPaneId: null };
    }
    const newPaneId = makePaneId();
    const next: LayoutNode = {
      type: "split",
      splitId: makeSplitId(),
      direction,
      ratio: 0.5,
      first: node,
      second: createTerminalLeaf(newProfileId, newCwd ?? node.cwd, newPaneId, newTheme ?? node.theme, node.textColor ?? null),
    };
    return { tree: next, newPaneId };
  }

  const left = splitPane(node.first, targetPaneId, direction, newProfileId, newCwd, newTheme);
  if (left.newPaneId) {
    return {
      tree: { ...node, first: left.tree },
      newPaneId: left.newPaneId,
    };
  }
  const right = splitPane(node.second, targetPaneId, direction, newProfileId, newCwd, newTheme);
  if (right.newPaneId) {
    return {
      tree: { ...node, second: right.tree },
      newPaneId: right.newPaneId,
    };
  }
  return { tree: node, newPaneId: null };
}

export function closePane(node: LayoutNode, targetPaneId: string): LayoutNode | null {
  if (node.type === "terminal") {
    return node.paneId === targetPaneId ? null : node;
  }
  if (node.first.type === "terminal" && node.first.paneId === targetPaneId) {
    return node.second;
  }
  if (node.second.type === "terminal" && node.second.paneId === targetPaneId) {
    return node.first;
  }
  const nextFirst = closePane(node.first, targetPaneId);
  if (nextFirst === null) {
    return node.second;
  }
  const nextSecond = closePane(node.second, targetPaneId);
  if (nextSecond === null) {
    return nextFirst;
  }
  return { ...node, first: nextFirst, second: nextSecond };
}

export function updateSplitRatio(
  node: LayoutNode,
  splitId: string,
  ratio: number,
): LayoutNode {
  const clamped = Math.min(0.85, Math.max(0.15, ratio));
  if (node.type === "terminal") {
    return node;
  }
  if (node.splitId === splitId) {
    return { ...node, ratio: clamped };
  }
  return {
    ...node,
    first: updateSplitRatio(node.first, splitId, clamped),
    second: updateSplitRatio(node.second, splitId, clamped),
  };
}

export function collectPaneIds(node: LayoutNode): string[] {
  if (node.type === "terminal") {
    return [node.paneId];
  }
  return [...collectPaneIds(node.first), ...collectPaneIds(node.second)];
}

export function findPaneLeaf(
  node: LayoutNode,
  paneId: string,
): Extract<LayoutNode, { type: "terminal" }> | null {
  if (node.type === "terminal") {
    return node.paneId === paneId ? node : null;
  }
  return findPaneLeaf(node.first, paneId) ?? findPaneLeaf(node.second, paneId);
}

export function updatePaneProfile(
  node: LayoutNode,
  paneId: string,
  profileId: string,
): LayoutNode {
  if (node.type === "terminal") {
    return node.paneId === paneId ? { ...node, profileId } : node;
  }
  return {
    ...node,
    first: updatePaneProfile(node.first, paneId, profileId),
    second: updatePaneProfile(node.second, paneId, profileId),
  };
}

export function updatePaneTheme(
  node: LayoutNode,
  paneId: string,
  theme: string | null,
): LayoutNode {
  if (node.type === "terminal") {
    return node.paneId === paneId ? { ...node, theme } : node;
  }
  return {
    ...node,
    first: updatePaneTheme(node.first, paneId, theme),
    second: updatePaneTheme(node.second, paneId, theme),
  };
}

export function updatePaneTextColor(
  node: LayoutNode,
  paneId: string,
  textColor: string | null,
): LayoutNode {
  if (node.type === "terminal") {
    return node.paneId === paneId ? { ...node, textColor } : node;
  }
  return {
    ...node,
    first: updatePaneTextColor(node.first, paneId, textColor),
    second: updatePaneTextColor(node.second, paneId, textColor),
  };
}

export function updatePaneCwd(
  node: LayoutNode,
  paneId: string,
  cwd: string | null,
): LayoutNode {
  if (node.type === "terminal") {
    return node.paneId === paneId ? { ...node, cwd } : node;
  }
  return {
    ...node,
    first: updatePaneCwd(node.first, paneId, cwd),
    second: updatePaneCwd(node.second, paneId, cwd),
  };
}

export function collectTerminalLeaves(
  node: LayoutNode,
): Array<Extract<LayoutNode, { type: "terminal" }>> {
  if (node.type === "terminal") {
    return [node];
  }
  return [...collectTerminalLeaves(node.first), ...collectTerminalLeaves(node.second)];
}
