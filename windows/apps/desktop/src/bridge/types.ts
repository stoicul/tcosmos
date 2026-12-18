export type ShellKind =
  | "powerShell51"
  | "powerShell7"
  | "cmd"
  | "gitBash"
  | "wsl"
  | "custom";

export type EnvironmentBaseMode = "inherit" | "fresh" | "minimal";

export type EnvOverlayOp =
  | { op: "set"; name: string; value: string }
  | { op: "remove"; name: string }
  | { op: "prependPath"; name: string; entry: string }
  | { op: "appendPath"; name: string; entry: string };

export type RecoveryMode =
  | { kind: "retryOriginal" }
  | { kind: "noProfile" }
  | { kind: "freshEnvironment" }
  | { kind: "minimalEnvironment" }
  | { kind: "stripPsModulePath" }
  | { kind: "minimalPath" }
  | { kind: "alternateProfile"; profileId: string };

export type CloseMode = "graceful" | "force";
export type ClosePolicy = "confirmIfActive" | "alwaysConfirm" | "neverConfirm";
export type SessionState =
  | "created"
  | "validating"
  | "starting"
  | "running"
  | "closing"
  | "exited"
  | "failed";

export type LaunchStage =
  | "validation"
  | "executableResolution"
  | "workingDirectoryValidation"
  | "environmentPreparation"
  | "ptyCreation"
  | "processSpawn"
  | "startupExit"
  | "runtimeIo"
  | "teardown";

export type JobCleanupCapability =
  | "fullJobObject"
  | "degradedSingleProcess"
  | "notApplicable";

export type ProfileExecutable =
  | { type: "discovered"; provider: string }
  | { type: "explicit"; path: string };

export type ProfileCwd =
  | { type: "home" }
  | { type: "explicit"; path: string }
  | { type: "wsl"; distro: string; path: string };

export interface ProfileEnvironment {
  base: EnvironmentBaseMode;
  overrides: EnvOverlayOp[];
}

export interface ProfileAppearance {
  theme: string;
  accentColor?: string | null;
  fontFamily?: string | null;
  fontSize?: number | null;
}

export interface Profile {
  schemaVersion: number;
  id: string;
  name: string;
  kind: string;
  shell: ShellKind;
  executable: ProfileExecutable;
  args: string[];
  cwd: ProfileCwd;
  environment: ProfileEnvironment;
  integration: "off" | "optional";
  appearance: ProfileAppearance;
  closePolicy: ClosePolicy;
  discoveredPath?: string | null;
  version?: string | null;
  available: boolean;
  unavailableReason?: string | null;
  isBuiltin: boolean;
  wslDistro?: string | null;
}

export interface ProfilesListResponse {
  profiles: Profile[];
  defaultProfileId?: string | null;
}

export type DirectoryRef =
  | { kind: "windowsPath"; path: string }
  | { kind: "wslPath"; distro: string; path: string };

export interface CwdState {
  directory: DirectoryRef;
  source: "launchDirectory" | "osc7" | "osc99" | "osc633" | "processInspection" | "profileDefault";
  confidence: "confirmed" | "lastKnown" | "launchOnly";
  updatedAt: string;
}

export interface NativeErrorInfo {
  operation: string;
  osCode?: number | null;
  hresult?: number | null;
  message: string;
  context: [string, string][];
}

export interface RecoverySuggestion {
  label: string;
  description: string;
  mode: RecoveryMode;
}

export interface LaunchFailureReport {
  sessionId: string;
  profileId: string;
  profileName: string;
  shell: ShellKind;
  executable: string;
  cwd: string;
  envMode: EnvironmentBaseMode;
  stage: LaunchStage;
  stageSummary: string;
  exitCode?: number | null;
  startupOutput: string;
  environmentFindings: string[];
  nativeError?: NativeErrorInfo | null;
  suggestedRecoveries: RecoverySuggestion[];
  occurredAt: string;
}

export interface CreatedSessionInfo {
  sessionId: string;
  profileId: string;
  profileName: string;
  shell: ShellKind;
  executable: string;
  pid: number;
  state: SessionState;
  envMode: EnvironmentBaseMode;
  cwd: CwdState;
  jobCleanup: JobCleanupCapability;
  warnings: string[];
}

export type CreateSessionOutcome =
  | { status: "started"; session: CreatedSessionInfo }
  | { status: "failed"; report: LaunchFailureReport };

export interface ExitStatus {
  exitCode?: number | null;
  rawCode?: number | null;
  observedAt: string;
  terminatedByManager: boolean;
}

