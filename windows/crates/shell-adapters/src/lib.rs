use chrono::Utc;
use diagnostics::RecoverySuggestion;
use serde::{Deserialize, Serialize};
use terminal_core::{
    CwdConfidence, CwdSource, CwdState, DirectoryRef, Profile, ProfilesDocument, RecoveryMode,
    ShellKind,
};

/// Discover built-in shells on the host OS and merge with saved custom profiles and overrides.
/// Never silently substitutes PowerShell 7 for PowerShell 5.1 or vice versa (Section 8).
pub fn resolve_all_profiles(doc: &ProfilesDocument) -> Vec<Profile> {
    #[cfg(windows)]
    let builtins = platform_windows::discover_windows_shells();
    #[cfg(not(windows))]
    let builtins: Vec<Profile> = Vec::new();

    let mut result = Vec::new();
    for mut profile in builtins {
        if doc.hidden_builtin_ids.contains(&profile.id) {
            continue;
        }
        if let Some(override_val) = doc.overrides.get(&profile.id) {
            apply_profile_override(&mut profile, override_val);
        }
        result.push(profile);
    }

    for mut custom in doc.custom_profiles.clone() {
        custom.is_builtin = false;
        // Re-evaluate availability for custom explicit executables.
        if let terminal_core::ProfileExecutable::Explicit { ref path } = custom.executable {
            let p = std::path::Path::new(path);
            custom.available = p.is_file();
            custom.discovered_path = Some(path.clone());
            if !custom.available {
                custom.unavailable_reason = Some(format!("Executable not found at '{path}'"));
            } else {
                custom.unavailable_reason = None;
            }
        }
        result.push(custom);
    }

    result
}

fn apply_profile_override(profile: &mut Profile, val: &serde_json::Value) {
    let Some(obj) = val.as_object() else {
        return;
    };
    if let Some(name) = obj.get("name").and_then(|v| v.as_str()) {
        profile.name = name.to_string();
    }
    if let Some(args) = obj
        .get("args")
        .and_then(|v| serde_json::from_value::<Vec<String>>(v.clone()).ok())
    {
        profile.args = args;
    }
    if let Some(cwd) = obj
        .get("cwd")
        .and_then(|v| serde_json::from_value(v.clone()).ok())
    {
        profile.cwd = cwd;
    }
    if let Some(env) = obj
        .get("environment")
        .and_then(|v| serde_json::from_value(v.clone()).ok())
    {
        profile.environment = env;
    }
    if let Some(app) = obj
        .get("appearance")
        .and_then(|v| serde_json::from_value(v.clone()).ok())
    {
        profile.appearance = app;
    }
    if let Some(cp) = obj
        .get("closePolicy")
        .and_then(|v| serde_json::from_value(v.clone()).ok())
    {
        profile.close_policy = cp;
    }
}

/// First-run default profile preference: PowerShell 7 stable -> Windows PowerShell 5.1 -> CMD -> first available (Section 8).
pub fn choose_default_profile<'a>(
    profiles: &'a [Profile],
    configured_default_id: Option<&str>,
) -> Option<&'a Profile> {
    if let Some(id) = configured_default_id {
        if let Some(p) = profiles.iter().find(|p| p.id == id && p.available) {
            return Some(p);
        }
    }
    for preferred_id in ["local.pwsh7", "local.powershell51", "local.cmd"] {
        if let Some(p) = profiles.iter().find(|p| p.id == preferred_id && p.available) {
            return Some(p);
        }
    }
    profiles.iter().find(|p| p.available)
}

