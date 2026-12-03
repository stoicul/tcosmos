use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, VecDeque};
use std::sync::{Arc, Mutex};
use terminal_core::{
    EnvironmentBaseMode, LaunchStage, NativeErrorInfo, PlatformCapabilities, RecoveryMode,
    ShellKind,
};

/// Structured diagnostic event categories from Section 15.
#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
pub enum EventCategory {
    #[serde(rename = "app.start")]
    AppStart,
    #[serde(rename = "shell.discovery")]
    ShellDiscovery,
    #[serde(rename = "environment.snapshot")]
    EnvironmentSnapshot,
    #[serde(rename = "launch.plan")]
    LaunchPlan,
    #[serde(rename = "pty.create")]
    PtyCreate,
    #[serde(rename = "process.spawn")]
    ProcessSpawn,
    #[serde(rename = "session.running")]
    SessionRunning,
    #[serde(rename = "process.exit")]
    ProcessExit,
    #[serde(rename = "pty.drain")]
    PtyDrain,
    #[serde(rename = "session.close")]
    SessionClose,
    #[serde(rename = "integration.warning")]
    IntegrationWarning,
    #[serde(rename = "renderer.backpressure")]
    RendererBackpressure,
    #[serde(rename = "settings.migration")]
    SettingsMigration,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum EventLevel {
    Info,
    Warn,
    Error,
}

/// Bounded structured event record (never contains raw environment values or command transcripts).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct DiagnosticEvent {
    pub id: String,
    pub timestamp: DateTime<Utc>,
    pub category: EventCategory,
    pub level: EventLevel,
    pub session_id: Option<String>,
    pub stage: Option<LaunchStage>,
    pub shell: Option<ShellKind>,
    pub elapsed_ms: Option<u64>,
    pub native_code: Option<u32>,
    pub message: String,
    #[serde(default)]
    pub fields: BTreeMap<String, String>,
}

/// Structured report presented in the Launch Failure & Recovery panel (Section 7.6).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct LaunchFailureReport {
    pub session_id: String,
    pub profile_id: String,
    pub profile_name: String,
    pub shell: ShellKind,
    pub executable: String,
    pub cwd: String,
    pub env_mode: EnvironmentBaseMode,
    pub stage: LaunchStage,
    pub stage_summary: String,
    pub exit_code: Option<i32>,
    /// Captured startup output (shown locally to the user; omitted from redacted exports by default).
    pub startup_output: String,
    pub environment_findings: Vec<String>,
    pub native_error: Option<NativeErrorInfo>,
    pub suggested_recoveries: Vec<RecoverySuggestion>,
    pub occurred_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct RecoverySuggestion {
    pub label: String,
    pub description: String,
    pub mode: RecoveryMode,
}

