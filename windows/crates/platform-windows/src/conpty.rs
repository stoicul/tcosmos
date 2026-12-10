use crate::env_win32::{query_windows_version, validate_directory_bounded};
use crate::quoting::encode_command_line_for_shell;
use crate::raii::{win32_error_info, OwnedHandle, OwnedPseudoConsole, ProcThreadAttributeList};
use chrono::Utc;
use environment::{os_str_to_utf16, serialize_utf16_env_block};
use std::ffi::c_void;
use std::io::{self, Read, Write};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use terminal_core::{
    CloseMode, ExitStatus, JobCleanupCapability, LaunchError, LaunchSpec, LaunchStage,
    NativeErrorInfo, PlatformCapabilities, PtyBackend, PtySession, SessionError, SpawnMetadata,
    SubprocessInfo, TerminalSize,
};
use windows::core::{PCWSTR, PWSTR};
use windows::Win32::Foundation::{ERROR_BROKEN_PIPE, HANDLE, STILL_ACTIVE};
use windows::Win32::Security::SECURITY_ATTRIBUTES;
use windows::Win32::Storage::FileSystem::{ReadFile, WriteFile};
use windows::Win32::System::Console::{CreatePseudoConsole, ResizePseudoConsole, COORD};
use windows::Win32::System::JobObjects::{
    AssignProcessToJobObject, CreateJobObjectW, JobObjectExtendedLimitInformation,
    SetInformationJobObject, JOBOBJECT_EXTENDED_LIMIT_INFORMATION,
    JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE,
};
use windows::Win32::System::Pipes::CreatePipe;
use windows::Win32::System::Threading::{
    CreateProcessW, GetExitCodeProcess, ResumeThread, TerminateProcess, WaitForSingleObject,
    CREATE_SUSPENDED, CREATE_UNICODE_ENVIRONMENT, EXTENDED_STARTUPINFO_PRESENT, INFINITE,
    PROCESS_INFORMATION, PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE, STARTF_USESTDHANDLES,
    STARTUPINFOEXW,
};

/// Native Win32 ConPTY backend (Section 6.1).
/// Launches selected shells directly with explicit `lpApplicationName`, UTF-16 environment blocks,
/// non-inheritable host pipes, and optional Job Object tree cleanup.
#[derive(Debug, Default, Clone)]
pub struct WindowsPtyBackend;

impl WindowsPtyBackend {
    pub fn new() -> Self {
        Self
    }
}

impl PtyBackend for WindowsPtyBackend {
    fn capabilities(&self) -> PlatformCapabilities {
        PlatformCapabilities {
            platform: "windows".to_string(),
            architecture: std::env::consts::ARCH.to_string(),
            os_version: query_windows_version(),
            conpty_supported: true,
            fresh_login_env_supported: true,
            job_object_tree_cleanup: true,
            wsl_discovery_supported: true,
        }
    }

