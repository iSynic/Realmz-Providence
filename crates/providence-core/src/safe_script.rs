//! GDScript-style Safe Scenario Action compiler, formatter, typechecker, and
//! `realmz.safe-bytecode.v1` lowerer.

pub mod content_refs;
pub mod formatter;
pub mod host_catalog;
pub mod lexer;
pub mod lower;
pub mod parser;
pub mod references;
pub mod typecheck;

pub use content_refs::{ContentNameIndex, ContentRefResolution, slugify_identifier};
pub use formatter::{format_expr, format_script_module, format_single_action};
pub use host_catalog::{
    COMPANION_CAPABILITIES, HOST_OPERATIONS, HostEngineSupport, HostOperation,
    HostOperationDescriptor, HostOperationGroup, HostParam, HostParamDescriptor, HostParamKind,
    PHASE2_EXPLORATION_CAPABILITIES, PHASE3_ACTOR_CAPABILITIES, STATUS_EFFECT_CAPABILITIES,
    YIELDING_CAPABILITIES, find_host_operation, find_host_operation_by_capability,
    host_catalog_descriptors,
};
pub use lower::{
    RebuiltSafeExpression, RebuiltSafeInstruction, RebuiltSafeProgram, RebuiltScenarioAction,
    RebuiltScenarioActionParameter, SafeLowerError, lower_safe_expr, lower_scenario_action,
    qualified_action_id,
};
pub use parser::{ParsedScriptModule, ScriptDiagnostic, parse_script_module};
pub use references::{collect_safe_action_battle_ids, derive_safe_action_references};
pub use typecheck::{
    CheckedActionInfo, compute_yielding_scenario_action_chains, compute_yielding_scenario_actions,
    validate_all_scenario_actions,
};

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::{
        BattleRecord, NativeRecordId, ProjectSnapshot, SafeActionVisibility, SafeStateScope,
        ScenarioMessage, StableId, TreasureRecord,
    };

    fn fixture_snapshot() -> ProjectSnapshot {
        let mut snapshot = ProjectSnapshot::new_authored(StableId("chapel-test".into()));
        snapshot.battles.push(BattleRecord {
            identity: StableId("battle:12".into()),
            native_id: NativeRecordId(12),
            grid: vec![0; 100],
            distance: 0,
            message_before: -1,
            message_after: -1,
            battle_macro: -1,
            authored: true,
        });
        snapshot.treasures.push(TreasureRecord {
            identity: StableId("treasure:4".into()),
            native_id: NativeRecordId(4),
            item_ids: vec![0; 20],
            experience: 100,
            gold: 50,
            gems: 0,
            jewelry: 0,
            authored: true,
        });
        snapshot.messages.push(ScenarioMessage {
            identity: StableId("message:1".into()),
            native_id: NativeRecordId(1),
            text: "Hello".into(),
            authored: true,
        });
        snapshot
    }

    #[test]
    fn gdscript_source_parses_formats_roundtrips_and_lowers_to_safe_bytecode() {
        let source = r#"@persistent var met_abbess: bool = false
@persistent("map") var bell_rung: int = 0

func chapel_door(bonus: int) -> void:
    # Check whether the party met the abbess
    if not met_abbess:
        show_text("The door is barred from within.")
        match choose("What do you do?", ["Knock", "Force it", "Leave"]):
            "Knock":
                _abbess_greets()
            "Force it":
                var paid: bool = take_gold(10)
                if paid:
                    bell_rung += 1
                    start_battle(Battle(12))
                _abbess_greets()
            "Leave":
                return

func _abbess_greets() -> void:
    met_abbess = true
    grant_treasure(Treasure(4))
"#;
        let mut snapshot = fixture_snapshot();
        let index = ContentNameIndex::from_snapshot(&snapshot);
        let parsed = parse_script_module(source, &index, &[], &[]).expect("parse succeeds");
        assert_eq!(parsed.state_variables.len(), 2);
        assert_eq!(parsed.state_variables[1].scope, SafeStateScope::Map);
        assert_eq!(parsed.actions.len(), 2);
        assert_eq!(parsed.actions[0].visibility, SafeActionVisibility::Public);
        assert_eq!(parsed.actions[1].visibility, SafeActionVisibility::Private);

        snapshot.state_definitions = parsed.state_variables.clone();
        snapshot.scenario_actions = parsed.actions.clone();
        let checked = validate_all_scenario_actions(&snapshot).expect("typecheck passes");
        let door_info = checked.get(&StableId("chapel_door".into())).unwrap();
        assert!(
            door_info
                .required_capabilities
                .contains(&"core.presentation.choice".to_string())
        );
        assert!(
            door_info
                .required_capabilities
                .contains(&"core.combat.start".to_string())
        );
        assert!(
            door_info
                .called_actions
                .contains(&StableId("_abbess_greets".into()))
        );

        let formatted = format_script_module(&parsed.state_variables, &parsed.actions, &index);
        let reparsed = parse_script_module(&formatted, &index, &[], &[]).expect("reparse succeeds");
        assert_eq!(parsed.state_variables, reparsed.state_variables);
        assert_eq!(parsed.actions, reparsed.actions);

        let lowered = lower_scenario_action(&snapshot.project_id, &parsed.actions[0], &index)
            .expect("lowering succeeds");
        assert_eq!(lowered.id.0, "scenario.chapel-test.chapel_door");
        assert_eq!(lowered.program.format, "realmz.safe-bytecode.v1");
        assert!(lowered.program.instructions.len() < 4096);
    }

    #[test]
    fn teach_spell_types_a_spell_reference_and_requires_its_capability() {
        let source = "func totem_lesson() -> void:
    var learned: bool = teach_spell(\"lead\", Spell({spell}))
    if learned:
        show_text(\"A new shape wakes.\")
";
        let mut snapshot = fixture_snapshot();
        snapshot.scenario_spells = crate::codecs::decode_scenario_spells(&[0; 9016], None).spells;
        let spell = snapshot.scenario_spells[0].definition.classic_id;
        let source = source.replace("{spell}", &spell.to_string());
        let source = source.as_str();
        let index = ContentNameIndex::from_snapshot(&snapshot);
        let parsed = parse_script_module(source, &index, &[], &[]).expect("parse succeeds");
        snapshot.scenario_actions = parsed.actions.clone();
        let checked = validate_all_scenario_actions(&snapshot).expect("typecheck passes");
        let info = checked.get(&StableId("totem_lesson".into())).unwrap();
        assert!(
            info.required_capabilities
                .contains(&"core.actor.teach-spell".to_string())
        );
        assert!(PHASE3_ACTOR_CAPABILITIES.contains(&"core.actor.teach-spell"));

        let wrong_kind = "func bad() -> void:
    teach_spell(\"lead\", Battle(12))
";
        let rejected = parse_script_module(wrong_kind, &index, &[], &[])
            .ok()
            .map(|module| {
                let mut wrong = fixture_snapshot();
                wrong.scenario_actions = module.actions;
                validate_all_scenario_actions(&wrong).is_err()
            })
            .unwrap_or(true);
        assert!(
            rejected,
            "an Item reference must not satisfy a Spell parameter"
        );
    }

    #[test]
    fn missing_match_choose_arm_is_a_compile_error() {
        let source = r#"func broken_choice() -> void:
    match choose("Pick one", ["A", "B"]):
        "A":
            show_text("Picked A")
"#;
        let snapshot = fixture_snapshot();
        let index = ContentNameIndex::from_snapshot(&snapshot);
        let errors =
            parse_script_module(source, &index, &[], &[]).expect_err("must reject missing arm");
        assert!(
            errors
                .iter()
                .any(|e| e.message.contains("Missing match choose arm"))
        );
    }

    #[test]
    fn for_each_lowering_matches_rebuilt_paired_loop_invariant() {
        let source = r#"func loop_test(items: Array[String]) -> void:
    for entry in items:
        show_text(entry)
"#;
        let snapshot = fixture_snapshot();
        let index = ContentNameIndex::from_snapshot(&snapshot);
        let parsed = parse_script_module(source, &index, &[], &[]).expect("parse succeeds");
        let lowered = lower_scenario_action(&snapshot.project_id, &parsed.actions[0], &index)
            .expect("lower succeeds");
        match (
            &lowered.program.instructions[0],
            &lowered.program.instructions[2],
        ) {
            (
                RebuiltSafeInstruction::BeginForEach { end_target, .. },
                RebuiltSafeInstruction::NextForEach { begin_target },
            ) => {
                assert_eq!(*end_target, 3);
                assert_eq!(*begin_target, 0);
            }
            other => panic!("unexpected loop lowering: {other:?}"),
        }
    }

    #[test]
    fn rebuilt_enhanced_session_projection_references_and_classic_gate_work_end_to_end() {
        use crate::compatibility::{CompatibilityStatus, classify_classic_slice};
        use crate::model::{
            AuthoringTarget, EnhancedProgramTimeline, EnhancedTimelineStep, ExtraActionPoint,
            SafeExpr, SafeLiteralValue, ScenarioApplicationContract,
        };
        use crate::rebuilt::{package_capabilities, project_rebuilt_v3_scenario};
        use crate::references::TargetKind;
        use crate::session::{EditorCommand, EditorSession, ExpectedRevisionCommand, Revision};
        use std::collections::BTreeMap;

        let mut base = fixture_snapshot();
        base.scenario_application = Some(ScenarioApplicationContract::default());
        base.extra_action_points.push(ExtraActionPoint {
            identity: StableId("extra-action-point:1".into()),
            native_id: NativeRecordId(1),
            classic_door_id: 1,
            post_action_level: 0,
            post_action_x: 0,
            post_action_y: 0,
            chance_percent: 100,
            actions: Vec::new(),
        });

        let mut session = EditorSession::new(base);
        // Classic Compatible rejects Safe Action authoring before switching mode.
        let index = ContentNameIndex::from_snapshot(session.snapshot());
        let source = r#"@persistent var met_abbess: bool = false

func chapel_door(bonus: int) -> void:
    if not met_abbess:
        met_abbess = true
        start_battle(Battle(12))
        grant_treasure(Treasure(4))
"#;
        let parsed = parse_script_module(source, &index, &[], &[]).expect("parse succeeds");
        assert!(
            session
                .execute(ExpectedRevisionCommand {
                    expected_revision: Revision(0),
                    command: EditorCommand::UpsertScenarioAction {
                        action: Box::new(parsed.actions[0].clone()),
                        create: false,
                    },
                })
                .is_err()
        );

        let rev = session
            .execute(ExpectedRevisionCommand {
                expected_revision: Revision(0),
                command: EditorCommand::SetAuthoringTarget {
                    target: AuthoringTarget::RebuiltEnhanced,
                },
            })
            .expect("switch to Rebuilt Enhanced")
            .revision;
        let rev = session
            .execute(ExpectedRevisionCommand {
                expected_revision: rev,
                command: EditorCommand::UpsertStateVariable {
                    variable: parsed.state_variables[0].clone(),
                },
            })
            .expect("upsert state var")
            .revision;
        let rev = session
            .execute(ExpectedRevisionCommand {
                expected_revision: rev,
                command: EditorCommand::UpsertScenarioAction {
                    action: Box::new(parsed.actions[0].clone()),
                    create: false,
                },
            })
            .expect("upsert scenario action")
            .revision;
        let mut call_args = BTreeMap::new();
        call_args.insert(
            "bonus".into(),
            SafeExpr::Literal {
                value: SafeLiteralValue::Int(2),
            },
        );
        let rev = session
            .execute(ExpectedRevisionCommand {
                expected_revision: rev,
                command: EditorCommand::UpsertEnhancedTimeline {
                    timeline: Box::new(EnhancedProgramTimeline {
                        owner_id: StableId("xap:1".into()),
                        steps: vec![EnhancedTimelineStep::CallScenarioAction {
                            action_id: StableId("chapel_door".into()),
                            arguments: call_args,
                            result: None,
                        }],
                    }),
                },
            })
            .expect("upsert enhanced timeline")
            .revision;

        // Switching back to Classic Compatible is blocked while Safe Actions exist.
        assert!(
            session
                .execute(ExpectedRevisionCommand {
                    expected_revision: rev,
                    command: EditorCommand::SetAuthoringTarget {
                        target: AuthoringTarget::ClassicCompatible,
                    },
                })
                .is_err()
        );

        // Classic readiness reports Rebuilt Enhanced blocker.
        let classic_compat = classify_classic_slice(session.snapshot());
        assert_eq!(classic_compat.status, CompatibilityStatus::Blocked);
        assert!(
            classic_compat
                .blockers
                .iter()
                .any(|b| b.code == "classic.target.rebuilt-enhanced-only")
        );

        // Derived references include Battle(12), Treasure(4), and ScenarioProgram call.
        let refs = session.references();
        assert!(
            refs.iter()
                .any(|r| r.target_kind == TargetKind::Battle && r.target_id == "12")
        );
        assert!(
            refs.iter()
                .any(|r| r.target_kind == TargetKind::Treasure && r.target_id == "4")
        );
        assert!(
            refs.iter()
                .any(|r| r.target_kind == TargetKind::ScenarioProgram
                    && r.target_id == "scenario-action:chapel_door")
        );

        // Rebuilt scenario projection emits Safe bytecode, state definitions, CallScenarioAction, and capability.
        let scenario_doc =
            project_rebuilt_v3_scenario(session.snapshot()).expect("scenario projects");
        assert!(scenario_doc.has_safe_actions());
        assert_eq!(scenario_doc.scenario_actions.len(), 1);
        assert_eq!(scenario_doc.state_definitions.len(), 1);
        assert!(
            package_capabilities(session.snapshot())
                .contains(&"realmz.scenario.safe-actions-v1".to_string())
        );

        let json_value = serde_json::to_value(&scenario_doc).expect("serializes to JSON");
        let xap_prog = json_value["programs"]
            .as_array()
            .unwrap()
            .iter()
            .find(|p| p["id"] == "xap:1")
            .expect("xap:1 program present");
        assert_eq!(xap_prog["instructions"][0]["kind"], "callScenarioAction");
        assert_eq!(
            xap_prog["instructions"][0]["actionId"],
            "scenario.chapel-test.chapel_door"
        );
    }

    #[test]
    fn phase3_status_effects_forms_record_hooks_and_static_yield_safety_work_end_to_end() {
        use crate::model::{
            AuthoringTarget, RecordHookOwnerKind, StatusEffectAttackOverride,
            StatusEffectDurationUnit, StatusEffectFormOverlay, StatusEffectKind,
            StatusEffectModifierOp, StatusEffectRecord, StatusEffectStackMode,
            StatusEffectStatModifier,
        };
        use crate::rebuilt::{
            attach_rebuilt_v8_script_hooks, detect_phase3_usage_from_snapshot,
            package_capabilities, project_rebuilt_v8_status_effects,
        };
        use crate::references::TargetKind;
        use crate::session::{EditorCommand, EditorSession, ExpectedRevisionCommand, Revision};
        use std::collections::BTreeMap;

        let mut base = fixture_snapshot();
        base.authoring_target = AuthoringTarget::RebuiltEnhanced;
        let mut session = EditorSession::new(base);

        // 1. Author Dire Bear Form + Composable Madness StatusEffects
        let bear_form = StatusEffectRecord {
            id: StableId("dire_bear_form".into()),
            name: "Dire Bear Form".into(),
            description: "Transforms the caster into a massive dire bear.".into(),
            icon_resource: "cicn:9102".into(),
            kind: StatusEffectKind::Form,
            tags: vec!["magic".into(), "shapeshift".into()],
            combat_only: false,
            clear_on_death: true,
            duration_unit: StatusEffectDurationUnit::Rounds,
            default_duration: 10,
            stack_mode: StatusEffectStackMode::Refresh,
            max_stacks: 1,
            form_priority: 10,
            implies_conditions: Vec::new(),
            form_overlay: Some(StatusEffectFormOverlay {
                portrait_resource: "pict:9202".into(),
                combat_icon_resource: "cicn:9102".into(),
                monster_icon_id: None,
                suppress_equipment: true,
                locked_slots: vec!["weapon".into(), "shield".into()],
                stat_overrides: BTreeMap::from([("brawn".into(), 22), ("armor".into(), 6)]),
                save_overrides: BTreeMap::new(),
                attack_overrides: vec![StatusEffectAttackOverride {
                    name: "Bear Claw".into(),
                    attacks: 2,
                    dice_count: 2,
                    dice_sides: 6,
                    damage_bonus: 4,
                    range: 1,
                    damage_type: "physical".into(),
                }],
                granted_spells: Vec::new(),
                suppressed_spell_schools: vec![
                    "sorcerer".into(),
                    "priest".into(),
                    "enchanter".into(),
                ],
            }),
            modifiers: vec![StatusEffectStatModifier {
                stat: "maximum_movement".into(),
                op: StatusEffectModifierOp::Add,
                value: 2,
                per_stack: false,
            }],
            hooks: BTreeMap::from([("onExpire".into(), StableId("on_bear_expire".into()))]),
        };
        let madness = StatusEffectRecord {
            id: StableId("eldritch_madness".into()),
            name: "Eldritch Madness".into(),
            description: "Fear and confusion with psychic turn tick.".into(),
            icon_resource: "cicn:9103".into(),
            kind: StatusEffectKind::Debuff,
            tags: vec!["mental".into(), "curse".into()],
            combat_only: true,
            clear_on_death: true,
            duration_unit: StatusEffectDurationUnit::Rounds,
            default_duration: 5,
            stack_mode: StatusEffectStackMode::Refresh,
            max_stacks: 1,
            form_priority: 0,
            implies_conditions: vec!["runs-away".into(), "confused".into()],
            form_overlay: None,
            modifiers: Vec::new(),
            hooks: BTreeMap::from([("onTurnStart".into(), StableId("madness_tick".into()))]),
        };

        let rev = session
            .execute(ExpectedRevisionCommand {
                expected_revision: Revision(0),
                command: EditorCommand::UpsertStatusEffect {
                    effect: Box::new(bear_form),
                    create: false,
                    new_actions: Vec::new(),
                },
            })
            .expect("upsert bear form")
            .revision;
        let rev = session
            .execute(ExpectedRevisionCommand {
                expected_revision: rev,
                command: EditorCommand::UpsertStatusEffect {
                    effect: Box::new(madness),
                    create: false,
                    new_actions: Vec::new(),
                },
            })
            .expect("upsert madness")
            .revision;

        // 2. Parse, format, and round-trip Phase 3 DSL with @context, ctx.*, StatusEffect.slug, and outcomes
        let source = r#"@context("spell")
func cast_dire_bear() -> SpellCastOutcome:
    apply_effect(ctx.caster, StatusEffect.dire_bear_form, 10, 1)
    return {"skipDefaultEffect": true}

@context("rule-modifier")
func on_bear_expire() -> void:
    show_text("The dire bear shape fades.")

@context("rule-modifier")
func madness_tick() -> RuleModifier:
    damage_actor(ctx.actor, 3, "mental")
    return {"skipTurn": false}

@context("item")
func use_companion_horn() -> ItemOutcome:
    var chosen: Companion = pick_companion("Summon which ally?", "available", true)
    if chosen != "":
        summon_companion(chosen, {"x": 3, "y": 4})
    return {"consumeCharge": true, "skipDefaultEffect": true}

@context("monster-ai")
func boss_ai() -> MonsterDecision:
    var hp: int = actor_hp(ctx.actor)
    if hp < 20:
        return {"kind": "flee"}
    return {"kind": "fallback"}
"#;
        let index = ContentNameIndex::from_snapshot(session.snapshot());
        let parsed = parse_script_module(source, &index, &[], &[]).expect("Phase 3 DSL parses");
        assert_eq!(parsed.actions.len(), 5);
        let formatted = format_script_module(&parsed.state_variables, &parsed.actions, &index);
        assert!(formatted.contains("@context(\"spell\")"));
        assert!(formatted.contains("StatusEffect.dire_bear_form"));
        assert!(formatted.contains("ctx.caster"));
        let reparsed = parse_script_module(&formatted, &index, &[], &[])
            .expect("formatted Phase 3 DSL reparses");
        assert_eq!(parsed.actions, reparsed.actions);

        let mut rev = rev;
        for action in parsed.actions {
            rev = session
                .execute(ExpectedRevisionCommand {
                    expected_revision: rev,
                    command: EditorCommand::UpsertScenarioAction {
                        action: Box::new(action),
                        create: false,
                    },
                })
                .expect("upsert action")
                .revision;
        }

        // 3. Attach Spell, Item, and Monster scriptHooks
        let rev = session
            .execute(ExpectedRevisionCommand {
                expected_revision: rev,
                command: EditorCommand::SetRecordScriptHooks {
                    owner_kind: RecordHookOwnerKind::Spell,
                    owner_id: StableId("classic.spell.1101".into()),
                    hooks: BTreeMap::from([("onCast".into(), StableId("cast_dire_bear".into()))]),
                },
            })
            .expect("bind spell hook")
            .revision;
        let rev = session
            .execute(ExpectedRevisionCommand {
                expected_revision: rev,
                command: EditorCommand::SetRecordScriptHooks {
                    owner_kind: RecordHookOwnerKind::Item,
                    owner_id: StableId("classic.item.801".into()),
                    hooks: BTreeMap::from([(
                        "onUse".into(),
                        StableId("use_companion_horn".into()),
                    )]),
                },
            })
            .expect("bind item hook")
            .revision;
        let rev = session
            .execute(ExpectedRevisionCommand {
                expected_revision: rev,
                command: EditorCommand::SetRecordScriptHooks {
                    owner_kind: RecordHookOwnerKind::Monster,
                    owner_id: StableId("classic.monster.1".into()),
                    hooks: BTreeMap::from([("chooseAiAction".into(), StableId("boss_ai".into()))]),
                },
            })
            .expect("bind monster hook")
            .revision;

        // 4. Validate all actions, status effects, hooks, capabilities, and derived references
        let checked = validate_all_scenario_actions(session.snapshot()).expect("Phase 3 validates");
        assert!(checked[&StableId("use_companion_horn".into())].yields);
        assert!(!checked[&StableId("madness_tick".into())].yields);
        assert!(!checked[&StableId("cast_dire_bear".into())].yields);

        let phase3 = detect_phase3_usage_from_snapshot(session.snapshot());
        assert!(phase3.status_effects);
        assert!(phase3.rule_hooks);
        assert!(phase3.companions);
        let caps = package_capabilities(session.snapshot());
        assert!(caps.contains(&"realmz.scenario.status-effects-v1".to_string()));
        assert!(caps.contains(&"realmz.scenario.rule-hooks-v1".to_string()));
        assert!(caps.contains(&"realmz.scenario.companions-v1".to_string()));

        let projected_effects = project_rebuilt_v8_status_effects(session.snapshot())
            .expect("project v8 status effects")
            .expect("non-empty");
        assert_eq!(projected_effects.len(), 2);
        assert_eq!(
            projected_effects[0].id.0,
            "scenario.chapel-test.effect.dire_bear_form"
        );
        assert_eq!(
            projected_effects[0]
                .hooks
                .get("onExpire")
                .map(|s| s.0.as_str()),
            Some("scenario.chapel-test.on_bear_expire")
        );

        let refs = session.references();
        assert!(refs.iter().any(|r| {
            r.target_kind == TargetKind::StatusEffect
                && r.target_id == "status-effect:dire_bear_form"
        }));
        assert!(refs.iter().any(|r| {
            r.source.0 == "classic.spell.1101"
                && r.target_kind == TargetKind::ScenarioProgram
                && r.target_id == "scenario-action:cast_dire_bear"
        }));

        // 5. Verify static transitive yield-class rejection on synchronous hooks!
        let bad_helper_src = r#"@context("rule-modifier", "spell")
func _prompt_helper() -> int:
    var choice: int = pick_from_list("Illegal sync prompt", ["A", "B"])
    return choice

@context("rule-modifier")
func illegal_sync_hook() -> void:
    _prompt_helper()
"#;
        let bad_parsed = parse_script_module(bad_helper_src, &index, &[], &[]).unwrap();
        let mut rev = rev;
        for action in bad_parsed.actions {
            rev = session
                .execute(ExpectedRevisionCommand {
                    expected_revision: rev,
                    command: EditorCommand::UpsertScenarioAction {
                        action: Box::new(action),
                        create: false,
                    },
                })
                .unwrap()
                .revision;
        }
        let _rev = session
            .execute(ExpectedRevisionCommand {
                expected_revision: rev,
                command: EditorCommand::SetRecordScriptHooks {
                    owner_kind: RecordHookOwnerKind::Item,
                    owner_id: StableId("classic.item.802".into()),
                    hooks: BTreeMap::from([(
                        "onBeforeDamage".into(),
                        StableId("illegal_sync_hook".into()),
                    )]),
                },
            })
            .unwrap()
            .revision;
        let errs = validate_all_scenario_actions(session.snapshot())
            .expect_err("synchronous hook calling transitive yield must fail");
        assert!(
            errs.iter()
                .any(|e| e.message.contains("Synchronous hook 'onBeforeDamage'"))
        );

        // Verify attach_rebuilt_v8_script_hooks rejects invalid snapshot too
        let mut empty_spells = Vec::new();
        let mut empty_items = Vec::new();
        let mut empty_monsters = Vec::new();
        let mut empty_sets = Vec::new();
        assert!(
            attach_rebuilt_v8_script_hooks(
                session.snapshot(),
                &mut empty_spells,
                &mut empty_items,
                &mut empty_monsters,
                &mut empty_sets
            )
            .is_err()
        );

        // Malformed inline call in `if` condition must terminate cleanly with diagnostics.
        let malformed =
            "func broken() -> void:\n    if actor_hp(ctx.actor) < 20:\n        return\n";
        assert!(parse_script_module(malformed, &index, &[], &[]).is_err());
    }

    #[test]
    fn phase2_exploration_all_22_verbs_compile_lower_and_emit_capability() {
        use crate::model::{AuthoringTarget, LevelType, ShopRecord};
        use crate::rebuilt::{detect_phase3_usage_from_snapshot, package_capabilities};
        use crate::session::{EditorCommand, EditorSession, ExpectedRevisionCommand, Revision};

        assert_eq!(HOST_OPERATIONS.len(), 57);
        assert_eq!(PHASE2_EXPLORATION_CAPABILITIES.len(), 22);
        assert_eq!(YIELDING_CAPABILITIES.len(), 11);

        let mut session = EditorSession::new(fixture_snapshot());
        let rev = session
            .execute(ExpectedRevisionCommand {
                expected_revision: Revision(0),
                command: EditorCommand::CreateMap {
                    level_type: LevelType::Land,
                },
            })
            .expect("create land:0")
            .revision;
        let _rev = session
            .execute(ExpectedRevisionCommand {
                expected_revision: rev,
                command: EditorCommand::CreateMap {
                    level_type: LevelType::Dungeon,
                },
            })
            .expect("create dungeon:0")
            .revision;

        let mut snapshot = session.snapshot().clone();
        snapshot.authoring_target = AuthoringTarget::RebuiltEnhanced;
        snapshot.shops.push(ShopRecord {
            identity: StableId("shop:0".into()),
            native_id: NativeRecordId(0),
            item_ids: vec![800],
            quantities: vec![1],
            inflation: 0,
            authored: true,
        });
        snapshot
            .scenario_item_rules
            .push(crate::rebuilt::scenario_item_rule_fixture(0));

        let src = r#"@context("action")
func phase2_showcase() -> void:
    keep_action_point()
    say("Welcome to the Phase 2 Showcase!")
    play_sound(10, false)
    show_picture(300)
    var q: int = quest_value(Quest(5))
    set_quest(Quest(5), q + 1)
    var members: Array[Actor] = party()
    var hero: Actor = pick_character("Choose a champion:")
    var wager: int = ask_number("Choose a number (1-10):", 1, 10)
    var d20: int = roll(20)
    var passed_stat: bool = check_stat(hero, "brawn", 15)
    var passed_skill: bool = check_skill(hero, "pick_lock", 5)
    add_condition(hero, "speedy", 10)
    clear_condition(hero, "poisoned")
    var carried: bool = has_item(Item(800))
    if carried:
        take_item(Item(800))
    set_tile(45, 45, 1)
    if wager > 5 and d20 > 0 and passed_stat and passed_skill:
        open_shop(Shop(0))
        open_temple(100)
        teleport(Map("dungeon:0"), 5, 5)
    else:
        push_back()
        disable_action_point()
    for m in members:
        var label: String = actor_name(m)
        show_text(label)
"#;
        let index = ContentNameIndex::from_snapshot(&snapshot);
        let parsed =
            parse_script_module(src, &index, &[], &[]).expect("phase2 script should parse");
        assert_eq!(parsed.actions.len(), 1);
        snapshot.scenario_actions = parsed.actions;

        let checked =
            validate_all_scenario_actions(&snapshot).expect("phase2 script should validate");
        let info = checked.get(&StableId("phase2_showcase".into())).unwrap();
        for cap in PHASE2_EXPLORATION_CAPABILITIES {
            assert!(
                info.required_capabilities.iter().any(|c| c == cap),
                "expected capability {cap} in {:?}",
                info.required_capabilities
            );
        }

        let lowered =
            lower_scenario_action(&snapshot.project_id, &snapshot.scenario_actions[0], &index)
                .expect("phase2 action should lower");
        assert!(lowered.program.instructions.iter().any(|inst| matches!(
            inst,
            RebuiltSafeInstruction::Operation { capability, arguments, .. }
            if capability == "core.world.teleport"
                && arguments.get("mapId") == Some(&RebuiltSafeExpression::Literal { value: serde_json::Value::String("dungeon:0".into()) })
        )));
        assert!(lowered.program.instructions.iter().any(|inst| matches!(
            inst,
            RebuiltSafeInstruction::Operation { capability, arguments, .. }
            if capability == "core.service.open-shop"
                && arguments.get("shopId") == Some(&RebuiltSafeExpression::Literal { value: serde_json::Value::String("classic.shop.0".into()) })
        )));

        let usage = detect_phase3_usage_from_snapshot(&snapshot);
        assert!(usage.safe_exploration);
        assert!(usage.requires_schema_v8());
        let caps = package_capabilities(&snapshot);
        assert!(caps.contains(&"realmz.scenario.safe-exploration-v1".to_string()));

        // Verify Map("dungeon:0") formats unambiguously even when land:0 also exists.
        let formatted = format_single_action(
            &snapshot.scenario_actions[0],
            &[],
            &snapshot.scenario_actions,
            &index,
        );
        assert!(
            formatted.contains("Map(\"dungeon:0\")") || formatted.contains("Map.dungeon_level_0"),
            "unexpected formatted map ref:\n{formatted}"
        );
        let reparsed = parse_script_module(&formatted, &index, &[], &[])
            .expect("formatted Phase 2 round-trips");
        assert_eq!(reparsed.actions.len(), 1);
    }
}
