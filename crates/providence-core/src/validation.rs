use serde::{Deserialize, Serialize};

pub mod action_settings;
pub mod findings;
pub mod presentation;

use crate::{model::StableId, references::FieldPath};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum Severity {
    Error,
    Warning,
    Information,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Diagnostic {
    pub code: String,
    pub severity: Severity,
    pub message: String,
    pub entity: Option<StableId>,
    pub field: Option<FieldPath>,
}

/// One step of a draft field path: an object key or an array index.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum FieldSegment {
    Key(String),
    Index(usize),
}

impl From<&str> for FieldSegment {
    fn from(key: &str) -> Self {
        Self::Key(key.into())
    }
}

impl From<usize> for FieldSegment {
    fn from(index: usize) -> Self {
        Self::Index(index)
    }
}

/// A draft problem keyed by the draft field that causes it, so an editor can mark the
/// control that owns the value. The path follows the draft's serialized shape.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DraftFieldIssue {
    pub field: Vec<FieldSegment>,
    pub message: String,
}

impl DraftFieldIssue {
    pub fn new(field: Vec<FieldSegment>, message: impl Into<String>) -> Self {
        Self {
            field,
            message: message.into(),
        }
    }
}
