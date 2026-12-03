//! Derived typed references for Safe Scenario Actions and Enhanced timelines.
//!
//! Feeds Providence's derived `Find Uses`, `Used By`, and `Issues` projections
//! without persisting any graph authority.

use super::content_refs::ContentNameIndex;
use crate::model::{
    EnhancedTimelineStep, ProjectSnapshot, SafeContentRef, SafeContentRefKind, SafeExpr, SafeStmt,
    StableId,
};
use crate::references::{
    FieldPath, ReferenceDescriptor, RepairAction, ResolutionState, TargetKind,
};
use std::collections::BTreeSet;

pub fn derive_safe_action_references(snapshot: &ProjectSnapshot) -> Vec<ReferenceDescriptor> {
    let content_index = ContentNameIndex::from_snapshot(snapshot);
    let action_ids: BTreeSet<&str> = snapshot
        .scenario_actions
        .iter()
        .map(|action| action.id.0.as_str())
        .collect();
    let mut references = Vec::new();

    for action in &snapshot.scenario_actions {
        let source = StableId(format!("scenario-action:{}", action.id.0));
        collect_stmt_refs(
            &source,
            "body",
            &action.body,
            &content_index,
            &action_ids,
            &mut references,
        );
    }

    for timeline in &snapshot.enhanced_timelines {
        for (step_idx, step) in timeline.steps.iter().enumerate() {
            if let EnhancedTimelineStep::CallScenarioAction {
                action_id,
                arguments,
                ..
            } = step
            {
                let resolved = action_ids.contains(action_id.0.as_str());
                references.push(ReferenceDescriptor {
                    source: timeline.owner_id.clone(),
                    field: FieldPath(format!("timeline[{step_idx}].actionId")),
                    target_kind: TargetKind::ScenarioProgram,
                    target_id: format!("scenario-action:{}", action_id.0),
                    required: true,
                    stock_fallback: None,
                    resolution: if resolved {
                        ResolutionState::Resolved
                    } else {
                        ResolutionState::Missing
                    },
                    repair_actions: if resolved {
                        Vec::new()
                    } else {
                        vec![RepairAction::Retarget, RepairAction::CreateTarget]
                    },
                    byte_provenance: None,
                });
                for (arg_name, expr) in arguments {
                    collect_expr_refs(
                        &timeline.owner_id,
                        &format!("timeline[{step_idx}].arguments.{arg_name}"),
                        expr,
                        &content_index,
                        &mut references,
                    );
                }
            }
        }
    }

    let spell_ids: BTreeSet<&str> = snapshot
        .standard_spells
        .iter()
        .chain(&snapshot.scenario_spells)
        .map(|s| s.definition.id.0.as_str())
        .collect();

    for effect in &snapshot.status_effects {
        let source = StableId(format!("status-effect:{}", effect.id.0));
        for (hook_key, action_id) in &effect.hooks {
            let resolved = action_ids.contains(action_id.0.as_str());
            references.push(ReferenceDescriptor {
                source: source.clone(),
                field: FieldPath(format!("hooks.{hook_key}")),
                target_kind: TargetKind::ScenarioProgram,
                target_id: format!("scenario-action:{}", action_id.0),
                required: true,
                stock_fallback: None,
                resolution: if resolved {
                    ResolutionState::Resolved
                } else {
                    ResolutionState::Missing
                },
                repair_actions: if resolved {
                    Vec::new()
                } else {
                    vec![RepairAction::Retarget, RepairAction::CreateTarget]
                },
                byte_provenance: None,
            });
        }
        if let Some(overlay) = &effect.form_overlay {
            for (idx, spell_id) in overlay.granted_spells.iter().enumerate() {
                let resolved = spell_ids.contains(spell_id.0.as_str());
                references.push(ReferenceDescriptor {
                    source: source.clone(),
                    field: FieldPath(format!("formOverlay.grantedSpells[{idx}]")),
                    target_kind: TargetKind::Spell,
                    target_id: spell_id.0.clone(),
                    required: true,
                    stock_fallback: None,
                    resolution: if resolved {
                        ResolutionState::Resolved
                    } else {
                        ResolutionState::Missing
                    },
                    repair_actions: if resolved {
                        Vec::new()
                    } else {
                        vec![RepairAction::Retarget]
                    },
                    byte_provenance: None,
                });
            }
        }
    }

    for entry in &snapshot.record_script_hooks {
        for (hook_key, action_id) in &entry.hooks {
            let resolved = action_ids.contains(action_id.0.as_str());
            references.push(ReferenceDescriptor {
                source: entry.owner_id.clone(),
                field: FieldPath(format!("scriptHooks.{hook_key}")),
                target_kind: TargetKind::ScenarioProgram,
                target_id: format!("scenario-action:{}", action_id.0),
                required: true,
                stock_fallback: None,
                resolution: if resolved {
                    ResolutionState::Resolved
                } else {
                    ResolutionState::Missing
                },
                repair_actions: if resolved {
                    Vec::new()
                } else {
                    vec![RepairAction::Retarget, RepairAction::CreateTarget]
                },
                byte_provenance: None,
            });
        }
    }

    references
}

