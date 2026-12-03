use crate::raii::{win32_error_info, OwnedEnvBlock, OwnedEnvStrings, OwnedHandle};
use environment::{parse_utf16_env_block, EnvSource, EnvironmentSnapshot};
use std::ffi::{c_void, OsString};
use std::os::windows::ffi::OsStringExt;
use std::path::{Path, PathBuf};
use std::time::Duration;
use terminal_core::{EnvironmentBaseMode, LaunchError, NativeEnvPair, NativeErrorInfo};
use windows::Win32::Foundation::{HANDLE, MAX_PATH};
use windows::Win32::Security::{TOKEN_DUPLICATE, TOKEN_QUERY};
use windows::Win32::Storage::FileSystem::GetTempPathW;
use windows::Win32::System::Environment::{CreateEnvironmentBlock, GetEnvironmentStringsW};
use windows::Win32::System::Registry::{
    RegCloseKey, RegOpenKeyExW, RegQueryValueExW, HKEY, HKEY_LOCAL_MACHINE, KEY_READ, REG_SZ,
};
use windows::Win32::System::SystemInformation::{
    GetSystemDirectoryW, GetSystemWindowsDirectoryW,
};
use windows::Win32::System::Threading::{GetCurrentProcess, OpenProcessToken};
use windows::Win32::UI::Shell::{FOLDERID_Profile, SHGetKnownFolderPath, KF_FLAG_DEFAULT};
use windows::Win32::System::Com::CoTaskMemFree;

/// Capture the host process's actual environment via `GetEnvironmentStringsW` (Section 7.3).
/// Preserves exact UTF-16 values and hidden drive entries (`=C:`) without lossy conversions.
pub fn capture_inherited_environment() -> Result<EnvironmentSnapshot, LaunchError> {
    let raw_ptr = unsafe { GetEnvironmentStringsW() };
    let owned = OwnedEnvStrings::new(raw_ptr).ok_or_else(|| LaunchError::EnvironmentError {
        message: "GetEnvironmentStringsW returned null".to_string(),
        native: Some(NativeErrorInfo::new(
            "GetEnvironmentStringsW",
            "Null environment pointer",
        )),
    })?;
    let wide = owned.read_wide_block();
    let pairs = parse_utf16_env_block(&wide);
    Ok(EnvironmentSnapshot::from_native_pairs(
        EnvironmentBaseMode::Inherit,
        EnvSource::Inherited,
        pairs,
    ))
}

/// Obtain a fresh Windows login environment for the current user's token via
/// `CreateEnvironmentBlock(..., FALSE)` (Section 7.2). Never substitutes another user's token.
pub fn capture_fresh_login_environment() -> Result<EnvironmentSnapshot, LaunchError> {
    let mut token_raw = HANDLE::default();
    unsafe {
        OpenProcessToken(
            GetCurrentProcess(),
            TOKEN_QUERY | TOKEN_DUPLICATE,
            &mut token_raw,
        )
        .map_err(|e| LaunchError::EnvironmentError {
            message: format!("Failed to open current process token: {}", e.message()),
            native: Some(win32_error_info("OpenProcessToken", &e)),
        })?;
    }
    let token = OwnedHandle::new(token_raw).ok_or_else(|| LaunchError::EnvironmentError {
        message: "OpenProcessToken returned an invalid handle".to_string(),
        native: Some(NativeErrorInfo::new("OpenProcessToken", "Invalid handle")),
    })?;

    let mut env_ptr: *mut c_void = std::ptr::null_mut();
    unsafe {
        CreateEnvironmentBlock(&mut env_ptr, token.raw(), false).map_err(|e| {
            LaunchError::EnvironmentError {
                message: format!("CreateEnvironmentBlock failed: {}", e.message()),
                native: Some(win32_error_info("CreateEnvironmentBlock", &e)),
            }
        })?;
    }
    let block = OwnedEnvBlock::new(env_ptr).ok_or_else(|| LaunchError::EnvironmentError {
        message: "CreateEnvironmentBlock returned null".to_string(),
        native: Some(NativeErrorInfo::new(
            "CreateEnvironmentBlock",
            "Null block returned",
        )),
    })?;
    let wide = block.read_wide_block();
    let pairs = parse_utf16_env_block(&wide);
    Ok(EnvironmentSnapshot::from_native_pairs(
        EnvironmentBaseMode::Fresh,
        EnvSource::FreshWindowsLogin,
        pairs,
    ))
}

