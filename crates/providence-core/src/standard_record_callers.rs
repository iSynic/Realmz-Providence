//! Whether scenario content names an application-owned standard record.
//!
//! An authored project without a captured `Data ID` or `Data S` source holds a
//! copy of the application catalog. Those rows belong to the application, and
//! Classic door items and summons in them address the Extra Action Points and
//! Monsters of the stock scenario that defined them. Only a scenario caller
//! makes such a row's targets this project's obligation.

use crate::{
    model::{ProjectOrigin, ProjectSnapshot, StableId},
    references::{ReferenceDescriptor, TargetKind},
};
use std::collections::BTreeSet;

pub(crate) fn copies_application_catalog(snapshot: &ProjectSnapshot, native_path: &str) -> bool {
    matches!(snapshot.origin, ProjectOrigin::Authored)
        && !snapshot
            .classic_sources
            .iter()
            .any(|row| row.native_path == native_path)
}

pub(crate) struct StandardRecordCallers<'a>(BTreeSet<(&'a TargetKind, &'a str)>);

impl<'a> StandardRecordCallers<'a> {
    pub(crate) fn new(references: &'a [ReferenceDescriptor]) -> Self {
        Self(
            references
                .iter()
                .map(|reference| (&reference.target_kind, reference.target_id.as_str()))
                .collect(),
        )
    }

    /// Callers may name the record by stable identity or by Classic number.
    pub(crate) fn names(&self, kind: &TargetKind, id: &StableId, classic_id: i16) -> bool {
        self.0.contains(&(kind, id.0.as_str()))
            || self.0.contains(&(kind, classic_id.to_string().as_str()))
    }
}
