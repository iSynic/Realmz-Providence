//! Native session routes for `AuthoringTarget`, Safe Scenario Actions,
//! persistent state variables, and `RebuiltEnhanced` timelines.

use crate::execute;
use crate::request_params::required_value;
use providence_core::model::{
    AuthoringTarget, EnhancedProgramTimeline, SafeStateScope, ScenarioActionRecord,
    ScenarioStateVariable, StableId,
};
use providence_core::safe_script::{
    ContentNameIndex, format_single_action, host_catalog_descriptors, parse_script_module,
};
use providence_core::session::{EditorCommand, EditorSession, ExpectedRevisionCommand, Revision};
use serde::de::DeserializeOwned;
use serde_json::{Value, json};

fn parse_param<T: DeserializeOwned>(params: &Value, key: &str) -> Result<T, String> {
    let raw = required_value(params, key)?;
    serde_json::from_value(raw.clone()).map_err(|error| format!("invalid {key}: {error}"))
}

pub(super) fn dispatch(
    session: &mut EditorSession,
    method: &str,
    params: Value,
) -> Result<Value, String> {
    match method {
        "authoring-target.get" => Ok(json!({
            "revision": session.revision(),
            "authoringTarget": session.snapshot().authoring_target,
        })),
        "authoring-target.set" => {
            let target: AuthoringTarget = parse_param(&params, "target")?;
            execute(
                session,
                &params,
                EditorCommand::SetAuthoringTarget { target },
            )
        }
        "scenario-action.host-catalog" => Ok(json!({
            "revision": session.revision(),
            "operations": host_catalog_descriptors(),
        })),
        "scenario-action.list" => scenario_action_list(session, params),
        "scenario-action.open" => scenario_action_open(session, params),
        "scenario-action.apply-outline" => {
            let action: ScenarioActionRecord = parse_param(&params, "action")?;
            let create = params.get("create").and_then(Value::as_bool) == Some(true);
            execute(
                session,
                &params,
                EditorCommand::UpsertScenarioAction {
                    action: Box::new(action),
                    create,
                },
            )
        }
        "scenario-action.apply-code" => scenario_action_apply_code(session, params),
        "scenario-action.delete" => {
            let id: StableId = parse_param(&params, "id")?;
            execute(session, &params, EditorCommand::DeleteScenarioAction { id })
        }
        "state-variable.list" => Ok(json!({
            "revision": session.revision(),
            "items": session.snapshot().state_definitions,
            "total": session.snapshot().state_definitions.len(),
        })),
        "state-variable.upsert" => {
            let variable: ScenarioStateVariable = parse_param(&params, "variable")?;
            execute(
                session,
                &params,
                EditorCommand::UpsertStateVariable { variable },
            )
        }
        "state-variable.delete" => {
            let scope: SafeStateScope = parse_param(&params, "scope")?;
            let name: String = parse_param(&params, "name")?;
            execute(
                session,
                &params,
                EditorCommand::DeleteStateVariable { scope, name },
            )
        }
        _ => dispatch_timelines(session, method, params),
    }
}

/// Enhanced timeline routes; writes require the timeline the caller opened.
fn dispatch_timelines(
    session: &mut EditorSession,
    method: &str,
    params: Value,
) -> Result<Value, String> {
    match method {
        "enhanced-timeline.open" => {
            let owner_id: StableId = parse_param(&params, "ownerId")?;
            let timeline = session
                .snapshot()
                .enhanced_timelines
                .iter()
                .find(|item| item.owner_id == owner_id)
                .cloned();
            Ok(json!({
                "revision": session.revision(),
                "ownerId": owner_id,
                "timeline": timeline,
            }))
        }
        "enhanced-timeline.upsert" => {
            let timeline: EnhancedProgramTimeline = parse_param(&params, "timeline")?;
            super::record_timelines::require_unchanged_base(session, &params, &timeline.owner_id)?;
            execute(
                session,
                &params,
                EditorCommand::UpsertEnhancedTimeline {
                    timeline: Box::new(timeline),
                },
            )
        }
        "enhanced-timeline.counts" => timeline_counts(session, &params),
        "enhanced-timeline.clear" => {
            let owner_id: StableId = parse_param(&params, "ownerId")?;
            super::record_timelines::require_unchanged_base(session, &params, &owner_id)?;
            execute(
                session,
                &params,
                EditorCommand::ClearEnhancedTimeline { owner_id },
            )
        }
        _ => Err(format!("unknown method {method}")),
    }
}

