use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use std::cmp::Ordering;
use std::ffi::{OsStr, OsString};
use terminal_core::{EnvOverlayOp, EnvironmentBaseMode, NativeEnvPair};
use thiserror::Error;

/// Prefix for tCosmos-internal variables that should never leak into child shells (Section 7.3).
pub const INTERNAL_ENV_PREFIX: &str = "TCOSMOS_INTERNAL_";

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum EnvSource {
    Inherited,
    FreshWindowsLogin,
    MinimalDiagnostic,
    ProfileOverride,
    RecoveryOverride,
    HiddenDrive,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct EnvCollisionWarning {
    pub kept_name: String,
    pub replaced_name: String,
    pub reason: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EnvEntry {
    pub name: OsString,
    pub value: OsString,
    pub source: EnvSource,
    pub is_hidden_drive: bool,
}

impl EnvEntry {
    pub fn name_lossy(&self) -> String {
        self.name.to_string_lossy().into_owned()
    }

    pub fn value_lossy(&self) -> String {
        self.value.to_string_lossy().into_owned()
    }

    /// Length of variable name in UTF-16 code units (exact Windows measurement).
    pub fn name_utf16_len(&self) -> usize {
        os_str_utf16_len(&self.name)
    }

    /// Length of variable value in UTF-16 code units (exact Windows measurement).
    pub fn value_utf16_len(&self) -> usize {
        os_str_utf16_len(&self.value)
    }
}

#[derive(Debug, Error)]
pub enum EnvModelError {
    #[error("environment variable name cannot be empty")]
    EmptyName,
    #[error("environment variable name '{name}' contains NUL or '=' characters")]
    InvalidName { name: String },
    #[error("environment variable value for '{name}' contains NUL characters")]
    InvalidValue { name: String },
}

/// Immutable, Windows-compatible environment snapshot with provenance and collision tracking.
#[derive(Debug, Clone)]
pub struct EnvironmentSnapshot {
    pub mode: EnvironmentBaseMode,
    pub captured_at: DateTime<Utc>,
    entries: Vec<EnvEntry>,
    pub collisions: Vec<EnvCollisionWarning>,
}

impl EnvironmentSnapshot {
    /// Build a snapshot from raw native pairs (e.g. from `GetEnvironmentStringsW` or `CreateEnvironmentBlock`).
    /// Preserves hidden drive entries (`=C:`) and filters only `TCOSMOS_INTERNAL_*`.
    pub fn from_native_pairs(
        mode: EnvironmentBaseMode,
        source: EnvSource,
        pairs: Vec<NativeEnvPair>,
    ) -> Self {
        let mut entries: Vec<EnvEntry> = Vec::with_capacity(pairs.len());
        let mut collisions = Vec::new();

        for pair in pairs {
            let name_lossy = pair.name.to_string_lossy();
            if name_lossy.is_empty() {
                continue;
            }
            if contains_nul(&pair.name) || contains_nul(&pair.value) {
                continue;
            }
            // Filter ONLY our own explicitly identified internal variables (Section 7.3).
            if name_lossy
                .to_ascii_uppercase()
                .starts_with(INTERNAL_ENV_PREFIX)
            {
                continue;
            }

            let is_hidden_drive = is_valid_hidden_drive_name(&name_lossy);
            if !is_hidden_drive && name_lossy.contains('=') {
                continue;
            }

            let entry_source = if is_hidden_drive {
                EnvSource::HiddenDrive
            } else {
                source
            };

            if let Some(pos) = entries
                .iter()
                .position(|e| windows_ordinal_eq(&e.name, &pair.name))
            {
                let old_name = entries[pos].name_lossy();
                let new_name = pair.name.to_string_lossy().into_owned();
                collisions.push(EnvCollisionWarning {
                    kept_name: new_name.clone(),
                    replaced_name: old_name,
                    reason: format!(
                        "Duplicate case-insensitive environment key detected for '{new_name}'"
                    ),
                });
                entries[pos] = EnvEntry {
                    name: pair.name,
                    value: pair.value,
                    source: entry_source,
                    is_hidden_drive,
                };
            } else {
                entries.push(EnvEntry {
                    name: pair.name,
                    value: pair.value,
                    source: entry_source,
                    is_hidden_drive,
                });
            }
        }

        // Sort deterministically according to Windows ordinal case-insensitive ordering (Section 7.3).
        entries.sort_by(|a, b| windows_ordinal_cmp(&a.name, &b.name));

        Self {
            mode,
            captured_at: Utc::now(),
            entries,
            collisions,
        }
    }

    pub fn entries(&self) -> &[EnvEntry] {
        &self.entries
    }

    pub fn get(&self, name: &str) -> Option<&EnvEntry> {
        let target = OsStr::new(name);
        self.entries
            .iter()
            .find(|e| windows_ordinal_eq(&e.name, target))
    }

    pub fn get_value_lossy(&self, name: &str) -> Option<String> {
        self.get(name).map(EnvEntry::value_lossy)
    }

    /// Return a new immutable snapshot with declarative overlays applied (Section 7.3).
    pub fn with_overlays(
        &self,
        ops: &[EnvOverlayOp],
        source: EnvSource,
    ) -> Result<Self, EnvModelError> {
        let mut next = self.clone();
        next.captured_at = Utc::now();

        for op in ops {
            match op {
                EnvOverlayOp::Set { name, value } => {
                    validate_user_env_name(name)?;
                    validate_env_value(name, value)?;
                    next.upsert_entry(OsString::from(name), OsString::from(value), source);
                }
                EnvOverlayOp::Remove { name } => {
                    validate_user_env_name(name)?;
                    let target = OsStr::new(name);
                    next.entries
                        .retain(|e| !windows_ordinal_eq(&e.name, target));
                }
                EnvOverlayOp::PrependPath { name, entry } => {
                    validate_user_env_name(name)?;
                    validate_env_value(name, entry)?;
                    let existing = next.get(name).map(EnvEntry::value_lossy);
                    let updated = match existing {
                        Some(cur) if !cur.is_empty() => format!("{entry};{cur}"),
                        _ => entry.clone(),
                    };
                    next.upsert_entry(OsString::from(name), OsString::from(updated), source);
                }
                EnvOverlayOp::AppendPath { name, entry } => {
                    validate_user_env_name(name)?;
                    validate_env_value(name, entry)?;
                    let existing = next.get(name).map(EnvEntry::value_lossy);
                    let updated = match existing {
                        Some(cur) if !cur.is_empty() => format!("{cur};{entry}"),
                        _ => entry.clone(),
                    };
                    next.upsert_entry(OsString::from(name), OsString::from(updated), source);
                }
            }
        }

        next.entries
            .sort_by(|a, b| windows_ordinal_cmp(&a.name, &b.name));
        Ok(next)
    }

    fn upsert_entry(&mut self, name: OsString, value: OsString, source: EnvSource) {
        if let Some(pos) = self
            .entries
            .iter()
            .position(|e| windows_ordinal_eq(&e.name, &name))
        {
            let existing_name = self.entries[pos].name_lossy();
            let incoming_name = name.to_string_lossy().into_owned();
            if existing_name != incoming_name {
                self.collisions.push(EnvCollisionWarning {
                    kept_name: existing_name.clone(),
                    replaced_name: incoming_name.clone(),
                    reason: format!(
                        "Overlay '{incoming_name}' matched existing key '{existing_name}' case-insensitively"
                    ),
                });
            }
            // Preserve canonical existing spelling when overriding (e.g. Path vs PATH).
            self.entries[pos].value = value;
            self.entries[pos].source = source;
        } else {
            self.entries.push(EnvEntry {
                name,
                value,
                source,
                is_hidden_drive: false,
            });
        }
    }

    /// Convert to sorted native pairs suitable for `LaunchSpec` and UTF-16 block serialization.
    pub fn to_native_pairs(&self) -> Vec<NativeEnvPair> {
        self.entries
            .iter()
            .map(|e| NativeEnvPair {
                name: e.name.clone(),
                value: e.value.clone(),
            })
            .collect()
    }

    /// Total size of the serialized UTF-16 environment block in UTF-16 code units,
    /// including `=`, per-entry NUL terminators, and the trailing NUL.
    pub fn total_utf16_block_units(&self) -> usize {
        if self.entries.is_empty() {
            // Empty Unicode environment block is two NUL UTF-16 code units: [0, 0].
            return 2;
        }
        let entries_sum: usize = self
            .entries
            .iter()
            .map(|e| e.name_utf16_len() + 1 + e.value_utf16_len() + 1)
            .sum();
        entries_sum + 1
    }
}

/// Validate a user-supplied environment variable name (Section 7.3).
/// Rejects empty names, NULs, and arbitrary names containing `=` (including leading `=`).
pub fn validate_user_env_name(name: &str) -> Result<(), EnvModelError> {
    if name.is_empty() {
        return Err(EnvModelError::EmptyName);
    }
    if name.contains('\0') || name.contains('=') {
        return Err(EnvModelError::InvalidName {
            name: name.to_string(),
        });
    }
    Ok(())
}

pub fn validate_env_value(name: &str, value: &str) -> Result<(), EnvModelError> {
    if value.contains('\0') {
        return Err(EnvModelError::InvalidValue {
            name: name.to_string(),
        });
    }
    Ok(())
}

/// Hidden Windows drive-current-directory entries have form `=C:` or `=::` or `=ExitCode`.
pub fn is_valid_hidden_drive_name(name: &str) -> bool {
    if !name.starts_with('=') {
        return false;
    }
    let rest = &name[1..];
    !rest.is_empty() && !rest.contains('=') && !rest.contains('\0')
}

/// Parse a raw double-NUL-terminated UTF-16 environment block into `NativeEnvPair`s.
/// Handles hidden drive-current-directory entries such as `=C:=C:\Windows` properly!
pub fn parse_utf16_env_block(wide: &[u16]) -> Vec<NativeEnvPair> {
    let mut pairs = Vec::new();
    let mut start = 0;

    while start < wide.len() {
        if wide[start] == 0 {
            break;
        }
        let mut end = start;
        while end < wide.len() && wide[end] != 0 {
            end += 1;
        }
        let entry = &wide[start..end];
        if !entry.is_empty() {
            // If entry starts with '=', search for '=' starting at index 1 (hidden drive entry like "=C:=C:\foo").
            let search_offset = if entry[0] == b'=' as u16 { 1 } else { 0 };
            if let Some(rel_eq) = entry[search_offset..]
                .iter()
                .position(|&c| c == b'=' as u16)
            {
                let eq_idx = search_offset + rel_eq;
                let name = wide_slice_to_os_string(&entry[..eq_idx]);
                let value = wide_slice_to_os_string(&entry[eq_idx + 1..]);
                pairs.push(NativeEnvPair { name, value });
            }
        }
        start = end + 1;
    }

    pairs
}

/// Serialize `NativeEnvPair`s into a sorted double-NUL-terminated UTF-16 block for `CreateProcessW`.
pub fn serialize_utf16_env_block(pairs: &[NativeEnvPair]) -> Vec<u16> {
    let mut sorted: Vec<&NativeEnvPair> = pairs.iter().collect();
    sorted.sort_by(|a, b| windows_ordinal_cmp(&a.name, &b.name));

    let mut out = Vec::new();
    if sorted.is_empty() {
        out.push(0);
        out.push(0);
        return out;
    }

    for pair in sorted {
        extend_os_str_utf16(&mut out, &pair.name);
        out.push(b'=' as u16);
        extend_os_str_utf16(&mut out, &pair.value);
        out.push(0);
    }
    out.push(0);
    out
}

pub fn os_str_to_utf16(s: &OsStr) -> Vec<u16> {
    let mut buf = Vec::new();
    extend_os_str_utf16(&mut buf, s);
    buf
}

fn extend_os_str_utf16(out: &mut Vec<u16>, s: &OsStr) {
    #[cfg(windows)]
    {
        use std::os::windows::ffi::OsStrExt;
        out.extend(s.encode_wide());
    }
    #[cfg(not(windows))]
    {
        out.extend(s.to_string_lossy().encode_utf16());
    }
}

fn wide_slice_to_os_string(wide: &[u16]) -> OsString {
    #[cfg(windows)]
    {
        use std::os::windows::ffi::OsStringExt;
        OsString::from_wide(wide)
    }
    #[cfg(not(windows))]
    {
        OsString::from(String::from_utf16_lossy(wide))
    }
}

pub fn os_str_utf16_len(s: &OsStr) -> usize {
    #[cfg(windows)]
    {
        use std::os::windows::ffi::OsStrExt;
        s.encode_wide().count()
    }
    #[cfg(not(windows))]
    {
        s.to_string_lossy().encode_utf16().count()
    }
}

fn contains_nul(s: &OsStr) -> bool {
    os_str_to_utf16(s).contains(&0)
}

/// Windows-compatible ordinal case-insensitive comparison.
/// Uses `CompareStringOrdinal` semantics (invariant uppercase UTF-16 code unit ordering).
pub fn windows_ordinal_cmp(a: &OsStr, b: &OsStr) -> Ordering {
    let aw = os_str_to_utf16(a);
    let bw = os_str_to_utf16(b);
    let mut ai = aw.iter().map(|&u| uppercase_bmp_ordinal(u));
    let mut bi = bw.iter().map(|&u| uppercase_bmp_ordinal(u));
    loop {
        match (ai.next(), bi.next()) {
            (Some(ac), Some(bc)) => {
                if ac != bc {
                    return ac.cmp(&bc);
                }
            }
            (Some(_), None) => return Ordering::Greater,
            (None, Some(_)) => return Ordering::Less,
            (None, None) => return Ordering::Equal,
        }
    }
}

pub fn windows_ordinal_eq(a: &OsStr, b: &OsStr) -> bool {
    windows_ordinal_cmp(a, b) == Ordering::Equal
}

fn uppercase_bmp_ordinal(u: u16) -> u16 {
    if (b'a' as u16..=b'z' as u16).contains(&u) {
        return u - 32;
    }
    if let Some(ch) = char::from_u32(u as u32) {
        let mut upper = ch.to_uppercase();
        if let Some(first) = upper.next() {
            if upper.next().is_none() && (first as u32) <= 0xFFFF {
                return first as u16;
            }
        }
    }
    u
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pair(k: &str, v: &str) -> NativeEnvPair {
        NativeEnvPair {
            name: OsString::from(k),
            value: OsString::from(v),
        }
    }

    #[test]
    fn preserves_hidden_drive_entries_and_roundtrips_utf16() {
        let pairs = vec![
            pair("=C:", r"C:\Users\Dev"),
            pair("Path", r"C:\Windows\System32"),
            pair("EMPTY_VAR", ""),
            pair("UNICODE_VAR", "Română 🚀"),
        ];
        let block = serialize_utf16_env_block(&pairs);
        assert_eq!(block[block.len() - 2..], [0, 0]);
        let parsed = parse_utf16_env_block(&block);
        assert_eq!(parsed.len(), 4);

        let snap = EnvironmentSnapshot::from_native_pairs(
            EnvironmentBaseMode::Inherit,
            EnvSource::Inherited,
            parsed,
        );
        assert_eq!(snap.get_value_lossy("=C:").as_deref(), Some(r"C:\Users\Dev"));
        assert_eq!(snap.get_value_lossy("EMPTY_VAR").as_deref(), Some(""));
        assert!(snap.get("MISSING_VAR").is_none());
        assert_eq!(snap.get_value_lossy("UNICODE_VAR").as_deref(), Some("Română 🚀"));
    }

    #[test]
    fn detects_path_case_collisions_and_applies_overlays_immutably() {
        let pairs = vec![
            pair("Path", r"C:\Windows"),
            pair("PATH", r"C:\Windows;C:\Tools"),
            pair("TCOSMOS_INTERNAL_SECRET", "should-be-filtered"),
        ];
        let snap = EnvironmentSnapshot::from_native_pairs(
            EnvironmentBaseMode::Inherit,
            EnvSource::Inherited,
            pairs,
        );
        assert_eq!(snap.collisions.len(), 1);
        assert!(snap.get("TCOSMOS_INTERNAL_SECRET").is_none());

        let overlaid = snap
            .with_overlays(
                &[
                    EnvOverlayOp::PrependPath {
                        name: "path".into(),
                        entry: r"D:\Bin".into(),
                    },
                    EnvOverlayOp::Set {
                        name: "EDITOR".into(),
                        value: "code".into(),
                    },
                ],
                EnvSource::ProfileOverride,
            )
            .unwrap();

        // Original snapshot is unchanged
        assert_eq!(
            snap.get_value_lossy("PATH").as_deref(),
            Some(r"C:\Windows;C:\Tools")
        );
        assert!(snap.get("EDITOR").is_none());

        // Overlaid snapshot preserves canonical spelling and prepends path
        assert_eq!(
            overlaid.get_value_lossy("PATH").as_deref(),
            Some(r"D:\Bin;C:\Windows;C:\Tools")
        );
        assert_eq!(overlaid.get_value_lossy("EDITOR").as_deref(), Some("code"));
    }

    #[test]
    fn rejects_invalid_user_env_names() {
        assert!(validate_user_env_name("").is_err());
        assert!(validate_user_env_name("=C:").is_err());
        assert!(validate_user_env_name("FOO=BAR").is_err());
        assert!(validate_user_env_name("FOO\0").is_err());
        assert!(validate_user_env_name("VALID_NAME").is_ok());
    }

    #[test]
    fn empty_env_block_serializes_to_double_nul() {
        let block = serialize_utf16_env_block(&[]);
        assert_eq!(block, vec![0, 0]);
        assert!(parse_utf16_env_block(&block).is_empty());
    }
}
