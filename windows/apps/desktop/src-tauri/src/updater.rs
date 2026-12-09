use serde::{Deserialize, Serialize};
use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tauri::ipc::Channel;
use tauri::{AppHandle, State};

const REPO_OWNER: &str = "stoicul";
const REPO_NAME: &str = "tcosmos";
const TAG_PREFIX: &str = "windows-v";

#[cfg(windows)]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;
#[cfg(windows)]
const CREATE_NEW_PROCESS_GROUP: u32 = 0x0000_0200;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub struct SemVer {
    pub major: u64,
    pub minor: u64,
    pub patch: u64,
}

impl SemVer {
    pub fn parse(raw: &str) -> Option<Self> {
        let mut s = raw.trim();
        for prefix in ["windows-v", "macos-v", "windows-", "macos-", "v", "V"] {
            if let Some(rest) = s.strip_prefix(prefix) {
                s = rest;
                break;
            }
        }
        if let Some((core, _)) = s.split_once('-') {
            s = core;
        }
        if let Some((core, _)) = s.split_once('+') {
            s = core;
        }
        let parts: Vec<&str> = s.split('.').collect();
        if parts.len() < 2 || parts.len() > 3 {
            return None;
        }
        let major = parts[0].parse::<u64>().ok()?;
        let minor = parts[1].parse::<u64>().ok()?;
        let patch = if parts.len() == 3 {
            parts[2].parse::<u64>().ok()?
        } else {
            0
        };
        Some(Self {
            major,
            minor,
            patch,
        })
    }
}

#[derive(Debug, Clone, Deserialize)]
pub struct GitHubReleaseAsset {
    pub name: String,
    pub browser_download_url: String,
    #[serde(default)]
    pub size: u64,
}

