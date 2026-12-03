//! Native extra action points requests; decoding and bounded projections stay with this feature.

use crate::execute;
use crate::request_params::coerce_integral_numbers;
use crate::request_params::required_string;
use crate::request_params::required_u8;
use crate::request_params::required_value;
use crate::session_routes::catalog_page::CatalogQuery;
use providence_core::model::ExtraActionPoint;
use providence_core::model::NativeRecordId;
use providence_core::model::StableId;
use providence_core::session::ActionStepEdit;
use providence_core::session::EditorCommand;
use providence_core::session::EditorSession;
use providence_core::session::ExtraActionPointRecordDraft;
use providence_core::validation::Severity;
use serde::Serialize;
use serde_json::Value;
use serde_json::json;

mod catalog_metrics;

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct ExtraActionCatalogRow {
    identity: StableId,
    native_id: NativeRecordId,
    descriptor: String,
    label: String,
    populated_actions: usize,
    used_by: usize,
    problems: usize,
    errors: usize,
    warnings: usize,
    information: usize,
    reusable: bool,
    #[serde(rename = "macro")]
    macro_action: bool,
    battle: bool,
    monster: bool,
    likely_padding: bool,
    runtime_residue: bool,
    authored_without_known_caller: bool,
    needs_trace: bool,
    enhanced_steps: Option<usize>,
    /// Door, destination and chance are what a new record starts with, so a
    /// settings-only row holds nothing the author chose.
    default_settings: bool,
}

pub(super) fn dispatch(
    session: &mut EditorSession,
    method: &str,
    params: Value,
) -> Result<Value, String> {
    match method {
        "extra-action-point.list" => extra_action_point_list(session, params),
        "extra-action-point.open" => extra_action_point_open(session, params),
        "extra-action-point.update" => extra_action_point_update(session, params),
        "extra-action-point.apply-draft" => extra_action_point_apply_draft(session, params),
        "extra-action-point.create" => extra_action_point_create(session, params),
        "extra-action-point.duplicate" => extra_action_point_duplicate(session, params),
        "extra-action-point.delete" => extra_action_point_delete(session, params),
        "extra-action-point.discard-unused" => extra_action_point_discard_unused(session, params),
        "extra-action-point.step.apply" => extra_action_point_step_apply(session, params),
        "extra-action-point.step.move" => extra_action_point_step_move(session, params),
        "extra-action-point.step.duplicate" => extra_action_point_step_duplicate(session, params),
        "extra-action-point.step.clear" => extra_action_point_step_clear(session, params),
        _ => Err(format!("unknown method {method}")),
    }
}

fn extra_action_point_apply_draft(
    session: &mut EditorSession,
    params: Value,
) -> Result<Value, String> {
    let draft: ExtraActionPointRecordDraft = serde_json::from_value(coerce_integral_numbers(
        required_value(&params, "draft")?.clone(),
    ))
    .map_err(|error| format!("invalid Extra Action Point draft: {error}"))?;
    let source = draft.source.clone();
    let command = super::record_timelines::with_enhanced_timeline(
        session,
        &params,
        EditorCommand::ApplyExtraActionPointDraft { draft },
    )?;
    execute_and_open(session, &params, command, source)
}

fn extra_action_point_list(session: &mut EditorSession, params: Value) -> Result<Value, String> {
    let query = CatalogQuery::from_params(&params, 64);
    // Unused slots can be left out of both the page and the counts, so every
    // count describes the rows an author can actually see.
    let hide_padding = params
        .get("hidePadding")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let metrics = catalog_metrics::CatalogMetrics::new(session.diagnostics(), session.references());
    let snapshot = session.snapshot();
    let every_item = snapshot
        .extra_action_points
        .iter()
        .map(|row| {
            let enhanced_steps = snapshot
                .enhanced_timelines
                .iter()
                .find(|timeline| timeline.owner_id == row.identity)
                .map(|timeline| timeline.steps.len());
            extra_action_catalog_row(
                row,
                descriptor(session, &row.identity),
                metrics.diagnostics(&row.identity),
                metrics.callers(row.native_id.0),
                enhanced_steps,
            )
        })
        .collect::<Vec<_>>();
    let padding = every_item.iter().filter(|item| item.likely_padding).count();
    let all_items = every_item
        .into_iter()
        .filter(|item| !(hide_padding && item.likely_padding))
        .collect::<Vec<_>>();
    let counts = json!({
        "all": all_items.len(),
        "macro": all_items.iter().filter(|item| item.macro_action).count(),
        "battle": all_items.iter().filter(|item| item.battle).count(),
        "monster": all_items.iter().filter(|item| item.monster).count(),
        "noKnownCaller": all_items.iter().filter(|item| item.used_by == 0).count(),
        "padding": padding,
        "residue": all_items.iter().filter(|item| item.runtime_residue).count(),
        "authoredWithoutKnownCaller": all_items.iter().filter(|item| item.authored_without_known_caller).count(),
        "trace": all_items.iter().filter(|item| item.needs_trace).count(),
        "errors": all_items.iter().filter(|item| item.errors > 0).count(),
        "warnings": all_items.iter().filter(|item| item.warnings > 0).count(),
        "information": all_items.iter().filter(|item| item.information > 0).count(),
    });
    let filtered = all_items
        .into_iter()
        .filter(|item| extra_action_matches(item, &query))
        .collect::<Vec<_>>();
    let (items, offset, total) = query.page(filtered);
    Ok(json!({
        "items": items,
        "offset": offset,
        "limit": query.limit,
        "total": total,
        "counts": counts,
        "filter": query.filter,
        "search": query.search,
        "truncated": offset.saturating_add(query.limit) < total,
    }))
}

