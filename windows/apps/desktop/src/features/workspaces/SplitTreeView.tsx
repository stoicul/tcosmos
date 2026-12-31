import React, { useRef, useState } from "react";
import type { LayoutNode } from "../../bridge/types";
import { useAppStore } from "../../stores/appStore";
import { TerminalPane } from "../terminal/TerminalPane";

interface Props {
  node: LayoutNode;
}

export const SplitTreeView: React.FC<Props> = ({ node }) => {
  const resizeSplit = useAppStore((s) => s.resizeSplit);
  const persistWorkspaces = useAppStore((s) => s.persistWorkspaces);
  const containerRef = useRef<HTMLDivElement | null>(null);
  const [dragging, setDragging] = useState(false);

  if (node.type === "terminal") {
    return (
      <TerminalPane
        key={node.paneId}
        paneId={node.paneId}
        profileId={node.profileId}
        initialTheme={node.theme}
      />
    );
  }

  const handleMouseDown = (e: React.MouseEvent) => {
    e.preventDefault();
    setDragging(true);
    const isHorizontal = node.direction === "horizontal";

    const onMove = (ev: MouseEvent) => {
      if (!containerRef.current) return;
      const rect = containerRef.current.getBoundingClientRect();
      const ratio = isHorizontal
        ? (ev.clientX - rect.left) / Math.max(1, rect.width)
        : (ev.clientY - rect.top) / Math.max(1, rect.height);
      resizeSplit(node.splitId, ratio);
    };

    const onUp = () => {
      setDragging(false);
      window.removeEventListener("mousemove", onMove);
      window.removeEventListener("mouseup", onUp);
      void persistWorkspaces();
    };

    window.addEventListener("mousemove", onMove);
    window.addEventListener("mouseup", onUp);
  };

  const firstPct = `${(node.ratio * 100).toFixed(2)}%`;
  const secondPct = `${((1 - node.ratio) * 100).toFixed(2)}%`;

  return (
    <div ref={containerRef} className={`split-container ${node.direction}`}>
      <div className="split-child" style={{ flexBasis: firstPct, flexGrow: 0, flexShrink: 0 }}>
        <SplitTreeView node={node.first} />
      </div>
      <div
        className={`split-sash ${node.direction} ${dragging ? "dragging" : ""}`}
        onMouseDown={handleMouseDown}
        onDoubleClick={() => {
          resizeSplit(node.splitId, 0.5);
          void persistWorkspaces();
        }}
        title="Drag to resize, double-click to reset"
        role="separator"
        aria-orientation={node.direction === "horizontal" ? "vertical" : "horizontal"}
      />
      <div className="split-child" style={{ flexBasis: secondPct, flexGrow: 1, flexShrink: 1 }}>
        <SplitTreeView node={node.second} />
      </div>
    </div>
  );
};
