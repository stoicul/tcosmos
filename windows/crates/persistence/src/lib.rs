use chrono::Utc;
use diagnostics::{DiagnosticRecorder, EventCategory, EventLevel};
use serde::de::DeserializeOwned;
use serde::Serialize;
use std::collections::BTreeMap;
use std::fs::{self, File};
use std::io::Write;
use std::path::{Path, PathBuf};
use terminal_core::{AppSettings, ProfilesDocument, WorkspacesDocument};
use thiserror::Error;

pub const SUPPORTED_SCHEMA_VERSION: u32 = 1;

#[derive(Debug, Error)]
pub enum PersistenceError {
    #[error("unsupported schema version {found} (max supported: {supported}) in {file}")]
    UnsupportedSchemaVersion {
        file: String,
        found: u32,
        supported: u32,
    },
    #[error("I/O error for {path}: {source}")]
    Io {
        path: String,
        #[source]
        source: std::io::Error,
    },
    #[error("serialization error for {path}: {source}")]
    Json {
        path: String,
        #[source]
        source: serde_json::Error,
    },
}

/// Versioned local JSON storage with atomic replacement and corrupt-file recovery (Section 13).
#[derive(Clone)]
pub struct StorageManager {
    config_dir: PathBuf,
    diagnostics: DiagnosticRecorder,
}

impl StorageManager {
    pub fn default_app_storage(diagnostics: DiagnosticRecorder) -> Self {
        let config_dir = directories::ProjectDirs::from("dev", "tcosmos", "tCosmos")
            .map(|d| d.config_dir().to_path_buf())
            .unwrap_or_else(|| PathBuf::from(".tcosmos-config"));
        Self {
            config_dir,
            diagnostics,
        }
    }

    pub fn with_dir(config_dir: PathBuf, diagnostics: DiagnosticRecorder) -> Self {
        Self {
            config_dir,
            diagnostics,
        }
    }

    pub fn config_dir(&self) -> &Path {
        &self.config_dir
    }

    pub fn load_settings(&self) -> Result<AppSettings, PersistenceError> {
        self.load_versioned("settings.json", |v: &AppSettings| v.schema_version)
    }

    pub fn save_settings(&self, settings: &AppSettings) -> Result<(), PersistenceError> {
        self.save_atomic("settings.json", settings)
    }

    pub fn load_profiles(&self) -> Result<ProfilesDocument, PersistenceError> {
        self.load_versioned("profiles.json", |v: &ProfilesDocument| v.schema_version)
    }

    pub fn save_profiles(&self, profiles: &ProfilesDocument) -> Result<(), PersistenceError> {
        self.save_atomic("profiles.json", profiles)
    }

    pub fn load_workspaces(&self) -> Result<WorkspacesDocument, PersistenceError> {
        self.load_versioned("workspaces.json", |v: &WorkspacesDocument| v.schema_version)
    }

    pub fn save_workspaces(&self, workspaces: &WorkspacesDocument) -> Result<(), PersistenceError> {
        self.save_atomic("workspaces.json", workspaces)
    }

