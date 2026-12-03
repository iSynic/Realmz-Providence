//! Native session routes for Phase 3 `StatusEffect` & Form definitions and
//! record-level `scriptHooks` on Spells, Items, and Monsters.

use crate::execute;
use crate::request_params::required_value;
use providence_core::model::{
    KNOWN_ACTOR_STATS, RecordHookOwnerKind, STATUS_EFFECT_HOOK_KEYS, STATUS_EFFECT_LOCKED_SLOTS,
    STATUS_EFFECT_SPELL_SCHOOLS, STATUS_EFFECT_TRAITS, ScenarioActionRecord, StableId,
    StatusEffectKind, StatusEffectRecord, qualified_status_effect_id, record_hook_contract,
};
use providence_core::safe_script::{
    compute_yielding_scenario_action_chains, compute_yielding_scenario_actions,
};
use providence_core::session::{EditorCommand, EditorSession};
use providence_core::validation::{DraftFieldIssue, FieldSegment};
use serde::de::DeserializeOwned;
use serde_json::{Value, json};
use std::collections::{BTreeMap, BTreeSet};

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
        "status-effect.list" => status_effect_list(session, params),
        "status-effect.open" => status_effect_open(session, params),
        "status-effect.check-draft" => status_effect_check_draft(session, params),
        "status-effect.upsert" => {
            let effect: StatusEffectRecord = parse_param(&params, "effect")?;
            let new_actions: Vec<ScenarioActionRecord> = match params.get("newActions") {
                Some(value) if !value.is_null() => parse_param(&params, "newActions")?,
                _ => Vec::new(),
            };
            execute(
                session,
                &params,
                EditorCommand::UpsertStatusEffect {
                    effect: Box::new(effect),
                    create: params.get("create").and_then(Value::as_bool) == Some(true),
                    new_actions,
                },
            )
        }
        "status-effect.delete" => {
            let id: StableId = parse_param(&params, "id")?;
            execute(session, &params, EditorCommand::DeleteStatusEffect { id })
        }
        "script-hooks.get" => script_hooks_get(session, params),
        "script-hooks.set" => {
            let owner_kind: RecordHookOwnerKind = parse_param(&params, "ownerKind")?;
            let owner_id: StableId = parse_param(&params, "ownerId")?;
            let hooks: BTreeMap<String, StableId> = parse_param(&params, "hooks")?;
            execute(
                session,
                &params,
                EditorCommand::SetRecordScriptHooks {
                    owner_kind,
                    owner_id,
                    hooks,
                },
            )
        }
        _ => Err(format!("unknown method {method}")),
    }
}

fn status_effect_list(session: &mut EditorSession, params: Value) -> Result<Value, String> {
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
    let kind_filter: Option<StatusEffectKind> = params
        .get("kind")
        .filter(|v| !v.is_null() && v.as_str() != Some("") && v.as_str() != Some("all"))
        .map(|v| serde_json::from_value(v.clone()).map_err(|e| format!("invalid kind: {e}")))
        .transpose()?;

    let all_references = session.references();
    let snapshot = session.snapshot();
    let matches: Vec<&StatusEffectRecord> = snapshot
        .status_effects
        .iter()
        .filter(|effect| {
            kind_filter.is_none_or(|k| effect.kind == k)
                && (query.is_empty()
                    || effect.id.0.to_lowercase().contains(&query)
                    || effect.name.to_lowercase().contains(&query)
                    || effect.description.to_lowercase().contains(&query)
                    || effect
                        .tags
                        .iter()
                        .any(|tag| tag.to_lowercase().contains(&query)))
        })
        .collect();
    let total = matches.len();
    let items: Vec<Value> = matches
        .into_iter()
        .skip(offset)
        .take(limit)
        .map(|effect| {
            let prefixed = format!("status-effect:{}", effect.id.0);
            let used_by_count = all_references
                .iter()
                .filter(|r| r.target_id == effect.id.0 || r.target_id == prefixed)
                .count();
            json!({
                "id": effect.id,
                "qualifiedId": qualified_status_effect_id(&snapshot.project_id, &effect.id),
                "name": effect.name,
                "description": effect.description,
                "iconResource": effect.icon_resource,
                "kind": effect.kind,
                "tags": effect.tags,
                "durationUnit": effect.duration_unit,
                "defaultDuration": effect.default_duration,
                "stackMode": effect.stack_mode,
                "maxStacks": effect.max_stacks,
                "formPriority": effect.form_priority,
                "traitCount": effect.implies_conditions.len(),
                "modifierCount": effect.modifiers.len(),
                "hookCount": effect.hooks.len(),
                "hasFormOverlay": effect.form_overlay.is_some(),
                "usedByCount": used_by_count,
            })
        })
        .collect();
    // Natural-attack damage types already used, so authors reuse them rather than coin variants.
    let mut damage_types: BTreeMap<&str, usize> = BTreeMap::new();
    for attack in snapshot
        .status_effects
        .iter()
        .filter_map(|effect| effect.form_overlay.as_ref())
        .flat_map(|overlay| &overlay.attack_overrides)
    {
        *damage_types.entry(attack.damage_type.as_str()).or_default() += 1;
    }
    Ok(json!({
        "revision": session.revision(),
        "authoringTarget": snapshot.authoring_target,
        "items": items,
        "offset": offset,
        "limit": limit,
        "total": total,
        "truncated": offset + limit < total,
        "catalog": {
            "traits": STATUS_EFFECT_TRAITS,
            "spellSchools": STATUS_EFFECT_SPELL_SCHOOLS,
            "lockedSlots": STATUS_EFFECT_LOCKED_SLOTS,
            "hookKeys": STATUS_EFFECT_HOOK_KEYS,
            "knownStats": KNOWN_ACTOR_STATS,
            "damageTypes": damage_types,
            "eligibleHookActions": eligible_hook_actions(snapshot),
            "actionNames": action_names(snapshot),
        },
    }))
}