fn extra_action_catalog_row(
    row: &ExtraActionPoint,
    descriptor: &str,
    diagnostics: &[providence_core::validation::Diagnostic],
    used_by: usize,
    enhanced_steps: Option<usize>,
) -> ExtraActionCatalogRow {
    let related_diagnostics = diagnostics
        .iter()
        .filter(|diagnostic| diagnostic.entity.as_ref() == Some(&row.identity))
        .collect::<Vec<_>>();
    let problems = related_diagnostics.len();
    let error_count = related_diagnostics
        .iter()
        .filter(|diagnostic| diagnostic.severity == Severity::Error)
        .count();
    let warning_count = related_diagnostics
        .iter()
        .filter(|diagnostic| diagnostic.severity == Severity::Warning)
        .count();
    let information_count = related_diagnostics
        .iter()
        .filter(|diagnostic| diagnostic.severity == Severity::Information)
        .count();
    let first_action = row.actions.first().and_then(|action| {
        providence_core::action_authoring::action_definition_for_opcode(action.raw_opcode)
    });
    let flags = extra_action_flags(
        row,
        used_by,
        problems,
        // Matches holds_authored_script: steps or a name make the row authored.
        enhanced_steps.is_some_and(|steps| steps > 0) || !descriptor.trim().is_empty(),
    );
    ExtraActionCatalogRow {
        identity: row.identity.clone(),
        native_id: row.native_id,
        descriptor: descriptor.to_owned(),
        label: first_action.map_or_else(
            || format!("Extra Action Point {}", row.native_id.0),
            |action| format!("Extra Action Point {} · {}", row.native_id.0, action.label),
        ),
        populated_actions: row.actions.len(),
        used_by,
        problems,
        errors: error_count,
        warnings: warning_count,
        information: information_count,
        reusable: flags.likely_padding,
        macro_action: flags.macro_action,
        battle: flags.battle_action,
        monster: flags.monster_action,
        likely_padding: flags.likely_padding,
        runtime_residue: flags.runtime_residue,
        authored_without_known_caller: flags.authored_without_known_caller,
        needs_trace: flags.needs_trace,
        enhanced_steps,
        default_settings: extra_action_has_default_settings(row),
    }
}

fn extra_action_has_default_settings(row: &ExtraActionPoint) -> bool {
    row.classic_door_id == 0
        && row.post_action_level == 0
        && row.post_action_x == 0
        && row.post_action_y == 0
        && matches!(row.chance_percent, 0 | 100)
}

struct ExtraActionFlags {
    macro_action: bool,
    battle_action: bool,
    monster_action: bool,
    likely_padding: bool,
    runtime_residue: bool,
    authored_without_known_caller: bool,
    needs_trace: bool,
}

fn extra_action_flags(
    row: &ExtraActionPoint,
    used_by: usize,
    problems: usize,
    holds_script: bool,
) -> ExtraActionFlags {
    let has =
        |predicate: fn(i16) -> bool| row.actions.iter().any(|action| predicate(action.opcode()));
    // Enhanced steps or a name are authored content even when the Classic row is blank.
    let authored = !row.actions.is_empty() || holds_script;
    let likely_padding = extra_action_is_blank_classic_row(row) && !holds_script;
    ExtraActionFlags {
        macro_action: has(|opcode| opcode == 39),
        battle_action: has(|opcode| opcode == 2),
        monster_action: has(|opcode| matches!(opcode, 100 | 105 | 119..=127)),
        likely_padding,
        runtime_residue: !authored && !likely_padding,
        authored_without_known_caller: authored && used_by == 0,
        needs_trace: problems > 0 && authored,
    }
}