    fn load_versioned<T, F>(
        &self,
        file_name: &str,
        version_fn: F,
    ) -> Result<T, PersistenceError>
    where
        T: DeserializeOwned + Default,
        F: Fn(&T) -> u32,
    {
        let path = self.config_dir.join(file_name);
        if !path.exists() {
            return Ok(T::default());
        }

        let raw_file = fs::read_to_string(&path).map_err(|source| PersistenceError::Io {
            path: path.display().to_string(),
            source,
        })?;
        // Tolerate optional UTF-8 BOM if a user edited JSON with a Windows editor.
        let raw = raw_file.trim_start_matches('\u{feff}');

        // Check schemaVersion first so unsupported future versions are rejected without overwriting (Section 13).
        if let Ok(val) = serde_json::from_str::<serde_json::Value>(&raw) {
            if let Some(ver) = val.get("schemaVersion").and_then(|v| v.as_u64()) {
                if ver as u32 > SUPPORTED_SCHEMA_VERSION {
                    return Err(PersistenceError::UnsupportedSchemaVersion {
                        file: file_name.to_string(),
                        found: ver as u32,
                        supported: SUPPORTED_SCHEMA_VERSION,
                    });
                }
            }
        }

        match serde_json::from_str::<T>(&raw) {
            Ok(doc) => {
                let ver = version_fn(&doc);
                if ver > SUPPORTED_SCHEMA_VERSION {
                    return Err(PersistenceError::UnsupportedSchemaVersion {
                        file: file_name.to_string(),
                        found: ver,
                        supported: SUPPORTED_SCHEMA_VERSION,
                    });
                }
                Ok(doc)
            }
            Err(err) => {
                // Corrupt JSON recovery: keep the corrupt file under a timestamped name, then
                // fall back to the previous good copy, or to defaults if there is none.
                let stamp = Utc::now().format("%Y%m%dT%H%M%SZ");
                let backup = self
                    .config_dir
                    .join(format!("{file_name}.corrupt.{stamp}.json"));
                let _ = fs::copy(&path, &backup);
                let mut fields = BTreeMap::new();
                fields.insert("file".to_string(), file_name.to_string());
                fields.insert("backup".to_string(), backup.display().to_string());
                self.diagnostics.record(
                    EventCategory::SettingsMigration,
                    EventLevel::Warn,
                    None,
                    None,
                    None,
                    None,
                    None,
                    format!("Recovered from corrupt {file_name}: {err}"),
                    fields,
                );
                Ok(self.load_backup(file_name, version_fn).unwrap_or_default())
            }
        }
    }

    /// Reads the previous good copy kept by `save_atomic`, if it is usable.
    fn load_backup<T, F>(&self, file_name: &str, version_fn: F) -> Option<T>
    where
        T: DeserializeOwned,
        F: Fn(&T) -> u32,
    {
        let raw = fs::read_to_string(self.config_dir.join(format!("{file_name}.bak"))).ok()?;
        let doc = serde_json::from_str::<T>(raw.trim_start_matches('\u{feff}')).ok()?;
        (version_fn(&doc) <= SUPPORTED_SCHEMA_VERSION).then_some(doc)
    }

