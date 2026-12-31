mod updater;

use diagnostics::{
    format_redacted_failure_report, DiagnosticRecorder, DoctorProfileStatus, DoctorReport,
    EventCategory, EventLevel, LaunchFailureReport, RedactedFailureSummary,
};
use environment::{
    compare_environments, inspect_environment, EnvSource, EnvironmentDiagnosticReport,
    EnvironmentDiffReport,
};
use launch_planner::{capture_base_environment, LaunchRequest};
use persistence::StorageManager;
use serde::{Deserialize, Serialize};
use session_manager::{CreatedSessionInfo, SessionEvent, SessionManager};
use shell_adapters::{choose_default_profile, remove_pane_history_files, resolve_all_profiles};
use std::collections::BTreeMap;
use std::sync::{Arc, Mutex};
use tauri::ipc::Channel;
use tauri::{AppHandle, Manager, RunEvent, State, Window, WindowEvent};
use terminal_core::{
    AppSettings, CloseMode, EnvOverlayOp, EnvironmentBaseMode, PlatformCapabilities, Profile,
    PtyBackend, RecoveryMode, SessionPolicy, SubprocessInfo, TerminalSize, WorkspacesDocument,
};

pub struct AppState {
    pub session_manager: Arc<SessionManager>,
    pub storage: StorageManager,
    pub diagnostics: DiagnosticRecorder,
    pub profiles_cache: Mutex<Option<Vec<Profile>>>,
}

impl AppState {
    pub fn new() -> Self {
        let diagnostics = DiagnosticRecorder::default();
        let storage = StorageManager::default_app_storage(diagnostics.clone());
        #[cfg(windows)]
        let backend: Arc<dyn PtyBackend> = Arc::new(platform_windows::WindowsPtyBackend::new());
        let session_manager = Arc::new(SessionManager::new(backend, diagnostics.clone()));

        diagnostics.record(
            EventCategory::AppStart,
            EventLevel::Info,
            None,
            None,
            None,
            None,
            None,
            format!("tCosmos desktop v{} initialized", env!("CARGO_PKG_VERSION")),
            BTreeMap::new(),
        );

        Self {
            session_manager,
            storage,
            diagnostics,
            profiles_cache: Mutex::new(None),
        }
    }

