import { Terminal, type ITheme } from "@xterm/xterm";
import { FitAddon } from "@xterm/addon-fit";
import { SearchAddon } from "@xterm/addon-search";
import { Unicode11Addon } from "@xterm/addon-unicode11";
import { WebglAddon } from "@xterm/addon-webgl";
import { ipc } from "../../bridge/ipc";
import type { AppSettings } from "../../bridge/types";

export interface TerminalThemePreset {
  id: string;
  label: string;
  group: "macOS Classic" | "Developer";
  swatchBg: string;
  swatchFg: string;
  swatchAccent: string;
  isLight?: boolean;
  xterm: ITheme;
}

export const TERMINAL_THEME_LIST: TerminalThemePreset[] = [
  // Developer favorites
  {
    id: "cosmos-dark",
    label: "Cosmos Dark",
    group: "Developer",
    swatchBg: "#0b0f17",
    swatchFg: "#e2e8f0",
    swatchAccent: "#38bdf8",
    xterm: {
      background: "#0b0f17",
      foreground: "#e2e8f0",
      cursor: "#38bdf8",
      cursorAccent: "#0b0f17",
      selectionBackground: "#1e3a5f",
      black: "#0f172a",
      red: "#f87171",
      green: "#4ade80",
      yellow: "#facc15",
      blue: "#60a5fa",
      magenta: "#c084fc",
      cyan: "#22d3ee",
      white: "#e2e8f0",
      brightBlack: "#475569",
      brightRed: "#fca5a5",
      brightGreen: "#86efac",
      brightYellow: "#fde047",
      brightBlue: "#93c5fd",
      brightMagenta: "#d8b4fe",
      brightCyan: "#67e8f9",
      brightWhite: "#f8fafc",
    },
  },
  // Iconic macOS Terminal.app Color Profiles
  {
    id: "pro-dark",
    label: "Pro (macOS)",
    group: "macOS Classic",
    swatchBg: "#000000",
    swatchFg: "#f2f2f2",
    swatchAccent: "#a3a3a3",
    xterm: {
      background: "#000000",
      foreground: "#f2f2f2",
      cursor: "#4d4d4d",
      cursorAccent: "#ffffff",
      selectionBackground: "#414141",
      black: "#000000",
      red: "#990000",
      green: "#00a600",
      yellow: "#999900",
      blue: "#2009db",
      magenta: "#b200b2",
      cyan: "#00a6b2",
      white: "#bfbfbf",
      brightBlack: "#666666",
      brightRed: "#e50000",
      brightGreen: "#00d900",
      brightYellow: "#e5e500",
      brightBlue: "#0000ff",
      brightMagenta: "#e500e5",
      brightCyan: "#00e5e5",
      brightWhite: "#e5e5e5",
    },
  },
  {
    id: "homebrew",
    label: "Homebrew (macOS)",
    group: "macOS Classic",
    swatchBg: "#000000",
    swatchFg: "#00ff00",
    swatchAccent: "#00d900",
    xterm: {
      background: "#000000",
      foreground: "#00ff00",
      cursor: "#38fe27",
      cursorAccent: "#000000",
      selectionBackground: "#0900e9",
      black: "#000000",
      red: "#990000",
      green: "#00a600",
      yellow: "#999900",
      blue: "#0000b2",
      magenta: "#b200b2",
      cyan: "#00a6b2",
      white: "#bfbfbf",
      brightBlack: "#666666",
      brightRed: "#e50000",
      brightGreen: "#00d900",
      brightYellow: "#e5e500",
      brightBlue: "#0000ff",
      brightMagenta: "#e500e5",
      brightCyan: "#00e5e5",
      brightWhite: "#e5e5e5",
    },
  },
  {
    id: "ocean",
    label: "Ocean (macOS)",
    group: "macOS Classic",
    swatchBg: "#224fbc",
    swatchFg: "#ffffff",
    swatchAccent: "#60a5fa",
    xterm: {
      background: "#224fbc",
      foreground: "#ffffff",
      cursor: "#7f7f7f",
      cursorAccent: "#ffffff",
      selectionBackground: "#216dff",
      black: "#000000",
      red: "#990000",
      green: "#00a600",
      yellow: "#999900",
      blue: "#0000b2",
      magenta: "#b200b2",
      cyan: "#00a6b2",
      white: "#bfbfbf",
      brightBlack: "#666666",
      brightRed: "#e50000",
      brightGreen: "#00d900",
      brightYellow: "#e5e500",
      brightBlue: "#0000ff",
      brightMagenta: "#e500e5",
      brightCyan: "#00e5e5",
      brightWhite: "#ffffff",
    },
  },
  {
    id: "grass",
    label: "Grass (macOS)",
    group: "macOS Classic",
    swatchBg: "#13773d",
    swatchFg: "#fff0a5",
    swatchAccent: "#86efac",
    xterm: {
      background: "#13773d",
      foreground: "#fff0a5",
      cursor: "#8c2800",
      cursorAccent: "#fff0a5",
      selectionBackground: "#b64926",
      black: "#000000",
      red: "#bb0000",
      green: "#00bb00",
      yellow: "#e7b000",
      blue: "#0000a3",
      magenta: "#950062",
      cyan: "#00bbbb",
      white: "#bbbbbb",
      brightBlack: "#555555",
      brightRed: "#bb0000",
      brightGreen: "#00bb00",
      brightYellow: "#e7b000",
      brightBlue: "#0000bb",
      brightMagenta: "#ff55ff",
      brightCyan: "#55ffff",
      brightWhite: "#ffffff",
    },
  },
  {
    id: "red-sands",
    label: "Red Sands (macOS)",
    group: "macOS Classic",
    swatchBg: "#7a251e",
    swatchFg: "#d7c9a7",
    swatchAccent: "#f97316",
    xterm: {
      background: "#7a251e",
      foreground: "#d7c9a7",
      cursor: "#ffffff",
      cursorAccent: "#7a251e",
      selectionBackground: "#a4a390",
      black: "#000000",
      red: "#ff3f00",
      green: "#00bb00",
      yellow: "#e7b000",
      blue: "#0072ff",
      magenta: "#bb00bb",
      cyan: "#00bbbb",
      white: "#bbbbbb",
      brightBlack: "#555555",
      brightRed: "#bb0000",
      brightGreen: "#00bb00",
      brightYellow: "#e7b000",
      brightBlue: "#0072ae",
      brightMagenta: "#ff55ff",
      brightCyan: "#55ffff",
      brightWhite: "#ffffff",
    },
  },
  {
    id: "man-page",
    label: "Man Page (macOS)",
    group: "macOS Classic",
    swatchBg: "#fef49c",
    swatchFg: "#000000",
    swatchAccent: "#ca8a04",
    isLight: true,
    xterm: {
      background: "#fef49c",
      foreground: "#000000",
      cursor: "#7f7f7f",
      cursorAccent: "#fef49c",
      selectionBackground: "#bfb875",
      black: "#000000",
      red: "#cc0000",
      green: "#00a600",
      yellow: "#999900",
      blue: "#0000b2",
      magenta: "#b200b2",
      cyan: "#00a6b2",
      white: "#bfbfbf",
      brightBlack: "#666666",
      brightRed: "#e50000",
      brightGreen: "#00d900",
      brightYellow: "#e5e500",
      brightBlue: "#0000ff",
      brightMagenta: "#e500e5",
      brightCyan: "#00e5e5",
      brightWhite: "#e5e5e5",
    },
  },
  {
    id: "novel",
    label: "Novel (macOS)",
    group: "macOS Classic",
    swatchBg: "#dfdbc3",
    swatchFg: "#3b2322",
    swatchAccent: "#92400e",
    isLight: true,
    xterm: {
      background: "#dfdbc3",
      foreground: "#3b2322",
      cursor: "#73635a",
      cursorAccent: "#dfdbc3",
      selectionBackground: "#a4a390",
      black: "#000000",
      red: "#cc0000",
      green: "#009600",
      yellow: "#d06b00",
      blue: "#0000cc",
      magenta: "#cc00cc",
      cyan: "#0087cc",
      white: "#cccccc",
      brightBlack: "#808080",
      brightRed: "#cc0000",
      brightGreen: "#009600",
      brightYellow: "#d06b00",
      brightBlue: "#0000cc",
      brightMagenta: "#cc00cc",
      brightCyan: "#0087cc",
      brightWhite: "#ffffff",
    },
  },
  {
    id: "silver-aerogel",
    label: "Silver Aerogel (macOS)",
    group: "macOS Classic",
    swatchBg: "#929292",
    swatchFg: "#000000",
    swatchAccent: "#cbd5e1",
    isLight: true,
    xterm: {
      background: "#929292",
      foreground: "#000000",
      cursor: "#e2e2e2",
      cursorAccent: "#000000",
      selectionBackground: "#65678a",
      black: "#000000",
      red: "#990000",
      green: "#00a600",
      yellow: "#999900",
      blue: "#0000b2",
      magenta: "#b200b2",
      cyan: "#00a6b2",
      white: "#bfbfbf",
      brightBlack: "#666666",
      brightRed: "#e50000",
      brightGreen: "#00d900",
      brightYellow: "#e5e500",
      brightBlue: "#0000ff",
      brightMagenta: "#e500e5",
      brightCyan: "#00e5e5",
      brightWhite: "#e5e5e5",
    },
  },
  {
    id: "basic-light",
    label: "Basic Light (macOS)",
    group: "macOS Classic",
    swatchBg: "#ffffff",
    swatchFg: "#0f172a",
    swatchAccent: "#0284c7",
    isLight: true,
    xterm: {
      background: "#ffffff",
      foreground: "#0f172a",
      cursor: "#475569",
      cursorAccent: "#ffffff",
      selectionBackground: "#bae6fd",
      black: "#1e293b",
      red: "#dc2626",
      green: "#16a34a",
      yellow: "#ca8a04",
      blue: "#2563eb",
      magenta: "#9333ea",
      cyan: "#0891b2",
      white: "#cbd5e1",
      brightBlack: "#64748b",
      brightRed: "#ef4444",
      brightGreen: "#22c55e",
      brightYellow: "#eab308",
      brightBlue: "#3b82f6",
      brightMagenta: "#a855f7",
      brightCyan: "#06b6d4",
      brightWhite: "#f8fafc",
    },
  },
  // Developer palettes
  {
    id: "dracula",
    label: "Dracula",
    group: "Developer",
    swatchBg: "#282a36",
    swatchFg: "#f8f8f2",
    swatchAccent: "#bd93f9",
    xterm: {
      background: "#282a36",
      foreground: "#f8f8f2",
      cursor: "#f8f8f2",
      cursorAccent: "#282a36",
      selectionBackground: "#44475a",
      black: "#21222c",
      red: "#ff5555",
      green: "#50fa7b",
      yellow: "#f1fa8c",
      blue: "#bd93f9",
      magenta: "#ff79c6",
      cyan: "#8be9fd",
      white: "#f8f8f2",
      brightBlack: "#6272a4",
      brightRed: "#ff6e6e",
      brightGreen: "#69ff94",
      brightYellow: "#ffffa5",
      brightBlue: "#d6acff",
      brightMagenta: "#ff92df",
      brightCyan: "#a4ffff",
      brightWhite: "#ffffff",
    },
  },
  {
    id: "tokyo-night",
    label: "Tokyo Night",
    group: "Developer",
    swatchBg: "#1a1b26",
    swatchFg: "#c0caf5",
    swatchAccent: "#7aa2f7",
    xterm: {
      background: "#1a1b26",
      foreground: "#c0caf5",
      cursor: "#c0caf5",
      cursorAccent: "#1a1b26",
      selectionBackground: "#33467c",
      black: "#15161e",
      red: "#f7768e",
      green: "#9ece6a",
      yellow: "#e0af68",
      blue: "#7aa2f7",
      magenta: "#bb9af7",
      cyan: "#7dcfff",
      white: "#a9b1d6",
      brightBlack: "#414868",
      brightRed: "#f7768e",
      brightGreen: "#9ece6a",
      brightYellow: "#e0af68",
      brightBlue: "#7aa2f7",
      brightMagenta: "#bb9af7",
      brightCyan: "#7dcfff",
      brightWhite: "#c0caf5",
    },
  },
  {
    id: "midnight-slate",
    label: "Nord Slate",
    group: "Developer",
    swatchBg: "#0f141c",
    swatchFg: "#d8dee9",
    swatchAccent: "#88c0d0",
    xterm: {
      background: "#0f141c",
      foreground: "#d8dee9",
      cursor: "#88c0d0",
      cursorAccent: "#0f141c",
      selectionBackground: "#2e3c50",
      black: "#1b222c",
      red: "#bf616a",
      green: "#a3be8c",
      yellow: "#ebcb8b",
      blue: "#81a1c1",
      magenta: "#b48ead",
      cyan: "#88c0d0",
      white: "#e5e9f0",
      brightBlack: "#4c566a",
      brightRed: "#d08770",
      brightGreen: "#a3be8c",
      brightYellow: "#ebcb8b",
      brightBlue: "#81a1c1",
      brightMagenta: "#b48ead",
      brightCyan: "#8fbcbb",
      brightWhite: "#eceff4",
    },
  },
  {
    id: "solarized-dark",
    label: "Solarized Dark",
    group: "Developer",
    swatchBg: "#002b36",
    swatchFg: "#93a1a1",
    swatchAccent: "#2aa198",
    xterm: {
      background: "#002b36",
      foreground: "#93a1a1",
      cursor: "#93a1a1",
      cursorAccent: "#002b36",
      selectionBackground: "#073642",
      black: "#073642",
      red: "#dc322f",
      green: "#859900",
      yellow: "#b58900",
      blue: "#268bd2",
      magenta: "#d33682",
      cyan: "#2aa198",
      white: "#eee8d5",
      brightBlack: "#002b36",
      brightRed: "#cb4b16",
      brightGreen: "#586e75",
      brightYellow: "#657b83",
      brightBlue: "#839496",
      brightMagenta: "#6c71c4",
      brightCyan: "#93a1a1",
      brightWhite: "#fdf6e3",
    },
  },
  {
    id: "gruvbox-dark",
    label: "Gruvbox Dark",
    group: "Developer",
    swatchBg: "#282828",
    swatchFg: "#ebdbb2",
    swatchAccent: "#fabd2f",
    xterm: {
      background: "#282828",
      foreground: "#ebdbb2",
      cursor: "#ebdbb2",
      cursorAccent: "#282828",
      selectionBackground: "#504945",
      black: "#282828",
      red: "#cc241d",
      green: "#98971a",
      yellow: "#d79921",
      blue: "#458588",
      magenta: "#b16286",
      cyan: "#689d6a",
      white: "#a89984",
      brightBlack: "#928374",
      brightRed: "#fb4934",
      brightGreen: "#b8bb26",
      brightYellow: "#fabd2f",
      brightBlue: "#83a598",
      brightMagenta: "#d3869b",
      brightCyan: "#8ec07c",
      brightWhite: "#ebdbb2",
    },
  },
];

