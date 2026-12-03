use super::*;
use crate::compiler::compile_classic_slice;
use crate::model::{
    ActionPoint, AuthoringTarget, BattleRecord, ClassicAction, ComplexEncounter,
    EnhancedProgramTimeline, EnhancedTimelineStep, ExtraActionPoint, LevelType, MapCoordinate,
    NativeRecordId, SafeActionContext, SafeExpr, SafeLiteralValue, ScenarioMessage,
    SimpleEncounter, StableId,
};
use crate::rebuilt::RebuiltV3ProgramInstruction;
use crate::safe_script::{ContentNameIndex, parse_script_module};
use std::collections::BTreeMap;

fn rebuilt_enhanced_all_families_fixture() -> ProjectSnapshot {
    let mut snapshot = snapshot();
    snapshot.authoring_target = AuthoringTarget::RebuiltEnhanced;
    snapshot.terrain_catalog = (0..=200i16)
        .map(|tile| (Some(2), tile))
        .chain((200..=400i16).map(|tile| (Some(-1), tile)))
        .map(|(landlook, tile)| crate::model::TerrainProfile {
            source: "controlled Map Stats".into(),
            source_blob: None,
            tile,
            landlook,
            movement_sound_id: Some(12),
            movement_cost: 2,
            solid_type: 0,
            walkable: true,
            shore: false,
            boat_requirement: 0,
            path: false,
            blocks_los: false,
            fly_float: false,
            forest_type: 0,
            combat_build: [[tile; 3]; 3],
        })
        .collect();
    snapshot.messages.push(ScenarioMessage {
        identity: StableId("message:1".into()),
        native_id: NativeRecordId(1),
        text: "Welcome to the shrine.".into(),
        authored: true,
    });
    snapshot.battles.push(BattleRecord {
        identity: StableId("battle:12".into()),
        native_id: NativeRecordId(12),
        grid: vec![0; 169],
        distance: 0,
        message_before: -1,
        message_after: -1,
        battle_macro: -1,
        authored: true,
    });

    let script = r#"
@persistent var shrine_paid: bool = false
@persistent("map") var bridge_reputation: int = 0
@persistent("party") var guard_alert: bool = false

func _check_toll(toll: int) -> bool:
    var ok = take_gold(toll)
    return ok

func shrine_toll_gate(toll: int, recipient: String) -> void:
    if not shrine_paid:
        var paid = _check_toll(toll)
        if paid:
            shrine_paid = true
            show_text("The wards fade and the shrine opens.")
            advance_time(15)
        else:
            start_battle(Battle(12))

func action_only_gate() -> void:
    show_text("Action-only gate.")
"#;
    let index = ContentNameIndex::from_snapshot(&snapshot);
    let parsed = parse_script_module(script, &index, &[], &[]).expect("parse safe actions fixture");
    snapshot.state_definitions = parsed.state_variables;
    for mut action in parsed.actions {
        if action.id.0 == "shrine_toll_gate" {
            action.allowed_contexts = vec![SafeActionContext::Action, SafeActionContext::Encounter];
        } else if action.id.0 == "action_only_gate" {
            action.allowed_contexts = vec![SafeActionContext::Action];
        }
        snapshot.scenario_actions.push(action);
    }

    // 1. Placed Action Point with 10-step enhanced timeline (Classic 1..8 + CallScenarioAction + Classic 10)
    snapshot.world.action_points.push(ActionPoint {
        identity: StableId("action-point:land:0:1".into()),
        level_type: LevelType::Land,
        level_index: 0,
        record_index: 1,
        classic_door_id: 0,
        coordinate: Some(MapCoordinate { x: 4, y: 5 }),
        post_action_level: 0,
        post_action_x: 4,
        post_action_y: 5,
        chance_percent: 100,
        actions: vec![ClassicAction {
            slot: 0,
            raw_opcode: 1,
            target_native_id: 1,
        }],
    });
    // 2. Enhanced-only placed Action Point (empty Classic actions, populated solely by Enhanced timeline)
    snapshot.world.action_points.push(ActionPoint {
        identity: StableId("action-point:land:0:2".into()),
        level_type: LevelType::Land,
        level_index: 0,
        record_index: 2,
        classic_door_id: 0,
        coordinate: Some(MapCoordinate { x: 6, y: 7 }),
        post_action_level: 0,
        post_action_x: 6,
        post_action_y: 7,
        chance_percent: 100,
        actions: Vec::new(),
    });
    // 3. Extra Action Point
    snapshot.extra_action_points.push(ExtraActionPoint {
        identity: StableId("extra-action-point:1".into()),
        native_id: NativeRecordId(1),
        classic_door_id: 0,
        post_action_level: 0,
        post_action_x: 0,
        post_action_y: 0,
        chance_percent: 100,
        actions: vec![ClassicAction {
            slot: 0,
            raw_opcode: 1,
            target_native_id: 1,
        }],
    });
    // 4. Simple Encounter
    snapshot.simple_encounters.push(SimpleEncounter {
        identity: StableId("simple-encounter:1".into()),
        native_id: NativeRecordId(1),
        actions: vec![ClassicAction {
            slot: 0,
            raw_opcode: 1,
            target_native_id: 1,
        }],
        choice_results: [1, 0, 0, 0],
        can_back_out: true,
        max_times: 1,
        caste_success: 0,
        prompt_message_native_id: 1,
        texts: [
            "Approach".into(),
            String::new(),
            String::new(),
            String::new(),
        ],
        authored: true,
    });
    // 5. Complex Encounter
    snapshot.complex_encounters.push(ComplexEncounter {
        identity: StableId("complex-encounter:1".into()),
        native_id: NativeRecordId(1),
        actions: vec![ClassicAction {
            slot: 16,
            raw_opcode: 1,
            target_native_id: 1,
        }],
        action_result: 3,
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
                "Knock".into()
            } else {
                String::new()
            }
        }),
        authored: true,
    });

    let call_step = || EnhancedTimelineStep::CallScenarioAction {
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

    let mut ten_steps: Vec<EnhancedTimelineStep> = vec![
        EnhancedTimelineStep::Classic {
            action: ClassicAction {
                slot: 0,
                raw_opcode: 39,
                target_native_id: 1,
            },
        },
        EnhancedTimelineStep::Classic {
            action: ClassicAction {
                slot: 1,
                raw_opcode: 4,
                target_native_id: 1,
            },
        },
        EnhancedTimelineStep::Classic {
            action: ClassicAction {
                slot: 2,
                raw_opcode: 5,
                target_native_id: 1,
            },
        },
    ];
    for slot in 3..8u8 {
        ten_steps.push(EnhancedTimelineStep::Classic {
            action: ClassicAction {
                slot,
                raw_opcode: 1,
                target_native_id: 1,
            },
        });
    }
    ten_steps.push(call_step());
    ten_steps.push(EnhancedTimelineStep::Classic {
        action: ClassicAction {
            slot: 9,
            raw_opcode: 24,
            target_native_id: 0,
        },
    });

    snapshot.enhanced_timelines = vec![
        EnhancedProgramTimeline {
            owner_id: StableId("action-point:land:0:1".into()),
            steps: ten_steps,
        },
        EnhancedProgramTimeline {
            owner_id: StableId("action-point:land:0:2".into()),
            steps: vec![call_step()],
        },
        EnhancedProgramTimeline {
            owner_id: StableId("extra-action-point:1".into()),
            steps: vec![call_step()],
        },
        EnhancedProgramTimeline {
            owner_id: StableId("simple-encounter:1:result:0".into()),
            steps: vec![call_step()],
        },
        EnhancedProgramTimeline {
            owner_id: StableId("complex-encounter:1:result:2".into()),
            steps: vec![call_step()],
        },
    ];
    snapshot
}

