use serde::{Deserialize, Serialize};
use thiserror::Error;

/// Structured native OS error metadata (never contains raw environment values or secrets).
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct NativeErrorInfo {
    pub operation: String,
    pub os_code: Option<u32>,
    pub hresult: Option<i32>,
    pub message: String,
    pub context: Vec<(String, String)>,
}

impl NativeErrorInfo {
    pub fn new(operation: impl Into<String>, message: impl Into<String>) -> Self {
        Self {
            operation: operation.into(),
            os_code: None,
            hresult: None,
            message: message.into(),
            context: Vec::new(),
        }
    }

    pub fn with_os_code(mut self, code: u32) -> Self {
        self.os_code = Some(code);
        self
    }

    pub fn with_hresult(mut self, hr: i32) -> Self {
        self.hresult = Some(hr);
        self
    }

    pub fn with_context(mut self, key: impl Into<String>, value: impl Into<String>) -> Self {
        self.context.push((key.into(), value.into()));
        self
    }
}

/// Lifecycle stage at which a failure occurred.
#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum LaunchStage {
    Validation,
    ExecutableResolution,
    WorkingDirectoryValidation,
    EnvironmentPreparation,
    PtyCreation,
    ProcessSpawn,
    StartupExit,
    RuntimeIo,
    Teardown,
}

#[derive(Debug, Error)]
pub enum LaunchError {
    #[error("invalid launch configuration ({stage:?}): {message}")]
    InvalidConfig {
        stage: LaunchStage,
        message: String,
    },

    #[error("executable not found: {path}")]
    ExecutableNotFound { path: String },

    #[error("working directory unavailable: {path} ({reason})")]
    InvalidWorkingDirectory { path: String, reason: String },

    #[error("environment error: {message}")]
    EnvironmentError {
        message: String,
        native: Option<NativeErrorInfo>,
    },

    #[error("unsupported platform capability: {reason}")]
    UnsupportedPlatform { reason: String },

    #[error("native failure during {stage:?} ({operation}): {message}")]
    Native {
        stage: LaunchStage,
        operation: String,
        message: String,
        info: NativeErrorInfo,
    },
}

impl LaunchError {
    pub fn stage(&self) -> LaunchStage {
        match self {
            Self::InvalidConfig { stage, .. } => *stage,
            Self::ExecutableNotFound { .. } => LaunchStage::ExecutableResolution,
            Self::InvalidWorkingDirectory { .. } => LaunchStage::WorkingDirectoryValidation,
            Self::EnvironmentError { .. } => LaunchStage::EnvironmentPreparation,
            Self::UnsupportedPlatform { .. } => LaunchStage::PtyCreation,
            Self::Native { stage, .. } => *stage,
        }
    }

    pub fn native_info(&self) -> Option<&NativeErrorInfo> {
        match self {
            Self::EnvironmentError { native, .. } => native.as_ref(),
            Self::Native { info, .. } => Some(info),
            _ => None,
        }
    }
}

#[derive(Debug, Error)]
pub enum SessionError {
    #[error("session not found: {0}")]
    NotFound(String),

    #[error("unauthorized window access to session {0}")]
    Unauthorized(String),

    #[error("session already closed or ended: {0}")]
    SessionEnded(String),

    #[error("invalid terminal dimensions: {cols}x{rows}")]
    InvalidSize { cols: u16, rows: u16 },

    #[error("payload exceeds maximum size ({size} > {limit} bytes)")]
    PayloadTooLarge { size: usize, limit: usize },

    #[error("reader or writer already taken")]
    HandleAlreadyTaken,

    #[error("invalid state transition from {from:?} to {to:?}")]
    InvalidTransition {
        from: crate::SessionState,
        to: crate::SessionState,
    },

    #[error("native session error in {operation}: {message}")]
    Native {
        operation: String,
        message: String,
        info: Option<NativeErrorInfo>,
    },

    #[error("launch failed: {0}")]
    Launch(#[from] LaunchError),

    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),
}
