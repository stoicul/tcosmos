#![cfg(windows)]

use diagnostics::DiagnosticRecorder;
use launch_planner::LaunchRequest;
use platform_windows::WindowsPtyBackend;
use session_manager::{SessionEvent, SessionManager};
use shell_adapters::resolve_all_profiles;
use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use terminal_core::{
    CloseMode, ClosePolicy, EnvOverlayOp, EnvironmentBaseMode, Profile, ProfileAppearance,
    ProfileCwd, ProfileEnvironment, ProfileExecutable, ProfilesDocument, PtyBackend, RecoveryMode,
    SessionPolicy, ShellIntegrationMode, ShellKind, TerminalSize,
};

fn probe_exe_path() -> PathBuf {
    PathBuf::from(env!("CARGO_BIN_EXE_terminal-probe"))
}

fn custom_profile(exe: PathBuf, args: Vec<String>, shell: ShellKind) -> Profile {
    Profile {
        schema_version: 1,
        id: "test.custom".into(),
        name: "Test Custom Fixture".into(),
        kind: "local".into(),
        shell,
        executable: ProfileExecutable::Explicit {
            path: exe.to_string_lossy().into_owned(),
        },
        args,
        cwd: ProfileCwd::Home,
        environment: ProfileEnvironment::default(),
        integration: ShellIntegrationMode::Off,
        appearance: ProfileAppearance::default(),
        close_policy: ClosePolicy::NeverConfirm,
        discovered_path: Some(exe.to_string_lossy().into_owned()),
        version: None,
        available: true,
        unavailable_reason: None,
        is_builtin: false,
        wsl_distro: None,
        extra: BTreeMap::new(),
    }
}

fn run_session_to_completion(
    manager: &Arc<SessionManager>,
    req: LaunchRequest,
    input_after_ms: Option<(u64, Vec<u8>)>,
    timeout: Duration,
) -> (Vec<u8>, Option<i32>, bool) {
    let output = Arc::new(Mutex::new(Vec::<u8>::new()));
    let exit_code = Arc::new(Mutex::new(None::<i32>));
    let output_closed = Arc::new(Mutex::new(false));
    let has_failure_report = Arc::new(Mutex::new(false));

    let out_c = Arc::clone(&output);
    let exit_c = Arc::clone(&exit_code);
    let closed_c = Arc::clone(&output_closed);
    let fail_c = Arc::clone(&has_failure_report);
    let mgr_ack = Arc::clone(manager);

    let created = manager
        .create_session(
            "test-win".into(),
            req,
            vec![],
            Arc::new(move |ev| match ev {
                SessionEvent::Output {
                    session_id,
                    end_offset,
                    data,
                } => {
                    out_c.lock().unwrap().extend_from_slice(&data);
                    let _ = mgr_ack.ack_output("test-win", &session_id, end_offset);
                }
                SessionEvent::ProcessExited { status, .. } => {
                    *exit_c.lock().unwrap() = status.exit_code;
                }
                SessionEvent::OutputClosed { .. } => {
                    *closed_c.lock().unwrap() = true;
                }
                SessionEvent::LaunchFailure { .. } => {
                    *fail_c.lock().unwrap() = true;
                }
                _ => {}
            }),
        )
        .expect("session should spawn cleanly");

    if let Some((delay, bytes)) = input_after_ms {
        std::thread::sleep(Duration::from_millis(delay));
        let _ = manager.write_input("test-win", &created.session_id, bytes);
    }

    let deadline = Instant::now() + timeout;
    while Instant::now() < deadline {
        if exit_code.lock().unwrap().is_some() && *output_closed.lock().unwrap() {
            break;
        }
        std::thread::sleep(Duration::from_millis(25));
    }

    let _ = manager.close_session("test-win", &created.session_id, CloseMode::Graceful);
    let raw = output.lock().unwrap().clone();
    let code = *exit_code.lock().unwrap();
    let failed = *has_failure_report.lock().unwrap();
    (raw, code, failed)
}

