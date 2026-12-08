const HOST_PORT_REGEX =
  /(?:https?:\/\/)?(?:localhost|127\.0\.0\.1|0\.0\.0\.0|\[::1?\]):(\d{2,5})(?=\b|\/|\s|$)/gi;
const LISTENING_PORT_REGEX =
  /\blistening\s+(?:on\s+)?(?:port\s+|:)(\d{2,5})\b/gi;

export function extractListeningPorts(text: string): number[] {
  if (!text) return [];
  const ports = new Set<number>();

  const collect = (regex: RegExp) => {
    regex.lastIndex = 0;
    let m: RegExpExecArray | null;
    while ((m = regex.exec(text)) !== null) {
      const port = Number.parseInt(m[1], 10);
      if (Number.isFinite(port) && port >= 80 && port <= 65535) {
        ports.add(port);
      }
    }
  };

  collect(HOST_PORT_REGEX);
  collect(LISTENING_PORT_REGEX);

  return Array.from(ports).sort((a, b) => a - b);
}
