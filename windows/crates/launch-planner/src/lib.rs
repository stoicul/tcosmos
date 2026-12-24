use environment::{
    inspect_environment, EnvSource, EnvironmentDiagnosticReport, EnvironmentSnapshot,
};
use serde::{Deserialize, Serialize};
use shell_adapters::{
    build_cmd_prompt_value, ensure_shell_integration_scripts, no_profile_arguments,
    pane_history_file_path, windows_path_to_msys,
};
use std::ffi::OsString;
use std::path::PathBuf;
use std::time::Duration;
use terminal_core::{
    EnvOverlayOp, EnvironmentBaseMode, LaunchError, LaunchSpec, LaunchStage, Profile, ProfileCwd,
    ProfileExecutable, RecoveryMode, SessionPolicy, ShellKind, TerminalSize,
};

/// Input parameters for constructing an immutable `LaunchPlan`.
#[derive(Debug, Clone)]
pub struct LaunchRequest {
    pub profile: Profile,
    pub override_cwd: Option<String>,
    pub override_env_mode: Option<EnvironmentBaseMode>,
    pub extra_env_overlays: Vec<EnvOverlayOp>,
    pub extra_args: Vec<String>,
    pub recovery_mode: Option<RecoveryMode>,
    pub size: TerminalSize,
    pub session_policy: SessionPolicy,
    /// Optional app config directory where tCosmos writes lightweight shell integration scripts.
    /// When `Some`, enables non-intrusive OSC 7 / 9;9 / 133 hooks (skipped in diagnostic recovery modes).
    pub shell_integration_dir: Option<PathBuf>,
    /// Optional pane identifier used to isolate shell history per terminal pane.
    pub pane_id: Option<String>,
    /// Optional app config directory under which per-pane history files are stored when enabled.
    pub history_dir: Option<PathBuf>,
}

/// Complete, validated launch plan + redacted diagnostic summary.
#[derive(Debug, Clone)]
pub struct LaunchPlan {
    pub spec: LaunchSpec,
    pub effective_env_mode: EnvironmentBaseMode,
    pub env_diagnostics: EnvironmentDiagnosticReport,
    pub resolved_cwd_display: String,
    pub cwd_fallback_notice: Option<String>,
    pub warnings: Vec<String>,
}

/// Redacted preview suitable for IPC/UI inspection before launching.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LaunchPlanPreview {
    pub profile_id: String,
    pub profile_name: String,
    pub shell: ShellKind,
    pub executable: String,
    pub arguments: Vec<String>,
    pub cwd: String,
    pub effective_env_mode: EnvironmentBaseMode,
    pub cwd_fallback_notice: Option<String>,
    pub warnings: Vec<String>,
    pub env_diagnostics: EnvironmentDiagnosticReport,
}