fn extra_action_is_blank_classic_row(row: &ExtraActionPoint) -> bool {
    row.classic_door_id == 0
        && row.post_action_level == 0
        && row.post_action_x == 0
        && row.post_action_y == 0
        && row.chance_percent == 0
        && row.actions.is_empty()
}

fn extra_action_matches(item: &ExtraActionCatalogRow, query: &CatalogQuery) -> bool {
    let matches_filter = match query.filter.as_str() {
        "all" => true,
        "macro" => item.macro_action,
        "battle" => item.battle,
        "monster" => item.monster,
        "no-known-caller" => item.used_by == 0,
        "padding" => item.likely_padding,
        "residue" => item.runtime_residue,
        "authored-without-known-caller" => item.authored_without_known_caller,
        "trace" => item.needs_trace,
        "errors" => item.errors > 0,
        "warnings" => item.warnings > 0,
        "information" => item.information > 0,
        _ => false,
    };
    matches_filter
        && (query.search.is_empty()
            || format!("{} {} {}", item.native_id.0, item.descriptor, item.label)
                .to_ascii_lowercase()
                .contains(&query.search))
}

fn extra_action_point_open(session: &mut EditorSession, params: Value) -> Result<Value, String> {
    let identity = StableId(required_string(&params, "identity")?);
    let row = session
        .snapshot()
        .extra_action_points
        .iter()
        .find(|row| row.identity == identity)
        .ok_or_else(|| format!("Extra Action Point {} was not found", identity.0))?;
    let all_references = session.references();
    let references = all_references
        .iter()
        .filter(|reference| reference.source == identity)
        .cloned()
        .collect::<Vec<_>>();
    let used_by = all_references
        .into_iter()
        .filter(|reference| {
            reference.target_kind == providence_core::references::TargetKind::ExtraActionPoint
                && reference.target_id == row.native_id.0.to_string()
        })
        .take(128)
        .collect::<Vec<_>>();
    let diagnostics = session
        .diagnostics()
        .into_iter()
        .filter(|diagnostic| diagnostic.entity.as_ref() == Some(&identity))
        .collect::<Vec<_>>();
    let steps = crate::session_routes::action_authoring::step_projections(session, &row.actions);
    let attachments = extra_code_attachments(session, row);
    Ok(json!({
        "revision": session.revision(),
        "extraActionPoint": extra_action_point_document(row, descriptor(session, &row.identity)),
        "references": references,
        "usedBy": used_by,
        "diagnostics": diagnostics,
        "steps": steps,
        "extraCodeAttachments": attachments,
    }))
}

fn descriptor<'a>(session: &'a EditorSession, source: &StableId) -> &'a str {
    session
        .snapshot()
        .script_descriptors
        .iter()
        .find(|item| item.source == *source)
        .map_or("", |item| item.text.as_str())
}

fn extra_action_point_document(row: &ExtraActionPoint, descriptor: &str) -> Value {
    let mut value =
        serde_json::to_value(row).expect("Extra Action Point serialization is infallible");
    value["descriptor"] = Value::String(descriptor.to_owned());
    value
}

fn extra_code_attachments(session: &EditorSession, row: &ExtraActionPoint) -> Vec<Value> {
    row.actions
        .iter()
        .filter(|action| action.opcode() == 92 && action.target_native_id >= 0)
        .map(|action| {
            let native_id = action.target_native_id as u32;
            let primary = session
                .snapshot()
                .extra_codes
                .iter()
                .find(|candidate| candidate.native_id.0 == native_id);
            let secondary = session
                .snapshot()
                .extra_codes
                .iter()
                .find(|candidate| candidate.native_id.0 == native_id + 1);
            json!({
                "slot": action.slot,
                "opcode": action.opcode(),
                "shape": "random-region-shape-mutation",
                "primary": primary,
                "secondary": secondary,
                "secondaryRequired": true,
            })
        })
        .collect()
}

fn extra_action_point_update(session: &mut EditorSession, params: Value) -> Result<Value, String> {
    let row: ExtraActionPoint = serde_json::from_value(coerce_integral_numbers(
        required_value(&params, "extraActionPoint")?.clone(),
    ))
    .map_err(|error| format!("invalid Extra Action Point: {error}"))?;
    execute(
        session,
        &params,
        EditorCommand::UpdateExtraActionPoint {
            extra_action_point: Box::new(row),
        },
    )
}

fn extra_action_point_create(session: &mut EditorSession, params: Value) -> Result<Value, String> {
    let native_id = params
        .get("nativeId")
        .and_then(Value::as_u64)
        .map(|value| u32::try_from(value).map(NativeRecordId))
        .transpose()
        .map_err(|_| "nativeId is outside unsigned 32-bit range".to_owned())?;
    // A Global hook cannot name Extra Action Point 0, so a record made for one starts at 1.
    let for_hook = params.get("forHook").and_then(Value::as_bool) == Some(true);
    let native_id = native_id.or_else(|| {
        for_hook
            .then(|| providence_core::session::next_extra_action_point_id(session.snapshot(), 1))
    });
    execute(
        session,
        &params,
        EditorCommand::CreateExtraActionPoint { native_id },
    )
}