/// Step counts for an encounter's four result timelines; `None` marks a result
/// with no timeline.
fn timeline_counts(session: &EditorSession, params: &Value) -> Result<Value, String> {
    let encounter: StableId = parse_param(params, "encounter")?;
    let counts: Vec<Option<usize>> = (0..4)
        .map(|result| {
            let owner = format!("{}:result:{result}", encounter.0);
            session
                .snapshot()
                .enhanced_timelines
                .iter()
                .find(|item| item.owner_id.0 == owner)
                .map(|item| item.steps.len())
        })
        .collect();
    Ok(json!({
        "revision": session.revision(),
        "encounter": encounter,
        "counts": counts,
    }))
}

fn scenario_action_list(session: &mut EditorSession, params: Value) -> Result<Value, String> {
    let offset = params.get("offset").and_then(Value::as_u64).unwrap_or(0) as usize;
    let limit = params
        .get("limit")
        .and_then(Value::as_u64)
        .unwrap_or(64)
        .clamp(1, 128) as usize;
    let query = params
        .get("query")
        .and_then(Value::as_str)
        .unwrap_or("")
        .trim()
        .to_lowercase();
    let all_references = session.references();
    let all_diagnostics = session.diagnostics();
    let snapshot = session.snapshot();
    let matches: Vec<&ScenarioActionRecord> = snapshot
        .scenario_actions
        .iter()
        .filter(|action| {
            query.is_empty()
                || action.id.0.to_lowercase().contains(&query)
                || action.name.to_lowercase().contains(&query)
                || action.description.to_lowercase().contains(&query)
        })
        .collect();
    let total = matches.len();
    let items: Vec<Value> = matches
        .into_iter()
        .skip(offset)
        .take(limit)
        .map(|action| {
            let prefixed = format!("scenario-action:{}", action.id.0);
            let caller_count = all_references
                .iter()
                .filter(|r| r.target_id == action.id.0 || r.target_id == prefixed)
                .count();
            let problem_count = all_diagnostics
                .iter()
                .filter(|d| {
                    d.entity
                        .as_ref()
                        .is_some_and(|e| e == &action.id || e.0 == prefixed)
                })
                .count();
            json!({
                "id": action.id,
                "name": action.name,
                "description": action.description,
                "visibility": action.visibility,
                "category": action.category,
                "parameters": action.parameters,
                "parameterCount": action.parameters.len(),
                "stepCount": count_safe_statements(&action.body),
                "callerCount": caller_count,
                "problemCount": problem_count,
                "returnType": action.return_type,
                "allowedContexts": action.allowed_contexts,
            })
        })
        .collect();
    Ok(json!({
        "revision": session.revision(),
        "authoringTarget": snapshot.authoring_target,
        "items": items,
        "offset": offset,
        "limit": limit,
        "total": total,
        "truncated": offset + limit < total,
    }))
}