/// Build shell-specific "no-profile / safe startup" arguments (Section 7.5).
pub fn no_profile_arguments(shell: ShellKind, base_args: &[String]) -> Vec<String> {
    match shell {
        ShellKind::PowerShell51 | ShellKind::PowerShell7 => {
            let mut args = base_args.to_vec();
            if !args.iter().any(|a| a.eq_ignore_ascii_case("-NoProfile")) {
                args.insert(0, "-NoProfile".to_string());
            }
            args
        }
        ShellKind::Cmd => {
            let mut args = base_args.to_vec();
            if !args.iter().any(|a| a.eq_ignore_ascii_case("/D")) {
                args.insert(0, "/D".to_string());
            }
            args
        }
        ShellKind::GitBash => {
            // Diagnostic non-login, non-rc interactive bash invocation (Section 7.5).
            vec![
                "--noprofile".to_string(),
                "--norc".to_string(),
                "-i".to_string(),
            ]
        }
        ShellKind::Wsl | ShellKind::Custom => base_args.to_vec(),
    }
}

/// Generate actionable recovery choices for the Launch Failure & Recovery panel (Section 7.5 & 7.6).
pub fn build_recovery_suggestions(
    failed_profile: &Profile,
    all_profiles: &[Profile],
) -> Vec<RecoverySuggestion> {
    let mut list = Vec::new();

    match failed_profile.shell {
        ShellKind::PowerShell51 | ShellKind::PowerShell7 => {
            list.push(RecoverySuggestion {
                label: "Retry without profile (-NoProfile)".to_string(),
                description: "Starts the same PowerShell executable with -NoProfile (disables user profile scripts for this session only).".to_string(),
                mode: RecoveryMode::NoProfile,
            });
            list.push(RecoverySuggestion {
                label: "Retry without PSModulePath".to_string(),
                description: "Keeps your inherited environment except removes PSModulePath for this session only.".to_string(),
                mode: RecoveryMode::StripPsModulePath,
            });
        }
        ShellKind::Cmd => {
            list.push(RecoverySuggestion {
                label: "Retry without AutoRun (/D)".to_string(),
                description: "Starts CMD with /D to bypass registry AutoRun commands for this session only.".to_string(),
                mode: RecoveryMode::NoProfile,
            });
        }
        ShellKind::GitBash => {
            list.push(RecoverySuggestion {
                label: "Retry without rc/profile (--noprofile --norc -i)".to_string(),
                description: "Starts Git Bash in diagnostic mode without loading ~/.bashrc or ~/.bash_profile.".to_string(),
                mode: RecoveryMode::NoProfile,
            });
        }
        ShellKind::Wsl | ShellKind::Custom => {}
    }

    list.push(RecoverySuggestion {
        label: "Try fresh Windows environment".to_string(),
        description: "Launches using a fresh Windows login environment block (CreateEnvironmentBlock) instead of inherited app variables.".to_string(),
        mode: RecoveryMode::FreshEnvironment,
    });

    list.push(RecoverySuggestion {
        label: "Try minimal PATH".to_string(),
        description: "Keeps inherited variables except replaces PATH with a minimal Windows system PATH for this session only.".to_string(),
        mode: RecoveryMode::MinimalPath,
    });

    list.push(RecoverySuggestion {
        label: "Try minimal diagnostic environment".to_string(),
        description: "Starts with an explicitly constructed minimal Windows environment. Some developer tools may be unavailable in this diagnostic tab.".to_string(),
        mode: RecoveryMode::MinimalEnvironment,
    });

    list.push(RecoverySuggestion {
        label: "Retry original unchanged".to_string(),
        description: "Retries the exact original profile configuration without modifications.".to_string(),
        mode: RecoveryMode::RetryOriginal,
    });

    // Offer an explicitly disclosed alternate shell if available.
    if let Some(alt) = all_profiles
        .iter()
        .find(|p| p.available && p.id != failed_profile.id && p.shell != failed_profile.shell)
    {
        list.push(RecoverySuggestion {
            label: format!("Open {} instead (different shell)", alt.name),
            description: format!(
                "Opens {} as a separate shell ({}). Note: syntax and startup semantics differ from {}.",
                alt.name,
                alt.shell.syntax_hint(),
                failed_profile.name
            ),
            mode: RecoveryMode::AlternateProfile {
                profile_id: alt.id.clone(),
            },
        });
    }

    list
}