export const TERMINAL_THEMES: Record<string, TerminalThemePreset> = Object.fromEntries(
  TERMINAL_THEME_LIST.map((t) => [t.id, t]),
);

export function getThemePreset(themeId?: string | null): TerminalThemePreset {
  if (themeId && TERMINAL_THEMES[themeId]) {
    return TERMINAL_THEMES[themeId];
  }
  return TERMINAL_THEMES["cosmos-dark"];
}

export function hexToRgba(hex: string, alpha: number): string {
  const clean = hex.replace("#", "").trim();
  const full =
    clean.length === 3
      ? clean
          .split("")
          .map((c) => c + c)
          .join("")
      : clean;
  if (full.length !== 6) return hex;
  const r = parseInt(full.slice(0, 2), 16);
  const g = parseInt(full.slice(2, 4), 16);
  const b = parseInt(full.slice(4, 6), 16);
  const clamped = Math.max(0.15, Math.min(1, alpha));
  return `rgba(${r}, ${g}, ${b}, ${clamped.toFixed(2)})`;
}

function resolveXtermTheme(themeId: string | null | undefined, settings: AppSettings): ITheme {
  const preset = getThemePreset(themeId ?? settings.theme);
  const needsTransparency = settings.terminalOpacity < 0.99 || settings.backdropEffect !== "none";
  if (!needsTransparency) {
    return preset.xterm;
  }
  // When terminal transparency / Windows Acrylic/Mica is active, let the pane container paint
  // the translucent theme background so xterm renders crisply on top.
  return {
    ...preset.xterm,
    background: "rgba(0, 0, 0, 0)",
  };
}

