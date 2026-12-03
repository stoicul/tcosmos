import { describe, expect, it } from "vitest";
import {
  cloneLayoutWithFreshIds,
  closePane,
  collectPaneIds,
  createTerminalLeaf,
  splitPane,
  updatePaneTheme,
  updateSplitRatio,
} from "./layoutTree";

describe("layoutTree", () => {
  it("splits panes, collects all pane IDs, and collapses cleanly on close", () => {
    const root = createTerminalLeaf("local.powershell51", "C:\\dev", "p1", "ocean");
    const s1 = splitPane(root, "p1", "horizontal", "local.cmd");
    expect(s1.newPaneId).toBeTruthy();
    const p2 = s1.newPaneId!;

    const s2 = splitPane(s1.tree, p2, "vertical", "local.gitbash", null, "homebrew");
    const p3 = s2.newPaneId!;

    expect(collectPaneIds(s2.tree)).toEqual(["p1", p2, p3]);

    const afterCloseP2 = closePane(s2.tree, p2);
    expect(afterCloseP2).not.toBeNull();
    expect(collectPaneIds(afterCloseP2!)).toEqual(["p1", p3]);

    const afterCloseP3 = closePane(afterCloseP2!, p3);
    expect(afterCloseP3).not.toBeNull();
    expect(afterCloseP3!.type).toBe("terminal");
    expect(collectPaneIds(afterCloseP3!)).toEqual(["p1"]);

    expect(closePane(afterCloseP3!, "p1")).toBeNull();
  });

  it("clones layout with fresh IDs preserving profiles, split ratios, CWDs, and color themes", () => {
    const root = createTerminalLeaf("local.powershell51", "C:\\dev", "p1", "ocean");
    const { tree, newPaneId } = splitPane(root, "p1", "horizontal", "local.gitbash", "C:\\repo", "homebrew");
    const themedTree = updatePaneTheme(tree, newPaneId!, "red-sands");

    const cloned = cloneLayoutWithFreshIds(themedTree, (oldId) =>
      oldId === "p1" ? "D:\\live-cwd" : undefined,
    );
    expect(cloned.paneMapping).toHaveLength(2);
    expect(cloned.paneMapping[0].newPaneId).not.toBe("p1");
    expect(cloned.paneMapping[0].cwd).toBe("D:\\live-cwd");
    expect(cloned.paneMapping[0].theme).toBe("ocean");
    expect(cloned.paneMapping[1].theme).toBe("red-sands");
  });

  it("clamps split ratios between 0.15 and 0.85", () => {
    const root = createTerminalLeaf("local.cmd", null, "p1");
    const { tree } = splitPane(root, "p1", "horizontal", "local.cmd");
    if (tree.type !== "split") throw new Error("expected split");
    const clampedHigh = updateSplitRatio(tree, tree.splitId, 0.99);
    const clampedLow = updateSplitRatio(tree, tree.splitId, 0.01);
    if (clampedHigh.type !== "split" || clampedLow.type !== "split") {
      throw new Error("expected split");
    }
    expect(clampedHigh.ratio).toBe(0.85);
    expect(clampedLow.ratio).toBe(0.15);
  });
});