/// Bounded streaming parser for optional OSC 7 (CWD) and OSC 133 (prompt marks) metadata (Section 11 & 14).
/// Explicitly ignores OSC 52 clipboard writes and bounds sequence lengths to prevent memory abuse.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(tag = "kind", rename_all = "camelCase", rename_all_fields = "camelCase")]
pub enum OscMetadataEvent {
    WorkingDirectory(CwdState),
    PromptStart,
    CommandStart,
    CommandExecuted,
    CommandFinished { exit_code: Option<i32> },
    TitleChanged { title: String },
}

const MAX_OSC_PAYLOAD_BYTES: usize = 2048;

pub struct OscMetadataParser {
    state: ParserState,
    buf: Vec<u8>,
}

enum ParserState {
    Normal,
    Esc,
    OscPayload,
    OscEsc,
}

impl Default for OscMetadataParser {
    fn default() -> Self {
        Self::new()
    }
}

impl OscMetadataParser {
    pub fn new() -> Self {
        Self {
            state: ParserState::Normal,
            buf: Vec::with_capacity(256),
        }
    }

    /// Feed raw terminal output bytes and extract any valid bounded advisory metadata events.
    pub fn feed(&mut self, bytes: &[u8]) -> Vec<OscMetadataEvent> {
        let mut events = Vec::new();
        for &b in bytes {
            match self.state {
                ParserState::Normal => {
                    if b == 0x1B {
                        self.state = ParserState::Esc;
                    }
                }
                ParserState::Esc => {
                    if b == b']' {
                        self.buf.clear();
                        self.state = ParserState::OscPayload;
                    } else {
                        self.state = ParserState::Normal;
                    }
                }
                ParserState::OscPayload => {
                    if b == 0x07 {
                        if let Some(ev) = parse_osc_payload(&self.buf) {
                            events.push(ev);
                        }
                        self.buf.clear();
                        self.state = ParserState::Normal;
                    } else if b == 0x1B {
                        self.state = ParserState::OscEsc;
                    } else if self.buf.len() < MAX_OSC_PAYLOAD_BYTES {
                        self.buf.push(b);
                    } else {
                        // Oversized OSC sequence dropped safely (Section 14).
                        self.buf.clear();
                        self.state = ParserState::Normal;
                    }
                }
                ParserState::OscEsc => {
                    if b == b'\\' {
                        if let Some(ev) = parse_osc_payload(&self.buf) {
                            events.push(ev);
                        }
                    }
                    self.buf.clear();
                    self.state = ParserState::Normal;
                }
            }
        }
        events
    }
}

fn parse_osc_payload(raw: &[u8]) -> Option<OscMetadataEvent> {
    let text = std::str::from_utf8(raw).ok()?;
    let (code, rest) = text.split_once(';')?;
    match code {
        // Window title (sanitized, bounded)
        "0" | "2" => {
            let clean: String = rest
                .chars()
                .filter(|c| !c.is_control())
                .take(128)
                .collect();
            if clean.is_empty() {
                None
            } else {
                Some(OscMetadataEvent::TitleChanged { title: clean })
            }
        }
        // OSC 7: file://host/path
        "7" => parse_osc7_cwd(rest).map(OscMetadataEvent::WorkingDirectory),
        // OSC 9;9: Windows Terminal / ConEmu / CMD native CWD sequence
        "9" => {
            if let Some(path_raw) = rest.strip_prefix("9;") {
                parse_osc99_cwd(path_raw).map(OscMetadataEvent::WorkingDirectory)
            } else {
                None
            }
        }
        // OSC 133: FinalTerm / Windows Terminal prompt integration
        "133" => match rest.chars().next()? {
            'A' => Some(OscMetadataEvent::PromptStart),
            'B' => Some(OscMetadataEvent::CommandStart),
            'C' => Some(OscMetadataEvent::CommandExecuted),
            'D' => {
                let code = rest
                    .split_once(';')
                    .and_then(|(_, c)| c.split(';').next())
                    .and_then(|c| c.parse::<i32>().ok());
                Some(OscMetadataEvent::CommandFinished { exit_code: code })
            }
            _ => None,
        },
        // Explicitly ignore OSC 52 (clipboard) and all unrecognized codes (Section 14).
        _ => None,
    }
}