export interface LiveTerminalEntry {
  paneId: string;
  sessionId: string | null;
  themeId: string | null;
  terminal: Terminal;
  fitAddon: FitAddon;
  searchAddon: SearchAddon;
  webglAddon: WebglAddon | null;
  container: HTMLDivElement | null;
  lastCols: number;
  lastRows: number;
  resizeTimer: number | null;
  onMultilinePaste?: (text: string) => void;
}

const encoder = new TextEncoder();

class TerminalRegistry {
  private entries = new Map<string, LiveTerminalEntry>();
  private settings: AppSettings | null = null;

  get(paneId: string): LiveTerminalEntry | undefined {
    return this.entries.get(paneId);
  }

  ensure(
    paneId: string,
    settings: AppSettings,
    themeId?: string | null,
    onMultilinePaste?: (text: string) => void,
  ): LiveTerminalEntry {
    this.settings = settings;
    const existing = this.entries.get(paneId);
    if (existing) {
      existing.onMultilinePaste = onMultilinePaste;
      if (themeId !== undefined && existing.themeId !== themeId) {
        this.applyPaneTheme(paneId, themeId, settings);
      }
      return existing;
    }

    const effectiveThemeId = themeId ?? null;
    const terminal = new Terminal({
      allowProposedApi: true,
      allowTransparency: true,
      cursorBlink: true,
      fontFamily: settings.fontFamily,
      fontSize: settings.fontSize,
      lineHeight: settings.lineHeight,
      scrollback: settings.scrollbackLines,
      theme: resolveXtermTheme(effectiveThemeId, settings),
      screenReaderMode: false,
      windowsPty: {
        backend: "conpty",
      },
    });

    const fitAddon = new FitAddon();
    const searchAddon = new SearchAddon();
    const unicode11 = new Unicode11Addon();

    terminal.loadAddon(fitAddon);
    terminal.loadAddon(searchAddon);
    terminal.loadAddon(unicode11);
    terminal.unicode.activeVersion = "11";

    const entry: LiveTerminalEntry = {
      paneId,
      sessionId: null,
      themeId: effectiveThemeId,
      terminal,
      fitAddon,
      searchAddon,
      webglAddon: null,
      container: null,
      lastCols: 120,
      lastRows: 30,
      resizeTimer: null,
      onMultilinePaste,
    };

    terminal.attachCustomKeyEventHandler((ev: KeyboardEvent) => {
      if (ev.type !== "keydown") return true;

      if (ev.ctrlKey && ev.shiftKey && ev.code === "KeyC") {
        const sel = terminal.getSelection();
        if (sel) {
          void navigator.clipboard?.writeText(sel);
        }
        return false;
      }

      if (ev.ctrlKey && ev.shiftKey && ev.code === "KeyV") {
        void this.pasteFromClipboard(paneId);
        return false;
      }

      if (
        (ev.ctrlKey && ev.shiftKey && (ev.code === "KeyP" || ev.code === "KeyF" || ev.code === "KeyD")) ||
        (ev.ctrlKey && !ev.shiftKey && !ev.altKey && ev.code === "KeyB")
      ) {
        return false;
      }

      return true;
    });

    terminal.onSelectionChange(() => {
      if (this.settings?.copyOnSelect) {
        const sel = terminal.getSelection();
        if (sel) {
          void navigator.clipboard?.writeText(sel);
        }
      }
    });

    terminal.onData((data) => {
      if (!entry.sessionId) return;
      void ipc.sessionsInput(entry.sessionId, encoder.encode(data));
    });

    terminal.onBinary((data) => {
      if (!entry.sessionId) return;
      const bytes = new Uint8Array(data.length);
      for (let i = 0; i < data.length; i++) {
        bytes[i] = data.charCodeAt(i) & 0xff;
      }
      void ipc.sessionsInput(entry.sessionId, bytes);
    });

    this.entries.set(paneId, entry);
    return entry;
  }