/// Build an immutable `LaunchPlan` from a profile and launch context (Section 4 & 8).
/// Never mutates the host process environment or user shell profiles.
pub fn build_launch_plan(req: &LaunchRequest) -> Result<LaunchPlan, LaunchError> {
    let mut warnings = Vec::new();

    // 1. Validate terminal size.
    let size = TerminalSize::validated(req.size.cols, req.size.rows).map_err(|e| {
        LaunchError::InvalidConfig {
            stage: LaunchStage::Validation,
            message: e.to_string(),
        }
    })?;

    // 2. Resolve absolute executable path (never silently substitute shells).
    let executable = resolve_executable_path(&req.profile)?;
    if !executable.is_absolute() {
        return Err(LaunchError::InvalidConfig {
            stage: LaunchStage::ExecutableResolution,
            message: format!("Executable must be an absolute path: {}", executable.display()),
        });
    }
    if !executable.is_file() {
        return Err(LaunchError::ExecutableNotFound {
            path: executable.to_string_lossy().into_owned(),
        });
    }

    // 3. Determine arguments (apply recovery mode flags when requested).
    let mut args = match req.recovery_mode {
        Some(RecoveryMode::NoProfile) => no_profile_arguments(req.profile.shell, &req.profile.args),
        _ => req.profile.args.clone(),
    };
    args.extend(req.extra_args.clone());

    // 4. Resolve and validate initial working directory with bounded check (Section 9).
    let (host_cwd, cwd_fallback_notice) = resolve_host_cwd(&req.profile, req.override_cwd.as_deref())?;
    if let Some(ref notice) = cwd_fallback_notice {
        warnings.push(notice.clone());
    }

    // For WSL profiles, pass `--cd <dir>` if user explicitly requested a starting Windows/WSL directory
    // and `--cd` is not already present in args.
    if req.profile.shell == ShellKind::Wsl && !args.iter().any(|a| a == "--cd") {
        if let ProfileCwd::Wsl { ref path, .. } = req.profile.cwd {
            args.push("--cd".to_string());
            args.push(path.clone());
        }
    }

    // 5. Capture base environment snapshot according to mode + recovery override (Section 7.2 & 7.5).
    let effective_env_mode = match req.recovery_mode {
        Some(RecoveryMode::FreshEnvironment) => EnvironmentBaseMode::Fresh,
        Some(RecoveryMode::MinimalEnvironment) => EnvironmentBaseMode::Minimal,
        _ => req
            .override_env_mode
            .unwrap_or(req.profile.environment.base),
    };

    let exe_parent_dir: Vec<PathBuf> = executable.parent().map(|p| vec![p.to_path_buf()]).unwrap_or_default();
    let base_snapshot = capture_base_environment(effective_env_mode, &exe_parent_dir)?;

    // 6. Apply profile overrides (skipped in pure MinimalEnvironment diagnostic recovery so
    // a broken profile override doesn't break the minimal diagnostic probe).
    let after_profile = if matches!(req.recovery_mode, Some(RecoveryMode::MinimalEnvironment)) {
        base_snapshot
    } else {
        base_snapshot
            .with_overlays(&req.profile.environment.overrides, EnvSource::ProfileOverride)
            .map_err(|e| LaunchError::EnvironmentError {
                message: e.to_string(),
                native: None,
            })?
    };

    // 7. Apply recovery-specific surgical overrides (Section 7.5).
    let after_recovery = apply_recovery_env_overrides(&after_profile, &req.recovery_mode, &exe_parent_dir)?;

    // 8. Apply per-launch request overlays.
    let mut final_snapshot = after_recovery
        .with_overlays(&req.extra_env_overlays, EnvSource::RecoveryOverride)
        .map_err(|e| LaunchError::EnvironmentError {
            message: e.to_string(),
            native: None,
        })?;

    // 8b. Apply lightweight, non-intrusive Shell Integration (OSC 7 / 9;9 / 133) when enabled
    // and not in a diagnostic recovery mode. Never alters user shell profile files.
    let integration_allowed = matches!(
        req.recovery_mode,
        None | Some(RecoveryMode::RetryOriginal)
    );
    let mut isolated_history_applied = false;
    if integration_allowed {
        if let (Some(ref hist_base), Some(ref pane_id)) = (&req.history_dir, &req.pane_id) {
            if !pane_id.trim().is_empty() {
                isolated_history_applied = apply_isolated_history(
                    req.profile.shell,
                    hist_base,
                    pane_id,
                    &mut final_snapshot,
                );
            }
        }
    }
    if !isolated_history_applied {
        // Never leak a parent terminal's TCOSMOS_HISTFILE when isolated history is disabled or in recovery mode.
        if let Ok(updated) = final_snapshot.with_overlays(
            &[EnvOverlayOp::Remove {
                name: "TCOSMOS_HISTFILE".to_string(),
            }],
            EnvSource::ProfileOverride,
        ) {
            final_snapshot = updated;
        }
    }
    if integration_allowed {
        if let Some(ref integration_dir) = req.shell_integration_dir {
            apply_shell_integration(
                req.profile.shell,
                integration_dir,
                &mut args,
                &mut final_snapshot,
                &mut warnings,
            );
        } else if isolated_history_applied {
            apply_history_only_hook(req.profile.shell, &mut args);
        }
    }

    // 9. Measure environment diagnostics (redacted; never exposes raw values).
    let env_diagnostics = inspect_environment(&final_snapshot, Some(req.profile.shell), false, false);
    warnings.extend(env_diagnostics.warnings.iter().cloned());

    let resolved_cwd_display = host_cwd.to_string_lossy().into_owned();
    let spec = LaunchSpec {
        executable,
        arguments: args.into_iter().map(OsString::from).collect(),
        host_cwd,
        environment_pairs: final_snapshot.to_native_pairs(),
        size,
        session_policy: req.session_policy.clone(),
        shell_kind: req.profile.shell,
    };

    Ok(LaunchPlan {
        spec,
        effective_env_mode,
        env_diagnostics,
        resolved_cwd_display,
        cwd_fallback_notice,
        warnings,
    })
}

