//! Rebuilt `.realmz2` schema v8 projections for `StatusEffectDefinition`
//! records, record-level `scriptHooks` on Spells/Items/Monsters, and exact
//! Phase 3 manifest capability detection.
//!
//! Aligned byte-for-byte with Rebuilt `81532335`:
//! - `contracts/realmz2/realmz2-package-v8.schema.json`
//! - `src/storage/packages/package_status_effect_decoder.gd`
//! - `src/storage/packages/package_hook_validator.gd`

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

use super::{
    RebuiltV3ItemDefinition, RebuiltV3MonsterDefinition, RebuiltV3MonsterSetDefinition,
    RebuiltV3ScenarioDocument, RebuiltV3SpellDefinition,
};
use crate::model::{
    AuthoringTarget, ProjectSnapshot, RecordHookOwnerKind, StableId, StatusEffectKind,
    qualified_status_effect_id,
};
use crate::safe_script::{
    COMPANION_CAPABILITIES, PHASE2_EXPLORATION_CAPABILITIES, PHASE3_ACTOR_CAPABILITIES,
    STATUS_EFFECT_CAPABILITIES, qualified_action_id, validate_all_scenario_actions,
};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RebuiltV8StatusEffectModifier {
    pub stat: String,
    pub op: String,
    pub value: i32,
    pub per_stack: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RebuiltV8StatusEffectAttackOverride {
    pub name: String,
    pub attacks: u8,
    pub dice_count: u8,
    pub dice_sides: u16,
    pub damage_bonus: i32,
    pub range: u8,
    pub damage_type: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RebuiltV8StatusEffectFormOverlay {
    pub portrait_resource: String,
    pub combat_icon_resource: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub monster_icon_id: Option<i32>,
    pub suppress_equipment: bool,
    pub locked_slots: Vec<String>,
    pub stat_overrides: BTreeMap<String, i32>,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub save_overrides: BTreeMap<String, i32>,
    pub attack_overrides: Vec<RebuiltV8StatusEffectAttackOverride>,
    pub granted_spells: Vec<StableId>,
    pub suppressed_spell_schools: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RebuiltV8StatusEffectDefinition {
    pub id: StableId,
    pub name: String,
    pub description: String,
    pub icon_resource: String,
    pub kind: String,
    pub tags: Vec<String>,
    pub combat_only: bool,
    pub clear_on_death: bool,
    pub duration_unit: String,
    pub default_duration: u16,
    pub stack_mode: String,
    pub max_stacks: u8,
    pub form_priority: i16,
    pub implies_conditions: Vec<String>,
    pub form_overlay: Option<RebuiltV8StatusEffectFormOverlay>,
    pub modifiers: Vec<RebuiltV8StatusEffectModifier>,
    pub hooks: BTreeMap<String, StableId>,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct Phase3CapabilityUsage {
    pub status_effects: bool,
    pub rule_hooks: bool,
    pub companions: bool,
    pub safe_exploration: bool,
}

impl Phase3CapabilityUsage {
    pub fn requires_schema_v8(self) -> bool {
        self.status_effects || self.rule_hooks || self.companions || self.safe_exploration
    }
}

pub fn detect_phase3_usage(
    snapshot: &ProjectSnapshot,
    scenario: &RebuiltV3ScenarioDocument,
) -> Phase3CapabilityUsage {
    let scenario_has_any = |caps: &[&str]| -> bool {
        scenario.scenario_actions.iter().any(|action| {
            action
                .required_capabilities
                .iter()
                .any(|cap| caps.contains(&cap.as_str()))
        })
    };
    let status_effects =
        !snapshot.status_effects.is_empty() || scenario_has_any(&STATUS_EFFECT_CAPABILITIES);
    let mut rule_hooks = snapshot
        .status_effects
        .iter()
        .any(|effect| !effect.hooks.is_empty())
        || !snapshot.record_script_hooks.is_empty();
    let companions = scenario_has_any(&COMPANION_CAPABILITIES);
    let safe_exploration = scenario_has_any(&PHASE2_EXPLORATION_CAPABILITIES);
    let uses_actor_cap = scenario_has_any(&PHASE3_ACTOR_CAPABILITIES);
    if uses_actor_cap && !status_effects && !rule_hooks && !companions {
        rule_hooks = true;
    }
    Phase3CapabilityUsage {
        status_effects,
        rule_hooks,
        companions,
        safe_exploration,
    }
}

pub fn detect_phase3_usage_from_snapshot(snapshot: &ProjectSnapshot) -> Phase3CapabilityUsage {
    let mut capabilities = std::collections::BTreeSet::<String>::new();
    if let Ok(checked) = validate_all_scenario_actions(snapshot) {
        for info in checked.values() {
            for cap in &info.required_capabilities {
                capabilities.insert(cap.clone());
            }
        }
    }
    let status_effects = !snapshot.status_effects.is_empty()
        || STATUS_EFFECT_CAPABILITIES
            .iter()
            .any(|cap| capabilities.contains(*cap));
    let mut rule_hooks = snapshot
        .status_effects
        .iter()
        .any(|effect| !effect.hooks.is_empty())
        || !snapshot.record_script_hooks.is_empty();
    let companions = COMPANION_CAPABILITIES
        .iter()
        .any(|cap| capabilities.contains(*cap));
    let safe_exploration = PHASE2_EXPLORATION_CAPABILITIES
        .iter()
        .any(|cap| capabilities.contains(*cap));
    let uses_actor_cap = PHASE3_ACTOR_CAPABILITIES
        .iter()
        .any(|cap| capabilities.contains(*cap));
    if uses_actor_cap && !status_effects && !rule_hooks && !companions {
        rule_hooks = true;
    }
    Phase3CapabilityUsage {
        status_effects,
        rule_hooks,
        companions,
        safe_exploration,
    }
}

pub fn project_rebuilt_v8_status_effects(
    snapshot: &ProjectSnapshot,
) -> Result<Option<Vec<RebuiltV8StatusEffectDefinition>>, String> {
    if snapshot.status_effects.is_empty() {
        return Ok(None);
    }
    if snapshot.authoring_target != AuthoringTarget::RebuiltEnhanced {
        return Err(
            "StatusEffect definitions require the Rebuilt Enhanced authoring target.".into(),
        );
    }
    validate_all_scenario_actions(snapshot).map_err(|errors| {
        errors
            .into_iter()
            .map(|e| e.message)
            .collect::<Vec<_>>()
            .join("; ")
    })?;
    let mut projected = Vec::with_capacity(snapshot.status_effects.len());
    for effect in &snapshot.status_effects {
        let form_overlay = if effect.kind == StatusEffectKind::Form {
            effect
                .form_overlay
                .as_ref()
                .map(|overlay| RebuiltV8StatusEffectFormOverlay {
                    portrait_resource: overlay.portrait_resource.clone(),
                    combat_icon_resource: overlay.combat_icon_resource.clone(),
                    monster_icon_id: overlay.monster_icon_id,
                    suppress_equipment: overlay.suppress_equipment,
                    locked_slots: overlay.locked_slots.clone(),
                    stat_overrides: overlay.stat_overrides.clone(),
                    save_overrides: overlay.save_overrides.clone(),
                    attack_overrides: overlay
                        .attack_overrides
                        .iter()
                        .map(|atk| RebuiltV8StatusEffectAttackOverride {
                            name: atk.name.clone(),
                            attacks: atk.attacks,
                            dice_count: atk.dice_count,
                            dice_sides: atk.dice_sides,
                            damage_bonus: atk.damage_bonus,
                            range: atk.range,
                            damage_type: atk.damage_type.clone(),
                        })
                        .collect(),
                    granted_spells: overlay.granted_spells.clone(),
                    suppressed_spell_schools: overlay.suppressed_spell_schools.clone(),
                })
        } else {
            None
        };
        let hooks = effect
            .hooks
            .iter()
            .map(|(key, action_id)| {
                (
                    key.clone(),
                    qualified_action_id(&snapshot.project_id, action_id),
                )
            })
            .collect();
        projected.push(RebuiltV8StatusEffectDefinition {
            id: qualified_status_effect_id(&snapshot.project_id, &effect.id),
            name: effect.name.clone(),
            description: effect.description.clone(),
            icon_resource: effect.icon_resource.clone(),
            kind: effect.kind.as_rebuilt_str().into(),
            tags: effect.tags.clone(),
            combat_only: effect.combat_only,
            clear_on_death: effect.clear_on_death,
            duration_unit: effect.duration_unit.as_rebuilt_str().into(),
            default_duration: effect.default_duration,
            stack_mode: effect.stack_mode.as_rebuilt_str().into(),
            max_stacks: effect.max_stacks,
            form_priority: effect.form_priority,
            implies_conditions: effect.implies_conditions.clone(),
            form_overlay,
            modifiers: effect
                .modifiers
                .iter()
                .map(|m| RebuiltV8StatusEffectModifier {
                    stat: m.stat.clone(),
                    op: m.op.as_rebuilt_str().into(),
                    value: m.value,
                    per_stack: m.per_stack,
                })
                .collect(),
            hooks,
        });
    }
    Ok(Some(projected))
}

pub fn attach_rebuilt_v8_script_hooks(
    snapshot: &ProjectSnapshot,
    spells: &mut [RebuiltV3SpellDefinition],
    items: &mut [RebuiltV3ItemDefinition],
    monsters: &mut [RebuiltV3MonsterDefinition],
    monster_sets: &mut [RebuiltV3MonsterSetDefinition],
) -> Result<(), String> {
    if snapshot.record_script_hooks.is_empty() {
        return Ok(());
    }
    if snapshot.authoring_target != AuthoringTarget::RebuiltEnhanced {
        return Err("Record scriptHooks require the Rebuilt Enhanced authoring target.".into());
    }
    validate_all_scenario_actions(snapshot).map_err(|errors| {
        errors
            .into_iter()
            .map(|e| e.message)
            .collect::<Vec<_>>()
            .join("; ")
    })?;

    let mut spell_hooks: BTreeMap<String, BTreeMap<String, StableId>> = BTreeMap::new();
    let mut item_hooks: BTreeMap<String, BTreeMap<String, StableId>> = BTreeMap::new();
    let mut monster_hooks: BTreeMap<String, BTreeMap<String, StableId>> = BTreeMap::new();

    for entry in &snapshot.record_script_hooks {
        if entry.hooks.is_empty() {
            continue;
        }
        let qualified: BTreeMap<String, StableId> = entry
            .hooks
            .iter()
            .map(|(k, action_id)| {
                (
                    k.clone(),
                    qualified_action_id(&snapshot.project_id, action_id),
                )
            })
            .collect();
        match entry.owner_kind {
            RecordHookOwnerKind::Spell => {
                spell_hooks.insert(entry.owner_id.0.clone(), qualified);
            }
            RecordHookOwnerKind::Item => {
                item_hooks.insert(entry.owner_id.0.clone(), qualified);
            }
            RecordHookOwnerKind::Monster => {
                monster_hooks.insert(entry.owner_id.0.clone(), qualified);
            }
        }
    }

    for spell in spells.iter_mut() {
        if let Some(hooks) = spell_hooks.get(&spell.id.0) {
            spell.script_hooks = Some(hooks.clone());
        }
    }
    for item in items.iter_mut() {
        if let Some(hooks) = item_hooks.get(&item.id.0) {
            item.script_hooks = Some(hooks.clone());
        }
    }
    let attach_monster = |monster: &mut RebuiltV3MonsterDefinition| {
        let canonical = format!("classic.monster.{}", monster.classic_id);
        let legacy = format!("monster:{}", monster.classic_id);
        let normal_set = format!("monster:0:{}", monster.classic_id);
        let novice_set = format!("monster:-1:{}", monster.classic_id);
        let veteran_set = format!("monster:1:{}", monster.classic_id);
        if let Some(hooks) = monster_hooks
            .get(&monster.id.0)
            .or_else(|| monster_hooks.get(&canonical))
            .or_else(|| monster_hooks.get(&normal_set))
            .or_else(|| monster_hooks.get(&legacy))
            .or_else(|| monster_hooks.get(&novice_set))
            .or_else(|| monster_hooks.get(&veteran_set))
        {
            monster.script_hooks = Some(hooks.clone());
        }
    };
    for monster in monsters.iter_mut() {
        attach_monster(monster);
    }
    for set in monster_sets.iter_mut() {
        for monster in set.monsters.iter_mut() {
            attach_monster(monster);
        }
    }

    Ok(())
}
