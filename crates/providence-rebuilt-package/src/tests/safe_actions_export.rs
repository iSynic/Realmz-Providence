use super::*;
use crate::scenario_read::ScenarioArchiveInstruction;
use providence_core::{
    model::{
        ActionPoint, AuthoringTarget, CLASSIC_MAP_SIZE, ClassicAction, ComplexEncounter,
        EnhancedProgramTimeline, EnhancedTimelineStep, ExtraActionPoint, LevelType, MapCoordinate,
        MapLevel, MapRuntimeMetadata, NativeRecordId, SafeActionContext, SafeExpr,
        SafeLiteralValue, ScenarioApplicationContract, ScenarioApplicationHooks, ScenarioMessage,
        SimpleEncounter, StableId,
    },
    rebuilt::{compile_rebuilt_v3_manifest, project_rebuilt_v3_scenario},
    safe_script::{ContentNameIndex, parse_script_module},
};
use std::collections::BTreeMap;
use std::io::Cursor;

#[test]
fn rebuilt_enhanced_zip_archive_roundtrips_safe_actions_and_all_trigger_families() {
    let mut snap = snapshot();
    snap.authoring_target = AuthoringTarget::RebuiltEnhanced;
    snap.scenario_application = Some(ScenarioApplicationContract {
        hooks: ScenarioApplicationHooks::default(),
    });
    snap.world.maps.push(MapLevel {
        identity: StableId("land:0".into()),
        level_type: LevelType::Land,
        native_index: 0,
        name: "Thornwatch".into(),
        tiles: vec![7; CLASSIC_MAP_SIZE * CLASSIC_MAP_SIZE],
        runtime: Some(MapRuntimeMetadata {
            source: "controlled Map Stats".into(),
            source_blob: None,
            dark: false,
            uses_los: true,
            landlook: Some(2),
            base_scale: Some(1),
            tileset_id: StableId("classic.landlook.2".into()),
            base_tile: Some(4),
            random_rectangles: Vec::new(),
        }),
    });
    snap.messages.push(ScenarioMessage {
        identity: StableId("message:1".into()),
        native_id: NativeRecordId(1),
        text: "At the brass shrine.".into(),
        authored: true,
    });

    let script = r#"
@persistent var shrine_paid: bool = false
@persistent("map") var bridge_reputation: int = 0

func _check_toll(toll: int) -> bool:
    var ok = take_gold(toll)
    return ok

func shrine_toll_gate(toll: int, recipient: String) -> void:
    if not shrine_paid:
        var paid = _check_toll(toll)
        if paid:
            shrine_paid = true
            show_text("The shrine opens.")
            advance_time(15)
"#;
    let index = ContentNameIndex::from_snapshot(&snap);
    let parsed = parse_script_module(script, &index, &[], &[]).expect("parse safe script");
    snap.state_definitions = parsed.state_variables;
    for mut action in parsed.actions {
        if action.id.0 == "shrine_toll_gate" {
            action.allowed_contexts = vec![SafeActionContext::Action, SafeActionContext::Encounter];
        }
        snap.scenario_actions.push(action);
    }

    snap.world.action_points.push(ActionPoint {
        identity: StableId("action-point:land:0:1".into()),
        level_type: LevelType::Land,
        level_index: 0,
        record_index: 1,
        classic_door_id: 0,
        coordinate: Some(MapCoordinate { x: 2, y: 3 }),
        post_action_level: 0,
        post_action_x: 2,
        post_action_y: 3,
        chance_percent: 100,
        actions: vec![ClassicAction {
            slot: 0,
            raw_opcode: 1,
            target_native_id: 1,
        }],
    });
    snap.extra_action_points.push(ExtraActionPoint {
        identity: StableId("extra-action-point:1".into()),
        native_id: NativeRecordId(1),
        classic_door_id: 0,
        post_action_level: 0,
        post_action_x: 0,
        post_action_y: 0,
        chance_percent: 100,
        actions: Vec::new(),
    });
    snap.simple_encounters.push(SimpleEncounter {
        identity: StableId("simple-encounter:1".into()),
        native_id: NativeRecordId(1),
        actions: Vec::new(),
        choice_results: [1, 0, 0, 0],
        can_back_out: true,
        max_times: 1,
        caste_success: 0,
        prompt_message_native_id: 1,
        texts: ["Enter".into(), String::new(), String::new(), String::new()],
        authored: true,
    });
    snap.complex_encounters.push(ComplexEncounter {
        identity: StableId("complex-encounter:1".into()),
        native_id: NativeRecordId(1),
        actions: Vec::new(),
        action_result: 2,
        word_result: 0,
        groups: [0; 8],
        spell_ids: [0; 10],
        spell_results: [0; 10],
        item_ids: [0; 5],
        item_results: [0; 5],
        can_back_out: true,
        thief: false,
        max_times: 1,
        caste_success: 0,
        thief_success: 0,
        thief_fail: 0,
        prompt_message_native_id: 1,
        texts: std::array::from_fn(|i| {
            if i == 0 {
                "Speak".into()
            } else {
                String::new()
            }
        }),
        authored: true,
    });

    let call = || EnhancedTimelineStep::CallScenarioAction {
        action_id: StableId("shrine_toll_gate".into()),
        arguments: BTreeMap::from([
            (
                "toll".into(),
                SafeExpr::Literal {
                    value: SafeLiteralValue::Int(50),
                },
            ),
            (
                "recipient".into(),
                SafeExpr::Literal {
                    value: SafeLiteralValue::String("lead".into()),
                },
            ),
        ]),
        result: None,
    };
    let mut ten_steps: Vec<EnhancedTimelineStep> = (0..8u8)
        .map(|slot| EnhancedTimelineStep::Classic {
            action: ClassicAction {
                slot,
                raw_opcode: 1,
                target_native_id: 1,
            },
        })
        .collect();
    ten_steps.push(call());
    ten_steps.push(EnhancedTimelineStep::Classic {
        action: ClassicAction {
            slot: 9,
            raw_opcode: 24,
            target_native_id: 0,
        },
    });
    snap.enhanced_timelines = vec![
        EnhancedProgramTimeline {
            owner_id: StableId("action-point:land:0:1".into()),
            steps: ten_steps,
        },
        EnhancedProgramTimeline {
            owner_id: StableId("extra-action-point:1".into()),
            steps: vec![call()],
        },
        EnhancedProgramTimeline {
            owner_id: StableId("simple-encounter:1:result:0".into()),
            steps: vec![call()],
        },
        EnhancedProgramTimeline {
            owner_id: StableId("complex-encounter:1:result:1".into()),
            steps: vec![call()],
        },
    ];

    let scenario_doc = project_rebuilt_v3_scenario(&snap).expect("project scenario document");
    assert!(scenario_doc.has_safe_actions());
    let scenario_value = serde_json::to_value(&scenario_doc).expect("scenario JSON value");
    let scenario_bytes = serde_json::to_vec(&scenario_value).expect("canonical scenario JSON");

    let mut documents = reimportable_documents();
    documents
        .iter_mut()
        .find(|(path, _)| path == "scenario.json")
        .unwrap()
        .1 = scenario_bytes;
    let file_inputs = borrowed_files(&documents);
    let manifest = compile_rebuilt_v3_manifest(
        &snap,
        &compiler(),
        &[
            "realmz.scenario.safe-actions-v1".into(),
            "realmz.world.topology-v2".into(),
        ],
        &file_inputs,
    )
    .expect("manifest with safe-actions-v1");

    let archive_bytes = write_rebuilt_v3_archive(Cursor::new(Vec::new()), &manifest, &file_inputs)
        .expect("write .realmz2 archive")
        .into_inner();

    // Strict archive inspection validates canonical JSON, hashes, capabilities,
    // `deny_unknown_fields` on every SafeScenarioAction & SafeArchiveInstruction, and >8-step timelines!
    let inspected =
        inspect_rebuilt_v3_archive(Cursor::new(archive_bytes)).expect("inspect .realmz2 archive");

    assert!(
        inspected
            .manifest
            .capabilities
            .contains(&"realmz.scenario.safe-actions-v1".to_string())
    );
    assert_eq!(inspected.scenario.scenario_actions.len(), 2);
    assert_eq!(inspected.scenario.state_definitions.len(), 2);
    for (program_id, expected_len) in [
        ("trigger:Data DD:0:1", 10usize),
        ("xap:1", 1usize),
        ("simple:1:result:0", 1usize),
        ("complex:1:result:1", 1usize),
    ] {
        let program = inspected
            .scenario
            .programs
            .iter()
            .find(|p| p.id.0 == program_id)
            .unwrap_or_else(|| panic!("missing inspected program {program_id}"));
        assert_eq!(program.instructions.len(), expected_len, "{program_id}");
        assert!(program.instructions.iter().any(|instr| matches!(
            instr,
            ScenarioArchiveInstruction::CallScenarioAction { action_id, .. }
                if action_id.0 == "scenario.archive-fixture.shrine_toll_gate"
        )));
    }
}