export type OscMetadataEvent =
  | { kind: "workingDirectory"; directory: DirectoryRef; source: CwdState["source"]; confidence: CwdState["confidence"]; updatedAt: string }
  | { kind: "promptStart" }
  | { kind: "commandStart" }
  | { kind: "commandExecuted" }
  | { kind: "commandFinished"; exitCode?: number | null }
  | { kind: "titleChanged"; title: string };

export type SessionEvent =
  | { event: "state"; sessionId: string; state: SessionState; timestamp: string }
  | { event: "output"; sessionId: string; endOffset: number; data: number[] }
  | { event: "processExited"; sessionId: string; status: ExitStatus }
  | { event: "outputClosed"; sessionId: string; totalBytes: number; drainComplete: boolean }
  | { event: "error"; sessionId: string; stage: LaunchStage; message: string }
  | { event: "metadata"; sessionId: string; metadata: OscMetadataEvent }
  | { event: "launchFailure"; sessionId: string; report: LaunchFailureReport };

export interface PlatformCapabilities {
  platform: string;
  architecture: string;
  osVersion: string;
  conptySupported: boolean;
  freshLoginEnvSupported: boolean;
  jobObjectTreeCleanup: boolean;
  wslDiscoverySupported: boolean;
}

export interface EnvVariableSummary {
  name: string;
  nameUtf16Len: number;
  valueUtf16Len: number;
  source: string;
  isHiddenDrive: boolean;
  isSensitive: boolean;
  isEmpty: boolean;
  valuePreview?: string | null;
}

export interface PathEntryDiagnostic {
  index: number;
  raw: string;
  isEmpty: boolean;
  isDuplicateCandidate: boolean;
  isUncOrNetwork: boolean;
  hasUnresolvedPlaceholder: boolean;
  hasMalformedQuotes: boolean;
  exists?: boolean | null;
}

export interface PathDiagnostics {
  present: boolean;
  totalUtf16Len: number;
  entryCount: number;
  emptyEntryCount: number;
  duplicateCandidateCount: number;
  missingDirectoryCount: number;
  networkPathCount: number;
  unresolvedPlaceholderCount: number;
  malformedQuoteCount: number;
  entries: PathEntryDiagnostic[];
  proposedDedupEntryCount: number;
}

export interface PsModulePathDiagnostics {
  present: boolean;
  totalUtf16Len: number;
  entryCount: number;
  hasPowershell51Paths: boolean;
  hasPowershell7Paths: boolean;
  warnings: string[];
}

export interface EnvironmentDiagnosticReport {
  mode: EnvironmentBaseMode;
  variableCount: number;
  totalUtf16BlockUnits: number;
  maxVariableName?: string | null;
  maxVariableValueUtf16Len: number;
  collisions: { keptName: string; replacedName: string; reason: string }[];
  warnings: string[];
  missingCoreVariables: string[];
  pathDiagnostics: PathDiagnostics;
  psModulePathDiagnostics: PsModulePathDiagnostics;
  variables: EnvVariableSummary[];
}

export interface EnvDiffItem {
  name: string;
  baseUtf16Len?: number | null;
  targetUtf16Len?: number | null;
  baseSource?: string | null;
  targetSource?: string | null;
  isSensitive: boolean;
}

export interface EnvironmentDiffReport {
  baseMode: EnvironmentBaseMode;
  targetMode: EnvironmentBaseMode;
  baseTotalUtf16Units: number;
  targetTotalUtf16Units: number;
  added: EnvDiffItem[];
  removed: EnvDiffItem[];
  changed: EnvDiffItem[];
  unchangedCount: number;
}

export interface DiagnosticEvent {
  id: string;
  timestamp: string;
  category: string;
  level: "info" | "warn" | "error";
  sessionId?: string | null;
  stage?: LaunchStage | null;
  shell?: ShellKind | null;
  elapsedMs?: number | null;
  nativeCode?: number | null;
  message: string;
  fields: Record<string, string>;
}

export interface DoctorReport {
  appName: string;
  appVersion: string;
  generatedAt: string;
  redacted: boolean;
  capabilities: PlatformCapabilities;
  discoveredProfiles: {
    id: string;
    name: string;
    shell: ShellKind;
    available: boolean;
    executable?: string | null;
    version?: string | null;
    unavailableReason?: string | null;
  }[];
  recentFailures: {
    sessionId: string;
    profileId: string;
    shell: ShellKind;
    stage: LaunchStage;
    exitCode?: number | null;
    findingsCount: number;
    nativeCode?: number | null;
    occurredAt: string;
  }[];
  recentEvents: DiagnosticEvent[];
  notes: string[];
}

