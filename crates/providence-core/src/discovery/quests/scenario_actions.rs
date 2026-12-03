//! Quest reads and writes made by Rebuilt Enhanced Scenario Action steps.

use super::QuestOccurrence;
use crate::model::{
    ProjectSnapshot, SafeContentRefKind, SafeExpr, SafeLiteralValue, SafeStmt, ScenarioActionRecord,
};
use crate::safe_script::{ContentNameIndex, find_host_operation};

pub(super) fn derive(s: &ProjectSnapshot, out: &mut Vec<QuestOccurrence>) {
    if s.scenario_actions.is_empty() {
        return;
    }
    let index = ContentNameIndex::from_snapshot(s);
    for action in &s.scenario_actions {
        statements(&index, action, "body", &action.body, out);
    }
}

fn statements(
    index: &ContentNameIndex,
    action: &ScenarioActionRecord,
    prefix: &str,
    body: &[SafeStmt],
    out: &mut Vec<QuestOccurrence>,
) {
    for (position, stmt) in body.iter().enumerate() {
        let path = format!("{prefix}[{position}]");
        match stmt {
            SafeStmt::Operation {
                operation,
                arguments,
                ..
            } => operation_step(index, action, &path, operation, arguments, out),
            SafeStmt::If {
                then_body,
                elif_branches,
                else_body,
                ..
            } => {
                statements(index, action, &format!("{path}.then"), then_body, out);
                for (branch, elif) in elif_branches.iter().enumerate() {
                    let nested = format!("{path}.elif[{branch}].body");
                    statements(index, action, &nested, &elif.body, out);
                }
                statements(index, action, &format!("{path}.else"), else_body, out);
            }
            SafeStmt::While { body, .. } | SafeStmt::ForEach { body, .. } => {
                statements(index, action, &format!("{path}.body"), body, out);
            }
            SafeStmt::MatchChoice { arms, .. } => {
                for (arm, choice) in arms.iter().enumerate() {
                    let nested = format!("{path}.arm[{arm}]");
                    statements(index, action, &nested, &choice.body, out);
                }
            }
            SafeStmt::MatchValue {
                arms, default_body, ..
            } => {
                for (arm, value) in arms.iter().enumerate() {
                    let nested = format!("{path}.arm[{arm}]");
                    statements(index, action, &nested, &value.body, out);
                }
                if let Some(body) = default_body {
                    statements(index, action, &format!("{path}.default"), body, out);
                }
            }
            _ => {}
        }
    }
}

fn operation_step(
    index: &ContentNameIndex,
    action: &ScenarioActionRecord,
    path: &str,
    operation: &str,
    arguments: &std::collections::BTreeMap<String, SafeExpr>,
    out: &mut Vec<QuestOccurrence>,
) {
    let Some(capability) = find_host_operation(operation).map(|op| op.capability) else {
        return;
    };
    let changes = match capability {
        "core.quest.read" => false,
        "core.quest.write" => true,
        _ => return,
    };
    for (name, argument) in arguments {
        let SafeExpr::ContentRef { reference } = argument else {
            continue;
        };
        if reference.kind != SafeContentRefKind::Quest {
            continue;
        }
        let Some(quest_id) = index
            .native_id_for(reference)
            .and_then(|id| i16::try_from(id).ok())
        else {
            continue;
        };
        let field = format!("{path}.arguments.{name}");
        out.push(QuestOccurrence {
            occurrence: format!("scenario-action:{}|{field}", action.id.0),
            source: format!("scenario-action:{}", action.id.0),
            source_label: format!("Scenario Action {}", action.name),
            field,
            quest_id,
            checks: !changes,
            changes,
            effect: if changes {
                written_value(arguments.get("value"))
            } else {
                String::new()
            },
            condition: if changes {
                String::new()
            } else {
                "Reads the quest value".into()
            },
            branch: String::new(),
        });
    }
}

fn written_value(value: Option<&SafeExpr>) -> String {
    match value {
        Some(SafeExpr::Literal {
            value: SafeLiteralValue::Int(value),
        }) => format!("Set to {value}"),
        _ => "Set to a computed value".into(),
    }
}
