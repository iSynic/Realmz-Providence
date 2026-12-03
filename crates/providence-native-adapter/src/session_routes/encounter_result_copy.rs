//! Copy From for encounter result programs rides on the record's apply-draft
//! request as `copyResultsFrom`, so the copy, the record and the open result's
//! steps land in one revision and one undo entry, or not at all.
use providence_core::model::{EnhancedProgramTimeline, StableId};
use providence_core::session::{EditorCommand, EditorSession};
use serde_json::Value;

use crate::request_params::coerce_integral_numbers;

/// The apply-draft command for `record`, copying result programs when the
/// request names `copyResultsFrom`.
pub(super) fn encounter_apply_command(
    session: &EditorSession,
    params: &Value,
    record: EditorCommand,
) -> Result<EditorCommand, String> {
    let Some(source) = params
        .get("copyResultsFrom")
        .filter(|value| !value.is_null())
    else {
        return super::record_timelines::with_enhanced_timeline(session, params, record);
    };
    let source: StableId = serde_json::from_value(source.clone())
        .map_err(|error| format!("invalid copyResultsFrom: {error}"))?;
    let timeline = match params
        .get("enhancedTimeline")
        .filter(|value| !value.is_null())
    {
        Some(raw) => {
            let timeline: EnhancedProgramTimeline =
                serde_json::from_value(coerce_integral_numbers(raw.clone()))
                    .map_err(|error| format!("invalid Enhanced timeline: {error}"))?;
            // The author edited the copy, so its base is the source's result.
            let Some((_, result)) = timeline.owner_id.0.rsplit_once(":result:") else {
                return Err(format!(
                    "Copy From carries result steps only; {} is not an encounter result.",
                    timeline.owner_id.0
                ));
            };
            let base_owner = StableId(format!("{}:result:{result}", source.0));
            super::record_timelines::require_unchanged_base(session, params, &base_owner)?;
            Some(Box::new(timeline))
        }
        None => None,
    };
    Ok(EditorCommand::ApplyEncounterDraftCopyingResults {
        record: Box::new(record),
        copy_results_from: source,
        timeline,
    })
}