/// Construct a minimum viable diagnostic environment from Win32 APIs (Section 7.5).
/// Never hard-codes `C:\Windows` or a particular username.
pub fn build_minimal_environment(
    extra_path_dirs: &[PathBuf],
) -> Result<EnvironmentSnapshot, LaunchError> {
    let win_dir = get_windows_directory();
    let sys_dir = get_system_directory();
    let home_dir = get_user_home_directory();
    let temp_dir = get_temp_directory();
    let comspec = sys_dir.join("cmd.exe");

    let system_drive = win_dir
        .to_string_lossy()
        .chars()
        .take(2)
        .collect::<String>();

    let mut path_parts: Vec<String> = vec![
        sys_dir.to_string_lossy().into_owned(),
        win_dir.to_string_lossy().into_owned(),
        sys_dir.join("Wbem").to_string_lossy().into_owned(),
        sys_dir
            .join(r"WindowsPowerShell\v1.0")
            .to_string_lossy()
            .into_owned(),
    ];
    for extra in extra_path_dirs {
        let s = extra.to_string_lossy().into_owned();
        if !path_parts.iter().any(|p| p.eq_ignore_ascii_case(&s)) {
            path_parts.push(s);
        }
    }

    let mut pairs = vec![
        kv("SystemRoot", win_dir.as_os_str()),
        kv("WINDIR", win_dir.as_os_str()),
        kv("SystemDrive", &system_drive),
        kv("COMSPEC", comspec.as_os_str()),
        kv("USERPROFILE", home_dir.as_os_str()),
        kv("TEMP", temp_dir.as_os_str()),
        kv("TMP", temp_dir.as_os_str()),
        kv("PATH", &path_parts.join(";")),
        kv("PATHEXT", ".COM;.EXE;.BAT;.CMD;.VBS;.VBE;.JS;.JSE;.WSF;.WSH;.MSC"),
        kv("OS", "Windows_NT"),
        kv("PROCESSOR_ARCHITECTURE", std::env::consts::ARCH.to_ascii_uppercase().replace("X86_64", "AMD64")),
    ];

    // Preserve non-sensitive Windows identity & AppData pointers from inherited/fresh if present.
    if let Ok(inherited) = capture_inherited_environment() {
        for key in [
            "USERNAME",
            "USERDOMAIN",
            "COMPUTERNAME",
            "HOMEDRIVE",
            "HOMEPATH",
            "APPDATA",
            "LOCALAPPDATA",
            "ProgramData",
            "ProgramFiles",
            "ProgramFiles(x86)",
            "CommonProgramFiles",
            "PUBLIC",
            "NUMBER_OF_PROCESSORS",
        ] {
            if let Some(entry) = inherited.get(key) {
                pairs.push(NativeEnvPair {
                    name: entry.name.clone(),
                    value: entry.value.clone(),
                });
            }
        }
    }

    Ok(EnvironmentSnapshot::from_native_pairs(
        EnvironmentBaseMode::Minimal,
        EnvSource::MinimalDiagnostic,
        pairs,
    ))
}

fn kv(name: &str, value: impl Into<OsString>) -> NativeEnvPair {
    NativeEnvPair {
        name: OsString::from(name),
        value: value.into(),
    }
}

pub fn get_windows_directory() -> PathBuf {
    let mut buf = vec![0u16; MAX_PATH as usize + 64];
    let len = unsafe { GetSystemWindowsDirectoryW(Some(&mut buf)) } as usize;
    if len > 0 && len < buf.len() {
        PathBuf::from(OsString::from_wide(&buf[..len]))
    } else {
        PathBuf::from(std::env::var_os("SystemRoot").unwrap_or_else(|| OsString::from(r"C:\Windows")))
    }
}

pub fn get_system_directory() -> PathBuf {
    let mut buf = vec![0u16; MAX_PATH as usize + 64];
    let len = unsafe { GetSystemDirectoryW(Some(&mut buf)) } as usize;
    if len > 0 && len < buf.len() {
        PathBuf::from(OsString::from_wide(&buf[..len]))
    } else {
        get_windows_directory().join("System32")
    }
}

pub fn get_temp_directory() -> PathBuf {
    let mut buf = vec![0u16; MAX_PATH as usize + 64];
    let len = unsafe { GetTempPathW(Some(&mut buf)) } as usize;
    if len > 0 && len < buf.len() {
        let s = OsString::from_wide(&buf[..len]);
        let trimmed = s.to_string_lossy().trim_end_matches('\\').to_string();
        PathBuf::from(trimmed)
    } else {
        std::env::temp_dir()
    }
}

/// Resolve the current user's actual profile home folder via `SHGetKnownFolderPath(FOLDERID_Profile)` (Section 9).
pub fn get_user_home_directory() -> PathBuf {
    unsafe {
        if let Ok(pwstr) = SHGetKnownFolderPath(&FOLDERID_Profile, KF_FLAG_DEFAULT, None) {
            if !pwstr.is_null() {
                let mut len = 0usize;
                while *pwstr.0.add(len) != 0 {
                    len += 1;
                }
                let slice = std::slice::from_raw_parts(pwstr.0, len);
                let path = PathBuf::from(OsString::from_wide(slice));
                CoTaskMemFree(Some(pwstr.0 as *const c_void));
                return path;
            }
        }
    }
    std::env::var_os("USERPROFILE")
        .map(PathBuf::from)
        .unwrap_or_else(get_windows_directory)
}

