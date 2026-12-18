use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::BTreeMap;

/// Terminal dimensions in character cells.
#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct TerminalSize {
    pub cols: u16,
    pub rows: u16,
}

impl TerminalSize {
    pub const MIN_COLS: u16 = 2;
    pub const MAX_COLS: u16 = 1000;
    pub const MIN_ROWS: u16 = 1;
    pub const MAX_ROWS: u16 = 500;

    pub fn validated(cols: u16, rows: u16) -> Result<Self, crate::SessionError> {
        if !(Self::MIN_COLS..=Self::MAX_COLS).contains(&cols)
            || !(Self::MIN_ROWS..=Self::MAX_ROWS).contains(&rows)
        {
            return Err(crate::SessionError::InvalidSize { cols, rows });
        }
        Ok(Self { cols, rows })
    }
}

impl Default for TerminalSize {
    fn default() -> Self {
        Self { cols: 120, rows: 30 }
    }
}

/// Requested session close behavior.
#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum CloseMode {
    Graceful,
    Force,
}

/// Process exit observation.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct ExitStatus {
    pub exit_code: Option<i32>,
    pub raw_code: Option<u32>,
    pub observed_at: DateTime<Utc>,
    pub terminated_by_manager: bool,
}

/// Explicit session lifecycle state machine (Section 6.2).
#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum SessionState {
    Created,
    Validating,
    Starting,
    Running,
    Closing,
    Exited,
    Failed,
}

impl SessionState {
    pub fn can_transition_to(self, next: Self) -> bool {
        use SessionState::*;
        matches!(
            (self, next),
            (Created, Validating | Failed | Closing)
                | (Validating, Starting | Failed | Closing)
                | (Starting, Running | Failed | Closing | Exited)
                | (Running, Closing | Exited | Failed)
                | (Closing, Exited | Failed)
        )
    }

    pub fn is_terminal(self) -> bool {
        matches!(self, Self::Exited | Self::Failed)
    }
}

/// Whether process-tree termination via Windows Job Objects is active.
#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum JobCleanupCapability {
    FullJobObject,
    DegradedSingleProcess,
    NotApplicable,
}

/// Policy controlling how a session manages child processes and teardown.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct SessionPolicy {
    /// Attempt to assign the child to a Windows Job Object with KILL_ON_JOB_CLOSE.
    pub own_process_tree: bool,
    /// Maximum milliseconds to wait for output drain during close before returning.
    pub drain_timeout_ms: u64,
}

impl Default for SessionPolicy {
    fn default() -> Self {
        Self {
            own_process_tree: true,
            drain_timeout_ms: 1500,
        }
    }
}

/// Platform capability description treated as data (Section 19).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct PlatformCapabilities {
    pub platform: String,
    pub architecture: String,
    pub os_version: String,
    pub conpty_supported: bool,
    pub fresh_login_env_supported: bool,
    pub job_object_tree_cleanup: bool,
    pub wsl_discovery_supported: bool,
}

/// Known shell families.
#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq, Hash)]
#[serde(rename_all = "camelCase")]
pub enum ShellKind {
    PowerShell51,
    PowerShell7,
    Cmd,
    GitBash,
    Wsl,
    Custom,
}

impl ShellKind {
    pub fn display_label(self) -> &'static str {
        match self {
            Self::PowerShell51 => "Windows PowerShell 5.1",
            Self::PowerShell7 => "PowerShell 7",
            Self::Cmd => "Command Prompt (CMD)",
            Self::GitBash => "Git Bash",
            Self::Wsl => "WSL",
            Self::Custom => "Custom Executable",
        }
    }

    pub fn syntax_hint(self) -> &'static str {
        match self {
            Self::PowerShell51 | Self::PowerShell7 => {
                "PowerShell syntax (Get-ChildItem / dir / ls alias; Windows paths)"
            }
            Self::Cmd => "CMD syntax (dir, set, copy — does not implement Bash commands like ls -la)",
            Self::GitBash => "GNU Bash syntax on Windows (ls -la, grep, POSIX paths /c/...)",
            Self::Wsl => "Linux shell inside WSL distribution (ls -la, /mnt/c/...)",
            Self::Custom => "Direct executable launch with explicit arguments",
        }
    }
}

