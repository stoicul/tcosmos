import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const invokeMock = vi.fn();

vi.mock("@tauri-apps/api/core", () => ({
  invoke: (...args: unknown[]) => invokeMock(...args),
  Channel: class MockChannel {
    onmessage: ((ev: unknown) => void) | null = null;
  },
}));

import { ipc } from "./ipc";

describe("ipc.sessionsCreate", () => {
  beforeEach(() => {
    invokeMock.mockReset();
    invokeMock.mockResolvedValue({ status: "started", session: { sessionId: "s1" } });
    (globalThis as Record<string, unknown>).window = { __TAURI_INTERNALS__: {} };
  });

  afterEach(() => {
    delete (globalThis as Record<string, unknown>).window;
  });

  it("forwards paneId to sessions_create so per-pane history is isolated and persisted", async () => {
    await ipc.sessionsCreate(
      {
        profileId: "local.powershell51",
        cwd: "D:\\dev\\project",
        paneId: "pane-saved-42",
        cols: 120,
        rows: 30,
      },
      () => {},
    );

    expect(invokeMock).toHaveBeenCalledTimes(1);
    const [command, payload] = invokeMock.mock.calls[0] as [
      string,
      { request: Record<string, unknown> },
    ];
    expect(command).toBe("sessions_create");
    expect(payload.request.paneId).toBe("pane-saved-42");
    expect(payload.request.profileId).toBe("local.powershell51");
    expect(payload.request.cwd).toBe("D:\\dev\\project");
  });

  it("sends null paneId when none is provided", async () => {
    await ipc.sessionsCreate(
      {
        profileId: "local.gitbash",
        cols: 100,
        rows: 24,
      },
      () => {},
    );

    const [, payload] = invokeMock.mock.calls[0] as [
      string,
      { request: Record<string, unknown> },
    ];
    expect(payload.request.paneId).toBeNull();
  });
});
