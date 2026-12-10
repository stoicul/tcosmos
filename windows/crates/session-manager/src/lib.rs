use chrono::{DateTime, Utc};
use diagnostics::{
    DiagnosticRecorder, EventCategory, EventLevel, LaunchFailureReport,
};
use environment::EnvironmentDiagnosticReport;
use launch_planner::{build_launch_plan, LaunchRequest};
use serde::{Deserialize, Serialize};
use shell_adapters::{build_recovery_suggestions, OscMetadataEvent, OscMetadataParser};
use std::collections::{BTreeMap, HashMap};
use std::io::{Read, Seek, SeekFrom, Write};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, SyncSender};
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant};
use terminal_core::{
    CloseMode, CwdConfidence, CwdSource, CwdState, DirectoryRef, EnvironmentBaseMode, ExitStatus,
    JobCleanupCapability, LaunchError, LaunchStage, Profile, PtyBackend, PtySession, SessionError,
    SessionState, ShellKind, SubprocessInfo, TerminalSize,
};

/// Bounded output pipeline tuning constants (Section 6.3).
pub const OUTPUT_HIGH_WATER_BYTES: usize = 1024 * 1024; // 1 MiB
pub const OUTPUT_LOW_WATER_BYTES: usize = 256 * 1024; // 256 KiB
pub const OUTPUT_CHUNK_BYTES: usize = 32 * 1024; // 32 KiB per IPC chunk (within 16–64 KiB)
pub const MAX_INPUT_PAYLOAD_BYTES: usize = 256 * 1024; // 256 KiB max single input write
const STARTUP_FAILURE_WINDOW_SECS: u64 = 4;
const STARTUP_PREFIX_CAP_BYTES: usize = 16 * 1024;

/// Core -> UI / consumer events emitted by `SessionManager` (Section 12).
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "event", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum SessionEvent {
    State {
        session_id: String,
        state: SessionState,
        timestamp: DateTime<Utc>,
    },
    Output {
        session_id: String,
        /// Monotonically increasing byte offset at the END of this chunk (used for processed-byte ACKs).
        end_offset: u64,
        data: Vec<u8>,
    },
    ProcessExited {
        session_id: String,
        status: ExitStatus,
    },
    OutputClosed {
        session_id: String,
        total_bytes: u64,
        drain_complete: bool,
    },
    Error {
        session_id: String,
        stage: LaunchStage,
        message: String,
    },
    Metadata {
        session_id: String,
        metadata: OscMetadataEvent,
    },
    LaunchFailure {
        session_id: String,
        report: LaunchFailureReport,
    },
}

/// Summary returned immediately upon `create_session`.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CreatedSessionInfo {
    pub session_id: String,
    pub profile_id: String,
    pub profile_name: String,
    pub shell: ShellKind,
    pub executable: String,
    pub pid: u32,
    pub state: SessionState,
    pub env_mode: EnvironmentBaseMode,
    pub cwd: CwdState,
    pub job_cleanup: JobCleanupCapability,
    pub warnings: Vec<String>,
}

/// Sink callback receiving ordered session events for a subscribed session.
pub type EventCallback = Arc<dyn Fn(SessionEvent) + Send + Sync + 'static>;

/// Backpressure gate tracking unacknowledged output bytes per session (Section 6.3).
struct BackpressureGate {
    inner: Mutex<BackpressureState>,
    cv: Condvar,
}

struct BackpressureState {
    emitted_bytes: u64,
    acked_bytes: u64,
    cancelled: bool,
    backpressure_active: bool,
}

impl BackpressureGate {
    fn new() -> Self {
        Self {
            inner: Mutex::new(BackpressureState {
                emitted_bytes: 0,
                acked_bytes: 0,
                cancelled: false,
                backpressure_active: false,
            }),
            cv: Condvar::new(),
        }
    }

    /// Reserve `len` bytes to emit; blocks if in-flight unacked bytes exceed high-water mark
    /// until ACKs bring in-flight below low-water mark or session is cancelled.
    /// Returns `(end_offset, entered_backpressure)`.
    fn before_emit(&self, len: usize) -> Option<(u64, bool)> {
        let mut guard = self.inner.lock().ok()?;
        let mut entered = false;

        while !guard.cancelled {
            let in_flight = guard.emitted_bytes.saturating_sub(guard.acked_bytes) as usize;
            if in_flight < OUTPUT_HIGH_WATER_BYTES {
                break;
            }
            if !guard.backpressure_active {
                guard.backpressure_active = true;
                entered = true;
            }
            // Wait in bounded slices so cancellation is always observed promptly.
            let (g, _) = self
                .cv
                .wait_timeout(guard, Duration::from_millis(250))
                .ok()?;
            guard = g;
        }

        if guard.cancelled {
            return None;
        }
        guard.emitted_bytes = guard.emitted_bytes.saturating_add(len as u64);
        Some((guard.emitted_bytes, entered))
    }

