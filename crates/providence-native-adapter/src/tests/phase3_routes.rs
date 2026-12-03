use crate::dispatch_result;
use providence_core::model::{ProjectSnapshot, StableId};
use providence_core::session::EditorSession;
use serde_json::{Value, json};

#[test]
fn status_effect_and_script_hook_adapter_routes_enforce_rebuilt_target_and_roundtrip() {
    let snapshot = ProjectSnapshot::new_authored(StableId("phase3-adapter-test".into()));
    let mut session = EditorSession::new(snapshot);

    // Host catalog includes Phase 3 groups and yield flags.
    let catalog =
        dispatch_result(&mut session, "scenario-action.host-catalog", json!({})).expect("catalog");
    let ops = catalog["operations"].as_array().unwrap();
    assert!(ops.len() >= 34);
    assert!(ops.iter().any(|op| {
        op["name"] == "apply_effect" && op["group"] == "effects-and-forms" && op["yields"] == false
    }));
    assert!(ops.iter().any(|op| {
        op["name"] == "pick_companion" && op["group"] == "pickers" && op["yields"] == true
    }));

    // Classic Compatible rejects Status Effect upsert.
    let rejected = dispatch_result(
        &mut session,
        "status-effect.upsert",
        json!({
            "expectedRevision": 0,
            "effect": {
                "id": "dire_bear_form",
                "name": "Dire Bear Form",
                "kind": "form",
            }
        }),
    );
    assert!(rejected.is_err());

    // Switch to Rebuilt Enhanced.
    let rev = dispatch_result(
        &mut session,
        "authoring-target.set",
        json!({"expectedRevision": 0, "target": "rebuilt-enhanced"}),
    )
    .expect("switch target")["revision"]
        .as_u64()
        .unwrap();

    // Upsert a StatusEffect.
    let rev = dispatch_result(
        &mut session,
        "status-effect.upsert",
        json!({
            "expectedRevision": rev,
            "effect": {
                "id": "dire_bear_form",
                "name": "Dire Bear Form",
                "description": "Bear shapeshift.",
                "iconResource": "cicn:9102",
                "kind": "form",
                "tags": ["magic", "shapeshift"],
                "combatOnly": false,
                "clearOnDeath": true,
                "durationUnit": "rounds",
                "defaultDuration": 10,
                "stackMode": "refresh",
                "maxStacks": 1,
                "formPriority": 10,
                "impliesConditions": [],
                "formOverlay": {
                    "portraitResource": "pict:9202",
                    "combatIconResource": "cicn:9102",
                    "suppressEquipment": true,
                    "lockedSlots": ["weapon"],
                    "statOverrides": {"brawn": 22},
                    "attackOverrides": [],
                    "grantedSpells": [],
                    "suppressedSpellSchools": ["sorcerer"]
                },
                "modifiers": [],
                "hooks": {}
            }
        }),
    )
    .expect("upsert effect")["revision"]
        .as_u64()
        .unwrap();

    let listed = dispatch_result(&mut session, "status-effect.list", json!({"kind": "form"}))
        .expect("list effects");
    assert_eq!(listed["total"], 1);
    assert_eq!(listed["items"][0]["id"], "dire_bear_form");
    assert_eq!(
        listed["items"][0]["qualifiedId"],
        "scenario.phase3-adapter-test.effect.dire_bear_form"
    );

    let opened_effect = dispatch_result(
        &mut session,
        "status-effect.open",
        json!({"id": "dire_bear_form"}),
    )
    .expect("open effect");
    assert_eq!(opened_effect["effect"]["name"], "Dire Bear Form");
    assert_eq!(opened_effect["fieldIssues"], json!([]));
    assert!(opened_effect["actionNames"].is_object());
    let mut draft = opened_effect["effect"].clone();
    draft["name"] = json!("");
    draft["tags"] = json!(["Shapeshift"]);
    let checked = dispatch_result(
        &mut session,
        "status-effect.check-draft",
        json!({"savedId": "dire_bear_form", "draft": draft}),
    )
    .expect("check draft");
    let fields: Vec<_> = checked["fieldIssues"]
        .as_array()
        .unwrap()
        .iter()
        .map(|issue| issue["field"].clone())
        .collect();
    assert_eq!(fields, vec![json!(["name"]), json!(["tags"])], "{checked}");
    assert!(
        checked.get("diagnostics").is_none() && checked.get("effect").is_none(),
        "a draft check returns field issues only: {checked}"
    );
    let reopened = dispatch_result(
        &mut session,
        "status-effect.open",
        json!({"id": "dire_bear_form"}),
    )
    .expect("reopen effect");
    assert_eq!(
        reopened["effect"]["name"], "Dire Bear Form",
        "a checked draft is never stored"
    );
    // A new draft that reuses a stored ID is caught before Apply could replace it.
    let mut copy = opened_effect["effect"].clone();
    copy["formOverlay"]["attackOverrides"] =
        json!([{"name": "Claw", "attacks": 1, "diceCount": 0, "diceSides": 6}]);
    let collision = dispatch_result(
        &mut session,
        "status-effect.check-draft",
        json!({"draft": copy}),
    )
    .expect("check copy");
    let fields: Vec<_> = collision["fieldIssues"]
        .as_array()
        .unwrap()
        .iter()
        .map(|issue| issue["field"].clone())
        .collect();
    assert_eq!(
        fields,
        vec![
            json!(["formOverlay", "attackOverrides", 0, "diceCount"]),
            json!(["id"])
        ],
        "{collision}"
    );

    // Author a spell action and bind Spell scriptHooks.
    let applied: Value = dispatch_result(
        &mut session,
        "scenario-action.apply-code",
        json!({
            "expectedRevision": rev,
            "code": "@context(\"spell\")\nfunc cast_bear() -> SpellCastOutcome:\n    apply_effect(ctx.caster, StatusEffect.dire_bear_form, 10, 1)\n    return {\"skipDefaultEffect\": true}\n"
        }),
    )
    .expect("apply code");
    assert_eq!(applied["applied"], true);
    let rev = applied["revision"].as_u64().unwrap();

    let rev = dispatch_result(
        &mut session,
        "script-hooks.set",
        json!({
            "expectedRevision": rev,
            "ownerKind": "spell",
            "ownerId": "classic.spell.1101",
            "hooks": {"onCast": "cast_bear"}
        }),
    )
    .expect("bind spell hook")["revision"]
        .as_u64()
        .unwrap();

    let hooks = dispatch_result(
        &mut session,
        "script-hooks.get",
        json!({"ownerKind": "spell", "ownerId": "classic.spell.1101"}),
    )
    .expect("get hooks");
    assert_eq!(hooks["hooks"]["onCast"], "cast_bear");
    assert_eq!(hooks["slots"].as_array().unwrap().len(), 2);

    // Delete StatusEffect cleanly.
    let _rev = dispatch_result(
        &mut session,
        "status-effect.delete",
        json!({"expectedRevision": rev, "id": "dire_bear_form"}),
    )
    .expect("delete effect");
    let after = dispatch_result(&mut session, "status-effect.list", json!({})).expect("list after");
    assert_eq!(after["total"], 0);
}