pub fn capture_base_environment(
    mode: EnvironmentBaseMode,
    extra_minimal_path_dirs: &[PathBuf],
) -> Result<EnvironmentSnapshot, LaunchError> {
    #[cfg(windows)]
    {
        match mode {
            EnvironmentBaseMode::Inherit => platform_windows::capture_inherited_environment(),
            EnvironmentBaseMode::Fresh => platform_windows::capture_fresh_login_environment(),
            EnvironmentBaseMode::Minimal => {
                platform_windows::build_minimal_environment(extra_minimal_path_dirs)
            }
        }
    }
    #[cfg(not(windows))]
    {
        let _ = extra_minimal_path_dirs;
        let pairs: Vec<terminal_core::NativeEnvPair> = std::env::vars_os()
            .map(|(name, value)| terminal_core::NativeEnvPair { name, value })
            .collect();
        Ok(EnvironmentSnapshot::from_native_pairs(
            mode,
            EnvSource::Inherited,
            pairs,
        ))
    }
}

fn apply_recovery_env_overrides(
    snap: &EnvironmentSnapshot,
    recovery: &Option<RecoveryMode>,
    extra_dirs: &[PathBuf],
) -> Result<EnvironmentSnapshot, LaunchError> {
    match recovery {
        Some(RecoveryMode::StripPsModulePath) => snap
            .with_overlays(
                &[EnvOverlayOp::Remove {
                    name: "PSModulePath".to_string(),
                }],
                EnvSource::RecoveryOverride,
            )
            .map_err(|e| LaunchError::EnvironmentError {
                message: e.to_string(),
                native: None,
            }),
        Some(RecoveryMode::MinimalPath) => {
            let min_env = capture_base_environment(EnvironmentBaseMode::Minimal, extra_dirs)?;
            let min_path = min_env
                .get_value_lossy("PATH")
                .unwrap_or_default();
            snap.with_overlays(
                &[EnvOverlayOp::Set {
                    name: "PATH".to_string(),
                    value: min_path,
                }],
                EnvSource::RecoveryOverride,
            )
            .map_err(|e| LaunchError::EnvironmentError {
                message: e.to_string(),
                native: None,
            })
        }
        _ => Ok(snap.clone()),
    }
}

fn resolve_executable_path(profile: &Profile) -> Result<PathBuf, LaunchError> {
    match &profile.executable {
        ProfileExecutable::Explicit { path } => Ok(PathBuf::from(path)),
        ProfileExecutable::Discovered { provider } => {
            if let Some(ref discovered) = profile.discovered_path {
                return Ok(PathBuf::from(discovered));
            }
            Err(LaunchError::ExecutableNotFound {
                path: format!("discovered provider '{provider}' (not installed or unavailable)"),
            })
        }
    }
}