  mount(
    paneId: string,
    hostEl: HTMLDivElement,
    settings: AppSettings,
    themeId?: string | null,
  ): { cols: number; rows: number } {
    const entry = this.ensure(paneId, settings, themeId);
    if (entry.container !== hostEl) {
      hostEl.innerHTML = "";
      if (!entry.terminal.element) {
        entry.terminal.open(hostEl);
        this.syncWebglRenderer(entry, settings);
      } else {
        hostEl.appendChild(entry.terminal.element);
      }
      entry.container = hostEl;
    }
    return this.fit(paneId);
  }

  private syncWebglRenderer(entry: LiveTerminalEntry, settings: AppSettings): void {
    const transparentActive =
      settings.terminalOpacity < 0.99 || settings.backdropEffect !== "none";
    // WebGL addon forces an opaque canvas, so automatically use DOM renderer while transparent.
    if (settings.rendererMode === "dom" || transparentActive) {
      if (entry.webglAddon) {
        entry.webglAddon.dispose();
        entry.webglAddon = null;
      }
      return;
    }
    if (entry.webglAddon || !entry.terminal.element) return;
    try {
      const webgl = new WebglAddon();
      webgl.onContextLoss(() => {
        webgl.dispose();
        entry.webglAddon = null;
      });
      entry.terminal.loadAddon(webgl);
      entry.webglAddon = webgl;
    } catch {
      entry.webglAddon = null;
    }
  }