    /// Atomic file replacement: write temp -> flush -> sync -> backup existing -> replace (Section 13).
    /// Never deletes the only good copy before the replacement succeeds.
    fn save_atomic<T: Serialize>(&self, file_name: &str, value: &T) -> Result<(), PersistenceError> {
        fs::create_dir_all(&self.config_dir).map_err(|source| PersistenceError::Io {
            path: self.config_dir.display().to_string(),
            source,
        })?;

        let target = self.config_dir.join(file_name);
        let tmp_name = format!("{file_name}.tmp.{}", uuid::Uuid::new_v4());
        let tmp_path = self.config_dir.join(tmp_name);
        let bak_path = self.config_dir.join(format!("{file_name}.bak"));

        let json = serde_json::to_string_pretty(value).map_err(|source| PersistenceError::Json {
            path: target.display().to_string(),
            source,
        })?;

        // Workspaces are saved on a timer, so skip the disk write when nothing changed.
        if fs::read(&target).is_ok_and(|current| current == json.as_bytes()) {
            return Ok(());
        }

        {
            let mut file = File::create(&tmp_path).map_err(|source| PersistenceError::Io {
                path: tmp_path.display().to_string(),
                source,
            })?;
            file.write_all(json.as_bytes())
                .map_err(|source| PersistenceError::Io {
                    path: tmp_path.display().to_string(),
                    source,
                })?;
            file.sync_all().map_err(|source| PersistenceError::Io {
                path: tmp_path.display().to_string(),
                source,
            })?;
        }

        // Keep a .bak copy of the previous known-good file before replacing on Windows.
        if target.exists() {
            let _ = fs::copy(&target, &bak_path);
        }

        // Replace target cleanly. On Windows fs::rename fails if target exists, so handle gracefully
        // while keeping bak_path intact until replacement completes.
        if let Err(rename_err) = fs::rename(&tmp_path, &target) {
            if target.exists() {
                fs::copy(&tmp_path, &target).map_err(|source| PersistenceError::Io {
                    path: target.display().to_string(),
                    source,
                })?;
                let _ = fs::remove_file(&tmp_path);
            } else {
                let _ = fs::remove_file(&tmp_path);
                return Err(PersistenceError::Io {
                    path: target.display().to_string(),
                    source: rename_err,
                });
            }
        }

        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn atomic_save_load_and_unknown_field_preservation() {
        let dir = std::env::temp_dir().join(format!("tcosmos_persist_test_{}", uuid::Uuid::new_v4()));
        let storage = StorageManager::with_dir(dir.clone(), DiagnosticRecorder::default());

        let mut settings = AppSettings::default();
        settings.font_size = 16;
        settings
            .extra
            .insert("futureOptionalFlag".into(), serde_json::json!(true));
        storage.save_settings(&settings).unwrap();

        let loaded = storage.load_settings().unwrap();
        assert_eq!(loaded.font_size, 16);
        assert_eq!(
            loaded.extra.get("futureOptionalFlag"),
            Some(&serde_json::json!(true))
        );

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn rejects_unsupported_future_major_schema_without_overwriting() {
        let dir = std::env::temp_dir().join(format!("tcosmos_schema_test_{}", uuid::Uuid::new_v4()));
        fs::create_dir_all(&dir).unwrap();
        let file = dir.join("settings.json");
        fs::write(&file, r#"{"schemaVersion": 99, "theme": "future"}"#).unwrap();

        let storage = StorageManager::with_dir(dir.clone(), DiagnosticRecorder::default());
        let err = storage.load_settings().unwrap_err();
        assert!(matches!(
            err,
            PersistenceError::UnsupportedSchemaVersion { found: 99, .. }
        ));
        // File remains untouched
        let raw = fs::read_to_string(&file).unwrap();
        assert!(raw.contains("99"));

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn recovers_from_corrupt_json_and_preserves_backup() {
        let dir = std::env::temp_dir().join(format!("tcosmos_corrupt_test_{}", uuid::Uuid::new_v4()));
        fs::create_dir_all(&dir).unwrap();
        fs::write(dir.join("settings.json"), "{ invalid json").unwrap();

        let rec = DiagnosticRecorder::default();
        let storage = StorageManager::with_dir(dir.clone(), rec.clone());
        let settings = storage.load_settings().unwrap();
        assert_eq!(settings.schema_version, 1);
        assert_eq!(rec.recent_events(10).len(), 1);

        let backups: Vec<_> = fs::read_dir(&dir)
            .unwrap()
            .filter_map(|e| e.ok())
            .filter(|e| e.file_name().to_string_lossy().contains(".corrupt."))
            .collect();
        assert_eq!(backups.len(), 1);

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn corrupt_file_falls_back_to_previous_good_copy() {
        let dir = std::env::temp_dir().join(format!("tcosmos_bak_test_{}", uuid::Uuid::new_v4()));
        let storage = StorageManager::with_dir(dir.clone(), DiagnosticRecorder::default());

        let mut settings = AppSettings::default();
        settings.font_size = 16;
        storage.save_settings(&settings).unwrap();
        settings.font_size = 18;
        storage.save_settings(&settings).unwrap();
        fs::write(dir.join("settings.json"), "").unwrap();

        assert_eq!(storage.load_settings().unwrap().font_size, 16);

        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn saving_unchanged_content_does_not_rewrite_or_rotate_the_backup() {
        let dir = std::env::temp_dir().join(format!("tcosmos_same_test_{}", uuid::Uuid::new_v4()));
        let storage = StorageManager::with_dir(dir.clone(), DiagnosticRecorder::default());

        let mut settings = AppSettings::default();
        settings.font_size = 16;
        storage.save_settings(&settings).unwrap();
        settings.font_size = 18;
        storage.save_settings(&settings).unwrap();
        storage.save_settings(&settings).unwrap();

        // A second write of the same content would have replaced the older copy.
        let backup = fs::read_to_string(dir.join("settings.json.bak")).unwrap();
        let backup: AppSettings = serde_json::from_str(&backup).unwrap();
        assert_eq!(backup.font_size, 16);

        let _ = fs::remove_dir_all(&dir);
    }
}