fn parse_osc7_cwd(uri: &str) -> Option<CwdState> {
    let stripped = uri
        .strip_prefix("file://")
        .or_else(|| uri.strip_prefix("FILE://"))?;
    let slash_idx = stripped.find('/')?;
    let path_part = &stripped[slash_idx..];
    let decoded = percent_decode(path_part);
    // On Windows, file:///C:/Users/... has a leading slash before drive letter.
    let normalized = if decoded.len() >= 3
        && decoded.starts_with('/')
        && decoded.as_bytes()[1].is_ascii_alphabetic()
        && decoded.as_bytes()[2] == b':'
    {
        decoded[1..].replace('/', "\\")
    } else if decoded.len() >= 2
        && decoded.starts_with('/')
        && decoded.as_bytes()[1].is_ascii_alphabetic()
        && (decoded.len() == 2 || decoded.as_bytes()[2] == b'/')
    {
        // MSYS / Git Bash drive path: /c/Users/... -> C:\Users\...
        let drive = (decoded.as_bytes()[1] as char).to_ascii_uppercase();
        if decoded.len() == 2 {
            format!("{drive}:\\")
        } else {
            format!("{drive}:{}", decoded[2..].replace('/', "\\"))
        }
    } else {
        decoded
    };
    let trimmed = trim_trailing_win_separator(&normalized);
    if trimmed.is_empty() {
        return None;
    }
    Some(CwdState {
        directory: DirectoryRef::WindowsPath { path: trimmed },
        source: CwdSource::Osc7,
        confidence: CwdConfidence::Confirmed,
        updated_at: Utc::now(),
    })
}

fn parse_osc99_cwd(raw: &str) -> Option<CwdState> {
    let cleaned: String = raw
        .trim()
        .trim_matches('"')
        .chars()
        .filter(|c| !c.is_control())
        .collect();
    if cleaned.is_empty() {
        return None;
    }
    let normalized = if cleaned.len() >= 2
        && cleaned.as_bytes()[0].is_ascii_alphabetic()
        && cleaned.as_bytes()[1] == b':'
    {
        trim_trailing_win_separator(&cleaned.replace('/', "\\"))
    } else {
        cleaned
    };
    if normalized.is_empty() {
        return None;
    }
    Some(CwdState {
        directory: DirectoryRef::WindowsPath { path: normalized },
        source: CwdSource::Osc99,
        confidence: CwdConfidence::Confirmed,
        updated_at: Utc::now(),
    })
}

fn trim_trailing_win_separator(path: &str) -> String {
    let trimmed = path.trim();
    if trimmed.len() > 3 && trimmed.ends_with('\\') {
        trimmed.trim_end_matches('\\').to_string()
    } else {
        trimmed.to_string()
    }
}

/// Generated shell integration script paths stored inside tCosmos app data (never modifies user profiles).
#[derive(Debug, Clone)]
pub struct ShellIntegrationPaths {
    pub powershell_script: std::path::PathBuf,
    pub bash_script: std::path::PathBuf,
}

