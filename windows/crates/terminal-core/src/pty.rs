use crate::{
    CloseMode, ExitStatus, JobCleanupCapability, LaunchError, PlatformCapabilities, SessionError,
    SessionPolicy, ShellKind, SubprocessInfo, TerminalSize,
};
use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use std::ffi::OsString;
use std::io::{Read, Write};
use std::path::PathBuf;

/// Raw environment key/value pair preserved as platform-native OsString until launch.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NativeEnvPair {
    pub name: OsString,
    pub value: OsString,
}

/// Immutable, validated launch specification passed to a Platform PTY backend (Section 12).
#[derive(Debug, Clone)]
pub struct LaunchSpec {
    pub executable: PathBuf,
    pub arguments: Vec<OsString>,
    pub host_cwd: PathBuf,
    pub environment_pairs: Vec<NativeEnvPair>,
    pub size: TerminalSize,
    pub session_policy: SessionPolicy,
    pub shell_kind: ShellKind,
}

/// Metadata recorded immediately after a process spawns inside a PTY.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct SpawnMetadata {
    pub pid: u32,
    pub started_at: DateTime<Utc>,
    pub job_cleanup: JobCleanupCapability,
    pub warnings: Vec<String>,
}

/// Platform-neutral PTY backend contract (Section 12).
pub trait PtyBackend: Send + Sync {
    fn capabilities(&self) -> PlatformCapabilities;
    fn spawn(&self, spec: LaunchSpec) -> Result<Box<dyn PtySession>, LaunchError>;
}

/// Platform-neutral live PTY session contract (Section 12).
/// Blocking methods (`read`, `write`, `wait_for_exit`, `close`) are called only from managed workers.
pub trait PtySession: Send + Sync {
    fn metadata(&self) -> SpawnMetadata;
    fn take_reader(&self) -> Result<Box<dyn Read + Send>, SessionError>;
    fn take_writer(&self) -> Result<Box<dyn Write + Send>, SessionError>;
    fn resize(&self, size: TerminalSize) -> Result<(), SessionError>;
    fn wait_for_exit(&self) -> Result<ExitStatus, SessionError>;
    fn close(&self, mode: CloseMode) -> Result<(), SessionError>;

    /// Best-effort live working directory query via OS process inspection (fallback when shell doesn't emit OSC).
    fn query_cwd(&self) -> Option<String> {
        None
    }

    /// Best-effort inspection of nested descendant subprocesses (`depth >= 2`) under this PTY's shell.
    fn query_subprocesses(&self) -> Vec<SubprocessInfo> {
        Vec::new()
    }

    /// Best-effort termination of a nested descendant subprocess (`depth >= 2`) under this PTY's shell.
    fn terminate_subprocess(&self, _target_pid: u32) -> Result<(), SessionError> {
        Err(SessionError::Native {
            operation: "terminate_subprocess".into(),
            message: "Subprocess termination is not supported by this PTY backend".into(),
            info: None,
        })
    }
}
