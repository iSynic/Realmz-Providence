//! Canonical authoring model for Phase 3 Rebuilt Enhanced `StatusEffect`
//! definitions (including shapeshift forms) and record-level `scriptHooks` on
//! Spells, Items, and Monsters.
//!
//! Aligned byte-for-byte with Rebuilt `81532335`
//! (`src/storage/packages/package_status_effect_decoder.gd`,
//! `src/storage/packages/package_hook_validator.gd`, and
//! `contracts/realmz2/realmz2-package-v8.schema.json`).

use super::{SafeActionContext, StableId};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

pub const MAX_STATUS_EFFECTS: usize = 1024;
pub const MAX_STATUS_EFFECT_TAGS: usize = 16;
pub const MAX_STATUS_EFFECT_MODIFIERS: usize = 64;
pub const MAX_FORM_LOCKED_SLOTS: usize = 32;
pub const MAX_FORM_ATTACK_OVERRIDES: usize = 16;
pub const MAX_FORM_STAT_OVERRIDES: usize = 64;

pub const STATUS_EFFECT_TRAITS: [&str; 13] = [
    "runs-away",
    "helpless",
    "tangled",
    "cursed",
    "slow",
    "speedy",
    "invisible",
    "petrified",
    "blind",
    "confused",
    "silenced",
    "charmed",
    "berserk",
];

pub const STATUS_EFFECT_SPELL_SCHOOLS: [&str; 4] = ["sorcerer", "priest", "enchanter", "special"];

pub const STATUS_EFFECT_LOCKED_SLOTS: [&str; 17] = [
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
];

pub const STATUS_EFFECT_HOOK_KEYS: [&str; 12] = [
    "onApply",
    "onBattleStart",
    "onBattleEnd",
    "onTurnStart",
    "onTurnEnd",
    "onBeforeAttack",
    "onBeforeDamage",
    "onAfterDamage",
    "onActorDowned",
    "onTimeTick",
    "onExpire",
    "onDispel",
];

pub const SPELL_HOOK_KEYS: [&str; 2] = ["onValidate", "onCast"];

pub const ITEM_HOOK_KEYS: [&str; 11] = [
    "onUse",
    "onEquip",
    "onUnequip",
    "onBattleStart",
    "onBattleEnd",
    "onTurnStart",
    "onTurnEnd",
    "onBeforeAttack",
    "onBeforeDamage",
    "onAfterDamage",
    "onActorDowned",
];

pub const MONSTER_HOOK_KEYS: [&str; 9] = [
    "chooseAiAction",
    "onBattleStart",
    "onBattleEnd",
    "onTurnStart",
    "onTurnEnd",
    "onBeforeAttack",
    "onBeforeDamage",
    "onAfterDamage",
    "onActorDowned",
];

pub const KNOWN_ACTOR_STATS: [&str; 21] = [
    "brawn",
    "knowledge",
    "judgment",
    "agility",
    "vitality",
    "luck",
    "to_hit",
    "dodge",
    "missile",
    "two_hand",
    "hand_to_hand",
    "damage_bonus",
    "armor",
    "magic_resistance",
    "maximum_movement",
    "normal_attacks",
    "attack_bonus",
    "maximum_spell_attacks",
    "maximum_health",
    "maximum_spell_points",
    "hit_dice",
];

#[derive(
    Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize,
)]
#[serde(rename_all = "kebab-case")]
pub enum StatusEffectKind {
    #[default]
    Buff,
    Debuff,
    Form,
    Passive,
    Hidden,
}

impl StatusEffectKind {
    pub fn as_rebuilt_str(self) -> &'static str {
        match self {
            Self::Buff => "buff",
            Self::Debuff => "debuff",
            Self::Form => "form",
            Self::Passive => "passive",
            Self::Hidden => "hidden",
        }
    }
}

#[derive(
    Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize,
)]
#[serde(rename_all = "kebab-case")]
pub enum StatusEffectDurationUnit {
    #[default]
    Rounds,
    Minutes,
    Permanent,
}

impl StatusEffectDurationUnit {
    pub fn as_rebuilt_str(self) -> &'static str {
        match self {
            Self::Rounds => "rounds",
            Self::Minutes => "minutes",
            Self::Permanent => "permanent",
        }
    }
}

#[derive(
    Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize,
)]
#[serde(rename_all = "kebab-case")]
pub enum StatusEffectStackMode {
    #[default]
    Refresh,
    AddStacks,
    MaxIntensity,
    Independent,
}

impl StatusEffectStackMode {
    pub fn as_rebuilt_str(self) -> &'static str {
        match self {
            Self::Refresh => "refresh",
            Self::AddStacks => "add-stacks",
            Self::MaxIntensity => "max-intensity",
            Self::Independent => "independent",
        }
    }
}

#[derive(
    Debug, Clone, Copy, Default, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize,
)]
#[serde(rename_all = "kebab-case")]
pub enum StatusEffectModifierOp {
    #[default]
    Add,
    MulPct,
    SetMin,
    SetMax,
}