#[test]
fn conpty_roundtrips_crt_arguments_unicode_and_isolated_env() {
    let diag = DiagnosticRecorder::default();
    let backend: Arc<dyn PtyBackend> = Arc::new(WindowsPtyBackend::new());
    let manager = Arc::new(SessionManager::new(backend, diag));

    let sentinel_args = vec![
        "fixture-echo".to_string(),
        "--env-keys".to_string(),
        "TCOSMOS_SENTINEL,TCOSMOS_INTERNAL_LEAK".to_string(),
        "--".to_string(),
        "hello world".to_string(),
        "".to_string(),
        r"C:\Program Files\".to_string(),
        r#"quote"inside"#.to_string(),
        "Română_șțăîâ".to_string(),
    ];

    let mut profile = custom_profile(probe_exe_path(), sentinel_args, ShellKind::Custom);
    profile.environment.overrides.push(EnvOverlayOp::Set {
        name: "TCOSMOS_SENTINEL".into(),
        value: "verified_value_123".into(),
    });

    let req = LaunchRequest {
        profile,
        override_cwd: None,
        override_env_mode: Some(EnvironmentBaseMode::Inherit),
        extra_env_overlays: vec![],
        extra_args: vec![],
        recovery_mode: None,
        size: TerminalSize { cols: 200, rows: 30 },
        session_policy: SessionPolicy::default(),
        shell_integration_dir: None,
        pane_id: None,
        history_dir: None,
    };

    let (raw, exit_code, _) = run_session_to_completion(&manager, req, None, Duration::from_secs(8));
    assert_eq!(exit_code, Some(0));

    let text = String::from_utf8_lossy(&raw);
    assert!(
        text.contains("TCOSMOS_FIXTURE_BEGIN") && text.contains("TCOSMOS_FIXTURE_END"),
        "expected fixture markers in output: {text}"
    );
    assert!(
        text.contains("verified_value_123"),
        "child should receive custom env overlay: {text}"
    );
    assert!(
        text.contains("hello world") && text.contains("Română_șțăîâ"),
        "child should receive exact CRT-quoted & Unicode args: {text}"
    );
    // Parent process environment must NEVER be mutated by child overlays (Section 7.3).
    assert!(std::env::var("TCOSMOS_SENTINEL").is_err());
}

#[test]
fn real_cmd_interactive_io_resize_and_clean_exit() {
    let diag = DiagnosticRecorder::default();
    let backend: Arc<dyn PtyBackend> = Arc::new(WindowsPtyBackend::new());
    let manager = Arc::new(SessionManager::new(backend, diag));

    let profiles = resolve_all_profiles(&ProfilesDocument::default());
    let cmd_profile = profiles
        .into_iter()
        .find(|p| p.id == "local.cmd" && p.available)
        .expect("CMD must be discovered on Windows");

    let req = LaunchRequest {
        profile: cmd_profile,
        override_cwd: None,
        override_env_mode: Some(EnvironmentBaseMode::Inherit),
        extra_env_overlays: vec![EnvOverlayOp::Set {
            name: "TCOSMOS_CMD_CHECK".into(),
            value: "CMD_OK_777".into(),
        }],
        extra_args: vec!["/D".into()],
        recovery_mode: None,
        size: TerminalSize { cols: 120, rows: 30 },
        session_policy: SessionPolicy::default(),
        shell_integration_dir: None,
        pane_id: None,
        history_dir: None,
    };

    let (raw, code, _) = run_session_to_completion(
        &manager,
        req,
        Some((350, b"echo %TCOSMOS_CMD_CHECK%\r\nexit 0\r\n".to_vec())),
        Duration::from_secs(10),
    );
    let text = String::from_utf8_lossy(&raw);
    assert!(text.contains("CMD_OK_777"), "expected CMD echo output: {text}");
    assert_eq!(code, Some(0));
}