/// Query Windows display version and build number from HKLM CurrentVersion (read-only).
pub fn query_windows_version() -> String {
    let subkey = to_wide_nul(r"SOFTWARE\Microsoft\Windows NT\CurrentVersion");
    let mut hkey = HKEY::default();
    let status = unsafe {
        RegOpenKeyExW(
            HKEY_LOCAL_MACHINE,
            windows::core::PCWSTR(subkey.as_ptr()),
            0,
            KEY_READ,
            &mut hkey,
        )
    };
    if status.is_err() {
        return "Windows (version unavailable)".to_string();
    }

    let product = reg_read_sz(hkey, "ProductName").unwrap_or_else(|| "Windows".into());
    let display = reg_read_sz(hkey, "DisplayVersion").unwrap_or_default();
    let build = reg_read_sz(hkey, "CurrentBuildNumber").unwrap_or_default();
    let ubr = reg_read_dword(hkey, "UBR");

    unsafe {
        let _ = RegCloseKey(hkey);
    }

    // Note: Windows 11 still reports "Windows 10 ..." in legacy ProductName registry string when build >= 22000.
    let build_num: u32 = build.parse().unwrap_or(0);
    let corrected_product = if build_num >= 22000 && product.contains("Windows 10") {
        product.replace("Windows 10", "Windows 11")
    } else {
        product
    };

    let build_full = match ubr {
        Some(u) if !build.is_empty() => format!("{build}.{u}"),
        _ => build,
    };

    if !display.is_empty() && !build_full.is_empty() {
        format!("{corrected_product} {display} (Build {build_full})")
    } else if !build_full.is_empty() {
        format!("{corrected_product} (Build {build_full})")
    } else {
        corrected_product
    }
}

/// Bounded directory check so an offline UNC path cannot hang the UI or launch path (Section 9).
pub fn validate_directory_bounded(path: &Path, timeout: Duration) -> Result<(), String> {
    let owned = path.to_path_buf();
    let (tx, rx) = std::sync::mpsc::channel();
    std::thread::spawn(move || {
        let res = match std::fs::metadata(&owned) {
            Ok(meta) if meta.is_dir() => Ok(()),
            Ok(_) => Err("Path exists but is not a directory".to_string()),
            Err(e) => Err(format!("Directory inaccessible: {e}")),
        };
        let _ = tx.send(res);
    });

    match rx.recv_timeout(timeout) {
        Ok(res) => res,
        Err(_) => Err(format!(
            "Timed out after {} ms checking directory availability (possible offline network/UNC path)",
            timeout.as_millis()
        )),
    }
}

pub(crate) fn to_wide_nul(s: &str) -> Vec<u16> {
    s.encode_utf16().chain(std::iter::once(0)).collect()
}

pub(crate) fn reg_read_sz(hkey: HKEY, name: &str) -> Option<String> {
    let wname = to_wide_nul(name);
    let mut data_type = REG_SZ;
    let mut byte_len: u32 = 0;
    let st = unsafe {
        RegQueryValueExW(
            hkey,
            windows::core::PCWSTR(wname.as_ptr()),
            None,
            Some(&mut data_type),
            None,
            Some(&mut byte_len),
        )
    };
    if st.is_err() || byte_len == 0 {
        return None;
    }
    let mut buf = vec![0u8; byte_len as usize];
    let st2 = unsafe {
        RegQueryValueExW(
            hkey,
            windows::core::PCWSTR(wname.as_ptr()),
            None,
            Some(&mut data_type),
            Some(buf.as_mut_ptr()),
            Some(&mut byte_len),
        )
    };
    if st2.is_err() {
        return None;
    }
    let u16s: Vec<u16> = buf
        .chunks_exact(2)
        .map(|c| u16::from_le_bytes([c[0], c[1]]))
        .collect();
    let trimmed = match u16s.iter().position(|&c| c == 0) {
        Some(pos) => &u16s[..pos],
        None => &u16s,
    };
    Some(String::from_utf16_lossy(trimmed))
}

fn reg_read_dword(hkey: HKEY, name: &str) -> Option<u32> {
    let wname = to_wide_nul(name);
    let mut data = [0u8; 4];
    let mut byte_len: u32 = 4;
    let st = unsafe {
        RegQueryValueExW(
            hkey,
            windows::core::PCWSTR(wname.as_ptr()),
            None,
            None,
            Some(data.as_mut_ptr()),
            Some(&mut byte_len),
        )
    };
    if st.is_ok() && byte_len == 4 {
        Some(u32::from_le_bytes(data))
    } else {
        None
    }
}