/// Environment base selection modes (Section 7.2).
#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq, Default)]
#[serde(rename_all = "camelCase")]
pub enum EnvironmentBaseMode {
    #[default]
    Inherit,
    Fresh,
    Minimal,
}

/// Declarative environment overlay operations (Section 7.3).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(tag = "op", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum EnvOverlayOp {
    Set { name: String, value: String },
    Remove { name: String },
    PrependPath { name: String, entry: String },
    AppendPath { name: String, entry: String },
}

/// Recovery launch modes exposed on startup failure or diagnostic retry (Section 7.5).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(tag = "kind", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum RecoveryMode {
    RetryOriginal,
    NoProfile,
    FreshEnvironment,
    MinimalEnvironment,
    StripPsModulePath,
    MinimalPath,
    AlternateProfile { profile_id: String },
}

/// How a profile specifies its executable.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(tag = "type", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum ProfileExecutable {
    Discovered { provider: String },
    Explicit { path: String },
}

/// How a profile specifies its starting directory.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(tag = "type", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum ProfileCwd {
    Home,
    Explicit { path: String },
    Wsl { distro: String, path: String },
}

impl Default for ProfileCwd {
    fn default() -> Self {
        Self::Home
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, Default)]
#[serde(rename_all = "camelCase")]
pub struct ProfileEnvironment {
    #[serde(default)]
    pub base: EnvironmentBaseMode,
    #[serde(default)]
    pub overrides: Vec<EnvOverlayOp>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct ProfileAppearance {
    #[serde(default = "default_theme_name")]
    pub theme: String,
    pub accent_color: Option<String>,
    pub font_family: Option<String>,
    pub font_size: Option<u16>,
}

fn default_theme_name() -> String {
    "midnight-slate".to_string()
}

impl Default for ProfileAppearance {
    fn default() -> Self {
        Self {
            theme: default_theme_name(),
            accent_color: None,
            font_family: None,
            font_size: None,
        }
    }
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq, Default)]
#[serde(rename_all = "camelCase")]
pub enum ClosePolicy {
    #[default]
    ConfirmIfActive,
    AlwaysConfirm,
    NeverConfirm,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq, Default)]
#[serde(rename_all = "camelCase")]
pub enum ShellIntegrationMode {
    #[default]
    Off,
    Optional,
}

/// Terminal profile definition (Section 8).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Profile {
    #[serde(default = "default_schema_version")]
    pub schema_version: u32,
    pub id: String,
    pub name: String,
    pub kind: String,
    pub shell: ShellKind,
    pub executable: ProfileExecutable,
    #[serde(default)]
    pub args: Vec<String>,
    #[serde(default)]
    pub cwd: ProfileCwd,
    #[serde(default)]
    pub environment: ProfileEnvironment,
    #[serde(default)]
    pub integration: ShellIntegrationMode,
    #[serde(default)]
    pub appearance: ProfileAppearance,
    #[serde(default)]
    pub close_policy: ClosePolicy,
    /// Discovery metadata (populated at runtime, not relied upon as authoritative config).
    #[serde(default)]
    pub discovered_path: Option<String>,
    #[serde(default)]
    pub version: Option<String>,
    #[serde(default)]
    pub available: bool,
    #[serde(default)]
    pub unavailable_reason: Option<String>,
    #[serde(default)]
    pub is_builtin: bool,
    #[serde(default)]
    pub wsl_distro: Option<String>,
    /// Preserve unknown fields across compatible schema updates (Section 13).
    #[serde(flatten)]
    pub extra: BTreeMap<String, Value>,
}

fn default_schema_version() -> u32 {
    1
}

