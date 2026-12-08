export interface DetectedLinkMatch {
  startCol: number;
  endCol: number;
  target: string;
  displayText: string;
  kind: "url" | "filePath";
  line?: number;
  col?: number;
}

export interface DetectedColorMatch {
  startCol: number;
  endCol: number;
  r: number;
  g: number;
  b: number;
  a: number;
  cssColor: string;
}

const URL_REGEX = /(?:https?:\/\/[^\s<>"'`)\]}]+|localhost:\d{2,5}(?:\/[^\s<>"'`)\]}]*)?)/gi;
const FILE_PATH_REGEX =
  /(?:^|(?<=[\s"'(\[]))((?:[A-Za-z]:\\|~[\\/]|(?:\.\.?[\\/])|\/)?(?:[A-Za-z0-9._-]+[\\/])*[A-Za-z0-9._-]+\.[A-Za-z0-9]{1,10})(?::(\d+))?(?::(\d+))?(?=$|[\s"'),;\]:])/g;
const HEX_COLOR_REGEX = /(?<![A-Za-z0-9_])#([0-9A-Fa-f]{6})(?![0-9A-Fa-f])/g;
const RGB_COLOR_REGEX =
  /(?<![A-Za-z0-9_])rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})(?:\s*,\s*([01](?:\.\d+)?|\.\d+))?\s*\)/gi;

export function detectLineLinks(lineText: string): DetectedLinkMatch[] {
  const results: DetectedLinkMatch[] = [];

  URL_REGEX.lastIndex = 0;
  let m: RegExpExecArray | null;
  while ((m = URL_REGEX.exec(lineText)) !== null) {
    let raw = m[0];
    while (raw.length > 0 && /[.,;:]/.test(raw[raw.length - 1])) {
      raw = raw.slice(0, -1);
    }
    if (!raw) continue;
    const startCol = m.index;
    const endCol = startCol + raw.length - 1;
    const target = /^https?:\/\//i.test(raw) ? raw : `http://${raw}`;
    results.push({
      startCol,
      endCol,
      target,
      displayText: raw,
      kind: "url",
    });
  }

  FILE_PATH_REGEX.lastIndex = 0;
  while ((m = FILE_PATH_REGEX.exec(lineText)) !== null) {
    const pathStr = m[1];
    const lineNum = m[2] ? Number.parseInt(m[2], 10) : undefined;
    const colNum = m[3] ? Number.parseInt(m[3], 10) : undefined;
    const hasSeparator = pathStr.includes("/") || pathStr.includes("\\");
    if (!hasSeparator && lineNum === undefined) continue;

    const full = m[0];
    const startCol = m.index;
    const endCol = startCol + full.length - 1;
    if (results.some((r) => !(endCol < r.startCol || startCol > r.endCol))) {
      continue;
    }

    results.push({
      startCol,
      endCol,
      target: pathStr,
      displayText: full,
      kind: "filePath",
      line: lineNum,
      col: colNum,
    });
  }

  return results.sort((a, b) => a.startCol - b.startCol);
}

export function detectLineColors(lineText: string): DetectedColorMatch[] {
  if (!lineText.includes("#") && !lineText.toLowerCase().includes("rgb")) {
    return [];
  }

  const results: DetectedColorMatch[] = [];
  HEX_COLOR_REGEX.lastIndex = 0;
  let m: RegExpExecArray | null;
  while ((m = HEX_COLOR_REGEX.exec(lineText)) !== null) {
    const hex = m[1];
    const r = Number.parseInt(hex.slice(0, 2), 16);
    const g = Number.parseInt(hex.slice(2, 4), 16);
    const b = Number.parseInt(hex.slice(4, 6), 16);
    results.push({
      startCol: m.index,
      endCol: m.index + m[0].length - 1,
      r,
      g,
      b,
      a: 1,
      cssColor: `rgb(${r}, ${g}, ${b})`,
    });
  }

  RGB_COLOR_REGEX.lastIndex = 0;
  while ((m = RGB_COLOR_REGEX.exec(lineText)) !== null) {
    const r = Number.parseInt(m[1], 10);
    const g = Number.parseInt(m[2], 10);
    const b = Number.parseInt(m[3], 10);
    if (r > 255 || g > 255 || b > 255) continue;
    const a = m[4] !== undefined ? Math.min(1, Math.max(0, Number.parseFloat(m[4]))) : 1;
    results.push({
      startCol: m.index,
      endCol: m.index + m[0].length - 1,
      r,
      g,
      b,
      a,
      cssColor: `rgba(${r}, ${g}, ${b}, ${Math.max(0.15, a)})`,
    });
  }

  return results.sort((a, b) => a.startCol - b.startCol);
}

export function resolveWindowsFileTarget(rawPath: string, cwd: string | null): string {
  const cleaned = rawPath.replace(/^file:\/\//i, "");
  if (/^[A-Za-z]:[\\/]/.test(cleaned) || cleaned.startsWith("\\\\")) {
    return cleaned.replace(/\//g, "\\");
  }
  if (!cwd) return cleaned;

  const base = cwd.replace(/[\\/]+$/, "");
  const sep = base.includes("\\") ? "\\" : "/";
  const relParts = cleaned.split(/[\\/]+/).filter(Boolean);
  const baseParts = base.split(/[\\/]+/);

  for (const part of relParts) {
    if (part === ".") continue;
    if (part === "..") {
      if (baseParts.length > 1) baseParts.pop();
    } else {
      baseParts.push(part);
    }
  }
  return baseParts.join(sep);
}

export function buildOpenHref(link: DetectedLinkMatch, cwd: string | null): string {
  if (link.kind === "url") {
    return link.target;
  }
  const resolved = resolveWindowsFileTarget(link.target, cwd);
  const slashPath = resolved.replace(/\\/g, "/");
  const prefixed = slashPath.startsWith("/") ? slashPath : `/${slashPath}`;
  if (link.line !== undefined) {
    const suffix = link.col !== undefined ? `:${link.line}:${link.col}` : `:${link.line}`;
    return `vscode://file${prefixed}${suffix}`;
  }
  return `file://${prefixed}`;
}

export function openExternalLink(href: string): void {
  try {
    const opened = window.open(href, "_blank", "noopener,noreferrer");
    if (!opened) {
      const a = document.createElement("a");
      a.href = href;
      a.target = "_blank";
      a.rel = "noopener noreferrer";
      a.click();
    }
  } catch {
    // Ignore blocked popups
  }
}
