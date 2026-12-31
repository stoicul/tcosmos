import { describe, expect, it } from "vitest";
import { matchAppShortcut } from "./shortcuts";

const key = (code: string, mods: Partial<Record<"ctrlKey" | "shiftKey" | "altKey", boolean>>) => ({
  code,
  ctrlKey: false,
  shiftKey: false,
  altKey: false,
  metaKey: false,
  ...mods,
});

describe("matchAppShortcut", () => {
  it("maps tab, font and palette keys", () => {
    expect(matchAppShortcut(key("KeyT", { ctrlKey: true, shiftKey: true }))).toBe("newTab");
    expect(matchAppShortcut(key("Tab", { ctrlKey: true }))).toBe("nextTab");
    expect(matchAppShortcut(key("Tab", { ctrlKey: true, shiftKey: true }))).toBe("previousTab");
    expect(matchAppShortcut(key("Equal", { ctrlKey: true }))).toBe("fontLarger");
    expect(matchAppShortcut(key("KeyP", { ctrlKey: true, shiftKey: true }))).toBe("commandPalette");
  });

  it("leaves shell keys and AltGr combinations to the terminal", () => {
    expect(matchAppShortcut(key("KeyW", { ctrlKey: true }))).toBeNull();
    expect(matchAppShortcut(key("KeyT", { ctrlKey: true }))).toBeNull();
    expect(matchAppShortcut(key("Tab", {}))).toBeNull();
    expect(matchAppShortcut(key("Digit0", { ctrlKey: true, altKey: true }))).toBeNull();
  });
});