    fn ack(&self, processed_offset: u64) {
        if let Ok(mut guard) = self.inner.lock() {
            if processed_offset > guard.acked_bytes {
                guard.acked_bytes = processed_offset.min(guard.emitted_bytes);
            }
            let in_flight = guard.emitted_bytes.saturating_sub(guard.acked_bytes) as usize;
            if in_flight <= OUTPUT_LOW_WATER_BYTES {
                guard.backpressure_active = false;
                self.cv.notify_all();
            }
        }
    }

    fn cancel(&self) {
        if let Ok(mut guard) = self.inner.lock() {
            guard.cancelled = true;
            self.cv.notify_all();
        }
    }

    fn total_emitted(&self) -> u64 {
        self.inner.lock().map(|g| g.emitted_bytes).unwrap_or(0)
    }
}

struct ManagedSession {
    owner_window: String,
    profile_id: String,
    profile_name: String,
    shell: ShellKind,
    pty: Arc<dyn PtySession>,
    state: Arc<Mutex<SessionState>>,
    input_tx: Mutex<Option<SyncSender<Vec<u8>>>>,
    backpressure: Arc<BackpressureGate>,
    closing_flag: Arc<AtomicBool>,
}

/// Session manager owning PTY lifetimes, bounded I/O workers, backpressure, and per-window authorization.
pub struct SessionManager {
    backend: Arc<dyn PtyBackend>,
    diagnostics: DiagnosticRecorder,
    sessions: Mutex<HashMap<String, Arc<ManagedSession>>>,
}

impl SessionManager {
    pub fn new(backend: Arc<dyn PtyBackend>, diagnostics: DiagnosticRecorder) -> Self {
        Self {
            backend,
            diagnostics,
            sessions: Mutex::new(HashMap::new()),
        }
    }

    pub fn capabilities(&self) -> terminal_core::PlatformCapabilities {
        self.backend.capabilities()
    }

    pub fn diagnostics(&self) -> &DiagnosticRecorder {
        &self.diagnostics
    }

