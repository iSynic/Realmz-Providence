use super::*;
use crate::references::TargetKind;
use crate::session::reference_targets::reference_target_identity;
use serde_json::json;

fn scenario_action_quest_snapshot() -> ProjectSnapshot {
    let mut snapshot = ProjectSnapshot::new_authored(StableId("barrow-quests".into()));
    let quest = |id: u8| json!({"kind": "content-ref", "reference": {"kind": "quest", "target": format!("quest:{id}")}});
    snapshot.scenario_actions.push(
        serde_json::from_value(json!({
            "id": "barrow_gate",
            "name": "Barrow Gate",
            "body": [
                {"kind": "operation", "operation": "quest_value", "arguments": {"questId": quest(5)}, "result": "stage"},
                {"kind": "if",
                 "condition": {"kind": "binary", "operator": "lt",
                    "left": {"kind": "variable", "scope": "local", "name": "stage"},
                    "right": {"kind": "literal", "value": {"kind": "int", "value": 1}}},
                 "then_body": [
                    {"kind": "operation", "operation": "set_quest",
                     "arguments": {"questId": quest(5), "value": {"kind": "literal", "value": {"kind": "int", "value": 1}}}}
                 ],
                 "else_body": [
                    {"kind": "operation", "operation": "set_quest",
                     "arguments": {"questId": quest(9), "value": {"kind": "variable", "scope": "local", "name": "stage"}}}
                 ]}
            ]
        }))
        .expect("scenario action"),
    );
    snapshot
}

#[test]
fn scenario_action_quest_reads_and_writes_are_derived_quest_uses() {
    let snapshot = scenario_action_quest_snapshot();
    let before = snapshot.clone();
    let session = EditorSession::new(snapshot);

    let uses: Vec<_> = session
        .references()
        .into_iter()
        .filter(|reference| reference.target_kind == TargetKind::QuestFlag)
        .collect();
    let targets: Vec<_> = uses
        .iter()
        .map(|reference| (reference.target_id.as_str(), reference.field.0.as_str()))
        .collect();
    assert_eq!(
        targets,
        [
            ("5", "body[0].arguments.questId"),
            ("9", "body[1].else[0].arguments.questId"),
            ("5", "body[1].then[0].arguments.questId"),
        ]
    );
    assert!(
        uses.iter()
            .all(|reference| reference.source.0 == "scenario-action:barrow_gate")
    );
    assert_eq!(reference_target_identity(&uses[0]).0, "quest:5");

    let flow: Vec<_> = session
        .discovery()
        .quests
        .iter()
        .map(|row| {
            (
                row.quest_id,
                row.checks,
                row.changes,
                row.effect.as_str(),
                row.source_label.as_str(),
            )
        })
        .collect();
    assert_eq!(
        flow,
        [
            (5, true, false, "", "Scenario Action Barrow Gate"),
            (5, false, true, "Set to 1", "Scenario Action Barrow Gate"),
            (
                9,
                false,
                true,
                "Set to a computed value",
                "Scenario Action Barrow Gate"
            ),
        ]
    );
    assert_eq!(session.snapshot(), &before);
}