export type SplitDirection = "horizontal" | "vertical";

export type LayoutNode =
  | {
      type: "terminal";
      paneId: string;
      profileId: string;
      title?: string | null;
      cwd?: string | null;
      theme?: string | null;
      textColor?: string | null;
    }
  | {
      type: "split";
      splitId: string;
      direction: SplitDirection;
      ratio: number;
      first: LayoutNode;
      second: LayoutNode;
    };

export interface WorkspaceTab {
  tabId: string;
  title: string;
  customTitle?: boolean;
  color?: string | null;
  pinned: boolean;
  layout: LayoutNode;
}

export interface Workspace {
  id: string;
  name: string;
  defaultCwd?: string | null;
  defaultProfileId?: string | null;
  tabs: WorkspaceTab[];
  activeTabId?: string | null;
  updatedAt: string;
}

export interface WorkspacesDocument {
  schemaVersion: number;
  activeWorkspaceId?: string | null;
  workspaces: Workspace[];
}

export type BackdropEffect = "none" | "acrylic" | "mica" | "tabbed";
export type AmbientEffect = "none" | "snowfall";

export interface AppSettings {
  schemaVersion: number;
  theme: string;
  fontFamily: string;
  fontSize: number;
  lineHeight: number;
  scrollbackLines: number;
  rendererMode: "auto" | "webgl" | "dom";
  copyOnSelect: boolean;
  confirmMultilinePaste: boolean;
  restoreWorkspaceOnStart: boolean;
  showSidebar: boolean;
  showShellSyntaxHints: boolean;
  defaultClosePolicy: ClosePolicy;
  appOpacity: number;
  terminalOpacity: number;
  translucentChrome: boolean;
  backdropEffect: BackdropEffect;
  ambientEffect?: AmbientEffect;
  ambientEffectIntensity?: number;
  shellIntegrationEnabled: boolean;
  separateTerminalHistory: boolean;
  tabSleepTimeoutMinutes: number;
}

export interface SubprocessInfo {
  pid: number;
  ppid: number;
  parentName?: string | null;
  depth: number;
  name: string;
  cmdline: string;
  cwd: string;
  stdoutPath?: string | null;
  stdoutIsPipe: boolean;
  startTimeUnixSec: number;
  residentBytes: number;
  cpuTimeMs: number;
}

export interface AvailableRelease {
  version: string;
  tagName: string;
  releaseNotes: string;
  htmlUrl: string;
  assetName: string;
  downloadUrl: string;
  assetSize: number;
}

export interface UpdateCheckResult {
  currentVersion: string;
  availableRelease: AvailableRelease | null;
}

export type UpdateProgressEvent =
  | { stage: "downloading"; progress: number | null }
  | { stage: "extracting" }
  | { stage: "installing" };

export type UpdateStatus =
  | { kind: "idle" }
  | { kind: "checking" }
  | { kind: "upToDate"; checkedAt: number }
  | { kind: "available"; release: AvailableRelease }
  | { kind: "downloading"; release: AvailableRelease; progress: number | null }
  | { kind: "extracting"; release: AvailableRelease }
  | { kind: "installing"; release: AvailableRelease }
  | { kind: "failed"; message: string; release: AvailableRelease | null };

export function shellLabel(shell: ShellKind): string {
  switch (shell) {
    case "powerShell51":
      return "Windows PowerShell 5.1";
    case "powerShell7":
      return "PowerShell 7";
    case "cmd":
      return "CMD";
    case "gitBash":
      return "Git Bash";
    case "wsl":
      return "WSL";
    case "custom":
      return "Custom";
  }
}

export function shellShortBadge(shell: ShellKind): string {
  switch (shell) {
    case "powerShell51":
      return "PS 5.1";
    case "powerShell7":
      return "PS 7";
    case "cmd":
      return "CMD";
    case "gitBash":
      return "BASH";
    case "wsl":
      return "WSL";
    case "custom":
      return "EXE";
  }
}

export function shellSyntaxHint(shell: ShellKind): string {
  switch (shell) {
    case "powerShell51":
    case "powerShell7":
      return "PowerShell: Get-ChildItem / dir / ls alias; Windows paths";
    case "cmd":
      return "CMD: dir, set, copy (Bash commands like `ls -la` are not native CMD commands)";
    case "gitBash":
      return "Git Bash: GNU Bash syntax (`ls -la`, `grep`), POSIX mounts `/c/...`";
    case "wsl":
      return "WSL Linux: native Linux shell (`ls -la`, `/mnt/c/...`)";
    case "custom":
      return "Custom executable launched directly with explicit arguments";
  }
}