    /// Validate, plan, spawn, and wire bounded I/O workers for a new session.
    /// If launch fails, records a structured `LaunchFailureReport` and returns `Err`.
    pub fn create_session(
        &self,
        owner_window: String,
        req: LaunchRequest,
        all_profiles: Vec<Profile>,
        event_cb: EventCallback,
    ) -> Result<CreatedSessionInfo, LaunchFailureReport> {
        let session_id = uuid::Uuid::new_v4().to_string();
        let started_instant = Instant::now();

        event_cb(SessionEvent::State {
            session_id: session_id.clone(),
            state: SessionState::Validating,
            timestamp: Utc::now(),
        });

        let plan = match build_launch_plan(&req) {
            Ok(p) => p,
            Err(err) => {
                let report = self.build_and_record_launch_failure(
                    &session_id,
                    &req,
                    &all_profiles,
                    err.stage(),
                    err.to_string(),
                    None,
                    String::new(),
                    None,
                    err.native_info().cloned(),
                );
                event_cb(SessionEvent::State {
                    session_id: session_id.clone(),
                    state: SessionState::Failed,
                    timestamp: Utc::now(),
                });
                event_cb(SessionEvent::LaunchFailure {
                    session_id,
                    report: report.clone(),
                });
                return Err(report);
            }
        };

        self.diagnostics.record(
            EventCategory::LaunchPlan,
            EventLevel::Info,
            Some(session_id.clone()),
            Some(LaunchStage::ProcessSpawn),
            Some(req.profile.shell),
            Some(started_instant.elapsed().as_millis() as u64),
            None,
            format!(
                "Prepared launch plan for '{}' (env={:?}, vars={}, block={} UTF-16 units)",
                req.profile.name,
                plan.effective_env_mode,
                plan.env_diagnostics.variable_count,
                plan.env_diagnostics.total_utf16_block_units
            ),
            BTreeMap::new(),
        );

        event_cb(SessionEvent::State {
            session_id: session_id.clone(),
            state: SessionState::Starting,
            timestamp: Utc::now(),
        });

        let pty_box = match self.backend.spawn(plan.spec.clone()) {
            Ok(p) => p,
            Err(err) => {
                let report = self.build_and_record_launch_failure(
                    &session_id,
                    &req,
                    &all_profiles,
                    err.stage(),
                    err.to_string(),
                    None,
                    String::new(),
                    Some(&plan.env_diagnostics),
                    err.native_info().cloned(),
                );
                event_cb(SessionEvent::State {
                    session_id: session_id.clone(),
                    state: SessionState::Failed,
                    timestamp: Utc::now(),
                });
                event_cb(SessionEvent::LaunchFailure {
                    session_id,
                    report: report.clone(),
                });
                return Err(report);
            }
        };

        let spawn_meta = pty_box.metadata();
        let pty: Arc<dyn PtySession> = Arc::from(pty_box);

        let reader = match pty.take_reader() {
            Ok(r) => r,
            Err(e) => {
                let _ = pty.close(CloseMode::Force);
                let report = self.build_and_record_launch_failure(
                    &session_id,
                    &req,
                    &all_profiles,
                    LaunchStage::PtyCreation,
                    e.to_string(),
                    None,
                    String::new(),
                    Some(&plan.env_diagnostics),
                    None,
                );
                return Err(report);
            }
        };
        let writer = match pty.take_writer() {
            Ok(w) => w,
            Err(e) => {
                let _ = pty.close(CloseMode::Force);
                let report = self.build_and_record_launch_failure(
                    &session_id,
                    &req,
                    &all_profiles,
                    LaunchStage::PtyCreation,
                    e.to_string(),
                    None,
                    String::new(),
                    Some(&plan.env_diagnostics),
                    None,
                );
                return Err(report);
            }
        };

        let state = Arc::new(Mutex::new(SessionState::Running));
        let backpressure = Arc::new(BackpressureGate::new());
        let closing_flag = Arc::new(AtomicBool::new(false));
        let startup_prefix = Arc::new(Mutex::new(Vec::<u8>::new()));

        // Bounded input writer channel (keeps input serialized and responsive even when output is backpressured).
        let (input_tx, input_rx) = mpsc::sync_channel::<Vec<u8>>(256);

        let managed = Arc::new(ManagedSession {
            owner_window,
            profile_id: req.profile.id.clone(),
            profile_name: req.profile.name.clone(),
            shell: req.profile.shell,
            pty: Arc::clone(&pty),
            state: Arc::clone(&state),
            input_tx: Mutex::new(Some(input_tx)),
            backpressure: Arc::clone(&backpressure),
            closing_flag: Arc::clone(&closing_flag),
        });

        if let Ok(mut map) = self.sessions.lock() {
            map.insert(session_id.clone(), Arc::clone(&managed));
        }

        event_cb(SessionEvent::State {
            session_id: session_id.clone(),
            state: SessionState::Running,
            timestamp: Utc::now(),
        });

        self.diagnostics.record(
            EventCategory::SessionRunning,
            EventLevel::Info,
            Some(session_id.clone()),
            Some(LaunchStage::ProcessSpawn),
            Some(req.profile.shell),
            Some(started_instant.elapsed().as_millis() as u64),
            None,
            format!("Session started (pid={}, job={:?})", spawn_meta.pid, spawn_meta.job_cleanup),
            BTreeMap::new(),
        );

        // Spawn dedicated blocking input writer worker (Section 6.1).
        let writer_sid = session_id.clone();
        std::thread::Builder::new()
            .name(format!("pty-in-{}", &writer_sid[..8]))
            .spawn(move || {
                run_input_worker(writer, input_rx);
            })
            .ok();

        // Spawn dedicated blocking output reader worker with ACK backpressure (Section 6.1 & 6.3).
        let reader_sid = session_id.clone();
        let reader_cb = Arc::clone(&event_cb);
        let reader_bp = Arc::clone(&backpressure);
        let reader_diag = self.diagnostics.clone();
        let reader_prefix = Arc::clone(&startup_prefix);
        let reader_started = Instant::now();
        std::thread::Builder::new()
            .name(format!("pty-out-{}", &reader_sid[..8]))
            .spawn(move || {
                run_output_worker(
                    reader_sid,
                    reader,
                    reader_bp,
                    reader_cb,
                    reader_diag,
                    reader_prefix,
                    reader_started,
                );
            })
            .ok();

        // Spawn dedicated process exit watcher (WaitForSingleObject, zero PID polling; Section 6.1).
        let exit_sid = session_id.clone();
        let exit_pty = Arc::clone(&pty);
        let exit_state = Arc::clone(&state);
        let exit_cb = Arc::clone(&event_cb);
        let exit_diag = self.diagnostics.clone();
        let exit_closing = Arc::clone(&closing_flag);
        let exit_prefix = Arc::clone(&startup_prefix);
        let exit_env_diag = plan.env_diagnostics.clone();
        let exit_req = req.clone();
        let exit_all_profiles = all_profiles;
        let exit_exe = plan.spec.executable.to_string_lossy().into_owned();
        let exit_cwd = plan.resolved_cwd_display.clone();
        let exit_env_mode = plan.effective_env_mode;
        let exit_started = Instant::now();

        std::thread::Builder::new()
            .name(format!("pty-wait-{}", &exit_sid[..8]))
            .spawn(move || {
                match exit_pty.wait_for_exit() {
                    Ok(status) => {
                        let elapsed = exit_started.elapsed();
                        if let Ok(mut st) = exit_state.lock() {
                            if !st.is_terminal() {
                                *st = SessionState::Exited;
                            }
                        }
                        exit_cb(SessionEvent::ProcessExited {
                            session_id: exit_sid.clone(),
                            status: status.clone(),
                        });
                        exit_cb(SessionEvent::State {
                            session_id: exit_sid.clone(),
                            state: SessionState::Exited,
                            timestamp: Utc::now(),
                        });

                        exit_diag.record(
                            EventCategory::ProcessExit,
                            EventLevel::Info,
                            Some(exit_sid.clone()),
                            None,
                            Some(exit_req.profile.shell),
                            Some(elapsed.as_millis() as u64),
                            status.raw_code,
                            format!(
                                "Process exited (code={:?}, manager_terminated={})",
                                status.exit_code, status.terminated_by_manager
                            ),
                            BTreeMap::new(),
                        );

                        // Detect unexpected startup failure (quick non-zero exit not caused by user close; Section 7.6).
                        let user_closed = exit_closing.load(Ordering::SeqCst) || status.terminated_by_manager;
                        let non_zero = status.exit_code.map(|c| c != 0).unwrap_or(false);
                        if !user_closed && non_zero && elapsed < Duration::from_secs(STARTUP_FAILURE_WINDOW_SECS) {
                            // Allow brief drain so startup error text reaches startup_prefix.
                            std::thread::sleep(Duration::from_millis(120));
                            let raw_prefix = exit_prefix
                                .lock()
                                .map(|b| String::from_utf8_lossy(&b).into_owned())
                                .unwrap_or_default();
                            let clean_output = strip_ansi_simple(&raw_prefix);
                            let report = LaunchFailureReport {
                                session_id: exit_sid.clone(),
                                profile_id: exit_req.profile.id.clone(),
                                profile_name: exit_req.profile.name.clone(),
                                shell: exit_req.profile.shell,
                                executable: exit_exe,
                                cwd: exit_cwd,
                                env_mode: exit_env_mode,
                                stage: LaunchStage::StartupExit,
                                stage_summary: format!(
                                    "Process started; shell exited during startup after {} ms",
                                    elapsed.as_millis()
                                ),
                                exit_code: status.exit_code,
                                startup_output: clean_output,
                                environment_findings: summarize_env_findings(&exit_env_diag),
                                native_error: None,
                                suggested_recoveries: build_recovery_suggestions(
                                    &exit_req.profile,
                                    &exit_all_profiles,
                                ),
                                occurred_at: Utc::now(),
                            };
                            exit_diag.record_failure(report.clone());
                            exit_cb(SessionEvent::LaunchFailure {
                                session_id: exit_sid.clone(),
                                report,
                            });
                        }

                        // Ensure PTY pseudoconsole handle closes once child exits so output pipe hits EOF cleanly.
                        let _ = exit_pty.close(CloseMode::Graceful);
                    }
                    Err(e) => {
                        exit_cb(SessionEvent::Error {
                            session_id: exit_sid,
                            stage: LaunchStage::RuntimeIo,
                            message: e.to_string(),
                        });
                    }
                }
            })
            .ok();

        let mut all_warnings = plan.warnings;
        all_warnings.extend(spawn_meta.warnings);

        let cwd_state = CwdState {
            directory: DirectoryRef::WindowsPath {
                path: plan.resolved_cwd_display,
            },
            source: CwdSource::LaunchDirectory,
            confidence: CwdConfidence::LaunchOnly,
            updated_at: Utc::now(),
        };

        Ok(CreatedSessionInfo {
            session_id,
            profile_id: req.profile.id,
            profile_name: req.profile.name,
            shell: req.profile.shell,
            executable: plan.spec.executable.to_string_lossy().into_owned(),
            pid: spawn_meta.pid,
            state: SessionState::Running,
            env_mode: plan.effective_env_mode,
            cwd: cwd_state,
            job_cleanup: spawn_meta.job_cleanup,
            warnings: all_warnings,
        })
    }