/// Scenario Actions a status-effect hook may bind. The list catalog carries them too, so the
/// first effect of a scenario can bind an existing action before any effect is open.
fn eligible_hook_actions(snapshot: &providence_core::model::ProjectSnapshot) -> Vec<Value> {
    let yielding_actions = compute_yielding_action_ids(snapshot);
    snapshot
        .scenario_actions
        .iter()
        .filter(|action| {
            action
                .allowed_contexts
                .contains(&providence_core::model::SafeActionContext::RuleModifier)
        })
        .map(|action| {
            json!({
                "id": action.id,
                "name": action.name,
                "yields": yielding_actions.contains(&action.id.0),
            })
        })
        .collect()
}

/// Hooks and callers name Scenario Actions; authors read their display names. Staging also
/// treats every key as a taken action ID.
fn action_names(snapshot: &providence_core::model::ProjectSnapshot) -> BTreeMap<&str, &str> {
    snapshot
        .scenario_actions
        .iter()
        .map(|action| (action.id.0.as_str(), action.name.as_str()))
        .collect()
}

fn status_effect_open(session: &mut EditorSession, params: Value) -> Result<Value, String> {
    let id: StableId = parse_param(&params, "id")?;
    let all_references = session.references();
    let all_diagnostics = session.diagnostics();
    let snapshot = session.snapshot();
    let Some(effect) = snapshot.status_effects.iter().find(|item| item.id == id) else {
        return Err(format!("Status Effect '{}' was not found.", id.0));
    };
    let prefixed = format!("status-effect:{}", id.0);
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
                || d.message.contains(&format!("[{prefixed}]"))
        })
        .collect();
    let eligible_hook_actions = eligible_hook_actions(snapshot);
    let field_issues = effect.field_issues(&snapshot.project_id);
    let action_names = action_names(snapshot);
    Ok(json!({
        "revision": session.revision(),
        "effect": effect,
        "fieldIssues": field_issues,
        "actionNames": action_names,
        "qualifiedId": qualified_status_effect_id(&snapshot.project_id, &effect.id),
        "references": references,
        "usedBy": used_by,
        "diagnostics": diagnostics,
        "eligibleHookActions": eligible_hook_actions,
    }))
}

