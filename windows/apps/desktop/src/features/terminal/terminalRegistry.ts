import { Terminal, type IMarker, type ITheme } from "@xterm/xterm";
import { FitAddon } from "@xterm/addon-fit";
import { SearchAddon } from "@xterm/addon-search";
import { Unicode11Addon } from "@xterm/addon-unicode11";
import { WebglAddon } from "@xterm/addon-webgl";
import { ipc } from "../../bridge/ipc";
import type { AppSettings } from "../../bridge/types";
import { matchAppShortcut } from "../../shortcuts";
import {
  extractCommandFromLine,
  projectCommandBlocks,
  type CommandBlockInput,
  type CommandBlockSnapshot,
  type VisibleColorSwatch,
  type VisibleInlineImage,
} from "./commandBlocks";
import { parseOsc1337InlineImage } from "./inlineImages";
import {
  buildOpenHref,
  detectLineColors,
  detectLineLinks,
  openExternalLink,
} from "./linksAndColors";
import { parseOsc94Payload, type TerminalProgressState } from "./oscProgress";
import { extractListeningPorts } from "./portDetector";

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

function resolveXtermTheme(
  themeId: string | null | undefined,
  settings: AppSettings,
  textColor?: string | null,
): ITheme {
  const preset = getThemePreset(themeId ?? settings.theme);
  const fgOverride = textColor && textColor.trim().length > 0 ? { foreground: textColor } : {};
  const needsTransparency = settings.terminalOpacity < 0.99 || settings.backdropEffect !== "none";
  if (!needsTransparency) {
    return {
      ...preset.xterm,
      ...fgOverride,
    };
  }
  // When terminal transparency / Windows Acrylic/Mica is active, let the pane container paint
  // the translucent theme background so xterm renders crisply on top.
  return {
    ...preset.xterm,
    ...fgOverride,
    background: "rgba(0, 0, 0, 0)",
  };
}

interface TrackedXtermBlock {
  id: string;
  promptMarker: IMarker;
  commandStartLine: number | null;
  commandStartCol: number | null;
  outputStartMarker: IMarker | null;
  endMarker: IMarker | null;
  exitCode: number | null;
  isRunning: boolean;
  hasExecuted: boolean;
  commandText: string | null;
}

interface TrackedXtermImage {
  id: string;
  marker: IMarker;
  dataUrl: string;
  name: string | null;
}

export interface LiveTerminalEntry {
  paneId: string;
  sessionId: string | null;
  themeId: string | null;
  textColor: string | null;
  terminal: Terminal;
  fitAddon: FitAddon;
  searchAddon: SearchAddon;
  webglAddon: WebglAddon | null;
  container: HTMLDivElement | null;
  lastCols: number;
  lastRows: number;
  resizeTimer: number | null;
  /** Streams across output chunks so multi-byte characters split between them survive. */
  decoder: TextDecoder;
  onMultilinePaste?: (text: string) => void;
  blocks: TrackedXtermBlock[];
  activeBlockId: string | null;
  images: TrackedXtermImage[];
  lastOutputAt: number;
  activityLevel: number;
  blockListeners: Set<(snapshot: CommandBlockSnapshot) => void>;
  blockEmitRaf: number | null;
  linkHoverListeners: Set<(hint: string | null) => void>;
  ptyPlainOutput: string;
  ptyBaseOffset: number;
  commandOutputStartOffset: number;
  lastCommandExecutedAt: number;
  subprocessOffsets: Map<number, number>;
}

const MAX_PLAIN_OUTPUT_CHARS = 65536;
const KEEP_PLAIN_OUTPUT_CHARS = 49152;

function stripAnsiChunk(raw: string): string {
  // Strip OSC sequences (\e] ... \a or \e] ... \e\\), CSI sequences (\e[ ... final), and C0 escapes
  return raw
    .replace(/\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)/g, "")
    .replace(/\x1b\[[0-?]*[ -/]*[@-~]/g, "")
    .replace(/\x1b[@-Z\\-_]/g, "")
    .replace(/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/g, "");
}