    pub fn get_or_discover_profiles(&self, force_refresh: bool) -> Vec<Profile> {
        if !force_refresh {
            if let Ok(guard) = self.profiles_cache.lock() {
                if let Some(ref cached) = *guard {
                    return cached.clone();
                }
            }
        }
        let doc = self.storage.load_profiles().unwrap_or_default();
        let discovered = resolve_all_profiles(&doc);
        self.diagnostics.record(
            EventCategory::ShellDiscovery,
            EventLevel::Info,
            None,
            None,
            None,
            None,
            None,
            format!("Discovered {} shell profile(s)", discovered.len()),
            BTreeMap::new(),
        );
        if let Ok(mut guard) = self.profiles_cache.lock() {
            *guard = Some(discovered.clone());
        }
        discovered
    }
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ProfilesListResponse {
    pub profiles: Vec<Profile>,
    pub default_profile_id: Option<String>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CreateSessionRequest {
    pub profile_id: String,
    pub cwd: Option<String>,
    pub env_mode: Option<EnvironmentBaseMode>,
    #[serde(default)]
    pub extra_env_overlays: Vec<EnvOverlayOp>,
    #[serde(default)]
    pub extra_args: Vec<String>,
    pub recovery_mode: Option<RecoveryMode>,
    pub pane_id: Option<String>,
    pub cols: u16,
    pub rows: u16,
}

#[derive(Debug, Serialize)]
#[serde(tag = "status", rename_all = "camelCase")]
pub enum CreateSessionOutcome {
    Started { session: CreatedSessionInfo },
    Failed { report: LaunchFailureReport },
}

#[tauri::command]
fn app_capabilities(state: State<'_, AppState>) -> PlatformCapabilities {
    state.session_manager.capabilities()
}

#[tauri::command(async)]
fn profiles_list(state: State<'_, AppState>) -> Result<ProfilesListResponse, String> {
    let doc = state.storage.load_profiles().map_err(|e| e.to_string())?;
    let profiles = state.get_or_discover_profiles(false);
    let default_profile_id =
        choose_default_profile(&profiles, doc.default_profile_id.as_deref()).map(|p| p.id.clone());
    Ok(ProfilesListResponse {
        profiles,
        default_profile_id,
    })
}

#[tauri::command(async)]
fn profiles_refresh(state: State<'_, AppState>) -> Result<ProfilesListResponse, String> {
    let doc = state.storage.load_profiles().map_err(|e| e.to_string())?;
    let profiles = state.get_or_discover_profiles(true);
    let default_profile_id =
        choose_default_profile(&profiles, doc.default_profile_id.as_deref()).map(|p| p.id.clone());
    Ok(ProfilesListResponse {
        profiles,
        default_profile_id,
    })
}

#[tauri::command]
fn profiles_save(
    state: State<'_, AppState>,
    profile: Profile,
    set_as_default: Option<bool>,
) -> Result<ProfilesListResponse, String> {
    let mut doc = state.storage.load_profiles().map_err(|e| e.to_string())?;
    if profile.is_builtin {
        let override_json = serde_json::json!({
            "name": profile.name,
            "args": profile.args,
            "cwd": profile.cwd,
            "environment": profile.environment,
            "appearance": profile.appearance,
            "closePolicy": profile.close_policy,
        });
        doc.overrides.insert(profile.id.clone(), override_json);
    } else {
        if let Some(existing) = doc
            .custom_profiles
            .iter_mut()
            .find(|p| p.id == profile.id)
        {
            *existing = profile.clone();
        } else {
            doc.custom_profiles.push(profile.clone());
        }
    }
    if set_as_default.unwrap_or(false) {
        doc.default_profile_id = Some(profile.id.clone());
    }
    state.storage.save_profiles(&doc).map_err(|e| e.to_string())?;
    let profiles = state.get_or_discover_profiles(true);
    let default_profile_id =
        choose_default_profile(&profiles, doc.default_profile_id.as_deref()).map(|p| p.id.clone());
    Ok(ProfilesListResponse {
        profiles,
        default_profile_id,
    })
}

#[tauri::command]
fn profiles_delete(
    state: State<'_, AppState>,
    profile_id: String,
) -> Result<ProfilesListResponse, String> {
    let mut doc = state.storage.load_profiles().map_err(|e| e.to_string())?;
    let before = doc.custom_profiles.len();
    doc.custom_profiles.retain(|p| p.id != profile_id);
    if doc.custom_profiles.len() == before {
        // Built-in profile: clear overrides if present; otherwise hide it.
        if doc.overrides.remove(&profile_id).is_none()
            && !doc.hidden_builtin_ids.contains(&profile_id)
        {
            doc.hidden_builtin_ids.push(profile_id.clone());
        }
    }
    if doc.default_profile_id.as_deref() == Some(profile_id.as_str()) {
        doc.default_profile_id = None;
    }
    state.storage.save_profiles(&doc).map_err(|e| e.to_string())?;
    let profiles = state.get_or_discover_profiles(true);
    let default_profile_id =
        choose_default_profile(&profiles, doc.default_profile_id.as_deref()).map(|p| p.id.clone());
    Ok(ProfilesListResponse {
        profiles,
        default_profile_id,
    })
}

#[tauri::command]
fn sessions_create(
    window: Window,
    state: State<'_, AppState>,
    request: CreateSessionRequest,
    on_event: Channel<SessionEvent>,
) -> Result<CreateSessionOutcome, String> {
    let profiles = state.get_or_discover_profiles(false);
    let target_profile_id = match &request.recovery_mode {
        Some(RecoveryMode::AlternateProfile { profile_id }) => profile_id.clone(),
        _ => request.profile_id.clone(),
    };
    let profile = profiles
        .iter()
        .find(|p| p.id == target_profile_id)
        .cloned()
        .ok_or_else(|| format!("Profile '{target_profile_id}' not found"))?;

    let settings = state.storage.load_settings().unwrap_or_default();
    let shell_integration_dir = if settings.shell_integration_enabled {
        Some(state.storage.config_dir().to_path_buf())
    } else {
        None
    };
    let history_dir = if settings.separate_terminal_history {
        Some(state.storage.config_dir().to_path_buf())
    } else {
        None
    };

    let launch_req = LaunchRequest {
        profile,
        override_cwd: request.cwd,
        override_env_mode: request.env_mode,
        extra_env_overlays: request.extra_env_overlays,
        extra_args: request.extra_args,
        recovery_mode: request.recovery_mode,
        size: TerminalSize {
            cols: request.cols,
            rows: request.rows,
        },
        session_policy: SessionPolicy::default(),
        shell_integration_dir,
        pane_id: request.pane_id,
        history_dir,
    };

    let owner_window = window.label().to_string();
    let cb = Arc::new(move |ev: SessionEvent| {
        let _ = on_event.send(ev);
    });

    match state
        .session_manager
        .create_session(owner_window, launch_req, profiles, cb)
    {
        Ok(session) => Ok(CreateSessionOutcome::Started { session }),
        Err(report) => Ok(CreateSessionOutcome::Failed { report }),
    }
}

#[tauri::command]
fn sessions_input(
    window: Window,
    state: State<'_, AppState>,
    session_id: String,
    data: Vec<u8>,
) -> Result<(), String> {
    state
        .session_manager
        .write_input(window.label(), &session_id, data)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn sessions_resize(
    window: Window,
    state: State<'_, AppState>,
    session_id: String,
    cols: u16,
    rows: u16,
) -> Result<(), String> {
    state
        .session_manager
        .resize(window.label(), &session_id, TerminalSize { cols, rows })
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn sessions_ack(
    window: Window,
    state: State<'_, AppState>,
    session_id: String,
    processed_offset: u64,
) -> Result<(), String> {
    state
        .session_manager
        .ack_output(window.label(), &session_id, processed_offset)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn sessions_close(
    window: Window,
    state: State<'_, AppState>,
    session_id: String,
    mode: CloseMode,
) -> Result<(), String> {
    state
        .session_manager
        .close_session(window.label(), &session_id, mode)
        .map_err(|e| e.to_string())
}

#[tauri::command(async)]
fn sessions_snapshot_cwds(
    window: Window,
    state: State<'_, AppState>,
) -> std::collections::HashMap<String, terminal_core::CwdState> {
    state
        .session_manager
        .snapshot_window_cwds(window.label())
}

#[tauri::command(async)]
fn sessions_snapshot_subprocesses(
    window: Window,
    state: State<'_, AppState>,
) -> std::collections::HashMap<String, Vec<SubprocessInfo>> {
    state
        .session_manager
        .snapshot_window_subprocesses(window.label())
}

#[tauri::command(async)]
fn sessions_read_subprocess_output(
    window: Window,
    state: State<'_, AppState>,
    session_id: String,
    pid: u32,
) -> Result<Option<String>, String> {
    state
        .session_manager
        .read_subprocess_output_tail(window.label(), &session_id, pid)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn sessions_terminate_subprocess(
    window: Window,
    state: State<'_, AppState>,
    session_id: String,
    pid: u32,
) -> Result<(), String> {
    state
        .session_manager
        .terminate_subprocess(window.label(), &session_id, pid)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn history_cleanup_pane(state: State<'_, AppState>, pane_id: String) {
    remove_pane_history_files(state.storage.config_dir(), &pane_id);
}

#[tauri::command(async)]
fn diagnostics_inspect_environment(
    state: State<'_, AppState>,
    mode: EnvironmentBaseMode,
    profile_id: Option<String>,
    check_paths: Option<bool>,
    reveal_non_sensitive: Option<bool>,
) -> Result<EnvironmentDiagnosticReport, String> {
    let base = capture_base_environment(mode, &[]).map_err(|e| e.to_string())?;
    let profiles = state.get_or_discover_profiles(false);
    let profile = profile_id
        .as_deref()
        .and_then(|id| profiles.iter().find(|p| p.id == id));

    let effective = if let Some(p) = profile {
        base.with_overlays(&p.environment.overrides, EnvSource::ProfileOverride)
            .map_err(|e| e.to_string())?
    } else {
        base
    };

    Ok(inspect_environment(
        &effective,
        profile.map(|p| p.shell),
        check_paths.unwrap_or(false),
        reveal_non_sensitive.unwrap_or(false),
    ))
}

#[tauri::command(async)]
fn diagnostics_compare_environments(
    base_mode: EnvironmentBaseMode,
    target_mode: EnvironmentBaseMode,
) -> Result<EnvironmentDiffReport, String> {
    let base = capture_base_environment(base_mode, &[]).map_err(|e| e.to_string())?;
    let target = capture_base_environment(target_mode, &[]).map_err(|e| e.to_string())?;
    Ok(compare_environments(&base, &target))
}

#[tauri::command(async)]
fn diagnostics_doctor(
    app_handle: AppHandle,
    state: State<'_, AppState>,
    redacted: Option<bool>,
) -> DoctorReport {
    let is_redacted = redacted.unwrap_or(true);
    let caps = state.session_manager.capabilities();
    let profiles = state.get_or_discover_profiles(false);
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
                if is_redacted {
                    diagnostics::redact_path(exe, home.as_deref())
                } else {
                    exe.clone()
                }
            }),
            version: p.version.clone(),
            unavailable_reason: p.unavailable_reason.clone(),
        })
        .collect();

    let recent_failures = state
        .diagnostics
        .recent_failures(20)
        .into_iter()
        .map(|f| RedactedFailureSummary {
            session_id: f.session_id,
            profile_id: f.profile_id,
            shell: f.shell,
            stage: f.stage,
            exit_code: f.exit_code,
            findings_count: f.environment_findings.len(),
            native_code: f.native_error.and_then(|n| n.os_code),
            occurred_at: f.occurred_at,
        })
        .collect();

    DoctorReport {
        app_name: "tCosmos".to_string(),
        app_version: app_handle.package_info().version.to_string(),
        generated_at: chrono::Utc::now(),
        redacted: is_redacted,
        capabilities: caps,
        discovered_profiles,
        recent_failures,
        recent_events: state.diagnostics.recent_events(80),
        notes: vec![
            "Doctor checks are read-only and never alter registry keys, PATH, or shell profiles.".to_string(),
            "Shells launch directly via native Win32 ConPTY with isolated per-child UTF-16 environment blocks.".to_string(),
            "Missing optional integrations (e.g. ~/.ssh/config or WSL) never block local terminals.".to_string(),
        ],
    }
}

#[tauri::command]
fn diagnostics_format_redacted_failure(
    report: LaunchFailureReport,
    include_startup_output: Option<bool>,
) -> String {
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
    format_redacted_failure_report(&report, home.as_deref(), include_startup_output.unwrap_or(false))
}

#[tauri::command]
fn workspaces_load(state: State<'_, AppState>) -> Result<WorkspacesDocument, String> {
    state.storage.load_workspaces().map_err(|e| e.to_string())
}

#[tauri::command]
fn workspaces_save(
    state: State<'_, AppState>,
    doc: WorkspacesDocument,
) -> Result<(), String> {
    state
        .storage
        .save_workspaces(&doc)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn settings_load(state: State<'_, AppState>) -> Result<AppSettings, String> {
    state.storage.load_settings().map_err(|e| e.to_string())
}

#[tauri::command]
fn settings_save(state: State<'_, AppState>, settings: AppSettings) -> Result<(), String> {
    state
        .storage
        .save_settings(&settings)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn window_set_appearance(
    window: Window,
    app_opacity: f32,
    backdrop_effect: String,
) -> Result<(), String> {
    apply_native_window_appearance(&window, app_opacity, &backdrop_effect)
}

#[cfg(windows)]
fn apply_native_window_appearance(
    window: &Window,
    app_opacity: f32,
    backdrop_effect: &str,
) -> Result<(), String> {
    use std::ffi::c_void;
    use tauri::window::{Color, Effect, EffectState, EffectsBuilder};
    use windows::Win32::Foundation::{COLORREF, HWND};
    use windows::Win32::Graphics::Dwm::{
        DwmExtendFrameIntoClientArea, DwmSetWindowAttribute, DWMWA_USE_IMMERSIVE_DARK_MODE,
    };
    use windows::Win32::UI::Controls::MARGINS;
    use windows::Win32::UI::WindowsAndMessaging::{
        GetWindowLongW, SetLayeredWindowAttributes, SetWindowLongW, GWL_EXSTYLE, LWA_ALPHA,
        WS_EX_LAYERED,
    };

    let raw_hwnd = window.hwnd().map_err(|e| e.to_string())?;
    let hwnd = HWND(raw_hwnd.0 as *mut c_void);
    let clamped_opacity = app_opacity.clamp(0.4, 1.0);

    // Use Tauri 2's built-in Windows 11 vibrancy engine (`window-vibrancy`) for crisp Acrylic/Mica/Tabbed blur.
    let effects_cfg = match backdrop_effect {
        "acrylic" => Some(
            EffectsBuilder::new()
                .effect(Effect::Acrylic)
                .state(EffectState::Active)
                // Subtle dark tint with low alpha so per-terminal color profiles shine cleanly over frosted blur.
                .color(Color(11, 15, 23, 28))
                .build(),
        ),
        "mica" => Some(
            EffectsBuilder::new()
                .effect(Effect::Mica)
                .state(EffectState::Active)
                .build(),
        ),
        "tabbed" => Some(
            EffectsBuilder::new()
                .effect(Effect::Tabbed)
                .state(EffectState::Active)
                .build(),
        ),
        _ => None,
    };

    let _ = window.set_effects(effects_cfg);

    unsafe {
        // Keep immersive dark title bar enabled on Windows 11.
        let dark_mode: i32 = 1;
        let _ = DwmSetWindowAttribute(
            hwnd,
            DWMWA_USE_IMMERSIVE_DARK_MODE,
            &dark_mode as *const _ as *const c_void,
            std::mem::size_of::<i32>() as u32,
        );

        // Always keep sheet-of-glass margins (-1) AFTER set_effects so WebView2's per-pixel
        // alpha channel stays composited against the real desktop / DWM backdrop instead of solid black.
        let glass_margins = MARGINS {
            cxLeftWidth: -1,
            cxRightWidth: -1,
            cyTopHeight: -1,
            cyBottomHeight: -1,
        };
        let _ = DwmExtendFrameIntoClientArea(hwnd, &glass_margins);

        // Clear WS_EX_LAYERED unless user explicitly wants whole-window alpha fade,
        // because WS_EX_LAYERED disables Windows 11 DWM Acrylic/Mica blur.
        let ex_style = GetWindowLongW(hwnd, GWL_EXSTYLE);
        if clamped_opacity < 0.995 && backdrop_effect == "none" {
            if (ex_style & (WS_EX_LAYERED.0 as i32)) == 0 {
                SetWindowLongW(hwnd, GWL_EXSTYLE, ex_style | (WS_EX_LAYERED.0 as i32));
            }
            let alpha = (clamped_opacity * 255.0).round().clamp(100.0, 255.0) as u8;
            let _ = SetLayeredWindowAttributes(hwnd, COLORREF(0), alpha, LWA_ALPHA);
        } else if (ex_style & (WS_EX_LAYERED.0 as i32)) != 0 {
            let _ = SetLayeredWindowAttributes(hwnd, COLORREF(0), 255, LWA_ALPHA);
            SetWindowLongW(hwnd, GWL_EXSTYLE, ex_style & !(WS_EX_LAYERED.0 as i32));
        }
    }

    Ok(())
}

#[cfg(not(windows))]
fn apply_native_window_appearance(
    _window: &Window,
    _app_opacity: f32,
    _backdrop_effect: &str,
) -> Result<(), String> {
    Ok(())
}

pub fn run() {
    let app_state = AppState::new();
    let initial_settings = app_state.storage.load_settings().unwrap_or_default();
    let app = tauri::Builder::default()
        .manage(app_state)
        .manage(updater::UpdaterState::default())
        .setup(move |app| {
            if let Some(win) = app.get_webview_window("main") {
                let raw_win = win.as_ref().window();
                let _ = apply_native_window_appearance(
                    &raw_win,
                    initial_settings.app_opacity,
                    &initial_settings.backdrop_effect,
                );
            }
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            app_capabilities,
            profiles_list,
            profiles_refresh,
            profiles_save,
            profiles_delete,
            sessions_create,
            sessions_input,
            sessions_resize,
            sessions_ack,
            sessions_close,
            sessions_snapshot_cwds,
            sessions_snapshot_subprocesses,
            sessions_read_subprocess_output,
            sessions_terminate_subprocess,
            history_cleanup_pane,
            diagnostics_inspect_environment,
            diagnostics_compare_environments,
            diagnostics_doctor,
            diagnostics_format_redacted_failure,
            workspaces_load,
            workspaces_save,
            settings_load,
            settings_save,
            window_set_appearance,
            updater::updater_app_version,
            updater::updater_check,
            updater::updater_install_and_restart,
        ])
        .on_window_event(|window, event| {
            if let WindowEvent::Destroyed = event {
                let state = window.state::<AppState>();
                state
                    .session_manager
                    .close_window_sessions(window.label(), CloseMode::Graceful);
            }
        })
        .build(tauri::generate_context!())
        .expect("error while building tCosmos desktop application");

    app.run(|app_handle, event| {
        if let RunEvent::Exit = event {
            let state = app_handle.state::<AppState>();
            state.session_manager.close_all_sessions(CloseMode::Graceful);
        }
    });
}