    /// Write bounded keyboard/paste bytes to an authorized session.
    pub fn write_input(
        &self,
        owner_window: &str,
        session_id: &str,
        data: Vec<u8>,
    ) -> Result<(), SessionError> {
        if data.len() > MAX_INPUT_PAYLOAD_BYTES {
            return Err(SessionError::PayloadTooLarge {
                size: data.len(),
                limit: MAX_INPUT_PAYLOAD_BYTES,
            });
        }
        let session = self.get_authorized_session(owner_window, session_id)?;
        if session
            .state
            .lock()
            .map(|s| s.is_terminal())
            .unwrap_or(true)
        {
            return Err(SessionError::SessionEnded(session_id.to_string()));
        }
        let tx = session
            .input_tx
            .lock()
            .ok()
            .and_then(|g| g.clone())
            .ok_or_else(|| SessionError::SessionEnded(session_id.to_string()))?;
        tx.send(data)
            .map_err(|_| SessionError::SessionEnded(session_id.to_string()))
    }

    /// Resize a live authorized session's PTY dimensions.
    pub fn resize(
        &self,
        owner_window: &str,
        session_id: &str,
        size: TerminalSize,
    ) -> Result<(), SessionError> {
        let valid = TerminalSize::validated(size.cols, size.rows)?;
        let session = self.get_authorized_session(owner_window, session_id)?;
        if session
            .state
            .lock()
            .map(|s| s.is_terminal())
            .unwrap_or(true)
        {
            return Err(SessionError::SessionEnded(session_id.to_string()));
        }
        session.pty.resize(valid)
    }