const POWERSHELL_INTEGRATION_SCRIPT: &str = r#"# tCosmos Shell Integration for PowerShell 5.1 & PowerShell 7
# Emits OSC 7 / OSC 9;9 (working directory) and OSC 133 (prompt/command lifecycle)
# without modifying user profile files or replacing custom prompts (Oh My Posh, Starship, etc.).
if (-not $Global:__TCosmosShellIntegrationLoaded) {
    $Global:__TCosmosShellIntegrationLoaded = $true
    $Global:__TCosmosHasExecutedCommand = $false
    $Global:__TCosmosOriginalPrompt = $function:prompt

    if ($env:TCOSMOS_HISTFILE -and (Get-Command Set-PSReadLineOption -ErrorAction SilentlyContinue)) {
        try {
            $histDir = Split-Path -Parent $env:TCOSMOS_HISTFILE
            if ($histDir -and -not (Test-Path $histDir)) {
                New-Item -ItemType Directory -Path $histDir -Force | Out-Null
            }
            Set-PSReadLineOption -HistorySavePath $env:TCOSMOS_HISTFILE -HistorySaveStyle SaveIncrementally
        } catch {
            # Ignore if PSReadLine is unavailable or constrained
        }
    }

    if (Get-Command PSConsoleHostReadLine -ErrorAction SilentlyContinue) {
        $Global:__TCosmosOriginalReadLine = $function:PSConsoleHostReadLine
        function Global:PSConsoleHostReadLine {
            $line = & $Global:__TCosmosOriginalReadLine
            $Global:__TCosmosHasExecutedCommand = $true
            [Console]::Write("$([char]27)]133;C$([char]7)")
            return $line
        }
    }

    function Global:prompt {
        $lastSuccess = $?
        $lastCode = $Global:LASTEXITCODE
        $esc = [char]27
        $bel = [char]7

        if ($Global:__TCosmosHasExecutedCommand) {
            $exitCode = if ($lastSuccess) { 0 } elseif ($null -ne $lastCode -and $lastCode -ne 0) { $lastCode } else { 1 }
            [Console]::Write("$esc]133;D;$exitCode$bel")
        }

        try {
            $loc = $ExecutionContext.SessionState.Path.CurrentLocation
            if ($loc -and $loc.Provider -and $loc.Provider.Name -eq 'FileSystem') {
                $winPath = $loc.ProviderPath
                if ($winPath) {
                    try { [System.IO.Directory]::SetCurrentDirectory($winPath) } catch {}
                    $uriPath = $winPath -replace '\\', '/'
                    $computer = if ($env:COMPUTERNAME) { $env:COMPUTERNAME } else { 'localhost' }
                    [Console]::Write("$esc]7;file://$computer/$uriPath$bel")
                    [Console]::Write("$esc]9;9;$winPath$bel")
                }
            }
        } catch {
            # Never interfere with the user's prompt on non-filesystem providers
        }

        [Console]::Write("$esc]133;A$bel")
        $out = if ($Global:__TCosmosOriginalPrompt) {
            & $Global:__TCosmosOriginalPrompt
        } else {
            "PS $($ExecutionContext.SessionState.Path.CurrentLocation)$('>' * ($nestedPromptLevel + 1)) "
        }
        $Global:LASTEXITCODE = $lastCode
        return "$out$esc]133;B$bel"
    }
}
"#;

const BASH_INTEGRATION_SCRIPT: &str = r#"# tCosmos Shell Integration for Git Bash
# Preserves standard login/interactive startup files while emitting OSC 7 / 9;9 and OSC 133.
if [ "${TCOSMOS_BASH_LOGIN:-0}" = "1" ]; then
    unset TCOSMOS_BASH_LOGIN
    [ -r /etc/profile ] && source /etc/profile
    if [ -r "$HOME/.bash_profile" ]; then
        source "$HOME/.bash_profile"
    elif [ -r "$HOME/.bash_login" ]; then
        source "$HOME/.bash_login"
    elif [ -r "$HOME/.profile" ]; then
        source "$HOME/.profile"
    fi
else
    [ -r "$HOME/.bashrc" ] && source "$HOME/.bashrc"
fi

if [ -n "${TCOSMOS_HISTFILE:-}" ]; then
    export HISTFILE="$TCOSMOS_HISTFILE"
    mkdir -p "$(dirname "$HISTFILE")" 2>/dev/null || true
    [ -z "${HISTSIZE:-}" ] || [ "${HISTSIZE:-0}" -lt 5000 ] 2>/dev/null && HISTSIZE=10000
    [ -z "${HISTFILESIZE:-}" ] || [ "${HISTFILESIZE:-0}" -lt 5000 ] 2>/dev/null && HISTFILESIZE=20000
    shopt -s histappend 2>/dev/null || true
fi