fn scenario_action_open(session: &mut EditorSession, params: Value) -> Result<Value, String> {
    let id: StableId = parse_param(&params, "id")?;
    let all_references = session.references();
    let all_diagnostics = session.diagnostics();
    let snapshot = session.snapshot();
    let Some(action) = snapshot.scenario_actions.iter().find(|item| item.id == id) else {
        return Err(format!("Scenario Action '{}' was not found.", id.0));
    };
    let index = ContentNameIndex::from_snapshot(snapshot);
    let code = format_single_action(
        action,
        &snapshot.state_definitions,
        &snapshot.scenario_actions,
        &index,
    );
    let prefixed = format!("scenario-action:{}", id.0);
    let references: Vec<_> = all_references
        .iter()
        .filter(|r| r.source == id || r.source.0 == prefixed)
        .cloned()
        .collect();
    let used_by: Vec<_> = all_references
        .iter()
        .filter(|r| r.target_id == id.0 || r.target_id == prefixed)
        .take(128)
        .cloned()
        .collect();
    let diagnostics: Vec<_> = all_diagnostics
        .into_iter()
        .filter(|d| {
            d.entity
                .as_ref()
                .is_some_and(|e| e == &id || e.0 == prefixed)
        })
        .collect();
    Ok(json!({
        "revision": session.revision(),
        "action": action,
        "code": code,
        "stepCount": count_safe_statements(&action.body),
        "references": references,
        "usedBy": used_by,
        "diagnostics": diagnostics,
    }))
}

fn count_safe_statements(stmts: &[providence_core::model::SafeStmt]) -> usize {
    use providence_core::model::SafeStmt;
    let mut total = 0;
    for stmt in stmts {
        if matches!(stmt, SafeStmt::Comment { .. }) {
            continue;
        }
        total += 1;
        match stmt {
            SafeStmt::If {
                then_body,
                elif_branches,
                else_body,
                ..
            } => {
                total += count_safe_statements(then_body);
                for branch in elif_branches {
                    total += count_safe_statements(&branch.body);
                }
                total += count_safe_statements(else_body);
            }
            SafeStmt::While { body, .. } | SafeStmt::ForEach { body, .. } => {
                total += count_safe_statements(body);
            }
            SafeStmt::MatchChoice { arms, .. } => {
                for arm in arms {
                    total += count_safe_statements(&arm.body);
                }
            }
            SafeStmt::MatchValue {
                arms, default_body, ..
            } => {
                for arm in arms {
                    total += count_safe_statements(&arm.body);
                }
                if let Some(body) = default_body {
                    total += count_safe_statements(body);
                }
            }
            _ => {}
        }
    }
    total
}

fn scenario_action_apply_code(session: &mut EditorSession, params: Value) -> Result<Value, String> {
    let expected_revision = params
        .get("expectedRevision")
        .and_then(Value::as_u64)
        .ok_or_else(|| "missing expectedRevision".to_string())?;
    let code: String = parse_param(&params, "code")?;
    let snapshot = session.snapshot();
    let index = ContentNameIndex::from_snapshot(snapshot);
    let parsed = match parse_script_module(
        &code,
        &index,
        &snapshot.state_definitions,
        &snapshot.scenario_actions,
    ) {
        Ok(module) => module,
        Err(diagnostics) => {
            return Ok(json!({
                "applied": false,
                "revision": session.revision(),
                "diagnostics": diagnostics,
            }));
        }
    };
    let mut current_revision = Revision(expected_revision);
    for variable in parsed.state_variables {
        let ack = session
            .execute(ExpectedRevisionCommand {
                expected_revision: current_revision,
                command: EditorCommand::UpsertStateVariable { variable },
            })
            .map_err(|error| error.to_string())?;
        current_revision = ack.revision;
    }
    let mut updated_ids = Vec::new();
    for mut action in parsed.actions {
        if let Some(existing) = session
            .snapshot()
            .scenario_actions
            .iter()
            .find(|item| item.id == action.id)
        {
            if action.description.is_empty() {
                action.description = existing.description.clone();
            }
            if !existing.name.is_empty() {
                action.name = existing.name.clone();
            }
            if action.category == "story" && !existing.category.is_empty() {
                action.category = existing.category.clone();
            }
        }
        updated_ids.push(action.id.clone());
        let ack = session
            .execute(ExpectedRevisionCommand {
                expected_revision: current_revision,
                command: EditorCommand::UpsertScenarioAction {
                    action: Box::new(action),
                    create: false,
                },
            })
            .map_err(|error| error.to_string())?;
        current_revision = ack.revision;
    }
    Ok(json!({
        "applied": true,
        "revision": current_revision,
        "updatedActions": updated_ids,
        "diagnostics": [],
    }))
}