  applyPaneTheme(paneId: string, themeId: string | null, settings?: AppSettings): void {
    const entry = this.entries.get(paneId);
    const activeSettings = settings ?? this.settings;
    if (!entry || !activeSettings) return;
    entry.themeId = themeId;
    this.syncWebglRenderer(entry, activeSettings);
    entry.terminal.options.theme = resolveXtermTheme(themeId, activeSettings);
    // Force full terminal redraw so background alpha changes appear immediately.
    if (entry.terminal.rows > 0) {
      entry.terminal.refresh(0, entry.terminal.rows - 1);
    }
  }

  bindSession(paneId: string, sessionId: string | null): void {
    const entry = this.entries.get(paneId);
    if (entry) {
      entry.sessionId = sessionId;
    }
  }

  writeOutput(paneId: string, sessionId: string, bytes: Uint8Array, endOffset: number): void {
    const entry = this.entries.get(paneId);
    if (!entry) {
      void ipc.sessionsAck(sessionId, endOffset);
      return;
    }
    entry.terminal.write(bytes, () => {
      void ipc.sessionsAck(sessionId, endOffset);
    });
  }

  writeLocalNotice(paneId: string, text: string): void {
    const entry = this.entries.get(paneId);
    if (entry) {
      entry.terminal.write(text);
    }
  }