    fn spawn(&self, spec: LaunchSpec) -> Result<Box<dyn PtySession>, LaunchError> {
        // 1. Validate executable, CWD, and dimensions.
        if !spec.executable.is_absolute() {
            return Err(LaunchError::InvalidConfig {
                stage: LaunchStage::ExecutableResolution,
                message: format!(
                    "Executable path must be absolute: {}",
                    spec.executable.display()
                ),
            });
        }
        if !spec.executable.is_file() {
            return Err(LaunchError::ExecutableNotFound {
                path: spec.executable.to_string_lossy().into_owned(),
            });
        }
        TerminalSize::validated(spec.size.cols, spec.size.rows).map_err(|e| {
            LaunchError::InvalidConfig {
                stage: LaunchStage::Validation,
                message: e.to_string(),
            }
        })?;
        validate_directory_bounded(&spec.host_cwd, Duration::from_secs(3)).map_err(|reason| {
            LaunchError::InvalidWorkingDirectory {
                path: spec.host_cwd.to_string_lossy().into_owned(),
                reason,
            }
        })?;

        // 2. Create two synchronous communication pipes with non-inheritable host handles.
        let sa = SECURITY_ATTRIBUTES {
            nLength: std::mem::size_of::<SECURITY_ATTRIBUTES>() as u32,
            lpSecurityDescriptor: std::ptr::null_mut(),
            bInheritHandle: false.into(),
        };

        let mut pty_in_read_raw = HANDLE::default();
        let mut host_in_write_raw = HANDLE::default();
        unsafe {
            CreatePipe(&mut pty_in_read_raw, &mut host_in_write_raw, Some(&sa), 0).map_err(|e| {
                LaunchError::Native {
                    stage: LaunchStage::PtyCreation,
                    operation: "CreatePipe(input)".into(),
                    message: e.message(),
                    info: win32_error_info("CreatePipe(input)", &e),
                }
            })?;
        }
        let pty_in_read = OwnedHandle::new(pty_in_read_raw).ok_or_else(|| LaunchError::Native {
            stage: LaunchStage::PtyCreation,
            operation: "CreatePipe(input)".into(),
            message: "Invalid input read pipe handle".into(),
            info: NativeErrorInfo::new("CreatePipe(input)", "Invalid handle"),
        })?;
        let host_in_write =
            OwnedHandle::new(host_in_write_raw).ok_or_else(|| LaunchError::Native {
                stage: LaunchStage::PtyCreation,
                operation: "CreatePipe(input)".into(),
                message: "Invalid input write pipe handle".into(),
                info: NativeErrorInfo::new("CreatePipe(input)", "Invalid handle"),
            })?;

        let mut host_out_read_raw = HANDLE::default();
        let mut pty_out_write_raw = HANDLE::default();
        unsafe {
            CreatePipe(&mut host_out_read_raw, &mut pty_out_write_raw, Some(&sa), 0).map_err(
                |e| LaunchError::Native {
                    stage: LaunchStage::PtyCreation,
                    operation: "CreatePipe(output)".into(),
                    message: e.message(),
                    info: win32_error_info("CreatePipe(output)", &e),
                },
            )?;
        }
        let host_out_read =
            OwnedHandle::new(host_out_read_raw).ok_or_else(|| LaunchError::Native {
                stage: LaunchStage::PtyCreation,
                operation: "CreatePipe(output)".into(),
                message: "Invalid output read pipe handle".into(),
                info: NativeErrorInfo::new("CreatePipe(output)", "Invalid handle"),
            })?;
        let pty_out_write =
            OwnedHandle::new(pty_out_write_raw).ok_or_else(|| LaunchError::Native {
                stage: LaunchStage::PtyCreation,
                operation: "CreatePipe(output)".into(),
                message: "Invalid output write pipe handle".into(),
                info: NativeErrorInfo::new("CreatePipe(output)", "Invalid handle"),
            })?;

        // 3. Call CreatePseudoConsole with validated dimensions (no experimental flags).
        let coord = COORD {
            X: spec.size.cols as i16,
            Y: spec.size.rows as i16,
        };
        let hpcon = unsafe {
            CreatePseudoConsole(coord, pty_in_read.raw(), pty_out_write.raw(), 0).map_err(|e| {
                LaunchError::Native {
                    stage: LaunchStage::PtyCreation,
                    operation: "CreatePseudoConsole".into(),
                    message: e.message(),
                    info: win32_error_info("CreatePseudoConsole", &e),
                }
            })?
        };
        let owned_hpcon = OwnedPseudoConsole::new(hpcon);

        // 4. Create STARTUPINFOEXW and associate HPCON via PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE.
        let mut attr_list = ProcThreadAttributeList::new(1).map_err(|info| LaunchError::Native {
            stage: LaunchStage::ProcessSpawn,
            operation: info.operation.clone(),
            message: info.message.clone(),
            info,
        })?;

        // Note: For PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE, Win32 expects the HPCON value directly as lpValue.
        let hpcon_ptr = owned_hpcon.raw().unwrap().0 as *const c_void;
        unsafe {
            attr_list
                .update_attribute(
                    PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE as usize,
                    hpcon_ptr,
                    std::mem::size_of::<windows::Win32::System::Console::HPCON>(),
                )
                .map_err(|info| LaunchError::Native {
                    stage: LaunchStage::ProcessSpawn,
                    operation: info.operation.clone(),
                    message: info.message.clone(),
                    info,
                })?;
        }

        let mut startup_info = STARTUPINFOEXW::default();
        startup_info.StartupInfo.cb = std::mem::size_of::<STARTUPINFOEXW>() as u32;
        // Prevent inheriting the host process's redirected stdin/stdout/stderr pipes (e.g. under CI/cargo test),
        // ensuring the child attaches its standard handles to the Pseudoconsole (HPCON) instead.
        startup_info.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
        startup_info.StartupInfo.hStdInput = HANDLE::default();
        startup_info.StartupInfo.hStdOutput = HANDLE::default();
        startup_info.StartupInfo.hStdError = HANDLE::default();
        startup_info.lpAttributeList = attr_list.as_ptr();

        // 5. Prepare explicit lpApplicationName, mutable lpCommandLine, UTF-16 env block, and CWD.
        let mut app_name = os_str_to_utf16(spec.executable.as_os_str());
        app_name.push(0);

        let mut cmd_line =
            encode_command_line_for_shell(spec.shell_kind, &spec.executable, &spec.arguments);

        let mut cwd_wide = os_str_to_utf16(spec.host_cwd.as_os_str());
        cwd_wide.push(0);

        let env_block = serialize_utf16_env_block(&spec.environment_pairs);

        let use_job = spec.session_policy.own_process_tree;
        let mut creation_flags = EXTENDED_STARTUPINFO_PRESENT | CREATE_UNICODE_ENVIRONMENT;
        if use_job {
            creation_flags |= CREATE_SUSPENDED;
        }

        let mut proc_info = PROCESS_INFORMATION::default();
        unsafe {
            CreateProcessW(
                PCWSTR(app_name.as_ptr()),
                PWSTR(cmd_line.as_mut_ptr()),
                None,
                None,
                false, // bInheritHandles = FALSE (Section 6.1: no unrelated inherited handles)
                creation_flags,
                Some(env_block.as_ptr() as *const c_void),
                PCWSTR(cwd_wide.as_ptr()),
                &startup_info.StartupInfo,
                &mut proc_info,
            )
            .map_err(|e| LaunchError::Native {
                stage: LaunchStage::ProcessSpawn,
                operation: "CreateProcessW".into(),
                message: e.message(),
                info: win32_error_info("CreateProcessW", &e)
                    .with_context("executable", spec.executable.to_string_lossy().into_owned()),
            })?;
        }

        // Immediately wrap process and thread handles under RAII so any error below cleans up!
        let process_handle =
            OwnedHandle::new(proc_info.hProcess).ok_or_else(|| LaunchError::Native {
                stage: LaunchStage::ProcessSpawn,
                operation: "CreateProcessW".into(),
                message: "CreateProcessW succeeded without valid process handle".into(),
                info: NativeErrorInfo::new("CreateProcessW", "Invalid process handle"),
            })?;
        let thread_handle =
            OwnedHandle::new(proc_info.hThread).ok_or_else(|| LaunchError::Native {
                stage: LaunchStage::ProcessSpawn,
                operation: "CreateProcessW".into(),
                message: "CreateProcessW succeeded without valid thread handle".into(),
                info: NativeErrorInfo::new("CreateProcessW", "Invalid thread handle"),
            })?;

        // 6. Close child-facing pipe ends in the host now that ConPTY & child are created.
        drop(pty_in_read);
        drop(pty_out_write);
        drop(attr_list);

        // 7. Assign optional Job Object before resuming suspended child (Section 6.2).
        let mut warnings = Vec::new();
        let mut job_handle: Option<OwnedHandle> = None;
        let job_cleanup = if use_job {
            match create_kill_on_close_job(&process_handle) {
                Ok(job) => {
                    job_handle = Some(job);
                    JobCleanupCapability::FullJobObject
                }
                Err(reason) => {
                    warnings.push(format!(
                        "Job Object process-tree cleanup degraded: {reason}"
                    ));
                    JobCleanupCapability::DegradedSingleProcess
                }
            }
        } else {
            JobCleanupCapability::NotApplicable
        };

        if use_job {
            let prev_suspend = unsafe { ResumeThread(thread_handle.raw()) };
            if prev_suspend == u32::MAX {
                let err = windows::core::Error::from_win32();
                unsafe {
                    let _ = TerminateProcess(process_handle.raw(), 1);
                }
                return Err(LaunchError::Native {
                    stage: LaunchStage::ProcessSpawn,
                    operation: "ResumeThread".into(),
                    message: err.message(),
                    info: win32_error_info("ResumeThread", &err),
                });
            }
        }
        // Primary thread handle is no longer needed.
        drop(thread_handle);

        let metadata = SpawnMetadata {
            pid: proc_info.dwProcessId,
            started_at: Utc::now(),
            job_cleanup,
            warnings,
        };

        Ok(Box::new(WindowsPtySession {
            metadata,
            process_handle: Arc::new(process_handle),
            state: Mutex::new(PtySessionState {
                hpcon: Some(owned_hpcon),
                job: job_handle,
                closed: false,
                terminated_by_manager: false,
            }),
            reader: Mutex::new(Some(host_out_read)),
            writer: Mutex::new(Some(host_in_write)),
        }))
    }
}