#[test]
fn real_powershell51_regression_polluted_psmodulepath_and_minimal_recovery() {
    let diag = DiagnosticRecorder::default();
    let backend: Arc<dyn PtyBackend> = Arc::new(WindowsPtyBackend::new());
    let manager = Arc::new(SessionManager::new(backend, diag));

    let profiles = resolve_all_profiles(&ProfilesDocument::default());
    let ps51 = profiles
        .into_iter()
        .find(|p| p.id == "local.powershell51" && p.available)
        .expect("Windows PowerShell 5.1 must be discovered on Windows");

    // 1. Test clean -NoProfile + Minimal environment recovery path against real PowerShell 5.1.
    let req_minimal = LaunchRequest {
        profile: ps51.clone(),
        override_cwd: None,
        override_env_mode: Some(EnvironmentBaseMode::Minimal),
        extra_env_overlays: vec![],
        extra_args: vec![
            "-NoProfile".into(),
            "-NonInteractive".into(),
            "-Command".into(),
            "Write-Output ('PS51_MINIMAL_OK_' + $PSVersionTable.PSVersion.Major)".into(),
        ],
        recovery_mode: Some(RecoveryMode::MinimalEnvironment),
        size: TerminalSize { cols: 120, rows: 30 },
        session_policy: SessionPolicy::default(),
        shell_integration_dir: None,
        pane_id: None,
        history_dir: None,
    };

    let (raw, code, _) =
        run_session_to_completion(&manager, req_minimal, None, Duration::from_secs(15));
    let text = String::from_utf8_lossy(&raw);
    assert!(
        text.contains("PS51_MINIMAL_OK_5"),
        "expected PowerShell 5.1 to execute cleanly in minimal environment: {text}"
    );
    assert_eq!(code, Some(0));

    // 2. Test startup failure detection when a shell exits immediately with non-zero code.
    let req_fail = LaunchRequest {
        profile: ps51,
        override_cwd: None,
        override_env_mode: Some(EnvironmentBaseMode::Inherit),
        extra_env_overlays: vec![EnvOverlayOp::Set {
            name: "PSModulePath".into(),
            value: "C:\\Fake\\Modules;".repeat(200),
        }],
        extra_args: vec![
            "-NoProfile".into(),
            "-Command".into(),
            "Write-Error 'Simulated startup failure'; exit 42".into(),
        ],
        recovery_mode: None,
        size: TerminalSize { cols: 120, rows: 30 },
        session_policy: SessionPolicy::default(),
        shell_integration_dir: None,
        pane_id: None,
        history_dir: None,
    };

    let (_, code_fail, got_failure_report) =
        run_session_to_completion(&manager, req_fail, None, Duration::from_secs(15));
    assert_eq!(code_fail, Some(42));
    assert!(
        got_failure_report,
        "quick non-zero shell exit must emit a structured LaunchFailureReport"
    );
}

#[test]
fn window_authorization_blocks_cross_window_access() {
    let diag = DiagnosticRecorder::default();
    let backend: Arc<dyn PtyBackend> = Arc::new(WindowsPtyBackend::new());
    let manager = Arc::new(SessionManager::new(backend, diag));

    let profiles = resolve_all_profiles(&ProfilesDocument::default());
    let cmd_profile = profiles
        .into_iter()
        .find(|p| p.id == "local.cmd" && p.available)
        .unwrap();

    let created = manager
        .create_session(
            "window-a".into(),
            LaunchRequest {
                profile: cmd_profile,
                override_cwd: None,
                override_env_mode: Some(EnvironmentBaseMode::Minimal),
                extra_env_overlays: vec![],
                extra_args: vec!["/D".into()],
                recovery_mode: None,
                size: TerminalSize::default(),
                session_policy: SessionPolicy::default(),
                shell_integration_dir: None,
        pane_id: None,
        history_dir: None,
            },
            vec![],
            Arc::new(|_| {}),
        )
        .unwrap();

    // Window B must be rejected on input, resize, ack, and close (Section 12 & 14).
    assert!(manager
        .write_input("window-b", &created.session_id, b"echo hi\r\n".to_vec())
        .is_err());
    assert!(manager
        .resize(
            "window-b",
            &created.session_id,
            TerminalSize { cols: 80, rows: 24 }
        )
        .is_err());
    assert!(manager
        .close_session("window-b", &created.session_id, CloseMode::Force)
        .is_err());

    // Owner window A can close cleanly.
    manager
        .close_session("window-a", &created.session_id, CloseMode::Force)
        .unwrap();
    assert_eq!(manager.active_session_count(), 0);
}