if [ -z "${__TCOSMOS_SHELL_INTEGRATION_LOADED:-}" ]; then
    __TCOSMOS_SHELL_INTEGRATION_LOADED=1
    __TCOSMOS_FIRST_PROMPT=1

    __tcosmos_prompt_command() {
        local exit_code=$?
        if [ "${__TCOSMOS_FIRST_PROMPT}" = "1" ]; then
            __TCOSMOS_FIRST_PROMPT=0
        else
            printf '\033]133;D;%s\007' "$exit_code"
        fi
        if [ -n "${TCOSMOS_HISTFILE:-}" ]; then
            history -a 2>/dev/null || true
        fi

        local win_pwd=""
        if win_pwd="$(pwd -W 2>/dev/null)" && [ -n "$win_pwd" ]; then
            printf '\033]9;9;%s\007' "$win_pwd"
            printf '\033]7;file://%s/%s\007' "${COMPUTERNAME:-localhost}" "$win_pwd"
        else
            printf '\033]7;file://%s%s\007' "${HOSTNAME:-localhost}" "$PWD"
        fi
    }

    if [ -n "${PROMPT_COMMAND:-}" ]; then
        PROMPT_COMMAND="__tcosmos_prompt_command;${PROMPT_COMMAND}"
    else
        PROMPT_COMMAND="__tcosmos_prompt_command"
    fi

    PS1="\[\033]133;A\007\]${PS1}\[\033]133;B\007\]"

    if [ "${BASH_VERSINFO[0]:-0}" -gt 4 ] || { [ "${BASH_VERSINFO[0]:-0}" -eq 4 ] && [ "${BASH_VERSINFO[1]:-0}" -ge 4 ]; }; then
        PS0="${PS0:-}\033]133;C\007"
    fi
fi
"#;

/// Ensure tCosmos shell integration scripts exist and are up to date in `base_dir`.
pub fn ensure_shell_integration_scripts(
    base_dir: &std::path::Path,
) -> Result<ShellIntegrationPaths, std::io::Error> {
    let dir = base_dir.join("shell-integration");
    std::fs::create_dir_all(&dir)?;

    let ps_path = dir.join("tcosmos-integration.ps1");
    let bash_path = dir.join("tcosmos-integration.sh");

    write_if_changed(&ps_path, POWERSHELL_INTEGRATION_SCRIPT)?;
    write_if_changed(&bash_path, BASH_INTEGRATION_SCRIPT)?;

    Ok(ShellIntegrationPaths {
        powershell_script: ps_path,
        bash_script: bash_path,
    })
}

pub fn sanitize_history_token(pane_id: &str) -> String {
    let token: String = pane_id
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '-' || c == '_' {
                c
            } else {
                '_'
            }
        })
        .collect();
    if token.is_empty() {
        "default".to_string()
    } else {
        token
    }
}

pub fn pane_history_file_path(
    base_dir: &std::path::Path,
    pane_id: &str,
    shell: ShellKind,
) -> std::path::PathBuf {
    let dir = base_dir.join("history");
    let token = sanitize_history_token(pane_id);
    match shell {
        ShellKind::PowerShell51 | ShellKind::PowerShell7 => dir.join(format!("{token}.ps_history")),
        ShellKind::GitBash => dir.join(format!("{token}.bash_history")),
        ShellKind::Cmd | ShellKind::Wsl | ShellKind::Custom => dir.join(format!("{token}.history")),
    }
}

pub fn remove_pane_history_files(base_dir: &std::path::Path, pane_id: &str) {
    let dir = base_dir.join("history");
    let token = sanitize_history_token(pane_id);
    for ext in ["ps_history", "bash_history", "history"] {
        let _ = std::fs::remove_file(dir.join(format!("{token}.{ext}")));
    }
}

fn write_if_changed(path: &std::path::Path, content: &str) -> Result<(), std::io::Error> {
    if let Ok(existing) = std::fs::read_to_string(path) {
        if existing == content {
            return Ok(());
        }
    }
    std::fs::write(path, content)
}