    /// Acknowledge processed output byte offset from xterm.js callback (Section 6.3).
    pub fn ack_output(
        &self,
        owner_window: &str,
        session_id: &str,
        processed_offset: u64,
    ) -> Result<(), SessionError> {
        let session = self.get_authorized_session(owner_window, session_id)?;
        session.backpressure.ack(processed_offset);
        Ok(())
    }

    /// Close a session gracefully or forcefully and release resources.
    pub fn close_session(
        &self,
        owner_window: &str,
        session_id: &str,
        mode: CloseMode,
    ) -> Result<(), SessionError> {
        let session = self.get_authorized_session(owner_window, session_id)?;
        self.close_managed_session(session_id, &session, mode);
        if let Ok(mut map) = self.sessions.lock() {
            map.remove(session_id);
        }
        Ok(())
    }

    /// Snapshot live working directories for all running sessions owned by a window
    /// via OS process inspection (Win32 PEB fallback for shells that do not emit OSC 7/9;9).
    pub fn snapshot_window_cwds(&self, owner_window: &str) -> HashMap<String, CwdState> {
        let active: Vec<(String, Arc<ManagedSession>)> = {
            let map = match self.sessions.lock() {
                Ok(m) => m,
                Err(_) => return HashMap::new(),
            };
            map.iter()
                .filter(|(_, s)| {
                    s.owner_window == owner_window
                        && !s.state.lock().map(|st| st.is_terminal()).unwrap_or(true)
                })
                .map(|(id, s)| (id.clone(), Arc::clone(s)))
                .collect()
        };

        let mut out = HashMap::new();
        for (id, session) in active {
            // WSL processes host a Linux shell inside a VM; Windows PEB CWD of wsl.exe isn't the Linux CWD.
            if session.shell == ShellKind::Wsl {
                continue;
            }
            if let Some(path) = session.pty.query_cwd() {
                out.insert(
                    id,
                    CwdState {
                        directory: DirectoryRef::WindowsPath { path },
                        source: CwdSource::ProcessInspection,
                        confidence: CwdConfidence::Confirmed,
                        updated_at: Utc::now(),
                    },
                );
            }
        }
        out
    }

