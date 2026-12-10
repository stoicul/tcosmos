use clap::{Parser, Subcommand, ValueEnum};
use diagnostics::{DiagnosticRecorder, DoctorProfileStatus, DoctorReport, RedactedFailureSummary};
use environment::{compare_environments, inspect_environment};
use launch_planner::{capture_base_environment, LaunchRequest};
use session_manager::{SessionEvent, SessionManager};
use shell_adapters::{choose_default_profile, resolve_all_profiles};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use terminal_core::{
    CloseMode, EnvironmentBaseMode, ProfilesDocument, PtyBackend, RecoveryMode, SessionPolicy,
    TerminalSize,
};

#[derive(Parser)]
#[command(
    name = "terminal-probe",
    version,
    about = "Native Windows ConPTY, environment, and shell diagnostic CLI for tCosmos"
)]
struct Cli {
    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand)]
enum Commands {
    /// Inspect or compare Windows environment snapshots (redacted lengths by default)
    Env {
        #[command(subcommand)]
        action: EnvAction,
    },
    /// Discover installed shells using native Windows APIs
    Shells {
        #[command(subcommand)]
        action: ShellsAction,
    },
    /// Launch a shell through the real ConPTY backend and capture startup/command behavior
    Launch {
        /// Profile ID or alias (e.g. local.powershell51, powershell-5.1, local.cmd, cmd, local.pwsh7, local.gitbash)
        #[arg(long)]
        profile: String,
        /// Startup mode
        #[arg(long, value_enum, default_value_t = LaunchModeArg::Inherit)]
        mode: LaunchModeArg,
        /// Optional working directory override
        #[arg(long)]
        cwd: Option<String>,
        /// Optional command line to write into the PTY once started, followed by exit
        #[arg(long)]
        send: Option<String>,
        /// Timeout in seconds for non-interactive probe execution
        #[arg(long, default_value_t = 5)]
        timeout_secs: u64,
        /// Emit machine-readable JSON summary
        #[arg(long)]
        json: bool,
    },
    /// Run non-destructive system health & compatibility diagnostics
    Doctor {
        /// Redact user paths and omit raw startup outputs (enabled by default)
        #[arg(long, default_value_t = true)]
        redacted: bool,
        /// Output full JSON report
        #[arg(long)]
        json: bool,
    },
    /// Internal test fixture: echoes received argv and lengths/values of explicitly requested sentinel env vars
    FixtureEcho {
        /// Comma-separated list of sentinel env variable names to inspect
        #[arg(long, default_value = "")]
        env_keys: String,
        /// Trailing arguments to echo
        #[arg(trailing_var_arg = true, allow_hyphen_values = true)]
        rest: Vec<String>,
    },
}

#[derive(Subcommand)]
enum EnvAction {
    Inspect {
        #[arg(long, default_value_t = true)]
        lengths_only: bool,
        #[arg(long, value_enum, default_value_t = EnvModeArg::Inherit)]
        mode: EnvModeArg,
        #[arg(long)]
        check_paths: bool,
        #[arg(long)]
        json: bool,
    },
    Compare {
        #[arg(long, value_enum, default_value_t = EnvModeArg::Inherit)]
        base: EnvModeArg,
        #[arg(long, value_enum, default_value_t = EnvModeArg::Fresh)]
        against: EnvModeArg,
        #[arg(long)]
        json: bool,
    },
}

#[derive(Subcommand)]
enum ShellsAction {
    List {
        #[arg(long)]
        json: bool,
    },
}

#[derive(Copy, Clone, ValueEnum)]
enum EnvModeArg {
    Inherit,
    Fresh,
    Minimal,
}

impl From<EnvModeArg> for EnvironmentBaseMode {
    fn from(v: EnvModeArg) -> Self {
        match v {
            EnvModeArg::Inherit => EnvironmentBaseMode::Inherit,
            EnvModeArg::Fresh => EnvironmentBaseMode::Fresh,
            EnvModeArg::Minimal => EnvironmentBaseMode::Minimal,
        }
    }
}

