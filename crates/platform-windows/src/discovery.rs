use crate::env_win32::{get_system_directory, reg_read_sz, to_wide_nul};
use std::collections::BTreeMap;
use std::os::windows::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};
use terminal_core::{
    ClosePolicy, Profile, ProfileAppearance, ProfileCwd, ProfileEnvironment, ProfileExecutable,
    ShellIntegrationMode, ShellKind,
};
use windows::Win32::System::Registry::{
    RegCloseKey, RegOpenKeyExW, HKEY, HKEY_CURRENT_USER, HKEY_LOCAL_MACHINE, KEY_READ,
};

const CREATE_NO_WINDOW: u32 = 0x0800_0000;

/// Discover installed native Windows shells without blocking on network paths,
/// executing arbitrary PATH binaries, or starting stopped WSL distributions (Section 8).
pub fn discover_windows_shells() -> Vec<Profile> {
    let mut profiles = Vec::new();
    let sys_dir = get_system_directory();

    // 1. PowerShell 7 (stable & preview as separate profiles)
    profiles.extend(discover_pwsh7());

    // 2. Windows PowerShell 5.1 (native system directory)
    let ps51_path = sys_dir.join(r"WindowsPowerShell\v1.0\powershell.exe");
    let ps51_exists = ps51_path.is_file();
    profiles.push(make_builtin_profile(
        "local.powershell51",
        "Windows PowerShell 5.1",
        ShellKind::PowerShell51,
        "windows-powershell-51",
        if ps51_exists { Some(&ps51_path) } else { None },
        vec![],
        Some("5.1 (Inbox)".to_string()),
        if ps51_exists {
            None
        } else {
            Some("Windows PowerShell 5.1 executable not found in System32".to_string())
        },
        Some("#3b82f6"),
        None,
    ));

    // 3. Command Prompt (CMD)
    let cmd_path = sys_dir.join("cmd.exe");
    let cmd_exists = cmd_path.is_file();
    profiles.push(make_builtin_profile(
        "local.cmd",
        "Command Prompt (CMD)",
        ShellKind::Cmd,
        "windows-cmd",
        if cmd_exists { Some(&cmd_path) } else { None },
        vec![],
        Some("Inbox".to_string()),
        if cmd_exists {
            None
        } else {
            Some("cmd.exe not found in System32".to_string())
        },
        Some("#94a3b8"),
        None,
    ));

    // 4. Git Bash (bin\bash.exe --login -i — NEVER git-bash.exe!)
    if let Some(git_bash_path) = discover_git_bash() {
        profiles.push(make_builtin_profile(
            "local.gitbash",
            "Git Bash",
            ShellKind::GitBash,
            "git-bash",
            Some(&git_bash_path),
            vec!["--login".to_string(), "-i".to_string()],
            probe_short_version(&git_bash_path, &["--version"]),
            None,
            Some("#f97316"),
            None,
        ));
    }

    // 5. WSL distributions (non-blocking bounded timeout; never starts or installs distros)
    profiles.extend(discover_wsl_distros(&sys_dir));

    profiles
}

fn discover_pwsh7() -> Vec<Profile> {
    let mut found = Vec::new();
    let mut candidates: Vec<(String, String, String, PathBuf)> = Vec::new();

    if let Some(pf) = std::env::var_os("ProgramFiles") {
        let base = PathBuf::from(pf).join("PowerShell");
        let stable = base.join("7").join("pwsh.exe");
        if stable.is_file() {
            candidates.push((
                "local.pwsh7".into(),
                "PowerShell 7".into(),
                "pwsh-stable".into(),
                stable,
            ));
        }
        let preview = base.join("7-preview").join("pwsh.exe");
        if preview.is_file() {
            candidates.push((
                "local.pwsh7.preview".into(),
                "PowerShell 7 Preview".into(),
                "pwsh-preview".into(),
                preview,
            ));
        }
    }

    // Also check LocalAppData Microsoft Store / user-scoped installs or PATH if not yet found.
    if candidates.is_empty() {
        if let Some(path_env) = std::env::var_os("PATH") {
            for dir in std::env::split_paths(&path_env) {
                let dir_str = dir.to_string_lossy();
                if dir_str.starts_with(r"\\") {
                    continue; // never probe network paths during discovery
                }
                let p = dir.join("pwsh.exe");
                if p.is_file() {
                    candidates.push((
                        "local.pwsh7".into(),
                        "PowerShell 7".into(),
                        "pwsh-stable".into(),
                        p,
                    ));
                    break;
                }
            }
        }
    }

    for (id, name, provider, path) in candidates {
        let ver = probe_short_version(&path, &["--version"]);
        found.push(make_builtin_profile(
            &id,
            &name,
            ShellKind::PowerShell7,
            &provider,
            Some(&path),
            vec![],
            ver,
            None,
            Some("#06b6d4"),
            None,
        ));
    }

    found
}