#[derive(Debug, Clone, Deserialize)]
pub struct GitHubRelease {
    pub tag_name: String,
    #[allow(dead_code)]
    #[serde(default)]
    pub name: Option<String>,
    #[serde(default)]
    pub body: Option<String>,
    #[serde(default)]
    pub draft: bool,
    #[serde(default)]
    pub prerelease: bool,
    #[serde(default)]
    pub html_url: String,
    #[serde(default)]
    pub assets: Vec<GitHubReleaseAsset>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct AvailableRelease {
    pub version: String,
    pub tag_name: String,
    pub release_notes: String,
    pub html_url: String,
    pub asset_name: String,
    pub download_url: String,
    pub asset_size: u64,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct UpdateCheckResult {
    pub current_version: String,
    pub available_release: Option<AvailableRelease>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(tag = "stage", rename_all = "camelCase")]
pub enum UpdateProgressEvent {
    Downloading { progress: Option<f64> },
    Extracting,
    Installing,
}

#[derive(Default)]
struct UpdaterCache {
    etag: Option<String>,
    releases: Vec<GitHubRelease>,
}

#[derive(Default)]
pub struct UpdaterState {
    cache: Arc<Mutex<UpdaterCache>>,
}

pub fn select_latest_windows_release(
    releases: &[GitHubRelease],
    current_version: &str,
) -> Option<AvailableRelease> {
    let current = SemVer::parse(current_version).unwrap_or(SemVer {
        major: 0,
        minor: 0,
        patch: 0,
    });

    let mut best: Option<(SemVer, AvailableRelease)> = None;

    for rel in releases {
        if rel.draft || rel.prerelease {
            continue;
        }
        if !rel.tag_name.starts_with(TAG_PREFIX) {
            continue;
        }
        let Some(ver) = SemVer::parse(&rel.tag_name) else {
            continue;
        };
        if ver <= current {
            continue;
        }
        let Some(asset) = pick_windows_asset(&rel.assets) else {
            continue;
        };

        let candidate = AvailableRelease {
            version: format!("{}.{}.{}", ver.major, ver.minor, ver.patch),
            tag_name: rel.tag_name.clone(),
            release_notes: rel.body.clone().unwrap_or_default().trim().to_string(),
            html_url: rel.html_url.clone(),
            asset_name: asset.name.clone(),
            download_url: asset.browser_download_url.clone(),
            asset_size: asset.size,
        };

        match &best {
            Some((best_ver, _)) if ver <= *best_ver => {}
            _ => best = Some((ver, candidate)),
        }
    }

    best.map(|(_, rel)| rel)
}

fn pick_windows_asset(assets: &[GitHubReleaseAsset]) -> Option<&GitHubReleaseAsset> {
    let valid: Vec<&GitHubReleaseAsset> = assets
        .iter()
        .filter(|a| !a.browser_download_url.is_empty())
        .collect();

    if let Some(exe) = valid
        .iter()
        .copied()
        .find(|a| a.name.eq_ignore_ascii_case("tcosmos-desktop.exe"))
    {
        return Some(exe);
    }
    if let Some(exe) = valid
        .iter()
        .copied()
        .find(|a| a.name.to_ascii_lowercase().ends_with(".exe"))
    {
        return Some(exe);
    }
    if let Some(zip) = valid.iter().copied().find(|a| {
        let lower = a.name.to_ascii_lowercase();
        lower.ends_with(".zip") && (lower.contains("windows") || lower.contains("x64"))
    }) {
        return Some(zip);
    }
    valid
        .into_iter()
        .find(|a| a.name.to_ascii_lowercase().ends_with(".zip"))
}

fn curl_executable() -> PathBuf {
    if let Ok(sys_root) = std::env::var("SystemRoot") {
        let p = PathBuf::from(sys_root).join("System32").join("curl.exe");
        if p.exists() {
            return p;
        }
    }
    PathBuf::from("curl.exe")
}

fn powershell_executable() -> PathBuf {
    if let Ok(sys_root) = std::env::var("SystemRoot") {
        let p = PathBuf::from(sys_root)
            .join("System32")
            .join("WindowsPowerShell")
            .join("v1.0")
            .join("powershell.exe");
        if p.exists() {
            return p;
        }
    }
    PathBuf::from("powershell.exe")
}

fn apply_hidden_flags(cmd: &mut Command, detached: bool) {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        // Never combine CREATE_NO_WINDOW with DETACHED_PROCESS: Windows PowerShell 5.1
        // exits immediately with status 0 without executing its script when DETACHED_PROCESS is set.
        let flags = if detached {
            CREATE_NO_WINDOW | CREATE_NEW_PROCESS_GROUP
        } else {
            CREATE_NO_WINDOW
        };
        cmd.creation_flags(flags);
    }
    #[cfg(not(windows))]
    {
        let _ = (cmd, detached);
    }
}

fn extract_etag(headers_text: &str) -> Option<String> {
    for line in headers_text.lines() {
        let trimmed = line.trim();
        if trimmed.len() > 5 && trimmed[..5].eq_ignore_ascii_case("etag:") {
            let val = trimmed[5..].trim();
            if !val.is_empty() {
                return Some(val.to_string());
            }
        }
    }
    None
}

fn fetch_releases(
    cache: &Arc<Mutex<UpdaterCache>>,
    current_version: &str,
    force: bool,
) -> Result<Vec<GitHubRelease>, String> {
    let url = format!(
        "https://api.github.com/repos/{REPO_OWNER}/{REPO_NAME}/releases?per_page=30"
    );

    let cached_etag = if force {
        None
    } else {
        cache.lock().ok().and_then(|g| g.etag.clone())
    };

    let temp_dir = std::env::temp_dir().join(format!("tcosmos-check-{}", uuid::Uuid::new_v4()));
    fs::create_dir_all(&temp_dir).map_err(|e| format!("Failed to create temp dir: {e}"))?;
    let body_path = temp_dir.join("releases.json");
    let headers_path = temp_dir.join("headers.txt");

    let mut cmd = Command::new(curl_executable());
    cmd.args([
        "-sSL",
        "--connect-timeout",
        "10",
        "--max-time",
        "20",
        "-H",
        "Accept: application/vnd.github+json",
        "-A",
        &format!("tCosmos-Windows/{current_version}"),
        "-D",
    ])
    .arg(&headers_path)
    .arg("-o")
    .arg(&body_path)
    .args(["-w", "%{http_code}"]);

    if let Some(ref etag) = cached_etag {
        cmd.args(["-H", &format!("If-None-Match: {etag}")]);
    }
    cmd.arg(&url);
    cmd.stdin(Stdio::null());
    cmd.stderr(Stdio::piped());
    apply_hidden_flags(&mut cmd, false);

    let output = cmd.output().map_err(|e| {
        let _ = fs::remove_dir_all(&temp_dir);
        format!("Failed to launch curl.exe: {e}")
    })?;

    let status_str = String::from_utf8_lossy(&output.stdout).trim().to_string();
    let status_code = status_str.parse::<u16>().unwrap_or(0);
    let headers_text = fs::read_to_string(&headers_path).unwrap_or_default();
    let body_bytes = fs::read(&body_path).unwrap_or_default();
    let _ = fs::remove_dir_all(&temp_dir);

    if !output.status.success() && status_code == 0 {
        let stderr = String::from_utf8_lossy(&output.stderr).trim().to_string();
        return Err(if stderr.is_empty() {
            "Network request failed while checking for updates".to_string()
        } else {
            stderr
        });
    }

    if status_code == 304 {
        let cached = cache
            .lock()
            .map(|g| g.releases.clone())
            .unwrap_or_default();
        return Ok(cached);
    }

    if !(200..300).contains(&status_code) {
        return Err(format!("GitHub Releases returned HTTP {status_code}"));
    }

    let releases: Vec<GitHubRelease> = serde_json::from_slice(&body_bytes)
        .map_err(|e| format!("Failed to parse GitHub Releases JSON: {e}"))?;

    if let Ok(mut guard) = cache.lock() {
        if let Some(new_etag) = extract_etag(&headers_text) {
            guard.etag = Some(new_etag);
        }
        guard.releases = releases.clone();
    }

    Ok(releases)
}

fn verify_pe_executable(path: &Path) -> Result<(), String> {
    let meta = fs::metadata(path)
        .map_err(|e| format!("Downloaded binary could not be inspected: {e}"))?;
    if meta.len() < 100_000 {
        return Err(format!(
            "Downloaded binary is unexpectedly small ({} bytes)",
            meta.len()
        ));
    }
    let mut file = fs::File::open(path)
        .map_err(|e| format!("Failed to open downloaded binary: {e}"))?;
    let mut magic = [0u8; 2];
    file.read_exact(&mut magic)
        .map_err(|e| format!("Failed to read executable header: {e}"))?;
    if &magic != b"MZ" {
        return Err("Downloaded file is not a valid Windows executable".to_string());
    }
    Ok(())
}

fn find_exe_in_dir(dir: &Path) -> Option<PathBuf> {
    let preferred = dir.join("tcosmos-desktop.exe");
    if preferred.is_file() {
        return Some(preferred);
    }
    let entries = fs::read_dir(dir).ok()?;
    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_file()
            && path
                .extension()
                .and_then(|e| e.to_str())
                .is_some_and(|e| e.eq_ignore_ascii_case("exe"))
        {
            return Some(path);
        }
        if path.is_dir() {
            if let Some(nested) = find_exe_in_dir(&path) {
                return Some(nested);
            }
        }
    }
    None
}