    /// Snapshot active nested subprocesses (`depth >= 2`) for all running sessions owned by a window.
    pub fn snapshot_window_subprocesses(
        &self,
        owner_window: &str,
    ) -> HashMap<String, Vec<SubprocessInfo>> {
        let active: Vec<(String, Arc<ManagedSession>)> = {
            let map = match self.sessions.lock() {
                Ok(m) => m,
                Err(_) => return HashMap::new(),
            };
            map.iter()
                .filter(|(_, s)| {
                    s.owner_window == owner_window
                        && !s.state.lock().map(|st| st.is_terminal()).unwrap_or(true)
                })
                .map(|(id, s)| (id.clone(), Arc::clone(s)))
                .collect()
        };

        let mut out = HashMap::new();
        for (id, session) in active {
            if session.shell == ShellKind::Wsl {
                continue;
            }
            out.insert(id, session.pty.query_subprocesses());
        }
        out
    }

    /// Read the tail of a redirected stdout file for an active subprocess of an authorized session.
    pub fn read_subprocess_output_tail(
        &self,
        owner_window: &str,
        session_id: &str,
        target_pid: u32,
    ) -> Result<Option<String>, SessionError> {
        let session = self.get_authorized_session(owner_window, session_id)?;
        let subs = session.pty.query_subprocesses();
        let Some(sub) = subs.into_iter().find(|s| s.pid == target_pid) else {
            return Ok(None);
        };
        let Some(path) = sub.stdout_path else {
            return Ok(None);
        };
        let Ok(mut file) = std::fs::File::open(&path) else {
            return Ok(Some(String::new()));
        };
        let len = file.metadata().map(|m| m.len()).unwrap_or(0);
        if len == 0 {
            return Ok(Some(String::new()));
        }
        let max_bytes: u64 = 16 * 1024;
        let start = len.saturating_sub(max_bytes);
        let _ = file.seek(SeekFrom::Start(start));
        let mut buf = Vec::new();
        let _ = file.read_to_end(&mut buf);
        let mut text = strip_ansi_simple(&String::from_utf8_lossy(&buf));
        if start > 0 {
            if let Some(idx) = text.find('\n') {
                text = text[idx + 1..].to_string();
            }
        }
        Ok(Some(text.trim_end().to_string()))
    }

    /// Terminate an active subprocess (`depth >= 2`) belonging to an authorized session.
    pub fn terminate_subprocess(
        &self,
        owner_window: &str,
        session_id: &str,
        target_pid: u32,
    ) -> Result<(), SessionError> {
        let session = self.get_authorized_session(owner_window, session_id)?;
        let shell_pid = session.pty.metadata().pid;
        #[cfg(windows)]
        {
            platform_windows::terminate_subprocess_pid(shell_pid, target_pid).map_err(|msg| {
                SessionError::Native {
                    operation: "terminate_subprocess".into(),
                    message: msg,
                    info: None,
                }
            })
        }
        #[cfg(not(windows))]
        {
            let _ = (shell_pid, target_pid);
            Err(SessionError::Native {
                operation: "terminate_subprocess".into(),
                message: "Subprocess termination is only supported on Windows".into(),
                info: None,
            })
        }
    }

    /// Close all sessions owned by a window (e.g. on window destruction or app shutdown).
    pub fn close_window_sessions(&self, owner_window: &str, mode: CloseMode) {
        let to_close: Vec<(String, Arc<ManagedSession>)> = {
            let mut map = match self.sessions.lock() {
                Ok(m) => m,
                Err(_) => return,
            };
            let ids: Vec<String> = map
                .iter()
                .filter(|(_, s)| s.owner_window == owner_window)
                .map(|(id, _)| id.clone())
                .collect();
            ids.into_iter()
                .filter_map(|id| map.remove(&id).map(|s| (id, s)))
                .collect()
        };
        for (id, session) in to_close {
            self.close_managed_session(&id, &session, mode);
        }
    }

    /// Close every session across all windows on application shutdown.
    pub fn close_all_sessions(&self, mode: CloseMode) {
        let to_close: Vec<(String, Arc<ManagedSession>)> = {
            let mut map = match self.sessions.lock() {
                Ok(m) => m,
                Err(_) => return,
            };
            map.drain().collect()
        };
        for (id, session) in to_close {
            self.close_managed_session(&id, &session, mode);
        }
    }