#[derive(Copy, Clone, ValueEnum)]
enum LaunchModeArg {
    Inherit,
    NoProfile,
    Fresh,
    Minimal,
    StripPsModulePath,
}

fn main() {
    let cli = Cli::parse();
    let code = match run(cli) {
        Ok(c) => c,
        Err(msg) => {
            eprintln!("error: {msg}");
            1
        }
    };
    std::process::exit(code);
}

fn run(cli: Cli) -> Result<i32, String> {
    match cli.command {
        Commands::FixtureEcho { env_keys, rest } => {
            let mut env_report = Vec::new();
            for key in env_keys.split(',').map(str::trim).filter(|s| !s.is_empty()) {
                match std::env::var(key) {
                    Ok(val) => env_report.push(serde_json::json!({
                        "key": key,
                        "present": true,
                        "utf16Len": val.encode_utf16().count(),
                        "value": val,
                    })),
                    Err(_) => env_report.push(serde_json::json!({
                        "key": key,
                        "present": false,
                    })),
                }
            }
            let payload = serde_json::json!({
                "argv": rest,
                "cwd": std::env::current_dir().ok().map(|p| p.to_string_lossy().into_owned()),
                "env": env_report,
            });
            println!("TCOSMOS_FIXTURE_BEGIN");
            println!("{}", serde_json::to_string(&payload).unwrap());
            println!("TCOSMOS_FIXTURE_END");
            Ok(0)
        }

        Commands::Env { action } => match action {
            EnvAction::Inspect {
                lengths_only,
                mode,
                check_paths,
                json,
            } => {
                let snap = capture_base_environment(mode.into(), &[]).map_err(|e| e.to_string())?;
                let report = inspect_environment(&snap, None, check_paths, !lengths_only);
                if json {
                    println!("{}", serde_json::to_string_pretty(&report).unwrap());
                } else {
                    println!("Environment Inspection ({:?} mode, lengths-only={lengths_only})", report.mode);
                    println!("  Variables:       {}", report.variable_count);
                    println!(
                        "  UTF-16 block:    {} code units",
                        report.total_utf16_block_units
                    );
                    if let Some(ref max_k) = report.max_variable_name {
                        println!(
                            "  Largest var:     {} ({} UTF-16 units)",
                            max_k, report.max_variable_value_utf16_len
                        );
                    }
                    println!(
                        "  PATH:            {} entries ({} UTF-16 units, {} duplicates, {} missing)",
                        report.path_diagnostics.entry_count,
                        report.path_diagnostics.total_utf16_len,
                        report.path_diagnostics.duplicate_candidate_count,
                        report.path_diagnostics.missing_directory_count
                    );
                    println!(
                        "  PSModulePath:    {} entries ({} UTF-16 units)",
                        report.ps_module_path_diagnostics.entry_count,
                        report.ps_module_path_diagnostics.total_utf16_len
                    );
                    if !report.warnings.is_empty() {
                        println!("  Warnings:");
                        for w in &report.warnings {
                            println!("    - {w}");
                        }
                    }
                }
                Ok(0)
            }
            EnvAction::Compare {
                base,
                against,
                json,
            } => {
                let base_snap =
                    capture_base_environment(base.into(), &[]).map_err(|e| e.to_string())?;
                let target_snap =
                    capture_base_environment(against.into(), &[]).map_err(|e| e.to_string())?;
                let diff = compare_environments(&base_snap, &target_snap);
                if json {
                    println!("{}", serde_json::to_string_pretty(&diff).unwrap());
                } else {
                    println!(
                        "Environment Comparison ({:?} -> {:?}, values redacted)",
                        diff.base_mode, diff.target_mode
                    );
                    println!(
                        "  Block UTF-16: {} -> {} code units",
                        diff.base_total_utf16_units, diff.target_total_utf16_units
                    );
                    println!(
                        "  Added: {}, Removed: {}, Changed: {}, Unchanged: {}",
                        diff.added.len(),
                        diff.removed.len(),
                        diff.changed.len(),
                        diff.unchanged_count
                    );
                    for item in &diff.added {
                        println!("    + {} (len={:?})", item.name, item.target_utf16_len);
                    }
                    for item in &diff.removed {
                        println!("    - {} (len={:?})", item.name, item.base_utf16_len);
                    }
                    for item in &diff.changed {
                        println!(
                            "    ~ {} (len {:?} -> {:?})",
                            item.name, item.base_utf16_len, item.target_utf16_len
                        );
                    }
                }
                Ok(0)
            }
        },

        Commands::Shells { action } => match action {
            ShellsAction::List { json } => {
                let profiles = resolve_all_profiles(&ProfilesDocument::default());
                let default_id = choose_default_profile(&profiles, None).map(|p| p.id.clone());
                if json {
                    println!("{}", serde_json::to_string_pretty(&profiles).unwrap());
                } else {
                    println!("Discovered Shells ({} profiles):", profiles.len());
                    for p in &profiles {
                        let def = if default_id.as_deref() == Some(p.id.as_str()) {
                            " [default]"
                        } else {
                            ""
                        };
                        let status = if p.available { "OK" } else { "MISSING" };
                        println!(
                            "  [{status}] {}{} ({:?})\n         id:   {}\n         path: {}\n         args: {:?}",
                            p.name,
                            def,
                            p.shell,
                            p.id,
                            p.discovered_path.as_deref().unwrap_or("<unavailable>"),
                            p.args
                        );
                    }
                }
                Ok(0)
            }
        },

        Commands::Launch {
            profile,
            mode,
            cwd,
            send,
            timeout_secs,
            json,
        } => run_launch(&profile, mode, cwd, send, timeout_secs, json),

        Commands::Doctor { redacted, json } => {
            let diag = DiagnosticRecorder::default();
            #[cfg(windows)]
            let backend = platform_windows::WindowsPtyBackend::new();
            let caps = backend.capabilities();
            let profiles = resolve_all_profiles(&ProfilesDocument::default());
            let home = {
                #[cfg(windows)]
                {
                    Some(
                        platform_windows::get_user_home_directory()
                            .to_string_lossy()
                            .into_owned(),
                    )
                }
                #[cfg(not(windows))]
                {
                    None::<String>
                }
            };

            let discovered_profiles = profiles
                .iter()
                .map(|p| DoctorProfileStatus {
                    id: p.id.clone(),
                    name: p.name.clone(),
                    shell: p.shell,
                    available: p.available,
                    executable: p.discovered_path.as_ref().map(|exe| {
                        if redacted {
                            diagnostics::redact_path(exe, home.as_deref())
                        } else {
                            exe.clone()
                        }
                    }),
                    version: p.version.clone(),
                    unavailable_reason: p.unavailable_reason.clone(),
                })
                .collect();

            let report = DoctorReport {
                app_name: "tCosmos".to_string(),
                app_version: env!("CARGO_PKG_VERSION").to_string(),
                generated_at: chrono::Utc::now(),
                redacted,
                capabilities: caps,
                discovered_profiles,
                recent_failures: Vec::<RedactedFailureSummary>::new(),
                recent_events: diag.recent_events(25),
                notes: vec![
                    "Doctor checks are strictly read-only and do not modify registry, PATH, or shell profiles.".to_string(),
                    "Optional SSH config absence is normal and never blocks local shells.".to_string(),
                ],
            };

            if json {
                println!("{}", serde_json::to_string_pretty(&report).unwrap());
            } else {
                println!(
                    "tCosmos Doctor v{} (redacted={})",
                    report.app_version, report.redacted
                );
                println!("  OS:          {}", report.capabilities.os_version);
                println!("  Arch:        {}", report.capabilities.architecture);
                println!("  ConPTY:      {}", report.capabilities.conpty_supported);
                println!(
                    "  Fresh Env:   {}",
                    report.capabilities.fresh_login_env_supported
                );
                println!(
                    "  Job Cleanup: {}",
                    report.capabilities.job_object_tree_cleanup
                );
                println!("  Profiles:");
                for p in &report.discovered_profiles {
                    println!(
                        "    - {} [{}] {}",
                        p.name,
                        if p.available { "available" } else { "missing" },
                        p.executable.as_deref().unwrap_or("-")
                    );
                }
            }
            Ok(0)
        }
    }
}

