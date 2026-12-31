/** App-wide keyboard shortcuts. The terminal must not consume these keys. */
export type AppShortcut =
  | "commandPalette"
  | "expose"
  | "toggleSidebar"
  | "duplicateTab"
  | "togglePaneZoom"
  | "toggleBroadcast"
  | "findInTerminal"
  | "newTab"
  | "closeTab"
  | "nextTab"
  | "previousTab"
  | "fontLarger"
  | "fontSmaller"
  | "fontReset";

const CTRL: Record<string, AppShortcut> = {
  KeyB: "toggleSidebar",
  Tab: "nextTab",
  Equal: "fontLarger",
  NumpadAdd: "fontLarger",
  Minus: "fontSmaller",
  NumpadSubtract: "fontSmaller",
  Digit0: "fontReset",
  Numpad0: "fontReset",
};

const CTRL_SHIFT: Record<string, AppShortcut> = {
  KeyP: "commandPalette",
  KeyO: "expose",
  KeyD: "duplicateTab",
  KeyZ: "togglePaneZoom",
  KeyB: "toggleBroadcast",
  KeyF: "findInTerminal",
  KeyT: "newTab",
  KeyW: "closeTab",
  Tab: "previousTab",
};

export function matchAppShortcut(
  ev: Pick<KeyboardEvent, "ctrlKey" | "shiftKey" | "altKey" | "metaKey" | "code">,
): AppShortcut | null {
  // AltGr reports as Ctrl+Alt on Windows, so any Alt combination belongs to the shell.
  if (!ev.ctrlKey || ev.altKey || ev.metaKey) return null;
  return (ev.shiftKey ? CTRL_SHIFT : CTRL)[ev.code] ?? null;
}