#[test]
fn repeated_open_close_cycles_do_not_deadlock_or_leak_sessions() {
    let diag = DiagnosticRecorder::default();
    let backend: Arc<dyn PtyBackend> = Arc::new(WindowsPtyBackend::new());
    let manager = Arc::new(SessionManager::new(backend, diag));

    let profiles = resolve_all_profiles(&ProfilesDocument::default());
    let cmd_profile = profiles
        .into_iter()
        .find(|p| p.id == "local.cmd" && p.available)
        .unwrap();

    for _ in 0..10 {
        let created = manager
            .create_session(
                "cycle-win".into(),
                LaunchRequest {
                    profile: cmd_profile.clone(),
                    override_cwd: None,
                    override_env_mode: Some(EnvironmentBaseMode::Minimal),
                    extra_env_overlays: vec![],
                    extra_args: vec!["/D".into(), "/C".into(), "echo cycle_ok".into()],
                    recovery_mode: None,
                    size: TerminalSize { cols: 80, rows: 24 },
                    session_policy: SessionPolicy::default(),
                    shell_integration_dir: None,
        pane_id: None,
        history_dir: None,
                },
                vec![],
                Arc::new(|_| {}),
            )
            .unwrap();
        std::thread::sleep(Duration::from_millis(80));
        manager
            .close_session("cycle-win", &created.session_id, CloseMode::Graceful)
            .unwrap();
    }

    assert_eq!(manager.active_session_count(), 0);
}