fn create_kill_on_close_job(process: &OwnedHandle) -> Result<OwnedHandle, String> {
    let raw_job = unsafe { CreateJobObjectW(None, PCWSTR::null()) }
        .map_err(|e| format!("CreateJobObjectW failed: {}", e.message()))?;
    let job = OwnedHandle::new(raw_job)
        .ok_or_else(|| "CreateJobObjectW returned invalid handle".to_string())?;

    let mut limit_info = JOBOBJECT_EXTENDED_LIMIT_INFORMATION::default();
    limit_info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;

    unsafe {
        SetInformationJobObject(
            job.raw(),
            JobObjectExtendedLimitInformation,
            &limit_info as *const _ as *const c_void,
            std::mem::size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32,
        )
        .map_err(|e| format!("SetInformationJobObject failed: {}", e.message()))?;

        AssignProcessToJobObject(job.raw(), process.raw())
            .map_err(|e| format!("AssignProcessToJobObject failed: {}", e.message()))?;
    }
    Ok(job)
}

struct PtySessionState {
    hpcon: Option<OwnedPseudoConsole>,
    job: Option<OwnedHandle>,
    closed: bool,
    terminated_by_manager: bool,
}

pub struct WindowsPtySession {
    metadata: SpawnMetadata,
    process_handle: Arc<OwnedHandle>,
    state: Mutex<PtySessionState>,
    reader: Mutex<Option<OwnedHandle>>,
    writer: Mutex<Option<OwnedHandle>>,
}

