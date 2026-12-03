//! Script record drafts that carry their Rebuilt Enhanced timeline.
//!
//! A footer Apply sends `enhancedTimeline` with the record draft so both halves
//! land in one revision or not at all. `baseTimeline` names the steps the
//! author opened; a timeline changed elsewhere since then refuses the write
//! instead of being silently replaced.
use providence_core::model::{EnhancedProgramTimeline, EnhancedTimelineStep, StableId};
use providence_core::session::{EditorCommand, EditorSession, RECORD_BASE_CHANGED};
use serde_json::Value;

use crate::request_params::coerce_integral_numbers;

pub(super) fn with_enhanced_timeline(
    session: &EditorSession,
    params: &Value,
    record: EditorCommand,
) -> Result<EditorCommand, String> {
    let Some(raw) = params
        .get("enhancedTimeline")
        .filter(|value| !value.is_null())
    else {
        return Ok(record);
    };
    let timeline: EnhancedProgramTimeline =
        serde_json::from_value(coerce_integral_numbers(raw.clone()))
            .map_err(|error| format!("invalid Enhanced timeline: {error}"))?;
    require_unchanged_base(session, params, &timeline.owner_id)?;
    Ok(EditorCommand::ApplyRecordWithEnhancedTimeline {
        record: Box::new(record),
        timeline: Box::new(timeline),
    })
}

/// Refuses when `baseTimeline` (null for "no timeline yet") no longer matches
/// the stored steps. Requests without `baseTimeline` are not checked.
pub(super) fn require_unchanged_base(
    session: &EditorSession,
    params: &Value,
    owner: &StableId,
) -> Result<(), String> {
    let Some(base) = params.get("baseTimeline") else {
        return Ok(());
    };
    let base: Option<Vec<EnhancedTimelineStep>> = if base.is_null() {
        None
    } else {
        let steps = base.get("steps").cloned().unwrap_or_else(|| base.clone());
        Some(
            serde_json::from_value(coerce_integral_numbers(steps))
                .map_err(|error| format!("invalid base timeline: {error}"))?,
        )
    };
    let stored = session
        .snapshot()
        .enhanced_timelines
        .iter()
        .find(|timeline| timeline.owner_id == *owner)
        .map(|timeline| timeline.steps.clone());
    if stored != base {
        return Err(format!("{BASE_CHANGED}:{}\n{BASE_CHANGED_TEXT}", owner.0));
    }
    Ok(())
}

/// The refusal code a stale base carries in the response's `errorDetail`,
/// beside the `ownerId` of the changed steps, so a host can name them its own
/// way and offer Reopen. The error text itself never names an id.
const BASE_CHANGED: &str = "timeline-base-changed";
const BASE_CHANGED_TEXT: &str =
    "These steps changed elsewhere since they were opened. Reopen to load them, then apply again.";

/// Splits a stale-base refusal, from `require_unchanged_base` or from a record
/// command's base (`record-base-changed`), into its id-free text and its
/// structured detail; any other error passes through without detail.
pub(crate) fn refusal_detail(error: String) -> (String, Option<Value>) {
    for (code, key) in [(BASE_CHANGED, "ownerId"), (RECORD_BASE_CHANGED, "recordId")] {
        let parsed = error
            .strip_prefix(code)
            .and_then(|rest| rest.strip_prefix(':'))
            .and_then(|rest| rest.split_once('\n'));
        if let Some((id, text)) = parsed {
            return (
                text.to_owned(),
                Some(serde_json::json!({"code": code, key: id})),
            );
        }
    }
    (error, None)
}