  reset(paneId: string): void {
    const entry = this.entries.get(paneId);
    if (entry) {
      entry.terminal.reset();
    }
  }

  fit(paneId: string): { cols: number; rows: number } {
    const entry = this.entries.get(paneId);
    if (!entry || !entry.container) {
      return { cols: 120, rows: 30 };
    }
    try {
      entry.fitAddon.fit();
      const cols = Math.max(2, entry.terminal.cols || 120);
      const rows = Math.max(1, entry.terminal.rows || 30);
      if (cols !== entry.lastCols || rows !== entry.lastRows) {
        entry.lastCols = cols;
        entry.lastRows = rows;
        if (entry.sessionId) {
          if (entry.resizeTimer !== null) {
            window.clearTimeout(entry.resizeTimer);
          }
          const sid = entry.sessionId;
          entry.resizeTimer = window.setTimeout(() => {
            entry.resizeTimer = null;
            void ipc.sessionsResize(sid, cols, rows);
          }, 40);
        }
      }
      return { cols, rows };
    } catch {
      return { cols: entry.lastCols, rows: entry.lastRows };
    }
  }

  focus(paneId: string): void {
    this.entries.get(paneId)?.terminal.focus();
  }

  async pasteFromClipboard(paneId: string): Promise<void> {
    const entry = this.entries.get(paneId);
    if (!entry) return;
    try {
      const text = await navigator.clipboard?.readText();
      if (!text) return;
      const isMultiline = text.includes("\n") || text.includes("\r");
      if (isMultiline && this.settings?.confirmMultilinePaste && entry.onMultilinePaste) {
        entry.onMultilinePaste(text);
        return;
      }
      this.sendPasteText(paneId, text);
    } catch {
      // Clipboard read denied or empty
    }
  }

  sendPasteText(paneId: string, text: string): void {
    const entry = this.entries.get(paneId);
    if (!entry) return;
    entry.terminal.paste(text);
  }

  searchNext(paneId: string, query: string): boolean {
    const entry = this.entries.get(paneId);
    if (!entry || !query) return false;
    return entry.searchAddon.findNext(query);
  }

  searchPrevious(paneId: string, query: string): boolean {
    const entry = this.entries.get(paneId);
    if (!entry || !query) return false;
    return entry.searchAddon.findPrevious(query);
  }

  applySettings(settings: AppSettings): void {
    this.settings = settings;
    for (const entry of this.entries.values()) {
      entry.terminal.options.fontFamily = settings.fontFamily;
      entry.terminal.options.fontSize = settings.fontSize;
      entry.terminal.options.lineHeight = settings.lineHeight;
      entry.terminal.options.scrollback = settings.scrollbackLines;
      this.syncWebglRenderer(entry, settings);
      entry.terminal.options.theme = resolveXtermTheme(entry.themeId, settings);
      if (entry.terminal.rows > 0) {
        entry.terminal.refresh(0, entry.terminal.rows - 1);
      }
      this.fit(entry.paneId);
    }
  }

  dispose(paneId: string): void {
    const entry = this.entries.get(paneId);
    if (!entry) return;
    if (entry.resizeTimer !== null) {
      window.clearTimeout(entry.resizeTimer);
    }
    entry.webglAddon?.dispose();
    entry.terminal.dispose();
    this.entries.delete(paneId);
  }
}

export const terminalRegistry = new TerminalRegistry();