#[test]
fn rebuilt_enhanced_compiles_all_four_trigger_families_and_blocks_classic_export() {
    let mut snapshot = rebuilt_enhanced_all_families_fixture();
    let media_path = add_media(&mut snapshot);
    let inputs = [RebuiltV3FileInput {
        path: &media_path,
        bytes: MEDIA,
    }];

    // Classic folder export must refuse RebuiltEnhanced projects cleanly.
    let classic_err = compile_classic_slice(
        &snapshot,
        crate::compiler::ClassicCompatibilitySources::default(),
    )
    .expect_err("Classic export must block");
    assert!(
        classic_err
            .to_string()
            .contains("classic.target.rebuilt-enhanced-only"),
        "unexpected error: {classic_err}"
    );

    // Rebuilt compilation emits all 4 families, >8 steps, state defs, battle atlas, and safe-actions capability.
    let mut application = application_media_for(&snapshot);
    for asset in &mut application.assets {
        if asset
            .descriptor
            .classic_resource
            .as_ref()
            .is_some_and(|res| res.resource_type == "PICT" && res.resource_id == 302)
        {
            asset.descriptor.kind = "tileset".into();
            asset.descriptor.width = Some(640);
            asset.descriptor.height = Some(640);
            asset.descriptor.tile_width = Some(32);
            asset.descriptor.tile_height = Some(32);
            asset.descriptor.columns = Some(20);
            asset.descriptor.rows = Some(20);
        }
    }
    let artifact = compile_rebuilt_document_set_with_application(
        &snapshot,
        &application,
        &compiler(),
        &inputs,
    )
    .expect("compile RebuiltEnhanced document set");
    assert!(
        artifact
            .manifest
            .manifest
            .capabilities
            .contains(&"realmz.scenario.safe-actions-v1".to_string())
    );
    assert!(
        artifact
            .manifest
            .manifest
            .capabilities
            .contains(&"realmz.presentation.battle-atlas-v1".to_string())
    );

    let scenario: serde_json::Value =
        serde_json::from_slice(&artifact.scenario_json).expect("scenario JSON");
    assert_eq!(scenario["scenarioActions"].as_array().unwrap().len(), 3);
    assert_eq!(scenario["stateDefinitions"].as_array().unwrap().len(), 3);

    let programs = scenario["programs"].as_array().unwrap();
    let find_program = |id: &str| {
        programs
            .iter()
            .find(|p| p["id"].as_str() == Some(id))
            .unwrap_or_else(|| panic!("missing compiled program {id}"))
    };

    let ap1 = find_program("trigger:Data DD:0:1");
    assert_eq!(ap1["instructions"].as_array().unwrap().len(), 10);
    assert_eq!(ap1["instructions"][8]["kind"], "callScenarioAction");
    assert_eq!(
        ap1["instructions"][8]["actionId"],
        "scenario.content-fixture.shrine_toll_gate"
    );

    let ap2 = find_program("trigger:Data DD:0:2");
    assert_eq!(ap2["instructions"].as_array().unwrap().len(), 1);
    assert_eq!(ap2["instructions"][0]["kind"], "callScenarioAction");

    let xap1 = find_program("xap:1");
    assert_eq!(xap1["instructions"].as_array().unwrap().len(), 1);
    assert_eq!(xap1["instructions"][0]["kind"], "callScenarioAction");

    let simple0 = find_program("simple:1:result:0");
    assert_eq!(simple0["instructions"].as_array().unwrap().len(), 1);
    assert_eq!(simple0["instructions"][0]["kind"], "callScenarioAction");

    let complex2 = find_program("complex:1:result:2");
    assert_eq!(complex2["instructions"].as_array().unwrap().len(), 1);
    assert_eq!(complex2["instructions"][0]["kind"], "callScenarioAction");

    // Verify battle 12 referenced inside shrine_toll_gate is picked up by reachability.
    let reach = crate::rebuilt::derive_rebuilt_v3_reachability(&snapshot).expect("reachability");
    assert!(
        reach.reachable_battle_ids.contains(&12),
        "battle 12 launched by Safe Scenario Action must be reachable"
    );
}

