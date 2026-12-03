use super::*;

pub(super) fn fields(method: &str) -> Vec<(&'static str, Value)> {
    match method {
        "authoring-target.set" => vec![(
            "target",
            choices(&["classic-compatible", "rebuilt-enhanced"]),
        )],
        "scenario-action.open" | "scenario-action.delete" | "status-effect.delete" => {
            vec![("id", identity())]
        }
        "status-effect.open" => vec![("id", identity())],
        "status-effect.check-draft" => vec![
            ("draft", status_effect_record()),
            ("savedId", nullable(identity())),
            ("newActionIds", array(identity(), 0, 16)),
        ],
        "scenario-action.apply-code" => vec![("code", text(131_072))],
        "scenario-action.apply-outline" => vec![
            ("action", scenario_action_record()),
            ("create", json!({"type": "boolean"})),
        ],
        "state-variable.upsert" => vec![("variable", state_variable())],
        "state-variable.delete" => vec![
            ("scope", choices(&["campaign", "map", "party", "action"])),
            ("name", text(128)),
        ],
        "enhanced-timeline.open" | "enhanced-timeline.clear" => vec![("ownerId", identity())],
        "enhanced-timeline.counts" => vec![("encounter", identity())],
        "enhanced-timeline.upsert" => vec![("timeline", enhanced_timeline())],
        "status-effect.list" => vec![(
            "kind",
            nullable(choices(&[
                "", "all", "buff", "debuff", "form", "passive", "hidden",
            ])),
        )],
        "status-effect.upsert" => vec![
            ("effect", status_effect_record()),
            ("create", json!({"type": "boolean"})),
            ("newActions", array(scenario_action_record(), 0, 16)),
        ],
        "script-hooks.get" => vec![
            ("ownerKind", choices(&["spell", "item", "monster"])),
            ("ownerId", identity()),
        ],
        "script-hooks.set" => vec![
            ("ownerKind", choices(&["spell", "item", "monster"])),
            ("ownerId", identity()),
            ("hooks", hook_bindings_map()),
        ],
        _ => Vec::new(),
    }
}

fn safe_value_type() -> Value {
    choices(&[
        "void",
        "bool",
        "int",
        "float",
        "string",
        "actor-ref",
        "effect-ref",
        "companion-ref",
        "coord",
        "bool-array",
        "int-array",
        "float-array",
        "string-array",
        "actor-ref-array",
        "effect-ref-array",
        "companion-ref-array",
        "coord-array",
        "character-snapshot",
        "character-snapshot-array",
        "location-snapshot",
        "time-snapshot",
        "wealth-snapshot",
        "combat-snapshot",
        "action-outcome",
        "encounter-outcome",
        "effect-outcome",
        "spell-validation-outcome",
        "spell-cast-outcome",
        "spell-effect-outcome",
        "spell-tick-outcome",
        "spell-expiration-outcome",
        "item-outcome",
        "monster-decision",
        "rule-modifier",
    ])
}

fn safe_literal_value() -> Value {
    json!({
        "oneOf": [
            object(json!({"kind": choices(&["null"])}), &[]),
            object(json!({"kind": choices(&["bool"]), "value": {"type": "boolean"}}), &[]),
            object(json!({"kind": choices(&["int"]), "value": integer(i64::MIN, i64::MAX)}), &[]),
            object(json!({"kind": choices(&["string"]), "value": text(8192)}), &[])
        ]
    })
}

fn state_variable() -> Value {
    object(
        json!({
            "scope": choices(&["campaign", "map", "party", "action"]),
            "name": {"type": "string", "minLength": 1, "maxLength": 128},
            "valueType": safe_value_type(),
            "defaultValue": safe_literal_value(),
            "description": text(1024)
        }),
        &["description"],
    )
}

fn scenario_action_record() -> Value {
    let parameter = object(
        json!({
            "name": {"type": "string", "minLength": 1, "maxLength": 128},
            "valueType": safe_value_type(),
            "maxLength": nullable(integer(0, 65_535))
        }),
        &["maxLength"],
    );
    let context = choices(&[
        "action",
        "encounter",
        "spell",
        "item",
        "monster-ai",
        "lifecycle",
        "rule-modifier",
    ]);
    object(
        json!({
            "id": identity(),
            "name": {"type": "string", "minLength": 1, "maxLength": 128},
            "description": text(2048),
            "visibility": choices(&["public", "private"]),
            "category": text(128),
            "abiVersion": integer(1, 1024),
            "implementationVersion": integer(1, 1024),
            "stateSchemaVersion": integer(1, 1024),
            "parameters": array(parameter, 0, 32),
            "returnType": safe_value_type(),
            "allowedContexts": array(context, 1, 8),
            "body": {"type": "array", "maxItems": 256, "items": {"type": "object"}}
        }),
        &[
            "description",
            "visibility",
            "category",
            "abiVersion",
            "implementationVersion",
            "stateSchemaVersion",
            "parameters",
            "returnType",
            "allowedContexts",
            "body",
        ],
    )
}