function appendPlainChunk(entry: LiveTerminalEntry, text: string): void {
  const clean = stripAnsiChunk(text);
  if (!clean) return;
  let next = entry.ptyPlainOutput;
  for (let i = 0; i < clean.length; i++) {
    const ch = clean[i];
    if (ch === "\r") {
      if (clean[i + 1] === "\n") {
        continue;
      }
      const lastNl = next.lastIndexOf("\n");
      next = lastNl >= 0 ? next.slice(0, lastNl + 1) : "";
    } else {
      next += ch;
    }
  }
  if (next.length > MAX_PLAIN_OUTPUT_CHARS) {
    const drop = next.length - KEEP_PLAIN_OUTPUT_CHARS;
    next = next.slice(drop);
    entry.ptyBaseOffset += drop;
  }
  entry.ptyPlainOutput = next;
}

const encoder = new TextEncoder();

class TerminalRegistry {
  private entries = new Map<string, LiveTerminalEntry>();
  private settings: AppSettings | null = null;
  private onProgressChange: ((paneId: string, progress: TerminalProgressState | null) => void) | null = null;
  private cwdResolver: ((paneId: string) => string | null) | null = null;
  private inputHandler: ((paneId: string, bytes: Uint8Array) => void) | null = null;
  private onPortsDetected: ((paneId: string, ports: number[]) => void) | null = null;

  setProgressHandler(
    handler: ((paneId: string, progress: TerminalProgressState | null) => void) | null,
  ): void {
    this.onProgressChange = handler;
  }

  setCwdResolver(resolver: ((paneId: string) => string | null) | null): void {
    this.cwdResolver = resolver;
  }

  setInputHandler(handler: ((paneId: string, bytes: Uint8Array) => void) | null): void {
    this.inputHandler = handler;
  }

  setPortsHandler(handler: ((paneId: string, ports: number[]) => void) | null): void {
    this.onPortsDetected = handler;
  }

  get(paneId: string): LiveTerminalEntry | undefined {
    return this.entries.get(paneId);
  }