impl PtySession for WindowsPtySession {
    fn metadata(&self) -> SpawnMetadata {
        self.metadata.clone()
    }

    fn query_cwd(&self) -> Option<String> {
        if self.state.lock().map(|g| g.closed).unwrap_or(true) {
            return None;
        }
        crate::query_process_cwd(self.metadata.pid)
    }

    fn query_subprocesses(&self) -> Vec<SubprocessInfo> {
        if self.state.lock().map(|g| g.closed).unwrap_or(true) {
            return Vec::new();
        }
        crate::query_process_subprocesses(self.metadata.pid)
    }

    fn terminate_subprocess(&self, target_pid: u32) -> Result<(), SessionError> {
        if self.state.lock().map(|g| g.closed).unwrap_or(true) {
            return Err(SessionError::SessionEnded(format!(
                "pid {}",
                self.metadata.pid
            )));
        }
        crate::terminate_subprocess_pid(self.metadata.pid, target_pid).map_err(|msg| {
            SessionError::Native {
                operation: "terminate_subprocess".into(),
                message: msg,
                info: None,
            }
        })
    }

    fn take_reader(&self) -> Result<Box<dyn Read + Send>, SessionError> {
        let handle = self
            .reader
            .lock()
            .map_err(|_| SessionError::Native {
                operation: "take_reader".into(),
                message: "reader mutex poisoned".into(),
                info: None,
            })?
            .take()
            .ok_or(SessionError::HandleAlreadyTaken)?;
        Ok(Box::new(PipeReader { handle }))
    }

    fn take_writer(&self) -> Result<Box<dyn Write + Send>, SessionError> {
        let handle = self
            .writer
            .lock()
            .map_err(|_| SessionError::Native {
                operation: "take_writer".into(),
                message: "writer mutex poisoned".into(),
                info: None,
            })?
            .take()
            .ok_or(SessionError::HandleAlreadyTaken)?;
        Ok(Box::new(PipeWriter { handle }))
    }

    fn resize(&self, size: TerminalSize) -> Result<(), SessionError> {
        let valid = TerminalSize::validated(size.cols, size.rows)?;
        let guard = self.state.lock().map_err(|_| SessionError::Native {
            operation: "ResizePseudoConsole".into(),
            message: "session state lock poisoned".into(),
            info: None,
        })?;
        if guard.closed {
            return Err(SessionError::SessionEnded(format!(
                "pid {}",
                self.metadata.pid
            )));
        }
        let Some(hpcon) = guard.hpcon.as_ref().and_then(OwnedPseudoConsole::raw) else {
            return Err(SessionError::SessionEnded(format!(
                "pid {}",
                self.metadata.pid
            )));
        };
        let coord = COORD {
            X: valid.cols as i16,
            Y: valid.rows as i16,
        };
        unsafe {
            ResizePseudoConsole(hpcon, coord).map_err(|e| SessionError::Native {
                operation: "ResizePseudoConsole".into(),
                message: e.message(),
                info: Some(win32_error_info("ResizePseudoConsole", &e)),
            })
        }
    }