/// Build a CMD `PROMPT` value that emits native Windows Terminal OSC 9;9 CWD sequences
/// while preserving any user-configured `PROMPT`.
pub fn build_cmd_prompt_value(existing_prompt: Option<&str>) -> String {
    let base = existing_prompt
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("$P$G");
    if base.contains("]9;9;") {
        base.to_string()
    } else {
        format!("$e]9;9;$P$e\\{base}")
    }
}

/// Convert a Windows path like `C:\Users\dev\script.sh` to a Git Bash / MSYS path `/c/Users/dev/script.sh`.
pub fn windows_path_to_msys(path: &std::path::Path) -> String {
    let s = path.to_string_lossy().replace('\\', "/");
    if s.len() >= 2 && s.as_bytes()[0].is_ascii_alphabetic() && s.as_bytes()[1] == b':' {
        let drive = (s.as_bytes()[0] as char).to_ascii_lowercase();
        format!("/{drive}{}", &s[2..])
    } else {
        s
    }
}

fn percent_decode(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(hex) = std::str::from_utf8(&bytes[i + 1..i + 3]) {
                if let Ok(val) = u8::from_str_radix(hex, 16) {
                    out.push(val);
                    i += 3;
                    continue;
                }
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_osc7_and_osc133_and_ignores_osc52() {
        let mut parser = OscMetadataParser::new();
        let data = b"\x1b]7;file://HOST/D:/development/tCosmos%20App\x07\x1b]52;c;c2VjcmV0\x07\x1b]133;D;0\x1b\\";
        let events = parser.feed(data);
        assert_eq!(events.len(), 2);
        match &events[0] {
            OscMetadataEvent::WorkingDirectory(cwd) => {
                assert_eq!(
                    cwd.directory,
                    DirectoryRef::WindowsPath {
                        path: r"D:\development\tCosmos App".into()
                    }
                );
            }
            _ => panic!("expected OSC 7 working directory"),
        }
        assert_eq!(
            events[1],
            OscMetadataEvent::CommandFinished { exit_code: Some(0) }
        );
    }

    #[test]
    fn parses_osc99_and_msys_osc7() {
        let mut parser = OscMetadataParser::new();
        let data = b"\x1b]9;9;D:\\development\\tCosmos\\\x1b\\\x1b]7;file://HOST/c/Users/dev/project\x07";
        let events = parser.feed(data);
        assert_eq!(events.len(), 2);
        match &events[0] {
            OscMetadataEvent::WorkingDirectory(cwd) => {
                assert_eq!(cwd.source, CwdSource::Osc99);
                assert_eq!(
                    cwd.directory,
                    DirectoryRef::WindowsPath {
                        path: r"D:\development\tCosmos".into()
                    }
                );
            }
            _ => panic!("expected OSC 9;9 working directory"),
        }
        match &events[1] {
            OscMetadataEvent::WorkingDirectory(cwd) => {
                assert_eq!(cwd.source, CwdSource::Osc7);
                assert_eq!(
                    cwd.directory,
                    DirectoryRef::WindowsPath {
                        path: r"C:\Users\dev\project".into()
                    }
                );
            }
            _ => panic!("expected MSYS OSC 7 working directory"),
        }
    }

    #[test]
    fn cmd_prompt_preserves_custom_and_avoids_duplication() {
        assert_eq!(build_cmd_prompt_value(None), "$e]9;9;$P$e\\$P$G");
        assert_eq!(build_cmd_prompt_value(Some("$P$G ")), "$e]9;9;$P$e\\$P$G");
        let already = "$e]9;9;$P$e\\$P$G";
        assert_eq!(build_cmd_prompt_value(Some(already)), already);
    }

    #[test]
    fn no_profile_args_match_shell_semantics() {
        assert_eq!(
            no_profile_arguments(ShellKind::PowerShell51, &[]),
            vec!["-NoProfile"]
        );
        assert_eq!(no_profile_arguments(ShellKind::Cmd, &[]), vec!["/D"]);
        assert_eq!(
            no_profile_arguments(ShellKind::GitBash, &["--login".into(), "-i".into()]),
            vec!["--noprofile", "--norc", "-i"]
        );
    }
}