impl StatusEffectModifierOp {
    pub fn as_rebuilt_str(self) -> &'static str {
        match self {
            Self::Add => "add",
            Self::MulPct => "mul-pct",
            Self::SetMin => "set-min",
            Self::SetMax => "set-max",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StatusEffectStatModifier {
    pub stat: String,
    #[serde(default)]
    pub op: StatusEffectModifierOp,
    pub value: i32,
    #[serde(default)]
    pub per_stack: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StatusEffectAttackOverride {
    pub name: String,
    pub attacks: u8,
    pub dice_count: u8,
    pub dice_sides: u16,
    #[serde(default)]
    pub damage_bonus: i32,
    #[serde(default = "default_attack_range")]
    pub range: u8,
    #[serde(default = "default_damage_type")]
    pub damage_type: String,
}

fn default_attack_range() -> u8 {
    1
}

fn default_damage_type() -> String {
    "physical".into()
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StatusEffectFormOverlay {
    #[serde(default)]
    pub portrait_resource: String,
    #[serde(default)]
    pub combat_icon_resource: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub monster_icon_id: Option<i32>,
    #[serde(default)]
    pub suppress_equipment: bool,
    #[serde(default)]
    pub locked_slots: Vec<String>,
    #[serde(default)]
    pub stat_overrides: BTreeMap<String, i32>,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub save_overrides: BTreeMap<String, i32>,
    #[serde(default)]
    pub attack_overrides: Vec<StatusEffectAttackOverride>,
    #[serde(default)]
    pub granted_spells: Vec<StableId>,
    #[serde(default)]
    pub suppressed_spell_schools: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StatusEffectRecord {
    pub id: StableId,
    pub name: String,
    #[serde(default)]
    pub description: String,
    #[serde(default)]
    pub icon_resource: String,
    #[serde(default)]
    pub kind: StatusEffectKind,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub combat_only: bool,
    #[serde(default = "default_true")]
    pub clear_on_death: bool,
    #[serde(default)]
    pub duration_unit: StatusEffectDurationUnit,
    #[serde(default)]
    pub default_duration: u16,
    #[serde(default)]
    pub stack_mode: StatusEffectStackMode,
    #[serde(default = "default_max_stacks")]
    pub max_stacks: u8,
    #[serde(default)]
    pub form_priority: i16,
    #[serde(default)]
    pub implies_conditions: Vec<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub form_overlay: Option<StatusEffectFormOverlay>,
    #[serde(default)]
    pub modifiers: Vec<StatusEffectStatModifier>,
    #[serde(default)]
    pub hooks: BTreeMap<String, StableId>,
}

fn default_true() -> bool {
    true
}

fn default_max_stacks() -> u8 {
    1
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum RecordHookOwnerKind {
    Spell,
    Item,
    Monster,
}

impl RecordHookOwnerKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Spell => "spell",
            Self::Item => "item",
            Self::Monster => "monster",
        }
    }

    pub fn allowed_hook_keys(self) -> &'static [&'static str] {
        match self {
            Self::Spell => &SPELL_HOOK_KEYS,
            Self::Item => &ITEM_HOOK_KEYS,
            Self::Monster => &MONSTER_HOOK_KEYS,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RecordScriptHooks {
    pub owner_kind: RecordHookOwnerKind,
    pub owner_id: StableId,
    #[serde(default)]
    pub hooks: BTreeMap<String, StableId>,
}

/// Returns `(required_context, allows_yield)` for a Phase 3 record hook key,
/// matching Rebuilt's `PackageHookValidator` byte-for-byte.
pub fn record_hook_contract(
    owner_kind: RecordHookOwnerKind,
    hook_key: &str,
) -> Option<(SafeActionContext, bool)> {
    match owner_kind {
        RecordHookOwnerKind::Spell => match hook_key {
            "onValidate" => Some((SafeActionContext::Spell, false)),
            "onCast" => Some((SafeActionContext::Spell, true)),
            _ => None,
        },
        RecordHookOwnerKind::Item => match hook_key {
            "onUse" => Some((SafeActionContext::Item, true)),
            "onEquip" | "onUnequip" => Some((SafeActionContext::Item, false)),
            key if ITEM_HOOK_KEYS.contains(&key) => Some((SafeActionContext::RuleModifier, false)),
            _ => None,
        },
        RecordHookOwnerKind::Monster => match hook_key {
            "chooseAiAction" => Some((SafeActionContext::MonsterAi, false)),
            key if MONSTER_HOOK_KEYS.contains(&key) => {
                Some((SafeActionContext::RuleModifier, false))
            }
            _ => None,
        },
    }
}

/// Qualifies a short authoring StatusEffect slug into Rebuilt's canonical
/// `"scenario.<campaignId>.effect.<slug>"` identity.
pub fn qualified_status_effect_id(campaign_id: &StableId, effect_id: &StableId) -> StableId {
    let prefix = format!("scenario.{}.effect.", campaign_id.0);
    if effect_id.0.starts_with(&prefix) {
        effect_id.clone()
    } else {
        StableId(format!("{prefix}{}", effect_id.0))
    }
}

pub(super) fn normalize(
    effects: &mut [StatusEffectRecord],
    record_hooks: &mut Vec<RecordScriptHooks>,
) {
    effects.sort_by(|left, right| left.id.cmp(&right.id));
    for effect in effects {
        dedup_preserve_order(&mut effect.tags);
        dedup_preserve_order(&mut effect.implies_conditions);
        effect.hooks.retain(|_, target| !target.0.trim().is_empty());
        if let Some(overlay) = &mut effect.form_overlay {
            dedup_preserve_order(&mut overlay.locked_slots);
            dedup_preserve_order(&mut overlay.suppressed_spell_schools);
            let mut seen_spells = std::collections::BTreeSet::new();
            overlay
                .granted_spells
                .retain(|spell| !spell.0.trim().is_empty() && seen_spells.insert(spell.0.clone()));
        }
    }
    for entry in record_hooks.iter_mut() {
        entry.hooks.retain(|_, target| !target.0.trim().is_empty());
    }
    record_hooks.retain(|entry| !entry.hooks.is_empty());
    record_hooks.sort_by(|left, right| {
        (left.owner_kind, &left.owner_id).cmp(&(right.owner_kind, &right.owner_id))
    });
}

fn dedup_preserve_order(values: &mut Vec<String>) {
    let mut seen = std::collections::BTreeSet::new();
    values.retain(|value| seen.insert(value.clone()));
}