fn extra_action_point_duplicate(
    session: &mut EditorSession,
    params: Value,
) -> Result<Value, String> {
    let source = StableId(required_string(&params, "source")?);
    let native_id = params
        .get("nativeId")
        .and_then(Value::as_u64)
        .map(|value| u32::try_from(value).map(NativeRecordId))
        .transpose()
        .map_err(|_| "nativeId is outside unsigned 32-bit range".to_owned())?;
    execute(
        session,
        &params,
        EditorCommand::DuplicateExtraActionPoint { source, native_id },
    )
}

fn extra_action_point_delete(session: &mut EditorSession, params: Value) -> Result<Value, String> {
    let source = StableId(required_string(&params, "source")?);
    let used_by = session
        .references()
        .iter()
        .filter(|reference| {
            reference.target_kind == providence_core::references::TargetKind::ExtraActionPoint
                && reference.target_id == source.0.strip_prefix("extra-action-point:").unwrap_or("")
        })
        .count();
    if params.get("confirmed").and_then(Value::as_bool) != Some(true) {
        return Err(format!(
            "deleting {} requires confirmation; {used_by} existing use(s) will remain unresolved",
            source.0
        ));
    }
    execute(
        session,
        &params,
        EditorCommand::DeleteExtraActionPoint { source },
    )
}

/// Deletes an Extra Action Point a Timed draft created when that draft is
/// reverted, but only while it is still the blank point the edit that produced
/// `createdRevision` made and nothing links to it. The delete is its own undo
/// entry: the reverted draft was never applied, so there is no edit to join.
fn extra_action_point_discard_unused(
    session: &mut EditorSession,
    params: Value,
) -> Result<Value, String> {
    let source = StableId(required_string(&params, "source")?);
    let created = params
        .get("createdRevision")
        .and_then(Value::as_u64)
        .map(providence_core::session::Revision)
        .ok_or_else(|| "createdRevision is required".to_owned())?;
    if let Some(reason) = session.extra_action_point_discard_refusal(&source, created) {
        return Ok(json!({"deleted": false, "reason": reason}));
    }
    let mut response = execute(
        session,
        &params,
        EditorCommand::DeleteExtraActionPoint { source },
    )?;
    response["deleted"] = json!(true);
    Ok(response)
}

fn extra_action_point_step_apply(
    session: &mut EditorSession,
    params: Value,
) -> Result<Value, String> {
    let edit: ActionStepEdit = serde_json::from_value(coerce_integral_numbers(
        required_value(&params, "edit")?.clone(),
    ))
    .map_err(|error| format!("invalid Extra Action Point step: {error}"))?;
    let source = edit.source.clone();
    execute_and_open(
        session,
        &params,
        EditorCommand::ApplyExtraActionPointStep { edit },
        source,
    )
}

fn extra_action_point_step_move(
    session: &mut EditorSession,
    params: Value,
) -> Result<Value, String> {
    let source = StableId(required_string(&params, "source")?);
    execute_and_open(
        session,
        &params,
        EditorCommand::MoveExtraActionPointStep {
            source: source.clone(),
            from_slot: required_u8(&params, "fromSlot")?,
            to_slot: required_u8(&params, "toSlot")?,
        },
        source,
    )
}

fn extra_action_point_step_duplicate(
    session: &mut EditorSession,
    params: Value,
) -> Result<Value, String> {
    let source = StableId(required_string(&params, "source")?);
    execute_and_open(
        session,
        &params,
        EditorCommand::DuplicateExtraActionPointStep {
            source: source.clone(),
            from_slot: required_u8(&params, "fromSlot")?,
            to_slot: required_u8(&params, "toSlot")?,
        },
        source,
    )
}

fn extra_action_point_step_clear(
    session: &mut EditorSession,
    params: Value,
) -> Result<Value, String> {
    let source = StableId(required_string(&params, "source")?);
    execute_and_open(
        session,
        &params,
        EditorCommand::ClearExtraActionPointStep {
            source: source.clone(),
            slot: required_u8(&params, "slot")?,
        },
        source,
    )
}

fn execute_and_open(
    session: &mut EditorSession,
    params: &Value,
    command: EditorCommand,
    source: StableId,
) -> Result<Value, String> {
    let change = execute(session, params, command)?;
    let document = extra_action_point_open(session, json!({ "identity": source.0 }))?;
    Ok(json!({ "change": change, "document": document }))
}