/// Checks an unsaved draft so the editor can mark fields while the author types. It reads
/// no references or project diagnostics and never stores the draft.
fn status_effect_check_draft(session: &mut EditorSession, params: Value) -> Result<Value, String> {
    let draft: StatusEffectRecord = parse_param(&params, "draft")?;
    let saved_id = params
        .get("savedId")
        .and_then(Value::as_str)
        .map(|id| StableId(id.to_owned()));
    let snapshot = session.snapshot();
    let mut issues = draft.field_issues(&snapshot.project_id);
    let taken = saved_id.as_ref() != Some(&draft.id)
        && snapshot
            .status_effects
            .iter()
            .any(|effect| effect.id == draft.id);
    if taken {
        issues.push(DraftFieldIssue::new(
            vec![FieldSegment::from("id")],
            "Another status effect already uses this ID.",
        ));
    }
    // A hook may bind an existing action or one the same Apply creates.
    let staged: BTreeSet<String> = params
        .get("newActionIds")
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
        .filter_map(|id| id.as_str().map(str::to_owned))
        .collect();
    for (hook, action_id) in &draft.hooks {
        let exists = staged.contains(&action_id.0)
            || snapshot
                .scenario_actions
                .iter()
                .any(|action| action.id == *action_id);
        if !exists {
            issues.push(DraftFieldIssue::new(
                vec![
                    FieldSegment::from("hooks"),
                    FieldSegment::from(hook.as_str()),
                ],
                "Choose an action; the bound one no longer exists.",
            ));
        }
    }
    // A staged action needs an ID no existing Scenario Action holds.
    for (hook, action_id) in &draft.hooks {
        let collides = staged.contains(&action_id.0)
            && snapshot
                .scenario_actions
                .iter()
                .any(|action| action.id == *action_id);
        if collides {
            issues.push(DraftFieldIssue::new(
                vec![
                    FieldSegment::from("hooks"),
                    FieldSegment::from(hook.as_str()),
                ],
                "A Scenario Action already uses this ID.",
            ));
        }
    }
    Ok(json!({"revision": session.revision(), "fieldIssues": issues}))
}

fn script_hooks_get(session: &mut EditorSession, params: Value) -> Result<Value, String> {
    let owner_kind: RecordHookOwnerKind = parse_param(&params, "ownerKind")?;
    let owner_id: StableId = parse_param(&params, "ownerId")?;
    let all_diagnostics = session.diagnostics();
    let snapshot = session.snapshot();
    let current_hooks = snapshot
        .record_script_hooks
        .iter()
        .find(|entry| entry.owner_kind == owner_kind && entry.owner_id == owner_id)
        .map(|entry| entry.hooks.clone())
        .unwrap_or_default();
    let diagnostics: Vec<_> = all_diagnostics
        .into_iter()
        .filter(|d| {
            d.entity.as_ref().is_some_and(|e| e == &owner_id) || d.message.contains(&owner_id.0)
        })
        .collect();
    let yield_chains = compute_yielding_scenario_action_chains(snapshot);
    let slots: Vec<Value> = owner_kind
        .allowed_hook_keys()
        .iter()
        .filter_map(|&key| {
            let (required_context, allows_yield) = record_hook_contract(owner_kind, key)?;
            let bound_action = current_hooks.get(key).cloned();
            let bound_yield_chain = bound_action
                .as_ref()
                .and_then(|aid| yield_chains.get(aid))
                .cloned()
                .unwrap_or_default();
            let eligible_actions: Vec<Value> = snapshot
                .scenario_actions
                .iter()
                .filter(|action| action.allowed_contexts.contains(&required_context))
                .map(|action| {
                    let chain = yield_chains.get(&action.id).cloned().unwrap_or_default();
                    let yields = !chain.is_empty();
                    json!({
                        "id": action.id,
                        "name": action.name,
                        "yields": yields,
                        "yieldChain": chain,
                        "compatible": allows_yield || !yields,
                    })
                })
                .collect();
            Some(json!({
                "key": key,
                "requiredContext": required_context,
                "allowsYield": allows_yield,
                "boundActionId": bound_action,
                "boundYieldChain": bound_yield_chain,
                "eligibleActions": eligible_actions,
            }))
        })
        .collect();
    Ok(json!({
        "revision": session.revision(),
        "authoringTarget": snapshot.authoring_target,
        "ownerKind": owner_kind,
        "ownerId": owner_id,
        "hooks": current_hooks,
        "slots": slots,
        "diagnostics": diagnostics,
    }))
}

fn compute_yielding_action_ids(
    snapshot: &providence_core::model::ProjectSnapshot,
) -> BTreeSet<String> {
    compute_yielding_scenario_actions(snapshot)
        .into_iter()
        .map(|id| id.0)
        .collect()
}