/// Typed directory reference separating Windows and WSL namespaces (Section 9).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(tag = "kind", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum DirectoryRef {
    WindowsPath { path: String },
    WslPath { distro: String, path: String },
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum CwdSource {
    LaunchDirectory,
    Osc7,
    Osc99,
    Osc633,
    ProcessInspection,
    ProfileDefault,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum CwdConfidence {
    Confirmed,
    LastKnown,
    LaunchOnly,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct CwdState {
    pub directory: DirectoryRef,
    pub source: CwdSource,
    pub confidence: CwdConfidence,
    pub updated_at: DateTime<Utc>,
}

/// Logical layout tree for workspace persistence (Section 13).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(tag = "type", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum LayoutNode {
    Terminal {
        pane_id: String,
        profile_id: String,
        title: Option<String>,
        cwd: Option<String>,
        #[serde(default)]
        theme: Option<String>,
        #[serde(default)]
        text_color: Option<String>,
    },
    Split {
        split_id: String,
        direction: SplitDirection,
        ratio: f64,
        first: Box<LayoutNode>,
        second: Box<LayoutNode>,
    },
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum SplitDirection {
    Horizontal,
    Vertical,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct WorkspaceTab {
    pub tab_id: String,
    pub title: String,
    #[serde(default)]
    pub custom_title: bool,
    pub color: Option<String>,
    #[serde(default)]
    pub pinned: bool,
    pub layout: LayoutNode,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Workspace {
    pub id: String,
    pub name: String,
    pub default_cwd: Option<String>,
    pub default_profile_id: Option<String>,
    #[serde(default)]
    pub tabs: Vec<WorkspaceTab>,
    pub active_tab_id: Option<String>,
    pub updated_at: DateTime<Utc>,
    #[serde(flatten)]
    pub extra: BTreeMap<String, Value>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct WorkspacesDocument {
    pub schema_version: u32,
    pub active_workspace_id: Option<String>,
    pub workspaces: Vec<Workspace>,
    #[serde(flatten)]
    pub extra: BTreeMap<String, Value>,
}

impl Default for WorkspacesDocument {
    fn default() -> Self {
        Self {
            schema_version: 1,
            active_workspace_id: None,
            workspaces: Vec::new(),
            extra: BTreeMap::new(),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct ProfilesDocument {
    pub schema_version: u32,
    pub default_profile_id: Option<String>,
    pub custom_profiles: Vec<Profile>,
    pub overrides: BTreeMap<String, Value>,
    #[serde(default)]
    pub hidden_builtin_ids: Vec<String>,
    #[serde(flatten)]
    pub extra: BTreeMap<String, Value>,
}

impl Default for ProfilesDocument {
    fn default() -> Self {
        Self {
            schema_version: 1,
            default_profile_id: None,
            custom_profiles: Vec::new(),
            overrides: BTreeMap::new(),
            hidden_builtin_ids: Vec::new(),
            extra: BTreeMap::new(),
        }
    }
}

fn default_opacity() -> f32 {
    1.0
}

fn default_terminal_opacity() -> f32 {
    0.92
}

fn default_translucent_chrome() -> bool {
    true
}

fn default_backdrop_effect() -> String {
    "none".to_string()
}

fn default_shell_integration_enabled() -> bool {
    true
}

fn default_separate_terminal_history() -> bool {
    true
}

fn default_tab_sleep_timeout_minutes() -> u32 {
    15
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct SubprocessInfo {
    pub pid: u32,
    pub ppid: u32,
    pub parent_name: Option<String>,
    pub depth: u32,
    pub name: String,
    pub cmdline: String,
    pub cwd: String,
    pub stdout_path: Option<String>,
    pub stdout_is_pipe: bool,
    pub start_time_unix_sec: u64,
    pub resident_bytes: u64,
    pub cpu_time_ms: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct AppSettings {
    pub schema_version: u32,
    pub theme: String,
    pub font_family: String,
    pub font_size: u16,
    pub line_height: f32,
    pub scrollback_lines: u32,
    pub renderer_mode: String, // "auto" | "webgl" | "dom"
    pub copy_on_select: bool,
    pub confirm_multiline_paste: bool,
    pub restore_workspace_on_start: bool,
    pub show_sidebar: bool,
    pub show_shell_syntax_hints: bool,
    pub default_close_policy: ClosePolicy,
    #[serde(default = "default_opacity")]
    pub app_opacity: f32,
    #[serde(default = "default_terminal_opacity")]
    pub terminal_opacity: f32,
    #[serde(default = "default_translucent_chrome")]
    pub translucent_chrome: bool,
    #[serde(default = "default_backdrop_effect")]
    pub backdrop_effect: String, // "none" | "acrylic" | "mica" | "tabbed"
    #[serde(default = "default_shell_integration_enabled")]
    pub shell_integration_enabled: bool,
    #[serde(default = "default_separate_terminal_history")]
    pub separate_terminal_history: bool,
    #[serde(default = "default_tab_sleep_timeout_minutes")]
    pub tab_sleep_timeout_minutes: u32,
    #[serde(flatten)]
    pub extra: BTreeMap<String, Value>,
}

impl Default for AppSettings {
    fn default() -> Self {
        Self {
            schema_version: 1,
            theme: "midnight-slate".to_string(),
            font_family: "'Cascadia Code', 'JetBrains Mono', Consolas, monospace".to_string(),
            font_size: 11,
            line_height: 1.25,
            scrollback_lines: 10_000,
            renderer_mode: "auto".to_string(),
            copy_on_select: false,
            confirm_multiline_paste: true,
            restore_workspace_on_start: true,
            show_sidebar: false,
            show_shell_syntax_hints: false,
            default_close_policy: ClosePolicy::ConfirmIfActive,
            app_opacity: 1.0,
            terminal_opacity: 0.92,
            translucent_chrome: true,
            backdrop_effect: "none".to_string(),
            shell_integration_enabled: true,
            separate_terminal_history: true,
            tab_sleep_timeout_minutes: 15,
            extra: BTreeMap::new(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn session_state_transitions_are_enforced() {
        assert!(SessionState::Created.can_transition_to(SessionState::Validating));
        assert!(SessionState::Validating.can_transition_to(SessionState::Starting));
        assert!(SessionState::Starting.can_transition_to(SessionState::Running));
        assert!(SessionState::Running.can_transition_to(SessionState::Closing));
        assert!(SessionState::Closing.can_transition_to(SessionState::Exited));
        assert!(!SessionState::Exited.can_transition_to(SessionState::Running));
        assert!(!SessionState::Failed.can_transition_to(SessionState::Running));
    }

    #[test]
    fn terminal_size_validation_rejects_zero() {
        assert!(TerminalSize::validated(0, 24).is_err());
        assert!(TerminalSize::validated(80, 0).is_err());
        assert!(TerminalSize::validated(120, 30).is_ok());
    }

    #[test]
    fn workspaces_document_roundtrips_camel_case_layout_fields() {
        let json = r##"{
            "schemaVersion": 1,
            "activeWorkspaceId": "ws-1",
            "workspaces": [{
                "id": "ws-1",
                "name": "Main",
                "defaultCwd": null,
                "defaultProfileId": "local.powershell51",
                "activeTabId": "tab-1",
                "updatedAt": "2026-11-29T14:00:00Z",
                "tabs": [{
                    "tabId": "tab-1",
                    "title": "My Renamed Tab",
                    "customTitle": true,
                    "color": "#38bdf8",
                    "pinned": false,
                    "layout": {
                        "type": "split",
                        "splitId": "split-1",
                        "direction": "horizontal",
                        "ratio": 0.5,
                        "first": {
                            "type": "terminal",
                            "paneId": "pane-1",
                            "profileId": "local.powershell51",
                            "title": null,
                            "cwd": "C:\\Users\\dev",
                            "theme": "ocean"
                        },
                        "second": {
                            "type": "terminal",
                            "paneId": "pane-2",
                            "profileId": "local.cmd",
                            "title": null,
                            "cwd": null,
                            "theme": "homebrew"
                        }
                    }
                }]
            }]
        }"##;
        let doc: WorkspacesDocument = serde_json::from_str(json).expect("should parse camelCase JSON");
        assert_eq!(doc.workspaces[0].tabs[0].title, "My Renamed Tab");
        assert!(doc.workspaces[0].tabs[0].custom_title);
        let serialized = serde_json::to_string(&doc).unwrap();
        assert!(serialized.contains("\"paneId\""));
        assert!(serialized.contains("\"splitId\""));
        assert!(serialized.contains("\"customTitle\":true"));
    }
}
