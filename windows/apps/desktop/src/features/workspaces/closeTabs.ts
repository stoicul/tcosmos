import { useAppStore } from "../../stores/appStore";
import { collectPaneIds } from "./layoutTree";

function activeTabs() {
  const s = useAppStore.getState();
  const ws = s.workspaces.find((w) => w.id === s.activeWorkspaceId);
  return { tabs: ws?.tabs ?? [], activeTabId: ws?.activeTabId ?? null };
}

function needsConfirmation(paneIds: string[]): boolean {
  const { settings, panes } = useAppStore.getState();
  if (settings.defaultClosePolicy === "alwaysConfirm") return true;
  return (
    settings.defaultClosePolicy === "confirmIfActive" &&
    paneIds.some((id) => panes[id]?.state === "running")
  );
}

/** Closes a tab (the active one by default), asking first when the close policy says so. */
export function requestCloseTab(tabId?: string): void {
  const { tabs, activeTabId } = activeTabs();
  const tab = tabs.find((t) => t.tabId === (tabId ?? activeTabId));
  if (!tab || tab.pinned) return;
  if (
    needsConfirmation(collectPaneIds(tab.layout)) &&
    !window.confirm(`Close tab "${tab.title}" and terminate its active shell session(s)?`)
  ) {
    return;
  }
  void useAppStore.getState().closeTab(tab.tabId);
}

/** Closes every unpinned tab except one, asking first when the close policy says so. */
export function requestCloseOtherTabs(keepTabId: string): void {
  const others = activeTabs().tabs.filter((t) => t.tabId !== keepTabId && !t.pinned);
  if (others.length === 0) return;
  const label = others.length === 1 ? "1 other tab" : `${others.length} other tabs`;
  if (
    needsConfirmation(others.flatMap((t) => collectPaneIds(t.layout))) &&
    !window.confirm(`Close ${label} and terminate any active shell sessions?`)
  ) {
    return;
  }
  void useAppStore.getState().closeOtherTabs(keepTabId);
}
