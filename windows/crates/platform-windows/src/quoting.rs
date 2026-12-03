use std::ffi::{OsStr, OsString};
use std::path::Path;
use terminal_core::ShellKind;

/// Encode a single argument following Microsoft C Runtime (CommandLineToArgvW) rules.
/// Properly handles empty args, spaces, tabs, embedded quotes, trailing backslashes,
/// Unicode (including Romanian characters), and emoji.
pub fn quote_crt_arg_utf16(arg: &OsStr) -> Vec<u16> {
    let wide = environment::os_str_to_utf16(arg);
    if wide.is_empty() {
        return vec![b'"' as u16, b'"' as u16];
    }

    let needs_quotes = wide
        .iter()
        .any(|&c| c == b' ' as u16 || c == b'\t' as u16 || c == b'"' as u16);

    if !needs_quotes {
        return wide;
    }

    let mut out = Vec::with_capacity(wide.len() + 4);
    out.push(b'"' as u16);
    let mut backslashes = 0usize;

    for &c in &wide {
        if c == b'\\' as u16 {
            backslashes += 1;
        } else if c == b'"' as u16 {
            // Double all preceding backslashes, then escape the quote.
            for _ in 0..(backslashes * 2 + 1) {
                out.push(b'\\' as u16);
            }
            out.push(b'"' as u16);
            backslashes = 0;
        } else {
            for _ in 0..backslashes {
                out.push(b'\\' as u16);
            }
            backslashes = 0;
            out.push(c);
        }
    }

    // Double trailing backslashes before the closing quote.
    for _ in 0..(backslashes * 2) {
        out.push(b'\\' as u16);
    }
    out.push(b'"' as u16);
    out
}

/// Encode `lpCommandLine` (NUL-terminated mutable UTF-16) for `CreateProcessW`.
/// Always puts the quoted executable path in argv[0] followed by properly encoded arguments.
pub fn encode_command_line_for_shell(
    _shell_kind: ShellKind,
    executable: &Path,
    arguments: &[OsString],
) -> Vec<u16> {
    let mut cmd = Vec::new();
    // Always quote argv[0] if needed (or unconditionally quote executable path for safety with spaces).
    let exe_wide = environment::os_str_to_utf16(executable.as_os_str());
    cmd.push(b'"' as u16);
    cmd.extend_from_slice(&exe_wide);
    cmd.push(b'"' as u16);

    for arg in arguments {
        cmd.push(b' ' as u16);
        cmd.extend(quote_crt_arg_utf16(arg));
    }

    cmd.push(0);
    cmd
}

/// Helper to convert a UTF-16 encoded command line (without trailing NUL) to String for diagnostics.
pub fn decode_utf16_lossy(wide: &[u16]) -> String {
    let trimmed = match wide.iter().position(|&c| c == 0) {
        Some(pos) => &wide[..pos],
        None => wide,
    };
    String::from_utf16_lossy(trimmed)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn quote_str(s: &str) -> String {
        let w = quote_crt_arg_utf16(OsStr::new(s));
        String::from_utf16_lossy(&w)
    }

    #[test]
    fn crt_quoting_edge_cases() {
        assert_eq!(quote_str(""), "\"\"");
        assert_eq!(quote_str("simple"), "simple");
        assert_eq!(quote_str("hello world"), "\"hello world\"");
        assert_eq!(quote_str(r"C:\Program Files\"), r#""C:\Program Files\\""#);
        assert_eq!(quote_str(r#"a"b"#), r#""a\"b""#);
        assert_eq!(quote_str(r#"a\"b"#), r#""a\\\"b""#);
        assert_eq!(quote_str("șțăîâ 🚀"), "\"șțăîâ 🚀\"");
    }

    #[test]
    fn encodes_executable_and_arguments_with_nul_terminator() {
        let cmd = encode_command_line_for_shell(
            ShellKind::PowerShell51,
            Path::new(r"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe"),
            &[OsString::from("-NoProfile"), OsString::from("-NoLogo")],
        );
        assert_eq!(cmd.last(), Some(&0));
        assert_eq!(
            decode_utf16_lossy(&cmd),
            r#""C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NoLogo"#
        );
    }
}