fn resolve_host_cwd(
    profile: &Profile,
    override_cwd: Option<&str>,
) -> Result<(PathBuf, Option<String>), LaunchError> {
    #[cfg(windows)]
    let home = platform_windows::get_user_home_directory();
    #[cfg(not(windows))]
    let home = std::env::current_dir().unwrap_or_else(|_| PathBuf::from("."));

    let desired = if let Some(ov) = override_cwd {
        if !ov.trim().is_empty() {
            Some(PathBuf::from(ov.trim()))
        } else {
            None
        }
    } else {
        match &profile.cwd {
            ProfileCwd::Home => None,
            ProfileCwd::Explicit { path } if !path.trim().is_empty() => Some(PathBuf::from(path.trim())),
            ProfileCwd::Explicit { .. } | ProfileCwd::Wsl { .. } => None,
        }
    };

    let Some(candidate) = desired else {
        return Ok((home, None));
    };

    // CMD does not normally support UNC paths as current directory (Section 9).
    let candidate_str = candidate.to_string_lossy();
    if profile.shell == ShellKind::Cmd && candidate_str.starts_with(r"\\") {
        let notice = format!(
            "CMD does not natively support UNC working directory '{}'; fell back to home directory '{}'. Use PowerShell or explicit `pushd` for UNC shares.",
            candidate.display(),
            home.display()
        );
        return Ok((home, Some(notice)));
    }

    #[cfg(windows)]
    let check = platform_windows::validate_directory_bounded(&candidate, Duration::from_millis(1500));
    #[cfg(not(windows))]
    let check = if candidate.is_dir() {
        Ok(())
    } else {
        Err("Directory does not exist".to_string())
    };

    match check {
        Ok(()) => Ok((candidate, None)),
        Err(reason) => {
            let notice = format!(
                "Requested working directory '{}' unavailable ({reason}); fell back to home directory '{}'.",
                candidate.display(),
                home.display()
            );
            Ok((home, Some(notice)))
        }
    }
}

fn apply_isolated_history(
    shell: ShellKind,
    base_dir: &std::path::Path,
    pane_id: &str,
    snapshot: &mut EnvironmentSnapshot,
) -> bool {
    let history_path = pane_history_file_path(base_dir, pane_id, shell);
    if let Some(parent) = history_path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }

    let overlays = match shell {
        ShellKind::PowerShell51 | ShellKind::PowerShell7 => vec![EnvOverlayOp::Set {
            name: "TCOSMOS_HISTFILE".to_string(),
            value: history_path.to_string_lossy().into_owned(),
        }],
        ShellKind::GitBash => {
            let msys = windows_path_to_msys(&history_path);
            vec![
                EnvOverlayOp::Set {
                    name: "TCOSMOS_HISTFILE".to_string(),
                    value: msys.clone(),
                },
                EnvOverlayOp::Set {
                    name: "HISTFILE".to_string(),
                    value: msys,
                },
            ]
        }
        ShellKind::Cmd | ShellKind::Wsl | ShellKind::Custom => Vec::new(),
    };

    if !overlays.is_empty() {
        if let Ok(updated) = snapshot.with_overlays(&overlays, EnvSource::ProfileOverride) {
            *snapshot = updated;
            return true;
        }
    }
    false
}

fn has_conflicting_powershell_args(args: &[String]) -> bool {
    args.iter().any(|a| {
        let lower = a.to_ascii_lowercase();
        matches!(
            lower.as_str(),
            "-command"
                | "-c"
                | "-encodedcommand"
                | "-e"
                | "-ec"
                | "-file"
                | "-f"
                | "-noprofile"
                | "-nop"
        )
    })
}

/// Apply minimal PSReadLine per-pane history configuration when Shell Integration is disabled
/// so separate terminal history still works for PowerShell without installing OSC hooks.
fn apply_history_only_hook(shell: ShellKind, args: &mut Vec<String>) {
    if !matches!(shell, ShellKind::PowerShell51 | ShellKind::PowerShell7) {
        return;
    }
    if has_conflicting_powershell_args(args) {
        return;
    }
    if !args.iter().any(|a| a.eq_ignore_ascii_case("-NoExit")) {
        args.push("-NoExit".to_string());
    }
    args.push("-Command".to_string());
    args.push(
        "if ($env:TCOSMOS_HISTFILE -and (Get-Command Set-PSReadLineOption -ErrorAction SilentlyContinue)) { try { Set-PSReadLineOption -HistorySavePath $env:TCOSMOS_HISTFILE -HistorySaveStyle SaveIncrementally } catch {} }"
            .to_string(),
    );
}