fn collect_stmt_refs(
    source: &StableId,
    prefix: &str,
    stmts: &[SafeStmt],
    content_index: &ContentNameIndex,
    action_ids: &BTreeSet<&str>,
    out: &mut Vec<ReferenceDescriptor>,
) {
    for (index, stmt) in stmts.iter().enumerate() {
        let path = format!("{prefix}[{index}]");
        match stmt {
            SafeStmt::Comment { .. } | SafeStmt::Halt { .. } => {}
            SafeStmt::Let { value, .. } | SafeStmt::Assign { value, .. } => {
                collect_expr_refs(source, &format!("{path}.value"), value, content_index, out);
            }
            SafeStmt::If {
                condition,
                then_body,
                elif_branches,
                else_body,
            } => {
                collect_expr_refs(
                    source,
                    &format!("{path}.condition"),
                    condition,
                    content_index,
                    out,
                );
                collect_stmt_refs(
                    source,
                    &format!("{path}.then"),
                    then_body,
                    content_index,
                    action_ids,
                    out,
                );
                for (elif_idx, branch) in elif_branches.iter().enumerate() {
                    collect_expr_refs(
                        source,
                        &format!("{path}.elif[{elif_idx}].condition"),
                        &branch.condition,
                        content_index,
                        out,
                    );
                    collect_stmt_refs(
                        source,
                        &format!("{path}.elif[{elif_idx}].body"),
                        &branch.body,
                        content_index,
                        action_ids,
                        out,
                    );
                }
                collect_stmt_refs(
                    source,
                    &format!("{path}.else"),
                    else_body,
                    content_index,
                    action_ids,
                    out,
                );
            }
            SafeStmt::While { condition, body } => {
                collect_expr_refs(
                    source,
                    &format!("{path}.condition"),
                    condition,
                    content_index,
                    out,
                );
                collect_stmt_refs(
                    source,
                    &format!("{path}.body"),
                    body,
                    content_index,
                    action_ids,
                    out,
                );
            }
            SafeStmt::ForEach {
                collection, body, ..
            } => {
                collect_expr_refs(
                    source,
                    &format!("{path}.collection"),
                    collection,
                    content_index,
                    out,
                );
                collect_stmt_refs(
                    source,
                    &format!("{path}.body"),
                    body,
                    content_index,
                    action_ids,
                    out,
                );
            }
            SafeStmt::MatchChoice { prompt, arms } => {
                collect_expr_refs(
                    source,
                    &format!("{path}.prompt"),
                    prompt,
                    content_index,
                    out,
                );
                for (arm_idx, arm) in arms.iter().enumerate() {
                    collect_stmt_refs(
                        source,
                        &format!("{path}.arm[{arm_idx}]"),
                        &arm.body,
                        content_index,
                        action_ids,
                        out,
                    );
                }
            }
            SafeStmt::MatchValue {
                subject,
                arms,
                default_body,
            } => {
                collect_expr_refs(
                    source,
                    &format!("{path}.subject"),
                    subject,
                    content_index,
                    out,
                );
                for (arm_idx, arm) in arms.iter().enumerate() {
                    collect_stmt_refs(
                        source,
                        &format!("{path}.arm[{arm_idx}]"),
                        &arm.body,
                        content_index,
                        action_ids,
                        out,
                    );
                }
                if let Some(body) = default_body {
                    collect_stmt_refs(
                        source,
                        &format!("{path}.default"),
                        body,
                        content_index,
                        action_ids,
                        out,
                    );
                }
            }
            SafeStmt::Operation { arguments, .. } => {
                for (arg_name, expr) in arguments {
                    collect_expr_refs(
                        source,
                        &format!("{path}.arguments.{arg_name}"),
                        expr,
                        content_index,
                        out,
                    );
                }
            }
            SafeStmt::CallAction {
                action_id,
                arguments,
                ..
            } => {
                let resolved = action_ids.contains(action_id.0.as_str());
                out.push(ReferenceDescriptor {
                    source: source.clone(),
                    field: FieldPath(format!("{path}.actionId")),
                    target_kind: TargetKind::ScenarioProgram,
                    target_id: format!("scenario-action:{}", action_id.0),
                    required: true,
                    stock_fallback: None,
                    resolution: if resolved {
                        ResolutionState::Resolved
                    } else {
                        ResolutionState::Missing
                    },
                    repair_actions: if resolved {
                        Vec::new()
                    } else {
                        vec![RepairAction::Retarget, RepairAction::CreateTarget]
                    },
                    byte_provenance: None,
                });
                for (arg_name, expr) in arguments {
                    collect_expr_refs(
                        source,
                        &format!("{path}.arguments.{arg_name}"),
                        expr,
                        content_index,
                        out,
                    );
                }
            }
            SafeStmt::Return { value } => {
                if let Some(expr) = value {
                    collect_expr_refs(source, &format!("{path}.value"), expr, content_index, out);
                }
            }
        }
    }
}