#[test]
fn rebuilt_enhanced_rejects_private_wrong_context_and_ambiguous_timeline_targets() {
    // 1. Direct call to private helper from trigger timeline fails.
    let mut private_call = rebuilt_enhanced_all_families_fixture();
    private_call.enhanced_timelines[0].steps = vec![EnhancedTimelineStep::CallScenarioAction {
        action_id: StableId("_check_toll".into()),
        arguments: BTreeMap::from([(
            "toll".into(),
            SafeExpr::Literal {
                value: SafeLiteralValue::Int(10),
            },
        )]),
        result: None,
    }];
    let err = compile_rebuilt_document_set(&private_call, &compiler(), &[])
        .expect_err("private helper direct call must fail");
    assert!(err.to_string().contains("private helper"), "{err}");

    // 2. Action-only Scenario Action called from Simple Encounter result fails.
    let mut wrong_context = rebuilt_enhanced_all_families_fixture();
    wrong_context.enhanced_timelines[3].steps = vec![EnhancedTimelineStep::CallScenarioAction {
        action_id: StableId("action_only_gate".into()),
        arguments: BTreeMap::new(),
        result: None,
    }];
    let err = compile_rebuilt_document_set(&wrong_context, &compiler(), &[])
        .expect_err("wrong context call must fail");
    assert!(
        err.to_string().contains("not allowed in encounter"),
        "{err}"
    );

    // 3. Ambiguous bare numeric owner_id fails instead of colliding across encounters.
    let mut bare_owner = rebuilt_enhanced_all_families_fixture();
    bare_owner.enhanced_timelines[3].owner_id = StableId("1".into());
    let err = compile_rebuilt_document_set(&bare_owner, &compiler(), &[])
        .expect_err("bare numeric owner ID must fail");
    assert!(
        err.to_string().contains("does not identify a valid"),
        "{err}"
    );

    // Silence unused import warning for typed verification check.
    let _ = RebuiltV3ProgramInstruction::Classic;
}