#[test]
fn powershell51_persists_and_isolates_history_per_pane_across_restarts() {
    let diag = DiagnosticRecorder::default();
    let backend: Arc<dyn PtyBackend> = Arc::new(WindowsPtyBackend::new());
    let manager = Arc::new(SessionManager::new(backend, diag));

    let profiles = resolve_all_profiles(&ProfilesDocument::default());
    let ps51 = profiles
        .into_iter()
        .find(|p| p.id == "local.powershell51" && p.available)
        .expect("Windows PowerShell 5.1 must be discovered on Windows");

    let temp_dir = std::env::temp_dir().join(format!(
        "tcosmos_ps_hist_test_{}",
        std::process::id()
    ));
    let _ = std::fs::remove_dir_all(&temp_dir);
    std::fs::create_dir_all(&temp_dir).unwrap();

    let run_interactive = |pane_id: &str, commands: Vec<Vec<u8>>| -> String {
        let output = Arc::new(Mutex::new(Vec::<u8>::new()));
        let prompt_count = Arc::new(Mutex::new(0usize));
        let out_c = Arc::clone(&output);
        let prompt_c = Arc::clone(&prompt_count);
        let mgr_ack = Arc::clone(&manager);

        let req = LaunchRequest {
            profile: ps51.clone(),
            override_cwd: None,
            override_env_mode: Some(EnvironmentBaseMode::Inherit),
            extra_env_overlays: vec![],
            extra_args: vec!["-NoLogo".into()],
            recovery_mode: None,
            size: TerminalSize { cols: 120, rows: 30 },
            session_policy: SessionPolicy::default(),
            shell_integration_dir: Some(temp_dir.clone()),
            pane_id: Some(pane_id.to_string()),
            history_dir: Some(temp_dir.clone()),
        };

        let created = manager
            .create_session(
                "hist-win".into(),
                req,
                vec![],
                Arc::new(move |ev| match ev {
                    SessionEvent::Output {
                        session_id,
                        end_offset,
                        data,
                    } => {
                        out_c.lock().unwrap().extend_from_slice(&data);
                        let _ = mgr_ack.ack_output("hist-win", &session_id, end_offset);
                    }
                    SessionEvent::Metadata { metadata, .. } => {
                        if matches!(metadata, shell_adapters::OscMetadataEvent::CommandStart) {
                            *prompt_c.lock().unwrap() += 1;
                        }
                    }
                    _ => {}
                }),
            )
            .expect("PowerShell 5.1 session should spawn");

        let wait_for_prompts = |target: usize| {
            let deadline = Instant::now() + Duration::from_secs(12);
            while Instant::now() < deadline {
                if *prompt_count.lock().unwrap() >= target {
                    std::thread::sleep(Duration::from_millis(250));
                    return true;
                }
                std::thread::sleep(Duration::from_millis(40));
            }
            false
        };

        assert!(
            wait_for_prompts(1),
            "expected initial PowerShell prompt (OSC 133;B); output: {}",
            String::from_utf8_lossy(&output.lock().unwrap())
        );

        let mut expected = 1;
        for cmd in commands {
            manager
                .write_input("hist-win", &created.session_id, cmd)
                .expect("write input");
            expected += 1;
            assert!(
                wait_for_prompts(expected),
                "expected prompt #{expected}; output: {}",
                String::from_utf8_lossy(&output.lock().unwrap())
            );
        }

        // Simulate closing the tCosmos window (graceful ConPTY close without typing `exit`).
        manager
            .close_session("hist-win", &created.session_id, CloseMode::Graceful)
            .expect("close session");

        let text = String::from_utf8_lossy(&output.lock().unwrap()).into_owned();
        text
    };

    // 1. Run a unique command in pane-a and close without `exit`.
    let out1 = run_interactive("pane-hist-a", vec![b"Write-Output 'PANE_A_HIST_MARKER_777'\r".to_vec()]);
    assert!(
        out1.contains("PANE_A_HIST_MARKER_777"),
        "expected command output in session 1: {out1}"
    );

    let hist_a = shell_adapters::pane_history_file_path(&temp_dir, "pane-hist-a", ShellKind::PowerShell51);
    let hist_a_content = std::fs::read_to_string(&hist_a)
        .unwrap_or_else(|e| panic!("expected per-pane history file at {}: {e}", hist_a.display()));
    assert!(
        hist_a_content.contains("PANE_A_HIST_MARKER_777"),
        "expected saved history to contain command, got: {hist_a_content:?}"
    );

    // 2. Restart pane-a and press Up Arrow + Enter to verify recall across restart.
    let out2 = run_interactive("pane-hist-a", vec![b"\x1b[A\r".to_vec()]);
    assert!(
        out2.contains("PANE_A_HIST_MARKER_777"),
        "expected Up Arrow in restarted pane-a to recall saved command; output: {out2}"
    );

    // 3. Open a different pane-b and verify Up Arrow does NOT recall pane-a's command.
    let out3 = run_interactive("pane-hist-b", vec![b"\x1b[A\r".to_vec()]);
    assert!(
        !out3.contains("PANE_A_HIST_MARKER_777"),
        "pane-b must not inherit pane-a history; output: {out3}"
    );

    let _ = std::fs::remove_dir_all(&temp_dir);
}