fn collect_expr_refs(
    source: &StableId,
    field: &str,
    expr: &SafeExpr,
    content_index: &ContentNameIndex,
    out: &mut Vec<ReferenceDescriptor>,
) {
    match expr {
        SafeExpr::Literal { .. } | SafeExpr::Variable { .. } => {}
        SafeExpr::ContentRef { reference } => {
            out.push(descriptor_for_content_ref(
                source,
                field,
                reference,
                content_index,
            ));
        }
        SafeExpr::Array { values } => {
            for (idx, value) in values.iter().enumerate() {
                collect_expr_refs(
                    source,
                    &format!("{field}[{idx}]"),
                    value,
                    content_index,
                    out,
                );
            }
        }
        SafeExpr::Record { fields } => {
            for (key, value) in fields {
                collect_expr_refs(source, &format!("{field}.{key}"), value, content_index, out);
            }
        }
        SafeExpr::Unary { operand, .. } => {
            collect_expr_refs(source, field, operand, content_index, out)
        }
        SafeExpr::Binary { left, right, .. } => {
            collect_expr_refs(source, field, left, content_index, out);
            collect_expr_refs(source, field, right, content_index, out);
        }
        SafeExpr::Member { object, .. } => {
            collect_expr_refs(source, field, object, content_index, out)
        }
        SafeExpr::Collection {
            collection,
            predicate,
            ..
        } => {
            collect_expr_refs(source, field, collection, content_index, out);
            if let Some(pred) = predicate {
                collect_expr_refs(source, field, pred, content_index, out);
            }
        }
    }
}

fn descriptor_for_content_ref(
    source: &StableId,
    field: &str,
    reference: &SafeContentRef,
    content_index: &ContentNameIndex,
) -> ReferenceDescriptor {
    let resolved = content_index.runtime_id(reference).is_some();
    ReferenceDescriptor {
        source: source.clone(),
        field: FieldPath(field.to_string()),
        target_kind: match reference.kind {
            SafeContentRefKind::Battle => TargetKind::Battle,
            SafeContentRefKind::Item => TargetKind::Item,
            SafeContentRefKind::Treasure => TargetKind::Treasure,
            SafeContentRefKind::Shop => TargetKind::Shop,
            SafeContentRefKind::Spell => TargetKind::Spell,
            SafeContentRefKind::Monster => TargetKind::Monster,
            SafeContentRefKind::Quest => TargetKind::QuestFlag,
            SafeContentRefKind::Map => TargetKind::Map,
            SafeContentRefKind::Message => TargetKind::Message,
            SafeContentRefKind::StatusEffect => TargetKind::StatusEffect,
        },
        target_id: content_ref_target_id(reference, content_index),
        required: true,
        stock_fallback: None,
        resolution: if resolved {
            ResolutionState::Resolved
        } else {
            ResolutionState::Missing
        },
        repair_actions: if resolved {
            Vec::new()
        } else {
            vec![RepairAction::Retarget, RepairAction::EditSource]
        },
        byte_provenance: None,
    }
}

/// Uses the target id that each kind's Classic references carry, so Find Uses,
/// Used By counts and `reference_target_identity` see Scenario Action callers.
/// Battles, treasures, shops, messages and quest flags are bare native numbers;
/// the other kinds already share the Classic stable identity.
fn content_ref_target_id(reference: &SafeContentRef, content_index: &ContentNameIndex) -> String {
    match reference.kind {
        SafeContentRefKind::StatusEffect => format!("status-effect:{}", reference.target.0),
        SafeContentRefKind::Battle
        | SafeContentRefKind::Treasure
        | SafeContentRefKind::Shop
        | SafeContentRefKind::Message
        | SafeContentRefKind::Quest => content_index
            .native_id_for(reference)
            .map_or_else(|| reference.target.0.clone(), |id| id.to_string()),
        SafeContentRefKind::Item
        | SafeContentRefKind::Spell
        | SafeContentRefKind::Monster
        | SafeContentRefKind::Map => reference.target.0.clone(),
    }
}

