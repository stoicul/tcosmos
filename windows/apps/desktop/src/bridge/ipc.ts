import { Channel, invoke } from "@tauri-apps/api/core";
import type {
  AppSettings,
  AvailableRelease,
  CloseMode,
  CreateSessionOutcome,
  CwdState,
  DoctorReport,
  EnvironmentBaseMode,
  EnvironmentDiagnosticReport,
  EnvironmentDiffReport,
  EnvOverlayOp,
  LaunchFailureReport,
  PlatformCapabilities,
  Profile,
  ProfilesListResponse,
  RecoveryMode,
  SessionEvent,
  SubprocessInfo,
  UpdateCheckResult,
  UpdateProgressEvent,
  WorkspacesDocument,
} from "./types";

export function isTauriRuntime(): boolean {
  return typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;
}

export interface CreateSessionParams {
  profileId: string;
  cwd?: string | null;
  envMode?: EnvironmentBaseMode | null;
  extraEnvOverlays?: EnvOverlayOp[];
  extraArgs?: string[];
  recoveryMode?: RecoveryMode | null;
  paneId?: string | null;
  cols: number;
  rows: number;
}

// Browser-only preview mocks when running `vite dev` outside Tauri
const mockProfiles: Profile[] = [
  {
    schemaVersion: 1,
    id: "local.powershell51",
    name: "Windows PowerShell 5.1",
    kind: "local",
    shell: "powerShell51",
    executable: { type: "discovered", provider: "windows-powershell-51" },
    args: [],
    cwd: { type: "home" },
    environment: { base: "inherit", overrides: [] },
    integration: "off",
    appearance: { theme: "cosmos-dark", accentColor: "#3b82f6" },
    closePolicy: "confirmIfActive",
    discoveredPath: "C:\\Windows\\System32\\WindowsPowerShell\\v1.0\\powershell.exe",
    version: "5.1 (Inbox)",
    available: true,
    isBuiltin: true,
  },
  {
    schemaVersion: 1,
    id: "local.cmd",
    name: "Command Prompt (CMD)",
    kind: "local",
    shell: "cmd",
    executable: { type: "discovered", provider: "windows-cmd" },
    args: [],
    cwd: { type: "home" },
    environment: { base: "inherit", overrides: [] },
    integration: "off",
    appearance: { theme: "cosmos-dark", accentColor: "#94a3b8" },
    closePolicy: "confirmIfActive",
    discoveredPath: "C:\\Windows\\System32\\cmd.exe",
    version: "Inbox",
    available: true,
    isBuiltin: true,
  },
  {
    schemaVersion: 1,
    id: "local.gitbash",
    name: "Git Bash",
    kind: "local",
    shell: "gitBash",
    executable: { type: "discovered", provider: "git-bash" },
    args: ["--login", "-i"],
    cwd: { type: "home" },
    environment: { base: "inherit", overrides: [] },
    integration: "off",
    appearance: { theme: "cosmos-dark", accentColor: "#f97316" },
    closePolicy: "confirmIfActive",
    discoveredPath: "C:\\Program Files\\Git\\bin\\bash.exe",
    version: "GNU bash",
    available: true,
    isBuiltin: true,
  },
];

const defaultSettings: AppSettings = {
  schemaVersion: 1,
  theme: "midnight-slate",
  fontFamily: "'Cascadia Code', 'JetBrains Mono', Consolas, monospace",
  fontSize: 11,
  lineHeight: 1.25,
  scrollbackLines: 10000,
  rendererMode: "auto",
  copyOnSelect: false,
  confirmMultilinePaste: true,
  restoreWorkspaceOnStart: true,
  showSidebar: false,
  showShellSyntaxHints: false,
  defaultClosePolicy: "confirmIfActive",
  appOpacity: 1.0,
  terminalOpacity: 0.92,
  translucentChrome: true,
  backdropEffect: "none",
  ambientEffect: "none",
  ambientEffectIntensity: 0.55,
  shellIntegrationEnabled: true,
  separateTerminalHistory: true,
  tabSleepTimeoutMinutes: 15,
};