    pub fn active_session_count(&self) -> usize {
        self.sessions.lock().map(|m| m.len()).unwrap_or(0)
    }

    fn close_managed_session(
        &self,
        session_id: &str,
        session: &Arc<ManagedSession>,
        mode: CloseMode,
    ) {
        session.closing_flag.store(true, Ordering::SeqCst);
        if let Ok(mut st) = session.state.lock() {
            if !st.is_terminal() {
                *st = SessionState::Closing;
            }
        }
        // Unblock any waiting output reader immediately.
        session.backpressure.cancel();
        // Drop input sender so input worker terminates cleanly.
        if let Ok(mut tx) = session.input_tx.lock() {
            let _ = tx.take();
        }
        let _ = session.pty.close(mode);
        self.diagnostics.record(
            EventCategory::SessionClose,
            EventLevel::Info,
            Some(session_id.to_string()),
            Some(LaunchStage::Teardown),
            Some(session.shell),
            None,
            None,
            format!(
                "Closed session '{}' ({}) with mode {:?}",
                session.profile_name, session.profile_id, mode
            ),
            BTreeMap::new(),
        );
    }

    fn get_authorized_session(
        &self,
        owner_window: &str,
        session_id: &str,
    ) -> Result<Arc<ManagedSession>, SessionError> {
        let guard = self.sessions.lock().map_err(|_| SessionError::Native {
            operation: "sessions.lock".into(),
            message: "sessions map lock poisoned".into(),
            info: None,
        })?;
        let session = guard
            .get(session_id)
            .cloned()
            .ok_or_else(|| SessionError::NotFound(session_id.to_string()))?;
        if session.owner_window != owner_window {
            return Err(SessionError::Unauthorized(session_id.to_string()));
        }
        Ok(session)
    }

    #[allow(clippy::too_many_arguments)]
    fn build_and_record_launch_failure(
        &self,
        session_id: &str,
        req: &LaunchRequest,
        all_profiles: &[Profile],
        stage: LaunchStage,
        summary: String,
        exit_code: Option<i32>,
        startup_output: String,
        env_diag: Option<&EnvironmentDiagnosticReport>,
        native_error: Option<terminal_core::NativeErrorInfo>,
    ) -> LaunchFailureReport {
        let exe = req
            .profile
            .discovered_path
            .clone()
            .unwrap_or_else(|| match &req.profile.executable {
                terminal_core::ProfileExecutable::Explicit { path } => path.clone(),
                terminal_core::ProfileExecutable::Discovered { provider } => provider.clone(),
            });
        let cwd = req
            .override_cwd
            .clone()
            .unwrap_or_else(|| format!("{:?}", req.profile.cwd));
        let findings = env_diag.map(summarize_env_findings).unwrap_or_default();

        let report = LaunchFailureReport {
            session_id: session_id.to_string(),
            profile_id: req.profile.id.clone(),
            profile_name: req.profile.name.clone(),
            shell: req.profile.shell,
            executable: exe,
            cwd,
            env_mode: req
                .override_env_mode
                .unwrap_or(req.profile.environment.base),
            stage,
            stage_summary: summary.clone(),
            exit_code,
            startup_output,
            environment_findings: findings,
            native_error: native_error.clone(),
            suggested_recoveries: build_recovery_suggestions(&req.profile, all_profiles),
            occurred_at: Utc::now(),
        };

        self.diagnostics.record(
            EventCategory::ProcessSpawn,
            EventLevel::Error,
            Some(session_id.to_string()),
            Some(stage),
            Some(req.profile.shell),
            None,
            native_error.and_then(|n| n.os_code),
            summary,
            BTreeMap::new(),
        );
        self.diagnostics.record_failure(report.clone());
        report
    }
}

fn run_input_worker(mut writer: Box<dyn Write + Send>, rx: mpsc::Receiver<Vec<u8>>) {
    while let Ok(chunk) = rx.recv() {
        if writer.write_all(&chunk).is_err() {
            break;
        }
        let _ = writer.flush();
    }
}