/// Collects every Battle native ID referenced directly in `arguments` or transitively
/// inside `root_action_id` and its called helpers, guarding against helper cycles.
pub fn collect_safe_action_battle_ids(
    snapshot: &ProjectSnapshot,
    root_action_id: &StableId,
    arguments: &std::collections::BTreeMap<String, SafeExpr>,
    content_index: &ContentNameIndex,
) -> BTreeSet<u32> {
    let mut battles = BTreeSet::new();
    for expr in arguments.values() {
        collect_expr_battles(expr, content_index, &mut battles);
    }
    let mut visited = BTreeSet::new();
    collect_action_battles(
        snapshot,
        root_action_id,
        content_index,
        &mut visited,
        &mut battles,
    );
    battles
}

fn collect_action_battles(
    snapshot: &ProjectSnapshot,
    action_id: &StableId,
    content_index: &ContentNameIndex,
    visited: &mut BTreeSet<String>,
    out: &mut BTreeSet<u32>,
) {
    if !visited.insert(action_id.0.clone()) {
        return;
    }
    let Some(action) = snapshot
        .scenario_actions
        .iter()
        .find(|item| item.id == *action_id)
    else {
        return;
    };
    collect_stmts_battles(snapshot, &action.body, content_index, visited, out);
}

fn collect_stmts_battles(
    snapshot: &ProjectSnapshot,
    stmts: &[SafeStmt],
    content_index: &ContentNameIndex,
    visited: &mut BTreeSet<String>,
    out: &mut BTreeSet<u32>,
) {
    for stmt in stmts {
        match stmt {
            SafeStmt::Comment { .. } | SafeStmt::Halt { .. } => {}
            SafeStmt::Let { value, .. } | SafeStmt::Assign { value, .. } => {
                collect_expr_battles(value, content_index, out);
            }
            SafeStmt::If {
                condition,
                then_body,
                elif_branches,
                else_body,
            } => {
                collect_expr_battles(condition, content_index, out);
                collect_stmts_battles(snapshot, then_body, content_index, visited, out);
                for branch in elif_branches {
                    collect_expr_battles(&branch.condition, content_index, out);
                    collect_stmts_battles(snapshot, &branch.body, content_index, visited, out);
                }
                collect_stmts_battles(snapshot, else_body, content_index, visited, out);
            }
            SafeStmt::While { condition, body } => {
                collect_expr_battles(condition, content_index, out);
                collect_stmts_battles(snapshot, body, content_index, visited, out);
            }
            SafeStmt::ForEach {
                collection, body, ..
            } => {
                collect_expr_battles(collection, content_index, out);
                collect_stmts_battles(snapshot, body, content_index, visited, out);
            }
            SafeStmt::MatchChoice { prompt, arms } => {
                collect_expr_battles(prompt, content_index, out);
                for arm in arms {
                    collect_stmts_battles(snapshot, &arm.body, content_index, visited, out);
                }
            }
            SafeStmt::MatchValue {
                subject,
                arms,
                default_body,
            } => {
                collect_expr_battles(subject, content_index, out);
                for arm in arms {
                    collect_stmts_battles(snapshot, &arm.body, content_index, visited, out);
                }
                if let Some(body) = default_body {
                    collect_stmts_battles(snapshot, body, content_index, visited, out);
                }
            }
            SafeStmt::Operation { arguments, .. } => {
                for expr in arguments.values() {
                    collect_expr_battles(expr, content_index, out);
                }
            }
            SafeStmt::CallAction {
                action_id,
                arguments,
                ..
            } => {
                for expr in arguments.values() {
                    collect_expr_battles(expr, content_index, out);
                }
                collect_action_battles(snapshot, action_id, content_index, visited, out);
            }
            SafeStmt::Return { value } => {
                if let Some(expr) = value {
                    collect_expr_battles(expr, content_index, out);
                }
            }
        }
    }
}

fn collect_expr_battles(
    expr: &SafeExpr,
    content_index: &ContentNameIndex,
    out: &mut BTreeSet<u32>,
) {
    match expr {
        SafeExpr::Literal { .. } | SafeExpr::Variable { .. } => {}
        SafeExpr::ContentRef { reference } => {
            if reference.kind == SafeContentRefKind::Battle
                && let Some(id) = content_index.native_id_for(reference)
            {
                out.insert(id);
            }
        }
        SafeExpr::Array { values } => {
            for item in values {
                collect_expr_battles(item, content_index, out);
            }
        }
        SafeExpr::Record { fields } => {
            for value in fields.values() {
                collect_expr_battles(value, content_index, out);
            }
        }
        SafeExpr::Unary { operand, .. } => collect_expr_battles(operand, content_index, out),
        SafeExpr::Binary { left, right, .. } => {
            collect_expr_battles(left, content_index, out);
            collect_expr_battles(right, content_index, out);
        }
        SafeExpr::Member { object, .. } => collect_expr_battles(object, content_index, out),
        SafeExpr::Collection {
            collection,
            predicate,
            ..
        } => {
            collect_expr_battles(collection, content_index, out);
            if let Some(pred) = predicate {
                collect_expr_battles(pred, content_index, out);
            }
        }
    }
}