export const ipc = {
  async capabilities(): Promise<PlatformCapabilities> {
    if (!isTauriRuntime()) {
      return {
        platform: "browser-preview",
        architecture: "x86_64",
        osVersion: "Web Preview (launch via Tauri for live ConPTY)",
        conptySupported: false,
        freshLoginEnvSupported: false,
        jobObjectTreeCleanup: false,
        wslDiscoverySupported: false,
      };
    }
    return invoke<PlatformCapabilities>("app_capabilities");
  },

  async profilesList(): Promise<ProfilesListResponse> {
    if (!isTauriRuntime()) {
      return { profiles: mockProfiles, defaultProfileId: "local.powershell51" };
    }
    return invoke<ProfilesListResponse>("profiles_list");
  },

  async profilesRefresh(): Promise<ProfilesListResponse> {
    if (!isTauriRuntime()) {
      return { profiles: mockProfiles, defaultProfileId: "local.powershell51" };
    }
    return invoke<ProfilesListResponse>("profiles_refresh");
  },

  async profilesSave(profile: Profile, setAsDefault?: boolean): Promise<ProfilesListResponse> {
    if (!isTauriRuntime()) {
      return { profiles: mockProfiles, defaultProfileId: profile.id };
    }
    return invoke<ProfilesListResponse>("profiles_save", {
      profile,
      setAsDefault: setAsDefault ?? false,
    });
  },

  async profilesDelete(profileId: string): Promise<ProfilesListResponse> {
    if (!isTauriRuntime()) {
      return {
        profiles: mockProfiles.filter((p) => p.id !== profileId),
        defaultProfileId: "local.powershell51",
      };
    }
    return invoke<ProfilesListResponse>("profiles_delete", { profileId });
  },

  async sessionsCreate(
    request: CreateSessionParams,
    onEvent: (ev: SessionEvent) => void,
  ): Promise<CreateSessionOutcome> {
    if (!isTauriRuntime()) {
      const id = `preview-${crypto.randomUUID().slice(0, 8)}`;
      const profile = mockProfiles.find((p) => p.id === request.profileId) ?? mockProfiles[0];
      setTimeout(() => {
        const msg = `\x1b[36mtCosmos Browser Preview\x1b[0m — Run via \x1b[33mcargo run -p tcosmos-desktop\x1b[0m for real Windows ConPTY (${profile.name}).\r\n`;
        const bytes = Array.from(new TextEncoder().encode(msg));
        onEvent({ event: "output", sessionId: id, endOffset: bytes.length, data: bytes });
      }, 30);
      return {
        status: "started",
        session: {
          sessionId: id,
          profileId: profile.id,
          profileName: profile.name,
          shell: profile.shell,
          executable: profile.discoveredPath ?? "",
          pid: 0,
          state: "running",
          envMode: request.envMode ?? profile.environment.base,
          cwd: {
            directory: { kind: "windowsPath", path: "C:\\Users\\Preview" },
            source: "launchDirectory",
            confidence: "launchOnly",
            updatedAt: new Date().toISOString(),
          },
          jobCleanup: "notApplicable",
          warnings: [],
        },
      };
    }

    const channel = new Channel<SessionEvent>();
    channel.onmessage = onEvent;
    return invoke<CreateSessionOutcome>("sessions_create", {
      request: {
        profileId: request.profileId,
        cwd: request.cwd ?? null,
        envMode: request.envMode ?? null,
        extraEnvOverlays: request.extraEnvOverlays ?? [],
        extraArgs: request.extraArgs ?? [],
        recoveryMode: request.recoveryMode ?? null,
        paneId: request.paneId ?? null,
        cols: request.cols,
        rows: request.rows,
      },
      onEvent: channel,
    });
  },

  async sessionsInput(sessionId: string, data: Uint8Array): Promise<void> {
    if (!isTauriRuntime()) return;
    await invoke("sessions_input", { sessionId, data: Array.from(data) });
  },

  async sessionsResize(sessionId: string, cols: number, rows: number): Promise<void> {
    if (!isTauriRuntime()) return;
    await invoke("sessions_resize", { sessionId, cols, rows });
  },

  async sessionsAck(sessionId: string, processedOffset: number): Promise<void> {
    if (!isTauriRuntime()) return;
    await invoke("sessions_ack", { sessionId, processedOffset });
  },

  async sessionsClose(sessionId: string, mode: CloseMode): Promise<void> {
    if (!isTauriRuntime()) return;
    await invoke("sessions_close", { sessionId, mode });
  },

  async sessionsSnapshotCwds(): Promise<Record<string, CwdState>> {
    if (!isTauriRuntime()) return {};
    return invoke<Record<string, CwdState>>("sessions_snapshot_cwds");
  },

  async sessionsSnapshotSubprocesses(): Promise<Record<string, SubprocessInfo[]>> {
    if (!isTauriRuntime()) return {};
    return invoke<Record<string, SubprocessInfo[]>>("sessions_snapshot_subprocesses");
  },

  async sessionsReadSubprocessOutput(sessionId: string, pid: number): Promise<string | null> {
    if (!isTauriRuntime()) return null;
    return invoke<string | null>("sessions_read_subprocess_output", { sessionId, pid });
  },

  async sessionsTerminateSubprocess(sessionId: string, pid: number): Promise<void> {
    if (!isTauriRuntime()) return;
    await invoke("sessions_terminate_subprocess", { sessionId, pid });
  },

  async historyCleanupPane(paneId: string): Promise<void> {
    if (!isTauriRuntime()) return;
    await invoke("history_cleanup_pane", { paneId });
  },

  async inspectEnvironment(params: {
    mode: EnvironmentBaseMode;
    profileId?: string | null;
    checkPaths?: boolean;
    revealNonSensitive?: boolean;
  }): Promise<EnvironmentDiagnosticReport> {
    if (!isTauriRuntime()) {
      return {
        mode: params.mode,
        variableCount: 0,
        totalUtf16BlockUnits: 0,
        maxVariableValueUtf16Len: 0,
        collisions: [],
        warnings: ["Running in browser preview mode; connect via Tauri desktop for live Win32 environment inspection."],
        missingCoreVariables: [],
        pathDiagnostics: {
          present: false,
          totalUtf16Len: 0,
          entryCount: 0,
          emptyEntryCount: 0,
          duplicateCandidateCount: 0,
          missingDirectoryCount: 0,
          networkPathCount: 0,
          unresolvedPlaceholderCount: 0,
          malformedQuoteCount: 0,
          entries: [],
          proposedDedupEntryCount: 0,
        },
        psModulePathDiagnostics: {
          present: false,
          totalUtf16Len: 0,
          entryCount: 0,
          hasPowershell51Paths: false,
          hasPowershell7Paths: false,
          warnings: [],
        },
        variables: [],
      };
    }
    return invoke<EnvironmentDiagnosticReport>("diagnostics_inspect_environment", {
      mode: params.mode,
      profileId: params.profileId ?? null,
      checkPaths: params.checkPaths ?? false,
      revealNonSensitive: params.revealNonSensitive ?? false,
    });
  },

  async compareEnvironments(
    baseMode: EnvironmentBaseMode,
    targetMode: EnvironmentBaseMode,
  ): Promise<EnvironmentDiffReport> {
    if (!isTauriRuntime()) {
      return {
        baseMode,
        targetMode,
        baseTotalUtf16Units: 0,
        targetTotalUtf16Units: 0,
        added: [],
        removed: [],
        changed: [],
        unchangedCount: 0,
      };
    }
    return invoke<EnvironmentDiffReport>("diagnostics_compare_environments", {
      baseMode,
      targetMode,
    });
  },

  async doctor(redacted = true): Promise<DoctorReport> {
    if (!isTauriRuntime()) {
      return {
        appName: "tCosmos",
        appVersion: "0.1.0",
        generatedAt: new Date().toISOString(),
        redacted,
        capabilities: await this.capabilities(),
        discoveredProfiles: [],
        recentFailures: [],
        recentEvents: [],
        notes: ["Browser preview mode."],
      };
    }
    return invoke<DoctorReport>("diagnostics_doctor", { redacted });
  },

  async formatRedactedFailure(
    report: LaunchFailureReport,
    includeStartupOutput = false,
  ): Promise<string> {
    if (!isTauriRuntime()) {
      return `Profile: ${report.profileName}\nStage: ${report.stageSummary}`;
    }
    return invoke<string>("diagnostics_format_redacted_failure", {
      report,
      includeStartupOutput,
    });
  },

  async workspacesLoad(): Promise<WorkspacesDocument> {
    if (!isTauriRuntime()) {
      return { schemaVersion: 1, workspaces: [] };
    }
    return invoke<WorkspacesDocument>("workspaces_load");
  },

  async workspacesSave(doc: WorkspacesDocument): Promise<void> {
    if (!isTauriRuntime()) return;
    await invoke("workspaces_save", { doc });
  },

  async settingsLoad(): Promise<AppSettings> {
    if (!isTauriRuntime()) {
      return defaultSettings;
    }
    return invoke<AppSettings>("settings_load");
  },

  async settingsSave(settings: AppSettings): Promise<void> {
    if (!isTauriRuntime()) return;
    await invoke("settings_save", { settings });
  },

  async windowSetAppearance(appOpacity: number, backdropEffect: string): Promise<void> {
    if (!isTauriRuntime()) return;
    await invoke("window_set_appearance", {
      appOpacity,
      backdropEffect,
    });
  },

  async updaterCheck(force = false): Promise<UpdateCheckResult> {
    if (!isTauriRuntime()) {
      return { currentVersion: "0.1.1", availableRelease: null };
    }
    return invoke<UpdateCheckResult>("updater_check", { force });
  },

  async updaterInstallAndRestart(
    release: AvailableRelease,
    onProgress: (ev: UpdateProgressEvent) => void,
  ): Promise<void> {
    if (!isTauriRuntime()) {
      throw new Error("Self-update is only available inside the desktop application.");
    }
    const channel = new Channel<UpdateProgressEvent>();
    channel.onmessage = onProgress;
    await invoke("updater_install_and_restart", {
      release,
      onProgress: channel,
    });
  },
};
