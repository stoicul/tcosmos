use crate::{EnvCollisionWarning, EnvSource, EnvironmentSnapshot};
use diagnostics::is_sensitive_env_name;
use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::path::Path;
use terminal_core::{EnvironmentBaseMode, ShellKind};

/// Documented CMD command-line / consumer practical warning threshold (Section 7.4).
pub const CMD_LENGTH_WARNING_THRESHOLD: usize = 8_191;
/// Individual Win32 environment variable ceiling warning threshold (32,767 UTF-16 code units).
pub const WIN32_VALUE_WARNING_THRESHOLD: usize = 32_767;
/// Threshold to highlight unusually long individual values.
pub const LONG_VALUE_WARNING_THRESHOLD: usize = 4_096;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct EnvVariableSummary {
    pub name: String,
    pub name_utf16_len: usize,
    pub value_utf16_len: usize,
    pub source: EnvSource,
    pub is_hidden_drive: bool,
    pub is_sensitive: bool,
    pub is_empty: bool,
    /// Only populated when explicitly requested in interactive UI (never in redacted reports/logs).
    pub value_preview: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct PathEntryDiagnostic {
    pub index: usize,
    pub raw: String,
    pub is_empty: bool,
    pub is_duplicate_candidate: bool,
    pub is_unc_or_network: bool,
    pub has_unresolved_placeholder: bool,
    pub has_malformed_quotes: bool,
    pub exists: Option<bool>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct PathDiagnostics {
    pub present: bool,
    pub total_utf16_len: usize,
    pub entry_count: usize,
    pub empty_entry_count: usize,
    pub duplicate_candidate_count: usize,
    pub missing_directory_count: usize,
    pub network_path_count: usize,
    pub unresolved_placeholder_count: usize,
    pub malformed_quote_count: usize,
    pub entries: Vec<PathEntryDiagnostic>,
    /// Preview-only deduplication proposal (never auto-applied; Section 7.4).
    pub proposed_dedup_entry_count: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct PsModulePathDiagnostics {
    pub present: bool,
    pub total_utf16_len: usize,
    pub entry_count: usize,
    pub has_powershell51_paths: bool,
    pub has_powershell7_paths: bool,
    pub warnings: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct EnvironmentDiagnosticReport {
    pub mode: EnvironmentBaseMode,
    pub variable_count: usize,
    pub total_utf16_block_units: usize,
    pub max_variable_name: Option<String>,
    pub max_variable_value_utf16_len: usize,
    pub collisions: Vec<EnvCollisionWarning>,
    pub warnings: Vec<String>,
    pub missing_core_variables: Vec<String>,
    pub path_diagnostics: PathDiagnostics,
    pub ps_module_path_diagnostics: PsModulePathDiagnostics,
    pub variables: Vec<EnvVariableSummary>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct EnvDiffItem {
    pub name: String,
    pub base_utf16_len: Option<usize>,
    pub target_utf16_len: Option<usize>,
    pub base_source: Option<EnvSource>,
    pub target_source: Option<EnvSource>,
    pub is_sensitive: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct EnvironmentDiffReport {
    pub base_mode: EnvironmentBaseMode,
    pub target_mode: EnvironmentBaseMode,
    pub base_total_utf16_units: usize,
    pub target_total_utf16_units: usize,
    pub added: Vec<EnvDiffItem>,
    pub removed: Vec<EnvDiffItem>,
    pub changed: Vec<EnvDiffItem>,
    pub unchanged_count: usize,
}

/// Inspect an `EnvironmentSnapshot` using UTF-16 code-unit accounting and shell-specific rules.
/// `include_values` must be `false` for logs, CLI `--lengths-only`, and redacted exports.
pub fn inspect_environment(
    snapshot: &EnvironmentSnapshot,
    shell_hint: Option<ShellKind>,
    check_path_existence: bool,
    include_values: bool,
) -> EnvironmentDiagnosticReport {
    let mut variables = Vec::with_capacity(snapshot.entries().len());
    let mut warnings = Vec::new();
    let mut max_name = None;
    let mut max_len = 0usize;

    for entry in snapshot.entries() {
        let name = entry.name_lossy();
        let val_len = entry.value_utf16_len();
        let name_len = entry.name_utf16_len();
        let sensitive = is_sensitive_env_name(&name);

        if val_len > max_len {
            max_len = val_len;
            max_name = Some(name.clone());
        }

        if val_len >= WIN32_VALUE_WARNING_THRESHOLD {
            warnings.push(format!(
                "Variable '{name}' value length ({val_len} UTF-16 units) reaches or exceeds the Win32 32,767-character limit."
            ));
        } else if val_len >= CMD_LENGTH_WARNING_THRESHOLD {
            let extra = match shell_hint {
                Some(ShellKind::Cmd) => " (exceeds CMD's 8,191-character command-line limit)",
                _ => " (exceeds 8,191 UTF-16 units; may impact CMD or legacy consumers)",
            };
            warnings.push(format!(
                "Variable '{name}' is unusually long ({val_len} UTF-16 units){extra}."
            ));
        } else if val_len >= LONG_VALUE_WARNING_THRESHOLD && !name.eq_ignore_ascii_case("PATH") {
            warnings.push(format!(
                "Variable '{name}' has a large value ({val_len} UTF-16 units)."
            ));
        }

        let preview = if include_values && !sensitive {
            Some(entry.value_lossy())
        } else {
            None
        };

        variables.push(EnvVariableSummary {
            name,
            name_utf16_len: name_len,
            value_utf16_len: val_len,
            source: entry.source,
            is_hidden_drive: entry.is_hidden_drive,
            is_sensitive: sensitive,
            is_empty: val_len == 0,
            value_preview: preview,
        });
    }

    for col in &snapshot.collisions {
        warnings.push(col.reason.clone());
    }

    let core_vars = [
        "COMSPEC",
        "SystemRoot",
        "WINDIR",
        "USERPROFILE",
        "TEMP",
        "TMP",
        "PATHEXT",
    ];
    let missing_core_variables: Vec<String> = core_vars
        .iter()
        .filter(|&&k| snapshot.get(k).is_none())
        .map(|s| (*s).to_string())
        .collect();
    if !missing_core_variables.is_empty() {
        warnings.push(format!(
            "Core Windows variables missing from snapshot: {}",
            missing_core_variables.join(", ")
        ));
    }

    let path_diagnostics = analyze_path(snapshot, check_path_existence);
    if path_diagnostics.duplicate_candidate_count > 0 {
        warnings.push(format!(
            "PATH contains {} case-insensitive duplicate candidate(s) (previewable; not auto-modified).",
            path_diagnostics.duplicate_candidate_count
        ));
    }
    if path_diagnostics.malformed_quote_count > 0 {
        warnings.push(format!(
            "PATH contains {} entry/entries with unbalanced quotes.",
            path_diagnostics.malformed_quote_count
        ));
    }
    if path_diagnostics.unresolved_placeholder_count > 0 {
        warnings.push(format!(
            "PATH contains {} unresolved %VAR% placeholder(s).",
            path_diagnostics.unresolved_placeholder_count
        ));
    }

    let ps_module_path_diagnostics = analyze_ps_module_path(snapshot, shell_hint);
    warnings.extend(ps_module_path_diagnostics.warnings.clone());

    EnvironmentDiagnosticReport {
        mode: snapshot.mode,
        variable_count: snapshot.entries().len(),
        total_utf16_block_units: snapshot.total_utf16_block_units(),
        max_variable_name: max_name,
        max_variable_value_utf16_len: max_len,
        collisions: snapshot.collisions.clone(),
        warnings,
        missing_core_variables,
        path_diagnostics,
        ps_module_path_diagnostics,
        variables,
    }
}

fn analyze_path(snapshot: &EnvironmentSnapshot, check_existence: bool) -> PathDiagnostics {
    let Some(entry) = snapshot.get("PATH") else {
        return PathDiagnostics {
            present: false,
            total_utf16_len: 0,
            entry_count: 0,
            empty_entry_count: 0,
            duplicate_candidate_count: 0,
            missing_directory_count: 0,
            network_path_count: 0,
            unresolved_placeholder_count: 0,
            malformed_quote_count: 0,
            entries: Vec::new(),
            proposed_dedup_entry_count: 0,
        };
    };

    let raw_value = entry.value_lossy();
    let total_utf16_len = entry.value_utf16_len();
    let segments = split_windows_path(&raw_value);

    let mut seen_normalized = HashSet::new();
    let mut entries = Vec::with_capacity(segments.len());
    let mut empty_entry_count = 0;
    let mut duplicate_candidate_count = 0;
    let mut missing_directory_count = 0;
    let mut network_path_count = 0;
    let mut unresolved_placeholder_count = 0;
    let mut malformed_quote_count = 0;

    for (index, seg) in segments.into_iter().enumerate() {
        let is_empty = seg.trim().is_empty();
        if is_empty {
            empty_entry_count += 1;
        }
        let quote_count = seg.chars().filter(|&c| c == '"').count();
        let has_malformed_quotes = quote_count % 2 != 0;
        if has_malformed_quotes {
            malformed_quote_count += 1;
        }

        let unquoted = seg.trim().trim_matches('"');
        let is_unc_or_network = unquoted.starts_with(r"\\");
        if is_unc_or_network {
            network_path_count += 1;
        }

        let has_unresolved_placeholder = contains_unresolved_percent_var(unquoted);
        if has_unresolved_placeholder {
            unresolved_placeholder_count += 1;
        }

        let normalized = normalize_path_for_dedup(unquoted);
        let is_duplicate_candidate = if is_empty {
            false
        } else {
            !seen_normalized.insert(normalized)
        };
        if is_duplicate_candidate {
            duplicate_candidate_count += 1;
        }

        // Never block on offline UNC/network paths during synchronous inspection (Section 7.4).
        let exists = if !check_existence || is_empty || is_unc_or_network || has_unresolved_placeholder {
            None
        } else {
            let ex = Path::new(unquoted).exists();
            if !ex {
                missing_directory_count += 1;
            }
            Some(ex)
        };

        entries.push(PathEntryDiagnostic {
            index,
            raw: seg,
            is_empty,
            is_duplicate_candidate,
            is_unc_or_network,
            has_unresolved_placeholder,
            has_malformed_quotes,
            exists,
        });
    }

    let proposed_dedup_entry_count = entries
        .iter()
        .filter(|e| !e.is_empty && !e.is_duplicate_candidate)
        .count();

    PathDiagnostics {
        present: true,
        total_utf16_len,
        entry_count: entries.len(),
        empty_entry_count,
        duplicate_candidate_count,
        missing_directory_count,
        network_path_count,
        unresolved_placeholder_count,
        malformed_quote_count,
        entries,
        proposed_dedup_entry_count,
    }
}

/// Split Windows PATH respecting quoted segments containing semicolons.
fn split_windows_path(val: &str) -> Vec<String> {
    if val.is_empty() {
        return Vec::new();
    }
    let mut parts = Vec::new();
    let mut current = String::new();
    let mut in_quotes = false;
    for ch in val.chars() {
        match ch {
            '"' => {
                in_quotes = !in_quotes;
                current.push(ch);
            }
            ';' if !in_quotes => {
                parts.push(std::mem::take(&mut current));
            }
            _ => current.push(ch),
        }
    }
    parts.push(current);
    parts
}

fn normalize_path_for_dedup(p: &str) -> String {
    let trimmed = p.trim();
    let no_trailing = if trimmed.len() > 3 && (trimmed.ends_with('\\') || trimmed.ends_with('/')) {
        trimmed.trim_end_matches(['\\', '/'])
    } else {
        trimmed
    };
    no_trailing.replace('/', "\\").to_ascii_lowercase()
}

fn contains_unresolved_percent_var(s: &str) -> bool {
    let bytes = s.as_bytes();
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' {
            if let Some(rel) = bytes[i + 1..].iter().position(|&b| b == b'%') {
                if rel > 0 {
                    return true;
                }
                i += 2;
                continue;
            }
        }
        i += 1;
    }
    false
}

fn analyze_ps_module_path(
    snapshot: &EnvironmentSnapshot,
    shell_hint: Option<ShellKind>,
) -> PsModulePathDiagnostics {
    let Some(entry) = snapshot.get("PSModulePath") else {
        return PsModulePathDiagnostics {
            present: false,
            total_utf16_len: 0,
            entry_count: 0,
            has_powershell51_paths: false,
            has_powershell7_paths: false,
            warnings: Vec::new(),
        };
    };

    let val = entry.value_lossy();
    let total_utf16_len = entry.value_utf16_len();
    let segments = split_windows_path(&val);
    let mut has_ps51 = false;
    let mut has_ps7 = false;
    let mut seen = HashSet::new();
    let mut repeated = 0usize;

    for seg in &segments {
        let lower = seg.to_ascii_lowercase();
        if lower.contains("windowspowershell") {
            has_ps51 = true;
        }
        if lower.contains(r"\powershell\7") || lower.contains(r"\powershell\modules") {
            has_ps7 = true;
        }
        let norm = normalize_path_for_dedup(seg);
        if !norm.is_empty() && !seen.insert(norm) {
            repeated += 1;
        }
    }

    let mut warnings = Vec::new();
    if total_utf16_len >= 4_096 {
        warnings.push(format!(
            "PSModulePath is large ({total_utf16_len} UTF-16 units across {} entries).",
            segments.len()
        ));
    }
    if repeated > 0 {
        warnings.push(format!(
            "PSModulePath contains {repeated} repeated entry/entries (possible growth across nested launches)."
        ));
    }
    if matches!(shell_hint, Some(ShellKind::PowerShell51)) && has_ps7 {
        warnings.push(
            "PSModulePath contains PowerShell 7 module paths while targeting Windows PowerShell 5.1."
                .to_string(),
        );
    }

    PsModulePathDiagnostics {
        present: true,
        total_utf16_len,
        entry_count: segments.len(),
        has_powershell51_paths: has_ps51,
        has_powershell7_paths: has_ps7,
        warnings,
    }
}

/// Compare two environment snapshots (lengths and provenance only — values are never exposed).
pub fn compare_environments(
    base: &EnvironmentSnapshot,
    target: &EnvironmentSnapshot,
) -> EnvironmentDiffReport {
    let mut added = Vec::new();
    let mut removed = Vec::new();
    let mut changed = Vec::new();
    let mut unchanged_count = 0usize;

    for t_entry in target.entries() {
        let name = t_entry.name_lossy();
        match base.get(&name) {
            None => added.push(EnvDiffItem {
                is_sensitive: is_sensitive_env_name(&name),
                name,
                base_utf16_len: None,
                target_utf16_len: Some(t_entry.value_utf16_len()),
                base_source: None,
                target_source: Some(t_entry.source),
            }),
            Some(b_entry) => {
                if b_entry.value != t_entry.value {
                    changed.push(EnvDiffItem {
                        is_sensitive: is_sensitive_env_name(&name),
                        name,
                        base_utf16_len: Some(b_entry.value_utf16_len()),
                        target_utf16_len: Some(t_entry.value_utf16_len()),
                        base_source: Some(b_entry.source),
                        target_source: Some(t_entry.source),
                    });
                } else {
                    unchanged_count += 1;
                }
            }
        }
    }

    for b_entry in base.entries() {
        let name = b_entry.name_lossy();
        if target.get(&name).is_none() {
            removed.push(EnvDiffItem {
                is_sensitive: is_sensitive_env_name(&name),
                name,
                base_utf16_len: Some(b_entry.value_utf16_len()),
                target_utf16_len: None,
                base_source: Some(b_entry.source),
                target_source: None,
            });
        }
    }

    EnvironmentDiffReport {
        base_mode: base.mode,
        target_mode: target.mode,
        base_total_utf16_units: base.total_utf16_block_units(),
        target_total_utf16_units: target.total_utf16_block_units(),
        added,
        removed,
        changed,
        unchanged_count,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::OsString;
    use terminal_core::NativeEnvPair;

    fn make_pair(k: &str, v: &str) -> NativeEnvPair {
        NativeEnvPair {
            name: OsString::from(k),
            value: OsString::from(v),
        }
    }

    #[test]
    fn analyzes_path_duplicates_placeholders_and_long_values() {
        let huge = "A".repeat(9_000);
        let snap = EnvironmentSnapshot::from_native_pairs(
            EnvironmentBaseMode::Inherit,
            EnvSource::Inherited,
            vec![
                make_pair(
                    "PATH",
                    r#"C:\Windows;c:\windows\;\\server\share;%UNRESOLVED%\bin;;"broken"#,
                ),
                make_pair("HUGE_VAR", &huge),
                make_pair("PSModulePath", r"C:\Program Files\PowerShell\7\Modules;C:\Windows\System32\WindowsPowerShell\v1.0\Modules"),
            ],
        );

        let report = inspect_environment(&snap, Some(ShellKind::PowerShell51), false, false);
        assert_eq!(report.path_diagnostics.duplicate_candidate_count, 1);
        assert_eq!(report.path_diagnostics.network_path_count, 1);
        assert_eq!(report.path_diagnostics.unresolved_placeholder_count, 1);
        assert_eq!(report.path_diagnostics.empty_entry_count, 1);
        assert_eq!(report.max_variable_name.as_deref(), Some("HUGE_VAR"));
        assert_eq!(report.max_variable_value_utf16_len, 9_000);
        assert!(report
            .ps_module_path_diagnostics
            .warnings
            .iter()
            .any(|w| w.contains("PowerShell 7")));
        // Redacted by default: no raw value previews
        assert!(report.variables.iter().all(|v| v.value_preview.is_none()));
    }

    #[test]
    fn compares_two_snapshots_without_exposing_values() {
        let a = EnvironmentSnapshot::from_native_pairs(
            EnvironmentBaseMode::Inherit,
            EnvSource::Inherited,
            vec![
                make_pair("SAME", "1"),
                make_pair("CHANGED", "short"),
                make_pair("ONLY_IN_BASE", "secret"),
            ],
        );
        let b = EnvironmentSnapshot::from_native_pairs(
            EnvironmentBaseMode::Fresh,
            EnvSource::FreshWindowsLogin,
            vec![
                make_pair("SAME", "1"),
                make_pair("CHANGED", "much_longer_value"),
                make_pair("ONLY_IN_TARGET", "new"),
            ],
        );
        let diff = compare_environments(&a, &b);
        assert_eq!(diff.unchanged_count, 1);
        assert_eq!(diff.added.len(), 1);
        assert_eq!(diff.removed.len(), 1);
        assert_eq!(diff.changed.len(), 1);
        assert_eq!(diff.changed[0].base_utf16_len, Some(5));
        assert_eq!(diff.changed[0].target_utf16_len, Some(17));
    }
}
