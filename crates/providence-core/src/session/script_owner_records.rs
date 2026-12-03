//! Per-record script data kept outside the Classic row: the Rebuilt Enhanced
//! timeline and the author's descriptor. Record lifecycle commands move them
//! with the row so a deleted script cannot keep running and a copy keeps its steps.
use crate::model::{ProjectSnapshot, ScriptDescriptor, StableId};

/// Whether a record's slot holds authored Rebuilt content: Enhanced steps or a
/// name. An empty stored timeline runs nothing, so on its own it holds nothing.
pub fn holds_authored_script(snapshot: &ProjectSnapshot, owner: &StableId) -> bool {
    snapshot
        .enhanced_timelines
        .iter()
        .any(|timeline| timeline.owner_id == *owner && !timeline.steps.is_empty())
        || snapshot
            .script_descriptors
            .iter()
            .any(|descriptor| descriptor.source == *owner && !descriptor.text.trim().is_empty())
}

/// Drops the timeline and descriptor that belong to a removed record.
pub(super) fn remove_script_owner(snapshot: &mut ProjectSnapshot, owner: &StableId) {
    snapshot
        .enhanced_timelines
        .retain(|timeline| timeline.owner_id != *owner);
    snapshot
        .script_descriptors
        .retain(|descriptor| descriptor.source != *owner);
}

/// Gives a copied record the source's timeline and descriptor, replacing any
/// left on the destination identity.
pub(super) fn copy_script_owner(snapshot: &mut ProjectSnapshot, from: &StableId, to: &StableId) {
    remove_script_owner(snapshot, to);
    let timeline = snapshot
        .enhanced_timelines
        .iter()
        .find(|timeline| timeline.owner_id == *from)
        .cloned();
    if let Some(mut timeline) = timeline {
        timeline.owner_id = to.clone();
        snapshot.enhanced_timelines.push(timeline);
    }
    let text = snapshot
        .script_descriptors
        .iter()
        .find(|descriptor| descriptor.source == *from)
        .map(|descriptor| descriptor.text.clone());
    if let Some(text) = text {
        snapshot.script_descriptors.push(ScriptDescriptor {
            source: to.clone(),
            text,
        });
    }
    snapshot.normalize();
}
