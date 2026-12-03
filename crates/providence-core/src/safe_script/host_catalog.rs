//! Authoritative host-operation table for Safe Scenario Actions.
//!
//! Adapted from the owner's ConceptionRPG project (`iSynic/ConceptionRPG`) @ `f5052bed` (`crates/script/src/host_table.rs`)
//! and aligned byte-for-byte with Rebuilt `81532335` (`RealmzRuntimeApi`,
//! `ScenarioPhase3Capabilities`, `ScenarioCompanionCapabilities`, and `PackageHookValidator`).
//! One static table drives compile checks, capability inference, autocomplete,
//! Visual Outline forms, and the CLI/adapter host reference so they cannot drift.

use crate::model::{SafeActionContext, SafeContentRefKind, SafeValueType};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum HostEngineSupport {
    /// Supported in Realmz Rebuilt 0.2.x (`.realmz2` schema v6/v7).
    Shipped0_2,
    /// Supported in Realmz Rebuilt Phase 2 exploration expansion (`.realmz2` schema v8, `realmz.scenario.safe-exploration-v1`).
    Phase2Exploration,
    /// Reserved for future unimplemented Rebuilt exploration verbs.
    PlannedPhase2,
    /// Supported in Realmz Rebuilt Stage C/D (`.realmz2` schema v8 Phase 3 domains & hooks).
    Phase3DomainHooks,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum HostOperationGroup {
    Core,
    WorldAndTriggers,
    PartyAndQuests,
    Actors,
    EffectsAndForms,
    Companions,
    Pickers,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HostParamKind {
    Value(SafeValueType),
    ContentRef(SafeContentRefKind),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct HostParam {
    pub name: &'static str,
    pub wire_name: &'static str,
    pub kind: HostParamKind,
    pub optional: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct HostOperation {
    pub name: &'static str,
    pub capability: &'static str,
    pub group: HostOperationGroup,
    pub summary: &'static str,
    pub params: &'static [HostParam],
    pub return_type: SafeValueType,
    pub yields: bool,
    pub contexts: &'static [SafeActionContext],
    pub support: HostEngineSupport,
}

/// Exact capability sets mirrored from Rebuilt's `PackageHookValidator`.
pub const YIELDING_CAPABILITIES: [&str; 11] = [
    "core.combat.start",
    "core.economy.grant-treasure",
    "core.presentation.choice",
    "core.time.advance",
    "core.presentation.acknowledge",
    "core.party.pick-character",
    "core.input.ask-number",
    "core.service.open-shop",
    "core.service.open-temple",
    "core.ui.pick-list",
    "core.ui.pick-companion",
];

pub const PHASE2_EXPLORATION_CAPABILITIES: [&str; 22] = [
    "core.trigger.keep",
    "core.trigger.disable",
    "core.world.push-back",
    "core.world.teleport",
    "core.world.set-tile",
    "core.presentation.acknowledge",
    "core.presentation.sound",
    "core.presentation.picture",
    "core.party.pick-character",
    "core.input.ask-number",
    "core.party.members",
    "core.character.add-condition",
    "core.character.clear-condition",
    "core.inventory.has-item",
    "core.inventory.take-item",
    "core.rng.roll",
    "core.character.check-stat",
    "core.character.check-skill",
    "core.quest.read",
    "core.quest.write",
    "core.service.open-shop",
    "core.service.open-temple",
];

pub const STATUS_EFFECT_CAPABILITIES: [&str; 7] = [
    "core.effect.apply",
    "core.effect.remove",
    "core.effect.dispel-tag",
    "core.effect.has",
    "core.effect.expire",
    "core.effect.read-payload",
    "core.effect.write-payload",
];

pub const PHASE3_ACTOR_CAPABILITIES: [&str; 8] = [
    "core.actor.name",
    "core.actor.stat",
    "core.actor.hp",
    "core.actor.max-hp",
    "core.actor.damage",
    "core.actor.heal",
    "core.actor.teach-spell",
    "core.ui.pick-list",
];

pub const COMPANION_CAPABILITIES: [&str; 11] = [
    "core.companion.list",
    "core.companion.recruit",
    "core.companion.release",
    "core.companion.summon",
    "core.companion.dismiss",
    "core.companion.is-active",
    "core.companion.hp",
    "core.companion.heal",
    "core.companion.grant-xp",
    "core.companion.transform",
    "core.ui.pick-companion",
];

const fn param(
    name: &'static str,
    wire_name: &'static str,
    kind: HostParamKind,
    optional: bool,
) -> HostParam {
    HostParam {
        name,
        wire_name,
        kind,
        optional,
    }
}

const ACTION_ENCOUNTER_CTX: &[SafeActionContext] =
    &[SafeActionContext::Action, SafeActionContext::Encounter];

const EXPLORE_CTX: &[SafeActionContext] = &[
    SafeActionContext::Action,
    SafeActionContext::Encounter,
    SafeActionContext::Lifecycle,
    SafeActionContext::Spell,
    SafeActionContext::Item,
];

const INTERACTIVE_CTX: &[SafeActionContext] = &[
    SafeActionContext::Action,
    SafeActionContext::Encounter,
    SafeActionContext::Spell,
    SafeActionContext::Item,
];

const MUTATION_CTX: &[SafeActionContext] = &[
    SafeActionContext::Action,
    SafeActionContext::Encounter,
    SafeActionContext::Spell,
    SafeActionContext::Item,
    SafeActionContext::RuleModifier,
];

const SUMMON_CTX: &[SafeActionContext] = &[
    SafeActionContext::Action,
    SafeActionContext::Spell,
    SafeActionContext::Item,
];

const DISMISS_CTX: &[SafeActionContext] = &[
    SafeActionContext::Action,
    SafeActionContext::Spell,
    SafeActionContext::Item,
    SafeActionContext::RuleModifier,
];

const ALL_CTX: &[SafeActionContext] = &[
    SafeActionContext::Action,
    SafeActionContext::Encounter,
    SafeActionContext::Spell,
    SafeActionContext::Item,
    SafeActionContext::MonsterAi,
    SafeActionContext::Lifecycle,
    SafeActionContext::RuleModifier,
];

pub const HOST_OPERATIONS: &[HostOperation] = &[
    // --- Core (Shipped in Rebuilt 0.2.x) ---
    HostOperation {
        name: "show_text",
        capability: "core.presentation.text",
        group: HostOperationGroup::Core,
        summary: "Publish narrative text to the exploration/encounter log (non-blocking).",
        params: &[param(
            "text",
            "text",
            HostParamKind::Value(SafeValueType::String),
            false,
        )],
        return_type: SafeValueType::Void,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Shipped0_2,
    },
    HostOperation {
        name: "choose",
        capability: "core.presentation.choice",
        group: HostOperationGroup::Core,
        summary: "Present a blocking choice prompt and return the 0-based selected index.",
        params: &[
            param(
                "prompt",
                "prompt",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
            param(
                "options",
                "options",
                HostParamKind::Value(SafeValueType::StringArray),
                false,
            ),
        ],
        return_type: SafeValueType::Int,
        yields: true,
        contexts: EXPLORE_CTX,
        support: HostEngineSupport::Shipped0_2,
    },
    HostOperation {
        name: "start_battle",
        capability: "core.combat.start",
        group: HostOperationGroup::Core,
        summary: "Start a compiled Battle and yield until combat and rewards finish.",
        params: &[param(
            "battle",
            "battleId",
            HostParamKind::ContentRef(SafeContentRefKind::Battle),
            false,
        )],
        return_type: SafeValueType::Void,
        yields: true,
        contexts: EXPLORE_CTX,
        support: HostEngineSupport::Shipped0_2,
    },
    HostOperation {
        name: "grant_item",
        capability: "core.inventory.grant-item",
        group: HostOperationGroup::Core,
        summary: "Give a compiled Item to a party character by stable character ID.",
        params: &[
            param(
                "character_id",
                "characterId",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
            param(
                "item",
                "itemId",
                HostParamKind::ContentRef(SafeContentRefKind::Item),
                false,
            ),
            param(
                "identified",
                "identified",
                HostParamKind::Value(SafeValueType::Bool),
                true,
            ),
        ],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: EXPLORE_CTX,
        support: HostEngineSupport::Shipped0_2,
    },
    HostOperation {
        name: "grant_treasure",
        capability: "core.economy.grant-treasure",
        group: HostOperationGroup::Core,
        summary: "Open the Treasure reward workflow for a compiled Treasure record.",
        params: &[param(
            "treasure",
            "treasureId",
            HostParamKind::ContentRef(SafeContentRefKind::Treasure),
            false,
        )],
        return_type: SafeValueType::Void,
        yields: true,
        contexts: EXPLORE_CTX,
        support: HostEngineSupport::Shipped0_2,
    },
    HostOperation {
        name: "take_gold",
        capability: "core.economy.take-gold",
        group: HostOperationGroup::Core,
        summary: "Attempt to deduct gold from the party; returns true if paid.",
        params: &[param(
            "amount",
            "amount",
            HostParamKind::Value(SafeValueType::Int),
            false,
        )],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: EXPLORE_CTX,
        support: HostEngineSupport::Shipped0_2,
    },
    HostOperation {
        name: "advance_time",
        capability: "core.time.advance",
        group: HostOperationGroup::Core,
        summary: "Advance the scenario clock by non-negative minutes (yields on age bands).",
        params: &[param(
            "minutes",
            "minutes",
            HostParamKind::Value(SafeValueType::Int),
            false,
        )],
        return_type: SafeValueType::Bool,
        yields: true,
        contexts: EXPLORE_CTX,
        support: HostEngineSupport::Shipped0_2,
    },
    HostOperation {
        name: "read_state",
        capability: "core.state.read",
        group: HostOperationGroup::Core,
        summary: "Read a persistent scenario state value by scope, owner, and name.",
        params: &[
            param(
                "scope",
                "scope",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
            param(
                "owner_id",
                "ownerId",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
            param(
                "name",
                "name",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
        ],
        return_type: SafeValueType::String,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Shipped0_2,
    },
    HostOperation {
        name: "write_state",
        capability: "core.state.write",
        group: HostOperationGroup::Core,
        summary: "Write a persistent scenario state value by scope, owner, and name.",
        params: &[
            param(
                "scope",
                "scope",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
            param(
                "owner_id",
                "ownerId",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
            param(
                "name",
                "name",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
            param(
                "value",
                "value",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
        ],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Shipped0_2,
    },
    // --- Actors (Phase 3 / Schema v8) ---
    HostOperation {
        name: "actor_name",
        capability: "core.actor.name",
        group: HostOperationGroup::Actors,
        summary: "Return the display name of an Actor handle (character, monster, or companion).",
        params: &[param(
            "actor",
            "actor",
            HostParamKind::Value(SafeValueType::ActorRef),
            false,
        )],
        return_type: SafeValueType::String,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "actor_stat",
        capability: "core.actor.stat",
        group: HostOperationGroup::Actors,
        summary: "Read an actor's effective stat after equipment, active Form overlay, and modifiers.",
        params: &[
            param(
                "actor",
                "actor",
                HostParamKind::Value(SafeValueType::ActorRef),
                false,
            ),
            param(
                "stat",
                "stat",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
        ],
        return_type: SafeValueType::Int,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "actor_hp",
        capability: "core.actor.hp",
        group: HostOperationGroup::Actors,
        summary: "Return an actor's current hit points.",
        params: &[param(
            "actor",
            "actor",
            HostParamKind::Value(SafeValueType::ActorRef),
            false,
        )],
        return_type: SafeValueType::Int,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "actor_max_hp",
        capability: "core.actor.max-hp",
        group: HostOperationGroup::Actors,
        summary: "Return an actor's effective maximum hit points.",
        params: &[param(
            "actor",
            "actor",
            HostParamKind::Value(SafeValueType::ActorRef),
            false,
        )],
        return_type: SafeValueType::Int,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "damage_actor",
        capability: "core.actor.damage",
        group: HostOperationGroup::Actors,
        summary: "Deal typed damage to an actor through onBeforeDamage/onAfterDamage hooks; returns applied damage.",
        params: &[
            param(
                "actor",
                "actor",
                HostParamKind::Value(SafeValueType::ActorRef),
                false,
            ),
            param(
                "amount",
                "amount",
                HostParamKind::Value(SafeValueType::Int),
                false,
            ),
            param(
                "damage_type",
                "damageType",
                HostParamKind::Value(SafeValueType::String),
                true,
            ),
            param(
                "source",
                "source",
                HostParamKind::Value(SafeValueType::ActorRef),
                true,
            ),
            param(
                "is_spell",
                "isSpell",
                HostParamKind::Value(SafeValueType::Bool),
                true,
            ),
        ],
        return_type: SafeValueType::Int,
        yields: false,
        contexts: MUTATION_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "heal_actor",
        capability: "core.actor.heal",
        group: HostOperationGroup::Actors,
        summary: "Heal an actor up to effective maximum HP; returns HP actually restored.",
        params: &[
            param(
                "actor",
                "actor",
                HostParamKind::Value(SafeValueType::ActorRef),
                false,
            ),
            param(
                "amount",
                "amount",
                HostParamKind::Value(SafeValueType::Int),
                false,
            ),
        ],
        return_type: SafeValueType::Int,
        yields: false,
        contexts: MUTATION_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "teach_spell",
        capability: "core.actor.teach-spell",
        group: HostOperationGroup::Actors,
        summary: "Add a Spell to a character's own spellbook; returns true when newly learned.",
        params: &[
            param(
                "actor",
                "actor",
                HostParamKind::Value(SafeValueType::ActorRef),
                false,
            ),
            param(
                "spell",
                "spellId",
                HostParamKind::ContentRef(SafeContentRefKind::Spell),
                false,
            ),
        ],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: MUTATION_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    // --- Status Effects & Forms (Phase 3 / Schema v8) ---
    HostOperation {
        name: "apply_effect",
        capability: "core.effect.apply",
        group: HostOperationGroup::EffectsAndForms,
        summary: "Apply a StatusEffect or Form definition to an actor; returns its EffectInstance handle.",
        params: &[
            param(
                "target",
                "target",
                HostParamKind::Value(SafeValueType::ActorRef),
                false,
            ),
            param(
                "effect",
                "effectId",
                HostParamKind::ContentRef(SafeContentRefKind::StatusEffect),
                false,
            ),
            param(
                "duration",
                "duration",
                HostParamKind::Value(SafeValueType::Int),
                true,
            ),
            param(
                "intensity",
                "intensity",
                HostParamKind::Value(SafeValueType::Int),
                true,
            ),
            param(
                "source",
                "source",
                HostParamKind::Value(SafeValueType::ActorRef),
                true,
            ),
        ],
        return_type: SafeValueType::EffectRef,
        yields: false,
        contexts: MUTATION_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "remove_effect",
        capability: "core.effect.remove",
        group: HostOperationGroup::EffectsAndForms,
        summary: "Remove active instances of a StatusEffect from an actor; returns count removed.",
        params: &[
            param(
                "target",
                "target",
                HostParamKind::Value(SafeValueType::ActorRef),
                false,
            ),
            param(
                "effect",
                "effectId",
                HostParamKind::ContentRef(SafeContentRefKind::StatusEffect),
                false,
            ),
        ],
        return_type: SafeValueType::Int,
        yields: false,
        contexts: MUTATION_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "dispel_effects_by_tag",
        capability: "core.effect.dispel-tag",
        group: HostOperationGroup::EffectsAndForms,
        summary: "Dispel active effects carrying a tag (e.g. 'magic', 'curse', 'shapeshift'); returns count dispelled.",
        params: &[
            param(
                "target",
                "target",
                HostParamKind::Value(SafeValueType::ActorRef),
                false,
            ),
            param(
                "tag",
                "tag",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
            param(
                "max_count",
                "maxCount",
                HostParamKind::Value(SafeValueType::Int),
                true,
            ),
        ],
        return_type: SafeValueType::Int,
        yields: false,
        contexts: MUTATION_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "has_effect",
        capability: "core.effect.has",
        group: HostOperationGroup::EffectsAndForms,
        summary: "Return true if the target actor currently holds an active instance of a StatusEffect.",
        params: &[
            param(
                "target",
                "target",
                HostParamKind::Value(SafeValueType::ActorRef),
                false,
            ),
            param(
                "effect",
                "effectId",
                HostParamKind::ContentRef(SafeContentRefKind::StatusEffect),
                false,
            ),
        ],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "expire_effect",
        capability: "core.effect.expire",
        group: HostOperationGroup::EffectsAndForms,
        summary: "Immediately expire a specific active EffectInstance handle (invoking onExpire).",
        params: &[param(
            "instance",
            "instance",
            HostParamKind::Value(SafeValueType::EffectRef),
            false,
        )],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: MUTATION_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "effect_get",
        capability: "core.effect.read-payload",
        group: HostOperationGroup::EffectsAndForms,
        summary: "Read a persisted per-instance payload field from an active EffectInstance.",
        params: &[
            param(
                "instance",
                "instance",
                HostParamKind::Value(SafeValueType::EffectRef),
                false,
            ),
            param(
                "key",
                "key",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
            param(
                "default",
                "default",
                HostParamKind::Value(SafeValueType::String),
                true,
            ),
        ],
        return_type: SafeValueType::String,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "effect_set",
        capability: "core.effect.write-payload",
        group: HostOperationGroup::EffectsAndForms,
        summary: "Write a JSON-safe per-instance payload value onto an active EffectInstance.",
        params: &[
            param(
                "instance",
                "instance",
                HostParamKind::Value(SafeValueType::EffectRef),
                false,
            ),
            param(
                "key",
                "key",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
            param(
                "value",
                "value",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
        ],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: MUTATION_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    // --- Persistent Companions (Phase 3 Stage D / Schema v8) ---
    HostOperation {
        name: "companions",
        capability: "core.companion.list",
        group: HostOperationGroup::Companions,
        summary: "List persistent companions in the party's reserve bank (filter: all, available, active, fainted, or tag:<slug>).",
        params: &[param(
            "filter",
            "filter",
            HostParamKind::Value(SafeValueType::String),
            true,
        )],
        return_type: SafeValueType::CompanionRefArray,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "recruit_companion",
        capability: "core.companion.recruit",
        group: HostOperationGroup::Companions,
        summary: "Recruit a Monster definition into the party's persistent companion reserve bank.",
        params: &[
            param(
                "monster",
                "monster",
                HostParamKind::ContentRef(SafeContentRefKind::Monster),
                false,
            ),
            param(
                "nickname",
                "nickname",
                HostParamKind::Value(SafeValueType::String),
                true,
            ),
            param(
                "ko_policy",
                "koPolicy",
                HostParamKind::Value(SafeValueType::String),
                true,
            ),
            param(
                "control_mode",
                "controlMode",
                HostParamKind::Value(SafeValueType::String),
                true,
            ),
            param(
                "bond_tags",
                "bondTags",
                HostParamKind::Value(SafeValueType::StringArray),
                true,
            ),
        ],
        return_type: SafeValueType::CompanionRef,
        yields: false,
        contexts: INTERACTIVE_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "release_companion",
        capability: "core.companion.release",
        group: HostOperationGroup::Companions,
        summary: "Permanently release a companion from the party's reserve bank.",
        params: &[param(
            "companion",
            "companion",
            HostParamKind::Value(SafeValueType::CompanionRef),
            false,
        )],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: INTERACTIVE_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "summon_companion",
        capability: "core.companion.summon",
        group: HostOperationGroup::Companions,
        summary: "Summon a persistent companion onto the active battlefield at a target Coord.",
        params: &[
            param(
                "companion",
                "companion",
                HostParamKind::Value(SafeValueType::CompanionRef),
                false,
            ),
            param(
                "coord",
                "coord",
                HostParamKind::Value(SafeValueType::Coord),
                false,
            ),
        ],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: SUMMON_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "dismiss_companion",
        capability: "core.companion.dismiss",
        group: HostOperationGroup::Companions,
        summary: "Dismiss an active companion back to reserve, writing back HP, effects, and XP.",
        params: &[param(
            "companion",
            "companion",
            HostParamKind::Value(SafeValueType::CompanionRef),
            false,
        )],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: DISMISS_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "is_companion_active",
        capability: "core.companion.is-active",
        group: HostOperationGroup::Companions,
        summary: "Return true if the companion is currently summoned on the active battlefield.",
        params: &[param(
            "companion",
            "companion",
            HostParamKind::Value(SafeValueType::CompanionRef),
            false,
        )],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "companion_hp",
        capability: "core.companion.hp",
        group: HostOperationGroup::Companions,
        summary: "Return a persistent companion's current hit points (live if summoned, reserve otherwise).",
        params: &[param(
            "companion",
            "companion",
            HostParamKind::Value(SafeValueType::CompanionRef),
            false,
        )],
        return_type: SafeValueType::Int,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "heal_companion",
        capability: "core.companion.heal",
        group: HostOperationGroup::Companions,
        summary: "Heal a persistent companion (optionally reviving a fainted reserve companion).",
        params: &[
            param(
                "companion",
                "companion",
                HostParamKind::Value(SafeValueType::CompanionRef),
                false,
            ),
            param(
                "amount",
                "amount",
                HostParamKind::Value(SafeValueType::Int),
                false,
            ),
            param(
                "revive",
                "revive",
                HostParamKind::Value(SafeValueType::Bool),
                true,
            ),
        ],
        return_type: SafeValueType::Int,
        yields: false,
        contexts: INTERACTIVE_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "grant_companion_xp",
        capability: "core.companion.grant-xp",
        group: HostOperationGroup::Companions,
        summary: "Award persistent experience points to a companion; returns its new total XP.",
        params: &[
            param(
                "companion",
                "companion",
                HostParamKind::Value(SafeValueType::CompanionRef),
                false,
            ),
            param("xp", "xp", HostParamKind::Value(SafeValueType::Int), false),
        ],
        return_type: SafeValueType::Int,
        yields: false,
        contexts: MUTATION_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "transform_companion",
        capability: "core.companion.transform",
        group: HostOperationGroup::Companions,
        summary: "Evolve or transform a persistent companion into another Monster definition while preserving identity and XP.",
        params: &[
            param(
                "companion",
                "companion",
                HostParamKind::Value(SafeValueType::CompanionRef),
                false,
            ),
            param(
                "monster",
                "monster",
                HostParamKind::ContentRef(SafeContentRefKind::Monster),
                false,
            ),
            param(
                "keep_damage_ratio",
                "keepDamageRatio",
                HostParamKind::Value(SafeValueType::Bool),
                true,
            ),
        ],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: INTERACTIVE_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    // --- Interactive Pickers (Phase 3 / Schema v8, Yielding) ---
    HostOperation {
        name: "pick_companion",
        capability: "core.ui.pick-companion",
        group: HostOperationGroup::Pickers,
        summary: "Prompt the player to choose a companion from the reserve bank (yields until chosen).",
        params: &[
            param(
                "prompt",
                "prompt",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
            param(
                "filter",
                "filter",
                HostParamKind::Value(SafeValueType::String),
                true,
            ),
            param(
                "allow_cancel",
                "allowCancel",
                HostParamKind::Value(SafeValueType::Bool),
                true,
            ),
        ],
        return_type: SafeValueType::CompanionRef,
        yields: true,
        contexts: INTERACTIVE_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    HostOperation {
        name: "pick_from_list",
        capability: "core.ui.pick-list",
        group: HostOperationGroup::Pickers,
        summary: "Present a dynamic list of string labels and return the 0-based selected index (yields until chosen).",
        params: &[
            param(
                "prompt",
                "prompt",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
            param(
                "labels",
                "labels",
                HostParamKind::Value(SafeValueType::StringArray),
                false,
            ),
        ],
        return_type: SafeValueType::Int,
        yields: true,
        contexts: INTERACTIVE_CTX,
        support: HostEngineSupport::Phase3DomainHooks,
    },
    // --- Phase 2: Action Point Lifecycle & World / Movement ---
    HostOperation {
        name: "keep_action_point",
        capability: "core.trigger.keep",
        group: HostOperationGroup::WorldAndTriggers,
        summary: "Keep the active placed Action Point enabled for repeat visits (equivalent to Classic Opcode 24).",
        params: &[],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: ACTION_ENCOUNTER_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    HostOperation {
        name: "disable_action_point",
        capability: "core.trigger.disable",
        group: HostOperationGroup::WorldAndTriggers,
        summary: "Disable the active placed Action Point so it will not fire again.",
        params: &[],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: ACTION_ENCOUNTER_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    HostOperation {
        name: "push_back",
        capability: "core.world.push-back",
        group: HostOperationGroup::WorldAndTriggers,
        summary: "Step the party back one tile along its entry direction and keep the active Action Point enabled (safe no-op if unavailable).",
        params: &[],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: ACTION_ENCOUNTER_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    HostOperation {
        name: "teleport",
        capability: "core.world.teleport",
        group: HostOperationGroup::WorldAndTriggers,
        summary: "Move the party to a destination map and tile coordinate.",
        params: &[
            param(
                "map",
                "mapId",
                HostParamKind::ContentRef(SafeContentRefKind::Map),
                false,
            ),
            param("x", "x", HostParamKind::Value(SafeValueType::Int), false),
            param("y", "y", HostParamKind::Value(SafeValueType::Int), false),
        ],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: EXPLORE_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    HostOperation {
        name: "set_tile",
        capability: "core.world.set-tile",
        group: HostOperationGroup::WorldAndTriggers,
        summary: "Replace the terrain tile at (x, y) on the current map.",
        params: &[
            param("x", "x", HostParamKind::Value(SafeValueType::Int), false),
            param("y", "y", HostParamKind::Value(SafeValueType::Int), false),
            param(
                "tile",
                "tile",
                HostParamKind::Value(SafeValueType::Int),
                false,
            ),
        ],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: EXPLORE_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    // --- Phase 2: Presentation & Player Input ---
    HostOperation {
        name: "say",
        capability: "core.presentation.acknowledge",
        group: HostOperationGroup::Core,
        summary: "Show a blocking narrative text dialog and wait until the player clicks Continue (yields).",
        params: &[param(
            "text",
            "text",
            HostParamKind::Value(SafeValueType::String),
            false,
        )],
        return_type: SafeValueType::Void,
        yields: true,
        contexts: INTERACTIVE_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    HostOperation {
        name: "play_sound",
        capability: "core.presentation.sound",
        group: HostOperationGroup::Core,
        summary: "Play a Classic sound resource by numeric ID.",
        params: &[
            param(
                "sound_id",
                "soundId",
                HostParamKind::Value(SafeValueType::Int),
                false,
            ),
            param(
                "wait",
                "wait",
                HostParamKind::Value(SafeValueType::Bool),
                true,
            ),
        ],
        return_type: SafeValueType::Void,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    HostOperation {
        name: "show_picture",
        capability: "core.presentation.picture",
        group: HostOperationGroup::Core,
        summary: "Display a Classic picture resource by numeric ID.",
        params: &[param(
            "picture_id",
            "pictureId",
            HostParamKind::Value(SafeValueType::Int),
            false,
        )],
        return_type: SafeValueType::Void,
        yields: false,
        contexts: EXPLORE_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    HostOperation {
        name: "pick_character",
        capability: "core.party.pick-character",
        group: HostOperationGroup::Pickers,
        summary: "Prompt the player to select a party member and return their Actor handle (yields until chosen).",
        params: &[param(
            "prompt",
            "prompt",
            HostParamKind::Value(SafeValueType::String),
            false,
        )],
        return_type: SafeValueType::ActorRef,
        yields: true,
        contexts: INTERACTIVE_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    HostOperation {
        name: "ask_number",
        capability: "core.input.ask-number",
        group: HostOperationGroup::Pickers,
        summary: "Prompt the player for an integer between low and high inclusive (yields until submitted).",
        params: &[
            param(
                "prompt",
                "prompt",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
            param(
                "low",
                "low",
                HostParamKind::Value(SafeValueType::Int),
                false,
            ),
            param(
                "high",
                "high",
                HostParamKind::Value(SafeValueType::Int),
                false,
            ),
        ],
        return_type: SafeValueType::Int,
        yields: true,
        contexts: INTERACTIVE_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    // --- Phase 2: Party, Conditions & Inventory ---
    HostOperation {
        name: "party",
        capability: "core.party.members",
        group: HostOperationGroup::PartyAndQuests,
        summary: "Return Actor handles for every character currently in the party.",
        params: &[],
        return_type: SafeValueType::ActorRefArray,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    HostOperation {
        name: "add_condition",
        capability: "core.character.add-condition",
        group: HostOperationGroup::PartyAndQuests,
        summary: "Apply a Classic condition slug (e.g. 'poisoned', 'blessed', 'invisible') to an actor.",
        params: &[
            param(
                "actor",
                "actor",
                HostParamKind::Value(SafeValueType::ActorRef),
                false,
            ),
            param(
                "condition",
                "condition",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
            param(
                "duration",
                "duration",
                HostParamKind::Value(SafeValueType::Int),
                true,
            ),
        ],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: MUTATION_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    HostOperation {
        name: "clear_condition",
        capability: "core.character.clear-condition",
        group: HostOperationGroup::PartyAndQuests,
        summary: "Clear a Classic condition slug from an actor; returns true if the condition was active.",
        params: &[
            param(
                "actor",
                "actor",
                HostParamKind::Value(SafeValueType::ActorRef),
                false,
            ),
            param(
                "condition",
                "condition",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
        ],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: MUTATION_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    HostOperation {
        name: "has_item",
        capability: "core.inventory.has-item",
        group: HostOperationGroup::PartyAndQuests,
        summary: "Return true if any party member currently carries the specified item.",
        params: &[param(
            "item",
            "itemId",
            HostParamKind::ContentRef(SafeContentRefKind::Item),
            false,
        )],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    HostOperation {
        name: "take_item",
        capability: "core.inventory.take-item",
        group: HostOperationGroup::PartyAndQuests,
        summary: "Remove one matching item instance from the party (preferring unequipped copies); returns true if removed.",
        params: &[param(
            "item",
            "itemId",
            HostParamKind::ContentRef(SafeContentRefKind::Item),
            false,
        )],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: EXPLORE_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    // --- Phase 2: Deterministic RNG & RPG Checks ---
    HostOperation {
        name: "roll",
        capability: "core.rng.roll",
        group: HostOperationGroup::PartyAndQuests,
        summary: "Roll a deterministic 1..=sides die using the session RNG.",
        params: &[param(
            "sides",
            "sides",
            HostParamKind::Value(SafeValueType::Int),
            false,
        )],
        return_type: SafeValueType::Int,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    HostOperation {
        name: "check_stat",
        capability: "core.character.check-stat",
        group: HostOperationGroup::PartyAndQuests,
        summary: "Test an actor's effective stat plus a deterministic d20 roll against a target DC.",
        params: &[
            param(
                "actor",
                "actor",
                HostParamKind::Value(SafeValueType::ActorRef),
                false,
            ),
            param(
                "stat",
                "stat",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
            param("dc", "dc", HostParamKind::Value(SafeValueType::Int), false),
        ],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    HostOperation {
        name: "check_skill",
        capability: "core.character.check-skill",
        group: HostOperationGroup::PartyAndQuests,
        summary: "Roll a deterministic d100 skill check against an actor's named Classic ability (optional DC penalty).",
        params: &[
            param(
                "actor",
                "actor",
                HostParamKind::Value(SafeValueType::ActorRef),
                false,
            ),
            param(
                "skill",
                "skill",
                HostParamKind::Value(SafeValueType::String),
                false,
            ),
            param("dc", "dc", HostParamKind::Value(SafeValueType::Int), true),
        ],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    // --- Phase 2: Classic Quests & Location Services ---
    HostOperation {
        name: "quest_value",
        capability: "core.quest.read",
        group: HostOperationGroup::PartyAndQuests,
        summary: "Read the signed integer value of a Classic scenario quest flag (1..=126).",
        params: &[param(
            "quest",
            "questId",
            HostParamKind::ContentRef(SafeContentRefKind::Quest),
            false,
        )],
        return_type: SafeValueType::Int,
        yields: false,
        contexts: ALL_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    HostOperation {
        name: "set_quest",
        capability: "core.quest.write",
        group: HostOperationGroup::PartyAndQuests,
        summary: "Write a signed integer value to a Classic scenario quest flag (1..=126).",
        params: &[
            param(
                "quest",
                "questId",
                HostParamKind::ContentRef(SafeContentRefKind::Quest),
                false,
            ),
            param(
                "value",
                "value",
                HostParamKind::Value(SafeValueType::Int),
                false,
            ),
        ],
        return_type: SafeValueType::Bool,
        yields: false,
        contexts: MUTATION_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    HostOperation {
        name: "open_shop",
        capability: "core.service.open-shop",
        group: HostOperationGroup::PartyAndQuests,
        summary: "Open a Classic Shop interaction directly (yields until the player exits the shop).",
        params: &[param(
            "shop",
            "shopId",
            HostParamKind::ContentRef(SafeContentRefKind::Shop),
            false,
        )],
        return_type: SafeValueType::Bool,
        yields: true,
        contexts: ACTION_ENCOUNTER_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
    HostOperation {
        name: "open_temple",
        capability: "core.service.open-temple",
        group: HostOperationGroup::PartyAndQuests,
        summary: "Open the Classic Temple service directly with an optional cost percentage (defaults to 100; yields until exited).",
        params: &[param(
            "cost_percent",
            "costPercent",
            HostParamKind::Value(SafeValueType::Int),
            true,
        )],
        return_type: SafeValueType::Bool,
        yields: true,
        contexts: ACTION_ENCOUNTER_CTX,
        support: HostEngineSupport::Phase2Exploration,
    },
];

pub fn find_host_operation(name: &str) -> Option<&'static HostOperation> {
    HOST_OPERATIONS.iter().find(|op| op.name == name)
}

pub fn find_host_operation_by_capability(capability: &str) -> Option<&'static HostOperation> {
    HOST_OPERATIONS
        .iter()
        .find(|op| op.capability == capability)
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HostParamDescriptor {
    pub name: String,
    pub wire_name: String,
    pub type_name: String,
    pub content_ref_kind: Option<SafeContentRefKind>,
    pub optional: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HostOperationDescriptor {
    pub name: String,
    pub capability: String,
    pub group: HostOperationGroup,
    pub summary: String,
    pub params: Vec<HostParamDescriptor>,
    pub return_type: String,
    pub yields: bool,
    pub contexts: Vec<SafeActionContext>,
    pub support: HostEngineSupport,
}

pub fn host_catalog_descriptors() -> Vec<HostOperationDescriptor> {
    HOST_OPERATIONS
        .iter()
        .map(|op| HostOperationDescriptor {
            name: op.name.into(),
            capability: op.capability.into(),
            group: op.group,
            summary: op.summary.into(),
            params: op
                .params
                .iter()
                .map(|param| match param.kind {
                    HostParamKind::Value(ty) => HostParamDescriptor {
                        name: param.name.into(),
                        wire_name: param.wire_name.into(),
                        type_name: ty.as_gdscript_name().into(),
                        content_ref_kind: None,
                        optional: param.optional,
                    },
                    HostParamKind::ContentRef(kind) => HostParamDescriptor {
                        name: param.name.into(),
                        wire_name: param.wire_name.into(),
                        type_name: kind.domain_name().into(),
                        content_ref_kind: Some(kind),
                        optional: param.optional,
                    },
                })
                .collect(),
            return_type: op.return_type.as_gdscript_name().into(),
            yields: op.yields,
            contexts: op.contexts.to_vec(),
            support: op.support,
        })
        .collect()
}
