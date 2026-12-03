//! Whether Revert may remove the Extra Action Point a Timed draft created.
//!
//! The editor asks only for a point it made with `extra-action-point.create`,
//! naming the revision that edit produced. The point goes only while it is
//! still exactly that blank default and nothing links to it; anything else
//! keeps it, since keeping an empty point is harmless and deleting authored
//! work is not.
use crate::action_authoring::{ActionTargetKind, direct_target_kind};
use crate::model::{EnhancedTimelineStep, StableId};
use crate::references::TargetKind;
use crate::session::{EditorSession, Revision};

use super::extra_action_point_commands::{
    active_extra_action_point, extra_action_point_is_reusable,
};

impl EditorSession {
    /// Why `source` must stay, or `None` when it may be deleted:
    /// `missing`, `edited` (changed, or not made by the edit that produced
    /// `created`), `has-steps`, `has-timeline` or `in-use`.
    pub fn extra_action_point_discard_refusal(
        &self,
        source: &StableId,
        created: Revision,
    ) -> Option<&'static str> {
        let Some(row) = self
            .snapshot
            .extra_action_points
            .iter()
            .find(|row| &row.identity == source)
        else {
            return Some("missing");
        };
        if !row.actions.is_empty() {
            return Some("has-steps");
        }
        if self
            .snapshot
            .enhanced_timelines
            .iter()
            .any(|timeline| &timeline.owner_id == source)
        {
            return Some("has-timeline");
        }
        if *row != active_extra_action_point(row.native_id.0) || !self.created_by(source, created) {
            return Some("edited");
        }
        let native_id = row.native_id.0;
        let referenced = self.references().iter().any(|reference| {
            reference.target_kind == TargetKind::ExtraActionPoint
                && reference.target_id == native_id.to_string()
        });
        if referenced || self.timeline_classic_step_targets(native_id) {
            return Some("in-use");
        }
        None
    }

    /// The undo entry that produced `created` is still in history, made
    /// `source` from a free row, and every later entry is a newer edit. An
    /// undo or redo since then shifts the history, so the point stays.
    fn created_by(&self, source: &StableId, created: Revision) -> bool {
        let Some(later) = self.revision.0.checked_sub(created.0) else {
            return false;
        };
        let Some(index) = self.undo.len().checked_sub(later as usize + 1) else {
            return false;
        };
        let entry = &self.undo[index];
        entry.changed_entities.contains(source)
            && entry
                .snapshot
                .extra_action_points
                .iter()
                .filter(|row| &row.identity == source)
                .all(|row| extra_action_point_is_reusable(&entry.snapshot, row))
    }

    /// Classic steps inside Enhanced timelines are not part of the reference
    /// projection, so they are checked here.
    fn timeline_classic_step_targets(&self, native_id: u32) -> bool {
        self.snapshot.enhanced_timelines.iter().any(|timeline| {
            timeline.steps.iter().any(|step| match step {
                EnhancedTimelineStep::Classic { action } => {
                    direct_target_kind(action.opcode()) == Some(ActionTargetKind::ExtraActionPoint)
                        && i64::from(action.target_native_id) == i64::from(native_id)
                }
                _ => false,
            })
        })
    }
}