fn download_and_prepare_exe(
    release: &AvailableRelease,
    current_version: &str,
    on_progress: &Channel<UpdateProgressEvent>,
) -> Result<(PathBuf, PathBuf), String> {
    let work_dir = std::env::temp_dir().join(format!("tcosmos-update-{}", uuid::Uuid::new_v4()));
    fs::create_dir_all(&work_dir).map_err(|e| format!("Failed to create staging dir: {e}"))?;

    let download_path = work_dir.join(&release.asset_name);

    let mut cmd = Command::new(curl_executable());
    cmd.args([
        "-fSL",
        "--connect-timeout",
        "15",
        "--max-time",
        "300",
        "-A",
        &format!("tCosmos-Windows/{current_version}"),
        "-o",
    ])
    .arg(&download_path)
    .arg(&release.download_url);
    cmd.stdin(Stdio::null());
    cmd.stdout(Stdio::null());
    cmd.stderr(Stdio::piped());
    apply_hidden_flags(&mut cmd, false);

    let mut child = cmd
        .spawn()
        .map_err(|e| format!("Failed to launch download process: {e}"))?;

    let start = Instant::now();
    loop {
        if let Some(status) = child
            .try_wait()
            .map_err(|e| format!("Failed waiting for download: {e}"))?
        {
            if !status.success() {
                let output = child.wait_with_output().ok();
                let stderr = output
                    .map(|o| String::from_utf8_lossy(&o.stderr).trim().to_string())
                    .unwrap_or_default();
                let _ = fs::remove_dir_all(&work_dir);
                return Err(if stderr.is_empty() {
                    format!("Download failed with exit status {status}")
                } else {
                    format!("Download failed: {stderr}")
                });
            }
            break;
        }

        if start.elapsed() > Duration::from_secs(310) {
            let _ = child.kill();
            let _ = child.wait();
            let _ = fs::remove_dir_all(&work_dir);
            return Err("Update download timed out".to_string());
        }

        let progress = fs::metadata(&download_path).ok().and_then(|m| {
            if release.asset_size > 0 {
                Some((m.len() as f64 / release.asset_size as f64).clamp(0.0, 0.99))
            } else {
                None
            }
        });
        let _ = on_progress.send(UpdateProgressEvent::Downloading { progress });
        std::thread::sleep(Duration::from_millis(150));
    }

    let _ = on_progress.send(UpdateProgressEvent::Downloading {
        progress: Some(1.0),
    });

    let staged_exe = if release.asset_name.to_ascii_lowercase().ends_with(".zip") {
        let _ = on_progress.send(UpdateProgressEvent::Extracting);
        let extract_dir = work_dir.join("extracted");
        fs::create_dir_all(&extract_dir)
            .map_err(|e| format!("Failed to create extract dir: {e}"))?;

        let mut unzip = Command::new(powershell_executable());
        unzip
            .args([
                "-NoProfile",
                "-NonInteractive",
                "-WindowStyle",
                "Hidden",
                "-ExecutionPolicy",
                "Bypass",
                "-Command",
                "Expand-Archive -LiteralPath $env:TCOSMOS_ZIP -DestinationPath $env:TCOSMOS_DEST -Force",
            ])
            .env("TCOSMOS_ZIP", &download_path)
            .env("TCOSMOS_DEST", &extract_dir)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::piped());
        apply_hidden_flags(&mut unzip, false);

        let unzip_out = unzip
            .output()
            .map_err(|e| format!("Failed to run Expand-Archive: {e}"))?;
        if !unzip_out.status.success() {
            let err = String::from_utf8_lossy(&unzip_out.stderr).trim().to_string();
            let _ = fs::remove_dir_all(&work_dir);
            return Err(format!("Failed to extract update archive: {err}"));
        }

        find_exe_in_dir(&extract_dir).ok_or_else(|| {
            let _ = fs::remove_dir_all(&work_dir);
            format!("Could not find tcosmos-desktop.exe inside {}", release.asset_name)
        })?
    } else {
        download_path
    };

    if let Err(err) = verify_pe_executable(&staged_exe) {
        let _ = fs::remove_dir_all(&work_dir);
        return Err(err);
    }

    Ok((work_dir, staged_exe))
}