#[test]
fn status_effect_apply_creates_hook_actions_in_one_undo_step_and_never_replaces_on_create() {
    let snapshot = ProjectSnapshot::new_authored(StableId("phase3-create-test".into()));
    let mut session = EditorSession::new(snapshot);
    let rev = dispatch_result(
        &mut session,
        "authoring-target.set",
        json!({"expectedRevision": 0, "target": "rebuilt-enhanced"}),
    )
    .expect("switch target")["revision"]
        .as_u64()
        .unwrap();
    let effect = json!({
        "id": "ward", "name": "Ward", "description": "", "iconResource": "", "kind": "buff",
        "tags": [], "combatOnly": false, "clearOnDeath": true, "durationUnit": "rounds",
        "defaultDuration": 3, "stackMode": "refresh", "maxStacks": 1, "formPriority": 0,
        "impliesConditions": [], "modifiers": [], "hooks": {"onTurnStart": "ward_on_turn_start"}
    });
    let action = json!({
        "id": "ward_on_turn_start", "name": "Ward · On turn start", "description": "",
        "visibility": "public", "category": "story", "parameters": [], "returnType": "void",
        "allowedContexts": ["rule-modifier"], "body": []
    });

    // A staged action satisfies the hook check; a missing one is named on the hook.
    let checked = dispatch_result(
        &mut session,
        "status-effect.check-draft",
        json!({"draft": effect, "newActionIds": ["ward_on_turn_start"]}),
    )
    .expect("check staged");
    assert_eq!(checked["fieldIssues"], json!([]), "{checked}");
    let missing = dispatch_result(
        &mut session,
        "status-effect.check-draft",
        json!({"draft": effect}),
    )
    .expect("check missing");
    assert_eq!(
        missing["fieldIssues"][0]["field"],
        json!(["hooks", "onTurnStart"])
    );

    let applied = dispatch_result(
        &mut session,
        "status-effect.upsert",
        json!({"expectedRevision": rev, "effect": effect, "create": true, "newActions": [action]}),
    )
    .expect("create effect with its hook action");
    let rev = applied["revision"].as_u64().unwrap();
    assert_eq!(session.snapshot().status_effects.len(), 1);
    assert_eq!(session.snapshot().scenario_actions.len(), 1);

    // create never replaces: neither the effect nor the action is overwritten.
    let mut renamed = effect.clone();
    renamed["name"] = json!("Replaced");
    assert!(
        dispatch_result(
            &mut session,
            "status-effect.upsert",
            json!({"expectedRevision": rev, "effect": renamed, "create": true}),
        )
        .is_err()
    );
    assert!(
        dispatch_result(
            &mut session,
            "scenario-action.apply-outline",
            json!({"expectedRevision": rev, "action": action, "create": true}),
        )
        .is_err()
    );
    assert_eq!(session.snapshot().status_effects[0].name, "Ward");

    // One Undo removes the effect and the action it created.
    dispatch_result(
        &mut session,
        "history.undo",
        json!({"expectedRevision": rev}),
    )
    .expect("undo");
    assert!(session.snapshot().status_effects.is_empty());
    assert!(session.snapshot().scenario_actions.is_empty());
}