  ensure(
    paneId: string,
    settings: AppSettings,
    themeId?: string | null,
    onMultilinePaste?: (text: string) => void,
    textColor?: string | null,
  ): LiveTerminalEntry {
    this.settings = settings;
    const existing = this.entries.get(paneId);
    if (existing) {
      if (onMultilinePaste) existing.onMultilinePaste = onMultilinePaste;
      if (themeId !== undefined && existing.themeId !== themeId) {
        this.applyPaneTheme(paneId, themeId, settings);
      }
      if (textColor !== undefined && existing.textColor !== textColor) {
        this.applyPaneTextColor(paneId, textColor, settings);
      }
      return existing;
    }

    const effectiveThemeId = themeId ?? null;
    const effectiveTextColor = textColor ?? null;
    const terminal = new Terminal({
      allowProposedApi: true,
      allowTransparency: true,
      cursorBlink: true,
      fontFamily: settings.fontFamily,
      fontSize: settings.fontSize,
      lineHeight: settings.lineHeight,
      scrollback: settings.scrollbackLines,
      theme: resolveXtermTheme(effectiveThemeId, settings, effectiveTextColor),
      screenReaderMode: false,
      windowsPty: {
        backend: "conpty",
      },
      linkHandler: {
        activate: (ev, text) => {
          if (ev.ctrlKey || ev.metaKey) {
            openExternalLink(text);
          }
        },
        hover: (_ev, text) => {
          this.notifyLinkHover(paneId, text);
        },
        leave: () => {
          this.notifyLinkHover(paneId, null);
        },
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
      textColor: effectiveTextColor,
      terminal,
      fitAddon,
      searchAddon,
      webglAddon: null,
      container: null,
      lastCols: 120,
      lastRows: 30,
      resizeTimer: null,
      decoder: new TextDecoder(),
      onMultilinePaste,
      blocks: [],
      activeBlockId: null,
      images: [],
      lastOutputAt: 0,
      activityLevel: 0,
      blockListeners: new Set(),
      blockEmitRaf: null,
      linkHoverListeners: new Set(),
      ptyPlainOutput: "",
      ptyBaseOffset: 0,
      commandOutputStartOffset: 0,
      lastCommandExecutedAt: 0,
      subprocessOffsets: new Map(),
    };

    terminal.attachCustomKeyEventHandler((ev: KeyboardEvent) => {
      if (ev.type !== "keydown") return true;

      if (ev.ctrlKey && ev.shiftKey && ev.code === "KeyC") {
        const sel = terminal.getSelection();
        if (sel) {
          void navigator.clipboard?.writeText(sel);
        }
        ev.preventDefault();
        return false;
      }

      if (
        (ev.ctrlKey && ev.shiftKey && ev.code === "KeyV") ||
        (ev.shiftKey && !ev.ctrlKey && !ev.altKey && ev.code === "Insert")
      ) {
        // Stop the browser from pasting as well, which would skip the multi-line check.
        ev.preventDefault();
        void this.pasteFromClipboard(paneId);
        return false;
      }

      if (matchAppShortcut(ev)) return false;

      if (ev.ctrlKey && ev.shiftKey && ev.code === "ArrowUp") {
        this.jumpPreviousPrompt(paneId);
        return false;
      }
      if (ev.ctrlKey && ev.shiftKey && ev.code === "ArrowDown") {
        this.jumpNextPrompt(paneId);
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
      const bytes = encoder.encode(data);
      this.bumpActivity(entry, Math.max(bytes.length, 24));
      if (this.inputHandler) {
        this.inputHandler(paneId, bytes);
      } else if (entry.sessionId) {
        ipc.sessionsInput(entry.sessionId, bytes).catch(() => {});
      }
    });

    terminal.onBinary((data) => {
      const bytes = new Uint8Array(data.length);
      for (let i = 0; i < data.length; i++) {
        bytes[i] = data.charCodeAt(i) & 0xff;
      }
      this.bumpActivity(entry, Math.max(bytes.length, 24));
      if (this.inputHandler) {
        this.inputHandler(paneId, bytes);
      } else if (entry.sessionId) {
        ipc.sessionsInput(entry.sessionId, bytes).catch(() => {});
      }
    });

    terminal.parser.registerOscHandler(9, (data) => {
      const parsed = parseOsc94Payload(data);
      if (!parsed) return false;
      this.onProgressChange?.(paneId, parsed.kind === "hidden" ? null : parsed);
      return true;
    });

    terminal.parser.registerOscHandler(133, (data) => {
      this.handleOsc133BlockMark(entry, data);
      return true;
    });

    terminal.parser.registerOscHandler(1337, (data) => {
      const parsed = parseOsc1337InlineImage(data);
      if (!parsed) return false;
      const marker = terminal.registerMarker(0);
      if (!marker) return true;
      entry.images.push({
        id: `img-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 7)}`,
        marker,
        dataUrl: parsed.dataUrl,
        name: parsed.name,
      });
      if (entry.images.length > 16) {
        const evicted = entry.images.shift();
        if (evicted && !evicted.marker.isDisposed) evicted.marker.dispose();
      }
      this.scheduleBlockSnapshot(entry);
      return true;
    });

    terminal.onScroll(() => {
      this.scheduleBlockSnapshot(entry);
    });

    terminal.onWriteParsed(() => {
      this.scheduleBlockSnapshot(entry);
    });

    terminal.registerLinkProvider({
      provideLinks: (bufferLineNumber, callback) => {
        const line = terminal.buffer.active.getLine(bufferLineNumber - 1);
        if (!line) {
          callback(undefined);
          return;
        }
        const text = line.translateToString(true);
        const detected = detectLineLinks(text);
        if (detected.length === 0) {
          callback(undefined);
          return;
        }
        callback(
          detected.map((link) => ({
            text: link.displayText,
            range: {
              start: { x: link.startCol + 1, y: bufferLineNumber },
              end: { x: link.endCol + 1, y: bufferLineNumber },
            },
            activate: (ev) => {
              if (!ev.ctrlKey && !ev.metaKey) return;
              const cwd = this.cwdResolver?.(paneId) ?? null;
              openExternalLink(buildOpenHref(link, cwd));
            },
            hover: () => {
              this.notifyLinkHover(paneId, link.displayText);
            },
            leave: () => {
              this.notifyLinkHover(paneId, null);
            },
          })),
        );
      },
    });

    this.entries.set(paneId, entry);
    return entry;
  }

  mount(
    paneId: string,
    hostEl: HTMLDivElement,
    settings: AppSettings,
    themeId?: string | null,
    textColor?: string | null,
  ): { cols: number; rows: number } {
    const entry = this.ensure(paneId, settings, themeId, undefined, textColor);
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
    entry.terminal.options.theme = resolveXtermTheme(themeId, activeSettings, entry.textColor);
    // Force full terminal redraw so background alpha changes appear immediately.
    if (entry.terminal.rows > 0) {
      entry.terminal.refresh(0, entry.terminal.rows - 1);
    }
  }

  applyPaneTextColor(paneId: string, textColor: string | null, settings?: AppSettings): void {
    const entry = this.entries.get(paneId);
    const activeSettings = settings ?? this.settings;
    if (!entry || !activeSettings) return;
    entry.textColor = textColor;
    entry.terminal.options.theme = resolveXtermTheme(entry.themeId, activeSettings, textColor);
    if (entry.terminal.rows > 0) {
      entry.terminal.refresh(0, entry.terminal.rows - 1);
    }
  }

  /** `launchSize` is the size the session was started with, so a later fit resizes it if needed. */
  bindSession(
    paneId: string,
    sessionId: string | null,
    launchSize?: { cols: number; rows: number },
  ): void {
    const entry = this.entries.get(paneId);
    if (!entry) return;
    entry.sessionId = sessionId;
    if (launchSize) {
      entry.lastCols = launchSize.cols;
      entry.lastRows = launchSize.rows;
    } else {
      entry.decoder = new TextDecoder();
    }
  }

  writeOutput(paneId: string, sessionId: string, bytes: Uint8Array, endOffset: number): void {
    const entry = this.entries.get(paneId);
    if (!entry) {
      ipc.sessionsAck(sessionId, endOffset).catch(() => {});
      return;
    }
    if (bytes.length > 4) {
      this.bumpActivity(entry, bytes.length);
    }
    const decoded = entry.decoder.decode(bytes, { stream: true });
    appendPlainChunk(entry, decoded);
    if (this.onPortsDetected && bytes.length > 8) {
      const detected = extractListeningPorts(decoded);
      if (detected.length > 0) {
        this.onPortsDetected(paneId, detected);
      }
    }
    entry.terminal.write(bytes, () => {
      ipc.sessionsAck(sessionId, endOffset).catch(() => {});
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
      this.clearBlocks(entry);
      entry.terminal.reset();
    }
  }

  private clearBlocks(entry: LiveTerminalEntry): void {
    for (const b of entry.blocks) {
      if (!b.promptMarker.isDisposed) b.promptMarker.dispose();
      if (b.outputStartMarker && !b.outputStartMarker.isDisposed) b.outputStartMarker.dispose();
      if (b.endMarker && !b.endMarker.isDisposed) b.endMarker.dispose();
    }
    for (const img of entry.images) {
      if (!img.marker.isDisposed) img.marker.dispose();
    }
    entry.images = [];
    entry.blocks = [];
    entry.activeBlockId = null;
    this.scheduleBlockSnapshot(entry);
  }

  private handleOsc133BlockMark(entry: LiveTerminalEntry, raw: string): void {
    const term = entry.terminal;
    if (term.buffer.active.type === "alternate") return;

    const parts = raw.split(";");
    const kind = parts[0]?.trim();
    if (!kind) return;

    if (kind === "A") {
      const current = entry.activeBlockId
        ? entry.blocks.find((b) => b.id === entry.activeBlockId)
        : undefined;
      const curAbsLine = term.buffer.active.baseY + term.buffer.active.cursorY;
      if (current && current.isRunning) {
        current.isRunning = false;
        current.endMarker = term.registerMarker(-1) ?? term.registerMarker(0) ?? null;
      } else if (current && !current.hasExecuted && current.promptMarker.line === curAbsLine) {
        return;
      }
      const promptMarker = term.registerMarker(0);
      if (!promptMarker) return;
      const id = `blk-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 7)}`;
      entry.blocks.push({
        id,
        promptMarker,
        commandStartLine: null,
        commandStartCol: null,
        outputStartMarker: null,
        endMarker: null,
        exitCode: null,
        isRunning: false,
        hasExecuted: false,
        commandText: null,
      });
      if (entry.blocks.length > 400) {
        const evicted = entry.blocks.shift();
        if (evicted) {
          if (!evicted.promptMarker.isDisposed) evicted.promptMarker.dispose();
          if (evicted.outputStartMarker && !evicted.outputStartMarker.isDisposed) {
            evicted.outputStartMarker.dispose();
          }
          if (evicted.endMarker && !evicted.endMarker.isDisposed) evicted.endMarker.dispose();
        }
      }
      entry.activeBlockId = id;
      this.scheduleBlockSnapshot(entry);
      return;
    }

    if (kind === "B") {
      let current = entry.activeBlockId
        ? entry.blocks.find((b) => b.id === entry.activeBlockId)
        : undefined;
      if (!current) {
        const promptMarker = term.registerMarker(0);
        if (!promptMarker) return;
        const id = `blk-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 7)}`;
        current = {
          id,
          promptMarker,
          commandStartLine: null,
          commandStartCol: null,
          outputStartMarker: null,
          endMarker: null,
          exitCode: null,
          isRunning: false,
          hasExecuted: false,
          commandText: null,
        };
        entry.blocks.push(current);
        entry.activeBlockId = id;
      }
      current.commandStartLine = term.buffer.active.baseY + term.buffer.active.cursorY;
      current.commandStartCol = term.buffer.active.cursorX;
      return;
    }

    if (kind === "C") {
      let current = entry.activeBlockId
        ? entry.blocks.find((b) => b.id === entry.activeBlockId)
        : undefined;
      if (!current) {
        const promptMarker = term.registerMarker(-1) ?? term.registerMarker(0);
        if (!promptMarker) return;
        const id = `blk-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 7)}`;
        current = {
          id,
          promptMarker,
          commandStartLine: null,
          commandStartCol: null,
          outputStartMarker: null,
          endMarker: null,
          exitCode: null,
          isRunning: false,
          hasExecuted: false,
          commandText: null,
        };
        entry.blocks.push(current);
        entry.activeBlockId = id;
      }
      const outMarker = term.registerMarker(0);
      current.outputStartMarker = outMarker ?? null;
      current.isRunning = true;
      current.hasExecuted = true;
      current.commandText = this.extractBufferCommand(term, current);
      entry.lastCommandExecutedAt = Date.now();
      entry.commandOutputStartOffset = entry.ptyBaseOffset + entry.ptyPlainOutput.length;
      this.scheduleBlockSnapshot(entry);
      return;
    }

    if (kind === "D") {
      const current = entry.activeBlockId
        ? entry.blocks.find((b) => b.id === entry.activeBlockId)
        : undefined;
      if (!current) return;
      const code = parts[1] !== undefined ? Number.parseInt(parts[1], 10) : NaN;
      current.exitCode = Number.isFinite(code) ? code : null;
      current.isRunning = false;
      const cursorAtLineStart = term.buffer.active.cursorX === 0;
      const endOffset =
        cursorAtLineStart && current.outputStartMarker && current.outputStartMarker.line < term.buffer.active.baseY + term.buffer.active.cursorY
          ? -1
          : 0;
      current.endMarker = term.registerMarker(endOffset) ?? term.registerMarker(0) ?? null;
      this.scheduleBlockSnapshot(entry);
    }
  }

  private extractBufferCommand(term: Terminal, block: TrackedXtermBlock): string | null {
    const buf = term.buffer.active;
    const promptLine = block.promptMarker.isDisposed ? -1 : block.promptMarker.line;
    const curLine = buf.baseY + buf.cursorY;

    if (block.commandStartLine !== null && block.commandStartLine >= 0) {
      const startLine = block.commandStartLine;
      const endLine = Math.max(startLine, curLine - (buf.cursorX === 0 ? 1 : 0));
      const chunks: string[] = [];
      for (let r = startLine; r <= endLine; r++) {
        const lineText = buf.getLine(r)?.translateToString(true) ?? "";
        chunks.push(r === startLine && block.commandStartCol ? lineText.slice(block.commandStartCol) : lineText);
      }
      const joined = chunks.join(" ").trim();
      if (joined.length > 0) return joined;
    }

    if (promptLine < 0) return null;
    const checkLine = Math.max(promptLine, curLine - 1);
    const raw = buf.getLine(checkLine)?.translateToString(true) ?? "";
    return extractCommandFromLine(raw);
  }

  private scheduleBlockSnapshot(entry: LiveTerminalEntry): void {
    if (entry.blockEmitRaf !== null) return;
    entry.blockEmitRaf = window.requestAnimationFrame(() => {
      entry.blockEmitRaf = null;
      const snap = this.buildBlockSnapshot(entry);
      for (const listener of entry.blockListeners) {
        listener(snap);
      }
    });
  }

  private buildBlockSnapshot(entry: LiveTerminalEntry): CommandBlockSnapshot {
    const term = entry.terminal;
    if (term.buffer.active.type === "alternate") {
      return { rails: [], ticks: [], stickyBlock: null };
    }
    entry.blocks = entry.blocks.filter((b) => !b.promptMarker.isDisposed && b.promptMarker.line >= 0);
    const inputs: CommandBlockInput[] = entry.blocks.map((b) => ({
      id: b.id,
      promptLine: b.promptMarker.line,
      endLine: b.endMarker && !b.endMarker.isDisposed && b.endMarker.line >= 0 ? b.endMarker.line : null,
      exitCode: b.exitCode,
      isRunning: b.isRunning,
      hasExecuted: b.hasExecuted,
      commandText: b.commandText,
    }));
    const buf = term.buffer.active;
    const snap = projectCommandBlocks(inputs, buf.viewportY, term.rows, buf.length);
    const colorSwatches: VisibleColorSwatch[] = [];
    const safeCols = Math.max(1, term.cols);
    const safeRows = Math.max(1, term.rows);
    for (let vr = 0; vr < safeRows; vr++) {
      const absLine = buf.viewportY + vr;
      const lineStr = buf.getLine(absLine)?.translateToString(true);
      if (!lineStr) continue;
      const matches = detectLineColors(lineStr);
      for (const m of matches) {
        const hasLeadingSpace = m.startCol > 0 && lineStr[m.startCol - 1] === " ";
        colorSwatches.push({
          key: `${absLine}-${m.startCol}`,
          visualRow: vr,
          startCol: m.startCol,
          endCol: m.endCol,
          hasLeadingSpace,
          cssColor: m.cssColor,
          rows: safeRows,
          cols: safeCols,
        });
      }
    }
    snap.colorSwatches = colorSwatches;

    if (entry.images.length > 0) {
      entry.images = entry.images.filter((img) => !img.marker.isDisposed && img.marker.line >= 0);
      const visibleImages: VisibleInlineImage[] = [];
      for (const img of entry.images) {
        const line = img.marker.line;
        if (line >= buf.viewportY && line < buf.viewportY + safeRows) {
          visibleImages.push({
            id: img.id,
            visualRow: line - buf.viewportY,
            rows: safeRows,
            dataUrl: img.dataUrl,
            name: img.name,
          });
        }
      }
      snap.inlineImages = visibleImages;
    }

    return snap;
  }

  private bumpActivity(entry: LiveTerminalEntry, byteCount: number): void {
    const now = performance.now();
    const elapsedSec = entry.lastOutputAt > 0 ? Math.max(0, (now - entry.lastOutputAt) / 1000) : 0;
    const decayed = entry.activityLevel * Math.exp(-elapsedSec * 1.8);
    const impulse = Math.min(1, Math.log10(byteCount + 1) / 3.8);
    entry.activityLevel = Math.min(1, Math.max(decayed * 0.65 + impulse * 0.55, impulse));
    entry.lastOutputAt = now;
  }

  getActivityLevel(paneId: string): number {
    const entry = this.entries.get(paneId);
    if (!entry || entry.lastOutputAt <= 0) return 0;
    const elapsedSec = Math.max(0, (performance.now() - entry.lastOutputAt) / 1000);
    const level = entry.activityLevel * Math.exp(-elapsedSec * 1.8);
    return level < 0.02 ? 0 : level;
  }

  dismissInlineImage(paneId: string, imageId: string): void {
    const entry = this.entries.get(paneId);
    if (!entry) return;
    const idx = entry.images.findIndex((img) => img.id === imageId);
    if (idx < 0) return;
    const [removed] = entry.images.splice(idx, 1);
    if (removed && !removed.marker.isDisposed) {
      removed.marker.dispose();
    }
    this.scheduleBlockSnapshot(entry);
  }

  private notifyLinkHover(paneId: string, hint: string | null): void {
    const entry = this.entries.get(paneId);
    if (!entry) return;
    for (const listener of entry.linkHoverListeners) {
      listener(hint);
    }
  }

  subscribeLinkHover(paneId: string, listener: (hint: string | null) => void): () => void {
    const entry = this.entries.get(paneId);
    if (!entry) return () => {};
    entry.linkHoverListeners.add(listener);
    return () => {
      entry.linkHoverListeners.delete(listener);
    };
  }

  subscribeBlocks(paneId: string, listener: (snapshot: CommandBlockSnapshot) => void): () => void {
    const entry = this.entries.get(paneId);
    if (!entry) return () => {};
    entry.blockListeners.add(listener);
    listener(this.buildBlockSnapshot(entry));
    return () => {
      entry.blockListeners.delete(listener);
    };
  }

  scrollToLine(paneId: string, line: number): void {
    const entry = this.entries.get(paneId);
    if (!entry) return;
    entry.terminal.scrollToLine(Math.max(0, line));
    this.scheduleBlockSnapshot(entry);
  }

  jumpPreviousPrompt(paneId: string): void {
    const entry = this.entries.get(paneId);
    if (!entry || entry.terminal.buffer.active.type === "alternate") return;
    const viewportTop = entry.terminal.buffer.active.viewportY;
    const valid = entry.blocks.filter((b) => !b.promptMarker.isDisposed && b.promptMarker.line >= 0);
    for (let i = valid.length - 1; i >= 0; i--) {
      if (valid[i].promptMarker.line < viewportTop) {
        this.scrollToLine(paneId, valid[i].promptMarker.line);
        return;
      }
    }
  }

  jumpNextPrompt(paneId: string): void {
    const entry = this.entries.get(paneId);
    if (!entry || entry.terminal.buffer.active.type === "alternate") return;
    const viewportTop = entry.terminal.buffer.active.viewportY;
    const valid = entry.blocks.filter((b) => !b.promptMarker.isDisposed && b.promptMarker.line >= 0);
    const next = valid.find((b) => b.promptMarker.line > viewportTop);
    if (next) {
      this.scrollToLine(paneId, next.promptMarker.line);
    } else {
      entry.terminal.scrollToBottom();
      this.scheduleBlockSnapshot(entry);
    }
  }

  getBlockOutputText(paneId: string, blockId: string): string {
    const entry = this.entries.get(paneId);
    if (!entry) return "";
    const block = entry.blocks.find((b) => b.id === blockId);
    if (!block || block.promptMarker.isDisposed) return "";
    const buf = entry.terminal.buffer.active;
    const start =
      block.outputStartMarker && !block.outputStartMarker.isDisposed
        ? block.outputStartMarker.line
        : block.promptMarker.line + 1;
    const end =
      block.endMarker && !block.endMarker.isDisposed
        ? block.endMarker.line
        : buf.length - 1;
    if (end < start) return "";
    const lines: string[] = [];
    for (let r = Math.max(0, start); r <= Math.min(buf.length - 1, end); r++) {
      lines.push(buf.getLine(r)?.translateToString(true) ?? "");
    }
    return lines.join("\n").trimEnd();
  }

  rerunCommand(paneId: string, commandText: string): void {
    const entry = this.entries.get(paneId);
    if (!entry || !entry.sessionId) return;
    const trimmed = commandText.replace(/[\r\n]+$/, "");
    if (!trimmed) return;
    ipc.sessionsInput(entry.sessionId, encoder.encode(`${trimmed}\r`)).catch(() => {});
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
            ipc.sessionsResize(sid, cols, rows).catch(() => {});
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

  /** `incremental` keeps the current match while the query is being typed. */
  searchNext(paneId: string, query: string, incremental = false): boolean {
    const entry = this.entries.get(paneId);
    if (!entry) return false;
    if (!query) {
      entry.terminal.clearSelection();
      return false;
    }
    return entry.searchAddon.findNext(query, { incremental });
  }

  searchPrevious(paneId: string, query: string): boolean {
    const entry = this.entries.get(paneId);
    if (!entry || !query) return false;
    return entry.searchAddon.findPrevious(query);
  }

  getTailPreviewLines(paneId: string, maxLines = 5): string[] {
    const entry = this.entries.get(paneId);
    if (!entry || maxLines <= 0) return [];
    const buf = entry.terminal.buffer.active;
    const out: string[] = [];
    for (let r = buf.length - 1; r >= 0; r--) {
      const text = buf.getLine(r)?.translateToString(true)?.trimEnd() ?? "";
      if (text.length > 0) {
        out.push(text);
        if (out.length >= maxLines) break;
      }
    }
    return out.reverse();
  }

  syncSubprocessOffsets(paneId: string, pids: number[]): void {
    const entry = this.entries.get(paneId);
    if (!entry) return;
    const active = new Set(pids);
    for (const key of entry.subprocessOffsets.keys()) {
      if (!active.has(key)) {
        entry.subprocessOffsets.delete(key);
      }
    }
    const total = entry.ptyBaseOffset + entry.ptyPlainOutput.length;
    const recentCmd = Date.now() - entry.lastCommandExecutedAt < 2000;
    for (const pid of pids) {
      if (!entry.subprocessOffsets.has(pid)) {
        entry.subprocessOffsets.set(
          pid,
          recentCmd ? Math.max(entry.ptyBaseOffset, entry.commandOutputStartOffset) : total,
        );
      }
    }
  }

  getSubprocessPtyOutput(paneId: string, pid: number, isPiped: boolean): string {
    const entry = this.entries.get(paneId);
    if (!entry) return "";
    const startOffset =
      entry.subprocessOffsets.get(pid) ?? entry.ptyBaseOffset + entry.ptyPlainOutput.length;
    const rel = Math.max(0, startOffset - entry.ptyBaseOffset);
    let captured = rel < entry.ptyPlainOutput.length ? entry.ptyPlainOutput.slice(rel) : "";
    captured = captured.replace(/^[\r\n]+|[\r\n]+$/g, "");
    if (!captured && !isPiped) {
      captured = this.getTailPreviewLines(paneId, 25).join("\n").trim();
    }
    return captured;
  }

  hasSelection(paneId: string): boolean {
    const entry = this.entries.get(paneId);
    return Boolean(entry?.terminal.hasSelection());
  }

  copySelection(paneId: string): void {
    const entry = this.entries.get(paneId);
    const sel = entry?.terminal.getSelection();
    if (sel) {
      void navigator.clipboard?.writeText(sel);
    }
  }

  selectAll(paneId: string): void {
    this.entries.get(paneId)?.terminal.selectAll();
  }

  clearScrollback(paneId: string): void {
    const entry = this.entries.get(paneId);
    if (!entry) return;
    entry.terminal.clear();
    entry.ptyPlainOutput = "";
    entry.ptyBaseOffset = 0;
    entry.commandOutputStartOffset = 0;
    entry.subprocessOffsets.clear();
    this.clearBlocks(entry);
  }

  getBlockAtClientY(
    paneId: string,
    clientY: number,
  ): { id: string; commandText: string | null; hasExecuted: boolean } | null {
    const entry = this.entries.get(paneId);
    if (!entry || !entry.container) return null;
    const term = entry.terminal;
    if (term.buffer.active.type === "alternate" || term.rows <= 0) return null;
    const rect = entry.container.getBoundingClientRect();
    if (rect.height <= 0) return null;
    const relY = Math.max(0, Math.min(rect.height - 1, clientY - rect.top));
    const visRow = Math.floor((relY / rect.height) * term.rows);
    const absRow = term.buffer.active.viewportY + visRow;
    const bufLast = Math.max(0, term.buffer.active.length - 1);

    for (let i = entry.blocks.length - 1; i >= 0; i--) {
      const b = entry.blocks[i];
      if (b.promptMarker.isDisposed || b.promptMarker.line < 0) continue;
      const start = b.promptMarker.line;
      const end =
        b.endMarker && !b.endMarker.isDisposed && b.endMarker.line >= 0
          ? b.endMarker.line
          : b.isRunning
            ? Math.max(start, bufLast)
            : start;
      if (absRow >= start && absRow <= end) {
        return {
          id: b.id,
          commandText: b.commandText,
          hasExecuted: b.hasExecuted,
        };
      }
    }
    return null;
  }

  applySettings(settings: AppSettings): void {
    this.settings = settings;
    for (const entry of this.entries.values()) {
      entry.terminal.options.fontFamily = settings.fontFamily;
      entry.terminal.options.fontSize = settings.fontSize;
      entry.terminal.options.lineHeight = settings.lineHeight;
      entry.terminal.options.scrollback = settings.scrollbackLines;
      this.syncWebglRenderer(entry, settings);
      entry.terminal.options.theme = resolveXtermTheme(entry.themeId, settings, entry.textColor);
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
    if (entry.blockEmitRaf !== null) {
      window.cancelAnimationFrame(entry.blockEmitRaf);
    }
    this.clearBlocks(entry);
    entry.blockListeners.clear();
    entry.linkHoverListeners.clear();
    entry.webglAddon?.dispose();
    entry.terminal.dispose();
    this.entries.delete(paneId);
  }
}

export const terminalRegistry = new TerminalRegistry();