fn resolve_profile_alias(input: &str, profiles: &[terminal_core::Profile]) -> Option<terminal_core::Profile> {
    let lower = input.to_ascii_lowercase();
    if let Some(p) = profiles.iter().find(|p| p.id.eq_ignore_ascii_case(&lower)) {
        return Some(p.clone());
    }
    let mapped = match lower.as_str() {
        "powershell-5.1" | "powershell51" | "ps51" | "powershell" => "local.powershell51",
        "pwsh" | "pwsh7" | "powershell-7" | "ps7" => "local.pwsh7",
        "cmd" => "local.cmd",
        "git-bash" | "gitbash" | "bash" => "local.gitbash",
        _ => "",
    };
    if !mapped.is_empty() {
        if let Some(p) = profiles.iter().find(|p| p.id == mapped) {
            return Some(p.clone());
        }
    }
    profiles
        .iter()
        .find(|p| p.name.to_ascii_lowercase().contains(&lower))
        .cloned()
}

fn run_launch(
    profile_arg: &str,
    mode: LaunchModeArg,
    cwd: Option<String>,
    send: Option<String>,
    timeout_secs: u64,
    json: bool,
) -> Result<i32, String> {
    let profiles = resolve_all_profiles(&ProfilesDocument::default());
    let profile = resolve_profile_alias(profile_arg, &profiles)
        .ok_or_else(|| format!("Profile '{profile_arg}' not found. Run `terminal-probe shells list`."))?;

    let (override_env_mode, recovery_mode) = match mode {
        LaunchModeArg::Inherit => (Some(EnvironmentBaseMode::Inherit), None),
        LaunchModeArg::NoProfile => (None, Some(RecoveryMode::NoProfile)),
        LaunchModeArg::Fresh => (Some(EnvironmentBaseMode::Fresh), Some(RecoveryMode::FreshEnvironment)),
        LaunchModeArg::Minimal => (Some(EnvironmentBaseMode::Minimal), Some(RecoveryMode::MinimalEnvironment)),
        LaunchModeArg::StripPsModulePath => (None, Some(RecoveryMode::StripPsModulePath)),
    };

    let diag = DiagnosticRecorder::default();
    #[cfg(windows)]
    let backend: Arc<dyn PtyBackend> = Arc::new(platform_windows::WindowsPtyBackend::new());
    let manager = Arc::new(SessionManager::new(backend, diag));

    let captured = Arc::new(Mutex::new(Vec::<u8>::new()));
    let exited = Arc::new(Mutex::new(None::<terminal_core::ExitStatus>));
    let output_closed = Arc::new(Mutex::new(false));
    let failure_report = Arc::new(Mutex::new(None::<diagnostics::LaunchFailureReport>));

    let cap_clone = Arc::clone(&captured);
    let exit_clone = Arc::clone(&exited);
    let closed_clone = Arc::clone(&output_closed);
    let fail_clone = Arc::clone(&failure_report);
    let mgr_for_ack = Arc::clone(&manager);

    let req = LaunchRequest {
        profile: profile.clone(),
        override_cwd: cwd,
        override_env_mode,
        extra_env_overlays: vec![],
        extra_args: vec![],
        recovery_mode,
        size: TerminalSize { cols: 120, rows: 30 },
        session_policy: SessionPolicy::default(),
        shell_integration_dir: None,
        pane_id: None,
        history_dir: None,
    };

    let created = match manager.create_session(
        "probe-cli".to_string(),
        req,
        profiles,
        Arc::new(move |ev| match ev {
            SessionEvent::Output {
                session_id,
                end_offset,
                data,
            } => {
                if let Ok(mut buf) = cap_clone.lock() {
                    buf.extend_from_slice(&data);
                }
                let _ = mgr_for_ack.ack_output("probe-cli", &session_id, end_offset);
            }
            SessionEvent::ProcessExited { status, .. } => {
                if let Ok(mut ex) = exit_clone.lock() {
                    *ex = Some(status);
                }
            }
            SessionEvent::OutputClosed { .. } => {
                if let Ok(mut cl) = closed_clone.lock() {
                    *cl = true;
                }
            }
            SessionEvent::LaunchFailure { report, .. } => {
                if let Ok(mut f) = fail_clone.lock() {
                    *f = Some(report);
                }
            }
            _ => {}
        }),
    ) {
        Ok(c) => c,
        Err(report) => {
            if json {
                println!("{}", serde_json::to_string_pretty(&report).unwrap());
            } else {
                println!(
                    "{}",
                    diagnostics::format_redacted_failure_report(&report, None, true)
                );
            }
            return Ok(1);
        }
    };

    // Exercise resize during live session to prove ResizePseudoConsole works cleanly.
    let _ = manager.resize(
        "probe-cli",
        &created.session_id,
        TerminalSize { cols: 100, rows: 28 },
    );

    // Send user-requested command or a clean exit so the probe proves interactive I/O + teardown.
    if let Some(cmd) = send {
        let mut bytes = cmd.into_bytes();
        bytes.extend_from_slice(b"\r\n");
        let _ = manager.write_input("probe-cli", &created.session_id, bytes);
    } else {
        std::thread::sleep(Duration::from_millis(600));
        let _ = manager.write_input("probe-cli", &created.session_id, b"exit\r\n".to_vec());
    }

    let deadline = Instant::now() + Duration::from_secs(timeout_secs);
    while Instant::now() < deadline {
        let done = exited.lock().map(|e| e.is_some()).unwrap_or(false)
            && output_closed.lock().map(|c| *c).unwrap_or(false);
        if done {
            break;
        }
        std::thread::sleep(Duration::from_millis(50));
    }

    let _ = manager.close_session("probe-cli", &created.session_id, CloseMode::Graceful);

    let out_bytes = captured.lock().map(|b| b.clone()).unwrap_or_default();
    let exit_status = exited.lock().ok().and_then(|e| e.clone());
    let failure = failure_report.lock().ok().and_then(|f| f.clone());

    if json {
        let summary = serde_json::json!({
            "session": created,
            "bytesReceived": out_bytes.len(),
            "exitStatus": exit_status,
            "failureReport": failure,
            "outputPreview": String::from_utf8_lossy(&out_bytes),
        });
        println!("{}", serde_json::to_string_pretty(&summary).unwrap());
    } else {
        println!(
            "Launched {} (pid={}, env={:?}, job={:?})",
            created.profile_name, created.pid, created.env_mode, created.job_cleanup
        );
        println!("  Executable: {}", created.executable);
        println!("  Output:     {} bytes captured", out_bytes.len());
        println!(
            "  Exit code:  {:?}",
            exit_status.as_ref().and_then(|s| s.exit_code)
        );
        if let Some(rep) = failure {
            println!(
                "\n{}",
                diagnostics::format_redacted_failure_report(&rep, None, true)
            );
        }
    }

    Ok(exit_status
        .and_then(|s| s.exit_code)
        .unwrap_or(0))
}