#[test]
fn status_effect_staging_offers_existing_actions_and_rejects_orphan_or_taken_new_actions() {
    let snapshot = ProjectSnapshot::new_authored(StableId("phase3-staging-test".into()));
    let mut session = EditorSession::new(snapshot);
    let rev = dispatch_result(
        &mut session,
        "authoring-target.set",
        json!({"expectedRevision": 0, "target": "rebuilt-enhanced"}),
    )
    .expect("switch target")["revision"]
        .as_u64()
        .unwrap();
    let action = |id: &str| {
        json!({
            "id": id, "name": id, "description": "", "visibility": "public",
            "category": "story", "parameters": [], "returnType": "void",
            "allowedContexts": ["rule-modifier"], "body": []
        })
    };
    let rev = dispatch_result(
        &mut session,
        "scenario-action.apply-outline",
        json!({"expectedRevision": rev, "action": action("existing_tick"), "create": true}),
    )
    .expect("create an existing action")["revision"]
        .as_u64()
        .unwrap();

    // With no effects yet, the list catalog still offers the scenario's hook actions.
    let list = dispatch_result(&mut session, "status-effect.list", json!({})).expect("list");
    assert_eq!(list["total"], 0);
    assert_eq!(
        list["catalog"]["eligibleHookActions"][0]["id"],
        "existing_tick"
    );
    assert_eq!(
        list["catalog"]["actionNames"]["existing_tick"],
        "existing_tick"
    );

    let effect = json!({
        "id": "ward", "name": "Ward", "description": "", "iconResource": "", "kind": "buff",
        "tags": [], "combatOnly": false, "clearOnDeath": true, "durationUnit": "rounds",
        "defaultDuration": 3, "stackMode": "refresh", "maxStacks": 1, "formPriority": 0,
        "impliesConditions": [], "modifiers": [], "hooks": {"onTurnStart": "existing_tick"}
    });
    // A staged action may not take an ID an existing action holds.
    let taken = dispatch_result(
        &mut session,
        "status-effect.check-draft",
        json!({"draft": effect, "newActionIds": ["existing_tick"]}),
    )
    .expect("check taken");
    assert_eq!(
        taken["fieldIssues"],
        json!([{"field": ["hooks", "onTurnStart"], "message": "A Scenario Action already uses this ID."}])
    );

    // Core refuses a new action no hook of the effect binds, and stores nothing.
    let orphan = dispatch_result(
        &mut session,
        "status-effect.upsert",
        json!({"expectedRevision": rev, "effect": effect, "create": true,
               "newActions": [action("ward_orphan")]}),
    )
    .expect_err("an unbound new action is rejected");
    assert!(orphan.contains("not bound to any hook"), "{orphan}");
    assert!(session.snapshot().status_effects.is_empty());
    assert_eq!(session.snapshot().scenario_actions.len(), 1);
    assert_eq!(session.revision().0, rev);

    // A bound new action must be able to run from a hook: rule-modifier context.
    let mut bound = effect.clone();
    bound["hooks"] = json!({"onTurnStart": "ward_story_only"});
    let mut story_only = action("ward_story_only");
    story_only["allowedContexts"] = json!(["action"]);
    let wrong_context = dispatch_result(
        &mut session,
        "status-effect.upsert",
        json!({"expectedRevision": rev, "effect": bound, "create": true,
               "newActions": [story_only]}),
    )
    .expect_err("a new action without the rule-modifier context is rejected");
    assert!(wrong_context.contains("rule-modifier"), "{wrong_context}");
    assert!(session.snapshot().status_effects.is_empty());
    assert_eq!(session.snapshot().scenario_actions.len(), 1);
    assert_eq!(session.revision().0, rev);

    // Binding the existing action needs no new action.
    dispatch_result(
        &mut session,
        "status-effect.upsert",
        json!({"expectedRevision": rev, "effect": effect, "create": true}),
    )
    .expect("first effect binds an existing action");
    assert_eq!(
        session.snapshot().status_effects[0].hooks["onTurnStart"].0,
        "existing_tick"
    );
}