#[test]
fn git_bash_persists_and_isolates_history_per_pane_across_restarts() {
    let diag = DiagnosticRecorder::default();
    let backend: Arc<dyn PtyBackend> = Arc::new(WindowsPtyBackend::new());
    let manager = Arc::new(SessionManager::new(backend, diag));

    let profiles = resolve_all_profiles(&ProfilesDocument::default());
    let Some(git_bash) = profiles
        .into_iter()
        .find(|p| p.id == "local.gitbash" && p.available)
    else {
        return;
    };

    let temp_dir = std::env::temp_dir().join(format!(
        "tcosmos_bash_hist_test_{}",
        std::process::id()
    ));
    let _ = std::fs::remove_dir_all(&temp_dir);
    std::fs::create_dir_all(&temp_dir).unwrap();

    let run_interactive = |pane_id: &str, commands: Vec<Vec<u8>>| -> String {
        let output = Arc::new(Mutex::new(Vec::<u8>::new()));
        let prompt_count = Arc::new(Mutex::new(0usize));
        let out_c = Arc::clone(&output);
        let prompt_c = Arc::clone(&prompt_count);
        let mgr_ack = Arc::clone(&manager);

        let req = LaunchRequest {
            profile: git_bash.clone(),
            override_cwd: None,
            override_env_mode: Some(EnvironmentBaseMode::Inherit),
            extra_env_overlays: vec![],
            extra_args: vec![],
            recovery_mode: None,
            size: TerminalSize { cols: 120, rows: 30 },
            session_policy: SessionPolicy::default(),
            shell_integration_dir: Some(temp_dir.clone()),
            pane_id: Some(pane_id.to_string()),
            history_dir: Some(temp_dir.clone()),
        };

        let created = manager
            .create_session(
                "bash-hist-win".into(),
                req,
                vec![],
                Arc::new(move |ev| match ev {
                    SessionEvent::Output {
                        session_id,
                        end_offset,
                        data,
                    } => {
                        out_c.lock().unwrap().extend_from_slice(&data);
                        let _ = mgr_ack.ack_output("bash-hist-win", &session_id, end_offset);
                    }
                    SessionEvent::Metadata { metadata, .. } => {
                        if matches!(metadata, shell_adapters::OscMetadataEvent::CommandStart) {
                            *prompt_c.lock().unwrap() += 1;
                        }
                    }
                    _ => {}
                }),
            )
            .expect("Git Bash session should spawn");

        let wait_for_prompts = |target: usize| {
            let deadline = Instant::now() + Duration::from_secs(12);
            while Instant::now() < deadline {
                if *prompt_count.lock().unwrap() >= target {
                    std::thread::sleep(Duration::from_millis(200));
                    return true;
                }
                std::thread::sleep(Duration::from_millis(40));
            }
            false
        };

        assert!(
            wait_for_prompts(1),
            "expected initial Git Bash prompt (OSC 133;B); output: {}",
            String::from_utf8_lossy(&output.lock().unwrap())
        );

        let mut expected = 1;
        for cmd in commands {
            manager
                .write_input("bash-hist-win", &created.session_id, cmd)
                .expect("write input");
            expected += 1;
            assert!(
                wait_for_prompts(expected),
                "expected bash prompt #{expected}; output: {}",
                String::from_utf8_lossy(&output.lock().unwrap())
            );
        }

        manager
            .close_session("bash-hist-win", &created.session_id, CloseMode::Graceful)
            .expect("close session");

        let text = String::from_utf8_lossy(&output.lock().unwrap()).into_owned();
        text
    };

    // 1. Run a unique command in bash pane-a and close without `exit`.
    let out1 = run_interactive("pane-bash-a", vec![b"echo BASH_PANE_A_TOKEN_888\r".to_vec()]);
    assert!(
        out1.contains("BASH_PANE_A_TOKEN_888"),
        "expected echo output in bash session 1: {out1}"
    );

    let hist_a = shell_adapters::pane_history_file_path(&temp_dir, "pane-bash-a", ShellKind::GitBash);
    let hist_a_content = std::fs::read_to_string(&hist_a)
        .unwrap_or_else(|e| panic!("expected Git Bash history file at {}: {e}", hist_a.display()));
    assert!(
        hist_a_content.contains("BASH_PANE_A_TOKEN_888"),
        "expected saved bash history to contain command, got: {hist_a_content:?}"
    );

    // 2. Restart bash pane-a and verify `history` contains the saved command.
    let out2 = run_interactive("pane-bash-a", vec![b"history\r".to_vec()]);
    assert!(
        out2.contains("BASH_PANE_A_TOKEN_888"),
        "expected restarted bash pane-a to load saved history; output: {out2}"
    );

    // 3. Open a different bash pane-b and verify pane-a's command is not in its history.
    let out3 = run_interactive("pane-bash-b", vec![b"history\r".to_vec()]);
    assert!(
        !out3.contains("BASH_PANE_A_TOKEN_888"),
        "bash pane-b must not inherit pane-a history; output: {out3}"
    );

    let _ = std::fs::remove_dir_all(&temp_dir);
}