/// Snapshot of system health exposed by `terminal-probe doctor` and the UI Doctor page (Section 15).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct DoctorReport {
    pub app_name: String,
    pub app_version: String,
    pub generated_at: DateTime<Utc>,
    pub redacted: bool,
    pub capabilities: PlatformCapabilities,
    pub discovered_profiles: Vec<DoctorProfileStatus>,
    pub recent_failures: Vec<RedactedFailureSummary>,
    pub recent_events: Vec<DiagnosticEvent>,
    pub notes: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct DoctorProfileStatus {
    pub id: String,
    pub name: String,
    pub shell: ShellKind,
    pub available: bool,
    pub executable: Option<String>,
    pub version: Option<String>,
    pub unavailable_reason: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct RedactedFailureSummary {
    pub session_id: String,
    pub profile_id: String,
    pub shell: ShellKind,
    pub stage: LaunchStage,
    pub exit_code: Option<i32>,
    pub findings_count: usize,
    pub native_code: Option<u32>,
    pub occurred_at: DateTime<Utc>,
}

/// Thread-safe bounded diagnostic event & failure recorder.
#[derive(Clone)]
pub struct DiagnosticRecorder {
    inner: Arc<Mutex<RecorderInner>>,
}

struct RecorderInner {
    max_events: usize,
    max_failures: usize,
    events: VecDeque<DiagnosticEvent>,
    failures: VecDeque<LaunchFailureReport>,
}

impl Default for DiagnosticRecorder {
    fn default() -> Self {
        Self::new(500, 50)
    }
}

impl DiagnosticRecorder {
    pub fn new(max_events: usize, max_failures: usize) -> Self {
        Self {
            inner: Arc::new(Mutex::new(RecorderInner {
                max_events: max_events.max(16),
                max_failures: max_failures.max(4),
                events: VecDeque::new(),
                failures: VecDeque::new(),
            })),
        }
    }

    #[allow(clippy::too_many_arguments)]
    pub fn record(
        &self,
        category: EventCategory,
        level: EventLevel,
        session_id: Option<String>,
        stage: Option<LaunchStage>,
        shell: Option<ShellKind>,
        elapsed_ms: Option<u64>,
        native_code: Option<u32>,
        message: impl Into<String>,
        fields: BTreeMap<String, String>,
    ) {
        let event = DiagnosticEvent {
            id: uuid::Uuid::new_v4().to_string(),
            timestamp: Utc::now(),
            category,
            level,
            session_id,
            stage,
            shell,
            elapsed_ms,
            native_code,
            message: message.into(),
            fields,
        };
        if let Ok(mut guard) = self.inner.lock() {
            if guard.events.len() >= guard.max_events {
                guard.events.pop_front();
            }
            guard.events.push_back(event);
        }
    }

    pub fn record_failure(&self, failure: LaunchFailureReport) {
        if let Ok(mut guard) = self.inner.lock() {
            if guard.failures.len() >= guard.max_failures {
                guard.failures.pop_front();
            }
            guard.failures.push_back(failure);
        }
    }

    pub fn recent_events(&self, limit: usize) -> Vec<DiagnosticEvent> {
        let guard = match self.inner.lock() {
            Ok(g) => g,
            Err(_) => return Vec::new(),
        };
        guard
            .events
            .iter()
            .rev()
            .take(limit)
            .cloned()
            .collect::<Vec<_>>()
            .into_iter()
            .rev()
            .collect()
    }

    pub fn recent_failures(&self, limit: usize) -> Vec<LaunchFailureReport> {
        let guard = match self.inner.lock() {
            Ok(g) => g,
            Err(_) => return Vec::new(),
        };
        guard
            .failures
            .iter()
            .rev()
            .take(limit)
            .cloned()
            .collect()
    }
}

/// Sensitive environment variable name patterns (Section 14 & 15).
const SENSITIVE_NAME_PATTERNS: &[&str] = &[
    "SECRET",
    "TOKEN",
    "PASSWORD",
    "PASSWD",
    "API_KEY",
    "APIKEY",
    "PRIVATE_KEY",
    "AUTH",
    "CREDENTIAL",
    "COOKIE",
    "SESSION_KEY",
    "ACCESS_KEY",
    "CLIENT_SECRET",
    "CONNECTION_STRING",
    "BEARER",
    "SSH_AUTH",
    "GH_TOKEN",
    "GITHUB_TOKEN",
    "NPM_TOKEN",
    "AWS_SECRET",
    "AZURE_CLIENT_SECRET",
];

pub fn is_sensitive_env_name(name: &str) -> bool {
    let upper = name.to_ascii_uppercase();
    SENSITIVE_NAME_PATTERNS
        .iter()
        .any(|pat| upper.contains(pat))
}

/// Redact user home directory prefixes from paths for support exports.
pub fn redact_path(path: &str, home_dir: Option<&str>) -> String {
    if let Some(home) = home_dir {
        if !home.is_empty() {
            let path_lower = path.to_ascii_lowercase();
            let home_lower = home.to_ascii_lowercase();
            if path_lower.starts_with(&home_lower) {
                let suffix = &path[home.len()..];
                return format!("<USER_HOME>{suffix}");
            }
        }
    }
    path.to_string()
}

/// Redact a LaunchFailureReport for safe clipboard copy / support export.
/// Note: startup_output is excluded by default unless explicitly opted in.
pub fn format_redacted_failure_report(
    report: &LaunchFailureReport,
    home_dir: Option<&str>,
    include_startup_output: bool,
) -> String {
    let mut out = String::new();
    out.push_str("tCosmos Launch Diagnostic Report (Redacted)\n");
    out.push_str("===========================================\n");
    out.push_str(&format!("Timestamp: {}\n", report.occurred_at.to_rfc3339()));
    out.push_str(&format!("Profile: {} ({})\n", report.profile_name, report.profile_id));
    out.push_str(&format!("Shell: {}\n", report.shell.display_label()));
    out.push_str(&format!(
        "Executable: {}\n",
        redact_path(&report.executable, home_dir)
    ));
    out.push_str(&format!(
        "Working Directory: {}\n",
        redact_path(&report.cwd, home_dir)
    ));
    out.push_str(&format!("Environment Mode: {:?}\n", report.env_mode));
    out.push_str(&format!("Stage: {:?} — {}\n", report.stage, report.stage_summary));
    if let Some(code) = report.exit_code {
        out.push_str(&format!("Exit Code: {code}\n"));
    }
    if let Some(native) = &report.native_error {
        out.push_str(&format!(
            "Native Operation: {} (os_code={:?}, hresult={:?})\n",
            native.operation, native.os_code, native.hresult
        ));
        out.push_str(&format!("Native Message: {}\n", native.message));
    }
    if !report.environment_findings.is_empty() {
        out.push_str("\nEnvironment Findings (measured, values redacted):\n");
        for f in &report.environment_findings {
            out.push_str(&format!("  - {}\n", redact_path(f, home_dir)));
        }
    }
    if include_startup_output && !report.startup_output.trim().is_empty() {
        out.push_str("\nStartup Output (user-approved inclusion):\n");
        out.push_str(&report.startup_output);
        if !report.startup_output.ends_with('\n') {
            out.push('\n');
        }
    } else if !report.startup_output.trim().is_empty() {
        out.push_str(&format!(
            "\nStartup Output: <omitted by default; {} bytes captured locally>\n",
            report.startup_output.len()
        ));
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn redacts_home_directory_case_insensitively() {
        let res = redact_path(
            r"C:\Users\Alice\Projects\repo",
            Some(r"c:\users\alice"),
        );
        assert_eq!(res, r"<USER_HOME>\Projects\repo");
    }

    #[test]
    fn detects_sensitive_env_names() {
        assert!(is_sensitive_env_name("GITHUB_TOKEN"));
        assert!(is_sensitive_env_name("my_db_password"));
        assert!(is_sensitive_env_name("OPENAI_API_KEY"));
        assert!(!is_sensitive_env_name("PATH"));
        assert!(!is_sensitive_env_name("PSModulePath"));
    }

    #[test]
    fn failure_report_omits_startup_output_by_default() {
        let report = LaunchFailureReport {
            session_id: "s1".into(),
            profile_id: "local.powershell51".into(),
            profile_name: "Windows PowerShell 5.1".into(),
            shell: ShellKind::PowerShell51,
            executable: r"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe".into(),
            cwd: r"C:\Users\Alice\dev".into(),
            env_mode: EnvironmentBaseMode::Inherit,
            stage: LaunchStage::StartupExit,
            stage_summary: "Process started; shell exited during startup".into(),
            exit_code: Some(1),
            startup_output: "SECRET_VALUE=supersecret".into(),
            environment_findings: vec!["PATH has 95 entries".into()],
            native_error: None,
            suggested_recoveries: vec![],
            occurred_at: Utc::now(),
        };
        let redacted = format_redacted_failure_report(&report, Some(r"C:\Users\Alice"), false);
        assert!(!redacted.contains("supersecret"));
        assert!(redacted.contains("<USER_HOME>\\dev"));
        assert!(redacted.contains("omitted by default"));
    }
}