fn discover_git_bash() -> Option<PathBuf> {
    // Check official GitForWindows registry installation keys first (Section 8).
    for root in [HKEY_LOCAL_MACHINE, HKEY_CURRENT_USER] {
        if let Some(install_dir) = read_registry_string(root, r"SOFTWARE\GitForWindows", "InstallPath")
        {
            let bash = PathBuf::from(&install_dir).join("bin").join("bash.exe");
            if bash.is_file() {
                return Some(bash);
            }
        }
    }

    // Check known standard installation paths.
    let mut known_dirs = Vec::new();
    if let Some(pf) = std::env::var_os("ProgramFiles") {
        known_dirs.push(PathBuf::from(pf).join("Git"));
    }
    if let Some(pf86) = std::env::var_os("ProgramFiles(x86)") {
        known_dirs.push(PathBuf::from(pf86).join("Git"));
    }
    if let Some(local) = std::env::var_os("LOCALAPPDATA") {
        known_dirs.push(PathBuf::from(local).join("Programs").join("Git"));
    }

    for dir in known_dirs {
        let bash = dir.join("bin").join("bash.exe");
        if bash.is_file() {
            return Some(bash);
        }
    }

    None
}

fn discover_wsl_distros(sys_dir: &Path) -> Vec<Profile> {
    let wsl_exe = sys_dir.join("wsl.exe");
    if !wsl_exe.is_file() {
        return Vec::new();
    }

    // Run `wsl.exe --list --quiet` with a strict bounded timeout (never installs/starts distros).
    let output = match run_bounded_command(&wsl_exe, &["--list", "--quiet"], Duration::from_millis(2500)) {
        Some(out) => out,
        None => return Vec::new(),
    };

    let decoded = decode_wsl_output(&output);
    let mut profiles = Vec::new();

    for raw_line in decoded.lines() {
        let distro = raw_line.trim().trim_matches('\u{feff}').trim();
        if distro.is_empty() {
            continue;
        }
        // Skip internal Docker Desktop VM helper distributions that are not interactive user shells.
        if distro.eq_ignore_ascii_case("docker-desktop")
            || distro.eq_ignore_ascii_case("docker-desktop-data")
        {
            continue;
        }
        let slug: String = distro
            .chars()
            .map(|c| {
                if c.is_ascii_alphanumeric() {
                    c.to_ascii_lowercase()
                } else {
                    '-'
                }
            })
            .collect();
        let id = format!("local.wsl.{slug}");
        let name = format!("WSL: {distro}");
        let provider = format!("wsl-{slug}");
        profiles.push(make_builtin_profile(
            &id,
            &name,
            ShellKind::Wsl,
            &provider,
            Some(&wsl_exe),
            vec!["-d".to_string(), distro.to_string()],
            Some("WSL".to_string()),
            None,
            Some("#a855f7"),
            Some(distro.to_string()),
        ));
    }

    profiles
}