fn run_output_worker(
    session_id: String,
    mut reader: Box<dyn Read + Send>,
    backpressure: Arc<BackpressureGate>,
    event_cb: EventCallback,
    diagnostics: DiagnosticRecorder,
    startup_prefix: Arc<Mutex<Vec<u8>>>,
    started_at: Instant,
) {
    let mut buf = vec![0u8; OUTPUT_CHUNK_BYTES];
    let mut osc_parser = OscMetadataParser::new();
    let mut drain_complete = true;

    loop {
        match reader.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => {
                let slice = &buf[..n];

                // Capture bounded startup prefix during the first few seconds for failure diagnostics.
                if started_at.elapsed() < Duration::from_secs(STARTUP_FAILURE_WINDOW_SECS + 1) {
                    if let Ok(mut prefix) = startup_prefix.lock() {
                        let remaining = STARTUP_PREFIX_CAP_BYTES.saturating_sub(prefix.len());
                        if remaining > 0 {
                            prefix.extend_from_slice(&slice[..n.min(remaining)]);
                        }
                    }
                }

                // Extract advisory OSC 7 / OSC 133 metadata without modifying the raw VT stream.
                for meta in osc_parser.feed(slice) {
                    event_cb(SessionEvent::Metadata {
                        session_id: session_id.clone(),
                        metadata: meta,
                    });
                }

                // Apply bounded high/low-water backpressure (Section 6.3).
                match backpressure.before_emit(n) {
                    Some((end_offset, entered_bp)) => {
                        if entered_bp {
                            diagnostics.record(
                                EventCategory::RendererBackpressure,
                                EventLevel::Warn,
                                Some(session_id.clone()),
                                None,
                                None,
                                None,
                                None,
                                "Output pipeline reached 1 MiB high-water mark; applying backpressure",
                                BTreeMap::new(),
                            );
                        }
                        event_cb(SessionEvent::Output {
                            session_id: session_id.clone(),
                            end_offset,
                            data: slice.to_vec(),
                        });
                    }
                    None => {
                        drain_complete = false;
                        break;
                    }
                }
            }
            Err(_) => {
                drain_complete = false;
                break;
            }
        }
    }

    let total_bytes = backpressure.total_emitted();
    event_cb(SessionEvent::OutputClosed {
        session_id: session_id.clone(),
        total_bytes,
        drain_complete,
    });
    diagnostics.record(
        EventCategory::PtyDrain,
        EventLevel::Info,
        Some(session_id),
        Some(LaunchStage::Teardown),
        None,
        None,
        None,
        format!("Output stream closed (total_bytes={total_bytes}, drain_complete={drain_complete})"),
        BTreeMap::new(),
    );
}

fn summarize_env_findings(diag: &EnvironmentDiagnosticReport) -> Vec<String> {
    let mut findings = Vec::new();
    findings.push(format!(
        "Environment block: {} variables, {} total UTF-16 code units",
        diag.variable_count, diag.total_utf16_block_units
    ));
    if let Some(ref max_name) = diag.max_variable_name {
        findings.push(format!(
            "Largest variable: '{}' ({} UTF-16 code units)",
            max_name, diag.max_variable_value_utf16_len
        ));
    }
    if diag.path_diagnostics.present {
        findings.push(format!(
            "PATH: {} entries ({} UTF-16 units, {} duplicate candidates)",
            diag.path_diagnostics.entry_count,
            diag.path_diagnostics.total_utf16_len,
            diag.path_diagnostics.duplicate_candidate_count
        ));
    }
    if diag.ps_module_path_diagnostics.present {
        findings.push(format!(
            "PSModulePath: {} entries ({} UTF-16 units)",
            diag.ps_module_path_diagnostics.entry_count,
            diag.ps_module_path_diagnostics.total_utf16_len
        ));
    }
    findings.extend(diag.warnings.iter().take(6).cloned());
    findings
}

/// Remove ANSI CSI/OSC sequences from startup error preview text for clean diagnostics display.
fn strip_ansi_simple(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut chars = input.chars().peekable();
    while let Some(c) = chars.next() {
        if c == '\x1b' {
            match chars.peek() {
                Some('[') => {
                    chars.next();
                    for ch in chars.by_ref() {
                        if ('@'..='~').contains(&ch) {
                            break;
                        }
                    }
                }
                Some(']') => {
                    chars.next();
                    while let Some(ch) = chars.next() {
                        if ch == '\x07' {
                            break;
                        }
                        if ch == '\x1b' && chars.peek() == Some(&'\\') {
                            chars.next();
                            break;
                        }
                    }
                }
                _ => {}
            }
        } else if c != '\r' {
            out.push(c);
        }
    }
    out.trim().to_string()
}

/// Convenience helper for CLI / test callers when a LaunchError needs formatting.
pub fn describe_launch_error(err: &LaunchError) -> String {
    err.to_string()
}