    fn wait_for_exit(&self) -> Result<ExitStatus, SessionError> {
        // Observe exit directly via process handle (never a PID polling loop; Section 6.1).
        let wait_res = unsafe { WaitForSingleObject(self.process_handle.raw(), INFINITE) };
        if wait_res.0 == u32::MAX {
            let err = windows::core::Error::from_win32();
            return Err(SessionError::Native {
                operation: "WaitForSingleObject".into(),
                message: err.message(),
                info: Some(win32_error_info("WaitForSingleObject", &err)),
            });
        }

        let mut raw_code: u32 = STILL_ACTIVE.0 as u32;
        unsafe {
            GetExitCodeProcess(self.process_handle.raw(), &mut raw_code).map_err(|e| {
                SessionError::Native {
                    operation: "GetExitCodeProcess".into(),
                    message: e.message(),
                    info: Some(win32_error_info("GetExitCodeProcess", &e)),
                }
            })?;
        }

        let terminated_by_manager = self
            .state
            .lock()
            .map(|g| g.terminated_by_manager)
            .unwrap_or(false);

        Ok(ExitStatus {
            exit_code: Some(raw_code as i32),
            raw_code: Some(raw_code),
            observed_at: Utc::now(),
            terminated_by_manager,
        })
    }

    fn close(&self, mode: CloseMode) -> Result<(), SessionError> {
        // Take HPCON and job handles out of the mutex BEFORE calling blocking Win32 close APIs
        // so we never hold a lock across ClosePseudoConsole (Section 6.1).
        let (hpcon_opt, job_opt) = {
            let mut guard = self.state.lock().map_err(|_| SessionError::Native {
                operation: "close".into(),
                message: "session state lock poisoned".into(),
                info: None,
            })?;
            if guard.closed && mode == CloseMode::Graceful {
                return Ok(());
            }
            guard.closed = true;
            if mode == CloseMode::Force {
                guard.terminated_by_manager = true;
            }
            (guard.hpcon.take(), guard.job.take())
        };

        // If writer was never taken, drop it now to signal EOF to child input.
        if let Ok(mut w) = self.writer.lock() {
            let _ = w.take();
        }

        // For Force close, terminate the process (and drop Job Object with KILL_ON_JOB_CLOSE)
        // before closing the pseudoconsole so a wedged process cannot block teardown.
        if mode == CloseMode::Force {
            drop(job_opt);
            unsafe {
                let _ = TerminateProcess(self.process_handle.raw(), 1);
            }
            // Close HPCON on a background thread with bounded wait so a full output pipe
            // when no reader is draining cannot deadlock the caller.
            if let Some(mut hpcon) = hpcon_opt {
                let (tx, rx) = std::sync::mpsc::channel();
                std::thread::spawn(move || {
                    hpcon.close_now();
                    let _ = tx.send(());
                });
                let _ = rx.recv_timeout(Duration::from_millis(800));
            }
            return Ok(());
        }

        // Graceful teardown: close pseudoconsole (sends CTRL_CLOSE_EVENT to attached console apps),
        // then drop job object once process exits or after bounded grace period.
        if let Some(mut hpcon) = hpcon_opt {
            let (tx, rx) = std::sync::mpsc::channel();
            std::thread::spawn(move || {
                hpcon.close_now();
                let _ = tx.send(());
            });
            let _ = rx.recv_timeout(Duration::from_millis(1200));
        }

        // Wait briefly for child to exit gracefully before dropping job object.
        let _ = unsafe { WaitForSingleObject(self.process_handle.raw(), 500) };
        drop(job_opt);

        Ok(())
    }
}

struct PipeReader {
    handle: OwnedHandle,
}

impl Read for PipeReader {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        if buf.is_empty() {
            return Ok(0);
        }
        let mut bytes_read: u32 = 0;
        let res = unsafe { ReadFile(self.handle.raw(), Some(buf), Some(&mut bytes_read), None) };
        match res {
            Ok(()) => Ok(bytes_read as usize),
            Err(e) => {
                let win_code = (e.code().0 as u32) & 0xFFFF;
                if win_code == ERROR_BROKEN_PIPE.0 {
                    // Normal EOF when PTY closes the write end.
                    Ok(0)
                } else {
                    Err(io::Error::from_raw_os_error(win_code as i32))
                }
            }
        }
    }
}

struct PipeWriter {
    handle: OwnedHandle,
}

impl Write for PipeWriter {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        if buf.is_empty() {
            return Ok(0);
        }
        let mut bytes_written: u32 = 0;
        let res = unsafe { WriteFile(self.handle.raw(), Some(buf), Some(&mut bytes_written), None) };
        match res {
            Ok(()) => Ok(bytes_written as usize),
            Err(e) => {
                let win_code = (e.code().0 as u32) & 0xFFFF;
                Err(io::Error::from_raw_os_error(win_code as i32))
            }
        }
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}