fn spawn_windows_relaunch_helper(work_dir: &Path, staged_exe: &Path) -> Result<(), String> {
    let target_exe = std::env::current_exe()
        .map_err(|e| format!("Failed to locate current executable: {e}"))?;

    let script_path = work_dir.join("apply-update.ps1");
    let script_contents = r#"param(
    [Parameter(Mandatory=$true)][int]$PidToWait,
    [Parameter(Mandatory=$true)][string]$SourceExe,
    [Parameter(Mandatory=$true)][string]$TargetExe,
    [Parameter(Mandatory=$true)][string]$WorkDir
)
for ($i = 0; $i -lt 300; $i++) {
    if (-not (Get-Process -Id $PidToWait -ErrorAction SilentlyContinue)) { break }
    Start-Sleep -Milliseconds 100
}
$backup = "$TargetExe.bak"
$installed = $false
$lastError = $null
for ($i = 0; $i -lt 25; $i++) {
    try {
        if (Test-Path -LiteralPath $backup) { Remove-Item -LiteralPath $backup -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $TargetExe) { Move-Item -LiteralPath $TargetExe -Destination $backup -Force }
        Move-Item -LiteralPath $SourceExe -Destination $TargetExe -Force
        if (Test-Path -LiteralPath $backup) { Remove-Item -LiteralPath $backup -Force -ErrorAction SilentlyContinue }
        $installed = $true
        break
    } catch {
        $lastError = $_.Exception.Message
        Start-Sleep -Milliseconds 200
    }
}
if (-not $installed) {
    if ((Test-Path -LiteralPath $backup) -and (-not (Test-Path -LiteralPath $TargetExe))) {
        Move-Item -LiteralPath $backup -Destination $TargetExe -Force -ErrorAction SilentlyContinue
    }
    if ($lastError) {
        Set-Content -LiteralPath (Join-Path $WorkDir "update-error.log") -Value $lastError -ErrorAction SilentlyContinue
    }
    exit 1
}
$targetDir = Split-Path -Parent $TargetExe
Start-Process -FilePath $TargetExe -WorkingDirectory $targetDir
Remove-Item -LiteralPath $WorkDir -Recurse -Force -ErrorAction SilentlyContinue
"#;

    fs::write(&script_path, script_contents)
        .map_err(|e| format!("Failed to write update helper script: {e}"))?;

    let pid = std::process::id();
    let mut cmd = Command::new(powershell_executable());
    cmd.args([
        "-NoProfile",
        "-NonInteractive",
        "-WindowStyle",
        "Hidden",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
    ])
    .arg(&script_path)
    .args(["-PidToWait", &pid.to_string()])
    .arg("-SourceExe")
    .arg(staged_exe)
    .arg("-TargetExe")
    .arg(&target_exe)
    .arg("-WorkDir")
    .arg(work_dir)
    .stdin(Stdio::null())
    .stdout(Stdio::null())
    .stderr(Stdio::null());
    apply_hidden_flags(&mut cmd, true);

    cmd.spawn()
        .map_err(|e| format!("Failed to launch update helper: {e}"))?;
    Ok(())
}