fn enhanced_timeline() -> Value {
    let classic_step = object(
        json!({
            "kind": choices(&["classic"]),
            "action": {"type": "object"}
        }),
        &[],
    );
    let call_step = object(
        json!({
            "kind": choices(&["call-scenario-action"]),
            "action_id": identity(),
            "arguments": {"type": "object", "maxProperties": 32},
            "result": nullable(text(128))
        }),
        &["arguments", "result"],
    );
    object(
        json!({
            "ownerId": identity(),
            "steps": array(json!({"oneOf": [classic_step, call_step]}), 0, 128)
        }),
        &["steps"],
    )
}

fn hook_bindings_map() -> Value {
    json!({
        "type": "object",
        "maxProperties": 16,
        "additionalProperties": identity()
    })
}

fn status_effect_form_overlay() -> Value {
    let attack = object(
        json!({
            "name": {"type": "string", "minLength": 1, "maxLength": 128},
            "attacks": integer(0, 255),
            "diceCount": integer(0, 255),
            "diceSides": integer(0, 65_535),
            "damageBonus": integer(-32_768, 32_767),
            "range": integer(0, 255),
            "damageType": text(64)
        }),
        &["damageBonus", "range", "damageType"],
    );
    let stat_map = json!({
        "type": "object",
        "maxProperties": 64,
        "additionalProperties": integer(-32_768, 32_767)
    });
    object(
        json!({
            "portraitResource": text(255),
            "combatIconResource": text(255),
            "monsterIconId": nullable(integer(-32_768, 32_767)),
            "suppressEquipment": {"type": "boolean"},
            "lockedSlots": array(
                choices(&[
                    "weapon",
                    "shield",
                    "armor",
                    "helm",
                    "gauntlets",
                    "cloak",
                    "belt",
                    "boots",
                    "ring",
                    "accessory",
                    "quiver",
                    "bracers",
                    "necklace",
                    "scroll-case",
                    "instrument",
                    "missile",
                    "all",
                ]),
                0,
                17
            ),
            "statOverrides": stat_map.clone(),
            "saveOverrides": stat_map,
            "attackOverrides": array(attack, 0, 16),
            "grantedSpells": array(identity(), 0, 64),
            "suppressedSpellSchools": array(
                choices(&["sorcerer", "priest", "enchanter", "special"]),
                0,
                4
            )
        }),
        &[
            "portraitResource",
            "combatIconResource",
            "monsterIconId",
            "suppressEquipment",
            "lockedSlots",
            "statOverrides",
            "saveOverrides",
            "attackOverrides",
            "grantedSpells",
            "suppressedSpellSchools",
        ],
    )
}

fn status_effect_record() -> Value {
    let modifier = object(
        json!({
            "stat": text(64),
            "op": choices(&["add", "mul-pct", "set-min", "set-max"]),
            "value": integer(-32_768, 32_767),
            "perStack": {"type": "boolean"}
        }),
        &["op", "perStack"],
    );
    object(
        json!({
            "id": identity(),
            "name": {"type": "string", "minLength": 1, "maxLength": 128},
            "description": text(1024),
            "iconResource": text(255),
            "kind": choices(&["buff", "debuff", "form", "passive", "hidden"]),
            "tags": array(text(64), 0, 16),
            "combatOnly": {"type": "boolean"},
            "clearOnDeath": {"type": "boolean"},
            "durationUnit": choices(&["rounds", "minutes", "permanent"]),
            "defaultDuration": integer(0, 32_767),
            "stackMode": choices(&["refresh", "add-stacks", "max-intensity", "independent"]),
            "maxStacks": integer(1, 64),
            "formPriority": integer(-32_768, 32_767),
            "impliesConditions": array(
                choices(&[
                    "runs-away", "helpless", "tangled", "cursed", "slow", "speedy",
                    "invisible", "petrified", "blind", "confused", "silenced",
                    "charmed", "berserk"
                ]),
                0,
                13
            ),
            "formOverlay": nullable(status_effect_form_overlay()),
            "modifiers": array(modifier, 0, 64),
            "hooks": hook_bindings_map()
        }),
        &[
            "description",
            "iconResource",
            "kind",
            "tags",
            "combatOnly",
            "clearOnDeath",
            "durationUnit",
            "defaultDuration",
            "stackMode",
            "maxStacks",
            "formPriority",
            "impliesConditions",
            "formOverlay",
            "modifiers",
            "hooks",
        ],
    )
}