/// WSL commands often emit UTF-16LE on Windows even when piped (Section 8).
pub fn decode_wsl_output(bytes: &[u8]) -> String {
    if bytes.is_empty() {
        return String::new();
    }
    // Heuristic: UTF-16LE BOM or high proportion of zero odd bytes.
    let looks_utf16le = (bytes.len() >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE)
        || (bytes.len() >= 4
            && bytes.len() % 2 == 0
            && bytes.iter().skip(1).step_by(2).filter(|&&b| b == 0).count() > bytes.len() / 4);

    if looks_utf16le {
        let start = if bytes.len() >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE {
            2
        } else {
            0
        };
        let u16s: Vec<u16> = bytes[start..]
            .chunks_exact(2)
            .map(|c| u16::from_le_bytes([c[0], c[1]]))
            .collect();
        String::from_utf16_lossy(&u16s).replace('\0', "")
    } else {
        String::from_utf8_lossy(bytes).into_owned()
    }
}

fn probe_short_version(exe: &Path, args: &[&str]) -> Option<String> {
    let bytes = run_bounded_command(exe, args, Duration::from_millis(1500))?;
    let text = String::from_utf8_lossy(&bytes);
    let first_line = text.lines().next()?.trim();
    if first_line.is_empty() {
        None
    } else {
        Some(first_line.chars().take(64).collect())
    }
}

fn run_bounded_command(exe: &Path, args: &[&str], timeout: Duration) -> Option<Vec<u8>> {
    let mut child = Command::new(exe)
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .creation_flags(CREATE_NO_WINDOW)
        .spawn()
        .ok()?;

    let start = Instant::now();
    loop {
        match child.try_wait() {
            Ok(Some(status)) => {
                if !status.success() {
                    return None;
                }
                let out = child.wait_with_output().ok()?;
                return Some(out.stdout);
            }
            Ok(None) => {
                if start.elapsed() >= timeout {
                    let _ = child.kill();
                    let _ = child.wait();
                    return None;
                }
                std::thread::sleep(Duration::from_millis(25));
            }
            Err(_) => return None,
        }
    }
}

fn read_registry_string(root: HKEY, subkey: &str, value_name: &str) -> Option<String> {
    let wsub = to_wide_nul(subkey);
    let mut hkey = HKEY::default();
    let st = unsafe {
        RegOpenKeyExW(
            root,
            windows::core::PCWSTR(wsub.as_ptr()),
            0,
            KEY_READ,
            &mut hkey,
        )
    };
    if st.is_err() {
        return None;
    }
    let val = reg_read_sz(hkey, value_name);
    unsafe {
        let _ = RegCloseKey(hkey);
    }
    val
}

#[allow(clippy::too_many_arguments)]
fn make_builtin_profile(
    id: &str,
    name: &str,
    shell: ShellKind,
    provider: &str,
    exe_path: Option<&Path>,
    args: Vec<String>,
    version: Option<String>,
    unavailable_reason: Option<String>,
    accent: Option<&str>,
    wsl_distro: Option<String>,
) -> Profile {
    Profile {
        schema_version: 1,
        id: id.to_string(),
        name: name.to_string(),
        kind: "local".to_string(),
        shell,
        executable: ProfileExecutable::Discovered {
            provider: provider.to_string(),
        },
        args,
        cwd: ProfileCwd::Home,
        environment: ProfileEnvironment::default(),
        integration: ShellIntegrationMode::Off,
        appearance: ProfileAppearance {
            theme: "midnight-slate".to_string(),
            accent_color: accent.map(String::from),
            font_family: None,
            font_size: None,
        },
        close_policy: ClosePolicy::ConfirmIfActive,
        discovered_path: exe_path.map(|p| p.to_string_lossy().into_owned()),
        version,
        available: exe_path.is_some(),
        unavailable_reason,
        is_builtin: true,
        wsl_distro,
        extra: BTreeMap::new(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn decodes_utf16le_wsl_output_cleanly() {
        let sample = "Ubuntu\r\ndocker-desktop\r\n";
        let mut bytes = Vec::new();
        for u in sample.encode_utf16() {
            bytes.extend_from_slice(&u.to_le_bytes());
        }
        let decoded = decode_wsl_output(&bytes);
        let lines: Vec<&str> = decoded.lines().map(str::trim).filter(|s| !s.is_empty()).collect();
        assert_eq!(lines, vec!["Ubuntu", "docker-desktop"]);
    }
}