fn apply_shell_integration(
    shell: ShellKind,
    integration_dir: &std::path::Path,
    args: &mut Vec<String>,
    snapshot: &mut EnvironmentSnapshot,
    warnings: &mut Vec<String>,
) {
    let mut env_overlays = vec![
        EnvOverlayOp::Set {
            name: "TERM_PROGRAM".to_string(),
            value: "tCosmos".to_string(),
        },
        EnvOverlayOp::Set {
            name: "TCOSMOS_SHELL_INTEGRATION".to_string(),
            value: "1".to_string(),
        },
    ];

    match shell {
        ShellKind::Cmd => {
            let has_non_interactive = args
                .iter()
                .any(|a| a.eq_ignore_ascii_case("/C") || a.eq_ignore_ascii_case("/K"));
            if !has_non_interactive {
                let existing = snapshot.get_value_lossy("PROMPT");
                let prompt_val = build_cmd_prompt_value(existing.as_deref());
                env_overlays.push(EnvOverlayOp::Set {
                    name: "PROMPT".to_string(),
                    value: prompt_val,
                });
            }
        }
        ShellKind::PowerShell51 | ShellKind::PowerShell7 => {
            if !has_conflicting_powershell_args(args) {
                match ensure_shell_integration_scripts(integration_dir) {
                    Ok(paths) => {
                        let escaped = paths
                            .powershell_script
                            .to_string_lossy()
                            .replace('\'', "''");
                        if !args.iter().any(|a| a.eq_ignore_ascii_case("-NoExit")) {
                            args.push("-NoExit".to_string());
                        }
                        args.push("-Command".to_string());
                        args.push(format!(
                            "try {{ . ([scriptblock]::Create([System.IO.File]::ReadAllText('{escaped}', [System.Text.Encoding]::UTF8))) }} catch {{}}"
                        ));
                    }
                    Err(err) => {
                        warnings.push(format!(
                            "Could not prepare PowerShell shell integration script: {err}"
                        ));
                    }
                }
            }
        }
        ShellKind::GitBash => {
            let has_conflicting = args.iter().any(|a| {
                matches!(
                    a.as_str(),
                    "-c" | "--norc" | "--noprofile" | "--rcfile" | "--init-file"
                )
            });
            if !has_conflicting {
                match ensure_shell_integration_scripts(integration_dir) {
                    Ok(paths) => {
                        let was_login = args.iter().any(|a| a == "--login" || a == "-l");
                        args.retain(|a| a != "--login" && a != "-l");
                        if !args.iter().any(|a| a == "-i" || a == "--interactive") {
                            args.push("-i".to_string());
                        }
                        args.insert(0, windows_path_to_msys(&paths.bash_script));
                        args.insert(0, "--rcfile".to_string());
                        if was_login {
                            env_overlays.push(EnvOverlayOp::Set {
                                name: "TCOSMOS_BASH_LOGIN".to_string(),
                                value: "1".to_string(),
                            });
                        }
                    }
                    Err(err) => {
                        warnings.push(format!(
                            "Could not prepare Git Bash shell integration script: {err}"
                        ));
                    }
                }
            }
        }
        ShellKind::Wsl | ShellKind::Custom => {}
    }

    if let Ok(updated) = snapshot.with_overlays(&env_overlays, EnvSource::ProfileOverride) {
        *snapshot = updated;
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeMap;
    use terminal_core::{
        ClosePolicy, ProfileAppearance, ProfileEnvironment, ShellIntegrationMode,
    };

    fn test_profile(shell: ShellKind) -> Profile {
        let exe = std::env::current_exe().expect("current_exe");
        Profile {
            schema_version: 1,
            id: "test.profile".into(),
            name: "Test Profile".into(),
            kind: "local".into(),
            shell,
            executable: ProfileExecutable::Explicit {
                path: exe.to_string_lossy().into_owned(),
            },
            args: vec![],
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

    fn env_value(plan: &LaunchPlan, key: &str) -> Option<String> {
        plan.spec
            .environment_pairs
            .iter()
            .find(|p| p.name.to_string_lossy().eq_ignore_ascii_case(key))
            .map(|p| p.value.to_string_lossy().into_owned())
    }

    #[test]
    fn powershell_isolated_history_works_with_and_without_shell_integration() {
        let tmp = std::env::temp_dir().join(format!("tcosmos_lp_hist_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&tmp);
        std::fs::create_dir_all(&tmp).unwrap();

        // Without shell integration, PowerShell still receives TCOSMOS_HISTFILE and history-only PSReadLine command.
        let plan_no_si = build_launch_plan(&LaunchRequest {
            profile: test_profile(ShellKind::PowerShell51),
            override_cwd: None,
            override_env_mode: Some(EnvironmentBaseMode::Minimal),
            extra_env_overlays: vec![],
            extra_args: vec![],
            recovery_mode: None,
            size: TerminalSize::default(),
            session_policy: SessionPolicy::default(),
            shell_integration_dir: None,
            pane_id: Some("pane-alpha".into()),
            history_dir: Some(tmp.clone()),
        })
        .expect("launch plan without shell integration");

        let hist_env = env_value(&plan_no_si, "TCOSMOS_HISTFILE").expect("TCOSMOS_HISTFILE set");
        assert!(hist_env.ends_with("pane-alpha.ps_history"), "got {hist_env}");
        let args: Vec<String> = plan_no_si
            .spec
            .arguments
            .iter()
            .map(|a| a.to_string_lossy().into_owned())
            .collect();
        assert!(args.iter().any(|a| a == "-NoExit"));
        assert!(args.iter().any(|a| a.contains("Set-PSReadLineOption")));

        // When isolated history is disabled, any inherited/extra TCOSMOS_HISTFILE is stripped.
        let plan_disabled = build_launch_plan(&LaunchRequest {
            profile: test_profile(ShellKind::PowerShell51),
            override_cwd: None,
            override_env_mode: Some(EnvironmentBaseMode::Minimal),
            extra_env_overlays: vec![EnvOverlayOp::Set {
                name: "TCOSMOS_HISTFILE".into(),
                value: r"C:\stale\pane.ps_history".into(),
            }],
            extra_args: vec![],
            recovery_mode: None,
            size: TerminalSize::default(),
            session_policy: SessionPolicy::default(),
            shell_integration_dir: None,
            pane_id: Some("pane-alpha".into()),
            history_dir: None,
        })
        .expect("launch plan with history disabled");

        assert!(env_value(&plan_disabled, "TCOSMOS_HISTFILE").is_none());

        let _ = std::fs::remove_dir_all(&tmp);
    }

    #[test]
    fn git_bash_sets_msys_histfile_per_pane() {
        let tmp = std::env::temp_dir().join(format!("tcosmos_lp_bash_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&tmp);
        std::fs::create_dir_all(&tmp).unwrap();

        let plan = build_launch_plan(&LaunchRequest {
            profile: test_profile(ShellKind::GitBash),
            override_cwd: None,
            override_env_mode: Some(EnvironmentBaseMode::Minimal),
            extra_env_overlays: vec![],
            extra_args: vec![],
            recovery_mode: None,
            size: TerminalSize::default(),
            session_policy: SessionPolicy::default(),
            shell_integration_dir: Some(tmp.clone()),
            pane_id: Some("pane-beta".into()),
            history_dir: Some(tmp.clone()),
        })
        .expect("git bash launch plan");

        let histfile = env_value(&plan, "HISTFILE").expect("HISTFILE set");
        let tc_hist = env_value(&plan, "TCOSMOS_HISTFILE").expect("TCOSMOS_HISTFILE set");
        assert_eq!(histfile, tc_hist);
        assert!(histfile.ends_with("/history/pane-beta.bash_history"), "got {histfile}");

        let _ = std::fs::remove_dir_all(&tmp);
    }
}
