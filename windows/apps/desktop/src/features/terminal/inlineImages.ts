export interface ParsedOsc1337Image {
  dataUrl: string;
  name: string | null;
}

const MAX_BASE64_CHARS = 5_600_000;

function detectMimeFromBase64(b64: string): string | null {
  if (b64.startsWith("iVBORw0KGgo")) return "image/png";
  if (b64.startsWith("/9j/")) return "image/jpeg";
  if (b64.startsWith("R0lGOD")) return "image/gif";
  if (b64.startsWith("UklGR")) return "image/webp";
  return null;
}

export function parseOsc1337InlineImage(payload: string): ParsedOsc1337Image | null {
  if (!payload.startsWith("File=")) return null;
  const rest = payload.slice("File=".length);
  const colonIdx = rest.indexOf(":");
  if (colonIdx < 0) return null;

  const argsRaw = rest.slice(0, colonIdx);
  const b64 = rest.slice(colonIdx + 1).replace(/\s+/g, "");
  if (!b64 || b64.length > MAX_BASE64_CHARS) return null;

  let isInline = false;
  let name: string | null = null;
  for (const part of argsRaw.split(";")) {
    const eq = part.indexOf("=");
    if (eq < 0) continue;
    const key = part.slice(0, eq).trim().toLowerCase();
    const val = part.slice(eq + 1).trim();
    if (key === "inline" && (val === "1" || val.toLowerCase() === "true")) {
      isInline = true;
    } else if (key === "name" && val.length > 0) {
      name = val;
    }
  }

  if (!isInline) return null;
  const mime = detectMimeFromBase64(b64);
  if (!mime) return null;

  return {
    dataUrl: `data:${mime};base64,${b64}`,
    name,
  };
}