#[tauri::command]
pub fn updater_app_version(app_handle: AppHandle) -> String {
    app_handle.package_info().version.to_string()
}

#[tauri::command]
pub async fn updater_check(
    app_handle: AppHandle,
    state: State<'_, UpdaterState>,
    force: Option<bool>,
) -> Result<UpdateCheckResult, String> {
    let current_version = app_handle.package_info().version.to_string();
    let force_refresh = force.unwrap_or(false);
    let cache = Arc::clone(&state.cache);
    let current_clone = current_version.clone();

    let available_release = tauri::async_runtime::spawn_blocking(move || {
        let releases = fetch_releases(&cache, &current_clone, force_refresh)?;
        Ok::<Option<AvailableRelease>, String>(select_latest_windows_release(
            &releases,
            &current_clone,
        ))
    })
    .await
    .map_err(|e| format!("Update check task failed: {e}"))??;

    Ok(UpdateCheckResult {
        current_version,
        available_release,
    })
}

#[tauri::command]
pub async fn updater_install_and_restart(
    app_handle: AppHandle,
    release: AvailableRelease,
    on_progress: Channel<UpdateProgressEvent>,
) -> Result<(), String> {
    let current_version = app_handle.package_info().version.to_string();
    let rel_clone = release.clone();
    let progress_clone = on_progress.clone();

    let (work_dir, staged_exe) = tauri::async_runtime::spawn_blocking(move || {
        download_and_prepare_exe(&rel_clone, &current_version, &progress_clone)
    })
    .await
    .map_err(|e| format!("Update task panicked: {e}"))??;

    let _ = on_progress.send(UpdateProgressEvent::Installing);
    spawn_windows_relaunch_helper(&work_dir, &staged_exe)?;

    app_handle.exit(0);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn semver_parsing_and_ordering() {
        assert_eq!(
            SemVer::parse("windows-v0.1.1"),
            Some(SemVer {
                major: 0,
                minor: 1,
                patch: 1
            })
        );
        assert_eq!(
            SemVer::parse("v0.2.0"),
            Some(SemVer {
                major: 0,
                minor: 2,
                patch: 0
            })
        );
        assert!(SemVer::parse("0.1.9").unwrap() < SemVer::parse("0.1.10").unwrap());
        assert!(SemVer::parse("0.1.10").unwrap() < SemVer::parse("0.2.0").unwrap());
        assert_eq!(SemVer::parse("invalid"), None);
    }

    #[test]
    fn selects_highest_windows_release_with_exe_preferred() {
        let releases = vec![
            GitHubRelease {
                tag_name: "macos-v9.9.9".to_string(),
                name: None,
                body: None,
                draft: false,
                prerelease: false,
                html_url: "https://example.com/mac".to_string(),
                assets: vec![GitHubReleaseAsset {
                    name: "tCosmos-macos-v9.9.9-arm64.zip".to_string(),
                    browser_download_url: "https://example.com/mac.zip".to_string(),
                    size: 100,
                }],
            },
            GitHubRelease {
                tag_name: "windows-v0.3.0".to_string(),
                name: None,
                body: None,
                draft: true,
                prerelease: false,
                html_url: "https://example.com/draft".to_string(),
                assets: vec![GitHubReleaseAsset {
                    name: "tcosmos-desktop.exe".to_string(),
                    browser_download_url: "https://example.com/draft.exe".to_string(),
                    size: 100,
                }],
            },
            GitHubRelease {
                tag_name: "windows-v0.2.0".to_string(),
                name: None,
                body: Some("Added auto-updater".to_string()),
                draft: false,
                prerelease: false,
                html_url: "https://example.com/0.2.0".to_string(),
                assets: vec![
                    GitHubReleaseAsset {
                        name: "tCosmos-windows-v0.2.0-x64.zip".to_string(),
                        browser_download_url: "https://example.com/0.2.0.zip".to_string(),
                        size: 200,
                    },
                    GitHubReleaseAsset {
                        name: "tcosmos-desktop.exe".to_string(),
                        browser_download_url: "https://example.com/0.2.0.exe".to_string(),
                        size: 300,
                    },
                ],
            },
        ];

        let found = select_latest_windows_release(&releases, "0.1.1").unwrap();
        assert_eq!(found.tag_name, "windows-v0.2.0");
        assert_eq!(found.version, "0.2.0");
        assert_eq!(found.asset_name, "tcosmos-desktop.exe");
        assert_eq!(found.asset_size, 300);

        assert!(select_latest_windows_release(&releases, "0.2.0").is_none());
    }
}
