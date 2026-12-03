#![forbid(unsafe_code)]

mod application_library;
mod atomic_file;
mod authored_project;
pub use authored_project::AuthoredProjectBaseline;
mod blob_retention;
mod blob_store;
mod database;
mod errors;
mod index_cache;
mod monster_library;
mod monster_operations;
mod packed_blobs;
mod portable_snapshot;
mod project_creation;
mod project_index;
mod project_open;
mod writer_lock;
pub use packed_blobs::{PACKED_BLOBS_FILE, pack_reference_library};
pub use writer_lock::ProjectWriterLock;
mod reference_catalog;
mod save_as;
mod session_history;
mod snapshot_backup;
mod snapshot_segments;
pub use application_library::ReferenceLibraryStore;
pub use atomic_file::extended_length_path;
pub use errors::StoreError;
pub use monster_library::MonsterLibraryStore;
pub use monster_operations::MonsterOperationStore;
pub use project_open::ProjectOpenTiming;
use providence_core::{
    model::{BlobId, ProjectSnapshot},
    session::{Revision, SESSION_HISTORY_ENTRY_LIMIT},
};
pub use reference_catalog::ReferenceCatalogStore;
use serde::{Deserialize, Serialize};
use snapshot_segments::SNAPSHOT_SEGMENTS;
#[cfg(test)]
use std::fs;
use std::path::{Path, PathBuf};

mod checkpoint_reuse;
mod history_checkpoint;
mod history_preparation;
#[cfg(test)]
mod import_history_tests;
mod paint_resources;
mod personal_library;
mod project_checkpoint;
mod source_validation;
pub use paint_resources::PaintResourceReceipt;
pub use personal_library::{PersonalLibraryStore, PersonalLibraryWriteError};

const SNAPSHOT_FILE: &str = "project.providence.json";
const LOCAL_DIRECTORY: &str = ".providence";
const LOCAL_DATABASE: &str = "local.sqlite3";
const LOCAL_SESSION_DIRECTORY: &str = "session";
const BLOB_ALGORITHM: &str = "sha256";
const PORTABLE_SNAPSHOT_KIND: &str = "providence.portable-snapshot";
const PORTABLE_SNAPSHOT_FORMAT_VERSION: u32 = 1;
const PRE_QUEST_LABEL_SNAPSHOT_FORMAT_VERSION: u32 = 31;
const PRE_CLASSIC_RESOURCE_REMOVALS_SNAPSHOT_FORMAT_VERSION: u32 = 32;
const PRE_SCRIPT_DESCRIPTOR_SNAPSHOT_FORMAT_VERSION: u32 = 33;
const PRE_STARTUP_AUTHORING_SNAPSHOT_FORMAT_VERSION: u32 = 34;
const APPLICATION_MEDIA_CATALOG_FILE: &str = "classic-application-media.json";
const REFERENCE_CATALOG_FILE: &str = "reference-catalog.providence.json";
const MONSTER_LIBRARY_CATALOG_FILE: &str = "monster-library.providence.json";
const MONSTER_LIBRARY_SESSION_FILE: &str = "monster-library-session.json.zlib";
const LEGACY_LOCAL_SESSION_FORMAT_VERSION: u32 = 1;
const LOCAL_SESSION_FORMAT_VERSION: u32 = 2;
const MAX_LOCAL_SESSION_SNAPSHOT_BYTES: u64 = 512 * 1024 * 1024;
const COMMAND_JOURNAL_ENTRY_LIMIT: usize = 256;
const PROJECT_BLOB_PRUNE_INTERVAL: u64 = SESSION_HISTORY_ENTRY_LIMIT as u64;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CheckpointOutcome {
    pub snapshot_sha256: String,
    pub session_state_blob: Option<BlobId>,
    pub infrastructure_warning: Option<String>,
    pub history_snapshot_reused: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct StoredSessionHistoryEntry {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    attribution: Option<providence_core::session::HistoryAttribution>,
    snapshot: BlobId,
    changed_entities: Vec<providence_core::model::StableId>,
    #[serde(default)]
    references_unchanged: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct StoredSessionManifest {
    format_version: u32,
    snapshot_sha256: String,
    revision: Revision,
    undo: Vec<StoredSessionHistoryEntry>,
    redo: Vec<StoredSessionHistoryEntry>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct PortableSnapshotManifest {
    kind: String,
    format_version: u32,
    snapshot_format_version: u32,
    segments: std::collections::BTreeMap<String, BlobId>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct IndexSummary {
    pub entities: u64,
    pub references: u64,
    pub journal_entries: u64,
    pub snapshot_sha256: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SearchHit {
    pub identity: String,
    pub kind: String,
    pub label: String,
}

#[derive(Debug, Clone)]
pub struct ProjectStore {
    root: PathBuf,
    checkpoint: std::sync::Arc<std::sync::Mutex<Option<checkpoint_reuse::VerifiedCheckpoint>>>,
    checkpoint_base: std::sync::Arc<std::sync::Mutex<Option<project_checkpoint::CheckpointBase>>>,
    verified_blob_lengths:
        std::sync::Arc<std::sync::Mutex<std::collections::BTreeMap<BlobId, u64>>>,
    writer: Option<std::sync::Arc<ProjectWriterLock>>,
}

impl ProjectStore {
    fn at_root(root: PathBuf) -> Self {
        Self {
            root,
            checkpoint: Default::default(),
            checkpoint_base: Default::default(),
            verified_blob_lengths: Default::default(),
            writer: None,
        }
    }
    pub fn open(root: impl Into<PathBuf>) -> Result<(Self, ProjectSnapshot), StoreError> {
        let store = Self::at_root(root.into());
        if !store.snapshot_path().is_file() {
            return Err(StoreError::MissingSnapshot(store.snapshot_path()));
        }
        let _writer = store.writer_lease()?;
        let snapshot = store.load_snapshot()?;
        store.index_matches_snapshot()?;
        Ok((store, snapshot))
    }

    pub fn root(&self) -> &Path {
        &self.root
    }

    pub fn snapshot_path(&self) -> PathBuf {
        self.root.join(SNAPSHOT_FILE)
    }

    pub fn local_database_path(&self) -> PathBuf {
        self.root.join(LOCAL_DIRECTORY).join(LOCAL_DATABASE)
    }
}

#[cfg(test)]
mod tests;
